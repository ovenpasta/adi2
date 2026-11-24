pragma Ada_2022;

with Ada.Characters.Latin_1;
with Ada.Environment_Variables;
with Ada.Exceptions;          use Ada.Exceptions;
with Ada.Text_IO;             use Ada.Text_IO;
with Interfaces.C;            use Interfaces.C;
with Adi.Core;                use Adi.Core;
with Adi.CSS_Source;
with Adi.CSS_Styles;          use Adi.CSS_Styles;
with Adi.SDL;                 use Adi.SDL;
with Adi.SDL.Events;          use Adi.SDL.Events;
with Adi.SDL.TTF;
with Adi.SDL.Video;
with Adi.Widget;              use Adi.Widget;
with Adi.Widget.Button;
with Adi.Widget.Box;
with Adi.Widget.Combo_Box;
with Adi.Widget.Dialog;
with Adi.Widget.Label;
with Adi.Widget.Stack;
with Adi.Widget.Text_Editor;
with Adi.Widget_Styles;       use Adi.Widget_Styles;
with Adi.Window;
with Test_Mouse_Probe;
with Test_Support;            use Test_Support;
with Adi.OS;

procedure Window_Resize_Safety_Test is

   use type Adi.Widget.Box.Box_Handle;
   use type Adi.Widget.Combo_Box.Combo_Box_Handle;
   use type Adi.Widget.Label.Label_Handle;
   use type Adi.Widget.Button.Button_Handle;
   use type Adi.Widget.Dialog.Dialog_Handle;
   use type Adi.Widget.Text_Editor.Text_Editor_Handle;

   procedure Write_Text_File (Path : String; Content : String) is
      F : File_Type;
   begin
      Create (F, Out_File, Path);
      Put (F, Content);
      Close (F);
   end Write_Text_File;

   procedure Ensure_SDL_Initialized (Ready : out Boolean) is
      Ok : Adi.SDL.C_bool;
      Ttf_Ok : Adi.SDL.C_bool;
   begin
      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Ok := SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS);
      Ready := Boolean (Ok);
      Assert (Ready, "SDL_Init(video|events) should succeed");
      if Ready then
         Ttf_Ok := Adi.SDL.TTF.TTF_Init;
         Ready := Boolean (Ttf_Ok);
         Assert (Ready, "TTF_Init should succeed");
      end if;
   end Ensure_SDL_Initialized;

   procedure Test_Zero_Height_Render_Does_Not_Raise is
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Ready : Boolean := False;
      Main_Rules : constant Style_Rules :=
        (Background_Color => Set_Bg (RGB (40, 140, 90)),
         Border_Radius    => Set (Radius (Px (18.0))),
         Border_Width     => Set (Border_Width (Px (3.0))),
         Border_Color     => Set (Border_Color (RGB (20, 90, 60))),
         others           => <>);
   begin
      Put_Line ("Test: zero-height window render with rounded corners is safe");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Main_Rules).Build);

      W := Adi.Window.Create_Window_Handle ("Window Resize Safety", (320.0, 240.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);

      Adi.Window.Render (W);

      --  Zero-height geometry must not trigger range checks in rounded rendering paths.
      Adi.Window.Handle_Resize (W, (Width => 320.0, Height => 0.0));
      Adi.Window.Render (W);

      --  Fully degenerate geometry.
      Adi.Window.Handle_Resize (W, (Width => 0.0, Height => 0.0));
      Adi.Window.Render (W);

      Adi.Window.Handle_Resize (W, (Width => 320.0, Height => 1.0));
      Adi.Window.Render (W);

      Assert (True, "Render path survives zero-height resize without exception");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Zero_Height_Render_Does_Not_Raise;

   procedure Test_Text_Editor_Page_Navigation_Zero_Viewport_Does_Not_Raise is
      Ready : Boolean := False;
      Editor : constant Adi.Widget.Text_Editor.Text_Editor_Handle :=
        Adi.Widget.Text_Editor.Create_Handle
          ("line 1" & Ada.Characters.Latin_1.LF
           & "line 2" & Ada.Characters.Latin_1.LF
           & "line 3");
   begin
      Put_Line ("Test: text editor page navigation is safe at zero/near-zero viewport");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      --  Establish line-skip metrics first, then force tiny/zero viewport.
      Set_Geometry
        (+Editor, (X => 0.0, Y => 0.0, Width => 280.0, Height => 120.0));
      Layout_Tree (+Editor);

      Set_Geometry
        (+Editor, (X => 0.0, Y => 0.0, Width => 280.0, Height => 0.0));
      Layout_Tree (+Editor);
      On_Key_Down
        (+Editor, SDL_SCANCODE_PAGEUP, SDL_Keymod (0), False);
      On_Key_Down
        (+Editor,
         SDL_SCANCODE_PAGEDOWN,
         SDL_Keymod (0),
         False);

      Set_Geometry
        (+Editor, (X => 0.0, Y => 0.0, Width => 280.0, Height => 1.0));
      Layout_Tree (+Editor);
      On_Key_Down
        (+Editor, SDL_SCANCODE_PAGEUP, SDL_Keymod (0), False);
      On_Key_Down
        (+Editor,
         SDL_SCANCODE_PAGEDOWN,
         SDL_Keymod (0),
         False);

      Assert (True, "PageUp/PageDown do not raise for zero/near-zero viewport");
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Text_Editor_Page_Navigation_Zero_Viewport_Does_Not_Raise;

   procedure Test_Window_Min_Width_Updates_On_Live_Font_Reload is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Lbl : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Minimum width live reload probe");
      Source : Adi.CSS_Source.Style_Source;
      OK : Boolean := False;
      Reloaded : Boolean := False;
      Tick_OK : Boolean := False;
      Min_W_1 : aliased int := 0;
      Min_H_1 : aliased int := 0;
      Min_W_2 : aliased int := 0;
      Min_H_2 : aliased int := 0;
      Min_W_3 : aliased int := 0;
      Min_H_3 : aliased int := 0;
      Got_Min : Adi.SDL.C_bool;
      Css_Path : constant String := Adi.OS.Temp_Path ("adi_window_min_font_reload.css");
      Css_V1 : constant String := ".probe { font-size: 12px; }" & ASCII.LF;
      Css_V2 : constant String := ".probe { font-size: 30px; }" & ASCII.LF;
      Css_V3 : constant String := ".probe { font-size: 10px; }" & ASCII.LF;
   begin
      Put_Line ("Test: window minimum width updates after live font-size reload");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Add_Child (+Root, +Lbl);

      Write_Text_File (Css_Path, Css_V1);
      Adi.CSS_Source.Add_Dynamic_File (Source, Css_Path, OK);
      Assert (OK, "Add_Dynamic_File should succeed");
      Adi.CSS_Source.Set_Mode (Source, Adi.CSS_Source.Dynamic_Mode, OK);
      Assert (OK, "Set_Mode dynamic should succeed");
      Adi.CSS_Source.Bind_Class (Source, "probe", +Lbl);

      W := Adi.Window.Create_Window_Handle ("Window Min Reload", (420.0, 180.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, True);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_1'Access, Min_H_1'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (baseline)");

      delay 1.1;
      Write_Text_File (Css_Path, Css_V2);
      Adi.CSS_Source.Tick (Source, Reloaded, Tick_OK);
      Assert (Tick_OK, "Tick should succeed after css update");
      Assert (Reloaded, "Tick should report reload after css update");
      Adi.Window.Render (W);

      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_2'Access, Min_H_2'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (reloaded)");
      Assert (Min_W_2 > 0, "Window minimum width should stay positive after reload");

      delay 1.1;
      Write_Text_File (Css_Path, Css_V3);
      Adi.CSS_Source.Tick (Source, Reloaded, Tick_OK);
      Assert (Tick_OK, "Tick should succeed after css downsize update");
      Assert (Reloaded, "Tick should report reload after css downsize update");
      Adi.Window.Render (W);

      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_3'Access, Min_H_3'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (downsized)");
      Assert (Min_W_3 > 0, "Window minimum width should stay positive after downsize");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Window_Min_Width_Updates_On_Live_Font_Reload;

   --  An explicit minimum on the root is a floor the window must honour
   --  on both axes, even when the content would happily be smaller:
   --  measuring alone would report less on either.
   procedure Test_Root_Min_Width_Is_Honoured is
      Ready : Boolean;
      W     : Adi.Window.Window_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Min_Width      => Set (Size (Px (640.0))),
         Min_Height     => Set (Size (Px (500.0))),
         others         => <>);
      Min_W, Min_H : aliased int := 0;
      Got_Min : Adi.SDL.C_bool;
   begin
      Put_Line ("Test: explicit root minimums reach the window");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);

      W := Adi.Window.Create_Window_Handle ("Min Width Probe", (900.0, 420.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, True);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W'Access, Min_H'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed");
      Put_Line ("    window minimum =" & Min_W'Image & " x" & Min_H'Image);
      Assert (Min_W >= 640,
              "an explicit root min-width is the window's minimum, even "
              & "though its content would fit in less");
      Assert (Min_H >= 500,
              "an explicit root min-height is the window's minimum too");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Root_Min_Width_Is_Honoured;

   procedure Test_Wrap_Label_Min_Width_Does_Not_Ratchet_With_Window_Width is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Title : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Red Page");
      Lbl : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle
          ("This wrapping probe text should not force window min width to "
           & "track the current window width after resizing.");
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Gap            => Set (Gap (Px (8.0))),
         Padding        => Set (CSS_Box (Px (30.0), Px (30.0), Px (30.0), Px (30.0))),
         others         => <>);
      Title_Main_Rules : constant Style_Rules :=
        (Display     => Set (Inline_Flex),
         Flex_Shrink => Set (0.0),
         others      => <>);
      Title_Label_Rules : constant Style_Rules :=
        (Font_Size   => Set_Font (Px (24.0)),
         Font_Weight => Set (Weight_Bold),
         others      => <>);
      Label_Main_Rules : constant Style_Rules :=
        (Display => Set (Inline_Flex),
         others  => <>);
      Label_Rules : constant Style_Rules :=
        (Font_Size => Set_Font (Px (111.0)),
         others    => <>);
      Min_W_1 : aliased int := 0;
      Min_H_1 : aliased int := 0;
      Min_W_2 : aliased int := 0;
      Min_H_2 : aliased int := 0;
      Cur_W : aliased int := 0;
      Cur_H : aliased int := 0;
      Got_Min : Adi.SDL.C_bool;
      Got_Size : Adi.SDL.C_bool;
   begin
      Put_Line ("Test: wrapped label min width does not ratchet with window width");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Title, Main_Part, From (Title_Main_Rules).Build);
      Set_Part_Style (+Title, Label_Part, From (Title_Label_Rules).Build);
      Set_Part_Style (+Lbl, Main_Part, From (Label_Main_Rules).Build);
      Set_Part_Style (+Lbl, Label_Part, From (Label_Rules).Build);
      Add_Child (+Root, +Title);
      Add_Child (+Root, +Lbl);

      W := Adi.Window.Create_Window_Handle ("Wrap Ratchet Probe", (900.0, 420.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, True);
      Adi.Window.Set_Root (W, +Root);

      Adi.Window.Render (W);

      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_1'Access, Min_H_1'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (initial)");
      Got_Size := Adi.SDL.Video.SDL_GetWindowSize
        (Adi.Window.Get_SDL_Window (W), Cur_W'Access, Cur_H'Access);
      Assert (Boolean (Got_Size), "SDL_GetWindowSize should succeed (initial)");
      Assert
        (Min_W_1 <= Cur_W - 50,
         "Wrapped text should not lock startup min width to current window width");

      --  Simulate widening. First render is resize-triggered (min update skipped).
      Adi.Window.Handle_Resize (W, (Width => 1300.0, Height => 420.0));
      Adi.Window.Render (W);

      --  Simulate a normal post-resize dirty frame (hover/state update, etc.).
      --  This is where min-size reapplication can ratchet if width-dependent.
      Mark_Dirty (+Root);
      Adi.Window.Render (W);

      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_2'Access, Min_H_2'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (after widen)");
      Assert
        (Min_W_2 <= Min_W_1 + 2,
         "Wrapped text min width should not ratchet upward with current window width");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Wrap_Label_Min_Width_Does_Not_Ratchet_With_Window_Width;

   procedure Test_Hidden_Page_Activation_Does_Not_Lock_Window_Min_Width is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Page : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Lbl : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle
          ("a a a a a a a a a a a a a a a a a a a a a a a a a a a a a a "
           & "a a a a a a a a a a a a a a a a a a a a a a a a a a a a a a");
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Padding        => Set (CSS_Box (Px (20.0), Px (20.0), Px (20.0), Px (20.0))),
         others         => <>);
      Page_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Gap            => Set (Gap (Px (8.0))),
         others         => <>);
      Label_Main_Rules : constant Style_Rules :=
        (Display => Set (Inline_Flex),
         others  => <>);
      Label_Rules : constant Style_Rules :=
        (Font_Size => Set_Font (Px (111.0)),
         others    => <>);
      Min_W_Before : aliased int := 0;
      Min_H_Before : aliased int := 0;
      Min_W_After  : aliased int := 0;
      Min_H_After  : aliased int := 0;
      Cur_W        : aliased int := 0;
      Cur_H        : aliased int := 0;
      Got_Min      : Adi.SDL.C_bool;
      Got_Size     : Adi.SDL.C_bool;
   begin
      Put_Line ("Test: hidden page activation should not lock window min width");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Page, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+Lbl, Main_Part, From (Label_Main_Rules).Build);
      Set_Part_Style (+Lbl, Label_Part, From (Label_Rules).Build);

      Add_Child (+Page, +Lbl);
      Add_Child (+Root, +Page);
      Set_Flag (+Page, Visible, False);

      W := Adi.Window.Create_Window_Handle ("Hidden Activation Probe", (900.0, 420.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, True);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_Before'Access, Min_H_Before'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (before show)");

      Set_Flag (+Page, Visible, True);
      Mark_Dirty (+Root);
      Adi.Window.Render (W);

      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_After'Access, Min_H_After'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (after show)");

      Got_Size := Adi.SDL.Video.SDL_GetWindowSize
        (Adi.Window.Get_SDL_Window (W), Cur_W'Access, Cur_H'Access);
      Assert (Boolean (Got_Size), "SDL_GetWindowSize should succeed (after show)");
      Assert
        (Min_W_After <= Cur_W - 50,
         "Showing hidden wrapped content should not lock min width to current width");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Hidden_Page_Activation_Does_Not_Lock_Window_Min_Width;

   --  A compositor can resize a window below the minimum it was given.
   --  The root then keeps its minimum layout and is clipped, and the
   --  window is left at the size the compositor chose.
   procedure Test_Root_Kept_At_Minimum_Below_Window_Minimum is
      Ready : Boolean;
      W     : Adi.Window.Window_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Min_Width      => Set (Size (Px (300.0))),
         Min_Height     => Set (Size (Px (200.0))),
         others         => <>);
      Min_W, Min_H : aliased int := 0;
      Cur_W, Cur_H : aliased int := 0;
      Unused : Adi.SDL.C_bool;
      G      : Rectangle;
   begin
      Put_Line ("Test: root keeps its minimum in a window below it");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);

      W := Adi.Window.Create_Window_Handle ("Below Minimum Probe", (600.0, 400.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, True);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Assert (Boolean (Adi.SDL.Video.SDL_GetWindowMinimumSize
                (Adi.Window.Get_SDL_Window (W), Min_W'Access, Min_H'Access)),
              "SDL_GetWindowMinimumSize should succeed");
      Assert (Min_W = 300 and then Min_H = 200,
              "the window minimum is the root's minimum");

      --  What a compositor ignoring the minimum leaves the window at
      Unused := Adi.SDL.Video.SDL_SetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), 1, 1);
      Unused := Adi.SDL.Video.SDL_SetWindowSize
        (Adi.Window.Get_SDL_Window (W), 120, 60);
      Unused := Adi.SDL.Video.SDL_SyncWindow (Adi.Window.Get_SDL_Window (W));
      Adi.Window.Handle_Resize (W, (Width => 120.0, Height => 60.0));
      Adi.Window.Render (W);
      Mark_Dirty (+Root);
      Adi.Window.Render (W);

      G := Get_Geometry (+Root);
      Put_Line ("    root =" & G.Width'Image & " x" & G.Height'Image);
      Assert (G.Width = 300.0 and then G.Height = 200.0,
              "the root is laid out at its minimum, not at the window's size");

      Assert (Boolean (Adi.SDL.Video.SDL_GetWindowSize
                (Adi.Window.Get_SDL_Window (W), Cur_W'Access, Cur_H'Access)),
              "SDL_GetWindowSize should succeed");
      Put_Line ("    window =" & Cur_W'Image & " x" & Cur_H'Image);
      Assert (Cur_W = 120 and then Cur_H = 60,
              "a relayout does not resize the window back to the minimum");

      --  Widening past the minimum gives the root the window's width
      Adi.Window.Handle_Resize (W, (Width => 500.0, Height => 60.0));
      Adi.Window.Render (W);
      G := Get_Geometry (+Root);
      Assert (G.Width = 500.0 and then G.Height = 200.0,
              "each axis follows the window above its minimum");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Root_Kept_At_Minimum_Below_Window_Minimum;

   --  Without enforcement the root follows the window down
   procedure Test_Root_Follows_Window_Without_Enforcement is
      Ready : Boolean;
      W     : Adi.Window.Window_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Min_Width      => Set (Size (Px (300.0))),
         Min_Height     => Set (Size (Px (200.0))),
         others         => <>);
      G : Rectangle;
   begin
      Put_Line ("Test: without enforcement the root follows the window");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);

      W := Adi.Window.Create_Window_Handle ("No Minimum Probe", (600.0, 400.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Handle_Resize (W, (Width => 120.0, Height => 60.0));
      Adi.Window.Render (W);

      G := Get_Geometry (+Root);
      Assert (G.Width = 120.0 and then G.Height = 60.0,
              "the root takes the window's size");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Root_Follows_Window_Without_Enforcement;

   --  Wrapped text needs more height at narrower widths; the window's
   --  minimum stays the same, so it cannot change during a drag
   procedure Test_Min_Height_Does_Not_Follow_Width is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Lbl : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle
          ("This text is long enough to wrap onto several lines once the "
           & "window is narrow, and onto one when it is wide.");
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Padding        => Set (CSS_Box (Px (20.0), Px (20.0), Px (20.0), Px (20.0))),
         others         => <>);
      Label_Rules : constant Style_Rules :=
        (Font_Size => Set_Font (Px (32.0)),
         others    => <>);
      Min_W_Narrow, Min_H_Narrow : aliased int := 0;
      Min_W_Wide, Min_H_Wide     : aliased int := 0;
      Narrow_H : Pixel_Type;
   begin
      Put_Line ("Test: window minimum height does not follow the width");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Lbl, Label_Part, From (Label_Rules).Build);
      Add_Child (+Root, +Lbl);

      W := Adi.Window.Create_Window_Handle ("Min Height Probe", (1600.0, 900.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, True);
      Adi.Window.Set_Root (W, +Root);

      Adi.Window.Handle_Resize (W, (Width => 400.0, Height => 900.0));
      Adi.Window.Render (W);
      Narrow_H := Get_Geometry (+Lbl).Height;
      Assert (Boolean (Adi.SDL.Video.SDL_GetWindowMinimumSize
                (Adi.Window.Get_SDL_Window (W),
                 Min_W_Narrow'Access, Min_H_Narrow'Access)),
              "SDL_GetWindowMinimumSize should succeed (narrow)");

      Adi.Window.Handle_Resize (W, (Width => 1600.0, Height => 900.0));
      Adi.Window.Render (W);
      Assert (Boolean (Adi.SDL.Video.SDL_GetWindowMinimumSize
                (Adi.Window.Get_SDL_Window (W),
                 Min_W_Wide'Access, Min_H_Wide'Access)),
              "SDL_GetWindowMinimumSize should succeed (wide)");

      Put_Line ("    label height narrow =" & Narrow_H'Image
                & ", wide =" & Get_Geometry (+Lbl).Height'Image);
      Put_Line ("    minimum narrow =" & Min_W_Narrow'Image & " x"
                & Min_H_Narrow'Image & ", wide =" & Min_W_Wide'Image
                & " x" & Min_H_Wide'Image);
      Assert (Narrow_H > Get_Geometry (+Lbl).Height,
              "the text wraps onto more lines when narrow");
      Assert (Min_W_Narrow = Min_W_Wide and then Min_H_Narrow = Min_H_Wide,
              "the window minimum is the same at both widths");
      Assert (Pixel_Type (Min_H_Narrow) < Narrow_H,
              "the minimum height is not the wrapped text's height");
      Assert (Pixel_Type (Min_H_Narrow)
                = Pixel_Type'Ceiling (Effective_Min_Size (+Root).Height),
              "the minimum height is the root's own minimum");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Min_Height_Does_Not_Follow_Width;

   --  In a window too short for the text wrapped at its width, the root
   --  grows to hold it: each label keeps its wrapped height and the
   --  window clips the bottom, rather than the lines overlapping
   procedure Test_Wrapped_Labels_Do_Not_Overlap_In_Short_Window is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      First : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle
          ("The first label wraps onto several lines in a narrow window.");
      Second : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle
          ("The second label sits below it and must not be overlapped.");
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Padding        => Set (CSS_Box (Px (10.0), Px (10.0), Px (10.0), Px (10.0))),
         others         => <>);
      Label_Rules : constant Style_Rules :=
        (Font_Size => Set_Font (Px (24.0)),
         others    => <>);
      G1, G2, R : Rectangle;
   begin
      Put_Line ("Test: wrapped labels do not overlap in a short window");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+First, Label_Part, From (Label_Rules).Build);
      Set_Part_Style (+Second, Label_Part, From (Label_Rules).Build);
      Add_Child (+Root, +First);
      Add_Child (+Root, +Second);

      W := Adi.Window.Create_Window_Handle ("Short Window Probe", (1600.0, 200.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, True);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Adi.Window.Handle_Resize (W, (Width => 250.0, Height => 60.0));
      Adi.Window.Render (W);

      G1 := Get_Geometry (+First);
      G2 := Get_Geometry (+Second);
      R  := Get_Geometry (+Root);
      Put_Line ("    first y =" & G1.Y'Image & " h =" & G1.Height'Image
                & ", second y =" & G2.Y'Image & " h =" & G2.Height'Image
                & ", root h =" & R.Height'Image);
      Assert (G1.Height >= Measure_At_Width (+First, G1.Width).Height,
              "the first label is as tall as its wrapped text");
      Assert (G1.Y + G1.Height <= G2.Y,
              "the second label starts below the first");
      Assert (G2.Y + G2.Height <= R.Y + R.Height,
              "the root holds both labels");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Wrapped_Labels_Do_Not_Overlap_In_Short_Window;

   --  An OpenGL driver may resize its buffer only when a frame is
   --  presented, so the first frame after a size change can show at the
   --  old size: the window draws one more
   procedure Test_Resize_Draws_A_Second_Frame is
      Ready : Boolean;
      W     : Adi.Window.Window_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Before : Natural;
      function Frames return Natural is
        (Adi.Window.Get_Frame_Stats (W).Frame_No);
   begin
      Put_Line ("Test: a size change draws a second frame");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      W := Adi.Window.Create_Window_Handle ("Second Frame", (300.0, 200.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);
      Adi.Window.Render (W);
      Before := Frames;
      Adi.Window.Render (W);
      Assert (Frames = Before, "an unchanged window draws nothing");

      Adi.Window.Handle_Resize (W, (Width => 320.0, Height => 220.0));
      Adi.Window.Render (W);
      Assert (Frames = Before + 1, "a size change draws a frame");
      Adi.Window.Render (W);
      Assert (Frames = Before + 2, "and the next render draws one more");
      Adi.Window.Render (W);
      Assert (Frames = Before + 2, "and then nothing");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Resize_Draws_A_Second_Frame;

   procedure Test_Dialog_Overlay_Reflows_On_Resize_Without_Hover is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Dlg : constant Adi.Widget.Dialog.Dialog_Handle :=
        Adi.Widget.Dialog.Create_Handle;
      Panel_H  : Widget_Handle := Null_Handle;
      Before_W : Pixel_Type := 0.0;
      After_W  : Pixel_Type := 0.0;
      Long_Msg : constant String :=
        "WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW";
   begin
      Put_Line ("Test: dialog overlay reflows on resize without hover");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      W := Adi.Window.Create_Window_Handle ("Dialog Resize Probe", (900.0, 420.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);

      Adi.Widget.Dialog.Attach_Window (Dlg, W);
      Adi.Widget.Dialog.Set_Title (Dlg, "Resize Probe");
      Adi.Widget.Dialog.Set_Message (Dlg, Long_Msg);
      Adi.Widget.Dialog.Set_OK_Button (Dlg);
      Adi.Widget.Dialog.Show (Dlg);

      Adi.Window.Render (W);

      Panel_H := Get_Child_Handle (+Dlg, 1);
      Assert (Panel_H /= Null_Handle, "Dialog content panel should exist");
      if Panel_H = Null_Handle then
         return;
      end if;

      Before_W := Get_Geometry (Panel_H).Width;
      Assert (Before_W > 0.0, "Dialog panel width should be initialized");

      Adi.Window.Handle_Resize (W, (Width => 520.0, Height => 420.0));
      Adi.Window.Render (W);

      After_W := Get_Geometry (Panel_H).Width;
      Assert
        (After_W < Before_W - 1.0,
         "Dialog panel should reflow immediately on resize (no hover needed)");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Dialog_Overlay_Reflows_On_Resize_Without_Hover;

   procedure Test_Dialog_Default_Button_Demotion_Resets_Style is
      Ready : Boolean := False;
      Dlg : constant Adi.Widget.Dialog.Dialog_Handle :=
        Adi.Widget.Dialog.Create_Handle;
      Btn_1 : Adi.Widget.Button.Button_Handle;
      Btn_2 : Adi.Widget.Button.Button_Handle;
      Primary_Color : constant Color_Value := RGB (250, 10, 10);
      Primary_Main_Rules : constant Style_Rules :=
        (Background_Color => Set_Bg (Primary_Color),
         others           => <>);
      Primary_Styles : constant Part_Style_Array := [
        Main_Part => (Style => From (Primary_Main_Rules).Build, Enabled => True),
        others => <>];
      Style_1 : Resolved_Style;
      Style_2 : Resolved_Style;
   begin
      Put_Line ("Test: default-button demotion reapplies normal style");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Adi.Widget.Dialog.Set_Default_Button_Style (Empty_Part_Styles);
      Adi.Widget.Dialog.Set_Default_Primary_Button_Style (Empty_Part_Styles);

      Adi.Widget.Dialog.Add_Button (Dlg, "A");
      Adi.Widget.Dialog.Add_Button (Dlg, "B");
      Adi.Widget.Dialog.Set_Primary_Button_Style (Dlg, Primary_Styles);
      Adi.Widget.Dialog.Set_Default_Button (Dlg, 1);

      Btn_1 := Adi.Widget.Dialog.Get_Button_Handle (Dlg, 1);
      Btn_2 := Adi.Widget.Dialog.Get_Button_Handle (Dlg, 2);
      Assert
        (Adi.Widget.Button.Is_Valid (Btn_1)
         and then Adi.Widget.Button.Is_Valid (Btn_2),
         "Dialog buttons should exist");
      if not Adi.Widget.Button.Is_Valid (Btn_1)
        or else not Adi.Widget.Button.Is_Valid (Btn_2)
      then
         return;
      end if;

      Style_1 := Get_Resolved_Part_Style (+Btn_1, Main_Part);
      Assert
        (Style_1.Background_Color = Primary_Color,
         "Initial default button should receive primary style");

      Adi.Widget.Dialog.Set_Default_Button (Dlg, 2);
      Style_1 := Get_Resolved_Part_Style (+Btn_1, Main_Part);
      Style_2 := Get_Resolved_Part_Style (+Btn_2, Main_Part);

      Assert
        (Style_1.Background_Color /= Primary_Color,
         "Demoted button should no longer retain primary style");
      Assert
        (Style_2.Background_Color = Primary_Color,
         "New default button should receive primary style");
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Dialog_Default_Button_Demotion_Resets_Style;

   procedure Test_Clear_Overlays_Clears_Focus_When_Focus_In_Overlay is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Dlg : constant Adi.Widget.Dialog.Dialog_Handle :=
        Adi.Widget.Dialog.Create_Handle;
      Btn_1 : Adi.Widget.Button.Button_Handle;
   begin
      Put_Line ("Test: Clear_Overlays clears focus from overlay widgets");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      W := Adi.Window.Create_Window_Handle ("Dialog Focus Cleanup Probe", (640.0, 360.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);

      Adi.Widget.Dialog.Attach_Window (Dlg, W);
      Adi.Widget.Dialog.Set_OK_Button (Dlg);
      Adi.Widget.Dialog.Show (Dlg);

      Btn_1 := Adi.Widget.Dialog.Get_Button_Handle (Dlg, 1);
      Assert (Adi.Widget.Button.Is_Valid (Btn_1), "Dialog default button should exist");
      if not Adi.Widget.Button.Is_Valid (Btn_1) then
         return;
      end if;

      Assert
        (Has_State (+Btn_1, State_Focused),
         "Default button should be focused before Clear_Overlays");

      Adi.Window.Clear_Overlays (W);

      Assert
        (not Has_State (+Btn_1, State_Focused),
         "Clear_Overlays should clear focused state on detached overlay button");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Clear_Overlays_Clears_Focus_When_Focus_In_Overlay;

   procedure Test_Show_Autofocus_Default_And_Override is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Dlg : constant Adi.Widget.Dialog.Dialog_Handle :=
        Adi.Widget.Dialog.Create_Handle;
      Btn_1 : Adi.Widget.Button.Button_Handle;
      Btn_2 : Adi.Widget.Button.Button_Handle;
      Last_Index : Natural := 0;

      procedure On_Result
        (WH           : Widget_Handle;
         Button_Index : Natural;
         Button_Text  : String)
      is
         pragma Unreferenced (WH, Button_Text);
      begin
         Last_Index := Button_Index;
      end On_Result;
   begin
      Put_Line ("Test: Show autofocuses default button and supports focus override");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      W := Adi.Window.Create_Window_Handle ("Dialog Enter Probe", (640.0, 360.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);

      Adi.Widget.Dialog.Attach_Window (Dlg, W);
      Adi.Widget.Dialog.Set_OK_Cancel (Dlg);  --  default index = 2 (OK)
      Adi.Widget.Dialog.Connect_Result (Dlg, On_Result'Unrestricted_Access);

      Btn_1 := Adi.Widget.Dialog.Get_Button_Handle (Dlg, 1);
      Btn_2 := Adi.Widget.Dialog.Get_Button_Handle (Dlg, 2);
      Assert
        (Adi.Widget.Button.Is_Valid (Btn_1)
         and then Adi.Widget.Button.Is_Valid (Btn_2),
         "Dialog buttons should exist");
      if not Adi.Widget.Button.Is_Valid (Btn_1)
        or else not Adi.Widget.Button.Is_Valid (Btn_2)
      then
         return;
      end if;

      --  First show: Enter should activate default button (index 2).
      Last_Index := 0;
      Adi.Widget.Dialog.Show (Dlg);
      Assert
        (Has_State (+Btn_2, State_Focused),
         "Show should autofocus default button");
      Adi.Window.On_Key_Down (W, SDL_SCANCODE_RETURN, 0, SDL_Keymod (0), False);
      Adi.Window.On_Key_Up (W, SDL_SCANCODE_RETURN, SDL_Keymod (0), False);
      Assert
        (Last_Index = 2,
         "Enter should activate default button immediately after Show");

      --  Second show: explicit focus override should change Enter target.
      Last_Index := 0;
      Adi.Widget.Dialog.Show (Dlg);
      Adi.Window.Set_Focus (W, +Btn_1);
      Assert
        (Has_State (+Btn_1, State_Focused),
         "Explicit Set_Focus should override initial default focus");
      Adi.Window.On_Key_Down (W, SDL_SCANCODE_RETURN, 0, SDL_Keymod (0), False);
      Adi.Window.On_Key_Up (W, SDL_SCANCODE_RETURN, SDL_Keymod (0), False);
      Assert
        (Last_Index = 1,
         "Enter should activate override-focused non-default button");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Show_Autofocus_Default_And_Override;

   procedure Test_Wheel_Blocked_By_Overlay_Backdrop is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      --  Tall child to ensure root can scroll.
      Tall_Child : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Dlg : constant Adi.Widget.Dialog.Dialog_Handle :=
        Adi.Widget.Dialog.Create_Handle;
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Overflow_Y     => Set_Overflow_Y (Overflow_Auto),
         others         => <>);
      Child_Rules : constant Style_Rules :=
        (Min_Height => Set (Size (Px (2000.0))),
         others     => <>);
      Offset_Before : Pixel_Type := 0.0;
      Offset_After  : Pixel_Type := 0.0;
   begin
      Put_Line ("Test: wheel events are blocked by overlay backdrop");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Tall_Child, Main_Part, From (Child_Rules).Build);
      Add_Child (+Root, +Tall_Child);

      W := Adi.Window.Create_Window_Handle ("Overlay Wheel Block Probe", (320.0, 240.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Adi.Window.On_Mouse_Wheel (W, 160.0, 120.0, 0.0, -30.0);
      Assert
        (Get_Scroll_Offset_Y (+Root) > 0.0,
         "Root should scroll without overlay");

      Set_Scroll_Offset_Y (+Root, 0.0);

      Adi.Widget.Dialog.Attach_Window (Dlg, W);
      Adi.Widget.Dialog.Set_Title (Dlg, "Probe");
      Adi.Widget.Dialog.Set_Message (Dlg, "blocking");
      Adi.Widget.Dialog.Set_OK_Button (Dlg);
      Adi.Widget.Dialog.Show (Dlg);
      Adi.Window.Render (W);

      --  Send wheel event at a point over the overlay backdrop (top-left
      --  corner, which is outside the centered dialog panel).
      Offset_Before := Get_Scroll_Offset_Y (+Root);
      Adi.Window.On_Mouse_Wheel (W, 5.0, 5.0, 0.0, -30.0);
      Offset_After := Get_Scroll_Offset_Y (+Root);

      Assert
        (Offset_After = Offset_Before,
         "Root scroll should not change while overlay backdrop is shown");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Wheel_Blocked_By_Overlay_Backdrop;

   --  A dialog covering the window must swallow the click even where it has nothing focusable of its own.
   procedure Test_Overlay_Blocks_Focus_Underneath is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Btn : constant Adi.Widget.Button.Button_Handle :=
        Adi.Widget.Button.Create_Handle ("Underneath");
      Dlg : constant Adi.Widget.Dialog.Dialog_Handle :=
        Adi.Widget.Dialog.Create_Handle;
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         others         => <>);
      Btn_Rules : constant Style_Rules :=
        (Width  => Set (Size (Px (300.0))),
         Height => Set (Size (Px (200.0))),
         others => <>);
      Focused_After : Widget_Handle;
   begin
      Put_Line ("Test: an overlay keeps focus off the widgets it covers");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Btn, Main_Part, From (Btn_Rules).Build);
      Add_Child (+Root, +Btn);

      W := Adi.Window.Create_Window_Handle
             ("Overlay Focus Probe", (320.0, 240.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      --  The button is focusable and sits under the whole probe area.
      Adi.Window.On_Mouse_Down
        (W, 100.0, 100.0, Left_Button);
      Assert (Adi.Window.Get_Focus_Handle (W) = +Btn,
              "the button takes focus when nothing covers it");

      Adi.Widget.Dialog.Attach_Window (Dlg, W);
      Adi.Widget.Dialog.Set_Title (Dlg, "Probe");
      Adi.Widget.Dialog.Set_Message (Dlg, "blocking");
      Adi.Widget.Dialog.Set_OK_Button (Dlg);
      Adi.Widget.Dialog.Show (Dlg);
      Adi.Window.Render (W);

      --  Clear focus, then click the same point: the dialog covers it and
      --  has nothing focusable there.
      Adi.Window.Set_Focus (W, Null_Handle);
      Adi.Window.On_Mouse_Down
        (W, 100.0, 100.0, Left_Button);
      Focused_After := Adi.Window.Get_Focus_Handle (W);

      Assert (Focused_After /= +Btn,
              "a click on the dialog does not focus the button it covers");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Overlay_Blocks_Focus_Underneath;

   --  The dialog's own widgets have to be reachable: its button must sit
   --  inside the row that holds it and the row inside the panel, because
   --  hit-testing descends only into children that contain the point. A
   --  button hanging out of its row cannot be hovered or clicked, and the
   --  click lands on whatever the dialog covers instead.
   Dialog_Result_Index : Natural := Natural'Last;

   procedure Note_Dialog_Result
     (W            : Widget_Handle;
      Button_Index : Natural;
      Button_Text  : String)
   is
      pragma Unreferenced (W, Button_Text);
   begin
      Dialog_Result_Index := Button_Index;
   end Note_Dialog_Result;

   procedure Test_Dialog_Button_Is_Reachable is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Dlg : constant Adi.Widget.Dialog.Dialog_Handle :=
        Adi.Widget.Dialog.Create_Handle;

      --  A button with a height of its own, the way a themed dialog gives it one: the row has to grow to hold it.
      Btn_Rules : constant Style_Rules :=
        (Height => Set (Size (Px (64.0))), others => <>);

      function Contains (Outer, Inner : Rectangle) return Boolean is
        (Inner.X >= Outer.X - 0.5
         and then Inner.Y >= Outer.Y - 0.5
         and then Inner.X + Inner.Width <= Outer.X + Outer.Width + 0.5
         and then Inner.Y + Inner.Height <= Outer.Y + Outer.Height + 0.5);
   begin
      Put_Line ("Test: the dialog's button is inside its row and clickable");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      W := Adi.Window.Create_Window_Handle
             ("Dialog Button Probe", (500.0, 400.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Adi.Widget.Dialog.Attach_Window (Dlg, W);
      Adi.Widget.Dialog.Set_Title (Dlg, "Probe");
      Adi.Widget.Dialog.Set_Message (Dlg, "a message that takes a line");
      Adi.Widget.Dialog.Set_OK_Button (Dlg);
      --  The OK button is the default one, which takes the primary
      --  style; set both so the height lands whichever path applies.
      Adi.Widget.Dialog.Set_Button_Style
        (Dlg,
         [Main_Part => (Style => From (Btn_Rules).Build, Enabled => True),
          others    => <>]);
      Adi.Widget.Dialog.Set_Primary_Button_Style
        (Dlg,
         [Main_Part => (Style => From (Btn_Rules).Build, Enabled => True),
          others    => <>]);
      Adi.Widget.Dialog.Connect_Result
        (Dlg, Note_Dialog_Result'Unrestricted_Access);
      Adi.Widget.Dialog.Show (Dlg);
      Adi.Window.Render (W);

      declare
         Panel : constant Widget_Handle :=
           Adi.Widget.Box.To_Widget_Handle
             (Adi.Widget.Dialog.Get_Content_Panel_Handle (Dlg));
         Row   : constant Widget_Handle :=
           Get_Child_Handle (Panel, Child_Count (Panel));
         Btn   : constant Widget_Handle := Get_Child_Handle (Row, 1);
         Panel_G : constant Rectangle := Get_Geometry (Panel);
         Row_G   : constant Rectangle := Get_Geometry (Row);
         Btn_G   : constant Rectangle := Get_Geometry (Btn);
      begin
         Put_Line ("    heights: panel" & Panel_G.Height'Image
                   & " row" & Row_G.Height'Image
                   & " button" & Btn_G.Height'Image);

         Assert (abs (Btn_G.Height - 64.0) < 0.5,
                 "the button keeps the height it was given");
         Assert (Contains (Row_G, Btn_G),
                 "the dialog button is inside the row that holds it");
         Assert (Contains (Panel_G, Row_G),
                 "the button row is inside the dialog panel");

         --  And a real click on it reaches the button, rather than
         --  falling through to whatever is behind the dialog.
         Dialog_Result_Index := Natural'Last;
         Adi.Window.On_Mouse_Down
           (W, Btn_G.X + Btn_G.Width / 2.0, Btn_G.Y + Btn_G.Height / 2.0,
            Left_Button);
         Adi.Window.On_Mouse_Up
           (W, Btn_G.X + Btn_G.Width / 2.0, Btn_G.Y + Btn_G.Height / 2.0,
            Left_Button);

         Assert (Dialog_Result_Index = 1,
                 "clicking the button fires the dialog's result, not the "
                 & "backdrop dismiss");
      end;

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Dialog_Button_Is_Reachable;

   procedure Test_Wheel_Root_Works_Without_Overlay is
      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Tall_Child : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Overflow_Y     => Set_Overflow_Y (Overflow_Auto),
         others         => <>);
      Child_Rules : constant Style_Rules :=
        (Min_Height => Set (Size (Px (2000.0))),
         others     => <>);
   begin
      Put_Line ("Test: wheel events reach root when no overlay is present (no regression)");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Tall_Child, Main_Part, From (Child_Rules).Build);
      Add_Child (+Root, +Tall_Child);

      W := Adi.Window.Create_Window_Handle ("No Overlay Wheel Probe", (320.0, 240.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Assert
        (Get_Scroll_Offset_Y (+Root) = 0.0,
         "Root scroll offset should start at 0");

      Adi.Window.On_Mouse_Wheel (W, 160.0, 120.0, 0.0, -30.0);

      Assert
        (Get_Scroll_Offset_Y (+Root) > 0.0,
         "Root should scroll after wheel event without overlay");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Wheel_Root_Works_Without_Overlay;

   procedure Test_Stack_Page_Switch_Does_Not_Ratchet_Min_Size is
      type Page_Id is (Red_Page, Green_Page);
      package Probe_Stack is new Adi.Widget.Stack (Page_Id);
      use type Probe_Stack.Stack_Handle;

      Ready : Boolean := False;
      W : Adi.Window.Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Stack : constant Probe_Stack.Stack_Handle :=
        Probe_Stack.Create_Handle;

      Red_Box : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Red_Label : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Red");

      Green_Box : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Green_Label : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle
          ("This is the second page with a natural green background.");

      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Padding        => Set (CSS_Box (Px (16.0), Px (16.0), Px (16.0), Px (16.0))),
         others         => <>);
      Stack_Rules : constant Style_Rules :=
        (Display => Set (Flex),
         others  => <>);
      Page_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Padding        => Set (CSS_Box (Px (30.0), Px (30.0), Px (30.0), Px (30.0))),
         Gap            => Set (Gap (Px (8.0))),
         others         => <>);
      Label_Main_Rules : constant Style_Rules :=
        (Display => Set (Inline_Flex),
         others  => <>);
      Green_Label_Rules : constant Style_Rules :=
        (Font_Size => Set_Font (Px (111.0)),
         others    => <>);

      Min_W_Narrow : aliased int := 0;
      Min_H_Narrow : aliased int := 0;
      Min_W_Wide   : aliased int := 0;
      Min_H_Wide   : aliased int := 0;
      Cur_W        : aliased int := 0;
      Cur_H        : aliased int := 0;
      Got_Min      : Adi.SDL.C_bool;
      Got_Size     : Adi.SDL.C_bool;
   begin
      Put_Line ("Test: stack page switch should not ratchet min size on resize");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Stack, Main_Part, From (Stack_Rules).Build);

      Set_Part_Style (+Red_Box, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+Red_Label, Main_Part, From (Label_Main_Rules).Build);
      Add_Child (+Red_Box, +Red_Label);

      Set_Part_Style (+Green_Box, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+Green_Label, Main_Part, From (Label_Main_Rules).Build);
      Set_Part_Style (+Green_Label, Label_Part, From (Green_Label_Rules).Build);
      Add_Child (+Green_Box, +Green_Label);

      Probe_Stack.Add_Page (Stack, Red_Page, +Red_Box);
      Probe_Stack.Add_Page (Stack, Green_Page, +Green_Box);
      Add_Child (+Root, +Stack);

      W := Adi.Window.Create_Window_Handle ("Stack Ratchet Probe", (900.0, 700.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, True);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Probe_Stack.Set_Active (Stack, Green_Page);
      Mark_Dirty (+Root);
      Adi.Window.Render (W);

      --  Narrow width: wrapped text grows vertically.
      Adi.Window.Handle_Resize (W, (Width => 650.0, Height => 1200.0));
      Adi.Window.Render (W);
      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_Narrow'Access, Min_H_Narrow'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (stack narrow)");

      --  Widen: text unwraps; min-height should reduce, and not lock to current.
      Adi.Window.Handle_Resize (W, (Width => 1300.0, Height => 1200.0));
      Adi.Window.Render (W);
      Got_Min := Adi.SDL.Video.SDL_GetWindowMinimumSize
        (Adi.Window.Get_SDL_Window (W), Min_W_Wide'Access, Min_H_Wide'Access);
      Assert (Boolean (Got_Min), "SDL_GetWindowMinimumSize should succeed (stack wide)");
      Assert
        (Min_H_Wide <= Min_H_Narrow,
         "Stack min height should decrease or stay equal after widening active page");

      Got_Size := Adi.SDL.Video.SDL_GetWindowSize
        (Adi.Window.Get_SDL_Window (W), Cur_W'Access, Cur_H'Access);
      Assert (Boolean (Got_Size), "SDL_GetWindowSize should succeed (stack wide)");
      Assert
        (Min_H_Wide <= Cur_H - 50,
         "Stack min height should not ratchet to current window height");
      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert
           (False,
            "Unexpected exception: " & Exception_Name (E));
   end Test_Stack_Page_Switch_Does_Not_Ratchet_Min_Size;

   --  Hit testing must follow content that has been scrolled out of
   --  place: a click lands on whatever is under the cursor now, not on
   --  whatever occupied that spot before scrolling.
   procedure Test_Hit_Test_Follows_Scrolled_Content is
      Ready  : Boolean;
      W      : Adi.Window.Window_Handle;
      Root   : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Viewport : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Top    : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Top");
      Bottom : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Bottom");

      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      --  A short viewport that scrolls a much taller stack of children.
      View_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_Y     => Set (Overflow_Auto),
         Height         => Set (Size (Px (100.0))),
         others         => <>);
      Item_Rules : constant Style_Rules :=
        (Height         => Set (Size (Px (80.0))),
         Min_Height     => Set (Size (Px (80.0))),
         Text_Wrap_Mode => Set (TWM_Nowrap),
         others         => <>);

      Probe_Y     : constant Pixel_Type := 40.0;
      Scroll_By   : constant Pixel_Type := 80.0;
   begin
      Put_Line ("Test: hit testing follows scrolled content");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Viewport, Main_Part, From (View_Rules).Build);
      Set_Part_Style (+Top, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+Bottom, Main_Part, From (Item_Rules).Build);

      Add_Child (+Viewport, +Top);
      Add_Child (+Viewport, +Bottom);
      Add_Child (+Root, +Viewport);

      W := Adi.Window.Create_Window_Handle ("Scroll Hit Probe", (300.0, 200.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);


      --  Hover drives the same hit test a click does. Unscrolled, the
      --  probe sits inside the first child.
      Adi.Window.On_Mouse_Move (W, 20.0, Probe_Y);
      Assert (Has_State (+Top, State_Hovered),
              "unscrolled: probe hits the first child");

      --  Scroll the first child fully out of view. The same screen point
      --  is now over the second child.
      Set_Scroll_Offset_Y (+Viewport, Scroll_By);
      Adi.Window.Render (W);

      Adi.Window.On_Mouse_Move (W, 20.0, Probe_Y);
      Assert (Has_State (+Bottom, State_Hovered),
              "scrolled: probe hits the child now under the cursor");
      Assert (not Has_State (+Top, State_Hovered),
              "scrolled: the child that moved away is no longer hit");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Hit_Test_Follows_Scrolled_Content;

   --  Same as above, but the scrolled box sits inside a Stack. The page
   --  is the viewport and carries the offset; the Stack only hands it a
   --  content box. Worth covering separately from the plain Box case
   --  because the hit test then descends through the Stack.
   procedure Test_Hit_Test_Follows_Scrolled_Stack is
      type Page_Id is (Only_Page);
      package Probe_Stack is new Adi.Widget.Stack (Page_Id);
      use type Probe_Stack.Stack_Handle;

      Ready  : Boolean;
      W      : Adi.Window.Window_Handle;
      Root   : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Pages  : constant Probe_Stack.Stack_Handle :=
        Probe_Stack.Create_Handle;
      Page   : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Top    : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Top");
      Bottom : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Bottom");

      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      Pages_Rules : constant Style_Rules :=
        (Height => Set (Size (Px (100.0))), others => <>);
      Page_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_Y     => Set (Overflow_Auto),
         others         => <>);
      Item_Rules : constant Style_Rules :=
        (Height         => Set (Size (Px (80.0))),
         Min_Height     => Set (Size (Px (80.0))),
         Text_Wrap_Mode => Set (TWM_Nowrap),
         others         => <>);

      Probe_Y   : constant Pixel_Type := 40.0;
      Scroll_By : constant Pixel_Type := 80.0;
   begin
      Put_Line ("Test: hit testing follows a scrolled stack");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Pages, Main_Part, From (Pages_Rules).Build);
      Set_Part_Style (+Page, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+Top, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+Bottom, Main_Part, From (Item_Rules).Build);

      Add_Child (+Page, +Top);
      Add_Child (+Page, +Bottom);
      Probe_Stack.Add_Page (Pages, Only_Page, +Page);
      Add_Child (+Root, +Pages);

      W := Adi.Window.Create_Window_Handle ("Stack Scroll Hit", (300.0, 200.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Adi.Window.On_Mouse_Move (W, 20.0, Probe_Y);
      Assert (Has_State (+Top, State_Hovered),
              "stack unscrolled: probe hits the first child");

      Set_Scroll_Offset_Y (+Page, Scroll_By);
      Adi.Window.Render (W);

      Adi.Window.On_Mouse_Move (W, 20.0, Probe_Y);
      Assert (Has_State (+Bottom, State_Hovered),
              "stack scrolled: probe hits the child now under the cursor");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Hit_Test_Follows_Scrolled_Stack;

   --  Finding the widget under a scrolled pointer is only half the job:
   --  the window then hands the widget a raw window coordinate while the
   --  widget's geometry is stored unshifted, so anything that decides
   --  what was hit from those coordinates misreads it. The observable
   --  consequence is that a scrolled button never reports a click.
   Scrolled_Click_Count : Natural := 0;

   procedure On_Scrolled_Click (Btn : Widget_Handle) is
      pragma Unreferenced (Btn);
   begin
      Scrolled_Click_Count := Scrolled_Click_Count + 1;
   end On_Scrolled_Click;

   procedure Test_Click_On_Scrolled_Button is
      type Page_Id is (Only_Page);
      package Probe_Stack is new Adi.Widget.Stack (Page_Id);
      use type Probe_Stack.Stack_Handle;

      Ready  : Boolean;
      W      : Adi.Window.Window_Handle;
      Root   : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Pages  : constant Probe_Stack.Stack_Handle :=
        Probe_Stack.Create_Handle;
      Page   : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Spacer : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Spacer");
      Btn    : constant Adi.Widget.Button.Button_Handle :=
        Adi.Widget.Button.Create_Handle ("Press");

      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      Pages_Rules : constant Style_Rules :=
        (Height => Set (Size (Px (100.0))), others => <>);
      --  The page is its own viewport and scrolls its own content.
      Page_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_Y     => Set (Overflow_Auto),
         others         => <>);
      Item_Rules : constant Style_Rules :=
        (Height         => Set (Size (Px (80.0))),
         Min_Height     => Set (Size (Px (80.0))),
         Text_Wrap_Mode => Set (TWM_Nowrap),
         others         => <>);

      Probe_Y   : constant Pixel_Type := 70.0;
      Scroll_By : constant Pixel_Type := 80.0;
   begin
      Put_Line ("Test: clicking a scrolled button fires its callback");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Pages, Main_Part, From (Pages_Rules).Build);
      Set_Part_Style (+Page, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+Spacer, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+Btn, Main_Part, From (Item_Rules).Build);

      Adi.Widget.Button.Connect_Clicked
        (Btn, On_Scrolled_Click'Unrestricted_Access);

      Add_Child (+Page, +Spacer);
      Add_Child (+Page, +Btn);
      Probe_Stack.Add_Page (Pages, Only_Page, +Page);
      Add_Child (+Root, +Pages);

      W := Adi.Window.Create_Window_Handle ("Scrolled Click", (300.0, 200.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      --  Unscrolled, the button's top strip is visible at the bottom of
      --  the 100px viewport; clicking there works.
      Scrolled_Click_Count := 0;
      Adi.Window.On_Mouse_Down (W, 20.0, 90.0, Adi.Core.Left_Button, 1);
      Adi.Window.On_Mouse_Up (W, 20.0, 90.0, Adi.Core.Left_Button);
      Assert (Scrolled_Click_Count = 1,
              "unscrolled: clicking the button fires its callback");

      --  Scroll the spacer away and click where the button now is.
      Set_Scroll_Offset_Y (+Page, Scroll_By);
      Adi.Window.Render (W);

      Scrolled_Click_Count := 0;
      Adi.Window.On_Mouse_Down (W, 20.0, Probe_Y, Adi.Core.Left_Button, 1);
      Adi.Window.On_Mouse_Up (W, 20.0, Probe_Y, Adi.Core.Left_Button);
      Assert (Scrolled_Click_Count = 1,
              "scrolled: clicking the button still fires its callback");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Click_On_Scrolled_Button;

   --  Each page owning its overflow means each keeps its own scroll
   --  position. A shared scroller outside the stack would carry one
   --  page's offset over to the next.
   procedure Test_Pages_Keep_Their_Own_Scroll_Offset is
      type Page_Id is (First_Page, Second_Page);
      package Probe_Stack is new Adi.Widget.Stack (Page_Id);
      use type Probe_Stack.Stack_Handle;

      Ready : Boolean;
      W     : Adi.Window.Window_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Pages : constant Probe_Stack.Stack_Handle :=
        Probe_Stack.Create_Handle;
      Page_A : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Page_B : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      A1 : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("A1");
      A2 : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("A2");
      B1 : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("B1");
      B2 : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("B2");

      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      Pages_Rules : constant Style_Rules :=
        (Height => Set (Size (Px (100.0))), others => <>);
      Page_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_Y     => Set (Overflow_Auto),
         others         => <>);
      Item_Rules : constant Style_Rules :=
        (Height         => Set (Size (Px (80.0))),
         Min_Height     => Set (Size (Px (80.0))),
         Text_Wrap_Mode => Set (TWM_Nowrap),
         others         => <>);
   begin
      Put_Line ("Test: each page keeps its own scroll offset");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Pages, Main_Part, From (Pages_Rules).Build);
      Set_Part_Style (+Page_A, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+Page_B, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+A1, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+A2, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+B1, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+B2, Main_Part, From (Item_Rules).Build);

      Add_Child (+Page_A, +A1);
      Add_Child (+Page_A, +A2);
      Add_Child (+Page_B, +B1);
      Add_Child (+Page_B, +B2);
      Probe_Stack.Add_Page (Pages, First_Page, +Page_A);
      Probe_Stack.Add_Page (Pages, Second_Page, +Page_B);
      Add_Child (+Root, +Pages);

      W := Adi.Window.Create_Window_Handle ("Per Page Scroll", (300.0, 200.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      --  Scroll the first page, then visit the second and come back.
      Set_Scroll_Offset_Y (+Page_A, 40.0);
      Adi.Window.Render (W);

      Probe_Stack.Set_Active (Pages, Second_Page);
      Adi.Window.Render (W);

      Assert (Get_Scroll_Offset_Y (+Page_B) = 0.0,
              "a freshly shown page starts unscrolled");

      Set_Scroll_Offset_Y (+Page_B, 20.0);
      Adi.Window.Render (W);

      Probe_Stack.Set_Active (Pages, First_Page);
      Adi.Window.Render (W);

      Assert (Get_Scroll_Offset_Y (+Page_A) = 40.0,
              "returning to a page restores its own scroll offset");
      Assert (Get_Scroll_Offset_Y (+Page_B) = 20.0,
              "the other page keeps its offset independently");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Pages_Keep_Their_Own_Scroll_Offset;

   --  Overlays are placed in window space, so anything anchored to a widget's geometry has to be converted first — the geometry is stored unshifted.
   procedure Test_Overlay_Anchor_Follows_Scroll is
      Ready : Boolean;
      W     : Adi.Window.Window_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Page  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Above : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Above");
      Anchor_W : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Anchor");

      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      Page_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_Y     => Set (Overflow_Auto),
         Height         => Set (Size (Px (100.0))),
         others         => <>);
      Item_Rules : constant Style_Rules :=
        (Height         => Set (Size (Px (80.0))),
         Min_Height     => Set (Size (Px (80.0))),
         Text_Wrap_Mode => Set (TWM_Nowrap),
         others         => <>);

      Scroll_By : constant Pixel_Type := 60.0;
   begin
      Put_Line ("Test: overlay anchors follow scrolling");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Page, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+Above, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+Anchor_W, Main_Part, From (Item_Rules).Build);

      Add_Child (+Page, +Above);
      Add_Child (+Page, +Anchor_W);
      Add_Child (+Root, +Page);

      W := Adi.Window.Create_Window_Handle ("Overlay Anchor", (300.0, 200.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      declare
         Unscrolled : constant Rectangle :=
           Adi.Window.To_Window_Space (+Anchor_W, Get_Geometry (+Anchor_W));
      begin
         Assert (abs (Unscrolled.Y - Get_Geometry (+Anchor_W).Y) < 0.001,
                 "unscrolled: window space matches widget space");
      end;

      Set_Scroll_Offset_Y (+Page, Scroll_By);
      Adi.Window.Render (W);

      declare
         G : constant Rectangle := Get_Geometry (+Anchor_W);
         S : constant Rectangle := Adi.Window.To_Window_Space (+Anchor_W, G);
      begin
         Put_Line ("    widget y=" & Pixel_Type'Image (G.Y)
                   & " window y=" & Pixel_Type'Image (S.Y)
                   & " offset=" & Pixel_Type'Image
                                    (Get_Scroll_Offset_Y (+Page)));
         Assert
           (abs (S.Y - (G.Y - Get_Scroll_Offset_Y (+Page))) < 0.001,
            "scrolled: window space is the widget's on-screen position");
         Assert (S.X = G.X and then S.Width = G.Width
                   and then S.Height = G.Height,
                 "conversion leaves the other fields alone");
      end;

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Overlay_Anchor_Follows_Scroll;

   --  Y of the topmost overlay, which is the open dropdown.
   function Popup_Overlay_Y (W : Adi.Window.Window_Handle) return Pixel_Type is
      N : constant Natural := Adi.Window.Overlay_Count (W);
   begin
      if N = 0 then
         return -1.0;
      end if;
      return Get_Geometry
        (Adi.Window.Get_Overlay_Handle (W, N)).Y;
   end Popup_Overlay_Y;

   --  The helper's arithmetic is not enough on its own: the dropdown has
   --  to be placed through it, and re-placed when the page scrolls
   --  underneath an already-open popup. Scrolling marks rendering dirty
   --  but not layout, so nothing would otherwise move the overlay.
   procedure Test_Open_Dropdown_Follows_Scroll is
      Ready : Boolean;
      W     : Adi.Window.Window_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Page  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Above : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("Above");
      Combo : constant Adi.Widget.Combo_Box.Combo_Box_Handle :=
        Adi.Widget.Combo_Box.Create_Handle;

      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      Page_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_Y     => Set (Overflow_Auto),
         Height         => Set (Size (Px (150.0))),
         others         => <>);
      Item_Rules : constant Style_Rules :=
        (Height         => Set (Size (Px (100.0))),
         Min_Height     => Set (Size (Px (100.0))),
         Text_Wrap_Mode => Set (TWM_Nowrap),
         others         => <>);

      Before, After : Pixel_Type;
      Scroll_By : constant Pixel_Type := 40.0;
   begin
      Put_Line ("Test: an open dropdown follows the page it sits in");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Page, Main_Part, From (Page_Rules).Build);
      Set_Part_Style (+Above, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+Combo, Main_Part, From (Item_Rules).Build);

      Adi.Widget.Combo_Box.Add_Item (Combo, "One");
      Adi.Widget.Combo_Box.Add_Item (Combo, "Two");

      Add_Child (+Page, +Above);
      Add_Child (+Page, +Combo);
      Add_Child (+Root, +Page);

      W := Adi.Window.Create_Window_Handle ("Dropdown Scroll", (300.0, 250.0));
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      Adi.Widget.Combo_Box.Open_Dropdown (Combo);
      Adi.Window.Render (W);

      --  The popup is added above the dismiss layer, so it is the last
      --  overlay. Read it there rather than exposing combo internals.
      Before := Popup_Overlay_Y (W);

      --  Scroll while it stays open.
      Set_Scroll_Offset_Y (+Page, Scroll_By);
      Adi.Window.Render (W);

      After := Popup_Overlay_Y (W);

      Put_Line ("    popup y before=" & Pixel_Type'Image (Before)
                & " after=" & Pixel_Type'Image (After)
                & " scrolled by" & Pixel_Type'Image (Scroll_By));

      Assert (abs ((Before - After) - Scroll_By) < 1.0,
              "the open dropdown moves with the combo when the page "
              & "scrolls under it");

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Open_Dropdown_Follows_Scroll;

   --  Hit-testing finding the right widget is only half the contract:
   --  the point handed to that widget has to be in stored layout space,
   --  the one its own geometry is in, or everything the widget does with
   --  it -- picking a part, placing a cursor, starting a drag -- lands
   --  somewhere else. Scrolled ancestors are what separates that space
   --  from the window's, so the probe sits under two of them.
   procedure Test_Mouse_Coordinates_Cross_Scrolled_Ancestors is
      Ready : Boolean := False;
      W     : Adi.Window.Window_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Outer : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Inner : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Spacer_A : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Spacer_B : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Probe : constant Widget_Handle := Test_Mouse_Probe.Create_Handle;

      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         others         => <>);
      --  Both containers scroll their own content on both axes, and
      --  both are smaller than what they hold.
      Outer_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_X     => Set (Overflow_Auto),
         Overflow_Y     => Set (Overflow_Auto),
         Height         => Set (Size (Px (150.0))),
         Min_Height     => Set (Size (Px (150.0))),
         others         => <>);
      Inner_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_X     => Set (Overflow_Auto),
         Overflow_Y     => Set (Overflow_Auto),
         Height         => Set (Size (Px (120.0))),
         Min_Height     => Set (Size (Px (120.0))),
         others         => <>);
      --  Wider than the window, so each container reaches past it.
      Item_Rules : constant Style_Rules :=
        (Width      => Set (Size (Px (600.0))),
         Height     => Set (Size (Px (100.0))),
         Min_Height => Set (Size (Px (100.0))),
         others     => <>);

      Off_Outer, Off_Inner, Total_Off : Pixel_Type;
      Off_Outer_X, Off_Inner_X, Total_Off_X : Pixel_Type;
      Probe_G : Rectangle;
      Win_X, Win_Y : Pixel_Type;

      function In_Probe (P : Point) return Boolean is
        (P.X >= Probe_G.X and then P.X <= Probe_G.X + Probe_G.Width
         and then P.Y >= Probe_G.Y
         and then P.Y <= Probe_G.Y + Probe_G.Height);
   begin
      Put_Line ("Test: mouse coordinates arrive in stored layout space");

      Ensure_SDL_Initialized (Ready);
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      Set_Part_Style (+Outer, Main_Part, From (Outer_Rules).Build);
      Set_Part_Style (+Inner, Main_Part, From (Inner_Rules).Build);
      Set_Part_Style (+Spacer_A, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (+Spacer_B, Main_Part, From (Item_Rules).Build);
      Set_Part_Style (Probe, Main_Part, From (Item_Rules).Build);

      Add_Child (+Inner, +Spacer_B);
      Add_Child (+Inner, Probe);
      Add_Child (+Outer, +Spacer_A);
      Add_Child (+Outer, +Inner);
      Add_Child (+Root, +Outer);

      W := Adi.Window.Create_Window_Handle ("Mouse Space Probe", (300.0, 400.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);

      --  Scroll both containers as far as they will go, then read back
      --  what they accepted: the clamp depends on measured content.
      Set_Scroll_Offset_Y (+Outer, 70.0);
      Set_Scroll_Offset_Y (+Inner, 80.0);
      Set_Scroll_Offset_X (+Outer, 30.0);
      Set_Scroll_Offset_X (+Inner, 40.0);
      Adi.Window.Render (W);

      Off_Outer := Get_Scroll_Offset_Y (+Outer);
      Off_Inner := Get_Scroll_Offset_Y (+Inner);
      Total_Off := Off_Outer + Off_Inner;
      Off_Outer_X := Get_Scroll_Offset_X (+Outer);
      Off_Inner_X := Get_Scroll_Offset_X (+Inner);
      Total_Off_X := Off_Outer_X + Off_Inner_X;

      Assert (Off_Outer > 0.0 and then Off_Inner > 0.0
                and then Off_Outer_X > 0.0 and then Off_Inner_X > 0.0,
              "both containers actually scrolled on both axes, so the two "
              & "spaces differ");
      if Off_Outer <= 0.0 or else Off_Inner <= 0.0
        or else Off_Outer_X <= 0.0 or else Off_Inner_X <= 0.0
      then
         Adi.Window.Destroy (W);
         return;
      end if;

      --  Aim at the probe as it is drawn: stored position less every
      --  ancestor offset that shifted it on screen.
      Probe_G := Get_Geometry (Probe);
      Win_X := Probe_G.X + 100.0 - Total_Off_X;
      Win_Y := Probe_G.Y + Probe_G.Height / 2.0 - Total_Off;

      Put_Line ("    probe stored y=" & Pixel_Type'Image (Probe_G.Y)
                & " offsets" & Pixel_Type'Image (Off_Outer)
                & " +" & Pixel_Type'Image (Off_Inner)
                & " window y=" & Pixel_Type'Image (Win_Y));

      Test_Mouse_Probe.Reset (Probe);
      Adi.Window.On_Mouse_Down (W, Win_X, Win_Y, Adi.Core.Left_Button, 1);
      Adi.Window.On_Mouse_Move (W, Win_X, Win_Y + 5.0);
      Adi.Window.On_Mouse_Up (W, Win_X, Win_Y, Adi.Core.Left_Button);

      Assert (Test_Mouse_Probe.Down_Count (Probe) = 1
              and then Test_Mouse_Probe.Move_Count (Probe) = 1
              and then Test_Mouse_Probe.Up_Count (Probe) = 1,
              "press, captured move and release all reach the probe");

      declare
         D : constant Point :=
           Test_Mouse_Probe.Last_Down (Probe);
         M : constant Point :=
           Test_Mouse_Probe.Last_Move (Probe);
         U : constant Point :=
           Test_Mouse_Probe.Last_Up (Probe);
      begin
         Put_Line ("    delivered y: down" & Pixel_Type'Image (D.Y)
                   & " move" & Pixel_Type'Image (M.Y)
                   & " up" & Pixel_Type'Image (U.Y));

         Assert (abs (D.Y - (Win_Y + Total_Off)) < 0.01,
                 "mouse-down Y is the window Y plus both ancestor offsets");
         Assert (abs (M.Y - (Win_Y + 5.0 + Total_Off)) < 0.01,
                 "mouse-move Y is the window Y plus both ancestor offsets");
         Assert (abs (U.Y - (Win_Y + Total_Off)) < 0.01,
                 "mouse-up Y is the window Y plus both ancestor offsets");

         Assert (In_Probe (D) and then In_Probe (M) and then In_Probe (U),
                 "every delivered point lands inside the probe's stored "
                 & "geometry");

         Assert (abs (D.X - (Win_X + Total_Off_X)) < 0.01
                   and then abs (M.X - (Win_X + Total_Off_X)) < 0.01
                   and then abs (U.X - (Win_X + Total_Off_X)) < 0.01,
                 "X is the window X plus both ancestor offsets across");
      end;

      Adi.Window.Destroy (W);
   exception
      when E : others =>
         Assert (False, "Unexpected exception: " & Exception_Name (E));
   end Test_Mouse_Coordinates_Cross_Scrolled_Ancestors;


begin
   Put_Line ("========================================");
   Put_Line ("   Window Resize Safety Tests");
   Put_Line ("========================================");
   New_Line;

   Test_Zero_Height_Render_Does_Not_Raise;
   Test_Text_Editor_Page_Navigation_Zero_Viewport_Does_Not_Raise;
   Test_Window_Min_Width_Updates_On_Live_Font_Reload;
   Test_Root_Min_Width_Is_Honoured;
   Test_Wrap_Label_Min_Width_Does_Not_Ratchet_With_Window_Width;
   Test_Hidden_Page_Activation_Does_Not_Lock_Window_Min_Width;
   Test_Root_Kept_At_Minimum_Below_Window_Minimum;
   Test_Root_Follows_Window_Without_Enforcement;
   Test_Min_Height_Does_Not_Follow_Width;
   Test_Wrapped_Labels_Do_Not_Overlap_In_Short_Window;
   Test_Resize_Draws_A_Second_Frame;
   Test_Dialog_Overlay_Reflows_On_Resize_Without_Hover;
   Test_Dialog_Default_Button_Demotion_Resets_Style;
   Test_Clear_Overlays_Clears_Focus_When_Focus_In_Overlay;
   Test_Show_Autofocus_Default_And_Override;
   Test_Wheel_Blocked_By_Overlay_Backdrop;
   Test_Overlay_Blocks_Focus_Underneath;
   Test_Dialog_Button_Is_Reachable;
   Test_Wheel_Root_Works_Without_Overlay;
   Test_Stack_Page_Switch_Does_Not_Ratchet_Min_Size;
   Test_Hit_Test_Follows_Scrolled_Content;
   Test_Hit_Test_Follows_Scrolled_Stack;
   Test_Click_On_Scrolled_Button;
   Test_Pages_Keep_Their_Own_Scroll_Offset;
   Test_Overlay_Anchor_Follows_Scroll;
   Test_Open_Dropdown_Follows_Scroll;
   Test_Mouse_Coordinates_Cross_Scrolled_Ancestors;
   New_Line;

   Finish;
end Window_Resize_Safety_Test;
