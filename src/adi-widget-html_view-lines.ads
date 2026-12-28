--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.HTML_Floats;
with Adi.Image;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;

--  The lines of one layout: the line being filled and its boxes, where
--  lines start, end and break, and the text, images, markers, rules and
--  link fragments laid out on them.
private package Adi.Widget.Html_View.Lines is

   --  The gap the margins pending make, and the one they would make
   --  with M among them.
   function Pending_Margin (C : Layout_Context) return Pixel_Type;

   function Pending_With (C : Layout_Context; M : Pixel_Type) return Pixel_Type;

   procedure Collapse_Into (C : in out Layout_Context; M : Pixel_Type);

   procedure Set_Pending (C : in out Layout_Context; M : Pixel_Type);

   --  Where the line being filled goes down from: below any margin
   --  still pending above it.
   function Line_Top (C : Layout_Context) return Pixel_Type;

   function Line_Start (C : Layout_Context) return Pixel_Type;
   function Line_End (C : Layout_Context) return Pixel_Type;

   function Has_Line_Content (C : Layout_Context) return Boolean;

   procedure Make_Room (C : in out Layout_Context; Need, Height : Pixel_Type);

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

   --  The line's boxes forgotten, once it is laid out.
   procedure Clear_Line_Boxes (C : in out Layout_Context);

   --  Soft: broken where it may wrap, all that hangs at its end left out
   --  of its width; at a forced break what is past its room alone is.
   procedure Finalize_Line (C : in out Layout_Context; Soft : Boolean := False);

   --  The open boxes up to Upto with an entry in Flow.Line_Boxes, the
   --  outer ones first.
   procedure Join_Line (C : in out Layout_Context; Upto : Natural);

   procedure New_Line (C : in out Layout_Context; Soft : Boolean := False);

   --  Border widths as drawn: a side whose style is none or hidden has
   --  none. Lengths resolve at the content scale.
   function Border_Edges (C : Layout_Context; Style : Resolved_Style) return Edge_Pixels;

   --  Style as a block's panel draws it: border widths the layout
   --  resolved, so the drawn border is the one the content is inset by.
   function Panel_Style
     (Style : Resolved_Style; Border : Edge_Pixels) return Resolved_Style;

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

   function Line_Of (C : in out Layout_Context; Style : Resolved_Style) return Line_Metrics;

   --  What the block's strut gives each line: nothing in quirks and
   --  limited-quirks mode (Quirks Mode 3.4).
   function Strut_Extent (C : Layout_Context) return Line_Extent;

   --  What a box of Style, reaching Above and Below its own baseline,
   --  gives its line, by its vertical-align.
   function Box_Extent
     (C : Layout_Context; Style : Resolved_Style; Above, Below : Pixel_Type) return Line_Extent;

   --  Content of extent By goes on the line, in the inline elements open
   --  around it: the runs on it move down with its baseline.
   procedure Grow_Line (C : in out Layout_Context; By : Line_Extent);

   --  Places the outside markers still waiting for a line on the
   --  current one, each before its own item. CSS puts an outside marker
   --  on its item's first line box, which may be inside a block that
   --  opens the item.
   procedure Place_Pending_Markers (C : in out Layout_Context);

   procedure Add_Inside_Marker_Run
     (C            : in out Layout_Context;
      Marker       : List_Marker_Run;
      Marker_Width : Pixel_Type;
      Marker_Height : Pixel_Type;
      Marker_Gap   : Pixel_Type;
      Style        : Resolved_Style);

   --  Keeps an item, ahead of the content about to be appended, for
   --  every open box that has none on this line.
   --  On a reordered line, content at Level, 0 or more, keeps one more
   --  item for a box whose content on the line so far is at another:
   --  the fragments a box breaks into there are at most its runs of
   --  one level.
   procedure Reserve_Box_Slots (C : in out Layout_Context; Level : Integer := -1);

   --  The boxes open with no fragment on this line yet start one here,
   --  before the start edges of one inside them.
   procedure Start_Boxes (C : in out Layout_Context);

   --  Content at Run_X starts the fragment of every open box that has
   --  none on this line yet; on a reordered line, at Level.
   procedure Note_Run (C : in out Layout_Context; Run_X : Pixel_Type; Level : Integer := -1);

   --  How far vertical-align moves a run's baseline down from the
   --  line's, for a run that reaches Above and Below its own. The
   --  parent's font is taken as the enclosing block's (Flow_State.Strut).
   function Baseline_Shift
     (C     : Layout_Context;
      Style : Resolved_Style; Above, Below : Pixel_Type) return Pixel_Type;

   function Wrap_Allowed (Style : Resolved_Style) return Boolean;

   --  Text on the line as it is, whether it fits or not. Source: where
   --  Text past its first Lead bytes, spaces the run puts before it, starts
   --  in the text node being laid out (Bidi_Source); 0 when it is not
   --  from it. On a reordered line a run takes its characters' levels:
   --  the node's, the pending space's for the Lead bytes and for a
   --  run of spaces, else those Text has as a paragraph of its own.
   --  Advance: the width it takes, a tab's; 0, its own.
   procedure Add_Text_Run
     (C           : in out Layout_Context;
      Text        : String;
      Href        : String;
      Style       : Resolved_Style;
      Source      : Natural := 0;
      Lead        : Natural := 0;
      Advance     : Pixel_Type := 0.0);

   --  The space pending, if any, as a run of its own, in the style of the
   --  text it was written in, before content it is outside of.
   procedure Write_Space (C : in out Layout_Context; Href : String);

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

   --  An atomic inline Outer_W by Outer_H with its margins starts on the
   --  line (CSS 2.1 9.2.2): a pending margin committed; the line broken
   --  before it when it does not fit, a line breaking there when Wraps
   --  (CSS Text 3 5.1), else the space pending before it written in its
   --  own style and in Outer_Link, outside it; the open boxes' items
   --  kept; and an item that draws nothing kept for its margin box, in
   --  A.Slot. Node: the element, whose level a reordered line places it
   --  by, in A.Level.
   procedure Open_Atomic_Run
     (C           : in out Layout_Context;
      A           : in out Atomic_Inline;
      Node        : Positive;
      Outer_W     : Pixel_Type;
      Outer_H     : Pixel_Type;
      Wraps       : Boolean;
      Outer_Link  : String);

   --  The atomic inline A opened, its content laid out after A.Slot with
   --  its margin box's corner at From_X, From_Y, goes on the line by
   --  its baseline, Ascent below its margin box's top, and Style's
   --  vertical-align, as an image does, the line as tall as it needs;
   --  its content moves to where it is put. A line may break after it
   --  when Wraps.
   procedure Close_Atomic_Run
     (C              : in out Layout_Context;
      A              : Atomic_Inline;
      Outer_W        : Pixel_Type;
      Outer_H        : Pixel_Type;
      From_X, From_Y : Pixel_Type;
      Ascent         : Pixel_Type;
      Style          : Resolved_Style;
      Wraps          : Boolean);

   --  An inline replaced img or svg, its picture Width by Height inside
   --  Insets, its padding and border, and Margins: an atomic inline
   --  (Open_Atomic_Run, Close_Atomic_Run), its baseline its margin box's
   --  bottom (CSS 2.1 10.8.1). Its border box is a panel when it paints
   --  (Replaced_Items); without edges or margins, the picture is the
   --  run's own item. Node: the element, whose level a reordered line
   --  places it by. Without an image, it has a picture item only with
   --  Keep_Empty: an img's box waiting for its image.
   procedure Add_Replaced_Run
     (C          : in out Layout_Context;
      Img        : Adi.Image.Image_Handle;
      Width      : Pixel_Type;
      Height     : Pixel_Type;
      Insets     : Edge_Pixels;
      Margins    : Edge_Pixels;
      Href       : String;
      Style      : Resolved_Style;
      Node       : Positive;
      Keep_Empty : Boolean := False);

   --  A block-level replaced img or svg, its picture Width by Height
   --  inside Insets, its padding and border, and Margins: on lines of
   --  its own, its margins collapsing as a block's, auto ones sharing
   --  the room left (CSS 2.1 10.3.4); no line box. In an item's flow,
   --  Margins are zero: the item's box is its border box. Keep_Empty as
   --  for Add_Replaced_Run.
   procedure Add_Block_Image
     (C          : in out Layout_Context;
      Img        : Adi.Image.Image_Handle;
      Width      : Pixel_Type;
      Height     : Pixel_Type;
      Insets     : Edge_Pixels;
      Margins    : Edge_Pixels;
      Href       : String;
      Style      : Resolved_Style;
      Aligned    : Descendant_Align;
      Keep_Empty : Boolean := False);

   --  The min- and max-content widths of Text in Style laid out alone,
   --  as Process_Text_Node lays it out: broken where it breaks (white
   --  space that wraps, Line_Breaks' opportunities inside a word, a
   --  preserved newline), each run measured as it is laid out, so a box
   --  of those widths holds the text as laid out.
   procedure Text_Widths
     (C            : Layout_Context;
      Text         : String;
      Style        : Resolved_Style;
      Min_W, Max_W : out Pixel_Type);

   procedure Process_Collapsed_Text
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style);

   --  A forced line break: rendered content, so it commits a pending
   --  margin, and the line it ends is its item's first line box if
   --  nothing came before it.
   --  At_Place: the br, or where the newline is in the text node laid out, of
   --  style Style.
   procedure Forced_Break (C : in out Layout_Context; At_Place : Text_Position; Style : Resolved_Style);

   --  Element, a wbr: a line may break there, whatever its white space. Or a
   --  br: a forced break, whatever its style but display none
   --  or contents, on a line as high as its font and line-height ask, what
   --  follows below the floats its clear names.
   procedure Lay_Out_Break (C : in out Layout_Context; Element : Positive; Parent_Style : Resolved_Style)
     with No_Inline;

   --  Text whose newlines are kept.
   procedure Process_Pre_Text
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style);

   --  The layout's path (Layout_Types.Path_Entry): State's children, of
   --  Element, entered as Kind; the child the walk is at among them; and
   --  State left, with what was entered after it. Out of line, so that
   --  the walk's recursion keeps nothing of theirs in its frames.
   procedure Push_Path
     (C       : in out Layout_Context;
      State   : Element_State_Access;
      Element : Positive;
      Kind    : Path_Kind)
     with No_Inline;

   procedure Path_At (C : in out Layout_Context; Kid : Positive)
     with No_Inline;

   procedure Pop_Path (C : in out Layout_Context; State : Element_State_Access)
     with No_Inline;

   --  A flex or grid container lays out no lines of its own, so outside
   --  markers waiting for one go beside its top edge, on a line that
   --  is closed without moving down.
   procedure Place_Markers_At_Top (C : in out Layout_Context);

   --  On a reordered line, the isolate initiator Element opens with,
   --  or the PDI it closes with, as a Line_Mark; if it isolates.
   procedure Mark_Isolate (C : in out Layout_Context; Element : Natural; Closing : Boolean)
     with No_Inline;

end Adi.Widget.Html_View.Lines;
