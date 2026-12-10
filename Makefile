.DEFAULT_GOAL := check
.PHONY: tools lint check test-codex test-claude test-opencode test-policy test-policy-mutations test-swiftterm

tools:
	@./scripts/install-swiftlint
	@bash scripts/prepare-swiftterm

check:
	@./scripts/check

lint:
	@./scripts/check --lint

test-codex:
	@bash scripts/test-agent codex

test-claude:
	@bash scripts/test-agent claude

test-opencode:
	@bash scripts/test-agent opencode

test-policy:
	@MOON_RABBIT_SWIFTTERM_PARSER=0 swift test --scratch-path .build/policy-tests \
		--disable-xctest

test-policy-mutations:
	@bash scripts/test-policy-mutations

test-swiftterm:
	@bash scripts/test-swiftterm-parser
