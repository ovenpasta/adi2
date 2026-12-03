--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Environment_Variables;
with Ada.Exceptions;          use Ada.Exceptions;
with Interfaces.C;            use Interfaces.C;
with Adi.Core;                use Adi.Core;
with Adi.CSS_Styles;          use Adi.CSS_Styles;
with Adi.SDL;                 use Adi.SDL;
with Adi.SDL.Render;          use Adi.SDL.Render;
with Adi.SDL.Surface;         use Adi.SDL.Surface;
with Adi.SDL.TTF;
with Adi.Widget;              use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Label;
with Adi.Widget_Styles;       use Adi.Widget_Styles;
with Adi.Window;
with Test_Support;            use Test_Support;

--  What a widget keeps of the window that drew it, and how a window's
--  trees end. Text is checked by the pixels each window draws.
procedure Window_Lifetime_Test is

   use Adi.Widget.Box;
   use Adi.Widget.Label;

   Win_W : constant := 240;
   Win_H : constant := 60;

   Ready : Boolean := False;

   procedure Init_SDL is
      Ok : Adi.SDL.C_bool;
   begin
      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Ok := SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS);
      Ready := Boolean (Ok);
      Assert (Ready, "SDL_Init(video|events) should succeed");
      if Ready then
         Ok := Adi.SDL.TTF.TTF_Init;
         Ready := Boolean (Ok);
         Assert (Ready, "TTF_Init should succeed");
      end if;
   end Init_SDL;

   --  SDL invalidates the back buffer at present, so the frame is read
   --  from the post-render callback, which runs just before it.
   Captured : SDL_Surface_Ptr := null;

   procedure Capture_Frame
     (Win      : Adi.Window.Window_Handle;
      Renderer : SDL_Renderer_Ptr)
   is
      pragma Unreferenced (Win);
   begin
      if Captured /= null then
         SDL_DestroySurface (Captured);
      end if;
      Captured := SDL_RenderReadPixels (Renderer, Rect => null);
   end Capture_Frame;

   --  Pixels lit up in the last frame drawn: text is white on black.
   function Ink return Natural is
      R, G, B, A : aliased Uint8;
      Count : Natural := 0;
   begin
      if Captured = null then
         return 0;
      end if;
      for Y in 0 .. Integer (Captured.h) - 1 loop
         for X in 0 .. Integer (Captured.w) - 1 loop
            if Boolean
                 (SDL_ReadSurfacePixel
                    (Captured, int (X), int (Y),
                     R'Access, G'Access, B'Access, A'Access))
              and then Natural (R) + Natural (G) + Natural (B) > 120
            then
               Count := Count + 1;
            end if;
         end loop;
      end loop;
      SDL_DestroySurface (Captured);
      Captured := null;
      return Count;
   end Ink;

   --  A window with a black root of its own.
   function New_Window
     (Root : out Widget_Handle) return Adi.Window.Window_Handle
   is
      W : constant Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle
          ("Window Lifetime", (Pixel_Type (Win_W), Pixel_Type (Win_H)));
      Box : constant Box_Handle := Adi.Widget.Box.Create_Handle;
      Rules : constant Style_Rules :=
        (Display          => Set (Flex),
         Flex_Direction   => Set (Adi.CSS_Styles.Column),
         Background_Color => Set_Bg (RGB (0, 0, 0)),
         others           => <>);
   begin
      Root := +Box;
      Set_Part_Style (Root, Main_Part, From (Rules).Build);
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, Root);
      Adi.Window.Connect_Post_Render (W, Capture_Frame'Unrestricted_Access);
      return W;
   end New_Window;

   function New_Label return Widget_Handle is
      L : constant Widget_Handle :=
        +Adi.Widget.Label.Create_Handle ("Hello");
      Rules : constant Style_Rules :=
        (Color     => Set (RGB (255, 255, 255)),
         Font_Size => Set_Font (Px (20.0)),
         others    => <>);
   begin
      Set_Part_Style (L, Label_Part, From (Rules).Build);
      return L;
   end New_Label;

   --  A frame drawn whether or not anything changed.
   function Drawn_Ink (W : Adi.Window.Window_Handle) return Natural is
   begin
      Adi.Window.Request_Redraw (W);
      Adi.Window.Render (W);
      return Ink;
   end Drawn_Ink;

   ---------------------------------------------------------------- text

   procedure Test_Text_Outlives_Its_Window is
      Root_A, Root_B : Widget_Handle;
      A : Adi.Window.Window_Handle := New_Window (Root_A);
      L : Widget_Handle := New_Label;
      B : Adi.Window.Window_Handle;
   begin
      Section ("a widget outlives the window that drew its text");
      Add_Child (Root_A, L);
      Assert (Drawn_Ink (A) > 0, "the label draws in its first window");

      Remove_Child (Root_A, L);
      Adi.Window.Destroy (A);
      Adi.Window.Pump_Window_Store;
      Assert (Is_Valid (L), "the label outlives the window");

      B := New_Window (Root_B);
      Add_Child (Root_B, L);
      Assert (Drawn_Ink (B) > 0,
              "the label draws in a window made after the first went");

      Remove_Child (Root_B, L);
      Adi.Window.Destroy (B);
      Adi.Window.Pump_Window_Store;
      Destroy (L);
      Pump_Widget_Store;
      Assert (not Is_Valid (L), "the label is destroyed after both windows");
   exception
      when E : others =>
         Assert (False, "unexpected " & Exception_Information (E));
   end Test_Text_Outlives_Its_Window;

   procedure Test_Text_Moves_Between_Windows is
      Root_A, Root_B : Widget_Handle;
      A : Adi.Window.Window_Handle := New_Window (Root_A);
      B : Adi.Window.Window_Handle := New_Window (Root_B);
      L : Widget_Handle := New_Label;
   begin
      Section ("text moved to another window draws there");
      Add_Child (Root_A, L);
      Assert (Drawn_Ink (A) > 0, "the label draws in the first window");

      Add_Child (Root_B, L);
      Assert (Drawn_Ink (B) > 0, "moved, it draws in the second window");
      Assert (Drawn_Ink (A) = 0, "and no longer in the first");

      Add_Child (Root_A, L);
      Assert (Drawn_Ink (A) > 0, "moved back, it draws in the first again");
      Assert (Drawn_Ink (B) = 0, "and no longer in the second");

      Add_Child (Root_B, L);
      Assert (Drawn_Ink (B) > 0, "moved once more, it draws in the second");
      Adi.Window.Destroy (A);
      Adi.Window.Pump_Window_Store;
      Assert (Drawn_Ink (B) > 0,
              "the window that drew it before gone, it still draws");

      Adi.Window.Destroy (B);
      Adi.Window.Pump_Window_Store;
      Assert (not Is_Valid (L), "the label goes with the window holding it");
   exception
      when E : others =>
         Assert (False, "unexpected " & Exception_Information (E));
   end Test_Text_Moves_Between_Windows;

   --  The text item of a drawn label, to copy into another widget, in
   --  the label's style.
   function Drawn_Text_Item (L : Widget_Handle) return Item is
   begin
      for I in 1 .. Item_Count (L) loop
         if Get_Item (L, I).Kind = Text_Item then
            declare
               It : Item := Get_Item (L, I);
            begin
               It.Geometry := (0.0, 0.0, 200.0, 30.0);
               It.Has_Style_Override := True;
               It.Style_Override := It.Computed_Style;
               return It;
            end;
         end if;
      end loop;
      Assert (False, "the label has a text item");
      return (others => <>);
   end Drawn_Text_Item;

   procedure Test_Copied_Item_Makes_Its_Own_Text is
      Root : Widget_Handle;
      W    : Adi.Window.Window_Handle := New_Window (Root);
      L    : Widget_Handle := New_Label;
      M    : Widget_Handle := New_Label;
      K    : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      N    : Natural;
   begin
      Section ("an item copied from a drawn one makes its own text");
      Add_Child (Root, L);
      Add_Child (Root, K);
      Assert (Drawn_Ink (W) > 0, "the label draws");

      declare
         R : constant Widget_Ref := Borrow (K);
      begin
         Add_Item (R.Ptr.all, Drawn_Text_Item (L));
         N := Item_Count (R.Ptr.all);
      end;
      Destroy (L);
      Pump_Widget_Store;
      Mark_Render_Dirty (K);
      Assert (Drawn_Ink (W) > 0,
              "a copy added with Add_Item draws after its source went");

      Add_Child (Root, M);
      Assert (Drawn_Ink (W) > 0, "a second label draws");

      declare
         R : constant Widget_Ref := Borrow (K);
      begin
         Update_Item (R.Ptr.all, N, Drawn_Text_Item (M));
      end;
      Destroy (M);
      Pump_Widget_Store;
      Mark_Render_Dirty (K);
      Assert (Drawn_Ink (W) > 0,
              "a copy written with Update_Item draws after its source went");

      Adi.Window.Destroy (W);
      Adi.Window.Pump_Window_Store;
   exception
      when E : others =>
         Assert (False, "unexpected " & Exception_Information (E));
   end Test_Copied_Item_Makes_Its_Own_Text;

begin
   Start_Suite ("Window Lifetime Test");
   Init_SDL;
   if Ready then
      Test_Text_Outlives_Its_Window;
      Test_Text_Moves_Between_Windows;
      Test_Copied_Item_Makes_Its_Own_Text;
   end if;
   if Captured /= null then
      SDL_DestroySurface (Captured);
   end if;
   Finish;
end Window_Lifetime_Test;
