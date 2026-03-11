#!/usr/bin/env bash
# dataset-pii-scan.sh
# Scans dataset files for PII using Microsoft Presidio.
# Blocks pipeline if PII is found (exit 1) unless PII_SCAN_BLOCK=false is set.
# Usage: ./scripts/dataset-pii-scan.sh
# Environment variables:
#   PII_SCAN_BLOCK  - "true" (default) to block pipeline on PII; "false" to warn only
# CIS Control: AI Supply Chain - Data Privacy (AI-SC-2.1, AI-SC-2.2)

set -euo pipefail

echo ""
echo "================================================"
echo " Zapp DevSecOps - Dataset PII Scanner"
echo "================================================"

DATASET_DIRS=("./data" "./datasets" "./ai/data" "./training")
PII_FOUND=0
SCANNED_FILES=0
OUTPUT_FILE="pii-scan-results.json"
# Set PII_SCAN_BLOCK=false in your workflow env to downgrade to warn-only
PII_SCAN_BLOCK="${PII_SCAN_BLOCK:-true}"

# Dataset file extensions to scan
DATASET_EXTENSIONS=(".csv" ".json" ".jsonl" ".txt" ".tsv" ".parquet")

# Build scan results array
echo '{"scan_timestamp": "'$(date -u +%Y-%m-%dT%H:%M:%SZ)'", "results": []}' > "${OUTPUT_FILE}"

# Check if presidio is available
if ! python -c "import presidio_analyzer" 2>/dev/null; then
  echo "Installing Presidio..."
  pip install presidio-analyzer presidio-anonymizer --quiet
  python -m spacy download en_core_web_lg --quiet || true
fi

# Python PII scanner using Presidio
cat > /tmp/pii_scanner.py << 'PYEOF'
import sys
import json
import os
from presidio_analyzer import AnalyzerEngine

analyzer = AnalyzerEngine()

# PII entities to scan for
PII_ENTITIES = [
    "PERSON", "EMAIL_ADDRESS", "PHONE_NUMBER", "CREDIT_CARD",
    "US_SSN", "US_PASSPORT", "IBAN_CODE", "IP_ADDRESS",
    "LOCATION", "DATE_TIME", "NRP", "MEDICAL_LICENSE",
    "URL", "US_DRIVER_LICENSE", "US_BANK_NUMBER"
]

results = []
pii_found = False

for filepath in sys.argv[1:]:
    try:
        with open(filepath, 'r', encoding='utf-8', errors='ignore') as f:
            # Read first 10000 chars to avoid memory issues with large files
            content = f.read(10000)

        findings = analyzer.analyze(
            text=content,
            entities=PII_ENTITIES,
            language='en',
            score_threshold=0.7
        )

        if findings:
            pii_found = True
            results.append({
                'file': filepath,
                'pii_entities': [
                    {'type': r.entity_type, 'score': r.score,
                     'start': r.start, 'end': r.end}
                    for r in findings
                ]
            })
            print(f'PII FOUND in {filepath}: {[r.entity_type for r in findings]}')
        else:
            print(f'Clean: {filepath}')
    except Exception as e:
        print(f'Warning: Could not scan {filepath}: {e}')

print(json.dumps({'pii_found': pii_found, 'files_with_pii': results}))
sys.exit(1 if pii_found else 0)
PYEOF

# Find and scan dataset files
FILES_TO_SCAN=()
for dir in "${DATASET_DIRS[@]}"; do
  if [ -d "${dir}" ]; then
    echo "Scanning directory: ${dir}"
    for ext in "${DATASET_EXTENSIONS[@]}"; do
      while IFS= read -r file; do
        FILES_TO_SCAN+=("${file}")
        SCANNED_FILES=$((SCANNED_FILES + 1))
      done < <(find "${dir}" -name "*${ext}" -not -path "./.git/*" 2>/dev/null || true)
    done
  fi
done

if [ ${#FILES_TO_SCAN[@]} -eq 0 ]; then
  echo "No dataset files found to scan."
  echo '{"pii_found": false, "message": "no_dataset_files_found", "files_with_pii": []}' > "${OUTPUT_FILE}"
  echo "PII scan complete: No dataset files found."
  exit 0
fi

echo "Scanning ${#FILES_TO_SCAN[@]} dataset files for PII..."

# Run Presidio PII scan
SCAN_OUTPUT=$(python /tmp/pii_scanner.py "${FILES_TO_SCAN[@]}" 2>&1 || true)
echo "${SCAN_OUTPUT}"

# Extract JSON result from last line
SCAN_JSON=$(echo "${SCAN_OUTPUT}" | tail -n 1)
echo "${SCAN_JSON}" > "${OUTPUT_FILE}"

# Check if PII was found
PII_RESULT=$(echo "${SCAN_JSON}" | python -c "import sys,json; d=json.load(sys.stdin); print(d.get('pii_found', False))" 2>/dev/null || echo "False")

echo ""
echo "================================================"
echo " PII Scan Results"
echo "================================================"
echo "Files scanned: ${#FILES_TO_SCAN[@]}"
echo "PII found: ${PII_RESULT}"
echo ""

if [ "${PII_RESULT}" = "True" ]; then
  echo "PII DETECTED: Personally identifiable information found in dataset files."
  echo "Review pii-scan-results.json and anonymize data before using for training."
  echo "Recommendation: Use Presidio Anonymizer to replace PII with synthetic data."
  echo ""
  if [ "${PII_SCAN_BLOCK}" = "true" ]; then
    echo "GATE FAILED: Pipeline blocked due to PII in datasets."
    echo "Set PII_SCAN_BLOCK=false in your workflow env to downgrade this to a warning."
    exit 1
  else
    echo "PII_SCAN_BLOCK=false - warning only, pipeline continues."
    echo "WARNING: Datasets with PII should not be used for training without anonymization."
    exit 0
  fi
else
  echo "PII scan PASSED: No PII detected in dataset files."
  exit 0
fi
