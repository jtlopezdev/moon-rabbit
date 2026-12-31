# Releasing Moon Rabbit

## Ship with one approval

1. [Label the PR](#classify-pull-requests-while-reviewing-them) and merge it into `main`. With [automatic drafts enabled](#prepare-candidates-automatically), GitHub runs Quality, builds and notarizes the app, tests the installed copy on Sequoia and prepares the Sparkle update. GitHub skips signing when there are no new release notes.
2. Open the waiting [Review Moon Rabbit release](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/production.yml) run. [Verify the draft](#verify-and-publish-the-draft) and choose **Review deployments → production → Approve and deploy**. GitHub publishes that exact build as Latest and checks the public feed and download. Wait for the final job to pass.

Want to include another PR? Leave the request waiting. When the next draft passes verification, GitHub automatically cancels the previous approval request, even if the version stays the same. Failed builds and runs with no new draft leave the request alone. Publication already in progress continues.

### If a release stops

| What you see | What to do |
| --- | --- |
| A Mac never started | [Retry unavailable release Macs](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/retry-mac.yml) retries failed jobs twice for the latest automatic Quality or signing run on `main` when GitHub confirms a runner shortage. If capacity is still unavailable, choose **Re-run failed jobs** on the original run later. |
| A test, build or signing command failed | Open the first failing job in [Quality](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/quality.yml) or [Moon Rabbit release](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/signed-build.yml). Fix the failure before retrying. Downstream workflows can show **Skipped**. |
| Disk image verification failed | The signing job recreates the DMG once from the signed app. If both attempts fail, check whether the unsigned or signed image failed. Neither image goes to Apple. |
| The draft is ready but the review was canceled | Run **Review Moon Rabbit release** on `main` with the draft tag. This starts a fresh review without rebuilding. |
| Publication succeeded but a public download check timed out | Choose **Re-run failed jobs** on the review. This rechecks the published release without changing Latest. |

## Download a preview from GitHub Actions

Open **Actions > Quality > Run workflow**, select `main`, and enable **Upload a preview ZIP from main**. The ZIP can appear while Moon Prism checks are still running. After Quality and the smoke tests for all three clients pass, download `moon-rabbit-preview-<commit>-<attempt>.zip` from the run’s **Artifacts** section. Any signed-in GitHub user with repository read access can download it for seven days.

The same run keeps a separate `moon-rabbit-preview-<commit>-<attempt>-symbols.zip` for seven days. It contains the Release dSYM and a `build-info.txt` record of the app’s source commit, executable UUID, and architecture. The packaging step checks that the executable and dSYM UUIDs match. When reading a macOS crash report, use the UUID for Moon Rabbit in **Binary Images** to select the symbols. Keep a copy of the symbols if you plan to support that preview beyond seven days.

For a suspected recurrence, compare the Moon Rabbit image’s UUID and architecture in **Binary Images** with the candidate executable. Use the matching build record to look up the crashed app’s source commit. After installing a candidate, quit and reopen Moon Rabbit and verify the running source revision in **Moon Rabbit > About Moon Rabbit**.

The preview has an ad hoc development signature. Gatekeeper blocks a quarantined preview downloaded in a browser. Use the signed build workflow below to test or share a release candidate. [Apple’s Gatekeeper testing guide](https://help.apple.com/xcode/mac/current/en.lproj/dev1cc22a95c.html)

## Release identity

The first public release uses the MoonRabbit app target’s `MARKETING_VERSION` of `0.1.0` and the GitHub tag `v0.1.0`. After the first release, the signing workflow uses Release Drafter to choose the next version for the selected `main` commit and passes that version to Xcode. Keep the bundle identifier `io.github.jtlopezdev.moonrabbit` across releases. If the app launches without a saved theme of its own, it copies a valid saved theme from the earlier `local.moonrabbit.app` preview.

Signed builds set `CFBundleVersion` to `git rev-list --count HEAD` using the complete history of the selected `main` commit. The build number increases as `main` advances, and rebuilding the same commit keeps its build number. Download filenames include the workflow run and attempt to distinguish repeat builds. [Apple’s bundle version guide](https://developer.apple.com/help/glossary/build-string/) · [GitHub’s run variables](https://docs.github.com/en/actions/reference/workflows-and-actions/variables)

**Moon Rabbit > About Moon Rabbit** shows the source commit for the running app. A `-dirty` suffix means the checkout had uncommitted changes. Rebuild from a clean checkout before packaging. A build with no Git revision shows `unknown`. Packaging requires the app's stamped commit to match the clean checkout used for the bundled source.

### Moon Prism in source archives

The preview ZIP and the DMG's companion source ZIP include `Source/Packages/MoonPrism/` with its [separate license and example terms](../Packages/MoonPrism/README.md#origin-and-license). Packaging verifies the exported package against the source commit and includes its license in `LICENSES/MoonPrism.txt`. Every configuration links Moon Prism, including previews and the regular Release. The [combined-build terms](../README.md#license) apply to all of them.

The Quality workflow shares the checked Release app with the Sequoia test Mac. Its ZIP includes the same matching source, pinned Sparkle dependency and notices as a preview. Use this build for testing only. Accessibility workers exchange test assignments and keep Xcode’s test runner on the Mac that built it.

Before shipping any new linked build, review the notices and matching source offer for every binary distribution, including previews and updates. Keep the application GPL-3.0-or-later and preserve the engine's MPL notices and availability under MPL-2.0. Follow [Mozilla's guidance for combining MPL and GPL files](https://www.mozilla.org/en-US/MPL/2.0/combining-mpl-and-gpl/) and [MPL §§3.1–3.4](https://www.mozilla.org/en-US/MPL/2.0/#responsibilities) for distribution under both licenses. Do not apply the Exhibit B incompatibility notice.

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

## Prepare candidates automatically

Set the repository Actions variable `AUTO_DRAFT_RELEASE` to `true` to prepare signed drafts after successful Quality pushes to `main`. Leave it unset for manual builds. The first release is always manual. Only the original Quality push and its reruns qualify a commit for signing. Automatic retries never approve production, retry a canceled workflow or repeat a completed signing job when a later Mac is unavailable.

**Moon Rabbit release** checks that the push still matches `main`, finds the highest published stable release and resolves the next version and notes. Unclassified changes fail the run. Already published commits and ranges with no user-facing changes skip signing. When the version and generated notes match the pending draft, an internal merge leaves the candidate in place. A manual build can refresh it.

A new candidate replaces the previous workflow draft only after signing, notarization, startup testing and verification of all four uploaded assets. The replacement uploads under a temporary `staging-` tag. When both versions match, the previous draft moves to a `superseded-` tag before the new draft takes its place. The workflow removes the old draft after promotion. Keep any handwritten release notes separately since replacements regenerate the notes. A failed upload leaves the previous draft available. After an interrupted promotion, inspect temporary drafts and rerun the failed staging job before cleaning up any leftover files.

If another candidate ships during signing, staging stops when the published baseline changes. Run a fresh build on `main` so the version and notes reflect the new baseline. A conflicting manual draft or an unrelated commit also stops replacement.

### Configure production approval

In **Settings > Environments**, create `production`. Restrict deployments to the `main` branch, enable **Required reviewers** and select the release maintainer. Leave **Prevent self-review** off for a solo maintainer. Keep signing credentials in the two signing environments. Production needs no secrets. Enable immutable releases in the repository settings.

**Review Moon Rabbit release** runs after a successful signing workflow. Only a matching completed build with verified artifacts requests approval. The review summary identifies the draft, commit, signing run and DMG digest. A waiting review leaves the signing queue free. Production requires an explicit review recorded by GitHub, including when an administrator can bypass environment protection. [Reviewing deployments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/review-deployments)

## Build a signed release candidate

1. Wait for Quality to pass on `main`. After the first release, the workflow stops before signing if the release range includes unclassified changes or has no changes labeled for release.
2. For a manual build, open **Actions > Moon Rabbit release > Run workflow**, select `main` and run the workflow. The workflow verifies the passing Quality run for the exact selected commit and builds the release with the same pinned Xcode. It signs the Release app with Hardened Runtime, packages and signs the disk image, then submits the DMG to Apple and staples the ticket to the DMG. It checks the disk image with Gatekeeper and mounts it read-only to verify the app and the Applications shortcut. A separate GitHub-hosted Sequoia Mac checks the final DMG digest, copies the app, ejects the image, checks the signature and Gatekeeper assessment, then launches the app and observes a persistent terminal shell. This job uses a disposable account with no signing credentials. [Apple’s distribution packaging guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution#Notarize-your-product)
3. Open the linked draft in the workflow summary. The draft targets the signed commit, includes the Release Drafter notes and build details, and lists the minimum macOS version. The workflow attaches the DMG, source ZIP, debug symbols, and `appcast.xml`, then verifies all four GitHub SHA-256 digests. The feed contains the signature of the final notarized DMG and the Release Drafter notes. The source ZIP contains the matching Moon Rabbit and Moon Prism source, build scripts and pinned Sparkle source. [GitHub CLI release guide](https://cli.github.com/manual/gh_release_create)
4. Review the notes and use the attached DMG for testing. The direct download link becomes available after publication. Sparkle shows the notes captured when the candidate was built. Preserve the hidden build record. If you edit the draft, open **Actions > Review Moon Rabbit release > Run workflow** on `main` and enter its tag to start a fresh review.

## Verify and publish the draft

Download the final DMG from the draft in a browser with Gatekeeper enabled. Use a clean Apple silicon Mac or VM running macOS 15 Sequoia when available. Before opening the disk image, compare its SHA-256 with the value in the workflow summary. If they differ, replace the draft asset with the DMG from the verified run and check the download again.

```sh
shasum -a 256 "/path/to/moon-rabbit-release.dmg"
xcrun stapler validate "/path/to/moon-rabbit-release.dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "/path/to/moon-rabbit-release.dmg"
```

Open the verified DMG in Finder and confirm **Licenses and Notices** contains `LICENSE`, `LICENSES/MoonPrism.txt` and `LICENSES/Sparkle.txt`. Drag **Moon Rabbit.app** onto **Applications**, eject the image, and open the installed app from Finder. Check that the app version matches the tag and the build number matches the workflow summary. Confirm the separate source ZIP is attached to the same release draft. [Apple’s distribution testing guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution#Test-your-distributed-product)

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
- For changes to agent integration, use the affected Quality smoke result on the selected commit. For a deliberate [desktop replay](development.md#agent-smoke-tests), prefix the affected command with `MOON_RABBIT_ALLOW_DESKTOP=1` and run `make test-codex`, `make test-claude`, or `make test-opencode` on the selected commit.

Publish within the 30-day retention window for the Actions artifacts. The publisher uses the run number in the DMG name to find the successful signing workflow on `main` for the same commit. It requires the original DMG, source, symbols and feed digests to match independently of the editable draft. If any artifact expired, review and retire the old draft and build a new candidate. Published releases can still be rechecked after artifact expiration.

Open **Actions > Review Moon Rabbit release** and check the summary against the build you tested. Choose **Review deployments > production > Approve and deploy** to ship. **Reject** discards the matching workflow draft. Cancel a review to keep the draft without approving it. If GitHub cancels your review because a new draft is ready, verify the replacement before approving it. An earlier approval cannot publish a replacement, even if the version is unchanged.

The final job checks the recorded decision, release ID, tag, commit, notes, file names and checksums. It verifies the original signing artifacts again, publishes as Latest and checks the public Sparkle feed and DMG anonymously. Wait for this job to pass. If the public downloads time out, use **Re-run failed jobs** to verify the same release without publishing twice or reversing a rollback. Start a fresh review for a different candidate.

[GitHub's immutable release guidance](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases#best-practices-for-publishing-immutable-releases) · [GitHub's Latest asset links](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)

## Move existing installs to the release feed

New signed builds read `https://github.com/jtlopezdev/moon-rabbit/releases/latest/download/appcast.xml`. Builds through 0.3.0 read [`updates/appcast.xml`](../updates/appcast.xml) from `main`. Keep the existing update key in the first release using the new URL. The new appcast takes its minimum macOS version from the signed app's bundle.

The legacy feed is the exact [v0.4.0 appcast](https://github.com/jtlopezdev/moon-rabbit/releases/download/v0.4.0/appcast.xml) for build 265. Keep this release and its DMG available. An installation on v0.3.0 (build 260) must see v0.4.0, then check Latest from the upgraded app. Keep the legacy file byte-for-byte identical to the tagged asset, including its mixed line endings. The release workflow tests pin its SHA-256. Only change the pin for a verified replacement transition release.

The **Sparkle upgrade** workflow installs the signed v0.3.0 DMG on a disposable Tahoe Mac. PRs exercise the byte-identical v0.4.0 release asset in place of the legacy feed. After merge, dispatch the workflow on main to exercise the real legacy URL. Both paths use Sparkle’s CLI to install the transition and then Latest, verify the resulting bundles and start a shell. The CLI test does not cover app menu interaction or quit prompts. Install an older Developer ID–signed build in Applications and use **Moon Rabbit > Check for Updates…** to install the transition build. Then use the same menu to install a newer signed build from the new feed. Start a foreground command during one update and verify that canceling the quit prompt keeps it running. Quit with approval and check that Moon Rabbit reopens with the expected tabs and fresh shells. [Sparkle testing guide](https://sparkle-project.org/documentation/#6-test-sparkle-out)

## Recover from a bad release

For a release after the transition, mark a known-good release with an appcast as Latest to withdraw the bad update offer. Verify the public feed resolves to that release's appcast and flag the issue in the bad release's notes. Ship a fix with a higher version and build number for people who already installed the affected build. [GitHub's release editing guidance](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository#editing-a-release)

If the transition build itself is affected, restore the last known-good legacy feed or leave it in place if the change has yet to merge. Keep Latest on a release that includes an appcast so migrated installs can still check for updates. Publish a higher-build fix, then update the legacy feed to that fixed release's appcast and verify both feed URLs.
