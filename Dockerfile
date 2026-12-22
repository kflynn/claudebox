# syntax=docker/dockerfile:1
#
# claudebox builds one image per coding agent, all from the shared `base`
# stage below, so the toolbox layers are built (and pulled) once and each
# variant only adds its own agent:
#
#   base     -- the toolbox, no agents (what --bash/--shell runs)
#   claude   -- Claude Code          (also the default: a bare
#   copilot  -- GitHub Copilot CLI    `docker build .` with no --target
#   opencode -- OpenCode              builds the claude image)
#   pi       -- pi-rust
#
# Build one with, e.g.:  docker build --target copilot -t claudebox/copilot .

# ---------------------------------------------------------------------------
# Builder stage: fetch the Copilot CLI native binary.
#
# `npm install -g @github/copilot` vendors native binaries for every platform
# (on arm64 it pulls both the gnu and musl builds: ~455 MB of binaries, a
# 649 MB compressed layer). Installing the platform-specific package in a
# throwaway node stage and copying out the single binary means neither node
# nor the foreign-platform binaries ship in the final image.
# ---------------------------------------------------------------------------
FROM docker.io/library/node:22-bookworm-slim AS copilot-builder
RUN set -eux; \
    case "$(dpkg --print-architecture)" in \
        amd64) npm_arch="x64" ;; \
        arm64) npm_arch="arm64" ;; \
        *) echo "unsupported architecture" >&2; exit 1 ;; \
    esac; \
    npm install --global "@github/copilot-linux-${npm_arch}"; \
    mkdir /out; \
    cp "/usr/local/lib/node_modules/@github/copilot-linux-${npm_arch}/copilot" /out/copilot

# ---------------------------------------------------------------------------
# base: lean coding-agent sandbox toolbox.
#
# Replaces ghcr.io/linkerd/dev:v55 (~1.36 GB compressed) with a curated
# debian-slim base: gcc, git, Go, Rust (one toolchain), Python, kubectl,
# and helm.
# ---------------------------------------------------------------------------
FROM debian:bookworm-slim AS base

ARG GO_VERSION=1.27.5
ARG HELM_VERSION=v4.3.2

