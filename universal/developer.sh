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
    set choices to {"Register and check this build", "Check setup", "Play with dialogue and history", "Play with dialogue only", "Play with history only", "Choose another Atlas app", "Show build details", "Back up manual saves", "Forget this registration", "Show file report"}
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
# Atlas loads the extension itself. Identify just the library to check and
# fingerprint. Do not rename, load or copy libraries out of the selected app.
resolve_viewer() {
    local dir="$app/Contents/Frameworks" candidate filename
    local pattern='^libatlas_viewer([._-](macos|osx|template_release|template_debug|release|debug|x86_64|arm64|universal)){0,4}[.]dylib$'
    viewer_count=0
    viewer_path=Contents/Frameworks/libatlas_viewer.dylib
    for candidate in "$dir"/libatlas_viewer*.dylib; do
        [ -e "$candidate" ] || [ -L "$candidate" ] || continue
        filename="${candidate##*/}"
        [[ "$filename" =~ $pattern ]] || continue
        viewer_count=$((viewer_count+1))
        viewer_path="Contents/Frameworks/$filename"
    done
    lib="$app/$viewer_path"
}
# Only recognized app-relative names belong in the shareable report.
# Never print file(1) output or a custom build name.
item_status() {
    local rel="$1" kind="$2" path="$app/$1" desc reason="" parent
    parent="$(dirname "$path")"
    if [ -d "$parent" ] && [ ! -x "$parent" ]; then
        reason="Parent folder inaccessible"
    elif [ -L "$path" ] && [ ! -e "$path" ]; then
        reason="Broken link"
    elif [ ! -e "$path" ]; then
        if [ "$kind" = folder ]; then reason="Missing folder"; else reason="Missing file"; fi
    elif [ "$kind" = folder ]; then
        if [ ! -d "$path" ]; then reason="Expected a folder"
        elif [ ! -r "$path" ] || [ ! -x "$path" ]; then reason="Folder inaccessible"; fi
    elif [ ! -f "$path" ]; then
        reason="Expected a file"
    elif [ ! -r "$path" ]; then
        reason="File unreadable"
    elif [ ! -s "$path" ]; then
        reason="Empty file"
    elif [ "$kind" = player ] && [ ! -x "$path" ]; then
        reason="Not executable"
    elif [ "$kind" = player ] || [ "$kind" = viewer ]; then
        if desc="$(/usr/bin/file -bL "$path" 2>/dev/null)"; then
            case "$desc" in
                *Mach-O*"$arch"*) ;;
                *Mach-O*) reason="No $arch support" ;;
                *) reason="Not a Mac binary" ;;
            esac
        else
            reason="Cannot inspect CPU"
        fi
    fi
    if [ -n "$reason" ]; then
        failures=$((failures+1))
        if [ "$kind" = folder ]; then missing_data=1; fi
    else
        reason=OK
    fi
    report="$report
