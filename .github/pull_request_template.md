## Pull Request Description

<!-- Provide a concise description of what this PR does -->

## Type of Change

- [ ] Feature (new functionality)
- [ ] Bug fix (non-breaking change that fixes an issue)
- [ ] Infrastructure change (Terraform / Helm)
- [ ] AI workload change (model, dataset, agent)
- [ ] Security fix
- [ ] Documentation update
- [ ] Breaking change

## Related Issues

Closes #

---

## Security Checklist

### Secrets & Credentials
- [ ] No hardcoded secrets, API keys, or passwords in code
- [ ] No OpenAI / HuggingFace / Anthropic / Azure API keys in code
- [ ] All secrets are stored in GitHub Secrets or Azure Key Vault
- [ ] No credentials in test files, notebooks, or configs

### Code Security
- [ ] CodeQL scan passed (no CRITICAL/HIGH findings)
- [ ] Gitleaks scan passed (no secrets detected)
- [ ] Dependencies reviewed for known CVEs
- [ ] No `eval()`, `exec()`, or dynamic code execution with user input

### Infrastructure (if IaC changes)
- [ ] Checkov scan passed (no CRITICAL/HIGH findings)
- [ ] No public-facing storage accounts or blobs
- [ ] No unrestricted inbound rules (0.0.0.0/0) in NSG/firewall
- [ ] Encryption at rest and in transit enabled
- [ ] Key Vault used for all sensitive config values
- [ ] Private endpoints used where applicable
- [ ] RBAC / least privilege applied to all resources
- [ ] Resource tags applied (environment, owner, cost-center)

### AI Workloads (if AI changes)
- [ ] Model files scanned with ModelScan (no malicious code)
- [ ] Model source verified against approved allowlist
- [ ] Training datasets scanned for PII (Presidio)
- [ ] No hardcoded model endpoints or API keys
- [ ] Azure Managed Identity used for model authentication
- [ ] Agent tool calls restricted to approved allowlist
- [ ] RAG documents sanitized before ingestion

### Kubernetes / Helm (if k8s changes)
- [ ] Resource limits (CPU/memory) set on all containers
- [ ] Containers do not run as root
- [ ] Image tag is pinned (no `latest`)
- [ ] Network policies configured
- [ ] Secrets mounted via Key Vault CSI driver, not env vars
- [ ] Liveness and readiness probes configured

### Compliance
- [ ] CIS Benchmark checks pass
- [ ] SBOM generated and attached
- [ ] No GPL/LGPL/AGPL licenses introduced in dependencies

---

## Test Evidence

<!-- Attach screenshots, logs, or test output as evidence -->

## Deployment Notes

<!-- Any special deployment steps, config changes, or migration notes -->

## Rollback Plan

<!-- How to roll back this change if it causes issues in production -->
