pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Directories;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with Ada.Strings.Unbounded;   use Ada.Strings.Unbounded;
with Adi.CSS_Parser;          use Adi.CSS_Parser;
with Adi.CSS_Parser.Testing;
with Adi.CSS_Styles;          use Adi.CSS_Styles;
with Adi.CSS_Styles.Rule_Pools;
with Adi.Widget;              use Adi.Widget;
with Adi.Widget_Styles;       use Adi.Widget_Styles;
with Test_Properties;
with Test_Support;            use Test_Support;

--  Withed for its elaboration: it declares the widget properties
--  tests/css/widget_property.css selects on, so that sheet parses here
--  as it does in the application that owns the vocabulary.
pragma Unreferenced (Test_Properties);

--  Adi.CSS_Parser builds a Rule_Slots as it reads a declaration, where
--  it once filled a Style_Rules field by field. What holds the two the
--  same answer is that a parsed list is a Slots_Of image: converting it
--  to the record and back answers the list it started from, entry for
--  entry and in order. That is checked here over every stylesheet in
--  the repository, and then over the shapes a corpus reaches rarely --
--  a property declared twice, a rule filling the slot list, and the
--  four properties whose slots are irregular.
--
--  A round trip is a self-consistency check, so it stands beside a
--  second one that is not: every declaration name the parser reads is
--  written out below with the keys it must name -- the property CSS
--  gives the name, at the part the name picks out. That table is read
--  off the CSS vocabulary rather than off the parser, so a declaration
--  landing on the wrong property, on the wrong edge, or over more of a
--  property than its name covers fails here whether or not it round
--  trips. css_parser_test holds the values; this holds the keys.

