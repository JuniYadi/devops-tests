# DevOps take-home: local implementation and limitations

This repository contains a k3d harness, a Bun/Hono quote API, a Helm chart, publish/deploy/reclaim scripts, challenge-fix manifests, and Cloudflare/Karpenter IaC. Versions used: Bun 1.4.5, Hono 5.0.2, k3s 1.37.3, k3d 5.9, kubectl 1.37.4, Helm 4.3.3, and ArgoCD 3.6.6. The CI workflow is in `.github/workflows/ci.yml`. The available submission notes do not establish a successful GitHub Actions run or a published image, so neither is claimed here. Terraform format/init/validate were reported as successful locally in the toolbox; the Karpenter manifest was only parsed as YAML, not validated against a schema or cluster. The end-to-end Golden Rule is not claimed as verified.

## Quick start and prerequisites

Requires Docker Desktop with Compose and internet access for images/installations. The host does not need k3d/kubectl/Helm/Terraform/k6 installed; these tools are in the toolbox. The Git checkout needs an `origin` and committed revision for deployment; the GitHub repository and GHCR image package must be public for unauthenticated ArgoCD/image pulls. Do not put credentials in a URL or repository. Clone the public repository and run the Golden Rule from its root:

```sh
git clone https://github.com/JuniYadi/devops-tests.git
cd devops-tests
docker compose up -d
./scripts/run-all.sh
```

The command sequence is the assignment's required entry point. The available evidence does not confirm a successful end-to-end run; deployment requires a reachable Git remote and a public SHA-tagged image, and `docker compose up -d` starts bootstrap asynchronously rather than waiting for the later stages. `run-all.sh` stops at a failed stage.

### Preparing the image and deploy metadata

`git-metadata.sh` derives `REPO_URL` from `origin`, `TARGET_REVISION` from `HEAD`, `CHART_PATH` from the `chart` directory, and the GHCR image from the owner/repo and full SHA. Deploy checks the revision, chart path, URL, and SHA-tagged image format. Publishing is required before deployment:

```sh
# From the repository root, with Docker buildx active and GHCR already logged in
git remote get-url origin
git rev-parse HEAD
# Set the package name to match the repo; the image value must be ghcr.io/<owner>/<repo>:<full-git-sha>
QUOTE_IMAGE=ghcr.io/<owner>/<repo>:$(git rev-parse HEAD) ./scripts/15-publish-image.sh
```

`15-publish-image.sh` uses the committed tree (not uncommitted changes), builds `linux/amd64` and `linux/arm64`, and pushes to GHCR. To pull an image from a private repository/package, the node also needs registry credentials. This command describes how to publish; it is not evidence that a push or pull succeeded. Make the GHCR package public before deployment so the cluster can pull it without credentials. The Golden Rule has not been claimed as verified end to end.

If you need to set deploy variables explicitly on the host: `REPO_URL=https://github.com/<owner>/<repo>.git TARGET_REVISION=<commit> QUOTE_IMAGE=ghcr.io/<owner>/<repo>:<sha> CHART_PATH=chart`. Do not put credentials in the URL.

## Architecture: target and implementation state

The left diagram shows the assignment target; the right shows the current file implementation and paths that depend on unpublished prerequisites.

```mermaid
flowchart LR
  subgraph Target[Assignment target]
    Compose[Compose + toolbox] --> K3d[k3d cluster]
    K3d --> Pools[2 spot + 1 on-demand + 1 GPU worker]
    Pools --> Argo[ArgoCD Application]
    Argo --> Chart[Helm chart from repo]
    Chart --> App[Quote API: 3+ replicas]
    App --> Svc[Service]
    Svc --> Ing[Traefik Ingress]
    Ing --> Host[Host :8080 /api/quote]
  end
  subgraph Current[File implementation; runtime not demonstrated]
    Compose2[Compose + toolbox] --> Cluster[k3d bootstrap + prepare labels/taint]
    Cluster --> Argo2[20-deploy.sh installs ArgoCD/Application]
    Argo2 --> Chart2[chart: deploy, HPA, PDB, Service, Ingress]
    Chart2 --> App2[src/index.js Bun/Hono]
    App2 --> Ingress2[Traefik / host ports]
    Publish[15-publish-image.sh] -. public image required .-> App2
    Remote[Git remote + commit] -. must be reachable .-> Argo2
  end
```

