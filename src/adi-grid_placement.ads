--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Layout_Util;

--  Where a grid's items go: CSS Grid 8.5 placement, flowing by row. For
--  grid-auto-flow: column the caller gives rows for columns and columns
--  for rows, here and in what comes back.
--
--  The cells taken are a bit set of columns for each row an item covers.
--  A search reads the rows of the area it tries and the words of their
--  bit sets, never the items placed so far: the auto-placement cursor
--  keeps the columns its window of rows takes as a queue of unions, and
--  slides it a row at a time; packing densely, an item starts where the
--  last one of its spans and column went. Placing items over C columns
--  costs about (rows the cursor passes + rows the items span) x
--  ceil (C / 64) word reads. It holds 8 x ceil (C / 64) bytes and a map
--  node for each row an item covers, and as much again for each row of
--  the tallest window.
package Adi.Grid_Placement is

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
   --  has a cursor starting from the first cell. An inactive child is
   --  left at row and column 1, spanning one, and takes no cells; it
   --  makes the grid a row at least.
   --
   --  Charge, where given, is told the steps taken since the last call
   --  after each item; what it raises ends the placement.
   procedure Place
     (Columns      : in out Natural;
      Rows         : in out Natural;
      Most_Columns : Positive;
      Most_Rows    : Positive;
      Dense        : Boolean;
      Children     : Adi.Layout_Util.Grid_Child_Info_Array;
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

   --  The same for a widget's grid: packed sparsely, with no implicit
   --  columns.
   procedure Place
     (Columns       : Positive;
      Explicit_Rows : Natural;
      Children      : Adi.Layout_Util.Grid_Child_Info_Array;
      Row_Start     : out Natural_Array;
      Col_Start     : out Natural_Array;
      Row_Span      : out Natural_Array;
      Col_Span      : out Natural_Array;
      Rows          : out Natural);

private

   --  Steps the last Place took: rows looked up, words read. Testing
   --  reads it.
   type Work_Count is mod 2 ** 64;
   Work : Work_Count := 0;

end Adi.Grid_Placement;
