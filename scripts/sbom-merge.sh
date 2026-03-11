#!/usr/bin/env bash
# sbom-merge.sh
# Merges AI model metadata from the model allowlist into the CycloneDX SBOM.
# Discovers model files in the repo, computes SHA256 checksums, and adds them
# as CycloneDX machine-learning-model components.
# Usage: ./scripts/sbom-merge.sh [input-sbom.json] [output-sbom.json]
# CIS Control: CIS-SUP-1.1 - SBOM Generation (AI Supply Chain enrichment)

set -euo pipefail

INPUT_SBOM="${1:-sbom-cyclonedx.json}"
OUTPUT_SBOM="${2:-sbom-cyclonedx-merged.json}"
ALLOWLIST_FILE="ai/policies/model-allowlist.yml"

echo ""
echo "================================================"
echo " Zapp DevSecOps - SBOM Model Metadata Merger"
echo "================================================"
echo "Input SBOM:  ${INPUT_SBOM}"
echo "Output SBOM: ${OUTPUT_SBOM}"
echo "Allowlist:   ${ALLOWLIST_FILE}"
echo ""

# Ensure jq is available
if ! command -v jq &>/dev/null; then
  echo "Installing jq..."
  apt-get install -qq -y jq >/dev/null 2>&1 || brew install jq >/dev/null 2>&1 || true
fi

# Ensure Python dependencies are available
pip install pyyaml --quiet 2>/dev/null || true

# Create a minimal SBOM skeleton if input doesn't exist yet
if [ ! -f "${INPUT_SBOM}" ]; then
  echo "WARNING: Input SBOM not found at ${INPUT_SBOM} - creating minimal skeleton."
  cat > "${INPUT_SBOM}" << SBOMEOF
{
  "bomFormat": "CycloneDX",
  "specVersion": "1.5",
  "version": 1,
  "metadata": {
    "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
    "tools": [{"vendor": "Zapp DevSecOps", "name": "sbom-merge.sh", "version": "1.0.0"}]
  },
  "components": []
}
SBOMEOF
fi

# Validate input SBOM is valid JSON
if ! jq empty "${INPUT_SBOM}" 2>/dev/null; then
  echo "ERROR: ${INPUT_SBOM} is not valid JSON."
  exit 1
fi

# Python script: discovers model files, computes checksums, merges into SBOM
cat > /tmp/sbom_merge.py << 'PYEOF'
#!/usr/bin/env python3
"""
Merges AI/ML model file metadata into a CycloneDX SBOM.
Adds each discovered model file as a machine-learning-model component
with SHA-256 hash, source approval status, and checksum verification status.
"""
import sys
import json
import os
import hashlib
import shutil
from datetime import datetime, timezone

try:
    import yaml
except ImportError:
    print("ERROR: pyyaml not installed. Run: pip install pyyaml")
    sys.exit(1)


def compute_sha256(filepath: str) -> str | None:
    sha256 = hashlib.sha256()
    try:
        with open(filepath, 'rb') as f:
            for chunk in iter(lambda: f.read(65536), b''):
                sha256.update(chunk)
        return sha256.hexdigest()
    except OSError as e:
        print(f"  WARNING: Could not hash {filepath}: {e}")
        return None


def load_json(path: str) -> dict:
    with open(path, 'r') as f:
        return json.load(f)


def save_json(data: dict, path: str) -> None:
    with open(path, 'w') as f:
        json.dump(data, f, indent=2)


def load_allowlist(path: str) -> dict:
    if not os.path.exists(path):
        print(f"  WARNING: Allowlist not found at {path} - proceeding without source approval checks.")
        return {}
    with open(path, 'r') as f:
        return yaml.safe_load(f) or {}


def find_model_files() -> list[str]:
    extensions = {'.safetensors', '.gguf', '.pt', '.pth', '.onnx', '.bin', '.pkl', '.pickle'}
    found = []
    for root, dirs, files in os.walk('.'):
        dirs[:] = [d for d in dirs if d not in {'.git', '__pycache__', 'node_modules'}]
        for f in files:
            if os.path.splitext(f)[1].lower() in extensions:
                found.append(os.path.join(root, f))
    return sorted(found)


def is_source_approved(model_filename: str, allowlist: dict) -> bool:
    approved_models = allowlist.get('approved_models', [])
    # Match by file basename against the last path segment of approved model entries
    base = os.path.splitext(model_filename)[0].lower()
    for entry in approved_models:
        if entry.split('/')[-1].lower() in base or base in entry.lower():
            return True
    return False


