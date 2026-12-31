#!/bin/bash
# Standalone developer edition. No changes to the normal preview or to Atlas.
set -eu
set -o pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
support="$(cd "$(dirname "$0")/../Resources/Support" && pwd -P)"
ui=0
[ "$#" -ne 0 ] || ui=1
msg() {
    printf '%s\n' "$1"
    if [ "$ui" = 1 ]; then
        /usr/bin/osascript - "$1" <<'APPLE' >/dev/null
on run argv
    activate
    display dialog (item 1 of argv) with title "Frankenstein Developer" buttons {"OK"} default button "OK"
end run
APPLE
    fi
}
stop() { msg "$1"; exit 1; }
pick() {
    /usr/bin/osascript - <<'APPLE'
on run
    activate
    try
        set selectedApp to choose file with prompt "Choose a trusted XenoAtlas.app you built or already run" of type {"com.apple.application-bundle"}
        return POSIX path of selectedApp
    on error number -128
        return ""
    end try
end run
APPLE
}
menu() {
    /usr/bin/osascript - "$app" "$label" "$short" "$state" "$default" <<'APPLE'
on run argv
    set choices to {"Register and check this build", "Check setup", "Play with dialogue and history", "Play with dialogue only", "Play with history only", "Choose another Atlas app", "Show build details", "Back up manual saves", "Forget this registration"}
    set promptText to (item 2 of argv) & "  •  " & (item 4 of argv) & "  •  " & (item 3 of argv) & return & (item 1 of argv)
    set firstOption to item ((item 5 of argv) as integer) of choices
    activate
    set picked to choose from list choices with title "Frankenstein Developer" with prompt promptText default items {firstOption} OK button name "Continue" cancel button name "Quit"
    if picked is false then return "0"
    repeat with i from 1 to count of choices
        if (item 1 of picked) is (item i of choices) then return i as text
    end repeat
    return "0"
end run
APPLE
}
confirm() {
    if [ "$ui" = 0 ]; then return 0; fi
    /usr/bin/osascript - "$1" "$2" <<'APPLE' >/dev/null
on run argv
    activate
    display dialog (item 1 of argv) with title "Frankenstein Developer" buttons {"Cancel", item 2 of argv} default button 1 cancel button 1
end run
APPLE
}
digest() { /usr/bin/shasum -a 256 | /usr/bin/awk 'NR==1 {print $1}'; }
valid_hash() { [[ "$1" =~ ^[0-9a-f]{64}$ ]]; }
compatible() {
    local desc
    desc="$(/usr/bin/file -bL "$1")" || return 1
    case "$desc" in *Mach-O*"$arch"*) return 0 ;; *) return 1 ;; esac
}
[ "$(/usr/bin/uname -s)" = Darwin ] || stop "This preview needs macOS."
arch="$(/usr/bin/uname -m)"
if [ "$arch" = x86_64 ] && [ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then arch=arm64; fi
case "$arch" in
    arm64) label="Apple Silicon" ;;
    x86_64) label="Intel Mac" ;;
    *) stop "Unsupported CPU." ;;
esac
os="$(/usr/bin/sw_vers -productVersion)"
/usr/bin/awk -v v="$os" -v a="$arch" 'BEGIN {split(v,b,"[.]"); exit !(b[1]+0>=11 || (a=="x86_64" && b[1]+0==10 && b[2]+0>=15))}' ||
    stop "Requires macOS 10.15 on Intel or 11 on Apple Silicon, or newer."
verify_support() {
    [ "$(digest < "$support/SHA256SUMS.txt")" = '@SUPPORT_MANIFEST@' ] &&
        (cd "$support" && /usr/bin/shasum -a 256 -c SHA256SUMS.txt >/dev/null) ||
        stop "Preview files changed. Extract a fresh copy. Do not edit builds.txt."
}
verify_support
[ -n "$HOME" ] && [ "$HOME" != / ] || stop "No Mac user folder."
root="$HOME/Library/Application Support/Frankenstein Developer/$arch"
prefs="$root/last-app.txt"
app=""
if [ "$ui" = 0 ]; then
    [ "$#" -eq 2 ] || stop "Give a mode and the path to XenoAtlas.app. See START HERE.txt."
    case "$1" in
        --register) choice=1 ;;
        --check) choice=2 ;;
        --both) choice=3 ;;
        --boxes-only) choice=4 ;;
        --history-only) choice=5 ;;
        --identify) choice=7 ;;
        --backup) choice=8 ;;
        --forget) choice=9 ;;
        *) stop "Unknown action." ;;
    esac
    app="$2"
    [ -n "$app" ] || stop "Missing Atlas app path."
elif [ -f "$prefs" ]; then
    IFS= read -r app < "$prefs" || app=""
    [ -d "$app/Contents/MacOS" ] || app=""
fi

