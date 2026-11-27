--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.HTML_Floats is

   --  Edges this close are taken as touching: rounding must not make a
   --  line that ends at a float's bottom meet it.
   Slack : constant Pixel_Type := 0.01;

   --  The restricted bodies below name Left and Right by these, as an
   --  overloaded literal counts as a call against Local_Restrictions,
   --  and walk the floats by index: a container's iterator is returned
   --  on the secondary stack, which Local_Restrictions does not check
   --  in the predefined library.
   Float_Left   : constant Float_Side := Left;
   Float_Right  : constant Float_Side := Right;
   Clears_Left  : constant Clear_Side := Left;
   Clears_Right : constant Clear_Side := Right;

   --  A side's floats are at most 2 ** this, far past what memory
   --  holds.
   Max_Levels : constant := 30;

   procedure Count (Steps : in out Natural; Add : Natural := 1)
     with Local_Restrictions => (No_Secondary_Stack), Inline;

   procedure Count (Steps : in out Natural; Add : Natural := 1) is
   begin
      Steps := (if Steps <= Natural'Last - Add then Steps + Add else Natural'Last);
   end Count;

   --  The edge of Side reaching farther into the context.
   function Farther (Side : Float_Side; A, B : Pixel_Type) return Pixel_Type is
     (if Side = Float_Left then Pixel_Type'Max (A, B) else Pixel_Type'Min (A, B))
     with Local_Restrictions => (No_Secondary_Stack);

   --  Where run J of level L starts in Runs, less one: the runs made
   --  before it, those of the floats before its last and those of lower
   --  levels its last float ended.
   function Run_Start (L : Positive; J : Natural) return Natural
     with Local_Restrictions => (No_Secondary_Stack);

   function Run_Start (L : Positive; J : Natural) return Natural is
      Before : constant Natural := (J + 1) * 2 ** L - 1;
      Start  : Natural := 2 ** L - 2;
      Size   : Positive := 2;
   begin
      while Size <= Before loop
         Start := Start + Before / Size * Size;
         exit when Size > Natural'Last / 2;
         Size := 2 * Size;
      end loop;
      return Start;
   end Run_Start;

   --  Float I's run at level 0, or entry K of run J of level L - 1: the
   --  float merged next into run J / 2 of level L.
   function Merged_Index (S : Side_Floats; L : Positive; J : Natural; K : Positive) return Positive is
     (if L = 1 then J + 1 else S.Runs.Element (Run_Start (L - 1, J) + K))
     with Local_Restrictions => (No_Secondary_Stack);

   --  Run J of level L made from the two runs of level L - 1 it holds.
   procedure Merge
     (S     : in out Side_Floats;
      Side  : Float_Side;
      L     : Positive;
      J     : Natural;
      Steps : in out Natural)
     with Local_Restrictions => (No_Secondary_Stack), No_Inline;

   procedure Merge
     (S     : in out Side_Floats;
      Side  : Float_Side;
      L     : Positive;
      J     : Natural;
      Steps : in out Natural)
   is
      Half  : constant Positive := 2 ** (L - 1);
      Start : constant Natural := S.Runs.Last_Index;
      A, B  : Natural := 1;
      I     : Positive;
   begin
      pragma Assert (Start = Run_Start (L, J));
      while A <= Half or else B <= Half loop
         if B > Half
           or else (A <= Half
                    and then S.Floats.Element (Merged_Index (S, L, 2 * J, A)).Bottom
                             <= S.Floats.Element (Merged_Index (S, L, 2 * J + 1, B)).Bottom)
         then
            I := Merged_Index (S, L, 2 * J, A);
            A := A + 1;
         else
            I := Merged_Index (S, L, 2 * J + 1, B);
            B := B + 1;
         end if;
         S.Runs.Append (I);
         S.Run_Edges.Append (S.Floats.Element (I).Edge);
      end loop;
      for K in reverse Start + 1 .. Start + 2 * Half - 1 loop
         S.Run_Edges.Replace_Element
           (K, Farther (Side, S.Run_Edges.Element (K), S.Run_Edges.Element (K + 1)));
      end loop;
      Count (Steps, 2 * Half);
   end Merge;

   procedure Add
     (S     : in out Side_Floats;
      Side  : Float_Side;
      F     : Placed;
      Steps : in out Natural)
     with Local_Restrictions => (No_Secondary_Stack);

   procedure Add
     (S     : in out Side_Floats;
      Side  : Float_Side;
      F     : Placed;
      Steps : in out Natural)
   is
      Last : Positive;
   begin
      S.Floats.Append (F);
      S.Lowest := Pixel_Type'Max (S.Lowest, F.Bottom);
      Last := S.Floats.Last_Index;
      for L in 1 .. Max_Levels loop
         exit when Last mod 2 ** L /= 0;
         Merge (S, Side, L, Last / 2 ** L - 1, Steps);
      end loop;
   end Add;

   --  How many of S's floats have their tops above Bound, or at it too
   --  when At_Bound.
   function Count_Above
     (S        : Side_Floats;
      Bound    : Pixel_Type;
      At_Bound : Boolean;
      Steps    : in out Natural) return Natural
     with Local_Restrictions => (No_Secondary_Stack);

   function Count_Above
     (S        : Side_Floats;
      Bound    : Pixel_Type;
      At_Bound : Boolean;
      Steps    : in out Natural) return Natural
   is
      function Above (I : Positive) return Boolean is
        (S.Floats.Element (I).Top < Bound
         or else (At_Bound and then S.Floats.Element (I).Top = Bound))
        with Local_Restrictions => (No_Secondary_Stack);
      Low  : Natural := 0;
      High : Natural := S.Floats.Last_Index;
      Mid  : Positive;
   begin
      Count (Steps);
      if High = 0 or else Above (High) then
         return High;
      end if;
      High := High - 1;
      while Low < High loop
         Count (Steps);
         Mid := (Low + High + 1) / 2;
         if Above (Mid) then
            Low := Mid;
         else
            High := Mid - 1;
         end if;
      end loop;
      return Low;
   end Count_Above;

   --  The floats of S meeting the band from Y to Above (their tops above
   --  Above, the Ys a line clears them at below Y): Edge brought out to
   --  the farthest of their edges, and Next up to the first of their
   --  bottoms. Those with their tops above Above are taken as at most
   --  one run a level, the latest first; in each, ordered by bottom,
   --  the first the band meets has the first bottom, and its entry the
   --  farthest edge of those after it, which the band meets too.
   --
   --  With Edges only, the runs stop at the first wholly of floats whose
   --  tops are at or above Y that holds one the band meets: of two such
   --  floats the later went beside the earlier, which it met where it
   --  was placed (Place is the only way in, and no float goes higher
   --  than one before it), so the floats before reach no farther.
   procedure Meet
     (S     : Side_Floats;
      Side  : Float_Side;
      Y     : Pixel_Type;
      Above : Pixel_Type;
      Edges : Boolean;
      Edge  : in out Pixel_Type;
      Next  : in out Pixel_Type;
      Steps : in out Natural)
     with Local_Restrictions => (No_Secondary_Stack);

   procedure Meet
     (S     : Side_Floats;
      Side  : Float_Side;
      Y     : Pixel_Type;
      Above : Pixel_Type;
      Edges : Boolean;
      Edge  : in out Pixel_Type;
      Next  : in out Pixel_Type;
      Steps : in out Natural)
   is
      Last     : Natural := Count_Above (S, Above, False, Steps);
      --  The floats whose tops are at or above Y.
      Last_Met : constant Natural := (if Edges and then Last > 0 then Count_Above (S, Y, True, Steps) else 0);
      Size     : Positive;
      Low, High, Mid, Start : Natural;
      Met      : Boolean;
   begin
      for L in 0 .. Max_Levels loop
         exit when Last = 0;
         Size := 2 ** L;
         if Last mod (2 * Size) /= 0 then
            --  The run of level L ending at Last.
            Count (Steps);
            if L = 0 then
               Met := Y < S.Floats.Element (Last).Clear;
               if Met then
                  Edge := Farther (Side, Edge, S.Floats.Element (Last).Edge);
                  Next := Pixel_Type'Min (Next, S.Floats.Element (Last).Bottom);
               end if;
            else
               Start := Run_Start (L, Last / Size - 1);
               Met := Y < S.Floats.Element (S.Runs.Element (Start + Size)).Clear;
               if Met then
                  --  The first entry the band meets.
                  Low := Start + 1;
                  High := Start + Size;
                  while Low < High loop
                     Count (Steps);
                     Mid := (Low + High) / 2;
                     if Y < S.Floats.Element (S.Runs.Element (Mid)).Clear then
                        High := Mid;
                     else
                        Low := Mid + 1;
                     end if;
                  end loop;
                  Edge := Farther (Side, Edge, S.Run_Edges.Element (Low));
                  Next := Pixel_Type'Min (Next, S.Floats.Element (S.Runs.Element (Low)).Bottom);
               end if;
            end if;
            exit when Edges and then Met and then Last <= Last_Met;
            Last := Last - Size;
         end if;
      end loop;
   end Meet;

   --  Where the room in a band from Y down Height high next changes: the
   --  first bottom of the floats it meets, Pixel_Type'Last when none.
   function Next_Change
     (Area : Float_Area; Y, Height : Pixel_Type; Steps : in out Natural) return Pixel_Type
     with Local_Restrictions => (No_Secondary_Stack);

   function Next_Change
     (Area : Float_Area; Y, Height : Pixel_Type; Steps : in out Natural) return Pixel_Type
   is
      --  A float meets the band when its top is above this and the Y a
      --  line clears it at is below Y.
      Above  : constant Pixel_Type := Y + Pixel_Type'Max (Height, Slack) - Slack;
      Next   : Pixel_Type := Pixel_Type'Last;
      Unused : Pixel_Type := 0.0;
   begin
      for Side in Float_Side loop
         Meet (Area.Sides (Side), Side, Y, Above, False, Unused, Next, Steps);
      end loop;
      return Next;
   end Next_Change;

   procedure Reset (Area : out Float_Area) is
   begin
      Area := (others => <>);
   end Reset;

   procedure Move (Target : in out Float_Area; Source : in out Float_Area) is
   begin
      for Side in Float_Side loop
         declare
            T : Side_Floats renames Target.Sides (Side);
            S : Side_Floats renames Source.Sides (Side);
         begin
            Placed_Vectors.Move (T.Floats, S.Floats);
            Index_Vectors.Move (T.Runs, S.Runs);
            Pixel_Vectors.Move (T.Run_Edges, S.Run_Edges);
            T.Lowest := S.Lowest;
            S.Lowest := Pixel_Type'First;
         end;
      end loop;
      Target.Last_Top := Source.Last_Top;
      Source.Last_Top := Pixel_Type'First;
   end Move;

   function Is_Empty (Area : Float_Area) return Boolean is
     (Area.Sides (Float_Left).Floats.Is_Empty and then Area.Sides (Float_Right).Floats.Is_Empty);

   procedure Free_Range
     (Area        : Float_Area;
      Y, Height   : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Start, Stop : out Pixel_Type;
      Steps       : in out Natural)
   is
      --  A float meets the line when its top is above this and the Y a
      --  line clears it at is below Y.
      Above  : constant Pixel_Type := Y + Pixel_Type'Max (Height, Slack) - Slack;
      Unused : Pixel_Type := Pixel_Type'Last;
   begin
      Start := Left_Edge;
      Stop := Right_Edge;
      Meet (Area.Sides (Float_Left), Float_Left, Y, Above, True, Start, Unused, Steps);
      Meet (Area.Sides (Float_Right), Float_Right, Y, Above, True, Stop, Unused, Steps);
   end Free_Range;

   procedure Fit
     (Area        : Float_Area;
      Width       : Pixel_Type;
      Height      : Pixel_Type;
      Top         : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Y           : out Pixel_Type;
      Start, Stop : out Pixel_Type;
      Steps       : in out Natural)
   is
      Next : Pixel_Type;
   begin
      Y := Top;
      loop
         Free_Range (Area, Y, Height, Left_Edge, Right_Edge, Start, Stop, Steps);
         exit when Stop - Start >= Width;
         Next := Next_Change (Area, Y, Height, Steps);
         --  No float narrows it here: it is wider than the context,
         --  and goes at its edge.
         exit when Next = Pixel_Type'Last or else Next <= Y;
         Y := Next;
      end loop;
   end Fit;

   function Place
     (Area                  : in out Float_Area;
      Side                  : Float_Side;
      Width                 : Pixel_Type;
      Height                : Pixel_Type;
      Top                   : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Steps                 : in out Natural) return Rectangle
   is
      W : constant Pixel_Type := Pixel_Type'Max (0.0, Width);
      H : constant Pixel_Type := Pixel_Type'Max (0.0, Height);
      Y           : Pixel_Type;
      Start, Stop : Pixel_Type;
      Box         : Rectangle;
   begin
      Fit (Area, W, H, Pixel_Type'Max (Top, Area.Last_Top),
           Left_Edge, Pixel_Type'Max (Left_Edge, Right_Edge), Y, Start, Stop, Steps);
      Box := (X      => (case Side is
                            when Float_Left  => Start,
                            when Float_Right => Stop - W),
              Y      => Y,
              Width  => W,
              Height => H);
      --  The only way in: what Meet takes of the floats' order rests on
      --  every float going in here, no higher than Last_Top.
      Add (Area.Sides (Side), Side,
           (Top    => Box.Y,
            Bottom => Box.Y + Box.Height,
            Clear  => Box.Y + Box.Height - Slack,
            Edge   => (if Side = Float_Left then Box.X + Box.Width else Box.X)),
           Steps);
      Area.Last_Top := Y;
      return Box;
   end Place;

   function Clear_Y (Area : Float_Area; Side : Clear_Side; Top : Pixel_Type) return Pixel_Type is
     (case Side is
         when None         => Top,
         when Clears_Left  => Pixel_Type'Max (Top, Area.Sides (Float_Left).Lowest),
         when Clears_Right => Pixel_Type'Max (Top, Area.Sides (Float_Right).Lowest),
         when Both         =>
            Pixel_Type'Max (Top, Pixel_Type'Max (Area.Sides (Float_Left).Lowest,
                                                 Area.Sides (Float_Right).Lowest)));

   function Bottom (Area : Float_Area; Top : Pixel_Type := 0.0) return Pixel_Type is
     (Clear_Y (Area, Both, Top));

end Adi.HTML_Floats;
