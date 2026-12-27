pragma Ada_2022;

with Adi.Core;         use Adi.Core;
with Adi.CSS_Parser;
with Adi.CSS_Styles;   use Adi.CSS_Styles;
with Adi.Grid_Areas;
with Adi.Grid_Placement; use Adi.Grid_Placement;
with Adi.Layout_Util;  use Adi.Layout_Util;
with Adi.Widget;       use Adi.Widget;
with Adi.Widget.Box;   use type Adi.Widget.Box.Box_Handle;
with Adi.Widget_Styles; use Adi.Widget_Styles;

with Test_Support;

procedure Layout_Flex_Grid_Test is
   Eps : constant Pixel_Type := 0.001;

   procedure Assert_True (Cond : Boolean; Msg : String)
     renames Test_Support.Assert;

   procedure Assert_Close
     (Actual, Expected : Pixel_Type; Msg : String) is
   begin
      Assert_True
        (abs (Actual - Expected) <= Eps,
         Msg & " actual=" & Actual'Image & " expected=" & Expected'Image);
   end Assert_Close;

   subtype Pixels is Adi.Layout_Util.Pixel_Array;

   --  A grid item: its style, and its min-content and max-content sizes.
   type Item is record
      Style     : Resolved_Style;
      Low, High : Size_2D := (0.0, 0.0);
   end record;
   type Item_Array is array (Positive range <>) of Item;

   function At_Cell (Column, Row : Natural := 0; Column_Span, Row_Span : Positive := 1)
     return Resolved_Style is
     ((Grid_Column      => Grid_Column_Value (Column),
       Grid_Row         => Grid_Row_Value (Row),
       Grid_Column_Span => Grid_Column_Span_Value (Column_Span),
       Grid_Row_Span    => Grid_Row_Span_Value (Row_Span),
       others           => <>));

   --  A grid of the columns Tracks.
   function Of_Columns (Tracks : Grid_Track_Array) return Resolved_Style is
     ((Display => Grid, Column_Tracks => Tracks_Id (Track_List (Tracks)), others => <>));

   --  Where Items go in a grid of Style in Box, rows as tall as they need
   --  where it has no height, and the grid's columns.
   procedure Lay_Out
     (Style   : Resolved_Style;
      Box     : Rectangle;
      Items   : Item_Array;
      Cells   : out Rectangle_Array;
      Columns : out Pixels)
   is
      G      : Grid_Frame (Items'Last);
      Height : Pixel_Type;

      function In_Px (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type is
        (Length_To_Px (L, Of_Size));

      --  An item with no minimum of its own, which a hidden overflow
      --  lets shrink to nothing.
      procedure Need (Axis : Grid_Axis; I : Positive; Low, High : Pixel_Type) is
      begin
         Set_Need
           (G, Axis, I,
            Least       => 0.0,
            Most        => Pixel_Type'Last,
            Min_Content => Low,
            Max_Content => High,
            Margins     => 0.0,
            Definite    => False,
            Automatic   =>
              not Is_Scroll_Container
                    (if Axis = Column_Axis then Items (I).Style.Overflow_X
                     else Items (I).Style.Overflow_Y));
      end Need;
   begin
      Start_Grid (G, Style);
      for I in Items'Range loop
         Put_On_Lines (G, I, Items (I).Style);
      end loop;
      Place_Items (G, Style);
      for I in Items'Range loop
         Need (Column_Axis, I, Items (I).Low.Width, Items (I).High.Width);
      end loop;
      Size_Columns (G, Style, (Definite, Box.Width), In_Px'Access);
      for I in Items'Range loop
         Need (Row_Axis, I, Items (I).High.Height, Items (I).High.Height);
      end loop;
      Size_Rows
        (G, Style,
         (if Box.Height > 0.0 then (Definite, Box.Height)
          else (Kind => Max_Content_Constraint, others => <>)),
         In_Px'Access, Height);
      Find_Cells (G, Style, (Box.X, Box.Y, Box.Width, Height));
      for I in Items'Range loop
         Cells (I) := G.Cells_H.Data (I);
      end loop;
      Assert_True (G.Cols.Sizes'Length = Columns'Length,
                   "the grid's columns:" & G.Cols.Sizes'Length'Image);
      Columns := G.Cols.Sizes.all (Columns'Range);
   end Lay_Out;

   procedure Test_Flex_Grow_Resize is
      Ctx : Flex_Layout_Context;
      Kids : Flex_Child_Info_Array (1 .. 3);
      Rects : Rectangle_Array (1 .. 3);
   begin
      Ctx := (
         Container       => (0.0, 0.0, 300.0, 60.0),
         Direction       => Row,
         Wrap            => No_Wrap,
         Justify_Content => Flex_Start,
         Align_Items     => Stretch,
         Align_Content   => Stretch,
         Main_Gap        => 0.0,
         Cross_Gap       => 0.0,
         Inline_Direction => Dir_LTR
      );

      Kids (1) := (Flex_Grow => 1.0, Flex_Shrink => 1.0, Flex_Basis => 0.0,
                   Min_Main => 0.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 0.0, Content_Cross => 20.0, others => <>);
      Kids (2) := (Flex_Grow => 2.0, Flex_Shrink => 1.0, Flex_Basis => 0.0,
                   Min_Main => 0.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 0.0, Content_Cross => 20.0, others => <>);
      Kids (3) := (Flex_Grow => 1.0, Flex_Shrink => 1.0, Flex_Basis => 0.0,
                   Min_Main => 0.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 0.0, Content_Cross => 20.0, others => <>);

      Compute_Flex_Layout (Ctx, Kids);
      Rects := Flex_To_Rectangles (Ctx, Kids);
      Assert_Close (Rects (1).Width, 75.0, "flex grow 1/2/1 @300 first");
      Assert_Close (Rects (2).Width, 150.0, "flex grow 1/2/1 @300 second");
      Assert_Close (Rects (3).Width, 75.0, "flex grow 1/2/1 @300 third");

      Ctx.Container.Width := 200.0;
      Compute_Flex_Layout (Ctx, Kids);
      Rects := Flex_To_Rectangles (Ctx, Kids);
      Assert_Close (Rects (1).Width, 50.0, "flex grow 1/2/1 @200 first");
      Assert_Close (Rects (2).Width, 100.0, "flex grow 1/2/1 @200 second");
      Assert_Close (Rects (3).Width, 50.0, "flex grow 1/2/1 @200 third");
   end Test_Flex_Grow_Resize;

   procedure Test_Flex_Shrink_Min is
      Ctx : Flex_Layout_Context := (
         Container       => (0.0, 0.0, 180.0, 40.0),
         Direction       => Row,
         Wrap            => No_Wrap,
         Justify_Content => Flex_Start,
         Align_Items     => Stretch,
         Align_Content   => Stretch,
         Main_Gap        => 0.0,
         Cross_Gap       => 0.0,
         Inline_Direction => Dir_LTR
      );
      Kids : Flex_Child_Info_Array (1 .. 2);
      Rects : Rectangle_Array (1 .. 2);
   begin
      Kids (1) := (Flex_Grow => 0.0, Flex_Shrink => 1.0, Flex_Basis => 120.0,
                   Min_Main => 100.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 120.0, Content_Cross => 20.0, others => <>);
      Kids (2) := (Flex_Grow => 0.0, Flex_Shrink => 1.0, Flex_Basis => 120.0,
                   Min_Main => 60.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 120.0, Content_Cross => 20.0, others => <>);

      Compute_Flex_Layout (Ctx, Kids);
      Rects := Flex_To_Rectangles (Ctx, Kids);
      Assert_True (Rects (1).Width >= 100.0 - Eps, "flex shrink keeps first min");
      Assert_True (Rects (2).Width >= 60.0 - Eps, "flex shrink keeps second min");
      Assert_True (Rects (1).Width + Rects (2).Width >= 180.0 - Eps,
                   "flex overflow instead of overlap when mins exceed container");
      Assert_True (Rects (2).X >= Rects (1).X + Rects (1).Width - Eps,
                   "flex items remain non-overlapping in order");
   end Test_Flex_Shrink_Min;

   --  An item that cannot absorb its share leaves the rest to the items
   --  that still can. Distributing once and clamping loses that share,
   --  and the line overflows by exactly the amount the clamped items
   --  refused -- even though the others had room for all of it.
   procedure Test_Flex_Shrink_Redistributes_Past_Frozen_Items is
      Container_W : constant Pixel_Type := 360.0;
      Ctx : Flex_Layout_Context := (
         Container       => (0.0, 0.0, Container_W, 40.0),
         Direction       => Row,
         Wrap            => No_Wrap,
         Justify_Content => Flex_Start,
         Align_Items     => Stretch,
         Align_Content   => Stretch,
         Main_Gap        => 0.0,
         Cross_Gap       => 0.0,
         Inline_Direction => Dir_LTR
      );
      --  Two items pinned at their minimum, two with room to give.
      --  Bases total 700 against 360, and the minimums total 235, so a
      --  correct distribution fits with room to spare.
      Kids : Flex_Child_Info_Array (1 .. 4);
      Rects : Rectangle_Array (1 .. 4);
      Total : Pixel_Type := 0.0;
   begin
      Kids (1) := (Flex_Grow => 0.0, Flex_Shrink => 1.0, Flex_Basis => 100.0,
                   Min_Main => 100.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 100.0, Content_Cross => 20.0, others => <>);
      Kids (2) := (Flex_Grow => 0.0, Flex_Shrink => 1.0, Flex_Basis => 440.0,
                   Min_Main => 0.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 440.0, Content_Cross => 20.0, others => <>);
      Kids (3) := (Flex_Grow => 0.0, Flex_Shrink => 1.0, Flex_Basis => 60.0,
                   Min_Main => 60.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 60.0, Content_Cross => 20.0, others => <>);
      Kids (4) := (Flex_Grow => 0.0, Flex_Shrink => 1.0, Flex_Basis => 100.0,
                   Min_Main => 75.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 100.0, Content_Cross => 20.0, others => <>);

      Compute_Flex_Layout (Ctx, Kids);
      Rects := Flex_To_Rectangles (Ctx, Kids);

      for R of Rects loop
         Total := Total + R.Width;
      end loop;

      Assert_True (Total <= Container_W + Eps,
                   "shrinking fits the line when the minimums allow it");
      Assert_True (Rects (1).Width >= 100.0 - Eps
                   and then Rects (3).Width >= 60.0 - Eps
                   and then Rects (4).Width >= 75.0 - Eps,
                   "no item is shrunk below its own minimum");
      Assert_True
        (Rects (4).X + Rects (4).Width <= Container_W + Eps,
         "the last item stays inside the container instead of hanging "
         & "off the end");
   end Test_Flex_Shrink_Redistributes_Past_Frozen_Items;

   --  The same remainder rule going the other way: an item that hits its
   --  maximum leaves the growth it cannot take to the others.
   procedure Test_Flex_Grow_Redistributes_Past_Maxed_Items is
      Container_W : constant Pixel_Type := 400.0;
      Ctx : Flex_Layout_Context := (
         Container       => (0.0, 0.0, Container_W, 40.0),
         Direction       => Row,
         Wrap            => No_Wrap,
         Justify_Content => Flex_Start,
         Align_Items     => Stretch,
         Align_Content   => Stretch,
         Main_Gap        => 0.0,
         Cross_Gap       => 0.0,
         Inline_Direction => Dir_LTR
      );
      Kids : Flex_Child_Info_Array (1 .. 2);
      Rects : Rectangle_Array (1 .. 2);
   begin
      --  Equal grow factors over 300px of free space: 150 each, but the
      --  first cannot pass 120, so the second should take the rest.
      Kids (1) := (Flex_Grow => 1.0, Flex_Shrink => 1.0, Flex_Basis => 50.0,
                   Min_Main => 0.0, Max_Main => 120.0,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 50.0, Content_Cross => 20.0, others => <>);
      Kids (2) := (Flex_Grow => 1.0, Flex_Shrink => 1.0, Flex_Basis => 50.0,
                   Min_Main => 0.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 50.0, Content_Cross => 20.0, others => <>);

      Compute_Flex_Layout (Ctx, Kids);
      Rects := Flex_To_Rectangles (Ctx, Kids);

      Assert_True (abs (Rects (1).Width - 120.0) < Eps,
                   "the capped item stops at its maximum");
      Assert_True (abs (Rects (2).Width - 280.0) < Eps,
                   "the growth it could not take goes to the other item");
   end Test_Flex_Grow_Redistributes_Past_Maxed_Items;

   --  `flex-basis: 0` is a real basis, not an absent one. Items that
   --  declare it start from nothing and divide the container by their
   --  grow factors alone, however wide their content is. Reading the
   --  zero as "unset" would fall back to content and size them by it.
   procedure Test_Definite_Zero_Basis is
      Ctx : Flex_Layout_Context := (
         Container       => (0.0, 0.0, 300.0, 40.0),
         Direction       => Row,
         Wrap            => No_Wrap,
         Justify_Content => Flex_Start,
         Align_Items     => Stretch,
         Align_Content   => Stretch,
         Main_Gap        => 0.0,
         Cross_Gap       => 0.0,
         Inline_Direction => Dir_LTR);
      Kids  : Flex_Child_Info_Array (1 .. 2);
      Rects : Rectangle_Array (1 .. 2);
   begin
      --  Same grow, very different content: only the basis decides.
      Kids (1) := (Flex_Grow => 1.0, Flex_Shrink => 1.0,
                   Flex_Basis => 0.0, Basis_Is_Definite => True,
                   Min_Main => 0.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 20.0, Content_Cross => 20.0,
                   others => <>);
      Kids (2) := (Flex_Grow => 1.0, Flex_Shrink => 1.0,
                   Flex_Basis => 0.0, Basis_Is_Definite => True,
                   Min_Main => 0.0, Max_Main => Pixel_Type'Last,
                   Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
                   Content_Main => 220.0, Content_Cross => 20.0,
                   others => <>);

      Compute_Flex_Layout (Ctx, Kids);
      Rects := Flex_To_Rectangles (Ctx, Kids);
      Assert_Close (Rects (1).Width, 150.0, "definite zero basis, first");
      Assert_Close (Rects (2).Width, 150.0, "definite zero basis, second");

      --  Left indefinite, the same two items size from their content.
      Kids (1).Basis_Is_Definite := False;
      Kids (2).Basis_Is_Definite := False;
      Compute_Flex_Layout (Ctx, Kids);
      Rects := Flex_To_Rectangles (Ctx, Kids);
      Assert_Close (Rects (1).Width, 50.0, "auto basis, first");
      Assert_Close (Rects (2).Width, 250.0, "auto basis, second");
   end Test_Definite_Zero_Basis;

   procedure Test_Flex_Margins is
      Ctx : Flex_Layout_Context := (
         Container       => (0.0, 0.0, 200.0, 80.0),
         Direction       => Row,
         Wrap            => No_Wrap,
         Justify_Content => Flex_Start,
         Align_Items     => Stretch,
         Align_Content   => Stretch,
         Main_Gap        => 10.0,
         Cross_Gap       => 0.0,
         Inline_Direction => Dir_LTR
      );
      Kids : Flex_Child_Info_Array (1 .. 2);
      Rects : Rectangle_Array (1 .. 2);
   begin
      Kids (1) := (
         Flex_Grow => 0.0,
         Flex_Shrink => 0.0,
         Flex_Basis => 50.0,
         Min_Main => 0.0,
         Max_Main => Pixel_Type'Last,
         Min_Cross => 0.0,
         Max_Cross => Pixel_Type'Last,
         Content_Main => 50.0,
         Content_Cross => 12.0,
         Margin => (Top => 5.0, Right => 20.0, Bottom => 7.0, Left => 10.0),
         others => <>);

      Kids (2) := (
         Flex_Grow => 0.0,
         Flex_Shrink => 0.0,
         Flex_Basis => 50.0,
         Min_Main => 0.0,
         Max_Main => Pixel_Type'Last,
         Min_Cross => 0.0,
         Max_Cross => Pixel_Type'Last,
         Content_Main => 50.0,
         Content_Cross => 12.0,
         Margin => (Top => 2.0, Right => 6.0, Bottom => 3.0, Left => 4.0),
         others => <>);

      Compute_Flex_Layout (Ctx, Kids);
      Rects := Flex_To_Rectangles (Ctx, Kids);

      Assert_Close (Rects (1).X, 10.0, "flex margins row first x");
      Assert_Close (Rects (1).Width, 50.0, "flex margins row first width");
      Assert_Close (Rects (1).Y, 5.0, "flex margins row first y");
      Assert_Close (Rects (1).Height, 68.0, "flex margins row first stretched height");

      Assert_Close (Rects (2).X, 94.0, "flex margins row second x includes first right+gap+own left");
      Assert_Close (Rects (2).Width, 50.0, "flex margins row second width");
      Assert_Close (Rects (2).Y, 2.0, "flex margins row second y");
      Assert_Close (Rects (2).Height, 75.0, "flex margins row second stretched height");
   end Test_Flex_Margins;

   --  In rtl a row runs from the right: main-start, the justify values
   --  and the starting margin mirror; a column's cross-start is the
   --  right edge. ltr is laid out as it always was.
   procedure Test_Flex_RTL is
      function Kid (W : Pixel_Type; M : Edge_Pixels := Zero_Edges) return Flex_Child_Info is
        (Flex_Grow => 0.0, Flex_Shrink => 0.0, Flex_Basis => W,
         Basis_Is_Definite => True,
         Min_Main => 0.0, Max_Main => Pixel_Type'Last,
         Min_Cross => 0.0, Max_Cross => Pixel_Type'Last,
         Content_Main => W, Content_Cross => 10.0, Margin => M, others => <>);

      function Ctx
        (Dir     : Flex_Direction_Value := Row;
         Justify : Justify_Content_Value := Flex_Start;
         Align   : Align_Items_Value := Flex_Start;
         Inline  : Direction_Value := Dir_RTL) return Flex_Layout_Context is
        ((Container       => (10.0, 0.0, 300.0, 100.0),
          Direction       => Dir,
          Wrap            => No_Wrap,
          Justify_Content => Justify,
          Align_Items     => Align,
          Align_Content   => Adi.CSS_Styles.Flex_Start,
          Main_Gap        => 5.0,
          Cross_Gap       => 0.0,
          Inline_Direction => Inline));

      Kids  : Flex_Child_Info_Array (1 .. 3);
      Rects : Rectangle_Array (1 .. 3);

      procedure Run (C : Flex_Layout_Context) is
      begin
         Kids := [Kid (50.0), Kid (60.0, (0.0, 7.0, 0.0, 3.0)), Kid (70.0)];
         Compute_Flex_Layout (C, Kids);
         Rects := Flex_To_Rectangles (C, Kids);
      end Run;
   begin
      Test_Support.Section ("flex rows and columns in rtl");

      Run (Ctx);
      Assert_Close (Rects (1).X, 260.0, "rtl row: the first item at the right edge");
      --  Its right margin, 7, is the starting one; then its left, 3.
      Assert_Close (Rects (2).X, 188.0, "rtl row: the second after the gap and its right margin");
      Assert_Close (Rects (3).X, 110.0, "rtl row: the third after its neighbour's left margin and the gap");

      Run (Ctx (Inline => Dir_LTR));
      Assert_Close (Rects (1).X, 10.0, "ltr row: the first item at the left edge");
      Assert_Close (Rects (2).X, 68.0, "ltr row: the second after the gap and its left margin");

      Run (Ctx (Justify => Flex_End));
      Assert_Close (Rects (3).X, 10.0, "rtl row, flex-end: the last item at the left edge");
      Assert_Close (Rects (1).X, 160.0, "rtl row, flex-end: the first at the right of the packed run");

      Run (Ctx (Justify => Space_Between));
      Assert_Close (Rects (1).X, 260.0, "rtl row, space-between: first at the right");
      Assert_Close (Rects (3).X, 10.0, "rtl row, space-between: last at the left");

      Run (Ctx (Dir => Row_Reverse));
      Assert_Close (Rects (1).X, 10.0, "rtl row-reverse: the first item at the left edge");
      Assert_Close (Rects (2).X, 68.0, "rtl row-reverse: the second after the gap and its left margin");
      Assert_Close (Rects (3).X, 140.0, "rtl row-reverse: the last nearest the right");

      Run (Ctx (Dir => Column));
      Assert_Close (Rects (1).Y, 0.0, "rtl column: main axis unchanged");
      Assert_Close (Rects (1).X, 10.0 + 300.0 - 10.0, "rtl column, flex-start: items at the right edge");
      Assert_Close (Rects (1).Width, 10.0, "rtl column: the item keeps its cross size");
      Assert_Close (Rects (2).X, 10.0 + 300.0 - 7.0 - 10.0, "rtl column: the right margin starts the cross axis");

      Run (Ctx (Dir => Column, Inline => Dir_LTR));
      Assert_Close (Rects (1).X, 10.0, "ltr column, flex-start: items at the left edge");
   end Test_Flex_RTL;

   --  In rtl column 1 is the rightmost, the tracks running leftwards
   --  from the container's right edge.
   procedure Test_Grid_RTL is
      Style : Resolved_Style :=
        (Of_Columns ([Length_Track (Px (40.0)), Length_Track (Px (50.0)), Length_Track (Px (60.0))])
         with delta Direction => Dir_RTL, Gap => Gap (Px (0.0), Px (10.0)));
      Items : constant Item_Array := [(Style => At_Cell (1, 1), others => <>),
                                      (Style => At_Cell (2, 1, Column_Span => 2), others => <>)];
      Rects : Rectangle_Array (1 .. 2);
      Cols  : Pixels (1 .. 3);
   begin
      Test_Support.Section ("grid columns in rtl");
      Lay_Out (Style, (20.0, 0.0, 300.0, 100.0), Items, Rects, Cols);
      Assert_Close (Rects (1).X, 280.0, "rtl grid: column 1 at the right edge");
      Assert_Close (Rects (1).Width, 40.0, "rtl grid: column 1 keeps its width");
      Assert_Close (Rects (2).X, 280.0 - 10.0 - 120.0, "rtl grid: the span left of column 1");
      Assert_Close (Rects (2).Width, 120.0, "rtl grid: the span covers two tracks and their gap");

      Style.Direction := Dir_LTR;
      Lay_Out (Style, (20.0, 0.0, 300.0, 100.0), Items, Rects, Cols);
      Assert_Close (Rects (1).X, 20.0, "ltr grid: column 1 at the left edge");
      Assert_Close (Rects (2).X, 70.0, "ltr grid: the span right of column 1");
   end Test_Grid_RTL;

   --  The context carries the container's direction.
   procedure Test_Contexts_Carry_Direction is
      Style : Resolved_Style := (others => <>);
   begin
      Test_Support.Section ("the context carries direction");
      Assert_True (Make_Flex_Context (Style, (0.0, 0.0, 10.0, 10.0)).Inline_Direction = Dir_LTR,
                   "ltr by default");
      Style.Direction := Dir_RTL;
      Assert_True (Make_Flex_Context (Style, (0.0, 0.0, 10.0, 10.0)).Inline_Direction = Dir_RTL,
                   "a style's rtl reaches it");
      Assert_True (Align_H_From_CSS (Text_Start, Dir_RTL) = H_Right
                   and then Align_H_From_CSS (Text_End, Dir_RTL) = H_Left
                   and then Align_H_From_CSS (Text_Start) = H_Left
                   and then Align_H_From_CSS (Text_End) = H_Right
                   and then Align_H_From_CSS (Text_Left, Dir_RTL) = H_Left
                   and then Align_H_From_CSS (Text_Justify, Dir_RTL) = H_Stretch,
                   "start and end follow the direction, left and right do not");
   end Test_Contexts_Carry_Direction;

   procedure Test_Grid_Auto_And_Span is
      Rects : Rectangle_Array (1 .. 4);
      Cols  : Pixels (1 .. 3);
   begin
      Lay_Out ((Grid_Columns => 3, others => <>), (0.0, 0.0, 300.0, 150.0),
               [(others => <>), (Style => At_Cell (Column_Span => 2), others => <>),
                (others => <>), (Style => At_Cell (Row_Span => 2), others => <>)],
               Rects, Cols);
      Assert_Close (Rects (1).X, 0.0, "grid auto first col");
      Assert_Close (Rects (1).Y, 0.0, "grid auto first row");
      Assert_Close (Rects (1).Width, 100.0, "grid cell width");
      Assert_Close (Rects (1).Height, 50.0, "grid cell height");

      Assert_Close (Rects (2).X, 100.0, "grid explicit col start");
      Assert_Close (Rects (2).Width, 200.0, "grid col span width");

      Assert_Close (Rects (4).Height, 100.0, "grid row span height");
   end Test_Grid_Auto_And_Span;

   --  A column counted is 1fr: no narrower than the least its items take
   --  (CSS Grid 6.6), nothing where they hide what overflows.
   procedure Test_Grid_Resize_And_Overflow_Policy is
      Two   : constant Resolved_Style := (Grid_Columns => 2, others => <>);
      Items : Item_Array := [(At_Cell (1, 1), (140.0, 40.0), (200.0, 40.0)),
                             (At_Cell (2, 1), (60.0, 40.0), (60.0, 40.0))];
      Rects : Rectangle_Array (1 .. 2);
      Cols  : Pixels (1 .. 2);
   begin
      Lay_Out (Two, (0.0, 0.0, 240.0, 80.0), Items, Rects, Cols);
      Assert_Close (Rects (1).Width, 140.0, "a column keeps its item's minimum");
      Assert_Close (Rects (2).Width, 100.0, "and the other takes what is left");
      Assert_Close (Rects (2).X, 140.0, "beside it");

      Lay_Out (Two, (0.0, 0.0, 320.0, 80.0), Items, Rects, Cols);
      Assert_Close (Rects (1).Width, 160.0, "a wider grid shares its width evenly");
      Assert_Close (Rects (2).Width, 160.0, "between both columns");

      Items (1).Style.Overflow_X := Overflow_Hidden;
      Lay_Out (Two, (0.0, 0.0, 240.0, 80.0), Items, Rects, Cols);
      Assert_Close (Rects (1).Width, 120.0, "an item hiding its overflow has no minimum");
      Assert_Close (Rects (2).Width, 120.0, "and the columns are even");
   end Test_Grid_Resize_And_Overflow_Policy;

   --  A grid of Tracks in Width, its Items over them.
   procedure Check_Columns
     (What   : String;
      Tracks : Grid_Track_Array;
      Items  : Item_Array;
      Width  : Pixel_Type;
      Want   : Pixels;
      Gap_W  : Float := 0.0)
   is
      Rects : Rectangle_Array (Items'Range);
      Cols  : Pixels (Want'Range);
   begin
      Lay_Out ((Of_Columns (Tracks) with delta Gap => Gap (Px (0.0), Px (Gap_W))),
               (0.0, 0.0, Width, 0.0), Items, Rects, Cols);
      Assert_True ((for all C in Want'Range => abs (Cols (C) - Want (C)) <= Eps),
                   "columns: " & What & Cols'Image);
   end Check_Columns;

   --  An item in Column, as wide as its content.
   function Wide (Column : Positive; Low, High : Pixel_Type; Span : Positive := 1) return Item is
     ((At_Cell (Column, 1, Column_Span => Span), (Low, 0.0), (High, 0.0)));

   procedure Test_Grid_Track_Sizing is
      Auto_T : Grid_Track renames Auto_Track;
      Fr     : constant Grid_Track := Fr_Track (1.0);
   begin
      Check_Columns ("auto columns their items' width, the fr one the rest",
                     [Auto_T, Auto_T, Auto_T, Fr],
                     [Wide (1, 0.0, 60.0), Wide (2, 0.0, 80.0), Wide (3, 0.0, 40.0),
                      Wide (4, 0.0, 50.0)],
                     400.0, [60.0, 80.0, 40.0, 220.0]);
      Check_Columns ("2fr and 1fr", [Fr_Track (2.0), Fr], [Wide (1, 0.0, 0.0), Wide (2, 0.0, 0.0)],
                     300.0, [200.0, 100.0]);
      Check_Columns ("the fr column fits its item to the pixel", [Auto_T, Auto_T, Fr],
                     [Wide (1, 60.0, 60.0), Wide (2, 40.0, 40.0), Wide (3, 120.0, 120.0)],
                     236.0, [60.0, 40.0, 120.0], Gap_W => 8.0);
      Check_Columns ("the fr column takes ample space", [Auto_T, Fr],
                     [Wide (1, 80.0, 80.0), Wide (2, 50.0, 50.0)], 400.0, [80.0, 320.0]);
   end Test_Grid_Track_Sizing;

   function Make_Flex_Container
     (W, H : Pixel_Type) return Widget_Handle
   is
      BH : constant Widget_Handle :=
        +Adi.Widget.Box.Create_Handle;
      Flex_Style : constant Style_Rules := (
        Display => Set (Flex),
        Flex_Direction => Set (Row),
        others => <>);
      Parts : constant Part_Style_Array := [
        Main_Part => (Style => From (Flex_Style).Build, Enabled => True),
        others => <>];
   begin
      Set_Part_Styles (BH, Parts);
      Set_Geometry (BH, (0.0, 0.0, W, H));
      return BH;
   end Make_Flex_Container;

   function Make_Child
     (S : Style_Rules) return Widget_Handle
   is
      CH : constant Widget_Handle :=
        +Adi.Widget.Box.Create_Handle;
      Parts : constant Part_Style_Array := [
        Main_Part => (Style => From (S).Build, Enabled => True),
        others => <>];
   begin
      Set_Part_Styles (CH, Parts);
      return CH;
   end Make_Child;

   --  grid-template-areas: the map, items placed by the area they name,
   --  a box laid out by it, and the min-content, em and rem tracks.
   --  Placement by line: names, numbers and spans resolved against a
   --  template's line names and its areas' (CSS Grid 8.3, 8.3.1).
   procedure Test_Grid_Line_Names is
      --  [full-start] 1fr [content-start x] 1fr [content-end] 1fr
      --  [full-end x], over rows [top] auto [mid] auto [bottom].
      Container : constant Resolved_Style :=
        (Display            => Grid,
         Grid_Columns       => 3,
         Column_Tracks =>
           Tracks_Id
             (Track_List
                ([1 .. 3 => Fr_Track (1.0)],
                 Line_Names ("1 full-start/2 content-start x/3 content-end/4 full-end x"))),
         Grid_Rows          => 2,
         Row_Tracks         =>
           Tracks_Id (Track_List ([1 .. 2 => Auto_Track], Line_Names ("1 top/2 mid/3 bottom"))),
         others             => <>);
      Ctx : constant Grid_Layout_Context := Make_Explicit_Grid (Container);

      function L (Number : Integer := 0; Name : String := ""; Span : Boolean := False)
        return Grid_Line_Value renames Grid_Line;

      function Item (CS, CE : Grid_Line_Value;
                     RS, RE : Grid_Line_Value := Auto_Grid_Line)
        return Resolved_Style
      is
         Lines : constant Grid_Line_Set :=
           [Column_Start_Line => (Line_Named, CS),
            Column_End_Line   => (Line_Named, CE),
            Row_Start_Line    => (Line_Named, RS),
            Row_End_Line      => (Line_Named, RE)];
      begin
         return (Grid_Lines => Grid_Lines (Lines), others => <>);
      end Item;

      procedure Columns (Name : String; Style : Resolved_Style;
                         Want_Column, Want_Span : Integer;
                         In_Ctx : Grid_Layout_Context := Ctx) is
         C, R   : Integer;
         CS, RS : Positive;
      begin
         Place_Lines (In_Ctx, Style, C, R, CS, RS);
         Assert_True (C = Want_Column and then CS = Want_Span,
                      Name & ": column" & Want_Column'Image & " span" & Want_Span'Image
                      & ", got" & C'Image & " span" & CS'Image);
      end Columns;

      procedure Rows (Name : String; Style : Resolved_Style;
                      Want_Row, Want_Span : Integer;
                      In_Ctx : Grid_Layout_Context := Ctx) is
         C, R   : Integer;
         CS, RS : Positive;
      begin
         Place_Lines (In_Ctx, Style, C, R, CS, RS);
         Assert_True (R = Want_Row and then RS = Want_Span,
                      Name & ": row" & Want_Row'Image & " span" & Want_Span'Image
                      & ", got" & R'Image & " span" & RS'Image);
      end Rows;
   begin
      Test_Support.Section ("Grid: placement by line name");

      Columns ("content", Item (L (Name => "content"), L (Name => "content")), 2, 1);
      Columns ("full-start / full-end",
               Item (L (Name => "full-start"), L (Name => "full-end")), 1, 3);
      Columns ("content-start / span 2",
               Item (L (Name => "content-start"), L (2, Span => True)), 2, 2);
      Columns ("span 2 / content-end",
               Item (L (2, Span => True), L (Name => "content-end")), 1, 2);
      Columns ("an unknown name is the first line past the grid",
               Item (L (Name => "nope"), Auto_Grid_Line), 5, 1);
      Columns ("x 2", Item (L (2, "x"), Auto_Grid_Line), 4, 1);
      Columns ("x -1", Item (L (-1, "x"), Auto_Grid_Line), 4, 1);
      Columns ("x -2", Item (L (-2, "x"), Auto_Grid_Line), 2, 1);
      Columns ("x 3: one implicit line past the grid", Item (L (3, "x"), Auto_Grid_Line), 5, 1);
      Columns ("x -3: before the grid", Item (L (-3, "x"), Auto_Grid_Line), 0, 1);
      Columns ("1 / span x", Item (L (1), L (1, "x", True)), 1, 1);
      Columns ("1 / span x 2", Item (L (1), L (2, "x", True)), 1, 3);
      Columns ("1 / span x 3: past the grid", Item (L (1), L (3, "x", True)), 1, 4);
      Columns ("span x / 4", Item (L (1, "x", True), L (4)), 2, 2);
      Columns ("span x 2 / 4: before the grid", Item (L (2, "x", True), L (4)), 0, 4);
      Columns ("span x / 6: lines past the grid are not of the name",
               Item (L (1, "x", True), L (6)), 4, 2);
      Columns ("span y / -6: before the grid", Item (L (1, "y", True), L (-6)), -2, 1);
      Columns ("3 / 1 swaps", Item (L (3), L (1)), 1, 2);
      Columns ("2 / 2 spans one", Item (L (2), L (2)), 2, 1);
      Columns ("1 / -1", Item (L (1), L (-1)), 1, 3);
      Columns ("-2", Item (L (-2), Auto_Grid_Line), 3, 1);
      Columns ("span 2 / span 3: the end's span is dropped",
               Item (L (2, Span => True), L (3, Span => True)), Auto_Line, 2);
      Columns ("span x alone spans one", Item (L (1, "x", True), Auto_Grid_Line), Auto_Line, 1);
      Columns ("auto / 3", Item (Auto_Grid_Line, L (3)), 2, 1);

      Rows ("mid / bottom",
            Item (Auto_Grid_Line, Auto_Grid_Line, L (Name => "mid"), L (Name => "bottom")),
            2, 1);
      Rows ("top / span 2",
            Item (Auto_Grid_Line, Auto_Grid_Line, L (Name => "top"), L (2, Span => True)),
            1, 2);
      Rows ("bottom 2: rows grow past the grid",
            Item (Auto_Grid_Line, Auto_Grid_Line, L (2, "bottom"), Auto_Grid_Line),
            4, 1);

      --  Integers past any grid are held to Max_Grid_Span; a span counts
      --  one line at least, whatever a composer gave it.
      Columns ("Integer'Last", Item (L (Integer'Last), Auto_Grid_Line), Max_Grid_Span, 1);
      Columns ("Integer'First", Item (L (Integer'First), Auto_Grid_Line),
               5 - Max_Grid_Span, 1);
      Columns ("x Integer'Last", Item (L (Integer'Last, "x"), Auto_Grid_Line),
               Max_Grid_Span + 2, 1);
      Columns ("x Integer'First", Item (L (Integer'First, "x"), Auto_Grid_Line),
               3 - Max_Grid_Span, 1);
      Columns ("span -3 alone", Item (L (-3, Span => True), Auto_Grid_Line), Auto_Line, 1);
      Columns ("span 0 alone", Item (L (0, Span => True), Auto_Grid_Line), Auto_Line, 1);
      Columns ("auto / span x -3", Item (Auto_Grid_Line, L (-3, "x", True)), Auto_Line, 1);
      Columns ("1 / span Integer'First", Item (L (1), L (Integer'First, Span => True)), 1, 1);
      Columns ("span Integer'Last / 2", Item (L (Integer'Last, Span => True), L (2)),
               2 - Max_Grid_Span, Max_Grid_Span);
      Columns ("1 / span Integer'Last", Item (L (1), L (Integer'Last, Span => True)),
               1, Max_Grid_Span);
      Columns ("numeric fields past any grid",
               (Grid_Column => Grid_Column_Value'Last,
                Grid_Column_Span => Grid_Column_Span_Value'Last, others => <>),
               Max_Grid_Span, Max_Grid_Span);

      --  Lines numbered and spans counted where no line is named.
      Columns ("the numeric fields",
               (Grid_Column => 2, Grid_Column_Span => 2, others => <>), 2, 2);
      Columns ("a numeric span to the end",
               (Grid_Column => 2, Grid_Column_Span => Grid_Span_To_End, others => <>),
               2, Natural (Grid_Span_To_End));
      declare
         Lines : Grid_Line_Set := Unnamed_Lines;
      begin
         Lines (Column_Start_Line) := (Line_Named, L (Name => "content-start"));
         Columns ("a named start beside a numeric span",
                  (Grid_Lines => Grid_Lines (Lines), Grid_Column_Span => 2,
                   Grid_Column => 1, others => <>),
                  2, 2);
         Lines (Column_End_Line) := (State => Line_Cleared, others => <>);
         Columns ("a cleared end is auto",
                  (Grid_Lines => Grid_Lines (Lines), Grid_Column_Span => 2,
                   others => <>),
                  2, 1);
      end;

      --  The areas' implicit names, beside the template's.
      declare
         Areas_Ctx : constant Grid_Layout_Context :=
           Make_Explicit_Grid
             ((Container with delta
                 Grid_Template_Areas => Grid_Areas ("head head head/nav main side")));
      begin
         Columns ("main-start / main-end",
                  Item (L (Name => "main-start"), L (Name => "main-end")), 2, 1, Areas_Ctx);
         Columns ("an area's name alone",
                  Item (L (Name => "head"), L (Name => "head")), 1, 3, Areas_Ctx);
         Rows ("an area's row",
               Item (Auto_Grid_Line, Auto_Grid_Line, L (Name => "side"), L (Name => "side")),
               2, 1, Areas_Ctx);
         Columns ("content-start / side-end",
                  Item (L (Name => "content-start"), L (Name => "side-end")), 2, 2,
                  Areas_Ctx);
         Columns ("the area lines count among a name's lines",
                  Item (L (2, "nav-end"), Auto_Grid_Line), 5, 1, Areas_Ctx);
      end;

      --  A grid of items placed by name.
      declare
         Rects : Rectangle_Array (1 .. 2);
         Cols  : Pixels (1 .. 3);
      begin
         Lay_Out (Container, (0.0, 0.0, 300.0, 0.0),
                  [(Item (L (Name => "full-start"), L (Name => "full-end")),
                    (0.0, 10.0), (10.0, 10.0)),
                   (Item (L (Name => "content"), L (Name => "content")),
                    (0.0, 10.0), (10.0, 10.0))],
                  Rects, Cols);
         Assert_Close (Rects (1).Width, 300.0, "a full-bleed item spans the grid");
         Assert_Close (Rects (2).X, 100.0, "the content item sits in the middle");
         Assert_Close (Rects (2).Width, 100.0, "the content item spans its track");
         Assert_Close (Rects (2).Y, 10.0, "the content item takes the next row");
      end;
   end Test_Grid_Line_Names;

   procedure Test_Grid_Areas is
      Map : constant Adi.Grid_Areas.Area_Map :=
        Adi.Grid_Areas.Read ("head head/nav main/foot foot");
      R, C, RS, CS : Positive;
   begin
      Test_Support.Section ("grid-template-areas");
      Assert_True (Adi.Grid_Areas.Rows (Map) = 3 and then Adi.Grid_Areas.Columns (Map) = 2,
                   "the map has the template's rows and columns");
      Assert_True (Adi.Grid_Areas.Find (Map, "head", R, C, RS, CS)
                   and then R = 1 and then C = 1 and then RS = 1 and then CS = 2,
                   "an area spanning a row");
      Assert_True (Adi.Grid_Areas.Find (Map, "main", R, C, RS, CS)
                   and then R = 2 and then C = 2 and then RS = 1 and then CS = 1,
                   "a one-cell area");
      Assert_True (not Adi.Grid_Areas.Find (Map, "Main", R, C, RS, CS),
                   "names keep their case");
      Assert_True (Adi.Grid_Areas.Rows (Adi.Grid_Areas.Read ("a b/b a")) = 0,
                   "a template that is not one reads as none");
      Assert_True (Adi.Grid_Areas.Is_Normal ("a ./b b")
                   and then not Adi.Grid_Areas.Is_Normal ("a  b")
                   and then not Adi.Grid_Areas.Is_Normal ("a b/c"),
                   "the normal form is single-spaced and rectangular");
      declare
         Tall : constant Adi.Grid_Areas.Area_Map := Adi.Grid_Areas.Read ("a b/a c/a .");
      begin
         Assert_True (Adi.Grid_Areas.Find (Tall, "a", R, C, RS, CS)
                      and then R = 1 and then RS = 3 and then CS = 1,
                      "an area spanning rows");
      end;

      --  Items in any order land on their areas; an item naming no area
      --  of the template takes the first line past the explicit grid,
      --  which every name labels (CSS Grid 8.3): a row and a column of
      --  its own, each after an empty one.
      declare
         Container : constant Resolved_Style :=
           (Column_Tracks       =>
              Tracks_Id (Track_List ([1 => Length_Track (Px (100.0)), 2 => Fr_Track (1.0)])),
            Grid_Template_Areas => Grid_Areas ("head head/nav main/foot foot"),
            others              => <>);
         Ctx : constant Grid_Layout_Context := Make_Explicit_Grid (Container);

         function Area (Name : String) return Item is
           (((Grid_Lines => Grid_Lines (Area_Lines (Grid_Area (Name))), others => <>),
             (0.0, 10.0), (10.0, 10.0)));

         Rects : Rectangle_Array (1 .. 5);
         Cols  : Pixels (1 .. 4);
      begin
         Assert_True (Ctx.Columns = 2 and then Ctx.Explicit_Rows = 3,
                      "the areas set the explicit grid");
         Lay_Out (Container, (0.0, 0.0, 400.0, 0.0),
                  [Area ("foot"), Area ("main"), Area ("head"), Area ("nav"), Area ("elsewhere")],
                  Rects, Cols);
         Assert_True (Rects (3).X = 0.0 and then Rects (3).Y = 0.0, "head is first");
         Assert_Close (Rects (3).Width, 390.0, "head spans both columns");
         Assert_Close (Rects (4).Width, 100.0, "nav is the px column");
         Assert_Close (Rects (2).X, 100.0, "main is the second column");
         Assert_Close (Rects (2).Width, 290.0, "main takes the fr column");
         Assert_Close (Rects (2).Y, Rects (4).Y, "main sits beside nav");
         Assert_Close (Rects (1).Y, 20.0, "foot is the third row");
         Assert_Close (Rects (5).Y, 30.0,
                       "an unknown name's row follows an empty implicit one");
         Assert_Close (Rects (5).X, 390.0, "and so does its column");
         Assert_Close (Rects (5).Width, 10.0, "as wide as the item");
      end;

      --  Areas wider than the template's columns widen the grid.
      Assert_True
        (Make_Explicit_Grid
           ((Grid_Columns => 1, Grid_Template_Areas => Grid_Areas ("a b c"), others => <>)).Columns
           = 3,
         "the areas' columns stand over a smaller template");

      --  A list counts its own tracks, whatever stands beside it.
      declare
         Alone : constant Grid_Layout_Context := Make_Explicit_Grid
           ((Column_Tracks => Tracks_Id (Track_List ([Length_Track (Px (100.0)), Fr_Track (1.0)])),
             Row_Tracks    => Tracks_Id (Track_List ([1 .. 3 => Length_Track (Pct (10.0))])),
             others        => <>));
      begin
         Assert_True (Alone.Columns = 2, "a list of columns without a count");
         Assert_True (Alone.Explicit_Rows = 3, "rows are counted whatever their sizes");
      end;

      --  A box lays its children out by the areas they name.
      declare
         Box : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
         Side : constant Widget_Handle := Make_Child
           ((Height => Set (Size (Px (20.0))), others => <>));
         Body_W : constant Widget_Handle := Make_Child
           ((Height => Set (Size (Px (20.0))), others => <>));
      begin
         Set_Part_Styles
           (Box, [Main_Part => (Style => Style_Of.Display (Grid)
                                  .Grid_Columns (Grid_Columns_Value (2))
                                  .Grid_Columns
                                     (Track_List ([Length_Track (Px (80.0)), Fr_Track (1.0)]))
                                  .Grid_Template_Areas ("'side body'")
                                  .Build,
                                Enabled => True),
                  others => <>]);
         Set_Part_Styles
           (Side, [Main_Part => (Style => Style_Of.Height (Size (Px (20.0)))
                                   .Grid_Area ("side").Build, Enabled => True),
                   others => <>]);
         Set_Part_Styles
           (Body_W, [Main_Part => (Style => Style_Of.Height (Size (Px (20.0)))
                                     .Grid_Area ("body").Build, Enabled => True),
                     others => <>]);
         Set_Geometry (Box, (0.0, 0.0, 300.0, 100.0));
         Add_Child (Box, Body_W);
         Add_Child (Box, Side);
         Layout_Tree (Box);
         Assert_Close (Get_Geometry (Side).X, 0.0, "a box: the side area is first");
         Assert_Close (Get_Geometry (Side).Width, 80.0, "a box: the side area's width");
         Assert_Close (Get_Geometry (Body_W).X, 80.0, "a box: the body area follows");
         Assert_Close (Get_Geometry (Body_W).Y, Get_Geometry (Side).Y,
                       "a box: both on one row");
      end;

   end Test_Grid_Areas;

   --  Tracks as they are written.
   procedure Test_Grid_Written_Tracks is
      Fr   : constant Grid_Track := Fr_Track (1.0);
      Em_W : Pixel_Type renames Default_Root_Font_Size_Px;

      function Between (Low : Track_Min; High : Track_Max) return Grid_Track
        renames Minmax_Track;
      function Px_Min (W : Float) return Track_Min is ((By_Length, Px (W)));
      function Px_Max (W : Float) return Track_Max is ((By_Length, Px (W)));
      One_Fr : constant Track_Max := (By_Flex, 1.0);

      --  Two such columns in 600px, an item of 500 to 800 on the first.
      procedure Check (Track : Grid_Track; Want : Pixels; What : String) is
      begin
         Check_Columns (What, [Track, Track], [Wide (1, 500.0, 800.0), Wide (2, 10.0, 10.0)],
                        600.0, Want);
      end Check;

      procedure Check_Fit (Width, Item_Min, Want_Fit, Want_Side : Pixel_Type; What : String) is
      begin
         Check_Columns (What, [Between (Px_Min (0.0), Px_Max (600.0)), Min_Content_Track, Fr],
                        [Wide (1, Item_Min, 2000.0), Wide (2, 150.0, 150.0), Wide (3, 0.0, 0.0)],
                        Width, [Want_Fit, 150.0, Want_Side]);
      end Check_Fit;
   begin
      Test_Support.Section ("tracks as written");
      Check_Columns ("min-content, em and rem",
                     [Min_Content_Track, Length_Track ((2.0, Em)), Length_Track ((3.0, Root_Em))],
                     [Wide (1, 50.0, 200.0)], 1000.0, [50.0, 2.0 * Em_W, 3.0 * Em_W]);
      Check_Columns ("min-content beside 1fr", [Min_Content_Track, Fr], [Wide (1, 60.0, 400.0)],
                     1000.0, [60.0, 940.0]);
      Check_Columns ("a percentage and calc()", [Length_Track (Pct (25.0)), Fr], [Wide (1, 0.0, 0.0)],
                     400.0, [100.0, 300.0]);

      --  minmax(0, 600px) grows up to its length, ahead of 1fr.
      Check_Fit (1000.0, 0.0, 600.0, 250.0, "room to spare");
      Check_Fit (500.0, 0.0, 350.0, 0.0, "shrunk below its length");
      Check_Fit (300.0, 200.0, 150.0, 0.0, "whatever its item's minimum");
      --  Its maximum shares the space with the other column's minimum.
      Check_Columns ("minmax(60px, 160px) beside minmax(200px, 1fr)",
                     [Between (Px_Min (60.0), Px_Max (160.0)), Between (Px_Min (200.0), One_Fr)],
                     [Wide (1, 20.0, 40.0), Wide (2, 20.0, 40.0)], 300.0, [78.0, 200.0],
                     Gap_W => 22.0);

      Check (Between (Px_Min (0.0), One_Fr), [300.0, 300.0],
             "minmax(0, 1fr) shares the width whatever its item's minimum");
      Check (Fr, [500.0, 100.0], "1fr is held at its item's automatic minimum");
      Check (Between (Px_Min (400.0), One_Fr), [400.0, 400.0],
             "a length minimum floors a flexible track");
      Check (Between ((Kind => By_Min_Content), One_Fr), [500.0, 100.0],
             "minmax(min-content, 1fr) is held at its item's minimum");
      Check (Between ((Kind => By_Max_Content), One_Fr), [800.0, 10.0],
             "minmax(max-content, 1fr) holds its max-content contribution");
      Check (Between (Px_Min (0.0), Px_Max (250.0)), [250.0, 250.0],
             "minmax(0, 250px) grows up to its length, its item aside");
      Check (Between ((Kind => By_Auto), Px_Max (250.0)), [250.0, 250.0],
             "an automatic minimum stops at a fixed maximum");
      Check (Between (Px_Min (300.0), Px_Max (100.0)), [300.0, 300.0],
             "minmax(300px, 100px): a maximum below the minimum is the minimum");

      Check_Columns ("a span leaves length minimums alone",
                     [Between (Px_Min (100.0), One_Fr), Between (Px_Min (0.0), One_Fr)],
                     [Wide (1, 500.0, 500.0, Span => 2)], 150.0, [100.0, 50.0]);
      Check_Columns ("auto maximums grow from their minimums and stretch",
                     [Between (Px_Min (120.0), (Kind => By_Auto)),
                      Between (Px_Min (10.0), (Kind => By_Auto))],
                     [Wide (1, 20.0, 20.0), Wide (2, 30.0, 30.0)], 1000.0, [545.0, 455.0]);

      --  Columns the areas add past the track list are auto; the listed
      --  ones keep their sizes.
      declare
         Rects : Rectangle_Array (1 .. 1);
         Cols  : Pixels (1 .. 3);
      begin
         Lay_Out ((Of_Columns ([Length_Track (Px (200.0)), Fr])
                   with delta Grid_Template_Areas => Grid_Areas ("a b c")),
                  (0.0, 0.0, 600.0, 0.0), [Wide (3, 50.0, 50.0)], Rects, Cols);
         Assert_True (Cols = [200.0, 350.0, 50.0], "an area's column is auto:" & Cols'Image);
      end;
   end Test_Grid_Written_Tracks;

   --  Size_Tracks, each case worked out by hand from CSS Grid 12.
   procedure Test_Size_Tracks is
      subtype Pixels is Adi.Layout_Util.Pixel_Array;

      Auto_T : constant Sizing_Track := (others => <>);
      Min_T  : constant Sizing_Track :=
        ((Kind => By_Min_Content), (Kind => By_Min_Content), others => <>);
      Max_T  : constant Sizing_Track :=
        ((Kind => By_Max_Content), (Kind => By_Max_Content), others => <>);
      function Px_T (W : Pixel_Type) return Sizing_Track is
        ((By_Length, W), (By_Length, W), others => <>);
      function Fr (F : Flex_Factor) return Sizing_Track is
        ((Kind => By_Auto), (By_Flex, F), others => <>);
      function Fr_From (W : Pixel_Type; F : Flex_Factor) return Sizing_Track is
        ((By_Length, W), (By_Flex, F), others => <>);
      function Up_To (W : Pixel_Type) return Sizing_Track is
        ((Kind => By_Auto), (By_Length, W), others => <>);
      function Fit (W : Pixel_Type) return Sizing_Track is
        ((Kind => By_Auto), (Kind => By_Max_Content), W);

      --  An item as wide as its content, Low to High.
      function It (First : Positive; Low, High : Pixel_Type; Span : Positive := 1)
        return Track_Item is ((First, Span, 0.0, Low, Low, High));
      --  One of a definite width.
      function Set (First : Positive; W : Pixel_Type; Span : Positive := 1)
        return Track_Item is ((First, Span, W, W, W, W));
      --  A scroll container.
      function Scroll (First : Positive; W : Pixel_Type) return Track_Item is
        ((First, 1, 0.0, 0.0, W, W));

      In_300 : constant Track_Space := (Definite, 300.0);
      At_Max : constant Track_Space := (Kind => Max_Content_Constraint, others => <>);
      At_Min : constant Track_Space := (Kind => Min_Content_Constraint, others => <>);

      procedure Check
        (What    : String;
         Tracks  : Sizing_Track_Array;
         Items   : Track_Item_Array;
         Want    : Pixels;
         Space   : Track_Space := In_300;
         Gap     : Pixel_Type := 0.0;
         Stretch : Boolean := True)
      is
         Got : Pixels (Tracks'Range);
      begin
         Size_Tracks (Tracks, Items, Gap, Space, Stretch, Got);
         Assert_True
           ((for all T in Got'Range => abs (Got (T) - Want (T)) < 0.01),
            "track sizing: " & What & Got'Image);
      end Check;

      One_Each : constant Track_Item_Array := [It (1, 10.0, 10.0), It (2, 10.0, 10.0)];
   begin
      Check ("auto tracks stretch", [Auto_T, Auto_T],
             [It (1, 50.0, 50.0), It (2, 70.0, 70.0)], [140.0, 160.0]);
      Check ("not under another alignment", [Auto_T, Auto_T],
             [It (1, 50.0, 50.0), It (2, 70.0, 70.0)], [50.0, 70.0], Stretch => False);
      Check ("auto tracks shrink below their max-content", [Auto_T, Auto_T],
             [It (1, 100.0, 300.0), It (2, 100.0, 300.0)], [150.0, 150.0]);
      Check ("growth stops at each limit", [Auto_T, Auto_T],
             [It (1, 50.0, 60.0), It (2, 50.0, 300.0)], [60.0, 240.0]);
      Check ("content keywords do not stretch", [Min_T, Max_T, Auto_T],
             [It (1, 50.0, 90.0), It (2, 50.0, 90.0)], [50.0, 90.0, 160.0]);
      Check ("fr shares past the fixed track and gap", [Px_T (80.0), Fr (1.0), Fr (3.0)],
             One_Each, [80.0, 50.0, 150.0], Gap => 10.0);
      Check ("factors under one leave space", [Fr (0.25), Fr (0.25)], One_Each, [75.0, 75.0]);
      Check ("0fr is its content", [Fr (0.0), Fr (1.0)], [It (1, 40.0, 40.0)], [40.0, 260.0]);
      Check ("an fr track no narrower than its item", [Fr (1.0), Fr (1.0)],
             [It (1, 200.0, 200.0)], [200.0, 100.0]);
      Check ("unless its minimum is a length", [Fr_From (0.0, 1.0), Fr (1.0)],
             [It (1, 200.0, 200.0)], [150.0, 150.0]);
      Check ("or the item scrolls", [Fr (1.0), Fr (1.0)], [Scroll (1, 200.0)], [150.0, 150.0]);
      Check ("a length minimum freezes an fr track", [Fr_From (100.0, 1.0), Fr (3.0)],
             One_Each, [100.0, 200.0]);
      Check ("a fixed track stays fixed", [Px_T (50.0), Fr (1.0)],
             [It (1, 120.0, 120.0)], [50.0, 250.0]);
      Check ("an automatic minimum within a fixed maximum", [Up_To (100.0), Fr (1.0)],
             [It (1, 150.0, 150.0)], [100.0, 200.0]);
      Check ("a definite width past it", [Up_To (100.0), Fr (1.0)],
             [Set (1, 150.0)], [150.0, 150.0]);
      Check ("fit-content() at its limit", [Fit (100.0), Fr (1.0)],
             [It (1, 50.0, 200.0)], [100.0, 200.0]);
      Check ("at its content", [Fit (100.0), Fr (1.0)], [It (1, 50.0, 80.0)], [80.0, 220.0]);
      Check ("at its minimum", [Fit (100.0), Fr (1.0)], [It (1, 150.0, 200.0)], [150.0, 150.0]);

      Check ("a span grows its tracks alike", [Auto_T, Auto_T],
             [It (1, 200.0, 200.0, Span => 2), It (1, 50.0, 50.0), It (2, 10.0, 10.0)],
             [120.0, 80.0], Stretch => False);
      Check ("the auto ones only", [Px_T (50.0), Auto_T],
             [It (1, 200.0, 200.0, Span => 2)], [50.0, 150.0], Stretch => False);
      Check ("up to a limit first", [Up_To (60.0), Auto_T],
             [It (1, 200.0, 200.0, Span => 2), It (1, 10.0, 10.0), It (2, 10.0, 10.0)],
             [60.0, 140.0], Stretch => False);
      Check ("less the gap it covers", [Auto_T, Auto_T],
             [It (1, 200.0, 200.0, Span => 2)], [90.0, 90.0], Gap => 20.0, Stretch => False);
      Check ("shorter spans before longer", [Auto_T, Auto_T, Auto_T],
             [It (1, 210.0, 210.0, Span => 3), It (1, 100.0, 100.0, Span => 2)],
             [50.0, 50.0, 110.0], Stretch => False);
      Check ("a span over fr tracks holds none by its content", [Fr (1.0), Fr (1.0)],
             [It (1, 400.0, 400.0, Span => 2)], [150.0, 150.0]);
      Check ("a definite one by the factors", [Fr (1.0), Fr (3.0)],
             [Set (1, 400.0, Span => 2)], [100.0, 300.0]);
      Check ("the rest alike where they add up to less than one", [Fr (0.2), Fr (0.6)],
             [Set (1, 300.0, Span => 2)], [90.0, 210.0], (Definite, 100.0));
      Check ("limits past growing, fit-content()'s too", [Auto_T, Px_T (30.0), Fit (185.0)],
             [It (1, 30.0, 150.0, Span => 3), It (1, 50.0, 50.0), It (2, 10.0, 50.0, Span => 2)],
             [75.0, 30.0, 45.0], Stretch => False);

      Check ("max-content: an fr as wide as any track asks", [Fr (1.0), Fr (2.0)],
             [It (1, 20.0, 50.0), It (2, 20.0, 70.0)], [50.0, 100.0], At_Max);
      Check ("max-content: at the most of each", [Auto_T, Up_To (100.0)],
             [It (1, 20.0, 50.0)], [50.0, 100.0], At_Max);
      Check ("min-content: at the least of each", [Fr (1.0), Auto_T],
             [It (1, 20.0, 50.0), It (2, 30.0, 70.0)], [20.0, 30.0], At_Min);
      Check ("max-content: an item that scrolls holds no 0fr track", [Auto_T, Fr (0.0)],
             [Scroll (1, 50.0), Scroll (2, 200.0)], [50.0, 0.0], At_Max);
      Check ("min-content: nor any other", [Auto_T, Fr (1.0)],
             [Scroll (1, 50.0), Scroll (2, 200.0)], [0.0, 0.0], At_Min);
      Check ("fr tracks fill a minimum size", [Fr (1.0), Fr (3.0)], One_Each, [50.0, 150.0],
             (Max_Content_Constraint, Least => 200.0, others => <>));
      Check ("auto tracks too", [Auto_T, Auto_T],
             [It (1, 10.0, 10.0), It (2, 30.0, 30.0)], [90.0, 110.0],
             (Max_Content_Constraint, Least => 200.0, others => <>));
      Check ("growth goes past a maximum size", [Up_To (100.0), Up_To (100.0)],
             One_Each, [100.0, 100.0],
             (Max_Content_Constraint, Most => 120.0, others => <>));

      Check ("no space is not none given", [Fr (1.0), Fr (1.0)],
             [It (1, 20.0, 50.0)], [20.0, 0.0], (Definite, 0.0));
      Check ("fractions of any two sizes", [Fr (1.0E30), Fr (1.0E-30), Px_T (1.0E-37)],
             [1 .. 0 => <>], [300.0, 0.0, 0.0]);
   end Test_Size_Tracks;

   procedure Test_Relative_Subtree is
      --  A relative parent's descendants must move with the offset.
      --  Container (400x200, flex row)
      --    └─ Middle (100x80, position:relative, left:15, top:10, flex column)
      --         ├─ GrandA (100x30, static)
      --         └─ GrandB (100x30, static)
      Container : constant Widget_Handle :=
        Make_Flex_Container (400.0, 200.0);

      Middle_Rules : constant Style_Rules := (
        Width     => Set (Size (Px (100.0))),
        Height    => Set (Size (Px (80.0))),
        Display   => Set (Flex),
        Flex_Direction => Set (Column),
        Position  => Set (Relative),
        Left      => Set_Left (Inset (Px (15.0))),
        Top       => Set_Top (Inset (Px (10.0))),
        others    => <>);
      Middle : constant Widget_Handle := Make_Child (Middle_Rules);
      --  Re-apply with flex-column so it lays out children vertically
      Middle_Parts : constant Part_Style_Array := [
        Main_Part => (Style => From (Middle_Rules).Build, Enabled => True),
        others => <>];

      GrandA : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Px (100.0))),
                     Height => Set (Size (Px (30.0))),
                     others => <>));
      GrandB : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Px (100.0))),
                     Height => Set (Size (Px (30.0))),
                     others => <>));

      GM, GA, GB : Rectangle;
   begin
      Set_Part_Styles (Middle, Middle_Parts);
      Add_Child (Middle, GrandA);
      Add_Child (Middle, GrandB);
      Add_Child (Container, Middle);
      Layout_Tree (Container);

      GM := Get_Geometry (Middle);
      GA := Get_Geometry (GrandA);
      GB := Get_Geometry (GrandB);

      --  Middle shifted by left:15, top:10
      Assert_Close (GM.X, 15.0, "rel-subtree: middle X = 0 + left:15");
      Assert_Close (GM.Y, 10.0, "rel-subtree: middle Y = 0 + top:10");

      --  GrandA must be inside Middle's shifted box
      Assert_Close (GA.X, 15.0,
                    "rel-subtree: grandA X = middle.X (15)");
      Assert_Close (GA.Y, 10.0,
                    "rel-subtree: grandA Y = middle.Y (10)");
      Assert_Close (GA.Height, 30.0,
                    "rel-subtree: grandA height = 30");

      --  GrandB stacks below GrandA in column direction
      Assert_Close (GB.X, 15.0,
                    "rel-subtree: grandB X = middle.X (15)");
      Assert_Close (GB.Y, 40.0,
                    "rel-subtree: grandB Y = middle.Y (10) + grandA.H (30)");
   end Test_Relative_Subtree;

   procedure Test_Relative_Offset_Px is
      --  A relative child should keep its flow position but shift visually
      Container : constant Widget_Handle :=
        Make_Flex_Container (400.0, 100.0);
      Child1 : constant Widget_Handle :=
        Make_Child ((Width => Set (Size (Px (80.0))),
                     Height => Set (Size (Px (40.0))),
                     others => <>));
      Child2 : constant Widget_Handle :=
        Make_Child ((Width => Set (Size (Px (80.0))),
                     Height => Set (Size (Px (40.0))),
                     Position => Set (Relative),
                     Left => Set_Left (Inset (Px (10.0))),
                     Top => Set_Top (Inset (Px (5.0))),
                     others => <>));
      Child3 : constant Widget_Handle :=
        Make_Child ((Width => Set (Size (Px (80.0))),
                     Height => Set (Size (Px (40.0))),
                     others => <>));
      G1, G2, G3 : Rectangle;
   begin
      Add_Child (Container, Child1);
      Add_Child (Container, Child2);
      Add_Child (Container, Child3);
      Layout_Tree (Container);

      G1 := Get_Geometry (Child1);
      G2 := Get_Geometry (Child2);
      G3 := Get_Geometry (Child3);

      --  Child1 at flow start
      Assert_Close (G1.X, 0.0, "rel: child1 X at flow start");
      --  Child2 shifted by left:10, top:5 from its flow position (80)
      Assert_Close (G2.X, 90.0, "rel: child2 X = 80 + left:10");
      Assert_Close (G2.Y, 5.0, "rel: child2 Y = 0 + top:5");
      --  Child3 at its normal flow position (not affected by child2's offset)
      Assert_Close (G3.X, 160.0, "rel: child3 X at normal flow (160)");
   end Test_Relative_Offset_Px;

   procedure Test_Absolute_Basic is
      --  An absolute child should be positioned against parent content box
      --  and excluded from flow
      Container : constant Widget_Handle :=
        Make_Flex_Container (400.0, 200.0);
      Flow_Child : constant Widget_Handle :=
        Make_Child ((Width => Set (Size (Px (100.0))),
                     Height => Set (Size (Px (50.0))),
                     others => <>));
      Abs_Child : constant Widget_Handle :=
        Make_Child ((Width => Set (Size (Px (60.0))),
                     Height => Set (Size (Px (30.0))),
                     Position => Set (Absolute),
                     Left => Set_Left (Inset (Px (20.0))),
                     Top => Set_Top (Inset (Px (10.0))),
                     others => <>));
      Flow2 : constant Widget_Handle :=
        Make_Child ((Width => Set (Size (Px (100.0))),
                     Height => Set (Size (Px (50.0))),
                     others => <>));
      GF1, GA, GF2 : Rectangle;
   begin
      Add_Child (Container, Flow_Child);
      Add_Child (Container, Abs_Child);
      Add_Child (Container, Flow2);
      Layout_Tree (Container);

      GF1 := Get_Geometry (Flow_Child);
      GA  := Get_Geometry (Abs_Child);
      GF2 := Get_Geometry (Flow2);

      --  Flow children should be adjacent (absolute child excluded from flow)
      Assert_Close (GF1.X, 0.0, "abs: flow child1 X");
      Assert_Close (GF2.X, 100.0, "abs: flow child2 X = 100 (abs excluded)");
      --  Absolute child positioned at left:20, top:10
      Assert_Close (GA.X, 20.0, "abs: absolute X = left:20");
      Assert_Close (GA.Y, 10.0, "abs: absolute Y = top:10");
      Assert_Close (GA.Width, 60.0, "abs: absolute width = explicit 60");
      Assert_Close (GA.Height, 30.0, "abs: absolute height = explicit 30");
   end Test_Absolute_Basic;

   procedure Test_Absolute_Dual_Inset_Sizing is
      --  When both left+right (or top+bottom) are set and no explicit size,
      --  width/height should be derived from container - insets
      Container : constant Widget_Handle :=
        Make_Flex_Container (400.0, 200.0);
      Abs_Child : constant Widget_Handle :=
        Make_Child ((Position => Set (Absolute),
                     Left => Set_Left (Inset (Px (30.0))),
                     Right => Set_Right (Inset (Px (50.0))),
                     Top => Set_Top (Inset (Px (10.0))),
                     Bottom => Set_Bottom (Inset (Px (20.0))),
                     others => <>));
      GA : Rectangle;
   begin
      Add_Child (Container, Abs_Child);
      Layout_Tree (Container);

      GA := Get_Geometry (Abs_Child);

      Assert_Close (GA.X, 30.0, "dual-inset: X = left:30");
      Assert_Close (GA.Y, 10.0, "dual-inset: Y = top:10");
      Assert_Close (GA.Width, 320.0,
                    "dual-inset: W = 400 - 30 - 50 = 320");
      Assert_Close (GA.Height, 170.0,
                    "dual-inset: H = 200 - 10 - 20 = 170");
   end Test_Absolute_Dual_Inset_Sizing;

   procedure Test_Absolute_Right_Bottom_Anchor is
      --  When only right/bottom are set, child anchors from those edges
      Container : constant Widget_Handle :=
        Make_Flex_Container (400.0, 200.0);
      Abs_Child : constant Widget_Handle :=
        Make_Child ((Width => Set (Size (Px (80.0))),
                     Height => Set (Size (Px (40.0))),
                     Position => Set (Absolute),
                     Right => Set_Right (Inset (Px (10.0))),
                     Bottom => Set_Bottom (Inset (Px (20.0))),
                     others => <>));
      GA : Rectangle;
   begin
      Add_Child (Container, Abs_Child);
      Layout_Tree (Container);

      GA := Get_Geometry (Abs_Child);

      --  X = container_width - right - width = 400 - 10 - 80 = 310
      Assert_Close (GA.X, 310.0, "right-anchor: X = 400-10-80");
      --  Y = container_height - bottom - height = 200 - 20 - 40 = 140
      Assert_Close (GA.Y, 140.0, "bottom-anchor: Y = 200-20-40");
   end Test_Absolute_Right_Bottom_Anchor;

   procedure Test_Absolute_Zero_Inset_Explicit is
      --  left:0 counts as set (not the same as unset): dual-inset width = 400-0-10 = 390.
      Container : constant Widget_Handle :=
        Make_Flex_Container (400.0, 200.0);
      Abs_Child : constant Widget_Handle :=
        Make_Child ((Position => Set (Absolute),
                     Left => Set_Left (Inset (Px (0.0))),
                     Right => Set_Right (Inset (Px (10.0))),
                     Top => Set_Top (Inset (Px (0.0))),
                     Bottom => Set_Bottom (Inset (Px (0.0))),
                     others => <>));
      GA : Rectangle;
   begin
      Add_Child (Container, Abs_Child);
      Layout_Tree (Container);

      GA := Get_Geometry (Abs_Child);

      Assert_Close (GA.X, 0.0, "zero-inset: X = left:0");
      Assert_Close (GA.Y, 0.0, "zero-inset: Y = top:0");
      Assert_Close (GA.Width, 390.0,
                    "zero-inset: W = 400-0-10 (left:0 is set, dual-inset)");
      Assert_Close (GA.Height, 200.0,
                    "zero-inset: H = 200-0-0 (top:0 and bottom:0 both set)");
   end Test_Absolute_Zero_Inset_Explicit;


   --  A column flex container stretches its children across the cross
   --  axis, but only those that left that size to the layout. A child
   --  that states width: 430px keeps it and overflows if the container
   --  is narrower -- which is exactly what the overflow example's
   --  horizontal row is meant to show.
   procedure Test_Cross_Axis_Stretch_Respects_Declared_Size is
      Column : constant Widget_Handle := Make_Flex_Container (300.0, 200.0);
      Col_Style : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      Fixed  : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Px (430.0))),
                     Height => Set (Size (Px (40.0))),
                     others => <>));
      Auto   : constant Widget_Handle :=
        Make_Child ((Height => Set (Size (Px (40.0))), others => <>));
   begin
      Set_Part_Style (Column, Main_Part, From (Col_Style).Build);
      Add_Child (Column, Fixed);
      Add_Child (Column, Auto);
      Layout (Column);

      Assert_Close (Get_Geometry (Fixed).Width, 430.0,
                    "a declared width survives cross-axis stretch");
      Assert_Close (Get_Geometry (Auto).Width, 300.0,
                    "a child without a width still stretches");
   end Test_Cross_Axis_Stretch_Respects_Declared_Size;

   --  The same rule with the axes swapped, since the implementation asks
   --  the direction which size is the cross one.
   procedure Test_Row_Stretch_Respects_Declared_Height is
      Row   : constant Widget_Handle := Make_Flex_Container (300.0, 200.0);
      Fixed : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Px (40.0))),
                     Height => Set (Size (Px (60.0))),
                     others => <>));
      Auto  : constant Widget_Handle :=
        Make_Child ((Width => Set (Size (Px (40.0))), others => <>));
   begin
      Add_Child (Row, Fixed);
      Add_Child (Row, Auto);
      Layout (Row);

      Assert_Close (Get_Geometry (Fixed).Height, 60.0,
                    "a declared height survives cross-axis stretch in a row");
      Assert_Close (Get_Geometry (Auto).Height, 200.0,
                    "a child without a height still stretches in a row");
   end Test_Row_Stretch_Respects_Declared_Height;

   --  A percentage cross size is declared, so stretch must not replace
   --  it -- but the preferred size cannot resolve a percentage, having
   --  no container to resolve against, so the layout resolves it against
   --  the line. Getting this wrong collapses such children to nothing.
   procedure Test_Percentage_Cross_Size_Resolves_Against_The_Line is
      Column : constant Widget_Handle := Make_Flex_Container (300.0, 200.0);
      Col_Style : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      Half : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Pct (50.0))),
                     Height => Set (Size (Px (40.0))),
                     others => <>));
      Full : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Pct (100.0))),
                     Height => Set (Size (Px (40.0))),
                     others => <>));

      Row : constant Widget_Handle := Make_Flex_Container (300.0, 200.0);
      Half_H : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Px (40.0))),
                     Height => Set (Size (Pct (50.0))),
                     others => <>));
      Full_H : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Px (40.0))),
                     Height => Set (Size (Pct (100.0))),
                     others => <>));
   begin
      Set_Part_Style (Column, Main_Part, From (Col_Style).Build);
      Add_Child (Column, Half);
      Add_Child (Column, Full);
      Layout (Column);

      Assert_Close (Get_Geometry (Half).Width, 150.0,
                    "a 50% width resolves against the container, not stretch");
      Assert_Close (Get_Geometry (Full).Width, 300.0,
                    "a 100% width fills the line");

      Add_Child (Row, Half_H);
      Add_Child (Row, Full_H);
      Layout (Row);

      Assert_Close (Get_Geometry (Half_H).Height, 100.0,
                    "a 50% height resolves against the row's cross size");
      Assert_Close (Get_Geometry (Full_H).Height, 200.0,
                    "a 100% height fills the row");
   end Test_Percentage_Cross_Size_Resolves_Against_The_Line;

   --  CSS Flexbox 7.2.3: flex-basis: auto means "use the main size
   --  property", and a percentage there resolves against the containing
   --  block's inner main size. The item cannot resolve it on its own --
   --  it has no containing block to measure against -- so the container
   --  does, from the size it is handing out.
   procedure Test_Percentage_Main_Size_Resolves_Against_The_Container is
      Row_W  : constant Pixel_Type := 300.0;
      Col_H  : constant Pixel_Type := 200.0;

      Rigid_Half : constant Style_Rules :=
        (Width       => Set (Size (Pct (50.0))),
         Height      => Set (Size (Px (20.0))),
         Flex_Shrink => Set (0.0),
         others      => <>);

      Row : constant Widget_Handle := Make_Flex_Container (Row_W, 100.0);
      Half : constant Widget_Handle := Make_Child (Rigid_Half);
      Basis_Half : constant Widget_Handle :=
        Make_Child ((Flex_Basis  => Set (Basis (Pct (50.0))),
                     Height      => Set (Size (Px (20.0))),
                     Flex_Shrink => Set (0.0),
                     others      => <>));

      Column : constant Widget_Handle := Make_Flex_Container (100.0, Col_H);
      Col_Style : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      Half_H : constant Widget_Handle :=
        Make_Child ((Width       => Set (Size (Px (40.0))),
                     Height      => Set (Size (Pct (50.0))),
                     Flex_Shrink => Set (0.0),
                     others      => <>));

      --  Sizing a container is what makes its main size indefinite: the
      --  answer is the input to the size the percentage would resolve
      --  against. CSS falls back to content sizing there, and so must
      --  the floor an inflexible item puts under the container.
      Unsized : constant Widget_Handle := Make_Flex_Container (0.0, 0.0);
      Content_Sized : constant Widget_Handle := Make_Child (Rigid_Half);
      Chip : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Px (60.0))),
                     Height => Set (Size (Px (22.0))),
                     others => <>));
   begin
      Add_Child (Row, Half);
      Add_Child (Row, Basis_Half);
      Layout (Row);

      Assert_Close (Get_Geometry (Half).Width, Row_W / 2.0,
                    "a 50% width is half the row's content box");
      Assert_Close (Get_Geometry (Basis_Half).Width, Row_W / 2.0,
                    "which is what flex-basis: 50% already gave");

      Set_Part_Style (Column, Main_Part, From (Col_Style).Build);
      Add_Child (Column, Half_H);
      Layout (Column);

      Assert_Close (Get_Geometry (Half_H).Height, Col_H / 2.0,
                    "a 50% height is half the column's content box");

      Add_Child (Content_Sized, Chip);
      Add_Child (Unsized, Content_Sized);

      Assert_Close (Get_Content_Min_Size (Unsized).Width, 60.0,
                    "against an indefinite main size the percentage yields"
                    & " to the content, which still floors the container");
   end Test_Percentage_Main_Size_Resolves_Against_The_Container;

   --  Assigned_Width is the width the caller already resolved and is
   --  about to render at, so the answer reports it back unchanged. A
   --  child whose own width is a percentage would otherwise have it
   --  applied twice -- narrowed to 150 by the caller, then to 75 here.
   procedure Test_Measure_At_Width_Reports_The_Assigned_Width is
      Half : constant Widget_Handle :=
        Make_Child ((Width  => Set (Size (Pct (50.0))),
                     Height => Set (Size (Px (20.0))),
                     others => <>));
      Plain : constant Widget_Handle :=
        Make_Child ((Height => Set (Size (Px (20.0))), others => <>));
   begin
      Assert_Close (Measure_At_Width (Half, 150.0).Width, 150.0,
                    "a percentage width is not resolved a second time");
      Assert_Close (Measure_At_Width (Plain, 300.0).Width, 300.0,
                    "the assigned width is what comes back");
      Assert_Close (Measure_At_Width (Half, 150.0).Height, 20.0,
                    "a declared height still wins over the measurement");
   end Test_Measure_At_Width_Reports_The_Assigned_Width;

   procedure Test_Automatic_Minimum is
   begin
      Assert_Close
        (Automatic_Minimum (True, Pixel_Type'Last, Overflow_Visible, 5.0, 80.0),
         5.0, "a declared minimum is the demand, content notwithstanding");
      Assert_Close
        (Automatic_Minimum (False, Pixel_Type'Last, Overflow_Visible, 5.0, 80.0),
         80.0, "the automatic minimum is the content's");
      Assert_Close
        (Automatic_Minimum (False, Pixel_Type'Last, Overflow_Hidden, 5.0, 80.0),
         0.0, "an axis that hides its overflow needs no room");
      Assert_Close
        (Automatic_Minimum (False, Pixel_Type'Last, Overflow_Clip, 5.0, 80.0),
         80.0, "clip is no scroll container and keeps the content's");
      Assert_Close
        (Automatic_Minimum (False, 30.0, Overflow_Visible, 5.0, 80.0),
         30.0, "a declared size caps the content floor");

      Assert_Close
        (Axis_Minimum (Size (Px (0.0)), Size (Px (30.0)), Overflow_Visible,
                       0.0, 80.0),
         0.0, "min-width: 0 lets the item shrink past its content");
      Assert_Close
        (Axis_Minimum (Default_Size, Size (Px (30.0)), Overflow_Visible,
                       0.0, 80.0),
         30.0, "a declared px width caps the floor");
      Assert_Close
        (Axis_Minimum (Default_Size, Size (Pct (50.0)), Overflow_Visible,
                       0.0, 80.0),
         80.0, "a percentage without a container does not cap");
      Assert_Close
        (Axis_Minimum (Default_Size, Size (Pct (50.0)), Overflow_Visible,
                       0.0, 80.0, Container => 100.0),
         50.0, "a percentage against a known container caps");
   end Test_Automatic_Minimum;

   procedure Test_Make_Flex_Child_Info is
      Sizes : constant Flex_Item_Sizes :=
        (Base        => 60.0,
         Preferred   => (70.0, 20.0),
         Demand      => (4.0, 6.0),
         Content_Min => (40.0, 18.0),
         Declared    => (Pixel_Type'Last, Pixel_Type'Last),
         Max         => (200.0, 300.0),
         Margin      => (1.0, 2.0, 3.0, 4.0),
         Least       => (0.0, 0.0),
         Max_Caps    => True);
      Style : Resolved_Style :=
        (Flex_Grow   => 2.0,
         Flex_Shrink => 1.0,
         Align_Self  => Center,
         others      => <>);
      Info : Flex_Child_Info;
   begin
      Info := Make_Flex_Child_Info (Style, Row, Sizes);
      Assert_True (Info.Flex_Grow = 2.0 and then Info.Flex_Shrink = 1.0,
                   "grow and shrink come from the style");
      Assert_True (Info.Align_Self = Center, "align-self comes from the style");
      Assert_Close (Info.Flex_Basis, 60.0, "the base is the measured one");
      Assert_True (not Info.Basis_Is_Definite, "an auto basis is not definite");
      Assert_Close (Info.Min_Main, 40.0, "row: automatic minimum is the min-content width");
      Assert_Close (Info.Min_Cross, 6.0, "row: cross minimum is the demanded height");
      Assert_Close (Info.Max_Main, 200.0, "row: max main is max-width");
      Assert_Close (Info.Max_Cross, 300.0, "row: max cross is max-height");
      Assert_Close (Info.Content_Main, 70.0, "row: content main is the preferred width");
      Assert_Close (Info.Content_Cross, 20.0, "row: content cross is the preferred height");
      Assert_True (not Info.Cross_Is_Definite, "an auto height is not definite");
      Assert_Close (Info.Margin.Left, 4.0, "margins pass through");

      Info := Make_Flex_Child_Info
        (Style, Row, (Sizes with delta Max => (10.0, 10.0), Least => (50.0, 30.0)));
      Assert_Close (Hypothetical_Main_Size (Info), 50.0,
                    "padding and border hold against max-width");
      Assert_Close (Info.Min_Cross, 30.0, "and across");

      Info := Make_Flex_Child_Info (Style, Column, Sizes);
      Assert_Close (Info.Min_Main, 18.0, "column: automatic minimum is the min-content height");
      Assert_Close (Info.Content_Main, 20.0, "column: content main is the preferred height");
      Assert_Close (Info.Max_Main, 300.0, "column: max main is max-height");

      Style.Min_Width := Size (Px (0.0));
      Info := Make_Flex_Child_Info (Style, Row, Sizes);
      Assert_Close (Info.Min_Main, 4.0, "a declared min-width replaces the automatic minimum");

      Style.Min_Width := Default_Size;
      Style.Overflow_X := Overflow_Hidden;
      Info := Make_Flex_Child_Info (Style, Row, Sizes);
      Assert_Close (Info.Min_Main, 0.0, "an item hiding its overflow has no content floor");

      Style.Overflow_X := Overflow_Visible;
      Style.Flex_Shrink := 0.0;
      Info := Make_Flex_Child_Info (Style, Row, (Sizes with delta Base => 90.0));
      Assert_Close (Info.Min_Main, 90.0, "an item that cannot shrink is floored at its base");
      Info := Make_Flex_Child_Info
        (Style, Row, (Sizes with delta Base => 250.0));
      Assert_Close (Info.Min_Main, 200.0, "that floor is capped by the maximum");

      Style.Overflow_X := Overflow_Hidden;
      Info := Make_Flex_Child_Info (Style, Row, (Sizes with delta Base => 90.0));
      Assert_Close (Info.Min_Main, 0.0,
                    "an item hiding its overflow is not floored at its base");
      Style.Overflow_X := Overflow_Visible;

      Style.Flex_Shrink := 1.0;
      Info := Make_Flex_Child_Info
        (Style, Row, (Sizes with delta Declared => (25.0, Pixel_Type'Last)));
      Assert_Close (Info.Min_Main, 25.0, "a declared width caps the content floor");
      Info := Make_Flex_Child_Info
        (Style, Column, (Sizes with delta Declared => (25.0, 12.0)));
      Assert_Close (Info.Min_Main, 12.0, "column: a declared height caps the content floor");
      Info := Make_Flex_Child_Info (Style, Row, (Sizes with delta Max => (30.0, 300.0)));
      Assert_Close (Info.Min_Main, 30.0, "a maximum caps the content floor");
      Style.Min_Width := Size (Px (35.0));
      Info := Make_Flex_Child_Info
        (Style, Row, (Sizes with delta Demand => (35.0, 0.0), Max => (30.0, 300.0)));
      Assert_Close (Info.Min_Main, 35.0, "but not a declared minimum");
      Style.Min_Width := Default_Size;

      Style.Height := Size (Px (20.0));
      Style.Flex_Basis := (Kind => Fixed, Size => Px (0.0));
      Info := Make_Flex_Child_Info (Style, Row, Sizes);
      Assert_True (Info.Cross_Is_Definite, "a declared height is definite on a row");
      Assert_True (Info.Basis_Is_Definite, "a declared basis is definite");
   end Test_Make_Flex_Child_Info;

   procedure Test_Make_Contexts is
      Box   : constant Rectangle := (1.0, 2.0, 300.0, 200.0);
      Style : constant Resolved_Style :=
        (Flex_Direction  => Column,
         Flex_Wrap       => Wrap,
         Justify_Content => Space_Between,
         Align_Items     => Flex_End,
         Gap             => Gap (Px (5.0), Px (7.0)),
         Grid_Columns    => 3,
         Grid_Rows       => 2,
         Grid_Column     => 2,
         Grid_Row        => 1,
         Grid_Column_Span => 2,
         Overflow_Y      => Overflow_Auto,
         others          => <>);
      F : constant Flex_Layout_Context := Make_Flex_Context (Style, Box);
      G : constant Grid_Layout_Context := Make_Explicit_Grid (Style);
   begin
      Assert_True (F.Container = Box and then F.Direction = Column
                   and then F.Wrap = Wrap and then F.Justify_Content = Space_Between
                   and then F.Align_Items = Flex_End,
                   "the flex context carries the container's settings");
      Assert_Close (F.Main_Gap, 5.0, "column: the main gap is row-gap");
      Assert_Close (F.Cross_Gap, 7.0, "column: the cross gap is column-gap");

      Assert_True (G.Columns = 3 and then G.Explicit_Rows = 2,
                   "the explicit grid has the columns and rows counted");
   end Test_Make_Contexts;

   procedure Test_Grid_Reports_Column_Widths is
      Rects : Rectangle_Array (1 .. 2);
      Cols  : Pixels (1 .. 3);
   begin
      Lay_Out ((Of_Columns ([Auto_Track, Length_Track (Px (60.0)), Fr_Track (1.0)])
                with delta Gap => Gap (Px (5.0))),
               (0.0, 0.0, 310.0, 0.0),
               [Wide (1, 40.0, 40.0), Wide (2, 250.0, 250.0, Span => 2)], Rects, Cols);
      Assert_Close (Cols (1), 40.0, "an auto column reports its content width");
      Assert_Close (Cols (2), 60.0, "a px column keeps its width under a wider span");
      Assert_Close (Cols (3), 200.0, "a flexible column reports its share");
      Assert_Close (Rects (2).Width, Cols (2) + 5.0 + Cols (3),
                    "the spanning item covers the columns reported");
   end Test_Grid_Reports_Column_Widths;

   --  Three 100-wide columns and 10-high rows, so a cell's position
   --  reads back as its column and row.
   procedure Test_Grid_Auto_Placement is
      function Item
        (Column, Row : Natural := 0; Column_Span, Row_Span : Positive := 1)
         return Layout_Flex_Grid_Test.Item is
        ((At_Cell (Column, Row, Column_Span, Row_Span), (0.0, 0.0), (0.0, 10.0)));

      --  Where Items go, three columns or as many as Columns.
      function Placed (Items : Item_Array; Columns : Positive := 3; Rows : Natural := 0)
        return Rectangle_Array
      is
         Cols : Pixels (1 .. Columns);
      begin
         return R : Rectangle_Array (Items'Range) do
            Lay_Out ((Of_Columns ([1 .. 3 => Length_Track (Px (100.0))])
                      with delta Grid_Rows => Grid_Rows_Value (Rows)),
                     (0.0, 0.0, 300.0, 0.0), Items, R, Cols);
         end return;
      end Placed;

      procedure Expect
        (Kids : Rectangle_Array; I : Positive; Column, Row : Positive;
         What : String) is
      begin
         Assert_True
           (abs (Kids (I).X - 100.0 * Pixel_Type (Column - 1)) < Eps
            and then abs (Kids (I).Y - 10.0 * Pixel_Type (Row - 1)) < Eps,
            What & ": expected column" & Column'Image & " row" & Row'Image
            & ", got x" & Kids (I).X'Image & " y" & Kids (I).Y'Image);
      end Expect;
   begin
      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Column => 1, Row => 1, Column_Span => 2), Item, Item]);
      begin
         Expect (Kids, 2, 3, 1, "an auto item skips cells a span covers");
         Expect (Kids, 3, 1, 2, "and the next one wraps to the next row");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Row_Span => 2), Item, Item, Item, Item]);
      begin
         Expect (Kids, 4, 2, 2, "a row span keeps its column taken below it");
         Expect (Kids, 5, 3, 2, "the row continues past it");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item, Item (Column => 1), Item]);
      begin
         Expect (Kids, 2, 1, 2, "a column-only item moves down to a free row");
         Expect (Kids, 3, 2, 2, "auto items continue from it");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item, Item (Row => 2), Item (Row => 2), Item, Item]);
      begin
         Expect (Kids, 2, 1, 2, "a row-only item takes the row's first column");
         Expect (Kids, 3, 2, 2, "the next one in that row takes the next column");
         Expect (Kids, 4, 2, 1, "auto items fill around row-only ones");
         Expect (Kids, 5, 3, 1, "in order");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item, Item (Column_Span => 3)]);
      begin
         Expect (Kids, 2, 1, 2, "a span that does not fit the row starts the next");
         Assert_Close (Kids (2).Width, 300.0, "and covers every column");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Column => 2, Row => 1), Item (Column => 2, Row => 1)]);
      begin
         Expect (Kids, 1, 2, 1, "an item with both lines goes where it asks");
         Expect (Kids, 2, 2, 1, "even onto another");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item, Item, Item (Column => 1)]);
      begin
         Expect (Kids, 3, 1, 2, "a column before the cursor's starts the next row");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Column => 9, Row => 1, Column_Span => 2)], Columns => 10);
      begin
         Expect (Kids, 1, 4, 1, "a column past the template is an implicit one, after empty ones");
         Assert_Close (Kids (1).Width, 0.0, "as wide as the item needs");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Column_Span => 3), Item (Column_Span => 3), Item]);
      begin
         Expect (Kids, 2, 1, 2, "full-width spans stack");
         Expect (Kids, 3, 1, 3, "and the next item goes below them");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item, Item (Column => 1, Row => 1)]);
      begin
         Expect (Kids, 1, 2, 1, "an item placed later in order still claims its cell first");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Row => 1, Column_Span => 3), Item (Row => 1)], Columns => 4);
      begin
         Expect (Kids, 2, 4, 1, "a row-only item with no room left takes an implicit column");
      end;

      declare
         Kids : constant Rectangle_Array := Placed
           ([for I in 1 .. 6 => Item], Rows => 1);
      begin
         Expect (Kids, 6, 3, 2, "items run past the declared row count");
      end;

      --  Row spans, a column-only span and auto items packed around them.
      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Row_Span => 3), Item (Column => 2, Row_Span => 2), Item, Item, Item]);
      begin
         Expect (Kids, 2, 2, 1, "a column-only span takes its column in the cursor's row");
         Expect (Kids, 3, 3, 1, "an auto item takes the cell left in that row");
         Expect (Kids, 4, 3, 2, "the next skips the cells both spans cover");
         Expect (Kids, 5, 2, 3, "and the one after finds the cell the shorter span left");
      end;

      --  A span past Max_Grid_Span is read as it, and lays out at once.
      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Row_Span => Natural'Last), Item (Column_Span => Natural'Last), Item],
            Columns => Max_Grid_Columns);
      begin
         Assert_True (Kids (2).Y >= Kids (1).Y + Kids (1).Height - Eps
                      and then abs (Kids (2).Width - 300.0) < Eps,
                      "a huge column span is cut to the grid and goes below the huge row span");
         Assert_True (Kids (3).Y > Kids (2).Y,
                      "and the next item after it, the cursor never going back");
      end;

      --  Row-only items in rows met in any order each continue their row.
      declare
         Kids : constant Rectangle_Array := Placed
           ([Item (Row => 2), Item (Row => 1), Item (Row => 2), Item (Row => 1), Item (Row => 2)]);
      begin
         Expect (Kids, 3, 2, 2, "a row-only item follows the last one placed in its row");
         Expect (Kids, 4, 2, 1, "in each row");
         Expect (Kids, 5, 3, 2, "to the row's end");
      end;
   end Test_Grid_Auto_Placement;

   --  The solvers lay out millions of children without the stack growing
   --  with them, so this test passes under a 1 MiB stack as well.
   procedure Test_Huge_Child_Counts is
      Count : constant := 2_000_000;
   begin
      declare
         Kids : constant Flex_Child_Info_Access :=
           new Flex_Child_Info_Array'(1 .. Count =>
                                        (Flex_Basis => 10.0, Content_Main => 10.0,
                                         Content_Cross => 10.0, others => <>));
         Ctx : constant Flex_Layout_Context :=
           (Container       => (0.0, 0.0, 1000.0, 0.0),
            Direction       => Row,
            Wrap            => Wrap,
            Justify_Content => Flex_Start,
            Align_Items     => Flex_Start,
            Align_Content   => Flex_Start,
            Main_Gap        => 0.0,
            Cross_Gap       => 0.0,
         Inline_Direction => Dir_LTR);
      begin
         Compute_Flex_Layout (Ctx, Kids.all);
         Assert_Close (Kids (Count).Computed_Pos_Main, 990.0, "the last of 2M flex items ends its line");
         Assert_Close (Kids (Count).Computed_Pos_Cross, 10.0 * Pixel_Type (Count / 100 - 1),
                       "on the last of the lines");
      end;
      declare
         Style  : constant Resolved_Style := (Grid_Columns => 2, others => <>);
         G      : Grid_Frame (Count);
         Height : Pixel_Type;

         function In_Px (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type is
           (Length_To_Px (L, Of_Size));
      begin
         Start_Grid (G, Style);
         for I in 1 .. Count loop
            Put_On_Lines (G, I, Style);
         end loop;
         Place_Items (G, Style);
         Size_Columns (G, Style, (Definite, 200.0), In_Px'Access);
         for I in 1 .. Count loop
            Set_Need (G, Row_Axis, I,
                      Least       => 0.0,
                      Most        => Pixel_Type'Last,
                      Min_Content => 10.0,
                      Max_Content => 10.0,
                      Margins     => 0.0,
                      Definite    => True,
                      Automatic   => False);
         end loop;
         Size_Rows (G, Style, (Kind => Max_Content_Constraint, others => <>), In_Px'Access, Height);
         Find_Cells (G, Style, (0.0, 0.0, 200.0, Height));
         Assert_Close (G.Cells_H.Data (Count).X, 100.0,
                       "the last of 2M grid items takes the second column");
         Assert_Close (G.Cells_H.Data (Count).Y, 10.0 * Pixel_Type (Count / 2 - 1), "of the last row");
      end;
   end Test_Huge_Child_Counts;

   --  Grids of boxes in a block 300 wide, a box after each one; the
   --  expected boxes are Chromium's.
   procedure Test_Widget_Grids is
      subtype Edges is Adi.Layout_Util.Pixel_Array (1 .. 4);
      type Edges_Array is array (Positive range <>) of Edges;
      Root, Grid, After : Widget_Handle;
      Items : array (1 .. 5) of Widget_Handle;
      Last  : Natural := 0;

      function Styled (CSS : String) return Widget_Handle is
         Sheet : Adi.CSS_Parser.Stylesheet;
         Ok    : Boolean;
      begin
         return H : constant Widget_Handle := +Adi.Widget.Box.Create_Handle do
            Sheet.Load_String (".x {" & CSS & "}", Ok);
            Assert_True (Ok, "a sheet: " & CSS);
            Set_Part_Styles (H, Sheet.Styles_For_Class ("x"));
            Sheet.Destroy;
         end return;
      end Styled;

      procedure Start (CSS : String; Root_CSS : String := "display: block;") is
      begin
         Root := Styled (Root_CSS);
         Grid := Styled ("display: grid;" & CSS);
         After := Styled ("height: 10px;");
         Add_Child (Root, Grid);
         Add_Child (Root, After);
         Last := 0;
      end Start;

      --  An item of Style holding Count boxes of W by H, wrapping.
      procedure Add
        (CSS : String := ""; Count : Positive := 1; W : Positive := 10; H : Positive := 10)
      is
         Item : constant Widget_Handle := Styled
           ("display: flex; flex-wrap: wrap; align-items: flex-start;"
            & "align-content: flex-start;" & CSS);
      begin
         Add_Child (Grid, Item);
         Last := Last + 1;
         Items (Last) := Item;
         for K in 1 .. Count loop
            Add_Child
              (Item, Styled ("flex: none; width:" & W'Image & "px; height:" & H'Image & "px;"));
         end loop;
      end Add;

      --  The grid is Height high, and its items stand at Boxes.
      procedure Expect (Height : Pixel_Type; Boxes : Edges_Array; What : String) is
      begin
         Set_Geometry (Root, (0.0, 0.0, 300.0, 1000.0));
         Layout_Tree (Root);
         Assert_Close (Get_Geometry (Grid).Height, Height, What & ": the grid's height");
         Assert_Close (Get_Geometry (After).Y, Height, What & ": what follows starts below it");
         for K in Boxes'Range loop
            declare
               G : constant Rectangle := Get_Geometry (Items (K));
            begin
               Assert_True
                 ((for all E in Edges'Range =>
                     abs (Edges'[G.X, G.Y, G.Width, G.Height] (E) - Boxes (K) (E)) <= 0.01),
                  What & ": item" & K'Image & G'Image);
            end;
         end loop;
         Destroy (Root);
      end Expect;
   begin
      Start ("grid-template-columns: repeat(4, 1fr); gap: 10px 0px;");
      Add ("grid-column: 1 / span 2;");
      Add ("grid-column: 3; grid-row: 1 / span 2;");
      Add;
      Add;
      Add ("grid-column: span 3;");
      Expect (50.0,
              [[0.0, 0.0, 150.0, 10.0], [150.0, 0.0, 75.0, 30.0], [225.0, 0.0, 75.0, 10.0],
               [0.0, 20.0, 75.0, 10.0], [0.0, 40.0, 225.0, 10.0]],
              "columns and spans");

      Start ("grid-template-columns: 1fr 1fr;");
      Add;
      Add (H => 40);
      Add;
      Add;
      Expect (50.0,
              [[0.0, 0.0, 150.0, 40.0], [150.0, 0.0, 150.0, 40.0],
               [0.0, 40.0, 150.0, 10.0], [150.0, 40.0, 150.0, 10.0]],
              "each row as tall as its own items");

      Start ("grid-template-columns: min-content 1fr;");
      Add (Count => 2, W => 50);
      Add (Count => 3, W => 100);
      Expect (20.0, [[0.0, 0.0, 50.0, 20.0], [50.0, 0.0, 250.0, 20.0]],
              "items wrapped at their columns' widths");

      Start ("padding: 8px; gap: 6px;"
             & "grid-template-columns: minmax(60px, 160px) minmax(200px, 1fr);");
      Add;
      Add;
      Expect (26.0, [[8.0, 8.0, 78.0, 10.0], [92.0, 8.0, 200.0, 10.0]],
              "a column gives way to the other's least");

      Start ("height: 300px; grid-template-rows: 50px 1fr 25%;");
      Add;
      Add;
      Add;
      Expect (300.0,
              [[0.0, 0.0, 300.0, 50.0], [0.0, 50.0, 300.0, 175.0], [0.0, 225.0, 300.0, 75.0]],
              "rows of their own sizes");

      Start ("grid-template-columns: repeat(3, 50px); grid-auto-columns: 40px;"
             & "grid-auto-rows: 20px;");
      Add ("grid-column: 4;");
      Add;
      Expect (40.0, [[150.0, 0.0, 40.0, 20.0], [0.0, 20.0, 50.0, 20.0]], "implicit tracks");

      Start ("grid-auto-flow: column; grid-template-rows: 20px 20px; grid-auto-columns: 1fr;");
      Add;
      Add;
      Add;
      Expect (40.0,
              [[0.0, 0.0, 150.0, 20.0], [0.0, 20.0, 150.0, 20.0], [150.0, 0.0, 150.0, 20.0]],
              "items flowing down");

      Start ("grid-template-columns: repeat(auto-fill, minmax(90px, 1fr));");
      Add;
      Expect (10.0, [1 => [0.0, 0.0, 100.0, 10.0]], "auto-fill keeps its empty columns");

      Start ("grid-template-columns: repeat(auto-fit, minmax(90px, 1fr));");
      Add;
      Add;
      Expect (10.0, [[0.0, 0.0, 150.0, 10.0], [150.0, 0.0, 150.0, 10.0]],
              "auto-fit drops them");

      Start ("grid-template-columns: 100px 100px 100px; grid-template-rows: 60px;"
             & "justify-items: center; align-items: end;");
      Add (W => 20);
      Add ("justify-self: end; align-self: center;", W => 20);
      Add ("margin: 0px auto 6px 5px;", W => 20);
      Expect (60.0,
              [[40.0, 50.0, 20.0, 10.0], [180.0, 25.0, 20.0, 10.0], [205.0, 44.0, 20.0, 10.0]],
              "alignment and margins");

      --  In flex containers, which give the grid a height of their own.
      Start ("grid-auto-rows: 60%; flex: 1;", "display: flex; height: 100px;");
      Add;
      Add;
      Set_Geometry (Root, (0.0, 0.0, 300.0, 100.0));
      Layout_Tree (Root);
      Assert_Close (Get_Geometry (Grid).Height, 100.0, "a stretched grid keeps its height");
      Assert_Close (Get_Geometry (Items (2)).Y, 60.0, "its percentage rows are of that");
      Destroy (Root);

      Start ("max-height: 60px;", "display: flex; flex-direction: column;");
      Add (H => 50);
      Add (H => 60);
      Expect (60.0, [[0.0, 0.0, 300.0, 50.0], [0.0, 50.0, 300.0, 60.0]],
              "rows past a max-height");

      Start ("grid-template-columns: repeat(auto-fill, minmax(90px, 1fr));");
      Add ("grid-column: span 2;");
      Add;
      Add;
      Assert_Close (Get_Content_Min_Size (Grid).Height, 10.0,
                    "a minimum height is with all the columns the items reach");
      Destroy (Root);
   end Test_Widget_Grids;

begin
   Test_Support.Start_Suite ("layout_flex_grid_test");

   Test_Widget_Grids;
   Test_Grid_Auto_Placement;
   Test_Huge_Child_Counts;

   Test_Grid_Reports_Column_Widths;

   Test_Automatic_Minimum;
   Test_Make_Flex_Child_Info;
   Test_Make_Contexts;

   Test_Flex_Grow_Resize;
   Test_Flex_Shrink_Min;
   Test_Flex_Shrink_Redistributes_Past_Frozen_Items;
   Test_Flex_Grow_Redistributes_Past_Maxed_Items;
   Test_Cross_Axis_Stretch_Respects_Declared_Size;
   Test_Row_Stretch_Respects_Declared_Height;
   Test_Percentage_Cross_Size_Resolves_Against_The_Line;
   Test_Percentage_Main_Size_Resolves_Against_The_Container;
   Test_Measure_At_Width_Reports_The_Assigned_Width;
   Test_Definite_Zero_Basis;
   Test_Flex_Margins;
   Test_Grid_Auto_And_Span;
   Test_Grid_Resize_And_Overflow_Policy;
   Test_Grid_Track_Sizing;
   Test_Size_Tracks;
   Test_Flex_RTL;
   Test_Grid_RTL;
   Test_Contexts_Carry_Direction;

   --  Position layout tests
   Test_Relative_Subtree;
   Test_Grid_Areas;
   Test_Grid_Written_Tracks;
   Test_Grid_Line_Names;
   Test_Relative_Offset_Px;
   Test_Absolute_Basic;
   Test_Absolute_Dual_Inset_Sizing;
   Test_Absolute_Right_Bottom_Anchor;
   Test_Absolute_Zero_Inset_Explicit;

   Test_Support.Finish;
end Layout_Flex_Grid_Test;
