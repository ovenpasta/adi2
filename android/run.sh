#!/usr/bin/env bash
# Installs the showcase APK on a device, checks it, and uninstalls it, also
# when interrupted: runs self_check, whose results it reads in the log, and
# then each program for a few seconds, which must keep running without an
# unhandled exception. The device must be unlocked, with its screen on.
# Usage: ADB="adb -s SERIAL" run.sh APK [PROGRAM...]
#   By default all programs of the APK.
# Environment:
#   ADB          adb command with options (required); under WSL it may be the
#                Windows adb.exe
#   APP_ID       default: org.example.adi. Must not be on the device yet
#   SECONDS_EACH how long each program runs, default 4
#   SCREENSHOTS  a directory: a picture of each program there. It shows the
#                whole screen, status bar included, and is only taken while the
#                app has the focus
#   KEEP         1: leave the app installed at the end
# Reads no log but the app's own: the tag "adi", and crashes of its processes.
# Exit status: 0 if every check passed.
set -uo pipefail

apk=${1:?usage: ADB=... $0 APK [PROGRAM...]}
shift
read -r -a adb <<< "${ADB:?set it to the adb command}"
id=${APP_ID:-org.example.adi}
each=${SECONDS_EACH:-4}
shots=${SCREENSHOTS:-}
passed=0 failed=0 installed= stage=
pass() { echo "PASS: $*"; passed=$((passed + 1)); }
fail() { echo "FAIL: $*"; failed=$((failed + 1)); }
die() { echo "error: $*" >&2; exit 1; }

#  device COMMAND: its output, and its status on the device, which adb.exe
#  loses. 255, and no output, if the device doesn't answer.
device() {
    local text try
    for try in 1 2 3; do
        text=$(timeout 60 "${adb[@]}" shell "($1) 2>&1; echo \"[exit \$?]\"" \
                   < /dev/null 2>&1 | tr -d '\r')
        if [[ $text =~ ^(.*)\[exit\ ([0-9]+)\]$ ]]; then
            printf %s "${BASH_REMATCH[1]}"
            return "${BASH_REMATCH[2]}"
        fi
        sleep 1
    done
    return 255
}

#  installed, absent, or unknown if the device doesn't say
app_status() {
    local text
    text=$(device "pm path $id; echo asked")
    case $text in
        package:*asked*) echo installed ;;
        asked*) echo absent ;;
        *) echo unknown ;;
    esac
}

#  Its output is captured before it is searched: grep -q would end the pipe
#  early, which pipefail takes for a failure
has() { grep -qE -- "$1" <<< "$2"; }

app_log() { device "logcat -d -v threadtime -T '$since' -s adi:V"; }
crashes() { device "logcat -d -b crash -v brief -T '$since' | grep -F '$id'"; }
mark_time() {
    since=$(device "date '+%m-%d %H:%M:%S.000'")
    since=${since%$'\n'}
}

cleanup() {
    local try state=unknown
    trap - EXIT
    if [ "$installed" = yes ] && [ "${KEEP:-}" = 1 ]; then
        device "am force-stop $id" > /dev/null
        echo "$id left installed: $ADB uninstall $id"
    elif [ -n "$installed" ]; then
        for try in 1 2 3; do
            device "am force-stop $id" > /dev/null
            timeout 60 "${adb[@]}" uninstall "$id" < /dev/null > /dev/null 2>&1
            state=$(app_status)
            [ "$state" != absent ] || break
            sleep 2
        done
        case $state in
            absent) echo "$id uninstalled" ;;
            installed) echo "WARNING: $id is still installed: $ADB uninstall $id" >&2 ;;
            *) echo "WARNING: no answer from the device: $id may still be" \
                    "installed: $ADB uninstall $id" >&2 ;;
        esac
    fi
    [ -z "$stage" ] || rm -f "$stage"
}

# wait_log PATTERN SECONDS: until the app's log has it; the log is in $log
wait_log() {
    local end=$((SECONDS + $2))
    while [ $SECONDS -lt $end ]; do
        log=$(app_log)
        has "$1" "$log" && return
        sleep 1
    done
    return 1
}

start() {
    device "am force-stop $id" > /dev/null
    sleep 1
    mark_time
    device "am start -n $id/adi.android.ProgramsActivity -e program $1" > /dev/null
}

picture() {
    [ -n "$shots" ] || return
    mkdir -p "$shots"
    if [[ $(device "dumpsys window | grep mCurrentFocus") == *"$id/"* ]]; then
        timeout 30 "${adb[@]}" exec-out screencap -p < /dev/null > "$shots/$1.png"
    fi
}

[ -f "$apk" ] || die "no $apk"
if [ $# = 0 ]; then
    mapfile -t programs < <(unzip -p "$apk" assets/programs.txt | grep -vx self_check)
else
    programs=("$@")
fi
policy=$(device "dumpsys window policy") || die "no answer from the device"
has '^ *(mIsShowing|showing)=true' "$policy" && die "unlock the device first"
power=$(device "dumpsys power") || die "no answer from the device"
has 'mWakefulness=Awake' "$power" || die "turn the device's screen on first"
case $(app_status) in
    absent) ;;
    installed) die "$id is on the device already: it is not this script's to replace" ;;
    *) die "the device doesn't say whether it has $id: nothing installed" ;;
esac

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
file=$apk
if [[ ${adb[0]} == *.exe ]]; then
    #  Windows' adb reads a Windows path
    temp=$(cd /mnt/c && /mnt/c/Windows/System32/cmd.exe /c echo %TEMP% 2> /dev/null | tr -d '\r')
    stage=$(wslpath -u "$temp")/adi-check-$$.apk
    cp "$apk" "$stage" || die "cannot copy to $stage"
    file=$(wslpath -w "$stage")
fi
installed=1
timeout 300 "${adb[@]}" install "$file" < /dev/null || die "not installed"
installed=yes

start self_check
if wait_log 'DONE:|unhandled Ada exception' 30; then
    while read -r line; do
        case $line in
            PASS:*) pass "self_check: ${line#PASS: }" ;;
            FAIL:*) fail "self_check: ${line#FAIL: }" ;;
        esac
    done < <(sed -n 's/^.* adi *: //p' <<< "$log")
    has 'DONE:.* 0 failed' "$log" || { fail "self_check"; tail -20 <<< "$log"; }
else
    fail "self_check: no end in 30 s"
    tail -20 <<< "$log"
fi
sleep 2
#  pidof: 0 if there is one, 1 if there is none, 255 if we don't know
device "pidof $id:adi" > /dev/null
case $? in
    1) pass "the process ended with the program" ;;
    0) fail "the process is still there after the program" ;;
    *) die "no answer from the device" ;;
esac

for program in "${programs[@]}"; do
    start "$program"
    wait_log "program $program starts" 15
    sleep "$each"
    picture "$program"
    device "pidof $id:adi" > /dev/null
    running=$?
    log=$(app_log)
    [ $running != 255 ] || die "no answer from the device"
    if has 'unhandled|terminated by' "$log" || [ -n "$(crashes)" ]; then
        fail "$program: exception or crash"
        grep -E 'unhandled|terminated by' <<< "$log"
    elif ! has "program $program starts" "$log"; then
        fail "$program: did not start"
    elif [ $running != 0 ]; then
        fail "$program: ended"
        tail -15 <<< "$log"
    else
        pass "$program"
    fi
done

echo "$passed passed, $failed failed"
[ $failed = 0 ]
