--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Image;

--  Inline SVG drawn from its document nodes with the document's CSS: SVG
--  presentation attributes as presentational hints, each element's
--  painting properties cascaded, and the svg written back as the SVG
--  source plutosvg reads, its computed painting values as attributes.
--  The svg is walked with a stack on the heap, never recursively.
private package Adi.Widget.Html_View.SVG is

   --  What an svg's em, rem, vw and vh are of, in CSS px: its font size,
   --  the root's, and the viewport's width and height.
   type SVG_Lengths is record
      Font_Px, Root_Font_Px, View_W, View_H : Float := 0.0;
   end record;

   --  Hints merged with Element's SVG presentation attributes (SVG 2
   --  6.6), parsed as values of their properties: fill, stroke and the
   --  other painting properties, color, opacity, display, visibility and
   --  font-size. A value naming a var() or holding a `!` is invalid,
   --  font-size takes a number as px, as SVG reads lengths, and inherit
   --  takes the parent's value: Parent_Opacity and Parent_Display for the
   --  two that do not inherit. With Sizes, width and height too, a number
   --  as px: an outermost svg's (SVG 2 8.2).
   procedure Add_Presentation_Hints
     (Self           : in out Html_View;
      Element        : Positive;
      Parent_Opacity : Opacity_Value;
      Parent_Display : Display_Value;
      Hints          : in out Rule_Slots;
      Sizes          : Boolean := False)
   with No_Inline;

   --  Add_Presentation_Hints for an outermost svg, with its width and
   --  height, its parent's values read from the parent's cascade.
   procedure Add_Outer_Presentation_Hints
     (Self    : in out Html_View;
      Element : Positive;
      Hints   : in out Rule_Slots)
   with No_Inline;

   --  The image outermost svg Element, styled Style, is drawn as: written
   --  from its nodes and their cascade, its lengths of Lengths, the text
   --  kept until the cascade is dropped or a length it read changes; or
   --  from its source as written when that would pass the layout's
   --  budgets (Images.Resolve_Inline_SVG).
   function Inline_SVG_Image
     (Self    : in out Html_View;
      Element : Positive;
      Style   : Resolved_Style;
      Lengths : SVG_Lengths) return Adi.Image.Image_Handle
   with No_Inline;

end Adi.Widget.Html_View.SVG;
