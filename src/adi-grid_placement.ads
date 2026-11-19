--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Layout_Util;

--  Where a grid's items go: CSS Grid 8.5 placement, sparse, with no
--  implicit columns.
--
--  The cells taken are a bit set of columns for each row an item covers.
--  A search reads the rows of the area it tries and the words of their
--  bit sets, never the items placed so far: the auto-placement cursor
--  keeps the columns its window of rows takes as a queue of unions, and
--  slides it a row at a time. Placing items over C columns costs about
--  (rows the cursor passes + rows the items span) x ceil (C / 64) word
--  reads. It holds 8 x ceil (C / 64) bytes and a map node for each row
--  an item covers, and as much again for each row of the tallest window.
package Adi.Grid_Placement is

   type Natural_Array is array (Positive range <>) of Natural;

   --  Children's first rows and columns and the rows and columns they
   --  span, indexed as Children; Rows the rows the grid comes to,
   --  Explicit_Rows at least.
   --
   --  Spans are at most Max_Grid_Span and never reach past the last
   --  column. Items with both lines go where they ask, overlap or not.
   --  Items with only a row take the first free columns in it after the
   --  ones this step already placed in that row; failing that, the first
   --  column. The rest follow one cursor through the grid, row by row, to
   --  the first area free of everything placed so far; an item with only
   --  a column moves the cursor down to a row where that column is free.
   --  An inactive child is left at row and column 1, spanning one, and
   --  takes no cells; it makes the grid a row at least.
   procedure Place
     (Columns       : Positive;
      Explicit_Rows : Natural;
      Children      : Adi.Layout_Util.Grid_Child_Info_Array;
      Row_Start     : out Natural_Array;
      Col_Start     : out Natural_Array;
      Row_Span      : out Natural_Array;
      Col_Span      : out Natural_Array;
      Rows          : out Natural)
   with Pre =>
     Row_Start'First = Children'First and then Row_Start'Last = Children'Last
     and then Col_Start'First = Children'First and then Col_Start'Last = Children'Last
     and then Row_Span'First = Children'First and then Row_Span'Last = Children'Last
     and then Col_Span'First = Children'First and then Col_Span'Last = Children'Last;

private

   --  Steps the last Place took: rows looked up, words read. Testing
   --  reads it.
   type Work_Count is mod 2 ** 64;
   Work : Work_Count := 0;

end Adi.Grid_Placement;
