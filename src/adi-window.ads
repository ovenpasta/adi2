--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Finalization;
with Ada.Containers.Vectors;
with Adi.Core;       use Adi.Core;
with Adi.CSS_Styles;
with Adi.Widget;     use Adi.Widget;
with Adi.Render;     use Adi.Render;
with Adi.SDL.Video;  use Adi.SDL.Video;
with Adi.SDL.Render; use Adi.SDL.Render;
with Adi.SDL.Events;
with Adi.Signal;
with Adi.Handle_Store;
with Adi.Texture_Cache;
with Adi.Build_Target;

package Adi.Window is
    --  Windows and their handles belong to the thread that runs the
    --  event loop. The handle store is not synchronized, and the
    --  operations below validate a handle and then work through an
    --  unpinned pointer, which only holds while nothing else can destroy
    --  a window in between. A worker task hands work back with
    --  Adi.Dispatch.Post rather than calling these directly; the queue
    --  drains on the event-loop thread, where the same rule applies to
    --  the callback it runs.
    type Window is new Ada.Finalization.Limited_Controlled with private;
    type Window_Handle is private;
    Null_Window_Handle : constant Window_Handle;

    function Create_Window_Handle (Title     : String;
                                    S         : Size_2D;
                                    Maximized : Boolean := False)
      return Window_Handle;

    --  Renderers in order of preference. The literals are in
    --  Adi.Render_Drivers; Adi.Build_Target.Render_Driver admits only
    --  those SDL builds for this platform.
    type Render_Driver_List is
      array (Positive range <>) of Adi.Build_Target.Render_Driver;

    --  Ask SDL for a 2D renderer, or for the first of several that it can
    --  build. Only a request: if none of them can be built on this
    --  machine, the window gets SDL's default renderer, so call
    --  Render_Driver afterwards to find out what happened rather than
    --  assuming.
    --
    --  Applies to the windows created after it. Matters to an
    --  application that draws with OpenGL itself, because a GL texture
    --  cannot be handed to a Direct3D or Metal renderer -- and those are
    --  the defaults on Windows and macOS.
    procedure Prefer_Render_Driver (Driver : Adi.Build_Target.Render_Driver);
    procedure Prefer_Render_Driver (Drivers : Render_Driver_List)
      with Pre => Drivers'Length > 0;

    --  The backend SDL actually built, e.g. "opengl". Empty if the window
    --  has no renderer.
    function Render_Driver (W : Window) return String;
    function Render_Driver (H : Window_Handle) return String;

    --  A window size carrying its own unit, so the caller states whether
    --  it means framebuffer pixels or something that scales with the
    --  display. S : Size_2D above is unchanged: it is handed to SDL as
    --  window coordinates, which equal pixels only where the pixel
    --  density is 1 -- not on macOS or Wayland.
    --
    --    pix  target framebuffer pixels
    --    dp   multiplied by the window's display scale; UI zoom does not
    --         resize the native window
    --    px   uses that display scale when Set_Px_Maps_To_Dip is enabled
    --    %    fraction of the display's usable bounds
    --
    --  A size is a request: window coordinates are integers and the
    --  window manager may constrain them, so the size a window ends up
    --  with is whatever SDL reports afterwards.
    type Window_Extent is private;

    --  Raises Constraint_Error for units that cannot describe a window:
    --  em and rem have no font context here, and vw/vh would resolve
    --  against the viewport being defined.
    function Extent
      (Width, Height : Adi.CSS_Styles.Length_Value) return Window_Extent;

    function Create_Window_Handle (Title     : String;
                                    S         : Window_Extent;
                                    Maximized : Boolean := False)
      return Window_Handle;

    --  Both sizes a caller needs: what the framebuffer should end up
    --  being, and what SDL_CreateWindow/SDL_SetWindowSize take, which is
    --  the same thing divided by the window's pixel density. The two
    --  differ on macOS and Wayland.
    type Resolved_Extent is record
       Pixels : Size_2D;
       Coords : Size_2D;
    end record;

    --  Pure: every input is explicit so the platform combinations can be
    --  tested without a display. Usable is in window coordinates, as SDL
    --  reports display bounds.
    function Resolve_Extent
      (E              : Window_Extent;
       Display_Scale  : Pixel_Type;
       Pixel_Density  : Pixel_Type;
       Usable         : Size_2D;
       Px_Maps_To_Dip : Boolean) return Resolved_Extent;
    function Get_Handle (W : Window) return Window_Handle;
    function Is_Valid (H : Window_Handle) return Boolean;
    type Window_Ref (Ptr : access Window'Class) is
      limited new Ada.Finalization.Limited_Controlled with private
      with Implicit_Dereference => Ptr;
    function Borrow (H : Window_Handle) return Window_Ref;
    --  Destroys the window's trees, then the window, and nulls H.
    --  Tree_Busy, nothing changed, while one of its trees is laid out,
    --  measured or drawn. An exception from a tree's teardown does not
    --  stop it: the first is raised again at the end. A tree left
    --  standing, or Storage_Error, keeps the window, and H, with what is
    --  left of its trees, to destroy again. A Destroy of the window from
    --  its teardown does nothing.
    procedure Destroy (H : in out Window_Handle);
    --  Gives a window whose graphics device was reset or lost a new
    --  renderer, on which its textures and text are made again as it is
    --  next drawn, tells Device_Reset, and carries out the destroys queued
    --  under a callback. Raises at the end what a handler did, or
    --  Adi.SDL.SDL_Error, at each call until it can, when SDL has no
    --  renderer for a window.
    procedure Pump_Window_Store;

    procedure Update (W : in out Window);

    procedure Render (W : in out Window);

    --  Program_Error for a widget that has a parent, or that is a root
    --  or overlay of a window, this one's root excepted; Tree_Busy while
    --  the window is being destroyed.
    procedure Set_Root (W : in out Window; Root : Widget_Handle);
    procedure Set_Root (H : Window_Handle; Root : Widget_Handle);
    function Get_Root_Handle (W : Window) return Widget_Handle;
    function Get_Root_Handle (H : Window_Handle) return Widget_Handle;
    --  The window that currently contains a widget in its root tree or
    --  overlay tree. Null_Window_Handle when no live window does.
    function Find_Host_Window
      (Node : Widget_Handle) return Window_Handle;

    procedure Set_Enforce_Layout_Min_Size
      (W       : in out Window;
       Enabled : Boolean := True);
    procedure Set_Enforce_Layout_Min_Size
      (H       : Window_Handle;
       Enabled : Boolean := True);
    function Get_Enforce_Layout_Min_Size (W : Window) return Boolean;
    function Get_Enforce_Layout_Min_Size (H : Window_Handle) return Boolean;

    --  App-level user scaling layered on top of the OS display scale.
    --  UI scale affects logical layout units such as dp/dip.
    --  Text scale affects font-related pixel conversion only.
    --  Both settings are currently process-global; setting them through a
    --  window also invalidates that window's root and overlays for relayout.
    procedure Set_UI_Scale (W : in out Window; Scale : Pixel_Type);
    procedure Set_UI_Scale (H : Window_Handle; Scale : Pixel_Type);
    function Get_UI_Scale (W : Window) return Pixel_Type;
    function Get_UI_Scale (H : Window_Handle) return Pixel_Type;

    procedure Set_Text_Scale (W : in out Window; Scale : Pixel_Type);
    procedure Set_Text_Scale (H : Window_Handle; Scale : Pixel_Type);
    function Get_Text_Scale (W : Window) return Pixel_Type;
    function Get_Text_Scale (H : Window_Handle) return Pixel_Type;

    --  Root font size used for CSS `rem` units (default 16px).
    --  Accepts any CSS length unit (px, dip, vh, …); the pixel value is
    --  recomputed each frame so dip/vh values track the current scale.
    --  Setting this through a window invalidates the window for relayout.
    procedure Set_Root_Font_Size
      (W    : in out Window;
       Size : Adi.CSS_Styles.Length_Value);
    procedure Set_Root_Font_Size
      (H    : Window_Handle;
       Size : Adi.CSS_Styles.Length_Value);
    function Get_Root_Font_Size (W : Window)
      return Adi.CSS_Styles.Length_Value;
    function Get_Root_Font_Size (H : Window_Handle)
      return Adi.CSS_Styles.Length_Value;

    --  Window state control. SDL may not honor all requests on every platform
    --  (e.g. tiling window managers may ignore maximize/fullscreen).
    procedure Maximize       (W : in out Window);
    procedure Maximize       (H : Window_Handle);
    procedure Minimize       (W : in out Window);
    procedure Minimize       (H : Window_Handle);
    procedure Restore        (W : in out Window);
    procedure Restore        (H : Window_Handle);
    procedure Set_Fullscreen (W : in out Window; Enabled : Boolean);
    procedure Set_Fullscreen (H : Window_Handle; Enabled : Boolean);
    function  Is_Maximized   (W : Window)        return Boolean;
    function  Is_Maximized   (H : Window_Handle) return Boolean;
    function  Is_Minimized   (W : Window)        return Boolean;
    function  Is_Minimized   (H : Window_Handle) return Boolean;
    function  Is_Fullscreen  (W : Window)        return Boolean;
    function  Is_Fullscreen  (H : Window_Handle) return Boolean;

    --  Overlay widgets render above the root tree and are hit-tested first.
    --  Focus, hover and pressed state pointing into an overlay being
    --  removed/cleared are released, so an overlay shown again comes back
    --  in the state it would have if it had just been built. Add_Overlay
    --  of one of the window's overlays puts it last; of a widget that has
    --  a parent, or is a root or overlay of a window, Program_Error;
    --  Tree_Busy while the window is being destroyed.
    procedure Add_Overlay (W : in out Window; Overlay : Widget_Handle);
    procedure Remove_Overlay (W : in out Window; Overlay : Widget_Handle);
    procedure Clear_Overlays (W : in out Window);

    --  Where a widget actually is on screen: its stored geometry with
    --  its ancestors' scrolling undone. Overlays are placed in window
    --  space, so anything anchored to a widget — a dropdown under its
    --  combo box, say — must use this rather than Get_Geometry, or it
    --  will sit where the widget would be if nothing had scrolled.
    function Geometry_In_Window (Wgt : Widget_Handle) return Rectangle;

    --  Same conversion for a rectangle already expressed in Adi's stored
    --  layout coordinates — one derived from Get_Geometry, not a
    --  widget-local rectangle: this does not offset by the widget's own
    --  position. Prefer Geometry_In_Window unless you have adjusted the
    --  rectangle yourself.
    function To_Window_Space
       (Wgt : Widget_Handle; R : Rectangle) return Rectangle;
    function Overlay_Count (W : Window) return Natural;
    function Get_Overlay_Handle (W : Window; Index : Positive)
      return Widget_Handle
      with Pre => Index <= Overlay_Count (W);
    function Get_Overlay_Handle (H : Window_Handle; Index : Positive)
      return Widget_Handle;
    function Get_Focus_Handle (W : Window) return Widget_Handle;
    function Get_Focus_Handle (H : Window_Handle) return Widget_Handle;

    procedure Add_Overlay    (H : Window_Handle; Overlay : Widget_Handle);
    --  Whether Overlay is one of the window's overlays now, however it
    --  stopped being one (Remove_Overlay, Clear_Overlays)
    function  Has_Overlay
      (H : Window_Handle; Overlay : Widget_Handle) return Boolean;
    procedure Remove_Overlay (H : Window_Handle; Overlay : Widget_Handle);
    procedure Clear_Overlays (H : Window_Handle);
    function  Overlay_Count  (H : Window_Handle) return Natural;
    function  Get_Size       (H : Window_Handle) return Size_2D;

    --  Render / resize / input via handle
    procedure Render        (H : Window_Handle);
    procedure Handle_Resize (H : Window_Handle; New_Size : Size_2D);
    function  Get_SDL_Window (H : Window_Handle) return SDL_Window_Ptr;
    procedure On_Mouse_Wheel
       (H                : Window_Handle;
        X, Y             : Pixel_Type;
        Delta_X, Delta_Y : Pixel_Type);
    procedure On_Key_Down
       (H        : Window_Handle;
        Scancode : Adi.SDL.Events.SDL_Scancode;
        Keycode  : Adi.SDL.Events.SDL_Keycode;
        Key_Mod  : Adi.SDL.Events.SDL_Keymod;
        Repeat   : Boolean);
    procedure On_Key_Up
       (H        : Window_Handle;
        Scancode : Adi.SDL.Events.SDL_Scancode;
        Key_Mod  : Adi.SDL.Events.SDL_Keymod;
        Repeat   : Boolean);

    --  Clear Focused/Hovered/Pressed refs if they point at Target or any
    --  widget in Target's subtree, releasing the state those widgets hold
    --  along with the reference.  Hover above the subtree is left alone:
    --  the pointer has not moved, so Target's parent takes over as the
    --  hovered widget.  Called from Destroy before detaching.
    procedure Clear_Widget_Refs_In_Subtree
      (W      : in out Window;
       Target : Widget_Handle);

    function Get_SDL_Window (W : Window) return SDL_Window_Ptr;

    --  Another one after the graphics device was reset or lost: ask for it
    --  at each use.
    function Get_Renderer (W : in out Window) return SDL_Renderer_Ptr;

    --  Mouse event handling
    procedure On_Mouse_Move (W : in out Window; X, Y : Pixel_Type);
    procedure On_Mouse_Down
       (W      : in out Window;
        X, Y   : Pixel_Type;
        Button : Adi.Core.Mouse_Button;
        Clicks : Natural := 1);
    procedure On_Mouse_Up
       (W : in out Window; X, Y : Pixel_Type; Button : Adi.Core.Mouse_Button);
    procedure On_Mouse_Wheel
       (W                : in out Window;
        X, Y             : Pixel_Type;
        Delta_X, Delta_Y : Pixel_Type);

    --  The wheel as the platforms read it with Shift held: SDL hands a
    --  vertical wheel over as it came, and Shift turns it across, down
    --  to the right. A wheel already across (macOS turns it itself, or
    --  a tilt wheel) is left alone.
    procedure Map_Shifted_Wheel
       (Shift            : Boolean;
        Delta_X, Delta_Y : in out Pixel_Type);
    procedure On_Key_Down
       (W        : in out Window;
        Scancode : Adi.SDL.Events.SDL_Scancode;
        Keycode  : Adi.SDL.Events.SDL_Keycode;
        Key_Mod  : Adi.SDL.Events.SDL_Keymod;
        Repeat   : Boolean);
    procedure On_Key_Up
       (W        : in out Window;
        Scancode : Adi.SDL.Events.SDL_Scancode;
        Key_Mod  : Adi.SDL.Events.SDL_Keymod;
        Repeat   : Boolean);
    procedure On_Text_Input (W : in out Window; Text : String);

    --  A finger on a touchscreen, as SDL numbers it while it is down
    type Finger_Id is mod 2**64;

    --  Touch input, at points in the same window space as the mouse
    --  procedures. Time is when the event happened, on any steady clock;
    --  only differences between events are used, to tell how fast a
    --  finger moved and how soon one tap followed another.
    --
    --  The first finger down is followed until it lifts; the others are
    --  ignored. A tap is a left click, and a second one soon after at the
    --  same spot a double click. A drag scrolls, on each axis it moves
    --  along, the nearest widget under the finger that can still move
    --  that way, and leaves it moving at the finger's speed; a drag well
    --  along one axis keeps to it. A widget that is scrolling when
    --  touched stops. A
    --  long press opens the context menu; in a text widget it first
    --  selects the word under the finger, a drag before lifting selects
    --  from there to the finger, and the menu opens on lifting. A widget
    --  flagged Draggable, or a scrollbar, receives the drag as a mouse
    --  drag instead. Tick advances the press timers.
    procedure On_Finger_Down
       (W      : in out Window;
        Finger : Finger_Id;
        X, Y   : Pixel_Type;
        Time   : Duration);
    procedure On_Finger_Move
       (W      : in out Window;
        Finger : Finger_Id;
        X, Y   : Pixel_Type;
        Time   : Duration);
    procedure On_Finger_Up
       (W      : in out Window;
        Finger : Finger_Id;
        X, Y   : Pixel_Type;
        Time   : Duration);
    --  The finger was taken over by the system: nothing it began
    --  completes
    procedure On_Finger_Cancel (W : in out Window; Finger : Finger_Id);
    --  The same for whatever finger is being followed, as when the window
    --  loses focus and its lift may go elsewhere
    procedure Cancel_Touch (W : in out Window);

    ---------------------------------------------------------------------
    --  The same operations by handle.  A handle that no longer resolves
    --  is not an error here: a procedure does nothing, and a function
    --  answers the value that means "no window" -- null, zero, False.
    --  Handle_Close_Request answers True, because a window that is gone
    --  cannot veto closing.
    ---------------------------------------------------------------------

    function  Get_Renderer         (H : Window_Handle) return SDL_Renderer_Ptr;
    procedure Request_Redraw       (H : Window_Handle);
    function  Handle_Close_Request (H : Window_Handle) return Boolean;
    function  Actual_Size          (H : Window_Handle) return Size_2D;
    procedure Tick                 (H : Window_Handle; DT : Duration);
    procedure On_Text_Input        (H : Window_Handle; Text : String);
    procedure On_Mouse_Move        (H : Window_Handle; X, Y : Pixel_Type);
    procedure On_Mouse_Down
       (H      : Window_Handle;
        X, Y   : Pixel_Type;
        Button : Mouse_Button;
        Clicks : Natural := 1);
    procedure On_Mouse_Up
       (H      : Window_Handle;
        X, Y   : Pixel_Type;
        Button : Mouse_Button);
    procedure On_Finger_Down
       (H      : Window_Handle;
        Finger : Finger_Id;
        X, Y   : Pixel_Type;
        Time   : Duration);
    procedure On_Finger_Move
       (H      : Window_Handle;
        Finger : Finger_Id;
        X, Y   : Pixel_Type;
        Time   : Duration);
    procedure On_Finger_Up
       (H      : Window_Handle;
        Finger : Finger_Id;
        X, Y   : Pixel_Type;
        Time   : Duration);
    procedure On_Finger_Cancel (H : Window_Handle; Finger : Finger_Id);
    procedure Cancel_Touch (H : Window_Handle);

    --  Per-frame callback, invoked before animations
    type Tick_Callback is access procedure (DT : Duration);

    package Tick_Signals is new Adi.Signal (Tick_Callback, null);

    procedure Connect_Tick
      (W : in out Window; CB : Tick_Callback);
    procedure Connect_Tick
      (H : Window_Handle; CB : Tick_Callback);
    function Connect_Tick
      (W : in out Window; CB : Tick_Callback)
       return Tick_Signals.Connection_Id;
    procedure Disconnect_Tick
      (W : in out Window; Id : Tick_Signals.Connection_Id);
    function Connect_Tick
      (H : Window_Handle; CB : Tick_Callback)
       return Tick_Signals.Connection_Id;
    procedure Disconnect_Tick
      (H : Window_Handle; Id : Tick_Signals.Connection_Id);

    --  Window-level key-down hook.  Fires for every key-down event the
    --  window receives, regardless of which (if any) widget currently
    --  has focus, BEFORE the event reaches the focused widget.  Set
    --  Handled := True to consume the event — the focused widget will
    --  not see it.  Leave Handled untouched (it stays False) to let the
    --  event continue through the normal focus-dispatch path.  This is
    --  the right hook for app-wide shortcuts (Esc, function keys,
    --  Ctrl+combinations) that should win over widget-local behaviour.
    --
    --  Scancode is the physical key position (US-layout); Keycode is the
    --  post-layout character (typically an ASCII/Unicode code point).
    --  Match on Keycode when you want layout-independent shortcuts (e.g.
    --  `+` / `-` for zoom — these live at different physical positions
    --  on AZERTY / QWERTZ / Italian QWERTY); match on Scancode for keys
    --  with no printable character (arrows, function keys, Esc, Home).
    type Key_Down_Callback is access procedure
      (Scancode : Adi.SDL.Events.SDL_Scancode;
       Keycode  : Adi.SDL.Events.SDL_Keycode;
       Key_Mod  : Adi.SDL.Events.SDL_Keymod;
       Repeat   : Boolean;
       Handled  : in out Boolean);

    package Key_Down_Signals is new Adi.Signal (Key_Down_Callback, null);

    procedure Connect_Key_Down
      (W : in out Window; CB : Key_Down_Callback);
    procedure Connect_Key_Down
      (H : Window_Handle; CB : Key_Down_Callback);
    function Connect_Key_Down
      (W : in out Window; CB : Key_Down_Callback)
       return Key_Down_Signals.Connection_Id;
    procedure Disconnect_Key_Down
      (W : in out Window; Id : Key_Down_Signals.Connection_Id);
    function Connect_Key_Down
      (H : Window_Handle; CB : Key_Down_Callback)
       return Key_Down_Signals.Connection_Id;
    procedure Disconnect_Key_Down
      (H : Window_Handle; Id : Key_Down_Signals.Connection_Id);

    procedure Tick (W : in out Window; DT : Duration);

    --  Destroy overlay and root widget trees eagerly.
    --  Must be called while the caller's scope (and any local generic
    --  instantiations that created widgets) is still alive, because
    --  Unchecked_Deallocation needs valid dispatch tables.
    --  Finalize skips widget destruction when this has already been called.
    --  As in Destroy: an exception from one tree does not stop it, and the
    --  first is raised again once the trees are done.
    procedure Destroy_Widget_Tree (W : in out Window);

    procedure Reshape (W : in out Window; SZ : Size_2D);
    function Get_Size (W : in out Window) return Size_2D;
    function Actual_Size (W : in out Window) return Size_2D;
    --  Resize handling
    procedure Handle_Resize (W : in out Window; New_Size : Size_2D);

    --  Move keyboard focus to a widget in this window's tree or overlay
    --  tree; Null_Handle clears it.  A target that is not in the window,
    --  or is not a focus candidate (hidden, disabled, or not focusable),
    --  is refused and the current focus stays where it is.  The function
    --  answers True when focus is on Target afterwards, or was cleared
    --  for Null_Handle; the procedure ignores the answer.
    function Set_Focus
      (W : in out Window; Target : Widget_Handle) return Boolean;
    function Set_Focus
      (H : Window_Handle; Target : Widget_Handle) return Boolean;
    procedure Set_Focus (W : in out Window; Target : Widget_Handle);
    procedure Set_Focus (H : Window_Handle; Target : Widget_Handle);

    procedure Request_Redraw (W : in out Window);

    --  On-screen debug stats overlay (frame count, FPS, render time, layout count)
    procedure Set_Debug_Stats (W : in out Window; Enabled : Boolean);
    procedure Set_Debug_Stats (H : Window_Handle; Enabled : Boolean);

    --  How many bytes of GPU textures this window keeps resident, defaulting
    --  to Adi.Render.Default_Texture_Budget. Per window rather than per
    --  process: a texture belongs to the renderer that made it, so two
    --  windows cannot share one.
    --
    --  Lowering it evicts down to the new figure at once, except for entries
    --  a draw currently holds.
    procedure Set_Texture_Budget
      (W : in out Window; Bytes : Adi.Texture_Cache.Byte_Count);
    procedure Set_Texture_Budget
      (H : Window_Handle; Bytes : Adi.Texture_Cache.Byte_Count);

    --  What the cache holds now, for a program sizing its budget against
    --  what it actually uses. Frames counts only the frames this window
    --  drew, which is what the cache ages entries by.
    subtype Texture_Stats is Adi.Render.Texture_Stats;

    function Get_Texture_Stats (W : Window) return Texture_Stats;
    function Get_Texture_Stats (H : Window_Handle) return Texture_Stats;

    --  Post-render callback, invoked after all widget rendering (including
    --  debug stats overlay) but before SDL_RenderPresent.
    type Post_Render_Proc is access procedure
      (Win      : Window_Handle;
       Renderer : SDL_Renderer_Ptr);

    package Post_Render_Signals is new Adi.Signal (Post_Render_Proc, null);

    procedure Connect_Post_Render
      (W : in out Window; CB : Post_Render_Proc);
    function Connect_Post_Render
      (W : in out Window; CB : Post_Render_Proc)
       return Post_Render_Signals.Connection_Id;
    procedure Disconnect_Post_Render
      (W : in out Window; Id : Post_Render_Signals.Connection_Id);
    procedure Connect_Post_Render
      (H : Window_Handle; CB : Post_Render_Proc);
    function Connect_Post_Render
      (H : Window_Handle; CB : Post_Render_Proc)
       return Post_Render_Signals.Connection_Id;
    procedure Disconnect_Post_Render
      (H : Window_Handle; Id : Post_Render_Signals.Connection_Id);

    --  Per-frame callback, invoked unconditionally every frame regardless of
    --  dirty state.  Use for polling/IPC that must run even when idle.
    type Frame_Proc is access procedure (Win : Window_Handle);

    package Frame_Signals is new Adi.Signal (Frame_Proc, null);

    procedure Connect_Frame
      (W : in out Window; CB : Frame_Proc);
    function Connect_Frame
      (W : in out Window; CB : Frame_Proc)
       return Frame_Signals.Connection_Id;
    procedure Disconnect_Frame
      (W : in out Window; Id : Frame_Signals.Connection_Id);
    procedure Connect_Frame
      (H : Window_Handle; CB : Frame_Proc);
    function Connect_Frame
      (H : Window_Handle; CB : Frame_Proc)
       return Frame_Signals.Connection_Id;
    procedure Disconnect_Frame
      (H : Window_Handle; Id : Frame_Signals.Connection_Id);

    --  The window's graphics device was reset or lost, and the window can
    --  draw again. What the application made or set with its renderer is
    --  gone: make it anew here on Get_Renderer (Win), a new one, and give
    --  each Texture_View its new texture. Once a handler raises, the ones
    --  after it on that window are not told of that reset.
    type Device_Reset_Callback is access procedure (Win : Window_Handle);

    package Device_Reset_Signals is new Adi.Signal
      (Device_Reset_Callback, null);

    procedure Connect_Device_Reset
      (W : in out Window; CB : Device_Reset_Callback);
    function Connect_Device_Reset
      (W : in out Window; CB : Device_Reset_Callback)
       return Device_Reset_Signals.Connection_Id;
    procedure Disconnect_Device_Reset
      (W : in out Window; Id : Device_Reset_Signals.Connection_Id);
    procedure Connect_Device_Reset
      (H : Window_Handle; CB : Device_Reset_Callback);
    function Connect_Device_Reset
      (H : Window_Handle; CB : Device_Reset_Callback)
       return Device_Reset_Signals.Connection_Id;
    procedure Disconnect_Device_Reset
      (H : Window_Handle; Id : Device_Reset_Signals.Connection_Id);

    --  Close-request callback. Fired when the user requests window close
    --  (title-bar X) or application quit (Cmd+Q / Alt+F4).
    --  Set Allow to False to prevent closing.
    type Close_Request_Callback is access procedure
      (Win   : Window_Handle;
       Allow : in out Boolean);

    package Close_Request_Signals is new Adi.Signal
      (Close_Request_Callback, null);

    procedure Connect_Close_Request
      (W : in out Window; CB : Close_Request_Callback);
    procedure Connect_Close_Request
      (H : Window_Handle; CB : Close_Request_Callback);
    function Connect_Close_Request
      (W : in out Window; CB : Close_Request_Callback)
       return Close_Request_Signals.Connection_Id;
    procedure Disconnect_Close_Request
      (W : in out Window; Id : Close_Request_Signals.Connection_Id);
    function Connect_Close_Request
      (H : Window_Handle; CB : Close_Request_Callback)
       return Close_Request_Signals.Connection_Id;
    procedure Disconnect_Close_Request
      (H : Window_Handle; Id : Close_Request_Signals.Connection_Id);

    --  Emit Close_Request signal. Returns True if close is allowed
    --  (no subscriber vetoed). Called by App.Run; not normally called
    --  by application code.
    function Handle_Close_Request (W : in out Window) return Boolean;

    --  Read-only snapshot of per-frame performance stats. The counters
    --  are those of Adi.Widget, over a frame that runs from the end of
    --  the frame before it: the events dispatched between the two
    --  draws, the animation tick, and this frame's own update, layout
    --  and draw. A state change made from an event handler therefore
    --  lands in the frame that draws its result. Style_Hits,
    --  Style_Memo_Hits and Style_Computes partition Style_Resolves
    --  between the per-widget cache, the global memo and the cascade.
    --  Selector_Memo_Hits and Selector_Memo_Misses count a layer above
    --  them: the styles Adi.CSS_Source folds for a (tag, classes, id)
    --  triple, which a frame touches only where something binds or
    --  applies.
    type Frame_Stats is record
       Frame_No             : Natural := 0;
       Render_Us            : Natural := 0;
       Update_Us            : Natural := 0;
       Layout_Us            : Natural := 0;
       Draw_Us              : Natural := 0;
       Present_Us           : Natural := 0;
       Last_DT              : Duration := 0.0;
       Layout_Count         : Natural := 0;
       Style_Resolves       : Natural := 0;
       Style_Hits           : Natural := 0;
       Style_Memo_Hits      : Natural := 0;
       Style_Computes       : Natural := 0;
       Layout_Calls         : Natural := 0;
       Layout_Skips         : Natural := 0;
       Pref_Calls           : Natural := 0;
       Pref_Hits            : Natural := 0;
       Tick_Visits          : Natural := 0;
       Selector_Memo_Hits   : Natural := 0;
       Selector_Memo_Misses : Natural := 0;
    end record;
    function Get_Frame_Stats (W : Window) return Frame_Stats;
    function Get_Frame_Stats (H : Window_Handle) return Frame_Stats;
