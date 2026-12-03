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
with Adi.Widget.List_Box;
with Adi.Widget.Stack;
with Adi.Widget_Styles;       use Adi.Widget_Styles;
with Adi.Window;
with Test_Support;            use Test_Support;

--  What a widget keeps of the window that drew it, and how a window's
--  trees end. Text is checked by the pixels each window draws.
procedure Window_Lifetime_Test is

   use Adi.Widget.Box;
   use Adi.Widget.Label;

   type Page is (P1, P2);
   package Stacks is new Adi.Widget.Stack (Page);
   package Lists is new Adi.Widget.List_Box (Label_Widget);
   use Stacks, Lists;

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
   ------------------------------------------------- roots, overlays, children

   --  Every way of making Top a child of a fresh container raises
   --  Program_Error and leaves both as they were; a list takes labels
   --  only.
   procedure Check_No_Child
     (Top : Widget_Handle; What : String; Label : Boolean) is
      B : constant Box_Handle := Adi.Widget.Box.Create_Handle;
      S : constant Stack_Handle := Stacks.Create_Handle;
      L : constant List_Box_Handle := Lists.Create_Handle;

      function Refused (Kind : String) return Boolean is
      begin
         Assert (Get_Parent_Handle (Top) = Null_Handle,
                 What & " has no parent after " & Kind);
         return Child_Count (+B) = 0 and then Child_Count (+S) = 0
           and then Child_Count (+L) = 0;
      end Refused;
   begin
      begin
         Add_Child (+B, Top);
         Assert (False, What & ": Add_Child accepted");
      exception
         when Program_Error =>
            Assert (Refused ("Add_Child"), What & ": Add_Child leaves the tree");
      end;
      begin
         Adi.Widget.Box.Add_Child (B, Top);
         Assert (False, What & ": Box.Add_Child accepted");
      exception
         when Program_Error =>
            Assert (Refused ("Box.Add_Child"),
                    What & ": Box.Add_Child leaves the tree");
      end;
      begin
         Set_Parent (Top, +B);
         Assert (False, What & ": Set_Parent accepted");
      exception
         when Program_Error =>
            Assert (Refused ("Set_Parent"), What & ": Set_Parent leaves the tree");
      end;
      begin
         Add_Page (S, P1, Top);
         Assert (False, What & ": Stack.Add_Page accepted");
      exception
         when Program_Error =>
            Assert (Refused ("Add_Page") and then Get_Page_Handle (S, P1) = Null_Handle,
                    What & ": Stack.Add_Page leaves the stack");
      end;
      if Label then
         begin
            Append_Row (L, Top);
            Assert (False, What & ": List_Box.Append_Row accepted");
         exception
            when Program_Error =>
               Assert (Refused ("Append_Row") and then Row_Count (L) = 0,
                       What & ": List_Box.Append_Row leaves the list");
         end;
      end if;
   end Check_No_Child;

   procedure Test_Top_Is_No_Child is
      Root : Widget_Handle;
      W    : Adi.Window.Window_Handle := New_Window (Root);
      O    : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("O");
      P    : constant Box_Handle := Adi.Widget.Box.Create_Handle;
      Old  : constant Widget_Handle := Root;
      New_Root : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
   begin
      Section ("a window's root or overlay is no child");
      Adi.Window.Add_Overlay (W, O);
      Check_No_Child (O, "an overlay", Label => True);
      Check_No_Child (Root, "a root", Label => False);
      Assert (Adi.Window.Has_Overlay (W, O), "the overlay stays one");
      Assert (Adi.Window.Get_Root_Handle (W) = Root, "the root stays the root");

      Adi.Window.Remove_Overlay (W, O);
      Add_Child (+P, O);
      Assert (Get_Parent_Handle (O) = +P, "an overlay removed can be a child");

      Adi.Window.Set_Root (W, New_Root);
      Add_Child (+P, Old);
      Assert (Get_Parent_Handle (Old) = +P, "a root replaced can be a child");

      Adi.Window.Destroy (W);
      Adi.Window.Pump_Window_Store;
      Add_Child (+P, +Adi.Widget.Box.Create_Handle);
      Assert (Child_Count (+P) = 3, "a parentless widget is a child as before");
      declare
         PH : Widget_Handle := +P;
      begin
         Destroy (PH);
      end;
      Pump_Widget_Store;
   exception
      when E : others =>
         Assert (False, "unexpected " & Exception_Information (E));
   end Test_Top_Is_No_Child;

   procedure Test_Child_Is_No_Top is
      Root : Widget_Handle;
      W    : Adi.Window.Window_Handle := New_Window (Root);
      P    : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      C    : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
   begin
      Section ("a child is no window's root or overlay");
      Add_Child (P, C);
      begin
         Adi.Window.Set_Root (W, C);
         Assert (False, "Set_Root of a child accepted");
      exception
         when Program_Error =>
            Assert (Adi.Window.Get_Root_Handle (W) = Root
                    and then Get_Parent_Handle (C) = P,
                    "Set_Root of a child leaves the root and the child");
      end;
      begin
         Adi.Window.Add_Overlay (W, C);
         Assert (False, "Add_Overlay of a child accepted");
      exception
         when Program_Error =>
            Assert (Adi.Window.Overlay_Count (W) = 0
                    and then Get_Parent_Handle (C) = P,
                    "Add_Overlay of a child leaves the overlays and the child");
      end;
      Assert (Adi.Window.Get_Root_Handle (W) = Root,
              "a refused overlay leaves the root");

      Remove_Child (P, C);
      Adi.Window.Add_Overlay (W, C);
      Assert (Adi.Window.Has_Overlay (W, C), "taken out, it can be an overlay");
      Adi.Window.Remove_Overlay (W, C);
      Adi.Window.Set_Root (W, C);
      Assert (Adi.Window.Get_Root_Handle (W) = C, "and a root");

      Adi.Window.Destroy (W);
      Adi.Window.Pump_Window_Store;
      declare
         PH : Widget_Handle := P;
         RH : Widget_Handle := Root;
      begin
         Destroy (PH);
         Destroy (RH);
      end;
      Pump_Widget_Store;
   exception
      when E : others =>
         Assert (False, "unexpected " & Exception_Information (E));
   end Test_Child_Is_No_Top;

   --  Whether Op raised Program_Error.
   generic
      with procedure Op;
   function Refuses return Boolean;
   function Refuses return Boolean is
   begin
      Op;
      return False;
   exception
      when Program_Error =>
         return True;
   end Refuses;

   procedure Test_One_Place is
      R1, R2 : Widget_Handle;
      W1 : Adi.Window.Window_Handle := New_Window (R1);
      W2 : Adi.Window.Window_Handle := New_Window (R2);
      O  : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      O2 : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      P  : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Wrapper : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;

      procedure Root_Of_Two is
      begin
         Adi.Window.Set_Root (W2, R1);
      end Root_Of_Two;
      procedure Root_As_Own_Overlay is
      begin
         Adi.Window.Add_Overlay (W1, R1);
      end Root_As_Own_Overlay;
      procedure Root_As_Other_Overlay is
      begin
         Adi.Window.Add_Overlay (W2, R1);
      end Root_As_Other_Overlay;
      procedure Overlay_Of_Two is
      begin
         Adi.Window.Add_Overlay (W2, O);
      end Overlay_Of_Two;
      procedure Overlay_As_Own_Root is
      begin
         Adi.Window.Set_Root (W1, O);
      end Overlay_As_Own_Root;
      procedure Overlay_As_Other_Root is
      begin
         Adi.Window.Set_Root (W2, O);
      end Overlay_As_Other_Root;

      function R_Root_Of_Two is new Refuses (Root_Of_Two);
      function R_Root_As_Own_Overlay is new Refuses (Root_As_Own_Overlay);
      function R_Root_As_Other_Overlay is new Refuses (Root_As_Other_Overlay);
      function R_Overlay_Of_Two is new Refuses (Overlay_Of_Two);
      function R_Overlay_As_Own_Root is new Refuses (Overlay_As_Own_Root);
      function R_Overlay_As_Other_Root is new Refuses (Overlay_As_Other_Root);

      function Unchanged return Boolean is
        (Adi.Window.Get_Root_Handle (W1) = R1
         and then Adi.Window.Get_Root_Handle (W2) = R2
         and then Adi.Window.Overlay_Count (W1) = 1
         and then Adi.Window.Has_Overlay (W1, O)
         and then Adi.Window.Overlay_Count (W2) = 0);
   begin
      Section ("a widget has one place");
      Adi.Window.Add_Overlay (W1, O);
      Assert (R_Root_Of_Two and then Unchanged, "a root is no other window's root");
      Assert (R_Root_As_Own_Overlay and then Unchanged,
              "a root is no overlay of its window");
      Assert (R_Root_As_Other_Overlay and then Unchanged,
              "a root is no overlay of another window");
      Assert (R_Overlay_Of_Two and then Unchanged,
              "an overlay is no other window's overlay");
      Assert (R_Overlay_As_Own_Root and then Unchanged,
              "an overlay is no root of its window");
      Assert (R_Overlay_As_Other_Root and then Unchanged,
              "an overlay is no root of another window");

      Adi.Window.Set_Root (W1, R1);
      Adi.Window.Add_Overlay (W1, O2);
      Adi.Window.Add_Overlay (W1, O);
      Assert (Adi.Window.Get_Root_Handle (W1) = R1
              and then Adi.Window.Get_Overlay_Handle (W1, 2) = O,
              "the same root again, and an overlay again, which goes last");

      Adi.Window.Clear_Overlays (W1);
      Add_Child (P, O2);
      Assert (Get_Parent_Handle (O2) = P, "an overlay cleared can be a child");
      Adi.Window.Add_Overlay (W2, O);
      Assert (Adi.Window.Has_Overlay (W2, O),
              "and one of them another window's overlay");

      Adi.Window.Set_Root (W1, Wrapper);
      Add_Child (Wrapper, R1);
      Assert (Get_Parent_Handle (R1) = Wrapper,
              "a root wrapped once the wrapper is the root");

      Adi.Window.Destroy (W1);
      Adi.Window.Destroy (W2);
      Adi.Window.Pump_Window_Store;
      Assert (not Is_Valid (R1) and then not Is_Valid (O),
              "each goes with the window holding it");
      declare
         PH : Widget_Handle := P;
      begin
         Destroy (PH);
      end;
   exception
      when E : others =>
         Assert (False, "unexpected " & Exception_Information (E));
   end Test_One_Place;

begin
   Start_Suite ("Window Lifetime Test");
   Init_SDL;
   if Ready then
      Test_Text_Outlives_Its_Window;
      Test_Text_Moves_Between_Windows;
      Test_Copied_Item_Makes_Its_Own_Text;
      Test_Top_Is_No_Child;
      Test_Child_Is_No_Top;
      Test_One_Place;
   end if;
   if Captured /= null then
      SDL_DestroySurface (Captured);
   end if;
   Finish;
end Window_Lifetime_Test;
