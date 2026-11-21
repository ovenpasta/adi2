--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  The flow of one layout: each element opened as a block or an inline
--  box, its content laid out, and the element closed.
private package Adi.Widget.Html_View.Layout_Blocks is

   --  Drops the last item, a kept item nothing filled. A range opened
   --  after it starts where the next item now goes.
   procedure Drop_Last_Item (C : in out Layout_Context);

   procedure Process_Text_Node
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style);

   --  An inline element's start: its start edges, and its box opened
   --  when it draws one.
   --  Toggle: the element is a shown summary, whose box answers clicks.
   procedure Open_Inline
     (C           : in out Layout_Context;
      Style       : Resolved_Style;
      Outer_Style : Resolved_Style;
      Link        : String;
      Outer_Link  : String;
      Ends        : out Inline_Ends;
      Toggle      : Natural := 0)
     with No_Inline;

   procedure Close_Inline (C : in out Layout_Context; Ends : Inline_Ends)
     with No_Inline;

   --  A text node or a line break.
   procedure Lay_Out_Leaf
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String)
     with No_Inline;

   --  A block's start, up to its width: the line before it closed, its
   --  edges and its height limits.
   procedure Open_Block
     (C          : in out Layout_Context;
      E          : in out Element_State;
      Node_Index : Positive;
      As_Item    : Boolean)
     with No_Inline;

   --  A block's width, its panel, where its content starts, and its
   --  list marker.
   procedure Place_Block
     (C          : in out Layout_Context;
      E          : in out Element_State;
      Node_Index : Positive;
      As_Item    : Boolean)
     with No_Inline;

   --  A block's end, once its content is laid out: its height, its
   --  bottom margin, and the flow as it was around it.
   procedure Close_Block
     (C       : in out Layout_Context;
      E       : in out Element_State;
      As_Item : Boolean)
     with No_Inline;

   --  An element up to its content: its style and link; then, as it
   --  is laid out, an absolutely positioned one queued, a relative
   --  one's shift opened, an image, an svg or a rule added, or a
   --  block opened. E.Step says what is left to do.
   procedure Begin_Element
     (C            : in out Layout_Context;
      E            : in out Element_State;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String;
      As_Item      : Boolean)
     with No_Inline;

   --  An element's end: its relative shift closed, the link around it
   --  back.
   procedure End_Element (C : in out Layout_Context; E : in out Element_State)
     with No_Inline;

   function Is_Element (C : Layout_Context; Node_Index : Positive) return Boolean
     with No_Inline;

   --  A float: as wide as its width says, or as its content within
   --  the room its containing block has; placed beside the floats
   --  before it, at the top of the line when nothing is on the line
   --  yet and below it otherwise; laid out there in a flow of its own.
   --  In an intrinsic measure every float is a left one, so that they
   --  add up rather than reach the measure's far edge. N is the
   --  element's node, what its measures take as their parent.
   procedure Lay_Out_Float
     (C            : in out Layout_Context;
      Element      : Positive;
      N            : Node;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Link         : String);

   --  An inline element's content. Its horizontal margin, border and
   --  padding take room on the line at its start and end; a background
   --  or border draws a box around each line's fragment of it.
   --  Toggle: as for Open_Inline.
   --  Element: Parent's index, for Mark_Isolate.
   procedure Layout_Inline_Element
     (C            : in out Layout_Context;
      Parent       : Node;
      Style        : Resolved_Style;
      Outer_Style  : Resolved_Style;
      Link         : String;
      Outer_Link   : String;
      Toggle       : Natural := 0;
      Element      : Natural := 0);

   --  The recursion over the page's nesting: each element's state is
   --  on the heap and its steps in the helpers above, whose frames are
   --  gone before its content is laid out.
   procedure Layout_Node
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String;
      As_Item      : Boolean := False);

end Adi.Widget.Html_View.Layout_Blocks;
