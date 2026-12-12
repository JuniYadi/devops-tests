FROM docker:27.5.1-cli AS docker-cli
FROM debian:bookworm-slim

ARG TARGETARCH
ARG K3D_VERSION=v5.8.3
ARG KUBECTL_VERSION=v1.31.6
ARG HELM_VERSION=v3.17.1
ARG TERRAFORM_VERSION=1.11.1
ARG K6_VERSION=v0.57.0

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip util-linux && rm -rf /var/lib/apt/lists/*
COPY --from=docker-cli /usr/local/bin/docker /usr/local/bin/docker
RUN set -eu; \
    case "$TARGETARCH" in amd64|arm64) ;; *) echo "Unsupported architecture: $TARGETARCH" >&2; exit 1;; esac; \
    curl -fsSL "https://github.com/k3d-io/k3d/releases/download/${K3D_VERSION}/k3d-linux-${TARGETARCH}" -o /usr/local/bin/k3d; \
    curl -fsSL "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl" -o /usr/local/bin/kubectl; \
    curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-${TARGETARCH}.tar.gz" | tar -xz -C /tmp; \
    mv "/tmp/linux-${TARGETARCH}/helm" /usr/local/bin/helm; \
    curl -fsSL "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${TARGETARCH}.zip" -o /tmp/terraform.zip; \
    unzip -q /tmp/terraform.zip terraform -d /usr/local/bin; \
    curl -fsSL "https://github.com/grafana/k6/releases/download/${K6_VERSION}/k6-${K6_VERSION}-linux-${TARGETARCH}.tar.gz" | tar -xz -C /tmp; \
    mv "/tmp/k6-${K6_VERSION}-linux-${TARGETARCH}/k6" /usr/local/bin/k6; \
    chmod +x /usr/local/bin/k3d /usr/local/bin/kubectl; \
    rm -rf /tmp/*

WORKDIR /workspace
