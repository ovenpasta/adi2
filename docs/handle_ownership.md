# Handle and Ownership Model

This document describes Adi's handle-first ownership system for widgets, context menus, and windows.

## Goals

- Prevent stale pointer reuse after destruction.
- Keep public APIs ergonomic (`Create_Handle`, typed handles, `+` bridge).
- Support safe short-lived borrowing via pin/unpin.

## Core Primitive: `Adi.Handle_Store`

`Adi.Handle_Store` is a generic generational store with:

- `Object_Id = (Index, Gen)` where slot `0` is reserved as null.
- `Register`, `Get`, `Is_Valid`, `Request_Destroy`, `Pump`.
- `Pin`/`Unpin` and `Borrow` (`Implicit_Dereference`) for scoped safe access.

Destruction model:

- `Request_Destroy` frees immediately when unpinned.
- If pinned, destruction is deferred until last `Unpin`.
- `Pump` drains deferred entries each frame.

### A stale handle degrades

Staleness is a state the library manufactures in normal operation: a window holds `Hovered`/`Pressed`/`Focused` widget handles across frames, an option group holds `Button_Handle`s, `Adi.Dispatch.Post` runs a frame after the state it captured. So a handle that names something already destroyed is a question with an answer, not a programming error.

`Get` returns null for `Null_Id` and for any id that fails validation — stale generation, out-of-range index, destruction requested. Every operation reached through a handle is written around that null: a procedure does nothing, a function answers the value that means "no object" (`False`, `0`, `""`, `Null_Handle`, `No_Connection`). `Handle_Close_Request` answers `True`, since a window that is gone cannot veto a close.

`Borrow` is the single exception and raises `Constraint_Error`, because its whole purpose is to produce a usable pointer and there is none.

### `Is_Valid` and the pin

`Is_Valid` answers False from `Request_Destroy` onwards, including while the slot is still pinned. A pin defers the free, not the answer: by the time destruction is requested a widget has had `On_Destroy` dispatched and its children cleared, so the object is readable through a `Ref` taken earlier but is no longer something to drive.

Internally the store separates the two questions. A raw slot-identity predicate — alive, generation matches, `Pending` ignored — backs `Unpin` and the free path, so the pin holding a requested destroy back can still be released. `Is_Valid` is that predicate plus `not Pending`, and is what every public path uses.

### What still raises

`Get_Handle` raises `Program_Error` for a widget or window whose `Store_Index` is 0. That names something never registered — a construction bug with no handle to hand back — which is categorically different from a handle naming something legitimately destroyed.

## Widget Ownership

`Adi.Widget` owns all widgets through a package-level store (`Widget_Stores`).

- Public handle: `Widget_Handle` (opaque).
- Typed handles (e.g. `Button_Handle`, `Label_Handle`) wrap the same store ID.
- Bridge helpers per typed handle:
  - `To_Widget_Handle`
  - `Try_As_*`
  - `Is_Valid`
  - unary `+`

Core APIs:

- `Get_Handle (W : Widget'Class) return Widget_Handle`
- `Destroy (H : in out Widget_Handle)`
- `Borrow (H) return Widget_Ref` (scoped pin/unpin)
- `Pump_Widget_Store`

`Destroy_Subtree` is bottom-up and calls dispatching `On_Destroy` before final request-destroy, allowing widgets to clean external bindings.
`Destroy` first tells the layers above (the window releasing focus may
reach application code); an exception there ends it before anything is
marked or detached. It then tears the subtree down without recursing,
going back up by the parent links, so no tree is too deep for it. Each widget
is marked as being destroyed when the teardown reaches it, and one below
a marked widget counts as marked: a `Destroy` of any of them does
nothing (it goes with the destroy under way), and `Add_Child`,
`Remove_Child`, moving one of them, or making one a window's root or
overlay raise `Tree_Busy`. An exception from `On_Destroy`, or from the
destroy notice of a widget below, does not stop the teardown: the first
is raised again once the whole subtree is gone, the later ones are
logged. `Storage_Error` stops it: the widgets not yet torn down are
unmarked and whole but for the children already gone, and can be
destroyed again.

