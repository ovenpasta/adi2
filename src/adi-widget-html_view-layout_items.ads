--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  Items in one layout: a container's in-flow children as items, each
--  laid out in a flow of its own and measured by trial layouts kept from
--  one layout to the next.
private package Adi.Widget.Html_View.Layout_Items is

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

end Adi.Widget.Html_View.Layout_Items;
