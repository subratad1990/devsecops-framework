# Security Policy

## Supported Versions

| Version | Supported |
|---------|-----------|
| main | Yes |
| < 1.0 | No |

## Reporting a Vulnerability

**Do NOT open a public GitHub issue for security vulnerabilities.**

Please report security vulnerabilities by emailing: **security@zappsec.io**

Include the following in your report:
- Description of the vulnerability
- Steps to reproduce
- Potential impact
- Suggested fix (if known)

We will respond within **72 hours** and aim to release a fix within **14 days** for critical issues.

## Security Controls in This Framework

### Secrets Management
- All secrets stored in GitHub Encrypted Secrets or Azure Key Vault
- Gitleaks scans all commits for exposed credentials
- Custom rules for AI API keys (OpenAI, HuggingFace, Anthropic, Azure)
- No hardcoded credentials in any pipeline or config file

### Code Security
- CodeQL SAST scanning on every PR (Python, JavaScript, Go)
- CRITICAL and HIGH findings block PR merges
- All SAST findings uploaded to GitHub Security tab

### Infrastructure Security
- Checkov enforces CIS Benchmark controls on all Terraform and Helm
- Misconfigurations (public storage, open NSGs) block pipeline
- Azure OIDC authentication - no long-lived credentials in CI/CD

### AI/ML Supply Chain Security
- ModelScan checks model files for malicious code before use
- Microsoft Presidio scans training datasets for PII
- HuggingFace model sources verified against approved allowlist
- SHA256 checksums validate model file integrity

### Branch & Deployment Security
- Direct push to main/master is blocked
- All changes require PR with code review
- Branch naming convention enforced (feature/*, fix/*, release/*, hotfix/*)
- Production deployments require 2 approvals
- SBOM generated for every release

## Compliance

This framework implements controls mapped to:
- CIS GitHub Benchmark
- CIS Azure Terraform Benchmark
- CIS Kubernetes Benchmark
- CIS Docker Benchmark

See [COMPLIANCE.md](COMPLIANCE.md) for detailed control mapping.
