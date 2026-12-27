# Limits

Caps on input and work, by the package that enforces them. Each is a
named constant under a `Limits` heading in that package's spec, which
holds its value and a line on it; the row here describes it
([coding conventions](coding_conventions.md#limits)). A vector or string
capped by one is an `Adi.Capped` instance, which refuses an append past
it whole.

## `Adi.Core`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Length_Px` | 2²⁵ | a length's amount and the pixels layout resolves it to, a widget's or a document's; `flex-grow`, `flex-shrink`, an `fr`, a `line-height` number | clamped to it (`Clamp_Length`); not a number, 0 |
| `Max_Device_Coordinate` | 2²⁹ | a coordinate or extent handed the renderer as an integer (clips, decorations, wrap widths) | saturated (`Device_Round`, `Device_Floor`, `Device_Ceiling`); not a number, 0 |

## `Adi.Widget`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Corner_Segments` | 128 | segments a rounded corner is drawn with, one per two pixels of radius (vertices on the stack) | longer segments |
| `Max_Global_Resolved_Entries` | 32,768 | a part's resolutions the global resolved-style memo keeps, keyed by its styles, states, properties, inherited direction and font generation; declared in the private part | the memo is emptied and fills again from the next resolution |
| `Max_Update_Restarts` | 64 | times one widget's walk over its children in one update (or rebuild) starts again because a callback under it removed a child | the rest get another frame: the widget and every one above it are left dirty, so the next frame walks down to them; children that keep removing one another (an application's livelock) hold back those after them for as long as they do, and keep the frame loop busy |

## `Adi.Resolved_Styles`

Declared in the private part.

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Cap_Entries` | 16,384 | resolved styles the store holds (`Entry_Cap`): the application's and its widgets', and a document's only while every arena number is taken (864 bytes each, some 14 MiB at the cap); a test lowers it through `Adi.Resolved_Styles.Testing`, which development builds alone honour | the next `Collect` clears the store and raises `Generation`; every holder resolves again |

## `Adi.Shadow`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Blur` | 256 | the blur a box-shadow texture is built for, in device pixels | drawn at it, as Chromium does |
| `Max_Radius` | 1,024 | the corner radius a box-shadow texture is built for, in device pixels; with `Max_Blur`, a texture of at most 2,820² pixels | the texture is built for the blur and radius scaled down to fit, its corners drawn scaled up: the shape kept, at a coarser resolution |

## `Adi.HTML_Selectors`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Selector_Length` | 4,096 | a selector's characters | outside the grammar: matches nothing |
| `Max_Nesting` | 16 | `:is()`, `:where()`, `:not()`, `:has()` nesting | outside the grammar |
| `Remember_After` | 64 | compounds a match tries before it remembers failures | failures are remembered |
| `Max_Failures` | 2²⁰ | failures one match remembers | once it has remembered that many, the match gives up: no match; the HTML view fails the pass with `Work_Exhausted` |
| `Max_Sibling_Memo` | 2¹⁸ | scans a `Sibling_Memo` keeps across the matches of a document, one for each selector, compound a `~` follows and parent: how far the parent's children have been tried against the compound and the first that matched (about 22 MB at the cap, measured) | the memo is emptied and fills again from the next match: each scan starts again from its parent's first child, so a sheet of thousands of `~` rules over many parents costs more, within the work budget |

## `Adi.CSS_Styles`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Dash_Array_Length` | 64 | values one `stroke-dasharray` holds | the declaration is invalid and dropped; `Dashes` refuses a longer list (precondition) |
| `Max_Gradients` | 16,384 | distinct `linear-gradient`s the gradient store holds, a widget's taken to its `currentcolor` among them (~8 MB) | a new gradient reads as `none` (`No_Image`), the first refusal reported; one held is still found |
| `Max_Paints` | 32,768 | paints the paint store holds, the four it starts with among them (~4 MB) | a new paint reads as `none` (`No_Paint`), reported; one held is still found |
| `Max_Dash_Arrays` | 8,192 | lists the dash-array store holds, `border-spacing`'s among them (≤ 4 MB of lengths) | a new list reads as `none` (`No_Dashes`), reported; one held is still found |
| `Max_Grid_Tracks` | 16 | tracks a list holds, an auto-repeat's counted once | a template keeps its count and gives up its sizes; one with an auto-repeat, or a `grid-auto-*` list, is invalid and dropped |
| `Max_Grid_Line_Sets` | 65,536 | sets of an item's four placement lines the grid-line store holds (~4 MB) | a new set reads as unnamed (`No_Grid_Lines`): all four lines read as unnamed and the item is placed by its numeric fields; the first refusal reported; one held is still found |
| `Max_Grid_Line_Values` | 65,536 | placement lines a slot holds in a store: those naming a line, or a number past `Inline_Line_Number` (2²⁹ − 1); the rest sit in the slot | a new one is refused (`Line_Fits`): the parser drops the declaration and reports it, the composer names nothing, `Intern` answers auto, the first time reported; one held is still found |

## `Adi.Value_Arenas`

Private to the library ([style storage](style_storage_optimization.md#value-arenas)).

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Live_Arenas` | 1,023 | value arenas open at once: one per HTML document with content, and one feature queries share; with each at its budget, about 1,023 × 64 MiB (64 GiB) held | `Open` answers `Global_Values`: the caller interns into the global stores |
| `Max_Arena_Values` | 2²⁰ − 1 | values of one type an arena holds, the index a local id carries; `Max_Arena_Bytes` is reached first | as `Max_Arena_Bytes` |
| `Max_Arena_Bytes` | 64 MiB | the heap an arena's entries take: each charged its value's bytes (a text twice, a dash list's lengths, a `calc()` expression's nodes and key) and `Entry_Overhead` (150 bytes, measured); its region's resolved styles each `Adi.Resolved_Styles.Region_Entry_Bytes` (864 and `Entry_Overhead`, some 66,000 styles alone); measured, the heap an arena at its budget holds is 0.84 to 1.0 times its charge, whatever the kind; a page of distinctly inline-styled elements with text meets it at about 22,000 elements, a sheet of rules of five distinct values (about 1 KB charged a rule) at about 68,800 rules: a rule past `Adi.CSS_Parser.Max_Document_Rules` is dropped after its declarations are read, so its values are interned and charged all the same, and once such a sheet has filled the budget the document's resolved styles are refused too and its elements drawn in the default style; the value vectors' spare capacity adds at most the values' own bytes again, the region's blocks at most the last one allocated (4 to 128 styles) unfilled | a new value is refused, counted (`Refusals`; a document's in `Html_Statistics.Values_Refused` and MCP `html_stats`): a document's declaration naming it is dropped as an invalid one is; one made at layout reads as its type's none; a resolved style takes the default handle, its element drawn in the default style |
| `Max_Release_Hooks` | 3 | packages told as an arena is released: `Adi.CSS_Styles`, `Adi.CSS_Calc`, `Adi.Resolved_Styles` | `Add_Release_Hook`'s precondition fails, at elaboration |

Every value and text of a document goes to its arena, and its resolved
styles to the arena's region, so the `Adi.CSS_Styles` caps,
`Adi.CSS_Calc.Max_Nodes` and `Adi.Resolved_Styles.Cap_Entries` bound the
application's values and styles alone, and the stores without a cap grow
with the application's vocabulary alone. While every arena number is
taken a document has no arena: its values go to the global stores and
stay there, where text and most value stores have no count cap (only
gradients, paints, dash arrays, grid lines and their sets and `calc()`
nodes do), and its styles go to the store.

## `Adi.CSS_Parser`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Var_Length` | 65,536 | a document value with its `var()`s replaced | `Substitute_Vars` stops; the declaration is `unset` |
| `Max_Var_Passes` | 10 | passes replacing `var()`s a replacement brought in | the rest stays as written |
| `Max_Report_Quote` | 200 | characters of a sheet's text a report quotes | cut, shown as `...` |
| `Max_Rule_Nesting` | 16 | style rules nested one inside another, the outermost counted | the rule is dropped with the rules in it |
| `Max_Nested_Selector_Length` | 4,096 | a nested rule's selector list with its parents' written in | the rule is dropped with the rules in it |
| `Max_Nesting_Bytes` | 16 MiB | selector text the rules nested in one sheet write beyond the sheet's own, each copy counted | the nested rules left, and the declarations after them, are dropped |
| `Max_Document_Rules` | 65,536 | rules a document's sheet (`Rule_Sheet`) keeps, one per selector of a group, a block's `!important` declarations one of their own (about 1.2 KB a rule held, some 80 MB at the cap) | the rules left are dropped, counted (`Dropped_Rules`, the view's `Statistics` and MCP `html_stats`), the first time reported; a dropped rule's declarations are still read, their values charged to the document's arena |

## `Adi.Widget.Html_View`

Private but for what `Statistics` and `Work_Exhausted` report against
(`Max_Document_Nodes`, `Max_Bidi_Block_Characters`, `Max_Bidi_Line_Slots`,
`Min_Document_Work`, `Document_Work_Factor`) and `Max_Depth`, whose
documents the stack must hold (on macOS an overflow is fatal, see
[build](build.md#stack-checking)). `Max_Alt_Text_Bytes` is in `Replaced`,
`Max_Kept_Measure_Bytes` and `Max_Kept_Measures` in `Metrics`.

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Depth` | 256 | elements nested inside html, body and SVG elements among them | not opened; text goes to the deepest open, but an svg's is dropped when that is outside it |
| `Max_Document_Nodes` | 2¹⁸ | nodes the parser makes of a document (elements, html, head and body among them, text, line breaks), an svg's content among them; not the `::before` and `::after` layout makes, at most four nodes an element | the parser stops reading: the rest of the source, style sheets included, is left out |
| `Max_Custom_Length` | `Max_Var_Length` | a custom property's resolved value | invalid |
| `Max_Custom_Depth` | 64 | references and fallbacks one resolution nests | invalid |
| `Custom_Entry_Bytes` | 64 | what holding one property costs, counted with its name and value | — |
| `Max_Custom_Set_Bytes` | 1 MiB | names and values in one element's set | invalid, names settling in name order |
| `Max_Custom_Total_Bytes` | 32 MiB | names and values in all of a document's sets | the element's custom declarations are not applied: it shares its parent's set |
| `Max_Declarations` | 4,096 | declarations naming a `var()` kept read | all forgotten |
| `Max_Declaration_Bytes` | 4 MiB | characters of their keys | all forgotten |
| `Max_Derived_Images` | 512 | inline SVGs, mask silhouettes and background layers drawn beforehand held | unused ones go; then a new one draws nothing, but a layer cut by rounded corners is drawn square |
| `Max_Pass_SVG_Bytes` | 8 MiB | inline SVG source one layout parses, counted as written | the inline SVG draws nothing |
| `Max_Pass_SVG_Added` | 8 MiB | what drawing svgs from their nodes adds, in one layout, to the source they parse | the svg is drawn from its source as written |
| `Max_SVG_Text` | 8 MiB | one svg's text written from its nodes | the svg is drawn from its source as written; no text is kept |
| `Max_SVG_Text_Total` | 32 MiB | the texts written from their nodes a view keeps, until its cascade is dropped | a new svg is drawn from its source as written; no text is kept |
| `Max_Mask_Pixels` | 32 Mi | pixels of all mask silhouettes and background layers drawn beforehand (one at most `Adi.Image.Max_SVG_Side` a side) | as above |
| `Few_Tiles`, `Pattern_Side` | 64, 256 | the background tiles drawn one by one, and the side in pixels of the image more of them, none larger, are repeated into (`Html_View.Images`) | the image is what repeats |
| `Tiles_Per_Flush` | 10,000 | the background tiles the renderer batches (`Adi.Widget`) | they are drawn, and a new batch starts |
| `Max_Mask_Extent` | 1,000,000 | a mask's and a background image's drawn width and height | drawn at it |
| `Max_Table_Span` | 256 | columns one cell spans | the span is cut |
| `Max_Table_Columns` | 1,024 | a table's columns | the cell is dropped |
| `Max_Table_Rows` | 65,536 | rows a table lays out | not laid out |
| `Max_Table_Cells` | 4 Mi | a table's grid cells | fewer columns |
| `Max_Rowspan_Columns` | 64 | columns a rowspan adds past the widest row | the cell is dropped |
| `Max_Alt_Text_Bytes` | 4,096 | bytes of an `img`'s alt text its fallback box lays out | cut at a character's start |
| `Max_Attribute_Value` | 10⁷ | a presentational attribute's length (`width`, `cellpadding`, `hspace`, ...) | read as it |
| `Max_Legacy_Color_Length` | 128 | characters of a legacy colour value (`bgcolor`, `color`, ...) read past its named and `#rgb` forms | ignored |
| `Max_Bidi_Block_Characters` | 2¹⁹ | characters one block's paragraphs hand the bidi algorithm, `unicode-bidi` controls among them (some 70 bytes each while resolved) | the block is laid out unreordered, each run shaped by its first strong character |
| `Max_Bidi_Reopened` | `Adi.Bidi.Algorithm.Max_Depth` | controls of the elements open at a paragraph break opened again after it | the deeper ones' are left out, with their closing ones |
| `Max_Bidi_Run_Pieces` | 256 | pieces a text run is split into where its levels change | the last piece takes the rest at its first character's level |
| `Max_Bidi_Line_Slots` | 1,024 | items a reordered line keeps for inline box fragments past each box's first | none more kept; a fragment without one is not drawn |
| `Document_Work_Factor` | 2¹⁷ | work one pass over the document does, reading it (`Set_HTML`, the setters that read it again) or laying it out (each layout: a new size, an image arrived, the pointer restyling it, a `details` toggled), as a multiple of its size: its nodes, one more for each 64 bytes of its text and of its sheets' (the default sheet among them), fixed once the parse has read the tree, which it reads under the budget of the nodes made so far. The parse (look-up entries, nodes made), the cascades and layout charge it, each unit weighed by what it costs (34 to 94 instructions across the phases and pages measured); every legitimate document measured takes a thirtieth of it or less | the pass raises `Work_Exhausted`: the document fails whole, as for any exception (`Last_Failure`, `Failure`, the failure document); counted (`Load_Work`, `Layout_Work`, `Work_Budget` in `Statistics`, MCP `html_stats`) |
| `Min_Document_Work` | 2²⁷ | that work, at least, for a small document | as `Document_Work_Factor` |
| `Max_Kept_Measure_Bytes` | 64 | a text whose measured size the view keeps (`Metrics`) | measured each time |
| `Max_Measure_Faces` | 255 | faces a document keeps measured text sizes for (`Metrics.Measure_Text`) | a text in a further face is measured each time, not kept |
| `Max_Kept_Measures` | 2¹⁵ | measured sizes a document keeps until the fonts change | all forgotten; keeping starts afresh |
| `Max_Kept_Trials` | 2¹⁸ | measurements a view keeps for later ones and later layouts | a new one is not kept |
| `Max_Indexed_Classes` | 2²⁰ | classes the cascades index for matching, all elements' together (4 bytes each), until they are dropped | an element whose classes, counted as written, would pass it is not indexed: each class test reads its class attribute as written, counted as work by its length |
| `Max_Indexed_Attributes` | 2²⁰ | attributes the cascades index, all elements' together (12 bytes each: a name id and where the value lies in the tag's text) | likewise, each attribute test reads the element's tag as written |
| `Max_Indexed_Name_Bytes` | 4 MiB | characters of the distinct class and attribute names those indexes name | an element bringing a new name past it is not indexed, as above |

## `Adi.Bidi.Algorithm`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Depth` | 125 | explicit embeddings, overrides and isolates one inside another (UAX #9 BD2) | overflows: the level stays |
| `Max_Bracket_Depth` | 63 | opening brackets waiting for their pair (UAX #9 BD16) | the rest of the isolating run sequence pairs no brackets |

## `Adi.CSS_Calc`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Nodes` | 2²⁰ | nodes the shared expression table holds | `Calc` and `Parse` refuse |
| `Max_Expression_Nodes` | 256 | nodes one expression holds, and so the depth of the recursion over it | refused |
| `Max_Expression_Depth` | 32 | parentheses and functions one inside another | refused |

## `Adi.CSS_Color`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Mix_Depth` | 16 | `color-mix()` nested in `color-mix()` | the colour is invalid |
| `Max_Color_Length` | 4,096 | a colour's characters, white space either side aside | the colour is invalid |
| `Max_Component` | 10⁶ | the magnitude of a colour component, or a hue in degrees, as read | clamped to it (CSS Values 4 §4) |

## `Adi.CSS_Media`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Nesting` | 16 | `@media`, `@supports` and `@layer` blocks one inside another; parentheses in a media query (a math function's among them) or a supports condition | the block is dropped; the query or condition does not hold |

## `Adi.CSS_Imports`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Import_Depth` | 8 | sheets one inside another through `@import`, a document's own at 0 | the import is not followed |
| `Max_Imports` | 256 | imports one document follows | not followed |
| `Max_Import_Bytes` | 16 MiB | characters the sheets one document imports bring, a sheet counted each time it is imported, with what closing it adds (the last may pass it by that, at most three times its length), after a NUL in it is made U+FFFD (three bytes); and, for each `url()` resolved in a linked or imported sheet, the length of the sheet's own reference | the import is not followed; the `url()` is left as written |

## `Adi.Layout_Util`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Grid_Span` | 65,536 | rows and columns one grid item spans, and the integers its lines name, widgets and documents alike | read as it |

## `Adi.Grid_Placement`

The grids of widgets and documents.

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Grid_Row_Line` | 65,536 | a grid item's row line and row span, a grid's declared and repeated rows | read as it |
| `Max_Grid_Row_Spans` | 65,536 | rows past their first a grid's items span together (one-row items cost nothing); each row they cover costs about 450 bytes at `Max_Grid_Columns`, the worst grid taking some 40 MB and 0.3 s | the item spans one row |
| `Max_Grid_Columns` | 1,024 | a grid's columns, implicit and repeated ones among them | read as it; under `grid-auto-flow: column` items past the last go there |

## `Adi.Grid_Lines`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Name_Length` | 64 | bytes of one grid line or area name, in a track list, a placement or `grid-template-areas` | the declaration is invalid and dropped |
| `Max_Names_Per_Line` | 8 | names one track-list line carries | the track list is invalid and dropped |
| `Max_Template_Names` | 48 | names one track list gives its lines, each `repeat()` counted | the track list is invalid and dropped |
| `Max_Named_Line` | 65,537 | the last line a track list can name | the track list is invalid and dropped |

## `Adi.I18N.Plural`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Nesting` | 32 | parentheses, `!` and ternaries a plural formula nests (the evaluator's recursion) | the formula is invalid: the default, `n != 1`, picks the form |

## `Adi.Font`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Font_Size_Px` | 2,048 | the size a face opens at | taken as it |
| `Max_System_Font_Files` | 65,536 | font files the system font index holds, in the order the directories are walked | not indexed, so not found; the first time reported |
| `Max_Missed_Families` | 4,096 | family names the system font search remembers it did not find | a new miss is not remembered: asked again, it is looked up in the index again (no directory walked); the first time reported |
| `Max_Font_Open_Tries` | 3 | times the system font search tries to open an indexed font file that does not open | passed over until `Rescan_System_Fonts` |
| `Max_Family_Name_Length` | 256 | characters of a family name the system font search looks for | not searched for: nothing found |

## `Adi.C_Text`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Stack_Bytes` | 256 | the bytes of a text copied to the stack, NUL-terminated, for an SDL_ttf call | the copy is made on the heap |

## `Adi.Image`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_SVG_Side` | 8,192 | an SVG raster's side | drawn at the most allowed, shape kept |
| `Max_SVG_Pixels` | 16 Mi | an SVG raster's pixels | drawn at the most allowed, shape kept |
| `Max_SVG_Request` | 10¹⁵ | a size asked of an SVG | read as it |

## `Adi.Image_Decoder`

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Max_Pixels` | 128 Mi | a raster picture's pixels, an animation's in all its frames | not loaded |

## SVG (`Adi.SVG_DOM`, `Adi.VG`)

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `SVG_DOM.Max_Source` | 128 MiB | source of one document | does not load |
| `SVG_DOM.Max_Text` | 256 MiB | text one document holds: source, decoded values and edits | the edit is not made |
| `Drawing.Max_Depth` | 256 | elements, `<use>` references and clips nested in the root in one draw, together | not drawn |
| `Drawing.Max_Work` | 1,000,000 | work of one draw, what `<use>` or a clip repeats counted each time: 1 for a node looked at, more for one deep in the tree, for 64 characters of path data or picture, for 128 pixels a picture's header claims, 256 more for the picture | the rest is not drawn |
| `Drawing.Max_Gradient_Links` | 128 | gradients followed by `href` | not followed |
| `VG.Dash_Number` | 128 | lengths of one `stroke-dasharray` | not read |
| `VG.Stop_Number` | 64 | stops of one gradient | not read |
| `VG.Side` | 32,767 | sides of a canvas or an embedded picture | not drawn |
| `VG.Max_Magnitude` | 10¹⁵ | coordinates and matrix entries | read as it |
| `VG.Buffers.Max_Count` | 64 Mi | elements of one growing array: nodes, path points, spans | not added |
| `VG.Paths.Max_Dashes` | 1,000,000 | dashes of one stroked path | the rest is not dashed |
| `VG.Software.Max_Layers` | 8 | group opacities within one another that hold pixels | the opacity multiplies each shape's |
| `VG.Software.Max_Clips` | 16 | clips within one another | not drawn |

## Browser (`extras/browser`)

| Constant | Value | Bounds | Past it |
|----------|-------|--------|---------|
| `Browser_Session.Max_Stylesheets` | 64 | stylesheets a page asks for, imported ones included | not fetched |
| `Browser_Session.Max_Images` | 256 | images a page asks for | not fetched |
| `Browser_Session.Max_Page_Bytes` | 64 MiB | bytes a page and what it asks for bring | not fetched |
| `Browser_Session.Max_Page_Pixels` | 32 Mi | pixels a page's images decode to | not decoded |
| `Browser_Net.Limit` | 8 / 1 / 4 MiB | a page, stylesheet or image, decoded | the fetch fails |
| `Browser_Net.Max_Redirects` | 5 | redirects one navigation follows, its fetches' and the refreshes its pages declare together | the fetch fails; a refresh is only offered as a link |
| `Browser_Net.Timeout` | 20 s | reading a response | times out |
| `Browser_Net.Reach_Timeout` | 8 s | resolving, connecting, handshaking | times out; a first host not found or not connected to is tried once more, on `Timeout`'s time |
| `Browser_Net.Max_Idle_Connections` | 16 | idle connections kept | closed |
| `Browser_Net.Idle_Seconds` | 30 s | how long one is kept | closed |
| `Browser_Net.Worker_Stack_Size` | 1 MiB | a fetching task's stack; a fetch takes about 200 KiB | the fetch fails |
| `Browser_URLs.Max_Length` | 8,192 | a URL's characters, typed text's | resolves to `""`; typed, refused |
| `Browser_URLs.Max_Label_Length` | 63 | a typed host label's characters, for punycode | the text is searched |
