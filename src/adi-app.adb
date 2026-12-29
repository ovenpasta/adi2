--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;
with Adi.Core; use Adi.Core;
with Adi.SDL;
with Adi.SDL.TTF;
with Adi.SDL.Events;
with Adi.SDL.Render;
with Adi.SDL.Mouse;
with Adi.Widget;
with Adi.Build_Target;
with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings;
with Ada.Unchecked_Conversion;
with Adi.Clock; use Adi.Clock;
with Adi.Dispatch;
with Adi.Log;
with Adi.Widget.Context_Menu;

package body Adi.App is

    use type Adi.SDL.Render.SDL_Renderer_Ptr;

    ----------
    -- Init --
    ----------

    procedure Init (A : in out App) is
      use Adi.SDL;
    begin
      SDL_Assert (SDL_Init(Adi.SDL.SDL_INIT_VIDEO or Adi.SDL.SDL_INIT_EVENTS),"SDL_Init");
      SDL_Assert (Adi.SDL.TTF.TTF_Init,"TTF_Init");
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

    ---------
    -- Run --
    ---------

    procedure Run (A : in out App) is
        use SDL.Events;

        Event         : aliased SDL_Event;
        Should_Quit   : Boolean := False;
        Close_Handled : Boolean;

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

        Frame_Start : Time;
        Next_Frame : Time;
        DT         : Duration;

        --  macOS: Control+left-click is the secondary click. The translation
        --  latches on DOWN, so a release with Ctrl already up still pairs with the
        --  right button.
        Left_Ctrl_Translated : Boolean := False;

        --  A handle rather than a cached pointer or a borrow held across
        --  the frame.  Destroying a window from a callback that runs
        --  under a dispatch guard -- Tick, the input handlers -- queues
        --  the destroy, and Pump_Window_Store at the top of the next
        --  frame carries it out; the check below then ends the loop.
        --  A borrow spanning that pump would defer the destroy past it
        --  and the loop would keep driving a window the application
        --  believes it closed.
        function Main return Adi.Window.Window_Handle is (A.Main_Window);

        function Have_Main return Boolean
        is (Adi.Window.Is_Valid (A.Main_Window));

        procedure Convert_Event_To_Render_Coordinates is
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
             (Renderer, Event'Access);
        end Convert_Event_To_Render_Coordinates;
    begin
        A.Last_Frame := Now;

        while not Should_Quit loop
            Close_Handled := False;

            --  The event dispatch below is duplicated in
            --  wasm/src/adi-app__wasm.adb (SDL main-callback body used by
            --  the WASM callbacks mode). Apply changes to both.
            Poll_Events :
            while SDL_PollEvent (Event'Access) loop
                case Event.Event_Type is
                    when SDL_EVENT_WINDOW_CLOSE_REQUESTED =>
                        if not Should_Quit and not Close_Handled
                           and Have_Main
                        then
                            Close_Handled := True;
                            if Adi.Window.Handle_Close_Request (Main) then
                                Should_Quit := True;
                                exit Poll_Events;
                            end if;
                        end if;

                    when SDL_EVENT_QUIT =>
                        if not Should_Quit then
                            if Have_Main then
                                if Adi.Window.Handle_Close_Request (Main) then
                                    Should_Quit := True;
                                    exit Poll_Events;
                                end if;
                            else
                                Should_Quit := True;
                                exit Poll_Events;
                            end if;
                        end if;

                    --  Back from the background, Android's window is blank
                    when SDL_EVENT_WINDOW_EXPOSED
                       | SDL_EVENT_WINDOW_RESTORED =>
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

                    --  Touches arrive as finger events below; SDL's mouse
                    --  copies of them are dropped
                    when SDL_EVENT_MOUSE_MOTION =>
                        if Have_Main
                          and then To_Mouse_Motion_Event (Event).Which
                                     /= SDL_TOUCH_MOUSEID
                        then
                            Convert_Event_To_Render_Coordinates;
                            declare
                                Motion_Event : constant SDL_MouseMotionEvent :=
                                   To_Mouse_Motion_Event (Event);
                            begin
                                Adi.Window.On_Mouse_Move
                                  (Main,
                                   X => Adi.Core.Pixel_Type (Motion_Event.X),
                                   Y => Adi.Core.Pixel_Type (Motion_Event.Y));
                            end;
                        end if;

                    when SDL_EVENT_WINDOW_MOUSE_LEAVE =>
                        if Have_Main then
                            --  Force hover clear when cursor leaves window.
                            Adi.Window.On_Mouse_Move
                                  (Main,
                                   X => -1.0, Y => -1.0);
                        end if;

                    when SDL_EVENT_MOUSE_BUTTON_DOWN =>
                        if Have_Main
                          and then To_Mouse_Button_Event (Event).Which
                                     /= SDL_TOUCH_MOUSEID
                        then
                            Convert_Event_To_Render_Coordinates;
                            declare
                                Button_Event : constant SDL_MouseButtonEvent :=
                                   To_Mouse_Button_Event (Event);
                                Btn : Adi.Core.Mouse_Button :=
                                   To_Mouse_Button (Button_Event.Button);
                            begin
                                case Adi.Build_Target.Platform is
                                    when Adi.Build_Target.macOS =>
                                        if Btn = Adi.Core.Left_Button
                                          and then (SDL_GetModState
                                                    and SDL_KMOD_CTRL) /= 0
                                        then
                                            Btn := Adi.Core.Right_Button;
                                            Left_Ctrl_Translated := True;
                                        end if;
                                    when others =>
                                        null;
                                end case;
                                Adi.Window.On_Mouse_Down
                                  (Main,
                                   X => Adi.Core.Pixel_Type (Button_Event.X),
                                   Y => Adi.Core.Pixel_Type (Button_Event.Y),
                                   Button => Btn,
                                   Clicks =>
                                     Natural (Button_Event.Clicks));
                            end;
                        end if;

                    when SDL_EVENT_MOUSE_BUTTON_UP =>
                        if Have_Main
                          and then To_Mouse_Button_Event (Event).Which
                                     /= SDL_TOUCH_MOUSEID
                        then
                            Convert_Event_To_Render_Coordinates;
                            declare
                                Button_Event : constant SDL_MouseButtonEvent :=
                                   To_Mouse_Button_Event (Event);
                                Btn : Adi.Core.Mouse_Button :=
                                   To_Mouse_Button (Button_Event.Button);
                            begin
                                if Btn = Adi.Core.Left_Button
                                  and then Left_Ctrl_Translated
                                then
                                    Btn := Adi.Core.Right_Button;
                                    Left_Ctrl_Translated := False;
                                end if;
                                Adi.Window.On_Mouse_Up
                                  (Main,
                                   X => Adi.Core.Pixel_Type (Button_Event.X),
                                    Y      => Adi.Core.Pixel_Type (Button_Event.Y),
                                    Button => Btn);
                            end;
                        end if;

                    when SDL_EVENT_MOUSE_WHEEL =>
                        if Have_Main then
                            Convert_Event_To_Render_Coordinates;
                            declare
                                Wheel_Event : constant SDL_MouseWheelEvent :=
                                   To_Mouse_Wheel_Event (Event);
                                DX : Adi.Core.Pixel_Type :=
                                   Adi.Core.Pixel_Type (Wheel_Event.X);
                                DY : Adi.Core.Pixel_Type :=
                                   Adi.Core.Pixel_Type (Wheel_Event.Y);
                            begin
                                Adi.Window.Map_Shifted_Wheel
                                  ((SDL_GetModState and SDL_KMOD_SHIFT) /= 0,
                                   DX, DY);
                                Adi.Window.On_Mouse_Wheel
                                  (Main,
                                   X => Adi.Core.Pixel_Type (Wheel_Event.Mouse_X),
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
                            Convert_Event_To_Render_Coordinates;
                            declare
                                F : constant SDL_TouchFingerEvent :=
                                   To_Touch_Finger_Event (Event);
                                Id : constant Adi.Window.Finger_Id :=
                                   Adi.Window.Finger_Id (F.Finger_ID);
                                X : constant Adi.Core.Pixel_Type :=
                                   Adi.Core.Pixel_Type (F.X);
                                Y : constant Adi.Core.Pixel_Type :=
                                   Adi.Core.Pixel_Type (F.Y);
                                --  Nanoseconds, to microsecond precision
                                Time : constant Duration :=
                                   Duration (Long_Long_Integer
                                               (F.Timestamp / 1_000))
                                   / 1_000_000;
                            begin
                                if Event.Event_Type = SDL_EVENT_FINGER_DOWN
                                then
                                    Adi.Window.On_Finger_Down
                                      (Main, Id, X, Y, Time);
                                elsif Event.Event_Type
                                        = SDL_EVENT_FINGER_MOTION
                                then
                                    Adi.Window.On_Finger_Move
                                      (Main, Id, X, Y, Time);
                                elsif Event.Event_Type = SDL_EVENT_FINGER_UP
                                then
                                    Adi.Window.On_Finger_Up
                                      (Main, Id, X, Y, Time);
                                else
                                    Adi.Window.On_Finger_Cancel (Main, Id);
                                end if;
                            end;
                        end if;

                    when SDL_EVENT_KEY_DOWN =>
                        if Have_Main then
                            declare
                                Key_Event : constant SDL_KeyboardEvent :=
                                   To_Keyboard_Event (Event);
                            begin
                                Adi.Window.On_Key_Down
                                  (Main,
                                   Scancode => Key_Event.Scancode,
                                   Keycode  => Key_Event.Key,
                                   Key_Mod  => Key_Event.Key_Mod,
                                   Repeat   => Boolean (Key_Event.Is_Repeat));
                            end;
                        end if;

                    when SDL_EVENT_KEY_UP =>
                        if Have_Main then
                            declare
                                Key_Event : constant SDL_KeyboardEvent :=
                                   To_Keyboard_Event (Event);
                            begin
                                Adi.Window.On_Key_Up
                                  (Main,
                                   Scancode => Key_Event.Scancode,
                                   Key_Mod  => Key_Event.Key_Mod,
                                   Repeat   => Boolean (Key_Event.Is_Repeat));
                            end;
                        end if;

                    when SDL_EVENT_TEXT_INPUT =>
                        if Have_Main then
                            declare
                                use Interfaces.C.Strings;
                                Text_Event : constant SDL_TextInputEvent :=
                                  To_Text_Input_Event (Event);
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
            end loop Poll_Events;

            --  Drain deferred dispatch queue (posted from background
            --  tasks or previous-frame callbacks).
            declare
               Had_Dispatch : constant Boolean :=
                 Adi.Dispatch.Pending_Count > 0;
            begin
               Adi.Dispatch.Drain;
               if Had_Dispatch and then Have_Main then
                  Adi.Window.Request_Redraw (Main);
               end if;
            end;

            Adi.Widget.Pump_Widget_Store;
            Adi.Widget.Context_Menu.Pump_Menu_Store;
            Adi.Window.Pump_Window_Store;

            --  Main window can be destroyed from callbacks; terminate cleanly.
            if not Have_Main then
               Should_Quit := True;
               exit;
            end if;

            Frame_Start := Now;
            DT := To_Duration (Frame_Start - A.Last_Frame);
            A.Current_Delta := DT;
            A.Last_Frame := Frame_Start;

            if Have_Main then
                Adi.Window.Tick (Main, DT);
            end if;

            if Have_Main then
                Adi.Window.Render (Main);
            end if;

            Next_Frame := Frame_Start + A.Frame_Period;
            Sleep_Until (Next_Frame);
        end loop;

        --  Destroy window/store entry eagerly while caller scopes are alive.
        Adi.Window.Destroy (A.Main_Window);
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
