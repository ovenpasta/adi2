--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Ada.Numerics; use Ada.Numerics;
with Ada.Numerics.Long_Elementary_Functions;
use  Ada.Numerics.Long_Elementary_Functions;
with Adi.VG.Scan;

package body Adi.VG.Paths with SPARK_Mode is

   --  Doubles far from their own limits: the products of two, summed, and
   --  one over a Radius, never overflow.
   subtype Real is Long_Float;
   subtype Extended is Real range -1.0E60 .. 1.0E60;
   subtype Radius is Extended range 1.0E-30 .. Extended'Last;
   subtype Ratio is Real range -1.0 .. 1.0;

   --  Callers are proven from the ranges of these alone.
   function Extend (V : Real) return Extended is
     (Real'Max (Extended'First, Real'Min (V, Extended'Last)))
     with Annotate => (GNATprove, Hide_Info, "Expression_Function_Body");

   --  The angle of the vector X, Y; 0 for none.
   subtype Half_Turn is Real range -3.2 .. 3.2;
   function Direction (X, Y : Extended) return Half_Turn is
     (if X = 0.0 and then Y = 0.0 then 0.0
      else Real'Max (-3.2, Real'Min (Arctan (Y, X), 3.2)))
     with Annotate => (GNATprove, Hide_Info, "Expression_Function_Body");

   function Tangent (Angle : Extended) return Extended is
     (if abs Cos (Angle) < Radius'First then 0.0
      else Extend (Sin (Angle) / Cos (Angle)))
     with Annotate => (GNATprove, Hide_Info, "Expression_Function_Body");

   --  A quarter circle's control distance, of its radius.
   Kappa : constant := 0.55228474983079339840;

   procedure Reset (P : in out Path) is
   begin
      Command_Buffers.Clear (P.Commands);
      Point_Buffers.Clear (P.Points);
      P.Start := (0.0, 0.0);
      P.Contours := 0;
      P.Has_Curve := False;
   end Reset;

   procedure Free (P : in out Path) is
   begin
      Reset (P);
      Command_Buffers.Free (P.Commands);
      Point_Buffers.Free (P.Points);
   end Free;

   procedure Add (P : in out Path; Kind : Command; At_Point : Point)
     with Global => null;

   procedure Add (P : in out Path; Kind : Command; At_Point : Point) is
   begin
      Command_Buffers.Append (P.Commands, Kind);
      Point_Buffers.Append (P.Points, At_Point);
   end Add;

   function Current (P : Path) return Point is
     (if P.Points.Count = 0 then (0.0, 0.0) else P.Points.Data (P.Points.Count));

   procedure Move_To (P : in out Path; X, Y : Coordinate) is
   begin
      Add (P, Move_To, (X, Y));
      P.Start := (X, Y);
      if P.Contours < Command_Buffers.Size'Last then
         P.Contours := P.Contours + 1;
      end if;
   end Move_To;

   procedure Line_To (P : in out Path; X, Y : Coordinate) is
   begin
      if P.Commands.Count = 0 then
         Move_To (P, 0.0, 0.0);
      end if;
      Add (P, Line_To, (X, Y));
   end Line_To;

   procedure Quad_To (P : in out Path; X1, Y1, X2, Y2 : Coordinate) is
      C          : constant Point := Current (P);
      Two_Thirds : constant Float := 2.0 / 3.0;
      Third      : constant Float := 1.0 / 3.0;
   begin
      Cubic_To
        (P,
         Bounded (Two_Thirds * X1 + Third * C.X),
         Bounded (Two_Thirds * Y1 + Third * C.Y),
         Bounded (Two_Thirds * X1 + Third * X2),
         Bounded (Two_Thirds * Y1 + Third * Y2),
         X2, Y2);
   end Quad_To;

   procedure Cubic_To (P : in out Path; X1, Y1, X2, Y2, X3, Y3 : Coordinate) is
   begin
      if P.Commands.Count = 0 then
         Move_To (P, 0.0, 0.0);
      end if;
      Add (P, Cubic_To, (X1, Y1));
      Point_Buffers.Append (P.Points, Point'(X2, Y2));
      Point_Buffers.Append (P.Points, Point'(X3, Y3));
      P.Has_Curve := True;
   end Cubic_To;

   procedure Arc_To
     (P                : in out Path;
      RX, RY, Angle    : Coordinate;
      Large_Arc, Sweep : Boolean;
      X, Y             : Coordinate)
   is
      Quarter : constant := Pi / 2.0 + 0.001;

      From  : constant Point := Current (P);
      Cos_A : constant Ratio := Cos (Real (Angle));
      Sin_A : constant Ratio := Sin (Real (Angle));
      R_X   : Radius := Radius'Max (abs Real (RX), Radius'First);
      R_Y   : Radius := Radius'Max (abs Real (RY), Radius'First);

      --  To the space where the ellipse is a unit circle, and back.
      procedure To_Unit (PX, PY : Extended; UX, UY : out Extended)
        with Global => (Cos_A, Sin_A, R_X, R_Y);

      procedure To_Unit (PX, PY : Extended; UX, UY : out Extended) is
      begin
         UX := Extend (Extend (PX * Cos_A + PY * Sin_A) / R_X);
         UY := Extend (Extend (PY * Cos_A - PX * Sin_A) / R_Y);
      end To_Unit;

      function From_Unit (UX, UY : Extended) return Point
        with Global => (Cos_A, Sin_A, R_X, R_Y);

      function From_Unit (UX, UY : Extended) return Point is
         A : constant Extended := Extend (UX * R_X);
         B : constant Extended := Extend (UY * R_Y);
      begin
         return (Bounded (A * Cos_A - B * Sin_A), Bounded (A * Sin_A + B * Cos_A));
      end From_Unit;

      --  Angles of the arc, a turn or less from where it starts.
      subtype Turn is Real range -11.0 .. 11.0;
      subtype Quarter_Turn is Real range -1.75 .. 1.75;

      function After (Start : Half_Turn; Step : Quarter_Turn; Count : Natural)
        return Turn is (Start + Real (Count) * Step)
        with Pre => Count <= 4;

      --  The arc of the unit circle around CX, CY from A0 to A1, a quarter
      --  or less; it ends at X, Y when it is the Last.
      procedure Add_Piece (CX, CY : Extended; A0, A1 : Turn; Last : Boolean)
        with Global => (In_Out => P, Input => (Cos_A, Sin_A, R_X, R_Y, X, Y));

      procedure Add_Piece (CX, CY : Extended; A0, A1 : Turn; Last : Boolean) is
         C0 : constant Ratio := Cos (A0);
         S0 : constant Ratio := Sin (A0);
         C1 : constant Ratio := Cos (A1);
         S1 : constant Ratio := Sin (A1);
         T  : constant Turn :=
           Real'Max (-2.0, Real'Min (4.0 / 3.0 * Tangent (0.25 * (A1 - A0)), 2.0));
         P1 : constant Point :=
           From_Unit (Extend (CX + (C0 - T * S0)), Extend (CY + (S0 + T * C0)));
         P2 : constant Point :=
           From_Unit (Extend (CX + (C1 + T * S1)), Extend (CY + (S1 - T * C1)));
         Q  : constant Point :=
           (if Last then (X, Y) else From_Unit (Extend (CX + C1), Extend (CY + S1)));
      begin
         Cubic_To (P, P1.X, P1.Y, P2.X, P2.Y, Q.X, Q.Y);
      end Add_Piece;

      X1, Y1, X2, Y2, DX, DY, CX, CY, Size : Extended;
      Start                                : Half_Turn;
      Sweep_Angle                          : Turn;
      Step                                 : Quarter_Turn;
      Segments                             : Positive range 1 .. 4;
   begin
      if RX = 0.0 or else RY = 0.0 or else From = (X, Y) then
         Line_To (P, X, Y);
         return;
      end if;

      --  Radii too small to reach are scaled up.
      To_Unit ((Real (From.X) - Real (X)) * 0.5, (Real (From.Y) - Real (Y)) * 0.5,
               DX, DY);
      Size := Extend (DX * DX + DY * DY);
      if Size > 1.0 then
         R_X := Radius'Max (Extend (R_X * Extend (Sqrt (Size))), Radius'First);
         R_Y := Radius'Max (Extend (R_Y * Extend (Sqrt (Size))), Radius'First);
      end if;

      To_Unit (Real (From.X), Real (From.Y), X1, Y1);
      To_Unit (Real (X), Real (Y), X2, Y2);
      DX := Extend (X2 - X1);
      DY := Extend (Y2 - Y1);
      Size := Extend (DX * DX + DY * DY);
      if Size < Radius'First then
         Line_To (P, X, Y);
         return;
      end if;
      Size := Extend (Sqrt (Real'Max (1.0 / Size - 0.25, 0.0)));
      if Sweep = Large_Arc then
         Size := -Size;
      end if;
      CX := Extend (Extend (0.5 * (X1 + X2)) - Extend (DY * Size));
      CY := Extend (Extend (0.5 * (Y1 + Y2)) + Extend (DX * Size));

      Start := Direction (Extend (X1 - CX), Extend (Y1 - CY));
      Sweep_Angle := Direction (Extend (X2 - CX), Extend (Y2 - CY)) - Start;
      if Sweep_Angle < 0.0 and then Sweep then
         Sweep_Angle := Real'Min (Sweep_Angle + 2.0 * Pi, 7.0);
      elsif Sweep_Angle > 0.0 and then not Sweep then
         Sweep_Angle := Real'Max (Sweep_Angle - 2.0 * Pi, -7.0);
      end if;

      Segments := (if abs Sweep_Angle <= Quarter then 1
                   elsif abs Sweep_Angle <= 2.0 * Quarter then 2
                   elsif abs Sweep_Angle <= 3.0 * Quarter then 3 else 4);
      Step := Real'Max
        (-1.75,
         Real'Min (Sweep_Angle * (case Segments is
                                     when 1 => 1.0, when 2 => 0.5,
                                     when 3 => 1.0 / 3.0, when 4 => 0.25),
                   1.75));
      for I in 1 .. Segments loop
         Add_Piece (CX, CY,
                    A0   => After (Start, Step, I - 1),
                    A1   => After (Start, Step, I),
                    Last => I = Segments);
      end loop;
   end Arc_To;

   procedure Close (P : in out Path) is
      Start : constant Point := P.Start;
   begin
      if P.Commands.Count > 0 then
         Add (P, Close, Start);
      end if;
   end Close;

   procedure Add_Rect (P : in out Path; R : Rect) is
      Right  : constant Coordinate := Bounded (R.X + R.W);
      Bottom : constant Coordinate := Bounded (R.Y + R.H);
   begin
      Move_To (P, R.X, R.Y);
      Line_To (P, Right, R.Y);
      Line_To (P, Right, Bottom);
      Line_To (P, R.X, Bottom);
      Line_To (P, R.X, R.Y);
      Close (P);
   end Add_Rect;

   procedure Add_Round_Rect
     (P : in out Path; R : Rect; RX, RY : Coordinate)
   is
      DX     : constant Float := Float'Min (RX, R.W * 0.5);
      DY     : constant Float := Float'Min (RY, R.H * 0.5);
      Right  : constant Coordinate := Bounded (R.X + R.W);
      Bottom : constant Coordinate := Bounded (R.Y + R.H);
      --  Where the corners start, and their curves' control points.
      X1     : constant Coordinate := Bounded (R.X + DX);
      X2     : constant Coordinate := Bounded (Right - DX);
      Y1     : constant Coordinate := Bounded (R.Y + DY);
      Y2     : constant Coordinate := Bounded (Bottom - DY);
      CX1    : constant Coordinate := Bounded (R.X + DX - DX * Kappa);
      CX2    : constant Coordinate := Bounded (Right - DX + DX * Kappa);
      CY1    : constant Coordinate := Bounded (R.Y + DY - DY * Kappa);
      CY2    : constant Coordinate := Bounded (Bottom - DY + DY * Kappa);
   begin
      --  Either radius 0: square corners (SVG 2 10.2).
      if DX <= 0.0 or else DY <= 0.0 then
         Add_Rect (P, R);
         return;
      end if;
      Move_To (P, X1, R.Y);
      Line_To (P, X2, R.Y);
      Cubic_To (P, CX2, R.Y, Right, CY1, Right, Y1);
      Line_To (P, Right, Y2);
      Cubic_To (P, Right, CY2, CX2, Bottom, X2, Bottom);
      Line_To (P, X1, Bottom);
      Cubic_To (P, CX1, Bottom, R.X, CY2, R.X, Y2);
      Line_To (P, R.X, Y1);
      Cubic_To (P, R.X, CY1, CX1, R.Y, X1, R.Y);
      Close (P);
   end Add_Round_Rect;

   procedure Add_Ellipse (P : in out Path; CX, CY, RX, RY : Coordinate) is
      DX     : constant Float := RX * Kappa;
      DY     : constant Float := RY * Kappa;
      Left   : constant Coordinate := Bounded (CX - RX);
      Top    : constant Coordinate := Bounded (CY - RY);
      Right  : constant Coordinate := Bounded (CX + RX);
      Bottom : constant Coordinate := Bounded (CY + RY);
      X1     : constant Coordinate := Bounded (CX - DX);
      X2     : constant Coordinate := Bounded (CX + DX);
      Y1     : constant Coordinate := Bounded (CY - DY);
      Y2     : constant Coordinate := Bounded (CY + DY);
   begin
      --  From where SVG 2 10.3 starts, which dashes show.
      Move_To (P, Right, CY);
      Cubic_To (P, Right, Y2, X2, Bottom, CX, Bottom);
      Cubic_To (P, X1, Bottom, Left, Y2, Left, CY);
      Cubic_To (P, Left, Y1, X1, Top, CX, Top);
      Cubic_To (P, X2, Top, Right, Y1, Right, CY);
      Close (P);
   end Add_Ellipse;

   procedure Add_Path (P : in out Path; Source : Path; M : Matrix := Identity) is
      C      : Cursor := First (Source);
      Kind   : Command;
      Points : Element_Points;
   begin
      while Has_Element (Source, C) loop
         pragma Loop_Variant (Decreases => Remaining (Source, C));
         Next (Source, C, Kind, Points);
         Points (1) := Map (M, Points (1));
         case Kind is
            when Move_To =>
               Move_To (P, Points (1).X, Points (1).Y);
            when Line_To =>
               Line_To (P, Points (1).X, Points (1).Y);
            when Cubic_To =>
               Points (2) := Map (M, Points (2));
               Points (3) := Map (M, Points (3));
               Cubic_To (P, Points (1).X, Points (1).Y,
                           Points (2).X, Points (2).Y,
                           Points (3).X, Points (3).Y);
            when Close =>
               Close (P);
         end case;
      end loop;
   end Add_Path;

   -----------
   -- Parse --
   -----------

   procedure Parse (P : in out Path; Data : String; Whole : out Boolean) is
      subtype Value_Index is Positive range 1 .. 6;
      type Values is array (Value_Index) of Coordinate;

      Pos      : Positive := Data'First;
      V        : Values := [others => 0.0];
      Large    : Boolean := False;
      Sweep    : Boolean := False;
      Found    : Boolean;
      Kind     : Character := ASCII.NUL;
      Letter   : Character;
      Last     : Character := ASCII.NUL;
      Here     : Point;
      Start    : Point;
      --  The last curve's control point, for S and T.
      Control  : Point;

      --  Numbers into V (First .. Last), pairs of x and y from the current
      --  point when the command is a relative one.
      procedure Read (First, Last : Value_Index; Found : out Boolean)
        with Pre  => Scan.Is_Place (Data, Pos) and then First <= Last,
             Post => Pos >= Pos'Old
               and then (Pos = Pos'Old or else Pos <= Data'Last + 1)
               and then (if Found then Pos > Pos'Old);

      procedure Read (First, Last : Value_Index; Found : out Boolean) is
         From : constant Positive := Pos;
      begin
         Found := True;
         for I in First .. Last loop
            Scan.Number (Data, Pos, V (I), Found);
            if not Found then
               return;
            end if;
            Scan.Skip_Separator (Data, Pos);
            if Kind in 'a' .. 'z' then
               V (I) := Bounded
                 (V (I) + (if (I - First) mod 2 = 0 then Here.X else Here.Y));
            end if;
            pragma Loop_Invariant (Pos in From + 1 .. Data'Last + 1);
         end loop;
      end Read;

      procedure Read_Flag (Flag : out Boolean; Found : in out Boolean)
        with Pre  => Scan.Is_Place (Data, Pos),
             Post => Pos >= Pos'Old
               and then (Pos = Pos'Old or else Pos <= Data'Last + 1)
               and then (if Found then Found'Old);

      procedure Read_Flag (Flag : out Boolean; Found : in out Boolean) is
         Clear : Boolean;
      begin
         Scan.Skip (Data, Pos, '1', Flag);
         if not Flag then
            Scan.Skip (Data, Pos, '0', Clear);
            Found := Found and then Clear;
         end if;
         Scan.Skip_Separator (Data, Pos);
      end Read_Flag;

      --  V (1 .. 2): the last control point mirrored, after a command of
      --  Same; else the current point.
      procedure Mirror (Same : Boolean) is
      begin
         V (1) := (if Same then Bounded (2.0 * Here.X - Control.X) else Here.X);
         V (2) := (if Same then Bounded (2.0 * Here.Y - Control.Y) else Here.Y);
      end Mirror;
   begin
      Whole := False;
      Scan.Skip_Spaces (Data, Pos);
      while Pos <= Data'Last loop
         pragma Loop_Invariant (Pos >= Data'First);
         pragma Loop_Invariant (if Kind in 'z' | 'Z' then Last = 'Z');
         pragma Loop_Variant (Increases => Pos);
         if Data (Pos) in 'a' .. 'z' | 'A' .. 'Z' then
            Kind := Data (Pos);
            Pos := Pos + 1;
            Scan.Skip_Spaces (Data, Pos);
         elsif Last = 'Z' then
            return;
         end if;
         Letter :=
           (if Kind in 'a' .. 'z'
            then Character'Val (Character'Pos (Kind) - 32) else Kind);
         if Last = ASCII.NUL and then Letter /= 'M' then
            return;
         end if;

         Found := True;
         case Letter is
            when 'M' | 'L' =>
               Read (1, 2, Found);
               if Found then
                  Here := (V (1), V (2));
                  if Letter = 'M' then
                     Move_To (P, Here.X, Here.Y);
                     Start := Here;
                     --  More pairs are lines.
                     Kind := (if Kind = 'm' then 'l' else 'L');
                  else
                     Line_To (P, Here.X, Here.Y);
                  end if;
               end if;
            when 'H' =>
               Read (1, 1, Found);
               if Found then
                  Here.X := V (1);
                  Line_To (P, Here.X, Here.Y);
               end if;
            when 'V' =>
               --  Read as an x: y stands in for it.
               declare
                  X : constant Coordinate := Here.X;
               begin
                  Here.X := Here.Y;
                  Read (1, 1, Found);
                  Here := (X, (if Found then V (1) else Here.Y));
               end;
               if Found then
                  Line_To (P, Here.X, Here.Y);
               end if;
            when 'Q' | 'T' =>
               if Letter = 'T' then
                  Mirror (Last in 'Q' | 'T');
                  Read (3, 4, Found);
               else
                  Read (1, 4, Found);
               end if;
               if Found then
                  Quad_To (P, V (1), V (2), V (3), V (4));
                  Control := (V (1), V (2));
                  Here := (V (3), V (4));
               end if;
            when 'C' | 'S' =>
               if Letter = 'S' then
                  Mirror (Last in 'C' | 'S');
                  Read (3, 6, Found);
               else
                  Read (1, 6, Found);
               end if;
               if Found then
                  Cubic_To (P, V (1), V (2), V (3), V (4), V (5), V (6));
                  Control := (V (3), V (4));
                  Here := (V (5), V (6));
               end if;
            when 'A' =>
               declare
                  From : constant Point := Here;
               begin
                  --  Radii and angle are the same relative or not.
                  Here := (0.0, 0.0);
                  Read (1, 3, Found);
                  Here := From;
               end;
               if Found then
                  Read_Flag (Large, Found);
                  Read_Flag (Sweep, Found);
               end if;
               if Found then
                  Read (4, 5, Found);
               end if;
               if Found then
                  Arc_To (P, V (1), V (2), Bounded (V (3) * (Pi / 180.0)),
                            Large, Sweep, V (4), V (5));
                  Here := (V (4), V (5));
               end if;
            when 'Z' =>
               Close (P);
               Here := Start;
            when others =>
               return;
         end case;
         if not Found then
            return;
         end if;
         Last := Letter;
      end loop;
      Whole := True;
   end Parse;

   -------------
   -- Reading --
   -------------

   procedure Next
     (P      : Path;
      C      : in out Cursor;
      Kind   : out Command;
      Points : out Element_Points) is
   begin
      Kind := P.Commands.Data (C.Command);
      if Kind = Cubic_To then
         Points := [P.Points.Data (C.Point), P.Points.Data (C.Point + 1),
                    P.Points.Data (C.Point + 2)];
         C.Point := C.Point + 3;
      else
         Points := [P.Points.Data (C.Point), others => (0.0, 0.0)];
         C.Point := C.Point + 1;
      end if;
      C.Command := C.Command + 1;
   end Next;

   --  Where a coordinate of a curve turns, brought into Least .. Most.
   procedure Hold_Turns (A, B, C, D : Coordinate; Least, Most : in out Coordinate)
     with Global => null;

   procedure Hold_Turns (A, B, C, D : Coordinate; Least, Most : in out Coordinate)
   is
      subtype Sum is Real range -1.0E17 .. 1.0E17;
      subtype Part is Real range 0.0 .. 1.0;

      --  The derivative over 3: U t**2 + 2 V t + W, scaled to within 1.
      U0   : constant Sum := Real (D) - Real (A) + 3.0 * (Real (B) - Real (C));
      V0   : constant Sum := Real (A) - 2.0 * Real (B) + Real (C);
      W0   : constant Sum := Real (B) - Real (A);
      Size : constant Sum := Real'Max (abs U0, Real'Max (abs V0, abs W0));

      function Scaled (N : Sum) return Ratio is
        (Real'Max (-1.0, Real'Min (N / Size, 1.0)))
        with Pre => Size >= 1.0E-30;

      function Between (L, R : Coordinate; T : Part) return Coordinate is
        (Bounded (Real (L) * (1.0 - T) + Real (R) * T));

      --  The curve at N / Over, when that is on it.
      procedure Hold_At (N, Over : Real)
        with Pre => N in -4.0 .. 4.0 and then abs Over in 1.0E-30 .. 4.0;

      procedure Hold_At (N, Over : Real) is
         T        : constant Real := N / Over;
         AB, BC, CD, Q : Coordinate;
      begin
         if T > 0.0 and then T < 1.0 then
            AB := Between (A, B, T);
            BC := Between (B, C, T);
            CD := Between (C, D, T);
            Q := Between (Between (AB, BC, T), Between (BC, CD, T), T);
            Least := Coordinate'Min (Least, Q);
            Most := Coordinate'Max (Most, Q);
         end if;
      end Hold_At;

      U, V, W : Ratio;
      Square  : Real range -2.0 .. 2.0;
      Root    : Real range -3.0 .. 3.0;

      subtype Root_Size is Real range 0.0 .. 2.0;
      function Root_Of (Square : Root_Size) return Root_Size is
        (Real'Max (0.0, Real'Min (Sqrt (Square), 2.0)));

      --  -V plus or minus Size, the one of the larger magnitude.
      function Stable (Size : Root_Size; V : Ratio) return Real is
        (if V < 0.0 then Size - V else -(Size + V))
        with Post => Stable'Result in -3.0 .. 3.0;
   begin
      if Size < 1.0E-30 or else (B in Least .. Most and then C in Least .. Most)
      then
         return;
      end if;
      U := Scaled (U0);
      V := Scaled (V0);
      W := Scaled (W0);
      Square := V * V - U * W;
      if Square in Root_Size then
         --  The stable pair of roots.
         Root := Stable (Root_Of (Square), V);
         if abs U >= 1.0E-30 then
            Hold_At (Root, U);
         end if;
         if abs Root >= 1.0E-30 then
            Hold_At (W, Root);
         end if;
      end if;
   end Hold_Turns;

   function Extents (P : Path; M : Matrix := Identity) return Rect is
      Low    : Point := (Coordinate'Last, Coordinate'Last);
      High   : Point := (Coordinate'First, Coordinate'First);
      C      : Cursor := First (P);
      Kind   : Command;
      Points : Element_Points;
      From   : Point;
      Any    : Boolean := False;
   begin
      while Has_Element (P, C) loop
         pragma Loop_Variant (Decreases => Remaining (P, C));
         Next (P, C, Kind, Points);
         for Q of Points loop
            Q := Map (M, Q);
         end loop;
         declare
            To : constant Point := (if Kind = Cubic_To then Points (3) else Points (1));
         begin
            Low := (Coordinate'Min (Low.X, To.X), Coordinate'Min (Low.Y, To.Y));
            High := (Coordinate'Max (High.X, To.X), Coordinate'Max (High.Y, To.Y));
            if Kind = Cubic_To then
               Hold_Turns (From.X, Points (1).X, Points (2).X, To.X, Low.X, High.X);
               Hold_Turns (From.Y, Points (1).Y, Points (2).Y, To.Y, Low.Y, High.Y);
            end if;
            From := To;
            Any := True;
         end;
      end loop;
      return (if Any then (Low.X, Low.Y, Bounded (High.X - Low.X),
                           Bounded (High.Y - Low.Y))
              else Invalid_Rect);
   end Extents;

   -------------
   -- Flatten --
   -------------

   type Bezier is array (1 .. 4) of Point;

   function Half (L, R : Point) return Point is
     ((Bounded ((L.X + R.X) * 0.5), Bounded ((L.Y + R.Y) * 0.5)));

   function Is_Flat (B : Bezier; Tolerance : Length) return Boolean is
      subtype Gap is Float range -4.0E15 .. 4.0E15;
      X  : constant Gap := B (4).X - B (1).X;
      Y  : constant Gap := B (4).Y - B (1).Y;
      X2 : constant Gap := B (1).X - B (2).X;
      Y2 : constant Gap := B (1).Y - B (2).Y;
      X3 : constant Gap := B (1).X - B (3).X;
      Y3 : constant Gap := B (1).Y - B (3).Y;
      L  : constant Float := abs X + abs Y;
   begin
      return
        (if L > 1.0
         then abs (X * Y2 - Y * X2) + abs (X * Y3 - Y * X3) < Tolerance * L
         else abs X2 + abs Y2 + abs X3 + abs Y3 < Tolerance);
   end Is_Flat;

   --  B as lines from where Result is.
   procedure Flatten_Curve (B : Bezier; Result : in out Path; Tolerance : Length) is
      --  Halvings of one curve: a finer one is a line.
      Max_Depth : constant := 16;

      Stack : array (1 .. Max_Depth) of Bezier := [others => B];
      Depth : Natural range 0 .. Max_Depth := 1;
      Top   : Bezier;
      Middle, L3, R2, Split : Point;
   begin
      for Step in 1 .. 2 ** Max_Depth loop
         pragma Loop_Invariant (Depth in 1 .. Max_Depth);
         Top := Stack (Depth);
         if Depth = Max_Depth or else Is_Flat (Top, Tolerance) then
            Line_To (Result, Top (4).X, Top (4).Y);
            Depth := Depth - 1;
         else
            Middle := Half (Top (2), Top (3));
            L3 := Half (Half (Top (1), Top (2)), Middle);
            R2 := Half (Half (Top (3), Top (4)), Middle);
            Split := Half (L3, R2);
            Stack (Depth) := [Split, R2, Half (Top (3), Top (4)), Top (4)];
            Depth := Depth + 1;
            Stack (Depth) := [Top (1), Half (Top (1), Top (2)), L3, Split];
         end if;
         exit when Depth = 0;
      end loop;
   end Flatten_Curve;

   procedure Flatten
     (P : Path; Result : in out Path; Tolerance : Length := 0.25)
   is
      C      : Cursor := First (P);
      Kind   : Command;
      Points : Element_Points;
      From   : Point;
   begin
      if not P.Has_Curve then
         Add_Path (Result, P);
         return;
      end if;
      while Has_Element (P, C) loop
         pragma Loop_Variant (Decreases => Remaining (P, C));
         Next (P, C, Kind, Points);
         case Kind is
            when Move_To =>
               Move_To (Result, Points (1).X, Points (1).Y);
            when Line_To =>
               Line_To (Result, Points (1).X, Points (1).Y);
            when Close =>
               Close (Result);
            when Cubic_To =>
               Flatten_Curve
                 ([From, Points (1), Points (2), Points (3)], Result,
                        Tolerance);
         end case;
         From := (if Kind = Cubic_To then Points (3) else Points (1));
      end loop;
   end Flatten;

   ----------
   -- Dash --
   ----------

   procedure Dash
     (P         : Path;
      Offset    : Coordinate;
      Dashes    : Dash_Array;
      Result    : in out Path;
      Tolerance : Length := 0.25)
   is
      --  Where in the dashes a line is: Phase into dash Index, a gap unless
      --  On.
      type Place is record
         Index : Positive := 1;
         Phase : Extended := 0.0;
         On    : Boolean := True;
      end record;

      function Is_Placed (W : Place) return Boolean is (W.Index in Dashes'Range);

      procedure Step (W : in out Place)
        with Pre => Is_Placed (W), Post => Is_Placed (W);

      procedure Step (W : in out Place) is
      begin
         W := (Index => (if W.Index = Dashes'Last then Dashes'First else W.Index + 1),
               Phase => 0.0,
               On    => not W.On);
      end Step;

      subtype Dash_Count is Natural range 0 .. Max_Dashes;

      procedure Dash_Line
        (From, To : Point; Now : in out Place; Made : in out Dash_Count)
        with Pre => Is_Placed (Now), Post => Is_Placed (Now);

      procedure Dash_Line
        (From, To : Point; Now : in out Place; Made : in out Dash_Count)
      is
         DX     : constant Extended := Real (To.X) - Real (From.X);
         DY     : constant Extended := Real (To.Y) - Real (From.Y);
         Length : constant Extended := Extend (Sqrt (DX * DX + DY * DY));
         Done   : Extended := 0.0;
         Left   : Extended;
         Part   : Ratio;
      begin
         while Made < Max_Dashes and then Length >= Radius'First loop
            pragma Loop_Invariant (Is_Placed (Now));
            pragma Loop_Variant (Increases => Made);
            Left := Extend (Real (Dashes (Now.Index)) - Now.Phase);
            exit when Extend (Length - Done) <= Left;
            Done := Extend (Done + Left);
            Part := Real'Max (0.0, Real'Min (Done / Length, 1.0));
            declare
               X : constant Coordinate := Bounded (Real (From.X) + Part * DX);
               Y : constant Coordinate := Bounded (Real (From.Y) + Part * DY);
            begin
               if Now.On then
                  Line_To (Result, X, Y);
               else
                  Move_To (Result, X, Y);
               end if;
            end;
            Step (Now);
            Made := Made + 1;
         end loop;
         if Now.On then
            Line_To (Result, To.X, To.Y);
         end if;
         Now.Phase := Extend (Now.Phase + Extend (Length - Done));
      end Dash_Line;

      Total      : Real range 0.0 .. Max_Magnitude := 0.0;
      Start, Now : Place;
      Flat       : Path;
      C          : Cursor;
      Kind       : Command;
      Points     : Element_Points;
      From       : Point;
      Made       : Dash_Count := 0;
   begin
      for D of Dashes loop
         Total := Real'Min (Total + Real (D), Max_Magnitude);
      end loop;
      if Total < 1.0E-30 then
         Add_Path (Result, P);
         return;
      end if;

      --  An odd count goes round twice before on and off repeat.
      declare
         Round : constant Extended :=
           Total * (if Dashes'Length mod 2 = 1 then 2.0 else 1.0);
         Turns : constant Extended := Extend (Real (Offset) / Round);
      begin
         Start.Phase := Extend
           (Real (Offset) - Extend (Real'Floor (Turns) * Round));
      end;
      for I in 1 .. 2 * Dashes'Length loop
         pragma Loop_Invariant (Is_Placed (Start));
         --  One of no length is there for its caps.
         exit when Start.Phase = 0.0
           or else Start.Phase < Real (Dashes (Start.Index));
         declare
            Rest : constant Extended :=
              Extend (Start.Phase - Real (Dashes (Start.Index)));
         begin
            Step (Start);
            Start.Phase := Rest;
         end;
      end loop;
      Now := Start;

      Flatten (P, Flat, Tolerance);
      C := First (Flat);
      while Has_Element (Flat, C) loop
         pragma Loop_Invariant (Is_Placed (Now) and then Is_Placed (Start));
         pragma Loop_Variant (Decreases => Remaining (Flat, C));
         Next (Flat, C, Kind, Points);
         if Kind = Move_To then
            Now := Start;
            if Now.On then
               Move_To (Result, Points (1).X, Points (1).Y);
            end if;
         else
            Dash_Line (From, Points (1), Now, Made);
         end if;
         From := Points (1);
      end loop;
      Free (Flat);
   end Dash;

end Adi.VG.Paths;
