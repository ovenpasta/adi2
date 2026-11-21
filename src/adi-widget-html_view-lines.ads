--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.HTML_Floats;
with Adi.Image;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;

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

   --  The level Bidi_Store holds for byte Byte of node Node's text, its
   --  paragraph's level in Para; -1 when it holds none.
   function Stored_Level
     (C    : Layout_Context;
      Node : Natural; Byte : Positive; Para : out Bidi_Level) return Integer;

   function Line_Of (C : in out Layout_Context; Style : Resolved_Style) return Line_Metrics;

   procedure Add_Outside_Marker_Run
     (C            : in out Layout_Context;
      Marker       : List_Marker_Run;
      Marker_Width : Pixel_Type;
      Marker_Height : Pixel_Type;
      Marker_Gap   : Pixel_Type;
      Style        : Resolved_Style);

   --  Places the outside markers still waiting for a line on the
   --  current one, each at its own item's content edge. CSS puts an
   --  outside marker on its item's first line box, which may be inside
   --  a block that opens the item.
   procedure Place_Pending_Markers (C : in out Layout_Context);

   procedure Add_Inside_Marker_Run
     (C            : in out Layout_Context;
      Marker       : List_Marker_Run;
      Marker_Width : Pixel_Type;
      Marker_Height : Pixel_Type;
      Marker_Gap   : Pixel_Type;
      Style        : Resolved_Style);

   procedure Shift_Line (C : Layout_Context; Delta_Y : Pixel_Type);

   --  Keeps an item, ahead of the content about to be appended, for
   --  every open box that has none on this line.
   --  On a reordered line, content at Level, 0 or more, keeps one more
   --  item for a box whose content on the line so far is at another:
   --  the fragments a box breaks into there are at most its runs of
   --  one level.
   procedure Reserve_Box_Slots (C : in out Layout_Context; Level : Integer := -1);

   --  Content at Run_X starts the fragment of every open box that has
   --  none on this line yet; on a reordered line, at Level.
   procedure Note_Run (C : in out Layout_Context; Run_X : Pixel_Type; Level : Integer := -1);

   --  The innermost open box's entry in Flow.Line_Boxes, 0 for none.
   function Innermost_Box (C : Layout_Context) return Natural;

   --  How far vertical-align moves a run's baseline down from the
   --  line's, for a run Ascent above it and Descent below. The parent's
   --  font is taken from the enclosing block's line metrics.
   function Baseline_Shift
     (C     : Layout_Context;
      Style : Resolved_Style; Ascent, Descent : Pixel_Type) return Pixel_Type;

   function Wrap_Allowed (Style : Resolved_Style) return Boolean;

   function Add_Link_Fragment
     (C      : Layout_Context;
      Geom   : Rectangle;
      Href   : String;
      Hidden : Boolean) return Natural;

   --  Leading spaces a run draws on the far side of its glyphs, it
   --  being shaped against its line's direction: drawn that much
   --  over, they fall between it and the run before it.
   function Lead_Offset (C : Layout_Context; Text : String; Style : Resolved_Style) return Pixel_Type;

   --  Space_Break: Text starts with a space a line may break at,
   --  whether or not Style lets Text itself wrap. Source: where Text
   --  past its first Lead bytes, spaces the run puts before it, starts
   --  in the text node being laid out (Bidi_Source); 0 when it is not
   --  from it. On a reordered line a run takes its characters' levels:
   --  the node's, the pending space's for the Lead bytes and for a
   --  run of spaces, else those Text has as a paragraph of its own.
   procedure Add_Text_Run
     (C           : in out Layout_Context;
      Text        : String;
      Href        : String;
      Style       : Resolved_Style;
      Space_Break : Boolean := False;
      Source      : Natural := 0;
      Lead        : Natural := 0);

   --  Node: the img or svg element, whose level a reordered line
   --  places it by.
   procedure Add_Image_Run
     (C          : in out Layout_Context;
      Img        : Adi.Image.Image_Handle;
      Width      : Pixel_Type;
      Height     : Pixel_Type;
      Href       : String;
      Style      : Resolved_Style;
      Node       : Natural := 0);

   procedure Add_Horizontal_Rule (C : in out Layout_Context; Style : Resolved_Style; Aligned : Descendant_Align);

   --  A word that may break between its characters (CJK) as runs,
   --  each the longest that fits what is left of its line, cut where
   --  it may break: one run per line it takes, and its narrowest
   --  piece what a minimum it is measured for sees.
   procedure Add_Breakable_Word
     (C            : in out Layout_Context;
      Prefix, Word : String;
      Href         : String;
      Style        : Resolved_Style);

   procedure Process_Collapsed_Text
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style);

   --  A forced line break: rendered content, so it commits a pending
   --  margin, and the line it ends is its item's first line box if
   --  nothing came before it.
   procedure Forced_Break (C : in out Layout_Context);

   procedure Process_Pre_Text
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style);

   procedure Process_Pre_Line_Text
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style);

   --  A flex or grid container lays out no lines of its own, so outside
   --  markers waiting for one go beside its top edge, on a line that
   --  is closed without moving down.
   procedure Place_Markers_At_Top (C : in out Layout_Context);

   --  On a reordered line, the isolate initiator Element opens with,
   --  or the PDI it closes with, as a Line_Mark; if it isolates.
   procedure Mark_Isolate (C : in out Layout_Context; Element : Natural; Closing : Boolean)
     with No_Inline;

end Adi.Widget.Html_View.Lines;
