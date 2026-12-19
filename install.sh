#!/bin/bash
# Install a pinned GitHub release on macOS using only system tools.
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077

version=2.1.4
digest=f9dba17cebdcf6aa63f17a5af77945a9aaa09b51b5ee495dcfff512e8b1cab21
url="https://github.com/SHRaymondJ/TideQuota/releases/download/v$version/TideQuota-$version-macOS.dmg"
mode=install
dest= image= target= work= stage= mountpoint=
json=0 launch=0
for arg in "$@"; do [[ "$arg" != --json ]] || json=1; done

# Keep stdout machine-readable. Paths are the only user input in a response.
finish() {
    local code=$1 status=$2 message=$3 path
    if (( json )); then
        path=${target//\\/\\\\}
        path=${path//\"/\\\"}
        printf '{"status":"%s","version":"%s","path":"%s","message":"%s"}\n' "$status" "$version" "$path" "$message"
    else
        printf '%s: %s\n' "$status" "$message"
        [[ -z "$target" ]] || printf '%s\n' "$target"
    fi
    exit "$code"
}
invalid() { finish 2 invalid_arguments "Invalid arguments. Run bash install.sh --help."; }
conflict() { finish 4 conflict "$1"; }
bad_image() { finish 6 verification_failed "$1"; }
failed() { finish 7 install_failed "$1"; }

while (( $# )); do
    case "$1" in
        --check|--verify-only) [[ $mode == install ]] || invalid; mode=$1 ;;
        --dest|--dmg)
            [[ -n "${2:-}" && "$2" != -* && "$2" != *[[:cntrl:]]* ]] || invalid
            if [[ $1 == --dest ]]; then
                [[ -z "$dest" ]] || invalid
                dest=$2
            else
                [[ -z "$image" ]] || invalid
                image=$2
            fi
            shift ;;
        --json) ;;
        --launch) launch=1 ;;
        -h|--help)
            cat <<'HELP'
Usage: bash install.sh [--check | --verify-only] [--dmg FILE] [--dest DIR] [--launch] [--json]
Default: verify the pinned release, then install into ~/Applications. Never overwrite.
  --check        Read-only, offline. Inspect ~/Applications and /Applications.
  --verify-only  Verify the disk image and both bundles without installing.
  --dmg FILE     Use a local copy of the pinned release instead of downloading.
  --dest DIR     Use only this application directory for checking or installing.
  --launch       Request launch after verifying the installation (install mode only).
  --json         Emit one JSON object with status, version, path and message.
Exit: 0 success, 2 arguments, 3 platform, 4 conflict, 5 download, 6 verification,
      7 installation, 8 launch. The ad hoc build is not notarized by Apple.
HELP
            exit 0 ;;
        *) invalid ;;
    esac
    shift
done
[[ $mode == install || $launch == 0 ]] || invalid
[[ $mode != --check || -z "$image" ]] || invalid
if [[ $(uname -s) != Darwin ]] || ! os=$(sw_vers -productVersion) || (( ${os%%.*} < 26 )); then
    finish 3 unsupported "TideQuota requires macOS 26 or later."
fi
case "$(uname -m)" in arm64|x86_64) ;; *) finish 3 unsupported "Expected Apple silicon or Intel." ;; esac

