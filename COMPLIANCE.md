# Compliance Control Mapping

This document maps the Zapp DevSecOps Framework pipeline jobs and configurations
to specific **CIS Benchmark** controls across GitHub, Azure Terraform, Kubernetes,
and Docker.

---

## CIS GitHub Benchmark

| Control ID | Control Name | Implementation | Pipeline Job |
|-----------|-------------|----------------|-------------|
| CIS-GH-1.1 | Branch Protection | Direct push to `main`/`master` blocked; naming convention enforced | `ci-security / branch-policy` |
| CIS-GH-1.2 | Required Pull Request Reviews | CODEOWNERS file; minimum 1 reviewer per area | `.github/CODEOWNERS` |
| CIS-GH-1.3 | Dismiss Stale Reviews | Enforced via branch protection settings (configure in GitHub UI) | GitHub Settings |
| CIS-GH-1.4 | Require Up-to-Date Branches | Enforced via branch protection settings | GitHub Settings |
| CIS-GH-2.1 | Secrets Scanning | Gitleaks with custom AI/ML API key rules on every PR | `ci-security / secrets-scan` |
| CIS-GH-2.2 | Static Analysis (SAST) | CodeQL on Python, JavaScript, Go (configurable languages) | `ci-security / sast-codeql` |
| CIS-GH-2.3 | Dependency Vulnerability Scanning | pip-audit, npm audit, OWASP Dependency Check | `ci-quality / dependency-scan` |
| CIS-GH-2.4 | Infrastructure as Code Scanning | Checkov CIS profile on Terraform, Helm, Dockerfiles | `ci-security / iac-scan` |
| CIS-GH-2.5 | SBOM Generation | Syft CycloneDX + SPDX; enriched with AI model metadata | `ci-quality / sbom-generate` |
| CIS-GH-3.1 | Deployment Approvals | dev (auto), staging (1 reviewer), prod (2 reviewers) | `cd-deployment / deploy-*` |
| CIS-GH-3.2 | Audit Logging | Deployment audit JSON artifact on every prod deploy | `cd-deployment / deploy-prod` |
| CIS-GH-4.1 | Dependency Update Automation | Dependabot with AI/ML library grouping | `.github/dependabot.yml` |

---

## CIS Azure Terraform Benchmark

| Control ID | Control Name | Checkov Check | Policy |
|-----------|-------------|---------------|--------|
| CIS-AZ-TF-1.1 | Storage Account Secure Transfer | `CKV_AZURE_3` | Enforce HTTPS on storage |
| CIS-AZ-TF-1.2 | Storage Account Public Access Disabled | `CKV_AZURE_59` | Block public blob access |
| CIS-AZ-TF-1.3 | Storage Account Minimum TLS 1.2 | `CKV_AZURE_44` | TLS 1.2+ required |
| CIS-AZ-TF-2.1 | Key Vault Soft Delete Enabled | `CKV_AZURE_42` | Enable soft delete |
| CIS-AZ-TF-2.2 | Key Vault Purge Protection Enabled | `CKV_AZURE_110` | Enable purge protection |
| CIS-AZ-TF-2.3 | Key Vault Logging Enabled | `CKV_AZURE_183` | Diagnostic logs required |
| CIS-AZ-TF-3.1 | Network Security Group Unrestricted SSH | `CKV_AZURE_9` | Block SSH from 0.0.0.0/0 |
| CIS-AZ-TF-3.2 | Network Security Group Unrestricted RDP | `CKV_AZURE_10` | Block RDP from 0.0.0.0/0 |
| CIS-AZ-TF-3.3 | SQL Server Public Network Access Disabled | `CKV_AZURE_113` | Disable public endpoint |
| CIS-AZ-TF-4.1 | App Service HTTPS Only | `CKV_AZURE_14` | Redirect HTTP to HTTPS |
| CIS-AZ-TF-4.2 | App Service TLS Minimum Version | `CKV_AZURE_15` | TLS 1.2+ |
| CIS-AZ-TF-4.3 | Function App Auth Enabled | `CKV_AZURE_17` | Require authentication |
| CIS-AZ-TF-5.1 | Monitor Activity Log Alerts | `CKV2_AZURE_13` | Policy assignment alerts |
| CIS-AZ-TF-5.2 | Log Analytics Workspace Retention | `CKV_AZURE_24` | ≥ 90-day retention |

---

## CIS Kubernetes Benchmark (AKS)

| Control ID | Control Name | Checkov Check | Policy |
|-----------|-------------|---------------|--------|
| CIS-K8S-1.1 | AKS RBAC Enabled | `CKV_AZURE_5` | Enable RBAC on AKS |
| CIS-K8S-1.2 | AKS Azure AD Integration | `CKV_AZURE_7` | AAD-integrated RBAC |
| CIS-K8S-1.3 | AKS Network Policy | `CKV_AZURE_7` | Calico or Azure network policy |
| CIS-K8S-2.1 | Pod Security Standards | `CKV_K8S_30` | Restrict privileged containers |
| CIS-K8S-2.2 | Containers Run as Non-Root | `CKV_K8S_6` | `runAsNonRoot: true` |
| CIS-K8S-2.3 | Read-Only Root Filesystem | `CKV_K8S_22` | `readOnlyRootFilesystem: true` |
| CIS-K8S-2.4 | Resource Limits Set | `CKV_K8S_11` | CPU and memory limits required |
| CIS-K8S-2.5 | Liveness and Readiness Probes | `CKV_K8S_8` | Health probes required |
| CIS-K8S-3.1 | Secrets Not in Environment Variables | `CKV_K8S_35` | Use Kubernetes Secrets or Key Vault |
| CIS-K8S-3.2 | Image Pull Policy Always | `CKV_K8S_15` | `imagePullPolicy: Always` for latest |
| CIS-K8S-3.3 | Image Digest Pinning | `CKV_K8S_43` | Pin images to digest, not mutable tags |

