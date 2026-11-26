pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.HTML_Selectors;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  Adi.Widget.Html_View laying out documents as deep as its parser
--  nests them, within the suite's stack. Kept apart from
--  html_view_limits_test, whose time budget it would share.
procedure Html_View_Depth_Test is

   use type Adi.Widget.Html_View.Html_View_Handle;

   --  Documents nested as deep as the parser opens elements, in each
   --  layout mode and in mixtures that stack two modes' frames per
   --  level: each lays out within the suite's stack (STACK_KIB in
   --  tools/run_tests.sh) and shows its deepest text.
   procedure Test_Deepest_Nesting is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      --  Open and Close repeated Max_Depth times around the deepest
      --  text, after Head: past the depth the parser opens no more.
      procedure Nest (What, Open, Close : String; Head : String := "") is
         Depth  : constant := Adi.Widget.Html_View.Max_Depth;
         Page   : Unbounded_String := To_Unbounded_String (Head);
         Raised : Boolean := False;
         Deepest, After : Boolean := False;
      begin
         Append (Page, Depth * Open);
         Append (Page, "deepest");
         Append (Page, Depth * Close);
         Append (Page, "<p>after</p>");
         begin
            Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
            Adi.Widget.Build_Items (+W);
         exception
            when Storage_Error =>
               Raised := True;
         end;
         Assert (not Raised, What & " nested" & Depth'Image & " deep lays out without Storage_Error");
         for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item) then
                  Deepest := Deepest or else Index (It.Text_Content, "deepest") > 0;
                  After := After or else Index (It.Text_Content, "after") > 0;
               end if;
            end;
         end loop;
         Assert (Deepest and then After, What & ": its deepest text and what follows show");
      end Nest;

      Float_Box   : constant String := "<div style='float: left'>x ";
      Inline_Box  : constant String := "<span style='display: inline-block'>x ";
      Table_Cell  : constant String := "<table><tr><td>";
      Table_End   : constant String := "</td></tr></table>";
      Flex_Box    : constant String := "<div style='display: flex'>";
      Grid_Box    : constant String := "<div style='display: grid'>";
   begin
      Put_Line ("Test: deepest nesting");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Nest ("blocks", "<div>", "</div>");
      Nest ("blocks with their own context", "<div style='overflow: hidden; padding: 1px'>x ", "</div>");
      Nest ("lists", "<ul><li>x ", "</li></ul>");
      Nest ("inline elements", "<span style='padding: 1px; background: red'>x ", "</span>");
      Nest ("inline-blocks", Inline_Box, "</span>");
      Nest ("floats", Float_Box, "</div>");
      Nest ("tables", Table_Cell, Table_End);
      Nest ("tables displayed", "<div style='display: table'><div style='display: table-row'>"
            & "<div style='display: table-cell'>", "</div></div></div>");
      Nest ("flex containers", Flex_Box, "</div>");
      Nest ("grids", Grid_Box, "</div>");
      Nest ("absolute elements", "<div style='position: absolute'>x ", "</div>");
      Nest ("fixed elements", "<div style='position: fixed'>x ", "</div>");
      Nest ("inline grids", "<span style='display: inline-grid'>x ", "</span>");
      Nest ("inline tables", "<span style='display: inline-table'>x ", "</span>");
      Nest ("tables with captions", "<table><caption>x</caption><tr><td>", Table_End);
      Nest ("relative elements", "<div style='position: relative; left: 1px'>x ", "</div>");
      Nest ("stacking contexts", "<div style='position: relative; z-index: 1'>x ", "</div>");
      Nest ("negative stacking contexts",
            "<div style='position: relative; z-index: -1'>x <span style='position: relative'>y</span>",
            "</div>");
      Nest ("translucent elements", "<div style='opacity: 0.99'>x ", "</div>");
      Nest ("absolute stacking contexts", "<div style='position: absolute; z-index: 2'>x ", "</div>");
      Nest ("relative inline elements", "<span style='position: relative'>x ", "</span>");
      Nest ("elements of display: contents in a flex container",
            "<div style='display: contents'>x ", "</div>", Head => Flex_Box);
      Nest ("floats in inline-blocks", Float_Box & Inline_Box, "</span></div>");
      Nest ("floats in flex containers", Flex_Box & Float_Box, "</div></div>");
      Nest ("floats in grids", Grid_Box & Float_Box, "</div></div>");
      Nest ("flex containers in grids", Grid_Box & Flex_Box, "</div></div>");
      Nest ("inline-blocks in flex containers", Flex_Box & Inline_Box, "</span></div>");
      Nest ("absolute elements in floats", Float_Box & "<div style='position: absolute'>x ",
            "</div></div>");
      Nest ("floats in tables", Table_Cell & Float_Box, "</div>" & Table_End);
      Nest ("every mode in turn",
            Float_Box & Table_Cell & Inline_Box & Flex_Box & Grid_Box
            & "<div style='position: relative'>x <div style='display: contents'>x "
            & "<span style='display: inline-flex'>x ",
            "</span></div></div></div></div></span>" & Table_End & "</div>");
      Nest ("every mode but tables in turn",
            Float_Box & Inline_Box & Flex_Box & Grid_Box
            & "<div style='position: relative'>x <div style='display: contents'>x "
            & "<span style='display: inline-flex'>x ",
            "</span></div></div></div></div></span></div>");
      Nest ("every mode but floats in turn",
            Table_Cell & Inline_Box & Flex_Box & Grid_Box
            & "<div style='position: relative'>x <div style='display: contents'>x "
            & "<span style='display: inline-flex'>x ",
            "</span></div></div></div></div></span>" & Table_End);
      New_Line;
   end Test_Deepest_Nesting;

   --  An svg drawn from its nodes at the deepest flex containers the
   --  parser opens, its content cascaded with rules, custom properties
   --  and presentation attributes, within the suite's stack.
   procedure Test_Deepest_SVG is
      W     : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Depth : constant := Adi.Widget.Html_View.Max_Depth - 4;
      Page  : Unbounded_String := To_Unbounded_String
        ("<style>div { --c: #00ff00 } g rect { fill: var(--c); stroke: red !important }"
         & " a:hover rect { stroke: blue }</style>");
      Raised : Boolean := False;
   begin
      Put_Line ("Test: svg at the deepest nesting");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Append (Page, Depth * "<div style='display: flex'>");
      Append (Page, "<svg width='4' height='4'><g fill='blue'><rect width='4' height='4' stroke-width='1'/>"
              & "</g></svg>");
      Append (Page, Depth * "</div>");
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
      exception
         when Storage_Error =>
            Raised := True;
      end;
      Assert (not Raised, "an svg in flex containers nested" & Depth'Image & " deep lays out without Storage_Error");
      Assert (Adi.Widget.Html_View.Testing.Drawn_From_Nodes (W, 1)
              and then Index (To_Unbounded_String (Adi.Widget.Html_View.Testing.Drawn_SVG_Source (W, 1)),
                              "fill=""#00ff00""") > 0,
              "and is drawn from its nodes with their rules");
      New_Line;
   end Test_Deepest_SVG;

   --  The longest sibling selector the parser takes, matched at the
   --  deepest elements floats open: its compounds stack on the
   --  layout's levels. Body and the matched elements take the levels
   --  the floats leave.
   procedure Test_Longest_Selector_Deepest is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Depth     : constant := Adi.Widget.Html_View.Max_Depth - 2;
      Compounds : constant := Adi.HTML_Selectors.Max_Selector_Length / 2;
      Page      : Unbounded_String;
      Raised    : Boolean := False;
      Hidden, Shown, After : Boolean := False;
   begin
      Put_Line ("Test: longest selector at the deepest element");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Append (Page, "<style>");
      Append (Page, (Compounds - 1) * "*~");
      --  The siblings are hidden: laid out this deep they take seconds.
      Append (Page, "i { display: none } b { display: none }</style>");
      Append (Page, Depth * "<div style='float: left'>x ");
      Append (Page, (Compounds - 1) * "<b>x</b>");
      Append (Page, "<i>hidden</i>shown");
      Append (Page, Depth * "</div>");
      Append (Page, "<p>after</p>");
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
      exception
         when Storage_Error =>
            Raised := True;
      end;
      Assert (not Raised, "a selector of" & Compounds'Image & " compounds matched"
              & Depth'Image & " floats deep lays out without Storage_Error");
      for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
         begin
            if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item) then
               Hidden := Hidden or else Index (It.Text_Content, "hidden") > 0;
               Shown := Shown or else Index (It.Text_Content, "shown") > 0;
               After := After or else Index (It.Text_Content, "after") > 0;
            end if;
         end;
      end loop;
      Assert (not Hidden, "the element it selects is hidden");
      Assert (Shown and then After, "the deepest text and what follows show");
      New_Line;
   end Test_Longest_Selector_Deepest;

begin
   Start_Suite ("HTML view depth test");
   Test_Deepest_Nesting;
   Test_Longest_Selector_Deepest;
   Test_Deepest_SVG;
   Finish;
end Html_View_Depth_Test;