A widget has one parent. `Add_Child`, `Set_Parent` and `Stack.Add_Page`
of a widget that has one take it out of that parent first, as
`Remove_Child` would, and append it last; under its own parent that
moves it last. A widget cannot go under itself or a widget below it:
`Program_Error`, the tree left as it was.

A widget has one place: a child, a window's root, or one of a window's
overlays, never two. `Add_Child`, `Set_Parent`, `Box.Add_Child`,
`Stack.Add_Page` and `List_Box.Append_Row` of a window's root or overlay
raise `Program_Error`, and so do `Set_Root` and `Add_Overlay` of a child
or of a root or overlay of any window, this one included, the tree and
the windows left as they were. `Set_Root` of the root a window has, and
`Add_Overlay` of one of its overlays (it goes last), are accepted. The
window marks each root and overlay it takes and clears the mark when it
drops one (`Set_Root`, `Remove_Overlay`, `Clear_Overlays`, a destroy).
So:

- to wrap a window's root in a new container, make the container the
  root first, then add the old root to it;
- a dialog that is shown, a combo box's open dropdown or a context menu
  that is open is an overlay: it is no child until hidden or closed;
- moving a root or overlay into a tree, or to another window, takes
  `Remove_Overlay` or another `Set_Root` first;
- one widget is not the root of two windows, nor both a root and an
  overlay.

A container that keeps a
record of its children of its own keeps handles and counts one only
while it is still its child (`Stack`'s pages, `List_Box`'s rows: a row
destroyed or moved away stays a slot that takes no room until
`Clear_Rows`).

`Stack.Add_Page` gives a page one id: the page shown stays shown, under
its new id. A stack whose active page went keeps its id as `Get_Active`
and shows nothing until a page is added or made active. A page taken out
and put back with `Add_Child` is an ordinary child, and a stack shows
its active page only, hiding every other child at layout. `Add_Page`
emits `Page_Changed` when it changes the page shown or its id, and
borrows the stack.

`Set_Parent (W, P)`, either form, is `Add_Child (P, W)`; with no `P` it
takes `W` out of its parent.

An operation reached through a handle borrows for the length of its call
when that call can reach an application callback. That is: the four
wrapper generics the `Widget_Handle` overloads are built from
(`Wrap_CW_Proc`, `Wrap_Prim_Proc`, `Wrap_CW_Func`, `Wrap_Prim_Func`); the
eleven hand-written event overloads (`Handle_Scroll_Mouse_Down/Move/Up`,
`On_Mouse_Down/Move/Up/Wheel`, `On_Long_Press`, `On_Key_Down/Up`, `On_Text_Input`); the
typed-handle setters that end in an emit — `Set_Scroll_Offset_Y`,
`Stack.Set_Active`, `Combo_Box.Set_Selected_Index`,
`List_Box.Select_Row`, `Toggle_Row_Selected`, `Clear_Selection`,
`Clear_Rows`, `Set_Scroll_Offset`, `Scroll_By`, `Ensure_Row_Visible`,
`Tick_Animations`, `Dialog.Show` and `Hide`, `Combo_Box.Open_Dropdown`,
`Close_Dropdown`, `Toggle_Dropdown` and `Clear_Items`; and the places where one
widget reaches into another to emit on it — a dialog button forwarding
Escape to its dialog, a text input or text editor firing `Changed` for a
context-menu command, a combo box's popup selecting in the combo and a
context menu's popup emitting `Item_Selected` (the menu pinned in its own
store), where the dispatch that got there is holding the button or the
popup and not the target.

So a callback may destroy the widget whose call it is running under: the
slot is retired when the call unwinds, not underneath it. The pin keeps
the widget readable, not usable — its teardown has already run, and its
handle answers `Is_Valid` False from that moment.

