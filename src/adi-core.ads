--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0


pragma Ada_2022;

with Interfaces.C.Extensions;

package Adi.Core is
   pragma Elaborate_Body;
   type Pixel_Type is new Float;

   type Point is record
      X : Pixel_Type := 0.0;
      Y : Pixel_Type := 0.0;
   end record;

   type Mouse_Button is
     (Left_Button, Middle_Button, Right_Button, X1_Button, X2_Button);

   type Size_2D is record
      Width : Pixel_Type := 0.0;
      Height : Pixel_Type := 0.0;
   end record;

   --  Laid out as C would: its components in this order.
   type Rectangle is record
      X      : Pixel_Type := 0.0;
      Y      : Pixel_Type := 0.0;
      Width  : Pixel_Type := 0.0;
      Height : Pixel_Type := 0.0;
   end record
     with Convention => C;

   type Normalized is new Float range 0.0 .. 1.0;

   type Color is record
      R : Normalized := 0.0;
      G : Normalized := 0.0;
      B : Normalized := 0.0;
      A : Normalized := 1.0;
   end record;

   type Color_8 is record
      R : Unsigned_8 := 0;
      G : Unsigned_8 := 0;
      B : Unsigned_8 := 0;
      A : Unsigned_8 := 255;
   end record;

   function Color_R(C: Color) return Unsigned_8 is (Unsigned_8(C.R)*255);
   function Color_G(C: Color) return Unsigned_8 is (Unsigned_8(C.G)*255);
   function Color_B(C: Color) return Unsigned_8 is (Unsigned_8(C.B)*255);
   function Color_A(C: Color) return Unsigned_8 is (Unsigned_8(C.A)*255);
   function Normalize(C: Unsigned_8) return Normalized is (Normalized(Float(C)/255.0));
   function To_Unsigned_8(C: Normalized) return Unsigned_8 is (Unsigned_8(C*255.0));

   function To_Color(C: Color_8) return Color is ((Normalize(C.R),Normalize(C.G),Normalize(C.B),Normalize(C.A)));

    function Max (A, B : Size_2D) return Size_2D is
      ((Pixel_Type'Max(A.Width, B.Width), Pixel_Type'Max(A.Height, B.Height)));

   function Min (A, B : Size_2D) return Size_2D is
      ((Pixel_Type'Min(A.Width, B.Width), Pixel_Type'Min(A.Height, B.Height)));

   --  Minimum pixel dimension that can meaningfully be rendered (half a
   --  device pixel).  Use this instead of comparing against 0.0 to avoid
   --  sub-pixel rendering artefacts from floating-point rounding.
   Min_Visible_Px : constant Pixel_Type := 0.5;

   function Is_Visible_Px (V : Pixel_Type) return Boolean is
     (V >= Min_Visible_Px);

   function Has_Visible_Area (S : Size_2D) return Boolean is
     (S.Width >= Min_Visible_Px and then S.Height >= Min_Visible_Px);

   function Has_Visible_Area (R : Rectangle) return Boolean is
     (R.Width >= Min_Visible_Px and then R.Height >= Min_Visible_Px);

   --  Limits

   --  The magnitude of a length in pixels as layout resolves it from a
   --  style, a widget's or a document's, of the amount it is resolved
   --  from, and of a factor layout scales by (flex-grow, flex-shrink, an
   --  fr, a line-height number): past it, clamped to it, as CSS Values 4
   --  section 4 lets an implementation clamp to the range it supports
   --  (Blink's layout units hold as much). Sums and products of a few
   --  stay finite.
   Max_Length_Px : constant := 2.0 ** 25;

   --  The magnitude of a coordinate or extent handed the renderer as an
   --  integer (a clip, a texture or raster side): past it, saturated, so
   --  that the sum of two still fits a C int.
   Max_Device_Coordinate : constant := 2 ** 29;

   --  V clamped to plus or minus Max_Length_Px; not a number, 0.
   function Clamp_Length (V : Float) return Float;
   function Clamp_Length (V : Pixel_Type) return Pixel_Type is
     (Pixel_Type (Clamp_Length (Float (V))));

   --  V rounded to the nearest integer, floored or ceiled, saturated at
   --  plus or minus Max_Device_Coordinate; not a number, 0.
   function Device_Round (V : Float) return Integer;
   function Device_Floor (V : Float) return Integer;
   function Device_Ceiling (V : Float) return Integer;
   function Device_Round (V : Pixel_Type) return Integer is
     (Device_Round (Float (V)));
   function Device_Floor (V : Pixel_Type) return Integer is
     (Device_Floor (Float (V)));
   function Device_Ceiling (V : Pixel_Type) return Integer is
     (Device_Ceiling (Float (V)));

end Adi.Core;
