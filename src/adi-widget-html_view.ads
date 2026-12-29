--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  Some units only the private part uses are not "private with": GNAT-LLVM
--  for wasm32 loses sight of those past the first container there.
with Ada.Containers.Vectors;
with Ada.Finalization;
with Adi.Bidi.Algorithm;
with Adi.CSS_Parser;
with Adi.CSS_Styles;
with Adi.Font;
with Adi.HTML_Refresh;
with Adi.Image;
with Adi.SDL.Events;
private with Adi.CSS_Media;
with Adi.CSS_Styles.Rule_Pools;
private with Adi.HTML_Selectors;
private with Adi.Value_Arenas;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Ordered_Maps;
private with Interfaces;
with Ada.Strings.Hash;
with Adi.Signal;

package Adi.Widget.Html_View is

   ----------------------------------------------------------------------
   --  Limits: those Statistics and Work_Exhausted report against, and the
   --  depth the stack must hold; the rest are private. Listed in
   --  docs/limits.md.
   ----------------------------------------------------------------------

   --  Elements open at once: one past it is not opened.
   Max_Depth : constant := 256;
   --  Nodes the parser makes of a document: at it, it stops reading.
   Max_Document_Nodes : constant := 2 ** 18;
   --  Characters one block hands the bidi algorithm: past it, the block
   --  is laid out unreordered.
   Max_Bidi_Block_Characters : constant := 2 ** 19;
   --  Items a reordered line keeps for box fragments past each box's
   --  first: a fragment left without one is not drawn.
   Max_Bidi_Line_Slots : constant := 1024;
   --  Work one pass over the document may do, Document_Work_Factor times
   --  its size and Min_Document_Work at least: past it, Work_Exhausted.
   Min_Document_Work    : constant := 2 ** 27;
   Document_Work_Factor : constant := 2 ** 17;

   type Html_View is new Widget with private;

   --  How the doctype has the document rendered, as HTML decides it
   --  when parsing: no doctype, or a legacy one, is Quirks; the
   --  transitional and frameset ones Limited_Quirks. Only a view that
   --  detects it (Set_Quirks_Detection) reads it from the doctype;
   --  any other renders every document as No_Quirks.
   type Document_Mode is (No_Quirks, Limited_Quirks, Quirks);

   --  Typed handle
   type Html_View_Handle is private;
   Null_Html_View_Handle : constant Html_View_Handle;

   type Link_Click_Callback is access procedure
     (Self : Html_View_Handle;
      Href : String);

   package Link_Click_Signals is new Adi.Signal (Link_Click_Callback, null);

   --  Obsolescent: Asset_Result_Callback replaces it. A valid handle is
   --  Available, any other Pending; it cannot say an image failed.
   type Asset_Load_Callback is access function
     (Self : Html_View_Handle;
      URI  : String) return Adi.Image.Image_Handle
   with Obsolescent => "use Asset_Result_Callback";

   --  What an asset callback answers for an image: Available, the image;
   --  Pending, on its way (the view asks again after Assets_Changed);
   --  Failed, it will not come. Asset_Load_Callback answers Available
   --  with a valid handle, else Pending. Available with a handle that is
   --  not valid is Pending.
   type Asset_State is (Available, Pending, Failed);

   type Asset_Result (State : Asset_State := Pending) is record
      case State is
         when Available => Image : Adi.Image.Image_Handle;
         when others    => null;
      end case;
   end record;

   --  The asset callback. Answer Available with a view of an image the
   --  callback keeps an owner for: the view takes a handle, which keeps
   --  nothing, so loading into a local owner and returning its handle
   --  yields one already stale by the time the view draws.
   --
   --  The view caches what it is given, and asks again for an entry
   --  whose image has since been released -- so an owner may be let go
   --  and the image reloaded on the next request.
   type Asset_Result_Callback is access function
     (Self : Html_View_Handle;
      URI  : String) return Asset_Result;

   type Resource_Load_Callback is access function
     (Self : Html_View_Handle;
      URI  : String) return String;

   --  Construction
   function Create_Handle return Html_View_Handle;

   --  Handle bridge
   function To_Widget_Handle (H : Html_View_Handle) return Widget_Handle;
   function Try_As_Html_View (H : Widget_Handle) return Html_View_Handle;
   function Is_Valid (H : Html_View_Handle) return Boolean;
   function "+" (H : Html_View_Handle) return Widget_Handle;
   procedure Set_Part_Styles
     (H : Html_View_Handle; Styles : Part_Style_Array);

   --  Widget methods

   --  Set_HTML and Clear drop the document whole: the view has no items
   --  until its next layout, and the styles an Item kept from the old
   --  document names read their gradients, paints, dash lists, grid
   --  lines and calc() lengths as none (after about a thousand
   --  navigations, possibly as a later document's values).
   procedure Set_HTML
     (Self   : in out Html_View;
      Source : String);
   function Get_HTML (Self : Html_View) return String;

   --  The mode of the document Set_HTML last parsed: No_Quirks without
   --  a document or without detection.
   function Get_Document_Mode (Self : Html_View) return Document_Mode;

   --  Whether the view reads the document mode from the doctype, as a
   --  browser does; off at first. Changing it parses the document again.
   procedure Set_Quirks_Detection (Self : in out Html_View; Detect : Boolean);
   function Get_Quirks_Detection (Self : Html_View) return Boolean;

   --  The refresh the document Set_HTML last parsed declares: its first
   --  <meta http-equiv="refresh"> whose content parses, one inside
   --  <noscript> included, as scripts never run. The view does not act
   --  on it; No_Refresh without one.
   function Get_Refresh (Self : Html_View) return Adi.HTML_Refresh.Refresh;

   --  What the document and its last layout cost, for development
   --  tools: Adi.MCP's html_stats reports it.
   type Html_Statistics is record
      --  The document's nodes as Max_Document_Nodes counts them: html,
      --  head and body among them.
      Nodes        : Natural := 0;
      Sheet_Rules  : Natural := 0;
      --  Rules the sheets held past Adi.CSS_Parser.Max_Document_Rules,
      --  left out.
      Dropped_Rules : Natural := 0;
      --  The last document's tree, without its style; the last style
      --  load, reading the CSS and filing its rules; the last layout,
      --  and the part of it computing cascades; the last emission of
      --  its items.
      Parse_Time   : Duration := 0.0;
      Style_Time   : Duration := 0.0;
      Layout_Time  : Duration := 0.0;
      Cascade_Time : Duration := 0.0;
      Emit_Time    : Duration := 0.0;
      --  In the last layout: cascades computed, the trial layouts that
      --  measured content, and the texts the font measured, with what it
      --  took; a text whose size the document kept counts in neither.
      Cascades     : Natural := 0;
      Trials       : Natural := 0;
      Text_Measures : Natural := 0;
      Text_Time    : Duration := 0.0;
      --  Layouts since the view was made.
      Layouts      : Natural := 0;
      --  The work of the last pass reading a document and of the last
      --  laying one out, one that ran out included; and the work each
      --  pass over the document shown may do (Document_Work_Factor):
      --  after a failure, the failure document's. Clear keeps the first
      --  two, as it keeps Nodes.
      Load_Work    : Long_Long_Integer := 0;
      Layout_Work  : Long_Long_Integer := 0;
      Work_Budget  : Long_Long_Integer := 0;
      --  In the last layout: blocks whose lines were reordered for bidi,
      --  blocks past Max_Bidi_Block_Characters laid out unreordered, and
      --  box fragments not drawn past Max_Bidi_Line_Slots.
      Bidi_Blocks      : Natural := 0;
      Bidi_Unordered   : Natural := 0;
      Bidi_Undrawn     : Natural := 0;
      --  The style values the document holds in stores of its own: the
      --  bytes they are charged, within the arena's budget
      --  (docs/limits.md), and the refusals past that, each dropping the
      --  declaration that named the value: a value asked for again is
      --  counted again. Its resolved styles below are among them.
      Value_Bytes    : Natural := 0;
      Values_Refused : Natural := 0;
      --  The document's resolved styles, held in a region of their own
      --  and charged to the same budget (Value_Bytes; a style refused is
      --  drawn in the default style and counted in Values_Refused): the
      --  entries, and the bytes of the blocks they sit in.
      Resolved_Entries : Natural := 0;
      Resolved_Bytes   : Natural := 0;
   end record;

   function Statistics (Self : Html_View) return Html_Statistics;
   function Statistics (H : Html_View_Handle) return Html_Statistics;
   procedure Clear (Self : in out Html_View);

   --  Puts what a link's #Id names at the view's top from the next layout
   --  on, until the view is scrolled otherwise; False if the document has
   --  none. docs/html_view_spec.md, Scrolling to an element, has the
   --  rules. Document_Busy as for Set_HTML.
   function Scroll_To_Id (Self : in out Html_View; Id : String) return Boolean;

   procedure Set_Content_Scale
     (Self  : in out Html_View;
      Scale : Pixel_Type);
   function Get_Content_Scale (Self : Html_View) return Pixel_Type;

   ----------------------------------------------------------------------
   --  Document failures
   ----------------------------------------------------------------------

   --  Where a document failed: reading it (Set_HTML, and the setters
   --  that read it again), laying it out, or drawing it.
   type Failure_Stage is (No_Failure, Loading, Laying_Out, Drawing);

   --  The exception a document failed with.
   type Failure_Report is record
      Stage   : Failure_Stage := No_Failure;
      Name    : Unbounded_String;
      Message : Unbounded_String;
   end record;

   --  What the view does when reading, styling, laying out or drawing
   --  its document raises. Either way it first drops the document whole
   --  (its tree, sheets, cascade, caches, measurements and layout) and
   --  is ready for the next one; its settings and connections stay.
   --  Contain then records the failure (Last_Failure), logs it
   --  (Adi.Log.Error, development builds only), shows the failure
   --  document (Set_Failure_HTML) and queues Failure. Propagate raises the exception again, for tests and
   --  for applications a failure should stop. An exception from an
   --  application's asset or resource callback is raised again under
   --  either policy, but for Storage_Error, which the document's depth
   --  may have caused. A stack overflow mostly reaches the view as
   --  Program_Error, raised by finalization the overflow left no room
   --  for, rather than Storage_Error; on macOS (arm64) it reaches no
   --  handler and ends the program.
   type Failure_Policy is (Contain, Propagate);

   --  Raised by Set_HTML, Clear, the setters that read the document
   --  again (quirks detection, the resource and asset callbacks, the
   --  default sheet) and Build_Items when called while the view reads,
   --  lays out or draws its document: from one of its own asset or
   --  resource callbacks. A new document is set from such a callback
   --  through Adi.Dispatch.
   Document_Busy : exception;

   --  What a pass over a document raises once its work passes the
   --  budget (Document_Work_Factor): the document fails as for any other
   --  exception.
   Work_Exhausted : exception;

   --  The policy of a view made from now on, Contain at first.
   procedure Set_Default_Failure_Policy (Policy : Failure_Policy);

   procedure Set_Failure_Policy (Self : in out Html_View; Policy : Failure_Policy);
   function Get_Failure_Policy (Self : Html_View) return Failure_Policy;

   --  The document shown in place of one that failed, under Contain:
   --  none (an empty view) at first. Get_HTML then returns it. One that
   --  fails too, at any stage, leaves the view empty until the next
   --  Set_HTML, Clear or Set_Failure_HTML.
   procedure Set_Failure_HTML (Self : in out Html_View; Source : String);
   function Get_Failure_HTML (Self : Html_View) return String;

   --  How the document last failed; Stage No_Failure when the document
   --  shown has not. Set_HTML and Clear reset it.
   function Last_Failure (Self : Html_View) return Failure_Report;

   --  Emitted under Contain for each failure, through Adi.Dispatch: at
   --  the start of the next frame under Adi.App.Run, or when the
   --  application calls Adi.Dispatch.Drain. It runs outside the view's
   --  work, so a handler may set a new document or destroy the view; an
   --  exception it raises propagates from Drain, the reports after it
   --  dropped. A
   --  release build logs nothing (Adi.Log writes in development only):
   --  an application that wants to know reads Last_Failure or connects
   --  here.
   type Failure_Callback is access procedure
     (Self    : Html_View_Handle;
      Failure : Failure_Report);

   package Failure_Signals is new Adi.Signal (Failure_Callback, null);

   procedure Connect_Failure
     (Self : in out Html_View; CB : Failure_Callback);
   function Connect_Failure
     (Self : in out Html_View; CB : Failure_Callback)
      return Failure_Signals.Connection_Id;
   procedure Disconnect_Failure
     (Self : in out Html_View; Id : Failure_Signals.Connection_Id);

   procedure Connect_Link_Click
     (Self : in out Html_View; CB : Link_Click_Callback);
   function Connect_Link_Click
     (Self : in out Html_View; CB : Link_Click_Callback)
      return Link_Click_Signals.Connection_Id;
   procedure Disconnect_Link_Click
     (Self : in out Html_View; Id : Link_Click_Signals.Connection_Id);

   --  The href, as the document writes it, of the link a click at (X, Y)
   --  would press, in the last layout; "" where there is none. (X, Y) is
   --  in the space of On_Mouse_Down and Get_Geometry: a window point is
   --  moved there by undoing Adi.Window.To_Window_Space.
   function Link_At (Self : Html_View; X, Y : Pixel_Type) return String;

   --  The asset callback: one is in force at a time, the last set, so
   --  setting either replaces the other; null clears both.
   procedure Set_On_Load_Asset_Result
     (Self     : in out Html_View;
      Callback : Asset_Result_Callback);

   --  Obsolescent: Set_On_Load_Asset_Result replaces it.
   procedure Set_On_Load_Asset
     (Self     : in out Html_View;
      Callback : Asset_Load_Callback)
   with Obsolescent => "use Set_On_Load_Asset_Result";

   procedure Set_On_Load_Resource
     (Self     : in out Html_View;
      Callback : Resource_Load_Callback);

   --  Lays the document out again on the next frame, asking the asset
   --  callback again for every image it answered with none: for images
   --  that arrive after the page, as a fetch completes. The document,
   --  its scroll position and the images it has stay as they are.
   procedure Assets_Changed (Self : in out Html_View);

   procedure Set_Default_Stylesheet
     (Self : in out Html_View;
      Path : String);
   procedure Set_Default_Stylesheet_String
     (Self : in out Html_View;
      CSS  : String);
   function Get_Default_Stylesheet (Self : Html_View) return String;

   --  Handle methods
   procedure Set_HTML (H : Html_View_Handle; Source : String);
   function  Get_HTML (H : Html_View_Handle) return String;
   function  Get_Document_Mode (H : Html_View_Handle) return Document_Mode;
   procedure Set_Quirks_Detection (H : Html_View_Handle; Detect : Boolean);
   function  Get_Quirks_Detection (H : Html_View_Handle) return Boolean;
   function  Get_Refresh (H : Html_View_Handle) return Adi.HTML_Refresh.Refresh;
   procedure Clear (H : Html_View_Handle);
   function  Scroll_To_Id (H : Html_View_Handle; Id : String) return Boolean;
   procedure Set_Content_Scale (H : Html_View_Handle; Scale : Pixel_Type);
   function  Get_Content_Scale (H : Html_View_Handle) return Pixel_Type;
   procedure Connect_Link_Click
     (H : Html_View_Handle; CB : Link_Click_Callback);
   function  Connect_Link_Click
     (H : Html_View_Handle; CB : Link_Click_Callback)
      return Link_Click_Signals.Connection_Id;
   procedure Disconnect_Link_Click
     (H : Html_View_Handle; Id : Link_Click_Signals.Connection_Id);
   function  Link_At (H : Html_View_Handle; X, Y : Pixel_Type) return String;
   procedure Set_On_Load_Asset
     (H : Html_View_Handle; Callback : Asset_Load_Callback)
   with Obsolescent => "use Set_On_Load_Asset_Result";
   procedure Set_On_Load_Asset_Result
     (H : Html_View_Handle; Callback : Asset_Result_Callback);
   procedure Set_On_Load_Resource
     (H : Html_View_Handle; Callback : Resource_Load_Callback);
   procedure Assets_Changed (H : Html_View_Handle);
   procedure Set_Default_Stylesheet
     (H : Html_View_Handle; Path : String);
   procedure Set_Default_Stylesheet_String
     (H : Html_View_Handle; CSS : String);
   function  Get_Default_Stylesheet (H : Html_View_Handle) return String;
   procedure Set_Failure_Policy (H : Html_View_Handle; Policy : Failure_Policy);
   function  Get_Failure_Policy (H : Html_View_Handle) return Failure_Policy;
   procedure Set_Failure_HTML (H : Html_View_Handle; Source : String);
   function  Get_Failure_HTML (H : Html_View_Handle) return String;
   function  Last_Failure (H : Html_View_Handle) return Failure_Report;
   procedure Connect_Failure (H : Html_View_Handle; CB : Failure_Callback);
   function  Connect_Failure
     (H : Html_View_Handle; CB : Failure_Callback)
      return Failure_Signals.Connection_Id;
   procedure Disconnect_Failure
     (H : Html_View_Handle; Id : Failure_Signals.Connection_Id);

   --  Selects the whole document: the selection lasts until the document
   --  is read again or replaced. Document_Busy as for Set_HTML.
   procedure Select_All (H : Html_View_Handle);
   --  The selected text as the last layout shows it, as plain text; ""
   --  without a selection. Document_Busy as for Set_HTML.
   function Selected_Text (H : Html_View_Handle) return String;
   --  Where Find goes: Find_Here to the first match from the selection's
   --  start on, for text being typed; the others to the match after or
   --  before the selection.
   type Find_Step is (Find_Here, Find_Next, Find_Previous);
   --  Selects a match of Text, whatever the case, in the text Selected_Text
   --  reads, and scrolls to it. Goes around at the ends; without a
   --  selection, starts from the top of what the view shows. False, with
   --  nothing selected, when there is no match or Text is "".
   --  docs/html_view_spec.md, Selection, has the rules. Document_Busy as
   --  for Set_HTML.
   function Find
     (H : Html_View_Handle; Text : String; Step : Find_Step := Find_Here) return Boolean;
   --  Whether text can be selected and copied; True at first. While it
   --  cannot, only Find selects: the pointer only follows links and opens
   --  details, and Select_All does nothing. Document_Busy as for Set_HTML.
   procedure Set_Selectable (H : Html_View_Handle; Value : Boolean);
   function Is_Selectable (H : Html_View_Handle) return Boolean;

   overriding procedure Build_Items (Self : in out Html_View);
   overriding procedure Render_Content
     (Self : in out Html_View;
      Ctx  : in out Render_Context;
      Area : Rectangle);
   overriding procedure Layout (Self : in out Html_View);
   overriding function Measure_Content (Self : Html_View) return Size_2D;

   overriding procedure On_Mouse_Down
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1);
   overriding procedure On_Mouse_Move
     (Self : in out Html_View;
      X, Y : Pixel_Type);
   overriding procedure On_Mouse_Up
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button);

   --  Selecting past its top or bottom, a view that scrolls does.
   overriding procedure On_Tick (Self : in out Html_View; DT : Duration);

   overriding function Selects_Word_On_Long_Press (Self : Html_View) return Boolean;
   --  Selects the word, and activates no link or summary.
   overriding procedure On_Long_Press (Self : in out Html_View; X, Y : Pixel_Type);

   --  Ctrl+A selects all, Ctrl+C copies the selected text; Enter
   --  activates the focused link, and Enter or Space the focused summary.
   overriding procedure On_Key_Down
     (Self     : in out Html_View;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean);
   overriding function Takes_Key
     (Self     : Html_View;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod) return Boolean;

