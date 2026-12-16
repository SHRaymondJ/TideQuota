#!/bin/bash
# Package an existing Release build. Run from anywhere with bash package.sh.
# The DMG and its portable checksum are written next to the source directory.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
release=2.0.0
name="TideQuota-$release-macOS.dmg"
out=$(cd .. && pwd -P)
app=build/Derived/Build/Products/Release/TideQuota.app
guide=Docs/TideQuota-Guide.pdf
license=LICENSE

fail() { echo "Packaging stopped: $*" >&2; exit 1; }
for path in "$out/$name" "$out/$name.sha256"; do
    [[ ! -e "$path" && ! -L "$path" ]] || fail "Will not overwrite $(basename "$path")."
done
[[ -d "$app" && -s "$guide" && -s "$license" ]] || fail "Build the app and supply the guide and license first."
[[ $(head -c 5 "$guide") == '%PDF-' ]] || fail "Invalid guide."

verify_bundle() {
    local bundle="$1" identifier="$2" executable="$3"
    local info="$bundle/Contents/Info.plist" version
    [[ $(plutil -extract CFBundleIdentifier raw "$info") == "$identifier" ]] || fail "Unexpected bundle identifier."
    [[ $(plutil -extract CFBundleExecutable raw "$info") == "$executable" ]] || fail "Unexpected executable."
    version=$(plutil -extract CFBundleShortVersionString raw "$info")
    [[ "$version" == "$release" || "$version.0" == "$release" ]] || fail "Unexpected marketing version."
    local archs
    archs=$(/usr/bin/lipo -archs "$bundle/Contents/MacOS/$executable")
    [[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || fail "$executable needs both architectures."
    /usr/bin/codesign --verify --strict --all-architectures --deep "$bundle"
    echo "Verified $executable $version (arm64 + x86_64)."
}

verify_app() {
    verify_bundle "$1/Contents/PlugIns/TideWidget.appex" app.tidequota.mac.Widget TideWidget
    verify_bundle "$1" app.tidequota.mac TideQuota
}

# Debug symbols can embed the developer's home directory even in Release builds.
check_paths() {
    local f
    while IFS= read -r -d '' f; do
        if grep -aFq -e '/Users/' -e '/private/var/folders/' -e '/.codex/conversation-artifacts/' "$f"; then
            fail "Local paths in $(basename "$f"). Use a stripped Release build and recheck its signature."
        else
            [[ $? == 1 ]] || fail "Could not inspect $(basename "$f")."
        fi
    done < <(find "$@" -type f -print0)
}
verify_app "$app"
check_paths "$app" "$guide" "$license"

work=$(mktemp -d "$out/.TideQuota-package.XXXXXXXX")
payload="$work/payload"
image="$work/$name"
mountpoint="$work/mounted"
mounted=0
cleanup() {
    if [[ $mounted == 1 ]]; then
        hdiutil detach -quiet "$mountpoint" || { echo "Unmount the read-only test volume before cleaning up." >&2; return 1; }
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
mkdir "$payload" "$mountpoint"

for item in "$app" "$guide" "$license"; do
    /usr/bin/ditto --noextattr --norsrc --noacl "$item" "$payload/$(basename "$item")"
done
ln -s /Applications "$payload/Applications"
verify_app "$payload/TideQuota.app"
hdiutil create -quiet -volname "TideQuota $release" -fs HFS+ -format UDZO \
    -srcfolder "$payload" "$image"
hdiutil verify -quiet "$image"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mountpoint" "$image"
mounted=1
/sbin/mount | awk -v needle=" on $mountpoint (" 'index($0, needle) && /read-only/ { ok=1 } END { exit !ok }' || fail "Read-only mount could not be confirmed."
verify_app "$mountpoint/TideQuota.app"
[[ -L "$mountpoint/Applications" && $(readlink "$mountpoint/Applications") == /Applications ]] || fail "Invalid Applications link."
cmp "$guide" "$mountpoint/$(basename "$guide")"
cmp "$license" "$mountpoint/$(basename "$license")"
diff -qr "$app" "$mountpoint/TideQuota.app"
echo "Verified read-only volume, application contents, guide, license and Applications link."
hdiutil detach -quiet "$mountpoint"
mounted=0

# hdiutil can cache the source volume UUID on the image after verification.
if xattr -p com.apple.diskimages.recentcksum "$image" >/dev/null 2>&1; then
    xattr -d com.apple.diskimages.recentcksum "$image"
fi

# Publish only after validation. Hard links fail if a destination already exists.
(
    cd "$work"
    shasum -a 256 "$name" > "$name.sha256"
    shasum -a 256 -c "$name.sha256"
)
ln "$image" "$out/$name"
ln "$image.sha256" "$out/$name.sha256"
cat "$out/$name.sha256"
