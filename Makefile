.DEFAULT_GOAL := check
.PHONY: tools lint check build test-codex test-claude test-opencode test-hosted-accessibility test-moon-prism test-policy test-policy-mutations test-swiftterm

tools:
	@./scripts/install-swiftlint
	@bash scripts/prepare-swiftterm

check: test-moon-prism
	@./scripts/check

build:
	@./scripts/check --release-build-only

lint:
	@./scripts/check --lint

test-codex:
	@bash scripts/test-agent codex

test-claude:
	@bash scripts/test-agent claude

test-opencode:
	@bash scripts/test-agent opencode

test-hosted-accessibility:
	@bash scripts/prepare-swiftterm
	@python3 -B scripts/hosted_accessibility.py

test-moon-prism:
	@python3 -B scripts/check_moon_prism.py

test-policy:
	@MOON_RABBIT_SWIFTTERM_PARSER=0 swift test --scratch-path .build/policy-tests \
		--disable-xctest

test-policy-mutations:
	@bash scripts/test-policy-mutations

test-swiftterm:
	@bash scripts/test-swiftterm-parser
