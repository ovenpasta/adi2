#!/usr/bin/env python3
#  Copyright (C) 2026 Aldo Nicolas Bruno
#  SPDX-License-Identifier: Apache-2.0
"""Stack frames of the units that read hostile input, against a baseline.

Compiles those units with -fstack-usage into obj/stack_usage/ (the normal
object directories are left alone), reads the .su files, and compares
them with tools/stack_usage_baseline.txt. Fails when:

  - a wanted unit yields no frames of its own (its source's and its
    separate subunits');
  - an own frame is of dynamic, unbounded size and was not in the
    baseline;
  - an own frame not in the baseline is past NEW_FRAME_BYTES;
  - an own frame's recorded size (the static part, for a dynamic one)
    grew past the baseline's by more than GROWTH_FRACTION or GROWTH_BYTES,
    whichever is larger (see "Keys" for frames that share a name);
  - generic-instance or compiler-made frames of one name have more of
    dynamic, unbounded size than the baseline;
  - any frame is larger than MAX_FRAME bytes, but for those in
    LARGE_FRAMES up to the size given there.

  tools/stack_usage.py            check
  tools/stack_usage.py --report   also list the largest frames
  tools/stack_usage.py --update   rewrite the baseline from this build,
                                  printing what changed

--update refuses when the unit or size checks fail, or with --no-build,
unless --force is given; it lists new frames past NEW_FRAME_BYTES apart.
--self-test tests the comparison on made-up frames, as every run does
first.

Run inside the Alire environment (alr exec --), as tools/run_tests.sh is.
The browser's units are compiled in extras/browser's environment, which
supplies AHT; they are left out, with a note, where
tools/browser_available.sh says the browser cannot be built, or with
--no-browser.
"""

import argparse
import collections
import os
import pathlib
import re
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
BASELINE = ROOT / "tools" / "stack_usage_baseline.txt"
BUILD_TREE = ROOT / "obj" / "stack_usage"

#  A frame past this many bytes fails, baseline or not.
MAX_FRAME = 16 * 1024

#  Frames known to be past it, each at most this large.
LARGE_FRAMES = {}

#  A frame not in the baseline past this many bytes fails.
NEW_FRAME_BYTES = 4 * 1024

#  How far a frame of the unit's own may grow past the baseline: by this
#  fraction of its baseline size or by this many bytes, whichever is more.
GROWTH_FRACTION = 0.25
GROWTH_BYTES = 1024

LIBRARY_UNITS = [
    "adi-widget-html_view.adb",
    "adi-widget-html_view-bidi_levels.adb",
    "adi-widget-html_view-bidi_prep.adb",
    "adi-widget-html_view-cascade.adb",
    "adi-widget-html_view-customs.adb",
    "adi-widget-html_view-documents.adb",
    "adi-widget-html_view-hints.adb",
    "adi-widget-html_view-images.adb",
    "adi-widget-html_view-layout_blocks.adb",
    "adi-widget-html_view-layout_boxes.adb",
    "adi-widget-html_view-layout_flex.adb",
    "adi-widget-html_view-layout_grid.adb",
    "adi-widget-html_view-layout_items.adb",
    "adi-widget-html_view-layout_positioned.adb",
    "adi-widget-html_view-layout_table.adb",
    "adi-widget-html_view-layout_types.adb",
    "adi-widget-html_view-lines.adb",
    "adi-widget-html_view-markup.adb",
    "adi-widget-html_view-metrics.adb",
    "adi-widget-html_view-parser.adb",
    "adi-widget-html_view-replaced.adb",
    "adi-widget-html_view-sheets.adb",
    "adi-widget-html_view-svg.adb",
    "adi-html_floats.adb",
    "adi-html_refresh.adb",
    "adi-html_selectors.adb",
    "adi-css_parser.adb",
    "adi-css_styles.adb",
    "adi-css_styles-rule_pools.adb",
    "adi-css_media.adb",
    "adi-css_imports.adb",
    "adi-css_calc.adb",
    "adi-css_color.adb",
    "adi-line_breaks.adb",
    "adi-layout_util.adb",
    "adi-grid_placement.adb",
    "adi-grid_lines.adb",
    "adi-grid_areas.adb",
    "adi-bidi-algorithm.adb",
]

