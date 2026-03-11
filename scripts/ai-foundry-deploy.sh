#!/usr/bin/env bash
# ai-foundry-deploy.sh
# Deploys or updates Azure AI Foundry resources: workspace check, model
# registration, online endpoints, batch endpoints, and AKS model serving.
# Usage: ./scripts/ai-foundry-deploy.sh <environment> [ai-workload-type]
#   ai-workload-type: foundry | aks | ingestion | all (default: all)
# Environment variables:
#   AI_FOUNDRY_WORKSPACE   - Azure ML workspace name
#   AZURE_RESOURCE_GROUP   - Azure resource group
#   AZURE_LOCATION         - Azure region (default: eastus)
#   KUBE_NAMESPACE         - Kubernetes namespace for AKS serving (default: ai-serving)
#   HELM_DIR               - Path to Helm chart dir (default: ./helm)
# CIS Control: Deployment Security - AI Workloads

set -euo pipefail

ENVIRONMENT="${1:-dev}"
WORKLOAD_TYPE="${2:-all}"
EXIT_CODE=0
DEPLOY_TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

echo ""
echo "================================================"
echo " Zapp DevSecOps - AI Foundry Deployment"
echo "================================================"
echo "Environment:   ${ENVIRONMENT}"
echo "Workload Type: ${WORKLOAD_TYPE}"
echo "Timestamp:     ${DEPLOY_TIMESTAMP}"
echo ""

# =============================================
# HELPER: log pass/fail
# =============================================
pass() { echo "  PASSED: $*"; }
warn() { echo "  WARNING: $*"; }
fail() { echo "  FAILED: $*"; EXIT_CODE=1; }

# =============================================
# PREREQUISITES CHECK
# =============================================
check_prerequisites() {
  echo "--- Checking Prerequisites ---"

  if ! command -v az &>/dev/null; then
    echo "ERROR: Azure CLI (az) not found."
    echo "Install: https://docs.microsoft.com/cli/azure/install-azure-cli"
    exit 1
  fi

  # Ensure the ML extension is installed
  if ! az extension show --name ml &>/dev/null 2>&1; then
    echo "  Installing Azure ML CLI extension..."
    az extension add --name ml --yes --only-show-errors
  fi
  pass "Azure ML extension present"

  # Verify authenticated
  if ! az account show &>/dev/null 2>&1; then
    echo "ERROR: Not authenticated with Azure."
    echo "Configure OIDC federation secrets or run 'az login'."
    exit 1
  fi

  SUBSCRIPTION=$(az account show --query 'id' -o tsv 2>/dev/null)
  pass "Azure CLI authenticated (subscription: ${SUBSCRIPTION})"
}

