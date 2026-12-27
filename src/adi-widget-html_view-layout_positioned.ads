--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;
with Adi.Layout_Util;                   use Adi.Layout_Util;

--  What one layout positions apart from the flow: absolutely positioned
--  elements queued where the flow meets them and laid out after it, the
--  clips and relative offsets applied to the items laid out, and the
--  items put in the order they paint (CSS 2.1 Appendix E): stacking
--  contexts, stack levels and floats.
private package Adi.Widget.Html_View.Layout_Positioned is

   --  Takes an absolutely positioned element out of the flow, to be
   --  laid out after it. Where the flow is now is where it would have
   --  gone: at the line's start, below any content on it, for a block.
   --  A fixed element's containing block is the view's.
   procedure Enqueue_Absolute
     (C            : in out Layout_Context;
      Element      : Positive;
      Parent_Style : Resolved_Style;
      Link         : String;
      Block_Level  : Boolean;
      Fixed        : Boolean);

   --  A flex or grid container's absolutely positioned children, which
   --  are not its items; they start from its content box's corner.
   procedure Enqueue_Absolute_Children
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style; Link : String);

   --  Enqueue_Absolute_Children for the container Item_Sources has
   --  just gathered, from what it met; Panel is the container's, Insets
   --  its padding and border.
   procedure Enqueue_Sourced_Absolutes
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style; Link : String;
      Panel  : Positive; Insets : Edge_Pixels);

   --  Element, styled Style, laid out from here: when it is positioned
   --  or makes a stacking context, its entry in C.Layers is opened as
   --  Layer, the one open around it kept in Outer; else Layer is 0.
   --  Inline: a non-replaced inline box, which no transform applies to.
   --  Item: laid out as an item of its container (As_Item). The
   --  absolute C.Absolute_Layer names takes up its entry. It makes a
   --  stacking context when it has a z-index other than auto, which
   --  applies to positioned boxes and flex and grid items (CSS 2.1
   --  9.9.1, CSS Flexbox 4.3, CSS Grid 9.5); when it is fixed or sticky
   --  (CSS Positioned Layout 3); and when its opacity is below 1 or it
   --  has a mask-image (CSS Color 4, CSS Masking 1) or a translation
   --  (CSS Transforms 1, 3).
   procedure Open_Layer
     (C            : in out Layout_Context;
      Element      : Positive;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Item         : Boolean;
      Inline       : Boolean;
      Layer        : out Natural;
      Outer        : out Natural);

   --  Its items and links end here, and Outer is open again.
   procedure Close_Layer (C : in out Layout_Context; Layer, Outer : Natural);

   --  The items, and the links with them, put in the order they paint
   --  (CSS 2.1 Appendix E). Within each stacking context: its own box's
   --  background; its layers of negative stack level, lowest first;
   --  its content, the floats after the rest (a float's items after
   --  the in-flow blocks around it, an atomic inline's floats after
   --  the rest of it, not of the flow); its positioned descendants of
   --  level auto or 0 in tree order, each of level auto painting its
   --  own content and then its positioned descendants in turn; then
   --  its layers of positive level, lowest first. Equal levels keep
   --  tree order. A link painted later is found first.
   procedure Order_Paint (C : Layout_Context);

   --  Links that are a panel's box take its place; then each clipping
   --  block's padding box, where it ended up, clips the items inside it on
   --  the axes it clips, and the links too, so what is hidden takes no
   --  clicks.
   procedure Apply_Clips (C : Layout_Context);

   procedure Apply_Shifts (C : Layout_Context);

   --  How far L's translation takes it, its border box Width by Height.
   procedure Resolve_Move
     (C : Layout_Context; L : in out Paint_Layer; Width, Height : Pixel_Type);

   --  Each layer's Move, from its panel once every panel has its size,
   --  the wrapper's box for a table with captions; the moves of the
   --  layers around it added.
   procedure Resolve_Moves (C : in out Layout_Context);

   --  Each layer's items and links, moved.
   procedure Apply_Moves (C : Layout_Context);

   --  The panel of each table with captions, its wrapper's box until the
   --  absolutes are placed, taken to the table's box.
   procedure Leave_Out_Captions (C : Layout_Context);

   --  Lays out each absolutely positioned element against its
   --  containing block: by its insets where it has them, else where the
   --  flow would have put it; as wide as its width, its two horizontal
   --  insets or its content allow. Those it positions in turn join the
   --  queue.
   procedure Lay_Out_Absolutes (C : in out Layout_Context);

end Adi.Widget.Html_View.Layout_Positioned;
