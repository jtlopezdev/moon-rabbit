.DEFAULT_GOAL := check
.PHONY: tools check test-codex

tools:
	@./scripts/install-swiftlint
	@bash scripts/prepare-swiftterm

check:
	@./scripts/check

test-codex:
	@./scripts/test-codex
