--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Animation;
with Adi.Core;
with Adi.CSS_Parser;
with Adi.CSS_Styles;  use Adi.CSS_Styles;
with Adi.Widget; use Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Adi.Widget_Styles; use Adi.Widget_Styles;
with SVG_Paint_Styles;
with Test_Support; use Test_Support;

--  The SVG painting properties (SVG 2 §13, CSS Fill and Stroke 3): their
--  values and stores, both parsers, the CSS-wide keywords, var(),
--  inheritance, and @supports.
procedure CSS_SVG_Paint_Test is

   use type Adi.Core.Normalized;
   use type Opt_Fill.Optional;
   use type Opt_Stroke.Optional;
   use type Opt_Stroke_Width.Optional;
   use type Opt_Fill_Opacity.Optional;
   use type Opt_Stroke_Opacity.Optional;
   use type Opt_Fill_Rule.Optional;
   use type Opt_Stroke_Linecap.Optional;
   use type Opt_Stroke_Linejoin.Optional;
   use type Opt_Stroke_Dasharray.Optional;
   use type Opt_Stroke_Dashoffset.Optional;
   use type Opt_Stroke_Miterlimit.Optional;

   --  The base rule set a one-rule sheet gives class `k`.
   function Rules_For (CSS : String; Class : String := "k") return Style_Rules is
      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean := False;
   begin
      Adi.CSS_Parser.Load_String (Sheet, CSS, OK);
      Assert (OK, "the sheet parses: " & CSS);
      return Rules_Of
        (Definition (Adi.CSS_Parser.Styles_For_Class (Sheet, Class)
                       (Main_Part).Style).Base);
   end Rules_For;

   function Decl (D : String) return Style_Rules is
     (Rules_For (".k { " & D & "; }"));

   function Accepts (Name, Value : String) return Boolean
     renames Adi.CSS_Parser.Accepts;

   type Text_List is array (Positive range <>) of Unbounded_String;

   function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

   ---------------------------------------------------------------------
   --  Values and stores
   ---------------------------------------------------------------------

   procedure Test_Defaults is
      R : constant Resolved_Style := Resolve (Empty_Style);
   begin
      Section ("initial values (SVG 2 §13.4, §13.5)");
      Assert (R.Fill = Black_Paint, "fill is black");
      Assert (Paint_Of (R.Fill) = (Kind => Paint_Color, Color => C (Black)),
              "and black is a color paint");
      Assert (R.Stroke = No_Paint, "stroke is none");
      Assert (Paint_Of (No_Paint).Kind = Paint_None, "none is no paint");
      Assert (R.Stroke_Width = Px (1), "stroke-width is 1px");
      Assert (R.Fill_Opacity = 1.0 and then R.Stroke_Opacity = 1.0,
              "both opacities are 1");
      Assert (R.Fill_Rule = Fill_Nonzero, "fill-rule is nonzero");
      Assert (R.Stroke_Linecap = Cap_Butt, "stroke-linecap is butt");
      Assert (R.Stroke_Linejoin = Join_Miter, "stroke-linejoin is miter");
      Assert (R.Stroke_Dasharray = No_Dashes
                and then Dash_Count (R.Stroke_Dasharray) = 0,
              "stroke-dasharray is none");
      Assert (R.Stroke_Dashoffset = Zero_Length, "stroke-dashoffset is 0");
      Assert (R.Stroke_Miterlimit = 4.0, "stroke-miterlimit is 4");
   end Test_Defaults;

   procedure Test_Stores is
      Before : constant Natural := Interned_Paints;
      A      : constant Paint_Id := Paint (RGB (200, 100, 50));
      Held   : constant Natural := Interned_Paints;
      B      : constant Paint_Id := Paint (RGB (200, 100, 50));
      After_B : constant Natural := Interned_Paints;
      U1     : constant Paint_Id := Paint_URL ("#u", Fallback_None, C (Red));
      U2     : constant Paint_Id := Paint_URL ("#u", Fallback_None, C (Blue));
      U3     : constant Paint_Id := Paint_URL ("#u", Fallback_Color, C (Blue));
      D1     : constant Dash_Array_Id := Dashes ([Px (3.0), Pct (5.0), Em (1.0)]);
      Dashes_Held : constant Natural := Interned_Dash_Arrays;
      D2     : constant Dash_Array_Id := Dashes ([Px (3.0), Pct (5.0), Em (1.0)]);
      After_D2 : constant Natural := Interned_Dash_Arrays;
      D3     : constant Dash_Array_Id := Dashes ([Px (3.0), Pct (5.0)]);
   begin
      Section ("the paint and dash-array stores");
      Assert (Held = Before + 1 and then A = B and then After_B = Held,
              "an equal paint is the same entry");
      Assert (Paint_Of (A) = (Kind => Paint_Color, Color => RGB (200, 100, 50)),
              "and reads back");
      Assert (Paint (C (Black)) = Black_Paint, "black is the seeded entry");
      Assert (U1 = U2, "a fallback color is read only where the fallback is a color");
      Assert (U1 /= U3, "and a color fallback is a different paint");
      declare
         V : constant Paint_Value := Paint_Of (U3);
      begin
         Assert (V.Kind = Paint_URL and then Text_Of (V.Reference) = "#u"
                   and then V.Fallback = Fallback_Color
                   and then V.Fallback_Color = C (Blue),
                 "a url paint keeps its reference and fallback");
      end;
      Assert (Used_Paint (Context_Fill_Paint) = No_Paint
                and then Used_Paint (Context_Stroke_Paint) = No_Paint
                and then Used_Paint (A) = A and then Used_Paint (No_Paint) = No_Paint,
              "context-fill and context-stroke are used as none, others as themselves");
      Assert (Paint_Of (Context_Fill_Paint).Kind = Paint_Context_Fill
                and then Paint_Of (Context_Stroke_Paint).Kind = Paint_Context_Stroke,
              "the context entries are seeded");

      Assert (D1 = D2 and then After_D2 = Dashes_Held,
              "an equal dash list is the same entry");
      Assert (D1 /= D3, "a shorter list is another");
      Assert (Dash_Count (D1) = 3 and then Dash_At (D1, 1) = Px (3.0)
                and then Dash_At (D1, 2) = Pct (5.0) and then Dash_At (D1, 3) = Em (1.0),
              "a list reads back as written, an odd count unrepeated");
      Assert (Dashes ([1 .. 0 => Zero_Length]) = No_Dashes, "the empty list is none");
      Assert (Interned_Paint_Bytes > 0 and then Interned_Dash_Array_Bytes > 0,
              "both stores report what they hold");
   end Test_Stores;

   ---------------------------------------------------------------------
   --  The runtime parser
   ---------------------------------------------------------------------

   procedure Test_Paint_Parse is
      function Fill_Of (V : String) return Opt_Fill.Optional is
        (Decl ("fill: " & V).Fill);

      Bad_Paints : constant Text_List :=
        [+"redd", +"url(#a) inherit", +"url(#a) red blue", +"url(#a",
         +"url()", +"red url(#a)", +"context", +"none red"];
   begin
      Section ("<paint> (SVG 2 §13.2)");
      Assert (Fill_Of ("red") = Set_Fill (Paint (C (Red))), "a named color");
      Assert (Fill_Of ("#102030") = Set_Fill (Paint (RGB (16, 32, 48))), "a hex color");
      Assert (Fill_Of ("currentColor") = Set_Fill (Paint (C (Current_Color))),
              "currentColor stays the keyword");
      Assert (Fill_Of ("none") = Set_Fill (No_Paint), "none");
      Assert (Fill_Of ("url(#a)") = Set_Fill (Paint_URL ("#a")), "url() without a fallback");
      Assert (Fill_Of ("url('#a') none") = Set_Fill (Paint_URL ("#a", Fallback_None)),
              "url() with none");
      Assert (Fill_Of ("URL(""x.svg#a)"") rgb(1, 2, 3)")
                = Set_Fill (Paint_URL ("x.svg#a)", Fallback_Color, RGB (1, 2, 3))),
              "url() with a color, a quoted `)` in its reference");
      Assert (Fill_Of ("context-fill") = Set_Fill (Context_Fill_Paint), "context-fill");
      Assert (Decl ("stroke: context-stroke").Stroke = Set_Stroke (Context_Stroke_Paint),
              "context-stroke");

      Assert (Resolve (Decl ("fill: context-stroke")).Fill = Context_Stroke_Paint
                and then Resolve (Decl ("stroke: context-fill")).Stroke = Context_Fill_Paint,
              "both compute to themselves (SVG 2 §13.2)");
      Assert (Used_Paint (Resolve (Decl ("fill: context-stroke")).Fill) = No_Paint,
              "and with no context element are used as none");

      for Bad of Bad_Paints loop
         Assert (not Accepts ("fill", To_String (Bad))
                   and then not Opt_Fill.Is_Specified (Fill_Of (To_String (Bad))),
                 "fill: " & To_String (Bad) & " is invalid and dropped");
      end loop;
   end Test_Paint_Parse;

   procedure Test_Number_Parse is
   begin
      Section ("lengths, opacities, miter limit (SVG 2 §13.4.3, §13.5)");
      Assert (Decl ("stroke-width: 2").Stroke_Width = Set_Stroke_Width (Px (2.0)),
              "a number is a length in px");
      Assert (Decl ("stroke-width: 3px").Stroke_Width = Set_Stroke_Width (Px (3.0)),
              "a px length");
      Assert (Decl ("stroke-width: 5%").Stroke_Width = Set_Stroke_Width (Pct (5.0)),
              "a percentage");
      Assert (Decl ("stroke-width: 1.5em").Stroke_Width = Set_Stroke_Width (Em (1.5)),
              "an em length");
      Assert (Decl ("stroke-width: 0").Stroke_Width = Set_Stroke_Width (Zero_Length),
              "zero");
      Assert (not Accepts ("stroke-width", "-1")
                and then not Accepts ("stroke-width", "-2px")
                and then not Accepts ("stroke-width", "auto"),
              "a negative stroke-width is invalid (§13.5.3)");
      Assert (Decl ("stroke-dashoffset: -3").Stroke_Dashoffset
                = Set_Stroke_Dashoffset (Px (-3.0)),
              "a negative stroke-dashoffset is kept");
      Assert (Decl ("stroke-dashoffset: 25%").Stroke_Dashoffset
                = Set_Stroke_Dashoffset (Pct (25.0)),
              "a percentage stroke-dashoffset");
      Assert (not Accepts ("stroke-dashoffset", "red"), "a color is no offset");

      Assert (Decl ("fill-opacity: 0.25").Fill_Opacity = Set_Fill_Opacity (0.25),
              "fill-opacity takes a number");
      Assert (Decl ("stroke-opacity: 40%").Stroke_Opacity = Set_Stroke_Opacity (0.4),
              "stroke-opacity takes a percentage");
      Assert (Decl ("fill-opacity: 1.5").Fill_Opacity = Set_Fill_Opacity (1.0)
                and then Decl ("fill-opacity: -2").Fill_Opacity = Set_Fill_Opacity (0.0)
                and then Decl ("stroke-opacity: 250%").Stroke_Opacity
                           = Set_Stroke_Opacity (1.0),
              "out-of-range opacities clamp to [0, 1]");
      Assert (not Accepts ("fill-opacity", "50 %")
                and then not Accepts ("fill-opacity", "half")
                and then not Accepts ("stroke-opacity", "1px"),
              "an opacity is a number or a percentage");

      Assert (Decl ("stroke-miterlimit: 1").Stroke_Miterlimit
                = Set_Stroke_Miterlimit (1.0)
                and then Decl ("stroke-miterlimit: 10.5").Stroke_Miterlimit
                           = Set_Stroke_Miterlimit (10.5),
              "a miter limit of one or more");
      Assert (not Accepts ("stroke-miterlimit", "0.5")
                and then not Accepts ("stroke-miterlimit", "0")
                and then not Accepts ("stroke-miterlimit", "-4")
                and then not Accepts ("stroke-miterlimit", "4px"),
              "below one, or with a unit, is invalid (Fill and Stroke 3 §4.2.5)");
      Assert (not Opt_Stroke_Miterlimit.Is_Specified
                (Decl ("stroke-miterlimit: 0.9").Stroke_Miterlimit),
              "and dropped");
   end Test_Number_Parse;

   procedure Test_Keyword_Parse is
   begin
      Section ("fill-rule, stroke-linecap, stroke-linejoin");
      Assert (Decl ("fill-rule: evenodd").Fill_Rule = Set (Fill_Evenodd)
                and then Decl ("fill-rule: NonZero").Fill_Rule = Set (Fill_Nonzero),
              "fill-rule");
      Assert (Decl ("stroke-linecap: butt").Stroke_Linecap = Set (Cap_Butt)
                and then Decl ("stroke-linecap: round").Stroke_Linecap = Set (Cap_Round)
                and then Decl ("stroke-linecap: square").Stroke_Linecap = Set (Cap_Square),
              "stroke-linecap");
      Assert (Decl ("stroke-linejoin: miter").Stroke_Linejoin = Set (Join_Miter)
                and then Decl ("stroke-linejoin: round").Stroke_Linejoin = Set (Join_Round)
                and then Decl ("stroke-linejoin: bevel").Stroke_Linejoin = Set (Join_Bevel),
              "stroke-linejoin");
      Assert (not Accepts ("fill-rule", "even-odd")
                and then not Accepts ("stroke-linecap", "flat")
                and then not Accepts ("stroke-linejoin", "arcs")
                and then not Accepts ("stroke-linejoin", "miter-clip"),
              "other keywords are invalid");
   end Test_Keyword_Parse;

   procedure Test_Dasharray_Parse is
      function Dash_Of (V : String) return Dash_Array_Id is
         R : constant Style_Rules := Decl ("stroke-dasharray: " & V);
      begin
         Assert (Opt_Stroke_Dasharray.Is_Set (R.Stroke_Dasharray),
                 "stroke-dasharray: " & V & " is kept");
         return Opt_Stroke_Dasharray.Resolve (R.Stroke_Dasharray);
      end Dash_Of;

      Long, Too_Long : Unbounded_String;

      Bad_Dashes : constant Text_List :=
        [+"5,,3", +",5", +"5,", +"-1 2", +"1 -2px", +"a b", +"none 2"];
   begin
      Section ("stroke-dasharray (SVG 2 §13.5.6)");
      Assert (Dash_Of ("5 3") = Dashes ([Px (5.0), Px (3.0)]), "white space separates");
      Assert (Dash_Of ("5,3") = Dashes ([Px (5.0), Px (3.0)]), "so does a comma");
      Assert (Dash_Of ("5 , 3 2") = Dashes ([Px (5.0), Px (3.0), Px (2.0)]),
              "and both together");
      Assert (Dash_Of ("1 2 3") = Dashes ([Px (1.0), Px (2.0), Px (3.0)]),
              "an odd count is kept as written");
      Assert (Dash_Of ("10% 2px 1em") = Dashes ([Pct (10.0), Px (2.0), Em (1.0)]),
              "lengths and percentages");
      Assert (Dash_Of ("0 0") = Dashes ([Zero_Length, Zero_Length]),
              "an all-zero list is kept for the renderer to read as none");
      Assert (Decl ("stroke-dasharray: none").Stroke_Dasharray
                = Set_Stroke_Dasharray (No_Dashes),
              "none");
      for Bad of Bad_Dashes loop
         Assert (not Accepts ("stroke-dasharray", To_String (Bad)),
                 "stroke-dasharray: " & To_String (Bad) & " is invalid");
      end loop;

      for K in 1 .. Max_Dash_Array_Length loop
         Append (Long, " 1");
      end loop;
      Too_Long := Long & " 1";
      Assert (Dash_Count (Dash_Of (To_String (Long))) = Max_Dash_Array_Length,
              "Max_Dash_Array_Length values are kept");
      Assert (not Accepts ("stroke-dasharray", To_String (Too_Long)),
              "one more is dropped");
   end Test_Dasharray_Parse;

   procedure Test_Wide_Keywords is
      Earlier : constant String := ".k { fill: red; stroke: blue; } ";
   begin
      Section ("initial, inherit, unset");
      Assert (Opt_Fill.Is_None (Decl ("fill: initial").Fill)
                and then Resolve (Decl ("fill: initial")).Fill = Black_Paint,
              "fill: initial is the initial value, black");
      Assert (Resolve (Decl ("stroke-width: initial")).Stroke_Width = Px (1)
                and then Resolve (Decl ("stroke-miterlimit: initial")).Stroke_Miterlimit = 4.0,
              "as each property's initial value");
      Assert (Rules_For (Earlier & ".k { fill: initial; }").Fill = Opt_Fill.Cleared,
              "and stands against an earlier rule");
      --  Every one inherits, so `unset` is `inherit`, which Adi carries
      --  no further than a widget's parts: the declaration is dropped
      --  and the cascade so far stands.
      Assert (Rules_For (Earlier & ".k { fill: inherit; stroke: unset; }").Fill
                = Set_Fill (Paint (C (Red)))
                and then Rules_For (Earlier & ".k { fill: inherit; stroke: unset; }").Stroke
                           = Set_Stroke (Paint (C (Blue))),
              "inherit and unset are dropped");
      Assert (not Accepts ("fill", "inherit") and then not Accepts ("stroke-width", "unset")
                and then Accepts ("stroke-linejoin", "initial"),
              "and @supports says so");
   end Test_Wide_Keywords;

   procedure Test_Var is
   begin
      Section ("var()");
      Assert (Rules_For (":root { --ink: rgb(1, 2, 3); --w: 4px; } "
                         & ".k { fill: var(--ink); stroke-width: var(--w);"
                         & " stroke-dasharray: var(--d, 2 1); }").Fill
                = Set_Fill (Paint (RGB (1, 2, 3))),
              "fill reads a custom property");
      declare
         R : constant Style_Rules :=
           Rules_For (":root { --ink: rgb(1, 2, 3); --w: 4px; } "
                      & ".k { fill: var(--ink); stroke-width: var(--w);"
                      & " stroke-dasharray: var(--d, 2 1); }");
      begin
         Assert (R.Stroke_Width = Set_Stroke_Width (Px (4.0)),
                 "stroke-width reads one");
         Assert (R.Stroke_Dasharray = Set_Stroke_Dasharray (Dashes ([Px (2.0), Px (1.0)])),
                 "stroke-dasharray takes a fallback");
      end;
   end Test_Var;

   procedure Test_Supports is
   begin
      Section ("@supports (via Accepts)");
      Assert (Accepts ("fill", "red") and then Accepts ("stroke", "url(#a) none")
                and then Accepts ("stroke-dasharray", "1 2")
                and then Accepts ("fill-opacity", "50%")
                and then Accepts ("stroke-width", "1"),
              "the properties are supported");
      Assert (not Accepts ("stroke-miterlimit", "0.5"),
              "an invalid value is not");
   end Test_Supports;

   ---------------------------------------------------------------------
   --  Inheritance
   ---------------------------------------------------------------------

   procedure Test_Inheritance is
      Parent : constant Style_Rules :=
        Decl ("fill: red; stroke: context-fill; stroke-width: 3; fill-opacity: 0.5;"
              & " stroke-opacity: 0.25; fill-rule: evenodd; stroke-linecap: round;"
              & " stroke-linejoin: bevel; stroke-dasharray: 2 1;"
              & " stroke-dashoffset: 1; stroke-miterlimit: 9");
      Child  : constant Style_Rules := Decl ("fill: blue; color: red");
      R      : constant Resolved_Style := Resolve (Inherit_From (Parent, Child));
   begin
      Section ("inheritance");
      for P in Prop_Fill .. Prop_Stroke_Miterlimit loop
         Assert (Inheritable_Properties (P), P'Image & " inherits");
      end loop;
      Assert (R.Fill = Paint (C (Blue)), "a child's own fill stands");
      Assert (R.Stroke = Context_Fill_Paint and then Used_Paint (R.Stroke) = No_Paint,
              "context-fill inherits as the keyword, used as none");
      Assert (R.Stroke_Width = Px (3.0) and then R.Fill_Opacity = 0.5
                and then R.Stroke_Opacity = 0.25 and then R.Fill_Rule = Fill_Evenodd
                and then R.Stroke_Linecap = Cap_Round
                and then R.Stroke_Linejoin = Join_Bevel
                and then R.Stroke_Dasharray = Dashes ([Px (2.0), Px (1.0)])
                and then R.Stroke_Dashoffset = Px (1.0)
                and then R.Stroke_Miterlimit = 9.0,
              "the rest come from the parent");
      Assert (not Layout_Affecting_Properties (Prop_Fill)
                and then not Layout_Affecting_Properties (Prop_Stroke_Width),
              "and none of them reaches layout");
   end Test_Inheritance;

   --  A document's paints and dash lists are in its own stores, so they
   --  are compared with the application's by value.
   function Same_Dashes (A, B : Dash_Array_Id) return Boolean is
     (Dash_Count (A) = Dash_Count (B)
      and then (for all I in 1 .. Dash_Count (A) => Dash_At (A, I) = Dash_At (B, I)));

   procedure Test_Document_Inheritance is
      package HV renames Adi.Widget.Html_View;
      W     : constant HV.Html_View_Handle := HV.Create_Handle;
      Found : Boolean;
   begin
      Section ("inheritance down a document");
      HV.Set_HTML
        (W, "<style>#a { fill: rgb(9, 8, 7); stroke-width: 2.5;"
            & " stroke-dasharray: 3 1 }"
            & " #c { stroke-width: initial; fill: context-fill }"
            & " #e { fill: blue; stroke: red } #e { fill: inherit; stroke: unset }</style>"
            & "<div id=""a""><p id=""b""><span id=""c""><b id=""d"">x</b></span>"
            & "<i id=""e"">y</i></p></div>");
      Adi.Widget.Set_Geometry
        (HV."+" (W), (X => 0.0, Y => 0.0, Width => 400.0, Height => 300.0));
      Adi.Widget.Build_Items (HV."+" (W));
      declare
         B : constant Resolved_Style :=
           Adi.Widget.Html_View.Testing.Element_Style (W, "b", Found);
      begin
         Assert (Found, "the inner element has a style");
         Assert (Paint_Of (B.Fill) = Paint_Of (Paint (RGB (9, 8, 7)))
                   and then B.Stroke_Width = Px (2.5)
                   and then Same_Dashes (B.Stroke_Dasharray, Dashes ([Px (3.0), Px (1.0)])),
                 "a descendant inherits fill, stroke-width and stroke-dasharray");
      end;
      declare
         C_Style : constant Resolved_Style :=
           Adi.Widget.Html_View.Testing.Element_Style (W, "c", Found);
      begin
         Assert (Found and then C_Style.Stroke_Width = Px (1)
                   and then C_Style.Fill = Context_Fill_Paint
                   and then Same_Dashes (C_Style.Stroke_Dasharray,
                                         Dashes ([Px (3.0), Px (1.0)])),
                 "initial takes the initial value, context-fill stays, the rest inherit");
      end;
      Assert (Adi.Widget.Html_View.Testing.Element_Style (W, "d", Found).Fill
                = Context_Fill_Paint and then Found,
              "context-fill inherits as the keyword");
      --  Adi's policy for every inherited property: `inherit`, and
      --  `unset` that means it, are dropped in a document sheet too, and
      --  the cascade so far stands.
      declare
         E : constant Resolved_Style :=
           Adi.Widget.Html_View.Testing.Element_Style (W, "e", Found);
      begin
         Assert (Found and then Paint_Of (E.Fill) = Paint_Of (Paint (C (Blue))),
                 "fill: inherit in a document sheet is dropped");
         Assert (Paint_Of (E.Stroke) = Paint_Of (Paint (C (Red))), "and so is stroke: unset");
      end;
   end Test_Document_Inheritance;

   ---------------------------------------------------------------------
   --  Both pipelines
   ---------------------------------------------------------------------

   procedure Test_Pipeline_Agreement is
      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean := False;

      function Parsed (Class : String) return Style_Rules is
        (Rules_Of (Definition (Adi.CSS_Parser.Styles_For_Class (Sheet, Class)
                                 (Main_Part).Style).Base));

      function Generated (S : Widget_Style) return Style_Rules is
        (Rules_Of (Definition (S).Base));

      procedure Compare (Label : String; G, P : Style_Rules) is
      begin
         Assert (G.Fill = P.Fill, Label & ": fill agrees");
         Assert (G.Stroke = P.Stroke, Label & ": stroke agrees");
         Assert (G.Stroke_Width = P.Stroke_Width, Label & ": stroke-width agrees");
         Assert (G.Fill_Opacity = P.Fill_Opacity, Label & ": fill-opacity agrees");
         Assert (G.Stroke_Opacity = P.Stroke_Opacity, Label & ": stroke-opacity agrees");
         Assert (G.Fill_Rule = P.Fill_Rule, Label & ": fill-rule agrees");
         Assert (G.Stroke_Linecap = P.Stroke_Linecap, Label & ": stroke-linecap agrees");
         Assert (G.Stroke_Linejoin = P.Stroke_Linejoin, Label & ": stroke-linejoin agrees");
         Assert (G.Stroke_Dasharray = P.Stroke_Dasharray,
                 Label & ": stroke-dasharray agrees");
         Assert (G.Stroke_Dashoffset = P.Stroke_Dashoffset,
                 Label & ": stroke-dashoffset agrees");
         Assert (G.Stroke_Miterlimit = P.Stroke_Miterlimit,
                 Label & ": stroke-miterlimit agrees");
         Assert (Intern_Rules (G) = Intern_Rules (P), Label & ": the rule sets are equal");
      end Compare;
   begin
      Section ("tools/css_to_ada.py and the runtime parser agree");
      Adi.CSS_Parser.Load_File (Sheet, "tests/css/svg_paint.css", OK);
      Assert (OK, "the corpus is readable from the repository root");
      if not OK then
         return;
      end if;

      Compare ("paint-colors", Generated (SVG_Paint_Styles.Paint_Colors_Class_Widget),
               Parsed ("paint-colors"));
      Compare ("paint-urls", Generated (SVG_Paint_Styles.Paint_Urls_Class_Widget),
               Parsed ("paint-urls"));
      Compare ("paint-context", Generated (SVG_Paint_Styles.Paint_Context_Class_Widget),
               Parsed ("paint-context"));
      Compare ("paint-initial", Generated (SVG_Paint_Styles.Paint_Initial_Class_Widget),
               Parsed ("paint-initial"));

      --  Agreement alone would pass with both wrong alike.
      declare
         P : constant Style_Rules := Parsed ("paint-colors");
         U : constant Style_Rules := Parsed ("paint-urls");
      begin
         Assert (P.Fill = Set_Fill (Paint (RGB (10, 20, 30)))
                   and then P.Fill_Opacity = Set_Fill_Opacity (0.5)
                   and then P.Stroke_Opacity = Set_Stroke_Opacity (1.0)
                   and then P.Stroke_Dasharray
                              = Set_Stroke_Dasharray
                                  (Dashes ([Px (4.0), Px (2.0), Px (1.0)])),
                 "the corpus parses to what it says");
         Assert (U.Fill = Set_Fill (Paint_URL ("#grad", Fallback_Color, C (Red)))
                   and then U.Stroke = Set_Stroke (Paint_URL ("#pattern", Fallback_None)),
                 "url paints keep reference and fallback");
      end;
   end Test_Pipeline_Agreement;

   ---------------------------------------------------------------------
   --  Transitions
   ---------------------------------------------------------------------

   procedure Test_Transitions is
      From : constant Resolved_Style := Resolve (Empty_Style);
      To   : constant Resolved_Style :=
        Resolve (Decl ("fill: red; stroke-width: 4; fill-rule: evenodd"));
      Early : constant Resolved_Style := Adi.Animation.Interpolate (From, To, 0.25);
      Late  : constant Resolved_Style := Adi.Animation.Interpolate (From, To, 0.75);
   begin
      Section ("transitions");
      Assert (Early.Fill = From.Fill and then Late.Fill = To.Fill
                and then Early.Fill_Rule = From.Fill_Rule
                and then Late.Fill_Rule = To.Fill_Rule,
              "a paint and a keyword hold to the midpoint");
      Assert (Early.Stroke_Width = To.Stroke_Width,
              "a stroke width takes its target at once");
   end Test_Transitions;

   ---------------------------------------------------------------------
   --  Number syntax, text bounds, store caps
   ---------------------------------------------------------------------

   procedure Test_Number_Syntax is
      Bad : constant Text_List :=
        [+"5.", +"1e999", +"-1e999", +"inf", +"nan", +"1_0", +"16#A#", +"1e", +"."];
   begin
      Section ("CSS <number> syntax (CSS Syntax 3 §4.3.12)");
      Assert (Decl ("fill-opacity: .5").Fill_Opacity = Set_Fill_Opacity (0.5),
              "a fraction alone");
      Assert (Decl ("stroke-width: .5").Stroke_Width = Set_Stroke_Width (Px (0.5))
                and then Decl ("stroke-width: 1e1").Stroke_Width
                           = Set_Stroke_Width (Px (10.0))
                and then Decl ("stroke-dashoffset: -2.5E-1px").Stroke_Dashoffset
                           = Set_Stroke_Dashoffset (Px (-0.25)),
              "an exponent, either case and sign");
      Assert (Decl ("stroke-miterlimit: +2.5e0").Stroke_Miterlimit
                = Set_Stroke_Miterlimit (2.5),
              "a leading plus");
      for B of Bad loop
         Assert (not Accepts ("stroke-miterlimit", To_String (B))
                   and then not Accepts ("fill-opacity", To_String (B))
                   and then not Accepts ("stroke-width", To_String (B))
                   and then not Accepts ("stroke-dasharray", To_String (B)),
                 To_String (B) & " is no number");
      end loop;
      Assert (Accepts ("opacity", ".5") and then not Accepts ("opacity", "5.")
                and then not Accepts ("opacity", "1e999"),
              "and the same reading holds for opacity, which shares it");
   end Test_Number_Syntax;

   function Ref_Of (Length : Natural) return String is
     ("#" & [1 .. Length - 1 => 'r']);

   procedure Test_URL_Limit is
   begin
      Section ("a url() reference past Max_CSS_Text_Length");
      Assert (Opt_Fill.Is_Set
                (Decl ("fill: url(" & Ref_Of (Max_CSS_Text_Length) & ")").Fill),
              "a reference of exactly the limit is kept");
      Assert (not Opt_Fill.Is_Specified
                (Decl ("fill: url(" & Ref_Of (Max_CSS_Text_Length + 1) & ") red").Fill),
              "one past it drops the declaration");
   end Test_URL_Limit;

   --  Last: both stores are left full.
   procedure Test_Store_Caps is
      N         : Natural := 0;
      Last      : Paint_Id := No_Paint;
      Last_Dash : Dash_Array_Id := No_Dashes;
      Bytes     : Natural;

      function Next_Color return Color_Value is
        (RGB (N mod 256, (N / 256) mod 256, 7));
   begin
      Section ("Max_Paints and Max_Dash_Arrays");
      while Interned_Paints < Max_Paints loop
         Last := Paint (Next_Color);
         N := N + 1;
      end loop;
      Assert (Interned_Paints = Max_Paints and then Last /= No_Paint
                and then Paint_Of (Last).Kind = Paint_Color,
              "the paint at the cap is held");
      Assert (Paint (Next_Color) = No_Paint and then Interned_Paints = Max_Paints,
              "one past it reads as none and is not held");
      Assert (Paint (Paint_Of (Last).Color) = Last,
              "a paint already held is still found");
      Assert (Decl ("fill: rgb(1, 2, 250)").Fill = Set_Fill (No_Paint),
              "a sheet naming a new paint past the cap gets none");

      N := 0;
      while Interned_Dash_Arrays < Max_Dash_Arrays loop
         Last_Dash := Dashes ([Px (Float (N) + 0.5)]);
         N := N + 1;
      end loop;
      Bytes := Interned_Dash_Array_Bytes;
      Assert (Interned_Dash_Arrays = Max_Dash_Arrays and then Last_Dash /= No_Dashes
                and then Dash_Count (Last_Dash) = 1,
              "the list at the cap is held");
      Assert (Dashes ([Px (Float (N) + 0.5)]) = No_Dashes
                and then Interned_Dash_Arrays = Max_Dash_Arrays,
              "one past it reads as none and is not held");
      Assert (Dashes ([Dash_At (Last_Dash, 1)]) = Last_Dash,
              "a list already held is still found");
      Assert (Bytes >= Max_Dash_Arrays
                * (Length_Value'Max_Size_In_Storage_Elements + 8),
              "the byte figure counts at least each list's length and span");
   end Test_Store_Caps;

begin
   Start_Suite ("CSS SVG painting properties");
   Test_Defaults;
   Test_Stores;
   Test_Paint_Parse;
   Test_Number_Parse;
   Test_Keyword_Parse;
   Test_Dasharray_Parse;
   Test_Wide_Keywords;
   Test_Var;
   Test_Supports;
   Test_Inheritance;
   Test_Document_Inheritance;
   Test_Pipeline_Agreement;
   Test_Transitions;
   Test_Number_Syntax;
   Test_URL_Limit;
   Test_Store_Caps;
   Finish;
end CSS_SVG_Paint_Test;
