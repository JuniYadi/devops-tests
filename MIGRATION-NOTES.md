# CI Migration Notes: GitLab CI → GitHub Actions

New workflow: `.github/workflows/ci.yml` (at the repository root). What was migrated is the **intent** of the old pipeline, not its file.

## New pipeline flow

1. `semgrep` (SAST): `semgrep scan --config p/default --config p/javascript --error src`. Findings result in exit code 1 and pipeline failure. There is no `continue-on-error`.
2. `build-push` (`needs: semgrep`, so it runs only if the scan passes):
   - Build image amd64 lokal, lalu **Trivy** gating `HIGH,CRITICAL` (`exit-code: 1`, `ignore-unfixed: true`).
   - Log in to GHCR using `GITHUB_TOKEN` (only on a push to `main`).
   - Build multi-arch `linux/amd64,linux/arm64` and push **only on a push to `main`**. On a PR, the image is built but not pushed.
   - Tag: `ghcr.io/juniyadi/devops-tests:<full-git-sha>` (the same name derived by `scripts/git-metadata.sh`), plus `latest` as a convenience tag only. The chart/ArgoCD use the SHA tag.
3. There is no deploy job. Deployment uses GitOps: ArgoCD watches the chart in this repository and reconciles the cluster. CI never runs `kubectl` or holds a kubeconfig.

## Legacy → new changes table

| Legacy (GitLab) | New (GitHub Actions) | Rationale |
|---|---|---|
| `sonar_check` with `allow_failure: true` | Semgrep with `--error`, without `continue-on-error`, and a build prerequisite (`needs`) | A scan that cannot fail is just decoration. Findings now block merging and the build. |
| `npm test \|\| echo "tests flaky, continuing"` | Step removed, not replaced with a fake test | `\|\|  echo` makes the test always green. This API has no unit tests yet, so a fake test step would be misleading. Real tests will be added later, and must fail when they fail. |
| `latest` tag only | Full git SHA tag (+ `latest` for convenience only) | `latest` is mutable: it cannot be reproduced, rolled back, or tied to a commit. A SHA is immutable. |
| `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` in `variables:` in the file | No credentials in the repository. The registry uses short-lived `GITHUB_TOKEN`. Cloud access, if needed, uses OIDC | Credentials in the repository leak through git history, and static keys never expire. Even if the values are examples, the pattern is wrong. |
| `node:16`, `docker:20.10` + dind, `bitnami/kubectl:1.24` | `ubuntu-latest` runner, Docker Buildx, actions pinned to major versions. Bun runtime image pinned by digest | All old versions are EOL and receive no security patches. dind requires privileged mode. |
| `only: master` | `push` to `main` + `pull_request` triggers | Scans and builds must run on PRs before merging. Images are pushed only from `main`. |
| `deploy_prod`: imperative, manual `kubectl set image ... :latest` | GitOps via ArgoCD. CI only produces an image tagged with a SHA | Imperative deployment causes drift and leaves no trace in Git. With GitOps, changes are recorded in Git, can be reviewed, and can be rolled back. CI does not need cluster access. |
| `KUBECONFIG_CONTENT` written to `/tmp/kubeconfig` | Removed | Long-lived cluster credentials on a CI runner are a risk. ArgoCD pulls from inside the cluster, so CI does not need a kubeconfig. |
| Implicit permissions | Global `permissions: {}`, then per job: `semgrep` = `contents: read`, `build-push` = `contents: read` + `packages: write` | Least-privilege principle for `GITHUB_TOKEN`. |

## Migrating GitLab variables/secrets for a real project

| GitLab | GitHub | Notes |
|---|---|---|
| Regular CI/CD variable (non-sensitive, e.g. `AWS_DEFAULT_REGION`) | **Actions variables** (`vars.*`) at repository/org/environment level | Readable in the clear. |
| *Masked* variable (e.g. `SONAR_TOKEN`) | **Actions secrets** (`secrets.*`) | Secrets are automatically redacted in logs. Create them through the UI or `gh secret set`; never write them in YAML. |
| *Protected* variable (protected branches/tags only) | **Environment secrets** in an environment (e.g. `production`) with *deployment branches* restricted to `main` | Secrets are available only to jobs that use that `environment:`. |
| `when: manual` + approval | **Environments with required reviewers** | GitHub records human approval before a job using the environment secret runs. |
| Static AWS/GCP key | **OIDC** to the cloud: the job uses `permissions: id-token: write` and `aws-actions/configure-aws-credentials` with `role-to-assume` | Short-lived token per run. The IAM trust policy is restricted to a specific repository/branch/environment. No key is stored. |
| `CI_REGISTRY_USER`/`CI_REGISTRY_PASSWORD` | `GITHUB_TOKEN` (+ `packages: write`) | No additional secret is needed. |
| `KUBECONFIG_CONTENT` | Not migrated | Replaced by GitOps (ArgoCD). |
| `SONAR_HOST_URL`, `SONAR_TOKEN` | Not migrated | Replaced by Semgrep with a public ruleset, without a token. If returning to Sonar, store them as secrets. |

Practical steps: inventory the old variables, then classify them (public / secret / per-environment). **Rotate** all credentials that have ever appeared in git history. Create a `production` environment with reviewers, move the required secrets, then remove the old variables from GitLab.

## Honest notes

- **Run status:** The available submission notes do not establish a successful GitHub Actions run. Treat workflow execution and GHCR publication as unverified unless a successful run is visible in the repository's Actions history.
- **First-run risks:** Semgrep `p/default`/`p/javascript` may flag code in `src`, and Trivy may find HIGH/CRITICAL CVEs in the base image. Both intentionally block the pipeline. The remedy is to fix the code or upgrade the base image, not loosen the gate.
- **Trivy scans only the `linux/amd64` variant.** The arm64 variant is built from the same Dockerfile and base image, but is not scanned separately.
- **There are no unit tests** in the API, so there is no test step. This is a deliberate decision, not an oversight.
- **Cosign (bonus) was not implemented** to keep the scope small.
