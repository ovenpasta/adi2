--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT AND FTL
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).
--  Ported from FreeType by way of plutovg, Copyright 2000-2014 David
--  Turner, Robert Wilhelm, and Werner Lemberg (FTL).

pragma Ada_2022;

private with Adi.VG.Buffers;
with Adi.VG.Paths;

--  Strokes as shapes to fill.
package Adi.VG.Strokes with SPARK_Mode, Always_Terminates is

   --  Storage kept between calls; its owner frees it.
   type Workspace is limited private;

   procedure Free (Work : in out Workspace) with Global => null;

   --  The outline of Path's stroke, dashed as Style says, appended to
   --  Result in device pixels, to be filled Non_Zero. The width is scaled
   --  by the mean of To_Device's scales, the same in every direction.
   procedure Outline
     (Work      : in out Workspace;
      Path      : Paths.Path;
      To_Device : Matrix;
      Style     : Stroke_Style;
      Result    : in out Paths.Path)
     with Global => null;

private

   --  Lengths are in 1 / 64 of a pixel, angles and ratios in 1 / 65536 (of
   --  a degree): FreeType's fixed point, whose rounding the shapes keep.
   type Fixed is range -2 ** 63 .. 2 ** 63 - 1;

   --  Points and lengths: what is farther out is brought to the edge.
   subtype Extent is Fixed range -2 ** 45 .. 2 ** 45;

   type Vector is record
      X, Y : Extent := 0;
   end record;

   type Border_Point is record
      At_Point   : Vector;
      --  One of a curve's two control points; its end follows them.
      Is_Control : Boolean := False;
   end record;

   package Point_Buffers is new Buffers (Border_Point, (others => <>));

   --  One side of the subpath being stroked.
   type Border is limited record
      Points  : Point_Buffers.Buffer;
      --  The last point ends a line, and moves to where a join wants it.
      Movable : Boolean := False;
   end record;

   Unity     : constant Fixed := 2 ** 16;
   Half_Turn : constant Fixed := 180 * 2 ** 16;
   Quarter   : constant Fixed := Half_Turn / 2;

   subtype Angle is Fixed range -2 ** 29 .. 2 ** 29;
   --  A direction of the path.
   subtype Bearing is Angle range -2 ** 27 .. 2 ** 27;

   type Stroker is record
      Radius       : Fixed range 1 .. 2 ** 30 := 1;
      Miter_Limit  : Fixed range Unity .. 2 ** 32 := Unity;
      Cap          : Line_Cap := Butt;
      Join         : Line_Join := Miter;

      --  The directions into the corner at Center, and out of it.
      In_Angle     : Bearing := 0;
      Out_Angle    : Bearing := 0;
      Center       : Vector;
      --  Of the last line, 0 after a curve.
      Line_Length  : Extent := 0;

      Is_Started   : Boolean := False;
      Start        : Vector;
      Start_Angle  : Bearing := 0;
      Start_Length : Extent := 0;
      --  Whether a border may fold back at a curve tighter than the radius:
      --  round joins and caps cover it.
      Check_Folds  : Boolean := False;
   end record;

   --  A curve's end first.
   type Bezier is array (0 .. 3) of Vector;

   --  Past these halvings a cusp is let be.
   Max_Depth : constant := 11;
   type Curve_Stack is array (0 .. Max_Depth) of Bezier;

   type Workspace is limited record
      Right, Left : Border;
      Curves      : Curve_Stack;
      Dashed      : Paths.Path;
   end record;

end Adi.VG.Strokes;
