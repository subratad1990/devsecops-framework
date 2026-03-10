#!/usr/bin/env bash
# severity-gate.sh
# Parses SARIF files and exits 1 if CRITICAL or HIGH findings are present
# Usage: ./scripts/severity-gate.sh <scan-results-directory>
# CIS Control: CIS-GH-2.1, CIS-GH-2.2, CIS-GH-2.4

set -euo pipefail

SCAN_DIR="${1:-.}"
BLOCK_SEVERITIES=("critical" "high" "error")
CRITICAL_COUNT=0
HIGH_COUNT=0
TOTAL_FINDINGS=0
EXIT_CODE=0

echo ""
echo "================================================"
echo " Zapp DevSecOps - Security Severity Gate"
echo "================================================"
echo "Scanning directory: ${SCAN_DIR}"
echo "Block on: CRITICAL, HIGH"
echo ""

# Find all SARIF files
SARIF_FILES=$(find "${SCAN_DIR}" -name '*.sarif' -not -empty 2>/dev/null || true)

if [ -z "${SARIF_FILES}" ]; then
  echo "No SARIF files found in ${SCAN_DIR}"
  echo "Gate passed (no findings to evaluate)."
  exit 0
fi

echo "Found SARIF files:"
echo "${SARIF_FILES}"
echo ""

# Process each SARIF file
while IFS= read -r sarif_file; do
  echo "--- Processing: ${sarif_file} ---"

  if ! command -v jq &> /dev/null; then
    echo "Installing jq..."
    apt-get install -qq -y jq > /dev/null 2>&1 || brew install jq > /dev/null 2>&1 || true
  fi

  # Validate SARIF is valid JSON
  if ! jq empty "${sarif_file}" 2>/dev/null; then
    echo "WARNING: ${sarif_file} is not valid JSON, skipping"
    continue
  fi

  # Count results by severity
  FILE_CRITICAL=$(jq '[.runs[]?.results[]? | select(
    (.level == "error") or
    ((.properties?.severity // .properties?."security-severity" // "0") | tonumber >= 9.0)
  )] | length' "${sarif_file}" 2>/dev/null || echo 0)

  FILE_HIGH=$(jq '[.runs[]?.results[]? | select(
    (.level == "warning") and
    ((.properties?."security-severity" // "0") | tonumber >= 7.0 and tonumber < 9.0)
  )] | length' "${sarif_file}" 2>/dev/null || echo 0)

  FILE_TOTAL=$(jq '[.runs[]?.results[]?] | length' "${sarif_file}" 2>/dev/null || echo 0)

  echo "  CRITICAL: ${FILE_CRITICAL}"
  echo "  HIGH:     ${FILE_HIGH}"
  echo "  TOTAL:    ${FILE_TOTAL}"

  CRITICAL_COUNT=$((CRITICAL_COUNT + FILE_CRITICAL))
  HIGH_COUNT=$((HIGH_COUNT + FILE_HIGH))
  TOTAL_FINDINGS=$((TOTAL_FINDINGS + FILE_TOTAL))

done <<< "${SARIF_FILES}"

echo ""
echo "================================================"
echo " Gate Evaluation Results"
echo "================================================"
echo "Total CRITICAL findings: ${CRITICAL_COUNT}"
echo "Total HIGH findings:     ${HIGH_COUNT}"
echo "Total all findings:      ${TOTAL_FINDINGS}"
echo ""

if [ "${CRITICAL_COUNT}" -gt 0 ]; then
  echo "GATE FAILED: ${CRITICAL_COUNT} CRITICAL finding(s) detected."
  echo "Merge/deployment is BLOCKED. Resolve all CRITICAL findings before proceeding."
  EXIT_CODE=1
fi

if [ "${HIGH_COUNT}" -gt 0 ]; then
  echo "GATE FAILED: ${HIGH_COUNT} HIGH finding(s) detected."
  echo "Merge/deployment is BLOCKED. Resolve all HIGH findings before proceeding."
  EXIT_CODE=1
fi

if [ "${EXIT_CODE}" -eq 0 ]; then
  echo "GATE PASSED: No CRITICAL or HIGH findings detected."
  echo "Proceeding with merge/deployment."
fi

echo "================================================"
exit ${EXIT_CODE}
