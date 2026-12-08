.DEFAULT_GOAL := check
.PHONY: tools check test-codex test-policy test-swiftterm

tools:
	@./scripts/install-swiftlint
	@bash scripts/prepare-swiftterm

check:
	@./scripts/check

test-codex:
	@./scripts/test-codex

test-policy:
	@MOON_RABBIT_SWIFTTERM_PARSER=0 swift test --scratch-path .build/policy-tests \
		--disable-xctest

test-swiftterm:
	@bash scripts/test-swiftterm-parser
