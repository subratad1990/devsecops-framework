# Zapp DevSecOps Framework

A reusable, mode-aware DevSecOps framework for GitHub Actions. Provides three core
reusable pipelines covering security scanning, quality checks, and deployments for
both **regular infrastructure** and **AI/ML workloads** on Azure.

---

## Architecture

```
zapp-devsecops-framework     (this repo - security engine)
       |
       +-- called by --> zapp-infra-template   (regular infra deployments)
       |
       +-- called by --> zapp-ai-template      (AI/ML workload deployments)
```

---

## The Three Pipelines

### 1. `ci-security.yml` - Security CI
Runs first on every PR and push. Blocks merges on CRITICAL/HIGH findings.

| Job | Tool | Mode |
|----|------|------|
| Branch Policy | Custom script | All |
| Secrets Scan | Gitleaks + AI key rules | All |
| SAST | CodeQL (Python, JS, Go) | ai/app/all |
| IaC Scan | Checkov (CIS Benchmark) | infra/ai/all |
| AI Supply Chain | ModelScan + Presidio + HF verify | ai/all |
| Security Gate | SARIF parser | All |

### 2. `ci-quality.yml` - Quality & Compliance CI
Runs after security pipeline passes.

| Job | Tool | Mode |
|----|------|------|
| Dependency Scan | OWASP + pip-audit + npm audit | All |
| SBOM Generation | Syft (CycloneDX + SPDX) | All |
| License Check | pip-licenses + license-checker | All |
| CIS Compliance Report | Custom + artifact | All |

### 3. `cd-deployment.yml` - Deployment CD
Called by your own pipeline. Environment-gated deployments.

| Environment | Approval | Terraform | Helm |
|----|------|------|------|
| dev | Auto | Plan + Apply | Upgrade |
| staging | 1 reviewer | Plan + Apply | Upgrade |
| prod | 2 reviewers | Plan + Apply | Upgrade |

---

## Quick Start

### Option A: Use a template repo

Pick the right template for your project:

- **Regular infrastructure**: Use [zapp-infra-template](https://github.com/subratad1990/devsecops-infra-framework)
- **AI/ML workloads**: Use [zapp-ai-template](https://github.com/subratad1990/devsecops-ai-framework)

Click the green **"Use this template"** button on either repo.

### Option B: Call this framework directly

Create `.github/workflows/pipeline.yml` in your repo:

```yaml
name: My Pipeline

on:
  pull_request:
    branches: [main, master]
  push:
    branches: ['feature/**', 'fix/**']

jobs:
  security:
    uses: subratad1990/devsecops-framework/.github/workflows/ci-security.yml@main
    with:
      deployment-mode: "infra"   # infra | ai | app | all
      languages: "python,javascript"
      iac-paths: "./terraform,./helm"
    secrets: inherit

  quality:
    needs: security
    uses: subratad1990/devsecops-framework/.github/workflows/ci-quality.yml@main
    with:
      deployment-mode: "infra"
    secrets: inherit

  deploy:
    needs: [security, quality]
    uses: subratad1990/devsecops-framework/.github/workflows/cd-deployment.yml@main
    with:
      deployment-mode: "infra"
      environment: "staging"
      terraform-dir: "./terraform"
      helm-chart-dir: "./helm"
      terraform-apply: "true"
    secrets: inherit
```

---

## Deployment Modes

| Mode | Secrets | SAST | IaC | AI Supply Chain |
|----|-----|-----|-----|-----|
| `infra` | Gitleaks | - | Checkov (TF+Helm) | - |
| `ai` | Gitleaks + AI keys | CodeQL | Checkov (TF+Helm+AI Foundry) | ModelScan + Presidio + HF |
| `app` | Gitleaks + AI keys | CodeQL | Checkov (Helm) | - |
| `all` | All | CodeQL | All | All |

---

## Security Gates

- **CRITICAL or HIGH findings from Gitleaks, CodeQL, or Checkov will block the PR**
- **Direct push to `main`/`master` is blocked** - PRs only
- **Branch naming enforced**: `feature/*`, `fix/*`, `release/*`, `hotfix/*`
- **Deployment approvals**: dev (auto), staging (1), prod (2)
- **All findings uploaded to GitHub Security tab** (SARIF)

---

## Required Secrets

| Secret | Required for | Description |
|----|-----|-----|
| `AZURE_CLIENT_ID` | cd-deployment | Azure OIDC client ID |
| `AZURE_TENANT_ID` | cd-deployment | Azure tenant ID |
| `AZURE_SUBSCRIPTION_ID` | cd-deployment | Azure subscription ID |
| `GITLEAKS_LICENSE` | ci-security | Gitleaks Pro license (optional) |
| `NVD_API_KEY` | ci-quality | NVD API key for OWASP (optional) |

---

## Compliance

This framework maps to **CIS Benchmark** controls:

- CIS GitHub Benchmark (branch protection, secrets scanning, SAST)
- CIS Azure Terraform Benchmark (storage, networking, Key Vault)
- CIS Kubernetes Benchmark (AKS RBAC, network policies, pod security)
- CIS Docker Benchmark (Dockerfile best practices)

See [COMPLIANCE.md](COMPLIANCE.md) for the full control mapping.

---

## Repository Structure

```
.github/
  workflows/
    ci-security.yml       # Pipeline 1: Security
    ci-quality.yml        # Pipeline 2: Quality
    cd-deployment.yml     # Pipeline 3: Deployment
  dependabot.yml          # Automated dependency updates
  CODEOWNERS              # Required reviewers
  pull_request_template.md
.gitleaks/
  gitleaks.toml           # Custom secret scanning rules
.checkov/
  config.yml              # CIS benchmark profile
ai/
  policies/
    model-allowlist.yml   # Approved AI models
scripts/
  severity-gate.sh        # SARIF parser + gate logic
  dataset-pii-scan.sh     # Presidio PII scanner
  hf-source-verify.sh     # HuggingFace model verifier
  post-deploy-verify.sh   # Post-deployment health checks
SECURITY.md
COMPLIANCE.md
README.md
```

---

## License

MIT License - see [LICENSE](LICENSE) for details.

## Security Issues

Report security vulnerabilities via [SECURITY.md](SECURITY.md).
