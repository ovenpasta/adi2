--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT AND FTL
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).
--  Ported from FreeType by way of plutovg, Copyright 2000-2014 David
--  Turner, Robert Wilhelm, and Werner Lemberg (FTL).

pragma Ada_2022;

with Adi.VG.Buffers;
with Adi.VG.Paths;
private with Adi.VG.Strokes;
with Interfaces;

--  A path's coverage, as runs of pixels: FreeType's gray rasterizer, as
--  plutovg carries it, exact in area.
private package Adi.VG.Raster with SPARK_Mode, Always_Terminates is

   type Span is record
      X, Y     : Side := 0;
      Length   : Side range 1 .. Side'Last := 1;
      Coverage : Interfaces.Unsigned_8 := 0;
   end record;

   package Span_Buffers is new Buffers (Span, (others => <>));

   --  Storage kept between calls: one for each canvas, which frees it.
   type Workspace is limited private;

   procedure Free (Work : in out Workspace) with Global => null;

   --  Path mapped by To_Device, its coverage within 0 .. Width - 1 and
   --  0 .. Height - 1 appended to Spans: by row, then left to right,
   --  never overlapping.
   procedure Fill
     (Work          : in out Workspace;
      Path          : Paths.Path;
      To_Device     : Matrix;
      Rule          : Fill_Rule;
      Width, Height : Side;
      Spans         : in out Span_Buffers.Buffer)
     with Global => null;

   --  The outline of Path's stroke, dashed as Style says, filled.
   procedure Stroke
     (Work          : in out Workspace;
      Path          : Paths.Path;
      To_Device     : Matrix;
      Style         : Stroke_Style;
      Width, Height : Side;
      Spans         : in out Span_Buffers.Buffer)
     with Global => null;

private

   --  In 1 / 256 of a pixel, or a count of pixels.
   type Fixed is range -2 ** 63 .. 2 ** 63 - 1;

   --  Any point of a path.
   subtype Position is Fixed range -2 ** 58 .. 2 ** 58;

   type Vector is record
      X, Y : Position := 0;
   end record;

   --  The canvas's columns, and what is left and right of it.
   subtype Column is Fixed range -1 .. 2 ** 15;
   subtype Row is Fixed range -2 ** 50 .. 2 ** 50;

   --  Sums of signed values, which wrap around.
   subtype Sum is Interfaces.Unsigned_64;

   --  A pixel edges cross: how far down they go in all, and twice the area
   --  between them and the pixel's left side.
   type Cell is record
      X     : Integer range -1 .. Side'Last := 0;
      --  The next one to the right in its row, 0 for none.
      Next  : Natural := 0;
      Cover : Sum := 0;
      Area  : Sum := 0;
   end record;

   package Cell_Buffers is new Buffers (Cell, (others => <>));
   package Row_Buffers is new Buffers (Natural, 0);

   --  Halvings of one curve: 36 to a chord Is_Flat measures, 15 to flat.
   Max_Depth : constant := 60;

   --  Curves end first, 3 more points for each half pending.
   type Curve_Stack is array (1 .. 3 * Max_Depth + 4) of Vector;

   type Cell_Table is limited record
      Cells         : Cell_Buffers.Buffer;
      --  Each row's first cell, 0 for none: all 0 between calls.
      Rows          : Row_Buffers.Buffer;
      Width, Height : Side := 0;
      --  The rows that have cells.
      First_Row     : Positive := Positive'Last;
      Last_Row      : Natural := 0;
      --  The pixel the edge being drawn is in, and what is to be added to it.
      X             : Column := -1;
      Y             : Row := -1;
      Cover, Area   : Sum := 0;
      Curves        : Curve_Stack;
   end record;

   type Workspace is limited record
      Table   : Cell_Table;
      Pen     : Strokes.Workspace;
      Outline : Paths.Path;
   end record;

end Adi.VG.Raster;
