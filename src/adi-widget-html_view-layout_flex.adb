--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Layout_Positioned; use Adi.Widget.Html_View.Layout_Positioned;

package body Adi.Widget.Html_View.Layout_Flex is

   --  A flex state holding Parent's items' sources.
   function New_Flex
     (C : in out Layout_Context; Parent : Node; Style : Resolved_Style)
      return Flex_State_Access
     with No_Inline;

   procedure Start_Flex (C : Layout_Context; F : in out Flex_State; Style : Resolved_Style)
     with No_Inline;

   --  Whether item I of a column is as wide as the container before its
   --  lines form: stretched, neither margin across auto, and the
   --  container one line (CSS Flexbox 9.8). In one that wraps an item is
   --  as wide as its content until its line has a width (9.4 step 7).
   function Fills_Column
     (Items : Item_Measure_Array; I : Positive; Style : Resolved_Style) return Boolean;

   --  Item I known as the item laid out next, its source in F.Src.
   procedure Know_Flex_Item
     (C : in out Layout_Context; F : in out Flex_State; Items : aliased Item_Measure_Array;
      I : Positive);

   --  Item I's sizes as far as its preferred height in F.Sizes, and,
   --  in a column, the width that height is measured at when it is not
   --  declared in F.Across; the item known.
   procedure Start_Flex_Item
     (C      : in out Layout_Context;
      F      : in out Flex_State;
      Items  : aliased Item_Measure_Array;
      I      : Positive;
      Style  : Resolved_Style)
     with No_Inline;

   --  Item I's sizes from its preferred height H and, in a column, the
   --  height Content_H of its content, and what the solver places it by.
   procedure Finish_Flex_Item
     (C         : Layout_Context;
      F         : in out Flex_State;
      It        : Item_Measure;
      I         : Positive;
      H         : Pixel_Type;
      Content_H : Pixel_Type)
     with No_Inline;

   --  What a column's items ask for, margins and gaps included.
   function Items_Down (F : Flex_State; Items : Item_Measure_Array) return Pixel_Type;

   --  Whether item I of a column, Asked being Items_Down, may end below
   --  its declared height, so that its automatic minimum needs the height
   --  of its content (CSS Flexbox 4.5).
   function May_Shrink
     (F : Flex_State; Items : Item_Measure_Array; I : Positive; Style : Resolved_Style;
      Asked : Pixel_Type) return Boolean;

   --  Item I known, and the width given out to it in F.Across.
   procedure Start_Reheight
     (C : in out Layout_Context; F : in out Flex_State; Items : aliased Item_Measure_Array;
      I : Positive)
     with No_Inline;

   --  Cross size of the lines the items form, gaps included.
   function Lines_Cross
     (F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style) return Pixel_Type;

   --  The container's lines, the items' main sizes given out.
   procedure Start_Flex_Lines
     (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
     with No_Inline;

   --  The lines again, from the heights the widths gave.
   procedure Reform_Flex_Lines
     (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
     with No_Inline;

   --  A trial pass only wants to know how wide the container's
   --  content gets.
   procedure Measure_Flex_Extent
     (C : in out Layout_Context;
      F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
     with No_Inline;

   function Fixed_Content_Height (C : Layout_Context) return Pixel_Type is
     (if C.Block_Def_H < 0.0 then Pixel_Type'Last else C.Block_Def_H);

   function New_Flex
     (C : in out Layout_Context; Parent : Node; Style : Resolved_Style)
      return Flex_State_Access
   is
      Sources : Item_Source_Vectors.Vector := Item_Sources (C, Parent, Style);
      F : constant Flex_State_Access := new Flex_State (Natural (Sources.Length));
   begin
      F.Sources.Move (Sources);
      return F;
   end New_Flex;

   procedure Start_Flex (C : Layout_Context; F : in out Flex_State; Style : Resolved_Style) is
      Flow : Flow_State renames C.Flow;
      Block_Min_H : Pixel_Type renames C.Block_Min_H;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
   begin
      F.Dir := Style.Flex_Direction;
      F.Is_Row := Is_Row_Direction (F.Dir);
      F.Left := Block_Left;
      F.Avail := Block_Width (C);
      F.Pct_Base := (if Flow.Sizing = Normal_Sizing then F.Avail else 0.0);
      --  A quirks-mode fill is what the items' percentage heights are of,
      --  and no height to lay them out in (Layout_Blocks.Open_Block).
      F.Fixed_H := (if C.Def_Is_Fill then Pixel_Type'Last else Fixed_Content_Height (C));
      F.Min_H := Block_Min_H;
      F.Of_H :=
        (if F.Fixed_H /= Pixel_Type'Last then F.Fixed_H
         elsif C.Def_Is_Fill then Pixel_Type'Max (0.0, C.Block_Def_H)
         else 0.0);
      F.Column_Gap := Gap_Px (C, Style.Gap, False, F.Pct_Base, Style);
      F.Row_Gap := Gap_Px (C, Style.Gap, True, F.Of_H, Style);
      F.Main_Gap := (if F.Is_Row then F.Column_Gap else F.Row_Gap);
      F.Cross_Gap := (if F.Is_Row then F.Row_Gap else F.Column_Gap);
   end Start_Flex;

   function Fills_Column
     (Items : Item_Measure_Array; I : Positive; Style : Resolved_Style) return Boolean
   is
     (Style.Flex_Wrap = No_Wrap
      and then (Items (I).Style.Align_Self = Stretch
                or else (Items (I).Style.Align_Self = Auto
                         and then Style.Align_Items = Stretch))
      and then Items (I).Decl_W = Pixel_Type'Last
      and then Items (I).Style.Margin (Left).Kind /= Auto
      and then Items (I).Style.Margin (Right).Kind /= Auto);

   procedure Know_Flex_Item
     (C : in out Layout_Context; F : in out Flex_State; Items : aliased Item_Measure_Array;
      I : Positive)
   is
   begin
      F.Src := F.Sources (I);
      Know_Item (C, F.Src, Items (I).Style);
   end Know_Flex_Item;

   procedure Start_Flex_Item
     (C      : in out Layout_Context;
      F      : in out Flex_State;
      Items  : aliased Item_Measure_Array;
      I      : Positive;
      Style  : Resolved_Style)
   is
      Sizes  : Flex_Item_Sizes renames F.Sizes;
      Across : Pixel_Type renames F.Across;
      Avail    : constant Pixel_Type := F.Avail;
      Pct_Base : constant Pixel_Type := F.Pct_Base;
      Of_H     : constant Pixel_Type := F.Of_H;
      It    : Item_Measure renames Items (I);
      S     : Resolved_Style renames It.Style;
      M     : Edge_Pixels renames It.Margin;
      Edge_W : constant Pixel_Type := Layout_Boxes.Across (It.Insets);
      Edge_H : constant Pixel_Type := Down (It.Insets);
      Max_W : constant Pixel_Type :=
        Pixel_Type'Max (It.Least_W, Box_Px (C, S.Max_Width, Pct_Base, S, Edge_W));
      Max_H : constant Pixel_Type := Box_Px (C, S.Max_Height, Of_H, S, Edge_H);
      Min_W : constant Pixel_Type :=
        Pixel_Type'Max (It.Least_W, Minimum_Px (C, S.Min_Width, Pct_Base, S, Edge_W));
      Min_H : constant Pixel_Type := Minimum_Px (C, S.Min_Height, Of_H, S, Edge_H);

      function Clamp_W (W : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max (Min_W, Pixel_Type'Min (Max_W, W)));
   begin
      Sizes          := (others => <>);
      Sizes.Demand   := (Min_W, Min_H);
      Sizes.Declared := (It.Decl_W, It.Decl_H);
      Sizes.Max      := (Max_W, Max_H);
      Sizes.Margin   := M;
      Sizes.Least    := (Edge_W, Edge_H);

      if F.Is_Row then
         declare
            Pref_W : constant Pixel_Type :=
              (if It.Decl_W /= Pixel_Type'Last then It.Decl_W else It.Max_C);
         begin
            Sizes.Base :=
              (case S.Flex_Basis.Kind is
                  when Fixed =>
                     Box_Size
                       (S,
                        Local_Length_To_Px
                          (C, S.Flex_Basis.Size, Pct_Base, Local_Font_Size_Px (C, S)),
                        Edge_W),
                  when CSS_Styles.Content => It.Max_C,
                  when Auto => Pref_W);
            Sizes.Content_Min := (It.Min_C, 0.0);
            Sizes.Preferred.Width := Pref_W;
         end;
      else
         declare
            Room : constant Pixel_Type :=
              Pixel_Type'Max (0.0, Avail - M.Left - M.Right);
         begin
            Sizes.Preferred.Width := Clamp_W
              (if It.Decl_W /= Pixel_Type'Last then It.Decl_W
               elsif Fills_Column (Items, I, Style) then Room
               else Pixel_Type'Min (It.Max_C, Pixel_Type'Max (It.Min_C, Room)));
            Across := Sizes.Preferred.Width;
         end;
      end if;
      Know_Flex_Item (C, F, Items, I);
   end Start_Flex_Item;

   function Items_Down (F : Flex_State; Items : Item_Measure_Array) return Pixel_Type is
      Total : Pixel_Type := F.Main_Gap * Pixel_Type (F.Count - 1);
   begin
      for I in 1 .. F.Count loop
         Total := Total + Hypothetical_Main_Size (F.Infos_H.Data (I))
           + Items (I).Margin.Top + Items (I).Margin.Bottom;
      end loop;
      return Total;
   end Items_Down;

   function May_Shrink
     (F : Flex_State; Items : Item_Measure_Array; I : Positive; Style : Resolved_Style;
      Asked : Pixel_Type) return Boolean
   is
      It   : Item_Measure renames Items (I);
      Info : Flex_Child_Info renames F.Infos_H.Data (I);
      Line : constant Pixel_Type :=
        (if Style.Flex_Wrap = No_Wrap then Asked
         else Hypothetical_Main_Size (Info) + It.Margin.Top + It.Margin.Bottom);
   begin
      return It.Decl_H /= Pixel_Type'Last
        and then It.Style.Min_Height.Kind /= Fixed
        and then not Is_Scroll_Container (It.Style.Overflow_Y)
        and then (Info.Flex_Basis < Info.Min_Main
                  or else (Info.Flex_Shrink > 0.0 and then Line > F.Fixed_H));
   end May_Shrink;

   procedure Finish_Flex_Item
     (C         : Layout_Context;
      F         : in out Flex_State;
      It        : Item_Measure;
      I         : Positive;
      H         : Pixel_Type;
      Content_H : Pixel_Type)
   is
      S     : Resolved_Style renames It.Style;
      Sizes : Flex_Item_Sizes renames F.Sizes;
   begin
      if F.Is_Row then
         Sizes.Preferred.Height := H;
      else
         Sizes.Base :=
           (if S.Flex_Basis.Kind = Fixed
            then Box_Size
                   (S,
                    Local_Length_To_Px
                      (C, S.Flex_Basis.Size, F.Of_H, Local_Font_Size_Px (C, S)),
                    Down (It.Insets))
            else H);
         Sizes.Content_Min := (It.Min_C, Content_H);
         Sizes.Preferred.Height := H;
      end if;
      F.Infos_H.Data (I) := Make_Flex_Child_Info (S, F.Dir, Sizes);
      --  Its hypothetical and flexed sizes hold its padding and border
      --  (CSS Flexbox 9.2, 9.7), whatever its automatic minimum.
      declare
         Info : Flex_Child_Info renames F.Infos_H.Data (I);
      begin
         Info.Min_Main := Pixel_Type'Max
           (Info.Min_Main,
            (if F.Is_Row then Layout_Boxes.Across (It.Insets) else Down (It.Insets)));
         Info.Min_Cross := Pixel_Type'Max
           (Info.Min_Cross,
            (if F.Is_Row then Down (It.Insets) else Layout_Boxes.Across (It.Insets)));
      end;
   end Finish_Flex_Item;

   function Lines_Cross
     (F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style) return Pixel_Type
   is
      Infos    : Flex_Child_Info_Array renames F.Infos_H.Data.all;
      Ranges_H : Heap_Flex_Lines.Holder (1, F.Count);
      Ranges   : Flex_Line_Array renames Ranges_H.Data.all;
      Lines  : Natural;
      Total  : Pixel_Type := 0.0;
   begin
      Form_Flex_Lines
        (Get_Main_Size ((F.Ctx.Container.Width, F.Ctx.Container.Height), F.Dir),
         F.Main_Gap, F.Dir, Style.Flex_Wrap, Infos, Ranges, Lines);
      for L in 1 .. Lines loop
         declare
            Deepest : Pixel_Type := 0.0;
         begin
            for I in Ranges (L).First .. Ranges (L).Last loop
               Deepest := Pixel_Type'Max
                 (Deepest,
                  Pixel_Type'Max
                    (Infos (I).Min_Cross,
                     Pixel_Type'Min (Infos (I).Max_Cross, Infos (I).Content_Cross))
                  + (if F.Is_Row
                     then Items (I).Margin.Top + Items (I).Margin.Bottom
                     else Items (I).Margin.Left + Items (I).Margin.Right));
            end loop;
            Total := Total + Deepest;
         end;
      end loop;
      return Total + F.Cross_Gap * Pixel_Type (Natural'Max (0, Lines - 1));
   end Lines_Cross;

   procedure Start_Flex_Lines
     (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
   is
      Infos : Flex_Child_Info_Array renames F.Infos_H.Data.all;
   begin
      F.Ctx := Make_Flex_Context (Style, (F.Left, F.Top, F.Avail, 0.0));
      F.Ctx.Main_Gap  := F.Main_Gap;
      F.Ctx.Cross_Gap := F.Cross_Gap;

      if F.Is_Row then
         F.Ctx.Container.Height :=
           (if F.Fixed_H /= Pixel_Type'Last then F.Fixed_H
            else Pixel_Type'Max (Lines_Cross (F, Items, Style), F.Min_H));
         Compute_Flex_Layout (F.Ctx, Infos);
      else
         if F.Fixed_H /= Pixel_Type'Last then
            F.Ctx.Container.Height := F.Fixed_H;
         else
            F.Ctx.Container.Height := Pixel_Type'Max (Items_Down (F, Items), F.Min_H);
         end if;
         Compute_Flex_Layout (F.Ctx, Infos);
      end if;
   end Start_Flex_Lines;

   procedure Start_Reheight
     (C : in out Layout_Context; F : in out Flex_State; Items : aliased Item_Measure_Array;
      I : Positive)
   is
   begin
      Know_Flex_Item (C, F, Items, I);
      F.Across := F.Infos_H.Data (I).Computed_Main;
   end Start_Reheight;

   procedure Reform_Flex_Lines
     (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
   is
   begin
      if F.Fixed_H = Pixel_Type'Last then
         F.Ctx.Container.Height := Pixel_Type'Max (Lines_Cross (F, Items, Style), F.Min_H);
      end if;
      Compute_Flex_Layout (F.Ctx, F.Infos_H.Data.all);
   end Reform_Flex_Lines;

   procedure Measure_Flex_Extent
     (C : in out Layout_Context;
      F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
   is
      Flow : Flow_State renames C.Flow;
      Wide : Pixel_Type := 0.0;
   begin
      for I in 1 .. F.Count loop
         declare
            Own : constant Pixel_Type :=
              (if Items (I).Decl_W /= Pixel_Type'Last then Items (I).Decl_W
               elsif Flow.Sizing = Min_Content_Sizing then Items (I).Min_C
               else Items (I).Max_C)
              + Items (I).Margin.Left + Items (I).Margin.Right;
         begin
            if F.Is_Row
              and then (Flow.Sizing = Max_Content_Sizing
                        or else Style.Flex_Wrap = No_Wrap)
            then
               Wide := Wide + Own + (if I > 1 then F.Main_Gap else 0.0);
            else
               Wide := Pixel_Type'Max (Wide, Own);
            end if;
         end;
      end loop;
      Flow.Extent :=
        Pixel_Type'Max (Flow.Extent, F.Left + Wide + Flow.Right_Inset);
   end Measure_Flex_Extent;

   procedure Layout_Flex_Container
     (C       : in out Layout_Context;
      Parent  : Node;
      Style   : Resolved_Style;
      Link    : String;
      Panel   : Positive;
      Insets  : Edge_Pixels)
   is
      Flow : Flow_State renames C.Flow;
      Item_Style_For : Natural renames C.Item_Style_For;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      F : Flex_State_Access := New_Flex (C, Parent, Style);
      First_Absolute : constant Positive := Natural (C.Absolutes.Length) + 1;
   begin
      Start_Flex (C, F.all, Style);
      Enqueue_Sourced_Absolutes (C, Parent, Style, Link);
      for K in First_Absolute .. Natural (C.Absolutes.Length) loop
         C.Absolutes.Reference (K).Container :=
           (Is_Flex => True,
            Context => Make_Flex_Context (Style, (others => 0.0)),
            Panel   => Panel,
            Insets  => Insets);
      end loop;
      Flush_Pending_Margin (C);
      Place_Markers_At_Top (C);
      F.Top := Y;

      if F.Count = 0 then
         Y := F.Top + F.Of_H;
         Free (F);
         return;
      end if;

      declare
         Items : aliased constant Item_Measure_Array :=
           Measure_Items (C, Parent, Style, F.Sources, F.Pct_Base, F.Of_H);
      begin
         if Flow.Sizing /= Normal_Sizing then
            Measure_Flex_Extent (C, F.all, Items, Style);
            Y := F.Top + F.Of_H;
            Free (F);
            return;
         end if;

         --  A row's heights wait for the widths the lines give out.
         for I in 1 .. F.Count loop
            Start_Flex_Item (C, F.all, Items, I, Style);
            declare
               H : constant Pixel_Type :=
                 (if Items (I).Decl_H /= Pixel_Type'Last then Items (I).Decl_H
                  elsif F.Is_Row then 0.0
                  else Height_At (C, Parent, F.Src, Style,
                                  Items (I).Flow_Margin, F.Pct_Base, F.Across));
            begin
               Finish_Flex_Item (C, F.all, Items (I), I, H, Content_H => H);
            end;
            Item_Style_For := 0;
         end loop;

         if not F.Is_Row then
            declare
               Asked : constant Pixel_Type := Items_Down (F.all, Items);
            begin
               for I in 1 .. F.Count loop
                  if May_Shrink (F.all, Items, I, Style, Asked) then
                     Start_Flex_Item (C, F.all, Items, I, Style);
                     Finish_Flex_Item
                       (C, F.all, Items (I), I, Items (I).Decl_H,
                        Content_H => Height_At (C, Parent, F.Src, Style, Items (I).Flow_Margin,
                                                F.Pct_Base, F.Across, Auto_H => True));
                     Item_Style_For := 0;
                  end if;
               end loop;
            end;
         end if;

         Start_Flex_Lines (F.all, Items, Style);

         --  An item is as tall as it comes out at the width given out
         --  (CSS Flexbox 9.4 step 7).
         if F.Is_Row then
            declare
               Measured : Boolean := False;
            begin
               for I in 1 .. F.Count loop
                  if Items (I).Decl_H = Pixel_Type'Last then
                     Start_Reheight (C, F.all, Items, I);
                     F.Infos_H.Data (I).Content_Cross :=
                       Height_At (C, Parent, F.Src, Style, Items (I).Flow_Margin,
                                  F.Pct_Base, F.Across);
                     Measured := True;
                     Item_Style_For := 0;
                  end if;
               end loop;
               if Measured then
                  Reform_Flex_Lines (F.all, Items, Style);
               end if;
            end;
         end if;

         Place_Items
           (C, Parent, Style, Link, F.Sources, Items,
            Flex_To_Rectangles (F.Ctx, F.Infos_H.Data.all), F.Pct_Base);

         Y := F.Top + F.Ctx.Container.Height;
      end;

      X := Line_Start (C);
      Pending_Space := False;
      Set_Pending (C, 0.0);
      Free (F);
   exception
      when others =>
         Free (F);
         raise;
   end Layout_Flex_Container;

end Adi.Widget.Html_View.Layout_Flex;
