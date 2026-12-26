pragma Ada_2022;

with Ada.Calendar;
with Ada.Exceptions;
with Interfaces.C;         use Interfaces.C;
with Adi.App;
with Adi.CSS_Styles;       use Adi.CSS_Styles;
with Adi.SDL;
with Adi.SDL.Events;
with Adi.SDL.Render;       use Adi.SDL.Render;
with Adi.SDL.Surface;      use Adi.SDL.Surface;
with Adi.Widget;           use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Html_View;
with Adi.Widget_Styles;    use Adi.Widget_Styles;
with Adi.Window;           use Adi.Window;
with Test_Support;         use Test_Support;

--  The first frame a new window draws covers the whole window, whichever
--  constructor made it. Read back before present, so no later frame can
--  stand in for it.
--
--  A renderer made at a window's 100x100 bootstrap size drew its first
--  frame into that corner: under the dummy driver with SDL 3.2, and under
--  SDL_VIDEODRIVER=offscreen SDL_RENDER_DRIVER=opengles2, where SDL 3.4
--  shows it too. Run it under both where EGL is at hand.
--
--  What a square panel paints does not depend on what the drawing before
--  it left set: a translucent colour blends in the first frame as in any
--  other, and its border and outline are painted once.

procedure Window_First_Frame_Test is
   use type Adi.SDL.Uint8;
   use type Adi.Widget.Box.Box_Handle;

   App : Adi.App.App;

   Fill_R : constant := 41;
   Fill_G : constant := 73;
   Fill_B : constant := 109;

   type Creation_Kind is
     (Coordinates, Px_Extent, Pct_Extent, Maximized_Extent);

   Inspected : Natural := 0;

   procedure Inspect (Win : Window_Handle; Renderer : SDL_Renderer_Ptr) is
      Surface : SDL_Surface_Ptr := null;
      Out_W, Out_H : aliased int := 0;

      procedure Check (X, Y : int) is
         R, G, B, A : aliased Adi.SDL.Uint8 := 0;
         Read : constant Boolean := Boolean
           (SDL_ReadSurfacePixel
              (Surface, X, Y, R'Access, G'Access, B'Access, A'Access));
      begin
         Assert (Read and then R = Fill_R and then G = Fill_G
                 and then B = Fill_B,
                 "pixel" & X'Image & "," & Y'Image & " is the fill (got"
                 & R'Image & G'Image & B'Image & " )");
      end Check;
   begin
      Inspected := Inspected + 1;
      if Inspected > 1 then
         return;
      end if;
      Assert (Get_Frame_Stats (Win).Frame_No = 1, "this is the first frame");
      if not Boolean (SDL_GetRenderOutputSize
                        (Renderer, Out_W'Access, Out_H'Access))
      then
         Assert (False, "the output size can be read");
         return;
      end if;
      Surface := SDL_RenderReadPixels (Renderer, null);
      Assert (Surface /= null, "the first frame can be read back");
      if Surface = null then
         return;
      end if;
      Assert (Surface.w = Out_W and then Surface.h = Out_H,
              "the read covers the whole output");
      Assert (Surface.w > 100 and then Surface.h > 100,
              "the window is past the 100x100 bootstrap");
      Check (1, 1);
      Check (Surface.w - 2, 1);
      Check (Surface.w / 2, Surface.h / 2);
      Check (1, Surface.h - 2);
      Check (Surface.w - 2, Surface.h - 2);
      SDL_DestroySurface (Surface);
   end Inspect;

   procedure Check_First_Frame (Kind : Creation_Kind) is
      Win  : Window_Handle := Null_Window_Handle;
      Root : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Event : aliased Adi.SDL.Events.SDL_Event;
   begin
      Section (Kind'Image);
      Win :=
        (case Kind is
            when Coordinates =>
              Create_Window_Handle ("First frame", (360.0, 200.0)),
            when Px_Extent =>
              Create_Window_Handle
                ("First frame", Extent (Px (360.0), Px (200.0))),
            when Pct_Extent =>
              Create_Window_Handle
                ("First frame", Extent (Pct (50.0), Pct (50.0))),
            when Maximized_Extent =>
              Create_Window_Handle
                ("First frame", Extent (Px (360.0), Px (200.0)),
                 Maximized => True));
      Set_Part_Style
        (+Root, Main_Part,
         From ((Display          => Set (Flex),
                Background_Color => Set_Bg (RGB (Fill_R, Fill_G, Fill_B)),
                others           => <>)).Build);
      Set_Root (Win, +Root);
      Connect_Post_Render (Win, Inspect'Unrestricted_Access);
      while Adi.SDL.Events.SDL_PollEvent (Event'Access) loop
         null;
      end loop;
      Inspected := 0;
      declare
         Ref : constant Window_Ref := Borrow (Win);
      begin
         Render (Ref.Ptr.all);
      end;
      Assert (Inspected = 1, "the first frame reached the inspection");
      Destroy (Win);
   exception
      when Error : others =>
         Assert (False, Ada.Exceptions.Exception_Information (Error));
         Destroy (Win);
   end Check_First_Frame;

   --  The frame just drawn, but for the rows of the stats bar.
   type RGB_8 is record
      R, G, B : Adi.SDL.Uint8 := 0;
   end record;
   Shot_W : constant := 100;
   Shot_H : constant := 80;
   Shot   : array (0 .. Shot_H - 1, 0 .. Shot_W - 1) of RGB_8;
   White  : constant RGB_8 := (255, 255, 255);

   procedure Take_Shot (Win : Window_Handle; Renderer : SDL_Renderer_Ptr) is
      pragma Unreferenced (Win);
      Surface    : constant SDL_Surface_Ptr := SDL_RenderReadPixels (Renderer, null);
      R, G, B, A : aliased Adi.SDL.Uint8 := 0;
   begin
      for Y in Shot'Range (1) loop
         for X in Shot'Range (2) loop
            Shot (Y, X) :=
              (if Boolean (SDL_ReadSurfacePixel
                             (Surface, int (X), int (Y),
                              R'Access, G'Access, B'Access, A'Access))
               then (R, G, B) else (1, 2, 3));
         end loop;
      end loop;
      SDL_DestroySurface (Surface);
   end Take_Shot;

   function Image (C : RGB_8) return String is
     (C.R'Image & C.G'Image & C.B'Image);

   --  Equal but for how a renderer rounds a blend
   function Near (A, B : RGB_8) return Boolean is
     (abs (Integer (A.R) - Integer (B.R)) <= 1
      and then abs (Integer (A.G) - Integer (B.G)) <= 1
      and then abs (Integer (A.B) - Integer (B.B)) <= 1);

   Half_Red  : constant RGB_8 := (255, 127, 127);
   Half_Blue : constant RGB_8 := (127, 127, 255);

   procedure Check (What : String; X, Y : Natural; Wanted : RGB_8) is
   begin
      Assert (Near (Shot (Y, X), Wanted),
              What & " at" & X'Image & "," & Y'Image & " is" & Image (Wanted)
              & ":" & Image (Shot (Y, X)));
   end Check;

   procedure Test_Translucent_Panel is
      Win  : Window_Handle := Create_Window_Handle ("Blend", (360.0, 200.0));
      Root : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Over : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;

      procedure Set_Colors (Of_Root, Of_Over : Color_Value; Radius_Px : Float) is
      begin
         Set_Part_Style
           (+Root, Main_Part,
            From ((Display          => Set (Flex),
                   Background_Color => Set_Bg (Of_Root),
                   others           => <>)).Build);
         Set_Part_Style
           (+Over, Main_Part,
            From ((Width            => Set (Size (Pct (100.0))),
                   Background_Color => Set_Bg (Of_Over),
                   Border_Radius    => Set (Radius (Px (Radius_Px))),
                   others           => <>)).Build);
      end Set_Colors;

      procedure Draw_And_Check (Frame : String) is
      begin
         Request_Redraw (Win);
         Render (Win);
         Check (Frame, 50, 40, Half_Red);
      end Draw_And_Check;

      Clear : constant Color_Value := RGBA (0, 0, 0, 0.0);
      Red   : constant Color_Value := RGBA (255, 0, 0, 0.5);
   begin
      Section ("a translucent square panel");
      Set_Root (Win, +Root);
      Connect_Post_Render (Win, Take_Shot'Unrestricted_Access);
      Set_Colors (Red, Clear, 0.0);
      Draw_And_Check ("the first frame");
      Set_Debug_Stats (Win, True);
      Draw_And_Check ("one drawing the stats bar");
      Set_Debug_Stats (Win, False);
      Draw_And_Check ("the one after it");

      Add_Child (+Root, +Over);
      Set_Colors (RGB (255, 255, 255), Red, 0.0);
      Draw_And_Check ("over an opaque panel");
      Set_Colors (RGB (255, 255, 255), Red, 8.0);
      Draw_And_Check ("rounded, over an opaque panel");
      Destroy (Win);
   end Test_Translucent_Panel;

   procedure Test_Square_Borders is
      package HV renames Adi.Widget.Html_View;
      Win : Window_Handle := Create_Window_Handle ("Borders", (360.0, 200.0));
      Doc : constant HV.Html_View_Handle := HV.Create_Handle;

      procedure Draw (Left, Width, Style : String) is
      begin
         HV.Set_HTML
           (Doc,
            "<body style='margin:0;background:#fff'>"
            & "<div style='position:absolute;box-sizing:border-box;top:10px;"
            & "height:40px;left:" & Left & ";width:" & Width & ";" & Style
            & "'></div>");
         Render (Win);
      end Draw;

      --  Row Y, from X0 to X1, all of it C and white on either side
      procedure Check_Row (What : String; Y, X0, X1 : Natural; C : RGB_8) is
         Wrong : Natural := 0;
      begin
         for X in X0 .. X1 loop
            if not Near (Shot (Y, X), C) then
               Wrong := Wrong + 1;
            end if;
         end loop;
         Assert (Wrong = 0 and then Shot (Y, X0 - 1) = White
                 and then Shot (Y, X1 + 1) = White,
                 What & ": row" & Y'Image & " is painted once from" & X0'Image
                 & " to" & X1'Image & ", wrong" & Wrong'Image);
      end Check_Row;
   begin
      Section ("square borders and outlines");
      Set_Root (Win, HV."+" (Doc));
      Connect_Post_Render (Win, Take_Shot'Unrestricted_Access);

      Draw ("10px", "60px", "border:4px solid rgba(0,0,255,.5)");
      Check_Row ("on whole pixels", 12, 10, 69, Half_Blue);
      Check ("inside it", 14, 14, White);
      Draw ("10.5px", "60.5px", "border:4px solid rgba(0,0,255,.5)");
      Check_Row ("between them", 12, 10, 70, Half_Blue);
      Draw ("10px", "60px", "outline:4px solid rgba(0,0,255,.5)");
      Check_Row ("an outline", 8, 6, 73, Half_Blue);

      Draw ("10px", "60px", "border:0.4px solid rgba(0,0,255,.5)");
      Check_Row ("under a pixel wide", 10, 10, 69, Half_Blue);
      Check ("the row below", 40, 11, White);
      Draw ("10px", "60px", "border:0.4px solid #00f");
      Check_Row ("under a pixel wide, opaque", 10, 10, 69, (0, 0, 255));
      Check ("the row below", 40, 11, White);

      --  Thin and thick, drawn in two ways
      Draw ("10px", "60px",
            "border:4px solid rgba(0,0,255,.5);border-left-color:rgba(255,0,0,.5)");
      Check ("two colours, above the corner's diagonal", 12, 10, Half_Blue);
      Check ("and below it", 10, 12, Half_Red);
      Draw ("10px", "60px",
            "border:12px solid rgba(0,0,255,.5);border-left-color:rgba(255,0,0,.5)");
      Check ("thick, above the diagonal", 18, 12, Half_Blue);
      Check ("and below it", 12, 18, Half_Red);
      Check ("inside it", 22, 22, White);

      Draw ("10px", "60px",
            "border:4px solid #00f;border-left-color:rgba(255,0,0,0)");
      Check ("a transparent edge", 11, 30, White);
      Check ("beside an opaque one", 40, 11, (0, 0, 255));

      Draw ("10px", "60px",
            "border:4px solid #00f;border-left:6px solid #f00;background:#0f0");
      Check ("opaque, the corner is the left edge's", 15, 10, (255, 0, 0));
      Check ("the top edge", 16, 13, (0, 0, 255));
      Check ("the background", 16, 14, (0, 255, 0));
      Check ("the right edge", 66, 30, (0, 0, 255));
      Check ("past the box", 70, 30, White);

      Draw ("10px", "60px",
            "border:8px solid #00f;border-left:0.4px solid #f00;background:#0f0");
      Check ("a thin left edge keeps the corner", 10, 12, (255, 0, 0));
      Check ("beside it", 11, 12, (0, 0, 255));

      --  Outside the box, whose background would hide it within
      Draw ("10px", "60px", "outline:0.4px solid #00f;background:#0f0");
      Check_Row ("a thin outline, above the box", 9, 9, 70, (0, 0, 255));
      Check_Row ("and below it", 50, 9, 70, (0, 0, 255));
      Check ("left of it", 9, 30, (0, 0, 255));
      Check ("right of it", 70, 30, (0, 0, 255));
      Check ("in the box", 69, 30, (0, 255, 0));
      Draw ("10px", "60px", "outline:0.4px solid rgba(0,0,255,.5);background:#0f0");
      Check_Row ("translucent, above the box", 9, 9, 70, Half_Blue);
      Check_Row ("and below it", 50, 9, 70, Half_Blue);
      Check ("right of it", 70, 30, Half_Blue);
      Draw ("10px", "60px", "outline:1.3px solid #00f;background:#0f0");
      Check ("1.3 pixels, right of the box", 70, 30, (0, 0, 255));
      Check ("in the box", 69, 30, (0, 255, 0));
      Destroy (Win);
   end Test_Square_Borders;

   --  Boxes past where a Float holds every whole number: the work done is
   --  a few rows a corner, wherever the box lies.
   procedure Test_Far_Borders is
      package HV renames Adi.Widget.Html_View;
      use type Ada.Calendar.Time;
      Win : Window_Handle := Create_Window_Handle ("Far", (360.0, 200.0));
      Doc : constant HV.Html_View_Handle := HV.Create_Handle;

      procedure Draw (What, Box : String) is
         Start : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      begin
         HV.Set_HTML
           (Doc,
            "<body style='margin:0;background:#fff'>"
            & "<div style='position:absolute;box-sizing:border-box;" & Box
            & "border-style:solid;border-color:rgba(0,0,255,.5);"
            & "border-left-color:rgba(255,0,0,.5)'></div>");
         Render (Win);
         Assert (Ada.Calendar.Clock - Start < Hang_Guard,
                 What & " is drawn within the hang guard");
      end Draw;
   begin
      Section ("borders of boxes far off the window");
      Set_Root (Win, HV."+" (Doc));
      Connect_Post_Render (Win, Take_Shot'Unrestricted_Access);
      Draw ("far above", "left:10px;top:-20000000px;width:60px;height:20000060px;border-width:2px;");
      Check ("its bottom edge", 40, 59, Half_Blue);
      Check ("its left edge", 10, 30, Half_Red);
      Check ("inside it", 40, 30, White);
      Draw ("far left", "left:-20000000px;top:10px;width:20000060px;height:40px;border-width:2px;");
      Check ("its top edge", 30, 10, Half_Blue);
      Check ("its right edge", 59, 30, Half_Blue);
      Draw ("far down", "left:10px;top:10px;width:60px;height:33000000px;border-width:2px;");
      Check ("its top edge", 40, 11, Half_Blue);
      Draw ("far right", "left:10px;top:10px;width:33000000px;height:40px;border-width:2px;");
      Check ("its left edge", 10, 30, Half_Red);
      Draw ("both ways", "left:-20000000px;top:-20000000px;width:20000060px;height:20000060px;border-width:2px;");
      Check ("its bottom edge", 30, 59, Half_Blue);
      Draw ("off the window", "left:-20000000px;top:-20000000px;width:60px;height:40px;border-width:3px;");
      Draw ("thick, far above", "left:10px;top:-20000000px;width:60px;height:20000060px;border-width:12px;");
      Check ("its bottom edge", 40, 50, Half_Blue);
      Draw ("a border as wide as they come", "left:-100px;top:-100px;border-width:30000000px;width:0;height:0;");
      Draw ("between pixels", "left:10.5px;top:-20000000px;width:60.5px;height:20000060px;border-width:2px;");
      Destroy (Win);
   end Test_Far_Borders;

begin
   Start_Suite ("Window First Frame Test");
   App.Init;
   for Kind in Creation_Kind loop
      Check_First_Frame (Kind);
   end loop;
   Test_Translucent_Panel;
   Test_Square_Borders;
   Test_Far_Borders;
   Finish;
end Window_First_Frame_Test;
