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
with Adi.Widget.Combo_Box;
with Adi.Widget.Context_Menu;
with Adi.Widget.Dialog;
with Adi.Widget.Html_View;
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

   Destroy (Win);
   Finish;
end Overlay_Reopen_Test;
