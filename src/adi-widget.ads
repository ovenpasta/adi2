--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Doubly_Linked_Lists;
with Ada.Containers.Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Core;              use Adi.Core;
with Adi.Widget_Styles;     use Adi.Widget_Styles;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.Animation;         use Adi.Animation;
with Adi.Bidi;
with Adi.Resolved_Styles;   use Adi.Resolved_Styles;
with Adi.Widget_Properties;
with Adi.Font;
with Adi.SDL.TTF;
with Adi.SDL.Events;
with Adi.Signal;
with Adi.Render;            use Adi.Render;
with Adi.Image;             use Adi.Image;
with Ada.Containers;
with Ada.Finalization;
with Adi.Handle_Store;
private with Adi.Layout_Util;
with Interfaces;

package Adi.Widget is
   pragma Elaborate_Body;

   ---------------------------------------------------------------------------
   --  Limits
   ---------------------------------------------------------------------------

   --  Segments a rounded corner is drawn with, one per two pixels of its
   --  radius: past it, the segments grow longer (at 128, a corner of
   --  radius 5,000 strays under a tenth of a pixel). The vertices are on
   --  the stack.
   Max_Corner_Segments : constant := 128;

   --  Times one widget's walk over its children in one update starts
   --  again because a callback under it removed a child: past it, the
   --  rest of them are updated in the next frame.
   Max_Update_Restarts : constant := 64;

   --  Background tiles handed to the renderer between flushes, which
   --  bounds the vertices it holds at once.
   Tiles_Per_Flush : constant := 10_000;

   --  Raised by Destroy, Add_Child, Remove_Child and a window's overlay
   --  calls when they would change a tree that is being laid out
   --  (Layout_Tree, Layout), drawn (Render_Tree), or measured through a
   --  handle (Get_Min_Size, ...), before anything is changed or told: a
   --  callback reached from layout, measuring or drawing posts such a
   --  change through Adi.Dispatch. Callbacks reached from the update,
   --  rebuild and tick walks may change the tree. Add_Child and
   --  Remove_Child raise it too for a widget being destroyed.
   Tree_Busy : exception;


   ---------------------------------------------------------------------------
   --  Forward Declarations and Access Types
   ---------------------------------------------------------------------------

   type Widget is abstract tagged limited private;

   ---------------------------------------------------------------------------
   --  Handle Store (generational IDs, deferred destroy, borrow pinning)
   --  Widget_Handle is opaque; internal code uses Widget_Stores (private).
   ---------------------------------------------------------------------------

   type Widget_Handle is private;
   Null_Handle : constant Widget_Handle;

   function Is_Valid    (H : Widget_Handle) return Boolean;

   --  A key for keying maps on handles. Does not resolve the handle, so
   --  it stays usable once the widget is gone.
   function Hash (H : Widget_Handle) return Ada.Containers.Hash_Type;
   procedure Destroy    (H : in out Widget_Handle);

   --  Whether the widget, or one above it, is being laid out, measured
   --  or drawn:
   --  Destroy, Add_Child and Remove_Child would raise Tree_Busy.
   function Tree_Is_Busy (H : Widget_Handle) return Boolean;
   function Get_Handle  (W : Widget'Class) return Widget_Handle;

   --  Drain deferred widget destroys (call once per frame from App.Run)
   procedure Pump_Widget_Store;

   --  Scrolled is borrowed for the call; hold a Widget_Handle to outlive it.
   type Scroll_Observer is access procedure
     (Scrolled : not null access Widget'Class);
   package Scroll_Signals is new Adi.Signal (Scroll_Observer, null);

   procedure Connect_Scroll_Changed (CB : Scroll_Observer);
   function Connect_Scroll_Changed
     (CB : Scroll_Observer) return Scroll_Signals.Connection_Id;
   procedure Disconnect_Scroll_Changed
     (Id : Scroll_Signals.Connection_Id);

   ---------------------------------------------------------------------------
   --  Common Widget_Handle base overloads
   --  No-op on stale handles; Boolean returns False, Natural returns 0.
   ---------------------------------------------------------------------------

   procedure Set_Visible  (H : Widget_Handle; Value : Boolean);
   function  Is_Visible   (H : Widget_Handle) return Boolean;
   procedure Set_Disabled (H : Widget_Handle; Value : Boolean := True);
   function  Is_Disabled  (H : Widget_Handle) return Boolean;
   procedure Set_Focusable (H : Widget_Handle; Value : Boolean);
   procedure Set_Label    (H : Widget_Handle; Label : String);
   function  Get_Label    (H : Widget_Handle) return String;
   procedure Mark_Dirty   (H : Widget_Handle);

   ---------------------------------------------------------------------------
   --  Scoped Borrow  (Implicit_Dereference)
   --
   --  Pin a widget for the lifetime of the returned Ref.  While the Ref is
   --  alive, Request_Destroy is deferred so the pointer stays valid.
   --  Raises Constraint_Error when H is Null_Handle or stale.
   ---------------------------------------------------------------------------

   type Widget_Ref (Ptr : access Widget'Class) is
     limited new Ada.Finalization.Limited_Controlled with private
     with Implicit_Dereference => Ptr;

   function Borrow (H : Widget_Handle) return Widget_Ref;

   ---------------------------------------------------------------------------
   --  Part Kinds - Logical regions of a widget that can be styled
   ---------------------------------------------------------------------------

   type Part_Kind is
     (Main_Part,        --  Primary widget area (background, border)
      Indicator_Part,   --  Checkbox check, radio dot, toggle indicator
      Scroll_Part,      --  Scrollbar track
      Knob_Part,        --  Scrollbar thumb, slider handle
      Scroll_X_Part,    --  Horizontal scrollbar track
      Knob_X_Part,      --  Horizontal scrollbar thumb
      Selected_Part,    --  Selected item highlight
      Items_Part,       --  Container for list/menu items
      Cursor_Part,      --  Text cursor in input fields
      Label_Part,       --  Auxiliary/display label region
      Text_Part,        --  Text content in editable/selectable inputs
      Icon_Part,        --  Icon/image area
      Any_Part,         --  Matches any part (for generic rules)
      Custom_Part);     --  User-defined parts


   ---------------------------------------------------------------------------
   --  Widget Flags
   ---------------------------------------------------------------------------

   --  Scrollable_X and Scrollable_Y make a widget scroll on that axis
   --  whatever its overflow says.
   type Widget_Flag is
     (Clickable, Focusable, Scrollable_X, Scrollable_Y, Draggable, Visible);
   type Widget_Flags is array (Widget_Flag) of Boolean;

   Default_Flags : constant Widget_Flags := [Visible => True, others => False];

   ---------------------------------------------------------------------------
   --  Item Types - Renderable primitives that compose a widget
   --  Each item references a Part and will be styled via the part's style
   ---------------------------------------------------------------------------

   type Item_Kind is (Panel_Item, Text_Item, Image_Item);


   type Item is record
      Kind           : Item_Kind := Panel_Item;
      Geometry       : Rectangle := (0.0, 0.0, 0.0, 0.0);
      Part           : Part_Kind := Main_Part;
      Z_Order        : Natural := 0;

      --  Computed style (resolved from part style + widget states),
      --  as a handle into the resolved-style store.
      Computed_Style : Resolved_Handle := Default_Handle;

      --  Optional explicit per-item style. When enabled, this style is used
      --  directly and part-based style resolution/animation does not override
      --  the item's computed style.
      Has_Style_Override : Boolean := False;
      Style_Override     : Resolved_Handle := Default_Handle;

      --  An optional clip of the item's own, in the space of Geometry:
      --  the item draws only inside it, as well as inside whatever clip
      --  the widget applies.
      Has_Clip : Boolean := False;
      Clip     : Rectangle := (0.0, 0.0, 0.0, 0.0);

      --  Text_Item fields (unused by other kinds)
      Text_Content   : Unbounded_String := Null_Unbounded_String;
      Wrap_Text      : Boolean := True;
      --  Used by the HTML view's panels too: Html_View.Images, Painted_Layers.
      Text_Offset_X  : Pixel_Type := 0.0;
      Text_Offset_Y  : Pixel_Type := 0.0;
      --  The direction it is shaped in, when its owner decides it (the
      --  HTML view's bidi runs); Shape_Default leaves it to its style.
      Shaping        : Adi.Bidi.Shaping := Adi.Bidi.Shape_Default;
      --  What it draws of its owner's text, by the owner's count (the
      --  HTML view's runs); 0 for none.
      Source         : Natural := 0;

      --  Image_Item fields (unused by other kinds)
      Image_Source   : Image_Handle := Null_Image_Handle;
      Is_Background  : Boolean := False;

      --  Text rendering cache (only used by Text_Item). The text object
      --  belongs to the window that drew it: drawn in another, the item
      --  makes one there.
      Cached_TTF_Text    : Adi.Render.Cached_Text := Adi.Render.No_Text;
      Cached_Text_String : Unbounded_String := Null_Unbounded_String;
      Cached_Font        : Adi.SDL.TTF.TTF_Font_Access := null;
      Cached_Font_Attrs  : Adi.Font.Font_Attributes :=
        Adi.Font.Default_Font_Attributes;
   end record;

   package Items_List is new
     Ada.Containers.Vectors (Positive, Item);

   ---------------------------------------------------------------------------
   --  Layout Items - Items that can participate in flex layout
   ---------------------------------------------------------------------------

   type Flex_Item_Properties is record
      Grow       : Float := 0.0;
      Shrink     : Float := 1.0;
      Basis      : Float := 0.0;
      Align_Self : Align_Self_Value := Auto;  -- Override container alignment
   end record;

   --  A layout item represents a logical element that will be positioned
   --  by the flex layout algorithm and then rendered as an Item
   type Layout_Item is record
      Part        : Part_Kind := Main_Part;

      --  Size constraints
      Min_Width   : Float := 0.0;
      Min_Height  : Float := 0.0;
      Max_Width   : Float := Float'Last;
      Max_Height  : Float := Float'Last;

      --  Preferred/content size (intrinsic size)
      Content_Width  : Float := 0.0;
      Content_Height : Float := 0.0;

      --  Flex properties
      Flex        : Flex_Item_Properties;

      Geometry    : Rectangle := (0.0, 0.0, 0.0, 0.0);

      Index       : Natural := 0;
   end record;

   package Layout_Item_List is new
     Ada.Containers.Vectors (Positive, Layout_Item);

   ---------------------------------------------------------------------------
   --  Part Style Record - names an interned Widget_Style per part
   ---------------------------------------------------------------------------

   type Part_Style is record
      Style   : Widget_Style := Empty_Widget_Style;
      Enabled : Boolean := True;
   end record;

   type Part_Style_Array is array (Part_Kind) of Part_Style;

   --  The parts of the shared scrollbars, down and across.
   function Is_Scrollbar_Part (P : Part_Kind) return Boolean is
     (P in Scroll_Part | Knob_Part | Scroll_X_Part | Knob_X_Part);

   Empty_Part_Styles : constant Part_Style_Array := [others => <>];

   ---------------------------------------------------------------------------
   --  Unique Widget Identifier
   ---------------------------------------------------------------------------

   function Get_Id (H : Widget_Handle) return Natural;

   ---------------------------------------------------------------------------
   --  Widget State Management
   ---------------------------------------------------------------------------

   procedure Set_State (H : Widget_Handle; S : Widget_State; Active : Boolean);
   function  Has_State (H : Widget_Handle; S : Widget_State) return Boolean;
   function  Get_States (H : Widget_Handle) return Widget_States;
   procedure Set_Hovered (H : Widget_Handle; Value : Boolean := True);
   procedure Set_Pressed (H : Widget_Handle; Value : Boolean := True);
   procedure Set_Focused (H : Widget_Handle; Value : Boolean := True);
   procedure Set_Selected (H : Widget_Handle; Value : Boolean := True);

   ---------------------------------------------------------------------------
   --  User Properties
   ---------------------------------------------------------------------------

   --  Domain state a stylesheet selects on with [severity="critical"]. A
   --  value names its property, so setting one replaces what that property
   --  held. Setting invalidates the style as Set_State does.
   procedure Set_Property (H : Widget_Handle;
                           V : Adi.Widget_Properties.Property_Value);
   procedure Clear_Property (H : Widget_Handle;
                             P : Adi.Widget_Properties.Property);
   function Get_Property (H : Widget_Handle;
                          P : Adi.Widget_Properties.Property)
     return Adi.Widget_Properties.Property_Value;
   function Has_Property (H : Widget_Handle;
                          P : Adi.Widget_Properties.Property)
     return Boolean;
   function Get_Properties (H : Widget_Handle)
     return Adi.Widget_Properties.Property_Assignment;

   ---------------------------------------------------------------------------
   --  Part Style Management
   ---------------------------------------------------------------------------

   procedure Set_Part_Style (H : Widget_Handle;
                             P : Part_Kind;
                             S : Widget_Style);

   procedure Set_Part_Styles (H : Widget_Handle;
                              Styles : Part_Style_Array);
   procedure Set_Part_Styles (W : in out Widget'Class;
                              Styles : Part_Style_Array);

   function Get_Part_Style (H : Widget_Handle;
                            P : Part_Kind) return Widget_Style;

   function Get_Part_Style_Rules (H : Widget_Handle;
                                  P : Part_Kind) return Style_Rules;

   --  The same rule set as its slots, which is what a reader on a
   --  runtime path asks: no 1,176-byte record is built.
   function Get_Part_Rule_Slots (H : Widget_Handle;
                                 P : Part_Kind) return Rule_Slots;

   function Get_Resolved_Part_Style (H : Widget_Handle;
                                     P : Part_Kind) return Resolved_Style;

   --  The same answer as a handle, for a caller that stores it or
   --  compares it rather than reading a component out of it.
   function Get_Resolved_Part_Handle (W : Widget'Class;
                                      P : Part_Kind) return Resolved_Handle;
   function Get_Resolved_Part_Handle (H : Widget_Handle;
                                      P : Part_Kind) return Resolved_Handle;

   procedure Set_Part_State (H : Widget_Handle;
                             P : Part_Kind;
                             S : Widget_State;
                             Active : Boolean);

   ---------------------------------------------------------------------------
   --  Item Management (Widget'Class — used by widget implementations)
   ---------------------------------------------------------------------------

   --  A stored item's text object is its own: Add_Item and Update_Item
   --  do not take one that a value copied from another item carries.
   procedure Add_Item (W : in out Widget'Class; I : Item);
   procedure Clear_Items (W : in out Widget'Class);
   procedure Update_Item (W : in out Widget'Class;
                          Index : Positive;
                          I : Item);
   function  Item_Count (H : Widget_Handle) return Natural;
   function  Item_Count (W : Widget'Class) return Natural;
   function  Get_Item (W : Widget'Class; Index : Positive) return Item;
   function  Get_Item (H : Widget_Handle; Index : Positive) return Item;

   --  Apply current part styles to all items (recomputes Computed_Style)
   procedure Apply_Styles_To_Items (W : in out Widget'Class);

   function Get_Items_For_Part (W : Widget'Class;
                                P : Part_Kind) return Items_List.Vector;
   function Get_Items_For_Part (H : Widget_Handle;
                                P : Part_Kind) return Items_List.Vector;
   function Get_Part_At (W : Widget'Class;
                         X, Y : Pixel_Type) return Part_Kind;
   function Get_Part_At (H : Widget_Handle;
                         X, Y : Pixel_Type) return Part_Kind;

   ---------------------------------------------------------------------------
   --  Hierarchy Management
   ---------------------------------------------------------------------------

   --  Child goes last under Parent, out of the parent it has, Parent
   --  included. Program_Error when Child is Parent or above it, or a
   --  window's root or overlay.
   procedure Add_Child (Parent : Widget_Handle; Child : Widget_Handle);
   procedure Remove_Child (Parent : Widget_Handle; Child : Widget_Handle);
   procedure Set_Parent (W : Widget_Handle; P : Widget_Handle);
   function  Get_Parent_Handle (H : Widget_Handle) return Widget_Handle;
   function  Child_Count (H : Widget_Handle) return Natural;
   function  Get_Child_Handle (H : Widget_Handle; Index : Positive)
      return Widget_Handle;

   ---------------------------------------------------------------------------
   --  Geometry and Layout
   ---------------------------------------------------------------------------

   procedure Set_Geometry (H : Widget_Handle; G : Rectangle);
   function  Get_Geometry (H : Widget_Handle) return Rectangle;

   --  The area the layout calculated, which does not account for
   --  scrolling. Use it for Layout, Build_Items and input.
   function  Get_Geometry (W : Widget'Class) return Rectangle;

   ---------------------------------------------------------------------------
   --  Shared Vertical Scrolling (overflow-y)
   ---------------------------------------------------------------------------

   --  How far a wheel notch scrolls, and a line key.
   Wheel_Step_Px : constant Pixel_Type := 36.0;

   procedure Set_Scroll_Offset_Y (W : in out Widget'Class; Offset : Pixel_Type);
   procedure Set_Scroll_Offset_Y (H : Widget_Handle; Offset : Pixel_Type);
   function  Get_Scroll_Offset_Y (W : Widget'Class) return Pixel_Type;
   function  Get_Scroll_Offset_Y (H : Widget_Handle) return Pixel_Type;
   procedure Scroll_By_Y (W : in out Widget'Class; Delta_Y : Pixel_Type);
   function  Get_Scroll_Content_Height (H : Widget_Handle) return Pixel_Type;
   --  The height of what shows of it, the content box.
   function  Get_Scroll_Viewport_Height (H : Widget_Handle) return Pixel_Type;
   function  Get_Scroll_Max_Offset_Y (W : Widget'Class) return Pixel_Type;
   function  Get_Scroll_Max_Offset_Y (H : Widget_Handle) return Pixel_Type;
   --  The vertical speed, in pixels per second, at which momentum carries
   --  the content on, slowing down, as after a flick of a finger;
   --  positive scrolls down and zero stops it. Without scroll inertia
   --  (Set_Scroll_Inertia_Enabled) the speed stays zero.
   procedure Set_Scroll_Velocity_Y (H : Widget_Handle; Velocity : Pixel_Type);
   function  Get_Scroll_Velocity_Y (H : Widget_Handle) return Pixel_Type;

   ---------------------------------------------------------------------------
   --  Shared Horizontal Scrolling (overflow-x)
   --
   --  The offset is how far right of the unscrolled view the content is
   --  seen from, positive drawing it further left. It is zero at the
   --  inline start whatever the direction (CSSOM scrollLeft): left to
   --  right it runs from 0 to the max, right to left from the min, which
   --  is negative, to 0. Content past the inline start cannot be scrolled
   --  to (CSS Overflow 3, 2.2).
   ---------------------------------------------------------------------------

   procedure Set_Scroll_Offset_X (W : in out Widget'Class; Offset : Pixel_Type);
   procedure Set_Scroll_Offset_X (H : Widget_Handle; Offset : Pixel_Type);
   function  Get_Scroll_Offset_X (W : Widget'Class) return Pixel_Type;
   function  Get_Scroll_Offset_X (H : Widget_Handle) return Pixel_Type;
   procedure Scroll_By_X (W : in out Widget'Class; Delta_X : Pixel_Type);
   function  Get_Scroll_Min_Offset_X (W : Widget'Class) return Pixel_Type;
   function  Get_Scroll_Min_Offset_X (H : Widget_Handle) return Pixel_Type;
   function  Get_Scroll_Max_Offset_X (W : Widget'Class) return Pixel_Type;
   function  Get_Scroll_Max_Offset_X (H : Widget_Handle) return Pixel_Type;
   --  How wide what a widget scrolling across holds reaches, from the
   --  leftmost box to the rightmost and never less than the content box:
   --  past the content box's width there is something to scroll to. The
   --  content box's width for a widget that does not scroll across.
   function  Get_Scroll_Content_Width (W : Widget'Class) return Pixel_Type;
   function  Get_Scroll_Content_Width (H : Widget_Handle) return Pixel_Type;
   --  As Set_Scroll_Velocity_Y, across: positive scrolls right.
   procedure Set_Scroll_Velocity_X (H : Widget_Handle; Velocity : Pixel_Type);
   function  Get_Scroll_Velocity_X (H : Widget_Handle) return Pixel_Type;

   --  The axis's Scrollable flag the widget was given, or an overflow on
   --  that axis its stylesheet scrolls (auto, scroll).
   function  Is_Scroll_Enabled_X (W : Widget'Class) return Boolean;
   function  Is_Scroll_Enabled_X (H : Widget_Handle) return Boolean;
   function  Is_Scroll_Enabled_Y (W : Widget'Class) return Boolean;
   function  Is_Scroll_Enabled_Y (H : Widget_Handle) return Boolean;

   --  Reusable input hooks for widgets that override mouse handlers but still
   --  want the shared scrollbar behavior.
   function Handle_Scroll_Mouse_Down
     (W      : in out Widget'Class;
      X, Y   : Pixel_Type;
      Button : Mouse_Button) return Boolean;
   procedure Handle_Scroll_Mouse_Move
     (W    : in out Widget'Class;
      X, Y : Pixel_Type);
   procedure Handle_Scroll_Mouse_Up
     (W      : in out Widget'Class;
      Button : Mouse_Button);
   function Handle_Scroll_Mouse_Down
     (H      : Widget_Handle;
      X, Y   : Pixel_Type;
      Button : Mouse_Button) return Boolean;
   procedure Handle_Scroll_Mouse_Move
     (H    : Widget_Handle;
      X, Y : Pixel_Type);
   procedure Handle_Scroll_Mouse_Up
     (H      : Widget_Handle;
      Button : Mouse_Button);
   procedure Handle_Scroll_Mouse_Wheel
     (W                : in out Widget'Class;
      Delta_X, Delta_Y : Pixel_Type);
   procedure Tick_Scroll_Animations (W : in out Widget'Class; DT : Duration);
   procedure Update_Scrollbar_Geometry (W : in out Widget'Class);
   --  Controls inertial/momentum continuation after wheel/drag input.
   --  When disabled, scrolling remains immediate and deterministic.
   procedure Set_Scroll_Inertia_Enabled (Enabled : Boolean := True);
   function Get_Scroll_Inertia_Enabled return Boolean;
   --  Draws widget/item debug overlays (margin/padding/content outlines).
   --  Disabled by default and intended for interactive diagnostics only.
   procedure Set_Debug_Layout_Overlay_Enabled (Enabled : Boolean := True);
   function Get_Debug_Layout_Overlay_Enabled return Boolean;

   ---------------------------------------------------------------------------
   --  Flags
   ---------------------------------------------------------------------------

   procedure Set_Flag (H : Widget_Handle; F : Widget_Flag; Value : Boolean);
   function  Has_Flag (H : Widget_Handle; F : Widget_Flag) return Boolean;

   ---------------------------------------------------------------------------
   --  Context Menu Routing
   ---------------------------------------------------------------------------

   type Context_Menu_Callback is access procedure
     (W    : Widget_Handle;
      X, Y : Pixel_Type);

   package Context_Menu_Signals is new Adi.Signal
     (Context_Menu_Callback, null);

   procedure Connect_Context_Menu
     (W : in out Widget'Class; CB : Context_Menu_Callback);
   procedure Connect_Context_Menu
     (H : Widget_Handle; CB : Context_Menu_Callback);
   function Connect_Context_Menu
     (W : in out Widget'Class; CB : Context_Menu_Callback)
      return Context_Menu_Signals.Connection_Id;
   procedure Disconnect_Context_Menu
     (W : in out Widget'Class; Id : Context_Menu_Signals.Connection_Id);
   function Has_Context_Menu (W : Widget'Class) return Boolean;
   function Has_Context_Menu (H : Widget_Handle) return Boolean;
   function Show_Context_Menu
     (W    : in out Widget'Class;
      X, Y : Pixel_Type) return Boolean;
   function Bubble_Context_Menu
     (Start : Widget_Handle;
      X, Y  : Pixel_Type) return Boolean;

   ---------------------------------------------------------------------------
   --  Dirty/Update Tracking
   ---------------------------------------------------------------------------

   procedure Mark_Dirty (W : in out Widget'Class);
   procedure Mark_Render_Dirty (W : in out Widget'Class);
   procedure Mark_Render_Dirty (H : Widget_Handle);
   procedure Mark_Clean (W : in out Widget'Class);

   --  Library-finalization escape hatch.  Adi.Window.Finalize sets this
   --  before walking its widget tree to skip dispatching On_Destroy /
   --  Clear_Items on widgets whose tagged-type scope has already been
   --  finalized — the vtable is gone by then and a dispatching call
   --  faults below the level where GNAT's signal-to-exception mapping
   --  is still active, so an exception handler cannot catch it.
   procedure Begin_Library_Finalization;
   procedure End_Library_Finalization;
   function  Is_Dirty (W : Widget'Class) return Boolean;
   function  Is_Dirty (H : Widget_Handle) return Boolean;
   function  Is_Layout_Dirty (W : Widget'Class) return Boolean;
   function  Is_Layout_Dirty (H : Widget_Handle) return Boolean;

   ---------------------------------------------------------------------------
   --  Abstract Methods - Must be implemented by derived widgets
   ---------------------------------------------------------------------------

   procedure Build_Items (W : in out Widget) is abstract;
   procedure Build_Items (H : Widget_Handle);

   ---------------------------------------------------------------------------
   --  Concrete Rendering - Generic for all widgets
   ---------------------------------------------------------------------------

   procedure Render_Items (W : in out Widget'Class; Ctx : in out Render_Context);

   --  An override replaces the items entirely; call Render_Items first
   --  to keep the CSS background and border under what it draws. Area is
   --  where to draw, with scrolling applied. The clip is already set.
   --  Leave the renderer as you found it -- widgets drawn afterwards
   --  inherit a render target left set.
   procedure Render_Content (W    : in out Widget;
                             Ctx  : in out Render_Context;
                             Area : Rectangle);

   procedure Render_Tree (W : in out Widget'Class; Ctx : in out Render_Context);
   procedure Render_Tree (H : Widget_Handle; Ctx : in out Render_Context);

   procedure Update_And_Render (W : in out Widget'Class; Ctx : in out Render_Context);

   procedure Layout (W : in out Widget) is abstract;
   procedure Layout (H : Widget_Handle);

   --  Total scrollable content height for overflow-y. Default returns the
   --  cached W.Scroll_Content_H that Update_Shared_Scroll_Layout populates
   --  from child geometries; widgets that scroll over a virtual document
   --  (no child per row) override this to report the document size without
   --  materialising the children.
   function Get_Scroll_Content_Height (W : Widget) return Pixel_Type;

   --  Whether a long press of a finger selects the word under it, before
   --  the context menu opens, as it does in text widgets. The window then
   --  delivers it to On_Long_Press. Default False.
   function Selects_Word_On_Long_Press (W : Widget) return Boolean
   is (False);
   function Selects_Word_On_Long_Press (H : Widget_Handle) return Boolean;

   --  Mouse-up within a clickable widget's bounds. Default does nothing.
   procedure On_Click (W : in out Widget) is null;
   procedure On_Click (H : Widget_Handle);

   --  Called for mouse interaction routed by the window.
   procedure On_Mouse_Down
     (W      : in out Widget;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1);
   procedure On_Mouse_Down
     (H      : Widget_Handle;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1);
   --  A finger held still where Selects_Word_On_Long_Press. By default a
   --  double click's press: On_Mouse_Down with the left button, Clicks 2.
   procedure On_Long_Press
     (W    : in out Widget;
      X, Y : Pixel_Type);
   procedure On_Long_Press
     (H    : Widget_Handle;
      X, Y : Pixel_Type);
   procedure On_Mouse_Move
     (W    : in out Widget;
      X, Y : Pixel_Type);
   procedure On_Mouse_Move
     (H    : Widget_Handle;
      X, Y : Pixel_Type);
   procedure On_Mouse_Up
     (W      : in out Widget;
      X, Y   : Pixel_Type;
      Button : Mouse_Button);
   procedure On_Mouse_Up
     (H      : Widget_Handle;
      X, Y   : Pixel_Type;
      Button : Mouse_Button);
   procedure On_Mouse_Wheel
     (W              : in out Widget;
      Delta_X, Delta_Y : Pixel_Type);
   procedure On_Mouse_Wheel
     (H                : Widget_Handle;
      Delta_X, Delta_Y : Pixel_Type);

   --  Called for key down events when this widget has focus.
   procedure On_Key_Down
     (W        : in out Widget;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean) is null;
   procedure On_Key_Down
     (H        : Widget_Handle;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean);

   --  Whether the widget acts on this key itself while focused. The
   --  window scrolls by the keys a focused widget does not take, as a
   --  browser does for a key no handler prevents, so a widget that acts
   --  on a key in On_Key_Down names it here too. One with On_Text_Input
   --  names the letter keys: a screen keyboard, as Android's, comes up
   --  for a widget that takes SDL_SCANCODE_A.
   function Takes_Key
     (W        : Widget;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod) return Boolean;
   function Takes_Key
     (H        : Widget_Handle;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod) return Boolean;

   --  Whether what the user types here is a password, which a screen
   --  keyboard must not suggest from nor remember. The window asks when
   --  the widget gets the focus, or again when that is tapped.
   function Takes_Password (W : Widget) return Boolean is (False);
   function Takes_Password (H : Widget_Handle) return Boolean;

   --  Called for key up events when this widget has focus.
   procedure On_Key_Up
     (W        : in out Widget;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean) is null;
   procedure On_Key_Up
     (H        : Widget_Handle;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean);

   --  Called for text input events when this widget has focus.
   procedure On_Text_Input (W : in out Widget; Text : String) is null;
   procedure On_Text_Input (H : Widget_Handle; Text : String);

   procedure On_Focus_Gained (W : in out Widget) is null;
   procedure On_Focus_Gained (H : Widget_Handle);
   procedure On_Focus_Lost (W : in out Widget) is null;
   procedure On_Focus_Lost (H : Widget_Handle);

   --  Called once, after the widget is registered and its library type
   --  has set its defaults: flags, owned sub-widgets, bindings.  A type
   --  defined through Adi.Widget.Extension overrides it for its own
   --  setup.  A constructor's parameters (Text, Checked, ...) are
   --  applied after it.  The widget is pinned for the call; if it
   --  raises, the widget is destroyed and the exception propagates.
   procedure On_Created (W : in out Widget) is null;

   --  Called just before a widget is destroyed (Request_Destroy).
   --  Override to clean up external references (e.g. global binding tables).
   --  Children are still intact when this is called.
   procedure On_Destroy (W : in out Widget) is null;

   ---------------------------------------------------------------------------
   --  Optional Overridable Methods
   ---------------------------------------------------------------------------

   --  Called when state changes (default: marks dirty and reapplies styles)
   procedure On_State_Changed (W : in out Widget'Class;
                               S : Widget_State;
                               Active : Boolean);

   --  Called when geometry changes (default: marks dirty)
   procedure On_Geometry_Changed (W : in out Widget'Class);

   --  Per-frame callback (default: no-op). DT is in seconds.
   procedure On_Tick (W : in out Widget; DT : Duration);

   --  Called from Set_Scroll_Offset_Y after a real change to Scroll_Offset_Y
   --  (no-op writes do not fire). Old_Offset is the value before the write,
   --  New_Offset is the post-clamp value the widget actually holds. Virtualised
   --  widgets override this to refill / recycle their item pool when the
   --  visible window moves, instead of polling from On_Tick.
   procedure On_Scroll_Changed
     (W          : in out Widget;
      Old_Offset : Pixel_Type;
      New_Offset : Pixel_Type) is null;

   ---------------------------------------------------------------------------
   --  Update/Render Cycle
   ---------------------------------------------------------------------------

   --  Full update: rebuild items if dirty, apply styles, prepare for render
   procedure Update (W : in out Widget'Class);
   procedure Update (H : Widget_Handle);


   ---------------------------------------------------------------------------
   --  Item Creation Helpers
   ---------------------------------------------------------------------------

   function Make_Panel (Part : Part_Kind;
                        Geometry : Rectangle;
                        Z_Order : Natural := 0) return Item;

   function Make_Text (Part : Part_Kind;
                       Geometry : Rectangle;
                       Content : String;
                       Z_Order : Natural := 0) return Item;

   function Make_Image (Part : Part_Kind;
                        Geometry : Rectangle;
                        Source : Image_Handle;
                        Z_Order : Natural := 0;
                        Is_Background : Boolean := False) return Item;

    ---------------------------------------------------------------------------
   --  Content Measurement
   ---------------------------------------------------------------------------

   function Measure_Content(W : Widget) return Size_2D;
   function Measure_Content(H : Widget_Handle) return Size_2D;
   function Get_Min_Size(W : Widget) return Size_2D;
   function Get_Min_Size(H : Widget_Handle) return Size_2D;
   function Get_Preferred_Size(W : Widget'Class) return Size_2D;
   function Get_Preferred_Size(H : Widget_Handle) return Size_2D;

   --  True when this overflow value makes a box scroll its content
   --  rather than grow to fit it.
   function Overflow_Is_Scrollable (V : Overflow_Value) return Boolean;

   --  Min-content size: the smallest this widget's content can be
   --  squeezed into. Advisory — the parent applies the flex rules to it.
   --  Contrast Get_Min_Size, which is the minimum the widget demands.
   --  Default zero; see docs/layout_minimums.md.
   function Get_Content_Min_Size (W : Widget) return Size_2D;
   function Get_Content_Min_Size (H : Widget_Handle) return Size_2D;

   --  The width text is actually wrapped at, given the room available.
   --
   --  Words are never broken, so a column narrower than the widest word
   --  buys no extra lines -- the text overflows instead. Every path that
   --  wraps or measures wrapped text goes through this, so measurement,
   --  layout and rendering agree on where the lines fall.
   --
   --  It is an approximation of CSS overflow-wrap: normal, not that rule
   --  itself: flooring the whole column at the widest word also lets
   --  shorter words share a line wider than the box really is. Exact
   --  behaviour needs whitespace-aware line breaking, and real
   --  overflow-wrap / word-break support to opt out of it.
   function Effective_Wrap_Width
     (Attrs     : Adi.Font.Font_Attributes;
      Content   : String;
      Available : Pixel_Type) return Pixel_Type;

   --  Content size when the widget is laid out at Assigned_Width as its
   --  own outer width -- the width-aware counterpart of Measure_Content,
   --  and like it, CSS width/height are not applied here. Override this
   --  in a widget whose height depends on its width; the default ignores
   --  the width and returns Measure_Content, which is right for every
   --  widget whose height does not.
   --
   --  It must not change observable layout state: no geometry, no
   --  committed sizes, nothing a later pass would read as fact. Internal
   --  memoisation is fine -- callers ask this speculatively, and an
   --  answer must not commit the widget to it.
   function Measure_Content_At_Width
     (W : Widget; Assigned_Width : Pixel_Type) return Size_2D;

   --  Preferred outer size at that width, with CSS sizing applied on top
   --  the way Get_Preferred_Size applies it to Measure_Content: a
   --  declared height wins over whatever the content measured. The width
   --  comes back as given -- the caller resolved it and will render at
   --  it, so resolving the widget's own width again would apply a
   --  percentage twice. Not dispatching: the widget-specific part is the
   --  primitive above.
   function Measure_At_Width
     (W : Widget'Class; Assigned_Width : Pixel_Type) return Size_2D;
   function Measure_At_Width
     (H : Widget_Handle; Assigned_Width : Pixel_Type) return Size_2D;

   --  How small a child can actually be made, per axis: its content
   --  minimum capped by a definite size it declares — CSS's specified
   --  size suggestion — and then floored by the minimum it demands and
   --  by its padding and border.
   --  Percentages resolve against a container that is itself still being
   --  measured, so they are not definite here and do not cap.
   --  Containers aggregate this rather than the raw content minimum.
   function Effective_Min_Size (W : Widget'Class) return Size_2D;
   function Effective_Min_Size (H : Widget_Handle) return Size_2D;

   --  Content minimum when the widget is laid out at Assigned_Width as
   --  its own outer width -- the width-aware counterpart of
   --  Get_Content_Min_Size. Override this in a widget whose block-axis
   --  minimum depends on the width it is given; the default ignores the
   --  width and returns Get_Content_Min_Size.
   --
   --  Same contract as Measure_Content_At_Width, and one rule beyond it:
   --  the answer must not come from geometry. The caller is deciding a
   --  width, so the width the widget happens to carry from the previous
   --  layout would make the minimum one pass late.
   function Get_Content_Min_Size_At_Width
     (W : Widget; Assigned_Width : Pixel_Type) return Size_2D;

   --  Where a box shadow lands, resolved once: the renderer draws this
   --  rectangle and culling asks whether it is worth drawing, so the
   --  two must not compute it separately.
   type Shadow_Geometry is record
      Blur     : Natural := 0;
      Spread   : Pixel_Type := 0.0;
      Offset_X : Pixel_Type := 0.0;
      Offset_Y : Pixel_Type := 0.0;
      Dst      : Rectangle := (0.0, 0.0, 0.0, 0.0);
   end record;

   function Resolve_Shadow_Geometry
     (Style : Adi.CSS_Styles.Resolved_Style;
      Geom  : Rectangle) return Shadow_Geometry;

   --  How far an outline reaches outside the border box, taken as a
   --  pixel wide at least, as a square one is drawn. Raw amounts,
   --  clamped as lengths are (Clamp_Length), because that is what the
   --  renderer draws: putting them through
   --  Length_To_Px here would make culling disagree with painting
   --  wherever a scale is not 1.
   function Outline_Expansion
     (Style : Adi.CSS_Styles.Resolved_Style) return Pixel_Type;

   --  The rectangle an item can paint into, which is not its geometry:
   --  a shadow is drawn at its own offset expanded by spread plus one and a
   --  half blur radii, and an outline sits outside the border box. Anything
   --  deciding what is worth drawing has to agree with what drawing
   --  actually covers, so both come through here.
   function Item_Paint_Bounds
     (Style : Adi.CSS_Styles.Resolved_Style;
      Geom  : Rectangle) return Rectangle;

   type Pixel_Array is array (Positive range <>) of Pixel_Type;

   --  What one child of a flex row gets: the width it is laid out at,
   --  and which line it lands on. A wrapping row is as deep as the sum
   --  of its lines, so a caller measuring one needs both.
   type Flex_Row_Item is record
      Width : Pixel_Type := 0.0;
      Line  : Positive := 1;
   end record;
   type Flex_Row_Items is array (Positive range <>) of Flex_Row_Item;

   --  The widths the in-flow children of a flex row are laid out at,
   --  in child order, given the row's content width.
   --
   --  This runs the real main-axis distribution rather than guessing at
   --  it, and stops there: cross sizing would stretch the children and
   --  contaminate an answer that was only asked how wide they are. It is
   --  a query and leaves no geometry behind.
   --
   --  Empty unless W is a flex row with in-flow children. A wrapping row
   --  is broken into lines first and each line flexes on its own, so a
   --  caller measuring one can also tell which line an item landed on.
   function Flex_Row_Child_Widths
     (W : Widget'Class; Content_Width : Pixel_Type) return Flex_Row_Items;

   --  The main-axis size a flex item is laid out from before it grows or
   --  shrinks. A definite flex-basis is exactly that basis -- including
   --  zero, which is a demand for nothing -- and otherwise the item's own
   --  content size at the width it is being given.
   --
   --  Aggregation and the flex algorithm both resolve the base through
   --  here, so a container cannot reserve room on one rule while the
   --  layout places on another. Pass Unknown_Assigned_Width when no width
   --  has been decided yet; the base then comes from the unconstrained
   --  preferred size.
   Unknown_Assigned_Width : constant Pixel_Type := -1.0;

   function Resolved_Flex_Base
     (Child          : Widget'Class;
      Direction      : Flex_Direction_Value;
      Assigned_Width : Pixel_Type;
      Container_Main : Pixel_Type) return Pixel_Type;

   --  Effective_Min_Size at that width. Not dispatching: the
   --  widget-specific part is the primitive above.
   function Effective_Min_Size_At_Width
     (W : Widget'Class; Assigned_Width : Pixel_Type) return Size_2D;
   function Effective_Min_Size_At_Width
     (H : Widget_Handle; Assigned_Width : Pixel_Type) return Size_2D;

   ---------------------------------------------------------------------------
   --  Flex Layout
   ---------------------------------------------------------------------------

   procedure Perform_Flex_Layout(W : in out Widget'Class);

   --  Item-based flex layout: positions a list of Layout_Items based on
   --  flex properties. This allows widgets to use flex layout for their
   --  internal items (not just child widgets).
   procedure Perform_Item_Flex_Layout
      (Container_Geom  : Rectangle;
       Container_Style : Resolved_Style;
       Items           : in out Layout_Item_List.Vector)
     with Pre => Container_Geom.Width >= 0.0 and then Container_Geom.Height >= 0.0;

   --  Check if widget uses flex display
   function Is_Flex_Container(W : Widget'Class) return Boolean;
   procedure Rebuild_All_Items (W : in out Widget'Class);
   procedure Rebuild_All_Items (H : Widget_Handle);
   procedure Layout_Tree (W : in out Widget'Class);
   procedure Layout_Tree (H : Widget_Handle);

   ---------------------------------------------------------------------------
   --  Animation
   ---------------------------------------------------------------------------

   --  Advance all active transitions by DT seconds, recursing to children
   procedure Tick_Animations (W : in out Widget'Class; DT : Duration);
   procedure Tick_Animations (H : Widget_Handle; DT : Duration);

   --  A tick reaches a widget while it or something under it wants
   --  one, and the tick that finds nothing left is the last until this
   --  raises it again. An overriding On_Tick that can do work on a
   --  later tick calls this where that work runs.
   procedure Request_Tick (W : in out Widget'Class);
   procedure Request_Tick (H : Widget_Handle);

   ---------------------------------------------------------------------------
   --  Per-frame performance counters (debug stats overlay)
   ---------------------------------------------------------------------------

   procedure Reset_Perf_Counters;
   --  Resolves counts every call; hits, memo hits and computes partition it.
   function Get_Perf_Style_Resolves return Natural;
   function Get_Perf_Style_Hits return Natural;
   function Get_Perf_Style_Memo_Hits return Natural;
   function Get_Perf_Style_Computes return Natural;
   function Get_Perf_Layout_Calls return Natural;
   function Get_Perf_Layout_Skips return Natural;
   function Get_Perf_Pref_Calls return Natural;
   function Get_Perf_Pref_Hits return Natural;
   --  One per entry into Tick_Animations, a pruned root included.
   function Get_Perf_Tick_Visits return Natural;

   --  Adi.CSS_Source's memo over the styles a (tag, classes, id) triple
   --  folds to. Counted here so one reset covers every style counter.
   procedure Note_Selector_Memo_Hit;
   procedure Note_Selector_Memo_Miss;
   function Get_Perf_Selector_Memo_Hits return Natural;
   function Get_Perf_Selector_Memo_Misses return Natural;

   ---------------------------------------------------------------------------
   --  Layout helper for containers: lay out a child and mark its epoch
   --  so Layout_Tree will not re-lay-out it. A child given less than its
   --  padding and border takes that much, keeping its top edge and the
   --  one its parent's direction starts at.
   ---------------------------------------------------------------------------

   procedure Layout_Child (Child : in out Widget'Class);

private

   ---------------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ---------------------------------------------------------------------------

   --  Entries the global resolved-style memo holds: a part's resolution
   --  keyed by its styles, states, properties, inherited direction and
   --  font generation. Past it the memo is emptied and fills again from
   --  the next resolution.
   Max_Global_Resolved_Entries : constant := 32_768;

   --  For a widget that steps once per wheel notch: adds Delta_Y to
   --  Accum and answers +1 or -1 when a whole notch has gathered, else 0.
   --  A touchpad reports a notch in fractions; a turn back drops what
   --  the other way had gathered.
   function Wheel_Notch
     (Accum : in out Pixel_Type; Delta_Y : Pixel_Type) return Integer;

   --  Widgets are reached through Widget_Handle.  The pointer type, the
   --  resolver and the registrar are here so the library's own child
   --  packages can build widgets; defining one outside the library goes
   --  through Adi.Widget.Extension.
   type Widget_Access is access all Widget'Class;

   --  Null for a null handle and for a stale one.  Prefer Borrow, which
   --  pins.
   function Resolve_Handle (H : Widget_Handle) return Widget_Access;

   ---------------------------------------------------------------------------
   --  Construction levels
   --
   --  A library widget type adds to its parent's construction through
   --  one setup procedure, registered against its tag by instantiating
   --  Setup_Level in its package body (in the generic body for a generic
   --  widget, so every instance registers its own type).  Registration
   --  runs every level from Widget's down to the widget's own type, then
   --  On_Created.  A level runs once, after the widget is registered, so
   --  it has a handle.  Private to the library: a type defined outside it
   --  gets every library level and uses On_Created for its own setup.
   ---------------------------------------------------------------------------

   generic
      type Level is new Widget with private;
      with procedure Setup (W : in out Level);
   package Setup_Level is
   end Setup_Level;

   --  Register a freshly allocated widget in the global store, run its
   --  construction levels and On_Created with it pinned, and give back
   --  its handle.  Called from each widget's Create function, before it
   --  applies its parameters.  Obj is released when registration fails;
   --  a widget whose construction raises is destroyed before the
   --  exception propagates.
   procedure Register_Widget (Obj : not null Widget_Access);

   ---------------------------------------------------------------------------
   --  Private Package Instantiations
   ---------------------------------------------------------------------------

   package Widget_List is new
     Ada.Containers.Doubly_Linked_Lists (Widget_Access);

   --  True for widgets that scroll their own content without being
   --  scroll containers — a text input slides its line sideways as you
   --  type, so what moved out of view must not be drawn beside the
   --  field. It is the equivalent of a browser's user-agent
   --  `overflow: hidden` on an input: dispatching, so a derived widget
   --  such as a value input inherits it, and private, so a stylesheet
   --  cannot switch it off. It clips only the parts the widget scrolls.
   function Clips_Own_Content (W : Widget) return Boolean;

   --  Tab, or Shift+Tab (Backward), for a widget holding what takes the
   --  keyboard but is no widget, as an Html_View's links: moves to the
   --  next of it, or Entering, the focus come by that key from another
   --  widget, to the first. False with none further that way: the window
   --  then moves the focus on. The window asks through Window_Bridge.
   function Tab_Within
     (W : in out Widget; Backward, Entering : Boolean) return Boolean;

   --  One background layer ready to paint: Gradient, or Image where it
   --  has no stops, over Tile, relative to the item's box, and repeated
   --  or not along each axis.
   type Painted_Layer is record
      Image              : Image_Handle := Null_Image_Handle;
      Gradient           : Linear_Gradient_Value;
      Tile               : Rectangle := (0.0, 0.0, 0.0, 0.0);
      Repeat_X, Repeat_Y : Boolean := False;
   end record;

   package Painted_Layer_Vectors is new
     Ada.Containers.Vectors (Positive, Painted_Layer);

   --  The images of panel item Index's background, the top one first;
   --  painted above its color and beneath its border, within Shape,
   --  relative to its box. Its corners are cut by Radii, which is for
   --  the images to follow (Drawn_Layer). None here: a widget's gradient
   --  is the panel's, its picture an item of its own.
   function Background_Layers
     (W : in out Widget; Index : Positive; Shape : Rectangle; Radii : Corner_Pixels)
      return Painted_Layer_Vectors.Vector;

   --  L as an image of its own, over Width by Height, which L.Tile is
   --  relative to, its corners rounded; none where it cannot be made.
   function Drawn_Layer
     (L : Painted_Layer; Width, Height : Positive; Radii : Corner_Pixels) return Image_Owner;

   --  Kept private so no consumer can drop another subsystem's
   --  subscription with Disconnect_All.
   Scroll_Changed : Scroll_Signals.Signal;

   ---------------------------------------------------------------------------
   --  Remembered Measurements
   ---------------------------------------------------------------------------

   --  What a widget is measured for: what it demands (Get_Min_Size), the
   --  least its content takes, or what it prefers.
   type Size_Basis is (Demanded, Content_Minimum, Preferred);

   --  What a measurement holds for: one layout, and the widget's style,
   --  content (Mark_Dirty), states and geometry. No layout is
   --  Natural'Last.
   type Measure_Key is record
      Epoch, Laid_Out : Natural := Natural'Last;
      Style, Content  : Natural := 0;
      States          : Widget_States := No_States;
      Width, Height   : Pixel_Type := 0.0;
   end record;

   type Measured_Size is record
      Known : Boolean := False;
      --  The width it was asked at.
      Width : Pixel_Type := 0.0;
      Size  : Size_2D := (0.0, 0.0);
   end record;

   --  One without a width and the last at one, for each basis.
   type Measured_Sizes is array (Size_Basis, Boolean) of Measured_Size;

   ---------------------------------------------------------------------------
   --  Widget Record
   ---------------------------------------------------------------------------

   --  One bit per Widget_State, at Widget_State'Pos. The resolved-style
   --  memo keys on this form.
   subtype Packed_State_Bits is Interfaces.Unsigned_16;

   pragma Compile_Time_Error
     (Widget_State'Pos (Widget_State'Last) >= Packed_State_Bits'Size,
      "Widget_State outgrew Packed_State_Bits: a literal past the "
      & "sixteenth packs to zero and aliases onto State_Normal");

   --  Key hash of the resolved-style memo. Named here so a test can
   --  reach values the memo cannot be driven to by constructing widgets.
   --  The two style handles arrive as their store indexes, which is what
   --  the digest reads them as.
   function Resolved_Cache_Hash
     (Part_Handle, Main_Handle : Natural;
      Widget_State_Bits, Part_State_Bits,
      Main_Part_State_Bits     : Packed_State_Bits;
      Font_Gen                 : Adi.Font.Font_Generation;
      Assigned                 : Adi.Widget_Properties.Property_Assignment)
      return Ada.Containers.Hash_Type;

   --  Entries the resolved-style memo holds. It is cleared wholesale at
   --  its cap, so this rises and falls.
   Resolved_Memo_Entries : Natural := 0;

   --  Animation state per part
   type Part_Transition_Array is array (Part_Kind) of Part_Transition;
   type Part_Resolved_Array is array (Part_Kind) of Resolved_Handle;
   type Part_Initialized_Array is array (Part_Kind) of Boolean;
   type Part_State_Array is array (Part_Kind) of Widget_States;

   function Allocate_Widget_Id return Natural;

   type Children_Generation is mod 2 ** 32;

   type Widget is abstract tagged limited record
      --  Unique identifier (monotonically increasing, assigned at creation)
      Widget_Id : Natural := Allocate_Widget_Id;

      --  Handle store slot (set by Register, used by Get_Handle).
      --  Stored as raw Naturals because Widget_Stores is instantiated
      --  after the full type declaration (Ada elaboration order).
      Store_Index : Natural := 0;
      Store_Gen   : Natural := 0;

      --  Hierarchy
      Parent   : access Widget'Class := null;
      --  Moves each time the widget is put under a parent (Add_Child):
      --  a container keeping its own record of a child tells it apart
      --  from the same widget put back later.
      Attach_Gen : Children_Generation := 0;
      Children : Widget_List.List;
      --  Moves whenever a node leaves Children (Remove_Child, a
      --  destruction's clear): a walk holding a cursor into them starts
      --  again, as the node it holds may be gone.
      Children_Gen : Children_Generation := 0;
      --  Layout and render walks rooted here under way: the tree below
      --  may not change (Tree_Busy). Walks_Below: those rooted below:
      --  this widget may not leave its parent or be destroyed.
      Walks       : Natural := 0;
      Walks_Below : Natural := 0;
      --  Set when a teardown reaches the widget, cleared again if the
      --  teardown is cut short: a Destroy of it, or of one below, does
      --  nothing, and their children may not change (Tree_Busy).
      Destroying  : Boolean := False;
      --  A window's root or one of its overlays, as the window marks it
      --  through Window_Bridge: no child, nor another root or overlay
      --  (Program_Error).
      Window_Top  : Boolean := False;

      --  Geometry
      Geometry : Rectangle := (0.0, 0.0, 0.0, 0.0);

      --  State
      States      : Widget_States := No_States;
      Part_States : Part_State_Array := [others => No_States];
      --  Domain state the application set, interned. A widget naming no
      --  property holds the empty assignment.
      Properties  : Adi.Widget_Properties.Property_Assignment :=
        Adi.Widget_Properties.Empty_Assignment;
      Dirty       : Boolean := True;
      Layout_Dirty : Boolean := True;
      Style_Version        : Natural := 0;
      Last_Applied_Version : Natural := 0;
      Flags       : Widget_Flags := Default_Flags;

      --  Styling - each part names an interned style
      Part_Styles : Part_Style_Array := Empty_Part_Styles;

      --  Renderable items (built by derived widgets)
      Items : Items_List.Vector;

      --  Resolved style cache (auto-invalidated by key mismatch).
      --  Keyed on (Style_Version, effective states via Get_States,
      --  Part_States(P)) so inherited :disabled is handled correctly.
      Cached_Resolved      : Part_Resolved_Array;
      Cached_Resolved_Init : Part_Initialized_Array := [others => False];
      Cached_Style_Version : Natural := 0;
      Cached_Eff_States    : Widget_States := No_States;
      --  The font environment those cached styles were resolved against.
      Cached_Font_Gen      : Adi.Font.Font_Generation := 0;
      --  The store generation they name entries in. A store that has
      --  cleared since leaves every handle here pointing nowhere.
      Cached_Store_Gen     : Natural := 0;
      Cached_Part_States   : Part_State_Array := [others => No_States];
      --  The direction the cached styles took from the parent widget,
      --  and the parent's direction as last read, good while
      --  Cached_Dir_Gen is the current direction generation; and the
      --  direction the main part last resolved to.
      Cached_Resolved_Dir  : Direction_Value := Dir_LTR;
      Cached_Inherited_Dir : Direction_Value := Dir_LTR;
      Cached_Dir_Gen       : Natural := Natural'Last;
      Own_Direction        : Direction_Value := Dir_LTR;

      --  Layout epoch for duplicate-call elimination.
      Last_Layout_Epoch : Natural := 0;

      --  Content version: bumped by Mark_Dirty (text changes, child
      --  add/remove, etc.).  Propagates to parents since Mark_Dirty
      --  recurses upward.  Used by the pref-size cache to detect
      --  content mutations that don't affect Style_Version.
      Content_Version : Natural := 0;

      --  What the widget answered while Measured_For held.
      Measured_For : Measure_Key;
      Measured     : Measured_Sizes;

      --  Animation state
      Transitions       : Part_Transition_Array := [others => No_Part_Transition];
      Last_Target       : Part_Resolved_Array;
      Last_Target_Init  : Part_Initialized_Array := [others => False];
      Has_Any_Animation : Boolean := False;
      --  The store generation Last_Target and Transitions name.
      Target_Store_Gen  : Natural := 0;

      --  A tick descends into a widget while this holds and stops at its
      --  parent otherwise.  Request_Tick raises it along the whole
      --  parent chain, so a widget wanting a tick is reachable from
      --  every root above it; a widget's own tick is the only thing that
      --  lowers it, and it lowers it having asked the widget, its
      --  transitions and its subtree what is left.
      Ticks_Wanted      : Boolean := True;
      --  A widget type the library never saw cannot be asked what its
      --  On_Tick wants, so it is not asked and is ticked always.
      --  Adi.Widget.Extension sets it.
      Always_Ticks      : Boolean := False;

      --  Shared vertical scrolling state for overflow:auto/scroll
      Scroll_Offset_Y     : Pixel_Type := 0.0;
      Scroll_Content_H    : Pixel_Type := 0.0;
      Scroll_Viewport_H   : Pixel_Type := 0.0;
      Scroll_Track_Geom   : Rectangle := (0.0, 0.0, 0.0, 0.0);
      Scroll_Knob_Geom    : Rectangle := (0.0, 0.0, 0.0, 0.0);
      Scroll_Show_Bar     : Boolean := False;
      Scroll_Dragging     : Boolean := False;
      Scroll_Drag_Offset  : Pixel_Type := 0.0;
      Scroll_Velocity_Y   : Pixel_Type := 0.0;
      Scroll_Offset_X     : Pixel_Type := 0.0;
      Scroll_Velocity_X   : Pixel_Type := 0.0;
      --  The bar across, as the one down
      Scroll_X_Track_Geom : Rectangle := (0.0, 0.0, 0.0, 0.0);
      Scroll_X_Knob_Geom  : Rectangle := (0.0, 0.0, 0.0, 0.0);
      Scroll_X_Show_Bar   : Boolean := False;
      Scroll_Dragging_X   : Boolean := False;
      Scroll_Drag_Offset_X : Pixel_Type := 0.0;
      --  Horizontal extent: Scroll_Content_W from Scroll_Content_X, where
      --  the children begin relative to the content box's left edge
      --  (never positive).
      Scroll_Content_W    : Pixel_Type := 0.0;
      Scroll_Content_X    : Pixel_Type := 0.0;
      Scroll_Viewport_W   : Pixel_Type := 0.0;
      --  The extents were last taken from children.
      Scroll_From_Children : Boolean := False;
      Context_Menu_Sig    : Context_Menu_Signals.Signal;

      --  Floating label overlay (any widget can have a label)
      Label_Text      : Unbounded_String := Null_Unbounded_String;
      Label_Item_Base : Natural := 0;
   end record;

   ---------------------------------------------------------------------------
   --  Handle Store instantiation (must come after Widget's full definition)
   ---------------------------------------------------------------------------

   package Widget_Stores is new Adi.Handle_Store (Widget, Widget_Access);

   type Widget_Handle is record
      Id : Widget_Stores.Object_Id := Widget_Stores.Null_Id;
   end record;

   --  Register_Widget, answering the widget's Id.  Obj may be gone by
   --  the time this returns, if On_Created destroyed it.
   procedure Register_Widget
     (Obj : not null Widget_Access;
      Id  : out Widget_Stores.Object_Id);

   Null_Handle : constant Widget_Handle := (Id => Widget_Stores.Null_Id);

   --  Handles in order, for a container keeping a record of its children
   --  (List_Box's rows). Instantiated here: GNAT 16.1 fails on it inside
   --  an instance of a generic child.
   package Handle_Vectors is new Ada.Containers.Vectors (Positive, Widget_Handle);

   --  How the layers above are told a widget is going away.  Installed
   --  through Adi.Widget.Window_Bridge, which is the only unit that may
   --  add to it, and read by Destroy.  Here rather than in the visible
   --  part because it is not public API, and not in the body because a
   --  child has to reach it -- Adi.Widget is Elaborate_Body, so its body
   --  cannot with its own child.
   --
   --  A list rather than one slot: the window layer drops its references
   --  to the widget, and the styling layer prunes its bindings, and
   --  neither knows about the other.
   type Destroy_Notice_Proc is access procedure (H : Widget_Handle);
   package Destroy_Notice_Vectors is new
     Ada.Containers.Vectors (Positive, Destroy_Notice_Proc);
   Destroy_Notices : Destroy_Notice_Vectors.Vector;

   --  Whether the window holding a widget is laying out, measuring or
   --  drawing one of its trees: then no tree of it may change
   --  (Tree_Busy). Installed through Adi.Widget.Window_Bridge.
   type Busy_Query_Func is access function (H : Widget_Handle) return Boolean;
   Window_Busy : Busy_Query_Func := null;

   --  Moves a window's hover to a widget, as if the pointer were there,
   --  until the pointer next moves. Installed through Window_Bridge.
   type Hover_Proc is access procedure (H : Widget_Handle);
   Hover_In_Window : Hover_Proc := null;

   type Widget_Ref (Ptr : access Widget'Class) is
     limited new Ada.Finalization.Limited_Controlled with record
       Id : Widget_Stores.Object_Id := Widget_Stores.Null_Id;
     end record;
   overriding procedure Finalize (R : in out Widget_Ref);

   --  W pinned for the life of the object when it is registered and not
   --  yet being destroyed (one being destroyed is pinned by whoever kept
   --  it): a callback under the holder may destroy W, whose free waits
   --  for the pin. Visits of children, and an Html_View lending its
   --  document, hold one.
   type Widget_Pin (W : not null access Widget'Class) is
     limited new Ada.Finalization.Limited_Controlled with record
       Id : Widget_Stores.Object_Id := Widget_Stores.Null_Id;
     end record;
   overriding procedure Initialize (P : in out Widget_Pin);
   overriding procedure Finalize (P : in out Widget_Pin);

   --  Whether W or a widget above it is being destroyed.
   function In_Destroyed_Tree (W : Widget'Class) return Boolean;

   --  Layout (W) counted as a walk rooted at W, for a caller laying out
   --  a widget outside Layout_Tree.
   procedure Layout_Walked (W : in out Widget'Class);

   --  A pointer held down drags once it is further than this from where
   --  it went down, on either axis.
   Drag_Threshold_Px : constant Pixel_Type := 4.0;
   function Is_Drag (DX, DY : Pixel_Type) return Boolean is
     (abs DX > Drag_Threshold_Px or else abs DY > Drag_Threshold_Px);

   --  The pin Widget_Pin takes, for a holder that is not one: Id is
   --  Null_Id when none was taken.
   procedure Pin_Widget (W : Widget'Class; Id : out Widget_Stores.Object_Id);
   procedure Unpin_Widget (Id : Widget_Stores.Object_Id);

   procedure Set_Label (W : in out Widget'Class; Label : String);
   function  Get_Label (W : Widget'Class) return String;
   function  Get_Id (W : Widget'Class) return Natural;

   procedure Set_State (W : in out Widget'Class; S : Widget_State; Active : Boolean);
   function  Has_State (W : Widget'Class; S : Widget_State) return Boolean;
   function  Get_States (W : Widget'Class) return Widget_States;
   procedure Set_Part_State (W : in out Widget'Class;
                             P : Part_Kind;
                             S : Widget_State;
                             Active : Boolean);
   function  Get_Part_States (W : Widget'Class; P : Part_Kind)
      return Widget_States;
   procedure Clear_States (W : in out Widget'Class);
   procedure Clear_Part_States (W : in out Widget'Class);
   procedure Set_Property (W : in out Widget'Class;
                           V : Adi.Widget_Properties.Property_Value);
   procedure Clear_Property (W : in out Widget'Class;
                             P : Adi.Widget_Properties.Property);
   function  Get_Property (W : Widget'Class;
                           P : Adi.Widget_Properties.Property)
     return Adi.Widget_Properties.Property_Value;
   function  Has_Property (W : Widget'Class;
                           P : Adi.Widget_Properties.Property)
     return Boolean;
   function  Get_Properties (W : Widget'Class)
     return Adi.Widget_Properties.Property_Assignment;
   procedure Set_Hovered  (W : in out Widget'Class; Value : Boolean := True);
   procedure Set_Pressed  (W : in out Widget'Class; Value : Boolean := True);
   procedure Set_Focused  (W : in out Widget'Class; Value : Boolean := True);
   procedure Set_Disabled (W : in out Widget'Class; Value : Boolean := True);
   function  Is_Disabled  (W : Widget'Class) return Boolean;
   procedure Set_Selected (W : in out Widget'Class; Value : Boolean := True);

   procedure Set_Part_Style (W : in out Widget'Class;
                             P : Part_Kind;
                             S : Widget_Style);
   function  Get_Part_Style (W : Widget'Class;
                             P : Part_Kind) return Widget_Style;
   function  Get_Part_Style_Rules (W : Widget'Class;
                                   P : Part_Kind) return Style_Rules;
   function  Get_Part_Rule_Slots (W : Widget'Class;
                                  P : Part_Kind) return Rule_Slots;
   function  Get_Resolved_Part_Style (W : Widget'Class;
                                      P : Part_Kind) return Resolved_Style;

   --  The part's stored value in place, as Get_Resolved_Part_Handle
   --  answers it but not counted as a lookup: for a reader taking it
   --  again after a dispatching call, which a stored value read before
   --  the call does not stand across.
   function  Part_Style_Again (W : Widget'Class;
                               P : Part_Kind) return not null Const_Style_Access;

   procedure Set_Geometry (W : in out Widget'Class; G : Rectangle);

   --  W's padding and border alone, the least its border box measures: a
   --  content size is no less than nothing (CSS Sizing 3, 3.3).
   function  Least_Size (W : Widget'Class) return Size_2D;

   function  Get_Content_Box (W : Widget'Class) return Rectangle;

   procedure Set_Flag (W : in out Widget'Class; F : Widget_Flag; Value : Boolean);
   function  Has_Flag (W : Widget'Class; F : Widget_Flag) return Boolean;

   --  Whether the widget takes part in layout: hidden or `display: none`
   --  widgets keep their place among their siblings and contribute nothing.
   function Widget_Participates (W : Widget'Class) return Boolean;

   procedure Add_Child    (W : in out Widget'Class; C : Widget_Handle);
   procedure Add_Child    (W : in out Widget'Class; C : access Widget'Class);
   procedure Remove_Child (W : in out Widget'Class; C : access Widget'Class);
   procedure Set_Parent   (W : in out Widget'Class; P : access Widget'Class);
   function  Get_Parent   (W : Widget'Class) return access Widget'Class;
   function  Get_Parent_Handle (W : Widget'Class) return Widget_Handle;
   function  Child_Count  (W : Widget'Class) return Natural;
   function  Get_Child    (W : Widget'Class; Index : Positive)
      return Widget_Access;
   function  Get_Child_Handle (W : Widget'Class; Index : Positive)
      return Widget_Handle;

   procedure CSS_Color_To_SDL
      (C : Color_Value;
       R, G, B, A : out Adi.SDL.Uint8);

   --  Where a flex container's absolute child, a W by H border box, is
   --  put: aligned in Box, the container's content box, as its only item,
   --  both of a fixed size (CSS Flexbox 4.1). That box is its line, so
   --  align-content has no say, and stretch is flex-start.
   function Static_In_Flex
     (Container : Adi.Layout_Util.Flex_Layout_Context; Box : Rectangle;
      Item      : Resolved_Style; M : Adi.Layout_Util.Edge_Pixels; W, H : Pixel_Type) return Point;

   --  Where a W by H absolute box goes in its containing block, whose
   --  direction RTL gives. L, R, T and B are its insets, Pixel_Type'Last
   --  for auto; M its margins, an auto one zero, which between two insets
   --  shares what they leave (CSS 2.1 10.3.7, 10.6.4); Static, where the
   --  flow puts it on an axis without insets.
   function Absolute_Corner
     (Style      : Resolved_Style;
      RTL        : Boolean;
      CB         : Rectangle;
      L, R, T, B : Pixel_Type;
      W, H       : Pixel_Type;
      M          : Adi.Layout_Util.Edge_Pixels;
      Static     : Point) return Point;

   --  Children in layout and not absolutely positioned.
   function In_Flow_Count (W : Widget'Class) return Natural;

   --  What Maximum leaves of a content minimum (CSS Flexbox 4.5). A
   --  percentage has no container to resolve against here.
   function Capped (Content : Pixel_Type; Maximum : Size_Value) return Pixel_Type;

   --  Get_Min_Size, and Get_Content_Min_Size or, where Width is known,
   --  Get_Content_Min_Size_At_Width, asked once a layout as
   --  Get_Preferred_Size and Measure_At_Width are.
   function Demanded_Size (W : Widget'Class) return Size_2D;
   function Content_Least
     (W : Widget'Class; Width : Pixel_Type := Unknown_Assigned_Width) return Size_2D;

   --  The content size of W, laid out as a grid (Adi.Grid_Placement), in
   --  a content box of Width where that is known. The minimums' width is
   --  one at any Width.
   function Grid_Content_Size
     (W : Widget'Class; Basis : Size_Basis; Width : Pixel_Type := Unknown_Assigned_Width)
      return Size_2D;

   --  W's children laid out in its grid, and its columns, implicit ones
   --  included. One that prefers no height takes Row_Height.
   procedure Perform_Grid_Layout
     (W : in out Widget'Class; Columns : out Natural; Row_Height : Pixel_Type := 0.0);

   --  Position layout helpers (shared by flex and grid layout paths)
   procedure Position_Absolute_Child
     (Child       : in out Widget'Class;
      Child_Style : Resolved_Style;
      Container   : Rectangle);

   procedure Apply_Relative_Offset
     (Child     : in out Widget'Class;
      Container : Rectangle);

end Adi.Widget;
