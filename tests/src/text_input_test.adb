pragma Ada_2022;

with Ada.Environment_Variables;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.Core; use Adi.Core;
with Adi.Font;
with Adi.OS;
with Adi.SDL;
with Adi.SDL.TTF;
with Adi.Widget; use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Label;
with Adi.Widget.Text_Editor;
with Adi.Widget.Text_Input; use Adi.Widget.Text_Input;
with Adi.Widget_Styles; use Adi.Widget_Styles;
with Adi.Window;
with Adi.SDL.Events; use Adi.SDL.Events;
with Test_Support;

procedure Text_Input_Test is

   type Handle_Pair is array (Positive range <>) of Text_Input_Handle;

   type Widget_Handle_List is array (Positive range <>) of Widget_Handle;

   Bullet : constant Code_Point := Wide_Wide_Character'Val (16#2022#);

   procedure Test_Default_Password_State is
      W : constant Text_Input_Handle := Create_Handle ("hello");
   begin
      Put_Line ("Test: Default password state");
      Test_Support.Assert (not Is_Password_Mode (W),
              "password mode is False by default");
      Test_Support.Assert (Get_Password_Character (W) = Bullet,
              "default password character is U+2022 BULLET");
   end Test_Default_Password_State;

   procedure Test_Toggle_Password_Mode is
      W : constant Text_Input_Handle := Create_Handle ("hello");
   begin
      Put_Line ("Test: Toggle password mode");
      Set_Password_Mode (W, True);
      Test_Support.Assert (Is_Password_Mode (W), "password mode is True after set");
      Set_Password_Mode (W, False);
      Test_Support.Assert (not Is_Password_Mode (W), "password mode is False after unset");
   end Test_Toggle_Password_Mode;

   procedure Test_Get_Text_Returns_Real_Text is
      W : constant Text_Input_Handle := Create_Handle ("secret123");
   begin
      Put_Line ("Test: Get_Text returns the real text in password mode");
      Set_Password_Mode (W, True);
      Test_Support.Assert (Get_Text (W) = "secret123",
              "Get_Text still returns the unmasked text");
   end Test_Get_Text_Returns_Real_Text;

   --  Code_Point excludes what is no mask: no character or several,
   --  malformed bytes, a surrogate.
   procedure Test_Set_Password_Character is
      W : constant Text_Input_Handle := Create_Handle ("ab");

      procedure Check (Mask : Code_Point; Bytes : String) is
      begin
         Set_Password_Character (W, Mask);
         Build_Items (+W);
         Test_Support.Assert
           (Get_Password_Character (W) = Mask
            and then To_String (Get_Items_For_Part (+W, Text_Part).First_Element.Text_Content)
                     = Bytes & Bytes,
            "the mask of code" & Wide_Wide_Character'Pos (Mask)'Image & " masks each character");
      end Check;

      function B (Code : Natural) return Character is (Character'Val (Code));
   begin
      Put_Line ("Test: Set_Password_Character");
      Set_Password_Mode (W, True);
      Check ('*', "*");
      Check (Bullet, B (16#E2#) & B (16#80#) & B (16#A2#));
      Check (Wide_Wide_Character'Val (16#1F600#),
             B (16#F0#) & B (16#9F#) & B (16#98#) & B (16#80#));
   end Test_Set_Password_Character;

   --  The field looks empty whatever it holds.
   procedure Test_No_Echo is
      W     : constant Text_Input_Handle := Create_Handle ("");
      Empty : constant Text_Input_Handle := Create_Handle ("");

      function Only (H : Text_Input_Handle; P : Part_Kind) return Item is
      begin
         Build_Items (+H);
         return Get_Items_For_Part (+H, P).First_Element;
      end Only;

      procedure Looks_Empty (What : String) is
      begin
         Test_Support.Assert
           (Length (Only (W, Text_Part).Text_Content) = 0
            and then Only (W, Text_Part).Geometry = Only (Empty, Text_Part).Geometry
            and then Only (W, Cursor_Part).Geometry = Only (Empty, Cursor_Part).Geometry
            and then Only (W, Selected_Part).Geometry.Width = 0.0,
            "looks empty " & What);
      end Looks_Empty;

      procedure Key (Code : SDL_Scancode; Mods : SDL_Keymod := 0) is
      begin
         On_Key_Down (+W, Code, Mods, False);
      end Key;
   begin
      Put_Line ("Test: No_Echo shows nothing");
      for H of Handle_Pair'[W, Empty] loop
         Set_Geometry (+H, (X => 0.0, Y => 0.0, Width => 300.0, Height => 40.0));
         Set_State (+H, State_Focused, True);
      end loop;
      Set_Password_Mode (W, True);
      Set_Password_Character (W, No_Echo);

      On_Text_Input (+W, "secr");
      Looks_Empty ("once typed in");
      Key (SDL_SCANCODE_BACKSPACE);
      Test_Support.Assert (Get_Text (W) = "sec", "backspace deletes a character");
      On_Mouse_Down (+W, 100.0, 20.0, Left_Button, 1);
      On_Mouse_Up (+W, 100.0, 20.0, Left_Button);
      On_Text_Input (+W, "ret");
      Test_Support.Assert (Get_Text (W) = "secret", "typing after a click goes on at the end");
      Key (SDL_SCANCODE_HOME);
      Key (SDL_SCANCODE_RIGHT);
      Looks_Empty ("the caret moved");
      Key (SDL_SCANCODE_DELETE);
      Test_Support.Assert (Get_Text (W) = "scret", "the keys move the caret in the text");
      Key (SDL_SCANCODE_A, SDL_KMOD_CTRL);
      Looks_Empty ("all selected");
      On_Text_Input (+W, "x");
      Test_Support.Assert (Get_Text (W) = "x", "typing replaces the selection");
   end Test_No_Echo;

   procedure Test_Double_Click_Selects_All_In_Password_Mode is
      W : constant Text_Input_Handle := Create_Handle ("abc def");
   begin
      Put_Line ("Test: Double-click selects all in password mode");
      Set_Password_Mode (W, True);
      --  Word boundaries would leak where the space is. Confirm by
      --  double-clicking then typing a single char: the whole buffer
      --  must be replaced, not just a word.
      On_Mouse_Down (+W, 0.0, 0.0, Left_Button, 2);
      On_Mouse_Up (+W, 0.0, 0.0, Left_Button);
      On_Text_Input (+W, "Z");
      Test_Support.Assert (Get_Text (W) = "Z",
              "double-click + type replaces the whole buffer");
   end Test_Double_Click_Selects_All_In_Password_Mode;

   procedure Test_Cut_Suppressed_In_Password_Mode is
      W : constant Text_Input_Handle := Create_Handle ("hello");
   begin
      Put_Line ("Test: Ctrl+X is a no-op when password mode is on");
      Set_Password_Mode (W, True);
      On_Key_Down (+W, SDL_SCANCODE_A, SDL_KMOD_CTRL, False);
      On_Key_Down (+W, SDL_SCANCODE_X, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "hello",
              "buffer unchanged after Ctrl+X in password mode");
   end Test_Cut_Suppressed_In_Password_Mode;

   --  Runs before SDL is up, where the clipboard write is refused.
   procedure Test_Cut_Keeps_Text_When_Clipboard_Refuses is
      W : constant Text_Input_Handle := Create_Handle ("hello");
   begin
      Put_Line ("Test: Ctrl+X keeps the text when the clipboard refuses");
      Test_Support.Assert (not Adi.OS.Set_Clipboard_Text ("probe"),
              "the clipboard declines before the video subsystem is up,"
              & " and says so");

      On_Key_Down (+W, SDL_SCANCODE_A, SDL_KMOD_CTRL, False);
      On_Key_Down (+W, SDL_SCANCODE_X, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "hello",
              "Cut may delete only what it managed to copy: deleting"
              & " anyway loses the text with nothing to paste back");
   end Test_Cut_Keeps_Text_When_Clipboard_Refuses;

   Activations : Natural := 0;
   Activated_W : Widget_Handle := Null_Handle;

   procedure Count_Activation (W : Widget_Handle) is
   begin
      Activations := Activations + 1;
      Activated_W := W;
   end Count_Activation;

   procedure Test_Activated is
      W  : constant Text_Input_Handle := Create_Handle ("typed");
      Id : Activate_Signals.Connection_Id;
   begin
      Put_Line ("Test: Return and keypad Enter fire Activated");
      Activations := 0;
      Id := Connect_Activated (W, Count_Activation'Unrestricted_Access);

      On_Key_Down (+W, SDL_SCANCODE_RETURN, 0, False);
      Test_Support.Assert (Activations = 1, "Return fires Activated once");
      Test_Support.Assert (Activated_W = +W,
              "the callback receives the input's handle");

      On_Key_Down (+W, SDL_SCANCODE_KP_ENTER, 0, False);
      Test_Support.Assert (Activations = 2,
              "keypad Enter fires Activated once");

      On_Key_Down (+W, SDL_SCANCODE_RETURN, 0, True);
      Test_Support.Assert (Activations = 2, "a held Return does not repeat");
      Test_Support.Assert (Get_Text (W) = "typed",
              "Return and keypad Enter leave the text alone");

      On_Key_Down (+W, SDL_SCANCODE_LEFT, 0, False);
      On_Key_Down (+W, SDL_SCANCODE_SPACE, 0, False);
      On_Key_Down (+W, SDL_SCANCODE_TAB, 0, False);
      On_Key_Down (+W, SDL_SCANCODE_BACKSPACE, 0, False);
      On_Key_Down (+W, SDL_SCANCODE_ESCAPE, 0, False);
      On_Text_Input (+W, "x");
      Test_Support.Assert (Activations = 2, "other keys do not fire it");

      Disconnect_Activated (W, Id);
      On_Key_Down (+W, SDL_SCANCODE_RETURN, 0, False);
      Test_Support.Assert (Activations = 2,
              "a disconnected callback is not called");
   end Test_Activated;

   Undo_Changes : Natural := 0;

   procedure Count_Undo_Change (W : Widget_Handle; Text : String) is
      pragma Unreferenced (W, Text);
   begin
      Undo_Changes := Undo_Changes + 1;
   end Count_Undo_Change;

   procedure Test_Create_History is
      With_Text : constant Text_Input_Handle := Create_Handle ("foo");
      Empty     : constant Text_Input_Handle := Create_Handle ("");
   begin
      Put_Line ("Test: the history Create_Handle leaves");
      Connect_Changed (With_Text, Count_Undo_Change'Unrestricted_Access);
      Undo_Changes := 0;
      On_Key_Down (+With_Text, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (With_Text) = "" and then Undo_Changes = 1,
              "one undo takes the initial text back to empty");
      On_Key_Down (+With_Text, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Undo_Changes = 1,
              "and there is nothing before it");

      --  Create_Handle ("") clears the buffer, which is one step
      Connect_Changed (Empty, Count_Undo_Change'Unrestricted_Access);
      Undo_Changes := 0;
      On_Key_Down (+Empty, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      On_Key_Down (+Empty, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (Empty) = "" and then Undo_Changes = 1,
              "an empty field has the one step its clear made");
   end Test_Create_History;


   ---------------------------------------------------------------------------
   --  Activated through the window's key routing
   ---------------------------------------------------------------------------

   Routed       : Natural := 0;
   Doomed_Field : Widget_Handle := Null_Handle;
   Self_Conn    : Activate_Signals.Connection_Id :=
     Activate_Signals.No_Connection;
   Late_Ran     : Boolean := False;

   procedure Count_Routed (W : Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Routed := Routed + 1;
   end Count_Routed;

   procedure Destroy_On_Activate (W : Widget_Handle) is
      Target : Widget_Handle := W;
   begin
      Destroy (Target);
   end Destroy_On_Activate;

   procedure Disconnect_Self (W : Widget_Handle) is
   begin
      Disconnect_Activated (Try_As_Text_Input (W), Self_Conn);
   end Disconnect_Self;

   procedure Late_Activate (W : Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Late_Ran := True;
   end Late_Activate;

   procedure Test_Activated_Through_Window is
      Win   : Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Activated", (320.0, 240.0));
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Field : constant Text_Input_Handle := Create_Handle ("x");
      Other : constant Text_Input_Handle := Create_Handle ("y");

      procedure Press (Scancode : SDL_Scancode; Mods : SDL_Keymod := 0;
                       Repeat : Boolean := False) is
      begin
         Adi.Window.On_Key_Down (Win, Scancode, 0, Mods, Repeat);
      end Press;
   begin
      Put_Line ("Test: Activated through the window's key routing");
      Add_Child (Adi.Widget.Box.To_Widget_Handle (Root), +Field);
      Add_Child (Adi.Widget.Box.To_Widget_Handle (Root), +Other);
      Adi.Window.Set_Root (Win, Adi.Widget.Box.To_Widget_Handle (Root));
      Adi.Window.Render (Win);
      Connect_Activated (Field, Count_Routed'Unrestricted_Access);
      Test_Support.Assert (Adi.Window.Set_Focus (Win, +Field),
              "the field takes focus");

      Routed := 0;
      Press (SDL_SCANCODE_RETURN);
      Test_Support.Assert (Routed = 1, "Return fires Activated");
      Press (SDL_SCANCODE_RETURN, SDL_KMOD_SHIFT);
      Test_Support.Assert (Routed = 2, "Shift+Return fires it");
      Press (SDL_SCANCODE_KP_ENTER);
      Test_Support.Assert (Routed = 3, "keypad Enter fires it");
      Press (SDL_SCANCODE_RETURN, SDL_KMOD_CTRL);
      Press (SDL_SCANCODE_RETURN, SDL_KMOD_ALT);
      Press (SDL_SCANCODE_KP_ENTER, SDL_KMOD_GUI);
      Test_Support.Assert (Routed = 3,
              "Ctrl, Alt or GUI with Return or keypad Enter does not");
      Press (SDL_SCANCODE_RETURN, Repeat => True);
      Test_Support.Assert (Routed = 3, "nor does a repeat");

      Test_Support.Assert (Adi.Window.Set_Focus (Win, +Other),
              "focus moves to the other field");
      Press (SDL_SCANCODE_RETURN);
      Test_Support.Assert (Routed = 3,
              "Return goes to the focused field only");

      --  A callback that disconnects itself, then one queued behind it
      Self_Conn := Connect_Activated
        (Other, Disconnect_Self'Unrestricted_Access);
      Connect_Activated (Other, Late_Activate'Unrestricted_Access);
      Late_Ran := False;
      Press (SDL_SCANCODE_RETURN);
      Test_Support.Assert (Late_Ran,
              "a callback disconnecting itself mid-emit does not stop the"
              & " next one");

      --  A callback that destroys the field
      Test_Support.Assert (Adi.Window.Set_Focus (Win, +Field),
              "focus back on the first field");
      Doomed_Field := +Field;
      Connect_Activated (Field, Destroy_On_Activate'Unrestricted_Access);
      Connect_Activated (Field, Count_Routed'Unrestricted_Access);
      Routed := 0;
      Press (SDL_SCANCODE_RETURN);
      Test_Support.Assert (Routed = 2,
              "subscribers queued behind the destroying one still run");
      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Doomed_Field),
              "the field is gone once the dispatch has unwound");
      Test_Support.Assert
        (Adi.Window.Get_Focus_Handle (Win) = Null_Handle,
         "and nothing holds focus");
      Adi.Window.Destroy (Win);
   end Test_Activated_Through_Window;

   procedure Start_SDL is
      Ok : Adi.SDL.C_bool;
   begin
      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Ok := Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO);
      Test_Support.Assert (Boolean (Ok),
              "SDL_Init should succeed with dummy driver");
   end Start_SDL;

   procedure Test_Cut_Works_When_Not_Password is
      W : constant Text_Input_Handle := Create_Handle ("hello");
   begin
      Put_Line ("Test: Ctrl+X still cuts when password mode is off");
      Test_Support.Assert (Adi.OS.Set_Clipboard_Text ("probe"),
              "the clipboard accepts text once the video subsystem is up");

      On_Key_Down (+W, SDL_SCANCODE_A, SDL_KMOD_CTRL, False);
      On_Key_Down (+W, SDL_SCANCODE_X, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "",
              "buffer cleared after Ctrl+X without password mode");
   end Test_Cut_Works_When_Not_Password;

   ---------------------------------------------------------------------------
   --  A Changed callback may destroy the input from the context-menu path
   --
   --  The dispatch that gets there runs on the menu popup, not on the
   --  input, so the input has to be pinned by the code that reaches into
   --  it.  The Changed subscriber array lives inside the input: a second
   --  subscriber queued behind the destroying one is reachable only
   --  while the input is still there.
   ---------------------------------------------------------------------------

   Doomed_Input   : Widget_Handle := Null_Handle;
   First_Menu_Ran : Boolean := False;
   Late_Menu_Ran  : Boolean := False;

   procedure Destroy_On_Menu_Change (W : Widget_Handle; Text : String) is
      pragma Unreferenced (Text);
      Target : Widget_Handle := W;
   begin
      First_Menu_Ran := True;
      Destroy (Target);
   end Destroy_On_Menu_Change;

   procedure Late_Menu_Change (W : Widget_Handle; Text : String) is
      pragma Unreferenced (W, Text);
   begin
      Late_Menu_Ran := True;
   end Late_Menu_Change;

   --  Depth-first search for the row label carrying Text, so the click
   --  below lands on a row the menu really laid out rather than on a
   --  guessed offset.
   function Find_Row (Root : Widget_Handle; Text : String) return Widget_Handle
   is
      Label_H : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Try_As_Label (Root);
   begin
      if Adi.Widget.Label.Is_Valid (Label_H)
        and then Adi.Widget.Label.Get_Text (Label_H) = Text
      then
         return Root;
      end if;

      for I in 1 .. Child_Count (Root) loop
         declare
            Found : constant Widget_Handle :=
              Find_Row (Get_Child_Handle (Root, I), Text);
         begin
            if Is_Valid (Found) then
               return Found;
            end if;
         end;
      end loop;
      return Null_Handle;
   end Find_Row;

   procedure Test_Menu_Command_Destroys_Own_Input is
      Win : constant Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle
          ("Text Input Menu Test", (320.0, 240.0));
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      W    : constant Text_Input_Handle := Create_Handle ("");
      Kept : constant Widget_Handle := To_Widget_Handle (W);
      Undo_Row : Widget_Handle := Null_Handle;
      Popup    : Widget_Handle := Null_Handle;
      Shown    : Boolean;
   begin
      Put_Line ("Test: a context-menu command destroys its own text input");

      Add_Child (Adi.Widget.Box.To_Widget_Handle (Root), Kept);
      Adi.Window.Set_Root (Win, Adi.Widget.Box.To_Widget_Handle (Root));

      On_Text_Input (Kept, "abc");
      Test_Support.Assert (Get_Text (W) = "abc", "the buffer took the text");

      Doomed_Input   := Kept;
      First_Menu_Ran := False;
      Late_Menu_Ran  := False;
      Connect_Changed (W, Destroy_On_Menu_Change'Unrestricted_Access);
      Connect_Changed (W, Late_Menu_Change'Unrestricted_Access);

      Shown := Bubble_Context_Menu (Kept, 20.0, 20.0);
      Test_Support.Assert (Shown, "the input answered the context-menu request");

      for I in 1 .. Adi.Window.Overlay_Count (Win) loop
         Popup := Adi.Window.Get_Overlay_Handle (Win, I);
         Undo_Row := Find_Row (Popup, "Undo");
         exit when Is_Valid (Undo_Row);
      end loop;
      Test_Support.Assert (Is_Valid (Undo_Row),
              "the shown menu has an Undo row");

      declare
         G : constant Rectangle := Get_Geometry (Undo_Row);
      begin
         Test_Support.Assert (G.Height > 0.0, "the Undo row was laid out");
         On_Mouse_Down
           (Popup,
            X      => G.X + G.Width / 2.0,
            Y      => G.Y + G.Height / 2.0,
            Button => Left_Button,
            Clicks => 1);
      end;

      Test_Support.Assert (First_Menu_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Menu_Ran,
              "a Changed subscriber queued behind the destroying one"
              & " still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Doomed_Input),
              "the text input is gone once the dispatch has unwound");
   end Test_Menu_Command_Destroys_Own_Input;

   User_Requests : Natural := 0;

   procedure Count_Request (W : Widget_Handle; X, Y : Pixel_Type) is
      pragma Unreferenced (W, X, Y);
   begin
      User_Requests := User_Requests + 1;
   end Count_Request;

   --  The menu is built by the first request, and answers it; another
   --  subscriber hears each request once
   procedure Test_First_Request_Builds_Menu is
      Win    : Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Lazy menu", (320.0, 240.0));
      Root   : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Editor : constant Widget_Handle :=
        Adi.Widget.Text_Editor."+" (Adi.Widget.Text_Editor.Create_Handle);
      Input  : constant Widget_Handle := +Create_Handle ("abc");
      Found  : Widget_Handle;
   begin
      Put_Line ("Test: the first context-menu request builds the menu");
      Add_Child (Adi.Widget.Box.To_Widget_Handle (Root), Editor);
      Add_Child (Adi.Widget.Box.To_Widget_Handle (Root), Input);
      Adi.Window.Set_Root (Win, Adi.Widget.Box.To_Widget_Handle (Root));
      Adi.Window.Render (Win);

      for Target of Widget_Handle_List'(Editor, Input) loop
         Test_Support.Assert (Has_Context_Menu (Target),
                 "a text field answers context-menu requests");
         Connect_Context_Menu (Target, Count_Request'Unrestricted_Access);
         User_Requests := 0;
         for Request in 1 .. 2 loop
            Test_Support.Assert (Bubble_Context_Menu (Target, 10.0, 10.0),
                    "request" & Request'Image & " is taken");
            Test_Support.Assert (User_Requests = Request,
                    "a handler the application connected hears request"
                    & Request'Image & " once: heard"
                    & User_Requests'Image);
            Found := Null_Handle;
            for I in 1 .. Adi.Window.Overlay_Count (Win) loop
               Found :=
                 Find_Row (Adi.Window.Get_Overlay_Handle (Win, I), "Undo");
               exit when Is_Valid (Found);
            end loop;
            Test_Support.Assert (Is_Valid (Found),
                    "and request" & Request'Image & " shows the menu");
            Adi.Window.Clear_Overlays (Win);
         end loop;
      end loop;
      Adi.Window.Destroy (Win);
   end Test_First_Request_Builds_Menu;

begin
   Test_Support.Start_Suite ("Text input test");
   New_Line;

   Test_Default_Password_State;
   Test_Toggle_Password_Mode;
   Test_Get_Text_Returns_Real_Text;
   Test_Double_Click_Selects_All_In_Password_Mode;
   Test_Cut_Suppressed_In_Password_Mode;
   Test_Cut_Keeps_Text_When_Clipboard_Refuses;
   Test_Activated;
   Test_Create_History;

   --  Order matters: the case above needs a clipboard that refuses, this
   --  one needs a clipboard that works.
   Start_SDL;
   Test_Cut_Works_When_Not_Password;
   Test_Menu_Command_Destroys_Own_Input;
   Test_Activated_Through_Window;
   Test_First_Request_Builds_Menu;

   Test_Support.Assert (Boolean (Adi.SDL.TTF.TTF_Init), "SDL_ttf initialises");
   Adi.Font.Set_Default_Font
     (Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf"));
   Test_Set_Password_Character;
   Test_No_Echo;

   New_Line;
   Test_Support.Finish;
end Text_Input_Test;
