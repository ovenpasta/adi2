--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;
with Adi.Layout_Util;       use Adi.Layout_Util;

--  Items in one layout: a container's in-flow children as items, each
--  laid out in a flow of its own and measured by trial layouts kept from
--  one layout to the next.
private package Adi.Widget.Html_View.Layout_Items is

   --  The width an item is laid out at for its widest content.
   Unbounded_Width : constant Pixel_Type := 1.0E6;

   --  The items of a flex or grid container: its element children,
   --  and runs of its other children holding text. An element of
   --  display: contents is no item: its children are, gathered alike.
   function Item_Sources
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style)
      return Item_Source_Vectors.Vector;

   function Tag_Of (C : Layout_Context; Src : Item_Source) return String;

   --  Src's measured style for its Begin_Element, until Item_Style_For
   --  is reset: an item held in an element of display: contents
   --  inherits from that element instead.
   procedure Know_Item
     (C : in out Layout_Context; Src : Item_Source; Style : aliased Resolved_Style);

   --  Lay out one item with its border box at Box.X, Box.Y, Box.Width,
   --  in a flow of its own, and report where it ended. The content
   --  decides its height, unless Def_H, when not negative, gives the
   --  border-box height, definite for what it holds (Item_Def_H);
   --  Box.Height is one it has though not definite (Item_Min_H); Auto_H
   --  passes over the height it declares. Margin is the item's as its own
   --  block entry will resolve it against Pct_Base; zero for an atomic
   --  item, which places none. The flow around it waits on the heap. With
   --  Stand_In, inside a trial, a placeable measurement kept
   --  of the item at Box.Width stands for laying it out: where it ended
   --  and its baselines are the measurement's, from Box, and it adds
   --  nothing.
   procedure Lay_Out_Item
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Link         : String;
      Box          : Rectangle;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Sizing       : Sizing_Mode;
      Bottom       : out Pixel_Type;
      Extent       : out Pixel_Type;
      Stand_In     : Boolean := False;
      Def_H        : Pixel_Type := -1.0;
      Auto_H       : Boolean := False);

   --  The layout units laying node Index out once counts (Work).
   function Node_Work (Self : Html_View; Index : Positive) return Natural;

   --  Src, an image laid out without its image, on its way or, with
   --  Failed, failed, noted, once, in the trial open around it, if any:
   --  its measurement holds while the asset callback answers so.
   procedure Note_Unloaded
     (C : in out Layout_Context; Src : Unbounded_String; Failed : Boolean := False)
     with No_Inline;

   --  Add layout units, as Node_Work counts them, charged to the pass.
   procedure Add_Work (C : in out Layout_Context; Add : Natural)
     with Inline;

   --  Node Index laid out charged to the pass, with the float steps
   --  taken since the last charge.
   procedure Count_Work (C : in out Layout_Context; Index : Positive)
     with No_Inline;

   --  An item's min-content and max-content border-box widths.
   procedure Content_Widths
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type);

   --  An item's border-box height at border-box width Width; with
   --  Auto_H, its content's, whatever height it declares.
   function Height_At
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Width        : Pixel_Type;
      Auto_H       : Boolean := False) return Pixel_Type;

   --  It's margins and insets, their percentages of Pct_Base, and the
   --  sizes measured with them: a grid's item once it has a cell.
   procedure Resolve_Edges
     (C        : Layout_Context;
      It       : in out Item_Measure;
      Src      : Item_Source;
      Pct_Base : Pixel_Type);

   --  Styles, margins, declared sizes and min-/max-content widths.
   --  Percentages resolve against Pct_Base across and Of_H down, but
   --  those of a grid item's margins and padding count as nothing
   --  (CSS Sizing 3 5.2.1) until Resolve_Edges. A
   --  replaced item with a ratio and no natural or declared size asks
   --  for the room Pct_Base leaves its margins, as Chromium's flex items
   --  do; in a grid (Grid), whose auto tracks are not stretched, no more
   --  than the default object width.
   function Measure_Items
     (C        : in out Layout_Context;
      Parent   : Node;
      Style    : Resolved_Style;
      Sources  : Item_Source_Vectors.Vector;
      Pct_Base : Pixel_Type;
      Of_H     : Pixel_Type;
      Grid     : Boolean := False) return Item_Measure_Array;

   --  The first and last baselines of the item Lay_Out_Item last laid
   --  out at Box: its flow's (Flow_State.Has_Base), else synthesized
   --  from Box's bottom edge (CSS Align 3 9.1).
   procedure Item_Baselines (C : Layout_Context; Box : Rectangle; First, Last : out Pixel_Type);

   --  A container whose first and last baselines are First and Last
   --  gives them to the flow it is in: its first when that has none yet.
   procedure Join_Baselines (C : in out Layout_Context; First, Last : Pixel_Type);

   --  Lay each item out at its border box and make its panel that box.
   --  The container's first baseline is that of its item first in
   --  order-modified document order, its last that of its item last
   --  (CSS Flexbox 8.5); with Rows, a grid's cells, among the items in
   --  its first row and in its last (CSS Grid 10.6).
   procedure Place_Items
     (C        : in out Layout_Context;
      Parent   : Node;
      Style    : Resolved_Style;
      Link     : String;
      Sources  : Item_Source_Vectors.Vector;
      Items    : Item_Measure_Array;
      Boxes    : Rectangle_Array;
      Pct_Base : Pixel_Type;
      Rows     : access constant Rectangle_Array := null);

end Adi.Widget.Html_View.Layout_Items;
