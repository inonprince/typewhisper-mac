# Local Fork Development

## Build And Install The Development App

Install the Xcode command-line components used by the project, including the
Metal Toolchain:

```bash
xcodebuild -downloadComponent MetalToolchain
```

From the repository root, run:

```bash
scripts/build-dev-local.sh
```

The script builds an unsigned arm64 development app, builds and installs the
local Soniox plugin, copies the configured development seed data, and installs
the app at:

```text
~/Applications/TypeWhisper-Dev.app
```

Launch it with:

```bash
open "$HOME/Applications/TypeWhisper-Dev.app"
```

Development data and plugins are kept separately from the production app in:

```text
~/Library/Application Support/TypeWhisper-Dev/
```

## Build And Install Soniox Only

For the development app:

```bash
scripts/build-soniox-local.sh --dev
```

This builds `SonioxPlugin` in Debug mode and installs it at:

```text
~/Library/Application Support/TypeWhisper-Dev/Plugins/SonioxPlugin.bundle
```

For the production app:

```bash
scripts/build-soniox-local.sh --production
```

This builds the plugin in Release mode and installs it at:

```text
~/Library/Application Support/TypeWhisper/Plugins/SonioxPlugin.bundle
```

Restart the corresponding TypeWhisper app after replacing the plugin. To
reinstall an already-built bundle without invoking Xcode again, add
`--skip-build`.

## Build A Runnable Release App

To build the app and Soniox plugin in Release configuration using the Apple
developer team in `CodeSigning.local.xcconfig`:

```bash
scripts/build-run-local.sh
```

The signed build allows Xcode to create or update its local development
provisioning profile. The Apple Developer Program License Agreement for the
configured team must be current.

The local Release build strips production iCloud entitlements from a generated
copy of the new iCloud helper's entitlements, and disables automatic iCloud in
the app. The source entitlements and distribution pipeline remain unchanged.
Cloud Folder Sync still works with folders selected in iCloud Drive, Dropbox,
or another local filesystem provider. Release code coverage is disabled, and
the script checks first-party warnings and CLI instrumentation.

To build without provisioning:

```bash
scripts/build-run-local.sh --unsigned
```

The products and build logs are written under:

```text
build-run-local/Build/Products/Release/
```

This is a local runnable build. It does not create an archive or DMG and does
not install the app or plugin. Use `scripts/build-release-local.sh` for the
Developer ID archive and DMG release pipeline.

## Refresh From Upstream

Keep fork changes as focused commits and reapply them to the current upstream
tip instead of merging an old integration branch:

```bash
git fetch upstream
git switch main
git merge --ff-only upstream/main
git switch -c inonio-next
```

Then reapply only the fork behavior still absent upstream, run the focused
tests, and finish with the signed local Release build:

```bash
scripts/build-run-local.sh
```

The Mac-only configuration sync records live under
`typewhisper-sync/mac-config-ops/`. The shared `typewhisper-sync/ops/` stream
must remain compatible with iPhone clients and contain only upstream schemas
for dictionaries, snippets, and history. Do not add Mac configuration records
to that shared stream.

## Current Fork Audit

### Selective Mac Sync

The Premium **Sync** window has local checkboxes for workflows, prompt actions,
profiles, and settings/hotkeys alongside upstream's history and inbox options.
Existing sync setups migrate with all four enabled. New setups start with them
off. Choices are persisted per Mac and are not themselves synchronized.

Disabling a category pauses its exports and imports without deleting local or
cloud data. Its previous sync state and unprocessed remote operations are kept
so it can catch up when enabled again. Settings still use the existing allowlist;
credentials and device-specific configuration are not included. Profiles with
missing referenced prompt actions show a warning.

`inonio6` is based on `upstream/main` at `15ddecc2` (September 14, 2026).
The previous work is preserved on `inonio5` in commit `097ac4c3`; `inonio4`
is also unchanged. Local `main` was fast-forwarded to the fetched upstream tip.

The fork behavior still required from `inonio4` is:

- explicit local premium mode with a 99-device lifetime license;
- stopping active dictation from global and workflow dictation hotkeys;
- Mac configuration sync for workflows, prompt actions, profiles, and a safe
  settings allowlist;
- retired Soniox realtime model migration and filtering;
- local development/Soniox build helpers and the runnable Release build.

Current upstream already provides Escape press consumption, cancellation
modes (double Escape, single Escape, and instant), Soniox exact token-fragment
concatenation, persistent live sessions, language hints, translation and prompt
metadata, control-token filtering, finalization timeout, and stable-preview
fallback. Those historical implementations were not reapplied. Hebrew spacing
regressions remain as tests of upstream's collector, without the old overlap
heuristic that could remove repeated words.

The configuration sync integration preserves upstream history and inbox sync,
including audio transfers and the existing state decoder. It also syncs the
new cancellation-mode preference. The redesigned Premium UI respects explicit
local mode without pretending to have an Apple account session.

## Focused Verification

September 14 refresh results: 204 app regressions and 50 Soniox tests passed.
The 65 sync tests were rerun after adjusting their background UserDefaults
capture for the new toolchain, with no first-party warnings. The signed Release
app and Soniox bundle built successfully; deep signature verification and the
CLI instrumentation check passed. The built app reports automatic iCloud as
disabled, and its helper has no upstream iCloud container entitlement.

No installed app, plugin, or user-data directory was replaced by this refresh.

```bash
xcodebuild test -skipPackagePluginValidation \
  -project TypeWhisper.xcodeproj -scheme TypeWhisper \
  -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO \
  -only-testing:TypeWhisperTests/CloudFolderSyncTests \
  -only-testing:TypeWhisperTests/CLISupportTests \
  -only-testing:TypeWhisperTests/HotkeyServiceCompatibilityTests \
  -only-testing:TypeWhisperTests/PremiumSettingsViewTests \
  -only-testing:TypeWhisperTests/TypeWhisperIntegrationTests/testWorkflowDictationHotkeyStopsAnActiveRecording \
  -only-testing:TypeWhisperTests/TypeWhisperIntegrationTests/testGlobalDictationHotkeyStopsAnActiveRecording \
  -only-testing:TypeWhisperTests/TypeWhisperIntegrationTests/testHandleCancelHotkey_firstEscapeDuringRecordingShowsWarningWithoutCancelling \
  -only-testing:TypeWhisperTests/TypeWhisperIntegrationTests/testHandleCancelHotkey_secondEscapeDuringRecordingCancels \
  -only-testing:TypeWhisperTests/TypeWhisperIntegrationTests/testHandleCancelHotkey_firstEscapeDuringRecordingCancelsWhenConfirmationDisabled \
  -only-testing:TypeWhisperTests/TypeWhisperIntegrationTests/testHandleCancelHotkey_secondEscapeDuringRecordingRestoresAudioThenResumesMediaBeforeImmediateStop \
  -only-testing:TypeWhisperTests/TypeWhisperIntegrationTests/testHandleCancelHotkey_processingRequiresSecondEscapeToCancel \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO

swift test --package-path TypeWhisperPluginSDK --filter SonioxPluginTests
```

For a corrupt old SwiftPM checkout, use a fresh scratch directory instead of
changing dependency versions:

```bash
swift test --package-path TypeWhisperPluginSDK \
  --scratch-path /tmp/typewhisper-inonio6-sdk-tests \
  --disable-dependency-cache --filter SonioxPluginTests
```