# =============================================
# LOAD ENVIRONMENT CONFIG
# =============================================
load_env_config() {
  CONFIG_FILE="ai/environments/${ENVIRONMENT}.yml"
  if [ -f "${CONFIG_FILE}" ]; then
    echo "Loading environment config from ${CONFIG_FILE}"
    pip install pyyaml --quiet 2>/dev/null || true
    WORKSPACE=$(python3 -c "
import yaml, sys
c = yaml.safe_load(open('${CONFIG_FILE}'))
print(c.get('workspace_name', ''))
" 2>/dev/null || echo "")
    RESOURCE_GROUP=$(python3 -c "
import yaml, sys
c = yaml.safe_load(open('${CONFIG_FILE}'))
print(c.get('resource_group', ''))
" 2>/dev/null || echo "")
    LOCATION=$(python3 -c "
import yaml, sys
c = yaml.safe_load(open('${CONFIG_FILE}'))
print(c.get('location', 'eastus'))
" 2>/dev/null || echo "eastus")
  else
    WORKSPACE="${AI_FOUNDRY_WORKSPACE:-}"
    RESOURCE_GROUP="${AZURE_RESOURCE_GROUP:-}"
    LOCATION="${AZURE_LOCATION:-eastus}"
  fi

  if [ -z "${WORKSPACE}" ] || [ -z "${RESOURCE_GROUP}" ]; then
    warn "AI_FOUNDRY_WORKSPACE or AZURE_RESOURCE_GROUP not configured."
    warn "Create ai/environments/${ENVIRONMENT}.yml or set environment variables."
    echo "Skipping AI Foundry deployment - no workspace configured."
    exit 0
  fi

  echo "  Workspace:      ${WORKSPACE}"
  echo "  Resource Group: ${RESOURCE_GROUP}"
  echo "  Location:       ${LOCATION}"
}

# =============================================
# WORKSPACE CHECK / CREATE
# =============================================
check_or_create_workspace() {
  echo ""
  echo "--- Azure AI Foundry Workspace ---"

  WORKSPACE_STATUS=$(az ml workspace show \
    --name "${WORKSPACE}" \
    --resource-group "${RESOURCE_GROUP}" \
    --query 'provisioningState' -o tsv 2>/dev/null || echo "NotFound")

  if [ "${WORKSPACE_STATUS}" = "NotFound" ]; then
    echo "  Workspace '${WORKSPACE}' not found - creating..."
    az ml workspace create \
      --name "${WORKSPACE}" \
      --resource-group "${RESOURCE_GROUP}" \
      --location "${LOCATION}" \
      --only-show-errors
    pass "Workspace '${WORKSPACE}' created"
  elif [ "${WORKSPACE_STATUS}" = "Succeeded" ]; then
    pass "Workspace '${WORKSPACE}' is healthy (${WORKSPACE_STATUS})"
  else
    warn "Workspace '${WORKSPACE}' is in state: ${WORKSPACE_STATUS}"
  fi
}

# =============================================
# MODEL REGISTRATION
# =============================================
register_models() {
  echo ""
  echo "--- Model Registration ---"

  MODEL_SPEC_DIR="ai/models"
  if [ ! -d "${MODEL_SPEC_DIR}" ]; then
    echo "  No model spec directory at ${MODEL_SPEC_DIR} - skipping registration."
    return 0
  fi

  shopt -s nullglob
  SPEC_FILES=("${MODEL_SPEC_DIR}"/*.yml "${MODEL_SPEC_DIR}"/*.yaml)
  shopt -u nullglob

  if [ ${#SPEC_FILES[@]} -eq 0 ]; then
    echo "  No model spec files found in ${MODEL_SPEC_DIR}."
    return 0
  fi

  for spec_file in "${SPEC_FILES[@]}"; do
    MODEL_NAME=$(basename "${spec_file}" | sed 's/\.[^.]*$//')
    echo "  Registering model: ${MODEL_NAME}"
    if az ml model create \
        --file "${spec_file}" \
        --workspace-name "${WORKSPACE}" \
        --resource-group "${RESOURCE_GROUP}" \
        --only-show-errors 2>&1; then
      pass "Model '${MODEL_NAME}' registered"
    else
      warn "Model '${MODEL_NAME}' registration failed (may already exist at this version)"
    fi
  done
}

# =============================================
# ONLINE ENDPOINT DEPLOYMENT (with retry)
# =============================================
deploy_online_endpoint() {
  local endpoint_name="${1}"
  local spec_file="${2}"
  local max_wait_secs=600
  local poll_interval=30

  echo "  Deploying online endpoint: ${endpoint_name}"

  # Create endpoint if it doesn't exist
  ENDPOINT_STATE=$(az ml online-endpoint show \
    --name "${endpoint_name}" \
    --workspace-name "${WORKSPACE}" \
    --resource-group "${RESOURCE_GROUP}" \
    --query 'provisioningState' -o tsv 2>/dev/null || echo "NotFound")

  if [ "${ENDPOINT_STATE}" = "NotFound" ]; then
    echo "    Creating endpoint '${endpoint_name}'..."
    az ml online-endpoint create \
      --name "${endpoint_name}" \
      --workspace-name "${WORKSPACE}" \
      --resource-group "${RESOURCE_GROUP}" \
      --only-show-errors
  fi

  # Create or update the deployment (use --all-traffic to route 100% to this deployment)
  echo "    Creating/updating deployment from ${spec_file}..."
  if az ml online-deployment create \
      --file "${spec_file}" \
      --endpoint-name "${endpoint_name}" \
      --workspace-name "${WORKSPACE}" \
      --resource-group "${RESOURCE_GROUP}" \
      --all-traffic \
      --only-show-errors 2>&1; then
    echo "    Deployment submitted."
  else
    echo "    Create failed - attempting update..."
    az ml online-deployment update \
      --file "${spec_file}" \
      --endpoint-name "${endpoint_name}" \
      --workspace-name "${WORKSPACE}" \
      --resource-group "${RESOURCE_GROUP}" \
      --only-show-errors || {
        fail "Endpoint '${endpoint_name}' deployment failed."
        return 1
      }
  fi

  # Poll until Succeeded or Failed
  echo "    Waiting for endpoint to reach Succeeded state (max ${max_wait_secs}s)..."
  local elapsed=0
  while [ ${elapsed} -lt ${max_wait_secs} ]; do
    DEPLOY_STATE=$(az ml online-endpoint show \
      --name "${endpoint_name}" \
      --workspace-name "${WORKSPACE}" \
      --resource-group "${RESOURCE_GROUP}" \
      --query 'provisioningState' -o tsv 2>/dev/null || echo "Unknown")

    case "${DEPLOY_STATE}" in
      Succeeded)
        pass "Endpoint '${endpoint_name}' is ready"
        # Show endpoint scoring URI
        SCORING_URI=$(az ml online-endpoint show \
          --name "${endpoint_name}" \
          --workspace-name "${WORKSPACE}" \
          --resource-group "${RESOURCE_GROUP}" \
          --query 'scoring_uri' -o tsv 2>/dev/null || echo "unknown")
        echo "    Scoring URI: ${SCORING_URI}"
        return 0
        ;;
      Failed)
        fail "Endpoint '${endpoint_name}' reached Failed state."
        az ml online-endpoint get-logs \
          --name "${endpoint_name}" \
          --workspace-name "${WORKSPACE}" \
          --resource-group "${RESOURCE_GROUP}" \
          --lines 50 2>/dev/null || true
        return 1
        ;;
      *)
        echo "    Status: ${DEPLOY_STATE} (${elapsed}s elapsed)..."
        sleep ${poll_interval}
        elapsed=$((elapsed + poll_interval))
        ;;
    esac
  done

  warn "Endpoint '${endpoint_name}' did not reach Succeeded within ${max_wait_secs}s."
  return 1
}

# =============================================
# DEPLOY ALL ONLINE ENDPOINTS
# =============================================
deploy_all_online_endpoints() {
  echo ""
  echo "--- Online Endpoint Deployments ---"

  ENDPOINT_DIR="ai/endpoints/${ENVIRONMENT}"
  if [ ! -d "${ENDPOINT_DIR}" ]; then
    echo "  No endpoint specs at ${ENDPOINT_DIR} - skipping."
    return 0
  fi

  shopt -s nullglob
  ENDPOINT_SPECS=("${ENDPOINT_DIR}"/*.yml "${ENDPOINT_DIR}"/*.yaml)
  shopt -u nullglob

  if [ ${#ENDPOINT_SPECS[@]} -eq 0 ]; then
    echo "  No endpoint spec files found in ${ENDPOINT_DIR}."
    return 0
  fi

  for spec_file in "${ENDPOINT_SPECS[@]}"; do
    ENDPOINT_NAME=$(basename "${spec_file}" | sed 's/\.[^.]*$//')
    deploy_online_endpoint "${ENDPOINT_NAME}" "${spec_file}" || EXIT_CODE=1
  done
}

# =============================================
# BATCH ENDPOINT DEPLOYMENT
# =============================================
deploy_batch_endpoints() {
  echo ""
  echo "--- Batch Inference Endpoints ---"

  BATCH_DIR="ai/batch/${ENVIRONMENT}"
  if [ ! -d "${BATCH_DIR}" ]; then
    echo "  No batch endpoint specs at ${BATCH_DIR} - skipping."
    return 0
  fi

  shopt -s nullglob
  BATCH_SPECS=("${BATCH_DIR}"/*.yml "${BATCH_DIR}"/*.yaml)
  shopt -u nullglob

  if [ ${#BATCH_SPECS[@]} -eq 0 ]; then
    echo "  No batch spec files found in ${BATCH_DIR}."
    return 0
  fi

  for spec_file in "${BATCH_SPECS[@]}"; do
    ENDPOINT_NAME=$(basename "${spec_file}" | sed 's/\.[^.]*$//')
    echo "  Deploying batch endpoint: ${ENDPOINT_NAME}"
    if az ml batch-endpoint create \
        --file "${spec_file}" \
        --workspace-name "${WORKSPACE}" \
        --resource-group "${RESOURCE_GROUP}" \
        --only-show-errors 2>&1; then
      pass "Batch endpoint '${ENDPOINT_NAME}' deployed"
    else
      echo "    Trying batch endpoint update..."
      az ml batch-endpoint update \
        --file "${spec_file}" \
        --workspace-name "${WORKSPACE}" \
        --resource-group "${RESOURCE_GROUP}" \
        --only-show-errors 2>&1 || {
          fail "Batch endpoint '${ENDPOINT_NAME}' deployment failed."
        }
    fi
  done
}

# =============================================
# AKS MODEL SERVING (via Helm)
# =============================================
deploy_aks_serving() {
  echo ""
  echo "--- AKS Model Serving Deployment ---"

  HELM_CHART_DIR="${HELM_DIR:-./helm}"
  NAMESPACE="${KUBE_NAMESPACE:-ai-serving}"
  RELEASE_NAME="ai-serving-${ENVIRONMENT}"

  if [ ! -d "${HELM_CHART_DIR}" ]; then
    echo "  No Helm chart at ${HELM_CHART_DIR} - skipping AKS serving."
    return 0
  fi

  if ! command -v helm &>/dev/null; then
    echo "  Helm not found - skipping AKS serving."
    return 0
  fi

  VALUES_FILE="${HELM_CHART_DIR}/values/${ENVIRONMENT}.yaml"
  VALUES_ARG=""
  [ -f "${VALUES_FILE}" ] && VALUES_ARG="-f ${VALUES_FILE}"

  echo "  Linting Helm chart..."
  # shellcheck disable=SC2086
  helm lint "${HELM_CHART_DIR}" ${VALUES_ARG} \
    --set global.environment="${ENVIRONMENT}" || {
    fail "Helm lint failed for ${HELM_CHART_DIR}."
    return 1
  }

  echo "  Deploying Helm release '${RELEASE_NAME}' to namespace '${NAMESPACE}'..."
  # shellcheck disable=SC2086
  helm upgrade --install "${RELEASE_NAME}" "${HELM_CHART_DIR}" \
    --namespace "${NAMESPACE}" --create-namespace \
    ${VALUES_ARG} \
    --set global.environment="${ENVIRONMENT}" \
    --set global.deployTimestamp="${DEPLOY_TIMESTAMP}" \
    --atomic --timeout 10m --wait || {
    fail "Helm deploy for AKS serving failed."
    return 1
  }

  pass "Helm release '${RELEASE_NAME}' deployed to namespace '${NAMESPACE}'"

  # Show deployed pods
  if command -v kubectl &>/dev/null; then
    echo "  Deployed pods:"
    kubectl get pods -n "${NAMESPACE}" --no-headers 2>/dev/null \
      | awk '{print "    " $1 " " $2 " " $3}' || true
  fi
}

# =============================================
# GENERATE DEPLOYMENT AUDIT LOG
# =============================================
generate_audit_log() {
  echo ""
  echo "--- Deployment Audit Log ---"

  AUDIT_LOG="ai-foundry-deploy-${ENVIRONMENT}-$(date -u +%Y%m%dT%H%M%S).json"
  cat > "${AUDIT_LOG}" << AUDITEOF
{
  "deployment_timestamp": "${DEPLOY_TIMESTAMP}",
  "environment":          "${ENVIRONMENT}",
  "workload_type":        "${WORKLOAD_TYPE}",
  "workspace":            "${WORKSPACE:-unknown}",
  "resource_group":       "${RESOURCE_GROUP:-unknown}",
  "location":             "${LOCATION:-unknown}",
  "actor":                "${GITHUB_ACTOR:-unknown}",
  "repository":           "${GITHUB_REPOSITORY:-unknown}",
  "commit":               "${GITHUB_SHA:-unknown}",
  "workflow_run":         "${GITHUB_RUN_ID:-unknown}",
  "exit_code":            ${EXIT_CODE}
}
AUDITEOF
  echo "  Audit log: ${AUDIT_LOG}"
}

# =============================================
# MAIN
# =============================================
check_prerequisites
load_env_config

case "${WORKLOAD_TYPE}" in
  foundry)
    check_or_create_workspace
    register_models
    deploy_all_online_endpoints
    ;;
  aks)
    deploy_aks_serving
    ;;
  ingestion)
    check_or_create_workspace
    deploy_batch_endpoints
    ;;
  all)
    check_or_create_workspace
    register_models
    deploy_all_online_endpoints
    deploy_batch_endpoints
    deploy_aks_serving
    ;;
  *)
    echo "ERROR: Unknown workload type '${WORKLOAD_TYPE}'"
    echo "Valid types: foundry | aks | ingestion | all"
    exit 1
    ;;
esac

generate_audit_log

echo ""
echo "================================================"
echo " AI Foundry Deployment Summary"
echo "================================================"
echo "Environment:   ${ENVIRONMENT}"
echo "Workload Type: ${WORKLOAD_TYPE}"
echo "Exit Code:     ${EXIT_CODE}"
if [ "${EXIT_CODE}" -eq 0 ]; then
  echo "STATUS: PASSED - AI Foundry deployment completed successfully."
else
  echo "STATUS: FAILED - One or more deployment steps failed. Review output above."
fi
echo "================================================"

exit ${EXIT_CODE}