$reason  |  $rel"
}
inventory() {
    local f name i high=-1 count=0 empty=0 warnings="" data=0 reason
    # Stock packs have a numbered sequence and base_text. Newer or custom
    # layouts may differ, so inventory never changes the launch decision.
    if [ -d "$res/assets" ] && [ -r "$res/assets" ] && [ -x "$res/assets" ]; then
        for f in "$res/assets"/*; do
            if [ -e "$f" ]; then data=1; break; fi
        done
        if [ "$data" = 0 ]; then report="$report
Note • No visible entries in Contents/Resources/assets"; fi
    fi
    if [ ! -d "$res/packs" ] || [ ! -r "$res/packs" ] || [ ! -x "$res/packs" ]; then return 0; fi
    for f in "$res/packs"/*.atlaspack; do
        [ -f "$f" ] || continue
        count=$((count+1))
        if [ ! -r "$f" ] || [ ! -s "$f" ]; then empty=$((empty+1)); fi
        name="${f##*/}"
        case "$name" in
            base_[0-9][0-9].atlaspack)
                i="${name:5:2}"
                i=$((10#$i))
                if [ "$i" -gt "$high" ]; then high=$i; fi ;;
        esac
    done
    report="$report
Contents/Resources/packs • $count .atlaspack files, $empty empty or unreadable"
    if [ "$count" = 0 ]; then
        report="$report
Note • No .atlaspack files found. Verify the Mac data setup."
        return 0
    fi
    if [ "$high" -lt 0 ]; then high=0; fi
    for ((i=-1; i<=high; i++)); do
        if [ "$i" = -1 ]; then name=base_text.atlaspack; else name="$(printf 'base_%02d.atlaspack' "$i")"; fi
        f="$res/packs/$name"
        reason=""
        if [ ! -f "$f" ]; then reason="Missing"
        elif [ ! -r "$f" ]; then reason="Unreadable"
        elif [ ! -s "$f" ]; then reason="Empty"; fi
        if [ -n "$reason" ]; then
            if [ "${#warnings}" -gt 185 ]; then warnings="$warnings …"; break; fi
            warnings="$warnings
$reason  |  packs/$name"
        fi
    done
    if [ -n "$warnings" ]; then
        report="$report
Note • Check the base pack sequence.$warnings"
    fi
}
file_report() {
    local missing_data=0
    failures=0
    report="Frankenstein Developer 3.0.4 • macOS $os ($arch)"
    if [ ! -d "$app" ]; then
        failures=1
        report="$report
Selected app folder not found. Choose the installed XenoAtlas.app."
    elif [ ! -d "$app/Contents" ]; then
        failures=1
        report="$report
Missing app folder  |  Contents
Select the whole XenoAtlas.app in Finder."
    else
        item_status Contents/MacOS/XenoAtlas player
        if [ "$viewer_count" -gt 1 ]; then
            failures=$((failures+1))
            report="$report
Multiple viewer libraries  |  Contents/Frameworks
Choose a build with one viewer library. Keep the original files intact."
        else
            item_status "$viewer_path" viewer
            if [ "$viewer_count" = 0 ]; then
                report="$report
No recognized release or debug viewer found either."
            fi
        fi
        item_status Contents/Resources/XenoAtlas.pck pack
        item_status Contents/Resources/assets folder
        item_status Contents/Resources/packs folder
        inventory
        if [ -f "$app/Contents/MacOS/Frankenstein" ] && [ ! -f "$exe" ]; then
            report="$report

You selected the Frankenstein launcher. Choose XenoAtlas.app."
        elif [ "$missing_data" = 1 ]; then
            report="$report

Select the prepared Atlas app. A bare export may still need the Atlas Mac data setup. Do not create empty folders."
        fi
    fi
    if [ "$failures" = 0 ]; then
        report="$report

All five path checks passed. Pack versions are unverified."
    fi
}
show_report() {
    local action
    printf '%s\n' "$report"
    if [ "$ui" = 0 ]; then return 0; fi
    action="$(/usr/bin/osascript - "$report" "$failures" <<'APPLE'
on run argv
    activate
    set details to item 1 of argv
    set lastButton to "Choose another app"
    if (item 2 of argv) is "0" then set lastButton to "Back"
    set resultBox to display dialog details with title "Atlas file report" buttons {"Done", "Copy report", lastButton} default button 3
    set picked to button returned of resultBox
    if picked is "Copy report" then set the clipboard to details
    return picked
end run
APPLE
    )" || exit 0
    case "$action" in
        "Choose another app") app="" ;;
        "Copy report") if [ "$failures" != 0 ]; then app=""; fi ;;
        "Back") ;;
        *) exit 0 ;;
    esac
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
        --diagnose) choice=10 ;;
        --backup) choice=8 ;;
        --forget) choice=9 ;;
        *) stop "Unknown action." ;;
    esac
    app="$2"
    [ -n "$app" ] || stop "Missing Atlas app path."
elif [ -f "$prefs" ]; then
    IFS= read -r app < "$prefs" || app=""
    [ -d "$app" ] || app=""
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
    local previous="$uid" previous_lib="$lib"
    resolve_viewer
    [ "$viewer_count" = 1 ] && [ "$lib" = "$previous_lib" ] ||
        stop "Atlas viewer selection changed. Quit the build process and start again."
    fingerprint
    [ "$uid" = "$previous" ] || stop "Atlas changed during the check. Quit the build process and start again."
    verify_support
}
locate() {
    res="$app/Contents/Resources"
    stock="$res/XenoAtlas.pck"
    exe="$app/Contents/MacOS/XenoAtlas"
    resolve_viewer
}
identify() {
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
    case "$app" in *$'\n'*|*$'\r'*) stop "Unsupported line break in the app path." ;; esac
    if [ -d "$app" ]; then
        app="$(cd -- "$app" 2>/dev/null && pwd -P)" || stop "Cannot open the selected app folder. Check access in Finder."
    fi
    locate
    file_report
    if [ "$failures" != 0 ] || { [ "$ui" = 0 ] && [ "$choice" = 10 ]; }; then
        show_report
        if [ "$ui" = 0 ]; then
            if [ "$failures" != 0 ]; then exit 1; fi
            exit 0
        fi
        continue
    fi
    identify
    if [ "$ui" = 1 ]; then choice="$(menu)" || stop "Could not open the menu."; fi
    case "$choice" in
        0) exit 0 ;;
        6) app=""; continue ;;
        10) show_report; continue ;;
        7) msg "macOS $os ($arch)
$state • $short
Pack SHA-256
$sha
Executable SHA-256
$engine
Viewer SHA-256 ($viewer_path)
$viewer"
           if [ "$ui" = 0 ]; then exit 0; fi
           continue ;;
        1) confirm "Run this trusted Atlas build for a headless setup check? Only register apps you built or already trust.

$app
$label • $short
$viewer_path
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
