# Releasing Moon Rabbit

Release a small set of user-facing changes when it is ready and you can watch for reports. A weekly reminder can help during active development. Ship urgent fixes as soon as the candidate passes the relevant checks. Keep running Quality on every merge.

## Download a preview from GitHub Actions

Open **Actions > Quality > Run workflow**, select `main`, and enable **Upload a preview ZIP from main**. After Quality and the smoke tests for all three clients pass, download `moon-rabbit-preview-<commit>-<attempt>.zip` from the run’s **Artifacts** section. Any signed-in GitHub user with repository read access can download it for seven days.

The same run keeps a separate `moon-rabbit-preview-<commit>-<attempt>-symbols.zip` for seven days. It contains the Release dSYM and a `build-info.txt` record of the app’s source commit, executable UUID, and architecture. The packaging step checks that the executable and dSYM UUIDs match. When reading a macOS crash report, use the UUID for Moon Rabbit in **Binary Images** to select the symbols. Keep a copy of the symbols if you plan to support that preview beyond seven days.

For a suspected recurrence, compare the Moon Rabbit image’s UUID and architecture in **Binary Images** with the candidate executable. Use the matching build record to look up the crashed app’s source commit. After installing a candidate, quit and reopen Moon Rabbit and verify the running source revision in **Moon Rabbit > About Moon Rabbit**.

