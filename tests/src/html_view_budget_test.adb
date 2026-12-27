pragma Ada_2022;

with Ada.Calendar;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.Core;
with Adi.CSS_Styles;
with Adi.Dispatch;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  Adi.Widget.Html_View's work budget (Document_Work_Factor): hostile
--  shapes pass it and fail whole, alike; heavy but bounded matching
--  styles every element within it; budgets around a pass's work
--  complete or fail it past the budget; each pass has the budget
--  afresh; ordinary pages take a sliver of it, the same each time.
procedure Html_View_Budget_Test is

   use type Adi.Widget.Html_View.Html_View_Handle;

   package HVT renames Adi.Widget.Html_View.Testing;

   type Width_List is array (Positive range <>) of Adi.Core.Pixel_Type;

   --  The failure a pass past its budget raises.
   Exhausted_Name : constant String := "ADI.WIDGET.HTML_VIEW.WORK_EXHAUSTED";

   --  No single charge the shapes below make weighs this much: a pass
   --  passes its budget by less.
   Largest_Charge : constant := 2 ** 16;

   --  The document shown in place of one that failed.
   Failed_Page : constant String := "<p>failed</p>";

   Reports : Natural := 0;

   procedure Count_Report
     (Self : Adi.Widget.Html_View.Html_View_Handle; Failure : Adi.Widget.Html_View.Failure_Report)
   is
      pragma Unreferenced (Self, Failure);
   begin
      Reports := Reports + 1;
   end Count_Report;

   --  Some item of the last layout of W shows Text.
   function Shows (W : Adi.Widget.Html_View.Html_View_Handle; Text : String) return Boolean is
   begin
      for I in 1 .. HVT.Document_Item_Count (W) loop
         if Index (HVT.Document_Item (W, I).Text_Content, Text) > 0 then
            return True;
         end if;
      end loop;
      return False;
   end Shows;

   procedure Kill (W : Adi.Widget.Html_View.Html_View_Handle) is
      H : Adi.Widget.Widget_Handle := +W;
   begin
      Adi.Widget.Destroy (H);
   end Kill;

   procedure Place (W : Adi.Widget.Html_View.Html_View_Handle; Width : Adi.Core.Pixel_Type := 600.0) is
   begin
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => Width, Height => 400.0));
   end Place;

   --  Hostile shapes, each past the work the budget gives its document:
   --  the pass raises Work_Exhausted once its work passes the budget, by
   --  less than one charge, the same work each time; the document fails
   --  as for any exception, at the stage the pass reads or lays it out,
   --  and is gone: the failure document shows, one report is emitted, the
   --  view lays the next document out. At the default budget each
   --  completes within it or fails so too.
   procedure Test_Exhaustion is
      use type Adi.Widget.Html_View.Failure_Stage;
      package HV renames Adi.Widget.Html_View;
      Lowered : constant Long_Long_Integer := 2 ** 20;

      function Work_Of (W : HV.Html_View_Handle; Stage : HV.Failure_Stage) return Long_Long_Integer is
        (if Stage = HV.Loading then HV.Statistics (W).Load_Work else HV.Statistics (W).Layout_Work);

      --  Page read and laid out by W: whether Work_Exhausted reached the
      --  caller, and the budget the document had once read, or, failing
      --  while read, Min_Document_Work (the shapes make fewer nodes than
      --  raise it).
      procedure Run (W : HV.Html_View_Handle; Page : String; Raised : out Boolean;
                     Budget : out Long_Long_Integer) is
      begin
         Raised := False;
         Budget := HV.Min_Document_Work;
         HV.Set_HTML (W, Page);
         Budget := HV.Statistics (W).Work_Budget;
         Place (W);
         Adi.Widget.Build_Items (+W);
      exception
         when HV.Work_Exhausted =>
            Raised := True;
      end Run;

      function Failed_With (W : HV.Html_View_Handle; Stage : HV.Failure_Stage) return Boolean is
        (HV.Last_Failure (W).Stage = Stage
         and then To_String (HV.Last_Failure (W).Name) = Exhausted_Name);

      --  Page fails at Stage under the lowered budget; at the default
      --  budget it fails too (Default 0), or completes, the work of that
      --  stage's pass from Default to an eighth above it.
      procedure Check
        (What : String; Page : Unbounded_String; Stage : HV.Failure_Stage; Default : Long_Long_Integer)
      is
         Works  : array (1 .. 2) of Long_Long_Integer := [others => 0];
         Raised : Boolean;
         Budget : Long_Long_Integer;
      begin
         --  Propagate, under the lowered budget, twice; then Contain. A
         --  development build alone lowers it.
         for K in 1 .. (if HVT.Counts_Work then Works'Last else 0) loop
            declare
               W : constant HV.Html_View_Handle := HV.Create_Handle;
            begin
               HV.Set_Failure_Policy (W, HV.Propagate);
               HVT.Set_Work_Budget (W, Lowered);
               Run (W, To_String (Page), Raised, Budget);
               Assert (Raised, What & ": Work_Exhausted reaches the caller");
               Assert (Failed_With (W, Stage), What & ": the failure is " & Stage'Image & ", "
                       & To_String (HV.Last_Failure (W).Name));
               Works (K) := Work_Of (W, Stage);
               Assert (Works (K) > Lowered and then Works (K) <= Lowered + Largest_Charge,
                       What & ": past the budget by less than a charge:" & Works (K)'Image);
               Kill (W);
            end;
         end loop;
         Assert (Works (1) = Works (2), What & ": the same work each time:" & Works (1)'Image & Works (2)'Image);

         if HVT.Counts_Work then
         declare
            W : constant HV.Html_View_Handle := HV.Create_Handle;
         begin
            HV.Set_Failure_Policy (W, HV.Contain);
            HVT.Set_Work_Budget (W, Lowered);
            HV.Set_Failure_HTML (W, Failed_Page);
            HV.Connect_Failure (W, Count_Report'Unrestricted_Access);
            Reports := 0;
            Run (W, To_String (Page), Raised, Budget);
            Assert (not Raised, What & ": contained");
            Adi.Dispatch.Drain;
            Assert (Reports = 1 and then Failed_With (W, Stage),
                    What & ": one report, the failure " & Stage'Image & ":" & Reports'Image);
            Assert (HV.Get_HTML (W) = Failed_Page and then Shows (W, "failed"),
                    What & ": the failure document shows");
            --  Laid out again, the failure document alone is.
            for Width of Width_List'[599.0, 600.0] loop
               Place (W, Width);
               Adi.Widget.Build_Items (+W);
            end loop;
            Adi.Dispatch.Drain;
            Assert (Reports = 1 and then Shows (W, "failed")
                      and then HV.Statistics (W).Layout_Work <= Lowered / 64,
                    What & ": the document that failed is gone, and charges nothing:"
                    & HV.Statistics (W).Layout_Work'Image);
            HV.Set_HTML (W, "<p>next</p>");
            Adi.Widget.Build_Items (+W);
            Assert (Shows (W, "next") and then HV.Last_Failure (W).Stage = HV.No_Failure,
                    What & ": the view lays the next document out");
            Kill (W);
         end;
         end if;

         --  At the default budget.
         declare
            W       : constant HV.Html_View_Handle := HV.Create_Handle;
            Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;
         begin
            HV.Set_Failure_Policy (W, HV.Propagate);
            Run (W, To_String (Page), Raised, Budget);
            Put_Line ("  " & What & ": " & (if Raised then "fails" else "completes")
                      & ", load" & HV.Statistics (W).Load_Work'Image & ", layout"
                      & HV.Statistics (W).Layout_Work'Image & " of" & Budget'Image & ","
                      & Duration'Image (Ada.Calendar."-" (Ada.Calendar.Clock, Started)) & " s");
            Assert (Budget >= HV.Min_Document_Work, What & ": the default budget at least");
            if Default = 0 then
               Assert (Raised and then Failed_With (W, HV.Last_Failure (W).Stage)
                         and then Work_Of (W, HV.Last_Failure (W).Stage) > Budget
                         and then Work_Of (W, HV.Last_Failure (W).Stage) <= Budget + Largest_Charge,
                       What & ": fails past the default budget by less than a charge");
            else
               Assert (not Raised and then HV.Statistics (W).Load_Work <= Budget
                         and then HV.Statistics (W).Layout_Work <= Budget
                         and then Work_Of (W, Stage) >= Default
                         and then Work_Of (W, Stage) <= Default + Default / 8,
                       What & ": completes within the default budget, its work from" & Default'Image
                       & " to an eighth above it:" & Work_Of (W, Stage)'Image);
            end if;
            Kill (W);
         end;
      end Check;

      Max_Depth : constant := HV.Max_Depth;
      Page      : Unbounded_String;
   begin
      Put_Line ("Test: work exhausted");
      --  Selector backtracking: a match over too few ancestors tries
      --  every way.
      Check ("a selector of 2,048 compounds against 500 elements 200 deep",
             "<style>b" & 2_047 * To_Unbounded_String (" *") & " { color: red }</style><b>"
             & 200 * To_Unbounded_String ("<i>") & 500 * To_Unbounded_String ("<p>x</p>"),
             HV.Laying_Out, Default => 0);
      --  Rules every element matches.
      Page := To_Unbounded_String ("<style>");
      Append (Page, 4_096 * To_Unbounded_String ("div { color: rgb(255, 0, 0) } "));
      Append (Page, "</style>");
      Append (Page, 400 * To_Unbounded_String ("<div>x</div>"));
      Check ("4,096 rules against 400 elements", Page, HV.Laying_Out, Default => 167_640_320);
      --  Floats with percentage margins, each holding a paragraph: every
      --  float is measured again inside each measurement around it, as
      --  its margin changes with the width it is measured in.
      Page := To_Unbounded_String ("<p>");
      Append (Page, (Max_Depth - 6) * ("<div style='float: left; margin-left: 2%'>" & 20 * "lorem ipsum "));
      Append (Page, "deepest");
      Append (Page, (Max_Depth - 6) * To_Unbounded_String ("</div>"));
      Append (Page, "</p><p>after</p>");
      Check ("floats nested" & Natural'Image (Max_Depth - 6) & " deep, each measured in those around it",
             Page, HV.Laying_Out, Default => 0);
      Check ("160 floats nested so, holding a word",
             "<p>" & 160 * To_Unbounded_String ("<div style='float: left; margin-left: 2%'>a ") & "deep"
             & 160 * To_Unbounded_String ("</div>") & "</p>",
             HV.Laying_Out, Default => 84_388_676);
      Check ("a run for each letter and each tab",
             "<pre>" & 1_000 * ("<b>" & 50 * ("a" & ASCII.HT) & "</b>") & "</pre>",
             HV.Laying_Out, Default => 17_922_560);
      --  Each layout mode nested past Max_Depth, each measuring the next.
      Check ("every layout mode nested past Max_Depth",
             "<p>" & 50 * To_Unbounded_String
               ("<div style='display: flex'>a <div style='display: grid'>a <div style='float: left'>a "
                & "<span style='display: inline-flex'>a <span style='display: inline-block'>a "
                & "<div style='display: flex; flex-direction: column'>a ")
             & "deepest" & 50 * To_Unbounded_String ("</div></span></span></div></div></div>") & "</p>",
             HV.Laying_Out, Default => 2_501_120);
      --  A flood of stray end tags, and of names left unopened past
      --  Max_Depth then stray end tags looked up among them.
      Check ("a million stray end tags",
             "<p>x</p>" & 1_000_000 * To_Unbounded_String ("</x>"), HV.Loading, Default => 12_001_320);
      Page := (Max_Depth + 4) * To_Unbounded_String ("<div>");
      for I in 1 .. 100_000 loop
         Append (Page, "<n" & Ada.Strings.Fixed.Trim (I'Image, Ada.Strings.Left) & ">");
      end loop;
      Append (Page, 200_000 * To_Unbounded_String ("</m>"));
      Check ("100,000 names left unopened, then 200,000 stray end tags", Page, HV.Loading,
             Default => 71_897_922);
      New_Line;
   end Test_Exhaustion;

   --  Documents whose matching is heavy but bounded, styled to their
   --  last element at the default budget: 4,096 rules against 400
   --  elements, past what a pass's least budget would cover; and
   --  sibling combinators over long runs of siblings, each sibling read
   --  once for each compound a ~ follows (Adi.HTML_Selectors.Sibling_Memo),
   --  the work growing with the siblings alone.
   procedure Test_Styled_At_Default is
      use type Adi.CSS_Styles.Color_Value;
      package HV renames Adi.Widget.Html_View;
      Mark : constant Adi.CSS_Styles.Color_Value := Adi.CSS_Styles.RGB (1, 2, 3);

      function Color_Of (W : HV.Html_View_Handle; Id : String) return Adi.CSS_Styles.Color_Value is
         Found : Boolean;
         S     : constant Adi.CSS_Styles.Resolved_Style := HVT.Element_Style (W, Id, Found);
      begin
         Assert (Found, "element " & Id & " has a style");
         return S.Color;
      end Color_Of;

      function Id (K : Positive) return String is
        ("e" & Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Left));

      --  Count elements of Tag, each with an id, after Lead, under Sheet:
      --  those of Marked colored, the others not; the layout's cascade
      --  units from Count to Per_Element times it; and the work, at most
      --  a ninth above that of the same document under a rule of Tag
      --  alone, matching every one.
      procedure Run_Of
        (What, Sheet, Lead, Tag : String; Count : Positive;
         Marked : access function (K : Positive) return Boolean; Per_Element : Positive := 40)
      is
         function Page (CSS : String) return String is
            P : Unbounded_String := To_Unbounded_String ("<style>" & CSS & "</style>" & Lead);
         begin
            for K in 1 .. Count loop
               Append (P, "<" & Tag & " id='" & Id (K) & "'>a paragraph of some words</" & Tag & ">");
            end loop;
            return To_String (P);
         end Page;
         W       : constant HV.Html_View_Handle := HV.Create_Handle;
         Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;
         Work    : Long_Long_Integer;
         Units   : Long_Long_Integer;
         Took    : Duration;
         Right   : Boolean := True;
      begin
         HV.Set_Failure_Policy (W, HV.Propagate);
         Place (W);
         HV.Set_HTML (W, Page (Sheet));
         Adi.Widget.Build_Items (+W);
         Took := Ada.Calendar."-" (Ada.Calendar.Clock, Started);
         Work := HV.Statistics (W).Layout_Work;
         Units := HVT.Layout_Units (W, HVT.Cascade_Share);
         --  The first and last few, and one in a hundred between.
         for K in 1 .. Count loop
            if K <= 3 or else K > Count - 3 or else K mod 100 = 0 then
               Right := Right and then (Color_Of (W, Id (K)) = Mark) = Marked (K);
            end if;
         end loop;
         Assert (Right, What & ": styled to the last element");
         HV.Set_HTML (W, Page (Tag & " { color: rgb(1, 2, 3) }"));
         Adi.Widget.Build_Items (+W);
         Put_Line ("  " & What & ":" & Work'Image & " layout work," & HV.Statistics (W).Layout_Work'Image
                   & " with a rule of the tag alone," & Units'Image & " cascade units," & Took'Image & " s");
         Assert (Took < Hang_Guard, What & ": within the hang guard");
         Assert (not HVT.Counts_Work
                   or else (Units >= Long_Long_Integer (Count)
                            and then Units <= Long_Long_Integer (Per_Element * Count)),
                 What & ": cascade units from the elements to" & Per_Element'Image & " times them:" & Units'Image);
         Assert (Work <= HV.Statistics (W).Layout_Work + HV.Statistics (W).Layout_Work / 9,
                 What & ": about the work of the document under a rule of the tag alone");
         Kill (W);
      end Run_Of;

      function All_Of (K : Positive) return Boolean is
         pragma Unreferenced (K);
      begin
         return True;
      end All_Of;
      function None_Of (K : Positive) return Boolean is
         pragma Unreferenced (K);
      begin
         return False;
      end None_Of;
      function From_Second (K : Positive) return Boolean is (K >= 2);
      function From_Third (K : Positive) return Boolean is (K >= 3);
   begin
      Put_Line ("Test: styled at the default budget");
      --  4,096 rules every div matches, each of 400 divs styled by them.
      declare
         W    : constant HV.Html_View_Handle := HV.Create_Handle;
         Page : Unbounded_String := To_Unbounded_String ("<style>");
         Red  : Boolean := True;
      begin
         HV.Set_Failure_Policy (W, HV.Propagate);
         Place (W);
         HV.Set_Default_Stylesheet_String (W, "div { background-color: rgb(0, 0, 255) }");
         Append (Page, 4_096 * To_Unbounded_String ("div { color: rgb(1, 2, 3) } "));
         Append (Page, "</style>");
         for K in 1 .. 400 loop
            Append (Page, "<div id='" & Id (K) & "'>x</div>");
         end loop;
         HV.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         for K in 1 .. 400 loop
            Red := Red and then Color_Of (W, Id (K)) = Mark;
         end loop;
         Assert (Red, "4,096 rules against 400 elements: each styled by the document's rules");
         Assert (not HVT.Counts_Work
                   or else HVT.Layout_Units (W, HVT.Cascade_Share) * HVT.Work_Weight (HVT.Cascade_Share)
                           > HV.Min_Document_Work,
                 "matching past the least budget:" & HV.Statistics (W).Layout_Work'Image);
         Kill (W);
      end;
      Run_Of ("h1 ~ p ~ p over 600 paragraphs and no h1", "h1 ~ p ~ p { color: rgb(1, 2, 3) }",
              "<article>", "p", 600, None_Of'Access);
      Run_Of ("h1 ~ p ~ p over an h1 and 600 paragraphs", "h1 ~ p ~ p { color: rgb(1, 2, 3) }",
              "<article><h1>t</h1>", "p", 600, From_Second'Access);
      Run_Of ("h1 ~ p over 5,000 paragraphs and no h1", "h1 ~ p { color: rgb(1, 2, 3) }",
              "", "p", 5_000, None_Of'Access);
      Run_Of ("h1 ~ p over an h1 and 20,000 paragraphs", "h1 ~ p { color: rgb(1, 2, 3) }",
              "<h1>t</h1>", "p", 20_000, All_Of'Access);
      Run_Of ("b ~ i ~ i ~ i over 1,024 i and no b", "b ~ i ~ i ~ i { color: rgb(1, 2, 3) }",
              "", "i", 1_024, None_Of'Access);
      Run_Of ("b ~ i ~ i ~ i over a b and 1,024 i", "b ~ i ~ i ~ i { color: rgb(1, 2, 3) }",
              "<b>b</b>", "i", 1_024, From_Third'Access);
      New_Line;
   end Test_Styled_At_Default;

   --  What a ~ found is kept until the cascades are dropped: a ~ after a
   --  :hover or :active element follows the pointer, one after a details
   --  element's [open] its toggle, one in an @media block the sheet's
   --  reload for a new width; a ~ inside :has(), tried again for each
   --  match, styles alike.
   procedure Test_Sibling_States is
      use type Adi.CSS_Styles.Color_Value;
      use type Adi.Core.Pixel_Type;
      package HV renames Adi.Widget.Html_View;
      Mark : constant Adi.CSS_Styles.Color_Value := Adi.CSS_Styles.RGB (1, 2, 3);
      W    : constant HV.Html_View_Handle := HV.Create_Handle;

      function Marked (Id : String) return Boolean is
         Found : Boolean;
         S     : constant Adi.CSS_Styles.Resolved_Style := HVT.Element_Style (W, Id, Found);
      begin
         Assert (Found, "element " & Id & " has a style");
         return S.Color = Mark;
      end Marked;

      function Img (K : Natural) return String is (Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Left));

      --  The centre of the item showing Text.
      procedure Centre (Text : String; X, Y : out Adi.Core.Pixel_Type) is
      begin
         X := -1.0;
         Y := -1.0;
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if To_String (It.Text_Content) = Text then
                  X := It.Geometry.X + It.Geometry.Width / 2.0;
                  Y := It.Geometry.Y + It.Geometry.Height / 2.0;
               end if;
            end;
         end loop;
         Assert (X >= 0.0, "an item shows " & Text);
      end Centre;

      --  Those of Prefix 1 .. 6 marked from From on, none if From is 0.
      function Marked_From (Prefix : String; From : Natural) return Boolean is
         Right : Boolean := True;
      begin
         for K in 1 .. 6 loop
            Right := Right and then Marked (Prefix & Img (K)) = (From /= 0 and then K >= From);
         end loop;
         return Right;
      end Marked_From;

      Page : Unbounded_String := To_Unbounded_String
        ("<style>a:hover ~ b { color: rgb(1, 2, 3) } a:active ~ i { color: rgb(1, 2, 3) }</style><div>");
      X, Y : Adi.Core.Pixel_Type;
   begin
      Put_Line ("Test: sibling combinators following the document's states");
      HV.Set_Failure_Policy (W, HV.Propagate);
      Place (W);
      for K in 1 .. 6 loop
         Append (Page, "<a href='#" & Img (K) & "' id='a" & Img (K) & "'>a" & Img (K) & "</a> <b id='b"
                 & Img (K) & "'>b" & Img (K) & "</b> <i id='i" & Img (K) & "'>i" & Img (K) & "</i> ");
      end loop;
      Append (Page, "</div>");
      HV.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      Assert (Marked_From ("b", 0) and then Marked_From ("i", 0), "nothing hovered or pressed, nothing marked");
      Adi.Widget.Set_Hovered (+W);
      Centre ("a3", X, Y);
      Adi.Widget.On_Mouse_Move (+W, X, Y);
      Adi.Widget.Build_Items (+W);
      Assert (Marked_From ("b", 3), "a3 hovered: the b after it marked");
      Centre ("a5", X, Y);
      Adi.Widget.On_Mouse_Move (+W, X, Y);
      Adi.Widget.Build_Items (+W);
      Assert (Marked_From ("b", 5), "a5 hovered: those after a3 and before a5 no longer, those after a5");
      Centre ("a2", X, Y);
      Adi.Widget.On_Mouse_Move (+W, X, Y);
      Adi.Widget.Build_Items (+W);
      Assert (Marked_From ("b", 2), "a2 hovered: from b2 on");
      Adi.Widget.On_Mouse_Down (+W, X, Y, Adi.Core.Left_Button);
      Adi.Widget.Build_Items (+W);
      Assert (Marked_From ("i", 2), "a2 pressed: the i after it marked");
      Adi.Widget.On_Mouse_Up (+W, X, Y, Adi.Core.Left_Button);
      Centre ("a4", X, Y);
      Adi.Widget.On_Mouse_Move (+W, X, Y);
      Adi.Widget.On_Mouse_Down (+W, X, Y, Adi.Core.Left_Button);
      Adi.Widget.Build_Items (+W);
      Assert (Marked_From ("i", 4) and then Marked_From ("b", 4), "a4 pressed: from i4 on, and hovered, from b4 on");
      Adi.Widget.On_Mouse_Up (+W, X, Y, Adi.Core.Left_Button);
      Adi.Widget.Build_Items (+W);
      Assert (Marked_From ("i", 0), "released: no i marked");
      Adi.Widget.Set_Hovered (+W, False);
      Adi.Widget.Build_Items (+W);
      Assert (Marked_From ("b", 0), "left: no b marked");

      --  A details element's [open], toggled by its summary.
      HV.Set_HTML
        (W, "<style>details[open] ~ p { color: rgb(1, 2, 3) }</style><div><p id='p0'>x</p>"
            & "<details><summary>sum</summary>c</details><p id='p1'>y</p><p id='p2'>z</p></div>");
      Adi.Widget.Build_Items (+W);
      Assert (not Marked ("p0") and then not Marked ("p1") and then not Marked ("p2"), "closed: nothing marked");
      for Open in Boolean loop
         Centre ("sum", X, Y);
         Adi.Widget.On_Mouse_Down (+W, X, Y, Adi.Core.Left_Button);
         Adi.Widget.On_Mouse_Up (+W, X, Y, Adi.Core.Left_Button);
         Adi.Widget.Build_Items (+W);
         Assert (not Marked ("p0") and then Marked ("p1") = not Open and then Marked ("p2") = not Open,
                 (if Open then "closed again: nothing marked" else "opened: the p after it marked"));
      end loop;

      --  A ~ in an @media block, the sheet read again for a new width.
      HV.Set_HTML
        (W, "<style>@media (min-width: 600px) { h1 ~ p { color: rgb(1, 2, 3) } }"
            & " @media (max-width: 599px) { h2 ~ p { color: rgb(1, 2, 3) } }</style>"
            & "<div><h1>t</h1><p id='p1'>y</p><h2>u</h2><p id='p2'>z</p></div>");
      Adi.Widget.Build_Items (+W);
      Assert (Marked ("p1") and then Marked ("p2"), "wide: h1 ~ p marks both");
      Place (W, 400.0);
      Adi.Widget.Build_Items (+W);
      Assert (not Marked ("p1") and then Marked ("p2"), "narrow: h2 ~ p marks the second alone");
      Place (W);
      Adi.Widget.Build_Items (+W);
      Assert (Marked ("p1") and then Marked ("p2"), "wide again: both");

      --  A new document, its rules numbered alike.
      HV.Set_HTML (W, "<style>h1 ~ p { color: rgb(1, 2, 3) }</style><div><h1>t</h1><p id='p1'>y</p></div>");
      Adi.Widget.Build_Items (+W);
      Assert (Marked ("p1"), "a document with the h1: marked");
      HV.Set_HTML (W, "<style>h1 ~ p { color: rgb(1, 2, 3) }</style><div><h2>t</h2><p id='p1'>y</p></div>");
      Adi.Widget.Build_Items (+W);
      Assert (not Marked ("p1"), "the next, without it: not");

      --  Each parent's children apart, matched in either order.
      HV.Set_HTML (W, "<style>h1 ~ p { color: rgb(1, 2, 3) }</style><div><p id='p0'>w</p><h1>t</h1>"
                   & "<p id='p1'>x</p></div><div><p id='p2'>y</p><p id='p3'>z</p><p id='p6'>z</p></div>"
                   & "<div><p id='p4'>v</p><h1>u</h1><p id='p5'>w</p></div>");
      Adi.Widget.Build_Items (+W);
      Assert (not Marked ("p0") and then Marked ("p1") and then not Marked ("p2") and then not Marked ("p3")
                and then not Marked ("p6") and then not Marked ("p4") and then Marked ("p5"),
              "an h1 marks the p after it among its parent's children alone");

      --  p:has(~ h2) over 5,000 paragraphs and an h2: each match tries
      --  the siblings after its paragraph again (no memo inside :has()),
      --  within the budget.
      declare
         Has_Page : Unbounded_String := To_Unbounded_String ("<style>p:has(~ h2) { color: rgb(1, 2, 3) }</style><div>");
         Right    : Boolean := True;
         Work     : Long_Long_Integer;
         Measured : constant Long_Long_Integer := 307_095_150;
      begin
         for K in 1 .. 5_000 loop
            Append (Has_Page, "<p id='q" & Img (K) & "'>a paragraph of some words</p>");
         end loop;
         Append (Has_Page, "<h2>end</h2><p id='after'>z</p></div>");
         HV.Set_HTML (W, To_String (Has_Page));
         Adi.Widget.Build_Items (+W);
         Work := HV.Statistics (W).Layout_Work;
         for K in 1 .. 5_000 loop
            if K <= 3 or else K > 4_997 or else K mod 100 = 0 then
               Right := Right and then Marked ("q" & Img (K));
            end if;
         end loop;
         Put_Line ("  p:has(~ h2) over 5,000 paragraphs:" & Work'Image & " layout work");
         Assert (Right and then not Marked ("after"), "p:has(~ h2): the paragraphs before the h2 marked, not after");
         Assert (Work >= Measured and then Work <= Measured + Measured / 8,
                 "its layout's work from" & Measured'Image & " to an eighth above it:" & Work'Image);
      end;
      Kill (W);
      New_Line;
   end Test_Sibling_States;

   --  Budgets just below and up to what a document's layout takes, one
   --  of its selector matches backtracking: at each, the pass completes
   --  once the budget holds its work, else fails past the budget by less
   --  than a charge; a match is cut short only where its steps would
   --  pass the budget.
   procedure Test_Budget_Boundary is
      package HV renames Adi.Widget.Html_View;
      W     : constant HV.Html_View_Handle := HV.Create_Handle;
      Page  : constant String :=
        "<style>.x .a .a .a .a .a .a .a .a .c { color: red }</style>"
        & Ada.Strings.Fixed."*" (12, "<div class='a'>") & "<div class='x'><p class='c'>x</p></div>";
      Whole : Long_Long_Integer;
      Span  : Long_Long_Integer;
      Right : Boolean := True;
      --  The cascade units of the whole layout, and whether some budget
      --  ran out while matching.
      Matched  : Long_Long_Integer;
      Matching : Boolean := False;
      Swept    : Ada.Calendar.Time;
   begin
      Put_Line ("Test: the budget's boundary");
      if not HVT.Counts_Work then
         Put_Line ("  (development builds alone set the budget)");
         return;
      end if;
      HV.Set_Failure_Policy (W, HV.Propagate);
      Place (W);
      HV.Set_HTML (W, Page);
      Adi.Widget.Build_Items (+W);
      Whole := HV.Statistics (W).Layout_Work;
      Matched := HVT.Layout_Units (W, HVT.Cascade_Share);
      Span := Long_Long_Integer'Min (4_000, Matched * HVT.Work_Weight (HVT.Cascade_Share));
      Put_Line ("  layout" & Whole'Image & ", load" & HV.Statistics (W).Load_Work'Image
                & ", budgets from" & Long_Long_Integer'Image (Whole - Span));
      Assert (Span >= 2_000, "the matches charge a span to sweep:" & Span'Image);
      Swept := Ada.Calendar.Clock;
      for B in Whole - Span .. Whole loop
         declare
            Raised : Boolean := False;
         begin
            HVT.Set_Work_Budget (W, B);
            begin
               HV.Set_HTML (W, Page);
               Adi.Widget.Build_Items (+W);
            exception
               when HV.Work_Exhausted =>
                  Raised := True;
            end;
            if B >= Whole then
               Right := Right and then not Raised and then HV.Statistics (W).Layout_Work = Whole;
            else
               declare
                  Work : constant Long_Long_Integer :=
                    (if HV."=" (HV.Last_Failure (W).Stage, HV.Loading)
                     then HV.Statistics (W).Load_Work else HV.Statistics (W).Layout_Work);
               begin
                  Right := Right and then Raised and then Work > B and then Work <= B + Largest_Charge;
                  Matching := Matching or else HVT.Layout_Units (W, HVT.Cascade_Share) < Matched;
                  if not Right then
                     Put_Line ("  at" & B'Image & ": " & Raised'Image & Work'Image);
                     exit;
                  end if;
               end;
            end if;
         end;
      end loop;
      Assert (Right, "each budget completes the layout or fails it past the budget");
      Assert (Matching, "some of them while matching");
      Put_Line ("  swept in" & Duration'Image (Ada.Calendar."-" (Ada.Calendar.Clock, Swept)) & " s");
      HVT.Set_Work_Budget (W, 0);
      Kill (W);
      New_Line;
   end Test_Budget_Boundary;

   --  Each pass has the budget afresh: a document whose layout passes
   --  each take most of it lays out pass after pass. The budget is that
   --  of the document's size, its nodes and its text and sheets' bytes
   --  64 to a unit.
   procedure Test_Pass_Budget is
      use type Adi.Widget.Html_View.Failure_Stage;
      package HV renames Adi.Widget.Html_View;
      W    : constant HV.Html_View_Handle := HV.Create_Handle;
      Page : Unbounded_String;
      Text  : constant String := Ada.Strings.Fixed."*" (64_000, 'x');
      Sheet : constant String := "p { color: red; }" & Ada.Strings.Fixed."*" (6_400, ' ');
   begin
      Put_Line ("Test: a budget for each pass");
      if not HVT.Counts_Work then
         Put_Line ("  (development builds alone set the budget)");
         return;
      end if;
      HV.Set_Failure_Policy (W, HV.Propagate);
      for Level in 1 .. 20 loop
         Append (Page, "<table border='1' cellpadding='2'><tr><td>");
         Append (Page, 40 * To_Unbounded_String ("<p>a paragraph of some words</p>"));
         Append (Page, "<td>side</td></tr><tr><td colspan='2'>");
      end loop;
      Append (Page, "deepest");
      Append (Page, 20 * To_Unbounded_String ("</td></tr></table>"));
      Place (W);
      HV.Set_HTML (W, To_String (Page));
      Adi.Widget.Build_Items (+W);
      declare
         First : constant Long_Long_Integer := HV.Statistics (W).Layout_Work;
         Load  : constant Long_Long_Integer := HV.Statistics (W).Load_Work;
         Total : Long_Long_Integer := 0;
      begin
         HVT.Set_Work_Budget (W, Long_Long_Integer'Max (Load, First) * 3 / 2);
         HV.Set_HTML (W, To_String (Page));
         for Width of Width_List'[600.0, 500.0, 600.0, 400.0] loop
            Place (W, Width);
            Adi.Widget.Build_Items (+W);
            Total := Total + HV.Statistics (W).Layout_Work;
         end loop;
         HV.Assets_Changed (W);
         Adi.Widget.Build_Items (+W);
         Total := Total + HV.Statistics (W).Layout_Work;
         Assert (Shows (W, "deepest") and then HV.Last_Failure (W).Stage = HV.No_Failure,
                 "five passes each within the budget lay out");
         Assert (Total > HVT.Work_Budget (W) * 2,
                 "doing together past twice it:" & Total'Image & " of" & HVT.Work_Budget (W)'Image);
         HVT.Set_Work_Budget (W, 0);
      end;

      --  The size: nodes, and the text's and the sheets' bytes.
      HV.Set_Default_Stylesheet_String (W, Sheet);
      HV.Set_HTML (W, "<p>" & Text & "</p>");
      declare
         Nodes : constant Long_Long_Integer := Long_Long_Integer (HV.Statistics (W).Nodes);
         Size  : constant Long_Long_Integer := HVT.Work_Size (W);
         Least : constant Long_Long_Integer :=
           Nodes + Text'Length / 64 + Sheet'Length / 64;
      begin
         Assert (Size >= Least and then Size <= Least + 2,
                 "a document's size counts its nodes and its text's and sheets' bytes:" & Size'Image
                 & " for" & Least'Image);
         Assert (HVT.Work_Budget (W) = HVT.Size_Budget (Size)
                   and then HV.Statistics (W).Work_Budget = HVT.Work_Budget (W)
                   and then HVT.Work_Budget (W) = HV.Document_Work_Factor * Size
                   and then HVT.Work_Budget (W) > HV.Min_Document_Work,
                 "and gives its budget:" & HVT.Work_Budget (W)'Image);
      end;
      HV.Set_Default_Stylesheet_String (W, "");
      HV.Set_HTML (W, "<p>x</p>");
      Assert (HVT.Work_Budget (W) = HV.Min_Document_Work, "a small document's is the least");
      Kill (W);
      New_Line;
   end Test_Pass_Budget;

   --  A run overflow-wrap cuts is charged for its lines, takes time for
   --  its length whatever spaces follow it, and measured in the boxes
   --  around it stays well within its budget.
   procedure Test_Cut_Run is
      use type Ada.Calendar.Time;
      package HV renames Adi.Widget.Html_View;
      Cutting : constant String := "white-space: pre-wrap; overflow-wrap: anywhere; ";

      --  The time Page takes to lay out, and its share of its budget.
      procedure Lay (Page : Unbounded_String; Took : out Duration; Share : out Long_Float) is
         W     : constant HV.Html_View_Handle := HV.Create_Handle;
         Start : Ada.Calendar.Time;
      begin
         HV.Set_HTML (W, To_String (Page));
         Start := Ada.Calendar.Clock;
         Place (W);
         Adi.Widget.Build_Items (+W);
         Took := Ada.Calendar.Clock - Start;
         Share := Long_Float (HV.Statistics (W).Layout_Work) / Long_Float (HV.Statistics (W).Work_Budget);
         Kill (W);
      end Lay;

      Alone, Spaced, Took : Duration;
      Share : Long_Float;

      function Work (Wrap : String; Letters : Positive; Items : out Natural) return Long_Long_Integer is
         W : constant HV.Html_View_Handle := HV.Create_Handle;
      begin
         HV.Set_HTML (W, "<p style='overflow-wrap: " & Wrap & "'>" & Ada.Strings.Fixed."*" (Letters, "a"));
         Place (W);
         Adi.Widget.Build_Items (+W);
         Items := HVT.Document_Item_Count (W);
         return Result : constant Long_Long_Integer := HV.Statistics (W).Layout_Work do
            Kill (W);
         end return;
      end Work;

      Lines, Ignored : Natural;
      Whole : constant Long_Long_Integer := Work ("normal", 50_000, Ignored);
      Cut   : constant Long_Long_Integer := Work ("anywhere", 50_000, Lines);
   begin
      Put_Line ("Test: a run cut");
      Assert (Lines > 200 and then Cut - Whole >= Long_Long_Integer (Lines) - 1,
              "each line is work:" & Lines'Image & Whole'Image & Cut'Image);
      Lay ("<p style='width: 20px; " & Cutting & "'>" & 100_000 * 'a', Alone, Share);
      Lay ("<p style='width: 20px; " & Cutting & "'>" & 100_000 * 'a' & 400_000 * ' ', Spaced, Share);
      Assert (Spaced < 6 * Alone + 1.0, "spaces after it are read once:" & Alone'Image & Spaced'Image);
      Lay ("<div style='width: 1px'>" & 3 * "<div style='float: left'>" & "<p style='" & Cutting & "'>"
           & 100_000 * 'a', Took, Share);
      Assert (Share < 0.5, "a letter a line, in floats:" & Share'Image);
      New_Line;
   end Test_Cut_Run;

   --  The documents the goldens and tests/html hold, at three widths:
   --  reading each, and each layout, take less than 3% of its budget,
   --  the same work every time, and laid out again at the same width,
   --  the same layout work.
   procedure Test_Ordinary_Pages is
      use type Adi.Core.Pixel_Type;
      package HV renames Adi.Widget.Html_View;
      Most : Long_Long_Integer := 0;
      Most_At : Unbounded_String;

      function Read (Path : String) return String is
         F : Ada.Streams.Stream_IO.File_Type;
      begin
         if Path = "" then
            return "";
         end if;
         return S : String (1 .. Natural (Ada.Directories.Size (Path))) do
            Ada.Streams.Stream_IO.Open (F, Ada.Streams.Stream_IO.In_File, Path);
            String'Read (Ada.Streams.Stream_IO.Stream (F), S);
            Ada.Streams.Stream_IO.Close (F);
         end return;
      end Read;

      procedure One (Path, Sheet : String) is
         Source : constant String := Read (Path);
         CSS    : constant String := Read (Sheet);
         Loads, Lays : array (1 .. 2) of Long_Long_Integer;
      begin
         for Width of Width_List'[320.0, 800.0, 1280.0] loop
            for K in 1 .. 2 loop
               declare
                  W : constant HV.Html_View_Handle := HV.Create_Handle;
               begin
                  HV.Set_Failure_Policy (W, HV.Propagate);
                  HV.Set_Default_Stylesheet_String (W, CSS);
                  HV.Set_HTML (W, Source);
                  Place (W, Width);
                  Adi.Widget.Build_Items (+W);
                  Loads (K) := HV.Statistics (W).Load_Work;
                  Lays (K) := HV.Statistics (W).Layout_Work;
                  declare
                     Budget : constant Long_Long_Integer := HV.Statistics (W).Work_Budget;
                     Share  : constant Long_Long_Integer :=
                       Long_Long_Integer'Max (Loads (K), Lays (K)) * 100 / Budget;
                  begin
                     if Long_Long_Integer'Max (Loads (K), Lays (K)) * 1000 / Budget > Most then
                        Most := Long_Long_Integer'Max (Loads (K), Lays (K)) * 1000 / Budget;
                        Most_At := To_Unbounded_String (Path);
                     end if;
                     Assert (Share < 3, Path & " at" & Width'Image & ": load" & Loads (K)'Image
                             & ", layout" & Lays (K)'Image & " of" & Budget'Image);
                  end;
                  if K = 2 then
                     Place (W, Width + 1.0);
                     Adi.Widget.Build_Items (+W);
                     Place (W, Width);
                     Adi.Widget.Build_Items (+W);
                     Assert (HV.Statistics (W).Layout_Work <= Lays (K),
                             Path & ": laid out again, no more work:" & HV.Statistics (W).Layout_Work'Image);
                  end if;
                  Kill (W);
               end;
            end loop;
            Assert (Loads (1) = Loads (2) and then Lays (1) = Lays (2),
                    Path & ": the same work each time:" & Loads (1)'Image & Loads (2)'Image
                    & Lays (1)'Image & Lays (2)'Image);
         end loop;
      end One;

      procedure Each (Directory, Sheet : String) is
         Search : Ada.Directories.Search_Type;
         Found  : Ada.Directories.Directory_Entry_Type;
      begin
         Ada.Directories.Start_Search (Search, Directory, "*.html");
         while Ada.Directories.More_Entries (Search) loop
            Ada.Directories.Get_Next_Entry (Search, Found);
            One (Ada.Directories.Full_Name (Found), Sheet);
         end loop;
         Ada.Directories.End_Search (Search);
      end Each;
   begin
      Put_Line ("Test: ordinary pages");
      Each ("tests/html", "");
      Each ("tests/html/layout", "tests/html/layout/default.css");
      Put_Line ("  the most:" & Most'Image & " thousandths of the budget, " & To_String (Most_At));
      New_Line;
   end Test_Ordinary_Pages;

begin
   Start_Suite ("HTML view work budget test");
   Test_Exhaustion;
   Test_Styled_At_Default;
   Test_Sibling_States;
   Test_Budget_Boundary;
   Test_Pass_Budget;
   Test_Cut_Run;
   Test_Ordinary_Pages;
   Finish;
end Html_View_Budget_Test;
