.DEFAULT_GOAL := check
.PHONY: tools lint check experimental test-codex test-claude test-opencode test-hosted-accessibility test-moon-prism test-policy test-policy-mutations test-swiftterm

tools:
	@./scripts/install-swiftlint
	@bash scripts/prepare-swiftterm

check: test-moon-prism
	@./scripts/check

experimental:
	@./scripts/check --experimental-build-only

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
	@xcodebuild -project MoonRabbit.xcodeproj -scheme MoonRabbit -configuration Debug \
		-destination "platform=macOS,arch=$$(uname -m)" -parallel-testing-enabled NO \
		-derivedDataPath .build/HostedAccessibility -clonedSourcePackagesDirPath .build/SourcePackages \
		-disableAutomaticPackageResolution -enableCodeCoverage NO ONLY_ACTIVE_ARCH=YES \
		CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual INFOPLIST_KEY_LSUIElement=YES \
		-only-testing:MoonRabbitTests/TerminalHostedAccessibilityTests test

test-moon-prism:
	@python3 -B scripts/check_moon_prism.py

test-policy:
	@MOON_RABBIT_SWIFTTERM_PARSER=0 swift test --scratch-path .build/policy-tests \
		--disable-xctest

test-policy-mutations:
	@bash scripts/test-policy-mutations

test-swiftterm:
	@bash scripts/test-swiftterm-parser