fingerprint() {
    sha="$(digest < "$stock")" || stop "Could not read the Atlas pack."
    engine="$(digest < "$exe")" || stop "Could not read the Atlas executable."
    viewer="$(digest < "$lib")" || stop "Could not read the Atlas viewer library."
    valid_hash "$sha" && valid_hash "$engine" && valid_hash "$viewer" || stop "Build identification failed."
    id="$(printf '%s' "$sha" | digest)"
    uid="$(printf '%s\n' "$arch" "$sha" "$engine" "$viewer" | digest)"
    valid_hash "$id" && valid_hash "$uid" || stop "Build identification failed."
}
unchanged() {
    local previous="$uid"
    fingerprint
    [ "$uid" = "$previous" ] || stop "Atlas changed during the check. Quit the build process and start again."
    verify_support
}
identify() {
    app="$(cd "$app" && pwd -P)"
    case "$app" in *$'\n'*|*$'\r'*) stop "Unsupported line break in the app path." ;; esac
    res="$app/Contents/Resources"
    stock="$res/XenoAtlas.pck"
    exe="$app/Contents/MacOS/XenoAtlas"
    lib="$app/Contents/Frameworks/libatlas_viewer.dylib"
    [ -f "$stock" ] && [ -f "$exe" ] && [ -x "$exe" ] && [ -f "$lib" ] &&
        [ -d "$res/assets" ] && [ -d "$res/packs" ] ||
        stop "Incomplete app. Check the Atlas app, viewer library, assets and packs. Run normal Atlas first."
    compatible "$exe" && compatible "$lib" ||
        stop "The executable and viewer library must both support $label. Universal apps run the host CPU slice."
    fingerprint
    short="$(printf '%.12s' "$uid")"
    home="$root/$uid"
    record="$home/registration.txt"
    [ ! -L "$root" ] && [ ! -L "$home" ] && [ ! -L "$record" ] || stop "Unexpected link in the developer profile."
    state="New build"
    default=1
    if [ -f "$record" ]; then state="Registered"; default=3; fi
}
cleanup() {
    if [ -n "$work" ]; then
        rm -f "$work/Preview.pck" "$work/recipe.txt" "$work/save.tmp" "$work/path.tmp" "$work/expected.txt"
        rmdir "$work" 2>/dev/null || true
    fi
    rm -f "$lock/pid"
    rmdir "$lock" 2>/dev/null || true
}
acquire() {
    mkdir -p "$home"
    lock="$home/session.lock"
    work=""
    [ ! -L "$lock" ] || stop "Unexpected session lock."
    if ! mkdir "$lock" 2>/dev/null; then
        if [ -f "$lock/pid" ]; then
            local pid
            pid="$(cat "$lock/pid")"
            case "$pid" in
                ''|*[!0-9]*) ;;
                *) if ! kill -0 "$pid" 2>/dev/null; then
                       rm -f "$lock/pid" && rmdir "$lock" 2>/dev/null || true
                   fi ;;
            esac
        fi
        mkdir "$lock" 2>/dev/null || stop "A session is already open for this build."
    fi
    trap cleanup EXIT
    printf '%s\n' "$$" > "$lock/pid"
    work="$(mktemp -d "$home/session.XXXXXXXX")"
}
backup() {
    local dst="" name src
    for name in slot1.mcd slot2.mcd; do
        src="$home/data/cards/$name"
        if [ -f "$src" ] && [ ! -L "$src" ]; then
            if [ -z "$dst" ]; then
                mkdir -p "$home/Backups"
                dst="$(mktemp -d "$home/Backups/$(date +%Y%m%d-%H%M%S).XXXXXXXX")"
            fi
            cp "$src" "$dst/$name" && cmp -s "$src" "$dst/$name" || stop "Backup verification failed."
        fi
    done
    if [ -n "$dst" ]; then msg "Verified developer save backup in $dst"; else msg "No manual saves for this build."; fi
}
preflight() {
    local expected output pinned log pack summary header
    # Match only a plain Godot 4.4 PCK before starting the trusted local player.
    header="$(/usr/bin/od -An -tx1 -N24 < "$stock" | tr -d '[:space:]')"
    case "$header" in
        47445043020000000400000004000000????????00000000) ;;
        *) stop "Unsupported Atlas pack. This preview requires an unencrypted Godot 4.4 pack." ;;
    esac
    pinned="$(/usr/bin/awk -v a="$arch" -v b="$id" '$1==a && $2==b {print $3}' "$support/builds.txt")"
    expected=inspect
    if [ -n "$pinned" ] && [ "$pinned" != inspect ]; then
        valid_hash "$pinned" || stop "Invalid supplied profile."
        expected="$pinned"
    fi
    if [ -f "$record" ]; then
        output="$(head -n 1 "$record")"
        valid_hash "$output" || stop "Damaged registration. Forget this registration and check again."
        printf '%s\n' "$output" "$uid" > "$work/expected.txt"
        cmp -s "$record" "$work/expected.txt" || stop "Mismatched registration. Forget this registration and check again."
        [ "$expected" = inspect ] || [ "$expected" = "$output" ] || stop "Stored output differs from the supplied profile."
        expected="$output"
    elif [ "$choice" != 1 ]; then
        stop "Unregistered build. Select Register and check this build first."
    fi
    printf '%s %s %s\n' "$arch" "$id" "$expected" > "$work/recipe.txt"
    pack="$work/Preview.pck"
    log="$home/logs"
    mkdir -p "$home/data" "$log"
    export FRANKENSTEIN_HOME="$home" FRANKENSTEIN_FLAGS="$flags"
    export ATLAS_DATA_DIR="$home/data" ATLAS_ASSET_ROOT="$res/assets"
    export ATLAS_AUTOSAVE_DIR="$home/data/_local/autosaves" ATLAS_USER_DIR_MOVE=0
    export ATLAS_UPDATE_CHECK=0 ATLAS_CRASH_REPORTS=0 ATLAS_TESTER_REPORTS=0
    rm -f "$log/assemble.log" "$log/check.log"
    cd "$app/Contents/MacOS"
    "$exe" --headless --audio-driver Dummy --quit-after 180 --log-file "$log/assemble.log" \
        --script "$support/make.gd" -- "$stock" "$support/dialogue.gd" "$pack" "$work/recipe.txt" "$arch" &&
        [ -s "$pack" ] || stop "Assembly failed for $short. See the developer profile's logs/assemble.log. No gameplay started."
    output="$(digest < "$pack")"
    valid_hash "$output" && grep -Fxq "FRANKENSTEIN PACK VERIFIED $output" "$log/assemble.log" ||
        stop "The temporary pack could not be verified."
    [ "$expected" = inspect ] || [ "$expected" = "$output" ] || stop "Generated output changed. Nothing was registered."
    "$exe" --headless --audio-driver Dummy --quit-after 180 --main-pack "$pack" --log-file "$log/check.log" --script "$support/check.gd" &&
        grep -Fxq 'FRANKENSTEIN DIALOGUE CHECK PASSED' "$log/check.log" ||
        stop "Dialogue setup failed for $short. See the developer profile's logs/check.log. No gameplay started."
    unchanged
    [ "$(digest < "$pack")" = "$output" ] || stop "Temporary pack changed during setup."
    if [ "$choice" = 1 ] && [ ! -f "$record" ]; then
        printf '%s\n' "$output" "$uid" > "$work/save.tmp"
        mv "$work/save.tmp" "$record"
    fi
    printf '%s\n' "$app" > "$work/path.tmp"
    mv -f "$work/path.tmp" "$prefs"
    case "$choice" in
        1) msg "Registered $short on $label. Setup passed. Choose Play to test the first conversation." ;;
        2) msg "Setup passed for $short on $label. No gameplay started." ;;
        *) "$exe" --main-pack "$pack" --log-file "$log/play.log" || stop "Atlas exited with an error. See logs/play.log." ;;
    esac
}
while :; do
    if [ -z "$app" ]; then
        app="$(pick)" || stop "Could not open the app picker."
        [ -n "$app" ] || exit 0
    fi
    [ -d "$app/Contents" ] || stop "Select a working XenoAtlas.app."
    identify
    if [ "$ui" = 1 ]; then choice="$(menu)" || stop "Could not open the menu."; fi
    case "$choice" in
        0) exit 0 ;;
        6) app=""; continue ;;
        7) msg "macOS $os ($arch)
