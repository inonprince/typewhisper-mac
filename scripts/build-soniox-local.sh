#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mode="dev"
skip_build=false

usage() {
  cat >&2 <<'USAGE'
Usage: scripts/build-soniox-local.sh [--dev | --production] [--skip-build]

  --dev         Build Debug and install for TypeWhisper-Dev (default).
  --production  Build Release and install for TypeWhisper.
  --skip-build  Install the existing product from the matching DerivedData path.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dev) mode="dev"; shift ;;
    --production) mode="production"; shift ;;
    --skip-build) skip_build=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'error: unknown option: %s\n' "$1" >&2; usage; exit 2 ;;
  esac
done

if [[ "$mode" == "dev" ]]; then
  configuration="Debug"
  derived_data_path="$repo_root/.build/DerivedData-Dev"
  support_name="TypeWhisper-Dev"
else
  configuration="Release"
  derived_data_path="$repo_root/.build/DerivedData-Release"
  support_name="TypeWhisper"
fi

products_dir="$derived_data_path/Build/Products/$configuration"
intermediates_dir="$derived_data_path/Build/Intermediates.noindex"
built_bundle="$products_dir/SonioxPlugin.bundle"
plugins_dir="$HOME/Library/Application Support/$support_name/Plugins"
installed_bundle="$plugins_dir/SonioxPlugin.bundle"

log() {
  printf '[soniox-local-build] %s\n' "$*"
}

if [[ "$skip_build" == false ]]; then
  log "building SonioxPlugin ($configuration)"
  xcodebuild build \
    -skipPackagePluginValidation \
    -project "$repo_root/TypeWhisper.xcodeproj" \
    -target SonioxPlugin \
    -configuration "$configuration" \
    SYMROOT="$derived_data_path/Build/Products" \
    OBJROOT="$intermediates_dir" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=YES \
    ENABLE_CODE_COVERAGE=NO \
    CODE_SIGN_IDENTITY='-' \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO
fi

if [[ ! -d "$built_bundle" ]]; then
  log "error: built bundle was not found at $built_bundle"
  exit 1
fi
if [[ ! -f "$built_bundle/Contents/Resources/manifest.json" ]]; then
  log "error: built bundle does not contain manifest.json"
  exit 1
fi

mkdir -p "$plugins_dir"
staging_dir="$(mktemp -d "${TMPDIR:-/tmp}/soniox-install.XXXXXX")"
trap 'rm -rf "$staging_dir"' EXIT
ditto "$built_bundle" "$staging_dir/SonioxPlugin.bundle"
xattr -cr "$staging_dir/SonioxPlugin.bundle" >/dev/null 2>&1 || true

rm -rf "$installed_bundle"
ditto "$staging_dir/SonioxPlugin.bundle" "$installed_bundle"

log "installed bundle: $installed_bundle"
log "restart $support_name to load the updated plugin"
