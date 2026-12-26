# Internal Style Storage Optimization

## Scope

How the library stores styles, resolves them and bounds what it keeps.
The stores live in `Adi.CSS_Styles` (rule sets), `Adi.Widget_Styles`
(styles) and `Adi.Resolved_Styles` (resolved values); `Adi.Widget` holds
handles into them.

These spellings are what an application writes, and each carries a
handle or an array of them:
- `Part_Style`, `Part_Style_Array`
- `Set_Part_Style`, `Set_Part_Styles`
- `Style_Of . … .On (…) . … .Build`, which answers a `Widget_Style`
- the CSS parser and source interfaces, and generated CSS Ada

`Widget_Style` is private, so a caller that reads a style's own rules
goes through `Adi.Widget_Styles.Definition`.

## Design Summary

Five layers:

1. Handle-based per-widget style storage
2. Prepared rule-order evaluation
3. Global resolved-style memo cache
4. A store of distinct resolved styles, which the memo and every widget
   name by handle
5. Selector lookup by name, and a memo over the styles a widget's
   selectors fold to

### 1) Handle-Based Storage

`Adi.Widget_Styles.Widget_Style` is a private four-byte handle into a
store the same package keeps. `Style_Definition` is the record an author
fills in — a base rule set and sixteen state-rule slots — and the two
convert through `Intern` and `Definition`. `Empty_Widget_Style` is
handle zero.

A widget holds `Part_Styles : Part_Style_Array`, fourteen slots of a
handle and an enabled flag, 112 bytes in all.

Interning is canonical, so equal definitions share one entry and
comparing two handles compares two styles. The store holds an entry for
the life of the process.

### 1a) A rule set is its slots

`Adi.CSS_Styles.Rules_Handle` is a private four-byte handle into a store
of rule sets. What the store holds is a `Rule_Slots` value: the
properties the rule set names and nothing else, one eight-byte slot each,
in property order. A rule naming three properties is 24 bytes where the
`Style_Rules` record is 1,352.

A slot is a `CSS_Property`, the part of it the slot carries, whether the
slot sets or clears, and a `Value_Ref`. A property whose values cascade
one at a time carries a slot per value: the four edges of `border-width`,
`border-color`, `border-style`, `padding` and `margin`, the four corners
of `border-radius`, the two axes of `gap`, the track list travelling
with `grid-template-columns` as the second part of `Prop_Grid_Columns`,
the row line names as the second part of `Prop_Grid_Rows`, the four
placement lines as the parts of `Prop_Grid_Area`, and
`background-position`, `-size` and `-repeat` as the parts after the
first of `Prop_Background_Image`, lists in the background-layer store.
`overflow` carries none — a rule set holds it as its two axes. `Max_Rule_Slots` is the
sum, 119, so a rule set naming the whole
vocabulary fills the list exactly and no merge or inheritance pass
composes past it. The sum does not fold at compile time, so
`tests/src/style_property_table_test.adb` measures it through `Slots_Of`
on a rule set naming every property.

Three operations walk the list rather than the record, at the three
properties a rule carries rather than eighty-nine fields:

| | |
|---|---|
| `Merge` | two ordered lists, override winning every key it names |
| `Set_Properties` | the properties the slots name |
| `Inherit_From` | each key the parent names that the child does not, where `Inheritable_Properties` says the property inherits |

`Merge_Into` and `Inherit_Into` take the same two steps in place: the
union's size first, then both lists walked from their last slot, so a
cascade folding rule after rule holds one list rather than a list per
step. The widget cascade (`Compute_Rules_Prepared`, the part inheriting
from `Main_Part`) and the document cascade (`Adi.Widget.Html_View`'s
`Merge_Matched` and `Merge_Settled`) fold this way.

None of them names a property, so the per-property statements are
`Slots_Of` and `Rules_Of`, which convert, and `Resolve`. `Resolve` reads
the slots into the fields they name, starting from what a rule set
naming nothing resolves to; the fields one property reaches through
another's (an edge's width under its style, outline-width under
outline-style, gap's two axes, the placement lines, the overflow pair)
are settled after the walk. `Resolve (Style_Rules)` stays for the
authoring record, and `tests/src/parser_slots_test.adb` holds the two
equal on every list the parser builds.

`Style_Rules` stays as the aggregate an author writes; `Slots_Of` and
`Rules_Of` are what carry it in and out of the store. `Adi.CSS_Parser`
and the composer fill slots directly: `Apply_Property` and
`Clear_Property` on a `Rule_Slots` put the slots `Slots_Of` would answer
for a rule set naming that property alone, without building the record.

### 1b) A document's rule sets

`Adi.Widget.Html_View` cascades a document per element and never interns
what it gets. Each element's rule set goes into one
`Adi.CSS_Styles.Rule_Pools.Rule_Pool`, the slots laid end to end, and the
element keeps a `Rule_Span`, where it starts and how many slots it holds.
An element naming eight properties takes 64 bytes of slots where a
`Style_Rules` is 1,352. Dropping the cascades (a new document or sheet,
a hover the sheet selects on) empties the pool and keeps its block.

