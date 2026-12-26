# Adi MCP Runtime Introspection

How to inspect and drive a running Adi application over MCP: screenshots, widget introspection, search, interaction and CSS inspection.

## Overview

Adi exposes a development-only MCP bridge:

- Ada side: `Adi.MCP` (`src/mcp/`) polls command files and writes JSON responses.
- Python side: `tools/adi_mcp_server.py` exposes MCP tools and handles file IPC.
- IPC directory: `adi_mcp-<uid>/<PID>/` inside the system temp
  directory — `TMPDIR`, else `TEMP`, else `TMP`, else `/tmp`. Both sides
  resolve it the same way, so neither normally needs telling where it
  is. `adi_mcp-<uid>/` is the user's alone: an application makes it at
  mode 0700, and uses an existing one only when it is a directory, not a
  symbolic link, of the user's own, closing it to 0700 when it is open
  wider. `<PID>/` inside it is made, or reused when it is a directory of
  the user's. MCP logs and stays off when a check fails. The server
  looks in its own user's directory, so it finds that user's
  applications. Windows has no uid: the directory is `adi_mcp/` in the
  user's own temp directory (`C:\Windows\Temp` when none is set),
  without modes.

Release and validation builds use `src/mcp_stub/` (no-op implementation).

## Prerequisites

- Build profile must be `development`.
- The target app must call `Adi.MCP.Initialize`.
- MCP server config must point at `tools/adi_mcp_server.py`.

## App Integration

In the app:

```ada
with Adi.MCP;
...
Adi.MCP.Initialize (W);
```

Optional explicit base directory:

```ada
Adi.MCP.Initialize (W, Base_Dir => "/run/user/1000/my_app_mcp");
```

Recommended on shutdown:

```ada
Adi.MCP.Finalize;
```

## MCP Server Configuration

The repository ships no MCP client configuration; wiring the server into a client is a per-developer choice. A client that wants it should run:

```bash
uv run ./tools/adi_mcp_server.py
```

Optional:

- `--pid <pid>` to target a specific running app.
- `--dir <path>` if you intentionally override the IPC base directory.

`tools/als_mcp_server.py` serves the Ada Language Server the same way, taking the project root from `ALS_PROJECT_ROOT` or the repository the script sits in.

Both scripts declare `mcp>=1.0,<2`: `mcp.server.fastmcp` exists only on the 1.x line.

## Command Line

`--cli` runs one tool and prints its result instead of serving MCP over stdio. Every tool below is available as a subcommand of the same name:

```bash
python3 tools/adi_mcp_server.py --cli perf_stats
python3 tools/adi_mcp_server.py --cli screenshot
python3 tools/adi_mcp_server.py --cli find_by_text "Save" --exact
python3 tools/adi_mcp_server.py --cli send_keys "{Tab}{Return}"
```

`--cli --help` lists the tools; `--cli <tool> --help` documents one. Arguments follow each tool's signature: required parameters are positional, optional ones are flags.

`--pid` and `--dir` work here too, and both belong before the tool name — everything after it is the tool's own line. `--pid` is required whenever more than one app is running: auto-discovery refuses to guess and lists the candidates. The exit status is non-zero when a query fails, and the error goes to stderr.

Only serving MCP needs the `mcp` package; `--cli` reaches the application through the same file IPC and runs without it.

## Available MCP Tools

### Inspection