BROWSER_DIR = ROOT / "extras" / "browser"
BROWSER_UNITS = sorted(p.name for p in (BROWSER_DIR / "src").glob("*.adb"))

#  Development is the profile the suite builds; frame sizes depend on it.
PROFILE = "development"


def stem(unit):
    return pathlib.Path(unit).stem


def browser_unavailable():
    """Why the browser cannot be built here, None if it can, False if its
    AHT pin is unreadable."""
    run = subprocess.run(["bash", str(ROOT / "tools" / "browser_available.sh")],
                         capture_output=True, text=True)
    if run.returncode == 2:
        return False
    return None if run.returncode == 0 else run.stdout.strip()


def compile_units(project, units, tree, prefix=()):
    gprbuild = os.environ.get("GPRBUILD", "gprbuild")
    cmd = [*prefix, gprbuild, "-q", "-c", "-u", "-j0",
           "-P", str(project), f"-XADI_BUILD_PROFILE={PROFILE}",
           f"--relocate-build-tree={tree}", f"--root-dir={ROOT}", *units,
           "-cargs", "-fstack-usage"]
    run = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if run.returncode != 0:
        sys.stderr.write(run.stdout + run.stderr)
        sys.exit(f"stack_usage: compiling {project.name} failed")


def build(with_browser):
    subprocess.run(["bash", str(ROOT / "tools" / "ensure_build_config.sh")],
                   check=True)
    if BUILD_TREE.exists():
        shutil.rmtree(BUILD_TREE)
    compile_units(ROOT / "adi.gpr", LIBRARY_UNITS, BUILD_TREE / "adi")
    if with_browser:
        subprocess.run(["bash", "gen.sh"], cwd=BROWSER_DIR, check=True,
                       capture_output=True)
        compile_units(BROWSER_DIR / "adi_browser.gpr", BROWSER_UNITS,
                      BUILD_TREE / "browser",
                      prefix=("alr", "-C", str(BROWSER_DIR), "exec", "--"))


#  Keys. A .su line is "file:line:column:name<TAB>bytes<TAB>qualifier",
#  where name is the simple name: GNAT does not qualify a nested
#  subprogram by the one enclosing it. A frame is keyed
#  "unit:file:name", file being the source's base name.
#
#  - Own frames, those of the unit's source and of its separate subunit
#    bodies, carry "#k" where several in a file share a name: k is the
#    frame's ordinal among them in line order. Such a group is compared
#    frame by frame while it has as many frames as the baseline's. When
#    the count changes, a frame added before others shifts their
#    ordinals, so the group is compared as a whole instead: no more
#    frames of dynamic, unbounded size, none more past NEW_FRAME_BYTES,
#    and its largest no larger than the tolerance allows. --update
#    reports it as renumbered.
#  - Frames of generic instances (the generic's file, such as a-convec.adb)
#    and compiler-made ones (file "<built-in>", their names' digits
#    replaced by "#", since the compiler numbers them per build) are
#    compared as a group per key: only how many are of dynamic, unbounded
#    size.
#
#  The baseline holds every own frame and the others of dynamic,
#  unbounded size, one per line: key, bytes, qualifier, "own" or "other".

Frame = collections.namedtuple("Frame", "key size qualifier own")

_subunits = {}


def is_subunit(path):
    """Whether the source at path is a separate body (cached)."""
    if path not in _subunits:
        try:
            text = re.sub(r"--[^\n]*", "", pathlib.Path(path).read_text(errors="replace"))
            _subunits[path] = re.search(r"(?i)\bseparate\s*\(", text) is not None
        except OSError:
            _subunits[path] = False
    return _subunits[path]


def is_own(unit, path):
    file = pathlib.Path(path).name
    return (file.startswith(unit + ".")
            or (file.startswith(unit + "-") and is_subunit(path)))


