# Adding a New CSS Property

This guide walks through every file that needs to change when adding a new CSS property to Adi. The `outline` property (added as a group of four longhands plus one shorthand) is used as the running example throughout.

---

## Overview

A CSS property flows through the system in six layers:

```
CSS text
  --> Runtime parser   (adi-css_parser.adb)          -- parses at runtime
  --> Build-time gen   (tools/css_to_ada.py)          -- compiles to Ada constants
  --> Style types      (adi-css_styles.ads/adb)       -- stored in Style_Rules / Resolved_Style
  --> Rendering        (adi-widget.adb)               -- drawn on screen
  --> Tests            (tests/src/css_parser_test.adb, tools/test_css_to_ada.py)
  --> Documentation    (docs/css_styling.md)
```

Each layer has a specific role. Skip rendering if the property only affects layout (which is handled separately), or skip layout if the property is purely visual like `outline`.

---

## Step 1 — Style Types (`src/adi-css_styles.ads`)

This file defines the Ada types that hold CSS values. Four things need adding:

### 1a. Value type (if new)

If the property uses an enumeration or compound type that does not already exist, define it near the related types. Outline declares its own enum after the border types:

```ada
type Outline_Style_Kind is (Outline_None, Outline_Solid, Outline_Dashed, Outline_Dotted);
```

If the property reuses an existing type (e.g. `Length_Value`, `Color_Value`), skip this.

### 1b. Default constant

Every property needs a default that matches the CSS initial value:

```ada
Default_Outline_Width  : constant Length_Value := Zero_Length;
Default_Outline_Color  : constant Color_Value := C (Current_Color);
Default_Outline_Style  : constant Outline_Style_Kind := Outline_None;
Default_Outline_Offset : constant Length_Value := Zero_Length;
```

### 1c. Optional wrapper package

`Style_Rules` fields are optional (unset / cleared / set) so the cascade can distinguish "not specified" from "explicitly set to the default". Instantiate `Optional_Values` for each field:

```ada
package Opt_Outline_Width  is new Optional_Values (Length_Value, Default_Outline_Width);
package Opt_Outline_Color  is new Optional_Values (Color_Value, Default_Outline_Color);
package Opt_Outline_Style  is new Optional_Values (Outline_Style_Kind, Default_Outline_Style);
package Opt_Outline_Offset is new Optional_Values (Length_Value, Default_Outline_Offset);
```

Add these beside the existing `Opt_*` packages.

### 1d. Fields in `Style_Rules` and `Resolved_Style`

Add the optional fields to `Style_Rules`:

```ada
Outline_Width  : Opt_Outline_Width.Optional  := Opt_Outline_Width.Unset;
Outline_Color  : Opt_Outline_Color.Optional  := Opt_Outline_Color.Unset;
Outline_Style  : Opt_Outline_Style.Optional  := Opt_Outline_Style.Unset;
Outline_Offset : Opt_Outline_Offset.Optional := Opt_Outline_Offset.Unset;
```

Add the concrete fields to `Resolved_Style`:

```ada
Outline_Width  : Length_Value := Default_Outline_Width;
Outline_Color  : Color_Value := Default_Outline_Color;
Outline_Style  : Outline_Style_Kind := Default_Outline_Style;
Outline_Offset : Length_Value := Default_Outline_Offset;
```

### 1e. Setter functions

Add convenience setter functions (used by the parser and code generator). If the type is unique enough for overload resolution, use `Set`; otherwise use a prefixed name:

```ada
function Set_Outline_Width (V : Length_Value) return Opt_Outline_Width.Optional
   renames Opt_Outline_Width.Val;
function Set_Outline_Color (V : Color_Value) return Opt_Outline_Color.Optional
   renames Opt_Outline_Color.Val;
function Set (V : Outline_Style_Kind) return Opt_Outline_Style.Optional
   renames Opt_Outline_Style.Val;
function Set_Outline_Offset (V : Length_Value) return Opt_Outline_Offset.Optional
   renames Opt_Outline_Offset.Val;
```

