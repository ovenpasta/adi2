pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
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
      --  Inline tables take minutes at this depth: each measures its
      --  content's widths, and so the ones inside it, again.
      Nest ("inline grids", "<span style='display: inline-grid'>x ", "</span>");
      Nest ("tables with captions", "<table><caption>x</caption><tr><td>", Table_End);
      Nest ("relative elements", "<div style='position: relative; left: 1px'>x ", "</div>");
      Nest ("elements of display: contents in a flex container",
            "<div style='display: contents'>x ", "</div>", Head => Flex_Box);
      Nest ("floats in inline-blocks", Float_Box & Inline_Box, "</span></div>");
      Nest ("floats in flex containers", Flex_Box & Float_Box, "</div></div>");
      Nest ("floats in grids", Grid_Box & Float_Box, "</div></div>");
      Nest ("flex containers in grids", Grid_Box & Flex_Box, "</div></div>");
      Nest ("inline-blocks in flex containers", Flex_Box & Inline_Box, "</span></div>");
      Nest ("absolute elements in floats", Float_Box & "<div style='position: absolute'>x ",
            "</div></div>");
      --  Floats and tables together take minutes at this depth: each
      --  level measures the ones inside it again.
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

begin
   Start_Suite ("HTML view depth test");
   Test_Deepest_Nesting;
   Finish;
end Html_View_Depth_Test;
