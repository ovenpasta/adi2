--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  WebAssembly body of Adi.App: Emscripten cannot block the main JS
--  thread, so the native `while not Should_Quit loop` becomes SDL3's
--  main-callback API. Run registers App_Init/App_Iterate/App_Event/
--  App_Quit via SDL_EnterAppMainCallbacks and never returns
--  (emscripten_exit_with_live_runtime); the browser then calls
--  App_Iterate once per requestAnimationFrame and App_Event per event.
--
--  The event dispatch deliberately duplicates src/adi-app.adb (kept in
--  callback form rather than sharing helpers, so the desktop tree stays
--  untouched). When changing event handling, update BOTH bodies.
--
--  Examples need no changes: they build their UI before calling Run, so
--  App_Init has nothing left to do; frame pacing (Sleep_Until) is
--  absent because the browser drives cadence.

with Adi.Core; use Adi.Core;
with Adi.SDL;
with Adi.SDL.TTF;
with Adi.SDL.Events;
with Adi.SDL.Render;
with Adi.SDL.Mouse;
with Adi.Widget;
with Ada.Exceptions;
with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings;
with Ada.Unchecked_Conversion;
with Adi.Clock; use Adi.Clock;
with Adi.Dispatch;
with Adi.Log;
with Adi.Widget.Context_Menu;
with System;

