# Coding Conventions

## Ada Standards
- **Ada 2022** with GNAT extensions (`-gnat2022 -gnatX0`)
- Library uses `-gnatef` for full error paths
- Tests use `-g -gnatwa -gnata` (debug, all warnings, assertions)

## Contracts and Types

State a rule in the type or the contract, not in a comment.

- **Type first.** A parameter type that cannot hold the bad value is
  checked by the compiler in every build: `Text_Input.Code_Point` for a
  password mask, where a `String` could be empty, long or malformed.
- **Range constraints** (`range 0 .. 16#10FFFF#`) raise
  `Constraint_Error` in every profile.
- **Subtype predicates** for rules a range cannot state. GNAT warns on a
  static value that fails a `Static_Predicate`; it does not reject it.
- **`Pre` / `Post`** on public subprograms; an expression function when
  tests or callers need the same condition.
- **`Type_Invariant`** on a private type whose components must agree.

Which build checks what:

| Check | development | validation | release |
|---|---|---|---|
| Wrong type | compile error | compile error | compile error |
| Range constraint | yes | yes | yes |
| `Pre`, `Post`, invariants, `pragma Assert` in the library | yes | yes | no |
| Predicate on a parameter | where the call is compiled with `-gnata` | same | same |

- A check that must hold in release is written as code: test and
  `raise`. A body stays memory-safe when its contract is unchecked.
- Contracts state what callers owe. Input from a page, a file or the
  user is validated and handled, never asserted.
- A function with an `out` or `in out` parameter in a SPARK unit is
  declared `with Side_Effects` and called only as `X := F (…);` on a
  line of its own: test or return `X` afterwards. Where the call sat
  in an `elsif` or after `and then` / `or else`, nest an `if`, so that
  it still runs only when it did before.
- An assertion states what the code guarantees, not what is usual:
  overflow, empty and negative-room cases are legal layouts.
- `SDL_Assert` logs a failed SDL call in development and never raises.
- The standard containers' own assertions are active in development;
  a map read in a hot loop costs more there.

## Naming Patterns
- Types: `Widget`, `Rectangle`, `Color_Value`
- Handle types: `Widget_Handle`, `Label_Handle`, `Image_Handle` — what callers hold
- Access types: `Widget_Access` — internal, private where the design allows
- Constructors: `Create_Handle`, returning the widget's typed handle. No constructor returns an access type; `Adi.Image`'s return an `Image_Owner`
- Functions for queries: `Get_*`, `Is_*`
- Procedures for mutation: `Set_*`, `Add_*`, `Remove_*`

## Package Hierarchy
All packages rooted under `Adi`. Core types in `Adi.Core`, styles in `Adi.CSS_Styles`/`Adi.Widget_Styles`, widgets in `Adi.Widget.*`, SDL bindings in `Adi.SDL.*`.

## Logging
- Use `Adi.Log` for runtime diagnostics (`Debug`, `Info`, `Warning`, `Error`).
- Do not call `Ada.Text_IO.Put_Line` directly from library runtime paths.
- Rationale: `Adi.Log` is a no-op in release/validation builds, and on Windows development builds it redirects to `debug.log` (no console handle available in GUI apps).

## UTF-8
- UTF-8 byte arithmetic lives in the private `Adi.UTF8`; no unit writes its own.

## Limits
- A cap on input or work (a nesting depth, a byte, pixel or entry budget, a cache size) is a named constant in the spec of the package that enforces it, under a `Limits` heading, with a comment saying what it bounds and what happens past it.
- Code refers to the constant, never to a literal.
- Limits stay with their owner: the HTML view's in `Adi.Widget.Html_View`, the browser's in `Browser_Session`; there is no shared catch-all package.
- Each one is listed in `docs/limits.md`.
- A vector or string that holds input up to a limit is an `Adi.Capped` instance taking that limit (the owner's constant, or a parameter carrying one): an append past it is refused whole and returns False.

## Stack
Page-sized or input-sized data never lives on the primary stack, which holds a few megabytes at most (less in a task):
- No `String` constant or variable initialised from page text or a slice of it: rename the slice (`T : String renames S (A .. B)`). One initialised by a function call is fine; it stays on the secondary stack.
- No `&` building page-sized text, as an argument, a return value or an initial value: append to an `Unbounded_String`.
- No local array sized by an input count: use `Adi.Heap_Arrays`.
- No `Ada.Containers.Bounded_*` or `Ada.Strings.Bounded` for input: they hold their capacity inline. A capped one is `Adi.Capped`, on the heap.
- A function may return a page-sized `String` only because GNAT returns it on the secondary stack, which grows on the heap on native targets; not in a subprogram under `Local_Restrictions => (No_Secondary_Stack)`; a unit's header says which of its subprograms carry it. GNAT does not check that aspect against the predefined library, so such a body walks containers by index, not `for ... of`, and calls no library function returning a `String`, an `Unbounded_String` or a container. It counts an overloaded enumeration literal as a call: name one through a constant.
- Recursion over input nesting is capped by a named limit. A level keeps on the heap (or as an `Adi.Resolved_Styles` handle) what it holds across the recursion, and does its other work in `No_Inline` helpers that return before it recurses.
- Instances and access types live at library level, not in a recursive routine or the one enclosing it.

Everything is compiled with `-fstack-check`, so an overflow raises `Storage_Error`, except on macOS (arm64), where it ends the program ([build](build.md#stack-checking)). Unwinding it may leave no room for the finalization of the deepest frames, which then raises `Program_Error` and leaves the containers they referenced busy for good: state an overflow can reach is dropped whole, not reused (`Html_View` keeps a document on the heap and drops it at its failure boundary). `tools/stack_usage.py` checks the hostile-input units for new dynamic and oversized frames ([build](build.md#stack-usage)).

## Widget API Conventions

### Hierarchy calls take handles
`Add_Child`, `Remove_Child`, `Set_Root`, `Add_Overlay`, `Remove_Overlay` and
`Add_Page` take `Widget_Handle`. `"+"` widens a typed handle to it, so no
cast appears at a call site:

```ada
Adi.Widget.Box.Add_Child (Root, +Label1);
```

`Add_Child` and `Remove_Child` also have an `access Widget'Class` overload
for use inside the widget bodies.

### Internal storage conversion
When converting anonymous access params to stored `Widget_Access`, use `C.all'Unchecked_Access` (not `Widget_Access(C)`) to avoid runtime accessibility `PROGRAM_ERROR`.

### Callbacks use named access types
e.g. `Click_Callback`, `Toggle_Callback` — Ada accessibility rules (RM 3.10.2) prevent anonymous access-to-subprogram in record fields. Examples use `'Unrestricted_Access` (GNAT extension) for callbacks declared inside `main`.

## Project Structure

```
src/adi-*.ads/adb         - Library modules (Ada package naming)
src/adi-widget-*.ads/adb  - Widget implementations
src/adi-sdl-*.ads/adb     - SDL3 bindings
src/svg/                  - SVG API and its backend
src/mcp/, src/mcp_stub/   - MCP bridge; the stub replaces it outside development
tests/src/                - Test programs
tests/css/                - CSS a test compares against its own runtime parse
tests/generated/          - Ada generated from tests/css/
examples/                 - Example programs
examples/css/             - CSS source files
examples/xml/             - Declarative UI definitions
examples/generated/       - Ada generated from css/ and xml/
tools/                    - Build/generation scripts
config/                   - Build config (posix/, windows/, darwin/ and build profiles)
```
