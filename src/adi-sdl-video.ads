--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.SDL.Properties;
with Adi.SDL.Surface; use Adi.SDL.Surface;
package Adi.SDL.Video is

   type SDL_WindowFlags is new Interfaces.Unsigned_64;

   SDL_WINDOW_FULLSCREEN          : constant SDL_WindowFlags :=
     16#0000000000000001#;
   SDL_WINDOW_OPENGL              : constant SDL_WindowFlags :=
     16#0000000000000002#;
   SDL_WINDOW_OCCLUDED            : constant SDL_WindowFlags :=
     16#0000000000000004#;
   SDL_WINDOW_HIDDEN              : constant SDL_WindowFlags :=
     16#0000000000000008#;
   SDL_WINDOW_BORDERLESS          : constant SDL_WindowFlags :=
     16#0000000000000010#;
   SDL_WINDOW_RESIZABLE           : constant SDL_WindowFlags :=
     16#0000000000000020#;
   SDL_WINDOW_MINIMIZED           : constant SDL_WindowFlags :=
     16#0000000000000040#;
   SDL_WINDOW_MAXIMIZED           : constant SDL_WindowFlags :=
     16#0000000000000080#;
   SDL_WINDOW_MOUSE_GRABBED       : constant SDL_WindowFlags :=
     16#0000000000000100#;
   SDL_WINDOW_INPUT_FOCUS         : constant SDL_WindowFlags :=
     16#0000000000000200#;
   SDL_WINDOW_MOUSE_FOCUS         : constant SDL_WindowFlags :=
     16#0000000000000400#;
   SDL_WINDOW_EXTERNAL            : constant SDL_WindowFlags :=
     16#0000000000000800#;
   SDL_WINDOW_MODAL               : constant SDL_WindowFlags :=
     16#0000000000001000#;
   SDL_WINDOW_HIGH_PIXEL_DENSITY  : constant SDL_WindowFlags :=
     16#0000000000002000#;
   SDL_WINDOW_MOUSE_CAPTURE       : constant SDL_WindowFlags :=
     16#0000000000004000#;
   SDL_WINDOW_MOUSE_RELATIVE_MODE : constant SDL_WindowFlags :=
     16#0000000000008000#;
   SDL_WINDOW_ALWAYS_ON_TOP       : constant SDL_WindowFlags :=
     16#0000000000010000#;
   SDL_WINDOW_UTILITY             : constant SDL_WindowFlags :=
     16#0000000000020000#;
   SDL_WINDOW_TOOLTIP             : constant SDL_WindowFlags :=
     16#0000000000040000#;
   SDL_WINDOW_POPUP_MENU          : constant SDL_WindowFlags :=
     16#0000000000080000#;
   SDL_WINDOW_KEYBOARD_GRABBED    : constant SDL_WindowFlags :=
     16#0000000000100000#;
   SDL_WINDOW_VULKAN              : constant SDL_WindowFlags :=
     16#0000000010000000#;
   SDL_WINDOW_METAL               : constant SDL_WindowFlags :=
     16#0000000020000000#;
   SDL_WINDOW_TRANSPARENT         : constant SDL_WindowFlags :=
     16#0000000040000000#;
   SDL_WINDOW_NOT_FOCUSABLE       : constant SDL_WindowFlags :=
     16#0000000080000000#;

   type SDL_Window is limited null record;   -- incomplete struct
   type SDL_Window_Ptr is access all SDL_Window;
	   
   function SDL_CreateWindow
     (title : Interfaces.C.Strings.chars_ptr;
      w     : int;
      h     : int;
      flags : SDL_WindowFlags)
      return access SDL_Window
   with Import => True, Convention => C, External_Name => "SDL_CreateWindow";
   
   
   function SDL_CreatePopupWindow
     (parent : access SDL_Window;
      offset_x : int;
      offset_y : int;
      w : int;
      h : int;
      flags : SDL_WindowFlags) return access SDL_Window
     with Import => True, 
          Convention => C, 
          External_Name => "SDL_CreatePopupWindow";

   function SDL_GetWindowSurface (window : access SDL_Window) return access SDL_Surface
   with Import => True, 
        Convention => C, 
        External_Name => "SDL_GetWindowSurface";
   
   function SDL_UpdateWindowSurface (window : access SDL_Window) return Extensions.bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_UpdateWindowSurface";

   function SDL_GetWindowSize
      (window : SDL_Window_Ptr;
       w      : access int;
       h      : access int) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetWindowSize";

   function SDL_SetWindowSize
      (window : SDL_Window_Ptr;
       w      : int;
       h      : int) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_SetWindowSize";

   function SDL_GetWindowSizeInPixels
      (window : SDL_Window_Ptr;
       w      : access int;
       h      : access int) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetWindowSizeInPixels";

   function SDL_GetWindowDisplayScale
      (window : SDL_Window_Ptr) return Float
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetWindowDisplayScale";

   --  Framebuffer pixels per window coordinate. 1.0 where the two spaces
   --  coincide (Windows, X11); the density on macOS and Wayland, where a
   --  window's size in coordinates is smaller than its pixel size.
   --  Distinct from the display scale above, which SDL defines as the
   --  content scale combined with this density, expressed relative to
   --  the window's pixel size.
   function SDL_GetWindowPixelDensity
      (window : SDL_Window_Ptr) return Float
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetWindowPixelDensity";

   function SDL_ShowWindow (window : SDL_Window_Ptr) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_ShowWindow";

   --  Block until pending window changes have been handled by the window
   --  manager: SDL_SetWindowSize is otherwise asynchronous, so a size
   --  read straight after it may still be the old one.
   function SDL_SyncWindow (window : SDL_Window_Ptr) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_SyncWindow";

   type SDL_DisplayID is new Uint32;

   function SDL_GetDisplayForWindow
      (window : SDL_Window_Ptr) return SDL_DisplayID
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetDisplayForWindow";

   function SDL_GetPrimaryDisplay return SDL_DisplayID
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetPrimaryDisplay";

   function SDL_GetDisplayUsableBounds
      (display_id : SDL_DisplayID;
       rect       : access SDL_Rect) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetDisplayUsableBounds";

   function SDL_SetWindowMinimumSize
      (window : SDL_Window_Ptr;
       min_w  : int;
       min_h  : int) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_SetWindowMinimumSize";

   function SDL_GetWindowMinimumSize
      (window : SDL_Window_Ptr;
       min_w  : access int;
       min_h  : access int) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetWindowMinimumSize";

   function SDL_StartTextInput (window : SDL_Window_Ptr) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_StartTextInput";

   --  Invalid_Properties for plain text
   function SDL_StartTextInputWithProperties
     (window : SDL_Window_Ptr;
      props  : Adi.SDL.Properties.SDL_PropertiesID) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_StartTextInputWithProperties";

   function SDL_StopTextInput (window : SDL_Window_Ptr) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_StopTextInput";

   function SDL_HasScreenKeyboardSupport return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_HasScreenKeyboardSupport";

   procedure SDL_DestroyWindow (window : SDL_Window_Ptr)
   with Import => True,
        Convention => C,
        External_Name => "SDL_DestroyWindow";

   function SDL_MaximizeWindow (window : SDL_Window_Ptr) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_MaximizeWindow";

   function SDL_MinimizeWindow (window : SDL_Window_Ptr) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_MinimizeWindow";

   function SDL_RestoreWindow (window : SDL_Window_Ptr) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_RestoreWindow";

   function SDL_SetWindowFullscreen
     (window     : SDL_Window_Ptr;
      fullscreen : C_bool) return C_bool
   with Import => True,
        Convention => C,
        External_Name => "SDL_SetWindowFullscreen";

   function SDL_GetWindowFlags
     (window : SDL_Window_Ptr) return SDL_WindowFlags
   with Import => True,
        Convention => C,
        External_Name => "SDL_GetWindowFlags";

end Adi.SDL.Video;
