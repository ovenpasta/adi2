# Architecture

## Core Components

**Adi.Core** (`adi-core.ads`): Foundational types — geometric primitives (`Point`, `Size_2D`, `Rectangle`, `Pixel_Type`), color types (`Color` 0.0-1.0, `Color_8` 0-255), input enums (`Mouse_Button`).

**Adi.CSS_Styles** (`adi-css_styles.ads`): CSS value types and style resolution.
- Length units: `Px`, `Pix`, `Dip`, `Em`, `Root_Em`, `Pct`, `Vw`, `Vh` — `Pix` is one renderer pixel regardless of scale or the `px` → dip mapping
- Property value types for the box model, flexbox, grid tracks and typography; `Color_Value` is `Named`, `RGB` or `RGBA`, and `Named_Color` carries `transparent`, `inherit` and `currentColor` alongside the colour names
- `Style_Rules`: optional/unset values for CSS cascade/override semantics
- `Resolved_Style`: fully concrete with defaults (safe to read directly)
- `Transition_Spec` with duration, easing, and `Property_Set` filter
- `Animatable_Property` enum for targeting specific lerpable fields
- `Normalize_Color` helper for extracting RGBA from any `Color_Value` variant

**Adi.Resolved_Styles** (`adi-resolved_styles.ads`): One store for the resolved styles the runtime holds.
- `Resolved_Handle` names a stored `Resolved_Style`; interning is canonical, so equal handles carry equal values
- `Value` copies one out, `Ref` reads it in place, `Intern` puts one in
- `Layout_Of` gives the layout-affecting properties of an entry, interned on their own, and `Layout_Affecting_Diff` is one equality on that handle
- `Collect` is the one place the store clears, at its cap, raising `Generation`; interning never clears, so a handle keeps naming its value until the next `Collect`
- A handle carries the generation it was minted in, so one taken before a clear reads as the default style rather than as another entry
- A fixed pool of 64 scratch slots holds the styles a transition mints per frame, outside the store
- The pool is `Adi.Slot_Pool`, a generic over a payload and a capacity, instantiated at `Scratch_Cells` and 64; a `Slot` names one hand-out of one slot, so a name from an earlier hand-out reads as absent rather than as the new holder

**Adi.CSS_Parser** (`adi-css_parser.ads`): Runtime CSS loader/parser.
- Loads stylesheets from strings/files into `Part_Style_Array` maps
- Selector kinds: class (`.x`), id (`#x`), tag (`button`)
- Comma-separated selector groups are supported (for example `li, ul, p { ... }`)
- Public APIs: `Has/Styles_For/Apply/Bind` + `_Class`/`_Id`/`_Tag` convenience wrappers
- File watching reload: `Reload_If_Changed`, reapplying to bound widgets
- Parses `transition` with duration (`ms`/`s`), easing, property filter
- `dp` accepted as alias of `dip`

**Adi.CSS_Source** (`adi-css_source.ads`): Dynamic/static style source switcher.
- `Dynamic_Mode`: file-backed, optional auto-reload
- `Static_Mode`: compiled constant style entries
- In `Static_Mode`, repeated entries for the same selector are merged in insertion order
- Single selector bind/apply (`class`, `id`, `tag`) and composite selector-set bind/apply
- `Bind_Class` accepts space-separated class names; styles are merged left-to-right
- Public `Merge_Part_Styles` for combining `Part_Style_Array` values outside the binding system
- Composite specificity: tag < class < id
- `Attach_Window(Source, Window_Handle)`: associates a window with the source so CSS metadata is applied to it on every load/reload: `:root { font-size }` → `Window.Set_Root_Font_Size`. Properties absent from the CSS leave the window unchanged.
- `Begin_Update`/`End_Update` assemble a configuration without publishing it, so bound widgets are restyled once rather than once per step. `Update_Scope` is the scoped form, publishing on every exit path including an exception; generated `Build` procedures use it
- `Tick` reloads dynamic files whose modification time changed. A sheet that fails to parse leaves the bound widgets styled from the last good one, reports through `Success`, and stays watched, so saving a correction reloads from it

**Adi.Widget_Styles** (`adi-widget_styles.ads`): Widget state-based styling.
- States: Normal, Hovered, Pressed, Focused, Disabled, Selected
- Disabled is **inherited**: `Is_Disabled` walks the parent chain, so disabling a container disables all descendants for both interaction and styling
- Style builder pattern (fluent API)
- Widget-state vs part-state scopes (`When_State`/`When_Not` vs `When_Part_State`/`When_Part_Not`)
- Domain state through `When_Property`/`When_Property_Set` and their `When_Not_*` counterparts, from `[severity="critical"]`, `[severity]` and `:not(...)`
- `With_Transition(Duration, [Properties], [Easing])`

**Adi.Widget_Properties** (`adi-widget_properties.ads`): Domain state a stylesheet selects on.
- An application declares properties and values at library level, where elaboration assigns each a dense index. Registration is elaboration-only, so the registry is a fixed set of arrays and a count and allocates nothing
- A widget's assignment and a selector's conditions are both sorted sets of (property, value) index pairs, interned into one store: a widget carries a 2-byte index, and `State_Selector` another
- Interning is canonical, so an index comparison is a set comparison, `Resolved_Cache_Key` keys on the assignment, and two widgets at the same value share the style they resolve to
- The runtime parser resolves a bracket's names against the registry while it builds the selector; a name never declared stops the sheet, where `tools/css_to_ada.py` names the Ada constant and the compiler stops the build

- No built-in visual theme — apps provide explicit styles

**Input events**: `Adi.App.Run` polls SDL and calls `Adi.Window.On_Mouse_Down`/`On_Mouse_Move`/`On_Mouse_Up`/`On_Mouse_Wheel`, `On_Key_Down`/`On_Key_Up` and `On_Text_Input`. The window hit-tests and routes to the matching dispatching primitives on `Adi.Widget`, which take coordinates, button, scancode and modifiers as plain parameters rather than an event record. Raw SDL event records live in `Adi.SDL.Events`.

