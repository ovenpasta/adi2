--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

with Adi.Build_Profile;
with Adi.Core;                      use Adi.Core;
with Adi.CSS_Calc;
with Adi.CSS_Styles;                use Adi.CSS_Styles;
use Adi.CSS_Styles.Store_Statistics;
with Adi.CSS_Styles.Testing;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Adi.Resolved_Styles;
with Adi.Widget_Styles;
with Test_Support;                  use Test_Support;

--  What HTML documents leave in the process-wide style stores.
--
--  Documents intern into the stores applications use, and those stores
--  keep every entry for the process. The two constants below say so;
--  moving documents into stores of their own flips them, and each
--  assertion that reads one turns round with it.
procedure Value_Store_Growth_Test is

   package HV renames Adi.Widget.Html_View;
   use type HV.Html_View_Handle;

   --  A document's gradients, paints, dash arrays, grid lines and calc()
   --  expressions go to the capped global stores, so one document
   --  filling a store refuses every later document and the application.
   Capped_Stores_Shared : constant Boolean := False;

   --  A document's other values and texts go to the global stores and
   --  stay after the document is gone. Flips with
   --  Adi.Value_Arenas.Uncapped_Local, which value_arena_test's
   --  Test_Routing pins at False.
   Value_Stores_Shared : constant Boolean := True;

   --  A document's resolved styles go to the global resolved store, and
   --  one naming a value of the document's arena is a new entry each
   --  visit: every round of revisits adds the same number, more than
   --  none and no more than the first visits added. False: they live in
   --  the document's region, so a round adds none to the store, and none
   --  is left once the view is cleared.
   Resolved_Store_Shared : constant Boolean := False;

   function Img (K : Natural) return String is
     (Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Left));

   ---------------------------------------------------------------------
   --  Every store a document can reach, and the two it must not.
   ---------------------------------------------------------------------

   type Value_Counts is array (Value_Store_Name) of Natural;

   type Counts is record
      Values    : Value_Counts := [others => 0];
      Texts     : Natural := 0;
      Gradients : Natural := 0;
      Dashes    : Natural := 0;
      Calc      : Natural := 0;
      Rule_Sets : Natural := 0;
      Styles    : Natural := 0;
   end record;

   function Take return Counts is
      Result : Counts;
   begin
      for S in Value_Store_Name loop
         Result.Values (S) := Entries (S);
      end loop;
      Result.Texts     := Interned_Texts;
      Result.Gradients := Interned_Gradients;
      Result.Dashes    := Interned_Dash_Arrays;
      Result.Calc      := Adi.CSS_Calc.Node_Count;
      Result.Rule_Sets := Interned_Rule_Sets;
      Result.Styles    := Adi.Widget_Styles.Interned_Styles;
      return Result;
   end Take;

   function Image (C : Counts) return String is
      Result : Unbounded_String;
   begin
      for S in Value_Store_Name loop
         Append (Result, C.Values (S)'Image);
      end loop;
      return To_String (Result) & " |" & C.Texts'Image & C.Gradients'Image
        & C.Dashes'Image & C.Calc'Image & C.Rule_Sets'Image & C.Styles'Image;
   end Image;

   ---------------------------------------------------------------------
   --  The intern trace: interns seen, and the ones a store answered
   --  with an entry past those it held when the window opened.
   ---------------------------------------------------------------------

   Traced   : Natural := 0;
   Beyond   : Natural := 0;
   Refused  : Natural := 0;
   Held     : Counts;

   --  Interns answered with a local id (an arena's entry), and those of
   --  them in a store other than the capped ones and the ones whose
   --  values name a capped value.
   Local_Bit       : constant := 2 ** 30;
   Local           : Natural := 0;
   Local_Elsewhere : Natural := 0;

   function Capped_Or_Naming (Store : String) return Boolean is
     (Store in "gradients" | "paints" | "dash_arrays" | "grid_line" | "grid_line_set"
             | "calc"
      --  A gradient background, and a size or length on calc().
             | "background_image" | "size" | "length");

   --  What the store keyed Store held when the window opened. A paint's
   --  index is its Paint_Id plus one and a calc() expression's its root
   --  node, so each is read against its store's count.
   function Held_In (Store : String) return Natural is
   begin
      for S in Value_Store_Name loop
         if Store_Key (S) = Store then
            return Held.Values (S);
         end if;
      end loop;
      return (if Store = "text" then Held.Texts
              elsif Store = "gradients" then Held.Gradients
              elsif Store = "dash_arrays" then Held.Dashes
              elsif Store = "calc" then Held.Calc
              else 0);
   end Held_In;

   procedure On_Intern
     (Store : String; Digest : Ada.Containers.Hash_Type; Index : Natural)
   is
      pragma Unreferenced (Digest);
   begin
      Traced := Traced + 1;
      if Index >= Local_Bit then
         Local := Local + 1;
         if not Capped_Or_Naming (Store) then
            Local_Elsewhere := Local_Elsewhere + 1;
         end if;
      end if;
      if Index = 0 then
         Refused := Refused + 1;
      elsif (if Capped_Stores_Shared then Index > Held_In (Store)
             else Index < Local_Bit and then Index > Held_In (Store))
      then
         Beyond := Beyond + 1;
      end if;
   end On_Intern;

   procedure Open_Window is
   begin
      Held := Take;
      Traced := 0;
      Beyond := 0;
      Refused := 0;
      Local := 0;
      Local_Elsewhere := 0;
   end Open_Window;

   ---------------------------------------------------------------------
   --  Two documents naming a value of every kind a store holds: wide
   --  colours, fractional lengths, sizes, shadows, gradients (one of
   --  them on currentColor, made when the style resolves), url() and
   --  text values, grid tracks and named lines, calc(), var(), SVG
   --  paints and dash arrays, generated content; a hover rule and a
   --  media query, so the hover and resize passes reach values the
   --  first layout does not.
   ---------------------------------------------------------------------

   function Document (K : Positive) return String is
      N : constant String := Img (K);
   begin
      return
        "<style>"
        & ".a" & N & "{color:rgba(" & N & ",20,30,.5);padding:1." & N & "px 2px;"
        & "border:1px solid rgba(1,2," & N & ",.4);border-radius:3." & N & "px;"
        & "box-shadow:1px 2px " & N & "px red;opacity:.3" & N & ";"
        & "background-image:linear-gradient(currentColor,rgba(0,0," & N & ",.5))}"
        & ".a" & N & ":hover{color:rgba(40,50," & N & ",.5)}"
        & "@media (max-width:500px){.a" & N & "{margin-left:3." & N & "px;width:4" & N & "px}}"
        & ".g{display:grid;grid-template-columns:1" & N & "px 1fr;"
        & "grid-template-areas:""x" & N & " y" & N & """}"
        & ".g>i{grid-area:x" & N & "}"
        & ".c{width:calc(100% - 7." & N & "px);font-family:face" & N & ";"
        & "line-height:1." & N & ";background-image:url(img" & N & ".png)}"
        & ".c::before{content:""pre" & N & """}"
        & "li{list-style-type:""" & N & "*""}"
        & "</style>"
        & "<div class=a" & N & ">a</div>"
        & "<div class=g><i>x</i><b>y</b></div>"
        & "<p class=c style=""--k:2." & N & "px;padding-top:var(--k)"">c</p>"
        & "<ul><li>l</li></ul>"
        & "<svg width=20 height=20><rect fill=""rgb(1,2," & N & ")"" stroke=""red"""
        & " stroke-dasharray=""1 " & N & """ width=9 height=9 /></svg>";
   end Document;

   type Pixel_Type_Array is array (Positive range <>) of Pixel_Type;

   --  Load, then lay out at two widths, then pass the mouse over the
   --  whole of it.
   procedure Visit (W : HV.Html_View_Handle; Source : String) is
   begin
      HV.Set_HTML (W, Source);
      for Width of Pixel_Type_Array'(400.0, 900.0) loop
         Adi.Widget.Set_Geometry
           (+W, (X => 0.0, Y => 0.0, Width => Width, Height => 300.0));
         Adi.Widget.Build_Items (+W);
      end loop;
      for Y in 0 .. 12 loop
         for X in 0 .. 8 loop
            Adi.Widget.On_Mouse_Move
              (+W, X => Pixel_Type (X) * 100.0, Y => Pixel_Type (Y) * 20.0);
            Adi.Widget.Build_Items (+W);
         end loop;
      end loop;
      Adi.Widget.On_Mouse_Move (+W, X => -1.0, Y => -1.0);
      Adi.Widget.Build_Items (+W);
   end Visit;

   ---------------------------------------------------------------------
   --  Navigating between documents already seen adds nothing: every
   --  value they name is interned again and found. What grows without
   --  bound is the number of distinct documents, not of visits.
   ---------------------------------------------------------------------

   procedure Test_Repeat_Visits is
      W      : constant HV.Html_View_Handle := HV.Create_Handle;
      Start  : constant Counts := Take;
      --  Local interns of each document's first visit, and of revisits.
      First_A, First_B, Again_A : Natural := 0;
      Same_Again : Boolean := True;
      Resolved_Start, Resolved_Before, First_Resolved : Natural := 0;
      Ignored : Adi.Resolved_Styles.Resolved_Handle;
      Round_Resolved : array (1 .. 3) of Integer := [others => 0];
      A      : constant String := Document (1);
      B      : constant String := Document (2);
   begin
      Section ("navigating between two documents again adds no entry");

      --  The view's own styles are the application's, in the store by
      --  design: resolved before the store is counted.
      for P in Adi.Widget.Part_Kind loop
         Ignored := Adi.Widget.Get_Resolved_Part_Handle (+W, P);
      end loop;
      Adi.CSS_Styles.Testing.Set_Intern_Trace (On_Intern'Unrestricted_Access);
      Open_Window;
      Resolved_Start := Adi.Resolved_Styles.Entry_Count;
      Visit (W, A);
      First_A := Local;
      Visit (W, B);
      First_B := Local - First_A;
      First_Resolved := Adi.Resolved_Styles.Entry_Count - Resolved_Start;
      Adi.CSS_Styles.Testing.Set_Intern_Trace (null);
      declare
         Seen : constant Counts := Take;
      begin
         Assert ((Seen.Values (Paint_Store) > Start.Values (Paint_Store)
                  and then Seen.Values (Grid_Line_Set_Store)
                             > Start.Values (Grid_Line_Set_Store)
                  and then Seen.Gradients > Start.Gradients
                  and then Seen.Dashes > Start.Dashes
                  and then Seen.Calc > Start.Calc)
                 = Capped_Stores_Shared
                 and then (Seen.Values (Paint_Store) = Start.Values (Paint_Store)
                           and then Seen.Values (Grid_Line_Set_Store)
                                      = Start.Values (Grid_Line_Set_Store)
                           and then Seen.Gradients = Start.Gradients
                           and then Seen.Dashes = Start.Dashes
                           and then Seen.Calc = Start.Calc)
                      /= Capped_Stores_Shared,
                 "the two documents reach the global capped stores:" & Image (Seen));
         Assert ((Seen.Values (Color_Store) > Start.Values (Color_Store)
                  and then Seen.Values (Length_Store) > Start.Values (Length_Store)
                  and then Seen.Values (Shadow_Store) > Start.Values (Shadow_Store)
                  and then Seen.Values (Grid_Track_Store) > Start.Values (Grid_Track_Store)
                  and then Seen.Texts > Start.Texts)
                 = Value_Stores_Shared
                 and then (Seen.Values (Color_Store) = Start.Values (Color_Store)
                           and then Seen.Values (Length_Store) = Start.Values (Length_Store)
                           and then Seen.Values (Shadow_Store) = Start.Values (Shadow_Store)
                           and then Seen.Values (Grid_Track_Store)
                                      = Start.Values (Grid_Track_Store)
                           and then Seen.Texts = Start.Texts)
                      /= Value_Stores_Shared,
                 "and the other global value stores and the text store");
         Assert (Seen.Rule_Sets = Start.Rule_Sets and then Seen.Styles = Start.Styles,
                 "and neither the rule-set store nor the style store");

         Adi.CSS_Styles.Testing.Set_Intern_Trace (On_Intern'Unrestricted_Access);
         Open_Window;
         for Round in 1 .. 3 loop
            Resolved_Before := Adi.Resolved_Styles.Entry_Count;
            declare
               At_Start : constant Natural := Local;
            begin
               Visit (W, A);
               Again_A := (if Round = 1 then Local - At_Start else Again_A);
               Same_Again := Same_Again and then Local - At_Start = First_A;
            end;
            declare
               At_Start : constant Natural := Local;
            begin
               Visit (W, B);
               Same_Again := Same_Again and then Local - At_Start = First_B;
            end;
            Round_Resolved (Round) := Adi.Resolved_Styles.Entry_Count - Resolved_Before;
         end loop;
         Adi.CSS_Styles.Testing.Set_Intern_Trace (null);

         Assert ((for all R of Round_Resolved => R = Round_Resolved (1))
                 and then (if Resolved_Store_Shared
                           then Round_Resolved (1) > 0
                                and then Round_Resolved (1) <= First_Resolved
                           else Round_Resolved (1) = 0),
                 "each round of revisits adds the same resolved entries, no more than "
                 & "the first visits did:" & Round_Resolved (1)'Image
                 & Round_Resolved (2)'Image & Round_Resolved (3)'Image & First_Resolved'Image);

         Assert (Take = Seen,
                 "three more rounds leave every store where the first left it:"
                 & ASCII.LF & Image (Seen) & ASCII.LF & Image (Take));

         --  The trace is compiled out of other builds.
         if Adi.Build_Profile.Is_Development then
            Assert (Traced > 0 and then Beyond = 0 and then Refused = 0,
                    "every value is interned again and found held:" & Traced'Image
                    & Beyond'Image & Refused'Image);
            Assert ((Local > 0) /= Capped_Stores_Shared and then Local_Elsewhere = 0,
                    "a document's capped values, and what names them, go to its "
                    & "arena:" & Local'Image & Local_Elsewhere'Image);
            Assert (Same_Again,
                    "a revisit interns as many into the fresh arena as the first "
                    & "visit did:" & First_A'Image & First_B'Image & Again_A'Image);
         end if;
      end;
      HV.Clear (W);
      Adi.Widget.Build_Items (+W);
      Assert (Resolved_Store_Shared or else Adi.Resolved_Styles.Entry_Count = Resolved_Start,
              "cleared, the view leaves no resolved entry of its documents");
   end Test_Repeat_Visits;

   ---------------------------------------------------------------------
   --  Distinct documents add their values, and dropping them gives
   --  nothing back.
   ---------------------------------------------------------------------

   procedure Test_Distinct_Documents is
      W     : constant HV.Html_View_Handle := HV.Create_Handle;
      Start : constant Counts := Take;
      Pages : constant := 20;
      Left  : constant Natural := (if Value_Stores_Shared then Pages else 0);
   begin
      Section ("each distinct document leaves its values behind");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 300.0, Height => 200.0));

      for K in 1 .. Pages loop
         HV.Set_HTML
           (W, "<p style=""color:rgba(" & Img (K) & ",99,98,.25);font-family:only-here-"
               & Img (K) & """>p</p>");
         Adi.Widget.Build_Items (+W);
      end loop;
      HV.Clear (W);
      Adi.Widget.Build_Items (+W);

      declare
         Now : constant Counts := Take;
      begin
         Assert (Now.Values (Color_Store) - Start.Values (Color_Store) = Left
                 and then Now.Texts - Start.Texts = Left,
                 "twenty documents, each with a colour and a family of its own, "
                 & "leave" & Left'Image & " of each in the global stores:"
                 & Natural'Image (Now.Values (Color_Store) - Start.Values (Color_Store))
                 & Natural'Image (Now.Texts - Start.Texts));
      end;
   end Test_Distinct_Documents;

   ---------------------------------------------------------------------
   --  One document filling a capped store refuses what the next
   --  document and the application ask of it. Last, as it leaves the
   --  stores full for the process.
   ---------------------------------------------------------------------

   --  A calc() expression of Calc_Terms terms, one node per term and
   --  one per operator, distinct for each K: in px and %, so it does
   --  not fold to a length and the table keeps the whole tree.
   Calc_Terms : constant := 127;
   Calc_Nodes : constant := 2 * Calc_Terms - 1;

   function Calc_Expression (K : Positive) return String is
      Result : Unbounded_String := To_Unbounded_String ("calc(100% - " & Img (K) & "px");
   begin
      for T in 3 .. Calc_Terms loop
         Append (Result, " - 1px");
      end loop;
      return To_String (Result) & ")";
   end Calc_Expression;

   procedure Test_Capped_Store_Refusal_Crosses_Documents is
      Filler : constant HV.Html_View_Handle := HV.Create_Handle;
      Reader : constant HV.Html_View_Handle := HV.Create_Handle;
      Before : constant Counts := Take;
      Sheet  : Unbounded_String;
      Found  : Boolean;
      --  Long expressions while they fit, then three-node ones until
      --  fewer than three nodes are left: no expression a document or
      --  the application writes fits after that.
      Exprs  : constant Positive :=
        (Adi.CSS_Calc.Max_Nodes - Before.Calc) / Calc_Nodes + 1;
      Short  : constant Positive :=
        (Adi.CSS_Calc.Max_Nodes - Before.Calc) mod Calc_Nodes / 3 + 1;
   begin
      Section ("a document filling a capped store refuses the next document and the application");

      Append (Sheet, "<style>");
      for K in 1 .. Max_Gradients + 1 loop
         Append (Sheet, ".g" & Img (K) & "{background-image:linear-gradient(rgb("
                 & Img (K mod 256) & "," & Img ((K / 256) mod 256) & ",7),red)}");
      end loop;
      for K in 1 .. Max_Dash_Arrays + 1 loop
         Append (Sheet, ".d" & Img (K) & "{stroke-dasharray:1 " & Img (K) & "}");
      end loop;
      for K in 1 .. Exprs loop
         Append (Sheet, ".c" & Img (K) & "{width:" & Calc_Expression (K) & "}");
      end loop;
      for K in 1 .. Short loop
         Append (Sheet, ".s" & Img (K) & "{height:calc(100% - " & Img (K) & ".5px)}");
      end loop;
      Append (Sheet, "</style><p>filled</p>");

      HV.Set_HTML (Filler, To_String (Sheet));
      Adi.Widget.Set_Geometry (+Filler, (X => 0.0, Y => 0.0, Width => 300.0, Height => 200.0));
      Adi.Widget.Build_Items (+Filler);
      declare
         Now : constant Counts := Take;
      begin
         Assert (Now.Gradients = (if Capped_Stores_Shared then Max_Gradients
                                  else Before.Gradients)
                 and then Now.Dashes = (if Capped_Stores_Shared then Max_Dash_Arrays
                                        else Before.Dashes),
                 "a document's sheet fills the global gradient and dash-array stores:"
                 & Now.Gradients'Image & Now.Dashes'Image);
         Assert ((if Capped_Stores_Shared
                  then Now.Calc > Adi.CSS_Calc.Max_Nodes - 3
                  else Now.Calc = Before.Calc),
                 "and the calc() table:" & Now.Calc'Image);
      end;

      HV.Clear (Filler);
      Adi.Widget.Build_Items (+Filler);

      HV.Set_HTML
        (Reader, "<div id=n style=""height:9px;stroke-dasharray:3 77777;"
                 & "background-image:linear-gradient(rgb(9,8,7),rgb(1,2,250));"
                 & "width:" & Calc_Expression (Exprs + 1) & """>n</div>");
      Adi.Widget.Set_Geometry (+Reader, (X => 0.0, Y => 0.0, Width => 300.0, Height => 200.0));
      Adi.Widget.Build_Items (+Reader);
      declare
         S : constant Resolved_Style := HV.Testing.Element_Style (Reader, "n", Found);
      begin
         Assert (Found, "the second document's element resolves");
         Assert ((S.Background_Image.Kind = No_Image) = Capped_Stores_Shared,
                 "after the first is cleared, a second document's new gradient "
                 & "is refused: " & S.Background_Image.Kind'Image);
         Assert ((S.Stroke_Dasharray = No_Dashes) = Capped_Stores_Shared,
                 "and its new dash array");
         Assert ((S.Width.Kind /= Fixed) = Capped_Stores_Shared,
                 "and its new calc() width: " & S.Width.Kind'Image);
      end;

      declare
         Stops   : Gradient_Stop_Array;
         Raised  : Boolean := False;
         Length  : Length_Value;
         pragma Unreferenced (Length);
      begin
         Stops (1).Color := RGB (200, 100, 50);
         Stops (2).Color := RGB (1, 2, 3);
         Assert ((Linear_Gradient (45.0, Stops, 2).Kind = No_Image) = Capped_Stores_Shared,
                 "as is a new gradient the application makes");
         Assert ((Dashes ([Px (5), Px (55555)]) = No_Dashes) = Capped_Stores_Shared,
                 "and a new dash array");
         begin
            Length := Adi.CSS_Calc.Calc
              (Adi.CSS_Calc."-" (Adi.CSS_Calc."+" (Pct (50.0)),
                                 Adi.CSS_Calc."+" (Px (33.25))));
         exception
            when Constraint_Error =>
               Raised := True;
         end;
         Assert (Raised = Capped_Stores_Shared, "and a new calc() expression");
      end;
   end Test_Capped_Store_Refusal_Crosses_Documents;

begin
   Start_Suite ("Value Store Growth Test");

   Test_Repeat_Visits;
   Test_Distinct_Documents;
   Test_Capped_Store_Refusal_Crosses_Documents;

   Finish;
end Value_Store_Growth_Test;
