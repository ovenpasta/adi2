--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  Tables in one layout: rows, captions and cells collected, columns
--  and rows sized from the cells and the table's attributes, and cells
--  stretched to their rows.
private package Adi.Widget.Html_View.Layout_Table is

   --  Some child of Table, a table's own node, is displayed as a
   --  caption. Its display is its rules' alone: nothing inherits it.
   function Has_Caption (C : Layout_Context; Table : Node) return Boolean
     with No_Inline;

   --  A table's cellspacing, captions, and rows in document order, in
   --  or out of a group; then its cells on the grid, each taking the
   --  first column its row has free and holding the rows and columns
   --  it spans; then the sizes it is laid out by.
   procedure Collect_Table
     (C      : Layout_Context;
      T      : in out Table_State;
      Parent : Node;
      Style  : Resolved_Style)
     with No_Inline;

   --  What a spanning cell needs beyond its columns, spread evenly
   --  over them.
   procedure Widen
     (Cols : in out Layout_Util.Pixel_Array; Spacing : Pixel_Type;
      C    : Table_Cell; Need : Pixel_Type);

   --  Where cell C's box starts: at its first column, or in rtl at
   --  its last, the leftmost it spans.
   function Cell_X (T : Table_State; C : Table_Cell) return Pixel_Type;

   --  A cell's width across its columns and the spacing between them.
   function Span_Width (T : Table_State; C : Table_Cell) return Pixel_Type;

   --  A cell's declared width, once its content's widths are known:
   --  a length is a minimum too; a percentage of the table only what
   --  the column would have, which the other columns' minimums come
   --  out of.
   procedure Declare_Cell_Width (Ctx : Layout_Context; T : in out Table_State; CI : Positive)
     with No_Inline;

   --  The columns' widths from their cells' widths: those of single
   --  cells first, then what spans add; and the table's width, as wide
   --  as the box when laid out for real, else as its content allows
   --  within it.
   procedure Share_Columns (T : in out Table_State)
     with No_Inline;

   --  The rows' declared heights, and where the columns start.
   procedure Start_Rows (C : Layout_Context; T : in out Table_State)
     with No_Inline;

   --  A cell's rows grown to what it needs, its content's height or a
   --  declared height.
   procedure Fit_Cell_Rows (Ctx : Layout_Context; T : in out Table_State; CI : Positive)
     with No_Inline;

   --  Where the rows start, and the backgrounds of those that draw
   --  one, beneath their cells.
   procedure Place_Rows (C : Layout_Context; T : in out Table_State)
     with No_Inline;

   --  A cell laid out: its own panel, the first thing it added, fills
   --  its rows; what it holds moves down by its vertical-align.
   procedure Stretch_Cell
     (Ctx       : Layout_Context;
      T         : Table_State;
      C         : Table_Cell;
      Mark      : Natural;
      Link_Mark : Natural)
     with No_Inline;

   --  The source of item an element is.
   function Element_Source (Element : Positive) return Item_Source;

   --  The margins of a caption, of style S, in a table Used_W wide.
   function Caption_Margins
     (C : Layout_Context; Idx : Positive; Style : Resolved_Style; Used_W : Pixel_Type)
     return Edge_Pixels
     with No_Inline;

   --  An element displayed as a table: its content's widths, its
   --  captions wrapping to its width, so that they widen it to their
   --  narrowest rather than their widest.
   procedure Table_Content_Widths
     (C            : in out Layout_Context;
      Parent       : Node;
      Element      : Positive;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type);

   --  What each cell needs across.
   procedure Measure_Table_Cells (C : in out Layout_Context; T : in out Table_State; Parent : Node)
     with No_Inline;

   --  The captions: none narrower than its content can be; then each
   --  above the rows, with its margins.
   procedure Lay_Out_Captions
     (C : in out Layout_Context;
      T : in out Table_State; Parent : Node; Style : Resolved_Style; Link : String)
     with No_Inline;

   --  Rows as tall as their cells: single-row cells first, then those
   --  spanning rows, measured at the widths now known.
   procedure Fit_Table_Rows (C : in out Layout_Context; T : in out Table_State; Parent : Node)
     with No_Inline;

   --  Cells, stretched to their rows, their content where their
   --  vertical-align puts it.
   procedure Lay_Out_Table_Cells
     (C : in out Layout_Context; T : in out Table_State; Parent : Node; Link : String)
     with No_Inline;

   --  Lay out a table's captions and rows in the content box its block
   --  left open, as Layout_Grid_Container does for grid items. Cells
   --  sit on a grid by colspan and rowspan; columns share the width by
   --  their cells' min- and max-content widths; rows are as tall as
   --  their tallest cell, and every cell stretches to its rows, its
   --  content placed by its vertical-align. cellspacing spaces cells.
   --  What the table holds is on the heap; a cell, an element item,
   --  is measured and laid out with the table as its parent, which an
   --  element item's layout does not read.
   procedure Layout_Table_Container
     (C      : in out Layout_Context;
      Parent : Node;
      Style  : Resolved_Style;
      Link   : String);

end Adi.Widget.Html_View.Layout_Table;
