--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Ada.Numerics.Elementary_Functions;
with Ada.Numerics.Long_Elementary_Functions;
with Ada.Unchecked_Deallocation;

package body Adi.VG.Software with SPARK_Mode is

   use Raster;
   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_32;

   procedure Free is
     new Ada.Unchecked_Deallocation (Canvas_Pixels, Pixels_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Mask, Mask_Access);

   ---------------------------------------------------------------------
   --  Pixels
   ---------------------------------------------------------------------

   subtype Pixel is Interfaces.Unsigned_32;
   subtype Byte is Pixel range 0 .. 255;

   --  Both bytes under this mask are worked on at once.
   Two_Bytes : constant := 16#00FF_00FF#;

   --  P * A / 255 + Q * B / 255, by channel; A + B <= 255.
   function Mix (P : Pixel; A : Byte; Q : Pixel; B : Byte) return Pixel is
      Low  : Pixel := (P and Two_Bytes) * A + (Q and Two_Bytes) * B;
      High : Pixel :=
        (Interfaces.Shift_Right (P, 8) and Two_Bytes) * A
        + (Interfaces.Shift_Right (Q, 8) and Two_Bytes) * B;
   begin
      Low := Low + (Interfaces.Shift_Right (Low, 8) and Two_Bytes) + 16#80_0080#;
      High := High + (Interfaces.Shift_Right (High, 8) and Two_Bytes)
        + 16#80_0080#;
      return (Interfaces.Shift_Right (Low, 8) and Two_Bytes)
        or (High and not Two_Bytes);
   end Mix;
   pragma Inline (Mix);

   function Scaled (P : Pixel; A : Byte) return Pixel is (Mix (P, A, 0, 0))
     with Inline;

   function Alpha (P : Pixel) return Byte is (Interfaces.Shift_Right (P, 24))
     with Inline;

   function Premultiplied (C : Color; Opacity : Unit) return Pixel is
      A : constant Float := Float'Rounding (Clamp (C.A * Opacity) * 255.0);

      function Channel (V : Unit) return Pixel is
        (Pixel (Float'Rounding (Float'Min (V * A, 255.0))))
        with Pre => A in 0.0 .. 255.0;
   begin
      return Interfaces.Shift_Left (Pixel (A), 24)
        or Interfaces.Shift_Left (Channel (C.R), 16)
        or Interfaces.Shift_Left (Channel (C.G), 8)
        or Channel (C.B);
   end Premultiplied;

   --  Source over Dest.
   procedure Draw (Dest : in out Pixel_Array; Source : Pixel) is
      Rest : constant Byte := 255 - Alpha (Source);
   begin
      if Rest = 0 then
         for D of Dest loop
            pragma Loop_Optimize (Vector);
            D := Source;
         end loop;
      else
         for D of Dest loop
            pragma Loop_Optimize (Vector);
            D := Source + Scaled (D, Rest);
         end loop;
      end if;
   end Draw;

   --  Source, Opaque if all its pixels are, over Dest.
   procedure Draw
     (Dest     : in out Pixel_Array;
      Source   : Pixel_Array;
      Coverage : Byte;
      Opaque   : Boolean)
     with Global => null,
          Pre    =>
            (Source'Last < Source'First
             or else Source'Last - Source'First < Side'Last)
            and then Dest'Length = Source'Length
   is
      subtype Run is Pixel_Array (0 .. Source'Length - 1);

      procedure Blend (D : in out Run; S : Run) is
      begin
         for I in Run'Range loop
            pragma Loop_Optimize (Vector);
            D (I) := S (I) + Scaled (D (I), 255 - Alpha (S (I)));
         end loop;
      end Blend;

      procedure Blend_Covered (D : in out Run; S : Run; Coverage : Byte) is
         P : Pixel;
      begin
         for I in Run'Range loop
            pragma Loop_Optimize (Vector);
            P := Scaled (S (I), Coverage);
            D (I) := P + Scaled (D (I), 255 - Alpha (P));
         end loop;
      end Blend_Covered;
   begin
      if Coverage < 255 then
         Blend_Covered (Dest, Source, Coverage);
      elsif Opaque then
         Dest := Source;
      else
         Blend (Dest, Source);
      end if;
   end Draw;

   ---------------------------------------------------------------------
   --  Painting spans on Target, the pixels of Rows
   ---------------------------------------------------------------------

   function Start (S : Span; Rows : Row_Range) return Natural is
     ((S.Y - Rows.First) * Rows.Width + S.X)
     with Pre => S.Y >= Rows.First;

   --  S is within the array of Rows, which goes up to Last.
   function Fits (S : Span; Rows : Row_Range; Last : Integer) return Boolean is
     (S.Y >= Rows.First and then Start (S, Rows) <= Last - (S.Length - 1))
     with Pre => Last >= -1;

   --  A paint's Opacity out of 256, on a span's coverage.
   subtype Opacity_256 is Pixel range 0 .. 256;

   function Out_Of_256 (Opacity : Unit) return Opacity_256 is
     (Opacity_256 (Float'Rounding (Opacity * 256.0)));

   function Coverage (S : Span; Opacity : Opacity_256) return Byte is
     (Pixel (S.Coverage) * Opacity / 256);

   procedure Paint_Solid
     (Target : in out Canvas_Pixels;
      Rows   : Row_Range;
      Spans  : Span_Buffers.Elements;
      Source : Pixel) is
   begin
      for S of Spans loop
         if Fits (S, Rows, Target'Last) then
            Draw (Target (Start (S, Rows) .. Start (S, Rows) + S.Length - 1),
                  Scaled (Source, Pixel (S.Coverage)));
         end if;
      end loop;
   end Paint_Solid;

   --  A pixel's column or row, or one a span reaches.
   subtype Place is Natural range 0 .. 2 * Side'Last;

   --  As the C's: a row's positions add up from each such run's start.
   Row_Size : constant := 1024;

   --  Fetch gives pixels of From, which To_Source maps to, from X of row Y
   --  on.
   generic
      type Source (<>) is limited private;
      with procedure Fetch
        (From      : Source;
         To_Source : Matrix;
         X, Y      : Place;
         Pixels    : out Pixel_Array);
   procedure Paint_Fetched
     (Target    : in out Canvas_Pixels;
      Rows      : Row_Range;
      Spans     : Span_Buffers.Elements;
      From      : Source;
      To_Source : Matrix;
      Opacity   : Opacity_256;
      Opaque    : Boolean);

   procedure Paint_Fetched
     (Target    : in out Canvas_Pixels;
      Rows      : Row_Range;
      Spans     : Span_Buffers.Elements;
      From      : Source;
      To_Source : Matrix;
      Opacity   : Opacity_256;
      Opaque    : Boolean)
   is
      Pixels : Pixel_Array (0 .. Row_Size - 1) := [others => 0];
      Done   : Side;
      Count  : Positive;
      First  : Natural;
   begin
      for S of Spans loop
         if Fits (S, Rows, Target'Last) then
            Done := 0;
            while Done < S.Length loop
               pragma Loop_Variant (Increases => Done);
               Count := Integer'Min (S.Length - Done, Row_Size);
               First := Start (S, Rows) + Done;
               Fetch (From, To_Source, S.X + Done, S.Y,
                      Pixels (0 .. Count - 1));
               Draw (Target (First .. First + Count - 1),
                     Pixels (0 .. Count - 1), Coverage (S, Opacity), Opaque);
               Done := Done + Count;
            end loop;
         end if;
      end loop;
   end Paint_Fetched;

   ---------------------------------------------------------------------
   --  Positions
   ---------------------------------------------------------------------

   --  Fixed point, saturated far outside anything drawn.
   type Whole is range -2 ** 63 .. 2 ** 63 - 1;
   subtype Fixed is Whole range -2 ** 40 .. 2 ** 40;

   --  V toward zero.
   function Truncated (V : Float) return Fixed is
     (if V >= 2.0 ** 40 then Fixed'Last
      elsif V <= -2.0 ** 40 then Fixed'First
      else Fixed (Float'Truncation (V)))
     with Inline;

   --  A matrix's image of a pixel's centre.
   subtype Mapped is Float range -1.0E21 .. 1.0E21;

   function Map_X (M : Matrix; X, Y : Place) return Mapped is
     (M.C * (Float (Y) + 0.5) + M.A * (Float (X) + 0.5) + M.E)
     with Global => null;
   function Map_Y (M : Matrix; X, Y : Place) return Mapped is
     (M.D * (Float (Y) + 0.5) + M.B * (Float (X) + 0.5) + M.F)
     with Global => null;

   ---------------------------------------------------------------------
   --  Gradients
   ---------------------------------------------------------------------

   Table_Size : constant := 1024;

   type Color_Table is array (0 .. Table_Size - 1) of Pixel;

   --  Stops' colours along the gradient. An offset less than one before
   --  it is that one; of stops at one offset the last leads on.
   function Colors (Stops : Gradient_Stops; Opacity : Unit) return Color_Table
     with Pre => Stops'First = 1 and then Stops'Last in 1 .. Stop_Number'Last
   is
      --  Less than between a table's entry and a stop before it.
      Min_Gap : constant := 1.0E-12;

      From       : Positive := 1;
      From_Color : Pixel := Premultiplied (Stops (1).Color, Opacity);
      From_At    : Unit := Stops (1).Offset;
      To_Color   : Pixel := From_Color;
      To_At      : Unit := From_At;
      At_Entry   : Unit;
      Part       : Byte;
      Table      : Color_Table := [others => From_Color];
   begin
      for I in 1 .. Table'Last loop
         pragma Loop_Invariant (From in Stops'Range);
         At_Entry := (Float (I) + 0.5) / Float (Table_Size);
         if At_Entry > Stops (1).Offset then
            while At_Entry >= To_At and then From < Stops'Last loop
               pragma Loop_Invariant (From in Stops'Range);
               pragma Loop_Variant (Increases => From);
               From_Color := To_Color;
               From_At := To_At;
               To_Color := Premultiplied (Stops (From + 1).Color, Opacity);
               To_At := Float'Max (To_At, Stops (From + 1).Offset);
               From := From + 1;
            end loop;
            if At_Entry < To_At then
               Part := Pixel
                 (Float'Truncation
                    (255.0 * Clamp ((At_Entry - From_At)
                                    * (1.0 / Float'Max (To_At - From_At,
                                                        Min_Gap)))));
               Table (I) := Mix (From_Color, 255 - Part, To_Color, Part);
            else
               Table (I) := To_Color;
            end if;
         end if;
      end loop;
      return Table;
   end Colors;

   --  A position along the table, Unity an entry.
   Unity : constant := 256;

   --  The entry nearest Position.
   function Color_At
     (Table : Color_Table; Spread : Spread_Method; Position : Whole)
      return Pixel
     with Pre => Position in -2 ** 60 .. 2 ** 60, Inline
   is
      Size : constant := Table_Size * Unity;
      P    : Whole := Position + Unity / 2;
   begin
      case Spread is
         when Pad =>
            P := Whole'Max (0, Whole'Min (P, Size - 1));
         when Repeat =>
            P := P mod Size;
         when Reflect =>
            P := P mod (2 * Size);
            if P >= Size then
               P := 2 * Size - 1 - P;
            end if;
      end case;
      return Table (Natural (P) / Unity);
   end Color_At;

   type Linear_Source is record
      Table            : Color_Table;
      Spread           : Spread_Method;
      --  A place's position along the gradient is its X and Y times these,
      --  and Offset.
      Along_X, Along_Y : Float range -1.0E10 .. 1.0E10;
      Offset           : Float range -1.0E26 .. 1.0E26;
      --  From one pixel to the next.
      Step             : Fixed;
   end record;

   --  A position from 0 to 1 along the gradient as one along the table.
   subtype Along is Float range -1.0E32 .. 1.0E32;
   function In_Table (V : Along) return Fixed is
     (Truncated (V * Float (Table_Size - 1) * Float (Unity)))
     with Global => null;

   --  Position modulo 2**32, which both periods of the table divide.
   function Wrapped (Position : Fixed) return Interfaces.Unsigned_32 is
     (Interfaces.Unsigned_32'Mod (Position))
     with Global => null;

   --  Whether a gradient has no transparent pixel within it.
   function All_Opaque (Stops : Gradient_Stops; Opacity : Unit) return Boolean
   is (Opacity = 1.0 and then (for all S of Stops => S.Color.A = 1.0))
     with Global => null;

   procedure Fetch_Linear
     (From      : Linear_Source;
      To_Source : Matrix;
      X, Y      : Place;
      Pixels    : out Pixel_Array)
     with Global => null,
          Pre    => Pixels'First = 0 and then Pixels'Last < Row_Size
   is
      Step     : constant Fixed := From.Step;
      First    : constant Fixed := In_Table
        (From.Along_X * Map_X (To_Source, X, Y)
         + From.Along_Y * Map_Y (To_Source, X, Y) + From.Offset);
      Position : Whole := First + Unity / 2;

      --  The same as Position, for the spreads that repeat.
      Period_Step : constant Interfaces.Unsigned_32 := Wrapped (Step);
      At_Pixel    : Interfaces.Unsigned_32 := Wrapped (First) + Unity / 2;
      Nearest     : Interfaces.Unsigned_32;
   begin
      case From.Spread is
         when Pad =>
            for I in Pixels'Range loop
               pragma Loop_Invariant
                 (Position = First + Unity / 2 + Whole (I) * Step);
               Pixels (I) := From.Table
                 (if Position <= 0 then 0
                  elsif Position >= Table_Size * Unity then Table_Size - 1
                  else Natural (Position) / Unity);
               Position := Position + Step;
            end loop;
         when Repeat =>
            for P of Pixels loop
               P := From.Table
                 (Natural (Interfaces.Shift_Right (At_Pixel, 8)
                           and (Table_Size - 1)));
               At_Pixel := At_Pixel + Period_Step;
            end loop;
         when Reflect =>
            for P of Pixels loop
               Nearest := Interfaces.Shift_Right (At_Pixel, 8)
                 and (2 * Table_Size - 1);
               if Nearest >= Table_Size then
                  Nearest := 2 * Table_Size - 1 - Nearest;
               end if;
               P := From.Table (Natural (Nearest));
               At_Pixel := At_Pixel + Period_Step;
            end loop;
      end case;
   end Fetch_Linear;

   procedure Paint_Along is new Paint_Fetched (Linear_Source, Fetch_Linear);

   procedure Paint_Linear
     (Target      : in out Canvas_Pixels;
      Rows        : Row_Range;
      Spans       : Span_Buffers.Elements;
      Paint       : VG.Paint;
      Opacity     : Unit;
      To_Gradient : Matrix)
     with Pre => Paint.Kind = Linear_Gradient and then Paint.Stop_Count > 0
   is
      DX      : constant Float := Paint.P2.X - Paint.P1.X;
      DY      : constant Float := Paint.P2.Y - Paint.P1.Y;
      Squared : constant Float := DX * DX + DY * DY;

      --  Points nearer than their distance's square are one.
      Min_Squared : constant := 1.0E-20;

      subtype Slope is Float range -1.0E10 .. 1.0E10;
      function Bounded_Slope (V : Float) return Slope is
        (if V >= Slope'Last then Slope'Last
         elsif V <= Slope'First then Slope'First
         else V)
        with Global => null;

      Table            : constant Color_Table := Colors (Paint.Stops, Opacity);
      Along_X, Along_Y : Slope;
   begin
      if Squared < Min_Squared then
         Paint_Solid (Target, Rows, Spans, Table (Table'Last));
         return;
      end if;
      Along_X := Bounded_Slope (DX / Squared);
      Along_Y := Bounded_Slope (DY / Squared);
      Paint_Along
        (Target, Rows, Spans,
         (Table   => Table,
          Spread  => Paint.Spread,
          Along_X => Along_X,
          Along_Y => Along_Y,
          Offset  => -Along_X * Paint.P1.X - Along_Y * Paint.P1.Y,
          Step    => In_Table
            (Along_X * To_Gradient.A + Along_Y * To_Gradient.B)),
         To_Gradient, 256, All_Opaque (Paint.Stops, Opacity));
   end Paint_Linear;

   subtype Real is Long_Float;

   --  A length by a gradient's radius; for drawing it is saturated: so far
   --  out only the direction tells.
   subtype Ratio is Real range -1.0E32 .. 1.0E32;
   subtype Radii is Float range -1.0E6 .. 1.0E6;

   function To_Radii (V : Ratio) return Radii is
     (if V >= 1.0E6 then 1.0E6 elsif V <= -1.0E6 then -1.0E6 else Float (V))
     with Global => null;

   Min_Radius : constant := 1.0E-10;
   subtype Radius_Length is Real range Min_Radius .. Max_Magnitude;

   subtype Distance is Real range -1.0E21 .. 1.0E21;

   function By_Radius (V : Distance; Radius : Radius_Length) return Ratio is
     (V / Radius)
     with Global => null, Post => abs By_Radius'Result <= 1.0E31 * 1.01;

   --  A focus as near the circle, by the square of its distance, is moved
   --  inside: on it there is no gradient.
   Edge : constant := 1.0 / 256.0;

   type Focus is record
      --  The centre from the focus.
      X, Y      : Ratio range -1.0E31 * 1.01 .. 1.0E31 * 1.01;
      --  1 less the square of that distance, and 1 by it. Negative with the
      --  focus outside the circle: a cone, beside which there is no colour.
      A         : Float range -1.0E13 .. 1.0;
      Inverse_A : Float range -1.0 / Edge .. 1.0 / Edge;
   end record;

   function Focus_At (X, Y : Ratio) return Focus
     with Global => null,
          Pre    => abs X <= 1.0E31 * 1.01 and then abs Y <= 1.0E31 * 1.01
   is
      --  Further out A is at its least.
      Far : constant := 1.0E7;
      subtype Near is Real range -Far .. Far;
      subtype Size is Float range Edge .. 1.0E13;

      Gap    : Real range -1.0E15 .. 1.0;
      Root   : Real;
      Inward : Real range 0.0 .. 1.0;
      A      : Size;
   begin
      if X not in Near or else Y not in Near then
         return (X, Y, -Size'Last, -(1.0 / Size'Last));
      end if;
      Gap := 1.0 - (Near (X) * Near (X) + Near (Y) * Near (Y));
      if Gap >= Edge then
         A := Float (Gap);
         return (X, Y, A, 1.0 / A);
      elsif Gap <= -Edge then
         A := (if Gap <= -1.0E13 then Size'Last else Float (-Gap));
         return (X, Y, -A, -(1.0 / A));
      end if;
      Root := Ada.Numerics.Long_Elementary_Functions.Sqrt
        ((1.0 - Edge) / (1.0 - Gap));
      Inward := (if Root <= 1.0 then Root else 1.0);
      return (Near (X) * Inward, Near (Y) * Inward, Edge, 1.0 / Edge);
   end Focus_At;

   type Radial_Source is record
      Table          : Color_Table;
      Spread         : Spread_Method;
      Center         : Point;
      Radius         : Radius_Length;
      From_Focus     : Focus;
      --  From one pixel to the next.
      Step_X, Step_Y : Radii;
   end record;

   --  A place from the focus.
   subtype Reach is Float range -2.0E9 .. 2.0E9;

   --  The position W of a place P from the focus solves
   --  A W**2 + 2 (P . D) W - P . P = 0, D being the centre; along the table.
   --  Negative where there is none.
   function Position_At
     (PX, PY, DX, DY, A, Inverse_A : Float) return Float
     with Inline, Global => null,
          Pre => PX in Reach and then PY in Reach
            and then DX in Radii and then DY in Radii
            and then A in -1.0E13 .. 1.0
            and then Inverse_A in -1.0 / Edge .. 1.0 / Edge
   is
      B       : constant Float := PX * DX + PY * DY;
      Squared : constant Float := PX * PX + PY * PY;
      pragma Assert (B in -1.0E16 .. 1.0E16);
      pragma Assert (Squared in 0.0 .. 1.0E19);
      Det     : constant Float := B * B + A * Squared;
      pragma Assert (Det in -1.0E33 .. 1.0E33);
      Root    : constant Float :=
        Float'Min
          (Ada.Numerics.Elementary_Functions.Sqrt (Float'Max (Det, 0.0)), 1.0E20);
   begin
      return (if Det < 0.0 then -1.0
              else (Root * abs Inverse_A - B * Inverse_A)
                * Float (Table_Size - 1) * Float (Unity));
   end Position_At;

   procedure Fetch_Radial
     (From      : Radial_Source;
      To_Source : Matrix;
      X, Y      : Place;
      Pixels    : out Pixel_Array)
     with Global => null,
          Pre    => Pixels'First = 0 and then Pixels'Last < Row_Size
   is
      function Start (Along_X, Along_Y, Offset, Center : Coordinate;
                      To_Center : Ratio) return Radii
        with Global => (X, Y, From), Pre => abs To_Center <= 1.0E31 * 1.01
      is
         V : constant Distance :=
           Real (Along_X) * (Real (X) + 0.5) + Real (Along_Y) * (Real (Y) + 0.5)
           + Real (Offset) - Real (Center);
      begin
         return To_Radii (By_Radius (V, From.Radius) + To_Center);
      end Start;

      Spread    : constant Spread_Method := From.Spread;
      DX        : constant Radii := To_Radii (From.From_Focus.X);
      DY        : constant Radii := To_Radii (From.From_Focus.Y);
      A         : constant Float := From.From_Focus.A;
      Inverse_A : constant Float := From.From_Focus.Inverse_A;
      Step_X    : constant Radii := From.Step_X;
      Step_Y    : constant Radii := From.Step_Y;
      PX        : constant Radii := Start
        (To_Source.A, To_Source.C, To_Source.E, From.Center.X,
         From.From_Focus.X);
      PY        : constant Radii := Start
        (To_Source.B, To_Source.D, To_Source.F, From.Center.Y,
         From.From_Focus.Y);

      Last_Entry : constant Float := Float ((Table_Size - 1) * Unity);

      function At_Pixel (I : Natural) return Float is
        (Position_At (PX + Float (I) * Step_X, PY + Float (I) * Step_Y,
                      DX, DY, A, Inverse_A))
        with Inline, Global => (PX, PY, DX, DY, Step_X, Step_Y, A, Inverse_A),
             Pre => I < Row_Size;

      Position : Float;
   begin
      if A > 0.0 and then Spread = Pad then
         for I in Pixels'Range loop
            Position := At_Pixel (I);
            Pixels (I) := From.Table
              (if Position >= Last_Entry then Table_Size - 1
               elsif Position > 0.0
               then (Natural (Float'Truncation (Position)) + Unity / 2) / Unity
               else 0);
         end loop;
      else
         for I in Pixels'Range loop
            Position := At_Pixel (I);
            Pixels (I) :=
              (if A < 0.0 and then Position < 0.0 then 0
               else Color_At (From.Table, Spread, Truncated (Position)));
         end loop;
      end if;
   end Fetch_Radial;

   procedure Paint_Around is new Paint_Fetched (Radial_Source, Fetch_Radial);

   procedure Paint_Radial
     (Target      : in out Canvas_Pixels;
      Rows        : Row_Range;
      Spans       : Span_Buffers.Elements;
      Paint       : VG.Paint;
      Opacity     : Unit;
      To_Gradient : Matrix)
     with Pre => Paint.Kind = Radial_Gradient and then Paint.Stop_Count > 0
   is
      Table      : constant Color_Table := Colors (Paint.Stops, Opacity);
      Radius     : Radius_Length;
      From_Focus : Focus;
   begin
      if Paint.Radius < Min_Radius then
         Paint_Solid (Target, Rows, Spans, Table (Table'Last));
         return;
      end if;
      Radius := Real (Paint.Radius);
      From_Focus := Focus_At
        (By_Radius (Real (Paint.P2.X) - Real (Paint.P1.X), Radius),
         By_Radius (Real (Paint.P2.Y) - Real (Paint.P1.Y), Radius));
      Paint_Around
        (Target, Rows, Spans,
         (Table      => Table,
          Spread     => Paint.Spread,
          Center     => Paint.P2,
          Radius     => Radius,
          From_Focus => From_Focus,
          Step_X     => To_Radii (By_Radius (Real (To_Gradient.A), Radius)),
          Step_Y     => To_Radii (By_Radius (Real (To_Gradient.B), Radius))),
         To_Gradient, 256,
         Opaque => All_Opaque (Paint.Stops, Opacity)
           and then From_Focus.A > 0.0);
   end Paint_Radial;

   ---------------------------------------------------------------------
   --  Pictures
   ---------------------------------------------------------------------

   --  Source, Source_Width pixels a row and Source_Height rows, its pixel
   --  X_Offset, Y_Offset over that at 0, 0 of Target.
   procedure Paint_Aligned
     (Target             : in out Canvas_Pixels;
      Rows               : Row_Range;
      Spans              : Span_Buffers.Elements;
      Source             : Canvas_Pixels;
      Source_Width       : Side;
      Source_Height      : Side;
      X_Offset, Y_Offset : Fixed;
      Opacity            : Opacity_256) is
   begin
      for S of Spans loop
         declare
            Row   : constant Whole := Whole (S.Y) + Y_Offset;
            First : constant Whole := Whole'Max (Whole (S.X), -X_Offset);
            Stop  : constant Whole :=
              Whole'Min (Whole (S.X) + Whole (S.Length),
                         Whole (Source_Width) - X_Offset);
            Part  : Span;
            From  : Natural;
         begin
            if Row in 0 .. Whole (Source_Height) - 1
              and then First in 0 .. Whole'Min (Stop, Whole (Side'Last)) - 1
            then
               Part := (X        => Side (First),
                        Y        => S.Y,
                        Length   => Side (Stop - First),
                        Coverage => S.Coverage);
               From := Integer (Row) * Source_Width + Integer (First + X_Offset);
               if Fits (Part, Rows, Target'Last)
                 and then From <= Source'Last - (Part.Length - 1)
               then
                  Draw (Target (Start (Part, Rows)
                                .. Start (Part, Rows) + Part.Length - 1),
                        Source (From .. From + Part.Length - 1),
                        Coverage (S, Opacity), Opaque => False);
               end if;
            end if;
         end;
      end loop;
   end Paint_Aligned;

   --  The nearest pixels, none outside the picture.
   procedure Fetch_Picture
     (From      : Picture;
      To_Source : Matrix;
      X, Y      : Place;
      Pixels    : out Pixel_Array)
     with Global => null,
          Pre    => Pixels'First = 0 and then Pixels'Last < Row_Size
   is
      One     : constant := 65536;
      Columns : constant Whole := Whole (From.Width) * One;
      Rows    : constant Whole := Whole (From.Height) * One;
      X_Step  : constant Fixed := Truncated (To_Source.A * Float (One));
      Y_Step  : constant Fixed := Truncated (To_Source.B * Float (One));
      First_X : constant Fixed :=
        Truncated (Map_X (To_Source, X, Y) * Float (One));
      First_Y : constant Fixed :=
        Truncated (Map_Y (To_Source, X, Y) * Float (One));
      PX      : Whole := First_X;
      PY      : Whole := First_Y;

      function Index (Column, Row : Side) return Natural is
        (Row * From.Width + Column)
        with Global => From,
             Pre    => Column < From.Width and then Row < From.Height,
             Post   => Index'Result <= From.Last;
   begin
      for I in Pixels'Range loop
         pragma Loop_Invariant (PX = First_X + Whole (I) * X_Step);
         pragma Loop_Invariant (PY = First_Y + Whole (I) * Y_Step);
         Pixels (I) :=
           (if PX in 0 .. Columns - 1 and then PY in 0 .. Rows - 1
            then From.Pixels (Index (Side (PX / One), Side (PY / One)))
            else 0);
         PX := PX + X_Step;
         PY := PY + Y_Step;
      end loop;
   end Fetch_Picture;

   procedure Paint_Picture is new Paint_Fetched (Picture, Fetch_Picture);

   ---------------------------------------------------------------------
   --  Spans
   ---------------------------------------------------------------------

   --  B holding Spans, within Width, too.
   procedure Extend
     (B : in out Box; Spans : Span_Buffers.Elements; Width : Side) is
   begin
      for S of Spans loop
         B.X1 := Side'Min (B.X1, S.X);
         B.X2 := Integer'Max (B.X2, Integer'Min (S.X + S.Length, Width) - 1);
         B.Y1 := Side'Min (B.Y1, S.Y);
         B.Y2 := Integer'Max (B.Y2, Integer'Min (S.Y, Side'Last - 1));
      end loop;
   end Extend;

   --  Where A and B overlap, their coverages multiplied.
   procedure Intersect
     (A, B : Span_Buffers.Buffer; Result : in out Span_Buffers.Buffer)
   is
      I, J : Positive := 1;
   begin
      Span_Buffers.Clear (Result);
      while I <= A.Count and then J <= B.Count loop
         pragma Loop_Variant (Increases => I + J);
         declare
            P     : constant Span := A.Data (I);
            Q     : constant Span := B.Data (J);
            First : constant Side := Side'Max (P.X, Q.X);
            P_End : constant Natural := P.X + P.Length;
            Q_End : constant Natural := Q.X + Q.Length;
            Stop  : constant Natural := Natural'Min (P_End, Q_End);
         begin
            if P.Y = Q.Y and then First < Stop then
               Span_Buffers.Append
                 (Result,
                  (First, P.Y, Stop - First,
                   Interfaces.Unsigned_8
                     (Natural (P.Coverage) * Natural (Q.Coverage) / 255)));
            end if;
            if P.Y < Q.Y or else (P.Y = Q.Y and then P_End < Q_End) then
               I := I + 1;
            else
               J := J + 1;
            end if;
         end;
      end loop;
   end Intersect;

   procedure Swap (A, B : in out Span_Buffers.Buffer) is
      Old_A : Span_Buffers.Buffer;
   begin
      Old_A := A;
      A := B;
      B := Old_A;
   end Swap;

   ---------------------------------------------------------------------
   --  Clips
   ---------------------------------------------------------------------

   --  The innermost of Clips (After + 1 .. Last) that Is_Open, or is not; 0
   --  for none.
   function Innermost
     (Clips : Clip_Stack; After, Last : Clip_Number; Is_Open : Boolean)
      return Clip_Number is
   begin
      for I in reverse After + 1 .. Last loop
         if Clips (I).Open = Is_Open then
            return I;
         end if;
      end loop;
      return 0;
   end Innermost;

   --  How many clips the innermost layer, flat or not, was pushed within.
   function Outer_Clips (Self : Software_Canvas) return Clip_Number is
     (if Self.Flat.Count > 0 then Self.Flat.Data (Self.Flat.Count).Outer_Clips
      else Self.Layers (Self.Layer).Outer_Clips);

   --  The rows that Clips (1 .. Last) leave of the innermost layer.
   function Rows_Within
     (Self : Software_Canvas; Last : Clip_Number) return Row_Range
   is
      Within  : constant Clip_Number := Innermost
        (Self.Clips, Self.Layers (Self.Layer).Outer_Clips, Last,
         Is_Open => False);
      Rows    : Row_Range :=
        (if Self.Layer = 0 then (0, Self.Height, Self.Width)
         else Self.Layers (Self.Layer).Rows);
      First   : Side;
      Stop    : Natural;
   begin
      if Within > 0 then
         declare
            Spans : Span_Buffers.Buffer renames Self.Clips (Within).Spans;
         begin
            if Spans.Count = 0 then
               Rows.Count := 0;
            else
               --  They go down.
               First := Side'Max (Rows.First, Spans.Data (1).Y);
               Stop := Natural'Min (Rows.First + Rows.Count,
                                    Spans.Data (Spans.Count).Y + 1);
               Rows.Count := (if First < Stop
                              then Side'Min (Stop - First, Side'Last) else 0);
               Rows.First := First;
            end if;
         end;
      end if;
      return Rows;
   end Rows_Within;

   --  Raw within the clip in force, to Spans.
   procedure Cut (Self : in out Software_Canvas) is
      Within : constant Clip_Number := Innermost
        (Self.Clips, Self.Layers (Self.Layer).Outer_Clips, Self.Clip,
         Is_Open => False);
   begin
      if Within = 0 then
         Swap (Self.Raw, Self.Spans);
      else
         Intersect (Self.Raw, Self.Clips (Within).Spans, Self.Spans);
      end if;
   end Cut;

   --  Spans added to Union and Covered.
   procedure Unite
     (Union   : in out Mask;
      Covered : in out Box;
      Spans   : Span_Buffers.Elements;
      Rows    : Row_Range) is
   begin
      Extend (Covered, Spans, Rows.Width);
      for S of Spans loop
         if Fits (S, Rows, Union'Last) then
            for I in Start (S, Rows) .. Start (S, Rows) + S.Length - 1 loop
               Union (I) := Interfaces.Unsigned_8
                 (Natural (Union (I)) + Natural (S.Coverage)
                  - Natural (Union (I)) * Natural (S.Coverage) / 255);
            end loop;
         end if;
      end loop;
   end Unite;

   --  Union moved to Spans.
   procedure Flatten
     (Union   : in out Mask;
      Covered : in out Box;
      Spans   : in out Span_Buffers.Buffer;
      Rows    : Row_Range)
   is
      Row   : Natural;
      First : Side;
   begin
      for Y in Side'Max (Covered.Y1, Rows.First) .. Covered.Y2 loop
         Row := (Y - Rows.First) * Rows.Width;
         if Row + Covered.X2 <= Union'Last then
            First := Covered.X1;
            for X in Covered.X1 .. Covered.X2 loop
               pragma Loop_Invariant (First in Covered.X1 .. X);
               if X = Covered.X2 or else Union (Row + X + 1) /= Union (Row + X)
               then
                  if Union (Row + X) /= 0 then
                     Span_Buffers.Append
                       (Spans, (First, Y, X - First + 1, Union (Row + X)));
                  end if;
                  First := X + 1;
               end if;
            end loop;
            Union (Row + Covered.X1 .. Row + Covered.X2) := [others => 0];
         end if;
      end loop;
      Covered := (others => <>);
   end Flatten;

   --  Its mask becomes the Spare one.
   procedure Close (C : in out Clip; Spare : in out Mask_Access) is
   begin
      if C.Union /= null then
         Flatten (C.Union.all, C.Covered, C.Spans, C.Rows);
         Free (Spare);
         Spare := C.Union;
         C.Union := null;
      end if;
      C.Open := False;
   end Close;

   --  A clip past Max_Clips, or what is pushed within it. Nothing is drawn
   --  or clipped until it is popped.
   procedure Skip (Self : in out Software_Canvas) is
   begin
      if Self.Skipped < Natural'Last then
         Self.Skipped := Self.Skipped + 1;
      end if;
   end Skip;

   procedure Begin_Clip (Self : in out Software_Canvas) is
   begin
      if Self.Skipped > 0 or else Self.Clip = Max_Clips then
         Skip (Self);
      else
         Self.Clip := Self.Clip + 1;
      end if;
   end Begin_Clip;

   --  Spans, of which there are some, added to C.
   procedure Add
     (C     : in out Clip;
      Spare : in out Mask_Access;
      Spans : in out Span_Buffers.Buffer;
      Rows  : Row_Range)
     with Pre => Spans.Count > 0
   is
   begin
      if C.Spans.Count = 0 and then C.Covered.Y2 < 0 then
         Swap (C.Spans, Spans);
         return;
      end if;
      if C.Union = null then
         C.Rows := Rows;
         if Spare /= null and then Spare'Last >= Rows.Count * Rows.Width - 1 then
            C.Union := Spare;
            Spare := null;
         else
            C.Union := new Mask'(0 .. Rows.Count * Rows.Width - 1 => 0);
         end if;
      end if;
      if C.Spans.Count > 0 then
         Unite (C.Union.all, C.Covered,
                C.Spans.Data (1 .. C.Spans.Count), C.Rows);
         Span_Buffers.Clear (C.Spans);
      end if;
      Unite (C.Union.all, C.Covered,
             Spans.Data (1 .. Spans.Count), C.Rows);
   end Add;

   procedure Add_Clip
     (Self      : in out Software_Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Rule      : Fill_Rule)
   is
      Open : constant Clip_Number := Innermost
        (Self.Clips, Outer_Clips (Self), Self.Clip, Is_Open => True);
   begin
      if Self.Skipped > 0 or else Open = 0 then
         return;
      end if;
      Span_Buffers.Clear (Self.Raw);
      Raster.Fill (Self.Work, Path, To_Device, Rule, Self.Width, Self.Height,
                   Self.Raw);
      Cut (Self);
      if Self.Spans.Count > 0 then
         Add (Self.Clips (Open), Self.Spare, Self.Spans,
              Rows_Within (Self, Open));
      end if;
   end Add_Clip;

   procedure End_Clip (Self : in out Software_Canvas) is
   begin
      if Self.Skipped = 0
        and then Self.Clip > Outer_Clips (Self)
        and then Self.Clips (Self.Clip).Open
      then
         Close (Self.Clips (Self.Clip), Self.Spare);
      end if;
   end End_Clip;

   --  The clips past Count popped.
   procedure Pop_Clips (Self : in out Software_Canvas; Count : Clip_Number) is
   begin
      for C of Self.Clips (Count + 1 .. Self.Clip) loop
         Close (C, Self.Spare);
         Span_Buffers.Clear (C.Spans);
         C.Open := True;
      end loop;
      Self.Clip := Clip_Number'Min (Self.Clip, Count);
   end Pop_Clips;

   procedure Pop_Clip (Self : in out Software_Canvas) is
   begin
      if Self.Skipped > 0 then
         Self.Skipped := Self.Skipped - 1;
      elsif Self.Clip > Outer_Clips (Self) then
         Pop_Clips (Self, Self.Clip - 1);
      end if;
   end Pop_Clip;

   ---------------------------------------------------------------------
   --  Layers
   ---------------------------------------------------------------------

   --  Spans are about to be drawn on the innermost layer.
   procedure Prepare (Self : in out Software_Canvas)
     with Pre  => Self.Spans.Count > 0,
          Post => Self.Spans.Count > 0 and then Self.Layer = Self.Layer'Old
            and then Self.Layers (Self.Layer).Pixels /= null
   is
      Rows : constant Row_Range := Rows_Within (Self, 0);
      Last : constant Integer := Rows.Count * Rows.Width - 1;
   begin
      --  What a layer kept from the last time may be too small.
      if Self.Layers (Self.Layer).Pixels /= null
        and then Self.Layers (Self.Layer).Pixels'Last < Last
      then
         Free (Self.Layers (Self.Layer).Pixels);
      end if;
      if Self.Layers (Self.Layer).Pixels = null then
         Self.Layers (Self.Layer).Pixels := new Canvas_Pixels'(0 .. Last => 0);
      end if;
      Extend (Self.Layers (Self.Layer).Drawn,
              Self.Spans.Data (1 .. Self.Spans.Count), Self.Width);
   end Prepare;

   procedure Push_Layer (Self : in out Software_Canvas; Opacity : Unit) is
      Rows : constant Row_Range := Rows_Within (Self, Self.Clip);
   begin
      if Self.Skipped > 0 or else Self.Flat.Count = Flat_Buffers.Size'Last then
         Skip (Self);
      elsif Self.Layer = Max_Layers then
         Flat_Buffers.Append (Self.Flat, (Self.Clip, Self.Fade));
         Self.Fade := Clamp (Self.Fade * Opacity);
      else
         Self.Layer := Self.Layer + 1;
         Self.Layers (Self.Layer).Opacity := Opacity;
         Self.Layers (Self.Layer).Outer_Clips := Self.Clip;
         Self.Layers (Self.Layer).Rows := Rows;
      end if;
   end Push_Layer;

   procedure Swap (A, B : in out Pixels_Access)
     with Post => (A = null) = Boolean'(B = null)'Old
       and (B = null) = Boolean'(A = null)'Old
   is
      Old_A : Pixels_Access;
   begin
      Old_A := A;
      A := B;
      B := Old_A;
   end Swap;

   --  The pixels of B transparent.
   procedure Wipe
     (Pixels : in out Canvas_Pixels; B : Box; Rows : Row_Range)
   is
      Row : Natural;
   begin
      for Y in Side'Max (B.Y1, Rows.First) .. B.Y2 loop
         Row := (Y - Rows.First) * Rows.Width;
         if Row + B.X2 <= Pixels'Last then
            Pixels (Row + B.X1 .. Row + B.X2) := [others => 0];
         end if;
      end loop;
   end Wipe;

   procedure Pop_Layer (Self : in out Software_Canvas) is
      Popped  : constant Layer_Number := Self.Layer;
      Rows    : constant Row_Range := Self.Layers (Popped).Rows;
      Drawn   : constant Box := Self.Layers (Popped).Drawn;
      Opacity : constant Unit := Self.Layers (Popped).Opacity;
      Pixels  : Pixels_Access;
      Outer   : Flat_Layer;
   begin
      if Self.Skipped > 0 then
         Self.Skipped := Self.Skipped - 1;
         return;
      elsif Self.Flat.Count > 0 then
         Outer := Self.Flat.Data (Self.Flat.Count);
         Self.Flat.Count := Self.Flat.Count - 1;
         Self.Fade := Outer.Outer_Fade;
         Pop_Clips (Self, Outer.Outer_Clips);
         return;
      elsif Popped = 0 then
         return;
      end if;
      Pop_Clips (Self, Self.Layers (Popped).Outer_Clips);
      Self.Layer := Popped - 1;
      if Self.Layers (Popped).Pixels = null or else Drawn.X1 > Drawn.X2 then
         return;
      end if;

      Span_Buffers.Clear (Self.Raw);
      for Y in Drawn.Y1 .. Drawn.Y2 loop
         Span_Buffers.Append
           (Self.Raw, (Drawn.X1, Y, Drawn.X2 - Drawn.X1 + 1, 255));
      end loop;
      Cut (Self);
      if Self.Spans.Count > 0 then
         Prepare (Self);
      end if;
      Swap (Pixels, Self.Layers (Popped).Pixels);
      if Pixels /= null then
         if Self.Spans.Count > 0
           and then Self.Layers (Popped - 1).Pixels /= null
         then
            Paint_Aligned
              (Self.Layers (Popped - 1).Pixels.all, Rows_Within (Self, 0),
               Self.Spans.Data (1 .. Self.Spans.Count),
               Pixels.all, Self.Width, Rows.Count, 0, -Fixed (Rows.First),
               Out_Of_256 (Opacity));
         end if;
         Wipe (Pixels.all, Drawn, Rows);
      end if;
      Swap (Pixels, Self.Layers (Popped).Pixels);
      Self.Layers (Popped).Drawn := (others => <>);
   end Pop_Layer;

   function Pixels
     (Self : Software_Canvas) return access constant Canvas_Pixels is
   begin
      return Self.Layers (0).Pixels;
   end Pixels;

   ---------------------------------------------------------------------
   --  Drawing
   ---------------------------------------------------------------------

   --  Raw, clipped, painted.
   procedure Paint_Raw
     (Self      : in out Software_Canvas;
      Paint     : VG.Paint;
      To_Device : Matrix;
      Opacity   : Unit)
   is
      To_Canvas : Matrix := Identity;
      Rows      : constant Row_Range := Rows_Within (Self, 0);
   begin
      if Self.Skipped > 0 then
         return;
      end if;
      Cut (Self);
      if Self.Spans.Count = 0 then
         return;
      end if;
      if Paint.Kind /= Solid then
         To_Canvas := Multiply (Paint.Gradient_To_User, To_Device);
         if Paint.Stop_Count = 0 or else not Is_Invertible (To_Canvas) then
            return;
         end if;
      end if;

      Prepare (Self);
      case Paint.Kind is
         when Solid =>
            Paint_Solid
              (Self.Layers (Self.Layer).Pixels.all, Rows,
               Self.Spans.Data (1 .. Self.Spans.Count),
               Premultiplied (Paint.Color, Opacity));
         when Linear_Gradient =>
            Paint_Linear
              (Self.Layers (Self.Layer).Pixels.all, Rows,
               Self.Spans.Data (1 .. Self.Spans.Count),
               Paint, Opacity, Inverse (To_Canvas));
         when Radial_Gradient =>
            Paint_Radial
              (Self.Layers (Self.Layer).Pixels.all, Rows,
               Self.Spans.Data (1 .. Self.Spans.Count),
               Paint, Opacity, Inverse (To_Canvas));
      end case;
   end Paint_Raw;

   procedure Fill
     (Self      : in out Software_Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Rule      : Fill_Rule;
      Paint     : VG.Paint;
      Opacity   : Unit) is
   begin
      Span_Buffers.Clear (Self.Raw);
      Raster.Fill (Self.Work, Path, To_Device, Rule, Self.Width, Self.Height,
                   Self.Raw);
      Paint_Raw (Self, Paint, To_Device, Clamp (Opacity * Self.Fade));
   end Fill;

   procedure Stroke
     (Self      : in out Software_Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Style     : Stroke_Style;
      Paint     : VG.Paint;
      Opacity   : Unit) is
   begin
      Span_Buffers.Clear (Self.Raw);
      Raster.Stroke (Self.Work, Path, To_Device, Style, Self.Width, Self.Height,
                     Self.Raw);
      Paint_Raw (Self, Paint, To_Device, Clamp (Opacity * Self.Fade));
   end Stroke;

   procedure Fill_Picture
     (Self            : in out Software_Canvas;
      Path            : Paths.Path;
      To_Device       : Matrix;
      Image           : Picture;
      Picture_To_User : Matrix;
      Opacity         : Unit)
   is
      To_Canvas : constant Matrix := Multiply (Picture_To_User, To_Device);
      Back      : Matrix;
      Rows      : constant Row_Range := Rows_Within (Self, 0);
      Part      : constant Opacity_256 :=
        Out_Of_256 (Clamp (Opacity * Self.Fade));
   begin
      if Self.Skipped > 0 or else not Is_Invertible (To_Canvas) then
         return;
      end if;
      Back := Inverse (To_Canvas);
      Span_Buffers.Clear (Self.Raw);
      Raster.Fill (Self.Work, Path, To_Device, Non_Zero, Self.Width,
                   Self.Height, Self.Raw);
      Cut (Self);
      if Self.Spans.Count = 0 then
         return;
      end if;
      Prepare (Self);
      if Back.A = 1.0 and then Back.B = 0.0
        and then Back.C = 0.0 and then Back.D = 1.0
      then
         Paint_Aligned
           (Self.Layers (Self.Layer).Pixels.all, Rows,
            Self.Spans.Data (1 .. Self.Spans.Count),
            Image.Pixels, Image.Width, Image.Height,
            Truncated (Back.E), Truncated (Back.F), Part);
      else
         Paint_Picture
           (Self.Layers (Self.Layer).Pixels.all, Rows,
            Self.Spans.Data (1 .. Self.Spans.Count),
            Image, Back, Part, Opaque => False);
      end if;
   end Fill_Picture;

   ---------------------------------------------------------------------
   --  Storage
   ---------------------------------------------------------------------

   procedure Free (Self : in out Software_Canvas) is
   begin
      for C of Self.Clips loop
         Span_Buffers.Free (C.Spans);
         Free (C.Union);
         C := (others => <>);
      end loop;
      for L of Self.Layers loop
         Free (L.Pixels);
         L := (others => <>);
      end loop;
      Free (Self.Spare);
      Flat_Buffers.Free (Self.Flat);
      Raster.Free (Self.Work);
      Span_Buffers.Free (Self.Raw);
      Span_Buffers.Free (Self.Spans);
      Self.Clip := 0;
      Self.Layer := 0;
      Self.Skipped := 0;
      Self.Fade := 1.0;
   end Free;

end Adi.VG.Software;