def read_frames(units):
    """Frames of each unit's .su, by unit stem; [] for a unit without."""
    found = {stem(u): [] for u in units}
    for su in sorted(BUILD_TREE.rglob("*.su")):
        if su.stem not in found:
            continue
        rows = []
        for line in su.read_text().splitlines():
            where, size, qualifier = line.rsplit("\t", 2)
            parts = where.split(":", 3)
            if len(parts) == 4:
                rows.append((pathlib.Path(parts[0]).name, int(parts[1]), parts[3],
                             int(size), qualifier, is_own(su.stem, parts[0])))
            else:
                rows.append(("<built-in>", 0, re.sub(r"\d+", "#", parts[-1]),
                             int(size), qualifier, False))
        found[su.stem] = number(su.stem, rows)
    return found


def number(unit, rows):
    """Frames of rows (file, line, name, size, qualifier, own), own
    same-named ones numbered in line order."""
    same = collections.Counter((r[0], r[2]) for r in rows if r[5])
    ordinal = collections.Counter()
    frames = []
    for file, _, name, size, qualifier, own in sorted(rows, key=lambda r: (r[0], r[1])):
        key = f"{unit}:{file}:{name}"
        if own and same[(file, name)] > 1:
            ordinal[(file, name)] += 1
            key += f"#{ordinal[(file, name)]}"
        frames.append(Frame(key, size, qualifier, own))
    return frames


def unbounded(qualifier):
    return qualifier == "dynamic"


def base_name(key):
    return re.sub(r"#\d+$", "", key)


def ordinal_of(key):
    m = re.search(r"#(\d+)$", key)
    return int(m.group(1)) if m else 0


def baseline_lines(frames):
    """Own frames all; the others only where of dynamic, unbounded size."""
    return sorted(f"{f.key}\t{f.size}\t{f.qualifier}\t{'own' if f.own else 'other'}"
                  for f in frames if f.own or unbounded(f.qualifier))


def read_baseline():
    frames = []
    if BASELINE.exists():
        for line in BASELINE.read_text().splitlines():
            if line and not line.startswith("#"):
                key, size, qualifier, kind = line.split("\t")
                frames.append(Frame(key, int(size), qualifier, kind == "own"))
    return frames


def allowed_growth(size):
    return max(int(size * GROWTH_FRACTION), GROWTH_BYTES)


def own_groups(frames):
    groups = collections.defaultdict(list)
    for f in frames:
        if f.own:
            groups[base_name(f.key)].append(f)
    for g in groups.values():
        g.sort(key=lambda f: ordinal_of(f.key))
    return groups


def compare(frames, baseline):
    """Compares frames with the baseline frames of the same units.
    Returns the failures of dynamic frames, the size failures, the groups
    renumbered (name, baseline count, count) and the frames past
    NEW_FRAME_BYTES the baseline does not have, which fail too."""
    frame_failures, size_failures, renumbered, new_large = [], [], [], []

    def large(f):
        return not unbounded(f.qualifier) and f.size > NEW_FRAME_BYTES

    def past_growth(f, before):
        if f.size > before + allowed_growth(before):
            size_failures.append(f"{f.key}: {f.size} bytes, baseline {before}")

    then_groups = own_groups(baseline)
    for name, now in sorted(own_groups(frames).items()):
        then = then_groups.get(name)
        if then is None:
            for f in now:
                if unbounded(f.qualifier):
                    frame_failures.append(f"{f.key}: dynamic, unbounded, not in the baseline")
                elif large(f):
                    new_large.append(f)
        elif len(then) == len(now):
            for f, b in zip(now, then):
                if unbounded(f.qualifier) and not unbounded(b.qualifier):
                    frame_failures.append(f"{f.key}: dynamic, unbounded, not in the baseline")
                if large(f) and not (large(b) or unbounded(b.qualifier)):
                    new_large.append(f)
                past_growth(f, b.size)
        else:
            renumbered.append((name, len(then), len(now)))
            count = lambda fs, p: sum(1 for f in fs if p(f))
            if count(now, lambda f: unbounded(f.qualifier)) > count(then, lambda f: unbounded(f.qualifier)):
                frame_failures.append(f"{name}: more frames of dynamic, unbounded size than the baseline")
            if count(now, large) > count(then, large):
                new_large.append(max((f for f in now if large(f)), key=lambda f: f.size))
            past_growth(max(now, key=lambda f: f.size), max(b.size for b in then))

    now = collections.Counter(f.key for f in frames if not f.own and unbounded(f.qualifier))
    then = collections.Counter(b.key for b in baseline if not b.own and unbounded(b.qualifier))
    for key, n in sorted(now.items()):
        if n > then[key]:
            frame_failures.append(f"{key}: {n} of dynamic, unbounded size, baseline {then[key]}")
    return frame_failures, size_failures, renumbered, new_large


