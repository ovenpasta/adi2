--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  Grid containers in one layout: tracks sized and items placed in
--  their cells for Adi.Layout_Util's grid solver.
private package Adi.Widget.Html_View.Layout_Grid is

   --  A grid item's percentage sizes are of its cell, which the
   --  tracks are still being sized from: none, until it has one.
   function Is_Pct (S : Size_Value) return Boolean;

   function Before_Cell (S : Size_Value; Declared : Pixel_Type)
     return Pixel_Type;

   --  A grid's tracks and its items' places on them, from what its
   --  items need across.
   procedure Size_Grid
     (C     : Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
     with No_Inline;

   --  Measured, each column holds its own content; flexible
   --  columns then grow to one shared fraction, as wide as the
   --  widest of them needs per fr, which is what they get when
   --  the container is laid out at the width reported here.
   procedure Measure_Grid_Extent (C : in out Layout_Context; G : Grid_State)
     with No_Inline;

   --  Item I's border-box width in its cell.
   procedure Size_Grid_Box
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive)
     with No_Inline;

   --  The rows from the heights its items need, and each item's box.
   procedure Place_Grid_Boxes
     (C : Layout_Context; G : in out Grid_State; Items : Item_Measure_Array)
     with No_Inline;

   --  Lay out Parent's children as grid items, as Layout_Flex_Container
   --  does for flex items. What the grid keeps while its items are
   --  laid out is on the heap.
   procedure Layout_Grid_Container
     (C       : in out Layout_Context;
      Parent  : Node;
      Style   : Resolved_Style;
      Link    : String);

end Adi.Widget.Html_View.Layout_Grid;