# Ad hoc signatures alone do not prove origin. Pin the release's full code
# directory hashes for both architectures, including the widget, for offline checks.
check_bundle() {
    local bundle=$1 id=$2 info="$1/Contents/Info.plist" arch expected release=$5
    [[ -d "$bundle" && ! -L "$bundle" && -f "$info" && ! -L "$info" ]] || return 1
    [[ $(plutil -extract CFBundleIdentifier raw "$info") == "$id" ]] || return 1
    [[ $(plutil -extract CFBundleShortVersionString raw "$info") == "$release" ]] || return 1
    codesign --verify --strict --all-architectures --deep "$bundle" || return 1
    for arch in arm64 x86_64; do
        if [[ $arch == arm64 ]]; then expected=$3; else expected=$4; fi
        codesign -d --arch "$arch" --verbose=4 "$bundle" 2>&1 |
            grep -Fx "CandidateCDHashFull sha256=$expected" >/dev/null || return 1
    done
}
check_app() {
    check_bundle "$1" app.tidequota.mac \
        601293807f129f448d5cc4cbd159e4ac2bcad3989538f8bb9ba44d093531690b \
        0d8f6868c5aa03544905e5130cba035f69ee8025ea990834f960faca60f53c9b "$version" &&
    check_bundle "$1/Contents/PlugIns/TideWidget.appex" app.tidequota.mac.Widget \
        5069e750ae8185d036a1adc2c4a67a1aace70b19a97039b247dfcccf0f1b59b6 \
        bd97f623b1b4656d99cb33d53c301c399fe513d377498b5227503dfd4c285027 "$version"
}
check_213() {
    check_bundle "$1" app.tidequota.mac \
        8d342fa273879a2fdf9aca88ad02269c009b22798e561884806bca1cdd0160f9 \
        1db6588fde0fc37aa775533cac1e71ad8f7c6d6f66db03dceb65da7033656400 2.1.3 &&
    check_bundle "$1/Contents/PlugIns/TideWidget.appex" app.tidequota.mac.Widget \
        9e0475bb5307f9722f5f2d17c356e6e07f857b8bd8b727b547971ac1e898fb63 \
        567cfb293dfe5f5ae2e3e51c707cb448958194fb241e06cd360df91dfb2564c5 2.1.3
}
check_212() {
    check_bundle "$1" app.tidequota.mac \
        39648550ab91fb72d48f7a1bccebdad9cd508abf2bbec3db51aa99e37ed05441 \
        2c42206a12dc587d27333525004c5a0eaa23d416576370c612603ce75cd7e5fd 2.1.2 &&
    check_bundle "$1/Contents/PlugIns/TideWidget.appex" app.tidequota.mac.Widget \
        27701d4937997a11bd10996f0ecc89c4b82b3adc4daf403ee7471dfa3608699f \
        b52443ed36567071f67a56b48adac3c9cebd455fd0180ee8879a36e20728ed70 2.1.2
}
check_211() {
    check_bundle "$1" app.tidequota.mac \
        3ad8580028e23d4bb64ae4060aea315647a3fce957baf1ae4178fcb5b0755600 \
        f6360a9c34a65bda6ed2b01df9a12c887152107c56e958ba81de55e32fa9faa4 2.1.1 &&
    check_bundle "$1/Contents/PlugIns/TideWidget.appex" app.tidequota.mac.Widget \
        cd327b69e5e097fddff42305cbb7fb0a6d7a80eebd3523eccf0d34940c0a4d9c \
        4441f407751e654361a91636721907a27a5e699847246c464b6400935d302e5b 2.1.1
}
check_210() {
    check_bundle "$1" app.tidequota.mac \
        69b594a159c436bd5d318051836de5926ea69aaebc231b3ecc99c2325a64b97c \
        37bda8199ad5eb21754a0fd1516048b7cdaab8bbdc9a152b20ebda8a6a2da725 2.1.0 &&
    check_bundle "$1/Contents/PlugIns/TideWidget.appex" app.tidequota.mac.Widget \
        8ac7a360bf44f573b20871ac3a734e251b0aefa4b3a81edbcf05ac06a33eaca1 \
        be0be9a7428c2249b1a2dc9978d2a9c6e27819a23fcee452a4d769d97f2d1bc4 2.1.0
}
check_201() {
    check_bundle "$1" app.tidequota.mac \
        921bfb3dfda6524e8fe2ec4a16df125d710ca008394cc82c244d753060e89e1e \
        540ad5d45e45660452982675327562ad6ef871cad3c772780794db50ce967f17 2.0.1 &&
    check_bundle "$1/Contents/PlugIns/TideWidget.appex" app.tidequota.mac.Widget \
        d84c603904f56c253839325689e5bc0e0f97d5f44d56f19f5d8705669cdaafc1 \
        3bc0b5dc5db2690f2a821af77338323e109520c7fa3853229e18dad19cc438db 2.0.1
}
# Recognize verified 2.0.x installs without silently replacing them.
check_previous_install() {
    check_bundle "$1" app.tidequota.mac \
        6a77835a0a6ebf46039e04ec52c6e5973656aa640051cfbcef07013d6345f55f \
        81f9afc887528e56406f1101c86a4f20f59ede2c9046d67556c564eff23aa5be 2.0.0 &&
    check_bundle "$1/Contents/PlugIns/TideWidget.appex" app.tidequota.mac.Widget \
        c5bd405a0c70b83c1887980b13273d4bddb328f557f06d2feb8f9664e346cc5a \
        f61ecdac69c55fb75e9820b8eea97371515e91a5d0e592973359f184a203d1b4 2.0.0
}
installed() {
    if (( launch )); then
        open "$target" || finish 8 launch_failed "Installed. Open the app in Finder and review any macOS prompt."
        finish 0 "$1" "Launch requested. Check for a macOS prompt before adding the widget."
    fi
    finish 0 "$1" "Open once, then add TideQuota from Notification Center > Edit Widgets."
}
present() { [[ -e "$1" || -L "$1" ]]; }
if [[ $mode != --verify-only ]]; then
    if [[ -n $dest ]]; then
        [[ $dest == /* ]] || dest="$PWD/$dest"
        while [[ $dest == */ && $dest != / ]]; do dest=${dest%/}; done
    else
        dest="$HOME/Applications"
        if present /Applications/TideQuota.app; then
            ! present "$dest/TideQuota.app" || conflict "Multiple copies detected. Review both Applications folders."
            dest=/Applications
        fi
    fi
    [[ $dest != *[[:cntrl:]]* ]] || invalid
    target="$dest/TideQuota.app"
    [[ ! -L "$dest" ]] || conflict "The application directory is a symbolic link."
    if present "$dest" && [[ ! -d "$dest" || ! -x "$dest" ]]; then
        conflict "The application directory is inaccessible or is a file."
    fi
    if present "$target"; then
        if check_app "$target" 2>/dev/null; then
            installed already_installed
        elif check_213 "$target" 2>/dev/null; then
            version=2.1.3
            installed already_installed
        elif check_212 "$target" 2>/dev/null; then
            version=2.1.2
            installed already_installed
        elif check_211 "$target" 2>/dev/null; then
            version=2.1.1
            installed already_installed
        elif check_210 "$target" 2>/dev/null; then
            version=2.1.0
            installed already_installed
        elif check_201 "$target" 2>/dev/null; then
            version=2.0.1
            installed already_installed
        elif check_previous_install "$target" 2>/dev/null; then
            version=2.0.0
            installed already_installed
        fi
        conflict "Existing app does not match a known release. Nothing was replaced or launched."
    fi
    [[ $mode != --check ]] || finish 0 ready "Compatible Mac. TideQuota is not installed here."