Bootstrap creates one server and four agents (two spot, one on-demand, one GPU through `troubleshoot/prepare.sh`). The chart separates spot-preferred and on-demand deployments; the file design is not evidence that pods are actually running. The reclaim script selects a spot node running the application without the active Traefik pod, drains it while monitoring curl, verifies rescheduling, and uncordons the node.

## Proposed AWS production architecture

This diagram is a production design, not a deployed environment. The local quote API does not currently use RDS or a GPU.

```mermaid
flowchart LR
  Client[Client] --> CF[Cloudflare DNS / CDN]
  CF --> ALB[AWS Load Balancer]
  Git[Git repository] --> Argo

  subgraph EKS[Amazon EKS]
    ALB --> Ingress[Ingress controller]
    Argo[Argo CD] --> QuoteSpot
    Argo --> QuoteOD
    Ingress --> Svc[Quote API Service]
    Svc --> QuoteSpot
    Svc --> QuoteOD

    subgraph Spot[Spot node pool]
      QuoteSpot[Quote API replicas]
    end
    subgraph OnDemand[On-demand node pool]
      QuoteOD[Quote API replica]
    end
    subgraph GPU[GPU node pool]
      Inference[Inference workload]
    end
    Prometheus[Prometheus] -->|scrapes metrics| QuoteSpot
    Prometheus -->|scrapes metrics| QuoteOD
    Grafana[Grafana] -->|queries| Prometheus
  end

  QuoteSpot -. future application data .-> RDS[(Amazon RDS)]
  QuoteOD -. future application data .-> RDS
```

## Available commands

Run from the project root unless noted:

```sh
docker compose up -d                 # toolbox and automatic bootstrap
./scripts/run-all.sh                 # bootstrap → deploy → reclaim → troubleshoot
./scripts/10-bootstrap.sh            # bootstrap (can be repeated); --cleanup for bootstrap-owned resources
./scripts/15-publish-image.sh        # host only; build multi-arch and push SHA image to GHCR
./scripts/20-deploy.sh               # installs ArgoCD and creates/syncs Application
./scripts/25-reclaim-drill.sh        # drain spot, curl loop, reschedule, uncordon
./scripts/30-troubleshoot.sh         # apply fixed-app.yaml and then run verifier
./scripts/50-validate-tf.sh          # Terraform fmt-check, init without backend, and validate

docker compose logs toolbox
docker compose exec toolbox kubectl get nodes -L acme.io/capacity -L acme.io/node-type
docker compose exec toolbox helm version
docker compose exec toolbox terraform version
docker compose exec toolbox k6 version
```

`REPO_URL`, `TARGET_REVISION`, `QUOTE_IMAGE`, and `CHART_PATH` can be set on the host for `20-deploy.sh`/`run-all.sh`; the `git-metadata.sh` helper fills them from Git when available. `DRILL_INGRESS_URL` changes the URL used by the reclaim drill (default: internal load balancer). Default host ingress ports are 8080/8443; override them before the first cluster is created with `INGRESS_HTTP_PORT=9080 INGRESS_HTTPS_PORT=9443 docker compose up -d`. To change ports, clean up the cluster first because bootstrap rejects state with a different port configuration.