Note: `Set` works for `Outline_Style_Kind` because the type is unique. `Length_Value` and `Color_Value` are shared by many properties, so they need prefixed names (`Set_Outline_Width`, `Set_Outline_Color`) to avoid ambiguity. Plain `Set (Length_Value)` is already taken by the per-side element form below.

### 1f. Box-valued properties with side longhands

`outline` is one value, so one optional holds it. A property with
`-top` / `-right` / `-bottom` / `-left` longhands is four properties in
CSS, and each has to cascade on its own: a rule naming one side must
leave the other three to earlier rules. Store those as an array of
optionals rather than one optional over a four-sided value:

```ada
type Opt_Edge_Lengths is array (Edge) of Opt_Length.Optional;

Padding : Opt_Edge_Lengths := Unset_Edge_Lengths;
```

Each side then becomes a slot of its own, so the cascade runs per side
without naming the property, and `Resolve` folds the four back into the
concrete group value `Resolved_Style` carries — narrowest shape first, so
two rule sets that say the same thing compare equal in the style caches:

```ada
Padding => To_Box (S.Padding),                       --  2b
```

`Opt_Edge_Lengths`, `Opt_Edge_Colors`, `Opt_Edge_Styles` and
`Opt_Corner_Lengths` already exist, with `Merge`, `To_Box`,
`To_Border_Width`, `To_Border_Color`, `To_Border_Style` and
`To_Border_Radius` beside them; a new box-valued property should reuse
them rather than add a fifth shape.

---

## Step 2 — Merge & Resolve (`src/adi-css_styles.adb`)

### 2a. Slots_Of and Rules_Of

A rule set is stored as the slots it names, so `Merge`, `Set_Properties`
and `Inherit_From` reach a new property without a line each: they compare
keys. What names the property is the pair that converts. `Slots_Of` is a
`case` over `CSS_Property` with no `others`, so a new literal is a
compile error until it is written. `Rules_Of` has one, routing every
single-value property to `Apply_Property` and `Clear_Property`; those two
have no `others` of their own, so the completeness a new literal needs is
enforced there rather than here.

`Slots_Of` reads the field and names a slot:

```ada
when Prop_Outline_Width =>
   if Opt_Outline_Width.Is_Set (S.Outline_Width) then
      Emit (P, First_Part, Intern (S.Outline_Width.Value));
   elsif Opt_Outline_Width.Is_None (S.Outline_Width) then
      Wipe (P, First_Part);
   end if;
```

`Rules_Of` writes it back. A property carrying one value needs nothing
there: the `others` arm reaches `Apply_Property` and `Clear_Property`,
which 2e adds anyway. A property carrying a value per part — an edge, a
corner, a gap axis — needs an arm of its own in both. `Max_Rule_Slots`
is the slots of all properties together: one more for a single-value
property, one per part for the others.
`tests/src/style_property_table_test.adb` measures that bound through
`Slots_Of` on a rule set naming every property, so a part added without
raising it fails there.

### 2b. Resolve

Two `Resolve` functions answer a `Resolved_Style`: one from the
`Style_Rules` record, which an author writes, and one from the slots,
which every runtime path reads. Each needs the property.

In `Resolve (Style_Rules)`, add one line per field:

```ada
Outline_Width  => Opt_Outline_Width.Resolve (S.Outline_Width),
Outline_Color  => Opt_Outline_Color.Resolve (S.Outline_Color),
Outline_Style  => Opt_Outline_Style.Resolve (S.Outline_Style),
Outline_Offset => Opt_Outline_Offset.Resolve (S.Outline_Offset),
```

For the slots, a property holding its whole value in one slot takes an
arm in `Resolve_Slot`, a `case` with no `others`:

```ada
when Prop_Outline_Color => R.Outline_Color := Color_Of (V);
```

