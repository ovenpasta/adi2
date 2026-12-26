--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Calc;
with Adi.Grid_Placement;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Flex; use Adi.Widget.Html_View.Layout_Flex;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Work;
with Adi.Widget.Html_View.Layout_Positioned; use Adi.Widget.Html_View.Layout_Positioned;

package body Adi.Widget.Html_View.Layout_Grid is

   --  A grid item's percentage sizes are of its cell, which the
   --  tracks are still being sized from: none, until it has one.
   function Is_Pct (S : Size_Value) return Boolean is
     (S.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (S.Size));

   function Before_Cell (S : Size_Value; Declared : Pixel_Type) return Pixel_Type is
     (if Is_Pct (S) then Pixel_Type'Last else Declared);

   --  The least border-box width of It, of a cell Cell wide: its
   --  min-width, a content keyword its content's.
   function Least_Width (C : Layout_Context; It : Item_Measure; Cell : Pixel_Type)
     return Pixel_Type is
     (Pixel_Type'Max
        (It.Least_W,
         (case It.Style.Min_Width.Kind is
             when Fixed | Auto              =>
               Minimum_Px (C, It.Style.Min_Width, Cell, It.Style, Across (It.Insets)),
             when Min_Content | Fit_Content => It.Min_C,
             when Max_Content               => It.Max_C)));

   --  Where the items go, within the view's limits.
   procedure Place_On_Lines
     (G : in out Grid_State; Items : Item_Measure_Array; Style : Resolved_Style)
     with No_Inline;

   --  The columns from what the items need across.
   procedure Size_Columns
     (C     : in out Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
     with No_Inline;

   --  The rows from the heights the items have at their widths, and the
   --  grid's own height where they decide it.
   procedure Size_Rows
     (C     : in out Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
     with No_Inline;

   --  One axis of Style's grid: its tracks, List's and those past them,
   --  over the items' Needs. Covered: how many tracks these cover in all.
   procedure Size_Axis
     (C       : in out Layout_Context;
      Style   : Resolved_Style;
      List    : Grid_Track_List;
      Counted : Natural;
      Needs   : Track_Item_Array;
      Gap     : Pixel_Type;
      Space   : Track_Space;
      Stretch : Boolean;
      Covered : Natural;
      Sizes   : Heap_Pixels.Array_Access)
     with No_Inline;

   --  Each item's cell, from the tracks; Y and Height once there are
   --  rows.
   procedure Find_Cells (G : in out Grid_State)
     with No_Inline;

   --  Item I's border-box width in its cell.
   procedure Size_Grid_Box
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive)
     with No_Inline;

   --  Each item's box in its cell.
   procedure Place_Grid_Boxes
     (C : Layout_Context; G : in out Grid_State; Items : Item_Measure_Array)
     with No_Inline;

   procedure Place_On_Lines
     (G : in out Grid_State; Items : Item_Measure_Array; Style : Resolved_Style)
   is
      Kids : Grid_Child_Info_Array renames G.Kids_H.Data.all;
      Rows : Natural;
      --  The row spans the grid's items take so far.
      Row_Spans : Natural := 0;
   begin
      G.Ctx := Make_Explicit_Grid (Style);
      G.Ctx.Columns := Natural'Min (G.Ctx.Columns, Max_Grid_Columns);
      G.Ctx.Explicit_Rows := Natural'Min (G.Ctx.Explicit_Rows, Max_Grid_Row_Line);
      for I in Items'Range loop
         Kids (I) := Make_Grid_Child_Info (G.Ctx, Items (I).Style, (0.0, 0.0), (0.0, 0.0));
         Kids (I).Grid_Row := Natural'Min (Kids (I).Grid_Row, Max_Grid_Row_Line);
         Kids (I).Grid_Row_Span := Natural'Min (Kids (I).Grid_Row_Span, Max_Grid_Row_Line);
         --  The rows past its first an item spans are charged to the
         --  grid's budget; past it, the item spans one.
         if Natural'Max (1, Kids (I).Grid_Row_Span) - 1 > Max_Grid_Row_Spans - Row_Spans then
            Kids (I).Grid_Row_Span := 1;
         end if;
         Row_Spans := Row_Spans + (Natural'Max (1, Kids (I).Grid_Row_Span) - 1);
      end loop;
      Adi.Grid_Placement.Place
        (Columns       => G.Ctx.Columns,
         Explicit_Rows => G.Ctx.Explicit_Rows,
         Children      => Kids,
         Row_Start     => G.Row_H.Data.all,
         Col_Start     => G.Col_H.Data.all,
         Row_Span      => G.Row_Span_H.Data.all,
         Col_Span      => G.Col_Span_H.Data.all,
         Rows          => Rows);
      G.Cols := new Layout_Util.Pixel_Array'(1 .. G.Ctx.Columns => 0.0);
      G.Rows := new Layout_Util.Pixel_Array'(1 .. Rows => 0.0);
      for I in Items'Range loop
         G.Col_Cover := G.Col_Cover + G.Col_Span_H.Data (I);
         G.Row_Cover := G.Row_Cover + G.Row_Span_H.Data (I);
      end loop;
   end Place_On_Lines;

   procedure Size_Axis
     (C       : in out Layout_Context;
      Style   : Resolved_Style;
      List    : Grid_Track_List;
      Counted : Natural;
      Needs   : Track_Item_Array;
      Gap     : Pixel_Type;
      Space   : Track_Space;
      Stretch : Boolean;
      Covered : Natural;
      Sizes   : Heap_Pixels.Array_Access)
   is
      Tracks_H : Heap_Tracks.Holder (1, Sizes'Last);
      Tracks   : Sizing_Track_Array renames Tracks_H.Data.all;
      Font_Px  : constant Pixel_Type := Local_Font_Size_Px (C, Style);

      --  Whether L has a size: a percentage of no definite one is auto
      --  (CSS Grid 7.2.1).
      function Sized (L : Length_Value) return Boolean is
        (Space.Kind = Definite or else not Adi.CSS_Calc.Has_Percent (L));
      function To_Px (L : Length_Value) return Pixel_Type is
        (Pixel_Type'Max
           (0.0,
            Local_Length_To_Px
              (C, L, (if Space.Kind = Definite then Space.Size else 0.0), Font_Px)));

      function Maximum (M : Track_Max) return Sizing_Max is
        (case M.Kind is
            when By_Length      =>
              (if Sized (M.Length) then (By_Length, To_Px (M.Length)) else (Kind => By_Auto)),
            when By_Auto        => (Kind => By_Auto),
            when By_Min_Content => (Kind => By_Min_Content),
            when By_Max_Content => (Kind => By_Max_Content),
            when By_Flex        => (By_Flex, M.Factor));

      function Minimum (M : Track_Min) return Sizing_Min is
        (case M.Kind is
            when By_Length      =>
              (if Sized (M.Length) then (By_Length, To_Px (M.Length)) else (Kind => By_Auto)),
            when By_Auto        => (Kind => By_Auto),
            when By_Min_Content => (Kind => By_Min_Content),
            when By_Max_Content => (Kind => By_Max_Content));

      function To_Sizing (T : Grid_Track) return Sizing_Track is
        (case T.Form is
            when Track_Minmax      => (Minimum (T.Min), Maximum (T.Max), others => <>),
            when Track_Fit_Content =>
              ((Kind => By_Auto), (Kind => By_Max_Content),
               (if Sized (T.Limit) then To_Px (T.Limit) else Pixel_Type'Last)));
   begin
      Add_Work (C, 1 + (Sizes'Length + Covered) / Work.Tracks_Per_Unit);
      for T in 1 .. Natural'Min (List.Count, Tracks'Last) loop
         Tracks (T) := To_Sizing (List.Tracks (T));
      end loop;
      --  Tracks a template counts and has no sizes for share the space.
      for T in 1 .. Natural'Min (Counted, Tracks'Last) loop
         Tracks (T) := ((Kind => By_Auto), (By_Flex, 1.0), others => <>);
      end loop;
      Size_Tracks (Tracks, Needs, Gap, Space, Stretch, Sizes.all);
   end Size_Axis;

   procedure Size_Columns
     (C     : in out Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
   is
      Pct_Base : constant Pixel_Type := (if C.Flow.Sizing = Normal_Sizing then G.Avail else 0.0);
      List     : constant Grid_Track_List := Grid_Column_Tracks (Style);

      function Needs_Of (It : Item_Measure; First, Span : Positive) return Track_Item is
         S      : Resolved_Style renames It.Style;
         Edge_W : constant Pixel_Type := Across (It.Insets);
         Decl_W : constant Pixel_Type := Before_Cell (S.Width, It.Decl_W);
         Max_W  : constant Pixel_Type :=
           Before_Cell (S.Max_Width, Box_Px (C, S.Max_Width, Pct_Base, S, Edge_W));
         Least  : constant Pixel_Type :=
           (if Is_Pct (S.Min_Width) then Pixel_Type'Max (It.Least_W, Edge_W)
            else Least_Width (C, It, 0.0));

         function Outer (W : Pixel_Type) return Pixel_Type is
           (Pixel_Type'Max
              (0.0, Pixel_Type'Max (Least, Pixel_Type'Min (Max_W, W)) + Across (It.Margin)));

         --  Measured by its declared width, a replaced item is that
         --  already.
         Min_C  : constant Pixel_Type :=
           Outer ((if Decl_W = Pixel_Type'Last or else It.Replaced then It.Min_C else Decl_W));
         Max_C  : constant Pixel_Type :=
           Outer ((if Decl_W = Pixel_Type'Last or else It.Replaced then It.Max_C else Decl_W));
         --  A width that is not auto gives its min-content contribution
         --  as its least (12.5).
         Set    : constant Boolean :=
           Decl_W /= Pixel_Type'Last or else S.Width.Kind not in Auto | Fixed;
      begin
         return
           (First, Span,
            Least       => (if Set then Min_C else Outer (Least)),
            Automatic   =>
              (if Set or else (S.Min_Width.Kind = Auto and then not Is_Scroll_Container (S.Overflow_X))
               then Min_C else 0.0),
            Min_Content => Min_C,
            Max_Content => Max_C);
      end Needs_Of;
   begin
      G.Col_Gap := Gap_Px (C, Style.Gap, False, Pct_Base, Style);
      for I in Items'Range loop
         G.Needs_H.Data (I) := Needs_Of (Items (I), G.Col_H.Data (I), G.Col_Span_H.Data (I));
      end loop;
      Size_Axis
        (C, Style, List,
         Counted => (if List.Count = 0 then Natural (Style.Grid_Columns) else 0),
         Needs   => G.Needs_H.Data.all,
         Gap     => G.Col_Gap,
         Space   =>
           (case C.Flow.Sizing is
               when Normal_Sizing      => (Definite, G.Avail),
               when Min_Content_Sizing => (Kind => Min_Content_Constraint, others => <>),
               when Max_Content_Sizing => (Kind => Max_Content_Constraint, others => <>)),
         Stretch => Style.Justify_Content in Normal | Stretch,
         Covered => G.Col_Cover,
         Sizes   => G.Cols);
   end Size_Columns;

   procedure Size_Rows
     (C     : in out Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
   is
      List : constant Grid_Track_List := Grid_Row_Tracks (Style);

      procedure Size (Space : Track_Space) is
      begin
         G.Row_Gap :=
           Gap_Px (C, Style.Gap, True, (if Space.Kind = Definite then Space.Size else 0.0), Style);
         Size_Axis
           (C, Style, List,
            --  A row counted has no size of its own.
            Counted => 0,
            Needs   => G.Needs_H.Data.all,
            Gap     => G.Row_Gap,
            Space   => Space,
            Stretch => Style.Align_Content in Normal | Stretch,
            Covered => G.Row_Cover,
            Sizes   => G.Rows);
      end Size;

      function Needs_Of (It : Item_Measure; H : Pixel_Type; First, Span : Positive)
        return Track_Item
      is
         S     : Resolved_Style renames It.Style;
         Outer : constant Pixel_Type := Pixel_Type'Max (0.0, H + Down (It.Margin));
      begin
         return
           (First, Span,
            Least       =>
              (if It.Decl_H /= Pixel_Type'Last then Outer
               else Pixel_Type'Max
                      (0.0,
                       Minimum_Px (C, S.Min_Height, 0.0, S, Down (It.Insets))
                       + Down (It.Margin))),
            Automatic   =>
              (if S.Min_Height.Kind /= Fixed and then not Is_Scroll_Container (S.Overflow_Y)
               then Outer else 0.0),
            Min_Content => Outer,
            Max_Content => Outer);
      end Needs_Of;

      --  Whether a row or their gap is of the grid's height.
      function Of_Height return Boolean is
        (Adi.CSS_Calc.Has_Percent
           (case Style.Gap.Kind is
               when Gap_Uniform  => Style.Gap.All_Gap,
               when Gap_Separate => Style.Gap.Row_Gap)
         or else (for some T of List.Tracks (1 .. List.Count) =>
                    (case T.Form is
                        when Track_Minmax      =>
                          (T.Min.Kind = By_Length
                           and then Adi.CSS_Calc.Has_Percent (T.Min.Length))
                          or else (T.Max.Kind = By_Length
                                   and then Adi.CSS_Calc.Has_Percent (T.Max.Length)),
                        when Track_Fit_Content => Adi.CSS_Calc.Has_Percent (T.Limit))));
   begin
      for I in Items'Range loop
         G.Needs_H.Data (I) :=
           Needs_Of (Items (I), G.Box_H_H.Data (I), G.Row_H.Data (I), G.Row_Span_H.Data (I));
      end loop;
      if G.Height >= 0.0 then
         Size ((Definite, G.Height));
      else
         Size ((Max_Content_Constraint, Least => C.Block_Min_H, Most => C.Block_Max_H));
         G.Height := Tracks_Extent (G.Rows.all, G.Row_Gap);
         --  Percentages are of the height the rows came to without them
         --  (CSS Grid 7.2.1).
         if Of_Height then
            Size
              ((Definite,
                Pixel_Type'Max (C.Block_Min_H, Pixel_Type'Min (C.Block_Max_H, G.Height))));
         end if;
      end if;
   end Size_Rows;

   procedure Find_Cells (G : in out Grid_State) is
      Cells : Rectangle_Array renames G.Cells_H.Data.all;

      --  Where each track starts past the first, and past the last.
      procedure Start_Tracks
        (Sizes : Layout_Util.Pixel_Array; Gap : Pixel_Type; Starts : out Layout_Util.Pixel_Array)
      is
         At_Px : Pixel_Type := 0.0;
      begin
         for T in Sizes'Range loop
            Starts (T) := At_Px;
            At_Px := At_Px + Sizes (T) + Gap;
         end loop;
         Starts (Starts'Last) := At_Px;
      end Start_Tracks;

      Lefts_H : Heap_Pixels.Holder (1, G.Cols'Last + 1);
      Tops_H  : Heap_Pixels.Holder (1, G.Rows'Last + 1);
      Lefts   : Layout_Util.Pixel_Array renames Lefts_H.Data.all;
      Tops    : Layout_Util.Pixel_Array renames Tops_H.Data.all;
   begin
      Start_Tracks (G.Cols.all, G.Col_Gap, Lefts);
      Start_Tracks (G.Rows.all, G.Row_Gap, Tops);
      for I in Cells'Range loop
         declare
            Col : constant Positive := G.Col_H.Data (I);
            Row : constant Positive := G.Row_H.Data (I);
            X   : constant Pixel_Type := Lefts (Col);
            Y   : constant Pixel_Type := Tops (Row);
            W   : constant Pixel_Type :=
              Lefts (Col + G.Col_Span_H.Data (I)) - G.Col_Gap - X;
         begin
            Cells (I) :=
              --  In rtl column 1 is at the right.
              (X      => G.Left + (if G.Ctx.Inline_Direction = Dir_RTL
                                   then G.Avail - X - W else X),
               Y      => G.Top + Y,
               Width  => Pixel_Type'Max (0.0, W),
               Height =>
                 Pixel_Type'Max (0.0, Tops (Row + G.Row_Span_H.Data (I)) - G.Row_Gap - Y));
         end;
      end loop;
   end Find_Cells;

   procedure Size_Grid_Box
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive)
   is
      S      : Resolved_Style renames It.Style;
      Cell   : constant Pixel_Type := G.Cells_H.Data (I).Width;
      Edge_W : constant Pixel_Type := Across (It.Insets);
      Decl_W : constant Pixel_Type := Box_Px (C, S.Width, Cell, S, Edge_W);
   begin
      G.Box_W_H.Data (I) := Pixel_Type'Max
        (Least_Width (C, It, Cell),
         Pixel_Type'Min
           (Box_Px (C, S.Max_Width, Cell, S, Edge_W),
            (if Decl_W /= Pixel_Type'Last
             then Decl_W
             else Pixel_Type'Max (0.0, Cell - Across (It.Margin)))));
   end Size_Grid_Box;

   procedure Place_Grid_Boxes
     (C : Layout_Context; G : in out Grid_State; Items : Item_Measure_Array)
   is
      Box_W : Layout_Util.Pixel_Array renames G.Box_W_H.Data.all;
      Cells : Rectangle_Array renames G.Cells_H.Data.all;
   begin
      for I in Items'Range loop
         declare
            It     : Item_Measure renames Items (I);
            S      : Resolved_Style renames It.Style;
            M      : Edge_Pixels renames It.Margin;
            Cell   : constant Pixel_Type := Cells (I).Height;
            Edge_H : constant Pixel_Type := Down (It.Insets);
            Decl_H : constant Pixel_Type := Box_Px (C, S.Height, Cell, S, Edge_H);
         begin
            --  A percentage height is of the cell, known only now.
            if It.Replaced and then Is_Pct (S.Height) then
               Size_Replaced_Box
                 (C, S, It.Nat, Cells (I).Width, Cell, It.Insets,
                  Cells (I).Width - Across (M), Box_W (I), G.Box_H_H.Data (I));
            end if;
            G.Boxes_H.Data (I) :=
              --  At its cell's start: the right in rtl.
              (X      =>
                 (if G.Ctx.Inline_Direction = Dir_RTL
                  then Cells (I).X + Cells (I).Width - M.Right - Box_W (I)
                  else Cells (I).X + M.Left),
               Y      => Cells (I).Y + M.Top,
               Width  => Box_W (I),
               Height =>
                 (if It.Replaced then G.Box_H_H.Data (I)
                  else Pixel_Type'Max
                         (Minimum_Px (C, S.Min_Height, Cell, S, Edge_H),
                          Pixel_Type'Min
                            (Box_Px (C, S.Max_Height, Cell, S, Edge_H),
                             (if Decl_H /= Pixel_Type'Last then Decl_H
                              else Pixel_Type'Max (0.0, Cell - Down (M)))))));
         end;
      end loop;
   end Place_Grid_Boxes;

   procedure Layout_Grid_Container
     (C       : in out Layout_Context;
      Parent  : Node;
      Style   : Resolved_Style;
      Link    : String)
   is
      Flow : Flow_State renames C.Flow;
      Item_Style_For : Natural renames C.Item_Style_For;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Avail    : constant Pixel_Type := Block_Width (C);
      Pct_Base : constant Pixel_Type :=
        (if Flow.Sizing = Normal_Sizing then Avail else 0.0);
      Sources : constant Item_Source_Vectors.Vector :=
        Item_Sources (C, Parent, Style);
      Count   : constant Natural := Natural (Sources.Length);

      Fixed_H : constant Pixel_Type := Fixed_Content_Height (C);
      Outer_Def_H : constant Pixel_Type := C.Block_Def_H;
      G       : Grid_State_Access;

      --  Item I's border-box height at its width, before its cell has one.
      function Height_Of (Items : Item_Measure_Array; I : Positive) return Pixel_Type is
         It   : Item_Measure renames Items (I);
         S    : Resolved_Style renames It.Style;
         Cell : constant Pixel_Type := G.Cells_H.Data (I).Width;
         Edge_H : constant Pixel_Type := Down (It.Insets);
         H    : Pixel_Type;
      begin
         --  A replaced item is its own size, at its cell's start: normal
         --  alignment does not stretch it (CSS Grid 6.2, 11.3).
         if It.Replaced then
            Size_Replaced_Box
              (C, S, It.Nat, Cell, -1.0, It.Insets, Cell - Across (It.Margin),
               G.Box_W_H.Data (I), H);
            return H;
         end if;
         Size_Grid_Box (C, G.all, It, I);
         if It.Decl_H /= Pixel_Type'Last then
            H := It.Decl_H;
         else
            Know_Item (C, Sources.Element (I), S);
            H := Height_At (C, Parent, Sources.Element (I), Style, It.Flow_Margin,
                            Pct_Base, G.Box_W_H.Data (I));
            Item_Style_For := 0;
         end if;
         return Pixel_Type'Max
           (Minimum_Px (C, S.Min_Height, 0.0, S, Edge_H),
            Pixel_Type'Min (Box_Px (C, S.Max_Height, 0.0, S, Edge_H), H));
      end Height_Of;
   begin
      Enqueue_Sourced_Absolutes (C, Parent, Style, Link);
      Flush_Pending_Margin (C);
      Place_Markers_At_Top (C);

      G := new Grid_State (Count);
      G.Left := Flow.Block_Left;
      G.Avail := Avail;
      G.Top := Y;
      G.Height := (if Fixed_H = Pixel_Type'Last then -1.0 else Fixed_H);
      --  No cell has a height until its rows do (CSS Grid 6.2): an item's
      --  percentage height is none meanwhile.
      C.Block_Def_H := -1.0;

      declare
         Items : constant Item_Measure_Array :=
           Measure_Items (C, Parent, Style, Sources, Pct_Base, -1.0, Grid => True);
      begin
         Place_On_Lines (G.all, Items, Style);
         Size_Columns (C, G.all, Items, Style);

         if Flow.Sizing /= Normal_Sizing then
            Flow.Extent :=
              Pixel_Type'Max
                (Flow.Extent,
                 G.Left + Tracks_Extent (G.Cols.all, G.Col_Gap) + Flow.Right_Inset);
            Y := G.Top + Pixel_Type'Max (0.0, G.Height);
            C.Block_Def_H := Outer_Def_H;
            Release (G);
            return;
         end if;

         Find_Cells (G.all);
         for I in Items'Range loop
            G.Box_H_H.Data (I) := Height_Of (Items, I);
         end loop;
         Size_Rows (C, G.all, Items, Style);
         Find_Cells (G.all);
         Place_Grid_Boxes (C, G.all, Items);
         Place_Items
           (C, Parent, Style, Link, Sources, Items, G.Boxes_H.Data.all, Pct_Base,
            Rows => G.Cells_H.Data);

         Y := G.Top + G.Height;
         C.Block_Def_H := Outer_Def_H;
         Release (G);
      end;

      X := Line_Start (C);
      Pending_Space := False;
      Set_Pending (C, 0.0);
   exception
      when others =>
         Release (G);
         raise;
   end Layout_Grid_Container;

end Adi.Widget.Html_View.Layout_Grid;
