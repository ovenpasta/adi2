pragma Ada_2022;

with Ada.Containers.Vectors;
with Adi.Core;        use Adi.Core;
with Adi.HTML_Floats; use Adi.HTML_Floats;
with Test_Support;    use Test_Support;

--  Floats in one context 600 wide: where they go, and the room they
--  leave lines and blocks beside them; the same answers as comparing
--  each float in turn, and the steps that takes with many floats.
procedure Html_Floats_Test is

   function Near (A, B : Pixel_Type) return Boolean is (abs (A - B) < 0.01);

   --  The steps the queries take.
   Steps : Natural := 0;


   --  Floats kept in a list and each compared in turn: the answers the
   --  area must give.
   package Model is
      type Placed is record
         Side : Float_Side;
         Box  : Rectangle;
      end record;
      package Placed_Vectors is new Ada.Containers.Vectors (Positive, Placed);
      type List is record
         Floats   : Placed_Vectors.Vector;
         Last_Top : Pixel_Type := Pixel_Type'First;
      end record;
      procedure Free_Range
        (M : List; Y, Height, Left_Edge, Right_Edge : Pixel_Type; Start, Stop : out Pixel_Type);
      procedure Fit
        (M : List; Width, Height, Top, Left_Edge, Right_Edge : Pixel_Type;
         Y, Start, Stop : out Pixel_Type);
      function Place
        (M : in out List; Side : Float_Side;
         Width, Height, Top, Left_Edge, Right_Edge : Pixel_Type) return Rectangle;
      function Clear_Y (M : List; Side : Clear_Side; Top : Pixel_Type) return Pixel_Type;
   end Model;

   package body Model is
      Slack : constant Pixel_Type := 0.01;

      function Overlaps (F : Placed; Y, Height : Pixel_Type) return Boolean is
        (F.Box.Y < Y + Pixel_Type'Max (Height, Slack) - Slack
         and then Y < F.Box.Y + F.Box.Height - Slack);

      procedure Free_Range
        (M : List; Y, Height, Left_Edge, Right_Edge : Pixel_Type; Start, Stop : out Pixel_Type) is
      begin
         Start := Left_Edge;
         Stop := Right_Edge;
         for F of M.Floats loop
            if Overlaps (F, Y, Height) then
               case F.Side is
                  when Left  => Start := Pixel_Type'Max (Start, F.Box.X + F.Box.Width);
                  when Right => Stop := Pixel_Type'Min (Stop, F.Box.X);
               end case;
            end if;
         end loop;
      end Free_Range;

      function Next_Change (M : List; Y, Height : Pixel_Type) return Pixel_Type is
         Next : Pixel_Type := Pixel_Type'Last;
      begin
         for F of M.Floats loop
            if Overlaps (F, Y, Height) and then F.Box.Y + F.Box.Height > Y then
               Next := Pixel_Type'Min (Next, F.Box.Y + F.Box.Height);
            end if;
         end loop;
         return (if Next = Pixel_Type'Last then Y else Next);
      end Next_Change;

      procedure Fit
        (M : List; Width, Height, Top, Left_Edge, Right_Edge : Pixel_Type;
         Y, Start, Stop : out Pixel_Type) is
      begin
         Y := Top;
         loop
            Free_Range (M, Y, Height, Left_Edge, Right_Edge, Start, Stop);
            exit when Stop - Start >= Width;
            declare
               Next : constant Pixel_Type := Next_Change (M, Y, Height);
            begin
               exit when Next <= Y;
               Y := Next;
            end;
         end loop;
      end Fit;

      function Place
        (M : in out List; Side : Float_Side;
         Width, Height, Top, Left_Edge, Right_Edge : Pixel_Type) return Rectangle
      is
         W : constant Pixel_Type := Pixel_Type'Max (0.0, Width);
         H : constant Pixel_Type := Pixel_Type'Max (0.0, Height);
         Y, Start, Stop : Pixel_Type;
         Box : Rectangle;
      begin
         Fit (M, W, H, Pixel_Type'Max (Top, M.Last_Top),
              Left_Edge, Pixel_Type'Max (Left_Edge, Right_Edge), Y, Start, Stop);
         Box := (X => (case Side is when Left => Start, when Right => Stop - W),
                 Y => Y, Width => W, Height => H);
         M.Floats.Append (Placed'(Side, Box));
         M.Last_Top := Y;
         return Box;
      end Place;

      function Clear_Y (M : List; Side : Clear_Side; Top : Pixel_Type) return Pixel_Type is
         Y : Pixel_Type := Top;
      begin
         if Side = None then
            return Top;
         end if;
         for F of M.Floats loop
            if Side = Both
              or else (Side = Left and then F.Side = Left)
              or else (Side = Right and then F.Side = Right)
            then
               Y := Pixel_Type'Max (Y, F.Box.Y + F.Box.Height);
            end if;
         end loop;
         return Y;
      end Clear_Y;
   end Model;

   --  A fixed sequence of pseudo-random numbers.
   Seed : Natural := 12_345;
   function Random (Below : Positive) return Natural is
   begin
      Seed := Natural ((Long_Long_Integer (Seed) * 1_103_515_245 + 12_345) mod 2 ** 31);
      return (Seed / 65_536) mod Below;
   end Random;

   --  Placements and queries drawn from sizes and positions that meet
   --  at edges, at rounding distance and past the context, checked
   --  against the model, the area moved away and back now and then.
   procedure Same_As_Model (Rounds : Positive; Floats_Each : Positive; What : String) is
      Widths  : constant array (0 .. 11) of Pixel_Type :=
        [0.0, 0.5, 1.0, 7.0, 10.0, 33.3, 100.0, 250.0, 599.0, 600.0, 700.0, -5.0];
      Heights : constant array (0 .. 9) of Pixel_Type :=
        [0.0, 0.005, 0.01, 0.02, 1.0, 9.99, 10.0, 16.0, 40.0, 333.0];
      Area, Other : Float_Area;
      M       : Model.List;
      Mismatch : Natural := 0;
      Checks  : Natural := 0;

      --  A Y near what the floats already reach.
      function Some_Y return Pixel_Type is
      begin
         if not M.Floats.Is_Empty and then Random (3) > 0 then
            declare
               F : constant Model.Placed := M.Floats (1 + Random (Natural (M.Floats.Length)));
               Near_Edges : constant array (0 .. 7) of Pixel_Type :=
                 [F.Box.Y, F.Box.Y + F.Box.Height, F.Box.Y + F.Box.Height - 0.01,
                  F.Box.Y + F.Box.Height - 0.005, F.Box.Y - 0.01, F.Box.Y + 0.005,
                  F.Box.Y - 16.0, F.Box.Y + 3.0];
            begin
               return Near_Edges (Random (8));
            end;
         end if;
         return Pixel_Type (Random (400)) * 0.25 - 20.0;
      end Some_Y;

      procedure Edges (L, R : out Pixel_Type) is
      begin
         case Random (6) is
            when 0      => L := 100.0; R := 300.0;
            when 1      => L := 50.0;  R := 20.0;
            when 2      => L := -40.0; R := 560.0;
            when others => L := 0.0;   R := 600.0;
         end case;
      end Edges;
   begin
      for Round in 1 .. Rounds loop
         Reset (Area);
         M := (others => <>);
         for K in 1 .. Floats_Each loop
            declare
               L, R : Pixel_Type;
            begin
               Edges (L, R);
               case Random (10) is
                  when 0 .. 3 =>
                     declare
                        Side : constant Float_Side := (if Random (3) = 0 then Right else Left);
                        W    : constant Pixel_Type := Widths (Random (12));
                        H    : constant Pixel_Type := Heights (Random (10));
                        Top  : constant Pixel_Type := Some_Y;
                        Got  : constant Rectangle := Place (Area, Side, W, H, Top, L, R, Steps);
                        Want : constant Rectangle := Model.Place (M, Side, W, H, Top, L, R);
                     begin
                        Checks := Checks + 1;
                        if Got /= Want then
                           Mismatch := Mismatch + 1;
                        end if;
                     end;
                  when 4 .. 6 =>
                     declare
                        Y  : constant Pixel_Type := Some_Y;
                        H  : constant Pixel_Type := Heights (Random (10));
                        S1, E1, S2, E2 : Pixel_Type;
                     begin
                        Free_Range (Area, Y, H, L, R, S1, E1, Steps);
                        Model.Free_Range (M, Y, H, L, R, S2, E2);
                        Checks := Checks + 1;
                        if S1 /= S2 or else E1 /= E2 then
                           Mismatch := Mismatch + 1;
                        end if;
                     end;
                  when 7 | 8 =>
                     declare
                        Top : constant Pixel_Type := Some_Y;
                        W   : constant Pixel_Type := Widths (Random (12));
                        H   : constant Pixel_Type := Heights (Random (10));
                        Y1, S1, E1, Y2, S2, E2 : Pixel_Type;
                     begin
                        Fit (Area, W, H, Top, L, R, Y1, S1, E1, Steps);
                        Model.Fit (M, W, H, Top, L, R, Y2, S2, E2);
                        Checks := Checks + 1;
                        if Y1 /= Y2 or else S1 /= S2 or else E1 /= E2 then
                           Mismatch := Mismatch + 1;
                        end if;
                     end;
                  when others =>
                     declare
                        Top  : constant Pixel_Type := Some_Y;
                        Side : constant Clear_Side := Clear_Side'Val (Random (4));
                     begin
                        Checks := Checks + 1;
                        if Clear_Y (Area, Side, Top) /= Model.Clear_Y (M, Side, Top)
                          or else Bottom (Area, Top) /= Model.Clear_Y (M, Both, Top)
                          or else Is_Empty (Area) /= M.Floats.Is_Empty
                        then
                           Mismatch := Mismatch + 1;
                        end if;
                        if Random (4) = 0 then
                           Move (Other, Area);
                           if not Is_Empty (Area) then
                              Mismatch := Mismatch + 1;
                           end if;
                           Move (Area, Other);
                        end if;
                     end;
               end case;
            end;
         end loop;
      end loop;
      Assert (Mismatch = 0 and then Checks >= Rounds * Floats_Each,
              What & ":" & Mismatch'Image & " of" & Checks'Image & " answers differ");
   end Same_As_Model;

   --  The base 2 logarithm of N, rounded up.
   function Log_2 (N : Positive) return Natural is
      L : Natural := 0;
   begin
      while 2 ** L < N loop
         L := L + 1;
      end loop;
      return L;
   end Log_2;

   --  The steps N floats in rows take to place and to find the room of
   --  a line beside every one: a few times the logarithm of N for each.
   procedure Steps_Grow_Slowly
     (N : Positive; Width, Height : Pixel_Type; Right_Every : Natural; Line_H : Pixel_Type;
      What : String)
   is
      Area : Float_Area;
      Box  : Rectangle;
      S, E : Pixel_Type;
      Taken : Natural := 0;
   begin
      Reset (Area);
      for I in 1 .. N loop
         Box := Place (Area, (if Right_Every > 0 and then I mod Right_Every = 0 then Right else Left),
                       Width + Pixel_Type (I mod 7), Height + Pixel_Type (I mod 5), 0.0, 0.0, 600.0,
                       Taken);
         Free_Range (Area, Box.Y, Line_H, 0.0, 600.0, S, E, Taken);
         Free_Range (Area, Box.Y - Line_H, Line_H, 0.0, 600.0, S, E, Taken);
      end loop;
      Assert (Taken <= 16 * Log_2 (N) * N, What & ":" & Taken'Image & " steps for" & N'Image & " floats");
   end Steps_Grow_Slowly;

   --  N pairs of floats of no width at one top, a tall one, each
   --  shorter than the one before, and one a pixel high, then one wider
   --  than the context: it goes below them all, passing each bottom on
   --  the way, each found in about the square of the logarithm of N.
   --  With Model, where it goes is checked against the model too.
   procedure Wide_After_Pairs (N : Positive; With_Model : Boolean; What : String) is
      Area : Float_Area;
      M    : Model.List;
      Got, Want : Rectangle;
      Taken : Natural := 0;
      Same  : Boolean := True;
   begin
      Reset (Area);
      for I in 1 .. 2 * N loop
         declare
            H : constant Pixel_Type := (if I mod 2 = 1 then 100_000.0 - Pixel_Type (I) else 1.0);
         begin
            Got := Place (Area, Left, 0.0, H, 0.0, 0.0, 600.0, Steps);
            if With_Model then
               Want := Model.Place (M, Left, 0.0, H, 0.0, 0.0, 600.0);
            end if;
            Same := Same and then Got.Y = 0.0 and then (not With_Model or else Got = Want);
         end;
      end loop;
      Assert (Same, What & ": the floats of no width all go at the top");
      Got := Place (Area, Left, 601.0, 5.0, 0.0, 0.0, 600.0, Taken);
      Assert (Got.Y = 100_000.0 - 1.0, What & ": it goes below them all:" & Got.Y'Image);
      Assert (Taken <= N * (Log_2 (2 * N) + 1) ** 2,
              What & ":" & Taken'Image & " steps beside" & Natural'(2 * N)'Image & " floats");
      if With_Model then
         Want := Model.Place (M, Left, 601.0, 5.0, 0.0, 0.0, 600.0);
         Assert (Got = Want, What & ": as the model places it");
      end if;
   end Wide_After_Pairs;

   --  Floats that a line meets interleaved, in placement order, with
   --  floats it passed long ago: the room of each line is found in about
   --  the logarithm of their number, not by looking at each.
   procedure Interleaved_Steps (N : Positive; Width : Pixel_Type; What : String) is
      Area : Float_Area;
      Tall, Short : Rectangle;
      S, E : Pixel_Type;
      Taken, Line : Natural := 0;
      Y    : Pixel_Type := 0.0;
   begin
      Reset (Area);
      for I in 1 .. N loop
         Tall := Place (Area, Left, Width, 99_999.0, Y, 0.0, 600.0, Taken);
         Short := Place (Area, Left, Width, 1.0, Y, 0.0, 600.0, Taken);
         Y := Pixel_Type'Max (Tall.Y, Short.Y) + 16.0;
         Taken := 0;
         Free_Range (Area, Y, 16.0, 0.0, 600.0, S, E, Taken);
         Line := Natural'Max (Line, Taken);
      end loop;
      Assert (Line <= (Log_2 (2 * N) + 1) ** 2, What & ": a line took" & Line'Image & " steps beside" & Natural'(2 * N)'Image & " floats");
   end Interleaved_Steps;

   procedure Box_Is (Got : Rectangle; X, Y, W, H : Pixel_Type; What : String) is
   begin
      Assert (Near (Got.X, X) and then Near (Got.Y, Y)
              and then Near (Got.Width, W) and then Near (Got.Height, H),
              What & ": got" & Got.X'Image & Got.Y'Image & Got.Width'Image & Got.Height'Image);
   end Box_Is;

   procedure Room_Is
     (Area : Float_Area; Y, H : Pixel_Type; Start, Stop : Pixel_Type; What : String)
   is
      S, E : Pixel_Type;
   begin
      Free_Range (Area, Y, H, 0.0, 600.0, S, E, Steps);
      Assert (Near (S, Start) and then Near (E, Stop), What & ": got" & S'Image & E'Image);
   end Room_Is;

   Area : Float_Area;
begin
   Start_Suite ("HTML Floats Test");

   Section ("no floats");
   Reset (Area);
   Assert (Is_Empty (Area), "a new area holds no floats");
   Room_Is (Area, 0.0, 16.0, 0.0, 600.0, "a line has the whole width");
   Assert (Near (Bottom (Area, 12.0), 12.0), "the bottom of none is the top given");
   Assert (Near (Clear_Y (Area, Both, 5.0), 5.0), "clearing nothing moves nothing");

   Section ("a float and the lines beside it");
   Box_Is (Place (Area, Left, 100.0, 50.0, 0.0, 0.0, 600.0, Steps), 0.0, 0.0, 100.0, 50.0, "a left float at the left edge");
   Room_Is (Area, 10.0, 16.0, 100.0, 600.0, "a line beside it starts after it");
   Room_Is (Area, 45.0, 16.0, 100.0, 600.0, "a line reaching past its bottom still meets it");
   Room_Is (Area, 50.0, 16.0, 0.0, 600.0, "a line below it has the whole width");

   Section ("floats on both sides, and stacking");
   Box_Is (Place (Area, Right, 200.0, 30.0, 0.0, 0.0, 600.0, Steps), 400.0, 0.0, 200.0, 30.0, "a right float at the right edge");
   Room_Is (Area, 10.0, 16.0, 100.0, 400.0, "a line between them");
   Box_Is (Place (Area, Left, 100.0, 20.0, 0.0, 0.0, 600.0, Steps), 100.0, 0.0, 100.0, 20.0,
           "a second left float beside the first");
   Room_Is (Area, 5.0, 10.0, 200.0, 400.0, "the line narrows to what both leave");

   Section ("a float too wide for the room moves down");
   --  At 0 only 200 is free, at 20 300, at 30 500.
   Box_Is (Place (Area, Left, 350.0, 10.0, 0.0, 0.0, 600.0, Steps), 100.0, 30.0, 350.0, 10.0,
           "it goes where it first fits");
   Box_Is (Place (Area, Right, 50.0, 10.0, 0.0, 0.0, 600.0, Steps), 550.0, 30.0, 50.0, 10.0,
           "and a later float goes no higher than it");

   Section ("clear");
   Assert (Near (Clear_Y (Area, Left, 0.0), 50.0), "clear left is below the lowest left float");
   Assert (Near (Clear_Y (Area, Right, 0.0), 40.0), "clear right is below the lowest right float");
   Assert (Near (Clear_Y (Area, Both, 0.0), 50.0), "clear both is below them all");
   Assert (Near (Clear_Y (Area, Both, 70.0), 70.0), "content already below stays");
   Assert (Near (Bottom (Area), 50.0), "the bottom is the lowest float's");

   Section ("a box that may not overlap floats");
   declare
      Y, S, E : Pixel_Type;
   begin
      --  40 high, it meets the floats at 30 too: the first room is at 40.
      Fit (Area, 250.0, 40.0, 0.0, 0.0, 600.0, Y, S, E, Steps);
      Assert (Near (Y, 40.0) and then Near (S, 100.0),
              "it goes beside them where it fits:" & Y'Image & S'Image);
      Fit (Area, 250.0, 5.0, 0.0, 0.0, 600.0, Y, S, E, Steps);
      Assert (Near (Y, 20.0) and then Near (S, 100.0) and then Near (E, 400.0),
              "a shorter one fits higher:" & Y'Image & S'Image);
      Fit (Area, 800.0, 40.0, 0.0, 0.0, 600.0, Y, S, E, Steps);
      Assert (Near (Y, 50.0) and then Near (S, 0.0) and then Near (E, 600.0),
              "one wider than the context goes below them all:" & Y'Image);
   end;

   Section ("a float wider than the context");
   Reset (Area);
   Box_Is (Place (Area, Left, 100.0, 20.0, 0.0, 0.0, 600.0, Steps), 0.0, 0.0, 100.0, 20.0, "a float first");
   Box_Is (Place (Area, Left, 700.0, 10.0, 0.0, 0.0, 600.0, Steps), 0.0, 20.0, 700.0, 10.0,
           "a wider one goes at the edge, below what it would meet");

   Box_Is (Place (Area, Right, 650.0, 10.0, 0.0, 0.0, 600.0, Steps), -50.0, 30.0, 650.0, 10.0,
           "a wider right float overflows the left edge");

   Section ("degenerate sizes and edges");
   Reset (Area);
   Box_Is (Place (Area, Left, 100.0, 0.0, 0.0, 0.0, 600.0, Steps), 0.0, 0.0, 100.0, 0.0, "a float of no height");
   Room_Is (Area, 0.0, 16.0, 0.0, 600.0, "narrows no line");
   Box_Is (Place (Area, Right, -20.0, 10.0, 0.0, 0.0, 600.0, Steps), 600.0, 0.0, 0.0, 10.0,
           "a negative width counts as zero");
   Box_Is (Place (Area, Left, 100.0, 30.0, 0.0, 0.0, 600.0, Steps), 0.0, 0.0, 100.0, 30.0, "a float");
   Room_Is (Area, 30.0 - 0.001, 16.0, 0.0, 600.0, "a line ending at its bottom, give or take rounding, is clear");
   Assert (Near (Clear_Y (Area, None, 3.0), 3.0), "clear: none moves nothing");
   declare
      Y, S, E : Pixel_Type;
   begin
      Fit (Area, 50.0, 10.0, 0.0, 120.0, 300.0, Y, S, E, Steps);
      Assert (Near (Y, 0.0) and then Near (S, 120.0) and then Near (E, 300.0),
              "Fit keeps to the edges it is given");
   end;

   Section ("containing blocks");
   Reset (Area);
   Box_Is (Place (Area, Left, 50.0, 20.0, 0.0, 100.0, 300.0, Steps), 100.0, 0.0, 50.0, 20.0,
           "a float goes at its own block's edge");
   Room_Is (Area, 0.0, 10.0, 150.0, 600.0, "and narrows the lines of the whole context");
   Reset (Area);
   Box_Is (Place (Area, Right, 10.0, 10.0, 0.0, 50.0, 20.0, Steps), 40.0, 0.0, 10.0, 10.0,
           "a right edge left of the left one is the left one");

   Section ("the same answers as comparing each float");
   Same_As_Model (Rounds => 400, Floats_Each => 60, What => "short runs");
   Same_As_Model (Rounds => 40, Floats_Each => 600, What => "longer runs");
   Same_As_Model (Rounds => 6, Floats_Each => 3_000, What => "long runs");

   Section ("steps with many floats");
   Steps_Grow_Slowly (40_000, 10.0, 0.0, 0, 16.0, "40,000 short left floats");
   Steps_Grow_Slowly (40_000, 10.0, 12.0, 0, 16.0, "40,000 left floats in rows");
   Steps_Grow_Slowly (40_000, 10.0, 12.0, 3, 16.0, "40,000 floats on both sides in rows");
   Steps_Grow_Slowly (40_000, 650.0, 12.0, 2, 16.0, "40,000 floats wider than the context");
   Interleaved_Steps (20_000, 0.0, "tall floats of no width between short ones");
   Interleaved_Steps (300, 1.0, "tall and short floats a pixel wide");
   Wide_After_Pairs (300, True, "a float wider than the context after 600 of no width");
   Wide_After_Pairs (8_000, False, "a float wider than the context after 16,000 of no width");

   Finish;
end Html_Floats_Test;
