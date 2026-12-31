#!/bin/bash
# Finder and command-line entry point. Compatible with the macOS system Bash.
set -eu
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
here="$(cd "$(dirname "$0")/../Resources" && pwd -P)"
support="$here/Support"
interactive=0
[ "$#" -ne 0 ] || interactive=1
msg() {
    printf '%s\n' "$1"
    if [ "$interactive" -eq 1 ]; then
        /usr/bin/osascript - "$1" <<'APPLE' >/dev/null
on run argv
    activate
    display dialog (item 1 of argv) with title "Frankenstein Mac Preview" buttons {"OK"} default button "OK"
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
        set a to choose file with prompt "Select the XenoAtlas.app you normally play" of type {"com.apple.application-bundle"}
        return POSIX path of a
    on error number -128
        return ""
    end try
end run
APPLE
}
menu() {
    /usr/bin/osascript - "$app" "$last" "$label" <<'APPLE'
on run argv
    set choices to {"Check setup", "Play with dialogue and history", "Play with dialogue only", "Play with history only", "Choose a different app", "Back up manual saves"}
    set defaultMode to item ((item 2 of argv) as integer) of choices
    set question to (item 3 of argv) & "  •  Dialogue preview" & return & (item 1 of argv) & return & return & "Check setup verifies the temporary pack without starting gameplay."
    activate
    set picked to choose from list choices with title "Frankenstein Mac Preview" with prompt question default items {defaultMode} OK button name "Open" cancel button name "Quit"
    if picked is false then return "0"
    repeat with i from 1 to count of choices
        if (item 1 of picked) is (item i of choices) then return i as text
    end repeat
    return "0"
end run
APPLE
}
[ "$(/usr/bin/uname -s)" = Darwin ] || stop "This launcher requires macOS."
arch="$(/usr/bin/uname -m)"
if [ "$arch" = x86_64 ] && [ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then
    arch=arm64
fi
case "$arch" in
    arm64) label="Apple Silicon" ;;
    x86_64) label="Intel Mac" ;;
    *) stop "Unknown Mac CPU." ;;
esac
os="$(/usr/bin/sw_vers -productVersion)"
/usr/bin/awk -v v="$os" -v a="$arch" 'BEGIN {split(v,b,"[.]"); exit !(b[1]+0>=11 || (a=="x86_64" && b[1]+0==10 && b[2]+0>=15))}' ||
    stop "This preview requires macOS 10.15 or later on Intel or 11 or later on Apple Silicon."
(cd "$support" && /usr/bin/shasum -a 256 -c SHA256SUMS.txt >/dev/null) ||
    stop "Missing or changed files. Extract a fresh copy of the complete preview."
home="$HOME/Library/Application Support/Frankenstein Mac Preview/$arch"
prefs="$home/launcher.txt"
last=1
app=""
if [ "$interactive" -eq 0 ]; then
    [ "$#" -eq 2 ] || stop "Use --identify, --check, --both, --boxes-only or --history-only followed by the path to XenoAtlas.app."
    case "$1" in
        --identify) choice=7 ;;
        --check) choice=1 ;;
        --both) choice=2 ;;
        --boxes-only) choice=3 ;;
        --history-only) choice=4 ;;
        *) stop "Unknown launch option." ;;
    esac
    app="$2"
elif [ -f "$prefs" ]; then
    { IFS= read -r app || app=""
      IFS= read -r last || last=1
    } < "$prefs"
    [ -d "$app/Contents/MacOS" ] || app=""
    case "$last" in 1|2|3|4) ;; *) last=1 ;; esac
