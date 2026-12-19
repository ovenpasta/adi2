--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Exceptions;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.CSS_Calc;
with Adi.CSS_Media;
with Adi.CSS_Parser;
with Adi.CSS_Styles;
with Adi.HTML_Selectors;
with Adi.Resolved_Styles;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  The entries taking document, sheet, selector or value text read a
--  slice as the same text from 1: at index 2, 5 and 1,000.
procedure Text_Slice_Test is

   package HV renames Adi.Widget.Html_View;
   package HVT renames Adi.Widget.Html_View.Testing;

   use type HV.Html_View_Handle;

   --  S with its first index at First.
   function At_Index (S : String; First : Positive) return String is
   begin
      return R : String (First .. First + (S'Length - 1)) do
         R := S;
      end return;
   end At_Index;

   type First_List is array (Positive range <>) of Positive;
   Firsts : constant First_List := [2, 5, 1_000];

   --  Each reading of Text from a first in Firsts, a result rendered as a
   --  string, compared with the reading of Text from 1.
   generic
      with function Read (Text : String) return String;
   procedure Check_Bounds (What, Text : String);

   procedure Check_Bounds (What, Text : String) is
      function Safe (T : String) return String is
      begin
         return Read (T);
      exception
         when E : others => return "raised " & Ada.Exceptions.Exception_Name (E);
      end Safe;

      Ref : constant String := Safe (Text);
   begin
      for F of Firsts loop
         declare
            Got : constant String := Safe (At_Index (Text, F));
         begin
            Assert (Got = Ref, What & " reads '" & Text (Text'First .. Natural'Min (Text'Last, Text'First + 39))
                    & "' from" & F'Image & " as from 1");
         end;
      end loop;
   end Check_Bounds;

   W : HV.Html_View_Handle;

   --  The items the view laid out: each one's kind, text and colours.
   function Layout_Of return String is
      R : Unbounded_String;
   begin
      for I in 1 .. HVT.Document_Item_Count (W) loop
         declare
            It : constant Adi.Widget.Item := HVT.Document_Item (W, I);
         begin
            Append (R, It.Kind'Image & " " & To_String (It.Text_Content));
            if It.Has_Style_Override then
               declare
                  St : Adi.CSS_Styles.Resolved_Style renames Adi.Resolved_Styles.Ref (It.Style_Override).all;
               begin
                  Append (R, St.Color'Image & St.Background_Color'Image);
               end;
            end if;
            Append (R, ASCII.LF);
         end;
      end loop;
      return To_String (R);
   end Layout_Of;

   --  Where the resource callback places the sheet it answers.
   Sheet_First : Positive := 1;
   A_CSS : constant String := "i { color: rgb(9, 8, 7) } @media (min-width: 1px) { b { color: teal } }";

   function Load_Resource (Self : HV.Html_View_Handle; URI : String) return String is
      pragma Unreferenced (Self);
   begin
      return (if URI = "a.css" then At_Index (A_CSS, Sheet_First) else "");
   end Load_Resource;

   --  Raw-text end tags in any case, a textarea and an svg holding a
   --  style's text, a linked sheet.
   Doc : constant String :=
     "<html><head><TITLE>t &amp; u</TiTlE><style>b { color: red } p.c { color: rgb(1 2 3) }</STYLE>"
     & "<script>if (a</b) x()</Script><link rel=stylesheet href=""a.css""></head>"
     & "<body text=navy bgcolor=""#ffeedd""><p class=c>one <b>bold</b> <i>it</i></p>"
     & "<textarea>a</style>b</textarea><svg width='4' height='4'><style>rect { fill: red }</style>"
     & "<rect width='2' height='2'/></svg><p style='color: rgb(4, 5, 6)'>last</p></body></html>";

   --  Documents ending inside a style, a script or a title.
   type Text_Access is access constant String;
   Tails : constant array (Positive range <>) of Text_Access :=
     [new String'("<p>a<style>b { color: red"),
      new String'("<p>a<style>b { color: red }</STYLE >c"),
      new String'("<script>s</scr"),
      new String'("<title>t"),
      new String'("<title>t</TITLE >x")];

   Default_CSS : constant String := "p { color: rgb(7, 7, 7) } a { color: navy }";

   function Lay_Document (Text : String) return String is
   begin
      HV.Set_Default_Stylesheet_String (W, Default_CSS);
      HV.Set_HTML (W, Text);
      Adi.Widget.Build_Items (+W);
      return Layout_Of;
   end Lay_Document;

   function Quirks (Text : String) return String is
   begin
      HV.Set_Quirks_Detection (W, True);
      declare
         R : constant String := Lay_Document (Text);
      begin
         HV.Set_Quirks_Detection (W, False);
         return R;
      end;
   end Quirks;

   function Lay_Sheet (Text : String) return String is
   begin
      HV.Set_Default_Stylesheet_String (W, Text);
      HV.Set_HTML (W, Doc);
      Adi.Widget.Build_Items (+W);
      return Layout_Of;
   end Lay_Sheet;

   function Rules_Of (Text : String) return String is
      Sheet   : Adi.CSS_Parser.Rule_Sheet;
      Success : Boolean;
      R       : Unbounded_String;
   begin
      Adi.CSS_Parser.Load_Rules (Sheet, Text, Success, Report => False);
      Append (R, Success'Image);
      for K in 1 .. Adi.CSS_Parser.Written_Count (Sheet) loop
         Append (R, "|" & Adi.CSS_Parser.Written_Selector (Sheet, K));
      end loop;
      return To_String (R);
   end Rules_Of;

   function Selector_Of (Text : String) return String is
      S  : Adi.HTML_Selectors.Selector;
      Ok : constant Boolean := Adi.HTML_Selectors.Parse (Text, S);
      Sp : constant Adi.HTML_Selectors.Specificity := Adi.HTML_Selectors.Specificity_Of (S);
   begin
      return Ok'Image & Sp.Ids'Image & Sp.Classes'Image & Sp.Types'Image
        & " " & Adi.HTML_Selectors.Subject_Tag (S);
   end Selector_Of;

   View : constant Adi.CSS_Media.Viewport := (Width => 800.0, Height => 600.0, Ratio => 1.0);

   function Applied (Text : String) return String is (Adi.CSS_Media.Apply (Text, View));

   function Calc_Of (Text : String) return String is
      L  : Adi.CSS_Styles.Length_Value;
      Ok : constant Boolean := Adi.CSS_Calc.Parse (Text, L);
   begin
      return Ok'Image & L.Amount'Image;
   end Calc_Of;

   procedure Check_Document is new Check_Bounds (Lay_Document);
   procedure Check_Quirks is new Check_Bounds (Quirks);
   procedure Check_Sheet is new Check_Bounds (Lay_Sheet);
   procedure Check_Rules is new Check_Bounds (Rules_Of);
   procedure Check_Selector is new Check_Bounds (Selector_Of);
   procedure Check_Apply is new Check_Bounds (Applied);
   procedure Check_Calc is new Check_Bounds (Calc_Of);

begin
   Start_Suite ("Text slice test");

   Section ("Html_View");
   W := HV.Create_Handle;
   Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 500.0, Height => 400.0));
   HV.Set_On_Load_Resource (W, Load_Resource'Unrestricted_Access);
   declare
      Ref : constant String := Lay_Document (Doc);
   begin
      Assert (Index (To_Unbounded_String (Ref), "bold") > 0 and then Index (To_Unbounded_String (Ref), "YLE") = 0,
              "the document lays out from 1");
      Check_Document ("Set_HTML", Doc);
      Check_Quirks ("Set_HTML with quirks detection", Doc);
      for T of Tails loop
         Check_Document ("Set_HTML", T.all);
      end loop;
      Check_Sheet ("Set_Default_Stylesheet_String", A_CSS & " p { color: rgb(1, 1, 1) }");
      for F of Firsts loop
         Sheet_First := F;
         Assert (Lay_Document (Doc) = Ref, "the resource callback's sheet read from" & F'Image);
      end loop;
      Sheet_First := 1;
      Assert (Lay_Document (Doc (Doc'First + 4 .. Doc'First + 3)) = Lay_Document (""),
              "Set_HTML reads a null slice as """"");
   end;
   declare
      H : Adi.Widget.Widget_Handle := +W;
   begin
      Adi.Widget.Destroy (H);
   end;

   Section ("sheets, selectors and values");
   Check_Rules ("Load_Rules", ".k, #i > b ~ c[d='e'] { color: red } @media (min-width: 1px) { p { x: y } }");
   Check_Selector ("HTML_Selectors.Parse", "div#a.b > p.c[d='e f']:not(.g):nth-child(2n+1) ~ i::before");
   Check_Apply ("CSS_Media.Apply", "@media (min-width: 300px) { a { color: red } } @supports (display: grid) { b {} }");
   Check_Calc ("CSS_Calc.Parse", "calc(10px + 2px * 3)");

   Finish;
end Text_Slice_Test;
