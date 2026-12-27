--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Interfaces;

--  Vector graphics: the types a path, a canvas and its paints share. No
--  unit of Adi.VG depends on SDL.
package Adi.VG with SPARK_Mode, Always_Terminates is

   --  The magnitude a number read, a coordinate or a matrix entry is brought
   --  down to: the products of two, summed, never overflow a Float.
   Max_Magnitude : constant := 1.0E15;

   subtype Coordinate is Float range -Max_Magnitude .. Max_Magnitude;
   subtype Length is Coordinate range 0.0 .. Coordinate'Last;

   --  Callers are proven from its range alone.
   function Bounded (V : Float) return Coordinate is
     (Float'Max (-Max_Magnitude, Float'Min (V, Max_Magnitude)))
     with Annotate => (GNATprove, Hide_Info, "Expression_Function_Body");
   function Bounded (V : Long_Float) return Coordinate is
     (Coordinate
        (Long_Float'Max (-Max_Magnitude, Long_Float'Min (V, Max_Magnitude))))
     with Annotate => (GNATprove, Hide_Info, "Expression_Function_Body");

   type Point is record
      X, Y : Coordinate := 0.0;
   end record;

   --  Negative W or H: no rectangle at all.
   type Rect is record
      X, Y, W, H : Coordinate := 0.0;
   end record;

   Invalid_Rect : constant Rect := (0.0, 0.0, -1.0, -1.0);

   function Is_Valid (R : Rect) return Boolean is
     (R.W >= 0.0 and then R.H >= 0.0);

   --  The smallest holding both; an invalid one is left out.
   function Union (L, R : Rect) return Rect;

   ---------------------------------------------------------------------
   --  Matrices: x' = A x + C y + E, y' = B x + D y + F, SVG's order
   ---------------------------------------------------------------------

   type Matrix is record
      A : Coordinate := 1.0;
      B : Coordinate := 0.0;
      C : Coordinate := 0.0;
      D : Coordinate := 1.0;
      E : Coordinate := 0.0;
      F : Coordinate := 0.0;
   end record;

   Identity : constant Matrix := (others => <>);

   function Translation (X, Y : Coordinate) return Matrix is
     ((1.0, 0.0, 0.0, 1.0, X, Y));
   function Scaling (X, Y : Coordinate) return Matrix is
     ((X, 0.0, 0.0, Y, 0.0, 0.0));
   --  Angles in radians.
   function Rotation (Angle : Coordinate) return Matrix;
   function Shearing (X, Y : Coordinate) return Matrix;

   --  Inner applied first, then Outer: SVG writes Outer Inner.
   function Multiply (Inner, Outer : Matrix) return Matrix;

   function Is_Invertible (M : Matrix) return Boolean;
   function Inverse (M : Matrix) return Matrix
     with Pre => Is_Invertible (M);

   function Map (M : Matrix; P : Point) return Point is
     ((Bounded (P.X * M.A + P.Y * M.C + M.E),
       Bounded (P.X * M.B + P.Y * M.D + M.F)))
     with Annotate => (GNATprove, Hide_Info, "Expression_Function_Body");
   --  The bounds of R once mapped.
   function Map (M : Matrix; R : Rect) return Rect;

   ---------------------------------------------------------------------
   --  Painting
   ---------------------------------------------------------------------

   type Fill_Rule is (Non_Zero, Even_Odd);
   type Line_Cap is (Butt, Round, Square);
   type Line_Join is (Miter, Round, Bevel);

   subtype Unit is Float range 0.0 .. 1.0;

   function Clamp (V : Float) return Unit is
     (Float'Max (0.0, Float'Min (V, 1.0)));

   --  Straight alpha.
   type Color is record
      R, G, B : Unit := 0.0;
      A       : Unit := 1.0;
   end record;

   type Spread_Method is (Pad, Reflect, Repeat);

   type Gradient_Stop is record
      Offset : Unit := 0.0;
      Color  : VG.Color;
   end record;

   --  Stops of one gradient, and lengths of one dash array: limits listed
   --  in docs/limits.md.
   subtype Stop_Number is Natural range 0 .. 64;
   subtype Dash_Number is Natural range 0 .. 128;

   type Gradient_Stops is array (Positive range <>) of Gradient_Stop;

   --  0xAARRGGBB, premultiplied, rows top down without padding.
   type Pixel_Array is
     array (Natural range <>) of Interfaces.Unsigned_32;

   --  The sides of a canvas or a picture: a pixel's index is a Natural.
   subtype Side is Natural range 0 .. 2 ** 15 - 1;

   type Picture (Width, Height : Side; Last : Integer) is record
      Pixels : Pixel_Array (0 .. Last);
   end record
     with Predicate => Picture.Last = Picture.Width * Picture.Height - 1;
   type Picture_Access is access Picture;

   --  A pixel with its colour by its alpha, and the other way.
   function Premultiplied (P : Interfaces.Unsigned_32) return Interfaces.Unsigned_32;
   function Straight (P : Interfaces.Unsigned_32) return Interfaces.Unsigned_32;

   type Paint_Kind is (Solid, Linear_Gradient, Radial_Gradient);

   --  Gradient_To_User maps the space a gradient's points are in to the
   --  path's.
   type Paint (Kind : Paint_Kind; Stop_Count : Stop_Number) is record
      case Kind is
         when Solid =>
            Color : VG.Color;
         when Linear_Gradient | Radial_Gradient =>
            Spread           : Spread_Method := Pad;
            Gradient_To_User : Matrix;
            Stops            : Gradient_Stops (1 .. Stop_Count);
            --  Linear: from P1 to P2. Radial: the focus P1, the centre P2
            --  and its radius.
            P1, P2           : Point;
            Radius           : Length := 0.0;
      end case;
   end record;

   type Dash_Array is array (Positive range <>) of Length;

   type Stroke_Style (Dash_Count : Dash_Number) is record
      Width       : Length     := 1.0;
      Cap         : Line_Cap   := Butt;
      Join        : Line_Join  := Miter;
      Miter_Limit : Length     := 4.0;
      Dash_Offset : Coordinate := 0.0;
      Dashes      : Dash_Array (1 .. Dash_Count);
   end record;

end Adi.VG;
