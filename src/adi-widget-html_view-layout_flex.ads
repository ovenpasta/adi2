--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  Flex containers in one layout: items sized and gathered into lines
--  for Adi.Layout_Util's flex solver, and lines sized across.
private package Adi.Widget.Html_View.Layout_Flex is

   --  The container's content height when its own height is declared,
   --  else Pixel_Type'Last.
   --  The container's declared content height, as its block resolved
   --  it, or Pixel_Type'Last while that is auto.
   function Fixed_Content_Height (C : Layout_Context) return Pixel_Type;

   procedure Start_Flex (C : Layout_Context; F : in out Flex_State; Style : Resolved_Style)
     with No_Inline;

   function Stretches
     (Items : Item_Measure_Array; I : Positive; Style : Resolved_Style) return Boolean;

   --  Item I's sizes as far as its preferred height, and the width
   --  that height is measured at when it is not declared.
   procedure Start_Flex_Item
     (C      : Layout_Context;
      F      : Flex_State;
      Items  : Item_Measure_Array;
      I      : Positive;
      Style  : Resolved_Style;
      Sizes  : out Flex_Item_Sizes;
      Across : out Pixel_Type)
     with No_Inline;

   --  Item I's sizes from its preferred height H, and what the solver
   --  places it by.
   procedure Finish_Flex_Item
     (C     : Layout_Context;
      F     : in out Flex_State;
      It    : Item_Measure;
      I     : Positive;
      Sizes : in out Flex_Item_Sizes;
      H     : Pixel_Type)
     with No_Inline;

   --  Cross size of the lines the items form, gaps included.
   function Lines_Cross
     (F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style) return Pixel_Type;

   --  The container's lines, the items' main sizes given out.
   procedure Start_Flex_Lines
     (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
     with No_Inline;

   --  Item I's height at the width given out; True when it is not
   --  what the lines were formed by.
   function Reheight (F : in out Flex_State; I : Positive; H : Pixel_Type) return Boolean
     with No_Inline;

   --  The lines again, from the heights the widths gave.
   procedure Reform_Flex_Lines
     (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
     with No_Inline;

   --  A trial pass only wants to know how wide the container's
   --  content gets.
   procedure Measure_Flex_Extent
     (C : in out Layout_Context;
      F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
     with No_Inline;

   --  Lay out Parent's children as flex items in the content box the
   --  enclosing block left open: Block_Left .. Block_Right from Y down.
   --  Leaves Y at the bottom of the container's content. What the
   --  container keeps while its items are laid out is on the heap.
   procedure Layout_Flex_Container
     (C       : in out Layout_Context;
      Parent  : Node;
      Style   : Resolved_Style;
      Link    : String);

end Adi.Widget.Html_View.Layout_Flex;
