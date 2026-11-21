--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  The bidi levels of a block's inline content, resolved before its
--  lines are laid out: its paragraphs read as UAX #9 input, the controls
--  unicode-bidi maps to among them, and the levels kept per text node
--  and atomic inline for the lines to reorder by.
private package Adi.Widget.Html_View.Bidi_Levels is

   --  Reads a block's inline content for the bidi algorithm before its
   --  lines are laid out. Each paragraph, the content between block
   --  boundaries and forced breaks (CSS Writing Modes 3, 2.4), is
   --  resolved at the block's direction, or by its first strong
   --  character under unicode-bidi: plaintext; an inline element's
   --  unicode-bidi stands for the controls it maps to (2.4.2), opened
   --  again after a break inside it (2.4.4); an image or an svg is
   --  U+FFFC, or a strong character when embedded or overridden
   --  (2.4.3); out-of-flow elements take no part. When any paragraph
   --  holds a right-to-left character, an Arabic number or control, or
   --  the block is rtl, the block's lines are reordered and the levels
   --  of its text and images kept; else they are laid out as they are.
   --  Once per block and layout; iterative.
   procedure Prepare_Bidi
     (C : in out Layout_Context; Block : Positive; N : Node; Style : Resolved_Style)
     with No_Inline;

end Adi.Widget.Html_View.Bidi_Levels;
