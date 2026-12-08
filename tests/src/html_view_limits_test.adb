pragma Ada_2022;

with Ada.Calendar;

with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Interfaces;
with Adi.Core;
with Adi.CSS_Parser;
with Adi.CSS_Styles;
with Adi.Grid_Placement.Testing;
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
         Assert (not Adi.Widget.Html_View.Statistics (W).Work_Cut, "within its work budget");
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
      --  Every item looks its lines up among the most names a template
      --  gives.
      Load ("grid of named lines",
            Page ("<style>.g { display: grid; grid-template-columns: repeat(12, [a b c x] 1fr); }"
                  & " .g > i { grid-column: x -3 / span x 2; grid-row: nope 3; }</style>"
                  & "<div class='g'>", "<i>x</i>", "</div>", Mid),
            Rules => 2);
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

      --  Cleared first, each setter below has no document to read
      --  again.
      Adi.Widget.Html_View.Clear (W);
      Adi.Widget.Html_View.Set_Default_Stylesheet_String (W, "p { margin: 0; }");
      Load ("<style> over a default sheet", Page ("<style>", ".a { color: red; } ", "</style><p>x</p>"),
            Rules => 2);
      Adi.Widget.Html_View.Clear (W);
      Adi.Widget.Html_View.Set_Default_Stylesheet_String (W, "");

      Sheet := Page ("", ".a { color: red; } ", "");
      Adi.Widget.Html_View.Set_On_Load_Resource (W, Load_Sheet'Unrestricted_Access);
      Load ("page with an 8 MiB external sheet",
            To_Unbounded_String ("<link rel='stylesheet' href='big.css'><p>x</p>"), Rules => 1);
      Adi.Widget.Html_View.Clear (W);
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
      --  Placing them takes steps within four times (rows + spans) x
      --  (words + 1), as grid_placement_test bounds them: rows to twice
      --  the span, spans the span and a row a blocker.
      declare
         use type Interfaces.Unsigned_64;
         Cols   : constant := Adi.Widget.Html_View.Max_Grid_Columns;
         Span   : constant := Natural'Min (Adi.Widget.Html_View.Max_Grid_Row_Spans + 1,
                                           Adi.Widget.Html_View.Max_Grid_Row_Line);
         Model  : constant := (2 * Span + Span + Cols) * (Cols / 64 + 1);
         Page   : Unbounded_String := To_Unbounded_String
           ("<style>body { margin: 0; } .g { display: grid; row-gap: 1px;"
            & " grid-template-columns:" & Natural'Image (Cols) & "; }"
            & " b { display: block; background: rgb(1, 2, 3); }</style><div class='g'>");
         Steps  : Interfaces.Unsigned_64;
      begin
         for C in 1 .. Cols loop
            Append (Page, "<i style='grid-row:" & Natural'Image (Span) & "'></i>");
         end loop;
         Append (Page, "<b style='grid-row: span" & Natural'Image (Span) & "'></b></div>");
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Steps := Adi.Grid_Placement.Testing.Last_Work;
         Assert (abs (Panel.Y - Adi.Core.Pixel_Type (Span)) < 1.0,
                 "an item spanning past every column's blocker goes below them:" & Panel.Y'Image);
         Assert (Steps <= 4 * Model,
                 "and the slowest grid within the limits is placed in" & Steps'Image
                 & " steps, within four times (rows + spans) x (words + 1):" & Natural'Image (Model));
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

   --  A table of every grid cell Max_Table_Cells allows, each row one
   --  cell spanning its columns: collapsing its borders reads each row
   --  as runs of one cell, not column by column, so it adds to the
   --  layout's work less a row than a quarter of the columns.
   procedure Test_Collapsed_Spans is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Span : constant := Adi.Widget.Html_View.Max_Table_Span;
      Rows : constant := Adi.Widget.Html_View.Max_Table_Cells / Span;

      function Lay_Out (Collapse : String) return Natural is
         Page : Unbounded_String := To_Unbounded_String
           ("<style>body { margin: 0; } table { border-collapse: " & Collapse & "; }"
            & " td { border: 1px solid red; padding: 0; }</style><table>");
      begin
         for R in 1 .. Rows loop
            Append (Page, "<tr><td colspan=" & Natural'Image (Span) & ">x</td></tr>");
         end loop;
         Append (Page, "</table>");
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         return Adi.Widget.Html_View.Statistics (W).Layout_Work;
      end Lay_Out;
   begin
      Put_Line ("Test: collapsed spans");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      declare
         Apart    : constant Natural := Lay_Out ("separate");
         Together : constant Natural := Lay_Out ("collapse");
      begin
         Put_Line ("  separate" & Apart'Image & " work, collapse" & Together'Image & " work");
         Assert (Together <= Apart + Rows * (Span / 4),
                 "collapsing" & Natural'Image (Rows) & " spans of" & Natural'Image (Span)
                 & " columns adds less work a row than a quarter of the columns:"
                 & Together'Image & " against" & Apart'Image);
      end;
      New_Line;
   end Test_Collapsed_Spans;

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

      --  html, head and body, a hidden div holding Cap / 2 - 3 elements
      --  of a text each, and a line break when Break: Cap - 1 nodes, or
      --  Cap - 2.
      function Bulk (Break : Boolean) return Unbounded_String is
        ("<div style='display: none'>" & (Cap / 2 - 3) * "<i>x</i>" & "</div>"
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

   --  A document's sheets keep Adi.CSS_Parser.Max_Document_Rules rules,
   --  one per selector of a group: a rule written within them applies,
   --  one past them is dropped, and the view files what was kept.
   procedure Test_Document_Rules is
      use type Adi.CSS_Styles.Color_Value;
      W   : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Cap : constant := Adi.CSS_Parser.Max_Document_Rules;

      function Color_Of (Id : String) return Adi.CSS_Styles.Color_Value is
         Found : Boolean;
         S     : constant Adi.CSS_Styles.Resolved_Style :=
           Adi.Widget.Html_View.Testing.Element_Style (W, Id, Found);
      begin
         Assert (Found, "element " & Id & " has a style");
         return S.Color;
      end Color_Of;

      Source : Unbounded_String := To_Unbounded_String ("<style>.early { color: rgb(0, 128, 0); } ");
   begin
      Put_Line ("Test: document rules");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      --  Cap - 2 rules after the first, then one group of two selectors:
      --  its first is the last kept, its second the first dropped.
      Append (Source, (Cap - 2) * ".a { color: red; } ");
      Append (Source, ".kept, .dropped { color: rgb(0, 0, 255); } ");
      Append (Source, ".later { color: rgb(0, 0, 255); }</style>");
      Append (Source, "<p id='e' class='early'>e</p><p id='k' class='kept'>k</p>"
              & "<p id='d' class='dropped'>d</p><p id='l' class='later'>l</p>");
      Adi.Widget.Html_View.Set_HTML (W, To_String (Source));
      Adi.Widget.Build_Items (+W);

      Assert (Adi.Widget.Html_View.Statistics (W).Sheet_Rules = Cap,
              "the view files Max_Document_Rules rules:"
              & Adi.Widget.Html_View.Statistics (W).Sheet_Rules'Image);
      Assert (Adi.Widget.Html_View.Statistics (W).Dropped_Rules = 2,
              "and counts the two left out:"
              & Adi.Widget.Html_View.Statistics (W).Dropped_Rules'Image);
      Assert (Color_Of ("e") = Adi.CSS_Styles.RGB (0, 128, 0), "the first rule applies");
      Assert (Color_Of ("k") = Adi.CSS_Styles.RGB (0, 0, 255), "and the last kept");
      Assert (Color_Of ("d") /= Adi.CSS_Styles.RGB (0, 0, 255)
                and then Color_Of ("l") /= Adi.CSS_Styles.RGB (0, 0, 255),
              "a rule past them does not, a group's selector among them");

      Adi.Widget.Html_View.Set_HTML (W, "<style>.a { color: red; }</style><p>x</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Adi.Widget.Html_View.Statistics (W).Dropped_Rules = 0,
              "a document within them leaves none out");
      New_Line;
   end Test_Document_Rules;

   --  The lookahead at a break opportunity reads what is glued to a word
   --  once: 100,000 short glued pieces, then one word glued to 100,000
   --  empty elements, each lay out. No count sees the lookahead, so the
   --  clock keeps a hang guard (Hang_Guard), far past what they take.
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
         Assert (Took < Hang_Guard, What & " within the hang guard:" & Took'Image);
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

   --  Many layers to order: siblings at scattered levels, absolutes
   --  among them, and chains of layers starting at one item as deep as
   --  the parser nests.
   procedure Test_Many_Layers is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Siblings : constant := 50_000;
      Depth    : constant := Adi.Widget.Html_View.Max_Depth - 2;

      --  The layout's work stays within Per_Node for each node; for what
      --  no count sees the clock keeps a hang guard (Hang_Guard).
      procedure Time (What : String; Page : Unbounded_String; Per_Node : Positive := 8) is
         Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;
         Took    : Duration;
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Took := Ada.Calendar."-" (Ada.Calendar.Clock, Started);
         Put_Line ("  " & What & Took'Image);
         Assert (Adi.Widget.Html_View.Testing.Document_Item_Count (W) > 1, What & " lays out");
         declare
            S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
         begin
            Assert (not S.Work_Cut and then S.Layout_Work <= Per_Node * S.Nodes,
                    What & ":" & S.Layout_Work'Image & " work for" & S.Nodes'Image & " nodes");
         end;
         Assert (Took < Hang_Guard, What & " within the hang guard:" & Took'Image);
      end Time;

      Page : Unbounded_String;
   begin
      Put_Line ("Test: many layers");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      for I in 1 .. Siblings loop
         Append (Page, "<span style='position: relative; z-index:" & Integer'Image (I mod 97 - 48)
                 & "'>x</span><b style='position: absolute'>y</b>");
      end loop;
      Time ("50,000 leveled siblings and as many absolutes", Page);
      Page := Null_Unbounded_String;
      for I in 1 .. 400 loop
         Append (Page, "<p>");
         Append (Page, Depth * "<span style='position: relative; z-index: 1'>");
         Append (Page, "deep");
         Append (Page, Depth * "</span>");
         Append (Page, "</p>");
      end loop;
      Time ("400 chains of" & Integer'Image (Depth) & " layers starting together", Page);
      New_Line;
   end Test_Many_Layers;

   --  Containers nested past Max_Depth, each holding text, in each
   --  layout mode that measures content: an element is measured at the
   --  widths its own container gives it, not at each width a measurement
   --  around it tries, so the work grows with the nesting, within
   --  Per_Node for each node.
   procedure Test_Nested_Measurement is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Deep : constant := Adi.Widget.Html_View.Max_Depth + 44;

      procedure Chain
        (What, Open, Close : String; Per_Node : Positive := 32; Levels : Positive := Deep)
      is
         Page    : Unbounded_String := To_Unbounded_String ("<p>");
         Deepest : Boolean := False;
      begin
         Append (Page, Levels * Open);
         Append (Page, "deepest");
         Append (Page, Levels * Close);
         Append (Page, "</p>");
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         declare
            S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
         begin
            Assert (not S.Work_Cut and then S.Layout_Work <= Per_Node * S.Nodes,
                    What & ":" & S.Layout_Work'Image & " work for" & S.Nodes'Image & " nodes");
         end;
         for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
            begin
               Deepest := Deepest or else Index (It.Text_Content, "deepest") > 0;
            end;
         end loop;
         Assert (Deepest, What & ": its deepest text shows");
      end Chain;
   begin
      Put_Line ("Test: nested measurement");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Chain ("flex containers", "<div style='display: flex'>a ", "</div>");
      Chain ("inline flex containers", "<span style='display: inline-flex'>a ", "</span>");
      Chain ("flex containers with percentage padding",
             "<div style='display: flex; padding-left: 1%'>a ", "</div>");
      Chain ("wrapping flex containers", "<div style='display: flex; flex-wrap: wrap'>a ", "</div>");
      Chain ("flex columns", "<div style='display: flex; flex-direction: column'>a ", "</div>");
      Chain ("growing flex items", "<div style='display: flex'><b style='flex: 1'>a</b>", "</div>");
      Chain ("grids", "<div style='display: grid'>a ", "</div>");
      Chain ("inline grids", "<span style='display: inline-grid'>a ", "</span>");
      Chain ("inline-blocks", "<span style='display: inline-block'>a ", "</span>");
      Chain ("floats", "<div style='float: left'>a ", "</div>");
      Chain ("absolute elements", "<div style='position: absolute'>a ", "</div>");
      --  Four elements a level, tbody among them: text past Max_Depth
      --  would land outside a cell.
      Chain ("tables", "<table><tr><td>a ", "</td></tr></table>",
             Levels => Adi.Widget.Html_View.Max_Depth / 4 - 1);
      Chain ("tables with captions", "<table><caption>c</caption><tr><td>a ", "</td></tr></table>",
             Levels => Adi.Widget.Html_View.Max_Depth / 5 - 1);
      Chain ("every mode in turn",
             "<div style='display: flex'>a <div style='display: grid'>a <div style='float: left'>a "
             & "<span style='display: inline-flex'>a <span style='display: inline-block'>a "
             & "<div style='display: flex; flex-direction: column'>a ",
             "</div></span></span></div></div></div>");

      --  Tables nested 40 deep, as legacy and mail pages nest them,
      --  around 3,000 paragraphs.
      declare
         Page : Unbounded_String;
      begin
         for Level in 1 .. 40 loop
            Append (Page, "<table border='1' cellpadding='2'><tr><td>");
            for P in 1 .. 75 loop
               Append (Page, "<p>a paragraph of some words</p>");
            end loop;
            Append (Page, "<td>side</td></tr><tr><td colspan='2'>");
         end loop;
         Append (Page, "deepest");
         Append (Page, 40 * "</td></tr></table>");
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         declare
            S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
         begin
            Assert (not S.Work_Cut and then S.Layout_Work <= 32 * S.Nodes,
                    "40 tables around 3,000 paragraphs:" & S.Layout_Work'Image & " work for"
                    & S.Nodes'Image & " nodes");
         end;
      end;
      New_Line;
   end Test_Nested_Measurement;

   --  Tens of thousands of floats in one context, on either side, in
   --  rows, beside text and beside blocks and atomic inlines of their
   --  own, and below many of no width: placing each, and finding the
   --  room of each line, takes steps growing with the square of the
   --  logarithm of their number, and the layout's work stays within
   --  Per_Node for each node.
   procedure Test_Many_Floats is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Log_2 (N : Positive) return Natural is
         L : Natural := 0;
      begin
         while 2 ** L < N loop
            L := L + 1;
         end loop;
         return L;
      end Log_2;

      procedure Count (What : String; Page : Unbounded_String; Per_Node : Positive := 8) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Html_View.Testing.Document_Item_Count (W) > 1, What & " lays out");
         declare
            S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
         begin
            Put_Line ("  " & What & ":" & S.Float_Steps'Image & " float steps");
            Assert (S.Float_Steps <= 4 * (Log_2 (S.Nodes) + 1) ** 2 * S.Nodes,
                    What & ":" & S.Float_Steps'Image & " float steps for" & S.Nodes'Image & " nodes");
            Assert (not S.Work_Cut and then S.Layout_Work <= Per_Node * S.Nodes,
                    What & ":" & S.Layout_Work'Image & " work for" & S.Nodes'Image & " nodes");
         end;
      end Count;

      function Img (N : Integer) return String is
        (Ada.Strings.Fixed.Trim (N'Image, Ada.Strings.Left));

      --  A float on Side of a width and height that vary with I.
      function Float_Box (Side : String; I : Natural) return String is
        ("<div style='float: " & Side & "; width: " & Img (7 + I mod 13) & "px; height: "
         & Img (5 + I mod 17) & "px'></div>");

      Page : Unbounded_String;
   begin
      Put_Line ("Test: many floats");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Count ("40,000 left floats of no height",
            40_000 * To_Unbounded_String ("<div style='float: left; width: 10px'></div>"));
      for I in 1 .. 40_000 loop
         Append (Page, Float_Box ("right", I));
      end loop;
      Count ("40,000 right floats in rows", Page);
      Page := Null_Unbounded_String;
      for I in 1 .. 40_000 loop
         Append (Page, Float_Box ((if I mod 3 = 0 then "right" else "left"), I));
      end loop;
      Count ("40,000 floats on both sides", Page);
      Page := Null_Unbounded_String;
      for I in 1 .. 20_000 loop
         Append (Page, Float_Box ((if I mod 5 = 0 then "right" else "left"), I) & "word" & Img (I) & " ");
      end loop;
      Count ("20,000 floats with text beside them", Page);
      Count ("10,000 lines, each beside the tall floats of no width of the lines above",
            10_000 * To_Unbounded_String
              ("x<div style='float: left; height: 99999px'></div>"
               & "<div style='float: left; height: 1px'></div><br>"));
      Page := Null_Unbounded_String;
      for I in 1 .. 10_000 loop
         Append (Page, Float_Box ("left", I));
      end loop;
      for I in 1 .. 10_000 loop
         Append (Page, "<div style='overflow: hidden'>x</div><span style='display: inline-block'>y</span>");
      end loop;
      Count ("10,000 floats, then as many blocks and atomic inlines of their own", Page);
      Page := Null_Unbounded_String;
      for I in 1 .. 8_000 loop
         Append (Page, "<div style='float: left; width: 0; height:" & Integer'Image (100_000 - I)
                 & "px'></div><div style='float: left; width: 0; height: 1px'></div>");
      end loop;
      Append (Page, "<div style='float: left; width: 601px; height: 5px'></div>");
      Count ("a float wider than the context below 16,000 of no width", Page);
      New_Line;
   end Test_Many_Floats;

   --  Floats with percentage margins, each holding a paragraph: every
   --  float is measured again inside each measurement around it, as its
   --  margin changes with the width it is measured in. The layout stops
   --  measuring at its work budget, every node still laid out, and
   --  keeps nothing it measured.
   procedure Test_Work_Budget is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Levels : constant := Adi.Widget.Html_View.Max_Depth - 6;
      Page   : Unbounded_String := To_Unbounded_String ("<p>");
      Deepest, After : Boolean := False;
      First  : Natural;
   begin
      Put_Line ("Test: work budget");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Append (Page, Levels * ("<div style='float: left; margin-left: 2%'>" & 20 * "lorem ipsum "));
      Append (Page, "deepest");
      Append (Page, Levels * "</div>");
      Append (Page, "</p><p>after</p>");
      Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      declare
         S     : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
         Limit : constant Natural := Adi.Widget.Html_View.Testing.Work_Limit (W);
      begin
         Assert (S.Work_Cut, "the layout runs out of work:" & S.Layout_Work'Image & " of" & Limit'Image);
         Assert (S.Layout_Work <= 2 * Limit, "and does at most twice its budget:" & S.Layout_Work'Image);
         Assert (Adi.Widget.Html_View.Testing.Kept_Trial_Count (W) = 0, "and keeps no measurement");
      end;
      First := Adi.Widget.Html_View.Testing.Document_Item_Count (W);
      for I in 1 .. First loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
         begin
            Deepest := Deepest or else Index (It.Text_Content, "deepest") > 0;
            After := After or else Index (It.Text_Content, "after") > 0;
         end;
      end loop;
      Assert (Deepest and then After, "its deepest text and what follows show");

      --  Laid out again, it stops at the same point.
      declare
         Before : Adi.Widget.Items_List.Vector;
         Same   : Boolean;
      begin
         for I in 1 .. First loop
            Before.Append (Adi.Widget.Html_View.Testing.Document_Item (W, I));
         end loop;
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 599.0, Height => 400.0));
         Adi.Widget.Build_Items (+W);
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
         Adi.Widget.Build_Items (+W);
         Same := Adi.Widget.Html_View.Testing.Document_Item_Count (W) = First;
         for I in 1 .. (if Same then First else 0) loop
            Same := Same and then Adi.Core."="
              (Adi.Widget.Html_View.Testing.Document_Item (W, I).Geometry, Before (I).Geometry);
         end loop;
         Assert (Same, "laid out again, the same");
      end;
      New_Line;
   end Test_Work_Budget;

   --  A layout passing its budget only once every measurement is done,
   --  as it places the last of the document, cuts nothing: it is not cut
   --  short and keeps what it measured.
   procedure Test_Work_Cut_Only_When_Cut is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Budget : constant := Adi.Widget.Html_View.Min_Layout_Work;

      --  N floats, each measured in each measurement around it, then
      --  Tail elements laid out once.
      procedure Load (N, Tail : Natural) is
         Page : Unbounded_String := To_Unbounded_String ("<p>");
      begin
         Append (Page, N * "<div style='float: left; margin-left: 2%'>a ");
         Append (Page, "deep");
         Append (Page, N * "</div>");
         Append (Page, "</p>");
         Append (Page, Tail * "<i>x</i>");
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
      end Load;

      Low, High : Natural;
      Measured  : Natural;
   begin
      Put_Line ("Test: work cut only when cut short");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      --  The most floats whose measurements stay within the budget.
      Low := 10;
      High := 160;
      while Low < High loop
         declare
            Mid : constant Natural := (Low + High + 1) / 2;
         begin
            Load (Mid, 0);
            if Adi.Widget.Html_View.Statistics (W).Layout_Work <= Budget - 100 then
               Low := Mid;
            else
               High := Mid - 1;
            end if;
         end;
      end loop;
      Load (Low, 0);
      Measured := Adi.Widget.Html_View.Statistics (W).Layout_Work;
      --  Each tail element counts two, for itself and its text.
      Load (Low, (Budget - Measured) / 2 + 50);
      declare
         S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
      begin
         Assert (Adi.Widget.Html_View.Testing.Work_Limit (W) = Budget,
                 "the document is small enough for the least budget");
         Assert (S.Layout_Work > Budget, "the layout passes its budget:" & S.Layout_Work'Image);
         Assert (not S.Work_Cut, "placing the last nodes, so nothing is cut short");
         Assert (Adi.Widget.Html_View.Testing.Kept_Trial_Count (W) > 0, "and it keeps its measurements");
      end;
      New_Line;
   end Test_Work_Cut_Only_When_Cut;

   --  Rules every element matches, more than the cascades' work budget
   --  lets the document's sheets be matched for all of them: the
   --  elements cascaded once it is spent take the default sheet's rules
   --  alone, at the same element every time, and the cut is counted.
   procedure Test_Cascade_Budget is
      use type Adi.CSS_Styles.Color_Value;
      W      : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Divs   : constant := 400;
      Rules  : constant := 4_096;
      Page   : Unbounded_String := To_Unbounded_String ("<style>");
      Red    : constant Adi.CSS_Styles.Color_Value := Adi.CSS_Styles.RGB (255, 0, 0);
      Blue   : constant Adi.CSS_Styles.Color_Value := Adi.CSS_Styles.RGB (0, 0, 255);

      function Id (K : Positive) return String is
        ("d" & Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Both));

      function Style_Of (K : Positive) return Adi.CSS_Styles.Resolved_Style is
         Found : Boolean;
      begin
         return S : constant Adi.CSS_Styles.Resolved_Style :=
           Adi.Widget.Html_View.Testing.Element_Style (W, Id (K), Found)
         do
            Assert (Found, "element " & Id (K) & " has a style");
         end return;
      end Style_Of;

      --  The first element the document's rules no longer reach.
      function First_Cut return Natural is
      begin
         for K in 1 .. Divs loop
            if Style_Of (K).Color /= Red then
               return K;
            end if;
         end loop;
         return 0;
      end First_Cut;

      Cut_At : Natural;
   begin
      Put_Line ("Test: cascade work budget");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Html_View.Set_Default_Stylesheet_String
        (W, "div { background-color: rgb(0, 0, 255) }");
      Append (Page, Rules * "div { color: rgb(255, 0, 0) } ");
      Append (Page, "a:hover { color: rgb(0, 128, 0) }</style><a href='#h'>link</a>");
      for K in 1 .. Divs loop
         Append (Page, "<div id='" & Id (K) & "'>x</div>");
      end loop;
      Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      declare
         S      : constant Adi.Widget.Html_View.Html_Statistics :=
           Adi.Widget.Html_View.Statistics (W);
         Budget : constant Natural :=
           Natural'Max (Adi.Widget.Html_View.Min_Cascade_Work,
                        Adi.Widget.Html_View.Cascade_Work_Factor * S.Nodes);
      begin
         Assert (S.Cascade_Cut, "the cascades run out of work:" & S.Cascade_Work'Image
                 & " of" & Budget'Image);
         Assert (S.Cascade_Work >= Budget and then S.Cascade_Work <= 2 * Budget,
                 "having done their budget, and at most twice it:" & S.Cascade_Work'Image);
      end;
      Cut_At := First_Cut;
      Assert (Cut_At > 1 and then Cut_At < Divs,
              "the first elements take the document's rules, the last do not:" & Cut_At'Image);
      Assert ((for all K in Cut_At .. Divs => Style_Of (K).Color /= Red)
                and then (for all K in 1 .. Divs => Style_Of (K).Background_Color = Blue),
              "past it none does, and all take the default sheet's");

      --  Cut, it keeps its cascades as the pointer moves.
      declare
         Spent : constant Natural := Adi.Widget.Html_View.Statistics (W).Cascade_Work;
         Link  : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Index (Adi.Widget.Get_Item (+W, I).Text_Content, "link") > 0 then
               Link := I;
            end if;
         end loop;
         Assert (Link > 0, "the link is laid out");
         if Link > 0 then
            declare
               G : constant Adi.Core.Rectangle := Adi.Widget.Get_Item (+W, Link).Geometry;
               use type Adi.Core.Pixel_Type;
            begin
               Adi.Widget.Set_Hovered (+W);
               Adi.Widget.On_Mouse_Move (+W, X => G.X + G.Width / 2.0, Y => G.Y + G.Height / 2.0);
               Adi.Widget.Build_Items (+W);
               Adi.Widget.Set_Hovered (+W, False);
               Adi.Widget.Build_Items (+W);
            end;
         end if;
         Assert (Adi.Widget.Html_View.Statistics (W).Cascade_Cut
                   and then Adi.Widget.Html_View.Statistics (W).Cascade_Work = Spent
                   and then First_Cut = Cut_At,
                 "a cut document is not cascaded again as the pointer moves");
      end;

      --  The same document again stops at the same element.
      Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      Assert (First_Cut = Cut_At, "a document laid out alike is cut alike:" & First_Cut'Image);

      --  A document within it is not cut.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>div { color: rgb(255, 0, 0) }</style><div id='d1'>x</div>");
      Adi.Widget.Build_Items (+W);
      Assert (not Adi.Widget.Html_View.Statistics (W).Cascade_Cut
                and then Style_Of (1).Color = Red,
              "a document within its budget is matched whole");
      New_Line;
   end Test_Cascade_Budget;

   --  Work that grows with the document alone: ::before and ::after on
   --  every element of a long document, and elements of thousands of
   --  classes tested against thousands of class rules, each class test
   --  a lookup.
   procedure Test_Cascade_Linear is
      W    : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Page : Unbounded_String;
      Pairs   : constant := 20_000;
      Classes : constant := 5_000;
   begin
      Put_Line ("Test: cascade work grows with the document");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Page := To_Unbounded_String
        ("<style>p::before { content: 'b' } p::after { content: 'a' }"
         & " div p { color: red }</style>");
      for K in 1 .. Pairs loop
         Append (Page, "<div><p>x</p></div>");
      end loop;
      Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      declare
         S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
      begin
         Assert (not S.Cascade_Cut and then S.Cascade_Work <= 64 * S.Nodes,
                 "generated content:" & S.Cascade_Work'Image & " work for" & S.Nodes'Image & " nodes");
      end;

      Page := To_Unbounded_String ("<style>");
      for K in 1 .. Classes loop
         Append (Page, ".a.y" & Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Both) & " { color: blue } ");
      end loop;
      Append (Page, "</style>");
      for D in 1 .. 40 loop
         Append (Page, "<div class='a");
         for K in 1 .. Classes loop
            Append (Page, " z" & Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Both));
         end loop;
         Append (Page, "'>x</div>");
      end loop;
      Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      declare
         S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
      begin
         Assert (not S.Cascade_Cut and then S.Cascade_Work <= 20 * Classes * 40,
                 "many classes against many class rules:" & S.Cascade_Work'Image & " work");
      end;
      New_Line;
   end Test_Cascade_Linear;

   --  More classes and attributes than the cascades index: the elements
   --  past Max_Indexed_Classes and Max_Indexed_Attributes are matched by
   --  reading their tags as written, alike.
   procedure Test_Index_Limits is
      use type Adi.CSS_Styles.Color_Value;
      W     : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Each  : constant := 16;
      Divs  : constant := Adi.Widget.Html_View.Max_Indexed_Attributes / Each + 64;
      Page  : Unbounded_String := To_Unbounded_String
        ("<style>.k15[data-a15='v&'] { color: rgb(255, 0, 0) }</style>");
      Red   : constant Adi.CSS_Styles.Color_Value := Adi.CSS_Styles.RGB (255, 0, 0);

      function Color_Of (Id : String) return Adi.CSS_Styles.Color_Value is
         Found : Boolean;
         S     : constant Adi.CSS_Styles.Resolved_Style :=
           Adi.Widget.Html_View.Testing.Element_Style (W, Id, Found);
      begin
         Assert (Found, "element " & Id & " has a style");
         return S.Color;
      end Color_Of;
   begin
      Put_Line ("Test: class and attribute index limits");
      pragma Assert (Each * Divs > Adi.Widget.Html_View.Max_Indexed_Classes);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      for D in 1 .. Divs loop
         Append (Page, "<div id=d" & Ada.Strings.Fixed.Trim (D'Image, Ada.Strings.Both) & " class='");
         for K in 0 .. Each - 1 loop
            Append (Page, " k" & Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Both));
         end loop;
         Append (Page, "'");
         for K in 1 .. Each - 2 loop
            Append (Page, " data-a" & Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Both) & "=x");
         end loop;
         Append (Page, (if D = Divs - 1 then " data-a15='v'>x</div>" else " data-a15='v&amp;'>x</div>"));
      end loop;
      Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      Assert (not Adi.Widget.Html_View.Statistics (W).Cascade_Cut, "within the work budget");
      Assert (Color_Of ("d1") = Red, "an indexed element matches");
      Assert (Color_Of ("d" & Ada.Strings.Fixed.Trim (Divs'Image, Ada.Strings.Both)) = Red,
              "one past the limits matches alike, read as written");
      Assert (Color_Of ("d" & Ada.Strings.Fixed.Trim (Natural'Image (Divs - 1), Ada.Strings.Both))
                /= Red,
              "and one whose value differs does not");
      New_Line;
   end Test_Index_Limits;

begin
   Start_Suite ("HTML view limits test");
   Test_Large_Documents;
   Test_Grid_Limits;
   Test_Table_Rows;
   Test_Collapsed_Spans;
   Test_Tiny_Properties;
   Test_Document_Nodes;
   Test_Document_Rules;
   Test_Glued_Content;
   Test_Many_Layers;
   Test_Nested_Measurement;
   Test_Many_Floats;
   Test_Work_Budget;
   Test_Work_Cut_Only_When_Cut;
   Test_Cascade_Budget;
   Test_Cascade_Linear;
   Test_Index_Limits;
   Finish;
end Html_View_Limits_Test;