Script reference (all commands below run from the repository root): `10-bootstrap.sh` creates/reuses the owned cluster, waits for nodes, configures kubeconfig, prepares node labels/taints, and waits for Traefik; use `--cleanup` to remove only owned resources. `15-publish-image.sh` builds the committed tree for amd64/arm64 and pushes its SHA-tagged image (host-side, after GHCR login). `20-deploy.sh` installs ArgoCD and syncs the chart from the Git remote. `25-reclaim-drill.sh` exercises a spot-node drain/reschedule. `30-troubleshoot.sh` applies the fixed challenge manifest and runs its verifier. `50-validate-tf.sh` checks Terraform formatting and validation in the toolbox. `run-all.sh` runs bootstrap, deploy, reclaim, and troubleshooting in order. `git-metadata.sh` derives deploy metadata for other scripts. Challenge helpers `troubleshoot/prepare.sh`, `verify.sh`, `broken-app.yaml`, `fixed-app.yaml`, and `smoke-job.yaml` support preparation, diagnosis, and verification. `scripts/` and `troubleshoot/` are mounted read-only.

`iac/` contains Cloudflare Terraform configuration (proxied DNS, cache rules, and an import block) and a Karpenter GPU design in `iac/karpenter/`; Terraform format/init/validate were reported as successful locally, while Karpenter was only parsed as YAML. The root `.github/workflows/ci.yml` defines Semgrep, Trivy, build, and conditional GHCR publication; no successful Actions run or image publication is asserted. `MIGRATION-NOTES.md` describes the GitLab-to-GitHub Actions changes and variable/secret migration.

## Decisions and limitations

- k3d runs from the toolbox through the host Docker socket; cluster nodes are sibling containers. The socket grants privileged access to the host—use it only in trusted environments.
- The API uses Bun + Hono. The application Dockerfile is multi-stage and runs as a non-root user. The chart provides probes/resources, security context, Service/Ingress, HPA minimum 3, PDB, and affinity/spread.
- `run-all.sh` invokes bootstrap, deploy, reclaim drill, and troubleshooting in sequence. Deployment needs a reachable Git remote and a public SHA-tagged GHCR image; make the GHCR package public. No successful Actions run, image publication, or complete Golden Rule run is asserted here.
- Part 4–5 artifacts are included with the verification limitations above. Load testing/observability deliverables from Part 6 are not included. Part 7 answers are in `OPS-ANSWERS.md`.

## Troubleshooting

- **Ports 8080/8443 are occupied:** set `INGRESS_HTTP_PORT`/`INGRESS_HTTPS_PORT` before a new bootstrap; clean up the cluster first if state already exists.
- **Upgrade from an older k3s cluster:** bootstrap uses k3s 1.37.3. If an existing owned cluster uses a different version, run `./scripts/10-bootstrap.sh --cleanup` and then `./scripts/10-bootstrap.sh`; cleanup deletes that cluster and its workloads. `docker compose down` alone does not remove the k3d cluster.
- **Cluster/Traefik is stuck:** check `docker compose logs toolbox`, Docker Desktop CPU/memory/disk capacity (`docker system df`), and download access; rerun `./scripts/run-all.sh` after addressing the cause.
- **Ownership/name conflict:** bootstrap rejects resources with the same name if they lack a matching ownership token. Do not delete resources unless you have confirmed they belong to this cluster. An actual `A container ... is not owned` failure occurred when recreated k3d tools containers lacked the ownership token; the fix was to add the token label to the k3d tools image and recreate the cluster. README/TROUBLESHOOTING.md records the diagnosis; do not apply generic manual deletion to resources of unknown ownership.
- **Architecture:** the toolbox supports arm64/amd64; the application buildx image targets both. Registry/network access is still required.

Clean up the bootstrap-owned cluster before removing the state volume:

```sh
./scripts/10-bootstrap.sh --cleanup
docker compose down -v
```

`docker compose down` alone does not remove the k3d cluster. If the toolbox is not running, start it long enough to run the cleanup script:

```sh
docker compose up -d toolbox
./scripts/10-bootstrap.sh --cleanup
docker compose down -v
```
