--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.HTML_Floats;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;

--  The lines of one layout: the line being filled and its boxes, where
--  lines start, end and break, and the text, images, markers, rules and
--  link fragments laid out on them.
private package Adi.Widget.Html_View.Lines is

   --  The offsets of the closed ranges from S outward: what a link
   --  added after they closed must take on itself.
   procedure Closed_Offsets (C : Layout_Context; S : Natural; DX, DY : out Pixel_Type);

   --  The gap the margins pending make, and the one they would make
   --  with M among them.
   function Pending_Margin (C : Layout_Context) return Pixel_Type;

   function Pending_With (C : Layout_Context; M : Pixel_Type) return Pixel_Type;

   procedure Collapse_Into (C : in out Layout_Context; M : Pixel_Type);

   procedure Set_Pending (C : in out Layout_Context; M : Pixel_Type);

   --  Where the line being filled goes down from: below any margin
   --  still pending above it.
   function Line_Top (C : Layout_Context) return Pixel_Type;

   --  Where the line being filled may start and must end: the block's
   --  edges, less the floats beside the line.
   procedure Line_Range (C : Layout_Context; Start, Stop : out Pixel_Type);

   function Line_Start (C : Layout_Context) return Pixel_Type;

   function Line_End (C : Layout_Context) return Pixel_Type;

   function Current_Line_Width (C : Layout_Context) return Pixel_Type;

   function Has_Line_Content (C : Layout_Context) return Boolean;

   --  A line nothing is on yet, beside floats leaving it too little
   --  room for its first content Need wide and Height high, goes down
   --  to where that fits, or below the floats; what is before the
   --  content on it, an indent or a box's start, goes along.
   --  Whether Make_Room could move the line: nothing on it, and floats
   --  narrowing it. Cheap, so a caller measures only when it is True.
   function Room_Wanted (C : Layout_Context) return Boolean;

   procedure Make_Room (C : in out Layout_Context; Need, Height : Pixel_Type);

   function Marker_Image_For
     (Kind : List_Style_Type_Kind) return Image_Handle;

   function Marker_Text_For
     (Style          : Resolved_Style;
      Ordered_Number : Integer) return String;

   procedure Resolve_List_Marker
     (C              : Layout_Context;
      Style          : Resolved_Style;
      Ordered_Number : Integer;
      Marker         : out List_Marker_Run;
      Marker_Width   : out Pixel_Type;
      Marker_Height  : out Pixel_Type);

   --  A shown summary's marker: a disclosure triangle, pointing down
   --  while Details is open, unless the summary's own rules name a
   --  list-style-type or list-style-image; inside unless they name a
   --  list-style-position.
   procedure Resolve_Summary_Marker
     (C                : Layout_Context;
      Summary, Details : Positive;
      Style            : Resolved_Style;
      Marker           : out List_Marker_Run;
      Marker_Width     : out Pixel_Type;
      Marker_Height    : out Pixel_Type;
      Outside          : out Boolean);

   procedure Sync_Line_Heights (C : Layout_Context);

   --  The line's boxes forgotten, once it is laid out.
   procedure Clear_Line_Boxes (C : in out Layout_Context);

   procedure Finalize_Line (C : in out Layout_Context);

   --  The open boxes up to Upto with an entry in Flow.Line_Boxes, the
   --  outer ones first.
   procedure Join_Line (C : in out Layout_Context; Upto : Natural);

   procedure New_Line (C : in out Layout_Context);

   --  A run aligned to the line's top or bottom sits outside the
   --  baseline's metrics; the line is at least as tall as it.
   function Line_Edge_Aligned (C : Layout_Context; Style : Resolved_Style) return Boolean;

   --  A break before content that does not fit. A box whose content
   --  has not started yet goes to the next line whole, its start edge
   --  with it, rather than leaving that edge behind.
   procedure Wrap_Line (C : in out Layout_Context);

   --  Border widths as drawn: a side whose style is none or hidden has
   --  none. Lengths resolve at the content scale.
   function Border_Edges (C : Layout_Context; Style : Resolved_Style) return Edge_Pixels;

   --  Style as a block's panel draws it: border widths the layout
   --  resolved, so the drawn border is the one the content is inset by.
   function Panel_Style
     (Style : Resolved_Style; Border : Edge_Pixels) return Resolved_Style;

   procedure Emit_Box_Fragments (C : in out Layout_Context; Shift_X : Pixel_Type);

   --  An element with a mask-image paints its background through the
   --  image's alpha: its panel, Panel, gives up its color to a
   --  silhouette of the image in the item after it, sized by mask-size
   --  and placed by mask-position in the panel's padding box. Nothing
   --  is painted until the image has loaded.
   procedure Fill_Mask (C : Layout_Context; Panel : Positive);

   function Clear_Side_Of (C : Layout_Context; Mode : Clear_Kind) return Adi.HTML_Floats.Clear_Side;

   --  clear: a block about to open, Margin_Top above its border edge,
   --  has that edge below the floats on the sides Mode names.
   procedure Clear_Floats (C : in out Layout_Context; Mode : Clear_Kind; Margin_Top : Pixel_Type);

   --  Commit any deferred margin and finalize the top Y of any panels
   --  whose position was tentatively set while waiting for collapse.
   procedure Flush_Pending_Margin (C : in out Layout_Context);

end Adi.Widget.Html_View.Lines;
