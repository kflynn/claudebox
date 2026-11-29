FROM ghcr.io/linkerd/dev:v55

RUN whoami
RUN sudo apt-get update && sudo apt-get upgrade -y

# Upgrade Helm to Helm4.
ARG HELM_VERSION=v4.3.2

RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    cd /tmp; \
    curl -fsSL -O "https://get.helm.sh/helm-${HELM_VERSION}-linux-${arch}.tar.gz"; \
    curl -fsSL -O "https://get.helm.sh/helm-${HELM_VERSION}-linux-${arch}.tar.gz.sha256sum"; \
    sha256sum -c "helm-${HELM_VERSION}-linux-${arch}.tar.gz.sha256sum"; \
    tar -xzf "helm-${HELM_VERSION}-linux-${arch}.tar.gz"; \
    sudo install -m 0755 "linux-${arch}/helm" /usr/local/bin/helm; \
    rm -rf "helm-${HELM_VERSION}-linux-${arch}.tar.gz" "helm-${HELM_VERSION}-linux-${arch}.tar.gz.sha256sum" "linux-${arch}"; \
    helm version
RUN rustup update && \
    rustup toolchain install stable && \
    rustup default stable

USER code

# Install Claude CLI to $HOME/bin
RUN curl -fsSL https://claude.ai/install.sh | bash

WORKDIR /home/code

COPY sandbox-scripts /tmp/sandbox-scripts
COPY build-scripts /tmp/build-scripts

RUN sudo install -o code -g code -m 0755 -d bin
RUN sudo install -o code -g code -m 0755 -t bin /tmp/sandbox-scripts/*
RUN sudo rm -rf /tmp/sandbox-scripts

RUN python3 /tmp/build-scripts/force-settings.py && sudo rm -rf /tmp/build-scripts

ENV PATH="/home/code/bin:/home/code/.local/bin:${PATH}"

RUN sudo mkdir /work
WORKDIR /work

ENTRYPOINT ["entrypoint.sh"]
