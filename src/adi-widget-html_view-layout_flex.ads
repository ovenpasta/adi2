--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;
with Adi.Layout_Util;                   use Adi.Layout_Util;

--  Flex containers in one layout: items sized and gathered into lines
--  for Adi.Layout_Util's flex solver, and lines sized across.
private package Adi.Widget.Html_View.Layout_Flex is

   --  The container's content height when its own height is declared,
   --  else Pixel_Type'Last.
   --  The container's declared content height, as its block resolved
   --  it, or Pixel_Type'Last while that is auto.
   function Fixed_Content_Height (C : Layout_Context) return Pixel_Type;

   --  Lay out Parent's children as flex items in the content box the
   --  enclosing block left open: Block_Left .. Block_Right from Y down.
   --  Leaves Y at the bottom of the container's content. What the
   --  container keeps while its items are laid out is on the heap.
   --  Panel is the container's, Insets its padding and border.
   procedure Layout_Flex_Container
     (C       : in out Layout_Context;
      Parent  : Node;
      Style   : Resolved_Style;
      Link    : String;
      Panel   : Positive;
      Insets  : Edge_Pixels);

end Adi.Widget.Html_View.Layout_Flex;
