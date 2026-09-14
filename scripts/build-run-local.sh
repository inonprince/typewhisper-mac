#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project_dir="$(dirname "$script_dir")"
project="$project_dir/TypeWhisper.xcodeproj"
build_dir="$project_dir/build-run-local"
local_entitlements="$build_dir/TypeWhisperICloudBridge-NoICloud.entitlements"
destination="platform=macOS,arch=arm64"
configuration="Release"
use_project_signing=true

usage() {
  cat >&2 <<'USAGE'
Usage: scripts/build-run-local.sh [--project-signing | --unsigned]

Build a local arm64 Release app and Soniox plugin without archiving or
installing them. The default uses the Apple developer team configured in
CodeSigning.local.xcconfig. Use --unsigned to build without provisioning.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project-signing) use_project_signing=true; shift ;;
    --unsigned) use_project_signing=false; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'error: unknown option: %s\n' "$1" >&2; usage; exit 2 ;;
  esac
done

log() {
  printf '[typewhisper-local-release] %s\n' "$*"
}

build_arguments=(
  -skipPackagePluginValidation
  ENABLE_CODE_COVERAGE=NO
  TYPEWHISPER_ICLOUD_HELPER_ENTITLEMENTS="$local_entitlements"
  TYPEWHISPER_ICLOUD_ENABLED=NO
)
signing_arguments=()
if [[ "$use_project_signing" == true ]]; then
  signing_arguments+=(
    -allowProvisioningUpdates
    PROVISIONING_PROFILE_SPECIFIER=
  )
else
  signing_arguments+=(
    CODE_SIGN_IDENTITY=-
    CODE_SIGNING_REQUIRED=NO
    CODE_SIGNING_ALLOWED=NO
  )
fi

rm -rf "$build_dir"
mkdir -p "$build_dir"

cp "$project_dir/TypeWhisperICloudBridge/TypeWhisperICloudBridge.entitlements" "$local_entitlements"
/usr/libexec/PlistBuddy \
  -c 'Delete :com.apple.developer.icloud-container-identifiers' \
  "$local_entitlements"
/usr/libexec/PlistBuddy \
  -c 'Delete :com.apple.developer.icloud-services' \
  "$local_entitlements"
/usr/libexec/PlistBuddy \
  -c 'Delete :com.apple.developer.ubiquity-container-identifiers' \
  "$local_entitlements"

log "resolving Swift packages"
xcodebuild -resolvePackageDependencies \
  -project "$project" \
  -scheme TypeWhisper

set -o pipefail

log "signing: $([[ "$use_project_signing" == true ]] && echo project settings || echo unsigned)"
log "building TypeWhisper ($configuration)"
xcodebuild build \
  -project "$project" \
  -scheme TypeWhisper \
  -configuration "$configuration" \
  -derivedDataPath "$build_dir" \
  -destination "$destination" \
  "${build_arguments[@]}" \
  "${signing_arguments[@]}" |
  tee "$build_dir/typewhisper-build.log"

bash "$script_dir/check_first_party_warnings.sh" \
  "$build_dir/typewhisper-build.log"

log "building SonioxPlugin ($configuration)"
xcodebuild build \
  -project "$project" \
  -scheme SonioxPlugin \
  -configuration "$configuration" \
  -derivedDataPath "$build_dir" \
  -destination "$destination" \
  "${build_arguments[@]}" \
  "${signing_arguments[@]}" |
  tee "$build_dir/soniox-plugin-build.log"

bash "$script_dir/check_first_party_warnings.sh" \
  "$build_dir/soniox-plugin-build.log"

products_dir="$build_dir/Build/Products/$configuration"
app_path="$products_dir/TypeWhisper.app"
soniox_bundle_path="$products_dir/SonioxPlugin.bundle"

if [[ ! -d "$app_path" ]]; then
  log "error: app was not found at $app_path"
  exit 1
fi
if [[ ! -d "$soniox_bundle_path" ]]; then
  log "error: Soniox plugin was not found at $soniox_bundle_path"
  exit 1
fi

bash "$script_dir/check_release_binary_instrumentation.sh" \
  "$app_path/Contents/MacOS/typewhisper-cli"

log "app: $app_path"
log "Soniox plugin: $soniox_bundle_path"
