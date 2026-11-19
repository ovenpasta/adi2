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
--  would reach the Vectors instance in the private part, whose body
--  breaks it.
package Adi.HTML_Floats is

   type Float_Side is (Left, Right);
   type Clear_Side is (None, Left, Right, Both);

   type Float_Area is private;

   --  No floats.
   procedure Reset (Area : out Float_Area)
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
      Left_Edge, Right_Edge : Pixel_Type) return Rectangle
     with Local_Restrictions => (No_Secondary_Stack);

   --  The room a line from Y down Height high has between Left_Edge and
   --  Right_Edge: the floats overlapping it cut it from either side.
   procedure Free_Range
     (Area        : Float_Area;
      Y, Height   : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Start, Stop : out Pixel_Type)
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
      Start, Stop : out Pixel_Type)
     with Local_Restrictions => (No_Secondary_Stack);

   --  The bottom of the lowest float, or Top when there are none.
   function Bottom (Area : Float_Area; Top : Pixel_Type := 0.0) return Pixel_Type
     with Local_Restrictions => (No_Secondary_Stack);

   function Is_Empty (Area : Float_Area) return Boolean
     with Local_Restrictions => (No_Secondary_Stack);

private

   type Placed is record
      Side : Float_Side;
      Box  : Rectangle;
   end record;

   package Placed_Vectors is new Ada.Containers.Vectors (Positive, Placed);

   type Float_Area is record
      Floats      : Placed_Vectors.Vector;
      --  No float goes higher than the top of one placed before it.
      Last_Top    : Pixel_Type := Pixel_Type'First;
   end record;

end Adi.HTML_Floats;
