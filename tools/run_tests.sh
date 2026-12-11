#!/usr/bin/env bash
#  Build and run every Ada test, the Python generator tests, and the
#  example widget-tree goldens, and exit nonzero if any of them fail. The
#  Ada test list is parsed from tests/tests.gpr so it cannot drift from
#  the declared Test_Kind set.
#
#  This is the alr test action. It calls gprbuild directly and expects to
#  already be inside the Alire environment, as every other script here
#  does; run it by hand as `alr exec -- tools/run_tests.sh`. Builds are
#  sequential — never run more than one gprbuild at a time in this repo.
#  Headless-safe: SDL's dummy video driver is used unless the caller sets
#  SDL_VIDEODRIVER.
#
#  Each test gets TEST_TIMEOUT seconds and is reported as a failure if it
#  runs past that. Some tests answer a "does this loop for ever" question
#  by finishing at all, so a hang has to end the suite with a verdict
#  rather than wedge it. On a quiet development machine the Ada and
#  Python tests take about two minutes together, one at a time; the
#  slowest, html_view_large_test and document_values_test, some 20 s and
#  17 s, and twice that under load. The default, 120, is six times the
#  slowest's time quiet and three times its time loaded; a machine three
#  times slower and loaded would run past it, so CI sets its own margin.
#  A PASS or FAIL line ends with the seconds the test took.
#
#  Each Ada test, the browser's included, runs under a stack of
#  STACK_KIB KiB (ulimit -s), below the 8 MiB a Linux main thread gets
#  and Windows' 1-2 MiB, so a page-sized copy on the stack fails a test
#  instead of a user's run.
#  html_view_depth_test lays out documents nested
#  Adi.Widget.Html_View.Max_Depth deep in each layout mode within it. On
#  Windows, or where ulimit -s cannot be set, tests run without a limit,
#  with a note.
#
#  tools/stack_usage.py compares the stack frames of the hostile-input
#  units with their baseline, under STACK_USAGE_TIMEOUT: it recompiles
#  those units every time. ADI_SKIP_STACK_USAGE=1 leaves it out. The
#  browser's tests, and its units in stack_usage, are left out with a
#  note where tools/browser_available.sh says it cannot be built.
set -u
cd "$(dirname "$0")/.."

GPRBUILD="${GPRBUILD:-gprbuild}"
PYTHON="${PYTHON:-python3}"
TEST_TIMEOUT="${TEST_TIMEOUT:-120}"
TREE_TIMEOUT="${TREE_TIMEOUT:-900}"
STACK_KIB="${STACK_KIB:-1024}"
STACK_USAGE_TIMEOUT="${STACK_USAGE_TIMEOUT:-900}"
export SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-dummy}"

#  adi.gpr withs config/adi2_config.gpr, which Alire writes on `alr build`
#  but not on `alr exec`, and not at all in a checkout nobody has built.
#  gprbuild is called directly below, so make sure the file is there.
bash "$(dirname "$0")/ensure_build_config.sh" || exit 1

#  Absent an explicit value, adi.gpr takes the profile from that same
#  file, and Alire rewrites it per build: release when something depends
#  on adi2, development when it is the crate being built. No such rewrite
#  happens here, so the file still holds whatever the last alr command
#  left. Name the profile instead of inheriting it, or a preceding
#  dependency build leaves the suite compiling against the MCP stub and
#  mcp_test fails for a reason nothing in this script would explain.
#  external() reads the environment, so this reaches the example and
#  golden builds below as well.
export ADI_BUILD_PROFILE="${ADI_BUILD_PROFILE:-development}"

#  GNU timeout, which Homebrew's coreutils installs as gtimeout
if command -v timeout > /dev/null; then
  TIMEOUT=timeout
elif command -v gtimeout > /dev/null; then
  TIMEOUT=gtimeout
else
  echo "run_tests.sh needs GNU timeout (on macOS: brew install coreutils)" >&2
  exit 1
fi