def check(frames_by_unit, baseline):
    """Failures of the unit, size and dynamic-frame checks, the groups
    renumbered and the new large frames."""
    unit_failures, size_failures = [], []
    for unit, frames in sorted(frames_by_unit.items()):
        if not any(f.own for f in frames):
            unit_failures.append(f"{unit}: no frames of its own")
    frames = [f for fs in frames_by_unit.values() for f in fs]
    for f in sorted(frames, key=lambda f: -f.size):
        allowed = LARGE_FRAMES.get(f.key, MAX_FRAME)
        if f.size > allowed:
            size_failures.append(f"{f.key}: {f.size} bytes, past {allowed}")
    units = set(frames_by_unit)
    base = [b for b in baseline if b.key.split(":", 1)[0] in units]
    frame_failures, sizes, renumbered, new_large = compare(frames, base)
    return unit_failures, size_failures + sizes, frame_failures, renumbered, new_large


def print_list(title, items):
    print(f"stack_usage: {len(items)} {title}")
    for item in items[:20]:
        print(f"  {item}")
    if len(items) > 20:
        print(f"  ... {len(items) - 20} more")


def update(frames_by_unit, baseline, renumbered, new_large):
    """Rewrites the baseline, keeping the rows of units not built, and
    prints what changed."""
    built = set(frames_by_unit)
    frames = [f for fs in frames_by_unit.values() for f in fs]
    kept = [f"{b.key}\t{b.size}\t{b.qualifier}\t{'own' if b.own else 'other'}"
            for b in baseline if b.key.split(":", 1)[0] not in built]
    lines = sorted(kept + baseline_lines(frames))
    shown = lambda fs: collections.Counter(base_name(f.key) for f in fs
                                           if f.own or unbounded(f.qualifier))
    old = shown(b for b in baseline if b.key.split(":", 1)[0] in built)
    new = shown(frames)
    then_groups, now_groups = own_groups(baseline), own_groups(frames)
    grown = sorted(f"{f.key}: {b.size} -> {f.size}"
                   for name, now in now_groups.items()
                   if len(now) == len(then_groups.get(name, []))
                   for f, b in zip(now, then_groups[name]) if f.size > b.size)
    print_list("added", sorted(set(new) - set(old)))
    print_list("removed", sorted(set(old) - set(new)))
    print_list("grown", grown)
    for name, before, after in renumbered:
        print(f"stack_usage: ordinals of {name} renumbered ({before} -> {after})")
    print_list(f"new frames past {NEW_FRAME_BYTES} bytes",
               [f"{f.key}: {f.size}" for f in new_large])
    BASELINE.write_text(
        "# tools/stack_usage.py --update: unit:file:frame, bytes, qualifier, own or other\n"
        + "\n".join(lines) + "\n")
    print(f"stack_usage: wrote {BASELINE.relative_to(ROOT)}")


