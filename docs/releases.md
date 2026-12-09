# Releasing Moon Rabbit

Release a small set of user-facing changes when it is ready and you can watch for reports. A weekly reminder can help during active development. Ship urgent fixes as soon as the candidate passes the relevant checks. Keep running Quality on every merge.

## Download a preview from GitHub Actions

Open **Actions > Quality > Run workflow**, select `main`, and enable **Upload a preview ZIP from main**. After Quality and all three agent smoke tests pass, download `moon-rabbit-preview-<commit>-<attempt>.zip` from the run’s **Artifacts** section. Any signed-in GitHub user with repository read access can download it for seven days.

The same run keeps a separate `moon-rabbit-preview-<commit>-<attempt>-symbols.zip` for seven days. It contains the Release dSYM and a `build-info.txt` record of the app’s source commit, executable UUID, and architecture. The packaging step checks that the executable and dSYM UUIDs match. When reading a macOS crash report, use the UUID for Moon Rabbit in **Binary Images** to select the symbols. Keep a copy of the symbols if you plan to support that preview beyond seven days.

For a suspected recurrence, compare the Moon Rabbit image’s UUID and architecture in **Binary Images** with the candidate executable. Use the matching build record to look up the crashed app’s source commit. After installing a candidate, quit and reopen Moon Rabbit and verify the running source revision in **Moon Rabbit > About Moon Rabbit**.

The preview has an ad hoc development signature. With default settings, Gatekeeper blocks the first Finder launch when the browser quarantines the download. To try the same source locally, check out the commit in the filename in a clean worktree, run `make tools` and `make check`, and open the Release app at the path printed by the check. Use the signed rehearsal below to test installing a browser download. Send users the notarized download from GitHub Releases. [Apple’s Gatekeeper testing guide](https://help.apple.com/xcode/mac/current/en.lproj/dev1cc22a95c.html)

## Release identity

The first public release is planned as `0.1.0` (build `1`) with the bundle identifier `io.github.jtlopezdev.moonrabbit`. Keep that identifier across releases and increment the build number for each build you distribute as a public release. Actions previews are identified by commit and run attempt. If the app launches without a saved theme of its own, it copies a valid saved theme from the earlier `local.moonrabbit.app` preview.

**Moon Rabbit > About Moon Rabbit** shows the source commit for the running app. A `-dirty` suffix means the checkout had uncommitted changes, and `unknown` means the build had no Git revision. Packaging requires the app's stamped commit to match the clean checkout used for the source ZIP.

## Rehearse a signed release locally

1. Run `make tools` before opening `MoonRabbit.xcodeproj`. In the MoonRabbit app target, check the version and build number, select your Apple Developer team, and enable Hardened Runtime for Release. Review and merge any project changes needed for the release.
2. Choose a reviewed commit on `main` with a passing Quality run for that exact SHA. Check out the full SHA in a clean worktree and run `make tools` there. Use `git rev-parse HEAD` and `git status --short` to verify the commit and confirm the worktree is clean. Record the SHA and the Quality run URL.
3. Open the project from that checkout. Select the **MoonRabbit** scheme and choose **Product > Archive**. In Organizer, choose **Distribute App > Direct Distribution**, wait for notarization, and export the app. Use an Apple Developer ID Application signing identity. Follow Apple’s instructions if the export needs its notarization ticket stapled. Confirm the worktree is still clean and at the recorded SHA before packaging. [Apple’s direct distribution guide](https://help.apple.com/xcode/mac/current/en.lproj/dev033e997ca.html) · [Apple’s stapling instructions](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow#Staple-the-ticket-to-your-distribution)
4. Package the exported `Moon Rabbit.app` from the same clean checkout used to build it. The ZIP includes the GPL text, third-party notices, and a `Source` folder with that commit, the pinned SwiftTerm source, and the patches and scripts used to build the app. Create a GitHub release draft for the version tag, such as `v0.1.0`. With the GitHub CLI, use `gh release create --draft` and pass the full SHA via `--target` for a new tag. If the tag already exists, GitHub uses its current commit, so verify it against the recorded SHA. Attach the ZIP and record the SHA, Quality run URL, supported system, user-facing changes, and any known issues in the draft. [GitHub CLI release guide](https://cli.github.com/manual/gh_release_create)

```sh
bash scripts/package-app "/path/to/export/Moon Rabbit.app" ".build/moon-rabbit-0.1.0-arm64.zip"
```

## Verify and publish the draft

Download the final ZIP from the draft in a browser on a clean Apple silicon Mac or VM with Gatekeeper enabled. Use macOS 26, the minimum supported major version, when available. Extract the ZIP and confirm it includes `LICENSE`, `SwiftTerm-LICENSE.txt`, `LICENSES/`, and `Source/`. Verify the app’s signature and stapled ticket, and open it from Finder. [Apple’s distribution testing guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution#Test-your-distributed-product)

```sh
codesign --verify --deep --strict --verbose=2 "/path/to/Moon Rabbit.app"
xcrun stapler validate "/path/to/Moon Rabbit.app"
```

Keep the Xcode archive for each published build so you can read its crash reports. Before publishing, compare the arm64 UUID from the downloaded app with the UUID in the archive’s `Moon Rabbit.app.dSYM`. They should match. [Apple’s debug symbol guide](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)

```sh
xcrun dwarfdump --uuid "/path/to/Moon Rabbit.app/Contents/MacOS/Moon Rabbit"
xcrun dwarfdump --uuid "/path/to/Moon Rabbit.xcarchive/dSYMs/Moon Rabbit.app.dSYM"
```

- Open the shell, type a command, switch tabs, and open a split. Confirm that quitting with a running command shows the expected prompt.
- Check actual microphone permission and voice input from a supported CLI on the first release and whenever the app’s signing or microphone permissions change.
- From the second release onward, replace the previous signed app with the new one and check that it still opens and keeps the expected preferences and permissions.
- For changes to agent integration, run the affected smoke test with `make test-codex` or `make test-claude` on the selected commit.

Before publishing, query the remote where you’ll publish, shown here as `origin`. Compare the recorded build SHA with the `^{}` line for an annotated tag or the sole line for a lightweight tag.

```sh
git ls-remote origin 'refs/tags/v0.1.0' 'refs/tags/v0.1.0^{}'
```

If the query succeeds and shows no tag, verify that the draft’s target is the full recorded SHA.

```sh
gh release view v0.1.0 --json targetCommitish --jq '.targetCommitish'
```

If you rebuild from the same commit, replace the draft ZIP and test the new download. If the source commit changes, start with a passing Quality run for the new SHA and retarget or recreate the draft before attaching and testing the replacement ZIP. If the existing tag points to an older commit, use a new version and an unused tag.

Enable immutable releases before the first public release. Publish the draft as Latest after the tag and ZIP checks pass. [GitHub’s immutable release guidance](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases#best-practices-for-publishing-immutable-releases)

## Recover from a bad release

Retain the last known-good download. If a stable release breaks, flag it in the release notes and mark the previous version as Latest when it is safe to use. Publish a fix with a higher version and build number for people who already installed the affected release. [GitHub’s release editing guidance](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository#editing-a-release)
