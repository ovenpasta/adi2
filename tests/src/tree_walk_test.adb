pragma Ada_2022;

with Ada.Environment_Variables;
with Ada.Exceptions;
with Adi.Core;            use Adi.Core;
with Adi.Render;
with Adi.SDL;             use Adi.SDL;
with Adi.SDL.PixelFormat; use Adi.SDL.PixelFormat;
with Adi.SDL.Render;      use Adi.SDL.Render;
with Adi.SDL.Surface;     use Adi.SDL.Surface;
with Adi.SDL.TTF;
with Adi.Widget;          use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Dialog;
with Adi.Widget.Value_Input;
with Adi.Widget_Styles;
with Adi.Window;          use Adi.Window;
with Test_Support;        use Test_Support;
with Tree_Walk_Widgets;   use Tree_Walk_Widgets;

--  Callbacks changing the widget tree under its walks. Under the update
--  walk they may remove and re-add children, and a walk that starts
--  again too often finishes in later frames, two levels down and
--  through a window. Under layout and drawing they may not: Destroy and
--  Remove_Child raise Tree_Busy, the tree left as it was. A tick and a
--  focus change may close overlays; a focus change may move the focus
--  or destroy the widget losing it.

procedure Tree_Walk_Test is

   package VI is new Adi.Widget.Value_Input (Float);
   package DL renames Adi.Widget.Dialog;

   function "+" (H : Hooks.Handle) return Widget_Handle renames Hooks."+";
   function "+" (H : VI.Value_Input_Handle) return Widget_Handle renames VI."+";

   function New_Box return Widget_Handle is
     (Adi.Widget.Box.To_Widget_Handle (Adi.Widget.Box.Create_Handle));

   function Image (E : Ada.Exceptions.Exception_Occurrence) return String is
     (Ada.Exceptions.Exception_Name (E) & " " & Ada.Exceptions.Exception_Message (E));

   procedure Set (H : Hooks.Handle; Build, Tick, Measure, Draw, Lay : Action := null) is
      R : constant Hooks.Ref := Hooks.Borrow (H);
   begin
      R.On_Build := Build;
      R.On_Tick_Do := Tick;
      R.On_Measure := Measure;
      R.On_Draw := Draw;
      R.On_Layout := Lay;
   end Set;

   function Builds (H : Hooks.Handle) return Natural is
     (if Hooks.Is_Valid (H) then Hooks.Borrow (H).Builds else 0);

   ---------------------------------------------------------------------
   --  Each child, built the first time, takes a spare sibling out and
   --  puts it back: every child's update starts the walk again.
   ---------------------------------------------------------------------

   Churn_Parent, Spare : Widget_Handle;

   procedure Churn (Self : Widget_Handle) is
   begin
      if Hooks.Borrow (Hooks.Try_As (Self)).Builds = 1 then
         Remove_Child (Churn_Parent, Spare);
         Add_Child (Churn_Parent, Spare);
      end if;
   end Churn;

   generic
      Count : Positive;
   package Churners is
      Kids : array (1 .. Count) of Hooks.Handle;
      procedure Make (Under : Widget_Handle);
      function Built return Natural;
   end Churners;

   package body Churners is
      procedure Make (Under : Widget_Handle) is
      begin
         Churn_Parent := Under;
         Spare := New_Box;
         for I in Kids'Range loop
            Kids (I) := Hooks.New_Widget;
            Set (Kids (I), Build => Churn'Unrestricted_Access);
            Add_Child (Under, +Kids (I));
         end loop;
         Add_Child (Under, Spare);
      end Make;

      function Built return Natural is
         N : Natural := 0;
      begin
         for K of Kids loop
            if Builds (K) > 0 then
               N := N + 1;
            end if;
         end loop;
         return N;
      end Built;
   end Churners;

   procedure Test_Restart_Cap is
      package C is new Churners (100);
      R, A, P : Widget_Handle;
      Frames  : Natural := 0;
   begin
      Section ("an update walk past Max_Update_Restarts, two levels down");
      R := New_Box;
      A := New_Box;
      P := New_Box;
      Set_Geometry (R, (0.0, 0.0, 300.0, 300.0));
      Add_Child (R, A);
      Add_Child (A, P);
      C.Make (P);
      Adi.Widget.Update (R);
      Assert (C.Built < 100 and then Is_Dirty (R) and then Is_Dirty (A) and then Is_Dirty (P),
              "the first update stops past the limit, the widgets above left dirty:"
              & C.Built'Image);
      while C.Built < 100 and then Frames < 10 loop
         Adi.Widget.Update (R);
         Frames := Frames + 1;
      end loop;
      Assert (C.Built = 100 and then not Is_Dirty (R),
              "later updates finish them all:" & C.Built'Image & " in" & Frames'Image);
   end Test_Restart_Cap;

   Win : Window_Handle;

   procedure Test_Restart_Cap_Window is
      package C is new Churners (300);
      A, P : Widget_Handle;
   begin
      Section ("an update walk past Max_Update_Restarts, through a window");
      Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
      A := New_Box;
      P := New_Box;
      Set_Root (Win, A);
      Add_Child (A, P);
      C.Make (P);
      for Frame in 1 .. 10 loop
         Adi.Window.Render (Win);
         exit when C.Built = 300;
      end loop;
      Assert (C.Built = 300, "the window's later frames finish them all:" & C.Built'Image);
      Destroy (Win);
   end Test_Restart_Cap_Window;

   ---------------------------------------------------------------------
   --  Layout and drawing: the tree may not change.
   ---------------------------------------------------------------------

   Raised_Busy : Boolean := False;

   procedure Destroy_Self (Self : Widget_Handle) is
      W : Widget_Handle := Self;
   begin
      Destroy (W);
   exception
      when Tree_Busy =>
         Raised_Busy := True;
         raise;
   end Destroy_Self;

   procedure Test_Layout_Refusal is
      R  : constant Widget_Handle := New_Box;
      H1 : constant Hooks.Handle := Hooks.New_Widget;
      H2 : constant Widget_Handle := New_Box;
      Got_Busy : Boolean := False;
   begin
      Section ("destroying a widget while a window lays it out");
      Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
      Set_Root (Win, R);
      Add_Child (R, +H1);
      Add_Child (R, H2);
      Set (H1, Measure => Destroy_Self'Unrestricted_Access);
      Raised_Busy := False;
      begin
         Adi.Window.Render (Win);
      exception
         when Tree_Busy =>
            Got_Busy := True;
      end;
      Assert (Raised_Busy and then Got_Busy, "Destroy raises Tree_Busy");
      Assert (Hooks.Is_Valid (H1) and then Child_Count (R) = 2 and then not Tree_Is_Busy (R),
              "the tree is as it was");
      Set (H1);
      declare
         W : Widget_Handle := +H1;
      begin
         Destroy (W);
         Assert (not Hooks.Is_Valid (H1) and then Child_Count (R) = 1,
                 "and the widget is destroyed afterwards");
      end;
      Mark_Dirty (R);
      Adi.Window.Render (Win);
      Destroy (Win);
   exception
      when E : others =>
         Assert (False, "layout refusal: " & Image (E));
   end Test_Layout_Refusal;

   procedure Test_Render_Refusal is
      Canvas   : constant SDL_Surface_Ptr := SDL_CreateSurface (64, 64, SDL_PIXELFORMAT_RGBA32);
      Renderer : constant SDL_Renderer_Ptr := SDL_CreateSoftwareRenderer (Canvas);
      Ctx      : Adi.Render.Render_Context;
      R        : constant Widget_Handle := New_Box;
      H1       : constant Hooks.Handle := Hooks.New_Widget;
      Got_Busy : Boolean := False;
   begin
      Section ("destroying a widget while drawing");
      Adi.Render.Create (Ctx, Renderer);
      Set_Geometry (R, (0.0, 0.0, 64.0, 64.0));
      Add_Child (R, +H1);
      Set_Geometry (+H1, (0.0, 0.0, 32.0, 32.0));
      Adi.Widget.Update (R);
      Set (H1, Draw => Destroy_Self'Unrestricted_Access);
      Raised_Busy := False;
      begin
         Render_Tree (R, Ctx);
      exception
         when Tree_Busy =>
            Got_Busy := True;
      end;
      Assert (Raised_Busy and then Got_Busy, "Destroy raises Tree_Busy");
      Assert (Hooks.Is_Valid (H1) and then Child_Count (R) = 1
              and then not Boolean (SDL_RenderClipEnabled (Renderer)),
              "the tree and the renderer are as they were");
      Set (H1);
      declare
         W : Widget_Handle := +H1;
      begin
         Destroy (W);
         Assert (Child_Count (R) = 0, "and the widget is destroyed afterwards");
      end;
      Render_Tree (R, Ctx);
      Adi.Render.Destroy (Ctx);
      SDL_DestroyRenderer (Renderer);
      SDL_DestroySurface (Canvas);
   exception
      when E : others =>
         Assert (False, "render refusal: " & Image (E));
   end Test_Render_Refusal;

   --  A walk started below the top of a tree: its root's ancestors may
   --  not go either. One in an overlay: no tree of the window may change,
   --  refused before focus or anything else is touched.
   Target  : Widget_Handle;
   Refused : Boolean := False;

   procedure Kill_Target (Self : Widget_Handle) is
      pragma Unreferenced (Self);
      T : Widget_Handle := Target;
   begin
      if Is_Valid (T) then
         Destroy (T);
      end if;
   exception
      when Tree_Busy =>
         Refused := True;
   end Kill_Target;

   procedure Test_Walk_Root_Ancestors is
      R : constant Widget_Handle := New_Box;
      S : constant Widget_Handle := New_Box;
      X : constant Widget_Handle := New_Box;
      K : constant Hooks.Handle := Hooks.New_Widget;
   begin
      Section ("a walk below the top of its tree");
      Add_Child (R, S);
      Add_Child (S, X);
      Add_Child (X, +K);
      Set_Geometry (R, (0.0, 0.0, 300.0, 300.0));
      Set_Geometry (S, (0.0, 0.0, 300.0, 300.0));
      Adi.Widget.Update (R);
      Target := R;
      Refused := False;
      Set (K, Lay => Kill_Target'Unrestricted_Access);
      Mark_Dirty (+K);
      Layout_Tree (S);
      Assert (Refused and then Is_Valid (R) and then Is_Valid (S) and then Child_Count (R) = 1,
              "destroying the walk root's ancestor raises Tree_Busy, the tree kept");
      Assert (not Tree_Is_Busy (R) and then not Tree_Is_Busy (S), "and the walk is over");
      Set (K);
      declare
         W : Widget_Handle := R;
      begin
         Destroy (W);
         Assert (not Is_Valid (S), "and the tree is destroyed afterwards");
      end;
   exception
      when E : others =>
         Assert (False, "walk root ancestors: " & Image (E));
   end Test_Walk_Root_Ancestors;

   procedure Test_Window_Trees is
      R  : constant Widget_Handle := New_Box;
      V  : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
      OK : constant Hooks.Handle := Hooks.New_Widget;
   begin
      Section ("a window's walk of one tree, a destroy in another");
      Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
      Set_Root (Win, R);
      Add_Child (R, +V);
      Set_Geometry (+OK, (0.0, 0.0, 200.0, 100.0));
      Add_Overlay (Win, +OK);
      Adi.Window.Render (Win);
      Set_Focus (Win, +V);
      Target := +V;
      Refused := False;
      Set (OK, Lay => Kill_Target'Unrestricted_Access);
      Mark_Dirty (+OK);
      Adi.Window.Render (Win);
      Assert (Refused and then VI.Is_Valid (V)
              and then Get_Focus_Handle (Win) = +V
              and then Get_Parent_Handle (+V) = R,
              "laying out an overlay: refused before focus or the tree changed");
      Set (OK, Draw => Kill_Target'Unrestricted_Access);
      Refused := False;
      Mark_Render_Dirty (+OK);
      Adi.Window.Render (Win);
      Assert (Refused and then VI.Is_Valid (V) and then Get_Focus_Handle (Win) = +V,
              "drawing an overlay: the same");
      Set (OK);
      declare
         W : Widget_Handle := +V;
      begin
         Destroy (W);
         Assert (not VI.Is_Valid (V), "and the widget is destroyed afterwards");
      end;
      Destroy (Win);
   exception
      when E : others =>
         Assert (False, "window trees: " & Image (E));
   end Test_Window_Trees;

   ---------------------------------------------------------------------
   --  Overlays closed from a tick and from a focus change.
   ---------------------------------------------------------------------

   Doomed : Widget_Handle;

   procedure Close_Doomed (Self : Widget_Handle) is
      pragma Unreferenced (Self);
   begin
      if Is_Valid (Doomed) then
         Remove_Overlay (Win, Doomed);
         Doomed := Null_Handle;
      end if;
   end Close_Doomed;

   procedure Close_On_Value (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (W, Value);
   begin
      Close_Doomed (Null_Handle);
   end Close_On_Value;

   procedure Test_Overlays is
      O1 : constant Hooks.Handle := Hooks.New_Widget;
      O2 : constant Widget_Handle := New_Box;
   begin
      Section ("overlays closed from a tick and a focus change");
      Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
      Set_Root (Win, New_Box);
      Add_Overlay (Win, +O1);
      Add_Overlay (Win, O2);
      Adi.Window.Render (Win);
      Doomed := +O1;
      Set (O1, Tick => Close_Doomed'Unrestricted_Access);
      begin
         Tick (Win, 0.016);
         Assert (Overlay_Count (Win) = 1, "an overlay's tick closes it");
      exception
         when E : others =>
            Assert (False, "tick closing an overlay: " & Image (E));
      end;
      Destroy (Win);

      declare
         P1 : constant Widget_Handle := New_Box;
         P2 : constant Widget_Handle := New_Box;
         V  : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
      begin
         Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
         Set_Root (Win, New_Box);
         Add_Child (P1, +V);
         Set_Geometry (P1, (0.0, 0.0, 200.0, 100.0));
         Add_Overlay (Win, P1);
         Add_Overlay (Win, P2);
         Adi.Window.Render (Win);
         Set_Focus (Win, +V);
         Doomed := P2;
         VI.Connect_Value_Changed (V, Close_On_Value'Unrestricted_Access);
         Clear_Overlays (Win);
         Assert (Overlay_Count (Win) = 0,
                 "clearing overlays while focus leaving one closes another");
      exception
         when E : others =>
            Assert (False, "clearing overlays: " & Image (E));
      end;
      Destroy (Win);
   end Test_Overlays;

   ---------------------------------------------------------------------
   --  Measuring through a handle: a container's loop over its children
   --  is a walk, so a callback below may not change the tree; a widget
   --  measured on its own may destroy itself.
   ---------------------------------------------------------------------

   procedure Test_Handle_Measure is
      B : constant Widget_Handle := New_Box;
      K : constant Hooks.Handle := Hooks.New_Widget;
      M : Size_2D;
   begin
      Section ("a measure through a handle, a callback below changing the tree");
      Add_Child (B, +K);
      Add_Child (B, New_Box);
      Set_Geometry (B, (0.0, 0.0, 300.0, 300.0));
      Adi.Widget.Update (B);
      Set (K, Measure => Kill_Target'Unrestricted_Access);

      Target := B;
      Refused := False;
      M := Get_Min_Size (B);
      Assert (Refused and then Is_Valid (B) and then Hooks.Is_Valid (K)
              and then Child_Count (B) = 2 and then not Tree_Is_Busy (B),
              "a child destroying the container measuring it: refused, the"
              & " tree kept");

      Target := +K;
      Refused := False;
      M := Get_Min_Size (B);
      Assert (Refused and then Hooks.Is_Valid (K) and then Child_Count (B) = 2,
              "a child destroying itself while its parent measures it: the"
              & " same");

      Set (K, Lay => Kill_Target'Unrestricted_Access);
      Refused := False;
      Layout (B);
      Assert (Refused and then Hooks.Is_Valid (K) and then Child_Count (B) = 2,
              "and while its parent is laid out through its handle");

      Set (K, Measure => Kill_Target'Unrestricted_Access);
      Refused := False;
      M := Get_Min_Size (+K);
      Pump_Widget_Store;
      Assert (not Refused and then not Hooks.Is_Valid (K) and then Child_Count (B) = 1,
              "measured through its own handle, it destroys itself");
      Assert (M.Width >= 0.0, "and the measure still answers");
      declare
         W : Widget_Handle := B;
      begin
         Destroy (W);
      end;
   exception
      when E : others =>
         Assert (False, "handle measure: " & Image (E));
   end Test_Handle_Measure;

   ---------------------------------------------------------------------
   --  Focus changes whose callbacks move the focus, close what holds it
   --  or destroy the widget losing it: the window's focus is written
   --  before each callback.
   ---------------------------------------------------------------------

   Refocus_To : Widget_Handle;

   procedure Refocus_On_Value (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (W, Value);
   begin
      if Is_Valid (Refocus_To) then
         Set_Focus (Win, Refocus_To);
         Refocus_To := Null_Handle;
      end if;
   end Refocus_On_Value;

   procedure Destroy_On_Value (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (Value);
      T : Widget_Handle := W;
   begin
      Destroy (T);
   end Destroy_On_Value;

   Clear_Armed : Boolean := False;

   procedure Clear_On_Value (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (W, Value);
   begin
      if Clear_Armed then
         Clear_Armed := False;
         Set_Focus (Win, Null_Handle);
      end if;
   end Clear_On_Value;

   function Focused (H : Widget_Handle) return Boolean is
     (Has_State (H, Adi.Widget_Styles.State_Focused));

   procedure Test_Focus_Callbacks is
      R  : constant Widget_Handle := New_Box;
      V1 : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
      V2 : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
      V3 : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
   begin
      Section ("focus callbacks moving focus, closing or destroying");
      Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
      Set_Root (Win, R);
      Add_Child (R, +V1);
      Add_Child (R, +V2);
      Add_Child (R, +V3);
      Adi.Window.Render (Win);

      Set_Focus (Win, +V1);
      Refocus_To := +V2;
      VI.Connect_Value_Changed (V1, Refocus_On_Value'Unrestricted_Access);
      Set_Focus (Win, +V3);
      Assert (Get_Focus_Handle (Win) = +V2 and then Focused (+V2)
              and then not Focused (+V1) and then not Focused (+V3),
              "a focus change made while focus leaves wins");

      VI.Connect_Value_Changed (V2, Destroy_On_Value'Unrestricted_Access);
      declare
         T : Widget_Handle := +V2;
      begin
         Destroy (T);
      end;
      Pump_Widget_Store;
      Assert (not VI.Is_Valid (V2) and then Get_Focus_Handle (Win) = Null_Handle
              and then Child_Count (R) = 2,
              "destroying the focused widget, which destroys itself as"
              & " focus leaves it, destroys it once");
      Destroy (Win);

      declare
         O1 : constant Widget_Handle := New_Box;
         O2 : constant Widget_Handle := New_Box;
         V  : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
      begin
         Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
         Set_Root (Win, New_Box);
         Add_Child (O1, +V);
         Set_Geometry (O1, (0.0, 0.0, 200.0, 100.0));
         Add_Overlay (Win, O1);
         Add_Overlay (Win, O2);
         Adi.Window.Render (Win);
         Set_Focus (Win, +V);
         Doomed := O1;
         VI.Connect_Value_Changed (V, Close_On_Value'Unrestricted_Access);
         Clear_Overlays (Win);
         Assert (Overlay_Count (Win) = 0 and then Get_Focus_Handle (Win) = Null_Handle,
                 "clearing overlays while focus leaving one closes that one");
      end;
      Destroy (Win);

      declare
         R2 : constant Widget_Handle := New_Box;
         O  : constant Widget_Handle := New_Box;
         A  : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
         B  : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
         C  : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
      begin
         Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
         Set_Root (Win, R2);
         Add_Child (R2, +A);
         Add_Child (R2, +B);
         Add_Child (O, +C);
         Set_Geometry (O, (0.0, 0.0, 200.0, 100.0));
         Add_Overlay (Win, O);
         Adi.Window.Render (Win);

         Set_Focus (Win, +A);
         Clear_Armed := True;
         VI.Connect_Value_Changed (A, Clear_On_Value'Unrestricted_Access);
         Set_Focus (Win, +B);
         Assert (Get_Focus_Handle (Win) = Null_Handle and then not Focused (+B)
                 and then not Focused (+A),
                 "clearing the focus while it leaves wins too");

         Set_Focus (Win, +B);
         Doomed := O;
         VI.Connect_Value_Changed (B, Close_On_Value'Unrestricted_Access);
         Set_Focus (Win, +C);
         Assert (Overlay_Count (Win) = 0 and then Get_Focus_Handle (Win) = Null_Handle
                 and then not Focused (+C),
                 "a target taken out of the window while focus leaves does"
                 & " not get it");
      end;
      Destroy (Win);

      declare
         O1 : constant Widget_Handle := New_Box;
         O2 : constant Widget_Handle := New_Box;
         O3 : constant Widget_Handle := New_Box;
         V  : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
      begin
         Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
         Set_Root (Win, New_Box);
         Add_Child (O2, +V);
         Set_Geometry (O2, (0.0, 0.0, 200.0, 100.0));
         Add_Overlay (Win, O1);
         Add_Overlay (Win, O2);
         Add_Overlay (Win, O3);
         Adi.Window.Render (Win);
         Set_Focus (Win, +V);
         Doomed := O1;
         VI.Connect_Value_Changed (V, Close_On_Value'Unrestricted_Access);
         Remove_Overlay (Win, O2);
         Assert (Overlay_Count (Win) = 1 and then Get_Overlay_Handle (Win, 1) = O3,
                 "removing the overlay holding the focus, whose loss closes"
                 & " another, removes those two");
      end;
      Destroy (Win);
   exception
      when E : others =>
         Assert (False, "focus callbacks: " & Image (E));
   end Test_Focus_Callbacks;

   ---------------------------------------------------------------------
   --  Calls through a handle that tick or move focus pin their widget.
   ---------------------------------------------------------------------

   procedure Destroy_Self_Once (Self : Widget_Handle) is
      W : Widget_Handle := Self;
   begin
      Set (Hooks.Try_As (Self));
      Destroy (W);
   end Destroy_Self_Once;

   Doomed_Dialog : Widget_Handle;

   procedure Destroy_Dialog_On_Value (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (W, Value);
      T : Widget_Handle := Doomed_Dialog;
   begin
      Destroy (T);
   end Destroy_Dialog_On_Value;

   procedure Test_Pinned_Calls is
      R : constant Hooks.Handle := Hooks.New_Widget;
   begin
      Section ("a window's root ticked, a dialog hidden, destroyed by a callback");
      Win := Create_Window_Handle ("tree walk", (320.0, 240.0));
      Set_Root (Win, +R);
      Adi.Window.Render (Win);
      Set (R, Tick => Destroy_Self_Once'Unrestricted_Access);
      Request_Tick (+R);
      Tick (Win, 0.016);
      Pump_Widget_Store;
      Assert (not Hooks.Is_Valid (R) and then Get_Root_Handle (Win) = Null_Handle,
              "the root destroys itself from its tick");

      declare
         D : constant DL.Dialog_Handle := DL.Create_Handle;
         V : constant VI.Value_Input_Handle := VI.Create_Handle (0.0, 10.0, 1.0);
      begin
         Set_Root (Win, New_Box);
         DL.Attach_Window (D, Win);
         DL.Set_Content (D, +V);
         DL.Show (D);
         Adi.Window.Render (Win);
         Set_Focus (Win, +V);
         Doomed_Dialog := DL."+" (D);
         VI.Connect_Value_Changed (V, Destroy_Dialog_On_Value'Unrestricted_Access);
         DL.Hide (D);
         Pump_Widget_Store;
         Assert (not DL.Is_Valid (D) and then Overlay_Count (Win) = 0,
                 "hiding a dialog whose focused input destroys it on losing"
                 & " focus");
      end;
      Destroy (Win);
   exception
      when E : others =>
         Assert (False, "pinned calls: " & Image (E));
   end Test_Pinned_Calls;

begin
   Start_Suite ("Tree Walk Test");
   Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
   if not Boolean (SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;
   Test_Restart_Cap;
   Test_Restart_Cap_Window;
   Test_Layout_Refusal;
   Test_Render_Refusal;
   Test_Walk_Root_Ancestors;
   Test_Window_Trees;
   Test_Overlays;
   Test_Handle_Measure;
   Test_Focus_Callbacks;
   Test_Pinned_Calls;
   Finish;
end Tree_Walk_Test;