def build_component(model_path: str, allowlist: dict) -> dict:
    filename = os.path.basename(model_path)
    ext = os.path.splitext(filename)[1].lower()
    actual_hash = compute_sha256(model_path)
    registered_checksums = allowlist.get('model_checksums', {})
    registered_hash = registered_checksums.get(filename)

    # Determine checksum status
    if registered_hash is None:
        checksum_status = "unregistered"
    elif actual_hash and actual_hash == registered_hash:
        checksum_status = "verified"
    else:
        checksum_status = "mismatch"

    source_approved = is_source_approved(filename, allowlist)

    hashes = []
    if actual_hash:
        hashes.append({"alg": "SHA-256", "content": actual_hash})

    blocked_formats = set(allowlist.get('blocked_formats', []))
    format_status = "blocked" if ext in blocked_formats else "allowed"

    return {
        "type": "machine-learning-model",
        "bom-ref": f"ml-model:{filename}",
        "name": filename,
        "version": "unknown",
        "description": f"AI/ML model file discovered at: {model_path}",
        "hashes": hashes,
        "properties": [
            {"name": "zapp:model:path",             "value": model_path},
            {"name": "zapp:model:format",           "value": ext},
            {"name": "zapp:model:format_status",    "value": format_status},
            {"name": "zapp:model:checksum_status",  "value": checksum_status},
            {"name": "zapp:model:source_approved",  "value": str(source_approved).lower()},
            {"name": "zapp:model:scan_timestamp",   "value": datetime.now(timezone.utc).isoformat()},
        ]
    }


def merge(sbom_path: str, output_path: str, allowlist_path: str) -> int:
    print(f"Loading SBOM:     {sbom_path}")
    sbom = load_json(sbom_path)

    print(f"Loading allowlist: {allowlist_path}")
    allowlist = load_allowlist(allowlist_path)

    model_files = find_model_files()
    if not model_files:
        print("No model files found - SBOM unchanged.")
        shutil.copy(sbom_path, output_path)
        return 0

    print(f"Discovered {len(model_files)} model file(s):")
    for mf in model_files:
        print(f"  {mf}")
    print()

    if 'components' not in sbom:
        sbom['components'] = []

    existing_refs = {c.get('bom-ref', '') for c in sbom['components']}
    added = 0
    skipped = 0

    for model_path in model_files:
        component = build_component(model_path, allowlist)
        ref = component['bom-ref']
        if ref in existing_refs:
            print(f"  SKIP (already in SBOM): {component['name']}")
            skipped += 1
        else:
            sbom['components'].append(component)
            existing_refs.add(ref)
            checksum_status = component['properties'][3]['value']
            source_status = component['properties'][4]['value']
            print(f"  ADDED: {component['name']} | checksum={checksum_status} | approved={source_status}")
            added += 1

    # Annotate SBOM metadata with merge info
    if 'metadata' not in sbom:
        sbom['metadata'] = {}
    props = sbom['metadata'].setdefault('properties', [])
    props.append({"name": "zapp:sbom:model_components_added",  "value": str(added)})
    props.append({"name": "zapp:sbom:model_components_skipped","value": str(skipped)})
    props.append({"name": "zapp:sbom:merge_timestamp",         "value": datetime.now(timezone.utc).isoformat()})
    props.append({"name": "zapp:sbom:allowlist",               "value": allowlist_path})

    save_json(sbom, output_path)
    print()
    print(f"Merge complete: {added} component(s) added, {skipped} skipped.")
    print(f"Output saved:   {output_path}")
    return 0


if __name__ == '__main__':
    sbom_in   = sys.argv[1] if len(sys.argv) > 1 else 'sbom-cyclonedx.json'
    sbom_out  = sys.argv[2] if len(sys.argv) > 2 else 'sbom-cyclonedx-merged.json'
    allow     = sys.argv[3] if len(sys.argv) > 3 else 'ai/policies/model-allowlist.yml'
    sys.exit(merge(sbom_in, sbom_out, allow))
PYEOF

python /tmp/sbom_merge.py "${INPUT_SBOM}" "${OUTPUT_SBOM}" "${ALLOWLIST_FILE}"

echo ""
echo "================================================"
echo "SBOM merge complete. Output: ${OUTPUT_SBOM}"
echo "================================================"
