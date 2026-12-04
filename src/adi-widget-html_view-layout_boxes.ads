--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  What layout resolves of an element in the context of one layout:
--  lengths, box edges and widths in device pixels, its style with its
--  font size settled, and list item numbers.
private package Adi.Widget.Html_View.Layout_Boxes is

   --  An HTML integer: leading whitespace, an optional sign, then
   --  digits; anything after them is ignored.
   function Parse_Integer
     (Text  : String;
      Value : out Integer) return Boolean;

   --  Display_Set: the element's rules name its display.
   function Is_Block_Element
     (Tag         : String;
      Display_Set : Boolean;
      Style       : Resolved_Style) return Boolean;

   --  An outer display that is block-level: an img or svg of one is a
   --  block-level replaced box (CSS Display 3 2.1, CSS 2.1 9.2.1).
   function Is_Block_Level (Style : Resolved_Style) return Boolean is
     (Style.Display in Block | Flow_Root | Flex | Grid | Table | Table_Caption);

   --  An atomic inline display: inline-block, inline-flex, inline-grid,
   --  inline-table (CSS Display 3 2.1).
   function Is_Atomic_Display (Style : Resolved_Style) return Boolean is
     (Style.Display in Inline_Block | Inline_Flex | Inline_Grid | Inline_Table);

   --  A non-replaced element of an atomic inline display: one box on its
   --  line, laid out inside as a block container, flex, grid or table
   --  container in a flow of its own (CSS 2.1 9.2.2). An img, svg or hr
   --  keeps its own box. Display_Set: the element's rules name its
   --  display.
   function Is_Atomic_Inline
     (Tag : String; Display_Set : Boolean; Style : Resolved_Style) return Boolean is
     (Display_Set and then Is_Atomic_Display (Style)
      and then Tag /= "img" and then Tag /= "svg" and then Tag /= "hr");

   function Local_Font_Size_Px (C : Layout_Context; Style : Resolved_Style) return Pixel_Type;

   --  Fold the child's font-size against the parent's already-resolved
   --  size and store the result in place, so em/rem/% resolve against
   --  the actual parent chain instead of the default 16px. Storing as
   --  Pix marks the value as final: Local_Font_Size_Px reads it back
   --  as a literal (Pix is excluded from content_scale re-application)
   --  and passes it as the em basis when this node's own children go
   --  through the same fold.
   procedure Cascade_Font_Size
     (C            : Layout_Context;
      Result       : in out Resolved_Style;
      Parent_Style : Resolved_Style);

   function Local_Length_To_Px
     (C              : Layout_Context;
      L              : Length_Value;
      Container_Size : Pixel_Type := 0.0;
      Font_Size      : Pixel_Type)
      return Pixel_Type;

   --  A declared size in pixels, or Pixel_Type'Last when there is none
   --  or it is a percentage of nothing. It is the box box-sizing names;
   --  Box_Px is the border box layout works in.
   function Declared_Px
     (C : Layout_Context;
      S : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style)
      return Pixel_Type;

   --  Style's padding and border together, the padding's percentages of
   --  Of_W; an element displayed as a table whose borders collapse has
   --  no padding.
   function Box_Insets
     (C : Layout_Context; Style : Resolved_Style; Of_W : Pixel_Type) return Edge_Pixels;

   --  The border-box size a size D of Style declares, Insets its padding
   --  and border on D's axis (CSS Sizing 3, 3.3): D plus Insets under
   --  box-sizing content-box, D under border-box, never less than
   --  Insets, a content box being no less than nothing. Border_Box
   --  takes D as the border box's whatever box-sizing says. The one
   --  place box-sizing is read.
   function Box_Size
     (Style      : Resolved_Style;
      D, Insets  : Pixel_Type;
      Border_Box : Boolean := False) return Pixel_Type is
     (if Style.Box_Sizing = Content_Box_Sizing and then not Border_Box then D + Insets
      else Pixel_Type'Max (D, Insets));

   --  Box_Size of the size S declares; Pixel_Type'Last for none.
   function Box_Px
     (C          : Layout_Context;
      S          : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style;
      Insets     : Pixel_Type;
      Border_Box : Boolean := False) return Pixel_Type;

   --  The containing block's content edges, and its width: what
   --  percentages, nested blocks and containers are measured against.
   function Block_Width (C : Layout_Context) return Pixel_Type;

   function Resolve_Box_Edges
     (C               : Layout_Context;
      Box             : CSS_Box_Value;
      Style           : Resolved_Style;
      Container_Width : Pixel_Type) return Edge_Pixels;

   --  Auto margins resolve to zero here: html_view lays out its own
   --  block flow and does not distribute leftover width.
   function Resolve_Margin_Edges
     (C               : Layout_Context;
      M               : Margin_Sides;
      Style           : Resolved_Style;
      Container_Width : Pixel_Type) return Edge_Pixels;

   --  A block's border-box width in normal flow, from width, min-width
   --  and max-width, with leftover space given to auto margins. Set is
   --  False when none of them applies and the block fills Avail less
   --  its margins. Percentages and auto margins drop out of intrinsic
   --  measuring.
   --  Fit_Min and Fit_Max, when not negative, are a table's content
   --  widths: an auto width shrinks to them, and no width, min-width or
   --  max-width makes it narrower than Fit_Min.
   --  Claim is the border-box width the box reaches whatever its
   --  content, negative for none: W when Set. Cap is the most of it
   --  a min- or max-content measure sees, Pixel_Type'Last for no
   --  limit. Measured, a declared width is both; an auto width claims
   --  its min-width and insets, and its max-width caps its content.
   --  Insets_W is the padding and border across, the least width.
   procedure Size_Block_Width
     (C        : Layout_Context;
      Style    : Resolved_Style;
      Avail    : Pixel_Type;
      Of_W     : Pixel_Type;
      Insets_W : Pixel_Type;
      Margins  : in out Edge_Pixels;
      Set      : out Boolean;
      W        : out Pixel_Type;
      Claim    : out Pixel_Type;
      Cap      : out Pixel_Type;
      Fit_Min  : Pixel_Type := -1.0;
      Fit_Max  : Pixel_Type := -1.0;
      Aligned  : Descendant_Align := Align_None);

   --  Margins for a box of border-box width W in Avail: leftover space
   --  goes to auto margins, else where Aligned puts it, else, rtl, the
   --  left margin gives way. Only when laid out for real.
   procedure Place_In_Width
     (C       : Layout_Context;
      Style   : Resolved_Style;
      Avail   : Pixel_Type;
      W       : Pixel_Type;
      Margins : in out Edge_Pixels;
      Aligned : Descendant_Align := Align_None);

   --  The used size of an image of natural size W by H: its declared
   --  sizes, within its min- and max- sizes, its natural ratio kept
   --  where they let it (CSS 2.1 10.4, 10.7). Sized tells whether it has
   --  a width, natural or declared, whatever max-width and a measured
   --  minimum leave of it.
   procedure Resolve_Image_Run_Size
     (C     : Layout_Context;
      Style : Resolved_Style;
      W     : in out Pixel_Type;
      H     : in out Pixel_Type;
      Sized : out Boolean);

   function Element_Style
     (C       : Layout_Context;
      Element : Positive; Parent_Style : Resolved_Style) return Resolved_Style;

   function Resolve_List_Item_Number
     (C          : in out Layout_Context;
      Node_Index : Positive;
      Attrs      : Element_Attributes) return Integer;

   function Gap_Px
     (C : Layout_Context;
      G : Gap_Value; Row_Gap : Boolean; Of_Size : Pixel_Type;
      Style : Resolved_Style) return Pixel_Type;

   --  The least border-box size: a declared minimum as Box_Px has it,
   --  else Insets, the padding and border on its axis.
   function Minimum_Px
     (C      : Layout_Context;
      V      : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style;
      Insets : Pixel_Type) return Pixel_Type;

   function Across (M : Edge_Pixels) return Pixel_Type;

   function Down (M : Edge_Pixels) return Pixel_Type;

end Adi.Widget.Html_View.Layout_Boxes;
