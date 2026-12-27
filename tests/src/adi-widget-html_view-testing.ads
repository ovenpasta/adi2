--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles.Testing;
with Adi.Grid_Placement;

--  Instrumentation the tests need and applications do not.
package Adi.Widget.Html_View.Testing is

   --  How many times the document has been laid out. Scrolling, moving
   --  the widget and rebuilding it unchanged all leave this alone; a
   --  change to anything a layout depends on advances it by one. It is
   --  the only thing that separates a cache that hits from one that
   --  re-lays the document every frame, since both render alike.
   type Layout_Pass_Counter is mod 2 ** 32;

   function Layout_Pass_Count (H : Html_View_Handle) return Layout_Pass_Counter;

   --  The last layout of the whole document, in document space and
   --  regardless of the viewport: item 1 is a placeholder for the
   --  widget's own box.
   function Document_Item_Count (H : Html_View_Handle) return Natural;
   function Document_Item (H : Html_View_Handle; I : Positive) return Item;

   --  Widget item I; a text's box is its inline box, as tall as its line
   --  height, where the item's own is its font's content area.
   function Line_Item (H : Html_View_Handle; I : Positive) return Item;

   --  Selects from the first text node holding First, at it, to the end
   --  of Last in the first one from there holding it.
   procedure Select_Between (H : Html_View_Handle; First, Last : String);

   function Document_Link_Count (H : Html_View_Handle) return Natural;
   function Document_Link_Geometry
     (H : Html_View_Handle; I : Positive) return Rectangle;
   function Document_Link_Href (H : Html_View_Handle; I : Positive) return String;

   --  Custom property sets the last cascade made, the initial one with
   --  them.
   function Custom_Set_Count (H : Html_View_Handle) return Natural;

   --  The most characters, names and values, any of those sets holds.
   function Largest_Custom_Set (H : Html_View_Handle) return Natural;
   --  What all of them hold together.
   function Custom_Total_Bytes (H : Html_View_Handle) return Natural;
   --  What the view counts all of them as holding, and the first set's
   --  bytes, the initial one.
   function Counted_Custom_Total (H : Html_View_Handle) return Natural;
   function Initial_Custom_Bytes (H : Html_View_Handle) return Natural;
   --  The most properties any of them holds.
   function Largest_Custom_Set_Entries (H : Html_View_Handle) return Natural;

   --  Images the view holds: all of them, those it derived (inline SVGs
   --  and mask silhouettes), and the pixels of its silhouettes.
   function Image_Cache_Count (H : Html_View_Handle) return Natural;
   function Derived_Image_Count (H : Html_View_Handle) return Natural;
   function Mask_Pixel_Count (H : Html_View_Handle) return Natural;

   --  Declarations naming a var() kept read, by what they read once
   --  replaced.
   function Declaration_Cache_Count (H : Html_View_Handle) return Natural;

   --  The rules the last cascade gave the first element whose id
   --  attribute is Id; Found False when there is none, or it has no
   --  cascade. Id "" names the body element.
   function Element_Rules
     (H : Html_View_Handle; Id : String; Found : out Boolean)
      return Adi.CSS_Styles.Style_Rules;

   --  That element's style resolved down its ancestors from the root, as
   --  layout resolves it, before font sizes cascade. Id "" names the
   --  body element.
   function Element_Style
     (H : Html_View_Handle; Id : String; Found : out Boolean)
      return Adi.CSS_Styles.Resolved_Style;

   --  The body element's content, a line a node in document order,
   --  indented two spaces a level below body; with Whole, the document
   --  from the html element: an element as <name attributes>,
   --  an SVG element's name after svg:, a node inside an svg followed by
   --  " ^"; a text as its text in quotes; a line break as <br>. Nodes made
   --  for ::before and ::after are left out.
   function Document_Tree (H : Html_View_Handle; Whole : Boolean := False) return String;

   --  The document from the html element as html5lib's test files write
   --  one: a line a node or attribute, "| " and two spaces a level before
   --  it; <name>, <svg name>, the attributes by name, "text", text in a
   --  row joined.
   function Html5lib_Tree (H : Html_View_Handle) return String;

   --  The measurements the view keeps.
   function Kept_Trial_Count (H : Html_View_Handle) return Natural;

   --  The work meter (Document_Work_Factor). Who charges a pass, each in
   --  units of their own (Adi.Widget.Html_View.Work): the parser's
   --  entries read finding what a tag closes, and the nodes it makes;
   --  the cascades' matching; layout's nodes and measurements, and its runs
   --  of text; the float queries' steps.
   type Work_Phase_Name is
     (Parse_Share, Node_Share, Cascade_Share, Layout_Share, Run_Share, Float_Share);

   --  Whether the units below are counted and Set_Work_Budget is
   --  honoured: in development builds alone.
   function Counts_Work return Boolean;

   --  The units Phase charged in the last pass reading a document and
   --  in the last laying one out, one that ran out included; 0 outside
   --  a development build.
   function Load_Units (H : Html_View_Handle; Phase : Work_Phase_Name) return Long_Long_Integer;
   function Layout_Units (H : Html_View_Handle; Phase : Work_Phase_Name) return Long_Long_Integer;

   --  What a unit of Phase weighs in Load_Work and Layout_Work.
   function Work_Weight (Phase : Work_Phase_Name) return Long_Long_Integer;

   --  The size the document's budget was fixed from, and the budget
   --  (also Statistics.Work_Budget).
   function Work_Size (H : Html_View_Handle) return Long_Long_Integer;
   function Work_Budget (H : Html_View_Handle) return Long_Long_Integer;

   --  The budget of a document of Size (Min_Document_Work,
   --  Document_Work_Factor).
   function Size_Budget (Size : Long_Long_Integer) return Long_Long_Integer;

   --  Gives each pass over a document the view reads from now on Budget
   --  in place of what its size gives (0 for that), in development
   --  builds alone (Counts_Work): the failure document's among them.
   procedure Set_Work_Budget (H : Html_View_Handle; Budget : Long_Long_Integer);

   --  The most bytes of an img's alt text its fallback box lays out
   --  (Replaced.Max_Alt_Text_Bytes).
   function Max_Alt_Text_Bytes return Natural;

   --  The private limits the tests check (Adi.Widget.Html_View's).
   Max_Custom_Length, Max_Custom_Set_Bytes, Custom_Entry_Bytes,
   Max_Custom_Total_Bytes, Max_Pass_SVG_Added, Max_SVG_Text,
   Max_SVG_Text_Total, Max_Table_Span, Max_Table_Rows, Max_Table_Cells,
   Max_Grid_Row_Line, Max_Grid_Row_Spans, Max_Grid_Columns,
   Max_Bidi_Run_Pieces, Max_Indexed_Classes, Max_Indexed_Attributes : constant Natural;

   --  How many levels the deepest node is below the body element.
   function Tree_Depth (H : Html_View_Handle) return Natural;

   --  The source the K-th svg element outside any other is drawn from;
   --  "" when there are fewer.
   function Inline_SVG_Source (H : Html_View_Handle; K : Positive) return String;

   --  What the K-th svg element outside any other was last drawn from:
   --  its text written from its nodes, or its source as written; the
   --  colour its currentColor painted; and the image the view holds for
   --  them. "" and none when there are fewer, or it was not drawn.
   function Drawn_SVG_Source (H : Html_View_Handle; K : Positive) return String;
   function Drawn_SVG_Color (H : Html_View_Handle; K : Positive) return Adi.Core.Color_8;
   function Drawn_SVG_Image (H : Html_View_Handle; K : Positive) return Adi.Image.Image_Handle;
   --  Whether it was drawn from its nodes.
   function Drawn_From_Nodes (H : Html_View_Handle; K : Positive) return Boolean;
   --  The characters of the svgs' texts written from their nodes the
   --  view keeps.
   function SVG_Text_Bytes (H : Html_View_Handle) return Natural;

   --  The parser's foreign-content helpers (Markup's).
   function SVG_Tag_Name (Name : String) return String;
   function SVG_Attribute_Name (Name : String) return String;
   --  The namespace's image: NO_NAMESPACE, XLINK_NAMESPACE, ...
   function Foreign_Attribute_Namespace (Name : String) return String;
   function Breaks_Out (Name, Raw_Tag : String) return Boolean;
   procedure Read_Foreign_Tag
     (Raw_Tag      : String;
      Attributes   : out Unbounded_String;
      Self_Closing : out Boolean);

   --  Has the view raise Constraint_Error at Stage (its Test_Fault), in
   --  development builds: at the end of a parse, at the element whose id
   --  is "fault", or once the items of a document with nodes are drawn.
   --  No_Failure for none.
   procedure Set_Test_Fault (H : Html_View_Handle; Stage : Failure_Stage);

   --  The value arena of the view's document, opened if it has none
   --  (Document_Values); Global without a document.
   function Document_Arena (H : Html_View_Handle) return Adi.CSS_Styles.Testing.Arena;

   --  The value arena the view's document holds, not opening one: Global
   --  for none.
   function Open_Arena (H : Html_View_Handle) return Adi.CSS_Styles.Testing.Arena;

   --  Whether Tag's default slots (Cascade.Tag_Default_Slots) name a
   --  value in an arena.
   function Tag_Default_Names_Arena (Tag : String) return Boolean;

   --  Gives the I-th item the widget draws a geometry that is not a
   --  number: drawing it raises under the development profile's
   --  validity checks.
   procedure Corrupt_Item (H : Html_View_Handle; I : Positive);