procedure Parser_Slots_Test is

   Corpus_Dirs : constant array (1 .. 2) of Unbounded_String :=
     [To_Unbounded_String ("examples/css"),
      To_Unbounded_String ("tests/css")];

   --  A gap axis, wherever Overlay left the value: a pair equal on
   --  both axes collapses to the uniform arm.
   function Row_Of (G : Gap_Value) return Float is
     (if G.Kind = Gap_Uniform then G.All_Gap.Amount else G.Row_Gap.Amount);
   function Col_Of (G : Gap_Value) return Float is
     (if G.Kind = Gap_Uniform then G.All_Gap.Amount else G.Column_Gap.Amount);

   Sheets_Read : Natural := 0;
   Lists_Read  : Natural := 0;

   --  A parsed list against the same list taken through the record.
   --  Rules_Of writes each slot into the field it names and Slots_Of
   --  reads the fields back in property order, so the two agree exactly
   --  where the parser wrote what Slots_Of would have written.
   --  Resolve reads the slots themselves; resolving the record they
   --  name is the reference it answers to.
   --  background-position, -size and -repeat, text-decoration-color,
   --  -style and -thickness, transform, translate and overflow-wrap are
   --  slots alone.
   procedure Check_Resolves (L : Rule_Slots; Where : String) is
      Got : constant Resolved_Style :=
        (Resolve (L) with delta Background_Geometry => No_Background_Geometry,
                                Translation         => No_Value_Ref,
                                Decorations         => No_Decorations,
                                Overflow_Wrap       => Default_Overflow_Wrap);
   begin
      Assert (Got = Resolve (Rules_Of (L)),
              Where & ": resolving the slots answers what resolving the"
              & " rule set they name answers");
   end Check_Resolves;

   function Slots_Alone (L : Rule_Slots) return Boolean is
     (for some I in 1 .. Slot_Count (L) =>
        Slot_Property (L, I) in Prop_Transform | Prop_Overflow_Wrap
        or else (Slot_Property (L, I) in Prop_Background_Image | Prop_Text_Decoration
                 and then Slot_Part_Of (L, I) /= First_Part));

   procedure Check_Canonical (L : Rule_Slots; Where : String) is
   begin
      Lists_Read := Lists_Read + 1;
      Check_Resolves (L, Where);
      Assert (Slots_Alone (L) or else Slots_Of (Rules_Of (L)) = L,
              Where & ": the slots the parser built are the slots"
              & " Slots_Of builds from the rule set they name");
      Assert (Slot_Count (L) <= Max_Rule_Slots,
              Where & ": the list stays inside Max_Rule_Slots, at"
              & Natural'Image (Slot_Count (L)));
   end Check_Canonical;

   --  A sheet selecting on a property declared with Dynamic_Lookup
   --  => False: no name of it reaches the registry, so a sheet read at
   --  run time is refused for naming it and the generated form is what
   --  carries it. widget_property_test holds that refusal.
   Withheld : constant String := "widget_property_static.css";

   procedure Check_Sheet (Path : String) is
      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean := False;
   begin
      Adi.CSS_Parser.Load_File (Sheet, Path, OK);
      Assert (OK, Path & " parses");
      if not OK then
         return;
      end if;

      Sheets_Read := Sheets_Read + 1;

      for I in 1 .. Adi.CSS_Parser.Testing.Selector_Count (Sheet) loop
         declare
            Kind : constant Selector_Kind :=
              Adi.CSS_Parser.Testing.Selector_Kind_At (Sheet, I);
            Name : constant String :=
              Adi.CSS_Parser.Testing.Selector_Name_At (Sheet, I);
            PS   : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For (Sheet, Kind, Name);
         begin
            for Part in Part_Kind loop
               declare
                  D : constant Style_Definition := Definition (PS (Part).Style);
                  Where : constant String :=
                    Path & " " & Name & " " & Part'Image;
               begin
                  Check_Canonical (Slots_Of (D.Base), Where & " base");
                  for R in 1 .. D.Rule_Count loop
                     Check_Canonical (Slots_Of (D.Rules (R).Style),
                                      Where & " rule" & R'Image);
                  end loop;
               end;
            end loop;
         end;
      end loop;

      Adi.CSS_Parser.Destroy (Sheet);
   end Check_Sheet;

   procedure Test_The_Corpus is
      use Ada.Directories;
      Search : Search_Type;
      Item   : Directory_Entry_Type;
   begin
      Section ("every stylesheet in the repository");

      for D of Corpus_Dirs loop
         Assert (Exists (To_String (D)),
                 To_String (D) & " is where the test is run from");
         Start_Search (Search, To_String (D), "*.css",
                       [Ordinary_File => True, others => False]);
         while More_Entries (Search) loop
            Get_Next_Entry (Search, Item);
            if Simple_Name (Item) /= Withheld then
               Check_Sheet (Full_Name (Item));
            end if;
         end loop;
         End_Search (Search);
      end loop;

      Ada.Text_IO.Put_Line
        ("  sheets read:" & Natural'Image (Sheets_Read)
         & ", rule sets checked:" & Natural'Image (Lists_Read));

      Assert (Sheets_Read >= 30,
              "the corpus is the sheets the repository carries, not"
              & Natural'Image (Sheets_Read));
      Assert (Lists_Read >= 1_000,
              "and every rule set in them is read, not"
              & Natural'Image (Lists_Read));
   end Test_The_Corpus;

   ---------------------------------------------------------------------

   --  A sheet loaded from text, so a case the corpus reaches rarely can
   --  be written out in CSS.
   function Slots_For (CSS : String; Class : String) return Rule_Slots is
      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean := False;
   begin
      Adi.CSS_Parser.Load_String (Sheet, CSS, OK);
      Assert (OK, "the sheet under test parses");
      declare
         PS : constant Part_Style_Array :=
           Adi.CSS_Parser.Styles_For_Class (Sheet, Class);
         L  : constant Rule_Slots :=
           Slots_Of (Definition (PS (Main_Part).Style).Base);
      begin
         Adi.CSS_Parser.Destroy (Sheet);
         return L;
      end;
   end Slots_For;

   --  The same from a document's sheet, the only kind to carry the
   --  properties the HTML view alone lays out.
   function Document_Slots_For (CSS : String; Class : String) return Rule_Slots is
      Sheet : Adi.CSS_Parser.Rule_Sheet;
      OK    : Boolean := False;
   begin
      Adi.CSS_Parser.Load_Rules (Sheet, CSS, OK);
      Assert (OK, "the document sheet under test parses");
      Assert (Adi.CSS_Parser.Written_Count (Sheet) = 1
                and then Adi.CSS_Parser.Written_Selector (Sheet, 1) = "." & Class,
              "it is one rule");
      return Adi.CSS_Parser.Written_Slots (Sheet, 1);
   end Document_Slots_For;

   function Rules_For (CSS : String; Class : String) return Style_Rules is
     (Rules_Of (Slots_For (CSS, Class)));

   procedure Test_A_Property_Declared_Twice is
      L : constant Rule_Slots :=
        Slots_For (".dup { color: red; color: blue; padding: 1px;"
                   & " color: green; }", "dup");
      R : constant Style_Rules := Rules_Of (L);
   begin
      Section ("a property declared twice keeps one slot");

      Assert (Slot_Count (L) = 5,
              "colour once and padding's four edges, not"
              & Natural'Image (Slot_Count (L)));
      Assert (Opt_Text_Color.Is_Set (R.Color)
                and then R.Color.Value.Kind = Named
                and then R.Color.Value.Name = Green,
              "and the last declaration is the one that stands");
      Check_Canonical (L, "a property declared twice");
   end Test_A_Property_Declared_Twice;

   --  Every key a rule set can carry, written twice over, so the list
   --  fills exactly and the repeats replace rather than append. A
   --  parser appending per declaration overflows Slot_Array here.
   In_A_Rule_Set : constant String :=
     ".every {"
     & " color: #010203; background-color: #040506;"
     & " background-image: url(bg.png);"
     & " border-top-left-radius: 1px; border-top-right-radius: 2px;"
     & " border-bottom-right-radius: 3px; border-bottom-left-radius: 4px;"
     & " border-top-width: 1px; border-right-width: 2px;"
     & " border-bottom-width: 3px; border-left-width: 4px;"
     & " border-top-color: red; border-right-color: green;"
     & " border-bottom-color: blue; border-left-color: black;"
     & " border-top-style: solid; border-right-style: dashed;"
     & " border-bottom-style: dotted; border-left-style: solid;"
     & " outline-width: 1px; outline-color: red; outline-style: solid;"
     & " outline-offset: 2px;"
     & " padding-top: 1px; padding-right: 2px;"
     & " padding-bottom: 3px; padding-left: 4px;"
     & " margin-top: 1px; margin-right: auto;"
     & " margin-bottom: 3px; margin-left: 4px;"
     & " width: 10px; height: 11px;"
     & " min-width: 1px; max-width: 100px;"
     & " min-height: 2px; max-height: 200px;"
     & " font-family: sans-serif; font-size: 12px; font-weight: bold;"
     & " font-style: italic; text-align: center; vertical-align: middle;"
     & " text-decoration: red wavy underline 2px; list-style-type: disc;"
     & " list-style-image: url(m.png); list-style-position: inside;"
     & " white-space: pre; text-overflow: ellipsis;"
     & " direction: rtl; unicode-bidi: isolate;"
     & " text-wrap-mode: nowrap; line-height: 1.5;"
     & " display: flex; position: absolute;"
     & " overflow-x: auto; overflow-y: scroll; visibility: hidden;"
     & " float: left; clear: both; content: ""x""; border-collapse: collapse; z-index: 2;"
     & " border-spacing: 1px 2px; caption-side: bottom; overflow-wrap: anywhere;"
     & " box-sizing: border-box;"
     & " mask-image: url(m.svg); mask-size: cover; mask-position: right bottom;"
     & " top: 1px; right: 2px; bottom: 3px; left: 4px;"
     & " opacity: 0.5; cursor: pointer;"
     & " box-shadow: 1px 2px 3px 4px red;"
     & " object-fit: cover; object-position: left top;"
     & " flex-direction: column; flex-wrap: wrap;"
     & " justify-content: center; align-items: center;"
     & " align-content: center; justify-items: center; justify-self: end;"
     & " row-gap: 1px; column-gap: 2px;"
     & " grid-template-columns: 1fr 2fr; grid-template-rows: 3;"
     & " grid-template-areas: 'a b';"
     & " grid-auto-columns: 1px; grid-auto-rows: 1px 2px; grid-auto-flow: dense;"
     & " align-self: center; flex-grow: 1; flex-shrink: 2;"
     & " flex-basis: 10px; order: 3; grid-area: a;"
     & " grid-column: 2 / span 2; grid-row: 3 / span 3;"
     & " fill: red; stroke: url(#g) blue; stroke-width: 2;"
     & " fill-opacity: 0.5; stroke-opacity: 50%; fill-rule: evenodd;"
     & " stroke-linecap: round; stroke-linejoin: bevel;"
     & " stroke-dasharray: 4 2; stroke-dashoffset: 1; stroke-miterlimit: 8;"
     & " transition: 0.2s;";
   Whole_Vocabulary : constant String :=
     In_A_Rule_Set
     & " background-position: right; background-size: 1px; background-repeat: no-repeat;"
     & " transform: translateX(1px); translate: 2px 3px;";

   procedure Test_A_Rule_Filling_The_List is
      Once  : constant Rule_Slots := Document_Slots_For (Whole_Vocabulary & " }",
                                                "every");
      Twice : constant Rule_Slots :=
        Document_Slots_For (Whole_Vocabulary & Whole_Vocabulary (11 .. Whole_Vocabulary'Last)
                   & " }", "every");
   begin
      Section ("a rule naming the whole vocabulary fills the list");

      Assert (Slot_Count (Once) = Max_Rule_Slots,
              "every key a rule set carries is named, not"
              & Natural'Image (Slot_Count (Once)) & " of"
              & Natural'Image (Max_Rule_Slots));
      Assert (Slot_Count (Twice) = Slot_Count (Once),
              "and naming them all a second time replaces rather than"
              & " appends, at" & Natural'Image (Slot_Count (Twice)));
      Assert (Twice = Once, "to the same list");
      Check_Resolves (Once, "the whole vocabulary");
      Check_Canonical (Document_Slots_For (In_A_Rule_Set & " }", "every"),
                       "all of it a rule set holds");
   end Test_A_Rule_Filling_The_List;

   --  §3.5's four: gap's two axis keys, the track list beside the
   --  column count, the overflow shorthand a rule set holds as its two
   --  axes, and font-family resolving at Resolve time.
   procedure Test_The_Irregular_Shapes is
      Axes : constant Rule_Slots :=
        Slots_For (".g { column-gap: 4px; row-gap: 8px; }", "g");
      Axes_R : constant Style_Rules := Rules_Of (Axes);

      Over_Axis : constant Style_Rules :=
        Rules_For (".g2 { gap: 10px; row-gap: 2px; }", "g2");

      Tracks : constant Rule_Slots :=
        Slots_For (".t { grid-template-columns: 1fr 2fr 3fr; }", "t");
      Dropped : constant Rule_Slots :=
        Slots_For (".t2 { grid-template-columns: 1fr 2fr;"
                   & " grid-template-columns: none; }", "t2");

      Flow : constant Rule_Slots :=
        Slots_For (".o { overflow: hidden; }", "o");
      Flow_R : constant Style_Rules := Rules_Of (Flow);

      Family : constant Rule_Slots :=
        Slots_For (".f { font-family: ""Adi Sans"", sans-serif; }", "f");
   begin
      Section ("the four properties whose slots are irregular");

      Assert (Slot_Count (Axes) = 2, "gap carries a slot per axis, not"
              & Natural'Image (Slot_Count (Axes)));
      Assert (Opt_Gap.Is_Set (Axes_R.Gap)
                and then Row_Of (Axes_R.Gap.Value) = 8.0
                and then Col_Of (Axes_R.Gap.Value) = 4.0,
              "each axis holding the longhand that named it");
      Assert (Opt_Gap.Is_Set (Over_Axis.Gap)
                and then Row_Of (Over_Axis.Gap.Value) = 2.0
                and then Col_Of (Over_Axis.Gap.Value) = 10.0,
              "and a longhand after a shorthand taking one axis of it");

      Assert (Slot_Count (Tracks) = 2,
              "grid-template-columns carries the track list beside its"
              & " count, not" & Natural'Image (Slot_Count (Tracks)));
      Assert (Tracks_Of (Opt_Grid_Tracks.Resolve (Rules_Of (Tracks).Grid_Column_Tracks)).Count = 3,
              "with the tracks the value named");
      Assert (Slot_Count (Dropped) = 2,
              "and `none` names the track list beside the count rather"
              & " than leaving it to the cascade, at"
              & Natural'Image (Slot_Count (Dropped)));
      Assert (Tracks_Of (Opt_Grid_Tracks.Resolve (Rules_Of (Dropped).Grid_Column_Tracks)).Count = 0,
              "with no track list beside it");

      Assert (Slot_Count (Flow) = 2,
              "the overflow shorthand is held as its two axes, not"
              & Natural'Image (Slot_Count (Flow)));
      Assert (Set_Properties (Flow) (Prop_Overflow_X)
                and then Set_Properties (Flow) (Prop_Overflow_Y)
                and then not Set_Properties (Flow) (Prop_Overflow),
              "and the shorthand itself names no slot");
      Assert (Opt_Overflow.Is_Set (Flow_R.Overflow_X)
                and then Flow_R.Overflow_X.Value = Overflow_Hidden
                and then Flow_R.Overflow_Y.Value = Overflow_Hidden,
              "both axes carrying the value the shorthand named");

      Assert (Slot_Count (Family) = 1,
              "font-family carries one slot, not"
              & Natural'Image (Slot_Count (Family)));
      Assert (Rules_Of (Family).Font_Family.Value.Kind = By_Name,
              "carrying the list by name, for Resolve to answer with a"
              & " font");

      Check_Canonical (Axes, "gap by axis");
      Check_Canonical (Tracks, "a track list");
      Check_Canonical (Dropped, "a track list dropped");
      Check_Canonical (Flow, "the overflow shorthand");
      Check_Canonical (Family, "a font-family list");
   end Test_The_Irregular_Shapes;

   procedure Test_Order_Holds is
      --  Written last property first, and a side longhand between two
      --  shorthands, so nothing about the source order helps.
      L : constant Rule_Slots :=
        Slots_For (".ord { transition: 0.3s; grid-row-span: 2;"
                   & " border-left-width: 5px; order: 1; gap: 3px;"
                   & " color: red; border-width: 1px;"
                   & " border-top-width: 9px; display: block; }", "ord");
      R : constant Style_Rules := Rules_Of (L);
   begin
      Section ("a list stays ordered whatever order a rule is written in");

      Check_Canonical (L, "declarations out of order");
      Assert (Opt_Length.Is_Set (R.Border_Width (Top))
                and then R.Border_Width (Top).Value.Amount = 9.0,
              "the edge a longhand after the shorthand names stands");
      Assert (Opt_Length.Is_Set (R.Border_Width (Left))
                and then R.Border_Width (Left).Value.Amount = 1.0,
              "and the shorthand takes the edge a longhand ahead of it"
              & " named");
   end Test_Order_Holds;


   ---------------------------------------------------------------------

   --  A key as the table writes it: the property without its Prop_
   --  prefix, lowered, and the part it names.
   function Key_Image (P : CSS_Property; Part : Slot_Part) return String is
      Img : constant String := P'Image;
   begin
      return Ada.Characters.Handling.To_Lower
               (Img (Img'First + 5 .. Img'Last))
        & "/" & Ada.Strings.Fixed.Trim (Part'Image, Ada.Strings.Both);
   end Key_Image;

   function Keys_Of (L : Rule_Slots) return String is
      Out_Text : Unbounded_String;
   begin
      for I in 1 .. Slot_Count (L) loop
         if I > 1 then
            Append (Out_Text, ' ');
         end if;
         Append (Out_Text,
                 Key_Image (Slot_Property (L, I), Slot_Part_Of (L, I)));
      end loop;
      return To_String (Out_Text);
   end Keys_Of;

   type Row is record
      Decl : Unbounded_String;
      Keys : Unbounded_String;
   end record;

   function D (Decl, Keys : String) return Row is
     (To_Unbounded_String (Decl), To_Unbounded_String (Keys));

   --  Edges run Top, Right, Bottom, Left and corners Top_Left,
   --  Top_Right, Bottom_Right, Bottom_Left, which is what the part
   --  numbers below count. A key list is in the order a rule set holds
   --  it: by property, then by part.
   Vocabulary : constant array (Positive range <>) of Row :=
     [D ("align-content: center", "align_content/0"),
      D ("align-items: center", "align_items/0"),
      D ("align-self: center", "align_self/0"),
      D ("background: #010203", "background_color/0"),
      D ("background-color: #010203", "background_color/0"),
      D ("background-image: url(bg.png)", "background_image/0"),
      D ("background-position: 1px 2px", "background_image/1"),
      D ("background-repeat: repeat-x, no-repeat", "background_image/3"),
      D ("background-size: cover", "background_image/2"),
      D ("border: 1px solid red",
         "border_width/0 border_width/1 border_width/2 border_width/3"
         & " border_color/0 border_color/1 border_color/2 border_color/3"
         & " border_style/0 border_style/1 border_style/2 border_style/3"),
      D ("border-bottom: 1px solid red",
         "border_width/2 border_color/2 border_style/2"),
      D ("border-bottom-color: red", "border_color/2"),
      D ("border-bottom-left-radius: 1px", "border_radius/3"),
      D ("border-bottom-right-radius: 1px", "border_radius/2"),
      D ("border-bottom-style: solid", "border_style/2"),
      D ("border-bottom-width: 1px", "border_width/2"),
      D ("border-color: red",
         "border_color/0 border_color/1 border_color/2 border_color/3"),
      D ("border-left: 1px solid red",
         "border_width/3 border_color/3 border_style/3"),
      D ("border-left-color: red", "border_color/3"),
      D ("border-left-style: solid", "border_style/3"),
      D ("border-left-width: 1px", "border_width/3"),
      D ("border-radius: 1px",
         "border_radius/0 border_radius/1 border_radius/2 border_radius/3"),
      D ("border-right: 1px solid red",
         "border_width/1 border_color/1 border_style/1"),
      D ("border-right-color: red", "border_color/1"),
      D ("border-right-style: solid", "border_style/1"),
      D ("border-right-width: 1px", "border_width/1"),
      D ("border-style: solid",
         "border_style/0 border_style/1 border_style/2 border_style/3"),
      D ("border-top: 1px solid red",
         "border_width/0 border_color/0 border_style/0"),
      D ("border-top-color: red", "border_color/0"),
      D ("border-top-left-radius: 1px", "border_radius/0"),
      D ("border-top-right-radius: 1px", "border_radius/1"),
      D ("border-top-style: solid", "border_style/0"),
      D ("border-top-width: 1px", "border_width/0"),
      D ("border-width: 1px",
         "border_width/0 border_width/1 border_width/2 border_width/3"),
      D ("bottom: 1px", "bottom/0"),
      D ("box-shadow: 1px 2px 3px 4px red", "box_shadow/0"),
      D ("color: red", "color/0"),
      D ("column-gap: 1px", "gap/1"),
      D ("cursor: pointer", "cursor/0"),
      D ("direction: rtl", "direction/0"),
      D ("display: flex", "display/0"),
      D ("fill: red", "fill/0"),
      D ("fill-opacity: 0.5", "fill_opacity/0"),
      D ("fill-rule: evenodd", "fill_rule/0"),
      D ("flex: 1", "flex_grow/0 flex_shrink/0 flex_basis/0"),
      D ("flex-basis: 10px", "flex_basis/0"),
      D ("flex-direction: column", "flex_direction/0"),
      D ("flex-flow: wrap", "flex_direction/0 flex_wrap/0"),
      D ("flex-grow: 1", "flex_grow/0"),
      D ("flex-shrink: 1", "flex_shrink/0"),
      D ("flex-wrap: wrap", "flex_wrap/0"),
      D ("font: bold 12px/1.5 serif",
         "font_family/0 font_size/0 font_weight/0 font_style/0 line_height/0"),
      D ("font-family: sans-serif", "font_family/0"),
      D ("font-size: 12px", "font_size/0"),
      D ("font-style: italic", "font_style/0"),
      D ("font-weight: bold", "font_weight/0"),
      D ("gap: 1px", "gap/0 gap/1"),
      D ("grid-column: 2 / span 3",
         "grid_column/0 grid_column_span/0 grid_area/1 grid_area/3"),
      D ("grid-row: 2 / span 3",
         "grid_row/0 grid_row_span/0 grid_area/0 grid_area/2"),
      D ("grid-area: main",
         "grid_column/0 grid_row/0 grid_column_span/0 grid_row_span/0"
         & " grid_area/0 grid_area/1 grid_area/2 grid_area/3"),
      D ("grid-template: 1fr / 1fr 2fr",
         "grid_columns/0 grid_columns/1 grid_rows/0 grid_rows/1 grid_template_areas/0"),
      D ("grid-template-areas: 'a b'", "grid_template_areas/0"),
      D ("grid: auto-flow 1px / 2px",
         "grid_columns/0 grid_columns/1 grid_rows/0 grid_rows/1 grid_template_areas/0"
         & " grid_auto_columns/0 grid_auto_rows/0 grid_auto_flow/0"),
      D ("grid-auto-columns: 1px", "grid_auto_columns/0"),
      D ("grid-auto-rows: 1px", "grid_auto_rows/0"),
      D ("grid-auto-flow: column", "grid_auto_flow/0"),
      D ("grid-column-start: 2", "grid_column/0 grid_area/1"),
      D ("grid-column-end: span 2", "grid_column_span/0 grid_area/3"),
      D ("grid-row-start: 2", "grid_row/0 grid_area/0"),
      D ("grid-row-end: span 2", "grid_row_span/0 grid_area/2"),
      D ("grid-gap: 1px", "gap/0 gap/1"),
      D ("grid-row-gap: 1px", "gap/0"),
      D ("grid-column-gap: 1px", "gap/1"),
      D ("grid-template-columns: 1fr 2fr",
         "grid_columns/0 grid_columns/1"),
      D ("grid-template-rows: 3", "grid_rows/0 grid_rows/1"),
      D ("height: 10px", "height/0"),
      D ("justify-content: center", "justify_content/0"),
      D ("justify-items: center", "justify_items/0"),
      D ("justify-self: center", "justify_self/0"),
      D ("left: 1px", "left/0"),
      D ("line-height: 1.5", "line_height/0"),
      D ("list-style: disc inside",
         "list_style_type/0 list_style_position/0"),
      D ("list-style-image: url(m.png)", "list_style_image/0"),
      D ("list-style-position: inside", "list_style_position/0"),
      D ("list-style-type: disc", "list_style_type/0"),
      D ("margin: 1px", "margin/0 margin/1 margin/2 margin/3"),
      D ("margin-bottom: 1px", "margin/2"),
      D ("margin-left: 1px", "margin/3"),
      D ("margin-right: 1px", "margin/1"),
      D ("margin-top: 1px", "margin/0"),
      D ("margin-block: 1px", "margin/0 margin/2"),
      D ("margin-block-start: 1px", "margin/0"),
      D ("margin-block-end: 1px", "margin/2"),
      D ("margin-inline: 1px 2px", "margin/1 margin/3"),
      D ("margin-inline-start: auto", "margin/3"),
      D ("margin-inline-end: 1px", "margin/1"),
      D ("max-height: 10px", "max_height/0"),
      D ("max-width: 10px", "max_width/0"),
      D ("min-height: 10px", "min_height/0"),
      D ("min-width: 10px", "min_width/0"),
      D ("object-fit: cover", "object_fit/0"),
      D ("object-position: left top", "object_position/0"),
      D ("opacity: 0.5", "opacity/0"),
      D ("order: 2", "order/0"),
      D ("outline: 1px solid red",
         "outline_width/0 outline_color/0 outline_style/0"),
      D ("outline-color: red", "outline_color/0"),
      D ("outline-offset: 1px", "outline_offset/0"),
      D ("outline-style: solid", "outline_style/0"),
      D ("outline-width: 1px", "outline_width/0"),
      D ("overflow: hidden", "overflow_x/0 overflow_y/0"),
      D ("overflow-x: hidden", "overflow_x/0"),
      D ("overflow-y: hidden", "overflow_y/0"),
      D ("padding: 1px", "padding/0 padding/1 padding/2 padding/3"),
      D ("padding-bottom: 1px", "padding/2"),
      D ("padding-left: 1px", "padding/3"),
      D ("padding-right: 1px", "padding/1"),
      D ("padding-top: 1px", "padding/0"),
      D ("padding-block: 1px", "padding/0 padding/2"),
      D ("place-content: center", "justify_content/0 align_content/0"),
      D ("place-items: center", "align_items/0 justify_items/0"),
      D ("place-self: center", "align_self/0 justify_self/0"),
      D ("padding-block-start: 1px", "padding/0"),
      D ("padding-block-end: 1px", "padding/2"),
      D ("padding-inline: 1px 2px", "padding/1 padding/3"),
      D ("padding-inline-start: 1px", "padding/3"),
      D ("padding-inline-end: 1px", "padding/1"),
      D ("position: absolute", "position/0"),
      D ("right: 1px", "right/0"),
      D ("row-gap: 1px", "gap/0"),
      D ("stroke: none", "stroke/0"),
      D ("stroke-dasharray: 1, 2", "stroke_dasharray/0"),
      D ("stroke-dashoffset: -1px", "stroke_dashoffset/0"),
      D ("stroke-linecap: square", "stroke_linecap/0"),
      D ("stroke-linejoin: round", "stroke_linejoin/0"),
      D ("stroke-miterlimit: 1", "stroke_miterlimit/0"),
      D ("stroke-opacity: 1", "stroke_opacity/0"),
      D ("stroke-width: 2px", "stroke_width/0"),
      D ("text-align: center", "text_align/0"),
      D ("text-decoration: underline", "text_decoration/0"),
      D ("text-decoration: wavy underline",
         "text_decoration/0 text_decoration/1 text_decoration/2 text_decoration/3"),
      D ("text-decoration-color: red", "text_decoration/1"),
      D ("text-decoration-line: underline", "text_decoration/0"),
      D ("text-decoration-style: dotted", "text_decoration/2"),
      D ("text-decoration-thickness: 1px", "text_decoration/3"),
      D ("text-overflow: ellipsis", "text_overflow/0"),
      D ("text-wrap-mode: nowrap", "text_wrap_mode/0"),
      D ("top: 1px", "top/0"),
      D ("transform: translate(1px, 2px)", "transform/0"),
      D ("transition: 0.2s", "transition/0"),
      D ("translate: 1px", "transform/1"),
      D ("unicode-bidi: isolate", "unicode_bidi/0"),
      D ("vertical-align: middle", "vertical_align/0"),
      D ("visibility: hidden", "visibility/0"),
      D ("white-space: pre", "white_space/0"),
      D ("width: 10px", "width/0"),
      --  The properties a document's sheet alone carries.
      D ("border-collapse: collapse", "border_collapse/0"),
      D ("border-spacing: 1px 2px", "border_spacing/0"),
      D ("box-sizing: border-box", "box_sizing/0"),
      D ("caption-side: bottom", "caption_side/0"),
      D ("overflow-wrap: anywhere", "overflow_wrap/0"),
      D ("word-wrap: anywhere", "overflow_wrap/0"),
      D ("clear: both", "clear/0"),
      D ("content: ""x""", "content/0"),
      D ("float: left", "float/0"),
      D ("mask-image: url(m.svg)", "mask_image/0"),
      D ("mask-position: right bottom", "mask_position/0"),
      D ("mask-size: cover", "mask_size/0"),
      D ("z-index: 2", "z_index/0")];

   --  The slots Decl comes to, in a widget's sheet, else, for a property
   --  only a document's sheet carries, in a document's.
   function Declared (Decl : String) return Rule_Slots is
      Widget : constant Rule_Slots := Slots_For (".k { " & Decl & "; }", "k");
   begin
      return (if Slot_Count (Widget) > 0 then Widget
              else Document_Slots_For (".k { " & Decl & "; }", "k"));
   end Declared;

   procedure Test_Every_Declaration_Names_Its_Keys is
   begin
      Section ("each declaration names the keys its name means");

      for E of Vocabulary loop
         declare
            Decl : constant String := To_String (E.Decl);
            L    : constant Rule_Slots :=
              Declared (Decl);
         begin
            Assert (Keys_Of (L) = To_String (E.Keys),
                    "'" & Decl & "' names [" & To_String (E.Keys)
                    & "], answering [" & Keys_Of (L) & "]");
            Check_Resolves (L, Decl);
         end;
      end loop;
   end Test_Every_Declaration_Names_Its_Keys;

   --  Every key a rule set can carry -- each property's, each part of a
   --  parted one, as clearing the property names them -- is named by
   --  some row above, so every property reaches Check_Resolves through a
   --  declaration and both Resolves are held to it.
   procedure Test_Every_Key_Has_A_Row is
      Missing : Unbounded_String;
   begin
      Section ("every property and part has a declaration row");

      for P in CSS_Property loop
         declare
            Owned : Rule_Slots;
         begin
            Clear_Property (Owned, P);
            for I in 1 .. Slot_Count (Owned) loop
               declare
                  Key : constant String :=
                    Key_Image (Slot_Property (Owned, I), Slot_Part_Of (Owned, I));
               begin
                  if not (for some E of Vocabulary =>
                            Index (" " & E.Keys & " ", " " & Key & " ") > 0)
                  then
                     Append (Missing, " " & Key);
                  end if;
               end;
            end loop;
         end;
      end loop;
      Assert (Length (Missing) = 0, "keys no Vocabulary row names:" & To_String (Missing));
   end Test_Every_Key_Has_A_Row;

   --  A declaration whose value names every part it covers replaces
   --  what it names and leaves the rest of the rule set alone. Run
   --  against a rule already holding every key, a longhand written as
   --  though it were a shorthand loses that property's other parts
   --  here, where naming its own key correctly would still pass above.
   procedure Test_A_Declaration_Loses_No_Key is
      Base_Keys : constant String :=
        Keys_Of (Document_Slots_For (Whole_Vocabulary & " }", "every"));
   begin
      Section ("a declaration with a complete value drops no key");

      for E of Vocabulary loop
         declare
            Decl : constant String := To_String (E.Decl);
            L    : constant Rule_Slots :=
              Document_Slots_For (Whole_Vocabulary & " " & Decl & "; }", "every");
         begin
            Assert (Keys_Of (L) = Base_Keys,
                    "'" & Decl & "' after a rule naming every key leaves"
                    & " every key");
            Assert (Slot_Count (L) = Max_Rule_Slots,
                    "'" & Decl & "' leaves the list at Max_Rule_Slots, not"
                    & Natural'Image (Slot_Count (L)));
            Check_Resolves (L, "every key, then " & Decl);
         end;
      end loop;
   end Test_A_Declaration_Loses_No_Key;

   --  Put raises rather than indexing past Slot_Array when a key
   --  arrives at a full list. That it never can is the other half:
   --  every key the parser writes is one a rule set naming every
   --  property already holds, so nothing the parser reads reaches an
   --  eighty-sixth.
   procedure Test_The_Parsers_Keys_Are_Inside_The_Bound is
      Full : constant Rule_Slots :=
        Document_Slots_For (Whole_Vocabulary & " }", "every");
      Base_Keys : constant String := Keys_Of (Full);

      function Holds (Key : String) return Boolean is
        (Ada.Strings.Fixed.Index (Base_Keys & " ", Key & " ") > 0);
   begin
      Section ("every key the parser writes is inside Max_Rule_Slots");

      Assert (Slot_Count (Full) = Max_Rule_Slots,
              "a rule naming every property fills the list exactly");

      for E of Vocabulary loop
         declare
            Keys : constant String := To_String (E.Keys);
            From : Positive := Keys'First;
         begin
            for I in Keys'Range loop
               if Keys (I) = ' ' or else I = Keys'Last then
                  declare
                     Last : constant Natural :=
                       (if Keys (I) = ' ' then I - 1 else I);
                  begin
                     Assert (Holds (Keys (From .. Last)),
                             "'" & To_String (E.Decl) & "' names "
                             & Keys (From .. Last)
                             & ", which a full rule set already holds");
                     From := I + 1;
                  end;
               end if;
            end loop;
         end;
      end loop;
   end Test_The_Parsers_Keys_Are_Inside_The_Bound;

   --  The name of a declaration, which is what a CSS-wide keyword is
   --  written against.
   function Name_Of (Decl : String) return String is
     (Decl (Decl'First .. Ada.Strings.Fixed.Index (Decl, ":") - 1));

   --  `initial` reaches every value the property carries and no other,
   --  so it names the keys the table above gives the name. A shorthand
   --  is the one place the two can part: a value of it may leave a
   --  longhand unnamed where `initial` clears all of them. A widget
   --  sheet, which reads it, holds text-decoration's lines alone.
   function Initial_Keys (Decl, Keys : String) return String is
     (if Name_Of (Decl) = "list-style"
      then "list_style_type/0 list_style_image/0 list_style_position/0"
      elsif Name_Of (Decl) = "text-decoration" then "text_decoration/0"
      else Keys);

   procedure Test_Initial_Names_The_Same_Keys is
   begin
      Section ("`initial` names the keys its declaration name means");

      for E of Vocabulary loop
         declare
            Decl : constant String := To_String (E.Decl);
            Want : constant String :=
              Initial_Keys (Decl, To_String (E.Keys));
            L    : constant Rule_Slots :=
              Declared (Name_Of (Decl) & ": initial");
         begin
            Assert (Keys_Of (L) = Want,
                    "'" & Name_Of (Decl) & ": initial' names [" & Want
                    & "], answering [" & Keys_Of (L) & "]");
            Check_Canonical (L, Name_Of (Decl) & ": initial");
         end;
      end loop;
   end Test_Initial_Names_The_Same_Keys;

   --  A cleared key is a key, so a rule already naming every property
   --  keeps its count when `initial` arrives at one of them -- and the
   --  property it names resolves to its default rather than to what the
   --  rule set held.
   procedure Test_Initial_Loses_No_Key is
      Base_Keys : constant String :=
        Keys_Of (Document_Slots_For (Whole_Vocabulary & " }", "every"));
   begin
      Section ("`initial` after a rule naming every key leaves them all");

      for E of Vocabulary loop
         declare
            Decl : constant String := To_String (E.Decl);
            L    : constant Rule_Slots :=
              Document_Slots_For (Whole_Vocabulary & " " & Name_Of (Decl)
                         & ": initial; }", "every");
         begin
            Assert (Keys_Of (L) = Base_Keys,
                    "'" & Name_Of (Decl) & ": initial' leaves every key");
            Assert (Slot_Count (L) = Max_Rule_Slots,
                    "'" & Name_Of (Decl) & ": initial' leaves the list at"
                    & " Max_Rule_Slots, not"
                    & Natural'Image (Slot_Count (L)));
            Check_Resolves (L, "every key, then " & Name_Of (Decl) & ": initial");
         end;
      end loop;
   end Test_Initial_Loses_No_Key;

   --  The fields one property reaches through another's: an edge's
   --  width under its style, outline-width under outline-style, gap's
   --  axes folding, the placement lines, the overflow pair, and the
   --  groups narrowed to their shape, each with keys cleared among them.
   procedure Test_Resolve_Reads_The_Slots is
      Cases : constant array (Positive range <>) of Unbounded_String :=
        [To_Unbounded_String ("border-width: 1px 2px; border-style: solid none hidden dashed"),
         To_Unbounded_String ("border-top-width: 4px; border-left-style: solid"),
         To_Unbounded_String ("border-style: solid; border-right-width: initial"),
         To_Unbounded_String ("border-style: dotted; border-width: initial; border-top-width: 1px"),
         To_Unbounded_String ("border-color: red; border-left-color: initial"),
         To_Unbounded_String ("border-color: red green; border-top-color: currentcolor"),
         To_Unbounded_String ("border-radius: 1px 2px; border-top-left-radius: initial"),
         To_Unbounded_String ("border-radius: 3px; border-bottom-left-radius: 3px"),
         To_Unbounded_String ("padding: 1px 2px; padding-bottom: 1px"),
         To_Unbounded_String ("padding: 1px 2px 3px; padding-left: initial"),
         To_Unbounded_String ("margin: 1px auto; margin-top: initial"),
         To_Unbounded_String ("outline-width: 5px"),
         To_Unbounded_String ("outline: 2px solid red; outline-style: none"),
         To_Unbounded_String ("outline: 2px dashed red; outline-width: initial"),
         To_Unbounded_String ("gap: 1px 2px; row-gap: initial"),
         To_Unbounded_String ("column-gap: 3px"),
         To_Unbounded_String ("row-gap: 3px; column-gap: 3px"),
         To_Unbounded_String ("gap: initial"),
         To_Unbounded_String ("grid-area: a; grid-row-start: initial"),
         To_Unbounded_String ("grid-column-start: 2; grid-row-end: b"),
         To_Unbounded_String ("grid-area: initial"),
         To_Unbounded_String ("grid-template-columns: 1fr 2fr; grid-template-columns: none"),
         To_Unbounded_String ("grid-template-columns: initial; grid-template-rows: [a] 1fr [b]"),
         To_Unbounded_String ("overflow-x: scroll"),
         To_Unbounded_String ("overflow-y: clip; overflow-x: visible"),
         To_Unbounded_String ("overflow: hidden; overflow-y: initial"),
         To_Unbounded_String ("font-weight: bolder"),
         To_Unbounded_String ("font-weight: lighter; font-family: serif"),
         To_Unbounded_String ("font: italic bold 12px/2 sans-serif; font-weight: initial"),
         To_Unbounded_String ("color: currentcolor; background-color: currentcolor"),
         To_Unbounded_String ("color: initial; display: initial; width: initial")];
   begin
      Section ("resolving reads the slots as the record reads its fields");

      Assert (Sets (Document_Slots_For (".v { visibility: hidden; }", "v"), Prop_Visibility)
                and then not Sets (Document_Slots_For (".v { visibility: initial; }", "v"),
                                   Prop_Visibility)
                and then not Sets (Document_Slots_For (".v { color: red; }", "v"),
                                   Prop_Visibility),
              "Sets answers a value named, not a key cleared or absent");
      Assert (Sets (Document_Slots_For (".v { border-top-width: 1px; }", "v"),
                    Prop_Border_Width),
              "and answers for a part of a property");

      for C of Cases loop
         Check_Resolves
           (Document_Slots_For (".r { " & To_String (C) & "; }", "r"), To_String (C));
         Check_Resolves
           (Document_Slots_For (Whole_Vocabulary & " " & To_String (C) & "; }", "every"),
            "every key, then " & To_String (C));
      end loop;
   end Test_Resolve_Reads_The_Slots;

   --  Merge_Into and Inherit_Into, held to what a merge and an
   --  inheritance pass mean key by key rather than to another
   --  implementation: over lists from every declaration the parser
   --  reads, a currentcolor and a bolder among them, taken pairwise.
   procedure Test_In_Place_Folds is
      type List_Array is array (Positive range <>) of Rule_Slots;

      function Lists return List_Array is
         Result : List_Array (1 .. Vocabulary'Length + 3);
         N      : Natural := 0;
      begin
         for E of Vocabulary loop
            N := N + 1;
            Result (N) := Document_Slots_For (".k { " & To_String (E.Decl) & "; }", "k");
         end loop;
         Result (N + 1) := Document_Slots_For
           (".k { color: currentcolor; font-weight: bolder; cursor: wait; }", "k");
         Result (N + 2) := Document_Slots_For
           (".k { color: red; font-weight: 300; padding-top: initial; }", "k");
         Result (N + 3) := Document_Slots_For (Whole_Vocabulary & " }", "every");
         return Result;
      end Lists;

      All_Lists : constant List_Array := Lists;

      --  Keys in order, each once.
      function Ordered (L : Rule_Slots) return Boolean is
        (for all I in 2 .. Slot_Count (L) =>
           Slot_Property (L, I - 1) < Slot_Property (L, I)
           or else (Slot_Property (L, I - 1) = Slot_Property (L, I)
                    and then Slot_Part_Of (L, I - 1) < Slot_Part_Of (L, I)));

      function Names (L : Rule_Slots; P : CSS_Property; Part : Slot_Part) return Boolean is
        (State_Of (L, P, Part) /= Absent);

      function Same_Key_Value
        (A : Rule_Slots; B : Rule_Slots; P : CSS_Property; Part : Slot_Part) return Boolean is
        (State_Of (A, P, Part) = State_Of (B, P, Part)
         and then Value_Of (A, P, Part) = Value_Of (B, P, Part));

      Merges, Passes : Natural := 0;
      Merge_Ok, Inherit_Ok : Boolean := True;
   begin
      Section ("in-place merge and inheritance, key by key");

      for A of All_Lists loop
         for B of All_Lists loop
            declare
               M : Rule_Slots := A;
               H : Rule_Slots := B;
            begin
               Merge_Into (M, B);
               Merges := Merges + 1;
               Merge_Ok := Merge_Ok and then Ordered (M) and then M = Merge (A, B);
               for P in CSS_Property loop
                  for Part in Slot_Part loop
                     Merge_Ok := Merge_Ok
                       and then Names (M, P, Part) = (Names (A, P, Part) or else Names (B, P, Part))
                       and then (if Names (B, P, Part) then Same_Key_Value (M, B, P, Part)
                                 elsif Names (A, P, Part) then Same_Key_Value (M, A, P, Part));
                  end loop;
               end loop;

               --  B inheriting from A.
               Inherit_Into (H, A);
               Passes := Passes + 1;
               Inherit_Ok := Inherit_Ok and then Ordered (H) and then H = Inherit_From (A, B);
               for P in CSS_Property loop
                  for Part in Slot_Part loop
                     declare
                        Child_Current : constant Boolean :=
                          P = Prop_Color and then State_Of (B, P, Part) = Valued
                          and then Color_Of (Value_Of (B, P, Part)) = C (Current_Color);
                        Stepped : constant Boolean :=
                          P = Prop_Font_Weight and then State_Of (B, P, Part) = Valued
                          and then State_Of (A, P, Part) = Valued;
                     begin
                        Inherit_Ok := Inherit_Ok
                          and then Names (H, P, Part)
                                     = (Names (B, P, Part)
                                        or else (Inheritable_Properties (P) and then Names (A, P, Part)))
                          and then
                            (if Names (B, P, Part) and then Names (A, P, Part) and then Child_Current
                             then Same_Key_Value (H, A, P, Part)
                             elsif Stepped
                             then Font_Weight_Of (Value_Of (H, P, Part))
                                    = Computed_Weight (Font_Weight_Of (Value_Of (B, P, Part)),
                                                       Computed_Weight (Font_Weight_Of (Value_Of (A, P, Part)),
                                                                        Default_Font_Weight))
                             elsif Names (B, P, Part) then Same_Key_Value (H, B, P, Part)
                             elsif Names (H, P, Part) then Same_Key_Value (H, A, P, Part));
                     end;
                  end loop;
               end loop;
            end;
         end loop;
      end loop;

      Assert (Merge_Ok, "Merge_Into keeps every key either names, the override's value"
              & " winning, in order, over" & Merges'Image & " pairs");
      Assert (Inherit_Ok, "Inherit_Into adds the parent's inheritable keys the child"
              & " lacks, currentcolor taking the parent's colour and bolder or lighter"
              & " stepping from its weight, over" & Passes'Image & " pairs");
   end Test_In_Place_Folds;

   --  What a document's element inherits is what a widget's part does
   --  but text-decoration, text-overflow and cursor.
   procedure Test_Document_Inheritance is
   begin
      Section ("a document inherits a part's properties but three");
      for P in CSS_Property loop
         Assert (Document_Inherited_Properties (P)
                   = (Inheritable_Properties (P)
                      and then P not in Prop_Text_Decoration | Prop_Text_Overflow | Prop_Cursor),
                 P'Image & " inherits in a document as in a part, text-decoration, text-overflow"
                 & " and cursor aside");
      end loop;
   end Test_Document_Inheritance;

   --  A pool holds each list it is given as that list: read back, resolved,
   --  asked one key, or merged from, a span answers what the list does.
   procedure Test_Rule_Pool is
      package Pools renames Adi.CSS_Styles.Rule_Pools;
      Pool  : Pools.Rule_Pool;
      type Span_Array is array (Vocabulary'Range) of Pools.Rule_Span;
      Spans : Span_Array;
      Lists : array (Vocabulary'Range) of Rule_Slots;
      Full  : constant Rule_Slots := Document_Slots_For (Whole_Vocabulary & " }", "every");
      Same  : Boolean := True;
      Empty : Pools.Rule_Span;
   begin
      Section ("a rule pool holds each list as it was given");

      Pools.Add (Pool, Empty_Rule_Slots, Empty);
      Assert (Empty.Count = 0 and then Pools.Slot_Total (Pool) = 0
                and then Pools.Slots_Of (Pool, Empty) = Empty_Rule_Slots
                and then Pools.Resolve (Pool, Empty) = Resolve (Empty_Rule_Slots),
              "an empty list takes no slot and reads back empty");

      for I in Vocabulary'Range loop
         Lists (I) := Document_Slots_For (".k { " & To_String (Vocabulary (I).Decl) & "; }", "k");
         Pools.Add (Pool, Lists (I), Spans (I));
      end loop;
      Assert (Pools.Held_Bytes (Pool) >= 8 * Pools.Slot_Total (Pool),
              "the block holds room for every slot added, growing as they come");

      for I in Vocabulary'Range loop
         declare
            L : constant Rule_Slots := Lists (I);
            M : Rule_Slots := Full;
            N : Rule_Slots := Full;
         begin
            Merge_Into (M, L);
            Pools.Merge_Into (N, Pool, Spans (I));
            Same := Same
              and then Spans (I).Count = Slot_Count (L)
              and then Pools.Slots_Of (Pool, Spans (I)) = L
              and then Pools.Resolve (Pool, Spans (I)) = Resolve (L)
              and then Pools.Set_Properties (Pool, Spans (I)) = Set_Properties (L)
              and then M = N;
            for P in CSS_Property loop
               for Part in Slot_Part loop
                  Same := Same
                    and then Pools.State_Of (Pool, Spans (I), P, Part) = State_Of (L, P, Part)
                    and then Pools.Value_Of (Pool, Spans (I), P, Part) = Value_Of (L, P, Part);
               end loop;
            end loop;
         end;
      end loop;
      Assert (Same, "each span reads back, resolves, answers keys and merges as its list,"
              & " over" & Natural'Image (Vocabulary'Length) & " lists");

      Pools.Clear (Pool);
      Assert (Pools.Slot_Total (Pool) = 0, "Clear drops every set");
      Pools.Add (Pool, Full, Spans (Spans'First));
      Assert (Spans (Spans'First).First = 1
                and then Pools.Slots_Of (Pool, Spans (Spans'First)) = Full,
              "and the block is reused from its start");

      --  The block grows several times over; every set added before a
      --  grow reads back after it.
      declare
         Grown : Pools.Rule_Pool;
         Held  : array (1 .. 12) of Pools.Rule_Span;
         Whole : Boolean := True;
      begin
         for K in Held'Range loop
            Pools.Add (Grown, (if K mod 2 = 0 then Full else Lists (Lists'First + K)), Held (K));
            for J in 1 .. K loop
               Whole := Whole
                 and then Pools.Slots_Of (Grown, Held (J))
                            = (if J mod 2 = 0 then Full else Lists (Lists'First + J));
            end loop;
         end loop;
         Assert (Pools.Slot_Total (Grown) > 512 and then Pools.Held_Bytes (Grown) >= 8 * 1024,
                 "the block grew past its first room twice over, to"
                 & Pools.Held_Bytes (Grown)'Image & " bytes");
         Assert (Whole, "and every set added reads back after each grow");
      end;
   end Test_Rule_Pool;

begin
   Start_Suite ("Parser Slots Test");

   Test_The_Corpus;
   Test_A_Property_Declared_Twice;
   Test_A_Rule_Filling_The_List;
   Test_The_Irregular_Shapes;
   Test_Order_Holds;
   Test_Every_Declaration_Names_Its_Keys;
   Test_Every_Key_Has_A_Row;
   Test_A_Declaration_Loses_No_Key;
   Test_The_Parsers_Keys_Are_Inside_The_Bound;
   Test_Initial_Names_The_Same_Keys;
   Test_Initial_Loses_No_Key;
   Test_Resolve_Reads_The_Slots;
   Test_In_Place_Folds;
   Test_Rule_Pool;
   Test_Document_Inheritance;

   Finish;
end Parser_Slots_Test;
