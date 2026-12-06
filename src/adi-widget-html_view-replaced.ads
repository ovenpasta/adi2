--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  What an img or an outermost svg is laid out as: a replaced box, its
--  picture and natural size, or, for an img without an image, the box
--  HTML 15.4.1 renders in its place.
private package Adi.Widget.Html_View.Replaced is

   --  The most bytes of an alt text a fallback box lays out; a longer
   --  one is cut at a character's start.
   Max_Alt_Text_Bytes : constant := 4096;

   --  Node's box, Style its style; an image not loaded noted
   --  (Layout_Items.Note_Unloaded). An img without an image (HTML
   --  15.4.1): in quirks mode a size it declares on one side only is its
   --  other side's too; with both, and in quirks mode or without alt
   --  text, it is a replaced box of that size, empty, or holding its alt
   --  text clipped; otherwise a fallback box, which, inline, takes no
   --  width or height, its content deciding (Chromium's rendering). Style
   --  changes to be what the box is laid out with; Inline is whether it
   --  sits on a line of its own flow rather than in a box a container
   --  gave it.
   procedure Classify
     (C          : in out Layout_Context;
      Node_Index : Positive;
      Style      : in out Resolved_Style;
      Inline     : Boolean;
      Box        : out Replaced_Box)
   with No_Inline;

   --  Node's alt text as its fallback box lays it out: at most
   --  Max_Alt_Text_Bytes of it, cut at a character's start.
   function Alt_Text_Of (C : Layout_Context; Node_Index : Positive) return String
   with No_Inline;

   --  The min- and max-content border-box widths of Node's fallback box,
   --  holding Content, Style its style and Insets_W its padding and
   --  border across, without laying it out: its declared width, a
   --  percentage of Of_W; else its alt text measured once, a word at a
   --  time, within its min- and max-width. The text measured counts
   --  toward the layout's work.
   procedure Fallback_Widths
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Content      : Fallback_Content;
      Style        : Resolved_Style;
      Insets_W     : Pixel_Type;
      Of_W         : Pixel_Type;
      Min_W, Max_W : out Pixel_Type)
   with No_Inline;

   --  Node's style (Layout_Boxes.Element_Style) as Classify leaves it
   --  for a box not on a line, and its box in Box.
   function Classified_Style
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Box          : out Replaced_Box) return Resolved_Style
   with No_Inline;

end Adi.Widget.Html_View.Replaced;
