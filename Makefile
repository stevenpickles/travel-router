SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

.PHONY: help check image clean distclean package-check test

help: ## Show available targets
	@awk 'BEGIN {FS = ":.*## "}; /^[a-zA-Z_-]+:.*## / {printf "  %-14s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

check: ## Run repository, configuration, and shell tests
	@./scripts/validate.sh

package-check: ## Verify selected packages using Image Builder
	@./scripts/check-packages.sh

test: ## Run host-side shell tests
	@./tests/shell/run.sh

image: ## Build and inspect the pinned OpenWrt image
	@./scripts/build.sh
	@./scripts/inspect-artifacts.sh

clean: ## Remove generated work and output files
	@./scripts/clean.sh

distclean: ## Remove work, output, downloads, and extracted Image Builder
	@./scripts/clean.sh --dist
