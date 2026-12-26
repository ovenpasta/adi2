--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  Tables in one layout: rows, captions and cells collected, columns
--  and rows sized from the cells and the table's attributes, cells
--  stretched to their rows, and collapsed borders chosen and drawn.
private package Adi.Widget.Html_View.Layout_Table is

   --  Src, an element Table displayed as a table: its content's widths,
   --  its captions wrapping to its width, so that they widen it to their
   --  narrowest rather than their widest.
   procedure Table_Content_Widths
     (C            : in out Layout_Context;
      Table        : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type);

   --  Lay out a table's captions and rows in the content box its block
   --  left open, as Layout_Grid_Container does for grid items; the
   --  captions outside its padding and border, Insets, Panel its panel,
   --  where it is displayed as a table. Cells
   --  sit on a grid by colspan and rowspan; columns share the width by
   --  their cells' min- and max-content widths; rows are as tall as
   --  their tallest cell, and every cell stretches to its rows, its
   --  content placed by its vertical-align. border-spacing spaces cells;
   --  where borders collapse, there is no spacing, each cell is inset
   --  by half its collapsed borders and the grid by half its edges',
   --  and the table draws them.
   --  What the table holds is on the heap; a cell, an element item,
   --  is measured and laid out with the table as its parent, which an
   --  element item's layout does not read.
   procedure Layout_Table_Container
     (C      : in out Layout_Context;
      Parent : Node;
      Style  : Resolved_Style;
      Link   : String;
      Panel  : Positive;
      Insets : Edge_Pixels);

end Adi.Widget.Html_View.Layout_Table;