The rules the view cascades from are held the same way: each sheet
rule's slots are a span of the view's `Sheet_Slots`, each cached style
attribute's two of `Inline_Slots`, and each cached `var()` declaration's
one of `Declaration_Slots`, each pool emptied with what it serves.
`Adi.CSS_Parser` parses into a pool too: a parsed rule holds a span, a
`Rule_Sheet` keeps the parse's pool as its own, with its written rules'
spans, and folds each selector's rules once into a span of it. A rule
costs the slots it names rather than a 924-byte `Rule_Slots`, and a
document's sheet keeps `Adi.CSS_Parser.Max_Document_Rules` rules
([limits](limits.md)).

The pool answers in place what a reader asks of a span: `State_Of` and
`Value_Of` under one key, `Set_Properties`, `Resolve`, and `Merge_Into`
for a caller folding a span into a list. `Resolve_Element_Style` resolves
the span and takes from the parent what
`Adi.CSS_Styles.Document_Inherited_Properties` names where the span names
nothing, with color, the three keyword `inherit`s and opacity stated
beside it. The placement lines a cascade names are interned when the
cascade is computed (`Intern_Lines`), so a set's place in the line store
does not depend on when an element is first read.

### 2) Prepared Rule Order

Interned style entries carry precomputed metadata:
- stable pre-sorted rule order
- effective priority = explicit `Priority` or selector `Specificity`
- source-order tie behavior preserved

Runtime style computation goes through
`Adi.Widget_Styles.Compute_Style_Prepared`, which takes a handle and
folds the rules in the prepared order rather than sorting per call.
`Uses_Widget_State`, `Uses_Part_State` and `Uses_Properties` answer from
the same entry, so `Adi.Widget` reads the masks without holding the
record.

### 3) Global Resolved-Style Memo

A global cache sits behind the per-widget resolved-style cache as a second memoization layer.

Global cache key includes:
- part style handle
- effective main-part handle
- packed widget states
- packed part states
- packed main-part states

The element is a `Resolved_Handle` into the resolved-style store, so an
entry costs its key and eight bytes.

Policy:
- bounded capacity (`32_768` entries)
- on overflow: clear cache
- cleared as well when the store's generation moves, since the handles
  it holds name entries the store has let go

### 5) Selector Lookup and the Combined-Style Memo

Above the other layers sit the two lookups that reach them from a name.

`Adi.CSS_Parser` keeps `Selector_Index`, one hashed map per
`Selector_Kind` from a lowered and trimmed selector name to its position
in `Selectors`. `Ensure_Selector` fills it as it appends, and
`Build_Styles` moves it aside with the selectors so a failed build
restores both. `Adi.CSS_Source` keeps `Static_Index` in the same shape,
holding the registered entries already folded per selector, which is
what `Static_Mode` answers a lookup from.

`Combined_Styles` folds tag, class list and id into one
`Part_Style_Array`, and `Combined_Memo` holds that answer per source,
keyed on the three normalized names and on which of them the caller gave
at all. Widgets sharing a triple share the fold. At 112 bytes an entry
the memo is kilobytes for a whole application; past
`Max_Combined_Memo_Entries` (4,096) it is dropped whole and fills again,
as the resolved-style memo is at its own cap.

Everything the fold reads is the mode, the registered entries and the
loaded sheet, so the memo is dropped in `Set_Mode`, `Set_Static_Entries`,
`Add_Static_Entry`, `Clear_Static_Entries`, `Clear_Dynamic_Entries`, and
in `Install_Entries` around every parse — which is the path
`Set_Dynamic_Sources`, `Add_Dynamic_File`, `Add_Dynamic_String`,
`Reload_Dynamic` and `Tick` reach a reload through. The `:root` block and
the stylesheet metadata are folded in by `Root_Merged_Styles` outside the
memo, so `Set_Static_Metadata` and `Bind_Root_Metadata` leave it alone.

`Adi.Widget.Get_Perf_Selector_Memo_Hits` and
`Get_Perf_Selector_Memo_Misses` count it, beside the resolved-style
counters and under the same per-frame reset. They reach
`Adi.Window.Frame_Stats`, the debug overlay as `SM:hits/misses`, and MCP
`perf_stats` as `selector_memo_hits` and `selector_memo_misses`.

`tests/src/selector_lookup_test.adb` holds both lookups to the scans they
replaced, over every sheet in `examples/css/` and `tests/css/`, and holds
a memo hit to a fresh fold.

### Reading what the stores hold

Each store answers a count and a byte figure:

