# Releasing Moon Rabbit

Release a small set of user-facing changes when it is ready and you can watch for reports. A weekly reminder can help during active development. Ship urgent fixes as soon as the candidate passes the relevant checks. Keep running Quality on every merge.

## Download a preview from GitHub Actions

Open **Actions > Quality > Run workflow**, select `main`, and enable **Upload a preview ZIP from main**. After Quality and all three agent smoke tests pass, download `moon-rabbit-preview-<commit>-<attempt>.zip` from the run’s **Artifacts** section. Any signed-in GitHub user with repository read access can download it for seven days.

The same run keeps a separate `moon-rabbit-preview-<commit>-<attempt>-symbols.zip` for seven days. It contains the Release dSYM and a `build-info.txt` record of the app’s source commit, executable UUID, and architecture. The packaging step checks that the executable and dSYM UUIDs match. When reading a macOS crash report, use the UUID for Moon Rabbit in **Binary Images** to select the symbols. Keep a copy of the symbols if you plan to support that preview beyond seven days.

For a suspected recurrence, compare the Moon Rabbit image’s UUID and architecture in **Binary Images** with the candidate executable. Use the matching build record to look up the crashed app’s source commit. After installing a candidate, quit and reopen Moon Rabbit and verify the running source revision in **Moon Rabbit > About Moon Rabbit**.

