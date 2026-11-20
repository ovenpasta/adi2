--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Deallocation;
with Ada.Strings;
with Adi.Bidi;
with Adi.Bidi_Data;
with Adi.Clock;
with Adi.Line_Breaks;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.Capped;
with Adi.CSS_Calc;
with Adi.CSS_Imports;
with Adi.HTML_Floats;
with Adi.Heap_Arrays;
with Adi.Log;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.SDL.TTF;           use Adi.SDL.TTF;

with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Customs;     use Adi.Widget.Html_View.Customs;
with Adi.Widget.Html_View.Images;      use Adi.Widget.Html_View.Images;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;
with Adi.Widget.Html_View.Parser;      use Adi.Widget.Html_View.Parser;
with Adi.Widget.Html_View.Sheets;      use Adi.Widget.Html_View.Sheets;

package body Adi.Widget.Html_View is

   --  Arrays a document sizes, held on the heap.
   type Flag_Array is array (Positive range <>) of Boolean;
   package Heap_Flags is new Adi.Heap_Arrays (Boolean, Flag_Array, False);
   package Heap_Pixels is new Adi.Heap_Arrays
     (Pixel_Type, Adi.Layout_Util.Pixel_Array, 0.0);
   package Heap_Rectangles is new Adi.Heap_Arrays
     (Rectangle, Adi.Layout_Util.Rectangle_Array, (others => 0.0));
   package Heap_Flex_Infos is new Adi.Heap_Arrays
     (Flex_Child_Info, Flex_Child_Info_Array, (others => <>));
   package Heap_Flex_Lines is new Adi.Heap_Arrays
     (Flex_Line_Range, Flex_Line_Array, (others => <>));
   package Heap_Grid_Infos is new Adi.Heap_Arrays
     (Grid_Child_Info, Grid_Child_Info_Array, (others => <>));

   --  A table's rows, as layout reads them. Here rather than in the
   --  layout, whose frame would hold the instance's dispatch table.
   type Row_Record is record
      Element : Positive;
      Style   : Resolved_Style;
   end record;

   package Row_Vectors is new Ada.Containers.Vectors (Positive, Row_Record);
   package Row_Lists is new Adi.Capped.Vectors (Row_Vectors, Max_Table_Rows);

   --  A table's cells, as layout reads them.
   type Table_Cell is record
      Element            : Positive;
      Row_Element        : Positive;
      Row_Style          : Resolved_Style;
      Style              : Resolved_Style;
      Row, Col           : Positive := 1;
      Row_Span, Col_Span : Positive := 1;
      Min_W, Max_W       : Pixel_Type := 0.0;
      Content_H          : Pixel_Type := 0.0;
   end record;

   package Table_Cell_Vectors is new Ada.Containers.Vectors (Positive, Table_Cell);

   --  A table's columns and rows as layout sizes them: each column's
   --  narrowest and widest content, its width and start, and whether a
   --  single cell declares its width, and as a percentage; each row's
   --  height and start.
   type Table_Sizes (Cols, Rows : Positive) is limited record
      Col_Min, Col_Max, Col_W, Col_X : Heap_Pixels.Holder (1, Cols);
      Declared, Pct_Col              : Heap_Flags.Holder (1, Cols);
      Row_H, Row_Y                   : Heap_Pixels.Holder (1, Rows);
   end record;

   type Table_Sizes_Access is access Table_Sizes;
   procedure Free is new Ada.Unchecked_Deallocation (Table_Sizes, Table_Sizes_Access);

   --  The link fragment under (X, Y), or 0.
   --  A link under it wins over a summary's box, which may be laid out
   --  after the links inside it.
   function Link_At
     (Self : Html_View;
      X, Y : Pixel_Type) return Natural
   is
      Summary : Natural := 0;
   begin
      --  Last first: what was laid out later is drawn on top.
      for I in reverse 1 .. Natural (Self.Links.Length) loop
         declare
            G : constant Rectangle := Self.Links.Element (Positive (I)).Geometry;
         begin
            if Has_Visible_Area (G)
              and then X >= G.X and then X <= G.X + G.Width
              and then Y >= G.Y and then Y <= G.Y + G.Height
            then
               if Length (Self.Links.Element (Positive (I)).Href) > 0 then
                  return I;
               elsif Summary = 0 then
                  Summary := I;
               end if;
            end if;
         end;
      end loop;

      return Summary;
   end Link_At;

   function Find_Link_At
     (Self : Html_View;
      X, Y : Pixel_Type) return String
   is
      I : constant Natural := Link_At (Self, X, Y);
   begin
      return (if I = 0 then "" else To_String (Self.Links (I).Href));
   end Find_Link_At;

   --  The a element under (X, Y), or 0.
   function Link_Node_At
     (Self : Html_View;
      X, Y : Pixel_Type) return Natural
   is
      I : constant Natural := Link_At (Self, X, Y);
   begin
      return (if I = 0 then 0 else Self.Links (I).Node);
   end Link_Node_At;

   ---------------------------------------------------------------------------
   --  Layout_Document's types, here rather than in its frame, where an
   --  instance or an access type would hold its dispatch tables.
   ---------------------------------------------------------------------------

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
      Align      : Vertical_Align_Value := VA_Baseline;
      Height     : Pixel_Type := 0.0;
      --  An outside list marker, which sits beside the line rather than
      --  in it.
      Marker     : Boolean := False;
      --  In a block whose lines are reordered (Flow_State.Bidi_Block):
      --  its bidi level, and the innermost inline box around it on the
      --  line, an index into Flow_State.Line_Boxes, 0 for none.
      Level      : Bidi_Level := 0;
      Box        : Natural := 0;
      --  Room it takes past its end, in its level's direction: an inside
      --  list marker's gap.
      Gap        : Pixel_Type := 0.0;
   end record;

   package Line_Run_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Line_Run_Record);

   --  Normal_Sizing lays out for real. The other two are trial passes
   --  that only measure how far content reaches (Flow_State.Extent):
   --  at zero width for the min-content size, at unbounded width for
   --  the max-content size.

   --  An outside list marker, and where its item's content starts: its
   --  left edge, or its right edge in rtl.
   type Pending_Marker is record
      Marker : List_Marker_Run;
      Width  : Pixel_Type := 0.0;
      Height : Pixel_Type := 0.0;
      Gap    : Pixel_Type := 0.0;
      Left   : Pixel_Type := 0.0;
      Style  : Resolved_Style;
   end record;

   package Pending_Marker_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Pending_Marker);

   --  An inline element with a box: one that draws a background or a
   --  border, or a link's padded or bordered element, whose box is in
   --  the link's hit area. Its line fragments sit on the baseline, as
   --  tall as its font with its vertical padding and border, and do
   --  not change the line's height.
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
      Ascent  : Pixel_Type := 0.0;
      Descent : Pixel_Type := 0.0;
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
      --  A wrap is moving it, start edge and all, to the next line.
      Carry       : Boolean := False;
      --  The relative range open around it.
      Shift       : Natural := 0;
      --  vertical-align: top or bottom put it against the line's edge.
      Align       : Vertical_Align_Value := VA_Baseline;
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

      Line_Base_H       : Pixel_Type := 1.0;
      Line_Base_Ascent  : Pixel_Type := 1.0;
      Line_Base_Descent : Pixel_Type := 0.0;
      Current_Line_H       : Pixel_Type := 1.0;
      Current_Line_Ascent  : Pixel_Type := 1.0;
      Current_Line_Descent : Pixel_Type := 0.0;
      Current_Line_Align   : Text_Align_Value := Text_Start;
      --  The block's direction is rtl: its lines run from the right.
      Current_Line_RTL     : Boolean := False;
      Pending_Space : Boolean := False;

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
      --  The pending space was written where lines may wrap: a line
      --  may break at it whatever follows it.
      Space_Breaks   : Boolean := True;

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
   end record;

   --  Absolutely positioned elements, out of the flow and laid out
   --  after it, over it: each with where the flow would have put it and
   --  its containing block, an index into Containing or 0 for the view.
   type Absolute_Entry is record
      Element      : Positive;
      Parent_Style : Resolved_Style;
      Link         : Unbounded_String;
      Static_X     : Pixel_Type := 0.0;
      Static_Y     : Pixel_Type := 0.0;
      Block        : Natural := 0;
      --  The a element it is in, or 0.
      Link_Node    : Natural := 0;
   end record;

   package Absolute_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Absolute_Entry);

   --  A positioned block: its panel, its border, and the relative
   --  offsets open around it, which move it once the layout is done.
   --  Its padding box is read from the panel when its absolutes are
   --  laid out, after anything that sizes the panel late.
   type Containing_Block is record
      Panel  : Positive := 1;
      Border : Edge_Pixels := Zero_Edges;
      DX, DY : Pixel_Type := 0.0;
      --  The innermost clip at it or around it: what clips the
      --  absolutes it contains.
      Clip   : Natural := 0;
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
      --  The clip open around it, or 0.
      Parent                : Natural := 0;
   end record;

   package Clip_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Clip_Entry);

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
   --  and the list contexts open.
   type Trial_Marks is record
      Items, Links, Absolutes, Floats, Shifts, Clips, Masks : Ada.Containers.Count_Type := 0;
      Unloaded : Natural := 0;
      Lists    : List_Context_Vectors.Vector;
   end record;

   --  What a flex or grid container learns about each of its items
   --  before it places them.
   type Item_Measure is record
      Style       : aliased Resolved_Style;
      --  What the solver places the item by.
      Margin      : Edge_Pixels := Zero_Edges;
      --  What the item's own flow places it by: an atomic item places
      --  nothing, and hr keeps its margins in its own flow.
      Flow_Margin : Edge_Pixels := Zero_Edges;
      Min_C       : Pixel_Type := 0.0;
      Max_C       : Pixel_Type := 0.0;
      Decl_W      : Pixel_Type := Pixel_Type'Last;
      Decl_H      : Pixel_Type := Pixel_Type'Last;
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
   end record;

   type Flex_State_Access is access Flex_State;

   procedure Free is new Ada.Unchecked_Deallocation (Flex_State, Flex_State_Access);

   --  What a grid container keeps while its items are measured and
   --  laid out: on the heap.
   type Grid_State (Count : Positive) is limited record
      Left, Avail, Pct_Base, Of_H, Top : Pixel_Type := 0.0;
      Ctx         : Grid_Layout_Context;
      Cols        : Heap_Pixels.Array_Access;
      Kids_H      : Heap_Grid_Infos.Holder (1, Count);
      Box_W_H     : Heap_Pixels.Holder (1, Count);
      Boxes_H     : Heap_Rectangles.Holder (1, Count);
      Bottom_Edge : Pixel_Type := 0.0;
   end record;

   type Grid_State_Access is access Grid_State;

   procedure Free is new Ada.Unchecked_Deallocation (Grid_State, Grid_State_Access);

   procedure Free is new Ada.Unchecked_Deallocation
     (Layout_Util.Pixel_Array, Heap_Pixels.Array_Access);

   procedure Release (G : in out Grid_State_Access) is
   begin
      if G /= null then
         Free (G.Cols);
         Free (G);
      end if;
   end Release;

   --  The rows, captions and cells Collect_Table found, and the table's
   --  sizes; on the heap, held while its cells are laid out.
   type Table_State is limited record
      Left, Avail : Pixel_Type := 0.0;
      Measuring   : Boolean := False;
      Pct_Base    : Pixel_Type := 0.0;
      Rows        : Row_Lists.Capped_Vector;
      Cells       : Table_Cell_Vectors.Vector;
      Captions    : Node_Index_Vectors.Vector;
      Spacing     : Pixel_Type := 0.0;
      Col_Count   : Natural := 0;
      Row_Count   : Natural := 0;
      Sizes       : Table_Sizes_Access;
      Used_W      : Pixel_Type := 0.0;
      Top         : Pixel_Type := 0.0;
      --  Its direction is rtl: column 1 is at the right.
      RTL         : Boolean := False;
   end record;

   type Table_State_Access is access Table_State;

   procedure Free is new Ada.Unchecked_Deallocation (Table_State, Table_State_Access);

   procedure Release (T : in out Table_State_Access) is
   begin
      if T /= null then
         Free (T.Sizes);
         Free (T);
      end if;
   end Release;

   --  What an inline element's end adds after its content: its end
   --  edges, and its box closed when it has one.
   --  Its end edges: the right ones, or in an rtl line the left ones.
   type Inline_Ends is record
      Boxed       : Boolean := False;
      Margin_End  : Pixel_Type := 0.0;
      Border_End  : Pixel_Type := 0.0;
      Padding_End : Pixel_Type := 0.0;
   end record;

   --  What Layout_Node does with an element Begin_Element opened: lay
   --  out its children in its place, lay it out as a float, or as a
   --  box; or nothing more.
   type Element_Step is (Step_Done, Step_Contents, Step_Float, Step_Box);

   --  What laying out an element keeps while its content is laid out.
   --  On the heap: elements nest Max_Depth deep, each level holding
   --  one, and Layout_Node's frame holds only the access.
   type Element_State is record
      N               : Node;
      Style           : Resolved_Style;
      Link_Href       : Unbounded_String;
      Outer_Link_Node : Natural := 0;
      Rel_Shift       : Natural := 0;
      Step            : Element_Step := Step_Done;
      --  A box: laid out as a block, or inline.
      Block_Flow        : Boolean := False;
      Prev_Right_Inset  : Pixel_Type := 0.0;
      Prev_Base_H       : Pixel_Type := 0.0;
      Prev_Base_Ascent  : Pixel_Type := 0.0;
      Prev_Base_Descent : Pixel_Type := 0.0;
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
      --  A shown summary: its entry in the links, which its box answers
      --  clicks for; 0 otherwise.
      Toggle_Link       : Natural := 0;
      Block_Item_Index  : Natural := 0;
      Block_Top_Y       : Pixel_Type := 0.0;
      Block_Left_X      : Pixel_Type := 0.0;
      Panel_Width       : Pixel_Type := 0.0;
      --  A border-box width that width, min-width or max-width
      --  decided, and the border-box height limits; a flex or grid
      --  item's container decides those instead.
      Box_W_Set         : Boolean := False;
      Box_W             : Pixel_Type := 0.0;
      Height_Set        : Boolean := False;
      Decl_Box_H        : Pixel_Type := Pixel_Type'Last;
      Min_Box_H         : Pixel_Type := 0.0;
      Max_Box_H         : Pixel_Type := Pixel_Type'Last;
      Prev_Def_H        : Pixel_Type := 0.0;
      Prev_Min_H        : Pixel_Type := 0.0;
      Box_Closed        : Boolean := False;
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
   end record;

   type Element_State_Access is access Element_State;

   procedure Free is new Ada.Unchecked_Deallocation
     (Element_State, Element_State_Access);

   procedure Layout_Document
     (Self : in out Html_View; Result : out Document_Layout) is
      Main_Style       : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      --  Copied: read again 1400+ lines down, well past any call this
      --  function makes in between.
      --  What the document inherits from the widget. The widget's own
      --  opacity and visibility are its own, drawn by its renderer, and
      --  not the page's to inherit.
      Text_Part_Style : constant Resolved_Style :=
        (Get_Resolved_Part_Style (Self, Text_Part)
         with delta Opacity => Opacity_Opaque, Visibility => Visibility_Visible);
      Content          : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
      Root_Font_Px     : constant Pixel_Type :=
        Pixel_Type'Max
          (1.0,
           Html_Root_Font_Size_Px
             (Self.Root_Font_Size,
              Self.Content_Scale,
              Content.Width,
              Content.Height));

      Document_Rules   : Style_Rules := Tag_Default_Style ("body");
      Document_Style   : Resolved_Style;
      --  The item painting body's background over the canvas, or 0.
      Canvas_Index     : Natural := 0;
      --  The body element whose background the canvas took, or 0: its
      --  own box paints none.
      Canvas_Body      : Natural := 0;
      Flow_Items       : Natural := 0;

      List_Stack : List_Context_Vectors.Vector;

      Flow : Flow_State := (Block_Right => Content.Width, others => <>);

      --  The a element whose content is being laid out, or 0.
      Link_Node : Natural := 0;

      --  The content height of the innermost block with a declared one,
      --  what a percentage height is of; negative while that is auto.
      Block_Def_H : Pixel_Type := -1.0;
      --  The content height the innermost block's min-height asks for, 0
      --  for none: what a flex container lays its lines out in, at least.
      Block_Min_H : Pixel_Type := 0.0;

      Absolutes : Absolute_Vectors.Vector;

      --  Each float's items.
      Float_Ranges : Item_Range_Vectors.Vector;
      --  The items each absolute added, laid out after the flow: the
      --  floats inside one paint above the rest of it.
      Absolute_Ranges : Item_Range_Vectors.Vector;
      --  The table whose widest content is being measured, whose
      --  captions that measure passes over; 0 for none.
      Captionless : Natural := 0;
      --  The positioned blocks, and the ones open around the flow,
      --  innermost last.
      Containing      : Containing_Vectors.Vector;
      Open_Containing : Node_Index_Vectors.Vector;

      Clips : Clip_Vectors.Vector;

      --  Panels of elements with a mask-image, each followed by the
      --  item its mask is drawn in, filled once the layout is final.
      Masked : Node_Index_Vectors.Vector;
      --  The innermost clip open around the flow, or 0.
      Open_Clip : Natural := 0;

      Shifts : Shift_Vectors.Vector;
      --  The innermost open entry, or 0.
      Open_Shift : Natural := 0;
      Rel_DX, Rel_DY : Pixel_Type := 0.0;

      --  Bidi: the document may hold what needs reordering; the levels of
      --  the text nodes and atomic inlines whose blocks Prepare_Bidi read;
      --  the text node being laid out, 0 for none.
      Bidi_Gate   : constant Boolean := Bidi_Possible (Self);
      Bidi_Nodes  : Bidi_Node_Vectors.Vector;
      Bidi_Store  : Level_Byte_Vectors.Vector;
      Bidi_Source : Natural := 0;
      --  An inside list marker is being added: one run at the paragraph's
      --  level, shaped as it is.
      Placing_Inside_Marker : Boolean := False;

      --  The level Bidi_Store holds for byte Byte of node Node's text, its
      --  paragraph's level in Para; -1 when it holds none.
      function Stored_Level
        (Node : Natural; Byte : Positive; Para : out Bidi_Level) return Integer
      is
      begin
         Para := Flow.Bidi_Para;
         if Node = 0 or else Node > Natural (Bidi_Nodes.Length)
           or else Bidi_Nodes (Node).First = 0
           or else Bidi_Nodes (Node).First + Byte - 1 > Natural (Bidi_Store.Length)
         then
            return -1;
         end if;
         declare
            V : constant Level_Byte := Bidi_Store (Bidi_Nodes (Node).First + Byte - 1);
         begin
            Para := (if V >= Bidi_RTL_Para then 1 else 0);
            return Integer (V mod Bidi_RTL_Para);
         end;
      end Stored_Level;

      --  Drops the last item, a kept item nothing filled. A range opened
      --  after it starts where the next item now goes.
      procedure Drop_Last_Item is
         S : Natural := Open_Shift;
      begin
         Result.Items.Delete_Last;
         --  A reordered line's boxes no longer keep it.
         if not Flow.Line_Slots.Is_Empty
           and then Flow.Line_Slots.Last_Element.Slot > Natural (Result.Items.Length)
         then
            Flow.Line_Slots.Delete_Last;
         end if;
         for LB of Flow.Line_Boxes loop
            if LB.Primary > Natural (Result.Items.Length) then
               LB.Primary := 0;
            end if;
         end loop;
         while S /= 0 loop
            if Shifts (S).First_Item > Natural (Result.Items.Length) + 1 then
               Shifts.Reference (S).First_Item := Natural (Result.Items.Length) + 1;
            end if;
            S := Shifts (S).Parent;
         end loop;
      end Drop_Last_Item;

      --  The offsets of the closed ranges from S outward: what a link
      --  added after they closed must take on itself.
      procedure Closed_Offsets (S : Natural; DX, DY : out Pixel_Type) is
         K : Natural := S;
      begin
         DX := 0.0;
         DY := 0.0;
         while K /= 0 loop
            if Shifts (K).Closed then
               DX := DX + Shifts (K).DX;
               DY := DY + Shifts (K).DY;
            end if;
            K := Shifts (K).Parent;
         end loop;
      end Closed_Offsets;

      Block_Left  : Pixel_Type renames Flow.Block_Left;
      Block_Right : Pixel_Type renames Flow.Block_Right;
      X : Pixel_Type renames Flow.X;
      Y : Pixel_Type renames Flow.Y;
      Line_Base_H       : Pixel_Type renames Flow.Line_Base_H;
      Line_Base_Ascent  : Pixel_Type renames Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames Flow.Line_Base_Descent;
      Current_Line_H       : Pixel_Type renames Flow.Current_Line_H;
      Current_Line_Ascent  : Pixel_Type renames Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames Flow.Current_Line_Descent;
      Current_Line_Align   : Text_Align_Value renames Flow.Current_Line_Align;
      Current_Line_RTL     : Boolean renames Flow.Current_Line_RTL;
      Pending_Space : Boolean renames Flow.Pending_Space;

      --  The gap the margins pending make, and the one they would make
      --  with M among them.
      function Pending_Margin return Pixel_Type is (Flow.Pending_Pos + Flow.Pending_Neg);
      function Pending_With (M : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max (Flow.Pending_Pos, M) + Pixel_Type'Min (Flow.Pending_Neg, M));

      procedure Collapse_Into (M : Pixel_Type) is
      begin
         Flow.Pending_Pos := Pixel_Type'Max (Flow.Pending_Pos, M);
         Flow.Pending_Neg := Pixel_Type'Min (Flow.Pending_Neg, M);
      end Collapse_Into;

      procedure Set_Pending (M : Pixel_Type) is
      begin
         Flow.Pending_Pos := Pixel_Type'Max (0.0, M);
         Flow.Pending_Neg := Pixel_Type'Min (0.0, M);
      end Set_Pending;
      Pending_Tops : Pending_Top_Vectors.Vector renames Flow.Pending_Tops;
      Line_Runs    : Line_Run_Vectors.Vector renames Flow.Line_Runs;
      --  The style the last text run was drawn in, and its handle: the
      --  runs of one element share it, and interning hashes all of it.
      Last_Run_Style  : Resolved_Style;
      Last_Run_Handle : Resolved_Handle;
      Last_Run_Valid  : Boolean := False;

      --  Likewise the last block's panel: siblings are often styled
      --  alike, and each is laid out again by every measurement.
      Last_Panel_Style  : Resolved_Style;
      Last_Panel_Handle : Resolved_Handle;
      Last_Panel_Valid  : Boolean := False;
      --  The style a flex or grid item was measured with, and the item,
      --  while it is laid out as one: its Begin_Element takes it rather
      --  than resolving it again. 0 for none.
      Item_Style     : Style_Ref;
      Item_Style_For : Natural := 0;

      --  Measure_Line in this layout, whose other inputs it holds still,
      --  and the last line it gave: blocks and runs alike repeat a face.
      Last_Line_Key   : Line_Key;
      Last_Line       : Line_Metrics;
      Last_Line_Valid : Boolean := False;

      function Line_Of (Style : Resolved_Style) return Line_Metrics is
         Key : constant Line_Key := Line_Key_Of (Style);
      begin
         if not Last_Line_Valid or else Key /= Last_Line_Key then
            Last_Line :=
              Measure_Line (Style, Self.Content_Scale, Root_Font_Px, Content.Width, Content.Height);
            Last_Line_Key := Key;
            Last_Line_Valid := True;
         end if;
         return Last_Line;
      end Line_Of;

      --  Space_Break: Text starts with a space a line may break at,
      --  whether or not Style lets Text itself wrap. Source: where Text
      --  past its first Lead bytes, spaces the run puts before it, starts
      --  in the text node being laid out (Bidi_Source); 0 when it is not
      --  from it. On a reordered line a run takes its characters' levels:
      --  the node's, the pending space's for the Lead bytes and for a
      --  run of spaces, else those Text has as a paragraph of its own.
      procedure Add_Text_Run
        (Text        : String;
         Href        : String;
         Style       : Resolved_Style;
         Space_Break : Boolean := False;
         Source      : Natural := 0;
         Lead        : Natural := 0);

      --  Node: the img or svg element, whose level a reordered line
      --  places it by.
      procedure Add_Image_Run
        (Img        : Adi.Image.Image_Handle;
         Width      : Pixel_Type;
         Height     : Pixel_Type;
         Href       : String;
         Style      : Resolved_Style;
         Node       : Natural := 0);

      procedure Flush_Pending_Margin;

      function Resolve_Box_Edges
        (Box             : CSS_Box_Value;
         Style           : Resolved_Style;
         Container_Width : Pixel_Type) return Edge_Pixels;

      --  Auto margins resolve to zero here: html_view lays out its own
      --  block flow and does not distribute leftover width.
      function Resolve_Margin_Edges
        (M               : Margin_Sides;
         Style           : Resolved_Style;
         Container_Width : Pixel_Type) return Edge_Pixels;

      function Local_Font_Size_Px (Style : Resolved_Style) return Pixel_Type is
      begin
         return Pixel_Type'Max
           (1.0,
            Html_Length_To_Px
              (Style.Font_Size,
               Self.Content_Scale,
               Container_Size => Default_Font_Px (Self.Content_Scale),
               Font_Size      => Default_Font_Px (Self.Content_Scale),
               Root_Font_Size => Root_Font_Px,
               Viewport_Width => Content.Width,
               Viewport_Height => Content.Height));
      end Local_Font_Size_Px;

      --  Fold the child's font-size against the parent's already-resolved
      --  size and store the result in place, so em/rem/% resolve against
      --  the actual parent chain instead of the default 16px. Storing as
      --  Pix marks the value as final: Local_Font_Size_Px reads it back
      --  as a literal (Pix is excluded from content_scale re-application)
      --  and passes it as the em basis when this node's own children go
      --  through the same fold.
      procedure Cascade_Font_Size
        (Result       : in out Resolved_Style;
         Parent_Style : Resolved_Style)
      is
         Parent_Px : constant Pixel_Type := Local_Font_Size_Px (Parent_Style);
         Raw       : constant Pixel_Type :=
           Length_To_Px
             (Result.Font_Size,
              Container_Size  => Parent_Px,
              Font_Size       => Parent_Px,
              Root_Font_Size  => Root_Font_Px,
              Viewport_Width  => Content.Width,
              Viewport_Height => Content.Height);
         --  Px and dip take the content scale; em and rem have it
         --  through Parent_Px and Root_Font_Px, an inherited Pix is
         --  already final, and vw/vh resolve against a viewport that is
         --  not scaled here.
         --  An expression scales each of its lengths so.
         Own_Px : constant Pixel_Type :=
           Pixel_Type'Max
             (1.0,
              (if Result.Font_Size.Unit = Calc then
                  Html_Length_To_Px
                    (Result.Font_Size, Self.Content_Scale,
                     Container_Size  => Parent_Px,
                     Font_Size       => Parent_Px,
                     Root_Font_Size  => Root_Font_Px,
                     Viewport_Width  => Content.Width,
                     Viewport_Height => Content.Height)
               elsif Result.Font_Size.Unit in Px | Dip then
                  Raw * Pixel_Type'Max (0.01, Self.Content_Scale)
               else
                  Raw));
      begin
         Result.Font_Size := Pix (Float (Own_Px));

         --  A line height in em or % is computed here, against the size
         --  just settled, so descendants inherit the length rather than
         --  apply the factor to their own fonts.
         if Result.Line_Height.Kind = LH_Length
           and then Result.Line_Height.Height.Unit in Em | Pct
         then
            Result.Line_Height :=
              (Kind   => LH_Length,
               Height =>
                 Pix (Result.Line_Height.Height.Amount
                      / (if Result.Line_Height.Height.Unit = Pct then 100.0 else 1.0)
                      * Float (Own_Px * Get_Active_Text_Scale)));

         --  So is an expression: its em and % as above, its other lengths
         --  as a line height in them is measured.
         elsif Result.Line_Height.Kind = LH_Length
           and then Result.Line_Height.Height.Unit = Calc
         then
            declare
               function Part (P : Length_Value) return Float is
                 (case P.Unit is
                     when Em  => P.Amount * Float (Own_Px * Get_Active_Text_Scale),
                     when Pct => P.Amount / 100.0 * Float (Own_Px * Get_Active_Text_Scale),
                     when others =>
                       Float (Html_Length_To_Px
                                (P, Self.Content_Scale,
                                 Container_Size  => Own_Px,
                                 Font_Size       => Own_Px,
                                 Root_Font_Size  => Root_Font_Px,
                                 Viewport_Width  => Content.Width,
                                 Viewport_Height => Content.Height)));
            begin
               Result.Line_Height :=
                 (Kind   => LH_Length,
                  Height => Pix (Adi.CSS_Calc.Evaluate (Result.Line_Height.Height, Part'Access)));
            end;
         end if;
      end Cascade_Font_Size;

      function Local_Length_To_Px
        (L              : Length_Value;
         Container_Size : Pixel_Type := 0.0;
         Font_Size      : Pixel_Type := Default_Font_Px (Self.Content_Scale))
         return Pixel_Type
      is
      begin
         return Html_Length_To_Px
           (L,
            Scale           => Self.Content_Scale,
            Container_Size  => Container_Size,
            Font_Size       => Font_Size,
            Root_Font_Size  => Root_Font_Px,
            Viewport_Width  => Content.Width,
            Viewport_Height => Content.Height);
      end Local_Length_To_Px;

      --  A declared size in pixels, or Pixel_Type'Last when there is none
      --  or it is a percentage of nothing.
      function Declared_Px
        (S : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style)
         return Pixel_Type is
        (if S.Kind = Fixed and then (not Adi.CSS_Calc.Has_Percent (S.Size) or else Of_Size > 0.0)
         then Local_Length_To_Px (S.Size, Of_Size, Local_Font_Size_Px (Style))
         else Pixel_Type'Last);

      --  A block's border-box width in normal flow, from width, min-width
      --  and max-width, with leftover space given to auto margins. Set is
      --  False when none of them applies and the block fills Avail less
      --  its margins. Percentages and auto margins drop out of intrinsic
      --  measuring.
      --  Fit_Min and Fit_Max, when not negative, are the content's widths
      --  an auto-width box shrinks to, as a table's does.
      procedure Size_Block_Width
        (Style    : Resolved_Style;
         Avail    : Pixel_Type;
         Of_W     : Pixel_Type;
         Insets_W : Pixel_Type;
         Margins  : in out Edge_Pixels;
         Set      : out Boolean;
         W        : out Pixel_Type;
         Fit_Min  : Pixel_Type := -1.0;
         Fit_Max  : Pixel_Type := -1.0;
         Aligned  : Descendant_Align := Align_None)
      is
         Normal : constant Boolean := Flow.Sizing = Normal_Sizing;
         Pct_Of : constant Pixel_Type := (if Normal then Of_W else 0.0);
         Auto_W : constant Pixel_Type :=
           Pixel_Type'Max (0.0, Avail - Margins.Left - Margins.Right);
         Min_W  : constant Pixel_Type := Declared_Px (Style.Min_Width, Pct_Of, Style);
      begin
         W := Declared_Px (Style.Width, Pct_Of, Style);
         if W = Pixel_Type'Last then
            W := (if Fit_Max < 0.0 then Auto_W
                  else Pixel_Type'Max (Fit_Min, Pixel_Type'Min (Fit_Max, Auto_W)));
         end if;
         W := Pixel_Type'Min (W, Declared_Px (Style.Max_Width, Pct_Of, Style));
         if Min_W /= Pixel_Type'Last then
            W := Pixel_Type'Max (W, Min_W);
         end if;
         W := Pixel_Type'Max (W, Insets_W);
         Set := W /= Auto_W;

         if Set and then Normal and then Style.Margin (Left).Kind = Auto then
            declare
               Free : constant Pixel_Type := Avail - W - Margins.Left - Margins.Right;
            begin
               if Free > 0.0 then
                  Margins.Left := Margins.Left
                    + (if Style.Margin (Right).Kind = Auto then Free / 2.0 else Free);
               end if;
            end;

         --  A box narrower than its room, without auto margins, sits
         --  where an ancestor's align attribute or center puts it.
         elsif Set and then Normal and then Aligned in Align_Center | Align_Right
           and then Style.Margin (Right).Kind /= Auto
         then
            declare
               Free : constant Pixel_Type := Avail - W - Margins.Left - Margins.Right;
            begin
               if Free > 0.0 then
                  Margins.Left := Margins.Left
                    + (if Aligned = Align_Center then Free / 2.0 else Free);
               end if;
            end;

         --  Over-constrained in an rtl containing block, a width, min- or
         --  max-width deciding it, the left margin gives way: the box
         --  sits at the right, and one too wide reaches out at the left.
         elsif Set and then Normal and then Current_Line_RTL
           and then Aligned = Align_None
           and then Style.Margin (Right).Kind /= Auto
         then
            Margins.Left := Avail - W - Margins.Right;
         end if;
      end Size_Block_Width;

      --  The containing block's content edges, and its width: what
      --  percentages, nested blocks and containers are measured against.
      function Block_Width return Pixel_Type is
        (Pixel_Type'Max (0.0, Block_Right - Block_Left));

      --  Where the line being filled goes down from: below any margin
      --  still pending above it.
      function Line_Top return Pixel_Type is (Y + Pending_Margin);

      --  Where the line being filled may start and must end: the block's
      --  edges, less the floats beside the line.
      procedure Line_Range (Start, Stop : out Pixel_Type) is
      begin
         if Adi.HTML_Floats.Is_Empty (Flow.Floats) then
            Start := Block_Left;
            Stop := Block_Right;
         else
            Adi.HTML_Floats.Free_Range
              (Flow.Floats, Line_Top, Current_Line_H, Block_Left, Block_Right, Start, Stop);
         end if;
      end Line_Range;

      function Line_Start return Pixel_Type is
         Start, Stop : Pixel_Type;
      begin
         Line_Range (Start, Stop);
         return Start;
      end Line_Start;

      function Line_End return Pixel_Type is
         Start, Stop : Pixel_Type;
      begin
         Line_Range (Start, Stop);
         return Stop;
      end Line_End;

      function Current_Line_Width return Pixel_Type is
      begin
         return Pixel_Type'Max (0.0, Line_End - Line_Start);
      end Current_Line_Width;

      function Has_Line_Content return Boolean is
      begin
         return X > Line_Start or else Natural (Line_Runs.Length) > 0;
      end Has_Line_Content;

      --  A line nothing is on yet, beside floats leaving it too little
      --  room for its first content Need wide and Height high, goes down
      --  to where that fits, or below the floats; what is before the
      --  content on it, an indent or a box's start, goes along.
      --  Whether Make_Room could move the line: nothing on it, and floats
      --  narrowing it. Cheap, so a caller measures only when it is True.
      function Room_Wanted return Boolean is
        (Natural (Line_Runs.Length) = 0
         and then not Adi.HTML_Floats.Is_Empty (Flow.Floats)
         and then Current_Line_Width < Block_Width);

      procedure Make_Room (Need, Height : Pixel_Type) is
         Old_Start : constant Pixel_Type := Line_Start;
         New_Y, Start, Stop : Pixel_Type;
      begin
         if not Room_Wanted or else X + Need <= Line_End then
            return;
         end if;
         Adi.HTML_Floats.Fit
           (Flow.Floats, Need + (X - Old_Start), Pixel_Type'Max (Height, Current_Line_H), Line_Top,
            Block_Left, Block_Right, New_Y, Start, Stop);
         if New_Y > Line_Top then
            Y := New_Y - Pending_Margin;
            declare
               Shift : constant Pixel_Type := Line_Start - Old_Start;
            begin
               X := X + Shift;
               --  A box already open on the line starts where it now is.
               for B of Flow.Open_Boxes loop
                  if B.Frag_X >= 0.0 then
                     B.Frag_X := B.Frag_X + Shift;
                  end if;
               end loop;
            end;
         end if;
      end Make_Room;

      --  An HTML integer: leading whitespace, an optional sign, then
      --  digits; anything after them is ignored.
      function Parse_Integer
        (Text  : String;
         Value : out Integer) return Boolean
      is
         I        : Natural := Text'First;
         Negative : Boolean := False;
         Mag      : Long_Long_Integer := 0;
      begin
         Value := 0;
         while I <= Text'Last and then Is_Whitespace (Text (I)) loop
            I := I + 1;
         end loop;
         if I <= Text'Last and then Text (I) in '+' | '-' then
            Negative := Text (I) = '-';
            I := I + 1;
         end if;
         if I > Text'Last or else Text (I) not in '0' .. '9' then
            return False;
         end if;
         while I <= Text'Last and then Text (I) in '0' .. '9' loop
            Mag := Long_Long_Integer'Min
              (Long_Long_Integer (Integer'Last),
               Mag * 10 + Long_Long_Integer (Character'Pos (Text (I)) - Character'Pos ('0')));
            I := I + 1;
         end loop;
         Value := Integer (if Negative then -Mag else Mag);
         return True;
      end Parse_Integer;

      function Find_List_Context (Node_Index : Natural) return Natural is
      begin
         if Node_Index = 0 then
            return 0;
         end if;

         for I in reverse 1 .. Natural (List_Stack.Length) loop
            if List_Stack.Element (Positive (I)).Node_Index = Positive (Node_Index) then
               return I;
            end if;
         end loop;

         return 0;
      end Find_List_Context;

      function Marker_Image_For
        (Kind : List_Style_Type_Kind) return Image_Handle
      is
      begin
         Ensure_Marker_Images;
         case Kind is
            when List_Style_Disc   =>
               return Adi.Image.To_Handle (Disc_Marker);
            when List_Style_Circle =>
               return Adi.Image.To_Handle (Circle_Marker);
            when List_Style_Square =>
               return Adi.Image.To_Handle (Square_Marker);
            when others            => return Adi.Image.Null_Image_Handle;
         end case;
      end Marker_Image_For;

      function Marker_Text_For
        (Style          : Resolved_Style;
         Ordered_Number : Integer) return String
      is
      begin
         case Style.List_Style_Type.Kind is
            --  In rtl the full stop goes left of the number, where the
            --  bidi algorithm puts it.
            when List_Style_Decimal =>
               return (if Style.Direction = Dir_RTL
                       then "." & Trimmed (Integer'Image (Ordered_Number))
                       else Trimmed (Integer'Image (Ordered_Number)) & ".");
            when List_Style_Custom_String =>
               return Text_Of (Style.List_Style_Type.Marker);
            when others =>
               return "";
         end case;
      end Marker_Text_For;

      procedure Resolve_List_Marker
        (Style          : Resolved_Style;
         Ordered_Number : Integer;
         Marker         : out List_Marker_Run;
         Marker_Width   : out Pixel_Type;
         Marker_Height  : out Pixel_Type)
      is
      begin
         Marker := (Kind => No_Marker);
         Marker_Width := 0.0;
         Marker_Height := 0.0;

         --  list-style-image takes precedence
         if Style.List_Style_Image.Kind = List_Image_URL then
            declare
               URI : constant String := Text_Of (Style.List_Style_Image.URI);
               Img : constant Adi.Image.Image_Handle := Resolve_Image (Self, URI);
               W   : Pixel_Type := 0.0;
               H   : Pixel_Type := 0.0;
               Target_H : constant Pixel_Type := Pixel_Type'Max
                 (4.0,
                 Measure_Line_Height
                    (Style,
                     Self.Content_Scale,
                     Root_Font_Px,
                     Content.Width,
                     Content.Height) * 0.72);
            begin
               if Adi.Image.Is_Valid (Img) then
                  Adi.Image.Get_Size (Img, W, H);
                  if H > 0.0 then
                     Marker_Height := Target_H;
                     Marker_Width := Pixel_Type'Max (1.0, Target_H * (W / H));
                     Marker := (Kind => Image_Marker,
                                Img  => Img);
                     return;
                  end if;
               end if;
            end;
         end if;

         --  SVG image markers for disc/circle/square
         case Style.List_Style_Type.Kind is
            when List_Style_Disc | List_Style_Circle | List_Style_Square =>
               declare
                  Img : constant Image_Handle :=
                    Marker_Image_For (Style.List_Style_Type.Kind);
                  Target_H : constant Pixel_Type := Pixel_Type'Max
                    (4.0,
                     Measure_Line_Height
                       (Style,
                        Self.Content_Scale,
                        Root_Font_Px,
                        Content.Width,
                        Content.Height) * 0.55);
               begin
                  if Img /= Adi.Image.Null_Image_Handle then
                     Marker_Height := Target_H;
                     Marker_Width := Target_H;
                     Marker := (Kind => Image_Marker,
                                Img  => Img);
                     return;
                  end if;
               end;
            when others =>
               null;
         end case;

         --  Text markers (decimal, custom)
         declare
            Marker_Text : constant String :=
              Marker_Text_For (Style, Ordered_Number);
            Marker_Size : Size_2D;
         begin
            if Marker_Text'Length = 0 then
               return;
            end if;

            Marker_Size :=
              Measure_Text
                (Style,
                 Marker_Text,
                 Self.Content_Scale,
                 Root_Font_Px,
                 Content.Width,
                 Content.Height);
            Marker_Width := Pixel_Type'Max (1.0, Marker_Size.Width);
            Marker_Height := Pixel_Type'Max
              (1.0,
               Measure_Line_Height
                 (Style,
                  Self.Content_Scale,
                  Root_Font_Px,
                  Content.Width,
                  Content.Height));
            Marker := (Kind => Text_Marker,
                       Text => To_Unbounded_String (Marker_Text));
         end;
      end Resolve_List_Marker;

      --  A shown summary's marker: a disclosure triangle, pointing down
      --  while Details is open, unless the summary's own rules name a
      --  list-style-type or list-style-image; inside unless they name a
      --  list-style-position.
      procedure Resolve_Summary_Marker
        (Summary, Details : Positive;
         Style            : Resolved_Style;
         Marker           : out List_Marker_Run;
         Marker_Width     : out Pixel_Type;
         Marker_Height    : out Pixel_Type;
         Outside          : out Boolean)
      is
         Own_Type, Own_Position : Boolean;
      begin
         Ensure_Cascade (Self, Summary);
         declare
            Rules : Style_Rules renames Self.Cascades (Summary).Rules;
         begin
            Own_Type := Opt_List_Style_Type.Is_Specified (Rules.List_Style_Type)
              or else Opt_List_Style_Image.Is_Specified (Rules.List_Style_Image);
            Own_Position := Opt_List_Style_Position.Is_Specified (Rules.List_Style_Position);
         end;
         Outside := Own_Position and then Style.List_Style_Position = List_Outside;
         if Own_Type then
            Resolve_List_Marker (Style, 0, Marker, Marker_Width, Marker_Height);
            return;
         end if;
         Ensure_Marker_Images;
         Marker_Height := Pixel_Type'Max
           (4.0,
            Measure_Line_Height
              (Style, Self.Content_Scale, Root_Font_Px, Content.Width, Content.Height)
            * 0.55);
         Marker_Width := Marker_Height;
         Marker := (Kind => Image_Marker,
                    Img  => Adi.Image.To_Handle
                              (if Self.Details.Element (Details).Open then Open_Marker
                               else Closed_Marker));
      end Resolve_Summary_Marker;

      --  An outside marker is being placed: beside the line, never
      --  wrapping it.
      Placing_Marker : Boolean := False;

      procedure Add_Outside_Marker_Run
        (Marker       : List_Marker_Run;
         Marker_Width : Pixel_Type;
         Marker_Height : Pixel_Type;
         Marker_Gap   : Pixel_Type;
         Style        : Resolved_Style)
      is
         Saved_X  : constant Pixel_Type := X;
         --  Before the content edge Saved_X: at its right in rtl.
         Marker_X : constant Pixel_Type :=
           (if Style.Direction = Dir_RTL then Saved_X + Marker_Gap
            else Saved_X - Marker_Gap - Marker_Width);
         Runs     : constant Natural := Natural (Line_Runs.Length);
      begin
         Placing_Marker := True;
         case Marker.Kind is
            when No_Marker =>
               null;
            when Text_Marker =>
               X := Marker_X;
               Add_Text_Run (To_String (Marker.Text), "", Style);
               X := Saved_X;
            when Image_Marker =>
               X := Marker_X;
               Add_Image_Run (Marker.Img, Marker_Width, Marker_Height, "",
                              Style);
               X := Saved_X;
         end case;
         Placing_Marker := False;
         for R in Runs + 1 .. Natural (Line_Runs.Length) loop
            Line_Runs.Reference (R).Marker := True;
         end loop;
      end Add_Outside_Marker_Run;

      --  Places the outside markers still waiting for a line on the
      --  current one, each at its own item's content edge. CSS puts an
      --  outside marker on its item's first line box, which may be inside
      --  a block that opens the item.
      procedure Place_Pending_Markers is
         Waiting : constant Pending_Marker_Vectors.Vector := Flow.Pending_Markers;
         Saved_X : constant Pixel_Type := X;
      begin
         Flow.Pending_Markers.Clear;
         for M of Waiting loop
            X := M.Left;
            Add_Outside_Marker_Run (M.Marker, M.Width, M.Height, M.Gap, M.Style);
         end loop;
         X := Saved_X;
      end Place_Pending_Markers;

      procedure Add_Inside_Marker_Run
        (Marker       : List_Marker_Run;
         Marker_Width : Pixel_Type;
         Marker_Height : Pixel_Type;
         Marker_Gap   : Pixel_Type;
         Style        : Resolved_Style)
      is
         Runs : constant Natural := Natural (Line_Runs.Length);
      begin
         case Marker.Kind is
            when No_Marker =>
               null;
            when Text_Marker =>
               Placing_Inside_Marker := True;
               Add_Text_Run (To_String (Marker.Text), "", Style);
               Placing_Inside_Marker := False;
               X := X + Marker_Gap;
            when Image_Marker =>
               Placing_Inside_Marker := True;
               Add_Image_Run (Marker.Img, Marker_Width, Marker_Height, "",
                              Style);
               Placing_Inside_Marker := False;
               X := X + Marker_Gap;
         end case;
         --  A reordered line places the marker with its gap.
         if Marker.Kind /= No_Marker and then Natural (Line_Runs.Length) > Runs then
            Line_Runs.Reference (Line_Runs.Last_Index).Gap := Marker_Gap;
         end if;
      end Add_Inside_Marker_Run;

      procedure Sync_Line_Heights is
      begin
         for Run of Line_Runs loop
            declare
               Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
            begin
               --  Images are replaced content: they render at their used
               --  size (explicit CSS box or intrinsic dimensions) and are
               --  never stretched to the line box — standard CSS
               --  behavior. Only text runs take the line-box height;
               --  their geometry is the line box (selection/backgrounds)
               --  and the glyphs are unaffected by it.
               if Item_Ref.Kind /= Image_Item then
                  Item_Ref.Geometry.Height := Pixel_Type'Max (Item_Ref.Geometry.Height, Current_Line_H);
               end if;
            end;
         end loop;
      end Sync_Line_Heights;

      procedure Shift_Line (Delta_Y : Pixel_Type) is
      begin
         if Delta_Y <= 0.0 then
            return;
         end if;

         for Run of Line_Runs loop
            declare
               Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
            begin
               if Item_Ref.Kind = Text_Item then
                  Item_Ref.Text_Offset_Y := Item_Ref.Text_Offset_Y + Delta_Y;
               else
                  Item_Ref.Geometry.Y := Item_Ref.Geometry.Y + Delta_Y;
               end if;
            end;

            if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
               declare
                  Link_Ref : Link_Fragment renames
                    Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
               begin
                  Link_Ref.Geometry.Y := Link_Ref.Geometry.Y + Delta_Y;
               end;
            end if;
         end loop;
      end Shift_Line;

      procedure Emit_Box_Fragments (Shift_X : Pixel_Type);
      procedure Join_Line (Upto : Natural);

      --  The line's boxes forgotten, once it is laid out.
      procedure Clear_Line_Boxes is
      begin
         for B of Flow.Open_Boxes loop
            B.Line_Box := 0;
            B.Slot_Level := -1;
         end loop;
         Flow.Line_Boxes.Clear;
         Flow.Line_Slots.Clear;
         Flow.Line_Marks.Clear;
         Flow.Line_Seq := 0;
      end Clear_Line_Boxes;

      procedure Finalize_Line is
         Used_Width : Pixel_Type := Pixel_Type'Max (0.0, X - Line_Start);
         Available_Width : constant Pixel_Type := Current_Line_Width;
         Shift_X : Pixel_Type := 0.0;
         --  How far an outside marker moves: with the line's start edge.
         Marker_Shift : Pixel_Type := 0.0;

         --  An rtl line is laid out from the left and mirrored within the
         --  width it takes, its markers aside: its first run ends up
         --  rightmost, and an inline box's first fragment holds its
         --  right edge.
         procedure Mirror_Line is
            Sum : constant Pixel_Type := 2.0 * Line_Start + Used_Width;
         begin
            for Run of Line_Runs loop
               if not Run.Marker then
                  declare
                     It : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
                  begin
                     It.Geometry.X := Sum - It.Geometry.X - It.Geometry.Width;
                  end;
                  if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
                     declare
                        Link_Ref : Link_Fragment renames
                          Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
                     begin
                        Link_Ref.Geometry.X :=
                          Sum - Link_Ref.Geometry.X - Link_Ref.Geometry.Width;
                     end;
                  end if;
               end if;
            end loop;
            for F of Flow.Line_Fragments loop
               declare
                  X1   : constant Pixel_Type := F.X1;
                  Left : constant Boolean := F.Has_Left;
               begin
                  F.X1 := Sum - F.X2;
                  F.X2 := Sum - X1;
                  F.Has_Left := F.Has_Right;
                  F.Has_Right := Left;
               end;
            end loop;
         end Mirror_Line;

         --  The line in visual order (UAX #9 L1, L2) from Line_Start: its
         --  runs by their levels, white space at its end at the
         --  paragraph's; each box broken into the fragments its content
         --  makes there, its edges assigned in visual order (CSS Writing
         --  Modes 3, 2.4.5 Reordering-induced Box Fragmentation): by its
         --  parent's direction, its start edges on the outermost fragment
         --  of its first line, its end edges on that of its last.
         procedure Reorder_Line is
            Boxes  : Line_Box_Vectors.Vector renames Flow.Line_Boxes;
            NB     : constant Natural := Natural (Boxes.Length);
            Atoms  : Line_Atom_Vectors.Vector;
            Walk   : Box_Walk_Vectors.Vector;
            Extras : Node_Index_Vectors.Vector;
            Stack  : Node_Index_Vectors.Vector;
            Path   : Node_Index_Vectors.Vector;
            Cursor : Pixel_Type := Line_Start;

            function All_Spaces (It : Item) return Boolean is
               T : constant String := To_String (It.Text_Content);
            begin
               return It.Kind = Text_Item
                 and then (for all C of T => C = ' ' or else C = ASCII.HT);
            end All_Spaces;

            function Left_Edge (E : Positive) return Boolean is
              (if Boxes (E).Box.Parent_RTL then Boxes (E).Has_End else Boxes (E).Has_Start);
            function Right_Edge (E : Positive) return Boolean is
              (if Boxes (E).Box.Parent_RTL then Boxes (E).Has_Start else Boxes (E).Has_End);

            procedure Open_Fragment (E : Positive; P : Positive) is
               B : Inline_Box renames Boxes (E).Box;
               W : Box_Walk renames Walk.Reference (E).Element.all;
            begin
               W.Has_Left := P = W.Min_P and then Left_Edge (E);
               if W.Has_Left then
                  Cursor := Cursor + B.Margin.Left;
                  W.X1 := Cursor;
                  Cursor := Cursor + B.Border.Left + B.Padding.Left;
               else
                  W.X1 := Cursor;
               end if;
               W.Open := True;
            end Open_Fragment;

            --  The next item E kept, 0 when none is left.
            function Next_Slot (E : Positive) return Natural is
               W : Box_Walk renames Walk.Reference (E).Element.all;
            begin
               if not W.Primary_Used and then Boxes (E).Primary /= 0 then
                  W.Primary_Used := True;
                  return Boxes (E).Primary;
               elsif W.Extra_Used < W.Extra_Count then
                  W.Extra_Used := W.Extra_Used + 1;
                  return Flow.Line_Slots (Extras (W.Extra_First + W.Extra_Used)).Slot;
               end if;
               return 0;
            end Next_Slot;

            procedure Close_Fragment (E : Positive; P : Natural) with No_Inline is
               B         : Inline_Box := Boxes (E).Box;
               Has_Right : constant Boolean := P = Walk (E).Max_P and then Right_Edge (E);
               X2        : Pixel_Type;
               Slot      : Natural := 0;
            begin
               if Has_Right then
                  Cursor := Cursor + B.Padding.Right + B.Border.Right;
               end if;
               X2 := Cursor;
               if Has_Right then
                  Cursor := Cursor + B.Margin.Right;
               end if;
               Walk.Reference (E).Open := False;
               if B.Drawn then
                  Slot := Next_Slot (E);
                  if Slot = 0 then
                     B.Drawn := False;
                     Self.Stats.Bidi_Undrawn := Self.Stats.Bidi_Undrawn + 1;
                  end if;
               end if;
               if B.Drawn or else Length (B.Href) > 0 or else B.Toggles then
                  Flow.Line_Fragments.Append
                    (Box_Fragment'(Box => B, Slot => Slot, X1 => Walk (E).X1, X2 => X2,
                                   Has_Left => Walk (E).Has_Left, Has_Right => Has_Right));
               end if;
            end Close_Fragment;
            --  Kept items no fragment took draw nothing.
            procedure Blank_Spares with No_Inline is
               Blank : Resolved_Handle := Default_Handle;
               Have_Blank : Boolean := False;
            begin
               for E in 1 .. NB loop
                  declare
                     Spare : Natural := Next_Slot (E);
                  begin
                     while Spare /= 0 loop
                        if not Have_Blank then
                           Blank := Intern (Resolved_Style'(others => <>));
                           Have_Blank := True;
                        end if;
                        declare
                           It : Item := Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0);
                        begin
                           It.Has_Style_Override := True;
                           It.Style_Override := Blank;
                           Result.Items.Replace_Element (Spare, It);
                        end;
                        Spare := Next_Slot (E);
                     end loop;
                  end;
               end loop;
            end Blank_Spares;
            --  An empty box takes the level of the nearest atom inside the
            --  box around it, so that it does not split that box; with
            --  none, the level before it stands.
            procedure Level_Empty_Boxes with No_Inline is
            begin
               for K in 1 .. Natural (Atoms.Length) loop
                  if Atoms (K).Run = 0 and then Atoms (K).Box /= 0
                    and then Boxes (Atoms (K).Box).Parent /= 0
                  then
                     declare
                        Around : constant Positive := Boxes (Atoms (K).Box).Parent;

                        --  The nearest atom from K by Step that is not a mark,
                        --  0 for none.
                        function Neighbour (Step : Integer) return Natural is
                           J : Integer := K + Step;
                        begin
                           while J in 1 .. Natural (Atoms.Length) loop
                              if Atoms (J).Run /= 0 or else Atoms (J).Box /= 0 then
                                 return J;
                              end if;
                              J := J + Step;
                           end loop;
                           return 0;
                        end Neighbour;

                        function Inside (J : Natural) return Boolean is
                           E : Natural := (if J = 0 then 0 else Atoms (J).Box);
                        begin
                           while E /= 0 loop
                              if E = Around then
                                 return True;
                              end if;
                              E := Boxes (E).Parent;
                           end loop;
                           return False;
                        end Inside;

                        Before : constant Natural := Neighbour (-1);
                        After  : constant Natural := Neighbour (1);
                     begin
                        if Inside (Before) then
                           Atoms.Reference (K).Level := Atoms (Before).Level;
                        elsif Inside (After) then
                           Atoms.Reference (K).Level := Atoms (After).Level;
                        end if;
                     end;
                  end if;
               end loop;
            end Level_Empty_Boxes;

            --  The atoms placed in visual order, and the fragments of the
            --  boxes around them.
            procedure Place_Atoms with No_Inline is
            begin
               declare
                  N_Atoms : constant Positive := Natural (Atoms.Length);
                  Levels_H : Adi.Bidi.Algorithm.Level_Arrays.Holder (1, N_Atoms);
                  Levels   : Adi.Bidi.Algorithm.Level_Array renames Levels_H.Data.all;
                  Order_H  : Adi.Bidi.Algorithm.Index_Arrays.Holder (1, N_Atoms);
                  Order    : Adi.Bidi.Algorithm.Index_Array renames Order_H.Data.all;
                  --  The last run placed, and the last empty box.
                  Last_Placed : Natural := 0;
                  Last_Empty  : Natural := 0;
                  --  The fragments of boxes holding no runs open, innermost
                  --  last.
                  Empty_Stack : Node_Index_Vectors.Vector;

                  procedure Close_Empty (At_P : Natural) is
                  begin
                     while not Empty_Stack.Is_Empty loop
                        Close_Fragment (Empty_Stack.Last_Element, At_P);
                        Empty_Stack.Delete_Last;
                     end loop;
                  end Close_Empty;
               begin
                  for K in 1 .. N_Atoms loop
                     Levels (K) := Atoms (K).Level;
                  end loop;
                  Adi.Bidi.Algorithm.Visual_Order (Levels, Order);

                  --  Each box's first and last visual place, its inner boxes'
                  --  counted in (they come after it): of its runs when it has
                  --  any, else of its empty boxes. An empty box takes no part
                  --  in the fragments of a box around it that holds runs.
                  for P in 1 .. N_Atoms loop
                     declare
                        A : constant Line_Atom := Atoms (Order (P));
                     begin
                        if A.Box /= 0 then
                           declare
                              W : Box_Walk renames Walk.Reference (A.Box).Element.all;
                           begin
                              if A.Run /= 0 then
                                 W.Run_Min := Natural'Min (W.Run_Min, P);
                                 W.Run_Max := Natural'Max (W.Run_Max, P);
                              end if;
                              W.Min_P := Natural'Min (W.Min_P, P);
                              W.Max_P := Natural'Max (W.Max_P, P);
                           end;
                        end if;
                     end;
                  end loop;
                  for E in reverse 1 .. NB loop
                     if Boxes (E).Parent /= 0 then
                        declare
                           W : Box_Walk renames Walk.Reference (Boxes (E).Parent).Element.all;
                        begin
                           W.Run_Min := Natural'Min (W.Run_Min, Walk (E).Run_Min);
                           W.Run_Max := Natural'Max (W.Run_Max, Walk (E).Run_Max);
                           W.Min_P := Natural'Min (W.Min_P, Walk (E).Min_P);
                           W.Max_P := Natural'Max (W.Max_P, Walk (E).Max_P);
                        end;
                     end if;
                  end loop;
                  for E in 1 .. NB loop
                     if Walk (E).Run_Max > 0 then
                        Walk.Reference (E).Min_P := Walk (E).Run_Min;
                        Walk.Reference (E).Max_P := Walk (E).Run_Max;
                     end if;
                  end loop;

                  for P in 1 .. N_Atoms loop
                     declare
                        A : constant Line_Atom := Atoms (Order (P));
                        E : Natural := A.Box;
                     begin
                        --  A mark has no width and no box: fragments go on
                        --  over it.
                        if A.Run /= 0 then
                           Close_Empty (Last_Empty);
                           Path.Clear;
                           while E /= 0 and then not Walk (E).Open loop
                              Path.Append (E);
                              E := Boxes (E).Parent;
                           end loop;
                           while not Stack.Is_Empty and then Stack.Last_Element /= E loop
                              Close_Fragment (Stack.Last_Element, Last_Placed);
                              Stack.Delete_Last;
                           end loop;
                           for K in reverse 1 .. Natural (Path.Length) loop
                              Open_Fragment (Path (K), P);
                              Stack.Append (Path (K));
                           end loop;
                           declare
                              Run : constant Line_Run_Record := Line_Runs (A.Run);
                              --  A gap is on the run's end side.
                              Item_X : constant Pixel_Type :=
                                (if A.Level mod 2 = 1 then Cursor + A.Gap else Cursor);
                           begin
                              Result.Items.Reference (Run.Item_Index).Geometry.X := Item_X;
                              if Run.Link_Index > 0
                                and then Run.Link_Index <= Natural (Result.Links.Length)
                              then
                                 Result.Links.Reference (Run.Link_Index).Geometry.X := Item_X;
                              end if;
                           end;
                           Cursor := Cursor + A.Width;
                           Last_Placed := P;
                        elsif A.Box /= 0 then
                           --  An empty box opens its own fragment and those
                           --  of the boxes around it that hold no runs, beside
                           --  the fragments open around it.
                           Path.Clear;
                           while E /= 0 and then Walk (E).Run_Max = 0 loop
                              Path.Append (E);
                              E := Boxes (E).Parent;
                           end loop;
                           while not Empty_Stack.Is_Empty
                             and then not Path.Contains (Empty_Stack.Last_Element)
                           loop
                              Close_Fragment (Empty_Stack.Last_Element, Last_Empty);
                              Empty_Stack.Delete_Last;
                           end loop;
                           for K in reverse 1 .. Natural (Path.Length) loop
                              if not Walk (Path (K)).Open then
                                 Open_Fragment (Path (K), P);
                                 Empty_Stack.Append (Path (K));
                              end if;
                           end loop;
                           Last_Empty := P;
                        end if;
                     end;
                  end loop;
                  Close_Empty (Last_Empty);
                  while not Stack.Is_Empty loop
                     Close_Fragment (Stack.Last_Element, Last_Placed);
                     Stack.Delete_Last;
                  end loop;
               end;
            end Place_Atoms;

         begin
            Flow.Line_Fragments.Clear;
            Walk.Set_Length (Ada.Containers.Count_Type (NB));
            for E in 1 .. NB loop
               Walk.Replace_Element (E, (others => <>));
            end loop;
            for R of Line_Runs loop
               if not R.Marker and then R.Box /= 0 then
                  Walk.Reference (R.Box).Own := Walk (R.Box).Own + 1;
               end if;
            end loop;
            for E in 1 .. NB loop
               if Boxes (E).Parent /= 0 then
                  Walk.Reference (Boxes (E).Parent).Kids := Walk (Boxes (E).Parent).Kids + 1;
               end if;
            end loop;

            --  The atoms in logical order: a box with nothing in it on the
            --  line stands where it joined it, and the marks where they
            --  were made, in the order both came.
            declare
               Marks    : Line_Mark_Vectors.Vector renames Flow.Line_Marks;
               Next_Box : Positive := 1;
               Next_Mark : Positive := 1;

               procedure Add_Empty_Boxes (Upto : Natural) is
               begin
                  loop
                     declare
                        Box_Due  : constant Boolean :=
                          Next_Box <= NB and then Boxes (Next_Box).Run_Pos <= Upto;
                        Mark_Due : constant Boolean :=
                          Next_Mark <= Natural (Marks.Length)
                          and then Marks (Next_Mark).Run_Pos <= Upto;
                     begin
                        exit when not Box_Due and then not Mark_Due;
                        if Mark_Due
                          and then (not Box_Due or else Marks (Next_Mark).Seq < Boxes (Next_Box).Seq)
                        then
                           Atoms.Append
                             (Line_Atom'(Run => 0, Box => 0, Width => 0.0,
                                         Level => Marks (Next_Mark).Level, Gap => 0.0));
                           Next_Mark := Next_Mark + 1;
                        else
                           if Walk (Next_Box).Own = 0 and then Walk (Next_Box).Kids = 0 then
                              Atoms.Append
                                (Line_Atom'(Run   => 0,
                                            Box   => Next_Box,
                                            Width => 0.0,
                                            Level => (if Atoms.Is_Empty then Flow.Bidi_Para
                                                      else Atoms.Last_Element.Level),
                                            Gap   => 0.0));
                           end if;
                           Next_Box := Next_Box + 1;
                        end if;
                     end;
                  end loop;
               end Add_Empty_Boxes;
            begin
               for K in 1 .. Natural (Line_Runs.Length) loop
                  Add_Empty_Boxes (K - 1);
                  if not Line_Runs (K).Marker then
                     Atoms.Append
                       (Line_Atom'(Run   => K,
                                   Box   => Line_Runs (K).Box,
                                   Width => Result.Items (Line_Runs (K).Item_Index).Geometry.Width
                                            + Line_Runs (K).Gap,
                                   Level => Line_Runs (K).Level,
                                   Gap   => Line_Runs (K).Gap));
                  end if;
               end loop;
               Add_Empty_Boxes (Natural'Last);
            end;
            if Atoms.Is_Empty then
               return;
            end if;

            Level_Empty_Boxes;

            --  L1: white space at the line's end, and the isolate controls
            --  among it. An empty box is no character, and white space in
            --  a box keeps its level: drawing nothing, it would only split
            --  the box.
            for K in reverse 1 .. Natural (Atoms.Length) loop
               if Atoms (K).Box /= 0 then
                  exit when Atoms (K).Run /= 0
                    and then not All_Spaces (Result.Items (Line_Runs (Atoms (K).Run).Item_Index));
               else
                  exit when Atoms (K).Run /= 0
                    and then not All_Spaces (Result.Items (Line_Runs (Atoms (K).Run).Item_Index));
                  Atoms.Reference (K).Level := Flow.Bidi_Para;
               end if;
            end loop;

            --  The items each box kept past its first, grouped by box.
            declare
               Fill : Natural := 0;
            begin
               for S of Flow.Line_Slots loop
                  Walk.Reference (S.Owner).Extra_Count := Walk (S.Owner).Extra_Count + 1;
               end loop;
               for E in 1 .. NB loop
                  Walk.Reference (E).Extra_First := Fill;
                  Fill := Fill + Walk (E).Extra_Count;
               end loop;
               Extras.Set_Length (Ada.Containers.Count_Type (Fill));
               for E in 1 .. NB loop
                  Walk.Reference (E).Extra_Used := 0;
               end loop;
               for K in 1 .. Natural (Flow.Line_Slots.Length) loop
                  declare
                     W : Box_Walk renames Walk.Reference (Flow.Line_Slots (K).Owner).Element.all;
                  begin
                     W.Extra_Used := W.Extra_Used + 1;
                     Extras.Replace_Element (W.Extra_First + W.Extra_Used, K);
                  end;
               end loop;
               for E in 1 .. NB loop
                  Walk.Reference (E).Extra_Used := 0;
               end loop;
            end;

            Place_Atoms;

            Blank_Spares;

            Used_Width := Pixel_Type'Max (0.0, Cursor - Line_Start);
            X := Line_Start + Used_Width;
         end Reorder_Line;
      begin
         Sync_Line_Heights;

         --  Runs aligned to the line's top or bottom, now that its height
         --  is known.
         for Run of Line_Runs loop
            if Run.Align in VA_Top | VA_Bottom then
               declare
                  It  : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
                  Off : constant Pixel_Type :=
                    (if Run.Align = VA_Top then 0.0 else Current_Line_H - Run.Height);
               begin
                  if It.Kind = Text_Item then
                     It.Text_Offset_Y := Off;
                  else
                     It.Geometry.Y := Y + Off;
                     if Run.Link_Index > 0 then
                        Result.Links.Reference (Run.Link_Index).Geometry.Y := Y + Off;
                     end if;
                  end if;
               end;
            end if;
         end loop;

         --  On a reordered line, an open box with nothing in it yet but
         --  its start edges stands where it opened.
         if Flow.Bidi_Block then
            for I in 1 .. Natural (Flow.Open_Boxes.Length) loop
               if Flow.Open_Boxes (I).Frag_X >= 0.0 and then not Flow.Open_Boxes (I).Carry then
                  Join_Line (I);
               end if;
            end loop;
         end if;

         --  An open box's fragment on this line runs to its end.
         for B of Flow.Open_Boxes loop
            if B.Frag_X >= 0.0 and then not B.Carry then
               Flow.Line_Fragments.Append
                 (Box_Fragment'(Box => B, Slot => B.Slot, X1 => B.Frag_X, X2 => X,
                                Has_Left => B.First, Has_Right => False));
               B.First := False;
               B.Frag_X := -1.0;
               B.Slot := 0;
            end if;
         end loop;

         if Flow.Bidi_Block then
            Reorder_Line;
         elsif Current_Line_RTL then
            Mirror_Line;
         end if;
         Clear_Line_Boxes;

         if Natural (Line_Runs.Length) = 0 then
            Emit_Box_Fragments (0.0);
            return;
         end if;

         Flow.Extent := Pixel_Type'Max (Flow.Extent, X + Flow.Right_Inset);

         --  start and end by the line's direction; justify, not
         --  implemented, as start.
         case Adi.Bidi.Physical_Align
                (Current_Line_Align, (if Current_Line_RTL then Dir_RTL else Dir_LTR))
         is
            when Text_Center =>
               if Used_Width < Available_Width then
                  Shift_X := (Available_Width - Used_Width) / 2.0;
               end if;
            when Text_Right =>
               if Used_Width < Available_Width then
                  Shift_X := Available_Width - Used_Width;
               end if;
            when Text_Justify | Text_Start | Text_End =>
               if Current_Line_RTL and then Used_Width < Available_Width then
                  Shift_X := Available_Width - Used_Width;
               end if;
            when Text_Left =>
               null;
         end case;
         Marker_Shift :=
           (if Current_Line_RTL and then Used_Width < Available_Width
            then Shift_X - (Available_Width - Used_Width) else Shift_X);

         for Run of Line_Runs loop
            declare
               Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
               Shift : constant Pixel_Type := (if Run.Marker then Marker_Shift else Shift_X);
            begin
               Item_Ref.Geometry.X := Item_Ref.Geometry.X + Shift;
               if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
                  declare
                     Link_Ref : Link_Fragment renames
                       Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
                  begin
                     Link_Ref.Geometry.X := Link_Ref.Geometry.X + Shift;
                  end;
               end if;
            end;
         end loop;

         Emit_Box_Fragments (Shift_X);
      end Finalize_Line;

      --  Keeps an item, ahead of the content about to be appended, for
      --  every open box that has none on this line.
      --  On a reordered line, content at Level, 0 or more, keeps one more
      --  item for a box whose content on the line so far is at another:
      --  the fragments a box breaks into there are at most its runs of
      --  one level.
      procedure Reserve_Box_Slots (Level : Integer := -1) is
      begin
         for B of Flow.Open_Boxes loop
            if B.Drawn and then B.Slot = 0 then
               Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
               B.Slot := Natural (Result.Items.Last_Index);
               B.Slot_Level := Level;
            elsif B.Drawn and then Level >= 0 and then B.Line_Box /= 0
              and then B.Slot_Level /= Level
              and then Natural (Flow.Line_Slots.Length) < Max_Bidi_Line_Slots
            then
               Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
               Flow.Line_Slots.Append
                 (Line_Slot'(Owner => B.Line_Box, Slot => Natural (Result.Items.Last_Index)));
               B.Slot_Level := Level;
            end if;
         end loop;
      end Reserve_Box_Slots;

      --  The open boxes up to Upto with an entry in Flow.Line_Boxes, the
      --  outer ones first.
      procedure Join_Line (Upto : Natural) is
         Parent : Natural := 0;
      begin
         for I in 1 .. Upto loop
            declare
               B : Inline_Box renames Flow.Open_Boxes.Reference (I).Element.all;
            begin
               if B.Line_Box = 0 then
                  Flow.Line_Boxes.Append
                    (Line_Box'(Box       => B,
                               Parent    => Parent,
                               Run_Pos   => Natural (Line_Runs.Length),
                               Has_Start => B.First,
                               Has_End   => False,
                               Primary   => B.Slot,
                               Seq       => Flow.Line_Seq));
                  Flow.Line_Seq := Flow.Line_Seq + 1;
                  B.Line_Box := Natural (Flow.Line_Boxes.Last_Index);
               end if;
               Parent := B.Line_Box;
            end;
         end loop;
      end Join_Line;

      --  Content at Run_X starts the fragment of every open box that has
      --  none on this line yet; on a reordered line, at Level.
      procedure Note_Run (Run_X : Pixel_Type; Level : Integer := -1) is
      begin
         for B of Flow.Open_Boxes loop
            if B.Frag_X < 0.0 then
               B.Frag_X := Run_X;
            end if;
            B.Has_Content := True;
         end loop;
         if Flow.Bidi_Block then
            Join_Line (Natural (Flow.Open_Boxes.Length));
            for B of Flow.Open_Boxes loop
               if B.Slot_Level < 0 then
                  B.Slot_Level := Level;
               end if;
            end loop;
         end if;
      end Note_Run;

      --  The innermost open box's entry in Flow.Line_Boxes, 0 for none.
      function Innermost_Box return Natural is
        (if Flow.Open_Boxes.Is_Empty then 0 else Flow.Open_Boxes.Last_Element.Line_Box);

      procedure New_Line is
      begin
         Finalize_Line;
         Y := Y + Current_Line_H;
         Current_Line_H := Line_Base_H;
         Current_Line_Ascent := Line_Base_Ascent;
         Current_Line_Descent := Line_Base_Descent;
         X := Line_Start;
         Line_Runs.Clear;
         Pending_Space := False;
         Flow.Ends_In_Space := False;
      end New_Line;

      --  How far vertical-align moves a run's baseline down from the
      --  line's, for a run Ascent above it and Descent below. The parent's
      --  font is taken from the enclosing block's line metrics.
      function Baseline_Shift
        (Style : Resolved_Style; Ascent, Descent : Pixel_Type) return Pixel_Type
      is
         Font : constant Pixel_Type := Local_Font_Size_Px (Style);
      begin
         case Style.Vertical_Align is
            when VA_Baseline | VA_Top | VA_Bottom => return 0.0;
            when VA_Sub      => return 0.3 * Font;
            when VA_Super    => return -0.5 * Font;
            when VA_Text_Top => return Ascent - Line_Base_Ascent;
            when VA_Text_Bottom => return Line_Base_Descent - Descent;
            --  The middle of the run on the parent's baseline raised by
            --  half its x-height, taken as half its ascent.
            when VA_Middle   => return (Ascent - Descent) / 2.0 - Line_Base_Ascent / 4.0;
         end case;
      end Baseline_Shift;

      --  A run aligned to the line's top or bottom sits outside the
      --  baseline's metrics; the line is at least as tall as it.
      function Line_Edge_Aligned (Style : Resolved_Style) return Boolean is
        (Style.Vertical_Align in VA_Top | VA_Bottom);

      --  A break before content that does not fit. A box whose content
      --  has not started yet goes to the next line whole, its start edge
      --  with it, rather than leaving that edge behind.
      procedure Wrap_Line is
         Back_To : Pixel_Type := -1.0;
      begin
         for B of Flow.Open_Boxes loop
            if B.Frag_X >= 0.0 and then not B.Has_Content then
               B.Carry := True;
               if Back_To < 0.0 then
                  Back_To := B.Frag_X - B.Lead;
               end if;
            end if;
         end loop;
         if Back_To >= 0.0 then
            X := Back_To;
         end if;

         New_Line;

         for B of Flow.Open_Boxes loop
            if B.Carry then
               X := X + B.Lead;
               B.Frag_X := X;
               X := X + B.Edge;
               B.Carry := False;
            end if;
         end loop;
      end Wrap_Line;

      function Wrap_Allowed (Style : Resolved_Style) return Boolean is
      begin
         return Style.Text_Wrap_Mode = TWM_Wrap
           and then Style.White_Space /= WS_Nowrap
           and then Style.White_Space /= WS_Pre;
      end Wrap_Allowed;

      function Add_Link_Fragment
        (Geom   : Rectangle;
         Href   : String;
         Hidden : Boolean) return Natural is
      begin
         if Href'Length = 0 then
            return 0;
         end if;

         Result.Links.Append
           (New_Item => Link_Fragment'(Geometry => Geom,
                                       Href     => To_Unbounded_String (Href),
                                       Node     => Link_Node,
                                       Hidden   => Hidden));
         return Natural (Result.Links.Last_Index);
      end Add_Link_Fragment;

      --  Leading spaces a run draws on the far side of its glyphs, it
      --  being shaped against its line's direction: drawn that much
      --  over, they fall between it and the run before it.
      function Lead_Offset (Text : String; Style : Resolved_Style) return Pixel_Type is
         Last : Natural := Text'First - 1;
      begin
         while Last < Text'Last and then Text (Last + 1) = ' ' loop
            Last := Last + 1;
         end loop;
         if Last < Text'First or else Last = Text'Last
           or else Adi.Bidi.Is_Shaped_RTL (Text, Style.Direction, Style.Unicode_Bidi)
                   = Current_Line_RTL
         then
            return 0.0;
         end if;
         declare
            W : constant Pixel_Type :=
              Measure_Text
                (Style, Text (Text'First .. Last), Self.Content_Scale, Root_Font_Px,
                 Content.Width, Content.Height).Width;
         begin
            return (if Current_Line_RTL then -W else W);
         end;
      end Lead_Offset;

      procedure Add_Text_Run
        (Text        : String;
         Href        : String;
         Style       : Resolved_Style;
         Space_Break : Boolean := False;
         Source      : Natural := 0;
         Lead        : Natural := 0)
      is
         Slice_First : Integer := Text'First;
         Slice_Last  : constant Integer := Text'Last;
         Draw_Text   : Unbounded_String := Null_Unbounded_String;
         Run_W       : Pixel_Type := 0.0;
         Run_H       : Pixel_Type := 1.0;
         Run_Ascent  : Pixel_Type := 1.0;
         Run_Descent : Pixel_Type := 0.0;
      begin
         if Text'Length = 0 then
            return;
         end if;

         Flush_Pending_Margin;

         --  Before a marker goes on the line, which it would then hold;
         --  a leading space is not drawn at the start of a line.
         if Room_Wanted then
            declare
               First : Integer := Text'First;
            begin
               while First <= Text'Last and then Text (First) = ' ' loop
                  First := First + 1;
               end loop;
               if First <= Text'Last then
                  declare
                     Size : constant Size_2D :=
                       Measure_Text
                         (Style, Text (First .. Text'Last), Self.Content_Scale, Root_Font_Px,
                          Content.Width, Content.Height);
                  begin
                     Make_Room (Size.Width, Size.Height);
                  end;
               end if;
            end;
         end if;

         if not Flow.Pending_Markers.Is_Empty then
            Place_Pending_Markers;
         end if;

         if (Wrap_Allowed (Style) or else Space_Break)
           and then not Placing_Marker
           and then X > Line_Start
            and then X
              + Measure_Text
                  (Style,
                   Text,
                   Self.Content_Scale,
                   Root_Font_Px,
                   Content.Width,
                   Content.Height).Width > Line_End
         then
            Wrap_Line;
            while Slice_First <= Slice_Last and then Text (Slice_First) = ' ' loop
               Slice_First := Slice_First + 1;
            end loop;
         end if;

         if Slice_First > Slice_Last then
            return;
         end if;

         declare
            S : String renames Text (Slice_First .. Slice_Last);
         begin
            Draw_Text := To_Unbounded_String (S);
         end;

         Run_W :=
           Measure_Text
             (Style,
              To_String (Draw_Text),
              Self.Content_Scale,
              Root_Font_Px,
              Content.Width,
              Content.Height).Width;
         declare
            Line : constant Line_Metrics := Line_Of (Style);
         begin
            Run_H := Line.Height;
            Run_Ascent := Line.Ascent;
            Run_Descent := Line.Descent;
         end;

         if Line_Edge_Aligned (Style) then
            Current_Line_H :=
              Pixel_Type'Max (Current_Line_H, Run_Ascent + Run_Descent);
         else
            declare
               Shift : constant Pixel_Type := Baseline_Shift (Style, Run_Ascent, Run_Descent);
            begin
               Run_Ascent := Run_Ascent - Shift;
               Run_Descent := Run_Descent + Shift;
            end;

            if Run_Ascent > Current_Line_Ascent then
               declare
                  Shift_Amount : constant Pixel_Type := Run_Ascent - Current_Line_Ascent;
               begin
                  Current_Line_Ascent := Run_Ascent;
                  Shift_Line (Shift_Amount);
               end;
            end if;

            if Run_Descent > Current_Line_Descent then
               Current_Line_Descent := Run_Descent;
            end if;

            Current_Line_H :=
              Pixel_Type'Max
                (Current_Line_H,
                 Pixel_Type'Max (Run_H, Current_Line_Ascent + Current_Line_Descent));
         end if;

         declare
            function Piece_Shaping (Level : Natural) return Adi.Bidi.Shaping is
              (if Level mod 2 = 1 then Adi.Bidi.Shape_RTL else Adi.Bidi.Shape_LTR);

            --  One item of Piece at X0, W wide; Level, 0 or more, on a
            --  reordered line, shaped in its direction when Shape.
            procedure Emit_Piece
              (Piece : String; X0, W : Pixel_Type; Level : Integer; Shape : Boolean)
            is
               Geom : constant Rectangle :=
                 (X => X0, Y => Y, Width => W, Height => Current_Line_H);
               It : Item :=
                 Make_Text
                    ((if Href'Length > 0 then Indicator_Part else Text_Part),
                     Geom,
                     Piece,
                     1);
               Item_Index : Positive;
               Link_Index : Natural := 0;
               Render_Style : Resolved_Style := Style;
            begin
               It.Wrap_Text := False;
               It.Text_Offset_Y := Current_Line_Ascent - Run_Ascent;
               It.Text_Offset_X := (if Level >= 0 then 0.0 else Lead_Offset (Piece, Style));
               It.Has_Style_Override := True;
               Render_Style.Font_Size := Pixels_As_Length (Local_Font_Size_Px (Style));
               if Level >= 0 and then Shape then
                  It.Shaping := Piece_Shaping (Level);
               end if;
               if not Last_Run_Valid or else Render_Style /= Last_Run_Style then
                  Last_Run_Style := Render_Style;
                  Last_Run_Handle := Intern (Render_Style);
                  Last_Run_Valid := True;
               end if;
               It.Style_Override := Last_Run_Handle;
               Reserve_Box_Slots (Level);
               Result.Items.Append (It);

               Item_Index := Positive (Result.Items.Last_Index);
               Link_Index := Add_Link_Fragment (Geom, Href, Is_Unseen (Style));
               Note_Run (Geom.X, Level);
               Flow.Ends_In_Space := False;
               Line_Runs.Append
                 (New_Item =>
                    Line_Run_Record'
                      (Item_Index => Item_Index,
                       Link_Index => Link_Index,
                       Align      => Style.Vertical_Align,
                       Height     => Run_Ascent + Run_Descent,
                       Marker     => False,
                       Level      => Bidi_Level (Integer'Max (0, Level)),
                       Box        => Innermost_Box,
                       Gap        => 0.0));
            end Emit_Piece;
         begin
            if not Flow.Bidi_Block or else Placing_Marker then
               Emit_Piece (To_String (Draw_Text), X, Run_W, -1, False);
               X := X + Run_W;
               return;
            elsif Placing_Inside_Marker then
               Emit_Piece (To_String (Draw_Text), X, Run_W, Integer (Flow.Bidi_Para), False);
               X := X + Run_W;
               return;
            end if;

            --  On a reordered line: one item per run of a level.
            declare
               Body_First : constant Integer := Text'First + Lead;
               Para       : Bidi_Level;
               Sourced    : constant Boolean :=
                 Source > 0 and then Stored_Level (Bidi_Source, Source, Para) >= 0;
               Spaces     : constant Boolean :=
                 (for all I in Slice_First .. Slice_Last => Text (I) = ' ');
               --  Text's levels as a paragraph of its own, when they are
               --  not the node's.
               Own        : Level_Byte_Vectors.Vector;

               function Level_At (I : Integer) return Natural is
                  P : Bidi_Level;
               begin
                  if I < Body_First then
                     return Flow.Space_Level;
                  elsif Sourced then
                     return Natural'Max
                       (0, Stored_Level (Bidi_Source, Source + (I - Body_First), P));
                  elsif Spaces then
                     return Flow.Space_Level;
                  else
                     return Natural (Own (I - Text'First + 1) mod Bidi_RTL_Para);
                  end if;
               end Level_At;

               A      : Integer := Slice_First;
               Pieces : Natural := 0;
            begin
               if Sourced then
                  --  The paragraph of its last character, after any
                  --  separator in it.
                  if Stored_Level (Bidi_Source, Source + (Slice_Last - Body_First), Para) >= 0 then
                     Flow.Bidi_Para := Para;
                  end if;
               elsif not Spaces then
                  Resolve_Own_Levels (Text, Flow.Bidi_Para, Own);
               end if;
               while A <= Slice_Last loop
                  declare
                     Lv : constant Natural := Level_At (A);
                     B  : Integer := A;
                  begin
                     Pieces := Pieces + 1;
                     if Pieces = Max_Bidi_Run_Pieces then
                        B := Slice_Last;
                     end if;
                     while B < Slice_Last and then Level_At (B + 1) = Lv loop
                        B := B + 1;
                     end loop;
                     declare
                        Piece : String renames Text (A .. B);
                        --  Measured as it is shaped, when that is not
                        --  the shaper's guess.
                        Guess : constant Boolean :=
                          Adi.Bidi."=" (Adi.Bidi.First_Strong (Piece), Adi.Bidi.Strong_RTL)
                          = (Lv mod 2 = 1);
                        W     : constant Pixel_Type :=
                          (if A = Slice_First and then B = Slice_Last and then Guess then Run_W
                           else Measure_Text
                                  (Style, Piece, Self.Content_Scale, Root_Font_Px,
                                   Content.Width, Content.Height,
                                   (if Guess then Adi.Bidi.Shape_Default
                                    else Piece_Shaping (Lv))).Width);
                     begin
                        Emit_Piece (Piece, X, W, Lv, True);
                        X := X + W;
                     end;
                     A := B + 1;
                  end;
               end loop;
            end;
         end;
      end Add_Text_Run;

      --  Border widths as drawn: a side whose style is none or hidden has
      --  none. Lengths resolve at the content scale.
      function Border_Edges (Style : Resolved_Style) return Edge_Pixels is
         Font : constant Pixel_Type := Local_Font_Size_Px (Style);

         function Side (E : Edge) return Pixel_Type is
            Kind : constant Border_Style_Kind :=
              (case Style.Border_Style.Kind is
                  when Gap_Uniform => Style.Border_Style.All_Edges,
                  when Per_Edge    => Style.Border_Style.Edges (E));
            Width : constant Length_Value :=
              (case Style.Border_Width.Kind is
                  when Gap_Uniform => Style.Border_Width.All_Edges,
                  when Per_Edge    => Style.Border_Width.Edges (E));
         begin
            return (if Kind in None_Style | Hidden then 0.0
                    else Pixel_Type'Max (0.0, Local_Length_To_Px (Width, 0.0, Font)));
         end Side;
      begin
         return (Top    => Side (Top),
                 Right  => Side (Right),
                 Bottom => Side (Bottom),
                 Left   => Side (Left));
      end Border_Edges;

      --  Style as a block's panel draws it: border widths the layout
      --  resolved, so the drawn border is the one the content is inset by.
      function Panel_Style
        (Style : Resolved_Style; Border : Edge_Pixels) return Resolved_Style
      is
         Result : Resolved_Style := Style;
      begin
         Result.Border_Width :=
           (Kind  => Per_Edge,
            Edges => [Top    => Pixels_As_Length (Border.Top),
                      Right  => Pixels_As_Length (Border.Right),
                      Bottom => Pixels_As_Length (Border.Bottom),
                      Left   => Pixels_As_Length (Border.Left)]);
         return Result;
      end Panel_Style;

      procedure Emit_Box_Fragments (Shift_X : Pixel_Type) is
         Baseline : constant Pixel_Type := Y + Current_Line_Ascent;
      begin
         for F of Flow.Line_Fragments loop
            declare
               B      : Inline_Box renames F.Box;
               Border : Edge_Pixels := B.Border;
               Left   : constant Pixel_Type := F.X1;
               --  Its content area: on the baseline, or against the line's
               --  top or bottom edge.
               Content_Top : constant Pixel_Type :=
                 (case B.Align is
                     when VA_Top    => Y,
                     when VA_Bottom => Y + Current_Line_H - (B.Ascent + B.Descent),
                     when others    => Baseline - B.Ascent);
               Top    : constant Pixel_Type :=
                 Content_Top - B.Padding.Top - Border.Top;
               Bottom : constant Pixel_Type :=
                 Content_Top + B.Ascent + B.Descent + B.Padding.Bottom + Border.Bottom;
               Style  : Resolved_Style;
               It     : Item :=
                 Make_Panel
                   (Any_Part,
                    (X      => Left + Shift_X,
                     Y      => Top,
                     Width  => Pixel_Type'Max (0.0, F.X2 - Left),
                     Height => Bottom - Top),
                    0);
            begin
               if not F.Has_Left then
                  Border.Left := 0.0;
               end if;
               if not F.Has_Right then
                  Border.Right := 0.0;
               end if;
               Style := Panel_Style (B.Style, Border);
               --  A box broken across lines is sliced: no rounding where
               --  it breaks.
               if not (F.Has_Left and then F.Has_Right) then
                  declare
                     R : Corner_Radii :=
                       (case Style.Border_Radius.Kind is
                           when Gap_Uniform => [others => Style.Border_Radius.All_Corners],
                           when Per_Corner  => Style.Border_Radius.Corners);
                  begin
                     if not F.Has_Left then
                        R (Top_Left) := Zero_Length;
                        R (Bottom_Left) := Zero_Length;
                     end if;
                     if not F.Has_Right then
                        R (Top_Right) := Zero_Length;
                        R (Bottom_Right) := Zero_Length;
                     end if;
                     Style.Border_Radius := (Kind => Per_Corner, Corners => R);
                  end;
               end if;
               It.Has_Style_Override := True;
               It.Style_Override := Intern (Style);
               if B.Drawn then
                  Result.Items.Replace_Element (F.Slot, It);
               end if;
               if Length (B.Href) > 0 or else B.Toggles then
                  declare
                     DX, DY : Pixel_Type;
                     G      : Rectangle := It.Geometry;
                  begin
                     Closed_Offsets (B.Shift, DX, DY);
                     G.X := G.X + DX;
                     G.Y := G.Y + DY;
                     Result.Links.Append
                       (Link_Fragment'(Geometry => G, Href => B.Href, Node => B.Node,
                                       Hidden => Is_Unseen (B.Style)));
                  end;
               end if;
            end;
         end loop;
         Flow.Line_Fragments.Clear;
      end Emit_Box_Fragments;

      procedure Add_Image_Run
        (Img        : Adi.Image.Image_Handle;
         Width      : Pixel_Type;
         Height     : Pixel_Type;
         Href       : String;
         Style      : Resolved_Style;
         Node       : Natural := 0)
      is
         Run_Ascent  : Pixel_Type := Height;
         Run_Descent : Pixel_Type := 0.0;
         Top_Y       : Pixel_Type := 0.0;
         Full_Geom   : Rectangle := (0.0, 0.0, 0.0, 0.0);
      begin
         if Width <= 0.0 or else Height <= 0.0 then
            return;
         end if;

         Flush_Pending_Margin;
         Make_Room (Width, Height);
         if not Flow.Pending_Markers.Is_Empty then
            Place_Pending_Markers;
         end if;

         if Wrap_Allowed (Style)
           and then not Placing_Marker
           and then X > Line_Start
           and then X + Width > Line_End
         then
            Wrap_Line;
         end if;

         if Line_Edge_Aligned (Style) then
            Current_Line_H := Pixel_Type'Max (Current_Line_H, Height);
         else
            declare
               Shift : constant Pixel_Type := Baseline_Shift (Style, Run_Ascent, Run_Descent);
            begin
               Run_Ascent := Run_Ascent - Shift;
               Run_Descent := Run_Descent + Shift;
            end;

            if Run_Ascent > Current_Line_Ascent then
               declare
                  Shift_Amount : constant Pixel_Type := Run_Ascent - Current_Line_Ascent;
               begin
                  Current_Line_Ascent := Run_Ascent;
                  Shift_Line (Shift_Amount);
               end;
            end if;

            if Run_Descent > Current_Line_Descent then
               Current_Line_Descent := Run_Descent;
            end if;

            Current_Line_H :=
              Pixel_Type'Max
                (Current_Line_H,
                 Pixel_Type'Max (Height, Current_Line_Ascent + Current_Line_Descent));
         end if;

         Top_Y := Y + (Current_Line_Ascent - Run_Ascent);
         Full_Geom :=
           (X      => X,
            Y      => Top_Y,
            Width  => Width,
            Height => Height);

         declare
            It : Item := Make_Image (Icon_Part, Full_Geom, Img, 1);
            Item_Index : Positive;
            Link_Index : Natural := 0;
            Para       : Bidi_Level;
            Stored     : constant Integer := Stored_Level (Node, 1, Para);
            Level      : constant Integer :=
              (if not Flow.Bidi_Block then -1
               elsif Stored >= 0 and then not Placing_Inside_Marker then Stored
               else Integer (Flow.Bidi_Para));
         begin
            It.Has_Style_Override := True;
            declare
               Override : Resolved_Style := Panel_Style (Style, Border_Edges (Style));
            begin
               if Img /= Adi.Image.Null_Image_Handle
                 and then Adi.Image.Is_Tintable (Img)
               then
                  Override.Object_Fit := Fit_Scale_Down;
                  Override.Object_Position :=
                    Object_Position (Pos_Center, Pos_Top);
               end if;
               It.Style_Override := Intern (Override);
            end;
            Reserve_Box_Slots (Level);
            Result.Items.Append (It);

            Item_Index := Positive (Result.Items.Last_Index);
            Link_Index := Add_Link_Fragment (Full_Geom, Href, Is_Unseen (Style));
            Note_Run (Full_Geom.X, Level);
            Flow.Ends_In_Space := False;
            if Level >= 0 then
               Flow.Space_Level := Bidi_Level (Level);
            end if;
            Line_Runs.Append
              (New_Item =>
                 Line_Run_Record'
                   (Item_Index => Item_Index,
                    Link_Index => Link_Index,
                    Align      => Style.Vertical_Align,
                    Height     => Height,
                    Marker     => False,
                    Level      => Bidi_Level (Integer'Max (0, Level)),
                    Box        => Innermost_Box,
                    Gap        => 0.0));
         end;

         X := X + Width;
      end Add_Image_Run;

      --  An element with a mask-image paints its background through the
      --  image's alpha: its panel, Panel, gives up its color to a
      --  silhouette of the image in the item after it, sized by mask-size
      --  and placed by mask-position in the panel's padding box. Nothing
      --  is painted until the image has loaded.
      procedure Fill_Mask (Panel : Positive) is
         Style  : constant Resolved_Style := Ref (Result.Items (Panel).Style_Override).all;
         Border : constant Edge_Pixels := Border_Edges (Style);
         Outer  : constant Rectangle := Result.Items (Panel).Geometry;
         Box    : constant Rectangle :=
           (X      => Outer.X + Border.Left,
            Y      => Outer.Y + Border.Top,
            Width  => Pixel_Type'Max (0.0, Outer.Width - Border.Left - Border.Right),
            Height => Pixel_Type'Max (0.0, Outer.Height - Border.Top - Border.Bottom));
         URL   : constant String := Text_Of (Style.Mask_Image.URI);
         Img   : constant Adi.Image.Image_Handle := Resolve_Image (Self, URL);
         Scale : constant Pixel_Type := Pixel_Type'Max (0.01, Self.Content_Scale);
         Font  : constant Pixel_Type := Local_Font_Size_Px (Style);
         Iw, Ih, W, H : Pixel_Type := 0.0;

         --  Where along an axis Free wide the image starts.
         function Offset (V : Length_Value; Free : Pixel_Type) return Pixel_Type is
           (Local_Length_To_Px (V, Container_Size => Free, Font_Size => Font));

         function Keyword_Offset (K : Object_Position_Keyword; Free : Pixel_Type) return Pixel_Type is
           (case K is
               when Pos_Left | Pos_Top     => 0.0,
               when Pos_Right | Pos_Bottom => Free,
               when others                 => Free / 2.0);
      begin
         declare
            P : Item renames Result.Items.Reference (Panel).Element.all;
         begin
            if P.Has_Style_Override then
               declare
                  Clear : Resolved_Style := Ref (P.Style_Override).all;
               begin
                  Clear.Background_Color := Default_Background;
                  P.Style_Override := Intern (Clear);
               end;
            end if;
         end;

         if not Adi.Image.Is_Valid (Img) or else Box.Width <= 0.0 or else Box.Height <= 0.0 then
            return;
         end if;
         Adi.Image.Get_Size (Img, Iw, Ih);
         Iw := Iw * Scale;
         Ih := Ih * Scale;
         if Iw <= 0.0 or else Ih <= 0.0 then
            return;
         end if;

         case Style.Mask_Size.Kind is
            when Mask_Auto =>
               W := Iw;
               H := Ih;
            when Mask_Contain | Mask_Cover =>
               declare
                  R : constant Pixel_Type :=
                    (if Style.Mask_Size.Kind = Mask_Contain
                     then Pixel_Type'Min (Box.Width / Iw, Box.Height / Ih)
                     else Pixel_Type'Max (Box.Width / Iw, Box.Height / Ih));
               begin
                  W := Iw * R;
                  H := Ih * R;
               end;
            when Mask_Lengths =>
               declare
                  M : Mask_Size_Value renames Style.Mask_Size;
               begin
                  if not M.Auto_Width then
                     W := Local_Length_To_Px (M.Width, Container_Size => Box.Width, Font_Size => Font);
                  end if;
                  if not M.Auto_Height then
                     H := Local_Length_To_Px (M.Height, Container_Size => Box.Height, Font_Size => Font);
                  end if;
                  if M.Auto_Width and then M.Auto_Height then
                     W := Iw;
                     H := Ih;
                  elsif M.Auto_Width then
                     W := H * Iw / Ih;
                  elsif M.Auto_Height then
                     H := W * Ih / Iw;
                  end if;
               end;
         end case;
         --  NaN too.
         if not (W >= 0.5 and then H >= 0.5) then
            return;
         end if;
         W := Pixel_Type'Min (W, Max_Mask_Extent);
         H := Pixel_Type'Min (H, Max_Mask_Extent);

         declare
            P  : Object_Position_Value renames Style.Mask_Position;
            DX : constant Pixel_Type :=
              (if P.Kind = Keyword_Pos then Keyword_Offset (P.H_Keyword, Box.Width - W)
               else Offset (P.X_Offset, Box.Width - W));
            DY : constant Pixel_Type :=
              (if P.Kind = Keyword_Pos then Keyword_Offset (P.V_Keyword, Box.Height - H)
               else Offset (P.Y_Offset, Box.Height - H));
            PW : constant Positive := Positive (Pixel_Type'Max (1.0, Pixel_Type'Rounding (W)));
            PH : constant Positive := Positive (Pixel_Type'Max (1.0, Pixel_Type'Rounding (H)));
            Sil : constant Adi.Image.Image_Handle := Mask_Silhouette (Self, URL, Img, PW, PH);
         begin
            if Adi.Image.Is_Valid (Sil) then
               declare
                  It       : Item := Make_Image (Any_Part, (Box.X + DX, Box.Y + DY, W, H), Sil, 1);
                  Override : Resolved_Style := Panel_Style (Style, Zero_Edges);
               begin
                  Override.Background_Color := Default_Background;
                  Override.Color := Style.Background_Color;
                  Override.Object_Fit := Fit_Fill;
                  It.Has_Style_Override := True;
                  It.Style_Override := Intern (Override);
                  Result.Items.Replace_Element (Panel + 1, It);
               end;
            end if;
         end;
      end Fill_Mask;

      function Clear_Side_Of (Mode : Clear_Kind) return Adi.HTML_Floats.Clear_Side is
        (case Mode is
            when Clear_None  => Adi.HTML_Floats.None,
            when Clear_Left  => Adi.HTML_Floats.Left,
            when Clear_Right => Adi.HTML_Floats.Right,
            when Clear_Both  => Adi.HTML_Floats.Both);

      --  clear: a block about to open, Margin_Top above its border edge,
      --  has that edge below the floats on the sides Mode names.
      procedure Clear_Floats (Mode : Clear_Kind; Margin_Top : Pixel_Type) is
      begin
         if Mode = Clear_None or else Adi.HTML_Floats.Is_Empty (Flow.Floats) then
            return;
         end if;
         declare
            Natural_Top : constant Pixel_Type :=
              Y + Pending_With (Margin_Top);
            Cleared : constant Pixel_Type :=
              Adi.HTML_Floats.Clear_Y (Flow.Floats, Clear_Side_Of (Mode), Natural_Top);
         begin
            if Cleared > Natural_Top then
               Flush_Pending_Margin;
               Y := Cleared - Pixel_Type'Max (0.0, Margin_Top);
            end if;
         end;
      end Clear_Floats;

      procedure Add_Horizontal_Rule (Style : Resolved_Style; Aligned : Descendant_Align) is
         Margin_Edges : Edge_Pixels :=
           Resolve_Margin_Edges (Style.Margin, Style, Block_Width);
         Rule_H : Pixel_Type := 1.0;
         Rule_W : Pixel_Type;
         Sized  : Boolean;
         Rule_Geom : Rectangle;
      begin
         Size_Block_Width
           (Style, Block_Width, Block_Width, 0.0, Margin_Edges, Sized, Rule_W,
            Aligned => Aligned);

         if Has_Line_Content or else Pending_Space then
            New_Line;
         end if;

         Clear_Floats (Style.Clear_Mode, Margin_Edges.Top);

         --  Collapse hr's top margin with anything pending (siblings or a
         --  transparent parent), then commit Y so the rule lands beneath
         --  the collapsed gap.
         Collapse_Into (Margin_Edges.Top);
         Flush_Pending_Margin;

         declare
            Decl_H : constant Pixel_Type :=
              Declared_Px (Style.Height, Pixel_Type'Max (0.0, Block_Def_H), Style);
         begin
            if Decl_H /= Pixel_Type'Last then
               Rule_H := Pixel_Type'Max (1.0, Decl_H);
            end if;
         end;

          Current_Line_H := Pixel_Type'Max (Current_Line_H, Rule_H);
          Rule_Geom :=
            (X      => Block_Left + Margin_Edges.Left,
             Y      => Y + (Current_Line_H - Rule_H) / 2.0,
             Width  => Rule_W,
             Height => Rule_H);

         declare
            It : Item := Make_Panel (Any_Part, Rule_Geom, 1);
         begin
            It.Has_Style_Override := True;
            It.Style_Override := Intern (Panel_Style (Style, Border_Edges (Style)));
            Result.Items.Append (It);
         end;

         New_Line;

         --  Defer hr's bottom margin so it collapses with the next
         --  sibling or propagates outward through a transparent parent.
         Set_Pending (Margin_Edges.Bottom);
      end Add_Horizontal_Rule;

      --  A word that may break between its characters (CJK) as runs,
      --  each the longest that fits what is left of its line, cut where
      --  it may break: one run per line it takes, and its narrowest
      --  piece what a minimum it is measured for sees.
      procedure Add_Breakable_Word
        (Prefix, Word : String;
         Href         : String;
         Style        : Resolved_Style)
      is
         --  The last bytes of the pieces it may end with, its end last,
         --  found once: each piece starts after one of them.
         Ends  : Node_Index_Vectors.Vector;
         First : Integer := Word'First;
         Start : Positive;
         Lead  : Boolean := True;
         B     : Natural := Adi.Line_Breaks.Next_Break (Word, Word'First);
      begin
         while B /= 0 loop
            Ends.Append (B);
            B := Adi.Line_Breaks.Next_Break (Word (B + 1 .. Word'Last), B + 1);
         end loop;
         Ends.Append (Word'Last);
         Start := Ends.First_Index;

         while First <= Word'Last loop
            declare
               Head : constant String := (if Lead then Prefix else "");
               Room : constant Pixel_Type := Line_End - X;
               Last : constant Positive := Ends.Last_Index;

               function Fits (Index : Positive) return Boolean is
                 (Measure_Text
                    (Style, Joined (Head, Word (First .. Ends (Index))), Self.Content_Scale,
                     Root_Font_Px, Content.Width, Content.Height).Width <= Room);

               --  The longest piece that fits, else the shortest: pieces
               --  of twice the length are tried until one does not fit,
               --  then the gap is halved, so a piece costs measurements of
               --  about its own length rather than the rest of the word.
               Good  : Natural := 0;
               Bad   : Positive := Last + 1;
               Probe : Positive := Start;
               Step  : Positive := 1;
               Pick  : Positive := Start;
               Lo, Hi : Natural;
            begin
               loop
                  if Fits (Probe) then
                     Good := Probe;
                     exit when Probe = Last;
                     Probe := Natural'Min (Last, Probe + Step);
                     Step := Step * 2;
                  else
                     Bad := Probe;
                     exit;
                  end if;
               end loop;
               if Good /= 0 then
                  Pick := Good;
                  Lo := Good + 1;
                  Hi := Bad - 1;
                  while Lo <= Hi loop
                     declare
                        Mid : constant Positive := (Lo + Hi) / 2;
                     begin
                        if Fits (Mid) then
                           Pick := Mid;
                           Lo := Mid + 1;
                        else
                           Hi := Mid - 1;
                        end if;
                     end;
                  end loop;
               end if;

               Add_Text_Run
                 (Joined (Head, Word (First .. Ends (Pick))), Href, Style,
                  Space_Break => Head'Length > 0 and then Flow.Space_Breaks,
                  Source      => First,
                  Lead        => Head'Length);
               First := Ends (Pick) + 1;
               Start := Pick + 1;
               Lead := False;
            end;
         end loop;
      end Add_Breakable_Word;

      procedure Process_Collapsed_Text
        (Text  : String;
         Href  : String;
         Style : Resolved_Style)
      is
         Start : Integer := Text'First;
         Stop  : Integer := Text'First;
      begin
         while Start <= Text'Last loop
            if Is_Whitespace (Text (Start)) then
               --  Only latch a pending space when there is real preceding
               --  inline content. Inter-block indentation/newlines must not
               --  set this flag, otherwise block-enter would call New_Line
               --  and bump Y by a line height for nothing.
               if Has_Line_Content and then not Flow.Ends_In_Space then
                  if not Pending_Space and then Flow.Bidi_Block then
                     declare
                        Para : Bidi_Level;
                        Lv   : constant Integer := Stored_Level (Bidi_Source, Start, Para);
                     begin
                        Flow.Space_Level :=
                          (if Lv >= 0 then Bidi_Level (Lv) else Flow.Bidi_Para);
                     end;
                  end if;
                  Pending_Space := True;
                  Flow.Space_Breaks := Wrap_Allowed (Style);
               end if;
               Start := Start + 1;
            else
               Stop := Start;
               while Stop <= Text'Last and then not Is_Whitespace (Text (Stop)) loop
                  Stop := Stop + 1;
               end loop;

               declare
                  Prefix : constant String :=
                    (if Pending_Space and then X > Line_Start then " " else "");
                  Word : String renames Text (Start .. Stop - 1);
               begin
                  if Wrap_Allowed (Style) and then Adi.Line_Breaks.Has_Break (Word) then
                     Add_Breakable_Word (Prefix, Word, Href, Style);
                  else
                     Add_Text_Run
                       (Joined (Prefix, Word), Href, Style,
                        Space_Break => Prefix'Length > 0 and then Flow.Space_Breaks,
                        Source      => Word'First,
                        Lead        => Prefix'Length);
                  end if;
               end;

               Pending_Space := False;
               Start := Stop;
            end if;
         end loop;
      end Process_Collapsed_Text;

      --  A forced line break: rendered content, so it commits a pending
      --  margin, and the line it ends is its item's first line box if
      --  nothing came before it.
      procedure Forced_Break is
      begin
         Flush_Pending_Margin;
         if not Flow.Pending_Markers.Is_Empty then
            Place_Pending_Markers;
         end if;
         New_Line;
      end Forced_Break;

      procedure Process_Pre_Text
        (Text  : String;
         Href  : String;
         Style : Resolved_Style)
      is
         Buffer : Unbounded_String := Null_Unbounded_String;
         --  Where Buffer starts in Text, 0 once a dropped CR breaks it.
         Buffer_At : Natural := 0;
      begin
         for I in Text'Range loop
            declare
               C : constant Character := Text (I);
            begin
               if C = ASCII.CR then
                  if Length (Buffer) > 0 then
                     Buffer_At := 0;
                  end if;
               elsif C = ASCII.LF then
                  if Length (Buffer) > 0 then
                     Add_Text_Run (To_String (Buffer), Href, Style, Source => Buffer_At);
                     Buffer := Null_Unbounded_String;
                  end if;
                  --  A rendered newline is real content, like <br>.
                  Forced_Break;
               else
                  if Length (Buffer) = 0 then
                     Buffer_At := I;
                  end if;
                  Append (Buffer, C);
               end if;
            end;
         end loop;

         if Length (Buffer) > 0 then
            Add_Text_Run (To_String (Buffer), Href, Style, Source => Buffer_At);
         end if;

         Pending_Space := False;
      end Process_Pre_Text;

      procedure Process_Pre_Line_Text
        (Text  : String;
         Href  : String;
         Style : Resolved_Style)
      is
         Segment_Start : Integer := Text'First;
         I             : Integer := Text'First;
      begin
         while I <= Text'Last loop
            if Text (I) = ASCII.LF or else Text (I) = ASCII.CR then
               if I > Segment_Start then
                  Process_Collapsed_Text (Text (Segment_Start .. I - 1), Href, Style);
               end if;

               --  A rendered newline is real content, like <br>.
               Forced_Break;
               Pending_Space := False;

               if Text (I) = ASCII.CR and then I < Text'Last and then Text (I + 1) = ASCII.LF then
                  I := I + 1;
               end if;
               Segment_Start := I + 1;
            end if;

            I := I + 1;
         end loop;

         if Segment_Start <= Text'Last then
            Process_Collapsed_Text (Text (Segment_Start .. Text'Last), Href, Style);
         end if;
      end Process_Pre_Line_Text;

      --  Commit any deferred margin and finalize the top Y of any panels
      --  whose position was tentatively set while waiting for collapse.
      procedure Flush_Pending_Margin is
      begin
         if Pending_Margin /= 0.0 then
            Y := Y + Pending_Margin;
            Set_Pending (0.0);
         end if;
         for Idx of Pending_Tops loop
            Result.Items.Reference (Idx).Geometry.Y := Y;
         end loop;
         Pending_Tops.Clear;
      end Flush_Pending_Margin;

      procedure Process_Text_Node
        (Text  : String;
         Href  : String;
         Style : Resolved_Style)
      is
      begin
         if Text'Length = 0 then
            return;
         end if;

         --  Flush_Pending_Margin is called inside Add_Text_Run / Add_Image_Run; whitespace-only text in collapsed mode never reaches those, so it must not commit a pending margin here.

         case Style.White_Space is
            when WS_Pre | WS_Pre_Wrap =>
               Process_Pre_Text (Text, Href, Style);
            when WS_Pre_Line =>
               Process_Pre_Line_Text (Text, Href, Style);
            when others =>
               Process_Collapsed_Text (Text, Href, Style);
         end case;
      end Process_Text_Node;

      --  Display_Set: the element's rules name its display.
      function Is_Block_Element
        (Tag         : String;
         Display_Set : Boolean;
         Style       : Resolved_Style) return Boolean
      is
      begin
         if Display_Set then
            return Style.Display in Block | Flex | Inline_Flex | Grid | Inline_Grid
                                  | Table | Inline_Table | Table_Caption;
         end if;

         return Is_Block_Tag (Tag);
      end Is_Block_Element;

      function Resolve_Box_Edges
        (Box             : CSS_Box_Value;
         Style           : Resolved_Style;
         Container_Width : Pixel_Type) return Edge_Pixels
      is
         --  Read only by em and calc() lengths.
         Font_Px : constant Pixel_Type :=
           (if (case Box.Kind is
                   when Gap_Uniform => Box.All_Sides.Unit in Em | Calc,
                   when Axis        => Box.Vertical.Unit in Em | Calc
                                       or else Box.Horizontal.Unit in Em | Calc,
                   when Per_Side    => (for some L of Box.Sides => L.Unit in Em | Calc))
            then Local_Font_Size_Px (Style) else 0.0);

         function To_Px (L : Length_Value) return Pixel_Type is
         begin
            return Local_Length_To_Px
              (L,
               Container_Size => Container_Width,
               Font_Size => Font_Px);
         end To_Px;
      begin
         case Box.Kind is
            when Gap_Uniform =>
               declare
                  V : constant Pixel_Type := To_Px (Box.All_Sides);
               begin
                  return (Top => V, Right => V, Bottom => V, Left => V);
               end;

            when Axis =>
               declare
                  Vert  : constant Pixel_Type := To_Px (Box.Vertical);
                  Horiz : constant Pixel_Type := To_Px (Box.Horizontal);
               begin
                  return (Top => Vert, Right => Horiz, Bottom => Vert, Left => Horiz);
               end;

            when Per_Side =>
               return
                 (Top    => To_Px (Box.Sides (Top)),
                  Right  => To_Px (Box.Sides (Right)),
                  Bottom => To_Px (Box.Sides (Bottom)),
                  Left   => To_Px (Box.Sides (Left)));
         end case;
      end Resolve_Box_Edges;

      function Resolve_Margin_Edges
        (M               : Margin_Sides;
         Style           : Resolved_Style;
         Container_Width : Pixel_Type) return Edge_Pixels
      is
         --  Read only by em and calc() lengths.
         Font_Px : constant Pixel_Type :=
           (if (for some Side of M => Side.Kind = Fixed and then Side.Length.Unit in Em | Calc)
            then Local_Font_Size_Px (Style) else 0.0);

         function To_Px (Side : Margin_Value) return Pixel_Type is
         begin
            if Side.Kind = Auto then
               return 0.0;
            end if;
            return Local_Length_To_Px
              (Side.Length,
               Container_Size => Container_Width,
               Font_Size => Font_Px);
         end To_Px;
      begin
         return
           (Top    => To_Px (M (Top)),
            Right  => To_Px (M (Right)),
            Bottom => To_Px (M (Bottom)),
            Left   => To_Px (M (Left)));
      end Resolve_Margin_Edges;

      procedure Resolve_Image_Run_Size
        (Style : Resolved_Style;
         W     : in out Pixel_Type;
         H     : in out Pixel_Type)
      is
         Target_W : Pixel_Type := 0.0;
         Target_H : Pixel_Type := 0.0;
         Font_Px  : constant Pixel_Type := Local_Font_Size_Px (Style);
      begin
         if H <= 0.0 then
            H := Pixel_Type'Max
              (1.0,
               Measure_Line_Height
                 (Style,
                  Self.Content_Scale,
                  Root_Font_Px,
                  Content.Width,
                  Content.Height));
         end if;

         if Style.Width.Kind = Fixed then
            Target_W := Local_Length_To_Px
              (Style.Width.Size,
               Container_Size => Block_Width,
               Font_Size => Font_Px);
         end if;

         if Style.Height.Kind = Fixed then
            Target_H := Local_Length_To_Px
              (Style.Height.Size,
               Container_Size => Content.Height,
               Font_Size => Font_Px);
         end if;

         if Target_W > 0.0 and then Target_H > 0.0 then
            W := Target_W;
            H := Target_H;
         elsif Target_W > 0.0 then
            if W > 0.0 and then H > 0.0 then
               H := H * (Target_W / W);
            end if;
            W := Target_W;
         elsif Target_H > 0.0 then
            if W > 0.0 and then H > 0.0 then
               W := W * (Target_H / H);
            end if;
            H := Target_H;
         end if;

         --  max-width caps the width, the height keeping the ratio.
         if Style.Max_Width.Kind = Fixed then
            declare
               Limit : constant Pixel_Type :=
                 Pixel_Type'Max
                   (0.0,
                    Local_Length_To_Px
                      (Style.Max_Width.Size, Container_Size => Block_Width, Font_Size => Font_Px));
            begin
               if W > Limit then
                  --  A declared height stands; an automatic one keeps
                  --  the ratio.
                  if W > 0.0 and then Target_H <= 0.0 then
                     H := H * (Limit / W);
                  end if;
                  W := Limit;
               end if;
            end;
         end if;

         --  An image sized by a percentage gives way to its container: it
         --  asks for no width of a minimum it is measured for.
         if Flow.Sizing = Min_Content_Sizing
           and then ((Style.Width.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (Style.Width.Size))
                     or else (Style.Max_Width.Kind = Fixed
                              and then Adi.CSS_Calc.Has_Percent (Style.Max_Width.Size)))
         then
            W := 0.0;
         end if;

         W := Pixel_Type'Max (0.0, W);
         H := Pixel_Type'Max (0.0, H);
      end Resolve_Image_Run_Size;

      function Resolve_List_Item_Number
        (Node_Index : Positive;
         Attrs      : Element_Attributes) return Integer
      is
         Ctx_Idx : constant Natural :=
           Find_List_Context (Self.Nodes.Element (Node_Index).Parent);
         Ctx : List_Context;
         Explicit_Value : Integer := 0;
         Number : Integer := 0;
      begin
         if Ctx_Idx = 0 then
            return 0;
         end if;

         Ctx := List_Stack.Element (Positive (Ctx_Idx));
         if not Ctx.Ordered then
            return 0;
         end if;

         if Length (Attrs.Value_Attr) > 0
           and then Parse_Integer (To_String (Attrs.Value_Attr), Explicit_Value)
         then
            Ctx.Next_Number := Explicit_Value;
         end if;

         Number := Ctx.Next_Number;
         if Ctx.Next_Number < Integer'Last then
            Ctx.Next_Number := Ctx.Next_Number + 1;
         end if;
         List_Stack.Replace_Element (Positive (Ctx_Idx), Ctx);
         return Number;
      end Resolve_List_Item_Number;

      procedure Layout_Node
        (Node_Index   : Positive;
         Parent_Style : Resolved_Style;
         Active_Link  : String;
         As_Item      : Boolean := False);

      function Is_Atomic (Tag : String) return Boolean is
        (Tag = "img" or else Tag = "svg" or else Tag = "hr");

      function Element_Style
        (Element : Positive; Parent_Style : Resolved_Style) return Resolved_Style
      is
      begin
         Ensure_Cascade (Self, Element);
         declare
            --  Read in place: nothing here changes the cascades.
            Style : Resolved_Style :=
              Resolve_Element_Style (Self.Cascades (Element).Rules, Parent_Style, True);
         begin
            Cascade_Font_Size (Style, Parent_Style);
            return Style;
         end;
      end Element_Style;

      --  The in-flow items of Parent. Whitespace-only runs and elements
      --  with display: none are not items.
      --  Takes an absolutely positioned element out of the flow, to be
      --  laid out after it. Where the flow is now is where it would have
      --  gone: at the line's start, below any content on it, for a block.
      --  A fixed element's containing block is the view's.
      procedure Enqueue_Absolute
        (Element      : Positive;
         Parent_Style : Resolved_Style;
         Link         : String;
         Block_Level  : Boolean;
         Fixed        : Boolean) is
      begin
         Absolutes.Append
           (Absolute_Entry'
              (Element      => Element,
               Parent_Style => Parent_Style,
               Link         => To_Unbounded_String (Link),
               Static_X     => (if Block_Level then Block_Left else X) + Rel_DX,
               Static_Y     =>
                 (if not Block_Level then Y
                  elsif Has_Line_Content then Y + Current_Line_H
                  else Y + Pending_Margin) + Rel_DY,
               Block        =>
                 (if Fixed or else Open_Containing.Is_Empty then 0
                  else Open_Containing.Last_Element),
               Link_Node    => Link_Node));
      end Enqueue_Absolute;

      --  A flex or grid container's absolutely positioned children, which
      --  are not its items; they start from its content box's corner.
      procedure Enqueue_Absolute_Children
        (Parent : Node; Parent_Style : Resolved_Style; Link : String) is
      begin
         for Idx of Parent.Children loop
            if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node then
               declare
                  S : constant Resolved_Style := Element_Style (Idx, Parent_Style);
               begin
                  --  Those of a display: contents child are its own.
                  if S.Display = Display_Contents then
                     Enqueue_Absolute_Children (With_Generated (Self, Idx), S, Link);
                  elsif S.Display /= Display_None and then S.Position in Absolute | Fixed then
                     Enqueue_Absolute (Idx, Parent_Style, Link, Block_Level => True,
                                       Fixed => S.Position = Fixed);
                  end if;
               end;
            end if;
         end loop;
      end Enqueue_Absolute_Children;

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
      procedure Prepare_Bidi (Block : Positive; N : Node; Style : Resolved_Style)
      with No_Inline
      is
         use Adi.Bidi.Algorithm;
         use type Adi.Bidi_Data.Bidi_Class;

         LRE_C : constant := 16#202A#;
         RLE_C : constant := 16#202B#;
         PDF_C : constant := 16#202C#;
         LRO_C : constant := 16#202D#;
         RLO_C : constant := 16#202E#;
         LRI_C : constant := 16#2066#;
         RLI_C : constant := 16#2067#;
         FSI_C : constant := 16#2068#;
         PDI_C : constant := 16#2069#;
         PS_C  : constant := 16#2029#;
         --  What a dropped byte stands for: a boundary neutral.
         None_C : constant := 16#200B#;

         Codes  : Code_Vectors.Vector;
         Parts  : Bidi_Part_Vectors.Vector;
         Frames : Bidi_Frame_Vectors.Vector;
         Starts : Node_Index_Vectors.Vector;
         Needs  : Boolean := Style.Direction = Dir_RTL;
         RTL    : constant Boolean := Style.Direction = Dir_RTL;
         Dir    : constant Paragraph_Direction :=
           (if Style.Unicode_Bidi = Bidi_Plaintext then Auto
            elsif RTL then Given_RTL else Given_LTR);
         --  An override on the block covers its content.
         Block_Override : constant Natural :=
           (if Style.Unicode_Bidi in Bidi_Override | Bidi_Isolate_Override
            then (if RTL then RLO_C else LRO_C) else 0);

         --  The block holds more than Max_Bidi_Block_Characters.
         Over : Boolean := False;

         procedure Add (C : Natural) is
         begin
            if Natural (Codes.Length) >= Max_Bidi_Block_Characters then
               Over := True;
               return;
            end if;
            Codes.Append (Adi.Bidi_Data.Code_Point (C));
            if C >= 16#80#
              and then Class_Of (Adi.Bidi_Data.Code_Point (C))
                         in Adi.Bidi_Data.R | Adi.Bidi_Data.AL | Adi.Bidi_Data.AN
                          | Adi.Bidi_Data.RLE | Adi.Bidi_Data.RLO | Adi.Bidi_Data.RLI
                          | Adi.Bidi_Data.FSI
            then
               Needs := True;
            end if;
         end Add;

         procedure Start_Paragraph is
         begin
            Starts.Append (Natural (Codes.Length) + 1);
            if Block_Override /= 0 then
               Add (Block_Override);
            end if;
            declare
               Count : Natural := (if Block_Override /= 0 then 1 else 0);
            begin
               for F in 2 .. Natural (Frames.Length) loop
                  declare
                     Fr   : Bidi_Frame renames Frames.Reference (F).Element.all;
                     Need : constant Natural :=
                       (if Fr.Open_1 = 0 then 0 elsif Fr.Open_2 = 0 then 1 else 2);
                  begin
                     Fr.Opened := Need > 0 and then Count + Need <= Max_Bidi_Reopened;
                     if Fr.Opened then
                        Add (Fr.Open_1);
                        if Fr.Open_2 /= 0 then
                           Add (Fr.Open_2);
                        end if;
                        Count := Count + Need;
                     end if;
                  end;
               end loop;
            end;
         end Start_Paragraph;

         procedure Break_Paragraph is
         begin
            Add (PS_C);
            Start_Paragraph;
         end Break_Paragraph;

         procedure Add_Text (Node_Index : Positive; Mode : White_Space_Value) is
            Text : constant String := To_String (Self.Nodes (Node_Index).Text);
            I    : Natural := Text'First;
            Code : Natural;
            Size : Positive;
         begin
            Parts.Append (Bidi_Part'(Node  => Node_Index,
                                     First => Natural (Codes.Length) + 1,
                                     Kind  => Text_Part_Kind));
            while I <= Text'Last and then not Over loop
               Adi.Bidi.Decode (Text, I, Code, Size);
               case Mode is
                  when WS_Pre | WS_Pre_Wrap =>
                     if Code = 16#0A# then
                        Add (Code);
                        Start_Paragraph;
                     elsif Code = 16#0D# then
                        Add (None_C);
                     else
                        Add (Code);
                     end if;
                  when WS_Pre_Line =>
                     if Code = 16#0D#
                       or else (Code = 16#0A# and then (I = Text'First or else Text (I - 1) /= ASCII.CR))
                     then
                        Add (16#0A#);
                        Start_Paragraph;
                     elsif Code = 16#0A# then
                        Add (None_C);
                     elsif Code = 16#09# then
                        Add (16#20#);
                     else
                        Add (Code);
                     end if;
                  when others =>
                     Add (if Code in 16#09# | 16#0A# | 16#0D# then 16#20# else Code);
               end case;
               --  Any other paragraph separator ends a paragraph too.
               if (Code in 16#1C# .. 16#1E#
                   or else (Code in 16#80# .. 16#10FFFF#
                            and then Class_Of (Adi.Bidi_Data.Code_Point (Code))
                                     = Adi.Bidi_Data.B))
               then
                  Start_Paragraph;
               end if;
               I := I + Size;
            end loop;
         end Add_Text;

         procedure Push
           (Element  : Positive;
            Children : Node_Index_Vectors.Vector;
            S        : Resolved_Style;
            Controls : Boolean)
         is
            F : Bidi_Frame;
            L_Or_R : constant Boolean := S.Direction = Dir_RTL;
         begin
            F.Children := Children;
            F.Style := S;
            if Controls
              and then S.Unicode_Bidi in Bidi_Isolate | Bidi_Isolate_Override | Bidi_Plaintext
            then
               F.Isolates := Element;
               Parts.Append (Bidi_Part'(Node  => Element,
                                        First => Natural (Codes.Length) + 1,
                                        Kind  => Isolate_Open));
            end if;
            if Controls then
               case S.Unicode_Bidi is
                  when Bidi_Normal =>
                     null;
                  when Bidi_Embed =>
                     F.Open_1 := (if L_Or_R then RLE_C else LRE_C);
                     F.Close_1 := PDF_C;
                  when Bidi_Isolate =>
                     F.Open_1 := (if L_Or_R then RLI_C else LRI_C);
                     F.Close_1 := PDI_C;
                  when Bidi_Override =>
                     F.Open_1 := (if L_Or_R then RLO_C else LRO_C);
                     F.Close_1 := PDF_C;
                  when Bidi_Isolate_Override =>
                     F.Open_1 := (if L_Or_R then RLI_C else LRI_C);
                     F.Open_2 := (if L_Or_R then RLO_C else LRO_C);
                     F.Close_1 := PDF_C;
                     F.Close_2 := PDI_C;
                  when Bidi_Plaintext =>
                     F.Open_1 := FSI_C;
                     F.Close_1 := PDI_C;
               end case;
            end if;
            if F.Open_1 /= 0 then
               Add (F.Open_1);
            end if;
            if F.Open_2 /= 0 then
               Add (F.Open_2);
            end if;
            Frames.Append (F);
         end Push;

         function Generated (C : Positive) return Node is
           (if Self.Has_Pseudo_Rules or else not Self.Details.Is_Empty
            then With_Generated (Self, C) else Self.Nodes (C));

         --  Element C, a child of the element of frame Top: a frame of
         --  its own when it is inline, a character when atomic, a break
         --  when a block.
         procedure Visit_Element (C : Positive; Top : Positive) with No_Inline is
            S   : constant Resolved_Style := Element_Style (C, Frames (Top).Style);
            Tag : constant String := To_String (Self.Nodes (C).Tag_Name);
            Display_Set : constant Boolean :=
              Opt_Display.Is_Set (Self.Cascades (C).Rules.Display);
         begin
            if S.Display = Display_Contents then
               Push (C, Generated (C).Children, S, Controls => False);
            elsif S.Display = Display_None
              or else S.Position in Absolute | Fixed
              or else S.Float_Mode /= Float_None
            then
               null;
            elsif Tag = "img" or else Tag = "svg" then
               Parts.Append (Bidi_Part'(Node  => C,
                                        First => Natural (Codes.Length) + 1,
                                        Kind  => Atomic_Part));
               Add (if S.Unicode_Bidi in Bidi_Embed | Bidi_Override
                    then (if S.Direction = Dir_RTL then 16#200F# else 16#200E#)
                    else 16#FFFC#);
            elsif Tag = "hr" or else Is_Block_Element (Tag, Display_Set, S) then
               Break_Paragraph;
            else
               Push (C, Generated (C).Children, S, Controls => True);
            end if;
         end Visit_Element;

         procedure Push_Root with No_Inline is
         begin
            Frames.Append (Bidi_Frame'(Children => N.Children, Style => Style, others => <>));
         end Push_Root;

         procedure Grow_Nodes is
            use type Ada.Containers.Count_Type;
         begin
            while Bidi_Nodes.Length < Self.Nodes.Length loop
               Bidi_Nodes.Append (Bidi_Node'(others => <>));
            end loop;
         end Grow_Nodes;
      begin
         Flow.Bidi_Block := False;
         Flow.Bidi_Para := (if RTL then 1 else 0);
         Flow.Space_Level := Flow.Bidi_Para;
         if not Bidi_Gate then
            return;
         end if;
         Grow_Nodes;
         if Bidi_Nodes (Block).Prepared then
            Flow.Bidi_Block := Bidi_Nodes (Block).Bidi;
            if Flow.Bidi_Block then
               Flow.Bidi_Para := Bidi_Nodes (Block).Para;
               Flow.Space_Level := Flow.Bidi_Para;
            end if;
            return;
         end if;
         Bidi_Nodes.Reference (Block).Prepared := True;

         Push_Root;
         Start_Paragraph;
         while not Frames.Is_Empty and then not Over loop
            declare
               Top : constant Positive := Frames.Last_Index;
            begin
               if Frames (Top).Next > Natural (Frames (Top).Children.Length) then
                  if Frames (Top).Close_1 /= 0 and then Frames (Top).Opened then
                     Add (Frames (Top).Close_1);
                  end if;
                  if Frames (Top).Close_2 /= 0 and then Frames (Top).Opened then
                     Add (Frames (Top).Close_2);
                  end if;
                  if Frames (Top).Isolates /= 0 and then Frames (Top).Opened then
                     Parts.Append (Bidi_Part'(Node  => Frames (Top).Isolates,
                                              First => Natural (Codes.Length),
                                              Kind  => Isolate_Close));
                  end if;
                  Frames.Delete_Last;
               else
                  declare
                     C : constant Natural := Frames (Top).Children (Frames (Top).Next);
                  begin
                     Frames.Reference (Top).Next := Frames (Top).Next + 1;
                     if C > 0 then
                        case Self.Nodes (C).Kind is
                           when Text_Node =>
                              Add_Text (C, Frames (Top).Style.White_Space);
                           when Break_Node =>
                              Break_Paragraph;
                           when Element_Node =>
                              Visit_Element (C, Top);
                        end case;
                     end if;
                  end;
               end if;
            end;
         end loop;

         if Over then
            Self.Stats.Bidi_Unordered := Self.Stats.Bidi_Unordered + 1;
         end if;
         if Over or else not Needs or else Codes.Is_Empty then
            Bidi_Nodes.Reference (Block).Bidi := False;
            return;
         end if;
         Bidi_Nodes.Reference (Block).Bidi := True;
         Self.Stats.Bidi_Blocks := Self.Stats.Bidi_Blocks + 1;

         declare
            Count    : constant Positive := Natural (Codes.Length);
            Codes_H  : Code_Arrays.Holder (1, Count);
            All_Codes : Code_Array renames Codes_H.Data.all;
            Lv_H     : Level_Arrays.Holder (1, Count);
            Lv       : Level_Array renames Lv_H.Data.all;
            Para_H   : Level_Arrays.Holder (1, Count);
            Para_Of  : Level_Array renames Para_H.Data.all;
            First_Para : Level := 0;
         begin
            for K in 1 .. Count loop
               All_Codes (K) := Codes (K);
            end loop;
            for P in 1 .. Natural (Starts.Length) loop
               declare
                  A : constant Positive := Starts (P);
                  B : constant Natural :=
                    (if P < Natural (Starts.Length) then Starts (P + 1) - 1 else Count);
                  Got : Level;
               begin
                  if A <= B then
                     Resolve (All_Codes (A .. B), Dir, Lv (A .. B), Got);
                     for K in A .. B loop
                        Para_Of (K) := Got;
                     end loop;
                     if P = 1 then
                        First_Para := Got;
                     end if;
                  end if;
               end;
            end loop;

            Grow_Nodes;
            for Part of Parts loop
               if Part.Kind = Isolate_Close then
                  if Bidi_Nodes (Part.Node).Close_At = 0 then
                     Bidi_Nodes.Reference (Part.Node).Close_At := Natural (Bidi_Store.Length) + 1;
                     Bidi_Store.Append (Level_Byte (Lv (Part.First)));
                  end if;
               elsif Bidi_Nodes (Part.Node).First = 0 then
                  Bidi_Nodes.Reference (Part.Node).First := Natural (Bidi_Store.Length) + 1;
                  if Part.Kind in Atomic_Part | Isolate_Open then
                     Bidi_Store.Append
                       (Level_Byte (Lv (Part.First))
                        + (if Para_Of (Part.First) = 1 then Bidi_RTL_Para else 0));
                  else
                     declare
                        Text : constant String := To_String (Self.Nodes (Part.Node).Text);
                        I    : Natural := Text'First;
                        K    : Natural := Part.First;
                        Code : Natural;
                        Size : Positive;
                     begin
                        while I <= Text'Last loop
                           Adi.Bidi.Decode (Text, I, Code, Size);
                           for B in 1 .. Size loop
                              Bidi_Store.Append
                                (Level_Byte (Lv (K))
                                 + (if Para_Of (K) = 1 then Bidi_RTL_Para else 0));
                           end loop;
                           K := K + 1;
                           I := I + Size;
                        end loop;
                     end;
                  end if;
               end if;
            end loop;
            Bidi_Nodes.Reference (Block).Para := First_Para;
            Flow.Bidi_Block := True;
            Flow.Bidi_Para := First_Para;
            Flow.Space_Level := First_Para;
         end;
      end Prepare_Bidi;

      --  The absolutely positioned children the last Item_Sources met
      --  among its container's own, in order, each as its index and then
      --  1 when it is fixed, else 0; and whether it met an element of
      --  display: contents, whose own it leaves out.
      Sourced_Absolutes : Node_Index_Vectors.Vector;
      Sourced_Contents  : Boolean := False;

      --  The items of a flex or grid container: its element children,
      --  and runs of its other children holding text. An element of
      --  display: contents is no item: its children are, gathered alike.
      function Item_Sources
        (Parent : Node; Parent_Style : Resolved_Style)
         return Item_Source_Vectors.Vector
      is
         Result_Items : Item_Source_Vectors.Vector;

         --  What a child of a holder is to Gather.
         type Child_Kind is
           (Not_Element, Contents_Child, Item_Child, Absolute_Child, Fixed_Child, No_Item);

         --  Child Idx of a holder of style Holder_Style: its kind; for a
         --  text node, whether it holds more than white space; for an
         --  element of display: contents, its style interned and its
         --  link.
         procedure Classify
           (Idx          : Positive;
            Holder_Style : Resolved_Style;
            Holder_Link  : Unbounded_String;
            Kind         : out Child_Kind;
            Has_Text     : out Boolean;
            Style_H      : out Resolved_Handle;
            Link         : out Unbounded_String)
         with No_Inline
         is
            C : Node renames Self.Nodes.Constant_Reference (Idx).Element.all;
         begin
            Has_Text := False;
            Style_H := Default_Handle;
            Link := Holder_Link;
            if C.Kind = Element_Node then
               declare
                  S : constant Resolved_Style := Element_Style (Idx, Holder_Style);
               begin
                  if S.Display = Display_Contents then
                     Kind := Contents_Child;
                     Style_H := Intern (S);
                     if To_String (C.Tag_Name) = "a" then
                        Link := C.Attrs.Href_Attr;
                     end if;
                  --  An absolutely positioned child is not an item.
                  elsif S.Display /= Display_None
                    and then S.Position not in Absolute | Fixed
                  then
                     Kind := Item_Child;
                  elsif S.Display /= Display_None then
                     Kind := (if S.Position = Fixed then Fixed_Child else Absolute_Child);
                  else
                     Kind := No_Item;
                  end if;
               end;
            else
               Kind := Not_Element;
               Has_Text :=
                 C.Kind = Text_Node
                 and then (for some Ch of To_String (C.Text) => not Is_Whitespace (Ch));
            end if;
         end Classify;

         function Generated_Children (Idx : Positive) return Node_Index_Vectors.Vector is
           (With_Generated (Self, Idx).Children)
         with No_Inline;

         --  Holder_Style is what Held names when Holder_Index is not 0.
         procedure Gather
           (Children     : Node_Index_Vectors.Vector;
            Holder_Index : Natural;
            Holder_Style : Resolved_Style;
            Held         : Resolved_Handle;
            Holder_Link  : Unbounded_String)
         is
            Run_First    : Natural := 0;
            Run_Has_Text : Boolean := False;

            procedure Close_Run (Last : Natural) is
            begin
               if Run_First > 0 and then Run_Has_Text then
                  Result_Items.Append
                    (Item_Source'(Element => 0, First => Run_First, Last => Last,
                                  Holder => Holder_Index, Held_Style => Held,
                                  Held_Link => Holder_Link));
               end if;
               Run_First := 0;
               Run_Has_Text := False;
            end Close_Run;
         begin
            for K in 1 .. Natural (Children.Length) loop
               declare
                  Idx : constant Natural := Children.Element (K);
               begin
                  if Idx > 0 then
                     declare
                        Kind     : Child_Kind;
                        Has_Text : Boolean;
                        Style_H  : Resolved_Handle;
                        Link     : Unbounded_String;
                     begin
                        Classify (Idx, Holder_Style, Holder_Link, Kind, Has_Text, Style_H, Link);
                        case Kind is
                           when Contents_Child =>
                              Close_Run (K - 1);
                              Sourced_Contents := True;
                              Gather (Generated_Children (Idx), Idx, Ref (Style_H).all, Style_H, Link);
                           when Item_Child =>
                              Close_Run (K - 1);
                              Result_Items.Append
                                (Item_Source'(Element => Idx, First => K, Last => K,
                                              Holder => Holder_Index, Held_Style => Held,
                                              Held_Link => Holder_Link));
                           when Absolute_Child | Fixed_Child =>
                              Close_Run (K - 1);
                              if Holder_Index = 0 then
                                 Sourced_Absolutes.Append (Idx);
                                 Sourced_Absolutes.Append (Boolean'Pos (Kind = Fixed_Child));
                              end if;
                           when No_Item =>
                              Close_Run (K - 1);
                           when Not_Element =>
                              if Run_First = 0 then
                                 Run_First := K;
                              end if;
                              if Has_Text then
                                 Run_Has_Text := True;
                              end if;
                        end case;
                     end;
                  end if;
               end;
            end loop;
            Close_Run (Natural (Children.Length));
         end Gather;
      begin
         Sourced_Absolutes.Clear;
         Sourced_Contents := False;
         Gather (Parent.Children, 0, Parent_Style, Default_Handle, Null_Unbounded_String);
         return Result_Items;
      end Item_Sources;

      --  Enqueue_Absolute_Children for the container Item_Sources has
      --  just gathered, from what it met.
      procedure Enqueue_Sourced_Absolutes
        (Parent : Node; Parent_Style : Resolved_Style; Link : String) is
      begin
         if Sourced_Contents then
            Enqueue_Absolute_Children (Parent, Parent_Style, Link);
            return;
         end if;
         for K in 1 .. Natural (Sourced_Absolutes.Length) / 2 loop
            Enqueue_Absolute
              (Sourced_Absolutes (2 * K - 1), Parent_Style, Link, Block_Level => True,
               Fixed => Sourced_Absolutes (2 * K) = 1);
         end loop;
      end Enqueue_Sourced_Absolutes;

      --  The link an item's content is in: its holder's, else Link.
      function Held_Link_Of (Src : Item_Source; Link : String) return String is
        (if Length (Src.Held_Link) > 0 then To_String (Src.Held_Link) else Link);

      --  Starts the flow of its own an item is laid out in, from Outer,
      --  the flow around it.
      procedure Open_Item_Flow
        (Outer    : Flow_State;
         Box      : Rectangle;
         Margin   : Edge_Pixels;
         Pct_Base : Pixel_Type;
         Sizing   : Sizing_Mode)
      with No_Inline
      is
      begin
         Flow :=
           (Block_Left            => Box.X - Margin.Left,
            Block_Right           => Box.X + Box.Width + Margin.Right,
            X                    => Box.X - Margin.Left,
            Y                    => Box.Y - Pixel_Type'Max (0.0, Margin.Top),
            Line_Base_H          => Outer.Line_Base_H,
            Line_Base_Ascent     => Outer.Line_Base_Ascent,
            Line_Base_Descent    => Outer.Line_Base_Descent,
            Current_Line_H       => Outer.Line_Base_H,
            Current_Line_Ascent  => Outer.Line_Base_Ascent,
            Current_Line_Descent => Outer.Line_Base_Descent,
            Current_Line_Align   => Outer.Current_Line_Align,
            Current_Line_RTL     => Outer.Current_Line_RTL,
            Extent               => Box.X,
            Sizing               => Sizing,
            Item_Base            => Pct_Base,
            others               => <>);
      end Open_Item_Flow;

      --  A run of text and breaks inside an element of display: contents.
      procedure Lay_Out_Held_Run (Src : Item_Source; Link : String) with No_Inline is
         Holder : constant Node := With_Generated (Self, Src.Holder);
         Held   : constant String := Held_Link_Of (Src, Link);
      begin
         for K in Src.First .. Src.Last loop
            if Holder.Children.Element (K) > 0 then
               Layout_Node (Holder.Children.Element (K), Ref (Src.Held_Style).all, Held);
            end if;
         end loop;
      end Lay_Out_Held_Run;

      --  Ends an item's flow: where it ended, and the flow around it back.
      procedure Close_Item_Flow
        (Outer  : Flow_State;
         Bottom : out Pixel_Type;
         Extent : out Pixel_Type)
      with No_Inline
      is
      begin
         --  Text, or an image, left on an unfinished line.
         if Has_Line_Content or else Pending_Space then
            New_Line;
         end if;

         --  Its floats are inside it.
         Bottom := Adi.HTML_Floats.Bottom (Flow.Floats, Flow.Y);
         Extent := Flow.Extent;
         Flow := Outer;
      end Close_Item_Flow;

      --  Lay out one item with its border box at Box.X, Box.Y, Box.Width,
      --  in a flow of its own, and report where it ended. Box.Height is
      --  not read: the content decides. Margin is the item's as its own
      --  block entry will resolve it against Pct_Base; zero for an
      --  atomic item, which places none. The flow around it waits on the
      --  heap.
      procedure Lay_Out_Item
        (Parent       : Node;
         Src          : Item_Source;
         Parent_Style : Resolved_Style;
         Link         : String;
         Box          : Rectangle;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Sizing       : Sizing_Mode;
         Bottom       : out Pixel_Type;
         Extent       : out Pixel_Type)
      is
         Outer : Flow_State_Access := new Flow_State'(Flow);
      begin
         Open_Item_Flow (Outer.all, Box, Margin, Pct_Base, Sizing);

         if Src.Element > 0 then
            if Src.Holder > 0 then
               Layout_Node
                 (Src.Element, Ref (Src.Held_Style).all, Held_Link_Of (Src, Link),
                  As_Item => True);
            else
               Layout_Node (Src.Element, Parent_Style, Link, As_Item => True);
            end if;
         elsif Src.Holder > 0 then
            Lay_Out_Held_Run (Src, Link);
         else
            for K in Src.First .. Src.Last loop
               if Parent.Children.Element (K) > 0 then
                  Layout_Node (Parent.Children.Element (K), Parent_Style, Link);
               end if;
            end loop;
         end if;

         Close_Item_Flow (Outer.all, Bottom, Extent);
         Free (Outer);
      exception
         when others =>
            Free (Outer);
            raise;
      end Lay_Out_Item;

      function Sixty_Fourths (P : Pixel_Type) return Long_Integer is
        (Long_Integer (Long_Float'Rounding (Long_Float (P) * 64.0)));

      --  Images laid out before they loaded, so a measurement can tell
      --  which it holds.
      Unloaded_Images : Source_Vectors.Vector;

      function First_Node (Parent : Node; Src : Item_Source) return Positive is
        (if Src.Element > 0 then Src.Element
         elsif Src.Holder > 0
         then With_Generated (Self, Src.Holder).Children.Element (Src.First)
         else Parent.Children.Element (Src.First))
      with No_Inline;

      function Trial_Key_Of
        (Parent   : Node;
         Src      : Item_Source;
         Pct_Base : Pixel_Type;
         Sizing   : Sizing_Mode;
         Width    : Pixel_Type) return Trial_Key
      is
        ((Node   => First_Node (Parent, Src),
          Sizing => Sizing,
          Width  => (if Sizing = Normal_Sizing then Sixty_Fourths (Width) else 0),
          Base   => Sixty_Fourths (Pct_Base),
          Captionless => Captionless));

      --  The measurement kept for Key, if any, in R.
      function Kept_Trial (Key : Trial_Key; R : in out Trial_Result) return Boolean
      with No_Inline
      is
         Found : constant Trial_Maps.Cursor := Self.Trials.Find (Key);
      begin
         if Trial_Maps.Has_Element (Found) then
            Unloaded_Images.Append_Vector (Trial_Maps.Element (Found).Unloaded);
            R := Trial_Maps.Element (Found);
            return True;
         end if;
         return False;
      end Kept_Trial;

      procedure Mark_Trial (M : out Trial_Marks) with No_Inline is
      begin
         Self.Stats.Trials := Self.Stats.Trials + 1;
         M.Items := Result.Items.Length;
         M.Links := Result.Links.Length;
         M.Lists := List_Stack;
         M.Absolutes := Absolutes.Length;
         M.Floats := Float_Ranges.Length;
         M.Shifts := Shifts.Length;
         M.Clips := Clips.Length;
         M.Masks := Masked.Length;
         M.Unloaded := Natural (Unloaded_Images.Length);
      end Mark_Trial;

      --  Throws away what a trial laid out, and keeps its result for Key.
      procedure Undo_Trial (M : Trial_Marks; Key : Trial_Key; R : in out Trial_Result)
      with No_Inline
      is
      begin
         Result.Items.Set_Length (M.Items);
         Result.Links.Set_Length (M.Links);
         Absolutes.Set_Length (M.Absolutes);
         Float_Ranges.Set_Length (M.Floats);
         Shifts.Set_Length (M.Shifts);
         Clips.Set_Length (M.Clips);
         Masked.Set_Length (M.Masks);
         List_Stack := M.Lists;
         --  Each once: an item nested in many measured ones repeats.
         for K in M.Unloaded + 1 .. Natural (Unloaded_Images.Length) loop
            if not R.Unloaded.Contains (Unloaded_Images (K)) then
               R.Unloaded.Append (Unloaded_Images (K));
            end if;
         end loop;
         Self.Trials.Insert (Key, R);
      end Undo_Trial;

      --  Lay Src out at Width and throw the result away, keeping only
      --  how tall it came out and how far its content reached.
      function Trial
        (Parent       : Node;
         Src          : Item_Source;
         Parent_Style : Resolved_Style;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Sizing       : Sizing_Mode;
         Width        : Pixel_Type) return Trial_Result
      is
         --  Margin follows from Pct_Base, so the key need not carry it.
         Key   : constant Trial_Key := Trial_Key_Of (Parent, Src, Pct_Base, Sizing, Width);
         Marks : Trial_Marks;
         R     : Trial_Result;
      begin
         if Kept_Trial (Key, R) then
            return R;
         end if;
         Mark_Trial (Marks);
         Lay_Out_Item
           (Parent, Src, Parent_Style, "", (0.0, 0.0, Width, 0.0), Margin,
            Pct_Base, Sizing, R.Bottom, R.Extent);
         Undo_Trial (Marks, Key, R);
         return R;
      end Trial;

      Unbounded_Width : constant Pixel_Type := 1.0E6;

      --  An item's min-content and max-content border-box widths.
      procedure Content_Widths
        (Parent       : Node;
         Src          : Item_Source;
         Parent_Style : Resolved_Style;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Min_W, Max_W : out Pixel_Type) is
      begin
         Min_W := Pixel_Type'Max
           (0.0, Trial (Parent, Src, Parent_Style, Margin, Pct_Base,
                        Min_Content_Sizing, 0.0).Extent - Margin.Right);
         Max_W := Pixel_Type'Max
           (Min_W, Trial (Parent, Src, Parent_Style, Margin, Pct_Base,
                          Max_Content_Sizing, Unbounded_Width).Extent - Margin.Right);
      end Content_Widths;

      --  An item's border-box height at border-box width Width.
      function Height_At
        (Parent       : Node;
         Src          : Item_Source;
         Parent_Style : Resolved_Style;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Width        : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max
           (0.0, Trial (Parent, Src, Parent_Style, Margin, Pct_Base,
                        Normal_Sizing, Width).Bottom));

      --  Some child of Table, a table's own node, is displayed as a
      --  caption. Its display is its rules' alone: nothing inherits it.
      function Has_Caption (Table : Node) return Boolean with No_Inline is
      begin
         for C of Table.Children loop
            if C > 0 and then Self.Nodes (C).Kind = Element_Node then
               Ensure_Cascade (Self, C);
               if Resolve (Self.Cascades (C).Rules).Display = Table_Caption then
                  return True;
               end if;
            end if;
         end loop;
         return False;
      end Has_Caption;

      --  An element displayed as a table: its content's widths, its
      --  captions wrapping to its width, so that they widen it to their
      --  narrowest rather than their widest.
      procedure Table_Content_Widths
        (Parent       : Node;
         Element      : Positive;
         Parent_Style : Resolved_Style;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Min_W, Max_W : out Pixel_Type)
      is
         Src   : constant Item_Source := (Element => Element, First => 1, Last => 1, others => <>);
         Saved : constant Natural := Captionless;
         Bare_Min, Bare_Max : Pixel_Type;
      begin
         Content_Widths (Parent, Src, Parent_Style, Margin, Pct_Base, Min_W, Max_W);
         --  Without a caption the measure passing over captions is this one.
         if not Has_Caption (Parent) then
            return;
         end if;
         Captionless := Element;
         Content_Widths (Parent, Src, Parent_Style, Margin, Pct_Base, Bare_Min, Bare_Max);
         Captionless := Saved;
         Max_W := Pixel_Type'Max (Bare_Max, Min_W);
      exception
         when others =>
            Captionless := Saved;
            raise;
      end Table_Content_Widths;

      --  A float: as wide as its width says, or as its content within
      --  the room its containing block has; placed beside the floats
      --  before it, at the top of the line when nothing is on the line
      --  yet and below it otherwise; laid out there in a flow of its own.
      --  In an intrinsic measure every float is a left one, so that they
      --  add up rather than reach the measure's far edge. N is the
      --  element's node, what its measures take as their parent.
      procedure Lay_Out_Float
        (Element      : Positive;
         N            : Node;
         Style        : Resolved_Style;
         Parent_Style : Resolved_Style;
         Link         : String)
      is
         use type Ada.Containers.Count_Type;
         Tag      : constant String := To_String (N.Tag_Name);
         Src      : constant Item_Source := (Element => Element, First => 1, Last => 1, others => <>);
         Normal   : constant Boolean := Flow.Sizing = Normal_Sizing;
         CB_W     : constant Pixel_Type := Block_Width;
         Pct_Base : constant Pixel_Type := (if Normal then CB_W else 0.0);
         M        : constant Edge_Pixels := Resolve_Margin_Edges (Style.Margin, Style, CB_W);
         --  An atomic float places no margin of its own.
         Flow_M   : constant Edge_Pixels :=
           (if Is_Atomic (Tag) and then Tag /= "hr" then Zero_Edges else M);
         None     : constant Pixel_Type := Pixel_Type'Last;
         Side     : constant Adi.HTML_Floats.Float_Side :=
           (if Style.Float_Mode = Float_Right and then Normal
            then Adi.HTML_Floats.Right else Adi.HTML_Floats.Left);
         Clear    : constant Adi.HTML_Floats.Clear_Side := Clear_Side_Of (Style.Clear_Mode);
         Was_Empty : constant Boolean := not Has_Line_Content;
         Old_Start : constant Pixel_Type := Line_Start;
         W, H, Decl_H, Lo, Bottom, Extent : Pixel_Type;
         Box       : Rectangle;
         Mark      : constant Ada.Containers.Count_Type := Result.Items.Length;
      begin
         W := Declared_Px (Style.Width, Pct_Base, Style);
         if W = None then
            declare
               Min_C, Max_C : Pixel_Type;
            begin
               if Style.Display in Table | Inline_Table then
                  Table_Content_Widths (N, Element, Parent_Style, Flow_M, Pct_Base, Min_C, Max_C);
               else
                  Content_Widths (N, Src, Parent_Style, Flow_M, Pct_Base, Min_C, Max_C);
               end if;
               W := Pixel_Type'Min
                 (Max_C, Pixel_Type'Max (Min_C, CB_W - M.Left - M.Right));
            end;
         end if;
         W := Pixel_Type'Min (W, Declared_Px (Style.Max_Width, Pct_Base, Style));
         Lo := Declared_Px (Style.Min_Width, Pct_Base, Style);
         if Lo /= None then
            W := Pixel_Type'Max (W, Lo);
         end if;
         W := Pixel_Type'Max (0.0, W);

         declare
            Of_H : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Def_H);
         begin
            Decl_H := Declared_Px (Style.Height, Of_H, Style);
            H := (if Decl_H /= None then Decl_H
                  else Height_At (N, Src, Parent_Style, Flow_M, Pct_Base, W));
            H := Pixel_Type'Min (H, Declared_Px (Style.Max_Height, Of_H, Style));
            Lo := Declared_Px (Style.Min_Height, Of_H, Style);
            if Lo /= None then
               H := Pixel_Type'Max (H, Lo);
            end if;
         end;

         declare
            Top : constant Pixel_Type :=
              Adi.HTML_Floats.Clear_Y
                (Flow.Floats, Clear,
                 (if Was_Empty then Line_Top else Y + Current_Line_H));
         begin
            Box := Adi.HTML_Floats.Place
              (Flow.Floats, Side,
               W + M.Left + M.Right, H + M.Top + M.Bottom, Top,
               Block_Left, Block_Right);
         end;

         Lay_Out_Item
           (N, Src, Parent_Style, Link,
            (Box.X + M.Left, Box.Y + M.Top, W, 0.0), Flow_M,
            Pct_Base, Normal_Sizing, Bottom, Extent);

         if Result.Items.Length > Mark then
            --  A declared height or a limit sizes its panel, the first
            --  thing a block adds; an atomic float is its own size.
            if not Is_Atomic (Tag) then
               Result.Items.Reference (Positive (Mark) + 1).Geometry.Height := H;
            end if;
            Float_Ranges.Append
              (Item_Range'(First => Positive (Mark) + 1, Last => Positive (Result.Items.Length)));
         end if;

         Flow.Extent :=
           Pixel_Type'Max (Flow.Extent, Box.X + Box.Width + Flow.Right_Inset);

         --  A line nothing is on yet starts beside it.
         if Was_Empty then
            X := X + (Line_Start - Old_Start);
         end if;
      end Lay_Out_Float;

      function Gap_Px
        (G : Gap_Value; Row_Gap : Boolean; Of_Size : Pixel_Type;
         Style : Resolved_Style) return Pixel_Type
      is
         L : constant Length_Value :=
           (case G.Kind is
               when Gap_Uniform  => G.All_Gap,
               when Gap_Separate => (if Row_Gap then G.Row_Gap else G.Column_Gap));
      begin
         return Local_Length_To_Px (L, Of_Size, Local_Font_Size_Px (Style));
      end Gap_Px;

      function Tag_Of (Src : Item_Source) return String is
        (if Src.Element > 0
         then To_String (Self.Nodes (Src.Element).Tag_Name)
         else "");

      --  An item's style and margins.
      procedure Measure_Style
        (It       : in out Item_Measure;
         Src      : Item_Source;
         Style    : Resolved_Style;
         Pct_Base : Pixel_Type)
      with No_Inline
      is
      begin
         It.Style :=
           (if Src.Element > 0 then Element_Style (Src.Element, Style)
            else Resolve_Element_Style (Empty_Style, Style, True));
         It.Margin :=
           (if Src.Element > 0 and then Tag_Of (Src) /= "hr"
            then Resolve_Margin_Edges (It.Style.Margin, It.Style, Pct_Base)
            else Zero_Edges);
         It.Flow_Margin :=
           (if Is_Atomic (Tag_Of (Src)) then Zero_Edges else It.Margin);
      end Measure_Style;

      --  Src's measured style for its Begin_Element, until Item_Style_For
      --  is reset: an item held in an element of display: contents
      --  inherits from that element instead.
      procedure Know_Item (Src : Item_Source; Style : aliased Resolved_Style) is
      begin
         if Src.Element > 0 and then Src.Holder = 0 then
            Item_Style := Style'Unchecked_Access;
            Item_Style_For := Src.Element;
         end if;
      end Know_Item;

      --  Styles, margins, declared sizes and min-/max-content widths.
      --  Percentages resolve against Pct_Base across and Of_H down.
      function Measure_Items
        (Parent   : Node;
         Style    : Resolved_Style;
         Sources  : Item_Source_Vectors.Vector;
         Pct_Base : Pixel_Type;
         Of_H     : Pixel_Type) return Item_Measure_Array
      is
      begin
         --  Built where it is returned, off the stack.
         return Items : Item_Measure_Array (1 .. Natural (Sources.Length)) do
         for I in Items'Range loop
            declare
               Src : constant Item_Source := Sources.Element (I);
               It  : Item_Measure renames Items (I);
            begin
               Measure_Style (It, Src, Style, Pct_Base);
               Know_Item (Src, It.Style);
               Content_Widths
                 (Parent, Src, Style, It.Flow_Margin, Pct_Base, It.Min_C, It.Max_C);
               Item_Style_For := 0;
               It.Decl_W := Declared_Px (It.Style.Width, Pct_Base, It.Style);
               It.Decl_H := Declared_Px (It.Style.Height, Of_H, It.Style);
            end;
         end loop;
         end return;
      end Measure_Items;

      --  Lay each item out at its border box and make its panel that box.
      procedure Place_Items
        (Parent   : Node;
         Style    : Resolved_Style;
         Link     : String;
         Sources  : Item_Source_Vectors.Vector;
         Items    : Item_Measure_Array;
         Boxes    : Rectangle_Array;
         Pct_Base : Pixel_Type)
      is
         use type Ada.Containers.Count_Type;
      begin
         for I in Items'Range loop
            declare
               Src    : constant Item_Source := Sources.Element (I);
               Mark   : constant Ada.Containers.Count_Type := Result.Items.Length;
               Bottom : Pixel_Type;
               Extent : Pixel_Type;
            begin
               Know_Item (Src, Items (I).Style);
               Lay_Out_Item
                 (Parent, Src, Style, Link, Boxes (I), Items (I).Flow_Margin,
                  Pct_Base, Normal_Sizing, Bottom, Extent);
               Item_Style_For := 0;
               --  The item's own panel is the first thing it added; the
               --  box the layout gave it overrides its content.
               if Src.Element > 0
                 and then not Is_Atomic (Tag_Of (Src))
                 and then Result.Items.Length > Mark
               then
                  Result.Items.Reference (Positive (Mark) + 1).Geometry := Boxes (I);
               end if;
            end;
         end loop;
      end Place_Items;

      --  A declared minimum that does not resolve is none.
      function Minimum_Px
        (V : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style)
         return Pixel_Type
      is
         P : constant Pixel_Type := Declared_Px (V, Of_Size, Style);
      begin
         return (if P = Pixel_Type'Last then 0.0 else P);
      end Minimum_Px;

      --  The container's content height when its own height is declared,
      --  else Pixel_Type'Last.
      --  The container's declared content height, as its block resolved
      --  it, or Pixel_Type'Last while that is auto.
      function Fixed_Content_Height return Pixel_Type is
        (if Block_Def_H < 0.0 then Pixel_Type'Last else Block_Def_H);

      --  A flex or grid container lays out no lines of its own, so outside
      --  markers waiting for one go beside its top edge, on a line that
      --  is closed without moving down.
      procedure Place_Markers_At_Top is
      begin
         if Flow.Pending_Markers.Is_Empty then
            return;
         end if;
         Place_Pending_Markers;
         Finalize_Line;
         Line_Runs.Clear;
         X := Line_Start;
         Current_Line_H := Line_Base_H;
         Current_Line_Ascent := Line_Base_Ascent;
         Current_Line_Descent := Line_Base_Descent;
      end Place_Markers_At_Top;

      procedure Start_Flex (F : in out Flex_State; Style : Resolved_Style) with No_Inline is
      begin
         F.Dir := Style.Flex_Direction;
         F.Is_Row := Is_Row_Direction (F.Dir);
         F.Left := Block_Left;
         F.Avail := Block_Width;
         F.Pct_Base := (if Flow.Sizing = Normal_Sizing then F.Avail else 0.0);
         F.Fixed_H := Fixed_Content_Height;
         F.Min_H := Block_Min_H;
         F.Of_H := (if F.Fixed_H = Pixel_Type'Last then 0.0 else F.Fixed_H);
         F.Column_Gap := Gap_Px (Style.Gap, False, F.Pct_Base, Style);
         F.Row_Gap := Gap_Px (Style.Gap, True, F.Of_H, Style);
         F.Main_Gap := (if F.Is_Row then F.Column_Gap else F.Row_Gap);
         F.Cross_Gap := (if F.Is_Row then F.Row_Gap else F.Column_Gap);
      end Start_Flex;

      --  A trial pass only wants to know how wide the container's
      --  content gets.
      procedure Measure_Flex_Extent
        (F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
      with No_Inline
      is
         Wide : Pixel_Type := 0.0;
      begin
         for I in 1 .. F.Count loop
            declare
               Own : constant Pixel_Type :=
                 (if Items (I).Decl_W /= Pixel_Type'Last then Items (I).Decl_W
                  elsif Flow.Sizing = Min_Content_Sizing then Items (I).Min_C
                  else Items (I).Max_C)
                 + Items (I).Margin.Left + Items (I).Margin.Right;
            begin
               if F.Is_Row
                 and then (Flow.Sizing = Max_Content_Sizing
                           or else Style.Flex_Wrap = No_Wrap)
               then
                  Wide := Wide + Own + (if I > 1 then F.Main_Gap else 0.0);
               else
                  Wide := Pixel_Type'Max (Wide, Own);
               end if;
            end;
         end loop;
         Flow.Extent :=
           Pixel_Type'Max (Flow.Extent, F.Left + Wide + Flow.Right_Inset);
      end Measure_Flex_Extent;

      function Stretches
        (Items : Item_Measure_Array; I : Positive; Style : Resolved_Style) return Boolean
      is
        ((Items (I).Style.Align_Self = Stretch
          or else (Items (I).Style.Align_Self = Auto
                   and then Style.Align_Items = Stretch))
         and then Items (I).Decl_W = Pixel_Type'Last);

      --  Item I's sizes as far as its preferred height, and the width
      --  that height is measured at when it is not declared.
      procedure Start_Flex_Item
        (F      : Flex_State;
         Items  : Item_Measure_Array;
         I      : Positive;
         Style  : Resolved_Style;
         Sizes  : out Flex_Item_Sizes;
         Across : out Pixel_Type)
      with No_Inline
      is
         Avail    : constant Pixel_Type := F.Avail;
         Pct_Base : constant Pixel_Type := F.Pct_Base;
         Of_H     : constant Pixel_Type := F.Of_H;
         It    : Item_Measure renames Items (I);
         S     : Resolved_Style renames It.Style;
         M     : Edge_Pixels renames It.Margin;
         Max_W : constant Pixel_Type := Declared_Px (S.Max_Width, Pct_Base, S);
         Max_H : constant Pixel_Type := Declared_Px (S.Max_Height, Of_H, S);
         Min_W : constant Pixel_Type := Minimum_Px (S.Min_Width, Pct_Base, S);
         Min_H : constant Pixel_Type := Minimum_Px (S.Min_Height, Of_H, S);

         function Clamp_W (W : Pixel_Type) return Pixel_Type is
           (Pixel_Type'Max (Min_W, Pixel_Type'Min (Max_W, W)));
      begin
         Sizes.Demand   := (Min_W, Min_H);
         Sizes.Declared := (It.Decl_W, It.Decl_H);
         Sizes.Max      := (Max_W, Max_H);
         Sizes.Margin   := M;

         if F.Is_Row then
            declare
               Pref_W : constant Pixel_Type :=
                 (if It.Decl_W /= Pixel_Type'Last then It.Decl_W else It.Max_C);
            begin
               Sizes.Base :=
                 (case S.Flex_Basis.Kind is
                     when Fixed =>
                        Local_Length_To_Px
                          (S.Flex_Basis.Size, Pct_Base, Local_Font_Size_Px (S)),
                     when CSS_Styles.Content => It.Max_C,
                     when Auto => Pref_W);
               Sizes.Content_Min := (It.Min_C, 0.0);
               Sizes.Preferred.Width := Pref_W;
               Across :=
                 Clamp_W (Pixel_Type'Min
                            (Sizes.Base,
                             Pixel_Type'Max
                               (0.0, Avail - M.Left - M.Right)));
            end;
         else
            declare
               Room : constant Pixel_Type :=
                 Pixel_Type'Max (0.0, Avail - M.Left - M.Right);
            begin
               Sizes.Preferred.Width := Clamp_W
                 (if It.Decl_W /= Pixel_Type'Last then It.Decl_W
                  elsif Stretches (Items, I, Style) then Room
                  else Pixel_Type'Min (It.Max_C, Pixel_Type'Max (It.Min_C, Room)));
               Across := Sizes.Preferred.Width;
            end;
         end if;
      end Start_Flex_Item;

      --  Item I's sizes from its preferred height H, and what the solver
      --  places it by.
      procedure Finish_Flex_Item
        (F     : in out Flex_State;
         It    : Item_Measure;
         I     : Positive;
         Sizes : in out Flex_Item_Sizes;
         H     : Pixel_Type)
      with No_Inline
      is
         S : Resolved_Style renames It.Style;
      begin
         if F.Is_Row then
            Sizes.Preferred.Height := H;
         else
            Sizes.Base :=
              (if S.Flex_Basis.Kind = Fixed
               then Local_Length_To_Px
                      (S.Flex_Basis.Size, F.Of_H, Local_Font_Size_Px (S))
               else H);
            Sizes.Content_Min := (It.Min_C, H);
            Sizes.Preferred.Height := H;
         end if;
         F.Infos_H.Data (I) := Make_Flex_Child_Info (S, F.Dir, Sizes);
      end Finish_Flex_Item;

      --  Cross size of the lines the items form, gaps included.
      function Lines_Cross
        (F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style) return Pixel_Type
      is
         Infos    : Flex_Child_Info_Array renames F.Infos_H.Data.all;
         Ranges_H : Heap_Flex_Lines.Holder (1, F.Count);
         Ranges   : Flex_Line_Array renames Ranges_H.Data.all;
         Lines  : Natural;
         Total  : Pixel_Type := 0.0;
      begin
         Form_Flex_Lines
           (Get_Main_Size ((F.Ctx.Container.Width, F.Ctx.Container.Height), F.Dir),
            F.Main_Gap, F.Dir, Style.Flex_Wrap, Infos, Ranges, Lines);
         for L in 1 .. Lines loop
            declare
               Deepest : Pixel_Type := 0.0;
            begin
               for I in Ranges (L).First .. Ranges (L).Last loop
                  Deepest := Pixel_Type'Max
                    (Deepest,
                     Pixel_Type'Max
                       (Infos (I).Min_Cross,
                        Pixel_Type'Min (Infos (I).Max_Cross, Infos (I).Content_Cross))
                     + (if F.Is_Row
                        then Items (I).Margin.Top + Items (I).Margin.Bottom
                        else Items (I).Margin.Left + Items (I).Margin.Right));
               end loop;
               Total := Total + Deepest;
            end;
         end loop;
         return Total + F.Cross_Gap * Pixel_Type (Natural'Max (0, Lines - 1));
      end Lines_Cross;

      --  The container's lines, the items' main sizes given out.
      procedure Start_Flex_Lines
        (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
      with No_Inline
      is
         Infos : Flex_Child_Info_Array renames F.Infos_H.Data.all;
      begin
         F.Ctx := Make_Flex_Context (Style, (F.Left, F.Top, F.Avail, 0.0));
         F.Ctx.Main_Gap  := F.Main_Gap;
         F.Ctx.Cross_Gap := F.Cross_Gap;

         if F.Is_Row then
            F.Ctx.Container.Height :=
              (if F.Fixed_H /= Pixel_Type'Last then F.Fixed_H
               else Pixel_Type'Max (Lines_Cross (F, Items, Style), F.Min_H));
            Compute_Flex_Layout (F.Ctx, Infos);
         else
            if F.Fixed_H /= Pixel_Type'Last then
               F.Ctx.Container.Height := F.Fixed_H;
            else
               for I in 1 .. F.Count loop
                  F.Ctx.Container.Height := F.Ctx.Container.Height
                    + Hypothetical_Main_Size (Infos (I))
                    + Items (I).Margin.Top + Items (I).Margin.Bottom
                    + (if I > 1 then F.Main_Gap else 0.0);
               end loop;
               F.Ctx.Container.Height := Pixel_Type'Max (F.Ctx.Container.Height, F.Min_H);
            end if;
            Compute_Flex_Layout (F.Ctx, Infos);
         end if;
      end Start_Flex_Lines;

      --  Item I's height at the width given out; True when it is not
      --  what the lines were formed by.
      function Reheight (F : in out Flex_State; I : Positive; H : Pixel_Type) return Boolean
      with No_Inline
      is
         Info : Flex_Child_Info renames F.Infos_H.Data (I);
      begin
         if abs (H - Info.Content_Cross) > 0.5 then
            Info.Content_Cross := H;
            return True;
         end if;
         return False;
      end Reheight;

      --  The lines again, from the heights the widths gave.
      procedure Reform_Flex_Lines
        (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
      with No_Inline
      is
      begin
         if F.Fixed_H = Pixel_Type'Last then
            F.Ctx.Container.Height := Pixel_Type'Max (Lines_Cross (F, Items, Style), F.Min_H);
         end if;
         Compute_Flex_Layout (F.Ctx, F.Infos_H.Data.all);
      end Reform_Flex_Lines;

      --  Lay out Parent's children as flex items in the content box the
      --  enclosing block left open: Block_Left .. Block_Right from Y down.
      --  Leaves Y at the bottom of the container's content. What the
      --  container keeps while its items are laid out is on the heap.
      procedure Layout_Flex_Container
        (Parent  : Node;
         Style   : Resolved_Style;
         Link    : String)
      is
         Sources : constant Item_Source_Vectors.Vector :=
           Item_Sources (Parent, Style);
         F : Flex_State_Access := new Flex_State (Natural (Sources.Length));
      begin
         Start_Flex (F.all, Style);
         Enqueue_Sourced_Absolutes (Parent, Style, Link);
         Flush_Pending_Margin;
         Place_Markers_At_Top;
         F.Top := Y;

         if F.Count = 0 then
            Y := F.Top + F.Of_H;
            Free (F);
            return;
         end if;

         declare
            Items : constant Item_Measure_Array :=
              Measure_Items (Parent, Style, Sources, F.Pct_Base, F.Of_H);
         begin
            if Flow.Sizing /= Normal_Sizing then
               Measure_Flex_Extent (F.all, Items, Style);
               Y := F.Top + F.Of_H;
               Free (F);
               return;
            end if;

            for I in 1 .. F.Count loop
               declare
                  Sizes  : Flex_Item_Sizes;
                  Across : Pixel_Type;
               begin
                  Start_Flex_Item (F.all, Items, I, Style, Sizes, Across);
                  Know_Item (Sources.Element (I), Items (I).Style);
                  Finish_Flex_Item
                    (F.all, Items (I), I, Sizes,
                     (if Items (I).Decl_H /= Pixel_Type'Last then Items (I).Decl_H
                      else Height_At (Parent, Sources.Element (I), Style,
                                      Items (I).Flow_Margin, F.Pct_Base, Across)));
                  Item_Style_For := 0;
               end;
            end loop;

            Start_Flex_Lines (F.all, Items, Style);

            --  Heights depend on the widths just given out.
            if F.Is_Row then
               declare
                  Changed : Boolean := False;
               begin
                  for I in 1 .. F.Count loop
                     if Items (I).Decl_H = Pixel_Type'Last then
                        Know_Item (Sources.Element (I), Items (I).Style);
                        if Reheight
                          (F.all, I,
                           Height_At (Parent, Sources.Element (I), Style, Items (I).Flow_Margin,
                                      F.Pct_Base, F.Infos_H.Data (I).Computed_Main))
                        then
                           Changed := True;
                        end if;
                        Item_Style_For := 0;
                     end if;
                  end loop;
                  if Changed then
                     Reform_Flex_Lines (F.all, Items, Style);
                  end if;
               end;
            end if;

            Place_Items
              (Parent, Style, Link, Sources, Items,
               Flex_To_Rectangles (F.Ctx, F.Infos_H.Data.all), F.Pct_Base);

            Y := F.Top + F.Ctx.Container.Height;
         end;

         X := Line_Start;
         Pending_Space := False;
         Set_Pending (0.0);
         Free (F);
      exception
         when others =>
            Free (F);
            raise;
      end Layout_Flex_Container;

      function Across (M : Edge_Pixels) return Pixel_Type is (M.Left + M.Right);
      function Down (M : Edge_Pixels) return Pixel_Type is (M.Top + M.Bottom);

      --  A grid item's percentage sizes are of its cell, which the
      --  tracks are still being sized from: none, until it has one.
      function Is_Pct (S : Size_Value) return Boolean is
        (S.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (S.Size));
      function Before_Cell (S : Size_Value; Declared : Pixel_Type)
        return Pixel_Type is
        (if Is_Pct (S) then Pixel_Type'Last else Declared);

      --  A grid's tracks and its items' places on them, from what its
      --  items need across.
      procedure Size_Grid
        (G     : in out Grid_State;
         Items : Item_Measure_Array;
         Style : Resolved_Style)
      with No_Inline
      is
         Count    : constant Positive := G.Count;
         Avail    : constant Pixel_Type := G.Avail;
         Pct_Base : constant Pixel_Type := G.Pct_Base;
         Of_H     : constant Pixel_Type := G.Of_H;
         Kids     : Grid_Child_Info_Array renames G.Kids_H.Data.all;
         --  Its columns and declared rows within the view's limits.
         function Bounded (C : Grid_Layout_Context) return Grid_Layout_Context is
           ((C with delta Columns       => Natural'Min (C.Columns, Max_Grid_Columns),
                          Explicit_Rows => Natural'Min (C.Explicit_Rows, Max_Grid_Row_Line)));
         Row_Spans : Natural := 0;
      begin
         G.Ctx := Bounded (Make_Grid_Context (Style, (G.Left, G.Top, Pct_Base, Of_H)));
         G.Cols := new Layout_Util.Pixel_Array (1 .. Natural'Max (1, G.Ctx.Columns));
         G.Bottom_Edge := G.Top;
         declare
            Ctx  : Grid_Layout_Context renames G.Ctx;
            Cols : Layout_Util.Pixel_Array renames G.Cols.all;
         begin
            Ctx.Column_Gap := Gap_Px (Style.Gap, False, Pct_Base, Style);
            Ctx.Row_Gap    := Gap_Px (Style.Gap, True, Of_H, Style);
            --  Rows fit their content. Columns take their items' content
            --  widths only while the container is being measured; laid out
            --  for real, they share the width and content wraps.
            Ctx.Use_Preferred_Floor_X := Flow.Sizing /= Normal_Sizing;
            Ctx.Use_Preferred_Floor_Y := True;
            --  Track lengths at the view's scale: px scaled as every other
            --  length is, em and rem of the view's own fonts, which are
            --  scaled already and so become renderer pixels.
            for T in 1 .. Ctx.Column_Tracks.Count loop
               declare
                  Track : Grid_Track_Spec renames Ctx.Column_Tracks.Tracks (T);
                  Scale : constant Float := Float (Pixel_Type'Max (0.01, Self.Content_Scale));
               begin
                  case Track.Kind is
                     when Track_Px | Track_Fit_Px =>
                        Track.Value := Track.Value * Scale;
                     when Track_Em =>
                        Track := (Track_Pix, Track.Value * Float (Local_Font_Size_Px (Style)));
                     when Track_Fit_Em =>
                        Track := (Track_Fit_Pix, Track.Value * Float (Local_Font_Size_Px (Style)));
                     when Track_Rem =>
                        Track := (Track_Pix, Track.Value * Float (Root_Font_Px));
                     when Track_Fit_Rem =>
                        Track := (Track_Fit_Pix, Track.Value * Float (Root_Font_Px));
                     when Track_Auto | Track_Fr | Track_Pix | Track_Fit_Pix
                        | Track_Min_Content =>
                        null;
                  end case;
               end;
            end loop;

            --  The row spans the grid's items take so far.
            Row_Spans := 0;
            for I in 1 .. Count loop
               declare
                  It     : Item_Measure renames Items (I);
                  S      : Resolved_Style renames It.Style;
                  Decl_W : constant Pixel_Type := Before_Cell (S.Width, It.Decl_W);
                  Max_W  : constant Pixel_Type :=
                    Before_Cell (S.Max_Width, Declared_Px (S.Max_Width, Pct_Base, S));
                  Min_W  : constant Pixel_Type :=
                    Pixel_Type'Min
                      (Max_W,
                       Automatic_Minimum
                         (Minimum_Declared => S.Min_Width.Kind = Fixed
                                              and then not Is_Pct (S.Min_Width),
                          Declared_Size    => Decl_W,
                          Overflow         => S.Overflow_X,
                          Demand           => Minimum_Px (S.Min_Width, 0.0, S),
                          Content_Min      => It.Min_C));
                  Pref_W : constant Pixel_Type :=
                    Pixel_Type'Max
                      (Min_W,
                       Pixel_Type'Min
                         (Max_W,
                          (if Decl_W /= Pixel_Type'Last then Decl_W
                           elsif Flow.Sizing = Min_Content_Sizing then Min_W
                           elsif Flow.Sizing = Max_Content_Sizing then It.Max_C
                           else Pixel_Type'Min
                                  (It.Max_C,
                                   Pixel_Type'Max (Min_W, Avail - Across (It.Margin))))));
                  --  Measured for its max-content width, a flexible
                  --  column holds its widest content.
                  Floor_W : constant Pixel_Type :=
                    (if Flow.Sizing = Max_Content_Sizing then Pref_W else Min_W);
               begin
                  Kids (I) := Make_Grid_Child_Info
                    (Ctx, S,
                     Preferred => (Pref_W + Across (It.Margin),
                                   (if It.Decl_H /= Pixel_Type'Last
                                    then It.Decl_H + Down (It.Margin) else 0.0)),
                     Minimum   => (Floor_W + Across (It.Margin),
                                   Minimum_Px (S.Min_Height, Of_H, S) + Down (It.Margin)));
                  Kids (I).Grid_Row := Natural'Min (Kids (I).Grid_Row, Max_Grid_Row_Line);
                  Kids (I).Grid_Row_Span := Natural'Min (Kids (I).Grid_Row_Span, Max_Grid_Row_Line);
                  --  The rows past its first an item spans are charged to
                  --  the grid's budget; past it, the item spans one.
                  if Natural'Max (1, Kids (I).Grid_Row_Span) - 1 > Max_Grid_Row_Spans - Row_Spans then
                     Kids (I).Grid_Row_Span := 1;
                  end if;
                  Row_Spans := Row_Spans + (Natural'Max (1, Kids (I).Grid_Row_Span) - 1);
               end;
            end loop;

            Compute_Grid_Layout (Ctx, Kids, Cols);
         end;
      end Size_Grid;

      --  Measured, each column holds its own content; flexible
      --  columns then grow to one shared fraction, as wide as the
      --  widest of them needs per fr, which is what they get when
      --  the container is laid out at the width reported here.
      procedure Measure_Grid_Extent (G : Grid_State) with No_Inline is
         Ctx      : Grid_Layout_Context renames G.Ctx;
         Cols     : Layout_Util.Pixel_Array renames G.Cols.all;
         Listed   : constant Boolean := Ctx.Column_Tracks.Count = Cols'Length;
         Fraction : Pixel_Type := 0.0;
         Wide     : Pixel_Type :=
           Ctx.Column_Gap * Pixel_Type (Cols'Length - 1);

         function Fr (C : Positive) return Pixel_Type is
           (if not Listed then 1.0
            elsif Ctx.Column_Tracks.Tracks (C).Kind = Track_Fr
            then Pixel_Type (Ctx.Column_Tracks.Tracks (C).Value)
            else 0.0);
      begin
         for C in Cols'Range loop
            if Fr (C) > 0.0 then
               Fraction := Pixel_Type'Max (Fraction, Cols (C) / Fr (C));
            end if;
         end loop;
         for C in Cols'Range loop
            Wide := Wide
              + (if Fr (C) > 0.0
                 then Pixel_Type'Max (Cols (C), Fraction * Fr (C))
                 else Cols (C));
         end loop;
         Flow.Extent :=
           Pixel_Type'Max (Flow.Extent, G.Left + Wide + Flow.Right_Inset);
      end Measure_Grid_Extent;

      --  Item I's border-box width in its cell.
      procedure Size_Grid_Box (G : in out Grid_State; It : Item_Measure; I : Positive)
      with No_Inline
      is
         S    : Resolved_Style renames It.Style;
         Cell : constant Pixel_Type := G.Kids_H.Data (I).Computed_Width;
      begin
         G.Box_W_H.Data (I) := Pixel_Type'Max
           (Minimum_Px (S.Min_Width, Cell, S),
            Pixel_Type'Min
              (Declared_Px (S.Max_Width, Cell, S),
               (if Declared_Px (S.Width, Cell, S) /= Pixel_Type'Last
                then Declared_Px (S.Width, Cell, S)
                else Pixel_Type'Max (0.0, Cell - Across (It.Margin)))));
      end Size_Grid_Box;

      --  The rows from the heights its items need, and each item's box.
      procedure Place_Grid_Boxes (G : in out Grid_State; Items : Item_Measure_Array)
      with No_Inline
      is
         Kids  : Grid_Child_Info_Array renames G.Kids_H.Data.all;
         Box_W : Layout_Util.Pixel_Array renames G.Box_W_H.Data.all;
         Boxes : Rectangle_Array renames G.Boxes_H.Data.all;
         Of_H  : constant Pixel_Type := G.Of_H;
      begin
         Compute_Grid_Layout (G.Ctx, Kids);

         declare
            Cells : constant Rectangle_Array := Grid_To_Rectangles (Kids);
         begin
            for I in 1 .. G.Count loop
               declare
                  It : Item_Measure renames Items (I);
                  S  : Resolved_Style renames It.Style;
                  M  : Edge_Pixels renames It.Margin;
               begin
                  Boxes (I) :=
                    --  At its cell's start: the right in rtl.
                    (X      =>
                       (if G.Ctx.Inline_Direction = Dir_RTL
                        then Cells (I).X + Cells (I).Width - M.Right - Box_W (I)
                        else Cells (I).X + M.Left),
                     Y      => Cells (I).Y + M.Top,
                     Width  => Box_W (I),
                     Height =>
                       (if It.Decl_H /= Pixel_Type'Last then It.Decl_H
                        else Pixel_Type'Max
                               (Minimum_Px (S.Min_Height, Of_H, S),
                                Pixel_Type'Min
                                  (Declared_Px (S.Max_Height, Of_H, S),
                                   Pixel_Type'Max (0.0, Cells (I).Height - Down (M))))));
                  G.Bottom_Edge := Pixel_Type'Max
                    (G.Bottom_Edge, Cells (I).Y + Cells (I).Height);
               end;
            end loop;
         end;
      end Place_Grid_Boxes;

      --  Lay out Parent's children as grid items, as Layout_Flex_Container
      --  does for flex items. What the grid keeps while its items are
      --  laid out is on the heap.
      procedure Layout_Grid_Container
        (Parent  : Node;
         Style   : Resolved_Style;
         Link    : String)
      is
         Left    : constant Pixel_Type := Block_Left;
         Avail   : constant Pixel_Type := Block_Width;
         Pct_Base : constant Pixel_Type :=
           (if Flow.Sizing = Normal_Sizing then Avail else 0.0);
         Sources : constant Item_Source_Vectors.Vector :=
           Item_Sources (Parent, Style);
         Count   : constant Natural := Natural (Sources.Length);

         Fixed_H : constant Pixel_Type := Fixed_Content_Height;
         Of_H : constant Pixel_Type :=
           (if Fixed_H = Pixel_Type'Last then 0.0 else Fixed_H);
         Top     : Pixel_Type;
         G       : Grid_State_Access;
      begin
         Enqueue_Sourced_Absolutes (Parent, Style, Link);
         Flush_Pending_Margin;
         Place_Markers_At_Top;
         Top := Y;

         if Count = 0 then
            Y := Top + Of_H;
            return;
         end if;

         declare
            Items : constant Item_Measure_Array :=
              Measure_Items (Parent, Style, Sources, Pct_Base, Of_H);
         begin
            G := new Grid_State (Count);
            G.Left := Left;
            G.Avail := Avail;
            G.Pct_Base := Pct_Base;
            G.Of_H := Of_H;
            G.Top := Top;
            Size_Grid (G.all, Items, Style);

            if Flow.Sizing /= Normal_Sizing then
               Measure_Grid_Extent (G.all);
               Y := Top + Of_H;
               Release (G);
               return;
            end if;

            --  Rows grow to what each item needs at its column's width.
            for I in 1 .. Count loop
               Size_Grid_Box (G.all, Items (I), I);
               if Items (I).Decl_H = Pixel_Type'Last then
                  Know_Item (Sources.Element (I), Items (I).Style);
                  G.Kids_H.Data (I).Pref_Height :=
                    Height_At (Parent, Sources.Element (I), Style, Items (I).Flow_Margin,
                               Pct_Base, G.Box_W_H.Data (I))
                    + Down (Items (I).Margin);
                  Item_Style_For := 0;
               end if;
            end loop;

            Place_Grid_Boxes (G.all, Items);
            Place_Items (Parent, Style, Link, Sources, Items, G.Boxes_H.Data.all, Pct_Base);

            Y := (if Fixed_H /= Pixel_Type'Last then Top + Fixed_H else G.Bottom_Edge);
            Release (G);
         end;

         X := Line_Start;
         Pending_Space := False;
         Set_Pending (0.0);
      exception
         when others =>
            Release (G);
            raise;
      end Layout_Grid_Container;

      --  A table's cellspacing, captions, and rows in document order, in
      --  or out of a group; then its cells on the grid, each taking the
      --  first column its row has free and holding the rows and columns
      --  it spans; then the sizes it is laid out by.
      procedure Collect_Table
        (T      : in out Table_State;
         Parent : Node;
         Style  : Resolved_Style)
      with No_Inline
      is
         --  The grid within the Max_Table_* limits.
         Max_Span       : constant := Max_Table_Span;
         Max_Columns    : constant := Max_Table_Columns;
         Max_Grid_Cells : constant := Max_Table_Cells;

         Rows     : Row_Lists.Capped_Vector renames T.Rows;
         Cells    : Table_Cell_Vectors.Vector renames T.Cells;
         Captions : Node_Index_Vectors.Vector renames T.Captions;

         function Span_Attribute (Element : Positive; Name : String) return Integer is
            Found : Boolean;
            Text  : constant String :=
              Find_Attribute (To_String (Self.Nodes (Element).Attrs.Raw_Attrs), Name, Found);
            V     : Integer := 1;
         begin
            if not Found or else not Parse_Integer (Trimmed (Text), V) then
               return 1;
            end if;
            return Integer'Max (0, Integer'Min (V, Max_Span));
         end Span_Attribute;

         procedure Add_Row (Element : Positive; Group_Style : Resolved_Style) is
            S : constant Resolved_Style := Element_Style (Element, Group_Style);
         begin
            if S.Display /= Display_None then
               if not Rows.Append (Row_Record'(Element => Element, Style => S)) then
                  null;  --  Past Max_Table_Rows: not laid out.
               end if;
            end if;
         end Add_Row;

         procedure Add_Rows (Group : Node; Group_Style : Resolved_Style) is
         begin
            for Idx of Group.Children loop
               if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
                 and then To_String (Self.Nodes (Idx).Tag_Name) = "tr"
               then
                  Add_Row (Idx, Group_Style);
               end if;
            end loop;
         end Add_Rows;
      begin
         declare
            V : Integer;
            Found : Boolean;
            Text : constant String :=
              Find_Attribute
                (To_String (Parent.Attrs.Raw_Attrs), "cellspacing", Found);
         begin
            if Found and then Parse_Integer (Trimmed (Text), V) and then V > 0 then
               T.Spacing := Pixel_Type (V) * Pixel_Type'Max (0.01, Self.Content_Scale);
            end if;
         end;

         --  Captions, and rows in document order, in or out of a group.
         for Idx of Parent.Children loop
            if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node then
               declare
                  Tag : constant String := To_String (Self.Nodes (Idx).Tag_Name);
               begin
                  if Tag = "caption" then
                     if Element_Style (Idx, Style).Display /= Display_None then
                        Captions.Append (Idx);
                     end if;
                  elsif Tag = "tr" then
                     Add_Row (Idx, Style);
                  elsif Tag = "thead" or else Tag = "tbody" or else Tag = "tfoot" then
                     declare
                        G : constant Resolved_Style := Element_Style (Idx, Style);
                     begin
                        if G.Display /= Display_None then
                           Add_Rows (Self.Nodes.Element (Idx), G);
                        end if;
                     end;
                  end if;
               end;
            end if;
         end loop;

         --  Cells on the grid: each takes the first column its row has
         --  free, and holds the rows and columns it spans.
         declare
            Row_Count : constant Natural := Rows.Length;
            type Bool_Grid is array (Positive range <>, Positive range <>) of Boolean;
            Max_Cols  : Natural := 0;
         begin
            --  Columns can be no more than the widest row's spans.
            for R of Rows.Contents loop
               declare
                  Row_Node : constant Node := Self.Nodes (R.Element);
                  Total    : Natural := 0;
               begin
                  for Idx of Row_Node.Children loop
                     if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
                       and then To_String (Self.Nodes (Idx).Tag_Name) in "td" | "th"
                     then
                        Total := Total + Integer'Max (1, Span_Attribute (Idx, "colspan"));
                     end if;
                  end loop;
                  Max_Cols := Natural'Max (Max_Cols, Total);
               end;
            end loop;
            --  A rowspan can push a row's cells past its own count.
            Max_Cols := Natural'Min (Max_Columns, Max_Cols + Natural'Min (Max_Rowspan_Columns, Row_Count));
            Max_Cols := Natural'Min (Max_Cols, Max_Grid_Cells / Natural'Max (1, Row_Count));

            declare
               type Bool_Grid_Access is access Bool_Grid;
               procedure Free is new Ada.Unchecked_Deallocation (Bool_Grid, Bool_Grid_Access);
               Grid : Bool_Grid_Access :=
                 new Bool_Grid'(1 .. Natural'Max (1, Row_Count) =>
                                  [1 .. Natural'Max (1, Max_Cols) => False]);
               Taken : Bool_Grid renames Grid.all;

               --  Columns From .. From + Span - 1 of row Row are free.
               function Free_At (Row, From, Span : Positive) return Boolean is
                 (From + Span - 1 <= Max_Cols
                  and then (for all K in From .. From + Span - 1 => not Taken (Row, K)));
            begin
               for RI in 1 .. Row_Count loop
                  declare
                     R   : constant Row_Record := Rows (RI);
                     Row_Node : constant Node := Self.Nodes (R.Element);
                     Col : Positive := 1;
                  begin
                     for Idx of Row_Node.Children loop
                        if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
                          and then To_String (Self.Nodes (Idx).Tag_Name) in "td" | "th"
                        then
                           declare
                              S  : constant Resolved_Style := Element_Style (Idx, R.Style);
                              CS : Positive :=
                                Positive'Max (1, Span_Attribute (Idx, "colspan"));
                              RS_Attr : constant Integer := Span_Attribute (Idx, "rowspan");
                              RS : constant Positive :=
                                Positive'Min
                                  (Row_Count - RI + 1,
                                   (if RS_Attr = 0 then Row_Count - RI + 1
                                    else Positive'Max (1, RS_Attr)));
                           begin
                              while Col <= Max_Cols and then not Free_At (RI, Col, 1) loop
                                 Col := Col + 1;
                              end loop;
                              --  A span runs to the first column taken or
                              --  the last there is.
                              if Col <= Max_Cols then
                                 declare
                                    Fits : Positive := 1;
                                 begin
                                    while Fits < CS and then Free_At (RI, Col + Fits, 1) loop
                                       Fits := Fits + 1;
                                    end loop;
                                    CS := Fits;
                                 end;
                              end if;
                              if S.Display /= Display_None and then Col + CS - 1 <= Max_Cols then
                                 for RR in RI .. RI + RS - 1 loop
                                    for CC in Col .. Col + CS - 1 loop
                                       Taken (RR, CC) := True;
                                    end loop;
                                 end loop;
                                 Cells.Append
                                   (Table_Cell'
                                      (Element     => Idx,
                                       Row_Element => R.Element,
                                       Row_Style   => R.Style,
                                       Style       => S,
                                       Row         => RI,
                                       Col         => Col,
                                       Row_Span    => RS,
                                       Col_Span    => CS,
                                       others      => <>));
                                 Col := Col + CS;
                              end if;
                           end;
                        end if;
                     end loop;
                  end;
               end loop;
               Free (Grid);
            exception
               when others =>
                  Free (Grid);
                  raise;
            end;
         end;

         T.Row_Count := Rows.Length;
         for C of Cells loop
            T.Col_Count := Natural'Max (T.Col_Count, C.Col + C.Col_Span - 1);
         end loop;
         T.Sizes := new Table_Sizes
           (Cols => Natural'Max (1, T.Col_Count), Rows => Natural'Max (1, T.Row_Count));
         T.Top := Y;
      end Collect_Table;

      --  What a spanning cell needs beyond its columns, spread evenly
      --  over them.
      procedure Widen
        (Cols : in out Layout_Util.Pixel_Array; Spacing : Pixel_Type;
         C    : Table_Cell; Need : Pixel_Type)
      is
         Have : Pixel_Type := Spacing * Pixel_Type (C.Col_Span - 1);
      begin
         for K in C.Col .. C.Col + C.Col_Span - 1 loop
            Have := Have + Cols (K);
         end loop;
         if Need > Have then
            for K in C.Col .. C.Col + C.Col_Span - 1 loop
               Cols (K) := Cols (K) + (Need - Have) / Pixel_Type (C.Col_Span);
            end loop;
         end if;
      end Widen;

      --  A cell's width across its columns and the spacing between them.
      --  Where cell C's box starts: at its first column, or in rtl at
      --  its last, the leftmost it spans.
      function Cell_X (T : Table_State; C : Table_Cell) return Pixel_Type is
        (T.Sizes.Col_X.Data (if T.RTL then C.Col + C.Col_Span - 1 else C.Col));

      function Span_Width (T : Table_State; C : Table_Cell) return Pixel_Type is
         Col_W : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
         W     : Pixel_Type := T.Spacing * Pixel_Type (C.Col_Span - 1);
      begin
         for K in C.Col .. C.Col + C.Col_Span - 1 loop
            W := W + Col_W (K);
         end loop;
         return W;
      end Span_Width;

      --  A cell's declared width, once its content's widths are known:
      --  a length is a minimum too; a percentage of the table only what
      --  the column would have, which the other columns' minimums come
      --  out of.
      procedure Declare_Cell_Width (T : in out Table_State; CI : Positive) with No_Inline is
         C        : Table_Cell renames T.Cells (CI);
         Declared : Flag_Array renames T.Sizes.Declared.Data.all;
         Pct_Col  : Flag_Array renames T.Sizes.Pct_Col.Data.all;
         Decl     : constant Pixel_Type := Declared_Px (C.Style.Width, T.Pct_Base, C.Style);
      begin
         if Decl /= Pixel_Type'Last then
            if not (C.Style.Width.Kind = Fixed
                    and then Adi.CSS_Calc.Has_Percent (C.Style.Width.Size))
            then
               C.Min_W := Pixel_Type'Max (C.Min_W, Pixel_Type'Min (Decl, C.Max_W));
            end if;
            C.Max_W := Pixel_Type'Max (C.Min_W, Decl);
            if C.Col_Span = 1 then
               Declared (C.Col) := True;
               Pct_Col (C.Col) := Pct_Col (C.Col)
                 or else (C.Style.Width.Kind = Fixed
                          and then Adi.CSS_Calc.Has_Percent (C.Style.Width.Size));
            end if;
         end if;
      end Declare_Cell_Width;

      --  The columns' widths from their cells' widths: those of single
      --  cells first, then what spans add; and the table's width, as wide
      --  as the box when laid out for real, else as its content allows
      --  within it.
      procedure Share_Columns (T : in out Table_State) with No_Inline is
         Col_Count : constant Natural := T.Col_Count;
         Spacing   : constant Pixel_Type := T.Spacing;
         Col_Min   : Layout_Util.Pixel_Array renames T.Sizes.Col_Min.Data.all;
         Col_Max   : Layout_Util.Pixel_Array renames T.Sizes.Col_Max.Data.all;
         Col_W     : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
         Declared  : Flag_Array renames T.Sizes.Declared.Data.all;
         Pct_Col   : Flag_Array renames T.Sizes.Pct_Col.Data.all;
         Sum_Min, Sum_Max : Pixel_Type := 0.0;
      begin
         for Pass in 1 .. 2 loop
            for C of T.Cells loop
               if (Pass = 1) = (C.Col_Span = 1) then
                  Widen (Col_Min, Spacing, C, C.Min_W);
                  Widen (Col_Max, Spacing, C, C.Max_W);
               end if;
            end loop;
         end loop;

         for K in 1 .. Col_Count loop
            Col_Max (K) := Pixel_Type'Max (Col_Max (K), Col_Min (K));
            Sum_Min := Sum_Min + Col_Min (K);
            Sum_Max := Sum_Max + Col_Max (K);
         end loop;

         declare
            Gaps  : constant Pixel_Type := Spacing * Pixel_Type (Col_Count + 1);
            Space : Pixel_Type;
         begin
            T.Used_W :=
              (if T.Measuring
               then Pixel_Type'Max (Sum_Min + Gaps, Pixel_Type'Min (T.Avail, Sum_Max + Gaps))
               else Pixel_Type'Max (Sum_Min + Gaps, T.Avail));
            Space := T.Used_W - Gaps;
            declare
               --  What the columns that take the room left over want.
               All_Declared : constant Boolean :=
                 (for all K in 1 .. Col_Count => Declared (K));
               Grow_Max : Pixel_Type := 0.0;
               Grow_N   : Natural := 0;
            begin
               for K in 1 .. Col_Count loop
                  if All_Declared or else not Declared (K) then
                     Grow_Max := Grow_Max + Col_Max (K);
                     Grow_N := Grow_N + 1;
                  end if;
               end loop;
               if Space >= Sum_Max then
                  for K in 1 .. Col_Count loop
                     Col_W (K) :=
                       (if not All_Declared and then Declared (K) then Col_Max (K)
                        elsif Grow_Max > 0.0
                        then Col_Max (K) + (Space - Sum_Max) * Col_Max (K) / Grow_Max
                        else Col_Max (K) + (Space - Sum_Max) / Pixel_Type (Grow_N));
                  end loop;
               else
                  --  Each column from its minimum toward what it
                  --  wants, as far as the room goes: those of a
                  --  declared length first, then those of a
                  --  percentage, then the rest, each group sharing
                  --  by what it still wants.
                  declare
                     Left_Over : Pixel_Type := Space - Sum_Min;

                     function In_Phase (K : Positive; Phase : Positive) return Boolean is
                       (case Phase is
                           when 1      => Declared (K) and then not Pct_Col (K),
                           when 2      => Pct_Col (K),
                           when others => not Declared (K));
                  begin
                     for K in 1 .. Col_Count loop
                        Col_W (K) := Col_Min (K);
                     end loop;
                     for Phase in 1 .. 3 loop
                        declare
                           Want : Pixel_Type := 0.0;
                        begin
                           for K in 1 .. Col_Count loop
                              if In_Phase (K, Phase) then
                                 Want := Want + (Col_Max (K) - Col_W (K));
                              end if;
                           end loop;
                           if Want > 0.0 and then Left_Over > 0.0 then
                              declare
                                 Share : constant Pixel_Type :=
                                   Pixel_Type'Min (1.0, Left_Over / Want);
                              begin
                                 for K in 1 .. Col_Count loop
                                    if In_Phase (K, Phase) then
                                       Col_W (K) := Col_W (K) + (Col_Max (K) - Col_W (K)) * Share;
                                    end if;
                                 end loop;
                                 Left_Over := Left_Over - Pixel_Type'Min (Left_Over, Want);
                              end;
                           end if;
                        end;
                     end loop;
                  end;
               end if;
            end;
         end;
      end Share_Columns;

      --  The rows' declared heights, and where the columns start.
      procedure Start_Rows (T : in out Table_State) with No_Inline is
         Col_W : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
         Col_X : Layout_Util.Pixel_Array renames T.Sizes.Col_X.Data.all;
         Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
      begin
         if T.RTL and then T.Col_Count > 0 then
            Col_X (1) := T.Left + T.Used_W - T.Spacing - Col_W (1);
            for K in 2 .. T.Col_Count loop
               Col_X (K) := Col_X (K - 1) - T.Spacing - Col_W (K);
            end loop;
         else
            Col_X (1) := T.Left + T.Spacing;
            for K in 2 .. T.Col_Count loop
               Col_X (K) := Col_X (K - 1) + Col_W (K - 1) + T.Spacing;
            end loop;
         end if;

         --  Rows as tall as their cells, a declared row height at
         --  least; a spanning cell grows its last row.
         for RI in 1 .. T.Row_Count loop
            declare
               D : constant Pixel_Type :=
                 Declared_Px (T.Rows (RI).Style.Height, 0.0, T.Rows (RI).Style);
            begin
               if D /= Pixel_Type'Last then
                  Row_H (RI) := D;
               end if;
            end;
         end loop;
      end Start_Rows;

      --  A cell's rows grown to what it needs, its content's height or a
      --  declared height.
      procedure Fit_Cell_Rows (T : in out Table_State; CI : Positive) with No_Inline is
         C    : Table_Cell renames T.Cells (CI);
         Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
         Decl : constant Pixel_Type := Declared_Px (C.Style.Height, 0.0, C.Style);
         Have : Pixel_Type := T.Spacing * Pixel_Type (C.Row_Span - 1);
         Last : constant Positive := C.Row + C.Row_Span - 1;
      begin
         for RR in C.Row .. Last loop
            Have := Have + Row_H (RR);
         end loop;
         declare
            Need : constant Pixel_Type :=
              Pixel_Type'Max
                (C.Content_H, (if Decl = Pixel_Type'Last then 0.0 else Decl));
         begin
            if Need > Have then
               Row_H (Last) := Row_H (Last) + Need - Have;
            end if;
         end;
      end Fit_Cell_Rows;

      --  Where the rows start, and the backgrounds of those that draw
      --  one, beneath their cells.
      procedure Place_Rows (T : in out Table_State) with No_Inline is
         Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
         Row_Y : Layout_Util.Pixel_Array renames T.Sizes.Row_Y.Data.all;
      begin
         Row_Y (1) := T.Top + T.Spacing;
         for RI in 2 .. T.Row_Count loop
            Row_Y (RI) := Row_Y (RI - 1) + Row_H (RI - 1) + T.Spacing;
         end loop;

         for RI in 1 .. T.Row_Count loop
            declare
               S : constant Resolved_Style := T.Rows (RI).Style;
            begin
               if S.Background_Color /= Default_Background
                 or else S.Background_Image /= Default_Background_Image
               then
                  declare
                     It : Item :=
                       Make_Panel
                         (Any_Part,
                          (T.Left + T.Spacing, Row_Y (RI),
                           Pixel_Type'Max (0.0, T.Used_W - 2.0 * T.Spacing), Row_H (RI)),
                          0);
                  begin
                     It.Has_Style_Override := True;
                     It.Style_Override := Intern (Panel_Style (S, Zero_Edges));
                     Result.Items.Append (It);
                  end;
               end if;
            end;
         end loop;
      end Place_Rows;

      --  A cell laid out: its own panel, the first thing it added, fills
      --  its rows; what it holds moves down by its vertical-align.
      procedure Stretch_Cell
        (T         : Table_State;
         C         : Table_Cell;
         Mark      : Natural;
         Link_Mark : Natural)
      with No_Inline
      is
         Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
         Row_Y : Layout_Util.Pixel_Array renames T.Sizes.Row_Y.Data.all;
         Last : constant Positive := C.Row + C.Row_Span - 1;
         H    : constant Pixel_Type :=
           Row_Y (Last) + Row_H (Last) - Row_Y (C.Row);
         W    : constant Pixel_Type := Span_Width (T, C);
         Off  : constant Pixel_Type :=
           (case C.Style.Vertical_Align is
               when VA_Middle => (H - C.Content_H) / 2.0,
               when VA_Bottom | VA_Text_Bottom => H - C.Content_H,
               when others => 0.0);
         Down : constant Pixel_Type := Pixel_Type'Max (0.0, Off);
      begin
         if Natural (Result.Items.Length) > Mark then
            Result.Items.Reference (Mark + 1).Geometry :=
              (Cell_X (T, C), Row_Y (C.Row), W, H);
            for K in Mark + 2 .. Natural (Result.Items.Length) loop
               Result.Items.Reference (K).Geometry.Y :=
                 Result.Items (K).Geometry.Y + Down;
            end loop;
            for K in Link_Mark + 1 .. Natural (Result.Links.Length) loop
               Result.Links.Reference (K).Geometry.Y :=
                 Result.Links (K).Geometry.Y + Down;
            end loop;
         end if;
      end Stretch_Cell;

      --  The source of item an element is.
      function Element_Source (Element : Positive) return Item_Source is
        ((Element => Element, First => 1, Last => 1, others => <>));

      --  The margins of a caption, of style S, in a table Used_W wide.
      function Caption_Margins (Idx : Positive; Style : Resolved_Style; Used_W : Pixel_Type)
        return Edge_Pixels
      with No_Inline
      is
         S : constant Resolved_Style := Element_Style (Idx, Style);
      begin
         return Resolve_Margin_Edges (S.Margin, S, Used_W);
      end Caption_Margins;

      --  What each cell needs across.
      procedure Measure_Table_Cells (T : in out Table_State; Parent : Node) with No_Inline is
      begin
         for CI in 1 .. Natural (T.Cells.Length) loop
            Content_Widths
              (Parent, Element_Source (T.Cells (CI).Element), T.Cells (CI).Row_Style,
               Zero_Edges, T.Pct_Base, T.Cells (CI).Min_W, T.Cells (CI).Max_W);
            Declare_Cell_Width (T, CI);
         end loop;
      end Measure_Table_Cells;

      --  The captions: none narrower than its content can be; then each
      --  above the rows, with its margins.
      procedure Lay_Out_Captions
        (T : in out Table_State; Parent : Node; Style : Resolved_Style; Link : String)
      with No_Inline
      is
      begin
         for Idx of T.Captions loop
            declare
               Min_C, Max_C : Pixel_Type;
            begin
               Content_Widths
                 (Parent, Element_Source (Idx), Style, Zero_Edges,
                  T.Pct_Base, Min_C, Max_C);
               T.Used_W := Pixel_Type'Max (T.Used_W, Min_C);
            end;
         end loop;

         Flow.Extent := Pixel_Type'Max (Flow.Extent, T.Left + T.Used_W + Flow.Right_Inset);

         for Idx of T.Captions loop
            declare
               M : constant Edge_Pixels := Caption_Margins (Idx, Style, T.Used_W);
               Bottom, Extent : Pixel_Type;
            begin
               Lay_Out_Item
                 (Parent, Element_Source (Idx), Style, Link,
                  (T.Left + M.Left, T.Top + M.Top,
                   Pixel_Type'Max (0.0, T.Used_W - M.Left - M.Right), 0.0),
                  M, T.Pct_Base, Flow.Sizing, Bottom, Extent);
               T.Top := Bottom + M.Bottom;
            end;
         end loop;
      end Lay_Out_Captions;

      --  Rows as tall as their cells: single-row cells first, then those
      --  spanning rows, measured at the widths now known.
      procedure Fit_Table_Rows (T : in out Table_State; Parent : Node) with No_Inline is
      begin
         for Pass in 1 .. 2 loop
            for CI in 1 .. Natural (T.Cells.Length) loop
               if (Pass = 1) = (T.Cells (CI).Row_Span = 1) then
                  if Pass = 1 then
                     T.Cells (CI).Content_H :=
                       Height_At (Parent, Element_Source (T.Cells (CI).Element),
                                  T.Cells (CI).Row_Style, Zero_Edges, T.Pct_Base,
                                  Span_Width (T, T.Cells (CI)));
                  end if;
                  Fit_Cell_Rows (T, CI);
               end if;
            end loop;
            if Pass = 1 then
               for CI in 1 .. Natural (T.Cells.Length) loop
                  if T.Cells (CI).Row_Span > 1 then
                     T.Cells (CI).Content_H :=
                       Height_At (Parent, Element_Source (T.Cells (CI).Element),
                                  T.Cells (CI).Row_Style, Zero_Edges, T.Pct_Base,
                                  Span_Width (T, T.Cells (CI)));
                  end if;
               end loop;
            end if;
         end loop;
      end Fit_Table_Rows;

      --  Cells, stretched to their rows, their content where their
      --  vertical-align puts it.
      procedure Lay_Out_Table_Cells (T : in out Table_State; Parent : Node; Link : String)
      with No_Inline
      is
      begin
         for CI in 1 .. Natural (T.Cells.Length) loop
            declare
               Mark      : constant Natural := Natural (Result.Items.Length);
               Link_Mark : constant Natural := Natural (Result.Links.Length);
               Bottom, Extent : Pixel_Type;
            begin
               Lay_Out_Item
                 (Parent, Element_Source (T.Cells (CI).Element),
                  T.Cells (CI).Row_Style, Link,
                  (Cell_X (T, T.Cells (CI)), T.Sizes.Row_Y.Data (T.Cells (CI).Row),
                   Span_Width (T, T.Cells (CI)), 0.0),
                  Zero_Edges, T.Pct_Base, Normal_Sizing, Bottom, Extent);
               Stretch_Cell (T, T.Cells (CI), Mark, Link_Mark);
            end;
         end loop;
      end Lay_Out_Table_Cells;

      --  Lay out a table's captions and rows in the content box its block
      --  left open, as Layout_Grid_Container does for grid items. Cells
      --  sit on a grid by colspan and rowspan; columns share the width by
      --  their cells' min- and max-content widths; rows are as tall as
      --  their tallest cell, and every cell stretches to its rows, its
      --  content placed by its vertical-align. cellspacing spaces cells.
      --  What the table holds is on the heap; a cell, an element item,
      --  is measured and laid out with the table as its parent, which an
      --  element item's layout does not read.
      procedure Layout_Table_Container
        (Parent : Node;
         Style  : Resolved_Style;
         Link   : String)
      is
         T : Table_State_Access := new Table_State;
      begin
         T.Left := Block_Left;
         T.Avail := Block_Width;
         T.RTL := Style.Direction = Dir_RTL;
         T.Measuring := Flow.Sizing /= Normal_Sizing;
         T.Pct_Base := (if T.Measuring then 0.0 else T.Avail);

         Enqueue_Absolute_Children (Parent, Style, Link);
         Flush_Pending_Margin;
         Place_Markers_At_Top;

         Collect_Table (T.all, Parent, Style);
         Measure_Table_Cells (T.all, Parent);
         Share_Columns (T.all);
         Lay_Out_Captions (T.all, Parent, Style, Link);

         if T.Measuring then
            Y := T.Top;
         else
            Start_Rows (T.all);
            Fit_Table_Rows (T.all, Parent);
            Place_Rows (T.all);
            Lay_Out_Table_Cells (T.all, Parent, Link);
            Y := (if T.Row_Count > 0
                  then T.Sizes.Row_Y.Data (T.Row_Count) + T.Sizes.Row_H.Data (T.Row_Count) + T.Spacing
                  else T.Top);
         end if;

         X := Line_Start;
         Pending_Space := False;
         Set_Pending (0.0);
         Release (T);
      exception
         when others =>
            Release (T);
            raise;
      end Layout_Table_Container;

      --  An inline element's start: its start edges, and its box opened
      --  when it draws one.
      --  Toggle: the element is a shown summary, whose box answers clicks.
      procedure Open_Inline
        (Style       : Resolved_Style;
         Outer_Style : Resolved_Style;
         Link        : String;
         Outer_Link  : String;
         Ends        : out Inline_Ends;
         Toggle      : Natural := 0)
      with No_Inline
      is
         Of_W    : constant Pixel_Type := Block_Width;
         Margin  : constant Edge_Pixels := Resolve_Margin_Edges (Style.Margin, Style, Of_W);
         Border  : constant Edge_Pixels := Border_Edges (Style);
         Padding : constant Edge_Pixels := Resolve_Box_Edges (Style.Padding, Style, Of_W);
         Drawn   : constant Boolean :=
           Style.Background_Color /= Default_Background
           or else Style.Background_Image /= Default_Background_Image
           or else Border /= Zero_Edges;
         Offsets : constant Boolean :=
           Margin.Left /= 0.0 or else Margin.Right /= 0.0
           or else Border.Left > 0.0 or else Border.Right > 0.0
           or else Padding.Left > 0.0 or else Padding.Right > 0.0;
         Linked  : constant Boolean :=
           Link'Length > 0 and then (Border /= Zero_Edges or else Padding /= Zero_Edges);
         --  On reordered lines its side edges move with its content, so it
         --  is a box whenever it has any.
         Boxed   : constant Boolean :=
           Drawn or else Toggle /= 0 or else Linked
           or else (Flow.Bidi_Block and then Offsets);
         Font_Line    : constant Line_Metrics := Line_Of (Style);
         Font_Ascent  : Pixel_Type renames Font_Line.Ascent;
         Font_Descent : Pixel_Type renames Font_Line.Descent;
         --  Its box is off the baseline as its text is.
         Box_Shift    : constant Pixel_Type :=
           Baseline_Shift (Style, Font_Ascent, Font_Descent);
         Box_Ascent   : constant Pixel_Type := Font_Ascent - Box_Shift;
         Box_Descent  : constant Pixel_Type := Font_Descent + Box_Shift;
         --  The line is laid out from its start and mirrored when rtl, so
         --  the start edges are the right ones there: once mirrored they
         --  sit at the right, as physical edges do.
         RTL           : constant Boolean := Current_Line_RTL;
         Margin_Start  : constant Pixel_Type := (if RTL then Margin.Right else Margin.Left);
         Border_Start  : constant Pixel_Type := (if RTL then Border.Right else Border.Left);
         Padding_Start : constant Pixel_Type := (if RTL then Padding.Right else Padding.Left);
      begin
         Ends := (Boxed       => Boxed,
                  Margin_End  => (if RTL then Margin.Left else Margin.Right),
                  Border_End  => (if RTL then Border.Left else Border.Right),
                  Padding_End => (if RTL then Padding.Left else Padding.Right));
         if Drawn or else Offsets then
            --  A space before the element is outside its box.
            if Pending_Space and then Has_Line_Content then
               Add_Text_Run (" ", Outer_Link, Outer_Style);
               Pending_Space := False;
               Flow.Ends_In_Space := True;
            end if;
            X := X + Margin_Start;
         end if;

         if Boxed then
            Flow.Open_Boxes.Append
              (Inline_Box'
                 (Style   => Style,
                  Drawn   => Drawn,
                  Href    =>
                    (if Drawn or else Toggle /= 0 or else Linked
                     then To_Unbounded_String (Link) else Null_Unbounded_String),
                  Node    => (if Toggle /= 0 and then Link'Length = 0 then Toggle else Link_Node),
                  Toggles => Toggle /= 0 and then Link'Length = 0,
                  Border  => Border,
                  Padding => Padding,
                  Ascent  => Box_Ascent,
                  Descent => Box_Descent,
                  Frag_X  => X,
                  First   => True,
                  Slot    => 0,
                  Lead    => Margin_Start,
                  Edge    => Border_Start + Padding_Start,
                  Shift   => Open_Shift,
                  Align   => Style.Vertical_Align,
                  Margin  => Margin,
                  Parent_RTL => Outer_Style.Direction = Dir_RTL,
                  others  => <>));
            Reserve_Box_Slots;
         end if;
         X := X + Border_Start + Padding_Start;
      end Open_Inline;

      procedure Close_Inline (Ends : Inline_Ends) with No_Inline is
         Boxed : Boolean renames Ends.Boxed;
      begin
         --  Its end edges start a fragment of their own on a line its
         --  content has not reached, after a block inside it.
         if Boxed and then Flow.Open_Boxes.Last_Element.Frag_X < 0.0
           and then Ends.Padding_End + Ends.Border_End > 0.0
         then
            Reserve_Box_Slots;
            Note_Run (X);
         end if;
         X := X + Ends.Padding_End + Ends.Border_End;
         if Boxed then
            declare
               B : constant Inline_Box := Flow.Open_Boxes.Last_Element;
            begin
               --  On a reordered line its end edges are on this line.
               if Flow.Bidi_Block and then B.Frag_X >= 0.0
                 and then (not (not B.Has_Content and then B.Frag_X = X)
                           or else B.Margin.Left /= 0.0 or else B.Margin.Right /= 0.0)
               then
                  Join_Line (Natural (Flow.Open_Boxes.Length));
                  Flow.Line_Boxes.Reference (Flow.Open_Boxes.Last_Element.Line_Box).Has_End := True;
                  --  Empty on this line, it may stand apart from the rest
                  --  of the boxes around it: each keeps an item more.
                  if B.Slot_Level < 0 then
                     for I in 1 .. Natural (Flow.Open_Boxes.Length) - 1 loop
                        declare
                           Outer : constant Inline_Box := Flow.Open_Boxes (I);
                        begin
                           if Outer.Drawn and then Outer.Line_Box /= 0
                             and then Natural (Flow.Line_Slots.Length) < Max_Bidi_Line_Slots
                           then
                              Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
                              Flow.Line_Slots.Append
                                (Line_Slot'(Owner => Outer.Line_Box,
                                            Slot  => Natural (Result.Items.Last_Index)));
                           end if;
                        end;
                     end loop;
                  end if;
               end if;
               Flow.Open_Boxes.Delete_Last;
               --  An empty element without edges has nothing to draw: its
               --  item, the last one kept, goes.
               if not B.Has_Content and then B.Frag_X = X then
                  if B.Slot > 0 and then B.Slot = Natural (Result.Items.Last_Index) then
                     Drop_Last_Item;
                  end if;
               elsif B.Frag_X >= 0.0 then
                  Flow.Line_Fragments.Append
                    (Box_Fragment'(Box => B, Slot => B.Slot, X1 => B.Frag_X, X2 => X,
                                   Has_Left => B.First, Has_Right => True));
               end if;
            end;
         end if;
         X := X + Ends.Margin_End;
      end Close_Inline;

      --  An inline element's content. Its horizontal margin, border and
      --  padding take room on the line at its start and end; a background
      --  or border draws a box around each line's fragment of it.
      --  Toggle: as for Open_Inline.
      --  On a reordered line, the isolate initiator Element opens with,
      --  or the PDI it closes with, as a Line_Mark; if it isolates.
      procedure Mark_Isolate (Element : Natural; Closing : Boolean) with No_Inline is
         At_Index : Natural := 0;
      begin
         if Flow.Bidi_Block and then Element /= 0
           and then Element <= Natural (Bidi_Nodes.Length)
           and then Bidi_Nodes (Element).Close_At /= 0
         then
            At_Index := (if Closing then Bidi_Nodes (Element).Close_At
                         else Bidi_Nodes (Element).First);
         end if;
         if At_Index /= 0 and then At_Index <= Natural (Bidi_Store.Length) then
            Flow.Line_Marks.Append
              (Line_Mark'(Run_Pos => Natural (Line_Runs.Length),
                          Seq     => Flow.Line_Seq,
                          Level   => Bidi_Level (Bidi_Store (At_Index) mod Bidi_RTL_Para)));
            Flow.Line_Seq := Flow.Line_Seq + 1;
            --  A mark between two runs of one level can part them: the
            --  boxes around it keep an item more for what comes next.
            for B of Flow.Open_Boxes loop
               B.Slot_Level := Integer'First;
            end loop;
         end if;
      end Mark_Isolate;

      --  Element: Parent's index, for Mark_Isolate.
      procedure Layout_Inline_Element
        (Parent       : Node;
         Style        : Resolved_Style;
         Outer_Style  : Resolved_Style;
         Link         : String;
         Outer_Link   : String;
         Toggle       : Natural := 0;
         Element      : Natural := 0)
      is
         Ends : Inline_Ends;
      begin
         Open_Inline (Style, Outer_Style, Link, Outer_Link, Ends, Toggle);
         Mark_Isolate (Element, Closing => False);
         for K in 1 .. Natural (Parent.Children.Length) loop
            if Parent.Children.Element (K) > 0 then
               Layout_Node (Parent.Children.Element (K), Style, Link);
            end if;
         end loop;
         Mark_Isolate (Element, Closing => True);
         Close_Inline (Ends);
      end Layout_Inline_Element;

      --  A text node or a line break.
      procedure Lay_Out_Leaf
        (Node_Index   : Positive;
         Parent_Style : Resolved_Style;
         Active_Link  : String)
      with No_Inline
      is
         --  What With_Generated would answer: a leaf has nothing generated.
         Kind : constant Node_Kind := Self.Nodes (Node_Index).Kind;
      begin
         case Kind is
            when Text_Node =>
               declare
                  Text : constant String := To_String (Self.Nodes (Node_Index).Text);
               begin
                  Bidi_Source := Node_Index;
                  Process_Text_Node (Text, Active_Link, Parent_Style);
                  Bidi_Source := 0;
               exception
                  when others =>
                     Bidi_Source := 0;
                     raise;
               end;
            when Break_Node =>
               Forced_Break;
            when Element_Node =>
               null;
         end case;
      end Lay_Out_Leaf;

      --  A block's start, up to its width: the line before it closed, its
      --  edges and its height limits.
      procedure Open_Block
        (E          : in out Element_State;
         Node_Index : Positive;
         As_Item    : Boolean)
      with No_Inline
      is
         N                 : Node renames E.N;
         Tag               : constant String := To_String (N.Tag_Name);
         Style             : Resolved_Style renames E.Style;
         Outer_Boxes       : Inline_Box_Vectors.Vector renames E.Outer_Boxes;
         Margin_Edges      : Edge_Pixels renames E.Margin_Edges;
         Padding_Edges     : Edge_Pixels renames E.Padding_Edges;
         Border_Px         : Edge_Pixels renames E.Border_Px;
         Inset_Edges       : Edge_Pixels renames E.Inset_Edges;
         Local_Container_W : Pixel_Type renames E.Local_Container_W;
         Outer_Left        : Pixel_Type renames E.Outer_Left;
         Outer_Right       : Pixel_Type renames E.Outer_Right;
         Decl_Box_H        : Pixel_Type renames E.Decl_Box_H;
         Min_Box_H         : Pixel_Type renames E.Min_Box_H;
         Max_Box_H         : Pixel_Type renames E.Max_Box_H;
      begin
         if Has_Line_Content or else Pending_Space then
            New_Line;
         end if;

         --  vertical-align is not inherited in CSS: a
         --  block's content starts on the baseline.
         Style.Vertical_Align := VA_Baseline;

         Outer_Boxes := Flow.Open_Boxes;
         Flow.Open_Boxes.Clear;
         --  Boxes still empty here have kept items, the
         --  last ones, that nothing will fill.
         for K in reverse 1 .. Natural (Outer_Boxes.Length) loop
            if Outer_Boxes (K).Slot > 0
              and then Outer_Boxes (K).Slot = Natural (Result.Items.Last_Index)
            then
               Drop_Last_Item;
            end if;
         end loop;
         for B of Outer_Boxes loop
            if B.Frag_X >= 0.0 then
               B.First := False;
            end if;
            B.Frag_X := -1.0;
            B.Slot := 0;
            B.Line_Box := 0;
            B.Slot_Level := -1;
         end loop;
         Flow.Line_Boxes.Clear;
         Flow.Line_Slots.Clear;
         Flow.Line_Marks.Clear;

         if Tag = "ul" or else Tag = "ol" then
            declare
               Start : Integer := 1;
            begin
               if Tag = "ol"
                 and then not Parse_Integer
                                (To_String (N.Attrs.Start_Attr), Start)
               then
                  Start := 1;
               end if;
               List_Stack.Append
                 (New_Item =>
                    List_Context'
                      (Node_Index  => Node_Index,
                       Ordered     => Tag = "ol",
                       Next_Number => Start));
            end;
            E.List_Context_Pushed := True;
         end if;

         --  A table cell has no margins.
         Margin_Edges :=
           (if Tag = "td" or else Tag = "th" then Zero_Edges
            else Resolve_Margin_Edges (Style.Margin, Style, Local_Container_W));
         Padding_Edges := Resolve_Box_Edges (Style.Padding, Style, Local_Container_W);
         Border_Px := Border_Edges (Style);
         Inset_Edges :=
           (Top    => Padding_Edges.Top + Border_Px.Top,
            Right  => Padding_Edges.Right + Border_Px.Right,
            Bottom => Padding_Edges.Bottom + Border_Px.Bottom,
            Left   => Padding_Edges.Left + Border_Px.Left);

         --  clear puts its border edge below the floats on
         --  the sides it names.
         if not As_Item then
            Clear_Floats (Style.Clear_Mode, Margin_Edges.Top);
         end if;

         --  A new context starts beside the floats at its
         --  top; Size_Block_Width below may move it lower.
         if E.New_Context and then not Adi.HTML_Floats.Is_Empty (Flow.Floats) then
            Adi.HTML_Floats.Free_Range
              (Flow.Floats,
               Y + Pending_With (Margin_Edges.Top), 1.0,
               E.Prev_Block_Left, E.Prev_Block_Right, Outer_Left, Outer_Right);
            Outer_Right := Pixel_Type'Max (Outer_Left, Outer_Right);
         end if;

         declare
            Of_H     : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Def_H);
            Insets_H : constant Pixel_Type := Inset_Edges.Top + Inset_Edges.Bottom;
         begin
            Decl_Box_H := Declared_Px (Style.Height, Of_H, Style);
            Max_Box_H := Declared_Px (Style.Max_Height, Of_H, Style);
            Min_Box_H := Declared_Px (Style.Min_Height, Of_H, Style);
            if Min_Box_H = Pixel_Type'Last then
               Min_Box_H := 0.0;
            end if;
            Block_Min_H := Pixel_Type'Max (0.0, Min_Box_H - Insets_H);
            Block_Def_H :=
              (if Decl_Box_H = Pixel_Type'Last then -1.0
               else Pixel_Type'Max
                      (0.0,
                       Pixel_Type'Max
                         (Min_Box_H, Pixel_Type'Min (Decl_Box_H, Max_Box_H))
                       - Insets_H));

            if not As_Item then
               E.Height_Set :=
                 Decl_Box_H /= Pixel_Type'Last
                 or else Max_Box_H /= Pixel_Type'Last
                 or else Min_Box_H > 0.0;
               --  A table without a width is as wide as
               --  its content, within the room it has:
               --  any element displayed as one, and not
               --  table markup displayed as a block.
               E.Measure_Table :=
                 Style.Display in Table | Inline_Table
                 and then Style.Width.Kind /= Fixed;
            end if;
         end;
      end Open_Block;

      --  A block's width, its panel, where its content starts, and its
      --  list marker.
      procedure Place_Block
        (E          : in out Element_State;
         Node_Index : Positive;
         As_Item    : Boolean)
      with No_Inline
      is
         N                 : Node renames E.N;
         Tag               : constant String := To_String (N.Tag_Name);
         Style             : Resolved_Style renames E.Style;
         Margin_Edges      : Edge_Pixels renames E.Margin_Edges;
         Border_Px         : Edge_Pixels renames E.Border_Px;
         Inset_Edges       : Edge_Pixels renames E.Inset_Edges;
         Local_Container_W : Pixel_Type renames E.Local_Container_W;
         Outer_Left        : Pixel_Type renames E.Outer_Left;
         Outer_Right       : Pixel_Type renames E.Outer_Right;
         Box_W_Set         : Boolean renames E.Box_W_Set;
         Box_W             : Pixel_Type renames E.Box_W;
         Block_Item_Index  : Natural renames E.Block_Item_Index;
         Block_Top_Y       : Pixel_Type renames E.Block_Top_Y;
         Block_Left_X      : Pixel_Type renames E.Block_Left_X;
         Panel_Width       : Pixel_Type renames E.Panel_Width;
         Marker          : List_Marker_Run := (Kind => No_Marker);
         Marker_W        : Pixel_Type := 0.0;
         Marker_H        : Pixel_Type := 0.0;
         Marker_Gap      : Pixel_Type := 0.0;
         Marker_Gutter   : Pixel_Type := 0.0;
         Ordered_Number  : Integer := 0;
         Outside         : Boolean := False;
         Summary_Of      : constant Natural :=
           (if Tag = "summary" then Details_Of_Summary (Self, Node_Index) else 0);
      begin
         if not As_Item then
            declare
               Given_Margins : constant Edge_Pixels := Margin_Edges;
            begin
               Size_Block_Width
                 (Style, Outer_Right - Outer_Left,
                  Local_Container_W, Inset_Edges.Left + Inset_Edges.Right,
                  Margin_Edges, Box_W_Set, Box_W, E.Fit_Min, E.Fit_Max,
                  Aligned_By (Self, Node_Index));
               --  Too wide for the room beside the
               --  floats: lower, where it fits.
               if E.New_Context and then Box_W_Set
                 and then not Adi.HTML_Floats.Is_Empty (Flow.Floats)
                 and then Box_W + Given_Margins.Left + Given_Margins.Right
                          > Outer_Right - Outer_Left + 0.5
               then
                  declare
                     Top : constant Pixel_Type :=
                       Y + Pending_With (Given_Margins.Top);
                     Fit_Y : Pixel_Type;
                  begin
                     Adi.HTML_Floats.Fit
                       (Flow.Floats,
                        Box_W + Given_Margins.Left + Given_Margins.Right, 1.0,
                        Top, E.Prev_Block_Left, E.Prev_Block_Right,
                        Fit_Y, Outer_Left, Outer_Right);
                     Outer_Right := Pixel_Type'Max (Outer_Left, Outer_Right);
                     if Fit_Y > Top then
                        Flush_Pending_Margin;
                        Y := Fit_Y - Pixel_Type'Max (0.0, Given_Margins.Top);
                     end if;
                     Margin_Edges := Given_Margins;
                     Size_Block_Width
                       (Style, Outer_Right - Outer_Left,
                        Local_Container_W,
                        Inset_Edges.Left + Inset_Edges.Right,
                        Margin_Edges, Box_W_Set, Box_W, E.Fit_Min, E.Fit_Max,
                        Aligned_By (Self, Node_Index));
                  end;
               end if;
            end;
         end if;

         --  Vertical margin collapsing. Defer the commit
         --  when there is no top padding/border so the
         --  parent's top margin can collapse-through with
         --  its first child's top margin (CSS spec).
         declare
            Has_Top_Sep : constant Boolean :=
              As_Item or else Inset_Edges.Top > 0.0;
            Combined : constant Pixel_Type := Pending_With (Margin_Edges.Top);
         begin
            Collapse_Into (Margin_Edges.Top);
            Block_Top_Y := Y + Combined;
            Block_Left_X := Outer_Left + Margin_Edges.Left;
            Panel_Width :=
              (if Box_W_Set then Box_W
               else Pixel_Type'Max
                      (0.0,
                       (Outer_Right - Outer_Left)
                       - Margin_Edges.Left - Margin_Edges.Right));

            declare
               It : Item :=
                 Make_Panel
                   (Any_Part,
                    (X      => Block_Left_X,
                     Y      => Block_Top_Y,
                     Width  => Panel_Width,
                     Height => 0.0),
                    0);
               Box_Style : Resolved_Style := Panel_Style (Style, Border_Px);
            begin
               --  body's background is the canvas's.
               if Node_Index = 1 or else Node_Index = Canvas_Body then
                  Box_Style.Background_Color := Default_Background;
                  Box_Style.Background_Image := Default_Background_Image;
               end if;
               It.Has_Style_Override := True;
               if not Last_Panel_Valid or else Box_Style /= Last_Panel_Style then
                  Last_Panel_Style := Box_Style;
                  Last_Panel_Handle := Intern (Box_Style);
                  Last_Panel_Valid := True;
               end if;
               It.Style_Override := Last_Panel_Handle;
               Result.Items.Append (It);
               Block_Item_Index := Natural (Result.Items.Last_Index);
               if Style.Mask_Image.Kind = Url_Image then
                  Result.Items.Append
                    (Make_Image (Any_Part, (0.0, 0.0, 0.0, 0.0),
                                 Adi.Image.Null_Image_Handle, 1));
                  Masked.Append (Block_Item_Index);
               end if;
               if Style.Overflow_X /= Overflow_Visible
                 or else Style.Overflow_Y /= Overflow_Visible
               then
                  Clips.Append
                    (Clip_Entry'
                       (Panel      => Block_Item_Index,
                        Border     => Border_Px,
                        Clip_X     => Style.Overflow_X /= Overflow_Visible,
                        Clip_Y     => Style.Overflow_Y /= Overflow_Visible,
                        First_Item => Block_Item_Index + 1,
                        First_Link => Natural (Result.Links.Length) + 1,
                        Parent     => Open_Clip,
                        others     => <>));
                  E.Clip_Index := Natural (Clips.Last_Index);
                  Open_Clip := E.Clip_Index;
               end if;
               if Style.Position /= Static then
                  Containing.Append
                    (Containing_Block'
                       (Panel  => Block_Item_Index,
                        Border => Border_Px,
                        DX     => Rel_DX,
                        DY     => Rel_DY,
                        Clip   => Open_Clip));
                  E.Containing_Index := Natural (Containing.Last_Index);
                  Open_Containing.Append (E.Containing_Index);
               end if;
            end;

            if Has_Top_Sep then
               Flush_Pending_Margin;
               Y := Block_Top_Y + Inset_Edges.Top;
            else
               Pending_Tops.Append (Positive (Block_Item_Index));
               --  Y stays put; first content commits via
               --  Flush_Pending_Margin and the panel's Y
               --  is rewritten to the committed Y at that
               --  point.
            end if;
         end;

         Block_Left := Outer_Left + Margin_Edges.Left + Inset_Edges.Left;
         Block_Right :=
           (if Box_W_Set then Block_Left_X + Box_W - Inset_Edges.Right
            else Outer_Right - Margin_Edges.Right - Inset_Edges.Right);
         Flow.Right_Inset :=
           E.Prev_Right_Inset + Margin_Edges.Right + Inset_Edges.Right;
         if Block_Right < Block_Left then
            Block_Right := Block_Left;
         end if;

         X := Line_Start;
         Current_Line_Align := Style.Text_Align;
         Current_Line_RTL := Style.Direction = Dir_RTL;
         --  A block whose children are its inline content has it read for
         --  bidi before its marker goes on its first line; a flex, grid or
         --  table container's lines are not reordered.
         if Style.Display in Flex | Inline_Flex | Grid | Inline_Grid
           or else N.Tag_Name = "table"
         then
            Flow.Bidi_Block := False;
            Flow.Bidi_Para := (if Style.Direction = Dir_RTL then 1 else 0);
            Flow.Space_Level := Flow.Bidi_Para;
         else
            Prepare_Bidi (Node_Index, N, Style);
         end if;

         declare
            Line : constant Line_Metrics := Line_Of (Style);
         begin
            Line_Base_H := Pixel_Type'Max (1.0, Line.Height);
            Line_Base_Ascent := Pixel_Type'Max (1.0, Line.Ascent);
            Line_Base_Descent := Pixel_Type'Max (0.0, Line.Descent);
         end;
         Current_Line_H := Line_Base_H;
         Current_Line_Ascent := Line_Base_Ascent;
         Current_Line_Descent := Line_Base_Descent;
         Pending_Space := False;

         --  A shown summary answers clicks over its box, and, laid out
         --  as a block, has a marker as a list item does.
         if Summary_Of /= 0 then
            Result.Links.Append
              (Link_Fragment'(Geometry => (0.0, 0.0, 0.0, 0.0),
                              Href     => Null_Unbounded_String,
                              Node     => Node_Index,
                              Hidden   => Is_Unseen (Style)));
            E.Toggle_Link := Natural (Result.Links.Last_Index);
         end if;

         if Tag = "li" or else (Summary_Of /= 0 and then Style.Display = Block) then
            if Tag = "li" then
               Ordered_Number := Resolve_List_Item_Number (Node_Index, N.Attrs);
               Resolve_List_Marker
                 (Style,
                  Ordered_Number,
                  Marker,
                  Marker_W,
                  Marker_H);
               Outside := Style.List_Style_Position = List_Outside;
            else
               Resolve_Summary_Marker
                 (Node_Index, Summary_Of, Style, Marker, Marker_W, Marker_H, Outside);
            end if;

            if Marker.Kind /= No_Marker then
               Marker_Gap := Pixel_Type'Max (4.0, Local_Font_Size_Px (Style) * 0.35);

               if Outside then
                  --  The gutter is on the item's start side: the right
                  --  in rtl.
                  Marker_Gutter := Marker_W + Marker_Gap;
                  if Style.Direction = Dir_RTL then
                     Block_Right := Block_Right - Marker_Gutter;
                     if Block_Right < Block_Left then
                        Block_Left := Block_Right;
                     end if;
                  else
                     Block_Left := Block_Left + Marker_Gutter;
                     if Block_Right < Block_Left then
                        Block_Right := Block_Left;
                     end if;
                  end if;

                  X := Line_Start;
                  Flow.Pending_Markers.Append
                    (Pending_Marker'
                       (Marker => Marker,
                        Width  => Marker_W,
                        Height => Marker_H,
                        Gap    => Marker_Gap,
                        Left   =>
                          (if Style.Direction = Dir_RTL then Block_Right else Block_Left),
                        Style  => Style));
               else
                  Add_Inside_Marker_Run
                    (Marker,
                     Marker_W,
                     Marker_H,
                     Marker_Gap,
                     Style);
               end if;
            end if;
         end if;

         if E.New_Context then
            E.Outer_Floats := Flow.Floats;
            Adi.HTML_Floats.Reset (Flow.Floats);
         end if;
      end Place_Block;

      --  A block's end, once its content is laid out: its height, its
      --  bottom margin, and the flow as it was around it.
      procedure Close_Block
        (E       : in out Element_State;
         As_Item : Boolean)
      with No_Inline
      is
         Margin_Edges     : Edge_Pixels renames E.Margin_Edges;
         Inset_Edges      : Edge_Pixels renames E.Inset_Edges;
         Box_W_Set        : Boolean renames E.Box_W_Set;
         Box_W            : Pixel_Type renames E.Box_W;
         Decl_Box_H       : Pixel_Type renames E.Decl_Box_H;
         Min_Box_H        : Pixel_Type renames E.Min_Box_H;
         Max_Box_H        : Pixel_Type renames E.Max_Box_H;
         Box_Closed       : Boolean renames E.Box_Closed;
         Block_Item_Index : Natural renames E.Block_Item_Index;
         Block_Left_X     : Pixel_Type renames E.Block_Left_X;
         Panel_Width      : Pixel_Type renames E.Panel_Width;
         Clip_Index       : Natural renames E.Clip_Index;
         Prev_Right_Inset : Pixel_Type renames E.Prev_Right_Inset;
      begin
         --  An item with no content of its own still
         --  shows its marker.
         if (E.N.Tag_Name = "li" or else E.Toggle_Link /= 0)
           and then not Flow.Pending_Markers.Is_Empty
         then
            Place_Pending_Markers;
         end if;

         if Has_Line_Content or else Pending_Space then
            New_Line;
         end if;

         if E.List_Context_Pushed
           and then Natural (List_Stack.Length) > 0
         then
            List_Stack.Delete_Last;
         end if;

         --  A context of its own grows to hold its floats,
         --  and the floats around it are back.
         if E.New_Context or else As_Item then
            declare
               Floats_End : constant Pixel_Type :=
                 Adi.HTML_Floats.Bottom (Flow.Floats, Y);
            begin
               if Floats_End > Y then
                  Flush_Pending_Margin;
                  Y := Pixel_Type'Max (Y, Floats_End);
               end if;
            end;
         end if;
         if E.New_Context then
            Flow.Floats := E.Outer_Floats;
         end if;

         --  A declared height or a height limit closes the
         --  box: what is inside stays inside, and the box
         --  is as tall as the limits make it.
         --  A declared height or min-height closes the box:
         --  what is inside stays inside. max-height alone
         --  closes it only when it cuts the content short.
         if E.Height_Set then
            declare
               Top : constant Pixel_Type :=
                 Result.Items.Reference (Positive (Block_Item_Index)).Geometry.Y;
               Auto_H : constant Pixel_Type :=
                 Pixel_Type'Max (Y, Top + Inset_Edges.Top) - Top
                 + Inset_Edges.Bottom;
               H : Pixel_Type :=
                 (if Decl_Box_H /= Pixel_Type'Last then Decl_Box_H else Auto_H);
            begin
               H := Pixel_Type'Min (H, Max_Box_H);
               H := Pixel_Type'Max (H, Min_Box_H);
               H := Pixel_Type'Max (H, Inset_Edges.Top + Inset_Edges.Bottom);
               Box_Closed :=
                 Decl_Box_H /= Pixel_Type'Last or else Min_Box_H > 0.0
                 or else H /= Auto_H;
               if Box_Closed then
                  Flush_Pending_Margin;
                  declare
                     Final_Top : constant Pixel_Type :=
                       Result.Items.Reference
                         (Positive (Block_Item_Index)).Geometry.Y;
                  begin
                     Y := Final_Top + H - Inset_Edges.Bottom;
                  end;
               end if;
            end;
         end if;

         declare
            Has_Bot_Sep : constant Boolean :=
              As_Item or else Box_Closed or else Inset_Edges.Bottom > 0.0;
         begin
            if Has_Bot_Sep then
               --  Bottom padding/border anchors the box;
               --  flush any descendant pending margin
               --  and then add our padding.
               Flush_Pending_Margin;
               Y := Y + Inset_Edges.Bottom;
               Set_Pending (Margin_Edges.Bottom);
            else
               --  No bottom separation: collapse-through.
               --  Our bottom margin merges with whatever
               --  the last child deferred.
               Collapse_Into (Margin_Edges.Bottom);
            end if;
         end;

         if Block_Item_Index > 0 then
            declare
               --  Re-read panel Y in case Flush_Pending_Margin
               --  moved it after this block was added.
               Final_Top : constant Pixel_Type :=
                 Result.Items.Reference
                   (Positive (Block_Item_Index)).Geometry.Y;
               Block_Bottom_Y : constant Pixel_Type := Y;
               Box : constant Rectangle :=
                 (X      => Block_Left_X,
                  Y      => Final_Top,
                  Width  => Panel_Width,
                  Height => Pixel_Type'Max (0.0, Block_Bottom_Y - Final_Top));
            begin
               Result.Items.Reference (Positive (Block_Item_Index)).Geometry := Box;
               if E.Toggle_Link in 1 .. Natural (Result.Links.Length) then
                  Result.Links.Reference (E.Toggle_Link).Geometry := Box;
               end if;
            end;
         end if;

         if E.Containing_Index > 0 then
            Open_Containing.Delete_Last;
         end if;
         if Clip_Index > 0 then
            Clips.Reference (Clip_Index).Last_Item := Natural (Result.Items.Length);
            Clips.Reference (Clip_Index).Last_Link := Natural (Result.Links.Length);
            Open_Clip := Clips (Clip_Index).Parent;
         end if;

         --  An empty block still spans its own insets, and
         --  a sized one its width.
         Flow.Extent :=
           Pixel_Type'Max (Flow.Extent, Block_Left + Flow.Right_Inset);
         if Box_W_Set then
            Flow.Extent :=
              Pixel_Type'Max
                (Flow.Extent,
                 Block_Left_X + Box_W + Margin_Edges.Right + Prev_Right_Inset);
         end if;
         Flow.Right_Inset := Prev_Right_Inset;
         Block_Def_H := E.Prev_Def_H;
         Block_Min_H := E.Prev_Min_H;
         Flow.Open_Boxes := E.Outer_Boxes;
         Clear_Line_Boxes;

         Block_Left := E.Prev_Block_Left;
         Block_Right := E.Prev_Block_Right;
         Current_Line_Align := E.Prev_Line_Align;
         Current_Line_RTL := E.Prev_Line_RTL;
         Flow.Bidi_Block := E.Prev_Bidi_Block;
         Flow.Bidi_Para := E.Prev_Bidi_Para;

         Line_Base_H := E.Prev_Base_H;
         Line_Base_Ascent := E.Prev_Base_Ascent;
         Line_Base_Descent := E.Prev_Base_Descent;
         Current_Line_H := Line_Base_H;
         Current_Line_Ascent := Line_Base_Ascent;
         Current_Line_Descent := Line_Base_Descent;
         X := Line_Start;
         Pending_Space := False;
      end Close_Block;

      --  An element up to its content: its style and link; then, as it
      --  is laid out, an absolutely positioned one queued, a relative
      --  one's shift opened, an image, an svg or a rule added, or a
      --  block opened. E.Step says what is left to do.
      procedure Begin_Element
        (E            : in out Element_State;
         Node_Index   : Positive;
         Parent_Style : Resolved_Style;
         Active_Link  : String;
         As_Item      : Boolean)
      with No_Inline
      is
         N     : Node renames E.N;
         Style : Resolved_Style renames E.Style;
      begin
         --  What With_Generated answers when no rule makes a ::before or
         --  an ::after and no details element hides its content.
         if Self.Has_Pseudo_Rules or else not Self.Details.Is_Empty then
            N := With_Generated (Self, Node_Index);
         else
            N := Self.Nodes (Node_Index);
         end if;
         declare
            Tag : constant String := To_String (N.Tag_Name);
            --  An item's style is known; and its rules are read only to
            --  tell a block from an inline, which an item is not asked.
            Known : constant Boolean := As_Item and then Node_Index = Item_Style_For;
            Display_Set : Boolean := False;
         begin
            if Known then
               Style := Item_Style.all;
            else
               Ensure_Cascade (Self, Node_Index);
               declare
                  --  Read in place: nothing here changes the cascades.
                  Rules : Style_Rules renames Self.Cascades (Node_Index).Rules;
               begin
                  Style := Resolve_Element_Style (Rules, Parent_Style, True);
                  Display_Set := Opt_Display.Is_Set (Rules.Display);
               end;
               Cascade_Font_Size (Style, Parent_Style);
            end if;
            if Style.Direction = Dir_RTL then
               Self.Bidi_RTL_Seen := True;
            end if;
            E.Link_Href :=
              (if Tag = "a" then N.Attrs.Href_Attr else To_Unbounded_String (Active_Link));
            E.Outer_Link_Node := Link_Node;
            E.Rel_Shift := 0;
            if Tag = "a" then
               Link_Node := Node_Index;
            end if;
            --  Keep separator space preceding a link outside the link run
            --  so underline/click hit regions do not extend into that
            --  left-side collapsed gap.
            if Tag = "a" and then Pending_Space and then X > Line_Start then
               Add_Text_Run (" ", "", Parent_Style);
               Pending_Space := False;
            end if;

            --  An element of display: contents makes no box: its
            --  children are laid out in its place.
            if Style.Display = Display_Contents then
               E.Step := Step_Contents;
               return;
            end if;

            if Style.Display /= Display_None
              and then Style.Position in Absolute | Fixed
              and then not As_Item
            then
               Enqueue_Absolute
                 (Node_Index, Parent_Style, Active_Link,
                  Block_Level => Is_Block_Element (Tag, Display_Set, Style),
                  Fixed       => Style.Position = Fixed);
               E.Step := Step_Done;
               return;
            end if;

            --  A float leaves the flow, which goes on beside it. A
            --  flex or grid item does not float.
            if Style.Display /= Display_None
              and then Style.Float_Mode /= Float_None
              and then not As_Item
            then
               E.Step := Step_Float;
               return;
            end if;

            --  A relatively positioned element lays out where it
            --  would, then moves by its offset with all it holds.
            if Style.Position = Relative then
               declare
                  Font : constant Pixel_Type := Local_Font_Size_Px (Style);
                  Of_W : constant Pixel_Type := Block_Width;
                  Of_H : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Def_H);
                  function Px (V : Inset_Value; Of_Size : Pixel_Type) return Pixel_Type is
                    (if V.Kind = Fixed
                       and then (not Adi.CSS_Calc.Has_Percent (V.Length) or else Of_Size > 0.0)
                     then Local_Length_To_Px (V.Length, Of_Size, Font)
                     else 0.0);
               begin
                  Shifts.Append
                    (Shift_Entry'
                       (DX         =>
                          (if Style.Left.Kind = Fixed then Px (Style.Left, Of_W)
                           else -Px (Style.Right, Of_W)),
                        DY         =>
                          (if Style.Top.Kind = Fixed then Px (Style.Top, Of_H)
                           else -Px (Style.Bottom, Of_H)),
                        First_Item => Natural (Result.Items.Length) + 1,
                        First_Link => Natural (Result.Links.Length) + 1,
                        Parent     => Open_Shift,
                        others     => <>));
                  E.Rel_Shift := Natural (Shifts.Last_Index);
                  Open_Shift := E.Rel_Shift;
                  Rel_DX := Rel_DX + Shifts (E.Rel_Shift).DX;
                  Rel_DY := Rel_DY + Shifts (E.Rel_Shift).DY;
               end;
            end if;

            --  A caption of the table being measured for its widest
            --  content does not widen it.
            if Style.Display = Display_None
              or else (Style.Display = Table_Caption
                       and then Captionless /= 0 and then N.Parent = Captionless)
            then
               null;

            elsif Tag = "img" then
               declare
                  Link_Href : constant String := To_String (E.Link_Href);
                  Src : constant String := To_String (N.Attrs.Src_Attr);
                  Alt : constant String := To_String (N.Attrs.Alt_Attr);
                  Img : constant Adi.Image.Image_Handle := Resolve_Image (Self, Src);
                  W   : Pixel_Type := 0.0;
                  H   : Pixel_Type := 0.0;
               begin
                  if Adi.Image.Is_Valid (Img) then
                     Adi.Image.Get_Size (Img, W, H);
                     W := W * Pixel_Type'Max (0.01, Self.Content_Scale);
                     H := H * Pixel_Type'Max (0.01, Self.Content_Scale);
                  elsif Src'Length > 0 then
                     Unloaded_Images.Append (To_Unbounded_String (Src));
                  end if;

                  Resolve_Image_Run_Size (Style, W, H);

                  if W > 0.0 then
                     Add_Image_Run (Img, W, H, Link_Href, Style, Node_Index);
                  elsif Alt'Length > 0 then
                     Add_Text_Run (Alt, Link_Href, Style);
                  end if;

                  Pending_Space := True;
                  Flow.Space_Breaks := Wrap_Allowed (Style);
               end;

            elsif Tag = "svg" then
               declare
                  Link_Href : constant String := To_String (E.Link_Href);
                  Src : constant String := To_String (N.Attrs.Svg_Source_Attr);
                  Img : constant Adi.Image.Image_Handle :=
                    Resolve_Inline_SVG (Self, Src, Current_Color_Of (Style));
                  W   : Pixel_Type := 0.0;
                  H   : Pixel_Type := 0.0;
               begin
                  if Adi.Image.Is_Valid (Img) then
                     Adi.Image.Get_Size (Img, W, H);
                     W := W * Pixel_Type'Max (0.01, Self.Content_Scale);
                     H := H * Pixel_Type'Max (0.01, Self.Content_Scale);
                  end if;

                  Resolve_Image_Run_Size (Style, W, H);

                  if W > 0.0 then
                     Add_Image_Run (Img, W, H, Link_Href, Style, Node_Index);
                  end if;

                  Pending_Space := True;
                  Flow.Space_Breaks := Wrap_Allowed (Style);
               end;

            elsif Tag = "hr" then
               Add_Horizontal_Rule (Style, Aligned_By (Self, Node_Index));

            else
               --  A flex or grid item is a block whatever its tag,
               --  and its margins do not collapse with what is
               --  inside it.
               E.Step := Step_Box;
               E.Block_Flow := As_Item or else Is_Block_Element (Tag, Display_Set, Style);
               E.Prev_Right_Inset := Flow.Right_Inset;
               E.Prev_Base_H := Line_Base_H;
               E.Prev_Base_Ascent := Line_Base_Ascent;
               E.Prev_Base_Descent := Line_Base_Descent;
               E.Prev_Block_Left := Block_Left;
               E.Prev_Block_Right := Block_Right;
               E.Outer_Left := Block_Left;
               E.Outer_Right := Block_Right;
               E.New_Context :=
                 not As_Item
                 and then (Node_Index = 1
                           or else Style.Overflow_X /= Overflow_Visible
                           or else Style.Overflow_Y /= Overflow_Visible
                           or else Style.Display in Flex | Inline_Flex | Grid | Inline_Grid
                                                  | Table | Inline_Table);
               E.Prev_Line_Align := Current_Line_Align;
               E.Prev_Line_RTL := Current_Line_RTL;
               E.Prev_Bidi_Block := Flow.Bidi_Block;
               E.Prev_Bidi_Para := Flow.Bidi_Para;
               E.Local_Container_W :=
                 (if As_Item and then Flow.Item_Base >= 0.0
                  then Flow.Item_Base else Block_Width);
               E.Prev_Def_H := Block_Def_H;
               E.Prev_Min_H := Block_Min_H;
               if E.Block_Flow then
                  Open_Block (E, Node_Index, As_Item);
               end if;
            end if;
         end;
      end Begin_Element;

      --  An element's end: its relative shift closed, the link around it
      --  back.
      procedure End_Element (E : in out Element_State) with No_Inline is
      begin
         if E.Rel_Shift > 0 then
            declare
               S : Shift_Entry renames Shifts.Reference (E.Rel_Shift);
            begin
               S.Last_Item := Natural (Result.Items.Length);
               S.Last_Link := Natural (Result.Links.Length);
               S.Closed := True;
               Open_Shift := S.Parent;
               Rel_DX := Rel_DX - S.DX;
               Rel_DY := Rel_DY - S.DY;
            end;
         end if;
         Link_Node := E.Outer_Link_Node;
      end End_Element;

      function Is_Element (Node_Index : Positive) return Boolean is
        (Self.Nodes (Node_Index).Kind = Element_Node)
      with No_Inline;

      --  The recursion over the page's nesting: each element's state is
      --  on the heap and its steps in the helpers above, whose frames are
      --  gone before its content is laid out.
      procedure Layout_Node
        (Node_Index   : Positive;
         Parent_Style : Resolved_Style;
         Active_Link  : String;
         As_Item      : Boolean := False)
      is
         E : Element_State_Access;
      begin
         if not Is_Element (Node_Index) then
            Lay_Out_Leaf (Node_Index, Parent_Style, Active_Link);
            return;
         end if;

         E := new Element_State;
         Begin_Element (E.all, Node_Index, Parent_Style, Active_Link, As_Item);
         case E.Step is
            when Step_Done =>
               null;

            when Step_Contents =>
               for K in 1 .. Natural (E.N.Children.Length) loop
                  if E.N.Children.Element (K) > 0 then
                     Layout_Node (E.N.Children.Element (K), E.Style, To_String (E.Link_Href));
                  end if;
               end loop;

            when Step_Float =>
               Lay_Out_Float (Node_Index, E.N, E.Style, Parent_Style, Active_Link);

            when Step_Box =>
               if E.Block_Flow then
                  if E.Measure_Table then
                     Table_Content_Widths
                       (E.N, Node_Index, Parent_Style, E.Margin_Edges,
                        E.Local_Container_W, E.Fit_Min, E.Fit_Max);
                  end if;
                  Place_Block (E.all, Node_Index, As_Item);
               end if;

               if E.Block_Flow and then E.Style.Display in Flex | Inline_Flex then
                  Layout_Flex_Container (E.N, E.Style, To_String (E.Link_Href));
               elsif E.Block_Flow and then E.Style.Display in Grid | Inline_Grid then
                  Layout_Grid_Container (E.N, E.Style, To_String (E.Link_Href));
               elsif E.Block_Flow and then E.N.Tag_Name = "table" then
                  Layout_Table_Container (E.N, E.Style, To_String (E.Link_Href));
               elsif E.Block_Flow then
                  for K in 1 .. Natural (E.N.Children.Length) loop
                     if E.N.Children.Element (K) > 0 then
                        Layout_Node (E.N.Children.Element (K), E.Style, To_String (E.Link_Href));
                     end if;
                  end loop;
               else
                  Layout_Inline_Element
                    (E.N, E.Style, Parent_Style, To_String (E.Link_Href), Active_Link,
                     Toggle => (if E.N.Tag_Name = "summary"
                                  and then Details_Of_Summary (Self, Node_Index) /= 0
                                then Node_Index else 0),
                     Element => Node_Index);
               end if;

               if E.Block_Flow then
                  Close_Block (E.all, As_Item);
               end if;
         end case;
         End_Element (E.all);
         Free (E);
      exception
         when others =>
            Free (E);
            raise;
      end Layout_Node;

      --  Lays out each absolutely positioned element against its
      --  containing block: by its insets where it has them, else where the
      --  flow would have put it; as wide as its width, its two horizontal
      --  insets or its content allow. Those it positions in turn join the
      --  queue.
      procedure Lay_Out_Absolutes is
         use type Ada.Containers.Count_Type;
         I : Positive := 1;
      begin
         while I <= Natural (Absolutes.Length) loop
            declare
               E     : constant Absolute_Entry := Absolutes (I);
               function Padding_Box (C : Containing_Block) return Rectangle is
                  G : constant Rectangle := Result.Items (C.Panel).Geometry;
               begin
                  return
                    (X      => G.X + C.Border.Left + C.DX,
                     Y      => G.Y + C.Border.Top + C.DY,
                     Width  => Pixel_Type'Max (0.0, G.Width - C.Border.Left - C.Border.Right),
                     Height => Pixel_Type'Max (0.0, G.Height - C.Border.Top - C.Border.Bottom));
               end Padding_Box;

               --  Its padding box, where it will end up.
               CB    : constant Rectangle :=
                 (if E.Block = 0 then (0.0, 0.0, Content.Width, Content.Height)
                  else Padding_Box (Containing (E.Block)));
               Style : constant Resolved_Style := Element_Style (E.Element, E.Parent_Style);
               Font  : constant Pixel_Type := Local_Font_Size_Px (Style);
               N     : constant Node := Self.Nodes (E.Element);
               Src   : constant Item_Source := (Element => E.Element, First => 1, Last => 1, others => <>);
               M     : constant Edge_Pixels :=
                 Resolve_Margin_Edges (Style.Margin, Style, CB.Width);

               function Px (V : Inset_Value; Of_Size : Pixel_Type) return Pixel_Type is
                 (if V.Kind = Fixed
                    and then (not Adi.CSS_Calc.Has_Percent (V.Length) or else Of_Size > 0.0)
                  then Local_Length_To_Px (V.Length, Of_Size, Font)
                  else Pixel_Type'Last);

               None : constant Pixel_Type := Pixel_Type'Last;
               L : constant Pixel_Type := Px (Style.Left, CB.Width);
               R : constant Pixel_Type := Px (Style.Right, CB.Width);
               T : constant Pixel_Type := Px (Style.Top, CB.Height);
               B : constant Pixel_Type := Px (Style.Bottom, CB.Height);

               function Clamped
                 (V : Pixel_Type; Min_S, Max_S : Size_Value; Of_Size : Pixel_Type)
                  return Pixel_Type
               is
                  Lo : constant Pixel_Type := Declared_Px (Min_S, Of_Size, Style);
               begin
                  return Pixel_Type'Max
                    ((if Lo = None then 0.0 else Lo),
                     Pixel_Type'Min (V, Declared_Px (Max_S, Of_Size, Style)));
               end Clamped;

               W, H, Box_X, Box_Y : Pixel_Type;
               Bottom, Extent     : Pixel_Type;
               Mark : constant Ada.Containers.Count_Type := Result.Items.Length;
            begin
               W := Declared_Px (Style.Width, CB.Width, Style);
               if W = None then
                  if L /= None and then R /= None then
                     W := Pixel_Type'Max (0.0, CB.Width - L - R - M.Left - M.Right);
                  else
                     declare
                        Min_C, Max_C : Pixel_Type;
                        Room : constant Pixel_Type := Pixel_Type'Max
                          (0.0, CB.Width - (if L = None then 0.0 else L)
                                - (if R = None then 0.0 else R) - M.Left - M.Right);
                     begin
                        Content_Widths (N, Src, E.Parent_Style, M, CB.Width, Min_C, Max_C);
                        W := Pixel_Type'Min (Max_C, Pixel_Type'Max (Min_C, Room));
                     end;
                  end if;
               end if;
               W := Clamped (W, Style.Min_Width, Style.Max_Width, CB.Width);

               H := Declared_Px (Style.Height, CB.Height, Style);
               if H = None and then T /= None and then B /= None then
                  H := Pixel_Type'Max (0.0, CB.Height - T - B - M.Top - M.Bottom);
               end if;
               if H /= None then
                  H := Clamped (H, Style.Min_Height, Style.Max_Height, CB.Height);
               end if;

               Box_X :=
                 (if L /= None then CB.X + L + M.Left
                  elsif R /= None then CB.X + CB.Width - R - M.Right - W
                  else E.Static_X + M.Left);
               Box_Y :=
                 (if T /= None then CB.Y + T + M.Top
                  elsif B /= None then
                    CB.Y + CB.Height - B - M.Bottom
                    - (if H /= None then H
                       else Height_At (N, Src, E.Parent_Style, M, CB.Width, W))
                  else E.Static_Y + M.Top);

               declare
                  --  The clips at or around its containing block clip it,
                  --  and whatever it positions in turn.
                  Outer_Clip : constant Natural :=
                    (if E.Block = 0 then 0 else Containing (E.Block).Clip);
                  Link_Mark  : constant Natural := Natural (Result.Links.Length);
                  C          : Natural := Outer_Clip;
               begin
                  Link_Node := E.Link_Node;
                  Open_Clip := Outer_Clip;
                  Lay_Out_Item
                    (N, Src, E.Parent_Style, To_String (E.Link), (Box_X, Box_Y, W, 0.0), M,
                     CB.Width, Normal_Sizing, Bottom, Extent);
                  Link_Node := 0;
                  Open_Clip := 0;
                  while C /= 0 loop
                     declare
                        Around : constant Clip_Entry := Clips (C);
                     begin
                        Clips.Append
                          (Clip_Entry'
                             (Panel      => Around.Panel,
                              Border     => Around.Border,
                              Clip_X     => Around.Clip_X,
                              Clip_Y     => Around.Clip_Y,
                              First_Item => Natural (Mark) + 1,
                              Last_Item  => Natural (Result.Items.Length),
                              First_Link => Link_Mark + 1,
                              Last_Link  => Natural (Result.Links.Length),
                              Parent     => 0));
                        C := Around.Parent;
                     end;
                  end loop;
               end;

               --  Its own panel is the first thing it added.
               if H /= None and then Result.Items.Length > Mark then
                  Result.Items.Reference (Positive (Mark) + 1).Geometry.Height := H;
               end if;
               if Result.Items.Length > Mark then
                  Absolute_Ranges.Append
                    (Item_Range'(First => Positive (Mark) + 1,
                                 Last  => Positive (Result.Items.Length)));
               end if;
            end;
            I := I + 1;
         end loop;
      end Lay_Out_Absolutes;

      --  Floats paint above the in-flow blocks around them, whose
      --  backgrounds would otherwise cover them: within the flow, and
      --  within each absolute's items, their items go after the rest, in
      --  their own order. The absolutes' items stay after the flow's.
      procedure Raise_Floats is
         Count    : constant Natural := Natural (Result.Items.Length);
         Raised_H : Heap_Flags.Holder (1, Count);
         Raised   : Flag_Array renames Raised_H.Data.all;
         Moved    : Items_List.Vector;

         procedure Lift (First, Last : Natural) is
            Back : Items_List.Vector;
         begin
            for K in First .. Last loop
               if Raised (K) then
                  Back.Append (Result.Items (K));
               else
                  Moved.Append (Result.Items (K));
               end if;
            end loop;
            Moved.Append_Vector (Back);
         end Lift;

         Next : Positive := Flow_Items + 1;
      begin
         if Float_Ranges.Is_Empty then
            return;
         end if;
         for R of Float_Ranges loop
            for K in R.First .. Natural'Min (R.Last, Count) loop
               Raised (K) := True;
            end loop;
         end loop;
         Lift (1, Flow_Items);
         --  The absolutes' ranges follow one another, from the flow's end.
         for R of Absolute_Ranges loop
            Lift (Next, R.First - 1);
            Lift (R.First, R.Last);
            Next := R.Last + 1;
         end loop;
         Lift (Next, Count);
         Result.Items := Moved;
      end Raise_Floats;

      --  Each clipping block's padding box, where it ended up, clips the
      --  items inside it on the axes it clips, and the links too, so
      --  what is hidden takes no clicks.
      procedure Apply_Clips is
         function Meet (A, B : Rectangle) return Rectangle is
            X1 : constant Pixel_Type := Pixel_Type'Max (A.X, B.X);
            Y1 : constant Pixel_Type := Pixel_Type'Max (A.Y, B.Y);
            X2 : constant Pixel_Type := Pixel_Type'Min (A.X + A.Width, B.X + B.Width);
            Y2 : constant Pixel_Type := Pixel_Type'Min (A.Y + A.Height, B.Y + B.Height);
         begin
            return (X1, Y1, Pixel_Type'Max (0.0, X2 - X1), Pixel_Type'Max (0.0, Y2 - Y1));
         end Meet;

         Far : constant Pixel_Type := 1.0E7;
      begin
         for C of Clips loop
            declare
               G   : constant Rectangle := Result.Items (C.Panel).Geometry;
               Box : constant Rectangle :=
                 (X      => (if C.Clip_X then G.X + C.Border.Left else -Far),
                  Y      => (if C.Clip_Y then G.Y + C.Border.Top else -Far),
                  Width  =>
                    (if C.Clip_X
                     then Pixel_Type'Max (0.0, G.Width - C.Border.Left - C.Border.Right)
                     else 2.0 * Far),
                  Height =>
                    (if C.Clip_Y
                     then Pixel_Type'Max (0.0, G.Height - C.Border.Top - C.Border.Bottom)
                     else 2.0 * Far));
            begin
               for K in C.First_Item .. Natural'Min (C.Last_Item, Natural (Result.Items.Length)) loop
                  declare
                     It : Item renames Result.Items.Reference (K);
                  begin
                     It.Clip := (if It.Has_Clip then Meet (It.Clip, Box) else Box);
                     It.Has_Clip := True;
                  end;
               end loop;
               for K in C.First_Link .. Natural'Min (C.Last_Link, Natural (Result.Links.Length)) loop
                  Result.Links.Reference (K).Geometry :=
                    Meet (Result.Links (K).Geometry, Box);
               end loop;
            end;
         end loop;
      end Apply_Clips;

      procedure Apply_Shifts is
      begin
         for S of Shifts loop
            for K in S.First_Item .. Natural'Min (S.Last_Item, Natural (Result.Items.Length)) loop
               Result.Items.Reference (K).Geometry.X := Result.Items (K).Geometry.X + S.DX;
               Result.Items.Reference (K).Geometry.Y := Result.Items (K).Geometry.Y + S.DY;
            end loop;
            for K in S.First_Link .. Natural'Min (S.Last_Link, Natural (Result.Links.Length)) loop
               Result.Links.Reference (K).Geometry.X := Result.Links (K).Geometry.X + S.DX;
               Result.Links.Reference (K).Geometry.Y := Result.Links (K).Geometry.Y + S.DY;
            end loop;
         end loop;
      end Apply_Shifts;
   begin
      Self.Stats.Bidi_Blocks := 0;
      Self.Stats.Bidi_Unordered := 0;
      Self.Stats.Bidi_Undrawn := 0;
      Result.Items.Clear;
      Result.Links.Clear;
      --  A placeholder so every index below lines up; emission gives it
      --  the widget's own box, which is not part of the document.
      Result.Items.Append
        (Make_Panel (Main_Part, (0.0, 0.0, 0.0, 0.0), 0));

      if not Has_Visible_Area (Content) then
         return;
      end if;

      if not Self.Nodes.Is_Empty then
         Document_Rules := Element_Cascade_Rules (Self, 1);
      end if;

      Document_Style := Resolve_Element_Style (Document_Rules, Text_Part_Style, True);
      Cascade_Font_Size (Document_Style, Text_Part_Style);

      declare
         Line : constant Line_Metrics := Line_Of (Document_Style);
      begin
         Line_Base_H := Pixel_Type'Max (1.0, Line.Height);
         Line_Base_Ascent := Pixel_Type'Max (1.0, Line.Ascent);
         Line_Base_Descent := Pixel_Type'Max (0.0, Line.Descent);
      end;
      Current_Line_H := Line_Base_H;
      Current_Line_Ascent := Line_Base_Ascent;
      Current_Line_Descent := Line_Base_Descent;
      Current_Line_Align := Document_Style.Text_Align;
      Current_Line_RTL := Document_Style.Direction = Dir_RTL;

      if Natural (Self.Nodes.Length) > 0 then
         --  The canvas, behind everything, takes html's background; else
         --  the body element's, which then paints none of its own. Without
         --  a body element, the root (html and body rules) is the body.
         declare
            function Painted (S : Resolved_Style) return Boolean is
              (S.Background_Color /= Default_Background
               or else S.Background_Image /= Default_Background_Image);
            From : Resolved_Style := Document_Style;
         begin
            if Self.Body_Element /= 0 then
               if Opt_Bg_Color.Is_Set (Self.Html_Background)
                 or else Opt_Bg_Image.Is_Set (Self.Html_Background_Image)
               then
                  declare
                     Html : constant Resolved_Style :=
                       Resolve_Element_Style
                         ((Background_Color => Self.Html_Background,
                           Background_Image => Self.Html_Background_Image,
                           others           => <>),
                          Text_Part_Style, True);
                  begin
                     From.Background_Color := Html.Background_Color;
                     From.Background_Image := Html.Background_Image;
                  end;
               else
                  declare
                     Body_Style : constant Resolved_Style :=
                       Resolve_Element_Style
                         (Element_Cascade_Rules (Self, Self.Body_Element), Document_Style, True);
                  begin
                     From.Background_Color := Body_Style.Background_Color;
                     From.Background_Image := Body_Style.Background_Image;
                     if Painted (Body_Style) then
                        Canvas_Body := Self.Body_Element;
                     end if;
                  end;
               end if;
            end if;
            if Painted (From) then
               declare
                  Canvas : Resolved_Style;
                  It     : Item := Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0);
               begin
                  Canvas.Background_Color := From.Background_Color;
                  Canvas.Background_Image := From.Background_Image;
                  Canvas.Opacity := From.Opacity;
                  Canvas.Visibility := From.Visibility;
                  It.Has_Style_Override := True;
                  It.Style_Override := Intern (Canvas);
                  Result.Items.Append (It);
                  Canvas_Index := Natural (Result.Items.Last_Index);
               end;
            end if;
         end;

         if Self.Nodes (1).Kind = Element_Node then
            Layout_Node (1, Text_Part_Style, "");
         end if;
      end if;

      Flush_Pending_Margin;
      Finalize_Line;

      --  The flow's own items: absolutes scroll, but do not size the
      --  document for a container that measures it.
      Flow_Items := Natural (Result.Items.Length);
      Lay_Out_Absolutes;
      Apply_Shifts;
      for Panel of Masked loop
         Fill_Mask (Panel);
      end loop;
      Apply_Clips;
      Raise_Floats;

      declare
         Content_End_Y : Pixel_Type :=
           (if Has_Line_Content then Y + Current_Line_H else Y);
         Flow_End_Y    : Pixel_Type := Content_End_Y;
      begin
         for I in 2 .. Natural (Result.Items.Length) loop
            declare
               It : constant Item := Result.Items.Element (I);
               Bottom : constant Pixel_Type := It.Geometry.Y + It.Geometry.Height;
            begin
               if Bottom > Content_End_Y then
                  Content_End_Y := Bottom;
               end if;
               if I <= Flow_Items and then Bottom > Flow_End_Y then
                  Flow_End_Y := Bottom;
               end if;
            end;
         end loop;

         Result.Scroll_H :=
           Pixel_Type'Max (Content.Height, Content_End_Y);
         if Canvas_Index > 0 then
            Result.Items.Reference (Canvas_Index).Geometry :=
              (0.0, 0.0, Content.Width, Result.Scroll_H);
         end if;

         --  Track the document's intrinsic size so Measure_Content can
         --  return it.  Cached_Content_H is the real (un-clamped) bottom
         --  of the last block — what the parent flex should size to,
         --  not the max(viewport, content) value that Scroll_Content_H
         --  holds for scrollbar math.
         Result.Content_W := Content.Width;
         Result.Content_H := Pixel_Type'Max (0.0, Flow_End_Y);
      end;

      Result.Viewport_H := Content.Height;
      --  Reached only when the widget had somewhere to lay out. An early
      --  return leaves the previous metrics standing, as before.
      Result.Sized := True;
   end Layout_Document;
   procedure Emit_Items (Self : in out Html_View; L : Document_Layout) is
      Main_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      Content : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
      Origin_X : constant Pixel_Type := Content.X;
      Origin_Y : constant Pixel_Type := Content.Y - Get_Scroll_Offset_Y (Self);

      function Placed (R : Rectangle) return Rectangle is
        ((X => R.X + Origin_X, Y => R.Y + Origin_Y,
          Width => R.Width, Height => R.Height));

      --  A link scrolled out of the viewport must not answer a click
      --  inside it, so the clip is applied where the viewport is known.
      function Clipped (R : Rectangle) return Rectangle is
         X1 : constant Pixel_Type := Pixel_Type'Max (R.X, Content.X);
         Y1 : constant Pixel_Type := Pixel_Type'Max (R.Y, Content.Y);
         X2 : constant Pixel_Type :=
           Pixel_Type'Min (R.X + R.Width, Content.X + Content.Width);
         Y2 : constant Pixel_Type :=
           Pixel_Type'Min (R.Y + R.Height, Content.Y + Content.Height);
      begin
         return (X => X1, Y => Y1,
                 Width  => Pixel_Type'Max (0.0, X2 - X1),
                 Height => Pixel_Type'Max (0.0, Y2 - Y1));
      end Clipped;

      --  A band above and below the viewport. It covers what paints
      --  outside a rectangle in ways this cannot measure -- an
      --  antialiased fringe, a glyph that overhangs its line box -- and
      --  keeps the emitted set from churning at the exact boundary
      --  while a scroll is under way.
      Overscan : constant Pixel_Type :=
        Pixel_Type'Max (64.0, Content.Height / 2.0);

      Band : constant Rectangle :=
        (X      => Content.X,
         Y      => Content.Y - Overscan,
         Width  => Content.Width,
         Height => Content.Height + 2.0 * Overscan);

      --  What an item can actually paint over. The same helper the
      --  renderer's expansion is derived from, so an item is never
      --  dropped while its shadow still reaches the viewport.
      function Paint_Bounds (It : Item; R : Rectangle) return Rectangle is
        (if It.Has_Style_Override
         then Item_Paint_Bounds (Ref (It.Style_Override).all, R)
         else Item_Paint_Bounds
                (Ref (Get_Resolved_Part_Handle (Self, It.Part)).all, R));

      function Overlaps_Band (R : Rectangle) return Boolean is
        (R.Y + R.Height >= Band.Y and then R.Y <= Band.Y + Band.Height);

      First : Boolean := True;
   begin
      Clear_Items (Self);
      for It of L.Items loop
         declare
            Placed_Item : Item := It;
         begin
            --  The main panel is the widget's own box, not part of the
            --  document that scrolls inside it, and it is always drawn.
            if First then
               Placed_Item.Geometry := Self.Geometry;
               First := False;
               Add_Item (Self, Placed_Item);
            else
               Placed_Item.Geometry := Placed (It.Geometry);
               if It.Has_Clip then
                  Placed_Item.Clip := Placed (It.Clip);
               end if;
               --  Only what the viewport can show is emitted. The
               --  document's size and scroll extent come from the whole
               --  layout, so what is left out costs nothing but the
               --  copy. Order and z-order survive because this walks
               --  the layout in order and only skips. What an unseen
               --  element holds is left out too.
               if not (It.Has_Style_Override
                       and then Is_Unseen (Ref (It.Style_Override).all))
                 and then Overlaps_Band (Paint_Bounds (It, Placed_Item.Geometry))
               then
                  Add_Item (Self, Placed_Item);
               end if;
            end if;
         end;
      end loop;

      --  Hit testing cannot reach outside the viewport either, so the
      --  same band decides which links are worth keeping.
      Self.Links.Clear;
      for Frag of L.Links loop
         declare
            Placed_Frag : constant Rectangle := Placed (Frag.Geometry);
         begin
            if not Frag.Hidden and then Overlaps_Band (Placed_Frag) then
               Self.Links.Append
                 (Link_Fragment'(Geometry => Clipped (Placed_Frag),
                                 Href     => Frag.Href,
                                 Node     => Frag.Node,
                                 Hidden   => False));
            end if;
         end;
      end loop;

      if L.Sized then
         Self.Scroll_Content_H  := L.Scroll_H;
         Self.Cached_Content_W  := L.Content_W;
         Self.Cached_Content_H  := L.Content_H;
         Self.Scroll_Viewport_H := L.Viewport_H;
         Update_Scrollbar_Geometry (Self);
      end if;
   end Emit_Items;

   function Current_Key (Self : Html_View) return Cache_Key is
      Main_Style : constant Resolved_Style :=
        Get_Resolved_Part_Style (Self, Main_Part);
      Content : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
   begin
      return
        (Valid      => True,
         Doc_Gen    => Self.Doc_Generation,
         Font_Gen   => Adi.Font.Environment_Generation,
         Store_Gen  => Adi.Resolved_Styles.Generation,
         Content_W  => Content.Width,
         Content_H  => Content.Height,
         DIP_Scale  => Get_Active_DIP_Scale,
         UI_Scale   => Get_Active_UI_Scale,
         Text_Scale => Get_Active_Text_Scale,
         HTML_Scale => Self.Content_Scale,
         Px_To_Dip  => Get_Px_Maps_To_Dip,
         Root_Font  => Self.Root_Font_Size,
         Main_Style => Main_Style,
         Text_Style => Get_Resolved_Part_Style (Self, Text_Part),
         --  A pointer that has left the view hovers nothing in it.
         Hover_Node  =>
           (if Self.Dynamic_Rules and then Get_States (Self) (State_Hovered)
            then Self.Hovered_Node else 0),
         Active_Node => (if Self.Dynamic_Rules then Self.Active_Node else 0));
   end Current_Key;

   --  The buffer must never have been rendered: rendering fills the
   --  TTF and font caches on the items it draws, and those belong to
   --  the copies in Self.Items, not to a layout that outlives them.
   function Unrendered (L : Document_Layout) return Boolean is
      use type Adi.SDL.TTF.TextEngine.TTF_Text_Access;
   begin
      return (for all It of L.Items =>
                It.Cached_TTF_Text = null and then It.Cached_Font = null);
   end Unrendered;

   --  The sheet again for a viewport whose media queries answer
   --  otherwise than the one it was loaded for.
   procedure Follow_Media (Self : in out Html_View) is
   begin
      if Adi.CSS_Media.Answers (Self.Media_Queries, Media_Viewport (Self))
           /= To_String (Self.Media_Answers)
      then
         Load_Combined_CSS (Self, To_String (Self.Document_CSS));
      end if;
   end Follow_Media;

   --  What of the measurements kept still holds for a layout of Key:
   --  none once anything a measurement reads has changed (the document,
   --  its styles, fonts, size, scale, what is hovered or pressed); else
   --  all but those of generated nodes, made again by each layout, and
   --  those holding an image that has loaded since.
   procedure Keep_Trials (Self : in out Html_View; Key : Cache_Key) is
      Last_Node : constant Natural := Natural (Self.Nodes.Length);
      Env       : Cache_Key := Key;

      package Loaded_Maps is new Ada.Containers.Indefinite_Hashed_Maps
        (Key_Type => String, Element_Type => Boolean,
         Hash => Ada.Strings.Hash, Equivalent_Keys => "=");
      --  Each image asked about once.
      Asked : Loaded_Maps.Map;

      function Loaded (Src : Unbounded_String) return Boolean is
         S : constant String := To_String (Src);
         C : constant Loaded_Maps.Cursor := Asked.Find (S);
      begin
         if Loaded_Maps.Has_Element (C) then
            return Loaded_Maps.Element (C);
         end if;
         declare
            Now : constant Boolean := Adi.Image.Is_Valid (Resolve_Image (Self, S));
         begin
            Asked.Insert (S, Now);
            return Now;
         end;
      end Loaded;
   begin
      Env.Valid := True;
      if not Self.Trials_Key.Valid or else Self.Trials_Key /= Env then
         Self.Trials.Clear;
         Self.Trials_Key := Env;
         return;
      end if;
      declare
         Position : Trial_Maps.Cursor := Self.Trials.First;
         Next     : Trial_Maps.Cursor;
      begin
         while Trial_Maps.Has_Element (Position) loop
            Next := Trial_Maps.Next (Position);
            if Trial_Maps.Key (Position).Node > Last_Node
              or else (for some Src of Trial_Maps.Element (Position).Unloaded => Loaded (Src))
            then
               Self.Trials.Delete (Position);
            end if;
            Position := Next;
         end loop;
      end;
   end Keep_Trials;

   procedure Layout_And_Build (Self : in out Html_View) is
   begin
      Follow_Media (Self);
      declare
         Key : constant Cache_Key := Current_Key (Self);
      begin
      if not Self.Layout_Key.Valid or else Self.Layout_Key /= Key then
         Self.Layout_Passes := Self.Layout_Passes + 1;
         --  Generated nodes go only with the cascade they came from.
         Follow_Pointer (Self);
         if not Self.Generated_Current then
            Drop_Generated (Self);
            Self.Generated_Current := True;
         end if;
         Keep_Trials (Self, Key);
         Self.Stats.Cascade_Time := 0.0;
         Self.Stats.Cascades := 0;
         Self.Stats.Trials := 0;
         declare
            Started  : constant Adi.Clock.Time := Adi.Clock.Now;
            Measures : constant Natural := Text_Measures;
            Spent    : constant Duration := Text_Time;
         begin
            declare
               Gate : constant Boolean := Bidi_Possible (Self);
            begin
               Layout_Document (Self, Self.Layout_Cache);
               --  The layout met what needs bidi reordering only as it
               --  went, a style with direction: rtl or generated text: once
               --  more with every block read for it.
               if Bidi_Possible (Self) /= Gate then
                  Self.Trials.Clear;
                  Layout_Document (Self, Self.Layout_Cache);
               end if;
            end;
            --  The measurements hold for what the layout left: fonts it
            --  loaded were loaded before anything measured with them.
            Self.Trials_Key := Current_Key (Self);
            Self.Stats.Layout_Time := Since (Started);
            Self.Stats.Text_Measures := Text_Measures - Measures;
            Self.Stats.Text_Time := Text_Time - Spent;
         end;
         Self.Stats.Layouts := Self.Stats.Layouts + 1;
         Self.Layout_Key := Key;
         pragma Assert (Unrendered (Self.Layout_Cache),
                        "a rendered layout must not be cached");
      end if;

      pragma Assert (Unrendered (Self.Layout_Cache),
                     "the cached layout must still be unrendered");
      declare
         Started : constant Adi.Clock.Time := Adi.Clock.Now;
      begin
         Emit_Items (Self, Self.Layout_Cache);
         Self.Stats.Emit_Time := Since (Started);
      end;
      end;
   end Layout_And_Build;

   function Create return Html_View_Access is
      Result : constant Html_View_Access := new Html_View;
   begin
      Set_Flag (Result.all, Visible, True);
      Set_Flag (Result.all, Clickable, True);
      --  No styles of its own: a fresh view brings neither appearance
      --  nor layout behaviour. Scrolling is opt-in, like any other
      --  widget -- declare overflow-y: auto to make it a viewport, or
      --  leave it visible to size the widget to its document.
      Register_Widget (Widget_Access (Result));
      return Result;
   end Create;

   -------------------
   -- Create_Handle --
   -------------------

   function Create_Handle return Html_View_Handle is
   begin
      return (Id => Get_Handle (Create.all).Id);
   end Create_Handle;

   ----------------------
   -- Handle bridge --
   ----------------------

   function To_Widget_Handle (H : Html_View_Handle) return Widget_Handle is
   begin
      return (Id => H.Id);
   end To_Widget_Handle;

   function Try_As_Html_View (H : Widget_Handle) return Html_View_Handle is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null and then Ptr.all in Html_View'Class then
         return (Id => H.Id);
      end if;
      return Null_Html_View_Handle;
   end Try_As_Html_View;

   function Is_Valid (H : Html_View_Handle) return Boolean is
   begin
      return Widget_Stores.Is_Valid (H.Id);
   end Is_Valid;

   function "+" (H : Html_View_Handle) return Widget_Handle is
   begin
      return To_Widget_Handle (H);
   end "+";

   procedure Set_Part_Styles
     (H : Html_View_Handle; Styles : Part_Style_Array) is
   begin
      Adi.Widget.Set_Part_Styles (To_Widget_Handle (H), Styles);
   end Set_Part_Styles;

   --------------------
   -- Handle methods --
   --------------------

   procedure Assets_Changed (Self : in out Html_View) is
   begin
      Self.Layout_Key.Valid := False;
      --  An image that arrives may change the document's height.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Assets_Changed;

   procedure Assets_Changed (H : Html_View_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Assets_Changed (Html_View (Ptr.all));
      end if;
   end Assets_Changed;

   procedure Set_HTML (H : Html_View_Handle; Source : String) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_HTML (Html_View (Ptr.all), Source);
      end if;
   end Set_HTML;

   function Get_HTML (H : Html_View_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_HTML (Html_View (Ptr.all));
      end if;
      return "";
   end Get_HTML;

   procedure Clear (H : Html_View_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Clear (Html_View (Ptr.all));
      end if;
   end Clear;

   procedure Set_Content_Scale (H : Html_View_Handle; Scale : Pixel_Type) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Content_Scale (Html_View (Ptr.all), Scale);
      end if;
   end Set_Content_Scale;

   function Get_Content_Scale (H : Html_View_Handle) return Pixel_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Content_Scale (Html_View (Ptr.all));
      end if;
      return 1.0;
   end Get_Content_Scale;

   procedure Connect_Link_Click
     (H : Html_View_Handle; CB : Link_Click_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Link_Click (Html_View (Ptr.all), CB);
      end if;
   end Connect_Link_Click;

   function Connect_Link_Click
     (H : Html_View_Handle; CB : Link_Click_Callback)
      return Link_Click_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Connect_Link_Click (Html_View (Ptr.all), CB);
      end if;
      return Link_Click_Signals.No_Connection;
   end Connect_Link_Click;

   procedure Disconnect_Link_Click
     (H : Html_View_Handle; Id : Link_Click_Signals.Connection_Id)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Link_Click (Html_View (Ptr.all), Id);
      end if;
   end Disconnect_Link_Click;

   procedure Set_On_Load_Asset
     (H : Html_View_Handle; Callback : Asset_Load_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_On_Load_Asset (Html_View (Ptr.all), Callback);
      end if;
   end Set_On_Load_Asset;

   procedure Set_On_Load_Resource
     (H : Html_View_Handle; Callback : Resource_Load_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_On_Load_Resource (Html_View (Ptr.all), Callback);
      end if;
   end Set_On_Load_Resource;

   procedure Set_Default_Stylesheet
     (H : Html_View_Handle; Path : String)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Default_Stylesheet (Html_View (Ptr.all), Path);
      end if;
   end Set_Default_Stylesheet;

   procedure Set_Default_Stylesheet_String
     (H : Html_View_Handle; CSS : String)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Default_Stylesheet_String (Html_View (Ptr.all), CSS);
      end if;
   end Set_Default_Stylesheet_String;

   function Get_Default_Stylesheet (H : Html_View_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Default_Stylesheet (Html_View (Ptr.all));
      end if;
      return "";
   end Get_Default_Stylesheet;

   procedure Set_HTML
     (Self   : in out Html_View;
      Source : String)
   is
   begin
      Self.Source := To_Unbounded_String (Source);
      Drop_Image_Cache (Self);
      Self.Inline_Style_Cache.Clear;
      Set_Scroll_Offset_Y (Self, 0.0);
      declare
         Started : constant Adi.Clock.Time := Adi.Clock.Now;
      begin
         Parse_HTML (Self, Source);
         --  Parse_HTML ends by loading the style, timed apart.
         Self.Stats.Parse_Time :=
           Duration'Max (0.0, Since (Started) - Self.Stats.Style_Time);
         Self.Stats.Nodes := Natural (Self.Nodes.Length);
      end;
      --  Invalidate measure cache so next layout pass re-measures the
      --  document — the new source may be a different height.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Set_HTML;

   function Get_HTML (Self : Html_View) return String is
   begin
      return To_String (Self.Source);
   end Get_HTML;

   function Get_Document_Mode (Self : Html_View) return Document_Mode is (Self.Mode);

   function Get_Document_Mode (H : Html_View_Handle) return Document_Mode is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then No_Quirks else Html_View (Ptr.all).Mode);
   end Get_Document_Mode;

   procedure Set_Quirks_Detection (Self : in out Html_View; Detect : Boolean) is
   begin
      if Self.Quirks_Detection = Detect then
         return;
      end if;
      Self.Quirks_Detection := Detect;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Quirks_Detection;

   function Get_Quirks_Detection (Self : Html_View) return Boolean is (Self.Quirks_Detection);

   function Get_Refresh (Self : Html_View) return Adi.HTML_Refresh.Refresh is (Self.Refresh);

   function Get_Refresh (H : Html_View_Handle) return Adi.HTML_Refresh.Refresh is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then Adi.HTML_Refresh.No_Refresh else Html_View (Ptr.all).Refresh);
   end Get_Refresh;

   procedure Set_Quirks_Detection (H : Html_View_Handle; Detect : Boolean) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Quirks_Detection (Html_View (Ptr.all), Detect);
      end if;
   end Set_Quirks_Detection;

   function Get_Quirks_Detection (H : Html_View_Handle) return Boolean is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Ptr /= null and then Html_View (Ptr.all).Quirks_Detection;
   end Get_Quirks_Detection;

   function Statistics (Self : Html_View) return Html_Statistics is (Self.Stats);

   function Statistics (H : Html_View_Handle) return Html_Statistics is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then (others => <>) else Html_View (Ptr.all).Stats);
   end Statistics;

   procedure Clear (Self : in out Html_View) is
   begin
      Self.Source := Null_Unbounded_String;
      Self.Nodes.Clear;
      Self.Pseudo_Nodes.Clear;
      Self.Details.Clear;
      Self.Pressed_Summary := 0;
      Self.Mode := No_Quirks;
      Self.Refresh := Adi.HTML_Refresh.No_Refresh;
      Self.Body_Element := 0;
      Self.Link_Color := Opt_Text_Color.Unset;
      Self.Table_Hints.Clear;
      Self.Directions.Clear;
      Self.Bidi_Text := False;
      Self.Bidi_Dir := False;
      Self.Bidi_RTL_Seen := False;
      Self.Links.Clear;
      Drop_Image_Cache (Self);
      Self.Inline_Style_Cache.Clear;
      Load_Combined_CSS (Self, "");

      --  Everything derived from the document goes with it: the cached
      --  measurements would otherwise report the old size until another
      --  layout ran, and the offset would scroll an empty view.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Set_Scroll_Offset_Y (Self, 0.0);

      --  Styling belongs to whoever applied it, and stays.
      Mark_Dirty (Self);
   end Clear;

   procedure Set_Content_Scale
     (Self  : in out Html_View;
      Scale : Pixel_Type)
   is
      New_Scale : constant Pixel_Type := Pixel_Type'Max (0.01, Scale);
   begin
      if abs (Self.Content_Scale - New_Scale) <= 0.0001 then
         return;
      end if;

      Self.Content_Scale := New_Scale;
      Mark_Dirty (Self);
   end Set_Content_Scale;

   function Get_Content_Scale (Self : Html_View) return Pixel_Type is
   begin
      return Self.Content_Scale;
   end Get_Content_Scale;

   procedure Connect_Link_Click
     (Self : in out Html_View; CB : Link_Click_Callback)
   is
   begin
      Self.Link_Click.Connect (CB);
   end Connect_Link_Click;

   function Connect_Link_Click
     (Self : in out Html_View; CB : Link_Click_Callback)
      return Link_Click_Signals.Connection_Id
   is
   begin
      return Self.Link_Click.Connect (CB);
   end Connect_Link_Click;

   procedure Disconnect_Link_Click
     (Self : in out Html_View; Id : Link_Click_Signals.Connection_Id)
   is
   begin
      Self.Link_Click.Disconnect (Id);
   end Disconnect_Link_Click;

   procedure Set_On_Load_Asset
     (Self     : in out Html_View;
      Callback : Asset_Load_Callback)
   is
   begin
      Self.On_Load_Asset := Callback;
      Drop_Image_Cache (Self);
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Mark_Dirty (Self);
   end Set_On_Load_Asset;

   procedure Set_On_Load_Resource
     (Self     : in out Html_View;
      Callback : Resource_Load_Callback)
   is
   begin
      Self.On_Load_Resource := Callback;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_On_Load_Resource;

   --  The default sheet's text, and the same closed at its end, as a
   --  document's sheets are; its imports are not followed.
   procedure Set_Default_Text (Self : in out Html_View; CSS : String) is
      function No_Fetch (Reference, Media : String) return String is
         pragma Unreferenced (Reference, Media);
      begin
         return "";
      end No_Fetch;
      Spent  : Adi.CSS_Imports.Budget;
      Closed : Unbounded_String;
   begin
      Self.Default_CSS := To_Unbounded_String (CSS);
      if CSS'Length > 0 then
         Adi.CSS_Imports.Expand (CSS, "", No_Fetch'Access, Spent, Closed);
      end if;
      Self.Default_Closed := Closed;
      Self.Default_Queries := Adi.CSS_Media.Queries (To_String (Closed));
      Self.Default_Counted := False;
   end Set_Default_Text;

   procedure Set_Default_Stylesheet
     (Self : in out Html_View;
      Path : String)
   is
   begin
      if Path'Length = 0 then
         Set_Default_Text (Self, "");
      else
         begin
            Set_Default_Text (Self, Read_File (Path));
         exception
            when others =>
               Adi.Log.Error
                 ("Html_View: failed to read default stylesheet: " & Path);
               Set_Default_Text (Self, "");
         end;
      end if;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Default_Stylesheet;

   procedure Set_Default_Stylesheet_String
     (Self : in out Html_View;
      CSS  : String)
   is
   begin
      Set_Default_Text (Self, CSS);
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Default_Stylesheet_String;

   function Get_Default_Stylesheet (Self : Html_View) return String is
   begin
      return To_String (Self.Default_CSS);
   end Get_Default_Stylesheet;

   overriding procedure Build_Items (Self : in out Html_View) is
   begin
      Layout_And_Build (Self);
   end Build_Items;

   overriding procedure Layout (Self : in out Html_View) is
   begin
      null;
   end Layout;

   overriding function Measure_Content (Self : Html_View) return Size_2D is
      Main_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      --  Before Layout_And_Build has run this reports a stub, so the parent
      --  flex has something to assign; afterwards the document size.
      --  Scroll_Content_H is independent of the slot.
      W : constant Pixel_Type :=
        (if Self.Cached_Content_W > 0.0 then Self.Cached_Content_W
         else 320.0);
      H : constant Pixel_Type :=
        (if Self.Cached_Content_H > 0.0 then Self.Cached_Content_H
         else 120.0);
   begin
      return Outer_Size ((W, H), Main_Style);
   end Measure_Content;

   --  Opens or closes the details element whose shown summary is
   --  Summary: the document is styled and laid out again.
   procedure Toggle_Summary (Self : in out Html_View; Summary : Positive) is
      Details : constant Natural := Details_Of_Summary (Self, Summary);
   begin
      if Details = 0 then
         return;
      end if;
      Self.Details.Reference (Details).Open := not Self.Details.Element (Details).Open;
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Self.Cascades.Clear;
      Self.Generated_Current := False;
      Reset_Custom_Sets (Self);
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Toggle_Summary;

   overriding procedure On_Mouse_Down
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1)
   is
      pragma Unreferenced (Clicks);
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      if Button /= Left_Button then
         return;
      end if;

      if Handle_Scroll_Mouse_Down (Self, X, Y, Button) then
         return;
      end if;

      if Href'Length > 0 then
         Self.Pressed_Is_Link := True;
         Self.Pressed_Href := To_Unbounded_String (Href);
      else
         Self.Pressed_Is_Link := False;
         Self.Pressed_Href := Null_Unbounded_String;
      end if;

      Self.Active_Node := Link_Node_At (Self, X, Y);
      Self.Pressed_Summary :=
        (if Href'Length = 0 and then Self.Active_Node /= 0
           and then Details_Of_Summary (Self, Self.Active_Node) /= 0
         then Self.Active_Node else 0);
      if Self.Dynamic_Rules and then Self.Active_Node /= 0 then
         Mark_Dirty (Self);
      end if;
   end On_Mouse_Down;

   overriding procedure On_Mouse_Move
     (Self : in out Html_View;
      X, Y : Pixel_Type)
   is
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      Handle_Scroll_Mouse_Move (Self, X, Y);

      if Href /= To_String (Self.Hovered_Href) then
         Self.Hovered_Href := To_Unbounded_String (Href);
         Mark_Dirty (Self);
      end if;

      declare
         Node : constant Natural := Link_Node_At (Self, X, Y);
      begin
         if Node /= Self.Hovered_Node then
            Self.Hovered_Node := Node;
            Mark_Dirty (Self);
         end if;
      end;
   end On_Mouse_Move;

   overriding procedure On_Mouse_Up
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button)
   is
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      Handle_Scroll_Mouse_Up (Self, Button);

      if Button = Left_Button
        and then Self.Pressed_Is_Link
        and then Href'Length > 0
        and then Href = To_String (Self.Pressed_Href)
        and then Self.Link_Click.Subscriber_Count > 0
      then
         declare
            S_H : constant Html_View_Handle :=
              Try_As_Html_View (Get_Handle (Widget'Class (Self)));
            H : constant String := Href;
            procedure Call (CB : Link_Click_Callback) is
            begin CB (S_H, H); end Call;
            procedure Emit is new Link_Click_Signals.For_Each (Call);
         begin
            Emit (Self.Link_Click);
         end;
      elsif Button = Left_Button and then Self.Pressed_Is_Link then
         Adi.Log.Debug ("Html_View: link click did not resolve on mouse up");
      elsif Button = Left_Button and then Self.Pressed_Summary /= 0
        and then Href'Length = 0
        and then Link_Node_At (Self, X, Y) = Self.Pressed_Summary
      then
         Toggle_Summary (Self, Self.Pressed_Summary);
      end if;

      Self.Pressed_Is_Link := False;
      Self.Pressed_Summary := 0;
      Self.Pressed_Href := Null_Unbounded_String;
      if Self.Active_Node /= 0 then
         Self.Active_Node := 0;
         Mark_Dirty (Self);
      end if;
   end On_Mouse_Up;

end Adi.Widget.Html_View;
