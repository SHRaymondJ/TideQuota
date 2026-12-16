#!/bin/bash
# Run offline. Optionally pass an official, locally downloaded DMG for the happy path.
set -euo pipefail
if [[ $# -gt 1 || ( $# == 1 && ! -f "$1" ) ]]; then
    echo "Usage: bash Tests/install.sh [path/to/release.dmg]" >&2
    exit 2
fi
installer="$(cd "$(dirname "$0")/.." && pwd -P)/install.sh"
work=$(mktemp -d "${TMPDIR:-/tmp}/TideQuota-install.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
work=$(cd "$work" && pwd -P)
export HOME="$work/home" TMPDIR="$work/tmp/" CFFIXED_USER_HOME="$work/home"
dest="$work/Applications \"测试\""
app="$dest/TideQuota.app"
bad="$work/not a disk image.dmg"
mkdir -p "$HOME" "$TMPDIR" "$dest"
printf 'invalid image\n' > "$bad"

fail() { echo "Installer test failed: $*" >&2; exit 1; }
field() { /usr/bin/plutil -extract "$1" raw -expect string -o - - <<< "$reply"; }
expect() {
    local code=$1 status=$2 actual=0
    shift 2
    reply=$(/bin/bash "$installer" --json --dest "$dest" "$@") || actual=$?
    [[ "$actual" == "$code" ]] || fail "$status expected exit $code, got $actual ($reply)"
    [[ "$reply" != *$'\n'* ]] || fail "Expected one JSON line for $status"
    [[ "$(field status)" == "$status" ]] || fail "Expected $status, got $reply"
    [[ -n "$(field version)" && -n "$(field message)" ]] || fail "Missing version or message"
    field path >/dev/null || fail "Missing path"
}

expect 0 ready --check
[[ "$(field path)" == "$app" ]] || fail "Destination did not round-trip through JSON"
expect 2 invalid_arguments --check --verify-only --dmg "$bad"
expect 2 invalid_arguments --check --dmg "$bad"
expect 2 invalid_arguments --check --launch
expect 2 invalid_arguments --verify-only --launch
dest="$bad" expect 4 conflict --check
expect 6 verification_failed --verify-only --dmg "$bad"
expect 6 verification_failed --dmg "$bad"
[[ ! -e "$app" && ! -L "$app" ]] || fail "Invalid image left an application behind"

mkdir "$app"
echo "preserve" > "$app/marker"
expect 4 conflict --check
if [[ $# == 1 ]]; then expect 4 conflict --dmg "$1"; fi
[[ "$(cat "$app/marker")" == preserve ]] || fail "Unknown app was modified"
mv "$app" "$work/unknown"
ln -s "$work/missing" "$app"
expect 4 conflict --check
[[ -L "$app" && ! -e "$work/missing" ]] || fail "Dangling app link was followed"
unlink "$app"
ln -s "$dest" "$work/linked"
dest="$work/linked" expect 4 conflict --check
echo "Offline installer checks passed."

if [[ $# == 1 ]]; then
    expect 0 verified --verify-only --dmg "$1"
    [[ ! -e "$app" ]] || fail "Verification installed the app"
    expect 0 installed --dmg "$1"
    [[ -d "$app" && ! -L "$app" ]] || fail "Missing application bundle"
    /usr/bin/codesign --verify --deep --strict --all-architectures "$app"
    /usr/bin/xattr -p com.apple.quarantine "$app" >/dev/null || fail "Quarantine missing"
    inode=$(/usr/bin/stat -f %i "$app")
    expect 0 already_installed --check
    expect 0 already_installed --dmg "$1"
    [[ "$(/usr/bin/stat -f %i "$app")" == "$inode" ]] || fail "Repeated install replaced the app"
    mkdir "$work/alias"
    ln -s "$app" "$work/alias/TideQuota.app"
    dest="$work/alias" expect 4 conflict --check
    # A modified copy of the real widget must never pass as the release.
    printf 'damaged' >> "$app/Contents/PlugIns/TideWidget.appex/Contents/Info.plist"
    expect 4 conflict --check
    expect 4 conflict --dmg "$1"
    [[ "$(/usr/bin/stat -f %i "$app")" == "$inode" ]] || fail "Damaged copy was replaced"
    echo "Release image checks passed."
fi