**Scrolling by keys**: a key goes to the focused widget first; one it does not take (`Takes_Key`: a text widget takes every key, a list or slider its navigation keys, a button Space and Return — a browser's `preventDefault`) then scrolls, as Chromium's keyboard event manager maps it: arrows a line of 40 dp, Page Up/Down and Space a page of 87.5% of the viewport (on macOS the viewport less 40 dp if that is more; Shift+Space up), Home/End to the top or bottom, the steps Chromium's `cc/input/scroll_utils.h` gives; Left and Right go across, and nothing pages across or goes to a side's end. Shift and GUI stop all of them but Space; Alt turns Up/Down into page keys and stops the rest; Ctrl leaves only Home and End. The scroll starts from the focused widget, or, with nothing focused, from where the last press landed (Chromium's last clicked node), and goes to the nearest of it and its ancestors that can still move that way. An app-level key hook that marks the key handled stops both. A widget of an application's own that acts on keys overrides `Takes_Key` to name them; without it, a key it acts on also scrolls the scroller around it. One that takes text names the letter keys: where SDL has a screen keyboard, as on Android, it comes up for a focused widget that takes `SDL_SCANCODE_A`, and for no other.

**Adi.Render** (`adi-render.ads`): Per-renderer context and caches.
- `Render_Context`: bundles `SDL_Renderer_Ptr` with the texture cache and TTF text engine
- Texture cache: reached through `Find_Texture`/`Store_Texture`/`Borrow_Texture`, never handed out — a reference to it could outlive `Destroy`. Budgeted at `Default_Texture_Budget` (64 MiB) of **idle** residency — what the cache retains for reuse, not what the scene may display. Per context and never per process: a texture belongs to the renderer that made it
- `Advance_Frame`: called by `Adi.Window` once per frame that is actually drawn, so idle ticks do not age entries
- Text objects (`Cached_Text`, held in `Item.Cached_TTF_Text`): a `TTF_Text` is made with one context's text engine and names that context by a serial never reused. `Destroy` destroys the ones still held, before the engine; `Text_Object` answers null for one another context made or one whose context is gone, so a widget drawn in another window makes its text there, and one kept past its window drops it without passing it to SDL. An item's text object is its own: `Add_Item` and `Update_Item` do not take one that a value copied from another item carries, so a copy makes its own when drawn
- Owned by `Adi.Window`; threaded through render calls
- Budget and residency are reachable from a window via `Set_Texture_Budget` and `Get_Texture_Stats`, which reports per-kind active/idle/retired bytes; compare `idle_bytes` against the budget, not total residency

**Adi.Render_Device** (`adi-render_device.ads`): What draws a window's pixels.
- `Device`: a limited interface of textures, triangles, textured and filled rectangles, and the clip. Each draw names its blend; a device keeps no drawing state but the clip
- `Adi.Render_Device.SDL.Renderer_Device`: the driver over an `SDL_Renderer`, and where what one SDL backend needs is kept (the software renderer's triangles). `Capability` says what drawing code may ask about a driver
- A `Render_Context` owns its device (`Get_Device`); widgets draw through it. Text (SDL_ttf's renderer engine), `Texture_View` and the window's own calls still use `Get_Renderer`

**Adi.Texture_Cache** (`adi-texture_cache.ads`): GPU textures under a byte budget.
- Budget is bytes, not entries: a blurred shadow runs from under 2 KB to several MB
- Eviction ranks by rebuilding time per byte held; build time is measured by the caller, never guessed
- Standings sit on a floor that rises to whatever was last evicted, so entries lose ground as the cache works rather than as the clock runs
- Callers keep generational `Texture_Handle`s; the SDL pointer is reachable only inside a scoped `Borrow`, which pins the entry against eviction mid-draw
- Eviction takes only **idle** entries — unborrowed and undrawn for more than one frame. A texture the scene is using is never reclaimed: taking it would rebuild it next frame having freed nothing. Total residency therefore exceeds the budget by the working set
- Box shadows are keyed `(Shadow_Texture, blur, corner radius)` — colour and offset are applied at draw time, so one texture serves every tint. Charged `Tex_Size²×4`; `Adi.Widget` times the whole build (mask, surface, upload, mode calls) and passes it as `Build_Time`

`Adi.Widget.Update` calls `Collect` and then compares the generation against the tree it was given, marking the whole subtree dirty on a difference. An `Item` caches its style by handle and only `Apply_Styles_To_Items` refreshes it, which `Update` reaches through `Is_Dirty`. Running the clear at the top of `Update` also puts it ahead of the frame's layout and draw, so no handle goes stale part-way through a frame.

**Adi.Animation** (`adi-animation.ads`): CSS-like style transitions.
- `Part_Transition`: per-widget-part animation state, holding handles and a scratch slot rather than styles by value
- `Start` aims a part at a target and answers `Started => False` when the scratch pool is full, where the part takes its target outright
- `Advance`/`Interpolate`: field-by-field lerp between `Resolved_Style` values, written into the transition's scratch cell
- `Cancel` and a completed `Advance` return the scratch slot
- Easing: Linear, Ease_In (cubic), Ease_Out, Ease_In_Out
- Property filtering: only properties in `Transition_Spec.Properties` are interpolated

**Adi.Image** (`adi-image.ads`): Image resource with surface-based loading and lazy GPU texture creation.
- Raster images are loaded as `SDL_Surface` (CPU memory) by `Adi.Image_Decoder` (wuffada: PNG, JPEG, GIF, WebP, BMP; not AVIF, TIFF or ICO) — no renderer required at load time
- GPU textures are created lazily on first lease and held by the render context's texture cache, so two windows keep two sets
- SVG images store the parsed document and rasterize on demand per `(renderer, size)` tuple
- `Load_From_File(Path)`: loads raster as surface, SVG as parsed document — no renderer parameter
- `Load_SVG_From_String(Source)`: loads SVG markup directly into an image resource
- `Load_SVG_Path(Path_Data, Size, ...)`: builds an SVG image from a single path string
- `Create_From_Surface(Surface)`: wraps an existing `SDL_Surface` — used by raster crop in `Adi.Assets`
- `Get_Surface(Img)`: returns the underlying `SDL_Surface_Ptr` (null for SVG images)
- `Acquire_Texture(Img, Ctx, W, H)`: leases a texture from the context's `Adi.Texture_Cache`, rasterizing or uploading one if none is held. The SDL pointer is reachable only through the returned `Texture_Ref` and only while it lives; the lease pins the entry against eviction and outlives the image with its texture intact; it may outlive the context only as readable bookkeeping with a null texture, since the renderer goes with the context
- `Image_Scale_Mode`: `Scale_Linear` (default bilinear), `Scale_Nearest` (sharp nearest-neighbor), `Scale_Pixelart` (nearest with integer snap, SDL 3.3+)
- `Set_Scale_Mode(Img, Mode)` / `Get_Scale_Mode(Img)`: per-image texture scaling; the mode is part of a texture's key, so a later lease finds or builds one made for it
- `Set_Tintable(Img)` / `Is_Tintable(Img)`: mark/query tintable flag (white-on-transparent, recolored by CSS `color`)
- Freeing an **ungrouped** image leaves its entries resident until budget pressure or context destruction reclaims them. They keep the standing they earned; what changes is that nothing hits them again, so the rising floor overtakes them
- A **grouped** image's textures go when their owner releases the group, in every renderer that holds them, counted as `released` rather than as pressure. `Create_From_Surface` takes the group; the image holds it without owning it, so the group must outlive every image naming it
- Constructors return an `Image_Owner`; `To_Handle(O)` gives the weak `Image_Handle` everything else holds
- `Release(O)`: the last owner frees the image and retires its slot, so every handle to it goes stale at once. An owner also releases on leaving scope; one held in a container is released before it is removed
- Each constructor assigns a `Source_Id` from a counter rather than reusing the image's address, which a later allocation could repeat and so find a dead image's cache entries

**Adi.Assets** (`adi-assets.ads`): Global cached asset loader with scheme-based URI routing.
- Module-level API (like `Adi.Font`) — no instance type, no Window/Renderer dependency
- `Add_Path(Path, Scheme, Flatten)`: register a search directory; if `Scheme` is non-empty (e.g. `"app"`), the directory is only searched for `scheme://path` URIs; empty scheme directories handle plain relative paths. When `Flatten => True`, assets are looked up by basename only — the root of the directory is tried first, then subdirectories are walked depth-first until a matching filename is found
- `Remove_Path(Path, Scheme, Flatten)`: remove a previously registered search directory (must match all three fields)
- `Clear_Paths`: remove all search directories
- `Get_String(Path)`: resolve and read file contents as a string, cached by path
- `Get_Image(Path)`: resolve and load image, cached by path. Supports query-parameter syntax for sprite extraction and scaling:
  - `file.svg?id=name` — SVG sprite: loads/caches sprite sheet via `Adi.SVG_Sprites`, extracts `<symbol>` by id. Result is tintable by default
  - `file.png?x=N&y=N&w=N&h=N` — Raster crop: loads source image, blits rectangle into a new surface via `SDL_BlitSurface`. Coordinates clamped to source bounds
  - `?render=pixelated|nearest|linear` — Sets `Image_Scale_Mode` on the result. Combinable with sprite/crop params
  - Sprite sheets are cached separately by resolved filesystem path and shared across symbols
  - Plain paths without `?` follow the normal `Adi.Image.Load_From_File` path unchanged
- `Get_Animated_Image(Path)`: resolve and load animated image via `Adi.Animated_Image.Load_From_File` (surface-based, no renderer needed), cached by path; returns `Animation_Handle`
- `Clear_Cache` / `Clear_String_Cache` / `Clear_Image_Cache` / `Clear_Animated_Image_Cache`: drop cached entries and destroy what they held. Every handle previously returned goes stale, images and animations alike, so a widget still holding one draws nothing until it reacquires. Image cache clear also destroys sprite sheet cache
- `Invalidate(Path)`: remove one entry from all caches, releasing the owners they held. Handles returned for that path go stale. Also removes all derived `path?...` cache entries and the corresponding sprite sheet cache entry
- URI parsing: `"app://icons/star.svg"` splits into scheme `"app"` + relative `"icons/star.svg"`; plain paths search default directories. Query `?` splitting happens before scheme parsing, so `app://icons.svg?id=home` works correctly
- Path sanitization: rejects `..` traversal, normalizes backslashes, strips leading slashes
- Directories searched in insertion order; first match wins
- CSS `background-image: url(...)` resolves through this module — widgets call `Get_Image(URI)` in `Build_Items`

**Adi.SVG** (`src/svg/adi-svg.ads`): SVG loading/raster API used by `Adi.Image` and HTML image flows.
- `Render_ARGB32` gives pixels; `Tree` gives the document's DOM
- `Adi.SVG_DOM` is the tree: find, walk, read, edit, write back as source. `Adi.SVG_DOM.Drawing`, generic over the canvas, draws it, reading attributes as it goes, so an edit shows at the next draw
- `Adi.VG` (`src/vg`) is the vector graphics under it, a port of plutovg: paths, stroker, FreeType-style coverage rasterizer. An instance of `Canvases` names a target's type and operations (fill, stroke, clips, opacity layers); `Software.Software_Canvas` draws to premultiplied ARGB pixels
- All of it is SPARK, but for `Adi.SVG`, which reads files and decodes images, and the body of `Adi.SVG_DOM.Colors`, which calls `Adi.CSS_Color`. Types own their storage: call `Free`
- Not drawn: text, markers, patterns, masks, filters

**Adi.SVG_Sprites** (`adi-svg_sprites.ads`): SVG sprite sheet loader for icon fonts (e.g. FontAwesome).
- Parses `<symbol>` elements from SVG sprite files, keyed by `id`
- `Load` / `Load_From_String` parse and store all symbols
- `Get_Image` extracts a symbol as a standalone SVG `Image_Owner`
- `Has_Symbol` / `Symbol_Count` for querying available icons

**Adi.Animated_Image** (`adi-animated_image.ads`): Multi-frame animation (GIF, APNG, WebP) through `Adi.Image_Decoder`, per-frame delay, playback controls.
- `Load_From_File(Path)`: loads all frames as surfaces (via `SDL_DuplicateSurface` + `Create_From_Surface`) — no renderer required at load time; GPU textures created lazily per frame on first render
- Callers hold a generational `Animation_Handle` from an `Adi.Handle_Store`; `Destroy` retires the slot, so every copy goes stale together. The raw type is private to the package and its children
- Every frame image joins the animation's `Texture_Group`, so destruction takes its textures out of each renderer that drew them rather than leaving them for eviction
- Playback samples an `Adi.Playback_Clock`, so several widgets drawing one animation advance the single playhead once per tick rather than once per viewer
- Loadable through `Adi.Assets.Get_Animated_Image` for URI-based cached access

**Adi.RLottie** (`adi-rlottie.ads`): Lottie JSON via the rlottie C API.
- `Load_From_File (Path)` or `Load_From_Data (Data, Key)`, the latter for JSON from `Adi.Assets.Get_String`. rlottie caches parsed models by path or Key, so a second load under the same Key gets the first model and ignores its Data
- Loading parses the model only. `Prepare (W, H)` records the size frames will be drawn at; each frame is rasterised when playback first reaches it and kept afterwards, so a loop pays for each frame once. A different extent replaces the frames once the request has stood still for 150 ms
- Every frame image joins its extent's `Texture_Group`, so replacing an extent takes that extent's textures out of every renderer rather than leaving them to be evicted under pressure
- Residency is per renderer but the group spans them: one animation drawn in two windows has frames in two caches, and releasing reaches both
- Callers hold a generational `Animation_Handle` from an `Adi.Handle_Store`; `Destroy` retires the slot, so every copy goes stale together. The raw `RLottie_Animation` is private to the package and its children
- Destroying it releases its frames, so a widget still naming one holds a stale handle and draws nothing. Runs on the render thread
- `Set_Playback_Speed` clamps its multiplier into `Min_Playback_Speed .. Max_Playback_Speed` (0.01 .. 100.0), which keeps the playhead where a `Float` can place it

**Adi.Log** (`adi-log.ads`): Central runtime logging.
- Safe logging entry points: `Write`, `Debug`, `Info`, `Warning`, `Error`
- All logging is a no-op in `release` and `validation` build profiles
- Windows/development: writes to `debug.log` (append/create), avoids GUI-crash risk from missing console handles
- Non-Windows/development: writes to standard output
- Library runtime modules use this instead of direct `Ada.Text_IO.Put_Line`

**Adi.Signal** (generic, `adi-signal.ads`): Multi-subscriber signal/slot mechanism.
- Generic over `Callback_Type` and `Null_Callback`
- `Connect` subscribes a handler, returns a `Connection_Id` for later disconnection
- `Connect_Unique` subscribes only if the same callback is not already active; returns existing ID on duplicate
- `Disconnect(Id)` tombstones a slot; trailing tombstones are compacted
- `Disconnect_All` clears all subscriptions
- `For_Each` generic iterates active subscribers; emit sites instantiate with a local visitor
- Emit-during-modify safe: `For_Each` snapshots length; connects during emit fire next emit; disconnects take effect immediately

**Adi.Dispatch** (`adi-dispatch.ads`): Thread-safe deferred execution queue.
- `Post(Proc)` queues a library-level procedure to run on the main thread next frame; thread-safe
- `Drain` executes all pending procs in FIFO order then clears; called by `Adi.App.Run` each frame
- Re-entrant safe: `Drain` swaps the queue before executing, so `Post` during `Drain` defers to next frame
- `Pending_Count` for diagnostics

**Adi.Handle_Store** (`adi-handle_store.ads`): Generic generational ownership store.
- `Object_Id` (`Index`, `Gen`) with slot `0` reserved as null
- `Register`, `Get`, `Is_Valid`, `Request_Destroy`, `Pump`
- `Pin`/`Unpin` plus `Borrow` (`Implicit_Dereference`) for scoped safe access
- `Get` returns null for a null, stale or out-of-range id, so a handle naming something destroyed degrades rather than raising; `Borrow` is the one operation that raises `Constraint_Error`
- `Is_Valid` is False from `Request_Destroy` onwards, pinned or not: a pin defers the free, not the answer
- Separate instantiations back widgets, context menus, windows, Lottie animations and animated images

**Adi.Owned_Handle_Store** (`adi-owned_handle_store.ads`): the same store with ownership and viewing as two types.
- An `Owner` keeps the object alive and is the only thing that can end it; a `Handle` names it without keeping it
- Owners are counted so they can live in ordinary containers; handles never contribute, so a cache dropping its entry stales every viewer at once
- `Adi.Image` is built on it

**Adi.Font** (`adi-font.ads`): Font loading and caching.
- `Font_Handle` = font family (file path)
- `Font_Attributes` groups family/size/weight/style/decoration
- Sized `TTF_Font` instances cached per `(handle, size)` pair
- Variant-aware cache with `Register_Variant` and fallback probing
- Platform font paths and generic-family candidates selected on `Adi.Build_Target.Platform`, a per-platform spec under `config/`
- A text ends at its first NUL, measured and drawn alike: `Adi.C_Text` hands SDL_ttf a NUL-terminated copy of the bytes before it. Bytes past it are kept and edited as stored, and not shown: a password mask covers the characters before it alone. Copying gives the clipboard the part of the selection before its first NUL; cutting removes the whole selection

#### Face metrics

`Adi.Font.Metrics` answers an open face's ascent, descent, line skip (an
override included) and the size of an "M", read the first time they are
asked for and kept on the face's own record, so they leave with it when
it is evicted; `M_Cell` is the "M". Text inputs and combo boxes size
their character cell from it, and the HTML view its line boxes.

#### Sized-face budget

Each distinct key — family, quantized size, weight, style, decoration,
line skip, wrap alignment, family generation — opens a face of its own,
and every face holds an operating-system handle: a descriptor for one
read from a file, an IO stream for one read from memory. Which keys a
program reaches follows what the user does rather than what the program
declares: a UI scale dragged through its range asks for a face per step
it stops on, an animated `line-height` for another. `Size_Quantum`
collapses adjacent sizes to a half-pixel grain, which lowers the rate and
bounds nothing; `Set_Face_Budget` is the bound.

**What a face is charged.** SDL_ttf reports nothing about a face's
footprint, so `Face_Charge` is measured rather than accounted. Resident
growth per face, over a program that opens faces and shapes text through
them:

| Font | File | Opened | After shaping | After all printable ASCII |
|------|------|--------|---------------|---------------------------|
| Open Sans Regular | 131 KB | 28 KB | 139 KB | 147 KB |
| DejaVu Sans | 760 KB | 67 KB | 310 KB | — |

Neither figure moved with the point size, from 8 px to 100 px. The charge
is 144 KB: a round figure over the 139 KB one string costs and level with
the 147 KB the whole printable ASCII range does, so ordinary text through
a font of the size an interface ships sits inside it. It covers the face
and what SDL_ttf and HarfBuzz build behind it on first use. It follows
neither a font several times larger nor a face whose text reaches further
into one, and it says nothing about the descriptor each file-backed face
also holds — the scarcer of the two resources, and one a charge uniform
per face bounds alongside the bytes.

**The default is 8 MB**, about sixty faces, above what any example
holds, so a program of that shape never pays a reopen and one sweeping a
scale through its range settles here instead of climbing.

**What may be closed.** A face is a candidate only when nothing pins it
*and* it was handed out neither in this render nor the one before. The
pin covers the durable holder: `Item.Cached_Font`, and the `TTF_Text`
built from it that SDL_ttf requires be destroyed before its font is
closed. `Adi.Widget` takes the pin where it sets `Cached_Font` and drops
it where it clears or repoints one — `Render_Text_Item`, `Add_Item`,
`Update_Item`, `Clear_Items`, and widget teardown through `Clear_Items`.
The render distance covers the other kind of holder: a measurement that
takes a raw pointer into a local for the length of one call — every
`Get_TTF_Font` caller outside `Adi.Widget` is of that shape. This differs
deliberately from `Adi.Texture_Cache`, where a pin held across frames is
a documented misuse; a face behind a live text object genuinely cannot be
reclaimed, which is why the budget governs idle residency alone.

The render distance is what keeps a face layout measures through alive
while it opens another, before anything has pinned either.

**When.** `Adi.Window.Render` calls `Advance_Frame` beside
`Adi.Render.Advance_Frame` and before anything reads a face. That is
once per drawn frame *per window*: the font counter is process-wide
where a renderer's cache is per window, so two windows drawing in one
tick advance it twice, and the distance is measured in window renders
rather than ticks. Nothing depends on the difference — the pin covers
what outlives a call, and no caller holds a raw pointer across a render
— and a shorter grace window from more windows only makes eviction more
eager. Eviction also runs at `Set_Face_Budget` and as a face is opened.
A program that never renders holds every face it opens.

**Ranking.** Least recently used, ties broken by opening order. Where
`Adi.Texture_Cache` weighs rebuilding time against bytes, every face is
charged the same figure, so that ratio is constant across entries and
reduces to the recency it breaks its ties by.

**Coupling.** `Natural_Skip_Cache` keys on the font pointer's address, so
a closed face takes its entry with it in the same step — otherwise a face
opened later and landing on the recycled address reads a stale line skip.

**Adi.Text_Buffer** (`adi-text_buffer.ads`): Shared text editing core.
- Line-oriented storage, caret with line/column, selection
- UTF-8 aware navigation and editing
- Undo/redo (200-entry cap), clipboard integration

**Adi.Text_Layout** (`adi-text_layout.ads`): Visual-row layout for text widgets.
- Converts logical lines to visual rows with style-aware wrapping
- Caret/point mapping helpers, column-to-pixel offset

**Adi.Bidi** (`adi-bidi.ads`): Text direction.
- Strong direction of a character by its Unicode bidi class, a text's first strong character
- The direction a run is shaped in (`Shaping_Direction`), handed to SDL_ttf per `TTF_Text`, never set on a shared font
- `text-align` `start`/`end` made physical for a direction

**Adi.Bidi.Algorithm** (`adi-bidi-algorithm.ads`): The Unicode Bidirectional Algorithm (UAX #9).
- Levels of a paragraph of code points or bidi classes (P2-P3 or given, X1-X10, W1-W7, N0-N2, I1-I2); per line, white space reset (L1) and visual order (L2)
- Linear in the paragraph, on the heap, iterative; explicit depth 125, bracket stack 63
- Classes and paired brackets from `Adi.Bidi_Data`, generated from the Unicode Character Database (`DerivedBidiClass.txt`, `BidiBrackets.txt`, `UnicodeData.txt` of one version, fetched by hand) by `tools/bidi_to_ada.py --version <v> <files> src/adi-bidi_data.ads`, which records the sources and dates in the table's header
- Conformance: `tests/src/bidi_test.adb` runs `BidiTest.txt` and `BidiCharacterTest.txt` when `ADI_UNICODE_TESTS` names a directory holding them ([build](build.md#unicode-conformance-files)); all cases of both pass

**Adi.Layout_Util** (`adi-layout_util.ads`): Layout algorithms.
- Box model, edge/border extraction, alignment
- Flexbox layout; the context carries the container's `direction`, and `rtl` mirrors the inline axis
- Grid layout of widgets and documents: `Adi.Grid_Placement` (`adi-grid_placement.ads`). A `Grid_Frame` holds one grid's placement, track sizes and cells while the caller measures its items
- Grid item placement: CSS Grid 8.5, sparse or dense, with implicit tracks
  - Taken cells are a bit set of columns per covered row
  - The auto-placement cursor keeps the columns its window of rows takes as a queue of unions and slides it a row at a time
  - A search costs the rows and words it reads, not the items already placed
- Grid track sizing, either axis: `Size_Tracks` is CSS Grid 12.4 to 12.8 over tracks whose percentages are resolved (`Sizing_Track`) and items' contributions (`Track_Item`), in `Long_Float`. `Track_Space` is a definite size or a min- or max-content constraint, the last with the container's least and most. Cost: the tracks and what the items cover, and a sort of each
- Widget grids: `Grid_Content_Size` measures and `Perform_Grid_Layout` places (`Adi.Widget`, private; the box and the list box use them), by the same placement and sizing. A grid whose height is left to its content grows to its rows
- A widget grid's preferred width counts every item's preferred width, those in `fr` columns too; its minimum counts their minimums, so text wraps when the container is constrained. See `docs/layout_minimums.md`.
- Low-level unit conversion state: `Length_To_Px` scales `dip` by OS DIP scale plus active user UI scale; `Font_Length_To_Px` also applies active text scale. App code should normally change user scaling through `Adi.Window`, not by mutating `Layout_Util` directly.

**Adi.Window** (`adi-window.ads`): Window management.
- Wraps SDL window/renderer, owns `Render_Context`
- Handle-only API: `Create_Window_Handle`, `Window_Handle`, `Destroy`, `Is_Valid`, `Borrow`. `Window_Access` is private to the package.
- A handle that no longer resolves is not an error: procedures do nothing and functions answer the value that means "no window". `Borrow` is the exception and raises, since it exists to produce a usable pointer.
- Windows and their handles belong to the event-loop thread; a worker task goes through `Adi.Dispatch.Post`.
- Overlay hit testing prioritized above root; overlays render after root
- Programmatic focus API: `Set_Focus(Window, Target)` sets focus to a widget in the window root/overlay trees (or clears focus with `Null_Handle`). A target outside the window, hidden, disabled or not focusable is refused and focus stays put; the function form answers whether focus is now on the target. The window's focus is written before `On_Focus_Lost` and `On_Focus_Gained` are called; a focus change made from `On_Focus_Lost`, clearing included, wins over the one under way, and a target disabled or taken out of the window meanwhile does not get the focus
- Resize behavior: `Handle_Resize` marks both root and overlay trees dirty on size changes so overlay-driven widgets (for example dialogs) recompute geometry immediately on the next render pass, without waiting for hover/state events
- Widget part tracking for hover/press; scrollbar hit routing prefers nearest scrollable ancestor
- Tab focus traversal (wraps, Shift+Tab reverse); overlay-scoped when overlays present. A widget holding focusable things that are no widgets, as an `Html_View`'s links, moves among them first (`Tab_Within`, private, through `Adi.Widget.Window_Bridge`)
- A press on an overlay that does not hold the focus, with nothing focusable under it (a context menu, a combo box's dropdown, the layer behind them that closes them), leaves the focus where it is, or where a callback of the press puts it
- Escape closes the uppermost menu, dropdown or dialog; repeated while held, it closes nothing more
- The repeats of a key still held after closing (or hiding) the overlay it was pressed in do not reach `On_Key_Down` behind it; the text a held letter types still does
- Click dispatch on left button release only
- **Touch**: SDL's finger events reach `On_Finger_Down`/`Move`/`Up`/`Cancel`, and the mouse events SDL makes up from touches (`Which = SDL_TOUCH_MOUSEID`) are dropped. The first finger down is followed; others are ignored. A tap (lifted within 8 dp) is a left click at the point it went down, and a second tap within 300 ms at the same spot a double click. After 100 ms at rest the widget under it shows `:pressed`, but the widget sees nothing until the tap completes, so a drag never moves a caret or selects a row. A drag past 8 dp scrolls, on each axis it moves along, the nearest widget under the finger that can still move that way (from `Scroll_Target_At`, chained as for the wheel, upward past containers that cannot), chosen when the drag begins; a drag within about 27° of an axis keeps to it. On release it hands the finger's speed over the last 100 ms to scroll momentum on each axis (`Set_Scroll_Velocity_X`/`_Y`) if it is 100 dp/s or more. A touch on widgets scrolling faster than 50 dp/s stops them and never taps. A rest of 500 ms, counted from the first tick after the finger lands, is a long press: the context menu. Where `Selects_Word_On_Long_Press` (text widgets) it is instead a press held down, delivered to `On_Long_Press`, by default as a double click's: lifted in place it selects the word, dragged it selects from there to the finger, across lines in the editor, and the menu opens on lifting. A `Draggable` widget (the slider) or a scrollbar takes the finger as a mouse drag. The gesture is dropped, completing nothing, on `On_Finger_Cancel`, on `Cancel_Touch` (the app calls it when the window loses focus), or when the same finger id goes down again. The touch state is cleared before widgets hear of a lift. Timers advance in `Tick`; event times measure speed and double taps.
- Overlay state cleanup: `Remove_Overlay` and `Clear_Overlays` take the overlay out of the window, then release hover, pressed and, last, focus when they point into it (losing focus may reach application code, which finds the overlays as they now are), and clear the `State_Hovered`/`State_Pressed` those widgets hold, so an overlay shown again comes back in the state it would have if it had just been built. Hover stops at the subtree's parent: the pointer has not moved, so that ancestor takes over as the hovered widget. `Clear_Widget_Refs_In_Subtree` does the same for one widget's subtree and is what `Destroy` calls before detaching
- **Pixel coordinate space**: windows are created with `SDL_WINDOW_HIGH_PIXEL_DENSITY` and the renderer runs with `SDL_LOGICAL_PRESENTATION_DISABLED`, so `1` render unit = `1` physical pixel. `W.Size`, `W.Geometry`, `Get_Size`, `Actual_Size`, viewport size and mouse-event coordinates (after `SDL_ConvertEventToRenderCoordinates`) are all in physical pixels. The user-supplied `Size_2D` to `Create_Window_Handle` is what SDL receives as the window dimension (logical points on macOS, pixels elsewhere); after creation, `W.Size` is overwritten with `SDL_GetWindowSizeInPixels`.
- **Mouse coordinate space**: `On_Mouse_Down`, `On_Mouse_Move` and `On_Mouse_Up` receive points in **stored layout space** — the same space `Get_Geometry` reports, not zero-based widget-local coordinates. `Map_Window_Point_To_Widget` converts a window point by adding the scroll offsets, on both axes, of every ancestor of the target (the target's own offset moves its children, not itself), so the delivered point falls inside the widget's stored rectangle however deeply it is scrolled. `Geometry_In_Window` and `To_Window_Space` go the other way, for whatever is placed in window space by a widget's position: a combo box's dropdown, MCP's `click_widget` and `scroll` aim. Context-menu coordinates (`Bubble_Context_Menu`) stay in window space: they position an overlay, not content inside the widget. `tests/src/window_resize_safety_test.adb` pins the contract through two nested scroll containers, scrolled on both axes.
- DIP scale refresh from `SDL_GetWindowDisplayScale`; `Active_DIP_Scale` is what the `dp`/`dip` length unit multiplies by, and is the only mechanism for density-independent sizing.
- App-facing scaling API: `Set_UI_Scale` and `Set_Text_Scale` update the active user scales and invalidate the window root plus overlays for relayout/redraw
- CSS-px-as-logical-px opt-in: `Adi.Layout_Util.Set_Px_Maps_To_Dip (True)` makes `Length_To_Px` route the `Px` branch through the same `Amount * Active_DIP_Scale * Active_UI_Scale` formula as `Dip`, so CSS `px` behaves like a browser/Qt logical pixel for the whole app. Off by default — both conventions are first-class; see `docs/css_styling.md` "Treating CSS `px` as logical pixels".
- Widget helper for pre-resolved lengths: `Adi.Layout_Util.Pixels_As_Length (P)` returns a `Dip`-valued `Length_Value` that re-resolves to exactly `P` pixels regardless of the toggle or current scales. Widgets that compute a final pixel size during measurement and need to pass it through a `Length_Value` field (e.g. `Item.Style_Override.Font_Size`) use this to avoid being scaled a second time at render.
- Window state API: `Maximize`, `Minimize`, `Restore`, `Set_Fullscreen` delegate directly to SDL3; `Is_Maximized`, `Is_Minimized`, `Is_Fullscreen` query the live SDL window flags. All have `Window` and `Window_Handle` overloads. SDL may not honor requests on all platforms.
- **Layout-driven minimum size**: with `Set_Enforce_Layout_Min_Size` (default on) the window minimum is `Effective_Min_Size (root)`, the smallest the content can be squeezed to at any width, including an explicit `min-width`/`min-height`. It does not depend on the current width, so it holds still while the user drags. It is computed in pixels, capped to the display's usable bounds (`SDL_GetDisplayUsableBounds`), and passed to `SDL_SetWindowMinimumSize` in window coordinates (pixels divided by `SDL_GetWindowPixelDensity`) only when it changes. The window manager may still make the window smaller: the root is then laid out at the minimum and clipped by the window, never squeezed below it. Its height also covers what wrapped content needs at the root's width, capped to the display. A stylesheet with an `@media` on the size turns it off (`docs/css_styling.md`, Media Queries). With enforcement off the minimum is 1×1 and the root follows the window.
- Deterministic teardown: widget trees are destroyed before SDL resources in `Finalize`; public `Destroy` invalidates window handles through the store. It carries on past an exception from a tree's teardown and raises the first at the end; a nested `Destroy` of the window does nothing, `Set_Root` and `Add_Overlay` meanwhile raise `Tree_Busy`, and a tree left standing (`Storage_Error`) keeps the window there to destroy again ([handle_ownership.md](handle_ownership.md))
- Callback-safe destroy: destroy requests made during active window callback dispatch are queued and applied by `Pump_Window_Store` after dispatch unwinds.
- **Graphics device resets**: SDL reports one by an event, never by a failed call. Each window watches for its own (`SDL_AddEventWatch`) and `Pump_Window_Store`, which every frame loop calls, makes it good outside any callback. After `RENDER_DEVICE_RESET` or `RENDER_DEVICE_LOST` the window gets a new renderer and `Render_Context`, its budget kept, and textures and text objects are built anew as they are drawn. SDL chooses the renderer as for a new window: it may be the software one until the application restarts, and a first choice that fails drops the driver `Prefer_Render_Driver` set. With none to be had, `Adi.SDL.SDL_Error` leaves the loop once the other windows are recovered. `RENDER_TARGETS_RESET` is a redraw. What the application made with the renderer is its own to make again, in a `Connect_Device_Reset` handler: called once the window can draw, before its next frame. A texture it gave a `Texture_View` before that is reported by `Last_Error`.
- Debug: `ADI_DEBUG_LOOP=1` for tick/render diagnostics

**Adi.App** (`adi-app.ads`): Application entry point, main loop, frame timing (`Adi.Clock`), `Set_Target_FPS`.
- `Add_Window (A, W : Window_Handle)`; the main window is held as a `Window_Handle`
- Each frame drains `Adi.Dispatch`, then pumps the widget, context-menu and window stores

**Adi.Clock** (`adi-clock.ads`): Monotonic program clock (`Time`, `Time_Span`, `Now`, `Sleep_Until`) — the single seam between library timing and the platform. Native body wraps `Ada.Real_Time`; WASM builds substitute an SDL-ticks body (`wasm/README.md`).

## Widgets

**Adi.Widget** (`adi-widget.ads`): Base abstraction.
- Ownership is store-backed with generational `Widget_Handle`; typed handles wrap the same store IDs.
- Scoped borrow API: `Borrow (Widget_Handle) return Widget_Ref` (`Implicit_Dereference`) pins while in scope.
- `Widget_Access` and `Resolve_Handle` are private to `Adi.Widget`. Outside code holds handles and reaches a widget through `Borrow`; a widget type defined outside the library is registered through `Adi.Widget.Extension`.
- Construction: each library widget package registers a setup procedure for its own type by instantiating the private `Setup_Level` (a generic widget's body does so per instance, and an instance inside a subprogram withdraws it on leaving). `Register_Widget` runs the levels from `Widget`'s down to the widget's type, following `Ada.Tags.Parent_Tag`, then the public null `On_Created`, with the widget pinned; if any of them raises, the widget is destroyed before the exception propagates. A level sets flags and builds what the type owns (a combo box's popup); a `Create_Handle` applies its parameters after. `Extension.New_Widget` stops there, so a derived type starts as its parent's `Create_Handle` leaves it, and application code cannot add a level. A text field's context menu is built on its first context-menu request.
- `Adi.Widget.Window_Bridge` carries the destroy notification to `Adi.Window`, which `Adi.Widget` cannot name directly.
- `Destroy` tears a subtree down without recursing, marking each widget as it reaches it: a `Destroy` within the subtree does nothing, a change of its children, or making one a root or an overlay, raises `Tree_Busy`, and an exception from `On_Destroy` is raised again once the teardown is over (later ones logged). `Storage_Error` stops it, leaving what is left unmarked and destroyable.
- A widget has one parent: `Add_Child`, `Set_Parent` and `Stack.Add_Page` of one that has a parent take it out of that parent first and put it last, under the same parent too. A widget cannot go under itself or a widget below it (`Program_Error`, the tree left as it was). A widget has one place: a window's root or overlay is no child, a child no root or overlay, and a root or overlay no other one, in its window or another (`Program_Error`, the tree and the windows left as they were). A window marks the widgets it holds through `Adi.Widget.Window_Bridge`, so the check reads one flag. `Stack` keeps its pages and `List_Box` its rows by handle and counts one only while it is still a child; a row destroyed or moved away stays a slot that takes no room until `Clear_Rows`.
- An operation reached through a handle borrows for the length of its own call when that call can reach an application callback, so a callback is free to destroy the widget whose call it is running under: the slot is retired when the call unwinds. `docs/handle_ownership.md` lists which operations pin and why the rest do not need to.
- `Stack.Add_Page` gives a page one id: the page shown stays shown, under its new id, and `Page_Changed` is emitted when the page shown or its id changes. While the active page is gone `Get_Active` still names its id, nothing is shown, and the next page added is. A page put back with plain `Add_Child` is an ordinary child; a stack shows its active page only.
- Part system: `Main_Part`, `Indicator_Part`, `Label_Part`, `Text_Part`, `Icon_Part`, `Cursor_Part`, `Selected_Part`, `Scroll_Part`, `Knob_Part`, `Scroll_X_Part`, `Knob_X_Part` (the bar across, taking the bar down's style while it has none of its own), `Items_Part`, `Any_Part` (the fallback a part with a style of its own overrides) and `Custom_Part` (one slot for a widget outside the library)
- Item system: `Panel_Item`, `Text_Item`, `Image_Item`
- Flags: `Clickable`, `Focusable`, `Scrollable_X`, `Scrollable_Y`, `Draggable`, `Visible`. Each is a declaration its owner makes and only its owner changes; layout and rendering read them. Whether a widget scrolls on an axis is `Is_Scroll_Enabled_X` or `Is_Scroll_Enabled_Y`, which answers from that axis's flag its type or its application gave it — `List_Box` and `Text_Editor` set `Scrollable_Y` at construction — or from an `overflow-x` / `overflow-y` its stylesheet scrolls (`auto`, `scroll`), so a sheet that changes what it says changes what the widget does. That is the question the wheel routing, the scrollbar geometry and the sizing paths all ask, each for its own axis. A separate private dispatching primitive, `Clips_Own_Content`, marks widgets that scroll their own content without being scroll containers — text inputs, and value inputs by inheritance. It clips only the parts the widget scrolls (`Text_Part`, `Cursor_Part`, `Selected_Part`) on both axes, so a floating `Label_Part` sitting above the border still draws. It is the equivalent of a browser's user-agent `overflow: hidden` on an input, and being private a stylesheet cannot switch it off.
- Visibility model:
  - Hard hide (no layout/render/input): `Visible=False` or main-part `display:none`
  - Soft hide (layout kept, paint/input suppressed): `visibility:hidden|collapse`
  - `visibility` follows CSS-style inheritance during tree traversal (descendant `visibility:visible` can override hidden ancestor)
  - Part-scoped `display:none` removes that part from internal part layout/rendering; part-scoped `visibility:hidden` keeps layout slot but does not paint
- Inherited disabled: `Is_Disabled` returns True when any ancestor has `State_Disabled`; `Get_States` injects the inherited flag so CSS `:disabled` styles apply to descendants; `Set_Disabled` bumps `Style_Version` and marks all descendants dirty so `Apply_Styles_To_Items` re-resolves inherited disabled styles immediately
- Abstract: `Build_Items`, `Layout`; Concrete: `Render_Items`, `Render_Tree`, `Update_And_Render`
- Size calculation: `Measure_Content` (dispatching) returns preferred content size; `Get_Min_Size` (dispatching) returns the minimum the widget *demands* — explicit CSS `min-width`/`min-height` only, a percentage counting as zero because the widget does not know its containing block (block layout resolves it there; a flex item gets no minimum from it) — while `Get_Content_Min_Size` (dispatching, default zero) reports how small its content can be squeezed. `Effective_Min_Size` combines them the way containers need: an explicit `min-width`/`min-height` *replaces* the automatic contribution rather than flooring it, so `min-width: 0` really does let an item shrink past its own content. Left automatic, the contribution is the content minimum, dropped to zero on an axis whose overflow is not `visible` (that axis shows its content a piece at a time, so it needs room for none of it) and otherwise capped by a definite declared size — CSS's specified size suggestion. A percentage caps only where a container size is known to resolve it against; the flex main axis passes one, `Effective_Min_Size` does not. `Adi.Widget.Box` and `Adi.Widget.Stack` both aggregate that, so a child cannot force its parent wider than the size it declared; `Get_Preferred_Size` (`Widget'Class`) returns CSS `width`/`height` or falls back to `Measure_Content`, except auto-width with scrolling enabled on either axis (`Is_Scroll_Enabled_X` or `Is_Scroll_Enabled_Y`) uses the min-width + chrome floor, and auto-height with vertical scrolling enabled (`Is_Scroll_Enabled_Y`) uses the min-height + chrome floor
- Shared overflow scrolling with scrollbar parts — scroll offsets applied at render time via `Render_Context.Scroll_X` and `Scroll_Y`, not by shifting child geometries; hit-testing reverses them. Across there is an offset, a wheel, momentum and touch but as yet no scrollbar: the offset is zero at the inline start and negative right to left (`Get_Scroll_Min_Offset_X`, CSSOM `scrollLeft`), and the extent is how far the descendants' boxes reach (`Get_Scroll_Content_Width`). The window sends each wheel axis to the nearest widget under the pointer that can still move that way, and what its offset does not take of a notch to the next one up (CSS Overscroll Behavior's `auto`: scroll chaining), so a row scrolling across inside a page scrolling down takes `x` and passes `y` up, and an inner list at its end passes the wheel to the page; a widget scrolling on the axis with nothing to scroll is passed over; `Map_Shifted_Wheel` turns a vertical wheel across while Shift is held, as SDL leaves it vertical. Two override points let an item-only / virtualised widget participate without populating `W.Scroll_Content_H` from child geometries:
  - `Get_Scroll_Content_Height (W : Widget) return Pixel_Type` — dispatching primitive; default returns the cached `W.Scroll_Content_H` written by `Update_Shared_Scroll_Layout` from children. Override to report a virtual document size (e.g. `Total_Rows * Line_Height` for a hex/log viewer over 1M+ rows).
  - `On_Scroll_Changed (W; Old_Offset, New_Offset)` — dispatching hook fired by `Set_Scroll_Offset_Y` after a real change (no-op writes do not fire), with the post-clamp `New_Offset` the widget actually holds. Override to recycle / refill an item pool when the visible window moves, instead of polling from `On_Tick`.
  - `Connect_Scroll_Changed` / `Disconnect_Scroll_Changed` — library-wide multicast fired from the same place, for observers outside the widget that scrolled. Used by combo boxes to re-anchor an open dropdown: dropdowns are window overlays placed during layout, and scrolling only marks rendering dirty, so nothing else would move them. The observer receives the scrolled widget as `access Widget'Class` rather than a handle, since it fires for every widget including ones never registered in the store, and the pointer chain (`Get_Parent`) is what an observer can filter on in that case. The signal object itself is private; connect through the wrappers.
- Context menu hook with ancestor bubbling
- Per-part transitions; `Tick_Animations` advances each frame — layout-affecting properties (`padding`, `margin`, `border-width`, `font-size`) trigger relayout; visual-only properties trigger repaint only
- A tick descends into a widget while it or something under it wants one. `Request_Tick` raises that along the whole parent chain, so a widget wanting a tick is reachable from every root above it, and a widget's own tick lowers it having asked its transitions, its scrolling and its subtree what is left. `Mark_Dirty` and `Mark_Render_Dirty` raise it on the walk they already make, and `Apply_Styles_To_Items` raises it where a transition starts. An overriding `On_Tick` with work of its own calls `Request_Tick` where that work runs, as the three animation widgets do; `List_Box` and `Text_Editor` override it to scroll and nothing else, which the scroll answer already covers. A type registered through `Adi.Widget.Extension` is ticked always, the library having no way to ask a type it never saw
- Style-aware state invalidation with relevance masks: `Widget_Style` tracks which `Widget_State` values appear in any rule selector; `Set_State`/`Set_Part_State` skip style recomputation for states no rule references
- Style versioning: `Style_Version` counter incremented on state/style changes; `Apply_Styles_To_Items` skips work when version unchanged and no animations active
- `On_Tick(DT)` per-frame hook
- Image rendering: `object-fit` modes (Fill, Cover, Contain, None, Scale_Down), rounded clipping
- Label icon sizing honors `Icon_Part` `width`/`height` styles in both measurement and layout
- Label text Y-offset honours CSS `vertical-align` on the label part: `baseline`/`top` (default) pins text to the top of the assigned slot, `middle` centres it, `bottom`/`text-bottom` pins it to the bottom. The slack is `slot_height − measured_text_height`
- A widget whose size is a design decision takes it from CSS alone. `Adi.Widget.Button.Switch` measures from its `::knob`: two knobs wide and one high, plus the knob's margins and the track's padding and border, an unsized knob width following its height as the knob is drawn. An axis neither the knob nor the switch (`width`/`height`) sizes measures 0, which is what makes the missing rule visible

**Text_Input**: Single-line editor using `Text_Buffer`. Horizontal scroll, caret, selection, context menu. Double-click word select, triple-click select all.
- `Min_Visible_Chars` (default 20): controls the preferred width as a character count. The input does not grow with its text content; long text scrolls horizontally. Set via `Set_Min_Visible_Chars`, query via `Get_Min_Visible_Chars`. Width is computed as `char_width("M") × Min_Visible_Chars` plus padding/border.
- **Password mode**: `Set_Password_Mode`/`Is_Password_Mode` masks each codepoint of the buffer with `Password_Character` (a `Code_Point`, U+2022 BULLET `•` by default, set with `Set_Password_Character`; `No_Echo` shows nothing as the user types, and a click puts the caret at the end of the text). The buffer itself is unchanged, so `Get_Text` still returns the real text. Clipboard export is suppressed: Ctrl+C / Ctrl+X are no-ops and the context-menu `Cut` / `Copy` items are disabled while password mode is on; `Paste` is unaffected. A screen keyboard is told that it is a password (`Takes_Password`), so it neither suggests nor learns words; a change of mode reaches it when the field next gets the focus or a tap. Double-click falls back to `Select_All` so word boundaries cannot leak the underlying structure. XML grammar exposes `password-mode` and `password-character` on `<text-input>`.

**Text_Editor**: Multiline editor using `Text_Buffer` + `Text_Layout`. Vertical scrollbar, visual-row navigation, word/line selection.
- **Read-only mode**: `Set_Read_Only`/`Is_Read_Only` blocks keyboard editing (insert, delete, backspace, return, tab, undo, redo, cut, paste) while allowing navigation, selection, and copy. Context menu disables undo/redo/cut/paste items when read-only.
- **Append_Text**: Appends text at end of buffer without moving caret or disturbing selection. `Record_Undo` parameter (default `True`) controls undo history; `Text_Editor.Append_Text` passes `not Read_Only` so log-viewer mode skips undo snapshots. When `Record_Undo => False`, the redo stack is still cleared to prevent stale redo entries from overwriting appended content.
- **Scroll_To_End**: Deferred scroll consumed after scroll metrics are computed but before visible-row culling, so geometry is current on the same frame.

**List_Box** (generic over row widget): Selection modes (None/Single/Multi/Range), anchor-based range, inertial scrolling, style-driven scrollbar; a row hidden with `Set_Visible` takes no height, no gap, no hit target and no keyboard stop.
- **Grid layout mode**: CSS `grid-template-columns` activates grid layout (e.g., `repeat(3, 1fr)` for 3 columns). Gap between rows/columns comes from CSS `gap`/`row-gap`/`column-gap`. Layout is `Adi.Grid_Placement`'s, as in a box.
- **Grid keyboard navigation**: Left/Right arrows move between columns (±1 item), Up/Down move between rows (±N items). PageUp/PageDown jump by visible-rows × columns. Home/End go to first/last item.
- **Grid hit-testing**: Click detection uses the cell rectangles layout cached in `Cell_Rects`.
- **Scrolling**: Vertical scrolling works in both modes. `Ensure_Row_Visible` uses cached cell positions to scroll the correct row into view.
- **Preferred height policy**: With auto height, preferred height is bounded by min-height + chrome floor (not total row content height), since list-box scrolling is internal.

**Combo_Box**: Dropdown using Main/Text/Indicator/Icon parts + List_Box overlay popup.
- **Keys**: Up, Down and Return open the dropdown at the selected row. In it, the list's keys move the highlight, Return and keypad Enter choose the highlighted row, and Escape closes it, the value as it was.
- Items are stored as `Combo_Item` records `(Text, Icon, Data)`. `Icon` is an `Adi.Image.Image_Handle`
  shown in the selected-item display (`Icon_Part`) and in each popup row (via `Label.Set_Icon`).
  `Data` is an `Item_Data_Access` — a borrowed reference to any user-defined tagged type derived
  from `Item_Data`; the combo box never frees it.
- **`Add_Item`**: `Add_Item (W, Text [, Icon] [, Data])` — both widget and handle overloads;
  `Icon` and `Data` default to `null`.
- **Read accessors**: `Get_Item_Icon (W, Index)`, `Get_Item_Data (W, Index)` index into the
  stored vector (1-based; out-of-range returns `null`). `Get_Selected_Data (W)` returns
  `Data` for the currently selected item (`null` when nothing is selected). All have
  corresponding handle overloads.
- **Icon layout**: the `Icon_Part` flex item follows the same sizing rules as `Label.Icon_Part`:
  CSS fixed width/height via `Size_To_Px`, aspect-ratio preservation when only one dimension is
  fixed, intrinsic fallback. The icon item is created as a 4th render item (`Icon_Idx = 4`);
  `Build_Items` hides it (`Image_Source := null`, zero geometry) when no icon is selected.
- **CSS**: style `::icon` on the combo selector to control icon size, alignment, or display.
  `display: none` on `::icon` suppresses the icon part entirely.

**Dialog**: Modal overlay with backdrop, title/message/buttons, dismiss policies, button presets. Supports custom content via `Set_Content` which replaces the built-in message label with an arbitrary widget tree (pass `null` to restore the message label). The panel resolves `min-width`, `max-width`, `min-height`, `max-height`, and `margin` from CSS — margin shrinks the centering viewport, size constraints cap the panel dimensions.
- Handle-first internals: all sub-widgets stored as typed handles (`Box_Handle`, `Label_Handle`, `Widget_Handle`). Full handle API via `Dialog_Handle` (`Create_Handle`, `Set_Title`, `Set_Message`, `Add_Button`, `Show`, `Hide`, `Connect_Result`, style setters, etc.).
- Result callback signature: `(W : Widget_Handle; Button_Index : Natural; Button_Text : String)`.
- Default/primary button API:
  - `Set_Default_Button(Index)` marks the default action (`0` clears; out-of-range nonzero indices are stored and take effect once a button exists at that index)
  - `Get_Button_Handle(Index)` returns a `Button_Handle` for per-button customization; `Get_Button_Row_Handle` returns the `Box_Handle` holding them
  - Presets auto-mark natural defaults (`OK`/`Yes`)
- Focus behavior:
  - `Show` auto-focuses the default button when a valid default index exists
  - Callers can override immediately with `Adi.Window.Set_Focus(...)` after `Show`
- Style behavior:
  - Normal button style: per-dialog `Set_Button_Style` > package default `Set_Default_Button_Style` > empty styles
  - Primary button style: per-dialog `Set_Primary_Button_Style` > package default `Set_Default_Primary_Button_Style` > resolved normal style
  - Style application is explicit for every button on each re-evaluation, so changing default index cannot leave stale primary styling on demoted buttons

**Stack** (generic over `Page_Id` enum): One visible child at a time, type-safe page switching, binds to `Button.Options`.
- Measurement/min-size is derived from participating pages (visible + `display != none`), so inactive pages do not inflate preferred/min size.

**Slider** (generic over numeric type): Draggable track+knob control. Core implementation in `Slider_Impl` (generic with `private` type + formal functions), thin wrappers `Slider` (`digits <>`) and `Integer_Slider` (`range <>`). Uses Main/Indicator/Knob parts. Supports horizontal/vertical orientation, step snapping, keyboard (arrows/Home/End) and mouse wheel input. All event handlers guard against `Is_Disabled`. CSS `:disabled` rules must target each part (`::main`, `::indicator`, `::knob`) since opacity is not inherited across parts.

**Value_Input** (generic over numeric type, derives from `Text_Input`): Numeric text field with input filtering, clamping, and formatting. Core in `Value_Input_Impl`, wrappers `Value_Input` (`digits <>`) and `Integer_Value_Input` (`range <>`). Filters non-numeric keystrokes, parses on Enter/focus-lost, steps with Up/Down/PageUp/PageDown and the mouse wheel, from the number in the text.

**Animated_Widget**: Unified animated image/Lottie display. Child package `RLottie` isolates rlottie coupling.

**Html_View**: Documentation-oriented HTML widget (`Adi.Widget.Html_View`).
- Internal parse model uses `Element`/`Text`/`Break` nodes with permissive malformed HTML recovery
- Per-element cascade is deterministic: `defaults < tag < class < id < inline`
- Line-box layout keeps ascent/descent/baseline local to each line to avoid cross-block metric leakage
- Line finalization applies `text-align` (including `<center>` default centering)
- Block flow applies per-element margin/padding in the html layout pass
- Optional content scale API (`Set/Get_Content_Scale`) scales absolute/content units without changing `%`/`vw`/`vh` fit semantics
- Html `vw`/`vh` resolve against the html content viewport (normal widget `vw`/`vh` resolve against SDL window size)
- `:root` metadata is host-scoped to each `Html_View`: the widget stores its own root font size for `rem`, and parsing embedded/linked css does not mutate global parser root-font state
- Hyperlink interaction through the `Link_Click` signal (`Connect_Link_Click`) with clipping-aware hit regions from final laid-out runs
- Resource loading is callback-driven: `Set_On_Load_Asset_Result` for `img`, `Set_On_Load_Resource` for linked stylesheets
- Embedded `<style>` and callback-loaded `<link rel="stylesheet">` are parsed with `Adi.CSS_Parser`
- Standard inline SVG blocks are supported (`<svg ...><path .../></svg>`) and rendered as inline image items
- Block elements emit styled panel items, so element `background`/`border` styles are visible in Html_View output
- A document's `<meta http-equiv="refresh">` is reported by `Get_Refresh`, read by `Adi.HTML_Refresh` (`adi-html_refresh.ads`: the content parsed as HTML's shared declarative refresh steps read it), never followed by the view

**Context_Menu** / **Text_Context_Menu**: Popup overlay menu; shared factory for Undo/Redo/Cut/Copy/Paste/Select All.
- **Keys**: the list's keys move the hover from entry to entry, past disabled ones, and the pointer takes it back when it moves; Return and keypad Enter choose the hovered entry; Escape closes the menu.

**Texture_View**: Blits a texture the application drew with OpenGL, Direct3D, Vulkan or the CPU, adopted by name or address or uploaded from pixels. `docs/texture_view.md`.

## Widget Rendering Pipeline

1. **Build**: `Build_Items` creates `Item` records
2. **Style**: Each item either resolves from `Part_Kind` via widget states or uses an explicit per-item style override
3. **Layout**: Calculate geometry for widget and children
4. **Render**: Draw items via `Render_Context`
   - Rounded borders: annulus ring + background fill
   - Non-rounded: per-edge fills (asymmetric widths/colors supported), each a pixel wide at least, the left and right over the top and bottom ones at the corners (`Render_Square_Edges`, outlines too). With a translucent edge they are cut on whole pixels instead, edges of different colours meeting on the corner's diagonal, so no pixel is painted twice or left bare
   - What draws sets its own blend mode, from the colour where it fills rectangles (`Fill_Rects`): nothing depends on what the drawing before left set
   - Overflow clipping follows CSS (`visible` = no clip, `hidden/scroll/auto` = clip)
   - For clipped containers, descendants are skipped when the effective clip region is non-positive
   - Items draw in the order built (`Z_Order` is not read). An item with `Has_Clip` draws only inside its own `Clip` (same space as `Geometry`), narrowed by the widget's clip
   - Text positions snapped to integer pixels
   - Font hinting: `TTF_HINTING_LIGHT_SUBPIXEL`
   - `underline`/`line-through`/`overline` are drawn by `Adi.Widget` rather than SDL_ttf's renderer text engine, which fills them white; the upstream patch is under `deps/issues/`
   - The tree does not change under layout, measuring or drawing: `Destroy`, `Add_Child`, `Remove_Child` and a window's overlay calls raise `Tree_Busy` while `Layout_Tree`, `Layout`, `Render_Tree`, a measure through a handle of a widget with children or a window's measure of its minimum size walks the tree they would change ([handle_ownership.md](handle_ownership.md)); the update, rebuild and tick walks allow it
   - An exception while drawing leaves the renderer's clip, the context's scroll and the items' geometry as they were found (`Render_Tree`, `Render_Items`, image items), then propagates; a widget may catch it in its `Render_Content`, as `Html_View` does (its failure policy)
   - Coordinates and extents handed the renderer as integers saturate at `Adi.Core.Max_Device_Coordinate` (`Device_Round`, `Device_Floor`, `Device_Ceiling`)
   - Box shadows draw a cached texture as a nine-grid, in one mesh that leaves out the box: straight sides are cut on whole pixels, corners row by row with a one-pixel fade, and all of it to the visible area (SDL's software renderer scales a texture crossing the viewport's edge through a surface the size of its whole destination, and truncates a fractional source); past `Adi.Shadow.Max_Radius` the texture is built scaled down and its corners drawn scaled up

Render scheduling note: relayout runs only when layout/geometry is dirty (`Mark_Dirty`); pure visual updates (state changes, scroll-offset, visual-only animations) use `Mark_Render_Dirty` for repaint without forcing full tree relayout.

**State-change dirty classification** (`Set_State` / `Set_Part_State`): when a state flips, the runtime compares the old and new resolved styles via `Widget_State_Style_Effect` / `Part_State_Style_Effect`, which return `Diff_None` / `Diff_Render_Only` / `Diff_Layout_Affecting`. The comparison is on handles: equal handles are equal styles, and `Adi.Resolved_Styles.Layout_Affecting_Diff` is one equality on the layout handle behind each. The result picks the cheapest valid invalidation: `Diff_None` → no work; `Diff_Render_Only` → `Mark_Render_Dirty`; `Diff_Layout_Affecting` → `Mark_Dirty`. `Adi.CSS_Styles.Layout_Affecting_Properties` covers the layout surface (border, padding, margin, width/height, min/max, font, line-height, text wrap, white-space, display, position, inset, overflow, flex-*, grid-*, gap).

**Debug stats overlay**: `Set_Debug_Stats(True)` enables a 2-line HUD showing frame number, FPS, per-stage timing (Update/Layout/Draw/Present in microseconds), layout count, layout trigger reason, style cache hit ratio, per-widget and global memo (`S:hits+memo/total`), layout call/skip counts (`LC:calls+skips`), and preferred-size cache ratio (`P:hits/total`). Renders only when the scene is already being redrawn — does not force extra frames.

### Layout Caches

**Resolved style caching and evaluation** (`Get_Resolved_Part_Style` / `Get_Part_Style_Rules`):
- A `Widget_Style` is a four-byte handle into the store `Adi.Widget_Styles` keeps, so a widget's fourteen part styles are 112 bytes and every layer above carries handles rather than rule sets.
- Rule evaluation order is prepared once per interned style (effective priority: explicit `Priority`, else selector `Specificity`; stable source-order tie behavior). Runtime resolution reuses this prepared order and avoids per-call rule sorting.
- Per-widget cache remains in place for hot repeated accesses, keyed by style version + effective widget state (`Get_States`) + part state, with per-part entries invalidated when widget-level key changes.
- Both caches hold a `Resolved_Handle` into `Adi.Resolved_Styles` rather than a `Resolved_Style` by value, which takes a widget's fourteen per-part entries from 11,760 bytes to 112.
- A global resolved-style memo adds a second cache layer across widgets. Its key includes:
  - effective part handle
  - effective main-part handle (for sub-part inheritance cases)
  - packed effective widget states
  - packed part states
  - packed main-part states
- On global-cache overflow (`32k` entries), the cache is cleared (deterministic bounded-memory policy). It is cleared too when the store's generation moves, since its handles then name entries the store has let go.
- Cache writes use `'Unrestricted_Access` on the read-only `Widget'Class` parameter; the caches are memoization and change nothing observable.

**Epoch-based layout deduplication** (`Layout_Tree` / `Layout_Child`): A global `Current_Layout_Epoch` counter increments once per `Layout_Tree` call via `Bump_Layout_Epoch`. The public `Layout_Tree` bumps the epoch then delegates to a private `Layout_Tree_Impl` for the recursive descent, so every external call (root, overlay, or dialog subtree) gets a fresh epoch and recursive children share it. Containers (flex, grid, list_box, stack) call `Layout_Child (Child)` rather than bare `Layout (Child)`, which stamps `Child.Last_Layout_Epoch := Current_Layout_Epoch`; when `Layout_Tree_Impl` later recurses into those children, it skips the `Layout` call if the epoch matches. `Bump_Layout_Epoch` wraps to 1 at `Natural'Last`, past the default `Last_Layout_Epoch := 0`.

**Measurement cache**: Each widget remembers what it demands (`Get_Min_Size`), the least its content takes (`Get_Content_Min_Size`) and what it prefers (`Get_Preferred_Size`, `Measure_At_Width`), the last two at the last width asked too, so nested containers measure each widget a few times a layout. The key is `Measure_Key`: `(Current_Layout_Epoch, Last_Layout_Epoch, Style_Version, Content_Version, Get_States(W), Geometry.Width, Geometry.Height)`. The cache is pass-scoped (valid within one layout epoch) and mutation-keyed (invalidated by style changes, content changes, state changes, or geometry changes). `Content_Version` is a per-widget counter bumped by `Mark_Dirty` (which `Set_Text`, `Add_Child` and the like call), so it catches content mutations that leave `Style_Version` alone. Its epoch starts at `Natural'Last`, so nothing hits before the first `Layout_Tree` call.

**Version bump helpers**: `Bump_Style_Version`, `Bump_Layout_Epoch`, and `Bump_Content_Version` are private procedures that handle `Natural'Last` wraparound; layout epoch and content version wrap to 1, past their default init values.

**Performance counters**: `Reset_Perf_Counters` / `Get_Perf_*` functions in `Adi.Widget` track style resolves, layout calls, layout skips, preferred-size calls, preferred-size cache hits, and the widgets a tick reached, per frame. A style resolve ends in exactly one of three counters — a per-widget cache hit, a global memo hit, or a full cascade — which together partition `Get_Perf_Style_Resolves`. A frame's counters open where the frame before it closed, so its figures cover the events dispatched between the two draws and the animation tick as well as its own update, layout and drawing — a state change resolves two styles per part it touches, and belongs to the frame that draws its result. A tick that draws nothing closes its own window, so an application that redraws on demand does not hand the next frame it draws every idle tick it spent. `Frame_Stats` and the MCP `perf_stats` command report the same numbers as the debug stats overlay.

### Width-Aware Measurement (Text Wrap)

A `Layout_Tree` pass is **measure → assign → recursive-layout** in a top-down sweep, and a wrapping widget's height depends on the width the assign step is about to give it — a question it cannot answer while it is being measured.

Two primitives answer the two different questions:

- `Measure_Content` — the unconstrained (max-content) size. Geometry-independent: consulting the widget's current width makes the width it was given last pass the width it asks for next pass, which ratchets in one direction only.
- `Measure_Content_At_Width (W, Assigned_Width)` — the same measurement with the assigned *outer* width known. Dispatching, defaults to `Measure_Content`, and overridden by widgets whose height depends on their width. It is a query: it must not change observable layout state (internal memoisation is fine — an answer must not commit the widget to it).

`Measure_At_Width` is the non-dispatching wrapper around the second, applying CSS sizing on top exactly as `Get_Preferred_Size` does for the first: a definite declared width or height wins over what the content measured. A percentage size is left alone — it resolves against a container this query knows nothing about.

Minimums are width-dependent for the same reason, and have the same pair:

- `Get_Content_Min_Size` — the widthless content minimum. Geometry-independent for the reason above: a wrapping widget with no width to measure at reports its unwrapped minimum rather than reading back the width it happened to carry, which would make every answer one pass late.
- `Get_Content_Min_Size_At_Width (W, Assigned_Width)` — the same minimum at a known width. Dispatching, defaults to `Get_Content_Min_Size` (dispatching through `Widget'Class`, so a widget that overrides only the widthless form is still heard), overridden by `Label`, `Box` and `Stack`.

`Effective_Min_Size_At_Width` is the non-dispatching wrapper, applying `min-*`, declared sizes and overflow policy exactly as `Effective_Min_Size` does for the widthless form.

### Flex Lines

`Form_Flex_Lines` partitions items into lines wherever the next item's outer hypothetical main size no longer fits. A line always takes at least one item, so an item larger than the container overflows its own line rather than opening an empty one ahead of itself. `nowrap` yields a single line.

Each line then flexes on its own: `Distribute_Main_Sizes` runs per line, so what one line grew into says nothing about what is left on the next, and items are justified and positioned relative to their own line. A line is as deep as its deepest item, except a single `nowrap` line, which takes the container's cross size — that is what lets `align-items: stretch` fill an unwrapped container. `align-content` then spreads the lines over the cross axis, and `wrap-reverse` mirrors their positions across it.

`align-items`/`align-self` resolve against the item's *own line's* depth, not the container's, so a shallow item on a shallow line centres within that line. `wrap-reverse` swaps cross-start for cross-end throughout: the margin on the starting side becomes the bottom one and placement is measured from the far edge back, so `flex-start` comes to rest at the bottom of a reversed row. `baseline` falls back to `flex-start`, and `order` does not reorder anything — both are accepted values with no effect (`docs/css_styling.md`).

Along the main axis a wrapping container's minimum is its largest single item's contribution, with no gaps: it can always break, so it never needs room for the sum. `nowrap` needs every item plus the gaps between them.

Measurement follows the same partition: a wrapping row is as deep as its lines summed plus the cross gaps between them, in both `Measure_Content_At_Width` and the minimum aggregation. Taking one global maximum there reserves a single line and lets every line below it escape the container.

`Resolved_Flex_Base` answers what main-axis size an item is laid out from before it grows or shrinks: a definite `flex-basis` exactly — including `0`, a demand for nothing — a percentage main size resolved against the container's content box, and otherwise the item's content size at its assigned width. Aggregation and the flex algorithm both resolve the base through it, so a container cannot reserve room on one rule while layout places on another. `Container_Main` is always the container's own content box and never the item's geometry, so no pass can narrow the base the pass before it produced; a container still being sized passes zero, and the percentage yields to the content there as CSS does.

`auto` and `content` differ in what they let stand in for the content: `auto` takes the item's declared `width`/`height` when it has one, `content` ignores it and measures. Both reflow with the assigned width. `Resolved_Flex_Base` reaches the first through `Measure_At_Width`/`Get_Preferred_Size`, which apply CSS sizing, and the second through `Measure_Content_At_Width`/`Measure_Content`, which do not.

Wrapping itself never breaks a word: `Effective_Wrap_Width` floors the wrap width at the widest word, and the measurement, the post-flex re-measure and `Render_Text_Item` all go through it, so what layout reserves is what the renderer draws. See `docs/css_styling.md` for the policy and its limits — it approximates `overflow-wrap: normal` rather than implementing it.

**Containers** ask the query after they know the width:

- **Flex** forms lines, computes intrinsic bases, assigns main sizes, then re-measures each child at its assigned width and re-runs if any answer changed. Base sizes and automatic minimums are both updated there — the minimum is width-dependent too, and is recomputed whether or not the base moved. A declared basis is not a measurement and is left alone. An item that scrolls *its own* content still has no automatic minimum; the container's overflow says nothing about that.
- **Box** aggregating child minimums asks each child at the width that child will be laid out at. On a row that is whatever the distribution hands it — a declared width is the item's *basis* there and still grows or shrinks from it, so two `width: 200px` items in a 300px row are measured at 150, not 200. On a column it is the declared width, or the line when the child stretches, so a `width: 100px` wrapping label in a 300px column is not measured at 300. Block stacking is the column rule without the stretch: the declared width, clamped by `min-width`/`max-width`, or the line less the child's margins (`Block_Child_Width`). The line is the content area, except in a box scrolling across, where it is as wide as the widest child needs (`Block_Line_Width`; see `docs/css_styling.md`, Overflow). Right to left, an over-constrained child gives way on its left margin and a line wider than the content area runs past its left edge. A non-shrinkable child is floored at its resolved flex base, capped by `max-width` — a floor above the ceiling is a size the item can never take.
- **Grid** asks at the width the cell will actually render at — the child's own declared width when it has one, the track width otherwise (`Grid_Child_Width`), so a `width: 100px` label in a 300px cell is not measured at 300.

**Implemented for**: `Label` (wrapping, icon column, padding/border), `Box`, `Stack`. `Html_View` answers with the unconstrained preference: its layout writes into the widget (cached document size, block rectangles, scroll content height), so measuring at a width would mutate state.

A **multi-child row** is answered by running the distribution itself: `Flex_Row_Child_Widths` builds each child's `Flex_Child_Info` through the same `Make_Flex_Child_Info` the layout uses, calls `Distribute_Main_Sizes`, and reports the resulting widths. Only the main axis is resolved — cross sizing would stretch the children and contaminate an answer that was asked how wide they are — and nothing is written back, so measurement stays a query.

## Settings

**Adi.Settings** (`adi-settings.ads`): Persistent key-value store for application settings. `Setting_Value` is a managed recursive variant (null, string, integer, float, boolean, list, map) with controlled deep-copy/free semantics. `Settings_Store` provides typed getters/setters with dot-path keys (`.` separator, `\.` escape) and auto-creation of intermediate maps. Pluggable `Settings_Backend` interface; default `JSON_Settings_Backend` serializes via `Adi.JSON.JSON_Writer` and reads via `Adi.JSON.Parsers`. File path: `Pref_Path(Org, App) & "settings.json"`. Saves atomically (temp + rename). Full reference in `docs/settings.md`.

**Adi.JSON** (`adi-json.ads`): JSON support — wraps the vendor parser (`json-ada`) for reading and provides `JSON_Writer` (streaming builder with automatic comma tracking, pretty-printing, depth tracking) and `Escape_String` (UTF-8 safe) for writing. Used by both `Adi.Settings.JSON_Backend` and `Adi.MCP`.

## OS and Locale

**Adi.OS** (`adi-os.ads`): native file and folder dialogs, base/pref/user paths, file operations, URL launching and the clipboard, over `Adi.SDL.Dialog`, `Adi.SDL.Filesystem` and `Adi.SDL.Misc`. `docs/os_integration.md`.

**Adi.I18N** (`adi-i18n.ads`): gettext-style translation with contexts and plural forms, registered from packages `tools/po_to_ada.py` generates, with the language auto-detected through `Adi.SDL.Locale`. `docs/i18n.md`.

**Adi.Screenshot** (`adi-screenshot.ads`): `Capture` writes the renderer's contents to a PNG.

## SDL Bindings

Hand-crafted Ada bindings in `adi-sdl*.ads`:
- `Adi.SDL` (core, clipboard), `.Video`, `.Render`, `.Events`, `.Mouse`, `.TTF`, `.TTF.TextEngine`, `.Surface`, `.PixelFormat`, `.IO`, `.Dialog`, `.Filesystem`, `.Locale`, `.Misc`, `.Properties`
- Native Ada types, incomplete types for opaque C structs, proper enumerations
- `adi.gpr` exports `-lSDL3 -lSDL3_ttf -lm`, plus the macOS SDK and Homebrew switches, as `Linker_Options`, so any project withing it links them without repeating the switches