A property whose field depends on another's, or that carries a value per
part, is gathered in `Resolve_Into` and settled after the walk, as
`outline-width` is under `outline-style`; its `Resolve_Slot` arm is
`null`. `tests/src/parser_slots_test.adb` holds the two `Resolve`s equal
on every list the parser builds. A new declaration needs a row in its
`Vocabulary`: the test fails for any property, or part of one, that no
row names.

### 2c. Set_Properties

`Set_Properties` reports which properties a rule set names, and it reads
the slots: a property named by a slot is reported, and adding the field
to `Style_Rules` without adding a literal to `CSS_Property` leaves the
property unnamed there. Nothing to add.

### 2d. The per-property tables

Four more places name every `CSS_Property` literal with no `others`, so a
new literal is a compile error until each is decided:

| Where | The decision |
|---|---|
| `Copy_Property` (`src/adi-css_styles.adb`) | which `Resolved_Style` fields the property owns |
| `Property_Differs` (same) | how two resolved styles are compared for it |
| `Layout_Affecting_Properties` (`src/adi-css_styles.ads`) | whether a change to it demands a new layout pass, or only a repaint |
| `Snaps_At_Midpoint` (`src/adi-animation.adb`) | whether a transition holds the start value to T = 0.5, or takes the target from T = 0 |

Whether it inherits is `Inheritable_Properties` (`src/adi-css_styles.ads`),
which `Inherit_From` reads and which is the whole statement of the policy:
flipping a line there is the whole change. Whether a document's element
inherits it from its parent is `Document_Inherited_Properties` beside it,
which `Adi.Widget.Html_View`'s `Resolve_Element_Style` reads the same
way; the two differ where a document departs from a widget's parts.
A property whose initial value in a document is not a widget's keeps the
widget's as its `Default_`; `Inherit_Document` in
`Adi.Widget.Html_View.Cascade` gives the document's where an element's
rules give it no value, as it does `box-sizing`'s `Document_Box_Sizing`.

A property that is interpolated rather than snapped also needs a branch
in `Interpolate` and an `Animatable_Property` literal.

`Hash` in `src/adi-resolved_styles.adb` reads a subset of the record, so
a new property is optional there. Adding it separates two styles that
differ in it alone into different buckets; leaving it out costs a probe
that equality settles, never a wrong answer.

A `CSS_Property_Set` aggregate that stops one literal short is still
legal Ada, so `Adi.CSS_Styles` pins `CSS_Property'Last`: a literal
appended past `Prop_Transition` is a compile error naming the tables.
`tests/src/style_property_table_test.adb` walks all 99 properties against
the field lists these tables replaced.

### 2e. The composer

Three more places carry the property, so a chain can name it:

| Where | What to add |
|---|---|
| `Intern` / `<Type>_Of` (`src/adi-css_styles`) | a `Value_Ref` encoding for the value type, if it is new |
| `Apply_Property` and `Clear_Property` (`src/adi-css_styles.adb`) | the branch that writes the field, and the one that clears it |
| `Put_Whole` (same) | the slots a whole value comes to, which `Apply_Property` on slots puts: one for a single-slot property, read and interned again; `Clear_Property` on slots wipes `First_Part` unless the property has parts |
| a setter on `Composer` (`src/adi-widget_styles`) | `function <Property> (C : Composer; V : <Type>) return Composer` |

A property whose values cascade one at a time -- a side, a corner, an
axis -- also carries a four-argument `Apply_Property` branch and a setter
taking the `Edge` or `Corner`, so a longhand composes as a sheet writes
it and leaves the rest to the cascade.

