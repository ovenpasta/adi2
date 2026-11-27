--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Core; use Adi.Core;

private with Ada.Containers.Vectors;

--  The floats of one block formatting context, in its coordinates: where
--  a new one goes, and what room they leave a line or a block beside
--  them. CSS 2.1 section 9.5.1, without floats that start beside content
--  already on their line. No secondary stack: every subprogram carries
--  Local_Restrictions => (No_Secondary_Stack). A package-wide aspect
--  would reach the Vectors instances in the private part, whose bodies
--  break it.
--
--  No float goes higher than one placed before it (Place is the only
--  way in), so the floats of a side are kept in placement order, which
--  is the order of their tops. Over them is a merge-sort tree: each
--  aligned run of 2 ** L of them, ordered by bottom, with the farthest
--  edge from each on. A query splits the floats whose tops are above
--  its band into at most one run a level and searches each, so the
--  room of a line or a block and the next bottom a band meets take
--  steps growing with the square of the logarithm of the floats, and
--  placing one appends to the runs it ends, a logarithm of steps on
--  average. Steps counts the work: one for each run searched, each
--  halving of a search and each float merged into a run, saturating at
--  Natural'Last.
package Adi.HTML_Floats is

   type Float_Side is (Left, Right);
   type Clear_Side is (None, Left, Right, Both);

   type Float_Area is private;

   --  No floats.
   procedure Reset (Area : out Float_Area)
     with Local_Restrictions => (No_Secondary_Stack);

   --  Source's floats moved to Target, whose own are dropped; Source is
   --  left without floats. Nothing is copied.
   procedure Move (Target : in out Float_Area; Source : in out Float_Area)
     with Local_Restrictions => (No_Secondary_Stack);

   --  A float of Width by Height on Side, in a containing block whose
   --  content runs from Left_Edge to Right_Edge: its box, no higher than
   --  Top nor than any float placed before it, as far to its side as the
   --  floats already there allow, and lower down where it does not fit.
   --  One wider than the block goes below what it would meet, at its own
   --  edge: a right one then overflows the left edge, as in browsers.
   --  Negative sizes count as zero. The float is then part of the area.
   function Place
     (Area                  : in out Float_Area;
      Side                  : Float_Side;
      Width                 : Pixel_Type;
      Height                : Pixel_Type;
      Top                   : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Steps                 : in out Natural) return Rectangle
     with Local_Restrictions => (No_Secondary_Stack);

   --  The room a line from Y down Height high has between Left_Edge and
   --  Right_Edge: the floats overlapping it cut it from either side.
   procedure Free_Range
     (Area        : Float_Area;
      Y, Height   : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Start, Stop : out Pixel_Type;
      Steps       : in out Natural)
     with Local_Restrictions => (No_Secondary_Stack);

   --  The first Y at or below Top clear of the floats on Side.
   function Clear_Y (Area : Float_Area; Side : Clear_Side; Top : Pixel_Type) return Pixel_Type
     with Local_Restrictions => (No_Secondary_Stack);

   --  Where a box that may not overlap floats (a table, a block with its
   --  own context) goes: the first Y at or below Top where Width fits
   --  beside them between Left_Edge and Right_Edge, and the room there. One that
   --  fits nowhere goes below every float.
   procedure Fit
     (Area        : Float_Area;
      Width       : Pixel_Type;
      Height      : Pixel_Type;
      Top         : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Y           : out Pixel_Type;
      Start, Stop : out Pixel_Type;
      Steps       : in out Natural)
     with Local_Restrictions => (No_Secondary_Stack);

   --  The bottom of the lowest float, or Top when there are none.
   function Bottom (Area : Float_Area; Top : Pixel_Type := 0.0) return Pixel_Type
     with Local_Restrictions => (No_Secondary_Stack);

   function Is_Empty (Area : Float_Area) return Boolean
     with Local_Restrictions => (No_Secondary_Stack);

private

   --  A float: its top, its bottom, the Y a line clears it at (its
   --  bottom less Slack: a line from there down does not meet it), and
   --  its edge into the context (a left float's right edge, a right
   --  float's left edge).
   type Placed is record
      Top, Bottom, Clear, Edge : Pixel_Type;
   end record;

   package Placed_Vectors is new Ada.Containers.Vectors (Positive, Placed);
   package Index_Vectors is new Ada.Containers.Vectors (Positive, Positive);
   package Pixel_Vectors is new Ada.Containers.Vectors (Positive, Pixel_Type);

   --  The floats of one side, in placement order, and their runs: run J
   --  of level L (L >= 1) holds floats J * 2 ** L + 1 .. (J + 1) * 2 ** L,
   --  ordered by bottom, and is made in Runs once its last float is
   --  placed, after those made before it (Run_Start): an entry of Runs
   --  is a float's index, and the same entry of Run_Edges the farthest
   --  edge of it and of those after it in its run. Two vectors of
   --  elementary values rather than one of records keeps their
   --  instances' frames static.
   type Side_Floats is record
      Floats    : Placed_Vectors.Vector;
      Runs      : Index_Vectors.Vector;
      Run_Edges : Pixel_Vectors.Vector;
      --  The lowest bottom of them all, Pixel_Type'First for none.
      Lowest : Pixel_Type := Pixel_Type'First;
   end record;

   type Side_Pair is array (Float_Side) of Side_Floats;

   type Float_Area is record
      Sides       : Side_Pair;
      --  No float goes higher than the top of one placed before it.
      Last_Top    : Pixel_Type := Pixel_Type'First;
   end record;

end Adi.HTML_Floats;
