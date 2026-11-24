--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  What one layout positions apart from the flow: absolutely positioned
--  elements queued where the flow meets them and laid out after it, the
--  floats raised above it, and the clips and relative offsets applied to
--  the items laid out.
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
   --  just gathered, from what it met.
   procedure Enqueue_Sourced_Absolutes
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style; Link : String);

   --  Floats paint above the in-flow blocks around them, whose
   --  backgrounds would otherwise cover them: within the flow, and
   --  within each absolute's items, their items go after the rest, in
   --  their own order. The absolutes' items stay after the flow's. An
   --  atomic inline paints as a whole (CSS 2.1 Appendix E): its floats
   --  go after the rest of its content, not of the flow.
   procedure Raise_Floats (C : Layout_Context);

   --  Each clipping block's padding box, where it ended up, clips the
   --  items inside it on the axes it clips, and the links too, so
   --  what is hidden takes no clicks.
   procedure Apply_Clips (C : Layout_Context);

   procedure Apply_Shifts (C : Layout_Context);

   --  Lays out each absolutely positioned element against its
   --  containing block: by its insets where it has them, else where the
   --  flow would have put it; as wide as its width, its two horizontal
   --  insets or its content allow. Those it positions in turn join the
   --  queue.
   procedure Lay_Out_Absolutes (C : in out Layout_Context);

end Adi.Widget.Html_View.Layout_Positioned;