The preview has an ad hoc development signature. Gatekeeper blocks a quarantined preview downloaded in a browser. Use the signed build workflow below to test or share a release candidate. [Apple’s Gatekeeper testing guide](https://help.apple.com/xcode/mac/current/en.lproj/dev1cc22a95c.html)

## Release identity

The first public release uses the MoonRabbit app target’s `MARKETING_VERSION` of `0.1.0` and the GitHub tag `v0.1.0`. After the first release, the signing workflow uses Release Drafter to choose the next version for the selected `main` commit and passes that version to Xcode. Keep the bundle identifier `io.github.jtlopezdev.moonrabbit` across releases. If the app launches without a saved theme of its own, it copies a valid saved theme from the earlier `local.moonrabbit.app` preview.

Signed builds set `CFBundleVersion` to `git rev-list --count HEAD` using the complete history of the selected `main` commit. The build number increases as `main` advances, and rebuilding the same commit keeps its build number. Download filenames include the workflow run and attempt to distinguish repeat builds. [Apple’s bundle version guide](https://developer.apple.com/help/glossary/build-string/) · [GitHub’s run variables](https://docs.github.com/en/actions/reference/workflows-and-actions/variables)

**Moon Rabbit > About Moon Rabbit** shows the source commit for the running app. A `-dirty` suffix means the checkout had uncommitted changes or the build could not verify SwiftTerm against the pin. Restore the [pinned inputs](development.md#swiftterm-integration) and rebuild before packaging. A build with no Git revision shows `unknown`. Packaging requires the app's stamped commit to match the clean checkout used for the bundled source.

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

Set up a `sparkle-publishing` environment restricted to the `main` branch and add the existing Sparkle signing key as `SPARKLE_ED_PRIVATE_KEY`. Keep a secure backup of the key. [Sparkle key management](https://sparkle-project.org/documentation/#3-segue-for-security-concerns)

## Build a signed release candidate

1. Wait for Quality to pass on `main`. After the first release, the workflow stops before signing if the release range includes unclassified changes or has no changes labeled for release.
2. Open **Actions > Moon Rabbit release > Run workflow**, select `main`, and leave the tag field empty. The workflow verifies the passing Quality run for the exact selected commit and builds the release with the same pinned Xcode. It signs the Release app with Hardened Runtime, packages and signs the disk image, then submits the DMG to Apple and staples the ticket to the DMG. It checks the disk image with Gatekeeper and mounts it read-only to verify the app and the Applications shortcut. [Apple’s distribution packaging guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution#Notarize-your-product)
3. Open **Review the verified Moon Rabbit draft** in the workflow summary. The draft targets the signed commit, includes the Release Drafter notes and build details, and lists the minimum macOS version. The workflow attaches the DMG, source ZIP, debug symbols, and `appcast.xml`, then verifies all four GitHub SHA-256 digests. The feed contains the signature of the final notarized DMG and the Release Drafter notes. The source ZIP contains the matching Moon Rabbit source, build scripts, and pinned SwiftTerm and Sparkle source. [GitHub CLI release guide](https://cli.github.com/manual/gh_release_create)
4. Review the draft notes and add any known issues. Sparkle shows the notes captured when the candidate was built and links to the tagged GitHub release for later edits. Keep the hidden release record in the draft notes so the publish job can verify the candidate. Rerun the draft job to upload missing files when the existing assets match the signed artifacts. The workflow stops on a conflicting draft, tag, or asset. Review any existing draft before superseding the candidate, then repeat the install checks with the replacement.

## Verify and publish the draft

Download the final DMG from the draft in a browser with Gatekeeper enabled. Use a clean Apple silicon Mac or VM running macOS 15 Sequoia when available. Before opening the disk image, compare its SHA-256 with the value in the workflow summary. If they differ, replace the draft asset with the DMG from the verified run and check the download again.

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
- For the first Sequoia-compatible release, check keyboard focus in tabs and Find, the Needs Input badge with VoiceOver, and notification activation on Sequoia. Rehearse a Sparkle update between Sequoia-compatible candidates with a test feed and key.
- Check actual microphone permission and voice input from a supported CLI on the first release and whenever the app’s signing or microphone permissions change.
- From the second release onward, replace the previous signed app with the new one and check that it still opens and keeps the expected preferences and permissions.
- For changes to agent integration, run the affected smoke test with `make test-codex`, `make test-claude`, or `make test-opencode` on the selected commit.

Confirm immutable releases are enabled. Open **Actions > Moon Rabbit release > Run workflow**, select `main`, and enter the draft tag in the publish field. The workflow verifies the tag target and all four asset digests, then publishes the draft as Latest. GitHub serves the download and feed from the same release. The workflow follows the public feed redirect anonymously and verifies that the returned bytes match the staged appcast. If that check times out, rerun publication with the same tag to verify the public feed. [GitHub's immutable release guidance](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases#best-practices-for-publishing-immutable-releases) · [GitHub's Latest asset links](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)

## Move existing installs to the release feed

New signed builds read `https://github.com/jtlopezdev/moon-rabbit/releases/latest/download/appcast.xml`. Builds through 0.3.0 read [`updates/appcast.xml`](../updates/appcast.xml) from `main`. Keep the existing update key in the first release using the new URL. The new appcast takes its minimum macOS version from the signed app's bundle.

After the first release using the new URL is published and verified, download its immutable `appcast.xml` by tag. Submit those exact bytes as the replacement for `updates/appcast.xml` in a PR labeled `release:none`. Retain the file and the tagged release so that users who return later can still install the transition build. Every subsequent stable release supplies its appcast through the Latest release asset.

```sh
repo=jtlopezdev/moon-rabbit
tag=v0.3.1 # Use the actual transition release tag.
curl --fail --location --silent --show-error \
    "https://github.com/$repo/releases/download/$tag/appcast.xml" \
    --output updates/appcast.xml
```

Rehearse both upgrades with test feeds and a test signing key before the public transition. Install an older Developer ID–signed build in Applications and use **Moon Rabbit > Check for Updates…** to install the transition build. Then use the same menu to install a newer signed build from the new feed. Start a foreground command during one update and verify that canceling the quit prompt keeps it running. Quit with approval and check that Moon Rabbit reopens with the expected tabs and fresh shells. [Sparkle testing guide](https://sparkle-project.org/documentation/#6-test-sparkle-out)

## Recover from a bad release

For a release after the transition, mark a known-good release with an appcast as Latest to withdraw the bad update offer. Verify the public feed resolves to that release's appcast and flag the issue in the bad release's notes. Ship a fix with a higher version and build number for people who already installed the affected build. [GitHub's release editing guidance](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository#editing-a-release)

If the transition build itself is affected, restore the last known-good legacy feed or leave it in place if the change has yet to merge. Keep Latest on a release that includes an appcast so migrated installs can still check for updates. Publish a higher-build fix, then update the legacy feed to that fixed release's appcast and verify both feed URLs.
