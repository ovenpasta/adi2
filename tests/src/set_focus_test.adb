pragma Ada_2022;

with Ada.Environment_Variables;
with Adi.SDL;                 use Adi.SDL;
with Adi.SDL.Properties;
with Adi.SDL.TTF;
with Adi.SDL.Video;
with Adi.Widget;              use Adi.Widget;
with Adi.Widget.Box;          use Adi.Widget.Box;
with Adi.Widget.Button;
with Adi.Widget.Label;
with Adi.Widget.Text_Input;
with Adi.Widget_Styles;       use Adi.Widget_Styles;
with Adi.CSS_Styles;          use Adi.CSS_Styles;
with Adi.Window;
with SDL_Stand_Ins;
with Test_Support;            use Test_Support;

--  Window.Set_Focus moves focus only to a widget that can take it, and
--  a refused target leaves the focus where it was.
procedure Set_Focus_Test is

   procedure Ensure_SDL_Initialized (Ready : out Boolean) is
   begin
      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Ready := Boolean (SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS));
      Assert (Ready, "SDL_Init should succeed with dummy driver");
      if Ready then
         Ready := Boolean (Adi.SDL.TTF.TTF_Init);
         Assert (Ready, "TTF_Init should succeed");
      end if;
   end Ensure_SDL_Initialized;

   function New_Field return Widget_Handle is
     (Adi.Widget.Text_Input."+" (Adi.Widget.Text_Input.Create_Handle));

   procedure Test_Text_Input is
      function Text_Input_Active
        (Window : Adi.SDL.Video.SDL_Window_Ptr) return C_bool
        with Import, Convention => C, External_Name => "SDL_TextInputActive";
      function Stop_Text_Input
        (Window : Adi.SDL.Video.SDL_Window_Ptr) return C_bool
        renames Adi.SDL.Video.SDL_StopTextInput;

      Root   : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Field  : constant Widget_Handle := New_Field;
      Plain  : constant Widget_Handle := New_Field;
      Button : constant Widget_Handle :=
        Adi.Widget.Button.To_Widget_Handle (Adi.Widget.Button.Create_Handle ("button"));
      W      : Adi.Window.Window_Handle;

      function Active return Boolean is
        (Boolean (Text_Input_Active (Adi.Window.Get_SDL_Window (W))));
   begin
      Section ("Text input goes with the focus");
      Add_Child (+Root, Field);
      Add_Child (+Root, Plain);
      Add_Child (+Root, Button);
      W := Adi.Window.Create_Window_Handle ("Text input", (300.0, 300.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Adi.Window.Set_Focus (W, Button);
      Assert (Active, "for any widget, where there is no screen keyboard");

      SDL_Stand_Ins.Screen_Keyboard := True;
      Adi.Window.Set_Focus (W, Field);
      Assert (Active, "a text field brings a screen keyboard up");
      Assert (Boolean (Stop_Text_Input (Adi.Window.Get_SDL_Window (W))),
              "the user puts it away");
      Adi.Window.Set_Focus (W, Field);
      Assert (Active, "and has it back from the field, still focused");
      Adi.Window.Set_Focus (W, Button);
      Assert (not Active, "a button does not bring it up");

      Adi.Widget.Text_Input.Set_Password_Mode
        (Adi.Widget.Text_Input.Try_As_Text_Input (Field));
      Adi.Window.Set_Focus (W, Field);
      Assert (Active and then SDL_Stand_Ins.Text_Input_Type
                = Adi.SDL.Properties.Textinput_Type_Text_Password_Hidden,
              "the keyboard is told of a password");
      Adi.Window.Set_Focus (W, Plain);
      Assert (Active and then SDL_Stand_Ins.Text_Input_Type = 0,
              "and of plain text after it");
      Adi.Widget.Text_Input.Set_Password_Mode
        (Adi.Widget.Text_Input.Try_As_Text_Input (Plain));
      Adi.Window.Set_Focus (W, Plain);
      Assert (SDL_Stand_Ins.Text_Input_Type
                = Adi.SDL.Properties.Textinput_Type_Text_Password_Hidden,
              "and when the focused field becomes one and is tapped");
      SDL_Stand_Ins.Screen_Keyboard := False;
      Adi.Window.Destroy (W);
   end Test_Text_Input;

   procedure Test_Set_Focus is
      Root     : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Field_A  : constant Widget_Handle := New_Field;
      Field_B  : constant Widget_Handle := New_Field;
      Label    : constant Widget_Handle :=
        Adi.Widget.Label.To_Widget_Handle
          (Adi.Widget.Label.Create_Handle ("not focusable"));
      Hidden   : constant Widget_Handle :=
        Adi.Widget.Button.To_Widget_Handle
          (Adi.Widget.Button.Create_Handle ("hidden"));
      Disabled : constant Widget_Handle :=
        Adi.Widget.Button.To_Widget_Handle
          (Adi.Widget.Button.Create_Handle ("disabled"));
      Outside  : Widget_Handle := New_Field;
      Gone     : constant Widget_Handle := New_Field;
      W        : Adi.Window.Window_Handle;
   begin
      Section ("Set_Focus refuses what cannot take focus");

      Add_Child (+Root, Field_A);
      Add_Child (+Root, Field_B);
      Add_Child (+Root, Label);
      Add_Child (+Root, Hidden);
      Add_Child (+Root, Disabled);
      Add_Child (+Root, Gone);
      Set_Visible (Hidden, False);
      Set_Disabled (Disabled);

      W := Adi.Window.Create_Window_Handle ("Set_Focus", (300.0, 300.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Assert (Adi.Window.Set_Focus (W, Field_A),
              "a focusable widget in the window takes focus");
      Assert (Adi.Window.Get_Focus_Handle (W) = Field_A,
              "and holds it");
      Assert (Adi.Window.Set_Focus (W, Field_A),
              "focusing the focused widget again answers True");

      Assert (not Adi.Window.Set_Focus (W, Label),
              "a widget that is not focusable is refused");
      Assert (Adi.Window.Get_Focus_Handle (W) = Field_A,
              "and focus stays where it was");

      Adi.Window.Set_Focus (W, Label);
      Assert (Adi.Window.Get_Focus_Handle (W) = Field_A,
              "the procedure keeps focus on refusal too");

      Assert (not Adi.Window.Set_Focus (W, Hidden),
              "a hidden widget is refused");
      Assert (not Adi.Window.Set_Focus (W, Disabled),
              "a disabled widget is refused");
      Assert (not Adi.Window.Set_Focus (W, Outside),
              "a widget outside the window is refused");
      Assert (Adi.Window.Get_Focus_Handle (W) = Field_A,
              "none of them moved the focus");

      declare
         Doomed : Widget_Handle := Gone;
      begin
         Destroy (Doomed);   --  nulls Doomed; Gone keeps the stale id
      end;
      Pump_Widget_Store;
      Assert (not Is_Valid (Gone), "the destroyed widget's handle is stale");
      Assert (not Adi.Window.Set_Focus (W, Gone),
              "a stale handle is refused");
      Assert (Adi.Window.Get_Focus_Handle (W) = Field_A,
              "and focus stays where it was");

      Assert (Adi.Window.Set_Focus (W, Field_B),
              "focus moves to another focusable widget");
      Assert (Adi.Window.Get_Focus_Handle (W) = Field_B,
              "which then holds it");

      Assert (Adi.Window.Set_Focus (W, Null_Handle),
              "Null_Handle clears focus and answers True");
      Assert (Adi.Window.Get_Focus_Handle (W) = Null_Handle,
              "nothing holds focus after Null_Handle");

      Section ("A focused widget that is hidden still loses focus");

      Adi.Window.Set_Focus (W, Field_A);
      Set_Visible (Field_A, False);
      Adi.Window.Render (W);
      Assert (Adi.Window.Get_Focus_Handle (W) = Null_Handle,
              "hiding the focused widget clears focus");

      Section ("Overlays, hidden ancestors, and focus taken away");

      declare
         Overlay_Field : constant Widget_Handle := New_Field;
         Shown_Box     : constant Box_Handle := Create_Handle;
         Hidden_Box    : constant Box_Handle := Create_Handle;
         Styled_Box    : constant Box_Handle := Create_Handle;
         In_Hidden     : constant Widget_Handle := New_Field;
         In_Styled     : constant Widget_Handle := New_Field;
         Doomed        : Widget_Handle := New_Field;
         Hidden_Rules  : constant Style_Rules :=
           (Visibility => Set (Visibility_Hidden), others => <>);
      begin
         Set_Visible (Field_A, True);
         Add_Child (+Root, +Shown_Box);
         Add_Child (+Root, +Hidden_Box);
         Add_Child (+Root, +Styled_Box);
         Add_Child (+Hidden_Box, In_Hidden);
         Add_Child (+Styled_Box, In_Styled);
         Add_Child (+Shown_Box, Doomed);
         Set_Visible (+Hidden_Box, False);
         Set_Part_Style (+Styled_Box, Main_Part, From (Hidden_Rules).Build);
         Adi.Window.Add_Overlay (W, Overlay_Field);
         Adi.Window.Render (W);

         Assert (Adi.Window.Set_Focus (W, Overlay_Field),
                 "a widget in an overlay takes focus");
         Assert (not Adi.Window.Set_Focus (W, In_Hidden),
                 "a widget under a hidden ancestor is refused");
         Assert (not Adi.Window.Set_Focus (W, In_Styled),
                 "a widget under a visibility: hidden ancestor is refused");
         Assert (Adi.Window.Get_Focus_Handle (W) = Overlay_Field,
                 "and the overlay field keeps focus");

         Assert (Adi.Window.Set_Focus (W, Field_A), "back to the field");
         Set_Disabled (Field_A);
         Adi.Window.Render (W);
         Assert (Adi.Window.Get_Focus_Handle (W) = Null_Handle,
                 "disabling the focused widget clears focus");
         Set_Disabled (Field_A, False);

         Assert (Adi.Window.Set_Focus (W, Doomed), "focus on a field");
         Destroy (Doomed);
         Pump_Widget_Store;
         Assert (Adi.Window.Get_Focus_Handle (W) = Null_Handle,
                 "destroying the focused widget clears focus");
         Adi.Window.Remove_Overlay (W, Overlay_Field);
      end;

      Section ("Set_Focus through a window handle that is gone");

      Adi.Window.Destroy (W);
      Assert (not Adi.Window.Set_Focus (W, Field_B),
              "a destroyed window answers False");

      Destroy (Outside);
      Pump_Widget_Store;
   end Test_Set_Focus;

   Ready : Boolean;
begin
   Start_Suite ("Set_Focus Test");

   Ensure_SDL_Initialized (Ready);
   if Ready then
      Test_Set_Focus;
      Test_Text_Input;
   end if;

   Finish;
end Set_Focus_Test;
