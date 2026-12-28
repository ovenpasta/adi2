--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Generic_Array_Sort;
with Ada.Containers.Hashed_Maps;
with Ada.Containers.Hashed_Sets;
with Ada.Containers.Ordered_Maps;
with Ada.Containers.Ordered_Sets;
with Ada.Finalization;
with Ada.Strings.Unbounded.Hash;
with Ada.Unchecked_Deallocation;
with Adi.Bidi_Data;
with Adi.Capped;
with Adi.Grid_Placement;
with Adi.Heap_Arrays;
with Adi.HTML_Floats;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;

--  Layout_Document's types, at library level rather than in its frame,
--  where an instance or an access type would hold its dispatch tables.
private package Adi.Widget.Html_View.Layout_Types is

   --  Arrays a document sizes, held on the heap.
   type Flag_Array is array (Positive range <>) of Boolean;
   package Heap_Flags is new Adi.Heap_Arrays (Boolean, Flag_Array, False);
   type Index_Array is array (Positive range <>) of Natural;
   package Heap_Indices is new Adi.Heap_Arrays (Natural, Index_Array, 0);
   package Heap_Pixels is new Adi.Heap_Arrays
     (Pixel_Type, Adi.Layout_Util.Pixel_Array, 0.0);
   package Heap_Rectangles renames Adi.Grid_Placement.Heap_Rectangles;
   package Heap_Flex_Infos is new Adi.Heap_Arrays
     (Flex_Child_Info, Flex_Child_Info_Array, (others => <>));
   package Heap_Flex_Lines is new Adi.Heap_Arrays
     (Flex_Line_Range, Flex_Line_Array, (others => <>));

   --  A table's rows, as layout reads them. Here rather than in the
   --  layout, whose frame would hold the instance's dispatch table.
   type Row_Record is record
      Element : Positive;
      Style   : Resolved_Style;
      --  Its row group in the table's Groups, 0 for none; kept only
      --  where borders collapse, or the group has a height.
      Group   : Natural := 0;
   end record;

   package Row_Vectors is new Ada.Containers.Vectors (Positive, Row_Record);
   package Row_Lists is new Adi.Capped.Vectors (Row_Vectors, Max_Table_Rows);

   --  A table's cells, as layout reads them. Half: where borders
   --  collapse, half of the widest border on each of its sides, which
   --  it is inset by.
   type Table_Cell is record
      Element            : Positive;
      Row_Element        : Positive;
      Row_Style          : aliased Resolved_Style;
      Style              : Resolved_Style;
      Row, Col           : Positive := 1;
      Row_Span, Col_Span : Positive := 1;
      Min_W, Max_W       : Pixel_Type := 0.0;
      Content_H          : Pixel_Type := 0.0;
      Half               : Edge_Pixels := Zero_Edges;
   end record;

   package Table_Cell_Vectors is new Ada.Containers.Vectors (Positive, Table_Cell);

   --  A table's columns and rows as layout sizes them: each column's
   --  narrowest and widest content, its width and start, the spacing
   --  before it, and whether a single cell declares its width, and as a
   --  percentage; each row's height and start, whether a height is
   --  declared for it, its own, a single-row cell's or its group's, the
   --  height a percentage asks for, and what percentage heights in it
   --  are of, negative for none.
   type Table_Sizes (Cols, Rows : Positive) is limited record
      Col_Min, Col_Max, Col_W, Col_X, Col_Gap : Heap_Pixels.Holder (1, Cols);
      Declared, Pct_Col              : Heap_Flags.Holder (1, Cols);
      Row_H, Row_Y, Row_Want, Row_Of : Heap_Pixels.Holder (1, Rows);
      Row_Set                        : Heap_Flags.Holder (1, Rows);
   end record;

   type Table_Sizes_Access is access Table_Sizes;
   procedure Free is new Ada.Unchecked_Deallocation (Table_Sizes, Table_Sizes_Access);

   --  The border a segment of a collapsed table's grid lines takes, as
   --  it is drawn: its width, style and color, the color currentColor
   --  stands for, and its element's opacity and visibility.
   type Edge_Choice is record
      Width   : Pixel_Type := 0.0;
      Kind    : Border_Style_Kind := None_Style;
      Color   : Color_Value := Default_Border_Color;
      Text    : Color_Value := Default_Color;
      Opacity : Opacity_Value := Default_Opacity;
      Visible : Boolean := True;
   end record;

   type Edge_Choice_Array is array (Positive range <>) of Edge_Choice;
   package Heap_Edge_Choices is new Adi.Heap_Arrays
     (Edge_Choice, Edge_Choice_Array, (others => <>));

   --  Panels whose top Y was tentatively set while a margin was still
   --  pending. Their Geometry.Y is rewritten to the committed Y when
   --  Flush_Pending_Margin actually advances Y.
   package Pending_Top_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Positive);

   type List_Marker_Kind is (No_Marker, Text_Marker, Image_Marker);

   type List_Marker_Run (Kind : List_Marker_Kind := No_Marker) is record
      case Kind is
         when No_Marker =>
            null;
         when Text_Marker =>
            Text : Unbounded_String := Null_Unbounded_String;
         when Image_Marker =>
            Img : Adi.Image.Image_Handle := Adi.Image.Null_Image_Handle;
      end case;
   end record;

   type List_Context is record
      Node_Index  : Positive := 1;
      Ordered     : Boolean := False;
      Next_Number : Integer := 1;
   end record;

   package List_Context_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => List_Context);

   type Line_Run_Record is record
      Item_Index : Positive := 1;
      Link_Index : Natural := 0;
      --  vertical-align: top or bottom place the run against the
      --  finished line; it is Height tall.
      --  Its item's top is Lead below its own, a text's by its half-leading.
      Align      : Vertical_Align_Value := VA_Baseline;
      Height     : Pixel_Type := 0.0;
      Lead       : Pixel_Type := 0.0;
      --  An outside list marker, which sits beside the line rather than
      --  in it, where it was put.
      Marker     : Boolean := False;
      --  In a block whose lines are reordered (Flow_State.Bidi_Block):
      --  its bidi level, and the innermost inline box around it on the
      --  line, an index into Flow_State.Line_Boxes, 0 for none.
      Level      : Bidi_Level := 0;
      Box        : Natural := 0;
      --  Room it takes past its end, in its level's direction: an inside
      --  list marker's gap.
      Gap        : Pixel_Type := 0.0;
      --  An atomic inline's margin box, its item drawing nothing: the
      --  items after it to Last_Item (0 for none), and the links and
      --  absolutely positioned elements from First_ to Last_, are its
      --  content, which moves with it.
      Atomic         : Boolean := False;
      Last_Item      : Natural := 0;
      First_Link     : Positive := 1;
      Last_Link      : Natural := 0;
      First_Absolute : Positive := 1;
      Last_Absolute  : Natural := 0;
   end record;

   package Line_Run_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Line_Run_Record);

   --  Normal_Sizing lays out for real. The other two are trial passes
   --  that only measure how far content reaches (Flow_State.Extent):
   --  at zero width for the min-content size, at unbounded width for
   --  the max-content size.

   --  An outside list marker: it ends Gap before its item's border box,
   --  which starts Inset before its content, at Own; or as much further
   --  in as a float beside the item starts its line, at Edge. Clip and
   --  Layer: those open around the item's content, 0 for none.
   type Pending_Marker is record
      Marker : List_Marker_Run;
      Width  : Pixel_Type := 0.0;
      Height : Pixel_Type := 0.0;
      Gap    : Pixel_Type := 0.0;
      Inset  : Pixel_Type := 0.0;
      Own    : Pixel_Type := 0.0;
      Edge   : Pixel_Type := 0.0;
      Clip   : Natural := 0;
      Layer  : Natural := 0;
      Style  : Resolved_Style;
   end record;

   package Pending_Marker_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Pending_Marker);

   --  An inline element with a box: one that draws a background or a
   --  border or has edges at its sides, or a link's padded or bordered
   --  element, whose box is in the link's hit area. Its line fragments
   --  sit on the baseline, as tall as its font (Line) with its vertical
   --  padding and border.
   type Inline_Box is record
      Style   : Resolved_Style;
      Drawn   : Boolean := True;
      --  The link it is in, and that link's a element; "" and 0 when
      --  none. For a shown summary's box, the summary.
      Href    : Unbounded_String;
      Node    : Natural := 0;
      --  It is a shown summary's box, which answers clicks.
      Toggles : Boolean := False;
      Border  : Edge_Pixels := Zero_Edges;
      Padding : Edge_Pixels := Zero_Edges;
      Line    : Line_Metrics;
      --  How far vertical-align moves it down.
      Lowered : Pixel_Type := 0.0;
      --  Where its fragment on the current line starts; negative
      --  until its content reaches the line.
      Frag_X  : Pixel_Type := -1.0;
      --  No fragment of it is on an earlier line.
      First   : Boolean := True;
      --  The item kept for its fragment on the current line, ahead of
      --  the fragment's content so it draws beneath it; 0 while none.
      Slot    : Natural := 0;
      --  Its start margin, and its start border and padding.
      Lead, Edge  : Pixel_Type := 0.0;
      --  Any of its content is laid out.
      Has_Content : Boolean := False;
      --  Its entry in Document_Layout.Strips once a line breaks it, 0
      --  where it has no images or its lines are rtl or reordered.
      Strip       : Natural := 0;
      --  A wrap is moving it, start edge and all, to the next line.
      Carry       : Boolean := False;
      --  The relative range open around it.
      Shift       : Natural := 0;
      --  vertical-align: top or bottom put it against the line's edge.
      Align       : Vertical_Align_Value := VA_Baseline;
      --  The layer open around it, which paints its fragments, and
      --  whether that layer is its own element's.
      Layer       : Natural := 0;
      Own_Layer   : Boolean := False;
      --  Reordered lines (Flow_State.Bidi_Block): its margins; its
      --  parent's direction is rtl, so its right edges are its start
      --  ones; its entry in Flow_State.Line_Boxes, 0 while it has none
      --  on the line; and the level its last kept item was for, the next
      --  content at another level keeping one more.
      Margin      : Edge_Pixels := Zero_Edges;
      Parent_RTL  : Boolean := False;
      Line_Box    : Natural := 0;
      Slot_Level  : Integer := -1;
   end record;

   --  A box's fragments are drawn, or answer clicks.
   function Shows (B : Inline_Box) return Boolean is
     (B.Drawn or else B.Toggles or else Length (B.Href) > 0);

   package Inline_Box_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Inline_Box);

   --  An inline box on a line being reordered: what the line's visual
   --  order places its edges and fragments by. Has_Start: its start
   --  edges are on this line, its first; Has_End: its end edges, it
   --  closing on it. Run_Pos: the runs on the line before it joined, for
   --  one with nothing in it on the line, placed as a run of no width.
   type Line_Box is record
      Box       : Inline_Box;
      Parent    : Natural := 0;
      Run_Pos   : Natural := 0;
      Has_Start : Boolean := False;
      Has_End   : Boolean := False;
      --  Its item kept for this line, 0 for none.
      Primary   : Natural := 0;
      --  Its place among the marks and boxes joining the line.
      Seq       : Natural := 0;
   end record;

   package Line_Box_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Line_Box);

   --  An item kept for a fragment of the box Owner (an index into the
   --  line's boxes), past its first: content at another level.
   type Line_Slot is record
      Owner : Positive := 1;
      Slot  : Positive := 1;
   end record;

   package Line_Slot_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Line_Slot);

   --  An isolate initiator or PDI an inline element puts on a reordered
   --  line: no width, but a level that takes part in the line's order.
   --  Run_Pos: the runs on the line before it; Seq: its place among the
   --  marks and boxes joining the line.
   type Line_Mark is record
      Run_Pos : Natural := 0;
      Seq     : Natural := 0;
      Level   : Bidi_Level := 0;
   end record;

   package Line_Mark_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Line_Mark);

   --  A run, or an empty box, on a line being reordered: Run indexes the
   --  line's runs, 0 for the empty Box.
   type Line_Atom is record
      Run   : Natural := 0;
      Box   : Natural := 0;
      Width : Pixel_Type := 0.0;
      Level : Bidi_Level := 0;
      --  Of Width, the run's Gap.
      Gap   : Pixel_Type := 0.0;
   end record;

   package Line_Atom_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Line_Atom);

   --  What reordering a line keeps of each of its boxes: the visual
   --  places of its first and last atom, its own atoms and inner boxes,
   --  whether a fragment of it is open and where, and the items it has
   --  used of the ones it kept past its first.
   type Box_Walk is record
      Min_P       : Natural := Natural'Last;
      Max_P       : Natural := 0;
      --  Those of its runs alone; Run_Max 0 for none.
      Run_Min     : Natural := Natural'Last;
      Run_Max     : Natural := 0;
      Own, Kids   : Natural := 0;
      Open        : Boolean := False;
      X1          : Pixel_Type := 0.0;
      Has_Left    : Boolean := False;
      Primary_Used : Boolean := False;
      Extra_First : Natural := 0;
      Extra_Count : Natural := 0;
      Extra_Used  : Natural := 0;
   end record;

   package Box_Walk_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Box_Walk);

   --  A text node's or an atomic inline's resolved bidi levels: from
   --  First in the layout's level store, one per byte of its text (one
   --  for an atomic inline), each the level of the character holding it,
   --  plus Bidi_RTL_Para when its paragraph is right-to-left. 0: none.
   --  For a block, whether its inline content was read, whether its
   --  lines are reordered, and its first paragraph's level.
   type Bidi_Node is record
      First    : Natural := 0;
      Prepared : Boolean := False;
      Bidi     : Boolean := False;
      Para     : Bidi_Level := 0;
      --  For an inline element whose unicode-bidi isolates, First is the
      --  level of the isolate initiator it opens with, Close_At that of
      --  the PDI it closes with; 0: none.
      Close_At : Natural := 0;
   end record;

   package Bidi_Node_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Bidi_Node);

   package Code_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Adi.Bidi_Data.Code_Point,
      "=" => Adi.Bidi_Data."=");

   --  A text node or an atomic inline read into a block's bidi text, and
   --  its first character there.
   type Bidi_Part_Kind is (Text_Part_Kind, Atomic_Part, Isolate_Open, Isolate_Close);

   type Bidi_Part is record
      Node  : Positive := 1;
      First : Positive := 1;
      Kind  : Bidi_Part_Kind := Text_Part_Kind;
   end record;

   package Bidi_Part_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Bidi_Part);

   --  An element open while a block's inline content is read: its
   --  children and the next one, its style, and the bidi controls its
   --  unicode-bidi opens and closes it with (CSS Writing Modes 3, 2.4.2),
   --  0 for none.
   type Bidi_Frame is record
      Children         : Node_Index_Vectors.Vector;
      Next             : Positive := 1;
      --  The element, when it isolates; else 0.
      Isolates         : Natural := 0;
      Style            : Resolved_Style;
      Open_1, Open_2   : Natural := 0;
      Close_1, Close_2 : Natural := 0;
      --  Its controls are open in the paragraph being read: not when a
      --  break left them out past Max_Bidi_Reopened.
      Opened           : Boolean := True;
   end record;

   package Bidi_Frame_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Bidi_Frame);

   --  A fragment of an inline box on the current line, drawn once the
   --  line's baseline is final. The side edges are on its first and
   --  last fragments only.
   type Box_Fragment is record
      Box       : Inline_Box;
      Slot      : Natural := 0;
      X1, X2    : Pixel_Type := 0.0;
      Has_Left  : Boolean := True;
      Has_Right : Boolean := True;
   end record;

   package Box_Fragment_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Box_Fragment);

   --  How far a line, or a box on it, reaches above and below its
   --  baseline, and the tallest boxes vertical-align puts against the
   --  line's top and bottom: they grow it away from that edge.
   --  A line nothing is on yet holds Nothing where the block's own font
   --  gives it no height.
   type Line_Extent is record
      Above, Below : Pixel_Type := -Max_Length_Px;
      Top, Bottom  : Pixel_Type := 0.0;
   end record;

   Nothing : constant Line_Extent := (others => <>);

   function Height (E : Line_Extent) return Pixel_Type is
     (Pixel_Type'Max (E.Above + E.Below, Pixel_Type'Max (E.Top, E.Bottom)));

   --  Where E's baseline is below its top.
   function Baseline (E : Line_Extent) return Pixel_Type is
     (if E.Above = Nothing.Above then 0.0
      elsif E.Bottom > E.Top then Pixel_Type'Max (E.Above, E.Bottom - E.Below)
      else E.Above);

   function Union (A, B : Line_Extent) return Line_Extent is
     (Above  => Pixel_Type'Max (A.Above, B.Above),
      Below  => Pixel_Type'Max (A.Below, B.Below),
      Top    => Pixel_Type'Max (A.Top, B.Top),
      Bottom => Pixel_Type'Max (A.Bottom, B.Bottom));

   --  The flow cursor, in one record so it can be saved and restored
   --  whole. Document space: the origin is the top-left of the
   --  content box and the scroll offset is not in it. Emit_Items
   --  places the result where the widget currently is and however
   --  far it is scrolled, which is what lets one layout outlive both.
   type Flow_State is record
      Block_Left  : Pixel_Type := 0.0;
      Block_Right : Pixel_Type := 0.0;
      X : Pixel_Type := 0.0;
      Y : Pixel_Type := 0.0;

      --  The block's own font: its lines' strut (CSS 2.1 10.8.1), and
      --  what vertical-align takes as the parent's.
      Strut        : Line_Metrics;
      --  The inline elements open around the content: on each line they
      --  have content on. And the line being filled.
      Open_Inlines : Line_Extent;
      Current_Line : Line_Extent;
      Current_Line_Align   : Text_Align_Value := Text_Start;
      --  The block's direction is rtl: its lines run from the right.
      Current_Line_RTL     : Boolean := False;
      Pending_Space : Boolean := False;
      --  Where the document's own collapsed space was that no run has
      --  yet: kept over a line's end, for the one after to have. Where
      --  the document parts the lines, its text has a break instead.
      Space_At      : Text_Position;

      --  Vertical margin collapsing: the margins pending, adjacent ones
      --  and those reaching through transparent parents, as the largest
      --  positive and the most negative of them, whose sum is the gap.
      Pending_Pos : Pixel_Type := 0.0;
      Pending_Neg : Pixel_Type := 0.0;

      Pending_Tops : Pending_Top_Vectors.Vector;
      Line_Runs    : Line_Run_Vectors.Vector;

      --  Right margins and padding of the open blocks, from the line's
      --  right edge out to the box being laid out.
      Right_Inset : Pixel_Type := 0.0;
      --  The furthest any content reached, right insets included.
      Extent      : Pixel_Type := 0.0;
      Sizing      : Sizing_Mode := Normal_Sizing;
      --  What a flex or grid item's own percentage margins and
      --  padding resolve against: its container's width. Negative
      --  outside Lay_Out_Item.
      Item_Base   : Pixel_Type := -1.0;
      --  The item's border-box height when what places it decided one
      --  (an absolutely positioned box's, CSS 2.1 10.6.4): definite for
      --  its own content. Negative when its content decides.
      Item_Def_H  : Pixel_Type := -1.0;
      --  A border-box height the item has all the same, not definite: a
      --  flex container lays its own items out in no less.
      Item_Min_H  : Pixel_Type := 0.0;
      --  The item is measured as if its declared height were auto.
      Item_Auto_H : Boolean := False;

      --  Outside list markers waiting for the first line their items
      --  put content on.
      Pending_Markers : Pending_Marker_Vectors.Vector;

      --  The inline boxes open around the content, innermost last,
      --  and the fragments the current line has closed.
      Open_Boxes     : Inline_Box_Vectors.Vector;
      Line_Fragments : Box_Fragment_Vectors.Vector;
      --  The line's content ends in a space, which a following one
      --  collapses into.
      Ends_In_Space  : Boolean := False;
      --  What the preserved spaces and tabs it ends with take, which
      --  hang there (CSS Text 3, 4.1.3): in X, but no part of the width
      --  the line is aligned by or its content reaches.
      Hang           : Pixel_Type := 0.0;
      --  The pending space was written where lines may wrap: a line
      --  may break at it whatever follows it.
      Space_Breaks   : Boolean := True;
      --  The style of the text it was written in, once that text ends.
      Space_Style    : Resolved_Style;
      --  A space a line may break at was written as a run of its own,
      --  ahead of an inline box, or a wbr: the next content may start a
      --  line.
      Break_Next     : Boolean := False;
      --  Its last content is where lines wrap, or an element that ended
      --  after it is: a line may break there, where the text does.
      Wraps_After    : Boolean := False;

      --  The floats of the block formatting context being laid out.
      Floats         : Adi.HTML_Floats.Float_Area;

      --  The block's paragraphs are resolved by the bidi algorithm: each
      --  line is reordered by its runs' levels. The paragraph's level,
      --  the level of the pending space, and the inline boxes on the
      --  line with the items they keep past their first.
      Bidi_Block  : Boolean := False;
      Bidi_Para   : Bidi_Level := 0;
      Space_Level : Bidi_Level := 0;
      Line_Boxes  : Line_Box_Vectors.Vector;
      Line_Slots  : Line_Slot_Vectors.Vector;
      Line_Marks  : Line_Mark_Vectors.Vector;
      Line_Seq    : Natural := 0;

      --  The baselines of its first and last line boxes, and of the flex,
      --  grid and table containers in it: what an atomic inline laid out
      --  in it is aligned by. None while Has_Base is False.
      Has_Base    : Boolean := False;
      First_Base  : Pixel_Type := 0.0;
      Last_Base   : Pixel_Type := 0.0;
   end record;

   --  The flex or grid container an absolute is a child of, if its
   --  parent is one: its style, its panel, and its padding and border.
   --  Its content box is read from the panel when its absolutes are laid
   --  out, after anything that sizes the panel late.
   type Aligning_Parent (Is_Set : Boolean := False) is record
      case Is_Set is
         when True =>
            Style  : Resolved_Handle;
            Panel  : Positive;
            Insets : Edge_Pixels;
         when False =>
            null;
      end case;
   end record;

   --  Absolutely positioned elements, out of the flow and laid out
   --  after it, over it: each with where the flow would have put it and
   --  its containing block, an index into Containing or 0 for the view.
   --  A block-level one met in an rtl block is put there by its right
   --  edge, Static_Right (CSS 2.1 10.3.7); a flex or grid container's
   --  child, where Container aligns it: in the container's content box,
   --  whose corner is Static_X, Static_Y (CSS Flexbox 4.1), or in its
   --  area where that grid is its containing block (CSS Grid 9.2).
   type Absolute_Entry is record
      Element      : Positive;
      Parent_Style : Resolved_Style;
      Link         : Unbounded_String;
      Static_X     : Pixel_Type := 0.0;
      Static_Y     : Pixel_Type := 0.0;
      Static_RTL   : Boolean := False;
      Static_Right : Pixel_Type := 0.0;
      Container    : Aligning_Parent;
      Block        : Natural := 0;
      --  Its grid area where Block is a grid container: its sides from
      --  the corner of the padding box, Pixel_Type'Last for that box's
      --  own (CSS Grid 9.1).
      Area         : Edge_Pixels := (others => Pixel_Type'Last);
      --  The a element whose content is being laid out, or 0.
      Link_Node    : Natural := 0;
      --  Its entry in Layers, made where the flow met it.
      Layer        : Natural := 0;
      --  The containing block of a fixed box in it, 0 for the view.
      Fixed_Block  : Natural := 0;
   end record;

   package Absolute_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Absolute_Entry);

   --  A positioned or transformed block: its panel, its border, and the
   --  relative offsets open around it, which move it once the layout is
   --  done.
   --  Its padding box is read from the panel when its absolutes are
   --  laid out, after anything that sizes the panel late.
   type Containing_Block is record
      Panel  : Positive := 1;
      Border : Edge_Pixels := Zero_Edges;
      DX, DY : Pixel_Type := 0.0;
      RTL    : Boolean := False;
      --  The innermost clip at it or around it: what clips the
      --  absolutes it contains.
      Clip   : Natural := 0;
      --  Transformed, so fixed boxes are of it too.
      Fixed  : Boolean := False;
   end record;

   package Containing_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Containing_Block);

   --  Each float's items, which paint above the in-flow blocks around
   --  it once the layout is done.
   type Item_Range is record
      First, Last : Positive := 1;
   end record;

   package Item_Range_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Item_Range);

   --  An element painted apart from the content around it (CSS 2.1
   --  Appendix E): a positioned box, or one making a stacking context.
   type Paint_Layer is record
      Element : Positive := 1;
      --  The layer open around it where the flow met it, 0 for the
      --  document.
      Parent  : Natural := 0;
      --  Its items and links, layers inside it among them; none while
      --  Last < First.
      First_Item, Last_Item : Natural := 0;
      First_Link, Last_Link : Natural := 0;
      --  Its stack level, 0 for auto, and whether it makes a stacking
      --  context.
      Level   : Integer := 0;
      Context : Boolean := False;
      --  Its translation (Resolved_Style's), Font the px of its em, and
      --  the panel whose border box percentages are of, 0 once Move is
      --  known. Move, how far it goes; from Resolve_Moves on, with the
      --  layers around it.
      Translation : Value_Ref := No_Value_Ref;
      Font        : Pixel_Type := 0.0;
      Panel       : Natural := 0;
      Move        : Point := (0.0, 0.0);
   end record;

   package Paint_Layer_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Paint_Layer);

   --  An item painted by a layer other than the one whose range it is
   --  in: Layer's own background (Background), which paints beneath
   --  its negative levels, or a fragment of an inline box of an outer
   --  layer kept while an inner one was open. Layer 0 is the document.
   type Owned_Item is record
      Item       : Positive := 1;
      Layer      : Natural := 0;
      Background : Boolean := False;
   end record;

   package Owned_Item_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Owned_Item);

   --  The order (CSS Flexbox 5.4) of the flex and grid items whose order
   --  is not 0, by element.
   package Item_Order_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type => Positive, Element_Type => Integer);

   --  A layer sorted by Major, then Minor.
   type Paint_Key is record
      Major : Integer := 0;
      Minor : Natural := 0;
      Layer : Natural := 0;
   end record;

   function "<" (L, R : Paint_Key) return Boolean is
     (L.Major < R.Major or else (L.Major = R.Major and then L.Minor < R.Minor));

   type Paint_Key_Array is array (Positive range <>) of Paint_Key;
   package Heap_Paint_Keys is new Adi.Heap_Arrays (Paint_Key, Paint_Key_Array, (others => <>));
   procedure Sort_Paint_Keys is new Ada.Containers.Generic_Array_Sort
     (Positive, Paint_Key, Paint_Key_Array);

   --  A relatively positioned element's items and links, moved by its
   --  offset once the layout is done; and the sum of the offsets open
   --  around the flow, which what is placed later must take on.
   type Shift_Entry is record
      First_Item, Last_Item : Natural := 0;
      First_Link, Last_Link : Natural := 0;
      DX, DY                : Pixel_Type := 0.0;
      --  The entry open around it, and whether its range is closed.
      Parent                : Natural := 0;
      Closed                : Boolean := False;
   end record;

   package Shift_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Shift_Entry);

   --  A block that clips what overflows it, on one axis or both: its
   --  panel and border, and the items and links inside it. Applied
   --  once everything has moved, the panel with the rest.
   type Clip_Entry is record
      Panel                 : Positive := 1;
      Border                : Edge_Pixels := Zero_Edges;
      Clip_X, Clip_Y        : Boolean := True;
      First_Item, Last_Item : Natural := 0;
      First_Link, Last_Link : Natural := 0;
      --  The items of the outside markers of the items it opens, which
      --  it does not clip.
      First_Free, Last_Free : Natural := 0;
      --  The clip open around it, or 0.
      Parent                : Natural := 0;
   end record;

   package Clip_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Clip_Entry);

   --  A table with captions: its panel, laid out as its wrapper's box, and
   --  the room its captions take in it above and below the table's box,
   --  which the panel ends as (CSS 2.1 17.4).
   type Caption_Room is record
      Panel        : Positive := 1;
      Above, Below : Pixel_Type := 0.0;
   end record;

   package Caption_Room_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Caption_Room);

   --  One flex or grid item: an element child, or a run of text and
   --  breaks among the children of Holder (the container when 0), First
   --  to Last. Held in an element of display: contents, it inherits
   --  from that element's style and is in its link.
   type Item_Source is record
      Element     : Natural := 0;
      First, Last : Positive := 1;
      Holder      : Natural := 0;
      --  The holder's style, interned; unset while Holder is 0.
      Held_Style  : Resolved_Handle := Default_Handle;
      Held_Link   : Unbounded_String;
   end record;

   package Item_Source_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Item_Source);

   type Flow_State_Access is access Flow_State;

   procedure Free is new Ada.Unchecked_Deallocation (Flow_State, Flow_State_Access);

   --  What a trial undoes: how long what layout makes was before it,
   --  the positioned blocks among it, and the list contexts open.
   type Trial_Marks is record
      Items, Links, Absolutes, Containing, Floats, Atomics, Shifts, Clips, Masks, Layers, Owned,
      Captions, Targets :
        Ada.Containers.Count_Type := 0;
      Lists    : List_Context_Vectors.Vector;
   end record;

   --  Image sources without an image, and whether they failed.
   package Absent_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type        => Unbounded_String,
      Element_Type    => Boolean,
      Hash            => Ada.Strings.Unbounded.Hash,
      Equivalent_Keys => "=");

   package Source_Sets is new Ada.Containers.Hashed_Sets
     (Element_Type        => Unbounded_String,
      Hash                => Ada.Strings.Unbounded.Hash,
      Equivalent_Elements => "=");

   package Trial_Key_Sets is new Ada.Containers.Ordered_Sets (Trial_Key);

   type Trial_State;
   type Trial_State_Access is access Trial_State;

   --  What a trial keeps while its item is laid out: on the heap. Seen
   --  and Used hold R.Unloaded and R.Uses, for a lookup; Outer is the
   --  trial open around it, or null.
   type Trial_State is record
      Key   : Trial_Key;
      Marks : Trial_Marks;
      R     : Trial_Result;
      Seen  : Source_Sets.Set;
      Used  : Trial_Key_Sets.Set;
      Outer : Trial_State_Access;
   end record;

   procedure Free is new Ada.Unchecked_Deallocation (Trial_State, Trial_State_Access);

   --  What a replaced element has of its own size (CSS Images 3 4.1):
   --  a natural width, a natural height, 0 where it has none, and a
   --  natural ratio, width over height, 0 for none.
   type Natural_Size is record
      W, H  : Pixel_Type := 0.0;
      Ratio : Pixel_Type := 0.0;
   end record;

   --  What an img or svg is laid out as (Replaced.Classify).
   --  Not_Replaced: not an img or svg. Picture: a replaced box drawing
   --  Img, none for an empty box. Fallback: an img without an image laid
   --  out as a box of its own holding Content, an inline-block when its
   --  display is inline, a block otherwise.
   type Box_Mode is (Not_Replaced, Picture, Fallback);

   --  A fallback's content: its alt text, or nothing.
   type Fallback_Content is (Alt_Text, No_Content);

   type Replaced_Box is record
      Mode    : Box_Mode := Not_Replaced;
      Img     : Adi.Image.Image_Handle := Adi.Image.Null_Image_Handle;
      Nat     : Natural_Size;
      Content : Fallback_Content := No_Content;
      --  A fallback box of a declared size: its content is clipped to
      --  its padding box, its layout as it is.
      Clip    : Boolean := False;
      --  A replaced box of its size holding its alt text: its baseline
      --  its margin box's bottom.
      Sized_Alt : Boolean := False;
   end record;

   --  What a flex or grid container learns about each of its items
   --  before it places them.
   type Item_Measure is record
      Style       : aliased Resolved_Style;
      --  What the solver places the item by.
      Margin      : Edge_Pixels := Zero_Edges;
      --  What the item's own flow places it by: a replaced item places
      --  nothing, and hr keeps its margins in its own flow.
      Flow_Margin : Edge_Pixels := Zero_Edges;
      --  A replaced img or svg (Replaced.Classify): it fills the box
      --  the container gives it. Nat: its natural size.
      Replaced    : Boolean := False;
      Nat         : Natural_Size;
      --  An img's fallback box, and what it holds.
      Fallback    : Boolean := False;
      Content     : Fallback_Content := No_Content;
      --  Its padding and border (Layout_Boxes.Box_Insets): what a
      --  content-box size leaves out, and the least its border box is.
      Insets      : Edge_Pixels := Zero_Edges;
      Min_C       : Pixel_Type := 0.0;
      Max_C       : Pixel_Type := 0.0;
      --  Its declared border-box sizes.
      Decl_W      : Pixel_Type := Pixel_Type'Last;
      Decl_H      : Pixel_Type := Pixel_Type'Last;
      --  The narrowest it can be whatever its sizes say: a table's
      --  content minimum, else 0.
      Least_W     : Pixel_Type := 0.0;
   end record;

   type Item_Measure_Array is array (Positive range <>) of Item_Measure;

   --  An item's measured style, read while it is laid out.
   type Style_Ref is access constant Resolved_Style;

   --  What a flex container keeps while its items are measured and
   --  laid out: on the heap.
   type Flex_State (Count : Natural) is limited record
      Dir        : Flex_Direction_Value := Row;
      Is_Row     : Boolean := True;
      Left       : Pixel_Type := 0.0;
      Avail      : Pixel_Type := 0.0;
      --  A trial pass sizes content, not a box: percentages of the
      --  container count as nothing there.
      Pct_Base   : Pixel_Type := 0.0;
      Fixed_H    : Pixel_Type := 0.0;
      --  Lines are laid out in no less than min-height asks for.
      Min_H      : Pixel_Type := 0.0;
      Of_H       : Pixel_Type := 0.0;
      Column_Gap : Pixel_Type := 0.0;
      Row_Gap    : Pixel_Type := 0.0;
      Main_Gap   : Pixel_Type := 0.0;
      Cross_Gap  : Pixel_Type := 0.0;
      Top        : Pixel_Type := 0.0;
      Ctx        : Flex_Layout_Context;
      Infos_H    : Heap_Flex_Infos.Holder (1, Count);
      Sources    : Item_Source_Vectors.Vector;
      --  The item being sized: its source, its sizes as far as its
      --  preferred height, and the width that height is measured at.
      Src        : Item_Source;
      Sizes      : Flex_Item_Sizes;
      Across     : Pixel_Type := 0.0;
   end record;

   type Flex_State_Access is access Flex_State;

   procedure Free is new Ada.Unchecked_Deallocation (Flex_State, Flex_State_Access);

   --  What a grid container keeps while its items are measured and
   --  laid out: on the heap.
   type Grid_State (Count : Natural) is limited record
      Left, Avail, Top : Pixel_Type := 0.0;
      --  The grid's own height, negative while its rows decide it.
      Height           : Pixel_Type := -1.0;
      Frame       : Grid_Placement.Grid_Frame (Count);
      --  Border boxes; their heights before their cells have one.
      Box_W_H     : Heap_Pixels.Holder (1, Count);
      Box_H_H     : Heap_Pixels.Holder (1, Count);
      Boxes_H     : Heap_Rectangles.Holder (1, Count);
   end record;

   type Grid_State_Access is access Grid_State;

   procedure Free is new Ada.Unchecked_Deallocation (Grid_State, Grid_State_Access);

   --  The rows, captions and cells Collect_Table found, and the table's
   --  sizes; on the heap, held while its cells are laid out.
   type Table_State is limited record
      Left, Avail : Pixel_Type := 0.0;
      Measuring   : Boolean := False;
      Pct_Base    : Pixel_Type := 0.0;
      Rows        : Row_Lists.Capped_Vector;
      Cells       : Table_Cell_Vectors.Vector;
      Captions    : Node_Index_Vectors.Vector;
      --  Its border-spacing, across and down; none where borders
      --  collapse, or without cells.
      Gap_X, Gap_Y : Pixel_Type := 0.0;
      --  The spacing across in all.
      Gaps_W       : Pixel_Type := 0.0;
      --  The content height its height or min-height asks for, its
      --  captions not in it, and the room that leaves its rows.
      Least_H, Room : Pixel_Type := 0.0;
      --  Its borders collapse (CSS 2.1 17.6.2): half of the widest
      --  border on each edge of its grid, which the grid is inset by.
      --  Groups: its rows' groups (Row_Record), each as a row of no group.
      Collapse    : Boolean := False;
      Groups      : Row_Vectors.Vector;
      Grid_In     : Edge_Pixels := Zero_Edges;
      --  The collapsed cell this table is laid out in, and its own
      --  content height for percentages, restored after its cells.
      Outer_Cell  : Natural := 0;
      Outer_Def_H : Pixel_Type := -1.0;
      Outer_Edges : Edge_Pixels := Zero_Edges;
      Col_Count   : Natural := 0;
      Row_Count   : Natural := 0;
      Sizes       : Table_Sizes_Access;
      Used_W      : Pixel_Type := 0.0;
      Top         : Pixel_Type := 0.0;
      --  Its panel, and the padding and border its captions are outside of;
      --  0 and none for table markup displayed otherwise.
      Panel       : Natural := 0;
      Insets      : Edge_Pixels := Zero_Edges;
      --  The room its captions take below its box.
      Below       : Pixel_Type := 0.0;
      --  Its direction is rtl: column 1 is at the right.
      RTL         : Boolean := False;
      --  The cell or caption being measured or laid out: its source;
      --  a cell's row's style, in Cells, which keeps its length
      --  meanwhile; its box, only its width while it is measured; a
      --  caption's margins; and how long the items and links were
      --  before it.
      Src         : Item_Source;
      Row_Style   : Style_Ref;
      Box         : Rectangle := (others => 0.0);
      Margin      : Edge_Pixels := Zero_Edges;
      Mark        : Natural := 0;
      Link_Mark   : Natural := 0;
   end record;

   type Table_State_Access is access Table_State;

   procedure Free is new Ada.Unchecked_Deallocation (Table_State, Table_State_Access);

   procedure Release (T : in out Table_State_Access);

   --  What an inline element's end adds after its content: its end
   --  edges, and its box closed when it has one.
   --  Its end edges: the right ones, or in an rtl line the left ones.
   type Inline_Ends is record
      Boxed       : Boolean := False;
      Margin_End  : Pixel_Type := 0.0;
      Border_End  : Pixel_Type := 0.0;
      Padding_End : Pixel_Type := 0.0;
      --  Where its content starts, and the inline elements around it.
      Start_X, Start_Y : Pixel_Type := 0.0;
      Outer       : Line_Extent;
   end record;

   --  What Layout_Node does with an element Begin_Element opened: lay
   --  out its children in its place, lay it out as a float, as an
   --  atomic inline, or as a box; or nothing more.
   type Element_Step is (Step_Done, Step_Contents, Step_Float, Step_Atomic, Step_Box);

   --  An atomic inline while it is laid out: its source as an item, its
   --  border-box size and margins, the width its line's block has, and
   --  what its percentages resolve against; its bidi level on a reordered line, else -1; the item
   --  kept for its margin box on the line, and the links and absolutely
   --  positioned elements before its content; the box its content is
   --  laid out at before the line places it, and where that content
   --  ended. Content: it is laid out, not only measured.
   type Atomic_Inline is record
      Src       : Item_Source;
      W, H      : Pixel_Type := 0.0;
      Margin    : Edge_Pixels := Zero_Edges;
      CB_W      : Pixel_Type := 0.0;
      Pct_Base  : Pixel_Type := 0.0;
      Level     : Integer := -1;
      Slot      : Natural := 0;
      Links     : Natural := 0;
      Absolutes : Natural := 0;
      Box       : Rectangle := (others => 0.0);
      Bottom    : Pixel_Type := 0.0;
      Extent    : Pixel_Type := 0.0;
      Content   : Boolean := False;
   end record;

   --  What laying out an element keeps while its content is laid out.
   --  On the heap: elements nest Max_Depth deep, each level holding
   --  one, and Layout_Node's frame holds only the access.
   type Element_State is record
      N               : Node;
      Style           : aliased Resolved_Style;
      Link_Href       : Unbounded_String;
      Outer_Link_Node : Natural := 0;
      Rel_Shift       : Natural := 0;
      --  Its entry in Layers, 0 for none, and the layer open around it.
      Layer           : Natural := 0;
      Outer_Layer     : Natural := 0;
      Step            : Element_Step := Step_Done;
      --  A box: laid out as a block, or inline.
      Block_Flow        : Boolean := False;
      Prev_Right_Inset  : Pixel_Type := 0.0;
      Prev_Strut        : Line_Metrics;
      Prev_Open_Inlines : Line_Extent;
      Prev_Block_Left   : Pixel_Type := 0.0;
      Prev_Block_Right  : Pixel_Type := 0.0;
      --  The edges it is laid out between: its containing block's,
      --  narrowed by the floats beside it when it lays out floats of
      --  its own.
      Outer_Left        : Pixel_Type := 0.0;
      Outer_Right       : Pixel_Type := 0.0;
      --  It is a block formatting context of its own: its floats stay
      --  inside it, and it keeps clear of the floats around it.
      New_Context       : Boolean := False;
      --  It holds a formatting context, by its own style or as the
      --  root: its children's margins do not collapse with its own (CSS
      --  2.1 8.3.1).
      Own_Context       : Boolean := False;
      Outer_Floats      : Adi.HTML_Floats.Float_Area;
      Prev_Line_Align   : Text_Align_Value := Text_Start;
      Prev_Line_RTL     : Boolean := False;
      Prev_Bidi_Block   : Boolean := False;
      Prev_Bidi_Para    : Bidi_Level := 0;
      Local_Container_W : Pixel_Type := 0.0;
      Margin_Edges      : Edge_Pixels := Zero_Edges;
      Padding_Edges     : Edge_Pixels := Zero_Edges;
      Border_Px         : Edge_Pixels := Zero_Edges;
      --  Padding and border together: what separates the content from
      --  the panel's edge.
      Inset_Edges       : Edge_Pixels := Zero_Edges;
      List_Context_Pushed : Boolean := False;
      --  The summary its details element shows.
      Shown_Summary     : Boolean := False;
      Block_Item_Index  : Natural := 0;
      Block_Top_Y       : Pixel_Type := 0.0;
      Block_Left_X      : Pixel_Type := 0.0;
      Panel_Width       : Pixel_Type := 0.0;
      --  A border-box width that width, min-width or max-width
      --  decided, and the border-box height limits; a flex or grid
      --  item's container decides those instead.
      Box_W_Set         : Boolean := False;
      Box_W             : Pixel_Type := 0.0;
      --  What of that width a min- or max-content measure sees, at
      --  least and at most (Size_Block_Width), and the extent before
      --  the box while its content is capped.
      Box_Claim         : Pixel_Type := -1.0;
      Box_Cap           : Pixel_Type := Pixel_Type'Last;
      Outer_Extent      : Pixel_Type := 0.0;
      Height_Set        : Boolean := False;
      Decl_Box_H        : Pixel_Type := Pixel_Type'Last;
      Min_Box_H         : Pixel_Type := 0.0;
      Max_Box_H         : Pixel_Type := Pixel_Type'Last;
      Prev_Def_H        : Pixel_Type := 0.0;
      Prev_Def_Fill     : Boolean := False;
      Prev_Min_H        : Pixel_Type := 0.0;
      Prev_Max_H        : Pixel_Type := Pixel_Type'Last;
      Box_Closed        : Boolean := False;
      --  Quirks mode: the bottom of the border box html or body fills
      --  to, before body's collapsed bottom margin; negative when it
      --  fills nothing.
      Fill_Bottom       : Pixel_Type := -1.0;
      Fill_Root         : Boolean := False;
      --  Inline boxes open around this block: it splits them, and its
      --  own lines are not part of them.
      Outer_Boxes       : Inline_Box_Vectors.Vector;
      --  This block's entry in Containing when it is positioned, and
      --  in Clips when it clips; 0 otherwise.
      Containing_Index  : Natural := 0;
      Clip_Index        : Natural := 0;
      --  A table sized by its content, and its content's widths.
      Measure_Table     : Boolean := False;
      Fit_Min, Fit_Max  : Pixel_Type := -1.0;
      --  A cell of a table whose borders collapse: inset by half its
      --  collapsed borders, which its table draws.
      Collapsed         : Boolean := False;
      --  Its entry in the layout's path while it is on it, else 0.
      Path_Index        : Natural := 0;
      --  An atomic inline's.
      Atomic            : Atomic_Inline;
      --  An img or svg: what it is laid out as.
      Replaced          : Replaced_Box;
   end record;

   type Element_State_Access is access Element_State;

   procedure Free is new Ada.Unchecked_Deallocation
     (Element_State, Element_State_Access);

   --  An element whose children the layout is walking, and the child it
   --  is at: what a line looks ahead through for the content glued to a
   --  break opportunity (Lines). The content of an inline box goes on
   --  past its end; that of a block ends with it; an element of display:
   --  contents is passed through.
   type Path_Kind is (Path_Inline, Path_Contents, Path_Block);

   type Path_Entry is record
      Kind    : Path_Kind := Path_Block;
      State   : Element_State_Access;
      Element : Positive := 1;
      At_Kid  : Natural := 0;
   end record;

   package Path_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Path_Entry);

   --  Layout_Document's locals, on the heap so its frame stays small;
   --  each is described where Layout_Document renames it. Those it
   --  computes from the view are set as it starts.
   type View_Access is access all Html_View;
   type Document_Access is access all Document_Layout;

   type Layout_Context is record
      --  The view laid out.
      View                  : View_Access;
      --  What it lays out into.
      Result                : Document_Access;
      Text_Part_Style       : Resolved_Style;
      Content               : Rectangle := (0.0, 0.0, 0.0, 0.0);
      Root_Font_Px          : Pixel_Type := 0.0;
      --  html's rules and style, its direction body's; body's style.
      Document_Rules        : Rule_Slots;
      Document_Style        : Resolved_Style;
      Body_Style            : Resolved_Style;
      Root_Direction        : Direction_Value := Dir_LTR;
      Canvas_Index          : Natural := 0;
      Canvas_Node           : Natural := 0;
      Flow_Items            : Natural := 0;
      List_Stack            : List_Context_Vectors.Vector;
      Flow                  : Flow_State;
      Link_Node             : Natural := 0;
      --  The content height of the innermost block with a declared one,
      --  what a percentage height is of; negative while that is auto.
      --  Above the root, what the root's is of (Layout_Document).
      Block_Def_H           : Pixel_Type := -1.0;
      --  Block_Def_H is a quirks-mode fill (Layout_Blocks.Open_Block):
      --  what a percentage height is of, but no definite height a flex
      --  container lays its items out in.
      Def_Is_Fill           : Boolean := False;
      --  Quirks mode: html's panel and its top inset, what body fills;
      --  how far the fill took body's bottom, and html's margin-box
      --  bottom without either fill, for the document's measured height
      --  (Layout_Document); the panels of the two when filled.
      Root_Panel            : Natural := 0;
      Root_Inset_Top        : Pixel_Type := 0.0;
      Body_Fill_Extra       : Pixel_Type := 0.0;
      Unfilled_Bottom       : Pixel_Type := -1.0;
      Filled_Panels         : Node_Index_Vectors.Vector;
      --  The content height the innermost block's min-height asks for, 0
      --  for none: what a flex container lays its lines out in, at least.
      Block_Min_H           : Pixel_Type := 0.0;
      --  The most its max-height lets it be; Pixel_Type'Last for none.
      Block_Max_H           : Pixel_Type := Pixel_Type'Last;
      Absolutes             : Absolute_Vectors.Vector;
      --  The img sources the asset callback answered with no image in
      --  this layout, and whether it said they failed: asked once a
      --  layout (Replaced.Classify).
      Absent_Images         : Absent_Maps.Map;
      --  Each float's items.
      Float_Ranges          : Item_Range_Vectors.Vector;
      --  Each atomic inline's content, its panel first: its floats paint
      --  with it.
      Atomic_Ranges         : Item_Range_Vectors.Vector;
      --  The elements painted apart, in the order the layout met them;
      --  the innermost open around the flow, or 0; and the absolute
      --  being laid out, whose entry its own Begin_Element takes up.
      Layers                : Paint_Layer_Vectors.Vector;
      Open_Layer            : Natural := 0;
      Absolute_Layer        : Natural := 0;
      Owned                 : Owned_Item_Vectors.Vector;
      --  A layer has a translation.
      Moved                 : Boolean := False;
      --  The containing block of a fixed box in the absolute being laid
      --  out, unless a transformed block inside it is.
      Fixed_Block           : Natural := 0;
      Item_Orders           : Item_Order_Maps.Map;
      --  The table whose widest content is being measured, whose
      --  captions that measure passes over; 0 for none.
      Captionless           : Natural := 0;
      --  The cell of a table whose borders collapse being measured or
      --  laid out, 0 for none, and half its collapsed borders.
      Collapsed_Cell        : Natural := 0;
      Collapsed_Edges       : Edge_Pixels := Zero_Edges;
      --  The positioned blocks.
      Containing            : Containing_Vectors.Vector;
      --  The positioned blocks open around the flow, innermost last.
      Open_Containing       : Node_Index_Vectors.Vector;
      Clips                 : Clip_Vectors.Vector;
      Masked                : Node_Index_Vectors.Vector;
      Caption_Rooms         : Caption_Room_Vectors.Vector;
      --  The innermost clip open around the flow, or 0.
      Open_Clip             : Natural := 0;
      Shifts                : Shift_Vectors.Vector;
      --  The innermost open entry, or 0.
      Open_Shift            : Natural := 0;
      Rel_DX, Rel_DY        : Pixel_Type := 0.0;
      Bidi_Gate             : Boolean := False;
      --  The levels of the text nodes and atomic inlines whose blocks
      --  Prepare_Bidi read.
      Bidi_Nodes            : Bidi_Node_Vectors.Vector;
      Bidi_Store            : Level_Byte_Vectors.Vector;
      --  The text node being laid out, 0 for none.
      Bidi_Source           : Natural := 0;
      --  The elements open around the content being laid out, innermost
      --  last.
      Path                  : Path_Vectors.Vector;
      --  An inside list marker is being added: one run at the paragraph's
      --  level, shaped as it is.
      Placing_Inside_Marker : Boolean := False;
      --  The style the last text run was drawn in, and its handle: the
      --  runs of one element share it, and interning hashes all of it.
      Last_Run_Style        : Resolved_Style;
      Last_Run_Handle       : Resolved_Handle;
      Last_Run_Valid        : Boolean := False;
      --  The style the last block's panel was drawn in, and its handle:
      --  siblings are often styled alike, and each is laid out again by
      --  every measurement.
      Last_Panel_Style      : Resolved_Style;
      Last_Panel_Handle     : Resolved_Handle;
      Last_Panel_Valid      : Boolean := False;
      --  The style a flex or grid item was measured with, and the item,
      --  while it is laid out as one: its Begin_Element takes it rather
      --  than resolving it again. 0 for none.
      Item_Style            : Style_Ref;
      --  The item a flex or grid item's measured style is for, while it
      --  is laid out as one (Item_Style); 0 for none.
      Item_Style_For        : Natural := 0;
      --  Measure_Line in this layout, whose other inputs it holds still,
      --  and the last line it gave: blocks and runs alike repeat a face.
      Last_Line_Key         : Line_Key;
      Last_Line             : Line_Metrics;
      Last_Line_Valid       : Boolean := False;
      --  An outside marker is being placed: beside the line, never
      --  wrapping it.
      Placing_Marker        : Boolean := False;
      --  The absolutely positioned children the last Item_Sources met
      --  among its container's own, in order, each as its index and then
      --  1 when it is fixed, else 0; and whether it met an element of
      --  display: contents, whose own it leaves out.
      Sourced_Absolutes     : Node_Index_Vectors.Vector;
      Sourced_Contents      : Boolean := False;
      --  The baselines of the flow of the last item Lay_Out_Item laid
      --  out (Flow_State.Has_Base).
      Item_Has_Base         : Boolean := False;
      Item_First_Base       : Pixel_Type := 0.0;
      Item_Last_Base        : Pixel_Type := 0.0;
      --  The innermost trial open around the content being laid out,
      --  or null.
      Open_Trial            : Trial_State_Access;
      --  Whether the last item Lay_Out_Item placed was stood in for by
      --  a measurement (Stand_In), and then whether laying it out added
      --  anything.
      Item_Stood            : Boolean := False;
      Item_Emits            : Boolean := False;
   end record;

   type Layout_Context_Access is access Layout_Context;

   --  A layout's context, freed when the holder goes: on every exit from
   --  Layout_Document, an exception's included.
   type Context_Holder is new Ada.Finalization.Limited_Controlled with record
      Context : Layout_Context_Access := new Layout_Context;
   end record;

   overriding procedure Finalize (H : in out Context_Holder);

   --  Item, kept for a fragment of B, noted as painted by B's layer when
   --  that is B's own element's or not the layer open now.
   procedure Note_Box_Item (C : in out Layout_Context; B : Inline_Box; Item : Positive);

   --  Element, as laid out, parts its text as Break says; the last said
   --  holds.
   procedure Note_Text_Break (C : Layout_Context; Element : Positive; Break : Text_Break);

   --  Element, if Scroll_To_Id may name it, is where the next item goes.
   procedure Note_Target (C : Layout_Context; Element : Positive);

   --  The targets noted at item From or later are at item To instead.
   procedure Move_Targets (C : Layout_Context; From, To : Positive);

end Adi.Widget.Html_View.Layout_Types;