`Html_View`'s `Set_HTML`, `Set_Quirks_Detection`, `Set_On_Load_Resource`,
`Set_Default_Stylesheet` and `Set_Default_Stylesheet_String` borrow too:
reading the document reaches the resource callback, as does `Clear`.

The walks over a widget's children that can reach a callback — a
frame's update (`Update`), `Rebuild_All_Items` and `Tick_Animations` —
pin each child while it is visited (`Widget_Pin`) and go by cursor. A
widget counts the nodes that leave its children (`Children_Gen`:
`Remove_Child`, a destruction's clear); when that moved under a visit,
the walk starts again from the first child (the update and the rebuild,
at most `Max_Update_Restarts` times, the widget and those above it left
dirty for the rest, which the next frame reaches) or stops for this frame
(the tick). A window's update and relayout read its overlay count afresh
at each step; its tick and `Clear_Overlays` go over a copy of its
overlays.

So callbacks reached from the update, rebuild and tick walks, and from
an `Html_View`'s `Set_HTML`, may destroy, move or remove widgets, their
own included, and close overlays. Callbacks reached from layout
(`Layout_Tree`, `Layout` through a handle, and a window's measure of its
root's minimum size), from measuring through a handle a widget that has
children, and from drawing (`Render_Tree`) may not: while such a walk is under way the
widget it started at counts it (`Walks`) and each widget above that
counts it as one below (`Walks_Below`). `Destroy`, `Add_Child` and
`Remove_Child` of a widget at or below a walk's root, and the destroying,
removing or moving of one above it, raise `Tree_Busy` before anything is
changed or told. A window counts its own layout, measuring and drawing of
its trees; for as long as it does, the same calls on a widget in any of
its trees, and its overlay calls, raise `Tree_Busy` too, asked up front
through `Adi.Widget.Window_Bridge`. Such a change is
posted through `Adi.Dispatch`. `Tree_Is_Busy` answers whether a widget
is in such a tree.

Measuring is that second regime. The walk is taken once, where the
measuring or laying out starts from outside a walk: `Layout_Tree`,
`Layout` through a handle and a popup's placement (`Layout_Walked`), and
every measure through a handle (`Get_Min_Size`, `Get_Preferred_Size`,
`Measure_Content`, `Get_Content_Min_Size`, `Effective_Min_Size`,
`Measure_At_Width`, `Effective_Min_Size_At_Width`), which pins the
widget as well. The loops below it — `Box`'s and `Stack`'s measuring and
layout, the base `Measure_Content`, the flex helpers in `Adi.Widget` and
`Adi.Layout_Util`, `List_Box`'s, `Dialog`'s and `Combo_Box`'s layout —
take none of their own. A measure through a handle of a widget without
children walks nothing: a callback reached from it may destroy the
widget, which the pin keeps readable until the call returns. Nor is a
widget measuring itself, or a child, by object from its own
`Build_Items` or an event handler: a callback reached from such a
measure must not change the tree, and one removing a child the measure
is looping over raises `Program_Error` (tampering) after the destroy
notice has gone out.

A window writes its focus before it calls `On_Focus_Lost` or
`On_Focus_Gained`, so a callback reached from either sees the change
made: it may move or clear the focus, which wins over the change under
way, close the overlay holding the focus, or destroy the widget losing
it. A target that callback disabled, destroyed or took out of the window
does not get the focus. `Destroy` pins the widget while it tells the window, which releases
the focus, and stops there when a callback destroyed the widget
meanwhile. Hover and press reach no application code. `Remove_Overlay`
and `Clear_Overlays` take the overlays out of the window before the
focus leaves them, so such a callback finds the overlays as they now are
and cannot focus into one removed.

Every other typed-handle setter — `Set_Label`, `Text_Input.Set_Text`,
`Slider.Set_Value`, `Value_Input.Set_Value`, `Switch.Set_Checked`,
`Button.Set_Toggled` and the rest — resolves raw and does not pin. What
makes that safe is a property of what they do, not of the handle: each
writes the widget's own state and marks it dirty, and none of them
emits, so none can reach code that destroys the widget while the call is
still running. A setter that grows an emit has to grow a borrow with it.

## Animation Ownership

`Adi.RLottie` and `Adi.Animated_Image` each instantiate
`Adi.Handle_Store` and hand out an `Animation_Handle` of their own. Loading registers; `Destroy` tears the
animation down, retires the slot and nulls the handle, so every copy
goes stale together and a reused slot does not revive them. Operations
resolve a handle for one call and answer a stale or null one with a
default rather than reaching through it.

`Adi.Assets` caches images and animated images as handles, so clearing
or invalidating an entry retires the slot and every handle it gave out
goes stale.

## Owned Handles

`Adi.Owned_Handle_Store` layers two types over `Adi.Handle_Store`. An
`Owner` keeps an object and is the only thing that can end it; a
`Handle` names it without keeping it. Owners are counted between
themselves, so they can live in ordinary containers; a handle never
counts, so the last owner going stales every view at once rather than
keeping the object alive for whoever still points at it.

Releasing is explicit. When a container finalises a value it drops is
unspecified, and GNAT's map and vector do not agree, so an owner held in
one is released before it is removed.

## Image Ownership

`Adi.Image` instantiates it. The raw image and the pointer to it are
private, so every holder — render items, widget icons, CSS background
images, cached HTML images, animation frames — names an image by
`Image_Handle`, and nothing outside the package holds a pointer to one.

Constructors return an `Image_Owner`; `To_Handle` gives the view that
everything else stores. `Release` on the last owner frees the image and
retires its slot, and every handle to it goes stale in that moment — so
an owner may end an image while widgets still hold handles: each answers
with the default an image holding nothing would give, and a render item
naming one draws nothing.

Who owns what: the asset cache owns what it hands out, an animation owns
its frames, an HTML view owns the images it builds from inline `<svg>`
and borrows the ones a callback hands it, a combo box owns the chevrons
it draws for want of any supplied. An application owns what it loads,
and must outlive the widgets drawing it.

One limit is worth stating: nothing pins a slot, so every operation must
run on the render thread — including the release an owner performs on
its way out of scope.

## Html View Documents

An `Html_View` keeps its document (`Document_State`: the tree, sheets,
cascade, caches and layout) on the heap, owned by the view's
`Document_Owner`. `Adi.Widget.Html_View.Documents` is the only place a
document is made or freed: `Open` and `Close` with the view, `Replace`
when the document is dropped.

- The work that reads, lays out or draws the document takes a
  `Documents.Borrow`, a limited controlled object released on normal
  exit and on exception.
- A `Replace` while the document is borrowed marks it dead, chains it on
  the owner and bumps the owner's generation; it is freed when the
  outermost borrow ends, so references the work still holds stay
  readable. The outermost borrow ends all of them: a stack overflow can
  leave no room to finalize the inner ones, and the counts it would have
  restored are not trusted. Container tampering counts play no part.
- While the document is borrowed, a call that would replace or re-enter
  it (`Set_HTML`, `Clear`, the setters that read it again,
  `Build_Items`) raises `Document_Busy`: refused, not deferred. A
  callback sets a new document through `Adi.Dispatch`.
- A callback that returns to a document replaced under it is stale use,
  caught by its generation (`Program_Error`).
- A document's value arena (`Document_State.Values`,
  `Adi.Value_Arenas`), with the region of its resolved styles
  (`Adi.Resolved_Styles`), is opened when a document with content is
  first read or laid out, and released as the document is freed
  (`Set_HTML`, `Clear`, a failure, the view's end), never while it is
  borrowed, and before its containers, so a document dropped with busy
  containers still gives its arena back. A style handle the application
  kept from it (an item's `Style_Override`) then reads the default style
  for good, as a region's serial is never taken again; an id it copied
  out of a style (a gradient, a text: a url, a list marker, generated
  content) reads as none or empty until its arena's number is taken
  again (after about a thousand navigations), when it reads the new
  document's value at its index, of any kind, or none past what that
  document holds.
- The owner keeps an empty spare, so a drop out of memory still leaves
  the view a document. Two drops out of memory in a row may leave it
  none: the view then reads as empty, and the next call that changes or
  lays out the document makes one (`Documents.Ensure`).
- The view is never freed while its document is borrowed: a
  `Documents.Borrow` pins the view, whoever called the work, so a
  callback destroying it defers the free past the work. The boundaries
  hold a `Widget_Pin` of their own past the borrow, for what they do
  after it.

## Context Menu Ownership

`Adi.Widget.Context_Menu` has its own `Menu_Stores`:

- `Menu_Handle`, `Get_Handle`, `Destroy`, `Is_Valid`, `Pump_Menu_Store`.
- Menus and their popup/dismiss widgets are cleaned via handle-based teardown.

## Window Ownership

`Adi.Window` has an independent `Window_Stores` (window is not a widget):

- `Window_Handle`, `Null_Window_Handle`
- `Create_Window_Handle`
- `Get_Handle`, `Is_Valid`
- `Borrow (H) return Window_Ref` (scoped pin)
- `Destroy (H : in out Window_Handle)`
- `Pump_Window_Store`

Window destruction path:

1. Clear focus/hover/pressed refs.
2. Destroy overlays and root via widget handles.
3. Finalize SDL resources (`Renderer`, `Window`) after widget teardown.

`Destroy` follows the widget teardown rule. It raises `Tree_Busy` up
front, nothing changed, while one of the window's trees is laid out,
measured or drawn. While the trees are torn down the window is marked:
a `Destroy` of it does nothing (it goes with the destroy under way), and
`Set_Root` and `Add_Overlay` on it raise `Tree_Busy`. An exception from
one tree's teardown does not stop it: the window goes, and the first is
raised again at the end, the later ones logged. A tree its `Destroy`
left standing stays the window's, and the window stays, handle and all,
to be destroyed again; `Storage_Error` stops the teardown there, with the
trees not reached left in place. `Destroy_Widget_Tree` does the same to
the trees alone.

A widget kept past its window, or moved to another, keeps nothing of
it: the text objects its engine made are destroyed with it and never
drawn in another window, and textures are found per window by key
(`Adi.Render` in [architecture.md](architecture.md)).

`Remove_Overlay`, `Clear_Overlays` and `Set_Focus` through a
`Window_Handle` borrow the window: releasing the focus reaches
application code, which may destroy it.

When `Destroy(Window_Handle)` is called from inside window-dispatch callbacks
(mouse/keyboard/tick/render/close-request), destruction is queued and applied
by `Pump_Window_Store` after callback dispatch unwinds. This avoids
deallocating the active window object mid-dispatch.

## App Lifecycle

`Adi.App` stores `Main_Window : Window_Handle`.

- `Add_Window` takes a `Window_Handle`.
- The run loop drives the window through handle operations. A callback
  running under a dispatch guard queues its destroy; `Pump_Window_Store`
  at the top of the next frame carries it out, and the loop ends on the
  check after it.
- Per-frame drain order:
  1. `Adi.Dispatch.Drain`
  2. `Pump_Widget_Store`
  3. `Pump_Menu_Store`
  4. `Pump_Window_Store`
- If main window becomes invalid mid-run, app exits cleanly.
- End-of-run destroys main window via handle.

## Bridge Overloads

Integration points take a `Window_Handle`:

- `Adi.Widget.Dialog.Attach_Window (..., Host : Window_Handle)`
- `Adi.Widget.Context_Menu.Attach_Window (..., Host : Window_Handle)`
- `Adi.OS.Show_*_Dialog (..., Window : Window_Handle)`
- `Adi.MCP.Initialize (Win : Window_Handle, ...)`

These resolve to access internally and no-op safely when stale/null.

## XML Generator API Shape

Window-mode `Build` returns `Adi.Window.Window_Handle` and emits:

- `Adi.Window.Create_Window_Handle`
- `Adi.Window.Connect_Tick (W, ...)`
- `Adi.Window.Set_Root (W, +Root)`

Widget exports in generated specs are typed handles.

## Recommended Usage

- Prefer `Create_Handle` + typed-handle methods in application code.
- Use `+Typed_Handle` when a `Widget_Handle` is needed.
- Use `Borrow` for scoped access when dispatching on the class-wide widget API is needed.
- Define a widget type of your own at library level and register it with `Adi.Widget.Extension`. `New_Widget` runs the construction of the library type it derives from (flags, owned sub-widgets, bindings, as that type's `Create_Handle` would) and then the type's `On_Created`, which is where its own setup goes.

## Where pointers stay

- `Widget_Access`, `Resolve_Handle`, `Register_Widget` and `Setup_Level` are private to `Adi.Widget`; the library's own child packages use them, and a widget type defined outside the library goes through `Adi.Widget.Extension`. A library `Create_Handle` allocates, registers (which runs every construction level, then `On_Created`, with the widget pinned), and only then applies its parameters.
- `Window_Access` is private to `Adi.Window`. `Borrow` is the only way to a window pointer, and it pins.
- Construction, destruction and configuration are handle-only across the widget and window packages.
- `Scroll_Observer` (`adi-widget.ads`) is the one callback handed a raw widget pointer; see below.

### Dialog handle-first internals

`Dialog_Widget` stores all sub-widgets as handles internally:

- `Host_Window : Window_Handle`
- `Content_Panel : Box_Handle`, `Title_Label : Label_Handle`, `Message_Label : Label_Handle`, `Button_Row : Box_Handle`
- `Custom_Content : Widget_Handle`
- `Button_Info.Widget : Widget_Handle`
- `Dialog_Binding` records: `Btn : Widget_Handle`, `Owner : Widget_Handle`

Full handle API: `Create_Handle`, `Dialog_Handle`, `+`, `Is_Valid`, `To_Widget_Handle`, `Try_As_Dialog`, plus handle methods for all widget operations (`Set_Title`, `Set_Message`, `Add_Button`, `Show`, `Hide`, `Connect_Result`, style setters, etc.).

### Scroll_Observer

`Scroll_Observer` (`adi-widget.ads`) is handed an anonymous pointer to the
widget that scrolled, borrowed for the duration of the call. It carries a
pointer because it also fires for stack widgets outside the store, which
have no handle. An observer must not retain the pointer.

### Option groups

`Adi.Widget.Button.Options` gives every button it owns a
`Group_Handler_Access` back to the group, which `Button.On_Click`
dispatches through. `Option_Group` is limited controlled so that
finalization unlinks the buttons it still owns, and it holds membership
as `Button_Handle`, so a button destroyed first drops out rather than
being followed.

Unlinking is conditional: a group clears a button's link only while that
link still points at itself. `Set_Button` publishes the new membership
and link before calling `Forget_Button` on the group the button is
leaving, so for that window — and permanently if `Forget_Button`
propagates an exception — the old group still records a button that has
moved on. An unconditional unlink would then sever the newer binding
when that group finalizes.

`Group_Handler.Forget_Button` is a null-default primitive called on the
group a button is leaving. A group that keeps its own record of
membership should override it; one that does not simply keeps a stale
entry, which every operation skips because the link no longer names it.

`Group_Handler`, `Set_Group` and `Group_Of` are private to
`Adi.Widget.Button`, so an application cannot hand a button a pointer to
a group whose lifetime nothing controls. `Option_Group` is `limited
private` and wraps the tagged half rather than being it: a partial view
has to name the interfaces its full view implements, so deriving
directly would have put the protocol back in the public API.
