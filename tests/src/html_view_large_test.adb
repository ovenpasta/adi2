pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.Core;
with Adi.Widget;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  Adi.Widget.Html_View against documents as large as the browser lets
--  a page be: each loads within the stack and reads and lays out within
--  a thirty-second of its work budget. Kept apart from
--  html_view_limits_test, whose time budget it would share.
procedure Html_View_Large_Test is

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
         declare
            S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
         begin
            Put_Line ("  " & What & ": load" & S.Load_Work'Image & ", layout" & S.Layout_Work'Image
                      & " of" & S.Work_Budget'Image);
            Assert (S.Load_Work <= S.Work_Budget / 32 and then S.Layout_Work <= S.Work_Budget / 32,
                    "within a thirty-second of its work budget, " & What & ": load" & S.Load_Work'Image
                    & ", layout" & S.Layout_Work'Image & " of" & S.Work_Budget'Image);
         end;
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
                                Adi.Core.Pixel_Type (Items / 2 + Adi.Widget.Html_View.Testing.Max_Grid_Row_Spans)),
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

begin
   Start_Suite ("HTML view large documents test");
   Test_Large_Documents;
   Finish;
end Html_View_Large_Test;
