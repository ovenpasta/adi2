--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;
with Ada.Exceptions;
with Ada.Unchecked_Deallocation;
with Adi.Clock; use Adi.Clock;
with Ada.Environment_Variables;
with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings;
with System;
with Ada.Strings.Unbounded;
with Adi.Font;
with Adi.Log;
with Adi.Render_Drivers;
with Adi.SDL; use Adi.SDL;
with Adi.SDL.Properties;
with Adi.Layout_Util; use Adi.Layout_Util;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Adi.Resolved_Styles;
with Adi.Widget.Window_Bridge;
with Adi.Widget_Styles;

package body Adi.Window is

   --  The window counted in a layout or render walk of its trees while
   --  the object lives: its overlays may not change meanwhile.
   type Walk_Guard (Win : not null access Window) is
     new Ada.Finalization.Limited_Controlled with null record;
   overriding procedure Initialize (G : in out Walk_Guard);
   overriding procedure Finalize (G : in out Walk_Guard);

   --  Walk_Guards alive in all windows: none, and no widget is busy for
   --  its window, at no cost.
   Window_Walks : Natural := 0;

   overriding procedure Initialize (G : in out Walk_Guard) is
   begin
      G.Win.Walks := G.Win.Walks + 1;
      Window_Walks := Window_Walks + 1;
   end Initialize;

   overriding procedure Finalize (G : in out Walk_Guard) is
   begin
      G.Win.Walks := G.Win.Walks - 1;
      Window_Walks := Window_Walks - 1;
   end Finalize;

   --  A widget being destroyed may not become a root or an overlay, nor
   --  one of a window being destroyed.
   procedure Refuse_If_Destroying (W : Window; H : Widget_Handle) is
   begin
      if W.Destroying then
         raise Adi.Widget.Tree_Busy with
           "Adi.Window: the window is being destroyed";
      end if;
      if Adi.Widget.Window_Bridge.Is_Destroying (H) then
         raise Adi.Widget.Tree_Busy with
           "Adi.Window: the widget is being destroyed";
      end if;
   end Refuse_If_Destroying;

   procedure Refuse_If_Walked (W : Window) is
   begin
      if W.Walks > 0 then
         raise Adi.Widget.Tree_Busy with
           "Adi.Window: its trees are being laid out or drawn; post the change"
           & " through Adi.Dispatch";
      end if;
   end Refuse_If_Walked;

   Debug_Checked : Boolean := False;
   Debug_On      : Boolean := False;
   Debug_Tick_No : Natural := 0;

   function Debug_Enabled return Boolean is
      use Ada.Environment_Variables;
   begin
      if not Debug_Checked then
         Debug_Checked := True;
         if Exists ("ADI_DEBUG_LOOP") then
            declare
               V : constant String := Value ("ADI_DEBUG_LOOP");
            begin
               Debug_On := V /= "0" and then V /= "false" and then V /= "FALSE";
            end;
         end if;
      end if;
      return Debug_On;
   end Debug_Enabled;

   procedure Debug_Log (Msg : String) is
   begin
      if Debug_Enabled then
         Adi.Log.Debug ("[ADI-DBG] " & Msg);
      end if;
   end Debug_Log;

   procedure Set_Focused_Widget
     (W         : in out Window;
      New_Focus : Widget_Handle);

   function Is_Focus_Candidate (Wgt : Widget_Handle) return Boolean;
   function Is_Focus_Candidate
     (Wgt : Widget_Handle;
      Effective_Visibility : Visibility_Value) return Boolean;
   function First_Focusable (Root : Widget_Handle) return Widget_Handle;
   function Last_Focusable (Root : Widget_Handle) return Widget_Handle;
   function Next_Focusable
     (Root    : Widget_Handle;
      Current : Widget_Handle) return Widget_Handle;
   function Prev_Focusable
     (Root    : Widget_Handle;
      Current : Widget_Handle) return Widget_Handle;
   procedure Apply_Window_Min_Size_From_Layout (W : in out Window);
   --  The window's area, grown to the root's minimum while the window
   --  enforces it: content is clipped rather than squeezed below it.
   function Root_Geometry (W : Window) return Rectangle;
   function Is_Any_Overlay_Dirty (W : Window) return Boolean;
   function Is_Any_Overlay_Layout_Dirty (W : Window) return Boolean;
   function Overlay_Index
     (W       : Window;
      Overlay : Widget_Handle) return Natural;
   function Find_Widget_At_With_Flag
     (W    : Window;
      X, Y : Pixel_Type;
      F    : Widget_Flag) return Widget_Handle;
   function Find_Scroll_Widget_At
     (W    : Window;
      X, Y : Pixel_Type) return Widget_Handle;
   function Find_Scrolling_Widget_At
     (W      : Window;
      X, Y   : Pixel_Type;
      Across : Boolean := False) return Widget_Handle;
   function Is_In_Subtree
     (Root : Widget_Handle;
      Node : Widget_Handle) return Boolean;
   function Active_Key_Root (W : Window) return Widget_Handle;
   procedure Apply_Render_Logical_Presentation (W : in out Window);
   function Refresh_DIP_Scale (W : in out Window) return Boolean;
   procedure Refresh_Viewport_Size (W : in out Window);
   function Normalize_Visibility (V : Visibility_Value) return Visibility_Value;
   function Widget_Participates (H : Widget_Handle) return Boolean;
   function Main_Visibility_Explicit (H : Widget_Handle) return Boolean;
   function Resolve_Effective_Visibility
     (H : Widget_Handle;
      Parent_Visibility : Visibility_Value) return Visibility_Value;
   function Window_Contains_Widget
     (W    : Window;
      Node : Widget_Handle) return Boolean;
   procedure Invalidate_Subtree (Root : Widget_Handle);
   procedure Invalidate_For_Scale_Change (W : in out Window);
   procedure Register_Live_Window (W : Window_Access);
   procedure Unregister_Live_Window
     (Win_Handle : Adi.SDL.Video.SDL_Window_Ptr);
   procedure Release_Hover_In_Subtree
     (W    : in out Window;
      Root : Widget_Handle);
   procedure Release_Pressed_Widget (W : in out Window);

   --  A press at X, Y, focused and held as On_Mouse_Down has it, and
   --  handed to the widget there as Kind says.
   type Press_Kind is (Button_Press, Long_Press);
   procedure Route_Press
     (W      : in out Window;
      X, Y   : Pixel_Type;
      Button : Adi.Core.Mouse_Button;
      Clicks : Natural;
      Kind   : Press_Kind);

   --  What SDL reported of a window's graphics device and is not made
   --  good yet.
   type Device_State is (Working, Targets_Reset, Device_Reset);

   type Internal is record
      win    : Adi.SDL.Video.SDL_Window_Ptr;
      ren    : Adi.SDL.Render.SDL_Renderer_Ptr;
      Device : Device_State := Working;
   end record;

   --  An event watch: a device is reset or lost inside a drawing call,
   --  most often the present, and nothing may be rebuilt there. Notes it
   --  for Pump_Window_Store, in the window's Internal at Data.
   function Note_Device_Event
     (Data  : System.Address;
      Event : access Adi.SDL.Events.SDL_Event) return Adi.SDL.C_bool
     with Convention => C;

   procedure Recover_Device (W : in out Window)
     with Pre => W.Internal.Device /= Working;

   package Window_Access_Vectors is new Ada.Containers.Vectors
     (Positive, Window_Access);

   package Window_Id_Vectors is new Ada.Containers.Vectors
     (Positive, Window_Stores.Object_Id, Window_Stores."=");

   type Dispatch_Guard is limited new Ada.Finalization.Limited_Controlled with
     null record;
   overriding procedure Initialize (G : in out Dispatch_Guard);
   overriding procedure Finalize   (G : in out Dispatch_Guard);

   Live_Windows : Window_Access_Vectors.Vector;
   Pending_Destroy_Ids : Window_Id_Vectors.Vector;
   Dispatch_Depth      : Natural := 0;

   overriding procedure Initialize (G : in out Dispatch_Guard) is
      pragma Unreferenced (G);
   begin
      Dispatch_Depth := Dispatch_Depth + 1;
   end Initialize;

   overriding procedure Finalize (G : in out Dispatch_Guard) is
      pragma Unreferenced (G);
   begin
      if Dispatch_Depth > 0 then
         Dispatch_Depth := Dispatch_Depth - 1;
      end if;
   end Finalize;

   --  Matches Adi.Widget.Get_Handle: a window that was never registered
   --  has no handle to give, and answering Null_Window_Handle would turn
   --  the construction bug into a silent no-op at every use.
   function Get_Handle (W : Window) return Window_Handle is
   begin
      if W.Store_Index = 0 then
         raise Program_Error with
           "Get_Handle: window not registered in store";
      end if;
      return
        (Id =>
           (Index => Window_Stores.Slot_Index (W.Store_Index),
            Gen   => Window_Stores.Generation (W.Store_Gen)));
   end Get_Handle;

   function Is_Valid (H : Window_Handle) return Boolean is
   begin
      return Window_Stores.Is_Valid (H.Id);
   end Is_Valid;

   --  Null for a null handle and for a stale one.  Asking about a window
   --  that is gone is a question, not an error, and every "if Ptr = null"
   --  guard below is the answer.
   function Live (H : Window_Handle) return Window_Access is
   begin
      return Window_Access (Window_Stores.Get (H.Id));
   end Live;

   function Borrow (H : Window_Handle) return Window_Ref is
      P : constant Window_Class_Access := Window_Stores.Get (H.Id);
   begin
      if P = null then
         raise Constraint_Error with "Window.Borrow: stale or null handle";
      end if;
      Window_Stores.Pin (H.Id);
      return (Ada.Finalization.Limited_Controlled with
              Ptr => P, Id => H.Id);
   end Borrow;

   overriding procedure Finalize (R : in out Window_Ref) is
      use type Window_Stores.Object_Id;
   begin
      if R.Id /= Window_Stores.Null_Id then
         Window_Stores.Unpin (R.Id);
      end if;
   end Finalize;

   procedure Pump_Window_Store is
      use Ada.Exceptions;
      Failure : Exception_Occurrence;
      I       : Positive := 1;
   begin
      --  Before the destroys, so that a window its Device_Reset handler
      --  destroys is not drawn again. The length read each time: a handler
      --  may create one.
      while Dispatch_Depth = 0 and then I <= Natural (Live_Windows.Length)
      loop
         declare
            W : constant Window_Access := Live_Windows.Element (I);
         begin
            if W.Internal.Device /= Working and then not W.Destroying then
               Recover_Device (W.all);
            end if;
         exception
            when E : others =>
               if Exception_Identity (Failure) = Null_Id then
                  Save_Occurrence (Failure, E);
               else
                  Adi.Log.Warning
                    ("Pump_Window_Store: another exception, dropped: "
                     & Exception_Information (E));
               end if;
         end;
         I := I + 1;
      end loop;

      for Id of Pending_Destroy_Ids loop
         Window_Stores.Request_Destroy (Id);
      end loop;
      Pending_Destroy_Ids.Clear;
      Window_Stores.Pump;

      Reraise_Occurrence (Failure);
   end Pump_Window_Store;

   function Note_Device_Event
     (Data  : System.Address;
      Event : access Adi.SDL.Events.SDL_Event) return Adi.SDL.C_bool
   is
      use Adi.SDL.Events;
      Noted : Internal with Import, Address => Data;
      State : constant Device_State :=
        (case Event.Event_Type is
            when SDL_EVENT_RENDER_TARGETS_RESET => Targets_Reset,
            when SDL_EVENT_RENDER_DEVICE_RESET
               | SDL_EVENT_RENDER_DEVICE_LOST   => Device_Reset,
            when others                         => Working);
   begin
      if State /= Working
        and then SDL_GetWindowFromEvent (Event) = Noted.win
      then
         Noted.Device := Device_State'Max (Noted.Device, State);
      end if;
      return True;
   end Note_Device_Event;

   --  Can be drawn. Destroy frees Internal whole; the renderer alone is
   --  missing while a lost device has no other.
   function Is_Live (W : Window) return Boolean is
     (W.Internal /= null
        and then W.Internal.win /= null
        and then W.Internal.ren /= null);

   procedure Apply_Render_Logical_Presentation (W : in out Window) is
      Success : Adi.SDL.C_bool;
   begin
      if not Is_Live (W) then
         return;
      end if;

      --  Render in the window's physical-pixel space (1 unit = 1 pixel) so
      --  glyphs and lines land on pixel boundaries on HiDPI displays. With
      --  SDL_WINDOW_HIGH_PIXEL_DENSITY set, the renderer's drawable already
      --  matches the physical framebuffer; STRETCH would force a logical
      --  upscale and blur everything. The dp unit (Active_DIP_Scale) is what
      --  size-independent layout should use.
      Success := Adi.SDL.Render.SDL_SetRenderLogicalPresentation
        (Renderer => W.Internal.ren,
         W        => 0,
         H        => 0,
         Mode     => Adi.SDL.Render.SDL_LOGICAL_PRESENTATION_DISABLED);
      SDL_Assert (Success, "SDL_SetRenderLogicalPresentation");
   end Apply_Render_Logical_Presentation;

   function Create_Window_Sized
     (Title     : String;
      S         : Size_2D;
      Maximized : Boolean;
      Hidden    : Boolean) return Window_Handle;

   --  The display scale everything derives from: layout units through
   --  Refresh_DIP_Scale, and a window's initial size through
   --  Create_Window_Handle. One function, so an override cannot lay a
   --  window out at one scale and size it at another.
   --
   --  ADI_DISPLAY_SCALE_OVERRIDE pins it, which is what makes a capture
   --  independent of the machine that took it. Pixel density is left
   --  alone: at an override of 1 on a 2x device, a 600px target still
   --  asks for 300 window coordinates and still yields 600 pixels.
   --
   --  Read once. It is a capture and debugging knob, not something to
   --  re-parse every frame.
   Scale_Override      : Pixel_Type := 0.0;
   Scale_Override_Read : Boolean    := False;

   function Effective_Display_Scale
     (Win : Adi.SDL.Video.SDL_Window_Ptr) return Pixel_Type
   is
      use Ada.Environment_Variables;
   begin
      if not Scale_Override_Read then
         Scale_Override_Read := True;
         if Exists ("ADI_DISPLAY_SCALE_OVERRIDE") then
            begin
               Scale_Override :=
                 Pixel_Type'Value (Value ("ADI_DISPLAY_SCALE_OVERRIDE"));
               if Scale_Override <= 0.0 then
                  Scale_Override := 0.0;
                  Adi.Log.Error
                    ("ADI_DISPLAY_SCALE_OVERRIDE must be positive; ignored");
               end if;
            exception
               when others =>
                  Scale_Override := 0.0;
                  Adi.Log.Error
                    ("ADI_DISPLAY_SCALE_OVERRIDE is not a number; ignored");
            end;
         end if;
      end if;

      if Scale_Override > 0.0 then
         return Scale_Override;
      end if;
      return Pixel_Type'Max
        (1.0, Pixel_Type (Adi.SDL.Video.SDL_GetWindowDisplayScale (Win)));
   end Effective_Display_Scale;

   function Extent
     (Width, Height : Adi.CSS_Styles.Length_Value) return Window_Extent
   is
      procedure Check (L : Length_Value) is
      begin
         if L.Amount <= 0.0 then
            raise Constraint_Error with
              "window extent must be positive, got" & L.Amount'Image;
         end if;
         case L.Unit is
            when Pix | Px | Dip | Pct =>
               null;
            when Em | Root_Em | Vw | Vh | Vmin | Vmax =>
               raise Constraint_Error with
                 "window extent cannot use " & L.Unit'Image
                 & ": no font context, and viewport units would resolve against "
                 & "the viewport being defined";
            when Calc =>
               raise Constraint_Error with
                 "window extent cannot be a calc() expression";
         end case;
      end Check;
   begin
      Check (Width);
      Check (Height);
      return (Width => Width, Height => Height);
   end Extent;

   function Resolve_Extent
     (E              : Window_Extent;
      Display_Scale  : Pixel_Type;
      Pixel_Density  : Pixel_Type;
      Usable         : Size_2D;
      Px_Maps_To_Dip : Boolean) return Resolved_Extent
   is
      Density : constant Pixel_Type :=
        (if Pixel_Density > 0.0 then Pixel_Density else 1.0);
      --  Display scale only. Length_To_Px also applies the UI scale, but
      --  that is application zoom within the viewport: growing the window
      --  by it would undo the zoom, and it is process-global state that
      --  is usually set after the window exists.
      Logical : constant Pixel_Type := Display_Scale;

      --  Percentages are a share of the usable bounds, which SDL reports
      --  in window coordinates, so they land in that space directly.
      --  Every other unit describes framebuffer pixels.
      function Coords_Of (L : Length_Value; Bound : Pixel_Type)
        return Pixel_Type is
      begin
         case L.Unit is
            when Pct =>
               return Pixel_Type (L.Amount) / 100.0 * Bound;
            when Pix =>
               return Pixel_Type (L.Amount) / Density;
            when Dip =>
               return Pixel_Type (L.Amount) * Logical / Density;
            when Px =>
               return (if Px_Maps_To_Dip
                       then Pixel_Type (L.Amount) * Logical / Density
                       else Pixel_Type (L.Amount) / Density);
            when others =>
               return Pixel_Type (L.Amount) / Density;
         end case;
      end Coords_Of;

      W_Coords : constant Pixel_Type := Coords_Of (E.Width, Usable.Width);
      H_Coords : constant Pixel_Type := Coords_Of (E.Height, Usable.Height);
   begin
      return (Coords => (W_Coords, H_Coords),
              Pixels => (W_Coords * Density, H_Coords * Density));
   end Resolve_Extent;

   function Refresh_DIP_Scale (W : in out Window) return Boolean is
      Raw    : Pixel_Type := 1.0;
      Before : constant Pixel_Type := Get_Active_DIP_Scale;
   begin
      if not Is_Live (W) then
         return False;
      end if;

      Raw := Effective_Display_Scale (Get_SDL_Window (W));
      Set_Active_DIP_Scale (Raw);
      return abs (Get_Active_DIP_Scale - Before) > 0.0001;
   end Refresh_DIP_Scale;

   procedure Refresh_Viewport_Size (W : in out Window) is
      W_Px : aliased int := 0;
      H_Px : aliased int := 0;
      Ok   : Adi.SDL.C_bool := False;
   begin
      if W.Internal /= null and then W.Internal.win /= null then
         Ok := Adi.SDL.Video.SDL_GetWindowSizeInPixels
           (W.Internal.win,
            W_Px'Access,
            H_Px'Access);
      end if;

      if Ok then
         Set_Active_Viewport_Size
           (Width  => Pixel_Type'Max (0.0, Pixel_Type (W_Px)),
            Height => Pixel_Type'Max (0.0, Pixel_Type (H_Px)));
      else
         Set_Active_Viewport_Size
           (Width  => Pixel_Type'Max (0.0, W.Size.Width),
            Height => Pixel_Type'Max (0.0, W.Size.Height));
      end if;
   end Refresh_Viewport_Size;

   function Normalize_Visibility (V : Visibility_Value) return Visibility_Value is
   begin
      if V = Visibility_Collapse then
         return Visibility_Hidden;
      end if;
      return V;
   end Normalize_Visibility;

   function Widget_Participates (H : Widget_Handle) return Boolean is
   begin
      return Is_Valid (H)
        and then Has_Flag (H, Visible)
        and then Adi.Resolved_Styles.Ref
                   (Get_Resolved_Part_Handle (H, Main_Part)).Display
                     /= Display_None;
   end Widget_Participates;

   function Main_Visibility_Explicit (H : Widget_Handle) return Boolean is
   begin
      return Sets (Get_Part_Rule_Slots (H, Main_Part), Prop_Visibility);
   end Main_Visibility_Explicit;

   function Resolve_Effective_Visibility
     (H : Widget_Handle;
      Parent_Visibility : Visibility_Value) return Visibility_Value
   is
   begin
      if Main_Visibility_Explicit (H) then
         return Normalize_Visibility
           (Adi.Resolved_Styles.Ref
              (Get_Resolved_Part_Handle (H, Main_Part)).Visibility);
      end if;
      return Parent_Visibility;
   end Resolve_Effective_Visibility;

   function Is_Focus_Candidate
     (Wgt : Widget_Handle;
      Effective_Visibility : Visibility_Value) return Boolean
   is
   begin
      return Is_Valid (Wgt)
        and then Effective_Visibility = Visibility_Visible
        and then Widget_Participates (Wgt)
        and then Has_Flag (Wgt, Focusable)
        and then not Is_Disabled (Wgt);
   end Is_Focus_Candidate;

   function Is_Focus_Candidate (Wgt : Widget_Handle) return Boolean is
      function Effective_Visibility_For (Node : Widget_Handle) return Visibility_Value is
         Parent : constant Widget_Handle := Get_Parent_Handle (Node);
      begin
         if not Is_Valid (Node) then
            return Visibility_Hidden;
         end if;

         if not Is_Valid (Parent) then
            return Resolve_Effective_Visibility (Node, Visibility_Visible);
         end if;

         return Resolve_Effective_Visibility
           (Node, Effective_Visibility_For (Parent));
      end Effective_Visibility_For;

      --  An ancestor left out of layout (not Visible, display: none)
      --  takes its whole subtree with it, as traversal does
      function Ancestors_Participate return Boolean is
         Node : Widget_Handle := Get_Parent_Handle (Wgt);
      begin
         while Is_Valid (Node) loop
            if not Widget_Participates (Node) then
               return False;
            end if;
            Node := Get_Parent_Handle (Node);
         end loop;
         return True;
      end Ancestors_Participate;
   begin
      return Is_Focus_Candidate (Wgt, Effective_Visibility_For (Wgt))
        and then Ancestors_Participate;
   end Is_Focus_Candidate;

   function First_Focusable (Root : Widget_Handle) return Widget_Handle is
      function Visit
        (Node : Widget_Handle;
         Parent_Visibility : Visibility_Value) return Widget_Handle
      is
         Candidate : Widget_Handle;
         Node_Visibility : Visibility_Value;
      begin
         if not Is_Valid (Node) or else not Widget_Participates (Node) then
            return Null_Handle;
         end if;

         Node_Visibility :=
           Resolve_Effective_Visibility (Node, Parent_Visibility);
         if Is_Focus_Candidate (Node, Node_Visibility) then
            return Node;
         end if;

         for I in 1 .. Child_Count (Node) loop
            Candidate := Visit (Get_Child_Handle (Node, I), Node_Visibility);
            if Is_Valid (Candidate) then
               return Candidate;
            end if;
         end loop;

         return Null_Handle;
      end Visit;
   begin
      return Visit (Root, Visibility_Visible);
   end First_Focusable;

   function Last_Focusable (Root : Widget_Handle) return Widget_Handle is
      function Visit
        (Node : Widget_Handle;
         Parent_Visibility : Visibility_Value) return Widget_Handle
      is
         Candidate : Widget_Handle;
         Node_Visibility : Visibility_Value;
      begin
         if not Is_Valid (Node) or else not Widget_Participates (Node) then
            return Null_Handle;
         end if;

         Node_Visibility :=
           Resolve_Effective_Visibility (Node, Parent_Visibility);

         for I in reverse 1 .. Child_Count (Node) loop
            Candidate := Visit (Get_Child_Handle (Node, I), Node_Visibility);
            if Is_Valid (Candidate) then
               return Candidate;
            end if;
         end loop;

         if Is_Focus_Candidate (Node, Node_Visibility) then
            return Node;
         end if;
         return Null_Handle;
      end Visit;
   begin
      return Visit (Root, Visibility_Visible);
   end Last_Focusable;

   function Next_Focusable
     (Root    : Widget_Handle;
      Current : Widget_Handle) return Widget_Handle
   is
      Result       : Widget_Handle := Null_Handle;
      Seen_Current : Boolean := not Is_Valid (Current);

      procedure Visit
        (Node : Widget_Handle;
         Parent_Visibility : Visibility_Value)
      is
         Node_Visibility : Visibility_Value;
      begin
         if not Is_Valid (Node) or else Is_Valid (Result) then
            return;
         end if;
         if not Widget_Participates (Node) then
            return;
         end if;

         Node_Visibility :=
           Resolve_Effective_Visibility (Node, Parent_Visibility);
         if Seen_Current and then Is_Focus_Candidate (Node, Node_Visibility) then
            Result := Node;
            return;
         end if;

         if Node = Current then
            Seen_Current := True;
         end if;

         for I in 1 .. Child_Count (Node) loop
            Visit (Get_Child_Handle (Node, I), Node_Visibility);
            exit when Is_Valid (Result);
         end loop;
      end Visit;
   begin
      Visit (Root, Visibility_Visible);
      return Result;
   end Next_Focusable;

   function Prev_Focusable
     (Root    : Widget_Handle;
      Current : Widget_Handle) return Widget_Handle
   is
      Result : Widget_Handle := Null_Handle;
      Prev   : Widget_Handle := Null_Handle;

      procedure Visit
        (Node : Widget_Handle;
         Parent_Visibility : Visibility_Value)
      is
         Node_Visibility : Visibility_Value;
      begin
         if not Is_Valid (Node) or else Is_Valid (Result) then
            return;
         end if;
         if not Widget_Participates (Node) then
            return;
         end if;

         Node_Visibility :=
           Resolve_Effective_Visibility (Node, Parent_Visibility);
         if Node = Current then
            Result := Prev;
            return;
         end if;

         if Is_Focus_Candidate (Node, Node_Visibility) then
            Prev := Node;
         end if;

         for I in 1 .. Child_Count (Node) loop
            Visit (Get_Child_Handle (Node, I), Node_Visibility);
            exit when Is_Valid (Result);
         end loop;
      end Visit;
   begin
      Visit (Root, Visibility_Visible);
      return Result;
   end Prev_Focusable;

   function Is_In_Subtree
     (Root : Widget_Handle;
      Node : Widget_Handle) return Boolean
   is
   begin
      if not Is_Valid (Root) or else not Is_Valid (Node) then
         return False;
      end if;

      if Root = Node then
         return True;
      end if;

      for I in 1 .. Child_Count (Root) loop
         if Is_In_Subtree (Get_Child_Handle (Root, I), Node) then
            return True;
         end if;
      end loop;

      return False;
   end Is_In_Subtree;

   function Window_Contains_Widget
     (W    : Window;
      Node : Widget_Handle) return Boolean
   is
   begin
      if not Is_Valid (Node) then
         return False;
      end if;

      if Is_In_Subtree (W.Root, Node) then
         return True;
      end if;

      for I in 1 .. Natural (W.Overlays.Length) loop
         if Is_In_Subtree (W.Overlays.Element (I), Node) then
            return True;
         end if;
      end loop;

      return False;
   end Window_Contains_Widget;

   procedure Invalidate_Subtree (Root : Widget_Handle) is
   begin
      if not Is_Valid (Root) then
         return;
      end if;

      for I in 1 .. Child_Count (Root) loop
         Invalidate_Subtree (Get_Child_Handle (Root, I));
      end loop;

      Mark_Dirty (Root);
   end Invalidate_Subtree;

   procedure Invalidate_For_Scale_Change (W : in out Window) is
   begin
      if Is_Valid (W.Root) then
         Invalidate_Subtree (W.Root);
      end if;

      for I in 1 .. Natural (W.Overlays.Length) loop
         declare
            Overlay : constant Widget_Handle := W.Overlays.Element (I);
         begin
            if Is_Valid (Overlay) then
               Invalidate_Subtree (Overlay);
            end if;
         end;
      end loop;

      W.Needs_Layout := True;
      W.Resize_Triggered_Layout := False;
      W.Force_Redraw := True;
   end Invalidate_For_Scale_Change;

   procedure Register_Live_Window (W : Window_Access) is
   begin
      if W = null then
         return;
      end if;

      for I in 1 .. Natural (Live_Windows.Length) loop
         if Live_Windows.Element (I) = W then
            return;
         end if;
      end loop;

      Live_Windows.Append (W);
   end Register_Live_Window;

   procedure Unregister_Live_Window
     (Win_Handle : Adi.SDL.Video.SDL_Window_Ptr)
   is
   begin
      if Win_Handle = null then
         return;
      end if;

      for I in reverse 1 .. Natural (Live_Windows.Length) loop
         declare
            Candidate : constant Window_Access := Live_Windows.Element (I);
         begin
            if Candidate /= null
              and then Candidate.Internal /= null
              and then Candidate.Internal.win = Win_Handle
            then
               Live_Windows.Delete (I);
            end if;
         end;
      end loop;
   end Unregister_Live_Window;

   function Find_Host_Window
     (Node : Widget_Handle) return Window_Handle
   is
   begin
      if not Is_Valid (Node) then
         return Null_Window_Handle;
      end if;

      for I in reverse 1 .. Natural (Live_Windows.Length) loop
         declare
            Candidate : constant Window_Access := Live_Windows.Element (I);
         begin
            if Candidate /= null
              and then Window_Contains_Widget (Candidate.all, Node)
            then
               return Get_Handle (Candidate.all);
            end if;
         end;
      end loop;

      return Null_Window_Handle;
   end Find_Host_Window;

   --  Installed as Adi.Widget's Window_Busy: whether a window holding H
   --  is laying out, measuring or drawing one of its trees.
   function Host_Is_Busy (H : Widget_Handle) return Boolean is
   begin
      if Window_Walks = 0 then
         return False;
      end if;
      for Candidate of Live_Windows loop
         if Candidate /= null and then Candidate.Walks > 0
           and then Window_Contains_Widget (Candidate.all, H)
         then
            return True;
         end if;
      end loop;
      return False;
   end Host_Is_Busy;

   --  A child is no window's root or overlay, and a root or overlay no
   --  other one, in this window or another.
   procedure Refuse_If_Placed (H : Widget_Handle) is
   begin
      if Get_Parent_Handle (H) /= Null_Handle then
         raise Program_Error with
           "Adi.Window: a child cannot be a window's root or overlay";
      end if;
      if Adi.Widget.Window_Bridge.Is_Window_Top (H) then
         raise Program_Error with
           "Adi.Window: a window's root or overlay cannot be another one";
      end if;
   end Refuse_If_Placed;

   --  Every root and overlay a window takes or drops is marked so.
   procedure Mark_Top (H : Widget_Handle; Top : Boolean)
     renames Adi.Widget.Window_Bridge.Set_Window_Top;

   function Active_Key_Root (W : Window) return Widget_Handle is
   begin
      for I in reverse 1 .. Natural (W.Overlays.Length) loop
         declare
            Overlay : constant Widget_Handle := W.Overlays.Element (I);
         begin
            if Is_Valid (Overlay) and then Widget_Participates (Overlay) then
               return Overlay;
            end if;
         end;
      end loop;

      return W.Root;
   end Active_Key_Root;

   function Overlay_Index
     (W       : Window;
      Overlay : Widget_Handle) return Natural
   is
   begin
      if not Is_Valid (Overlay) then
         return 0;
      end if;

      for I in 1 .. Natural (W.Overlays.Length) loop
         if W.Overlays.Element (I) = Overlay then
            return I;
         end if;
      end loop;
      return 0;
   end Overlay_Index;

   function Is_Any_Overlay_Dirty (W : Window) return Boolean is
   begin
      for I in 1 .. Natural (W.Overlays.Length) loop
         declare
            OH : constant Widget_Handle := W.Overlays.Element (I);
         begin
            if Is_Valid (OH) and then Widget_Participates (OH)
              and then Is_Dirty (OH)
            then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Is_Any_Overlay_Dirty;

   function Is_Any_Overlay_Layout_Dirty (W : Window) return Boolean is
   begin
      for I in 1 .. Natural (W.Overlays.Length) loop
         declare
            OH : constant Widget_Handle := W.Overlays.Element (I);
         begin
            if Is_Valid (OH) and then Widget_Participates (OH)
              and then Is_Layout_Dirty (OH)
            then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Is_Any_Overlay_Layout_Dirty;

   --  Pixels per window coordinate: 2 on a HiDPI display that SDL sizes
   --  in points, where window sizes and display bounds are in points
   --  and layout is in pixels
   function Pixel_Density (W : Window) return Pixel_Type is
   begin
      if Is_Live (W) then
         declare
            D : constant Float :=
              Adi.SDL.Video.SDL_GetWindowPixelDensity (W.Internal.win);
         begin
            if D > 0.0 then
               return Pixel_Type (D);
            end if;
         end;
      end if;
      return 1.0;
   end Pixel_Density;

   --  The usable area of the window's display, in pixels, or unbounded
   --  if unknown. Content needing more is squeezed, so the window stays
   --  reachable.
   function Display_Usable (W : Window) return Size_2D is
      Density : constant Pixel_Type := Pixel_Density (W);
   begin
      if Is_Live (W) then
         declare
            Display_ID : Adi.SDL.Video.SDL_DisplayID :=
              Adi.SDL.Video.SDL_GetDisplayForWindow (W.Internal.win);
            Usable : aliased SDL_Rect := (x => 0, y => 0, w => 0, h => 0);
         begin
            if Display_ID = Adi.SDL.Video.SDL_DisplayID (0) then
               Display_ID := Adi.SDL.Video.SDL_GetPrimaryDisplay;
            end if;
            if Display_ID /= Adi.SDL.Video.SDL_DisplayID (0)
              and then Boolean (Adi.SDL.Video.SDL_GetDisplayUsableBounds
                         (Display_ID, Usable'Access))
            then
               return (Width  => Pixel_Type (int'Max (1, Usable.w)) * Density,
                       Height => Pixel_Type (int'Max (1, Usable.h)) * Density);
            end if;
         end;
      end if;
      return (Width => Pixel_Type'Last, Height => Pixel_Type'Last);
   end Display_Usable;

   --  The smallest the content can be squeezed to, at any width, in
   --  whole pixels and within Usable. Wrapped text adds height as the
   --  window narrows, but a minimum that moved with the width would
   --  change under the user's drag.
   function Window_Minimum
     (W : Window; Usable : Size_2D) return Size_2D
   is
      Min_W  : Pixel_Type := 1.0;
      Min_H  : Pixel_Type := 1.0;
   begin
      if Is_Valid (W.Root) then
         declare
            Floor : constant Size_2D := Effective_Min_Size (W.Root);
         begin
            Min_W := Pixel_Type'Ceiling (Pixel_Type'Max (1.0, Floor.Width));
            Min_H := Pixel_Type'Ceiling (Pixel_Type'Max (1.0, Floor.Height));
         end;
      end if;
      return (Width  => Pixel_Type'Min (Min_W, Usable.Width),
              Height => Pixel_Type'Min (Min_H, Usable.Height));
   end Window_Minimum;

   procedure Apply_Window_Min_Size_From_Layout (W : in out Window) is
      Ignored : Adi.SDL.C_bool;
   begin
      if not W.Enforce_Layout_Min_Size or else not Is_Live (W) then
         return;
      end if;

      --  Maximized and fullscreen windows are sized by the WM; enforcing a
      --  layout-derived minimum would prevent them from being restored to a
      --  size smaller than the current content minimum.
      if Is_Maximized (W) or else Is_Fullscreen (W) then
         return;
      end if;

      declare
         --  Measuring the trees: they may not change meanwhile.
         Walking : Walk_Guard (W'Access);
         pragma Unreferenced (Walking);
         Min     : constant Size_2D :=
           Window_Minimum (W, Display_Usable (W));
         --  SDL takes window coordinates
         Density : constant Pixel_Type := Pixel_Density (W);
         Min_W   : constant Integer :=
           Integer (Pixel_Type'Ceiling (Min.Width / Density));
         Min_H   : constant Integer :=
           Integer (Pixel_Type'Ceiling (Min.Height / Density));
      begin
         --  Only on a change: SDL also grows a window that is smaller
         --  than the minimum it is given, and a compositor that let the
         --  user drag below the minimum would see the window jump back
         --  on every relayout. Root_Geometry keeps the layout at it.
         if Min_W /= W.Applied_Min_W or else Min_H /= W.Applied_Min_H then
            --  Not on Android, whose windows have the size they are given
            Ignored := Adi.SDL.Video.SDL_SetWindowMinimumSize
              (W.Internal.win, int (Min_W), int (Min_H));
            W.Applied_Min_W := Min_W;
            W.Applied_Min_H := Min_H;
         end if;
      end;
   end Apply_Window_Min_Size_From_Layout;

   --  Root_Geometry, the window counted as walking its trees meanwhile:
   --  it measures them (Tree_Busy).
   function Walked_Root_Geometry (W : in out Window) return Rectangle is
      Walking : Walk_Guard (W'Access);
      pragma Unreferenced (Walking);
   begin
      return Root_Geometry (W);
   end Walked_Root_Geometry;

   function Root_Geometry (W : Window) return Rectangle is
   begin
      if not W.Enforce_Layout_Min_Size or else not Is_Valid (W.Root) then
         return W.Geometry;
      end if;
      declare
         Usable : constant Size_2D := Display_Usable (W);
         Min    : constant Size_2D := Window_Minimum (W, Usable);
         Width  : constant Pixel_Type :=
           Pixel_Type'Max (W.Geometry.Width, Min.Width);
         --  Wrapped text needs more height at this width than the
         --  window minimum, which holds at any width, guarantees
         At_Width : constant Pixel_Type :=
           Pixel_Type'Min
             (Effective_Min_Size_At_Width (W.Root, Width).Height,
              Usable.Height);
      begin
         return (X      => W.Geometry.X,
                 Y      => W.Geometry.Y,
                 Width  => Width,
                 Height => Pixel_Type'Max
                             (W.Geometry.Height,
                              Pixel_Type'Max (Min.Height, At_Width)));
      end;
   end Root_Geometry;

   --------------------------
   -- Prefer_Render_Driver --
   --------------------------

   --  Whether SDL's render-driver hint holds a preference set here, and
   --  which drivers it names
   Driver_Preferred : Boolean := False;
   Preferred_Names  : Ada.Strings.Unbounded.Unbounded_String;

   --  Sets SDL's render-driver hint to Value; Null_Ptr clears it and
   --  leaves the choice to SDL
   procedure Set_Render_Driver_Hint
     (Value : Interfaces.C.Strings.chars_ptr)
   is
      use Interfaces.C.Strings;
      C_Hint : chars_ptr := New_String (Adi.SDL.SDL_HINT_RENDER_DRIVER);
      Unused : Adi.SDL.C_bool;
   begin
      Unused := Adi.SDL.SDL_SetHint (C_Hint, Value);
      Free (C_Hint);
   end Set_Render_Driver_Hint;

   procedure Prefer_Render_Driver_Names (Names : String) is
      use Interfaces.C.Strings;
      C_Value : chars_ptr := New_String (Names);
   begin
      Set_Render_Driver_Hint (C_Value);
      Free (C_Value);
      Driver_Preferred := True;
      Preferred_Names := Ada.Strings.Unbounded.To_Unbounded_String (Names);
   end Prefer_Render_Driver_Names;

   procedure Prefer_Render_Driver (Driver : Adi.Build_Target.Render_Driver) is
   begin
      Prefer_Render_Driver_Names (Adi.Render_Drivers.Name (Driver));
   end Prefer_Render_Driver;

   procedure Prefer_Render_Driver (Drivers : Render_Driver_List) is
      function Names (From : Positive) return String is
        (Adi.Render_Drivers.Name (Drivers (From))
         & (if From < Drivers'Last then "," & Names (From + 1) else ""));
   begin
      Prefer_Render_Driver_Names (Names (Drivers'First));
   end Prefer_Render_Driver;

   --  Called after a renderer could not be built: clears the preference
   --  set here and logs why, so the next attempt gets SDL's default.
   --  False if there was none, as retrying would then fail the same way.
   function Drop_Render_Driver_Preference return Boolean is
   begin
      if not Driver_Preferred then
         return False;
      end if;
      --  Not SDL_GetError: SDL's cleanup after the failure replaces it
      Adi.Log.Warning
        ("render driver " & Ada.Strings.Unbounded.To_String (Preferred_Names)
         & " unavailable, using SDL's default");
      Set_Render_Driver_Hint (Interfaces.C.Strings.Null_Ptr);
      Driver_Preferred := False;
      return True;
   end Drop_Render_Driver_Preference;

   function New_Renderer
     (Win : Adi.SDL.Video.SDL_Window_Ptr) return SDL_Renderer_Ptr
   is
      use Interfaces.C.Strings;
      Ren : SDL_Renderer_Ptr := SDL_CreateRenderer (Win, Null_Ptr);
   begin
      if Ren = null and then Drop_Render_Driver_Preference then
         Ren := SDL_CreateRenderer (Win, Null_Ptr);
      end if;
      return Ren;
   end New_Renderer;

   --------------------
   -- Recover_Device --
   --------------------

   procedure Recover_Device (W : in out Window) is
      Budget : constant Adi.Texture_Cache.Byte_Count :=
        Get_Texture_Stats (W).Budget;
   begin
      Request_Redraw (W);

      --  SDL restores its textures itself here, and Adi draws into none:
      --  only what was on the screen is gone.
      if W.Internal.Device = Targets_Reset then
         W.Internal.Device := Working;
         return;
      end if;

      --  A new renderer after a reset too: SDL's own goes on with the
      --  debug text atlas, and on Android the GL context, that it lost.
      Adi.Render.Destroy (W.Ctx);
      if W.Internal.ren /= null then
         SDL_DestroyRenderer (W.Internal.ren);
      end if;
      W.Internal.ren := New_Renderer (W.Internal.win);
      Adi.Render.Create (W.Ctx, W.Internal.ren, Recovery => True);
      Adi.Render.Set_Texture_Budget (W.Ctx, Budget);
      if W.Internal.ren = null then
         raise Adi.SDL.SDL_Error with
           "the graphics device was lost and no renderer could be created: "
           & Interfaces.C.Strings.Value (Adi.SDL.SDL_GetError);
      end if;

      Apply_Render_Logical_Presentation (W);
      Adi.Log.Warning
        ("graphics device reset, now drawing with " & Render_Driver (W));
      W.Internal.Device := Working;

      declare
         Guard : Dispatch_Guard;
         pragma Unreferenced (Guard);
         H : constant Window_Handle := Get_Handle (W);
         procedure Call (CB : Device_Reset_Callback) is begin CB (H); end Call;
         procedure Emit is new Device_Reset_Signals.For_Each (Call);
      begin
         Emit (W.Device_Reset);
      end;
   end Recover_Device;

   -------------------
   -- Render_Driver --
   -------------------
   function Render_Driver (W : Window) return String is
      use Interfaces.C.Strings;
      Name : chars_ptr;
   begin
      if W.Internal.ren = null then
         return "";
      end if;
      Name := Adi.SDL.Render.SDL_GetRendererName (W.Internal.ren);
      if Name = Null_Ptr then
         return "";
      end if;
      return Value (Name);
   end Render_Driver;

   function Render_Driver (H : Window_Handle) return String is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr = null then
         return "";
      end if;
      return Render_Driver (Ptr.all);
   end Render_Driver;

   -------------------
   -- Create_Window --
   -------------------
   function Create_Window_Handle
     (Title     : String;
      S         : Size_2D;
      Maximized : Boolean := False) return Window_Handle is
     (Create_Window_Sized (Title, S, Maximized, Hidden => False));

   --  A Window around an SDL window and its renderer, registered. S is the
   --  SDL window size, in logical points on HiDPI platforms; Adi exposes
   --  pixels everywhere, so the framebuffer's pixel size is stored.
   function Adopt_Window
     (Win_Ptr : Adi.SDL.Video.SDL_Window_Ptr;
      Ren_Ptr : Adi.SDL.Render.SDL_Renderer_Ptr;
      S       : Size_2D) return Window_Handle
   is
      W : constant Window_Access := new Window;
      Pixel_Size : Size_2D := S;
      W_Px       : aliased int := 0;
      H_Px       : aliased int := 0;
   begin
      W.Internal := new Internal;
      W.Internal.win := Win_Ptr;
      W.Internal.ren := Ren_Ptr;
      Adi.Render.Create (W.Ctx, Ren_Ptr);
      if Adi.SDL.Video.SDL_GetWindowSizeInPixels
           (Win_Ptr, W_Px'Access, H_Px'Access)
      then
         Pixel_Size := (Width  => Pixel_Type (W_Px),
                        Height => Pixel_Type (H_Px));
      end if;
      W.Size := Pixel_Size;
      W.Geometry := (0.0, 0.0, Pixel_Size.Width, Pixel_Size.Height);
      Apply_Render_Logical_Presentation (W.all);
      if Refresh_DIP_Scale (W.all) then
         null;
      end if;
      Refresh_Viewport_Size (W.all);
      Register_Live_Window (W);
      SDL_Assert
        (Adi.SDL.Events.SDL_AddEventWatch
           (Note_Device_Event'Access, W.Internal.all'Address),
         "SDL_AddEventWatch");
      declare
         Id : constant Window_Stores.Object_Id :=
           Window_Stores.Register (Window_Class_Access (W));
      begin
         W.Store_Index := Natural (Id.Index);
         W.Store_Gen   := Natural (Id.Gen);
      end;
      Adi.Widget.Window_Bridge.Viewport_Changed (Get_Handle (W.all));
      return Get_Handle (W.all);
   end Adopt_Window;

   function Create_Window_Sized
     (Title     : String;
      S         : Size_2D;
      Maximized : Boolean;
      Hidden    : Boolean) return Window_Handle
   is
      use Interfaces.C.Strings;
      C_Title_Str : chars_ptr := New_String (Title);
      Win_Ptr : aliased Adi.SDL.Video.SDL_Window_Ptr;
      Ren_Ptr : aliased Adi.SDL.Render.SDL_Renderer_Ptr;
      Success : Adi.SDL.C_bool;
      Flags   : SDL_WindowFlags :=
        SDL_WINDOW_RESIZABLE or SDL_WINDOW_HIGH_PIXEL_DENSITY;
   begin
      if Maximized then
         Flags := Flags or SDL_WINDOW_MAXIMIZED;
      end if;
      if Hidden then
         Flags := Flags or SDL_WINDOW_HIDDEN;
      end if;
      Success := Adi.SDL.Render.SDL_CreateWindowAndRenderer
        (C_Title_Str,
         int (S.Width),
         int (S.Height),
         Flags,
         Win_Ptr,
         Ren_Ptr);
      --  On failure SDL has destroyed the window it made, so the retry
      --  creates both again
      if not Boolean (Success) and then Drop_Render_Driver_Preference then
         Success := Adi.SDL.Render.SDL_CreateWindowAndRenderer
           (C_Title_Str,
            int (S.Width),
            int (S.Height),
            Flags,
            Win_Ptr,
            Ren_Ptr);
      end if;
      Free (C_Title_Str);
      --  Not SDL_Assert: it never raises, and carrying on would
      --  register a Window holding null SDL pointers.
      if not Boolean (Success) or else Win_Ptr = null or else Ren_Ptr = null
      then
         raise Adi.SDL.SDL_Error with
           "SDL_CreateWindowAndRenderer failed: "
           & Interfaces.C.Strings.Value (Adi.SDL.SDL_GetError);
      end if;
      return Adopt_Window (Win_Ptr, Ren_Ptr, S);
   end Create_Window_Sized;


   ------------
   -- Update --
   ------------

   procedure Update (W : in out Window) is
   begin
      if Is_Valid (W.Focused_Widget)
        and then not Is_Focus_Candidate (W.Focused_Widget)
      then
         Set_Focused_Widget (W, Null_Handle);
      end if;

      if Is_Valid (W.Root) then
         Adi.Widget.Update (W.Root);
      end if;

      --  The length read each time: an update may reach a callback that
      --  closes an overlay.
      declare
         I : Positive := 1;
      begin
         while I <= Natural (W.Overlays.Length) loop
            declare
               OH : constant Widget_Handle := W.Overlays.Element (I);
            begin
               if Is_Valid (OH) then
                  Adi.Widget.Update (OH);
               end if;
            end;
            I := I + 1;
         end loop;
      end;
   end Update;

    procedure Render_Debug_Stats (W : Window) is
       --  SDL_RenderDebugText draws an 8 px-tall bitmap font at 1:1
       --  device pixels.  On HiDPI (Retina) the window's render target
       --  is in physical pixels, so without scaling the bar comes out
       --  microscopic.  Scale by the active DIP factor (clamped to 1.0
       --  so non-Retina output is unchanged).
       Scale  : constant Float :=
         Float'Max (1.0, Float (Get_Active_DIP_Scale));
       Bar_H  : constant Float := 16.0 * Scale;
       Win_H  : constant Float := Float (W.Size.Height);
       Win_W  : constant Float := Float (W.Size.Width);
       Bar    : aliased SDL_FRect :=
         (x => 0.0, y => Win_H - Bar_H, w => Win_W, h => Bar_H);
       FPS    : Natural := 0;

       Buf : String (1 .. 512);
       Len : Natural := 0;

       procedure Append (S : String) is
       begin
          for C of S loop
             Len := Len + 1;
             Buf (Len) := C;
          end loop;
       end Append;

       procedure Append_Nat (V : Natural; Width : Positive) is
          Img : constant String := Natural'Image (V);
          Num : constant String := Img (Img'First + 1 .. Img'Last);
       begin
          for I in 1 .. Width - Num'Length loop
             Append (" ");
          end loop;
          Append (Num);
       end Append_Nat;

       procedure Append_Ms (Us : Natural) is
          Ms    : constant Float := Float (Us) / 1000.0;
          Whole : constant Natural := Natural (Float'Floor (Ms));
          Frac  : constant Natural :=
            Natural (Float'Floor ((Ms - Float (Whole)) * 10.0));
       begin
          Append_Nat (Whole, 3);
          Append (".");
          Append_Nat (Frac, 1);
       end Append_Ms;

       C_Str  : Interfaces.C.Strings.chars_ptr;
       Dummy  : Adi.SDL.C_bool;
    begin
       if W.Stats_Last_DT > 0.0 then
          FPS := Natural (1.0 / W.Stats_Last_DT);
       end if;

       --  Single line: F:nnnnnnn  FPS:nnn  Upd:nn.n  Lay:nn.n  Draw:nn.n  Pres:nn.n  L:n(R)
       --  ... S:hits+memo/resolves  LC:calls+skips  P:hits/calls  SM:hits/misses
       Append ("F:");
       Append_Nat (W.Stats_Frame_No, 7);
       Append ("  FPS:");
       Append_Nat (FPS, 3);
       Append ("  Upd:");
       Append_Ms (W.Stats_Update_Us);
       Append ("  Lay:");
       Append_Ms (W.Stats_Layout_Us);
       Append ("  Draw:");
       Append_Ms (W.Stats_Draw_Us);
       Append ("  Pres:");
       Append_Ms (W.Stats_Present_Us);
       Append ("  L:");
       Append_Nat (W.Stats_Layout_Count, 1);
       Append ([1 => W.Stats_Layout_Reason]);
       Append ("  S:");
       Append_Nat (W.Stats_Style_Hits, 4);
       Append ("+");
       Append_Nat (W.Stats_Style_Memo_Hits, 4);
       Append ("/");
       Append_Nat (W.Stats_Style_Resolves, 4);
       Append ("  LC:");
       Append_Nat (W.Stats_Layout_Calls, 3);
       Append ("+");
       Append_Nat (W.Stats_Layout_Skips, 3);
       Append ("  P:");
       Append_Nat (W.Stats_Pref_Hits, 3);
       Append ("/");
       Append_Nat (W.Stats_Pref_Calls, 3);
       Append ("  SM:");
       Append_Nat (W.Stats_Sel_Memo_Hits, 3);
       Append ("/");
       Append_Nat (W.Stats_Sel_Memo_Misses, 3);

       Dummy := SDL_SetRenderDrawBlendMode
         (W.Internal.ren, SDL_BLENDMODE_BLEND);
       Dummy := SDL_SetRenderDrawColor (W.Internal.ren, 0, 0, 0, 200);
       Dummy := SDL_RenderFillRect (W.Internal.ren, Bar'Access);

       --  Draw text — scale the renderer so the debug font is legible
       --  on HiDPI.  Restore scale to 1:1 afterwards.
       Dummy := SDL_SetRenderDrawColor (W.Internal.ren, 180, 255, 180, 255);
       Dummy := SDL_SetRenderScale (W.Internal.ren, Scale, Scale);
       C_Str := Interfaces.C.Strings.New_String (Buf (1 .. Len));
       Dummy := SDL_RenderDebugText
         (W.Internal.ren,
          6.0,
          (Win_H - Bar_H + 2.0 * Scale) / Scale,
          C_Str);
       Interfaces.C.Strings.Free (C_Str);
       Dummy := SDL_SetRenderScale (W.Internal.ren, 1.0, 1.0);

       Dummy := SDL_SetRenderDrawBlendMode
         (W.Internal.ren, SDL_BLENDMODE_NONE);
    end Render_Debug_Stats;

    procedure Render (W : in out Window) is
       Guard                : Dispatch_Guard;
       pragma Unreferenced (Guard);
       Root_Valid           : Boolean;
       Root_Dirty           : Boolean;
       Overlay_Dirty        : Boolean;
       Root_Layout_Dirty    : Boolean;
       Overlay_Layout_Dirty : Boolean;
       Needs_Relayout       : Boolean;
       Render_Start : Time;
       Stage_Start  : Time;
    begin
       --  Keep unit conversion contexts in sync with current window state.
       Set_Active_Root_Font_Size
         (Length_To_Px (W.Root_Font_Size,
                        Root_Font_Size => Default_Root_Font_Size_Px));
       if Refresh_DIP_Scale (W) then
          Invalidate_For_Scale_Change (W);
       end if;
       Refresh_Viewport_Size (W);

       Root_Valid := Is_Valid (W.Root);
       Root_Dirty := Root_Valid and then Is_Dirty (W.Root);
       Overlay_Dirty := Is_Any_Overlay_Dirty (W);
       Root_Layout_Dirty := Root_Valid and then Is_Layout_Dirty (W.Root);
       Overlay_Layout_Dirty := Is_Any_Overlay_Layout_Dirty (W);
       Needs_Relayout :=
         W.Needs_Layout or else Root_Layout_Dirty or else Overlay_Layout_Dirty;

       --  Only render if something changed or a redraw was forced
       --  (e.g. window exposed by the compositor).
       if Root_Dirty or else Overlay_Dirty or else W.Force_Redraw
       then
          W.Force_Redraw := W.Redraw_After_Resize;
          W.Redraw_After_Resize := False;
          W.Stats_Frame_No := W.Stats_Frame_No + 1;
          W.Stats_Layout_Count := 0;
          Render_Start := Now;

          --  Only frames that are drawn count: ticks spent idle must not
          --  age cached textures and faces that had no chance to be
          --  used. Both run before anything this frame reads them. The
          --  face counter is process-wide, so with several windows up it
          --  moves once per window render rather than once per tick;
          --  Adi.Font.Advance_Frame says why that is immaterial.
          Adi.Render.Advance_Frame (W.Ctx);
          Adi.Font.Advance_Frame;

          Debug_Log
            ("render tick=" & Natural'Image (Debug_Tick_No)
             & " root_dirty=" & Boolean'Image (Root_Dirty)
             & " overlay_dirty=" & Boolean'Image (Overlay_Dirty)
             & " needs_relayout=" & Boolean'Image (Needs_Relayout));

          SDL_Assert (SDL_SetRenderDrawColor (W.Internal.ren, 255, 255, 255, 255), "SDL_SetRenderDrawColor");
          SDL_Assert (SDL_RenderClear (W.Internal.ren), "SDL_RenderClear");

          Stage_Start := Now;
          Update (W);
          W.Stats_Update_Us := Natural
            (To_Duration (Now - Stage_Start) * 1_000_000.0);

          Stage_Start := Now;
          if W.Needs_Layout then
             W.Stats_Layout_Reason := 'W';
          elsif Root_Layout_Dirty then
             W.Stats_Layout_Reason := 'R';
          elsif Overlay_Layout_Dirty then
             W.Stats_Layout_Reason := 'O';
          else
             W.Stats_Layout_Reason := '-';
          end if;
          if Needs_Relayout then
             if Root_Valid then
                Debug_Log ("relayout tick=" & Natural'Image (Debug_Tick_No));
                --  The minimum follows the content, which may have changed
                Set_Geometry (W.Root, Walked_Root_Geometry (W));
                declare
                   Walking : Walk_Guard (W'Access);
                   pragma Unreferenced (Walking);
                begin
                   Layout_Tree (W.Root);
                end;
                Adi.Widget.Update (W.Root);
                Apply_Window_Min_Size_From_Layout (W);
                W.Stats_Layout_Count := W.Stats_Layout_Count + 1;
             end if;

             --  The length read each time: an update may reach a
             --  callback that closes an overlay.
             declare
                I : Positive := 1;
             begin
                while I <= Natural (W.Overlays.Length) loop
                   declare
                      OH : constant Widget_Handle := W.Overlays.Element (I);
                   begin
                      if Is_Valid (OH) then
                         declare
                            Walking : Walk_Guard (W'Access);
                            pragma Unreferenced (Walking);
                         begin
                            Layout_Tree (OH);
                         end;
                         Adi.Widget.Update (OH);
                         W.Stats_Layout_Count := W.Stats_Layout_Count + 1;
                      end if;
                   end;
                   I := I + 1;
                end loop;
             end;

             W.Needs_Layout := False;
             W.Resize_Triggered_Layout := False;
          end if;
          W.Stats_Layout_Us := Natural
            (To_Duration (Now - Stage_Start) * 1_000_000.0);

          Stage_Start := Now;
          declare
             --  Drawing may not change the overlays (Tree_Busy).
             Walking : Walk_Guard (W'Access);
             pragma Unreferenced (Walking);
          begin
             if Root_Valid then
                Render_Tree (W.Root, W.Ctx);
             end if;

             for I in 1 .. Natural (W.Overlays.Length) loop
                declare
                   OH : constant Widget_Handle := W.Overlays.Element (I);
                begin
                   if Is_Valid (OH) then
                      Render_Tree (OH, W.Ctx);
                   end if;
                end;
             end loop;
          end;
          W.Stats_Draw_Us := Natural
            (To_Duration (Now - Stage_Start) * 1_000_000.0);

          --  After the draw, which resolves styles too, so the snapshot
          --  is the whole frame.
          W.Stats_Style_Resolves  := Adi.Widget.Get_Perf_Style_Resolves;
          W.Stats_Style_Hits      := Adi.Widget.Get_Perf_Style_Hits;
          W.Stats_Style_Memo_Hits := Adi.Widget.Get_Perf_Style_Memo_Hits;
          W.Stats_Style_Computes  := Adi.Widget.Get_Perf_Style_Computes;
          W.Stats_Layout_Calls    := Adi.Widget.Get_Perf_Layout_Calls;
          W.Stats_Layout_Skips    := Adi.Widget.Get_Perf_Layout_Skips;
          W.Stats_Pref_Calls      := Adi.Widget.Get_Perf_Pref_Calls;
          W.Stats_Pref_Hits       := Adi.Widget.Get_Perf_Pref_Hits;
          W.Stats_Tick_Visits     := Adi.Widget.Get_Perf_Tick_Visits;
          W.Stats_Sel_Memo_Hits   := Adi.Widget.Get_Perf_Selector_Memo_Hits;
          W.Stats_Sel_Memo_Misses :=
            Adi.Widget.Get_Perf_Selector_Memo_Misses;

          --  The counter fields stand and the counters still hold the
          --  same numbers, which is the pair Frame_Close_Hook exists to
          --  be read at.
          if Frame_Closed /= null then
             Frame_Closed.all;
          end if;

          --  The snapshot closes this frame and opens the next one's
          --  window here, so a frame's counters run from the end of the
          --  frame before it: its post-render callbacks, the events
          --  dispatched after them, the animation tick, and then this
          --  frame's own Update, layout and draw. A state change made
          --  from an event handler resolves two styles per part it
          --  touches, which is the most expensive style work the library
          --  does, and it belongs to the frame that draws its result.
          --  Update still runs inside the window, so Build_Items keeps
          --  the place the counters were reset for.
          Adi.Widget.Reset_Perf_Counters;

          W.Stats_Render_Us := Natural
            (To_Duration (Now - Render_Start) * 1_000_000.0);

          --  Debug stats overlay
          if W.Debug_Stats_On then
             Render_Debug_Stats (W);
          end if;

          declare
             Win_H : constant Window_Handle := Get_Handle (W);
             Ren   : constant Adi.SDL.Render.SDL_Renderer_Ptr := W.Internal.ren;
             procedure Call (CB : Post_Render_Proc) is
             begin CB (Win_H, Ren); end Call;
             procedure Emit is new Post_Render_Signals.For_Each (Call);
             Unused : Adi.SDL.C_bool;
          begin
             --  What a callback draws blends, whatever was drawn last.
             Unused := Adi.SDL.Render.SDL_SetRenderDrawBlendMode
               (Ren, Adi.SDL.Render.SDL_BLENDMODE_BLEND);
             Emit (W.Post_Render);
          end;

          Stage_Start := Now;
          SDL_Assert (SDL_RenderPresent (W.Internal.ren), "SDL_RenderPresent");
          W.Stats_Present_Us := Natural
            (To_Duration (Now - Stage_Start) * 1_000_000.0);
       else
          --  A tick that drew nothing has no frame to charge its work
          --  to, so it closes the window here. Otherwise an application
          --  that redraws on demand would hand the next frame it draws
          --  every animation tick it spent idle.
          Adi.Widget.Reset_Perf_Counters;
       end if;

       --  Per-frame callback (runs unconditionally, even when idle)
       declare
          Win_H : constant Window_Handle := Get_Handle (W);
          procedure Call (CB : Frame_Proc) is begin CB (Win_H); end Call;
          procedure Emit is new Frame_Signals.For_Each (Call);
       begin
          Emit (W.Frame);
       end;
    end Render;

   --  The window's own bookkeeping, past the refusals of Set_Root.
   procedure Place_Root (W : in out Window; Root : Widget_Handle) is
   begin
      Mark_Top (W.Root, False);
      W.Root := Root;
      Mark_Top (Root, True);
      if Is_Valid (W.Root) then
         Set_Geometry (W.Root, Walked_Root_Geometry (W));
         W.Needs_Layout := True;
         W.Resize_Triggered_Layout := False;
      end if;
      Apply_Window_Min_Size_From_Layout (W);
   end Place_Root;

   procedure Set_Root (W : in out Window; Root : Widget_Handle) is
   begin
      Refuse_If_Destroying (W, Root);
      if Root /= W.Root then
         Refuse_If_Placed (Root);
      end if;
      Place_Root (W, Root);
   end Set_Root;

   procedure Set_Root (H : Window_Handle; Root : Widget_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Set_Root (Ptr.all, Root);
      end if;
   end Set_Root;


   function Get_Root_Handle (W : Window) return Widget_Handle is
   begin
      return W.Root;
   end Get_Root_Handle;

   function Get_Root_Handle (H : Window_Handle) return Widget_Handle is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr = null then
         return Null_Handle;
      end if;
      return Get_Root_Handle (Ptr.all);
   end Get_Root_Handle;

   procedure Set_Enforce_Layout_Min_Size
     (W       : in out Window;
      Enabled : Boolean := True)
   is
      Ignored : Adi.SDL.C_bool;
   begin
      W.Enforce_Layout_Min_Size := Enabled;
      if Enabled then
         Apply_Window_Min_Size_From_Layout (W);
      elsif W.Internal /= null and then W.Internal.win /= null then
         Ignored := Adi.SDL.Video.SDL_SetWindowMinimumSize (W.Internal.win, 1, 1);
         W.Applied_Min_W := 1;
         W.Applied_Min_H := 1;
      end if;
   end Set_Enforce_Layout_Min_Size;

   procedure Set_Enforce_Layout_Min_Size
     (H       : Window_Handle;
      Enabled : Boolean := True)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Set_Enforce_Layout_Min_Size (Ptr.all, Enabled);
      end if;
   end Set_Enforce_Layout_Min_Size;

   function Get_Enforce_Layout_Min_Size (W : Window) return Boolean is
   begin
      return W.Enforce_Layout_Min_Size;
   end Get_Enforce_Layout_Min_Size;

   function Get_Enforce_Layout_Min_Size (H : Window_Handle) return Boolean is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         return Get_Enforce_Layout_Min_Size (Ptr.all);
      end if;
      return False;
   end Get_Enforce_Layout_Min_Size;

   procedure Set_UI_Scale (W : in out Window; Scale : Pixel_Type) is
      Before : constant Pixel_Type := Get_Active_UI_Scale;
   begin
      Set_Active_UI_Scale (Scale);
      if abs (Get_Active_UI_Scale - Before) > 0.0001 then
         Invalidate_For_Scale_Change (W);
         Adi.Widget.Window_Bridge.Viewport_Changed (Get_Handle (W));
      end if;
   end Set_UI_Scale;

   procedure Set_UI_Scale (H : Window_Handle; Scale : Pixel_Type) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Set_UI_Scale (Ptr.all, Scale);
      end if;
   end Set_UI_Scale;

   function Get_UI_Scale (W : Window) return Pixel_Type is
      pragma Unreferenced (W);
   begin
      return Get_Active_UI_Scale;
   end Get_UI_Scale;

   function Get_UI_Scale (H : Window_Handle) return Pixel_Type is
      pragma Unreferenced (H);
   begin
      return Get_Active_UI_Scale;
   end Get_UI_Scale;

   procedure Set_Text_Scale (W : in out Window; Scale : Pixel_Type) is
      Before : constant Pixel_Type := Get_Active_Text_Scale;
   begin
      Set_Active_Text_Scale (Scale);
      if abs (Get_Active_Text_Scale - Before) > 0.0001 then
         Invalidate_For_Scale_Change (W);
      end if;
   end Set_Text_Scale;

   procedure Set_Text_Scale (H : Window_Handle; Scale : Pixel_Type) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Set_Text_Scale (Ptr.all, Scale);
      end if;
   end Set_Text_Scale;

   function Get_Text_Scale (W : Window) return Pixel_Type is
      pragma Unreferenced (W);
   begin
      return Get_Active_Text_Scale;
   end Get_Text_Scale;

   function Get_Text_Scale (H : Window_Handle) return Pixel_Type is
      pragma Unreferenced (H);
   begin
      return Get_Active_Text_Scale;
   end Get_Text_Scale;

   procedure Set_Root_Font_Size
     (W    : in out Window;
      Size : CSS_Styles.Length_Value)
   is
   begin
      if W.Root_Font_Size /= Size then
         W.Root_Font_Size := Size;
         Invalidate_For_Scale_Change (W);
      end if;
   end Set_Root_Font_Size;

   procedure Set_Root_Font_Size
     (H    : Window_Handle;
      Size : CSS_Styles.Length_Value)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Set_Root_Font_Size (Ptr.all, Size);
      end if;
   end Set_Root_Font_Size;

   function Get_Root_Font_Size (W : Window) return CSS_Styles.Length_Value is
   begin
      return W.Root_Font_Size;
   end Get_Root_Font_Size;

   function Get_Root_Font_Size (H : Window_Handle)
     return CSS_Styles.Length_Value
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         return Ptr.Root_Font_Size;
      end if;
      return (Amount => Float (Default_Root_Font_Size_Px), Unit => CSS_Styles.Px);
   end Get_Root_Font_Size;

   procedure Maximize (W : in out Window) is
      Ignored : Adi.SDL.C_bool;
   begin
      Ignored := Adi.SDL.Video.SDL_MaximizeWindow (W.Internal.win);
   end Maximize;

   procedure Maximize (H : Window_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then Maximize (Ptr.all); end if;
   end Maximize;

   procedure Minimize (W : in out Window) is
      Ignored : Adi.SDL.C_bool;
   begin
      Ignored := Adi.SDL.Video.SDL_MinimizeWindow (W.Internal.win);
   end Minimize;

   procedure Minimize (H : Window_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then Minimize (Ptr.all); end if;
   end Minimize;

   procedure Restore (W : in out Window) is
      Ignored : Adi.SDL.C_bool;
   begin
      Ignored := Adi.SDL.Video.SDL_RestoreWindow (W.Internal.win);
   end Restore;

   procedure Restore (H : Window_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then Restore (Ptr.all); end if;
   end Restore;

   procedure Set_Fullscreen (W : in out Window; Enabled : Boolean) is
      Ignored : Adi.SDL.C_bool;
   begin
      Ignored := Adi.SDL.Video.SDL_SetWindowFullscreen
        (W.Internal.win, Adi.SDL.C_bool (Enabled));
   end Set_Fullscreen;

   procedure Set_Fullscreen (H : Window_Handle; Enabled : Boolean) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then Set_Fullscreen (Ptr.all, Enabled); end if;
   end Set_Fullscreen;

   function Is_Maximized (W : Window) return Boolean is
   begin
      return (Adi.SDL.Video.SDL_GetWindowFlags (W.Internal.win)
              and Adi.SDL.Video.SDL_WINDOW_MAXIMIZED) /= 0;
   end Is_Maximized;

   function Is_Maximized (H : Window_Handle) return Boolean is
      Ptr : constant Window_Access := Live (H);
   begin
      return Ptr /= null and then Is_Maximized (Ptr.all);
   end Is_Maximized;

   function Is_Minimized (W : Window) return Boolean is
   begin
      return (Adi.SDL.Video.SDL_GetWindowFlags (W.Internal.win)
              and Adi.SDL.Video.SDL_WINDOW_MINIMIZED) /= 0;
   end Is_Minimized;

   function Is_Minimized (H : Window_Handle) return Boolean is
      Ptr : constant Window_Access := Live (H);
   begin
      return Ptr /= null and then Is_Minimized (Ptr.all);
   end Is_Minimized;

   function Is_Fullscreen (W : Window) return Boolean is
   begin
      return (Adi.SDL.Video.SDL_GetWindowFlags (W.Internal.win)
              and Adi.SDL.Video.SDL_WINDOW_FULLSCREEN) /= 0;
   end Is_Fullscreen;

   function Is_Fullscreen (H : Window_Handle) return Boolean is
      Ptr : constant Window_Access := Live (H);
   begin
      return Ptr /= null and then Is_Fullscreen (Ptr.all);
   end Is_Fullscreen;

   procedure Connect_Tick (W : in out Window; CB : Tick_Callback) is
   begin
      W.Tick_Sig.Connect (CB);
   end Connect_Tick;

   procedure Connect_Tick
     (H : Window_Handle;
      CB : Tick_Callback)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Connect_Tick (Ptr.all, CB);
      end if;
   end Connect_Tick;

   function Connect_Tick (W : in out Window; CB : Tick_Callback)
      return Tick_Signals.Connection_Id is
   begin
      return W.Tick_Sig.Connect (CB);
   end Connect_Tick;

   procedure Disconnect_Tick
     (W : in out Window; Id : Tick_Signals.Connection_Id) is
   begin
      W.Tick_Sig.Disconnect (Id);
   end Disconnect_Tick;

   procedure Connect_Key_Down (W : in out Window; CB : Key_Down_Callback) is
   begin
      W.Key_Down_Sig.Connect (CB);
   end Connect_Key_Down;

   procedure Connect_Key_Down
     (H  : Window_Handle;
      CB : Key_Down_Callback)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Connect_Key_Down (Ptr.all, CB);
      end if;
   end Connect_Key_Down;

   function Connect_Key_Down
     (W : in out Window; CB : Key_Down_Callback)
      return Key_Down_Signals.Connection_Id is
   begin
      return W.Key_Down_Sig.Connect (CB);
   end Connect_Key_Down;

   procedure Disconnect_Key_Down
     (W : in out Window; Id : Key_Down_Signals.Connection_Id) is
   begin
      W.Key_Down_Sig.Disconnect (Id);
   end Disconnect_Key_Down;

   procedure Add_Overlay (W : in out Window; Overlay : Widget_Handle) is
   begin
      Refuse_If_Walked (W);
      Refuse_If_Destroying (W, Overlay);
      if not Is_Valid (Overlay) then
         return;
      end if;

      --  One of its overlays already goes last.
      declare
         Existing : constant Natural := Overlay_Index (W, Overlay);
      begin
         if Existing > 0 then
            W.Overlays.Delete (Existing);
         else
            Refuse_If_Placed (Overlay);
         end if;
      end;

      W.Overlays.Append (Overlay);
      Mark_Top (Overlay, True);
      Mark_Dirty (Overlay);
      if Is_Valid (W.Root) then
         Mark_Dirty (W.Root);
      end if;
      W.Needs_Layout := True;
   end Add_Overlay;

   procedure Remove_Overlay (W : in out Window; Overlay : Widget_Handle) is
      Existing : Natural;
   begin
      Refuse_If_Walked (W);
      if not Is_Valid (Overlay) then
         return;
      end if;

      Existing := Overlay_Index (W, Overlay);
      if Existing = 0 then
         return;
      end if;

      --  Out of the window before its focus is released: losing focus
      --  may reach application code, which then finds the overlays as
      --  they are and cannot focus into this one again.
      W.Overlays.Delete (Existing);
      Mark_Top (Overlay, False);
      if Is_Valid (W.Root) then
         Mark_Dirty (W.Root);
      end if;
      W.Needs_Layout := True;
      Clear_Widget_Refs_In_Subtree (W, Overlay);
   end Remove_Overlay;

   procedure Clear_Overlays (W : in out Window) is
   begin
      Refuse_If_Walked (W);
      if W.Overlays.Is_Empty then
         return;
      end if;

      --  Out of the window before their focus is released, as in
      --  Remove_Overlay; released over a copy. An overlay added by a
      --  callback meanwhile stays.
      declare
         Cleared : constant Overlay_Vectors.Vector := W.Overlays;
      begin
         W.Overlays.Clear;
         for OH of Cleared loop
            Mark_Top (OH, False);
         end loop;
         if Is_Valid (W.Root) then
            Mark_Dirty (W.Root);
         end if;
         W.Needs_Layout := True;
         for OH of Cleared loop
            Clear_Widget_Refs_In_Subtree (W, OH);
         end loop;
      end;
   end Clear_Overlays;

   function Overlay_Count (H : Window_Handle) return Natural is
   begin
      if not Is_Valid (H) then
         return 0;
      end if;
      declare
         R : constant Window_Ref := Borrow (H);
      begin
         return Overlay_Count (R.Ptr.all);
      end;
   end Overlay_Count;

   function Overlay_Count (W : Window) return Natural is
   begin
      return Natural (W.Overlays.Length);
   end Overlay_Count;

   function Get_Overlay_Handle (W : Window; Index : Positive)
      return Widget_Handle
   is
   begin
      return W.Overlays.Element (Index);
   end Get_Overlay_Handle;

   function Get_Overlay_Handle (H : Window_Handle; Index : Positive)
      return Widget_Handle
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr = null or else Index > Overlay_Count (Ptr.all) then
         return Null_Handle;
      end if;
      return Get_Overlay_Handle (Ptr.all, Index);
   end Get_Overlay_Handle;

   function Get_Focus_Handle (W : Window) return Widget_Handle is
   begin
      return W.Focused_Widget;
   end Get_Focus_Handle;

   function Get_Focus_Handle (H : Window_Handle) return Widget_Handle is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr = null then
         return Null_Handle;
      end if;
      return Get_Focus_Handle (Ptr.all);
   end Get_Focus_Handle;

   procedure Add_Overlay (H : Window_Handle; Overlay : Widget_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Add_Overlay (Ptr.all, Overlay);
      end if;
   end Add_Overlay;

   --  Remove_Overlay, Clear_Overlays and Set_Focus borrow: releasing
   --  the focus reaches application code, which may destroy the window.
   procedure Remove_Overlay (H : Window_Handle; Overlay : Widget_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         declare
            R : constant Window_Ref := Borrow (H);
         begin
            Remove_Overlay (R.Ptr.all, Overlay);
         end;
      end if;
   end Remove_Overlay;

   function Get_Size (H : Window_Handle) return Size_2D is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         return Get_Size (Ptr.all);
      end if;
      return (0.0, 0.0);
   end Get_Size;

   procedure Clear_Overlays (H : Window_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         declare
            R : constant Window_Ref := Borrow (H);
         begin
            Clear_Overlays (R.Ptr.all);
         end;
      end if;
   end Clear_Overlays;

   procedure Render (H : Window_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Render (Ptr.all);
      end if;
   end Render;

   procedure Handle_Resize (H : Window_Handle; New_Size : Size_2D) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Handle_Resize (Ptr.all, New_Size);
      end if;
   end Handle_Resize;

   function Get_SDL_Window (H : Window_Handle) return SDL_Window_Ptr is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         return Get_SDL_Window (Ptr.all);
      end if;
      return null;
   end Get_SDL_Window;

   procedure On_Mouse_Wheel
      (H                : Window_Handle;
       X, Y             : Pixel_Type;
       Delta_X, Delta_Y : Pixel_Type)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Mouse_Wheel (Ptr.all, X, Y, Delta_X, Delta_Y);
      end if;
   end On_Mouse_Wheel;

   procedure On_Key_Down
      (H        : Window_Handle;
       Scancode : Adi.SDL.Events.SDL_Scancode;
       Keycode  : Adi.SDL.Events.SDL_Keycode;
       Key_Mod  : Adi.SDL.Events.SDL_Keymod;
       Repeat   : Boolean)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Key_Down (Ptr.all, Scancode, Keycode, Key_Mod, Repeat);
      end if;
   end On_Key_Down;

   procedure On_Key_Up
      (H        : Window_Handle;
       Scancode : Adi.SDL.Events.SDL_Scancode;
       Key_Mod  : Adi.SDL.Events.SDL_Keymod;
       Repeat   : Boolean)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Key_Up (Ptr.all, Scancode, Key_Mod, Repeat);
      end if;
   end On_Key_Up;

   procedure Clear_Widget_Refs_In_Subtree
     (W      : in out Window;
      Target : Widget_Handle)
   is
   begin
      if not Is_Valid (Target) then
         return;
      end if;

      --  Focus last: releasing hover and press reaches no application
      --  code, losing focus may.
      if Is_Valid (W.Hovered_Widget)
        and then Is_In_Subtree (Target, W.Hovered_Widget)
      then
         Release_Hover_In_Subtree (W, Target);
      end if;

      if Is_Valid (W.Pressed_Widget)
        and then Is_In_Subtree (Target, W.Pressed_Widget)
      then
         Release_Pressed_Widget (W);
      end if;

      if Is_Valid (W.Focused_Widget)
        and then Is_In_Subtree (Target, W.Focused_Widget)
      then
         Set_Focused_Widget (W, Null_Handle);
      end if;
   end Clear_Widget_Refs_In_Subtree;

   ------------------
   -- Get_Renderer --
   ------------------

   function Get_SDL_Window (W : Window) return Adi.SDL.Video.SDL_Window_Ptr is
   begin
      if W.Internal = null then
         return null;
      end if;
      return W.Internal.win;
   end Get_SDL_Window;

   function Get_Renderer (W : in out Window) return SDL_Renderer_Ptr is
   begin
      return W.Internal.ren;
   end Get_Renderer;

   ---------------------
   -- Point_In_Widget --
   ---------------------

   function Point_In_Widget (Wgt : Widget_Handle; X, Y : Pixel_Type) return Boolean is
      G : Rectangle;
   begin
      if not Is_Valid (Wgt) then
         return False;
      end if;

      G := Get_Geometry (Wgt);
      return X >= G.X and then X <= G.X + G.Width and then
             Y >= G.Y and then Y <= G.Y + G.Height;
   end Point_In_Widget;


   ---------------------------------
   -- Map_Window_Point_To_Widget --
   --
   --  Window coordinates are what the pointer reports; widget geometry
   --  is stored unshifted by scrolling. Rendering bridges the two by
   --  translating children of a scrolled widget, so a point handed to a
   --  widget has to be translated the same way before that widget can
   --  compare it against its own geometry.
   --
   --  Adds the scroll offset of every ancestor of Target, excluding
   --  Target itself: a widget's own scrolling moves its children, not
   --  the widget.
   ---------------------------------

   function Ancestor_Scroll_Offset_X (Target : Widget_Handle) return Pixel_Type
   is
      Node : Widget_Handle := Get_Parent_Handle (Target);
      Sum  : Pixel_Type := 0.0;
   begin
      while Is_Valid (Node) loop
         Sum := Sum + Get_Scroll_Offset_X (Node);
         Node := Get_Parent_Handle (Node);
      end loop;
      return Sum;
   end Ancestor_Scroll_Offset_X;

   function Ancestor_Scroll_Offset_Y (Target : Widget_Handle) return Pixel_Type
   is
      Node : Widget_Handle := Get_Parent_Handle (Target);
      Sum  : Pixel_Type := 0.0;
   begin
      while Is_Valid (Node) loop
         Sum := Sum + Get_Scroll_Offset_Y (Node);
         Node := Get_Parent_Handle (Node);
      end loop;
      return Sum;
   end Ancestor_Scroll_Offset_Y;

   procedure Map_Window_Point_To_Widget
     (Target : Widget_Handle;
      X, Y   : in out Pixel_Type) is
   begin
      X := X + Ancestor_Scroll_Offset_X (Target);
      Y := Y + Ancestor_Scroll_Offset_Y (Target);
   end Map_Window_Point_To_Widget;

   function Geometry_In_Window (Wgt : Widget_Handle) return Rectangle is
   begin
      return To_Window_Space (Wgt, Get_Geometry (Wgt));
   end Geometry_In_Window;

   function To_Window_Space
     (Wgt : Widget_Handle; R : Rectangle) return Rectangle is
   begin
      if not Is_Valid (Wgt) then
         return R;
      end if;
      return (X      => R.X - Ancestor_Scroll_Offset_X (Wgt),
              Y      => R.Y - Ancestor_Scroll_Offset_Y (Wgt),
              Width  => R.Width,
              Height => R.Height);
   end To_Window_Space;

   --  Each pairs with Mapped_Y: a point handed to a widget is mapped on
   --  both axes or it lands beside where it was aimed.
   function Mapped_X
     (Target : Widget_Handle; X, Y : Pixel_Type) return Pixel_Type
   is
      Mx : Pixel_Type := X;
      My : Pixel_Type := Y;
   begin
      Map_Window_Point_To_Widget (Target, Mx, My);
      return Mx;
   end Mapped_X;

   function Mapped_Y
     (Target : Widget_Handle; X, Y : Pixel_Type) return Pixel_Type
   is
      Mx : Pixel_Type := X;
      My : Pixel_Type := Y;
   begin
      Map_Window_Point_To_Widget (Target, Mx, My);
      return My;
   end Mapped_Y;

   function Find_Widget_At (W : Window; X, Y : Pixel_Type) return Widget_Handle is

      function Find_Deepest
        (Parent   : Widget_Handle;
         Hit_X    : Pixel_Type;
         Hit_Y    : Pixel_Type;
         Parent_Visibility : Visibility_Value) return Widget_Handle
      is
         Child_H  : Widget_Handle;
         Found    : Widget_Handle;
         Child_X  : Pixel_Type;
         Child_Y  : Pixel_Type;
         Node_Visibility : Visibility_Value;
      begin
         if not Is_Valid (Parent) then
            return Null_Handle;
         end if;

         if not Widget_Participates (Parent) then
            return Null_Handle;
         end if;

         Node_Visibility :=
           Resolve_Effective_Visibility (Parent, Parent_Visibility);

         if not Point_In_Widget (Parent, Hit_X, Hit_Y) then
            return Null_Handle;
         end if;

         --  When parent scrolls, children are rendered shifted by
         --  minus its offsets.  Reverse the shift so the hit coordinate
         --  maps to the child's stored (unshifted) geometry.  A
         --  horizontal offset is negative right to left.
         Child_X := Hit_X + Get_Scroll_Offset_X (Parent);
         Child_Y := Hit_Y + Get_Scroll_Offset_Y (Parent);

         --  Check children in reverse order (last added = on top)
         for I in reverse 1 .. Child_Count (Parent) loop
            Child_H := Get_Child_Handle (Parent, I);
            Found := Find_Deepest (Child_H, Child_X, Child_Y, Node_Visibility);
            if Is_Valid (Found) then
               return Found;
            end if;
         end loop;

         --  No child contains point, return this widget only when it is
         --  effectively visible. Hidden parents can still expose visible
         --  descendants via explicit visibility overrides.
         if Node_Visibility = Visibility_Visible then
            return Parent;
         end if;
         return Null_Handle;
      end Find_Deepest;

   begin
      for I in reverse 1 .. Natural (W.Overlays.Length) loop
         declare
            Overlay : constant Widget_Handle := W.Overlays.Element (I);
            Found   : Widget_Handle;
         begin
            if not Is_Valid (Overlay) then
               null;
            else
               Found := Find_Deepest (Overlay, X, Y, Visibility_Visible);
               if Is_Valid (Found) then
                  return Found;
               end if;
            end if;
         end;
      end loop;

      return Find_Deepest (W.Root, X, Y, Visibility_Visible);
   end Find_Widget_At;

   function Find_Widget_At_With_Flag
     (W    : Window;
      X, Y : Pixel_Type;
      F    : Widget_Flag) return Widget_Handle
   is
      --  Whatever is visually on top owns the point, so the search starts
      --  there and walks up. Looking for the deepest widget *carrying the
      --  flag* instead skips past whatever covers it: a dialog with
      --  nothing focusable under the cursor let the focus search fall
      --  through to the root tree and focus the widget behind it, whose
      --  focus ring then lit up through the dialog.
      --
      --  Walking ancestors keeps the bubbling the filter was there for:
      --  a click on the label inside a button still finds the button.
      Node : Widget_Handle := Find_Widget_At (W, X, Y);
   begin
      while Is_Valid (Node) loop
         if Has_Flag (Node, F) then
            return Node;
         end if;
         Node := Get_Parent_Handle (Node);
      end loop;

      return Null_Handle;
   end Find_Widget_At_With_Flag;

   --  Walks ancestors for the same reason the filtered search above
   --  does: a wheel over a label inside a scrolling panel is the
   --  panel's. Across or down: a row scrolling across inside a page
   --  scrolling down takes the one and passes the other up.
   function Find_Scrolling_Widget_At
     (W      : Window;
      X, Y   : Pixel_Type;
      Across : Boolean := False) return Widget_Handle
   is
      Node : Widget_Handle := Find_Widget_At (W, X, Y);
   begin
      while Is_Valid (Node) loop
         if (if Across then Adi.Widget.Is_Scroll_Enabled_X (Node)
             else Adi.Widget.Is_Scroll_Enabled_Y (Node))
         then
            return Node;
         end if;
         Node := Get_Parent_Handle (Node);
      end loop;

      return Null_Handle;
   end Find_Scrolling_Widget_At;

   function Find_Scroll_Widget_At
     (W    : Window;
      X, Y : Pixel_Type) return Widget_Handle
   is
      Node : Widget_Handle := Find_Widget_At (W, X, Y);
   begin
      --  Each candidate sits under a different set of scrolled
      --  ancestors, so the point is re-mapped per candidate rather than
      --  translated once for the whole walk.
      while Is_Valid (Node) loop
         if Is_Scrollbar_Part
              (Get_Part_At (Node, Mapped_X (Node, X, Y), Mapped_Y (Node, X, Y)))
         then
            return Node;
         end if;
         Node := Get_Parent_Handle (Node);
      end loop;

      return Null_Handle;
   end Find_Scroll_Widget_At;

   ---------------------------------------------------------------------------
   --  Hover bookkeeping.
   --
   --  The widgets carrying State_Hovered are exactly the ancestor chain
   --  of W.Hovered_Widget, and the part-level hover lives on that widget
   --  alone.  Every path that changes what is hovered goes through these
   --  so the two never disagree.
   ---------------------------------------------------------------------------

   Max_Ancestor_Depth : constant := 64;
   type Widget_Chain is array (Positive range <>) of Widget_Handle;

   procedure Build_Hover_Chain
     (Start : Widget_Handle;
      Chain : out Widget_Chain;
      Count : out Natural)
   is
      Node : Widget_Handle := Start;
   begin
      Count := 0;
      while Is_Valid (Node) and then Count < Chain'Length loop
         Count := Count + 1;
         Chain (Count) := Node;
         Node := Get_Parent_Handle (Node);
      end loop;
   end Build_Hover_Chain;

   function In_Chain
     (Node  : Widget_Handle;
      Chain : Widget_Chain;
      Count : Natural) return Boolean is
   begin
      for I in 1 .. Count loop
         if Chain (I) = Node then
            return True;
         end if;
      end loop;
      return False;
   end In_Chain;

   procedure Update_Hover_Ancestors
     (Old_Node : Widget_Handle;
      New_Node : Widget_Handle)
   is
      Old_Chain : Widget_Chain (1 .. Max_Ancestor_Depth);
      New_Chain : Widget_Chain (1 .. Max_Ancestor_Depth);
      Old_Count : Natural := 0;
      New_Count : Natural := 0;
   begin
      Build_Hover_Chain (Old_Node, Old_Chain, Old_Count);
      Build_Hover_Chain (New_Node, New_Chain, New_Count);

      for I in 1 .. Old_Count loop
         if not In_Chain (Old_Chain (I), New_Chain, New_Count) then
            Set_Hovered (Old_Chain (I), False);
         end if;
      end loop;

      for I in 1 .. New_Count loop
         if not In_Chain (New_Chain (I), Old_Chain, Old_Count) then
            Set_Hovered (New_Chain (I), True);
         end if;
      end loop;
   end Update_Hover_Ancestors;

   procedure Clear_Hover_For_Part
     (Target : Widget_Handle;
      P      : Part_Kind) is
   begin
      Set_Part_State (Target, P, Adi.Widget_Styles.State_Hovered, False);
      --  Knob sits on top of scroll track; clear both when leaving knob.
      if P in Knob_Part | Knob_X_Part then
         Set_Part_State (Target, (if P = Knob_Part then Scroll_Part
                                  else Scroll_X_Part),
                         Adi.Widget_Styles.State_Hovered, False);
      end if;
   end Clear_Hover_For_Part;

   procedure Set_Hover_For_Part
     (Target : Widget_Handle;
      P      : Part_Kind) is
   begin
      Set_Part_State (Target, P, Adi.Widget_Styles.State_Hovered, True);
      --  Hovering knob should also visually highlight the track beneath it.
      if P in Knob_Part | Knob_X_Part then
         Set_Part_State (Target, (if P = Knob_Part then Scroll_Part
                                  else Scroll_X_Part),
                         Adi.Widget_Styles.State_Hovered, True);
      end if;
   end Set_Hover_For_Part;

   function Part_Under_Pointer (W : Window; H : Widget_Handle) return Part_Kind
   is (if Is_Valid (H)
       then Get_Part_At (H, Mapped_X (H, W.Mouse_X, W.Mouse_Y),
                         Mapped_Y (H, W.Mouse_X, W.Mouse_Y))
       else Main_Part);

   procedure Move_Hover
     (W : in out Window; To : Widget_Handle; Part : Part_Kind) is
   begin
      Update_Hover_Ancestors (W.Hovered_Widget, To);
      Clear_Hover_For_Part (W.Hovered_Widget, W.Hovered_Part);
      Set_Hover_For_Part (To, Part);
      W.Hovered_Widget := To;
      W.Hovered_Part := Part;
   end Move_Hover;

   --  Installed as Adi.Widget's Hover_In_Window.
   procedure Hover_In_Host (H : Widget_Handle) is
      Host : constant Window_Access := Live (Find_Host_Window (H));
   begin
      if Host /= null then
         Move_Hover (Host.all, H, Main_Part);
      end if;
   end Hover_In_Host;

   --  Hover is withdrawn from the subtree rooted at Root.  The pointer
   --  has not moved, so the first ancestor outside that subtree is still
   --  under it: it keeps its hover and takes over as the hovered widget.
   --  For a standalone root -- an overlay -- there is no such ancestor
   --  and the chain clears entirely.
   procedure Release_Hover_In_Subtree
     (W    : in out Window;
      Root : Widget_Handle)
   is
      Anchor : constant Widget_Handle := Get_Parent_Handle (Root);
   begin
      Move_Hover (W, Anchor, Part_Under_Pointer (W, Anchor));
   end Release_Hover_In_Subtree;

   --  Pressed state, unlike hover, is only ever held by the pressed
   --  widget itself, so there is no chain to walk.
   procedure Release_Pressed_Widget (W : in out Window) is
   begin
      --  A scrollbar drag is held by the widget as well as by the
      --  window, and the release that would have ended it is never
      --  going to arrive.
      if W.Scroll_Claimed then
         Handle_Scroll_Mouse_Up (W.Pressed_Widget, Left_Button);
      end if;

      Set_Part_State (W.Pressed_Widget, W.Pressed_Part,
                      Adi.Widget_Styles.State_Pressed, False);
      Set_Pressed (W.Pressed_Widget, False);

      W.Pressed_Widget := Null_Handle;
      W.Pressed_Part   := Main_Part;
      W.Scroll_Claimed := False;
   end Release_Pressed_Widget;

   --------------------------
   -- Start_Text_Input_For --
   --------------------------

   Type_Key        : constant Interfaces.C.Strings.chars_ptr :=
     Interfaces.C.Strings.New_String
       (Adi.SDL.Properties.Prop_Textinput_Type_Number);
   Autocorrect_Key : constant Interfaces.C.Strings.chars_ptr :=
     Interfaces.C.Strings.New_String
       (Adi.SDL.Properties.Prop_Textinput_Autocorrect_Boolean);

   --  Text input for the widget with the focus. A screen keyboard comes
   --  up with it, so there only for one that takes a letter key, as text
   --  widgets do; again for the one that had the focus, as the user may
   --  have put it away.
   procedure Start_Text_Input_For (W : Window; Focus : Widget_Handle) is
      use Adi.SDL.Properties;
      Props  : SDL_PropertiesID := Invalid_Properties;
      Ignore : Adi.SDL.C_bool;
   begin
      if Takes_Key (Focus, Adi.SDL.Events.SDL_SCANCODE_A, 0)
        or else not Boolean (Adi.SDL.Video.SDL_HasScreenKeyboardSupport)
      then
         if Takes_Password (Focus) then
            Props := SDL_CreateProperties;
            Ignore := SDL_SetNumberProperty
              (Props, Type_Key, Textinput_Type_Text_Password_Hidden);
            Ignore := SDL_SetBooleanProperty
              (Props, Autocorrect_Key, Adi.SDL.C_bool'(False));
         end if;
         Ignore := Adi.SDL.Video.SDL_StartTextInputWithProperties
           (W.Internal.win, Props);
         if Props /= Invalid_Properties then
            SDL_DestroyProperties (Props);
         end if;
      else
         Ignore := Adi.SDL.Video.SDL_StopTextInput (W.Internal.win);
      end if;
   end Start_Text_Input_For;

   ------------------------
   -- Set_Focused_Widget --
   ------------------------

   --  On_Focus_Lost and On_Focus_Gained may reach application code that
   --  moves focus again or closes what holds it, so the window's focus
   --  is written before each: such a call sees the change made. A focus
   --  change made under On_Focus_Lost, to null included, wins over this
   --  one.
   procedure Set_Focused_Widget
     (W         : in out Window;
      New_Focus : Widget_Handle)
   is
      Candidate : Widget_Handle := New_Focus;
      Old       : constant Widget_Handle := W.Focused_Widget;
      Ignore    : Adi.SDL.C_bool;
      Request   : Focus_Request_Count;
   begin
      W.Focus_Requests := W.Focus_Requests + 1;
      Request := W.Focus_Requests;

      if Is_Valid (Candidate) and then not Is_Focus_Candidate (Candidate) then
         Candidate := Null_Handle;
      end if;

      if Candidate = Old then
         if Is_Valid (Candidate) then
            Start_Text_Input_For (W, Candidate);
         end if;
         return;
      end if;

      W.Focused_Widget := Null_Handle;
      if Is_Valid (Old) then
         Set_Focused (Old, False);
         On_Focus_Lost (Old);
         if W.Focus_Requests /= Request then
            if not Is_Valid (W.Focused_Widget) then
               Ignore := Adi.SDL.Video.SDL_StopTextInput (W.Internal.win);
            end if;
            return;
         end if;
         --  The callback may have destroyed or disabled the candidate,
         --  or taken it out of the window.
         if Is_Valid (Candidate)
           and then (not Is_Focus_Candidate (Candidate)
                     or else not Window_Contains_Widget (W, Candidate))
         then
            Candidate := Null_Handle;
         end if;
      end if;

      W.Focused_Widget := Candidate;

      if Is_Valid (Candidate) then
         Start_Text_Input_For (W, Candidate);
         Set_Focused (Candidate, True);
         On_Focus_Gained (Candidate);
      else
         W.Focused_Widget := Null_Handle;
         Ignore := Adi.SDL.Video.SDL_StopTextInput (W.Internal.win);
      end if;
   end Set_Focused_Widget;

   ---------------
   -- Set_Focus --
   ---------------

   function Set_Focus
     (W : in out Window; Target : Widget_Handle) return Boolean is
   begin
      if Target = Null_Handle then
         Set_Focused_Widget (W, Null_Handle);
         return W.Focused_Widget = Null_Handle;
      end if;

      if not Window_Contains_Widget (W, Target)
        or else not Is_Focus_Candidate (Target)
      then
         return False;
      end if;

      Set_Focused_Widget (W, Target);
      return W.Focused_Widget = Target;
   end Set_Focus;

   function Set_Focus
     (H : Window_Handle; Target : Widget_Handle) return Boolean
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr = null then
         return False;
      end if;
      declare
         R : constant Window_Ref := Borrow (H);
      begin
         return Set_Focus (R.Ptr.all, Target);
      end;
   end Set_Focus;

   procedure Set_Focus (W : in out Window; Target : Widget_Handle) is
      Ignore : constant Boolean := Set_Focus (W, Target);
   begin
      null;
   end Set_Focus;

   procedure Set_Focus (H : Window_Handle; Target : Widget_Handle) is
      Ignore : constant Boolean := Set_Focus (H, Target);
   begin
      null;
   end Set_Focus;

   -------------------
   -- On_Mouse_Move --
   -------------------
procedure On_Mouse_Move (W : in out Window; X, Y : Pixel_Type) is
      New_Hovered : Widget_Handle;
      New_Part    : Part_Kind;
   begin
      W.Mouse_X := X;
      W.Mouse_Y := Y;

      New_Hovered := Find_Scroll_Widget_At (W, X, Y);
      if not Is_Valid (New_Hovered) then
         New_Hovered := Find_Widget_At (W, X, Y);
      end if;
      New_Part := Part_Under_Pointer (W, New_Hovered);

      if New_Hovered /= W.Hovered_Widget or else New_Part /= W.Hovered_Part then
         Move_Hover (W, New_Hovered, New_Part);
      end if;

      if W.Mouse_Down and then Is_Valid (W.Pressed_Widget)
        and then not Is_Disabled (W.Pressed_Widget)
      then
         declare
            MX : constant Pixel_Type :=
              Mapped_X (W.Pressed_Widget, X, Y);
            MY : constant Pixel_Type :=
              Mapped_Y (W.Pressed_Widget, X, Y);
         begin
            if W.Scroll_Claimed then
               Handle_Scroll_Mouse_Move (W.Pressed_Widget, MX, MY);
            else
               Adi.Widget.On_Mouse_Move (W.Pressed_Widget, MX, MY);
            end if;
         end;
      end if;
   end On_Mouse_Move;

   -------------------
   -- On_Mouse_Down --
   -------------------

    procedure On_Mouse_Down
      (W      : in out Window;
       X, Y   : Pixel_Type;
       Button : Adi.Core.Mouse_Button;
       Clicks : Natural := 1)
    is
   begin
      Route_Press (W, X, Y, Button, Clicks, Button_Press);
   end On_Mouse_Down;

   procedure Route_Press
     (W      : in out Window;
      X, Y   : Pixel_Type;
      Button : Adi.Core.Mouse_Button;
      Clicks : Natural;
      Kind   : Press_Kind)
   is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
      Click_Target  : Widget_Handle := Null_Handle;
      Focus_Target  : Widget_Handle := Null_Handle;
      Scroll_Target : Widget_Handle := Null_Handle;
      Any_Target    : Widget_Handle := Null_Handle;
      Keeps_Focus   : Boolean;
      Request       : constant Focus_Request_Count := W.Focus_Requests;
   begin
      W.Mouse_X := X;
      W.Mouse_Y := Y;
      W.Mouse_Down := (Button = Left_Button);

      --  Focus and click routing should target interactive widgets,
      --  not passive leaf children such as labels inside list rows.
      Focus_Target := Find_Widget_At_With_Flag (W, X, Y, Focusable);
      W.Key_Scroll_Anchor := Find_Widget_At (W, X, Y);

      --  Right-click opens context menus without entering pressed/drag state.
      if Button = Right_Button then
         Any_Target := Find_Widget_At (W, X, Y);
         if Is_Valid (Any_Target) then
            if Bubble_Context_Menu (Any_Target, X, Y) then
               return;
            end if;
         end if;
         return;
      end if;

      Click_Target := Find_Widget_At_With_Flag (W, X, Y, Clickable);
      Scroll_Target := Find_Scroll_Widget_At (W, X, Y);

      --  Disabled widgets do not receive clicks or focus.
      if Is_Valid (Click_Target) and then Is_Disabled (Click_Target) then
         Click_Target := Null_Handle;
      end if;
      if Is_Valid (Focus_Target) and then Is_Disabled (Focus_Target) then
         Focus_Target := Null_Handle;
      end if;

      --  Allow dragging scrollbar parts on non-clickable containers
      --  (e.g. a scrollable root panel).
      if not Is_Valid (Click_Target) and then Is_Valid (Scroll_Target) then
         if Is_Scrollbar_Part
              (Get_Part_At (Scroll_Target,
                            Mapped_X (Scroll_Target, X, Y),
                            Mapped_Y (Scroll_Target, X, Y)))
         then
            Click_Target := Scroll_Target;
         end if;
      end if;

      --  A menu, a dropdown and the layer behind them never hold the
      --  focus: pressed, they leave it where it is. So does a dialog that
      --  has not taken it, for the field behind to have when it closes.
      --  Asked now, as the press may close them.
      Keeps_Focus :=
        (for some O of W.Overlays =>
           Is_In_Subtree (O, W.Key_Scroll_Anchor)
           and then not Is_In_Subtree (O, W.Focused_Widget));

      --  A press whose release never arrived -- the pointer left the
      --  window, or another button went down meanwhile -- must not leave
      --  its target stuck.
      Release_Pressed_Widget (W);

      if Is_Valid (Click_Target) then
         declare
            --  Translate into the target's own space before anything
            --  compares this point against its geometry.
            CX : constant Pixel_Type := Mapped_X (Click_Target, X, Y);
            CY : constant Pixel_Type := Mapped_Y (Click_Target, X, Y);
         begin
            W.Pressed_Part := Get_Part_At (Click_Target, CX, CY);
            Set_Pressed (Click_Target, True);
            Set_Part_State (Click_Target,
                            W.Pressed_Part,
                            Adi.Widget_Styles.State_Pressed,
                            True);
            W.Pressed_Widget := Click_Target;
            if Is_Scrollbar_Part (W.Pressed_Part) then
               W.Scroll_Claimed :=
                 Handle_Scroll_Mouse_Down (Click_Target, CX, CY, Button);
            end if;
            if not W.Scroll_Claimed then
               case Kind is
                  when Button_Press =>
                     Adi.Widget.On_Mouse_Down (Click_Target, CX, CY, Button, Clicks);
                  when Long_Press   =>
                     Adi.Widget.On_Long_Press (Click_Target, CX, CY);
               end case;
            end if;
         end;
      end if;

      --  With nothing to focus under it, a press takes the focus away,
      --  but not one that a callback has just set.
      if Is_Valid (Focus_Target)
        or else (not Keeps_Focus and then W.Focus_Requests = Request)
      then
         Set_Focused_Widget (W, Focus_Target);
      end if;
   end Route_Press;

   --  A release completes a click only while the pointer is still over
   --  the widget that was pressed. Ask the hit test rather than
   --  comparing raw geometry: that way a release over a clipped-away
   --  part of the widget, or over an overlay covering it, does not
   --  count.
   function Release_Is_Within
     (W : Window; PW : Widget_Handle; X, Y : Pixel_Type) return Boolean
   is
      Hit : Widget_Handle := Find_Widget_At (W, X, Y);
   begin
      while Is_Valid (Hit) loop
         if Hit = PW then
            return True;
         end if;
         Hit := Get_Parent_Handle (Hit);
      end loop;
      return False;
   end Release_Is_Within;

   -----------------
   -- On_Mouse_Up --
   -----------------
   procedure On_Mouse_Up
      (W : in out Window; X, Y : Pixel_Type; Button : Adi.Core.Mouse_Button)
    is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
      --  Save pressed widget/part before dispatching, because On_Mouse_Up
      --  or On_Click callbacks (e.g. dialog dismiss) may clear them.
      Pressed_At_Entry : constant Widget_Handle := W.Pressed_Widget;
      PW   : Widget_Handle := Pressed_At_Entry;
      Part : constant Part_Kind := W.Pressed_Part;
   begin
      W.Mouse_Down := False;
      W.Mouse_X := X;
      W.Mouse_Y := Y;

      if Is_Valid (PW) then
         if W.Scroll_Claimed then
            Handle_Scroll_Mouse_Up (PW, Button);
         else
            Adi.Widget.On_Mouse_Up
              (PW, Mapped_X (PW, X, Y), Mapped_Y (PW, X, Y), Button);
         end if;

         --  Re-read: callback may have cleared W.Pressed_Widget
         --  (e.g. Remove_Overlay from a dialog dismiss).
         if not Is_Valid (W.Pressed_Widget) then
            PW := Null_Handle;
         end if;

         if Is_Valid (PW)
            and then Release_Is_Within (W, PW, X, Y)
            and then Has_Flag (PW, Clickable)
            and then Button = Left_Button
            and then not Is_Disabled (PW)
         then
            Adi.Widget.On_Click (PW);
         end if;

         --  Releasing the state follows the widget, not the window's
         --  reference to it: a callback may have dropped that reference
         --  while the widget itself lives on.
         if Is_Valid (Pressed_At_Entry) then
            Set_Part_State (Pressed_At_Entry, Part,
                            Adi.Widget_Styles.State_Pressed, False);
            Set_Pressed (Pressed_At_Entry, False);
         end if;

         W.Pressed_Widget := Null_Handle;
         W.Pressed_Part := Main_Part;
         W.Scroll_Claimed := False;
      end if;
   end On_Mouse_Up;

   --------------------
   -- On_Mouse_Wheel --
   --------------------

   --  The scrollable widget a wheel or a finger at X, Y moves, if any.
   --  Over an overlay, only one inside an overlay: the content below it
   --  does not scroll. In_Overlay tells whether the point is over one.
   function Scroll_Target_At
     (W          : Window;
      X, Y       : Pixel_Type;
      In_Overlay : out Boolean;
      Across     : Boolean := False) return Widget_Handle
   is
      Target : Widget_Handle := Find_Scrolling_Widget_At (W, X, Y, Across);
   begin
      In_Overlay := False;
      --  Same participation/visibility eligibility as normal hit-testing
      for I in reverse 1 .. Natural (W.Overlays.Length) loop
         declare
            Overlay : constant Widget_Handle := W.Overlays.Element (I);
         begin
            if Is_Valid (Overlay)
              and then Widget_Participates (Overlay)
              and then Resolve_Effective_Visibility
                (Overlay, Visibility_Visible) = Visibility_Visible
              and then Point_In_Widget (Overlay, X, Y)
            then
               In_Overlay := True;
               exit;
            end if;
         end;
      end loop;

      if In_Overlay and then Is_Valid (Target) then
         declare
            In_Overlay_Tree : Boolean := False;
         begin
            for I in 1 .. Natural (W.Overlays.Length) loop
               if Is_In_Subtree (W.Overlays.Element (I), Target) then
                  In_Overlay_Tree := True;
                  exit;
               end if;
            end loop;
            if not In_Overlay_Tree then
               Target := Null_Handle;
            end if;
         end;
      end if;
      return Target;
   end Scroll_Target_At;

   --  Scrolling on one axis, for the wheel, a finger and the keys.
   function Scrolls_On (Node : Widget_Handle; Across : Boolean) return Boolean
   is (if Across then Adi.Widget.Is_Scroll_Enabled_X (Node)
       else Adi.Widget.Is_Scroll_Enabled_Y (Node));

   function Offset_On (Node : Widget_Handle; Across : Boolean) return Pixel_Type
   is (if Across then Get_Scroll_Offset_X (Node)
       else Get_Scroll_Offset_Y (Node));

   --  Whether Node can still move its offset by Amount (sign alone
   --  counts) on the axis: it scrolls on it and is not at that end.
   function Can_Scroll
     (Node : Widget_Handle; Across : Boolean; Amount : Pixel_Type)
      return Boolean
   is
   begin
      if not Scrolls_On (Node, Across) or else Is_Disabled (Node) then
         return False;
      elsif Across then
         return (if Amount > 0.0
                 then Get_Scroll_Offset_X (Node) < Get_Scroll_Max_Offset_X (Node)
                 else Get_Scroll_Offset_X (Node) > Get_Scroll_Min_Offset_X (Node));
      else
         return (if Amount > 0.0
                 then Get_Scroll_Offset_Y (Node) < Get_Scroll_Max_Offset_Y (Node)
                 else Get_Scroll_Offset_Y (Node) > 0.0);
      end if;
   end Can_Scroll;

   --  The nearest of Start and its ancestors that can move its offset by
   --  Amount on the axis (CSS Overscroll Behavior, auto: what an inner
   --  scroller cannot take passes to the one around it).
   function Chain_Target
     (Start : Widget_Handle; Across : Boolean; Amount : Pixel_Type)
      return Widget_Handle
   is
      Node : Widget_Handle := Start;
   begin
      while Is_Valid (Node) loop
         if Can_Scroll (Node, Across, Amount) then
            return Node;
         end if;
         Node := Get_Parent_Handle (Node);
      end loop;
      return Null_Handle;
   end Chain_Target;

   --  Less of a notch than this, in pixels, a widget is taken to have
   --  scrolled all of: what is left is rounding, not room it lacked.
   Wheel_Remainder_Px : constant Pixel_Type := 0.5;

   --  Each axis goes to the nearest widget under the pointer that can
   --  still move that way, so the two can part: a row scrolling across
   --  inside a page scrolling down takes the one, the page the other.
   --  What a widget's offset does not take of a notch passes on to the
   --  next. A wheel nothing can follow goes to the nearest widget
   --  scrolling on the axis, as it would anyway.
   procedure On_Mouse_Wheel
      (W                : in out Window;
       X, Y             : Pixel_Type;
       Delta_X, Delta_Y : Pixel_Type)
   is
      Guard      : Dispatch_Guard;
      pragma Unreferenced (Guard);

      --  No overlay under the cursor: a wheel over nothing scrolling on
      --  the axis starts from the focused widget, if that does.
      function Start_For (Across : Boolean) return Widget_Handle is
         In_Overlay : Boolean;
         Target     : constant Widget_Handle :=
           Scroll_Target_At (W, X, Y, In_Overlay, Across);
      begin
         if not In_Overlay and then not Is_Valid (Target)
           and then Is_Valid (W.Focused_Widget)
           and then Scrolls_On (W.Focused_Widget, Across)
         then
            return W.Focused_Widget;
         end if;
         return Target;
      end Start_For;

      --  Both found before either moves: the first axis to scroll can
      --  move another widget under the pointer.
      Start_Y : constant Widget_Handle :=
        (if Delta_Y /= 0.0 then Start_For (Across => False) else Null_Handle);
      Start_X : constant Widget_Handle :=
        (if Delta_X /= 0.0 then Start_For (Across => True) else Null_Handle);

      procedure Deliver (Across : Boolean; Notches : Pixel_Type) is
         Start : constant Widget_Handle :=
           (if Across then Start_X else Start_Y);
         --  Positive notches move the offset forward across and back
         --  down.
         Sign  : constant Pixel_Type :=
           (if (Notches > 0.0) = Across then 1.0 else -1.0);
         Left  : Pixel_Type := Notches;
         Node  : Widget_Handle := Chain_Target (Start, Across, Sign);
      begin
         if not Is_Valid (Node) then
            if Is_Valid (Start) and then not Is_Disabled (Start) then
               Adi.Widget.On_Mouse_Wheel
                 (Start, (if Across then Notches else 0.0),
                  (if Across then 0.0 else Notches));
            end if;
            return;
         end if;
         while Is_Valid (Node) loop
            declare
               Before : constant Pixel_Type := Offset_On (Node, Across);
               --  In pixels, so what an offset's rounding leaves over is
               --  told from what it could not take.
               Wanted : constant Pixel_Type := abs Left * Wheel_Step_Px;
               Moved  : Pixel_Type;
            begin
               Adi.Widget.On_Mouse_Wheel
                 (Node, (if Across then Left else 0.0),
                  (if Across then 0.0 else Left));
               --  An observer may have destroyed it: the notch is spent.
               exit when not Is_Valid (Node);
               Moved := abs (Offset_On (Node, Across) - Before);
               exit when Wanted - Moved < Wheel_Remainder_Px;
               Left := (if Left > 0.0 then 1.0 else -1.0)
                       * (Wanted - Moved) / Wheel_Step_Px;
               Node := Chain_Target (Get_Parent_Handle (Node), Across, Sign);
            end;
         end loop;
      end Deliver;
   begin
      W.Mouse_X := X;
      W.Mouse_Y := Y;
      if Delta_Y /= 0.0 then
         Deliver (Across => False, Notches => Delta_Y);
      end if;
      if Delta_X /= 0.0 then
         Deliver (Across => True, Notches => Delta_X);
      end if;
   end On_Mouse_Wheel;

   --  The steps Chromium's keys scroll by (cc/input/scroll_utils.h): a
   --  line is kPixelsPerLineStep device-independent pixels; a page is
   --  kMinFractionToStepWhenPaging of the viewport, or, on macOS, the
   --  viewport less kMaxOverlapBetweenPages if that is more.
   Key_Line_Dip           : constant Pixel_Type := 40.0;
   Page_Fraction          : constant Pixel_Type := 0.875;
   Max_Page_Overlap_Dip   : constant Pixel_Type := 40.0;

   function Page_Step (Viewport : Pixel_Type) return Pixel_Type is
     (Pixel_Type'Max
        (1.0,
         Pixel_Type'Max
           (Page_Fraction * Viewport,
            (if Adi.Build_Target."=" (Adi.Build_Target.Platform,
                                      Adi.Build_Target.macOS)
             then Viewport
                    - Max_Page_Overlap_Dip * Get_Active_DIP_Scale
             else 0.0))));

   --  The keys a browser scrolls by, as Chromium's keyboard event
   --  manager maps them (MapKeyCodeForScroll, DefaultSpaceEventHandler):
   --  arrows a line, Page Up and Down and Space a page (Page_Step), Home
   --  and End to an end; down but for Left and Right, which go across,
   --  and nothing across by the page or to an end. Shift and GUI stop
   --  them all but Space, which Shift turns back up; Alt makes Up and
   --  Down page keys and stops the rest; Ctrl leaves only Home and End.
   --  The nearest of Start and its ancestors that can still move that
   --  way moves.
   procedure Scroll_By_Key
     (Start    : Widget_Handle;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod)
   is
      use Adi.SDL.Events;
      type Key_Step is (None, Line, Page, To_End);
      Shift  : constant Boolean := (Key_Mod and SDL_KMOD_SHIFT) /= 0;
      Ctrl   : constant Boolean := (Key_Mod and SDL_KMOD_CTRL) /= 0;
      Alt    : constant Boolean := (Key_Mod and SDL_KMOD_ALT) /= 0;
      GUI    : constant Boolean := (Key_Mod and SDL_KMOD_GUI) /= 0;
      Step   : Key_Step := None;
      Across : Boolean := False;
      --  The way the offset goes: forward (down, right) or back
      Ahead  : Boolean := True;
   begin
      if Scancode = SDL_SCANCODE_SPACE then
         if not (Ctrl or else Alt or else GUI) then
            Step := Page;
            Ahead := not Shift;
         end if;
      elsif not (Shift or else GUI) then
         case Scancode is
            when SDL_SCANCODE_UP | SDL_SCANCODE_DOWN =>
               if not Ctrl then
                  Step := (if Alt then Page else Line);
                  Ahead := Scancode = SDL_SCANCODE_DOWN;
               end if;
            when SDL_SCANCODE_LEFT | SDL_SCANCODE_RIGHT =>
               if not (Ctrl or else Alt) then
                  Step := Line;
                  Across := True;
                  Ahead := Scancode = SDL_SCANCODE_RIGHT;
               end if;
            when SDL_SCANCODE_PAGEUP | SDL_SCANCODE_PAGEDOWN =>
               if not (Ctrl or else Alt) then
                  Step := Page;
                  Ahead := Scancode = SDL_SCANCODE_PAGEDOWN;
               end if;
            when SDL_SCANCODE_HOME | SDL_SCANCODE_END =>
               if not Alt then
                  Step := To_End;
                  Ahead := Scancode = SDL_SCANCODE_END;
               end if;
            when others =>
               null;
         end case;
      end if;
      if Step = None then
         return;
      end if;

      declare
         Target : constant Widget_Handle :=
           Chain_Target (Start, Across, (if Ahead then 1.0 else -1.0));
         Sign   : constant Pixel_Type := (if Ahead then 1.0 else -1.0);
      begin
         if not Is_Valid (Target) then
            return;
         end if;
         case Step is
            when Line =>
               if Across then
                  Set_Scroll_Offset_X
                    (Target, Get_Scroll_Offset_X (Target)
                               + Sign * Key_Line_Dip * Get_Active_DIP_Scale);
               else
                  Set_Scroll_Offset_Y
                    (Target, Get_Scroll_Offset_Y (Target)
                               + Sign * Key_Line_Dip * Get_Active_DIP_Scale);
               end if;
            when Page =>
               Set_Scroll_Offset_Y
                 (Target,
                  Get_Scroll_Offset_Y (Target)
                    + Sign * Page_Step (Get_Scroll_Viewport_Height (Target)));
            when To_End =>
               Set_Scroll_Offset_Y
                 (Target, (if Ahead then Get_Scroll_Max_Offset_Y (Target)
                           else 0.0));
            when None =>
               null;
         end case;
      end;
   end Scroll_By_Key;

   procedure Map_Shifted_Wheel
     (Shift            : Boolean;
      Delta_X, Delta_Y : in out Pixel_Type) is
   begin
      if Shift and then Delta_X = 0.0 then
         Delta_X := -Delta_Y;
         Delta_Y := 0.0;
      end if;
   end Map_Shifted_Wheel;

   ---------------------------------------------------------------------------
   --  Touch
   ---------------------------------------------------------------------------

   --  How far a finger moves, in device-independent pixels, before it
   --  drags rather than taps; also how near a second tap lands to make a
   --  double tap
   Touch_Slop_Dip       : constant Pixel_Type := 8.0;
   --  How long a finger rests before the widget under it shows pressed,
   --  and before a rest is a long press
   Touch_Press_Delay    : constant Duration := 0.1;
   Touch_Long_Press     : constant Duration := 0.5;
   --  How soon after a tap the next one makes a double tap
   Touch_Double_Tap     : constant Duration := 0.3;
   --  The span of the latest movement a fling's speed is taken from
   Touch_Speed_Window   : constant Duration := 0.1;
   --  Slower than these, in device-independent pixels per second, a
   --  lifted finger leaves the content still, and a touch does not stop
   --  a scrolling widget
   Touch_Min_Fling_Dip  : constant Pixel_Type := 100.0;
   Touch_Stop_Speed_Dip : constant Pixel_Type := 50.0;
   --  A drag keeps to one axis while its travel along it is more than
   --  this many times its travel across (within about 27 degrees)
   Pan_Rail             : constant Pixel_Type := 2.0;

   function Dip (Amount : Pixel_Type) return Pixel_Type is
     (Amount * Adi.Layout_Util.Get_Active_DIP_Scale);

   function Beyond_Slop (T : Touch_State; X, Y : Pixel_Type) return Boolean
   is (abs (X - T.Start_X) > Dip (Touch_Slop_Dip)
       or else abs (Y - T.Start_Y) > Dip (Touch_Slop_Dip));

   procedure Record_Touch_Sample
     (T : in out Touch_State; X, Y : Pixel_Type; Time : Duration) is
   begin
      T.Sample_Count := T.Sample_Count + 1;
      T.Samples ((T.Sample_Count - 1) mod T.Samples'Length + 1) :=
        (Time => Time, X => X, Y => Y);
   end Record_Touch_Sample;

   --  The finger's speed on an axis over its latest movement, in pixels
   --  per second, positive rightward or downward
   function Touch_Speed (T : Touch_State; Across : Boolean) return Pixel_Type
   is
      Count  : constant Natural :=
        Natural'Min (T.Sample_Count, T.Samples'Length);
      Newest : Touch_Sample;
      Oldest : Touch_Sample;
   begin
      if Count < 2 then
         return 0.0;
      end if;
      Newest := T.Samples ((T.Sample_Count - 1) mod T.Samples'Length + 1);
      Oldest := Newest;
      for K in 1 .. Count - 1 loop
         declare
            S : constant Touch_Sample :=
              T.Samples ((T.Sample_Count - 1 - K) mod T.Samples'Length + 1);
         begin
            exit when Newest.Time - S.Time > Touch_Speed_Window;
            Oldest := S;
         end;
      end loop;
      if Newest.Time <= Oldest.Time then
         return 0.0;
      end if;
      return (if Across then Newest.X - Oldest.X else Newest.Y - Oldest.Y)
        / Pixel_Type (Newest.Time - Oldest.Time);
   end Touch_Speed;

   --  The widget a finger at X, Y scrolls on an axis, the finger having
   --  moved Travel along it: the nearest under it that can still move
   --  that way, as for the wheel. One that cannot, such as a short list
   --  in a long page, passes the finger on to the page.
   function Touch_Scroll_Target
     (W : Window; X, Y : Pixel_Type; Across : Boolean; Travel : Pixel_Type)
      return Widget_Handle
   is
      In_Overlay : Boolean;
      Start : constant Widget_Handle :=
        Scroll_Target_At (W, X, Y, In_Overlay, Across);
   begin
      --  The content follows the finger: a finger moving forward moves
      --  the offset back. Not moving along the axis at all, it takes
      --  whichever can move either way.
      if Travel /= 0.0 then
         return Chain_Target (Start, Across, -Travel);
      end if;
      declare
         Node : Widget_Handle := Start;
      begin
         while Is_Valid (Node) loop
            if Can_Scroll (Node, Across, 1.0)
              or else Can_Scroll (Node, Across, -1.0)
            then
               return Node;
            end if;
            Node := Get_Parent_Handle (Node);
         end loop;
      end;
      return Null_Handle;
   end Touch_Scroll_Target;

   --  Stop every widget under X, Y that is scrolling on its own faster
   --  than a touch lets through; True if one was
   function Stop_Scrolling_At (W : Window; X, Y : Pixel_Type) return Boolean
   is
      In_Overlay : Boolean;
      Node       : Widget_Handle := Scroll_Target_At (W, X, Y, In_Overlay);
      Stopped    : Boolean := False;
   begin
      --  Both axes: whichever the content coasts on, a finger stops it.
      if not Is_Valid (Node) then
         Node := Scroll_Target_At (W, X, Y, In_Overlay, Across => True);
      end if;
      while Is_Valid (Node) loop
         if abs Get_Scroll_Velocity_Y (Node) > Dip (Touch_Stop_Speed_Dip)
           or else abs Get_Scroll_Velocity_X (Node) > Dip (Touch_Stop_Speed_Dip)
         then
            Set_Scroll_Velocity_Y (Node, 0.0);
            Set_Scroll_Velocity_X (Node, 0.0);
            Stopped := True;
         end if;
         Node := Get_Parent_Handle (Node);
      end loop;
      return Stopped;
   end Stop_Scrolling_At;

   procedure Clear_Touch_Press (T : in out Touch_State) is
   begin
      if Is_Valid (T.Pressed) then
         Set_Part_State (T.Pressed, T.Pressed_Part,
                         Adi.Widget_Styles.State_Pressed, False);
         Set_Pressed (T.Pressed, False);
      end if;
      T.Pressed := Null_Handle;
      T.Pressed_Part := Main_Part;
   end Clear_Touch_Press;

   --  The finger has rested long enough: show the widget under it as
   --  pressed, without telling it anything yet
   procedure Show_Touch_Press (W : in out Window) is
      X : constant Pixel_Type := W.Touch.Start_X;
      Y : constant Pixel_Type := W.Touch.Start_Y;
      Target : constant Widget_Handle :=
        Find_Widget_At_With_Flag (W, X, Y, Clickable);
   begin
      if Is_Valid (Target) and then not Is_Disabled (Target) then
         W.Touch.Pressed := Target;
         W.Touch.Pressed_Part :=
           Get_Part_At (Target, Mapped_X (Target, X, Y), Mapped_Y (Target, X, Y));
         Set_Pressed (Target, True);
         Set_Part_State (Target, W.Touch.Pressed_Part,
                         Adi.Widget_Styles.State_Pressed, True);
      end if;
   end Show_Touch_Press;

   --  The finger has rested long enough for a long press
   procedure Touch_Long_Pressed (W : in out Window) is
      X : constant Pixel_Type := W.Touch.Start_X;
      Y : constant Pixel_Type := W.Touch.Start_Y;
      Word_Target : constant Widget_Handle :=
        Find_Widget_At_With_Flag (W, X, Y, Focusable);
   begin
      Clear_Touch_Press (W.Touch);
      if Is_Valid (Word_Target)
        and then not Is_Disabled (Word_Target)
        and then Selects_Word_On_Long_Press (Word_Target)
      then
         --  As a double click held down: lifted where it is, it selects
         --  the word; dragged, it selects from here to the finger
         W.Touch.Phase := Touch_Captured;
         W.Touch.Menu_On_Lift := True;
         Route_Press (W, X, Y, Left_Button, 2, Long_Press);
      else
         W.Touch.Phase := Touch_Spent;
         On_Mouse_Down (W, X, Y, Right_Button);
      end if;
   end Touch_Long_Pressed;

   procedure Advance_Touch (W : in out Window; DT : Duration) is
   begin
      if W.Touch.Phase = Touch_Idle then
         return;
      end if;
      --  Counted from the first tick after the finger landed: a frame
      --  that began before it does not count towards a long press
      if not W.Touch.Ticked then
         W.Touch.Ticked := True;
         return;
      end if;
      W.Touch.Held := W.Touch.Held + DT;
      if W.Touch.Phase in Touch_Pending | Touch_Pressed
        and then W.Touch.Held >= Touch_Long_Press
      then
         Touch_Long_Pressed (W);
      elsif W.Touch.Phase = Touch_Pending
        and then W.Touch.Held >= Touch_Press_Delay
      then
         Show_Touch_Press (W);
         W.Touch.Phase := Touch_Pressed;
      end if;
   end Advance_Touch;

   --  End the gesture in progress without anything it began completing.
   --  The touch state is cleared before the widgets hear of it.
   procedure End_Touch (W : in out Window) is
      T : Touch_State := W.Touch;
   begin
      W.Touch := (others => <>);
      Clear_Touch_Press (T);
      if T.Phase = Touch_Captured then
         --  Away from every widget, so that nothing clicks
         On_Mouse_Up (W, -1.0, -1.0, Left_Button);
         On_Mouse_Move (W, -1.0, -1.0);
      end if;
   end End_Touch;

   procedure On_Finger_Down
      (W      : in out Window;
       Finger : Finger_Id;
       X, Y   : Pixel_Type;
       Time   : Duration)
   is
      Guard   : Dispatch_Guard;
      pragma Unreferenced (Guard);
      Dragged : Widget_Handle;
   begin
      if W.Touch.Phase /= Touch_Idle then
         if Finger /= W.Touch.Finger then
            return;
         end if;
         --  The same finger down again: its lift never arrived
         End_Touch (W);
      end if;

      W.Touch := (Phase   => Touch_Pending,
                  Finger  => Finger,
                  Start_X => X,
                  Start_Y => Y,
                  others  => <>);
      Record_Touch_Sample (W.Touch, X, Y, Time);

      if Stop_Scrolling_At (W, X, Y) then
         W.Touch.Phase := Touch_Stopped;
         return;
      end if;

      Dragged := Find_Scroll_Widget_At (W, X, Y);
      if not Is_Valid (Dragged) then
         Dragged := Find_Widget_At_With_Flag (W, X, Y, Draggable);
      end if;
      if Is_Valid (Dragged) and then not Is_Disabled (Dragged) then
         W.Touch.Phase := Touch_Captured;
         On_Mouse_Down (W, X, Y, Left_Button);
      end if;
   end On_Finger_Down;

   procedure On_Finger_Move
      (W      : in out Window;
       Finger : Finger_Id;
       X, Y   : Pixel_Type;
       Time   : Duration)
   is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
   begin
      if W.Touch.Phase = Touch_Idle or else Finger /= W.Touch.Finger then
         return;
      end if;
      Record_Touch_Sample (W.Touch, X, Y, Time);

      case W.Touch.Phase is
         when Touch_Captured =>
            On_Mouse_Move (W, X, Y);

         when Touch_Pending | Touch_Pressed | Touch_Stopped =>
            if Beyond_Slop (W.Touch, X, Y) then
               Clear_Touch_Press (W.Touch);
               declare
                  DX : constant Pixel_Type := X - W.Touch.Start_X;
                  DY : constant Pixel_Type := Y - W.Touch.Start_Y;
                  --  A drag well along one axis keeps to it, so a page
                  --  dragged down does not slide a row in it sideways.
                  --  An axis nothing under the finger can take does not
                  --  hold it: the drag goes to what can.
                  Free_X : constant Widget_Handle :=
                    Touch_Scroll_Target
                      (W, W.Touch.Start_X, W.Touch.Start_Y, True, DX);
                  Free_Y : constant Widget_Handle :=
                    Touch_Scroll_Target
                      (W, W.Touch.Start_X, W.Touch.Start_Y, False, DY);
                  Rail_X : constant Boolean :=
                    abs DY * Pan_Rail <= abs DX and then Is_Valid (Free_X);
                  Rail_Y : constant Boolean :=
                    abs DX * Pan_Rail <= abs DY and then Is_Valid (Free_Y);
                  Target_X : constant Widget_Handle :=
                    (if Rail_Y then Null_Handle else Free_X);
                  Target_Y : constant Widget_Handle :=
                    (if Rail_X then Null_Handle else Free_Y);
               begin
                  if Is_Valid (Target_X) or else Is_Valid (Target_Y) then
                     W.Touch.Phase := Touch_Panning;
                     --  From here, not from where the finger went down:
                     --  the content does not jump by the slop
                     W.Touch.Pan_Target := Target_Y;
                     W.Touch.Pan_Y := Y;
                     if Is_Valid (Target_Y) then
                        W.Touch.Pan_Offset := Get_Scroll_Offset_Y (Target_Y);
                     end if;
                     W.Touch.Pan_Target_X := Target_X;
                     W.Touch.Pan_X := X;
                     if Is_Valid (Target_X) then
                        W.Touch.Pan_Offset_X := Get_Scroll_Offset_X (Target_X);
                     end if;
                  else
                     W.Touch.Phase := Touch_Spent;
                  end if;
               end;
            end if;

         when Touch_Panning =>
            if Is_Valid (W.Touch.Pan_Target) then
               Set_Scroll_Offset_Y
                 (W.Touch.Pan_Target,
                  W.Touch.Pan_Offset - (Y - W.Touch.Pan_Y));
            end if;
            if Is_Valid (W.Touch.Pan_Target_X) then
               Set_Scroll_Offset_X
                 (W.Touch.Pan_Target_X,
                  W.Touch.Pan_Offset_X - (X - W.Touch.Pan_X));
            end if;

         when Touch_Idle | Touch_Spent =>
            null;
      end case;
   end On_Finger_Move;

   procedure On_Finger_Up
      (W      : in out Window;
       Finger : Finger_Id;
       X, Y   : Pixel_Type;
       Time   : Duration)
   is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
      T     : Touch_State;
   begin
      if W.Touch.Phase = Touch_Idle or else Finger /= W.Touch.Finger then
         return;
      end if;
      --  Cleared before any widget hears of the lift, so that what a
      --  click starts finds no gesture in progress
      T := W.Touch;
      W.Touch := (others => <>);
      Record_Touch_Sample (T, X, Y, Time);
      Clear_Touch_Press (T);

      case T.Phase is
         when Touch_Captured =>
            On_Mouse_Up (W, X, Y, Left_Button);
            if T.Menu_On_Lift then
               On_Mouse_Down (W, X, Y, Right_Button);
            end if;
            --  Touch leaves nothing hovered behind
            On_Mouse_Move (W, -1.0, -1.0);

         when Touch_Pending | Touch_Pressed =>
            --  A lift reported away from the start, with no move to say
            --  so, is no tap
            if not Beyond_Slop (T, X, Y) then
               declare
                  Double : constant Boolean :=
                    W.Last_Tap_Valid
                    and then Time - W.Last_Tap_Time <= Touch_Double_Tap
                    and then abs (T.Start_X - W.Last_Tap_X)
                               <= Dip (Touch_Slop_Dip)
                    and then abs (T.Start_Y - W.Last_Tap_Y)
                               <= Dip (Touch_Slop_Dip);
               begin
                  --  A third tap starts over rather than tripling
                  W.Last_Tap_Valid := not Double;
                  W.Last_Tap_Time := Time;
                  W.Last_Tap_X := T.Start_X;
                  W.Last_Tap_Y := T.Start_Y;
                  --  At the point it went down: what was pressed is what
                  --  clicks, however the finger rolled within the slop
                  On_Mouse_Down (W, T.Start_X, T.Start_Y, Left_Button,
                                 Clicks => (if Double then 2 else 1));
                  On_Mouse_Up (W, T.Start_X, T.Start_Y, Left_Button);
               end;
            end if;

         when Touch_Panning =>
            declare
               Speed   : constant Pixel_Type := Touch_Speed (T, Across => False);
               Speed_X : constant Pixel_Type := Touch_Speed (T, Across => True);
            begin
               --  The content follows the finger: down and right are
               --  backward
               if Is_Valid (T.Pan_Target)
                 and then abs Speed >= Dip (Touch_Min_Fling_Dip)
               then
                  Set_Scroll_Velocity_Y (T.Pan_Target, -Speed);
               end if;
               if Is_Valid (T.Pan_Target_X)
                 and then abs Speed_X >= Dip (Touch_Min_Fling_Dip)
               then
                  Set_Scroll_Velocity_X (T.Pan_Target_X, -Speed_X);
               end if;
            end;

         when Touch_Idle | Touch_Stopped | Touch_Spent =>
            null;
      end case;
   end On_Finger_Up;

   procedure On_Finger_Cancel (W : in out Window; Finger : Finger_Id) is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
   begin
      if W.Touch.Phase /= Touch_Idle and then Finger = W.Touch.Finger then
         End_Touch (W);
      end if;
   end On_Finger_Cancel;

   procedure Cancel_Touch (W : in out Window) is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
   begin
      if W.Touch.Phase /= Touch_Idle then
         End_Touch (W);
      end if;
   end Cancel_Touch;

   -----------------
   -- On_Key_Down --
   -----------------

   procedure On_Key_Down
     (W        : in out Window;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Keycode  : Adi.SDL.Events.SDL_Keycode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean)
   is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
      use type Adi.SDL.Events.SDL_Keymod;
      use type Adi.SDL.Events.SDL_Scancode;
      Shift_Mod : constant Boolean :=
        (Key_Mod and Adi.SDL.Events.SDL_KMOD_SHIFT) /= 0;
      Next_Focus : Widget_Handle := Null_Handle;
      Key_Root   : constant Widget_Handle := Active_Key_Root (W);
      Handled    : Boolean := False;
      Taken      : Boolean := False;
   begin
      --  Before the hook, which may take the press or close the overlay
      if not Repeat then
         W.Key_Press_Overlay :=
           (if Key_Root = W.Root then Null_Handle else Key_Root);
      end if;

      declare
         SC : constant Adi.SDL.Events.SDL_Scancode := Scancode;
         KC : constant Adi.SDL.Events.SDL_Keycode  := Keycode;
         KM : constant Adi.SDL.Events.SDL_Keymod   := Key_Mod;
         R  : constant Boolean                     := Repeat;
         procedure Call (CB : Key_Down_Callback) is
         begin CB (SC, KC, KM, R, Handled); end Call;
         procedure Emit is new Key_Down_Signals.For_Each (Call);
      begin
         Emit (W.Key_Down_Sig);
      end;

      --  An app-level hook consumed the event: skip Tab traversal and the
      --  focused-widget dispatch below.  This is the contract that lets
      --  app shortcuts (Esc, Space-to-advance, F-keys) win over whatever
      --  widget happens to have focus.
      if Handled then
         return;
      end if;

      --  A key held on after closing the overlay it was pressed in does
      --  nothing to what is behind.
      if Repeat and then W.Key_Press_Overlay /= Null_Handle
        and then (Overlay_Index (W, W.Key_Press_Overlay) = 0
                  or else not Widget_Participates (W.Key_Press_Overlay))
      then
         return;
      end if;

      if Scancode = Adi.SDL.Events.SDL_SCANCODE_TAB then
         if Is_Focus_Candidate (W.Focused_Widget)
           and then Is_In_Subtree (Key_Root, W.Focused_Widget)
           and then Adi.Widget.Window_Bridge.Tab_Within
                      (W.Focused_Widget, Backward => Shift_Mod, Entering => False)
         then
            return;
         end if;

         if Shift_Mod then
            Next_Focus := Prev_Focusable (Key_Root, W.Focused_Widget);
            if not Is_Valid (Next_Focus) then
               Next_Focus := Last_Focusable (Key_Root);
            end if;
         else
            Next_Focus := Next_Focusable (Key_Root, W.Focused_Widget);
            if not Is_Valid (Next_Focus) then
               Next_Focus := First_Focusable (Key_Root);
            end if;
         end if;

         if Is_Valid (Next_Focus) then
            Set_Focused_Widget (W, Next_Focus);
            --  Also where it was the only one, and the focus goes round.
            if W.Focused_Widget = Next_Focus then
               Taken := Adi.Widget.Window_Bridge.Tab_Within
                 (Next_Focus, Backward => Shift_Mod, Entering => True);
            end if;
         end if;
         return;
      end if;

      if Is_Valid (W.Focused_Widget)
        and then Is_In_Subtree (Key_Root, W.Focused_Widget)
        and then not Is_Disabled (W.Focused_Widget)
      then
         Taken := Takes_Key (W.Focused_Widget, Scancode, Key_Mod);
         Adi.Widget.On_Key_Down (W.Focused_Widget, Scancode, Key_Mod, Repeat);

         --  For overlays (modal dialogs), also let the overlay root handle
         --  Escape so that dismiss-on-escape works regardless of which
         --  child widget is focused.
         if Scancode = Adi.SDL.Events.SDL_SCANCODE_ESCAPE
           and then Key_Root /= W.Root
           and then W.Focused_Widget /= Key_Root
         then
            Adi.Widget.On_Key_Down (Key_Root, Scancode, Key_Mod, Repeat);
         end if;
      elsif Is_Valid (Key_Root) then
         Taken := Takes_Key (Key_Root, Scancode, Key_Mod);
         Adi.Widget.On_Key_Down (Key_Root, Scancode, Key_Mod, Repeat);
      end if;

      --  What the widget given the key leaves, scrolls: from the focus, or
      --  where the last press landed while nothing has it, or the
      --  root (as Chromium scrolls from the focused or last clicked
      --  node, else the document).
      if not Taken and then Is_Valid (Key_Root) then
         Scroll_By_Key
           (Start =>
              (if Is_Valid (W.Focused_Widget)
                 and then Is_In_Subtree (Key_Root, W.Focused_Widget)
               then W.Focused_Widget
               elsif Is_Valid (W.Key_Scroll_Anchor)
                 and then Is_In_Subtree (Key_Root, W.Key_Scroll_Anchor)
               then W.Key_Scroll_Anchor
               else Key_Root),
            Scancode => Scancode,
            Key_Mod  => Key_Mod);
      end if;
   end On_Key_Down;

   ---------------
   -- On_Key_Up --
   ---------------

   procedure On_Key_Up
     (W        : in out Window;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean)
   is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
   begin
      if Is_Valid (W.Focused_Widget)
        and then Is_In_Subtree (Active_Key_Root (W), W.Focused_Widget)
        and then not Is_Disabled (W.Focused_Widget)
      then
         Adi.Widget.On_Key_Up (W.Focused_Widget, Scancode, Key_Mod, Repeat);
      elsif Is_Valid (Active_Key_Root (W)) then
         Adi.Widget.On_Key_Up (Active_Key_Root (W), Scancode, Key_Mod, Repeat);
      end if;
   end On_Key_Up;

   -------------------
   -- On_Text_Input --
   -------------------

   procedure On_Text_Input (W : in out Window; Text : String) is
      Guard : Dispatch_Guard;
      pragma Unreferenced (Guard);
   begin
      if Is_Valid (W.Focused_Widget)
        and then Is_In_Subtree (Active_Key_Root (W), W.Focused_Widget)
        and then not Is_Disabled (W.Focused_Widget)
      then
         Adi.Widget.On_Text_Input (W.Focused_Widget, Text);
      elsif Is_Valid (Active_Key_Root (W)) then
         Adi.Widget.On_Text_Input (Active_Key_Root (W), Text);
      end if;
   end On_Text_Input;

   ----------
   -- Tick --
   ----------

   procedure Tick (W : in out Window; DT : Duration) is
      Guard                : Dispatch_Guard;
      pragma Unreferenced (Guard);
      Root_Dirty_Before    : constant Boolean :=
        (Is_Valid (W.Root) and then Is_Dirty (W.Root));
      Overlay_Dirty_Before : constant Boolean := Is_Any_Overlay_Dirty (W);
      Root_Dirty_After     : Boolean;
      Overlay_Dirty_After  : Boolean;
   begin
      Debug_Tick_No := Debug_Tick_No + 1;
      W.Stats_Last_DT := DT;
      Advance_Touch (W, DT);

      declare
         D : constant Duration := DT;
         procedure Call (CB : Tick_Callback) is begin CB (D); end Call;
         procedure Emit is new Tick_Signals.For_Each (Call);
      begin
         Emit (W.Tick_Sig);
      end;

      if Is_Valid (W.Root) then
         Tick_Animations (W.Root, DT);
      end if;

      --  Over a copy: a tick may reach a callback that closes an overlay.
      declare
         Ticked : constant Overlay_Vectors.Vector := W.Overlays;
      begin
         for Overlay of Ticked loop
            if Is_Valid (Overlay) then
               Tick_Animations (Overlay, DT);
            end if;
         end loop;
      end;

      Root_Dirty_After := (Is_Valid (W.Root) and then Is_Dirty (W.Root));
      Overlay_Dirty_After := Is_Any_Overlay_Dirty (W);

      if Root_Dirty_After /= Root_Dirty_Before
        or else Overlay_Dirty_After /= Overlay_Dirty_Before
      then
         Debug_Log
           ("tick=" & Natural'Image (Debug_Tick_No)
            & " dt=" & Duration'Image (DT)
            & " root_dirty " & Boolean'Image (Root_Dirty_Before)
            & "->" & Boolean'Image (Root_Dirty_After)
            & " overlay_dirty " & Boolean'Image (Overlay_Dirty_Before)
            & "->" & Boolean'Image (Overlay_Dirty_After));
      end if;
   end Tick;

   -------------
   -- Reshape --
   -------------

   procedure Reshape (W : in out Window; SZ : Size_2D) is
   begin
      Handle_Resize(W, (Width => SZ.Width, Height => SZ.Height));
   end Reshape;
   --------------
   -- Get_Size --
   --------------
function Get_Size (W : in out Window) return Size_2D is
   begin
      return (Width => W.Size.Width, Height => W.Size.Height);
   end Get_Size;

    function Actual_Size(W: in out Window) return Size_2D is
       W_Width, W_Height : aliased int;
       Ok                : Adi.SDL.C_bool;
    begin
       --  Pixel size, not point size: the layout system, mouse coords (via
       --  SDL_ConvertEventToRenderCoordinates) and the renderer all operate
       --  in physical pixels.
       Ok := SDL_GetWindowSizeInPixels (W.Internal.win, W_Width'Access, W_Height'Access);
       SDL_Assert (Ok, "SDL_GetWindowSizeInPixels");
       if not Boolean (Ok) then
          return W.Size;
       end if;
       return (Width => Pixel_Type (W_Width), Height => Pixel_Type (W_Height));
    end Actual_Size;

   ----------------
   -- Initialize --
   ----------------

   overriding procedure Initialize (W : in out Window) is
   begin
      null;
   end Initialize;

   ---------------
   -- Tear_Down --
   ---------------

   --  The overlays, then the root. An exception from one tree's teardown
   --  does not stop it: the first is kept in Failure, the later ones
   --  logged. A tree still there after its Destroy raised (refused) is
   --  put back and Stood set. Storage_Error stops it, the tree it reached
   --  and those not reached left the window's.
   procedure Tear_Down
     (W        : in out Window;
      Failure  : in out Ada.Exceptions.Exception_Occurrence;
      Failures : in out Natural;
      Stood    : out Boolean)
   is
      procedure Keep (E : Ada.Exceptions.Exception_Occurrence) is
      begin
         Failures := Failures + 1;
         if Failures = 1 then
            Ada.Exceptions.Save_Occurrence (Failure, E);
         else
            Adi.Log.Warning
              ("Adi.Window.Destroy: exception" & Failures'Image
               & " during a teardown, dropped: "
               & Ada.Exceptions.Exception_Information (E));
         end if;
      end Keep;

      --  Whether T is gone after its Destroy, or goes with a destroy
      --  under way.
      function Tear (T : Widget_Handle) return Boolean is
         H : Widget_Handle := T;
      begin
         begin
            Destroy (H);
         exception
            when Storage_Error =>
               raise;
            when E : others =>
               Keep (E);
         end;
         return not Is_Valid (T)
           or else Adi.Widget.Window_Bridge.Is_Destroying (T);
      end Tear;

      --  Overlays put back, ahead of those not reached.
      Kept : Natural := 0;
   begin
      Stood := False;
      --  Clear all widget refs first so Destroy hooks don't chase stale state.
      W.Focused_Widget := Null_Handle;
      W.Hovered_Widget := Null_Handle;
      W.Pressed_Widget := Null_Handle;

      --  Each overlay leaves the list as it is reached; one a callback
      --  took out meanwhile is destroyed all the same.
      declare
         Snapshot : constant Overlay_Vectors.Vector := W.Overlays;
      begin
         for OH of Snapshot loop
            if Is_Valid (OH) then
               declare
                  At_I : constant Natural := Overlay_Index (W, OH);
                  Gone : Boolean;
               begin
                  if At_I > 0 then
                     W.Overlays.Delete (At_I);
                     Mark_Top (OH, False);
                  end if;
                  begin
                     Gone := Tear (OH);
                  exception
                     when Storage_Error =>
                        if Is_Valid (OH) then
                           W.Overlays.Insert (Kept + 1, OH);
                           Mark_Top (OH, True);
                        end if;
                        raise;
                  end;
                  if not Gone then
                     W.Overlays.Insert (Kept + 1, OH);
                     Mark_Top (OH, True);
                     Kept := Kept + 1;
                     Stood := True;
                  end if;
               end;
            end if;
         end loop;
      end;

      if Is_Valid (W.Root) then
         declare
            R    : constant Widget_Handle := W.Root;
            Gone : Boolean;
         begin
            Mark_Top (R, False);
            W.Root := Null_Handle;
            begin
               Gone := Tear (R);
            exception
               when Storage_Error =>
                  if Is_Valid (R) then
                     W.Root := R;
                     Mark_Top (R, True);
                  end if;
                  raise;
            end;
            if not Gone then
               W.Root := R;
               Mark_Top (R, True);
               Stood := True;
            end if;
         end;
      end if;
   end Tear_Down;

   --  What a widget Destroy refuses of one of the window's trees, refused
   --  up front: one being laid out, measured or drawn. One already being
   --  destroyed goes with that destroy.
   procedure Refuse_If_Held (W : Window) is
      function Held (T : Widget_Handle) return Boolean is
        (Is_Valid (T) and then Adi.Widget.Tree_Is_Busy (T)
         and then not Adi.Widget.Window_Bridge.Is_Destroying (T));
   begin
      Refuse_If_Walked (W);
      if Held (W.Root) or else (for some O of W.Overlays => Held (O)) then
         raise Adi.Widget.Tree_Busy with
           "Adi.Window: a tree of the window is being laid out, measured or"
           & " drawn; post the change through Adi.Dispatch";
      end if;
   end Refuse_If_Held;

   --  Tear_Down, refused up front, W marked as being destroyed. The mark
   --  is the caller's to clear but on Storage_Error.
   procedure Tear_Down_Marked
     (W        : in out Window;
      Failure  : in out Ada.Exceptions.Exception_Occurrence;
      Failures : in out Natural;
      Stood    : out Boolean) is
   begin
      Refuse_If_Held (W);
      W.Destroying := True;
      Tear_Down (W, Failure, Failures, Stood);
   exception
      when Storage_Error =>
         W.Destroying := False;
         raise;
   end Tear_Down_Marked;

   procedure Destroy_Widget_Tree (W : in out Window) is
      Failure  : Ada.Exceptions.Exception_Occurrence;
      Failures : Natural := 0;
      Stood    : Boolean;
   begin
      if W.Destroying then
         return;
      end if;
      Tear_Down_Marked (W, Failure, Failures, Stood);
      W.Destroying := False;

      if Failures > 0 then
         Ada.Exceptions.Reraise_Occurrence (Failure);
      end if;
   end Destroy_Widget_Tree;

   procedure Destroy (H : in out Window_Handle) is
      Ptr      : constant Window_Access := Live (H);
      Failure  : Ada.Exceptions.Exception_Occurrence;
      Failures : Natural := 0;
      Stood    : Boolean;
   begin
      --  One being destroyed goes with the destroy under way.
      if Ptr = null or else Ptr.Destroying then
         H.Id := Window_Stores.Null_Id;
         return;
      end if;
      Tear_Down_Marked (Ptr.all, Failure, Failures, Stood);

      if Stood then
         --  H kept: the window and what is left of its trees are there
         --  to destroy again.
         Ptr.Destroying := False;
      else
         if Dispatch_Depth > 0 then
            Pending_Destroy_Ids.Append (H.Id);
         else
            Window_Stores.Request_Destroy (H.Id);
         end if;
         H.Id := Window_Stores.Null_Id;
      end if;

      if Failures > 0 then
         Ada.Exceptions.Reraise_Occurrence (Failure);
      end if;
   end Destroy;

   -- Finalize --
   --------------

   overriding procedure Finalize (W : in out Window) is
      procedure Free is new Ada.Unchecked_Deallocation
        (Internal, Internal_Access);
   begin
      --  Destroy widget trees if not already done by Destroy_Widget_Tree.
      --  Flip the library-finalization flag so that Adi.Widget skips the
      --  dispatching On_Destroy / Clear_Items calls — by this point the
      --  widget's tagged-type vtable may already be torn down (its scope
      --  has been finalized) and a dispatching call would fault below
      --  the level where GNAT's signal-to-exception mapping is still
      --  active.  See Destroy_Subtree's comment for the full rationale.
      if Is_Valid (W.Root) or else not W.Overlays.Is_Empty then
         declare
            Failure  : Ada.Exceptions.Exception_Occurrence;
            Failures : Natural := 0;
            Stood    : Boolean;
         begin
            Adi.Widget.Begin_Library_Finalization;
            begin
               Tear_Down (W, Failure, Failures, Stood);
            exception
               --  Out of memory: what is left is the application's, and
               --  no window's.
               when E : others =>
                  Adi.Log.Error
                    ("Adi.Window.Finalize: teardown stopped: "
                     & Ada.Exceptions.Exception_Name (E));
                  for O of W.Overlays loop
                     Mark_Top (O, False);
                  end loop;
                  W.Overlays.Clear;
                  Mark_Top (W.Root, False);
                  W.Root := Null_Handle;
            end;
            Adi.Widget.End_Library_Finalization;
         end;
      end if;

      if W.Internal /= null then
         Unregister_Live_Window (W.Internal.win);
         Adi.SDL.Events.SDL_RemoveEventWatch
           (Note_Device_Event'Access, W.Internal.all'Address);
      end if;
      Adi.Render.Destroy (W.Ctx);
      if W.Internal /= null then
         if W.Internal.ren /= null then
            SDL_DestroyRenderer (W.Internal.ren);
         end if;
         if W.Internal.win /= null then
            SDL_DestroyWindow (W.Internal.win);
         end if;
         Free (W.Internal);
      end if;
   end Finalize;

    procedure Handle_Resize (W : in out Window; New_Size : Size_2D) is
      Size_Changed  : constant Boolean :=
        W.Size.Width /= New_Size.Width or else W.Size.Height /= New_Size.Height;
      Scale_Changed : Boolean := False;
    begin
       if Size_Changed then
          W.Size := New_Size;
          W.Geometry := (0.0, 0.0, New_Size.Width, New_Size.Height);

          if Is_Valid (W.Root) then
             Set_Geometry (W.Root, Walked_Root_Geometry (W));
             Mark_Dirty (W.Root);
          end if;

          --  Overlays (e.g. dialogs) often recompute their internal panel
          --  geometry during Update/Build_Items, so they must also be dirtied
          --  on size changes, not just scale changes.
          for I in 1 .. Natural (W.Overlays.Length) loop
             declare
                Overlay : constant Widget_Handle := W.Overlays.Element (I);
             begin
                if Is_Valid (Overlay) then
                   Mark_Dirty (Overlay);
                end if;
             end;
          end loop;

          W.Needs_Layout := True;
          W.Resize_Triggered_Layout := True;
          W.Redraw_After_Resize := True;
       end if;

       Apply_Render_Logical_Presentation (W);
       Scale_Changed := Refresh_DIP_Scale (W);
       Refresh_Viewport_Size (W);
       if Scale_Changed then
          Invalidate_For_Scale_Change (W);
       end if;
       if Size_Changed or else Scale_Changed then
          Adi.Widget.Window_Bridge.Viewport_Changed (Get_Handle (W));
       end if;
    end Handle_Resize;

    ---------------------
    -- Request_Redraw --
    ---------------------

    procedure Request_Redraw (W : in out Window) is
    begin
       W.Force_Redraw := True;
    end Request_Redraw;

    procedure Set_Debug_Stats (W : in out Window; Enabled : Boolean) is
    begin
       W.Debug_Stats_On := Enabled;
       W.Force_Redraw := True;
    end Set_Debug_Stats;

    procedure Set_Debug_Stats (H : Window_Handle; Enabled : Boolean) is
       Ptr : constant Window_Access := Live (H);
    begin
       if Ptr /= null then
          Set_Debug_Stats (Ptr.all, Enabled);
       end if;
    end Set_Debug_Stats;

    procedure Set_Texture_Budget
      (W : in out Window; Bytes : Adi.Texture_Cache.Byte_Count) is
    begin
       Adi.Render.Set_Texture_Budget (W.Ctx, Bytes);
    end Set_Texture_Budget;

    procedure Set_Texture_Budget
      (H : Window_Handle; Bytes : Adi.Texture_Cache.Byte_Count)
    is
       Ptr : constant Window_Access := Live (H);
    begin
       if Ptr /= null then
          Set_Texture_Budget (Ptr.all, Bytes);
       end if;
    end Set_Texture_Budget;

    function Get_Texture_Stats (W : Window) return Texture_Stats
    is (Adi.Render.Get_Texture_Stats (W.Ctx));

    function Get_Texture_Stats (H : Window_Handle) return Texture_Stats is
       Ptr : constant Window_Access := Live (H);
    begin
       if Ptr = null then
          return (others => <>);
       end if;
       return Get_Texture_Stats (Ptr.all);
    end Get_Texture_Stats;

    procedure Connect_Post_Render
      (W : in out Window; CB : Post_Render_Proc) is
    begin
       W.Post_Render.Connect (CB);
    end Connect_Post_Render;

    function Connect_Post_Render
      (W : in out Window; CB : Post_Render_Proc)
       return Post_Render_Signals.Connection_Id is
    begin
       return W.Post_Render.Connect (CB);
    end Connect_Post_Render;

    procedure Disconnect_Post_Render
      (W : in out Window; Id : Post_Render_Signals.Connection_Id) is
    begin
       W.Post_Render.Disconnect (Id);
    end Disconnect_Post_Render;

    procedure Connect_Frame
      (W : in out Window; CB : Frame_Proc) is
    begin
       W.Frame.Connect (CB);
    end Connect_Frame;

    function Connect_Frame
      (W : in out Window; CB : Frame_Proc)
       return Frame_Signals.Connection_Id is
    begin
       return W.Frame.Connect (CB);
    end Connect_Frame;

    procedure Disconnect_Frame
      (W : in out Window; Id : Frame_Signals.Connection_Id) is
    begin
       W.Frame.Disconnect (Id);
    end Disconnect_Frame;

    procedure Connect_Device_Reset
      (W : in out Window; CB : Device_Reset_Callback) is
    begin
       W.Device_Reset.Connect (CB);
    end Connect_Device_Reset;

    function Connect_Device_Reset
      (W : in out Window; CB : Device_Reset_Callback)
       return Device_Reset_Signals.Connection_Id is
    begin
       return W.Device_Reset.Connect (CB);
    end Connect_Device_Reset;

    procedure Disconnect_Device_Reset
      (W : in out Window; Id : Device_Reset_Signals.Connection_Id) is
    begin
       W.Device_Reset.Disconnect (Id);
    end Disconnect_Device_Reset;

    procedure Connect_Close_Request
      (W : in out Window; CB : Close_Request_Callback) is
    begin
       W.Close_Request.Connect (CB);
    end Connect_Close_Request;

    procedure Connect_Close_Request
      (H  : Window_Handle;
       CB : Close_Request_Callback)
    is
       Ptr : constant Window_Access := Live (H);
    begin
       if Ptr /= null then
          Connect_Close_Request (Ptr.all, CB);
       end if;
    end Connect_Close_Request;

    function Connect_Close_Request
      (W : in out Window; CB : Close_Request_Callback)
       return Close_Request_Signals.Connection_Id is
    begin
       return W.Close_Request.Connect (CB);
    end Connect_Close_Request;

    procedure Disconnect_Close_Request
      (W : in out Window; Id : Close_Request_Signals.Connection_Id) is
    begin
       W.Close_Request.Disconnect (Id);
    end Disconnect_Close_Request;

    function Handle_Close_Request (W : in out Window) return Boolean is
       Guard : Dispatch_Guard;
       pragma Unreferenced (Guard);
       Allow : Boolean := True;
       H : constant Window_Handle := Get_Handle (W);
       procedure Call (CB : Close_Request_Callback) is
       begin
          CB (H, Allow);
       end Call;
       procedure Emit is new Close_Request_Signals.For_Each (Call);
    begin
       Emit (W.Close_Request);
       return Allow;
    end Handle_Close_Request;

    function Get_Frame_Stats (W : Window) return Frame_Stats is
    begin
       return (Frame_No             => W.Stats_Frame_No,
               Render_Us            => W.Stats_Render_Us,
               Update_Us            => W.Stats_Update_Us,
               Layout_Us            => W.Stats_Layout_Us,
               Draw_Us              => W.Stats_Draw_Us,
               Present_Us           => W.Stats_Present_Us,
               Last_DT              => W.Stats_Last_DT,
               Layout_Count         => W.Stats_Layout_Count,
               Style_Resolves       => W.Stats_Style_Resolves,
               Style_Hits           => W.Stats_Style_Hits,
               Style_Memo_Hits      => W.Stats_Style_Memo_Hits,
               Style_Computes       => W.Stats_Style_Computes,
               Layout_Calls         => W.Stats_Layout_Calls,
               Layout_Skips         => W.Stats_Layout_Skips,
               Pref_Calls           => W.Stats_Pref_Calls,
               Pref_Hits            => W.Stats_Pref_Hits,
               Tick_Visits          => W.Stats_Tick_Visits,
               Selector_Memo_Hits   => W.Stats_Sel_Memo_Hits,
               Selector_Memo_Misses => W.Stats_Sel_Memo_Misses);
    end Get_Frame_Stats;

    function Get_Frame_Stats (H : Window_Handle) return Frame_Stats is
       Ptr : constant Window_Access := Live (H);
    begin
       if Ptr = null then
          return (others => <>);
       end if;
       return Get_Frame_Stats (Ptr.all);
    end Get_Frame_Stats;

   ---------------------------------------------------------------------------
   --  Destroy detach hook (registered into Adi.Widget at elaboration)
   ---------------------------------------------------------------------------

   procedure On_Widget_Destroy (H : Widget_Handle) is
      Host : constant Window_Handle := Find_Host_Window (H);
   begin
      if not Is_Valid (Host) then
         return;
      end if;

      --  Borrowed for this call only: the widget is detached and its
      --  subtree destroyed after this returns, and nothing here may
      --  outlive that.
      declare
         R : constant Window_Ref := Borrow (Host);
      begin
         Clear_Widget_Refs_In_Subtree (R.Ptr.all, H);

         if R.Ptr.Root = H then
            Place_Root (Window (R.Ptr.all), Null_Handle);
         end if;

         if Overlay_Index (Window (R.Ptr.all), H) > 0 then
            Remove_Overlay (R.Ptr.all, H);
         end if;
      end;
   end On_Widget_Destroy;

   function Create_Window_Handle
     (Title     : String;
      S         : Window_Extent;
      Maximized : Boolean := False) return Window_Handle
   is
      --  Bootstrapped hidden and unmaximized: the scale and density are
      --  only knowable once a window exists, and SDL_SetWindowSize has no
      --  effect on a maximized window, so maximizing waits until the
      --  restore size has been established. Nothing is shown until the
      --  requested size has actually been applied. The renderer comes
      --  once the window has its size: made at the bootstrap size, on
      --  Wayland it drew its first frame into a 100x100 buffer. It comes
      --  before the window is shown, since SDL recreates the native window
      --  for a GL or Vulkan renderer, which shown would appear twice.
      use Interfaces.C.Strings;
      C_Title : chars_ptr := New_String (Title);
      Win : constant Adi.SDL.Video.SDL_Window_Ptr :=
        Adi.SDL.Video.SDL_Window_Ptr
          (Adi.SDL.Video.SDL_CreateWindow
             (C_Title, 100, 100,
              SDL_WINDOW_RESIZABLE or SDL_WINDOW_HIGH_PIXEL_DENSITY
              or SDL_WINDOW_HIDDEN));
      Ren : Adi.SDL.Render.SDL_Renderer_Ptr := null;

      Wants_Bounds : constant Boolean :=
        S.Width.Unit = Pct or else S.Height.Unit = Pct;

      --  SDL's error is thread-local and cleanup may overwrite it, so it
      --  is read before Destroy. Omitted where the failure is ours rather
      --  than SDL's, since the last error would then be unrelated.
      procedure Fail (Message : String; From_SDL : Boolean := True) is
         Detail : constant String :=
           (if From_SDL
            then ": " & Interfaces.C.Strings.Value (Adi.SDL.SDL_GetError)
            else "");
      begin
         if Ren /= null then
            Adi.SDL.Render.SDL_DestroyRenderer (Ren);
         end if;
         if Win /= null then
            Adi.SDL.Video.SDL_DestroyWindow (Win);
         end if;
         raise Adi.SDL.SDL_Error with Message & Detail;
      end Fail;
   begin
      Free (C_Title);
      if Win = null then
         Fail ("window could not be created");
      end if;

      declare
         Raw_Den : constant Pixel_Type :=
           Pixel_Type (Adi.SDL.Video.SDL_GetWindowPixelDensity (Win));
         --  A failed query reads as zero; treating that as a tiny density
         --  would turn a modest extent into tens of thousands of
         --  coordinates, so fall back to parity.
         Density : constant Pixel_Type :=
           (if Raw_Den > 0.0 then Raw_Den else 1.0);
         Scale   : constant Pixel_Type := Effective_Display_Scale (Win);
         Bounds  : aliased SDL_Rect := (0, 0, 0, 0);
         --  Only percentages need the display's bounds, so a failure to
         --  read them is only fatal when one is in play.
         Got_Bounds : constant Boolean :=
           (if Wants_Bounds
            then Boolean (Adi.SDL.Video.SDL_GetDisplayUsableBounds
                            (Adi.SDL.Video.SDL_GetDisplayForWindow (Win),
                             Bounds'Access))
            else True);
         Usable  : constant Size_2D :=
           (Pixel_Type (Bounds.w), Pixel_Type (Bounds.h));
         W_Px, H_Px : aliased int := 0;
      begin
         if Wants_Bounds
           and then (not Got_Bounds
                     or else Usable.Width <= 0.0 or else Usable.Height <= 0.0)
         then
            Fail ("a percentage extent needs the display's usable bounds, "
                  & "which SDL did not report",
                  From_SDL => not Got_Bounds);
         end if;

         declare
            R : constant Resolved_Extent :=
              Resolve_Extent (S, Scale, Density, Usable,
                              Adi.Layout_Util.Get_Px_Maps_To_Dip);
            --  A window that cannot be sized, as on Android, has a size of
            --  its own, which is read back below.
            Ignored : constant Adi.SDL.C_bool :=
              Adi.SDL.Video.SDL_SetWindowSize
                (Win, int (R.Coords.Width), int (R.Coords.Height));
         begin
            null;
         end;

         --  SetWindowSize is asynchronous, so go on only once the window
         --  manager has acted on it.
         if not Boolean (Adi.SDL.Video.SDL_SyncWindow (Win)) then
            Fail ("window size change was not applied");
         end if;

         Ren := New_Renderer (Win);
         if Ren = null then
            Fail ("window renderer could not be created");
         end if;

         --  The size a window ends up with is whatever was granted, so
         --  take it from SDL rather than from the request. Leaving the
         --  bootstrap size in place would be worse than failing.
         if not Boolean (Adi.SDL.Video.SDL_GetWindowSizeInPixels
                           (Win, W_Px'Access, H_Px'Access))
         then
            Fail ("window size could not be read back");
         end if;

         if not Boolean (Adi.SDL.Video.SDL_ShowWindow (Win)) then
            Fail ("window could not be shown");
         end if;

         if Maximized then
            declare
               Ignored : constant Adi.SDL.C_bool :=
                 Adi.SDL.Video.SDL_MaximizeWindow (Win);
            begin
               null;
            end;
         end if;

         return Adopt_Window (Win, Ren, (Pixel_Type (W_Px), Pixel_Type (H_Px)));
      end;
   end Create_Window_Handle;


   ---------------------------------------------------------------------------
   --  Handle overloads for the operations the frame loop drives
   ---------------------------------------------------------------------------

   function Get_Renderer (H : Window_Handle) return SDL_Renderer_Ptr is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then null else Get_Renderer (Ptr.all));
   end Get_Renderer;

   procedure Request_Redraw (H : Window_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Request_Redraw (Ptr.all);
      end if;
   end Request_Redraw;

   --  True for a window that is gone: there is nothing left to veto the
   --  close, and the caller is asking whether it may proceed.
   function Handle_Close_Request (H : Window_Handle) return Boolean is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then True else Handle_Close_Request (Ptr.all));
   end Handle_Close_Request;

   function Actual_Size (H : Window_Handle) return Size_2D is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then (0.0, 0.0) else Actual_Size (Ptr.all));
   end Actual_Size;

   procedure Tick (H : Window_Handle; DT : Duration) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Tick (Ptr.all, DT);
      end if;
   end Tick;

   procedure On_Text_Input (H : Window_Handle; Text : String) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Text_Input (Ptr.all, Text);
      end if;
   end On_Text_Input;

   procedure On_Mouse_Move (H : Window_Handle; X, Y : Pixel_Type) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Mouse_Move (Ptr.all, X, Y);
      end if;
   end On_Mouse_Move;

   procedure On_Mouse_Down
     (H      : Window_Handle;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Mouse_Down (Ptr.all, X, Y, Button, Clicks);
      end if;
   end On_Mouse_Down;

   procedure On_Mouse_Up
     (H      : Window_Handle;
      X, Y   : Pixel_Type;
      Button : Mouse_Button)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Mouse_Up (Ptr.all, X, Y, Button);
      end if;
   end On_Mouse_Up;

   procedure On_Finger_Down
     (H      : Window_Handle;
      Finger : Finger_Id;
      X, Y   : Pixel_Type;
      Time   : Duration)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Finger_Down (Ptr.all, Finger, X, Y, Time);
      end if;
   end On_Finger_Down;

   procedure On_Finger_Move
     (H      : Window_Handle;
      Finger : Finger_Id;
      X, Y   : Pixel_Type;
      Time   : Duration)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Finger_Move (Ptr.all, Finger, X, Y, Time);
      end if;
   end On_Finger_Move;

   procedure On_Finger_Up
     (H      : Window_Handle;
      Finger : Finger_Id;
      X, Y   : Pixel_Type;
      Time   : Duration)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Finger_Up (Ptr.all, Finger, X, Y, Time);
      end if;
   end On_Finger_Up;

   procedure On_Finger_Cancel (H : Window_Handle; Finger : Finger_Id) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         On_Finger_Cancel (Ptr.all, Finger);
      end if;
   end On_Finger_Cancel;

   function Has_Overlay
     (H : Window_Handle; Overlay : Widget_Handle) return Boolean
   is
      Ptr : constant Window_Access := Live (H);
   begin
      return Ptr /= null
        and then Is_Valid (Overlay)
        and then Overlay_Index (Ptr.all, Overlay) > 0;
   end Has_Overlay;

   procedure Cancel_Touch (H : Window_Handle) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Cancel_Touch (Ptr.all);
      end if;
   end Cancel_Touch;

   ---------------------------------------------------------------------------
   --  Subscription management by handle
   ---------------------------------------------------------------------------

   function Connect_Tick (H : Window_Handle; CB : Tick_Callback)
      return Tick_Signals.Connection_Id
   is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then Tick_Signals.No_Connection
              else Connect_Tick (Ptr.all, CB));
   end Connect_Tick;

   procedure Disconnect_Tick
     (H : Window_Handle; Id : Tick_Signals.Connection_Id)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Disconnect_Tick (Ptr.all, Id);
      end if;
   end Disconnect_Tick;

   function Connect_Key_Down (H : Window_Handle; CB : Key_Down_Callback)
      return Key_Down_Signals.Connection_Id
   is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then Key_Down_Signals.No_Connection
              else Connect_Key_Down (Ptr.all, CB));
   end Connect_Key_Down;

   procedure Disconnect_Key_Down
     (H : Window_Handle; Id : Key_Down_Signals.Connection_Id)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Disconnect_Key_Down (Ptr.all, Id);
      end if;
   end Disconnect_Key_Down;

   procedure Connect_Post_Render (H : Window_Handle; CB : Post_Render_Proc) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Connect_Post_Render (Ptr.all, CB);
      end if;
   end Connect_Post_Render;

   function Connect_Post_Render (H : Window_Handle; CB : Post_Render_Proc)
      return Post_Render_Signals.Connection_Id
   is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then Post_Render_Signals.No_Connection
              else Connect_Post_Render (Ptr.all, CB));
   end Connect_Post_Render;

   procedure Disconnect_Post_Render
     (H : Window_Handle; Id : Post_Render_Signals.Connection_Id)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Disconnect_Post_Render (Ptr.all, Id);
      end if;
   end Disconnect_Post_Render;

   procedure Connect_Frame (H : Window_Handle; CB : Frame_Proc) is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Connect_Frame (Ptr.all, CB);
      end if;
   end Connect_Frame;

   function Connect_Frame (H : Window_Handle; CB : Frame_Proc)
      return Frame_Signals.Connection_Id
   is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then Frame_Signals.No_Connection
              else Connect_Frame (Ptr.all, CB));
   end Connect_Frame;

   procedure Disconnect_Frame
     (H : Window_Handle; Id : Frame_Signals.Connection_Id)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Disconnect_Frame (Ptr.all, Id);
      end if;
   end Disconnect_Frame;

   procedure Connect_Device_Reset
     (H : Window_Handle; CB : Device_Reset_Callback)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Connect_Device_Reset (Ptr.all, CB);
      end if;
   end Connect_Device_Reset;

   function Connect_Device_Reset
     (H : Window_Handle; CB : Device_Reset_Callback)
      return Device_Reset_Signals.Connection_Id
   is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then Device_Reset_Signals.No_Connection
              else Connect_Device_Reset (Ptr.all, CB));
   end Connect_Device_Reset;

   procedure Disconnect_Device_Reset
     (H : Window_Handle; Id : Device_Reset_Signals.Connection_Id)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Disconnect_Device_Reset (Ptr.all, Id);
      end if;
   end Disconnect_Device_Reset;

   function Connect_Close_Request
     (H : Window_Handle; CB : Close_Request_Callback)
      return Close_Request_Signals.Connection_Id
   is
      Ptr : constant Window_Access := Live (H);
   begin
      return (if Ptr = null then Close_Request_Signals.No_Connection
              else Connect_Close_Request (Ptr.all, CB));
   end Connect_Close_Request;

   procedure Disconnect_Close_Request
     (H : Window_Handle; Id : Close_Request_Signals.Connection_Id)
   is
      Ptr : constant Window_Access := Live (H);
   begin
      if Ptr /= null then
         Disconnect_Close_Request (Ptr.all, Id);
      end if;
   end Disconnect_Close_Request;


begin
   Adi.Widget.Window_Bridge.Install_Destroy_Notice
     (On_Widget_Destroy'Access);
   Adi.Widget.Window_Bridge.Install_Busy_Query (Host_Is_Busy'Access);
   Adi.Widget.Window_Bridge.Install_Hover_Mover (Hover_In_Host'Access);



end Adi.Window;