`Composable_Properties` is `[Prop_Transform | Prop_Overflow_Wrap => False,
others => True]` (only a document's slots hold those two), so a new literal is
composable by declaration; the two `case` statements have no `others`,
which is what makes the branches compulsory. A property owning no field
of its own is still composable if its expansion is defined —
`Prop_Overflow` writes both overflow axes through
`Set_Overflow_Shorthand`, the one definition `Adi.CSS_Parser` also reads.

A property carrying text answers the parser: past
`Max_CSS_Text_Length` the property is left **unset** and the drop
reported, never set to an empty or degenerate value. State that once, in
an `Optional`-returning helper beside `Set_Font_Family`, `Set_Bg_Image`,
`Set_List_Image` and `Set_List_Type`, and have the composer's text setter
call it and name no slot when it answers unset.

A value type narrow enough to fit a reference exactly — an enumeration, a
`Natural` — sits in the reference; anything else gets a `Value_Store`
instantiation and `Intern` answers an index. `Value_Hash.Add` already
carries a digest for every value type `Style_Rules` holds.

The setter takes the property's own value type, and its name is the CSS
property's unless a *type* of that name can be use-visible beside it, in
which case it is suffixed — `Text_Color`, `Cursor_Style`,
`Position_Mode`. Enumeration literals and record components overload
rather than hide, so they are no reason to rename.

Add three entries to `tests/src/style_composer_test.adb`, all of which a
label swap between neighbouring branches would otherwise survive — every
`Opt_*` is a distinct instantiation, so a wrong *type* fails to compile
but a wrong *field of the same type* does not:

| Test | What to add |
|---|---|
| `Test_Every_Setter` | the chain naming the property alone against the aggregate naming that field |
| `Test_Every_Clear` | `.Clear (Prop_X)` against the aggregate naming that field `Cleared` |
| `Sample_Ref` | a value of the property's own type, which `Test_Residue` drives through both procedures |

`Sample_Ref` is a `case` with no `others`, so a new literal stops the test
compiling until it is sampled.

---

## Step 3 — Runtime CSS Parser (`src/adi-css_parser.adb`)

A declaration name is a `Decl_Name` literal, looked up in `Decl_Table`
by binary search, so a new property adds a literal and a row:

```ada
D_Outline_Width,                                   --  in Decl_Name
("outline-width             ", D_Outline_Width),   --  in Decl_Table, in name order
```

`Apply_Declaration` then dispatches on the key. A branch parses the
value and hands the property a `Value_Ref` through `Take`, or calls
`Bad_Value`, which drops the declaration and reports it:

### Longhands

```ada
elsif Key = D_Outline_Width then
   if Parse_Length (V, LVal) then
      Take (Prop_Outline_Width, Intern (To_Length (LVal)));
   else
      Bad_Value;
   end if;
elsif Key = D_Outline_Style then
   if LV = "none" then Take (Prop_Outline_Style, Intern (Outline_None));
   elsif LV = "solid" then Take (Prop_Outline_Style, Intern (Outline_Solid));
   elsif LV = "dashed" then Take (Prop_Outline_Style, Intern (Outline_Dashed));
   elsif LV = "dotted" then Take (Prop_Outline_Style, Intern (Outline_Dotted));
   else
      Bad_Value;
   end if;
```

A side longhand of a box-valued property names the part it fills:

```ada
elsif Key = D_Padding_Top then
   if Parse_Length (V, LVal) then
      Take (Prop_Padding, Edge_Part (Top), Intern (To_Length (LVal)));
   else
      Bad_Value;
   end if;
```

### The CSS-wide keywords

`Wide_Target_Of` says which properties, and which of their parts, a
declaration name reaches, so that `initial` and `unset` clear exactly
what the name covers. It is a case over `Decl_Name` with no `others`, so
a new name fails to compile until it has an arm:

```ada
when D_Outline_Width => Whole_Of (Prop_Outline_Width),
when D_Padding_Top   => Part_Of (Prop_Padding, Edge_Part (Top)),
```

`parser_slots_test` holds every arm against the keys it reads off the
CSS vocabulary, so a name landing on the wrong property or the wrong
edge fails there.

### Shorthand

A shorthand splits the value with `Split_Whitespace_Tokens`, which keeps
`rgb(...)` whole, reads each token by type, and takes the properties
only once every token has been read — one token the grammar cannot read
costs the whole declaration, as it does in `tools/css_to_ada.py`:

```ada
elsif Key = D_Outline then
   declare
      Tokens    : Token_Vectors.Vector;
      Style_Val : Outline_Style_Kind := Outline_None;
      Width_Val : Parsed_Length;
      Color_Val : Color_Value;
      Has_Style, Has_Width, Has_Color : Boolean := False;
      Read_All  : Boolean := True;
   begin
      Split_Whitespace_Tokens (V, Tokens);
      for T of Tokens loop
         declare
            Tok_Low : constant String := Lower (To_String (T));
         begin
            if Tok_Low = "solid" then
               Style_Val := Outline_Solid; Has_Style := True;
            elsif ... --  the other keywords
            elsif Parse_Color (Tok, Color_Val) then
               Has_Color := True;
            elsif Parse_Length (Tok, Width_Val) then
               Has_Width := True;
            else
               Read_All := False;
            end if;
         end;
      end loop;

      if Read_All and then (Has_Style or else Has_Width or else Has_Color) then
         if Has_Style then Take (Prop_Outline_Style, Intern (Style_Val)); end if;
         if Has_Width then Take (Prop_Outline_Width, Intern (To_Length (Width_Val))); end if;
         if Has_Color then Take (Prop_Outline_Color, Intern (Color_Val)); end if;
      else
         Bad_Value;
      end if;
   end;
```

### Available parser helpers

The parser provides these helpers for value parsing:

| Helper | Returns | Parses |
|--------|---------|--------|
| `Parse_Length (V, LVal)` | `Boolean` | Any CSS length (`10px`, `1.5em`, `50%`) |
| `Parse_Color (V, CVal)` | `Boolean` | Named, hex, `rgb()`, `rgba()` |
| `Parse_Number (V, F)` | `Boolean` | Bare float |
| `Parse_Integer (V, I)` | `Boolean` | Bare integer |
| `Parse_Natural (V, N)` | `Boolean` | Non-negative integer |
| `Parse_Length_List (V, Ls)` | `Boolean` | 1-4 whitespace-separated lengths |
| `Split_Whitespace_Tokens (V, Toks)` | (proc) | Splits respecting parens/quotes |

The declaration key is in `Key`, the value string in `V`, and `LV` is the lowercased value.

---

## Step 4 — Build-Time Code Generator (`tools/css_to_ada.py`)

The Python script `css_to_ada.py` compiles CSS to Ada constants at build time. It needs parallel changes to the runtime parser.

### 4a. Update compile-time CSS spec (`tools/css_spec.py`)

Add the property to `SUPPORTED_PROPERTIES` in `tools/css_spec.py`:

- Choose a canonical property name (`canonical_name`)
- Add aliases when needed (canonicalize only true aliases; keep distinct longhands like `overflow-x` / `overflow-y` as separate canonical properties)
- Set the value validator key (`validator`)

If this step is skipped, `css_to_ada.py` will treat the property as out-of-spec and emit warnings (or fail in `--strict` mode).

### 4b. Enum map (if applicable)

Add a mapping dict for enumeration values:

```python
OUTLINE_STYLE_MAP = {
    "none": "Outline_None",
    "solid": "Outline_Solid",
    "dashed": "Outline_Dashed",
    "dotted": "Outline_Dotted",
}
```

### 4c. Property generation in `generate_style_chain_ada()`

Add `elif` branches in the property loop. The function builds composer
steps: one setter call per property named, without its leading dot.

The property also wants an entry saying what `initial` on it clears:
`INITIAL_CLEARS` for one that carries its whole value, `INITIAL_GROUPS`
for one whose values cascade separately, where the clear goes through
the same accumulator a value fills. `test_initial_reaches_every_property`
drives every supported name through both, so a property missing from
them fails there.

```python
# Longhands
elif prop == "outline-width":
    length = parse_length(value)
    if length:
        ada_field = f"Outline_Width ({generate_length_ada(length)})"

elif prop == "outline-color":
    color = parse_color(value)
    if color:
        ada_field = f"Outline_Color ({generate_color_ada(color)})"

elif prop == "outline-style":
    if value.lower() in OUTLINE_STYLE_MAP:
        ada_field = f"Outline_Style ({OUTLINE_STYLE_MAP[value.lower()]})"

elif prop == "outline-offset":
    length = parse_length(value)
    if length:
        ada_field = f"Outline_Offset ({generate_length_ada(length)})"

# Shorthand
elif prop == "outline":
    parts = split_css_whitespace_tokens(value)
    for part in parts:
        if part.lower() in OUTLINE_STYLE_MAP:
            fields.append(f"Outline_Style ({OUTLINE_STYLE_MAP[part.lower()]})")
            continue
        color = parse_color(part)
        if color:
            fields.append(f"Outline_Color ({generate_color_ada(color)})")
            continue
        length = parse_length(part)
        if length:
            fields.append(f"Outline_Width ({generate_length_ada(length)})")
    continue  # Skip ada_field since we appended directly
```

Key points:
- For longhands, set `ada_field` and let the loop append it.
- For shorthands that expand to multiple fields, append to `fields` directly and use `continue` to skip the single-field append.
- Use `split_css_whitespace_tokens()` (not `.split()`) for shorthands that may contain `rgb(...)` values.
- If a shorthand expands to longhands (like `overflow`), keep storage in the longhand fields only (`Overflow_X`/`Overflow_Y`) rather than adding a redundant shorthand field.
- A box-valued property accumulates into a four-entry list where an
  undeclared side stays `None`, and `emit_group` emits the whole-group
  form only when the rule named every side; otherwise it emits an
  aggregate over the sides it did name. The runtime parser must reach the
  same result for the same CSS, or a stylesheet lays out differently
  depending on which pipeline loaded it — `tests/src/side_longhand_test.adb`
  drives both from `tests/css/side_cascade.css` and compares them.

---

## Step 5 — Rendering (`src/adi-widget.adb`)

If the property has a visual effect, add rendering code. For outline, this goes in `Render_Panel` after the border/background rendering.

The outline is drawn outside the border box, expanding outward by `offset + width`:

- Compute pixel values from the resolved style
- Check if outline should be drawn (`Outline_Style /= Outline_None` and width > 0)
- Build outer and inner rectangles by expanding the geometry rect outward
- For rounded widgets: use `Render_Rounded_Border_Ring` + `Render_AA_Fringe`
- For non-rounded widgets: draw 4 SDL rect fills (top/right/bottom/left edges)

If your property affects **layout** rather than rendering (e.g. a new sizing mode), modify the layout engine instead.

If your property is **style-only with no rendering** (e.g. `cursor`), you may only need to read it from `Resolved_Style` at the appropriate point.

---

## Step 6 — Tests

### 6a. Runtime parser test (`tests/src/css_parser_test.adb`)

Add CSS strings to the test input, resolve the styles, and assert the values:

```ada
--  In the CSS constant string:
".outline-long { outline-width: 3px; outline-style: solid; "
& "outline-color: rgb(100, 200, 50); outline-offset: 4px; }" & ASCII.LF &
".outline-short { outline: 2px solid rgb(208, 188, 255); }" & ASCII.LF &

--  Resolve:
Outline_Long_Styles : constant Part_Style_Array :=
   Adi.CSS_Parser.Styles_For_Class (Sheet, "outline-long");
Outline_Long_Main : constant Resolved_Style :=
   Compute_Resolved (Outline_Long_Styles (Main_Part).Style, No_States, No_States);

--  Assert:
Assert (Outline_Long_Main.Outline_Width.Amount = 3.0
        and then Outline_Long_Main.Outline_Width.Unit = Px,
        "outline-width longhand should parse");
Assert (Outline_Long_Main.Outline_Style = Outline_Solid,
        "outline-style longhand should parse");
```

Test all longhands, the shorthand, longhand-after-shorthand override, and the `none` keyword.

Build and run: `alr exec -- gprbuild -P tests/tests.gpr -XTEST_KIND=css_parser_test && ./tests/bin/css_parser_test`

### 6b. Code generator test (`tools/test_css_to_ada.py`)

Add Python unit tests that call `generate_style_chain_ada()` with the new properties and assert the output contains the expected Ada fragments:

```python
def test_outline_shorthand(self):
    ada = self._gen({"outline": "2px solid rgb(208, 188, 255)"})
    self.assertIn("Outline_Width (Px (2.0))", ada)
    self.assertIn("Outline_Style (Outline_Solid)", ada)
    self.assertIn("Outline_Color (RGB (208, 188, 255))", ada)
```

Run: `python3 tools/test_css_to_ada.py`

---

## Step 7 — Documentation

Update `docs/css_styling.md` to add the new property to the appropriate table in the "Supported Properties" section.

---

## Checklist

When adding a new CSS property, touch these files:

| # | File | What to add |
|---|------|-------------|
| 1 | `src/adi-css_styles.ads` | Value type, defaults, `Opt_*` package, `Style_Rules` field, `Resolved_Style` field, `Set` function; a line in `Inheritable_Properties` and `Document_Inherited_Properties` if it inherits |
| 2 | `src/adi-css_styles.adb` | `Slots_Of` arm, `Resolve` line and `Resolve_Slot` arm, `Copy_Property` and `Property_Differs` branches. `Merge`, `Set_Properties` and `Inherit_From` walk the slots and need nothing |
| 2a | `src/adi-css_styles` | `Max_Rule_Slots` raised by the slots the property adds (one, or one per part); a property carrying a value per part — an edge, a corner, an axis — also needs a `Rules_Of` arm |
| 2b | `src/adi-css_styles.ads` + `src/adi-animation.adb` | `Layout_Affecting_Properties` and `Snaps_At_Midpoint` entries |
| 2c | `src/adi-resolved_styles.adb` | `Hash` line, for the store to tell two styles apart on it |
| 2d | `src/adi-css_styles` + `src/adi-widget_styles` | `Intern`/`_Of` pair, `Apply_Property` and `Clear_Property` branches, `Put_Whole` arm, `Composer` setter |
| 3 | `src/adi-css_parser.adb` | `Decl_Name` literal, `Decl_Table` row, `elsif Key = D_...` branch in `Apply_Declaration`, and a `Wide_Target_Of` arm naming the keys the declaration reaches |
| 4 | `tools/css_spec.py` + `tools/css_to_ada.py` | Spec entry (`SUPPORTED_PROPERTIES`) + enum map/`elif prop == "..."` generation, and an `INITIAL_CLEARS` or `INITIAL_GROUPS` entry |
| 5 | `src/adi-widget.adb` | Rendering code (if visual), or layout code (if layout-affecting) |
| 6 | `tests/src/css_parser_test.adb` | CSS test input + assertions |
| 7 | `tools/test_css_to_ada.py` | Python unit tests for code generation |
| 7b | `tests/src/style_composer_test.adb` | `Test_Every_Setter` and `Test_Every_Clear` assertions, and a `Sample_Ref` value |
| 8 | `docs/css_styling.md` | Property table entry |

### Common pitfalls

- **Use `Split_Whitespace_Tokens` for shorthands**, not `.split()` / plain whitespace splitting. Values like `rgb(10, 20, 30)` contain spaces inside parentheses.
- **`Set` function name collisions**: If the value type is shared (like `Length_Value`), use a prefixed name (`Set_Outline_Width`) instead of overloading `Set`, which would be ambiguous.
- **Rebuild generated styles** after changing `css_to_ada.py`: run `tools/generate_example_styles.sh`.
- **Both parsers must agree**: The runtime parser and the Python generator must produce equivalent `Style_Rules` fields for the same CSS input. If one supports a property, the other must too.
