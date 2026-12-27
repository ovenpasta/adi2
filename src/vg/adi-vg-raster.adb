--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT AND FTL
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).
--  Ported from FreeType by way of plutovg, Copyright 2000-2014 David
--  Turner, Robert Wilhelm, and Werner Lemberg (FTL).

pragma Ada_2022;

package body Adi.VG.Raster with SPARK_Mode is

   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_64;

   One : constant Fixed := 256;

   --  Across, and down, a canvas and a pixel around it.
   subtype Near is Fixed range -One .. (Fixed (Side'Last) + 1) * One;
   --  Down a pixel.
   subtype Part is Fixed range 0 .. One;

   function Pixel (V : Position) return Row is ((V - V mod One) / One)
     with Inline;

   procedure Free (Work : in out Workspace) is
   begin
      Cell_Buffers.Free (Work.Table.Cells);
      Row_Buffers.Free (Work.Table.Rows);
      Strokes.Free (Work.Pen);
      Paths.Free (Work.Outline);
   end Free;

   -----------
   -- Cells --
   -----------

   --  No rows but the canvas's, and what is left of it in column -1, are
   --  recorded; what is right of it covers nothing.
   procedure Record_Cell (T : in out Cell_Table)
     with Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Record_Cell (T : in out Cell_Table) is
      X    : constant Column := T.X;
      Seen : Integer range -2 .. Side'Last := -2;
      Left : Natural := 0;
      Here : Natural;
      Line : Positive;
   begin
      if T.Y not in 0 .. Fixed (T.Rows.Count) - 1
        or else X >= Fixed (T.Width)
        or else T.Cells.Count = Cell_Buffers.Size'Last
      then
         return;
      end if;
      Line := Positive (T.Y + 1);
      Here := T.Rows.Data (Line);
      while Here in 1 .. T.Cells.Count
        and then T.Cells.Data (Here).X in Seen + 1 .. Integer (X) - 1
      loop
         pragma Loop_Invariant (Left <= T.Cells.Count);
         pragma Loop_Variant (Increases => Seen);
         Seen := T.Cells.Data (Here).X;
         Left := Here;
         Here := T.Cells.Data (Here).Next;
      end loop;
      if Here in 1 .. T.Cells.Count
        and then T.Cells.Data (Here).X = Integer (X)
      then
         T.Cells.Data (Here).Cover := T.Cells.Data (Here).Cover + T.Cover;
         T.Cells.Data (Here).Area := T.Cells.Data (Here).Area + T.Area;
      else
         Cell_Buffers.Append
           (T.Cells, (Integer (X), Here, T.Cover, T.Area));
         if Left = 0 then
            T.Rows.Data (Line) := T.Cells.Count;
            T.First_Row := Positive'Min (T.First_Row, Line);
            T.Last_Row := Natural'Max (T.Last_Row, Line);
         else
            T.Cells.Data (Left).Next := T.Cells.Count;
         end if;
      end if;
   end Record_Cell;

   procedure Set_Cell (T : in out Cell_Table; X, Y : Row)
     with Inline, Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Set_Cell (T : in out Cell_Table; X, Y : Row) is
      To : constant Column := Fixed'Max (-1, Fixed'Min (X, Fixed (T.Width)));
   begin
      if To /= T.X or else Y /= T.Y then
         if T.Cover /= 0 or else T.Area /= 0 then
            Record_Cell (T);
            T.Cover := 0;
            T.Area := 0;
         end if;
         T.X := To;
         T.Y := Y;
      end if;
   end Set_Cell;

   --  An edge going Down within the pixel, X being the sum of its ends'
   --  distances from the left side.
   procedure Add (T : in out Cell_Table; X : Fixed; Down : Sum)
     with Inline,
          Pre  => X in 0 .. 2 * One,
          Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Add (T : in out Cell_Table; X : Fixed; Down : Sum) is
   begin
      T.Cover := T.Cover + Down;
      T.Area := T.Area + Sum (X) * Down;
   end Add;

   -----------
   -- Lines --
   -----------

   --  Quotient rounded down.
   procedure Divide
     (Dividend, Divisor : Fixed; Quotient, Remainder : out Fixed)
     with Inline,
          Pre  => Dividend in -2 ** 40 .. 2 ** 40 and then Divisor > 0,
          Post => Remainder in 0 .. Divisor - 1
            and then abs Quotient <= 2 ** 40 + 1;

   procedure Divide
     (Dividend, Divisor : Fixed; Quotient, Remainder : out Fixed) is
   begin
      Quotient := Dividend / Divisor;
      Remainder := Dividend rem Divisor;
      if Remainder < 0 then
         Quotient := Quotient - 1;
         Remainder := Remainder + Divisor;
      end if;
   end Divide;

   --  From (X1, Y1) to (X2, Y2) in row Line, the Y's from its top.
   procedure Draw_In_Row
     (T : in out Cell_Table; Line : Row; X1 : Near; Y1 : Part; X2 : Near;
      Y2 : Part)
     with Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Draw_In_Row
     (T : in out Cell_Table; Line : Row; X1 : Near; Y1 : Part; X2 : Near;
      Y2 : Part)
   is
      Last  : constant Row := Pixel (X2);
      X     : Row := Pixel (X1);
      Left  : Sum;
      Enter : Part := X1 mod One;
      Leave : constant Part := (if X2 > X1 then One else 0);
      Step  : constant Fixed := (if X2 > X1 then 1 else -1);
      DX    : constant Fixed := abs (X2 - X1);
      DY    : constant Fixed := Y2 - Y1;
      Down, Error, Slope, Rest : Fixed;
   begin
      if DY = 0 then
         Set_Cell (T, Last, Line);
         return;
      end if;
      Left := Sum'Mod (DY);
      if X /= Last then
         Divide (abs (Leave - Enter) * DY, DX, Down, Error);
         Add (T, Enter + Leave, Sum'Mod (Down));
         Left := Left - Sum'Mod (Down);
         X := X + Step;
         Set_Cell (T, X, Line);
         if X /= Last then
            Divide (One * DY, DX, Slope, Rest);
            loop
               pragma Loop_Invariant (T.Rows.Count = T.Rows.Count'Loop_Entry);
               pragma Loop_Invariant (Error in 0 .. DX - 1);
               pragma Loop_Invariant
                 (if Step = 1 then X in -1 .. Last - 1
                  else X in Last + 1 .. Near'Last);
               pragma Loop_Variant (Decreases => abs (Last - X));
               Down := Slope;
               Error := Error + Rest;
               if Error >= DX then
                  Error := Error - DX;
                  Down := Down + 1;
               end if;
               Add (T, One, Sum'Mod (Down));
               Left := Left - Sum'Mod (Down);
               X := X + Step;
               Set_Cell (T, X, Line);
               exit when X = Last;
            end loop;
         end if;
         Enter := One - Leave;
      end if;
      Add (T, Enter + X2 mod One, Left);
   end Draw_In_Row;

   --  A line within a pixel of the canvas, from the current cell on.
   procedure Draw (T : in out Cell_Table; X1, Y1, X2, Y2 : Near)
     with Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Draw (T : in out Cell_Table; X1, Y1, X2, Y2 : Near) is
      Last  : constant Row := Pixel (Y2);
      Line  : Row := Pixel (Y1);
      Enter : constant Part := Y1 mod One;
      DX    : constant Fixed := X2 - X1;
      DY    : constant Fixed := abs (Y2 - Y1);
      Leave : constant Part := (if Y2 > Y1 then One else 0);
      Step  : constant Fixed := (if Y2 > Y1 then 1 else -1);

      --  Rounding leaves none out of it.
      function Within (V : Fixed) return Near is
        (Fixed'Max (Near'First, Fixed'Min (V, Near'Last)));

      X, To_X : Near;
      Twice   : Fixed;
      Across, Error, Slope, Rest : Fixed;
   begin
      if Line = Last then
         Draw_In_Row (T, Line, X1, Enter, X2, Y2 mod One);
      elsif DX = 0 then
         Twice := 2 * (X1 mod One);
         Add (T, Twice, Sum'Mod (Leave - Enter));
         loop
            pragma Loop_Invariant (T.Rows.Count = T.Rows.Count'Loop_Entry);
            pragma Loop_Invariant
              (if Step = 1 then Line in -1 .. Last - 1
               else Line in Last + 1 .. Near'Last);
            pragma Loop_Variant (Decreases => abs (Last - Line));
            Line := Line + Step;
            Set_Cell (T, Pixel (X1), Line);
            exit when Line = Last;
            Add (T, Twice, Sum'Mod (Step * One));
         end loop;
         Add (T, Twice, Sum'Mod (Y2 mod One - (One - Leave)));
      else
         Divide (abs (Leave - Enter) * DX, DY, Across, Error);
         X := Within (X1 + Across);
         Draw_In_Row (T, Line, X1, Enter, X, Leave);
         Line := Line + Step;
         Set_Cell (T, Pixel (X), Line);
         if Line /= Last then
            Divide (One * DX, DY, Slope, Rest);
            loop
               pragma Loop_Invariant (T.Rows.Count = T.Rows.Count'Loop_Entry);
               pragma Loop_Invariant (Error in 0 .. DY - 1);
               pragma Loop_Invariant
                 (if Step = 1 then Line in -1 .. Last - 1
                  else Line in Last + 1 .. Near'Last);
               pragma Loop_Variant (Decreases => abs (Last - Line));
               Across := Slope;
               Error := Error + Rest;
               if Error >= DY then
                  Error := Error - DY;
                  Across := Across + 1;
               end if;
               To_X := Within (X + Across);
               Draw_In_Row (T, Line, X, One - Leave, To_X, Leave);
               X := To_X;
               Line := Line + Step;
               Set_Cell (T, Pixel (X), Line);
               exit when Line = Last;
            end loop;
         end if;
         Draw_In_Row (T, Line, X, One - Leave, X2, Y2 mod One);
      end if;
   end Draw;

   --------------
   -- Clipping --
   --------------

   --  Lines are cut a pixel out of the canvas, where the cut's rounding
   --  does not show.
   function Right_Edge (T : Cell_Table) return Near is
     ((Fixed (T.Width) + 1) * One) with Inline;
   function Bottom_Edge (T : Cell_Table) return Near is
     ((Fixed (T.Height) + 1) * One) with Inline;

   function Is_Inside (T : Cell_Table; P : Vector) return Boolean is
     (P.X in -One .. Right_Edge (T) and then P.Y in -One .. Bottom_Edge (T))
     with Inline;

   --  How far from From to To, when going from Other_From to Other_To is
   --  at At_Other. In doubles: exact below 2 ** 18 pixels.
   function Cut
     (From, To, At_Other, Other_From, Other_To : Position) return Position
     with Pre  => Other_From /= Other_To,
          Post => Cut'Result in Fixed'Min (From, To) .. Fixed'Max (From, To);

   function Cut
     (From, To, At_Other, Other_From, Other_To : Position) return Position
   is
      subtype Real is Long_Float range -2.0 ** 59 .. 2.0 ** 59;
      Way     : constant Real := Long_Float (To - From);
      Done    : constant Real := Long_Float (At_Other - Other_From);
      Other   : constant Real := Long_Float (Other_To - Other_From);
      Product : constant Long_Float := Done * Way;
      Moved   : constant Real :=
        Long_Float'Max (Real'First, Long_Float'Min (Product / Other, Real'Last));
   begin
      return Fixed'Max (Fixed'Min (From, To),
                        Fixed'Min (Fixed'Max (From, To), From + Fixed (Moved)));
   end Cut;

   --  A line in the columns drawn: its part in the rows drawn.
   procedure Draw_Rows
     (T : in out Cell_Table; X1 : Near; Y1 : Position; X2 : Near; Y2 : Position)
     with Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Draw_Rows
     (T : in out Cell_Table; X1 : Near; Y1 : Position; X2 : Near; Y2 : Position)
   is
      Bottom : constant Near := Bottom_Edge (T);
      To_1   : constant Near := Fixed'Max (-One, Fixed'Min (Y1, Bottom));
      To_2   : constant Near := Fixed'Max (-One, Fixed'Min (Y2, Bottom));
      From   : Near := X1;
      To     : Near := X2;
   begin
      if (Y1 < -One and then Y2 < -One)
        or else (Y1 > Bottom and then Y2 > Bottom)
      then
         return;
      end if;
      if To_1 /= Y1 then
         From := Cut (X1, X2, To_1, Y1, Y2);
      end if;
      if To_2 /= Y2 then
         To := Cut (X1, X2, To_2, Y1, Y2);
      end if;
      Set_Cell (T, Pixel (From), Pixel (To_1));
      Draw (T, From, To_1, To, To_2);
   end Draw_Rows;

   --  Any line. What is left of the canvas goes along its left side, for
   --  the pixels right of it to count.
   procedure Draw_Clipped (T : in out Cell_Table; A, B : Vector)
     with Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Draw_Clipped (T : in out Cell_Table; A, B : Vector) is
      Left   : constant Near := -One;
      Right  : constant Near := Right_Edge (T);
      Bottom : constant Near := Bottom_Edge (T);
      X1     : constant Near := Fixed'Max (Left, Fixed'Min (A.X, Right));
      X2     : constant Near := Fixed'Max (Left, Fixed'Min (B.X, Right));
      Y1     : Position := A.Y;
      Y2     : Position := B.Y;
   begin
      if (A.Y < -One and then B.Y < -One)
        or else (A.Y > Bottom and then B.Y > Bottom)
        or else (A.X > Right and then B.X > Right)
      then
         return;
      elsif A.X < Left and then B.X < Left then
         Draw_Rows (T, Left, A.Y, Left, B.Y);
         return;
      end if;
      if X1 /= A.X then
         Y1 := Cut (A.Y, B.Y, X1, A.X, B.X);
      end if;
      if X2 /= B.X then
         Y2 := Cut (A.Y, B.Y, X2, A.X, B.X);
      end if;
      if A.X < Left then
         Draw_Rows (T, Left, A.Y, Left, Y1);
      end if;
      Draw_Rows (T, X1, Y1, X2, Y2);
      if B.X < Left then
         Draw_Rows (T, Left, Y2, Left, B.Y);
      end if;
   end Draw_Clipped;

   procedure Draw_Line (T : in out Cell_Table; From : in out Vector; To : Vector)
     with Inline, Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Draw_Line (T : in out Cell_Table; From : in out Vector; To : Vector)
   is
   begin
      if Is_Inside (T, From) and then Is_Inside (T, To) then
         Draw (T, From.X, From.Y, To.X, To.Y);
      else
         Draw_Clipped (T, From, To);
      end if;
      From := To;
   end Draw_Line;

   ------------
   -- Curves --
   ------------

   --  Whether the curve is all on one side of the canvas.
   function Is_Hidden (T : Cell_Table; P0, P1, P2, P3 : Vector) return Boolean
   is
     ((P0.X < -One and then P1.X < -One and then P2.X < -One
       and then P3.X < -One)
      or else
        (P0.Y < -One and then P1.Y < -One and then P2.Y < -One
         and then P3.Y < -One)
      or else
        (P0.X > Right_Edge (T) and then P1.X > Right_Edge (T)
         and then P2.X > Right_Edge (T) and then P3.X > Right_Edge (T))
      or else
        (P0.Y > Bottom_Edge (T) and then P1.Y > Bottom_Edge (T)
         and then P2.Y > Bottom_Edge (T) and then P3.Y > Bottom_Edge (T)));

   --  Whether the line from P0 to P3 will do.
   function Is_Flat (P0, P1, P2, P3 : Vector) return Boolean is
      --  No product of two shorter ones overflows. A control point farther
      --  out than the longest chord never makes a flat curve.
      Max_Chord : constant := 2 ** 23;
      subtype Offset is Fixed range -4 * Max_Chord .. 4 * Max_Chord;

      DX     : constant Fixed := P3.X - P0.X;
      DY     : constant Fixed := P3.Y - P0.Y;
      Length : constant Fixed :=
        Fixed'Max (abs DX, abs DY) + 3 * Fixed'Min (abs DX, abs DY) / 8;

      --  Near the chord, and between its ends.
      function Is_Close (DX, DY, X, Y : Offset) return Boolean is
        (abs (DY * X - DX * Y) <= Length * (One / 6)
         and then X * (X - DX) + Y * (Y - DY) <= 0)
        with Pre => Length in 0 .. Max_Chord;
   begin
      return Length < Max_Chord
        and then P1.X - P0.X in Offset and then P1.Y - P0.Y in Offset
        and then P2.X - P0.X in Offset and then P2.Y - P0.Y in Offset
        and then Is_Close (DX, DY, P1.X - P0.X, P1.Y - P0.Y)
        and then Is_Close (DX, DY, P2.X - P0.X, P2.Y - P0.Y);
   end Is_Flat;

   function Half (L, R : Vector) return Vector is
     (((L.X + R.X) / 2, (L.Y + R.Y) / 2)) with Inline;

   --  The curve from From to P3, halved until flat; see Hain, "Rapid
   --  Termination Evaluation for Recursive Subdivision of Bezier Curves".
   procedure Draw_Curve
     (T : in out Cell_Table; From : in out Vector; P1, P2, P3 : Vector)
     with Post => T.Rows.Count = T.Rows.Count'Old;

   procedure Draw_Curve
     (T : in out Cell_Table; From : in out Vector; P1, P2, P3 : Vector)
   is
      --  Pieces looked at: past it the rest is a line.
      Max_Pieces : constant := 2 ** 17;

      Clipped : constant Boolean :=
        not (Is_Inside (T, From) and then Is_Inside (T, P1)
             and then Is_Inside (T, P2) and then Is_Inside (T, P3));

      Base : Positive range 1 .. 3 * Max_Depth + 1 := 1;
   begin
      T.Curves (1) := P3;
      T.Curves (2) := P2;
      T.Curves (3) := P1;
      T.Curves (4) := From;
      for Piece in 1 .. Max_Pieces loop
         pragma Loop_Invariant (T.Rows.Count = T.Rows.Count'Loop_Entry);
         declare
            C0 : constant Vector := T.Curves (Base);
            C1 : constant Vector := T.Curves (Base + 1);
            C2 : constant Vector := T.Curves (Base + 2);
            C3 : constant Vector := T.Curves (Base + 3);
         begin
            if Base > 3 * Max_Depth - 2
              or else (Clipped and then Is_Hidden (T, C0, C1, C2, C3))
              or else Is_Flat (C0, C1, C2, C3)
            then
               Draw_Line (T, From, C0);
               if Base <= 3 then
                  return;
               end if;
               Base := Base - 3;
            else
               declare
                  Middle : constant Vector := Half (C1, C2);
                  L1     : constant Vector := Half (C0, C1);
                  R2     : constant Vector := Half (C3, C2);
                  L2     : constant Vector := Half (L1, Middle);
                  R1     : constant Vector := Half (R2, Middle);
               begin
                  T.Curves (Base + 1) := L1;
                  T.Curves (Base + 2) := L2;
                  T.Curves (Base + 3) := Half (L2, R1);
                  T.Curves (Base + 4) := R1;
                  T.Curves (Base + 5) := R2;
                  T.Curves (Base + 6) := C3;
                  Base := Base + 3;
               end;
            end if;
         end;
      end loop;
      Draw_Line (T, From, P3);
   end Draw_Curve;

   -----------
   -- Spans --
   -----------

   function Coverage
     (Area : Sum; Rule : Fill_Rule) return Interfaces.Unsigned_8
   is
      Signed : constant Sum := Interfaces.Shift_Right_Arithmetic (Area, 9);
      C      : Sum := (if Signed >= 2 ** 63 then -Signed else Signed);
   begin
      if Rule = Even_Odd then
         C := C and 511;
         if C > 256 then
            C := 512 - C;
         end if;
      end if;
      return Interfaces.Unsigned_8 (Sum'Min (C, 255));
   end Coverage;

   --  Pixels X .. Stop - 1 of a row, none when Coverage is 0.
   type Run is record
      X, Stop  : Side := 0;
      Coverage : Interfaces.Unsigned_8 := 0;
   end record;

   function Is_Whole (R : Run) return Boolean is
     (R.Coverage = 0 or else R.X < R.Stop);

   procedure End_Run
     (R : in out Run; Y : Side; Spans : in out Span_Buffers.Buffer)
     with Pre => Is_Whole (R), Post => R.Coverage = 0;

   procedure End_Run
     (R : in out Run; Y : Side; Spans : in out Span_Buffers.Buffer) is
   begin
      if R.Coverage /= 0 then
         Span_Buffers.Append (Spans, (R.X, Y, R.Stop - R.X, R.Coverage));
         R.Coverage := 0;
      end if;
   end End_Run;

   --  R grown by Next, or ended and Next begun.
   procedure Add_Run
     (R     : in out Run;
      Next  : Run;
      Y     : Side;
      Spans : in out Span_Buffers.Buffer)
     with Inline,
          Pre  => Is_Whole (R) and then Next.X < Next.Stop,
          Post => Is_Whole (R);

   procedure Add_Run
     (R     : in out Run;
      Next  : Run;
      Y     : Side;
      Spans : in out Span_Buffers.Buffer) is
   begin
      if Next.Coverage = R.Coverage and then Next.X = R.Stop then
         R.Stop := Next.Stop;
      else
         End_Run (R, Y, Spans);
         R := Next;
      end if;
   end Add_Run;

   --  Leaves T as it was before anything was drawn.
   procedure Sweep
     (T     : in out Cell_Table;
      Rule  : Fill_Rule;
      Spans : in out Span_Buffers.Buffer)
     with Pre => T.Rows.Count <= Side'Last
   is
      Width : constant Side := T.Width;
      R     : Run;
      Here  : Natural;
      X     : Integer range -1 .. Side'Last;
      Seen  : Integer range -2 .. Side'Last;
      Cover : Sum;
   begin
      for Line in T.First_Row .. Natural'Min (T.Last_Row, T.Rows.Count) loop
         pragma Loop_Invariant (T.Rows.Count = T.Rows.Count'Loop_Entry);
         pragma Loop_Invariant (R.Coverage = 0);
         Here := T.Rows.Data (Line);
         T.Rows.Data (Line) := 0;
         Seen := -2;
         Cover := 0;
         while Here in 1 .. T.Cells.Count
           and then T.Cells.Data (Here).X in Seen + 1 .. Width - 1
         loop
            pragma Loop_Invariant (Is_Whole (R));
            pragma Loop_Variant (Increases => Seen);
            X := T.Cells.Data (Here).X;
            if Cover /= 0 and then Seen in -1 .. X - 2 then
               Add_Run (R, (Seen + 1, X, Coverage (Cover * 512, Rule)),
                        Line - 1, Spans);
            end if;
            Cover := Cover + T.Cells.Data (Here).Cover;
            if X >= 0 then
               Add_Run
                 (R, (X, X + 1,
                      Coverage (Cover * 512 - T.Cells.Data (Here).Area, Rule)),
                  Line - 1, Spans);
            end if;
            Seen := X;
            Here := T.Cells.Data (Here).Next;
         end loop;
         if Cover /= 0 and then Seen in -1 .. Width - 2 then
            Add_Run (R, (Seen + 1, Width, Coverage (Cover * 512, Rule)),
                     Line - 1, Spans);
         end if;
         End_Run (R, Line - 1, Spans);
      end loop;
      Cell_Buffers.Clear (T.Cells);
      T.First_Row := Positive'Last;
      T.Last_Row := 0;
   end Sweep;

   ----------
   -- Fill --
   ----------

   --  Rounded to 1 / 64 of a pixel, as FreeType's outlines are.
   function To_Fixed (V : Coordinate) return Position is
     (4 * Fixed (V * 64.0));

   function Device (M : Matrix; P : Point) return Vector is
      D : constant Point := Map (M, P);
   begin
      return (To_Fixed (D.X), To_Fixed (D.Y));
   end Device;

   procedure Fill
     (T             : in out Cell_Table;
      Path          : Paths.Path;
      To_Device     : Matrix;
      Rule          : Fill_Rule;
      Width, Height : Side;
      Spans         : in out Span_Buffers.Buffer)
   is
      At_El       : Paths.Cursor := Paths.First (Path);
      Kind        : Paths.Command;
      Points      : Paths.Element_Points;
      Start, Here : Vector;
   begin
      T.Width := Width;
      T.Height := Height;
      Row_Buffers.Resize (T.Rows, Height);

      while Paths.Has_Element (Path, At_El) loop
         pragma Loop_Invariant (T.Rows.Count = Height);
         pragma Loop_Variant (Decreases => Paths.Remaining (Path, At_El));
         Paths.Next (Path, At_El, Kind, Points);
         case Kind is
            when Paths.Move_To =>
               Draw_Line (T, Here, Start);
               Start := Device (To_Device, Points (1));
               Here := Start;
               Set_Cell (T, Pixel (Here.X), Pixel (Here.Y));
            when Paths.Line_To =>
               Draw_Line (T, Here, Device (To_Device, Points (1)));
            when Paths.Cubic_To =>
               Draw_Curve (T, Here, Device (To_Device, Points (1)),
                           Device (To_Device, Points (2)),
                           Device (To_Device, Points (3)));
            when Paths.Close =>
               Draw_Line (T, Here, Start);
         end case;
      end loop;
      Draw_Line (T, Here, Start);
      --  Off the canvas: records the last cell.
      Set_Cell (T, -1, -1);
      Sweep (T, Rule, Spans);
   end Fill;

   procedure Fill
     (Work          : in out Workspace;
      Path          : Paths.Path;
      To_Device     : Matrix;
      Rule          : Fill_Rule;
      Width, Height : Side;
      Spans         : in out Span_Buffers.Buffer) is
   begin
      Fill (Work.Table, Path, To_Device, Rule, Width, Height, Spans);
   end Fill;

   procedure Stroke
     (Work          : in out Workspace;
      Path          : Paths.Path;
      To_Device     : Matrix;
      Style         : Stroke_Style;
      Width, Height : Side;
      Spans         : in out Span_Buffers.Buffer) is
   begin
      Paths.Reset (Work.Outline);
      Strokes.Outline (Work.Pen, Path, To_Device, Style, Work.Outline);
      Fill (Work.Table, Work.Outline, Identity, Non_Zero, Width, Height, Spans);
   end Stroke;

end Adi.VG.Raster;
