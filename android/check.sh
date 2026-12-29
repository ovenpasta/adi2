#!/usr/bin/env bash
# Builds Adi's headless tests, or the examples, as static executables for one
# ABI and runs them: on this PC, x86_64 or with a RUNNER, or on a device, from
# a directory of its own in /data/local/tmp, which it removes. "make check" and
# "make check-examples" call it.
# Usage: check.sh "GPRBUILD COMMAND" BIN_DIR LIBS ABI [--examples] NAME...
#   --examples: only here. Each runs with an SDL that behaves as Android's
#   (src/tests/android_driver.c), and passes if it still does after
#   SECONDS_EACH, without an error in its output; self_check by its status.
# Environment:
#   RUNNER          a command that runs an executable of the ABI here, e.g.
#                   qemu-aarch64; exceptions raised by a signal fail under it
#   ADB             adb command with options, e.g. "adb -s SERIAL"
#   ANDROID_DRIVER  for the tests: see src/tests/android_driver.c
#   SECONDS_EACH    default 5
# Exit status: 0 if all passed, 1 if any failed, 2 if they were only built.
set -uo pipefail

gpr=$1 bin=$2 libs=$3 abi=$4 examples=
shift 4
suite=tests
[ "$1" != --examples ] || { examples=1 suite=examples; shift; }
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
read -r -a adb <<< "${ADB:-}"
remote=/data/local/tmp/adi2-check
passed=0 failed=0
report() {
    if [ "$2" = 0 ]; then echo "PASS: $1"; passed=$((passed + 1))
    else echo "FAIL: $1 (status $2)"; failed=$((failed + 1)); fi
}

#  Who answers a call: src/tests/no_java.c for those that SDL makes to Java,
#  src/tests/android_driver.c for those that Adi makes to SDL
for symbol in $(sed -nE 's/^__wrap_([A-Za-z_]+) .*/\1/p' "$here/src/tests/no_java.c") \
              $(sed -nE 's/^DEFINE \([^,]*, ([A-Za-z_]+),.*/\1/p' \
                    "$here/src/tests/android_driver.c"); do
    libs="-Wl,--wrap=$symbol $libs"
done

built=()
for test in "$@"; do
    if (cd "$here" && $gpr -P adi_tests.gpr -XADI_SUITE=$suite -XADI_TEST_MAINS="$test" \
            -XADI_TEST_LIBS="$libs") > "$bin.$test.build.log" 2>&1; then
        built+=("$test")
    else
        tail -5 "$bin.$test.build.log"
        report "$test: build" 1
    fi
done

if [ -n "$examples" ]; then
    home=$bin/home
    mkdir -p "$home"
    for test in "${built[@]}"; do
        (cd "$root/examples" && HOME=$home TMPDIR=$home SDL_VIDEODRIVER=dummy \
             ANDROID_DRIVER=phone \
             timeout -k 2 "${SECONDS_EACH:-5}" ${RUNNER:-} "$bin/$test") \
            > "$bin/$test.log" 2>&1 < /dev/null
        status=$?
        #  124 and 137: stopped by timeout, as SDL takes the first signal
        #  for a request to quit, which a program may refuse
        if [ "$test" != self_check ]; then
            case $status in 124 | 137) status=0 ;; 0) status=ended ;; esac
        fi
        errors=$(grep -aE '^raised |\[ERROR\]|^FAIL' "$bin/$test.log" | sort | uniq -c)
        if [ -n "$errors" ]; then
            head -5 <<< "$errors"
            status="$status, errors"
        fi
        report "$test" "$status"
    done
elif [ "$abi" = x86_64 ] || [ -n "${RUNNER:-}" ]; then
    for test in "${built[@]}"; do
        mkdir -p "$root/tests/obj"  # Some write there
        (cd "$root" && SDL_VIDEODRIVER=dummy timeout -k 5 900 ${RUNNER:-} "$bin/$test") \
            > "$bin/$test.log" 2>&1 < /dev/null
        report "$test" $?
    done
elif [ ${#adb[@]} = 0 ]; then
    echo "Built in $bin; set ADB to run them"
    [ $failed = 0 ] && exit 2
else
    #  The status comes with the output: adb.exe loses it
    device() {
        timeout 400 "${adb[@]}" shell "($1) 2>&1; echo \"[exit \$?]\"" \
            < /dev/null 2>&1 | tr -d '\r'
    }
    #  Through files: adb.exe spoils binary input. It cannot read from WSL's
    #  /tmp either, so they go to Windows' temporary directory.
    stage=$bin
    case ${adb[0]} in *.exe)
        stage=$(cd /mnt/c && cmd.exe /c 'echo %TEMP%' 2> /dev/null | tr -d '\r')
        [ -n "$stage" ] && stage=$(wslpath -u "$stage") || exit 1
    esac
    staged=$stage/adi2-check-$$
    push() {
        local name=$staged
        cp "$1" "$staged" || return
        case ${adb[0]} in *.exe) name=$(wslpath -w "$staged") ;; esac
        timeout 400 "${adb[@]}" push "$name" "$2" > /dev/null < /dev/null
        local status=$?
        rm -f "$staged"
        return $status
    }
    trap 'rm -f "$staged"; device "rm -r $remote" > /dev/null' EXIT
    device "mkdir -p $remote/tests/obj" > /dev/null
    (cd "$root" && tar -cf "$bin/data.tar" tests/assets tests/css tests/html \
         tests/goldens/html examples/assets examples/css vendor/open-sans/static) &&
        push "$bin/data.tar" $remote/data.tar &&
        [[ $(device "cd $remote && tar -xf data.tar && rm data.tar") = *"[exit 0]" ]] ||
        { echo "error: cannot copy the test data to the device" >&2; exit 1; }
    for test in "${built[@]}"; do
        "$ANDROID_NDK"/toolchains/llvm/prebuilt/*/bin/llvm-strip \
            -o "$bin/$test.stripped" "$bin/$test"
        push "$bin/$test.stripped" $remote/test || exit 1
        device "cd $remote && chmod 700 test && SDL_VIDEODRIVER=dummy TMPDIR=$remote HOME=$remote ./test" \
            > "$bin/$test.log"
        status=$(sed -n 's/.*\[exit \([0-9]*\)\]$/\1/p' "$bin/$test.log" | tail -1)
        report "$test" "${status:-255}"
    done
fi
echo "$abi: $passed passed, $failed failed (logs in $bin)"
[ $failed = 0 ]