private
   ----------------------------------------------------------------------
   --  Limits an application has no use for. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  A custom property's resolved value, and the references and
   --  fallbacks one resolution nests: past either, invalid.
   Max_Custom_Length : constant := Adi.CSS_Parser.Max_Var_Length;
   Max_Custom_Depth  : constant := 64;
   --  Bytes one element's custom-property set holds, each property
   --  counted Custom_Entry_Bytes more: past it, a value is invalid.
   Max_Custom_Set_Bytes : constant := 2 ** 20;
   Custom_Entry_Bytes   : constant := 64;
   --  Bytes all of a document's sets hold: past it, an element's custom
   --  declarations are not applied.
   Max_Custom_Total_Bytes : constant := 32 * 2 ** 20;
   --  Declarations naming a var() kept read, and their keys' bytes: past
   --  either, all are forgotten.
   Max_Declarations      : constant := 4096;
   Max_Declaration_Bytes : constant := 4 * 2 ** 20;

   --  Derived images (inline SVGs, mask silhouettes, background
   --  layers):
   --  past it, unused ones go, then a new one draws nothing.
   Max_Derived_Images : constant := 512;
   --  Inline SVG source one layout parses: past it, an svg draws nothing.
   Max_Pass_SVG_Bytes : constant := 8 * 2 ** 20;
   --  What svgs drawn from their nodes add in one layout, one svg's text
   --  written, all texts kept: past any, an svg is drawn from its source.
   Max_Pass_SVG_Added : constant := 8 * 2 ** 20;
   Max_SVG_Text       : constant := 8 * 2 ** 20;
   Max_SVG_Text_Total : constant := 32 * 2 ** 20;
   --  Pixels mask silhouettes and background layers hold: past it, a new
   --  mask draws nothing (a layer: Images.Painted_Layers).
   Max_Mask_Pixels : constant := 32 * 2 ** 20;
   --  A mask's and a background image's drawn width and height: larger
   --  is drawn at this.
   Max_Mask_Extent : constant := 1.0E6;

   --  A cell's span, a table's columns, rows and grid cells, columns a
   --  rowspan adds: past them a span is cut, a cell dropped, a row not
   --  laid out, columns fewer.
   Max_Table_Span      : constant := 256;
   Max_Table_Columns   : constant := 1024;
   Max_Table_Rows      : constant := 65_536;
   Max_Table_Cells     : constant := 4 * 2 ** 20;
   Max_Rowspan_Columns : constant := 64;

   --  A presentational attribute's length: larger is read as this.
   Max_Attribute_Value : constant := 1.0E7;
   --  Characters of a legacy colour value read: the rest is ignored.
   Max_Legacy_Color_Length : constant := 128;

   --  Controls opened again after a paragraph break: deeper ones are
   --  left out.
   Max_Bidi_Reopened : constant := Adi.Bidi.Algorithm.Max_Depth;
   --  Pieces a text run is split into: the last takes the rest.
   Max_Bidi_Run_Pieces : constant := 256;

   --  Measurements a view keeps: past it, a new one is not kept.
   Max_Kept_Trials : constant := 2 ** 18;

   --  Classes and attributes the cascades index, and the bytes of their
   --  names: an element past any is matched by reading its tag's text.
   Max_Indexed_Classes    : constant := 2 ** 20;
   Max_Indexed_Attributes : constant := 2 ** 20;
   Max_Indexed_Name_Bytes : constant := 2 ** 22;

   type Node_Kind is (Element_Node, Text_Node);

   type Element_Attributes is record
      Id_Attr    : Unbounded_String := Null_Unbounded_String;
      Class_Attr : Unbounded_String := Null_Unbounded_String;
      Style_Attr : Unbounded_String := Null_Unbounded_String;
      Href_Attr  : Unbounded_String := Null_Unbounded_String;
      Src_Attr   : Unbounded_String := Null_Unbounded_String;
      Alt_Attr   : Unbounded_String := Null_Unbounded_String;
      Value_Attr : Unbounded_String := Null_Unbounded_String;
      Start_Attr : Unbounded_String := Null_Unbounded_String;
      Width_Attr : Unbounded_String := Null_Unbounded_String;
      Height_Attr : Unbounded_String := Null_Unbounded_String;
      --  An svg element outside any other: the source its image is drawn
      --  from, its start tag to its end, closed if it ended otherwise.
      Svg_Source_Attr : Unbounded_String := Null_Unbounded_String;
      --  The start tag's text after its name, for attribute selectors;
      --  an SVG element's as Markup.Read_Foreign_Tag writes it.
      Raw_Attrs  : Unbounded_String := Null_Unbounded_String;
   end record;

   package Node_Index_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Natural);

   --  An element's namespace, as HTML's parser gives it; MathML is read
   --  as HTML.
   type Node_Namespace is (HTML_Namespace, SVG_Namespace);

   type Node (Kind : Node_Kind := Text_Node) is record
      Parent : Natural := 0;
      --  The index among its parent's children, or 0.
      Position : Natural := 0;
      --  A ::before or ::after, or what it holds: made for a layout, at
      --  the end of the nodes, and in no element's children. Its element
      --  is its Parent.
      Generated : Boolean := False;
      --  An element's namespace; HTML for text.
      Namespace : Node_Namespace := HTML_Namespace;
      --  Inside an svg element: its SVG content, and the HTML of its
      --  integration points. The svg draws it as part of its image; the
      --  view lays out, styles and reads as text none of it.
      In_SVG : Boolean := False;
      case Kind is
         when Element_Node =>
            Tag_Name : Unbounded_String := Null_Unbounded_String;
            Attrs    : Element_Attributes;
            Children : Node_Index_Vectors.Vector;
         when Text_Node =>
            Text : Unbounded_String := Null_Unbounded_String;
      end case;
   end record;

   package Node_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Node);

   --  An element's dir attribute, read as HTML reads it: ltr, rtl or
   --  auto (case-insensitive), anything else as none. A bdi without one
   --  is auto.
   type Dir_Attribute is (Dir_None, Dir_Is_LTR, Dir_Is_RTL, Dir_Auto);

   --  A node's directionality, and the dir attribute that gave it.
   type Node_Direction is record
      Attribute : Dir_Attribute := Dir_None;
      RTL       : Boolean := False;
   end record;

   package Direction_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Node_Direction);

   type Link_Fragment is record
      Geometry : Rectangle := (0.0, 0.0, 0.0, 0.0);
      Href     : Unbounded_String := Null_Unbounded_String;
      --  The a element the fragment is part of; or, with no Href, the
      --  shown summary of a details element whose box it is.
      Node     : Natural := 0;
      --  Drawn invisible: visibility hidden, or no opacity. It answers
      --  no click.
      Hidden   : Boolean := False;
      --  While it is laid out: the panel item whose box it is, 0 for one
      --  with a box of its own.
      Panel    : Natural := 0;
   end record;

   package Link_Fragment_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Link_Fragment);

   --  Counts document layout passes. Wraps rather than raising; only
   --  differences between two readings mean anything, and they are read
   --  through Adi.Widget.Html_View.Testing.
   type Pass_Count is mod 2 ** 32;

   --  Two kinds of image reach this cache. One the view derived itself,
   --  from an inline <svg> or as a mask's silhouette, and must end; one
   --  it was handed by the asset callback or the asset cache, which
   --  belongs to whoever handed it over. Own holds an image only in the
   --  first case, and is what tells them apart when the cache is
   --  dropped. A derived one keeps the layout pass that last used it,
   --  and a silhouette the pixels it holds.
   type Cached_Image is record
      Src    : Unbounded_String := Null_Unbounded_String;
      Img    : Adi.Image.Image_Handle := Adi.Image.Null_Image_Handle;
      Own    : Adi.Image.Image_Owner := Adi.Image.Null_Image_Owner;
      Used   : Pass_Count := 0;
      Pixels : Natural := 0;
   end record;

   package Cached_Image_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Cached_Image);

   --  Where each source is in the image cache.
   package Image_Index_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => Positive,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");

   --  Rules and Important are spans of the view's Inline_Slots.
   type Inline_Style_Cache_Entry is record
      Rules       : Adi.CSS_Styles.Rule_Pools.Rule_Span := Adi.CSS_Styles.Rule_Pools.Empty_Span;
      --  Its !important declarations, which win over every rule.
      Important   : Adi.CSS_Styles.Rule_Pools.Rule_Span := Adi.CSS_Styles.Rule_Pools.Empty_Span;
      --  Its custom properties, and its declarations naming a var(),
      --  normal and !important.
      Customs, Important_Customs : Adi.CSS_Parser.Declaration_Vectors.Vector;
      Pending, Important_Pending : Adi.CSS_Parser.Declaration_Vectors.Vector;
   end record;

   --  By the attribute's text, trimmed: a page may write thousands.
   package Inline_Style_Cache_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Inline_Style_Cache_Entry,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   --  A place in the document: before byte Offset of text node Node, or
   --  another node, at 1. Node 0: none.
   type Text_Position is record
      Node   : Natural := 0;
      Offset : Positive := 1;
   end record;

   type Text_Selection is record
      First, Last : Text_Position;
   end record;

   --  What the left button held down on the document does: nothing yet,
   --  so that its release clicks; or select, up to the pointer.
   type Pointer_Gesture is (No_Gesture, Press_Held, Drag_Selecting);

   --  Whether the node Tab goes on from has the focus, and whether
   --  :focus-visible shows it, as when the keyboard put it there.
   type Focus_State is (Not_Focused, Focused, Focused_Visibly);

   --  The element in each state a selector can ask of one, 0 for none and
   --  where no rule of the sheet selects on the state.
   type State_Nodes is array (Adi.HTML_Selectors.Dynamic_State) of Natural;
   type State_Flags is array (Adi.HTML_Selectors.Dynamic_State) of Boolean;

   --  A piece of a text node, Length bytes from Start, Spaced_Words after
   --  a collapsed space; a collapsed space apart from any; or a br or
   --  preserved newline. The last two have no Length. One item draws a
   --  run, or none: spaces a line wrapped at are in the text all the same.
   type Run_Kind is (Words, Spaced_Words, Collapsed_Space, Line_Break);

   --  The bytes of a hyphen drawn after a soft one, 0 for none.
   type Hyphen_Length is range 0 .. 3 with Size => 8;

   type Text_Run is record
      Start  : Text_Position;
      Length : Natural := 0;
      Kind   : Run_Kind := Words;
      --  The one its item's text ends with, the line broken there.
      Hyphen : Hyphen_Length := 0;
      --  How far the line reaches over its item's top and under its
      --  bottom, negative inside it.
      Above, Below : Pixel_Type := 0.0;
   end record;

   package Text_Run_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Text_Run);

   --  How an element, as laid out, parts its text from the text around
   --  it: a block on lines of its own, a p with a blank line too, a
   --  table's row and cell from the ones before.
   type Text_Break is (No_Break, Block_Break, Paragraph_Break, Row_Break, Cell_Break);

   package Text_Break_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Text_Break);

   package Pixel_Vectors is new Ada.Containers.Vectors (Positive, Pixel_Type);

   --  Where an element Scroll_To_Id may name was laid out: the item its
   --  box, or the first thing in it or after it, is; and once the layout
   --  is final, that item's top, or its captions' for a table.
   type Target_Place is record
      Node, Item : Positive;
      Y          : Pixel_Type := 0.0;
   end record;

   package Target_Place_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Target_Place);

   --  What one layout pass decided, before any of it reaches the
   --  widget. Item is the buffer: entries come from Make_* and so carry
   --  null renderer caches, and this vector is never rendered -- only
   --  copies emitted into Self.Items are.
   type Document_Layout is record
      Items      : Items_List.Vector;
      Links      : Link_Fragment_Vectors.Vector;
      --  The document's own text drawn, in the order laid out, which an
      --  item's Source indexes; and each parsed node's Text_Break.
      Runs        : Text_Run_Vectors.Vector;
      Text_Breaks : Text_Break_Vectors.Vector;
      --  The elements with an id, and every a, with a box.
      Targets     : Target_Place_Vectors.Vector;
      Content_W  : Pixel_Type := 0.0;
      Content_H  : Pixel_Type := 0.0;
      Scroll_H   : Pixel_Type := 0.0;
      Viewport_H : Pixel_Type := 0.0;
      --  What the canvas's background images are placed in: the root
      --  element's padding box (CSS Backgrounds 3 2.11.1); and what rem
      --  is of.
      Canvas_Area  : Rectangle := (0.0, 0.0, 0.0, 0.0);
      --  The padding widths of the inline boxes broken over lines, their
      --  pieces end to end.
      Strips       : Pixel_Vectors.Vector;
      Root_Font_Px : Pixel_Type := 0.0;
      --  False when the widget had no visible area to lay out in.
      Sized      : Boolean := False;
   end record;

   --  Everything a layout depends on. Position and scroll are absent by
   --  construction: the layout is in document space and emission places
   --  it. The numeric scales are compared by value; the two generations
   --  cover changes that leave every value here standing.
   --  Wraps rather than raising, as the font counter does: only
   --  equality matters here.
   type Document_Generation is mod 2 ** 32;

   type Cache_Key is record
      Valid       : Boolean := False;
      Doc_Gen     : Document_Generation := 0;
      Font_Gen    : Adi.Font.Font_Generation := 0;
      --  The resolved-style store's generation. The cached items hold
      --  their styles by handle: in the document's region, which a
      --  Collect leaves alone, but in the store for a document laid out
      --  without an arena (none open yet, or every number taken), and a
      --  Collect that cleared leaves those naming nothing; emitting them
      --  again would draw the default style. So the layout is rebuilt on
      --  the difference, as it is for the main and text styles below.
      Store_Gen   : Natural := 0;
      Content_W   : Pixel_Type := 0.0;
      Content_H   : Pixel_Type := 0.0;
      DIP_Scale   : Pixel_Type := 0.0;
      UI_Scale    : Pixel_Type := 0.0;
      Text_Scale  : Pixel_Type := 0.0;
      HTML_Scale  : Pixel_Type := 0.0;
      Px_To_Dip   : Boolean := False;
      Root_Font   : Adi.CSS_Styles.Length_Value :=
        Adi.CSS_Styles.Default_Font_Size;
      --  The main and text parts' styles by handle: within one
      --  Store_Gen, equal handles are equal styles.
      Main_Style  : Adi.Resolved_Styles.Resolved_Handle;
      Text_Style  : Adi.Resolved_Styles.Resolved_Handle;
      States      : State_Nodes := [others => 0];
   end record;

   --  How a layout measures an item: as laid out, or for its narrowest
   --  or widest content.
   type Sizing_Mode is (Normal_Sizing, Min_Content_Sizing, Max_Content_Sizing);

   --  A measurement of an item: the node, how and at what width (in
   --  sixty-fourths of a pixel; zero for the width-free modes), what
   --  its percentages are of across and down (the definite height it
   --  is measured in, -1 while that is auto or none is), whether its own
   --  declared height is passed over for auto, and, when the node is a
   --  table measured passing over its captions or one of those
   --  captions, that table.
   type Trial_Key is record
      Node        : Positive;
      Sizing      : Sizing_Mode;
      Width       : Interfaces.Integer_64;
      Base        : Interfaces.Integer_64;
      Of_H        : Interfaces.Integer_64;
      Auto_H      : Boolean;
      Captionless : Natural;
   end record;

   use type Interfaces.Integer_64;

   function "<" (L, R : Trial_Key) return Boolean is
     (if L.Node /= R.Node then L.Node < R.Node
      elsif L.Sizing /= R.Sizing then L.Sizing < R.Sizing
      elsif L.Width /= R.Width then L.Width < R.Width
      elsif L.Base /= R.Base then L.Base < R.Base
      elsif L.Of_H /= R.Of_H then L.Of_H < R.Of_H
      elsif L.Auto_H /= R.Auto_H then L.Auto_H < R.Auto_H
      else L.Captionless < R.Captionless);

   package Source_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Unbounded_String);

   package Trial_Key_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Trial_Key);

   --  How tall the item came out, how far its content reached, its
   --  flow's baselines, laid out from the origin, and whether it added
   --  anything. The images it laid out itself before they loaded, each
   --  once, and the measurements it took that hold such images, each
   --  once: once one of those images has loaded, or one of those
   --  measurements has gone, it no longer holds. Placeable when laying
   --  the item out left the list contexts around it as they were: the
   --  measurement then stands for laying it out where only its size
   --  counts.
   type Trial_Result is record
      Bottom, Extent        : Pixel_Type := 0.0;
      Has_Base              : Boolean := False;
      First_Base, Last_Base : Pixel_Type := 0.0;
      Emits                 : Boolean := False;
      Placeable             : Boolean := False;
      --  The image sources it met on their way, and those whose
      --  callback said they failed: it holds while they stay so.
      Unloaded              : Source_Vectors.Vector;
      Failed                : Source_Vectors.Vector;
      Uses                  : Trial_Key_Vectors.Vector;
   end record;

   package Trial_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type => Trial_Key, Element_Type => Trial_Result);

   --  A specificity's parts are each below Order_Bits bits: a selector
   --  holds at most Adi.HTML_Selectors.Max_Selector_Length characters.
   --  A rule's index sits below Order_Shift.
   Order_Bits  : constant := 13;
   Order_Shift : constant := 21;
   pragma Compile_Time_Error
     (2 ** Order_Bits <= Adi.HTML_Selectors.Max_Selector_Length
      or else 2 ** Order_Shift <= Adi.CSS_Parser.Max_Document_Rules
      or else 3 * Order_Bits + Order_Shift > 64,
      "a rule's Order does not hold its weight and index");

   --  A rule of the document's sheet, its selector parsed once.
   --  Names (tags, ids, classes) as bits, two each: a rule's ancestors
   --  must carry every bit of its mask, an element's carry those of
   --  every name above it. A bit in common is not a name in common, so
   --  the mask only turns rules away.
   type Name_Signature is array (0 .. 3) of Interfaces.Unsigned_64;

   type Sheet_Rule is record
      Selector : Adi.HTML_Selectors.Selector;
      --  The subject's type and id, "" for any, to turn rules away early.
      Tag, Id  : Unbounded_String;
      Weight   : Adi.HTML_Selectors.Specificity;
      --  A span of the view's Sheet_Slots.
      Rules    : Adi.CSS_Styles.Rule_Pools.Rule_Span := Adi.CSS_Styles.Rule_Pools.Empty_Span;
      --  The !important declarations of a block, which win over the
      --  rest of the cascade and the style attribute.
      Important : Boolean := False;
      --  The pseudo-element of its subject the rule is for.
      Pseudo    : Adi.HTML_Selectors.Pseudo_Element := Adi.HTML_Selectors.No_Pseudo;
      --  Its custom properties, and its declarations naming a var(), as
      --  written: an element's values settle them.
      Customs, Pending : Adi.CSS_Parser.Declaration_Vectors.Vector;
   end record;

   package Sheet_Rule_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Sheet_Rule);

   --  What matching reads of a sheet rule before its selector, kept apart
   --  from it, small and flat, so that turning a rule away copies little.
   type Rule_Filter is record
      --  The names its subject's ancestors must carry: an element whose
      --  ancestors lack a bit of it is not tried.
      Ancestors  : Name_Signature := [others => 0];
      --  The sheet's first rule with the same selector as written,
      --  itself if none comes before it: an element is matched once
      --  against all of them.
      First_Same : Positive := 1;
      --  Its weight, Ids, Classes and Types each below 2 ** Order_Bits,
      --  above Order_Shift bits for its index: sorting the keys sorts by
      --  weight, then by the order written.
      Order      : Interfaces.Unsigned_64 := 0;
   end record;

   package Rule_Filter_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Rule_Filter);

   --  Sheet rules by what their subject must be: each rule sits under its
   --  subject's id, else its first class, else its type, else with the
   --  rules any element may match. An element is matched only against
   --  the rules under its own id, classes and type, and those.
   package Rule_Index_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Positive);

   package Rule_Buckets is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Rule_Index_Vectors.Vector,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=",
      "="             => Rule_Index_Vectors."=");

   --  Rules filed by the subject's id, else its first class, else its
   --  type, else the first attribute it requires, else with the rules
   --  any element may match.
   type Rule_Index is record
      By_Id, By_Class, By_Tag, By_Attribute : Rule_Buckets.Map;
      Any : Rule_Index_Vectors.Vector;
   end record;

   --  An element's ::before and ::after nodes, 0 where it has none.
   type Pseudo_Pair is record
      Before, After : Natural := 0;
   end record;

   package Pseudo_Node_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type => Positive, Element_Type => Pseudo_Pair);

   --  An element's cascaded rules, kept while nothing they depend on
   --  changes: layout and its measuring passes ask for them many times.
   --  How an element aligns its descendants' boxes (HTML's "align
   --  descendants"): center, and align on div and table parts.
   type Descendant_Align is (Align_None, Align_Left, Align_Center, Align_Right);

   type Cascade_Entry is record
      Valid : Boolean := False;
      --  Its rules: their span of Cascade_Slots, empty for an entry not
      --  computed. A node no cascade is computed for, an svg's content or
      --  a text, holds this alone.
      Rules : Adi.CSS_Styles.Rule_Pools.Rule_Span := Adi.CSS_Styles.Rule_Pools.Empty_Span;
      --  Its custom properties: an index into Custom_Sets, or 0 for the
      --  initial ones.
      Customs : Natural := 0;
      --  How it aligns its descendants: its own, else its parent's
      --  unless it sets text-align; and how its ancestors align its
      --  box, none when it has an align attribute of its own.
      Align      : Descendant_Align := Align_None;
      Aligned_By : Descendant_Align := Align_None;
   end record;

   --  What a table's attributes give its cells: cellpadding, and a
   --  border when its border attribute is not zero.
   type Table_Cell_Hints is record
      Padding_Set : Boolean := False;
      Padding     : Float := 0.0;
      Bordered    : Boolean := False;
   end record;

   package Table_Hint_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type => Positive, Element_Type => Table_Cell_Hints);

   package Size_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Natural);

   package Custom_Set_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Adi.CSS_Parser.Custom_Property_Maps.Map,
      "="          => Adi.CSS_Parser.Custom_Property_Maps."=");

   --  A declaration naming a var(), by its name and resolved value: a
   --  span of the view's Declaration_Slots.
   package Declaration_Rule_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Adi.CSS_Styles.Rule_Pools.Rule_Span,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=",
      "="             => Adi.CSS_Styles.Rule_Pools."=");

   package Cascade_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Cascade_Entry);

   --  An element's place among its parent's element children, 1 for the
   --  first, from the first and from the last, among all of them and
   --  among those of its type; 0 where not made.
   type Sibling_Place is record
      First, Last                 : Natural := 0;
      First_Of_Type, Last_Of_Type : Natural := 0;
   end record;

   --  Whether a rule matched the element matched under Stamp.
   type Match_Memo is record
      Stamp   : Natural := 0;
      Matched : Boolean := False;
   end record;

   package Match_Memo_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Match_Memo);

   --  An element's classes and attributes as matching reads them, made
   --  the first time one is asked about: each name, lower case, by an id
   --  the document gives it; an element's names a run of a pool, sorted
   --  by id, so a test is a binary search. An attribute's value is where
   --  its tag's text holds it. Indexed, past the pool's or the names'
   --  limit (Max_Indexed_Classes, Max_Indexed_Attributes,
   --  Max_Indexed_Name_Bytes), or not yet asked about.
   package Name_Id_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Positive,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   type Index_State is (Not_Indexed, Indexed, Past_Limit);

   type Index_Span is record
      State : Index_State := Not_Indexed;
      First : Positive := 1;
      Count : Natural := 0;
   end record;

   package Index_Span_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Index_Span);

   package Id_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Positive);

   --  An attribute: its name's id and its value's place in the element's
   --  Raw_Attrs, First .. Last.
   type Attribute_Entry is record
      Name  : Positive := 1;
      First : Positive := 1;
      Last  : Natural := 0;
   end record;

   package Attribute_Entry_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Attribute_Entry);

   package Sibling_Place_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Sibling_Place);

   --  The names an element's ancestors carry (Name_Signature), and
   --  whether they are made.
   type Ancestor_Names is record
      Made  : Boolean := False;
      Names : Name_Signature := [others => 0];
   end record;

   package Ancestor_Name_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Ancestor_Names);

   --  A details element: whether it is open, whether its tag says so,
   --  and the summary it shows, or 0.
   type Details_State is record
      Open, Written_Open : Boolean := False;
      Summary            : Natural := 0;
   end record;

   package Details_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type => Positive, Element_Type => Details_State);

   --  An outermost svg written from its nodes with their cascade, as
   --  Adi.Widget.Html_View.SVG writes it: Text, unless it would pass
   --  Max_SVG_Text or Max_SVG_Text_Total (not Fits), and the SHA-256 of
   --  it and of the svg's source as written, which key its images;
   --  whether that source draws anything, and what Text adds to it; the
   --  lengths, in CSS px, it read em, rem, vw and vh against, and whether
   --  it read the font's or the viewport's; whether the last layout drew
   --  it rather than the source, and in what currentColor.
   type SVG_Drawing is record
      Text           : Unbounded_String := Null_Unbounded_String;
      Fits           : Boolean := False;
      Text_Digest    : Unbounded_String := Null_Unbounded_String;
      Source_Digest  : Unbounded_String := Null_Unbounded_String;
      Source_Draws   : Boolean := False;
      Added          : Natural := 0;
      Font_Px        : Float := 0.0;
      Root_Font_Px   : Float := 0.0;
      View_W, View_H : Float := 0.0;
      Reads_Font     : Boolean := False;
      Reads_Viewport : Boolean := False;
      Drawn          : Boolean := False;
      Color          : Color_8 := (R => 0, G => 0, B => 0, A => 255);
   end record;

   package SVG_Drawing_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type => Positive, Element_Type => SVG_Drawing);

   --  The work a pass is charged, by who charged it
   --  (Adi.Widget.Html_View.Work), each in units of its own.
   type Work_Phase is
     (Parse_Phase, Node_Phase, Cascade_Phase, Layout_Phase, Run_Phase, Float_Phase);
   type Phase_Units is array (Work_Phase) of Long_Long_Integer;

   type Document_State;
   type Document_Access is access Document_State;

   --  The sizes Metrics.Measure_Text measured, by a key of the face's
   --  place among Measure_Faces, a character, then the text.
   package Measure_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => Size_2D,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");

   --  A face text is measured in.
   type Measure_Face is record
      Attrs   : Adi.Font.Font_Attributes;
      Shaping : Adi.Bidi.Shaping := Adi.Bidi.Shape_Default;
   end record;

   --  The most faces a document keeps measured sizes for (enforced by
   --  Metrics.Measure_Text; here, as it sizes the document's array).
   Max_Measure_Faces : constant := 255;
   type Measure_Face_Array is array (1 .. Max_Measure_Faces) of Measure_Face;

   --  What one document makes the view hold: its source and tree, its
   --  sheets and cascade, its caches, the pointer state over it and its
   --  layout. On the heap, owned by the view's Document_Owner, so a
   --  document that fails is dropped whole (Drop_Document): a failure may
   --  leave its containers busy for good, when unwinding a stack
   --  overflow cannot finalize the references held in the deepest
   --  frames.
   type Document_State is record
      --  The view's failure document, read in place of one that failed.
      Failure_Document : Boolean := False;
      --  Dropped while borrowed: dead, kept until the last borrow ends,
      --  chained to the next such.
      Dead      : Boolean := False;
      Next_Dead : Document_Access;
      --  The document's value arena (Adi.Value_Arenas), opened when first
      --  asked for (Document_Values) and released with the document.
      Values    : Adi.Value_Arenas.Value_Arena := Adi.Value_Arenas.Global_Values;
      Source          : Unbounded_String := Null_Unbounded_String;
      Nodes           : Node_Vectors.Vector;
      --  The first of them, which the source holds, in document order;
      --  those after are made: a details' missing summary, generated.
      Source_Nodes    : Natural := 0;
      Selected        : Text_Selection;
      --  The end of it that stays while the pointer moves the other; what
      --  the pointer is doing, and where it went down or, selecting, is.
      Anchor          : Text_Position;
      Gesture         : Pointer_Gesture := No_Gesture;
      Pointer_X, Pointer_Y : Pixel_Type := 0.0;
      Links           : Link_Fragment_Vectors.Vector;
      --  The node Scroll_To_Id keeps at the top, or 0; whether it is
      --  still to go there, and else the offset that put it there: at
      --  another, the view was scrolled since.
      Target          : Natural := 0;
      Target_Due      : Boolean := False;
      Target_Offset   : Pixel_Type := 0.0;
      Image_Cache     : Cached_Image_Vectors.Vector;
      Image_Index     : Image_Index_Maps.Map;
      --  The derived images cached, the pixels of the silhouettes among
      --  them, and the last pass that found none to drop.
      Derived_Images  : Natural := 0;
      Mask_Pixels     : Natural := 0;
      Swept_Pass      : Pass_Count := 0;
      --  The inline SVG source parsed in layout pass SVG_Pass, counted
      --  as written, and what drawing svgs from their nodes added to it.
      SVG_Pass        : Pass_Count := 0;
      SVG_Parsed      : Natural := 0;
      SVG_Added       : Natural := 0;
      --  Each outermost svg's drawing, by node, made from the cascade as
      --  it is and dropped with it; and the characters of their texts.
      SVG_Drawings    : SVG_Drawing_Maps.Map;
      SVG_Text_Bytes  : Natural := 0;
      Inline_Style_Cache : Inline_Style_Cache_Maps.Map;
      Inline_Slots       : Adi.CSS_Styles.Rule_Pools.Rule_Pool;
      CSS_Sheet       : Adi.CSS_Parser.Rule_Sheet;
      Root_Font_Size  : Adi.CSS_Styles.Length_Value :=
        Adi.CSS_Styles.Default_Font_Size;
      Hovered_Href    : Unbounded_String := Null_Unbounded_String;
      --  The CSS_Sheet's rules in the order written, and the states any
      --  selects on.
      Sheet_Rules     : Sheet_Rule_Vectors.Vector;
      Rule_Filters    : Rule_Filter_Vectors.Vector;
      Sheet_Slots     : Adi.CSS_Styles.Rule_Pools.Rule_Pool;
      State_Rules     : State_Flags := [others => False];
      --  Some rule is for a ::before or ::after; and the nodes made for
      --  them in this layout, by their element's index.
      Has_Pseudo_Rules : Boolean := False;
      Pseudo_Nodes     : Pseudo_Node_Maps.Map;
      --  The rules for elements, and those for their ::before and
      --  ::after.
      Element_Index   : Rule_Index;
      Pseudo_Index    : Rule_Index;
      --  Each element's cascade, and the pointer state it was taken in
      --  when the sheet selects on it.
      Cascades        : Cascade_Vectors.Vector;
      --  What matching selectors reads of the tree, kept until the
      --  cascades are dropped: each element's place among its siblings,
      --  made for all of a parent's children at once, and the names its
      --  ancestors carry.
      Sibling_Places  : Sibling_Place_Vectors.Vector;
      Ancestors_Above : Ancestor_Name_Vectors.Vector;
      --  Each selector's outcome for the element being matched, by its
      --  First_Same rule, and the stamp of that element's matching; and
      --  the scans matching made following ~, by First_Same rule,
      --  compound and parent, kept until the cascades are dropped.
      Match_Memos     : Match_Memo_Vectors.Vector;
      Match_Stamp     : Natural := 0;
      Sibling_Memo    : Adi.HTML_Selectors.Sibling_Memo;
      --  Each element's classes and attributes, indexed the first time
      --  matching asks about one (Name_Id_Maps), until the cascades are
      --  dropped.
      Class_Ids        : Name_Id_Maps.Map;
      Class_Spans      : Index_Span_Vectors.Vector;
      Class_Pool       : Id_Vectors.Vector;
      Attribute_Ids    : Name_Id_Maps.Map;
      Attribute_Spans  : Index_Span_Vectors.Vector;
      Attribute_Pool   : Attribute_Entry_Vectors.Vector;
      --  Characters of the names the two name maps hold.
      Index_Name_Bytes : Natural := 0;
      --  The rules of the cascades computed, each element's a span.
      Cascade_Slots   : Adi.CSS_Styles.Rule_Pools.Rule_Pool;
      --  The custom properties elements declare, each element's set its
      --  parent's with its own, and those @property starts them at.
      Custom_Sets      : Custom_Set_Vectors.Vector;
      --  The set an element whose custom properties come from its rules
      --  alone gets, one more, by its parent's set and the rules
      --  declaring them, which name its pseudo-element
      --  (Customs.Custom_Set_Of).
      Custom_Memo      : Name_Id_Maps.Map;
      --  The characters, names and values, each set holds.
      Custom_Set_Bytes : Size_Vectors.Vector;
      --  What all of them hold, within Max_Custom_Total_Bytes.
      Custom_Total     : Natural := 0;
      Initial_Customs  : Adi.CSS_Parser.Custom_Property_Maps.Map;
      Declaration_Cache : Declaration_Rule_Maps.Map;
      Declaration_Slots : Adi.CSS_Styles.Rule_Pools.Rule_Pool;
      --  The characters of the cache's keys.
      Declaration_Bytes : Natural := 0;
      --  What the cascades were made for.
      Cascade_States  : State_Nodes := [others => 0];
      --  The document's own CSS, the media queries of it and the default
      --  sheet, and how they answered for the viewport the sheet was
      --  loaded for: a viewport that answers otherwise reloads it.
      Document_CSS    : Unbounded_String;
      Media_Queries   : Adi.CSS_Media.Query_List;
      Media_Answers   : Unbounded_String;
      --  The viewport Media_Answers holds for, once there is one: the
      --  answers depend on the queries and the viewport alone.
      Media_View      : Adi.CSS_Media.Viewport;
      Media_Viewed    : Boolean := False;
      --  The document's details elements, by node.
      Details         : Details_Maps.Map;
      --  The doctype's mode; the document's refresh; the body element,
      --  html's child (0 without a document), and the colour its link
      --  attribute gives links;
      --  the last rule of the default sheet in Sheet_Rules, or 0:
      --  presentational hints sit above it and below the document's
      --  rules.
      Mode            : Document_Mode := No_Quirks;
      Refresh         : Adi.HTML_Refresh.Refresh;
      Body_Element    : Natural := 0;
      Link_Color      : Adi.CSS_Styles.Opt_Text_Color.Optional :=
        Adi.CSS_Styles.Opt_Text_Color.Unset;
      Default_Rule_Last : Natural := 0;
      --  The html element's overflow is visible on both axes: body's then
      --  goes to the viewport. Set with html's cascade.
      Html_Overflow_Visible : Boolean := True;
      --  Each node's directionality, read with the document; empty
      --  without one.
      Directions      : Direction_Vectors.Vector;
      --  The document's text holds a right-to-left character, an Arabic
      --  number or a right-to-left bidi control; an element's
      --  directionality is rtl; a layout saw a style with direction: rtl.
      --  Without any, no block is read for bidi reordering.
      Bidi_Text       : Boolean := False;
      Bidi_Dir        : Boolean := False;
      Bidi_RTL_Seen   : Boolean := False;
      --  What each table read so far gives its cells, and whether any
      --  table has cellpadding or border.
      Table_Hints     : Table_Hint_Maps.Map;
      Has_Cell_Hints  : Boolean := False;
      --  The a element or shown summary under the pointer and the one
      --  pressed, or 0; and the summary pressed, or 0.
      Hovered_Node    : Natural := 0;
      Active_Node     : Natural := 0;
      Pressed_Summary : Natural := 0;
      Pressed_Href    : Unbounded_String := Null_Unbounded_String;
      Pressed_Is_Link : Boolean := False;
      --  The node Tab goes on from, the last one focused, pressed or
      --  jumped to, or 0; whether it has the document's focus; and
      --  whether the next layout is to scroll to it.
      Tab_From        : Natural := 0;
      Focus           : Focus_State := Not_Focused;
      Focus_Due       : Boolean := False;

      --  Cached size from the most recent Layout_And_Build pass.  Used
      --  by Measure_Content so the widget reports its real document
      --  height (and the width it was laid out at) instead of a
      --  constant stub.  Zero means "not measured yet" — first frame
      --  falls back to a small default so the parent flex has something
      --  to assign, after which Layout_And_Build fills these in and
      --  subsequent measures return the real values.
      Cached_Content_W : Pixel_Type := 0.0;
      Cached_Content_H : Pixel_Type := 0.0;

      Layout_Cache : Document_Layout;
      Layout_Key   : Cache_Key;

      --  Measurements kept from one layout to the next while they hold:
      --  for the layouts of key Trials_Key, those of generated nodes and
      --  provisional ones dropped before each.
      Trials     : Trial_Maps.Map;
      Trials_Key : Cache_Key;

      --  Texts measured in this document (Metrics.Measure_Text): their
      --  sizes, the faces they were measured in, and the fonts as they
      --  were then. Owned here, they go with a document dropped for a
      --  failure.
      Measures           : Measure_Maps.Map;
      Measure_Faces      : Measure_Face_Array;
      Measure_Face_Count : Natural := 0;
      Last_Measure_Face  : Natural := 0;
      Measure_Fonts      : Adi.Font.Font_Generation := 0;

      --  The generated nodes were made from the cascade as it is: kept
      --  from one layout to the next until the cascade is reset.
      Generated_Current : Boolean := False;
      --  Steps the layout's float queries took (Adi.HTML_Floats) that it
      --  has not yet charged.
      Float_Steps   : Natural := 0;

      --  The work meter (Adi.Widget.Html_View.Work): the work of the pass
      --  under way, what each pass may do, the size that was fixed from
      --  and whether it is, which the parse does once it has read the
      --  tree; in development builds, the units each phase charged in the
      --  pass.
      Work        : Long_Long_Integer := 0;
      Work_Budget : Long_Long_Integer := Min_Document_Work;
      Work_Size   : Long_Long_Integer := 0;
      Work_Fixed  : Boolean := True;
      Work_Units  : Phase_Units := [others => 0];
   end record;

   --  Doc's value arena, opened on the first call; Global_Values while
   --  every arena number is taken (a later call tries again). The work
   --  on a document interns in it: Parse_HTML, Sheets.Load_Sheets and
   --  Layout_Document each hold a write scope on it, inside which what
   --  is global by design is interned under Global_Values (Outside).
   function Document_Values
     (Doc : not null Document_Access) return Adi.Value_Arenas.Value_Arena;

   --  The arena work on Doc interns in: Doc's, opened once there is
   --  something to read (Has_Content); Global_Values for a document that
   --  is empty and has none, which interns nothing of its own.
   function Document_Scope
     (Doc : not null Document_Access; Has_Content : Boolean)
      return Adi.Value_Arenas.Value_Arena;

   --  The write scope for what the view interns for no one document (a
   --  tag's defaults, the widget's own styles) and for the application's
   --  callbacks, which run outside any document's scope.
   subtype Outside is Adi.Value_Arenas.Write_Scope (Adi.Value_Arenas.Global_Values);

   --  The view's document (View.Doc), its spare and the documents
   --  dropped while borrowed: Adi.Widget.Html_View.Documents makes and
   --  frees them all, and lends the document (Documents.Borrow) to the
   --  work that reads, lays out or draws it. Generation moves with each
   --  replacement.

   type Document_Owner (View : not null access Html_View) is
     new Ada.Finalization.Limited_Controlled with record
      Spare      : Document_Access;
      Dead       : Document_Access;
      Borrows    : Natural := 0;
      Generation : Document_Generation := 0;
   end record;
   overriding procedure Initialize (Owner : in out Document_Owner);
   overriding procedure Finalize (Owner : in out Document_Owner);

   --  The view's settings, connections and counters; its document is
   --  Doc.
   type Html_View is new Widget with record
      Doc       : Document_Access;
      Doc_Owner : aliased Document_Owner (Html_View'Access);
      --  Document failures: the policy, the failure document, the last
      --  failure, its signal; and whether an application callback raised
      --  what is propagating.
      Policy          : Failure_Policy := Contain;
      Failure_HTML    : Unbounded_String := Null_Unbounded_String;
      Failure         : Failure_Report;
      Failure_Signal  : Failure_Signals.Signal;
      Callback_Raised : Boolean := False;
      --  Whether the failure document failed since the last Set_HTML,
      --  Clear or Set_Failure_HTML: it is not read again. Whether one is
      --  to be read by the next layout, after a failure while drawing.
      Failure_Doc_Failed  : Boolean := False;
      Failure_Doc_Pending : Boolean := False;
      --  Set_HTML and Clear made since the view was: a queued report for
      --  a document set over is dropped.
      Document_Set : Document_Generation := 0;
      --  The view's work moved the scroll offset, a drop to the top or a
      --  layout to Doc.Target or the document's end, without telling
      --  observers yet.
      Scroll_Moved      : Boolean := False;
      Scroll_Moved_From : Pixel_Type := 0.0;
      --  Set by Html_View.Testing, read in development builds only:
      --  Constraint_Error is raised at the end of a parse (Loading), at
      --  the element whose id is "fault" (Laying_Out), or once the items
      --  of a document that has nodes are drawn (Drawing).
      Test_Fault      : Failure_Stage := No_Failure;
      --  Set by Html_View.Testing, read in development builds only: the
      --  work each pass over a document read from then on may do, 0 for
      --  what its size gives.
      Test_Work_Budget : Long_Long_Integer := 0;
      --  The units each phase charged in the last pass reading a document
      --  and in the last laying one out, in development builds.
      Load_Units, Layout_Units : Phase_Units := [others => 0];
      Link_Click      : Link_Click_Signals.Signal;
      On_Load_Asset   : Asset_Load_Callback := null;
      On_Load_Asset_Result : Asset_Result_Callback := null;
      On_Load_Resource : Resource_Load_Callback := null;
      Content_Scale   : Pixel_Type := 1.0;
      Default_CSS : Unbounded_String := Null_Unbounded_String;
      --  The default sheet closed at its end, as a document's sheets
      --  are, so it cannot reach into them; its media queries; and how
      --  many rules it holds when those answer as Default_Answers says,
      --  while Default_Counted.
      Default_Closed  : Unbounded_String := Null_Unbounded_String;
      Default_Queries : Adi.CSS_Media.Query_List;
      Default_Answers : Unbounded_String := Null_Unbounded_String;
      Default_Counted : Boolean := False;
      Default_Count   : Natural := 0;
      Quirks_Detection : Boolean := False;
      Selectable       : Boolean := True;

      --  Advances whenever the document itself changes: new source, new
      --  stylesheet, or a different asset loader, which drops the image
      --  cache without touching the source.
      Doc_Generation : Document_Generation := 0;

      Layout_Passes : Pass_Count := 0;
      Stats         : Html_Statistics;   end record;

   --  The document's focus shows only while the view has the window's.
   overriding procedure On_Focus_Gained (Self : in out Html_View);
   overriding procedure On_Focus_Lost (Self : in out Html_View);

   --  Moves the document's focus among its links and shown summaries.
   overriding function Tab_Within
     (Self : in out Html_View; Backward, Entering : Boolean) return Boolean;

   overriding function Background_Layers
     (Self : in out Html_View; Index : Positive; Shape : Rectangle; Radii : Corner_Pixels)
      return Painted_Layer_Vectors.Vector;

   --  An asset callback is set.
   function Has_Asset_Callback (Self : Html_View) return Boolean is
     (Self.On_Load_Asset /= null or else Self.On_Load_Asset_Result /= null);

   --  What the asset callback in force answers for URI, asked as H:
   --  Asset_Load_Callback's valid handle as Available, any other as
   --  Pending. Pending without a callback.
   function Ask_Asset_Callback
     (Self : Html_View; H : Html_View_Handle; URI : String) return Asset_Result;

   type Html_View_Handle is record
      Id : Widget_Stores.Object_Id := Widget_Stores.Null_Id;
   end record;
   Null_Html_View_Handle : constant Html_View_Handle :=
     (Id => Widget_Stores.Null_Id);

   type Html_View_Access is access all Html_View'Class;

   --  Registered here, not in the body, so that it is in place before
   --  anything elaborated later makes a view: the body names child
   --  packages, which rules out the Elaborate_Body the other widgets use.
   procedure Construct (W : in out Html_View);
   package Construction is new Setup_Level (Html_View, Construct);

end Adi.Widget.Html_View;