$state • $short
Pack SHA-256
$sha
Executable SHA-256
$engine
Viewer SHA-256
$viewer"
           if [ "$ui" = 0 ]; then exit 0; fi
           continue ;;
        1) confirm "Run this trusted Atlas build for a headless setup check? Only register apps you built or already trust.

$app
$label • $short
Pack SHA-256
$sha" "Register and check" || continue ;;
        9) confirm "Forget registration $short? This keeps all saves and backups." "Forget" || continue ;;
        2|3|4|5|8) ;;
        *) stop "Unknown action." ;;
    esac
    if [ "$choice" != 1 ] && [ "$choice" != 8 ] && [ ! -f "$record" ]; then
        msg "Unregistered build. Select Register and check this build first."
        if [ "$ui" = 0 ]; then exit 1; fi
        continue
    fi
    acquire
    unchanged
    case "$choice" in
        8) backup ;;
        9) rm -f "$record"; msg "Registration forgotten. Saves and backups kept." ;;
        *) case "$choice" in
               4) flags=dialogue ;;
               5) flags=history ;;
               *) flags=dialogue,history ;;
           esac
           preflight ;;
    esac
    cleanup
    trap - EXIT
    [ "$ui" = 1 ] || exit 0
    case "$choice" in 3|4|5) exit 0 ;; esac
done
