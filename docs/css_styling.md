# CSS Styling System

Adi uses a CSS-like styling system with two paths:

- **Compile-time** — `tools/css_to_ada.py` converts `.css` files into Ada constant packages
- **Runtime** — `Adi.CSS_Source` and `Adi.CSS_Parser` load and apply stylesheets dynamically, with optional live reload

Both paths use the same selector syntax, property set, and value types.

---

## Selectors

### Selector Types

| Syntax | Kind | Example |
|--------|------|---------|
| `.name` | Class | `.button { ... }` |
| `#name` | ID | `#root { ... }` |
| `name` | Tag | `label { ... }` |

A widget can match all three, and they merge in that CSS order: tag first,
then classes left to right, then id. Names are matched case-insensitively.

What supplies each name depends on how the widget was created. From XML, the
tag is the element name and the id is its `id` attribute (see
[`xml_ui_system.md`](xml_ui_system.md#which-selectors-reach-a-widget)); in
hand-written Ada you choose them at the `Bind_*` call.

Comma-separated selector groups are supported and expanded per selector:

```css
.primary, .secondary {
  border-radius: 8px;
}
```

### Nesting

A rule may hold rules (CSS Nesting 1), whose `&` stands for each of the
rule's selectors in turn:

```css
.button {
  padding: 8px;
  &:hover { background-color: #333; }
  &::label { color: white; }
  border-radius: 4px;
}
```

is `.button`, `.button:hover`, `.button::label` and `.button` again, in
that order: declarations after a nested rule come after it. Both
pipelines write each nested rule as a rule of its own; one with no
declarations, or none left, is an empty rule, as unnested. A widget
selector has no combinators, so a nested selector without `&` (`.x`,
`> .x`) is reported and dropped, as is a type selector's `&` anywhere
but first (`.y&` in `label`), and an at-rule nested in a rule. Each
selector a list gives `&` keeps its own specificity, where `:is()` would
give all of them the list's highest. A rule past `Max_Rule_Nesting` deep,
one whose selector list with its parents written in passes
`Max_Nested_Selector_Length`, and every nested rule once
`Max_Nesting_Bytes` of selector text has been written for them are
dropped with the rules in them ([limits](limits.md#adicss_parser)). `&`
before a name, `*` or `|` (`&div`, `&-x`) is invalid, a type selector
coming first in its compound.

### Part Selectors

Part selectors target sub-elements of a widget using `::part` pseudo-element syntax:

| Part | Constant | Typical Usage |
|------|----------|---------------|
| *(none)* / `::main` | `Main_Part` | Widget body (default when no part specified) |
| `::label` | `Label_Part` | Auxiliary/display label region, and the overlay a `label=` attribute draws |
| `::text` | `Text_Part` | Text content in input controls |
| `::icon` | `Icon_Part` | Icon region |
| `::cursor` | `Cursor_Part` | Text cursor |
| `::selected` | `Selected_Part` | Selected item highlight |
| `::indicator` | `Indicator_Part` | Dropdown arrow, slider fill |
| `::scroll` | `Scroll_Part` | Scrollbar track, slider bar |
| `::knob` | `Knob_Part` | Scrollbar/slider thumb |
| `::scroll-x` | `Scroll_X_Part` | Horizontal scrollbar track; unstyled, takes `::scroll`'s style |
| `::knob-x` | `Knob_X_Part` | Horizontal scrollbar thumb; unstyled, takes `::knob`'s style |
| `::items` | `Items_Part` | Items container |
| `::any` | `Any_Part` | Every part, as the fallback a part with a style of its own overrides |
| `::custom` | `Custom_Part` | One slot a widget outside the library gives its own meaning |

A `::part` name outside this table costs the whole rule behind it, and
both pipelines say so: `tools/css_to_ada.py` as an `unsupported-part`
diagnostic, `Adi.CSS_Parser` through `Adi.Log`. A selector with nothing
to name it goes the same way — a bare `.` or `#`, a `::part` or a
pseudo-class standing alone, a rule whose selector is blank — which the
generator reports as `malformed-selector`
and the parser reports with the shape it found.

A stray comma is the exception: an empty segment in a selector list
costs nothing, since the selectors beside it carry the block. Both
pipelines pass over one in silence.

Example:

```css
.combo::text {
  color: rgb(15, 23, 42);
  font-size: 14px;
}

.combo::indicator {
  color: rgb(71, 85, 105);
}
```

#### A slider's bar and knob

The widget's own content box — what is left after its padding and
border — is the press target and the height the knob is sized from.
`::scroll` is the bar drawn inside it: give it a height and it becomes a
band of that thickness, centred, with `::indicator` — the filled part —
matching it. Say nothing about `::scroll` and the bar fills the box.

Keeping the two apart is what lets a thin bar carry a round knob: the
knob takes its width from CSS and its height from the widget, so a 6px
bar in an 18px widget leaves an 18px circle and the full 18px still
takes the press.

```css
.volume          { height: 18px; }
.volume::scroll  { height: 6px; border-radius: 3px;
                   background-color: #e4e9f1; }
.volume::knob    { width: 18px; border-radius: 9px;
                   background-color: #3b82f6; }
```

Vertical sliders read `::scroll`'s width instead, and the knob takes its
height from CSS and its width from the widget.

### Property Inheritance Between Parts

Text and typography properties set on `Main_Part` (i.e., without a `::part` selector) automatically **inherit** to sub-parts (`::label`, `::icon`, etc.) when those sub-parts don't explicitly set the property. This matches CSS cascade semantics where text properties flow from parent to child.

**Inheritable properties:** `color`, `font-family`, `font-size`, `font-weight`, `font-style`, `text-align`, `vertical-align`, `text-decoration`, `text-overflow`, `text-wrap-mode`, `line-height`, `white-space`, `direction`, `cursor`, `visibility`, `list-style-type`, `list-style-image`, `list-style-position`, and the SVG painting properties (`fill`, `stroke` and the rest below).

**Non-inheritable properties** (box-model, layout, visual): `background-color`, `background-image`, `border-*`, `outline-*`, `padding`, `margin`, sizing, `display`, `position`, `overflow`, `opacity`, `box-shadow`, `flex-*`, `grid-*`, `transition`, etc.

`visibility` travels two axes. It inherits to sub-parts through the part cascade above, like any other inheritable property. It also descends the *widget* tree: `Adi.Window` resolves each widget's effective value against its parent widget's at paint and focus time, so a descendant's `visibility: visible` overrides a hidden ancestor.

`direction` travels both axes too: a widget whose rules name none resolves with its parent widget's, so its parts and its children take it in turn (see Right-to-left text).

Example:

```css
/* font-size and color inherit to ::label and ::icon automatically */
.title { font-size: 24px; color: white; }

/* explicit ::label overrides the inherited color */
.title::label { color: yellow; }
```

The authoritative set of inheritable properties is `Inheritable_Properties` in `adi-css_styles.ads`, and `Inherit_From` reads it: a property changes side there and nowhere else.

---

## Pseudo-Classes

### State Mapping

| CSS Pseudo-Class | Ada State | Notes |
|-----------------|-----------|-------|
| `:hover`, `:hovered` | `State_Hovered` | |
| `:active`, `:pressed` | `State_Pressed` | |
| `:focus`, `:focused` | `State_Focused` | |
| `:disabled` | `State_Disabled` | Inherited — applies when widget or any ancestor is disabled |
| `:enabled` | `When_Not(State_Disabled)` | Inherited — false when widget or any ancestor is disabled |
| `:checked`, `:selected` | `State_Selected` | |
| `:not(...)` | Negation | Single pseudo-class inside |

### Inherited Disabled State

The `:disabled` pseudo-class is **inherited through the widget hierarchy**. When a parent widget is disabled, all of its descendants are effectively disabled — both for interaction (no clicks, keyboard, or focus) and for visual styling (`:disabled` CSS rules apply).

- `Is_Disabled(W)` walks from `W` up through `W.Parent`, `W.Parent.Parent`, etc., returning `True` if any ancestor has `State_Disabled` set.
- `Get_States(W)` returns the widget's own states with `State_Disabled` injected when any ancestor is disabled. This is the state set used for CSS style resolution, so `:disabled` rules apply automatically to children of disabled containers.
- `Set_Disabled(W, True/False)` sets the widget's own `State_Disabled` flag and marks all descendants dirty so their styles are recomputed.
- A child that has its own `State_Disabled` flag set remains disabled even when its parent is re-enabled.

```ada
--  Disable an entire form container and all its children
Set_Disabled (Form_Box.all);

--  Re-enable the container; children without their own disabled flag
--  become enabled again
Set_Disabled (Form_Box.all, False);
```

### Placement Rules

Pseudo-classes can appear **before** or **after** a part selector, with different scoping:

**Before `::part`** — Widget-scoped state (the whole widget must be in that state):

```css
.combo:hover::indicator { color: blue; }     /* widget hovered → style indicator */
.list:hover::scroll { opacity: 1; }          /* widget hovered → show scrollbar */
```

**After `::part`** — Part-scoped state (the specific part must be in that state):

```css
.list::scroll:hover { background-color: gray; }   /* scroll track hovered */
.list::knob:pressed { background-color: black; }   /* knob being dragged */
```

For `::main`, interactive pseudos remain widget-scoped regardless of position:

```css
.button::main:hover { ... }   /* equivalent to .button:hover */
```

---

## Widget Properties

`:hover` and its siblings describe what a pointer and a keyboard are
doing. Domain state is the other half — an alarm row at ok, warning or
critical, a field valid, invalid or pending, a link connected, degraded
or offline — and a stylesheet selects on it by name:

```css
.alarm                      { background-color: #141414; }
.alarm[severity="warning"]  { background-color: #c8a000; }
.alarm[severity="critical"] { background-color: #c80000; }
.alarm[severity="critical"]:hover { background-color: #ff0000; }
.alarm[link]                { border-width: 3px; }
.alarm:not([severity="critical"]) { outline-width: 2px; }
```

The grammar is equality, existence and negation. `[severity]` matches a
widget that names the property, whatever it is set to;
`[severity="critical"]` matches the value. CSS has no not-equal
attribute operator, so "anything but" is written `:not([severity="critical"])`
— which also holds of a widget that names the property not at all, as it
does in CSS. `:not([severity])` is the other way round: it holds only
while the property is unset. Ordering (`[level>3]`) and the substring
matchers (`~=`, `|=`, `^=`, `$=`, `*=`) are refused by both pipelines,
being string scans rather than a choice among a bounded set.

A bracket condition scores 1 in the cascade, so
`[severity="critical"]:hover` scores 2 — the CSS ranking. A rule
carrying one is a state rule rather than the base style, and takes its
place among the `:hover` rules the same selector already has.

### Declaring the vocabulary

An application declares each property from an enumeration of its own,
at library level, where elaboration registers the property and every
literal:

```ada
with Adi.Widget_Properties.Enumerated;
pragma Elaborate_All (Adi.Widget_Properties.Enumerated);

package App_Properties is
   type Severity_Level is (Ok, Warning, Critical);

   package Severity is new Adi.Widget_Properties.Enumerated
     (Name => "severity", Values => Severity_Level);
end App_Properties;
```

A literal's CSS name is its image folded to lower case with underscores
as hyphens, so `Half_Open` answers to `half-open`. The vocabulary is
derived from the enumeration rather than written out a second time, and
a value's index is its position in it, so nothing is registered per
value and nothing looks one up: `Severity.Value (Critical)` is a
position the compiler already knows.

The value type is the enumeration, so mixing two properties' values
fails to compile:

```ada
App_Properties.Severity.Set (Row, App_Properties.Critical);
App_Properties.Severity.Set (Row, App_Properties.Offline);  --  no
```

Declaration happens at elaboration and nowhere else. That bound is what
buys the rest: the registry is a fixed set of arrays and a count, it
allocates nothing, and it is read-only for the whole of the run.
`Max_Properties` is 64 and `Max_Values_Per_Property` is 256; an
instantiation past either is refused whole and reported through
`Adi.Log`, and its property then selects nothing.

#### Keeping the names out

A name is what a stylesheet read at run time resolves against, and
nothing else needs one — a generated sheet names the constants, and the
constants are indices. A property that no dynamic sheet will name says
so, and its name and its values' names stay out of the registry
entirely:

```ada
package Quiet is new Adi.Widget_Properties.Enumerated
  (Name => "quiet", Values => Quiet_State, Dynamic_Lookup => False);
```

`Quiet.Set` and the generated sheet go on working; a dynamic sheet
spelling `[quiet="yes"]` fails to install, since the registry has no
`quiet` to resolve against. The gate sits at the property and covers its
values with it. The default is `True`, which is the safe one.

### Setting one on a widget

```ada
App_Properties.Severity.Set (Row, App_Properties.Critical);
App_Properties.Severity.Clear (Row);

if App_Properties.Severity.Is_Set (Row) then
   case App_Properties.Severity.Get (Row, Default => App_Properties.Ok) is
      ...
end if;
```

These take a `Widget_Handle`, as the rest of the widget API does. A
change invalidates the widget's style the way `Set_State` does, and
where no rule on the widget names a property it reaches no further than
the version bump.

Underneath, `Adi.Widget_Properties` holds a dense index per property and
the name beside it that dynamic mode resolves against. A `Property` is
that index; a `Property_Value` is that index and a position in the
property's enumeration. `Adi.Widget.Set_Property`/`Clear_Property`/
`Get_Property`/`Has_Property` take them directly, which is what
`Find_Property` and `Find_Value` hand the runtime parser. An application
reaches the same thing through the generic instead, and gets a distinct
value type per property for doing so.

The whole assignment is interned to one index, which the widget carries
and the resolved-style memo keys on beside the states it already holds.
Two widgets at the same value therefore share the style they resolve to,
and a widget naming no property carries the empty assignment and reads
exactly as one did before there were any.

### The generated pipeline

`tools/css_to_ada.py` reads the bracket as text and emits the
instantiation and the literal the application declared, given the
package that holds them:

```bash
python3 tools/css_to_ada.py app.css out.ads \
    --package-name App_Styles --properties-package App_Properties
```

```ada
--  from  .alarm[severity="critical"]
When_Property (App_Properties.Severity.Value (App_Properties.Critical))

--  from  .alarm[link]
When_Property_Set (App_Properties.Link.Id)

--  from  .alarm:not([severity="critical"])
When_Not_Property (App_Properties.Severity.Value (App_Properties.Critical))
```

The literal is named on its own and the instantiation it is handed to
resolves which enumeration it belongs to, so `[power="on"]` and
`[state="on"]` reach the right one each without the CSS having to
disambiguate. Both halves of a condition must be spelled from letters,
digits, hyphens and underscores, since both become part of an Ada
identifier.

A name the application never declared is a compile error at the
generated sheet. Dynamic mode answers the same question through the
registry: a sheet naming a property or a value that is not declared
fails to install, `Get_Last_Error` says which name, and the last good
sheet stays on the widgets — the behaviour a sheet past the state-rule
cap already has.

`tools/xml_to_ada.py` takes the same `--properties-package` flag for an
inline `<style>` block.

---

## Supported Properties

The sections below cover the whole vocabulary, 98 names, and both pipelines
carry the same list. A declaration naming anything else is dropped and
reported: `tools/css_to_ada.py` as an `unsupported-property` diagnostic,
`Adi.CSS_Parser` through `Adi.Log`. The sheet loads either way, and the
declarations beside the dropped one still apply.

A value the property's grammar rejects costs its declaration the same
way: `invalid-property-value` from the generator, `Adi.Log` from the
parser. A shorthand answers for the whole declaration rather than each
property it can fill, so `border: 1px solid` carries on its width and
style alone, while `border: 1px solid red junk` costs the whole rule
over the one token neither pipeline reads.

### The CSS-wide keywords

`initial`, `inherit` and `unset` are valid on every property, and both
pipelines read them ahead of the property's own grammar.

`initial` takes the property to its initial value. It is the whole
`Clear`, not a dropped declaration: a rule saying it takes the property
off a less specific rule, where dropping it would leave that rule's
value standing.

```css
.card       { padding: 12px; color: #eee; }
.card.plain { padding: initial; }     /* 0, not 12px */
```

A longhand clears the one value it names, so `padding-top: initial`
leaves the other three edges to the cascade. A shorthand clears every
property it fills, so `border: initial` reaches width, style and colour
and `overflow: initial` reaches both axes.

`unset` is `initial` outside the inheritable properties, and `inherit`
within them.

`inherit`, and `unset` where the property inherits, want a value taken
from the cascade above. Adi's inheritance runs from a widget to its
parts and no further, so there is nothing to take: both pipelines drop
the declaration and report it, the generator as `invalid-property-value`
and the parser through `Adi.Log`. What the cascade already gave the
property stands, and on a `::part` rule that is the widget's own value,
through `Inherit_From`.

A document's elements do have parents. There `inherit` of a property a
document inherits (`Document_Inherited_Properties`), and `unset`, take
the parent's value over any rule beneath, the default sheet's among them;
`inherit` of any other property but a colour or `box-sizing` is dropped.

`inherit` is also a `Named_Color`, and `Default_Color` is that entry, so
the colour grammar reads it: `color`, `background-color`, the four
`border-*-color` longhands, `outline-color`, and the `border`,
`border-<side>` and `outline` shorthands all take `inherit` as that
colour rather than as the keyword.

`revert` is not read as a keyword. Adi has one cascade origin, so it
would be `initial` under another name, and reading it would claim a
cascade Adi has not got; it reaches the property's own grammar and is
dropped there.

### Box Model

| Property | Values | Example |
|----------|--------|---------|
| `width` | length, `auto`, `min-content`, `max-content`, `fit-content` | `width: 200px;` |
| `height` | as `width` | `height: 40px;` |
| `min-width` | as `width` | `min-width: 100px;` |
| `max-width` | length, `none`, `min-content`, `max-content`, `fit-content` | `max-width: 50%;` |
| `min-height` | as `width` | `min-height: 24px;` |
| `max-height` | as `max-width` | `max-height: 240px;` |
| `box-sizing` | `content-box`, `border-box`; a widget sheet takes `border-box` alone | `box-sizing: border-box;` |
| `padding` | 1–4 lengths | `padding: 12px 24px;` |
| `padding-top/right/bottom/left` | length | `padding-left: 16px;` |
| `margin` | 1–4 lengths or `auto` | `margin: 0 auto;` |
| `margin-block`, `margin-inline`, `padding-block`, `padding-inline` | start [end] | `padding-inline: 8px 4px;` |
| `margin-`/`padding-` `block-start`, `block-end`, `inline-start`, `inline-end` | as the side they name | `margin-inline-start: auto;` |

The logical sides are the physical ones of a left-to-right box: `inline-start` is always the left, `direction` notwithstanding. Mapping them by direction needs the cascade to keep logical and physical declarations apart.
| `margin-top/right/bottom/left` | length or `auto` | `margin-left: auto;` |

`auto` is a margin value only. `padding: auto` and `border-width: auto` are
invalid and both pipelines drop them. `none` is a maximum size only, and
`auto` is no maximum: `max-width: auto` and `width: none` are dropped
(CSS Sizing 3 3.1-3.3). `min-content`, `max-content` and `fit-content`
are read and laid out as `auto`.

A widget's sizes are its border box: `width` and `height` include its
padding and border, and are never less than those
([Layout minimums](layout_minimums.md)). A widget sheet takes
`box-sizing: border-box` without a report, setting nothing, and refuses
the other values. A document in an HTML view sizes the box
`box-sizing` names, the content box unless it says `border-box`
([HTML view](html_view_spec.md), Box Sizing).

Writing these groups as Ada rules: the whole-group forms name every side,
an aggregate names the sides it lists and leaves the rest to the cascade.
Margin has its own setters, since it is the one group that takes `auto`.

```ada
Padding      => Set (CSS_Box (Px (12.0))),
Margin       => Set_Margin (CSS_Box (Px (6.0))),
Margin       => [Bottom => Set_Margin_Side (Px (6.0)), others => <>],
Margin       => Set_Margin (Zero_Margin, Auto_Margin,   --  margin: 0 auto
                            Zero_Margin, Auto_Margin),
Border_Color => [Top => Set_Edge_Color (C (Red)), others => <>],
Border_Style => [Top => Set_Edge_Style (Dashed), others => <>],
```

A `min-width` above a `max-width` wins, and likewise for the heights — CSS 2.1 [§10.4](https://www.w3.org/TR/CSS21/visudet.html#min-max-widths). Both bound the size an element is *used* at, so neither can be escaped by a declared `width` or by a `flex-basis`.

> **What block layout does with a child's size.** A block container stacks its children down the content area, one under the next. A child takes the `width` and `height` it declares; without a `width` it spans the content area less its own margins, and without a `height` it takes its intrinsic height — which for a child with no content is none, so it does not expand to fill the container. Percentages on either axis resolve against the container's content box.
>
> A child narrower than the content area stays where the content starts unless its side margins say otherwise. `margin: 0 auto` centres it, one auto side margin pushes it to the other edge — CSS 2.1 [§10.3.3](https://www.w3.org/TR/CSS21/visudet.html#blockwidth). Neither `gap` nor `justify-content` reaches block layout. Use `display: flex` for anything the stack cannot express, and `flex-grow` to divide what is left over.
>
> In a flex container auto margins take the line's free space on both axes instead (see the flex section). In a grid they take the free space of the item's cell, before alignment does.

#### What a percentage size resolves against

A percentage `width` or `height` needs a containing block, which only the layout has. `Get_Preferred_Size` and `Measure_At_Width` therefore report a percentage-sized axis as if it were `auto` and measure the content instead; the container resolves the percentage when it places the child.

| Layout mode | Axis | Basis |
|-------------|------|-------|
| Block | `height` | the container's content height, whether the container's own height was declared or came from its content |
| Block | `width` | the container's content width, on the same terms |
| Flex | cross size (`height` in a row, `width` in a column) | the line's cross size, taken from the container's content box |
| Flex | main size (`width` in a row, `height` in a column) | the container's content box. `flex-basis: 50%` and a `width: 50%` under the default `flex-basis: auto` both give the same base, since `auto` means *use the main size property*. That base is where `flex-grow`/`flex-shrink` start from, so a growing item still ends up larger. Items shrink in proportion to `flex-shrink` times that base less its padding and border (CSS Flexbox 9.7). |
| Grid | `width`, `height` | the cell |

A flex container whose own main size is still being decided — the question a percentage would resolve against — has nothing to take a fraction of. The item falls back to its content size there, which is what CSS does with an unresolvable percentage.

`min-height` and `max-height` limit a block child's height, a minimum above a maximum winning (CSS 2.1 §10.7); a percentage is of the same basis as `height`'s, and limits nothing while the container is measured.

`height: 100%` on a block child fills the container's content box, and `height: 50%` takes half of it, on every layout pass; `width` behaves the same way across the other axis. Unlike CSS 2.1 §10.5, the basis does not have to be a *declared* height: a container sized by its own content, or by the window, is still a basis. The alternative — treating the percentage as `auto` unless the container declares a height — would leave `height: 100%` at `0` for the common case of a root panel that the window sizes, which is the case that most needs to work.

### Borders

| Property | Values | Example |
|----------|--------|---------|
| `border` | shorthand (width style color) | `border: 1px solid #ccc;` |
| `border-top/right/bottom/left` | side shorthand (width/style/color in any order) | `border-top: 2px dashed red;` |
| `border-width` | 1–4 line widths | `border-width: 1px;` |
| `border-top/right/bottom/left-width` | line width: length, `thin`, `medium`, `thick` | `border-left-width: 4px;` |
| `border-color` | color value | `border-color: rgb(200,200,200);` |
| `border-top/right/bottom/left-color` | color value | `border-left-color: red;` |
| `border-style` | `none`, `solid`, `dashed`, `dotted`, `double`, `groove`, `ridge`, `inset`, `outset`, `hidden` | `border-style: solid;` |
| `border-top/right/bottom/left-style` | same as `border-style` | `border-bottom-style: dotted;` |
| `border-radius` | 1–4 lengths | `border-radius: 8px;` |
| `border-top-left/top-right/bottom-right/bottom-left-radius` | single length/percent | `border-top-left-radius: 10px;` |

Runtime (`Adi.CSS_Parser`) and compile-time (`css_to_ada.py`) both support `border` shorthand and side/corner longhands with standard declaration order semantics (later declarations win). A border shorthand resets the longhands it omits to their initial values: `border: dashed` takes the width to `medium` and the colour to `currentcolor` (CSS Backgrounds 3 §4.4).
`thin`, `medium` and `thick` are 1, 3 and 5px. The initial width is `medium`, and an edge whose style is `none` or `hidden` computes to width 0 whatever width it was given (§4.3): `border: solid` is 3px wide, and `border-width: 2px` alone takes no room and draws nothing. A widget style that sets a width wants a style beside it.
On a rounded box, a side's inner corner is the outer radius less that side's width, as in CSS, and a corner changes colour at its midpoint. A side of width 0 or style `none`/`hidden` is not drawn and gives its corners to the sides beside it. A radius past half the box's shorter side draws as that half.
For asymmetric corners, prefer `border-radius` shorthand when possible (for example, top-only rounding: `border-radius: 8px 8px 0px 0px;`) and use corner longhands only for targeted overrides.
A corner longhand takes one length.

> **Border-radius resolution**: each corner length is resolved through `Adi.Layout_Util.Resolve_Border_Radius_Px`, which routes the value through `Length_To_Px`. That means `border-radius: 8px` honours the `Set_Px_Maps_To_Dip` convention and the active DIP scale exactly like every other length property — `8px` on a Retina display where `Set_Px_Maps_To_Dip` is on resolves to `16` physical pixels, the same way `width: 8px` would. (`Adi.CSS_Styles.Get_Border_Radius_Px` returns raw `.Amount` values and bypasses unit handling; rendering goes through `Resolve_Border_Radius_Px`.)

### Colors

| Property | Values | Example |
|----------|--------|---------|
| `color` | color value | `color: white;` |
| `background-color` | color value | `background-color: rgb(30, 41, 59);` |
| `background` | color value; an alias for `background-color`. In an HTML view's document, the whole shorthand ([HTML view](html_view_spec.md)) | `background: #1e293b;` |
| `opacity` | 0.0–1.0 | `opacity: 0.7;` |

### Typography

| Property | Values | Example |
|----------|--------|---------|
| `font` | `[style ‖ small-caps ‖ weight ‖ width]? size [/ line-height]? family-list`, or `caption`, `icon`, `menu`, `message-box`, `small-caption`, `status-bar` | `font: bold 14px/1.5 sans-serif;` |
| `font-family` | comma-separated names, the thirteen CSS generic families among them | `font-family: "Open Sans", sans-serif;` |
| `font-size` | length, `xx-small` … `xxx-large`, `larger`, `smaller`; text draws at `Adi.Font.Max_Font_Size_Px` at most ([limits](limits.md)) | `font-size: 16px;` |
| `font-weight` | `100`–`900` (hundreds), `normal`, `bold`, `bolder`, `lighter`, and Adi's `thin`, `extra-light`, `light`, `medium`, `semi-bold`, `extra-bold`, `black` | `font-weight: 700;` |
| `font-style` | `normal`, `italic`, `oblique` with an optional angle to ±90deg (drawn as `oblique`) | `font-style: italic;` |

`font` sets `font-style`, `font-weight`, `font-size`, `line-height` and
`font-family`, resetting those it omits (CSS Fonts 4 §2.8). It reads
`small-caps` and the `font-stretch` keywords and lays neither out, Adi
having no `font-variant` or `font-width`; it does not take Adi's weight
names. A system font keyword is `system-ui` at the initial values. The
absolute sizes are those of browsers for a 16px `medium`:
9, 10, 13, 16, 18, 24, 32 and 48px; `larger` and `smaller` are
1.2 times the parent's size and 1/1.2 of it. `bolder` and `lighter` step
from the inherited weight by the table of CSS Fonts 4 §2.2 (a part's from
its widget's main part, an element's from its parent); a weight other
than a hundred is dropped.
| `text-align` | `left`, `right`, `center`, `justify`, `start`, `end` (`start` is the right in `rtl`; `justify` is not implemented and reads as `start`) | `text-align: center;` |
| `direction` | `ltr`, `rtl` (inherited) | `direction: rtl;` |
| `unicode-bidi` | `normal`, `embed`, `isolate`, `bidi-override`, `isolate-override`, `plaintext` | `unicode-bidi: bidi-override;` |
| `vertical-align` | `baseline`, `top`, `middle`, `bottom`, `text-top`, `text-bottom`, `sub`, `super` (widgets treat `sub` and `super` as `baseline`) | `vertical-align: middle;` |

> **Label horizontal alignment**: `Adi.Widget.Label` honours `text-align` by shifting the whole text block within its label-part slot, so it only shows where the slot is wider than the text. A label sized by its own padding has no spare room and is unaffected; a label with a declared width has. `start` and `end` follow `direction` (`end` is the right in `ltr`, the left in `rtl`), and `justify` renders as `start`. Wrapped text takes a different route: it has a wrap width, which is a box SDL understands, so the item asks the font cache for a variant carrying that alignment and SDL positions each line within the wrap width. The two paths never overlap — the offset is zero whenever the item wraps.

> **Label vertical alignment**: `Adi.Widget.Label` honours `vertical-align` for positioning text within the assigned label-part slot. When a label sits in a flex-row container that stretches its slot taller than the text — a fixed-height button, say (`height: 36px; padding: 7px 16px; font-size: 13px` leaves the label slot taller than a line of text) — the default `baseline` / `top` keeps text at the top of the slot, `middle` centres it, and `bottom` / `text-bottom` pins it to the bottom. A button label that looks high wants `vertical-align: middle` on its `::label` rule.
| `text-decoration`, `text-decoration-line` | `none`, or any of `underline`, `overline` and `line-through` (`blink` is read and draws nothing); in the HTML view the shorthand also takes the three below, in any order | `text-decoration: underline;` |
| `text-decoration-color`, `text-decoration-style`, `text-decoration-thickness` | a color; `solid`, `double`, `dotted`, `dashed`, `wavy`; `auto`, `from-font` (as `auto`) or a length; the HTML view only | `text-decoration: underline wavy red 2px;` |
| `line-height` | `normal`, number, length | `line-height: 1.5;` |
| `white-space` | `normal`, `nowrap`, `pre`, `pre-wrap`, `pre-line` | `white-space: nowrap;` |
| `text-overflow` | `clip`, `ellipsis` | `text-overflow: ellipsis;` |
| `text-wrap-mode` | `wrap`, `nowrap` | `text-wrap-mode: wrap;` |

#### Right-to-left text

`direction: rtl` lays a box out from the right. In the HTML view, mixed
text is ordered by the Unicode Bidirectional Algorithm (`Adi.Bidi.Algorithm`,
UAX #9): numbers and Latin words inside Hebrew or Arabic keep their
order, an `ltr` span in an `rtl` line reads left to right and the
reverse, and `unicode-bidi` (`embed`, `isolate`, `bidi-override`,
`isolate-override`, `plaintext`) acts as CSS Writing Modes 3 says (see
`docs/html_view_spec.md`, Direction). Each piece of a line at one level
is shaped (SDL_ttf over HarfBuzz) in that level's direction; HarfBuzz
mirrors brackets in right-to-left pieces.

A widget's text item is shaped as one run in the direction `Adi.Bidi`
gives it: in an `rtl` box, by its first strong character (bidi class R
or AL right-to-left, L left-to-right), left-to-right for digits with no
letter, and right-to-left for punctuation alone; in an `ltr` box SDL_ttf
guesses from the script. A widget's text mixing directions is not
reordered: `שנת 2024` as one item reverses the digits.
`unicode-bidi: bidi-override` and `isolate-override` shape a widget's
text in its box's direction whatever it holds; the other values read as
`normal` there.

Widgets with `direction: rtl`: a label's or button's text takes `start`
as the right and its icon (a check or radio indicator among them) goes
right of the text; a combo box's icon, text and arrow mirror, its text at
the right of its slot; a switch is on with its knob at the left; a box
lays out rows and grid columns from the right; a multi-column list box
fills its columns from the right. Text editing (`Text_Input`,
`Text_Editor`) stays left-to-right: the caret and selection follow
logical order, and the text is drawn from the left. A horizontal slider
still runs from the left.

`direction` inherits into a widget's parts and down the widget tree: a
widget whose own rules name none takes its parent widget's, so
`direction: rtl` on a window's root reaches every widget in it. A widget
that is no child of another (a window root, a popup or overlay) is `ltr`
unless it says otherwise. When a widget's own direction comes out
different, or the tree changes, the widgets under it read their parent's
again as they are resolved, and lay out again, their geometry unchanged
or not. An app with no `rtl` anywhere reads no parent at all.

#### Wrapping never breaks a word

Lines break at whitespace only. A box narrower than the widest word does not stack that word into fragments — the word is drawn past the edge, and clipping is then whatever `overflow` says. Every path agrees on this: `Adi.Widget.Effective_Wrap_Width` floors the wrap width at the widest word, and measurement, layout's re-measure pass and the renderer all wrap through it, so a container reserves the room the text will actually occupy.

The policy approximates CSS `overflow-wrap: normal`: flooring the whole column at the widest word also lets *shorter* words share a line wider than the box really is. `overflow-wrap` is the HTML view's only.

### Layout & Display

| Property | Values | Example |
|----------|--------|---------|
| `display` | `none`, `block`, `inline`, `inline-block`, `flex`, `inline-flex`, `grid`, `inline-grid`; `flow-root`, `table`, `inline-table`, `table-caption`, `contents` in the HTML view only | `display: flex;` |
| `position` | `static`, `relative`, `absolute`, `fixed`, `sticky` | `position: relative;` |
| `float` | `none`, `left`, `right`, `inline-start`, `inline-end`; the HTML view only | `float: right;` |
| `clear` | `none`, `left`, `right`, `both`, `inline-start`, `inline-end`; the HTML view only | `clear: both;` |
| `border-collapse` | `separate`, `collapse`; inherited; the HTML view only | `border-collapse: collapse;` |
| `caption-side` | `top`, `bottom`; inherited; the HTML view only | `caption-side: bottom;` |
| `border-spacing` | one or two lengths (across, down), no `%`; inherited; the HTML view only | `border-spacing: 2px 4px;` |
| `overflow-wrap`, `word-wrap` | `normal`, `break-word`, `anywhere`; inherited; the HTML view only. `word-break: break-word` is read as `anywhere` | `overflow-wrap: anywhere;` |
| `z-index` | `auto`, integer, or a `calc()` of numbers, rounded; the HTML view only | `z-index: 10;` |
| `transform` | `none`, or a list of `translate()`, `translateX()`, `translateY()`, `translate3d()` and `translateZ()` with a zero z, and functions that do nothing: `rotate()`, `rotateX()`, `rotateY()`, `rotateZ()`, `skew()`, `skewX()`, `skewY()` of 0, `scale()`, `scaleX()`, `scaleY()`, `scaleZ()` of 1; any other drops the declaration; the HTML view only | `transform: translate(-50%, 4px);` |
| `translate` | `none`, or one or two lengths and a zero z; the HTML view only | `translate: 0 100%;` |
| `top` | `auto`, length (`px`, `%`, `dp`/`dip`, `em`, `rem`, viewport units) | `top: 10px;` |
| `right` | `auto`, length | `right: 20%;` |
| `bottom` | `auto`, length | `bottom: 5dp;` |
| `left` | `auto`, length | `left: auto;` |
| `inset` | one to four of `auto` or a length: top, right, bottom, left, as `margin` takes them | `inset: 0;` |
| `overflow` | one or two of `visible`, `hidden`, `scroll`, `auto`, `clip` | `overflow: hidden auto;` |
| `overflow-x` | `visible`, `hidden`, `scroll`, `auto`, `clip` | `overflow-x: hidden;` |
| `overflow-y` | `visible`, `hidden`, `scroll`, `auto`, `clip` | `overflow-y: auto;` |
| `visibility` | `visible`, `hidden`, `collapse` | `visibility: hidden;` |

`overflow` is treated as shorthand only: one value sets both `overflow-x` and `overflow-y`, two set `overflow-x` then `overflow-y` (CSS Overflow 3, 3.1).
Resolved styles store only axis values (`Overflow_X`, `Overflow_Y`), and normal CSS order/override rules apply.

`clip` clips like `hidden` without making the box a scroll container: the axis keeps its automatic content minimum and starts no block formatting context.

A block box scrolling across (`overflow-x: auto|scroll`) lays its children out on a line as wide as the widest of them needs: its declared width, or its content minimum where it leaves width and `min-width` to its content — text that does not wrap, a row of controls. So content wider than the viewport is laid out at its width, and a child of auto width spans the whole line. The minimum, not the preference: text that wraps still wraps at the viewport. Percentages and auto margins resolve against the content box. Right to left the line runs past the left edge. How far a box scrolling across reaches (`Get_Scroll_Content_Width`) is the union of its descendants' boxes, stopping at one that clips across. Text drawn past its own box adds nothing; the line exists so that it rarely has to.

Such a box scrolls across with the wheel's `x`, or its `y` with Shift held, which SDL leaves vertical (a wheel already across, as macOS sends it, is taken as it is). The offset starts at the inline start: left to right at 0 and running right, right to left at 0 and running negative, left (CSSOM `scrollLeft`); content past the inline start cannot be reached. A notch leaves momentum, as down; a finger drags it across and flings it. A wheel or a finger goes to the nearest box under the pointer that can still move that way, and what it cannot take to the box around it, on either axis. Left and Right scroll across what the focused widget does not take (see `docs/architecture.md`, Scrolling by keys).

The bar across is `::scroll-x` and its knob `::knob-x`, each with states of its own, so hovering one bar lights only that bar. It reads its thickness from `height` and its knob's least length from `min-width` (or `width`); margin and padding at its left and right inset its ends, at its bottom its outer edge. A part the sheet does not style takes its counterpart down's, `::scroll` or `::knob`, read turned a quarter, the track and the knob each on their own: `width` as thickness, `min-height` as the knob's least length, the top and bottom edges as the ends, the right as the outer edge. Both bars overlay the content box: down at its inline end, which right to left is the left (as Blink and Gecko place it), across at its bottom. Where both show, each stops short of the other and the corner between them stays empty. As down, `overflow-x: scroll` always shows the bar and `auto` only while there is something to scroll to; a press on the track pages by 90% of the viewport and the knob drags.
The axes compute together, for widgets and documents alike (CSS Overflow 3, 3.1): beside an axis that is `hidden`, `scroll` or `auto`, `visible` computes to `auto` and `clip` to `hidden`. So `overflow-y: auto` alone scrolls and clips across too, and the box carries no automatic minimum on either axis; `overflow: hidden auto` scrolls down only.

#### Position behavior

`position: static` (default) — normal flow, inset properties are ignored.

`position: relative` — child stays in normal flow. After placement, a visual offset is applied: `x += left - right`, `y += top - bottom`. Flow space is unchanged.

`position: absolute` — child is removed from flow (excluded from flex/grid sizing and placement). The containing block is the direct parent's content box. Inset offsets position the child within that box. If both horizontal insets are set and width is not explicit, width is derived as `content_width - left - right`. Same for vertical. If only `right` (or `bottom`) is set with a known size, the child anchors from that edge. Its margins count: between two insets of an axis `auto` ones share the space left, so `inset: 0; margin: auto` centres a child of a set size, or of one its `max-width` and `max-height` cap (CSS 2.1 §10.3.7, §10.6.4). `min-*` and `max-*` limit the size whichever way it is found, a minimum winning. On an axis without insets a flex container places it by `justify-content` and `align-items`/`align-self`, as if it were its only item (CSS Flexbox §4.1); any other container, at the content box's start.

`fixed` and `sticky` are parsed and have no layout effect.

Inset properties (`top`, `right`, `bottom`, `left`, and the `inset` shorthand) default to `auto` (meaning "not set"). The `auto` keyword is supported and parsed explicitly. An inset set to `auto` has no positional effect; only `Fixed` insets (concrete lengths or percentages) participate in offset and sizing calculations.

### Visibility And Participation

Adi distinguishes hard-hide and soft-hide behavior:

| Mechanism | Layout | Paint | Hit/Focus | Notes |
|----------|--------|-------|-----------|-------|
| `Set_Flag(..., Visible, False)` | no | no | no | Imperative hard hide; subtree excluded |
| Main-part `display:none` | no | no | no | CSS hard hide; subtree excluded |
| `visibility:hidden` | yes | no | no | Soft hide; descendants may override with `visibility:visible` |
| `visibility:collapse` | yes | no | no | Alias of `hidden` |

Additional part behavior:

- `display:none` on a `::part` removes that part from rendering and from internal part layout (for widgets that have internal part layout, e.g. label/combo).
- `visibility:hidden` on a `::part` keeps its layout slot but suppresses rendering/interaction.

### Flexbox Container

| Property | Values | Example |
|----------|--------|---------|
| `flex-direction` | `row`, `row-reverse`, `column`, `column-reverse` | `flex-direction: column;` |
| `flex-wrap` | `nowrap`, `wrap`, `wrap-reverse` | `flex-wrap: wrap;` |
| `flex-flow` | `flex-direction` and `flex-wrap`, either or both in either order; the one left out is reset | `flex-flow: column wrap;` |
| `justify-content` | `normal`, `stretch`, `flex-start`, `flex-end`, `left`, `right`, `center`, `space-between`, `space-around`, `space-evenly` | `justify-content: center;` |
| `align-items` | `normal`, `flex-start`, `flex-end`, `self-start`, `self-end`, `center`, `baseline`, `stretch` | `align-items: stretch;` |
| `align-content` | `normal`, `flex-start`, `flex-end`, `center`, `space-between`, `space-around`, `space-evenly`, `stretch` | `align-content: center;` |
| `gap` | one or two lengths (`row column`) | `gap: 12px;` / `gap: 4px 14px;` |
| `row-gap` / `column-gap` | length | `row-gap: 4px;` |
| `grid-gap`, `grid-row-gap`, `grid-column-gap` | the same as `gap`, `row-gap`, `column-gap` | `grid-gap: 8px;` |

Both axes live in a single `Gap` value, which records *which* axes a rule named. Merging is therefore per axis, within a rule and across the cascade alike — a rule saying only `row-gap` leaves the column gap alone:

```css
.base    { gap: 10px; }        /* both axes */
.compact { row-gap: 4px; }     /* rows only */
/* class="base compact" → 4px between rows, 10px between columns */
```

Building rules in Ada follows the same shape: `Gap (L)` and `Gap (Row, Column)` name both axes, while `Gap_Row (L)` / `Gap_Column (L)` name one and leave the other for whatever the cascade already established.

### Flexbox Item

| Property | Values | Example |
|----------|--------|---------|
| `flex-grow` | number | `flex-grow: 1;` |
| `flex-shrink` | number | `flex-shrink: 0;` |
| `flex-basis` | `auto`, `content`, length | `flex-basis: 200px;` |
| `flex` | `none`, `auto`, or grow [shrink] and a basis in either order | `flex: 1;` / `flex: 0 0 200px;` |
| `align-self` | `auto`, `normal`, `flex-start`, `flex-end`, `self-start`, `self-end`, `center`, `baseline`, `stretch` | `align-self: center;` |
| `order` | integer | `order: -1;` |

A flex child's `auto` margins take the free space left once `flex-grow` has had its share, before `justify-content` and `align-self` ([§8.1](https://www.w3.org/TR/css-flexbox-1/#auto-margins)): along the line all of its auto margins share it alike, across it each child takes what the line leaves it. So `margin: auto` centres a child both ways and `margin-left: auto` pushes it, and what follows, to the end of a row. A child with an auto margin across is not stretched. Where nothing is left they are zero.

In a container with `direction: rtl` a row runs from the right: `flex-start` and `start` are the right edge, the first item is rightmost, its right margin is its starting one, and `row-reverse` runs from the left. A column's cross-start is the right edge, so `align-items: flex-start` puts its items at the right. Widgets laying out their own parts in a row (a label's or button's icon and text, a combo box's icon, text and arrow) mirror the same way.

Two values are read and have no effect:

- **`baseline`** (on `align-items` and `align-self`) falls back to `flex-start`. Aligning to a shared baseline needs per-item text metrics the flex pass leaves uncollected.
- **`order`** is parsed and resolved; items lay out in document order.
- **`normal`**, the initial value of `justify-content`, `align-items` and `align-content`, is `flex-start` in the first and `stretch` in the others; `justify-content: stretch` is `flex-start`.

### Grid

| Property | Values | Example |
|----------|--------|---------|
| `grid-template-columns` | [track list](#track-lists), a count of columns, or `none` | `grid-template-columns: [full-start] 1fr [content-start] 40rem [content-end] 1fr [full-end];` |
| `grid-template-rows` | the same | `grid-template-rows: [top] auto [bottom];` |
| `grid-template` | rows `/` columns; area strings, each with its row's size and line names, and `/` columns; or `none`. Sets all three `grid-template-*` | `grid-template: 'head head' 40px 'nav main' / 200px 1fr;` |
| `grid-auto-rows`, `grid-auto-columns` | track sizes, without names or `repeat()` | `grid-auto-rows: minmax(40px, auto);` |
| `grid-auto-flow` | `row` or `column`, `dense`, or both | `grid-auto-flow: column dense;` |
| `grid` | a `grid-template`; or `auto-flow` [`dense`] [auto rows] `/` columns; or rows `/ auto-flow` [`dense`] [auto columns]. Sets those six properties, what it leaves out to its initial value | `grid: auto-flow 40px / 1fr 1fr;` |
| `grid-template-areas` | one quoted string per row, or `none` | `grid-template-areas: 'head head' 'nav main';` |
| `grid-column`, `grid-row` | a line, or start / end | `grid-column: content-start / span 2;` |
| `grid-column-start`, `grid-row-start`, `grid-column-end`, `grid-row-end` | a line | `grid-column-end: -1;` |
| `grid-area` | one to four lines: row-start / column-start / row-end / column-end | `grid-area: main;` |
| `justify-items` | `normal`, `stretch`, `[first \| last] baseline`, `[safe \| unsafe]? start \| end \| center \| self-start \| self-end \| flex-start \| flex-end \| left \| right`, `legacy`, `legacy` with `left`, `right` or `center` | `justify-items: center;` |
| `justify-self` | `auto` and the same but `legacy` | `justify-self: end;` |
| `place-items` | `align-items` [`justify-items`], the second taking the first when left out | `place-items: center;` |
| `place-self` | `align-self` [`justify-self`] | `place-self: start end;` |
| `place-content` | `align-content` [`justify-content`] | `place-content: center space-between;` |

`justify-items` and `justify-self` (CSS Box Alignment 3 §6.2, §6.3) apply
in grids; flex layout ignores them as CSS does, and block
layout does not justify boxes. `flex-start` is read as `start` and
`flex-end` as `end`. `self-start` and `self-end` are the sides the item's
own `direction` starts and ends at, wherever a value takes them. `safe`
and `unsafe` are read before a position and not kept: a position
overflows either side. `first baseline` is `baseline`. A `place-content` of
one value is dropped where `align-content` and `justify-content` do not
both take it. A grid places its tracks by `justify-content` and
`align-content`, and an item in its cell by `justify-self` across and
`align-self` down, else the grid's `justify-items` and `align-items`. An
item whose size is `auto` fills its cell under `stretch` and `normal`;
otherwise it is as large as its content.

A line (CSS Grid 8.3) is `auto`; an integer other than zero, negative
counting from the end of the explicit grid; a name, or a name with an
integer (`col 2`, `col -1`); or `span` with a positive integer, a name,
or both (`span 2`, `span col`, `span col 2`). Names keep their case. A
shorthand given one name sets its end line to that name too, and
`grid-area` fills its missing lines as CSS Grid 8.4 says.

In a container with `direction: rtl` column 1 is at the right and the tracks run leftwards from the container's right edge.

Items are placed by CSS Grid 8.5. An item with both a column and a row
goes there, overlapping or not. An item with only a row takes the first
free columns in that row. The rest follow one cursor row by row to the
first area nothing placed covers; an item with only a column moves down to
the first row where that column is free. `dense` starts each from the
first cell again, and `column` swaps rows and columns. Items past the
template, or before it, make implicit tracks.

#### Named lines

Brackets in a track list name the line they stand at, before, between or
after the sizes, inside `repeat()` too; a line has one pair of
brackets. Each area of `grid-template-areas` names its edges `name-start` and
`name-end` as well. A line resolves as CSS Grid 8.3 and 8.3.1 say: a
name alone first takes the first `name-start` (for a start line) or
`name-end` (for an end line), so `grid-column: content` spans the lines
`[content-start]` and `[content-end]`, and `grid-area: main` an area's
rows and columns; otherwise the N-th line of the name, counted from the
end for a negative N. Lines past the explicit grid carry every name, so
a name with too few lines lands past the grid, on an implicit track.
Two lines the wrong way round swap, an equal pair spans one track, of
two spans the end's is dropped, and a span of a name with nothing to
count from spans one track.

Each of the four lines cascades on its own: `grid-row: 3` in one rule
and `grid-column: content` in another both stand.

#### Named areas

`grid-template-areas` names the cells of the grid, a run of dots marking
an empty one; each name must cover one rectangle, every row has as many
cells, and a template holds at most 16 columns and 32 rows. A template
that breaks any of these is invalid and the declaration is dropped. Its
rows and columns count toward the explicit grid alongside the track
lists; columns it adds past the track list are `auto`.

An item with `grid-area: name` names all four of its lines `name`, which
resolve to the area's `name-start` and `name-end` lines; a later
`grid-row` or `grid-column` replaces the two lines it names. A name the
container lacks resolves past the explicit grid, as above.

From Ada, `Grid_Template_Areas ("'head head' 'nav main'")` and
`Grid_Area ("main")` on a composer chain. A line is
`.Grid_Line (Column_Start_Line, Grid_Line (Name => "content"))`, and a
track list's line names `Line_Names ("1 full-start/2 content-start")`,
in `Adi.Grid_Lines`' normal form. The numeric setters `.Grid_Column`,
`.Grid_Row` and their spans fill the numeric fields and name the line
as well (`.Grid_Column (4)` the start line 4, `.Grid_Column_Span (2)` the
end line `span 2`), so they cascade as the longhands do.

#### Track lists

A track list is sizes between spaces, with `[line names]` and `repeat()`
(CSS Grid 7.2). Columns and rows are sized by CSS Grid 12, in widgets and
the HTML view alike:

| Size | Meaning |
|-------|---------|
| a length, a percentage, `calc()` | That size. A percentage is of the grid's content box, and `auto` while that is not known |
| `auto` | Between the items' minimum and their preferred size, sharing free space under `justify-content` or `align-content` `normal` and `stretch` |
| `Xfr` | A share of the space the other tracks leave (e.g. `1fr`, `2fr`), no less than the items' minimum |
| `min-content`, `max-content` | The items' min-content or max-content contributions |
| `minmax(min, max)` | From `min` up to `max`; `min` may not be `fr`. `minmax(0, 1fr)` does not hold its items' minimum |
| `fit-content(length)` | The items' preferred size, up to the length, no less than their minimum |
| `repeat(N, track list)` | The sizes and line names N times: `repeat(3, auto) 1fr` is `auto auto auto 1fr` |
| `repeat(auto-fill, ...)`, `repeat(auto-fit, ...)` | As many times as fit; `auto-fit` drops the tracks no item is in |

Implicit tracks take `grid-auto-rows` and `grid-auto-columns`, `auto`
where those are not set.

A list holds one auto-repeat, beside sizes that have a length or a
percentage on one side at least (CSS Grid 7.2.3.2): `1fr repeat(auto-fill,
100px)` is invalid. A number is no length but for 0.

Examples:

```css
/* Three content-sized columns then one stretching column */
grid-template-columns: auto auto auto 1fr;

/* Two equal stretching columns */
grid-template-columns: repeat(2, 1fr);

/* Fixed sidebar + content area */
grid-template-columns: 200px 1fr;

/* Uniform 3-column grid, same as repeat(3, 1fr) */
grid-template-columns: 3;
```

**Sizing semantics:**
- A grid sized by its content (e.g. centred in a flex column) has `fr` columns as wide as their content unwrapped, in the proportions they name; text in them wraps where the grid is given less ([Layout minimums](layout_minimums.md#grid)).
- A template counts the tracks its list holds; `Grid_Columns` and `Grid_Rows` count where the list has none. `grid-template-columns: 3` is three `1fr` columns, `grid-template-rows: 3` a count of rows without sizes, and `0` a track of 0px.
- `grid-template-columns: none` is the property's initial value and names both: a count of zero and a track list of no tracks. Both are named values rather than absences, so a rule declaring `none` takes the tracks off a less specific rule.
- A value outside the grammar is invalid, and the whole declaration is dropped: `grid-template-columns: red blue` leaves the property to the cascade rather than becoming two columns.
- A template past `Max_Grid_Tracks` (16) keeps its count and gives up its sizes, and columns their line names; with an auto-repeat it is invalid, as is a `grid-auto-*` list past it.

**Ada static form** (generated by `css_to_ada.py` and usable directly in Ada):

```ada
Grid_Column_Tracks => Set (Track_List ([1 .. 3 => Auto_Track, 4 => Fr_Track (1.0)]))
```

The tracks are `Auto_Track`, `Min_Content_Track`, `Max_Content_Track`,
`Length_Track (Px (120.0))`, `Fr_Track (1.0)`, `Fit_Content_Track (Pct
(50.0))` and `Minmax_Track ((By_Length, Px (100.0)), (By_Flex, 1.0))`,
whose minimum cannot be flexible; each of the others but
`Fit_Content_Track` is the `minmax()` it stands for. `Track_List` takes the line names and an
auto-repeat after them: `Track_List ([1 => Length_Track (Px (100.0))],
Repeat => (Auto_Fill, First => 1, Last => 1, Names => No_Line_Names))`.
`Set` of the initial list is the cleared track key, which is what `none`
comes to.

### Outline

Outline is drawn outside the border box without affecting layout — ideal for focus indicators.

| Property | Values | Example |
|----------|--------|---------|
| `outline` | shorthand (width style color) | `outline: 2px solid rgb(208, 188, 255);` |
| `outline-width` | line width: length, `thin`, `medium`, `thick` | `outline-width: 3px;` |
| `outline-style` | `none`, `solid`, `dashed`, `dotted` | `outline-style: solid;` |
| `outline-color` | color value | `outline-color: rgb(100, 200, 50);` |
| `outline-offset` | length | `outline-offset: 2px;` |

Unlike `border`, outline does not shift surrounding content and respects `border-radius` for rounded widgets.
The initial width is `medium`, 3px, and an outline of style `none` computes to width 0 (CSS UI 4 §4.2); the shorthand resets what it omits.

### Visual Effects

| Property | Values | Example |
|----------|--------|---------|
| `box-shadow` | offset-x offset-y blur spread color, the color in any form and either side of the lengths; drawn outside the border edge only, so a translucent box shows none of it | `box-shadow: 0 4px 12px rgba(0,0,0,0.2);` `box-shadow: 0 2px 4px #1e293b;` |
| `cursor` | `auto`, `default`, `pointer`, `text`, `move`, `not-allowed`, `wait`, `crosshair`, `grab`, `grabbing`, `ns-resize`, `ew-resize`, `nesw-resize`, `nwse-resize` | `cursor: pointer;` |

### Background Images

| Property | Values | Example |
|----------|--------|---------|
| `background-image` | `none`, `url(...)`, `linear-gradient(...)`; one image, but in a document | `background-image: linear-gradient(to bottom, #fff, #000);` |

#### Linear gradients

`linear-gradient()` fills the widget background with a color gradient. The gradient
renders *over* `background-color`, so alpha gradients composite over a solid color.

```css
.card   { background-image: linear-gradient(to bottom, #eee, #aaa); }
.btn    { background-image: linear-gradient(to right, rgb(30,100,200), rgb(10,50,120)); }
.diag   { background-image: linear-gradient(45deg, red, blue); }
.multi  { background-image: linear-gradient(to bottom, red 0%, green 50%, blue 100%); }
```

**Supported syntax:**

| Feature | Supported | Not supported |
|---------|-----------|---------------|
| Direction keywords | `to top`, `to right`, `to bottom` (default), `to left`, `to top right`, `to bottom right`, `to bottom left`, `to top left` | — |
| Angle units | `deg`, `rad`, `grad`, `turn` | — |
| Stop colors | any `<color>`; `currentcolor` is the `color` | — |
| Stop positions | `<n>%`; omit for auto-distribution | `px`, `em`, other length units |
| Max stops | 16 | — |
| Color hints | not supported (`red, 30%, blue` midpoint syntax) | — |
| `repeating-linear-gradient()` | not supported | — |
| `radial-gradient()` | not supported | — |

From Ada, `Linear_Gradient (Angle, Stops, Count)` builds the value; no
access type allocates one. Its `Gradient` field is a `Gradient_Id`, a
handle (`No_Gradient` for none), declared in the nested package
`Gradient_Handles` and renamed beside the record (the package name is
visible too). Equal handles are equal gradients; a document's and the
application's are compared by value.
`Gradient_Of (B.Gradient)` reads it: a reference, null for none or for a
gradient of a document since released, read where it is used and not
kept.

**Rounded-rect limitation:** 3+ stops on non-axis-aligned rounded rects may show
per-triangle color artifacts (fan triangulation is not geometrically exact for
multi-stop gradients).

#### URL images

Background images are resolved via `Adi.Assets.Get_Image` — the URI is looked up in the registered asset search paths. Register paths before widget creation:

```ada
Adi.Assets.Add_Path ("assets");
Adi.Assets.Add_Path ("assets/images", Scheme => "app");
```

Then use in CSS:

```css
.hero { background-image: url(hero.jpg); object-fit: cover; }
.icon-panel { background-image: url(app://panel-bg.png); }
```

Plain paths (e.g. `bg.jpg`) search directories registered with an empty scheme. Scheme URIs (e.g. `app://panel-bg.png`) search directories registered with that scheme.

Images are loaded as CPU surfaces and GPU textures are created lazily at render time — no renderer dependency at style/load time.

#### Sprite and crop URLs

`Get_Image` accepts query parameters in the URL to extract regions or symbols from larger source images:

| Syntax | Mode | Example |
|--------|------|---------|
| `file.svg?id=name` | SVG sprite — extract `<symbol id="name">` from the sprite sheet | `url(icons.svg?id=home)` |
| `file.png?x=N&y=N&w=N&h=N` | Raster crop — extract a pixel rectangle from the source | `url(tileset.png?x=0&y=32&w=16&h=16)` |
| `file.png?render=pixelated` | Texture scale mode — `pixelated`, `nearest`, or `linear` | `url(tile.png?render=pixelated)` |

Parameters can be combined: `url(tileset.png?x=0&y=0&w=16&h=16&render=pixelated)`.

SVG sprite images are tintable by default — CSS `color` applies as a tint. Raster crop coordinates are clamped to source image bounds. The source sprite sheet or image is cached and shared across all extractions from the same file.

### Image Sizing

| Property | Values | Example |
|----------|--------|---------|
| `object-fit` | `fill`, `contain`, `cover`, `none`, `scale-down` | `object-fit: cover;` |
| `object-position` | `center`, keyword pairs (`left top`, `top center`, ...), or 1-2 length/percent offsets | `object-position: center center;` |

`object-position` reads the forms above; a mixed edge-offset form is rejected.

#### Tintable images

Images loaded with `Tintable => True` (via `Load_SVG_Path`, `Load_SVG_From_String`, `SVG_Sprites.Get_Image`, or the `?id=` sprite URL syntax) are rendered white-on-transparent. The renderer automatically applies the resolved CSS `color` as a tint using SDL hardware color modulation (multiply). This lets standard CSS `color` — including `:hover` and class-based overrides — control icon color:

```css
.my-label::icon { color: #333; }
.my-label:hover::icon { color: #0088ff; }
```

Since `color` is an inheritable property, setting it on the widget makes `::icon` parts inherit it automatically:

```css
.toolbar-btn { color: #666; }
.toolbar-btn:hover { color: white; }
/* ::icon inherits the color */
```

### SVG Painting

The painting properties of SVG 2 §13 and CSS Fill and Stroke 3, as SVG 2
defines their values. All inherit, in a widget's parts and down an HTML
view's document. Every sheet parses and resolves them, and `@supports`
reports them. An HTML view draws them on inline SVG, with the SVG
presentation attributes as hints below the document's rules
([HTML view](html_view_spec.md), Drawing inline SVG); widgets draw none
of them yet.

| Property | Values | Initial | Example |
|----------|--------|---------|---------|
| `fill` | `<paint>` | `black` | `fill: currentColor;` |
| `stroke` | `<paint>` | `none` | `stroke: url(#grad) red;` |
| `stroke-width` | length, percentage or number; not negative | `1px` | `stroke-width: 2;` |
| `fill-opacity` | number or percentage, clamped to [0, 1] | `1` | `fill-opacity: 50%;` |
| `stroke-opacity` | number or percentage, clamped to [0, 1] | `1` | `stroke-opacity: 0.4;` |
| `fill-rule` | `nonzero`, `evenodd` | `nonzero` | `fill-rule: evenodd;` |
| `stroke-linecap` | `butt`, `round`, `square` | `butt` | `stroke-linecap: round;` |
| `stroke-linejoin` | `miter`, `round`, `bevel` | `miter` | `stroke-linejoin: bevel;` |
| `stroke-dasharray` | `none`, or lengths, percentages and numbers separated by white space and commas; none negative | `none` | `stroke-dasharray: 4, 2 1;` |
| `stroke-dashoffset` | length, percentage or number | `0` | `stroke-dashoffset: -3;` |
| `stroke-miterlimit` | number of at least 1 | `4` | `stroke-miterlimit: 8;` |

`<paint>` is `none`, a color, `url(...)` optionally followed by `none` or
a color, `context-fill` or `context-stroke`. `currentColor` stays the
keyword in the resolved style, for the renderer to take from `color`. A
`url()` keeps its reference as written and its fallback, which the
renderer reads where the reference names no paint server; without one
that is no paint. `context-fill` and `context-stroke` compute to
themselves and inherit as the keywords; they are used as the paint of a
context element (a marker's or `use`'s), and with none as `none` (SVG 2
§13.2). Nothing supplies a context element yet, so
`Adi.CSS_Styles.Used_Paint`, which a renderer reads a paint through,
answers `No_Paint` for both.

A number is a length in px, one user unit. A percentage in
`stroke-width`, `stroke-dashoffset` or `stroke-dasharray` is of the
normalized diagonal of the SVG viewport, √(width² + height²)/√2; it is
kept as a percentage, for the renderer to resolve. A dash list stays as written:
the renderer repeats an odd count and reads an all-zero list as `none`.
More than `Adi.CSS_Styles.Max_Dash_Array_Length` (64) values make the
declaration invalid. A value below 1 for `stroke-miterlimit` is invalid,
as CSS Fill and Stroke 3 §4.2.5 says.

A resolved style holds a paint as a `Paint_Id` and a dash list as a
`Dash_Array_Id`, handles into stores `Adi.CSS_Styles` keeps (one entry per
distinct value, never released); `Paint_Of`, `Dash_Count` and `Dash_At`
read them. Past `Max_Paints` (32,768) paints or `Max_Dash_Arrays` (8,192)
lists a new value reads as `none`, and is reported. In Ada: `Style_Of.Fill (Paint (C (Red))).Stroke (Paint_URL
("#g", Fallback_None)).Stroke_Dasharray (Dashes ([Px (4), Px (2)]))`.

A transition holds a paint, a dash list and the three keywords to its
midpoint; the widths, opacities, offset and miter limit take their target
at once.

### List Styling

| Property | Values | Example |
|----------|--------|---------|
| `list-style` | shorthand | `list-style: disc inside;` |
| `list-style-type` | `none`, `disc`, `circle`, `square`, `decimal`, custom string | `list-style-type: circle;` |
| `list-style-image` | `url(...)` | `list-style-image: url(icon.png);` |
| `list-style-position` | `outside`, `inside` | `list-style-position: inside;` |

### Transitions

| Property | Values | Example |
|----------|--------|---------|
| `transition` | property duration [easing] | `transition: background-color 200ms ease-out;` |

Transition syntax:

```css
transition: <property> <duration> [easing];
transition: background-color 200ms ease-out;
transition: all 300ms ease-in-out;
transition: color 150ms ease-out, background-color 150ms ease-out;
```

Animatable properties: `all`, `color`, `background-color`, `border-color`, `border-width`, `border-radius`, `padding`, `margin`, `opacity`, `box-shadow`, `font-size`.

Layout-affecting properties (`padding`, `margin`, `border-width`, `font-size`) trigger relayout during animation. Visual-only properties (`color`, `background-color`, `border-color`, `border-radius`, `opacity`, `box-shadow`) trigger repaint only, avoiding the cost of full relayout.

Easing functions: `linear`, `ease`, `ease-in`, `ease-out`, `ease-in-out`.

Duration formats: `100ms`, `0.3s`.

---

## Value Types

### Lengths

| Unit | Description |
|------|-------------|
| `px` | Physical pixels by default (and the default when no unit is given), but **logical when `Adi.Layout_Util.Set_Px_Maps_To_Dip` is enabled**, in which case it scales exactly like `dp`. |
| `pix` | **Always physical pixels**, 1:1 with the framebuffer. An Adi extension, not CSS. Ignores the display scale, the UI scale and the `px` → dip mapping, so `1pix` is one renderer pixel on every display and under every setting. A font size in `pix` still takes the accessibility text scale. |
| `dip` / `dp` | **Always** density-independent pixels. Multiplied by the current OS display scale and app-level UI scale, so `1dp` is one CSS-style "logical pixel" (≈ one pixel on a 1× display, two on a 2× Retina, etc.). |
| `em` | Relative to element font size |
| `rem` | Relative to the window root font size (default `16px`). Set programmatically via `Adi.Window.Set_Root_Font_Size(W, Length_Value)`, or drive it from CSS with `Adi.CSS_Source.Attach_Window(Source, W)` + `:root { font-size: ... }`. |
| `%` | Percentage of parent |
| `vw` | Viewport width percentage |
| `vh` | Viewport height percentage |
| `vmin` / `vmax` | Percentage of the viewport's smaller / larger side |
| `vi` / `vb` | `vw` / `vh`: Adi writes horizontally |
| `svw`, `lvw`, `dvw`, `svh`, … | The small, large and dynamic viewport forms of each unit above (CSS Values 4 6.1.2): the viewport itself, which no UI chrome resizes |
| `ex` / `ch` | Half an `em`, the fallback browsers use without the font's metrics |
| `in`, `cm`, `mm`, `Q`, `pt`, `pc` | Absolute lengths read as `px` at 96 to the inch (CSS Values 4 6.2): `1in` = `2.54cm` = `25.4mm` = `101.6Q` = `72pt` = `6pc` = `96px`; in `calc()` too |

A widget sheet reads a number without a unit as `px`; in a document's
sheet a number other than 0 is no length. In either a negative padding,
size, border or outline width, radius, gap, flex basis, font size, line
height or box-shadow blur drops the declaration, and the generator
reports it as `invalid-property-value`; so does a negative `mask-size` in
a document's, the one that takes the property. Margins and offsets may
be negative. A `calc()` is no literal: one that comes out negative is
read, and a size, padding, border width, radius, gap or flex basis it
gives is laid out as 0. In a quirks-mode document a number is a `px` length in
the properties CSS Values 4 appendix C names (the four border widths and
`border-width`, `top`/`right`/`bottom`/`left`, `font-size`,
`vertical-align`, `border-spacing`, the sizes, and the physical margins and paddings with
their shorthands), not inside `calc()` and not in other shorthands. The
SVG stroke lengths take a number in any sheet.

A number, a length's included, is a CSS `<number>`: an optional sign,
digits with an optional fraction or a fraction alone (`.5`), and an
optional exponent (`1e3`). `5.` is no number, and neither is a magnitude
past a float's range (`1e999`).

Layout takes a length's amount, and the pixels it resolves to, at most
`Adi.Core.Max_Length_Px` (2²⁵) in magnitude, clamping past it (CSS Values
4 §4 lets an implementation clamp to the range it supports); so too
`flex-grow`, `flex-shrink`, an `fr` and a `line-height` number. A
coordinate or extent handed the renderer as an integer saturates at
`Adi.Core.Max_Device_Coordinate` ([limits](limits.md)).

`dp`/`dip` lengths follow the active OS display scale and the current app-level UI scale. Font-related length conversion also applies the current text scale. Application code should normally set those user scales via `Adi.Window.Set_UI_Scale` and `Adi.Window.Set_Text_Scale`.

#### `calc()`, `min()`, `max()`, `clamp()`

Wherever a length goes, an expression can: `width: calc(100% - 16px)`,
`padding: max(4px, 1em)`, `font-size: clamp(12px, 2vw, 20px)`. It takes
`+` and `-` (white space on both sides), `*` and `/` by a number,
parentheses, and the four functions nested, `min()` and `max()` with any
number of arguments; each length is converted as it would be alone, so a
percentage is of the container and an `em` of the font. An expression in
one unit is that length; `calc(2px * 3)` is `6px`.

In Ada, `Adi.CSS_Calc` builds the same length from typed parts:
`Calc (+Pct (100.0) - (+Px (16.0)))`, with `Num` for a number and `Min`,
`Max` and `Clamp`; unary `+` binds looser than `*`, so a length it
converts is parenthesised before one: `(+Px (2.0)) * Num (3.0)`. A part
CSS would refuse — a length times a length, a length plus a number —
raises `Constraint_Error`. `tools/css_to_ada.py` writes a sheet's
expressions so, folding the ones in one unit to plain lengths, and withs
`Adi.CSS_Calc` for a sheet that has one; nothing is parsed at run time.
An expression the grammar refuses, or one past what a 32-bit `Float`
holds, is dropped and reported (`invalid-property-value`).

A division by zero is zero. Expressions live in one table shared by
every style, each kept once; it is never emptied, holds at most
`Adi.CSS_Calc.Max_Nodes` nodes, and, like the style value stores, is for
the task that loads styles. An expression of numbers alone goes where a
number does (`line-height: calc(1.75 / 1.25)`, `flex-grow`, `opacity`)
and, rounded to the nearest, where `order`'s integer does; below the
property's range it is the least the range holds. Not supported: `var()`
inside an expression, `e`, `pi` and `infinity`, and expressions in `fr`
sizes and grid line numbers. A transition into or out of an expression jumps at the
halfway point; a window extent cannot be one.

The root font size (for `rem`) is stored per-window as a `CSS_Styles.Length_Value` and re-evaluated every frame, so expressing it in `dip` units (e.g. `16dip`) keeps `rem`-based sizes correctly scaled across monitor changes. Use `Set_Root_Font_Size` to set it directly, or call `CSS_Source.Attach_Window` to have `:root { font-size }` in the stylesheet drive it automatically — including on hot-reload.

### Pixels and high-DPI displays

The Adi runtime exposes **physical pixels everywhere**: widget geometry, mouse coordinates, viewport size, the renderer's coordinate system. Windows are created with `SDL_WINDOW_HIGH_PIXEL_DENSITY` and the renderer runs with `SDL_LOGICAL_PRESENTATION_DISABLED`, so `1` render unit = `1` physical pixel — no logical-point↔pixel stretch step that would soften glyphs on Retina/HiDPI screens.

That makes the unit story simple:

- Use **`pix`** when you mean *exactly N renderer pixels* whatever else is configured: hairlines (`1pix` borders), pixel-snapped icon work. It is the only unit that survives `Set_Px_Maps_To_Dip`, so reach for it rather than `px` if the application enables that mapping — under it, `1px` is no longer one pixel.
- Use **`px`** for values that should follow whichever convention the application chose. With the mapping off it means device pixels; with it on it behaves as `dp`.
- Use **`dp` / `dip`** for everything that should look the same physical size on every display: padding, gaps, icon sizes, font sizes, control heights. On a 2× Retina display, `16dp` resolves to 32 pixels and looks the same physical size as `16dp` on a 1× display.
- Use **`rem`** to chain off a single density-aware root size. The standard pattern is:

  ```css
  :root {
    font-size: 18dp;
    --font-body: 1rem;
    --font-title: 1.33rem;
  }
  ```

  The root font size is `dp`, so it scales with display density, and every `rem`-based size inherits that scale automatically.

**Static styles.** Styles applied through a generated `*_Styles` package, with `Adi.CSS_Source` never attached to the window, leave the window's root font size alone. A program that relies on `rem` there calls `Adi.Window.Set_Root_Font_Size (W, <Pkg>.Root_Font_Size)` before the first frame; generated packages expose `Has_Root_Font_Size` / `Root_Font_Size` for it.

### Physical `px` against logical `px`

Browsers, Qt and GTK define `px` as a *logical* pixel the renderer scales by the display ratio. On an integer scale (Apple's 2× and 3×) a logical pixel lands on a device-pixel boundary; on a fractional one (Windows 125 % / 150 % / 175 %, mid-range Android densities) a `1px` border rounds to 1 or 2 device pixels, and pixel-snapped drawing (charts, grids, icon strokes) shifts off the device grid.

Adi's split states the contract per property: `border: 1pix;` is *one device pixel, snapped to the grid* on every display and under every scale setting; `padding: 16dp;` is *approximate physical size, OK with rounding*; `px` sits between them, following the application's `Set_Px_Maps_To_Dip` choice.

### Treating CSS `px` as logical pixels

The split above (physical `px` vs density-independent `dp`) is one valid design. The other is the web convention: `px` is a *logical* unit that the runtime scales by display density automatically, and the application never writes `dp` at all. Adi exposes that as a single per-app toggle in `Adi.Layout_Util`:

```ada
with Adi.Layout_Util;
...
begin
   App.Init;
   Adi.Layout_Util.Set_Px_Maps_To_Dip (True);   --  CSS px now behaves like dp
   ...
```

When the flag is on, `Length_To_Px` resolves every `px` value as `Amount * Active_DIP_Scale * Active_UI_Scale` — identical to how `dp` resolves. `1px` on a 2× Retina display becomes 2 device pixels; `1px` borders, paddings and font sizes all scale uniformly with the display.

The two designs are equally specific — pick one per app:

| Design | CSS spells it as | Mental model |
|---|---|---|
| Physical `px` + explicit `dp` | `border: 1px;` `padding: 16dp;` | Each property states the convention it wants; hairlines stay hairline on every display. `material_demo` and `font_example` use this style. |
| Logical `px` only (toggle on) | `border: 1px;` `padding: 16px;` | Browser/Qt-style; everything scales together. The other bundled examples use this style. |

The toggle is a process-global call — there is no per-widget or per-stylesheet switch — so the convention is chosen once at startup and applies to every `px` value the runtime resolves from then on. The visible consequence is that `1px` and `1dp` become equivalent: any CSS or Ada code that relies on the distinction (e.g. `font_example`'s side-by-side `Px(18)` "fixed pixels" vs `Dip(18)` "display-scale aware" samples) renders identically once the toggle is on, which is why `font_example` deliberately leaves it off.

`Adi.Layout_Util` also exposes `Pixels_As_Length (P : Pixel_Type) return Length_Value` for widgets that pre-resolve a length to its final pixel count and need to stash that value in a `Length_Value` field (e.g. an item's `Style_Override.Font_Size`) without it being scaled a second time when the rendering pipeline calls `Length_To_Px` again. The HTML view uses this for its measure→render handoff; new widgets following the same pattern should use it too.

### Colors

Both pipelines read the `<color>` grammar of CSS Color 4 and
`color-mix()` of CSS Color 5 through one definition,
`Adi.CSS_Color` and its mirror `tools/css_color.py`, and store the same
value. A colour is converted to sRGB as it is read, eight bits a
channel and an alpha. Both compute in doubles with the same constants;
the Ada unit calls libm's `pow`, `sin`, `cos`, `atan2` and `sqrt`, so
the generator agrees with it where Python's `math` answers as that libm
does to the last bit, as CPython built on it does.

| Format | Example |
|--------|---------|
| Named | the 148 CSS named colours, `rebeccapurple` among them; `transparent` |
| Hex | `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa` |
| `rgb()`, `rgba()` | `rgb(255, 128, 0)`, `rgba(255, 128, 0, .5)`, `rgb(100% 50% 0 / 50%)` |
| `hsl()`, `hsla()` | `hsl(210, 50%, 40%)`, `hsl(210deg 50% 40% / .5)` |
| `hwb()` | `hwb(194 0% 0%)` |
| `lab()`, `lch()` | `lab(54.29% 80.82 69.91)`, `lch(54% 107 41)` |
| `oklab()`, `oklch()` | `oklab(.628 .225 .126)`, `oklch(63.7% .237 25.3)` |
| `color-mix()` | `color-mix(in oklch, red 40%, blue)` |

- `rgb()` and `hsl()` take the legacy comma-separated form, every
  channel a number or every one a percentage (`hsl()`'s saturation and
  lightness percentages), with an optional fourth alpha; or the
  space-separated form with an optional `/ alpha`, numbers and
  percentages mixed. `rgba()` and `hsla()` are the same functions. The
  others are space-separated only. Commas and spaces mixed, a wrong
  count, a unit on a channel, or a space before `(` make the value
  invalid.
- A component is a number, a percentage, `none` (space-separated forms
  only), or a `calc()`, `min()`, `max()` or `clamp()` that reads as a
  number. A hue is a number of degrees or an angle in `deg`, `grad`,
  `rad` or `turn`. An alpha is a number or a percentage.
- Out of range, `rgb()` channels clamp to [0, 255], alphas to [0, 1],
  `lab()`/`lch()` lightness to [0, 100] and `oklab()`/`oklch()`
  lightness to [0, 1]; a negative chroma or `hsl()` saturation is 0
  (CSS Color 4 §5.1, §7, §9). Any component past
  `Adi.CSS_Color.Max_Component` in magnitude is clamped to it
  ([limits](limits.md)). A channel rounds to the nearest, halves up.
  A value longer than `Adi.CSS_Color.Max_Color_Length` characters, white
  space either side aside, is invalid.
- `none` is 0 in a colour on its own. In `color-mix()` it is a missing
  component, which takes the other colour's, carried to the analogous
  component of the mixing space (CSS Color 4 §13.4). So is a hue the
  conversion into the mixing space leaves powerless (§4.4.1); a
  powerless hue written in the mixing space itself acts as normal.
- A colour outside sRGB (from `lab()`, `lch()`, `oklab()`, `oklch()`,
  or a mix in those spaces) is brought in with the CSS gamut-mapping
  algorithm (CSS Color 4 §13.2): it keeps the colour's OKLCh lightness
  and hue and lowers its chroma until the clipped colour is within a
  just-noticeable difference. Clipping alone would shift the hue. The
  sRGB colours (`rgb()`, `hsl()`, `hwb()` and mixes in `srgb`,
  `srgb-linear`, `hsl` and `hwb`) are clipped.
- `color-mix(in <space> [<hue-method> hue]?, <color> <pct>?, <color>
  <pct>?)` mixes in `srgb`, `srgb-linear`, `hsl`, `hwb`, `lab`, `lch`,
  `oklab`, `oklch`, `xyz`, `xyz-d50` or `xyz-d65`, a polar space along
  the `shorter` (default), `longer`, `increasing` or `decreasing` hue.
  The percentages normalise as CSS Color 5 §2.1 says: both missing are
  50% each, one missing is the rest of 100%, a pair summing to other
  than 100% is scaled to it and a sum below 100% scales the alpha, a sum
  of 0 is invalid. Colours mix premultiplied by their alpha. Mixes nest
  to `Adi.CSS_Color.Max_Mix_Depth`.
- A colour written without an alpha is stored as `RGB`; with one, or a
  mix whose alpha is below 1, as `RGBA`. A named colour stays a
  `Named_Color`.
- A `Color_Value` built in Ada past a channel's 255 or outside an alpha
  of [0, 1] draws at the bound.
- Not read: relative colours (`rgb(from red r g b)`), `color()` and the
  spaces only it names (`display-p3`, `rec2020`, ...), the system
  colours (`Canvas`, `ButtonText`, ...), `light-dark()`, and
  `currentcolor` inside `color-mix()`. A `calc()` in a channel reads a
  number only, not a percentage or an angle.

Special keywords: `transparent`, `inherit` (the widget convention
above), `currentcolor`.

`currentcolor` is the value of the element's `color` (CSS Color 4
§6.4). `color: currentcolor` is `inherit`, and a `background-color`,
border colour, `outline-color`, `box-shadow` colour or gradient stop of
`currentcolor` draws in the element's own `color`. The initial
`border-color` and `outline-color` are `currentcolor`, so a border or
outline without a colour takes the `color`.

In a widget, the element is the part. A sub-part's `color: currentcolor`
takes the main part's colour; the main part's takes the initial colour,
as a widget inherits nothing from its parent. The initial colour is
black (CSS's `CanvasText`), so a part with no `color` draws
`currentcolor` black. The part's resolved style holds the colours
`currentcolor` gave, so a state rule that changes `color` changes them
with it. In a transition, a field taken from `currentcolor` at the
target follows `color`, whether or not `color` transitions: taken from it
at both ends, or not transitioning itself, it is the colour as it stands;
transitioning from a colour of its own, it moves toward that colour as
it stands each frame. A transition interrupted part way starts from the
colour the field had reached. Gradient stops take the target's colour at
once. `Adi.CSS_Styles.Use_Current_Color` is the step, and
`Current_Colored` in the resolved style names the fields it filled; code
that assigns one of them, or `color`, afterwards clears its entry.

An HTML view applies the same step to each element's own `color`
([HTML view](html_view_spec.md), CSS and Cascade), and a colour of
`currentcolor` inherits as the keyword. `fill` and `stroke` keep the
keyword for the svg renderer.

### Text

Four properties name text: the `url()` path of `background-image` and
`list-style-image`, the quoted marker of `list-style-type`, and the
whole `font-family` fallback list. A style holds each as an index into
a store the library interns them in, so equal text is one entry however
many rules spell it.

`font-family` carries a grammar beside that limit, and both pipelines
hold it: a comma-separated list whose names are quoted strings or runs
of CSS identifiers. An identifier opens with a letter, an underscore, or
a character past ASCII -- so a name in its own script stands -- or with
a hyphen that a second hyphen or one of those follows, which is what
`-apple-system` is. A word opening with a digit wants quoting, as in
`"Hawaii 5-0"`. A list outside that shape is dropped and
reported, the generator as `invalid-property-value` and the parser
through `Adi.Log`.

A value carries up to `Adi.CSS_Styles.Max_CSS_Text_Length` characters,
4096. The generator and the runtime parser hold the same figure and
drop a declaration naming more, reporting it — the generator as an
`invalid-property-value` diagnostic, the parser through `Adi.Log`. Ada
code calling `Background_Image_URL`, `List_Image`, `List_String` or
`Set_Font_Family` past the limit gets the absent value back, with the
same report.

The selector name a binding is held under goes through the same store, so
the same limit applies to it. `Bind`, `Bind_Class` and
`Bind_Selector_Set` refuse a name past it and report through `Adi.Log`:
the binding would read back as the empty selector on every replay, which
would style the widget once and unstyle it at the next reload. One name
over the limit refuses a whole `Bind_Selector_Set`, since the three names
are one styling decision. `Apply` and its variants take the name itself
and remember nothing, so they are unaffected by the limit.

---

## Media Queries

```css
.cases { flex-direction: row; }
@media (max-width: 480px) { .cases { flex-direction: column; } }
```

A widget stylesheet's `@media` is asked about the window its source is
attached to (`Attach_Window`; a generated XML UI does it), else the last
window to change size. Widgets are restyled when a resize or a new scale
changes an answer. Sizes are in `dp` whatever `px` means in a style, and
are written `px`, `em` or `rem`: a query with another unit does not hold.
Features: `width`, `height`, `aspect-ratio`, `orientation`, `resolution`
and the rest `Adi.CSS_Media` lists.

A sheet that asks about the size turns the window's
`Set_Enforce_Layout_Min_Size` off when it is attached: the minimum of the
wide layout would keep the window from reaching the narrow one. Content
that does not fit is then cut off; turn it back on after `Attach_Window`
to keep the minimum.

`css_to_ada.py` registers the rules of a block with their query
(`Class_Entry (.., Media => ..)`), in constants numbered per selector
(`Cases_Class_2_Part_Styles`). Code that takes a generated constant
directly gets the rules before any `@media` alone.

---

## Custom Properties

Custom properties are resolved at parse time, in both the Python generator and the Ada runtime parser, before any rule processing.

### `@property` — Defaults

Declare default values for custom properties:

```css
@property --primary { initial-value: #3b82f6; }
@property --radius  { initial-value: 8px; }
```

`@property` blocks are stripped from the CSS after collecting defaults. Only `initial-value` is recognized.

### `:root` — Overrides

Override defaults (or define new tokens) in a `:root` block:

```css
:root {
  --primary: #ef4444;
  --spacing: 16px;
  font-size: 18dp;
  color: #e5e7eb;
}
```

`:root` values override `@property` defaults. Normal (non-custom) properties inside `:root` are treated as **stylesheet root metadata**:

- they can be applied once to the app's root widget
- `font-size` also defines the `rem` base for the stylesheet

The `:root` block itself is still stripped and does not produce a normal selector in the tag/class/id rule tables.

### `var()` — Substitution

Reference tokens in any declaration value:

```css
.card {
  background-color: var(--primary);
  border-radius: var(--radius);
  padding: var(--spacing) var(--spacing);
}
```

Resolution rules:
- `var(--name)` — substitutes the value if defined; left as-is with an `unresolved-variable` diagnostic if undefined
- `var(--name, fallback)` — substitutes if defined; uses the fallback value otherwise
- Fallbacks may contain nested `var()` references: `var(--a, var(--b))`
- Recursive references are resolved iteratively (up to 10 passes)
- Cyclic references are bounded and left unresolved

### Scope Restrictions

Custom properties use a flat, root-scoped model (no per-selector inheritance):

- Custom property declarations (`--name: value`) are only meaningful inside `:root`
- Custom properties in non-`:root` selectors are stripped with a `non-root-custom-property-ignored` diagnostic
- `var()` resolves from the single root-scoped map only

These hold for widget stylesheets. In an HTML view's document, custom
properties follow the tree: see `docs/html_view_spec.md`.

### Ada Access

- Runtime (`Adi.CSS_Parser`, `Adi.CSS_Source`): custom properties are available by string name via `Has_Custom_Property` / `Get_Custom_Property`
- Generated CSS (`css_to_ada.py`): parseable root custom properties emit typed `Var_*` Ada accessors (for example lengths, colors, quoted strings as Ada `String`), and generated packages expose `Root_Metadata`

### Diagnostics

| Code | Meaning |
|------|---------|
| `unresolved-variable` | `var(--name)` with no fallback and no definition |
| `var-resolution-depth-exceeded` | `var()` still present after 10 resolution passes (cycle or deep nesting) |
| `non-root-custom-property-ignored` | `--name` declaration outside `:root` |

---

## Composing a Style in Ada

`Adi.Widget_Styles` composes a style one property at a time. This is what
`tools/css_to_ada.py` emits, and the `Style_Rules` aggregate stands beside
it as the form `Adi.CSS_Parser` fills.

```ada
Primary : constant Widget_Style :=
   Style_Of
      .Background (RGB (37, 99, 235))
      .Padding    (CSS_Box (Px (12.0), Px (24.0)))
      .Radius     (Radius (Px (6.0)))
   .On_Hover
      .Background (RGB (29, 78, 216))
   .Build;

Set_Part_Style (W, Main_Part, Primary);
```

Each setter takes its own property's value type, so `Background (Px (14.0))`
is a compile error where `Background (RGB (37, 99, 235))` is not — more
checking than an aggregate gives, since `others => <>` has nothing to say
here.

Setters are named for their properties, with three exceptions: `color` is
spelled `.Text_Color`, `cursor` is spelled `.Cursor_Style` and `position`
is spelled `.Position_Mode`. Each plain name is taken by a *type*
elsewhere — `Adi.Core.Color`, the `Cursor` every `Ada.Containers`
instantiation declares, and `Adi.Text_Buffer.Position` beside
`GNAT.Array_Split.Position` — and where a type and a subprogram of one
name are both use-visible, neither is, so the application's own use of
the name stops compiling. The chain itself is immune either way, since a
prefixed call resolves against the type's primitive operations rather
than through use-visibility; it is the surrounding code that pays.
`.Text_Color` also matches what the library calls the field internally
and sits beside `.Border_Color` and `.Outline_Color`.

`.Top`, `.Right`, `.Bottom`, `.Left`, `.Order` and `.Visibility` keep
their plain names: the homographs those have are enumeration literals and
record components, which overload rather than hide.

`Style_Of` opens a chain, `.On (Selector)` and the `.On_Hover`,
`.On_Press`, `.On_Focus`, `.On_Disabled`, `.On_Selected` and `.On_Normal`
shorthands move the active rule, `.On_Base` moves back to the base rule,
and `.Build` interns what the chain named and answers the same four-byte
`Widget_Style` the aggregate path answers.

The two paths agree exactly. Interning is canonical, so a style written
either way is one entry and one handle:

```ada
From ((Background_Color => Set_Bg (RGB (37, 99, 235)), others => <>)).Build
  =  Style_Of.Background (RGB (37, 99, 235)).Build
```

A selector the chain has already named is that rule again rather than a
second one, so `.On_Hover` twice fills one rule.

`gap` is the one property whose setter does not simply overwrite. One
field carries both axes, so `.Gap (Gap_Row (…))` overlays its own axis
and leaves the other as it was, while `.Gap (Gap (…))` names both and
replaces them — the same reading `Adi.CSS_Parser` gives `row-gap`,
`column-gap` and `gap`.

`overflow` owns no field of its own and is a setter all the same.
`.Overflow (Overflow_Hidden)` is one step naming `Prop_Overflow`, and
`Apply_Property` is what writes `overflow-x` and `overflow-y` from it:
into the record through `Set_Overflow_Shorthand`, into slots as the two
axis slots, which is also what `Adi.CSS_Parser` gives the declaration.
`.Clear (Prop_Overflow)` clears both. Composing does not
ask for a one-to-one field, only for a defined expansion.

CSS's two-value `overflow` is the two longhands, `.Overflow_X (A)
.Overflow_Y (B)`. Keeping it that way is deliberate: every composer
operation emits exactly one slot, so a step lost to a full buffer is
attributable to the call that named it and no operation can be left half
applied.

### One value of a property that cascades several

`padding`, `margin`, the three border groups and `border-radius` each
cascade one side or corner at a time, so each carries a second setter
naming one of them:

```ada
Style_Of
   .Padding      (Right, Px (14.0))
   .Margin       (Left,  Auto_Margin)
   .Border_Width (Top,   Px (2.0))
   .Border_Color (Top,   RGB (9, 9, 9))
   .Border_Style (Right, Dashed)
   .Radius       (Bottom_Left, Px (2.0))
.Build
```

A step naming an edge leaves the other three to the cascade, which is
what separates `padding-right: 14px` from `padding: 14px`; the
whole-value setters name all four. `margin` takes a `Margin_Value` per
side, so `Auto_Margin` composes where no `CSS_Box_Value` carries it.

`grid-template-columns` carries a count and a track list, and the list
has no `CSS_Property` literal of its own, so it is that property's second
value and a chain naming both takes two steps:

```ada
Style_Of
   .Grid_Columns (Grid_Columns_Value (2))
   .Grid_Columns (Track_List ([Length_Track (Px (120.0)), Fr_Track (1.0)]))
.Build
```

Setters that carry text take the text. `.Font_Family` has two argument
types, since the property's value is either a family the application has
loaded or a name resolved at `Resolve` time: `.Font_Family (H :
Font_Handle)` and `.Font_Family (Name : String)`. `.Background_Image`,
`.List_Style_Image` and `.List_Style_Type` each take a value the
constructors build — `Background_Image (Img)`, `Linear_Gradient`,
`List_String` — or the text directly.

### Text a style cannot carry

`Max_CSS_Text_Length` is 4,096 characters, and the four text-carrying
properties — `font-family`, `background-image`'s URL, `list-style-image`,
`list-style-type`'s custom string — all answer the same way past it:
**the property is left unset and the drop is reported**, so the cascade
shows through, which is what `Adi.CSS_Parser` does by dropping the
declaration. An empty `url()` is refused the same way, silently, as the
parser refuses it.

One set of helpers states that, and all three paths read them:

| Helper | Property |
|---|---|
| `Set_Font_Family (Name : String)` | `font-family` |
| `Set_Bg_Image (URI : String)` | `background-image` |
| `Set_List_Image (URI : String)` | `list-style-image` |
| `Set_List_Type (Marker : String)` | `list-style-type` |

The composer's text setters call these and name no slot when the helper
answers unset, so a chain, an aggregate and a parsed sheet carry the same
thing for the same text.

`Background_Image_URL`, `List_Image` and `List_String` still answer a
bare value, which cannot express "unset" — they are what the helpers
above are built from, and a style is written with the helpers.

### Clearing, and deriving

A setter says "set" by existing, so clearing has a spelling of its own:

```ada
Style_Of (Primary) .Clear (Prop_Background_Color) .Build
```

`Clear` is the CSS cascade's "named, and holding no value", which stops a
rule earlier in the cascade showing through; it is not the same as never
naming the property. It is what `initial` comes to, and what
`tools/css_to_ada.py` emits for it.

A property whose values cascade separately clears one of them at a time
too, which is what separates `padding-top: initial` from
`padding: initial`:

```ada
Style_Of (Primary)
   .Clear (Prop_Padding, Top)
   .Clear (Prop_Border_Radius, Top_Left)
   .Clear (Prop_Gap, Gap_Row_Part)
.Build
```

Gap is the exception: a cleared axis is named as holding zero, the
axis's initial value, rather than as holding none. A rule set carries
named-or-not for the gap pair rather than per axis, so only the first of
those is a rule set it can hold, and for this property the two are the
same value. That holds of `.Clear (Prop_Gap)` too, so clearing the
property and clearing its two axes come to one interned style, as they
do for every other group.

`Style_Of (Existing)` opens a chain on a style already interned, which is
the composer's answer to `Base with delta Background_Color => …`:

```ada
Danger : constant Widget_Style :=
   Style_Of (Primary) .Background (RGB (200, 30, 30)) .Build;
```

The base's other properties stand, the state rules come through, and
`.On_Hover` on a derived chain reaches the rule the base already carries
rather than adding one beside it.

### What a chain costs

A chain step is a slot of eight bytes — the rule it names, the
`CSS_Property` that says how the value reads, and a four-byte value
reference — where the aggregate for the same rule materialises a whole
`Style_Rules`, 1,176 bytes on x86-64. A rule naming three properties, the
mean across the stylesheets in this repository, spends 24 bytes against
1,176.

The slots live in a fixed pool of `Max_Open_Chains` (8) buffers of
`Max_Chain_Slots` (64) slots each, so the composer itself is 24 bytes and
a chain step copies that rather than the slots. Ada evaluates an argument
before the call it belongs to, which is what the eight buffers are for: a
chain nested inside another holds a buffer beside it.

`.Build` interns, and what the store holds is a slot list of its own —
the properties the rule set names, eight bytes each. So the eight bytes a
chain spends per property are what the rule set costs stored, not just
what it costs to author. `docs/style_storage_optimization.md` holds the
stored form.

A chain is linear. Every value in it names one buffer, so branching off
an earlier step appends to the same chain rather than starting a second.

### When a chain does not finish

A chain ends in `.Build` or in `.Discard`, either of which returns its
buffer. One that ends in neither leaves its buffer held — and that needs
no mistake to happen, because Ada evaluates a setter's argument after
`Style_Of` has taken the buffer:

```ada
Style_Of.Background (RGB (R, G, B)).Build   --  R negative raises here
```

`Constraint_Error` from `RGB` arrives before any setter runs, and the
buffer is gone.

So a chain opening on a full pool **takes back the buffer held longest**
rather than doing without. A chain lives for one expression, so the
oldest is overwhelmingly one that was abandoned. `Acquire` raises that
buffer's serial, so the chain it was taken from reads as holding no
buffer rather than as sharing this one: its steps become no-ops, and its
`.Build` answers the style it opened on — the overrides it named did not
apply. A `Style_Of` chain answers `Empty_Widget_Style` that way, and a
`Style_Of (Primary)` chain answers `Primary`.

The answer is plausible rather than wrong, which is the awkward part: no
exception is raised and the style is a real one. Two things make it
visible. `Is_Live (C)` asks directly — false once `.Build` or `.Discard`
has returned the buffer, and false for a chain whose buffer was taken
back. And the reclaim is reported twice: once at the chain that did the
evicting, and once at the evicted chain's own `.Build`, which is the call
site that received the substituted answer.

Past `Max_Chain_Slots`, a step is dropped and the chain builds what fits.

All of it is reported through `Adi.Log`, which is a no-op outside a
development build, so the counters are the diagnosis that survives into a
shipped binary: `Open_Chains`, `Reclaimed_Chains` and
`Dropped_Chain_Slots`, carried in `perf_stats` under `style_chains`
alongside the pool's two capacities. Either counter above zero says a
chain somewhere is not finishing, or is naming more properties than a
buffer holds.

### What the chain spends

The slot write carries GNAT's `Local_Restrictions => (No_Secondary_Stack,
No_Heap_Allocations)`, as do the buffer mechanics — taking a buffer,
returning one, reclaiming the oldest. The compiler holds that rather than
a comment asserting it. Two things sit outside: reporting a dropped step
or a reclaimed buffer builds a message, which is what spends the
secondary stack, and interning a value the stores have not seen appends
to a vector. A chain whose values are already interned, and which drops
nothing, allocates nothing.

GNAT charges a call to its caller unless the callee declares the same
restriction, which is why the reporting is a subprogram of its own rather
than an `if` inside the slot write.

### Value references

A setter interns its argument into the store for that value's own type
and keeps a four-byte `Adi.CSS_Styles.Value_Ref`. `Intern` is overloaded
per value type, so the argument picks the store.

A value narrow enough sits in the reference itself and reaches no store:
an enumeration, a named colour, an `rgb()` triple in eight bits a
channel, a length or a flex factor whose magnitude is a whole number
below 65,536, a grid count or line, an `order` at or above zero.
Everything else — an alpha, a fraction, a negative, a `CSS_Box_Value`, a
`Border_Color_Value`, a `Box_Shadow_Value` — is an index into a per-type
store, where equal values share one entry, so `RGBA (0, 0, 0, 0.25)`
named in six rules is one. `Is_Stored` says which a reference is, and
`Interned_Values` and `Interned_Value_Bytes` report what the stores hold.

The four values that carry a `CSS_Text_Id` — `font-family`'s name arm,
`list-style-type`'s custom string, `list-style-image` and
`background-image`'s URL — reach a store, and the id rides in the stored
value rather than in the reference. A kind tag beside a `Natural`-ranged
id is wider than the 31 bits a reference spends on a value, so no exact
immediate encoding exists for them. Equal ids are equal texts within one
store; a document's ids and the application's are compared by value
(`Text_Of`), as every value reference and handle of the two is. `background-image`'s gradient arm
reaches the same store as the `Gradient_Id` it holds: `Linear_Gradient`
hands out one handle per distinct gradient, so equal gradients are one
entry here as they are one value everywhere else.

### Which properties compose

`Adi.CSS_Styles.Composable_Properties` is every `CSS_Property` literal but
`Prop_Transform`, which only a document's slots hold; each of the others
has a setter. Composing asks for a defined expansion rather than a field
of one's own, which is what lets `Prop_Overflow` in.

That the default is `True` is safe because the two `case` statements it
serves — `Apply_Property` and `Clear_Property` on the record, and
`Put_Whole` behind `Apply_Property` on slots — have no `when others`, so
a new literal is a compile error until they are decided, and because
`tests/src/style_composer_test.adb` drives every property through both and
asserts the rule set actually moves. Membership without behaviour fails
there.

`Grid_Column_Tracks` holds no `CSS_Property` literal of its own. It
travels with `grid-template-columns` as that property's second part, and
`Grid_Columns` carries an overload for each: one taking the track count,
one taking the list. `Grid_Row_Tracks` travels with `grid-template-rows`
the same way. The four placement
lines are the parts of `Prop_Grid_Area`, set by `.Grid_Line`.

The generator emits chains, so a generated sheet names `Style_Rules`
nowhere.

---

## Compile-Time Generation

### Invocation

```bash
python3 tools/css_to_ada.py input.css output.ads --package-name=My_Styles
python3 tools/css_to_ada.py input.css output.ads --package-name=My_Styles --strict
```

Incremental generation for all examples via `tools/generate_example_styles.sh`.

### Validation Modes

- **Default mode** (no `--strict`): unsupported properties, unsupported `::part` names, malformed selectors, and invalid values produce warnings on `stderr`; generation continues.
- **Strict mode** (`--strict`): any warning-level diagnostic fails generation (exit code `1`) and no output file is written.

### Generated Code Structure

For each CSS selector, the generator produces two layers of constants:

**1. Widget_Style** — one composer chain per selector-and-part, naming
each property once:

```ada
Button_Class_Widget : constant Widget_Style :=
  Style_Of
     .Display (Inline_Flex)
     .Background (RGB (59, 130, 246))
     .Radius (Radius (Px (6.0)))
     .Padding (CSS_Box (Px (12.0), Px (24.0)))
     .Cursor_Style (Pointer)
  --  widget State_Hovered
  .On (When_State (State_Hovered))
     .Background (RGB (37, 99, 235))
  --  widget State_Pressed
  .On (When_State (State_Pressed))
     .Background (RGB (29, 78, 216))
  .Build;
```

A chain step is eight bytes, where the `Style_Rules` aggregate the same
rule was written as materialises 1,176. A side longhand takes a step per
side it names, so `padding-right: 14px` emits `.Padding (Right, Px
(14.0))` and leaves the other three edges to the cascade.

A chain holds one buffer while it runs and the pool lends
`Adi.Widget_Styles.Max_Open_Chains` (8) of them; each generated constant
opens one chain and closes it at `.Build`, so a sheet of any size holds
one at a time. `Max_Chain_Slots` (64) is the properties one chain names
over all its rules, and the generator refuses a longer one, naming the
CSS selector.

A `Widget_Style` is a four-byte handle into a store the library keeps.
`.Build` interns what the chain named and answers the handle; interning
is canonical, so equal chains share one entry and comparing two handles
compares two styles. `Adi.Widget_Styles.Definition` reads the stored form
back as a `Style_Definition`, which is the record `.On` fills in: a base
rule set and up to `Adi.Widget_Styles.Max_Style_Rules` (16) state rules,
each naming its rule set by handle too.

Past the cap every path names the state selector that did not fit, and
what it then does follows from what it has to report to. A whole sheet is
refused: `tools/css_to_ada.py` declines to generate one, naming the CSS
selector as well, and the runtime parser declines to load one, keeping
the sheet already in force. A style being authored raises: `Add_Rule`,
and the `Style_Builder` `.On` behind it, raise `Too_Many_Style_Rules`. A
style being folded or chained drops the rule, logs it and counts it,
having nowhere to raise to: a merge of two styles, and a composer chain's
`.On`. Setters after a chain's dropped `.On` name no rule at all, until
the chain names one it holds or returns to the base with `.On_Base`.

**2. Part_Style_Array** — Bundle of all parts for a selector:

```ada
Button_Class_Part_Styles : constant Part_Style_Array := [
   Main_Part => (Style => Button_Class_Widget, Enabled => True),
   Label_Part => (Style => Button_Class_Label_Widget, Enabled => True),
   Icon_Part => (Style => Button_Class_Icon_Widget, Enabled => True),
   others => <>
];
```

### Naming Conventions

Generated constant names follow the pattern:

- `{Selector}_Class_{Part}_Widget` — Widget_Style
- `{Selector}_Class_Part_Styles` — Part_Style_Array
- `Root_Style` and `Root_Part_Styles` — what `:root` declares

For ID selectors, `_Class_` becomes `_Id_`; for tag selectors, `_Tag_`.

Repeated blocks for the same selector/state are merged with CSS ordering semantics (later declarations override earlier ones).

---

## Runtime CSS

### `Adi.CSS_Source` — High-Level API

`Adi.CSS_Source` unifies compile-time and runtime styling behind a single `Style_Source` object.

#### Modes

```ada
type Source_Mode is (Dynamic_Mode, Static_Mode);
```

- **Dynamic_Mode** — Load from files or strings, parse at runtime, optional live reload
- **Static_Mode** — Use precompiled `Part_Style_Array` constants from `css_to_ada.py`

#### Static Setup

```ada
Adi.CSS_Source.Set_Static_Entries (Source, [
   Adi.CSS_Source.Class_Entry ("button", Button_Class_Part_Styles),
   Adi.CSS_Source.Id_Entry ("root", Root_Id_Part_Styles),
   Adi.CSS_Source.Tag_Entry ("label", Label_Tag_Part_Styles)]);
```

Repeated entries for the same selector are merged in insertion order (later entries win).

Each package `css_to_ada.py` generates exposes a `Register_Selectors` procedure that installs everything its stylesheet defines, so a whole sheet goes in at once — and several sheets in the order they should cascade:

```ada
Adi.CSS_Source.Clear_Static_Entries (Source);
Base_Styles.Register_Selectors (Source);
Theme_Styles.Register_Selectors (Source);
```

Each selector is registered by its own helper procedure, so a sheet goes in in source order with one entry under construction at a time. `Add_Static_Entry` remains for registering one selector by hand.

If your stylesheet uses `:root` metadata, install it separately:

```ada
Adi.CSS_Source.Set_Static_Metadata (Source, My_Styles.Root_Metadata);
Adi.CSS_Source.Bind_Root_Metadata (Source, Root_Widget);
```

#### Dynamic Loading

A source carries an ordered set of sheets — files, watched by `Tick`, and
CSS text it holds. Later sheets cascade over earlier ones.

```ada
Adi.CSS_Source.Set_Dynamic_Sources
  (Source,
   [Adi.CSS_Source.CSS_File ("path/to/style.css"),
    Adi.CSS_Source.CSS_Text (Theme_Overrides)],
   Success);
```

Install or nothing: a file that is missing or unreadable — a directory, or
one this process may not open — or CSS that does not parse leaves the
sheets, mode and styling that were in force alone, with `Success` False
and `Get_Last_Error` saying why. `Empty_Dynamic_Sources` clears, and
unlike `Clear_Dynamic_Entries` it restyles the bound widgets at once.

```ada
Adi.CSS_Source.Add_Dynamic_File (Source, "path/to/style.css", Success);
Adi.CSS_Source.Add_Dynamic_String (Source, CSS_String, Success);
Adi.CSS_Source.Reload_Dynamic (Source, Success);
Adi.CSS_Source.Clear_Dynamic_Entries (Source);
```

`Add_Dynamic_*` append one sheet and reload the rest, so `Success` is the
whole set's verdict rather than that one sheet's, and building a set of N
this way costs N parses and N(N+1)/2 file reads against one parse and N
reads for `Set_Dynamic_Sources`. Reach for them only when adding to a set
you did not assemble.

Text sheets cannot go missing, which is why the XML generator compiles a
`<style>` block in as `CSS_Text` rather than writing a companion file
next to the generated Ada.

#### Mode Selection

```ada
Adi.CSS_Source.Set_Mode (Source, Dynamic_Mode, Success);
--  Falls back: if not Success, use Static_Mode
```

#### Binding Widgets

Binding attaches a widget to a selector. Styles are applied immediately and reapplied on reload.

```ada
--  Single class
Adi.CSS_Source.Bind_Class (Source, "button", Widget);

--  Multiple classes (space-separated, merged in order)
Adi.CSS_Source.Bind_Class (Source, "btn btn-primary", Widget);

--  Other selector kinds
Adi.CSS_Source.Bind_Id (Source, "root", Widget);
Adi.CSS_Source.Bind_Tag (Source, "label", Widget);

--  Composite selector (CSS specificity: tag < class < id)
Adi.CSS_Source.Bind_Selector_Set (Source, Widget,
   Tag_Name   => "button",
   Class_Name => "primary",
   Id_Name    => "submit");
```

When multiple class names are passed to `Bind_Class`, styles are looked up for each class individually and merged left-to-right (later classes override earlier ones for shared properties). This mirrors HTML's `class="base accent"` behavior. `Bind_Selector_Set` accepts the same space-separated class list in `Class_Name`, so callers can pass a widget's class attribute without splitting it.

A widget carries one binding: binding it again replaces what it was bound
under, which is what a generated `Build` re-run over the same tree does.
Binding a fresh tree costs the same however many widgets are bound
already.
Destroying a widget takes its binding with it, and so does destroying a
widget above it — the source hears about every widget in a destroyed
subtree, not only the one `Destroy` was called on.

A reload restyles every widget still bound, each from its own binding,
in no particular order.

#### Releasing a Source

A `Style_Source` holds its parsed sheet and around a quarter of a
megabyte of metadata, on the heap, for as long as the process runs.
`Destroy` gives that back and stops the source being reached when a
widget is destroyed:

```ada
Adi.CSS_Source.Destroy (Source);   --  Adi.CSS_Parser.Destroy for a Stylesheet
```

A `Style_Source` and a `Stylesheet` are handles: copying one copies the
handle, not what it holds. `Adi.CSS_Source.Is_Valid` and
`Adi.CSS_Parser.Is_Valid` answer False for every copy once any of them is
destroyed, reads through a copy answer as they do for a source that holds
nothing, and destroying a copy as well does nothing. Using one again
builds a fresh one. A source that lives as long as the application need
not be destroyed at all.

#### Merging Part Styles

`Merge_Part_Styles` is available as a public function for combining style arrays outside the binding system:

```ada
Merged := Adi.CSS_Source.Merge_Part_Styles (Base_Styles, Override_Styles);
```

#### One-Off Application

```ada
Adi.CSS_Source.Apply_Class (Source, "button", Widget);
Adi.CSS_Source.Apply_Selector_Set (Source, Widget,
   Class_Name => "primary");
```

#### Live Reload

```ada
Adi.CSS_Source.Set_Auto_Reload (Source, True);

--  Call in your frame loop:
Adi.CSS_Source.Tick (Source, Reloaded, Success);
--  Reloaded = True if stylesheet changed and was reapplied
```

`Tick` checks file modification times and reloads + reapplies to all bound widgets when files change.

A sheet that fails to parse leaves the bound widgets styled from the last good one and reports through `Success`. `Tick` keeps watching the file, so saving a correction reloads and restyles from it.

#### Installing a Configuration As One Step

`Update_Scope` holds the bound widgets still while a configuration is assembled and publishes it once, when the scope ends:

```ada
declare
   Update : Adi.CSS_Source.Update_Scope (Source'Access);
begin
   Adi.CSS_Source.Clear_Static_Entries (Source);
   My_Styles.Register_Selectors (Source);
   Adi.CSS_Source.Set_Dynamic_Sources
     (Source, [Adi.CSS_Source.CSS_File ("app.css")], Loaded);
   Adi.CSS_Source.Set_Mode (Source, Adi.CSS_Source.Dynamic_Mode, Mode_OK);
end;
```

Without it, each step publishes its own configuration and every bound widget is restyled for each. `Begin_Update`/`End_Update` are the same thing written by hand; prefer the scope, which publishes on every exit path including an exception. Generated `Build` procedures use the scope.

`Set_Dynamic_Sources` already installs its sheets as one step, so the scope earns its keep here by covering the static entries and the mode change in the same batch.

#### Error Handling

```ada
Error_Msg : constant String := Adi.CSS_Source.Get_Last_Error (Source);
```

Returns an empty string if no error.

### `Adi.CSS_Parser` — Low-Level API

Direct stylesheet loading and querying without the `Source` abstraction:

```ada
Sheet : Adi.CSS_Parser.Stylesheet;
Adi.CSS_Parser.Load_File (Sheet, "style.css", Success);
Adi.CSS_Parser.Load_String (Sheet, CSS_Content, Success);

if Adi.CSS_Parser.Has_Class (Sheet, "button") then
   Styles := Adi.CSS_Parser.Styles_For_Class (Sheet, "button");
end if;

Adi.CSS_Parser.Apply_Class (Sheet, "button", Widget);
Adi.CSS_Parser.Bind_Class (Sheet, "button", Widget);
Adi.CSS_Parser.Reload_If_Changed (Sheet, Reloaded, Success);
```

---

## Practical Guidance

### Flex Shrink for Structural Labels

Structural labels (titles, hints, panel headers) should set `flex-shrink: 0` to prevent text compression in constrained containers:

```css
.title { flex-shrink: 0; }
.hint { flex-shrink: 0; }
```

Interactive input rows should also use `flex-shrink: 0` when they need stable control height.

### Box Shadow Syntax

```css
box-shadow: 2px 4px 10px rgba(0, 0, 0, 0.25);           /* offset blur color */
box-shadow: 0 8px 16px 0 rgba(0, 0, 0, 0.15);           /* with spread */
box-shadow: none;                                          /* disable */
```

### Transition Syntax

When multiple transitions are comma-separated, the generator uses the first transition's duration and easing as the overall `Transition_Spec`, with the union of all listed properties:

```css
/* All three properties animate with 180ms ease-out */
transition: border-color 180ms ease-out,
            box-shadow 180ms ease-out,
            background-color 180ms ease-out;
```

### Interactive Part Styling Pattern

For widgets with interactive sub-parts (scrollbars, dropdown indicators), use part-scoped pseudos:

```css
.dropdown::scroll { background-color: rgba(148, 163, 184, 0.22); }
.dropdown::scroll:hover { background-color: rgba(148, 163, 184, 0.42); }
.dropdown::scroll:pressed { background-color: rgba(148, 163, 184, 0.58); }
.dropdown::knob { background-color: rgba(71, 85, 105, 0.85); }
.dropdown::knob:hover { background-color: rgba(51, 65, 85, 0.95); }
.dropdown::knob:pressed { background-color: rgba(30, 41, 59, 1.0); }
```

### Font Registration

Fonts must be registered before they can be referenced by CSS `font-family`. Use `Adi.Font` to load font files — TTF metadata (family name, weight, style) is auto-detected.

#### API Reference

| Function | Description |
|----------|-------------|
| `Load (Path)` | Load a font file. Auto-detects family name, weight, and style from TTF metadata. Multiple files from the same family auto-merge into one `Font_Handle` with variants. |
| `Load (Path, Name)` | Same as `Load`, but uses the provided name for registry lookup/insertion instead of the auto-detected family name. |
| `Load_Asset (Asset_Path)` | Resolve via `Adi.Assets` search path, then `Load`. |
| `Load_Asset (Asset_Path, Name)` | Resolve via `Adi.Assets`, then `Load` with explicit name. |
| `Register_Name (Name, Handle)` | Create a case-insensitive alias for an existing handle. |
| `Lookup (Name)` | Return the handle for a registered name, or `Null_Font`. Only checks the in-memory registry. |
| `Find (Name)` | Like `Lookup`, but on a miss also searches the system font directories, through an index of them made on the first search. Loads all matching variants. Caches misses so repeated lookups for unknown names are cheap. |
| `Rescan_System_Fonts` | Drop the index of the system font directories and the cached misses: the next search walks the directories again. |
| `Enable_System_Font_Search` | Switch the CSS `font-family` resolver to use `Find` instead of `Lookup`, so unregistered names trigger a system font search on first use. |

#### Loading Fonts

```ada
with Adi.Font;

--  Load from file path — auto-detects family, weight, style:
H : Font_Handle := Adi.Font.Load ("fonts/OpenSans-Regular.ttf");
H : Font_Handle := Adi.Font.Load ("fonts/OpenSans-Bold.ttf");      --  same handle, bold variant
H : Font_Handle := Adi.Font.Load ("fonts/OpenSans-Italic.ttf");    --  same handle, italic variant

--  Load with an explicit name (overrides auto-detected family name):
H : Font_Handle := Adi.Font.Load ("fonts/custom.ttf", Name => "My Font");

--  Load via the asset search path:
H : Font_Handle := Adi.Font.Load_Asset ("fonts/OpenSans-Regular.ttf");
H : Font_Handle := Adi.Font.Load_Asset ("fonts/custom.ttf", Name => "My Font");
```

> `Load` returns the existing handle when the font file's family name matches a loaded font, merging the file in as a weight/style variant of that family. The `Name` parameter forces a distinct registry entry.

#### Face Matching

A request takes the family's face of its weight and style. A weight of 600 or more without its face takes the family's nearest bold face, heavier ones first; the regular one is emboldened only where there is none. Italic and oblique stand for each other. Bold italic without a bold-italic face takes the italic face, emboldened. A family with no slanted face that a generic family lists (`sans-serif`, `serif`, `monospace`, ...) takes the slanted face of the next family in that list that has one. SDL_ttf slants a regular face only when nothing has one. Its renderer text engine draws that slant squeezed in SDL_ttf 3.2.2.

#### Glyph Fallback

A character the face has no glyph for is drawn from the platform's coverage faces (Linux: Noto Sans CJK, Source Han Sans, WenQuanYi, Droid Sans Fallback, Noto Sans Symbols, DejaVu Sans; Windows: Microsoft YaHei, Yu Gothic, Malgun Gothic, SimSun, Nirmala UI, Segoe UI; macOS: PingFang, Hiragino Sans GB, Apple SD Gothic Neo, Arial Unicode). The present ones are attached to a face, at its size and style, the first time it measures or draws such a character, through `Adi.Font.Cover`; ASCII text never attaches them. Code calling SDL_ttf on a face directly calls `Cover` first.

#### System Font Search

`Find` searches system font directories for a font by its TTF family name. It scans recursively:

- **Linux:** `/usr/share/fonts`, `/usr/local/share/fonts`, `/usr/share/fonts/truetype`; Android's `/system/fonts`
- **Windows:** `C:\Windows\Fonts`, `C:\WINNT\Fonts`

```ada
--  Search system fonts by family name:
H : Font_Handle := Adi.Font.Find ("Noto Sans");
H : Font_Handle := Adi.Font.Find ("DejaVu Sans");

--  Register a manual alias, then look up:
Adi.Font.Register_Name ("body-font", H);
H : Font_Handle := Adi.Font.Lookup ("body-font");
```

The first search walks those directories once into an index of their font files' names, in the order walked; a search then looks its file-name stem up in the index and opens only the files whose names start with it, each file once for the run, to read its family (one that does not open is tried again by later searches, `Max_Font_Open_Tries` times in all). A font installed or removed while the program runs is seen after `Rescan_System_Fonts`, which drops the index and the cached misses and moves `Environment_Generation`.

`Find` checks the name registry first, so already-loaded fonts are returned immediately. Names that were searched and not found are cached, up to `Max_Missed_Families`; past it a miss is looked up in the index again each time. A name longer than `Max_Family_Name_Length` is not searched for, and the index holds at most `Max_System_Font_Files` files ([limits](limits.md)).

#### CSS Usage

```css
.body-text { font-family: "Open Sans"; }
.heading   { font-family: "My Font", "Open Sans", sans-serif; }
```

By default, CSS `font-family` only resolves names that have been explicitly registered via `Load`, `Find`, or `Register_Name`. To allow CSS to also search system fonts for unregistered names, call `Enable_System_Font_Search` at startup:

```ada
Adi.Font.Enable_System_Font_Search;
--  Now font-family: "Noto Sans" in CSS will find and load the system font
--  on first use, without requiring an explicit Adi.Font.Find call.
```

Names are matched case-insensitively. Comma-separated lists are tried left-to-right; the first name that matches wins. If no name matches, the default font is used. In registry-only mode an unregistered name is skipped without a scan; after `Enable_System_Font_Search` it is searched for once, and the miss is cached so later lookups of the same name are cheap.

The generic families resolve in either mode, since they are names CSS
defines rather than names of installed families. All thirteen of CSS
Fonts 4 §2.1.1 are read:

| Generic | Resolves to |
|---------|-------------|
| `serif`, `sans-serif`, `monospace` | the platform's text faces — on Linux, DejaVu, Noto and Liberation |
| `system-ui`, `ui-sans-serif` | the desktop UI face: Adwaita Sans or Cantarell on Linux, Segoe UI on Windows, Helvetica Neue on macOS |
| `ui-serif` | New York on macOS, the serif list elsewhere |
| `ui-monospace` | the monospace list, whose head is already the UI face each platform uses |
| `ui-rounded` | SF Rounded on macOS, the UI sans list elsewhere |
| `cursive`, `fantasy` | the platform's script and display faces: Z003 and Impact on Linux, Apple Chancery and Papyrus on macOS, Comic Sans MS and Impact on Windows |
| `math`, `emoji`, `fangsong` | a face of that kind where one is installed |

Each is tried against its per-platform candidate list and answered by the
first one present. Registering a face under the generic's own name
overrides that. Resolution happens on first use and is then kept, so a
generic the program never asks for is never scanned for.

`math`, `emoji` and `fangsong` name faces an installation frequently
omits, and a generic whose candidates are all absent resolves to nothing
and stops there — the default face answers, and the name itself stays out
of the ordinary family search. That holds for all thirteen: writing
`font-family: ui-monospace` reaches a monospace face, where treating the
name as an ordinary family would walk every font directory for a family
that lives only in the stylesheet.

Two platform faces sit beyond reach of the scan, which opens a font
collection at its first face: Windows keeps Cambria Math inside
`cambria.ttc` behind Cambria, and macOS keeps STFangsong inside a
collection behind another family. So `math` on a stock Windows install
answers with the default face unless the machine's owner has installed
STIX Two Math or Latin Modern Math, and `fangsong` on macOS answers with
the default face.

---

## Widgets and the HTML View

Both read CSS through `Adi.CSS_Parser`, so every property in this document
means the same in either. What they select with and how they cascade
differ:

| | Widget stylesheets | HTML view documents |
|---|---|---|
| Selectors | one compound: tag, `.class`, `#id`, `::part`, pseudo-classes, `[property]` | `Adi.HTML_Selectors`: combinators, `[attr]` operators, `:is()`, `:where()`, `:not()`, `:has()`, escapes |
| `!important` | value applied, importance reported and ignored | wins over the cascade and the `style` attribute |
| `@media` | resolved against the window | resolved against the view |
| Other at-rules | reported and dropped, a block with what it nests | `@layer` and `@supports` applied; the rest dropped |
| What is dropped | reported (runtime warning, `css_to_ada.py` diagnostic) | dropped quietly: the CSS is written for browsers |
| `inherit` | into parts only | from the parent element |
| `display: table`, `inline-table`, `table-caption`, `contents` | refused (runtime report, `html-view-only` diagnostic) | sized to content; `contents` makes no box |
| `float`, `clear` | refused, any value (runtime report, `html-view-only` diagnostic) | laid out |
| `content` | refused, any value (runtime report, `html-view-only` diagnostic) | strings, for `::before` and `::after` |
| `mask-image`, `mask-size`, `mask-position` | refused, any value (runtime report, `html-view-only` diagnostic) | the background painted through the image's alpha |
| `background-position`, `background-size`, `background-repeat` | refused, any value (runtime report, `html-view-only` diagnostic) | laid out |
| `background` past a color; several images | invalid | laid out |
| `border-collapse`, `border-spacing`, `caption-side` | refused, any value (runtime report, `html-view-only` diagnostic) | a table's cell borders merged, its cells spaced, its caption above or below |
| `overflow-wrap`, `word-wrap`, `word-break` | refused, any value (runtime report, `html-view-only` diagnostic) | a run too wide for its line cut between letters; of `word-break`, `break-word` alone |
| `z-index` | refused, any value (runtime report, `html-view-only` diagnostic) | stack level and stacking contexts |
| `text-decoration-color`, `-style`, `-thickness`, and `text-decoration` naming one | refused (runtime report, `html-view-only` diagnostic) | painted |
| `text-decoration` | inherits into parts, drawn in the text's color | not inherited: drawn through the box's in-flow text |
| `transform`, `translate` | refused, any value (runtime report, `html-view-only` diagnostic) | the box moved, the flow left as it was |
| `box-sizing` | `border-box` taken without a report, `!important` and all, setting nothing: sizes are the border box. `content-box`, `initial`, `unset` and `inherit` refused (runtime report, `html-view-only` diagnostic, both saying so); another value invalid | the content box, initially, or the border box |

A selector outside the widget grammar is reported and its rule dropped,
so a feature the HTML view has and widgets do not never passes silently.

## Limitations

- **Selectors are one compound** — a widget's tag, classes, id, `[property]` conditions and pseudo-classes. Descendant and child combinators (`.parent .child`, `.parent > .child`) are outside the grammar
- **`@media`** holds rules alone: a `:root` or an at-rule in it, and an `@media` inside a rule, are reported and dropped. `prefers-color-scheme` is always `light`
- **One `box-shadow` per rule** — of a comma-separated list, the first shadow is drawn
- **16 tracks** — a template past `Max_Grid_Tracks` keeps its count and drops its sizes
- **Line names are bounded** — `Adi.Grid_Lines`' limits (`docs/limits.md`): a track list past them is invalid and dropped, and so is an area name or a placement name longer than `Max_Name_Length`. Lines naming a name share a store (`Max_Grid_Line_Values`), as do items' sets of four (`Max_Grid_Line_Sets`): past them a new placement is dropped, or an item's lines read as unnamed
- **First transition wins** — Comma-separated transitions use the first entry's timing for all properties
- **`!important`** is read and its importance ignored in widget sheets, `:root` included, and reported: a runtime warning, and an `important-ignored` diagnostic from `css_to_ada.py`; specificity follows tag < class < id. The HTML view honours it (`docs/html_view_spec.md`)
- **Multi-class conflict resolution parts from CSS** — When a widget has multiple classes (`class="foo bar"`), conflicts between rules of equal specificity are resolved by **class-attribute order** (last class wins), where CSS resolves them by stylesheet order. This holds in both dynamic mode (`Multi_Class_Styles` in `src/adi-css_source.adb`) and static mode (`xml_to_ada.py` nests `Merge_Part_Styles` calls left to right). `Set_Part_Styles` replaces rather than merges, so it is unaffected. Put the shared class first and the overriding class last in the `class` attribute.

- **Fonts are keyed by their layout state** — `Sized_Font_Key` covers family, size, weight, style and decoration, plus the resolved line skip and wrap alignment. Both of the latter are font-level state in SDL, applying to every `TTF_Text` built from the font, so each combination is a separate instance with them set once at open and never mutated. Two widgets sharing a family and size at different `line-height` values get different instances rather than fighting over one. The cost is cardinality: alignment × distinct line skips, which is why the skip is stored as the exact integer SDL receives rather than a finer-grained pixel value.

- **Widgets install no styles** — a widget is created with an empty `Part_Style_Array`; appearance and layout behaviour come from CSS. `Html_View` scrolls only when the stylesheet says `overflow-y: auto`, and sizes to its document under `overflow-y: visible`. Technical invariants are code, not styles: the `Scrollable_X` / `Scrollable_Y` / `Focusable` flags, the shared scrollbar's geometry fallbacks, and the HTML tag structure defaults.
