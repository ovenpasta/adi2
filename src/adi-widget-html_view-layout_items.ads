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

   function Is_Atomic (Tag : String) return Boolean
     with Inline;

   --  The items of a flex or grid container: its element children,
   --  and runs of its other children holding text. An element of
   --  display: contents is no item: its children are, gathered alike.
   function Item_Sources
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style)
      return Item_Source_Vectors.Vector;

   --  The link an item's content is in: its holder's, else Link.
   function Held_Link_Of (Src : Item_Source; Link : String) return String;

   function Sixty_Fourths (P : Pixel_Type) return Long_Integer;

   function First_Node (C : Layout_Context; Parent : Node; Src : Item_Source) return Positive
     with No_Inline;

   function Trial_Key_Of
     (C        : Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode;
      Width    : Pixel_Type) return Trial_Key;

   function Tag_Of (C : Layout_Context; Src : Item_Source) return String;

   --  An item's style and margins.
   procedure Measure_Style
     (C        : Layout_Context;
      It       : in out Item_Measure;
      Src      : Item_Source;
      Style    : Resolved_Style;
      Pct_Base : Pixel_Type)
     with No_Inline;

   --  Src's measured style for its Begin_Element, until Item_Style_For
   --  is reset: an item held in an element of display: contents
   --  inherits from that element instead.
   procedure Know_Item
     (C : in out Layout_Context; Src : Item_Source; Style : aliased Resolved_Style);

   --  Starts the flow of its own an item is laid out in, from Outer,
   --  the flow around it.
   procedure Open_Item_Flow
     (C        : in out Layout_Context;
      Outer    : Flow_State;
      Box      : Rectangle;
      Margin   : Edge_Pixels;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode)
     with No_Inline;

   --  A run of text and breaks inside an element of display: contents.
   procedure Lay_Out_Held_Run (C : in out Layout_Context; Src : Item_Source; Link : String)
     with No_Inline;

   --  Ends an item's flow: where it ended, and the flow around it back.
   procedure Close_Item_Flow
     (C      : in out Layout_Context;
      Outer  : Flow_State;
      Bottom : out Pixel_Type;
      Extent : out Pixel_Type)
     with No_Inline;

   --  Lay out one item with its border box at Box.X, Box.Y, Box.Width,
   --  in a flow of its own, and report where it ended. Box.Height is
   --  not read: the content decides. Margin is the item's as its own
   --  block entry will resolve it against Pct_Base; zero for an
   --  atomic item, which places none. The flow around it waits on the
   --  heap.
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
      Extent       : out Pixel_Type);

   --  The measurement kept for Key, if any, in R.
   function Kept_Trial
     (C : in out Layout_Context; Key : Trial_Key; R : in out Trial_Result) return Boolean
     with No_Inline;

   procedure Mark_Trial (C : Layout_Context; M : out Trial_Marks)
     with No_Inline;

   --  Throws away what a trial laid out, and keeps its result for Key.
   procedure Undo_Trial
     (C : in out Layout_Context; M : Trial_Marks; Key : Trial_Key; R : in out Trial_Result)
     with No_Inline;

   --  Lay Src out at Width and throw the result away, keeping only
   --  how tall it came out and how far its content reached.
   function Trial
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Sizing       : Sizing_Mode;
      Width        : Pixel_Type) return Trial_Result;

   --  An item's min-content and max-content border-box widths.
   procedure Content_Widths
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type);

   --  An item's border-box height at border-box width Width.
   function Height_At
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Width        : Pixel_Type) return Pixel_Type;

   --  Styles, margins, declared sizes and min-/max-content widths.
   --  Percentages resolve against Pct_Base across and Of_H down.
   function Measure_Items
     (C        : in out Layout_Context;
      Parent   : Node;
      Style    : Resolved_Style;
      Sources  : Item_Source_Vectors.Vector;
      Pct_Base : Pixel_Type;
      Of_H     : Pixel_Type) return Item_Measure_Array;

   --  Lay each item out at its border box and make its panel that box.
   procedure Place_Items
     (C        : in out Layout_Context;
      Parent   : Node;
      Style    : Resolved_Style;
      Link     : String;
      Sources  : Item_Source_Vectors.Vector;
      Items    : Item_Measure_Array;
      Boxes    : Rectangle_Array;
      Pct_Base : Pixel_Type);

end Adi.Widget.Html_View.Layout_Items;