package body Adi.App is

    use SDL.Events;

    use type Adi.SDL.Render.SDL_Renderer_Ptr;

    ------------------------------------------------------------------
    --  SDL main-callback bindings (local: the desktop Adi.SDL tree is
    --  not touched by the WASM port)
    ------------------------------------------------------------------

    type SDL_App_Result is
      (SDL_APP_CONTINUE,
       SDL_APP_SUCCESS,
       SDL_APP_FAILURE)
      with Convention => C;

    type App_Init_Func is access function
      (Appstate : System.Address;
       Argc     : int;
       Argv     : System.Address) return SDL_App_Result
      with Convention => C;

    type App_Iterate_Func is access function
      (Appstate : System.Address) return SDL_App_Result
      with Convention => C;

    type App_Event_Func is access function
      (Appstate : System.Address;
       Event    : access SDL_Event) return SDL_App_Result
      with Convention => C;

    type App_Quit_Func is access procedure
      (Appstate : System.Address;
       Result   : SDL_App_Result)
      with Convention => C;

    function SDL_EnterAppMainCallbacks
      (Argc     : int;
       Argv     : System.Address;
       Appinit  : App_Init_Func;
       Appiter  : App_Iterate_Func;
       Appevent : App_Event_Func;
       Appquit  : App_Quit_Func) return int
      with Import => True, Convention => C,
           External_Name => "SDL_EnterAppMainCallbacks";

    procedure Emscripten_Exit_With_Live_Runtime
      with Import => True, Convention => C,
           External_Name => "emscripten_exit_with_live_runtime",
           No_Return => True;

    ------------------------------------------------------------------
    --  App state. SDL_EnterAppMainCallbacks RETURNS IMMEDIATELY on
    --  Emscripten (the browser then drives the callbacks), so the
    --  caller's stack — including its App variable and every example
    --  local — is gone by the first frame. The App record is therefore
    --  copied BY VALUE to package level here. Widgets and windows are
    --  unaffected: handles are plain IDs and the objects live in the
    --  package-level stores.
    ------------------------------------------------------------------

    State : App;

    --  A handle rather than a cached pointer or a borrow held across the
    --  frame. Destroying a window from a callback that runs under a
    --  dispatch guard queues the destroy; Pump_Window_Store on the next
    --  frame carries it out and the check below ends the loop.
    function Main return Adi.Window.Window_Handle is (State.Main_Window);

    function Have_Main return Boolean
    is (Adi.Window.Is_Valid (State.Main_Window));

    --  Unchecked conversions to access specific event data.
    --  SDL_Event is C's event union; every sub-event record is a
    --  prefix of it, so converting the (larger) union to a sub-event
    --  reads exactly the bytes SDL wrote. The size-mismatch warning
    --  is expected and harmless here.
    pragma Warnings
      (Off, "types for unchecked conversion have different sizes");
    function To_Mouse_Motion_Event is new Ada.Unchecked_Conversion
       (SDL_Event, SDL_MouseMotionEvent);
    function To_Mouse_Button_Event is new Ada.Unchecked_Conversion
       (SDL_Event, SDL_MouseButtonEvent);
    function To_Mouse_Wheel_Event is new Ada.Unchecked_Conversion
       (SDL_Event, SDL_MouseWheelEvent);
    function To_Keyboard_Event is new Ada.Unchecked_Conversion
       (SDL_Event, SDL_KeyboardEvent);
    function To_Text_Input_Event is new Ada.Unchecked_Conversion
       (SDL_Event, SDL_TextInputEvent);
    function To_Touch_Finger_Event is new Ada.Unchecked_Conversion
       (SDL_Event, SDL_TouchFingerEvent);
    pragma Warnings
      (On, "types for unchecked conversion have different sizes");

    ----------
    -- Init --
    ----------

    procedure Init (A : in out App) is
      use Adi.SDL;
    begin
      SDL_Assert (SDL_Init (Adi.SDL.SDL_INIT_VIDEO or Adi.SDL.SDL_INIT_EVENTS), "SDL_Init");
      SDL_Assert (Adi.SDL.TTF.TTF_Init, "TTF_Init");
    end Init;

    function To_Mouse_Button (B : Adi.SDL.Uint8) return Adi.Core.Mouse_Button is
    begin
       case B is
          when Adi.SDL.Mouse.SDL_BUTTON_LEFT =>
             return Adi.Core.Left_Button;
          when Adi.SDL.Mouse.SDL_BUTTON_MIDDLE =>
             return Adi.Core.Middle_Button;
          when Adi.SDL.Mouse.SDL_BUTTON_RIGHT =>
             return Adi.Core.Right_Button;
          when Adi.SDL.Mouse.SDL_BUTTON_X1 =>
             return Adi.Core.X1_Button;
          when Adi.SDL.Mouse.SDL_BUTTON_X2 =>
             return Adi.Core.X2_Button;
          when others =>
             return Adi.Core.Left_Button;
       end case;
    end To_Mouse_Button;

    procedure Convert_Event_To_Render_Coordinates
      (Event : access SDL_Event)
    is
       Renderer  : Adi.SDL.Render.SDL_Renderer_Ptr := null;
       Converted : Adi.SDL.C_bool;
       pragma Unreferenced (Converted);
    begin
       if not Have_Main then
          return;
       end if;

       Renderer := Adi.Window.Get_Renderer (Main);
       if Renderer = null then
          return;
       end if;

       Converted := Adi.SDL.Render.SDL_ConvertEventToRenderCoordinates
         (Renderer, Event);
    end Convert_Event_To_Render_Coordinates;

    --------------
    -- App_Init --
    --------------

    function App_Init
      (Appstate : System.Address;
       Argc     : int;
       Argv     : System.Address) return SDL_App_Result
      with Convention => C;

    function App_Init
      (Appstate : System.Address;
       Argc     : int;
       Argv     : System.Address) return SDL_App_Result
    is
       pragma Unreferenced (Appstate, Argc, Argv);
    begin
       --  SDL init, window creation and UI setup already happened in the
       --  example's main procedure, before Run was called.
       return SDL_APP_CONTINUE;
    end App_Init;

    ---------------
    -- App_Event --
    ---------------

    function App_Event
      (Appstate : System.Address;
       Event    : access SDL_Event) return SDL_App_Result
      with Convention => C;

    function App_Event
      (Appstate : System.Address;
       Event    : access SDL_Event) return SDL_App_Result
    is
       pragma Unreferenced (Appstate);
    begin
       case Event.Event_Type is
           when SDL_EVENT_WINDOW_CLOSE_REQUESTED =>
               if Have_Main then
                   if Adi.Window.Handle_Close_Request (Main) then
                       return SDL_APP_SUCCESS;
                   end if;
               end if;

           when SDL_EVENT_QUIT =>
               if Have_Main then
                   if Adi.Window.Handle_Close_Request (Main) then
                       return SDL_APP_SUCCESS;
                   end if;
               else
                   return SDL_APP_SUCCESS;
               end if;

           when SDL_EVENT_WINDOW_EXPOSED | SDL_EVENT_WINDOW_RESTORED =>
               if Have_Main then
                   Adi.Window.Request_Redraw (Main);
               end if;

           when SDL_EVENT_WINDOW_RESIZED
              | SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED
              | SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED =>
               if Have_Main then
                   declare
                       Actual_Size : constant Size_2D :=
                          Adi.Window.Actual_Size (Main);
                   begin
                       Adi.Window.Handle_Resize (Main, Actual_Size);
                   end;
               end if;

           --  Touches arrive as finger events below; SDL's mouse copies
           --  of them are dropped
           when SDL_EVENT_MOUSE_MOTION =>
               if Have_Main
                 and then To_Mouse_Motion_Event (Event.all).Which
                            /= SDL_TOUCH_MOUSEID
               then
                   Convert_Event_To_Render_Coordinates (Event);
                   declare
                       Motion_Event : constant SDL_MouseMotionEvent :=
                          To_Mouse_Motion_Event (Event.all);
                   begin
                       Adi.Window.On_Mouse_Move (Main, X => Adi.Core.Pixel_Type (Motion_Event.X),
                           Y => Adi.Core.Pixel_Type (Motion_Event.Y));
                   end;
               end if;

           when SDL_EVENT_WINDOW_MOUSE_LEAVE =>
               if Have_Main then
                   --  Force hover clear when cursor leaves window.
                   Adi.Window.On_Mouse_Move (Main, X => -1.0, Y => -1.0);
               end if;

           when SDL_EVENT_MOUSE_BUTTON_DOWN =>
               if Have_Main
                 and then To_Mouse_Button_Event (Event.all).Which
                            /= SDL_TOUCH_MOUSEID
               then
                   Convert_Event_To_Render_Coordinates (Event);
                   declare
                       Button_Event : constant SDL_MouseButtonEvent :=
                          To_Mouse_Button_Event (Event.all);
                   begin
                       Adi.Window.On_Mouse_Down (Main, X      => Adi.Core.Pixel_Type (Button_Event.X),
                           Y      => Adi.Core.Pixel_Type (Button_Event.Y),
                           Button => To_Mouse_Button (Button_Event.Button),
                           Clicks => Natural (Button_Event.Clicks));
                   end;
               end if;

           when SDL_EVENT_MOUSE_BUTTON_UP =>
               if Have_Main
                 and then To_Mouse_Button_Event (Event.all).Which
                            /= SDL_TOUCH_MOUSEID
               then
                   Convert_Event_To_Render_Coordinates (Event);
                   declare
                       Button_Event : constant SDL_MouseButtonEvent :=
                          To_Mouse_Button_Event (Event.all);
                   begin
                       Adi.Window.On_Mouse_Up (Main, X      => Adi.Core.Pixel_Type (Button_Event.X),
                           Y      => Adi.Core.Pixel_Type (Button_Event.Y),
                           Button => To_Mouse_Button (Button_Event.Button));
                   end;
               end if;

           when SDL_EVENT_MOUSE_WHEEL =>
               if Have_Main then
                   Convert_Event_To_Render_Coordinates (Event);
                   declare
                       Wheel_Event : constant SDL_MouseWheelEvent :=
                          To_Mouse_Wheel_Event (Event.all);
                       DX : Adi.Core.Pixel_Type :=
                          Adi.Core.Pixel_Type (Wheel_Event.X);
                       DY : Adi.Core.Pixel_Type :=
                          Adi.Core.Pixel_Type (Wheel_Event.Y);
                   begin
                       Adi.Window.Map_Shifted_Wheel
                         ((SDL_GetModState and SDL_KMOD_SHIFT) /= 0, DX, DY);
                       Adi.Window.On_Mouse_Wheel (Main, X       => Adi.Core.Pixel_Type (Wheel_Event.Mouse_X),
                           Y       => Adi.Core.Pixel_Type (Wheel_Event.Mouse_Y),
                           Delta_X => DX,
                           Delta_Y => DY);
                   end;
               end if;

           --  A lift may then go to another window
           when SDL_EVENT_WINDOW_FOCUS_LOST =>
               if Have_Main then
                   Adi.Window.Cancel_Touch (Main);
               end if;

           when SDL_EVENT_FINGER_DOWN | SDL_EVENT_FINGER_MOTION
              | SDL_EVENT_FINGER_UP | SDL_EVENT_FINGER_CANCELED =>
               if Have_Main then
                   Convert_Event_To_Render_Coordinates (Event);
                   declare
                       F : constant SDL_TouchFingerEvent :=
                          To_Touch_Finger_Event (Event.all);
                       Id : constant Adi.Window.Finger_Id :=
                          Adi.Window.Finger_Id (F.Finger_ID);
                       X : constant Adi.Core.Pixel_Type :=
                          Adi.Core.Pixel_Type (F.X);
                       Y : constant Adi.Core.Pixel_Type :=
                          Adi.Core.Pixel_Type (F.Y);
                       --  Nanoseconds, to microsecond precision
                       Time : constant Duration :=
                          Duration (Long_Long_Integer (F.Timestamp / 1_000))
                          / 1_000_000;
                   begin
                       if F.Event_Type = SDL_EVENT_FINGER_DOWN then
                           Adi.Window.On_Finger_Down (Main, Id, X, Y, Time);
                       elsif F.Event_Type = SDL_EVENT_FINGER_MOTION then
                           Adi.Window.On_Finger_Move (Main, Id, X, Y, Time);
                       elsif F.Event_Type = SDL_EVENT_FINGER_UP then
                           Adi.Window.On_Finger_Up (Main, Id, X, Y, Time);
                       else
                           Adi.Window.On_Finger_Cancel (Main, Id);
                       end if;
                   end;
               end if;

           when SDL_EVENT_KEY_DOWN =>
               if Have_Main then
                   declare
                       Key_Event : constant SDL_KeyboardEvent :=
                          To_Keyboard_Event (Event.all);
                   begin
                       Adi.Window.On_Key_Down (Main, Scancode => Key_Event.Scancode,
                          Keycode  => Key_Event.Key,
                          Key_Mod  => Key_Event.Key_Mod,
                          Repeat   => Boolean (Key_Event.Is_Repeat));
                   end;
               end if;

           when SDL_EVENT_KEY_UP =>
               if Have_Main then
                   declare
                       Key_Event : constant SDL_KeyboardEvent :=
                          To_Keyboard_Event (Event.all);
                   begin
                       Adi.Window.On_Key_Up (Main, Scancode => Key_Event.Scancode,
                          Key_Mod  => Key_Event.Key_Mod,
                          Repeat   => Boolean (Key_Event.Is_Repeat));
                   end;
               end if;

           when SDL_EVENT_TEXT_INPUT =>
               if Have_Main then
                   declare
                       use Interfaces.C.Strings;
                       Text_Event : constant SDL_TextInputEvent :=
                         To_Text_Input_Event (Event.all);
                       Input_Text : constant String :=
                         (if Text_Event.Text = Null_Ptr
                          then ""
                          else Value (Text_Event.Text));
                   begin
                       if Input_Text'Length > 0 then
                          Adi.Window.On_Text_Input (Main, Input_Text);
                       end if;
                   end;
               end if;

           when others =>
               null;
       end case;

       return SDL_APP_CONTINUE;
    exception
       when E : others =>
          --  Never let an Ada exception unwind into SDL's C frames.
          Adi.Log.Error
            ("unhandled exception in event dispatch: "
             & Ada.Exceptions.Exception_Information (E));
          return SDL_APP_FAILURE;
    end App_Event;

    -----------------
    -- App_Iterate --
    -----------------

    function App_Iterate
      (Appstate : System.Address) return SDL_App_Result
      with Convention => C;

    function App_Iterate
      (Appstate : System.Address) return SDL_App_Result
    is
       pragma Unreferenced (Appstate);
       Frame_Start : Time;
       DT          : Duration;
    begin
       --  Drain deferred dispatch queue (posted from previous-frame
       --  callbacks).
       declare
          Had_Dispatch : constant Boolean :=
            Adi.Dispatch.Pending_Count > 0;
       begin
          Adi.Dispatch.Drain;
          if Had_Dispatch and then Have_Main then
             Adi.Window.Request_Redraw (Main);
          end if;
       end;

       --  Drain deferred handle-store destroys.
       Adi.Widget.Pump_Widget_Store;
       Adi.Widget.Context_Menu.Pump_Menu_Store;
       Adi.Window.Pump_Window_Store;

       --  Main window can be destroyed from callbacks; terminate cleanly.
       if not Have_Main then
          return SDL_APP_SUCCESS;
       end if;

       --  Compute delta time
       Frame_Start := Now;
       DT := To_Duration (Frame_Start - State.Last_Frame);
       State.Current_Delta := DT;
       State.Last_Frame := Frame_Start;

       --  Tick animations before rendering
       Adi.Window.Tick (Main, DT);

       --  Render the main window (the browser paces us; no delay)
       if Have_Main then
           Adi.Window.Render (Main);
       end if;

       return SDL_APP_CONTINUE;
    exception
       when E : others =>
          --  Never let an Ada exception unwind into SDL's C frames.
          Adi.Log.Error
            ("unhandled exception in frame iterate: "
             & Ada.Exceptions.Exception_Information (E));
          return SDL_APP_FAILURE;
    end App_Iterate;

    --------------
    -- App_Quit --
    --------------

    procedure App_Quit
      (Appstate : System.Address;
       Result   : SDL_App_Result)
      with Convention => C;

    procedure App_Quit
      (Appstate : System.Address;
       Result   : SDL_App_Result)
    is
       pragma Unreferenced (Appstate, Result);
    begin
       Adi.Window.Destroy (State.Main_Window);
    end App_Quit;

    ---------
    -- Run --
    ---------

    procedure Run (A : in out App) is
        Status : int;
    begin
        State := A;
        State.Last_Frame := Now;

        Status := SDL_EnterAppMainCallbacks
          (Argc     => 0,
           Argv     => System.Null_Address,
           Appinit  => App_Init'Access,
           Appiter  => App_Iterate'Access,
           Appevent => App_Event'Access,
           Appquit  => App_Quit'Access);

        if Status = 0 then
           --  Keep the WASM instance alive: the browser keeps calling the
           --  registered callbacks after "main" exits.
           Emscripten_Exit_With_Live_Runtime;
        end if;
    end Run;

    ----------------
    -- Add_Window --
    ----------------

    procedure Add_Window (A : in out App; W : Window_Handle) is
    begin
        if Is_Valid (W) then
           A.Main_Window := W;
        else
           A.Main_Window := Null_Window_Handle;
        end if;
    end Add_Window;

    ------------------
    -- Request_Quit --
    ------------------

    procedure Request_Quit is
       use Adi.SDL.Events;
       Event  : aliased SDL_Event := (Event_Type => SDL_EVENT_QUIT, others => <>);
    begin
       if not Boolean (SDL_PushEvent (Event'Access)) then
          Adi.Log.Error ("Request_Quit: SDL_PushEvent failed");
       end if;
    end Request_Quit;

    ---------------------
    -- Set_Target_FPS --
    ---------------------

    procedure Set_Target_FPS (A : in out App; FPS : Positive) is
    begin
        A.Target_FPS := FPS;
        A.Frame_Period := Microseconds (1_000_000 / FPS);
    end Set_Target_FPS;

    --------------------
    -- Get_Target_FPS --
    --------------------

    function Get_Target_FPS (A : App) return Positive is
    begin
        return A.Target_FPS;
    end Get_Target_FPS;

    --------------------
    -- Get_Delta_Time --
    --------------------

    function Get_Delta_Time (A : App) return Duration is
    begin
        return A.Current_Delta;
    end Get_Delta_Time;

end Adi.App;
