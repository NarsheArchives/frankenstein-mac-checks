#!/bin/bash
set -eu
umask 077
fail() { printf '%s\n' "$*" >&2; exit 1; }
here="$(cd "$(dirname "$0")" && pwd -P)"
check=0
identify=0
flags=dialogue,history
while [ "$#" -gt 0 ]; do
    case "$1" in
        --check) check=1 ;;
        --identify) identify=1 ;;
        --boxes-only) flags=dialogue ;;
        --history-only) flags=history ;;
        --*) fail "Unknown option $1" ;;
        *) break ;;
    esac
    shift
done
[ "$#" -le 1 ] || fail "Give the path to a single XenoAtlas.app."
[ "$(/usr/bin/uname -s)" = Darwin ] || fail "This preview requires macOS."
arch="$(/usr/bin/uname -m)"
case "$arch" in
    arm64|x86_64) ;;
    *) fail "Unknown Mac architecture." ;;
esac
app="${1:-$here/../XenoAtlas_mac/XenoAtlas.app}"
[ -d "$app/Contents/MacOS" ] || fail "Pass the installed XenoAtlas.app path after Preview.command. See README.txt."
bundle="$(cd "$app" && pwd -P)"
exe="$bundle/Contents/MacOS/XenoAtlas"
resources="$bundle/Contents/Resources"
stock="$resources/XenoAtlas.pck"
[ -f "$stock" ] || fail "Missing XenoAtlas.pck inside the selected app."
if [ "$identify" -eq 1 ]; then
    # Read metadata only. Do not start Atlas or create a data folder.
    digest="$(/usr/bin/shasum -a 256 < "$stock")"
    printf 'macOS %s (%s)\nPack SHA-256 %s\n' "$(/usr/bin/sw_vers -productVersion)" "$arch" "${digest%% *}"
    exit 0
fi
[ -x "$exe" ] && [ -f "$bundle/Contents/Frameworks/libatlas_viewer.dylib" ] || fail "Incomplete Atlas app."
[ -d "$resources/assets" ] && [ -d "$resources/packs" ] || fail "Finish the Mac setup in the Atlas instructions first."
home="$HOME/Library/Application Support/Frankenstein Dialogue Preview"
mkdir -p "$home/data" "$home/logs"
export FRANKENSTEIN_HOME="$home" FRANKENSTEIN_FLAGS="$flags"
export ATLAS_DATA_DIR="$home/data" ATLAS_ASSET_ROOT="$resources/assets"
export ATLAS_AUTOSAVE_DIR="$home/data/_local/autosaves" ATLAS_USER_DIR_MOVE=0
export ATLAS_UPDATE_CHECK=0 ATLAS_CRASH_REPORTS=0 ATLAS_TESTER_REPORTS=0
work="$(/usr/bin/mktemp -d "$home/session.XXXXXXXX")" || fail "Cannot create preview workspace."
pack="$work/Preview.pck"
cleanup() {
    /bin/rm -f "$pack"
    /bin/rmdir "$work" 2>/dev/null || true
}
trap cleanup EXIT
cd "$bundle/Contents/MacOS"
echo "Checking the Atlas build and assembling a temporary dialogue pack..."
"$exe" --headless --audio-driver Dummy --quit-after 180 --log-file "$home/logs/assemble.log" --script "$here/make.gd" -- "$stock" "$here/dialogue.gd" "$pack" ||
    fail "Pack creation failed. See $home/logs/assemble.log"
[ -s "$pack" ] && /usr/bin/grep -q 'FRANKENSTEIN PACK VERIFIED' "$home/logs/assemble.log" || fail "Pack did not pass verification."
"$exe" --headless --audio-driver Dummy --quit-after 180 --main-pack "$pack" --log-file "$home/logs/check.log" --script "$here/check.gd" ||
    fail "The Atlas dialogue check failed. See $home/logs/check.log"
/usr/bin/grep -q 'FRANKENSTEIN DIALOGUE CHECK PASSED' "$home/logs/check.log" || fail "The preview could not confirm its data folder and dialogue route."
echo "Dialogue check passed. Preview data lives in $home/data."
if [ "$check" -eq 0 ]; then
    echo "Keep this window open until the game closes."
    "$exe" --main-pack "$pack" --log-file "$home/logs/play.log"
fi