| store | count | bytes |
|---|---|---|
| rule sets | `Adi.CSS_Styles.Interned_Rule_Sets` | `Interned_Rule_Bytes` |
| styles | `Adi.Widget_Styles.Interned_Styles` | `Interned_Style_Bytes` |
| resolved styles | `Adi.Resolved_Styles.Entry_Count` | `Entry_Bytes` |
| documents' resolved styles | `Html_Statistics.Resolved_Entries`, each view's | `Resolved_Bytes` |
| text | `Adi.CSS_Styles.Interned_Texts` | `Interned_Text_Bytes` |
| gradients | `Adi.CSS_Styles.Interned_Gradients` | `Interned_Gradient_Bytes` |
| paints | `Adi.CSS_Styles.Interned_Paints` | `Interned_Paint_Bytes` |
| dash arrays | `Adi.CSS_Styles.Interned_Dash_Arrays` | `Interned_Dash_Array_Bytes` |
| each value store | `Adi.CSS_Styles.Store_Statistics.Entries (Store)` | `Entry_Bytes (Store)`, `Held_Bytes (Store)` |
| `calc()` expressions | `Adi.CSS_Calc.Node_Count` | `Node_Bytes` |
| widget properties | `Adi.Widget_Properties.Set_Count` | `Store_Bytes` + `Name_Bytes` |

MCP `perf_stats` answers all of them under `style_stores`, the value
stores under `values`, the documents' resolved styles together under
`resolved_documents`, beside `resolved_cap` and `resolved_generation`.
`Store_Statistics` follows the store layout and changes with it;
`Held_Bytes` counts a store's containers, which `Entry_Bytes` leaves
out. Only the resolved store evicts,
so its count is read against the cap; every other count rises and never
falls, and one that keeps climbing across a steady scene names the store
something is feeding. They count the global stores: an HTML document's
values are its arena's (`Html_Statistics.Value_Bytes`), so loading and
dropping pages moves none of them. The gradient, paint and dash-array stores stop at
`Max_Gradients`, `Max_Paints` and `Max_Dash_Arrays`, past which a new
value reads as none; the grid-line stores at `Max_Grid_Line_Sets` and
`Max_Grid_Line_Values`, and the `calc()` table at
`Adi.CSS_Calc.Max_Nodes`.

### Value arenas