fi

cleanup() {
    [[ -z $stage ]] || rm -rf -- "$stage"
    if [[ -n $mountpoint ]] && ! hdiutil detach -quiet "$mountpoint"; then
        printf 'Unmount the read-only image at %s before removing temporary files.\n' "$mountpoint" >&2
        return
    fi
    [[ -z $work ]] || rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
work=$(mktemp -d "${TMPDIR:-/tmp}/TideQuota.XXXXXXXX") || failed "Could not create a temporary directory."
dmg="$work/release.dmg"
if [[ -n $image ]]; then
    [[ -f "$image" ]] && ditto --qtn "$image" "$dmg" || bad_image "Cannot read the supplied image."
else
    curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --connect-timeout 25 --max-time 600 --retry 2 -o "$dmg" "$url" ||
        finish 5 download_failed "Download failed. Retry or use --dmg with the official release."
fi
actual=$(shasum -a 256 < "$dmg") && [[ ${actual%% *} == "$digest" ]] || bad_image "SHA-256 mismatch."
# CLI downloads can lack Finder's quarantine marker. Only mark our temporary copy.
if ! xattr -p com.apple.quarantine "$dmg" >/dev/null 2>&1; then
    xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");TideQuota Installer;" "$dmg" ||
        failed "Cannot mark the image for macOS security review."
fi
mkdir "$work/mounted" || failed "Cannot prepare the mount point."
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$work/mounted" "$dmg" ||
    bad_image "Cannot mount the verified image read-only."
mountpoint="$work/mounted"
app="$mountpoint/TideQuota.app"
check_app "$app" || bad_image "App or widget verification failed."
if [[ $mode == --verify-only ]]; then
    finish 0 verified "Image, version, architectures and release signatures verified."
fi
mkdir -p "$dest" || failed "Cannot create the destination."
stage=$(mktemp -d "$dest/.TideQuota.XXXXXXXX") || failed "Choose a writable destination."
ditto --qtn "$app" "$stage/TideQuota.app" || failed "Cannot copy the application."
# Preserve the source image's quarantine even if its volume did not propagate it.
qtn=$(xattr -px com.apple.quarantine "$dmg") && [[ -n "$qtn" ]] &&
    xattr -wx com.apple.quarantine "$qtn" "$stage/TideQuota.app" || failed "Cannot preserve quarantine."
check_app "$stage/TideQuota.app" || bad_image "The copied app failed verification."
! present "$target" || conflict "Another app appeared during installation."
mv -n "$stage/TideQuota.app" "$dest/" || failed "Cannot install the verified app."
! present "$stage/TideQuota.app" || conflict "Another app appeared during installation."
check_app "$target" || failed "Cannot confirm the installed copy. Check the destination."
installed installed
