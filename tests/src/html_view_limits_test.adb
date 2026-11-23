pragma Ada_2022;

with Ada.Calendar;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.Core;
with Adi.CSS_Styles;
with Adi.Resolved_Styles;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  Adi.Widget.Html_View against inputs as large as its limits and the
--  browser's let them be: they load within the stack, in bounded time
--  and memory. Kept apart from html_view_test, which they would slow.
procedure Html_View_Limits_Test is

   use type Adi.Widget.Html_View.Html_View_Handle;

   --  Documents as large as the browser lets a page be (Big): each loads
   --  and lays out without running out of stack. Shapes whose layout
   --  costs more per byte (flex, grid, table: some 6 to 13 seconds a
   --  MiB) are tried at Mid.
   procedure Test_Large_Documents is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Big   : constant := 8 * 2 ** 20;
      Mid   : constant := 256 * 2 ** 10;

      --  Head, then Part as many times as fit in Size, then Tail.
      function Page (Head, Part, Tail : String; Size : Natural := Big) return Unbounded_String is
         Times  : constant Natural := (Size - Head'Length - Tail'Length) / Part'Length;
         Result : Unbounded_String := To_Unbounded_String (Head);
      begin
         Append (Result, Times * Part);
         Append (Result, Tail);
         return Result;
      end Page;

      --  The stylesheet the resource callback answers with.
      Sheet : Unbounded_String;

      function Load_Sheet
        (Self : Adi.Widget.Html_View.Html_View_Handle; URI : String) return String
      is
         pragma Unreferenced (Self);
      begin
         return (if URI = "big.css" then To_String (Sheet) else "");
      end Load_Sheet;

      --  Rules: the sheet rules the document has at least, which a
      --  sheet the parser gave up on lacks.
      procedure Load (What : String; Source : Unbounded_String; Rules : Natural := 0) is
         Raised : Boolean := False;
      begin
         begin
            Adi.Widget.Html_View.Set_HTML (W, To_String (Source));
            Adi.Widget.Build_Items (+W);
         exception
            when Storage_Error =>
               Raised := True;
         end;
         Assert (not Raised, "a" & Length (Source)'Image & "-byte " & What
                 & " loads without Storage_Error");
         Assert (Adi.Widget.Item_Count (+W) > 0, "and lays out");
         Assert (Adi.Widget.Html_View.Statistics (W).Sheet_Rules >= Rules,
                 "and its sheet is read, " & What & ":" & Adi.Widget.Html_View.Statistics (W).Sheet_Rules'Image);
      end Load;

      Han : constant String :=
        [Character'Val (16#E4#), Character'Val (16#B8#), Character'Val (16#AD#)];
   begin
      Put_Line ("Test: large documents");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Load ("<style>", Page ("<style>", ".a { color: red; } ", "</style><p>x</p>"), Rules => 1);
      Load ("document", Page ("<div style='display: none'>", "<b>word</b> word ", "</div><p>x</p>"));
      Load ("inline SVG", Page ("<p>x</p><svg width='10' height='10'>", "<rect width='1' height='1'/>", "</svg>"));
      Load ("text", Page ("<p>", "word ", "</p>"));
      Load ("word", Page ("<p>", "x", "</p>"));
      Load ("style attribute", Page ("<p style='", "color: red; ", "'>x</p>"));
      Load ("@media block", Page ("<style>@media screen { ", ".a { color: red; } ", "}</style><p>x</p>"), Rules => 1);
      Load ("@supports block", Page ("<style>@supports (display: grid) { ", ".a { color: red; } ",
                                     "}</style><p>x</p>"), Rules => 1);
      Load ("@supports condition", Page ("<style>@supports (display: grid)", " and (color: red)",
                                         " { .a { color: red; } }</style><p>x</p>"), Rules => 1);
      Load ("@property", Page ("<style>", "@property --x { syntax: '*'; inherits: true; initial-value: 1px; } ",
                               "</style><p>x</p>"));
      Load ("declaration", Page ("<style>p { font-family: ", "x", "; }</style><p>x</p>"), Rules => 1);
      Load ("CSS comment", Page ("<style>/*", "x", "*/ p { color: red; }</style><p>x</p>"), Rules => 1);
      --  Past Max_Selector_Length the long one drops; the rule after it stays.
      Load ("selector", Page ("<style>", "p ", "p { color: red; } a { color: blue; }</style><p>x</p>"), Rules => 1);
      Load ("attribute", Page ("<p><a href='", "x", "'>x</a></p>"));
      Load ("link", Page ("<p><a href='", "x", "'><b>x</b></a></p>"));
      Load ("HTML comment", Page ("<p>x</p><!--", "x", "-->"));
      Load ("svg attribute", Page ("<p>x</p><svg width='10' height='10' data-x='", "x",
                                   "'><rect width='1' height='1'/></svg>"));
      Load ("mask url", Page ("<style>p { background: red; mask-image: url(", "x", "); }</style><p>x</p>"),
            Rules => 1);
      Load ("flex container", Page ("<div style='display: flex; flex-wrap: wrap'>", "<i>x</i>", "</div>", Mid));
      Load ("grid container", Page ("<div style='display: grid; grid-template-columns: 1fr 1fr'>", "<i>x</i>",
                                    "</div>", Mid));
      Load ("table", Page ("<table>", "<tr><td>x", "</table>", Mid));
      declare
         Item  : constant String := "<i style='grid-row: span 65536'></i>";
         Items : constant Natural := Mid / Item'Length;
      begin
         Load ("grid of huge row spans",
               Page ("<div style='display: grid; grid-template-columns: 1fr 1fr; row-gap: 1px'>",
                     Item, "</div>", Mid));
         --  Past the row-span budget each spans one row, two to a row.
         Assert (Adi.Core."<=" (Adi.Widget.Measure_Content (+W).Height,
                                Adi.Core.Pixel_Type (Items / 2 + Adi.Widget.Html_View.Max_Grid_Row_Spans)),
                 "and is as tall as its row-span budget lets it be:"
                 & Adi.Widget.Measure_Content (+W).Height'Image);
      end;
      Load ("CJK run", Page ("<p>", Han, "</p>"));

      Adi.Widget.Html_View.Set_Default_Stylesheet_String (W, "p { margin: 0; }");
      Load ("<style> over a default sheet", Page ("<style>", ".a { color: red; } ", "</style><p>x</p>"),
            Rules => 2);
      Adi.Widget.Html_View.Set_Default_Stylesheet_String (W, "");

      Sheet := Page ("", ".a { color: red; } ", "");
      Adi.Widget.Html_View.Set_On_Load_Resource (W, Load_Sheet'Unrestricted_Access);
      Load ("page with an 8 MiB external sheet",
            To_Unbounded_String ("<link rel='stylesheet' href='big.css'><p>x</p>"), Rules => 1);
      Adi.Widget.Html_View.Set_On_Load_Resource (W, null);
      New_Line;
   end Test_Large_Documents;

   --  Grid row lines, spans and counts past the view's limits are read
   --  at them.
   procedure Test_Grid_Limits is
      use type Adi.Core.Pixel_Type;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      --  The item painted rgb(1, 2, 3) in the whole document, not only
      --  what the viewport shows.
      function Panel return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Adi.Resolved_Styles.Ref (It.Style_Override).Background_Color,
                    Adi.CSS_Styles.RGB (1, 2, 3))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (0.0, 0.0, -1.0, 0.0);
      end Panel;

      procedure Load (Item_Style : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; } .g { display: grid; row-gap: 1px; }"
               & " b { display: block; background: rgb(1, 2, 3); }</style>"
               & "<div class='g'><b style='" & Item_Style & "'></b></div>");
         Adi.Widget.Build_Items (+W);
      end Load;

      Last_Line : constant Adi.Core.Pixel_Type :=
        Adi.Core.Pixel_Type (Adi.Widget.Html_View.Max_Grid_Row_Line - 1);
   begin
      Put_Line ("Test: grid limits");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Load ("grid-row: 1000");
      Assert (abs (Panel.Y - 999.0) < 1.0, "a row line within the limit is kept:" & Panel.Y'Image);
      Load ("grid-row: 1000000");
      Assert (abs (Panel.Y - Last_Line) < 1.0,
              "one past it is read as Max_Grid_Row_Line:" & Panel.Y'Image);
      Load ("grid-row: span 100");
      Assert (abs (Panel.Height - 99.0) < 1.0, "a span within the row-span budget is kept:" & Panel.Height'Image);
      --  The budget holds the longest span: one is read as
      --  Max_Grid_Row_Line and kept.
      Load ("grid-row: span 1000000");
      Assert (abs (Panel.Height - Last_Line) < 1.0,
              "a span past Max_Grid_Row_Line is read as it and kept:" & Panel.Height'Image);

      --  The budget is the grid's: items past what earlier ones took span
      --  one row. The first takes Max_Grid_Row_Line - 1 of it, Left stay.
      declare
         Left : constant := Adi.Widget.Html_View.Max_Grid_Row_Spans
                            - (Adi.Widget.Html_View.Max_Grid_Row_Line - 1);
         Head : constant String :=
           "<style>body { margin: 0; } .g { display: grid; row-gap: 1px; }"
           & " b { display: block; background: rgb(1, 2, 3); }</style><div class='g'>"
           & "<i style='grid-row: span" & Natural'Image (Adi.Widget.Html_View.Max_Grid_Row_Line)
           & "'></i>";
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, Head & "<b style='grid-row: span" & Natural'Image (Left + 2) & "'></b></div>");
         Adi.Widget.Build_Items (+W);
         Assert (Panel.Height < 1.0, "an item past the grid's row-span budget spans one row:"
                 & Panel.Height'Image);
         Adi.Widget.Html_View.Set_HTML
           (W, Head & "<b style='grid-row: span" & Natural'Image (Left + 1) & "'></b></div>");
         Adi.Widget.Build_Items (+W);
         Assert (abs (Panel.Height - Adi.Core.Pixel_Type (Left)) < 0.5,
                 "one within it keeps its span:" & Panel.Height'Image);
      end;

      --  A gallery: 2,000 one-row items, which cost the budget nothing,
      --  with span-3 items through it, each keeping its span.
      declare
         Page : Unbounded_String := To_Unbounded_String
           ("<style>body { margin: 0; } .g { display: grid; row-gap: 1px; grid-template-columns: 4; }"
            & " i { display: block; height: 10px; }"
            & " b { display: block; background: rgb(1, 2, 3); grid-row: span 3; }</style><div class='g'>");
         Spans : Natural := 0;
      begin
         for K in 1 .. 2_000 loop
            Append (Page, "<i></i>");
            if K mod 400 = 1 then
               Append (Page, "<b></b>");
            end if;
         end loop;
         Append (Page, "</div>");
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Adi.Resolved_Styles.Ref (It.Style_Override).Background_Color,
                    Adi.CSS_Styles.RGB (1, 2, 3))
               then
                  Spans := Spans + 1;
                  Assert (abs (It.Geometry.Height - 32.0) < 1.0,
                          "a span-3 item in a gallery of 2,000 keeps its span:" & It.Geometry.Height'Image);
               end if;
            end;
         end loop;
         Assert (Spans = 5, "every one of them is laid out:" & Spans'Image);
      end;

      --  Columns past Max_Grid_Columns: an item asking for the last of
      --  100,000 lands in the last of Max_Grid_Columns.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } .g { display: grid; grid-template-columns: 100000; }"
            & " b { display: block; background: rgb(1, 2, 3); }</style>"
            & "<div class='g'><b style='grid-column: 100000'></b></div>");
      Adi.Widget.Build_Items (+W);
      Assert (abs (Panel.X - 600.0 * Adi.Core.Pixel_Type (Adi.Widget.Html_View.Max_Grid_Columns - 1)
                             / Adi.Core.Pixel_Type (Adi.Widget.Html_View.Max_Grid_Columns)) < 1.0
              and then abs (Panel.Width - 600.0 / Adi.Core.Pixel_Type (Adi.Widget.Html_View.Max_Grid_Columns)) < 0.1,
              "100,000 columns are read as Max_Grid_Columns:" & Panel.X'Image & Panel.Width'Image);

      --  Declared rows past Max_Grid_Row_Line: the grid's height is
      --  shared among that many, a pixel each here.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } .g { display: grid; grid-template-rows: 1000000; height:"
            & Natural'Image (Adi.Widget.Html_View.Max_Grid_Row_Line) & "px; }"
            & " b { display: block; background: rgb(1, 2, 3); }</style>"
            & "<div class='g'><b style='grid-row: 2'></b></div>");
      Adi.Widget.Build_Items (+W);
      Assert (abs (Panel.Y - 1.0) < 0.01,
              "1,000,000 declared rows are read as Max_Grid_Row_Line:" & Panel.Y'Image);

      --  The slowest grid the limits allow: every column a grid may have,
      --  each blocked at the last row the longest span the budget lets an
      --  item take reaches, and then an item of that span, which the
      --  cursor slides past every row above the blockers before it fits
      --  below. The blockers span one row each and cost the budget nothing.
      declare
         Cols   : constant := Adi.Widget.Html_View.Max_Grid_Columns;
         Span   : constant := Natural'Min (Adi.Widget.Html_View.Max_Grid_Row_Spans + 1,
                                           Adi.Widget.Html_View.Max_Grid_Row_Line);
         Page   : Unbounded_String := To_Unbounded_String
           ("<style>body { margin: 0; } .g { display: grid; row-gap: 1px;"
            & " grid-template-columns:" & Natural'Image (Cols) & "; }"
            & " b { display: block; background: rgb(1, 2, 3); }</style><div class='g'>");
         Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;
         Took    : Duration;
      begin
         for C in 1 .. Cols loop
            Append (Page, "<i style='grid-row:" & Natural'Image (Span) & "'></i>");
         end loop;
         Append (Page, "<b style='grid-row: span" & Natural'Image (Span) & "'></b></div>");
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Took := Ada.Calendar."-" (Ada.Calendar.Clock, Started);
         Assert (abs (Panel.Y - Adi.Core.Pixel_Type (Span)) < 1.0,
                 "an item spanning past every column's blocker goes below them:" & Panel.Y'Image);
         Assert (Took < 20.0, "and the slowest grid within the limits lays out in time:" & Took'Image);
      end;
      New_Line;
   end Test_Grid_Limits;

   --  A table of one row more than Max_Table_Rows, each 1px tall: the
   --  rows laid out make the table that many pixels tall, so what
   --  follows it starts there.
   procedure Test_Table_Rows is
      use type Adi.Core.Pixel_Type;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Page : Unbounded_String := To_Unbounded_String
        ("<style>body { margin: 0; } tr { height: 1px; }"
         & " b { display: block; height: 1px; background: rgb(1, 2, 3); }</style><table>");
      Below : Adi.Core.Pixel_Type := -1.0;
   begin
      Put_Line ("Test: table rows");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Append (Page, (Adi.Widget.Html_View.Max_Table_Rows + 1) * "<tr></tr>");
      Append (Page, "</table><b></b>");
      Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
         begin
            if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
              and then It.Has_Style_Override
              and then Adi.CSS_Styles."="
                (Adi.Resolved_Styles.Ref (It.Style_Override).Background_Color,
                 Adi.CSS_Styles.RGB (1, 2, 3))
            then
               Below := It.Geometry.Y;
            end if;
         end;
      end loop;
      Assert (abs (Below - Adi.Core.Pixel_Type (Adi.Widget.Html_View.Max_Table_Rows)) < 0.5,
              "Max_Table_Rows rows are laid out, not one more:" & Below'Image);
      New_Line;
   end Test_Table_Rows;

   --  Custom properties by the hundred thousand.
   procedure Test_Tiny_Properties is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      procedure Load (CSS, Body_HTML : Unbounded_String) is
         Document : Unbounded_String := To_Unbounded_String
           ("<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }"
            & " .box { height: 5px; }");
      begin
         Append (Document, CSS);
         Append (Document, "</style>");
         Append (Document, Body_HTML);
         Adi.Widget.Html_View.Set_HTML (W, To_String (Document));
         Adi.Widget.Build_Items (+W);
      end Load;
   begin
      Put_Line ("Test: tiny custom properties");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      --  Half a million tiny properties in :root, and elements each
      --  changing one: each property counts what holding it costs, so
      --  a set and all of them stay bounded.
      declare
         CSS  : Unbounded_String := To_Unbounded_String (":root {");
         Page : Unbounded_String;
      begin
         for K in 1 .. 500_000 loop
            Append (CSS, "--p" & K'Image (2 .. K'Image'Last) & ":1;");
         end loop;
         Append (CSS, "}");
         for K in 1 .. 200 loop
            Append (Page, "<i style='--p1:" & K'Image & "'></i>");
         end loop;
         Load (CSS, Page);
         Assert (Adi.Widget.Html_View.Testing.Largest_Custom_Set_Entries (W)
                   <= Adi.Widget.Html_View.Max_Custom_Set_Bytes / Adi.Widget.Html_View.Custom_Entry_Bytes,
                 "a set of tiny properties holds no more than the entry cost allows:"
                 & Adi.Widget.Html_View.Testing.Largest_Custom_Set_Entries (W)'Image);
         Assert (Adi.Widget.Html_View.Testing.Custom_Total_Bytes (W)
                   <= Adi.Widget.Html_View.Max_Custom_Total_Bytes,
                 "and all of them stay within the budget:"
                 & Adi.Widget.Html_View.Testing.Custom_Total_Bytes (W)'Image);
      end;

      New_Line;
   end Test_Tiny_Properties;

   --  A document of Max_Document_Nodes nodes is made whole; at them the
   --  parser stops reading, and what it made lays out.
   procedure Test_Document_Nodes is
      W   : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Cap : constant := Adi.Widget.Html_View.Max_Document_Nodes;

      --  The root, a hidden div holding Cap / 2 - 2 elements of a text
      --  each, and a line break when Break: Cap - 1 nodes, or Cap - 2.
      function Bulk (Break : Boolean) return Unbounded_String is
        ("<div style='display: none'>" & (Cap / 2 - 2) * "<i>x</i>" & "</div>"
         & (if Break then "<br>" else ""));

      procedure Load (Head : Unbounded_String; Tail : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String (Head & Tail));
         Adi.Widget.Build_Items (+W);
      end Load;

      function Shows (Text : String) return Boolean is
      begin
         for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item)
                 and then Index (It.Text_Content, Text) > 0
               then
                  return True;
               end if;
            end;
         end loop;
         return False;
      end Shows;

      function Nodes return Natural is (Adi.Widget.Html_View.Statistics (W).Nodes);
   begin
      Put_Line ("Test: document nodes");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Load (Bulk (Break => True), "lastnode");
      Assert (Nodes = Cap, "a document of Max_Document_Nodes nodes is made whole:" & Nodes'Image);
      Assert (Shows ("lastnode"), "and its last node shows");

      Load (Bulk (Break => True), "lastnode<p>pastcap</p>");
      Assert (Nodes = Cap, "past them the parser makes none:" & Nodes'Image);
      Assert (Shows ("lastnode") and then not Shows ("pastcap"), "what follows does not show");

      --  Stopped inside open elements, with a style sheet still to come.
      Load (Bulk (Break => False), "<b>open<i>deeper</i></b><style>p { margin: 9px; }</style><p>gone</p>");
      Assert (Nodes = Cap, "the elements open at the last node are what it is in:" & Nodes'Image);
      Assert (Shows ("open") and then not Shows ("deeper") and then not Shows ("gone"),
              "their text shows, and nothing past it");
      Assert (Adi.Widget.Html_View.Statistics (W).Sheet_Rules = 0, "nor a style sheet past it");
      Adi.Widget.Html_View.Assets_Changed (W);
      Adi.Widget.Build_Items (+W);
      Assert (Shows ("open"), "it lays out again");

      Load (To_Unbounded_String ("<p>fresh</p>"), "");
      Assert (Shows ("fresh") and then Nodes < 10, "and the next document is read whole");
      New_Line;
   end Test_Document_Nodes;

   --  The lookahead at a break opportunity reads what is glued to a word
   --  once: 100,000 short glued pieces, then one word glued to 100,000
   --  empty elements, each lay out in bounded time.
   procedure Test_Glued_Content is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Pieces : constant := 100_000;

      procedure Time (What : String; Page : Unbounded_String) is
         Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;
         Took    : Duration;
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Took := Ada.Calendar."-" (Ada.Calendar.Clock, Started);
         Put_Line ("  " & What & Took'Image);
         Assert (Adi.Widget.Html_View.Testing.Document_Item_Count (W) > 1, What & " lays out");
         Assert (Took < 20.0, What & " in time:" & Took'Image);
      end Time;
   begin
      Put_Line ("Test: glued content");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Time ("100,000 glued pieces",
            "<p>" & Pieces * "a <b>x</b>" & "</p>");
      Time ("a word glued to 100,000 empty elements",
            "<p>first word" & Pieces * "<span></span>" & " last</p>");
      New_Line;
   end Test_Glued_Content;

begin
   Start_Suite ("HTML view limits test");
   Test_Large_Documents;
   Test_Grid_Limits;
   Test_Table_Rows;
   Test_Tiny_Properties;
   Test_Document_Nodes;
   Test_Glued_Content;
   Finish;
end Html_View_Limits_Test;
