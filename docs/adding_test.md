# Adding a New Test

This guide walks through creating and registering a new test program.

## 1. Create the test source file

Create `tests/src/<name>.adb`. The test is a standalone Ada procedure that uses the shared `Test_Support` package (in `tests/src/`) for assertions and reporting. Follow this pattern:

```ada
pragma Ada_2022;

with Test_Support; use Test_Support;

procedure My_Feature_Test is

   procedure Test_Something is
   begin
      Section ("basic arithmetic");
      Assert (1 + 1 = 2, "basic arithmetic works");
   end Test_Something;

begin
   Start_Suite ("My Feature Test");

   Test_Something;

   Finish;
end My_Feature_Test;
```

`Test_Support` provides:

- `Start_Suite (Name)` — prints the suite header, and makes the vendored Open Sans the default font (`ADI_FALLBACK_FONT`, unless it is set) so that text measures the same on every machine. A test naming a generic family (`serif`) still gets the machine's: load a vendored face under that name, as `html_view_golden_test` does
- `Section (Name)` — prints a `-- Name --` marker between test groups
- `Assert (Condition, Message)` — counts the check; failures print `[FAIL] Message`, passes are silent
- `Finish` — prints the pass/fail summary and sets a failing process exit status if any check failed. Call it as the last statement of the main procedure.
- `Failures` — number of failed checks so far, for the rare test that needs to branch on it
- `Hang_Guard` — the wall-clock bound a check keeps when no work count sees what it bounds: it catches a hang or a quadratic walk, not a slowdown

Key conventions:
- The procedure name must match the file name (e.g., `my_feature_test.adb` contains `procedure My_Feature_Test`)
- Group related tests into inner procedures (`Test_*`)
- Use descriptive `Assert` messages — on failure they are the only clue in the output
- For floating-point comparisons, use an epsilon-based local helper that delegates to `Assert`
- Always end with `Finish` — a test that never calls it cannot fail the process
- Bound cost by work counts, not the clock (`Html_View.Statistics`: `Load_Work`, `Layout_Work`; `Html_View.Testing.Load_Units` and `Layout_Units` for each phase's share, which with `Set_Work_Budget` development builds alone count and honour: guard the checks reading them with `Html_View.Testing.Counts_Work`; a package's `Testing` child): a time bound fails on a slow or busy machine without a bug. Where nothing counts the work, `Hang_Guard` is the only time bound
- Keep a test well within `TEST_TIMEOUT` ([build](build.md#running)); `tools/run_tests.sh` reports each test's seconds after its name

## 2. Register in `tests/tests.gpr`

Add the test name to the `Test_Kind` type:

```
type Test_Kind is
  (...,
   "my_feature_test");
```

That is the only registration needed: `tools/configure.sh` and `tools/run_tests.sh` derive their test lists from `tests/tests.gpr` automatically, so they cannot drift from the declared `Test_Kind` set. Optionally add a run line to the test list in `CLAUDE.md`.

## 3. Build and run

```bash
# Build and run every test
alr exec -- tools/run_tests.sh

# Or build and run just this one
alr exec -- gprbuild -j0 -P tests/tests.gpr -XTEST_KIND=my_feature_test
./tests/bin/my_feature_test
```

A test runs under a 1 MiB stack in `tools/run_tests.sh` (`STACK_KIB`; see
[build](build.md#running)). Build page-sized inputs on the heap, with an
`Unbounded_String` or a function returning `String`, not with `&` or a
`String` aggregate, or the test overflows its own stack. Run it the same
way by hand:

```bash
(ulimit -s 1024 && ./tests/bin/my_feature_test)
```

## Tips

- Tests link against the Adi library, so all `Adi.*` packages are available
- No SDL window or renderer is needed for unit tests — most widget APIs work without one
- To test with images, use `Adi.Image.Load_SVG_Path`, which builds an in-memory SVG image from a path string and needs no renderer
- To set widget geometry for `Build_Items` testing, use the public `Set_Geometry` procedure
- Use `Item_Count`, `Get_Item`, and `Get_Preferred_Size` to inspect widget state through public API
- To set CSS styles on a widget part, use `Set_Part_Style` with a `Widget_Style` built via `From(rules).Build`

## Checklist

| Step | File | What to add |
|------|------|-------------|
| Source | `tests/src/<name>.adb` | Test procedure using `Test_Support` |
| GPR | `tests/tests.gpr` | Name in `Test_Kind` |
| Docs (optional) | `CLAUDE.md` | Run line in the test list |

## The example widget-tree goldens

A unit test pins what someone thought to write down. The goldens in
`tests/goldens/trees/` pin everything else: for each of the examples,
the whole widget tree it lays out — every type, position, size, text,
state and parent — as the running application reports it over MCP.

```bash
tools/widget_trees.py                 # check every example
tools/widget_trees.py demo_flex       # just these
tools/widget_trees.py --update        # accept what the apps report now
```

They run under SDL's dummy video driver, so no display is needed; the
dummy and the real driver report the same tree, because geometry comes
from layout and font metrics rather than the windowing backend. The tool
rebuilds the examples first, since an example links `libAdi.a`
statically and a stale binary would report on the library it was built
against rather than the one you changed.

Two knobs are pinned for the run, in `tools/example_app.py`, so a golden
written on one machine holds on another:

| Variable | Value | Why |
|----------|-------|-----|
| `ADI_DISPLAY_SCALE_OVERRIDE` | `2` | Runs every tree through the DIP-scaled path, where a hardcoded pixel shows up. |
| `ADI_FALLBACK_FONT` | `vendor/open-sans/static/OpenSans-Regular.ttf` | The platform fallback differs per OS, and the metrics of the face chosen set the size of every text-bearing widget. |

`ADI_FALLBACK_FONT` is read by `Adi.Font` in any application, once, at
the point the fallback is first needed. It stands in for the per-platform
search, so `Adi.Font.Set_Default_Font` and a widget carrying its own
`font-family` both still win over it.

A diff names the widget and the field:

```
DIFF  button_example
  w            1.1.1  102.0 -> 96.0
  text         1.1.2  Delete -> Remove
  gone         1.1.3  adi.widget.button.button_widget
```

Read every line before running `--update`. A golden is a record of what
the library does, so a change to one is a claim that the new geometry is
the correct geometry — and the diff is the only place that claim gets
examined. Changes to layout, styling or an example's own XML or CSS will
legitimately move these numbers; anything else moving is the finding.

## The html view goldens

`html_view_golden_test` lays out every `tests/html/layout/*.html` at
widths 640 and 320, and at width 1280 with content scale 2, under
`tests/html/layout/default.css` and the vendored Open Sans faces, and
compares each item, the document size and every link with
`tests/goldens/html/<name>.txt`. The scale-2 section comes out at about
twice the width-640 one; a length that does not is missing the scale or
taking it twice.

```bash
./tests/bin/html_view_golden_test            # check
./tests/bin/html_view_golden_test --update   # accept what layout does now
```

A new case is a new `.html` file there, recorded with `--update`. An
`img src="cat.svg"` resolves to `tests/assets/cat.svg`; any other source
is missing. As with the widget trees, read every changed line before
accepting it.

The case `example` is the html_view example's own document,
`examples/assets/html_view_example.html`, under its `html/default.css`,
with `app://` images and stylesheets read from `examples/assets` and
`monospace` pinned to the vendored Open Sans Condensed. It lays out in
the same three passes, in a fixed view 800 high, and is recorded from the
whole document layout rather than the viewport. A feature the example
shows is pinned there.
