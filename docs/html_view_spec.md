# `Adi.Widget.Html_View`

A widget that renders documentation-style HTML: block and inline flow,
lists, images, inline SVG, a selector cascade over the CSS
properties the library already resolves, and hyperlinks that reach an
application callback. It is render-only: the application decides what
to trust and where a link leads.

Text decoration (`underline`, `line-through`, `overline`) is drawn by
`Adi.Widget` rather than by SDL_ttf, whose renderer text engine fills
decorations in white for coloured text; the upstream issue and patch
are under `deps/issues/`.

## Supported Tags
- Block: `div`, `p`, `h1`–`h6`, `ul`, `ol`, `li`, `hr`, `center`, `pre`, `blockquote`, `dl`, `dt`, `dd`, `section`, `article`, `header`, `footer`, `nav`, `main`, `aside`, `figure`, `figcaption`
- Inline: `span`, `b`, `strong`, `em`, `i`, `code`, `a`, `s`, `del`, `ins`, `u`, `small`, `mark`, `abbr`, `kbd`, `var`, `samp`, `q`, `cite`, `time`, `bdo`, `bdi` (see Direction), `img` and `svg` (inline atomic boxes; block-level replaced boxes when their `display` is), `br`; any element of an atomic inline display (see Atomic Inlines)
- Unknown tags: transparent containers (children preserved and rendered).
- Tag defaults are structural only (`display`, `white-space` for `pre`, `box-sizing: border-box` for `table`, as HTML 15.3.8 has it). Typographic defaults (font sizes, weights, margins, text-decoration) come from a stylesheet loaded through `Set_Default_Stylesheet`.

## Attributes
- Common: `id`, `class`, `style`
- `img`: `src`, `alt`, `width`, `height`
- `svg`: standard nested inline SVG content (for example `<svg ...><path .../></svg>`), read as HTML's foreign content (see Inline SVG content)
- `a`: `href`, optional `title`
- Any element: `dir`, below.
- Presentational attributes, below.

Attributes other than the above may be parsed and ignored.

### Presentational attributes
HTML's rendering section maps these to CSS as presentational hints: above the default stylesheet (`Set_Default_Stylesheet`, which stands for a browser's own sheet) and below every rule of the document's sheets and the `style` attribute, so any of those overrides them. A value that does not parse gives no hint.