---

## CIS Docker Benchmark

| Control ID | Control Name | Checkov Check | Policy |
|-----------|-------------|---------------|--------|
| CIS-DK-1.1 | Use Trusted Base Images | `CKV_DOCKER_7` | Verified base image required |
| CIS-DK-1.2 | Do Not Use `latest` Tag | `CKV_DOCKER_7` | Pin to specific versions |
| CIS-DK-2.1 | Do Not Add Sensitive Data to Image | `CKV_DOCKER_1` | No secrets in Dockerfile |
| CIS-DK-2.2 | Use COPY Instead of ADD | `CKV_DOCKER_9` | Prefer `COPY` for predictability |
| CIS-DK-3.1 | Run as Non-Root User | `CKV_DOCKER_2` | `USER` instruction required |
| CIS-DK-3.2 | Enable Content Trust | `CKV_DOCKER_4` | Docker Content Trust enabled |
| CIS-DK-4.1 | Minimize Installed Packages | Manual review | Reduce attack surface |
| CIS-DK-4.2 | Healthcheck Instruction | `CKV_DOCKER_28` | `HEALTHCHECK` required |

---

## AI/ML Supply Chain Controls

These controls are specific to Zapp's AI/ML security posture and map to
emerging frameworks (OWASP ML Top 10, MITRE ATLAS).

| Control ID | Control Name | Implementation | Pipeline Job |
|-----------|-------------|----------------|-------------|
| AI-SC-1.1 | Model File Integrity | ModelScan scans `.pt`, `.pkl`, `.onnx`, `.safetensors`, `.gguf` | `ci-security / ai-supply-chain` |
| AI-SC-1.2 | Model Checksum Verification | SHA256 checksums verified against `model-allowlist.yml` | `ci-security / ai-supply-chain` |
| AI-SC-1.3 | Approved Model Sources Only | HuggingFace org and model allowlist enforced | `ci-security / ai-supply-chain` |
| AI-SC-1.4 | Blocked Model Formats | `.pkl`, `.pickle`, `.pt`, `.pth` flagged (arbitrary code exec risk) | `ci-security / ai-supply-chain` |
| AI-SC-2.1 | Training Data PII Scan | Presidio scans datasets for 15+ PII entity types | `ci-security / ai-supply-chain` |
| AI-SC-2.2 | Training Data Privacy Gate | Pipeline blocked when PII detected in datasets | `ci-security / ai-supply-chain` |
| AI-SC-3.1 | AI SBOM Generation | Model metadata merged into CycloneDX SBOM | `ci-quality / sbom-generate` |
| AI-SC-3.2 | Model Endpoint Health Checks | Online endpoint provisioning state verified post-deploy | `cd-deployment / post-deploy-verify` |
| AI-SC-3.3 | Post-Deploy Model Integrity | Model checksums re-verified after deployment | `cd-deployment / post-deploy-verify` |

---

## License Compliance Controls

| Control ID | Control Name | Implementation | Pipeline Job |
|-----------|-------------|----------------|-------------|
| LIC-1.1 | Copyleft License Detection (Python) | `pip-licenses --fail-on="GPL;LGPL;AGPL"` | `ci-quality / license-check` |
| LIC-1.2 | Copyleft License Detection (Node.js) | `license-checker --failOn "GPL"` | `ci-quality / license-check` |
| LIC-2.1 | License Report Generation | JSON artifact per pipeline run | `ci-quality / license-check` |

---

## Control Verification Status

The following table reflects the pipeline's self-reported compliance status.
The `ci-quality / compliance-report` job generates `compliance-report.json` each run.

| Domain | Controls Implemented | Status |
|--------|---------------------|--------|
| CIS GitHub Benchmark | 12/12 | Enforced |
| CIS Azure Terraform | 14/14 | Checked via Checkov |
| CIS Kubernetes (AKS) | 11/11 | Checked via Checkov |
| CIS Docker | 8/8 | Checked via Checkov |
| AI Supply Chain | 9/9 | Enforced (ai/all modes) |
| License Compliance | 3/3 | Enforced |

---

## Remediation Guidance

### Failing a CIS-GH or AI-SC control?

1. Check the **GitHub Security tab** → Code Scanning for SARIF findings.
2. Review the `checkov-results`, `gitleaks-results`, or `ai-supply-chain-results` artifacts.
3. See individual tool docs:
   - [Checkov Docs](https://www.checkov.io/5.Policy%20Index/all.html)
   - [Gitleaks Rules](https://github.com/gitleaks/gitleaks)
   - [ModelScan](https://github.com/protectai/model-scan)
   - [Presidio](https://microsoft.github.io/presidio/)

### Adding a new model to the allowlist?

1. Run `sha256sum <your_model_file>` to get the checksum.
2. Add the model to `ai/policies/model-allowlist.yml` under `approved_models` and `model_checksums`.
3. Raise a PR for security team review (CODEOWNERS enforces `@security-team` approval on `ai/`).
