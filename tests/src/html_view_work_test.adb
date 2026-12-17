pragma Ada_2022;

with Ada.Calendar;

with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.Core;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  Adi.Widget.Html_View against inputs that make its layout work: glued
--  content, many layers, measurement nested past Max_Depth, tens of
--  thousands of floats, and the layout's work budget. The work stays
--  within a bound for each node, or stops at the budget. And the parser's
--  work finding what each tag closes, the same however deep the tag.
--  Kept apart from html_view_limits_test, whose time budget it would
--  share.
procedure Html_View_Work_Test is

   use type Adi.Widget.Html_View.Html_View_Handle;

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

   --  The parser's work (Statistics.Parse_Work): a tag finds what it
   --  closes by name, so the entries it reads do not grow with the depth
   --  of the elements open, or of those left unopened past Max_Depth, nor
   --  with the names that were open once: the table of names holds those
   --  open alone. Each case adds units inside Depth levels (divs, or g
   --  elements in an svg, or divs in an integration point) at two depths:
   --  the work the units add to the page without them is the same at
   --  both, and from the work measured to a quarter above it. A walk of
   --  the open elements would read about Depth entries a tag at the
   --  deeper one; names kept once closed would be probed again by each
   --  tag whose name collides with theirs. (A development build also
   --  checks, at the end of every document, that the open elements filed
   --  by name are those open, and the table holds their names alone, and
   --  that those left unopened are filed under their names.)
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
         return Adi.Widget.Html_View.Statistics (W).Parse_Work;
      end Work;

      --  Units opening Room elements at most add the same work 4 levels
      --  deep and as deep as leaves them and the last paragraph open, and
      --  from Measured to a quarter above it; past Max_Depth (Unopened),
      --  10 and 1,000 levels past it.
      procedure Check
        (What : String; Units : Unbounded_String; Room : Natural; Measured : Positive;
         Unopened : Boolean := False; Open : String := ""; Level : String := "<div>")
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
         Assert (Shallow = Deep, What & ": the same work" & Low'Image & " and" & High'Image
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
      --  Measured: the work the units add at either depth, here; Count
      --  for Count stray end tags, one probe each.
      Check ("stray end tags", Repeated ("</x>"), Room => 0, Measured => Count);
      Check ("stray end tags of many names",
             Repeated ("</b></li></td></tr></table></svg></g></foreignObject></p></html>"),
             Room => 0, Measured => 18_000);
      Check ("matched end tags", Repeated ("<p>x</p>"), Room => 1, Measured => 4_000);
      Check ("implied list item ends", Repeated ("<ul><li><b>a<li><i>b<li>c</ul>"),
             Room => 3, Measured => 40_000);
      Check ("self-closed list items", Repeated ("<li/>"), Room => 0, Measured => 2_000);
      Check ("implied cell and row ends", Repeated ("<table><tr><td>a<td>b<th>c<tr><td>d</table>"),
             Room => 3, Measured => 44_000);
      Check ("mis-nested formatting", Repeated ("<b><i>x</b>y</i>"), Room => 2, Measured => 8_000);
      Check ("svg content",
             Repeated ("<svg><g><rect/></x></g><foreignObject><div>t</div></foreignObject></svg>"),
             Room => 4, Measured => 20_000);
      Check ("breakouts", Repeated ("<svg><g><g><p>x</p>"), Room => 4, Measured => 16_000);
      --  Past Max_Depth a look-up among those left unopened, filing one
      --  and closing it each count one and the names compared: 6 a stray
      --  end tag, one name compared, and 128 a unit.
      Check ("stray end tags past Max_Depth", Repeated ("</x>"), Room => 0, Measured => 12_000,
             Unopened => True);
      Check ("list items past Max_Depth", Repeated ("<ul><li><b>a<li><i>b<li>c</ul>"),
             Room => 0, Measured => 256_000, Unopened => True);
      Check ("stray end tags in svg content", Repeated ("</x>"), Room => 0, Measured => 4_000,
             Open => "<svg>", Level => "<g>");
      Check ("matched end tags in svg content", Repeated ("<g><rect/></g>"), Room => 1,
             Measured => 4_000, Open => "<svg>", Level => "<g>");
      Check ("stray end tags in an integration point", Repeated ("</x>"), Room => 0,
             Measured => Count, Open => "<svg><foreignObject>");
      Check ("colliding names opened and closed, then stray end tags",
             Opened_And_Closed (Collide), Room => 1, Measured => 6_000);
      Check ("the same in svg content", Opened_And_Closed (Collide), Room => 1, Measured => 8_000,
             Open => "<svg>", Level => "<g>");
      Check ("sequential names opened and closed, then stray end tags",
             Opened_And_Closed (Ordered), Room => 1, Measured => 6_002);
      Check ("the same in svg content", Opened_And_Closed (Ordered), Room => 1, Measured => 8_006,
             Open => "<svg>", Level => "<g>");
      --  Colliding names open at once are probed by each tag of a name
      --  colliding with theirs: at most the names open, Max_Depth + 1.
      Check ("200 colliding names open at once, then stray end tags",
             Open_At_Once (Collide, 200), Room => 200, Measured => 299_370);
      Check ("200 sequential names open at once, then stray end tags",
             Open_At_Once (Ordered, 200), Room => 200, Measured => 2_432);
      New_Line;
   end Test_Parse_Work;

   --  Past Max_Depth the elements left unopened are filed by name in a
   --  balanced tree ordered by name, Parse_Work counting each look-up
   --  and each name it compares: a look-up compares at most 2 log2 (N +
   --  1) + 1 of the N names filed, however they hash (colliding: alike
   --  for Ada.Strings.Hash), sort (sequential), share a prefix (long:
   --  1,000 characters differing in the last nine) or not (ordinary:
   --  short). Each case leaves Population names unopened at once inside
   --  divs past Max_Depth, then adds Strays end tags of a name none of
   --  them has. Both lie from the work measured to a quarter above it.
   --  A stray end tag's work is its look-up, the three of the
   --  integration points left unopened and the probe of the names open,
   --  5, and the names its look-up compares; a name's filing is 1 and
   --  the names it compares. So the strays' work is at most Strays times
   --  5 and the bound (the divs' name filed too), and the filing's at
   --  most Population times 1 and the bound. A
   --  name leaves when its last element left unopened closes: a look-up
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
         return Adi.Widget.Html_View.Statistics (W).Parse_Work;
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
         Assert (Strayed <= Strays * (5 + Bound),
                 What & ": the look-ups compare at most" & Bound'Image & " names each, on average:" & Strayed'Image);
      end Check;

      Collide  : constant Namer := Colliding'Unrestricted_Access;
      Ordered  : constant Namer := Sequential'Unrestricted_Access;
      Prefixed : constant Namer := Long'Unrestricted_Access;
      Plain    : constant Namer := Ordinary'Unrestricted_Access;
   begin
      Put_Line ("Test: work past Max_Depth");
      --  Measured, the work filing the names and the strays' (each stray's
      --  names compared: its work less 5): colliding 1,622 and 26,000 (8),
      --  287,517 and 40,000 (15); sequential 2,424 and 36,000 (13), 502,777
      --  and 62,000 (26); long 2,439 and 38,000 (14), 502,813 and 64,000
      --  (27); ordinary 2,230 and 30,000 (10), 435,202 and 46,000 (18).
      Check ("200 colliding names", Collide, 200, Filing => 1_622, Looking_Up => 26_000);
      Check ("20,000 colliding names", Collide, 20_000, Filing => 287_517, Looking_Up => 40_000);
      Check ("200 sequential names", Ordered, 200, Filing => 2_424, Looking_Up => 36_000);
      Check ("20,000 sequential names", Ordered, 20_000, Filing => 502_777, Looking_Up => 62_000);
      Check ("200 long names", Prefixed, 200, Filing => 2_439, Looking_Up => 38_000);
      Check ("20,000 long names", Prefixed, 20_000, Filing => 502_813, Looking_Up => 64_000);
      Check ("200 ordinary names", Plain, 200, Filing => 2_230, Looking_Up => 30_000);
      Check ("20,000 ordinary names", Plain, 20_000, Filing => 435_202, Looking_Up => 46_000);

      --  20,000 names each left unopened and closed inside one kept
      --  unopened: the names filed are div and keep again. Measured
      --  12,000, one name compared a stray.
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
         Assert (Strayed >= 12_000 and then Strayed <= 12_000 + 12_000 / 4
                   and then Strayed <= Strays * (5 + Compared_At_Most (2)),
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
   Test_Work_Budget;
   Test_Work_Cut_Only_When_Cut;
   Test_Parse_Work;
   Test_Unopened_Work;
   Finish;
end Html_View_Work_Test;