| Element | Attribute | CSS |
|---------|-----------|-----|
| `body` | `bgcolor`, `text` | `background-color`, `color` |
| `body` | `link` | `color` of every `a` with an `href` |
| `table` | `bgcolor` | `background-color` |
| `table` | `width`, `height` | `width` (zero ignored), `height` |
| `table` | `align` | `left`, `right`: `float`; `center`: `auto` side margins |
| `table` | `border` | as a non-negative integer, 1 when it is none or not a number: the table's border width; when not 0, an `outset` gray border on the table and a 1px `inset` gray one on its cells |
| `table` | `cellpadding` | `padding` of its cells |
| `table` | `cellspacing` | `border-spacing` |
| `thead`, `tbody`, `tfoot`, `tr`, `td`, `th` | `bgcolor` | `background-color` |
| `thead`, `tbody`, `tfoot`, `tr`, `td`, `th` | `align` | `text-align` (`left`, `right`, `center` or `middle`, `justify`, `absmiddle`), and aligns descendants |
| `thead`, `tbody`, `tfoot`, `tr`, `td`, `th` | `valign` | `vertical-align` (`top`, `middle`, `bottom`, `baseline`) |
| `thead`, `tbody`, `tfoot`, `tr` | `height` | `height` |
| `td`, `th` | `width`, `height` | `width`, `height`; zero ignored |
| `td`, `th` | `nowrap` | `white-space: nowrap`; in quirks mode, with a `width` in pixels, `normal` |
| `div` | `align` | `text-align` (as above, `absmiddle` aside), and aligns descendants |
| `p`, `h1`-`h6` | `align` | `text-align` (`left`, `right`, `center`, `justify`) |
| `img` | `width`, `height` | `width`, `height` |
| `img` | `align` | `left`, `right`: `float`; `top`, `texttop`, `bottom`, `baseline`: that `vertical-align`; `absmiddle`, `abscenter`: `middle`; `middle`, `center` (its middle on the parent's baseline): `middle` too |
| `img` | `hspace`, `vspace` | left and right, top and bottom margins |
| `hr` | `width` | `width` |
| `font` | `color`, `face`, `size` | `color`, `font-family`, `font-size` |

- Colours are read as HTML's legacy colour values: a named colour, `#rgb`, or any other text read leniently as hex digits (`ff6600` without `#`, `chucknorris`), its first `Max_Legacy_Color_Length` characters ([limits](limits.md)); `transparent` and the empty value are none.
- Lengths are HTML dimension values: digits, an optional fraction, then `%` for a percentage, else pixels; text after is ignored. `cellpadding`, `cellspacing` and `border` are non-negative integers. Values saturate at `Max_Attribute_Value`.
- `font size` is 1 to 7, or relative to 3 with a sign, clamped: 10, 13, 16, 18, 24, 32 and 48px.
- The canvas, behind everything, takes the html element's background; where that is transparent and has no image, the body element's, when body has a box (not `display: none` or `contents`, as Chromium has it) (CSS Backgrounds 3, 2.11.2). The element it came from paints none on its own box (once, so a translucent one or an image is not drawn twice). html's opacity applies to the canvas; visibility does not hide it.
- Aligning descendants: `center`, and `div` and table parts with `align`, place a block-level box narrower than its room, with neither side margin `auto`, at the left, centre or right. The nearest such ancestor decides; an element with its own `align` attribute is not placed by its ancestors, and one setting `text-align` (in any sheet, or the quirks-mode table rule) ends its ancestors' alignment for its descendants, as browsers carry it with `text-align`. A `text-align` from a rule on the `center` or `div` itself replaces its alignment.

### Direction (`dir`, `bdo`, `bdi`)
- An element's directionality is HTML's: its `dir` attribute, `ltr` or `rtl` (in any case); `auto`, and a `bdi` without `dir`, take the direction of the first strong character of its text, passing over the text of `bdi`, `script`, `style`, `textarea` and of elements with a `dir` of their own, ltr without one; otherwise its parent's, and the document's ltr. Strong characters are those of bidi class L, R and AL (`Adi.Bidi`). `:dir(ltr)` and `:dir(rtl)` match it.
- As presentational hints: an element with a `dir` it reads, and a `bdi`, gets `direction` of its directionality and `unicode-bidi: isolate`; a `bdo` gets `unicode-bidi: isolate-override`, so its text is shaped in its direction whatever it holds.
- html and body take their own `dir`; html without one is ltr. html lays out its content in body's `direction` when body has a box (CSS Writing Modes 3, 8): an `rtl` body narrower than html sits at its right.
- Bidi reordering (`Adi.Bidi.Algorithm`, UAX #9) as CSS Writing Modes 3 section 2.4 applies it. Before a block's lines are laid out, its inline content is read paragraph by paragraph (a paragraph ends at a block boundary, a `br`, a preserved newline or a paragraph separator in the text) and resolved at the block's `direction`, or by its first strong character when the block has `unicode-bidi: plaintext`. An inline element's `unicode-bidi` stands for the controls it maps to: `embed` LRE/RLE..PDF, `isolate` LRI/RLI..PDI, `bidi-override` LRO/RLO..PDF, `isolate-override` both, `plaintext` FSI..PDI; a block's `bidi-override` or `isolate-override` covers its content. Elements open at a paragraph break open again after it. An `img` or inline `svg` is U+FFFC, or a strong character when its `unicode-bidi` is `embed` or `bidi-override`; floats, absolutely positioned and `display: none` elements take no part. Bidi controls in the text are honoured.
- Lines break in logical order as before; each text run is split where its characters' levels change, each piece measured and shaped in its level's direction (the item's own `Shaping`; its style stays the author's, as `css_values` reports it). A finished line is put in visual order (L1, L2): trailing white space at the paragraph's level, runs reversed by level, an element's isolate initiator and PDI taking part with their levels though they draw nothing. White space inside an inline box keeps its level at the line's end, and L1 resets only whole runs of white space: trailing spaces inside a run (`foo   ` in `pre-wrap` at a wrap) keep the run's level, and an empty inline box takes the level of what is next to it inside the box around it, so that neither splits that box; an inside list marker keeps its gap on the side of its text. `text-align: start` (the initial value) and `justify` sit at the right of an `rtl` block and `end` at the left; `left`, `right` and `center` stay physical.
- An inline box broken apart by reordering draws a fragment for each visually contiguous piece of it (CSS Writing Modes 3, section 2.4.5 "Reordering-induced Box Fragmentation", which replaces CSS 2.1 section 8.6): "UAs must take the fragments of each inline box and assign the margins, borders, and padding in visual order (not logical order)". Its edges go to its outermost fragments, not to its logically first and last: with an `ltr` parent its left margin, border and padding on the leftmost fragment of its first line and its right ones on the rightmost of its last line; with an `rtl` parent its right edges on the rightmost of its first line and its left ones on the leftmost of its last. An empty inline box draws its own fragment where it stands, apart from the fragments of a box around it that holds text. An inline image is placed as a whole by its level; its horizontal margins take no room in either direction.
- Limits: `Max_Bidi_*` ([limits](limits.md)). `Statistics` counts the blocks reordered, those left unreordered and the fragments not drawn.
- A block is reordered only when its paragraphs hold a right-to-left character (bidi class R or AL), an Arabic number, a right-to-left embedding, override or isolate control, an inline element with `direction: rtl` and `unicode-bidi` other than `normal` or with `unicode-bidi: plaintext`, or when it is `rtl` itself; and only in a document with such a character, an element whose directionality is `rtl`, or a style giving `direction: rtl` (a layout that first meets that style lays out once more). Any other block is laid out as it was without reordering, its runs shaped as SDL_ttf guesses. Text not read with its block (the runs of an anonymous flex or grid item) keeps one order: a line in an `rtl` block of that kind is mirrored whole, its runs shaped by their first strong character.
- With `unicode-bidi: plaintext` on a block, a paragraph's direction orders its line, but alignment and the side its markers sit on follow the block's `direction`.
- An outside list marker sits at the right of an `rtl` item; a decimal marker reads `.1`.
- A table with `direction: rtl` puts column 1 at the right; flex rows and grid columns run from the right (`docs/css_styling.md`), and a grid item narrower than its cell sits at the cell's right.
- A block whose width, `min-width` or `max-width` decides its width, with neither side margin `auto`, sits at the right of an `rtl` containing block, one wider than it reaching out at the left (CSS 2.1 10.3.3, the left margin giving way). `auto` margins, floats and `clear` are physical and unchanged.
- A block-level absolutely positioned element with `left` and `right` both `auto` is put by its right edge at the right edge of the `rtl` block it would have been in (CSS 2.1 10.3.7): that block's direction decides, not its own.
- Not mirrored: the static position of an inline-level absolutely positioned element, which is where its line had reached before the line was aligned and reordered, and `text-indent`, which the view does not read.
- The logical properties (`margin-inline-start`, `padding-inline-end`, ...) are the physical left and right whatever the direction, so a default sheet's `ul { padding-left: 40px }` leaves an `rtl` list's padding on the left: give `:dir(rtl)` lists their own.
- The view itself does not change sides: its scrollbar stays at the right of an `rtl` document.

## Document mode
- Off at first: every document renders in standards mode (`No_Quirks`), fragments included. `Set_Quirks_Detection (Self, True)` has the view read the mode from the doctype, as a browser does (the browser in `extras/browser` turns it on); changing it parses the document again.
- With detection, the source's doctype gives the mode, as HTML's parser decides it: whitespace, comments and processing instructions may come first; no doctype, a malformed one, a name other than `html`, or a legacy public or system identifier is `Quirks`; the HTML 4.01 transitional and frameset ones with a system identifier, and the XHTML 1.0 transitional and frameset ones, `Limited_Quirks`; anything else `No_Quirks`. `Get_Document_Mode` reports it; an empty source, as after `Clear`, is `No_Quirks`.
- Quirks applied (Quirks Mode Standard 3.3 to 3.7, as Chromium has them): a line's height leaves out the block's strut and the inline elements without text (see Line Height); an in-flow html of automatic height and of display `block`, `flow-root`, `flex` or `grid` fills the view's content box less its margins; such a body fills html's content box less the margins it collapses with, so a short document is as tall as the view, and the margins inside it still collapse through it. The fill lays out nothing: a flex body does not grow its items into it, and the document's measured height (`Measure_Content`) leaves it out. A percentage height in a `block`, `flow-root` or `flex` html or body is of its filled height less its own margins (a `grid` one's stays automatic), and an automatic `block` or `flow-root` passes the percentage base around it on, so a percentage height inside reaches the nearest block with a height. A `table` element does not inherit `font-size`, `font-weight`, `font-style`, `line-height`, `white-space` or `text-align` (HTML's rendering section sets them to their initial values beneath every sheet, the default one included); a cell's `nowrap` with a pixel `width` is `white-space: normal`; a number is a `px` length in the properties CSS Values 4 appendix C names, in the document's sheets, its style attributes and the `var()` values they resolve (see [css_styling.md](css_styling.md#lengths)). `Limited_Quirks` renders as `No_Quirks` but for the height of lines.

## Public Widget API
Package: `Adi.Widget.Html_View`

- **Creation**
  - `function Create_Handle return Html_View_Handle;`
  - The view needs no window attachment.

- **Content**
  - `procedure Set_HTML (Self : in out Html_View; Source : String);`
  - `function Get_HTML (Self : Html_View) return String;`
  - `function Get_Document_Mode (Self : Html_View) return Document_Mode;`
  - `procedure Set_Quirks_Detection (Self : in out Html_View; Detect : Boolean);`, `Get_Quirks_Detection` (see Document mode)
  - `function Get_Refresh (Self : Html_View) return Adi.HTML_Refresh.Refresh;`: the document's first `<meta http-equiv="refresh">` (case-insensitive) whose `content` parses as HTML's shared declarative refresh steps read it (`Adi.HTML_Refresh.Parse`): whole seconds and the URL as written, `""` for a reload. One inside `<noscript>` counts. The view reports it and does not follow it; `No_Refresh` without one, and after `Clear`.

- **Hyperlink signal**
  - ```ada
    type Link_Click_Callback is access procedure
      (Self : Html_View_Handle;
       Href : String);
    procedure Connect_Link_Click
      (Self : in out Html_View; CB : Link_Click_Callback);
    function Connect_Link_Click
      (Self : in out Html_View; CB : Link_Click_Callback)
       return Link_Click_Signals.Connection_Id;
    procedure Disconnect_Link_Click
      (Self : in out Html_View; Id : Link_Click_Signals.Connection_Id);
    ```
  - Emitted on left-button release when the pointer is still over the same link run.

- **Asset loading callback (`img` resources)**
  - ```ada
    with Adi.Image;

    type Asset_State is (Available, Pending, Failed);

    type Asset_Result (State : Asset_State := Pending) is record
       case State is
          when Available => Image : Adi.Image.Image_Handle;
          when others    => null;
       end case;
    end record;

    type Asset_Result_Callback is access function
      (Self : Html_View_Handle;
       URI  : String)
       return Asset_Result;

    procedure Set_On_Load_Asset_Result
      (Self     : in out Html_View;
       Callback : Asset_Result_Callback);
    ```
  - One callback is in force at a time, the last set; null clears it.
  - Obsolescent: `Asset_Load_Callback`, a function returning an `Adi.Image.Image_Handle`, and `Set_On_Load_Asset`, carry GNAT's `Obsolescent` aspect, which `-gnatwj` (part of `-gnatwa`) reports at each use. They work as before: a valid handle is `Available`, any other `Pending`, so such a callback cannot say an image failed. Setting either form replaces the other, and null through either setter clears both. To migrate, return `(State => Available, Image => H)` for an image, `(State => Pending)` for one on its way, `(State => Failed)` for one that will not come, and set the callback with `Set_On_Load_Asset_Result`.
  - Ownership: the callback answers with an `Image_Handle`, which keeps
    nothing. The callback must hold an `Image_Owner` for as long as the
    view draws the image — typically the asset cache's, or one of its
    own. Loading into a local owner and returning its handle yields a
    handle that is already stale.
  - Resolution path for `img src`:
    1. If a callback is set, call it with the raw `src` value.
    2. `Available` with a valid handle: use it.
    3. `Failed`: the image will not come.
    4. `Pending`, `Available` with a handle that names nothing, or no callback: the image is on its way.
  - The view caches what the callback gave it, keyed by `src`. An entry
    whose image has since been released is dropped and the callback
    asked again, so an owner may be let go and the image reloaded on the
    next request.
  - A callback with nothing to give yet, such as one fetching the image, answers pending and calls `Assets_Changed` once it has the image or knows it failed: the view lays the document out again and asks again for every image it got none for, keeping the document and its scroll position. An image's state is what the callback answers each time it is asked, and a measurement made under one answer is made again once the answer changes: a layout after pending turns to an image or failed, or failed to an image or pending, matches one where the callback answered so from the start. An image once given is not asked about again until its owner releases it, so a change from an image to failed or pending is not followed: the picture stays.
  - Callback may implement custom URI schemes (e.g. `app://`, in-memory bundles, virtual FS).
  - Widget does not take ownership of callback internals; image lifetime follows normal `Adi.Image` ownership conventions.

- **Resource loading callback (`<link rel="stylesheet">`)**
  - ```ada
    type Resource_Load_Callback is access function
      (Self : Html_View_Handle;
       URI  : String) return String;

    procedure Set_On_Load_Resource
      (Self     : in out Html_View;
       Callback : Resource_Load_Callback);
    ```
  - Used to resolve linked stylesheet resources by URI.
  - Invoked for `<link rel="stylesheet" href="...">` entries in HTML content.
  - An empty string means the resource was not found.
  - Resources are callback-owned; the widget reads no file itself.

- **Default stylesheet**
  - ```ada
    procedure Set_Default_Stylesheet
      (Self : in out Html_View;
       Path : String);
    procedure Set_Default_Stylesheet_String
      (Self : in out Html_View;
       CSS  : String);
    function Get_Default_Stylesheet (Self : Html_View) return String;
    ```
  - `Set_Default_Stylesheet` reads a CSS file from the filesystem and stores its content. Errors (missing file, permission denied) are logged and the default CSS is cleared.
  - `Set_Default_Stylesheet_String` accepts CSS text directly.
  - Both prepend the stored CSS before all document-embedded CSS.
  - Both trigger an immediate reparse of the current document (like `Set_On_Load_Resource`).
  - `Get_Default_Stylesheet` returns the stored CSS text.
  - Set to empty string to disable.

- **Optional helper**
  - `procedure Clear (Self : in out Html_View);`

- **Document failures**
  - ```ada
    type Failure_Policy is (Contain, Propagate);
    procedure Set_Default_Failure_Policy (Policy : Failure_Policy);
    procedure Set_Failure_Policy (Self : in out Html_View; Policy : Failure_Policy);
    procedure Set_Failure_HTML (Self : in out Html_View; Source : String);
    function Last_Failure (Self : Html_View) return Failure_Report;
    procedure Connect_Failure (Self : in out Html_View; CB : Failure_Callback);
    ```
  - The boundary is each entry point that reads, lays out or draws the document: `Set_HTML` and the setters that read it again (`Loading`), `Build_Items` (`Laying_Out`), `Render_Content` (`Drawing`). Any exception reaching it, a stack overflow's among them, has the view drop the document whole: its tree, sheets, cascade, caches, kept measurements, layout, value arena and the items it drew. The document lives on the heap for this (`Document_State`), owned by the view's `Document_Owner` (`Adi.Widget.Html_View.Documents`, the one place documents are made and freed; see [handle_ownership.md](handle_ownership.md#html-view-documents)): unwinding an overflow may leave no stack to finalize the container references of the deepest frames, which leaves those containers busy for good, so nothing of a failed document is used again. Each boundary borrows the document for its work; a drop while it is borrowed marks it dead and frees it when the outermost borrow ends. Settings (callbacks, default sheet, scale, quirks detection, policy) and connections stay.
  - The work is not re-entered: while the document is borrowed, `Set_HTML`, `Clear`, the setters that read the document again and `Build_Items` raise `Document_Busy`, as from an asset or resource callback reaching its own view, whatever the document it would set; the document stays as it was. Such a callback sets a new document through `Adi.Dispatch`. Refusing rather than deferring keeps `Set_HTML` meaning that the document is set when it returns. A document replaced under a callback anyway is caught as it returns (`Program_Error`).
  - `Contain` (the default; `Set_Default_Failure_Policy` sets it for views made later) then records the failure (`Last_Failure`: stage, exception name and message), logs it (`Adi.Log.Error`), reads the failure document (`Set_Failure_HTML`; none leaves the view empty, its own box drawn) and queues `Failure`. A failure while laying out lays the failure document out at once; one while drawing has it read and laid out by the next layout, so drawing reaches no callback. A failure document that fails too, at any stage, is dropped and not read again until the next `Set_HTML`, `Clear` or `Set_Failure_HTML`. The view holds an empty document made ahead for the drop, so one out of memory still has a document. `Set_HTML` and `Clear` reset `Last_Failure`.
  - `Failure` is emitted through `Adi.Dispatch`: at the start of the next frame under `Adi.App.Run`, or when the application calls `Adi.Dispatch.Drain`. A report for a document since set over (`Set_HTML`, `Clear`) is dropped. It runs outside the view's work, so a handler may set a new document or destroy the view; an exception it raises propagates from `Drain`, and the reports queued after it are dropped.
  - `Adi.Log` writes in development builds only, and no failure document is built in: under `Contain` a release build reports a failure only through `Last_Failure` and `Failure`, which an application that wants to know reads or connects.
  - A callback that destroys its own view (from `Set_HTML` through the handle, or from a frame's update) leaves it readable until the work is done: the view is pinned, and freed after (see [handle_ownership.md](handle_ownership.md#html-view-documents)). A drop resets the scroll offset at once and tells scroll observers once the view's work is over: after reading or laying out, at its end; after a failure while drawing, at the next layout, since a callback reached from drawing may not change the widget tree (`Tree_Busy`, [handle_ownership.md](handle_ownership.md)). An application callback reached from the view's layout of its document runs inside the update walk, and may change the tree.
  - `Propagate` drops the document and raises the exception again: the test programs set it (`Test_Support.Start_Suite`), as do applications a failure should stop.
  - A pass whose work passes the document's budget raises `Work_Exhausted` ([work budget](#work-budget)), which fails the document as any exception does.
  - An exception raised by the asset or resource callback is the application's: it propagates under either policy, after the document is dropped. `Storage_Error` from a callback counts as the document's (its depth left the callback no stack).
  - A stack overflow mostly arrives as `Program_Error` ("finalize/adjust raised exception"), from the finalization it left no room for. One inside C code the view calls (FreeType through SDL_ttf, plutosvg, SDL_image) is, on Linux x86-64, also turned into `Storage_Error` and contained, but that library may be left inconsistent, a call cut short. The engine has no portable way to know the stack left, so it does not check headroom before calling into C.
  - What a dropped document held is freed, but for what a container left busy holds: a busy map's nodes leak (the kept measurements, svg drawings, generated nodes, image index, details), a vector gives its elements back (the image cache's owned images among them). The view never retries a failed document by itself; the browser cancels what a failed page still fetches, so only the reader's own Reload or Back reads it again.
  - What stays fatal: on macOS (arm64) any stack overflow, the document's included ([build](build.md#stack-checking)); an overflow or exception outside the view (another widget, the application, `Adi.App.Run` has no handler); one in the view's mouse handlers; a boundary entered with too little stack for the failure document; a busy container outside the view, should the deepest frames have held a reference into one (none is known: views made after an overflow lay out).

- **Selection**
  - `procedure Select_All (H : Html_View_Handle);`, `function Selected_Text (H : Html_View_Handle) return String;`, and with the keyboard on the focused view Ctrl+A and Ctrl+C (to the clipboard); every other key scrolls. The view is focusable from the start (`Set_Focusable`). The selected text is drawn over the view's `::selected` background, as tall as its line or, where that is more, its font, which no sheet gives by default; with the pointer, a press sets where it starts, a drag further than 4 pixels selects and activates no link or summary, Shift+press moves its end, and a press alone clears it. A double click, or a long press of a finger, selects the word (within one text node, by the text widgets' rule) and a triple click the block's text; each click still activates a link or summary, the long press does not. Dragged above or below a view that scrolls, it scrolls, faster further out. A finger dragged scrolls. While selecting, `:hover` rules keep what they matched when it started.
  - It outlives a new layout (a resize, a `details` opened) and ends when the document is read again or replaced. Both calls raise `Document_Busy` while the view works on its document.
  - The text is what the last layout shows, in document order, as HTML's `innerText` gives it: collapsed white space is one space, at the end of a wrapped line too; a `br`, a preserved newline and a table row are a line feed; blocks are on lines of their own, a blank line around a `p`; cells are parted by a tab; none of these at the start or the end, but for the tab of an empty first cell. Left out: generated content, list markers, a `details` summary the page does not write, alt texts, SVG text, and what is hidden or has `opacity: 0`.

- **Content scale**
  - `procedure Set_Content_Scale (Self : in out Html_View; Scale : Pixel_Type);`
  - `function Get_Content_Scale (Self : Html_View) return Pixel_Type;`
  - Scale multiplies `px` and `dip`. `em` and `rem` follow the scaled font sizes, so text, margins and padding scale once at any depth.
  - Scale does not multiply `%`, the viewport units or `pix`.
  - `rem` remains scoped to the `Html_View` document's html element, not to global parser state.

## Internal Model

### Units
`Adi.Widget.Html_View`'s body holds layout, emission and the widget API; its private children hold the rest:
- `Markup`: HTML source text without a view (tags, attributes, character references, doctype mode, attribute microsyntaxes, SVG foreign-content tables and start tags) and shared string helpers.
- `Parser`: the document tree, inline svg content in it as foreign content, its details elements, its sheets gathered and loaded.
- `Sheets`: sheets read into rules under the media queries that hold; texts from the resource callback.
- `Cascade`: user-agent defaults, selector matching, each element's cascade, resolved styles, `::before`/`::after` nodes.
- `Customs`: custom-property sets and `var()` settling; rules merged by origin.
- `Hints`: presentational and direction hints.
- `SVG`: SVG presentation attributes as hints, inline svgs written from their nodes and cascade for plutosvg.
- `Images`: the image cache, derived images (inline SVG, mask silhouettes), list marker images.
- `Metrics`: lengths and font sizes in device pixels, text and line measurement (the sizes of short texts kept by the document, by face, until the fonts change: `Max_Kept_Measure_Bytes`, `Max_Kept_Measures`, [limits](limits.md); a document dropped for a failure takes them with it), timings.
- `Bidi_Prep`: node directionality, whether bidi reordering is needed, levels of a standalone text.
- `Selection`: what of the document is selected, and its text read from the runs the last layout recorded.
- `Layout_Types`: the records, vectors and heap arrays layout keeps its state in.
- `Layout_Boxes`: lengths, box edges and widths, replaced elements' used sizes, element styles and list item numbers as one layout resolves them, reading its context.
- `Replaced`: what an img or svg is laid out as: its picture and natural size, or the box HTML renders for an img without its image.
- `Lines`: the line being filled and its boxes, where lines start, end and break, and what is laid out on them.
- `Bidi_Levels`: a block's inline content read for the bidi algorithm before its lines are laid out, and the levels kept for them.
- `Layout_Positioned`: absolutely positioned elements queued and laid out after the flow, clips and relative offsets applied, the items put in painting order (stacking contexts, stack levels, floats).
- `Layout_Table`: tables' rows, captions and cells collected, columns and rows sized, cells stretched to their rows, collapsed borders chosen and drawn.
- `Layout_Flex`: flex items sized and gathered into lines for the flex solver, and lines sized across.
- `Layout_Grid`: grid tracks sized and items placed in their cells for the grid solver.
- `Layout_Items`: a container's in-flow children as items, each laid out in a flow of its own and measured by trial layouts kept between layouts.
- `Layout_Blocks`: each element opened as a block, an inline box or an atomic inline, its content laid out, and the element closed.

### Declared Refresh (`Adi.HTML_Refresh`)
- `Adi.HTML_Refresh.Parse (Content) return Refresh` reads a `<meta http-equiv="refresh">` content as HTML's shared declarative refresh steps do: white space, a delay of digits (or a point) whose fraction and further digits and points are ignored, then optionally `;` or `,` and white space, then optionally `url`, white space, `=` and white space (any case), then the URL, quoted or not; a quote ends it at its match, and an `url` only partly there leaves the remainder as the URL. Junk after the delay, or no digit or point first, is no refresh. The URL drops tabs, line breaks and trailing white space; it is not resolved, and `""` is a reload. The delay saturates at `Natural'Last`.
- `Is_Refresh (Http_Equiv)`: `refresh`, ASCII case-insensitively.
- The view reports the first refresh whose content parses (`Get_Refresh`), from any `meta` outside `template`; one in an `svg` ends its foreign content, and one in an integration point is HTML, so both count. Attributes are matched by whole name, the first of duplicates counting.

### Parse Tree
- The document is HTML's tree: node 1 is the html element, holding head and then body, made whether the tags are written or not. White space before the body is dropped. A later `html` or `body` start tag, anywhere, gives its element the attributes it lacks; what follows `</body>` and `</html>` is the body's. How the rest is built is under [Parser Recovery Rules](#parser-recovery-rules).
- The nodes read are numbered in document order, a parent before its children, which the view's units rely on: once the source is read, a document with nodes placed before others or moved is numbered again in one pass. The summaries the view makes come after them.
- Parse source into a small normalized tree:
  - Node kinds: `Element_Node`, `Text_Node`.
  - Element stores: tag kind, filtered attributes, inline style text, children, and its namespace (HTML or SVG).
- Tag names are ASCII case-insensitive (`DIV`, `Div`, `div` are equivalent).
- `script`, `style` and `title` make no node: a sheet's text is read, the others' dropped, and nothing runs. As scripting is off, `noscript` content is ordinary markup, parsed and shown.
- Hidden among the tag defaults: `head`, `area`, `base`, `basefont`, `datalist`, `iframe`, `link`, `meta`, `noembed`, `noframes`, `param` and `template`. `listing`, `plaintext` and `xmp` lay out as `pre`.

### Layout Boxes
- Convert parse tree into layout boxes/runs:
  - Block box list for block tags.
  - Inline run sequence for text-level content.
  - Atomic inline items for `img`, inline `svg`, inline `code` segments, and elements of an atomic inline display.
- `br` is an element, which rules match and siblings count. Unless its `display` is `none` or `contents` it is a forced line break in the active inline context, whatever else its style: its font and `line-height` can raise the line it ends, and `clear` puts what follows below the floats. Its `clear` attribute is not read.
- `display: contents` makes no box: the element's children are laid out in its place, inheriting from it.
- `hr` creates a dedicated block separator box.

## Flow and Layout Rules

### Block Flow
- Parent block content is laid out top-to-bottom.
- A block fills its container's content width less its margins, unless `width`, `min-width` or `max-width` set it. Sizes are of the box `box-sizing` names (Box Sizing, below). With a set width, leftover space goes to `auto` margins: both centre the block, `margin-left: auto` alone pushes it right. Percentage widths are of the container's content width.
- `height`, `min-height` and `max-height` set a block's height; content that does not fit overflows. The automatic height comes first, then `min-height` and `max-height` (CSS 2.1 10.6.3, 10.7). It holds the last child's bottom margin where that margin cannot collapse with the block's own (8.3.1): under a declared height, in a block holding a formatting context of its own, in an item, or above bottom padding or border. Otherwise the margin collapses through, unless the limits change the height: that keeps it inside, as Chromium does. A percentage height is of the nearest block with a declared height, and `auto` where there is none. html's is of the view's content height, the initial containing block's (CSS 2.1 10.1), and body's of html's, auto when html has none; a percentage height inside body is definite when body's height is (`html, body { height: 100% }`). A flex or grid container lays its items out in that declared height; a min-height alone grows the container without stretching them.
- `hr` takes `width`, its limits, horizontal and `auto` margins, and `height`, as a block does.

### Box Sizing
- `box-sizing` (CSS Sizing 3, 3.3): `content-box`, the initial value, or `border-box`; not inherited, and `inherit` takes the parent's (html's, the initial value). `width`, `height`, `min-width`, `max-width`, `min-height`, `max-height` and `flex-basis` size the content box under `content-box`, the padding and border coming on top, and the border box under `border-box`, which leaves the content what the padding and border do not take. So in flow, as floats, atomic inlines, absolutely positioned boxes (the insets' equations size the border box either way), flex and grid items and containers, tables and cells (`width` and `height` attributes are those properties), `hr`, html and body; a percentage is of the containing block, then sizes the named box. A content box is no less than nothing, so no box is narrower or shorter than its padding and border: not by a size or a limit, the insets' equations, the room a grid cell or a stretch gives, nor a flex item's hypothetical or flexed size (CSS Flexbox 9.2, 9.7). A `table` is `border-box` by default. A cell's percentage `width` sizes its border box whatever its `box-sizing`, and in quirks mode so does its `height`, as Chromium has them; a cell's border, where borders collapse, is the half of each line beside it its box holds.
- Widgets are not documents: a widget's sizes are its border box. A widget stylesheet takes `box-sizing: border-box` without a report, setting nothing, and refuses the other values ([css_styling.md](css_styling.md#widgets-and-the-html-view)).
- A replaced box (`img`, `svg`) is sized by its content box under `content-box` and its border box under `border-box`, its picture drawn in the content box (Images, below).
- Not done: a `table` whose borders collapse, under `content-box`, takes no part of its collapsed border into its width, where Chromium adds half of it (a `width: 300px` table with a 6px border is 306 wide there, 300 here).

### Tables
- `table` is a block whose content is its `caption`s, laid out above, and its rows: `tr` directly or in `thead`, `tbody` and `tfoot`, in document order. Other content directly in a table is ignored.
- An element with `display: table` or `inline-table` and no width is as wide as its content within its line, and `auto` margins centre it; `table` has it by default. A child with `display: table-caption` widens it to the caption's narrowest, not its widest, and wraps to its width; so too where it is a flex or grid item, whose sizes are its table's. Table markup displayed otherwise keeps its cell grid and sizes as that display does. `inline-table` is an atomic inline (see Atomic Inlines), as wide as its content within its line; `table-caption` is laid out as a block.
- Cells (`td`, `th`) sit on a grid by `colspan` and `rowspan` (`rowspan="0"` spans the remaining rows); a span stops at a column another cell holds. Spans, columns, rows and grid cells are capped (`Max_Table_*`, see [limits](limits.md)): rows past the cap are not laid out, and a long table has fewer columns. A start tag closes the open cell, row or row group it cannot sit in, so end tags may be left out; an implied `</li>` does not reach through a table.
- Columns are as wide as their cells' max-content widths when the table has room. Without it, each starts at its min-content width and grows toward what it wants as far as room goes: columns of a declared length first, then those of a percentage of the table, then the rest, each group sharing by what it still wants. A cell's declared `width` (or `width` attribute) sets its column's; a length is a minimum too, a percentage not. Room left over goes to columns without one. A spanning cell spreads what its columns lack over them.
- A table without a width is as wide as its content within the room it has, and no narrower than a caption's min-content width, so `margin: auto` centres it; with one, its columns share it.
- No element displayed as a table is narrower than its content's minimum, its columns' min-content widths with their spacing, its captions' and its own insets (CSS 2.1 17.5.2.2, CSS Tables 3 3.9.3): not by `width`, a percentage, `max-width`, the insets of an absolutely positioned box, or the size a flex or grid container gives an item. In flow, as a float, an atomic inline or positioned, it is placed by that used width.
- Rows are as tall as their tallest cell, a declared row or cell `height` at least; a spanning cell grows its last row. Each cell stretches to its rows and places its content by its `vertical-align`: `middle` by default, which row groups and rows directly in a table have, a row in a group taking its group's and a cell its row's; `top`, or `bottom`. Cells have no margins; captions keep theirs.
- A table's `height` or `min-height` past its rows' goes to them, as browsers do; its captions are outside it. A row group's `height` is met first, by its own rows alone; then the table's, by all of them. Each time percentage rows grow toward their heights first; what is left goes to the rows of no declared height in proportion to theirs (evenly when they are all empty), and only without any to those of a declared one. A cell's height, unless it spans rows, is its row's. A row's or a cell's percentage, and that of what a cell of a percentage height holds, is of the row group's height, else of the table's, less spacing, and auto without one; a group's own, of the table's, as far as there is room. A table is no shorter than its content, whatever its `height` and `max-height`.
- A row's background is drawn beneath its cells. `border-spacing` (CSS 2.1 17.6.1: one or two lengths, across and down; inherited, but a `table` takes none from around it; none without a rule or `cellspacing`) spaces cells from each other and the table's edge. A span covers the spacing inside it, and a cell's percentage width is of the table's width less its spacing. A table without cells has none. Columns no cell starts or ends between have none between them (CSS Tables 3 3.3.2). `cellspacing`, `cellpadding`, `border`, `bgcolor`, `align` and `valign` are presentational attributes.
- `border-collapse: collapse` (inherited; CSS 2.1 17.6.2): an element displayed as a table has no padding, and cells no spacing. Each segment of the grid's lines, between two grid cells or at the grid's edge, takes one border among those meeting there, by 17.6.2.1: `hidden` suppresses it, `none` loses, then the wider, then by style (`double`, `solid`, `dashed`, `dotted`, `ridge`, `groove`; `inset` counts and draws as `ridge`, `outset` as `groove`, 17.6.3), then a cell's over a row's, a row group's and the table's, and of two cells the one at the left (in rtl the right) or the top. A cell is inset by half the widest border on each of its sides. The table holds, inside its width and height, half its first row's start and end borders and half the widest of its top and bottom lines; a wider border in a later row spills past its box, and past its end edge counts in what the document reaches. Percentages of the table are of the width its grid gets. The table draws each run of equal segments once, centred on its line, over its cells; cells and the table's box draw no border of their own. A table of no cells draws its own border around where its grid would be. The grid is read row by row as runs of columns one cell holds, so a span costs one segment, and the work counts toward the layout's budget. A `table` displayed otherwise keeps its own border and padding apart from its cells' collapsed grid; any other element displayed as a table only loses its padding.
- Not supported: the other table displays (`table-row`, `table-cell` and the rest), `col` and `colgroup` (and their borders under collapse), fixed table layout, row group backgrounds, rows growing to a height a flex or grid container gives their table (a stretched flex item, `flex: 1` in a column, a stretched grid item), a flex or grid item's `height` without its captions or less than its rows, percentage heights inside a cell of no height of its own, cells or text outside a `tr` (no row is implied for them), and, under collapse, `empty-cells`, a caption outside the table's border, row borders of a table of no cells, and corner joins of borders of different styles (a horizontal run reaches over half the widest vertical line at its ends). A caption's margins count in a table's minimum width.

### Positioning
- `position: relative` lays an element out where it would be, then moves it, and all it holds, by `left` or else `right`, and `top` or else `bottom`. The flow around it does not move. A percentage `top` or `bottom` is of a declared containing height, else zero.
- `position: absolute` takes an element out of the flow. Its containing block is the padding box of the nearest positioned block ancestor, else the view's content area. Insets place it; an auto one leaves it where the flow would have put it. Its width is `width`, else what `left` and `right` leave, else its content's, within the room it has. Its height is `height`, else what `top` and `bottom` leave, else its content's; never less than its padding and border, as in flow (CSS 2.1 10.6.4). Between two set insets `auto` margins share what the box leaves, so `inset: 0; margin: auto` centres it; across, the start one is zero when that is negative (CSS 2.1 10.3.7). A height `height` or the insets determine, and the width, are definite for its content (CSS Position 3 4.1): a flex or grid container aligns its items within them (Flexbox 9.4, 9.8), and its children's percentage heights resolve against them. `inset` sets all four insets, one to four values as `margin` takes them (CSS Position 3 3.1).
- Absolute elements are laid out after the flow. An absolute child of a flex or grid container is not one of its items. Where its insets leave its place to the flow, one of a flex container is aligned in the container's content box by `justify-content` and `align-self`, as its only item would be, `stretch` as `flex-start` (CSS Flexbox 4.1); one of a grid starts at the content box's corner.
- `position: fixed` is placed as absolute against the view's content area and scrolls with the document. `sticky` is laid out as `static`.
- A relatively positioned inline element is not a containing block.

### Painting order and `z-index`
- Items paint in CSS 2.1 Appendix E order (9.9). A stacking context is the document, and an element with a `z-index` other than `auto` where it applies (a positioned box, or a flex or grid item, positioned or not: CSS Flexbox 4.3, CSS Grid 9.5), one with `position: fixed` or `sticky` (CSS Positioned Layout 3), one with an `opacity` below 1 (CSS Color 4) and one with a `mask-image` (CSS Masking 1). `z-index` is `auto` or an integer, or a `calc()`, `min()`, `max()` or `clamp()` of numbers, rounded to the nearest (CSS Values 4 10.9); it saturates past 32 bits. On any other box it is ignored.
- Within a context: its own box's background and border (and mask), every line's fragment of them for an inline box; its descendant contexts of negative level, lowest first; its in-flow content, the floats after the rest of it; its positioned descendants of level `auto` or `0` in tree order, each `auto` one painting its own content and then its positioned descendants in turn, a context of level 0 painting whole; its descendant contexts of positive level, lowest first. Equal levels keep tree order: a `::before` just after its element, an `::after` after its element's last descendant, a flex or grid container's items in order-modified document order (CSS Flexbox 5.4), though they are laid out in document order. A fragment of an inline box kept while a positioned element inside it is open paints with that box, not with the element. What a context holds never interleaves with what is outside it.
- Painting order is item order; a clip, a relative offset or an opacity stays with its items wherever they go. Hit testing follows it: of the links under the pointer, the one painted last takes the click.
- Not done: a box painted over a link takes no click itself (there is no `pointer-events`), so a link beneath a covering box without a link still answers; the in-flow blocks' backgrounds of a context do not paint before all its inline content (each block paints with its content, in tree order); a flex item of level `auto` does not paint atomically as an inline-block; `isolation`, `transform`, `filter`, `mix-blend-mode`, `will-change` and `contain` are not read, so make no context.

### `::before` and `::after`
- `mask-image: url(...)` paints an element's background color through the image's alpha, as icons are drawn: the image, at `mask-size` (`auto`, `contain`, `cover`, or one or two lengths, a missing or `auto` one keeping its ratio) and placed by `mask-position` (`object-position`'s values, `0% 0%` at first) in the padding box, takes the color; the box paints none of its own. One not loaded yet paints nothing. Its silhouette is made within `Adi.Image`'s SVG caps and stretched (`Max_Mask_Extent`, `Max_Mask_Pixels`, [limits](limits.md)). The mask applies to the background alone, not to the element's content; `mask-repeat`, the `mask` shorthand and the `-webkit-` names are not read.
- A `::before` or `::after` whose `content` is one or more strings is a box of its element's, first or last among its children: inline unless its rules say otherwise, inheriting from the element, and laid out as any child is, so `display`, `float` and `clear` apply. Strings join, their escapes decoded to UTF-8; `content: ""` is an empty box, which is how a `clear` written on one takes effect.
- `content: none` or `normal`, or no `content`, makes no box. Selectors do not see the boxes: `:first-child` and the sibling combinators read the document's own elements.
- Not supported: `attr()`, counters, quotes and `url()` in `content` (the declaration is dropped), and other pseudo-elements.

### Floats
- `float: left` or `right` (`inline-start`, `inline-end`) takes an element out of the flow. It is `width` wide, else as wide as its content within its containing block, and goes at that block's edge: beside the floats before it, no higher than any of them, lower where it does not fit. Met with content already on the line, it goes below the line.
- The lines beside a float are shortened; block boxes are not, so a block's background runs beneath it. A line whose first word or image is wider than the room the floats leave starts lower, where it fits, else below them. Floats paint above the in-flow blocks around them and beneath positioned boxes (Painting order); one inside an atomic inline paints with it.
- `clear: left`, `right` or `both` puts a block, or a float, below the floats on those sides.
- A block that lays out its own floats grows to hold them, and keeps beside the floats around it, lower down when it is too wide for the room there: the root, a block whose `overflow` is `hidden`, `scroll` or `auto`, `display: flex`, `grid` or `table`, and an atomic inline. A flex or grid item does not float.
- Not supported: a float beside content already on its line, margins collapsing through floats, `shape-outside`.

### Line Height
- CSS 2.1 10.8.1: a `line-height` other than the font's ascent and descent together is split, half above and half below them, to a whole pixel above as Chromium has it; a smaller one takes from both sides, so lines overlap. A line box reaches as far above and below its baseline as the furthest of the block's strut, each inline element with content on the line or empty on it, each text, and each image and atomic inline.
- A text's item, its link's hit area and an inline element's box are its font's ascent and descent, wherever its line height puts them.
- A preserved newline takes the line height of the element it is in, a `br` its own. An `hr` is a block without lines.
- Quirks and limited-quirks mode: no strut, an inline element without border or padding at its sides counts by its text alone, and a `br` counts alone on its line only (Quirks Mode Standard 3.3 and 3.4).

### Vertical Alignment
- `vertical-align` on inline content, images and atomic inlines: `baseline`; `sub` and `super` lower the baseline by 0.3 and raise it by 0.5 of the run's font size; `text-top` and `text-bottom` align with the enclosing block's font; `middle` puts the run's middle half an x-height above the baseline; `top` and `bottom` align with the line's edges, and one taller than the line grows it away from that edge. What is aligned of a text is its line height's box. A run off the baseline grows its line. Lengths and percentages are not supported.
- `sub` and `sup` default to `vertical-align: sub` and `super`; their smaller size is the stylesheet's.
- A block's own `vertical-align` does not reach its text: CSS does not inherit it.

### Overflow
- A block whose `overflow-x` or `overflow-y` is not `visible` clips its content to its padding box on that axis: each item inside it carries the clip, and links are cut to it, so what is hidden takes no clicks. Nested clips meet. `scroll` and `auto` clip as `hidden` does; there are no scrollbars inside a document. What a block clips adds nothing to the document's height or scroll extent past the clip (CSS Overflow 3, section 2.2).
- The axes compute together (CSS Overflow 3, 3.1): when one is `hidden`, `scroll` or `auto`, `visible` on the other computes to `auto` and `clip` to `hidden`, so `overflow-y: auto` alone clips both axes. `clip` is no scroll container and starts no block formatting context.
- The html element's overflow goes to the viewport, and while it is `visible` on both axes, body's does (CSS Overflow 3, 3.3): the element it came from is visible. Otherwise body keeps its own, clipping its content and holding its floats and its children's margins as any block does. What overflows a visible `html` or `body` scrolls the view. The view is the viewport: it never scrolls across, and scrolls down as the widget's own `overflow-y` says.
- An absolutely positioned element is clipped by the blocks that clip at or around its containing block, and by no others, as in CSS.

### Visibility and Opacity
- `visibility: hidden` or `collapse` draws nothing of an element and keeps its space; it is inherited, so a descendant with `visibility: visible` is drawn. A hidden link takes no click.
- `opacity` multiplies down the tree. An element at opacity 0 is drawn as hidden; between 0 and 1 each background, border, text run and image is drawn at its own product, not composited as a group. An element with an opacity below 1 is a stacking context (Painting order).
- The widget's own `opacity` and `visibility` are not the document's to inherit.

### Inline Boxes
- An inline element's horizontal margin, border and padding take room on the line before and after its content.
- A background or border draws a box on each line's fragment of the element: as tall as its font plus vertical padding and border, around its text, overlapping the lines around it; its padding and border do not change the line's height. Side edges and corner rounding are on the first and last fragments only.
- A space before the element is outside its box. When the element's first word wraps, its start edge goes with it.
- Inside a link, an inline element's padding and border are in the link's hit area, drawn or not; a block's whole box is, the link's own when it is one.
- A block inside an inline element splits it: the block's lines are not in the box, and the box's start and end edges sit on lines of their own before and after the block, as in CSS. An unknown tag is inline, so a box style on one wrapping blocks does this.
- While a flex or grid item, a float, an absolutely positioned box or a table cell is measured for its min- or max-content width, percentage sizes count as `auto` and `auto` margins as zero; a block with a fixed width counts at that width, capped by `max-width`; one of `auto` width counts as its content, at least its `min-width` and at most its `max-width`, content reaching past it not counted (CSS Sizing 3 5.2).
- The html element is the root box, in the view's content box, the initial containing block: a block whatever its `display` (`inline` and `inline-block` are `block`, `inline-flex` `flex`, `contents` `block`; CSS Display 3, 2.5 and 2.7), holding a block formatting context of its own. body is a block box in it like any other: its margins collapse with its first and last child's, not through html.
- Vertical margins/padding/border participate via existing style resolution.
- Block elements emit panel items with the resolved element style, so block
  `background-color`/`border*` visuals are rendered.
- A block's content is inset by its padding and its drawn border: a side whose
  `border-style` is `none` or `hidden` has no border. Border widths resolve at
  the content scale, and the panel draws them at the width the content is
  inset by.

### Atomic Inlines
- An element other than `img`, `svg` and `hr` whose `display` is `inline-block`, `inline-flex`, `inline-grid` or `inline-table` is an atomic inline (CSS 2.1 9.2.2, CSS Display 3 2.1): one unbreakable box on its line, laid out inside as a block container, a flex, grid or table container in a flow of its own, which keeps its floats and is a block formatting context. A flex or grid item, a float and an absolutely positioned element are blockified instead.
- Width: the declared one, else shrink-to-fit, the room its line's block has less its margins kept between its min- and max-content widths, measured by the trial layouts that size floats and items (CSS 2.1 10.3.9); within `min-width` and `max-width`. Height: the declared one, else its content's (10.6.6); within `min-height` and `max-height`. Sizes are of the box `box-sizing` names; `auto` margins are zero. Its padding, border and margins take room on the line; vertical margins do not collapse and grow the line.
- Baseline (CSS 2.1 10.8.1, CSS Inline 3): an `inline-block`'s is its last line box's, else the bottom of its margin box, as it is when its `overflow` is not `visible`; an `inline-flex`, `inline-grid` or `inline-table` container's is its first one (its first item's, or its first cell's), else the bottom of its margin box. The last line box is the last of its flow, in its blocks and the flex, grid and table containers among them; floats, absolutely positioned elements and atomic inlines inside keep theirs.
- `vertical-align` places it as an image: on the baseline, `sub`, `super`, `text-top`, `text-bottom`, `middle`, or against the line's `top` or `bottom`. The line is as tall as its margin box needs.
- It takes part in `text-align`, in bidi reordering as U+FFFC (a neutral, as an image), in line breaking (a break before and after it, where the white space of the element holding it wraps and no GL, WJ or ZWJ character but U+00A0 is beside it; one that does not fit its line goes to the next whole), and in the min- and max-content widths of what holds it at its own outer width.
- Its background and border are its box's; `overflow` clips its content to its padding box. It paints as a whole (CSS 2.1 Appendix E): the floats inside it paint after the rest of its content, not above what follows it. In a link, its whole box is in the link's hit area. Positioned, it is the containing block of its absolutely positioned descendants.
- Not done: the content glued to it by a GL, WJ or ZWJ character does not move to the next line with it, nor it with the word before it, when they do not fit (each overflows instead); baseline alignment inside flex and grid containers; a table's baseline is its first cell's, not its first row's aligned one; percentage `left` and `top` of a relatively positioned one resolve against its own box's flow.

### Vertical Margin Collapsing
The renderer implements CSS-style vertical margin collapsing:

- **Adjacent siblings**: two adjacent block siblings' touching margins
  collapse to the largest positive of them plus the most negative, not
  the sum; a negative margin pulls a block up.
- **Collapse-through (parent ↔ first/last child)**: when a parent has no
  top padding/border, its top margin collapses with the first child's top
  margin and propagates outward; same for bottom. This makes transparent
  wrappers like `<center>`, `<div>` (no padding), and `<section>` rhythm
  the same way as inline-level structural HTML.
- **Stoppers**: any of the following commits a pending margin and
  prevents collapse-through past it:
  - Top/bottom padding or border on the block.
  - Inline content (text run, `<img>`, `<svg>`).
  - `<br>` and rendered newlines inside `white-space: pre`, `pre-wrap`,
    or `pre-line`.
  - `<hr>` (rendered as a replaced block; participates in collapsing on
    both sides but does not allow collapse through itself).
- **Formatting contexts**: a block that holds a block formatting context
  of its own (CSS 2.1 9.4.1: `overflow` other than `visible` and `clip`,
  `display: flow-root`, a table, a flex or grid container) keeps its
  children's margins inside it, as floats, inline-blocks, absolutely
  positioned boxes and flex and grid items do; its own margins collapse
  with those outside it. `flow-root` holds its floats as the others do.
  The root, html, holds one: `body`'s margins collapse with its first
  and last child's, and stay inside html.
- **Whitespace-only text nodes** between block boundaries (the indentation
  in pretty-printed HTML) are not committing events: they leave the
  pending margin alone so collapse-through survives source formatting.

### Flex Layout
- `display: flex` and `inline-flex` lay out an element's children as flex items through `Adi.Layout_Util` (`Make_Flex_Child_Info`, `Compute_Flex_Layout`), the solver `Adi.Widget` containers use. A `flex` container is sized as any block; an `inline-flex` one is an atomic inline (see Atomic Inlines).
- A container's first baseline is that of its item first in order-modified document order (by `order`, then the document), its last that of its item last (CSS Flexbox 8.5); an item without a line box has one at the bottom of its border box. Items are still placed in document order, and baseline alignment of items is not done (`baseline` aligns as `flex-start`).
- Items: each element child, blockified whatever its tag, and each run of text between them (an anonymous item). Whitespace-only runs and `display: none` children are not items; a `display: contents` child is none either, its children are, a run of its text taking its style. Its own children resolve as the container's would.
- An item lays out in a flow of its own: its margins do not collapse with its parent's or its children's. The container's own margins collapse with its siblings as a block's do.
- Item sizes, `flex-basis` among them, are of the box `box-sizing` names. The flex base and preferred width come from the declared `width` or the max-content width; the automatic minimum from the min-content width, no more than the item's maximum (CSS Flexbox 4.5). Both are measured by laying the item out at zero and at unbounded width. In a column, an item that may shrink below its declared height is measured for its content's, which it does not shrink past, but an `hr` or a replaced element keeps the height it declares; a height flexed away from the declared one is the definite one for its content (9.8). Heights are measured at the width each item is given, once the line has given out the widths (CSS Flexbox 9.4 step 7). A measurement stands only for one of the same item made at the same width, against the same percentage base and in the same definite height (what its content's percentage heights are of). Measurements are kept from one layout to the next while the document, its styles, fonts, size, scale and what is hovered stay as they were; one holding an image not loaded yet goes once it loads; at most `Max_Kept_Trials` are kept. Inside a measurement, a flex or grid item, a float or a table cell measured at the width it is placed at is not laid out again: its measurement stands for it, unless laying it out moved the list numbering around it. Each node laid out, a measurement's among them, is charged to the document's work budget, a text node more by its length, and so are the float queries' steps ([work budget](#work-budget)).
- In a column that wraps, an item without a width is as wide as its content, within the container, until its line has a width to stretch it to.
- Without a declared height, lines are laid out in at least the content height `min-height` gives, so `align-items` and `justify-content` place items in it.
- An item's percentage margins, padding and sizes resolve against the container's content width. While the container is itself measured for a min- or max-content width they count as zero, and a percentage width as `auto`.
- A replaced item (`img`, `svg`) fills the box the container gives it, its margins placing it like any item's; its min- and max-content widths are Images' sizes without a containing block, worked out without laying it out. One with a ratio and neither a natural nor a declared size asks for the room the container's width leaves its margins, as Chromium's flex items do; in a grid no more than the default object width. In a grid it is its own size at its area's start, as `normal` alignment places a replaced box (CSS Grid 6.2). Not done: `align-self`, `justify-self` and `place-items` other than that are not read for it (a `stretch` or `center` places it as `normal`); auto grid tracks are not stretched over the free space, so such an item in one is the default object's width where Chromium shares the room out.
- Container: `flex-direction`, `flex-wrap`, `justify-content`, `align-items`, `align-content`, `gap`/`row-gap`/`column-gap`. Item: `flex-grow`, `flex-shrink`, `flex-basis`, `align-self`, `min-*`/`max-*`, margins.
- A container without a declared `height` is as tall as its lines. A percentage `height` on an item resolves only against a container with a declared height.
- As in `Adi.Widget`: `order` keeps document order, and `baseline` aligns as `flex-start`. `auto` margins take the free space (CSS Flexbox 8.1); on grid items they count as zero.

### Grid Layout
- `display: grid` and `inline-grid` place an element's children through `Adi.Layout_Util.Compute_Grid_Layout`, the solver `Adi.Widget.Box` grids use. Items, their own flows, margins and measurement work as for flex. Percentage margins and padding resolve against the container's width; percentage `width`, `min-width` and `max-width` against the item's cell, and count as `auto` while the columns are sized. `inline-grid` is an atomic inline (see Atomic Inlines). A grid's first baseline is that of the item first in grid order (order-modified document order) among those in its first row, its last that of the item last among those in its last row (CSS Grid 10.6).
- Container: `grid-template-columns` (track list of `auto`, `fr`, `px`, `em`, `rem`, `min-content`, `max-content`, `minmax()`, with `[line names]`; `repeat(N, track list)`; or a column count), `grid-template-rows` (a row count and its line names), `grid-template` (rows / columns), `grid-template-areas`, `gap`/`row-gap`/`column-gap`. Track lengths, `minmax()` minimums among them, take the view's content scale; `em` tracks are of the container's font and `rem` tracks of the document's root font. A `min-content` column holds its items' min-content contributions: a definite width, else the narrowest content, within `min-width` and `max-width`. Item: `grid-area`, `grid-column`, `grid-row` and their longhands, each line a number, a name, a name and a number, or a span of either, resolved against the template's line names and the areas' `-start` and `-end` lines (CSS Grid 8.3; a column past the explicit grid is held to the last, Adi making no implicit columns; names bounded by `Adi.Grid_Lines`' limits) (a row line, span or declared row count past `Max_Grid_Row_Line` is read as it, a span whose rows past its first would take a grid past `Max_Grid_Row_Spans` as one, and columns past `Max_Grid_Columns` as it, see [limits](limits.md)), margins, `width`, `height`, `min-*`/`max-*`.
- An item fills its cell less its margins, or keeps a declared width or height from the cell's start.
- `fr` and counted columns share the width the container has left; an `auto` column takes its widest item's max-content width, capped at the container. Rows are as tall as their content; with a declared container `height`, rows share what is left equally.
- Measured for its min- or max-content width, every column holds its content and `fr` columns grow to one shared fraction.
- Items are placed as `Adi.Widget.Box` grids place them; see Grid in `docs/css_styling.md`.

### Inline Flow
- Inline content is line-wrapped by available width (similar to text widgets).
- Wrapping opportunities:
  - At collapsible whitespace boundaries.
  - Between CJK ideographs, kana and hangul (`Adi.Line_Breaks`), never before closing punctuation (`、。，）」` and the like), small kana or `ー`, nor after opening punctuation; a word holding them is cut at the last break that fits its line.
  - Between runs with different styles.
  - Around atomic inline objects (`img`, `svg`, elements of an atomic inline display, `code` chunks when split is allowed by text wrapping): before and after each, where the white space of the element holding it wraps, unless the character beside it is of UAX #14 class GL, WJ or ZWJ other than U+00A0, a no-break space beside it still allowing one (CSS Text 3, 5.1).
- A line breaks at an opportunity unless the word after it fits together with all that is glued to it up to the next one (CSS Text 3, section 5): `nowrap` text, inline elements and generated content with no space between them, and their edges; content out of flow is passed over. What fits no line still starts one there. Content reaching past its line's end by less than a sixty-fourth of a pixel, the rounding of a width measured from another origin as shrink-to-fit widths are, fits.
- `br` always terminates current line and starts next line.

### Whitespace Normalization
- Outside `code`, consecutive ASCII whitespace collapses to a single space.
- Leading/trailing collapsible whitespace around block boundaries is trimmed.
- Newline characters in source are treated as collapsible whitespace.
- A collapsed space is measured and drawn in the style of the text it was written in, not of the text it comes before (CSS Text 3 4.1.1).
- Inside `code`, whitespace is preserved (subject to clipping/wrapping policy below).

### `code` Behavior
- Render with monospace family if configured; otherwise fallback to current resolved family.
- Default tag style may include subtle background + small horizontal padding.
- Wrapping:
  - Wraps at normal whitespace boundaries.

### Lists (`ul`/`ol`/`li`)
- An `li` is a block with a marker. One of another `display` (`flex`, `flow-root`, `inline-block`, ...) is no list item and has none; `display: block` still has one, the default `list-item` not being told from it.
- Marker rules are style-driven from `list-style*` properties:
  - `list-style-type`: `disc`, `circle`, `square`, `decimal`, `none`, or quoted custom marker text.
  - `list-style-image`: `none` or callback-loaded `url(...)` marker asset.
  - `list-style-position`: `outside` and `inside`.
- Ordered lists count from `<ol start="N">`, and `<li value="N">` resets the count; both take any integer.
- An outside marker lies outside its item's border box, before its start edge
  (the right one in `rtl`), in the room the list's padding leaves: it takes no
  width, and `text-align` does not move it. Without that padding, which a
  default stylesheet gives, it is over what is there, or out of view. A float
  beside the item that moves its line in moves the marker in too, and paints
  over it; a line that goes below the float has its marker back at the item.
  The `overflow` of a block opening the item does not clip it, the item's own
  does.
- It sits on its item's first line, also when a block opens the item, whose
  line goes down to the marker's baseline; an item with no content shows it on
  its own line. An inside marker is inline content, so a block that opens the
  item starts below it.

### `center`
- Treated as block container with default `text-align: center` for descendant inline formatting context, and centres its descendants' narrower boxes (see Presentational attributes).

### `details` and `summary`
- Both are blocks. A `details` element shows its first `summary` child; while it is closed, nothing else of its content is laid out (whatever its style says, and its images are not asked for). With the `open` attribute it lays out all its children, other summaries included.
- A `details` element without a `summary` child is given one, as its first child, holding `Details`, while the document has room for it under `Max_Document_Nodes`; selectors see it like any other child, so it shifts `:first-child`, `+` and the like for the children written after it, as a browser's own summary does not.
- The shown summary, laid out as a block, has a marker as a list item does: a triangle pointing right while closed and down while open, inside its box as inline content, in its text colour. A `list-style-type` or `list-style-image` of its own rules replaces it (`list-style: none` removes it), and a `list-style-position` of its own places it; a summary of another `display` (`flex`, ...) has none.
- A click on the shown summary opens or closes its `details` element: on its box when it is laid out as a box (a block, a flex or grid container or item), on each line's fragment of it when it is laid out inline (`inline`), and on its box as an atomic inline (`inline-block` and the other atomic inline displays). `[open]` then matches as the state says, and the document is styled and laid out again. A link inside the summary is followed instead.
- The state is the view's, and lasts until the next `Set_HTML`: setting the document again, as a host does when its sheets arrive, starts every `details` element as its `open` attribute says.
- Summaries toggle by pointer only, as links activate: there is no keyboard focus or activation for either yet.

## Hyperlink (`a`) Semantics
- `<a>` is an inline style/run container.
- Default visual style (overrideable): link color + underline.
- Hit-testing:
  - Each laid-out link fragment stores rect + `href`.
  - Each fragment also names its `a` element, which `:hover` and `:active` select.
  - A shown summary's box, or its line fragments, are fragments without `href`, naming the summary: `:hover` and `:active` follow it as they follow a link, and a click toggles its `details` element. A link under the pointer wins over a summary's fragment.
  - Click dispatch calls `On_Link_Click (Href)` once per completed click.
- Links activate by pointer only.

## CSS and Cascade
- Style sources:
  1. Tag defaults (structural only: `display`, `white-space` for `pre`, `box-sizing` for `table`; in quirks mode, the table rule)
  2. Default stylesheet (if set via `Set_Default_Stylesheet`) — prepended before all document CSS
  - Presentational attributes, over the default stylesheet and under the document's sheets.
  3. CSS extracted from embedded `<style> ... </style>` blocks
  4. CSS extracted from `<link rel="stylesheet" href="...">` resources (via callback). One whose `media` does not match and cannot with another view size (`print`) is not asked for; the rest apply under their query, which a resize answers again.
  - `@import` rules opening a `<style>` or linked sheet are followed (`Adi.CSS_Imports`): each is asked of the same callback and its rules stand where the rule does, before the importing sheet's own, under its media query list (asked for or not as a link's `media` is). Only `@charset` and `@layer` statements may come before one; an `@import` after any other rule is dropped. `url(...)` and quoted forms are read; `layer` and `layer(...)` are ignored, as `@layer` blocks are; an import with `supports(...)` is followed only when its condition holds, as for `@supports` (below), a declaration alone standing for the condition. A reference in an imported sheet is resolved against the reference that named the sheet, so the callback gets references relative to the document, as for a link. An import whose media query list holds a brace, `;`, a quote, a backslash, a comment or `url(`, an import back into the sheets it is inside, one deeper than `Max_Import_Depth`, past `Max_Imports` or past `Max_Import_Bytes` ([limits](limits.md)) is not followed. The default stylesheet's imports are not followed.
  - Every `<style>`, linked and imported sheet is closed at its end, so it cannot reach into what follows it: an open comment, string, unquoted `url(`, escape, parentheses and brackets, a prelude without its block, and blocks are ended there. Comments and literals are read as the rule parser reads them (`Adi.CSS_Media.Literal_At`): a string ends at an unescaped line break. Braces inside literals, and a `}` closing nothing, become escapes (`\7b `, `\7d `), which nothing counts as a brace; a stray `}` still spoils the rule it starts. `<!--` and `-->` outside blocks become spaces, as CSS ignores them there. A `<link>` whose `media` holds a brace, `;`, a quote, a backslash, a comment or `url(` is not asked for, nor an `@import` with such a list.
  - Those escapes read back as braces in `content` strings and in quoted attribute-selector values (`[title="{x}"]` matches), which decode CSS escapes. `url(...)` and quoted font names do not decode escapes (`Adi.CSS_Parser`, shared with widgets), so `url("a{b}.png")` asks for `a\7b b\7d .png` and a font named with a brace is not found; before, such a sheet was split at the brace instead.
  - A sheet the callback answers with nothing yet (`""`) is left out; the host sets the document again once it arrives, and every sheet, imported ones included, takes its place in cascade order whatever order they arrived in.
  5. Inline `style` attributes
- What the document's CSS and the default stylesheet hold that Adi does not read is dropped without a log line: the CSS is written for browsers.
- `!important` declarations apply after every other rule and the `style` attribute, among themselves by specificity and order.
- Implemented precedence: `defaults < default stylesheet < presentational attributes < document rules < inline < document !important < inline !important < default stylesheet !important`. Origin comes before specificity, as in CSS, for custom properties too: a document rule wins over any default-sheet rule; within each sheet origin, rules apply by specificity and then by the order written. html and body are cascaded as any element, each once, with their own attributes.
- The default stylesheet is closed at its end as a document's sheets are, so what it leaves open cannot reach into them.
- `@media` blocks apply when their query holds for the view: its content box in CSS pixels, a screen with a fine pointer that hovers, in light mode, without reduced motion or scripting (`Adi.CSS_Media`). Width, height and their `min-`/`max-` and range forms, aspect ratio, orientation, resolution, `prefers-*`, `hover` and `pointer`, media types, `not`, `only`, `and`, `or` and lists are understood; an unknown feature makes its query false. A value is of its feature's type, or the query is false: a length in `px`, `em` or `rem` (of the initial 16px), or `0`; a resolution in `dppx`, `x`, `dpi` or `dpcm`, or `infinite`; a ratio `a / b` or a single number, neither negative; or a number. Numbers are CSS numbers, exponents included (`1e3px`). A negative length or resolution is valid and compares as it is (Media Queries 4, 2.4.3). Lengths and resolutions may be `calc()`, `min()`, `max()` or `clamp()` of their own units (`Adi.CSS_Calc`); a percentage, which a query has nothing to take of, makes its query false, a math function of numbers or ratios is not read, and a math function's parentheses count toward `Adi.CSS_Media.Max_Nesting` with the query's. A resize that changes any query's answer reloads the sheet. The answers depend on the queries and the viewport (its content box in CSS pixels and the content scale) alone: a build asks them again only for a viewport they were not answered for, and a new document or sheet answers afresh. `@supports` blocks apply when their condition holds (`Adi.CSS_Media.Supports`): a declaration in parentheses holds when the view's CSS parser keeps it in a rule (its property one the parser reads, with a value it reads, a CSS-wide keyword where it takes one, or a `var()`; any custom property; never `revert` or `revert-layer`, which are not implemented), `selector(...)` when its argument is one selector, not a list, that the view's selector grammar parses; `not`, `and`, `or` and parentheses combine them. Other functions (`font-tech()`, `font-format()`, ...) and other parenthesised text do not hold; a condition outside the grammar, or nesting parentheses past `Adi.CSS_Media.Max_Nesting`, does not hold at all. `@media` and `@supports` blocks nest in each other. `@layer` blocks apply as plain rules; `@font-face`, `@keyframes`, `@page` and other blocks, `@import` rules not followed (above), `@charset` and `@namespace` are dropped.
- Nesting (CSS Nesting 1): a rule's block may hold rules, `@media`, `@supports` and `@layer` blocks. A nested selector without `&` is relative to the rule, by a leading combinator or as a descendant; `&` is `:is()` of the rule's selector list, taking the specificity of its most specific selector, or the rule's one selector as written where it opens the nested selector. Declarations after a nested rule follow it in the cascade. A nested `@media` or `@supports` that holds gives the rule its declarations and rules, whose queries are re-evaluated on resize like the others; another nested at-rule is dropped. A rule in a style attribute is none of its declarations. `Adi.CSS_Parser.Max_Rule_Nesting`, `Max_Nested_Selector_Length` and `Max_Nesting_Bytes` bound the nesting ([limits](limits.md)).
- Selectors (`Adi.HTML_Selectors`): compounds of a type or `*`, `.class`, `#id` (CSS escapes decoded, so `.md\:block` names `md:block`), `[attr]`, `[attr=value]` and its `~=`, `|=`, `^=`, `$=` and `*=` forms, `:is()`, `:where()` and `:not()` over selector lists, `:has()` over relative selectors (`> img`, `+ p`, `~ li`, or a descendant; none holding another `:has()`), and the pseudo-classes `:hover`, `:active`, `:link`, `:visited` (never matches), `:first-child`, `:last-child`, `:dir(ltr)`, `:dir(rtl)` (see Direction; another argument matches nothing); joined by descendant, `>`, `+` and `~` combinators; ending, at most, in `::before` or `::after` (or `:before`, `:after`). Tag, class, id and attribute names match case-insensitively; attribute values match exactly, a quoted one's CSS escapes decoded (a backslash before a line break is no character). `[attr]` reads any attribute of the start tag, and one written without a value is present. A selector outside this grammar (another pseudo-element or pseudo-class) drops only itself, never the other selectors of its group; a group splits only at commas outside parentheses, brackets and quotes, so one written `:is(p, table)` drops whole. A selector past `Max_Selector_Length`, or nesting `:is()`, `:where()`, `:not()` and `:has()` past `Max_Nesting`, drops too ([limits](limits.md)).
- The document's element tree is HTML's: the html element, `:root`, holding head and body (Parse Tree).
- `:hover` and `:active` follow the link or shown summary under the pointer and press: that element and every element it is inside. Elements outside every link and summary never match them (`li:hover`, `div:hover` without a link). The layout is rebuilt on a change only when the sheet has such rules. The hovered link updates on pointer motion, not on scroll.
- `examples/assets/html/default.css` is a browser-like typographic default sheet for `Set_Default_Stylesheet`. Document CSS always overrides the default stylesheet.
- Inline style declarations are parsed once and cached by normalized declaration text.
- Document CSS and every inline `style` attribute go through `Adi.CSS_Parser.Rule_Sheet`, which keeps every rule as written (`Written_Selector`, `Written_Slots`) and interns none of them. The view cascades those rules itself and never asks for a part, a state or a `Widget_Style`, so the round trip a `Stylesheet` makes through the rule-set and style stores would leave a permanent entry per distinct rule block and per distinct inline style. A `Rule_Sheet` is an ordinary object: the document's dies with the view, an inline style's with the call that parsed it. A document's sheets keep `Adi.CSS_Parser.Max_Document_Rules` rules together, the default sheet's first ([limits](limits.md)); each rule's slots are held exact, end to end, in the sheet's pool and the view's.
- `:root` metadata is host-scoped inside the widget:
  - `:root` is the document's html element
  - html's font-size, by its rules and style attribute, defines the local `rem` base for that `Html_View`
  - parsing html-local CSS does not mutate window-level or global root-font state

### Runtime property coverage used by Html_View
- Typography/text flow: `font`, `font-size`, `font-weight`, `font-style`, `text-align`, `text-decoration`, `white-space`, `text-wrap-mode`, `text-overflow`, `line-height`, `direction`, `unicode-bidi` (see Direction).
- Lists: `list-style`, `list-style-type`, `list-style-image`, `list-style-position`.
- Box/layout basics: `display`, `margin*`, `padding*`, `width/height/min/max`, `overflow`, `float`, `clear`.
- Flex: `flex-direction`, `flex-wrap`, `flex-flow`, `justify-content`, `align-items`, `align-content`, `align-self`, `flex-grow`, `flex-shrink`, `flex-basis`, `gap`.
- Grid: `grid-template`, `grid-template-columns`, `grid-template-rows`, `grid-template-areas`, `grid-area`, `grid-column`, `grid-row`, `gap`.
- Visuals: `color`, `background-color`, `border*`, `box-shadow`, `opacity`, `visibility`, `z-index`. Colours take the whole CSS Color 4 grammar and `color-mix()` ([CSS styling](css_styling.md), Colors).
- `currentcolor` is the element's own `color` (CSS Color 4 §6.4): `color: currentcolor` is `color: inherit`, and at the root, where nothing is above, the initial colour; in `background-color`, `border-*-color` (the initial border colour among them), `outline-color`, a `box-shadow` colour and a gradient stop it stays the keyword, which `inherit` passes down, and each item's style is drawn with it as its element's `color` (`Intern_Used`, through `Adi.CSS_Styles.Use_Current_Color`, as the item's style is interned). `fill` and `stroke` keep the keyword, which the svg takes from `color` (Drawing inline SVG). Text and its decorations are drawn in `color`. Gap: `currentcolor` inside `color-mix()` makes the colour invalid.
- Images: `object-fit`.
- Lengths: `calc()`, `min()`, `max()`, `clamp()` wherever a length goes; a `line-height` expression is worked out against the element's own font, as an `em` one is.
- Custom properties follow the tree: an element's are its parent's, with those its rules and `style` attribute declare in cascade order over them, `:root`'s reaching every element and `@property` giving initial values. A value naming others is resolved against the element's own, a fallback where one is missing; one that cannot be, in a cycle, naming one it lacks, or past a `Max_Custom_*` limit ([limits](limits.md)), keeps the parent's value. An element whose custom properties come from its rules alone, not its `style` attribute, shares the set made for the first element with the same parent's set and rules declaring them, so a sheet declaring many properties on every element (`*`) makes a set for each distinct combination, not each element; the document's budget counts the sets it holds. A pseudo-element's start from its element's. A declaration naming a `var()` is read once its element's values replace it, in the order its rule wrote it, and one that cannot be replaced, or would pass `Adi.CSS_Parser.Max_Var_Length` replaced, is `unset`; one that reads as nothing once replaced is dropped, as a value Adi does not read need not be one CSS calls invalid. `@property`'s `inherits: false` is not read: every custom property inherits.
- Images (`img`, inline `svg`): their used size is worked out in one place (`Layout_Boxes.Size_Replaced`, CSS 2.1 10.3.2, 10.6.2, 10.4, 10.7), on a line, as a block, a float, an absolutely positioned box, a flex or grid item and in a cell alike. A declared `width` or `height` stands within its `min-` and `max-` limits and the other, `auto`, follows the natural ratio, else the natural size, else the default object size (300 by 150); with both `auto`, the natural size within the limits by 10.4's table, keeping the ratio unless they conflict. A ratio without a natural size (an svg with only a `viewBox`) is as wide as the room a block would have, nothing when measured for a content width. A percentage width is of the containing block; a percentage height, minimum or maximum is of the containing block's height when that is definite (a declared height, a flex or grid container's, an absolutely positioned box's containing block), else it is `auto`, 0 or none. Measured for a container's content width, a percentage width counts as `auto` and a percentage `min-width` against zero; one sized by a percentage `width` or `max-width` is compressible, its min-content width those resolved against zero, at least its `min-width` (CSS Sizing 3 5.2.1, 5.2.2). An absolutely positioned one is that size whatever its insets; with both insets on an axis set, `auto` margins share what is left, the start one across giving way when that is negative (10.3.8, 10.6.5).
- Not done: an `img` of an SVG file without `width` and `height` of its own takes its picture's size as its natural size, where browsers give it only a ratio (the view does not see the file); `aspect-ratio` is not read; a replaced flex item's base size does not come from a stretched cross size through its ratio, and its automatic minimum is its content's even when a width is declared (Chromium lets it shrink); a percentage height of a grid item is not of its row.

## Unit Resolution Semantics
- Supported length units include: `px`, `dip`/`dp`, `em`, `rem`, `%`, the absolute units `in`, `cm`, `mm`, `Q`, `pt` and `pc` at 96px to the inch (CSS Values 4 6.2), and the viewport units `vw`, `vh`, `vmin`, `vmax`, `vi`, `vb` with their `s`, `l` and `d` forms (CSS Values 4 6.1.2).
- For `Html_View`, the viewport units are resolved against the html content viewport, which no UI chrome resizes: the small, large and dynamic viewports are that one, and with no vertical writing mode `vi` is `vw` and `vb` `vh`.
- For `Html_View`, `rem` is of the html element's font-size, by its rules and style attribute, falling back to the default root size when they give none.
- Text draws at `Adi.Font.Max_Font_Size_Px` at most ([limits](limits.md)), however large its `font-size`.
- A length, its amount and the pixels it comes to, is clamped to `Adi.Core.Max_Length_Px` in magnitude, as are the flex and `fr` factors and a `line-height` number (see [css_styling.md](css_styling.md#lengths)); sums of them stay finite, and clips, decorations and rasters drawn from them saturate at `Adi.Core.Max_Device_Coordinate`.
- `font-size` in `em` or `%`, and `larger` and `smaller`, are of the parent's font size; html's `font-size` in `em` or `%` is of the default 16px for `rem`. `bolder` and `lighter` step from the parent's computed weight.
- `line-height` in `em` or `%` is of the element's own font size, and descendants inherit the resulting length; a number is inherited as a number.
- For normal widget styling, the viewport units are resolved against SDL window pixel size.

## Parser Recovery Rules
- Tags, comments, character references and text are tokenized, and the tree built from them, as the WHATWG standard says (13.2.5 and 13.2.6), by its own terms: the stack of open elements and its scopes, implied end tags, the insertion modes, the list of active formatting elements with the adoption agency algorithm, and foster parenting. So `<p>` ends at the next block, `tbody` and `tr` are made where a cell needs them, what a table cannot hold goes before it, `<b><p></b>` closes the `b` in the paragraph too, `<div/>` opens a `div`, a `<` that starts no tag is text, and a tag or comment the source ends in is dropped.
- The insertion mode is not kept but read from the stack: the innermost `html`, `head`, `body`, `template`, `table` or table part sets it.
- CR LF and a lone CR in the source are read as LF. `&#13;` is a carriage return: it collapses as a space does, and draws nothing where spaces are preserved.
- `textarea`, `xmp`, `iframe`, `noembed`, `noframes`, `script`, `style` and `title` hold text to their end tag, `plaintext` to the end of the source.
- What differs:
  - `frameset` and `frame` are ignored.
  - MathML is read as HTML, but for `/>`, which closes an element in `math`.
  - A `template`'s content is in the tree, hidden, and read as a body's: a cell or row straight in it is ignored. Its sheets and `meta` are not the document's.
  - `<select>`'s `selectedcontent` is not filled.
  - Two formatting elements are alike, for the three the list keeps, when their attributes are written alike.
  - Past `Max_Depth` ([limits](limits.md)) an element is not opened but waits for its end tag (a `br` goes where text does), and an end tag closes what is inside it: mis-nested elements are not adopted there, nor formatting opened again.
- Each element on the stack holds the places of the innermost element of each kind the rules ask for (a scope's bound, a special element, a `p`, ...), so a start tag finds what it closes without walking the stack. An end tag finds its element by name: among the elements open in a table holding their names alone (at most `Max_Depth` + 1), a probe passing at most the names open; among those left unopened in a red-black tree ordered by name, HTML and SVG ones apart, comparing at most 2 log2 (N + 1) + 1 of the N names filed. The adoption agency walks the elements open and the formatting elements since the last marker, at most `Max_Depth` of each. The parse charges to the document's budget ([work budget](#work-budget)) each look-up, name compared and slot probed, each entry those walks read, each child moved, and each node numbered again.
- Character references: every name of HTML's table, without its semicolon where HTML allows it (`&copy`, `&amp`), the longest that matches; in an attribute one without its semicolon stays as written before a letter, a digit or `=`. Numeric references, decimal or hex, with or without the semicolon, to any Unicode scalar value; `&#128;` to `&#159;` decode as windows-1252, and zero, surrogates and values past U+10FFFF as U+FFFD. Unknown references remain literal text.
- U+0000: in text, dropped, after it has ended a character reference it interrupts; in foreign content's text and CDATA, U+FFFD, but dropped at an integration point. In a tag's name, an attribute's name or value, an inline svg's source, a style element's text and every sheet the document loads (linked or imported, before its imports are read), U+FFFD; `Max_Import_Bytes` counts an imported sheet after that, three bytes a NUL. So too in the elements that hold text.

## Images (`img`/`svg`) and `hr`
- `img`:
  - It is `inline` unless a rule says otherwise, as in browsers' sheets (so is an `svg`); whatever its display, it is a replaced box.
  - Source resolution is callback-driven through `Set_On_Load_Asset_Result`. The callback is asked once a layout for a source it answered with no image, however many `img` elements and measurements name it; that answer, pending or failed, holds for the layout.
  - `width`/`height` attributes set the CSS `width`/`height` as presentational hints, below every document rule and the inline `style`. A value is digits with an optional fraction, then an optional `%`; text after that is ignored, and a value not starting with a digit is ignored.
  - Its natural size is its image's, in CSS px; with only one of `width` and `height` set, the other follows the image's ratio.
  - Padding, border, `border-radius`, `background` and `box-shadow` apply: the border box is a panel when it paints, the picture is drawn in the content box, clipped to the content edge's curve, and fitted there by `object-fit`; a link's hit area is the border box. On a line it is an atomic inline: its margins take room, it breaks and glues as one, and its baseline is its margin box's bottom (CSS 2.1 10.8.1), so the line holds its margins, border and padding.
  - An `img` whose image the callback answers pending is on its way; one it answers failed, or one naming no source, will not come. In quirks mode a `width` or `height` given alone is the other's too. With both, or one and `width` and `height` attributes (whose ratio it then has, HTML 15.4.4), it is the empty replaced box its image will fill, as Chromium leaves one loading, its baseline its content box's bottom; nothing of its alt text is shown. An application whose callback never answers failed shows a sized absent image so for good. Once its image will not come it stays that box only without alt text or in quirks mode, there holding its alt text clipped. Without a size, or with alt text once its image will not come, it represents its alt text (HTML 15.4.1), as Chromium renders an image that failed: on a line a box of its own laid out as an inline-block whose `width` and `height` do not apply, so it is as wide as its text within the line, the text starting at its content edge and wrapping inside it, the line no taller than the text makes it; as a block, float, absolutely positioned box or item a block keeping its sizes, its text wrapped. Its content is always clipped to its content box, as browsers' sheets have it (`overflow: clip; overflow-clip-margin: content-box`), which changes nothing of its layout: its min-content width is still its widest piece of text. An empty alt, or none, makes it nothing on a line and an empty block of its sizes otherwise. Its widths come from measuring its alt text without laying it out (`Lines.Text_Widths`): broken where layout breaks it (white space that wraps, `Line_Breaks`' opportunities such as between ideographs, preserved newlines; not at a no-break space), each run measured as layout measures it, so they are the widths its text is laid out in; the text counts toward the layout's work. At most `Max_Alt_Text_Bytes` of the alt text are laid out ([limits](limits.md)). The alt text is text: it is found as text and takes the `img`'s link. When the image arrives the box becomes the image. Not done: Chromium's 16 px broken image icon, before the alt text and alone for an `img` without alt, and its 1 px silver border around a sized box, are neither drawn nor given room; the `border` attribute is not read; as in text, a soft hyphen and a URL's `/` and `-` are no break opportunities in an alt box; an `img` with `align=left` or `right` met in the middle of a line floats below that line, where Chromium places it at the line's top, as with any float met there.
  - One whose `display` is block-level (`block`, `flex`, `grid`, `table`) is a block-level replaced box (CSS 2.1 9.2.1, 10.3.4): it ends the line before it and starts one after, has no line box around it, so no strut, takes its margins as a block does, collapsing vertically, `auto` ones sharing the room left, and keeps clear of floats beside it (9.5). Measured, it counts its own width. A flex or grid item is one already; `inline-flex` and the other inline displays leave it inline. Not done: the room it looks for beside floats is its border box, not its margin box; `display: list-item` is not read, so it gives no marker; an outside marker of its `li` sits beside its top, there being no `::marker`.
- Inline `svg`:
  - Standard nested SVG markup in HTML content is supported.
  - The svg is drawn through `Adi.Image.Load_SVG_From_String`, its `currentColor` the element's `color`, from its nodes with the document's CSS (Drawing inline SVG, below). Its source as written is the document's text from the `svg` start tag to its end tag; an `svg` ended otherwise (a breakout tag, an HTML end tag, the end of the document) is closed with end tags for the elements still open in it. A self-closed `<svg/>` draws an empty svg. Whether it draws at all, and its budget, are decided on that source.
  - One that draws only through `<use>` naming another file, an icon sprite, is not fetched and draws nothing.
  - Its `width` and `height` attributes, a bare number being px, are its `width` and `height` as presentation attributes, below every rule (SVG 2 8.2). Its natural size is those attributes where they are absolute lengths (a number is px; `em` and `ex` are of its font; a percentage is none), its ratio theirs when both are, else its `viewBox`'s; with neither, it is 300 by 150. Edges and sizing are as for `img`. The picture is stretched to the content box: `preserveAspectRatio` is not read for the box.
- `hr`:
  - Block element with default thin line style and vertical margins.
  - Implemented using standard box rendering primitives for themeability.

## Inline SVG content
- An `svg` element's content is parsed as HTML's foreign content ("rules for parsing tokens in foreign content") into nodes of the SVG namespace under it: elements and text, a `/>` closing an element, `<![CDATA[...]]>` text as written (to its `]]>` or the end), comments dropped. Tag and attribute names end at HTML's white space (form feed among it) and fold ASCII letters alone to lower case. Element names go through HTML's SVG tag-name table (`foreignObject`, `linearGradient`, ...), attribute names through its SVG attribute table (`viewBox`, `preserveAspectRatio`, ...); attributes are read as HTML's tokenizer reads them, the first of duplicates kept, character references decoded, and are kept written back escaped. Foreign attributes (`xlink:href`, `xml:lang`, `xmlns:xlink`, ...) keep their prefixed names, which name their namespace.
- A start tag HTML lists as ending foreign content (`b`, `div`, `p`, `br`, `meta`, `table`, ... and `font` with `color`, `face` or `size`), or a `</p>` or `</br>`, closes the SVG elements open down to an HTML element or an integration point, and is then read as HTML. An end tag closes the innermost SVG element of its name (in any case) and all inside it; reaching an HTML element first, it is read as HTML, so `</div>` closes an `svg` inside the `div`.
- `foreignObject`, `desc` and `title` are HTML integration points: start tags and text in them are read as HTML, making HTML elements inside the svg. An HTML end tag stops at an integration point, as at HTML's special elements.
- An `svg` start tag in HTML makes an SVG element (its attributes adjusted as above); outside any other `svg`, it is the replaced element drawn as an image (Images, below).
- MathML is read as HTML: `math` is an unknown element, its content laid out as HTML.
- Everything inside an `svg` is the svg's: none of it is laid out, cascaded for layout, given `::before` or `::after`, read for bidi reordering, counted in lists, gathered as table, flex or grid items, given links, or found as text; a `details` in it is given no summary. A `body` start tag in an integration point is HTML's: it gives the document's body the attributes it lacks. An `svg` itself has no `::before` or `::after`, stays a replaced box whatever its `display`: a block-level one (`block`, `flex`, `grid`, `table`) makes it a block-level replaced box, as an `img`; any other an atomic inline, and its `display: contents` is `display: none`. An SVG `style` element is a document sheet, in tree order among the others, when its `type` is absent, empty or `text/css` (ASCII case-insensitive), under its `media` (SVG 2 6.4); its sheet is its text children, read once it closes. HTML `style` and `link` elements in an integration point are sheets too, as anywhere in the document.
- `dir="auto"` reads text inside an `svg` too, as HTML's contained text auto directionality does, skipping HTML's `script`, `style` and `textarea` but not SVG's.
- Selectors see the nodes: `p:has(path)` matches, and `svg:empty` holds only for an `svg` without content. Type and attribute names match SVG elements case-insensitively, as HTML elements; Selectors 4 matches them case-sensitively outside the HTML namespace.
- SVG nodes count toward `Max_Document_Nodes` and SVG elements toward `Max_Depth` ([limits](limits.md)). The end tags an svg's source is closed with are spelled as their start tags, those left unopened included.
- A node no cascade is computed for (an svg's content, a text) holds a few bytes of cascade state; the rules of those computed sit apart, each element's the slots its cascade names, end to end in one `Adi.CSS_Styles.Rule_Pools` block (eight bytes a slot) that a dropped cascade empties. An element's style is resolved from its slots in place, taking from its parent what `Adi.CSS_Styles.Document_Inherited_Properties` names where its rules name none.

## Drawing inline SVG
- An outermost svg is drawn from its nodes, each element cascaded as layout cascades an HTML element (origin before specificity, `!important`, the `style` attribute, `var()` and each element's custom properties, `:hover` and `:active`), but for what reaches it: the document's sheets, those in SVG `style` elements among them, apply; the view's default sheet, which is HTML's, and HTML's presentational hints do not. Its SVG presentation attributes are presentational hints at author level, below every document rule (SVG 2 6.6): `fill`, `stroke`, `stroke-width`, `fill-opacity`, `stroke-opacity`, `fill-rule`, `stroke-linecap`, `stroke-linejoin`, `stroke-dasharray`, `stroke-dashoffset`, `stroke-miterlimit`, `opacity`, `color`, `display`, `visibility` and `font-size`. Each is a value of its property, not a declaration: one naming `var()` or holding a `!` is invalid, `inherit` takes the parent's value (`opacity` and `display` included, which do not inherit by themselves), and `font-size` takes a number as px. The outermost svg takes them too, with its HTML hints: over the default sheet's rules, under the document's. Inherited properties come down from the svg's HTML ancestors.
- The svg is written for plutosvg, iteratively over its nodes: the elements plutosvg draws or references (`svg`, `g`, `defs`, `symbol`, `use`, the shapes, `image`, the gradients and `stop`, `clipPath`), an `a`, which plutosvg passes over, written as a `g`, which is how SVG draws it, each with its names as HTML's parser spells them and the attributes plutosvg reads that the cascade does not give (geometry, `id`, `href` and `xlink:href`, `transform`, `viewBox`, gradient and stop attributes), their references decoded, as plutosvg reads values without decoding them; a value's quotes and angle brackets are escaped, and `href` follows `xlink:href`, so that it wins in plutosvg, which reads the last, as SVG 2 has it. The stop and clip properties of a `style` attribute (`stop-color`, `stop-opacity`, `clip-path`, `clip-rule`) follow as attributes, their `!important` dropped. Other elements and their content, text and HTML in integration points (`foreignObject`) are left out: plutosvg draws none of them. `xmlns` is declared, and `xmlns:xlink` where an XLink attribute is.
- Each element is written with the painting properties its cascade specifies, as computed values: a colour as `#rrggbb` or `#rrggbbaa`, `currentColor` as itself, which plutosvg takes from the element's `color` as CSS Color 4 does; `context-fill` and `context-stroke` as `none` (`Used_Paint`); a `url(#id)` with its colour fallback, a `url()` naming another file as its fallback colour, else `none`; lengths in user units (CSS px; `em`, `rem`, `vw` and `vh` of the svg's font size, the root's and the viewport), a percentage kept, which plutosvg takes of the viewport (its normalized diagonal for stroke lengths) as SVG does; a dash list all zero as `none`, an odd one repeated. `color` is written where specified, `opacity` where not 1. What an element leaves unspecified plutosvg inherits from its parent, or in a `use` instance from the `use`, which is SVG 2's instance tree (5.6.3): an instance keeps the values its referenced element is specified, and inherits the rest from the `use`. The outermost svg is written with its computed values where they are not the initial ones, its `color` passing as the `currentColor` and its opacity applied by the view.
- An element whose `display` is `none`, or `contents` on one other than `g`, `a`, `svg` and `use`, is left out with its content where no element of the svg has an `id`; otherwise it is written with `display="none"`, so that references into it still reach (SVG 2: an element that is never drawn by itself, a gradient, a `symbol`, `defs`, is drawn through a reference whatever its or its ancestors' display). `display` does not apply to those.
- The text written is kept per svg until the cascade is dropped (a new document or sheet, a hover or press the sheet selects on, a details toggle) or a length it read changes. The derived image is keyed by the SHA-256 of the text it is drawn from and the colour, so a cascade dropped and made again that writes the same text draws the image already made, and a layout that finds its image copies no text. A hover the sheet selects on drops every svg's text with the cascade, as it drops every element's cascade: each svg is written again at its next layout, at a cost in proportion to its elements, whether or not the hover reaches it; only one whose text changes is rasterized again.
- Budget: an svg is counted against `Max_Pass_SVG_Bytes` as its source as written; what its written text adds, against `Max_Pass_SVG_Added`, `Max_SVG_Text` and `Max_SVG_Text_Total` ([limits](limits.md)), past which it is drawn from its source. Drawing from nodes never keeps an svg from drawing.
- Gaps: CSS `transform`, the geometry properties (`x`, `width`, `r`, `d`, ...), `stop-color`, `stop-opacity`, `clip-path` and `mask` are not cascaded: their attributes, and the stop and clip properties of a `style` attribute, are written as they are. Text, `foreignObject` content, markers, patterns, masks, filters and `switch` are not drawn (plutosvg). `context-fill` in a `use` instance is `none`, not the `use`'s paint. A `calc()` length takes its percentages as zero. Lengths in `em` and `rem` are written in user units, of the font size where the element is, so a `use` instance of an element that sets them keeps the original's size rather than the `use`'s (plutosvg reads no `em`). A reference to another svg of the document is not followed (each svg is written alone), so icon sprites in a hidden svg draw nothing. `inherit` in a document rule is dropped, as for every inherited property (CSS styling), so it does not override a presentation attribute.

## Event Integration
- Pointer move updates the hovered link and its `a` element.
- Pointer down stores candidate link fragment.
- Pointer up on same fragment triggers callback; on the same shown summary, toggles its `details` element.
- Non-link clicks are ignored by default and may bubble per normal widget behavior.

## Window Integration
- Rendering, list markers and inline SVG/image handling are self-contained in the widget; it has no `Attach_Window`.

## Performance and Caching
- `Set_HTML` and `Clear` drop the document whole, as a failure does: its tree, sheets, cascades, caches, layout, value arena (every value and text its sheets, attributes, media queries and layout named: a page leaves nothing in the process-wide style stores; what it still reaches process-wide, fonts, image textures, the tags' defaults, is listed in [style storage](style_storage_optimization.md#value-arenas)), the region of its resolved styles and the items it drew; the scroll offset goes to the top at once, observers told. Until the next layout the view has no items (`Item_Count` is 0; before, the old document's items were still returned). An `Item` the application kept from a document that is gone reads the default style (`Style_Override` names the document's region, gone with it), and never a later document's. A style read from a document's item names that document's values and is not for the application to intern (`Adi.Resolved_Styles.Intern`): a development build raises `Program_Error`. An id copied out of it (a gradient, a url, a list marker, generated content) reads as none or empty once the document is gone, and after about 1,023 navigations may read another document's value at that index. What the pointer met in the old document stays until the next layout, as hit testing reads it: the link pressed and hovered, and for `Set_HTML` the links laid out, for `Clear` the element hovered and active. The sizes texts were measured at stay too. `Set_HTML` then reads the new document and marks the widget dirty.
- Re-layout only when width or style-affecting state changes.
- Image cache is keyed by `src` within the widget instance, hashed, to avoid repeated callback loads; a `src` the callback answers with none for is not kept and is asked for again. The images the view derives (inline SVGs, one per text drawn and colour, and mask silhouettes) are capped (`Max_Derived_Images`, `Max_Pass_SVG_Bytes`, [limits](limits.md)). Each svg's text written from its nodes is kept until the cascade is dropped.
- Inline style declarations are cached by their text.
- A declaration naming a `var()` is kept read by what it reads once replaced (`Max_Declarations`, `Max_Declaration_Bytes`, [limits](limits.md)).
- The sheet's rules are filed by their subject's id, class, type or attribute, apart for pseudo-elements; an element is searched once for its normal and `!important` rules. Each rule keeps a 256-bit signature of the tags, ids and classes its ancestors must carry, and an element whose ancestors lack a bit of it is not tried; each element's own signature is made once from its parent's. Rules written with the same selector are matched once for an element, and still cascade in the order written. An element's place among its siblings (`:nth-child()` and its kin, `:first-of-type`, `:last-of-type`, `:only-of-type`) is counted once for all of its parent's children. An element's classes and attributes are indexed the first time a selector asks about one, as runs of name ids sorted in a pool (an attribute's value stays where its tag's text holds it, decoded when read), so a class or attribute test costs a binary search however many the element has; `Max_Indexed_Classes`, `Max_Indexed_Attributes` and `Max_Indexed_Name_Bytes` bound the indexes, and an element past them is matched by reading its tag as written, counted as work by its length. These are kept until the cascades are dropped. Within one match, a compound that failed at an element is not tried there again, so a selector backtracking over ancestors or siblings costs time polynomial in its length and the document's depth; a match gives up, and does not match, once it has remembered `Max_Failures` failures ([limits](limits.md)). Across the matches of the cascades, a `Sibling_Memo` keeps, for each selector, compound a `~` follows and parent, how far the parent's children have been tried against that compound and the first that matched (dropped with the cascades, emptied at `Max_Sibling_Memo` scans): outside a `:has()` argument, and until the memo empties, a selector's matches over a parent's children try each child once for each compound a `~` follows, in whatever order the children are matched. Each emptying starts the scans again from a parent's first child, so a sheet of thousands of `~` rules over many parents costs more, within the work budget: 256 rules `.kN ~ span` over 52,000 parents take 15.6 s, 6% of the budget, and 1,024 rules 66 s, 22%. Inside a `:has()` argument, whose outcome depends on the element `:has()` is tried at, a `~` tries the siblings again for each element, in time quadratic in them, which the work budget bounds: `p:has(~ h2)` over 20,000 paragraphs takes 77% of its budget, about a minute.
- Matching the document's sheets is charged to the document's work budget ([work budget](#work-budget)): each rule a bucket offers an element, each step the matcher takes (a compound tried, each class and attribute it tests, and each `Adi.HTML_Selectors.Step_Bytes` characters of an attribute value read), each class or attribute indexed for an element, each rule matched, for sorting and merging it. A match is given the steps the budget has left, so one that backtracks gives up where the charge for its steps passes the budget.
- Floats (`Adi.HTML_Floats`): a context keeps its floats by side in placement order, which is the order of their tops (no float goes higher than one before it), under a merge-sort tree: each aligned run of 2^L of them ordered by bottom, with the farthest edge from each on (a float in one run a level), and each side's lowest bottom. The room of a line or a block beside them, and the next float bottom a band meets, search at most one run a level, so take steps growing with the square of the logarithm of the floats; the room mostly stops after a few runs, since of the floats a line meets that start at or above it, the latest reaches farthest. Placing a float adds it to the runs it ends, a logarithm of steps on average; clearance takes a few steps. A float or a box that does not fit where it is goes down one float bottom at a time: floats start no higher than the one before, so all of a context's floats together pass each bottom once at most, while a box placed higher again (a negative margin) may pass the same bottoms again. The steps are charged to the document's work budget. A context of its own, or an item laid out in a flow of its own, moves the floats around it aside and back rather than copying them.
- A layout keeps the last few fonts' line height, ascent and descent, forgotten at its start.
- `Statistics` (and MCP `html_stats`) reports what the document and the last layout cost: its sheet rules and those left out past `Adi.CSS_Parser.Max_Document_Rules`; parse, style, layout, cascade, emission and text-measuring times, and the cascades, trial layouts and text measurements (texts the font measured, not those whose size the document kept) of the last layout; the work of the last pass reading a document and of the last laying one out, one that ran out included (`Load_Work`, `Layout_Work`; `Clear` keeps them, as it keeps the node count), and the budget each pass over the document shown may do (`Work_Budget`); and the bytes the document's own style values are charged, its resolved styles among them, and the refusals past its budget, each counted, a value asked for again counted again (`Value_Bytes`, `Values_Refused`); and the resolved styles its region holds and the bytes of the blocks they sit in (`Resolved_Entries`, `Resolved_Bytes`).
- The laid-out document is cached whole and re-emitted while its `Cache_Key` holds: the document and font generations, the resolved-style store's generation, the scales, the content box, the root font size and the widget's own main and text resolved styles. The document's styles are its region's, which a `Collect` leaves alone and which counts nothing toward the store's cap, so however many distinct styles a document has, it neither clears the store nor lays itself out again each frame. The store generation is there for the widget's own styles, the store's, and for a document laid out without an arena (every number taken), whose items name the store's: it moves only at a clear — past `Adi.Resolved_Styles.Entry_Cap`, 16,384 entries — and when it does, every view in the process re-lays out its whole document on the next frame. An application sitting above that cap clears repeatedly and pays that repeatedly; `perf_stats` reports `resolved_generation` beside the count for exactly this.
- `Measure_Content` reports the real document height the document needs at its current width (cached in `Cached_Content_W` / `Cached_Content_H`, populated at the end of every `Layout_And_Build` pass). On the very first measure — before any layout has run — it returns a small `(320, 120)` stub so the parent flex has something to assign; subsequent measures use the cached real values. `Set_HTML` and `Clear` drop both with the document, so a cleared view measures as one that never held a document.

## Work budget
- Each document has one work meter. A pass over it starts the meter at zero: reading it (`Set_HTML`, and the setters that read it again: quirks detection, the resource and asset callbacks, the default sheet), or laying it out (each layout: a new size, an image arrived, the pointer restyling it where a sheet selects on `:hover` or `:active`, a `details` toggled). Drawing is not charged.
- The parse charges the entries it reads finding what each tag closes and each node it makes; the cascades their matching; layout each node it lays out, measurements among them (a text node one more for each 64 bytes of its text), each measurement standing for laying an item out, the rows and border segments of a table; and the float queries their steps. Each phase's unit is weighed by what one costs (`Adi.Widget.Html_View.Work`: 34 to 94 instructions a unit across the phases and pages measured, callgrind on the release build; a look-up entry measured on floods of stray end tags, the rest on three saved pages).
- Each pass may do `Document_Work_Factor` times the document's size, and `Min_Document_Work` at least ([limits](limits.md)). The size is the document's nodes, with one more for each 64 bytes of its text and of its sheets' (the default sheet among them), fixed once the parse has read the tree and gathered the sheets; until then the parse reads under the budget of the nodes it has made. Every later pass over the document has the same budget; a document read again is sized again.
- Past it the pass raises `Work_Exhausted`, which the failure boundary takes as any other exception ([document failures](#public-widget-api)): the document is dropped whole, `Last_Failure` names the stage (`Loading` or `Laying_Out`) and the exception; under `Contain` the failure document shows and `Failure` is queued, under `Propagate` the exception goes on. A release build logs nothing. A selector match given the steps the budget leaves it that gives up there, or one past `Adi.HTML_Selectors.Max_Failures`, fails the pass the same way: no match answers for a selector not matched whole.
- The constants leave every legitimate document measured 30 times its work or more: the goldens, `tests/html` and four saved real pages (one with its own sheet, the densest: 46.3 million units laying it out at 800 px, 91.3 million at 1280 px and wider), at widths from 320 to 1920, long articles and tables without end tags, a table at the node cap, flex and grid nested past `Max_Depth`, long lists, 8 MiB texts and sheets, sibling combinators over 20,000 siblings. What bounds the work without it: the parse's look-ups by tag, or by the tree of the names HTML does not have (logarithmic in the names); matching by the rule buckets and ancestor signatures (rules an element is tried against), a selector's outcome kept for each element, the failures a match remembers (polynomial in the selector and the depth) and the sibling memo (`Adi.HTML_Selectors.Sibling_Memo`: outside a `:has()` argument, and until the memo empties at `Max_Sibling_Memo`, the matches of a selector over a parent's children try each child once for each compound a `~` follows; inside one, and past the cap, the budget bounds a `~`); classes and attributes indexed once; layout by the measurements kept and the float tree (steps growing with the square of the logarithm of the floats). The structural limits (`Max_Depth`, `Max_Document_Nodes`, `Adi.CSS_Parser.Max_Document_Rules`, the indexes', the memory caps and the arena's budget, which refuses a value past it) act as they do without it.
- `Statistics` reports the last load's and the last layout's work (`Load_Work`, `Layout_Work`, a pass that ran out included) and the budget of the document shown (`Work_Budget`): after a failure, that of the failure document, not of the pass that failed. `Testing` gives the units each phase charged, and lowers or raises the budget, in development builds.

## Scroll Behavior and CSS Overflow
- `Html_View` installs no styles at construction and sets neither `Scrollable_X` nor `Scrollable_Y`. Scrolling and clipping come entirely from CSS `overflow-x` / `overflow-y`, whose initial value is `visible`.
- Scrolling is opt-in: `overflow-y: auto` (or `scroll`) makes the widget a viewport that clips its document and scrolls it. `examples/css/html_view_example.css` shows the usual form.
- Left at `visible`, `Get_Preferred_Size` routes through `Measure_Content` and the widget sizes itself to its document height — useful for short, static documents such as inline code blocks that should grow to fit.
- `overflow-x: auto` clips; a horizontal offset and scrollbar are the subject of [`proposals/horizontal_scrolling.md`](proposals/horizontal_scrolling.md).
- Appearance — background, border, radius, padding, text and link colours, scrollbar track and knob — is entirely the stylesheet's. A fresh view draws none of it.

## Testing Coverage (`tests/src/html_view_test.adb`)
- Layout goldens: `html_view_golden_test` holds the documents in `tests/html/layout/` against `tests/goldens/html/`; see `docs/adding_test.md`.
- Floats: `html_floats_test` places floats and asks for room, clearance and fits against floats compared in turn (sizes, edges and positions at rounding distance, areas moved), and bounds the steps of tens of thousands of floats and of one float passing thousands of bottoms; `html_view_work_test` lays out tens of thousands of floats on either side, in rows, beside text, beside tall floats of no width, beside blocks and atomic inlines of their own, and one wider than the context below 16,000 of no width, within a bound of float steps and work, and a step at least a float.
- Work budget: `html_view_budget_test` lays shapes out (a selector of 2,048 compounds over too few ancestors, 4,096 rules against 400 elements, floats nested `Max_Depth` deep each measured in those around it, 160 so holding a word, every layout mode nested past `Max_Depth`, a million stray end tags, 100,000 names left unopened then stray end tags) under a lowered budget: `Work_Exhausted` at the stage expected, past the budget by less than a charge, the same work each time, the failure document shown, one report, the document gone and the next laid out; at the default budget the backtracking selector and the nested floats fail so, the rest complete with the work measured, to an eighth above it. 4,096 rules against 400 elements style every one of them; `h1 ~ p ~ p` over 600 paragraphs, `h1 ~ p` over 5,000 and 20,000, `b ~ i ~ i ~ i` over 1,024, with and without what they follow, style each element as they select it, about the work of a rule of the tag alone. A `~` follows the document's states: after `a:hover` and `a:active` it restyles the siblings as the pointer moves and presses, after `details[open]` as the summary toggles it, in an `@media` block as the sheet is read again for a new width; a new document's rules, numbered alike, match afresh, and an `h1` marks the paragraphs after it among its parent's children alone. `p:has(~ h2)` over 5,000 paragraphs styles those before the `h2`, its work from what was measured to an eighth above it. Budgets from just below to what a layout takes, one of its matches backtracking: each completes the layout or fails it past the budget. Each pass has the budget afresh: five layouts of a document each take most of it. A document's size and budget from its nodes, text and sheets. The goldens and `tests/html` at three widths take less than 3% of the budget, the same work each time. `html_view_large_test` holds its pages within a thirty-second of their budget; `html_view_svg_test` reads floods past 100,000 unopened elements within the default budget, their work from what was measured to an eighth above it. `html_view_limits_test`: a match remembering `Max_Failures` failures (each of 2,048 siblings a `:has(~ .x ~ b)` anchor in a chain of 23 `~`), under a budget past what its steps fit in, fails the pass with `Work_Exhausted`. Development builds alone count each phase's units and set the budget: elsewhere the tests reading them pass over those checks. `html_selectors_test`: a `Sibling_Memo` answers as matching alone does, matching forward, backward and odd places then even ones, over the chain documents, for `~` with `+`, `>`, descendants, `:is()`, `:not()`, `:has()` and `:nth-child()`; over 1,000 siblings, each sibling tried once for each compound a `~` follows, one scan kept for each, against half the square of them without; a match past its limit says it gave up and keeps no scan; at `Max_Sibling_Memo` scans the memo empties and fills again, answering as before.
- Parser work: `html_view_work_test` holds the parse's share of `Load_Work` (`Testing.Load_Units`) from the work measured to a quarter above it, the same 4 deep and nearly `Max_Depth` deep, for stray, matched and mis-nested end tags, formatting opened again (a long attribute's text charged to each copy), blocks adopted, content moved before its table, implied list item, cell and row ends, svg content and breakouts, past `Max_Depth`, and names whose hashes collide or not, opened and closed or open at once, in HTML and in svg content; past `Max_Depth`, 200 and 20,000 names left unopened at once, colliding, sequential, long (1,000 characters, a shared prefix) and short, then stray end tags, the filings' and the strays' work each within their count times one and 2 log2 (N + 1) + 1 names compared, and names leaving once closed; `html_view_svg_test` for floods of end tags and list items past 100,000 unopened elements; `html_view_test` for end tags past `Max_Depth` closing the innermost element left unopened of their name, in any case, with those inside it, and not one whose name hashes alike or one open.
- Stacking (`Test_Stacking`): negative levels beneath in-flow blocks and text, positive above `auto`, positioned after floats and in-flow content, `auto` against `0`, nested contexts against what is outside them, equal levels in tree order, flex and grid items with a level, `z-index` on a static box ignored, opacity and `fixed` making contexts, an absolute flex child and an `::after` in tree order, flex and grid items in order-modified document order, an inline context's fragments beneath its negative level, an outer box's fragments on a reordered line beneath a positioned box inside it, clips kept, and the link painted last taking the click. `html_view_depth_test` nests contexts `Max_Depth` deep; `html_view_work_test` orders 50,000 leveled siblings with as many absolutes, and chains of layers starting at one item.
- Box sizing (`Test_Box_Sizing`): `content-box` and `border-box` against Chromium's boxes for the same documents: sizes, a percentage and `calc()`, limits, a border box smaller than its padding and border, `border-box` on a parent only, a `*` reset with `content-box` under it, an `inherit` chain and html's `inherit`, floats and inline-blocks, absolutely positioned boxes by size and by insets, flex items (width, `flex-basis`, limits) in rows and columns, grid items, a `table`, a `display: table`, a cell's length and percentage widths, a quirks-mode cell's height, `hr`; and no border box below its padding and border, for each kind of box, a flex item's basis and shrunk size among them.
- Line boxes (`Test_Line_Boxes`): the height of a line and where its text is, by line heights over, under and at zero, empty lines, inline elements, images and `vertical-align`.
- Outside markers (`Test_Outside_Markers`): the text's and the marker's edges by the list's and the item's padding and border, floats, clips, nesting, alignment, direction and `display`.
- Atomic inlines (`Test_Atomic_Inlines`): every atomic display on one line and shrink-to-fit, declared and empty boxes, edges and margins, baselines (last line, none, `overflow`, flex and grid first items, nested), `vertical-align`, wrapping inside and breaks around, contributions to flex items, cells and floats, `text-align`, rtl and reordered lines, link hit areas, absolutely positioned children, `li`.
- `css_imports_test`: `@import` reading, placement, order, media, `supports()`, relative references, cycles, limits, closing, and imports through a view, late ones included.
- `css_media_test`: media queries (math functions among their lengths), `@supports` conditions (declarations, `selector()`, `not`/`and`/`or`, unknown functions, nesting, hostile depth and length), and sheets resolved through `@media`, `@supports` and `@layer`, nested in each other.
- `html_view_details_test`: `details` and `summary`, closed and open, made and extra summaries, nesting, markers, `[open]`, toggling by click, summaries of every display.
- `html_view_quirks_test`: the detection setting, document mode from the doctype (none, `<!DOCTYPE html>`, legacy and limited-quirks identifiers, case, comments and whitespace before it, malformed ones), and the quirks-mode table rule against standards mode.
- `html_view_refresh_test`: `Adi.HTML_Refresh.Parse` on the spec's forms and malformed ones; `noscript` content shown as markup; refreshes reported (inside `noscript`, any case, quoted, references decoded, in the body, the first that parses, reset by a new document and `Clear`, none from text, scripts, comments, other `meta`, inert or text-only elements; one in an `svg` breaking out of it, one in an integration point; duplicate and `data-` attributes); a link's media list (`handheld, all` matches, `handheld` and `tv, print` alone do not).
- `html_view_svg_paint_test`: inline SVG drawn from its nodes, checked on plutosvg's pixels of the text the view draws: `fill: currentColor` and `color`, class, type, id and attribute rules, inheritance from `g` and from HTML ancestors, presentation attributes under rules and the `style` attribute, `!important`, specificity, `var()` per element, `fill: none`, `inherit` and invalid presentation attributes, stroke width, dashes and offset, `em` and percentage lengths, the opacities, `display: none` and `contents`, `visibility`, references into hidden content, `context-fill`, SVG `style` elements (type, media, document order), `:hover` and the image kept when the text is, `use` instances, names in any case, what is left out, decoded values, stop styles, external and missing references; presentation attributes `inherit` for `opacity` and `display`, `href` over `xlink:href`, values carrying quotes and markup making no attribute or element, a reference with a written reference in it; an svg `Max_Depth` deep, 20,000 styled elements, a written text past `Max_SVG_Text`, two svgs past `Max_Pass_SVG_Added` and forty past `Max_SVG_Text_Total` drawn from their source.
- `html_view_svg_test`: HTML's SVG tag and attribute tables, foreign attributes, breakout tags, foreign start tags (self-closing, duplicates, references, escapes); svg content as nodes (names in any case, `/>`, CDATA, breakout, end tags, integration points, svg in svg, unclosed); the source an svg is drawn from; its content kept out of layout, cascade, `::before`/`::after`, links, details, lists, tables, flex, grid, positioning and bidi, `display: contents` on an svg, an svg as a table, list item or flex container, `dir="auto"`; HTML `style` in an integration point; selectors over it; its nodes against `Max_Document_Nodes` and `Max_Depth`, an svg past `Max_Depth`, closing its source past `Max_Depth` and in its start tags' spelling, an end tag past `Max_Depth` closing the innermost of its name and kind (HTML in an integration point) in any case, and not one whose name hashes alike, form feed and non-ASCII names, a start tag of 400,000 attributes, and floods of end tags and list items past 100,000 unopened elements.
- `color_range_test`: a document drawn with a software renderer: colours past their range clamped, the Color 4 forms, and `currentcolor` in borders (an initial colour, nested elements, `inherit`), backgrounds (`inherit`), `color` (at the root among them), a box shadow, text with its underline and an svg fill; and in a widget, the part's `color` in a border, outline, background, shadow and gradient, through state rules, sub-parts and a transition on `color`.
- `html_view_failure_test`: a document nested `Max_Depth` tables deep laid out on task stacks of 48 to 576 KiB, overflowing at many depths: nothing escapes the view, the failure document shows, the view lays out the next document, and is destroyed cleanly (skipped on macOS, where an overflow is fatal); a fault raised (a test hook) deep in layout, while reading, and while drawing: one report each, its stage, name and message, the failure document laid out in place, one that fails too (reading, or drawing frame after frame) leaving the view empty; an asset callback setting the view's document during layout, a failing one and one that would not fail, refused with `Document_Busy`, propagated or taken, the document left as it was; `Failure` handlers setting a new document and destroying the view; a resource callback destroying its view from `Set_HTML` and an asset callback destroying it from its parent's update; two documents failing in turn, the failure document shown both times; a report for a document set over dropped; the fault tests skipped outside a development build; `Propagate` raising the exception itself and the view reusable; asset and resource callbacks' exceptions reaching the caller under `Contain`; an item that cannot be read raising inside the item loop with the view's clip set, the renderer's clip restored.
- `paint_range_test`: documents drawn with a software renderer whose lengths are as large as a float, infinite or not a number once computed (`3e9px`, `3.4e38px`, `calc()`, `em`, `vw`, `%`): clipped, positioned, scrolled, decorated (shadows, outlines, radii, gradients, line heights, font sizes, svgs, rules, markers, collapsed borders), flex, grid, table, float and atomic boxes; factors as large (`flex-grow`, `flex-shrink`, `fr`, `line-height`, `z-index`, `order`, `start`, spans); a view placed past the coordinate range; shadow and outline paint bounds stay bounded.
- `html_view_attributes_test`: each presentational attribute, legacy colours, invalid values, `align` per element, aligning descendants, and every hint overridden by a sheet.
- `css_imports_test` also loads sheets built to reach past their end through a view: the rules after them apply, and a `print` wrapper holds.
- Parsing and recovery:
  - Case-insensitive tag names, unknown tag transparency, malformed close handling.
  - Markup as pages write it (`Test_Everyday_Markup`): implied end tags, text that starts no tag, tags and comments never ended, tables without `tbody` or `tr`, content moved before its table, mis-nested formatting, elements that hold text.
  - Character references, with and without a semicolon.
- Layout:
  - `div` nesting and block flow.
  - `span` inline overrides.
  - `br` forced line breaks.
  - `hr` block separator geometry.
  - `code` whitespace preservation and wrapping.
  - List marker placement and wrapped-line indentation.
- Styling/cascade:
  - specificity, source order and inline style precedence; combinators, compounds and pseudo-classes (`html_selectors_test` for the grammar alone).
- Line metrics:
  - mixed-inline baseline alignment and heading isolation checks.
- Alignment:
  - `center` and `text-align: center` geometry assertions.
- Inheritance:
  - body font-size inheritance checks for descendant text runs.
- html and body (`Test_Html_And_Body_Boxes`): the tree HTML's builder makes (implied html, head and body, head's elements, white space before body, content after `</body>` and `</html>`, repeated `html` and `body` start tags merging their attributes, `base` void), each cascaded once (`:root`, classes, style attributes, `head + body`, `rem` of html's style attribute), percentage heights, margin collapsing inside html, the blockified root, the canvas from html or body, and the quirks-mode fill.
- Scaling and units:
  - html content scale behavior (`1.0` vs higher scales).
  - `vw`/`vh` context checks (active viewport and html-local viewport).
- Link behavior:
  - `<a href>` fragment hit-test mapping.
  - Click callback called with exact `href`.
  - No callback call when pointer down/up are on different fragments.
- Clipping:
  - visible clipped link fragments clickable, scrolled-out fragments not clickable.
- Image behavior:
  - Callback-first asset loading path and fallback path.
  - Missing source fallback (`alt` path).
- Default stylesheet:
  - `Set_Default_Stylesheet_String` / `Get_Default_Stylesheet` round-trip.
  - `Set_Default_Stylesheet` from file path and graceful bad-path handling.
  - `em` font-size resolves against root font size, not viewport.
  - User CSS overrides default stylesheet rules.
  - Defaults survive `Clear` + re-set.
  - Late `Set_Default_Stylesheet_String` triggers reparse of current content.
- Vertical margin collapsing:
  - Adjacent siblings collapse to `max(prev.bottom, next.top)`.
  - Collapse-through last child of a transparent parent (e.g. `<center>`)
    on pretty-printed source.
  - Collapse-through first child of a transparent parent on pretty-printed
    source.
  - Top padding/border traps the inner block's top margin
    (collapse-through stops at the padding edge).
  - `<br>` commits pending margins and stops collapse-through.
  - Rendered newlines inside `white-space: pre-line` commit pending
    margins (same path also covers `pre` and `pre-wrap`).
  - `<hr>` participates in collapsing on both top and bottom edges.

## Policy
- Link keyboard activation: pointer only.
- URL policy (`mailto:`, custom schemes): `href` reaches the callback unchanged.
- Sanitization: the widget is render-only; the application decides trust and navigation in the callback.
