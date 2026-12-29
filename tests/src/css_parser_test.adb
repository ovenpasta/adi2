pragma Ada_2022;

with Ada.Text_IO; use Ada.Text_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Core; use Adi.Core;
with Adi.CSS_Parser;
with Adi.Grid_Lines;
with Adi.CSS_Parser.Testing;
with Adi.CSS_Calc;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Adi.Font;
with Adi.Layout_Util; use Adi.Layout_Util;
with Adi.SDL;
with Adi.SDL.TTF;
with Adi.Widget; use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget_Styles; use Adi.Widget_Styles;
with Test_Support;
with Adi.OS;

procedure Css_Parser_Test is

   function Nearly_Equal (A, B : Float; Eps : Float := 0.0001) return Boolean is
   begin
      return abs (A - B) <= Eps;
   end Nearly_Equal;

   function Is_RGB_Color (Col : Color_Value; R, G, B : Natural) return Boolean is
   begin
      return Col.Kind = RGB and then Col.R = R and then Col.G = G and then Col.B = B;
   end Is_RGB_Color;

   function Is_RGBA_Color (Col : Color_Value; R, G, B : Natural; A : Float) return Boolean is
   begin
      return Col.Kind = RGBA
        and then Col.RA = R
        and then Col.GA = G
        and then Col.BA = B
        and then Nearly_Equal (Col.Alpha, A, 0.01);
   end Is_RGBA_Color;

   function Is_Named_Color (Col : Color_Value; Name : Named_Color) return Boolean is
   begin
      return Col.Kind = Named and then Col.Name = Name;
   end Is_Named_Color;

   procedure Write_Text_File (Path : String; Content : String) is
      F : File_Type;
   begin
      Create (F, Out_File, Path);
      Put (F, Content);
      Close (F);
   end Write_Text_File;

   Sheet : Adi.CSS_Parser.Stylesheet;
   OK    : Boolean := False;

   CSS : constant String :=
     "/* base + comma selector */" & ASCII.LF &
     ".card, .panel {" & ASCII.LF &
     "  background-color: rgba(16,34,51,0.8);" & ASCII.LF &
     "  color: white;" & ASCII.LF &
     "  padding: 4px 8px;" & ASCII.LF &
     "  margin: 1px 2px 3px 4px;" & ASCII.LF &
     "  border-width: 1px 2px;" & ASCII.LF &
     "  border-style: solid;" & ASCII.LF &
     "  border-color: #445566;" & ASCII.LF &
     "  border-radius: 3px 6px;" & ASCII.LF &
     "  width: 120px;" & ASCII.LF &
     "  min-height: 40px;" & ASCII.LF &
     "  font-size: 13px;" & ASCII.LF &
     "  font-weight: 700;" & ASCII.LF &
     "  font-style: italic;" & ASCII.LF &
     "  text-align: center;" & ASCII.LF &
     "  text-wrap-mode: nowrap;" & ASCII.LF &
     "  display: flex;" & ASCII.LF &
     "  position: relative;" & ASCII.LF &
     "  overflow: hidden;" & ASCII.LF &
     "  opacity: 0.75;" & ASCII.LF &
     "  cursor: pointer;" & ASCII.LF &
     "  flex-direction: column;" & ASCII.LF &
     "  justify-content: center;" & ASCII.LF &
     "  align-items: flex-end;" & ASCII.LF &
     "  gap: 5px 9px;" & ASCII.LF &
     "  flex-grow: 2;" & ASCII.LF &
     "  flex-shrink: 3;" & ASCII.LF &
     "  flex-basis: 11px;" & ASCII.LF &
     "  order: 7;" & ASCII.LF &
     "  box-shadow: 2px 4px 6px rgba(10,20,30,0.4);" & ASCII.LF &
     "  transition: background-color 500ms ease;" & ASCII.LF &
     "}" & ASCII.LF &
     ".card:hover { background-color: rgb(1, 2, 3); }" & ASCII.LF &
     ".card:focus { border-color: rgb(9, 9, 9); }" & ASCII.LF &
     ".card:selected { background-color: rgb(7, 8, 9); }" & ASCII.LF &
     ".card:enabled { color: rgb(3, 4, 5); }" & ASCII.LF &
     ".card:not(:disabled) { border-width: 4px; }" & ASCII.LF &
     ".card::main:hover { opacity: 0.5; }" & ASCII.LF &
     ".card::label { color: rgb(50, 60, 70); }" & ASCII.LF &
     ".card::label:hover { color: rgb(220, 38, 38); }" & ASCII.LF &
     ".card::label:pressed { color: rgb(0, 0, 255); }" & ASCII.LF &
     ".card::label:focus { color: rgb(88, 77, 66); }" & ASCII.LF &
     "#submit { background-color: rgb(12, 34, 56); }" & ASCII.LF &
     "button { color: rgb(9, 8, 7); }" & ASCII.LF &
      ".seconds { transition: opacity 1.25s linear; }" & ASCII.LF &
      ".tri { transition: background-color 300ms ease-in-out," &
      " border-color 300ms ease-in-out, box-shadow 300ms ease-in-out; }"
      & ASCII.LF &
      ".tlater { transition: border-color 180ms ease-out," &
      " box-shadow 500ms linear; }" & ASCII.LF &
      ".tall { transition: all 300ms ease-in-out; }" & ASCII.LF &
      ".tdup { transition: box-shadow 200ms, box-shadow 200ms; }"
      & ASCII.LF &
      ".tbare { transition: 250ms ease-out, box-shadow 250ms; }"
      & ASCII.LF &
      ".tfunc { transition: opacity 1s cubic-bezier(0,0,1,1); }" & ASCII.LF &
      ".talias { transition: border-color 200ms, background 200ms; }"
      & ASCII.LF &
      ".tlead { color: rgb(1,2,3); transition: , opacity 1s; }" & ASCII.LF &
      ".tgap { color: rgb(1,2,3);" &
      " transition: opacity 1s,,box-shadow 1s; }" & ASCII.LF &
      ".sides { padding: 1px 2px 3px 4px; padding-left: 11px; margin: 5px; margin-top: 9px; }" & ASCII.LF &
      ".dpunit { padding: 7dp; }" & ASCII.LF &
      ".vunits { width: 28svh; height: 3dvw; min-width: 5vmin; max-width: 6lvmax; "
      & "top: 2vi; bottom: 4svb; left: calc(100dvh - 1svmin); right: 7vmax; }" & ASCII.LF &
      ".vbad { width: 9px; width: 28sv; height: 9px; height: 3xvh; }" & ASCII.LF &
      ".pixunit { padding: 3pix; border-width: 1pix; border-style: solid; " &
      "grid-template-columns: 40pix 1fr; }" & ASCII.LF &
       ".listprobe { list-style: url(app://marker.svg) square outside; }" & ASCII.LF &
       ".listprobe2 { list-style: ""-> ""; }" & ASCII.LF &
       ".listprobe3 { list-style-type: disc; list-style-image: none; list-style-position: inside; }" & ASCII.LF &
       ".listprobe4 { list-style: none; }" & ASCII.LF &
       ".svgnamed { color: cornflowerblue; background-color: lightgoldenrodyellow; border-color: darkslategray; }" & ASCII.LF &
       ".svgalias { color: grey; }" & ASCII.LF &
       ".svgaqua { color: aqua; }" & ASCII.LF &
       ".svgcyan { color: cyan; }" & ASCII.LF &
       "li, ul, p { color: red; }" & ASCII.LF &
       "li, ul, p { padding: 2px; }" & ASCII.LF &
       ".outline-long { outline-width: 3px; outline-style: solid; outline-color: rgb(100, 200, 50); outline-offset: 4px; }" & ASCII.LF &
       ".outline-short { outline: 2px solid rgb(208, 188, 255); }" & ASCII.LF &
       ".outline-offset { outline: 1px dashed red; outline-offset: 5px; }" & ASCII.LF &
       ".outline-none { outline: none; }" & ASCII.LF &
       --  Missing property coverage
       ".sizing { height: 200px; min-width: 50px; max-width: 400px; max-height: 300px; }" & ASCII.LF &
       ".textprops { text-decoration: underline; white-space: pre-wrap; text-overflow: ellipsis; line-height: 1.5; vertical-align: middle; }" & ASCII.LF &
       ".misc { visibility: hidden; object-fit: cover; object-position: center center; }" & ASCII.LF &
       ".rtl { direction: rtl; unicode-bidi: bidi-override; }" & ASCII.LF &
       ".rtl-back { direction: RTL; direction: ltr; unicode-bidi: isolate-override; }" & ASCII.LF &
       ".rtl-bad { direction: auto; unicode-bidi: rtl; }" & ASCII.LF &
       ".bidi-iso { unicode-bidi: isolate; } .bidi-emb { unicode-bidi: embed; }" & ASCII.LF &
       ".bidi-plain { unicode-bidi: plaintext; } .bidi-norm { unicode-bidi: bidi-override; unicode-bidi: normal; }" & ASCII.LF &
       ".misccollapse { visibility: collapse; }" & ASCII.LF &
       ".misc2 { object-position: 10px 20px; }" & ASCII.LF &
       ".overflowy { overflow-y: auto; }" & ASCII.LF &
       ".overflowx { overflow-x: hidden; }" & ASCII.LF &
       ".overflowmix { overflow: hidden; overflow-y: auto; }" & ASCII.LF &
       ".overflowmix2 { overflow-y: auto; overflow: hidden; }" & ASCII.LF &
       ".ovftwo { overflow: hidden auto; }" & ASCII.LF &
       ".ovfclip { overflow: clip; }" & ASCII.LF &
       ".ovfclipvis { overflow: CLIP  visible; }" & ASCII.LF &
       ".ovfclipscroll { overflow: clip scroll; }" & ASCII.LF &
       ".ovfthree { overflow: hidden; overflow: hidden auto scroll; }" & ASCII.LF &
       ".ovfbad { overflow: scroll; overflow: auto banana; overflow: initial hidden; }" & ASCII.LF &
       ".ovfinitial { overflow: hidden auto; overflow: initial; }" & ASCII.LF &
       ".ovfunset { overflow: scroll clip; overflow: unset; }" & ASCII.LF &
       ".ovflong { overflow: visible scroll; overflow-x: clip; }" & ASCII.LF &
       ".flowwrap { flex-direction: column; flex-flow: wrap; }" & ASCII.LF &
       ".flowlong { flex-flow: wrap column-reverse; flex-wrap: nowrap; }" & ASCII.LF &
       ".flexextra { flex-wrap: wrap; align-self: stretch; align-content: space-between; }" & ASCII.LF &
       ".gridcontainer { display: grid; grid-template-columns: repeat(3, 1fr); grid-template-rows: 1fr 1fr; gap: 10px; }" & ASCII.LF &
       ".gridmixed { display: grid; grid-template-columns: auto auto 1fr; }" & ASCII.LF &
       ".gridgaps { display: grid; row-gap: 4px; column-gap: 14px; }" & ASCII.LF &
       ".gridgapover { display: grid; gap: 10px; row-gap: 4px; }" & ASCII.LF &
       --  Same class twice: the second block cascades onto the first.
       ".gapcas1 { gap: 10px; }" & ASCII.LF &
       ".gapcas1 { row-gap: 4px; }" & ASCII.LF &
       ".gapcas2 { row-gap: 4px; }" & ASCII.LF &
       ".gapcas2 { column-gap: 14px; }" & ASCII.LF &
       ".gapcas3 { row-gap: 4px; column-gap: 14px; }" & ASCII.LF &
       ".gapcas3 { gap: 7px; }" & ASCII.LF &
       ".gapcas4 { row-gap: 4px; gap: 10px; }" & ASCII.LF &
       ".griditem { grid-column: 1 / 3; grid-row: span 2; }" & ASCII.LF &
       ".shadowtest { box-shadow: none; }" & ASCII.LF &
       ".pad1 { padding: 5px; }" & ASCII.LF &
       ".margin3 { margin: 1px 2px 3px; }" & ASCII.LF &
       ".displayvals { display: inline-flex; }" & ASCII.LF &
       ".linepx { line-height: 20px; }" & ASCII.LF &
       ".linenormal { line-height: normal; }" & ASCII.LF &
       ".widthauto { width: auto; }" & ASCII.LF &
       ".basisauto { flex-basis: auto; }" & ASCII.LF &
       ".basiscontent { flex-basis: content; }" & ASCII.LF &
       ".borderlong { border-top-width: 2px; border-left-color: red; border-bottom-style: dotted; border-top-left-radius: 9px; }" & ASCII.LF &
       ".borderlongw { border-style: solid; border-top-width: 2px; }" & ASCII.LF &
       ".borderside { border: 1px solid #333; border-top: 2px dashed red; }" & ASCII.LF &
       ".borderorder1 { border: 1px solid #333; border-left-width: 4px; }" & ASCII.LF &
       ".borderorder2 { border-left-width: 4px; border: 1px solid #333; }" & ASCII.LF &
       ".borderradiusorder { border-radius: 4px; border-top-left-radius: 9px; }" & ASCII.LF &
       ".borderradiusorder2 { border-top-left-radius: 9px; border-radius: 4px; }" & ASCII.LF &
       ".pressed-pseudo { background-color: rgb(11, 22, 33); }" & ASCII.LF &
       ".pressed-pseudo:active { background-color: rgb(44, 55, 66); }" & ASCII.LF &
       ".insets { position: absolute; top: 10px; right: 20%; bottom: 5dp; left: 3dip; }" & ASCII.LF &
       ".insetauto { top: auto; left: 8px; }" & ASCII.LF &
       ".insetone { inset: 4px; }" & ASCII.LF &
       ".insetthree { inset: 1px auto 3%; }" & ASCII.LF &
       ".insetorder { inset: 0; left: 7px; }" & ASCII.LF &
       ".insetbad { top: 2px; inset: 1px 2px 3px 4px 5px; }" & ASCII.LF &
       ".textpart::text { color: rgb(100, 200, 50); font-size: 18px; }" & ASCII.LF &
       ".gradbot  { background-image: linear-gradient(to bottom, #fff, #000); }" & ASCII.LF &
       ".gradright { background-image: linear-gradient(to right, rgb(255,0,0), rgb(0,0,255)); }" & ASCII.LF &
       ".grad45   { background-image: linear-gradient(45deg, red, blue); }" & ASCII.LF &
       ".graddef  { background-image: linear-gradient(red, blue); }" & ASCII.LF &
       ".grad3    { background-image: linear-gradient(to bottom, red 0%, green 50%, blue 100%); }" & ASCII.LF &
       ".gradbad  { background-image: linear-gradient(to bottom, red); }" & ASCII.LF;

   --  ===== Custom Properties (@property, :root, var()) =====
   --  Placed in a nested procedure so its large Part_Style_Array/Resolved_Style
   --  locals live in a separate frame instead of the main procedure frame.
   --  A value outside a property's range is a value the sheet does not
   --  get to impose. CSS drops the declaration where the range is the
   --  property's own grammar, and clamps where the property is defined
   --  over a wider domain; neither reaches the caller as an error.
   procedure Test_Out_Of_Range_Values is
   begin
      --  Negative flex factors are invalid, so the declarations go and
      --  the initial values stand.
      declare
         Bad_Sheet : Adi.CSS_Parser.Stylesheet;
         Bad_OK    : Boolean;
         Bad_CSS   : constant String :=
           ".negflex { flex-grow: -1; flex-shrink: -2; color: red; }"
           & ".bystander { color: blue; }";
      begin
         Adi.CSS_Parser.Load_String (Bad_Sheet, Bad_CSS, Bad_OK);
         Test_Support.Assert (Bad_OK, "a negative flex factor should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Bad_Sheet, "negflex");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
            B : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Bad_Sheet, "bystander");
            BR : constant Resolved_Style :=
              Compute_Resolved (B (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert
              (R.Flex_Grow = Default_Flex_Grow,
               "flex-grow: -1 should be dropped, leaving the initial value");
            Test_Support.Assert
              (R.Flex_Shrink = Default_Flex_Shrink,
               "flex-shrink: -2 should be dropped, leaving the initial value");
            Test_Support.Assert
              (R.Color = (Kind => Named, Name => Red),
               "the declaration beside it should survive");
            Test_Support.Assert
              (BR.Color = (Kind => Named, Name => Blue),
               "and so should every other rule in the sheet");
         end;
      end;

      --  Opacity is defined over every number and clamped to the range.
      declare
         Bad_Sheet : Adi.CSS_Parser.Stylesheet;
         Bad_OK    : Boolean;
         Bad_CSS   : constant String :=
           ".over { opacity: 2; } .under { opacity: -0.5; }";

         function Opacity_Of (Class : String) return Float is
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Bad_Sheet, Class);
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            return Float (R.Opacity);
         end Opacity_Of;
      begin
         Adi.CSS_Parser.Load_String (Bad_Sheet, Bad_CSS, Bad_OK);
         Test_Support.Assert (Bad_OK, "an out-of-range opacity should parse");
         Test_Support.Assert
           (Nearly_Equal (Opacity_Of ("over"), 1.0),
            "opacity: 2 should clamp to 1");
         Test_Support.Assert
           (Nearly_Equal (Opacity_Of ("under"), 0.0),
            "opacity: -0.5 should clamp to 0");
      end;
   end Test_Out_Of_Range_Values;

   --  No one declaration may cost the sheet. Parse_Rules guards the whole
   --  parse in a single handler, so a value that overflows the type behind
   --  its property takes every other rule in the file down with it -- and
   --  the author is told only that the stylesheet failed to load.
   procedure Test_No_Declaration_Rejects_The_Sheet is
      type Case_Access is access constant String;
      Cases : constant array (Positive range <>) of Case_Access :=
        [new String'(".x { flex-grow: -1; }"),
         new String'(".x { flex-shrink: -1; }"),
         new String'(".x { opacity: 2; }"),
         new String'(".x { opacity: -1; }"),
         new String'(".x { color: rgb(300, 0, 0); }"),
         new String'(".x { color: rgb(-5, 0, 0); }"),
         new String'(".x { color: rgba(0, 0, 0, 3); }"),
         new String'(".x { z-index: 99999999999; }"),
         new String'(".x { font-weight: 5000; }"),
         new String'(".x { font-weight: -100; }"),
         new String'(".x { order: -2; }"),
         new String'(".x { width: -50px; }"),
         new String'(".x { line-height: -2; }"),
         new String'(".x { font-size: -10px; }"),
         new String'(".x { border-width: -3px; }"),
         new String'(".x { flex-basis: -20px; }"),
         new String'(".x { grid-template-columns: repeat(-1, 1fr); }"),
         new String'(".x { transition-duration: -1s; }")];
   begin
      for C of Cases loop
         declare
            Sheet_N : Adi.CSS_Parser.Stylesheet;
            OK_N    : Boolean;
         begin
            Adi.CSS_Parser.Load_String (Sheet_N, C.all, OK_N);
            Test_Support.Assert
              (OK_N, "should not reject the sheet: " & C.all);
         end;
      end loop;
   end Test_No_Declaration_Rejects_The_Sheet;

   --  What @supports asks of the parser: whether a document's rule keeps
   --  a declaration.
   procedure Test_Accepts is
      function A (Name, Value : String) return Boolean renames Adi.CSS_Parser.Accepts;
   begin
      Put_Line ("Test: Accepts");
      Test_Support.Assert (A ("display", "grid") and then A ("DISPLAY", " Flex "),
                           "a value the parser reads");
      Test_Support.Assert (not A ("display", "frobnicate"), "not one it does not");
      Test_Support.Assert (not A ("frobnicate", "1") and then not A ("", "1"),
                           "nor a property outside its table");
      Test_Support.Assert (A ("float", "left") and then A ("content", """x"""),
                           "a document's properties, which a widget sheet refuses");
      Test_Support.Assert (A ("color", "inherit") and then A ("display", "unset")
                           and then A ("width", "initial"),
                           "the CSS-wide keywords the parser takes");
      Test_Support.Assert (not A ("display", "inherit"),
                           "not one it refuses: inherit beyond a widget's parts");
      Test_Support.Assert (not A ("width", "revert") and then not A ("color", "revert-layer"),
                           "revert and revert-layer, which it does not implement");
      declare
         package PT renames Adi.CSS_Parser.Testing;
         use type PT.Count;
         Unsupported : constant PT.Count := PT.Unsupported_Count;
         Invalid     : constant PT.Count := PT.Invalid_Value_Count;
         Unused      : constant Boolean :=
           A ("frobnicate", "1") or else A ("display", "frobnicate") or else A ("display", "inherit");
         pragma Unreferenced (Unused);
      begin
         Test_Support.Assert
           (PT.Unsupported_Count = Unsupported and then PT.Invalid_Value_Count = Invalid,
            "a probe counts nothing");
      end;
      Test_Support.Assert (A ("color", "var(--x)"), "a value naming a var()");
      Test_Support.Assert (A ("--x", "anything") and then A ("--x", ""),
                           "a custom property");
      Test_Support.Assert (not A ("width", ""), "an empty value");
      Test_Support.Assert (not A ("width", [1 .. 10_000 => '9'] & "px"),
                           "nor a number too long to read");
   end Test_Accepts;

   --  A document reads text-decoration's shorthand and four longhands; a
   --  widget, its lines.
   procedure Test_Text_Decoration is
      function A (Value : String) return Boolean is
        (Adi.CSS_Parser.Accepts ("text-decoration", Value));

      --  A widget sheet's.
      function Line (Value : String) return Text_Decoration_Value is
         Sheet  : Adi.CSS_Parser.Stylesheet;
         Loaded : Boolean;
      begin
         Adi.CSS_Parser.Load_String (Sheet, ".x { text-decoration: " & Value & "; }", Loaded);
         return R : constant Text_Decoration_Value :=
           Resolve (Slots_Of (Definition (Adi.CSS_Parser.Styles_For_Class
                                            (Sheet, "x") (Main_Part).Style).Base)).Text_Decoration
         do
            Adi.CSS_Parser.Destroy (Sheet);
         end return;
      end Line;
   begin
      Put_Line ("Test: text-decoration");
      Test_Support.Assert
        (A ("underline dotted") and then A ("rgb(1, 2, 3) WAVY 2px overline underline")
         and then A ("red") and then A ("none solid") and then A ("from-font blink")
         and then A ("inherit") and then A ("initial") and then A ("unset"),
         "a document's shorthand, in any order");
      Test_Support.Assert
        (not A ("underline underline") and then not A ("none underline")
         and then not A ("dotted wavy") and then not A ("red blue") and then not A ("1px auto")
         and then not A ("underline inherit") and then not A ("frobnicate"),
         "and what it does not take");
      Test_Support.Assert
        (Adi.CSS_Parser.Accepts ("text-decoration-line", "line-through underline")
         and then Adi.CSS_Parser.Accepts ("text-decoration-color", "currentcolor")
         and then Adi.CSS_Parser.Accepts ("text-decoration-style", "double")
         and then Adi.CSS_Parser.Accepts ("text-decoration-thickness", "10%")
         and then not Adi.CSS_Parser.Accepts ("text-decoration-line", "red")
         and then not Adi.CSS_Parser.Accepts ("text-decoration-color", "underline")
         and then not Adi.CSS_Parser.Accepts ("text-decoration-style", "solid double")
         and then not Adi.CSS_Parser.Accepts ("text-decoration-thickness", "thick"),
         "each longhand takes its own");
      Test_Support.Assert
        (Line ("line-through underline") = Decoration_Underline_Line_Through
         and then Draws (Decoration_Underline_Line_Through, Decoration_Underline)
         and then not Draws (Decoration_Underline_Line_Through, Decoration_Overline)
         and then not Draws (Inherit_Decoration, Decoration_Underline)
         and then Line ("underline dotted") = Decoration_None,
         "a widget's is its lines, and one that names more is dropped");
   end Test_Text_Decoration;

   procedure Test_Var_Resolution is
   begin
      --  @property default with var() reference
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           "@property --primary { initial-value: red; } "
           & ".btn { color: var(--primary); }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, "@property+var() CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "btn");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Color = (Kind => Named, Name => Red),
                    "var(--primary) should resolve to red from @property default");
         end;
      end;

      --  :root overrides @property default
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           "@property --c { initial-value: red; } "
           & ":root { --c: blue; } "
           & ".x { color: var(--c); }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, ":root override CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Color = (Kind => Named, Name => Blue),
                    "var(--c) should resolve to blue from :root override");
         end;
      end;

      --  var() with fallback when variable is missing
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ".x { color: var(--missing, green); }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, "var() fallback CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Color = (Kind => Named, Name => Green),
                    "var(--missing, green) should use fallback green");
         end;
      end;

      --  Multiple var() in one value
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ":root { --x: 4px; --y: 8px; } "
           & ".x { padding: var(--x) var(--y); }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, "multiple var() CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Padding.Kind = Axis,
                    "padding from two var() should be Axis kind");
            Test_Support.Assert (R.Padding.Vertical.Amount = 4.0
                    and then R.Padding.Vertical.Unit = Px,
                    "padding vertical from var(--x) should be 4px");
            Test_Support.Assert (R.Padding.Horizontal.Amount = 8.0
                    and then R.Padding.Horizontal.Unit = Px,
                    "padding horizontal from var(--y) should be 8px");
         end;
      end;

      --  :root block should not leak as a parsed rule
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ":root { --c: red; } .x { color: var(--c); }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, ":root no-leak CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Color = (Kind => Named, Name => Red),
                    ":root var should resolve and .x should get color red");
         end;
      end;

      --  Runtime access to :root metadata and resolved custom properties
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ":root { color: red; font-size: 20dp; --accent: blue; } "
           & ".x { color: var(--accent); }";
         Meta      : Adi.CSS_Parser.Stylesheet_Metadata;
         Saved_Root : constant Pixel_Type := Get_Active_Root_Font_Size;
      begin
         Set_Active_Root_Font_Size (37.0);
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, ":root metadata CSS should parse");
         Test_Support.Assert (Adi.CSS_Parser.Has_Custom_Property (Var_Sheet, "--accent"),
                 "Has_Custom_Property should report :root custom property");
         Test_Support.Assert (Adi.CSS_Parser.Get_Custom_Property (Var_Sheet, "--accent") = "blue",
                 "Get_Custom_Property should return resolved value");

         Meta := Adi.CSS_Parser.Get_Metadata (Var_Sheet);
         Test_Support.Assert (Meta.Has_Root_Style,
                 "Get_Metadata should report :root style presence");
         Test_Support.Assert (Meta.Has_Root_Font_Size,
                 "Get_Metadata should report :root font-size");
         Test_Support.Assert (Meta.Root_Font_Size.Unit = Dip
                 and then Nearly_Equal (Meta.Root_Font_Size.Amount, 20.0),
                 "Get_Metadata should store :root font-size");

         declare
            Root_Resolved : constant Resolved_Style :=
              Compute_Resolved
                (Meta.Root_Styles (Main_Part).Style,
                 No_States,
                 No_States);
         begin
            Test_Support.Assert (Root_Resolved.Color = (Kind => Named, Name => Red),
                    "Get_Metadata should keep :root style properties");
         end;
         Test_Support.Assert (Get_Active_Root_Font_Size = 37.0,
                 "Load_String should not mutate active root font size");
         Set_Active_Root_Font_Size (Saved_Root);
      end;

      --  Non-root custom property should be stripped
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ".x { --local: red; color: blue; }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, "non-root custom prop CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Color = (Kind => Named, Name => Blue),
                    "non-root custom prop stripped, color should be blue");
         end;
      end;

      --  Unresolved var() with no fallback should parse and not crash
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ".x { color: var(--undefined); background-color: green; }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, "unresolved var() CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Color = (Kind => Named, Name => Green),
                    "unresolved var() should not prevent other properties");
         end;
      end;

      --  Recursive var() resolution (--a references --b)
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ":root { --a: var(--b); --b: green; } "
           & ".x { color: var(--a); }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, "recursive var() CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Color = (Kind => Named, Name => Green),
                    "var(--a) -> var(--b) -> green should resolve to green");
         end;
      end;

      --  Nested var() in fallback
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ":root { --b: blue; } "
           & ".x { color: var(--a, var(--b)); }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, "nested var() fallback CSS should parse");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Color = (Kind => Named, Name => Blue),
                    "var(--a, var(--b)) should fallback to blue");
         end;
      end;

      --  Cyclic var() should not crash
      declare
         Var_Sheet : Adi.CSS_Parser.Stylesheet;
         Var_OK    : Boolean;
         Var_CSS   : constant String :=
           ":root { --a: var(--b); --b: var(--a); } "
           & ".x { color: var(--a); background-color: red; }";
      begin
         Adi.CSS_Parser.Load_String (Var_Sheet, Var_CSS, Var_OK);
         Test_Support.Assert (Var_OK, "cyclic var() CSS should parse without crash");
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Var_Sheet, "x");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Color = (Kind => Named, Name => Red),
                    "non-cyclic property should still resolve");
         end;
      end;
   end Test_Var_Resolution;

   -----------------------------------------------------------------
   --  Font-family tests (require SDL_ttf initialization)
   --  Nested procedure to keep Part_Style_Array locals off the main frame.
   -----------------------------------------------------------------
   procedure Test_Font_Family is
      use Adi.SDL;
      Sdl_OK : C_bool;
      Ttf_OK : C_bool;
      SDL_Ready : Boolean := False;
   begin
      Put_Line ("");
      Put_Line ("Font-family tests:");

      Sdl_OK := SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS);
      if Boolean (Sdl_OK) then
         Ttf_OK := Adi.SDL.TTF.TTF_Init;
         SDL_Ready := Boolean (Ttf_OK);
      end if;

      if not SDL_Ready then
         Put_Line ("  [SKIP] SDL/TTF init failed - skipping font-family tests");
      else
         --  Load three variants of Open Sans
         declare
            H1 : constant Font_Handle :=
              Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf");
            H2 : constant Font_Handle :=
              Adi.Font.Load ("vendor/open-sans/static/OpenSans-Bold.ttf");
            H3 : constant Font_Handle :=
              Adi.Font.Load ("vendor/open-sans/static/OpenSans-Italic.ttf");
         begin
            Test_Support.Assert (H1 /= Null_Font,
                    "Load Regular should return valid handle");
            Test_Support.Assert (H2 = H1,
                    "Load Bold should return same handle (same family)");
            Test_Support.Assert (H3 = H1,
                    "Load Italic should return same handle (same family)");

            --  Lookup by name
            Test_Support.Assert (Adi.Font.Lookup ("Open Sans") = H1,
                    "Lookup 'Open Sans' should find handle");
            Test_Support.Assert (Adi.Font.Lookup ("open sans") = H1,
                    "Lookup case-insensitive should find handle");
            Test_Support.Assert (Adi.Font.Lookup ("Unknown Font") = Null_Font,
                    "Lookup unknown should return Null_Font");

            Adi.Font.Register_Name ("My Alias", H1);
            Test_Support.Assert (Adi.Font.Lookup ("my alias") = H1,
                    "Register_Name + Lookup should work");
         end;

         --  Load with explicit name override
         declare
            H4 : constant Font_Handle :=
              Adi.Font.Load ("vendor/open-sans/static/OpenSans-Medium.ttf",
                             "Custom Name");
         begin
            Test_Support.Assert (H4 /= Null_Font,
                    "Load with Name should return valid handle");
            Test_Support.Assert (Adi.Font.Lookup ("custom name") = H4,
                    "Load(Path,Name) should register under provided name");
         end;

         --  CSS font-family parsing and resolution
         declare
            CSS2 : constant String :=
              ".fontfam { font-family: ""Open Sans""; }" & ASCII.LF &
              ".fontfam_fallback { font-family: ""Unknown"", ""Open Sans""; }" & ASCII.LF &
              ".fontfam_unknown { font-family: ""NoSuchFont""; }" & ASCII.LF &
              ".fontfam_case { font-family: ""open sans""; }" & ASCII.LF;
            Sheet2 : Adi.CSS_Parser.Stylesheet;
            OK2    : Boolean := False;
         begin
            Adi.CSS_Parser.Load_String (Sheet2, CSS2, OK2);
            Test_Support.Assert (OK2, "font-family CSS should parse");

            if OK2 then
               declare
                  FF_Styles : constant Part_Style_Array :=
                    Adi.CSS_Parser.Styles_For_Class (Sheet2, "fontfam");
                  FF_R : constant Resolved_Style :=
                    Compute_Resolved (FF_Styles (Main_Part).Style,
                                      No_States, No_States);
                  Expected : constant Font_Handle := Adi.Font.Lookup ("Open Sans");
               begin
                  Test_Support.Assert (FF_R.Font_Family = Expected,
                          "font-family: 'Open Sans' should resolve to correct handle");
               end;

               declare
                  FB_Styles : constant Part_Style_Array :=
                    Adi.CSS_Parser.Styles_For_Class (Sheet2, "fontfam_fallback");
                  FB_R : constant Resolved_Style :=
                    Compute_Resolved (FB_Styles (Main_Part).Style,
                                      No_States, No_States);
                  Expected : constant Font_Handle := Adi.Font.Lookup ("Open Sans");
               begin
                  Test_Support.Assert (FB_R.Font_Family = Expected,
                          "font-family comma fallback should resolve to Open Sans");
               end;

               declare
                  UK_Styles : constant Part_Style_Array :=
                    Adi.CSS_Parser.Styles_For_Class (Sheet2, "fontfam_unknown");
                  UK_R : constant Resolved_Style :=
                    Compute_Resolved (UK_Styles (Main_Part).Style,
                                      No_States, No_States);
               begin
                  Test_Support.Assert (UK_R.Font_Family = Null_Font,
                          "font-family unknown should resolve to Null_Font");
               end;

               declare
                  CI_Styles : constant Part_Style_Array :=
                    Adi.CSS_Parser.Styles_For_Class (Sheet2, "fontfam_case");
                  CI_R : constant Resolved_Style :=
                    Compute_Resolved (CI_Styles (Main_Part).Style,
                                      No_States, No_States);
                  Expected : constant Font_Handle := Adi.Font.Lookup ("Open Sans");
               begin
                  Test_Support.Assert (CI_R.Font_Family = Expected,
                          "font-family case-insensitive should resolve correctly");
               end;
            end if;
         end;

         --  By_Handle path: existing Set(Font_Handle) should still work
         declare
            H : constant Font_Handle := Adi.Font.Lookup ("Open Sans");
            Rules : constant Style_Rules :=
              (Font_Family => Set (H), others => <>);
            R     : constant Resolved_Style := Resolve (Rules);
         begin
            Test_Support.Assert (R.Font_Family = H,
                    "Set(Font_Handle) should resolve to same handle");
         end;

         --  Find: already-loaded font returns cached handle (no scan needed)
         declare
            H : constant Font_Handle := Adi.Font.Find ("Open Sans");
            Expected : constant Font_Handle := Adi.Font.Lookup ("Open Sans");
         begin
            Test_Support.Assert (H = Expected,
                    "Find for already-loaded font should return cached handle");
         end;

         --  Find: unknown font returns Null_Font
         Test_Support.Assert (Adi.Font.Find ("ZZZNoSuchFont999") = Null_Font,
                 "Find for non-existent font should return Null_Font");

         --  Find: negative cache prevents repeated scans (second call fast)
         Test_Support.Assert (Adi.Font.Find ("ZZZNoSuchFont999") = Null_Font,
                 "Find for cached miss should return Null_Font without rescan");

         --  Enable_System_Font_Search: CSS should resolve system fonts
         Adi.Font.Enable_System_Font_Search;

         declare
            CSS3 : constant String :=
              ".sysfont { font-family: ""Open Sans""; }" & ASCII.LF &
              ".sysfont_miss { font-family: ""ZZZNoSuchFont999""; }" & ASCII.LF;
            Sheet3 : Adi.CSS_Parser.Stylesheet;
            OK3    : Boolean := False;
         begin
            Adi.CSS_Parser.Load_String (Sheet3, CSS3, OK3);
            Test_Support.Assert (OK3, "system font CSS should parse");

            if OK3 then
               --  Already-loaded font still resolves via Find
               declare
                  S : constant Part_Style_Array :=
                    Adi.CSS_Parser.Styles_For_Class (Sheet3, "sysfont");
                  R : constant Resolved_Style :=
                    Compute_Resolved (S (Main_Part).Style, No_States, No_States);
                  Expected : constant Font_Handle :=
                    Adi.Font.Lookup ("Open Sans");
               begin
                  Test_Support.Assert (R.Font_Family = Expected,
                          "Enable_System_Font_Search: loaded font resolves via CSS");
               end;

               --  Unknown font still returns default (negative cache hit)
               declare
                  S : constant Part_Style_Array :=
                    Adi.CSS_Parser.Styles_For_Class (Sheet3, "sysfont_miss");
                  R : constant Resolved_Style :=
                    Compute_Resolved (S (Main_Part).Style, No_States, No_States);
               begin
                  Test_Support.Assert (R.Font_Family = Null_Font,
                          "Enable_System_Font_Search: cached miss returns Null_Font");
               end;
            end if;
         end;
      end if;
   end Test_Font_Family;

   --  -----------------------------------------------------------------------
   --  Linear gradient parsing
   --  Nested procedure to keep Part_Style_Array locals off the main frame.
   --  -----------------------------------------------------------------------
   procedure Test_Gradients is
      Grad_Sheet : Adi.CSS_Parser.Stylesheet;
      Grad_OK    : Boolean := False;
      Grad_CSS   : constant String :=
         ".gradbot   { background-image: linear-gradient(to bottom, #fff, #000); }" & ASCII.LF &
         ".gradright  { background-image: linear-gradient(to right, rgb(255,0,0), rgb(0,0,255)); }" & ASCII.LF &
         ".grad45    { background-image: linear-gradient(45deg, red, blue); }" & ASCII.LF &
         ".graddef   { background-image: linear-gradient(red, blue); }" & ASCII.LF &
         ".grad3     { background-image: linear-gradient(to bottom, red 0%, green 50%, blue 100%); }" & ASCII.LF &
         ".gradbad   { background-image: linear-gradient(to bottom, red); }" & ASCII.LF &
         ".gradbogus { background-image: linear-gradient(red, bogus, blue); }" & ASCII.LF &
         ".grad1turn  { background-image: linear-gradient(1turn, red, blue); }" & ASCII.LF &
         ".grad_rad   { background-image: linear-gradient(1.5708rad, red, blue); }" & ASCII.LF &
         ".grad100g   { background-image: linear-gradient(100grad, red, blue); }" & ASCII.LF &
         ".grad200g   { background-image: linear-gradient(200grad, red, blue); }" & ASCII.LF &
         --  Multi-line gradient values (as produced by CSS autoformatters)
         ".gradml_dir { background-image: linear-gradient(" & ASCII.LF &
         "    to right," & ASCII.LF &
         "    rgb(245, 158, 11)," & ASCII.LF &
         "    rgb(239, 68, 68)" & ASCII.LF &
         "); }" & ASCII.LF &
         ".gradml_deg { background-image: linear-gradient(" & ASCII.LF &
         "    45deg," & ASCII.LF &
         "    red," & ASCII.LF &
         "    blue" & ASCII.LF &
         "); }" & ASCII.LF &
         ".gradml_def { background-image: linear-gradient(" & ASCII.LF &
         "    red," & ASCII.LF &
         "    blue" & ASCII.LF &
         "); }" & ASCII.LF;
   begin
      Adi.CSS_Parser.Load_String (Grad_Sheet, Grad_CSS, Grad_OK);
      Test_Support.Assert (Grad_OK, "gradient CSS should parse without errors");

      if Grad_OK then
         --  to bottom → angle 180
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "gradbot");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "to bottom: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 180.0),
                    "to bottom: angle = 180.0");
            Test_Support.Assert (Gradient_Of (R.Background_Image.Gradient).Stop_Count = 2,
                    "to bottom: 2 stops");
         end;

         --  to right → angle 90, inner commas in rgb() handled
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "gradright");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "to right: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 90.0),
                    "to right: angle = 90.0");
            Test_Support.Assert (Gradient_Of (R.Background_Image.Gradient).Stop_Count = 2,
                    "to right: 2 stops");
         end;

         --  45deg
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "grad45");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "45deg: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 45.0),
                    "45deg: angle = 45.0");
         end;

         --  No direction token → default angle 180
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "graddef");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "default angle: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 180.0),
                    "default angle: angle = 180.0");
         end;

         --  3-stop with explicit positions
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "grad3");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
            G : Linear_Gradient_Value renames Gradient_Of (R.Background_Image.Gradient).all;
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "3-stop: kind = Linear_Gradient_Image");
            Test_Support.Assert (G.Stop_Count = 3, "3-stop: 3 stops");
            Test_Support.Assert (G.Stops (1).Has_Pos
                    and then Nearly_Equal (G.Stops (1).Position, 0.0),
                    "3-stop: stop 1 position = 0.0");
            Test_Support.Assert (G.Stops (2).Has_Pos
                    and then Nearly_Equal (G.Stops (2).Position, 0.5),
                    "3-stop: stop 2 position = 0.5");
            Test_Support.Assert (G.Stops (3).Has_Pos
                    and then Nearly_Equal (G.Stops (3).Position, 1.0),
                    "3-stop: stop 3 position = 1.0");
         end;

         --  Too few stops → stays No_Image (no gradient)
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "gradbad");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = No_Image,
                    "too-few-stops: stays No_Image");
         end;

         --  Malformed middle stop → whole gradient rejected, stays No_Image
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "gradbogus");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = No_Image,
                    "malformed-stop: whole gradient rejected, stays No_Image");
         end;

         --  1turn → angle 360
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "grad1turn");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "1turn: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 360.0),
                    "1turn: angle = 360.0");
            Test_Support.Assert (Gradient_Of (R.Background_Image.Gradient).Stop_Count = 2,
                    "1turn: 2 stops");
         end;

         --  1.5708rad ≈ 90° (π/2)
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "grad_rad");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "1.5708rad: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 90.0,
                                  Eps => 0.01),
                    "1.5708rad: angle ~= 90.0");
         end;

         --  100grad = 90°
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "grad100g");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "100grad: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 90.0),
                    "100grad: angle = 90.0");
         end;

         --  200grad = 180°; must not mis-parse the "grad" suffix as "rad".
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "grad200g");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "200grad: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 180.0),
                    "200grad: angle = 180.0 (not mis-parsed as rad)");
         end;

         --  Multi-line: direction keyword on its own line
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "gradml_dir");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "multiline to right: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 90.0),
                    "multiline to right: angle = 90.0");
            Test_Support.Assert (Gradient_Of (R.Background_Image.Gradient).Stop_Count = 2,
                    "multiline to right: 2 stops");
         end;

         --  Multi-line: deg angle on its own line
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "gradml_deg");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "multiline 45deg: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 45.0),
                    "multiline 45deg: angle = 45.0");
         end;

         --  Multi-line: no direction token (implicit default)
         declare
            S : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Grad_Sheet, "gradml_def");
            R : constant Resolved_Style :=
              Compute_Resolved (S (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert (R.Background_Image.Kind = Linear_Gradient_Image,
                    "multiline default: kind = Linear_Gradient_Image");
            Test_Support.Assert (Nearly_Equal (Gradient_Of (R.Background_Image.Gradient).Angle, 180.0),
                    "multiline default: angle = 180.0");
            Test_Support.Assert (Gradient_Of (R.Background_Image.Gradient).Stop_Count = 2,
                    "multiline default: 2 stops");
         end;
      end if;
   end Test_Gradients;

   procedure Test_Card is
      Styles      : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "card");
      Main_Normal : constant Resolved_Style :=
        Compute_Resolved (Styles (Main_Part).Style, No_States, No_States);
      Main_Hover  : constant Resolved_Style := Compute_Resolved (
         Styles (Main_Part).Style,
         [No_States with delta State_Hovered => True],
         No_States);
      Main_Focus  : constant Resolved_Style := Compute_Resolved (
         Styles (Main_Part).Style,
         [No_States with delta State_Focused => True],
         No_States);
      Main_Selected : constant Resolved_Style := Compute_Resolved (
         Styles (Main_Part).Style,
         [No_States with delta State_Selected => True],
         No_States);
      Main_Disabled : constant Resolved_Style := Compute_Resolved (
         Styles (Main_Part).Style,
         [No_States with delta State_Disabled => True],
         No_States);
      Label_Base : constant Resolved_Style :=
        Compute_Resolved (Styles (Label_Part).Style, No_States, No_States);
      Label_Part_Hover : constant Resolved_Style := Compute_Resolved (
         Styles (Label_Part).Style,
         No_States,
         [No_States with delta State_Hovered => True]);
      Label_Part_Press : constant Resolved_Style := Compute_Resolved (
         Styles (Label_Part).Style,
         No_States,
         [No_States with delta State_Pressed => True]);
      Label_Widget_Focus : constant Resolved_Style := Compute_Resolved (
         Styles (Label_Part).Style,
         [No_States with delta State_Focused => True],
         No_States);
      Label_Widget_Hover : constant Resolved_Style := Compute_Resolved (
         Styles (Label_Part).Style,
         [No_States with delta State_Hovered => True],
         No_States);
   begin
      Test_Support.Assert (Is_RGBA_Color (Main_Normal.Background_Color, 16, 34, 51, 0.8),
              "RGBA background-color should parse");
      Test_Support.Assert (Is_RGB_Color (Main_Normal.Color, 3, 4, 5),
              "Color should reflect :enabled override on normal state");
      Test_Support.Assert (Main_Normal.Padding.Kind = Axis
              and then Main_Normal.Padding.Vertical.Amount = 4.0
              and then Main_Normal.Padding.Horizontal.Amount = 8.0,
              "Padding 2-value shorthand should parse");
      Test_Support.Assert (Main_Normal.Margin (Top).Length.Amount = 1.0
              and then Main_Normal.Margin (Right).Length.Amount = 2.0
              and then Main_Normal.Margin (Bottom).Length.Amount = 3.0
              and then Main_Normal.Margin (Left).Length.Amount = 4.0,
              "Margin 4-value shorthand should parse");
      Test_Support.Assert (Main_Normal.Border_Width.Kind = Gap_Uniform
              and then Main_Normal.Border_Width.All_Edges.Amount = 4.0,
              "Normal state should reflect :not(:disabled) border-width override");
      Test_Support.Assert (Main_Normal.Border_Style.Kind = Gap_Uniform
              and then Main_Normal.Border_Style.All_Edges = Solid,
              "Border-style should parse");
      Test_Support.Assert (Main_Normal.Border_Color.Kind = Gap_Uniform
              and then Is_RGB_Color (Main_Normal.Border_Color.All_Edges, 68, 85, 102),
              "Border-color hex should parse");
      Test_Support.Assert (Main_Normal.Border_Radius.Kind = Per_Corner
              and then Main_Normal.Border_Radius.Corners (Top_Left).Amount = 3.0
              and then Main_Normal.Border_Radius.Corners (Top_Right).Amount = 6.0,
              "Border-radius 2-value shorthand should parse");
      Test_Support.Assert (Main_Normal.Width.Kind = Fixed and then Main_Normal.Width.Size.Amount = 120.0,
              "Width should parse fixed size");
      Test_Support.Assert (Main_Normal.Min_Height.Kind = Fixed and then Main_Normal.Min_Height.Size.Amount = 40.0,
              "Min-height should parse fixed size");
      Test_Support.Assert (Main_Normal.Font_Size.Amount = 13.0 and then Main_Normal.Font_Size.Unit = Px,
              "Font-size should parse");
      Test_Support.Assert (Main_Normal.Font_Weight = Weight_Bold,
              "Font-weight 700 should parse to Weight_Bold");
      Test_Support.Assert (Main_Normal.Font_Style = Style_Italic,
              "Font-style italic should parse");
      Test_Support.Assert (Main_Normal.Text_Align = Text_Center,
              "Text-align center should parse");
      Test_Support.Assert (Main_Normal.Text_Wrap_Mode = TWM_Nowrap,
              "Text-wrap-mode nowrap should parse");
      Test_Support.Assert (Main_Normal.Display = Flex and then Main_Normal.Position = Relative,
              "Display and position should parse");
      Test_Support.Assert (Main_Normal.Overflow_X = Overflow_Hidden
              and then Main_Normal.Overflow_Y = Overflow_Hidden,
              "Overflow hidden should parse");
      Test_Support.Assert (Nearly_Equal (Float (Main_Normal.Opacity), 0.75),
              "Opacity should parse");
      Test_Support.Assert (Main_Normal.Cursor = Cursor_Pointer,
              "Cursor pointer should parse");
      Test_Support.Assert (Main_Normal.Flex_Direction = Column
              and then Main_Normal.Justify_Content = Center
              and then Main_Normal.Align_Items = Flex_End,
              "Flex container properties should parse");
      Test_Support.Assert (Main_Normal.Gap.Kind = Gap_Separate
              and then Main_Normal.Gap.Row_Gap.Amount = 5.0
              and then Main_Normal.Gap.Column_Gap.Amount = 9.0,
              "Gap 2-value should parse to separate row/column gaps");
      Test_Support.Assert (Nearly_Equal (Float (Main_Normal.Flex_Grow), 2.0)
              and then Nearly_Equal (Float (Main_Normal.Flex_Shrink), 3.0)
              and then Main_Normal.Flex_Basis.Kind = Fixed
              and then Main_Normal.Flex_Basis.Size.Amount = 11.0
              and then Main_Normal.Order = 7,
              "Flex item properties should parse");
      Test_Support.Assert (Main_Normal.Box_Shadow.Offset_X.Amount = 2.0
              and then Main_Normal.Box_Shadow.Offset_Y.Amount = 4.0
              and then Main_Normal.Box_Shadow.Blur_Radius.Amount = 6.0
              and then Is_RGBA_Color (Main_Normal.Box_Shadow.Color, 10, 20, 30, 0.4),
              "Box-shadow should parse lengths and rgba color");
      Test_Support.Assert (Nearly_Equal (Main_Normal.Transition.Duration, 0.5)
              and then Main_Normal.Transition.Easing = Ease_In_Out
              and then Main_Normal.Transition.Properties (Prop_Background_Color)
              and then not Main_Normal.Transition.Properties (Prop_Color),
              "Transition should parse ms duration, easing, and property filter");
      Test_Support.Assert (Is_RGB_Color (Main_Hover.Background_Color, 1, 2, 3),
              "Widget hover should apply .card:hover");
      Test_Support.Assert (Nearly_Equal (Float (Main_Hover.Opacity), 0.5),
              "Widget hover should apply .card::main:hover override");
      Test_Support.Assert (Main_Disabled.Border_Width.Kind = Per_Edge
              and then Main_Disabled.Border_Width.Edges (Top).Amount = 1.0,
              "Disabled state should not match :not(:disabled) or :enabled rules");
      Test_Support.Assert (Is_Named_Color (Main_Disabled.Color, White),
              "Disabled state should keep base color when :enabled rule does not match");
      Test_Support.Assert (Main_Focus.Border_Color.Kind = Gap_Uniform
              and then Is_RGB_Color (Main_Focus.Border_Color.All_Edges, 9, 9, 9),
              "Focus state should apply .card:focus");
      Test_Support.Assert (Is_RGB_Color (Main_Selected.Background_Color, 7, 8, 9),
              "Selected state should apply .card:selected");
      Test_Support.Assert (Is_RGB_Color (Main_Normal.Color, 3, 4, 5),
              "Enabled and not-disabled rules should affect normal state");
      Test_Support.Assert (Is_RGB_Color (Label_Base.Color, 50, 60, 70),
              "Label base style should parse");
      Test_Support.Assert (Is_RGB_Color (Label_Part_Hover.Color, 220, 38, 38),
              "Label part hover should be part-scoped");
      Test_Support.Assert (Is_RGB_Color (Label_Part_Press.Color, 0, 0, 255),
              "Label part pressed should be part-scoped");
      Test_Support.Assert (Is_RGB_Color (Label_Widget_Focus.Color, 88, 77, 66),
              "Label focus pseudo should be widget-scoped");
      Test_Support.Assert (Is_RGB_Color (Label_Widget_Hover.Color, 50, 60, 70),
              "Label widget hover should keep base color (not part hover)");
   end Test_Card;

   procedure Test_Panel_Submit_Tag is
      Panel_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "panel");
      Submit_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Id (Sheet, "submit");
      Tag_Styles    : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Tag (Sheet, "button");
      Panel_Main  : constant Resolved_Style :=
        Compute_Resolved (Panel_Styles (Main_Part).Style, No_States, No_States);
      Submit_Main : constant Resolved_Style :=
        Compute_Resolved (Submit_Styles (Main_Part).Style, No_States, No_States);
      Tag_Main    : constant Resolved_Style :=
        Compute_Resolved (Tag_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Is_RGBA_Color (Panel_Main.Background_Color, 16, 34, 51, 0.8),
              "Comma selector should duplicate base styles to .panel");
      Test_Support.Assert (Is_RGB_Color (Submit_Main.Background_Color, 12, 34, 56),
              "#id selector should map to id-style lookup");
      Test_Support.Assert (Is_RGB_Color (Tag_Main.Color, 9, 8, 7),
              "Tag selector should map to tag-style lookup");
   end Test_Panel_Submit_Tag;

   procedure Test_Seconds_Sides_UL is
      Seconds_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "seconds");
      Sides_Styles   : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "sides");
      UL_Styles      : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Tag (Sheet, "ul");
      Seconds_Main : constant Resolved_Style :=
        Compute_Resolved (Seconds_Styles (Main_Part).Style, No_States, No_States);
      Sides_Main   : constant Resolved_Style :=
        Compute_Resolved (Sides_Styles (Main_Part).Style, No_States, No_States);
      UL_Main      : constant Resolved_Style :=
        Compute_Resolved (UL_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Is_Named_Color (UL_Main.Color, Red),
              "Grouped tag selector should apply base declarations");
      Test_Support.Assert (UL_Main.Padding.Kind = Gap_Uniform
              and then UL_Main.Padding.All_Sides.Amount = 2.0,
              "Repeated grouped tag selector blocks should merge declarations");
      Test_Support.Assert (Nearly_Equal (Seconds_Main.Transition.Duration, 1.25)
              and then Seconds_Main.Transition.Easing = Linear
              and then Seconds_Main.Transition.Properties (Prop_Opacity)
              and then not Seconds_Main.Transition.Properties (Prop_Background_Color),
              "Transition should parse seconds duration and linear easing");

      --  A comma-separated list cannot keep per-entry timings, since
      --  Transition_Spec holds one duration and one easing. The first entry
      --  supplies those; the properties are unioned so every listed one
      --  still animates.
      declare
         function Spec (Name : String) return Transition_Spec is
           (Compute_Resolved
              (Adi.CSS_Parser.Styles_For_Class (Sheet, Name) (Main_Part).Style,
               No_States, No_States).Transition);
         Tri    : constant Transition_Spec := Spec ("tri");
         Later  : constant Transition_Spec := Spec ("tlater");
         All_T  : constant Transition_Spec := Spec ("tall");
         Dup    : constant Transition_Spec := Spec ("tdup");
         Bare   : constant Transition_Spec := Spec ("tbare");
      begin
         Test_Support.Assert
           (Tri.Properties (Prop_Background_Color)
              and then Tri.Properties (Prop_Border_Color)
              and then Tri.Properties (Prop_Box_Shadow),
            "Three listed properties should all animate");
         Test_Support.Assert
           (not Tri.Properties (Prop_Opacity)
              and then not Tri.Properties (Prop_Padding),
            "A list should not animate properties it does not name");
         Test_Support.Assert
           (Nearly_Equal (Tri.Duration, 0.3)
              and then Tri.Easing = Ease_In_Out,
            "The first entry should supply the timing");

         Test_Support.Assert
           (Nearly_Equal (Later.Duration, 0.18)
              and then Later.Easing = Ease_Out
              and then Later.Properties (Prop_Border_Color)
              and then Later.Properties (Prop_Box_Shadow),
            "A later entry's own timing should be ignored, its property"
            & " kept");

         Test_Support.Assert
           (All_T.Properties = All_Properties
              and then Nearly_Equal (All_T.Duration, 0.3),
            "all should animate every property");

         Test_Support.Assert
           (Dup.Properties (Prop_Box_Shadow)
              and then not Dup.Properties (Prop_Color)
              and then Nearly_Equal (Dup.Duration, 0.2),
            "A repeated property should stay a single property");

         Test_Support.Assert
           (Bare.Properties = All_Properties,
            "An entry naming no property should mean every property");

         --  A timing function carries its own commas; splitting on those
         --  would read each argument as another entry and widen the set.
         declare
            Func : constant Transition_Spec := Spec ("tfunc");
         begin
            Test_Support.Assert
              (Func.Properties (Prop_Opacity)
                 and then not Func.Properties (Prop_Background_Color),
               "Commas inside a timing function should not start an entry");
         end;

         --  `background` is an accepted alias, and must stay one so a sheet
         --  resolves the same way generated as parsed.
         declare
            Alias : constant Transition_Spec := Spec ("talias");
         begin
            Test_Support.Assert
              (Alias.Properties (Prop_Border_Color)
                 and then Alias.Properties (Prop_Background_Color),
               "background should alias background-color in a list");
         end;

         --  An empty entry is a malformed list, not an entry to skip. The
         --  declaration is dropped, leaving the rule's other ones alone.
         declare
            Lead : constant Transition_Spec := Spec ("tlead");
            Gap  : constant Transition_Spec := Spec ("tgap");
         begin
            Test_Support.Assert
              (Lead.Duration = 0.0,
               "A leading comma should make the transition invalid");
            Test_Support.Assert
              (Gap.Duration = 0.0,
               "A doubled comma should make the transition invalid");
         end;
      end;
      Test_Support.Assert (Sides_Main.Padding.Kind = Per_Side
              and then Sides_Main.Padding.Sides (Top).Amount = 1.0
              and then Sides_Main.Padding.Sides (Right).Amount = 2.0
              and then Sides_Main.Padding.Sides (Bottom).Amount = 3.0
              and then Sides_Main.Padding.Sides (Left).Amount = 11.0,
              "Padding side longhands should override shorthand per side");
      Test_Support.Assert (Sides_Main.Margin (Top).Length.Amount = 9.0
              and then Sides_Main.Margin (Right).Length.Amount = 5.0
              and then Sides_Main.Margin (Bottom).Length.Amount = 5.0
              and then Sides_Main.Margin (Left).Length.Amount = 5.0,
              "Margin side longhands should override shorthand per side");
   end Test_Seconds_Sides_UL;

   procedure Test_Listprobe is
      Listprobe_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "listprobe");
      Listprobe2_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "listprobe2");
      Listprobe_Main  : constant Resolved_Style :=
        Compute_Resolved (Listprobe_Styles (Main_Part).Style, No_States, No_States);
      Listprobe2_Main : constant Resolved_Style :=
        Compute_Resolved (Listprobe2_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Listprobe_Main.List_Style_Type.Kind = List_Style_Square,
              "list-style shorthand should parse list-style-type keyword");
      Test_Support.Assert (Listprobe_Main.List_Style_Image.Kind = List_Image_URL
              and then Text_Of (Listprobe_Main.List_Style_Image.URI) = "app://marker.svg",
              "list-style shorthand should parse list-style-image url");
      Test_Support.Assert (Listprobe_Main.List_Style_Position = List_Outside,
              "list-style shorthand should parse list-style-position keyword");
      Test_Support.Assert (Listprobe2_Main.List_Style_Type.Kind = List_Style_Custom_String
              and then Text_Of (Listprobe2_Main.List_Style_Type.Marker) = "-> ",
              "list-style shorthand should parse quoted custom marker text");
   end Test_Listprobe;

   procedure Test_Listprobe_Longhands is
      Listprobe3_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "listprobe3");
      Listprobe4_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "listprobe4");
      Listprobe3_Main : constant Resolved_Style :=
        Compute_Resolved (Listprobe3_Styles (Main_Part).Style, No_States, No_States);
      Listprobe4_Main : constant Resolved_Style :=
        Compute_Resolved (Listprobe4_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Listprobe3_Main.List_Style_Type.Kind = List_Style_Disc
              and then Listprobe3_Main.List_Style_Image.Kind = List_Image_None
              and then Listprobe3_Main.List_Style_Position = List_Inside,
              "list-style longhands should parse and resolve");
      Test_Support.Assert (Listprobe4_Main.List_Style_Type.Kind = List_Style_None
              and then Listprobe4_Main.List_Style_Image.Kind = List_Image_None,
              "list-style none shorthand should disable both type and image");
   end Test_Listprobe_Longhands;

   procedure Test_Svg_Colors is
      SvgNamed_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "svgnamed");
      SvgAlias_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "svgalias");
      SvgNamed_Main : constant Resolved_Style :=
        Compute_Resolved (SvgNamed_Styles (Main_Part).Style, No_States, No_States);
      SvgAlias_Main : constant Resolved_Style :=
        Compute_Resolved (SvgAlias_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Is_Named_Color (SvgNamed_Main.Color, Cornflower_Blue),
              "SVG named colors should parse to Named_Color enum values");
      Test_Support.Assert (Is_Named_Color (SvgNamed_Main.Background_Color, Light_Goldenrod_Yellow),
              "SVG named colors should parse for background-color");
      Test_Support.Assert (SvgNamed_Main.Border_Color.Kind = Gap_Uniform
              and then Is_Named_Color (SvgNamed_Main.Border_Color.All_Edges, Dark_Slate_Gray),
              "SVG named colors should parse for border-color");
      Test_Support.Assert (Is_Named_Color (SvgAlias_Main.Color, Gray),
              "grey alias should map to Gray enum");
   end Test_Svg_Colors;

   procedure Test_Svg_Aqua_Cyan is
      SvgAqua_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "svgaqua");
      SvgCyan_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "svgcyan");
      SvgAqua_Main : constant Resolved_Style :=
        Compute_Resolved (SvgAqua_Styles (Main_Part).Style, No_States, No_States);
      SvgCyan_Main : constant Resolved_Style :=
        Compute_Resolved (SvgCyan_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Is_Named_Color (SvgAqua_Main.Color, Aqua),
              "aqua keyword should parse");
      Test_Support.Assert (Is_Named_Color (SvgCyan_Main.Color, Cyan),
              "cyan keyword should parse");
   end Test_Svg_Aqua_Cyan;

   --  pix is an Adi unit, and must not be swallowed by the px branch
   --  that shares its last two characters.
   procedure Test_Pix_Unit is
      Pix_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "pixunit");
      Pix_Main   : constant Resolved_Style :=
        Compute_Resolved (Pix_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert
        (Pix_Main.Padding.Kind = Gap_Uniform
           and then Pix_Main.Padding.All_Sides.Unit = Pix
           and then Pix_Main.Padding.All_Sides.Amount = 3.0,
         "a pix length parses as Pix, not Px");
      Test_Support.Assert
        (Pix_Main.Border_Width.All_Edges.Unit = Pix
           and then Pix_Main.Border_Width.All_Edges.Amount = 1.0,
         "1pix is the hairline border width");
      Test_Support.Assert
        (Grid_Column_Tracks (Pix_Main).Count = 2
           and then Grid_Column_Tracks (Pix_Main).Tracks (1) = Length_Track (Pix (40.0))
           and then Grid_Column_Tracks (Pix_Main).Tracks (2) = Fr_Track (1.0),
         "a pix grid track parses as its own kind");
   end Test_Pix_Unit;

   --  The viewport units (CSS Values 4 6.1.2): small, large and
   --  dynamic viewports are the viewport; vi and vb are vw and vh.
   procedure Test_Viewport_Units is
      function Main_Of (Class : String) return Resolved_Style is
        (Compute_Resolved
           (Adi.CSS_Parser.Styles_For_Class (Sheet, Class) (Main_Part).Style,
            No_States, No_States));
      V   : constant Resolved_Style := Main_Of ("vunits");
      Bad : constant Resolved_Style := Main_Of ("vbad");
      function Is_Len (S : Size_Value; Amount : Float; Unit : CSS_Unit) return Boolean is
        (S.Kind = Fixed and then S.Size.Unit = Unit and then S.Size.Amount = Amount);
      function Is_Len (S : Inset_Value; Amount : Float; Unit : CSS_Unit) return Boolean is
        (S.Kind = Fixed and then S.Length.Unit = Unit and then S.Length.Amount = Amount);
   begin
      Test_Support.Assert (Is_Len (V.Width, 28.0, Vh), "28svh is 28vh");
      Test_Support.Assert (Is_Len (V.Height, 3.0, Vw), "3dvw is 3vw");
      Test_Support.Assert (Is_Len (V.Min_Width, 5.0, Vmin), "5vmin is its own unit");
      Test_Support.Assert (Is_Len (V.Max_Width, 6.0, Vmax), "6lvmax is 6vmax");
      Test_Support.Assert (Is_Len (V.Top, 2.0, Vw), "vi is vw in horizontal writing");
      Test_Support.Assert (Is_Len (V.Bottom, 4.0, Vh), "and svb vh");
      Test_Support.Assert (Is_Len (V.Right, 7.0, Vmax), "7vmax");
      Test_Support.Assert
        (V.Left.Kind = Fixed and then V.Left.Length.Unit = Calc
           and then Adi.CSS_Calc.Image (V.Left.Length) = "calc(100vh - 1vmin)",
         "calc() reads them: " & Adi.CSS_Calc.Image (V.Left.Length));
      Test_Support.Assert
        (Is_Len (Bad.Width, 9.0, Px) and then Is_Len (Bad.Height, 9.0, Px),
         "a unit that is none of them is dropped");
   end Test_Viewport_Units;

   procedure Test_Missing_DP is
      Missing_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For (Sheet, "missing");
      DP_Styles      : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "dpunit");
      Missing_Main : constant Resolved_Style :=
        Compute_Resolved (Missing_Styles (Main_Part).Style, No_States, No_States);
      DP_Main      : constant Resolved_Style :=
        Compute_Resolved (DP_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (DP_Main.Padding.Kind = Gap_Uniform
              and then DP_Main.Padding.All_Sides.Unit = Dip
              and then DP_Main.Padding.All_Sides.Amount = 7.0,
              "dp length unit should parse as Dip");
      Test_Support.Assert (Missing_Main.Background_Color.Kind = Named
              and then Missing_Main.Background_Color.Name = Transparent,
              "Unknown class should return default/empty styles");
   end Test_Missing_DP;

   procedure Test_Outline is
      Outline_Long_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "outline-long");
      Outline_Short_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "outline-short");
      Outline_Long_Main  : constant Resolved_Style :=
        Compute_Resolved (Outline_Long_Styles (Main_Part).Style, No_States, No_States);
      Outline_Short_Main : constant Resolved_Style :=
        Compute_Resolved (Outline_Short_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Outline_Long_Main.Outline_Width.Amount = 3.0
              and then Outline_Long_Main.Outline_Width.Unit = Px,
              "outline-width longhand should parse");
      Test_Support.Assert (Outline_Long_Main.Outline_Style = Outline_Solid,
              "outline-style longhand should parse");
      Test_Support.Assert (Is_RGB_Color (Outline_Long_Main.Outline_Color, 100, 200, 50),
              "outline-color longhand should parse");
      Test_Support.Assert (Outline_Long_Main.Outline_Offset.Amount = 4.0
              and then Outline_Long_Main.Outline_Offset.Unit = Px,
              "outline-offset longhand should parse");
      Test_Support.Assert (Outline_Short_Main.Outline_Width.Amount = 2.0
              and then Outline_Short_Main.Outline_Width.Unit = Px,
              "outline shorthand should parse width");
      Test_Support.Assert (Outline_Short_Main.Outline_Style = Outline_Solid,
              "outline shorthand should parse style");
      Test_Support.Assert (Is_RGB_Color (Outline_Short_Main.Outline_Color, 208, 188, 255),
              "outline shorthand should parse rgb color");
   end Test_Outline;

   procedure Test_Outline_Offset_None is
      Outline_Offset_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "outline-offset");
      Outline_None_Styles   : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "outline-none");
      Outline_Offset_Main : constant Resolved_Style :=
        Compute_Resolved (Outline_Offset_Styles (Main_Part).Style, No_States, No_States);
      Outline_None_Main   : constant Resolved_Style :=
        Compute_Resolved (Outline_None_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Outline_Offset_Main.Outline_Width.Amount = 1.0,
              "outline shorthand width should parse for dashed test");
      Test_Support.Assert (Outline_Offset_Main.Outline_Style = Outline_Dashed,
              "outline shorthand should parse dashed style");
      Test_Support.Assert (Is_Named_Color (Outline_Offset_Main.Outline_Color, Red),
              "outline shorthand should parse named color");
      Test_Support.Assert (Outline_Offset_Main.Outline_Offset.Amount = 5.0,
              "outline-offset longhand should override after shorthand");
      Test_Support.Assert (Outline_None_Main.Outline_Style = Outline_None,
              "outline none shorthand should set style to none");
   end Test_Outline_Offset_None;

   procedure Test_Sizing is
      Sizing_Styles    : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "sizing");
      Textprops_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "textprops");
      Sizing_Main    : constant Resolved_Style :=
        Compute_Resolved (Sizing_Styles (Main_Part).Style, No_States, No_States);
      Textprops_Main : constant Resolved_Style :=
        Compute_Resolved (Textprops_Styles (Main_Part).Style, No_States, No_States);

      function Main_Of (Class : String) return Resolved_Style is
        (Compute_Resolved
           (Adi.CSS_Parser.Styles_For_Class (Sheet, Class) (Main_Part).Style,
            No_States, No_States));
   begin
      Test_Support.Assert (Main_Of ("rtl").Direction = Dir_RTL,
              "direction: rtl should parse");
      Test_Support.Assert (Main_Of ("rtl").Unicode_Bidi = Bidi_Override,
              "unicode-bidi: bidi-override should parse");
      Test_Support.Assert (Main_Of ("rtl-back").Direction = Dir_LTR,
              "a later direction: ltr wins, keywords in any case");
      Test_Support.Assert (Main_Of ("rtl-back").Unicode_Bidi = Bidi_Isolate_Override,
              "unicode-bidi: isolate-override should parse");
      Test_Support.Assert (Main_Of ("rtl-bad").Direction = Dir_LTR
                           and then Main_Of ("rtl-bad").Unicode_Bidi = Bidi_Normal,
              "direction: auto and unicode-bidi: rtl are dropped");
      Test_Support.Assert (Main_Of ("bidi-iso").Unicode_Bidi = Bidi_Isolate
                           and then Main_Of ("bidi-emb").Unicode_Bidi = Bidi_Embed
                           and then Main_Of ("bidi-plain").Unicode_Bidi = Bidi_Plaintext
                           and then Main_Of ("bidi-norm").Unicode_Bidi = Bidi_Normal,
              "unicode-bidi: isolate, embed, plaintext and normal should parse");
      Test_Support.Assert (Main_Of ("textprops").Direction = Dir_LTR,
              "direction is ltr by default");

      Test_Support.Assert (Sizing_Main.Height.Kind = Fixed and then Sizing_Main.Height.Size.Amount = 200.0,
              "height should parse");
      Test_Support.Assert (Sizing_Main.Min_Width.Kind = Fixed and then Sizing_Main.Min_Width.Size.Amount = 50.0,
              "min-width should parse");
      Test_Support.Assert (Sizing_Main.Max_Width.Kind = Fixed and then Sizing_Main.Max_Width.Size.Amount = 400.0,
              "max-width should parse");
      Test_Support.Assert (Sizing_Main.Max_Height.Kind = Fixed and then Sizing_Main.Max_Height.Size.Amount = 300.0,
              "max-height should parse");
      Test_Support.Assert (Textprops_Main.Text_Decoration = Decoration_Underline,
              "text-decoration underline should parse");
      Test_Support.Assert (Textprops_Main.White_Space = WS_Pre_Wrap,
              "white-space pre-wrap should parse");
      Test_Support.Assert (Textprops_Main.Text_Overflow = Overflow_Ellipsis,
              "text-overflow ellipsis should parse");
      Test_Support.Assert (Textprops_Main.Line_Height.Kind = LH_Number
              and then Nearly_Equal (Textprops_Main.Line_Height.Multiplier, 1.5),
              "line-height unitless multiplier should parse");
      Test_Support.Assert (Textprops_Main.Vertical_Align = VA_Middle,
              "vertical-align middle should parse");
   end Test_Sizing;

   procedure Test_Misc is
      Misc_Styles         : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "misc");
      MiscCollapse_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "misccollapse");
      Misc2_Styles        : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "misc2");
      Misc_Main         : constant Resolved_Style :=
        Compute_Resolved (Misc_Styles (Main_Part).Style, No_States, No_States);
      MiscCollapse_Main : constant Resolved_Style :=
        Compute_Resolved (MiscCollapse_Styles (Main_Part).Style, No_States, No_States);
      Misc2_Main        : constant Resolved_Style :=
        Compute_Resolved (Misc2_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Misc_Main.Visibility = Visibility_Hidden,
              "visibility hidden should parse");
      Test_Support.Assert (MiscCollapse_Main.Visibility = Visibility_Collapse,
              "visibility collapse should parse");
      Test_Support.Assert (Misc_Main.Object_Fit = Fit_Cover,
              "object-fit cover should parse");
      Test_Support.Assert (Misc_Main.Object_Position.Kind = Keyword_Pos
              and then Misc_Main.Object_Position.H_Keyword = Pos_Center
              and then Misc_Main.Object_Position.V_Keyword = Pos_Center,
              "object-position center center should parse");
      Test_Support.Assert (Misc2_Main.Object_Position.Kind = Length_Pos
              and then Misc2_Main.Object_Position.X_Offset.Amount = 10.0
              and then Misc2_Main.Object_Position.Y_Offset.Amount = 20.0,
              "object-position length pair should parse");
   end Test_Misc;

   procedure Test_Overflow is
      OverflowY_Styles    : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "overflowy");
      OverflowX_Styles    : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "overflowx");
      OverflowMix_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "overflowmix");
      OverflowMix2_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "overflowmix2");
      OverflowY_Main    : constant Resolved_Style :=
        Compute_Resolved (OverflowY_Styles (Main_Part).Style, No_States, No_States);
      OverflowX_Main    : constant Resolved_Style :=
        Compute_Resolved (OverflowX_Styles (Main_Part).Style, No_States, No_States);
      OverflowMix_Main  : constant Resolved_Style :=
        Compute_Resolved (OverflowMix_Styles (Main_Part).Style, No_States, No_States);
      OverflowMix2_Main : constant Resolved_Style :=
        Compute_Resolved (OverflowMix2_Styles (Main_Part).Style, No_States, No_States);
   begin
      --  CSS Overflow 3, 3.1: beside a scroll container, visible
      --  computes to auto.
      Test_Support.Assert (OverflowY_Main.Overflow_Y = Overflow_Auto
              and then OverflowY_Main.Overflow_X = Overflow_Auto,
              "overflow-y auto computes overflow-x visible to auto");
      Test_Support.Assert (OverflowX_Main.Overflow_X = Overflow_Hidden
              and then OverflowX_Main.Overflow_Y = Overflow_Auto,
              "overflow-x hidden computes overflow-y visible to auto");
      Test_Support.Assert (OverflowMix_Main.Overflow_X = Overflow_Hidden
              and then OverflowMix_Main.Overflow_Y = Overflow_Auto,
              "overflow shorthand + overflow-y should resolve with longhand override");
      Test_Support.Assert (OverflowMix2_Main.Overflow_X = Overflow_Hidden
              and then OverflowMix2_Main.Overflow_Y = Overflow_Hidden,
              "overflow-y + overflow shorthand should resolve with shorthand override");
   end Test_Overflow;

   --  overflow: <x> <y>?, and clip (CSS Overflow 3, 3.1).
   procedure Test_Overflow_Shorthand is
      function Main_Of (Class : String) return Resolved_Style is
        (Compute_Resolved
           (Adi.CSS_Parser.Styles_For_Class (Sheet, Class) (Main_Part).Style,
            No_States, No_States));
      procedure Expect (Class : String; X, Y : Overflow_Value; What : String) is
         S : constant Resolved_Style := Main_Of (Class);
      begin
         Test_Support.Assert (S.Overflow_X = X and then S.Overflow_Y = Y,
                              What & ": got " & S.Overflow_X'Image & " "
                              & S.Overflow_Y'Image);
      end Expect;
      function A (Name, Value : String) return Boolean renames Adi.CSS_Parser.Accepts;
   begin
      Put_Line ("Test: overflow shorthand");
      Expect ("ovftwo", Overflow_Hidden, Overflow_Auto, "two values are x, then y");
      Expect ("ovfclip", Overflow_Clip, Overflow_Clip, "clip is both axes");
      Expect ("ovfclipvis", Overflow_Clip, Overflow_Visible,
              "clip beside visible stays clip");
      Expect ("ovfclipscroll", Overflow_Hidden, Overflow_Scroll,
              "clip beside a scroll container computes to hidden");
      Expect ("ovfthree", Overflow_Hidden, Overflow_Hidden,
              "three values are invalid and dropped");
      Expect ("ovfbad", Overflow_Scroll, Overflow_Scroll,
              "an unknown keyword, or a CSS-wide one beside another, is invalid");
      Expect ("ovfinitial", Overflow_Visible, Overflow_Visible,
              "initial clears both axes");
      Expect ("ovfunset", Overflow_Visible, Overflow_Visible,
              "unset clears both axes");
      Expect ("ovflong", Overflow_Hidden, Overflow_Scroll,
              "a longhand after two values replaces its axis "
              & "(clip, beside scroll, computing to hidden)");
      --  What a document's elements compute the axes to.
      Test_Support.Assert
        (Computed_Overflow (Overflow_Visible, Overflow_Auto) = Overflow_Auto
         and then Computed_Overflow (Overflow_Clip, Overflow_Hidden) = Overflow_Hidden
         and then Computed_Overflow (Overflow_Visible, Overflow_Clip) = Overflow_Visible
         and then Computed_Overflow (Overflow_Clip, Overflow_Visible) = Overflow_Clip
         and then Computed_Overflow (Overflow_Scroll, Overflow_Visible) = Overflow_Scroll
         and then Computed_Overflow (Overflow_Hidden, Overflow_Scroll) = Overflow_Hidden,
         "beside a scroll container, visible computes to auto and clip to hidden");
      Test_Support.Assert
        (A ("overflow", "hidden auto") and then A ("overflow", "clip")
         and then A ("overflow-y", "clip") and then A ("overflow", "initial"),
         "a document's rule keeps one or two values and clip");
      Test_Support.Assert
        (not A ("overflow", "hidden auto scroll") and then not A ("overflow", "")
         and then not A ("overflow-x", "hidden auto"),
         "but not three, none, or two on a longhand");
   end Test_Overflow_Shorthand;

   procedure Test_Flex_Grid is
      Flexextra_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "flexextra");
      Gridcon_Styles   : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "gridcontainer");
      Gridmixed_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "gridmixed");
      Griditem_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "griditem");
      Gridgaps_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "gridgaps");
      Gridgapover_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "gridgapover");
      Gapcas1_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "gapcas1");
      Gapcas2_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "gapcas2");
      Gapcas3_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "gapcas3");
      Gapcas4_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "gapcas4");
      function Flow (Class : String) return Resolved_Style is
        (Compute_Resolved
           (Adi.CSS_Parser.Styles_For_Class (Sheet, Class) (Main_Part).Style,
            No_States, No_States));
      Flexextra_Main : constant Resolved_Style :=
        Compute_Resolved (Flexextra_Styles (Main_Part).Style, No_States, No_States);
      Gridcon_Main   : constant Resolved_Style :=
        Compute_Resolved (Gridcon_Styles (Main_Part).Style, No_States, No_States);
      Gridmixed_Main : constant Resolved_Style :=
        Compute_Resolved (Gridmixed_Styles (Main_Part).Style, No_States, No_States);
      Griditem_Main  : constant Resolved_Style :=
        Compute_Resolved (Griditem_Styles (Main_Part).Style, No_States, No_States);
      Gridgaps_Main  : constant Resolved_Style :=
        Compute_Resolved (Gridgaps_Styles (Main_Part).Style, No_States, No_States);
      Gridgapover_Main : constant Resolved_Style :=
        Compute_Resolved (Gridgapover_Styles (Main_Part).Style, No_States, No_States);
      Gapcas1_Main : constant Resolved_Style :=
        Compute_Resolved (Gapcas1_Styles (Main_Part).Style, No_States, No_States);
      Gapcas2_Main : constant Resolved_Style :=
        Compute_Resolved (Gapcas2_Styles (Main_Part).Style, No_States, No_States);
      Gapcas3_Main : constant Resolved_Style :=
        Compute_Resolved (Gapcas3_Styles (Main_Part).Style, No_States, No_States);
      Gapcas4_Main : constant Resolved_Style :=
        Compute_Resolved (Gapcas4_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert
        (Flow ("flowwrap").Flex_Wrap = Wrap and then Flow ("flowwrap").Flex_Direction = Row,
         "flex-flow resets the direction it leaves out");
      Test_Support.Assert
        (Flow ("flowlong").Flex_Wrap = No_Wrap
           and then Flow ("flowlong").Flex_Direction = Column_Reverse,
         "a longhand after flex-flow replaces its half alone");
      Test_Support.Assert (Flexextra_Main.Flex_Wrap = Wrap,
              "flex-wrap wrap should parse");
      Test_Support.Assert (Flexextra_Main.Align_Self = Stretch,
              "align-self stretch should parse");
      Test_Support.Assert (Flexextra_Main.Align_Content = Space_Between,
              "align-content space-between should parse");
      Test_Support.Assert (Gridcon_Main.Display = Grid,
              "display grid should parse");
      Test_Support.Assert (Gridcon_Main.Grid_Columns = 3,
              "grid-template-columns repeat(3) should parse to 3");
      Test_Support.Assert (Grid_Column_Tracks (Gridcon_Main).Count = 3,
              "grid-template-columns repeat(3,1fr) track count should be 3");
      Test_Support.Assert
        ((for all I in 1 .. 3 => Grid_Column_Tracks (Gridcon_Main).Tracks (I) = Fr_Track (1.0)),
         "grid-template-columns repeat(3,1fr) tracks should be 1fr");
      Test_Support.Assert (Gridcon_Main.Grid_Rows = 2,
              "grid-template-rows should parse track count");
      Test_Support.Assert (Gridcon_Main.Gap.Kind = Gap_Uniform
              and then Gridcon_Main.Gap.All_Gap.Amount = 10.0,
              "gap 1-value should parse to uniform gap");
      Test_Support.Assert (Grid_Column_Tracks (Gridmixed_Main).Count = 3,
              "grid-template-columns auto auto 1fr track count should be 3");
      Test_Support.Assert
        (Grid_Column_Tracks (Gridmixed_Main)
           = Track_List ([Auto_Track, Auto_Track, Fr_Track (1.0)]),
         "grid-template-columns auto auto 1fr should keep its sizes");
      Test_Support.Assert (Griditem_Main.Grid_Column = 1,
              "grid-column start should parse");
      Test_Support.Assert (Griditem_Main.Grid_Column_Span = 2,
              "grid-column span should parse from start/end shorthand");
      Test_Support.Assert (Griditem_Main.Grid_Row_Span = 2,
              "grid-row span should parse");

      --  The longhands write the two halves of one Gap value, so each has
      --  to keep what the other set.
      Test_Support.Assert (Gridgaps_Main.Gap.Kind = Gap_Separate
              and then Gridgaps_Main.Gap.Row_Gap.Amount = 4.0
              and then Gridgaps_Main.Gap.Column_Gap.Amount = 14.0,
              "row-gap and column-gap should parse into one separate gap");
      Test_Support.Assert (Gridgapover_Main.Gap.Kind = Gap_Separate
              and then Gridgapover_Main.Gap.Row_Gap.Amount = 4.0
              and then Gridgapover_Main.Gap.Column_Gap.Amount = 10.0,
              "row-gap should override only the row half of a preceding gap");

      --  The two axes are one property internally, so the cascade has to
      --  merge them per axis: a rule that names only one axis must not
      --  discard what an earlier matching rule said about the other.
      Test_Support.Assert (Get_Row_Gap (Gapcas1_Main.Gap) = 4.0
              and then Get_Column_Gap (Gapcas1_Main.Gap) = 10.0,
              "a later row-gap keeps the column gap of an earlier shorthand");
      Test_Support.Assert (Get_Row_Gap (Gapcas2_Main.Gap) = 4.0
              and then Get_Column_Gap (Gapcas2_Main.Gap) = 14.0,
              "row-gap and column-gap from separate rules combine");
      Test_Support.Assert (Get_Row_Gap (Gapcas3_Main.Gap) = 7.0
              and then Get_Column_Gap (Gapcas3_Main.Gap) = 7.0,
              "a later shorthand replaces both earlier longhands");
      Test_Support.Assert (Get_Row_Gap (Gapcas4_Main.Gap) = 10.0
              and then Get_Column_Gap (Gapcas4_Main.Gap) = 10.0,
              "a shorthand after a longhand in one rule wins on both axes");
   end Test_Flex_Grid;

   procedure Test_Shadow_Spacing is
      Shadow_Styles   : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "shadowtest");
      Pad1_Styles     : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "pad1");
      Margin3_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "margin3");
      Dispvals_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "displayvals");
      Shadow_Main   : constant Resolved_Style :=
        Compute_Resolved (Shadow_Styles (Main_Part).Style, No_States, No_States);
      Pad1_Main     : constant Resolved_Style :=
        Compute_Resolved (Pad1_Styles (Main_Part).Style, No_States, No_States);
      Margin3_Main  : constant Resolved_Style :=
        Compute_Resolved (Margin3_Styles (Main_Part).Style, No_States, No_States);
      Dispvals_Main : constant Resolved_Style :=
        Compute_Resolved (Dispvals_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Shadow_Main.Box_Shadow.Blur_Radius.Amount = 0.0
              and then Shadow_Main.Box_Shadow.Offset_X.Amount = 0.0,
              "box-shadow none should resolve to zero shadow");
      Test_Support.Assert (Pad1_Main.Padding.Kind = Gap_Uniform
              and then Pad1_Main.Padding.All_Sides.Amount = 5.0,
              "padding 1-value should parse as uniform");
      Test_Support.Assert (Margin3_Main.Margin (Top).Length.Amount = 1.0
              and then Margin3_Main.Margin (Right).Length.Amount = 2.0
              and then Margin3_Main.Margin (Bottom).Length.Amount = 3.0
              and then Margin3_Main.Margin (Left).Length.Amount = 2.0,
              "margin 3-value shorthand should parse (left = right)");
      Test_Support.Assert (Dispvals_Main.Display = Inline_Flex,
              "display inline-flex should parse");
   end Test_Shadow_Spacing;

   procedure Test_Line_Height is
      Linepx_Styles     : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "linepx");
      Linenormal_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "linenormal");
      Linepx_Main     : constant Resolved_Style :=
        Compute_Resolved (Linepx_Styles (Main_Part).Style, No_States, No_States);
      Linenormal_Main : constant Resolved_Style :=
        Compute_Resolved (Linenormal_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Linepx_Main.Line_Height.Kind = LH_Length
              and then Linepx_Main.Line_Height.Height.Amount = 20.0,
              "line-height with px unit should parse");
      Test_Support.Assert (Linenormal_Main.Line_Height.Kind = LH_Normal,
              "line-height normal should parse");
   end Test_Line_Height;

   procedure Test_Width_Basis is
      Widthauto_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "widthauto");
      Basisauto_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "basisauto");
      Basiscont_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "basiscontent");
      Widthauto_Main : constant Resolved_Style :=
        Compute_Resolved (Widthauto_Styles (Main_Part).Style, No_States, No_States);
      Basisauto_Main : constant Resolved_Style :=
        Compute_Resolved (Basisauto_Styles (Main_Part).Style, No_States, No_States);
      Basiscont_Main : constant Resolved_Style :=
        Compute_Resolved (Basiscont_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Widthauto_Main.Width.Kind = Auto,
              "width auto should parse");
      Test_Support.Assert (Basisauto_Main.Flex_Basis.Kind = Auto,
              "flex-basis auto should parse");
      Test_Support.Assert (Basiscont_Main.Flex_Basis.Kind = Content,
              "flex-basis content should parse");
   end Test_Width_Basis;

   procedure Test_Border_Longhand is
      BorderLong_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "borderlong");
      BorderSide_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "borderside");
      BorderLong_Main : constant Resolved_Style :=
        Compute_Resolved (BorderLong_Styles (Main_Part).Style, No_States, No_States);
      BorderSide_Main : constant Resolved_Style :=
        Compute_Resolved (BorderSide_Styles (Main_Part).Style, No_States, No_States);
   begin
      --  An edge of style none computes to 0 whatever its width, one
      --  with a style and no width to medium.
      Test_Support.Assert (BorderLong_Main.Border_Width.Kind = Per_Edge
              and then BorderLong_Main.Border_Width.Edges (Top).Amount = 0.0
              and then BorderLong_Main.Border_Width.Edges (Right).Amount = 0.0
              and then BorderLong_Main.Border_Width.Edges (Bottom).Amount = 3.0
              and then BorderLong_Main.Border_Width.Edges (Left).Amount = 0.0,
              "a border width computes to 0 at style none, medium with a style");
      declare
         W : constant Resolved_Style :=
           Compute_Resolved
             (Adi.CSS_Parser.Styles_For_Class (Sheet, "borderlongw") (Main_Part).Style,
              No_States, No_States);
      begin
         Test_Support.Assert (W.Border_Width.Kind = Per_Edge
                 and then W.Border_Width.Edges (Top).Amount = 2.0
                 and then W.Border_Width.Edges (Right).Amount = 3.0
                 and then W.Border_Width.Edges (Bottom).Amount = 3.0
                 and then W.Border_Width.Edges (Left).Amount = 3.0,
                 "border-*-width longhands should set only the target edge");
      end;
      Test_Support.Assert (BorderLong_Main.Border_Style.Kind = Per_Edge
              and then BorderLong_Main.Border_Style.Edges (Bottom) = Dotted
              and then BorderLong_Main.Border_Style.Edges (Top) = None_Style,
              "border-*-style longhands should set only the target edge");
      Test_Support.Assert (BorderLong_Main.Border_Color.Kind = Per_Edge
              and then Is_Named_Color (BorderLong_Main.Border_Color.Edges (Left), Red)
              and then Is_Named_Color (BorderLong_Main.Border_Color.Edges (Top), Current_Color),
              "border-*-color longhands should set only the target edge");
      Test_Support.Assert (BorderLong_Main.Border_Radius.Kind = Per_Corner
              and then BorderLong_Main.Border_Radius.Corners (Top_Left).Amount = 9.0
              and then BorderLong_Main.Border_Radius.Corners (Top_Right).Amount = 0.0,
              "border-*-radius longhands should set only the target corner");
      Test_Support.Assert (BorderSide_Main.Border_Width.Kind = Per_Edge
              and then BorderSide_Main.Border_Width.Edges (Top).Amount = 2.0
              and then BorderSide_Main.Border_Width.Edges (Right).Amount = 1.0
              and then BorderSide_Main.Border_Width.Edges (Bottom).Amount = 1.0
              and then BorderSide_Main.Border_Width.Edges (Left).Amount = 1.0,
              "border shorthand + border-top shorthand should merge width by side");
      Test_Support.Assert (BorderSide_Main.Border_Style.Kind = Per_Edge
              and then BorderSide_Main.Border_Style.Edges (Top) = Dashed
              and then BorderSide_Main.Border_Style.Edges (Right) = Solid
              and then BorderSide_Main.Border_Style.Edges (Bottom) = Solid
              and then BorderSide_Main.Border_Style.Edges (Left) = Solid,
              "border shorthand + border-top shorthand should merge style by side");
      Test_Support.Assert (BorderSide_Main.Border_Color.Kind = Per_Edge
              and then Is_Named_Color (BorderSide_Main.Border_Color.Edges (Top), Red)
              and then Is_RGB_Color (BorderSide_Main.Border_Color.Edges (Right), 51, 51, 51)
              and then Is_RGB_Color (BorderSide_Main.Border_Color.Edges (Bottom), 51, 51, 51)
              and then Is_RGB_Color (BorderSide_Main.Border_Color.Edges (Left), 51, 51, 51),
              "border shorthand + border-top shorthand should merge color by side");
   end Test_Border_Longhand;

   procedure Test_Border_Order is
      BorderOrder1_Styles       : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "borderorder1");
      BorderOrder2_Styles       : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "borderorder2");
      BorderRadiusOrder_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "borderradiusorder");
      BorderRadiusOrder2_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "borderradiusorder2");
      BorderOrder1_Main       : constant Resolved_Style :=
        Compute_Resolved (BorderOrder1_Styles (Main_Part).Style, No_States, No_States);
      BorderOrder2_Main       : constant Resolved_Style :=
        Compute_Resolved (BorderOrder2_Styles (Main_Part).Style, No_States, No_States);
      BorderRadiusOrder_Main  : constant Resolved_Style :=
        Compute_Resolved (BorderRadiusOrder_Styles (Main_Part).Style, No_States, No_States);
      BorderRadiusOrder2_Main : constant Resolved_Style :=
        Compute_Resolved (BorderRadiusOrder2_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (BorderOrder1_Main.Border_Width.Kind = Per_Edge
              and then BorderOrder1_Main.Border_Width.Edges (Top).Amount = 1.0
              and then BorderOrder1_Main.Border_Width.Edges (Right).Amount = 1.0
              and then BorderOrder1_Main.Border_Width.Edges (Bottom).Amount = 1.0
              and then BorderOrder1_Main.Border_Width.Edges (Left).Amount = 4.0,
              "border then border-left-width should keep longhand override");
      Test_Support.Assert (BorderOrder2_Main.Border_Width.Kind = Gap_Uniform
              and then BorderOrder2_Main.Border_Width.All_Edges.Amount = 1.0,
              "border-left-width then border should let shorthand override later");
      Test_Support.Assert (BorderRadiusOrder_Main.Border_Radius.Kind = Per_Corner
              and then BorderRadiusOrder_Main.Border_Radius.Corners (Top_Left).Amount = 9.0
              and then BorderRadiusOrder_Main.Border_Radius.Corners (Top_Right).Amount = 4.0
              and then BorderRadiusOrder_Main.Border_Radius.Corners (Bottom_Right).Amount = 4.0
              and then BorderRadiusOrder_Main.Border_Radius.Corners (Bottom_Left).Amount = 4.0,
              "border-radius then border-top-left-radius should keep longhand corner override");
      Test_Support.Assert (BorderRadiusOrder2_Main.Border_Radius.Kind = Gap_Uniform
              and then BorderRadiusOrder2_Main.Border_Radius.All_Corners.Amount = 4.0,
              "border-top-left-radius then border-radius should let shorthand override later");
   end Test_Border_Order;

   procedure Test_Pressed_Pseudo is
      Pressed_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "pressed-pseudo");
      Pressed_Normal : constant Resolved_Style :=
        Compute_Resolved (Pressed_Styles (Main_Part).Style, No_States, No_States);
      Pressed_Active : constant Resolved_Style := Compute_Resolved (
         Pressed_Styles (Main_Part).Style,
         [No_States with delta State_Pressed => True],
         No_States);
   begin
      Test_Support.Assert (Is_RGB_Color (Pressed_Normal.Background_Color, 11, 22, 33),
              ":active pseudo base should parse");
      Test_Support.Assert (Is_RGB_Color (Pressed_Active.Background_Color, 44, 55, 66),
              ":active pseudo should map to pressed state");
   end Test_Pressed_Pseudo;

   procedure Test_Reload is
      use Adi.Widget.Box;
      Reload_Sheet : Adi.CSS_Parser.Stylesheet;
      Reloaded     : Boolean := False;
      Reload_OK    : Boolean := False;
      Css_Path     : constant String := Adi.OS.Temp_Path ("adi_css_parser_test.css");
      Box          : Box_Handle;
      V1           : constant String :=
        ".reloadable { background-color: rgb(10, 20, 30); }" & ASCII.LF;
      V2           : constant String :=
        ".reloadable { background-color: rgb(40, 50, 60); border-width: 3px; border-style: solid; }"
        & ASCII.LF;
   begin
      Write_Text_File (Css_Path, V1);
      Adi.CSS_Parser.Load_File (Reload_Sheet, Css_Path, Reload_OK);
      Test_Support.Assert (Reload_OK, "Load_File should succeed for valid CSS file");
      Test_Support.Assert (Adi.CSS_Parser.Get_Source_Path (Reload_Sheet) = Css_Path,
              "Get_Source_Path should track file path");

      Box := Create_Handle;
      Adi.CSS_Parser.Bind_Class (Reload_Sheet, "reloadable", +Box);

      declare
         R : constant Resolved_Style := Get_Resolved_Part_Style (+Box, Main_Part);
      begin
         Test_Support.Assert (Is_RGB_Color (R.Background_Color, 10, 20, 30),
                 "Bind_Class should apply current stylesheet styles");
      end;

      delay 1.1;
      Write_Text_File (Css_Path, V2);
      Adi.CSS_Parser.Reload_If_Changed (Reload_Sheet, Reloaded, Reload_OK);
      Test_Support.Assert (Reload_OK, "Reload_If_Changed should succeed");
      Test_Support.Assert (Reloaded, "Reload_If_Changed should detect modified file");

      declare
         R : constant Resolved_Style := Get_Resolved_Part_Style (+Box, Main_Part);
      begin
         Test_Support.Assert (Is_RGB_Color (R.Background_Color, 40, 50, 60),
                 "Reload should reapply new background color to bound widget");
         Test_Support.Assert (R.Border_Width.Kind = Gap_Uniform and then R.Border_Width.All_Edges.Amount = 3.0,
                 "Reload should reapply new border width to bound widget");
      end;

      Adi.CSS_Parser.Reload_If_Changed (Reload_Sheet, Reloaded, Reload_OK);
      Test_Support.Assert (Reload_OK and then not Reloaded,
              "Reload_If_Changed should report no reload when file unchanged");
   end Test_Reload;

   procedure Test_Error_Handling is
      Bad_Sheet      : Adi.CSS_Parser.Stylesheet;
      Bad_OK         : Boolean := False;
      Dummy_Reloaded : Boolean := False;
      Dummy_Success  : Boolean := False;
   begin
      Adi.CSS_Parser.Load_String (Bad_Sheet, ".oops { color: red; ", Bad_OK);
      Test_Support.Assert (not Bad_OK, "Load_String should fail on unclosed CSS block");
      Test_Support.Assert (Adi.CSS_Parser.Get_Last_Error (Bad_Sheet) /= "",
              "Parser error text should be populated after malformed CSS");

      Adi.CSS_Parser.Load_String
        (Bad_Sheet,
         ".ok { color: rgb(1,2,3); transition: background-color nope ease; } .ok::unknown-part { color: red; } .ok { nonsense-prop: 5; }",
         Bad_OK);
      Test_Support.Assert (Bad_OK,
              "Load_String should tolerate unknown part selectors/properties when valid rules exist");
      Test_Support.Assert (Adi.CSS_Parser.Get_Last_Error (Bad_Sheet) = "",
              "Last error should be cleared after a successful parse");
      Test_Support.Assert (Adi.CSS_Parser.Has_Class (Bad_Sheet, "ok"),
              "Valid selector should still be available after mixed-validity CSS");

      declare
         OK_Styles : constant Part_Style_Array :=
           Adi.CSS_Parser.Styles_For_Class (Bad_Sheet, "ok");
         OK_Main   : constant Resolved_Style :=
           Compute_Resolved (OK_Styles (Main_Part).Style, No_States, No_States);
      begin
         Test_Support.Assert (Is_RGB_Color (OK_Main.Color, 1, 2, 3),
                 "Valid declaration should apply even when other declarations are unsupported");
         Test_Support.Assert (Nearly_Equal (OK_Main.Transition.Duration, 0.0),
                 "Invalid transition value should be ignored without affecting valid declarations");
      end;

      Adi.CSS_Parser.Load_File (Bad_Sheet, Adi.OS.Temp_Path ("this_file_should_not_exist_adi_css.css"), Bad_OK);
      Test_Support.Assert (not Bad_OK, "Load_File should fail for missing CSS file");
      Test_Support.Assert (Adi.CSS_Parser.Get_Last_Error (Bad_Sheet) /= "",
              "Load_File missing-path failure should provide error text");

      Adi.CSS_Parser.Reload_If_Changed (Bad_Sheet, Dummy_Reloaded, Dummy_Success);
      Test_Support.Assert (Dummy_Success and then not Dummy_Reloaded,
              "Reload_If_Changed should no-op when no source file was successfully loaded");
   end Test_Error_Handling;

   procedure Test_Insets is
      Inset_Styles : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "insets");
      Auto_Styles  : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "insetauto");
      Inset_Main : constant Resolved_Style :=
        Compute_Resolved (Inset_Styles (Main_Part).Style, No_States, No_States);
      Auto_Main  : constant Resolved_Style :=
        Compute_Resolved (Auto_Styles (Main_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Inset_Main.Position = Absolute,
              "Inset test: position should be absolute");
      Test_Support.Assert (Inset_Main.Top.Kind = Fixed
              and then Inset_Main.Top.Length.Amount = 10.0
              and then Inset_Main.Top.Length.Unit = Px,
              "top: 10px should parse");
      Test_Support.Assert (Inset_Main.Right.Kind = Fixed
              and then Inset_Main.Right.Length.Amount = 20.0
              and then Inset_Main.Right.Length.Unit = Pct,
              "right: 20% should parse");
      Test_Support.Assert (Inset_Main.Bottom.Kind = Fixed
              and then Inset_Main.Bottom.Length.Amount = 5.0
              and then Inset_Main.Bottom.Length.Unit = Dip,
              "bottom: 5dp should parse as Dip");
      Test_Support.Assert (Inset_Main.Left.Kind = Fixed
              and then Inset_Main.Left.Length.Amount = 3.0
              and then Inset_Main.Left.Length.Unit = Dip,
              "left: 3dip should parse as Dip");
      Test_Support.Assert (Auto_Main.Top.Kind = Auto,
              "top: auto should parse as Auto");
      Test_Support.Assert (Auto_Main.Left.Kind = Fixed
              and then Auto_Main.Left.Length.Amount = 8.0
              and then Auto_Main.Left.Length.Unit = Px,
              "left: 8px should parse when top: auto");

      --  inset: one to four values, top, right, bottom, left.
      declare
         function Main_Of (Class : String) return Resolved_Style is
           (Compute_Resolved
              (Adi.CSS_Parser.Styles_For_Class (Sheet, Class) (Main_Part).Style,
               No_States, No_States));
         One   : constant Resolved_Style := Main_Of ("insetone");
         Three : constant Resolved_Style := Main_Of ("insetthree");
         Order : constant Resolved_Style := Main_Of ("insetorder");
         Bad   : constant Resolved_Style := Main_Of ("insetbad");
         function Is_Px (V : Inset_Value; Amount : Float) return Boolean is
           (V.Kind = Fixed and then V.Length.Unit = Px
            and then V.Length.Amount = Amount);
      begin
         Test_Support.Assert
           (Is_Px (One.Top, 4.0) and then Is_Px (One.Right, 4.0)
              and then Is_Px (One.Bottom, 4.0) and then Is_Px (One.Left, 4.0),
            "inset: 4px sets all four sides");
         Test_Support.Assert
           (Is_Px (Three.Top, 1.0) and then Three.Right.Kind = Auto
              and then Three.Bottom.Kind = Fixed
              and then Three.Bottom.Length.Unit = Pct
              and then Three.Bottom.Length.Amount = 3.0
              and then Three.Left.Kind = Auto,
            "inset with three values: left takes right's");
         Test_Support.Assert
           (Is_Px (Order.Top, 0.0) and then Is_Px (Order.Left, 7.0),
            "a longhand after inset overrides its side");
         Test_Support.Assert
           (Is_Px (Bad.Top, 2.0) and then Bad.Right.Kind = Auto,
            "inset with five values is dropped whole");
      end;
   end Test_Insets;

   procedure Test_Text_Part is
      Text_Styles   : constant Part_Style_Array :=
        Adi.CSS_Parser.Styles_For_Class (Sheet, "textpart");
      Text_Resolved : constant Resolved_Style :=
        Compute_Resolved (Text_Styles (Text_Part).Style, No_States, No_States);
   begin
      Test_Support.Assert (Text_Styles (Text_Part).Enabled,
              "::text part should be enabled for .textpart");
      Test_Support.Assert (Text_Resolved.Color = (Kind => RGB, R => 100, G => 200, B => 50),
              "::text part color should parse");
      Test_Support.Assert (Text_Resolved.Font_Size.Amount = 18.0,
              "::text part font-size should parse");
   end Test_Text_Part;

   --  A property name outside the parser's table costs its declaration
   --  and is reported, which is what tools/css_to_ada.py answers with
   --  an unsupported-property diagnostic.
   procedure Test_Unsupported_Property_Is_Reported is
      use type Adi.CSS_Parser.Testing.Count;

      function Dropped (Text : String) return Adi.CSS_Parser.Testing.Count is
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String (S, Text, OK_S);
         Test_Support.Assert (OK_S, "the sheet still loads: " & Text);
         return Adi.CSS_Parser.Testing.Unsupported_Count;
      end Dropped;
   begin
      Test_Support.Assert
        (Dropped (".u { color: red; }") = 0,
         "a sheet the parser carries whole drops nothing");
      Test_Support.Assert
        (Dropped (".u { text-transform: uppercase; }") = 1,
         "a name outside the table is dropped and counted");
      Test_Support.Assert
        (Dropped (".u { -webkit-box-shadow: 0 0 2px red; }") = 1,
         "a vendor prefix is a name of its own");

      --  The :root block reaches Apply_Property through
      --  Build_Root_Metadata, which is a second call site.
      Test_Support.Assert
        (Dropped (":root { text-transform: uppercase; }") = 1,
         "a :root declaration is counted too");

      --  Both pipelines walk a selector list rule by rule, so a
      --  declaration under two selectors is reported under each.
      Test_Support.Assert
        (Dropped (".u, .v { text-transform: uppercase; }") = 2,
         "a selector list reports the declaration once per selector");

      --  Decl_Of copies a name into a fixed-width key, so it answers a
      --  longer one from its length rather than from the table.
      Test_Support.Assert
        (Dropped (".u { a-property-name-of-thirty-two: 1; }") = 1,
         "a name past the key width is counted, and raises nothing");

      --  Apply_Property lowers a name before it looks it up.
      Test_Support.Assert
        (Dropped (".u { COLOR: red; }") = 0,
         "an upper-case name the parser carries is carried");
      Test_Support.Assert
        (Dropped (".u { TEXT-TRANSFORM: uppercase; }") = 1,
         "and one it does not is still counted");

      --  Custom properties leave the declaration stream before
      --  Apply_Property sees it, which is what keeps them out of the
      --  count. This holds the preprocessing that does so.
      Test_Support.Assert
        (Dropped (".u { --brand: red; color: red; }") = 0,
         "a custom property is a value the sheet carries, not a name");
      Test_Support.Assert
        (Dropped (":root { --brand: red; }") = 0,
         "and one in :root is the same");

      declare
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Load_String
           (S, ".u { text-transform: uppercase; color: rgb(1, 2, 3); }", OK_S);
         Test_Support.Assert (OK_S, "the sheet loads");
         declare
            Styles : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (S, "u");
            R : constant Resolved_Style :=
              Compute_Resolved
                (Styles (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert
              (Is_RGB_Color (R.Color, 1, 2, 3),
               "the declarations beside a dropped one still apply");
         end;
      end;
   end Test_Unsupported_Property_Is_Reported;

   --  The cases test_css_to_ada.py puts to strip_comments, so both
   --  pipelines read the same units.
   procedure Test_Strip_Comments is
      LF : constant Character := ASCII.LF;
      CR : constant Character := ASCII.CR;

      procedure Check (CSS, Expected : String) is
         Got : constant String := Adi.CSS_Parser.Testing.Strip_Comments (CSS);
      begin
         Test_Support.Assert
           (Got = Expected,
            "strips " & CSS & " to " & Expected
            & (if Got = Expected then "" else ", not " & Got));
      end Check;

      Padded : constant String := "xurl(a/*k*/b)";
      --  The bytes a sheet holds, where a literal here is one character.
      E_Acute : constant String :=
        Character'Val (16#C3#) & Character'Val (16#A9#);
   begin
      Test_Support.Section ("comments, and the units that keep a /* inside");

      Check ("a /* c */ b", "a  b");
      Check ("/* a */ /* b */c", " c");
      Check ("/*/ still */x", "x");

      Check ("1px/**/2px", "1px 2px");
      Check ("Open/* a */Sans", "Open Sans");
      Check ("a/**//* b */c", "a c");
      Check ("a/**/\31", "a \31");
      Check (E_Acute & "/**/" & E_Acute, E_Acute & " " & E_Acute);
      Check ("a/**/url(x/*k*/)", "a url(x/*k*/)");
      Check ("1px/**/-2px", "1px -2px");
      Check ("a_/**/_b", "a_ _b");
      Check ("0/**/.5em", "0 .5em");
      Check ("1px/**/+2px", "1px +2px");
      Check ("1px/**/+.5px", "1px +.5px");

      Check (".a/**/.b/**/:hover", ".a.b:hover");
      Check ("a/**/ /**/b", "a b");
      Check ("a/**/""s""", "a""s""");
      Check ("/**/a/**/", "a");
      Check ("a/**/+b", "a+b");
      Check ("a/**/+.", "a+.");
      Check ("a/**/.", "a.");
      Check (Padded (7 .. Padded'Last), "b)");

      Check ("a /* open", "a ");
      Check ("a /* open *", "a ");

      Check ("""a/*b*/c"" /* d */", """a/*b*/c"" ");
      Check ("'a/*b*/c' /* d */", "'a/*b*/c' ");
      Check ("""x\""/*y*/"" z", """x\""/*y*/"" z");

      for NL of String'[LF, CR, ASCII.FF] loop
         Check ("""open" & NL & "/* c */ ok", """open" & NL & " ok");
      end loop;

      Check ("""a\" & LF & "/*k*/"" /* c */", """a\" & LF & "/*k*/"" ");
      Check ("""a\" & CR & LF & "/*k*/"" /* c */",
             """a\" & CR & LF & "/*k*/"" ");

      Check ("url(img/a/*k*/b.png) /* c */", "url(img/a/*k*/b.png) ");
      Check ("URL( a/*k*/b ) /* c */", "URL( a/*k*/b ) ");
      Check ("url(\)/*k*/) /* c */", "url(\)/*k*/) ");
      Check (Padded (2 .. Padded'Last), "url(a/*k*/b)");

      Check ("url( ""a/*k*/b"" ) /* c */", "url( ""a/*k*/b"" ) ");
      Check ("url(""a)/*k*/"") /* c */", "url(""a)/*k*/"") ");

      Check ("myurl(a/*c*/b)", "myurl(a b)");

      Check ("\/* x", "\/* x");
   end Test_Strip_Comments;

   --  A selector the parser passes over costs the whole rule block
   --  behind it, so it is reported the way a dropped declaration is.
   procedure Test_Skipped_Selector_Is_Reported is
      use type Adi.CSS_Parser.Testing.Count;

      function Skipped (Text : String) return Adi.CSS_Parser.Testing.Count is
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String (S, Text, OK_S);
         Test_Support.Assert (OK_S, "the sheet still loads: " & Text);
         return Adi.CSS_Parser.Testing.Skipped_Selector_Count;
      end Skipped;
   begin
      Test_Support.Assert
        (Skipped (".a { color: red; }") = 0,
         "a selector the parser reads costs nothing");
      Test_Support.Assert
        (Skipped (".a::bogus { color: red; }") = 1,
         "a part outside Parse_Part's twelve is reported");
      Test_Support.Assert
        (Skipped (". { color: red; }") = 1,
         "a class selector wants a name");
      Test_Support.Assert
        (Skipped ("# { color: red; }") = 1,
         "an id selector wants a name");
      Test_Support.Assert
        (Skipped ("::label { color: red; }") = 1,
         "a part selector wants a name before it");
      Test_Support.Assert
        (Skipped (":hover { color: red; }") = 1,
         "a pseudo-class wants a name before it");
      Test_Support.Assert
        (Skipped (".a::bogus:hover { color: red; }") = 1,
         "a pseudo-class after the part leaves the part to answer for");

      --  A stray comma leaves an empty segment, which the selectors
      --  beside it carry the block for. tools/css_to_ada.py draws the
      --  same line.
      Test_Support.Assert
        (Skipped (", .a { color: red; }") = 0,
         "a leading comma costs nothing");
      Test_Support.Assert
        (Skipped (".a, { color: red; }") = 0,
         "nor does a trailing one");
      Test_Support.Assert
        (Skipped (".a,, .b { color: red; }") = 0,
         "nor a doubled one");
      Test_Support.Assert
        (Skipped ("   { color: red; }") = 1,
         "a block with nothing to select is reported");

      --  ::any and ::custom are parts a sheet can name, which the
      --  Part Selectors table in docs/css_styling.md lists.
      declare
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Load_String
           (S, ".w::any { color: red; } .v::custom { color: blue; }", OK_S);
         Test_Support.Assert (OK_S, "the sheet loads");
         Test_Support.Assert
           (Adi.CSS_Parser.Styles_For_Class (S, "w") (Any_Part).Enabled,
            "::any names the part it says");
         Test_Support.Assert
           (Adi.CSS_Parser.Styles_For_Class (S, "v") (Custom_Part).Enabled,
            "and so does ::custom");
      end;

      --  A dropped block goes whole, and the rest of the sheet
      --  stands.
      declare
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Load_String
           (S, ".good { color: rgb(4, 5, 6); } .bad::bogus { color: red; }",
            OK_S);
         Test_Support.Assert (OK_S, "the sheet loads");
         Test_Support.Assert
           (not Adi.CSS_Parser.Has_Class (S, "bad"),
            "a dropped block takes its selector out of the sheet");
         Test_Support.Assert
           (Adi.CSS_Parser.Has_Class (S, "good"),
            "and the block beside it stands");
         declare
            Styles : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (S, "good");
            R : constant Resolved_Style :=
              Compute_Resolved
                (Styles (Main_Part).Style, No_States, No_States);
         begin
            Test_Support.Assert
              (Is_RGB_Color (R.Color, 4, 5, 6),
               "the block beside it resolves");
         end;
      end;

      --  One rule, two selectors: the good one still lands.
      declare
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String
           (S, ".keep, .drop::bogus { color: rgb(7, 8, 9); }", OK_S);
         Test_Support.Assert (OK_S, "the sheet loads");
         Test_Support.Assert
           (Adi.CSS_Parser.Testing.Skipped_Selector_Count = 1,
            "one selector of the list is reported");
         Test_Support.Assert
           (Adi.CSS_Parser.Has_Class (S, "keep"),
            "and the other one keeps its block");
      end;
   end Test_Skipped_Selector_Is_Reported;

   --  Every property name the parser carries, driven twice: once with a
   --  value its grammar rejects, once with one it reads. The first says
   --  the branch reports; the second says it reports only then, which
   --  is what a shorthand with a component left unnamed would break.
   --
   --  A value past Max_CSS_Text_Length is the one case answered for
   --  outside this, by Fits_In_Style rather than by the branch;
   --  Test_Font_Family_Grammar holds what the count does there.
   procedure Test_Invalid_Value_Is_Reported is
      use type Adi.CSS_Parser.Testing.Count;
      type Text is access constant String;
      type Decl is record
         Name : Text;
         Val  : Text;
      end record;
      type Decl_List is array (Positive range <>) of Decl;

      Rejected : constant Decl_List :=
        [
         (new String'("align-content"), new String'("$$$")),
         (new String'("align-items"), new String'("$$$")),
         (new String'("align-self"), new String'("$$$")),
         (new String'("background"), new String'("$$$")),
         (new String'("background-color"), new String'("$$$")),
         (new String'("background-image"), new String'("$$$")),
         (new String'("border"), new String'("$$$")),
         (new String'("border-bottom"), new String'("$$$")),
         (new String'("border-bottom-color"), new String'("$$$")),
         (new String'("border-bottom-left-radius"), new String'("$$$")),
         (new String'("border-bottom-right-radius"), new String'("$$$")),
         (new String'("border-bottom-style"), new String'("$$$")),
         (new String'("border-bottom-width"), new String'("$$$")),
         (new String'("border-color"), new String'("$$$")),
         (new String'("border-left"), new String'("$$$")),
         (new String'("border-left-color"), new String'("$$$")),
         (new String'("border-left-style"), new String'("$$$")),
         (new String'("border-left-width"), new String'("$$$")),
         (new String'("border-radius"), new String'("$$$")),
         (new String'("border-right"), new String'("$$$")),
         (new String'("border-right-color"), new String'("$$$")),
         (new String'("border-right-style"), new String'("$$$")),
         (new String'("border-right-width"), new String'("$$$")),
         (new String'("border-style"), new String'("$$$")),
         (new String'("border-top"), new String'("$$$")),
         (new String'("border-top-color"), new String'("$$$")),
         (new String'("border-top-left-radius"), new String'("$$$")),
         (new String'("border-top-right-radius"), new String'("$$$")),
         (new String'("border-top-style"), new String'("$$$")),
         (new String'("border-top-width"), new String'("$$$")),
         (new String'("border-width"), new String'("$$$")),
         (new String'("bottom"), new String'("$$$")),
         (new String'("box-shadow"), new String'("$$$")),
         (new String'("color"), new String'("$$$")),
         (new String'("column-gap"), new String'("$$$")),
         (new String'("cursor"), new String'("$$$")),
         (new String'("display"), new String'("$$$")),
         (new String'("flex-basis"), new String'("$$$")),
         (new String'("flex-direction"), new String'("$$$")),
         (new String'("flex-grow"), new String'("$$$")),
         (new String'("flex-shrink"), new String'("$$$")),
         (new String'("flex-wrap"), new String'("$$$")),
         (new String'("font-family"), new String'("$$$")),
         (new String'("font-size"), new String'("$$$")),
         (new String'("font-style"), new String'("$$$")),
         (new String'("font-weight"), new String'("$$$")),
         (new String'("gap"), new String'("$$$")),
         (new String'("grid-column"), new String'("$$$")),
         (new String'("grid-row"), new String'("$$$")),
         (new String'("grid-template-columns"), new String'("repeat(x, 1fr)")),
         (new String'("grid-template-columns"), new String'("red blue")),
         (new String'("grid-template-rows"), new String'("repeat(x, 1fr)")),
         (new String'("grid-template-rows"), new String'("red blue")),
         (new String'("height"), new String'("$$$")),
         (new String'("justify-content"), new String'("$$$")),
         (new String'("left"), new String'("$$$")),
         (new String'("line-height"), new String'("$$$")),
         (new String'("list-style"), new String'("$$$")),
         (new String'("list-style-image"), new String'("$$$")),
         (new String'("list-style-position"), new String'("$$$")),
         (new String'("list-style-type"), new String'("$$$")),
         (new String'("margin"), new String'("$$$")),
         (new String'("margin-bottom"), new String'("$$$")),
         (new String'("margin-left"), new String'("$$$")),
         (new String'("margin-right"), new String'("$$$")),
         (new String'("margin-top"), new String'("$$$")),
         (new String'("max-height"), new String'("$$$")),
         (new String'("max-width"), new String'("$$$")),
         (new String'("min-height"), new String'("$$$")),
         (new String'("min-width"), new String'("$$$")),
         (new String'("object-fit"), new String'("$$$")),
         (new String'("object-position"), new String'("$$$")),
         (new String'("opacity"), new String'("$$$")),
         (new String'("order"), new String'("$$$")),
         (new String'("outline"), new String'("$$$")),
         (new String'("outline-color"), new String'("$$$")),
         (new String'("outline-offset"), new String'("$$$")),
         (new String'("outline-style"), new String'("$$$")),
         (new String'("outline-width"), new String'("$$$")),
         (new String'("overflow"), new String'("$$$")),
         (new String'("overflow-x"), new String'("$$$")),
         (new String'("overflow-y"), new String'("$$$")),
         (new String'("padding"), new String'("$$$")),
         (new String'("padding-bottom"), new String'("$$$")),
         (new String'("padding-left"), new String'("$$$")),
         (new String'("padding-right"), new String'("$$$")),
         (new String'("padding-top"), new String'("$$$")),
         (new String'("position"), new String'("$$$")),
         (new String'("right"), new String'("$$$")),
         (new String'("row-gap"), new String'("$$$")),
         (new String'("text-align"), new String'("$$$")),
         (new String'("text-decoration"), new String'("$$$")),
         (new String'("text-overflow"), new String'("$$$")),
         (new String'("text-wrap-mode"), new String'("$$$")),
         (new String'("top"), new String'("$$$")),
         (new String'("transition"), new String'("$$$")),
         (new String'("vertical-align"), new String'("$$$")),
         (new String'("visibility"), new String'("$$$")),
         (new String'("white-space"), new String'("$$$")),
         (new String'("width"), new String'("$$$"))];

      Read : constant Decl_List :=
        [
         (new String'("align-content"), new String'("center")),
         (new String'("align-items"), new String'("center")),
         (new String'("align-self"), new String'("center")),
         (new String'("background"), new String'("red")),
         (new String'("background-color"), new String'("red")),
         (new String'("background-image"), new String'("none")),
         (new String'("border"), new String'("1px solid red")),
         (new String'("border-bottom"), new String'("1px solid red")),
         (new String'("border-bottom-color"), new String'("red")),
         (new String'("border-bottom-left-radius"), new String'("4px")),
         (new String'("border-bottom-right-radius"), new String'("4px")),
         (new String'("border-bottom-style"), new String'("solid")),
         (new String'("border-bottom-width"), new String'("1px")),
         (new String'("border-color"), new String'("red")),
         (new String'("border-left"), new String'("1px solid red")),
         (new String'("border-left-color"), new String'("red")),
         (new String'("border-left-style"), new String'("solid")),
         (new String'("border-left-width"), new String'("1px")),
         (new String'("border-radius"), new String'("4px")),
         (new String'("border-right"), new String'("1px solid red")),
         (new String'("border-right-color"), new String'("red")),
         (new String'("border-right-style"), new String'("solid")),
         (new String'("border-right-width"), new String'("1px")),
         (new String'("border-style"), new String'("solid")),
         (new String'("border-top"), new String'("1px solid red")),
         (new String'("border-top-color"), new String'("red")),
         (new String'("border-top-left-radius"), new String'("4px")),
         (new String'("border-top-right-radius"), new String'("4px")),
         (new String'("border-top-style"), new String'("solid")),
         (new String'("border-top-width"), new String'("1px")),
         (new String'("border-width"), new String'("1px")),
         (new String'("bottom"), new String'("4px")),
         (new String'("box-shadow"), new String'("0px 1px 2px red")),
         (new String'("color"), new String'("red")),
         (new String'("column-gap"), new String'("4px")),
         (new String'("cursor"), new String'("pointer")),
         (new String'("display"), new String'("flex")),
         (new String'("flex-basis"), new String'("4px")),
         (new String'("flex-direction"), new String'("row")),
         (new String'("flex-grow"), new String'("1")),
         (new String'("flex-shrink"), new String'("1")),
         (new String'("flex-wrap"), new String'("wrap")),
         (new String'("font-family"), new String'("sans-serif")),
         (new String'("font-size"), new String'("12px")),
         (new String'("font-style"), new String'("italic")),
         (new String'("font-weight"), new String'("700")),
         (new String'("gap"), new String'("4px")),
         (new String'("grid-column"), new String'("1")),
         (new String'("grid-row"), new String'("1")),
         (new String'("grid-template-columns"), new String'("1fr 1fr")),
         (new String'("grid-template-rows"), new String'("1fr 1fr")),
         (new String'("height"), new String'("4px")),
         (new String'("justify-content"), new String'("center")),
         (new String'("left"), new String'("4px")),
         (new String'("line-height"), new String'("1.5")),
         (new String'("list-style"), new String'("disc")),
         (new String'("list-style-image"), new String'("none")),
         (new String'("list-style-position"), new String'("inside")),
         (new String'("list-style-type"), new String'("disc")),
         (new String'("margin"), new String'("4px")),
         (new String'("margin-bottom"), new String'("4px")),
         (new String'("margin-left"), new String'("4px")),
         (new String'("margin-right"), new String'("4px")),
         (new String'("margin-top"), new String'("4px")),
         (new String'("max-height"), new String'("4px")),
         (new String'("max-width"), new String'("4px")),
         (new String'("min-height"), new String'("4px")),
         (new String'("min-width"), new String'("4px")),
         (new String'("object-fit"), new String'("cover")),
         (new String'("object-position"), new String'("center")),
         (new String'("opacity"), new String'("0.5")),
         (new String'("order"), new String'("1")),
         (new String'("outline"), new String'("1px solid red")),
         (new String'("outline-color"), new String'("red")),
         (new String'("outline-offset"), new String'("2px")),
         (new String'("outline-style"), new String'("solid")),
         (new String'("outline-width"), new String'("1px")),
         (new String'("overflow"), new String'("hidden")),
         (new String'("overflow-x"), new String'("hidden")),
         (new String'("overflow-y"), new String'("hidden")),
         (new String'("padding"), new String'("4px")),
         (new String'("padding-bottom"), new String'("4px")),
         (new String'("padding-left"), new String'("4px")),
         (new String'("padding-right"), new String'("4px")),
         (new String'("padding-top"), new String'("4px")),
         (new String'("position"), new String'("absolute")),
         (new String'("right"), new String'("4px")),
         (new String'("row-gap"), new String'("4px")),
         (new String'("text-align"), new String'("center")),
         (new String'("text-decoration"), new String'("underline")),
         (new String'("text-overflow"), new String'("ellipsis")),
         (new String'("text-wrap-mode"), new String'("wrap")),
         (new String'("top"), new String'("4px")),
         (new String'("transition"), new String'("color 200ms ease-out")),
         (new String'("vertical-align"), new String'("middle")),
         (new String'("visibility"), new String'("hidden")),
         (new String'("white-space"), new String'("nowrap")),
         (new String'("width"), new String'("4px"))];

      function Reports (D : Decl) return Adi.CSS_Parser.Testing.Count is
         Doc : constant String :=
           ".u { " & D.Name.all & ": " & D.Val.all & "; }";
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String (S, Doc, OK_S);
         Test_Support.Assert (OK_S, "the sheet still loads: " & Doc);
         Test_Support.Assert
           (Adi.CSS_Parser.Testing.Unsupported_Count = 0,
            "the parser carries the name: " & D.Name.all);
         return Adi.CSS_Parser.Testing.Invalid_Value_Count;
      end Reports;
   begin
      for D of Rejected loop
         Test_Support.Assert
           (Reports (D) = 1,
            "a value the grammar rejects is reported: "
            & D.Name.all & ": " & D.Val.all);
      end loop;

      for D of Read loop
         Test_Support.Assert
           (Reports (D) = 0,
            "a value the grammar reads is carried: "
            & D.Name.all & ": " & D.Val.all);
      end loop;

      --  A shorthand carries a component left unnamed and drops the
      --  whole declaration over a token it cannot read, which is where
      --  tools/css_to_ada.py stops.
      for D of Decl_List'
        [(new String'("border"), new String'("1px solid")),
         (new String'("border-top"), new String'("solid red")),
         (new String'("outline"), new String'("1px solid")),
         (new String'("list-style"), new String'("disc")),
         (new String'("box-shadow"), new String'("1px 2px")),
         (new String'("grid-template-columns"), new String'("none")),
         (new String'("grid-template-rows"), new String'("none")),
         (new String'("grid-column"), new String'("auto")),
         (new String'("grid-row"), new String'("auto")),
         (new String'("grid-column"), new String'("span 2")),
         (new String'("grid-column"), new String'("3 / 5"))]
      loop
         Test_Support.Assert
           (Reports (D) = 0,
            "a shorthand carries what it names: "
            & D.Name.all & ": " & D.Val.all);
      end loop;

      for D of Decl_List'
        [(new String'("border"), new String'("1px solid red junk")),
         (new String'("border-left"), new String'("1px junk")),
         (new String'("outline"), new String'("1px junk")),
         (new String'("list-style"), new String'("disc junk")),
         (new String'("box-shadow"), new String'("1px 2px junk"))]
      loop
         Test_Support.Assert
           (Reports (D) = 1,
            "one token it cannot read costs the declaration: "
            & D.Name.all & ": " & D.Val.all);
      end loop;

      --  Parse_Rules walks a selector list rule by rule, so a
      --  declaration under two selectors is answered for under each.
      declare
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String (S, ".a, .b { color: $$$; }", OK_S);
         Test_Support.Assert (OK_S, "the sheet loads");
         Test_Support.Assert
           (Adi.CSS_Parser.Testing.Invalid_Value_Count = 2,
            "a selector list reports the declaration once per selector");
      end;
   end Test_Invalid_Value_Is_Reported;

   --  box-shadow takes its colour from any of the forms Parse_Color
   --  reads, which is what tools/css_to_ada.py takes it from. The two
   --  pipelines resolve one sheet, so a colour one of them reads and
   --  the other drops would render a compiled sheet and a live-reloaded
   --  one differently.
   --  The colour Value gives `color`, and whether it was taken.
   function Color_Decl (Value : String; Taken : out Boolean) return Color_Value is
      R : constant Style_Rules := Adi.CSS_Parser.Declaration_Rules ("color", Value);
   begin
      Taken := Opt_Text_Color.Is_Set (R.Color);
      return (if Taken then R.Color.Value else C (Black));
   end Color_Decl;

   function Color_Decl (Value : String) return Color_Value is
      Unused : Boolean;
   begin
      return Color_Decl (Value, Unused);
   end Color_Decl;

   function Color_Taken (Value : String) return Boolean is
      Taken  : Boolean;
      Unused : constant Color_Value := Color_Decl (Value, Taken);
   begin
      return Taken;
   end Color_Taken;

   --  Out of range, a channel or the alpha clamps (CSS Color 4 §5.1).
   procedure Test_Color_Clamp is
   begin
      Test_Support.Assert (Is_RGB_Color (Color_Decl ("rgb(300, 0, 999)"), 255, 0, 255),
                           "rgb() channels past 255 clamp");
      Test_Support.Assert (Is_RGBA_Color (Color_Decl ("rgba(1, 2, 3, 2)"), 1, 2, 3, 1.0),
                           "an alpha past 1 clamps");
      Test_Support.Assert (Is_RGBA_Color (Color_Decl ("rgba(1, 2, 3, -1)"), 1, 2, 3, 0.0),
                           "a negative alpha clamps to 0");
      Test_Support.Assert (Is_RGBA_Color (Color_Decl ("rgba(400, 2, 3, 1e9)"), 255, 2, 3, 1.0),
                           "both clamp in one value");
   end Test_Color_Clamp;

   --  A negative length or number as written is no value of the properties
   --  CSS restricts; one from a calc() is, and the layout takes it as zero.
   --  The Grid tables are the track grammar and its alignment keywords.
   --  tools/test_css_to_ada.py reads the tables too.
   procedure Test_Negative_Literals is
      use type Adi.CSS_Parser.Testing.Count;
      type Text is access constant String;
      type Decl is record
         Name : Text;
         Val  : Text;
      end record;
      type Decl_List is array (Positive range <>) of Decl;

      Negative_Refused : constant Decl_List :=
        [
         (new String'("padding"), new String'("-5px")),
         (new String'("padding-top"), new String'("-5px")),
         (new String'("padding-right"), new String'("-5px")),
         (new String'("padding-bottom"), new String'("-5px")),
         (new String'("padding-left"), new String'("-5px")),
         (new String'("padding-block"), new String'("-5px")),
         (new String'("padding-block-start"), new String'("-5px")),
         (new String'("padding-block-end"), new String'("-5px")),
         (new String'("padding-inline"), new String'("-5px")),
         (new String'("padding-inline-start"), new String'("-5px")),
         (new String'("padding-inline-end"), new String'("-5px")),
         (new String'("border"), new String'("-5px")),
         (new String'("border-top"), new String'("-5px")),
         (new String'("border-right"), new String'("-5px")),
         (new String'("border-bottom"), new String'("-5px")),
         (new String'("border-left"), new String'("-5px")),
         (new String'("border-width"), new String'("-5px")),
         (new String'("border-top-width"), new String'("-5px")),
         (new String'("border-right-width"), new String'("-5px")),
         (new String'("border-bottom-width"), new String'("-5px")),
         (new String'("border-left-width"), new String'("-5px")),
         (new String'("border-radius"), new String'("-5px")),
         (new String'("border-top-left-radius"), new String'("-5px")),
         (new String'("border-top-right-radius"), new String'("-5px")),
         (new String'("border-bottom-right-radius"), new String'("-5px")),
         (new String'("border-bottom-left-radius"), new String'("-5px")),
         (new String'("outline"), new String'("-5px")),
         (new String'("outline-width"), new String'("-5px")),
         (new String'("width"), new String'("-5px")),
         (new String'("height"), new String'("-5px")),
         (new String'("min-width"), new String'("-5px")),
         (new String'("max-width"), new String'("-5px")),
         (new String'("min-height"), new String'("-5px")),
         (new String'("max-height"), new String'("-5px")),
         (new String'("gap"), new String'("-5px")),
         (new String'("row-gap"), new String'("-5px")),
         (new String'("column-gap"), new String'("-5px")),
         (new String'("grid-gap"), new String'("-5px")),
         (new String'("grid-row-gap"), new String'("-5px")),
         (new String'("grid-column-gap"), new String'("-5px")),
         (new String'("flex"), new String'("-5px")),
         (new String'("flex-basis"), new String'("-5px")),
         (new String'("font-size"), new String'("-5px")),
         (new String'("line-height"), new String'("-5px")),
         (new String'("padding"), new String'("4px -2px")),
         (new String'("border"), new String'("-1px solid red")),
         (new String'("border-width"), new String'("1px 2px -3px")),
         (new String'("outline"), new String'("solid -1px")),
         (new String'("border-radius"), new String'("1px -1px")),
         (new String'("gap"), new String'("4px -0.5em")),
         (new String'("flex"), new String'("1 1 -5px")),
         (new String'("flex"), new String'("-5px 1")),
         (new String'("line-height"), new String'("-2")),
         (new String'("line-height"), new String'("-20%")),
         (new String'("flex"), new String'("-1")),
         (new String'("flex"), new String'("1 -1")),
         (new String'("flex-grow"), new String'("-1")),
         (new String'("flex-shrink"), new String'("-0.5")),
         (new String'("font"), new String'("-12px serif")),
         (new String'("font"), new String'("12px/-2 serif")),
         (new String'("font"), new String'("12px / -20px serif")),
         (new String'("width"), new String'("-5")),
         (new String'("height"), new String'("-1e1vh")),
         (new String'("box-shadow"), new String'("1px 1px -2px red")),
         (new String'("box-shadow"), new String'("red 1px 1px -2px 3px"))];

      Grid_Refused : constant Decl_List :=
        [
         (new String'("grid-template-columns"), new String'("repeat(auto-fill, 1fr)")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fit, auto)")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fill, minmax(auto, 1fr))")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fill, fit-content(10px))")),
         (new String'("grid-template-columns"), new String'("1fr repeat(auto-fill, 100px)")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fill, 100px) repeat(auto-fit, 10px)")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fill, 100px) repeat(auto-fill, 100px)")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fill, [a])")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fill)")),
         (new String'("grid-template-columns"), new String'("repeat(2, repeat(auto-fill, 10px))")),
         (new String'("grid-template-columns"), new String'("repeat(0, 1fr)")),
         (new String'("grid-template-columns"), new String'("repeat(-1, 1fr)")),
         (new String'("grid-template-columns"), new String'("repeat(1.5, 1fr)")),
         (new String'("grid-template-columns"), new String'("repeat(2 1fr)")),
         (new String'("grid-template-columns"), new String'("minmax(1fr, 100px)")),
         (new String'("grid-template-columns"), new String'("minmax(10px, fit-content(10px))")),
         (new String'("grid-template-columns"), new String'("minmax(10px, 20px, 30px)")),
         (new String'("grid-template-columns"), new String'("minmax(10, 1fr)")),
         (new String'("grid-template-columns"), new String'("fit-content(auto)")),
         (new String'("grid-template-columns"), new String'("fit-content(1fr)")),
         (new String'("grid-template-columns"), new String'("fit-content(-5px)")),
         (new String'("grid-template-columns"), new String'("fit-content(10)")),
         (new String'("grid-template-columns"), new String'("fit-content()")),
         (new String'("grid-template-columns"), new String'("calc(1fr + 10px)")),
         (new String'("grid-template-columns"), new String'("-5%")),
         (new String'("grid-template-columns"), new String'("-1px")),
         (new String'("grid-template-columns"), new String'("[a] [b] 1fr")),
         (new String'("grid-template-columns"), new String'("repeat(2, 1fr [a] [b])")),
         (new String'("grid-template-columns"), new String'("subgrid")),
         (new String'("grid-template-columns"), new String'("masonry")),
         (new String'("grid-template-columns"), new String'("none 1fr")),
         (new String'("grid-template-columns"), new String'("1fr none")),
         (new String'("grid-template-columns"), new String'("50% 20")),
         (new String'("grid-template-columns"), new String'("1fr / 1fr")),
         (new String'("grid-template-rows"), new String'("1fr -1px")),
         (new String'("grid-template-rows"), new String'("repeat(auto-fill, min-content)")),
         (new String'("grid-auto-rows"), new String'("none")),
         (new String'("grid-auto-rows"), new String'("repeat(2, 1fr)")),
         (new String'("grid-auto-rows"), new String'("[a] 1fr")),
         (new String'("grid-auto-rows"), new String'("2")),
         (new String'("grid-auto-rows"), new String'("-1px")),
         (new String'("grid-auto-rows"), new String'("minmax(1fr, 1fr)")),
         (new String'("grid-auto-rows"), new String'("1px,2px")),
         (new String'("grid-auto-columns"), new String'("3 1fr")),
         (new String'("grid-auto-columns"), new String'("dense")),
         (new String'("grid-auto-flow"), new String'("rows")),
         (new String'("grid-auto-flow"), new String'("row column")),
         (new String'("grid-auto-flow"), new String'("dense dense")),
         (new String'("grid-auto-flow"), new String'("row dense dense")),
         (new String'("grid-auto-flow"), new String'("normal")),
         (new String'("grid-template"), new String'("1fr")),
         (new String'("grid-template"), new String'("'a' 1fr 2fr / 1fr")),
         (new String'("grid-template"), new String'("'a' / repeat(2, 1fr)")),
         (new String'("grid-template"), new String'("'a' repeat(2, 1fr)")),
         (new String'("grid-template"), new String'("'a' / none")),
         (new String'("grid-template"), new String'("1fr 'a' / 1fr")),
         (new String'("grid-template"), new String'("'a b' 'c'")),
         (new String'("grid-template"), new String'("'a' [b] 1fr")),
         (new String'("grid-template"), new String'("'a")),
         (new String'("grid-template"), new String'("[x] [y] 'a'")),
         (new String'("grid-template"), new String'("'a' [x] [y] [z] 'b'")),
         (new String'("grid-template"), new String'("'a' [x] [y]")),
         (new String'("grid-template"), new String'("'a' / [x] [y] 1fr")),
         (new String'("grid-template"), new String'("[a] / 1fr")),
         (new String'("grid-template"), new String'("1fr / 'a'")),
         (new String'("grid-template"), new String'("1fr / 1fr / 1fr")),
         (new String'("grid-template"), new String'("'a' / 1fr / 1fr")),
         (new String'("grid"), new String'("auto-flow")),
         (new String'("grid"), new String'("1fr")),
         (new String'("grid"), new String'("auto-flow / auto-flow")),
         (new String'("grid"), new String'("1fr / dense")),
         (new String'("grid"), new String'("auto-flow 1fr dense / 1fr")),
         (new String'("grid"), new String'("auto-flow none / 1fr")),
         (new String'("grid"), new String'("1fr / auto-flow repeat(2, 1fr)")),
         (new String'("grid"), new String'("row / 1fr")),
         (new String'("grid"), new String'("auto-flow / 'a'")),
         (new String'("justify-content"), new String'("baseline")),
         (new String'("align-content"), new String'("normal stretch")),
         (new String'("align-items"), new String'("space-evenly")),
         (new String'("align-self"), new String'("safe normal")),
         (new String'("align-content"), new String'("self-start")),
         (new String'("justify-content"), new String'("safe self-end"))];

      Grid_Read : constant Decl_List :=
        [
         (new String'("grid-template-columns"), new String'("0fr 1fr")),
         (new String'("grid-template-columns"), new String'("50% 25%")),
         (new String'("grid-template-columns"), new String'("calc(100% - 20px) 1fr")),
         (new String'("grid-template-columns"), new String'("calc(10px - 40px) 1fr")),
         (new String'("grid-template-columns"), new String'("min(10px, 5%) minmax(min(1px, 2%), max(3px, 4em))")),
         (new String'("grid-template-columns"), new String'("10vw 5dp 1in 2ch")),
         (new String'("grid-template-columns"), new String'("1fr 0")),
         (new String'("grid-template-columns"), new String'("minmax(0.0, 1fr)")),
         (new String'("grid-template-columns"), new String'("max-content min-content auto")),
         (new String'("grid-template-columns"), new String'("minmax(20%, max-content)")),
         (new String'("grid-template-columns"), new String'("minmax(auto, 0fr)")),
         (new String'("grid-template-columns"), new String'("fit-content(20%) fit-content( calc(1px + 2%) )")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fill, 100px)")),
         (new String'("grid-template-columns"), new String'("repeat(auto-fit, minmax(100px, 1fr))")),
         (new String'("grid-template-columns"), new String'("[a] 10px repeat(auto-fill, [b] minmax(auto, 10%) [c]) [d] minmax(5px, auto)")),
         (new String'("grid-template-columns"), new String'("repeat(2, 20px) repeat(auto-fit, 10% 20px)")),
         (new String'("grid-template-columns"), new String'("REPEAT(Auto-Fill, 1PX)")),
         (new String'("grid-template-columns"), new String'("minmax( 10px , 1FR )")),
         (new String'("grid-template-columns"), new String'("+3")),
         (new String'("grid-template-columns"), new String'(".5fr")),
         (new String'("grid-template-columns"), new String'("[a b] 1fr[c]")),
         (new String'("grid-template-columns"), new String'("[a] repeat(2, [b] 1fr [c]) [d]")),
         (new String'("grid-template-rows"), new String'("50px 1fr 30px")),
         (new String'("grid-template-rows"), new String'("repeat(auto-fill, 20px)")),
         (new String'("grid-template-rows"), new String'("none")),
         (new String'("grid-template-rows"), new String'("4")),
         (new String'("grid-template-rows"), new String'("[a] fit-content(3em) [b]")),
         (new String'("grid-auto-rows"), new String'("auto")),
         (new String'("grid-auto-rows"), new String'("min-content")),
         (new String'("grid-auto-rows"), new String'("100px 20%")),
         (new String'("grid-auto-rows"), new String'("minmax(100px, auto)")),
         (new String'("grid-auto-rows"), new String'("0")),
         (new String'("grid-auto-rows"), new String'("fit-content(10px) 2fr")),
         (new String'("grid-auto-columns"), new String'("1fr")),
         (new String'("grid-auto-columns"), new String'("calc(1px + 1%)")),
         (new String'("grid-auto-flow"), new String'("row")),
         (new String'("grid-auto-flow"), new String'("column")),
         (new String'("grid-auto-flow"), new String'("dense")),
         (new String'("grid-auto-flow"), new String'("row dense")),
         (new String'("grid-auto-flow"), new String'("Dense  Column")),
         (new String'("grid-template"), new String'("none")),
         (new String'("grid-template"), new String'("none / none")),
         (new String'("grid-template"), new String'("none / 1fr 2fr")),
         (new String'("grid-template"), new String'("'a'")),
         (new String'("grid-template"), new String'("'a b' 'c c'")),
         (new String'("grid-template"), new String'("[x] 'a b' 40px [y] [z] 'c c' [w] / auto 1fr [e]")),
         (new String'("grid-template"), new String'("""a"" calc(10px / 2) / calc(1px / 2)")),
         (new String'("grid-template"), new String'("repeat(2, 1fr) / 3")),
         (new String'("grid"), new String'("none")),
         (new String'("grid"), new String'("none / auto-flow")),
         (new String'("grid"), new String'("auto-flow / 1fr 1fr")),
         (new String'("grid"), new String'("auto-flow dense 20px 1fr / none")),
         (new String'("grid"), new String'("DENSE auto-flow / 100px")),
         (new String'("grid"), new String'("1fr 2fr / auto-flow dense")),
         (new String'("grid"), new String'("[a] 1fr / auto-flow 10%")),
         (new String'("grid"), new String'("'a b' 1fr / auto 1fr")),
         (new String'("grid"), new String'("2 / 3")),
         (new String'("justify-content"), new String'("normal")),
         (new String'("justify-content"), new String'("stretch")),
         (new String'("justify-content"), new String'("safe left")),
         (new String'("align-content"), new String'("normal")),
         (new String'("align-content"), new String'("space-evenly")),
         (new String'("align-items"), new String'("normal")),
         (new String'("align-self"), new String'("normal")),
         (new String'("align-items"), new String'("self-start")),
         (new String'("align-self"), new String'("unsafe self-end")),
         (new String'("place-content"), new String'("stretch")),
         (new String'("place-items"), new String'("normal"))];

      Negative_Read : constant Decl_List :=
        [
         (new String'("width"), new String'("-0px")),
         (new String'("width"), new String'("calc(10px - 40px)")),
         (new String'("padding"), new String'("calc(-2px) 1px")),
         (new String'("line-height"), new String'("calc(1px - 1em)")),
         (new String'("flex"), new String'("1 1 calc(-5px)")),
         (new String'("font"), new String'("oblique -10deg 12px serif")),
         (new String'("font"), new String'("12px/calc(-2px) -apple-system")),
         (new String'("box-shadow"), new String'("-1px -1px 2px -3px red")),
         (new String'("box-shadow"), new String'("1px 1px calc(-2px) red")),
         (new String'("margin"), new String'("-1px auto")),
         (new String'("margin-left"), new String'("-1px")),
         (new String'("margin-inline"), new String'("-1px -2px")),
         (new String'("top"), new String'("-1px")),
         (new String'("inset"), new String'("-1px")),
         (new String'("outline-offset"), new String'("-1px")),
         (new String'("object-position"), new String'("-1px -2px")),
         (new String'("stroke-dashoffset"), new String'("-1px")),
         (new String'("order"), new String'("-1"))];

      Flex_Flow_Refused : constant Decl_List :=
        [
         (new String'("flex-flow"), new String'("row column")),
         (new String'("flex-flow"), new String'("wrap nowrap")),
         (new String'("flex-flow"), new String'("wrap wrap")),
         (new String'("flex-flow"), new String'("column wrap row")),
         (new String'("flex-flow"), new String'("column, wrap")),
         (new String'("flex-flow"), new String'("column banana")),
         (new String'("flex-flow"), new String'("initial wrap"))];

      Flex_Flow_Read : constant Decl_List :=
        [
         (new String'("flex-flow"), new String'("column")),
         (new String'("flex-flow"), new String'("wrap-reverse")),
         (new String'("flex-flow"), new String'("row-reverse  wrap")),
         (new String'("flex-flow"), new String'("NoWrap Column-Reverse")),
         (new String'("flex-flow"), new String'("initial"))];

      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean;

      function Reports (D : Decl) return Adi.CSS_Parser.Testing.Count is
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String
           (Sheet, ".u { " & D.Name.all & ": " & D.Val.all & "; }", OK);
         Test_Support.Assert
           (OK and then Adi.CSS_Parser.Testing.Unsupported_Count = 0,
            "the parser carries the name: " & D.Name.all);
         return Adi.CSS_Parser.Testing.Invalid_Value_Count;
      end Reports;
   begin
      Put_Line ("Test: negative literals and grid values");
      for D of Decl_List'(Negative_Refused & Flex_Flow_Refused & Grid_Refused) loop
         Test_Support.Assert
           (Reports (D) = 1 and then not Adi.CSS_Parser.Accepts (D.Name.all, D.Val.all),
            "a widget sheet and a document's refuse " & D.Name.all & ": " & D.Val.all);
      end loop;
      for D of Decl_List'(Negative_Read & Flex_Flow_Read & Grid_Read) loop
         Test_Support.Assert
           (Reports (D) = 0 and then Adi.CSS_Parser.Accepts (D.Name.all, D.Val.all),
            "a widget sheet and a document's read " & D.Name.all & ": " & D.Val.all);
      end loop;

      Adi.CSS_Parser.Load_String
        (Sheet,
         ".u { width: 100px; width: -5px; padding: 3px; padding-left: -1px; height: -5px;"
         & " min-width: calc(10px - 40px); }",
         OK);
      declare
         R : constant Resolved_Style :=
           Compute_Resolved
             (Adi.CSS_Parser.Styles_For_Class (Sheet, "u") (Main_Part).Style,
              No_States, No_States);
      begin
         Test_Support.Assert
           (Adi.Layout_Util.Size_To_Px (R.Width) = 100.0
              and then Adi.Layout_Util.Get_Padding_Px (R).Left = 3.0
              and then R.Height.Kind = Auto,
            "a refused value leaves the earlier one, or the initial");
         Test_Support.Assert
           (R.Min_Width.Kind = Fixed and then Adi.Layout_Util.Size_To_Px (R.Min_Width) = 0.0,
            "a calc() that comes out negative is laid out as zero");
      end;
   end Test_Negative_Literals;

   --  The CSS Color 4 forms, and what is not one.
   --  Absolute units, <line-width> keywords, the initial medium border
   --  and outline width, shorthands resetting what they omit, the
   --  sizing keywords, and what a document's sheet refuses.
   procedure Test_Units_And_Widths is
      Units_CSS : constant String :=
        ".abs { padding: 1in 2.54cm 25.4mm 4q; font-size: 12pt;"
        & " margin-top: 1pc; width: calc(1in + 6pt); }"
        & ".lw { border-width: thin medium thick 2px; border-style: solid; }"
        & ".bsolid { border: solid; }"
        & ".breset { border: 2px solid red; border: dashed; }"
        & ".bside { border-style: solid; border-top: thick dotted; border-left: 1px solid; }"
        & ".ostyle { outline-style: solid; }"
        & ".othin { outline: thin dotted; }"
        & ".onone { outline-width: 4px; }"
        & ".oreset { outline: 2px solid red; outline: dashed; }"
        & ".maxnone { max-width: 50px; max-width: none; max-height: none; }"
        & ".maxauto { max-width: 50px; max-width: auto; }"
        & ".minnone { min-width: 7px; min-width: none; min-height: auto; }"
        & ".unitless { width: 200; padding: -3px; }";
      U_Sheet : Adi.CSS_Parser.Stylesheet;
      U_OK    : Boolean;

      function R (Class : String) return Resolved_Style is
        (Compute_Resolved
           (Adi.CSS_Parser.Styles_For_Class (U_Sheet, Class) (Main_Part).Style,
            No_States, No_States));

      function Px_Is (L : Length_Value; V : Float) return Boolean is
        (L.Unit = Px and then Nearly_Equal (L.Amount, V, 0.001));

      function Edges (W : Border_Width_Value) return Edge_Lengths is
        (case W.Kind is
            when Gap_Uniform => [others => W.All_Edges],
            when Per_Edge    => W.Edges);

      function Doc (Name, Value : String; Quirks : Boolean := False) return Style_Rules
        renames Adi.CSS_Parser.Declaration_Rules;
   begin
      Put_Line ("Test: units and widths");
      Adi.CSS_Parser.Load_String (U_Sheet, Units_CSS, U_OK);
      Test_Support.Assert (U_OK, "the units sheet loads");

      declare
         A : constant Resolved_Style := R ("abs");
      begin
         Test_Support.Assert
           (A.Padding.Kind = Per_Side
              and then Px_Is (A.Padding.Sides (Top), 96.0)
              and then Px_Is (A.Padding.Sides (Right), 96.0)
              and then Px_Is (A.Padding.Sides (Bottom), 96.0)
              and then Px_Is (A.Padding.Sides (Left), 3.77953),
            "in, cm, mm and Q are px at 96 to the inch");
         Test_Support.Assert (Px_Is (A.Font_Size, 16.0), "12pt is 16px");
         Test_Support.Assert
           (A.Margin (Top).Kind = Fixed and then Px_Is (A.Margin (Top).Length, 16.0),
            "1pc is 16px");
         Test_Support.Assert
           (A.Width.Kind = Fixed
              and then Nearly_Equal
                (Adi.CSS_Calc.Plain_Amount (A.Width.Size), 104.0, 0.01),
            "an absolute unit in calc() is px");
      end;

      declare
         W : constant Edge_Lengths := Edges (R ("lw").Border_Width);
      begin
         Test_Support.Assert
           (Px_Is (W (Top), 1.0) and then Px_Is (W (Right), 3.0)
              and then Px_Is (W (Bottom), 5.0) and then Px_Is (W (Left), 2.0),
            "thin, medium and thick are 1, 3 and 5px");
      end;
      Test_Support.Assert
        ((for all L of Edges (R ("bsolid").Border_Width) => Px_Is (L, 3.0)),
         "border: solid is medium wide");
      declare
         B : constant Resolved_Style := R ("breset");
      begin
         Test_Support.Assert
           ((for all L of Edges (B.Border_Width) => Px_Is (L, 3.0))
              and then B.Border_Color.Kind = Gap_Uniform
              and then B.Border_Color.All_Edges = Default_Border_Color,
            "border resets the width and colour it omits");
      end;
      declare
         W : constant Edge_Lengths := Edges (R ("bside").Border_Width);
      begin
         Test_Support.Assert
           (Px_Is (W (Top), 5.0) and then Px_Is (W (Left), 1.0)
              and then Px_Is (W (Right), 3.0) and then Px_Is (W (Bottom), 3.0),
            "a border side shorthand takes its edge alone");
      end;
      Test_Support.Assert (Px_Is (R ("ostyle").Outline_Width, 3.0),
                           "an outline with a style and no width is medium");
      Test_Support.Assert
        (Px_Is (R ("othin").Outline_Width, 1.0) and then R ("othin").Outline_Style = Outline_Dotted,
         "outline: thin dotted");
      Test_Support.Assert (Px_Is (R ("onone").Outline_Width, 0.0),
                           "an outline of style none computes to 0 wide");
      Test_Support.Assert
        (Px_Is (R ("oreset").Outline_Width, 3.0)
           and then R ("oreset").Outline_Color = Default_Outline_Color,
         "outline resets the width and colour it omits");

      Test_Support.Assert
        (R ("maxnone").Max_Width.Kind = Auto and then R ("maxnone").Max_Height.Kind = Auto,
         "max-width: none is no maximum");
      Test_Support.Assert
        (R ("maxauto").Max_Width.Kind = Fixed and then Px_Is (R ("maxauto").Max_Width.Size, 50.0),
         "max-width: auto is invalid");
      Test_Support.Assert
        (R ("minnone").Min_Width.Kind = Fixed and then R ("minnone").Min_Height.Kind = Auto,
         "min-width: none is invalid, min-height: auto is not");
      Test_Support.Assert
        (R ("unitless").Width.Kind = Fixed and then Px_Is (R ("unitless").Width.Size, 200.0)
           and then R ("unitless").Padding.Kind = Gap_Uniform
           and then Px_Is (R ("unitless").Padding.All_Sides, 0.0),
         "a widget sheet reads a number as px and refuses a negative padding");

      Test_Support.Assert
        (not Opt_Size.Is_Specified (Doc ("width", "200").Width)
           and then Opt_Size.Is_Set (Doc ("width", "0").Width)
           and then Opt_Size.Is_Set (Doc ("width", "200px").Width),
         "a document refuses a number other than 0 for a length");
      Test_Support.Assert
        (Opt_Size.Is_Set (Doc ("width", "200", Quirks => True).Width)
           and then Opt_Length.Is_Set (Doc ("border-top-width", "2", Quirks => True).Border_Width (Top))
           and then Opt_Length.Is_Set (Doc ("padding-left", "2", Quirks => True).Padding (Left)),
         "in quirks mode a number is px in the properties appendix C names");
      Test_Support.Assert
        (not Opt_Length.Is_Specified (Doc ("border", "2 solid", Quirks => True).Border_Width (Top))
           and then not Opt_Length.Is_Specified
             (Doc ("padding-inline-start", "2", Quirks => True).Padding (Left))
           and then not Opt_Size.Is_Specified (Doc ("width", "calc(2 * 3)", Quirks => True).Width),
         "but not in their shorthands, the logical sides or calc()");
      Test_Support.Assert
        (not Opt_Length.Is_Specified (Doc ("padding-top", "-1px").Padding (Top))
           and then not Opt_Size.Is_Specified (Doc ("width", "-1px").Width)
           and then not Opt_Font_Size.Is_Specified (Doc ("font-size", "-2px").Font_Size)
           and then not Opt_Line_Height.Is_Specified (Doc ("line-height", "-2").Line_Height),
         "a document refuses a negative size, padding, font size or line height");
      Test_Support.Assert
        (Opt_Margin.Is_Set (Doc ("margin-top", "-1px").Margin (Top))
           and then Opt_Size.Is_Set (Doc ("width", "calc(10px - 20px)").Width)
           and then Opt_Stroke_Width.Is_Set (Doc ("stroke-width", "2").Stroke_Width),
         "but takes a negative margin, a calc() and a stroke width's number");
      Test_Support.Assert
        (not Opt_Box_Shadow.Is_Specified (Doc ("box-shadow", "1px 1px -2px red").Box_Shadow)
           and then Opt_Box_Shadow.Is_Set (Doc ("box-shadow", "-1px -1px 2px red").Box_Shadow)
           and then not Opt_Mask_Size.Is_Specified (Doc ("mask-size", "-1px").Mask_Size),
         "a document refuses a negative shadow blur and mask size, not offsets");
   end Test_Units_And_Widths;

   --  CSS Nesting 1: nested rules in a widget sheet and a document's,
   --  and the rules after them kept.
   procedure Test_Nesting is
      Widget_CSS : constant String :=
        ".nest { padding: 1px; &:hover { padding: 2px; } margin: 3px;"
        & " &::label { padding: 4px } }"
        & ".after { padding: 5px }"
        & ".nl, .nm { &:focus { padding: 6px } }"
        & ".drop { & .x { padding: 7px } @media (min-width: 1px) { padding: 8px }"
        & " padding: 9px; button& { padding: 12px } }"
        & "label { .y& { padding: 10px } }"
        & ".deep { & { & { & { & { & { & { & { & { & { & { & { & { & { & { & {"
        & " & { padding: 11px } } } } } } } } } } } } } } } } }"
        & ".last { padding: 13px }"
        & ".aa { &-bb { padding: 15px } }";
      W_Sheet : Adi.CSS_Parser.Stylesheet;
      W_OK    : Boolean;

      function R
        (Class : String;
         Part  : Part_Kind := Main_Part;
         State : Widget_States := No_States) return Resolved_Style is
        (Compute_Resolved
           (Adi.CSS_Parser.Styles_For_Class (W_Sheet, Class) (Part).Style, State, No_States));

      function Pad (S : Resolved_Style) return Float is
        (if S.Padding.Kind = Gap_Uniform then S.Padding.All_Sides.Amount else -1.0);

      Doc_CSS : constant String :=
        ".a, .b { color: red; &:hover { color: blue } & > p { color: green }"
        & " .c & { color: navy } span { color: gray } background-color: red;"
        & " @media (min-width: 1px) { color: teal } }"
        & ".d { &.e, & + .f { color: lime } }"
        & ".g { color: red; @media print { color: blue } }"
        & ".z { color: olive }"
        & ".t { &div { color: red } &-x { color: red } & * { color: lime } }";
      Doc : Adi.CSS_Parser.Rule_Sheet;
      Doc_OK : Boolean;
      Seen : Unbounded_String;
   begin
      Put_Line ("Test: nesting");
      Adi.CSS_Parser.Load_String (W_Sheet, Widget_CSS, W_OK);
      Test_Support.Assert (W_OK, "a nested widget sheet loads");
      Test_Support.Assert (Pad (R ("nest")) = 1.0 and then R ("nest").Margin (Top).Length.Amount = 3.0,
                           "a rule's declarations either side of a nested rule");
      Test_Support.Assert (Pad (R ("nest", State => [No_States with delta State_Hovered => True])) = 2.0,
                           "&:hover is the rule's hover state");
      Test_Support.Assert (Pad (R ("nest", Label_Part)) = 4.0, "&::label is its part");
      Test_Support.Assert (Pad (R ("after")) = 5.0, "the rule after a nested one is kept");
      Test_Support.Assert
        (Pad (R ("nl", State => [No_States with delta State_Focused => True])) = 6.0
           and then Pad (R ("nm", State => [No_States with delta State_Focused => True])) = 6.0,
         "& stands for each of a list's selectors");
      Test_Support.Assert (Pad (R ("drop")) = 9.0,
                           "a descendant rule, a nested at-rule and a typed & are dropped, "
                           & "the rule's own declarations kept");
      Test_Support.Assert (not Adi.CSS_Parser.Has_Tag (W_Sheet, "button"),
                           "button& writes button.drop, no type selector of its own");
      Test_Support.Assert (Pad (R ("deep")) = 0.0, "a rule past Max_Rule_Nesting is dropped");
      Test_Support.Assert (Pad (R ("last")) = 13.0, "and the sheet read on after it");
      Test_Support.Assert (not Adi.CSS_Parser.Has_Class (W_Sheet, "aa-bb"),
                           "& before a name is invalid, no .aa-bb");

      Adi.CSS_Parser.Load_Rules (Doc, Doc_CSS, Doc_OK, Report => False);
      Test_Support.Assert (Doc_OK, "a nested document sheet loads");
      for I in 1 .. Adi.CSS_Parser.Written_Count (Doc) loop
         Append (Seen, Adi.CSS_Parser.Written_Selector (Doc, I) & "|");
      end loop;
      Test_Support.Assert
        (To_String (Seen) =
           ".a|.b|:is(.a, .b):hover|:is(.a, .b) > p|.c :is(.a, .b)|:is(.a, .b) span|"
           & ".a|.b|.d.e|.d + .f|.g|.z|.t *|",
         "a document's nested selectors, :is() for a list, in the order written: "
         & To_String (Seen));
      declare
         Trailing : constant Style_Rules := Adi.CSS_Parser.Written_Rules (Doc, 7);
      begin
         Test_Support.Assert
           (Opt_Bg_Color.Is_Set (Trailing.Background_Color)
              and then not Opt_Text_Color.Is_Specified (Trailing.Color),
            "the declarations after the nested rules follow them as a rule "
            & "(@media resolved by Adi.CSS_Media before the parse)");
      end;
   end Test_Nesting;

   --  The font shorthand, bolder and lighter, larger and smaller and the
   --  absolute-size keywords.
   procedure Test_Font_Shorthand is
      Font_CSS : constant String :=
        ".f1 { font: italic bold 12px/1.5 ""Open Sans"", sans-serif; }"
        & ".f2 { font-weight: bold; font-style: italic; line-height: 2; font: 10px serif; }"
        & ".f3 { font: small-caps 600 condensed larger/20px Arial; }"
        & ".f4 { font: oblique 10deg 1em x; }"
        & ".fbad1 { font-size: 3px; font: bold Arial; }"
        & ".fbad2 { font-size: 3px; font: 12px; }"
        & ".fbad3 { font-size: 3px; font: bold bold 12px x; }"
        & ".f5 { font-size: 3px; font: menu; }"
        & ".kw { font-size: x-large; } .sm { font-size: smaller; } .xs { font-size: xx-small; }"
        & ".w { font-weight: bolder; } .l { font-weight: lighter; }"
        & ".ob { font-style: oblique -20deg; } .obbad { font-style: oblique 100deg; }";
      F_Sheet : Adi.CSS_Parser.Stylesheet;
      F_OK    : Boolean;

      function R (Class : String) return Resolved_Style is
        (Compute_Resolved
           (Adi.CSS_Parser.Styles_For_Class (F_Sheet, Class) (Main_Part).Style,
            No_States, No_States));

      function Px_Is (L : Length_Value; V : Float) return Boolean is
        (L.Unit = Px and then Nearly_Equal (L.Amount, V, 0.001));
   begin
      Put_Line ("Test: font shorthand");
      Adi.CSS_Parser.Load_String (F_Sheet, Font_CSS, F_OK);
      Test_Support.Assert (F_OK, "the font sheet loads");
      declare
         S : constant Resolved_Style := R ("f1");
      begin
         Test_Support.Assert
           (S.Font_Style = Style_Italic and then S.Font_Weight = Weight_Bold
              and then Px_Is (S.Font_Size, 12.0)
              and then S.Line_Height.Kind = LH_Number
              and then Nearly_Equal (S.Line_Height.Multiplier, 1.5),
            "font: italic bold 12px/1.5 family");
      end;
      Test_Support.Assert
        (R ("f2").Font_Weight = Weight_Normal and then R ("f2").Font_Style = Style_Normal
           and then R ("f2").Line_Height.Kind = LH_Normal and then Px_Is (R ("f2").Font_Size, 10.0),
         "font resets the longhands it omits");
      Test_Support.Assert
        (R ("f3").Font_Weight = Weight_Semi_Bold
           and then R ("f3").Font_Size.Unit = Em
           and then Nearly_Equal (R ("f3").Font_Size.Amount, 1.2)
           and then R ("f3").Line_Height.Kind = LH_Length,
         "small-caps and a width keyword are read; larger/20px");
      Test_Support.Assert
        (R ("f4").Font_Style = Style_Oblique and then R ("f4").Font_Size.Unit = Em,
         "oblique with an angle");
      Test_Support.Assert
        (Px_Is (R ("fbad1").Font_Size, 3.0) and then Px_Is (R ("fbad2").Font_Size, 3.0)
           and then Px_Is (R ("fbad3").Font_Size, 3.0),
         "font without a size or a family, or naming a weight twice, is dropped");
      Test_Support.Assert
        (Px_Is (R ("f5").Font_Size, 16.0) and then R ("f5").Font_Weight = Weight_Normal,
         "a system font keyword sets the initial values");
      Test_Support.Assert
        (Px_Is (R ("kw").Font_Size, 24.0) and then Px_Is (R ("xs").Font_Size, 9.0)
           and then R ("sm").Font_Size.Unit = Em
           and then Nearly_Equal (R ("sm").Font_Size.Amount, 5.0 / 6.0),
         "absolute-size keywords and smaller");
      Test_Support.Assert
        (R ("w").Font_Weight = Weight_Bold and then R ("l").Font_Weight = Weight_Thin,
         "bolder and lighter step from the initial weight");
      Test_Support.Assert
        (R ("ob").Font_Style = Style_Oblique and then R ("obbad").Font_Style = Style_Normal,
         "font-style: oblique takes an angle to 90deg");
      Test_Support.Assert
        (Resolve (Inherit_From ((Font_Weight => Set (Weight_Bold), others => <>),
                                (Font_Weight => Set (Weight_Bolder), others => <>))).Font_Weight
           = Weight_Black
         and then Resolve (Inherit_From ((Font_Weight => Set (Weight_Bolder), others => <>),
                                         (Font_Weight => Set (Weight_Lighter), others => <>))).Font_Weight
           = Weight_Normal,
         "a part's bolder or lighter steps from the weight it inherits");
      Test_Support.Assert
        ((for all W in Absolute_Font_Weight => Computed_Weight (W, Weight_Black) = W)
           and then Computed_Weight (Weight_Bolder, Weight_Light) = Weight_Normal
           and then Computed_Weight (Weight_Bolder, Weight_Medium) = Weight_Bold
           and then Computed_Weight (Weight_Bolder, Weight_Semi_Bold) = Weight_Black
           and then Computed_Weight (Weight_Lighter, Weight_Semi_Bold) = Weight_Normal
           and then Computed_Weight (Weight_Lighter, Weight_Extra_Bold) = Weight_Bold
           and then Computed_Weight (Weight_Lighter, Weight_Medium) = Weight_Thin,
         "the relative weights table of CSS Fonts 4");
      Test_Support.Assert
        (not Opt_Font_Size.Is_Specified (Adi.CSS_Parser.Declaration_Rules ("font", "-1px x").Font_Size)
           and then Opt_Font_Size.Is_Set (Adi.CSS_Parser.Declaration_Rules ("font", "1px x").Font_Size),
         "a document refuses a negative font size in the shorthand");
   end Test_Font_Shorthand;

   --  justify-items, justify-self, the place-* shorthands and
   --  display: flow-root.
   procedure Test_Box_Alignment is
      Align_CSS : constant String :=
        ".ji { justify-items: safe  center; } .jl { justify-items: right legacy; }"
        & ".js { justify-self: last baseline; } .jsa { justify-self: auto; }"
        & ".jbad { justify-items: start; justify-items: auto; justify-self: legacy; }"
        & ".pi { place-items: center; } .ps { place-self: end stretch; }"
        & ".pc { place-content: space-between center; }"
        & ".pbad { place-items: start; place-items: center legacy; place-content: baseline; }"
        & ".fr { display: flow-root; } .pcs { place-content: stretch; }"
        & ".nrm { align-items: normal; align-self: normal; align-content: space-evenly; }"
        & ".pw { place-items: safe center; } .pf { place-self: first baseline; }"
        & ".pu { place-items: center unsafe end; } .as { align-items: safe  end; }"
        & ".own { place-items: self-start; place-self: safe self-end; }";
      A_Sheet : Adi.CSS_Parser.Stylesheet;
      A_OK    : Boolean;

      function R (Class : String) return Resolved_Style is
        (Compute_Resolved
           (Adi.CSS_Parser.Styles_For_Class (A_Sheet, Class) (Main_Part).Style,
            No_States, No_States));
   begin
      Put_Line ("Test: box alignment");
      Adi.CSS_Parser.Load_String (A_Sheet, Align_CSS, A_OK);
      Test_Support.Assert (A_OK, "the alignment sheet loads");
      Test_Support.Assert
        (R ("ji").Justify_Items = Justify_Center and then R ("jl").Justify_Items = Justify_Legacy_Right
           and then R ("js").Justify_Self = Justify_Last_Baseline
           and then R ("jsa").Justify_Self = Justify_Auto,
         "justify-items and justify-self");
      Test_Support.Assert
        (R ("jbad").Justify_Items = Justify_Start and then R ("jbad").Justify_Self = Justify_Auto,
         "auto is justify-self's alone, legacy justify-items'");
      Test_Support.Assert
        (R ("pi").Align_Items = Center and then R ("pi").Justify_Items = Justify_Center,
         "place-items gives both");
      Test_Support.Assert
        (R ("ps").Align_Self = Flex_End and then R ("ps").Justify_Self = Justify_Stretch,
         "place-self: end stretch");
      Test_Support.Assert
        (R ("pc").Align_Content = Space_Between and then R ("pc").Justify_Content = Center,
         "place-content: space-between center");
      Test_Support.Assert
        (R ("pcs").Align_Content = Stretch and then R ("pcs").Justify_Content = Stretch
           and then R ("nrm").Align_Items = Normal and then R ("nrm").Align_Self = Normal
           and then R ("nrm").Align_Content = Space_Evenly
           and then R ("ji").Justify_Content = Normal and then R ("ji").Align_Items = Normal
           and then R ("ji").Align_Content = Normal and then R ("ji").Align_Self = Auto,
         "stretch, normal and space-evenly, and the initial values");
      Test_Support.Assert
        (R ("pbad").Align_Items = Flex_Start and then R ("pbad").Justify_Items = Justify_Start
           and then R ("pbad").Align_Content = Default_Align_Content,
         "place-items with a legacy value and place-content: baseline are dropped");
      Test_Support.Assert
        (R ("pw").Align_Items = Center and then R ("pw").Justify_Items = Justify_Center
           and then R ("pf").Align_Self = Baseline and then R ("pf").Justify_Self = Justify_Baseline
           and then R ("pu").Align_Items = Center and then R ("pu").Justify_Items = Justify_End
           and then R ("as").Align_Items = Flex_End,
         "either half of a place-* value may be words, safe and first baseline among them");
      Test_Support.Assert
        (R ("own").Align_Items = Self_Start and then R ("own").Justify_Items = Justify_Self_Start
           and then R ("own").Align_Self = Self_End
           and then R ("own").Justify_Self = Justify_Self_End,
         "self-start and self-end are not start and end");
      Test_Support.Assert
        (R ("fr").Display = Default_Display,
         "display: flow-root is the HTML view's");
      Test_Support.Assert
        (Opt_Display.Is_Set (Adi.CSS_Parser.Declaration_Rules ("display", "flow-root").Display)
           and then Adi.CSS_Parser.Declaration_Rules ("display", "flow-root").Display.Value = Flow_Root,
         "which a document reads");
   end Test_Box_Alignment;

   --  What nesting writes stays within Max_Nesting_Bytes: a long
   --  selector over thousands of nested rules is not written out again
   --  for each.
   procedure Test_Nesting_Limits is
      --  A rule whose selector is Selector_Length characters, holding
      --  Children times Child.
      function Sheet_Of (Selector_Length, Children : Natural; Child : String) return String is
         R : Unbounded_String := To_Unbounded_String (".p");
      begin
         for K in 1 .. Selector_Length - 2 loop
            Append (R, 'a');
         end loop;
         Append (R, " {");
         for K in 1 .. Children loop
            Append (R, Child);
         end loop;
         Append (R, "}");
         return To_String (R);
      end Sheet_Of;

      procedure Check (Selector_Length, Children : Natural; Child, What : String;
                       Max_Rules : Natural) is
         Doc : Adi.CSS_Parser.Rule_Sheet;
         OK  : Boolean;
         CSS : constant String := Sheet_Of (Selector_Length, Children, Child);
         Written : Natural := 0;
      begin
         Adi.CSS_Parser.Load_Rules (Doc, CSS, OK, Report => False);
         for I in 1 .. Adi.CSS_Parser.Written_Count (Doc) loop
            Written := Written + Adi.CSS_Parser.Written_Selector (Doc, I)'Length;
         end loop;
         Test_Support.Assert
           (OK and then Adi.CSS_Parser.Written_Count (Doc) <= Max_Rules
            and then Written <= CSS'Length + Adi.CSS_Parser.Max_Nesting_Bytes,
            What & ":" & Natural'Image (Adi.CSS_Parser.Written_Count (Doc)) & " rules,"
            & Natural'Image (Written) & " selector characters");
      end Check;
   begin
      Put_Line ("Test: nesting limits");
      Check (85_000, 3_000, "a:b;.y{}",
             "a selector past Max_Nested_Selector_Length writes its rule once", 1);
      Check (4_000, 3_000, "a:b;&{c:d}",
             "selector text written for nested rules stays within Max_Nesting_Bytes", 6_001);
   end Test_Nesting_Limits;

   procedure Test_Color_Syntax is
      Taken : Boolean;
      Col   : Color_Value;
   begin
      Col := Color_Decl ("#f008", Taken);
      Test_Support.Assert (Taken and then Is_RGBA_Color (Col, 255, 0, 0, 0.533), "#f008 reads");
      Col := Color_Decl ("#11223380", Taken);
      Test_Support.Assert (Taken and then Is_RGBA_Color (Col, 17, 34, 51, 0.502), "#11223380 reads");
      Col := Color_Decl ("#abc", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 170, 187, 204), "#abc reads");
      Col := Color_Decl ("rgb(1 2 3)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 1, 2, 3), "rgb(1 2 3) reads");
      Col := Color_Decl ("rgb(1 2 3 / 0.5)", Taken);
      Test_Support.Assert (Taken and then Is_RGBA_Color (Col, 1, 2, 3, 0.5), "rgb(1 2 3 / 0.5) reads");
      Col := Color_Decl ("rgb(1 2 3 / 50%)", Taken);
      Test_Support.Assert (Taken and then Is_RGBA_Color (Col, 1, 2, 3, 0.5), "rgb(1 2 3 / 50%) reads");
      Col := Color_Decl ("rgba(1, 2, 3)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 1, 2, 3), "rgba(1, 2, 3) reads");
      Col := Color_Decl ("rgb(1, 2, 3, .5)", Taken);
      Test_Support.Assert (Taken and then Is_RGBA_Color (Col, 1, 2, 3, 0.5), "rgb(1, 2, 3, .5) reads");
      Col := Color_Decl ("rgba(1 2 3 / 1)", Taken);
      Test_Support.Assert (Taken and then Is_RGBA_Color (Col, 1, 2, 3, 1.0), "rgba(1 2 3 / 1) reads");
      Col := Color_Decl ("rgb(10%, 20%, 30%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 26, 51, 77), "rgb(10%, 20%, 30%) reads");
      Col := Color_Decl ("rgb(10% 20 30%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 26, 20, 77), "rgb(10% 20 30%) reads");
      Col := Color_Decl ("rgb(none 2 3)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 0, 2, 3), "rgb(none 2 3) reads");
      Col := Color_Decl ("rgb(1 2 3 / none)", Taken);
      Test_Support.Assert (Taken and then Is_RGBA_Color (Col, 1, 2, 3, 0.0), "rgb(1 2 3 / none) reads");
      Col := Color_Decl ("rgb(calc(100 + 27) 0 0)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 127, 0, 0), "rgb(calc(100 + 27) 0 0) reads");
      Col := Color_Decl ("rgb(-10 300 128.5)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 0, 255, 129), "rgb(-10 300 128.5) reads");
      Col := Color_Decl ("rgb(1e2 0 0)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 100, 0, 0), "rgb(1e2 0 0) reads");
      Col := Color_Decl ("RGB(1,2,3)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 1, 2, 3), "RGB(1,2,3) reads");
      Col := Color_Decl ("  rgb( 1 , 2 , 3 )  ", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 1, 2, 3), "  rgb( 1 , 2 , 3 )   reads");
      Col := Color_Decl ("hsl(0 100% 50%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 255, 0, 0), "hsl(0 100% 50%) reads");
      Col := Color_Decl ("hsla(240, 100%, 50%, 0.5)", Taken);
      Test_Support.Assert (Taken and then Is_RGBA_Color (Col, 0, 0, 255, 0.5), "hsla(240, 100%, 50%, 0.5) reads");
      Col := Color_Decl ("hsl(0.5turn 100% 50%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 0, 255, 255), "hsl(0.5turn 100% 50%) reads");
      Col := Color_Decl ("hsl(180 100 50)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 0, 255, 255), "hsl(180 100 50) reads");
      Col := Color_Decl ("hsl(-120 100% 50%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 0, 0, 255), "hsl(-120 100% 50%) reads");
      Col := Color_Decl ("hsl(120 -50% 50%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 128, 128, 128), "hsl(120 -50% 50%) reads");
      Col := Color_Decl ("hwb(0 0% 0%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 255, 0, 0), "hwb(0 0% 0%) reads");
      Col := Color_Decl ("hwb(none 100% 0%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 255, 255, 255), "hwb(none 100% 0%) reads");
      Col := Color_Decl ("lab(54.29 80.82 69.91)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 255, 0, 0), "lab(54.29 80.82 69.91) reads");
      Col := Color_Decl ("oklab(62.8% 56.2% 31.45%)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 255, 0, 0), "oklab(62.8% 56.2% 31.45%) reads");
      Col := Color_Decl ("oklch(0.628 0.2577 29.23deg)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 255, 0, 0), "oklch(0.628 0.2577 29.23deg) reads");
      Col := Color_Decl ("lch(54.29% 106.84 0.7129rad)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 255, 0, 0), "lch(54.29% 106.84 0.7129rad) reads");
      Col := Color_Decl ("color-mix(in srgb, red, blue)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 128, 0, 128), "color-mix(in srgb, red, blue) reads");
      Col := Color_Decl ("color-mix(in oklch, red 100%, blue)", Taken);
      Test_Support.Assert (Taken and then Is_RGB_Color (Col, 255, 0, 0), "color-mix(in oklch, red 100%, blue) reads");
      Col := Color_Decl ("rebeccapurple", Taken);
      Test_Support.Assert (Taken and then Is_Named_Color (Col, Rebecca_Purple), "rebeccapurple reads");
      Test_Support.Assert (not Color_Taken ("rgb(1, 2)"), "rgb(1, 2) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1, 2, 3, 4, 5)"), "rgb(1, 2, 3, 4, 5) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1 2)"), "rgb(1 2) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1 2 3 4)"), "rgb(1 2 3 4) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1, 2 3)"), "rgb(1, 2 3) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1 2 3, 0.5)"), "rgb(1 2 3, 0.5) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1, 2, 3 / 0.5)"), "rgb(1, 2, 3 / 0.5) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1px, 2, 3)"), "rgb(1px, 2, 3) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1, 2%, 3)"), "rgb(1, 2%, 3) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(none, 2, 3)"), "rgb(none, 2, 3) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb (1,2,3)"), "rgb (1,2,3) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1 2 3 / 50deg)"), "rgb(1 2 3 / 50deg) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1 2 3 / 0.5 / 1)"), "rgb(1 2 3 / 0.5 / 1) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1 2 3))"), "rgb(1 2 3)) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1 2 3"), "rgb(1 2 3 is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(,1,2,3)"), "rgb(,1,2,3) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1,,2,3)"), "rgb(1,,2,3) is invalid");
      Test_Support.Assert (not Color_Taken ("rgb()"), "rgb() is invalid");
      Test_Support.Assert (not Color_Taken ("hsl(120, 100, 50)"), "hsl(120, 100, 50) is invalid");
      Test_Support.Assert (not Color_Taken ("hsl(120% 50% 50%)"), "hsl(120% 50% 50%) is invalid");
      Test_Support.Assert (not Color_Taken ("hsl(120 50deg 50%)"), "hsl(120 50deg 50%) is invalid");
      Test_Support.Assert (not Color_Taken ("hwb(120, 0%, 0%)"), "hwb(120, 0%, 0%) is invalid");
      Test_Support.Assert (not Color_Taken ("lab(50% 10deg 0)"), "lab(50% 10deg 0) is invalid");
      Test_Support.Assert (not Color_Taken ("oklch(0.5 0.1 30%)"), "oklch(0.5 0.1 30%) is invalid");
      Test_Support.Assert (not Color_Taken ("lab(50%, 10, 0)"), "lab(50%, 10, 0) is invalid");
      Test_Support.Assert (not Color_Taken ("color(srgb 1 0 0)"), "color(srgb 1 0 0) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, red)"), "color-mix(in srgb, red) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(srgb, red, blue)"), "color-mix(srgb, red, blue) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, red 120%, blue)"), "color-mix(in srgb, red 120%, blue) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, red -1%, blue)"), "color-mix(in srgb, red -1%, blue) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, red 0%, blue 0%)"), "color-mix(in srgb, red 0%, blue 0%) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, red 10% 20%, blue)"), "color-mix(in srgb, red 10% 20%, blue) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, red blue, blue)"), "color-mix(in srgb, red blue, blue) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in hsl shorter, red, blue)"), "color-mix(in hsl shorter, red, blue) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb longer hue, red, blue)"), "color-mix(in srgb longer hue, red, blue) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in display-p3, red, blue)"), "color-mix(in display-p3, red, blue) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, currentcolor, red)"), "color-mix(in srgb, currentcolor, red) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, inherit, red)"), "color-mix(in srgb, inherit, red) is invalid");
      Test_Support.Assert (not Color_Taken ("color-mix(in srgb, red, blue, lime)"), "color-mix(in srgb, red, blue, lime) is invalid");
      Test_Support.Assert (not Color_Taken ("#12345"), "#12345 is invalid");
      Test_Support.Assert (not Color_Taken ("#ggg"), "#ggg is invalid");
      Test_Support.Assert (not Color_Taken ("#"), "# is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(from red r g b)"), "rgb(from red r g b) is invalid");
      Test_Support.Assert (not Color_Taken ("notacolor"), "notacolor is invalid");
      Test_Support.Assert (not Color_Taken ("rgb(1 2 3)x"), "rgb(1 2 3)x is invalid");
      Test_Support.Assert (not Color_Taken ("red blue"), "red blue is invalid");
   end Test_Color_Syntax;

   procedure Test_Shadow_Takes_Any_Colour is
      function Shadow_Of (Value : String) return Box_Shadow_Value is
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Load_String
           (S, ".sh { box-shadow: " & Value & "; }", OK_S);
         Test_Support.Assert (OK_S, "the sheet loads: " & Value);
         declare
            Styles : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (S, "sh");
            R : constant Resolved_Style :=
              Compute_Resolved
                (Styles (Main_Part).Style, No_States, No_States);
         begin
            return R.Box_Shadow;
         end;
      end Shadow_Of;

      Named : constant Box_Shadow_Value := Shadow_Of ("1px 2px 4px red");
      Hex   : constant Box_Shadow_Value := Shadow_Of ("1px 2px 4px #ff8800");
      Func  : constant Box_Shadow_Value :=
        Shadow_Of ("1px 2px 4px rgba(1, 2, 3, 0.5)");
      Plain : constant Box_Shadow_Value := Shadow_Of ("1px 2px 4px");
      --  Four distinct lengths, so a pair read in the wrong order or a
      --  spread left behind shows up as a value rather than a zero.
      Spread : constant Box_Shadow_Value :=
        Shadow_Of ("1px 2px 3px 4px red");
      --  CSS puts the colour before or after the lengths.
      First  : constant Box_Shadow_Value := Shadow_Of ("red 1px 2px 3px");
   begin
      Test_Support.Assert
        (Is_Named_Color (Named.Color, Red), "a named colour is read");
      Test_Support.Assert
        (Named.Offset_Y.Amount = 2.0 and then Named.Blur_Radius.Amount = 4.0,
         "and the lengths beside it stand");
      Test_Support.Assert
        (Is_RGB_Color (Hex.Color, 255, 136, 0), "a hex colour is read");
      Test_Support.Assert
        (Hex.Blur_Radius.Amount = 4.0, "and its lengths stand");
      Test_Support.Assert
        (Is_RGBA_Color (Func.Color, 1, 2, 3, 0.5), "so is a function one");
      Test_Support.Assert
        (Plain.Offset_X.Amount = 1.0 and then Plain.Offset_Y.Amount = 2.0,
         "a shadow of lengths alone keeps them");

      Test_Support.Assert
        (Spread.Offset_X.Amount = 1.0
           and then Spread.Offset_Y.Amount = 2.0
           and then Spread.Blur_Radius.Amount = 3.0
           and then Spread.Spread_Radius.Amount = 4.0,
         "four lengths land in the order they were written");
      Test_Support.Assert
        (Is_Named_Color (Spread.Color, Red), "beside their colour");

      Test_Support.Assert
        (Is_Named_Color (First.Color, Red)
           and then First.Offset_X.Amount = 1.0
           and then First.Offset_Y.Amount = 2.0
           and then First.Blur_Radius.Amount = 3.0,
         "a colour written first leaves the lengths in order");
   end Test_Shadow_Takes_Any_Colour;

   --  none is the initial value of both grid-template properties and
   --  names no explicit track. CSS leaves what appears to the implicit
   --  grid and grid-auto-*, neither of which Adi carries, so a count of
   --  zero is what stands for it -- the value Grid_Rows already uses.
   procedure Test_Grid_Template_None is
      function Resolved (Text : String) return Resolved_Style is
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Load_String (S, ".g { " & Text & " }", OK_S);
         Test_Support.Assert (OK_S, "the sheet loads: " & Text);
         declare
            Styles : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (S, "g");
         begin
            return Compute_Resolved
              (Styles (Main_Part).Style, No_States, No_States);
         end;
      end Resolved;

      Named : constant Resolved_Style :=
        Resolved ("grid-template-columns: 1fr 2fr; grid-template-rows: 3;");
      Cleared : constant Resolved_Style :=
        Resolved ("grid-template-columns: 1fr 2fr;"
                  & " grid-template-columns: none;"
                  & " grid-template-rows: none;");
   begin
      Test_Support.Assert
        (Named.Grid_Columns = 2 and then Grid_Column_Tracks (Named).Count = 2,
         "a track list names its tracks");
      Test_Support.Assert (Named.Grid_Rows = 3, "and a count its rows");

      Test_Support.Assert
        (Cleared.Grid_Columns = 0
           and then Grid_Column_Tracks (Cleared).Count = 0,
         "none leaves a column count of zero, and the tracks with it");
      Test_Support.Assert
        (Cleared.Grid_Rows = 0, "and a row count of zero");
   end Test_Grid_Template_None;

   --  A track list is a list of track sizes, and a value naming
   --  anything else is one the property can hold none of: CSS drops
   --  the declaration whole. Counting the tokens instead would make
   --  "red blue" two columns. The count-only form is for a list this
   --  grammar reads and the track array cannot hold, which is the cap
   --  and nothing else. tools/test_css_to_ada.py drives this same
   --  table through the generator.
   --  grid-template-areas, grid-area and grid-template, and the track
   --  tokens Wikipedia's grid writes.
   procedure Test_Grid_Areas is
      use type Adi.CSS_Parser.Testing.Count;
      Sheet : Adi.CSS_Parser.Stylesheet;

      --  The rule's resolved style, and how many values it dropped.
      function Load (Decls : String) return Resolved_Style is
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String (Sheet, ".g { " & Decls & " }", OK_S);
         Test_Support.Assert (OK_S, "the sheet loads: " & Decls);
         declare
            Styles : constant Part_Style_Array :=
              Adi.CSS_Parser.Styles_For_Class (Sheet, "g");
         begin
            return Compute_Resolved (Styles (Main_Part).Style, No_States, No_States);
         end;
      end Load;

      function Dropped return Natural is
        (Natural (Adi.CSS_Parser.Testing.Invalid_Value_Count));

      procedure Areas (Value, Want : String) is
         S : constant Resolved_Style := Load ("grid-template-areas: " & Value & ";");
      begin
         Test_Support.Assert
           (Dropped = 0 and then Text_Of (S.Grid_Template_Areas) = Want,
            "grid-template-areas: " & Value & " reads as """ & Want & """, got """
            & Text_Of (S.Grid_Template_Areas) & """");
      end Areas;

      procedure Bad (Decl : String) is
         S : constant Resolved_Style := Load (Decl & ";");
      begin
         Test_Support.Assert
           (Dropped = 1 and then S.Grid_Template_Areas = No_Grid_Areas
            and then S.Grid_Lines = No_Grid_Lines
            and then Grid_Column_Tracks (S).Count = 0,
            Decl & " is dropped");
      end Bad;

      --  The line S names at E, and whether it names one.
      function Line_At (S : Resolved_Style; E : Grid_Line_Edge) return Grid_Line_Value is
        (Lines_Of (S.Grid_Lines) (E).Line);
      function Named (S : Resolved_Style; E : Grid_Line_Edge) return Boolean is
        (Lines_Of (S.Grid_Lines) (E).State = Line_Named);
   begin
      Test_Support.Section ("grid-template-areas, grid-area and grid-template");

      Areas ("'a a' 'b c'", "a a/b c");
      Areas ("""head head"" ""nav main""", "head head/nav main");
      Areas ("'a ... b'", "a . b");
      Areas ("'  a   b  '" & ASCII.LF & "  'c d'", "a b/c d");
      Areas ("'titlebar-cx .' 'titlebar columnEnd'", "titlebar-cx ./titlebar columnEnd");
      Areas ("'x'", "x");
      Areas ("none", "");

      Bad ("grid-template-areas: 'a b' 'b a'");
      Bad ("grid-template-areas: 'a b' 'c'");
      Bad ("grid-template-areas: a b");
      Bad ("grid-template-areas: 'a b");
      Bad ("grid-template-areas: 'a+b'");
      Bad ("grid-template-areas: ''");
      Bad ("grid-template-areas: 'a . a'");
      Bad ("grid-template-areas: '1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17'");

      declare
         S : constant Resolved_Style := Load ("grid-area: pageContent;");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then (for all E in Grid_Line_Edge =>
                        Named (S, E) and then Text_Of (Line_At (S, E).Name) = "pageContent"
                        and then Line_At (S, E).Number = 0 and then not Line_At (S, E).Span)
            and then S.Grid_Row = 0 and then S.Grid_Column = 0
            and then S.Grid_Row_Span = 1 and then S.Grid_Column_Span = 1,
            "grid-area: a name names the area, its lines auto");
      end;
      declare
         S : constant Resolved_Style := Load ("grid-area: 2 / 3 / span 2 / 6;");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then Line_At (S, Row_Start_Line) = (Number => 2, others => <>)
            and then Line_At (S, Column_Start_Line) = (Number => 3, others => <>)
            and then Line_At (S, Row_End_Line) = (Number => 2, Span => True, others => <>)
            and then Line_At (S, Column_End_Line) = (Number => 6, others => <>)
            and then S.Grid_Row = 2 and then S.Grid_Column = 3
            and then S.Grid_Row_Span = 2 and then S.Grid_Column_Span = 3,
            "grid-area: lines and spans");
      end;
      declare
         S : constant Resolved_Style := Load ("grid-area: main; grid-area: 2;");
      begin
         Test_Support.Assert
           (Line_At (S, Row_Start_Line) = (Number => 2, others => <>)
            and then (for all E in Column_Start_Line .. Column_End_Line =>
                        Named (S, E) and then Line_At (S, E) = Auto_Grid_Line)
            and then S.Grid_Row = 2 and then S.Grid_Column = 0,
            "grid-area by lines takes the name off");
      end;
      declare
         S : constant Resolved_Style := Load ("grid-row: 3; grid-area: auto;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Row = 0
            and then (for all E in Grid_Line_Edge =>
                        Named (S, E) and then Line_At (S, E) = Auto_Grid_Line),
            "grid-area: auto puts every line back to auto");
      end;
      --  A span may start an area, and a line count from the end (CSS
      --  Grid 8.3).
      declare
         S : constant Resolved_Style := Load ("grid-area: span 2 / 1;");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then Line_At (S, Row_Start_Line) = (Number => 2, Span => True, others => <>)
            and then Line_At (S, Column_Start_Line) = (Number => 1, others => <>)
            and then Line_At (S, Row_End_Line) = Auto_Grid_Line,
            "grid-area: span 2 / 1 is a span and a line");
      end;
      declare
         S : constant Resolved_Style := Load ("grid-area: -1;");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then Line_At (S, Row_Start_Line) = (Number => -1, others => <>)
            and then Line_At (S, Column_Start_Line) = Auto_Grid_Line,
            "grid-area: -1 is the last row line");
      end;
      Bad ("grid-area: 1 / 2 / 3 / 4 / 5");
      Bad ("grid-area: a b");
      Bad ("grid-area: 2main");
      Bad ("grid-area: " & [1 .. 5000 => 'a']);

      declare
         S : constant Resolved_Style := Load
           ("grid-template-areas: 'a b';"
            & " grid-template: min-content 1fr min-content / 12.25rem minmax(0,1fr);");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Rows = 3 and then S.Grid_Columns = 2
            and then Grid_Column_Tracks (S) = Track_List
              ([Length_Track (Root_Em (12.25)),
                Minmax_Track ((By_Length, Zero_Length), (By_Flex, 1.0))])
            and then Grid_Row_Tracks (S) = Track_List
              ([Min_Content_Track, Fr_Track (1.0), Min_Content_Track])
            and then S.Grid_Template_Areas = No_Grid_Areas,
            "grid-template: rows / columns, and the areas reset");
      end;
      declare
         S : constant Resolved_Style := Load
           ("grid-template: auto / 15.5rem minmax(0,1fr);"
            & " grid-template-areas: 'headerStart headerEnd';");
      begin
         Test_Support.Assert
           (Text_Of (S.Grid_Template_Areas) = "headerStart headerEnd"
            and then S.Grid_Columns = 2 and then S.Grid_Rows = 1,
            "areas after grid-template stand");
      end;
      declare
         S : constant Resolved_Style := Load
           ("grid-template-columns: 1fr; grid-template: none;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Columns = 0 and then S.Grid_Rows = 0
            and then Grid_Column_Tracks (S).Count = 0,
            "grid-template: none");
      end;
      Bad ("grid-template: 1fr / red");

      --  Area strings: each row's size and names, auto without a size.
      declare
         S : constant Resolved_Style := Load
           ("grid-auto-rows: 10px; grid-auto-flow: column;"
            & " grid-template: [x] 'a b' 40px [y] [z] 'c c' [w] / auto 1fr;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Rows = 2 and then S.Grid_Columns = 2
            and then Text_Of (S.Grid_Template_Areas) = "a b/c c"
            and then Grid_Row_Tracks (S) = Track_List
              ([Length_Track (Px (40.0)), Auto_Track], Line_Names ("1 x/2 y z/3 w"))
            and then Grid_Column_Tracks (S) = Track_List ([Auto_Track, Fr_Track (1.0)])
            and then S.Auto_Rows /= No_Grid_Tracks and then S.Grid_Auto_Flow = Flow_Column,
            "grid-template with areas, the auto tracks and flow left alone");
      end;

      --  grid sets every value it covers.
      declare
         Before : constant String :=
           "grid-template: 'a' 1px / 2px; grid-auto-rows: 3px; grid-auto-columns: 4px;"
           & " grid-auto-flow: column; ";
         Rows : constant Resolved_Style :=
           Load (Before & "grid: auto-flow dense 20px 1fr / [n] 100px;");
         Cols : constant Resolved_Style := Load (Before & "grid: 1fr 0fr / auto-flow 10%;");
         None : constant Resolved_Style := Load (Before & "grid: none;");
      begin
         Test_Support.Assert
           (Rows.Grid_Rows = 0 and then Rows.Row_Tracks = No_Grid_Tracks
            and then Rows.Grid_Template_Areas = No_Grid_Areas
            and then Rows.Grid_Columns = 1
            and then Grid_Column_Tracks (Rows)
                       = Track_List ([Length_Track (Px (100.0))], Line_Names ("1 n"))
            and then Tracks_Of (Rows.Auto_Rows)
                       = Track_List ([Length_Track (Px (20.0)), Fr_Track (1.0)])
            and then Rows.Auto_Columns = No_Grid_Tracks
            and then Rows.Grid_Auto_Flow = Flow_Row_Dense,
            "grid: auto-flow rows / columns");
         Test_Support.Assert
           (Cols.Grid_Rows = 2 and then Cols.Grid_Columns = 0
            and then Grid_Row_Tracks (Cols) = Track_List ([Fr_Track (1.0), Fr_Track (0.0)])
            and then Cols.Column_Tracks = No_Grid_Tracks and then Cols.Auto_Rows = No_Grid_Tracks
            and then Tracks_Of (Cols.Auto_Columns) = Track_List ([Length_Track (Pct (10.0))])
            and then Cols.Grid_Auto_Flow = Flow_Column,
            "grid: rows / auto-flow columns");
         Test_Support.Assert
           (None.Grid_Rows = 0 and then None.Grid_Columns = 0
            and then None.Row_Tracks = No_Grid_Tracks and then None.Column_Tracks = No_Grid_Tracks
            and then None.Auto_Rows = No_Grid_Tracks and then None.Auto_Columns = No_Grid_Tracks
            and then None.Grid_Auto_Flow = Flow_Row
            and then None.Grid_Template_Areas = No_Grid_Areas,
            "grid: none");
      end;

      --  An auto-repeat is held once, its own lines' names beside it.
      declare
         S : constant Resolved_Style := Load
           ("grid-template-columns: [a] 10px repeat(auto-fit, [b] 20% [c] 1em) [d] 5px;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Columns = 4
            and then Grid_Column_Tracks (S) = Track_List
              ([Length_Track (Px (10.0)), Length_Track (Pct (20.0)), Length_Track (Em (1.0)),
                Length_Track (Px (5.0))],
               Line_Names ("1 a/4 d"), (Auto_Fit, 2, 3, Line_Names ("1 b/2 c"))),
            "repeat(auto-fit, ...)");
      end;
      --  Rows written as a count name no sizes; a calc() that comes out
      --  negative is zero.
      declare
         S : constant Resolved_Style := Load
           ("grid-template-rows: 1fr; grid-template-rows: 3;"
            & " grid-template-columns: calc(10px - 40px) fit-content(50%);");
      begin
         Test_Support.Assert
           (S.Grid_Rows = 3 and then S.Row_Tracks = No_Grid_Tracks
            and then Grid_Column_Tracks (S) = Track_List
              ([Length_Track (Zero_Length), Fit_Content_Track (Pct (50.0))]),
            "a row count, a negative calc() and fit-content()");
      end;

      declare
         S : constant Resolved_Style := Load
           ("grid-template-columns: min-content max-content minmax(100px, 2fr) 2em"
            & " minmax(auto, 30px) repeat(2, minmax(0, 1fr));");
      begin
         Test_Support.Assert
           (Dropped = 0 and then Grid_Column_Tracks (S).Count = 7
            and then Grid_Column_Tracks (S).Tracks (1 .. 7) =
              [Min_Content_Track, Max_Content_Track,
               Minmax_Track ((By_Length, Px (100.0)), (By_Flex, 2.0)),
               Length_Track (Em (2.0)),
               Minmax_Track ((Kind => By_Auto), (By_Length, Px (30.0))),
               Minmax_Track ((By_Length, Px (0.0)), (By_Flex, 1.0)),
               Minmax_Track ((By_Length, Px (0.0)), (By_Flex, 1.0))],
            "min-content, max-content, minmax, em and rem tracks");
      end;
      declare
         S : constant Resolved_Style := Load
           ("grid-template-columns: minmax(0, 59.25rem) minmax(10px, 2em) minmax(0, 3pix);");
      begin
         Test_Support.Assert
           (Grid_Column_Tracks (S) = Track_List
              ([Minmax_Track ((By_Length, Px (0.0)), (By_Length, Root_Em (59.25))),
                Minmax_Track ((By_Length, Px (10.0)), (By_Length, Em (2.0))),
                Minmax_Track ((By_Length, Px (0.0)), (By_Length, Pix (3.0)))]),
            "minmax with a length maximum grows up to it");
      end;
      declare
         S : constant Resolved_Style := Load
           ("grid-template-columns: minmax(min-content, 1fr) minmax(max-content, 2fr)"
            & " minmax(2em, auto) minmax(1.5rem, min-content) minmax(4pix, 10px)"
            & " minmax(auto, 1fr) minmax(300px, 100px);");
      begin
         Test_Support.Assert
           (Dropped = 0 and then Grid_Column_Tracks (S).Count = 7
            and then Grid_Column_Tracks (S).Tracks (1 .. 7) =
              [Minmax_Track ((Kind => By_Min_Content), (By_Flex, 1.0)),
               Minmax_Track ((Kind => By_Max_Content), (By_Flex, 2.0)),
               Minmax_Track ((By_Length, Em (2.0)), (Kind => By_Auto)),
               Minmax_Track ((By_Length, Root_Em (1.5)), (Kind => By_Min_Content)),
               Minmax_Track ((By_Length, Pix (4.0)), (By_Length, Px (10.0))),
               Minmax_Track ((Kind => By_Auto), (By_Flex, 1.0)),
               Minmax_Track ((By_Length, Px (300.0)), (By_Length, Px (100.0)))],
            "minmax keeps its minimum");
      end;
      declare
         S : constant Resolved_Style := Load
           ("grid-column-start: 3; grid-column-end: span 8;"
            & " grid-row-start: 2; grid-row-end: span 2;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Column = 3 and then S.Grid_Column_Span = 8
            and then S.Grid_Row = 2 and then S.Grid_Row_Span = 2,
            "the grid line longhands");
      end;
      declare
         S : constant Resolved_Style := Load ("grid-column: 1 / -1;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Column = 1 and then S.Grid_Column_Span = Grid_Span_To_End,
            "a column ending at -1 spans to the last line");
      end;
      declare
         S : constant Resolved_Style := Load ("grid-column-end: -1; grid-area: 2 / 1 / 3 / -1;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Column_Span = Grid_Span_To_End and then S.Grid_Row = 2,
            "grid-column-end and grid-area take -1 too");
      end;
      declare
         S : constant Resolved_Style := Load
           ("grid-gap: 4px 6px; grid-row-gap: 8px;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Gap.Kind = Gap_Separate,
            "grid-gap and grid-row-gap are gap and row-gap");
      end;
      declare
         S : constant Resolved_Style := Load
           ("box-shadow: 0 1px 2px 0 rgba(60,64,67,.3),0 1px 3px 1px rgba(60,64,67,.15);");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Box_Shadow /= Default_Box_Shadow,
            "a box-shadow list keeps its first shadow");
      end;
      --  A quiet load keeps the count of what it dropped.
      declare
         Quiet : Adi.CSS_Parser.Rule_Sheet;
         OK_Q  : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_Rules
           (Quiet, ".q { grid-row-end: 0; appearance: none; }", OK_Q, Report => False);
         Test_Support.Assert
           (OK_Q and then Dropped = 1
            and then Adi.CSS_Parser.Testing.Unsupported_Count = 1,
            "a quiet load still counts what it drops");
      end;
      declare
         S : constant Resolved_Style := Load ("box-shadow: 1px 1px red; box-shadow: none, 1px 1px red;");
      begin
         Test_Support.Assert (Dropped = 0 and then S.Box_Shadow = No_Shadow,
                              "a box-shadow list starting with none is none");
      end;
      --  An integer past Integer's range saturates, as browsers clamp
      --  it.
      declare
         S : constant Resolved_Style := Load
           ("grid-column-start: 99999999999; grid-row-end: span 99999999999;");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then Line_At (S, Column_Start_Line) = (Number => Integer'Last, others => <>)
            and then Line_At (S, Row_End_Line)
                     = (Number => Integer'Last, Span => True, others => <>),
            "a placement integer past Integer'Last saturates");
      end;
      declare
         S : constant Resolved_Style := Load ("display: flex !important; order: 3!IMPORTANT;");
      begin
         Test_Support.Assert (Dropped = 0 and then S.Display = Flex and then S.Order = 3,
                              "a widget sheet reads !important declarations");
      end;
      declare
         procedure Flex (Value : String; G, Sh : Float; B : Flex_Basis_Value) is
            S : constant Resolved_Style := Load ("flex: " & Value & ";");
         begin
            Test_Support.Assert
              (Dropped = 0 and then Float (S.Flex_Grow) = G and then Float (S.Flex_Shrink) = Sh
               and then S.Flex_Basis = B,
               "flex: " & Value);
         end Flex;
      begin
         Flex ("1", 1.0, 1.0, Basis (Px (0.0)));
         Flex ("none", 0.0, 0.0, Auto_Basis);
         Flex ("auto", 1.0, 1.0, Auto_Basis);
         Flex ("2 3", 2.0, 3.0, Basis (Px (0.0)));
         Flex ("10px", 1.0, 1.0, Basis (Px (10.0)));
         Flex ("2 1 20px", 2.0, 1.0, Basis (Px (20.0)));
         Flex ("20px 2", 2.0, 1.0, Basis (Px (20.0)));
         Flex ("1 content", 1.0, 1.0, Content_Basis);
         Flex ("1 2 3", 1.0, 2.0, Basis (Px (3.0)));
      end;
      Bad ("flex: -1");
      Bad ("flex: 1 2 3 4");
      Bad ("flex: red");
      Bad ("flex: 1 10px 2");
      Bad ("flex: 10px 20px");
      declare
         S : constant Resolved_Style := Load
           ("padding-block: 1px 2px; padding-inline: 3px; margin-inline-start: auto;"
            & " margin-block-end: 7px; padding-inline-end: 9px;");
         P : constant Edge_Pixels := Adi.Layout_Util.Get_Padding_Px (S);
      begin
         Test_Support.Assert
           (Dropped = 0 and then P.Top = 1.0 and then P.Bottom = 2.0
            and then P.Left = 3.0 and then P.Right = 9.0,
            "logical padding maps to the physical sides");
         Test_Support.Assert (Adi.Layout_Util.Get_Margin_Px (S).Bottom = 7.0,
                              "margin-block-end is the bottom");
      end;
      Bad ("padding-block: 1px 2px 3px");
      Bad ("margin-inline: red");
      --  @media in a widget sheet is reported, not quietly taken.
      declare
         OK_M : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String
           (Sheet, "@media (min-width: 1px) { .m { order: 2; } } .n { order: 3; }", OK_M);
         Test_Support.Assert
           (OK_M and then Natural (Adi.CSS_Parser.Testing.Skipped_Selector_Count) = 1,
            "@media in a widget sheet is reported");
         Test_Support.Assert
           (Compute_Resolved (Adi.CSS_Parser.Styles_For_Class (Sheet, "n") (Main_Part).Style,
                              No_States, No_States).Order = 3,
            "and the rule after it stands");
         Test_Support.Assert
           (Compute_Resolved (Adi.CSS_Parser.Styles_For_Class (Sheet, "m") (Main_Part).Style,
                              No_States, No_States).Order /= 2,
            "and none inside it applies");
      end;
      declare
         S : constant Resolved_Style := Load ("display: flex; display: table;");
      begin
         Test_Support.Assert (Dropped = 1 and then S.Display = Flex,
                              "a widget sheet refuses display: table");
      end;
      declare
         S : constant Resolved_Style := Load ("display: table-caption;");
      begin
         Test_Support.Assert (Dropped = 1, "a widget sheet refuses display: table-caption");
      end;
      declare
         S : constant Resolved_Style := Load ("display: contents;");
         pragma Unreferenced (S);
      begin
         Test_Support.Assert (Dropped = 1, "and display: contents");
      end;
      --  content is the HTML view's: a widget sheet refuses it, and a
      --  document's reads strings, joined and unescaped.
      declare
         S : constant Resolved_Style := Load ("content: ""x"";");
      begin
         Test_Support.Assert (Dropped = 1 and then S.Content.Kind = Content_Normal,
                              "a widget sheet refuses content");
      end;
      declare
         procedure Doc (Decl : String; Want_Kind : Content_Kind; Want : String := "";
                        Drops : Natural := 0) is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decl & " }", OK_D, Report => False);
            declare
               C : constant Content_Value :=
                 Opt_Content.Resolve
                   (Adi.CSS_Parser.Base_Rules (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "d").Content);
            begin
               Test_Support.Assert
                 (OK_D and then Dropped = Drops and then C.Kind = Want_Kind
                  and then Text_Of (C.Text) = Want,
                  "content: " & Decl & " reads as """ & Want & """, got """ & Text_Of (C.Text) & """");
            end;
         end Doc;
         CR : constant String := [1 => ASCII.CR];
         LF : constant String := [1 => ASCII.LF];
      begin
         Doc ("content: ""a"" 'b';", Content_Text, "ab");
         Doc ("content: '';", Content_Text, "");
         Doc ("content: NONE;", Content_None);
         Doc ("content: normal;", Content_Normal);
         Doc ("content: ""\41 B"";", Content_Text, "AB");
         Doc ("content: ""\41" & CR & LF & "B"";", Content_Text, "AB");
         Doc ("content: ""a\" & CR & LF & "b"";", Content_Text, "ab");
         Doc ("content: ""q\""uote"";", Content_Text, "q""uote");
         Doc ("content: ""a" & LF & "b"";", Content_Normal, Drops => 1);
         Doc ("content: attr(title);", Content_Normal, Drops => 1);
         Doc ("content: none ""x"";", Content_Normal, Drops => 1);
         --  A ';' in a string, parentheses or brackets ends nothing.
         Doc ("content: "";"";", Content_Text, ";");
         Doc ("content: ""a;b"" 'c;\'d';", Content_Text, "a;bc;'d");
         Doc ("--u: url(data:image/png;base64,AA==); content: ""ok"";", Content_Text, "ok");
         --  A string left open ends with its line.
         Doc ("--f: Bob's;" & LF & " order: 1; content: ""after"";", Content_Text, "after");
      end;

      --  mask-image, mask-size and mask-position are the HTML view's.
      declare
         S : constant Resolved_Style := Load ("mask-image: url(a.svg); mask-size: 10px;");
         pragma Unreferenced (S);
      begin
         Test_Support.Assert (Dropped = 2, "a widget sheet refuses masks:" & Dropped'Image);
      end;
      declare
         Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
         OK_D      : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_Rules
           (Doc_Sheet,
            ".d { mask-image: url(""a.svg""); mask-size: calc(1em - 4px) auto;"
            & " mask-position: right bottom; } .e { mask-size: contain; mask-image: none; }",
            OK_D, Report => False);
         declare
            D : constant Style_Rules :=
              Adi.CSS_Parser.Base_Rules (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "d");
            E : constant Style_Rules :=
              Adi.CSS_Parser.Base_Rules (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "e");
            Img  : constant Background_Image_Value := Opt_Bg_Image.Resolve (D.Mask_Image);
            Size : constant Mask_Size_Value := Opt_Mask_Size.Resolve (D.Mask_Size);
            Pos  : constant Object_Position_Value := Opt_Mask_Pos.Resolve (D.Mask_Position);
         begin
            Test_Support.Assert
              (OK_D and then Dropped = 0 and then Img.Kind = Url_Image
               and then Text_Of (Img.URI) = "a.svg",
               "a document reads mask-image's URL");
            Test_Support.Assert
              (Size.Kind = Mask_Lengths and then not Size.Auto_Width and then Size.Auto_Height
               and then Adi.CSS_Calc.Image (Size.Width) = "calc(1em - 4px)",
               "mask-size takes a length and auto");
            Test_Support.Assert
              (Pos = Object_Position (Pct (100.0), Pct (100.0)),
               "mask-position takes keywords, as the percentages they are");
            Test_Support.Assert
              (Opt_Mask_Size.Resolve (E.Mask_Size).Kind = Mask_Contain
               and then Opt_Bg_Image.Resolve (E.Mask_Image).Kind = No_Image,
               "contain, and none");
         end;
      end;

      --  The background longhands past the image, and the shorthand's full
      --  grammar, are a document's; a widget sheet reads what it did.
      declare
         S : constant Resolved_Style :=
           Load ("background-image: url(a.png); background: red; background-size: cover;"
                 & " background: url(b.png) no-repeat;");
      begin
         Test_Support.Assert
           (Dropped = 2 and then S.Background_Color = C (Red)
            and then S.Background_Image = Background_Image_URL ("a.png")
            and then S.Background_Geometry = No_Background_Geometry,
            "a widget sheet's background is a color, its image one:" & Dropped'Image);
      end;
      declare
         function A (Name, Value : String) return Boolean renames Adi.CSS_Parser.Accepts;
         Taken : constant array (Positive range <>) of Unbounded_String :=
           [To_Unbounded_String ("none"), To_Unbounded_String ("#fff"),
            To_Unbounded_String ("#fff url(a/b.png) no-repeat scroll 0 0"),
            To_Unbounded_String ("url('a,b.png') center/cover no-repeat, red"),
            To_Unbounded_String ("url(a.png) right 10px bottom 20% / auto 5px repeat-x fixed"),
            To_Unbounded_String ("left 5px top padding-box url(a.png) border-box"),
            To_Unbounded_String ("linear-gradient(red, blue) 0 0 / 4px 4px, url(a.png), #000"),
            To_Unbounded_String ("url(a.png)no-repeat"), To_Unbounded_String ("url(""a.png"")0 0/4px")];
         Refused : constant array (Positive range <>) of Unbounded_String :=
           [To_Unbounded_String ("red blue"), To_Unbounded_String ("red, url(a.png)"),
            To_Unbounded_String ("url(a.png) url(b.png)"), To_Unbounded_String ("url(a.png) / cover"),
            To_Unbounded_String ("url(a.png) 0 0 / -1px"), To_Unbounded_String ("url(a.png) left left"),
            To_Unbounded_String ("url(a.png) 5px left"), To_Unbounded_String ("url(a.png) round"),
            To_Unbounded_String ("url(a.png),"), To_Unbounded_String (",url(a.png)"),
            To_Unbounded_String ("url(a.png), inherit"), To_Unbounded_String ("center center 5px")];
      begin
         for V of Taken loop
            Test_Support.Assert (A ("background", To_String (V)), "background: " & To_String (V));
         end loop;
         for V of Refused loop
            Test_Support.Assert
              (not A ("background", To_String (V)), "refused, background: " & To_String (V));
         end loop;
         Test_Support.Assert
           (A ("background-position", "-16px 0, center") and then A ("background-repeat", "repeat no-repeat")
            and then not A ("background-size", "-1px") and then not A ("background-repeat", "space")
            and then not A ("background-position", "top 1px bottom")
            and then not A ("background-position", "5px,"),
            "the longhands' grammars");
      end;

      --  transform and translate: lists that move a box in its plane,
      --  added up; one with any other function is dropped whole.
      declare
         S : constant Resolved_Style :=
           Load ("transform: translateX(1px); translate: 1px; transform: none; opacity: 0.5;");
      begin
         Test_Support.Assert
           (Dropped = 3 and then S.Opacity = 0.5 and then S.Translation = No_Value_Ref,
            "a widget sheet refuses transform and translate, and moves nothing");
      end;
      declare
         use type Adi.CSS_Calc.Expr;

         --  Decls in a document, both parts added: its two lengths, or
         --  "none".
         function Moved (Decls : String; Drops : Natural := 0) return String is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decls & " }", OK_D, Report => False);
            Test_Support.Assert
              (OK_D and then Dropped = Drops, "dropped of " & Decls & ":" & Dropped'Image);
            declare
               S : constant Resolved_Style :=
                 Resolve (Adi.CSS_Parser.Written_Slots (Doc_Sheet, 1));
               B : CSS_Box_Value;
            begin
               if S.Translation = No_Value_Ref then
                  return "none";
               end if;
               B := Box_Of (S.Translation);
               return Adi.CSS_Calc.Image (Adi.CSS_Calc.Calc (+B.Sides (Top) + (+B.Sides (Bottom))))
                 & ", " & Adi.CSS_Calc.Image (Adi.CSS_Calc.Calc (+B.Sides (Right) + (+B.Sides (Left))));
            end;
         end Moved;

         procedure Doc (Decls, Want : String; Drops : Natural := 0) is
            Got : constant String := Moved (Decls, Drops);
         begin
            Test_Support.Assert (Got = Want, Decls & " moves " & Got & ", not " & Want);
         end Doc;

         P1_2 : constant String := Moved ("translate: 1px 2px");
         Kept : constant String := "transform: translate(1px, 2px); transform: ";
         Refused : constant array (Positive range <>) of Unbounded_String :=
           [To_Unbounded_String ("scale(2)"), To_Unbounded_String ("scaleX(0)"),
            To_Unbounded_String ("scale(1, 2)"), To_Unbounded_String ("scale(1, 1, 1)"),
            To_Unbounded_String ("scale(1deg)"), To_Unbounded_String ("scaleX(1, 1)"),
            To_Unbounded_String ("scale()"), To_Unbounded_String ("rotate(1)"),
            To_Unbounded_String ("rotate(0px)"), To_Unbounded_String ("rotate(0, 0)"),
            To_Unbounded_String ("rotate()"), To_Unbounded_String ("skewX(1deg)"),
            To_Unbounded_String ("skew(0, 1turn)"), To_Unbounded_String ("scale3d(1, 1, 1)"),
            To_Unbounded_String ("matrix(1, 0, 0, 1, 0, 0)")];
      begin
         Doc ("transform: translate(1px, 2px)", P1_2);
         Doc ("transform: TranslateX(1px)translateY( 2px )", P1_2);
         Doc ("transform: translate(3px) translate(-2px, 2px)", P1_2);
         Doc ("transform: translate3d(1px, 2px, 0) translateZ(0px)", P1_2);
         Doc ("translate: 1px 2px 0px", P1_2);
         Doc ("transform: translateX(1px); translate: 0 2px", P1_2);
         Doc ("transform: translate(-50%, 4px) translateY(100%)", "-50%, calc((4px + 100%) + 0px)");
         Doc ("transform: translateX(-50%); translate: 8px", "calc(-50% + 8px), 0px");
         Doc ("transform: none; translate: none", "none");
         Doc ("transform: translateX(5px); transform: none; translate: 1px 2px", P1_2);
         Doc ("transform: translateX(5px); translate: 1px 2px; transform: initial", P1_2);
         Test_Support.Assert (Moved ("translate: 0px") /= "none", "a move by nothing is not none");
         Doc (Kept & "rotate(45deg)", P1_2, Drops => 1);
         --  Functions that do nothing, as Tailwind 3 writes them.
         Doc ("transform: translate(1px, 2px) rotate(0) skewX(0) skewY(0) scaleX(1) scaleY(1)", P1_2);
         Doc ("transform: scale(1, 1.0) SCALE(1) scaleZ(1) skew(0deg, 0) rotateX(0turn)"
              & " rotateY(0rad) rotateZ(-0grad) translate(1px, 2px)", P1_2);
         Test_Support.Assert (Moved ("transform: rotate(0deg)") /= "none", "nor is a turn by nothing");
         for Call of Refused loop
            Doc (Kept & "translateX(9px) " & To_String (Call), P1_2, Drops => 1);
         end loop;
         Doc (Kept & "translate3d(9px, 0, 1px)", P1_2, Drops => 1);
         Doc (Kept & "translate3d(9px, 0)", P1_2, Drops => 1);
         Doc (Kept & "translateZ(0%)", P1_2, Drops => 1);
         Doc (Kept & "translate(9px, 9px, 0px)", P1_2, Drops => 1);
         Doc (Kept & "translateY(9px, 9px)", P1_2, Drops => 1);
         Doc (Kept & "translate()", P1_2, Drops => 1);
         Doc (Kept & "translate(9px,)", P1_2, Drops => 1);
         Doc (Kept & "translate(9)", P1_2, Drops => 1);
         Doc (Kept & "translateX (9px)", P1_2, Drops => 1);
         Doc (Kept & "translateX(9px), translateY(9px)", P1_2, Drops => 1);
         Doc (Kept & "none translateX(9px)", P1_2, Drops => 1);
         Doc ("translate: 1px 2px; translate: 9px, 9px", P1_2, Drops => 1);
         Doc ("translate: 1px 2px; translate: 9px 9px 9px", P1_2, Drops => 1);
      end;
      Test_Support.Assert
        (Adi.CSS_Parser.Accepts ("transform", "translate(-50%, 0)")
         and then Adi.CSS_Parser.Accepts ("translate", "1px")
         and then Adi.CSS_Parser.Accepts ("overflow-wrap", "anywhere")
         and then Adi.CSS_Parser.Accepts ("word-wrap", "break-word")
         and then not Adi.CSS_Parser.Accepts ("word-break", "break-all")
         and then not Adi.CSS_Parser.Accepts ("transform", "rotate(1deg)")
         and then not Adi.CSS_Parser.Accepts ("transform", "scale(2)")
         and then Adi.CSS_Parser.Accepts ("transform", "rotate(0) scale(1)")
         and then not Adi.CSS_Parser.Accepts ("rotate", "1deg")
         and then not Adi.CSS_Parser.Accepts ("scale", "2"),
         "supports answers for what is drawn");

      --  calc(), min(), max() and clamp() wherever a length goes.
      declare
         S : constant Resolved_Style :=
           Load ("width: calc(100% - 16px); top: calc(1em + 1px);"
                 & " padding: max(4px, 1em) calc(2px * 3);"
                 & " margin: 0 calc(50% - 10px); font-size: clamp(10px, 2vw, 20px);"
                 & " border-width: calc(1px + 1px); gap: calc(1em - 2px);");
      begin
         Test_Support.Assert (Dropped = 0, "calc() lengths read, dropped:" & Dropped'Image);
         Test_Support.Assert
           (S.Width.Kind = Fixed
            and then Adi.CSS_Calc.Image (S.Width.Size) = "calc(100% - 16px)",
            "width keeps its expression");
         Test_Support.Assert
           (S.Top.Kind = Fixed and then Adi.CSS_Calc.Image (S.Top.Length) = "calc(1em + 1px)",
            "an inset keeps its expression");
         Test_Support.Assert
           (Adi.CSS_Calc.Image (S.Font_Size) = "calc(max(10px, min(2vw, 20px)))",
            "clamp() is max(MIN, min(VAL, MAX)): " & Adi.CSS_Calc.Image (S.Font_Size));
         Test_Support.Assert
           (S.Margin (Right).Kind = Fixed
            and then Adi.CSS_Calc.Image (S.Margin (Right).Length) = "calc(50% - 10px)"
            and then S.Margin (Left).Length = S.Margin (Right).Length,
            "a margin shorthand reads an expression among its values");
      end;
      declare
         S : constant Resolved_Style :=
           Load ("padding: 0.7ex 1.4ex; width: 2ch; top: 3ex;");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then S.Padding.Kind = Axis
            and then S.Padding.Vertical = Em (0.35)
            and then S.Padding.Horizontal = Em (0.7)
            and then S.Width.Kind = Fixed and then S.Width.Size = Em (1.0)
            and then S.Top.Kind = Fixed and then S.Top.Length = Em (1.5),
            "ex and ch read as half an em");
      end;
      declare
         S : constant Resolved_Style := Load ("width: calc(10px + 5px);");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Width.Kind = Fixed and then S.Width.Size = Px (15.0),
            "one unit folds to a length");
      end;
      declare
         S : constant Resolved_Style :=
           Load ("width: 10px; width: calc(10px+5px); padding: calc(1px * 2px);");
      begin
         Test_Support.Assert
           (Dropped = 2 and then S.Width.Kind = Fixed and then S.Width.Size = Px (10.0),
            "an expression the grammar refuses is dropped and reported");
      end;

      --  One of numbers alone goes where a number does, taken at the end
      --  of the property's range it is past (CSS Values 4, 10.12).
      declare
         S : constant Resolved_Style :=
           Load ("line-height: calc(1.5/1.25); opacity: calc(1 / 4); flex: calc(1 + 1) calc(-1) 3px;"
                 & " order: calc(5 / 2); stroke-width: max(2, 3); stroke-miterlimit: calc(1 / 2);");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then S.Line_Height.Kind = LH_Number
            and then Nearly_Equal (S.Line_Height.Multiplier, 1.2)
            and then S.Opacity = 0.25
            and then S.Flex_Grow = 2.0 and then S.Flex_Shrink = 0.0
            and then S.Order = 3
            and then S.Stroke_Width = Px (3.0) and then S.Stroke_Miterlimit = 1.0,
            "a math function of numbers is a number, dropped:" & Dropped'Image);
      end;
      declare
         S : constant Resolved_Style :=
           Load ("line-height: calc(-1); flex-grow: 3; flex-grow: calc(1px);");
      begin
         Test_Support.Assert
           (Dropped = 1 and then S.Line_Height.Multiplier = 0.0 and then S.Flex_Grow = 3.0,
            "but one of lengths is not, dropped:" & Dropped'Image);
      end;

      --  float and clear are the HTML view's: a widget sheet refuses
      --  them, CSS-wide keywords too, and a document's reads them.
      declare
         S : constant Resolved_Style :=
           Load ("float: left; clear: both; float: initial; clear: inherit;");
      begin
         Test_Support.Assert
           (Dropped = 4 and then S.Float_Mode = Float_None and then S.Clear_Mode = Clear_None,
            "a widget sheet refuses float and clear");
      end;
      declare
         procedure Doc (Decls : String; F : Float_Kind; C : Clear_Kind; Drops : Natural := 0) is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decls & " }", OK_D, Report => False);
            declare
               R : constant Style_Rules :=
                 Adi.CSS_Parser.Base_Rules (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "d");
            begin
               Test_Support.Assert
                 (OK_D and then Dropped = Drops
                  and then Opt_Float.Resolve (R.Float_Mode) = F
                  and then Opt_Clear.Resolve (R.Clear_Mode) = C,
                  "a document sheet reads " & Decls);
            end;
         end Doc;
      begin
         Doc ("float: left; clear: left;", Float_Left, Clear_Left);
         Doc ("float: RIGHT; clear: right;", Float_Right, Clear_Right);
         Doc ("float: inline-start; clear: inline-end;", Float_Left, Clear_Right);
         Doc ("float: inline-end; clear: both;", Float_Right, Clear_Both);
         Doc ("float: right; float: none; clear: both; clear: none;", Float_None, Clear_None);
         Doc ("float: right; float: initial;", Float_None, Clear_None);
         Doc ("float: right; float: center; clear: top;", Float_Right, Clear_None, Drops => 2);
      end;

      --  border-collapse too: a widget sheet refuses it, a document's
      --  reads separate and collapse.
      declare
         S : constant Resolved_Style :=
           Load ("border-collapse: collapse; border-collapse: initial;");
      begin
         Test_Support.Assert
           (Dropped = 2 and then S.Border_Collapse = Separate_Borders,
            "a widget sheet refuses border-collapse");
      end;
      declare
         procedure Doc (Decls : String; B : Border_Collapse_Value; Drops : Natural := 0) is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decls & " }", OK_D, Report => False);
            declare
               R : constant Style_Rules :=
                 Adi.CSS_Parser.Base_Rules (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "d");
            begin
               Test_Support.Assert
                 (OK_D and then Dropped = Drops
                  and then Opt_Border_Collapse.Resolve (R.Border_Collapse) = B,
                  "a document sheet reads " & Decls);
            end;
         end Doc;
      begin
         Doc ("border-collapse: collapse;", Collapse_Borders);
         Doc ("border-collapse: COLLAPSE;", Collapse_Borders);
         Doc ("border-collapse: collapse; border-collapse: separate;", Separate_Borders);
         Doc ("border-collapse: collapse; border-collapse: initial;", Separate_Borders);
         Doc ("border-collapse: collapse; border-collapse: merge;", Collapse_Borders, Drops => 1);
      end;

      --  caption-side: a document's top and bottom.
      Test_Support.Assert
        (Load ("caption-side: bottom;").Caption_Side = Caption_Top and then Dropped = 1,
         "a widget sheet refuses caption-side");
      declare
         procedure Doc (Decls : String; S : Caption_Side_Value; Drops : Natural := 0) is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decls & " }", OK_D, Report => False);
            Test_Support.Assert
              (OK_D and then Dropped = Drops
               and then Opt_Caption_Side.Resolve
                          (Adi.CSS_Parser.Base_Rules
                             (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "d").Caption_Side)
                        = S,
               "a document sheet reads " & Decls);
         end Doc;
      begin
         Doc ("caption-side: BOTTOM; caption-side: left;", Caption_Bottom, Drops => 1);
         Doc ("caption-side: bottom; caption-side: top;", Caption_Top);
         Doc ("caption-side: bottom; caption-side: initial;", Caption_Top);
      end;

      --  overflow-wrap, by its two names, and the word-break that is it.
      Test_Support.Assert
        (Load ("overflow-wrap: anywhere; word-wrap: normal; word-break: break-word;").Overflow_Wrap
           = Wrap_Normal and then Dropped = 3,
         "a widget sheet refuses overflow-wrap");
      declare
         procedure Doc (Decls : String; V : Overflow_Wrap_Value; Drops : Natural := 0) is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decls & " }", OK_D, Report => False);
            Test_Support.Assert
              (OK_D and then Dropped = Drops
               and then Resolve (Adi.CSS_Parser.Written_Slots (Doc_Sheet, 1)).Overflow_Wrap = V,
               "a document sheet reads " & Decls);
         end Doc;
      begin
         Doc ("overflow-wrap: ANYWHERE; overflow-wrap: any;", Wrap_Anywhere, Drops => 1);
         Doc ("overflow-wrap: anywhere; word-wrap: break-word;", Wrap_Break_Word);
         Doc ("word-wrap: break-word; overflow-wrap: normal;", Wrap_Normal);
         Doc ("overflow-wrap: anywhere; word-wrap: initial;", Wrap_Normal);
         Doc ("word-break: break-word; word-break: break-all; word-break: initial;",
              Wrap_Anywhere, Drops => 2);
      end;

      --  border-spacing: a document's one or two lengths, none negative,
      --  no percentage.
      Test_Support.Assert
        (Load ("border-spacing: 2px;").Border_Spacing = No_Dashes and then Dropped = 1,
         "a widget sheet refuses border-spacing");
      declare
         procedure Doc (Decls : String; Spacing : Dash_Array_Id; Drops : Natural := 0) is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decls & " }", OK_D, Report => False);
            Test_Support.Assert
              (OK_D and then Dropped = Drops
               and then Opt_Border_Spacing.Resolve
                          (Adi.CSS_Parser.Base_Rules
                             (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "d").Border_Spacing)
                        = Spacing,
               "a document sheet reads " & Decls);
         end Doc;

         Two : constant Dash_Array_Id := Dashes ([Px (2)]);
      begin
         Doc ("border-spacing: 2px;", Two);
         Doc ("border-spacing: 2px 2px;", Two);
         Doc ("border-spacing: 1em 3px;", Dashes ([Em (1.0), Px (3)]));
         Doc ("border-spacing: 2px; border-spacing: initial;", No_Dashes);
         Doc ("border-spacing: 2px; border-spacing: -1px; border-spacing: 5%;"
              & " border-spacing: 1px 2px 3px; border-spacing: 4;"
              & " border-spacing: calc(1px + 1%);", Two, Drops => 5);
      end;

      --  box-sizing: a widget's box is its border box, so a widget
      --  sheet refuses content-box, inherit and initial (border-box is
      --  Test_Widget_Box_Sizing's); a document's reads content-box,
      --  border-box and inherit, a value the view resolves against the
      --  parent. initial and unset clear it.
      declare
         S : constant Resolved_Style :=
           Load ("box-sizing: content-box; box-sizing: inherit; box-sizing: initial;");
      begin
         Test_Support.Assert
           (Dropped = 3 and then S.Box_Sizing = Border_Box_Sizing,
            "a widget sheet refuses box-sizing but border-box");
      end;
      Test_Support.Assert
        (not Inheritable_Properties (Prop_Box_Sizing)
         and then not Document_Inherited_Properties (Prop_Box_Sizing),
         "box-sizing is not inherited");
      declare
         procedure Doc
           (Decls : String; B : Box_Sizing_Value; Cleared : Boolean := False;
            Drops : Natural := 0)
         is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decls & " }", OK_D, Report => False);
            declare
               R : constant Style_Rules :=
                 Adi.CSS_Parser.Base_Rules (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "d");
            begin
               Test_Support.Assert
                 (OK_D and then Dropped = Drops
                  and then Opt_Box_Sizing.Resolve (R.Box_Sizing) = B
                  and then Opt_Box_Sizing.Is_None (R.Box_Sizing) = Cleared,
                  "a document sheet reads " & Decls);
            end;
         end Doc;
      begin
         Doc ("box-sizing: border-box;", Border_Box_Sizing);
         Doc ("box-sizing: BORDER-BOX;", Border_Box_Sizing);
         Doc ("box-sizing: content-box;", Content_Box_Sizing);
         Doc ("box-sizing: border-box; box-sizing: content-box;", Content_Box_Sizing);
         Doc ("box-sizing: inherit;", Inherit_Box_Sizing);
         Doc ("box-sizing: content-box; box-sizing: initial;", Default_Box_Sizing, Cleared => True);
         Doc ("box-sizing: content-box; box-sizing: unset;", Default_Box_Sizing, Cleared => True);
         Doc ("box-sizing: content-box; box-sizing: padding-box;", Content_Box_Sizing, Drops => 1);
         Doc ("box-sizing: border-box content-box;", Default_Box_Sizing, Drops => 1);
      end;

      --  z-index likewise: auto or a CSS integer, saturating past
      --  Integer's range; not inherited.
      declare
         S : constant Resolved_Style := Load ("z-index: 3; z-index: auto;");
      begin
         Test_Support.Assert
           (Dropped = 2 and then S.Z_Index = Auto_Z_Index,
            "a widget sheet refuses z-index");
      end;
      Test_Support.Assert
        (not Inheritable_Properties (Prop_Z_Index), "z-index is not inherited");
      declare
         procedure Doc (Decls : String; Z : Z_Index_Value; Drops : Natural := 0) is
            Doc_Sheet : Adi.CSS_Parser.Rule_Sheet;
            OK_D      : Boolean;
         begin
            Adi.CSS_Parser.Testing.Reset_Reports;
            Adi.CSS_Parser.Load_Rules (Doc_Sheet, ".d { " & Decls & " }", OK_D, Report => False);
            declare
               R : constant Style_Rules :=
                 Adi.CSS_Parser.Base_Rules (Doc_Sheet, Adi.CSS_Parser.Class_Selector, "d");
            begin
               Test_Support.Assert
                 (OK_D and then Dropped = Drops
                  and then Opt_Z_Index.Resolve (R.Z_Index) = Z
                  and then Z_Index_Of (Intern (Opt_Z_Index.Resolve (R.Z_Index))) = Z,
                  "a document sheet reads " & Decls);
            end;
         end Doc;
      begin
         Doc ("z-index: 5;", Z_Level (5));
         Doc ("z-index: 0;", Z_Level (0));
         Doc ("z-index: -10;", Z_Level (-10));
         Doc ("z-index: +7;", Z_Level (7));
         Doc ("z-index: AUTO;", Auto_Z_Index);
         Doc ("z-index: 5; z-index: auto;", Auto_Z_Index);
         Doc ("z-index: 5; z-index: initial;", Auto_Z_Index);
         Doc ("z-index: 99999999999;", Z_Level (Integer'Last));
         Doc ("z-index: -99999999999;", Z_Level (Integer'First));
         Doc ("z-index: 2147483647;", Z_Level (Integer'Last));
         Doc ("z-index: 4; z-index: 1.5;", Z_Level (4), Drops => 1);
         Doc ("z-index: 4; z-index: 1_0;", Z_Level (4), Drops => 1);
         Doc ("z-index: 4; z-index: 16#A#;", Z_Level (4), Drops => 1);
         Doc ("z-index: 4; z-index: 1e2;", Z_Level (4), Drops => 1);
         Doc ("z-index: 4; z-index: -;", Z_Level (4), Drops => 1);
         Doc ("z-index: 4; z-index: none;", Z_Level (4), Drops => 1);
         Doc ("z-index: calc(1 + 2);", Z_Level (3));
         Doc ("z-index: calc(2.5);", Z_Level (3));
         Doc ("z-index: calc(-2.5);", Z_Level (-2));
         Doc ("z-index: calc(10 / 4 * -2);", Z_Level (-5));
         Doc ("z-index: min(7, 3, 5);", Z_Level (3));
         Doc ("z-index: clamp(1, 9, 4);", Z_Level (4));
         Doc ("z-index: calc(1e10);", Z_Level (Integer'Last));
         Doc ("z-index: 4; z-index: calc(1px + 2px);", Z_Level (4), Drops => 1);
         Doc ("z-index: 4; z-index: calc(1 + 2%);", Z_Level (4), Drops => 1);
         Doc ("z-index: 4; z-index: calc(1 +);", Z_Level (4), Drops => 1);
      end;
      --  An end line by itself (CSS Grid 8.3): a line, not a span. The
      --  numeric span cannot hold it and keeps what came before.
      declare
         S : constant Resolved_Style := Load
           ("grid-row-end: span 4; grid-column-end: span 5;"
            & " grid-row-end: -1; grid-column-end: 3;");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then Line_At (S, Row_End_Line) = (Number => -1, others => <>)
            and then Line_At (S, Column_End_Line) = (Number => 3, others => <>)
            and then S.Grid_Row_Span = 4 and then S.Grid_Column_Span = 5,
            "an end line alone is a line, its numeric span left as it was");
      end;
      --  A start span is the start's: the numeric span is not the place
      --  for it.
      declare
         S : constant Resolved_Style := Load
           ("grid-column-end: span 3; grid-column-start: span 2;");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Column_Span = 3
            and then Line_At (S, Column_Start_Line) = (Number => 2, Span => True, others => <>)
            and then Line_At (S, Column_End_Line) = (Number => 3, Span => True, others => <>),
            "grid-column-start: span 2 leaves the end alone");
      end;
      --  Keywords are ASCII case-insensitive; a digit outside ASCII is a
      --  name's.
      declare
         S : constant Resolved_Style := Load
           ("grid-column: SPAN 2 / Auto; grid-row: "
            & Character'Val (16#D9#) & Character'Val (16#A3#) & ";");
      begin
         Test_Support.Assert
           (Dropped = 0
            and then Line_At (S, Column_Start_Line) = (Number => 2, Span => True, others => <>)
            and then Line_At (S, Column_End_Line) = Auto_Grid_Line
            and then Text_Of (Line_At (S, Row_Start_Line).Name)
                     = Character'Val (16#D9#) & Character'Val (16#A3#),
            "SPAN and Auto are keywords, an Arabic-Indic digit a name");
      end;
      --  grid-template sets every value it covers: past the track cap the
      --  column count stands and the track list and its names go.
      declare
         S : constant Resolved_Style := Load
           ("grid-template-columns: [a] 1fr [b] 2fr [c];"
            & " grid-template: auto / repeat(20, 1fr);");
      begin
         Test_Support.Assert
           (Dropped = 0 and then S.Grid_Columns = 20
            and then Grid_Column_Tracks (S).Count = 0
            and then Grid_Column_Tracks (S).Names = No_Line_Names,
            "grid-template past the cap takes the earlier tracks and names off");
      end;
      --  One length bounds every grid name, an area's among them.
      Areas ("'" & [1 .. Adi.Grid_Lines.Max_Name_Length => 'a'] & "'",
             [1 .. Adi.Grid_Lines.Max_Name_Length => 'a']);
      Bad ("grid-template-areas: '" & [1 .. Adi.Grid_Lines.Max_Name_Length + 1 => 'a'] & "'");
      Bad ("grid-row-end: 0");
      Bad ("grid-row-end: span -1");
      Bad ("grid-column: 1 / 2 / 3");
      Bad ("grid-column: span");
      Bad ("grid-column: span 2 a b");
      Bad ("grid-column: 2 3");
      Bad ("grid-column: a span 2");
      Bad ("grid-row: auto 2");
      Bad ("grid-row: span auto");
      Bad ("grid-column-start: 0");
      Bad ("grid-column-start: span 0");
      Bad ("grid-template-columns: minmax(1fr, 2fr)");
      Bad ("grid-template-columns: minmax(0, minmax(0, 1fr))");
      Bad ("grid-template-columns: minmax(10px)");
      Bad ("grid-template-columns: -2em");

      --  Line names (CSS Grid 7.2.2) and placement by them (8.3).
      declare
         procedure Names (Decl, Want : String; Count : Natural) is
            S : constant Resolved_Style := Load (Decl & ";");
         begin
            Test_Support.Assert
              (Dropped = 0 and then Grid_Column_Tracks (S).Count = Count
               and then Natural (S.Grid_Columns) = Count
               and then Text_Of (Grid_Column_Tracks (S).Names) = Want,
               Decl & " names its lines """ & Want & """, got """
               & Text_Of (Grid_Column_Tracks (S).Names) & """ over"
               & Grid_Column_Tracks (S).Count'Image);
         end Names;

         procedure Line (Decl : String; E : Grid_Line_Edge;
                         Number : Integer; Name : String; Span : Boolean) is
            S : constant Resolved_Style := Load (Decl & ";");
            L : constant Grid_Line_Value := Line_At (S, E);
         begin
            Test_Support.Assert
              (Dropped = 0 and then Named (S, E) and then L.Number = Number
               and then Text_Of (L.Name) = Name and then L.Span = Span,
               Decl & ": " & E'Image & " is" & Number'Image & " """ & Name & """"
               & (if Span then " span" else "") & ", got" & L.Number'Image
               & " """ & Text_Of (L.Name) & """" & (if L.Span then " span" else ""));
         end Line;
      begin
         Names ("grid-template-columns: [full-start] minmax(1rem,1fr) [content-start]"
                & " minmax(0,60rem) [content-end] minmax(1rem,1fr) [full-end]",
                "1 full-start/2 content-start/3 content-end/4 full-end", 3);
         Names ("grid-template-columns: [a b A a] 1fr[c]2fr", "1 a b A/2 c", 2);
         Names ("grid-template-columns: [x] repeat(2, [col] 1fr [gap] 10px) [y]",
                "1 x col/2 gap/3 col/4 gap/5 y", 4);
         Names ("grid-template-columns: repeat(2, 1fr [e]) [f] auto",
                "2 e/3 e f", 3);
         Names ("grid-template-columns: 1fr 2fr", "", 2);
         Names ("grid-template-columns:" & ASCII.LF & "[a]" & ASCII.LF & "1fr", "1 a", 1);
         declare
            S : constant Resolved_Style :=
              Load ("grid-template-columns: repeat(2, 1fr 20px);");
         begin
            Test_Support.Assert
              (Dropped = 0
               and then Grid_Column_Tracks (S) = Track_List
                 ([1 | 3 => Fr_Track (1.0), 2 | 4 => Length_Track (Px (20.0))]),
               "repeat() of two sizes repeats both, in order");
         end;
         declare
            S : constant Resolved_Style :=
              Load ("grid-template-columns: [a] repeat(20, 1fr) [b];");
         begin
            Test_Support.Assert
              (Dropped = 0 and then S.Grid_Columns = 20
               and then Grid_Column_Tracks (S).Count = 0,
               "past the track cap the names go with the sizes");
         end;
         declare
            S : constant Resolved_Style :=
              Load ("grid-template-rows: [top] auto [mid] 1fr [bottom];");
         begin
            Test_Support.Assert
              (Dropped = 0 and then S.Grid_Rows = 2
               and then Text_Of (Grid_Row_Tracks (S).Names) = "1 top/2 mid/3 bottom",
               "grid-template-rows names its lines, got """
               & Text_Of (Grid_Row_Tracks (S).Names) & """");
         end;
         declare
            S : constant Resolved_Style :=
              Load ("grid-template-rows: repeat(20, [r] auto);");
         begin
            Test_Support.Assert
              (Dropped = 0 and then S.Grid_Rows = 20
               and then Adi.Grid_Lines.Count
                          (Adi.Grid_Lines.Read (Text_Of (Grid_Row_Tracks (S).Names)), "r") = 20,
               "rows keep their names past the track cap");
         end;
         declare
            S : constant Resolved_Style :=
              Load ("grid-template-rows: [a] auto; grid-template-rows: 2;");
         begin
            Test_Support.Assert
              (Dropped = 0 and then S.Grid_Rows = 2 and then S.Row_Tracks = No_Grid_Tracks,
               "grid-template-rows without names takes the names off");
         end;
         declare
            S : constant Resolved_Style :=
              Load ("grid-template: [a] auto [b] / [c] 1fr [d];");
         begin
            Test_Support.Assert
              (Dropped = 0 and then S.Grid_Rows = 1
               and then Text_Of (Grid_Row_Tracks (S).Names) = "1 a/2 b"
               and then Text_Of (Grid_Column_Tracks (S).Names) = "1 c/2 d",
               "grid-template names the lines of both lists");
         end;

         Bad ("grid-template-columns: [span] 1fr");
         Bad ("grid-template-columns: [auto] 1fr");
         Bad ("grid-template-columns: [1a] 1fr");
         Bad ("grid-template-columns: [a 1fr");
         Bad ("grid-template-columns: 1fr ]");
         Bad ("grid-template-columns: [a]");
         Bad ("grid-template-columns: repeat(2, [a])");
         Bad ("grid-template-columns: repeat(2, repeat(2, 1fr))");
         Bad ("grid-template-columns: [a b c d e f g h i] 1fr");
         Bad ("grid-template-columns: repeat(13, [a b c d] 1fr)");
         Bad ("grid-template-columns: [" & [1 .. 65 => 'n'] & "] 1fr");
         Names ("grid-template-columns: [" & [1 .. 64 => 'n'] & "] 1fr",
                "1 " & [1 .. 64 => 'n'], 1);
         Names ("grid-template-columns: repeat(12, [a b c d] 1fr)",
                "1 a b c d/2 a b c d/3 a b c d/4 a b c d/5 a b c d/6 a b c d"
                & "/7 a b c d/8 a b c d/9 a b c d/10 a b c d/11 a b c d/12 a b c d", 12);

         Line ("grid-column: content", Column_Start_Line, 0, "content", False);
         Line ("grid-column: content", Column_End_Line, 0, "content", False);
         Line ("grid-column: Content-Start / content-end", Column_Start_Line, 0,
               "Content-Start", False);
         Line ("grid-column: content-start / content-end", Column_End_Line, 0,
               "content-end", False);
         Line ("grid-column: span col 2 / -1", Column_Start_Line, 2, "col", True);
         Line ("grid-column: span col 2 / -1", Column_End_Line, -1, "", False);
         Line ("grid-column: 2 span", Column_Start_Line, 2, "", True);
         Line ("grid-column: span a", Column_Start_Line, 1, "a", True);
         Line ("grid-row: 2 header / span 3", Row_Start_Line, 2, "header", False);
         Line ("grid-row: 2 header / span 3", Row_End_Line, 3, "", True);
         Line ("grid-row: header -2", Row_Start_Line, -2, "header", False);
         Line ("grid-row: header -2", Row_End_Line, 0, "", False);
         Line ("grid-column-start: -2 x", Column_Start_Line, -2, "x", False);
         Line ("grid-column-end: span x", Column_End_Line, 1, "x", True);
         Line ("grid-column: 2", Column_End_Line, 0, "", False);
         Line ("grid-area: a / b", Row_End_Line, 0, "a", False);
         Line ("grid-area: a / b", Column_End_Line, 0, "b", False);
         Line ("grid-area: a / 2", Column_End_Line, 0, "", False);
         Line ("grid-area: a", Column_Start_Line, 0, "a", False);
         declare
            S : constant Resolved_Style :=
              Load ("grid-area: a; grid-row-start: 3; grid-column: initial;");
         begin
            Test_Support.Assert
              (Dropped = 0
               and then Line_At (S, Row_Start_Line) = (Number => 3, others => <>)
               and then Text_Of (Line_At (S, Row_End_Line).Name) = "a"
               and then Lines_Of (S.Grid_Lines) (Column_Start_Line).State = Line_Cleared
               and then Lines_Of (S.Grid_Lines) (Column_End_Line).State = Line_Cleared,
               "each placement longhand cascades on its own");
         end;
         Bad ("grid-column: 0");
         Bad ("grid-column: a b");
         Bad ("grid-column: span 0 a");
         Bad ("grid-column: a / span -2");
         Bad ("grid-column: " & [1 .. 65 => 'n']);
      end;
   end Test_Grid_Areas;

   --  With_It and Without load alike at Kind Name, as widget sheets;
   --  loading With_It made Reports reports, Invalid of them invalid
   --  values.
   procedure Loads_As
     (With_It, Without : String;
      Kind             : Adi.CSS_Parser.Selector_Kind;
      Name             : String;
      Reports, Invalid : Adi.CSS_Parser.Testing.Count)
   is
      use type Adi.CSS_Parser.Testing.Count;
      use type Adi.CSS_Parser.Stylesheet_Metadata;
      use Adi.CSS_Parser;
      A, B       : Stylesheet;
      OK_A, OK_B : Boolean;
      Made, Bad  : Adi.CSS_Parser.Testing.Count;
   begin
      Adi.CSS_Parser.Testing.Reset_Reports;
      Load_String (A, With_It, OK_A);
      Made := Adi.CSS_Parser.Testing.Report_Count;
      Bad := Adi.CSS_Parser.Testing.Invalid_Value_Count;
      Load_String (B, Without, OK_B);
      Test_Support.Assert
        (OK_A and then OK_B and then Made = Reports and then Bad = Invalid
         and then Has (A, Kind, Name) = Has (B, Kind, Name)
         and then Styles_For (A, Kind, Name) = Styles_For (B, Kind, Name)
         and then Get_Metadata (A) = Get_Metadata (B),
         With_It & " loads as " & Without & " with" & Made'Image & " reports,"
         & Bad'Image & " invalid");
   end Loads_As;

   --  box-sizing in a widget sheet. A widget's box is its border box:
   --  border-box, in every form the sheet can write it, is taken without
   --  a report and sets nothing, so the sheet answers as it does without
   --  it. content-box, initial, unset and inherit are refused, any other
   --  value is invalid, and the rest of the rule applies either way.
   --  tools/test_css_to_ada.py drives the same sheets through the
   --  generator.
   procedure Test_Widget_Box_Sizing is
      use Adi.CSS_Parser;

      procedure Check
        (With_It, Without : String;
         Kind             : Selector_Kind;
         Name             : String;
         Reports, Invalid : Adi.CSS_Parser.Testing.Count) renames Loads_As;

      procedure Silent (With_It, Without : String;
                        Kind : Selector_Kind := Class_Selector; Name : String := "a") is
      begin
         Check (With_It, Without, Kind, Name, Reports => 0, Invalid => 0);
      end Silent;

      procedure Dropped (With_It, Without : String) is
      begin
         Check (With_It, Without, Class_Selector, "a", Reports => 1, Invalid => 1);
      end Dropped;
   begin
      Put_Line ("Test: box-sizing in a widget sheet");

      Silent (".a { box-sizing: border-box; }", ".a { }");
      Silent (".a { color: red; box-sizing: border-box; padding: 3px; }",
              ".a { color: red; padding: 3px; }");
      Silent (".a { box-sizing: BORDER-BOX; color: red; }", ".a { color: red; }");
      Silent (".a { box-sizing: border-box !important; color: red; }", ".a { color: red; }");
      Silent (".a { box-sizing:border-box!IMPORTANT; color: red; }", ".a { color: red; }");
      Silent ("#i { box-sizing: border-box; margin: 2px; }", "#i { margin: 2px; }",
              Id_Selector, "i");
      Silent ("box { box-sizing: border-box; margin: 2px; }", "box { margin: 2px; }",
              Tag_Selector, "box");
      Silent ("* { box-sizing: border-box; color: red; }", "* { color: red; }",
              Tag_Selector, "*");
      Silent (".a::label { box-sizing: border-box; color: red; }", ".a::label { color: red; }");
      Silent (".a:hover { box-sizing: border-box; color: red; }", ".a:hover { color: red; }");
      Silent (".a::label:hover { color: red; box-sizing: border-box !important; }",
              ".a::label:hover { color: red; }");
      Silent (".a, #i { box-sizing: border-box; color: red; }", ".a, #i { color: red; }");
      Silent (".a { color: red; &:hover { box-sizing: border-box; color: blue; } }",
              ".a { color: red; &:hover { color: blue; } }");
      Silent (":root { --b: border-box; } .a { box-sizing: var(--b); color: red; }",
              ":root { --b: border-box; } .a { color: red; }");
      Silent (":root { box-sizing: border-box; font-size: 20px; } .a { color: red; }",
              ":root { font-size: 20px; } .a { color: red; }");
      Silent (":root { box-sizing: border-box !important; } .a { color: red; }",
              ".a { color: red; }");

      --  content-box, and the keywords that come to it (initial, and
      --  unset, box-sizing not inheriting) or to the parent's (inherit),
      --  refused; the rest of the rule applies. Its !important is
      --  reported as any other's.
      Dropped (".a { color: red; box-sizing: content-box; padding: 3px; }",
               ".a { color: red; padding: 3px; }");
      Check (".a { box-sizing: CONTENT-BOX !important; color: red; }", ".a { color: red; }",
             Class_Selector, "a", Reports => 2, Invalid => 1);
      Dropped (".a { color: red; box-sizing: initial; }", ".a { color: red; }");
      Dropped (".a { color: red; box-sizing: unset; }", ".a { color: red; }");
      Dropped (".a { color: red; box-sizing: inherit; }", ".a { color: red; }");
      Dropped (".a { color: red; &:hover { box-sizing: content-box; color: blue; } }",
               ".a { color: red; &:hover { color: blue; } }");
      Dropped (":root { box-sizing: content-box; } .a { color: red; }",
               ":root { float: left; } .a { color: red; }");

      --  Invalid as for any property: revert is not claimed.
      Dropped (".a { color: red; box-sizing: padding-box; }", ".a { color: red; }");
      Dropped (".a { color: red; box-sizing: revert; }", ".a { color: red; }");
      Dropped (".a { color: red; box-sizing: border-box content-box; }", ".a { color: red; }");
      Dropped (".a { color: red; box-sizing: ; }", ".a { color: red; }");

      --  A widget sheet has no @supports: the block is dropped, reported
      --  as an at-rule. A document's answers for both values.
      Check ("@supports (box-sizing: border-box) { .a { color: red; } }", "",
             Class_Selector, "a", Reports => 1, Invalid => 0);
      Test_Support.Assert
        (Accepts ("box-sizing", "border-box") and then Accepts ("box-sizing", "content-box"),
         "@supports takes either box-sizing in a document");
   end Test_Widget_Box_Sizing;

   --  A widget sheet's last rule loads whole: a rule nested in it, the
   --  declarations after that rule, and a statement after the last rule
   --  are kept, as in the same rules unnested. tools/test_css_to_ada.py
   --  drives the same sheets through the generator.
   procedure Test_Last_Rule_Whole is
      procedure As_Flat (Nested, Flat : String;
                         Reports : Adi.CSS_Parser.Testing.Count := 0) is
      begin
         Loads_As (Nested, Flat, Adi.CSS_Parser.Class_Selector, "a", Reports, 0);
      end As_Flat;
   begin
      Put_Line ("Test: a widget sheet's last rule loads whole");
      As_Flat (".a { color: red; &:hover { color: blue; } }",
               ".a { color: red; } .a:hover { color: blue; }");
      As_Flat (".a { &:hover { color: blue; } color: red; }",
               ".a:hover { color: blue; } .a { color: red; }");
      As_Flat (":root { --c: red; } .a { color: var(--c); &:hover { color: blue; } }",
               ":root { --c: red; } .a { color: var(--c); } .a:hover { color: blue; }");
      As_Flat (".a { color: red; } @import ""x.css"";", ".a { color: red; }", Reports => 1);
   end Test_Last_Rule_Whole;

   --  A nested rule with no declarations, or none left once a widget
   --  sheet drops or takes them silently, is an empty rule, its parent
   --  too, as unnested. tools/test_css_to_ada.py drives the same sheets
   --  through the generator.
   procedure Test_Empty_Nested_Rules is
      procedure As_Flat (Nested, Flat : String;
                         Reports : Adi.CSS_Parser.Testing.Count := 0;
                         Invalid : Adi.CSS_Parser.Testing.Count := 0) is
      begin
         Loads_As (Nested, Flat, Adi.CSS_Parser.Class_Selector, "a", Reports, Invalid);
      end As_Flat;
   begin
      Put_Line ("Test: empty nested rules");
      As_Flat (".a { &:hover { } }", ".a { } .a:hover { }");
      As_Flat (".a { &:hover { box-sizing: border-box; } }", ".a { } .a:hover { }");
      As_Flat (".a { &:hover { float: left; } }", ".a { } .a:hover { }",
               Reports => 1, Invalid => 1);
      As_Flat (".a { &::label { color: blue; } }", ".a { } .a::label { color: blue; }");
   end Test_Empty_Nested_Rules;

   --  :root's declarations take !important as a rule's do in a widget
   --  sheet: the importance reported, the value applied. A sheet's root
   --  metadata, its font size included, is the same without it.
   --  tools/test_css_to_ada.py drives the same sheets through the
   --  generator.
   procedure Test_Root_Importance is
      procedure As_Plain (Weighty, Plain : String;
                          Reports : Adi.CSS_Parser.Testing.Count := 1;
                          Invalid : Adi.CSS_Parser.Testing.Count := 0) is
      begin
         Loads_As (Weighty, Plain, Adi.CSS_Parser.Class_Selector, "a", Reports, Invalid);
      end As_Plain;
   begin
      Put_Line ("Test: !important in :root");

      As_Plain (":root { color: red !important; } .a { color: blue; }",
                ":root { color: red; } .a { color: blue; }");
      As_Plain (":root { font-size: 20px !IMPORTANT; padding: 2px; } .a { padding: 1rem; }",
                ":root { font-size: 20px; padding: 2px; } .a { padding: 1rem; }");
      As_Plain (":root { color: red; padding: 3px ! important; } .a { }",
                ":root { color: red; padding: 3px; } .a { }");
      As_Plain (":root { box-sizing: content-box !important; } .a { color: red; }",
                ":root { float: left; } .a { color: red; }", Reports => 2, Invalid => 1);
      As_Plain (":root { box-sizing: border-box !important; color: red; } .a { }",
                ":root { color: red; } .a { }", Reports => 0);
   end Test_Root_Importance;

   procedure Test_Grid_Template_Track_Grammar is
      use type Adi.CSS_Parser.Testing.Count;
      type Text is access constant String;
      type Text_List is array (Positive range <>) of Text;

      Sheet : Adi.CSS_Parser.Stylesheet;

      --  The declaration's own sheet, so the resolved style beside the
      --  report says what the property was left holding.
      function Reports (Prop, Value : String)
                        return Adi.CSS_Parser.Testing.Count
      is
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String
           (Sheet, ".g { " & Prop & ": " & Value & "; }", OK_S);
         Test_Support.Assert
           (OK_S, "the sheet still loads: " & Prop & ": " & Value);
         return Adi.CSS_Parser.Testing.Invalid_Value_Count;
      end Reports;

      function Style_Of return Resolved_Style is
         Styles : constant Part_Style_Array :=
           Adi.CSS_Parser.Styles_For_Class (Sheet, "g");
      begin
         return Compute_Resolved
           (Styles (Main_Part).Style, No_States, No_States);
      end Style_Of;

      --  A run of distinct widths, so a list kept is a list of sizes
      --  rather than a count wearing one.
      function Sizes (N : Positive) return String is
         Buf : Unbounded_String;
      begin
         for I in 1 .. N loop
            declare
               D : constant String := I'Image;
            begin
               if I > 1 then
                  Append (Buf, ' ');
               end if;
               Append (Buf, D (D'First + 1 .. D'Last) & "px");
            end;
         end loop;
         return To_String (Buf);
      end Sizes;

      Dropped : constant Text_List :=
        [new String'("red blue"),
         new String'("-1fr 1fr"),
         new String'("-50px 1fr"),
         new String'("1fr junk"),
         new String'("auto solid"),
         new String'("repeat(3, garbage)"),
         new String'("repeat(2, red)"),
         new String'("repeat(3, -1fr)"),
         new String'("-3"),
         new String'("10 20")];

      type Read_Case is record
         Value : Text;
         Count : Natural;
      end record;
      type Read_List is array (Positive range <>) of Read_Case;

      Read : constant Read_List :=
        [(new String'("1fr 1fr 1fr"), 3),
         (new String'("repeat(3, 1fr)"), 3),
         (new String'("120px 1fr"), 2),
         (new String'("auto 1fr"), 2),
         (new String'("40pix 1fr"), 2),
         (new String'("repeat(2, auto) 1fr"), 3),
         (new String'("3"), 3),
         (new String'("0"), 1)];

      Over : constant Positive := Max_Grid_Tracks + 1;
   begin
      for V of Dropped loop
         Test_Support.Assert
           (Reports ("grid-template-columns", V.all) = 1,
            "a token outside the track grammar costs the declaration: "
            & V.all);
         declare
            R : constant Resolved_Style := Style_Of;
         begin
            Test_Support.Assert
              (R.Grid_Columns = Default_Grid_Columns
                 and then Grid_Column_Tracks (R).Count = 0,
               "and leaves neither tracks nor a count: " & V.all);
         end;

         Test_Support.Assert
           (Reports ("grid-template-rows", V.all) = 1,
            "rows read the same grammar: " & V.all);
         Test_Support.Assert
           (Style_Of.Grid_Rows = Default_Grid_Rows,
            "and are left as they were: " & V.all);
      end loop;

      for C of Read loop
         Test_Support.Assert
           (Reports ("grid-template-columns", C.Value.all) = 0,
            "a list of track sizes is carried: " & C.Value.all);
         declare
            R : constant Resolved_Style := Style_Of;
         begin
            Test_Support.Assert
              (Natural (R.Grid_Columns) = C.Count
                 and then Grid_Column_Tracks (R).Count = C.Count,
               "with its tracks and their count: " & C.Value.all);
         end;

         Test_Support.Assert
           (Reports ("grid-template-rows", C.Value.all) = 0,
            "rows carry it too: " & C.Value.all);
         Test_Support.Assert
           (Natural (Style_Of.Grid_Rows) = C.Count,
            "as a count: " & C.Value.all);
      end loop;

      --  The one case the count-only form exists for.
      Test_Support.Assert
        (Reports ("grid-template-columns", Sizes (Over)) = 0,
         "a list past the cap is read");
      declare
         R : constant Resolved_Style := Style_Of;
      begin
         Test_Support.Assert
           (Natural (R.Grid_Columns) = Over
              and then Grid_Column_Tracks (R).Count = 0,
            "and keeps its count with the sizes given up");
      end;
      Test_Support.Assert
        (Reports ("grid-template-rows", Sizes (Over)) = 0
           and then Natural (Style_Of.Grid_Rows) = Over,
         "rows past the cap keep their count");

      --  At the cap the sizes still fit.
      Test_Support.Assert
        (Reports ("grid-template-columns", Sizes (Max_Grid_Tracks)) = 0,
         "a list at the cap is read");
      declare
         R : constant Resolved_Style := Style_Of;
      begin
         Test_Support.Assert
           (Natural (R.Grid_Columns) = Max_Grid_Tracks
              and then Grid_Column_Tracks (R).Count = Max_Grid_Tracks
              and then Grid_Column_Tracks (R).Tracks (Max_Grid_Tracks) =
                         Length_Track (Px (Float (Max_Grid_Tracks))),
            "and keeps every size");
      end;

      --  The cap is no way past the grammar.
      Test_Support.Assert
        (Reports ("grid-template-columns",
                  Sizes (Max_Grid_Tracks) & " red") = 1,
         "one token it cannot read costs a list past the cap");
      Test_Support.Assert
        (Reports ("grid-template-rows",
                  Sizes (Max_Grid_Tracks) & " red") = 1,
         "for rows as well");

      --  Two repeats naming more tracks between them than the array
      --  holds: the count is the sum, not the first repeat's.
      Test_Support.Assert
        (Reports ("grid-template-columns",
                  "repeat(10, 1fr) repeat(10, auto)") = 0,
         "repeats past the cap are read");
      declare
         R : constant Resolved_Style := Style_Of;
      begin
         Test_Support.Assert
           (Natural (R.Grid_Columns) = 20
              and then Grid_Column_Tracks (R).Count = 0,
            "and add up to one count");
      end;
   end Test_Grid_Template_Track_Grammar;

   --  The CSS-wide keywords. `initial` is the property taken to its
   --  initial value, which the cascade has to see as a value rather
   --  than as an absence: a rule saying it takes the property off a
   --  less specific rule, where dropping the declaration would leave
   --  that rule's value standing. `unset` is `initial` outside
   --  Inheritable_Properties, and `inherit` within it -- so `inherit`,
   --  and `unset` where the property inherits, are reported and
   --  dropped. tools/test_css_to_ada.py drives the same declarations
   --  through the generator.
   procedure Test_CSS_Wide_Keywords is
      use type Adi.CSS_Parser.Testing.Count;

      Sheet_W : Adi.CSS_Parser.Stylesheet;
      OK_W    : Boolean := False;

      --  Two rules of one sheet cascading, the base first: what a
      --  widget matching both classes resolves to.
      function Merged (Base, Over : String) return Resolved_Style is
         B : constant Part_Style_Array :=
           Adi.CSS_Parser.Styles_For_Class (Sheet_W, Base);
         O : constant Part_Style_Array :=
           Adi.CSS_Parser.Styles_For_Class (Sheet_W, Over);
      begin
         return Resolve
           (Rules_Of (Merge (Definition (B (Main_Part).Style).Base,
                             Definition (O (Main_Part).Style).Base)));
      end Merged;

      --  Every property the base rule names is named again by one of
      --  the overrides, so what stands is the keyword rather than the
      --  cascade.
      Wide_CSS : constant String :=
        ".base { color: red; padding: 9px; padding-top: 3px;"
        & " font-size: 21px; display: flex; opacity: 0.25;"
        & " border-width: 7px; border-style: solid; border-radius: 5px;"
        & " grid-template-columns: 1fr 2fr 3fr;"
        & " overflow: hidden; gap: 11px; margin: 8px;"
        & " list-style: disc inside; outline: 2px solid red;"
        & " white-space: pre; top: 3px; left: 4px; }"
        & ".initial { color: initial; font-size: initial;"
        & " display: initial; opacity: initial;"
        & " grid-template-columns: initial; overflow: initial;"
        & " outline: initial; }"
        & ".part { padding-top: initial; border-top-width: initial;"
        & " border-top-left-radius: initial; margin-left: initial;"
        & " row-gap: initial; }"
        & ".whole { padding: initial; border-width: initial;"
        & " gap: initial; list-style: initial; inset: initial; }"
        & ".unset { padding: unset; display: unset; overflow: unset; }"
        & ".refused { color: unset; font-size: inherit;"
        & " white-space: unset; padding: inherit; }"
        & ".reverted { color: revert; padding: revert; }"
        & ".none-tracks { grid-template-columns: none; }";
   begin
      Test_Support.Section ("the CSS-wide keywords");

      Adi.CSS_Parser.Testing.Reset_Reports;
      Adi.CSS_Parser.Load_String (Sheet_W, Wide_CSS, OK_W);
      Test_Support.Assert (OK_W, "a sheet naming the keywords loads");

      --  What the base rule sets is what a keyword has to beat.
      declare
         B : constant Resolved_Style := Merged ("base", "base");
      begin
         Test_Support.Assert
           (Is_Named_Color (B.Color, Red)
              and then Nearly_Equal (B.Font_Size.Amount, 21.0)
              and then B.Display = Flex
              and then B.Grid_Columns = 3
              and then B.Overflow_X = Overflow_Hidden
              and then B.Top.Kind = Fixed,
            "the base rule is what a keyword has to beat");
      end;

      declare
         R : constant Resolved_Style := Merged ("base", "initial");
      begin
         Test_Support.Assert
           (R.Color = Default_Color,
            "color: initial takes the colour to its initial value");
         Test_Support.Assert
           (R.Font_Size = Default_Font_Size, "and font-size to its own");
         Test_Support.Assert
           (R.Display = Default_Display, "and display to its own");
         Test_Support.Assert
           (Nearly_Equal (Float (R.Opacity), Float (Default_Opacity)),
            "and opacity to its own");
         --  The clear reaches both of grid-template-columns' values, the
         --  track list and the count, and reads as `none` does.
         Test_Support.Assert
           (Grid_Column_Tracks (R).Count = 0,
            "grid-template-columns: initial clears the track list");
         Test_Support.Assert
           (R.Grid_Columns = Default_Grid_Columns,
            "and takes the count to the property's default");
         Test_Support.Assert
           (Merged ("base", "none-tracks").Grid_Columns = R.Grid_Columns,
            "as `none` does");
         Test_Support.Assert
           (Grid_Column_Tracks (Merged ("base", "none-tracks")).Count = 0,
            "whose track list is empty too");
         Test_Support.Assert
           (R.Overflow_X = Default_Overflow
              and then R.Overflow_Y = Default_Overflow,
            "overflow: initial reaches both axes");
         Test_Support.Assert
           (R.Outline_Width = Default_Outline_Width
              and then R.Outline_Color = Default_Outline_Color
              and then R.Outline_Style = Default_Outline_Style,
            "and a shorthand clears every property it fills");
      end;

      --  A longhand clears the one value it names.
      declare
         R : constant Resolved_Style := Merged ("base", "part");
         Pad : constant Edge_Pixels := Get_Padding_Px (R);
         BW  : constant Edge_Pixels := Get_Border_Width_Px (R);
         Rad : constant Corner_Pixels := Get_Border_Radius_Px (R.Border_Radius);
      begin
         Test_Support.Assert
           (Nearly_Equal (Float (Pad.Top), 0.0)
              and then Nearly_Equal (Float (Pad.Left), 9.0),
            "padding-top: initial leaves the other edges to the cascade");
         Test_Support.Assert
           (Nearly_Equal (Float (BW.Top), 3.0)
              and then Nearly_Equal (Float (BW.Left), 7.0),
            "border-top-width: initial is medium on its edge alone");
         Test_Support.Assert
           (Nearly_Equal (Rad.Top_Left, 0.0)
              and then Nearly_Equal (Rad.Bottom_Right, 5.0),
            "a corner longhand clears its corner alone");
         Test_Support.Assert
           (R.Margin (Left).Kind = Fixed
              and then Nearly_Equal (R.Margin (Left).Length.Amount, 0.0)
              and then Nearly_Equal (R.Margin (Right).Length.Amount, 8.0),
            "and a margin longhand its side alone");
         Test_Support.Assert
           (Nearly_Equal (Float (Get_Row_Gap (R.Gap)), 0.0)
              and then Nearly_Equal (Float (Get_Column_Gap (R.Gap)), 11.0),
            "row-gap: initial leaves the column gap the base rule set");
      end;

      --  A whole-property clear reaches every value the property
      --  carries.
      declare
         R : constant Resolved_Style := Merged ("base", "whole");
         Pad : constant Edge_Pixels := Get_Padding_Px (R);
      begin
         Test_Support.Assert
           (Nearly_Equal (Float (Pad.Top), 0.0)
              and then Nearly_Equal (Float (Pad.Left), 0.0),
            "padding: initial clears all four edges");
         Test_Support.Assert
           (Nearly_Equal (Float (Get_Row_Gap (R.Gap)), 0.0)
              and then Nearly_Equal (Float (Get_Column_Gap (R.Gap)), 0.0),
            "gap: initial clears both axes");
         Test_Support.Assert
           (R.List_Style_Type = Default_List_Style_Type
              and then R.List_Style_Position = Default_List_Style_Position,
            "and list-style: initial every property it fills");
         Test_Support.Assert
           (R.Top.Kind = Auto and then R.Left.Kind = Auto,
            "and inset: initial every side");
      end;

      declare
         R : constant Resolved_Style := Merged ("base", "unset");
         Pad : constant Edge_Pixels := Get_Padding_Px (R);
      begin
         Test_Support.Assert
           (Nearly_Equal (Float (Pad.Top), 0.0)
              and then R.Display = Default_Display
              and then R.Overflow_X = Default_Overflow,
            "unset on a property that does not inherit is initial");
      end;

      --  `inherit`, and `unset` where the property inherits, are
      --  dropped: what the base rule set stands.
      declare
         R : constant Resolved_Style := Merged ("base", "refused");
         Pad : constant Edge_Pixels := Get_Padding_Px (R);
      begin
         Test_Support.Assert
           (Is_Named_Color (R.Color, Red),
            "color: unset is dropped, leaving the cascade's colour");
         Test_Support.Assert
           (Nearly_Equal (R.Font_Size.Amount, 21.0),
            "font-size: inherit likewise");
         Test_Support.Assert
           (R.White_Space = WS_Pre, "white-space: unset likewise");
         Test_Support.Assert
           (Nearly_Equal (Float (Pad.Top), 3.0),
            "and padding: inherit, which no property's initial value is");
      end;

      --  `revert` is left to the property's own grammar, which is where
      --  `initial` stood before it was read here.
      declare
         R : constant Resolved_Style := Merged ("base", "reverted");
         Pad : constant Edge_Pixels := Get_Padding_Px (R);
      begin
         Test_Support.Assert
           (Is_Named_Color (R.Color, Red)
              and then Nearly_Equal (Float (Pad.Top), 3.0),
            "revert is an ordinary value its property refuses");
      end;

      --  Four in .refused and two in .reverted, each dropped and
      --  counted where a value its property can hold none of is
      --  counted.
      Test_Support.Assert
        (Adi.CSS_Parser.Testing.Invalid_Value_Count = 6,
         "each refused keyword is reported once, not"
         & Adi.CSS_Parser.Testing.Count'Image
             (Adi.CSS_Parser.Testing.Invalid_Value_Count));

      Adi.CSS_Parser.Destroy (Sheet_W);

      --  `inherit` is a Named_Color as well as a CSS-wide keyword, and
      --  the colour grammar reads it -- Default_Color is that entry. So
      --  the CSS-wide arm stands aside wherever a declaration's value
      --  can be a colour, which is these fifteen names: the nine whose
      --  whole value is a colour, and the six shorthands that read one
      --  among their tokens. Adi.CSS_Parser's Color_Reading is that
      --  set, and tools/test_css_to_ada.py reads it out of the parser
      --  and holds the generator's own carve-out equal to it.
      declare
         type Text is access constant String;
         type Text_List is array (Positive range <>) of Text;

         Colour_Reading : constant Text_List :=
           [new String'("color"),
            new String'("background"),
            new String'("background-color"),
            new String'("border-color"),
            new String'("border-top-color"),
            new String'("border-right-color"),
            new String'("border-bottom-color"),
            new String'("border-left-color"),
            new String'("outline-color"),
            new String'("border"),
            new String'("border-top"),
            new String'("border-right"),
            new String'("border-bottom"),
            new String'("border-left"),
            new String'("outline")];
      begin
         for N of Colour_Reading loop
            declare
               S      : Adi.CSS_Parser.Stylesheet;
               Loaded : Boolean := False;
            begin
               Adi.CSS_Parser.Testing.Reset_Reports;
               Adi.CSS_Parser.Load_String
                 (S, ".x { " & N.all & ": inherit; }", Loaded);
               Test_Support.Assert
                 (Loaded, "a sheet naming " & N.all & ": inherit loads");
               Test_Support.Assert
                 (Adi.CSS_Parser.Testing.Invalid_Value_Count = 0,
                  "'" & N.all & ": inherit' is read rather than reported");
               Test_Support.Assert
                 (Slot_Count
                    (Slots_Of
                       (Definition
                          (Adi.CSS_Parser.Styles_For_Class
                             (S, "x") (Main_Part).Style).Base)) > 0,
                  "and it names a property, rather than being dropped: "
                  & N.all);
               Adi.CSS_Parser.Destroy (S);
            end;
         end loop;
      end;

      --  And the colour it lands on is the Inherit entry itself, which
      --  is what Default_Color is and what the render path takes as
      --  opaque black.
      declare
         Col_Sheet : Adi.CSS_Parser.Stylesheet;
         Col_OK    : Boolean := False;
         Col_CSS   : constant String :=
           ".c { color: inherit; }"
           & ".bg { background-color: inherit; }"
           & ".bga { background: inherit; }"
           & ".bc { border-color: inherit; }"
           & ".btc { border-top-color: inherit; }"
           & ".brc { border-right-color: inherit; }"
           & ".bbc { border-bottom-color: inherit; }"
           & ".blc { border-left-color: inherit; }"
           & ".oc { outline-color: inherit; }"
           & ".b { border: inherit; }"
           & ".bt { border-top: inherit; }"
           & ".br { border-right: inherit; }"
           & ".bb { border-bottom: inherit; }"
           & ".bl { border-left: inherit; }"
           & ".o { outline: inherit; }";

         function Base_Of (Class : String) return Resolved_Style is
           (Resolve
              (Rules_Of
                 (Definition
                    (Adi.CSS_Parser.Styles_For_Class
                       (Col_Sheet, Class) (Main_Part).Style).Base)));

         --  A border group resolves per edge or as one value for all
         --  four, so an assertion names the edge rather than the shape.
         function Edge_Colour (Class : String; E : Edge)
           return Color_Value
         is
            B : constant Border_Color_Value := Base_Of (Class).Border_Color;
         begin
            return (if B.Kind = Gap_Uniform then B.All_Edges else B.Edges (E));
         end Edge_Colour;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String (Col_Sheet, Col_CSS, Col_OK);
         Test_Support.Assert
           (Col_OK, "a sheet naming inherit as a colour loads");

         Test_Support.Assert
           (Is_Named_Color (Base_Of ("c").Color, Inherit),
            "color: inherit is the colour of that name");
         Test_Support.Assert
           (Is_Named_Color (Base_Of ("bg").Background_Color, Inherit),
            "and so is background-color: inherit");
         Test_Support.Assert
           (Is_Named_Color (Base_Of ("bga").Background_Color, Inherit),
            "and background: inherit, the alias for it");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("bc", Top), Inherit)
              and then Is_Named_Color (Edge_Colour ("bc", Left), Inherit),
            "border-color: inherit reaches every edge");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("btc", Top), Inherit),
            "and border-top-color: inherit its own");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("brc", Right), Inherit),
            "and border-right-color: inherit its own");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("bbc", Bottom), Inherit),
            "and border-bottom-color: inherit its own");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("blc", Left), Inherit),
            "and border-left-color: inherit its own");
         Test_Support.Assert
           (Is_Named_Color (Base_Of ("oc").Outline_Color, Inherit),
            "and outline-color: inherit");

         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("b", Top), Inherit),
            "the border shorthand reads it as its colour");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("bt", Top), Inherit),
            "and border-top the same, on its own edge");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("br", Right), Inherit),
            "and border-right");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("bb", Bottom), Inherit),
            "and border-bottom");
         Test_Support.Assert
           (Is_Named_Color (Edge_Colour ("bl", Left), Inherit),
            "and border-left");
         Test_Support.Assert
           (Is_Named_Color (Base_Of ("o").Outline_Color, Inherit),
            "and so does the outline shorthand");
         Test_Support.Assert
           (Adi.CSS_Parser.Testing.Invalid_Value_Count = 0,
            "and none of them is reported");

         Adi.CSS_Parser.Destroy (Col_Sheet);
      end;
   end Test_CSS_Wide_Keywords;

   --  A family list is <family-name>#, and both pipelines hold it to
   --  one grammar: a name one reads and the other refuses is a
   --  declaration a compiled sheet carries and a parsed one drops.
   --  tools/test_css_to_ada.py drives this same table.
   procedure Test_Font_Family_Grammar is
      use type Adi.CSS_Parser.Testing.Count;
      type Text is access constant String;
      type Text_List is array (Positive range <>) of Text;

      function Reports (Value : String) return Adi.CSS_Parser.Testing.Count is
         S    : Adi.CSS_Parser.Stylesheet;
         OK_S : Boolean;
      begin
         Adi.CSS_Parser.Testing.Reset_Reports;
         Adi.CSS_Parser.Load_String
           (S, ".f { font-family: " & Value & "; }", OK_S);
         Test_Support.Assert (OK_S, "the sheet still loads: " & Value);
         return Adi.CSS_Parser.Testing.Invalid_Value_Count;
      end Reports;

      Read : constant Text_List :=
        [new String'("sans-serif"),
         new String'("Arial"),
         new String'("Arial, sans-serif"),
         new String'("""Helvetica Neue"", Arial, sans-serif"),
         new String'("'Comic Sans MS'"),
         new String'("Open Sans"),
         --  The thirteen generic families, which Adi.Font resolves
         --  against a per-platform candidate list.
         new String'("serif"),
         new String'("monospace"),
         new String'("cursive"),
         new String'("fantasy"),
         new String'("system-ui"),
         new String'("ui-serif"),
         new String'("ui-sans-serif"),
         new String'("ui-monospace"),
         new String'("ui-rounded"),
         new String'("math"),
         new String'("emoji"),
         new String'("fangsong"),
         new String'("-apple-system"),
         new String'("--custom"),
         new String'("--3"),
         new String'("_")];

      Refused : constant Text_List :=
        [new String'("123bogus"),
         new String'("Arial,, sans-serif"),
         new String'("Arial,"),
         new String'(",Arial"),
         new String'("$$$"),
         new String'("""unterminated"),
         new String'("Arial!"),
         new String'("Hawaii 5-0"),
         new String'("""Foo""Bar"""),
         new String'("-"),
         new String'("-1abc")];

   begin
      for V of Read loop
         Test_Support.Assert
           (Reports (V.all) = 0, "a family list is carried: " & V.all);
      end loop;
      for V of Refused loop
         Test_Support.Assert
           (Reports (V.all) = 1,
            "and one outside the grammar is reported: " & V.all);
      end loop;

      --  Bytes rather than literals, so these stand outside the table
      --  tools/test_css_to_ada.py pins: a name in its own script, a
      --  form feed, which CSS counts as white space, and a no-break
      --  space, which it counts as a character of the name.
      declare
         E_Acute : constant String :=
           Character'Val (16#C3#) & Character'Val (16#A9#);
         Wei     : constant String := Character'Val (16#E5#)
           & Character'Val (16#BE#) & Character'Val (16#AE#);
         NBSP    : constant String :=
           Character'Val (16#C2#) & Character'Val (16#A0#);
      begin
         Test_Support.Assert
           (Reports ("Caf" & E_Acute & " Regular") = 0,
            "a name past ASCII is carried");
         Test_Support.Assert
           (Reports (Wei & " Regular") = 0, "whatever its script");
         Test_Support.Assert
           (Reports ("Arial," & ASCII.FF & "sans-serif") = 0,
            "a form feed separates two names");
         Test_Support.Assert
           (Reports (NBSP & "Arial") = 0,
            "a no-break space is a character of the name");
         Test_Support.Assert
           (Reports ("-" & NBSP & "-") = 0,
            "so it carries a hyphen either side of it");
         Test_Support.Assert
           (Reports ("foo" & Character'Val (16#0B#) & "bar") = 1,
            "where a vertical tab separates nothing, and names nothing");
      end;

      --  A value past Max_CSS_Text_Length is answered for by
      --  Fits_In_Style, which reports the length in its own words.
      declare
         Long : constant String (1 .. Max_CSS_Text_Length + 1) :=
           [others => 'a'];
      begin
         Test_Support.Assert
           (Reports (Long) = 0, "a family list past the limit is left to it");
      end;
   end Test_Font_Family_Grammar;

begin
   Test_Support.Start_Suite ("CSS parser test");

   Adi.CSS_Parser.Load_String (Sheet, CSS, OK);
   Test_Support.Assert (OK, "Load_String should parse CSS content");
   if not OK then
      Put_Line ("Parser error: " & Adi.CSS_Parser.Get_Last_Error (Sheet));
      return;
   end if;

   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "card"), "Has_Class should find '.card'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "panel"), "Has_Class should include comma selector '.panel'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Id (Sheet, "submit"), "Has_Id should parse '#submit' key");
   Test_Support.Assert (Adi.CSS_Parser.Has_Tag (Sheet, "button"), "Has_Tag should parse bare tag selector");
   Test_Support.Assert (Adi.CSS_Parser.Has (Sheet, Adi.CSS_Parser.Class_Selector, "card"),
           "Has(kind,name) should find class selector");
   Test_Support.Assert (Adi.CSS_Parser.Has (Sheet, Adi.CSS_Parser.Id_Selector, "submit"),
           "Has(kind,name) should find id selector");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "dpunit"), "Has_Class should parse '.dpunit'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Tag (Sheet, "li"), "Has_Tag should parse grouped tag selector 'li'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Tag (Sheet, "ul"), "Has_Tag should parse grouped tag selector 'ul'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Tag (Sheet, "p"), "Has_Tag should parse grouped tag selector 'p'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "listprobe"), "Has_Class should parse '.listprobe'");
    Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "listprobe2"), "Has_Class should parse '.listprobe2'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "listprobe3"), "Has_Class should parse '.listprobe3'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "listprobe4"), "Has_Class should parse '.listprobe4'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "svgnamed"), "Has_Class should parse '.svgnamed'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "svgalias"), "Has_Class should parse '.svgalias'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "svgaqua"), "Has_Class should parse '.svgaqua'");
   Test_Support.Assert (Adi.CSS_Parser.Has_Class (Sheet, "svgcyan"), "Has_Class should parse '.svgcyan'");
   Test_Support.Assert (not Adi.CSS_Parser.Has_Class (Sheet, "missing"), "Has_Class should be false for unknown class");
   Test_Support.Assert (not Adi.CSS_Parser.Has_Id (Sheet, "card"), "Has_Id should not match class selector");

   Test_Card;
   Test_Panel_Submit_Tag;
   Test_Seconds_Sides_UL;
   Test_Listprobe;
   Test_Listprobe_Longhands;
   Test_Svg_Colors;
   Test_Svg_Aqua_Cyan;
   Test_Missing_DP;
   Test_Pix_Unit;
   Test_Viewport_Units;

   Test_Outline;
   Test_Outline_Offset_None;
   Test_Sizing;
   Test_Misc;
   Test_Overflow;
   Test_Overflow_Shorthand;
   Test_Flex_Grid;
   Test_Shadow_Spacing;
   Test_Line_Height;
   Test_Width_Basis;
   Test_Border_Longhand;
   Test_Border_Order;
   Test_Pressed_Pseudo;


   Test_Reload;

   Test_Error_Handling;

   Test_Insets;

   Test_Text_Part;

   Test_Out_Of_Range_Values;
   Test_No_Declaration_Rejects_The_Sheet;
   Test_Unsupported_Property_Is_Reported;
   Test_Skipped_Selector_Is_Reported;
   Test_Strip_Comments;
   Test_Invalid_Value_Is_Reported;
   Test_Shadow_Takes_Any_Colour;
   Test_Grid_Template_None;
   Test_Grid_Template_Track_Grammar;
   Test_Grid_Areas;
   Test_Widget_Box_Sizing;
   Test_Last_Rule_Whole;
   Test_Empty_Nested_Rules;
   Test_Root_Importance;
   Test_Font_Family_Grammar;
   Test_CSS_Wide_Keywords;
   Test_Var_Resolution;
   Test_Accepts;
   Test_Text_Decoration;

   Test_Font_Family;

   Test_Gradients;
   Test_Color_Clamp;
   Test_Color_Syntax;
   Test_Negative_Literals;
   Test_Units_And_Widths;
   Test_Nesting;
   Test_Nesting_Limits;
   Test_Font_Shorthand;
   Test_Box_Alignment;

   Test_Support.Finish;
end Css_Parser_Test;
