--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT AND FTL
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).
--  Ported from FreeType by way of plutovg, Copyright 2000-2014 David
--  Turner, Robert Wilhelm, and Werner Lemberg (FTL).

pragma Ada_2022;

with Ada.Numerics.Long_Elementary_Functions;
with Interfaces;

package body Adi.VG.Strokes with SPARK_Mode is

   use type Paths.Command;
   use all type Interfaces.Unsigned_64;

   procedure Free (Work : in out Workspace) is
   begin
      Point_Buffers.Free (Work.Right.Points);
      Point_Buffers.Free (Work.Left.Points);
      Paths.Free (Work.Dashed);
   end Free;

   function Within (V : Fixed) return Extent is
     (Fixed'Max (Extent'First, Fixed'Min (V, Extent'Last))) with Inline;

   function "+" (L, R : Vector) return Vector is
     ((Within (L.X + R.X), Within (L.Y + R.Y)));
   function "-" (L, R : Vector) return Vector is
     ((Within (L.X - R.X), Within (L.Y - R.Y)));

   function Is_Small (V : Vector) return Boolean is
     (abs V.X < 2 and then abs V.Y < 2);

   -----------------
   -- Fixed point --
   -----------------

   --  Above any sine, tangent or cosine used.
   subtype Ratio is Fixed range -2 ** 17 .. 2 ** 17;

   --  A * B / C rounded.
   function Multiply_Divide (A : Extent; B, C : Ratio) return Extent
     with Pre => C >= 0;

   function Multiply_Divide (A : Extent; B, C : Ratio) return Extent is
      Product  : constant Fixed range 0 .. 2 ** 62 := abs A * abs B;
      Quotient : constant Extent :=
        (if C = 0 then 16#7FFF_FFFF# else Within ((Product + C / 2) / C));
   begin
      return (if (A < 0) /= (B < 0) then -Quotient else Quotient);
   end Multiply_Divide;

   function Multiply (A : Extent; B : Ratio) return Extent is
     (Multiply_Divide (A, B, Unity));

   function Divide (A : Extent; B : Ratio) return Extent is
     (if B < 0 then -Multiply_Divide (A, Unity, -B)
      else Multiply_Divide (A, Unity, B));

   --  The CORDIC functions, exact to the bit in FreeType's terms: signed
   --  values in Words, which wrap around.

   subtype Word is Interfaces.Unsigned_64;

   type Word_Vector is record
      X, Y : Word;
   end record;

   function Is_Negative (W : Word) return Boolean is (W >= 2 ** 63);
   function Is_Positive (W : Word) return Boolean is (W in 1 .. 2 ** 63 - 1);
   function Magnitude (W : Word) return Word is
     (if Is_Negative (W) then -W else W);

   function To_Extent (W : Word) return Extent is
     (if Is_Negative (W) then -Fixed (Word'Min (Magnitude (W), 2 ** 45))
      else Fixed (Word'Min (W, 2 ** 45)));

   --  0.858785336480436, by which the rotations lengthen, in 1 / 2 ** 32.
   Shrink : constant Word := 16#DBD9_5B16#;

   Arctangents : constant array (1 .. 22) of Fixed range 1 .. 2 ** 21 :=
     [1740967, 919879, 466945, 234379, 117304, 58666, 29335, 14668, 7334, 3667,
      1833, 917, 458, 229, 115, 57, 29, 14, 7, 4, 2, 1];

   function Shrunk (W : Word) return Word is
      S : constant Word := Shift_Right (Magnitude (W) * Shrink + 2 ** 32, 32);
   begin
      return (if Is_Negative (W) then -S else S);
   end Shrunk;

   --  Bits V is to be moved up by, or down when negative, to have 30.
   subtype Shift_Count is Integer range -34 .. 29;

   function Shift_Of (V : Vector) return Shift_Count is
      Rest : Word := Word (Fixed'Max (abs V.X, abs V.Y));
      Top  : Natural range 0 .. 63 := 0;
   begin
      if Shift_Right (Rest, 32) /= 0 then
         Rest := Shift_Right (Rest, 32);
         Top := 32;
      end if;
      if Shift_Right (Rest, 16) /= 0 then
         Rest := Shift_Right (Rest, 16);
         Top := Top + 16;
      end if;
      if Shift_Right (Rest, 8) /= 0 then
         Rest := Shift_Right (Rest, 8);
         Top := Top + 8;
      end if;
      if Shift_Right (Rest, 4) /= 0 then
         Rest := Shift_Right (Rest, 4);
         Top := Top + 4;
      end if;
      if Shift_Right (Rest, 2) /= 0 then
         Rest := Shift_Right (Rest, 2);
         Top := Top + 2;
      end if;
      if Rest >= 2 then
         Top := Top + 1;
      end if;
      return 29 - Top;
   end Shift_Of;

   function Shifted (V : Fixed; Shift : Shift_Count) return Word is
     (if Shift >= 0 then Shift_Left (Word'Mod (V), Shift)
      else Shift_Right_Arithmetic (Word'Mod (V), -Shift));

   function Normalized (V : Vector; Shift : Shift_Count) return Word_Vector is
     ((Shifted (V.X, Shift), Shifted (V.Y, Shift)));

   --  A length back from where Shift brought it.
   function Restored (W : Word; Shift : Shift_Count) return Extent is
     (To_Extent
        (if Shift > 0
         then Shift_Right_Arithmetic
                (W + Shift_Left (Word'(1), Shift - 1)
                 - (if Is_Negative (W) then 1 else 0), Shift)
         else Shift_Left (W, -Shift)));

   --  One of the rotations by a table angle, clockwise or not.
   procedure Turn (V : in out Word_Vector; I : Positive; Clockwise : Boolean)
     with Inline, Pre => I in Arctangents'Range;

   procedure Turn (V : in out Word_Vector; I : Positive; Clockwise : Boolean) is
      Half : constant Word := Shift_Left (Word'(1), I - 1);
      DX   : constant Word := Shift_Right_Arithmetic (V.Y + Half, I);
      DY   : constant Word := Shift_Right_Arithmetic (V.X + Half, I);
   begin
      V := (if Clockwise then (V.X + DX, V.Y - DY) else (V.X - DX, V.Y + DY));
   end Turn;

   procedure Rotate (V : in out Word_Vector; By : Angle) is
      Rest : Fixed := By;
   begin
      while Rest < -Quarter / 2 loop
         pragma Loop_Variant (Increases => Rest);
         V := (V.Y, -V.X);
         Rest := Rest + Quarter;
      end loop;
      while Rest > Quarter / 2 loop
         pragma Loop_Invariant (Rest >= -Quarter / 2);
         pragma Loop_Variant (Decreases => Rest);
         V := (-V.Y, V.X);
         Rest := Rest - Quarter;
      end loop;
      for I in Arctangents'Range loop
         pragma Loop_Invariant (abs Rest <= Quarter + Fixed (I) * 2 ** 21);
         if Rest < 0 then
            Turn (V, I, Clockwise => True);
            Rest := Rest + Arctangents (I);
         else
            Turn (V, I, Clockwise => False);
            Rest := Rest - Arctangents (I);
         end if;
      end loop;
   end Rotate;

   --  V, normalized, turned onto the X axis, From being where it was.
   procedure Polarize (V : in out Word_Vector; From : out Bearing) is
      Sum      : Fixed;
      --  X - Y and X + Y, for the quadrant.
      Below    : constant Boolean := not Is_Negative (V.X - V.Y);
      Opposite : constant Boolean := Is_Negative (V.X + V.Y);
   begin
      if not Below then
         if Is_Positive (V.X + V.Y) then
            Sum := Quarter;
            V := (V.Y, -V.X);
         else
            Sum := (if Is_Positive (V.Y) then Half_Turn else -Half_Turn);
            V := (-V.X, -V.Y);
         end if;
      elsif Opposite then
         Sum := -Quarter;
         V := (-V.Y, V.X);
      else
         Sum := 0;
      end if;
      for I in Arctangents'Range loop
         pragma Loop_Invariant (abs Sum <= Half_Turn + Fixed (I) * 2 ** 21);
         if Is_Positive (V.Y) then
            Turn (V, I, Clockwise => True);
            Sum := Sum + Arctangents (I);
         else
            Turn (V, I, Clockwise => False);
            Sum := Sum - Arctangents (I);
         end if;
      end loop;
      --  To a multiple of 32.
      From := (if Sum >= 0 then (Sum + 16) / 32 * 32
               else -((-Sum + 16) / 32 * 32));
   end Polarize;

   --  Whose X is 1.
   function Unit_Turned (By : Angle) return Word_Vector is
      V : Word_Vector := (Shrink / 2 ** 8, 0);
   begin
      Rotate (V, By);
      return V;
   end Unit_Turned;

   function To_Ratio (W : Word) return Ratio is
     (Fixed'Max (Ratio'First, Fixed'Min (To_Extent (W), Ratio'Last)));

   function Unit_Vector (By : Angle) return Vector
     with Post => Unit_Vector'Result.X in Ratio
       and then Unit_Vector'Result.Y in Ratio;

   function Unit_Vector (By : Angle) return Vector is
      V : constant Word_Vector := Unit_Turned (By);
   begin
      return (To_Ratio (Shift_Right_Arithmetic (V.X + 128, 8)),
              To_Ratio (Shift_Right_Arithmetic (V.Y + 128, 8)));
   end Unit_Vector;

   function Cos (Of_Angle : Angle) return Ratio is (Unit_Vector (Of_Angle).X);
   function Sin (Of_Angle : Angle) return Ratio
     with Pre => abs Of_Angle <= 2 ** 28;
   function Sin (Of_Angle : Angle) return Ratio is (Cos (Quarter - Of_Angle));

   --  For an angle up to an eighth of a turn.
   function Tan (Of_Angle : Angle) return Ratio is
      V : constant Word_Vector := Unit_Turned (Of_Angle);
      X : constant Extent := Fixed'Max (To_Extent (V.X), 1);
      Y : constant Extent := To_Extent (V.Y);
      Q : constant Fixed :=
        (Fixed'Min (abs Y, 2 ** 26) * Unity + X / 2) / X;
   begin
      return (if Y < 0 then -Fixed'Min (Q, Ratio'Last)
              else Fixed'Min (Q, Ratio'Last));
   end Tan;

   --  0 for (0, 0).
   function Direction (V : Vector) return Bearing is
      W    : Word_Vector;
      From : Bearing;
   begin
      if V = (0, 0) then
         return 0;
      end if;
      W := Normalized (V, Shift_Of (V));
      Polarize (W, From);
      return From;
   end Direction;

   function Length (V : Vector) return Extent
     with Post => Length'Result >= 0;

   function Length (V : Vector) return Extent is
      Shift : constant Shift_Count := Shift_Of (V);
      W     : Word_Vector;
      From  : Bearing;
   begin
      if V.X = 0 or else V.Y = 0 then
         return abs (V.X + V.Y);
      end if;
      W := Normalized (V, Shift);
      Polarize (W, From);
      return Fixed'Max (0, Restored (Shrunk (W.X), Shift));
   end Length;

   function Polar (Length : Extent; Towards : Angle) return Vector is
      V     : constant Vector := (Length, 0);
      Shift : constant Shift_Count := Shift_Of (V);
      W     : Word_Vector;
   begin
      if Length = 0 then
         return V;
      end if;
      W := Normalized (V, Shift);
      Rotate (W, Towards);
      return (Restored (Shrunk (W.X), Shift), Restored (Shrunk (W.Y), Shift));
   end Polar;

   --  From From to To, the short way round.
   function Turn_Between (From, To : Angle) return Bearing
     with Post => Turn_Between'Result in -Half_Turn .. Half_Turn;

   function Turn_Between (From, To : Angle) return Bearing is
      Turn : Fixed := To - From;
   begin
      while Turn <= -Half_Turn loop
         pragma Loop_Variant (Increases => Turn);
         Turn := Turn + 2 * Half_Turn;
      end loop;
      while Turn > Half_Turn loop
         pragma Loop_Invariant (Turn > -Half_Turn);
         pragma Loop_Variant (Decreases => Turn);
         Turn := Turn - 2 * Half_Turn;
      end loop;
      return Turn;
   end Turn_Between;

   -------------
   -- Borders --
   -------------

   procedure Line_To
     (B : in out Border; To : Vector; Movable : Boolean := False)
   is
      Count : constant Natural := B.Points.Count;
   begin
      if Count > 0 and then B.Movable then
         B.Points.Data (Count).At_Point := To;
      elsif Count > 0
        and then Is_Small (B.Points.Data (Count).At_Point - To)
      then
         return;
      else
         Point_Buffers.Append (B.Points, (To, Is_Control => False));
      end if;
      B.Movable := Movable;
   end Line_To;

   procedure Start (B : in out Border; At_Point : Vector) is
   begin
      Point_Buffers.Clear (B.Points);
      B.Movable := False;
      Line_To (B, At_Point);
   end Start;

   procedure Cubic_To (B : in out Border; P1, P2, P3 : Vector) is
   begin
      Point_Buffers.Append (B.Points, (P1, Is_Control => True));
      Point_Buffers.Append (B.Points, (P2, Is_Control => True));
      Point_Buffers.Append (B.Points, (P3, Is_Control => False));
      B.Movable := False;
   end Cubic_To;

   --  From angle From on, Turn of it.
   procedure Arc_To
     (B : in out Border; Center : Vector; Radius : Extent; From, Turn : Angle)
     with Pre => abs From <= 2 ** 28 - Half_Turn and then abs Turn <= Half_Turn;

   procedure Arc_To
     (B : in out Border; Center : Vector; Radius : Extent; From, Turn : Angle)
   is
      Arcs    : constant Fixed := (if abs Turn > Quarter then 2 else 1);
      Tangent : constant Ratio := Tan (Turn / (4 * Arcs));
      --  4 / 3 of it; a tangent of an eighth of a turn is 1.
      Reach   : constant Ratio :=
        Fixed'Max (Ratio'First, Fixed'Min (Tangent + Tangent / 3, Ratio'Last));
      Offset  : Vector := Polar (Radius, From);
      Control : Vector := Center + Offset
        + (Multiply (-Offset.Y, Reach), Multiply (Offset.X, Reach));
   begin
      for I in 1 .. Arcs loop
         Offset := Polar (Radius, From + I * Turn / Arcs);
         declare
            To     : constant Vector := Center + Offset;
            Before : constant Vector := To
              + (Multiply (Offset.Y, Reach), Multiply (-Offset.X, Reach));
         begin
            Cubic_To (B, Control, Before, To);
            Control := To - Before + To;
         end;
      end loop;
   end Arc_To;

   function Device (V : Vector) return Point is
     ((Float (V.X) / 64.0, Float (V.Y) / 64.0));

   --  B as a closed contour. Its last point, which the last join moved, is
   --  where it starts.
   procedure Append
     (Result : in out Paths.Path; B : Border; Reversed : Boolean := False)
   is
      Count : constant Integer := B.Points.Count - 1;

      function Element (I : Positive) return Border_Point is
        (B.Points.Data (if I = 1 or else I > Count then Count + 1
                        elsif Reversed then Count + 2 - I
                        else I))
        with Pre => Count >= 1;

      I          : Positive := 2;
      P1, P2, P3 : Point;
   begin
      if Count < 1 then
         return;
      end if;
      P1 := Device (Element (1).At_Point);
      Paths.Move_To (Result, P1.X, P1.Y);
      while I <= Count loop
         pragma Loop_Variant (Increases => I);
         P1 := Device (Element (I).At_Point);
         if Element (I).Is_Control then
            P2 := Device (Element (I + 1).At_Point);
            P3 := Device (Element (I + 2).At_Point);
            Paths.Cubic_To (Result, P1.X, P1.Y, P2.X, P2.Y, P3.X, P3.Y);
            I := I + 3;
         else
            Paths.Line_To (Result, P1.X, P1.Y);
            I := I + 1;
         end if;
      end loop;
      Paths.Close (Result);
   end Append;

   -------------
   -- Corners --
   -------------

   --  From the direction of the path to a side.
   subtype Side_Turn is Fixed range -Quarter .. Quarter
     with Static_Predicate => Side_Turn in -Quarter | Quarter;
   To_Right : constant Side_Turn := Quarter;
   To_Left  : constant Side_Turn := -Quarter;

   function Offset (S : Stroker; Length : Extent; Towards : Angle) return Vector
   is (S.Center + Polar (Length, Towards));

   --  Where the path goes on from the corner.
   function Far_Side (S : Stroker; Outward : Side_Turn) return Vector is
     (Offset (S, S.Radius, S.Out_Angle + Outward));

   procedure Round_Corner
     (S : Stroker; B : in out Border; From, To : Angle; Outward : Side_Turn)
     with Pre => abs From <= 2 ** 28 - Half_Turn - Quarter;

   procedure Round_Corner
     (S : Stroker; B : in out Border; From, To : Angle; Outward : Side_Turn)
   is
      Turn : Angle := Turn_Between (From, To);
   begin
      if Turn = Half_Turn then
         Turn := -(Outward * 2);
      end if;
      Arc_To (B, S.Center, S.Radius, From + Outward, Turn);
   end Round_Corner;

   --  On the right border, whose path leaves Center Towards.
   procedure Add_Cap (S : Stroker; B : in out Border; Towards : Angle)
     with Pre => abs Towards <= 2 ** 27 + Half_Turn;

   procedure Add_Cap (S : Stroker; B : in out Border; Towards : Angle) is
      Along  : Vector;
      Middle : Vector;
      Corner : Vector;
   begin
      if S.Cap = Round then
         Round_Corner (S, B, Towards, Towards + Half_Turn, To_Right);
      else
         Along := Polar (S.Radius, Towards);
         Middle := (if S.Cap = Square then S.Center + Along else S.Center);
         Corner := Middle + (-Along.Y, Along.X);
         Line_To (B, Corner);
         Line_To (B, Middle - Corner + Middle);
      end if;
   end Add_Cap;

   --  The side a corner turns to: where the borders cross, if both lines
   --  reach that far.
   procedure Join_Inside
     (S : Stroker; B : in out Border; Outward : Side_Turn; Line_Length : Extent)
   is
      --  89.75 degrees.
      Max_Angle : constant := 16#59_C000#;

      Half_Way : constant Angle := Turn_Between (S.In_Angle, S.Out_Angle) / 2;
      Unit     : Vector;
      Needed   : Extent;
   begin
      if B.Movable and then Line_Length /= 0 and then abs Half_Way <= Max_Angle
      then
         Unit := Unit_Vector (Half_Way);
         if Unit.X > 0 then
            Needed := abs Multiply_Divide (S.Radius, Unit.Y, Unit.X);
            if Needed /= 0 and then S.Line_Length >= Needed
              and then Line_Length >= Needed
            then
               Line_To (B, Offset (S, Divide (S.Radius, Unit.X),
                                   S.In_Angle + Half_Way + Outward));
               return;
            end if;
         end if;
      end if;
      B.Movable := False;
      Line_To (B, Far_Side (S, Outward));
   end Join_Inside;

   procedure Join_Outside
     (S           : Stroker;
      B           : in out Border;
      Outward     : Side_Turn;
      Line_Length : Extent;
      Join        : Line_Join)
   is
      Half_Way : Angle := 0;
      Reach    : Extent := 0;
   begin
      if Join = Round then
         Round_Corner (S, B, S.In_Angle, S.Out_Angle, Outward);
         return;
      end if;
      if Join = Miter then
         Half_Way := Turn_Between (S.In_Angle, S.Out_Angle) / 2;
         if Half_Way = Quarter then
            Half_Way := -Outward;
         end if;
         Reach := Polar (S.Miter_Limit, Half_Way).X;
      end if;
      if Reach < Unity then
         B.Movable := False;
         Line_To (B, Far_Side (S, Outward));
      else
         Line_To
           (B, Offset
              (S, Within ((S.Radius * S.Miter_Limit + Reach / 2) / Reach),
               S.In_Angle + Half_Way + Outward));
         if Line_Length = 0 then
            Line_To (B, Far_Side (S, Outward));
         end if;
      end if;
   end Join_Outside;

   -------------
   -- Stroker --
   -------------

   --  The corner at Center, before a line of Line_Length, or 0 for a curve.
   procedure Add_Corner
     (S           : in out Stroker;
      Right, Left : in out Border;
      Out_Angle   : Bearing;
      Line_Length : Extent;
      Join        : Line_Join)
   is
      Turn : constant Bearing := Turn_Between (S.In_Angle, Out_Angle);
   begin
      S.Out_Angle := Out_Angle;
      if Turn > 0 then
         Join_Inside (S, Right, To_Right, Line_Length);
         Join_Outside (S, Left, To_Left, Line_Length, Join);
      elsif Turn < 0 then
         Join_Inside (S, Left, To_Left, Line_Length);
         Join_Outside (S, Right, To_Right, Line_Length, Join);
      end if;
   end Add_Corner;

   --  The first piece of a subpath starts the borders, any other makes a
   --  corner.
   procedure Leave_Center
     (S           : in out Stroker;
      Right, Left : in out Border;
      Towards     : Bearing;
      Line_Length : Extent)
   is
      Across : Vector;
   begin
      if S.Is_Started then
         Add_Corner (S, Right, Left, Towards, Line_Length, S.Join);
      else
         Across := Polar (S.Radius, Towards + Quarter);
         Start (Right, S.Center + Across);
         Start (Left, S.Center - Across);
         S.Start_Angle := Towards;
         S.Start_Length := Line_Length;
         S.Is_Started := True;
      end if;
   end Leave_Center;

   procedure Line_To
     (S : in out Stroker; Right, Left : in out Border; To : Vector)
   is
      Line        : constant Vector := To - S.Center;
      Line_Length : Extent;
      Towards     : Bearing;
      Across      : Vector;
   begin
      if Line = (0, 0) then
         return;
      end if;
      Line_Length := Length (Line);
      Towards := Direction (Line);
      Across := Polar (S.Radius, Towards + Quarter);
      Leave_Center (S, Right, Left, Towards, Line_Length);
      Line_To (Right, To + Across, Movable => True);
      Line_To (Left, To - Across, Movable => True);
      S.In_Angle := Towards;
      S.Center := To;
      S.Line_Length := Line_Length;
   end Line_To;

   type Curve_Angles is record
      First, Middle, Last : Bearing;
   end record;

   --  Those of C's three sides, On_Point for a point.
   function Angles_Of (C : Bezier; On_Point : Bearing) return Curve_Angles is
      D1    : constant Vector := C (2) - C (3);
      D2    : constant Vector := C (1) - C (2);
      D3    : constant Vector := C (0) - C (1);
      Has_1 : constant Boolean := not Is_Small (D1);
      Has_2 : constant Boolean := not Is_Small (D2);
      Has_3 : constant Boolean := not Is_Small (D3);
      A2    : constant Bearing := (if Has_2 then Direction (D2) else 0);
      First : constant Bearing :=
        (if Has_1 then Direction (D1) elsif Has_2 then A2
         elsif Has_3 then Direction (D3) else On_Point);
      Last  : constant Bearing :=
        (if Has_3 then Direction (D3) elsif Has_2 then A2 else First);
   begin
      return
        (First,
         (if Has_2 then A2
          else Fixed'Max
            (Bearing'First,
             Fixed'Min (First + Turn_Between (First, Last) / 2, Bearing'Last))),
         Last);
   end Angles_Of;

   --  C on one side; its angles are within a few degrees.
   procedure Add_Arc
     (S       : Stroker;
      B       : in out Border;
      Outward : Side_Turn;
      C       : Bezier;
      Angles  : Curve_Angles)
   is
      Bend_1 : constant Angle := Turn_Between (Angles.First, Angles.Middle) / 2;
      Bend_2 : constant Angle := Turn_Between (Angles.Middle, Angles.Last) / 2;
      P1     : constant Vector := C (2)
        + Polar (Divide (S.Radius, Cos (Bend_1)),
                 Angles.First + Bend_1 + Outward);
      P2     : constant Vector := C (1)
        + Polar (Divide (S.Radius, Cos (Bend_2)),
                 Angles.Middle + Bend_2 + Outward);
      To     : constant Vector := C (0)
        + Polar (S.Radius, Angles.Last + Outward);
      From   : Vector;
      Back   : Bearing;
   begin
      if S.Check_Folds and then B.Points.Count > 0 then
         From := B.Points.Data (B.Points.Count).At_Point;
         Back := Direction (To - From);
         if abs Turn_Between (Direction (C (0) - C (3)), Back) > Quarter then
            --  The border runs against the curve: round by where its sides
            --  cross, by the sine rule.
            declare
               A : constant Bearing := Direction (C (3) - From);
               Z : constant Bearing := Direction (C (0) - To);
               D : constant Extent :=
                 Multiply_Divide (Length (To - From),
                                  abs Sin (Back - Z),
                                  abs Sin (A - Z));
            begin
               B.Movable := False;
               Line_To (B, From + Polar (D, A));
               Line_To (B, To);
               Cubic_To (B, P2, P1, From);
               Line_To (B, To);
            end;
            return;
         end if;
      end if;
      Cubic_To (B, P1, P2, To);
   end Add_Arc;

   --  Rounded down.
   function Average (V, By : Fixed) return Extent is
     (Within ((V - V mod By) / By))
     with Inline,
          Pre => By in 2 | 4 | 8
            and then V in 8 * Extent'First .. 8 * Extent'Last;

   --  C's halves, its end's first.
   procedure Split (C : Bezier; Near_End, Near_Start : out Bezier) is

      function Middle (A, B : Vector) return Vector is
        ((Average (A.X + B.X, 2), Average (A.Y + B.Y, 2)));

      function Middle (A, B, C : Vector) return Vector is
        ((Average (A.X + 2 * B.X + C.X, 4), Average (A.Y + 2 * B.Y + C.Y, 4)));

      Cut : constant Vector :=
        (Average (C (0).X + 3 * C (1).X + 3 * C (2).X + C (3).X, 8),
         Average (C (0).Y + 3 * C (1).Y + 3 * C (2).Y + C (3).Y, 8));
   begin
      Near_End :=
        [C (0), Middle (C (0), C (1)), Middle (C (0), C (1), C (2)), Cut];
      Near_Start :=
        [Cut, Middle (C (1), C (2), C (3)), Middle (C (2), C (3)), C (3)];
   end Split;

   procedure Cubic_To
     (S           : in out Stroker;
      Right, Left : in out Border;
      Stack       : in out Curve_Stack;
      P1, P2, P3  : Vector)
   is
      --  Each half's angles.
      Max_Angle : constant Fixed := Half_Turn / 8;

      Depth     : Integer range -1 .. Max_Depth := 0;
      Is_First  : Boolean := True;
   begin
      if Is_Small (S.Center - P1) and then Is_Small (P1 - P2)
        and then Is_Small (P2 - P3)
      then
         S.Center := P3;
         return;
      end if;
      Stack (0) := [P3, P2, P1, S.Center];
      for Piece in 1 .. 2 ** (Max_Depth + 1) loop
         pragma Loop_Invariant (Depth >= 0);
         declare
            C      : constant Bezier := Stack (Depth);
            Angles : constant Curve_Angles :=
              (if Depth < Max_Depth then Angles_Of (C, S.In_Angle)
               else (others => S.In_Angle));
            Near_Start : Bezier;
         begin
            if Depth < Max_Depth
              and then
                (abs Turn_Between (Angles.First, Angles.Middle) >= Max_Angle
                 or else
                   abs Turn_Between (Angles.Middle, Angles.Last) >= Max_Angle)
            then
               if not S.Is_Started then
                  S.In_Angle := Angles.First;
               end if;
               Split (C, Stack (Depth), Near_Start);
               Depth := Depth + 1;
               Stack (Depth) := Near_Start;
            else
               if Is_First then
                  Is_First := False;
                  Leave_Center (S, Right, Left, Angles.First, 0);
               elsif abs Turn_Between (S.In_Angle, Angles.First) > Max_Angle / 4
               then
                  S.Center := C (3);
                  Add_Corner (S, Right, Left, Angles.First, 0, Round);
               end if;
               Add_Arc (S, Right, To_Right, C, Angles);
               Add_Arc (S, Left, To_Left, C, Angles);
               S.In_Angle := Angles.Last;
               Depth := Depth - 1;
            end if;
         end;
         exit when Depth < 0;
      end loop;
      S.Center := P3;
      S.Line_Length := 0;
   end Cubic_To;

   procedure Begin_Subpath
     (S : in out Stroker; At_Point : Vector; Is_Open : Boolean) is
   begin
      S.Is_Started := False;
      S.Center := At_Point;
      S.Start := At_Point;
      S.In_Angle := 0;
      S.Check_Folds := S.Join /= Round or else (Is_Open and then S.Cap = Butt);
   end Begin_Subpath;

   procedure End_Subpath
     (S           : in out Stroker;
      Right, Left : in out Border;
      Is_Open     : Boolean;
      Result      : in out Paths.Path)
   is
      From   : constant Vector := S.Start;
      Is_Dot : constant Boolean := not S.Is_Started;
   begin
      if Is_Dot then
         Leave_Center (S, Right, Left, 0, 0);
      end if;
      if Is_Open or else Is_Dot then
         Add_Cap (S, Right, S.In_Angle);
         for I in reverse 1 .. Left.Points.Count loop
            Point_Buffers.Append (Right.Points, Left.Points.Data (I));
         end loop;
         Right.Movable := False;
         S.Center := From;
         Add_Cap (S, Right, S.Start_Angle + Half_Turn);
         Append (Result, Right);
      else
         Line_To (S, Right, Left, From);
         Add_Corner (S, Right, Left, S.Start_Angle, S.Start_Length, S.Join);
         Append (Result, Right);
         Append (Result, Left, Reversed => True);
      end if;
   end End_Subpath;

   -------------
   -- Outline --
   -------------

   --  Within half of Extent, for the borders to be so without being cut.
   function To_Fixed (V : Coordinate) return Extent
     with Inline, Post => To_Fixed'Result in -2 ** 44 .. 2 ** 44;

   function To_Fixed (V : Coordinate) return Extent is
      subtype Near is Float range -2.0 ** 44 .. 2.0 ** 44;
      Scaled : constant Near :=
        Float'Max (Near'First, Float'Min (V * 64.0, Near'Last));
   begin
      return Fixed (Scaled);
   end To_Fixed;

   function Device (M : Matrix; P : Point) return Vector is
      D : constant Point := Map (M, P);
   begin
      return (To_Fixed (D.X), To_Fixed (D.Y));
   end Device;

   --  Whether the subpath C is in ends without a Close.
   function Is_Open_From (Path : Paths.Path; C : Paths.Cursor) return Boolean is
      Ahead  : Paths.Cursor := C;
      Kind   : Paths.Command;
      Points : Paths.Element_Points;
   begin
      while Paths.Has_Element (Path, Ahead) loop
         pragma Loop_Variant (Decreases => Paths.Remaining (Path, Ahead));
         Paths.Next (Path, Ahead, Kind, Points);
         case Kind is
            when Paths.Close => return False;
            when Paths.Move_To => return True;
            when Paths.Line_To | Paths.Cubic_To => null;
         end case;
      end loop;
      return True;
   end Is_Open_From;

   procedure Trace
     (S           : in out Stroker;
      Right, Left : in out Border;
      Curves      : in out Curve_Stack;
      Path        : Paths.Path;
      To_Device   : Matrix;
      Result      : in out Paths.Path)
   is
      At_El  : Paths.Cursor := Paths.First (Path);
      Before : Paths.Cursor;
      Kind   : Paths.Command;
      Points : Paths.Element_Points;
      Start  : Vector;
      --  A subpath is begun, which a point alone does not.
      Active : Boolean := False;
   begin
      while Paths.Has_Element (Path, At_El) loop
         pragma Loop_Variant (Decreases => Paths.Remaining (Path, At_El));
         Before := At_El;
         Paths.Next (Path, At_El, Kind, Points);
         if Kind = Paths.Move_To then
            if Active then
               End_Subpath (S, Right, Left, Is_Open => True, Result => Result);
               Active := False;
            end if;
            Start := Device (To_Device, Points (1));
         else
            if not Active then
               Begin_Subpath (S, Start, Is_Open_From (Path, Before));
               Active := True;
            end if;
            case Kind is
               when Paths.Cubic_To =>
                  Cubic_To (S, Right, Left, Curves,
                            Device (To_Device, Points (1)),
                            Device (To_Device, Points (2)),
                            Device (To_Device, Points (3)));
               when Paths.Close =>
                  End_Subpath
                    (S, Right, Left, Is_Open => False, Result => Result);
                  Active := False;
               when others =>
                  Line_To (S, Right, Left, Device (To_Device, Points (1)));
            end case;
         end if;
      end loop;
      if Active then
         End_Subpath (S, Right, Left, Is_Open => True, Result => Result);
      end if;
   end Trace;

   subtype Scale_Factor is Long_Float range 0.0 .. 1.0E16;

   --  The mean of M's scales along its axes.
   function Mean_Scale (M : Matrix) return Scale_Factor is
      use Ada.Numerics.Long_Elementary_Functions;
      --  The Float nearest to the root of 2, as plutovg has it.
      Root_2 : constant := 1.41421353816986083984375;
      X : constant Scale_Factor := Long_Float'Min
        (Sqrt (Long_Float (Float'(M.A * M.A + M.B * M.B))), Scale_Factor'Last);
      Y : constant Scale_Factor := Long_Float'Min
        (Sqrt (Long_Float (Float'(M.C * M.C + M.D * M.D))), Scale_Factor'Last);
   begin
      return Long_Float'Min
        (Sqrt (X * X + Y * Y) / Root_2, Scale_Factor'Last);
   end Mean_Scale;

   procedure Outline
     (Work      : in out Workspace;
      Path      : Paths.Path;
      To_Device : Matrix;
      Style     : Stroke_Style;
      Result    : in out Paths.Path)
   is
      Scale  : constant Scale_Factor := Mean_Scale (To_Device);
      Radius : constant Long_Float := Long_Float'Min
        (Long_Float (Style.Width) * Scale * 32.0, 2.0 ** 30);
      Limit  : constant Float range 1.0 .. 2.0 ** 16 :=
        Float'Max (1.0, Float'Min (Style.Miter_Limit, 2.0 ** 16));
      S      : Stroker;
   begin
      if Radius < 1.0 then
         return;
      end if;
      S.Radius := Fixed (Long_Float'Floor (Radius));
      S.Miter_Limit := Fixed (Float'Floor (Limit * 2.0 ** 16));
      S.Cap := Style.Cap;
      S.Join := Style.Join;
      if Style.Dash_Count = 0 then
         Trace (S, Work.Right, Work.Left, Work.Curves, Path, To_Device, Result);
      else
         Paths.Reset (Work.Dashed);
         Paths.Dash
           (P         => Path,
            Offset    => Style.Dash_Offset,
            Dashes    => Style.Dashes,
            Result    => Work.Dashed,
            Tolerance => 0.25 / Float'Max (Float (Scale), 1.0E-6));
         Trace (S, Work.Right, Work.Left, Work.Curves, Work.Dashed, To_Device,
                Result);
      end if;
   end Outline;

end Adi.VG.Strokes;
