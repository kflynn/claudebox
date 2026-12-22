.PHONY: all claudebox local publish check

all: claudebox

export BUILD_ARCH ?= amd64,arm64
export REGISTRY ?= ghcr.io/kflynn/claudebox

VARIANTS := base claude copilot opencode pi

LOCAL_ARCH := $(shell uname -m | sed -e 's/x86_64/amd64/' -e 's/aarch64/arm64/')

# Serialize goreleaser's image builds (default: one per CPU). Useful when
# Docker Hub rate-limits the burst of concurrent base-image manifest
# requests — and nearly free for `make local`, since the first variant's
# shared base layers make the rest cache hits:
#   make local PARALLELISM=1
ifneq ($(strip $(PARALLELISM)),)
GORELEASER_FLAGS += --parallelism $(PARALLELISM)
endif

# Snapshot builds load one image per arch per variant, tagged
# $(REGISTRY)/<variant>:snapshot-<arch>. Retag the native ones as
# claudebox/<variant>:latest for the claudebox wrapper script
# (run it with CLAUDEBOX_REGISTRY=claudebox to use them).
claudebox:
	goreleaser release --snapshot --clean $(GORELEASER_FLAGS)
	for v in $(VARIANTS); do \
	    docker tag $(REGISTRY)/$$v:snapshot-$(LOCAL_ARCH) claudebox/$$v:latest; \
	done

local:
	$(MAKE) BUILD_ARCH=$(LOCAL_ARCH) claudebox

# Builds and pushes multiarch manifests for the current git tag.
publish:
	goreleaser release --clean $(GORELEASER_FLAGS)

check:
	goreleaser check
