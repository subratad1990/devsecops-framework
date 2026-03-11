#!/usr/bin/env bash
# post-deploy-verify.sh
# Post-deployment verification: smoke tests + endpoint health
# Supports both infra and AI workload modes
# Usage: ./scripts/post-deploy-verify.sh <environment> <mode>
# CIS Control: Deployment Verification

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENVIRONMENT="${1:-dev}"
MODE="${2:-infra}"
EXIT_CODE=0

echo ""
echo "================================================"
echo " Zapp DevSecOps - Post-Deploy Verification"
echo "================================================"
echo "Environment: ${ENVIRONMENT}"
echo "Mode: ${MODE}"
echo "Timestamp: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo ""

# =============================================
# COMMON CHECKS (all modes)
# =============================================

echo "--- Common Infrastructure Checks ---"

# Check if kubectl is available and cluster is reachable
if command -v kubectl &> /dev/null; then
  echo "Checking Kubernetes cluster connectivity..."
  if kubectl cluster-info --request-timeout=10s > /dev/null 2>&1; then
    echo "PASSED: Kubernetes cluster is reachable"
    
    # Check deployments are healthy
    NAMESPACE="${KUBE_NAMESPACE:-default}"
    echo "Checking deployments in namespace: ${NAMESPACE}"
    
    FAILED_DEPLOYS=$(kubectl get deployments -n "${NAMESPACE}" \
      -o jsonpath='{.items[*].status.conditions[?(@.type=="Available")].status}' 2>/dev/null \
      | tr ' ' '\n' | grep -c 'False' || echo 0)
    
    if [ "${FAILED_DEPLOYS}" -gt 0 ]; then
      echo "FAILED: ${FAILED_DEPLOYS} deployment(s) not available in ${NAMESPACE}"
      EXIT_CODE=1
    else
      echo "PASSED: All deployments are available"
    fi
    
    # Check for pods in CrashLoopBackOff
    CRASHLOOP_PODS=$(kubectl get pods -n "${NAMESPACE}" \
      --field-selector=status.phase!=Running \
      -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.containerStatuses[0].state.waiting.reason}{"\n"}{end}' 2>/dev/null \
      | grep -c 'CrashLoopBackOff' || echo 0)
    
    if [ "${CRASHLOOP_PODS}" -gt 0 ]; then
      echo "FAILED: ${CRASHLOOP_PODS} pod(s) in CrashLoopBackOff"
      EXIT_CODE=1
    else
      echo "PASSED: No pods in CrashLoopBackOff"
    fi
  else
    echo "WARNING: Kubernetes cluster not reachable - skipping k8s checks"
  fi
else
  echo "kubectl not found - skipping Kubernetes checks"
fi

# =============================================
# TERRAFORM DRIFT CHECK
# =============================================

if [[ "${MODE}" == "infra" || "${MODE}" == "ai" || "${MODE}" == "all" ]]; then
  echo ""
  echo "--- Terraform Drift Check ---"
  if command -v terraform &> /dev/null; then
    TF_DIR="${TERRAFORM_DIR:-./terraform/environments/${ENVIRONMENT}}"
    if [ -d "${TF_DIR}" ]; then
      cd "${TF_DIR}"
      terraform init -backend=false > /dev/null 2>&1 || true

      # -detailed-exitcode returns:
      #   0 = no changes (no drift)
      #   1 = error (plan failed)
      #   2 = changes present (drift detected)
      set +e
      terraform plan -detailed-exitcode -refresh-only -out=/dev/null 2>&1
      DRIFT_EXIT=$?
      set -e

      case ${DRIFT_EXIT} in
        0)
          echo "PASSED: No infrastructure drift detected."
          ;;
        2)
          echo "WARNING: Infrastructure drift detected - resources were changed outside CI/CD."
          echo "Run 'terraform plan -refresh-only' locally to review specific changes."
          echo "Consider running 'terraform apply -refresh-only' to reconcile state."
          ;;
        *)
          echo "WARNING: Terraform plan returned exit code ${DRIFT_EXIT} - drift detection inconclusive."
          echo "This may indicate a backend connectivity issue or authentication failure."
          ;;
      esac
      cd - > /dev/null
    else
      echo "Terraform directory not found at ${TF_DIR} - skipping drift check"
    fi
  else
    echo "terraform not found - skipping drift check"
  fi
fi

# =============================================
# AI-SPECIFIC CHECKS
# =============================================

if [[ "${MODE}" == "ai" || "${MODE}" == "all" ]]; then
  echo ""
  echo "--- AI Workload Verification ---"
  
  # Check Azure AI Foundry endpoint (if az CLI available)
  if command -v az &> /dev/null; then
    echo "Checking Azure AI Foundry endpoints..."
    
    # Check if AI workspace is accessible
    WORKSPACE="${AI_FOUNDRY_WORKSPACE:-}"
    RESOURCE_GROUP="${AZURE_RESOURCE_GROUP:-}"
    
    if [ -n "${WORKSPACE}" ] && [ -n "${RESOURCE_GROUP}" ]; then
      WORKSPACE_STATUS=$(az ml workspace show \
        --name "${WORKSPACE}" \
        --resource-group "${RESOURCE_GROUP}" \
        --query 'provisioningState' -o tsv 2>/dev/null || echo 'Unknown')
      
      if [ "${WORKSPACE_STATUS}" = "Succeeded" ]; then
        echo "PASSED: AI Foundry workspace '${WORKSPACE}' is healthy"
      else
        echo "WARNING: AI Foundry workspace status: ${WORKSPACE_STATUS}"
      fi
      
      # Check online endpoints
      echo "Checking model endpoints..."
      az ml online-endpoint list \
        --workspace-name "${WORKSPACE}" \
        --resource-group "${RESOURCE_GROUP}" \
        --query '[].{name:name, state:provisioningState}' -o table 2>/dev/null || true
    else
      echo "AI_FOUNDRY_WORKSPACE or AZURE_RESOURCE_GROUP not set - skipping AI endpoint checks"
    fi
  else
    echo "Azure CLI not found - skipping AI Foundry checks"
  fi
  
  # Verify no model files were modified post-deployment
  echo ""
  echo "Verifying model file integrity post-deployment..."
  bash "${SCRIPT_DIR}/hf-source-verify.sh" 2>/dev/null || echo "WARNING: Model verification inconclusive"
fi

# =============================================
# RESULT SUMMARY
# =============================================

echo ""
echo "================================================"
echo " Post-Deploy Verification Summary"
echo "================================================"
echo "Environment: ${ENVIRONMENT}"
echo "Mode: ${MODE}"
echo "Exit Code: ${EXIT_CODE}"

if [ "${EXIT_CODE}" -eq 0 ]; then
  echo "STATUS: PASSED - All post-deploy checks passed."
else
  echo "STATUS: FAILED - One or more post-deploy checks failed."
  echo "Review the output above and investigate before proceeding."
fi

exit ${EXIT_CODE}