#  Now, in tenths of a second: from EPOCHREALTIME (bash 5) where there
#  is one, else from SECONDS, in whole seconds.
now_tenths () {
  if [[ -n ${EPOCHREALTIME:-} ]]; then
    local us=${EPOCHREALTIME//[!0-9]/}
    echo $(( 10#$us / 100000 ))
  else
    echo $(( SECONDS * 10 ))
  fi
}

#  Tenths of a second $1 as seconds: "12.3s", or "12s" where only whole
#  seconds are measured.
seconds_image () {
  if [[ -n ${EPOCHREALTIME:-} ]]; then
    echo "$(( $1 / 10 )).$(( $1 % 10 ))s"
  else
    echo "$(( $1 / 10 ))s"
  fi
}

#  Run one command under a time limit and report, with the seconds it
#  took after the label. $1 is the label, $2 the limit in seconds, the
#  rest is the command. Exit 124 is timeout's own "expired"; 137 is the
#  follow-up KILL for a process that ignored the TERM.
run_one () {
  local label="$1" limit="$2"; shift 2
  local out rc start took
  start=$(now_tenths)
  out=$("$TIMEOUT" --kill-after=10 "$limit" "$@" 2>&1)
  rc=$?
  took=$(seconds_image $(( $(now_tenths) - start )))
  if [[ $rc -eq 0 ]]; then
    echo "PASS $label $took"
    return 0
  fi
  if [[ $rc -eq 124 || $rc -eq 137 ]]; then
    echo "TIMEOUT $label: still running after ${limit}s"
  else
    echo "FAIL $label $took"
    #  The failed checks first: a long suite pushes them off the tail.
    echo "$out" | grep -F "[FAIL]"
    echo "$out" | tail -20
  fi
  return 1
}

#  Whether ulimit -s can lower the stack here: not on Windows, nor where
#  even STACK_KIB cannot be set. A hard limit below STACK_KIB is what the
#  tests get.
STACK_LIMITS=1
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    STACK_LIMITS=0
    echo "NOTE: Windows: tests run without a stack limit" ;;
esac
HARD_STACK_KIB=$(ulimit -Hs)
if [[ $STACK_LIMITS -eq 1 ]] && ! (ulimit -s "$STACK_KIB") 2>/dev/null \
   && ! (ulimit -s "$HARD_STACK_KIB") 2>/dev/null; then
  STACK_LIMITS=0
  echo "NOTE: ulimit -s cannot be set here: tests run without a stack limit"
fi
if [[ $STACK_LIMITS -eq 1 && $HARD_STACK_KIB != unlimited \
      && $HARD_STACK_KIB -lt $STACK_KIB ]]; then
  echo "NOTE: the hard stack limit, ${HARD_STACK_KIB} KiB, is below ${STACK_KIB} KiB:" \
       "tests run under ${HARD_STACK_KIB} KiB"
fi

#  Sets WITH_STACK to the words that run a command under a stack of $1
#  KiB, or under the hard limit if that is lower; to none where stacks
#  cannot be limited.
with_stack () {
  local kib="$1"
  WITH_STACK=()
  [[ $STACK_LIMITS -eq 0 ]] && return
  if [[ $HARD_STACK_KIB != unlimited && $HARD_STACK_KIB -lt $kib ]]; then
    kib=$HARD_STACK_KIB
  fi
  WITH_STACK=(bash -c 'ulimit -s "$1" && shift && exec "$@"' _ "$kib")
}

fail=0

#  Whether the browser can be built, and if not why. A pin that cannot
#  be read fails the suite rather than skipping the browser.
BROWSER_WHY=$(tools/browser_available.sh)
case $? in
  0) BROWSER_WHY="" ;;
  1) ;;
  *) echo "FAIL browser: $BROWSER_WHY"; fail=1; BROWSER_WHY="its pin is unreadable" ;;
esac

#  Stylesheets a test compares against its own runtime parse.
tools/generate_test_styles.sh >/dev/null

kinds=$(sed -n '/type Test_Kind is/,/);/p' tests/tests.gpr \
        | grep -oE '"[a-z_0-9]+"' | tr -d '"')

#  -s recompiles what was compiled with other switches.
for t in $kinds; do
  if ! $GPRBUILD -s -j0 -P tests/tests.gpr -XTEST_KIND="$t" >/dev/null 2>&1; then
    echo "BUILD FAIL $t"
    $GPRBUILD -s -j0 -P tests/tests.gpr -XTEST_KIND="$t" 2>&1 | grep -iE "error" | head -10
    fail=1
    continue
  fi
  with_stack "$STACK_KIB"
  run_one "$t" "$TEST_TIMEOUT" ${WITH_STACK[@]+"${WITH_STACK[@]}"} "tests/bin/$t" || fail=1
done

#  The browser's tests, built in its own Alire environment, which
#  supplies AHT.
if [[ -z $BROWSER_WHY ]]; then
  if (cd extras/browser && bash gen.sh >/dev/null \
      && alr exec -- "$GPRBUILD" -s -j0 -P adi_browser.gpr \
           -XADI_BUILD_PROFILE="$ADI_BUILD_PROFILE" browser_tests.adb) >/dev/null 2>&1; then
    with_stack "$STACK_KIB"
    run_one "browser_tests" "$TEST_TIMEOUT" ${WITH_STACK[@]+"${WITH_STACK[@]}"} \
      extras/browser/bin/browser_tests || fail=1
  else
    echo "BUILD FAIL browser_tests"
    fail=1
  fi
else
  echo "NOTE: browser_tests left out: $BROWSER_WHY"
fi

for p in test_css_to_ada test_xml_to_ada test_binary_to_ada test_po_to_ada test_adi_mcp test_tlds_to_ada test_bidi_to_ada; do
  run_one "$p" "$TEST_TIMEOUT" "$PYTHON" "tools/$p.py" || fail=1
done

#  Stack frames of the hostile-input units against their baseline.
if [[ "${ADI_SKIP_STACK_USAGE:-0}" != 1 ]]; then
  [[ -n $BROWSER_WHY ]] && echo "NOTE: stack_usage leaves out the browser's units: $BROWSER_WHY"
  run_one "stack_usage" "$STACK_USAGE_TIMEOUT" "$PYTHON" tools/stack_usage.py || fail=1
fi

#  Every example's widget tree against its golden. This one builds the
#  examples and then runs each of them, so it needs its own budget:
#  around a minute when nothing changed, several when the library did.
#  Set ADI_SKIP_TREE_GOLDENS=1 to leave it out.
if [[ "${ADI_SKIP_TREE_GOLDENS:-0}" != 1 ]]; then
  run_one "widget_trees" "$TREE_TIMEOUT" "$PYTHON" tools/widget_trees.py || fail=1
fi

if [[ $fail -ne 0 ]]; then
  echo "TESTS FAILED"
else
  echo "all tests passed"
fi
exit $fail
