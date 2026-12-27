--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  Grid containers in one layout: their items measured for
--  Adi.Grid_Placement and laid out in the cells it gives.
private package Adi.Widget.Html_View.Layout_Grid is

   --  Lay out Parent's children as grid items, as Layout_Flex_Container
   --  does for flex items. What the grid keeps while its items are
   --  laid out is on the heap.
   procedure Layout_Grid_Container
     (C       : in out Layout_Context;
      Parent  : Node;
      Style   : Resolved_Style;
      Link    : String);

end Adi.Widget.Html_View.Layout_Grid;