fi
save_choice() {
    local tmp
    tmp="$(mktemp "$home/launcher.XXXXXXXX")" || return 1
    printf '%s\n%s\n' "$app" "$last" > "$tmp" && mv -f "$tmp" "$prefs"
}
backup() {
    local dst="" src name
    [ ! -d "$home/launcher.lock" ] || stop "Quit the running preview before backing up."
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
    if [ -n "$dst" ]; then msg "Verified preview card backup in $dst"; else msg "No manual preview saves found yet."; fi
}
inspect_arch() {
    local info
    info="$(/usr/bin/file -bL "$1")" || return 1
    case "$info" in *Mach-O*"$arch"*) return 0 ;; *) return 1 ;; esac
}
release_session() {
    if [ -n "$work" ]; then
        rm -f "$work/Preview.pck"
        rmdir "$work" 2>/dev/null || true
    fi
    rm -f "$lock/pid"
    rmdir "$lock" 2>/dev/null || true
}
acquire() {
    lock="$home/launcher.lock"
    work=""
    if ! mkdir "$lock" 2>/dev/null; then
        if [ -r "$lock/pid" ]; then
            pid="$(cat "$lock/pid")"
            case "$pid" in
                ''|*[!0-9]*) ;;
                *) if ! kill -0 "$pid" 2>/dev/null; then
                       rm -f "$lock/pid" && rmdir "$lock" 2>/dev/null || true
                   fi ;;
            esac
        fi
        mkdir "$lock" 2>/dev/null || stop "Another preview is running. Close it before trying again."
    fi
    trap release_session EXIT
    printf '%s\n' "$$" > "$lock/pid"
    work="$(mktemp -d "$home/session.XXXXXXXX")"
}
while :; do
    if [ "$interactive" -eq 1 ]; then
        if [ -z "$app" ]; then
            app="$(pick)" || stop "The macOS file picker did not open."
            [ -n "$app" ] || exit 0
        fi
        choice="$(menu)" || stop "The macOS mode chooser did not open."
    fi
    case "$choice" in
        0) exit 0 ;;
        1|2|7) flags=dialogue,history ;;
        3) flags=dialogue ;;
        4) flags=history ;;
        5) app=""; continue ;;
        6) backup; continue ;;
        *) stop "Unknown mode." ;;
    esac
    [ -d "$app/Contents" ] || stop "Choose the installed XenoAtlas.app."
    app="$(cd "$app" && pwd -P)"
    res="$app/Contents/Resources"
    stock="$res/XenoAtlas.pck"
    [ -f "$stock" ] || stop "The selected app is missing XenoAtlas.pck."
    sha="$(/usr/bin/shasum -a 256 < "$stock")"
    sha="$(printf '%.64s' "$sha")"
    if [ "$choice" = 7 ]; then
        printf 'macOS %s (%s)\nPack SHA-256 %s\n' "$os" "$arch" "$sha"
        exit 0
    fi
    id="$(printf '%s' "$sha" | /usr/bin/shasum -a 256)"
    id="$(printf '%.64s' "$id")"
    /usr/bin/awk -v a="$arch" -v b="$id" '$1==a && $2==b && NF==3 {n++} END {exit n!=1}' "$support/builds.txt" ||
        stop "Unrecognized Atlas pack for $label. No game launched. Please send only your build ID and this information privately.

macOS $os ($arch)
Pack SHA-256
$sha"
    exe="$app/Contents/MacOS/XenoAtlas"
    lib="$app/Contents/Frameworks/libatlas_viewer.dylib"
    [ -x "$exe" ] && [ -f "$lib" ] && [ -d "$res/assets" ] && [ -d "$res/packs" ] ||
        stop "Incomplete app. Finish regular Atlas setup and make sure it plays first."
    inspect_arch "$exe" && inspect_arch "$lib" ||
        stop "The Atlas executable and viewer library must both support $label. No game launched."
    mkdir -p "$home/data" "$home/logs"
    acquire
    export FRANKENSTEIN_HOME="$home" FRANKENSTEIN_FLAGS="$flags"
    export ATLAS_DATA_DIR="$home/data" ATLAS_ASSET_ROOT="$res/assets"
    export ATLAS_AUTOSAVE_DIR="$home/data/_local/autosaves" ATLAS_USER_DIR_MOVE=0
    export ATLAS_UPDATE_CHECK=0 ATLAS_CRASH_REPORTS=0 ATLAS_TESTER_REPORTS=0
    pack="$work/Preview.pck"
    cd "$app/Contents/MacOS"
    log="$home/logs"
    rm -f "$log/assemble.log" "$log/check.log"
    "$exe" --headless --audio-driver Dummy --quit-after 180 --log-file "$log/assemble.log" \
        --script "$support/make.gd" -- "$stock" "$support/dialogue.gd" "$pack" "$support/builds.txt" "$arch" &&
        [ -s "$pack" ] && grep -q '^FRANKENSTEIN PACK VERIFIED ' "$log/assemble.log" ||
        stop "Assembly failed. See assemble.log in the preview logs. No gameplay started."
    "$exe" --headless --audio-driver Dummy --quit-after 180 --main-pack "$pack" --log-file "$log/check.log" --script "$support/check.gd" &&
        grep -q '^FRANKENSTEIN DIALOGUE CHECK PASSED' "$log/check.log" ||
        stop "Dialogue check failed. See check.log in the preview logs. No gameplay started."
    if [ "$choice" = 1 ]; then
        msg "Setup passed on $label. The dialogue hook loaded in a separate preview profile. Choose Play to test a conversation."
        if [ "$interactive" -eq 0 ]; then exit 0; fi
        last=2
        save_choice || msg "Unable to remember the selected app."
        release_session
        trap - EXIT
        continue
    fi
    "$exe" --main-pack "$pack" --log-file "$log/play.log" || stop "The game exited with an error. See play.log in the preview logs."
    last="$choice"
    save_choice || msg "Unable to remember the selected mode."
    exit 0
done
