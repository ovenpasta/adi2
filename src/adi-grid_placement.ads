--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Finalization;
with Adi.Core;        use Adi.Core;
with Adi.CSS_Styles;  use Adi.CSS_Styles;
with Adi.Heap_Arrays;
with Adi.Layout_Util; use Adi.Layout_Util;

--  A grid container's layout, a widget's or a document's: its items on
--  its lines, its tracks sized and the items' cells. The caller measures
--  the items and resolves the lengths. In order: Repeats_Of for each
--  axis, Start_Grid, Put_On_Lines for each item, Place_Items, Set_Need
--  for each item across, Size_Columns, Find_Cells, Set_Need down,
--  Size_Rows, Find_Cells.
--
--  Place is CSS Grid 8.5 placement, flowing by row; Place_Items gives
--  it rows for columns under grid-auto-flow: column. The cells taken
--  are a bit set of columns for each row an item covers. A search
--  reads the rows of the area it tries and the words of their bit
--  sets, never the items placed so far: the auto-placement cursor
--  keeps the columns its window of rows takes as a queue of unions,
--  and slides it a row at a time; packing densely, an item starts
--  where the last one of its spans and column went. Placing items
--  over C columns costs about (rows the cursor passes + rows the
--  items span) x ceil (C / 64) word reads. It holds 8 x ceil (C / 64)
--  bytes and a map node for each row an item covers, and as much
--  again for each row of the tallest window.
package Adi.Grid_Placement is

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  An item's row line and row span, a grid's rows as declared and
   --  repeated, and a grid's columns: more are read as these.
   Max_Grid_Row_Line : constant := 65_536;
   Max_Grid_Columns  : constant := 1024;
   --  Rows past their first the items of a grid span together: past it,
   --  an item spans one.
   Max_Grid_Row_Spans : constant := 65_536;

   type Natural_Array is array (Positive range <>) of Natural;

   --  The last row Span rows from R cover, Natural'Last at most.
   function Last_Row (R, Span : Positive) return Positive is
     (if R > Natural'Last - (Span - 1) then Natural'Last else R + (Span - 1));

   --  Children's first rows and columns and the rows and columns they
   --  span, indexed as Children. Columns and Rows are the explicit
   --  grid's, and then what it comes to with the implicit tracks after it.
   --
   --  Spans are at most Max_Grid_Span. Columns are added for the items
   --  that need them, up to Most_Columns, and no item reaches past the
   --  last. A row past Most_Rows is Most_Rows, and a span may reach past
   --  it. Items with both lines go where they ask, overlap or not.
   --  Items with only a row take the first free columns in it after the
   --  ones this step already placed in that row, or under Dense the first
   --  free ones; failing that, the first column. The rest follow one
   --  cursor through the grid, row by row, to the first area free of
   --  everything placed so far; an item with only a column moves the
   --  cursor down to a row where that column is free. Under Dense each
   --  has a cursor starting from the first cell.
   --
   --  Charge, where given, is told the steps taken since the last call
   --  after each item; what it raises ends the placement.
   procedure Place
     (Columns      : in out Natural;
      Rows         : in out Natural;
      Most_Columns : Positive;
      Most_Rows    : Positive;
      Dense        : Boolean;
      Children     : Grid_Child_Info_Array;
      Row_Start    : out Natural_Array;
      Col_Start    : out Natural_Array;
      Row_Span     : out Natural_Array;
      Col_Span     : out Natural_Array;
      Charge       : access procedure (Steps : Natural) := null)
   with Pre =>
     Columns <= Most_Columns
     and then Row_Start'First = Children'First and then Row_Start'Last = Children'Last
     and then Col_Start'First = Children'First and then Col_Start'Last = Children'Last
     and then Row_Span'First = Children'First and then Row_Span'Last = Children'Last
     and then Col_Span'First = Children'First and then Col_Span'Last = Children'Last;

   type Line_Array is array (Positive range <>) of Integer;
   package Heap_Lines is new Adi.Heap_Arrays (Integer, Line_Array, 0);
   package Heap_Cells is new Adi.Heap_Arrays (Natural, Natural_Array, 1);
   package Heap_Infos is new Adi.Heap_Arrays
     (Grid_Child_Info, Grid_Child_Info_Array, (others => <>));
   package Heap_Needs is new Adi.Heap_Arrays (Track_Item, Track_Item_Array, (others => <>));
   package Heap_Rectangles is new Adi.Heap_Arrays
     (Rectangle, Rectangle_Array, (others => 0.0));
   type Pixel_Array_Access is access Pixel_Array;

   type Grid_Axis is (Column_Axis, Row_Axis);

   type Axis_Frame (Count : Natural) is limited record
      --  How often the template's auto-repeat is repeated, and the
      --  implicit tracks before the template.
      Repeats : Positive := 1;
      Lead    : Natural := 0;
      --  Each item's line, or Auto_Line, and then the first track it is
      --  on and how many it spans.
      Lines_H : Heap_Lines.Holder (1, Count);
      First_H, Span_H : Heap_Cells.Holder (1, Count);
      --  Tracks the items cover in all: what sizing them costs.
      Covered : Natural := 0;
      Gap     : Pixel_Type := 0.0;
      Sizes   : Pixel_Array_Access;
      --  From Find_Cells: where the track after each line starts, from
      --  the content box's start side. The track before the line ends
      --  Break earlier.
      Starts  : Pixel_Array_Access;
      Break   : Pixel_Type := 0.0;
   end record;

   --  What a grid of Count items keeps while it is laid out.
   type Grid_Frame (Count : Natural) is new Ada.Finalization.Limited_Controlled with record
      Explicit   : Grid_Layout_Context;
      Cols, Rows : Axis_Frame (Count);
      Kids_H     : Heap_Infos.Holder (1, Count);
      --  The items as the axis being sized takes them.
      Needs_H    : Heap_Needs.Holder (1, Count);
      Cells_H    : Heap_Rectangles.Holder (1, Count);
   end record;

   overriding procedure Finalize (G : in out Grid_Frame);

   --  How often the auto-repeat of a grid of Style is repeated on Axis,
   --  within the limits: as Size has room for, or where that is negative,
   --  none being definite, Most; failing both, as fill Least (CSS Grid
   --  7.2.3.2). To_Px, here and below, is a length in pixels, a
   --  percentage of Of_Size.
   function Repeats_Of
     (Style : Resolved_Style;
      Axis  : Grid_Axis;
      Size, Least, Most : Pixel_Type;
      To_Px : not null access function (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type)
      return Positive;

   --  The explicit grid of Style, its Repeats known.
   procedure Start_Grid (G : in out Grid_Frame; Style : Resolved_Style);

   --  Item I's lines in it.
   procedure Put_On_Lines (G : in out Grid_Frame; I : Positive; Item : Resolved_Style);

   --  No fewer columns than the items need side by side.
   function Columns_Reached (G : Grid_Frame) return Positive;

   --  The tracks the items go on, implicit ones added; Charge as Place's.
   procedure Place_Items
     (G      : in out Grid_Frame;
      Style  : Resolved_Style;
      Charge : access procedure (Steps : Natural) := null)
   with Pre => G.Cols.Sizes = null, Post => G.Cols.Sizes /= null and then G.Rows.Sizes /= null;

   --  What item I needs of its tracks, from its border-box sizes: Least
   --  and Most its own minimum and maximum. Definite: it has a size of
   --  its own, Min_Content and Max_Content. Automatic: its minimum is
   --  its content's (CSS Grid 6.6).
   procedure Set_Need
     (G    : in out Grid_Frame; Axis : Grid_Axis; I : Positive;
      Least, Most, Min_Content, Max_Content, Margins : Pixel_Type;
      Definite, Automatic : Boolean)
   with Pre => G.Cols.Sizes /= null;

   --  The columns and rows of a grid of Style from what its items need.
   --  Height: the space the rows had, or what they came to where it is
   --  not definite; percentages are then of that (CSS Grid 7.2.1).
   procedure Size_Columns
     (G     : in out Grid_Frame;
      Style : Resolved_Style;
      Space : Track_Space;
      To_Px : not null access function (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type)
   with Pre => G.Cols.Sizes /= null;
   procedure Size_Rows
     (G      : in out Grid_Frame;
      Style  : Resolved_Style;
      Space  : Track_Space;
      To_Px  : not null access function (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type;
      Height : out Pixel_Type)
   with Pre => G.Rows.Sizes /= null;

   --  Each item's cell in the content box Box, the tracks shared out as
   --  justify-content and align-content have it; Y and Height once there
   --  are rows.
   procedure Find_Cells (G : in out Grid_Frame; Style : Resolved_Style; Box : Rectangle)
   with Pre => G.Cols.Sizes /= null;

   --  Whether Item fills its cell in a grid of Style (CSS Grid 6.2).
   function Fills
     (Item, Style : Resolved_Style; Axis : Grid_Axis; Replaced : Boolean := False) return Boolean;

   --  The border-box size of an item in its cell, on the axis its size
   --  property is Size on: Declared what that comes to there, or
   --  Pixel_Type'Last; Room the cell less its margins; Insets its
   --  padding and border.
   function Item_Extent
     (Size  : Size_Value;
      Fills : Boolean;
      Declared, Least, Most, Room, Min_Content, Max_Content, Insets : Pixel_Type)
      return Pixel_Type;

   --  Where Item's box of Size sits in Cell in a grid of Style: auto
   --  margins take what there is before its alignment does (10.2).
   function In_Cell
     (Cell : Rectangle; Size : Size_2D; Margin : Edge_Pixels; Item, Style : Resolved_Style)
      return Rectangle;

private

   --  Steps the last Place took: rows looked up, words read. Testing
   --  reads it.
   type Work_Count is mod 2 ** 64;
   Work : Work_Count := 0;

end Adi.Grid_Placement;
