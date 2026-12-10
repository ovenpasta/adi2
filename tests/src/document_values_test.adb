--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Fixed;
with Ada.Text_IO;                    use Ada.Text_IO;
with Ada.Strings.Unbounded;          use Ada.Strings.Unbounded;

with Adi.Build_Profile;
with Adi.Core;                       use Adi.Core;
with Adi.CSS_Calc;
with Adi.CSS_Parser.Testing;
with Adi.CSS_Styles;                 use Adi.CSS_Styles;
use Adi.CSS_Styles.Store_Statistics;
with Adi.CSS_Styles.Testing;
with Adi.Image;
with Adi.Resolved_Styles;
with Adi.Resolved_Styles.Testing;
with Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Adi.Widget.Label;
with Adi.Widget_Styles;              use Adi.Widget_Styles;
with Test_Support;                   use Test_Support;

--  A document's capped values (gradients and what names them, paints,
--  dash arrays, grid lines and their sets, calc() expressions) live in
--  its own value arena, and its resolved styles in the region that goes
--  with it: navigating leaves the global stores as they were, one
--  document's budget refuses it alone, what the view or the application
--  kept of a document gone reads as none or as the default style, and
--  what is global by design (tag defaults, the application's callbacks)
--  stays global.
procedure Document_Values_Test is

   package HV renames Adi.Widget.Html_View;
   package HVT renames Adi.Widget.Html_View.Testing;
   package VA renames Adi.CSS_Styles.Testing;
   package RT renames Adi.Resolved_Styles.Testing;
   package RS renames Adi.Resolved_Styles;
   use type RS.Resolved_Handle;
   use type HV.Html_View_Handle;
   use type VA.Arena;
   use type Adi.Image.Image_Handle;

   function Img (K : Integer) return String is
     (Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Left));

   procedure Show (V : HV.Html_View_Handle; Width : Pixel_Type := 400.0) is
   begin
      Adi.Widget.Set_Geometry (HV."+" (V), (X => 0.0, Y => 0.0, Width => Width, Height => 300.0));
      Adi.Widget.Build_Items (HV."+" (V));
   end Show;

   procedure Load (V : HV.Html_View_Handle; Source : String) is
   begin
      HV.Set_HTML (V, Source);
      Show (V);
   end Load;

   --  Every capped global store, and the background images naming a
   --  gradient.
   type Capped_Counts is record
      Gradients, Paints, Dashes, Lines, Line_Sets, Backgrounds, Calc : Natural;
   end record;

   function Take return Capped_Counts is
     ((Gradients   => Interned_Gradients,
       Paints      => Interned_Paints,
       Dashes      => Interned_Dash_Arrays,
       Lines       => Entries (Grid_Line_Store),
       Line_Sets   => Entries (Grid_Line_Set_Store),
       Backgrounds => Entries (Background_Image_Store),
       Calc        => Adi.CSS_Calc.Node_Count));

   function Image (C : Capped_Counts) return String is
     (C.Gradients'Image & C.Paints'Image & C.Dashes'Image & C.Lines'Image
      & C.Line_Sets'Image & C.Backgrounds'Image & C.Calc'Image);

   --  A document of Count distinct values of every capped kind from
   --  Seed: a gradient on currentcolor, a calc() width, grid lines past
   --  the inline range, an SVG paint naming a url and a dash list.
   function Hostile (Seed, Count : Natural) return String is
      S : Unbounded_String := To_Unbounded_String ("<!DOCTYPE html><style>");
      B : Unbounded_String;
   begin
      for K in Seed .. Seed + Count - 1 loop
         Append (S, ".g" & Img (K) & "{background-image:linear-gradient(" & Img (K mod 360)
                 & "deg,rgb(" & Img (K mod 256) & "," & Img (K / 256 mod 256)
                 & ",7),currentcolor " & Img (K mod 97) & "%);color:rgb(1,2,"
                 & Img (K mod 256) & ");width:calc(" & Img (K) & "% - "
                 & Img (K mod 50) & "px);grid-row-start:" & Img (600_000_000 + K)
                 & ";grid-column-end:span " & Img (600_000_000 + K) & "}"
                 & ".s" & Img (K) & "{fill:rgb(" & Img (K mod 256) & ",9,"
                 & Img (K / 256 mod 256) & ");stroke:url(#p" & Img (K)
                 & ") rgb(3,4,5);stroke-dasharray:" & Img (K) & "px 2px 1px}");
         Append (B, "<div class=""g" & Img (K) & """>g</div><svg width=""4"" height=""4"">"
                 & "<rect class=""s" & Img (K) & """ width=""4"" height=""4""/></svg>");
      end loop;
      return To_String (S) & "</style><body style=""display:grid"">" & To_String (B)
        & "</body>";
   end Hostile;

   --  A document whose canvas is a gradient of angle Angle.
   function Canvas (Angle : Natural; Red : Natural := 10) return String is
     ("<html style=""background-image:linear-gradient(" & Img (Angle) & "deg,rgb("
      & Img (Red) & ",20,30),rgb(1,2,3))""><p id=p>x</p>");

   --  The first item a gradient paints, and its gradient: null when none.
   function Canvas_Gradient
     (V : HV.Html_View_Handle; It : out Adi.Widget.Item)
      return access constant Linear_Gradient_Value
   is
   begin
      for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
         It := Adi.Widget.Get_Item (HV."+" (V), K);
         if It.Has_Style_Override
           and then Adi.Resolved_Styles.Ref (It.Style_Override).Background_Image.Kind
                      = Linear_Gradient_Image
         then
            return Gradient_Of
              (Adi.Resolved_Styles.Ref (It.Style_Override).Background_Image.Gradient);
         end if;
      end loop;
      return null;
   end Canvas_Gradient;

   --  The gradient S's background names, or null: none, or of a document
   --  gone, or no gradient at all.
   function Grad (S : Resolved_Style) return access constant Linear_Gradient_Value is
     (if S.Background_Image.Kind = Linear_Gradient_Image
      then Gradient_Of (S.Background_Image.Gradient) else null);

   function Red_Blue (S : Resolved_Style) return Boolean is
     (Grad (S) /= null and then Grad (S).Stop_Count = 2
      and then Grad (S).Stops (1).Color = C (Red) and then Grad (S).Stops (2).Color = C (Blue));

   --  What Adi.Resolved_Styles holds allocated for regions, as its own
   --  allocations and frees count it, and whether it is back at Mark.
   type Region_Mark is record
      Regions, Bytes : Natural;
   end record;

   function Mark return Region_Mark is
     ((RT.Allocated_Regions, RT.Allocated_Region_Bytes));

   function Freed_To (M : Region_Mark) return Boolean is (Mark = M);

   function Image (M : Region_Mark) return String is
     (M.Regions'Image & M.Bytes'Image);

   ---------------------------------------------------------------------

   --  Tag defaults are made the first time a document asks, inside its
   --  scope; they are kept for every document and must be global. First
   --  in the process, so that they are made here.
   type Tag_List is array (Positive range <>) of Unbounded_String;

   procedure Test_Tag_Defaults is
      V     : constant HV.Html_View_Handle := HV.Create_Handle;
      Fresh : constant HV.Html_View_Handle := HV.Create_Handle;
      Tags  : constant String :=
        "<h1>h</h1><p><b>b</b><i>i</i><code>c</code></p><ul><li>l</li></ul>"
        & "<table><tr><td>t</td></tr></table><svg width=9 height=9><rect width=9 height=9/>"
        & "</svg><pre>p</pre><blockquote>q</blockquote><a href=x>a</a>";
   begin
      Section ("tag defaults are global, made inside a document's scope");
      --  Under stage-2 routing, where every kind a scope sees goes to its
      --  arena: the defaults, made here for the first time in the
      --  process, would go too but for their Global_Values scope.
      VA.Set_Uncapped_Local (True);
      Load (V, "<style>p{width:calc(50% - 3px)}</style>" & Tags);
      VA.Set_Uncapped_Local (False);
      Assert (HVT.Open_Arena (V) /= VA.Global, "the document has an arena");
      for Tag of Tag_List'
                 [To_Unbounded_String ("html"), To_Unbounded_String ("body"),
                  To_Unbounded_String ("h1"), To_Unbounded_String ("b"),
                  To_Unbounded_String ("ul"), To_Unbounded_String ("li"),
                  To_Unbounded_String ("table"), To_Unbounded_String ("td"),
                  To_Unbounded_String ("svg"), To_Unbounded_String ("rect"),
                  To_Unbounded_String ("pre"), To_Unbounded_String ("a")]
      loop
         Assert (not HVT.Tag_Default_Names_Arena (To_String (Tag)),
                 To_String (Tag) & "'s defaults name no arena");
      end loop;
      Load (V, "<p>between</p>");
      Load (V, Tags);
      Load (Fresh, Tags);
      Assert (HVT.Document_Tree (V) = HVT.Document_Tree (Fresh)
              and then Adi.Widget.Item_Count (HV."+" (V))
                         = Adi.Widget.Item_Count (HV."+" (Fresh)),
              "after the first document is released, a second lays out as in a "
              & "fresh view");
      for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
         if Adi.Widget.Get_Item (HV."+" (V), K).Geometry
              /= Adi.Widget.Get_Item (HV."+" (Fresh), K).Geometry
         then
            Assert (False, "item" & K'Image & " lies where a fresh view lays it");
         end if;
      end loop;
   end Test_Tag_Defaults;

   --  The view's own part styles, resolved the first time inside the
   --  document's work (a sheet's media queries read the main part,
   --  layout the text part), are the application's: a gradient they take
   --  to their currentcolor is global, and reads right after the
   --  document goes, for the view and for a widget sharing the style.
   procedure Test_Own_Styles is
      V     : constant HV.Html_View_Handle := HV.Create_Handle;
      Twin  : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("twin");
      Stops : Gradient_Stop_Array;

      function Own (W : Adi.Widget.Widget_Handle; P : Adi.Widget.Part_Kind)
        return Resolved_Style is
        (Adi.Resolved_Styles.Ref (Adi.Widget.Get_Resolved_Part_Handle (W, P)).all);

      function Right (S : Resolved_Style) return Boolean is
        (Grad (S) /= null and then VA.Arena_Of (S.Background_Image.Gradient) = VA.Global
         and then Grad (S).Angle = 77.0
         and then Grad (S).Stops (1).Color = RGB (201, 7, 9));
   begin
      Section ("the view's own styles, resolved inside a document's work, are global");
      Stops (1) := Gradient_Stop_Auto (C (Current_Color));
      Stops (2) := Gradient_Stop_Auto (RGB (1, 99, 2));
      declare
         Style : constant Widget_Style :=
           From (Style_Rules'(Color            => Set (RGB (201, 7, 9)),
                              Background_Image => Set_Bg_Image (Linear_Gradient (77.0, Stops, 2)),
                              others           => <>)).Build;
      begin
         Adi.Widget.Set_Part_Style (HV."+" (V), Adi.Widget.Main_Part, Style);
         Adi.Widget.Set_Part_Style (HV."+" (V), Adi.Widget.Text_Part, Style);
         Adi.Widget.Set_Part_Style (Adi.Widget.Label."+" (Twin), Adi.Widget.Main_Part, Style);
      end;
      Load (V, "<p>own</p>");
      Assert (Right (Own (HV."+" (V), Adi.Widget.Main_Part)),
              "the main part's gradient, taken to its colour, is global");
      Assert (Right (Own (HV."+" (V), Adi.Widget.Text_Part)), "and the text part's");
      Load (V, "<p>next</p>");
      Load (V, "<p>third</p>");
      Assert (Right (Own (HV."+" (V), Adi.Widget.Main_Part))
              and then Right (Own (HV."+" (V), Adi.Widget.Text_Part)),
              "and reads right after the documents go");
      Assert (Right (Own (Adi.Widget.Label."+" (Twin), Adi.Widget.Main_Part)),
              "as it does for a widget sharing the style");
   end Test_Own_Styles;

   procedure Test_Navigations is
      V        : constant HV.Html_View_Handle := HV.Create_Handle;
      Start    : constant Capped_Counts := Take;
      Live     : constant Natural := VA.Live_Arenas;
      Resolved : constant Natural := RS.Entry_Count;
      Regions  : constant Natural := RT.All_Region_Entries;
      Gen      : constant Natural := RS.Generation;
      Before   : constant Region_Mark := Mark;
   begin
      Section ("navigating between distinct hostile documents leaves the capped stores");
      for K in 0 .. 59 loop
         Load (V, Hostile (K * 25, 25));
         Assert (VA.Live_Arenas = Live + 1, "one arena at a time" & K'Image);
         Assert (RS.Entry_Count = Resolved, "and the resolved store as it was" & K'Image);
      end loop;
      Assert (RT.All_Region_Entries > Regions
              and then HV.Statistics (V).Resolved_Entries = RT.All_Region_Entries - Regions,
              "the document's resolved styles are its region's:"
              & HV.Statistics (V).Resolved_Entries'Image);
      HV.Clear (V);
      Show (V);
      Assert (Take = Start, "every capped global store as it was:" & ASCII.LF
              & Image (Start) & ASCII.LF & Image (Take));
      Assert (VA.Live_Arenas = Live, "the cleared view holds no arena");
      Assert (RS.Entry_Count = Resolved and then RS.Generation = Gen
              and then RT.All_Region_Entries = Regions,
              "nor any resolved style, and the store never cleared");
      Assert (Freed_To (Before), "every document's region is freed:" & Image (Before)
              & " /" & Image (Mark));
   end Test_Navigations;

   procedure Test_Release is
      V    : constant HV.Html_View_Handle := HV.Create_Handle;
      Live : constant Natural := VA.Live_Arenas;
      A    : VA.Arena;
   begin
      Section ("a document's arena goes with it");
      Load (V, Hostile (5000, 3));
      A := HVT.Open_Arena (V);
      Assert (VA.Is_Open (A) and then VA.Live_Arenas = Live + 1
              and then VA.Value_Count (A) > 0,
              "a document with values opens an arena and fills it");
      Load (V, Hostile (5100, 3));
      Assert (not VA.Is_Open (A) and then VA.Live_Arenas = Live + 1,
              "Set_HTML releases the old one (Replace)");
      A := HVT.Open_Arena (V);
      HV.Clear (V);
      Assert (not VA.Is_Open (A) and then VA.Live_Arenas = Live, "Clear releases it");
      Load (V, "");
      Assert (VA.Live_Arenas = Live, "an empty document opens none");
   end Test_Release;

   procedure Test_Budget is
      Filler  : constant HV.Html_View_Handle := HV.Create_Handle;
      Reader  : constant HV.Html_View_Handle := HV.Create_Handle;
      Start   : constant Capped_Counts := Take;
      Sheet   : Unbounded_String;
      Found   : Boolean;
      Stops   : Gradient_Stop_Array;
      --  Past the budget whatever the entry: each is charged its value
      --  and 150 bytes.
      Count   : constant := 30_000;
   begin
      Section ("a document filling its budget is refused alone");
      Append (Sheet, "<style>.x{background-image:linear-gradient(red,blue)}");
      for K in 1 .. Count loop
         Append (Sheet, ".g" & Img (K) & "{background-image:linear-gradient(rgb("
                 & Img (K mod 256) & "," & Img (K / 256 mod 256) & ",9),red)}");
      end loop;
      --  Past the budget, each naming a gradient not held: a rule of its
      --  own; one after an earlier declaration of the property in its
      --  rule; a shorthand; an !important one; one through var(); and a
      --  feature query.
      Append (Sheet, "#t.x{background-image:linear-gradient(rgb(9,9,250),rgb(1,250,1))}"
              & "#u{background-image:linear-gradient(red,blue);color:rgb(1,2,3);"
              & "background-image:linear-gradient(rgb(9,9,251),rgb(1,250,2))}"
              & "#v{background-color:rgb(4,4,4)}"
              & "#v{background:linear-gradient(rgb(9,9,252),rgb(1,250,3)) rgb(5,5,5)}"
              & "#w{background-image:linear-gradient(red,blue)}"
              & "#w{background-image:linear-gradient(rgb(9,9,253),rgb(1,250,4)) !important}"
              & "#y{--g:linear-gradient(rgb(9,9,254),rgb(1,250,5));"
              & "background-image:linear-gradient(red,blue);background-image:var(--g)}"
              & "@supports (background-image:linear-gradient(rgb(3,1,4),rgb(1,5,9)))"
              & "{#s{width:7px}}"
              & "</style><p id=t class=x>t</p><p id=u>u</p><p id=v>v</p><p id=w>w</p>"
              & "<p id=y>y</p><p id=s>s</p>");
      Load (Filler, To_String (Sheet));
      declare
         A : constant VA.Arena := HVT.Open_Arena (Filler);
         S : constant Resolved_Style := HVT.Element_Style (Filler, "t", Found);
         G : constant access constant Linear_Gradient_Value := Grad (S);
         Found_U, Found_V, Found_W, Found_Y, Found_S : Boolean;
         U  : constant Resolved_Style := HVT.Element_Style (Filler, "u", Found_U);
         V  : constant Resolved_Style := HVT.Element_Style (Filler, "v", Found_V);
         W  : constant Resolved_Style := HVT.Element_Style (Filler, "w", Found_W);
         Y  : constant Resolved_Style := HVT.Element_Style (Filler, "y", Found_Y);
         Sq : constant Resolved_Style := HVT.Element_Style (Filler, "s", Found_S);
      begin
         Assert (VA.Refused (A) > 0, "the document's arena refuses past its budget:"
                 & VA.Refused (A)'Image);
         Assert (HV.Statistics (Filler).Values_Refused = VA.Refused (A)
                 and then HV.Statistics (Filler).Value_Bytes = VA.Value_Bytes (A),
                 "Statistics reports them and what the values are charged");
         Assert (Found and then G /= null and then G.Stops (1).Color = C (Red)
                 and then G.Stops (2).Color = C (Blue),
                 "a declaration naming a refused value is dropped: the element keeps "
                 & "the gradient of the rule before it");
         Assert (Found_U and then Red_Blue (U) and then U.Color = RGB (1, 2, 3),
                 "the rule's earlier declarations stand");
         Assert (Found_V and then V.Background_Image.Kind = No_Image
                 and then V.Background_Color = RGB (4, 4, 4),
                 "a shorthand naming one is dropped whole");
         Assert (Found_W and then Red_Blue (W), "so is an !important one");
         Assert (Found_Y and then Red_Blue (Y), "and one through var()");
         Assert (Found_S and then Sq.Width.Kind = Fixed and then Sq.Width.Size = Px (7),
                 "a feature query does not depend on the budget");
         --  A refused gradient reads as none while its declaration is
         --  read: a background of none, global as `background-image:
         --  none` is, held once for the process.
         Assert ((Take with delta Backgrounds => Start.Backgrounds) = Start
                 and then Take.Backgrounds <= Start.Backgrounds + 1,
                 "the global stores take none of it:" & Image (Start)
                 & " /" & Image (Take));
      end;

      Load (Reader, "<p id=n style=""background-image:linear-gradient(rgb(9,8,7),"
                    & "rgb(1,2,251));stroke-dasharray:3 7777;width:calc(50% - 7.5px)"">n</p>");
      declare
         S : constant Resolved_Style := HVT.Element_Style (Reader, "n", Found);
      begin
         Assert (Found and then Grad (S) /= null
                 and then S.Stroke_Dasharray /= No_Dashes and then S.Width.Kind = Fixed,
                 "a second view keeps interning while the first is full");
         Assert (VA.Refused (HVT.Open_Arena (Reader)) = 0, "and refuses nothing");
      end;

      Stops (1) := Gradient_Stop_Auto (RGB (3, 250, 4));
      Stops (2) := Gradient_Stop_Auto (RGB (250, 3, 4));
      declare
         B : constant Background_Image_Value := Linear_Gradient (12.0, Stops, 2);
      begin
         Assert (B.Kind = Linear_Gradient_Image and then VA.Arena_Of (B.Gradient) = VA.Global
                 and then Interned_Gradients = Start.Gradients + 1,
                 "and so does the application, in the global stores");
      end;
      HV.Clear (Filler);
   end Test_Budget;

   --  Past its budget a document's refused declarations cost work
   --  linear in its declarations: counted as reads, not timed.
   procedure Test_Refusal_Work is
      use type Adi.CSS_Parser.Testing.Count;
      V : constant HV.Html_View_Handle := HV.Create_Handle;

      --  Enough gradients to fill the budget, then Rules. The documents
      --  are megabytes: built on the heap, never concatenated as Strings.
      function Full (Rules : Unbounded_String) return Unbounded_String is
         S : Unbounded_String := To_Unbounded_String ("<style>");
      begin
         for K in 1 .. 30_000 loop
            Append (S, ".f" & Img (K) & "{background-image:linear-gradient(rgb("
                    & Img (K mod 256) & "," & Img (K / 256 mod 256) & ",3),red)}");
         end loop;
         Append (S, Rules);
         Append (S, "</style><p id=q class=r>q</p>");
         return S;
      end Full;

      --  One rule of N pairs, an accepted colour and a new gradient.
      function One_Rule (N : Positive) return Unbounded_String is
         S : Unbounded_String := To_Unbounded_String ("#q{");
      begin
         for K in 1 .. N loop
            Append (S, "color:rgb(" & Img (K mod 256) & ",1,2);background-image:"
                    & "linear-gradient(rgb(" & Img (K mod 256) & "," & Img (K / 256)
                    & ",77),blue);");
         end loop;
         Append (S, "}");
         return S;
      end One_Rule;

      --  N rules, each with one new gradient.
      function Many_Rules (N : Positive) return Unbounded_String is
         S : Unbounded_String;
      begin
         for K in 1 .. N loop
            Append (S, ".r{color:red;background-image:linear-gradient(rgb("
                    & Img (K mod 256) & "," & Img (K / 256) & ",88),blue)}");
         end loop;
         return S;
      end Many_Rules;

      function Reads (Source : Unbounded_String) return Natural is
         Before : constant Adi.CSS_Parser.Testing.Count :=
           Adi.CSS_Parser.Testing.Declaration_Reads;
      begin
         Load (V, To_String (Source));
         return Natural (Adi.CSS_Parser.Testing.Declaration_Reads - Before);
      end Reads;

      N : constant := 400;
      One_N, One_2N, Many_N, Many_2N : Natural;
   begin
      Section ("refused declarations cost work linear in a rule's declarations");
      --  The reads are counted in a development build alone.
      if not Adi.Build_Profile.Is_Development then
         return;
      end if;
      One_N  := Reads (Full (One_Rule (N)));
      One_2N := Reads (Full (One_Rule (2 * N)));
      Assert (One_2N - One_N <= 2 * (2 * N),
              "a rule twice as long, its gradients refused, reads at most twice its "
              & "added declarations more:" & One_N'Image & One_2N'Image);
      Many_N  := Reads (Full (Many_Rules (N)));
      Many_2N := Reads (Full (Many_Rules (2 * N)));
      Assert (Many_2N - Many_N <= 2 * (2 * N),
              "and twice the rules, one refusal each:" & Many_N'Image & Many_2N'Image);
      HV.Clear (V);
   end Test_Refusal_Work;

   procedure Test_Same_Index is
      One, Two : constant HV.Html_View_Handle := HV.Create_Handle;
      It1, It2 : Adi.Widget.Item;
   begin
      Section ("two views hold the same local index for different values");
      Load (One, Canvas (11));
      Load (Two, Canvas (22));
      declare
         G1 : constant access constant Linear_Gradient_Value := Canvas_Gradient (One, It1);
         G2 : constant access constant Linear_Gradient_Value := Canvas_Gradient (Two, It2);
      begin
         Assert (G1 /= null and then G2 /= null, "both canvases are gradients");
         if G1 = null or else G2 = null then
            return;
         end if;
         declare
            H1 : constant Gradient_Id :=
              Adi.Resolved_Styles.Ref (It1.Style_Override).Background_Image.Gradient;
            H2 : constant Gradient_Id :=
              Adi.Resolved_Styles.Ref (It2.Style_Override).Background_Image.Gradient;
         begin
            Assert (VA.Gradient_Index (H1) = VA.Gradient_Index (H2)
                    and then VA.Arena_Of (H1) /= VA.Arena_Of (H2),
                    "the same index in two arenas:" & VA.Gradient_Index (H1)'Image);
            Assert (G1.Angle = 11.0 and then G2.Angle = 22.0, "each reads its own value");
         end;
      end;
   end Test_Same_Index;

   procedure Test_Stale is
      V  : constant HV.Html_View_Handle := HV.Create_Handle;
      It : Adi.Widget.Item;
   begin
      Section ("what a navigated-away document left reads as the default style");
      Load (V, Canvas (33));
      Assert (Canvas_Gradient (V, It) /= null, "the canvas is a gradient");
      Load (V, "<p>next</p>");
      Assert (not RS.Is_Held (It.Style_Override)
              and then RS.Ref (It.Style_Override).all = Resolved_Style'(others => <>),
              "a kept item's style reads as the default style");
      Assert (Canvas_Gradient (V, It) = null, "the view's items name none of it");
   end Test_Stale;

   --  More navigations than there are arena numbers: the view's numbers
   --  come round, and what it shows is each time the document it holds.
   procedure Test_Reuse is
      V      : constant HV.Html_View_Handle := HV.Create_Handle;
      It     : Adi.Widget.Item;
      Kept   : Adi.Widget.Item;
      Wrong  : Natural := 0;
      Misread : Natural := 0;
      First  : VA.Arena;
      Reused : Boolean := False;
      Before : constant Region_Mark := Mark;
   begin
      Section ("arena numbers reused over 1,100 navigations");
      for K in 1 .. 1_100 loop
         Load (V, Canvas (K mod 360, K mod 256));
         if K = 1 then
            First := HVT.Open_Arena (V);
            Assert (Canvas_Gradient (V, Kept) /= null, "the first canvas is kept");
         elsif HVT.Open_Arena (V) = First then
            Reused := True;
         end if;
         if K > 1 and then RS.Ref (Kept.Style_Override).all /= Resolved_Style'(others => <>) then
            Misread := Misread + 1;
         end if;
         declare
            G : constant access constant Linear_Gradient_Value := Canvas_Gradient (V, It);
         begin
            if G = null or else G.Angle /= Float (K mod 360)
              or else G.Stops (1).Color /= RGB (K mod 256, 20, 30)
            then
               Wrong := Wrong + 1;
            end if;
         end;
      end loop;
      Assert (Reused, "the first number is taken again");
      Assert (Wrong = 0, "every navigation shows its own document:" & Wrong'Image);
      Assert (Misread = 0 and then not RS.Is_Held (Kept.Style_Override),
              "an item kept from the first reads the default style after each, never a "
              & "later document's:" & Misread'Image);
      Assert (RT.Allocated_Regions = Before.Regions + 1,
              "one region at a time is allocated");
      HV.Clear (V);
      Assert (Freed_To (Before), "cleared, every one of them is freed:" & Image (Before)
              & " /" & Image (Mark));
   end Test_Reuse;

   ---------------------------------------------------------------------
   --  Resolved styles in the document's region
   ---------------------------------------------------------------------

   --  Count paragraphs from Seed, each its own colour and background.
   function Colours (Seed, Count : Natural) return Unbounded_String is
      S : Unbounded_String := To_Unbounded_String ("<!DOCTYPE html><body>");
   begin
      for K in Seed .. Seed + Count - 1 loop
         Append (S, "<p style=""color:rgb(" & Img (K mod 256) & "," & Img (K / 256 mod 256)
                 & ",7);background-color:rgb(1," & Img (K mod 256) & ","
                 & Img (K / 256 mod 256) & ")"">p</p>");
      end loop;
      Append (S, "</body>");
      return S;
   end Colours;

   --  The items of V naming a style of their own: how many, and how many
   --  of them read their style from the region of V's document.
   procedure Own_Items (V : HV.Html_View_Handle; Count, In_Region : out Natural) is
      A : constant VA.Arena := HVT.Open_Arena (V);
   begin
      Count := 0;
      In_Region := 0;
      for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
         declare
            H : constant RS.Resolved_Handle := Adi.Widget.Get_Item (HV."+" (V), K).Style_Override;
         begin
            if Adi.Widget.Get_Item (HV."+" (V), K).Has_Style_Override and then H /= RS.Default_Handle then
               Count := Count + 1;
               if RT.Index_Of (H) >= 2 ** 30
                 and then (RT.Index_Of (H) - 2 ** 30) / 2 ** 20 = Natural (A)
                 and then RS.Is_Held (H)
               then
                  In_Region := In_Region + 1;
               end if;
            end if;
         end;
      end loop;
   end Own_Items;

   --  Past the store's cap a document of more distinct styles than the
   --  cap no longer makes every frame clear the store and lay the
   --  document out again: its styles are its region's.
   procedure Test_No_Frame_Loop is
      Box   : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      B     : constant Adi.Widget.Widget_Handle := Adi.Widget.Box."+" (Box);
      Mark  : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("m");
      V     : constant HV.Html_View_Handle := HV.Create_Handle;
      Cap   : constant := 64;
      Gen   : Natural;
      Count, In_Region : Natural;
   begin
      Section ("a document past the store's cap: no clear and no layout each frame");
      if not RT.Cap_Lowers then
         Put_Line ("  skipped: the store's cap is lowered in development builds alone");
         return;
      end if;
      Adi.Widget.Add_Child (B, Adi.Widget.Label."+" (Mark));
      Adi.Widget.Add_Child (B, HV."+" (V));
      Adi.Widget.Set_Geometry (B, (0.0, 0.0, 1024.0, 768.0));
      Adi.Widget.Set_Geometry (HV."+" (V), (0.0, 0.0, 1024.0, 700.0));
      Adi.Widget.Set_Geometry (Adi.Widget.Label."+" (Mark), (0.0, 700.0, 100.0, 20.0));
      RT.Set_Entry_Cap (Cap);
      HV.Set_HTML (V, To_String (Colours (0, 200)));
      --  The first frames clear what earlier tests left in the store.
      Adi.Widget.Update (B);
      Adi.Widget.Update (B);
      Gen := RS.Generation;
      Assert (HV.Statistics (V).Layouts = 1, "the document is laid out once:"
              & HV.Statistics (V).Layouts'Image);
      for Frame in 1 .. 10 loop
         Adi.Widget.Mark_Render_Dirty (Adi.Widget.Label."+" (Mark));
         Adi.Widget.Update (B);
      end loop;
      Assert (RS.Generation = Gen, "ten frames, something dirty in each, clear nothing");
      Assert (HV.Statistics (V).Layouts = 1, "and lay the document out no more:"
              & HV.Statistics (V).Layouts'Image);
      Assert (RS.Entry_Count < Cap, "the store holds the application's styles alone:"
              & RS.Entry_Count'Image);
      Own_Items (V, Count, In_Region);
      Assert (Count > 0 and then In_Region = Count
              and then HV.Statistics (V).Resolved_Entries >= 200,
              "the document's styles are its region's:" & Count'Image & In_Region'Image
              & HV.Statistics (V).Resolved_Entries'Image);
      RT.Set_Entry_Cap (RT.Default_Entry_Cap);
      HV.Clear (V);
   end Test_No_Frame_Loop;

   --  A view destroyed with a document of thousands of distinct styles
   --  gives them all back: the store holds what it held before.
   procedure Test_Destroyed_View is
      Held    : constant Natural := RS.Entry_Count;
      Bytes   : constant Natural := RS.Entry_Bytes;
      Regions : constant Natural := RT.All_Region_Entries;
      Region_Bytes : constant Natural := RT.All_Region_Bytes;
      Before  : constant Region_Mark := Mark;
   begin
      Section ("a view destroyed gives its document's resolved styles back");
      declare
         V : constant HV.Html_View_Handle := HV.Create_Handle;
         W : Adi.Widget.Widget_Handle := HV."+" (V);
      begin
         Load (V, To_String (Colours (1_000, 3_000)));
         Assert (HV.Statistics (V).Resolved_Entries >= 3_000
                 and then RT.All_Region_Entries = Regions + HV.Statistics (V).Resolved_Entries
                 and then RT.All_Region_Bytes = Region_Bytes + HV.Statistics (V).Resolved_Bytes,
                 "the document's region holds its styles:"
                 & HV.Statistics (V).Resolved_Entries'Image);
         Assert (RS.Entry_Count = Held, "and the store none of them");
         Adi.Widget.Destroy (W);
      end;
      Assert (RS.Entry_Count = Held and then RS.Entry_Bytes = Bytes,
              "destroyed, the store holds what it held:" & RS.Entry_Bytes'Image & Bytes'Image);
      Assert (RT.All_Region_Entries = Regions and then RT.All_Region_Bytes = Region_Bytes,
              "and the region is gone");
      Assert (Freed_To (Before), "freed with its blocks:" & Image (Before) & " /" & Image (Mark));
   end Test_Destroyed_View;

   --  Two views: each document's styles in its own region, and one
   --  document filling its budget with them refuses its own alone.
   procedure Test_Two_Regions is
      Big   : constant HV.Html_View_Handle := HV.Create_Handle;
      Small : constant HV.Html_View_Handle := HV.Create_Handle;
      Twin  : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("t");
      Count, In_Region : Natural;
      Held  : Natural;
      Before : constant Region_Mark := Mark;
   begin
      Section ("two views, one of them at its budget");
      Load (Small, To_String (Colours (50_000, 40)));
      Own_Items (Small, Count, In_Region);
      Assert (Count >= 40 and then In_Region = Count, "a view's items read its region");
      Held := RS.Entry_Count;
      --  Two styles a paragraph, each charged about a kilobyte: past the
      --  16 MiB budget.
      Load (Big, To_String (Colours (60_000, 10_000)));
      Assert (HV.Statistics (Big).Values_Refused > 0
              and then HV.Statistics (Big).Value_Bytes <= VA.Max_Arena_Bytes,
              "the document filling its budget is refused past it:"
              & HV.Statistics (Big).Values_Refused'Image
              & HV.Statistics (Big).Resolved_Entries'Image);
      Own_Items (Big, Count, In_Region);
      Assert (In_Region > 0 and then In_Region < 20_000,
              "its items read its region up to the budget:" & In_Region'Image);
      Assert (RS.Entry_Count = Held, "the store takes none of its styles");
      Show (Small, 500.0);
      Own_Items (Small, Count, In_Region);
      Assert (Count >= 40 and then In_Region = Count
              and then HV.Statistics (Small).Values_Refused = 0,
              "the other view lays out again into its own region, refusing nothing");
      Adi.Widget.Set_Part_Style
        (Adi.Widget.Label."+" (Twin), Adi.Widget.Main_Part,
         From (Style_Rules'(Color => Set (RGB (91, 92, 93)), others => <>)).Build);
      Assert (RS.Ref (Adi.Widget.Get_Resolved_Part_Handle
                        (Adi.Widget.Label."+" (Twin), Adi.Widget.Main_Part)).Color
                = RGB (91, 92, 93),
              "and the application's styles resolve in the store");
      HV.Clear (Big);
      HV.Clear (Small);
      Assert (Freed_To (Before), "cleared, both regions are freed, the full one too:"
              & Image (Before) & " /" & Image (Mark));
   end Test_Two_Regions;

   --  With every arena number taken a document has no arena, and its
   --  styles go to the store, as everything else of it goes global.
   procedure Test_Numbers_Taken is
      V     : constant HV.Html_View_Handle := HV.Create_Handle;
      Taken : array (1 .. VA.Max_Live_Arenas) of VA.Arena := [others => VA.Global];
      Held  : constant Natural := RS.Entry_Count;
      Count, In_Region : Natural;
      Right : Boolean := True;
   begin
      Section ("every arena number taken: a document's styles go to the store");
      for T of Taken loop
         T := VA.Open;
         exit when T = VA.Global;
      end loop;
      Load (V, To_String (Colours (70_000, 30)));
      Assert (HVT.Open_Arena (V) = VA.Global, "the document has no arena");
      Assert (HV.Statistics (V).Resolved_Entries = 0 and then RS.Entry_Count > Held,
              "its styles are the store's");
      Own_Items (V, Count, In_Region);
      for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (HV."+" (V), K);
         begin
            if It.Has_Style_Override and then not RS.Is_Held (It.Style_Override) then
               Right := False;
            end if;
         end;
      end loop;
      Assert (Count >= 30 and then In_Region = 0 and then Right,
              "and its items read them:" & Count'Image);
      for T of Taken loop
         VA.Release (T);
      end loop;
      HV.Clear (V);
   end Test_Numbers_Taken;

   --  The two development checks on the scope: a widget's style
   --  resolved inside a document's write scope, and a style naming an
   --  arena's value interned into the store outside it, each raise.
   procedure Test_Scope_Checks is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      Label : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("s");
      Local : Resolved_Style;
      Raised : Boolean;
      H     : RS.Resolved_Handle;
   begin
      Section ("the development checks on the write scope");
      if not Adi.Build_Profile.Is_Development then
         Put_Line ("  skipped: the scope checks are in development builds alone");
         VA.Release (A);
         return;
      end if;
      Adi.Widget.Set_Part_Style
        (Adi.Widget.Label."+" (Label), Adi.Widget.Main_Part,
         From (Style_Rules'(Color => Set (RGB (31, 32, 33)), others => <>)).Build);

      Raised := False;
      VA.Enter (A, Saved);
      begin
         H := Adi.Widget.Get_Resolved_Part_Handle
           (Adi.Widget.Label."+" (Label), Adi.Widget.Main_Part);
      exception
         when Program_Error =>
            Raised := True;
      end;
      VA.Leave (Saved);
      Assert (Raised, "a widget's style resolved inside a document's scope raises");
      Assert (RS.Ref (Adi.Widget.Get_Resolved_Part_Handle
                        (Adi.Widget.Label."+" (Label), Adi.Widget.Main_Part)).Color
                = RGB (31, 32, 33),
              "and resolves outside it");

      Local := VA.Resolve (VA.Declaration_Slots ("width", "calc(50% - 3px)", A), A);
      Assert (VA.Arena_Of (Local.Width.Size) = A, "a style naming the arena's calc()");
      Raised := False;
      begin
         H := RS.Intern (Local);
      exception
         when Program_Error =>
            Raised := True;
      end;
      Assert (Raised, "the store refuses it outside the arena's scope");
      VA.Enter (A, Saved);
      H := RS.Intern (Local);
      VA.Leave (Saved);
      Assert (RS.Is_Held (H) and then RT.Index_Of (H) >= 2 ** 30,
              "inside it, it goes to the arena's region");
      VA.Release (A);
   end Test_Scope_Checks;

   --  An application callback runs outside the document's scope.
   Called    : Natural := 0;
   Made      : Background_Image_Value;
   Fetched   : Background_Image_Value;
   Made_Text : Unbounded_String;

   function Make_Gradient (Angle : Float) return Background_Image_Value is
      Stops : Gradient_Stop_Array;
   begin
      Stops (1) := Gradient_Stop_Auto (RGB (77, 78, 79));
      Stops (2) := Gradient_Stop_Auto (RGB (79, 78, 77));
      return Linear_Gradient (Angle, Stops, 2);
   end Make_Gradient;

   function On_Asset
     (H : HV.Html_View_Handle; URI : String) return Adi.Image.Image_Handle
   is
      pragma Unreferenced (H, URI);
   begin
      Called := Called + 1;
      Made := Make_Gradient (Float (Called));
      return Adi.Image.Null_Image_Handle;
   end On_Asset;

   function On_Resource (H : HV.Html_View_Handle; URI : String) return String is
      pragma Unreferenced (H);
   begin
      Made_Text := To_Unbounded_String (URI);
      Fetched := Make_Gradient (200.0);
      return "p{color:red}";
   end On_Resource;

   procedure Test_Callbacks is
      V : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      Section ("application callbacks run outside any scope");
      HV.Set_On_Load_Asset (V, On_Asset'Unrestricted_Access);
      HV.Set_On_Load_Resource (V, On_Resource'Unrestricted_Access);
      Load (V, "<link rel=stylesheet href=s.css><style>p{width:calc(40% - 1px)}</style>"
               & "<p>p</p><img src=a.png>");
      Assert (Length (Made_Text) > 0 and then Fetched.Kind = Linear_Gradient_Image
              and then VA.Arena_Of (Fetched.Gradient) = VA.Global,
              "a gradient made in the resource callback is global");
      Assert (Called > 0 and then Made.Kind = Linear_Gradient_Image
              and then VA.Arena_Of (Made.Gradient) = VA.Global,
              "a gradient made in the asset callback is global");
      Assert (VA.Target = VA.Global, "the scope is global after the view's work");
   end Test_Callbacks;

begin
   Start_Suite ("Document Values Test");
   Test_Tag_Defaults;
   Test_Own_Styles;
   Test_Navigations;
   Test_Release;
   Test_Same_Index;
   Test_Stale;
   Test_Reuse;
   Test_Callbacks;
   Test_No_Frame_Loop;
   Test_Destroyed_View;
   Test_Two_Regions;
   Test_Numbers_Taken;
   Test_Scope_Checks;
   Test_Budget;
   Test_Refusal_Work;
   Finish;
end Document_Values_Test;
