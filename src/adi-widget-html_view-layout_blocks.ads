--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  The flow of one layout: each element opened as a block or an inline
--  box, its content laid out, and the element closed.
private package Adi.Widget.Html_View.Layout_Blocks is

   --  The recursion over the page's nesting: each element's state is
   --  on the heap and its steps in the helpers above, whose frames are
   --  gone before its content is laid out.
   procedure Layout_Node
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String;
      As_Item      : Boolean := False);

end Adi.Widget.Html_View.Layout_Blocks;
