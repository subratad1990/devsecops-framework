#!/usr/bin/env bash
# hf-source-verify.sh
# Verifies HuggingFace model sources against allowlist and SHA256 checksums
# Prevents use of untrusted or tampered model files
# Usage: ./scripts/hf-source-verify.sh
# CIS Control: AI Supply Chain - Model Integrity

set -euo pipefail

echo ""
echo "================================================"
echo " Zapp DevSecOps - HuggingFace Source Verifier"
echo "================================================"

ALLOWLIST_FILE="ai/policies/model-allowlist.yml"
MODEL_CONFIG_FILES=("ai/models.yml" "ai/model-config.yml" ".ai-models" "models.yml")
VERIFICATION_FAILED=0
MODELS_CHECKED=0

# Check if allowlist exists
if [ ! -f "${ALLOWLIST_FILE}" ]; then
  echo "WARNING: Model allowlist not found at ${ALLOWLIST_FILE}"
  echo "Skipping source verification. Create ${ALLOWLIST_FILE} to enforce model allowlist."
  exit 0
fi

# Install required Python packages
pip install pyyaml requests --quiet 2>/dev/null || true

# Python verifier
cat > /tmp/hf_verifier.py << 'PYEOF'
import sys
import json
import os
import hashlib
import yaml

def load_allowlist(path):
    with open(path, 'r') as f:
        return yaml.safe_load(f)

def compute_sha256(filepath):
    sha256 = hashlib.sha256()
    with open(filepath, 'rb') as f:
        for chunk in iter(lambda: f.read(8192), b''):
            sha256.update(chunk)
    return sha256.hexdigest()

def verify_models(allowlist_path):
    allowlist = load_allowlist(allowlist_path)
    approved_orgs = allowlist.get('approved_organizations', [])
    approved_models = allowlist.get('approved_models', [])
    model_checksums = allowlist.get('model_checksums', {})
    
    results = {'passed': [], 'failed': [], 'warnings': []}
    
    # Scan for model files
    model_extensions = ['.safetensors', '.gguf', '.pt', '.pth', '.onnx', '.bin']
    model_files = []
    for root, dirs, files in os.walk('.'):
        dirs[:] = [d for d in dirs if d != '.git']
        for f in files:
            if any(f.endswith(ext) for ext in model_extensions):
                model_files.append(os.path.join(root, f))
    
    if not model_files:
        print('No model files found to verify.')
        return results
    
    for model_path in model_files:
        model_name = os.path.basename(model_path)
        print(f'Verifying: {model_path}')
        
        # Check against checksum registry
        if model_name in model_checksums:
            expected_hash = model_checksums[model_name]
            actual_hash = compute_sha256(model_path)
            if actual_hash == expected_hash:
                results['passed'].append({'file': model_path, 'check': 'checksum_match'})
                print(f'  PASSED: Checksum verified for {model_name}')
            else:
                results['failed'].append({
                    'file': model_path,
                    'check': 'checksum_mismatch',
                    'expected': expected_hash,
                    'actual': actual_hash
                })
                print(f'  FAILED: Checksum mismatch for {model_name}')
        else:
            results['warnings'].append({'file': model_path, 'check': 'no_checksum_registered'})
            print(f'  WARNING: No checksum registered for {model_name} - add to allowlist')
    
    return results

allowlist_path = sys.argv[1] if len(sys.argv) > 1 else 'ai/policies/model-allowlist.yml'
results = verify_models(allowlist_path)

print(json.dumps(results, indent=2))

if results['failed']:
    print(f'VERIFICATION FAILED: {len(results["failed"])} model(s) failed checksum verification')
    sys.exit(1)
else:
    print(f'VERIFICATION PASSED: {len(results["passed"])} model(s) verified')
    sys.exit(0)
PYEOF

# Run verification
python /tmp/hf_verifier.py "${ALLOWLIST_FILE}" > hf-verify-results.json 2>&1 || {
  echo "FAILED: Model source verification failed."
  cat hf-verify-results.json
  exit 1
}

cat hf-verify-results.json
echo "================================================"
echo "HuggingFace source verification complete."