The preview has an ad hoc development signature. Gatekeeper blocks a quarantined preview downloaded in a browser. Use the signed build workflow below to test or share a release candidate. [Apple’s Gatekeeper testing guide](https://help.apple.com/xcode/mac/current/en.lproj/dev1cc22a95c.html)

## Release identity

The first public release uses the MoonRabbit app target’s `MARKETING_VERSION` of `0.1.0` and the GitHub tag `v0.1.0`. After the first release, the signing workflow uses Release Drafter to choose the next version for the selected `main` commit and passes that version to Xcode. Keep the bundle identifier `io.github.jtlopezdev.moonrabbit` across releases. If the app launches without a saved theme of its own, it copies a valid saved theme from the earlier `local.moonrabbit.app` preview.

Signed builds set `CFBundleVersion` to `git rev-list --count HEAD` using the complete history of the selected `main` commit. The build number increases as `main` advances, and rebuilding the same commit keeps its build number. Download filenames include the workflow run and attempt to distinguish repeat builds. [Apple’s bundle version guide](https://developer.apple.com/help/glossary/build-string/) · [GitHub’s run variables](https://docs.github.com/en/actions/reference/workflows-and-actions/variables)

**Moon Rabbit > About Moon Rabbit** shows the source commit for the running app. A `-dirty` suffix means the checkout had uncommitted changes, and `unknown` means the build had no Git revision. Packaging requires the app's stamped commit to match the clean checkout used for the bundled source.

## Classify pull requests while reviewing them

Apply one release label before merging a PR. **Release classification** runs when a label changes and checks it against the Release Drafter configuration.

| Label | Use it for |
| --- | --- |
| `release:patch` | A compatible fix, including a fix to the download or installation experience |
| `release:minor` | A new user-facing capability that preserves existing workflows |
| `release:breaking` | A change that breaks documented behavior, saved data compatibility, or supported macOS versions |
| `release:none` | Internal work with no user-facing release change |

Release Drafter takes the highest bump since the highest published stable version. On `0.x`, breaking changes bump the minor version and appear in their own section of the notes. When Moon Rabbit adopts a stable compatibility policy at `1.0.0`, change the breaking category to a major bump. [Release Drafter’s version resolver](https://github.com/release-drafter/release-drafter/blob/v7.11.0/README.md#version-resolver) · [SemVer 2.0.0](https://semver.org/)

## Set up signing in GitHub Actions

1. As the Apple Developer Program Account Holder, create a **Developer ID Application** certificate. In Keychain Access, select the certificate with its private key under **My Certificates** and use **File > Export Items** to save a password-protected `.p12`. [Apple’s Developer ID certificate guide](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)
2. Generate an app-specific password for notarization with the same Apple Account. Find your Team ID in **Membership details** in your Apple Developer account. [Apple’s app-specific password guide](https://support.apple.com/en-us/102654)
3. Open **Settings > Environments > macos-signing** in the repository and add the variable and secrets below. If you’re setting up another repository, create `macos-signing`, choose **Selected branches and tags** under **Deployment branches and tags**, and add `main` as a branch rule. [GitHub’s environment setup guide](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)

| Kind | Name | Value |
| --- | --- | --- |
| Variable | `APPLE_TEAM_ID` | Apple Developer Team ID |
| Secret | `APPLE_CERTIFICATE_BASE64` | Base64-encoded `.p12` certificate and private key |
| Secret | `APPLE_CERTIFICATE_PASSWORD` | Password chosen when exporting the `.p12` |
| Secret | `APPLE_ID` | Email address of the Apple Account |
| Secret | `APPLE_NOTARY_PASSWORD` | App-specific password for `notarytool` |

To send the encoded `.p12` directly from your Mac to the environment secret, run this from the repository checkout with the GitHub CLI signed in.

```bash
base64 -i "/path/to/Developer ID Application.p12" | tr -d '\n' |
    gh secret set APPLE_CERTIFICATE_BASE64 --env macos-signing
```

## Build a signed release candidate

1. Wait for Quality to pass on `main`. After the first release, the workflow stops before signing if the release range includes unclassified changes or has no changes labeled for release.
2. Open **Actions > Signed macOS build > Run workflow** and select `main`. The workflow requires a passing Quality run for the selected commit. It signs the Release app with Hardened Runtime, packages and signs the disk image, then submits the DMG to Apple and staples the ticket to the DMG. It checks the disk image with Gatekeeper and mounts it read-only to verify the app and the Applications shortcut. [Apple’s distribution packaging guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution#Notarize-your-product)
3. Open **Review the verified Moon Rabbit draft** in the workflow summary. The draft targets the signed commit, includes the Release Drafter notes and build details, and lists the minimum macOS version. The workflow attaches **Moon Rabbit for Apple silicon (.dmg)**, **Source code and dependencies (.zip)**, and **Debug symbols (.zip)**, then verifies their GitHub SHA-256 digests. The source ZIP contains the matching Moon Rabbit source, build scripts, and pinned SwiftTerm and Sparkle source. [GitHub CLI release guide](https://cli.github.com/manual/gh_release_create)
4. Review the draft notes and add any known issues. Rerun the draft job to upload missing files when the existing assets match the signed artifacts. The workflow stops on a conflicting draft, tag, or asset. Review any existing draft before superseding the candidate, then repeat the install checks with the replacement.

## Verify and publish the draft

Download the final DMG from the draft in a browser with Gatekeeper enabled. Use a clean Apple silicon Mac or VM when available, preferably running macOS 26, the minimum supported major version. Before opening the disk image, compare its SHA-256 with the value in the workflow summary. If they differ, replace the draft asset with the DMG from the verified run and check the download again.

```sh
shasum -a 256 "/path/to/moon-rabbit-release.dmg"
xcrun stapler validate "/path/to/moon-rabbit-release.dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "/path/to/moon-rabbit-release.dmg"
```

Open the verified DMG in Finder and confirm **Licenses and Notices** contains `LICENSE`, `SwiftTerm-LICENSE.txt`, and `LICENSES/`. Drag **Moon Rabbit.app** onto **Applications**, eject the image, and open the installed app from Finder. Check that the app version matches the tag and the build number matches the workflow summary. Confirm the separate source ZIP is attached to the same release draft. [Apple’s distribution testing guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution#Test-your-distributed-product)

```sh
codesign --verify --deep --strict --verbose=2 "/Applications/Moon Rabbit.app"
```

Before publishing, extract the symbols ZIP and compare the arm64 UUID from the downloaded app with the UUID in `Moon Rabbit.app.dSYM`. They should match. [Apple’s debug symbol guide](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)

```sh
xcrun dwarfdump --uuid "/path/to/Moon Rabbit.app/Contents/MacOS/Moon Rabbit"
xcrun dwarfdump --uuid "/path/to/Moon Rabbit.app.dSYM"
```

- Open the shell, type a command, switch tabs, and open a split. Confirm that quitting with a running command shows the expected prompt.
- Check actual microphone permission and voice input from a supported CLI on the first release and whenever the app’s signing or microphone permissions change.
- From the second release onward, replace the previous signed app with the new one and check that it still opens and keeps the expected preferences and permissions.
- For changes to agent integration, run the affected smoke test with `make test-codex`, `make test-claude`, or `make test-opencode` on the selected commit.

Before publishing, query the remote where you’ll publish, shown here as `origin`. Substitute the draft’s tag for `v0.1.1`. Compare the recorded build SHA with the `^{}` line for an annotated tag or the sole line for a lightweight tag.

```sh
git ls-remote origin 'refs/tags/v0.1.1' 'refs/tags/v0.1.1^{}'
```

If the query succeeds and shows no tag, verify that the draft’s target is the full recorded SHA.

```sh
gh release view v0.1.1 --json targetCommitish --jq '.targetCommitish'
```

If you rebuild, stage the replacement as a new candidate and test its download. A new source commit needs its own passing Quality run. If the existing tag points to an older commit, use a new version and an unused tag.

Confirm immutable releases are enabled, then publish the draft as Latest after the tag and DMG checks pass. [GitHub’s immutable release guidance](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases#best-practices-for-publishing-immutable-releases)

## Publish the update feed

Signed builds read [`updates/appcast.xml`](../updates/appcast.xml) from `main`. The first Sparkle-enabled release is a manual download for users on 0.1.0. Subsequent releases appear in **Moon Rabbit > Check for Updates…** and in Sparkle’s background checks. [Sparkle publishing guide](https://sparkle-project.org/documentation/publishing/)

Publishing a stable GitHub release starts **Publish Sparkle appcast**. The workflow verifies the immutable release DMG, uses the pinned Sparkle tools to sign the download, and verifies the signature against Moon Rabbit’s embedded update key. It opens a PR labeled `release:none` and enables auto-merge after the required checks pass. If `main` advances while the PR is open, the workflow updates the PR against the new commit. GitHub serves the update once the PR merges. For a retry, choose **Actions > Publish Sparkle appcast > Run workflow** on `main`. Select **Verify signing and publisher access without changing the feed** to check the setup.

Set up a `sparkle-publishing` environment restricted to the `main` branch. Add `SPARKLE_ED_PRIVATE_KEY` as an environment secret using the existing Sparkle signing key. Enable GitHub auto-merge and install a private GitHub App on this repository with **Contents** and **Pull requests** set to **Read and write**. Set `SPARKLE_PUBLISHER_CLIENT_ID` as an environment variable and `SPARKLE_PUBLISHER_PRIVATE_KEY` as an environment secret. The GitHub App lets feed PRs trigger checks automatically. [GitHub App tokens](https://github.com/actions/create-github-app-token) · [GitHub environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)

### Local testing and recovery

Before publishing the first build with Sparkle, rehearse the upgrade between two Developer ID–signed, notarized builds using a test feed and key. Install the older build in `/Applications` on a clean Mac or VM and eject the DMG. Open the update from the app menu. Start a foreground command and confirm that canceling the quit prompt keeps it running. Quit with approval and verify that the new build opens with the expected tabs and fresh shells. [Sparkle testing guide](https://sparkle-project.org/documentation/#6-test-sparkle-out)

For local recovery, use Sparkle’s `generate_appcast` to sign the exact DMG published on GitHub. The signing key is in the maintainer’s login Keychain under the account `io.github.jtlopezdev.moonrabbit`. Keep a secure backup of the key. Find the pinned tools under `.build/SourcePackages/artifacts/sparkle/Sparkle/bin` after Xcode resolves the packages. [Sparkle key management](https://sparkle-project.org/documentation/#3-segue-for-security-concerns)

```sh
tag=v0.2.0
stage=$(mktemp -d)
gh release download "$tag" --pattern '*.dmg' --dir "$stage"
.build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast \
    --account io.github.jtlopezdev.moonrabbit \
    --maximum-deltas 0 --embed-release-notes \
    --link "https://github.com/jtlopezdev/moon-rabbit/releases/tag/$tag" \
    --download-url-prefix "https://github.com/jtlopezdev/moon-rabbit/releases/download/$tag/" \
    "$stage"
```

To show release notes in the update dialog, place a Markdown file next to the DMG with the same base name before generating the feed. Verify that the generated entry references the published DMG and its build number. Submit the generated `appcast.xml` as a replacement for `updates/appcast.xml` in a PR labeled `release:none`. Merging that PR makes the update available.

## Recover from a bad release

Retain the last known-good download. If a stable release breaks, flag it in the release notes and mark the previous version as Latest when it is safe to use. Publish a fix with a higher version and build number for people who already installed the affected release. [GitHub’s release editing guidance](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository#editing-a-release)

Restore the last known-good appcast to withdraw the affected build from in-app updates until the fix is available.
