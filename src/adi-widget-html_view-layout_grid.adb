--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Calc;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Flex; use Adi.Widget.Html_View.Layout_Flex;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Layout_Positioned; use Adi.Widget.Html_View.Layout_Positioned;

package body Adi.Widget.Html_View.Layout_Grid is

   --  A grid item's percentage sizes are of its cell, which the
   --  tracks are still being sized from: none, until it has one.
   function Is_Pct (S : Size_Value) return Boolean;

   function Before_Cell (S : Size_Value; Declared : Pixel_Type)
     return Pixel_Type;

   --  A grid's tracks and its items' places on them, from what its
   --  items need across.
   procedure Size_Grid
     (C     : Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
     with No_Inline;

   --  Measured, each column holds its own content; flexible
   --  columns then grow to one shared fraction, as wide as the
   --  widest of them needs per fr, which is what they get when
   --  the container is laid out at the width reported here.
   procedure Measure_Grid_Extent (C : in out Layout_Context; G : Grid_State)
     with No_Inline;

   --  Item I's border-box width in its cell.
   procedure Size_Grid_Box
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive)
     with No_Inline;

   --  The rows from the heights its items need, and each item's box.
   procedure Place_Grid_Boxes
     (C : Layout_Context; G : in out Grid_State; Items : Item_Measure_Array)
     with No_Inline;

   function Is_Pct (S : Size_Value) return Boolean is
     (S.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (S.Size));

   function Before_Cell (S : Size_Value; Declared : Pixel_Type)
     return Pixel_Type is
     (if Is_Pct (S) then Pixel_Type'Last else Declared);

   procedure Size_Grid
     (C     : Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
   is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Flow : Flow_State renames C.Flow;
      Count    : constant Positive := G.Count;
      Avail    : constant Pixel_Type := G.Avail;
      Pct_Base : constant Pixel_Type := G.Pct_Base;
      Of_H     : constant Pixel_Type := G.Of_H;
      Kids     : Grid_Child_Info_Array renames G.Kids_H.Data.all;
      --  Its columns and declared rows within the view's limits.
      function Bounded (C : Grid_Layout_Context) return Grid_Layout_Context is
        ((C with delta Columns       => Natural'Min (C.Columns, Max_Grid_Columns),
                       Explicit_Rows => Natural'Min (C.Explicit_Rows, Max_Grid_Row_Line)));
      Row_Spans : Natural := 0;
   begin
      G.Ctx := Bounded (Make_Grid_Context (Style, (G.Left, G.Top, Pct_Base, Of_H)));
      G.Cols := new Layout_Util.Pixel_Array (1 .. Natural'Max (1, G.Ctx.Columns));
      G.Bottom_Edge := G.Top;
      declare
         Ctx  : Grid_Layout_Context renames G.Ctx;
         Cols : Layout_Util.Pixel_Array renames G.Cols.all;
      begin
         Ctx.Column_Gap := Gap_Px (C, Style.Gap, False, Pct_Base, Style);
         Ctx.Row_Gap    := Gap_Px (C, Style.Gap, True, Of_H, Style);
         --  Rows fit their content. Columns take their items' content
         --  widths only while the container is being measured; laid out
         --  for real, they share the width and content wraps.
         Ctx.Use_Preferred_Floor_X := Flow.Sizing /= Normal_Sizing;
         Ctx.Use_Preferred_Floor_Y := True;
         Ctx.Flex_Holds_Items := Flow.Sizing = Max_Content_Sizing;
         --  Track lengths at the view's scale: px scaled as every other
         --  length is, em and rem of the view's own fonts, which are
         --  scaled already and so become renderer pixels.
         for T in 1 .. Ctx.Column_Tracks.Count loop
            declare
               Track : Grid_Track_Spec renames Ctx.Column_Tracks.Tracks (T);
               Scale : constant Float := Float (Pixel_Type'Max (0.01, Self.Content_Scale));
            begin
               case Track.Kind is
                  when Track_Px | Track_Fit_Px =>
                     Track.Value := Track.Value * Scale;
                  when Track_Em =>
                     Track := (Track with delta Kind => Track_Pix,
                               Value => Track.Value * Float (Local_Font_Size_Px (C, Style)));
                  when Track_Fit_Em =>
                     Track := (Track with delta Kind => Track_Fit_Pix,
                               Value => Track.Value * Float (Local_Font_Size_Px (C, Style)));
                  when Track_Rem =>
                     Track := (Track with delta Kind => Track_Pix,
                               Value => Track.Value * Float (Root_Font_Px));
                  when Track_Fit_Rem =>
                     Track := (Track with delta Kind => Track_Fit_Pix,
                               Value => Track.Value * Float (Root_Font_Px));
                  when Track_Auto | Track_Fr | Track_Pix | Track_Fit_Pix
                     | Track_Min_Content =>
                     null;
               end case;
               --  Its minimum alike.
               case Track.Min_Kind is
                  when Min_Px =>
                     Track.Min_Value := Track.Min_Value * Scale;
                  when Min_Em =>
                     Track.Min_Kind := Min_Pix;
                     Track.Min_Value := Track.Min_Value * Float (Local_Font_Size_Px (C, Style));
                  when Min_Rem =>
                     Track.Min_Kind := Min_Pix;
                     Track.Min_Value := Track.Min_Value * Float (Root_Font_Px);
                  when Min_Auto | Min_Pix | Min_Min_Content | Min_Max_Content =>
                     null;
               end case;
            end;
         end loop;

         --  The row spans the grid's items take so far.
         Row_Spans := 0;
         for I in 1 .. Count loop
            declare
               It     : Item_Measure renames Items (I);
               S      : Resolved_Style renames It.Style;
               Edge_W : constant Pixel_Type := Across (It.Insets);
               Decl_W : constant Pixel_Type := Before_Cell (S.Width, It.Decl_W);
               Max_W  : constant Pixel_Type :=
                 Pixel_Type'Max
                   (It.Least_W,
                    Before_Cell (S.Max_Width, Box_Px (C, S.Max_Width, Pct_Base, S, Edge_W)));
               Min_W  : constant Pixel_Type :=
                 Pixel_Type'Max
                   (It.Least_W,
                    Pixel_Type'Min
                      (Max_W,
                       Automatic_Minimum
                         (Minimum_Declared => S.Min_Width.Kind = Fixed
                                              and then not Is_Pct (S.Min_Width),
                          Declared_Size    => Decl_W,
                          Overflow         => S.Overflow_X,
                          Demand           => Minimum_Px (C, S.Min_Width, 0.0, S, Edge_W),
                          Content_Min      => It.Min_C)));
               Pref_W : constant Pixel_Type :=
                 Pixel_Type'Max
                   (Min_W,
                    Pixel_Type'Min
                      (Max_W,
                       (if Decl_W /= Pixel_Type'Last then Decl_W
                        elsif Flow.Sizing = Min_Content_Sizing then Min_W
                        elsif Flow.Sizing = Max_Content_Sizing then It.Max_C
                        else Pixel_Type'Min
                               (It.Max_C,
                                Pixel_Type'Max (Min_W, Avail - Across (It.Margin))))));
               --  Measured for its max-content width, a flexible
               --  column holds its widest content.
               Floor_W : constant Pixel_Type :=
                 (if Flow.Sizing = Max_Content_Sizing then Pref_W else Min_W);
               --  Its min-content contribution: its width when that is
               --  definite, else its narrowest content, within its min-
               --  and max-width (CSS Sizing 3, 5.1).
               Content_W : constant Pixel_Type :=
                 Pixel_Type'Max
                   (Pixel_Type'Max (It.Least_W, Minimum_Px (C, S.Min_Width, 0.0, S, Edge_W)),
                    Pixel_Type'Min
                      (Max_W, (if Decl_W /= Pixel_Type'Last then Decl_W else It.Min_C)));
            begin
               Kids (I) := Make_Grid_Child_Info
                 (Ctx, S,
                  Preferred => (Pref_W + Across (It.Margin),
                                (if It.Decl_H /= Pixel_Type'Last
                                 then It.Decl_H + Down (It.Margin) else 0.0)),
                  Minimum   => (Floor_W + Across (It.Margin),
                                Minimum_Px (C, S.Min_Height, Of_H, S, Down (It.Insets))
                                + Down (It.Margin)));
               Kids (I).Min_Content_Width := Content_W + Across (It.Margin);
               Kids (I).Grid_Row := Natural'Min (Kids (I).Grid_Row, Max_Grid_Row_Line);
               Kids (I).Grid_Row_Span := Natural'Min (Kids (I).Grid_Row_Span, Max_Grid_Row_Line);
               --  The rows past its first an item spans are charged to
               --  the grid's budget; past it, the item spans one.
               if Natural'Max (1, Kids (I).Grid_Row_Span) - 1 > Max_Grid_Row_Spans - Row_Spans then
                  Kids (I).Grid_Row_Span := 1;
               end if;
               Row_Spans := Row_Spans + (Natural'Max (1, Kids (I).Grid_Row_Span) - 1);
            end;
         end loop;

         Compute_Grid_Layout (Ctx, Kids, Cols);
      end;
   end Size_Grid;

   procedure Measure_Grid_Extent (C : in out Layout_Context; G : Grid_State) is
      Flow : Flow_State renames C.Flow;
      Ctx      : Grid_Layout_Context renames G.Ctx;
      Cols     : Layout_Util.Pixel_Array renames G.Cols.all;
      Listed   : constant Boolean := Ctx.Column_Tracks.Count = Cols'Length;
      Fraction : Pixel_Type := 0.0;
      Wide     : Pixel_Type :=
        Ctx.Column_Gap * Pixel_Type (Cols'Length - 1);

      function Fr (C : Positive) return Pixel_Type is
        (if not Listed then 1.0
         elsif Ctx.Column_Tracks.Tracks (C).Kind = Track_Fr
         then Pixel_Type (Ctx.Column_Tracks.Tracks (C).Value)
         else 0.0);
   begin
      for C in Cols'Range loop
         if Fr (C) > 0.0 then
            Fraction := Pixel_Type'Max (Fraction, Cols (C) / Fr (C));
         end if;
      end loop;
      for C in Cols'Range loop
         Wide := Wide
           + (if Fr (C) > 0.0
              then Pixel_Type'Max (Cols (C), Fraction * Fr (C))
              else Cols (C));
      end loop;
      Flow.Extent :=
        Pixel_Type'Max (Flow.Extent, G.Left + Wide + Flow.Right_Inset);
   end Measure_Grid_Extent;

   procedure Size_Grid_Box
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive)
   is
      S      : Resolved_Style renames It.Style;
      Cell   : constant Pixel_Type := G.Kids_H.Data (I).Computed_Width;
      Edge_W : constant Pixel_Type := Across (It.Insets);
      Decl_W : constant Pixel_Type := Box_Px (C, S.Width, Cell, S, Edge_W);
   begin
      --  A replaced item is its own size, at its cell's start: normal
      --  alignment does not stretch it (CSS Grid 6.2, 11.3).
      if It.Replaced then
         Size_Replaced_Box
           (C, S, It.Nat, Cell, (if G.Of_H > 0.0 then G.Of_H else -1.0), It.Insets,
            Cell - Across (It.Margin), G.Box_W_H.Data (I), G.Box_H_H.Data (I));
         return;
      end if;
      G.Box_W_H.Data (I) := Pixel_Type'Max
        (Pixel_Type'Max (It.Least_W, Minimum_Px (C, S.Min_Width, Cell, S, Edge_W)),
         Pixel_Type'Min
           (Box_Px (C, S.Max_Width, Cell, S, Edge_W),
            (if Decl_W /= Pixel_Type'Last
             then Decl_W
             else Pixel_Type'Max (0.0, Cell - Across (It.Margin)))));
   end Size_Grid_Box;

   procedure Place_Grid_Boxes
     (C : Layout_Context; G : in out Grid_State; Items : Item_Measure_Array)
   is
      Kids  : Grid_Child_Info_Array renames G.Kids_H.Data.all;
      Box_W : Layout_Util.Pixel_Array renames G.Box_W_H.Data.all;
      Boxes : Rectangle_Array renames G.Boxes_H.Data.all;
      Of_H  : constant Pixel_Type := G.Of_H;
   begin
      Compute_Grid_Layout (G.Ctx, Kids);

      declare
         Cells : constant Rectangle_Array := Grid_To_Rectangles (Kids);
      begin
         for I in 1 .. G.Count loop
            declare
               It : Item_Measure renames Items (I);
               S  : Resolved_Style renames It.Style;
               M  : Edge_Pixels renames It.Margin;
            begin
               Boxes (I) :=
                 --  At its cell's start: the right in rtl.
                 (X      =>
                    (if G.Ctx.Inline_Direction = Dir_RTL
                     then Cells (I).X + Cells (I).Width - M.Right - Box_W (I)
                     else Cells (I).X + M.Left),
                  Y      => Cells (I).Y + M.Top,
                  Width  => Box_W (I),
                  Height =>
                    (if It.Replaced then G.Box_H_H.Data (I)
                     elsif It.Decl_H /= Pixel_Type'Last then It.Decl_H
                     else Pixel_Type'Max
                            (Minimum_Px (C, S.Min_Height, Of_H, S, Down (It.Insets)),
                             Pixel_Type'Min
                               (Box_Px (C, S.Max_Height, Of_H, S, Down (It.Insets)),
                                Pixel_Type'Max (0.0, Cells (I).Height - Down (M))))));
               G.Bottom_Edge := Pixel_Type'Max
                 (G.Bottom_Edge, Cells (I).Y + Cells (I).Height);
               G.Cells_H.Data (I) := Cells (I);
            end;
         end loop;
      end;
   end Place_Grid_Boxes;

   procedure Layout_Grid_Container
     (C       : in out Layout_Context;
      Parent  : Node;
      Style   : Resolved_Style;
      Link    : String)
   is
      Flow : Flow_State renames C.Flow;
      Item_Style_For : Natural renames C.Item_Style_For;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Left    : constant Pixel_Type := Block_Left;
      Avail   : constant Pixel_Type := Block_Width (C);
      Pct_Base : constant Pixel_Type :=
        (if Flow.Sizing = Normal_Sizing then Avail else 0.0);
      Sources : constant Item_Source_Vectors.Vector :=
        Item_Sources (C, Parent, Style);
      Count   : constant Natural := Natural (Sources.Length);

      Fixed_H : constant Pixel_Type := Fixed_Content_Height (C);
      Of_H : constant Pixel_Type :=
        (if Fixed_H = Pixel_Type'Last then 0.0 else Fixed_H);
      Top     : Pixel_Type;
      G       : Grid_State_Access;
   begin
      Enqueue_Sourced_Absolutes (C, Parent, Style, Link);
      Flush_Pending_Margin (C);
      Place_Markers_At_Top (C);
      Top := Y;

      if Count = 0 then
         Y := Top + Of_H;
         return;
      end if;

      declare
         Items : constant Item_Measure_Array :=
           Measure_Items (C, Parent, Style, Sources, Pct_Base, Of_H, Grid => True);
      begin
         G := new Grid_State (Count);
         G.Left := Left;
         G.Avail := Avail;
         G.Pct_Base := Pct_Base;
         G.Of_H := Of_H;
         G.Top := Top;
         Size_Grid (C, G.all, Items, Style);

         if Flow.Sizing /= Normal_Sizing then
            Measure_Grid_Extent (C, G.all);
            Y := Top + Of_H;
            Release (G);
            return;
         end if;

         --  Rows grow to what each item needs at its column's width.
         for I in 1 .. Count loop
            Size_Grid_Box (C, G.all, Items (I), I);
            if Items (I).Replaced then
               G.Kids_H.Data (I).Pref_Height := G.Box_H_H.Data (I) + Down (Items (I).Margin);
            elsif Items (I).Decl_H = Pixel_Type'Last then
               Know_Item (C, Sources.Element (I), Items (I).Style);
               G.Kids_H.Data (I).Pref_Height :=
                 Height_At (C, Parent, Sources.Element (I), Style, Items (I).Flow_Margin,
                            Pct_Base, G.Box_W_H.Data (I))
                 + Down (Items (I).Margin);
               Item_Style_For := 0;
            end if;
         end loop;

         Place_Grid_Boxes (C, G.all, Items);
         Place_Items
           (C, Parent, Style, Link, Sources, Items, G.Boxes_H.Data.all, Pct_Base,
            Rows => G.Cells_H.Data);

         Y := (if Fixed_H /= Pixel_Type'Last then Top + Fixed_H else G.Bottom_Edge);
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
