# Fork Sync Notes

This branch rebuilds the still-needed local fork changes on top of current
upstream without merging or rebasing stale fork branches.

## Current Sync

- Branch: `inonio4`
- Upstream base: `upstream/main` at `f5b55f9083a66f93911c6ddf49539c7b1e5094a5`
- Date: 2026-06-02
- Note: this rebuild ports the remaining `inonio3` behavior after upstream added
  microphone boost, live-session language/number-normalization metadata, and the
  local release build script.

## Reference Commits

These `inonio2` commits were used as implementation references only:

- `3fc97b9` - Escape suppression behavior.
- `a9362fc` - double-Escape setting.
- `c9d6491` - Soniox live session behavior.
- `5c40cf5` - local runnable Release build script.
- `edfdf19` - documentation wording inspiration.

## Ported Changes

- Escape cancellation now reports whether dictation handled Escape. Hotkey
  handling suppresses Escape only when recording or processing actually consumes
  the key.
- Recording cancellation still defaults to the safer double-Escape flow. A
  General settings toggle, "Require double Escape to cancel recording", can make
  the first Escape cancel immediately while recording.
- Soniox now implements `LiveLanguageHintTranscriptionCapablePlugin` so live
  transcript preview uses a persistent realtime session. The session preserves
  language hints, translation mode, dictionary context, and the selected Soniox
  model.
- Soniox transcript parsing filters Soniox control tokens such as `<end>` and
  `<fin>` from live, WebSocket, and REST transcript paths.
- Live-session finalization now has a timeout and can fall back to the cached
  Soniox live preview. The fallback preserves upstream number normalization.
- `scripts/build-run-local.sh` builds a local Apple Silicon Release app using
  normal Xcode project signing, writes logs under `build-run-local`, runs
  `scripts/check_first_party_warnings.sh`, and prints the built app path.

## Superseded Changes

- `b5a9551` was not ported. Upstream commit `d8ec583` added Dictation Only
  workflow engine/model overrides, which covers the intended path without
  carrying the stale fork implementation forward.
- Upstream `scripts/build-release-local.sh` overlaps with the local run script
  but creates a DMG and disables signing by default. `build-run-local.sh` remains
  for the project-signing runnable-app flow.
- README and AGENTS fork-change notes from `edfdf19` were not copied directly.
  This file is the maintained sync record for the rebuilt fork changes.

## Repeat Procedure

1. Fetch upstream and create a fresh branch from the fetched `upstream/main`.

   ```sh
   git fetch upstream
   git switch -c <new-branch> upstream/main
   ```

2. Compare the fork reference commits against current upstream behavior.

   ```sh
   git show --stat 3fc97b9 a9362fc c9d6491 5c40cf5 edfdf19
   git log --oneline upstream/main -- TypeWhisper TypeWhisperPluginSDK scripts docs
   ```

3. Rebuild only changes that are still missing from upstream. Prefer adapting
   code to current upstream architecture over cherry-picking stale commits.

4. Document each decision in this file: base commit, branch name, reference
   commits, ported changes, and superseded changes.

5. Run the focused verification commands before opening a PR.

   ```sh
   xcodebuild test -project TypeWhisper.xcodeproj -scheme TypeWhisper -destination 'platform=macOS' -only-testing:TypeWhisperTests/APIRouterAndHandlersTests
   xcodebuild test -project TypeWhisper.xcodeproj -scheme TypeWhisper -destination 'platform=macOS' -only-testing:TypeWhisperTests/StreamingHandlerTests
   xcodebuild test -project TypeWhisper.xcodeproj -scheme TypeWhisper -destination 'platform=macOS' -only-testing:TypeWhisperTests/PluginManifestValidationTests
   xcodebuild build -project TypeWhisper.xcodeproj -scheme SonioxPlugin -configuration Debug -destination 'platform=macOS'
   xcodebuild build -project TypeWhisper.xcodeproj -scheme TypeWhisper -configuration Debug -destination 'platform=macOS'
   bash scripts/build-run-local.sh
   ```