| Tool | Description |
|------|-------------|
| `screenshot()` | Capture PNG screenshot, returns file path |
| `widget_tree()` | Full widget hierarchy as JSON: `tree` and `overlays`, each node carrying `type`, `id`, `path`, `text` (the widget's own text, only when it has some), `label` (the `Set_Label` overlay, only when set), `x`/`y`/`w`/`h`, `states`, `visible`/`clickable`/`focusable`, `child_count`, `items_count` and `children` |
| `widget_info(id, path)` | Detailed info for one widget (by ID or path), `text` and `label` included |
| `perf_stats()` | Frame timing and FPS, and the per-frame counters: `style_hits`, `style_memo_hits` and `style_computes` partition `style_resolves` between the per-widget cache, the global memo and the cascade; `layout_calls`, `layout_skips`, `pref_calls`, `pref_hits`; `tick_visits`, the widgets the animation tick reached; `selector_memo_hits`/`selector_memo_misses` for the memo over the styles a (tag, classes, id) triple folds to in `Adi.CSS_Source`. A frame's counters run from the end of the frame before it: the events dispatched between the two draws, the animation tick, and this frame's own update, layout and drawing. A `texture_cache` object carries budget, total/idle/peak bytes, and per-producer (`shadow`, `raster`, `svg`, `view`) active/idle/retired residency, hits, misses, stores, `pressure_evictions`, `headroom_evictions`, `crowded_evictions` (borrowed entries past the count that bounds them), `released` (dropped with their group) and `build_us`. The budget bounds idle residency, so read `idle_bytes` against it |
| `perf_stats()` — `style_stores` | The same response carries a `style_stores` object: `rule_sets`, `styles`, `resolved`, `resolved_documents` (what the HTML views' documents' resolved styles hold, all documents together: each document's go with it, outside `resolved`'s count and cap), `text`, `gradients`, `paints`, `dash_arrays`, `calc` (the `calc()` expression table's nodes), `widget_properties` and `fonts`, each with a `count` and a `bytes`, plus `resolved_cap`, `resolved_generation`, `font_idle_bytes`, `font_budget` and `font_evictions`. Its `values` object holds the per-type value stores (`Adi.CSS_Styles.Store_Statistics`) by type — `color`, `length`, `size`, …, `grid_track`, `grid_line`, `grid_line_set` — each with a `count`, a `bytes` and a `held_bytes`. What `bytes` counts differs by store: the entries alone for `rule_sets`, `styles`, the `values` stores and `paints`, whose `held_bytes` is the whole of their containers (value vector capacity, digest index, entries among them); the blocks behind the entries for `resolved`, kept across a clear, and for `resolved_documents`, freed with each document; each string twice (text and index key) plus a span and an id for `text`; values, vector capacity and digest index for `gradients` and `dash_arrays`; node vector capacity and the expression index with its keys for `calc`; the fixed registry and set store for `widget_properties`; the open faces for `fonts`. Allocator headers are in no figure. Two stores evict. Read the resolved store's `count` against `resolved_cap` and watch `resolved_generation` for a clear; read `font_idle_bytes` against `font_budget`, and `font_evictions` rising across a steady scene says the budget sits below the working set — an open face holds an operating-system handle as well as its bytes. Every other store holds what it has for the life of the process, `resolved_documents` aside, which falls as documents go, so a `count` that keeps climbing across a steady scene names the store something is feeding: a selector built per list row, a `background-image` URL or a selector name synthesised per row, a style interned from content rather than from a sheet. `widget_properties` is the exception: its bytes are a fixed registry, and only its count moves |
| `perf_stats()` — `style_chains` | The composer's fixed pool of chain buffers (`docs/css_styling.md`, Composing a Style in Ada): `open` now against `capacity`, `slot_capacity` for the properties one chain holds, and two life-of-process counters. `reclaimed` rises when a chain opening on a full pool had to take back the buffer held longest, which says a chain somewhere ended in neither `.Build` nor `.Discard` — an exception between `Style_Of` and `.Build` does it. `dropped_slots` rises when a chain named more than `slot_capacity` properties, and those properties are not in the style it built. Both stay at zero for a program whose chains finish, so either climbing is the finding |
| `set_texture_budget(bytes)` | Set the window's idle texture budget and return the new value. The budget bounds what the cache retains for reuse, not what the scene is drawing, so applying it after startup does not disturb an active working set. Check that `idle_bytes` is zero before relying on a measurement taken across a change of budget |

### Search

| Tool | Description |
|------|-------------|
| `find_by_text(query, exact)` | Find widgets whose text or label matches (case-insensitive substring or exact match). Each match carries `id`, `path`, `type`, `text`, `label`, and `matched`: `"text"` or `"label"`, text winning when both match |
| `find_by_type(type_name)` | Find widgets by type name (case-insensitive substring match); `matched` is `"type"` |

### Interaction

| Tool | Description |
|------|-------------|
| `click_widget(id, path)` | Simulate mouse click at widget center |
| `scroll(dy, dx, id, path, x, y)` | Simulate mouse wheel notches. Positive `dy` scrolls up, negative down; positive `dx` scrolls right, negative left |
| `tap(id, path, x, y)` | Finger down and up at one point |
| `swipe(dy, dx, id, path, x, y, duration_ms, steps)` | Drag a finger by `dx`, `dy` pixels over `duration_ms`, then lift |
| `long_press(id, path, x, y, duration_ms)` | Hold a finger still, then lift it |
| `resize_window(width, height)` | Resize the window; returns the size it got |
| `quit_app()` | Ask the app to exit through its ordinary quit path; a close handler may refuse |
| `send_keys(keys)` | Send keystrokes to focused widget. Regular chars as text, special keys via `{Name}` syntax |
| `set_text(id, text)` | Set widget text directly (model mutation, not input simulation) |
| `set_html(id, html, file)` | Set an HTML view's document, from `html` or a local `file` the CLI reads; its stylesheets and images load through the view's callbacks |
| `html_stats(id)` | What an HTML view's document and last layout cost: `nodes` (html, head and body among them), `sheet_rules`, `dropped_rules` (left out past `Adi.CSS_Parser.Max_Document_Rules`), `parse_ms`, `style_ms`, `layout_ms` and its `cascade_ms`, `emit_ms`, and in the last layout `cascades`, `trials` (measurements it made, not those kept from before), `text_measures` and `text_ms` (the texts the font measured and what it took; a text whose size the document kept from before counts in neither), `load_work` and `layout_work` (the work of the last pass reading a document and of the last laying one out, one that ran out included: the parse's, the cascades', layout's and the float queries', each weighed by what it costs) and `work_budget` (what each pass over the document shown may do before it fails with `Work_Exhausted`, `Document_Work_Factor`; after a failure the work is the failed pass's and the budget the failure document's); `value_bytes` and `values_refused` (what the document's own style values are charged, its resolved styles among them, and the refusals past `Adi.Value_Arenas.Max_Arena_Bytes`, each dropping a declaration or drawing an element in the default style; a value asked for again counts again); `resolved_entries` and `resolved_bytes` (the document's resolved styles, and the blocks they sit in); `layouts` in all |
| `get_focus()` | Get currently focused widget info |
| `set_focus(id)` | Set keyboard focus to a widget. An error, with focus unchanged, when the widget cannot take focus (not focusable, hidden or disabled) or is not in the window |

### CSS Inspection

| Tool | Description |
|------|-------------|
| `css_values(id, path, part)` | Get resolved CSS property values for a widget part |

## Widget Identification

All tools that target a widget accept both `id` (integer) and `path` (string):

- **ID**: Unique integer assigned at widget creation. Stable across frames. Takes precedence if non-zero.
- **Path**: Dot-separated 1-based child indices (e.g. `"1.2.3"`). Discoverable from `widget_tree`.
- **Overlay path**: `"overlayN:subpath"` syntax targets overlay widgets (e.g. `"overlay1:1.2"`). Plain paths also fall back to overlays if not found in root.

Lookup scans the root widget tree and all overlays. `click_widget` requires an explicit `id` or `path` — omitting both returns an error rather than clicking root.

`scroll` is aimed rather than targeted: a wheel event goes to whichever scrollable widget sits under the pointer — on each axis the nearest that can still move that way, what it cannot take passing to the one around it — so it takes a widget (`id`/`path`), an explicit point (`x`/`y`), or neither, in which case it uses the middle of the window. It requires a non-zero `dx` or `dy`. Use it to reach parts of a window that are out of view. `send_keys` scrolls too, with the keys the focused widget does not take, from the focused widget or from the last click.

`tap`, `swipe` and `long_press` are aimed the same way and go through the window's touch handling (see `docs/architecture.md`, Touch): a swipe scrolls what it starts on by its travel less the first 8 dp (which tell a drag from a tap; a travel within them is a tap), and one faster than 100 dp/s leaves it moving. `tap` and `swipe` complete within one frame, with the times their moves would have had; `long_press` holds the finger for real, so it takes `duration_ms`. `resize_window` is subject to the window minimum, as a drag of the window edge is; it replies with the size the window got in window coordinates, as requested, and in pixels.

## send_keys Syntax

Regular characters are sent as text input. Special keys use `{Name}` notation:

| Token | Key |
|-------|-----|
| `{Return}` / `{Enter}` | Enter |
| `{Escape}` / `{Esc}` | Escape |
| `{Backspace}` | Backspace |
| `{Tab}` | Tab |
| `{Space}` | Space |
| `{Delete}` / `{Del}` | Delete |
| `{Home}` | Home |
| `{End}` | End |
| `{PageUp}` | Page Up |
| `{PageDown}` | Page Down |
| `{Right}`, `{Left}`, `{Down}`, `{Up}` | Arrow keys |
| `{F1}` … `{F12}` | Function keys |

Tokens are case-insensitive.

Example: `"Hello{Return}"` types "Hello" then presses Enter.
Example: `"{F1}"` triggers the app's F1 handler (e.g. a help dialog).

## CSS Parts

The `css_values` tool accepts a `part` parameter:

| Part | Description |
|------|-------------|
| `main` | Primary widget area (default) |
| `label` | Label/text display region |
| `icon` | Icon/image area |
| `text` | Text content in editable inputs |
| `cursor` | Text cursor |
| `selected` | Selected item highlight |
| `indicator` | Checkbox/radio/toggle indicator |
| `scroll` | Scrollbar track |
| `knob` | Scrollbar thumb |
| `scroll-x` | Horizontal scrollbar track |
| `knob-x` | Horizontal scrollbar thumb |
| `items` | Container for list/menu items |

## Architecture

### Ada Side

- `Adi.Widget.Introspection` (`src/adi-widget-introspection.ads/adb`): Reusable introspection package providing `Get_Info`, `Get_Text`, `Find_By_Id`, `Find_By_Path`, `Find_Path`, `Find_By_Text`, `Find_By_Type`.
- `Adi.MCP` (`src/mcp/adi-mcp.adb`): Thin JSON/IPC layer that delegates to Introspection for data extraction, handles command routing, and manages CSS value serialization.
- Each widget has a unique `Widget_Id` (monotonically increasing, assigned at creation via `Allocate_Widget_Id`).

### Overlay Support

Tree walks and search operations cover overlays automatically. The MCP layer calls introspection functions once for the root tree, then once per overlay, merging results. `widget_tree` includes an `"overlays"` array alongside `"tree"`.

## IPC Protocol

Per-process session directory:

```text
$TMPDIR/adi_mcp-<uid>/<PID>/
```

Files:

- command: `cmd_<req_id>.json`
- response: `resp_<req_id>.json`
- screenshot: `screenshot_<req_id>.png`
- readiness sentinel: `ready`

Flow:

1. Python writes `cmd_<req_id>.json.tmp`, renames to `cmd_<req_id>.json`.
2. Ada consumes one command, executes it, writes `resp_<req_id>.json`.
3. Python polls for that exact response file and returns parsed data.

The Python client enforces single-flight per PID (one in-flight command per app).

The same protocol from a shell, without the Python bridge. The app's own
PID names its directory, so this touches no session but the one it
starts:

```bash
./examples/bin/html_view_example >/tmp/app.log 2>&1 &
APP=$!
trap 'kill "$APP" 2>/dev/null' EXIT     # the app goes, however this ends
D=${TMPDIR:-/tmp}/adi_mcp-$(id -u)/$APP

# Wait for either the sentinel or the app's death, not for the sentinel
# alone: an app that fails to start never writes one.
await() {
  for _ in $(seq 40); do
    [ -f "$1" ] && return 0
    kill -0 "$APP" 2>/dev/null || { echo "app exited, see /tmp/app.log" >&2; return 1; }
    sleep 0.5
  done
  echo "timed out waiting for $1" >&2
  return 1
}

await "$D/ready" || exit 1

REQ="shell_$$"
printf '{"command":"screenshot"}' > "$D/cmd_$REQ.json.tmp"
mv "$D/cmd_$REQ.json.tmp" "$D/cmd_$REQ.json"
await "$D/resp_$REQ.json" || exit 1
cat "$D/resp_$REQ.json"
```

`req_id` is any string unique within the app. Other commands take their
arguments as further fields of the same object.

## Troubleshooting

- `No running Adi application found`:
  Confirm the app called `Adi.MCP.Initialize` and is running in development profile.
- `Multiple running Adi applications found (PIDs: ...)`:
  Auto-discovery does not guess between live applications, because the
  most recently active one is not necessarily the one you mean. Re-run
  targeting a specific process with `--pid <PID>`, or leave one running:
  `pgrep -af examples/bin/` lists them. Discovery removes the session
  directory of an application that has stopped rewriting its `ready`
  file, and on POSIX also one whose PID the OS reports as gone, so a
  killed app stops counting on its own. Clearing one by hand means
  `rm -rf ${TMPDIR:-/tmp}/adi_mcp-$(id -u)/<PID>` for that PID — never
  the parent, which every application of the user shares.
- Timeouts:
  Check that the app is still alive and rendering frames.
- Mismatched directories:
  Ensure Ada `Base_Dir` and Python `--dir` match exactly.
