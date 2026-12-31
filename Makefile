.DEFAULT_GOAL := check
.PHONY: desktop-plan test-desktop check-full
.PHONY: tools lint check build test-codex test-claude test-opencode test-hosted-accessibility test-moon-prism test-policy test-policy-mutations

tools:
	@./scripts/install-swiftlint

check: test-moon-prism test-policy
	@./scripts/check

desktop-plan:
	@python3 -B scripts/local_checks.py

test-desktop:
	@test "$(origin TEST)" = "command line" || { echo 'Choose a method with make test-desktop TEST=method. See make desktop-plan.' >&2; exit 1; }
	@./scripts/check --desktop "$${TEST:-}"

check-full: test-moon-prism
	@./scripts/check --full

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
	@mkdir -p .build
	@python3 -B scripts/hosted_accessibility.py

test-moon-prism:
	@python3 -B scripts/check_moon_prism.py

test-policy:
	@swift test --scratch-path .build/policy-tests \
		--disable-xctest

test-policy-mutations:
	@bash scripts/test-policy-mutations