The value stores, text, gradients, paints, dash arrays, grid lines and
track lists, and the `calc()` table form one set. The global set is
what every writer fills unless told otherwise, and holds a value for
the life of the process. An arena is a further set, freed whole:
`Adi.Value_Arenas`, a private package, numbers the arenas, holds the
write scope and each arena's budget, and tells `Adi.CSS_Styles`,
`Adi.CSS_Calc` and `Adi.Resolved_Styles` (the arena's region) to free
their part on `Release`; each makes its part the first time something is
interned there. `Adi.Widget.Html_View` gives a
document with content one (`Document_State.Values`, opened by
`Document_Values` and released by `Documents.Release` as the document
goes: on `Set_HTML`, `Clear`, a failure and the view's end). Every value
of a document goes to it: each value store's, text, gradients, paints,
dash arrays, grid lines and their sets, `calc()` expressions; its
resolved styles go to the arena's region, so a page leaves nothing in a
global style store. The global stores hold the application's values:
its widgets' styles, generated sheets, what its callbacks make, and what
is global by design below. What a page still reaches process-wide is
outside the style stores, each bounded: fonts (the families its names
load, their sized faces under the font budget, and the names a search
missed, copied, `Adi.Font.Max_Missed_Families`), textures of its images
(`Adi.Texture_Cache`, under the window's budget), the tags' default
slots (made once for every document; two stored values), the number of
the parser's feature-query arena (one for the process), and the view's
own styles in the resolved store. Nothing of this is visible to an
application.

A value in an arena is named by a local id, so readers keep their
signatures and are told nothing:

| | bits |
|---|---|
| stored `Value_Ref` | 31 stored, 30 local, 29..20 arena number, 19..0 index |
| `CSS_Text_Id`, `Paint_Id`, `Dash_Array_Id`, `Grid_Lines_Id`, `Grid_Tracks_Id` | 30 local, 29..20 arena number, 19..0 index |
| `calc()` length | `Amount` the negative `Float` whose bits are those of -1.0 plus bits 29..0 of the id; the index is the expression's number in the arena's table |

An immediate `Value_Ref` (bit 31 clear) is never local, so the
immediates that use bit 30 (an order or z-index past 2³⁰, a spanning
inline grid line) are untouched. A global index stays below 2³⁰. A
`calc()` amount does not hold 30 bits as a number, so a local one is
read by its bits; the length digest takes the id, not `Num`.

A reader tests the local bit and picks the arena's set from a fixed
array of sets by number, or the global set; one read of the store
serves both. A number not open, or one released, reads as the type's
none. Numbers go round: a released number is taken again once every
other free number has been handed out since (after about a thousand
navigations with a few views open, at once with all but one taken),
and a reference kept from before then reads the new arena's value at
its index, within that arena's store, or none past what it holds. This
holds for every plain id an application copies out of a document's
style, a text id as a gradient: kept past its document it reads empty,
and after about 1,023 navigations it may read another document's text
at that index, of any kind (a url, a marker, generated content). A
`Gradient_Id` is laid out as a text id is.

A writer interns where the write scope says (`Adi.Value_Arenas.Target`,
set by `Enter` and `Leave`, or held by a `Write_Scope` object for its
life): under an arena's scope every kind goes to the arena, outside any
every kind goes to the global stores. The view holds one on the
document's arena in `Parse_HTML`, `Sheets.Load_Sheets`,
`Layout_Document` and `Follow_Media` (its media queries answered again
when a build meets a viewport they were not answered for, their
`calc()` expressions found where the first answer interned them), which
every reading, styling, layout and query of a document passes through; what runs outside them (hit testing, hover,
`Follow_Pointer`, emission, drawing, `Statistics`, MCP) reads and
interns nothing. One on `Global_Values` (`Outside`) is held around what
is global by design: a tag's default slots, made the first time any
document asks and kept for all; the widget's own part styles read
during the work (`Media_Viewport`, the text part `Layout_Document`
reads); the application's asset and resource callbacks, which run
outside any document's scope. What a document inherits from the
widget's own style names global values, which a document's styles may
hold; the reverse never happens.
The view's failure boundary closes a scope an overflow left open.
`Adi.Value_Arenas.Writers` holds writers taking an `Into` for a single
call. A `Rule_Pool` is bound by its first set to the scope's arena; its
spans resolve into that arena. A value naming an arena's value (a text, a gradient,
a `calc()` length) goes to that arena whatever the scope, so the global
set never holds one; `Apply_Property` on a slot list interns the parts
of an arena's reference in that arena, so it keeps the reference;
`Intern_Rules`, and a pool bound to another arena or the global stores,
refuse a list naming one in a development build.

An arena takes `Max_Arena_Values` of a type and `Max_Arena_Bytes` of
heap in all, each entry charged its value and `Entry_Overhead`, the heap
an entry takes besides (150 bytes, measured), a text twice its length
and `Entry_Overhead`; past either a new value is refused, counted
([limits](limits.md)). A document's declaration naming a refused value,
in a sheet, a style attribute or an SVG presentation attribute, is
dropped as an invalid one is, whatever the kind; a value made at layout
(a gradient taking `currentcolor`) that is refused reads as its type's
none. The real pages measured charge 0.3 to 0.7 MiB, their resolved
styles included. The global caps then bound the application's values,
and a document's only when every arena number is taken: its values then
go to the global stores, as before arenas. A feature query
(`@supports`, `Adi.CSS_Parser.Accepts`) reads its declaration into a
scratch arena emptied after each, so its answer depends on no
document's budget; that arena holds one number for the process.

A document's resolved styles go to its arena's region
([resolved styles](#regions)), charged to the same budget. At the cap a
document has made the process hold about 64 MiB for its arena, at most
the values' own bytes again in the value vectors' spare capacity
(measured: 0.84 to 1.0 times the charge, the spare capacity included,
for colours, texts, resolved styles and `calc()` expressions each
filling an arena alone); releasing it gives the allocator back all of
it. The byte budget is reached long before `Max_Arena_Values`: every
entry an arena's index counts is charged `Entry_Overhead` at least, so
2²⁰ of them would take 150 MiB. An arena's `calc()` table names its
expressions by number, as the other stores name their entries, each
charged its nodes, its key and `Entry_Overhead`; its nodes, each charged
its size at least (24 bytes on x86-64), fit a table sized from the
budget. `Adi.Value_Arenas` holds the index bound as one compile-time
check covering every store, the `calc()` table's and the region's.
`tests/src/value_arena_test.adb`, through `Adi.CSS_Styles.Testing`,
holds the layout, every reader's local branch (each text reader's too)
before and after a release, the immediates, the routing and the
refusals, and the global counts unchanged;
`tests/src/document_values_test.adb` holds a view's documents to it:
every global store as it was after the test pages, documents of every
kind (media and feature queries' `calc()` among them) and 500
navigations; ids kept from a document gone; budgets filled by text
alone, by colours alone and by media queries alone. Each `Outside`, and
`Follow_Media`'s scope, is caught: the resource and asset callbacks'
and `Follow_Media`'s by tests in any build; the tags' defaults by a test
and the pool's development check; `Media_Viewport`'s and
`Layout_Document`'s text part by the memo's development check alone
(document_values_test reaches the latter through a callback restyling
the view mid-layout).

## What the layers hold to

- The `Any_Part` fallback: a part with no style of its own resolves
  through `Any_Part` when that carries one.
- A part's `Enabled` flag rides beside its handle, so a part that carries
  a style and is switched off stays distinct from a part with none.
- A sub-part inherits the typography of `Main_Part`.
- Two assumptions the stores rest on: style mutation is single-threaded,
  and an interned entry is immutable once stored.

`tests/src/style_storage_equivalence_test.adb` holds the first three,
plus rule priority, equal-priority tie order, and dynamic style churn
through repeated selector rebinding.

## Sizes

`'Object_Size`/8 on x86-64 Linux, which `tests/src/style_flat_values_test.adb`
reports and `tests/src/style_handle_test.adb` pins:

| | bytes |
|---|---|
| `Style_Rules`, the aggregate | 1,352 |
| a stored rule set, at the 3.15 properties a rule names | 25 |
| `State_Rule` | 16 |
| `Widget_Style` | 4 |
| `Style_Definition` | 268 |
| `Part_Style` | 8 |
| `Part_Style_Array` | 112 |
| `Stylesheet_Metadata` | 128 |
| `Resolved_Style` | 864 |

A widget's fourteen part slots are 112 bytes, and every layer that stores or
passes a style — a registered selector, a parsed selector, a stylesheet's
`:root` block, a merge result, a builder step — carries that width or
less.

---

## Registered and parsed selectors

`Adi.CSS_Source.Static_Style_Entry` and `Adi.CSS_Parser.Selector_Style`
each hold a `Part_Style_Array` directly, and so does
`Adi.CSS_Parser.Stylesheet_Metadata` through `Root_Styles`. At 112 bytes
that is a selector's whole styling; a source's `Applied_Statics` holds a
second copy per selector and costs the same again.

`Style_Source_Impl` keeps a `Root_Fingerprint` rather than a second
`Stylesheet_Metadata`, so `Same_As_Applied` compares handles.

Rules for one selector arrive scattered through a file and are merged as
they come, so `Build_Styles` accumulates into a working vector of
`Part_Style_Array` and publishes it to `Impl.Selectors` once the whole
build has succeeded. A failed build leaves the selectors the sheet
started with.

### Interning is hashed

Interning runs at registration and at every `Set_Part_Styles`, so the
store groups handles by hash and probes a bucket rather than scanning.
Both stores are keyed by hash rather than by value, so neither holds a
second copy of what it stores.

`Adi.Widget_Styles.Hash` reads a `Style_Definition`: the store index of
its base rule set, the index of each live rule's rule set, the selectors
and the counts. A rule-set handle stands for its value, interning being
canonical, so the digest reaches the values without reading them.

`Adi.CSS_Styles.Hash` reads a `Rule_Slots`: the property each slot names,
whether it sets or clears, and the value reference under it. A reference
is canonical per value, so equal rule sets hash equal without the digest
reaching a value type at all.

Two rule sets can still share a digest — the part a slot names stays out
of it, so a single zero `padding-top` and a single zero `padding-left`
digest alike. A group carries four values at most, so that costs a bucket
probe, never a wrong answer, because equality settles it.
`tests/src/style_handle_test.adb` drives that pair.

### Composite values are canonical

`Background_Image` holds a gradient by `Gradient_Id`, and the handle is
what equality on the enclosing style compares. `Linear_Gradient`
therefore returns a shared handle: it looks the value up in a store of
gradients and adds only one it has not seen, so a style carrying a
gradient equals its own copy and `Same_As_Applied` sees a source handed
its own configuration again as unchanged.

The store is grouped by a digest of the angle and the live stops, like
the value stores. The angle and stop positions are floats, where equal
values need not share their bits, so the digest reads them through
`Value_Hash.Num`, which takes equal floats to one key, and equality
settles a bucket. The digest of a `Background_Image_Value` reads the
handle. Past `Max_Gradients` a new gradient reads as `none`.
`Gradient_Of` reads a handle as a reference to the stored value, each
allocated apart so the store's growth does not move it; nothing writes
through it.

Text a style value names — the `background-image` and
`list-style-image` paths, the `list-style-type` marker and the
`font-family` list — reaches the same shape through
`Adi.CSS_Styles.Intern_Text`, which answers one `CSS_Text_Id` per
distinct string from a store the body holds. A style value therefore
carries a 4-byte id rather than a string, which keeps it flat, and
equal text compares equal for the same reason a shared gradient
pointer does. The selector names a binding is held under go through the
same store (below), so `Intern_Text` runs once per selector name a bind
carries — three of them for a `Bind_Selector_Set`. The store keeps a
hashed index from the text to its span, so the lookup that answers an id
for text already held is a hash rather than a walk over every string
ever interned.

### Bindings a source holds

`Style_Source_Impl.Effective` and `Stylesheet_Impl.Effective` are hashed
maps from `Widget_Handle` to the binding in force for that widget. One
structure answers everything asked of a binding — record it, find what a
widget is bound under, drop it when the widget is destroyed, replay it
on a reload — so each of those costs a hash however many are held.

Order across targets carries nothing: `Reapply_Bindings` styles each
widget from its own binding, and whether it is the root is answered by
`Root_Merged_Styles` per widget, so hash order serves as well as
insertion order.

`Bound_Target` holds the selector names as `CSS_Text_Id` and measures 28
bytes with no controlled component; `Adi.CSS_Parser.Binding` is the same
shape at 16. Widgets bound under one name share one interned string.

A name is deduplicated across every binding that uses it and retained
for the process: the text store never releases, so it grows with the
distinct names an application binds under rather than with the number
of bindings, and a name synthesised per row costs an entry per row that
outlives the row.

Holding the name as an id puts `Max_CSS_Text_Length` on it, which
holding it as a string did not. A name past the limit gets no id at all,
and a binding under it would read back as the empty selector on every
replay — styling the widget once and unstyling it at the next reload.
`Bind`, `Bind_Class` and `Bind_Selector_Set` therefore refuse such a name
outright and report through `Adi.Log`, on both `Adi.CSS_Source` and
`Adi.CSS_Parser`. A selector set is one styling decision, so one name
over the limit refuses the whole bind rather than styling the widget from
the rest of it. Applying is unaffected: `Apply`, `Apply_Class` and
`Apply_Selector_Set` take the name itself and remember nothing, so a
sheet may name a selector no widget can be bound under.

`Reapply_Bindings` walks a copy of the map rather than a cursor into it,
on both sides. Applying a binding reaches `Set_Part_Styles`, and a walk
that is one call away from anything reaching `Prune_Widget` must not hold
a cursor into the structure that call would `Exclude` from.

`tests/src/css_binding_growth_test.adb` holds the cost of finding the
binding held for one widget flat against the number bound, with two
instruments. `Adi.CSS_Source.Testing.Probe_Count` and
`Adi.CSS_Parser.Testing.Probe_Count` count the stored keys the map
compares against: re-binding a widget the map already holds must compare
at least the key it finds, and no more than a bucket's worth however
many are held. Both bounds matter — a scan written outside the map
compares nothing through `Equivalent_Keys` and reads as zero, which the
lower bound catches. The upper bound catches a hash gone degenerate. The
test also binds the same batch to two sources held at sizes an order of
magnitude apart and compares the elapsed time, alternating which side
goes first and taking minimums: everything the batch touches is the same
either side, and a scan puts the ratio at the ratio of the sizes where a
hash leaves it near one. It holds a reload to visiting what is still
bound and nothing else.

### Comparing definitions

`Style_Definition.Rules` is a fixed `State_Rule_Array (1 .. 16)` of which
`Rule_Count` slots are live. Predefined equality compares all sixteen, so
most of the work of a comparison is on unused slots. Nothing writes a
slot past `Rule_Count` — `Add_Rule` increments and then writes the slot
it claimed, and nothing decrements — so
`Adi.Widget_Styles.Same_Style` compares the live prefix and answers as
predefined equality does. Interning uses it for both the empty-style test
and the bucket probe.

### Elaboration

`tools/css_to_ada.py` emits its `Widget_Style` and `Part_Style_Array`
constants at library level, so a generated sheet interns as it
elaborates. The spec carries `pragma Elaborate_All (Adi.Widget_Styles)`,
which puts that store and the rule-set store behind it in place first.

### Known gaps

Neither store evicts, and `Class_Entry` interns when it is called rather
than when a widget is styled. A caller that bakes per-instance content
into a registered selector — a distinct value per row of a list —
therefore retains a style per row for the life of the process. The store
is reached the same way through `Set_Part_Styles`.

`Adi.CSS_Parser.Build_Styles` and `Adi.Style_Merge.Merge` fold a rule set
and intern the result, so a selector named by several rule blocks leaves
the intermediate folds in the rule-set store as well as the final one.
`Merge` answers with a contributor's own handle where only one of them
carries the part, which is the common case.

### Tests

`tests/src/style_handle_test.adb` covers the widths each type carries,
that equal definitions share a handle and different ones do not, a
deliberate digest collision, the `Intern`/`Definition` round trip, the
merge path re-interning and passing a single contributor through, and a
generated sheet answering a live handle from constants that interned as
it elaborated.

`tests/src/style_interning_test.adb` covers the entry size, the same
table registered from many sources, equal styles carrying a string
(which is what catches a byte-wise digest), and that equal gradients
built separately make equal styles. On the parser side it covers the size
of a parsed selector, the same CSS parsed into many sheets, that rules
scattered through a sheet still merge onto one entry, and that
`Same_Style` agrees with predefined equality.
`Adi.Widget.Testing.Interned_Styles` reports the store size, and
`Adi.CSS_Parser.Testing.Selector_Entry_Bytes` the entry size.

---

## Resolved Styles

A `Resolved_Style` is 864 bytes of concrete values. `Adi.Resolved_Styles`
holds each distinct value once and answers with a `Resolved_Handle`;
interning is canonical, so equal handles carry equal values and a handle
comparison is a value comparison. A widget names its styles by handle:
fourteen in `Cached_Resolved`, fourteen in `Last_Target`, and a start/target
pair per part across `Transitions`; each `Item` names two more.

| | bytes |
|---|---|
| `Resolved_Style` | 864 |
| `Resolved_Handle` | 8 |
| `Cached_Resolved`, fourteen parts | 112 |
| `Last_Target`, fourteen parts | 112 |
| `Transitions`, fourteen parts | 560 |
| `Item` | 208 |
| `Widget` | 1,392 |

`tests/src/resolved_store_test.adb` reports the chain.

`Get_Resolved_Part_Handle` answers a part's style as a handle, for a
caller that stores or compares the answer, and `Adi.Resolved_Styles.Ref`
gives the value in place for a reader. A widget's style is the store's:
its address stays good for the life of the process. A document's style,
an HTML view item's `Style_Override`, is its region's: address and value
stand until the document is dropped, which a `Collect` never does
([regions](#regions)). A stored value does not stand
across a call that may reach `Collect`, which a dispatching call is taken
to, so a reader whose work spans one takes what it needs of the style
before the call, or reads it again after it through
`Adi.Widget.Part_Style_Again`, which is not counted as a lookup.
`Get_Resolved_Part_Style` returns a copy; the library keeps one, in
`Adi.Widget.Text_Editor`'s `Build_Items`, whose scroll update reaches the
`Scroll_Changed` observers.

### Values held by handle

The grid-template-columns track list (200 bytes) is held as a
`Grid_Tracks_Id`, a handle into the store `Intern (Grid_Track_List)`
fills for rule slots, on the terms of `Grid_Lines_Id`: `No_Grid_Tracks`
is the default list, and equal lists share one handle, so comparing and
hashing a resolved style compare the handle. Resolving a slot takes the
slot's own entry; `Tracks_Id` interns a list a `Style_Rules` carries.
`Grid_Column_Tracks (Style)` reads the list.

The box shadow stays inline: a transition lerps it every frame, its
colour too where it follows currentcolor, and a handle would intern each
frame's value into a store that never evicts.

### Storage and eviction

Entries sit in fixed blocks of 128, so an address stays put as the store
grows and a clear returns the blocks to the pool rather than to the
allocator. The store and each region below are one record, a set: its
blocks, its count, its hash index and its layout index; the store's is a
package-level object, so its reads address static data.

`Collect` is the one place the store clears: it drops every entry when
the count has passed `Entry_Cap`, 16,384, and raises `Generation`.
Interning never clears, so an entry and the layout projection behind it
land together and a handle keeps naming its value from the call that
minted it until the next `Collect`. The count therefore stands above the
cap by what one frame interned past it, which is what `Entry_Bytes`
reports. `Adi.Texture_Cache` reclaims at a frame boundary for the same
reason.

`Adi.Widget.Update` calls `Collect` and is the only caller, so a driver
that never updates a tree never clears — and never interns either, since
resolving is what fills the store.

Two things follow a clear.

**Values computed on demand** carry the generation beside the handle and
resolve again on a difference: the per-widget cache through
`Cached_Store_Gen`, the animation targets through `Target_Store_Gen`, and
the memo through `Memo_Store_Gen`.

**Values cached by copy** cannot, and this is the case a per-holder gate
does not reach. An `Item` holds its style by handle and
`Apply_Styles_To_Items` is the only thing that puts a live one back,
which `Update` reaches through `Is_Dirty` alone. Rendering walks every
child unconditionally and reads those handles with no resolution behind
them, so a widget that had gone clean would draw the default style —
transparent, black, borderless — until something dirtied it again.
`Update` therefore compares the generation once per tree and marks the
whole subtree dirty on a difference, descending whether a widget is dirty
or not. A clear is a process-wide event and this answers it in one place
rather than at each holder.

Dirtying reaches `Build_Items`, which is enough for a widget that builds
its items from its own styles every time. A widget that caches something
those items are copied from needs the generation in whatever decides the
cache still stands: `Adi.Widget.Html_View` keeps a laid-out document
whose items carry `Resolved_Handle`s, and `Adi.Resolved_Styles.Generation`
is a field of its `Cache_Key` beside the document and font generations.
The items' handles are the document's region's, which a clear leaves,
but a document laid out without an arena holds the store's; the key's
main and text styles, the view's own, are the store's too, held by
handle, which within one generation compare as the values do.
`tests/src/resolved_store_test.adb` drives an eviction under a view with
a laid-out document.

Because `Collect` runs at the top of `Update`, before the layout pass and
the draw that follow it, no handle goes stale part-way through a frame.

### Regions

A document's resolved styles live in a region of their own, a set made
the first time something is interned into its value arena
([value arenas](#value-arenas)) and freed by the arena's release hook,
with the document. `Intern` follows the value write scope
(`Adi.Value_Arenas.Target`): inside a document's work, held by the HTML
view, into that document's region; elsewhere, into the store. The store
then holds the application's and its widgets' styles alone.

| handle | `Index` | `Gen` |
|---|---|---|
| default | 0 | 0 |
| store | 1 .. count | the store's generation |
| scratch | above 2²⁴ | the slot's serial |
| region | 30 local, 29..20 arena number, 19..0 index (a local id) | the region's serial |

`Ref`, `Is_Held`, `Layout_Of` and `Write` tell them apart by `Index`:
the region test sits inside the branch above 2²⁴, so the store's path is
the one it was. A region takes a serial no region took before, so a
handle from a region gone reads the default style, its arena's number
taken again or not; a write through a region handle is dropped, as one
through a store handle is.

A region hash-conses as the store does. An entry's layout projection
is made the first time `Layout_Of` asks for it, into the same region, and
kept; nothing in the library asks for a document's, so a region holds
the styles its document used and no projections (on the real pages the
projections were a third to two fifths of the entries). A new entry, a
projection included, is charged to the arena's budget (`Take`):
`Region_Entry_Bytes`, the 864-byte value and `Entry_Overhead`. A style
the budget refuses takes the default handle and is counted with the
document's refusals; an entry whose projection is refused is its own
projection, so a layout comparison through it reports a change.

A region's blocks double from 4 entries to the store's 128 (4, 8, 16,
32, 64, then 128 each), so a document of ten styles holds twelve cells
rather than a block of 128. Each small block is an array of its own
size, found by comparing the index with where each starts; past them
the blocks are the store's, reached as the store's are. No entry moves
as the region grows, and at most the last block allocated stands
unfilled. The store's blocks are 128 from the first.

`Collect` clears the store alone: a region's handles stand across it,
and a document's styles never count toward `Entry_Cap`, so a page of
more distinct styles than the cap neither clears the store nor lays
itself out again every frame. A region's handles stand until the
document is dropped (`Set_HTML`, `Clear`, a failure, the view's end), and
so does the address `Ref` answers for them. With every arena number
taken a document has no arena, and its styles go to the store as its
values go global.

In a development build the store refuses a style naming an arena's
value (`Program_Error`; `Adi.CSS_Styles` answers which arena a style
names, `Adi.Value_Arenas.Styles`), and `Adi.Widget`'s memo refuses to
resolve inside a document's write scope: either is a document's style
or a widget's interned on the wrong side of a scope.

`tests/src/document_values_test.adb` holds a view's documents to it: no
clear and no layout each frame past a lowered cap, navigations and a
destroyed view leaving the store as it was, a kept item reading the
default style after one navigation and after its arena's number came
back, two views' budgets apart, and every number taken;
`tests/src/html_view_failure_test.adb` a failed document's region freed.

### Layout inputs

Each entry carries a second handle, interned from the layout-affecting
properties projected onto the defaults, and
`Adi.Resolved_Styles.Layout_Affecting_Diff` is one equality on it.
Canonical interning makes it exact: equal layout handles are equal layout
inputs, where a digest over the same properties would trade that for a
collision reporting a layout change as none, which surfaces as stale
geometry. `tests/src/style_property_table_test.adb` pins the handle
comparison against `Adi.CSS_Styles.Layout_Affecting_Diff` property by
property.

Thirty-four of the 93 properties stay outside the projection, so the layout
entries are a fraction of the style entries.

### Hashing a resolved style

`Resolved_Style` cannot be hashed as bytes, for the reason `Style_Rules`
cannot: its variant components hold indeterminate bytes in the arms that
are not active. The hash reads a subset of the record and reaches every
variant component through its discriminant. A component it skips costs a
bucket probe, which equality then settles.

### Animation scratch

A transition mints an interpolated style every frame. Interning those
would grow the store for the length of every animation, so they live in a
fixed pool of 64 slots outside it. A slot carries two cells — where the
transition starts from, and where it stands this frame — and `Advance`
writes the second and answers with a handle to it. A slot serial rides in
the handle, so a handle into a released slot reads as the default style
rather than as the next animation's.

The pool itself is `Adi.Slot_Pool`, a generic over a payload and a
capacity, instantiated here at `Scratch_Cells` and 64. It is a fixed
array, a count and a serial per slot: no heap, no container, no
finalization and no secondary stack. `slot_pool_test` instantiates it
under `Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations)`,
which the compiler then holds; the scratch instantiation cannot carry
them, GNAT charging `Resolved_Style`'s default-initialization procedure
against both, which a payload with no component defaults avoids. `Adi.Slot_Pool.Refs` is a generic
child answering the payload in place, which `Ref` and `Write` take so
that neither costs a copy of the cell pair; the pool proper answers by
value and holds no access value. Encoding a slot into `Resolved_Handle`
— the index range above `Scratch_Base`, the slot serial in `Gen` —
stays with `Adi.Resolved_Styles`, which reads the pair out through
`Ordinal` and `Serial` and hands it back to `Named`.

`Adi.Animation.Start` acquires a slot and answers `Started => False` when
the pool is full; the part then takes its target outright, which is the
path a zero `transition-duration` already takes. `Cancel` and a completed
`Advance` return the slot, and so does `Destroy_Subtree`, so a widget
destroyed mid-transition leaves none held.

### Tests

`tests/src/resolved_store_test.adb` covers canonical interning, the
default handle, the layout handle, the scratch pool and its ceiling, a
transition holding and returning a slot, an intern whose layout
projection crosses the cap, regions (a handle read, held and canonical,
read as the default after a release and after its number is taken again,
a write dropped, a `Collect` and a region leaving each other alone, the
budget, projections made when asked for, the growing blocks, each region
and block freed as the store's own count of them shows, the handle layout
at arenas 1 and 1,023), and four eviction cases, in a development build: one under a widget
that is asked for its style again, one under a widget that has gone clean
and is reached only through `Update`, one under a clean child of a dirty
parent, which is what pins the descent, and one under an `Html_View`
holding a laid-out document. The last two drive `Update`
rather than `Rebuild_All_Items`, which re-applies unconditionally and
would step over the `Is_Dirty` gate they exist to test. It also reports
the size chain and asserts that nothing on it needs finalization.

`tests/src/slot_pool_test.adb` covers `Adi.Slot_Pool` on its own: a pool
acquired to capacity and refused past it, `Held` tracking, release and
re-acquisition, the accessors, and a thousand hand-outs of a one-slot
pool where every earlier name reads as absent while the latest holds it.