# Core toolchain and agent niceties. --no-install-recommends keeps man pages,
# docs, and unrelated deps out; apt lists are dropped in the same layer.
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        curl \
        git \
        jq \
        procps \
        python3 \
        python3-dev \
        python3-pip \
        python3-venv \
        python-is-python3 \
        ripgrep \
        sudo \
        tzdata \
        unzip \
        xz-utils \
        zstd && \
    rm -rf /var/lib/apt/lists/*

# Non-root user with passwordless sudo, matching the old dev base.
RUN useradd --create-home --shell /bin/bash code && \
    echo 'code ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/code && \
    chmod 0440 /etc/sudoers.d/code

# kubectl, tracking the current stable release, checksum-verified.
# (dl.k8s.io .sha256 files are bare hashes with no filename.)
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    version="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"; \
    cd /tmp; \
    curl -fsSL -O "https://dl.k8s.io/release/${version}/bin/linux/${arch}/kubectl"; \
    curl -fsSL -O "https://dl.k8s.io/release/${version}/bin/linux/${arch}/kubectl.sha256"; \
    echo "$(cat kubectl.sha256)  kubectl" | sha256sum -c -; \
    install -m 0755 kubectl /usr/local/bin/kubectl; \
    rm -f kubectl kubectl.sha256; \
    kubectl version --client

# Helm 4 (unchanged from before: checksum-verified tarball).
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    cd /tmp; \
    curl -fsSL -O "https://get.helm.sh/helm-${HELM_VERSION}-linux-${arch}.tar.gz"; \
    curl -fsSL -O "https://get.helm.sh/helm-${HELM_VERSION}-linux-${arch}.tar.gz.sha256sum"; \
    sha256sum -c "helm-${HELM_VERSION}-linux-${arch}.tar.gz.sha256sum"; \
    tar -xzf "helm-${HELM_VERSION}-linux-${arch}.tar.gz"; \
    install -m 0755 "linux-${arch}/helm" /usr/local/bin/helm; \
    rm -rf "helm-${HELM_VERSION}-linux-${arch}.tar.gz" "helm-${HELM_VERSION}-linux-${arch}.tar.gz.sha256sum" "linux-${arch}"; \
    helm version

# Go toolchain. The official tarball bundles its own test suite and docs;
# strip them in the same layer so they don't bloat the image.
# (dl.google.com .sha256 files are bare hashes with no filename.)
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    cd /tmp; \
    curl -fsSL -O "https://dl.google.com/go/go${GO_VERSION}.linux-${arch}.tar.gz"; \
    curl -fsSL -O "https://dl.google.com/go/go${GO_VERSION}.linux-${arch}.tar.gz.sha256"; \
    echo "$(cat "go${GO_VERSION}.linux-${arch}.tar.gz.sha256")  go${GO_VERSION}.linux-${arch}.tar.gz" | sha256sum -c -; \
    tar -C /usr/local -xzf "go${GO_VERSION}.linux-${arch}.tar.gz"; \
    rm -f "go${GO_VERSION}.linux-${arch}.tar.gz" "go${GO_VERSION}.linux-${arch}.tar.gz.sha256"; \
    rm -rf /usr/local/go/test /usr/local/go/doc; \
    /usr/local/go/bin/go version

ENV PATH="/usr/local/go/bin:${PATH}"

USER code
WORKDIR /home/code

# Everything the agents install lives under /home/code; put it all on PATH
# up front so the installers find their target directories.
ENV PATH="/home/code/bin:/home/code/.local/bin:/home/code/.cargo/bin:/home/code/.opencode/bin:${PATH}"

# Rust: a single stable toolchain, minimal profile plus clippy and rustfmt.
# (The old image carried two full toolchains -- the base's pinned 1.90.0 and
# a second "stable" installed by `rustup update` -- plus rust-docs.)
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | \
    sh -s -- -y --profile minimal --default-toolchain stable \
             --component clippy --component rustfmt --no-modify-path && \
    rustc --version && cargo --version

COPY sandbox-scripts /tmp/sandbox-scripts
RUN sudo install -o code -g code -m 0755 -d bin && \
    sudo install -o code -g code -m 0755 -t bin /tmp/sandbox-scripts/* && \
    sudo rm -rf /tmp/sandbox-scripts

RUN sudo mkdir /work
WORKDIR /work

ENTRYPOINT ["entrypoint.sh"]

# ---------------------------------------------------------------------------
# pi variant: pi-rust, installed to $HOME/.local/bin
# ---------------------------------------------------------------------------
FROM base AS pi
RUN curl -fsSL https://pi-rust.com/install.sh | sh

# ---------------------------------------------------------------------------
# copilot variant: GitHub Copilot CLI (native binary from the builder stage)
# ---------------------------------------------------------------------------
FROM base AS copilot
COPY --from=copilot-builder /out/copilot /usr/local/bin/copilot
COPY build-scripts /tmp/build-scripts
RUN python3 /tmp/build-scripts/force-settings.py copilot && \
    sudo rm -rf /tmp/build-scripts

# ---------------------------------------------------------------------------
# opencode variant: OpenCode, installed to ~/.opencode/bin
# ---------------------------------------------------------------------------
FROM base AS opencode
RUN curl -fsSL https://opencode.ai/v2/install -o /tmp/opencode-install.sh && \
    bash /tmp/opencode-install.sh --no-modify-path && \
    rm -f /tmp/opencode-install.sh

# ---------------------------------------------------------------------------
# claude variant: Claude Code, installed to $HOME/.local/bin.
# Kept last so that a bare `docker build .` (no --target) builds it.
# The forced settings run after the installer so the installer can't
# clobber them.
# ---------------------------------------------------------------------------
FROM base AS claude
COPY build-scripts /tmp/build-scripts
RUN curl -fsSL https://claude.ai/install.sh | bash && \
    python3 /tmp/build-scripts/force-settings.py claude && \
    sudo rm -rf /tmp/build-scripts
