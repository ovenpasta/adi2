pragma Ada_2022;

with Ada.Calendar;

with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  Adi.Widget.Html_View against inputs that make its layout work: glued
--  content, many layers, measurement nested past Max_Depth, tens of
--  thousands of floats; and the parser's work finding what each tag
--  closes, the same however deep the tag. The work stays within a bound
--  for each node. Kept apart from html_view_limits_test, whose time
--  budget it would share; the document's work budget is
--  html_view_budget_test's.
procedure Html_View_Work_Test is

   use type Adi.Widget.Html_View.Html_View_Handle;

   package HVT renames Adi.Widget.Html_View.Testing;

   --  The layout units of the last layout pass, its float steps 1,024
   --  to a unit.
   function Layout_Count (W : Adi.Widget.Html_View.Html_View_Handle) return Natural is
     (Natural (HVT.Layout_Units (W, HVT.Layout_Share) + HVT.Layout_Units (W, HVT.Float_Share) / 1024));

   --  The float steps of the last layout pass.
   function Float_Steps (W : Adi.Widget.Html_View.Html_View_Handle) return Natural is
     (Natural (HVT.Layout_Units (W, HVT.Float_Share)));

   --  The entries the last pass reading a document read finding what
   --  each tag closes.
   function Parse_Count (W : Adi.Widget.Html_View.Html_View_Handle) return Natural is
     (Natural (HVT.Load_Units (W, HVT.Parse_Share)));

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
            Assert (not HVT.Counts_Work or else Layout_Count (W) <= Per_Node * S.Nodes,
                    What & ":" & Layout_Count (W)'Image & " work for" & S.Nodes'Image & " nodes");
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
            Assert (not HVT.Counts_Work or else Layout_Count (W) <= Per_Node * S.Nodes,
                    What & ":" & Layout_Count (W)'Image & " work for" & S.Nodes'Image & " nodes");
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
            Assert (not HVT.Counts_Work or else Layout_Count (W) <= 32 * S.Nodes,
                    "40 tables around 3,000 paragraphs:" & Layout_Count (W)'Image & " work for"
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

      procedure Count
        (What : String; Page : Unbounded_String; Floats : Positive; Per_Node : Positive := 8) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Html_View.Testing.Document_Item_Count (W) > 1, What & " lays out");
         declare
            S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
         begin
            Put_Line ("  " & What & ":" & Float_Steps (W)'Image & " float steps");
            Assert (not HVT.Counts_Work or else Float_Steps (W) <= 4 * (Log_2 (S.Nodes) + 1) ** 2 * S.Nodes,
                    What & ":" & Float_Steps (W)'Image & " float steps for" & S.Nodes'Image & " nodes");
            --  Each float placed takes a step at least: every one is
            --  counted.
            Assert (not HVT.Counts_Work or else Float_Steps (W) >= Floats,
                    What & ":" & Float_Steps (W)'Image & " float steps for" & Floats'Image & " floats");
            Assert (not HVT.Counts_Work or else Layout_Count (W) <= Per_Node * S.Nodes,
                    What & ":" & Layout_Count (W)'Image & " work for" & S.Nodes'Image & " nodes");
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
            40_000 * To_Unbounded_String ("<div style='float: left; width: 10px'></div>"), 40_000);
      for I in 1 .. 40_000 loop
         Append (Page, Float_Box ("right", I));
      end loop;
      Count ("40,000 right floats in rows", Page, 40_000);
      Page := Null_Unbounded_String;
      for I in 1 .. 40_000 loop
         Append (Page, Float_Box ((if I mod 3 = 0 then "right" else "left"), I));
      end loop;
      Count ("40,000 floats on both sides", Page, 40_000);
      Page := Null_Unbounded_String;
      for I in 1 .. 20_000 loop
         Append (Page, Float_Box ((if I mod 5 = 0 then "right" else "left"), I) & "word" & Img (I) & " ");
      end loop;
      Count ("20,000 floats with text beside them", Page, 20_000);
      Count ("10,000 lines, each beside the tall floats of no width of the lines above",
            10_000 * To_Unbounded_String
              ("x<div style='float: left; height: 99999px'></div>"
               & "<div style='float: left; height: 1px'></div><br>"), 20_000);
      Page := Null_Unbounded_String;
      for I in 1 .. 10_000 loop
         Append (Page, Float_Box ("left", I));
      end loop;
      for I in 1 .. 10_000 loop
         Append (Page, "<div style='overflow: hidden'>x</div><span style='display: inline-block'>y</span>");
      end loop;
      Count ("10,000 floats, then as many blocks and atomic inlines of their own", Page, 10_000);
      Page := Null_Unbounded_String;
      for I in 1 .. 8_000 loop
         Append (Page, "<div style='float: left; width: 0; height:" & Integer'Image (100_000 - I)
                 & "px'></div><div style='float: left; width: 0; height: 1px'></div>");
      end loop;
      Append (Page, "<div style='float: left; width: 601px; height: 5px'></div>");
      Count ("a float wider than the context below 16,000 of no width", Page, 16_001);
      New_Line;
   end Test_Many_Floats;

   --  The parser's work (its share of Load_Work): a tag finds what it
   --  closes by name, so the entries it reads do not grow with the depth
   --  of the elements open, or of those left unopened past Max_Depth, nor
   --  with the names that were open once: the table of names holds those
   --  open alone. Each case adds units inside Depth levels (divs, or g
   --  elements in an svg, or divs in an integration point) at two depths:
   --  the work the units add to the page without them is the same at
   --  both, and from the work measured to a quarter above it. A walk of
   --  the open elements would read about Depth entries a tag at the
   --  deeper one. (A development build also checks, at the end of
   --  every document, that the elements filed by name are those on the
   --  stack.)
   procedure Test_Parse_Work is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Count : constant := 2_000;

      --  The parse work of Units after Open and Depth Levels.
      function Work (Open, Level : String; Depth : Natural; Units : Unbounded_String)
        return Natural
      is
         Page : Unbounded_String;
      begin
         Append (Page, Open);
         Append (Page, Depth * Level);
         Append (Page, Units);
         Append (Page, "<p>end</p>");
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         return Parse_Count (W);
      end Work;

      --  Units opening Room elements at most add the same work 4 levels
      --  deep and as deep as leaves them and the last paragraph open, and
      --  from Measured to a quarter above it; past Max_Depth (Unopened),
      --  10 and 1,000 levels past it. Nodes placed before others have
      --  all numbered again, the levels too (Moves).
      procedure Check
        (What : String; Units : Unbounded_String; Room, Measured : Natural;
         Unopened, Moves : Boolean := False; Open : String := ""; Level : String := "<div>")
      is
         Opened  : constant Natural := Ada.Strings.Fixed.Count (Open, "<");
         Tags    : constant Natural := Ada.Strings.Unbounded.Count (Units, "<");
         Low     : constant Natural :=
           (if Unopened then Adi.Widget.Html_View.Max_Depth + 10 else 4);
         High    : constant Natural :=
           (if Unopened then Adi.Widget.Html_View.Max_Depth + 1_000
            else Adi.Widget.Html_View.Max_Depth - 2 - Room - Opened);
         Shallow : constant Natural :=
           Work (Open, Level, Low, Units) - Work (Open, Level, Low, Null_Unbounded_String);
         Deep    : constant Natural :=
           Work (Open, Level, High, Units) - Work (Open, Level, High, Null_Unbounded_String);
      begin
         Put_Line ("  " & What & ":" & Shallow'Image & " and" & Deep'Image & " for" & Tags'Image
                   & " tags," & Low'Image & " and" & High'Image & " deep");
         Assert (Deep = Shallow + (if Moves then High - Low else 0), What & ": the same work" & Low'Image & " and" & High'Image
                 & " deep:" & Shallow'Image & Deep'Image);
         Assert (Deep >= Measured and then Deep <= Measured + Measured / 4,
                 What & ": the work measured," & Measured'Image & ", to a quarter above it:"
                 & Deep'Image & " for" & Tags'Image & " tags");
      end Check;

      function Repeated (Unit : String) return Unbounded_String is (Count * Unit);

      --  The I-th of 4,096 names whose Ada.Strings.Hash is the same: the
      --  blocks "@a@z" and "aba;" hash alike.
      function Colliding (I : Natural) return String is
         Name : Unbounded_String := To_Unbounded_String ("x");
      begin
         for Bit in 0 .. 11 loop
            Append (Name, (if I / 2 ** Bit mod 2 = 1 then "aba;" else "@a@z"));
         end loop;
         return To_String (Name);
      end Colliding;

      --  A name of the same length as those, not colliding.
      function Sequential (I : Natural) return String is
         Digits_Of : constant String := Ada.Strings.Fixed.Trim (I'Image, Ada.Strings.Left);
      begin
         return "x" & Ada.Strings.Fixed."*" (48 - Digits_Of'Length, '0') & Digits_Of;
      end Sequential;

      type Namer is access function (I : Natural) return String;

      --  Count elements each opened and closed under its own name, then
      --  Count end tags of a name none of them has.
      function Opened_And_Closed (Name : Namer) return Unbounded_String is
         Units : Unbounded_String;
      begin
         for I in 0 .. Count - 1 loop
            Append (Units, "<" & Name (I) & "></" & Name (I) & ">");
         end loop;
         Append (Units, Count * ("</" & Name (Count) & ">"));
         return Units;
      end Opened_And_Closed;

      --  Open names open at once, Count end tags of a name none of them
      --  has, then their end tags.
      function Open_At_Once (Name : Namer; Open : Positive) return Unbounded_String is
         Units : Unbounded_String;
      begin
         for I in 0 .. Open - 1 loop
            Append (Units, "<" & Name (I) & ">");
         end loop;
         Append (Units, Count * ("</" & Name (Count) & ">"));
         for I in reverse 0 .. Open - 1 loop
            Append (Units, "</" & Name (I) & ">");
         end loop;
         return Units;
      end Open_At_Once;

      Collide : constant Namer := Colliding'Unrestricted_Access;
      Ordered : constant Namer := Sequential'Unrestricted_Access;
   begin
      Put_Line ("Test: parse work");
      if not HVT.Counts_Work then
         Put_Line ("  (development builds alone count the parse's share)");
         return;
      end if;
      --  Room for the floods below, past what their size buys.
      HVT.Set_Work_Budget (W, 2 ** 40);
      --  Measured: the work the units add at either depth, here; Count
      --  for Count stray end tags, one look-up each. A name HTML_Tag has
      --  costs none; another, filed, looked up or closed, one and the
      --  names compared.
      Check ("stray end tags", Repeated ("</x>"), Room => 0, Measured => Count);
      Check ("stray end tags of many names",
             Repeated ("</b></li></td></tr></table></svg></g></foreignObject></p></html>"),
             Room => 0, Measured => 4_000);
      Check ("matched end tags", Repeated ("<p>x</p>"), Room => 1, Measured => 0);
      Check ("implied list item ends", Repeated ("<ul><li><span>a<li><cite>b<li>c</ul>"),
             Room => 3, Measured => 16_000);
      Check ("list items without end tags", Repeated ("<li/>"), Room => 1, Measured => 0);
      Check ("implied cell and row ends", Repeated ("<table><tr><td>a<td>b<th>c<tr><td>d</table>"),
             Room => 4, Measured => 0);
      Check ("mis-nested formatting", Repeated ("<b><i>x</b>y</i>"), Room => 2, Measured => 12_000);
      --  The list of active formatting elements and the stack are read
      --  from the elements mis-nested alone, not from those around them.
      Check ("formatting opened again", Repeated ("<p><b><i>x</p>y</i></b>"), Room => 3, Measured => 14_000);
      --  Each copy of an element is charged its attributes' text.
      Check ("a long attribute opened again", Repeated ("<p>x"), Room => 2, Measured => 1_000 * Count,
             Open => "<p><b title=" & [1 .. 994 => 'x'] & ">");
      Check ("blocks adopted", Repeated ("<b><i><div>x</b>y</i></div>"), Room => 4,
             Measured => 64_009, Moves => True);
      Check ("content before its table", Repeated ("<table>x<b>y</b><tr>z</table>"), Room => 3,
             Measured => 30_009, Moves => True);
      Check ("svg content",
             Repeated ("<svg><g><rect/></x></g><foreignObject><div>t</div></foreignObject></svg>"),
             Room => 4, Measured => 60_000);
      Check ("breakouts", Repeated ("<svg><g><g><p>x</p>"), Room => 4, Measured => 36_000);
      Check ("stray end tags past Max_Depth", Repeated ("</x>"), Room => 0, Measured => 2_000,
             Unopened => True);
      Check ("list items past Max_Depth", Repeated ("<ul><li><span>a<li><cite>b<li>c</ul>"),
             Room => 0, Measured => 16_000, Unopened => True);
      Check ("stray end tags in svg content", Repeated ("</x>"), Room => 0, Measured => 6_000,
             Open => "<svg>", Level => "<g>");
      Check ("matched end tags in svg content", Repeated ("<g><rect/></g>"), Room => 1,
             Measured => 24_000, Open => "<svg>", Level => "<g>");
      Check ("stray end tags in an integration point", Repeated ("</x>"), Room => 0,
             Measured => Count, Open => "<svg><foreignObject>");
      Check ("colliding names opened and closed, then stray end tags",
             Opened_And_Closed (Collide), Room => 1, Measured => 16_000);
      Check ("the same in svg content", Opened_And_Closed (Collide), Room => 1, Measured => 28_000,
             Open => "<svg>", Level => "<g>");
      Check ("sequential names opened and closed, then stray end tags",
             Opened_And_Closed (Ordered), Room => 1, Measured => 16_000);
      Check ("the same in svg content", Opened_And_Closed (Ordered), Room => 1, Measured => 28_000,
             Open => "<svg>", Level => "<g>");
      Check ("200 colliding names open at once, then stray end tags",
             Open_At_Once (Collide, 200), Room => 200, Measured => 25_074);
      Check ("200 sequential names open at once, then stray end tags",
             Open_At_Once (Ordered, 200), Room => 200, Measured => 33_884);
      New_Line;
   end Test_Parse_Work;

   --  Elements whose names HTML_Tag does not have are filed by name in a
   --  balanced tree ordered by name, the parse's work counting each look-up
   --  and each name it compares: a look-up compares at most 2 log2 (N +
   --  1) + 1 of the N names filed, however they hash (colliding: alike
   --  for Ada.Strings.Hash), sort (sequential), share a prefix (long:
   --  1,000 characters differing in the last nine) or not (ordinary:
   --  short). Each case leaves Population names unopened at once inside
   --  divs past Max_Depth, then adds Strays end tags of a name none of
   --  them has. Both lie from the work measured to a quarter above it.
   --  A look-up's work, a filing's too, is 1 and the names it compares:
   --  at most Strays, or Population, times 1 and the bound. A name leaves
   --  when its last element closes: a look-up
   --  past 20,000 names unopened and closed again compares at most the
   --  two names filed.
   procedure Test_Unopened_Work is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Strays : constant := 2_000;
      Deep   : constant Unbounded_String := (Adi.Widget.Html_View.Max_Depth + 4) * To_Unbounded_String ("<div>");

      function Ceiling_Log_2 (N : Positive) return Natural is
         L : Natural := 0;
      begin
         while 2 ** L < N loop
            L := L + 1;
         end loop;
         return L;
      end Ceiling_Log_2;

      --  The most names a look-up among N compares.
      function Compared_At_Most (N : Positive) return Natural is (2 * Ceiling_Log_2 (N + 1) + 1);

      function Work (Page : Unbounded_String) return Natural is
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page & "<p>end</p>"));
         return Parse_Count (W);
      end Work;

      function Digits_Of (I : Natural; Width : Positive) return String is
         Image : constant String := Ada.Strings.Fixed.Trim (I'Image, Ada.Strings.Left);
      begin
         return Ada.Strings.Fixed."*" (Width - Image'Length, '0') & Image;
      end Digits_Of;

      --  The I-th of 32,768 names Ada.Strings.Hash hashes alike.
      function Colliding (I : Natural) return String is
         Name : Unbounded_String := To_Unbounded_String ("x");
      begin
         for Bit in 0 .. 14 loop
            Append (Name, (if I / 2 ** Bit mod 2 = 1 then "aba;" else "@a@z"));
         end loop;
         return To_String (Name);
      end Colliding;

      function Sequential (I : Natural) return String is ("x" & Digits_Of (I, 60));
      function Long (I : Natural) return String is (Ada.Strings.Fixed."*" (991, 'a') & Digits_Of (I, 9));
      function Ordinary (I : Natural) return String is
        ("n" & Ada.Strings.Fixed.Trim (I'Image, Ada.Strings.Left));

      type Namer is access function (I : Natural) return String;

      --  Population names of Name left unopened at once, then Strays end
      --  tags of a name none of them has: the work the names add, from
      --  Filing to a quarter above it, and the strays, from Looking_Up.
      procedure Check (What : String; Name : Namer; Population : Positive; Filing, Looking_Up : Positive) is
         Page  : Unbounded_String := Deep;
         Bound : constant Natural := Compared_At_Most (Population + 1);
         Base, Filed, Strayed : Natural;
      begin
         Base := Work (Page);
         for I in 0 .. Population - 1 loop
            Append (Page, "<" & Name (I) & ">");
         end loop;
         Filed := Work (Page) - Base;
         Append (Page, Strays * ("</" & Name (Population) & ">"));
         Strayed := Work (Page) - Base - Filed;
         Put_Line ("  " & What & ":" & Filed'Image & " filing" & Population'Image & " names,"
                   & Strayed'Image & " for" & Strays'Image & " stray end tags");
         Assert (Filed >= Filing and then Filed <= Filing + Filing / 4,
                 What & ": filing the names, the work measured," & Filing'Image & ", to a quarter above it:"
                 & Filed'Image);
         Assert (Filed <= Population * (1 + Bound),
                 What & ": the filings compare at most" & Bound'Image & " names each, on average:" & Filed'Image);
         Assert (Strayed >= Looking_Up and then Strayed <= Looking_Up + Looking_Up / 4,
                 What & ": the stray end tags, the work measured," & Looking_Up'Image
                 & ", to a quarter above it:" & Strayed'Image);
         Assert (Strayed <= Strays * (1 + Bound),
                 What & ": the look-ups compare at most" & Bound'Image & " names each, on average:" & Strayed'Image);
      end Check;

      Collide  : constant Namer := Colliding'Unrestricted_Access;
      Ordered  : constant Namer := Sequential'Unrestricted_Access;
      Prefixed : constant Namer := Long'Unrestricted_Access;
      Plain    : constant Namer := Ordinary'Unrestricted_Access;
   begin
      Put_Line ("Test: work past Max_Depth");
      if not HVT.Counts_Work then
         Put_Line ("  (development builds alone count the parse's share)");
         return;
      end if;
      HVT.Set_Work_Budget (W, 2 ** 40);
      --  Measured, the work filing the names and the strays' (each stray's
      --  names compared: its work less 1): colliding 1,584 and 18,000 (8),
      --  287,368 and 32,000 (15); sequential and long 2,392 and 28,000
      --  (13), 502,714 and 54,000 (26); ordinary 2,164 and 26,000 (12),
      --  438,040 and 46,000 (22).
      Check ("200 colliding names", Collide, 200, Filing => 1_584, Looking_Up => 18_000);
      Check ("20,000 colliding names", Collide, 20_000, Filing => 287_368, Looking_Up => 32_000);
      Check ("200 sequential names", Ordered, 200, Filing => 2_392, Looking_Up => 28_000);
      Check ("20,000 sequential names", Ordered, 20_000, Filing => 502_714, Looking_Up => 54_000);
      Check ("200 long names", Prefixed, 200, Filing => 2_392, Looking_Up => 28_000);
      Check ("20,000 long names", Prefixed, 20_000, Filing => 502_714, Looking_Up => 54_000);
      Check ("200 ordinary names", Plain, 200, Filing => 2_164, Looking_Up => 26_000);
      Check ("20,000 ordinary names", Plain, 20_000, Filing => 438_040, Looking_Up => 46_000);

      --  20,000 names each left unopened and closed inside one kept
      --  unopened: the name filed is keep again. Measured 4,000, one name compared a stray.
      declare
         Page : Unbounded_String := Deep & "<keep>";
         Base, Strayed : Natural;
      begin
         for I in 0 .. 19_999 loop
            Append (Page, "<" & Ordinary (I) & "></" & Ordinary (I) & ">");
         end loop;
         Base := Work (Page);
         Append (Page, Strays * ("</" & Ordinary (20_000) & ">"));
         Strayed := Work (Page) - Base;
         Put_Line ("  names closed again:" & Strayed'Image & " for" & Strays'Image & " stray end tags");
         Assert (Strayed >= 4_000 and then Strayed <= 4_000 + 4_000 / 4
                   and then Strayed <= Strays * (1 + Compared_At_Most (1)),
                 "a name leaves when its last element left unopened closes:" & Strayed'Image);
      end;
      New_Line;
   end Test_Unopened_Work;

begin
   Start_Suite ("HTML view layout work test");
   Test_Glued_Content;
   Test_Many_Layers;
   Test_Nested_Measurement;
   Test_Many_Floats;
   Test_Parse_Work;
   Test_Unopened_Work;
   Finish;
end Html_View_Work_Test;