private

    type Window_Extent is record
       Width, Height : Adi.CSS_Styles.Length_Value;
    end record;

    package Overlay_Vectors is new Ada.Containers.Vectors (Positive, Widget_Handle);

    --  What the finger being followed is doing
    type Touch_Phase is
      (Touch_Idle,      --  no finger down
       Touch_Pending,   --  down: may become a tap, a drag or a long press
       Touch_Pressed,   --  as Pending, with the pressed style showing
       Touch_Stopped,   --  stopped a scrolling widget: a drag, never a tap
       Touch_Captured,  --  delivered as a mouse drag
       Touch_Panning,   --  scrolling Pan_Target_X, Pan_Target, or both
       Touch_Spent);    --  done until the finger lifts

    --  Where the finger was, and when, for its speed
    type Touch_Sample is record
       Time : Duration   := 0.0;
       X    : Pixel_Type := 0.0;
       Y    : Pixel_Type := 0.0;
    end record;
    type Touch_Sample_Array is array (1 .. 8) of Touch_Sample;

    type Touch_State is record
       Phase        : Touch_Phase   := Touch_Idle;
       Finger       : Finger_Id     := 0;
       Start_X      : Pixel_Type    := 0.0;
       Start_Y      : Pixel_Type    := 0.0;
       --  Time since the finger went down, advanced by Tick
       Held         : Duration      := 0.0;
       --  The widget showing the pressed style, and its part
       Pressed      : Widget_Handle := Null_Handle;
       Pressed_Part : Part_Kind     := Main_Part;
       --  The widgets being scrolled down and across, their offsets and
       --  the finger's position when the pan began
       Pan_Target   : Widget_Handle := Null_Handle;
       Pan_Offset   : Pixel_Type    := 0.0;
       Pan_Y        : Pixel_Type    := 0.0;
       Pan_Target_X : Widget_Handle := Null_Handle;
       Pan_Offset_X : Pixel_Type    := 0.0;
       Pan_X        : Pixel_Type    := 0.0;
       --  A long press in a text widget: the finger drags out a
       --  selection, and the context menu opens when it lifts
       Menu_On_Lift : Boolean       := False;
       --  Whether a Tick has come since the finger landed
       Ticked       : Boolean       := False;
       --  The latest samples, Samples (Sample_Count mod 8 + 1) next
       Samples      : Touch_Sample_Array;
       Sample_Count : Natural       := 0;
    end record;

    type Internal;
    type Internal_Access is access Internal;
    type Focus_Request_Count is mod 2 ** 32;

    type Window is new Ada.Finalization.Limited_Controlled with record
        Internal       : Internal_Access;
        Store_Index    : Natural := 0;
        Store_Gen      : Natural := 0;
        Ctx            : Render_Context;
        Root           : Widget_Handle := Null_Handle;
        Geometry       : Rectangle;
        Size           : Size_2D;
        --  Track mouse state
        Mouse_X        : Pixel_Type    := 0.0;
        Mouse_Y        : Pixel_Type    := 0.0;
        Mouse_Down     : Boolean       := False;
        Hovered_Widget : Widget_Handle := Null_Handle;
        Pressed_Widget : Widget_Handle := Null_Handle;
        Hovered_Part   : Part_Kind     := Main_Part;
        Pressed_Part   : Part_Kind     := Main_Part;
        Scroll_Claimed : Boolean       := False;
        Touch          : Touch_State;
        --  The last tap, which the next can make a double tap; event time
        Last_Tap_Valid : Boolean       := False;
        Last_Tap_Time  : Duration      := 0.0;
        Last_Tap_X     : Pixel_Type    := 0.0;
        Last_Tap_Y     : Pixel_Type    := 0.0;
        Focused_Widget : Widget_Handle := Null_Handle;
        --  Calls to change the focus so far: one made from a focus
        --  callback is seen by the change under way, and wins.
        Focus_Requests : Focus_Request_Count := 0;
        --  Where the last press landed: the keys scroll from there
        --  while nothing has focus.
        Key_Scroll_Anchor : Widget_Handle := Null_Handle;
        --  The overlay the last key was pressed in, null for the root.
        Key_Press_Overlay : Widget_Handle := Null_Handle;
        Overlays       : Overlay_Vectors.Vector;
        --  Layout and render walks of the window's trees under way: its
        --  overlays may not change (Adi.Widget.Tree_Busy).
        Walks          : Natural := 0;
        --  Its trees are being torn down: Destroy and Destroy_Widget_Tree
        --  of it do nothing, Set_Root and Add_Overlay raise
        --  Adi.Widget.Tree_Busy.
        Destroying     : Boolean := False;
        Root_Font_Size  : Adi.CSS_Styles.Length_Value :=
                            (Amount => 16.0, Unit => Adi.CSS_Styles.Px);
        Enforce_Layout_Min_Size : Boolean := True;
        --  The minimum last given to SDL; 0 until one is
        Applied_Min_W  : Integer       := 0;
        Applied_Min_H  : Integer       := 0;
        Needs_Layout   : Boolean       := True;
        Resize_Triggered_Layout : Boolean := False;
        Force_Redraw   : Boolean       := False;
        --  The window changed size: draw the next frame as well. An
        --  OpenGL driver may resize its buffer only when a frame is
        --  presented, so the first frame after the change can be shown
        --  at the old size, cut and shifted, until another one comes.
        Redraw_After_Resize : Boolean  := False;
        Tick_Sig       : Tick_Signals.Signal;
        Key_Down_Sig   : Key_Down_Signals.Signal;
        Post_Render    : Post_Render_Signals.Signal;
        Frame          : Frame_Signals.Signal;
        Device_Reset   : Device_Reset_Signals.Signal;
        Close_Request  : Close_Request_Signals.Signal;
        --  Debug stats overlay
        Debug_Stats_On     : Boolean  := False;
        Stats_Frame_No     : Natural  := 0;
        Stats_Layout_Count : Natural  := 0;
        Stats_Render_Us    : Natural  := 0;
        Stats_Update_Us    : Natural  := 0;
        Stats_Layout_Us    : Natural  := 0;
        Stats_Draw_Us      : Natural  := 0;
        Stats_Present_Us   : Natural  := 0;
        Stats_Last_DT      : Duration := 0.0;
        Stats_Layout_Reason : Character := ' ';
        --  Per-frame perf counters (debug stats overlay)
        Stats_Style_Resolves   : Natural := 0;
        Stats_Style_Hits       : Natural := 0;
        Stats_Style_Memo_Hits  : Natural := 0;
        Stats_Style_Computes   : Natural := 0;
        Stats_Layout_Calls     : Natural := 0;
        Stats_Layout_Skips     : Natural := 0;
        Stats_Pref_Calls       : Natural := 0;
        Stats_Pref_Hits        : Natural := 0;
        Stats_Tick_Visits      : Natural := 0;
        Stats_Sel_Memo_Hits    : Natural := 0;
        Stats_Sel_Memo_Misses  : Natural := 0;
    end record;

    --  Run where a frame closes: after the counter fields of
    --  Frame_Stats are taken and before the frame's counters reset.
    --  That instant is the only one at which those fields and
    --  Adi.Widget's counters hold the same numbers, so it is where a
    --  test can hold each of them to the counter it is fed from.
    --  Render_Us and Present_Us are computed past it and still read the
    --  frame before; every other field stands. Adi.Window.Testing
    --  installs one; an application leaves it null.
    type Frame_Close_Hook is access procedure;
    Frame_Closed : Frame_Close_Hook := null;

    overriding procedure Initialize (w : in out Window);
    overriding procedure Finalize (W : in out Window);

    function Find_Widget_At
       (W : Window; X, Y : Pixel_Type) return Widget_Handle;
    function Point_In_Widget
       (Wgt : Widget_Handle; X, Y : Pixel_Type) return Boolean;

    type Window_Class_Access is access all Window'Class;

    package Window_Stores is new Adi.Handle_Store
      (Window, Window_Class_Access);

    type Window_Handle is record
       Id : Window_Stores.Object_Id := Window_Stores.Null_Id;
    end record;

    Null_Window_Handle : constant Window_Handle :=
      (Id => Window_Stores.Null_Id);

    type Window_Access is access all Window;

    type Window_Ref (Ptr : access Window'Class) is
      limited new Ada.Finalization.Limited_Controlled with record
        Id : Window_Stores.Object_Id := Window_Stores.Null_Id;
      end record;
    overriding procedure Finalize (R : in out Window_Ref);
end Adi.Window;