private

   Max_Custom_Length      : constant Natural := Adi.Widget.Html_View.Max_Custom_Length;
   Max_Custom_Set_Bytes   : constant Natural := Adi.Widget.Html_View.Max_Custom_Set_Bytes;
   Custom_Entry_Bytes     : constant Natural := Adi.Widget.Html_View.Custom_Entry_Bytes;
   Max_Custom_Total_Bytes : constant Natural := Adi.Widget.Html_View.Max_Custom_Total_Bytes;
   Max_Pass_SVG_Added     : constant Natural := Adi.Widget.Html_View.Max_Pass_SVG_Added;
   Max_SVG_Text           : constant Natural := Adi.Widget.Html_View.Max_SVG_Text;
   Max_SVG_Text_Total     : constant Natural := Adi.Widget.Html_View.Max_SVG_Text_Total;
   Max_Table_Span         : constant Natural := Adi.Widget.Html_View.Max_Table_Span;
   Max_Table_Rows         : constant Natural := Adi.Widget.Html_View.Max_Table_Rows;
   Max_Table_Cells        : constant Natural := Adi.Widget.Html_View.Max_Table_Cells;
   Max_Grid_Row_Line      : constant Natural := Adi.Grid_Placement.Max_Grid_Row_Line;
   Max_Grid_Row_Spans     : constant Natural := Adi.Grid_Placement.Max_Grid_Row_Spans;
   Max_Grid_Columns       : constant Natural := Adi.Grid_Placement.Max_Grid_Columns;
   Max_Bidi_Run_Pieces    : constant Natural := Adi.Widget.Html_View.Max_Bidi_Run_Pieces;
   Max_Indexed_Classes    : constant Natural := Adi.Widget.Html_View.Max_Indexed_Classes;
   Max_Indexed_Attributes : constant Natural := Adi.Widget.Html_View.Max_Indexed_Attributes;

end Adi.Widget.Html_View.Testing;
