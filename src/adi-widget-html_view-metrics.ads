--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Bidi;
with Adi.Clock;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.UTF8;

--  Lengths and font sizes in device pixels, text and line measurement
--  and what it costs (Text_Measures, Text_Time), and Since for the
--  view's other timings.
private package Adi.Widget.Html_View.Metrics is

   --  The time from Start to now.
   function Since (Start : Adi.Clock.Time) return Duration
     with Inline;

   --  The default font size in device pixels at a content scale.
   function Default_Font_Px (Scale : Pixel_Type) return Pixel_Type;

   function Html_Root_Font_Size_Px
     (Root_Font       : Length_Value;
      Scale           : Pixel_Type;
      Viewport_Width  : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0) return Pixel_Type;

   --  Only px and dip take the content scale. Em and rem take it from
   --  Font_Size and Root_Font_Size, which are device pixels with the
   --  scale already in them; Pct and the viewport units from a container
   --  or viewport that moves with it; Pix is already device pixels.
   function Html_Length_To_Px
     (L               : Length_Value;
      Scale           : Pixel_Type;
      Container_Size  : Pixel_Type := 0.0;
      Font_Size       : Pixel_Type := Default_Root_Font_Size_Px;
      Root_Font_Size  : Pixel_Type := Default_Root_Font_Size_Px;
      Viewport_Width  : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0) return Pixel_Type;

   --  What a style's Font_Size comes to, em being of the default size.
   function Html_Font_Size_Px
     (Font_Size                       : Length_Value;
      Scale, Root_Font_Size           : Pixel_Type;
      Viewport_Width, Viewport_Height : Pixel_Type) return Pixel_Type
   is (Pixel_Type'Max
         (1.0,
          Html_Length_To_Px
            (Font_Size, Scale, Default_Font_Px (Scale), Default_Font_Px (Scale),
             Root_Font_Size, Viewport_Width, Viewport_Height)));

   --  Text measured, and the time it took, since the view started:
   --  each layout reports what it added.
   Text_Measures : Natural := 0;
   Text_Time     : Duration := 0.0;

   --  Measure_Text keeps in the document what it measured of a text of
   --  at most Max_Kept_Measure_Bytes, in a face, for the next asking,
   --  until the fonts change; past Max_Kept_Measures texts it starts
   --  afresh. A text in a face past the document's first
   --  Max_Measure_Faces (Adi.Widget.Html_View) is measured each time,
   --  not kept. Text_Measures and Text_Time count the texts measured,
   --  not those found kept.
   Max_Kept_Measure_Bytes : constant := 64;
   Max_Kept_Measures      : constant := 2 ** 15;

   --  Doc keeps the sizes of texts it measured (Max_Kept_Measure_Bytes).
   function Measure_Text
     (Doc   : in out Document_State;
      Style : Resolved_Style;
      S     : String;
      Scale : Pixel_Type;
      Root_Font_Size : Pixel_Type;
      Viewport_Width : Pixel_Type;
      Viewport_Height : Pixel_Type;
      Shaping : Adi.Bidi.Shaping := Adi.Bidi.Shape_Default) return Size_2D;

   Soft_Hyphen : constant String := Adi.UTF8.Encode (16#AD#);

   function Ends_In_Soft_Hyphen (Text : String) return Boolean is
     (Text'Length >= Soft_Hyphen'Length
      and then Text (Text'Last - Soft_Hyphen'Length + 1 .. Text'Last) = Soft_Hyphen);

   --  What a line broken after a soft hyphen in Style ends with (CSS Text
   --  3, 5.4): U+2010, or a hyphen-minus where its face lacks it.
   function Hyphen (Style : Resolved_Style) return String
   with Post => Hyphen'Result'Length in 1 .. 3;

   --  An inline box of Style's text (CSS 2.1 10.8.1): its content area,
   --  the font's Ascent and Descent, and its reach Above and Below the
   --  baseline, the line height, whose surplus over the content area,
   --  negative too, is split on both sides, to a whole pixel above.
   type Line_Metrics is record
      Ascent, Descent : Pixel_Type := 0.0;
      Above, Below    : Pixel_Type := 0.0;
      --  A space's width, which Lines.Line_Of measures.
      Space           : Pixel_Type := 0.0;
   end record;

   function Measure_Line
     (Style           : Resolved_Style;
      Scale           : Pixel_Type;
      Root_Font_Size  : Pixel_Type;
      Viewport_Width  : Pixel_Type;
      Viewport_Height : Pixel_Type) return Line_Metrics;

   --  What of a style Measure_Line reads.
   type Line_Key is record
      Font_Family     : Font_Handle;
      Font_Size       : Length_Value;
      Font_Weight     : Font_Weight_Value;
      Font_Style      : Font_Style_Value;
      Text_Decoration : Text_Decoration_Value;
      Line_Height     : Line_Height_Value;
   end record;

   function Line_Key_Of (S : Resolved_Style) return Line_Key;

end Adi.Widget.Html_View.Metrics;