def self_test():
    """The group comparison on frames made up here; raises AssertionError."""
    def frames(*rows):
        return number("u", [("u.adb", line, name, size, q, True)
                            for line, name, size, q in rows])
    base = frames((10, "Visit", 2000, "static"), (20, "Visit", 100, "static"))
    #  A same-named frame inserted before the others shifts their
    #  ordinals: compared one by one, Visit#2 would have grown to 2000.
    fail_d, fail_s, renumbered, _ = compare(
        frames((5, "Visit", 50, "static"), (10, "Visit", 2000, "static"),
               (20, "Visit", 100, "static")), base)
    assert not fail_d and not fail_s, (fail_d, fail_s)
    assert renumbered == [("u:u.adb:Visit", 2, 3)], renumbered
    #  ... but a dynamic one inserted so fails,
    fail_d, _, _, _ = compare(
        frames((5, "Visit", 50, "dynamic"), (10, "Visit", 2000, "static"),
               (20, "Visit", 100, "static")), base)
    assert fail_d, "an inserted dynamic frame fails"
    #  as does one past NEW_FRAME_BYTES, or the largest grown too far.
    _, _, _, new_large = compare(
        frames((5, "Visit", NEW_FRAME_BYTES + 1, "static"), (10, "Visit", 2000, "static"),
               (20, "Visit", 100, "static")), base)
    assert new_large, "an inserted large frame fails"
    _, fail_s, _, _ = compare(frames((10, "Visit", 4000, "static")), base)
    assert fail_s, "the group's largest grown past the tolerance fails"
    #  With the count kept, frames compare one by one.
    _, fail_s, _, _ = compare(
        frames((10, "Visit", 2000, "static"), (20, "Visit", 100 + GROWTH_BYTES + 1, "static")), base)
    assert fail_s, "a frame grown past the tolerance fails"
    _, _, _, new_large = compare(frames((1, "Other", NEW_FRAME_BYTES + 1, "static")), base)
    assert new_large, "a new frame past NEW_FRAME_BYTES fails"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--update", action="store_true",
                        help="rewrite the baseline from this build")
    parser.add_argument("--force", action="store_true",
                        help="update despite failed checks or --no-build")
    parser.add_argument("--report", action="store_true",
                        help="list the largest frames")
    parser.add_argument("--no-build", action="store_true",
                        help="read the .su files of the last build")
    parser.add_argument("--no-browser", action="store_true",
                        help="leave out the browser's units")
    parser.add_argument("--self-test", action="store_true",
                        help="only test the comparison, on made-up frames")
    args = parser.parse_args()

    #  The comparison is tested on every run; it takes no time.
    self_test()
    if args.self_test:
        print("stack_usage: self-test passed")
        return 0

    if args.update and args.no_build and not args.force:
        sys.exit("stack_usage: --update reads a fresh build; "
                 "--no-build needs --force")

    why = "--no-browser" if args.no_browser else browser_unavailable()
    if why is False:
        sys.exit("stack_usage: extras/browser/alire.toml: no AHT pin is readable")
    if why:
        print(f"stack_usage: NOTE: browser units left out: {why}")
    units = LIBRARY_UNITS + ([] if why else BROWSER_UNITS)

    if not args.no_build:
        build(with_browser=not why)
    frames_by_unit = read_frames(units)
    frames = [f for fs in frames_by_unit.values() for f in fs]

    dynamic = [f for f in frames if unbounded(f.qualifier)]
    print(f"stack_usage: {len(frames)} frames, {len(dynamic)} dynamic and "
          f"unbounded, "
          f"{sum(1 for f in frames if f.qualifier == 'dynamic,bounded')} "
          f"dynamic and bounded")
    if args.report:
        print("largest dynamic and unbounded (static part):")
        for f in sorted(dynamic, key=lambda f: -f.size)[:15]:
            print(f"  {f.size:8d}  {f.key}")
        print("largest:")
        for f in sorted(frames, key=lambda f: -f.size)[:15]:
            print(f"  {f.size:8d}  {f.qualifier:16s} {f.key}")

    baseline = read_baseline()
    unit_failures, size_failures, frame_failures, renumbered, new_large = \
        check(frames_by_unit, baseline)

    if args.update:
        for message in unit_failures + size_failures:
            print(f"FAIL {message}")
        if (unit_failures or size_failures) and not args.force:
            sys.exit("stack_usage: not updating: the checks above fail "
                     "(--force to update anyway)")
        update(frames_by_unit, baseline, renumbered, new_large)
        return 0

    failures = (unit_failures + size_failures + frame_failures
                + [f"{f.key}: {f.size} bytes, new and past {NEW_FRAME_BYTES}"
                   for f in new_large])
    for message in failures:
        print(f"FAIL {message}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
