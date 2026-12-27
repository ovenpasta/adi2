--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Environment_Variables;
with Adi.Core;                 use Adi.Core;
with Adi.CSS_Styles;           use Adi.CSS_Styles;
with Adi.SDL;                  use Adi.SDL;
with Adi.SDL.Events;
with Adi.SDL.TTF;
with Adi.Widget;               use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Button;
with Adi.Widget.Combo_Box;
with Adi.Widget.Context_Menu;
with Adi.Widget.Dialog;
with Adi.Widget.Html_View;
with Adi.Widget.Text_Editor;
with Adi.Widget_Styles;        use Adi.Widget_Styles;
with Adi.Window;               use Adi.Window;
with Test_Support;             use Test_Support;

--  A context menu, a combo box's dropdown and a dialog are open while
--  they are overlays of their window. Overlays the window drops by other
--  means (Clear_Overlays, Remove_Overlay) leave them closed, and they
--  open again. None is smaller than its padding, whatever the window's
--  size and its own maximum.
procedure Overlay_Reopen_Test is

   use type Adi.Widget.Box.Box_Handle;
   use type Adi.Widget.Button.Button_Handle;
   use type Adi.Widget.Combo_Box.Combo_Box_Handle;

   Win  : Window_Handle;
   Root : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;

   procedure Test_Context_Menu is
      package CM renames Adi.Widget.Context_Menu;
      Menu : CM.Menu_Handle := CM.Create_Handle;
   begin
      Section ("context menu");
      CM.Attach_Window (Menu, Win);
      CM.Add_Item (Menu, "Copy");

      CM.Show_At (Menu, 20.0, 20.0);
      Assert (CM.Is_Shown (Menu), "shown");
      Clear_Overlays (Win);
      Assert (not CM.Is_Shown (Menu), "closed once the overlays are cleared");
      CM.Show_At (Menu, 20.0, 20.0);
      Assert (CM.Is_Shown (Menu), "and shows again");

      --  Only the popup removed: hiding also takes away the layer that
      --  dismisses it, which would otherwise swallow every click
      Remove_Overlay (Win, Get_Overlay_Handle (Win, Overlay_Count (Win)));
      Assert (not CM.Is_Shown (Menu), "closed once its popup is removed");
      CM.Hide (Menu);
      Assert (Overlay_Count (Win) = 0, "hiding leaves no overlay behind");

      CM.Show_At (Menu, 20.0, 20.0);
      CM.Hide (Menu);
      Assert (not CM.Is_Shown (Menu) and then Overlay_Count (Win) = 0,
              "shown and hidden as usual");
      CM.Destroy (Menu);
   end Test_Context_Menu;

   procedure Test_Combo_Box is
      package CB renames Adi.Widget.Combo_Box;
      Combo : constant CB.Combo_Box_Handle := CB.Create_Handle;
   begin
      Section ("combo box");
      CB.Add_Item (Combo, "One");
      CB.Add_Item (Combo, "Two");
      Add_Child (+Root, +Combo);
      Render (Win);

      CB.Open_Dropdown (Combo);
      Assert (CB.Is_Open (Combo), "open");
      Clear_Overlays (Win);
      Assert (not CB.Is_Open (Combo), "closed once the overlays are cleared");
      CB.Open_Dropdown (Combo);
      Assert (CB.Is_Open (Combo), "and opens again");
      CB.Close_Dropdown (Combo);
      Assert (not CB.Is_Open (Combo) and then Overlay_Count (Win) = 0,
              "closed as usual");
   end Test_Combo_Box;

   procedure Test_Dialog is
      package DL renames Adi.Widget.Dialog;
      D : constant DL.Dialog_Handle := DL.Create_Handle;
   begin
      Section ("dialog");
      DL.Attach_Window (D, Win);
      DL.Add_Button (D, "OK");

      DL.Show (D);
      Assert (DL.Is_Shown (D), "shown");
      Clear_Overlays (Win);
      Assert (not DL.Is_Shown (D), "hidden once the overlays are cleared");
      DL.Show (D);
      Assert (DL.Is_Shown (D), "and shows again");
      DL.Hide (D);
      Assert (not DL.Is_Shown (D) and then Overlay_Count (Win) = 0,
              "hidden as usual");
   end Test_Dialog;

   --  Escape closes the open menu and nothing else, whatever has the focus.
   procedure Test_Escape_Closes_Menu is
      package CM renames Adi.Widget.Context_Menu;
      package DL renames Adi.Widget.Dialog;
      package HV renames Adi.Widget.Html_View;
      use type HV.Html_View_Handle;
      Menu : CM.Menu_Handle := CM.Create_Handle;
      View : constant HV.Html_View_Handle := HV.Create_Handle;
      D    : constant DL.Dialog_Handle := DL.Create_Handle;

      procedure Escape_Menu (Focus : Widget_Handle; Under : Natural; What : String) is
      begin
         Set_Focus (Win, Focus);
         CM.Show_At (Menu, 20.0, 20.0);
         Assert (CM.Is_Shown (Menu), "the menu is open, " & What);
         On_Key_Down (Win, Adi.SDL.Events.SDL_SCANCODE_ESCAPE, 0, 0, False);
         Assert (not CM.Is_Shown (Menu), "Escape closes the menu, " & What);
         Assert (Overlay_Count (Win) = Under, "and only the menu, " & What);
         Assert (Get_Focus_Handle (Win) = Focus, "the focus stays, " & What);
      end Escape_Menu;
   begin
      Section ("Escape closes a context menu");
      CM.Attach_Window (Menu, Win);
      CM.Add_Item (Menu, "Copy");
      HV.Set_HTML (View, "<p>words</p>");
      Add_Child (+Root, +View);
      Render (Win);

      HV.Select_All (View);
      Escape_Menu (+View, 0, "a view focused");
      Assert (HV.Selected_Text (View) = "words", "its selection stays");
      Escape_Menu (Null_Handle, 0, "nothing focused");

      DL.Attach_Window (D, Win);
      DL.Add_Button (D, "OK");
      DL.Show (D);
      Render (Win);
      Escape_Menu (Get_Focus_Handle (Win), Overlay_Count (Win), "over a dialog");
      Assert (DL.Is_Shown (D), "the dialog stays");
      On_Key_Down (Win, Adi.SDL.Events.SDL_SCANCODE_ESCAPE, 0, 0, False);
      Assert (not DL.Is_Shown (D), "until the next Escape");

      CM.Destroy (Menu);
      Remove_Child (+Root, +View);
   end Test_Escape_Closes_Menu;

   --  Closing a menu or a dropdown leaves the focus where it was, and one
   --  press of Escape closes one thing.
   procedure Test_Dismissal is
      package CM renames Adi.Widget.Context_Menu;
      package CB renames Adi.Widget.Combo_Box;
      package DL renames Adi.Widget.Dialog;
      Menu    : CM.Menu_Handle := CM.Create_Handle;
      Field   : constant CB.Combo_Box_Handle := CB.Create_Handle;
      Combo   : constant CB.Combo_Box_Handle := CB.Create_Handle;
      D       : constant DL.Dialog_Handle := DL.Create_Handle;
      Changes : Natural := 0;

      procedure Escape (Repeat : Boolean := False) is
      begin
         On_Key_Down (Win, Adi.SDL.Events.SDL_SCANCODE_ESCAPE, 0, 0, Repeat);
      end Escape;

      procedure Press (X, Y : Pixel_Type) is
      begin
         On_Mouse_Down (Win, X, Y, Left_Button);
         On_Mouse_Up (Win, X, Y, Left_Button);
      end Press;

      --  Presses the open popup's row Index.
      procedure Press_Row (Index : Positive) is
         G : constant Rectangle := Geometry_In_Window
           (Get_Child_Handle (Get_Overlay_Handle (Win, Overlay_Count (Win)), Index));
      begin
         Press (G.X + G.Width / 2.0, G.Y + G.Height / 2.0);
      end Press_Row;

      procedure Focus_Combo (Self : CM.Menu_Handle; Index : Positive; Text : String) is
         pragma Unreferenced (Self, Text);
      begin
         if Index = 2 then
            Set_Focus (Win, +Combo);
         end if;
      end Focus_Combo;

      procedure On_Change (Self : Widget_Handle; Index : Natural; Text : String) is
         pragma Unreferenced (Self, Index, Text);
      begin
         Changes := Changes + 1;
      end On_Change;

      procedure Focus_Field
        (Self : Widget_Handle; Index : Natural; Text : String) is
         pragma Unreferenced (Self, Index, Text);
      begin
         Set_Focus (Win, +Field);
      end Focus_Field;

      procedure Mouse_Down_On (H : Widget_Handle) is
         G : constant Rectangle := Geometry_In_Window (H);
      begin
         On_Mouse_Down (Win, G.X + 1.0, G.Y + 1.0, Left_Button);
      end Mouse_Down_On;
   begin
      Section ("closing a menu or a dropdown");
      CM.Attach_Window (Menu, Win);
      CM.Add_Item (Menu, "Copy");
      CM.Add_Item (Menu, "Go to the combo box");
      CM.Connect_Item_Selected (Menu, Focus_Combo'Unrestricted_Access);
      CB.Add_Item (Combo, "One");
      CB.Add_Item (Combo, "Two");
      CB.Connect_Selection_Changed (Combo, On_Change'Unrestricted_Access);
      Add_Child (+Root, +Field);
      Add_Child (+Root, +Combo);
      Render (Win);

      Set_Focus (Win, +Field);
      CM.Show_At (Menu, 20.0, 20.0);
      Press (310.0, 230.0);
      Assert (not CM.Is_Shown (Menu) and then Get_Focus_Handle (Win) = +Field,
              "a click elsewhere closes the menu and leaves the focus");
      CM.Show_At (Menu, 20.0, 20.0);
      Render (Win);
      Press_Row (1);
      Assert (not CM.Is_Shown (Menu) and then Get_Focus_Handle (Win) = +Field,
              "so does choosing an entry");
      CM.Show_At (Menu, 20.0, 20.0);
      Render (Win);
      Press_Row (2);
      Assert (Get_Focus_Handle (Win) = +Combo, "unless its callback moves the focus");

      CB.Open_Dropdown (Combo);
      Press (310.0, 230.0);
      Assert (not CB.Is_Open (Combo) and then Get_Focus_Handle (Win) = +Combo,
              "a click elsewhere closes the dropdown and leaves the focus");
      CB.Open_Dropdown (Combo);
      On_Key_Down (Win, Adi.SDL.Events.SDL_SCANCODE_DOWN, 0, 0, False);
      Escape;
      Assert (not CB.Is_Open (Combo) and then Overlay_Count (Win) = 0,
              "Escape closes the dropdown");
      Assert (Get_Focus_Handle (Win) = +Combo, "and leaves the focus");
      Assert (CB.Get_Selected_Index (Combo) = 1 and then Changes = 0, "and the value");
      CB.Open_Dropdown (Combo);
      Render (Win);
      Press_Row (2);
      Assert (CB.Get_Selected_Index (Combo) = 2 and then Get_Focus_Handle (Win) = +Combo,
              "choosing a row leaves the focus");

      DL.Attach_Window (D, Win);
      DL.Add_Button (D, "OK");
      DL.Show (D);
      CM.Show_At (Menu, 20.0, 20.0);
      Escape;
      Escape (Repeat => True);
      Assert (not CM.Is_Shown (Menu) and then DL.Is_Shown (D),
              "Escape held closes the menu and not the dialog under it");
      Escape;
      Assert (not DL.Is_Shown (D), "pressed again, the dialog");
      CB.Open_Dropdown (Combo);
      CM.Show_At (Menu, 20.0, 20.0);
      Escape (Repeat => True);
      Assert (CM.Is_Shown (Menu), "nor does a held Escape close a menu");
      Escape;
      Escape (Repeat => True);
      Assert (not CM.Is_Shown (Menu) and then CB.Is_Open (Combo), "or a dropdown");
      Escape;

      DL.Set_Message (D, "Sure?");
      Set_Focus (Win, +Field);
      DL.Show (D);
      Render (Win);
      Mouse_Down_On (+DL.Get_Button_Handle (D, 1));
      Assert (Get_Focus_Handle (Win) = +DL.Get_Button_Handle (D, 1),
              "a dialog's button takes the focus from the field behind it");
      Mouse_Down_On (Get_Child_Handle (DL.To_Widget_Handle (D), 1));
      Assert (Get_Focus_Handle (Win) = Null_Handle,
              "and a press beside it takes the focus away");
      DL.Hide (D);
      DL.Set_Default_Button (D, 1);
      DL.Set_Dismiss_On_Backdrop (D);
      DL.Connect_Result (D, Focus_Field'Unrestricted_Access);
      DL.Show (D);
      Render (Win);
      Press (2.0, 2.0);
      Assert (not DL.Is_Shown (D) and then Get_Focus_Handle (Win) = +Field,
              "a press on the backdrop leaves the focus its callback sets");
      CM.Destroy (Menu);
   end Test_Dismissal;

   procedure Test_Padding_Holds is
      package CM renames Adi.Widget.Context_Menu;
      package CB renames Adi.Widget.Combo_Box;
      package DL renames Adi.Widget.Dialog;

      function Padded (By : Float) return Style_Rules is
        (Padding    => Set (CSS_Box (Px (By))),
         Max_Width  => Set (Size (Px (10.0))),
         Max_Height => Set (Size (Px (10.0))), others => <>);
      function Parts (By : Float) return Part_Style_Array is
        ([Main_Part => (Style => From (Padded (By)).Build, Enabled => True),
          others => <>]);

      procedure Check (Got, Expected : Rectangle; Message : String) is
      begin
         Assert (Got = Expected, Message & " (got" & Got'Image & ")");
      end Check;

      Menu  : CM.Menu_Handle := CM.Create_Handle;
      Combo : constant CB.Combo_Box_Handle := CB.Create_Handle;
      D     : constant DL.Dialog_Handle := DL.Create_Handle;
   begin
      Section ("padding larger than the room");
      CM.Attach_Window (Menu, Win);
      CM.Add_Item (Menu, "Copy");
      CM.Set_Menu_Part_Styles (Menu, Parts (200.0));
      CM.Show_At (Menu, 20.0, 20.0);
      Check (Get_Geometry (Get_Overlay_Handle (Win, Overlay_Count (Win))),
             (0.0, 0.0, 400.0, 400.0), "context menu");
      CM.Destroy (Menu);

      --  At the window's right edge, which its wider popup keeps clear of
      Set_Part_Style
        (+Combo, Main_Part,
         From ((Position => Set (Absolute),
                Left     => Set_Left (Inset (Px (290.0))),
                Top      => Set_Top (Inset (Px (0.0))),
                Width    => Set (Size (Px (30.0))),
                Height   => Set (Size (Px (20.0))), others => <>)).Build);
      CB.Set_Dropdown_Part_Styles (Combo, Parts (100.0));
      CB.Add_Item (Combo, "One");
      Add_Child (+Root, +Combo);
      Render (Win);
      CB.Open_Dropdown (Combo);
      Check (Get_Geometry (Get_Overlay_Handle (Win, Overlay_Count (Win))),
             (120.0, 24.0, 200.0, 200.0), "combo box dropdown");
      CB.Close_Dropdown (Combo);

      DL.Attach_Window (D, Win);
      DL.Set_Panel_Style (D, Parts (200.0));
      DL.Show (D);
      Render (Win);
      Check (Get_Geometry (+DL.Get_Content_Panel_Handle (D)),
             (-40.0, -80.0, 400.0, 400.0), "dialog panel");
      DL.Hide (D);
   end Test_Padding_Holds;

   --  The keys in an open dropdown. More rows than it shows.
   procedure Test_Dropdown_Keys is
      package CB renames Adi.Widget.Combo_Box;
      use Adi.SDL.Events;
      Combo   : constant CB.Combo_Box_Handle := CB.Create_Handle;
      Changes : Natural := 0;

      procedure Key (Scancode : SDL_Scancode; Repeat : Boolean := False) is
      begin
         On_Key_Down (Win, Scancode, 0, 0, Repeat);
         Render (Win);
      end Key;

      procedure On_Change (Self : Widget_Handle; Index : Natural; Text : String) is
         pragma Unreferenced (Self, Index, Text);
      begin
         Changes := Changes + 1;
      end On_Change;

      --  The row the open dropdown highlights, 0 for none
      function Highlighted return Natural is
         Popup : constant Widget_Handle := Get_Overlay_Handle (Win, Overlay_Count (Win));
      begin
         for I in 1 .. CB.Option_Count (Combo) loop
            if Has_State (Get_Child_Handle (Popup, I), State_Selected) then
               return I;
            end if;
         end loop;
         return 0;
      end Highlighted;

      procedure Check_Row (Row : Positive; Message : String) is
         Popup : constant Widget_Handle := Get_Overlay_Handle (Win, Overlay_Count (Win));
         V     : constant Rectangle := Geometry_In_Window (Popup);
         R     : constant Rectangle := Geometry_In_Window (Get_Child_Handle (Popup, Row));
      begin
         Assert (Highlighted = Row, Message & " (row" & Highlighted'Image & ")");
         Assert (R.Y >= V.Y - 0.5 and then R.Y + R.Height <= V.Y + V.Height + 0.5,
                 "and in view (at" & R.Y'Image & ", dropdown" & V.Y'Image
                 & " +" & V.Height'Image & ")");
      end Check_Row;

      Row : Natural;
   begin
      Section ("keys in an open dropdown");
      for I in 1 .. 40 loop
         CB.Add_Item (Combo, "Row" & I'Image);
      end loop;
      CB.Set_Dropdown_Part_Styles
        (Combo,
         [Main_Part => (Style => Style_Of .Overflow_Y (Overflow_Auto) .Build,
                        Enabled => True),
          others => <>]);
      CB.Set_Selected_Index (Combo, 20);
      CB.Connect_Selection_Changed (Combo, On_Change'Unrestricted_Access);
      Add_Child (+Root, +Combo);
      Render (Win);
      Set_Focus (Win, +Combo);

      Key (SDL_SCANCODE_RETURN);
      Check_Row (20, "it opens at the selected row");
      Key (SDL_SCANCODE_RETURN, Repeat => True);
      Assert (CB.Is_Open (Combo), "Return held leaves it open");
      Key (SDL_SCANCODE_DOWN);
      Check_Row (21, "Down goes a row down");
      Key (SDL_SCANCODE_UP);
      Key (SDL_SCANCODE_UP);
      Check_Row (19, "Up a row up");
      Key (SDL_SCANCODE_PAGEDOWN);
      Row := Highlighted;
      Assert (Row in 21 .. 39, "Page Down goes further (row" & Row'Image & ")");
      Check_Row (Row, "to a row");
      Key (SDL_SCANCODE_PAGEUP);
      Check_Row (19, "Page Up back");
      Key (SDL_SCANCODE_HOME);
      Check_Row (1, "Home to the first");
      Key (SDL_SCANCODE_DOWN);
      Check_Row (2, "from there Down scrolls no further than its row");
      Key (SDL_SCANCODE_END);
      Check_Row (40, "End to the last");
      Assert (CB.Get_Selected_Index (Combo) = 20 and then Changes = 0,
              "the value stays meanwhile");

      Key (SDL_SCANCODE_RETURN);
      Assert (CB.Get_Selected_Index (Combo) = 40 and then Changes = 1,
              "Return chooses the row");
      Assert (not CB.Is_Open (Combo) and then Overlay_Count (Win) = 0
              and then Get_Focus_Handle (Win) = +Combo,
              "closes the dropdown and leaves the focus");
      Key (SDL_SCANCODE_RETURN, Repeat => True);
      Assert (not CB.Is_Open (Combo), "held, it does not open it again");

      Key (SDL_SCANCODE_DOWN);
      Key (SDL_SCANCODE_UP);
      Key (SDL_SCANCODE_KP_ENTER);
      Assert (CB.Get_Selected_Index (Combo) = 39 and then Changes = 2
              and then not CB.Is_Open (Combo),
              "keypad Enter chooses too");
      Key (SDL_SCANCODE_RETURN);
      Key (SDL_SCANCODE_HOME);
      Key (SDL_SCANCODE_ESCAPE);
      Key (SDL_SCANCODE_RETURN);
      Check_Row (39, "after Escape it opens at the value again");
      Key (SDL_SCANCODE_RETURN);
      Assert (Changes = 2 and then not CB.Is_Open (Combo),
              "the selected row chosen again: closed, no change");

      CB.Set_Selected_Index (Combo, 0);
      Changes := 0;
      Key (SDL_SCANCODE_RETURN);
      Key (SDL_SCANCODE_RETURN);
      Assert (Highlighted = 0 and then CB.Is_Open (Combo)
              and then CB.Get_Selected_Index (Combo) = 0 and then Changes = 0,
              "no row highlighted: Return chooses none");
      Key (SDL_SCANCODE_UP);
      Key (SDL_SCANCODE_ESCAPE);
      Key (SDL_SCANCODE_RETURN);
      Assert (Highlighted = 0, "nor does the next opening keep a row Escape left");
      Key (SDL_SCANCODE_DOWN);
      Assert (Highlighted = 1, "and Down starts at the first row");
      CB.Close_Dropdown (Combo);
   end Test_Dropdown_Keys;

   --  The keys in an open menu, over a focused editor.
   procedure Test_Menu_Keys is
      package CM renames Adi.Widget.Context_Menu;
      package TE renames Adi.Widget.Text_Editor;
      use Adi.SDL.Events;
      Menu   : CM.Menu_Handle := CM.Create_Handle;
      Editor : constant Widget_Handle := TE."+" (TE.Create_Handle ("text"));
      Chosen : Natural := 0;
      Times  : Natural := 0;

      procedure Key (Scancode : SDL_Scancode; Repeat : Boolean := False) is
      begin
         On_Key_Down (Win, Scancode, 0, 0, Repeat);
         Render (Win);
      end Key;

      procedure Show is
      begin
         CM.Show_At (Menu, 20.0, 20.0);
         Render (Win);
      end Show;

      procedure On_Choice (Self : CM.Menu_Handle; Index : Positive; Text : String) is
         pragma Unreferenced (Self, Text);
      begin
         Chosen := Index;
         Times := Times + 1;
      end On_Choice;

      function Entry_At (Index : Positive) return Widget_Handle is
        (Get_Child_Handle (Get_Overlay_Handle (Win, Overlay_Count (Win)), Index));

      --  Exactly the entry Index is hovered, or none for 0
      procedure Check (Index : Natural; Message : String) is
      begin
         Assert ((for all I in 1 .. 5 =>
                    Has_State (Entry_At (I), State_Hovered) = (I = Index)),
                 Message & " (expected" & Index'Image & ", hovered"
                 & [for I in 1 .. 5 =>
                      (if Has_State (Entry_At (I), State_Hovered)
                       then Character'Val (48 + I) else '-')] & ")");
      end Check;

      procedure Point_At (Index : Positive; Offset : Pixel_Type := 0.0) is
         G : constant Rectangle := Geometry_In_Window (Entry_At (Index));
      begin
         On_Mouse_Move (Win, G.X + 5.0 + Offset, G.Y + G.Height / 2.0);
      end Point_At;
   begin
      Section ("keys in an open menu");
      CM.Attach_Window (Menu, Win);
      for I in 1 .. 5 loop
         CM.Add_Item (Menu, "Entry" & I'Image);
         CM.Set_Item_Disabled (Menu, I, I mod 2 = 1);
      end loop;
      CM.Connect_Item_Selected (Menu, On_Choice'Unrestricted_Access);
      Add_Child (+Root, Editor);
      Render (Win);
      Set_Focus (Win, Editor);

      Show;
      Check (0, "it opens with none highlighted");
      Key (SDL_SCANCODE_RETURN);
      Assert (CM.Is_Shown (Menu) and then Times = 0, "and Return chooses none");
      Key (SDL_SCANCODE_DOWN);
      Check (2, "Down goes to the first enabled entry");
      Key (SDL_SCANCODE_DOWN);
      Check (4, "and past a disabled one");
      Key (SDL_SCANCODE_DOWN);
      Check (4, "and stays at the last");
      Key (SDL_SCANCODE_UP);
      Check (2, "Up comes back");
      Key (SDL_SCANCODE_END);
      Check (4, "End");
      Key (SDL_SCANCODE_HOME);
      Check (2, "Home");

      Point_At (4);
      Check (4, "the pointer takes the highlight");
      Key (SDL_SCANCODE_UP);
      Check (2, "the keys go on from there");
      Point_At (4, Offset => 1.0);
      Check (4, "and the pointer takes it back within the same entry");
      Point_At (3);
      Key (SDL_SCANCODE_RETURN);
      Assert (CM.Is_Shown (Menu) and then Times = 0,
              "Return on a disabled entry chooses none, as a click");
      Key (SDL_SCANCODE_DOWN);
      Check (4, "Down goes on from it");
      Point_At (5);
      Key (SDL_SCANCODE_DOWN);
      Check (5, "from a disabled last entry Down goes nowhere");
      Point_At (1);
      Key (SDL_SCANCODE_UP);
      Check (1, "nor Up from a disabled first one");
      Point_At (3);
      declare
         G : constant Rectangle := Geometry_In_Window (Entry_At (3));
      begin
         On_Mouse_Down (Win, G.X + 5.0, G.Y + G.Height / 2.0, Left_Button);
      end;
      Point_At (4, Offset => 280.0);
      Check (0, "beside the menu none is highlighted, the button held");
      Point_At (2);
      On_Mouse_Up (Win, 310.0, 230.0, Left_Button);

      Key (SDL_SCANCODE_RETURN);
      Assert (Chosen = 2 and then Times = 1 and then not CM.Is_Shown (Menu)
              and then Get_Focus_Handle (Win) = Editor,
              "Return chooses the entry, closes, and leaves the focus");
      Key (SDL_SCANCODE_RETURN, Repeat => True);
      Assert (Times = 1 and then TE.Get_Text (TE.Try_As_Text_Editor (Editor)) = "text",
              "held, it does nothing more, nor to the editor behind");

      Show;
      Check (0, "opened again, none is highlighted");
      Key (SDL_SCANCODE_UP);
      Check (4, "Up starts at the last entry");
      Key (SDL_SCANCODE_KP_ENTER);
      Assert (Chosen = 4 and then Times = 2, "keypad Enter chooses too");
      CM.Destroy (Menu);
   end Test_Menu_Keys;

   --  Backspace held while its window changes under it.
   procedure Test_Held_Key is
      package TE renames Adi.Widget.Text_Editor;
      First   : constant TE.Text_Editor_Handle := TE.Create_Handle ("first");
      Second  : constant TE.Text_Editor_Handle := TE.Create_Handle ("second");
      Overlay : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      W2      : Window_Handle := Create_Window_Handle ("Held", (320.0, 240.0));

      procedure Backspace (Repeat : Boolean) is
      begin
         On_Key_Down (W2, Adi.SDL.Events.SDL_SCANCODE_BACKSPACE, 0, 0, Repeat);
      end Backspace;

      procedure Close_Overlay
        (Scancode : Adi.SDL.Events.SDL_Scancode;
         Keycode  : Adi.SDL.Events.SDL_Keycode;
         Key_Mod  : Adi.SDL.Events.SDL_Keymod;
         Repeat   : Boolean;
         Handled  : in out Boolean)
      is
         pragma Unreferenced (Scancode, Keycode, Key_Mod);
      begin
         if not Repeat and then Overlay_Count (W2) > 0 then
            Remove_Overlay (W2, Overlay);
            Handled := True;
         end if;
      end Close_Overlay;

      Hook : Key_Down_Signals.Connection_Id;
   begin
      Section ("a key held on");
      Set_Root (W2, TE."+" (First));
      Set_Focus (W2, TE."+" (First));
      Backspace (Repeat => False);
      Set_Root (W2, TE."+" (Second));
      Set_Focus (W2, TE."+" (Second));
      Backspace (Repeat => True);
      Assert (TE.Get_Text (Second) = "secon", "goes on in a new root");

      Add_Overlay (W2, Overlay);
      Hook := Connect_Key_Down (W2, Close_Overlay'Unrestricted_Access);
      Backspace (Repeat => False);
      Backspace (Repeat => True);
      Assert (Overlay_Count (W2) = 0 and then TE.Get_Text (Second) = "secon",
              "stops with an overlay the application's hook closed");
      Disconnect_Key_Down (W2, Hook);

      Add_Overlay (W2, Overlay);
      Backspace (Repeat => False);
      Set_Visible (Overlay, False);
      Backspace (Repeat => True);
      Assert (TE.Get_Text (Second) = "secon", "and with one hidden");
      Destroy (W2);
   end Test_Held_Key;

begin
   Start_Suite ("Overlay Reopen Test");

   Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
   if not Boolean (SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;

   Win := Create_Window_Handle ("Overlays", (320.0, 240.0));
   Set_Root (Win, +Root);
   Render (Win);

   Test_Context_Menu;
   Test_Combo_Box;
   Test_Dialog;
   Test_Padding_Holds;
   Test_Escape_Closes_Menu;
   Test_Dismissal;
   Test_Dropdown_Keys;
   Test_Menu_Keys;
   Test_Held_Key;

   Destroy (Win);
   Finish;
end Overlay_Reopen_Test;
