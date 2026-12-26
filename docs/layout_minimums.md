# Layout Minimums

Two different questions, two different primitives.

| Primitive | Question it answers |
|-----------|--------------------|
| `Get_Min_Size` | What minimum does this widget *demand*? Explicit CSS `min-width`/`min-height`, plus whatever a widget adds on its own behalf. |
| `Get_Content_Min_Size` | How small can this widget's *content* get before it misrenders? The min-content size. |
| `Get_Preferred_Size` | How big does it want to be? |

`Get_Content_Min_Size` is **advisory**. A widget reports its content
size and the parent decides what to do with it, because the rules
depend on the parent's axis and the child's own styling — knowledge the
child does not have.

Under all three, a widget's border box is never smaller than its padding
and border on either axis: its content size is no less than zero (CSS
Sizing 3, 3.3). No `width`, `max-width`, `flex-basis`, inset or flex
shrink goes below that, so `width: 0` does not hide a padded widget;
`display: none` does. `Get_Min_Size` and `Get_Content_Min_Size` answer
without this floor; `Effective_Min_Size`, what parents and the window
minimum read, holds it. A size the application sets with `Set_Geometry`
stays as given, as does the root's where `Enforce_Layout_Min_Size` is off.

## Automatic minimum size (flex)

CSS Flexbox [§4.5](https://www.w3.org/TR/css-flexbox-1/#min-size-auto)
says a flex item whose main-axis `min-width`/`min-height` is `auto` gets
a *content-based minimum size*:

```
automatic minimum = min (specified size suggestion, content size suggestion)
```

- **content size suggestion** — the item's min-content size in the main
  axis, i.e. `Get_Content_Min_Size`.
- **specified size suggestion** — the item's own `width`/`height` in the
  main axis, when definite. A declared size caps the floor: `height:
  10px` on a 19px-tall label means the label may shrink to 10px.
- **maximum** — the item's `max-width`/`max-height` in the main axis
  caps the floor the same way; a declared minimum and the item's padding
  and border still win over it. A percentage `max-height` does so only in
  a container that declares its height.
- The floor is **the item's padding and border** when it is its own
  scroll container in that axis (`overflow: auto`/`scroll`/`hidden`).
  The axes compute together (CSS Overflow 3, 3.1), so `overflow-y: auto`
  alone makes the item a scroll container across as well, with no floor
  beyond that on either axis. It can scroll its own content, so it does
  not need room for all of it.
- It applies on the **main axis only**. There is no automatic floor
  across the cross axis.

The container's own `overflow` is irrelevant: the automatic minimum
belongs to the item.

Adi computes this in the parent's flex layout pass, never inside the
child. `Adi.Layout_Util.Make_Flex_Child_Info` builds a `Flex_Child_Info`
from the item's style and its measured sizes, so a layout without child
widgets reaches the same answer; `Adi.Widget` measures a child widget
and calls it.

## A minimum bounds, it does not add

`Distribute_Main_Sizes` grows and shrinks each item from its **flex base
size**, and reads `Min_Main`/`Max_Main` only to catch a violation once a
share has been handed out. Starting an item at its clamped size instead
gives it the difference *and* a full share on top, so two items with the
same basis and the same `flex-grow` come out unequal as soon as one of
them has the larger minimum — by exactly that minimum.

The clamped size (`Hypothetical_Main_Size`) is what the line is measured
*by*, rather than what a flexing item starts *from*. Line breaking packs
by it, and the distribution sums it to decide whether the line grows or
shrinks (CSS Flexbox 9.7 step 1). An item that cannot flex on that axis,
or whose own limits already overrule its base, is settled at it before
any space is shared out (step 2), so a floor reserves the room it needs
and a cap gives back the room it denies. Measured from the bare bases
instead, whatever the clamp corrects afterwards is space the flexing
items have already taken.

An item that still never receives a share — nothing left on the line can
flex — has its limits applied once the distribution ends.

## Percentage minimums

`Get_Min_Size` counts a percentage `min-width`/`min-height` as zero: the
widget does not know its containing block, and CSS Sizing 3 (5.2.1)
resolves a cyclic percentage in an intrinsic contribution against zero.
Block layout applies it against the content box it lays the child out
in (`Block_Child_Width`). A flex item gets no minimum from it: flex does
not yet resolve it against the container. Against the widget's own
geometry each pass would feed the next its answer, which a line sized by
its content's minimum (a box scrolling across) turns into growth.

## Percentage heights reach the window

`height: 100%` resolves against the parent, joins the minimum the
subtree demands, and so becomes the window minimum: the root is never
laid out below it, even where the window manager lets the window shrink
further. Inside `overflow-y: auto` it also
defeats scrolling: the box grows to its content, so nothing overflows.

Fill the cross axis with the container's default `align-items: stretch`
and the main axis with `flex-grow`. Where a percentage height is
genuinely wanted in a scroll container, pair it with `min-height: 0`.

## Which widgets override it

A widget overrides `Get_Content_Min_Size` when squeezing it below some
size makes its content render outside its own box:

- **Label** — longest word (or full text when `nowrap`) for width; the
  wrapped text height *at the width the label actually has* for height.
  Measuring height at the min-content width instead would report a
  one-word-per-line height and ratchet every ancestor's minimum up with
  it.
- **Containers** (`Box`) — children's content minimums, summed along the
  main axis and maxed across the cross axis, like `Get_Min_Size`.
- **Controls** with intrinsic chrome — their measured content.

Everything else inherits the default of zero, meaning "squeeze me
down to my padding and border".

## Grid

CSS Grid's bare `Nfr` is `minmax(auto, Nfr)`, so a flexible track may not
shrink below its items' minimum contribution. Adi honours that floor:
each `fr` track records one, and track sizing allocates by flex factor,
freezes any track landing below its floor, and shares what is left among
those still flexible — repeating, because freezing one track shrinks the
pool for the others. Flex factors summing below 1 divide by 1, so a lone
`0.5fr` track takes half the space rather than all of it.

The floor comes from the item's *minimum* width, never from `Req_W`:
under visible overflow that carries the preferred width, and freezing on
it would pin wrapping content at its full unwrapped width.

When the floors together exceed the space available, every track freezes
and **the grid overflows**. `tests/src/min_size_test.adb` covers the
cascade (three `1fr` tracks in 300px with floors 150/90/0 settling at
150/90/60) and the overflow case.

Where Adi parts from CSS Grid:

- Indefinite preferred sizing measures `fr` tracks from their minimum
  contribution, so a one-column `1fr` grid reports the same preferred
  and min-content width. CSS derives a common flex fraction from
  max-content contributions.
- Weighted tracks (`1fr 2fr`) sum each track independently rather than
  through that common fraction.
- An item spanning several tracks divides its contribution equally,
  whatever the tracks' frozen bases.
- A track's minimum (`Grid_Track_Spec.Min_Kind`, `minmax()`'s first
  argument) floors it; the items' automatic minimum floors only a track
  whose minimum is `auto` (CSS Grid 6.6), so `minmax(0, Nfr)` shrinks past
  its content. A plain length track still grows to hold its items' minimum.
- Widget preferred sizing does not read a track's minimum; the content
  minimum takes a length minimum in place of the items'.
