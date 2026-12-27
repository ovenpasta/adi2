--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0


pragma Ada_2022;

with Ada.Numerics.Elementary_Functions; use Ada.Numerics.Elementary_Functions;
with Ada.Containers; use Ada.Containers;
with Ada.Containers.Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Exceptions;
with Ada.Tags;
with Ada.Unchecked_Conversion;
with Ada.Unchecked_Deallocation;
with Adi.Bidi;
with Adi.C_Text;
with Adi.Grid_Placement; use Adi.Grid_Placement;
with Adi.Heap_Arrays;
with Adi.Layout_Util; use Adi.Layout_Util;
with Adi.Log;
with Adi.Clock;
with Adi.Shadow;
with Adi.Texture_Cache;
with Adi.SDL; use Adi.SDL;
with Adi.SDL.Render; use Adi.SDL.Render;
with Adi.SDL.Pixelformat; use Adi.SDL.Pixelformat;
with Adi.SDL.TTF; use Adi.SDL.TTF;
with Adi.SDL.TTF.TextEngine; use Adi.SDL.TTF.TextEngine;
with Adi.SDL.Surface; use Adi.SDL.Surface;
with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings;
with Interfaces;
with System;
with System.Storage_Elements;

with Adi.Build_Profile;
with Adi.CSS_Calc;
with Adi.Value_Arenas;

package body Adi.Widget is

   use type Adi.Value_Arenas.Value_Arena;

   --  Arrays as long as a container's children, held on the heap.
   type Child_Array is array (Positive range <>) of Widget_Access;
   package Heap_Children is new Adi.Heap_Arrays (Widget_Access, Child_Array, null);
   package Heap_Flex_Infos is new Adi.Heap_Arrays
     (Flex_Child_Info, Flex_Child_Info_Array, (others => <>));
   package Heap_Flex_Lines is new Adi.Heap_Arrays
     (Flex_Line_Range, Flex_Line_Array, (others => <>));

   Wheel_Impulse_Px_S  : constant Pixel_Type := 820.0;
   Max_Scroll_Speed    : constant Pixel_Type := 2200.0;
   Velocity_Epsilon    : constant Pixel_Type := 10.0;
   Momentum_Friction   : constant Float := 7.0;
   Launch_Threshold    : constant Pixel_Type := 620.0;
   Drag_Velocity_Scale : constant Pixel_Type := 55.0;
   Scroll_Inertia_Enabled : Boolean := True;
   Debug_Layout_Overlay_Enabled : Boolean := False;

   --  Global layout epoch: incremented per Layout_Tree pass, used by
   --  containers to avoid laying out children that were already processed
   --  in the current pass.
   Current_Layout_Epoch : Natural := 0;

   Id_Counter : Natural := 0;

   function Allocate_Widget_Id return Natural is
   begin
      Id_Counter := Id_Counter + 1;
      return Id_Counter;
   end Allocate_Widget_Id;

   function Get_Id (W : Widget'Class) return Natural is (W.Widget_Id);

   ---------------------------------------------------------------------------
   --  Handle Store operations
   ---------------------------------------------------------------------------

   function Is_Valid (H : Widget_Handle) return Boolean is
   begin
      return Widget_Stores.Is_Valid (H.Id);
   end Is_Valid;

   function Hash (H : Widget_Handle) return Ada.Containers.Hash_Type is
   begin
      return Ada.Containers.Hash_Type (H.Id.Index)
        xor Ada.Containers.Hash_Type (H.Id.Gen) * 2_654_435_761;
   end Hash;

   function Get_Handle (W : Widget'Class) return Widget_Handle is
   begin
      --  A stale handle names something that was legitimately destroyed
      --  and degrades; Store_Index = 0 names a widget that was never
      --  registered, which is a construction bug with no valid handle
      --  to hand back.
      if W.Store_Index = 0 then
         raise Program_Error with
           "Get_Handle: widget not registered in store";
      end if;
      return (Id => (Index => Widget_Stores.Slot_Index (W.Store_Index),
                     Gen   => Widget_Stores.Generation (W.Store_Gen)));
   end Get_Handle;

   function Resolve_Handle (H : Widget_Handle) return Widget_Access is
   begin
      return Widget_Stores.Get (H.Id);
   end Resolve_Handle;

   function Borrow (H : Widget_Handle) return Widget_Ref is
      P : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if P = null then
         raise Constraint_Error with "Widget.Borrow: stale or null handle";
      end if;
      Widget_Stores.Pin (H.Id);
      return (Ada.Finalization.Limited_Controlled with
              Ptr => P, Id => H.Id);
   end Borrow;

   overriding procedure Finalize (R : in out Widget_Ref) is
      use type Widget_Stores.Object_Id;
   begin
      if R.Id /= Widget_Stores.Null_Id then
         Widget_Stores.Unpin (R.Id);
      end if;
   end Finalize;

   procedure Pin_Widget (W : Widget'Class; Id : out Widget_Stores.Object_Id) is
   begin
      Id := Widget_Stores.Null_Id;
      if W.Store_Index /= 0 then
         declare
            H : constant Widget_Handle := Get_Handle (W);
         begin
            if Widget_Stores.Get (H.Id) /= null then
               Widget_Stores.Pin (H.Id);
               Id := H.Id;
            end if;
         end;
      end if;
   end Pin_Widget;

   procedure Unpin_Widget (Id : Widget_Stores.Object_Id) is
      use type Widget_Stores.Object_Id;
   begin
      if Id /= Widget_Stores.Null_Id then
         Widget_Stores.Unpin (Id);
      end if;
   end Unpin_Widget;

   overriding procedure Initialize (P : in out Widget_Pin) is
   begin
      Pin_Widget (P.W.all, P.Id);
   end Initialize;

   overriding procedure Finalize (P : in out Widget_Pin) is
   begin
      Unpin_Widget (P.Id);
      P.Id := Widget_Stores.Null_Id;
   end Finalize;

   --  Whether W or a widget above it is being laid out, measured or
   --  drawn.
   function In_Walked_Tree (W : Widget'Class) return Boolean is
      P : access Widget'Class := W.Parent;
   begin
      if W.Walks > 0 then
         return True;
      end if;
      while P /= null loop
         if P.Walks > 0 then
            return True;
         end if;
         P := P.Parent;
      end loop;
      return False;
   end In_Walked_Tree;

   --  Whether W's window is laying out, measuring or drawing a tree.
   function In_Busy_Window (W : Widget'Class) return Boolean is
     (Window_Busy /= null and then W.Store_Index /= 0
      and then Window_Busy (Get_Handle (W)));

   procedure Refuse is
   begin
      raise Tree_Busy with
        "Adi.Widget: the tree is being laid out, measured or drawn; post"
        & " the change through Adi.Dispatch";
   end Refuse;

   function In_Destroyed_Tree (W : Widget'Class) return Boolean is
      P : access constant Widget'Class := W'Unchecked_Access;
   begin
      while P /= null loop
         if P.Destroying then
            return True;
         end if;
         P := P.Parent;
      end loop;
      return False;
   end In_Destroyed_Tree;

   --  W's children may not change: it is in a tree being walked, or
   --  being destroyed.
   procedure Refuse_If_Walked (W : Widget'Class) is
   begin
      if In_Destroyed_Tree (W) then
         raise Tree_Busy with
           "Adi.Widget: the widget is being destroyed";
      end if;
      if In_Walked_Tree (W) or else In_Busy_Window (W) then
         Refuse;
      end if;
   end Refuse_If_Walked;

   --  W may not leave its parent or go: as above, or a walk is rooted
   --  below it.
   procedure Refuse_If_Held (W : Widget'Class) is
   begin
      if W.Walks_Below > 0 then
         Refuse;
      end if;
      Refuse_If_Walked (W);
   end Refuse_If_Held;

   function Tree_Is_Busy (H : Widget_Handle) return Boolean is
      Obj : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Obj /= null
        and then (In_Destroyed_Tree (Obj.all) or else Obj.Walks_Below > 0
                  or else In_Walked_Tree (Obj.all)
                  or else In_Busy_Window (Obj.all));
   end Tree_Is_Busy;

   Library_Finalizing : Boolean := False;

   function In_Library_Finalization return Boolean is (Library_Finalizing);

   procedure Destroy_Subtree (W : not null Widget_Access);

   procedure Notify_Destroy (H : Widget_Handle) is
   begin
      for Notice of Destroy_Notices loop
         Notice (H);
      end loop;
   end Notify_Destroy;

   procedure Destroy (H : in out Widget_Handle) is
      Obj : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      --  One being destroyed goes with the destroy under way.
      if Obj = null or else In_Destroyed_Tree (Obj.all) then
         H.Id := Widget_Stores.Null_Id;
         return;
      end if;
      Refuse_If_Held (Obj.all);

      --  Tell the layers above before detaching from the parent: the
      --  window finds the host by subtree membership, so the widget has
      --  to still be in the tree.  H still resolves here.  Not during
      --  library finalization: a subscriber reached then may itself be
      --  gone, which is why the subtree walk below is guarded too.
      if not In_Library_Finalization then
         --  The notice may reach application code (a focus leaving the
         --  widget) that destroys it: pinned meanwhile, and done then.
         declare
            Pin : Widget_Pin (Obj);
            pragma Unreferenced (Pin);
         begin
            Notify_Destroy (H);
         end;
         if not Widget_Stores.Is_Valid (H.Id) then
            H.Id := Widget_Stores.Null_Id;
            return;
         end if;
      end if;

      if Obj.Parent /= null then
         Remove_Child (Obj.Parent.all, Obj);
      end if;

      begin
         Destroy_Subtree (Obj);
      exception
         when others =>
            --  H kept while the widget is still there to destroy again.
            if not Widget_Stores.Is_Valid (H.Id) then
               H.Id := Widget_Stores.Null_Id;
            end if;
            raise;
      end;
      H.Id := Widget_Stores.Null_Id;
   end Destroy;

   procedure Begin_Library_Finalization is
   begin
      Library_Finalizing := True;
   end Begin_Library_Finalization;

   procedure End_Library_Finalization is
   begin
      Library_Finalizing := False;
   end End_Library_Finalization;

   --  Bottom-up, the children of a widget first to last, without
   --  recursing: the way back up is the parent links, which a widget
   --  keeps until it is torn down. A widget is marked as being destroyed
   --  (Destroying) when the walk reaches it; one below it, not reached
   --  yet, is one by its ancestor (In_Destroyed_Tree), so what
   --  On_Destroy and the notices reach can neither change the children
   --  walked here nor destroy one of them twice. A child leaves its
   --  parent's list once it is torn down, so the tree stays whole until
   --  then. An exception from a callback does not stop the teardown: the
   --  first is raised again at its end, the others logged. Storage_Error
   --  stops it: the widgets from the one reached up to W are unmarked
   --  again, whole but for the children already gone, and can be
   --  destroyed again.
   procedure Destroy_Subtree (W : not null Widget_Access) is
      Finalizing : constant Boolean := In_Library_Finalization;
      Failure    : Ada.Exceptions.Exception_Occurrence;
      Failures   : Natural := 0;
      N          : Widget_Access := W;
      --  The parent N is detached from while it is torn down.
      Up         : Widget_Access := null;

      procedure Keep (E : Ada.Exceptions.Exception_Occurrence) is
      begin
         Failures := Failures + 1;
         if Failures = 1 then
            Ada.Exceptions.Save_Occurrence (Failure, E);
         else
            Adi.Log.Warning
              ("Adi.Widget.Destroy: exception" & Failures'Image
               & " during a teardown, dropped: "
               & Ada.Exceptions.Exception_Information (E));
         end if;
      end Keep;

   begin
      W.Destroying := not Finalizing;
      loop
         if not N.Children.Is_Empty then
            declare
               Child : constant Widget_Access := N.Children.First_Element;
            begin
               if Child = null or else Child.Store_Index = 0 then
                  --  Never in the store: dropped, not destroyed.
                  if Child /= null then
                     Child.Parent := null;
                  end if;
                  N.Children_Gen := N.Children_Gen + 1;
                  N.Children.Delete_First;
               else
                  Child.Destroying := not Finalizing;
                  if not Finalizing then
                     --  Told as detached, as the widget it is under
                     --  was: no window looks for it up the tree.
                     Child.Parent := null;
                     begin
                        Notify_Destroy (Get_Handle (Child.all));
                     exception
                        when Storage_Error =>
                           Child.Parent := N;
                           Child.Destroying := False;
                           raise;
                        when E : others =>
                           Keep (E);
                     end;
                     Child.Parent := N;
                  end if;
                  N := Child;
               end if;
            end;
         else
            --  N's own teardown, its children gone, detached first so
            --  that nothing it does walks up the tree (Up keeps the way
            --  back). Under library finalization the tagged-type vtables
            --  may be gone: nothing dispatches and nothing is freed.
            if N /= W then
               Up := N.Parent.all'Unchecked_Access;
               N.Parent := null;
            end if;
            if not Finalizing then
               begin
                  On_Destroy (N.all);
               exception
                  when Storage_Error =>
                     raise;
                  when E : others =>
                     Keep (E);
               end;
               Clear_Items (N.all);

               --  A transition still running holds a slot out of a
               --  fixed pool.
               for P in Part_Kind loop
                  Cancel (N.Transitions (P));
               end loop;
               N.Has_Any_Animation := False;
            end if;
            declare
               Done : constant Widget_Access := N;
            begin
               if Done /= W then
                  N := Up;
                  Up := null;
                  N.Children_Gen := N.Children_Gen + 1;
                  N.Children.Delete_First;
               end if;
               if not Finalizing and then Done.Store_Index > 0 then
                  Widget_Stores.Request_Destroy
                    ((Index => Widget_Stores.Slot_Index (Done.Store_Index),
                      Gen   => Widget_Stores.Generation (Done.Store_Gen)));
               end if;
               exit when Done = W;
            end;
         end if;
      end loop;

      if Failures > 0 then
         Ada.Exceptions.Reraise_Occurrence (Failure);
      end if;
   exception
      when Storage_Error =>
         if Up /= null then
            N.Parent := Up;
         end if;
         loop
            N.Destroying := False;
            exit when N = W or else N.Parent = null;
            N := N.Parent.all'Unchecked_Access;
         end loop;
         raise;
   end Destroy_Subtree;

   ---------------------------------------------------------------------------
   --  Construction levels
   ---------------------------------------------------------------------------

   type Setup_Procedure is access procedure (W : in out Widget'Class);

   type Level_Entry is record
      Tag   : Ada.Tags.Tag;
      Setup : Setup_Procedure;
   end record;

   package Level_Vectors is new Ada.Containers.Vectors (Positive, Level_Entry);

   --  One entry per library widget type with a setup of its own; a few
   --  dozen, so a scan is all a lookup needs.
   Levels : Level_Vectors.Vector;

   function Find_Level (Tag : Ada.Tags.Tag) return Setup_Procedure is
      use type Ada.Tags.Tag;
   begin
      for E of Levels loop
         if E.Tag = Tag then
            return E.Setup;
         end if;
      end loop;
      return null;
   end Find_Level;

   procedure Remove_Level (Tag : Ada.Tags.Tag) is
      use type Ada.Tags.Tag;
   begin
      for I in reverse 1 .. Natural (Levels.Length) loop
         if Levels (I).Tag = Tag then
            Levels.Delete (I);
         end if;
      end loop;
   end Remove_Level;

   package body Setup_Level is

      procedure Call (W : in out Widget'Class) is
      begin
         Setup (Level (W));
      end Call;

      --  Registers the level for as long as the instance exists, so an
      --  instance inside a subprogram leaves no entry behind.
      type Registration is
        new Ada.Finalization.Limited_Controlled with null record;
      overriding procedure Initialize (R : in out Registration);
      overriding procedure Finalize (R : in out Registration);

      overriding procedure Initialize (R : in out Registration) is
         pragma Unreferenced (R);
      begin
         Remove_Level (Level'Tag);
         Levels.Append
           (Level_Entry'(Tag => Level'Tag, Setup => Call'Unrestricted_Access));
      end Initialize;

      overriding procedure Finalize (R : in out Registration) is
         pragma Unreferenced (R);
      begin
         Remove_Level (Level'Tag);
      end Finalize;

      The_Registration : Registration;
      pragma Unreferenced (The_Registration);

   end Setup_Level;

   --  Widget's own level, then each registered one down to W's type
   procedure Run_Levels (W : in out Widget'Class) is
      use type Ada.Tags.Tag;

      procedure Run (T : Ada.Tags.Tag) is
         Setup : Setup_Procedure;
      begin
         if T = Widget'Tag or else T = Ada.Tags.No_Tag then
            W.Flags := Default_Flags;
            return;
         end if;
         Run (Ada.Tags.Parent_Tag (T));
         Setup := Find_Level (T);
         if Setup /= null then
            Setup (W);
         end if;
      end Run;
   begin
      Run (W'Tag);
   end Run_Levels;

   procedure Free_Widget is
     new Ada.Unchecked_Deallocation (Widget'Class, Widget_Access);

   procedure Register_Widget
     (Obj : not null Widget_Access;
      Id  : out Widget_Stores.Object_Id)
   is
   begin
      --  Until the store holds it the allocation is the caller's alone
      begin
         Id := Widget_Stores.Register (Obj);
      exception
         when others =>
            declare
               P : Widget_Access := Obj;
            begin
               Free_Widget (P);
            end;
            raise;
      end;
      Obj.Store_Index := Natural (Id.Index);
      Obj.Store_Gen   := Natural (Id.Gen);

      --  Pinned, so an On_Created that destroys its widget defers the
      --  free until construction has unwound
      Widget_Stores.Pin (Id);
      begin
         Run_Levels (Obj.all);
         On_Created (Obj.all);
      exception
         when others =>
            --  The construction failure is what propagates; one raised
            --  while tearing the widget down is only logged
            declare
               H : Widget_Handle := (Id => Id);
            begin
               Destroy (H);
            exception
               when E : others =>
                  Adi.Log.Error
                    ("Register_Widget: destroying a widget whose"
                     & " construction failed raised "
                     & Ada.Exceptions.Exception_Information (E));
            end;
            Widget_Stores.Unpin (Id);
            raise;
      end;
      Widget_Stores.Unpin (Id);
   end Register_Widget;

   procedure Register_Widget (Obj : not null Widget_Access) is
      Ignore : Widget_Stores.Object_Id;
   begin
      Register_Widget (Obj, Ignore);
   end Register_Widget;

   procedure Pump_Widget_Store is
   begin
      Widget_Stores.Pump;
   end Pump_Widget_Store;

   ---------------------------------------------------------------------------
   --  Each wrapper borrows the widget for the length of the call, so an Op
   --  that destroys that widget retires the slot once the call has unwound.
   ---------------------------------------------------------------------------

   generic
      with procedure Op (W : in out Widget'Class);
   procedure Wrap_CW_Proc (H : Widget_Handle);
   procedure Wrap_CW_Proc (H : Widget_Handle) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            Op (Pin.Ptr.all);
         end;
      end if;
   end Wrap_CW_Proc;

   generic
      with procedure Op (W : in out Widget) is abstract;
   procedure Wrap_Prim_Proc (H : Widget_Handle);
   procedure Wrap_Prim_Proc (H : Widget_Handle) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            Op (Pin.Ptr.all);
         end;
      end if;
   end Wrap_Prim_Proc;

   --  W counted as the root of a layout, measuring or render walk while
   --  the object lives, when On: the tree at and below W may not change,
   --  nor W leave its parent or an ancestor go (Tree_Busy).
   type Walk_Mark (W : not null access Widget'Class; On : Boolean) is
     new Ada.Finalization.Limited_Controlled with null record;
   overriding procedure Initialize (M : in out Walk_Mark);
   overriding procedure Finalize (M : in out Walk_Mark);

   --  Whether W has children for a walk to hold still.
   function Walks_Children (W : Widget'Class) return Boolean is
     (not W.Children.Is_Empty);

   --  The walk counted on its root and, as one below them, on each of
   --  the root's ancestors; the chain cannot change while it is counted.
   overriding procedure Initialize (M : in out Walk_Mark) is
      P : access Widget'Class := M.W.Parent;
   begin
      if M.On then
         M.W.Walks := M.W.Walks + 1;
         while P /= null loop
            P.Walks_Below := P.Walks_Below + 1;
            P := P.Parent;
         end loop;
      end if;
   end Initialize;

   overriding procedure Finalize (M : in out Walk_Mark) is
      P : access Widget'Class := M.W.Parent;
   begin
      if M.On then
         M.W.Walks := M.W.Walks - 1;
         while P /= null loop
            if P.Walks_Below > 0 then
               P.Walks_Below := P.Walks_Below - 1;
            end if;
            P := P.Parent;
         end loop;
      end if;
   end Finalize;

   generic
      type R is private;
      Default : R;
      with function Op (W : Widget'Class) return R;
   function Wrap_CW_Func (H : Widget_Handle) return R;
   function Wrap_CW_Func (H : Widget_Handle) return R is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            return Op (Pin.Ptr.all);
         end;
      end if;
      return Default;
   end Wrap_CW_Func;

   generic
      type R is private;
      Default : R;
      with function Op (W : Widget) return R is abstract;
   function Wrap_Prim_Func (H : Widget_Handle) return R;
   function Wrap_Prim_Func (H : Widget_Handle) return R is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            return Op (Pin.Ptr.all);
         end;
      end if;
      return Default;
   end Wrap_Prim_Func;

   --  A measure through a handle: the widget pinned, as Wrap_CW_Func
   --  pins it, and, when it has children, a walk rooted at it, so a
   --  callback below may not change the tree (Tree_Busy). The one mark
   --  covers every loop the measure makes below.
   generic
      with function Op (W : Widget'Class) return Size_2D;
   function Wrap_Measure (H : Widget_Handle) return Size_2D;
   function Wrap_Measure (H : Widget_Handle) return Size_2D is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr = null then
         return (0.0, 0.0);
      end if;
      declare
         Pin     : constant Widget_Ref := Borrow (H);
         Walking : Walk_Mark (Ptr, Walks_Children (Ptr.all));
         pragma Unreferenced (Walking);
      begin
         return Op (Pin.Ptr.all);
      end;
   end Wrap_Measure;

   generic
      with function Op
        (W : Widget'Class; Assigned_Width : Pixel_Type) return Size_2D;
   function Wrap_Measure_At
     (H : Widget_Handle; Assigned_Width : Pixel_Type) return Size_2D;
   function Wrap_Measure_At
     (H : Widget_Handle; Assigned_Width : Pixel_Type) return Size_2D
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr = null then
         return (0.0, 0.0);
      end if;
      declare
         Pin     : constant Widget_Ref := Borrow (H);
         Walking : Walk_Mark (Ptr, Walks_Children (Ptr.all));
         pragma Unreferenced (Walking);
      begin
         return Op (Pin.Ptr.all, Assigned_Width);
      end;
   end Wrap_Measure_At;

   --  Per-frame perf counters for debug stats overlay.
   --  Reset by the Window before each frame, read after rendering.
   Perf_Style_Resolves  : Natural := 0;
   Perf_Style_Hits      : Natural := 0;
   Perf_Style_Memo_Hits : Natural := 0;
   Perf_Style_Computes  : Natural := 0;
   Perf_Layout_Calls    : Natural := 0;
   Perf_Layout_Skips    : Natural := 0;
   Perf_Pref_Calls      : Natural := 0;
   Perf_Pref_Hits       : Natural := 0;
   Perf_Tick_Visits     : Natural := 0;
   Perf_Sel_Memo_Hits   : Natural := 0;
   Perf_Sel_Memo_Misses : Natural := 0;

   --  Saturating increment for perf counters: caps at Natural'Last
   --  instead of raising CONSTRAINT_ERROR on long-idle frames.
   procedure Inc_Sat (Counter : in out Natural) with Inline;
   procedure Inc_Sat (Counter : in out Natural) is
   begin
      if Counter < Natural'Last then
         Counter := Counter + 1;
      end if;
   end Inc_Sat;

   use type Packed_State_Bits;

   function Pack_States (S : Widget_States) return Packed_State_Bits;

   type Resolved_Cache_Key is record
      Part_Handle        : Widget_Style := Empty_Widget_Style;
      Main_Handle        : Widget_Style := Empty_Widget_Style;
      Widget_States      : Packed_State_Bits := 0;
      Part_States        : Packed_State_Bits := 0;
      Main_Part_States   : Packed_State_Bits := 0;
      Assigned           : Adi.Widget_Properties.Property_Assignment :=
        Adi.Widget_Properties.Empty_Assignment;
      --  Resolving turns a font family named in CSS into a handle, so
      --  two resolutions of the same rules differ when the name maps
      --  somewhere else. Nothing above can see that.
      Font_Gen           : Adi.Font.Font_Generation := 0;
      --  The direction a widget takes from its parent where its own
      --  rules name none.
      Inherited_Dir      : Direction_Value := Dir_LTR;
   end record;

   function Hash_Resolved_Cache_Key
     (K : Resolved_Cache_Key) return Hash_Type;

   package Resolved_Cache_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type        => Resolved_Cache_Key,
      Element_Type    => Resolved_Handle,
      Hash            => Hash_Resolved_Cache_Key,
      Equivalent_Keys => "=");

   Global_Resolved_Cache : Resolved_Cache_Maps.Map;

   --  The store generation the memo's handles name. A store that has
   --  cleared leaves every one of them pointing nowhere, so the memo
   --  goes with it.
   Memo_Store_Gen : Natural := 0;

   function Pack_States (S : Widget_States) return Packed_State_Bits is
      Result : Packed_State_Bits := 0;
   begin
      for State in Widget_State loop
         if S (State) then
            Result := Result
              or Interfaces.Shift_Left
                (Packed_State_Bits (1), Widget_State'Pos (State));
         end if;
      end loop;
      return Result;
   end Pack_States;

   function Resolved_Cache_Hash
     (Part_Handle, Main_Handle : Natural;
      Widget_State_Bits, Part_State_Bits,
      Main_Part_State_Bits     : Packed_State_Bits;
      Font_Gen                 : Adi.Font.Font_Generation;
      Assigned                 : Adi.Widget_Properties.Property_Assignment)
      return Hash_Type
   is
      --  Modular throughout: in Natural the multiply overflows past a
      --  handle of 53,020, and a shift inside Packed_State_Bits sheds
      --  the bits it moves past the sixteenth.
      function Wide (B : Packed_State_Bits) return Interfaces.Unsigned_32
        is (Interfaces.Unsigned_32 (B));

      H : Hash_Type :=
        Hash_Type (Part_Handle) * 16#9E37# + Hash_Type (Main_Handle);
   begin
      H := H xor Hash_Type (Widget_State_Bits);
      H := H xor Hash_Type (Interfaces.Shift_Left (Wide (Part_State_Bits), 4));
      H := H xor
        Hash_Type (Interfaces.Shift_Left (Wide (Main_Part_State_Bits), 8));
      H := H xor Hash_Type (Font_Gen);
      H := H xor
        Hash_Type (Interfaces.Shift_Left
                     (Interfaces.Unsigned_32
                        (Adi.Widget_Properties.Hash (Assigned)), 12));
      return H;
   end Resolved_Cache_Hash;

   function Hash_Resolved_Cache_Key
     (K : Resolved_Cache_Key) return Hash_Type is
     (Resolved_Cache_Hash
        (Index (K.Part_Handle), Index (K.Main_Handle),
         K.Widget_States, K.Part_States,
         K.Main_Part_States, K.Font_Gen, K.Assigned));

   --  A bar's sizes along its own axes: its thickness across the track,
   --  its insets at the track's two ends and at its outer edge (margin
   --  and padding), and the knob's thickness and least length. A size the
   --  sheet leaves unsaid keeps its default here.
   type Bar_Metrics is record
      Thickness      : Pixel_Type := 10.0;
      Inset_Start    : Pixel_Type := 0.0;
      Inset_End      : Pixel_Type := 0.0;
      Inset_Outer    : Pixel_Type := 0.0;
      Knob_Thickness : Pixel_Type := 10.0;
      Min_Knob       : Pixel_Type := 24.0;
   end record;

   function Point_In_Rect (R : Rectangle; X, Y : Pixel_Type) return Boolean;
   function Normalize_Visibility (V : Visibility_Value) return Visibility_Value;
   function Main_Visibility_Explicit (W : Widget'Class) return Boolean;
   function Resolve_Effective_Visibility
     (W : Widget'Class;
      Parent_Effective : Visibility_Value) return Visibility_Value;
   function Item_Is_Rendered (Style : Resolved_Style) return Boolean;

   ---------------------------------------------------------------------------
   --  Renderer clip save / restore
   --  Was_Enabled: SDL reports an active clip. Saved: it was read into Prev.
   --  Replace the clip only when nothing is lost (not Was_Enabled) or it can
   --  be put back (Saved). Content is drawn either way.
   ---------------------------------------------------------------------------

   --  Which clip call failed, and which rendering path it served. Both
   --  are reported: only the first failure is logged, so "SAVE" alone
   --  would not say where it happened.
   type Clip_Op is (Save, Narrow, Restore);
   type Clip_Site is
     (Text_Item, Image_Item, Item_List, Widget_Tree);

   procedure Save_Clip
     (Renderer    : SDL_Renderer_Ptr;
      Prev        : access Adi.SDL.SDL_Rect;
      Was_Enabled : out Boolean;
      Saved       : out Boolean;
      Site        : Clip_Site);

   function Can_Replace_Clip (Was_Enabled, Saved : Boolean) return Boolean is
     (not Was_Enabled or else Saved);

   --  Narrow the clip to Rect. Returns whether SDL accepted it, so the
   --  caller's idea of the renderer state stays truthful; the caller
   --  decides whether to draw anyway.
   function Set_Clip
     (Renderer : SDL_Renderer_Ptr;
      Rect     : access Adi.SDL.SDL_Rect;
      Site     : Clip_Site) return Boolean;

   --  For callers that draw whether or not the clip took. They cannot
   --  act on the result: skipping the content would hide the fault
   --  rather than fix it, so they let it render and overflow visibly.
   procedure Set_Clip
     (Renderer : SDL_Renderer_Ptr;
      Rect     : access Adi.SDL.SDL_Rect;
      Site     : Clip_Site);

   procedure Restore_Clip
     (Renderer : SDL_Renderer_Ptr;
      Prev     : access Adi.SDL.SDL_Rect;
      Saved    : Boolean;
      Site     : Clip_Site);

   --  Report the first renderer clip failure. A broken renderer fails
   --  every frame, so only the first is logged. Called by the three
   --  operations above, never by their callers.
   procedure Report_Clip_Failure (Op : Clip_Op; Site : Clip_Site);

   procedure Save_Clip
     (Renderer    : SDL_Renderer_Ptr;
      Prev        : access Adi.SDL.SDL_Rect;
      Was_Enabled : out Boolean;
      Saved       : out Boolean;
      Site        : Clip_Site) is
   begin
      Prev.all := (0, 0, 0, 0);
      Was_Enabled := Boolean (SDL_RenderClipEnabled (Renderer));
      Saved :=
        Was_Enabled and then Boolean (SDL_GetRenderClipRect (Renderer, Prev));
      if Was_Enabled and then not Saved then
         Report_Clip_Failure (Save, Site);
      end if;
   end Save_Clip;

   function Set_Clip
     (Renderer : SDL_Renderer_Ptr;
      Rect     : access Adi.SDL.SDL_Rect;
      Site     : Clip_Site) return Boolean
   is
      Ok : constant Boolean :=
        Boolean (SDL_SetRenderClipRect (Renderer, Rect));
   begin
      if not Ok then
         Report_Clip_Failure (Narrow, Site);
      end if;
      return Ok;
   end Set_Clip;

   procedure Set_Clip
     (Renderer : SDL_Renderer_Ptr;
      Rect     : access Adi.SDL.SDL_Rect;
      Site     : Clip_Site)
   is
      Unused : constant Boolean := Set_Clip (Renderer, Rect, Site);
   begin
      null;
   end Set_Clip;

   procedure Restore_Clip
     (Renderer : SDL_Renderer_Ptr;
      Prev     : access Adi.SDL.SDL_Rect;
      Saved    : Boolean;
      Site     : Clip_Site)
   is
      Ok : Adi.SDL.C_bool;
   begin
      if Saved then
         Ok := SDL_SetRenderClipRect (Renderer, Prev);
      else
         Ok := SDL_SetRenderClipRect (Renderer, null);
      end if;
      if not Boolean (Ok) then
         Report_Clip_Failure (Restore, Site);
      end if;
   end Restore_Clip;

   Clip_Failure_Reported : Boolean := False;

   procedure Report_Clip_Failure (Op : Clip_Op; Site : Clip_Site) is
   begin
      if Clip_Failure_Reported then
         return;
      end if;
      Clip_Failure_Reported := True;
      Adi.Log.Error
        ("Adi.Widget: renderer clip " & Clip_Op'Image (Op)
         & " failed in " & Clip_Site'Image (Site) & ": "
         & Interfaces.C.Strings.Value (Adi.SDL.SDL_GetError)
         & ". Affected content is drawn without its clip and may "
         & "overflow its widget. Later clip failures are not reported.");
   end Report_Clip_Failure;

   ---------------------------------------------------------------------------
   --  Generate_Shadow_Texture
   ---------------------------------------------------------------------------

   function Generate_Shadow_Texture
      (Renderer : SDL_Renderer_Ptr;
       Blur     : Natural;
       Radius   : Natural) return SDL_Texture_Ptr
   is
      Geom     : constant Adi.Shadow.Geometry :=
         Adi.Shadow.Geometry_For (Blur, Radius);
      Tex_Size : constant Natural := Geom.Tex_Size;
      Mask     : constant Adi.Shadow.Coverage :=
         Adi.Shadow.Build_Mask (Blur, Radius);

      Surface : SDL_Surface_Ptr;
      Texture : SDL_Texture_Ptr;
      Unused : Adi.SDL.C_bool;

      --  Pack pixel from RGBA components (RGBA32 = ABGR8888 on little-endian:
      --  bytes in memory are R, G, B, A)
      function Pack_Pixel (R, G, B, A : Uint8) return Uint32 is
      begin
         return Uint32 (R)
            or (Uint32 (G) * 256)
            or (Uint32 (B) * 65536)
            or (Uint32 (A) * 16777216);
      end Pack_Pixel;

   begin
      Surface := SDL_CreateSurface
         (int (Tex_Size), int (Tex_Size), SDL_PIXELFORMAT_RGBA32);
      if Surface = null then
         return null;
      end if;

      declare
         Pitch : constant Natural := Natural (Surface.pitch) / 4;

         subtype Pixel_Index is Natural range 0 .. Pitch * Tex_Size - 1;
         type Pixel_Buffer is array (Pixel_Index) of aliased Uint32
            with Convention => C;
         type Pixel_Buffer_Ptr is access all Pixel_Buffer;

         function To_Pixels is new Ada.Unchecked_Conversion
            (System.Address, Pixel_Buffer_Ptr);

         Pixels : constant Pixel_Buffer_Ptr := To_Pixels (Surface.pixels);

      begin
         --  Mask coverage straight into the surface's alpha.
         for Y in 0 .. Tex_Size - 1 loop
            for X in 0 .. Tex_Size - 1 loop
               declare
                  Alpha_F : constant Float :=
                     Float'Min (1.0, Float'Max (0.0, Mask (Y * Tex_Size + X)));
               begin
                  Pixels (Y * Pitch + X) :=
                     Pack_Pixel (255, 255, 255, Uint8 (Alpha_F * 255.0));
               end;
            end loop;
         end loop;
      end;

      Texture := SDL_CreateTextureFromSurface (Renderer, Surface);
      SDL_DestroySurface (Surface);

      if Texture = null then
         return null;
      end if;

      Unused := SDL_SetTextureBlendMode (Texture, SDL_BLENDMODE_BLEND);
      Unused := SDL_SetTextureScaleMode (Texture, SDL_SCALEMODE_LINEAR);

      return Texture;
   end Generate_Shadow_Texture;

   ---------------------------------------------------------------------------
   --  Render_Box_Shadow
   ---------------------------------------------------------------------------

   --  How many pixels inside its border edge a box hides what is beneath,
   --  Float'Last for one that is opaque throughout
   function Hidden_Depth (Style : Resolved_Style) return Float;

   --  The nine-grid of a square texture stretched over Dst, its corners
   --  Border_X by Border_Y texels drawn Scale times as large, outside the
   --  rounded box Hole only, as one mesh. Straight sides are cut where
   --  Hole's own fill starts. Corners go row by row and fade over a pixel
   --  of the arc, or beneath the Hidden pixels inside it.
   procedure Render_Nine_Grid_Outside
     (Renderer           : SDL_Renderer_Ptr;
      Texture            : SDL_Texture_Ptr;
      Tex_Size           : Float;
      Border_X, Border_Y : Float;
      Scale              : Float;
      Dst                : SDL_FRect;
      Hole               : SDL_FRect;
      Radii              : Corner_Pixels;
      Hidden             : Float;
      Color              : SDL_FColor);

   --  The outer shadow of a box, seen only outside its border edge (CSS
   --  Backgrounds 3, 7.1).
   procedure Render_Box_Shadow
      (Ctx   : in out Render_Context;
       Geom  : Rectangle;
       Style : Resolved_Style)
   is
      Renderer : constant SDL_Renderer_Ptr := Get_Renderer (Ctx);
      Shadow   : Box_Shadow_Value renames Style.Box_Shadow;

      --  Resolved once, shared with whatever decides this is worth
      --  drawing at all.
      Sh : constant Shadow_Geometry := Resolve_Shadow_Geometry (Style, Geom);

      --  Get corner radius from style — Resolve_Border_Radius_Px honours
      --  px ↔ dp mapping and DIP scaling per Length_To_Px (the plain
      --  Get_Border_Radius_Px in Adi.CSS_Styles bypasses both).
      Radius_Vals : constant Corner_Pixels :=
         Resolve_Border_Radius_Px (Style.Border_Radius,
                                    Container_Width  => Geom.Width,
                                    Container_Height => Geom.Height);
      Max_Rad : constant Float :=
         Float'Max
            (Float'Max (Radius_Vals.Top_Left, Radius_Vals.Top_Right),
             Float'Max (Radius_Vals.Bottom_Right, Radius_Vals.Bottom_Left));
      Max_Geom_Rad : constant Float :=
         (if Has_Visible_Area (Geom) then
             Float'Max (0.0,
                Float'Min (Float (Geom.Width), Float (Geom.Height)) / 2.0)
          else
             0.0);
      --  Clamped to the box before converting, as the panel's radii are:
      --  a radius may be as large as a float (Tailwind's rounded-full is
      --  3.40282e38px) or infinite once scaled, and NaN reads as none.
      Full_Rad : constant Natural :=
         Natural'Max (0, Device_Round (Float'Min (Max_Rad, Max_Geom_Rad)));

      --  Past Adi.Shadow's caps the texture is built for the blur and
      --  radius divided by this, and its corners drawn this much larger:
      --  the shadow keeps its shape, at a coarser resolution.
      Grid_Scale : constant Float :=
        Float'Max
          (1.0,
           Float'Max (Float (Sh.Blur) / Float (Adi.Shadow.Max_Blur),
                      Float (Full_Rad) / Float (Adi.Shadow.Max_Radius)));
      Blur_Px : constant Natural :=
        Natural'Min (Adi.Shadow.Max_Blur,
                     Natural'Max (0, Device_Round (Float (Sh.Blur) / Grid_Scale)));
      Effective_Rad : constant Natural :=
        Natural'Min (Adi.Shadow.Max_Radius,
                     Natural'Max (0, Device_Round (Float (Full_Rad) / Grid_Scale)));

      SR, SG, SB, SA : Uint8;

      --  The same geometry the texture was generated with, so slicing and
      --  generation cannot drift apart.
      Shadow_Geom : constant Adi.Shadow.Geometry :=
        Adi.Shadow.Geometry_For (Blur_Px, Effective_Rad);
      Border_X    : Float;
      Border_Y    : Float;

      --  Blur and radius are the whole of a shadow's shape: the colour is
      --  modulated at draw time, so one texture serves every tint.
      Key : constant Adi.Texture_Cache.Texture_Key :=
        (Kind     => Adi.Texture_Cache.Shadow_Texture,
         Extent_A => Blur_Px,
         Extent_B => Effective_Rad,
         others   => <>);

      --  RGBA32, one texture, no padding beyond the surface pitch.
      use type Adi.Texture_Cache.Byte_Count;
      use type Adi.Clock.Time;

      Charge : constant Adi.Texture_Cache.Texture_Charge :=
        Adi.Texture_Cache.Texture_Charge
          (Adi.Texture_Cache.Byte_Count (Shadow_Geom.Tex_Size)
           * Adi.Texture_Cache.Byte_Count (Shadow_Geom.Tex_Size)
           * 4);

      Handle : Adi.Texture_Cache.Texture_Handle;

      --  Set when the cache declines the texture; the caller then owns it and
      --  destroys it after this draw.
      Unowned : SDL_Texture_Ptr := null;

      Dst : aliased SDL_FRect;

      procedure Draw (Texture : SDL_Texture_Ptr) is
         Hidden : constant Float := Hidden_Depth (Style);
         --  Beneath an opaque box the hole need not follow the corners: a
         --  square one inside them is cheaper
         Whole  : constant Boolean := Hidden = Float'Last;
         Inner  : constant Float :=
           (if Whole then 2.0 + 0.3 * Float (Full_Rad) else 0.0);
      begin
         Render_Nine_Grid_Outside
           (Renderer, Texture,
            Tex_Size => Float (Shadow_Geom.Tex_Size),
            Border_X => Border_X,
            Border_Y => Border_Y,
            Scale    => Grid_Scale,
            Dst      => Dst,
            Hole     =>
              (Float (Geom.X) + Inner, Float (Geom.Y) + Inner,
               Float'Max (0.0, Float (Geom.Width) - 2.0 * Inner),
               Float'Max (0.0, Float (Geom.Height) - 2.0 * Inner)),
            Radii    => (if Whole then Zero_Corners else Radius_Vals),
            Hidden   => Hidden,
            Color    => (r => Float (SR) / 255.0, g => Float (SG) / 255.0,
                         b => Float (SB) / 255.0, a => Float (SA) / 255.0));
      end Draw;

   begin
      CSS_Color_To_SDL (Shadow.Color, SR, SG, SB, SA);

      if SA = 0 then
         return;
      end if;

      Dst.x := Float (Sh.Dst.X);
      Dst.y := Float (Sh.Dst.Y);
      Dst.w := Float (Sh.Dst.Width);
      Dst.h := Float (Sh.Dst.Height);

      if Dst.w <= 0.0 or else Dst.h <= 0.0 then
         return;
      end if;

      --  Slice where the blur has developed, but never so wide that the
      --  two sides meet: SDL would draw the shared line from both quads
      --  and blend it twice, leaving a dark seam across the shadow.
      Border_X := Adi.Shadow.Slice_Border (Shadow_Geom, Dst.w / Grid_Scale);
      Border_Y := Adi.Shadow.Slice_Border (Shadow_Geom, Dst.h / Grid_Scale);

      Handle := Find_Texture (Ctx, Key);

      if not Is_Valid_Texture (Ctx, Handle) then
         declare
            --  What the cache ranks this entry by. The whole path counts:
            --  the mask, the surface, the upload and the mode calls all
            --  have to be repeated if this is evicted.
            Started : constant Adi.Clock.Time := Adi.Clock.Now;
            Built   : constant SDL_Texture_Ptr :=
              Generate_Shadow_Texture (Renderer, Blur_Px, Effective_Rad);
            Took    : constant Adi.Clock.Time_Span := Adi.Clock.Now - Started;
         begin
            if Built = null then
               return;
            end if;

            Handle := Store_Texture
              (Ctx, Key, Built,
               Width      => Shadow_Geom.Tex_Size,
               Height     => Shadow_Geom.Tex_Size,
               Bytes      => Charge,
               Build_Time => Took);

            --  Refused: the cache took no ownership, so this frame draws
            --  with it and then releases it.
            if not Is_Valid_Texture (Ctx, Handle) then
               Unowned := Built;
            end if;
         end;
      end if;

      if Unowned /= null then
         Draw (Unowned);
         SDL_DestroyTexture (Unowned);
         return;
      end if;

      --  The borrow lasts the whole draw: an eviction between the
      --  modulation and the 9-grid would otherwise free the texture
      --  between setting its colour and using it.
      declare
         Ref : constant Adi.Texture_Cache.Texture_Ref :=
           Borrow_Texture (Ctx, Handle);
      begin
         if Ref.Texture /= null then
            Draw (Ref.Texture);
         end if;
      end;
   end Render_Box_Shadow;

   ---------------------------------------------------------------------------
   --  Widget State Management
   ---------------------------------------------------------------------------

   --  A bar across the sheet says nothing of takes the bar down's style,
   --  so a sheet written for one bar styles both.
   function Effective_Part_Handle
     (W : Widget'Class;
      P : Part_Kind) return Widget_Style
   is
   begin
      if P in Scroll_X_Part | Knob_X_Part
        and then W.Part_Styles (P).Style = Empty_Widget_Style
      then
         return Effective_Part_Handle
           (W, (if P = Scroll_X_Part then Scroll_Part else Knob_Part));
      end if;
      if W.Part_Styles (P).Style = Empty_Widget_Style
        and then P /= Any_Part
        and then W.Part_Styles (Any_Part).Style /= Empty_Widget_Style
      then
         return W.Part_Styles (Any_Part).Style;
      end if;
      return W.Part_Styles (P).Style;
   end Effective_Part_Handle;

   --  What a part inherits from a right-to-left parent widget.
   RTL_Direction : constant Rule_Slots :=
     Slots_Of (Style_Rules'(Direction => Set (Dir_RTL), others => <>));

   --  The resolved style a part takes in the states given, through the
   --  global memo. The states are parameters rather than read from W, so
   --  a state the widget has just left resolves the same way as the one
   --  it is in. The caller counts the call; this counts which layer
   --  answered.
   function Memo_Resolved_Style
     (W          : Widget'Class;
      P          : Part_Kind;
      Widget_Set : Widget_States;
      Part_Set   : Widget_States;
      Assigned   : Adi.Widget_Properties.Property_Assignment;
      Inherited  : Direction_Value := Dir_LTR;
      Count      : Boolean := True)
     return Resolved_Handle
   is
      Part_Handle : constant Widget_Style := Effective_Part_Handle (W, P);
      Main_Handle : constant Widget_Style :=
        Effective_Part_Handle (W, Main_Part);
      --  Sub-parts inherit from the main part, so its states belong to
      --  the key too -- and when P is the main part they are Part_Set.
      Main_Set : constant Widget_States :=
        (if P = Main_Part then Part_Set else W.Part_States (Main_Part));
      Key : constant Resolved_Cache_Key :=
        (Part_Handle      => Part_Handle,
         Main_Handle      => Main_Handle,
         Widget_States    => Pack_States (Widget_Set),
         Part_States      => Pack_States (Part_Set),
         Main_Part_States => Pack_States (Main_Set),
         Assigned         => Assigned,
         Font_Gen         => Adi.Font.Environment_Generation,
         Inherited_Dir    => Inherited);
      Result : Resolved_Handle;
   begin
      --  A widget's styles are the application's, global: resolved inside
      --  a document's write scope they would go to its region, and the
      --  memo would keep them past the document.
      if Adi.Build_Profile.Is_Development
        and then Adi.Value_Arenas.Target /= Adi.Value_Arenas.Global_Values
      then
         raise Program_Error with
           "Memo_Resolved_Style: a widget's style resolved in a document's write scope";
      end if;

      if Memo_Store_Gen /= Adi.Resolved_Styles.Generation then
         Global_Resolved_Cache.Clear;
         Memo_Store_Gen := Adi.Resolved_Styles.Generation;
         Resolved_Memo_Entries := 0;
      end if;

      declare
         Cur : constant Resolved_Cache_Maps.Cursor :=
           Global_Resolved_Cache.Find (Key);
      begin
         if Resolved_Cache_Maps.Has_Element (Cur) then
            if Count then
               Inc_Sat (Perf_Style_Memo_Hits);
            end if;
            return Resolved_Cache_Maps.Element (Cur);
         end if;
      end;

      if Count then
         Inc_Sat (Perf_Style_Computes);
      end if;

      declare
         Part_Rules : Rule_Slots :=
           Compute_Rules_Prepared
             (Part_Handle, Widget_Set, Part_Set, Assigned);
      begin
         --  Sub-parts inherit text/typography properties from Main_Part.
         --  Explicit ::part rules override inherited values.
         if P /= Main_Part and then P /= Any_Part then
            Inherit_Into
              (Part_Rules,
               Compute_Rules_Prepared (Main_Handle, Widget_Set, Main_Set, Assigned));
         end if;

         --  direction descends the widget tree: rules naming none take
         --  the parent widget's.
         if Inherited = Dir_RTL then
            Inherit_Into (Part_Rules, RTL_Direction);
         end if;

         --  currentcolor is the part's own color, which the rules fix, so
         --  the key fixes its used value too.
         declare
            Resolved : Resolved_Style := Resolve (Part_Rules);
         begin
            Use_Current_Color (Resolved);
            Result := Intern (Resolved);
         end;
      end;

      --  Interning may have cleared the store, and with it every handle
      --  the memo holds.
      if Memo_Store_Gen /= Adi.Resolved_Styles.Generation then
         Global_Resolved_Cache.Clear;
         Memo_Store_Gen := Adi.Resolved_Styles.Generation;
      end if;

      if Global_Resolved_Cache.Length >= Count_Type (Max_Global_Resolved_Entries) then
         Global_Resolved_Cache.Clear;
      end if;
      Global_Resolved_Cache.Insert (Key, Result);
      Resolved_Memo_Entries := Natural (Global_Resolved_Cache.Length);
      return Result;
   end Memo_Resolved_Style;

   --  Advances when a widget's own direction comes out different from
   --  what it was, and when the tree changes: either can change what
   --  direction a widget takes from its parent.
   Direction_Gen : Natural := 0;

   --  Some widget's main part has resolved to rtl. Until then every
   --  widget takes ltr from its parent without reading the parent.
   Any_RTL : Boolean := False;

   procedure Bump_Direction_Gen is
   begin
      Direction_Gen := (if Direction_Gen = Natural'Last - 1 then 0 else Direction_Gen + 1);
   end Bump_Direction_Gen;

   --  The direction W takes from its parent widget (see the body).
   function Inherited_Direction (W : Widget'Class) return Direction_Value;

   --  Get_Resolved_Part_Handle, counted in the statistics or not.
   function Resolve_Part
     (W : Widget'Class; P : Part_Kind; Count : Boolean) return Resolved_Handle;

   type Style_Diff_Kind is
     (Diff_None,                 --  resolved styles identical
      Diff_Render_Only,          --  differ in render-only fields (color,
                                 --  background, opacity, etc.) — layout
                                 --  can stay; just repaint
      Diff_Layout_Affecting);    --  differ in at least one field that
                                 --  affects size, position, intrinsic
                                 --  metrics or layout participation —
                                 --  must re-layout

   --  Whether an ancestor disables this widget. Get_States folds that
   --  onto the widget's own states, and a change to one of its own
   --  leaves it standing, so this is what puts the effective set back
   --  together for the states the widget was in.
   function Disabled_By_Ancestor (W : Widget'Class) return Boolean is
      P : access constant Widget'Class := W.Parent;
   begin
      while P /= null loop
         if P.States (State_Disabled) then
            return True;
         end if;
         P := P.Parent;
      end loop;
      return False;
   end Disabled_By_Ancestor;

   function Widget_State_Style_Effect
     (W          : Widget'Class;
      Old_States : Widget_States) return Style_Diff_Kind
   is
      Changed : Widget_State;
      Found   : Boolean := False;
      Eff_States : constant Widget_States := Get_States (W);
      --  Both resolves read effective (ancestor-folded) states, never W.States.
      Old_Eff    : constant Widget_States :=
        (if Old_States (State_Disabled)
           or else not Disabled_By_Ancestor (W)
         then Old_States
         else [Old_States with delta State_Disabled => True]);
      Worst   : Style_Diff_Kind := Diff_None;
   begin
      for S in Widget_State loop
         if Old_States (S) /= W.States (S) then
            Changed := S;
            Found := True;
            exit;
         end if;
      end loop;
      if not Found then
         return Diff_None;
      end if;

      for P in Part_Kind loop
         if W.Part_Styles (P).Enabled then
            declare
               H : constant Widget_Style := Effective_Part_Handle (W, P);
            begin
               if H /= Empty_Widget_Style
                 and then Uses_Widget_State (H, Changed)
               then
                  Inc_Sat (Perf_Style_Resolves);
                  Inc_Sat (Perf_Style_Resolves);
                  declare
                     Old_Resolved : constant Resolved_Handle :=
                       Memo_Resolved_Style
                         (W, P, Old_Eff, W.Part_States (P), W.Properties,
                          Inherited_Direction (W));
                     New_Resolved : constant Resolved_Handle :=
                       Memo_Resolved_Style
                         (W, P, Eff_States, W.Part_States (P), W.Properties,
                          Inherited_Direction (W));
                  begin
                     if Old_Resolved /= New_Resolved then
                        if Adi.Resolved_Styles.Layout_Affecting_Diff
                             (Old_Resolved, New_Resolved)
                        then
                           --  Can't get worse; short-circuit.
                           return Diff_Layout_Affecting;
                        end if;
                        Worst := Diff_Render_Only;
                     end if;
                  end;
               end if;
            end;
         end if;
      end loop;
      return Worst;
   end Widget_State_Style_Effect;

   function Part_State_Style_Effect
     (W          : Widget'Class;
      Changed    : Part_Kind;
      Old_States : Widget_States) return Style_Diff_Kind
   is
      Changed_State : Widget_State;
      Found         : Boolean := False;
      Eff_States    : constant Widget_States := Get_States (W);
      Worst         : Style_Diff_Kind := Diff_None;
   begin
      for S in Widget_State loop
         if Old_States (S) /= W.Part_States (Changed) (S) then
            Changed_State := S;
            Found := True;
            exit;
         end if;
      end loop;
      if not Found then
         return Diff_None;
      end if;

      for P in Part_Kind loop
         if P = Changed and then W.Part_Styles (P).Enabled then
            declare
               H : constant Widget_Style := Effective_Part_Handle (W, P);
            begin
               if H /= Empty_Widget_Style
                 and then Uses_Part_State (H, Changed_State)
               then
                  Inc_Sat (Perf_Style_Resolves);
                  Inc_Sat (Perf_Style_Resolves);
                  declare
                     Old_Resolved : constant Resolved_Handle :=
                       Memo_Resolved_Style
                         (W, P, Eff_States, Old_States, W.Properties,
                          Inherited_Direction (W));
                     New_Resolved : constant Resolved_Handle :=
                       Memo_Resolved_Style
                         (W, P, Eff_States, W.Part_States (P), W.Properties,
                          Inherited_Direction (W));
                  begin
                     if Old_Resolved /= New_Resolved then
                        if Adi.Resolved_Styles.Layout_Affecting_Diff
                             (Old_Resolved, New_Resolved)
                        then
                           return Diff_Layout_Affecting;
                        end if;
                        Worst := Diff_Render_Only;
                     end if;
                  end;
               end if;
            end;
         end if;
      end loop;
      return Worst;
   end Part_State_Style_Effect;

   --  What a change of domain state does to the widget's appearance.
   --  A part whose rules name no property cannot have moved, and a
   --  sub-part is asked because it inherits the main part's rules.
   function Property_Style_Effect
     (W        : Widget'Class;
      Previous : Adi.Widget_Properties.Property_Assignment)
     return Style_Diff_Kind
   is
      Eff_States : constant Widget_States := Get_States (W);
      Main_Uses  : constant Boolean :=
        Uses_Properties (Effective_Part_Handle (W, Main_Part));
      Worst      : Style_Diff_Kind := Diff_None;
   begin
      for P in Part_Kind loop
         if W.Part_Styles (P).Enabled then
            declare
               H : constant Widget_Style := Effective_Part_Handle (W, P);
               Reads_Properties : constant Boolean :=
                 Uses_Properties (H)
                 or else (P /= Main_Part and then P /= Any_Part
                          and then Main_Uses);
            begin
               if Reads_Properties then
                  Inc_Sat (Perf_Style_Resolves);
                  Inc_Sat (Perf_Style_Resolves);
                  declare
                     Old_Resolved : constant Resolved_Handle :=
                       Memo_Resolved_Style
                         (W, P, Eff_States, W.Part_States (P), Previous,
                          Inherited_Direction (W));
                     New_Resolved : constant Resolved_Handle :=
                       Memo_Resolved_Style
                         (W, P, Eff_States, W.Part_States (P), W.Properties,
                          Inherited_Direction (W));
                  begin
                     if Old_Resolved /= New_Resolved then
                        if Adi.Resolved_Styles.Layout_Affecting_Diff
                             (Old_Resolved, New_Resolved)
                        then
                           return Diff_Layout_Affecting;
                        end if;
                        Worst := Diff_Render_Only;
                     end if;
                  end;
               end if;
            end;
         end if;
      end loop;
      return Worst;
   end Property_Style_Effect;

   procedure Bump_Style_Version (W : in out Widget'Class) is
   begin
      if W.Style_Version = Natural'Last then
         W.Style_Version := 0;
         W.Last_Applied_Version := Natural'Last;
      else
         W.Style_Version := W.Style_Version + 1;
      end if;
   end Bump_Style_Version;

   procedure Bump_Content_Version (W : in out Widget'Class) is
   begin
      if W.Content_Version = Natural'Last then
         W.Content_Version := 1;
      else
         W.Content_Version := W.Content_Version + 1;
      end if;
   end Bump_Content_Version;

   procedure Set_State (W : in out Widget'Class;
                        S : Widget_State;
                        Active : Boolean) is
      Was_Active : constant Boolean := W.States (S);
      Old_States : Widget_States;
   begin
      if Was_Active /= Active then
         Old_States := W.States;
         W.States (S) := Active;
         Bump_Style_Version (W);
         On_State_Changed (W, S, Active);
         case Widget_State_Style_Effect (W, Old_States) is
            when Diff_None            => null;
            when Diff_Render_Only     => Mark_Render_Dirty (W);
            when Diff_Layout_Affecting => Mark_Dirty (W);
         end case;
      end if;
   end Set_State;

   function Has_State (W : Widget'Class; S : Widget_State) return Boolean is
   begin
      return W.States (S);
   end Has_State;

   function Get_States (W : Widget'Class) return Widget_States is
      Result : Widget_States := W.States;
   begin
      if not Result (State_Disabled) and then Is_Disabled (W) then
         Result (State_Disabled) := True;
      end if;
      return Result;
   end Get_States;

   procedure Set_Part_State (W : in out Widget'Class;
                             P : Part_Kind;
                             S : Widget_State;
                             Active : Boolean) is
      Was_Active : constant Boolean := W.Part_States (P) (S);
      Old_States : Widget_States;
   begin
      if Was_Active /= Active then
         Old_States := W.Part_States (P);
         W.Part_States (P) (S) := Active;
         Bump_Style_Version (W);
         case Part_State_Style_Effect (W, P, Old_States) is
            when Diff_None            =>
               --  These two are what Has_Scroll_Work reads, and
               --  only a tick puts them down again. The rest is a
               --  pointer crossing a boundary the sheet is silent on.
               if Active and then S = State_Pressed
                 and then Is_Scrollbar_Part (P)
               then
                  Request_Tick (W);
               end if;
            when Diff_Render_Only     => Mark_Render_Dirty (W);
            when Diff_Layout_Affecting => Mark_Dirty (W);
         end case;
      end if;
   end Set_Part_State;

   procedure Set_Part_State (H : Widget_Handle;
                             P : Part_Kind;
                             S : Widget_State;
                             Active : Boolean) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Set_Part_State (Ptr.all, P, S, Active);
      end if;
   end Set_Part_State;

   function Get_Part_States (W : Widget'Class; P : Part_Kind) return Widget_States is
   begin
      return W.Part_States (P);
   end Get_Part_States;

   procedure Clear_States (W : in out Widget'Class) is
   begin
      W.States := No_States;
      Bump_Style_Version (W);
      Mark_Render_Dirty (W);
   end Clear_States;

   procedure Clear_Part_States (W : in out Widget'Class) is
   begin
      W.Part_States := [others => No_States];
      Bump_Style_Version (W);
      Mark_Render_Dirty (W);
   end Clear_Part_States;

   ---------------------------------------------------------------------------
   --  User Properties
   ---------------------------------------------------------------------------

   procedure Apply_Assignment
     (W       : in out Widget'Class;
      Updated : Adi.Widget_Properties.Property_Assignment)
   is
      use type Adi.Widget_Properties.Property_Assignment;
      Previous : constant Adi.Widget_Properties.Property_Assignment :=
        W.Properties;
   begin
      if Updated = Previous then
         return;
      end if;

      W.Properties := Updated;
      Bump_Style_Version (W);
      case Property_Style_Effect (W, Previous) is
         when Diff_None             => null;
         when Diff_Render_Only      => Mark_Render_Dirty (W);
         when Diff_Layout_Affecting => Mark_Dirty (W);
      end case;
   end Apply_Assignment;

   procedure Set_Property (W : in out Widget'Class;
                           V : Adi.Widget_Properties.Property_Value) is
   begin
      Apply_Assignment
        (W, Adi.Widget_Properties.With_Value (W.Properties, V));
   end Set_Property;

   procedure Clear_Property (W : in out Widget'Class;
                             P : Adi.Widget_Properties.Property) is
   begin
      Apply_Assignment (W, Adi.Widget_Properties.Without (W.Properties, P));
   end Clear_Property;

   function Get_Property (W : Widget'Class;
                          P : Adi.Widget_Properties.Property)
     return Adi.Widget_Properties.Property_Value is
     (Adi.Widget_Properties.Value_Of (W.Properties, P));

   function Has_Property (W : Widget'Class;
                          P : Adi.Widget_Properties.Property)
     return Boolean
   is
      use type Adi.Widget_Properties.Property_Value;
   begin
      return Adi.Widget_Properties.Value_Of (W.Properties, P)
        /= Adi.Widget_Properties.No_Value;
   end Has_Property;

   function Get_Properties (W : Widget'Class)
     return Adi.Widget_Properties.Property_Assignment is
     (W.Properties);

   procedure Set_Property (H : Widget_Handle;
                           V : Adi.Widget_Properties.Property_Value) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Set_Property (Ptr.all, V);
      end if;
   end Set_Property;

   procedure Clear_Property (H : Widget_Handle;
                             P : Adi.Widget_Properties.Property) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Clear_Property (Ptr.all, P);
      end if;
   end Clear_Property;

   function Get_Property (H : Widget_Handle;
                          P : Adi.Widget_Properties.Property)
     return Adi.Widget_Properties.Property_Value
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Get_Property (Ptr.all, P);
      end if;
      return Adi.Widget_Properties.No_Value;
   end Get_Property;

   function Has_Property (H : Widget_Handle;
                          P : Adi.Widget_Properties.Property)
     return Boolean
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Has_Property (Ptr.all, P);
      end if;
      return False;
   end Has_Property;

   function Get_Properties (H : Widget_Handle)
     return Adi.Widget_Properties.Property_Assignment
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Get_Properties (Ptr.all);
      end if;
      return Adi.Widget_Properties.Empty_Assignment;
   end Get_Properties;

   procedure Set_Hovered (W : in out Widget'Class; Value : Boolean := True) is
   begin
      Set_State (W, State_Hovered, Value);
   end Set_Hovered;

   procedure Set_Pressed (W : in out Widget'Class; Value : Boolean := True) is
   begin
      Set_State (W, State_Pressed, Value);
   end Set_Pressed;

   procedure Set_Focused (W : in out Widget'Class; Value : Boolean := True) is
   begin
      Set_State (W, State_Focused, Value);
   end Set_Focused;

   procedure Set_Disabled (W : in out Widget'Class; Value : Boolean := True) is
      procedure Mark_Children_Dirty (Parent : in out Widget'Class) is
      begin
         for Child of Parent.Children loop
            Bump_Style_Version (Child.all);
            Mark_Dirty (Child.all);
            Mark_Children_Dirty (Child.all);
         end loop;
      end Mark_Children_Dirty;
   begin
      Set_State (W, State_Disabled, Value);
      Mark_Children_Dirty (W);
   end Set_Disabled;

   function Is_Disabled (W : Widget'Class) return Boolean is
     (W.States (State_Disabled) or else Disabled_By_Ancestor (W));

   procedure Set_Selected (W : in out Widget'Class; Value : Boolean := True) is
   begin
      Set_State (W, State_Selected, Value);
   end Set_Selected;

   ---------------------------------------------------------------------------
   --  Part Style Management
   ---------------------------------------------------------------------------

   procedure Set_Part_Style (W : in out Widget'Class;
                             P : Part_Kind;
                             S : Widget_Style) is
   begin
      W.Part_Styles (P) := (Style => S, Enabled => True);
      Bump_Style_Version (W);
      Mark_Dirty (W);
   end Set_Part_Style;

   procedure Set_Part_Styles (W : in out Widget'Class;
                              Styles : Part_Style_Array) is
   begin
      W.Part_Styles := Styles;
      Bump_Style_Version (W);
      Mark_Dirty (W);
   end Set_Part_Styles;

   procedure Set_Part_Style (H : Widget_Handle;
                             P : Part_Kind;
                             S : Widget_Style) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Part_Style (Ptr.all, P, S);
      end if;
   end Set_Part_Style;

   procedure Set_Part_Styles (H : Widget_Handle;
                              Styles : Part_Style_Array) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Part_Styles (Ptr.all, Styles);
      end if;
   end Set_Part_Styles;


   ---------------------------------------------------------------------------
   --  Common Widget_Handle base overloads
   ---------------------------------------------------------------------------

   procedure Set_Visible (H : Widget_Handle; Value : Boolean) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Flag (Ptr.all, Visible, Value);
      end if;
   end Set_Visible;

   function Is_Visible (H : Widget_Handle) return Boolean is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Has_Flag (Ptr.all, Visible);
      end if;
      return False;
   end Is_Visible;

   procedure Set_Disabled (H : Widget_Handle; Value : Boolean := True) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Disabled (Ptr.all, Value);
      end if;
   end Set_Disabled;

   function Is_Disabled (H : Widget_Handle) return Boolean is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Is_Disabled (Ptr.all);
      end if;
      return False;
   end Is_Disabled;

   procedure Set_Focusable (H : Widget_Handle; Value : Boolean) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Flag (Ptr.all, Focusable, Value);
      end if;
   end Set_Focusable;

   procedure Set_Label (H : Widget_Handle; Label : String) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Label (Ptr.all, Label);
      end if;
   end Set_Label;

   function Get_Label (H : Widget_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Label (Ptr.all);
      end if;
      return "";
   end Get_Label;

   procedure Mark_Dirty_W is new Wrap_CW_Proc (Mark_Dirty);
   procedure Mark_Dirty (H : Widget_Handle) renames Mark_Dirty_W;

   function Get_Id (H : Widget_Handle) return Natural is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Get_Id (Ptr.all);
      end if;
      return 0;
   end Get_Id;

   procedure Set_State (H : Widget_Handle;
                         S : Widget_State;
                         Active : Boolean) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Set_State (Ptr.all, S, Active);
      end if;
   end Set_State;

   function Has_State (H : Widget_Handle;
                       S : Widget_State) return Boolean is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Has_State (Ptr.all, S);
      end if;
      return False;
   end Has_State;

   function Get_States (H : Widget_Handle) return Widget_States is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Get_States (Ptr.all);
      end if;
      return [others => False];
   end Get_States;

   procedure Set_Hovered (H : Widget_Handle;
                           Value : Boolean := True) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Set_Hovered (Ptr.all, Value);
      end if;
   end Set_Hovered;

   procedure Set_Pressed (H : Widget_Handle;
                           Value : Boolean := True) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Set_Pressed (Ptr.all, Value);
      end if;
   end Set_Pressed;

   procedure Set_Focused (H : Widget_Handle;
                           Value : Boolean := True) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Set_Focused (Ptr.all, Value);
      end if;
   end Set_Focused;

   procedure Set_Selected (H : Widget_Handle;
                            Value : Boolean := True) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Set_Selected (Ptr.all, Value);
      end if;
   end Set_Selected;

   function Get_Part_Style (W : Widget'Class;
                            P : Part_Kind) return Widget_Style is
   begin
      return W.Part_Styles (P).Style;
   end Get_Part_Style;

   function Get_Part_Style (H : Widget_Handle;
                            P : Part_Kind) return Widget_Style is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Part_Style (Ptr.all, P);
      end if;
      return Empty_Widget_Style;
   end Get_Part_Style;

   function Get_Part_Style_Rules (W : Widget'Class;
                                  P : Part_Kind) return Style_Rules is
      H : constant Widget_Style := Effective_Part_Handle (W, P);
   begin
      return Compute_Style_Prepared
        (H,
         Get_States (W),
         W.Part_States (P),
         W.Properties);
   end Get_Part_Style_Rules;

   function Get_Part_Rule_Slots (W : Widget'Class;
                                 P : Part_Kind) return Rule_Slots is
     (Compute_Rules_Prepared
        (Effective_Part_Handle (W, P),
         Get_States (W),
         W.Part_States (P),
         W.Properties));

   package Widget_Vectors is new Ada.Containers.Vectors (Positive, Widget_Access);

   --  The widgets under W, W aside, dirty for layout and drawing: their
   --  direction changed with W's.
   procedure Mark_Descendants_Dirty (W : in out Widget'Class) is
      Pending : Widget_Vectors.Vector;
   begin
      for C of W.Children loop
         Pending.Append (C);
      end loop;
      while not Pending.Is_Empty loop
         declare
            C : constant Widget_Access := Pending.Last_Element;
         begin
            Pending.Delete_Last;
            if C /= null then
               C.Dirty := True;
               C.Layout_Dirty := True;
               C.Ticks_Wanted := True;
               for G of C.Children loop
                  Pending.Append (G);
               end loop;
            end if;
         end;
      end loop;
   end Mark_Descendants_Dirty;

   --  Read again what X takes from its parent, the parent's own being
   --  current; a change marks X for layout and drawing.
   procedure Refresh_Inherited (X : Widget_Access) is
      New_Dir : constant Direction_Value :=
        (if X.Parent = null or else not Any_RTL then Dir_LTR
         else Adi.Resolved_Styles.Ref
                (Resolve_Part (X.Parent.all, Main_Part, Count => False)).Direction);
   begin
      if New_Dir /= X.Cached_Inherited_Dir then
         X.Cached_Inherited_Dir := New_Dir;
         Bump_Style_Version (X.all);
         Mark_Dirty (X.all);
      end if;
      X.Cached_Dir_Gen := Direction_Gen;
   end Refresh_Inherited;

   --  The direction W takes from its parent widget: the parent's main
   --  part's, ltr for a widget without one. Kept until the direction
   --  generation moves; then the ancestors whose own are stale are read
   --  again from the topmost down, without recursion.
   function Inherited_Direction (W : Widget'Class) return Direction_Value is
      W_Mut : constant Widget_Access := W'Unrestricted_Access;
   begin
      if W.Cached_Dir_Gen = Direction_Gen then
         return W.Cached_Inherited_Dir;
      end if;
      declare
         Stale : Widget_Vectors.Vector;
         A     : Widget_Access := W_Mut;
      begin
         while A /= null and then A.Cached_Dir_Gen /= Direction_Gen loop
            Stale.Append (A);
            A := A.Parent;
         end loop;
         for K in reverse 1 .. Natural (Stale.Length) loop
            Refresh_Inherited (Stale (K));
         end loop;
      end;
      return W.Cached_Inherited_Dir;
   end Inherited_Direction;

   function Resolve_Part
     (W : Widget'Class; P : Part_Kind; Count : Boolean) return Resolved_Handle
   is
      W_Mut : constant access Widget'Class := W'Unrestricted_Access;
      Eff   : constant Widget_States := Get_States (W);
      Inh   : constant Direction_Value := Inherited_Direction (W);
      Result : Resolved_Handle;
   begin
      if W_Mut.Cached_Resolved_Dir /= Inh
        or else W_Mut.Cached_Style_Version /= W.Style_Version
        or else W_Mut.Cached_Eff_States /= Eff
        or else W_Mut.Cached_Store_Gen /= Adi.Resolved_Styles.Generation
        or else not Adi.Font."=" (W_Mut.Cached_Font_Gen,
                                  Adi.Font.Environment_Generation)
      then
         W_Mut.Cached_Resolved_Init := [others => False];
         W_Mut.Cached_Resolved_Dir := Inh;
         W_Mut.Cached_Style_Version := W.Style_Version;
         W_Mut.Cached_Eff_States := Eff;
         W_Mut.Cached_Font_Gen := Adi.Font.Environment_Generation;
         W_Mut.Cached_Store_Gen := Adi.Resolved_Styles.Generation;
      end if;

      if W_Mut.Cached_Resolved_Init (P)
        and then W_Mut.Cached_Part_States (P) = W.Part_States (P)
      then
         if Count then
            Inc_Sat (Perf_Style_Hits);
         end if;
         return W_Mut.Cached_Resolved (P);
      end if;

      Result :=
        Memo_Resolved_Style
          (W, P, Eff, W.Part_States (P), W.Properties, Inh, Count);

      --  W's own direction changed: its descendants take it, and lay
      --  out again even where their geometry stays.
      if P = Main_Part
        and then Adi.Resolved_Styles.Ref (Result).Direction /= W.Own_Direction
      then
         W_Mut.Own_Direction := Adi.Resolved_Styles.Ref (Result).Direction;
         Any_RTL := Any_RTL or else W_Mut.Own_Direction = Dir_RTL;
         Bump_Direction_Gen;
         Mark_Descendants_Dirty (W_Mut.all);
      end if;

      --  Only Collect moves the store's generation, and nothing above
      --  reaches it; the result is recorded only under the generation
      --  the key fields were read in, so a handle never claims one it
      --  does not belong to.
      if W_Mut.Cached_Store_Gen = Adi.Resolved_Styles.Generation then
         W_Mut.Cached_Resolved (P) := Result;
         W_Mut.Cached_Resolved_Init (P) := True;
         W_Mut.Cached_Part_States (P) := W.Part_States (P);
      end if;
      return Result;
   end Resolve_Part;

   function Get_Resolved_Part_Handle (W : Widget'Class;
                                      P : Part_Kind) return Resolved_Handle is
   begin
      Inc_Sat (Perf_Style_Resolves);
      return Resolve_Part (W, P, Count => True);
   end Get_Resolved_Part_Handle;

   function Get_Resolved_Part_Handle (H : Widget_Handle;
                                      P : Part_Kind) return Resolved_Handle is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Get_Resolved_Part_Handle (Ptr.all, P);
      end if;
      return Default_Handle;
   end Get_Resolved_Part_Handle;

   function Get_Resolved_Part_Style (W : Widget'Class;
                                     P : Part_Kind) return Resolved_Style is
     (Value (Get_Resolved_Part_Handle (W, P)));

   function Part_Style_Again (W : Widget'Class;
                              P : Part_Kind) return not null Const_Style_Access is
     (Ref (Resolve_Part (W, P, Count => False)));

   function Get_Part_Style_Rules (H : Widget_Handle;
                                  P : Part_Kind) return Style_Rules is
      Ptr : constant Widget_Access := Resolve_Handle (H);
      Default : Style_Rules;
   begin
      if Ptr /= null then
         return Get_Part_Style_Rules (Ptr.all, P);
      end if;
      return Default;
   end Get_Part_Style_Rules;

   function Get_Part_Rule_Slots (H : Widget_Handle;
                                 P : Part_Kind) return Rule_Slots is
      Ptr : constant Widget_Access := Resolve_Handle (H);
      Default : Rule_Slots;
   begin
      if Ptr /= null then
         return Get_Part_Rule_Slots (Ptr.all, P);
      end if;
      return Default;
   end Get_Part_Rule_Slots;

   function Get_Resolved_Part_Style (H : Widget_Handle;
                                     P : Part_Kind) return Resolved_Style is
     (Value (Get_Resolved_Part_Handle (H, P)));

   ---------------------------------------------------------------------------
   --  Item Management
   ---------------------------------------------------------------------------

   procedure Add_Item (W : in out Widget'Class; I : Item) is
      New_Item : Item := I;
   begin
      if New_Item.Has_Style_Override then
         New_Item.Computed_Style := New_Item.Style_Override;
      else
         New_Item.Computed_Style := Get_Resolved_Part_Handle (W, I.Part);
      end if;
      --  One pin per stored element naming the face, so a value copied
      --  from a rendered item carries its own. The text object stays
      --  with the item that made it: a copy makes its own when drawn.
      Adi.Font.Pin_Face (New_Item.Cached_Font);
      New_Item.Cached_TTF_Text := No_Text;
      New_Item.Cached_Text_String := Null_Unbounded_String;
      W.Items.Append (New_Item);
      Mark_Render_Dirty (W);
   end Add_Item;

   procedure Clear_Items (W : in out Widget'Class) is
   begin
      for I in 1 .. Natural (W.Items.Length) loop
         declare
            It : Item renames W.Items.Reference (I).Element.all;
         begin
            Release_Text (It.Cached_TTF_Text);
            Adi.Font.Unpin_Face (It.Cached_Font);
            It.Cached_Font := null;
         end;
      end loop;
      W.Items.Clear;
      W.Label_Item_Base := 0;
      Mark_Render_Dirty (W);
   end Clear_Items;

   ---------------------------------------------------------------------------
   --  Label Management
   ---------------------------------------------------------------------------

   procedure Set_Label (W : in out Widget'Class; Label : String) is
   begin
      W.Label_Text := To_Unbounded_String (Label);
      Mark_Dirty (W);
   end Set_Label;

   function Get_Label (W : Widget'Class) return String is
   begin
      return To_String (W.Label_Text);
   end Get_Label;

   procedure Build_Label_Overlay (W : in out Widget'Class) is
      Lbl_Text : constant String := To_String (W.Label_Text);
   begin
      if Lbl_Text'Length = 0 and then W.Label_Item_Base = 0 then
         return;
      end if;

      --  Guard against stale index: if items were removed without going
      --  through Clear_Items, the saved base may point past the end of
      --  the vector.  Reset so the items are re-created on the next
      --  frame that needs them.
      if W.Label_Item_Base > 0
        and then W.Label_Item_Base + 1 > Item_Count (W)
      then
         W.Label_Item_Base := 0;
      end if;

      if Lbl_Text'Length = 0 and then W.Label_Item_Base = 0 then
         return;
      end if;

      if Lbl_Text'Length > 0 and then W.Label_Item_Base = 0 then
         Add_Item (W, Make_Panel (Label_Part, (0.0, 0.0, 0.0, 0.0), 100));
         Add_Item (W, Make_Text (Label_Part, (0.0, 0.0, 0.0, 0.0), "", 101));
         W.Label_Item_Base := Item_Count (W) - 1;
      end if;

      declare
         Bg_Idx  : constant Positive := W.Label_Item_Base;
         Txt_Idx : constant Positive := W.Label_Item_Base + 1;
         Lbl_Bg  : Item renames W.Items.Reference (Bg_Idx).Element.all;
         Lbl     : Item renames W.Items.Reference (Txt_Idx).Element.all;
      begin
         if Lbl_Text'Length > 0 then
            declare
               Lbl_Style : Resolved_Style renames
                 Ref (Get_Resolved_Part_Handle (W, Label_Part)).all;
               Lbl_Attrs : constant Adi.Font.Font_Attributes :=
                 Adi.Font.Make_Attributes
                   (Family     => Lbl_Style.Font_Family,
                    Size       => Float (Font_Length_To_Px (Lbl_Style.Font_Size)),
                    Weight     => Lbl_Style.Font_Weight,
                    Style      => Lbl_Style.Font_Style,
                    Decoration => Lbl_Style.Text_Decoration);
               Lbl_Size : constant Size_2D :=
                 Adi.Font.Measure_Text (Attrs => Lbl_Attrs, Content => Lbl_Text);
               Pad      : constant Edge_Pixels := Get_Padding_Px (Lbl_Style);
               Offset_X : constant Pixel_Type :=
                 Inset_To_Px (Lbl_Style.Left, W.Geometry.Width);
               Offset_Y : constant Pixel_Type :=
                 Inset_To_Px (Lbl_Style.Top, W.Geometry.Height);
               Label_X  : constant Pixel_Type := W.Geometry.X + Offset_X;
               Label_Y  : constant Pixel_Type := W.Geometry.Y + Offset_Y;
            begin
               Lbl_Bg.Geometry := (X      => Label_X,
                                   Y      => Label_Y,
                                   Width  => Pad.Left + Lbl_Size.Width + Pad.Right,
                                   Height => Pad.Top + Lbl_Size.Height + Pad.Bottom);
               Lbl.Text_Content := To_Unbounded_String (Lbl_Text);
               Lbl.Geometry := (X      => Label_X + Pad.Left,
                                Y      => Label_Y + Pad.Top,
                                Width  => Lbl_Size.Width,
                                Height => Lbl_Size.Height);
            end;
         else
            Lbl_Bg.Geometry  := (0.0, 0.0, 0.0, 0.0);
            Lbl.Text_Content := Null_Unbounded_String;
            Lbl.Geometry     := (0.0, 0.0, 0.0, 0.0);
         end if;
      end;
   end Build_Label_Overlay;

   procedure Update_Item (W : in out Widget'Class;
                          Index : Positive;
                          I : Item) is
      New_Item : Item := I;
      Old_Font : TTF_Font_Access := null;
      Old_Text : Cached_Text := No_Text;
   begin
      if Index <= Positive (W.Items.Length) then
         if New_Item.Has_Style_Override then
            New_Item.Computed_Style := New_Item.Style_Override;
         else
            New_Item.Computed_Style := Get_Resolved_Part_Handle (W, I.Part);
         end if;

         --  The element being replaced hands back its pin and the value
         --  arriving takes one of its own, so a write-back carrying the
         --  same face nets to nothing. The element keeps its text object
         --  only when the arrival names it: otherwise it is destroyed,
         --  and one the arrival copied from another item is not taken.
         declare
            Old : Item renames W.Items.Reference (Index).Element.all;
         begin
            Old_Font := Old.Cached_Font;
            if Old.Cached_TTF_Text /= New_Item.Cached_TTF_Text then
               Old_Text := Old.Cached_TTF_Text;
               New_Item.Cached_TTF_Text := No_Text;
               New_Item.Cached_Text_String := Null_Unbounded_String;
            end if;
         end;

         Adi.Font.Pin_Face (New_Item.Cached_Font);
         W.Items.Replace_Element (Index, New_Item);

         Release_Text (Old_Text);
         Adi.Font.Unpin_Face (Old_Font);

         Mark_Render_Dirty (W);
      end if;
   end Update_Item;

   function Item_Count (W : Widget'Class) return Natural is
   begin
      return Natural (W.Items.Length);
   end Item_Count;

   function Item_Count_W is
     new Wrap_CW_Func (Natural, 0, Item_Count);
   function Item_Count (H : Widget_Handle) return Natural
     renames Item_Count_W;

   function Get_Item (W : Widget'Class; Index : Positive) return Item is
   begin
      return W.Items.Element (Index);
   end Get_Item;

   function Get_Item (H : Widget_Handle; Index : Positive) return Item is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Get_Item (Ptr.all, Index);
      end if;
      raise Constraint_Error with "invalid widget handle";
   end Get_Item;

   procedure Apply_Styles_To_Items (W : in out Widget'Class) is
      Parts_Seen : array (Part_Kind) of Boolean := [others => False];
      Store_Gen  : constant Natural := Adi.Resolved_Styles.Generation;
   begin
      if W.Target_Store_Gen /= Store_Gen then
         --  The store cleared under the widget, so every target it kept
         --  names an entry that is gone. Each part resolves again, and a
         --  transition in flight starts over from the new target.
         for P in Part_Kind loop
            Cancel (W.Transitions (P));
         end loop;
         W.Last_Target_Init := [others => False];
         W.Has_Any_Animation := False;
         W.Target_Store_Gen := Store_Gen;

      elsif W.Style_Version = W.Last_Applied_Version
         and then W.Last_Target_Init (Main_Part)
         and then not W.Has_Any_Animation
      then
         return;
      end if;
      W.Last_Applied_Version := W.Style_Version;

      for I in 1 .. Natural (W.Items.Length) loop
         declare
            It : Item renames W.Items.Reference (I).Element.all;
            P  : constant Part_Kind := It.Part;
         begin
            if It.Has_Style_Override then
               It.Computed_Style := It.Style_Override;
            else
               if not Parts_Seen (P) then
                  Parts_Seen (P) := True;
                  declare
                     New_Target : constant Resolved_Handle :=
                        Get_Resolved_Part_Handle (W, P);
                     Spec : Transition_Spec renames
                       Ref (New_Target).Transition;
                  begin
                     if not W.Last_Target_Init (P) then
                        W.Last_Target (P) := New_Target;
                        W.Last_Target_Init (P) := True;
                     elsif Spec.Duration > 0.0
                        and then New_Target /= W.Last_Target (P)
                     then
                        --  Target changed and a transition is configured:
                        --  one already running carries on from where it
                        --  stands, and a pool with no slot left snaps.
                        declare
                           Started : Boolean;
                        begin
                           Start (W.Transitions (P),
                                  From     => W.Last_Target (P),
                                  Target   => New_Target,
                                  Duration => Spec.Duration,
                                  Easing   => Spec.Easing,
                                  Started  => Started);
                           if Started then
                              W.Has_Any_Animation := True;
                              Request_Tick (W);
                           end if;
                        end;
                     elsif New_Target /= W.Last_Target (P) then
                        Cancel (W.Transitions (P));
                     end if;
                     W.Last_Target (P) := New_Target;
                  end;
               end if;

               if W.Transitions (P).Active then
                  declare
                     Interpolated : Resolved_Handle;
                  begin
                     Advance (W.Transitions (P), 0.0, Interpolated);
                     It.Computed_Style := Interpolated;
                  end;
               else
                  It.Computed_Style := W.Last_Target (P);
               end if;
            end if;
         end;
      end loop;
   end Apply_Styles_To_Items;

   function Get_Items_For_Part (W : Widget'Class;
                                P : Part_Kind) return Items_List.Vector is
      Result : Items_List.Vector;
   begin
      for I of W.Items loop
         if I.Part = P or else P = Any_Part then
            Result.Append (I);
         end if;
      end loop;
      return Result;
   end Get_Items_For_Part;

   function Get_Items_For_Part (H : Widget_Handle;
                                P : Part_Kind) return Items_List.Vector is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Get_Items_For_Part (Ptr.all, P);
      end if;
      return Items_List.Empty_Vector;
   end Get_Items_For_Part;

   function Get_Part_At (W : Widget'Class;
                         X, Y : Pixel_Type) return Part_Kind is
   begin
      if W.Scroll_X_Show_Bar then
         declare
            Scroll_Style : Resolved_Style renames
              Ref (Get_Resolved_Part_Handle (W, Scroll_X_Part)).all;
            Knob_Style   : Resolved_Style renames
              Ref (Get_Resolved_Part_Handle (W, Knob_X_Part)).all;
         begin
            if Item_Is_Rendered (Knob_Style)
              and then Point_In_Rect (W.Scroll_X_Knob_Geom, X, Y)
            then
               return Knob_X_Part;
            elsif Item_Is_Rendered (Scroll_Style)
              and then Point_In_Rect (W.Scroll_X_Track_Geom, X, Y)
            then
               return Scroll_X_Part;
            end if;
         end;
      end if;

      if W.Scroll_Show_Bar then
         declare
            --  A hit test runs on every pointer move over a widget
            --  showing a bar.
            Scroll_Style : Resolved_Style renames
              Ref (Get_Resolved_Part_Handle (W, Scroll_Part)).all;
            Knob_Style   : Resolved_Style renames
              Ref (Get_Resolved_Part_Handle (W, Knob_Part)).all;
         begin
            if Item_Is_Rendered (Knob_Style)
              and then Point_In_Rect (W.Scroll_Knob_Geom, X, Y)
            then
               return Knob_Part;
            elsif Item_Is_Rendered (Scroll_Style)
              and then Point_In_Rect (W.Scroll_Track_Geom, X, Y)
            then
               return Scroll_Part;
            end if;
         end;
      end if;

      for I in reverse 1 .. Natural (W.Items.Length) loop
         declare
            Current : constant Item := W.Items.Element (I);
            G       : constant Rectangle := Current.Geometry;
            Style   : Resolved_Style renames
              Ref (Current.Computed_Style).all;
         begin
            if not Item_Is_Rendered (Style) then
               null;
            elsif X >= G.X and then X <= G.X + G.Width
              and then Y >= G.Y and then Y <= G.Y + G.Height
            then
               return Current.Part;
            end if;
         end;
      end loop;
      return Main_Part;
   end Get_Part_At;

   ---------------------------------------------------------------------------
   --  Hierarchy Management
   ---------------------------------------------------------------------------

   --  Whether A is W or one of W's ancestors.
   function Is_At_Or_Above
     (A : not null access constant Widget'Class;
      W : Widget'Class) return Boolean
   is
      P : access constant Widget'Class := W'Unchecked_Access;
   begin
      while P /= null loop
         if P = A then
            return True;
         end if;
         P := P.Parent;
      end loop;
      return False;
   end Is_At_Or_Above;

   procedure Refuse_Cycle (W : Widget'Class; C : not null access Widget'Class)
   is
   begin
      if Is_At_Or_Above (C, W) then
         raise Program_Error with
           "Adi.Widget: a widget cannot be a child of itself or of a"
           & " widget below it";
      end if;
   end Refuse_Cycle;

   --  A window's root or overlay is no child.
   procedure Refuse_If_Top (C : Widget'Class) is
   begin
      if C.Window_Top then
         raise Program_Error with
           "Adi.Widget: a window's root or overlay cannot be a child";
      end if;
   end Refuse_If_Top;

   procedure Add_Child (W : in out Widget'Class; C : access Widget'Class) is
      CA : Widget_Access := null;
   begin
      Refuse_If_Walked (W);
      if C /= null then
         Refuse_If_Held (C.all);
         Refuse_Cycle (W, C);
         Refuse_If_Top (C.all);
         --  A child has one parent: it leaves the one it has, W
         --  included, and goes last.
         if C.Parent /= null then
            Remove_Child (C.Parent.all, C);
         end if;
         --  Capture a stable class-wide pointer without triggering
         --  anonymous-to-named access runtime accessibility checks.
         CA := C.all'Unchecked_Access;
         W.Children.Append (CA);
         C.Parent := W'Unchecked_Access;
         C.Attach_Gen := C.Attach_Gen + 1;
         Bump_Direction_Gen;
         Mark_Dirty (C.all);
         Mark_Dirty (W);
      end if;
   end Add_Child;

   procedure Add_Child (W : in out Widget'Class; C : Widget_Handle) is
   begin
      declare
         R : Widget_Ref := Borrow (C);
      begin
         Add_Child (W, R.Ptr);
      end;
   exception
      when Constraint_Error =>
         null;
   end Add_Child;

   procedure Add_Child (Parent : Widget_Handle; Child : Widget_Handle) is
   begin
      declare
         P_Ref : constant Widget_Ref := Borrow (Parent);
      begin
         Add_Child (P_Ref.Ptr.all, Child);
      end;
   exception
      when Constraint_Error =>
         null;
   end Add_Child;

   procedure Remove_Child (W : in out Widget'Class; C : access Widget'Class) is
      use Widget_List;
      CA     : Widget_Access := null;
      Cursor : Widget_List.Cursor;
   begin
      Refuse_If_Walked (W);
      if C /= null then
         Refuse_If_Held (C.all);
         CA := C.all'Unchecked_Access;
      end if;
      Cursor := W.Children.Find (CA);
      if Cursor /= No_Element then
         C.Parent := null;
         Bump_Direction_Gen;
         W.Children_Gen := W.Children_Gen + 1;
         W.Children.Delete (Cursor);
         Mark_Dirty (C.all);
         Mark_Dirty (W);
      end if;
   end Remove_Child;

   procedure Remove_Child (Parent : Widget_Handle; Child : Widget_Handle) is
   begin
      declare
         P_Ref : constant Widget_Ref := Borrow (Parent);
         C_Ref : Widget_Ref := Borrow (Child);
      begin
         Remove_Child (P_Ref.Ptr.all, C_Ref.Ptr);
      end;
   exception
      when Constraint_Error =>
         null;
   end Remove_Child;

   --  As Add_Child of W to P; with no P, W leaves its parent.
   procedure Set_Parent (W : in out Widget'Class; P : access Widget'Class) is
   begin
      if P /= null then
         Add_Child (P.all, W'Unchecked_Access);
      else
         Refuse_If_Held (W);
         if W.Parent /= null then
            Remove_Child (W.Parent.all, W'Unchecked_Access);
         end if;
      end if;
   end Set_Parent;

   procedure Set_Parent (W : Widget_Handle; P : Widget_Handle) is
   begin
      declare
         W_Ref : constant Widget_Ref := Borrow (W);
      begin
         if P = Null_Handle then
            Set_Parent (W_Ref.Ptr.all, null);
         else
            declare
               P_Ref : Widget_Ref := Borrow (P);
            begin
               Set_Parent (W_Ref.Ptr.all, P_Ref.Ptr);
            end;
         end if;
      end;
   exception
      when Constraint_Error =>
         null;
   end Set_Parent;

   function Get_Parent (W : Widget'Class) return access Widget'Class is
   begin
      return W.Parent;
   end Get_Parent;

   function Get_Parent_Handle (W : Widget'Class) return Widget_Handle is
   begin
      if W.Parent = null then
         return Null_Handle;
      end if;
      return Get_Handle (W.Parent.all);
   end Get_Parent_Handle;

   function Get_Parent_Handle (H : Widget_Handle) return Widget_Handle is
   begin
      declare
         R : constant Widget_Ref := Borrow (H);
      begin
         return Get_Parent_Handle (R.Ptr.all);
      end;
   exception
      when Constraint_Error =>
         return Null_Handle;
   end Get_Parent_Handle;

   function Child_Count (W : Widget'Class) return Natural is
   begin
      return Natural (W.Children.Length);
   end Child_Count;

   function Child_Count (H : Widget_Handle) return Natural is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Child_Count (Ptr.all);
      end if;
      return 0;
   end Child_Count;

   function Get_Child (W : Widget'Class; Index : Positive) return Widget_Access is
     use Widget_List;
     Cursor : Widget_List.Cursor := W.Children.First;
     Count  : Natural := 0;
  begin
     while Cursor /= No_Element loop
        Count := Count + 1;
        if Count = Index then
           return Element (Cursor);
        end if;
        Next (Cursor);
     end loop;
     return null;
  end Get_Child;

   function Get_Child_Handle (W : Widget'Class; Index : Positive)
      return Widget_Handle
   is
      Child : constant Widget_Access := Get_Child (W, Index);
   begin
      if Child = null then
         return Null_Handle;
      end if;
      return Get_Handle (Child.all);
   end Get_Child_Handle;

   function Get_Child_Handle (H : Widget_Handle; Index : Positive)
      return Widget_Handle
   is
   begin
      declare
         R : constant Widget_Ref := Borrow (H);
      begin
         return Get_Child_Handle (R.Ptr.all, Index);
      end;
   exception
      when Constraint_Error =>
         return Null_Handle;
   end Get_Child_Handle;
   ---------------------------------------------------------------------------
   --  Geometry and Layout
   ---------------------------------------------------------------------------

   function Least_Size (W : Widget'Class) return Size_2D is
     (Outer_Size ((0.0, 0.0), Part_Style_Again (W, Main_Part).all));

   procedure Set_Geometry (W : in out Widget'Class; G : Rectangle) is
   begin
      if W.Geometry /= G then
         W.Geometry := G;
         On_Geometry_Changed (W);
      end if;
   end Set_Geometry;

   procedure Set_Geometry (H : Widget_Handle; G : Rectangle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Geometry (Ptr.all, G);
      end if;
   end Set_Geometry;

   function Get_Geometry (W : Widget'Class) return Rectangle is
   begin
      return W.Geometry;
   end Get_Geometry;

   function Get_Geometry (H : Widget_Handle) return Rectangle is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Geometry (Ptr.all);
      end if;
      return (0.0, 0.0, 0.0, 0.0);
   end Get_Geometry;

   function Clamp (Value, Lo, Hi : Pixel_Type) return Pixel_Type is
   begin
      if Value < Lo then
         return Lo;
      elsif Value > Hi then
         return Hi;
      else
         return Value;
      end if;
   end Clamp;

   function Point_In_Rect (R : Rectangle; X, Y : Pixel_Type) return Boolean is
   begin
      return X >= R.X and then X <= R.X + R.Width
        and then Y >= R.Y and then Y <= R.Y + R.Height;
   end Point_In_Rect;

   function Overflow_Is_Scrollable (V : Overflow_Value) return Boolean is
   begin
      return V in Overflow_Scroll | Overflow_Auto;
   end Overflow_Is_Scrollable;

   function Normalize_Visibility (V : Visibility_Value) return Visibility_Value is
   begin
      if V = Visibility_Collapse then
         return Visibility_Hidden;
      end if;
      return V;
   end Normalize_Visibility;

   function Main_Visibility_Explicit (W : Widget'Class) return Boolean is
      Rules : constant Style_Rules := Get_Part_Style_Rules (W, Main_Part);
   begin
      return Opt_Visibility.Is_Set (Rules.Visibility);
   end Main_Visibility_Explicit;

   function Resolve_Effective_Visibility
     (W : Widget'Class;
      Parent_Effective : Visibility_Value) return Visibility_Value
   is
   begin
      if Main_Visibility_Explicit (W) then
         return Normalize_Visibility
           (Ref (Get_Resolved_Part_Handle (W, Main_Part)).Visibility);
      end if;
      return Parent_Effective;
   end Resolve_Effective_Visibility;

   function Widget_Participates (W : Widget'Class) return Boolean is
   begin
      return Has_Flag (W, Visible)
        and then Ref (Get_Resolved_Part_Handle (W, Main_Part)).Display
                   /= Display_None;
   end Widget_Participates;

   function Item_Is_Rendered (Style : Resolved_Style) return Boolean is
   begin
      return Style.Display /= Display_None
        and then Normalize_Visibility (Style.Visibility) = Visibility_Visible;
   end Item_Is_Rendered;

   function Build_Content_Clip_Rect
     (Renderer : SDL_Renderer_Ptr;
     Content  : Rectangle;
      Clip_X   : Boolean;
      Clip_Y   : Boolean;
      Prev_Saved : Boolean;   --  Prev_Clip holds a saved rectangle
      Prev_Clip : Adi.SDL.SDL_Rect := (0, 0, 0, 0);
      Out_Clip : out Adi.SDL.SDL_Rect) return Boolean
   is
      Viewport : aliased Adi.SDL.SDL_Rect;
      Success  : Adi.SDL.C_bool;
      X1, Y1, X2, Y2 : Integer;
      Prev_X1 : Integer := 0;
      Prev_Y1 : Integer := 0;
      Prev_X2 : Integer := 0;
      Prev_Y2 : Integer := 0;
      Fallback_Min : constant Integer := -Max_Device_Coordinate;
      Fallback_Max : constant Integer := Max_Device_Coordinate;
   begin
      if not Has_Visible_Area (Content) or else (not Clip_X and then not Clip_Y) then
         return False;
      end if;

      if not Prev_Saved then
         Success := SDL_GetRenderViewport (Renderer, Viewport'Access);
         if not Boolean (Success)
           or else Integer (Viewport.w) <= 0
           or else Integer (Viewport.h) <= 0
         then
            Viewport :=
              (x => int (Fallback_Min),
               y => int (Fallback_Min),
               w => int (Fallback_Max - Fallback_Min),
               h => int (Fallback_Max - Fallback_Min));
         end if;
      end if;

      if Prev_Saved then
         Prev_X1 := Integer (Prev_Clip.x);
         Prev_Y1 := Integer (Prev_Clip.y);
         Prev_X2 := Integer (Prev_Clip.x) + Integer (Prev_Clip.w);
         Prev_Y2 := Integer (Prev_Clip.y) + Integer (Prev_Clip.h);
      end if;

      X1 :=
        (if Clip_X
         then Device_Floor (Content.X)
         elsif Prev_Saved
         then Prev_X1
         else Integer (Viewport.x));
      Y1 :=
        (if Clip_Y
         then Device_Floor (Content.Y)
         elsif Prev_Saved
         then Prev_Y1
         else Integer (Viewport.y));
      X2 :=
        (if Clip_X
         then Device_Round (Float'Floor (Float (Content.X))
                            + Float'Ceiling (Float (Content.Width)))
         elsif Prev_Saved
         then Prev_X2
         else Integer (Viewport.x) + Integer (Viewport.w));
      Y2 :=
        (if Clip_Y
         then Device_Round (Float'Floor (Float (Content.Y))
                            + Float'Ceiling (Float (Content.Height)))
         elsif Prev_Saved
         then Prev_Y2
         else Integer (Viewport.y) + Integer (Viewport.h));

      if Prev_Saved then
         X1 := Integer'Max (X1, Prev_X1);
         Y1 := Integer'Max (Y1, Prev_Y1);
         X2 := Integer'Min (X2, Prev_X2);
         Y2 := Integer'Min (Y2, Prev_Y2);
      end if;

      if X2 <= X1 or else Y2 <= Y1 then
         return False;
      end if;

      Out_Clip :=
        (x => int (X1),
         y => int (Y1),
         w => int (X2 - X1),
         h => int (Y2 - Y1));
      return True;
   end Build_Content_Clip_Rect;

   function Get_Content_Box (W : Widget'Class) return Rectangle is
     (Content_Box (W.Geometry,
                    Ref (Get_Resolved_Part_Handle (W, Main_Part)).all));

   function Supports_Scrollbar (W : Widget'Class) return Boolean is
     (Overflow_Is_Scrollable
        (Ref (Get_Resolved_Part_Handle (W, Main_Part)).Overflow_Y));

   --  The flag first: a widget given it scrolls whatever its stylesheet
   --  says, and answering from it skips the resolve.
   function Is_Scroll_Enabled_X (W : Widget'Class) return Boolean is
     (Has_Flag (W, Scrollable_X)
      or else Overflow_Is_Scrollable
                (Ref (Get_Resolved_Part_Handle (W, Main_Part)).Overflow_X));

   function Is_Scroll_Enabled_Y (W : Widget'Class) return Boolean is
     (Has_Flag (W, Scrollable_Y) or else Supports_Scrollbar (W));

   function Is_Scroll_Enabled_X_W is
     new Wrap_CW_Func (Boolean, False, Is_Scroll_Enabled_X);
   function Is_Scroll_Enabled_X (H : Widget_Handle) return Boolean
     renames Is_Scroll_Enabled_X_W;

   function Is_Scroll_Enabled_Y_W is
     new Wrap_CW_Func (Boolean, False, Is_Scroll_Enabled_Y);
   function Is_Scroll_Enabled_Y (H : Widget_Handle) return Boolean
     renames Is_Scroll_Enabled_Y_W;

   procedure Clamp_Scroll_Offset (W : in out Widget'Class) is
      Max_Offset : constant Pixel_Type :=
        Pixel_Type'Max
          (0.0, Get_Scroll_Content_Height (W) - W.Scroll_Viewport_H);
   begin
      W.Scroll_Offset_Y := Clamp (W.Scroll_Offset_Y, 0.0, Max_Offset);
   end Clamp_Scroll_Offset;

   function Get_Scroll_Max_Offset_Y (W : Widget'Class) return Pixel_Type is
   begin
      return Pixel_Type'Max
        (0.0, Get_Scroll_Content_Height (W) - W.Scroll_Viewport_H);
   end Get_Scroll_Max_Offset_Y;

   procedure Connect_Scroll_Changed (CB : Scroll_Observer) is
   begin
      Scroll_Signals.Connect (Scroll_Changed, CB);
   end Connect_Scroll_Changed;

   function Connect_Scroll_Changed
     (CB : Scroll_Observer) return Scroll_Signals.Connection_Id is
   begin
      return Scroll_Signals.Connect (Scroll_Changed, CB);
   end Connect_Scroll_Changed;

   procedure Disconnect_Scroll_Changed
     (Id : Scroll_Signals.Connection_Id) is
   begin
      Scroll_Signals.Disconnect (Scroll_Changed, Id);
   end Disconnect_Scroll_Changed;

   procedure Emit_Scroll_Changed (W : in out Widget'Class) is
      Scrolled : constant not null access Widget'Class := W'Unchecked_Access;

      procedure Notify (CB : Scroll_Observer) is
      begin
         CB (Scrolled);
      end Notify;

      procedure Emit is new Scroll_Signals.For_Each (Notify);
   begin
      Emit (Scroll_Changed);
   end Emit_Scroll_Changed;

   procedure Set_Scroll_Offset_Y (W : in out Widget'Class; Offset : Pixel_Type) is
      Old : constant Pixel_Type := W.Scroll_Offset_Y;
   begin
      W.Scroll_Offset_Y := Offset;
      Clamp_Scroll_Offset (W);
      if W.Scroll_Offset_Y /= Old then
         Update_Scrollbar_Geometry (W);
         Mark_Render_Dirty (W);
         On_Scroll_Changed (W, Old, W.Scroll_Offset_Y);
         Emit_Scroll_Changed (W);
      end if;
   end Set_Scroll_Offset_Y;

   function Get_Scroll_Offset_Y (W : Widget'Class) return Pixel_Type is
   begin
      return W.Scroll_Offset_Y;
   end Get_Scroll_Offset_Y;

   procedure Scroll_By_Y (W : in out Widget'Class; Delta_Y : Pixel_Type) is
   begin
      Set_Scroll_Offset_Y (W, W.Scroll_Offset_Y + Delta_Y);
   end Scroll_By_Y;

   function Get_Scroll_Content_Height (W : Widget) return Pixel_Type is
   begin
      return W.Scroll_Content_H;
   end Get_Scroll_Content_Height;

   function Get_Scroll_Content_Height_W is
     new Wrap_Prim_Func (Pixel_Type, 0.0, Get_Scroll_Content_Height);
   function Get_Scroll_Content_Height (H : Widget_Handle) return Pixel_Type
     renames Get_Scroll_Content_Height_W;

   function Get_Scroll_Viewport_Height (H : Widget_Handle) return Pixel_Type is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      return (if Ptr = null then 0.0 else Ptr.Scroll_Viewport_H);
   end Get_Scroll_Viewport_Height;

   function Get_Scroll_Content_Width (W : Widget'Class) return Pixel_Type is
     (Pixel_Type'Max (W.Scroll_Viewport_W, W.Scroll_Content_W));

   function Get_Scroll_Content_Width_W is
     new Wrap_CW_Func (Pixel_Type, 0.0, Get_Scroll_Content_Width);
   function Get_Scroll_Content_Width (H : Widget_Handle) return Pixel_Type
     renames Get_Scroll_Content_Width_W;

   function Get_Scroll_Max_Offset_Y_W is
     new Wrap_CW_Func (Pixel_Type, 0.0, Get_Scroll_Max_Offset_Y);
   function Get_Scroll_Max_Offset_Y (H : Widget_Handle) return Pixel_Type
     renames Get_Scroll_Max_Offset_Y_W;

   --  Reaches the Scroll_Changed observers, so it borrows: an observer
   --  may destroy the widget that scrolled.
   procedure Set_Scroll_Offset_Y (H : Widget_Handle; Offset : Pixel_Type) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            Set_Scroll_Offset_Y (Pin.Ptr.all, Offset);
         end;
      end if;
   end Set_Scroll_Offset_Y;

   function Is_RTL (W : Widget'Class) return Boolean is
     (Ref (Get_Resolved_Part_Handle (W, Main_Part)).Direction = Dir_RTL);

   function Get_Scroll_Min_Offset_X (W : Widget'Class) return Pixel_Type is
     (if Is_Scroll_Enabled_X (W) and then Is_RTL (W)
      then Pixel_Type'Min (0.0, W.Scroll_Content_X)
      else 0.0);

   function Get_Scroll_Max_Offset_X (W : Widget'Class) return Pixel_Type is
     (if Is_Scroll_Enabled_X (W) and then not Is_RTL (W)
      then Pixel_Type'Max
             (0.0,
              W.Scroll_Content_X + W.Scroll_Content_W - W.Scroll_Viewport_W)
      else 0.0);

   procedure Clamp_Scroll_Offset_X (W : in out Widget'Class) is
   begin
      if W.Scroll_Offset_X /= 0.0 then
         W.Scroll_Offset_X :=
           Clamp (W.Scroll_Offset_X,
                  Get_Scroll_Min_Offset_X (W), Get_Scroll_Max_Offset_X (W));
      end if;
   end Clamp_Scroll_Offset_X;

   procedure Set_Scroll_Offset_X (W : in out Widget'Class; Offset : Pixel_Type)
   is
      Old : constant Pixel_Type := W.Scroll_Offset_X;
   begin
      W.Scroll_Offset_X := Offset;
      Clamp_Scroll_Offset_X (W);
      if W.Scroll_Offset_X /= Old then
         Update_Scrollbar_Geometry (W);
         Mark_Render_Dirty (W);
         Emit_Scroll_Changed (W);
      end if;
   end Set_Scroll_Offset_X;

   function Get_Scroll_Offset_X (W : Widget'Class) return Pixel_Type is
     (W.Scroll_Offset_X);

   procedure Scroll_By_X (W : in out Widget'Class; Delta_X : Pixel_Type) is
   begin
      Set_Scroll_Offset_X (W, W.Scroll_Offset_X + Delta_X);
   end Scroll_By_X;

   --  Reaches the Scroll_Changed observers, so it borrows, as the
   --  vertical one does.
   procedure Set_Scroll_Offset_X (H : Widget_Handle; Offset : Pixel_Type) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            Set_Scroll_Offset_X (Pin.Ptr.all, Offset);
         end;
      end if;
   end Set_Scroll_Offset_X;

   function Get_Scroll_Offset_X_W is
     new Wrap_CW_Func (Pixel_Type, 0.0, Get_Scroll_Offset_X);
   function Get_Scroll_Offset_X (H : Widget_Handle) return Pixel_Type
     renames Get_Scroll_Offset_X_W;

   function Get_Scroll_Min_Offset_X_W is
     new Wrap_CW_Func (Pixel_Type, 0.0, Get_Scroll_Min_Offset_X);
   function Get_Scroll_Min_Offset_X (H : Widget_Handle) return Pixel_Type
     renames Get_Scroll_Min_Offset_X_W;

   function Get_Scroll_Max_Offset_X_W is
     new Wrap_CW_Func (Pixel_Type, 0.0, Get_Scroll_Max_Offset_X);
   function Get_Scroll_Max_Offset_X (H : Widget_Handle) return Pixel_Type
     renames Get_Scroll_Max_Offset_X_W;

   --  The bar down reads its thickness from width and its knob's least
   --  length from min-height (or height); the bar across from height and
   --  min-width (or width). Down, the insets are the top and bottom edges
   --  and, at the outer edge, the right one, or the left right to left;
   --  across, the left and right edges and the bottom. A part of the bar
   --  across the sheet does not style takes its counterpart down's style
   --  and reads it as the bar down does, turned a quarter; track and knob
   --  each on their own.
   function Resolve_Bar_Metrics
     (W : Widget'Class; Across : Boolean) return Bar_Metrics
   is
      Content      : constant Rectangle := Get_Content_Box (W);
      Scroll_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle
               (W, (if Across then Scroll_X_Part else Scroll_Part))).all;
      Knob_Style   : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle
               (W, (if Across then Knob_X_Part else Knob_Part))).all;
      --  Each part read as written for a bar across, or as a bar down:
      --  down, and across where the part takes the bar down's style.
      As_Across : constant Boolean :=
        Across
        and then W.Part_Styles (Scroll_X_Part).Style /= Empty_Widget_Style;
      Knob_As_Across : constant Boolean :=
        Across
        and then W.Part_Styles (Knob_X_Part).Style /= Empty_Widget_Style;
      Cross_Len : constant Pixel_Type :=
        (if Across then Content.Height else Content.Width);
      Along_Len : constant Pixel_Type :=
        (if Across then Content.Width else Content.Height);
      Margin  : constant Edge_Pixels := Get_Margin_Px (Scroll_Style);
      Padding : constant Edge_Pixels := Get_Padding_Px (Scroll_Style);
      Result  : Bar_Metrics;

      type Side is (Left_Side, Top_Side, Right_Side, Bottom_Side);
      function Inset (S : Side) return Pixel_Type is
        (Pixel_Type'Max
           (0.0,
            (case S is
               when Left_Side   => Margin.Left + Padding.Left,
               when Top_Side    => Margin.Top + Padding.Top,
               when Right_Side  => Margin.Right + Padding.Right,
               when Bottom_Side => Margin.Bottom + Padding.Bottom)));

      function Px (S : Size_Value; Of_Len : Pixel_Type) return Pixel_Type is
        (Size_To_Px (S, Container_Size => Of_Len));

      --  Bar and knob thickness, and the knob's least length, as the
      --  sheet gives them for the way it is read.
      Bar_Size  : constant Size_Value :=
        (if As_Across then Scroll_Style.Height else Scroll_Style.Width);
      Knob_Size : constant Size_Value :=
        (if Knob_As_Across then Knob_Style.Height else Knob_Style.Width);
      Thick   : Pixel_Type := Px (Bar_Size, Cross_Len);
      Min_Len : Pixel_Type :=
        Px ((if Knob_As_Across then Knob_Style.Min_Width
             else Knob_Style.Min_Height),
            Along_Len);
      Knob_Thick : Pixel_Type;
   begin
      if Min_Len <= 0.0 then
         Min_Len :=
           Px ((if Knob_As_Across then Knob_Style.Width
                else Knob_Style.Height),
               Along_Len);
      end if;
      if As_Across then
         Result.Inset_Start := Inset (Left_Side);
         Result.Inset_End   := Inset (Right_Side);
         Result.Inset_Outer := Inset (Bottom_Side);
      else
         Result.Inset_Start := Inset (Top_Side);
         Result.Inset_End   := Inset (Bottom_Side);
         Result.Inset_Outer :=
           Inset (if not Across and then Is_RTL (W) then Left_Side
                  else Right_Side);
      end if;

      if Thick <= 0.0 then
         Thick := Px (Knob_Size, Cross_Len);
      end if;
      if Thick > 0.0 then
         Result.Thickness := Thick;
      end if;
      Knob_Thick := Px (Knob_Size, Result.Thickness);
      Result.Knob_Thickness :=
        (if Knob_Thick > 0.0 then Knob_Thick else Result.Thickness);
      if Min_Len > 0.0 then
         Result.Min_Knob := Min_Len;
      end if;
      return Result;
   end Resolve_Bar_Metrics;

   --  Whether a bar shows on the axis: always under overflow scroll, while
   --  there is something to scroll to under auto or a flag alone.
   function Wants_Bar (W : Widget'Class; Across : Boolean) return Boolean is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
   begin
      if Across then
         return Is_Scroll_Enabled_X (W)
           and then (Style.Overflow_X = Overflow_Scroll
                     or else Get_Scroll_Max_Offset_X (W)
                               > Get_Scroll_Min_Offset_X (W));
      else
         return Is_Scroll_Enabled_Y (W)
           and then (Style.Overflow_Y = Overflow_Scroll
                     or else Get_Scroll_Max_Offset_Y (W) > 0.0);
      end if;
   end Wants_Bar;

   --  Both bars overlay the content box: down at its inline end (the
   --  left right to left, as Blink and Gecko place it), across at its
   --  bottom. Where both show, each stops short of the other's band and
   --  the corner between them is left empty.
   procedure Update_Scrollbar_Geometry (W : in out Widget'Class) is
      Content : constant Rectangle := Get_Content_Box (W);
      Want_Y  : Boolean := False;
      Want_X  : Boolean := False;
      MY, MX  : Bar_Metrics;
      Band_Y  : Pixel_Type := 0.0;
      Band_X  : Pixel_Type := 0.0;
      RTL     : Boolean := False;

      --  A knob along a track of Track_Len: at least Min_Len, as long as
      --  the share of the content showing, placed by where the offset
      --  stands in its range.
      procedure Knob_Along
        (Track_Len, Min_Len, Share, Position : Pixel_Type;
         Length, Start : out Pixel_Type) is
      begin
         Length := Pixel_Type'Min
           (Track_Len, Pixel_Type'Max (Min_Len, Track_Len * Share));
         Start := (Track_Len - Length) * Position;
      end Knob_Along;
   begin
      W.Scroll_Track_Geom := (0.0, 0.0, 0.0, 0.0);
      W.Scroll_Knob_Geom := (0.0, 0.0, 0.0, 0.0);
      W.Scroll_Show_Bar := False;
      W.Scroll_X_Track_Geom := (0.0, 0.0, 0.0, 0.0);
      W.Scroll_X_Knob_Geom := (0.0, 0.0, 0.0, 0.0);
      W.Scroll_X_Show_Bar := False;

      if not Has_Visible_Area (Content) then
         return;
      end if;
      Want_Y := Wants_Bar (W, Across => False);
      Want_X := Wants_Bar (W, Across => True);
      if not Want_Y and then not Want_X then
         return;
      end if;
      RTL := Is_RTL (W);
      if Want_Y then
         MY := Resolve_Bar_Metrics (W, Across => False);
         Band_Y := MY.Thickness + MY.Inset_Outer;
      end if;
      if Want_X then
         MX := Resolve_Bar_Metrics (W, Across => True);
         Band_X := MX.Thickness + MX.Inset_Outer;
      end if;

      if Want_Y then
         declare
            Track_H : constant Pixel_Type :=
              Pixel_Type'Max
                (0.0, Content.Height - MY.Inset_Start - MY.Inset_End - Band_X);
            Max_Offset : constant Pixel_Type := Get_Scroll_Max_Offset_Y (W);
            Knob_W : constant Pixel_Type :=
              Pixel_Type'Min (MY.Thickness, MY.Knob_Thickness);
            Knob_H, Knob_Y : Pixel_Type;
         begin
            if Is_Visible_Px (Track_H) and then Is_Visible_Px (MY.Thickness) then
               W.Scroll_Track_Geom :=
                 (X      => (if RTL then Content.X + MY.Inset_Outer
                             else Content.X + Content.Width - MY.Thickness
                                  - MY.Inset_Outer),
                  Y      => Content.Y + MY.Inset_Start,
                  Width  => MY.Thickness,
                  Height => Track_H);
               Knob_Along
                 (Track_H, MY.Min_Knob,
                  Pixel_Type'Min
                    (1.0, W.Scroll_Viewport_H
                          / Pixel_Type'Max (1.0, Get_Scroll_Content_Height (W))),
                  (if Max_Offset > 0.0 then W.Scroll_Offset_Y / Max_Offset
                   else 0.0),
                  Knob_H, Knob_Y);
               W.Scroll_Knob_Geom :=
                 (X      => W.Scroll_Track_Geom.X
                              + (MY.Thickness - Knob_W) / 2.0,
                  Y      => W.Scroll_Track_Geom.Y + Knob_Y,
                  Width  => Knob_W,
                  Height => Knob_H);
               W.Scroll_Show_Bar := True;
            end if;
         end;
      end if;

      if Want_X then
         declare
            Track_W : constant Pixel_Type :=
              Pixel_Type'Max
                (0.0, Content.Width - MX.Inset_Start - MX.Inset_End
                        - (if W.Scroll_Show_Bar then Band_Y else 0.0));
            Lo : constant Pixel_Type := Get_Scroll_Min_Offset_X (W);
            Hi : constant Pixel_Type := Get_Scroll_Max_Offset_X (W);
            Knob_H : constant Pixel_Type :=
              Pixel_Type'Min (MX.Thickness, MX.Knob_Thickness);
            Knob_W, Knob_X : Pixel_Type;
         begin
            if Is_Visible_Px (Track_W) and then Is_Visible_Px (MX.Thickness) then
               W.Scroll_X_Track_Geom :=
                 (X      => Content.X + MX.Inset_Start
                              + (if RTL and then W.Scroll_Show_Bar
                                 then Band_Y else 0.0),
                  Y      => Content.Y + Content.Height - MX.Thickness
                              - MX.Inset_Outer,
                  Width  => Track_W,
                  Height => MX.Thickness);
               Knob_Along
                 (Track_W, MX.Min_Knob,
                  Pixel_Type'Min
                    (1.0, W.Scroll_Viewport_W
                          / Pixel_Type'Max (1.0, Get_Scroll_Content_Width (W))),
                  (if Hi > Lo then (W.Scroll_Offset_X - Lo) / (Hi - Lo)
                   else 0.0),
                  Knob_W, Knob_X);
               W.Scroll_X_Knob_Geom :=
                 (X      => W.Scroll_X_Track_Geom.X + Knob_X,
                  Y      => W.Scroll_X_Track_Geom.Y
                              + (MX.Thickness - Knob_H) / 2.0,
                  Width  => Knob_W,
                  Height => Knob_H);
               W.Scroll_X_Show_Bar := True;
            end if;
         end;
      end if;
   end Update_Scrollbar_Geometry;

   --  How far across the boxes under W reach (CSS Overflow 3, 2.2): each
   --  descendant's, down to one that clips across, whose own box bounds
   --  what it holds. Boxes alone: a preferred width is the unwrapped
   --  one, and taking it as a floor would reach past what is drawn.
   procedure Extend_Across
     (W : Widget'Class; Left, Right : in out Pixel_Type) is
   begin
      for Child of W.Children loop
         if Widget_Participates (Child.all) then
            Left  := Pixel_Type'Min (Left, Child.Geometry.X);
            Right := Pixel_Type'Max
              (Right, Child.Geometry.X + Child.Geometry.Width);
            if not Has_Flag (Child.all, Scrollable_X)
              and then not Overflow_Clips
                (Ref (Get_Resolved_Part_Handle (Child.all, Main_Part))
                   .Overflow_X)
            then
               Extend_Across (Child.all, Left, Right);
            end if;
         end if;
      end loop;
   end Extend_Across;

   procedure Update_Shared_Scroll_Layout (W : in out Widget'Class) is
      Content        : constant Rectangle := Get_Content_Box (W);
      Content_Bottom : Pixel_Type := Content.Y;
      Min_Top        : Pixel_Type := Content.Y;
      Has_Content    : Boolean := False;
      Max_Offset     : Pixel_Type;
   begin
      W.Scroll_Viewport_H := Pixel_Type'Max (0.0, Content.Height);
      W.Scroll_Viewport_W := Pixel_Type'Max (0.0, Content.Width);
      for Child of W.Children loop
         if Widget_Participates (Child.all) then
            declare
               G : constant Rectangle := Get_Geometry (Child.all);
               Pref : constant Size_2D := Get_Preferred_Size (Child.all);
               Effective_H : constant Pixel_Type := Pixel_Type'Max (G.Height, Pref.Height);
            begin
               Has_Content := True;
               Min_Top := Pixel_Type'Min (Min_Top, G.Y);
               Content_Bottom := Pixel_Type'Max (Content_Bottom, G.Y + Effective_H);
            end;
         end if;
      end loop;

      --  A widget without children may keep extents of its own (an HTML
      --  view, an editor); one whose children are gone has none left.
      if Has_Content then
         W.Scroll_Content_H := Pixel_Type'Max (W.Scroll_Viewport_H, Content_Bottom - Min_Top);
      elsif W.Scroll_From_Children then
         W.Scroll_Content_H := 0.0;
         W.Scroll_Content_X := 0.0;
         W.Scroll_Content_W := 0.0;
      end if;
      W.Scroll_From_Children := Has_Content;

      --  Only a box scrolling across has an extent to keep; it reaches
      --  past the content box on whichever side its content does.
      if not Is_Scroll_Enabled_X (W) then
         W.Scroll_Content_X := 0.0;
         W.Scroll_Content_W := 0.0;
      elsif Has_Content then
         declare
            Left  : Pixel_Type := Content.X;
            Right : Pixel_Type := Content.X + W.Scroll_Viewport_W;
         begin
            Extend_Across (W, Left, Right);
            W.Scroll_Content_X := Left - Content.X;
            W.Scroll_Content_W := Right - Left;
         end;
      end if;
      --  A box that grew, or stopped scrolling across, keeps no more of
      --  an offset than it can still show.
      Clamp_Scroll_Offset_X (W);
      if Get_Scroll_Max_Offset_X (W) <= Get_Scroll_Min_Offset_X (W) then
         W.Scroll_Dragging_X := False;
      end if;

      Clamp_Scroll_Offset (W);
      Max_Offset := Get_Scroll_Max_Offset_Y (W);
      if Max_Offset <= 0.0 then
         W.Scroll_Dragging := False;
      end if;

      Update_Scrollbar_Geometry (W);
   end Update_Shared_Scroll_Layout;

   ---------------------------------------------------------------------------
   --  Flags
   ---------------------------------------------------------------------------

   procedure Set_Flag (W : in out Widget'Class;
                       F : Widget_Flag;
                       Value : Boolean) is
   begin
      if W.Flags (F) = Value then
         return;
      end if;
      W.Flags (F) := Value;
      if F = Visible then
         Mark_Dirty (W);
      end if;
   end Set_Flag;

   procedure Set_Flag (H : Widget_Handle;
                       F : Widget_Flag;
                       Value : Boolean) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Flag (Ptr.all, F, Value);
      end if;
   end Set_Flag;

   function Has_Flag (W : Widget'Class; F : Widget_Flag) return Boolean is
   begin
      return W.Flags (F);
   end Has_Flag;

   function Has_Flag (H : Widget_Handle;
                      F : Widget_Flag) return Boolean is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Has_Flag (Ptr.all, F);
      end if;
      return False;
   end Has_Flag;

   procedure Connect_Context_Menu
     (W : in out Widget'Class; CB : Context_Menu_Callback)
   is
   begin
      W.Context_Menu_Sig.Connect (CB);
   end Connect_Context_Menu;

   function Connect_Context_Menu
     (W : in out Widget'Class; CB : Context_Menu_Callback)
      return Context_Menu_Signals.Connection_Id
   is
   begin
      return W.Context_Menu_Sig.Connect (CB);
   end Connect_Context_Menu;

   procedure Disconnect_Context_Menu
     (W : in out Widget'Class; Id : Context_Menu_Signals.Connection_Id)
   is
   begin
      W.Context_Menu_Sig.Disconnect (Id);
   end Disconnect_Context_Menu;

   function Has_Context_Menu (W : Widget'Class) return Boolean is
   begin
      return W.Context_Menu_Sig.Subscriber_Count > 0;
   end Has_Context_Menu;

   function Has_Context_Menu_W is
     new Wrap_CW_Func (Boolean, False, Has_Context_Menu);
   function Has_Context_Menu (H : Widget_Handle) return Boolean
     renames Has_Context_Menu_W;

   procedure Connect_Context_Menu
     (H : Widget_Handle; CB : Context_Menu_Callback)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Connect_Context_Menu (Ptr.all, CB);
      end if;
   end Connect_Context_Menu;

   function Show_Context_Menu
     (W    : in out Widget'Class;
      X, Y : Pixel_Type) return Boolean
   is
      H : constant Widget_Handle := Get_Handle (W);
   begin
      if W.Context_Menu_Sig.Subscriber_Count = 0 then
         return False;
      end if;

      declare
         procedure Call (CB : Context_Menu_Callback) is
         begin CB (H, X, Y); end Call;
         procedure Emit is new Context_Menu_Signals.For_Each (Call);
      begin
         Emit (W.Context_Menu_Sig);
      end;
      return True;
   end Show_Context_Menu;

   function Bubble_Context_Menu
     (Start : Widget_Handle;
      X, Y  : Pixel_Type) return Boolean
   is
      Node : Widget_Handle := Start;
   begin
      while Node /= Null_Handle loop
         begin
            declare
               R : constant Widget_Ref := Borrow (Node);
            begin
               if Show_Context_Menu (R.Ptr.all, X, Y) then
                  return True;
               end if;
               Node := Get_Parent_Handle (R.Ptr.all);
            end;
         exception
            when Constraint_Error =>
               Node := Null_Handle;
         end;
      end loop;

      return False;
   end Bubble_Context_Menu;

   ---------------------------------------------------------------------------
   --  Dirty/Update Tracking
   ---------------------------------------------------------------------------

   procedure Mark_Dirty (W : in out Widget'Class) is
   begin
      W.Dirty := True;
      W.Layout_Dirty := True;
      --  Whatever changed may be something a tick carries on, and this
      --  walk already reaches every ancestor a tick descends through.
      W.Ticks_Wanted := True;
      --  Bump content version so that the preferred-size cache detects
      --  content mutations (Set_Text, Add_Child, etc.) that don't
      --  affect Style_Version.  Propagates upward because a child's
      --  content change affects the parent's Measure_Content result.
      Bump_Content_Version (W);
      if W.Parent /= null then
         Mark_Dirty (W.Parent.all);
      end if;
   end Mark_Dirty;

   procedure Mark_Render_Dirty (W : in out Widget'Class) is
   begin
      W.Dirty := True;
      W.Ticks_Wanted := True;
      if W.Parent /= null then
         Mark_Render_Dirty (W.Parent.all);
      end if;
   end Mark_Render_Dirty;

   procedure Mark_Render_Dirty_W is new Wrap_CW_Proc (Mark_Render_Dirty);
   procedure Mark_Render_Dirty (H : Widget_Handle)
     renames Mark_Render_Dirty_W;

   procedure Request_Tick (W : in out Widget'Class) is
   begin
      W.Ticks_Wanted := True;
      if W.Parent /= null then
         Request_Tick (W.Parent.all);
      end if;
   end Request_Tick;
   procedure Request_Tick_W is new Wrap_CW_Proc (Request_Tick);
   procedure Request_Tick (H : Widget_Handle) renames Request_Tick_W;

   procedure Mark_Clean (W : in out Widget'Class) is
   begin
      W.Dirty := False;
   end Mark_Clean;

   function Is_Dirty (W : Widget'Class) return Boolean is
   begin
      return W.Dirty;
   end Is_Dirty;

   function Is_Layout_Dirty (W : Widget'Class) return Boolean is
   begin
      return W.Layout_Dirty;
   end Is_Layout_Dirty;

   function Is_Dirty_W is new Wrap_CW_Func (Boolean, False, Is_Dirty);
   function Is_Dirty (H : Widget_Handle) return Boolean renames Is_Dirty_W;

   function Is_Layout_Dirty_W is
     new Wrap_CW_Func (Boolean, False, Is_Layout_Dirty);
   function Is_Layout_Dirty (H : Widget_Handle) return Boolean
     renames Is_Layout_Dirty_W;

   ---------------------------------------------------------------------------
   --  Handle Overloads — Dispatching Methods
   ---------------------------------------------------------------------------

   procedure Render_Tree (H : Widget_Handle; Ctx : in out Render_Context) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         Render_Tree (Ptr.all, Ctx);
      end if;
   end Render_Tree;

   procedure Update_W is new Wrap_CW_Proc (Update);
   procedure Update (H : Widget_Handle) renames Update_W;

   --  Borrows: a tick may reach a callback that destroys the widget.
   procedure Tick_Animations (H : Widget_Handle; DT : Duration) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            Tick_Animations (Pin.Ptr.all, DT);
         end;
      end if;
   end Tick_Animations;

   function Get_Part_At (H : Widget_Handle;
                         X, Y : Pixel_Type) return Part_Kind is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         return Get_Part_At (Ptr.all, X, Y);
      end if;
      return Main_Part;
   end Get_Part_At;

   function Get_Scroll_Offset_Y_W is
     new Wrap_CW_Func (Pixel_Type, 0.0, Get_Scroll_Offset_Y);
   function Get_Scroll_Offset_Y (H : Widget_Handle) return Pixel_Type
     renames Get_Scroll_Offset_Y_W;

   --  Event dispatch reaches application callbacks, and a callback may
   --  destroy the widget it was handed.  Each of these entry points
   --  borrows for the length of the call so the widget cannot be
   --  reclaimed underneath the dispatch that is still running on it.

   function Handle_Scroll_Mouse_Down
     (H      : Widget_Handle;
      X, Y   : Pixel_Type;
      Button : Mouse_Button) return Boolean
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            return Handle_Scroll_Mouse_Down (Pin.Ptr.all, X, Y, Button);
         end;
      end if;
      return False;
   end Handle_Scroll_Mouse_Down;

   procedure Handle_Scroll_Mouse_Move
     (H    : Widget_Handle;
      X, Y : Pixel_Type)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            Handle_Scroll_Mouse_Move (Pin.Ptr.all, X, Y);
         end;
      end if;
   end Handle_Scroll_Mouse_Move;

   procedure Handle_Scroll_Mouse_Up
     (H      : Widget_Handle;
      Button : Mouse_Button)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            Handle_Scroll_Mouse_Up (Pin.Ptr.all, Button);
         end;
      end if;
   end Handle_Scroll_Mouse_Up;

   procedure On_Click_W is new Wrap_Prim_Proc (On_Click);
   procedure On_Click (H : Widget_Handle) renames On_Click_W;

   procedure On_Mouse_Down
     (H      : Widget_Handle;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            On_Mouse_Down (Pin.Ptr.all, X, Y, Button, Clicks);
         end;
      end if;
   end On_Mouse_Down;

   procedure On_Long_Press
     (H    : Widget_Handle;
      X, Y : Pixel_Type)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            On_Long_Press (Pin.Ptr.all, X, Y);
         end;
      end if;
   end On_Long_Press;

   procedure On_Mouse_Move
     (H    : Widget_Handle;
      X, Y : Pixel_Type)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            On_Mouse_Move (Pin.Ptr.all, X, Y);
         end;
      end if;
   end On_Mouse_Move;

   procedure On_Mouse_Up
     (H      : Widget_Handle;
      X, Y   : Pixel_Type;
      Button : Mouse_Button)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            On_Mouse_Up (Pin.Ptr.all, X, Y, Button);
         end;
      end if;
   end On_Mouse_Up;

   procedure On_Mouse_Wheel
     (H                : Widget_Handle;
      Delta_X, Delta_Y : Pixel_Type)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            On_Mouse_Wheel (Pin.Ptr.all, Delta_X, Delta_Y);
         end;
      end if;
   end On_Mouse_Wheel;

   procedure On_Key_Down
     (H        : Widget_Handle;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            On_Key_Down (Pin.Ptr.all, Scancode, Key_Mod, Repeat);
         end;
      end if;
   end On_Key_Down;

   procedure On_Key_Up
     (H        : Widget_Handle;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            On_Key_Up (Pin.Ptr.all, Scancode, Key_Mod, Repeat);
         end;
      end if;
   end On_Key_Up;

   procedure On_Text_Input (H : Widget_Handle; Text : String) is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (H);
         begin
            On_Text_Input (Pin.Ptr.all, Text);
         end;
      end if;
   end On_Text_Input;

   procedure On_Focus_Gained_W is new Wrap_Prim_Proc (On_Focus_Gained);
   procedure On_Focus_Gained (H : Widget_Handle) renames On_Focus_Gained_W;

   procedure On_Focus_Lost_W is new Wrap_Prim_Proc (On_Focus_Lost);
   procedure On_Focus_Lost (H : Widget_Handle) renames On_Focus_Lost_W;

   ---------------------------------------------------------------------------
   --  Event Handlers
   ---------------------------------------------------------------------------

    procedure On_State_Changed (W : in out Widget'Class;
                               S : Widget_State;
                               Active : Boolean) is
      pragma Unreferenced (S, Active);
   begin
      null;
   end On_State_Changed;

   procedure On_Geometry_Changed (W : in out Widget'Class) is
   begin
      Mark_Render_Dirty (W);
   end On_Geometry_Changed;

   --  The fields either path below has anything to change, so a
   --  widget holding none of them reaches Is_Scroll_Enabled_Y and the
   --  style it resolves for neither. Tick_Animations asks it too.
   function Has_Scroll_Work (W : Widget'Class) return Boolean is
     (W.Scroll_Dragging
      or else W.Scroll_Dragging_X
      or else W.Scroll_Velocity_Y /= 0.0
      or else W.Scroll_Velocity_X /= 0.0
      or else W.Part_States (Scroll_Part) (State_Pressed)
      or else W.Part_States (Knob_Part) (State_Pressed)
      or else W.Part_States (Scroll_X_Part) (State_Pressed)
      or else W.Part_States (Knob_X_Part) (State_Pressed));

   function Handle_Scroll_Mouse_Down
     (W      : in out Widget'Class;
      X, Y   : Pixel_Type;
      Button : Mouse_Button) return Boolean
   is
      Content : constant Rectangle := Get_Content_Box (W);
      Knob_Hit_Slop_Px : constant Pixel_Type := 4.0;
      Knob_Hit : Rectangle;
      Offset_Y : Pixel_Type;
   begin
      if Button /= Left_Button then
         return False;
      end if;

      --  Across, the same: the knob is grabbed, the track pages.
      if W.Scroll_X_Show_Bar
        and then Point_In_Rect (W.Scroll_X_Track_Geom, X, Y)
      then
         Knob_Hit :=
           (X      => W.Scroll_X_Knob_Geom.X - Knob_Hit_Slop_Px,
            Y      => W.Scroll_X_Knob_Geom.Y - Knob_Hit_Slop_Px,
            Width  => W.Scroll_X_Knob_Geom.Width + 2.0 * Knob_Hit_Slop_Px,
            Height => W.Scroll_X_Knob_Geom.Height + 2.0 * Knob_Hit_Slop_Px);
         if Point_In_Rect (Knob_Hit, X, Y) then
            W.Scroll_Dragging_X := True;
            W.Scroll_Drag_Offset_X :=
              Clamp (X - W.Scroll_X_Knob_Geom.X, 0.0,
                     Pixel_Type'Max (0.0, W.Scroll_X_Knob_Geom.Width));
            W.Scroll_Velocity_X := 0.0;
         else
            W.Scroll_Dragging_X := False;
            Scroll_By_X
              (W, (if X < W.Scroll_X_Knob_Geom.X then -0.9 else 0.9)
                    * Content.Width);
         end if;
         Mark_Render_Dirty (W);
         return True;
      end if;

      if not W.Scroll_Show_Bar then
         return False;
      end if;

      if not Point_In_Rect (W.Scroll_Track_Geom, X, Y) then
         return False;
      end if;

      Knob_Hit :=
        (X      => W.Scroll_Knob_Geom.X - Knob_Hit_Slop_Px,
         Y      => W.Scroll_Knob_Geom.Y - Knob_Hit_Slop_Px,
         Width  => W.Scroll_Knob_Geom.Width + 2.0 * Knob_Hit_Slop_Px,
         Height => W.Scroll_Knob_Geom.Height + 2.0 * Knob_Hit_Slop_Px);

      if Point_In_Rect (Knob_Hit, X, Y) then
         W.Scroll_Dragging := True;
         Offset_Y := Y - W.Scroll_Knob_Geom.Y;
         W.Scroll_Drag_Offset :=
           Clamp (Offset_Y, 0.0, Pixel_Type'Max (0.0, W.Scroll_Knob_Geom.Height));
         W.Scroll_Velocity_Y := 0.0;
      else
         --  Paging by the track is not a grab: whatever the knob was
         --  doing before this press, it is not being dragged now.
         W.Scroll_Dragging := False;
         if Y < W.Scroll_Knob_Geom.Y then
            Scroll_By_Y (W, -Content.Height * 0.9);
         else
            Scroll_By_Y (W, Content.Height * 0.9);
         end if;
      end if;

      Mark_Render_Dirty (W);
      return True;
   end Handle_Scroll_Mouse_Down;

   procedure Handle_Scroll_Mouse_Move
     (W    : in out Widget'Class;
      X, Y : Pixel_Type)
   is
      Travel      : Pixel_Type;
      Top_Y       : Pixel_Type;
      Max_Offset  : Pixel_Type;
      Ratio       : Pixel_Type;
      Prev_Offset : Pixel_Type;
   begin
      if W.Scroll_Dragging_X then
         if not W.Scroll_X_Show_Bar then
            W.Scroll_Dragging_X := False;
            return;
         end if;
         declare
            Lo : constant Pixel_Type := Get_Scroll_Min_Offset_X (W);
            Hi : constant Pixel_Type := Get_Scroll_Max_Offset_X (W);
            Left : Pixel_Type;
         begin
            Travel := Pixel_Type'Max
              (0.0, W.Scroll_X_Track_Geom.Width - W.Scroll_X_Knob_Geom.Width);
            if Travel <= 0.0 then
               return;
            end if;
            Left := Clamp (X - W.Scroll_Drag_Offset_X,
                           W.Scroll_X_Track_Geom.X,
                           W.Scroll_X_Track_Geom.X + Travel);
            Prev_Offset := W.Scroll_Offset_X;
            Set_Scroll_Offset_X
              (W, Lo + (Left - W.Scroll_X_Track_Geom.X) / Travel * (Hi - Lo));
            W.Scroll_Velocity_X :=
              (if Scroll_Inertia_Enabled
               then Clamp ((W.Scroll_Offset_X - Prev_Offset)
                             * Drag_Velocity_Scale,
                           -Max_Scroll_Speed, Max_Scroll_Speed)
               else 0.0);
         end;
         return;
      end if;

      if not W.Scroll_Dragging then
         return;
      end if;

      if not W.Scroll_Show_Bar then
         W.Scroll_Dragging := False;
         return;
      end if;

      Travel := Pixel_Type'Max (0.0, W.Scroll_Track_Geom.Height - W.Scroll_Knob_Geom.Height);
      if Travel <= 0.0 then
         Set_Scroll_Offset_Y (W, 0.0);
         return;
      end if;

      Top_Y := Clamp (Y - W.Scroll_Drag_Offset,
                      W.Scroll_Track_Geom.Y,
                      W.Scroll_Track_Geom.Y + Travel);
      Ratio := (Top_Y - W.Scroll_Track_Geom.Y) / Travel;
      Max_Offset := Get_Scroll_Max_Offset_Y (W);
      Prev_Offset := W.Scroll_Offset_Y;
      Set_Scroll_Offset_Y (W, Ratio * Max_Offset);
      if Scroll_Inertia_Enabled then
         W.Scroll_Velocity_Y :=
           Clamp ((W.Scroll_Offset_Y - Prev_Offset) * Drag_Velocity_Scale,
                  -Max_Scroll_Speed,
                  Max_Scroll_Speed);
      else
         W.Scroll_Velocity_Y := 0.0;
      end if;
   end Handle_Scroll_Mouse_Move;

   procedure Handle_Scroll_Mouse_Up
     (W      : in out Widget'Class;
      Button : Mouse_Button)
   is
   begin
      if Button = Left_Button
        and then (W.Scroll_Dragging or else W.Scroll_Dragging_X)
      then
         W.Scroll_Dragging := False;
         W.Scroll_Dragging_X := False;
         Mark_Render_Dirty (W);
      end if;
   end Handle_Scroll_Mouse_Up;

   function Wheel_Notch
     (Accum : in out Pixel_Type; Delta_Y : Pixel_Type) return Integer is
   begin
      if (Delta_Y > 0.0 and then Accum < 0.0)
        or else (Delta_Y < 0.0 and then Accum > 0.0)
      then
         Accum := 0.0;
      end if;
      Accum := Accum + Delta_Y;
      if abs Accum < 1.0 then
         return 0;
      end if;
      return Notch : constant Integer := (if Accum > 0.0 then 1 else -1) do
         Accum := Accum - Pixel_Type'Truncation (Accum);
      end return;
   end Wheel_Notch;

   --  A notch moves the offset by a step and, with inertia, leaves a
   --  speed behind. Across, positive is right; down, positive is up.
   procedure Handle_Scroll_Mouse_Wheel
     (W                : in out Widget'Class;
      Delta_X, Delta_Y : Pixel_Type)
   is
   begin
      if Delta_X /= 0.0 and then Is_Scroll_Enabled_X (W) then
         Set_Scroll_Offset_X (W, W.Scroll_Offset_X + Delta_X * Wheel_Step_Px);
         W.Scroll_Velocity_X :=
           (if Scroll_Inertia_Enabled
            then Clamp (W.Scroll_Velocity_X + Delta_X * Wheel_Impulse_Px_S,
                        -Max_Scroll_Speed, Max_Scroll_Speed)
            else 0.0);
         if Has_Scroll_Work (W) then
            Request_Tick (W);
         end if;
      end if;

      if Delta_Y = 0.0 or else not Is_Scroll_Enabled_Y (W) then
         return;
      end if;

      Set_Scroll_Offset_Y (W, W.Scroll_Offset_Y - (Delta_Y * Wheel_Step_Px));
      if Scroll_Inertia_Enabled then
         W.Scroll_Velocity_Y :=
           Clamp (W.Scroll_Velocity_Y - (Delta_Y * Wheel_Impulse_Px_S),
                  -Max_Scroll_Speed,
                  Max_Scroll_Speed);
      else
         W.Scroll_Velocity_Y := 0.0;
      end if;

      --  A wheel against the end of the travel moves no offset and so
      --  marks nothing dirty, and still leaves a speed to spend.
      if Has_Scroll_Work (W) then
         Request_Tick (W);
      end if;
   end Handle_Scroll_Mouse_Wheel;

   --  Momentum across, by the rule the vertical one follows: friction
   --  slows it, an end of the travel or a step too small to move stops
   --  it.
   procedure Coast_X (W : in out Widget'Class; DT : Float) is
   begin
      if not Scroll_Inertia_Enabled
        or else abs W.Scroll_Velocity_X <= Velocity_Epsilon
        or else not Is_Scroll_Enabled_X (W)
      then
         W.Scroll_Velocity_X := 0.0;
         return;
      end if;

      --  Captured, because the observers Set_Scroll_Offset_X reaches may
      --  change what the widget holds.
      declare
         Old : constant Pixel_Type := W.Scroll_Offset_X;
         Lo  : constant Pixel_Type := Get_Scroll_Min_Offset_X (W);
         Hi  : constant Pixel_Type := Get_Scroll_Max_Offset_X (W);
      begin
         Set_Scroll_Offset_X
           (W, Old + W.Scroll_Velocity_X * Pixel_Type (DT));
         if (W.Scroll_Offset_X = Lo and then W.Scroll_Velocity_X < 0.0)
           or else (W.Scroll_Offset_X = Hi and then W.Scroll_Velocity_X > 0.0)
         then
            W.Scroll_Velocity_X := 0.0;
         else
            W.Scroll_Velocity_X :=
              W.Scroll_Velocity_X * Pixel_Type (Exp (-Momentum_Friction * DT));
         end if;
         if abs W.Scroll_Velocity_X < Velocity_Epsilon
           or else W.Scroll_Offset_X = Old
         then
            W.Scroll_Velocity_X := 0.0;
         end if;
      end;
   end Coast_X;

   procedure Tick_Scroll_Animations (W : in out Widget'Class; DT : Duration) is
      DT_Float   : constant Float := Float (DT);
      Old_Offset : Pixel_Type;
      Fast       : Boolean;
   begin
      if not Has_Scroll_Work (W) then
         return;
      end if;

      --  Across: a drag the sheet no longer allows ends, momentum
      --  coasts once the knob is let go, and the bar looks pressed
      --  while either moves it fast.
      if W.Scroll_Dragging_X and then not Is_Scroll_Enabled_X (W) then
         W.Scroll_Dragging_X := False;
      end if;
      if W.Scroll_Velocity_X /= 0.0 and then not W.Scroll_Dragging_X then
         Coast_X (W, DT_Float);
      end if;
      declare
         Fast_X : constant Boolean :=
           W.Scroll_Dragging_X
           or else (Scroll_Inertia_Enabled
                    and then abs W.Scroll_Velocity_X >= Launch_Threshold);
      begin
         Set_Part_State (W, Scroll_X_Part, State_Pressed, Fast_X);
         Set_Part_State (W, Knob_X_Part, State_Pressed, Fast_X);
      end;

      if not Is_Scroll_Enabled_Y (W) then
         if W.Scroll_Dragging or else W.Scroll_Velocity_Y /= 0.0 then
            W.Scroll_Dragging := False;
            W.Scroll_Velocity_Y := 0.0;
            Set_Part_State (W, Scroll_Part, State_Pressed, False);
            Set_Part_State (W, Knob_Part, State_Pressed, False);
         end if;
         return;
      end if;

      if not Scroll_Inertia_Enabled then
         W.Scroll_Velocity_Y := 0.0;
      elsif not W.Scroll_Dragging then
         if abs W.Scroll_Velocity_Y > Velocity_Epsilon then
            --  Captured, because Set_Scroll_Offset_Y below reaches the
            --  Scroll_Changed observers and an observer is free to
            --  change what the widget holds.
            declare
               Max_Offset : constant Pixel_Type := Get_Scroll_Max_Offset_Y (W);
            begin
               Old_Offset := W.Scroll_Offset_Y;
               Set_Scroll_Offset_Y (W, W.Scroll_Offset_Y + W.Scroll_Velocity_Y * Pixel_Type (DT_Float));

               if (W.Scroll_Offset_Y = 0.0 and then W.Scroll_Velocity_Y < 0.0)
                 or else (W.Scroll_Offset_Y = Max_Offset and then W.Scroll_Velocity_Y > 0.0)
               then
                  W.Scroll_Velocity_Y := 0.0;
               else
                  W.Scroll_Velocity_Y :=
                    W.Scroll_Velocity_Y * Pixel_Type (Exp (-Momentum_Friction * DT_Float));
               end if;

               if abs W.Scroll_Velocity_Y < Velocity_Epsilon
                 or else W.Scroll_Offset_Y = Old_Offset
               then
                  W.Scroll_Velocity_Y := 0.0;
               end if;
            end;
         else
            --  The rule the branch above ends on, applied to a
            --  velocity that starts here: this much is at rest. A drag
            --  whose last step is a fraction of a pixel leaves exactly
            --  this, and the guard at the top can only answer for a
            --  widget once something says so.
            W.Scroll_Velocity_Y := 0.0;
         end if;
      end if;

      Fast := W.Scroll_Dragging
        or else (Scroll_Inertia_Enabled and then abs W.Scroll_Velocity_Y >= Launch_Threshold);
      Set_Part_State (W, Scroll_Part, State_Pressed, Fast);
      Set_Part_State (W, Knob_Part, State_Pressed, Fast);
   end Tick_Scroll_Animations;

   procedure Set_Scroll_Velocity_Y (H : Widget_Handle; Velocity : Pixel_Type)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr = null then
         return;
      end if;
      Ptr.Scroll_Velocity_Y :=
        (if Scroll_Inertia_Enabled and then Is_Scroll_Enabled_Y (Ptr.all)
         then Clamp (Velocity, -Max_Scroll_Speed, Max_Scroll_Speed)
         else 0.0);
      if Has_Scroll_Work (Ptr.all) then
         Request_Tick (Ptr.all);
      end if;
   end Set_Scroll_Velocity_Y;

   procedure Set_Scroll_Velocity_X (H : Widget_Handle; Velocity : Pixel_Type)
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      if Ptr = null then
         return;
      end if;
      Ptr.Scroll_Velocity_X :=
        (if Scroll_Inertia_Enabled and then Is_Scroll_Enabled_X (Ptr.all)
         then Clamp (Velocity, -Max_Scroll_Speed, Max_Scroll_Speed)
         else 0.0);
      if Has_Scroll_Work (Ptr.all) then
         Request_Tick (Ptr.all);
      end if;
   end Set_Scroll_Velocity_X;

   function Get_Scroll_Velocity_X (H : Widget_Handle) return Pixel_Type is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      return (if Ptr = null then 0.0 else Ptr.Scroll_Velocity_X);
   end Get_Scroll_Velocity_X;

   function Get_Scroll_Velocity_Y (H : Widget_Handle) return Pixel_Type is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      return (if Ptr = null then 0.0 else Ptr.Scroll_Velocity_Y);
   end Get_Scroll_Velocity_Y;

   function Takes_Key
     (W        : Widget;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod) return Boolean
   is
      pragma Unreferenced (W, Scancode, Key_Mod);
   begin
      return False;
   end Takes_Key;

   function Takes_Key
     (H        : Widget_Handle;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod) return Boolean
   is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      return Ptr /= null and then Takes_Key (Ptr.all, Scancode, Key_Mod);
   end Takes_Key;

   function Selects_Word_On_Long_Press (H : Widget_Handle) return Boolean is
      Ptr : constant Widget_Access := Resolve_Handle (H);
   begin
      return Ptr /= null and then Selects_Word_On_Long_Press (Ptr.all);
   end Selects_Word_On_Long_Press;

   procedure Set_Scroll_Inertia_Enabled (Enabled : Boolean := True) is
   begin
      Scroll_Inertia_Enabled := Enabled;
   end Set_Scroll_Inertia_Enabled;

   function Get_Scroll_Inertia_Enabled return Boolean is
   begin
      return Scroll_Inertia_Enabled;
   end Get_Scroll_Inertia_Enabled;

   procedure Set_Debug_Layout_Overlay_Enabled (Enabled : Boolean := True) is
   begin
      Debug_Layout_Overlay_Enabled := Enabled;
   end Set_Debug_Layout_Overlay_Enabled;

   function Get_Debug_Layout_Overlay_Enabled return Boolean is
   begin
      return Debug_Layout_Overlay_Enabled;
   end Get_Debug_Layout_Overlay_Enabled;

   procedure On_Mouse_Down
     (W      : in out Widget;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1)
   is
      pragma Unreferenced (Clicks);
   begin
      if Handle_Scroll_Mouse_Down (W, X, Y, Button) then
         return;
      end if;
   end On_Mouse_Down;

   procedure On_Long_Press
     (W    : in out Widget;
      X, Y : Pixel_Type)
   is
   begin
      On_Mouse_Down (Widget'Class (W), X, Y, Left_Button, Clicks => 2);
   end On_Long_Press;

   procedure On_Mouse_Move
     (W    : in out Widget;
      X, Y : Pixel_Type)
   is
   begin
      Handle_Scroll_Mouse_Move (W, X, Y);
   end On_Mouse_Move;

   procedure On_Mouse_Up
     (W      : in out Widget;
      X, Y   : Pixel_Type;
      Button : Mouse_Button)
   is
      pragma Unreferenced (X, Y);
   begin
      Handle_Scroll_Mouse_Up (W, Button);
   end On_Mouse_Up;

   procedure On_Mouse_Wheel
     (W                : in out Widget;
      Delta_X, Delta_Y : Pixel_Type)
   is
   begin
      Handle_Scroll_Mouse_Wheel (W, Delta_X, Delta_Y);
   end On_Mouse_Wheel;

   procedure On_Tick (W : in out Widget; DT : Duration) is
   begin
      Tick_Scroll_Animations (W, DT);
   end On_Tick;


   ---------------------------------------------------------------------------
   --  Item Creation Helpers
   ---------------------------------------------------------------------------

   function Make_Panel (Part : Part_Kind;
                        Geometry : Rectangle;
                        Z_Order : Natural := 0) return Item is
   begin
      return (Kind           => Panel_Item,
              Geometry       => Geometry,
              Part           => Part,
              Z_Order        => Z_Order,
              Computed_Style => Default_Handle,
              others         => <>);
   end Make_Panel;

   function Make_Text (Part : Part_Kind;
                       Geometry : Rectangle;
                       Content : String;
                       Z_Order : Natural := 0) return Item is
   begin
      return (Kind           => Text_Item,
              Geometry       => Geometry,
              Part           => Part,
              Z_Order        => Z_Order,
              Computed_Style => Default_Handle,
              Text_Content   => To_Unbounded_String (Content),
              others         => <>);
   end Make_Text;

   function Make_Image (Part : Part_Kind;
                        Geometry : Rectangle;
                        Source : Image_Handle;
                        Z_Order : Natural := 0;
                        Is_Background : Boolean := False) return Item is
   begin
      return (Kind           => Image_Item,
              Geometry       => Geometry,
              Part           => Part,
              Z_Order        => Z_Order,
              Computed_Style => Default_Handle,
              Image_Source   => Source,
              Is_Background  => Is_Background,
              others         => <>);
   end Make_Image;

   ---------------------------------------------------------------------------
   --  Color Conversion Helpers
   ---------------------------------------------------------------------------

   procedure CSS_Color_To_SDL
      (C : Color_Value;
       R, G, B, A : out Adi.SDL.Uint8)
   is
      Rn, Gn, Bn : Natural := 0;
      An         : Float := 1.0;
   begin
      Normalize_Color (C, Rn, Gn, Bn, An);
      R := Uint8 (Rn);
      G := Uint8 (Gn);
      B := Uint8 (Bn);
      A := Uint8 (An * 255.0);
   end CSS_Color_To_SDL;

   function CSS_Color_To_SDL_F
     (C : Color_Value; Opacity : Float) return SDL_FColor
   is
      Rn, Gn, Bn : Natural := 0;
      An         : Float   := 1.0;
   begin
      Normalize_Color (C, Rn, Gn, Bn, An);
      return (r => Float (Rn) / 255.0,
              g => Float (Gn) / 255.0,
              b => Float (Bn) / 255.0,
              a => An * Opacity);
   end CSS_Color_To_SDL_F;

   ---------------------------------------------------------------------------
   --  SDL3 Rendering
   ---------------------------------------------------------------------------

   function Is_Visible_FRect (R : SDL_FRect) return Boolean is
   begin
      return Is_Visible_Px (Pixel_Type (R.w))
        and then Is_Visible_Px (Pixel_Type (R.h));
   end Is_Visible_FRect;

   function Half_Min_Dimension_Non_Neg (R : SDL_FRect) return Float is
   begin
      return Float'Max (0.0, Float'Min (R.w, R.h) / 2.0);
   end Half_Min_Dimension_Non_Neg;

   function Clamp_Radius_To_Max (Radius, Max_Dim : Float) return Float is
   begin
      return Float'Min (Float'Max (0.0, Radius), Max_Dim);
   end Clamp_Radius_To_Max;

   function Clamp_Corner_Radii_To_Max
     (Radii   : Corner_Pixels;
      Max_Dim : Float) return Corner_Pixels
   is
   begin
      return
        (Top_Left     => Clamp_Radius_To_Max (Radii.Top_Left, Max_Dim),
         Top_Right    => Clamp_Radius_To_Max (Radii.Top_Right, Max_Dim),
         Bottom_Right => Clamp_Radius_To_Max (Radii.Bottom_Right, Max_Dim),
         Bottom_Left  => Clamp_Radius_To_Max (Radii.Bottom_Left, Max_Dim));
   end Clamp_Corner_Radii_To_Max;

   function Safe_Floor_To_Natural (V : Float) return Natural is
     (Natural'Max (0, Device_Floor (V)));

   --  An outline's width or offset in pixels, as its amount reads.
   function Outline_Px (L : Length_Value) return Float is
     (Clamp_Length (Adi.CSS_Calc.Plain_Amount (L)));

   function Segments_For_Radius (Radius : Float) return Positive is
   begin
      return Positive'Min
        (Max_Corner_Segments,
         Positive'Max (8, Safe_Floor_To_Natural (Radius * 0.5) + 1));
   end Segments_For_Radius;

   type RGBA_8 is record
      R, G, B, A : Uint8 := 0;
   end record;

   type FRect_Array is array (Positive range <>) of aliased SDL_FRect;

   --  Fills Rects, which do not overlap unless C is opaque. It sets the
   --  blend mode as it sets the colour, so nothing depends on what the
   --  drawing before left: NONE for an opaque colour, the same pixels and
   --  the faster fill. A transparent one draws nothing.
   procedure Fill_Rects
     (Renderer : SDL_Renderer_Ptr; Rects : FRect_Array; C : RGBA_8) is
   begin
      if C.A = 0 or else Rects'Length = 0 then
         return;
      end if;
      SDL_Assert (SDL_SetRenderDrawBlendMode
                    (Renderer,
                     (if C.A = 255 then SDL_BLENDMODE_NONE
                      else SDL_BLENDMODE_BLEND)),
                  "SDL_SetRenderDrawBlendMode");
      SDL_Assert (SDL_SetRenderDrawColor (Renderer, C.R, C.G, C.B, C.A),
                  "SDL_SetRenderDrawColor");
      SDL_Assert (SDL_RenderFillRects
                    (Renderer, Rects (Rects'First)'Access, Rects'Length),
                  "SDL_RenderFillRects");
   end Fill_Rects;

   procedure Render_Rounded_Rect
      (Renderer      : SDL_Renderer_Ptr;
       Rect          : SDL_FRect;
       Corner_Radius : Float;
       R, G, B, A    : Uint8;
       Min_Segments  : Natural := 0)
   is
      Max_Radius : constant Float := Half_Min_Dimension_Non_Neg (Rect);
      Rad : constant Float :=
         Clamp_Radius_To_Max (Corner_Radius, Max_Radius);

      Num_Seg : constant Positive :=
         Positive'Max (Segments_For_Radius (Rad),
                       (if Min_Segments > 0 then Min_Segments else 1));

      --  Vertex/index counts:
      --  Center rect:  4 vertices, 6 indices
      --  4 edge rects: 4*4=16 vertices, 4*6=24 indices
      --  4 corners:    4*(Num_Seg+1) vertices at rim + shared center = 4*(Num_Seg+2)
      --                4*Num_Seg*3 indices
      Total_Verts   : constant Natural :=
         4 + 16 + 4 * (Num_Seg + 2);
      Total_Indices : constant Natural :=
         6 + 24 + 4 * Num_Seg * 3;

      Verts : SDL_Vertex_Array (0 .. Total_Verts - 1);
      Idxs  : Int_Array (0 .. Total_Indices - 1);

      VI : Natural := 0;
      II : Natural := 0;

      FC : constant SDL_FColor :=
         (r => Float (R) / 255.0,
          g => Float (G) / 255.0,
          b => Float (B) / 255.0,
          a => Float (A) / 255.0);

      Zero_TC : constant SDL_FPoint := (x => 0.0, y => 0.0);

      procedure Add_Vertex (X, Y : Float) is
      begin
         Verts (VI) := (position  => (x => X, y => Y),
                        color     => FC,
                        tex_coord => Zero_TC);
         VI := VI + 1;
      end Add_Vertex;

      procedure Add_Triangle (A, B, C : Natural) is
      begin
         Idxs (II)     := int (A);
         Idxs (II + 1) := int (B);
         Idxs (II + 2) := int (C);
         II := II + 3;
      end Add_Triangle;

      procedure Add_Rect (X1, Y1, X2, Y2 : Float) is
         Base : constant Natural := VI;
      begin
         Add_Vertex (X1, Y1);
         Add_Vertex (X2, Y1);
         Add_Vertex (X2, Y2);
         Add_Vertex (X1, Y2);
         Add_Triangle (Base, Base + 1, Base + 2);
         Add_Triangle (Base, Base + 2, Base + 3);
      end Add_Rect;

      procedure Add_Corner_Fan
         (Cx, Cy : Float;
          Start_Angle : Float)
      is
         Center_Idx : constant Natural := VI;
         Step       : constant Float := Ada.Numerics.Pi / 2.0 / Float (Num_Seg);
      begin
         Add_Vertex (Cx, Cy);

         for I in 0 .. Num_Seg loop
            declare
               Angle : constant Float := Start_Angle + Float (I) * Step;
            begin
               Add_Vertex (Cx + Rad * Cos (Angle), Cy + Rad * Sin (Angle));
            end;
         end loop;

         for I in 0 .. Num_Seg - 1 loop
            Add_Triangle (Center_Idx, Center_Idx + 1 + I, Center_Idx + 2 + I);
         end loop;
      end Add_Corner_Fan;

      X0 : constant Float := Rect.x;
      Y0 : constant Float := Rect.y;
      X1 : constant Float := Rect.x + Rect.w;
      Y1 : constant Float := Rect.y + Rect.h;

      Unused : Adi.SDL.C_bool;
   begin
      if not Is_Visible_FRect (Rect) then
         return;
      end if;

      if Rad < 1.0 then
         Fill_Rects (Renderer, [Rect], (R, G, B, A));
         return;
      end if;

      Add_Rect (X0 + Rad, Y0 + Rad, X1 - Rad, Y1 - Rad);

      Add_Rect (X0 + Rad, Y0, X1 - Rad, Y0 + Rad);
      Add_Rect (X0 + Rad, Y1 - Rad, X1 - Rad, Y1);
      Add_Rect (X0, Y0 + Rad, X0 + Rad, Y1 - Rad);
      Add_Rect (X1 - Rad, Y0 + Rad, X1, Y1 - Rad);

      --  Corner fans (angles in standard math convention, Y-down)
      --  Top-left corner: arc from PI to 3*PI/2
      Add_Corner_Fan (X0 + Rad, Y0 + Rad, Ada.Numerics.Pi);
      --  Top-right corner: arc from 3*PI/2 to 2*PI
      Add_Corner_Fan (X1 - Rad, Y0 + Rad, 3.0 * Ada.Numerics.Pi / 2.0);
      --  Bottom-right corner: arc from 0 to PI/2
      Add_Corner_Fan (X1 - Rad, Y1 - Rad, 0.0);
      --  Bottom-left corner: arc from PI/2 to PI
      Add_Corner_Fan (X0 + Rad, Y1 - Rad, Ada.Numerics.Pi / 2.0);

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");

      Unused := SDL_RenderGeometry
         (Renderer     => Renderer,
          Texture      => null,
          Vertices     => Verts (0)'Access,
          Num_Vertices => int (VI),
          Indices      => Idxs (0)'Access,
          Num_Indices  => int (II));
   end Render_Rounded_Rect;

   --  Rounded rectangle with per-corner radii using center-fan triangulation.
   --  The outline is built from 4 arcs (one per corner) and filled with
   --  triangles fanning from the rectangle center.  Corners with radius 0
   --  collapse to a single point, producing degenerate (zero-area) triangles
   --  that are harmlessly discarded by the GPU.

   procedure Render_Rounded_Rect
      (Renderer : SDL_Renderer_Ptr;
       Rect     : SDL_FRect;
       Radii    : Corner_Pixels;
       R, G, B, A : Uint8;
       Min_Segments : Natural := 0)
   is
      Max_Dim : constant Float := Half_Min_Dimension_Non_Neg (Rect);
      Clamped_Radii : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Radii, Max_Dim);
      R_TL : constant Float := Clamped_Radii.Top_Left;
      R_TR : constant Float := Clamped_Radii.Top_Right;
      R_BR : constant Float := Clamped_Radii.Bottom_Right;
      R_BL : constant Float := Clamped_Radii.Bottom_Left;

      Max_R : constant Float :=
         Float'Max (Float'Max (R_TL, R_TR), Float'Max (R_BR, R_BL));

      Num_Seg : constant Positive :=
         Positive'Max (Segments_For_Radius (Max_R),
                       (if Min_Segments > 0 then Min_Segments else 1));

      --  Outline: 4 arcs of (Num_Seg + 1) points each
      --  + 1 center vertex for fan triangulation
      N_Outline     : constant Natural := 4 * (Num_Seg + 1);
      Total_Verts   : constant Natural := N_Outline + 1;
      Total_Indices : constant Natural := N_Outline * 3;

      Verts : SDL_Vertex_Array (0 .. Total_Verts - 1);
      Idxs  : Int_Array (0 .. Total_Indices - 1);

      VI : Natural := 0;
      II : Natural := 0;

      FC : constant SDL_FColor :=
         (r => Float (R) / 255.0,
          g => Float (G) / 255.0,
          b => Float (B) / 255.0,
          a => Float (A) / 255.0);

      Zero_TC : constant SDL_FPoint := (x => 0.0, y => 0.0);

      procedure Add_Vertex (X, Y : Float) is
      begin
         Verts (VI) := (position  => (x => X, y => Y),
                        color     => FC,
                        tex_coord => Zero_TC);
         VI := VI + 1;
      end Add_Vertex;

      procedure Add_Triangle (IA, IB, IC : Natural) is
      begin
         Idxs (II)     := int (IA);
         Idxs (II + 1) := int (IB);
         Idxs (II + 2) := int (IC);
         II := II + 3;
      end Add_Triangle;

      X0 : constant Float := Rect.x;
      Y0 : constant Float := Rect.y;
      X1 : constant Float := Rect.x + Rect.w;
      Y1 : constant Float := Rect.y + Rect.h;

      Center_Idx    : Natural;
      First_Outline : Natural;
      Step : constant Float := Ada.Numerics.Pi / 2.0 / Float (Num_Seg);
      Unused : Adi.SDL.C_bool;
   begin
      if not Is_Visible_FRect (Rect) then
         return;
      end if;

      if Max_R < 1.0 then
         Fill_Rects (Renderer, [Rect], (R, G, B, A));
         return;
      end if;

      Center_Idx := VI;
      Add_Vertex ((X0 + X1) / 2.0, (Y0 + Y1) / 2.0);

      First_Outline := VI;

      --  Top-left arc: center (X0+R_TL, Y0+R_TL), from PI to 3*PI/2
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               Ada.Numerics.Pi + Float (I) * Step;
         begin
            Add_Vertex (X0 + R_TL + R_TL * Cos (Angle),
                        Y0 + R_TL + R_TL * Sin (Angle));
         end;
      end loop;

      --  Top-right arc: center (X1-R_TR, Y0+R_TR), from 3*PI/2 to 2*PI
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               3.0 * Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Vertex (X1 - R_TR + R_TR * Cos (Angle),
                        Y0 + R_TR + R_TR * Sin (Angle));
         end;
      end loop;

      --  Bottom-right arc: center (X1-R_BR, Y1-R_BR), from 0 to PI/2
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Float (I) * Step;
         begin
            Add_Vertex (X1 - R_BR + R_BR * Cos (Angle),
                        Y1 - R_BR + R_BR * Sin (Angle));
         end;
      end loop;

      --  Bottom-left arc: center (X0+R_BL, Y1-R_BL), from PI/2 to PI
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Vertex (X0 + R_BL + R_BL * Cos (Angle),
                        Y1 - R_BL + R_BL * Sin (Angle));
         end;
      end loop;

      for I in 0 .. N_Outline - 1 loop
         declare
            Next_I : constant Natural := (I + 1) mod N_Outline;
         begin
            Add_Triangle (Center_Idx,
                          First_Outline + I,
                          First_Outline + Next_I);
         end;
      end loop;

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");

      Unused := SDL_RenderGeometry
         (Renderer     => Renderer,
          Texture      => null,
          Vertices     => Verts (0)'Access,
          Num_Vertices => int (VI),
          Indices      => Idxs (0)'Access,
          Num_Indices  => int (II));
   end Render_Rounded_Rect;

   procedure Render_Rounded_Border_Ring
      (Renderer       : SDL_Renderer_Ptr;
       Outer_Rect     : SDL_FRect;
       Inner_Rect     : SDL_FRect;
       Outer_Radii    : Corner_Pixels;
       Inner_Radii    : Corner_Pixels;
       R, G, B, A     : Uint8;
       Min_Segments   : Natural := 0)
   is
      Max_Dim_O : constant Float := Half_Min_Dimension_Non_Neg (Outer_Rect);
      Clamped_Outer : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Outer_Radii, Max_Dim_O);
      O_TL : constant Float := Clamped_Outer.Top_Left;
      O_TR : constant Float := Clamped_Outer.Top_Right;
      O_BR : constant Float := Clamped_Outer.Bottom_Right;
      O_BL : constant Float := Clamped_Outer.Bottom_Left;

      Max_Dim_I : constant Float := Half_Min_Dimension_Non_Neg (Inner_Rect);
      Clamped_Inner : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Inner_Radii, Max_Dim_I);
      I_TL : constant Float := Clamped_Inner.Top_Left;
      I_TR : constant Float := Clamped_Inner.Top_Right;
      I_BR : constant Float := Clamped_Inner.Bottom_Right;
      I_BL : constant Float := Clamped_Inner.Bottom_Left;

      Max_R : constant Float :=
         Float'Max (Float'Max (O_TL, O_TR), Float'Max (O_BR, O_BL));

      Num_Seg : constant Positive :=
         Positive'Max (Segments_For_Radius (Max_R),
                       (if Min_Segments > 0 then Min_Segments else 1));

      --  Two outlines (outer + inner), each with 4*(Num_Seg+1) points
      N_Outline     : constant Natural := 4 * (Num_Seg + 1);
      Total_Verts   : constant Natural := 2 * N_Outline;
      Total_Indices : constant Natural := N_Outline * 6;  --  2 triangles per segment

      Verts : SDL_Vertex_Array (0 .. Total_Verts - 1);
      Idxs  : Int_Array (0 .. Total_Indices - 1);

      VI : Natural := 0;
      II : Natural := 0;

      FC : constant SDL_FColor :=
         (r => Float (R) / 255.0,
          g => Float (G) / 255.0,
          b => Float (B) / 255.0,
          a => Float (A) / 255.0);

      Zero_TC : constant SDL_FPoint := (x => 0.0, y => 0.0);

      procedure Add_Vertex (X, Y : Float) is
      begin
         Verts (VI) := (position  => (x => X, y => Y),
                        color     => FC,
                        tex_coord => Zero_TC);
         VI := VI + 1;
      end Add_Vertex;

      procedure Add_Triangle (IA, IB, IC : Natural) is
      begin
         Idxs (II)     := int (IA);
         Idxs (II + 1) := int (IB);
         Idxs (II + 2) := int (IC);
         II := II + 3;
      end Add_Triangle;

      OX0 : constant Float := Outer_Rect.x;
      OY0 : constant Float := Outer_Rect.y;
      OX1 : constant Float := Outer_Rect.x + Outer_Rect.w;
      OY1 : constant Float := Outer_Rect.y + Outer_Rect.h;

      IX0 : constant Float := Inner_Rect.x;
      IY0 : constant Float := Inner_Rect.y;
      IX1 : constant Float := Inner_Rect.x + Inner_Rect.w;
      IY1 : constant Float := Inner_Rect.y + Inner_Rect.h;

      Step : constant Float := Ada.Numerics.Pi / 2.0 / Float (Num_Seg);

      Outer_Start : Natural;
      Inner_Start : Natural;
      Unused     : Adi.SDL.C_bool;
   begin
      if not Is_Visible_FRect (Outer_Rect) then
         return;
      end if;

      if not Is_Visible_FRect (Inner_Rect) then
         Render_Rounded_Rect
           (Renderer     => Renderer,
            Rect         => Outer_Rect,
            Radii        => Outer_Radii,
            R            => R,
            G            => G,
            B            => B,
            A            => A,
            Min_Segments => Min_Segments);
         return;
      end if;

      Outer_Start := VI;

      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Ada.Numerics.Pi + Float (I) * Step;
         begin
            Add_Vertex (OX0 + O_TL + O_TL * Cos (Angle),
                        OY0 + O_TL + O_TL * Sin (Angle));
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := 3.0 * Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Vertex (OX1 - O_TR + O_TR * Cos (Angle),
                        OY0 + O_TR + O_TR * Sin (Angle));
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Float (I) * Step;
         begin
            Add_Vertex (OX1 - O_BR + O_BR * Cos (Angle),
                        OY1 - O_BR + O_BR * Sin (Angle));
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Vertex (OX0 + O_BL + O_BL * Cos (Angle),
                        OY1 - O_BL + O_BL * Sin (Angle));
         end;
      end loop;

      --  Generate inner outline points (same arc order)
      Inner_Start := VI;

      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Ada.Numerics.Pi + Float (I) * Step;
         begin
            Add_Vertex (IX0 + I_TL + I_TL * Cos (Angle),
                        IY0 + I_TL + I_TL * Sin (Angle));
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := 3.0 * Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Vertex (IX1 - I_TR + I_TR * Cos (Angle),
                        IY0 + I_TR + I_TR * Sin (Angle));
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Float (I) * Step;
         begin
            Add_Vertex (IX1 - I_BR + I_BR * Cos (Angle),
                        IY1 - I_BR + I_BR * Sin (Angle));
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Vertex (IX0 + I_BL + I_BL * Cos (Angle),
                        IY1 - I_BL + I_BL * Sin (Angle));
         end;
      end loop;

      for I in 0 .. N_Outline - 1 loop
         declare
            Next_I : constant Natural := (I + 1) mod N_Outline;
         begin
            Add_Triangle (Outer_Start + I,
                          Outer_Start + Next_I,
                          Inner_Start + Next_I);
            Add_Triangle (Outer_Start + I,
                          Inner_Start + Next_I,
                          Inner_Start + I);
         end;
      end loop;

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");

      Unused := SDL_RenderGeometry
         (Renderer     => Renderer,
          Texture      => null,
          Vertices     => Verts (0)'Access,
          Num_Vertices => int (VI),
          Indices      => Idxs (0)'Access,
          Num_Indices  => int (II));
   end Render_Rounded_Border_Ring;

   --  Render a 1px anti-aliasing fringe along the edge of a rounded
   --  rectangle.  The fringe is a triangle strip between the shape's outline
   --  (full color/alpha) and a ring offset 1px along normals (same color but
   --  alpha = 0).  When Inward is False (default) the fringe extends outward;
   --  when True it extends inward (for inner border edges).
   procedure Render_AA_Fringe
      (Renderer     : SDL_Renderer_Ptr;
       Rect         : SDL_FRect;
       Radii        : Corner_Pixels;
       R, G, B, A   : Uint8;
       Min_Segments : Natural := 0;
       Inward       : Boolean := False)
   is
      Fringe : constant Float := (if Inward then -1.0 else 1.0);

      Max_Dim : constant Float := Half_Min_Dimension_Non_Neg (Rect);
      Clamped_Radii : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Radii, Max_Dim);
      R_TL : constant Float := Clamped_Radii.Top_Left;
      R_TR : constant Float := Clamped_Radii.Top_Right;
      R_BR : constant Float := Clamped_Radii.Bottom_Right;
      R_BL : constant Float := Clamped_Radii.Bottom_Left;

      Max_R : constant Float :=
         Float'Max (Float'Max (R_TL, R_TR), Float'Max (R_BR, R_BL));

      Num_Seg : constant Positive :=
         Positive'Max (Segments_For_Radius (Max_R),
                       (if Min_Segments > 0 then Min_Segments else 1));

      N_Outline     : constant Natural := 4 * (Num_Seg + 1);
      Total_Verts   : constant Natural := 2 * N_Outline;
      Total_Indices : constant Natural := N_Outline * 6;

      Verts : SDL_Vertex_Array (0 .. Total_Verts - 1);
      Idxs  : Int_Array (0 .. Total_Indices - 1);

      VI : Natural := 0;
      II : Natural := 0;

      FC_Solid : constant SDL_FColor :=
         (r => Float (R) / 255.0,
          g => Float (G) / 255.0,
          b => Float (B) / 255.0,
          a => Float (A) / 255.0);

      FC_Clear : constant SDL_FColor :=
         (r => Float (R) / 255.0,
          g => Float (G) / 255.0,
          b => Float (B) / 255.0,
          a => 0.0);

      Zero_TC : constant SDL_FPoint := (x => 0.0, y => 0.0);

      procedure Add_Pair (X, Y, NX, NY : Float) is
      begin
         --  Inner vertex (on shape outline) — full alpha
         Verts (VI) := (position  => (x => X, y => Y),
                        color     => FC_Solid,
                        tex_coord => Zero_TC);
         VI := VI + 1;
         --  Outer vertex (offset by fringe along normal) — alpha 0
         Verts (VI) := (position  => (x => X + NX * Fringe,
                                      y => Y + NY * Fringe),
                        color     => FC_Clear,
                        tex_coord => Zero_TC);
         VI := VI + 1;
      end Add_Pair;

      procedure Add_Triangle (IA, IB, IC : Natural) is
      begin
         Idxs (II)     := int (IA);
         Idxs (II + 1) := int (IB);
         Idxs (II + 2) := int (IC);
         II := II + 3;
      end Add_Triangle;

      X0 : constant Float := Rect.x;
      Y0 : constant Float := Rect.y;
      X1 : constant Float := Rect.x + Rect.w;
      Y1 : constant Float := Rect.y + Rect.h;

      Step    : constant Float := Ada.Numerics.Pi / 2.0 / Float (Num_Seg);
      Unused : Adi.SDL.C_bool;
   begin
      if not Is_Visible_FRect (Rect) then
         return;
      end if;

      --  Generate inner/outer vertex pairs along the outline.
      --  Each Add_Pair emits 2 vertices: inner at index VI, outer at VI+1.
      --  So pair K has inner at 2*K, outer at 2*K+1.

      --  Top-left arc: center (X0+R_TL, Y0+R_TL), from PI to 3*PI/2
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Ada.Numerics.Pi + Float (I) * Step;
            CA    : constant Float := Cos (Angle);
            SA    : constant Float := Sin (Angle);
         begin
            Add_Pair (X0 + R_TL + R_TL * CA,
                      Y0 + R_TL + R_TL * SA,
                      CA, SA);
         end;
      end loop;

      --  Top-right arc: center (X1-R_TR, Y0+R_TR), from 3*PI/2 to 2*PI
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := 3.0 * Ada.Numerics.Pi / 2.0
                                       + Float (I) * Step;
            CA    : constant Float := Cos (Angle);
            SA    : constant Float := Sin (Angle);
         begin
            Add_Pair (X1 - R_TR + R_TR * CA,
                      Y0 + R_TR + R_TR * SA,
                      CA, SA);
         end;
      end loop;

      --  Bottom-right arc: center (X1-R_BR, Y1-R_BR), from 0 to PI/2
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Float (I) * Step;
            CA    : constant Float := Cos (Angle);
            SA    : constant Float := Sin (Angle);
         begin
            Add_Pair (X1 - R_BR + R_BR * CA,
                      Y1 - R_BR + R_BR * SA,
                      CA, SA);
         end;
      end loop;

      --  Bottom-left arc: center (X0+R_BL, Y1-R_BL), from PI/2 to PI
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Ada.Numerics.Pi / 2.0
                                       + Float (I) * Step;
            CA    : constant Float := Cos (Angle);
            SA    : constant Float := Sin (Angle);
         begin
            Add_Pair (X0 + R_BL + R_BL * CA,
                      Y1 - R_BL + R_BL * SA,
                      CA, SA);
         end;
      end loop;

      --  Pair K: inner = 2*K, outer = 2*K+1.
      for K in 0 .. N_Outline - 1 loop
         declare
            Next_K  : constant Natural := (K + 1) mod N_Outline;
            Inner_A : constant Natural := 2 * K;
            Outer_A : constant Natural := 2 * K + 1;
            Inner_B : constant Natural := 2 * Next_K;
            Outer_B : constant Natural := 2 * Next_K + 1;
         begin
            Add_Triangle (Inner_A, Inner_B, Outer_A);
            Add_Triangle (Outer_A, Inner_B, Outer_B);
         end;
      end loop;

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");

      Unused := SDL_RenderGeometry
         (Renderer     => Renderer,
          Texture      => null,
          Vertices     => Verts (0)'Access,
          Num_Vertices => int (VI),
          Indices      => Idxs (0)'Access,
          Num_Indices  => int (II));
   end Render_AA_Fringe;

   --  One colour per border edge, for a ring or fringe whose edges differ
   type Edge_FColors is array (Edge) of SDL_FColor;

   --  Which edges a ring draws. A corner between a drawn edge and one that
   --  is not belongs wholly to the drawn one.
   type Edge_Flags is array (Edge) of Boolean;
   All_Edges_Shown : constant Edge_Flags := [others => True];

   type FPoint_Array is array (Natural range <>) of SDL_FPoint;

   function To_FColor (R, G, B, A : Uint8) return SDL_FColor is
     (r => Float (R) / 255.0,
      g => Float (G) / 255.0,
      b => Float (B) / 255.0,
      a => Float (A) / 255.0);

   --  The outline the single-colour primitives above walk: four arcs of
   --  Num_Seg segments, from the top-left corner's left end clockwise,
   --  with each point's outward normal. Corner K is an ellipse of radii
   --  Radii_X (K) and Radii_Y (K); equal radii give the circular outline
   --  point for point. A corner with one radius 0 is a straight run that
   --  turns at its end, where the normal is the 1px miter of the two
   --  sides.
   procedure Rounded_Outline
     (Rect    : SDL_FRect;
      Radii_X : Corner_Pixels;
      Radii_Y : Corner_Pixels;
      Num_Seg : Positive;
      Points  : out FPoint_Array;
      Normals : out FPoint_Array)
   is
      X0   : constant Float := Rect.x;
      Y0   : constant Float := Rect.y;
      X1   : constant Float := Rect.x + Rect.w;
      Y1   : constant Float := Rect.y + Rect.h;
      Step : constant Float := Ada.Numerics.Pi / 2.0 / Float (Num_Seg);
      K    : Natural := Points'First;

      --  SX, SY: the corner's outward direction on each axis
      procedure Arc (Cx, Cy, RX, RY, Start, SX, SY : Float) is
      begin
         for I in 0 .. Num_Seg loop
            declare
               Angle : constant Float := Start + Float (I) * Step;
               CA    : constant Float := Cos (Angle);
               SA    : constant Float := Sin (Angle);
               NX    : constant Float := CA * RY;
               NY    : constant Float := SA * RX;
               Len   : constant Float := Sqrt (NX * NX + NY * NY);
               --  The end of a straight run where it meets the other side
               Turns : constant Boolean :=
                 (if RX = 0.0 then abs SA > 0.9999 else abs CA > 0.9999);
            begin
               Points (K) := (x => Cx + RX * CA, y => Cy + RY * SA);
               Normals (K) :=
                 (if RX = RY then (x => CA, y => SA)
                  elsif RX = 0.0 or else RY = 0.0 then
                    (if Turns then (x => SX, y => SY)
                     elsif RX = 0.0 then (x => SX, y => 0.0)
                     else (x => 0.0, y => SY))
                  else (x => NX / Len, y => NY / Len));
               K := K + 1;
            end;
         end loop;
      end Arc;
   begin
      Arc (X0 + Radii_X.Top_Left, Y0 + Radii_Y.Top_Left,
           Radii_X.Top_Left, Radii_Y.Top_Left, Ada.Numerics.Pi, -1.0, -1.0);
      Arc (X1 - Radii_X.Top_Right, Y0 + Radii_Y.Top_Right,
           Radii_X.Top_Right, Radii_Y.Top_Right, 3.0 * Ada.Numerics.Pi / 2.0,
           1.0, -1.0);
      Arc (X1 - Radii_X.Bottom_Right, Y1 - Radii_Y.Bottom_Right,
           Radii_X.Bottom_Right, Radii_Y.Bottom_Right, 0.0, 1.0, 1.0);
      Arc (X0 + Radii_X.Bottom_Left, Y1 - Radii_Y.Bottom_Left,
           Radii_X.Bottom_Left, Radii_Y.Bottom_Left, Ada.Numerics.Pi / 2.0,
           -1.0, 1.0);
   end Rounded_Outline;

   --  The edge whose colour segment K of a Rounded_Outline takes. A corner
   --  arc changes colour at its midpoint, where CSS splits a corner between
   --  equal widths, unless one of its edges is not shown; the straight run
   --  after an arc is the edge it ends on.
   function Outline_Segment_Edge
     (K       : Natural;
      Num_Seg : Positive;
      Shown   : Edge_Flags) return Edge
   is
      type Corner_Edges is array (0 .. 3) of Edge;
      First_Half  : constant Corner_Edges := [Left, Top, Right, Bottom];
      Second_Half : constant Corner_Edges := [Top, Right, Bottom, Left];
      Arc   : constant Natural := (K / (Num_Seg + 1)) mod 4;
      Local : constant Natural := K mod (Num_Seg + 1);
      First  : constant Edge := First_Half (Arc);
      Second : constant Edge := Second_Half (Arc);
   begin
      if Local = Num_Seg or else not Shown (First) then
         return Second;
      elsif not Shown (Second) then
         return First;
      end if;
      return (if Local < Num_Seg / 2 then First else Second);
   end Outline_Segment_Edge;

   --  The ring between a rounded outer outline and an inner one whose
   --  corners are ellipses, each segment in its edge's colour with its own
   --  vertices so colours switch sharply. Radii are final: nothing here
   --  clamps them. An empty dimension of Inner_Rect collapses onto the
   --  outer centre line, so a border wider than the box fills exactly the
   --  outer shape.
   procedure Render_Edge_Ring
     (Renderer    : SDL_Renderer_Ptr;
      Outer_Rect  : SDL_FRect;
      Outer_Radii : Corner_Pixels;
      Inner_Rect  : SDL_FRect;
      Inner_RX    : Corner_Pixels;
      Inner_RY    : Corner_Pixels;
      Colors      : Edge_FColors;
      Shown       : Edge_Flags;
      Num_Seg     : Positive)
   is
      Inner : constant SDL_FRect :=
        (x => (if Inner_Rect.w > 0.0 then Inner_Rect.x
               else Outer_Rect.x + Outer_Rect.w / 2.0),
         y => (if Inner_Rect.h > 0.0 then Inner_Rect.y
               else Outer_Rect.y + Outer_Rect.h / 2.0),
         w => Float'Max (0.0, Inner_Rect.w),
         h => Float'Max (0.0, Inner_Rect.h));
      N_Outline : constant Natural := 4 * (Num_Seg + 1);

      Outer_Pts, Inner_Pts, Normals : FPoint_Array (0 .. N_Outline - 1);
      Verts : SDL_Vertex_Array (0 .. 4 * N_Outline - 1);
      Idxs  : Int_Array (0 .. 6 * N_Outline - 1);
      VI    : Natural := 0;
      II    : Natural := 0;
      Zero_TC : constant SDL_FPoint := (x => 0.0, y => 0.0);
      Unused  : Adi.SDL.C_bool;

      procedure Add_Vertex (P : SDL_FPoint; C : SDL_FColor) is
      begin
         Verts (VI) := (position => P, color => C, tex_coord => Zero_TC);
         VI := VI + 1;
      end Add_Vertex;

      procedure Add_Triangle (IA, IB, IC : Natural) is
      begin
         Idxs (II)     := int (IA);
         Idxs (II + 1) := int (IB);
         Idxs (II + 2) := int (IC);
         II := II + 3;
      end Add_Triangle;
   begin
      if not Is_Visible_FRect (Outer_Rect) then
         return;
      end if;

      Rounded_Outline
        (Outer_Rect, Outer_Radii, Outer_Radii, Num_Seg, Outer_Pts, Normals);
      Rounded_Outline (Inner, Inner_RX, Inner_RY, Num_Seg, Inner_Pts, Normals);

      for K in 0 .. N_Outline - 1 loop
         declare
            Next : constant Natural := (K + 1) mod N_Outline;
            C    : constant SDL_FColor :=
              Colors (Outline_Segment_Edge (K, Num_Seg, Shown));
            V    : constant Natural := VI;
         begin
            Add_Vertex (Outer_Pts (K), C);
            Add_Vertex (Outer_Pts (Next), C);
            Add_Vertex (Inner_Pts (Next), C);
            Add_Vertex (Inner_Pts (K), C);
            Add_Triangle (V, V + 1, V + 2);
            Add_Triangle (V, V + 2, V + 3);
         end;
      end loop;

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");
      Unused := SDL_RenderGeometry
         (Renderer     => Renderer,
          Texture      => null,
          Vertices     => Verts (0)'Access,
          Num_Vertices => int (VI),
          Indices      => Idxs (0)'Access,
          Num_Indices  => int (II));
   end Render_Edge_Ring;

   --  The 1px AA fringe along an outline of Render_Edge_Ring, each segment
   --  in its edge's colour fading to alpha 0 outward, or inward
   procedure Render_Edge_Fringe
     (Renderer : SDL_Renderer_Ptr;
      Rect     : SDL_FRect;
      Radii_X  : Corner_Pixels;
      Radii_Y  : Corner_Pixels;
      Colors   : Edge_FColors;
      Shown    : Edge_Flags;
      Num_Seg  : Positive;
      Inward   : Boolean := False)
   is
      Fringe : constant Float := (if Inward then -1.0 else 1.0);
      N_Outline : constant Natural := 4 * (Num_Seg + 1);

      Pts, Normals : FPoint_Array (0 .. N_Outline - 1);
      Verts : SDL_Vertex_Array (0 .. 4 * N_Outline - 1);
      Idxs  : Int_Array (0 .. 6 * N_Outline - 1);
      VI    : Natural := 0;
      II    : Natural := 0;
      Zero_TC : constant SDL_FPoint := (x => 0.0, y => 0.0);
      Unused  : Adi.SDL.C_bool;

      procedure Add_Vertex (P : SDL_FPoint; C : SDL_FColor) is
      begin
         Verts (VI) := (position => P, color => C, tex_coord => Zero_TC);
         VI := VI + 1;
      end Add_Vertex;

      procedure Add_Triangle (IA, IB, IC : Natural) is
      begin
         Idxs (II)     := int (IA);
         Idxs (II + 1) := int (IB);
         Idxs (II + 2) := int (IC);
         II := II + 3;
      end Add_Triangle;

      function Offset (K : Natural) return SDL_FPoint is
        (x => Pts (K).x + Normals (K).x * Fringe,
         y => Pts (K).y + Normals (K).y * Fringe);
   begin
      if not Is_Visible_FRect (Rect) then
         return;
      end if;

      Rounded_Outline (Rect, Radii_X, Radii_Y, Num_Seg, Pts, Normals);

      --  Per segment: the boundary at full alpha, offset to alpha 0
      for K in 0 .. N_Outline - 1 loop
         declare
            Next  : constant Natural := (K + 1) mod N_Outline;
            Solid : constant SDL_FColor :=
              Colors (Outline_Segment_Edge (K, Num_Seg, Shown));
            Clear : constant SDL_FColor := (Solid with delta a => 0.0);
            V     : constant Natural := VI;
         begin
            Add_Vertex (Pts (K), Solid);
            Add_Vertex (Offset (K), Clear);
            Add_Vertex (Pts (Next), Solid);
            Add_Vertex (Offset (Next), Clear);
            Add_Triangle (V, V + 2, V + 1);
            Add_Triangle (V + 1, V + 2, V + 3);
         end;
      end loop;

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");
      Unused := SDL_RenderGeometry
         (Renderer     => Renderer,
          Texture      => null,
          Vertices     => Verts (0)'Access,
          Num_Vertices => int (VI),
          Indices      => Idxs (0)'Access,
          Num_Indices  => int (II));
   end Render_Edge_Fringe;

   --  Render_Rounded_Border_Ring with a colour per edge: radii clamped as
   --  the single-colour ring clamps them. An even segment count puts each
   --  corner's colour change on a vertex.
   procedure Render_Rounded_Border_Ring
      (Renderer     : SDL_Renderer_Ptr;
       Outer_Rect   : SDL_FRect;
       Inner_Rect   : SDL_FRect;
       Outer_Radii  : Corner_Pixels;
       Inner_Radii  : Corner_Pixels;
       Colors       : Edge_FColors;
       Min_Segments : Natural := 0)
   is
      Clamped_Outer : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max
          (Outer_Radii, Half_Min_Dimension_Non_Neg (Outer_Rect));
      Clamped_Inner : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max
          (Inner_Radii,
           Float'Max (0.0, Float'Min (Inner_Rect.w, Inner_Rect.h) / 2.0));
      Max_R : constant Float :=
        Float'Max (Float'Max (Clamped_Outer.Top_Left, Clamped_Outer.Top_Right),
                   Float'Max (Clamped_Outer.Bottom_Right,
                              Clamped_Outer.Bottom_Left));
   begin
      Render_Edge_Ring
        (Renderer, Outer_Rect, Clamped_Outer,
         Inner_Rect, Clamped_Inner, Clamped_Inner,
         Colors, All_Edges_Shown,
         Positive'Max (Segments_For_Radius (Max_R),
                       (if Min_Segments > 0 then Min_Segments else 1)));
   end Render_Rounded_Border_Ring;

   --  Render_AA_Fringe with a colour per edge, split as the ring above is
   procedure Render_AA_Fringe
      (Renderer     : SDL_Renderer_Ptr;
       Rect         : SDL_FRect;
       Radii        : Corner_Pixels;
       Colors       : Edge_FColors;
       Min_Segments : Natural := 0;
       Inward       : Boolean := False)
   is
      Clamped : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Radii, Half_Min_Dimension_Non_Neg (Rect));
      Max_R : constant Float :=
        Float'Max (Float'Max (Clamped.Top_Left, Clamped.Top_Right),
                   Float'Max (Clamped.Bottom_Right, Clamped.Bottom_Left));
   begin
      Render_Edge_Fringe
        (Renderer, Rect, Clamped, Clamped, Colors, All_Edges_Shown,
         Positive'Max (Segments_For_Radius (Max_R),
                       (if Min_Segments > 0 then Min_Segments else 1)),
         Inward);
   end Render_AA_Fringe;

   function Apply_Opacity (A : Uint8; O : Float) return Uint8 is
   begin
      if O >= 1.0 then
         return A;
      elsif O <= 0.0 then
         return 0;
      else
         return Uint8 (Float (A) * O);
      end if;
   end Apply_Opacity;

   ---------------------------------------------------------------------------
   --  Linear Gradient Rendering Helpers
   ---------------------------------------------------------------------------

   type Resolved_Stop is record
      Pos   : Float;
      Color : SDL_FColor;
   end record;
   type Resolved_Stop_Array is array (1 .. Max_Gradient_Stops) of Resolved_Stop;

   --  Auto-distribute positions for stops without explicit positions,
   --  then convert colors via CSS_Color_To_SDL_F.
   procedure Resolve_Gradient_Stops
     (G       : Linear_Gradient_Value;
      Opacity : Float;
      Stops   : out Resolved_Stop_Array;
      Count   : out Natural)
   is
      N       : constant Natural := G.Stop_Count;
      Pos_Arr : array (1 .. Max_Gradient_Stops) of Float :=
        [others => -1.0];
   begin
      Count := N;
      if N = 0 then
         return;
      end if;

      --  Collect explicit positions; use -1.0 as sentinel for auto
      for I in 1 .. N loop
         if G.Stops (I).Has_Pos then
            Pos_Arr (I) := G.Stops (I).Position;
         end if;
      end loop;

      if Pos_Arr (1) < 0.0 then Pos_Arr (1) := 0.0; end if;
      if Pos_Arr (N) < 0.0 then Pos_Arr (N) := 1.0; end if;

      --  Distribute interior auto-stops by interpolating between neighbors
      declare
         I : Natural := 2;
      begin
         while I < N loop
            if Pos_Arr (I) < 0.0 then
               declare
                  Run_Start : constant Natural := I;
                  J         : Natural          := I + 1;
               begin
                  while J < N and then Pos_Arr (J) < 0.0 loop
                     J := J + 1;
                  end loop;
                  --  Positions (Run_Start-1) and Positions (J) are anchored
                  declare
                     P0   : constant Float   := Pos_Arr (Run_Start - 1);
                     P1   : constant Float   := Pos_Arr (J);
                     Span : constant Natural := J - Run_Start + 1;
                  begin
                     for K in Run_Start .. J - 1 loop
                        Pos_Arr (K) :=
                           P0 + Float (K - Run_Start + 1)
                                / Float (Span) * (P1 - P0);
                     end loop;
                  end;
                  I := J + 1;
               end;
            else
               I := I + 1;
            end if;
         end loop;
      end;

      for I in 1 .. N loop
         Stops (I) :=
           (Pos   => Pos_Arr (I),
            Color => CSS_Color_To_SDL_F (G.Stops (I).Color, Opacity));
      end loop;
   end Resolve_Gradient_Stops;

   --  Sample gradient at T in [0,1] by linearly interpolating between stops.
   function Sample_Gradient
     (Stops : Resolved_Stop_Array; Count : Natural; T : Float)
      return SDL_FColor
   is
      Tc : constant Float := Float'Max (0.0, Float'Min (1.0, T));
   begin
      if Count = 0 then
         return (r => 0.0, g => 0.0, b => 0.0, a => 0.0);
      end if;
      if Count = 1 then
         return Stops (1).Color;
      end if;
      if Tc <= Stops (1).Pos then
         return Stops (1).Color;
      end if;
      if Tc >= Stops (Count).Pos then
         return Stops (Count).Color;
      end if;
      for I in 1 .. Count - 1 loop
         if Tc >= Stops (I).Pos and then Tc <= Stops (I + 1).Pos then
            declare
               Span : constant Float := Stops (I + 1).Pos - Stops (I).Pos;
               F    : constant Float :=
                  (if Span < 1.0e-6 then 0.0
                   else (Tc - Stops (I).Pos) / Span);
               C0   : constant SDL_FColor := Stops (I).Color;
               C1   : constant SDL_FColor := Stops (I + 1).Color;
            begin
               return (r => C0.r + F * (C1.r - C0.r),
                       g => C0.g + F * (C1.g - C0.g),
                       b => C0.b + F * (C1.b - C0.b),
                       a => C0.a + F * (C1.a - C0.a));
            end;
         end if;
      end loop;
      return Stops (Count).Color;
   end Sample_Gradient;

   --  Project point (X,Y) onto the CSS gradient line and return T in [0,1].
   --  Angle_Deg: 0=to top, 90=to right, 180=to bottom (CSS convention).
   function Gradient_T_For_Point
     (X, Y : Float; Rect : SDL_FRect; Angle_Deg : Float) return Float
   is
      Angle_Rad : constant Float :=
         (Angle_Deg - 90.0) * Ada.Numerics.Pi / 180.0;
      Dx       : constant Float := Cos (Angle_Rad);
      Dy       : constant Float := Sin (Angle_Rad);
      W        : constant Float := Rect.w;
      H        : constant Float := Rect.h;
      Grad_Len : constant Float := abs (W * Dx) + abs (H * Dy);
      Cx       : constant Float := Rect.x + W / 2.0;
      Cy       : constant Float := Rect.y + H / 2.0;
      T        : Float;
   begin
      if Grad_Len < 1.0e-6 then
         return 0.5;
      end if;
      T := (Dx * (X - Cx) + Dy * (Y - Cy)) / Grad_Len + 0.5;
      return Float'Max (0.0, Float'Min (1.0, T));
   end Gradient_T_For_Point;

   --  Render a gradient-filled rectangle (no border radius).
   --  Uses clip rect to contain non-axis-aligned gradient strips.
   procedure Render_Gradient_Rect
     (Renderer : SDL_Renderer_Ptr;
      Rect     : SDL_FRect;
      G        : Linear_Gradient_Value;
      Opacity  : Float;
      Blend    : SDL_BlendMode := SDL_BLENDMODE_BLEND)
   is
      G_Stops : Resolved_Stop_Array;
      G_Count : Natural;

      Angle_Rad : constant Float :=
         (G.Angle - 90.0) * Ada.Numerics.Pi / 180.0;
      Dx       : constant Float := Cos (Angle_Rad);
      Dy       : constant Float := Sin (Angle_Rad);
      W        : constant Float := Rect.w;
      H        : constant Float := Rect.h;
      Grad_Len : constant Float := abs (W * Dx) + abs (H * Dy);
      Cx       : constant Float := Rect.x + W / 2.0;
      Cy       : constant Float := Rect.y + H / 2.0;

      Unused   : Adi.SDL.C_bool;
      Zero_TC  : constant SDL_FPoint := (x => 0.0, y => 0.0);

      --  A convex polygon: the rectangle, cut down band by band
      type Polygon is array (1 .. 8) of SDL_FPoint;

      --  Distance of P along the gradient, from the rectangle's centre
      function Along (P : SDL_FPoint) return Float is
        ((P.x - Cx) * Dx + (P.y - Cy) * Dy);

      --  The part of In_P where Sign * (Along - Limit) >= 0
      procedure Cut
        (In_P  : Polygon; In_N : Natural;
         Limit : Float;   Sign : Float;
         Out_P : out Polygon; Out_N : out Natural)
      is
      begin
         Out_P := [others => (x => 0.0, y => 0.0)];
         Out_N := 0;
         for I in 1 .. In_N loop
            declare
               A  : constant SDL_FPoint := In_P (I);
               B  : constant SDL_FPoint := In_P (if I = In_N then 1 else I + 1);
               DA : constant Float := Sign * (Along (A) - Limit);
               DB : constant Float := Sign * (Along (B) - Limit);
            begin
               if DA >= 0.0 then
                  Out_N := Out_N + 1;
                  Out_P (Out_N) := A;
               end if;
               if (DA > 0.0 and then DB < 0.0)
                 or else (DA < 0.0 and then DB > 0.0)
               then
                  declare
                     T : constant Float := DA / (DA - DB);
                  begin
                     Out_N := Out_N + 1;
                     Out_P (Out_N) :=
                       (x => A.x + (B.x - A.x) * T,
                        y => A.y + (B.y - A.y) * T);
                  end;
               end if;
            end;
         end loop;
      end Cut;

      --  The band from T0 to T1 along the gradient, exactly as much of it
      --  as lies in the rectangle, so that no clip is needed to trim it
      procedure Render_Band (T0, T1 : Float; C0, C1 : SDL_FColor) is
         Off0 : constant Float := (T0 - 0.5) * Grad_Len;
         Off1 : constant Float := (T1 - 0.5) * Grad_Len;
         Box  : constant Polygon :=
           [1 => (x => Rect.x,     y => Rect.y),
            2 => (x => Rect.x + W, y => Rect.y),
            3 => (x => Rect.x + W, y => Rect.y + H),
            4 => (x => Rect.x,     y => Rect.y + H),
            others => (x => 0.0, y => 0.0)];
         Half, Band : Polygon;
         Half_N, N  : Natural;
      begin
         if Off1 <= Off0 then
            return;
         end if;
         Cut (Box, 4, Off0, 1.0, Half, Half_N);
         Cut (Half, Half_N, Off1, -1.0, Band, N);
         if N < 3 then
            return;
         end if;

         declare
            Verts : SDL_Vertex_Array (0 .. N - 1);
            Idxs  : Int_Array (0 .. 3 * (N - 2) - 1);
         begin
            for K in 1 .. N loop
               declare
                  F : constant Float := Float'Min
                    (1.0, Float'Max
                       (0.0, (Along (Band (K)) - Off0) / (Off1 - Off0)));
               begin
                  Verts (K - 1) :=
                    (position  => Band (K),
                     color     =>
                       (r => C0.r + (C1.r - C0.r) * F,
                        g => C0.g + (C1.g - C0.g) * F,
                        b => C0.b + (C1.b - C0.b) * F,
                        a => C0.a + (C1.a - C0.a) * F),
                     tex_coord => Zero_TC);
               end;
            end loop;
            for K in 0 .. N - 3 loop
               Idxs (3 * K)     := 0;
               Idxs (3 * K + 1) := int (K + 1);
               Idxs (3 * K + 2) := int (K + 2);
            end loop;
            SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, Blend),
                        "SDL_SetRenderDrawBlendMode");
            Unused := SDL_RenderGeometry
              (Renderer     => Renderer,
               Texture      => null,
               Vertices     => Verts (0)'Access,
               Num_Vertices => int (N),
               Indices      => Idxs (0)'Access,
               Num_Indices  => int (Idxs'Length));
         end;
      end Render_Band;

   begin
      if not Is_Visible_FRect (Rect) then
         return;
      end if;

      Resolve_Gradient_Stops (G, Opacity, G_Stops, G_Count);
      if G_Count < 2 then
         return;
      end if;

      --  Solid band before the first stop (CSS spec: first color extends back)
      if G_Stops (1).Pos > 0.0 then
         Render_Band (0.0, G_Stops (1).Pos,
                      G_Stops (1).Color, G_Stops (1).Color);
      end if;

      for I in 1 .. G_Count - 1 loop
         Render_Band (G_Stops (I).Pos, G_Stops (I + 1).Pos,
                      G_Stops (I).Color, G_Stops (I + 1).Color);
      end loop;

      --  Solid band after the last stop (CSS spec: last color extends forward)
      if G_Stops (G_Count).Pos < 1.0 then
         Render_Band (G_Stops (G_Count).Pos, 1.0,
                      G_Stops (G_Count).Color, G_Stops (G_Count).Color);
      end if;
   end Render_Gradient_Rect;

   --  Render a gradient-filled rounded rectangle.
   --
   --  Sliced into one band per pair of consecutive stops. Within a band
   --  the colour is linear in the distance along the gradient, so
   --  colouring the band's own corners and letting the rasteriser fill
   --  between them is exact. A tessellation whose vertices do not land
   --  on the stops cannot represent them at all.
   procedure Render_Gradient_Rounded_Rect
     (Renderer     : SDL_Renderer_Ptr;
      Rect         : SDL_FRect;
      Radii        : Corner_Pixels;
      G            : Linear_Gradient_Value;
      Opacity      : Float;
      Min_Segments : Natural := 0)
   is
      Max_Dim       : constant Float := Half_Min_Dimension_Non_Neg (Rect);
      Clamped_Radii : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Radii, Max_Dim);
      R_TL : constant Float := Clamped_Radii.Top_Left;
      R_TR : constant Float := Clamped_Radii.Top_Right;
      R_BR : constant Float := Clamped_Radii.Bottom_Right;
      R_BL : constant Float := Clamped_Radii.Bottom_Left;

      Max_R : constant Float :=
         Float'Max (Float'Max (R_TL, R_TR), Float'Max (R_BR, R_BL));

      Num_Seg : constant Positive :=
         Positive'Max (Segments_For_Radius (Max_R),
                       (if Min_Segments > 0 then Min_Segments else 1));

      N_Outline : constant Natural := 4 * (Num_Seg + 1);

      --  Each half-plane clip adds at most one vertex.
      Max_Poly : constant Natural := N_Outline + 2;

      type Point_Array is array (Natural range <>) of SDL_FPoint;

      Outline : Point_Array (0 .. N_Outline - 1);
      N_Pts   : Natural := 0;

      Verts : SDL_Vertex_Array (0 .. Max_Poly - 1);
      Idxs  : Int_Array (0 .. 3 * Max_Poly - 1);

      Zero_TC : constant SDL_FPoint := (x => 0.0, y => 0.0);

      X0 : constant Float := Rect.x;
      Y0 : constant Float := Rect.y;
      X1 : constant Float := Rect.x + Rect.w;
      Y1 : constant Float := Rect.y + Rect.h;

      Step   : constant Float := Ada.Numerics.Pi / 2.0 / Float (Num_Seg);
      Unused : Adi.SDL.C_bool;

      G_Stops : Resolved_Stop_Array;
      G_Count : Natural;

      Angle_Rad : constant Float :=
         (G.Angle - 90.0) * Ada.Numerics.Pi / 180.0;
      Dx       : constant Float := Cos (Angle_Rad);
      Dy       : constant Float := Sin (Angle_Rad);
      Grad_Len : constant Float :=
         abs (Rect.w * Dx) + abs (Rect.h * Dy);
      Cx       : constant Float := Rect.x + Rect.w / 2.0;
      Cy       : constant Float := Rect.y + Rect.h / 2.0;

      --  Unclamped, unlike Gradient_T_For_Point: affine in the point, so
      --  a clipped edge carries the position the band boundary asked for.
      function Raw_T (P : SDL_FPoint) return Float is
        (if Grad_Len < 1.0e-6 then 0.5
         else (Dx * (P.x - Cx) + Dy * (P.y - Cy)) / Grad_Len + 0.5);

      procedure Add_Point (X, Y : Float) is
      begin
         Outline (N_Pts) := (x => X, y => Y);
         N_Pts := N_Pts + 1;
      end Add_Point;

      --  Sutherland-Hodgman against one side of a band boundary. The
      --  outline is convex, so the result is a single convex polygon.
      procedure Clip_Half
        (Src        : Point_Array;
         Src_Count  : Natural;
         Limit      : Float;
         Keep_Above : Boolean;
         Dst        : out Point_Array;
         Dst_Count  : out Natural)
      is
         function Inside (T : Float) return Boolean is
           (if Keep_Above then T >= Limit else T <= Limit);
      begin
         Dst_Count := 0;
         if Src_Count = 0 then
            return;
         end if;

         for I in 0 .. Src_Count - 1 loop
            declare
               A  : constant SDL_FPoint := Src (Src'First + I);
               B  : constant SDL_FPoint :=
                 Src (Src'First + (I + 1) mod Src_Count);
               Ta : constant Float := Raw_T (A);
               Tb : constant Float := Raw_T (B);
            begin
               if Inside (Ta) then
                  Dst (Dst'First + Dst_Count) := A;
                  Dst_Count := Dst_Count + 1;
               end if;

               if Inside (Ta) /= Inside (Tb)
                 and then abs (Tb - Ta) > 1.0e-9
               then
                  declare
                     F : constant Float := (Limit - Ta) / (Tb - Ta);
                  begin
                     Dst (Dst'First + Dst_Count) :=
                       (x => A.x + F * (B.x - A.x),
                        y => A.y + F * (B.y - A.y));
                     Dst_Count := Dst_Count + 1;
                  end;
               end if;
            end;
         end loop;
      end Clip_Half;

      procedure Emit_Band (Lo, Hi : Float) is
         Above    : Point_Array (0 .. Max_Poly - 1);
         Band     : Point_Array (0 .. Max_Poly - 1);
         N_Above  : Natural;
         N_Band   : Natural;
         II       : Natural := 0;
      begin
         Clip_Half (Outline, N_Pts, Lo, True, Above, N_Above);
         if N_Above < 3 then
            return;
         end if;

         Clip_Half (Above, N_Above, Hi, False, Band, N_Band);
         if N_Band < 3 then
            return;
         end if;

         for I in 0 .. N_Band - 1 loop
            Verts (I) :=
              (position  => Band (I),
               color     =>
                 Sample_Gradient (G_Stops, G_Count, Raw_T (Band (I))),
               tex_coord => Zero_TC);
         end loop;

         for I in 1 .. N_Band - 2 loop
            Idxs (II)     := 0;
            Idxs (II + 1) := int (I);
            Idxs (II + 2) := int (I + 1);
            II := II + 3;
         end loop;

         Unused := SDL_RenderGeometry
           (Renderer     => Renderer,
            Texture      => null,
            Vertices     => Verts (0)'Access,
            Num_Vertices => int (N_Band),
            Indices      => Idxs (0)'Access,
            Num_Indices  => int (II));
      end Emit_Band;

   begin
      if not Is_Visible_FRect (Rect) then
         return;
      end if;

      Resolve_Gradient_Stops (G, Opacity, G_Stops, G_Count);

      if Max_R < 1.0 then
         Render_Gradient_Rect (Renderer, Rect, G, Opacity);
         return;
      end if;

      if G_Count = 0 then
         return;
      end if;

      --  Top-left arc: centre (X0+R_TL, Y0+R_TL), from PI to 3*PI/2
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               Ada.Numerics.Pi + Float (I) * Step;
         begin
            Add_Point (X0 + R_TL + R_TL * Cos (Angle),
                       Y0 + R_TL + R_TL * Sin (Angle));
         end;
      end loop;

      --  Top-right arc: centre (X1-R_TR, Y0+R_TR), from 3*PI/2 to 2*PI
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               3.0 * Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Point (X1 - R_TR + R_TR * Cos (Angle),
                       Y0 + R_TR + R_TR * Sin (Angle));
         end;
      end loop;

      --  Bottom-right arc: centre (X1-R_BR, Y1-R_BR), from 0 to PI/2
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Float (I) * Step;
         begin
            Add_Point (X1 - R_BR + R_BR * Cos (Angle),
                       Y1 - R_BR + R_BR * Sin (Angle));
         end;
      end loop;

      --  Bottom-left arc: centre (X0+R_BL, Y1-R_BL), from PI/2 to PI
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Point (X0 + R_BL + R_BL * Cos (Angle),
                       Y1 - R_BL + R_BL * Sin (Angle));
         end;
      end loop;

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");

      --  One band before the first stop and one after the last, where
      --  Sample_Gradient holds the end colour: CSS extends the first and
      --  last stop outwards rather than fading to nothing.
      --
      --  Every point of the shape lies in 0 .. 1, and a stop may sit
      --  anywhere, so the outer two bands reach past whichever is
      --  further out. Bounding them by the stops alone leaves the shape
      --  unpainted when every stop sits beyond one end of it.
      declare
         Before : constant Float := Float'Min (0.0, G_Stops (1).Pos) - 1.0;
         After  : constant Float :=
           Float'Max (1.0, G_Stops (G_Count).Pos) + 1.0;
      begin
         Emit_Band (Before, G_Stops (1).Pos);

         for I in 1 .. G_Count - 1 loop
            Emit_Band (G_Stops (I).Pos, G_Stops (I + 1).Pos);
         end loop;

         Emit_Band (G_Stops (G_Count).Pos, After);
      end;
   end Render_Gradient_Rounded_Rect;

   --  AA fringe for gradient-filled rounded rects.
   --  Same tessellation as Render_AA_Fringe (outward, Fringe=+1) but each
   --  inner vertex is colored by sampling the gradient at that point, so the
   --  fade matches the gradient edge rather than a single uniform color.
   procedure Render_Gradient_AA_Fringe
     (Renderer     : SDL_Renderer_Ptr;
      Rect         : SDL_FRect;
      Radii        : Corner_Pixels;
      G            : Linear_Gradient_Value;
      Opacity      : Float;
      Min_Segments : Natural := 0;
      Bordered     : Edge_Flags := [others => False])
   is
      Max_Dim : constant Float := Half_Min_Dimension_Non_Neg (Rect);
      Clamped_Radii : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Radii, Max_Dim);
      R_TL : constant Float := Clamped_Radii.Top_Left;
      R_TR : constant Float := Clamped_Radii.Top_Right;
      R_BR : constant Float := Clamped_Radii.Bottom_Right;
      R_BL : constant Float := Clamped_Radii.Bottom_Left;
      Max_R : constant Float :=
         Float'Max (Float'Max (R_TL, R_TR), Float'Max (R_BR, R_BL));
      Num_Seg : constant Positive :=
         Positive'Max (Segments_For_Radius (Max_R),
                       (if Min_Segments > 0 then Min_Segments else 1));
      N_Outline     : constant Natural := 4 * (Num_Seg + 1);
      Total_Verts   : constant Natural := 2 * N_Outline;
      Total_Indices : constant Natural := N_Outline * 6;
      Verts : SDL_Vertex_Array (0 .. Total_Verts - 1);
      Idxs  : Int_Array (0 .. Total_Indices - 1);
      VI : Natural := 0;
      II : Natural := 0;
      G_Stops : Resolved_Stop_Array;
      G_Count : Natural;
      Zero_TC : constant SDL_FPoint := (x => 0.0, y => 0.0);

      procedure Add_Pair (X, Y, NX, NY : Float) is
         T        : constant Float      :=
            Gradient_T_For_Point (X, Y, Rect, G.Angle);
         FC_Solid : constant SDL_FColor :=
            Sample_Gradient (G_Stops, G_Count, T);
         FC_Clear : constant SDL_FColor :=
           (r => FC_Solid.r, g => FC_Solid.g, b => FC_Solid.b, a => 0.0);
      begin
         Verts (VI) := (position  => (x => X, y => Y),
                        color     => FC_Solid,
                        tex_coord => Zero_TC);
         VI := VI + 1;
         Verts (VI) := (position  => (x => X + NX, y => Y + NY),
                        color     => FC_Clear,
                        tex_coord => Zero_TC);
         VI := VI + 1;
      end Add_Pair;

      procedure Add_Triangle (IA, IB, IC : Natural) is
      begin
         Idxs (II)     := int (IA);
         Idxs (II + 1) := int (IB);
         Idxs (II + 2) := int (IC);
         II := II + 3;
      end Add_Triangle;

      X0   : constant Float := Rect.x;
      Y0   : constant Float := Rect.y;
      X1   : constant Float := Rect.x + Rect.w;
      Y1   : constant Float := Rect.y + Rect.h;
      Step : constant Float := Ada.Numerics.Pi / 2.0 / Float (Num_Seg);
      Unused : Adi.SDL.C_bool;
   begin
      if not Is_Visible_FRect (Rect) then
         return;
      end if;

      Resolve_Gradient_Stops (G, Opacity, G_Stops, G_Count);

      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Ada.Numerics.Pi + Float (I) * Step;
            CA    : constant Float := Cos (Angle);
            SA    : constant Float := Sin (Angle);
         begin
            Add_Pair (X0 + R_TL + R_TL * CA, Y0 + R_TL + R_TL * SA, CA, SA);
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               3.0 * Ada.Numerics.Pi / 2.0 + Float (I) * Step;
            CA    : constant Float := Cos (Angle);
            SA    : constant Float := Sin (Angle);
         begin
            Add_Pair (X1 - R_TR + R_TR * CA, Y0 + R_TR + R_TR * SA, CA, SA);
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Float (I) * Step;
            CA    : constant Float := Cos (Angle);
            SA    : constant Float := Sin (Angle);
         begin
            Add_Pair (X1 - R_BR + R_BR * CA, Y1 - R_BR + R_BR * SA, CA, SA);
         end;
      end loop;
      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               Ada.Numerics.Pi / 2.0 + Float (I) * Step;
            CA    : constant Float := Cos (Angle);
            SA    : constant Float := Sin (Angle);
         begin
            Add_Pair (X0 + R_BL + R_BL * CA, Y1 - R_BL + R_BL * SA, CA, SA);
         end;
      end loop;

      for K in 0 .. N_Outline - 1 loop
         declare
            Next_K  : constant Natural := (K + 1) mod N_Outline;
            Inner_A : constant Natural := 2 * K;
            Outer_A : constant Natural := 2 * K + 1;
            Inner_B : constant Natural := 2 * Next_K;
            Outer_B : constant Natural := 2 * Next_K + 1;
         begin
            --  A bordered side, and the corners it owns, take their edge
            --  from the border
            if not Bordered (Outline_Segment_Edge (K, Num_Seg, Bordered)) then
               Add_Triangle (Inner_A, Inner_B, Outer_A);
               Add_Triangle (Outer_A, Inner_B, Outer_B);
            end if;
         end;
      end loop;

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");
      Unused := SDL_RenderGeometry
        (Renderer     => Renderer,
         Texture      => null,
         Vertices     => Verts (0)'Access,
         Num_Vertices => int (VI),
         Indices      => Idxs (0)'Access,
         Num_Indices  => int (II));
   end Render_Gradient_AA_Fringe;

   --  Per edge, its width, 0 for one not drawn, and its colour
   type Edge_Floats is array (Edge) of Float;
   type Edge_Colors is array (Edge) of RGBA_8;

   function Is_Software (Renderer : SDL_Renderer_Ptr) return Boolean is
      use Interfaces.C.Strings;
      Name : constant chars_ptr := SDL_GetRendererName (Renderer);
   begin
      return Name /= Null_Ptr and then String'(Value (Name)) = "software";
   end Is_Software;

   --  A box's outer and inner sides along one axis
   type Side_Lines is array (0 .. 3) of Float;

   --  Where the renderer puts the sides of a box from Start, Extent long,
   --  with edges First and Last wide: 0 for none, 1 at least for one
   --  drawn, which then covers a pixel at least. SDL's software renderer
   --  truncates a rectangle's position and size apart; the others fill
   --  the pixels whose centre it covers. A side through a centre stays
   --  there, for the renderer to give the pixel to one or the other.
   function Pixel_Sides
     (Start, Extent, First, Last : Float; Truncates : Boolean)
      return Side_Lines
   is
      function Line (V : Float) return Float is
        (if Truncates then Float'Truncation (V)
         elsif V - Float'Floor (V) = 0.5 then V
         else Float'Ceiling (V - 0.5));

      L : Side_Lines;
   begin
      L (0) := Line (Start);
      L (1) :=
        (if Truncates then L (0) + Line (First) else Line (Start + First));
      L (2) := Line (Start + Float'Max (0.0, Extent - Last));
      L (3) :=
        (if not Truncates then Line (Start + Extent)
         elsif Last = 0.0 then L (0) + Line (Extent)
         else L (2) + Line (Last));
      --  Edges that do not both fit: the last takes what the first leaves
      L (3) := Float'Max (L (3), L (1));
      L (2) := (if Last = 0.0 then L (3) else Float'Max (L (1), L (2)));
      return L;
   end Pixel_Sides;

   function Hidden_Depth (Style : Resolved_Style) return Float is
      Widths : constant Edge_Pixels := Get_Border_Width_Px (Style);
      Width  : constant Edge_Floats :=
        [Top    => Float (Widths.Top),    Right => Float (Widths.Right),
         Bottom => Float (Widths.Bottom), Left  => Float (Widths.Left)];

      function Is_Opaque (C : Color_Value) return Boolean is
        (CSS_Color_To_SDL_F (C, Float (Style.Opacity)).a >= 1.0);

      function Is_Shown (E : Edge) return Boolean is
        (Width (E) > 0.0
         and then (if Style.Border_Style.Kind = Gap_Uniform
                   then Style.Border_Style.All_Edges
                   else Style.Border_Style.Edges (E))
           not in None_Style | Hidden);

      Gradient : constant access constant Linear_Gradient_Value :=
        (if Style.Background_Image.Kind = Linear_Gradient_Image
         then Gradient_Of (Style.Background_Image.Gradient) else null);
   begin
      if (for some E in Edge =>
            Is_Shown (E)
              and then not Is_Opaque
                (if Style.Border_Color.Kind = Gap_Uniform
                 then Style.Border_Color.All_Edges
                 else Style.Border_Color.Edges (E)))
      then
         return 0.0;
      elsif Is_Opaque (Style.Background_Color) then
         return Float'Last;
      elsif Gradient /= null
        and then Gradient.Stop_Count > 1
        and then (for all I in 1 .. Gradient.Stop_Count =>
                    Is_Opaque (Gradient.Stops (I).Color))
        --  Over the whole box: position, size and repeat as they start
        and then (for all L of Geometry_Of (Style.Background_Geometry) =>
                    L = No_Background_Layers
                      or else Layer_Of (L) = Background_Layer'(others => <>))
      then
         return 2.0;
      elsif (for all E in Edge => Is_Shown (E)) then
         return Float'Min (Float'Min (Width (Top), Width (Bottom)),
                           Float'Min (Width (Left), Width (Right)));
      else
         return 0.0;
      end if;
   end Hidden_Depth;

   procedure Render_Nine_Grid_Outside
     (Renderer           : SDL_Renderer_Ptr;
      Texture            : SDL_Texture_Ptr;
      Tex_Size           : Float;
      Border_X, Border_Y : Float;
      Scale              : Float;
      Dst                : SDL_FRect;
      Hole               : SDL_FRect;
      Radii              : Corner_Pixels;
      Hidden             : Float;
      Color              : SDL_FColor)
   is
      Software : constant Boolean := Is_Software (Renderer);
      Hole_X   : constant Side_Lines :=
        Pixel_Sides (Hole.x, Hole.w, 0.0, 0.0, Software);
      Hole_Y   : constant Side_Lines :=
        Pixel_Sides (Hole.y, Hole.h, 0.0, 0.0, Software);
      R        : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Radii, Half_Min_Dimension_Non_Neg (Hole));

      --  The grid's lines along an axis, on whole pixels, and the texture's
      function Lines (Start, Extent, Border : Float) return Side_Lines is
         Sides  : constant Side_Lines :=
           Pixel_Sides (Start, Extent, 0.0, 0.0, Software);
         Corner : constant Float :=
           Float'Min (Float'Floor ((Sides (3) - Sides (0)) / 2.0),
                      Float'Ceiling (Border * Scale));
      begin
         return [Sides (0), Sides (0) + Corner, Sides (3) - Corner, Sides (3)];
      end Lines;

      Xs : constant Side_Lines := Lines (Dst.x, Dst.w, Border_X);
      Ys : constant Side_Lines := Lines (Dst.y, Dst.h, Border_Y);
      Us : constant Side_Lines :=
        [0.0, Border_X, Tex_Size - Border_X, Tex_Size];
      Vs : constant Side_Lines :=
        [0.0, Border_Y, Tex_Size - Border_Y, Tex_Size];

      --  What can be seen: the clip, else the viewport
      View    : aliased Adi.SDL.SDL_Rect := (0, 0, 0, 0);
      Clipped : constant Boolean := Boolean (SDL_RenderClipEnabled (Renderer));
      Known   : constant Boolean :=
        Boolean (if Clipped then SDL_GetRenderClipRect (Renderer, View'Access)
                 else SDL_GetRenderViewport (Renderer, View'Access));
      Left    : constant Float := (if Clipped then Float (View.x) else 0.0);
      Top     : constant Float := (if Clipped then Float (View.y) else 0.0);
      Right   : constant Float := Float'Min (Xs (3), Left + Float (View.w));
      Bottom  : constant Float := Float'Min (Ys (3), Top + Float (View.h));

      Verts  : SDL_Vertex_Array (0 .. 1023);
      Idxs   : Int_Array (0 .. Verts'Length / 4 * 6 - 1);
      VI, II : Natural := 0;

      procedure Flush is
         Unused : Adi.SDL.C_bool;
      begin
         if II > 0 then
            Unused := SDL_RenderGeometry
              (Renderer, Texture, Verts (0)'Access, int (VI),
               Idxs (0)'Access, int (II));
         end if;
         VI := 0;
         II := 0;
      end Flush;

      --  Where P lies in the texture, as a fraction. The middle cell is
      --  one texel stretched, the one its corner ends at: a small box's
      --  corners leave out the darker rest. SDL's software renderer
      --  truncates a piece's start and length to whole texels, so both are
      --  a hair more.
      function Texel
        (P : Float; At_End : Boolean; Cell : Positive; Grid, Tex : Side_Lines)
         return Float
      is
        (((if Cell = 2 then Tex (1) + (if At_End then 1.0 else 0.0)
           else Tex (Cell - 1) + (P - Grid (Cell - 1)) / Scale)
          + (if At_End then 2.0 else 1.0) / 256.0) / Tex_Size);

      --  Row Y1 .. Y2 of the shadow from X1 to X2, its alpha from A1 to A2
      procedure Add_Span (X1, X2, A1, A2, Y1, Y2 : Float; Row : Positive) is
         V    : constant Float := Texel (Y1, False, Row, Ys, Vs);
         L, H : Float;
      begin
         for Col in 1 .. 3 loop
            L := Float'Max (Float'Max (X1, Left), Xs (Col - 1));
            H := Float'Min (Float'Min (X2, Right), Xs (Col));
            if H > L then
               if VI = Verts'Length then
                  Flush;
               end if;
               for K in 0 .. 3 loop
                  declare
                     X : constant Float := (if K in 1 .. 2 then H else L);
                     Y : constant Float := (if K >= 2 then Y2 else Y1);
                  begin
                     Verts (VI + K) :=
                       (position  => (X, Y),
                        color     =>
                          (Color with delta a => Color.a
                             * (A1 + (A2 - A1) * (X - X1) / (X2 - X1))),
                        tex_coord =>
                          (Texel (X, K in 1 .. 2, Col, Xs, Us),
                           (if K < 2 then V
                            --  A row of an enlarged one is less than a texel
                            else Float'Max (V + (257.0 / 256.0) / Tex_Size,
                                            Texel (Y, True, Row, Ys, Vs)))));
                  end;
               end loop;
               Idxs (II .. II + 5) :=
                 [int (VI), int (VI + 1), int (VI + 2),
                  int (VI), int (VI + 2), int (VI + 3)];
               VI := VI + 4;
               II := II + 6;
            end if;
         end loop;
      end Add_Span;

      --  The arcs fade over a pixel, centred on them or beneath the border
      Fade : constant Float := (if Hidden >= 1.0 then Hidden - 1.0 else -0.5);

      --  Where the edge of Hole's Side, 0 or 3, runs at Y, its arcs shrunk
      --  by Depth. SDL's software renderer truncates the corners of what
      --  it draws, which moves a border half a pixel up and left and leaves
      --  its outline ragged: half a pixel more goes beneath it.
      function Edge_At
        (Y : Float; Side : Natural; Top_R, Bottom_R, Depth : Float) return Float
      is
         V    : constant Float := (if Software then Y + 0.5 else Y);
         Rad  : constant Float :=
           (if V < Hole.y + Hole.h / 2.0 then Top_R else Bottom_R);
         Rise : constant Float :=
           Float'Max (Hole.y + Rad - V, V - (Hole.y + Hole.h - Rad));
         X    : constant Float :=
           Rad - Sqrt (Float'Max
             (0.0, Float'Max (0.0, Rad - Depth) ** 2 - Rise ** 2))
           + (if Software and then Hidden >= 1.0 then 0.5 else 0.0);
         At_X : constant Float :=
           (if Side = 0 then Hole.x + X else Hole.x + Hole.w - X);
      begin
         return (if Rise <= 0.0 then Hole_X (Side)
                 elsif Software then Float'Floor (At_X)
                 else At_X);
      end Edge_At;

      Arcs_End : constant Float :=
        Float'Ceiling (Hole.y + Float'Max (R.Top_Left, R.Top_Right));
      Arcs_On  : constant Float :=
        Float'Floor (Hole.y + Hole.h
                     - Float'Max (R.Bottom_Left, R.Bottom_Right));
      Breaks   : constant array (1 .. 6) of Float :=
        [Ys (1), Ys (2), Hole_Y (0), Hole_Y (3), Arcs_End, Arcs_On];

      Y, Next  : Float := Float'Max (Ys (0), Top);
      Row      : Positive;
   begin
      while Known and then Y < Bottom and then Float'Max (Left, Xs (0)) < Right
      loop
         Next := Bottom;
         for Line of Breaks loop
            if Line > Y then
               Next := Float'Min (Next, Line);
            end if;
         end loop;
         Row := (if Y < Ys (1) then 1 elsif Y < Ys (2) then 2 else 3);
         if Y < Hole_Y (0) or else Y >= Hole_Y (3) then
            Add_Span (Xs (0), Xs (3), 1.0, 1.0, Y, Next, Row);
         else
            if Y < Arcs_End or else Y >= Arcs_On then
               Next := Float'Min (Next, Float'Floor (Y) + 1.0);
            end if;
            declare
               Mid : constant Float := Float'Floor (Y) + 0.5;
               L1  : constant Float :=
                 Edge_At (Mid, 0, R.Top_Left, R.Bottom_Left, Fade);
               L2  : constant Float :=
                 Edge_At (Mid, 0, R.Top_Left, R.Bottom_Left, Fade + 1.0);
               R1  : constant Float :=
                 Edge_At (Mid, 3, R.Top_Right, R.Bottom_Right, Fade);
               R2  : constant Float :=
                 Edge_At (Mid, 3, R.Top_Right, R.Bottom_Right, Fade + 1.0);
            begin
               Add_Span (Xs (0), L1, 1.0, 1.0, Y, Next, Row);
               Add_Span (L1, L2, 1.0, 0.0, Y, Next, Row);
               Add_Span (R2, R1, 0.0, 1.0, Y, Next, Row);
               Add_Span (R1, Xs (3), 1.0, 1.0, Y, Next, Row);
            end;
         end if;
         Y := Next;
      end loop;
      Flush;
   end Render_Nine_Grid_Outside;

   --  The edges of a square border or outline, each a pixel wide at least.
   --  Opaque ones are four rectangles, Left and Right over Top and Bottom
   --  at the corners. With one that is not, they are cut on whole pixels,
   --  so that none is painted twice or left bare: two edges of different
   --  colours meet on the corner's diagonal, row by row in a thin border,
   --  as triangles in a thick one, which could have any number of rows.
   procedure Render_Square_Edges
     (Renderer : SDL_Renderer_Ptr;
      Box      : SDL_FRect;
      Given    : Edge_Floats;
      Colors   : Edge_Colors)
   is
      Widths : constant Edge_Floats :=
        [for E in Edge =>
           (if Given (E) > 0.0 then Float'Max (1.0, Given (E)) else 0.0)];

      --  Rectangles of one colour, not filled yet: one SDL call for all.
      Batch : FRect_Array (1 .. 64);
      Count : Natural := 0;
      Color : RGBA_8;

      procedure Flush is
      begin
         Fill_Rects (Renderer, Batch (1 .. Count), Color);
         Count := 0;
      end Flush;

      procedure Add (E : Edge; X, Y, W, H : Float) is
      begin
         if W <= 0.0 or else H <= 0.0 then
            return;
         end if;
         if Count = Batch'Last or else Colors (E) /= Color then
            Flush;
         end if;
         Color := Colors (E);
         Count := Count + 1;
         Batch (Count) := (X, Y, W, H);
      end Add;

      function Is_Opaque return Boolean is
        (for all E in Edge => Widths (E) = 0.0 or else Colors (E).A = 255);

      procedure Add_Opaque is
      begin
         if Widths (Top) > 0.0 then
            Add (Top, Box.x, Box.y, Box.w, Widths (Top));
         end if;
         if Widths (Bottom) > 0.0 then
            Add (Bottom, Box.x,
                 Box.y + Float'Max (0.0, Box.h - Widths (Bottom)),
                 Box.w, Widths (Bottom));
         end if;
         if Widths (Left) > 0.0 then
            Add (Left, Box.x, Box.y, Widths (Left), Box.h);
         end if;
         if Widths (Right) > 0.0 then
            Add (Right, Box.x + Float'Max (0.0, Box.w - Widths (Right)),
                 Box.y, Widths (Right), Box.h);
         end if;
      end Add_Opaque;

      procedure Add_On_Pixels is
         function Is_Whole (V : Float) return Boolean is
           (V = Float'Truncation (V));

         --  Whole pixels are the same either way
         Truncates : constant Boolean :=
           not (Is_Whole (Box.x) and then Is_Whole (Box.y)
                and then Is_Whole (Box.w) and then Is_Whole (Box.h)
                and then (for all W of Widths => Is_Whole (W)))
           and then Is_Software (Renderer);
         X : constant Side_Lines :=
           Pixel_Sides (Box.x, Box.w, Widths (Left), Widths (Right), Truncates);
         Y : constant Side_Lines :=
           Pixel_Sides (Box.y, Box.h, Widths (Top), Widths (Bottom), Truncates);

         --  The most rows a band is cut into, on SDL's software renderer,
         --  which is slow with triangles; on the others, one.
         Max_Rows : constant := 4;

         function Is_Thin (Height : Float) return Boolean is
           (Height <= 1.0
            or else (Height <= Float (Max_Rows)
                     and then Is_Software (Renderer)));

         function Meet (A, B : Edge) return Boolean is
           (Widths (A) > 0.0 and then Widths (B) > 0.0
            and then Colors (A) /= Colors (B));

         procedure Draw_Ring is
            Square : constant Corner_Pixels := (others => 0.0);
            --  Edges that fill the box keep their widths: the ring takes
            --  an inner rectangle with none to the box's middle.
            Least  : constant Float := 1.0 / 1024.0;
         begin
            Render_Edge_Ring
              (Renderer, (X (0), Y (0), X (3) - X (0), Y (3) - Y (0)), Square,
               (X (1), Y (1), Float'Max (Least, X (2) - X (1)),
                Float'Max (Least, Y (2) - Y (1))),
               Square, Square,
               [for E in Edge => To_FColor (Colors (E).R, Colors (E).G,
                                            Colors (E).B, Colors (E).A)],
               Shown   => [for E in Edge => Widths (E) > 0.0],
               Num_Seg => 2);
         end Draw_Ring;

         --  Edge E, Top or Bottom, with its corners
         procedure Add_Band (E : Edge; Y0, Y1 : Float) is
            Height : constant Float := Y1 - Y0;

            --  Of a corner Width wide, the pixels of the row Depth in
            --  from the outside that are Side's
            function Of_Side (Side : Edge; Width, Depth : Float) return Float is
              (if Colors (Side) = Colors (E) then 0.0
               else Float'Ceiling (Width * (Depth + 0.5) / Height - 0.5));

            --  Part's pixels of the band, a rectangle a row
            procedure Add_Rows (Part : Edge) is
               --  Counted, as Y0 + 1.0 may be Y0 in a box this far off
               Rows : constant Natural range 0 .. Max_Rows :=
                 Natural (Float'Ceiling (Height));
               Row, Depth, From, To : Float;
            begin
               for I in 0 .. Rows - 1 loop
                  Row := Y0 + Float (I);
                  Depth :=
                    (if E = Top then Float (I) else Height - 1.0 - Float (I));
                  From := X (0) + Of_Side (Left, X (1) - X (0), Depth);
                  To := X (3) - Of_Side (Right, X (3) - X (2), Depth);
                  if Part = Left then
                     To := From;
                     From := X (0);
                  elsif Part = Right then
                     From := To;
                     To := X (3);
                  end if;
                  Add (Part, From, Row, To - From,
                       Float'Min (1.0, Height - Float (I)));
               end loop;
            end Add_Rows;
         begin
            if not Meet (E, Left) and then not Meet (E, Right) then
               Add (E, X (0), Y0, X (3) - X (0), Height);
            else
               Add_Rows (Left);
               Add_Rows (E);
               Add_Rows (Right);
            end if;
         end Add_Band;
      begin
         if (for some E in Edge =>
               E in Top | Bottom
                 and then (Meet (E, Left) or else Meet (E, Right)))
           and then not Is_Thin (Float'Max (Y (1) - Y (0), Y (3) - Y (2)))
         then
            Draw_Ring;
            return;
         end if;
         Add_Band (Top, Y (0), Y (1));
         Add_Band (Bottom, Y (2), Y (3));
         Add (Left, X (0), Y (1), X (1) - X (0), Y (2) - Y (1));
         Add (Right, X (2), Y (1), X (3) - X (2), Y (2) - Y (1));
      end Add_On_Pixels;
   begin
      if Is_Opaque then
         Add_Opaque;
      else
         Add_On_Pixels;
      end if;
      Flush;
   end Render_Square_Edges;

   --  Paint_Layers paints the background's images within Shape, its
   --  corners rounded by Radii, above the color and beneath the border.
   procedure Render_Panel (
      Renderer     : SDL_Renderer_Ptr;
      Geom         : Rectangle;
      Style        : Resolved_Style;
      Paint_Layers : access procedure (Shape : SDL_FRect; Radii : Corner_Pixels) := null)
   is
      Border_W : Edge_Pixels;
      R, G, B, A : Uint8;
      Rect : aliased SDL_FRect;
      Radius_Px  : Corner_Pixels;
      Max_Rad    : Float;
      Has_Radius : Boolean;
      Has_Border : Boolean;
      Uniform_Border_Width : Boolean;
      BW_Top     : Float;
      BW_Right   : Float;
      BW_Bottom  : Float;
      BW_Left    : Float;
      Uniform      : Boolean;
      --  The background's gradient; null for none, or one whose document
      --  was released, which draws as no image.
      Gradient     : constant access constant Linear_Gradient_Value :=
        (if Style.Background_Image.Kind = Linear_Gradient_Image
           and then Paint_Layers = null
         then Gradient_Of (Style.Background_Image.Gradient) else null);
      Has_Gradient : Boolean;
      Op           : constant Float := Float (Style.Opacity);
      function Edge_Style (E : Edge) return Border_Style_Kind is
      begin
         case Style.Border_Style.Kind is
            when Gap_Uniform =>
               return Style.Border_Style.All_Edges;
            when Per_Edge =>
               return Style.Border_Style.Edges (E);
         end case;
      end Edge_Style;

      function Is_Visible_Edge (E : Edge; Width : Float) return Boolean is
         S : constant Border_Style_Kind := Edge_Style (E);
      begin
         return Width > 0.0 and then S /= None_Style and then S /= Hidden;
      end Is_Visible_Edge;

      procedure Set_Edge_Color (E : Edge) is
      begin
         case Style.Border_Color.Kind is
            when Gap_Uniform =>
               CSS_Color_To_SDL (Style.Border_Color.All_Edges, R, G, B, A);
            when Per_Edge =>
               CSS_Color_To_SDL (Style.Border_Color.Edges (E), R, G, B, A);
         end case;
         A := Apply_Opacity (A, Op);
      end Set_Edge_Color;

      --  Edge E's border colour as declared, before opacity
      procedure Declared_Edge_Color (E : Edge; ER, EG, EB, EA : out Uint8) is
      begin
         case Style.Border_Color.Kind is
            when Gap_Uniform =>
               CSS_Color_To_SDL (Style.Border_Color.All_Edges, ER, EG, EB, EA);
            when Per_Edge =>
               CSS_Color_To_SDL (Style.Border_Color.Edges (E), ER, EG, EB, EA);
         end case;
      end Declared_Edge_Color;

      function Declared_Edge_Alpha (E : Edge) return Uint8 is
         ER, EG, EB, EA : Uint8;
      begin
         Declared_Edge_Color (E, ER, EG, EB, EA);
         return EA;
      end Declared_Edge_Alpha;

      --  Edge E's border colour as painted, opacity folded in
      function Edge_FColor (E : Edge) return SDL_FColor is
         ER, EG, EB, EA : Uint8;
      begin
         Declared_Edge_Color (E, ER, EG, EB, EA);
         return To_FColor (ER, EG, EB, Apply_Opacity (EA, Op));
      end Edge_FColor;

      procedure Draw_Edge_Borders is
         BW     : constant Edge_Floats :=
           [Top    => BW_Top,    Right => BW_Right,
            Bottom => BW_Bottom, Left  => BW_Left];
         Colors : Edge_Colors;
      begin
         for E in Edge loop
            if E = Edge'First or else Style.Border_Color.Kind = Per_Edge then
               Set_Edge_Color (E);
            end if;
            Colors (E) := (R, G, B, A);
         end loop;
         Render_Square_Edges
           (Renderer, Rect,
            [for E in Edge => (if Is_Visible_Edge (E, BW (E)) then BW (E) else 0.0)],
            Colors);
      end Draw_Edge_Borders;
   begin
      if Style.Display = Display_None
        or else Normalize_Visibility (Style.Visibility) = Visibility_Hidden
      then
         return;
      end if;

      Border_W := Get_Border_Width_Px (Style);
      --  Clamped as the primitives clamp, so everything below works from
      --  the radius drawn
      Radius_Px :=
        Clamp_Corner_Radii_To_Max
          (Resolve_Border_Radius_Px (Style.Border_Radius,
                                     Container_Width  => Geom.Width,
                                     Container_Height => Geom.Height),
           Float'Max (0.0,
                      Float'Min (Float (Geom.Width), Float (Geom.Height))
                      / 2.0));
      Max_Rad := Float'Max
         (Float'Max (Radius_Px.Top_Left, Radius_Px.Top_Right),
          Float'Max (Radius_Px.Bottom_Right, Radius_Px.Bottom_Left));
      Has_Radius := Max_Rad > 0.0;
      BW_Top := Float (Border_W.Top);
      BW_Right := Float (Border_W.Right);
      BW_Bottom := Float (Border_W.Bottom);
      BW_Left := Float (Border_W.Left);
      Has_Border :=
        Is_Visible_Edge (Top, BW_Top)
        or else Is_Visible_Edge (Right, BW_Right)
        or else Is_Visible_Edge (Bottom, BW_Bottom)
        or else Is_Visible_Edge (Left, BW_Left);
      Uniform_Border_Width :=
        BW_Top = BW_Right and then BW_Right = BW_Bottom and then BW_Bottom = BW_Left;
      Uniform := Radius_Px.Top_Left = Radius_Px.Top_Right
         and then Radius_Px.Top_Right = Radius_Px.Bottom_Right
         and then Radius_Px.Bottom_Right = Radius_Px.Bottom_Left;

      Rect.x := Float (Geom.X);
      Rect.y := Float (Geom.Y);
      Rect.w := Float (Geom.Width);
      Rect.h := Float (Geom.Height);

      Has_Gradient := Gradient /= null;

      --  Outline (drawn outside the border box, does not affect layout).
      --  Rendered BEFORE background/border so the widget's own background
      --  fill naturally covers the outline's inner aliased edge — same
      --  layering principle that makes border inner-edge AA work.
      if Style.Outline_Style /= Outline_None
        and then Outline_Px (Style.Outline_Width) > 0.0
      then
         declare
            --  A square one is a pixel wide at least, outside the box
            Px : constant Float := Outline_Px (Style.Outline_Width);
            OW : constant Float :=
              (if Has_Radius then Px else Float'Max (1.0, Px));
            OO : constant Float := Outline_Px (Style.Outline_Offset);
            Expand : constant Float := OO + OW;
            Outline_Outer : aliased constant SDL_FRect :=
              (x => Rect.x - Expand,
               y => Rect.y - Expand,
               w => Rect.w + 2.0 * Expand,
               h => Rect.h + 2.0 * Expand);
            Outline_Inner : aliased constant SDL_FRect :=
              (x => Rect.x - OO,
               y => Rect.y - OO,
               w => Rect.w + 2.0 * OO,
               h => Rect.h + 2.0 * OO);
            OR_Val, OG_Val, OB_Val, OA_Val : Uint8;
         begin
            CSS_Color_To_SDL (Style.Outline_Color, OR_Val, OG_Val, OB_Val, OA_Val);
            OA_Val := Apply_Opacity (OA_Val, Op);

            if Has_Radius then
               declare
                  Outer_Radii : constant Corner_Pixels :=
                    (Top_Left     => Radius_Px.Top_Left + Expand,
                     Top_Right    => Radius_Px.Top_Right + Expand,
                     Bottom_Right => Radius_Px.Bottom_Right + Expand,
                     Bottom_Left  => Radius_Px.Bottom_Left + Expand);
                  Inner_Radii : constant Corner_Pixels :=
                    (Top_Left     => Radius_Px.Top_Left + OO,
                     Top_Right    => Radius_Px.Top_Right + OO,
                     Bottom_Right => Radius_Px.Bottom_Right + OO,
                     Bottom_Left  => Radius_Px.Bottom_Left + OO);
                  --  Shared segment count so ring and fringe use identical
                  --  tessellation (prevents ray artifacts).
                  Seg : constant Positive :=
                     Segments_For_Radius
                       (Float'Max
                          (Float'Max (Outer_Radii.Top_Left,
                                      Outer_Radii.Top_Right),
                           Float'Max (Outer_Radii.Bottom_Right,
                                      Outer_Radii.Bottom_Left)));
               begin
                  Render_Rounded_Border_Ring
                    (Renderer, Outline_Outer, Outline_Inner,
                     Outer_Radii, Inner_Radii,
                     OR_Val, OG_Val, OB_Val, OA_Val,
                     Min_Segments => Seg);
                  Render_AA_Fringe
                    (Renderer, Outline_Outer, Outer_Radii,
                     OR_Val, OG_Val, OB_Val, OA_Val,
                     Min_Segments => Seg);
                  --  Shared Seg: the fringe must tessellate as the ring does.
                  Render_AA_Fringe
                    (Renderer, Outline_Inner, Inner_Radii,
                     OR_Val, OG_Val, OB_Val, OA_Val,
                     Min_Segments => Seg,
                     Inward => True);
               end;
            else
               Render_Square_Edges
                 (Renderer, Outline_Outer, [others => OW],
                  [others => (OR_Val, OG_Val, OB_Val, OA_Val)]);
            end if;
         end;
      end if;

      if Has_Radius then

         if Has_Border and then Uniform_Border_Width and then BW_Top > 0.0
           and then (for all E in Edge => Is_Visible_Edge (E, BW_Top))
         then
            --  Render border as a ring (annulus), then fill the interior.
            --  Compute segment count once from the outer radius so the
            --  ring's inner boundary and the fill share identical tessellation.
            declare
               Border_Colors : constant Edge_FColors :=
                  [for E in Edge => Edge_FColor (E)];
               Per_Edge_Colors : constant Boolean :=
                  (for some E in Edge =>
                     Border_Colors (E) /= Border_Colors (Top));
               Base_Seg : constant Positive :=
                  Segments_For_Radius
                     (if Uniform then Max_Rad
                      else Float'Max
                        (Float'Max (Radius_Px.Top_Left, Radius_Px.Top_Right),
                         Float'Max (Radius_Px.Bottom_Right, Radius_Px.Bottom_Left)));
               --  Edges of differing colours switch at each corner's
               --  midpoint, which an even count puts on a vertex
               Seg : constant Positive :=
                  (if Per_Edge_Colors then Base_Seg + Base_Seg mod 2
                   else Base_Seg);
               Inner : constant SDL_FRect :=
                  (x => Rect.x + BW_Top,
                   y => Rect.y + BW_Top,
                   w => Float'Max (0.0, Rect.w - 2.0 * BW_Top),
                   h => Float'Max (0.0, Rect.h - 2.0 * BW_Top));
               Inner_Radii : constant Corner_Pixels :=
                  (Top_Left     => Float'Max (0.0, Radius_Px.Top_Left - BW_Top),
                   Top_Right    => Float'Max (0.0, Radius_Px.Top_Right - BW_Top),
                   Bottom_Right => Float'Max (0.0, Radius_Px.Bottom_Right - BW_Top),
                   Bottom_Left  => Float'Max (0.0, Radius_Px.Bottom_Left - BW_Top));
               BR, BG, BB, BA : Uint8;
               --  The border's own alpha, before the widget's opacity is
               --  folded in. How much a border can blend is a property of
               --  the style; the panel's opacity fades border and fill
               --  alike and must not make an opaque border look absent.
               Declared_BA : Uint8;
            begin
               Set_Edge_Color (Top);
               BR := R; BG := G; BB := B; BA := A;
               case Style.Border_Color.Kind is
                  when Gap_Uniform =>
                     CSS_Color_To_SDL (Style.Border_Color.All_Edges,
                                       R, G, B, Declared_BA);
                  when Per_Edge =>
                     CSS_Color_To_SDL (Style.Border_Color.Edges (Top),
                                       R, G, B, Declared_BA);
               end case;
               R := BR; G := BG; B := BB;
               if Per_Edge_Colors then
                  Render_Rounded_Border_Ring
                     (Renderer, Rect, Inner, Radius_Px, Inner_Radii,
                      Border_Colors, Min_Segments => Seg);
                  Render_AA_Fringe
                     (Renderer, Rect, Radius_Px, Border_Colors,
                      Min_Segments => Seg);
               else
                  Render_Rounded_Border_Ring
                     (Renderer, Rect, Inner, Radius_Px, Inner_Radii,
                      R, G, B, A, Min_Segments => Seg);
                  Render_AA_Fringe
                     (Renderer, Rect, Radius_Px,
                      BR, BG, BB, BA,
                      Min_Segments => Seg);
               end if;

               if Style.Background_Color.Kind /= Named
                  or else Style.Background_Color.Name /= Transparent
               then
                  CSS_Color_To_SDL (Style.Background_Color, R, G, B, A);
                  A := Apply_Opacity (A, Op);
                  if Inner.w > 0.0 and then Inner.h > 0.0 then
                     if Uniform then
                        Render_Rounded_Rect
                           (Renderer, Inner,
                            Float'Max (0.0, Max_Rad - BW_Top), R, G, B, A,
                            Min_Segments => Seg);
                     else
                        Render_Rounded_Rect
                           (Renderer, Inner, Inner_Radii, R, G, B, A,
                            Min_Segments => Seg);
                     end if;

                     --  Carry the fill one pixel outward over the ring.
                     --  The inward fringe below is drawn in the border's
                     --  colour, so a translucent border cannot blend a
                     --  contrasting fill into what lies behind it: the edge
                     --  steps straight from backdrop to fill and the curve
                     --  reads as stairs. Fading the fill outward supplies
                     --  the intermediate pixel that the border cannot.
                     --  Weighted by what the border cannot supply: an
                     --  opaque border already stands between the fill and
                     --  the backdrop, and fading the fill over it would
                     --  eat a one-pixel border. A transparent one supplies
                     --  nothing, so the fill carries the whole blend.
                     if Per_Edge_Colors then
                        if not Has_Gradient then
                           declare
                              function Fill_Alpha (E : Edge) return Uint8 is
                                (Uint8 (Float (A)
                                   * (1.0 - Float (Declared_Edge_Alpha (E))
                                              / 255.0)));
                              Fill : constant Edge_FColors :=
                                 [for E in Edge =>
                                    To_FColor (R, G, B, Fill_Alpha (E))];
                           begin
                              if (for some E in Edge => Fill (E).a > 0.0)
                              then
                                 Render_AA_Fringe
                                    (Renderer, Inner, Inner_Radii, Fill,
                                     Min_Segments => Seg);
                              end if;
                           end;
                        end if;
                     elsif not Has_Gradient and then Declared_BA < 255 then
                        declare
                           Blend : constant Float :=
                              1.0 - Float (Declared_BA) / 255.0;
                           FA : constant Uint8 :=
                              Uint8 (Float (A) * Blend);
                        begin
                           if FA > 0 then
                              Render_AA_Fringe
                                 (Renderer, Inner, Inner_Radii, R, G, B, FA,
                                  Min_Segments => Seg);
                           end if;
                        end;
                     end if;
                  end if;
               end if;

               --  The gradient draws over background-color and under the inner AA fringe.
               if Has_Gradient
                 and then Inner.w > 0.0 and then Inner.h > 0.0
               then
                  if Uniform then
                     Render_Gradient_Rounded_Rect
                       (Renderer, Inner,
                        (Top_Left     => Float'Max (0.0, Max_Rad - BW_Top),
                         Top_Right    => Float'Max (0.0, Max_Rad - BW_Top),
                         Bottom_Right => Float'Max (0.0, Max_Rad - BW_Top),
                         Bottom_Left  => Float'Max (0.0, Max_Rad - BW_Top)),
                        Gradient.all, Op,
                        Min_Segments => Seg);
                  else
                     Render_Gradient_Rounded_Rect
                       (Renderer, Inner, Inner_Radii,
                        Gradient.all, Op,
                        Min_Segments => Seg);
                  end if;
               end if;
               if Paint_Layers /= null then
                  Paint_Layers (Inner, Inner_Radii);
               end if;

               --  Inner AA fringe (always render — smooths border inner
               --  edge regardless of background transparency)
               if Inner.w > 0.0 and then Inner.h > 0.0 then
                  if Per_Edge_Colors then
                     Render_AA_Fringe
                        (Renderer, Inner, Inner_Radii, Border_Colors,
                         Min_Segments => Seg,
                         Inward => True);
                  else
                     Render_AA_Fringe
                        (Renderer, Inner, Inner_Radii,
                         BR, BG, BB, BA,
                         Min_Segments => Seg,
                         Inward => True);
                  end if;
               end if;
            end;

         else
            --  Rounded corners with sides of differing width, or a side
            --  not drawn: the background under the whole box, then a ring
            --  whose inner corners are the outer radius less each side's
            --  width, as CSS shapes them.
            declare
               function Drawn (E : Edge; W : Float) return Float is
                 (if Is_Visible_Edge (E, W) then W else 0.0);
               W_T : constant Float := Drawn (Top, BW_Top);
               W_R : constant Float := Drawn (Right, BW_Right);
               W_B : constant Float := Drawn (Bottom, BW_Bottom);
               W_L : constant Float := Drawn (Left, BW_Left);
               Shown : constant Edge_Flags :=
                  [Top => W_T > 0.0, Right => W_R > 0.0,
                   Bottom => W_B > 0.0, Left => W_L > 0.0];
               Colors : constant Edge_FColors :=
                  [for E in Edge =>
                     (if Shown (E) then Edge_FColor (E)
                      else (Edge_FColor (E) with delta a => 0.0))];
               Inner : constant SDL_FRect :=
                  (x => Rect.x + W_L,
                   y => Rect.y + W_T,
                   w => Float'Max (0.0, Rect.w - W_L - W_R),
                   h => Float'Max (0.0, Rect.h - W_T - W_B));
               function Less (R, W : Float) return Float is
                 (Float'Max (0.0, R - W));
               Raw_RX : constant Corner_Pixels :=
                  (Top_Left     => Less (Radius_Px.Top_Left, W_L),
                   Top_Right    => Less (Radius_Px.Top_Right, W_R),
                   Bottom_Right => Less (Radius_Px.Bottom_Right, W_R),
                   Bottom_Left  => Less (Radius_Px.Bottom_Left, W_L));
               Raw_RY : constant Corner_Pixels :=
                  (Top_Left     => Less (Radius_Px.Top_Left, W_T),
                   Top_Right    => Less (Radius_Px.Top_Right, W_T),
                   Bottom_Right => Less (Radius_Px.Bottom_Right, W_B),
                   Bottom_Left  => Less (Radius_Px.Bottom_Left, W_B));
               --  Two radii sharing a side of the inner rect, scaled down
               --  together when a wide border leaves them too little of it
               function Fit (A, B, Span : Float) return Float is
                 (if A + B > Span then Span / (A + B) else 1.0);
               X_Top    : constant Float :=
                  Fit (Raw_RX.Top_Left, Raw_RX.Top_Right, Inner.w);
               X_Bottom : constant Float :=
                  Fit (Raw_RX.Bottom_Left, Raw_RX.Bottom_Right, Inner.w);
               Y_Left   : constant Float :=
                  Fit (Raw_RY.Top_Left, Raw_RY.Bottom_Left, Inner.h);
               Y_Right  : constant Float :=
                  Fit (Raw_RY.Top_Right, Raw_RY.Bottom_Right, Inner.h);
               Inner_RX : constant Corner_Pixels :=
                  (Top_Left     => Raw_RX.Top_Left * X_Top,
                   Top_Right    => Raw_RX.Top_Right * X_Top,
                   Bottom_Right => Raw_RX.Bottom_Right * X_Bottom,
                   Bottom_Left  => Raw_RX.Bottom_Left * X_Bottom);
               Inner_RY : constant Corner_Pixels :=
                  (Top_Left     => Raw_RY.Top_Left * Y_Left,
                   Top_Right    => Raw_RY.Top_Right * Y_Right,
                   Bottom_Right => Raw_RY.Bottom_Right * Y_Right,
                   Bottom_Left  => Raw_RY.Bottom_Left * Y_Left);
               Base_Seg : constant Positive := Segments_For_Radius (Max_Rad);
               --  Even, so each corner's colour change falls on a vertex
               Seg : constant Positive := Base_Seg + Base_Seg mod 2;
            begin
               if Style.Background_Color.Kind /= Named
                  or else Style.Background_Color.Name /= Transparent
               then
                  CSS_Color_To_SDL (Style.Background_Color, R, G, B, A);
                  A := Apply_Opacity (A, Op);
                  if not Has_Border then
                     if Uniform then
                        Render_Rounded_Rect
                          (Renderer, Rect, Max_Rad, R, G, B, A);
                     else
                        Render_Rounded_Rect
                          (Renderer, Rect, Radius_Px, R, G, B, A);
                     end if;
                     if not Has_Gradient then
                        Render_AA_Fringe (Renderer, Rect, Radius_Px, R, G, B, A);
                     end if;
                  else
                     --  Tessellated as the ring, so no fill shows past it
                     if Uniform then
                        Render_Rounded_Rect
                          (Renderer, Rect, Max_Rad, R, G, B, A,
                           Min_Segments => Seg);
                     else
                        Render_Rounded_Rect
                          (Renderer, Rect, Radius_Px, R, G, B, A,
                           Min_Segments => Seg);
                     end if;
                     --  The fill fringes only the sides no border covers:
                     --  under one it would show as a rim of fill colour
                     --  outside the border
                     if not Has_Gradient
                       and then (for some E in Edge => not Shown (E))
                     then
                        Render_Edge_Fringe
                          (Renderer, Rect, Radius_Px, Radius_Px,
                           [for E in Edge =>
                              To_FColor (R, G, B,
                                         (if Shown (E) then 0 else A))],
                           Shown, Seg);
                     end if;
                  end if;
               end if;

               --  With a border, tessellated as the ring and fringed only on
               --  the sides it leaves bare: under it, the gradient's fringe
               --  would show as a rim outside it
               if Has_Gradient then
                  Render_Gradient_Rounded_Rect
                    (Renderer, Rect, Radius_Px,
                     Gradient.all, Op,
                     Min_Segments => (if Has_Border then Seg else 0));
                  if (for some E in Edge => not Shown (E)) then
                     Render_Gradient_AA_Fringe
                       (Renderer, Rect, Radius_Px,
                        Gradient.all, Op,
                        Min_Segments => (if Has_Border then Seg else 0),
                        Bordered     => Shown);
                  end if;
               end if;
               if Paint_Layers /= null then
                  Paint_Layers (Rect, Radius_Px);
               end if;

               if Has_Border then
                  Render_Edge_Ring
                    (Renderer, Rect, Radius_Px, Inner, Inner_RX, Inner_RY,
                     Colors, Shown, Seg);
                  Render_Edge_Fringe
                    (Renderer, Rect, Radius_Px, Radius_Px, Colors, Shown, Seg);
                  if Inner.w > 0.0 and then Inner.h > 0.0 then
                     Render_Edge_Fringe
                       (Renderer, Inner, Inner_RX, Inner_RY, Colors, Shown,
                        Seg, Inward => True);
                  end if;
               end if;
            end;
         end if;

      else
         --  No border radius: use fast SDL rect primitives

         if Style.Background_Color.Kind /= Named
            or else Style.Background_Color.Name /= Transparent
         then
            CSS_Color_To_SDL (Style.Background_Color, R, G, B, A);
            A := Apply_Opacity (A, Op);
            Fill_Rects (Renderer, [Rect], (R, G, B, A));
         end if;

         if Has_Gradient then
            Render_Gradient_Rect
              (Renderer, Rect, Gradient.all, Op);
         end if;
         if Paint_Layers /= null then
            Paint_Layers (Rect, Radius_Px);
         end if;

         if Has_Border then
            Draw_Edge_Borders;
         end if;
      end if;

   end Render_Panel;

   procedure Render_Text_Item (
      Ctx : in out Render_Context;
      It  : in out Item)
   is
      use type Adi.Font.Font_Attributes;

      Content    : constant String := To_String (It.Text_Content);
      Style      : Resolved_Style renames Ref (It.Computed_Style).all;
      Geom       : Rectangle renames It.Geometry;
      Text_Obj   : TTF_Text_Access;
      Font       : TTF_Font_Access;
      Prev_Font  : constant TTF_Font_Access := It.Cached_Font;
      Font_Sz    : Float;
      Font_Attrs : Adi.Font.Font_Attributes;
      Font_Key_Changed : Boolean;
      R, G, B, A : Uint8;
      Success    : Adi.SDL.C_bool;
      Text_Size  : Size_2D;
      Deco_Rect  : aliased SDL_FRect;
      Text_Draw_X : Pixel_Type;
      Text_Draw_Y : Pixel_Type;
      Deco_X     : Pixel_Type;
      Deco_W     : Pixel_Type;
      Deco_H     : Pixel_Type;
      Deco_Y     : Pixel_Type;
      Deco_Offset_Y : Pixel_Type;
      Deco_Y_Raw : Pixel_Type;
      Ascent_Px  : Pixel_Type;
      Descent_Px : Pixel_Type;
      Baseline_Y_I : Integer;
      Deco_Y_I     : Integer;
      Deco_H_I     : Integer;
      Draw_Underline : constant Boolean :=
        (Style.Text_Decoration = Decoration_Underline);
      Draw_Overline : constant Boolean :=
        (Style.Text_Decoration = Decoration_Overline);
      Draw_Strike : constant Boolean :=
        (Style.Text_Decoration = Decoration_Line_Through);
      Manual_Decoration : constant Boolean :=
        Draw_Underline or else Draw_Overline or else Draw_Strike;
      Engine     : TTF_TextEngine_Access;
      Renderer   : constant SDL_Renderer_Ptr := Get_Renderer (Ctx);
   begin
      if Style.Display = Display_None
        or else Normalize_Visibility (Style.Visibility) = Visibility_Hidden
        or else Content'Length = 0
      then
         return;
      end if;

      --  Sub-pixel text geometry must render nothing; otherwise clip can
      --  be skipped and text may reappear when constrained to zero height.
      if not Has_Visible_Area (Geom) then
         return;
      end if;

      Engine := Get_Text_Engine (Ctx);
      if Engine = null then
         Adi.Log.Error ("Failed to create text engine");
         return;
      end if;

      Font_Sz := Float (Font_Length_To_Px (Style.Font_Size, Container_Size => Geom.Height));
      if Font_Sz = 0.0 then
         Font_Sz := Adi.Font.Default_Font_Size_Px;
      end if;

      --  Line skip is part of the font's identity, not something set on
      --  it afterwards: SDL applies it to every TTF_Text the font owns, so
      --  a shared instance cannot carry two line-heights at once. Asking
      --  for it here also means Cached_Font_Attrs notices when it changes.
      Font_Attrs := Adi.Font.Make_Attributes
        (Family     => Style.Font_Family,
         Size       => Font_Sz,
         Weight     => Style.Font_Weight,
         Style      => Style.Font_Style,
         Decoration =>
           (if Manual_Decoration then Decoration_None else Style.Text_Decoration),
         Line_Skip  =>
           Adi.Font.Line_Skip_Override (Style.Line_Height, Pixel_Type (Font_Sz)),
         Wrap_Align =>
           Adi.Font.Wrap_Alignment_For
             (Style.Text_Align, It.Wrap_Text, Style.Direction));

      Font_Key_Changed :=
        It.Cached_Font = null
        or else It.Cached_Font_Attrs /= Font_Attrs;

      if Font_Key_Changed then
         Font := Adi.Font.Get_TTF_Font (Font_Attrs);
         if Font = null then
            return;
         end if;

         --  Pinned before the old pin is dropped, so a key that resolves
         --  to the face already held never passes through zero.
         Adi.Font.Pin_Face (Font);
         Adi.Font.Unpin_Face (Prev_Font);

         It.Cached_Font := Font;
         It.Cached_Font_Attrs := Font_Attrs;
      else
         Font := It.Cached_Font;
      end if;

      --  A line-height change arrives as a different font, so
      --  Font_Key_Changed above has already dropped or re-pointed the
      --  cached text. Nothing here mutates the font.

      Adi.Font.Cover (Font, Content (Content'First .. Adi.C_Text.Shown_Last (Content)));

      --  One made in another window, or in one gone, is not this
      --  window's to draw with.
      Text_Obj := Text_Object (Ctx, It.Cached_TTF_Text);
      if Text_Obj = null then
         Release_Text (It.Cached_TTF_Text);
      end if;

      if Text_Obj /= null and then (Font_Key_Changed or else Prev_Font /= Font) then
         Success := TTF_SetTextFont (Text_Obj, Font);
         if not Boolean (Success) then
            Release_Text (It.Cached_TTF_Text);
            Text_Obj := null;
         end if;
      end if;

      if Text_Obj = null then
         It.Cached_TTF_Text := Create_Text (Ctx, Font, Content);
         Text_Obj := Text_Object (Ctx, It.Cached_TTF_Text);

         if Text_Obj = null then
            It.Cached_Text_String := Null_Unbounded_String;
            Adi.Log.Error ("Failed to create text object");
            return;
         end if;

         It.Cached_Text_String := To_Unbounded_String (Content);

      elsif It.Cached_Text_String /= It.Text_Content then
         declare
            procedure Set (Text : Interfaces.C.Strings.chars_ptr; Length : size_t) is
            begin
               Success := TTF_SetTextString (Text_Obj, Text, Length);
            end Set;
         begin
            Adi.C_Text.With_Text (Content, Set'Access);
         end;
         It.Cached_Text_String := It.Text_Content;
      end if;

      --  One run in the direction its owner gave it, else its box and
      --  first strong character give. In an ltr box that is INVALID, the
      --  shaper's guess, which a text never given another already has:
      --  SDL_ttf returns at once. SDL_ttf built without HarfBuzz refuses
      --  rtl, and the text keeps the font's direction.
      if not Boolean
        (TTF_SetTextDirection
           (Text_Obj,
            (case (if Adi.Bidi."/=" (It.Shaping, Adi.Bidi.Shape_Default) then It.Shaping
                   else Adi.Bidi.Shaping_Direction
                          (Content, Style.Direction, Style.Unicode_Bidi)) is
                when Adi.Bidi.Shape_Default => TTF_DIRECTION_INVALID,
                when Adi.Bidi.Shape_LTR     => TTF_DIRECTION_LTR,
                when Adi.Bidi.Shape_RTL     => TTF_DIRECTION_RTL)))
      then
         null;
      end if;

      CSS_Color_To_SDL (Style.Color, R, G, B, A);
      A := Apply_Opacity (A, Float (Style.Opacity));
      Success := TTF_SetTextColor (Text_Obj, R, G, B, A);

      --  Configure wrapping per item, at the same effective width the
      --  measurement used: below the widest word the text overflows
      --  rather than breaking mid-word, which is what layout reserved
      --  room for.
      if It.Wrap_Text and then Is_Visible_Px (Geom.Width) then
         Success := TTF_SetTextWrapWidth
           (Text_Obj,
            int (Device_Round (Effective_Wrap_Width (Font_Attrs, Content, Geom.Width))));
      else
         Success := TTF_SetTextWrapWidth (Text_Obj, 0);
      end if;
      --  Unwrapped, a right-to-left text keeps the space it ends with at
      --  its left, where its measured width has it.
      SDL_Assert
        (TTF_SetTextWrapWhitespaceVisible
           (Text_Obj,
            Adi.SDL.C_bool
              (not It.Wrap_Text
                 and then (case It.Shaping is
                              when Adi.Bidi.Shape_RTL     => True,
                              when Adi.Bidi.Shape_LTR     => False,
                              when Adi.Bidi.Shape_Default =>
                                Adi.Bidi.Is_Shaped_RTL
                                  (Content, Style.Direction, Style.Unicode_Bidi)))),
         "TTF_SetTextWrapWhitespaceVisible");

      --  No clip to the item's own box here. Text that does not fit is
      --  drawn outside it, which is what overflow: visible means; the
      --  widget's own overflow and its ancestors' already clip when they
      --  ask for it.

      --  Draw the text (snap to integer pixels to avoid sub-pixel blurring)
      Text_Draw_X := Pixel_Type (Float'Floor (Float (Geom.X + It.Text_Offset_X)));
      Text_Draw_Y := Pixel_Type (Float'Floor (Float (Geom.Y + It.Text_Offset_Y)));

      --  SDL_ttf text decorations (underline/strikethrough) can render with
      --  incorrect RGB in renderer text-engine path; keep draw color aligned.
      SDL_Assert (SDL_SetRenderDrawColor (Renderer, R, G, B, A),
                  "SDL_SetRenderDrawColor");
      Success := TTF_DrawRendererText
        (Text_Obj,
         C_float (Text_Draw_X),
         C_float (Text_Draw_Y));

      --  SDL_ttf's renderer text engine fills decorations white; drawn here in
      --  the text colour.
      if Manual_Decoration then
         Text_Size := Adi.Font.Measure_Text (Attrs => Font_Attrs, Content => Content);
         Deco_W := Pixel_Type'Min (Geom.Width, Pixel_Type'Max (0.0, Text_Size.Width));
         Deco_H := Pixel_Type'Max
           (1.0,
            Pixel_Type
                  (Float'Ceiling
                     (Float (Pixel_Type'Max (1.0, Pixel_Type (Font_Sz) / 14.0)))));
         Deco_H_I := Integer (Float'Ceiling (Float (Deco_H)));
         if Deco_H_I < 1 then
            Deco_H_I := 1;
         end if;
         Deco_H := Pixel_Type (Deco_H_I);

         Ascent_Px := Pixel_Type (TTF_GetFontAscent (Font));
         Descent_Px := Pixel_Type (TTF_GetFontDescent (Font));
         if Descent_Px < 0.0 then
            Descent_Px := -Descent_Px;
         end if;

         if Draw_Underline then
            Deco_Y_Raw :=
              Ascent_Px
              + Pixel_Type'Max (1.0, Descent_Px * 0.55)
              - Deco_H / 2.0;
         elsif Draw_Overline then
            --  Place overline near the ascent top (not x-height), slightly
            --  inset to avoid clipping while keeping it visibly high.
            Deco_Y_Raw :=
              Pixel_Type'Max
                (1.0,
                 Ascent_Px * 0.12
                 - Deco_H / 2.0);
         else
            Deco_Y_Raw :=
              --  Place strike-through around the visual middle of lowercase
              --  glyph bodies (closer to x-height center than ascent top).
              Ascent_Px * 0.72
              - Deco_H / 2.0;
         end if;

         if Deco_W > 0.0 and then Deco_H > 0.0 then
            --  Clamp relative offset against already clamped text origin, then
            --  clamp again for final target placement to avoid scroll jitter.
            Deco_Offset_Y := Pixel_Type (Float'Floor (Float (Deco_Y_Raw)));
            Deco_X := Pixel_Type (Float'Floor (Float (Text_Draw_X)));
            Deco_Y_I := Device_Floor (Text_Draw_Y + Deco_Offset_Y);

            if Draw_Underline then
               Baseline_Y_I := Device_Floor (Text_Draw_Y + Ascent_Px);
               --  After all integer roundings, keep at least 1 px gap from
               --  text baseline to underline top.
               if Deco_Y_I - Baseline_Y_I < 1 then
                  Deco_Y_I := Baseline_Y_I + 1;
               end if;
            elsif Draw_Overline then
               declare
                  Ascent_Top_I : constant Integer := Device_Floor (Text_Draw_Y);
               begin
                  --  After all integer roundings, keep at least 1 px gap from
                  --  the ascent top to overline top.
                  if Deco_Y_I - Ascent_Top_I < 1 then
                     Deco_Y_I := Ascent_Top_I + 1;
                  end if;
               end;
            end if;

            Deco_Y := Pixel_Type (Deco_Y_I);

            Deco_W := Pixel_Type'Max (1.0, Pixel_Type (Float'Ceiling (Float (Deco_W))));

            Deco_Rect :=
              (x => Float (Deco_X),
               y => Float (Deco_Y),
               w => Float (Deco_W),
               h => Float (Deco_H));

            Fill_Rects (Renderer, [Deco_Rect], (R, G, B, A));
         end if;
      end if;

   end Render_Text_Item;

   --  Render a texture clipped to a rounded rectangle via UV-mapped
   --  triangle-fan geometry.  When all radii are < 1 px the image is
   --  rendered as a plain textured quad for speed.

   procedure Render_Rounded_Image
      (Renderer     : SDL_Renderer_Ptr;
       Rect         : SDL_FRect;
       Radii        : Corner_Pixels;
       Texture      : SDL_Texture_Ptr;
       Src_U0       : Float := 0.0;
       Src_V0       : Float := 0.0;
       Src_U1       : Float := 1.0;
       Src_V1       : Float := 1.0;
       Opacity      : Float := 1.0;
       Tint_R       : Float := 1.0;
       Tint_G       : Float := 1.0;
       Tint_B       : Float := 1.0)
   is
      Max_Dim : constant Float := Half_Min_Dimension_Non_Neg (Rect);
      Clamped_Radii : constant Corner_Pixels :=
        Clamp_Corner_Radii_To_Max (Radii, Max_Dim);
      R_TL : constant Float := Clamped_Radii.Top_Left;
      R_TR : constant Float := Clamped_Radii.Top_Right;
      R_BR : constant Float := Clamped_Radii.Bottom_Right;
      R_BL : constant Float := Clamped_Radii.Bottom_Left;

      Max_R : constant Float :=
         Float'Max (Float'Max (R_TL, R_TR), Float'Max (R_BR, R_BL));

      Num_Seg : constant Positive := Segments_For_Radius (Max_R);

      N_Outline     : constant Natural := 4 * (Num_Seg + 1);
      Total_Verts   : constant Natural := N_Outline + 1;
      Total_Indices : constant Natural := N_Outline * 3;

      Verts : SDL_Vertex_Array (0 .. Total_Verts - 1);
      Idxs  : Int_Array (0 .. Total_Indices - 1);

      VI : Natural := 0;
      II : Natural := 0;

      FC : constant SDL_FColor := (r => Tint_R, g => Tint_G, b => Tint_B, a => Opacity);

      X0 : constant Float := Rect.x;
      Y0 : constant Float := Rect.y;
      X1 : constant Float := Rect.x + Rect.w;
      Y1 : constant Float := Rect.y + Rect.h;

      Inv_W : constant Float := (if Rect.w > 0.0 then 1.0 / Rect.w else 0.0);
      Inv_H : constant Float := (if Rect.h > 0.0 then 1.0 / Rect.h else 0.0);

      DU : constant Float := Src_U1 - Src_U0;
      DV : constant Float := Src_V1 - Src_V0;

      procedure Add_Vertex (X, Y : Float) is
      begin
         Verts (VI) := (position  => (x => X, y => Y),
                        color     => FC,
                        tex_coord => (x => Src_U0 + (X - X0) * Inv_W * DU,
                                      y => Src_V0 + (Y - Y0) * Inv_H * DV));
         VI := VI + 1;
      end Add_Vertex;

      procedure Add_Triangle (IA, IB, IC : Natural) is
      begin
         Idxs (II)     := int (IA);
         Idxs (II + 1) := int (IB);
         Idxs (II + 2) := int (IC);
         II := II + 3;
      end Add_Triangle;

      Center_Idx    : Natural;
      First_Outline : Natural;
      Step : constant Float := Ada.Numerics.Pi / 2.0 / Float (Num_Seg);
      Unused : Adi.SDL.C_bool;
   begin
      if not Is_Visible_FRect (Rect) then
         return;
      end if;

      if Max_R < 1.0 then
         declare
            Q : SDL_Vertex_Array (0 .. 3);
            QI : Int_Array (0 .. 5) := [0, 1, 2, 0, 2, 3];
         begin
            Q (0) := (position => (x => X0, y => Y0), color => FC,
                      tex_coord => (x => Src_U0, y => Src_V0));
            Q (1) := (position => (x => X1, y => Y0), color => FC,
                      tex_coord => (x => Src_U1, y => Src_V0));
            Q (2) := (position => (x => X1, y => Y1), color => FC,
                      tex_coord => (x => Src_U1, y => Src_V1));
            Q (3) := (position => (x => X0, y => Y1), color => FC,
                      tex_coord => (x => Src_U0, y => Src_V1));
            Unused := SDL_SetTextureBlendMode (Texture, SDL_BLENDMODE_BLEND);
            Unused := SDL_RenderGeometry
               (Renderer, Texture, Q (0)'Access, 4, QI (0)'Access, 6);
            return;
         end;
      end if;

      Center_Idx := VI;
      Add_Vertex ((X0 + X1) / 2.0, (Y0 + Y1) / 2.0);

      First_Outline := VI;

      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               Ada.Numerics.Pi + Float (I) * Step;
         begin
            Add_Vertex (X0 + R_TL + R_TL * Cos (Angle),
                        Y0 + R_TL + R_TL * Sin (Angle));
         end;
      end loop;

      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               3.0 * Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Vertex (X1 - R_TR + R_TR * Cos (Angle),
                        Y0 + R_TR + R_TR * Sin (Angle));
         end;
      end loop;

      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float := Float (I) * Step;
         begin
            Add_Vertex (X1 - R_BR + R_BR * Cos (Angle),
                        Y1 - R_BR + R_BR * Sin (Angle));
         end;
      end loop;

      for I in 0 .. Num_Seg loop
         declare
            Angle : constant Float :=
               Ada.Numerics.Pi / 2.0 + Float (I) * Step;
         begin
            Add_Vertex (X0 + R_BL + R_BL * Cos (Angle),
                        Y1 - R_BL + R_BL * Sin (Angle));
         end;
      end loop;

      for I in 0 .. N_Outline - 1 loop
         declare
            Next_I : constant Natural := (I + 1) mod N_Outline;
         begin
            Add_Triangle (Center_Idx,
                          First_Outline + I,
                          First_Outline + Next_I);
         end;
      end loop;

      Unused := SDL_SetTextureBlendMode (Texture, SDL_BLENDMODE_BLEND);
      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");

      Unused := SDL_RenderGeometry
         (Renderer     => Renderer,
          Texture      => Texture,
          Vertices     => Verts (0)'Access,
          Num_Vertices => int (VI),
          Indices      => Idxs (0)'Access,
          Num_Indices  => int (II));
   end Render_Rounded_Image;

   procedure Render_Image_Item (
      Ctx        : in out Render_Context;
      Geom       : Rectangle;
      Source     : Image_Handle;
      Style      : Resolved_Style)
   is
      Renderer   : constant SDL_Renderer_Ptr := Get_Renderer (Ctx);
      Color_Tint : constant Boolean :=
        Adi.Image.Is_Tintable (Source);
      Texture          : SDL_Texture_Ptr;
      Img_W, Img_H     : Pixel_Type;
      Req_W, Req_H     : Pixel_Type;
      Dst_X, Dst_Y     : Pixel_Type;
      Dst_W, Dst_H     : Pixel_Type;
      Scale_X, Scale_Y : Float;
      Dst_Rect         : aliased SDL_FRect;
      Tex_W_F, Tex_H_F : aliased Float := 0.0;
      U0, V0, U1, V1  : Float;
      Radius_Px        : Corner_Pixels;
      Max_Rad          : Float;
      Success          : Adi.SDL.C_bool;
      Prev_Clip        : aliased Adi.SDL.SDL_Rect;
      Clip_Rect        : aliased Adi.SDL.SDL_Rect;
      Clip_Was_Enabled : Boolean := False;
      Clip_Saved       : Boolean := False;
      Clip_Replaced    : Boolean := False;
      Use_Clip         : constant Boolean :=
        Renderer /= null and then Has_Visible_Area (Geom);
      X1, Y1, X2, Y2   : Integer;
   begin
      if Style.Display = Display_None
        or else Normalize_Visibility (Style.Visibility) = Visibility_Hidden
      then
         return;
      end if;

      if not Has_Visible_Area (Geom) then
         return;
      end if;

      if not Is_Valid (Source) then
         return;
      end if;

      Get_Size (Source, Img_W, Img_H);
      if not Is_Visible_Px (Img_W) or else not Is_Visible_Px (Img_H) then
         return;
      end if;

      Radius_Px :=
        Resolve_Border_Radius_Px (Style.Border_Radius,
                                   Container_Width  => Geom.Width,
                                   Container_Height => Geom.Height);
      Max_Rad := Float'Max
         (Float'Max (Radius_Px.Top_Left, Radius_Px.Top_Right),
          Float'Max (Radius_Px.Bottom_Right, Radius_Px.Bottom_Left));

      U0 := 0.0; V0 := 0.0; U1 := 1.0; V1 := 1.0;

      case Style.Object_Fit is
         when Fit_Fill =>
            Dst_X := Geom.X;
            Dst_Y := Geom.Y;
            Dst_W := Geom.Width;
            Dst_H := Geom.Height;

         when Fit_Cover =>
            --  Fill geometry preserving aspect ratio, crop via UV
            Dst_X := Geom.X;
            Dst_Y := Geom.Y;
            Dst_W := Geom.Width;
            Dst_H := Geom.Height;
            if Has_Visible_Area (Geom) then
               declare
                  Img_Asp  : constant Float :=
                     Float (Img_W) / Float (Img_H);
                  Geom_Asp : constant Float :=
                     Float (Geom.Width) / Float (Geom.Height);
               begin
                  if Img_Asp > Geom_Asp then
                     --  Image wider: crop sides
                     declare
                        U_Span : constant Float := Geom_Asp / Img_Asp;
                     begin
                        U0 := (1.0 - U_Span) / 2.0;
                        U1 := U0 + U_Span;
                     end;
                  else
                     --  Image taller: crop top/bottom
                     declare
                        V_Span : constant Float := Img_Asp / Geom_Asp;
                     begin
                        V0 := (1.0 - V_Span) / 2.0;
                        V1 := V0 + V_Span;
                     end;
                  end if;
               end;
            end if;

         when Fit_Contain =>
            Scale_X := Float (Geom.Width) / Float (Img_W);
            Scale_Y := Float (Geom.Height) / Float (Img_H);
            declare
               S : constant Float := Float'Min (Scale_X, Scale_Y);
            begin
               Dst_W := Pixel_Type (Float (Img_W) * S);
               Dst_H := Pixel_Type (Float (Img_H) * S);
            end;
            Dst_X := Geom.X + (Geom.Width - Dst_W) / 2.0;
            Dst_Y := Geom.Y + (Geom.Height - Dst_H) / 2.0;

         when Fit_None =>
            Dst_W := Img_W;
            Dst_H := Img_H;
            Dst_X := Geom.X;
            Dst_Y := Geom.Y;

         when Fit_Scale_Down =>
            if Img_W > Geom.Width
               or Img_H > Geom.Height
            then
               Scale_X := Float (Geom.Width) / Float (Img_W);
               Scale_Y := Float (Geom.Height) / Float (Img_H);
               declare
                  S : constant Float := Float'Min (Scale_X, Scale_Y);
               begin
                  Dst_W := Pixel_Type (Float (Img_W) * S);
                  Dst_H := Pixel_Type (Float (Img_H) * S);
               end;
            else
               Dst_W := Img_W;
               Dst_H := Img_H;
            end if;
            Dst_X := Geom.X + (Geom.Width - Dst_W) / 2.0;
            Dst_Y := Geom.Y + (Geom.Height - Dst_H) / 2.0;
      end case;

      if Style.Object_Fit /= Fit_Fill and Style.Object_Fit /= Fit_Cover then
         case Style.Object_Position.Kind is
            when Keyword_Pos =>
               case Style.Object_Position.H_Keyword is
                  when Pos_Left   => Dst_X := Geom.X;
                  when Pos_Center => null;
                  when Pos_Right  => Dst_X := Geom.X + Geom.Width - Dst_W;
                  when others     => null;
               end case;
               case Style.Object_Position.V_Keyword is
                  when Pos_Top    => Dst_Y := Geom.Y;
                  when Pos_Center => null;
                  when Pos_Bottom => Dst_Y := Geom.Y + Geom.Height - Dst_H;
                  when others     => null;
               end case;
            when Length_Pos =>
               Dst_X := Geom.X +
                  Length_To_Px (Style.Object_Position.X_Offset, Geom.Width);
               Dst_Y := Geom.Y +
                  Length_To_Px (Style.Object_Position.Y_Offset, Geom.Height);
         end case;
      end if;

      --  Snap image target geometry to integral pixels to avoid sub-pixel
      --  filtering blur for fine SVG details.
      Dst_X := Pixel_Type (Float'Floor (Float (Dst_X)));
      Dst_Y := Pixel_Type (Float'Floor (Float (Dst_Y)));
      Dst_W := Pixel_Type (Float'Ceiling (Float (Dst_W)));
      Dst_H := Pixel_Type (Float'Ceiling (Float (Dst_H)));
      if Dst_W < 1.0 then
         Dst_W := 1.0;
      end if;
      if Dst_H < 1.0 then
         Dst_H := 1.0;
      end if;

      Req_W := Dst_W;
      Req_H := Dst_H;
      if Style.Object_Fit = Fit_Cover and then Img_W > 0.0 and then Img_H > 0.0 then
         declare
            Img_Asp : constant Float := Float (Img_W) / Float (Img_H);
            Dst_Asp : constant Float := Float (Dst_W) / Float (Dst_H);
         begin
            if Img_Asp > Dst_Asp then
               Req_H := Dst_H;
               Req_W := Pixel_Type (Float (Req_H) * Img_Asp);
            else
               Req_W := Dst_W;
               Req_H := Pixel_Type (Float (Req_W) / Img_Asp);
            end if;
         end;
      end if;

      --  The lease lasts the whole draw. Every step below reads the
      --  texture again -- its size, its clip, its modulation, its
      --  rendering -- and the image's textures are evictable, so a
      --  pointer taken now and used later would outlive what it names.
      declare
         Lease : constant Adi.Texture_Cache.Texture_Ref :=
           Adi.Image.Acquire_Texture (Source, Ctx, Req_W, Req_H);
      begin
         Texture := Lease.Texture;
         if Texture = null then
            return;
         end if;


         Tex_W_F := Float (Img_W);
         Tex_H_F := Float (Img_H);
         Success := SDL_GetTextureSize (Texture, Tex_W_F'Access, Tex_H_F'Access);
         if not Boolean (Success) or else Tex_W_F <= 0.0 or else Tex_H_F <= 0.0 then
            Tex_W_F := Float (Img_W);
            Tex_H_F := Float (Img_H);
         end if;

         Dst_Rect.x := Float (Dst_X);
         Dst_Rect.y := Float (Dst_Y);
         Dst_Rect.w := Float (Dst_W);
         Dst_Rect.h := Float (Dst_H);

         --  Clip image rendering to item bounds so object-fit:none and oversized
         --  images are cropped instead of bleeding outside the widget viewport.
         if Use_Clip then
            Save_Clip (Renderer, Prev_Clip'Access, Clip_Was_Enabled, Clip_Saved,
               Image_Item);
            Clip_Replaced := Can_Replace_Clip (Clip_Was_Enabled, Clip_Saved);
         end if;

         if Clip_Replaced then
            X1 := Device_Floor (Geom.X);
            Y1 := Device_Floor (Geom.Y);
            X2 := Device_Round (Float'Floor (Float (Geom.X))
                                + Float'Ceiling (Float (Geom.Width)));
            Y2 := Device_Round (Float'Floor (Float (Geom.Y))
                                + Float'Ceiling (Float (Geom.Height)));

            if Clip_Saved then
               X1 := Integer'Max (X1, Integer (Prev_Clip.x));
               Y1 := Integer'Max (Y1, Integer (Prev_Clip.y));
               X2 := Integer'Min (X2, Integer (Prev_Clip.x + Prev_Clip.w));
               Y2 := Integer'Min (Y2, Integer (Prev_Clip.y + Prev_Clip.h));
            end if;

            if X2 <= X1 or else Y2 <= Y1 then
               Restore_Clip (Renderer, Prev_Clip'Access, Clip_Saved, Image_Item);
               return;
            end if;

            Clip_Rect :=
              (x => int (X1),
               y => int (Y1),
               w => int (X2 - X1),
               h => int (Y2 - Y1));
            Set_Clip (Renderer, Clip_Rect'Access, Image_Item);
         end if;

         --  For modes where the image may not fill the container (Contain,
         --  None, Scale_Down), reduce corner radii based on how much the
         --  image is inset from each container edge.  If the image edge
         --  doesn't reach the container's rounded corner region, that
         --  corner needs no rounding.
         if Style.Object_Fit /= Fit_Fill
            and then Style.Object_Fit /= Fit_Cover
            and then Max_Rad > 0.0
         then
            declare
               Inset_L : constant Float := Float (Dst_X - Geom.X);
               Inset_T : constant Float := Float (Dst_Y - Geom.Y);
               Inset_R : constant Float :=
                  Float ((Geom.X + Geom.Width) - (Dst_X + Dst_W));
               Inset_B : constant Float :=
                  Float ((Geom.Y + Geom.Height) - (Dst_Y + Dst_H));
            begin
               Radius_Px.Top_Left := Float'Max (0.0, Float'Min (
                  Radius_Px.Top_Left - Inset_L,
                  Radius_Px.Top_Left - Inset_T));
               Radius_Px.Top_Right := Float'Max (0.0, Float'Min (
                  Radius_Px.Top_Right - Inset_R,
                  Radius_Px.Top_Right - Inset_T));
               Radius_Px.Bottom_Right := Float'Max (0.0, Float'Min (
                  Radius_Px.Bottom_Right - Inset_R,
                  Radius_Px.Bottom_Right - Inset_B));
               Radius_Px.Bottom_Left := Float'Max (0.0, Float'Min (
                  Radius_Px.Bottom_Left - Inset_L,
                  Radius_Px.Bottom_Left - Inset_B));
               Max_Rad := Float'Max
                  (Float'Max (Radius_Px.Top_Left, Radius_Px.Top_Right),
                   Float'Max (Radius_Px.Bottom_Right, Radius_Px.Bottom_Left));
            end;
         end if;

         if Max_Rad > 0.0 then
            if Color_Tint then
               declare
                  CR, CG, CB, CA : Uint8;
               begin
                  CSS_Color_To_SDL (Style.Color, CR, CG, CB, CA);
                  Render_Rounded_Image
                     (Renderer, Dst_Rect, Radius_Px, Texture,
                      U0, V0, U1, V1, Float (Style.Opacity),
                      Tint_R => Float (CR) / 255.0,
                      Tint_G => Float (CG) / 255.0,
                      Tint_B => Float (CB) / 255.0);
               end;
            else
               Render_Rounded_Image
                  (Renderer, Dst_Rect, Radius_Px, Texture,
                   U0, V0, U1, V1, Float (Style.Opacity));
            end if;
         else
            if Color_Tint then
               declare
                  CR, CG, CB, CA : Uint8;
               begin
                  CSS_Color_To_SDL (Style.Color, CR, CG, CB, CA);
                  Success := SDL_SetTextureColorModFloat
                    (Texture,
                     Float (CR) / 255.0,
                     Float (CG) / 255.0,
                     Float (CB) / 255.0);
               end;
            end if;
            Success := SDL_SetTextureAlphaModFloat
              (Texture, Float (Style.Opacity));
            if U0 /= 0.0 or else V0 /= 0.0
               or else U1 /= 1.0 or else V1 /= 1.0
            then
               --  Cropped source (Cover mode without rounding)
               declare
                  Src_Rect : aliased SDL_FRect :=
                     (x => U0 * Tex_W_F,
                      y => V0 * Tex_H_F,
                      w => (U1 - U0) * Tex_W_F,
                      h => (V1 - V0) * Tex_H_F);
               begin
                  Success := SDL_RenderTexture
                     (Renderer, Texture, Src_Rect'Access, Dst_Rect'Access);
               end;
            else
               Success := SDL_RenderTexture
                  (Renderer, Texture, null, Dst_Rect'Access);
            end if;
         end if;

         if Clip_Replaced then
            Restore_Clip (Renderer, Prev_Clip'Access, Clip_Saved, Image_Item);
         end if;
      exception
         --  The renderer is left as it was found, whatever raised.
         when others =>
            if Clip_Replaced then
               Restore_Clip (Renderer, Prev_Clip'Access, Clip_Saved, Image_Item);
            end if;
            raise;
      end;
   end Render_Image_Item;

   --  The tiles drawn since the last flush for them.
   Unflushed_Tiles : Natural := 0;

   --  L in the background of the box at Geom, within Shape. Blend is
   --  SDL_BLENDMODE_NONE to draw on nothing.
   procedure Render_Layer
     (Ctx     : in out Render_Context;
      Geom    : Rectangle;
      Shape   : SDL_FRect;
      L       : Painted_Layer;
      Opacity : Float;
      Blend   : SDL_BlendMode := SDL_BLENDMODE_BLEND)
   is
      Renderer : constant SDL_Renderer_Ptr := Get_Renderer (Ctx);
      Software : constant Boolean := Is_Software (Renderer);

      --  One axis: where the first tile starts and its size, and the
      --  part of Shape the tiles cover between Seen and Seen_End.
      procedure Place
        (Box, Box_Size, Shape_At, Shape_Size, Offset, Size : Float;
         Seen, Seen_End   : Float;
         Repeat           : Boolean;
         Tile_At, Tile_Size, Area_At, Area_Size : out Float)
      is
         --  The pixels a color fills.
         Outer : constant Side_Lines := Pixel_Sides (Box, Box_Size, 0.0, 0.0, Software);
         Sides : constant Side_Lines := Pixel_Sides (Shape_At, Shape_Size, 0.0, 0.0, Software);
         Whole : constant Float := Float'Max (1.0, Float'Rounding (Size));
         Last  : Float := Float'Min (Seen_End, Sides (3));
      begin
         Tile_At := Float'Rounding (Outer (0) + Offset);
         Tile_Size := (if Repeat and then abs (Size - Whole) > 0.02 and then Size > 1.0
                       then Size else Whole);
         --  One that ends where the box does ends on its last pixel:
         --  stretched to it from the box's start, else moved.
         if abs (Offset + Size - Box_Size) < 0.5 then
            if abs Offset < 0.5 then
               Tile_Size := Float'Max (1.0, Float'Rounding (Outer (3)) - Tile_At);
            else
               Tile_At := Float'Rounding (Outer (3)) - Tile_Size;
            end if;
         end if;
         Area_At := Float'Max (Seen, Sides (0));
         if not Repeat then
            Area_At := Float'Max (Area_At, Tile_At);
            Last := Float'Min (Last, Tile_At + Tile_Size);
         end if;
         Area_Size := Last - Area_At;
      end Place;

      Prev, Clip     : aliased Adi.SDL.SDL_Rect;
      Enabled, Saved : Boolean;
      Tile, Area     : SDL_FRect;
      Unused         : Adi.SDL.C_bool;
   begin
      Save_Clip (Renderer, Prev'Access, Enabled, Saved, Image_Item);
      if not Saved then
         if not Boolean (SDL_GetRenderViewport (Renderer, Prev'Access)) then
            return;
         end if;
         Prev.x := 0;
         Prev.y := 0;
      end if;
      Place (Float (Geom.X), Float (Geom.Width), Shape.x, Shape.w,
             Float (L.Tile.X), Float (L.Tile.Width),
             Float (Prev.x), Float (Prev.x + Prev.w), L.Repeat_X,
             Tile.x, Tile.w, Area.x, Area.w);
      Place (Float (Geom.Y), Float (Geom.Height), Shape.y, Shape.h,
             Float (L.Tile.Y), Float (L.Tile.Height),
             Float (Prev.y), Float (Prev.y + Prev.h), L.Repeat_Y,
             Tile.y, Tile.h, Area.y, Area.h);
      if not (Area.w > 0.0 and then Area.h > 0.0) then
         return;
      end if;

      declare
         Lease : constant Adi.Texture_Cache.Texture_Ref :=
           Adi.Image.Acquire_Texture (L.Image, Ctx, Pixel_Type (Tile.w), Pixel_Type (Tile.h));
         Tex   : aliased SDL_FPoint := (0.0, 0.0);

         --  The tiles Area shows along one axis, first and last.
         function First (Tile_At, Size, Area_At : Float) return Integer is
           (Device_Floor (Float'Floor ((Area_At - Tile_At) / Size)));
         function Last (Tile_At, Size, Area_At, Area_Size : Float) return Integer is
           (Device_Floor (Float'Ceiling ((Area_At + Area_Size - Tile_At) / Size)) - 1);
         Column_1 : constant Integer := First (Tile.x, Tile.w, Area.x);
         Column_N : constant Integer := Last (Tile.x, Tile.w, Area.x, Area.w);
         Row_1    : constant Integer := First (Tile.y, Tile.h, Area.y);
         Row_N    : constant Integer := Last (Tile.y, Tile.h, Area.y, Area.h);

         function Tile_At (Column, Row : Integer) return SDL_FRect is
            X : constant Float := Float'Rounding (Tile.x + Float (Column) * Tile.w);
            Y : constant Float := Float'Rounding (Tile.y + Float (Row) * Tile.h);
         begin
            return (X, Y, Float'Rounding (Tile.x + Float (Column + 1) * Tile.w) - X,
                    Float'Rounding (Tile.y + Float (Row + 1) * Tile.h) - Y);
         end Tile_At;

         function Is_Within (T : SDL_FRect) return Boolean is
           (T.x >= Area.x and then T.y >= Area.y
            and then T.x + T.w <= Area.x + Area.w and then T.y + T.h <= Area.y + Area.h);

         --  Draw_Within needs none, and a clip each layer costs a batch.
         Clips : constant Boolean :=
           (Software or else L.Gradient.Stop_Count > 0)
           and then Can_Replace_Clip (Enabled, Saved)
           and then not (Is_Within (Tile_At (Column_1, Row_1))
                         and then Is_Within (Tile_At (Column_N, Row_N)));

         --  The renderer takes texels as whole numbers: those Area shows
         --  of the tile at T0, TW wide, and where they go.
         procedure Fit (T0, TW, A0, AW, Texels : Float; From, Size, At_Px, Extent : out Float) is
            K : constant Float := TW / Texels;
         begin
            From := Float'Floor (Float'Max (0.0, (A0 - T0) / K));
            Size := Float'Min (Texels, Float'Ceiling ((A0 + AW - T0) / K)) - From;
            At_Px := T0 + From * K;
            Extent := Size * K;
         end Fit;

         --  The part of the texture Area shows of one tile, and none
         --  beyond it: filtered, a sprite's edge would take the color of
         --  its neighbor, so the outer half texels are drawn as their
         --  inner side is.
         procedure Draw_Within (T : SDL_FRect) is
            type Lines is array (0 .. 3) of Float;
            procedure Cut (T0, TW, A0, AW, Texels : Float; At_Px, Coord : out Lines) is
               S0 : constant Float := Float'Max (0.0, (A0 - T0) * Texels / TW);
               S1 : constant Float := Float'Min (Texels, (A0 + AW - T0) * Texels / TW);
               In_By : constant Float := Float'Max (0.0, Float'Min (0.5, (S1 - S0) / 2.0));
            begin
               At_Px := [S0, S0 + In_By, S1 - In_By, S1];
               for V of At_Px loop
                  V := T0 + V * TW / Texels;
               end loop;
               Coord := [0 | 1 => (S0 + In_By) / Texels, 2 | 3 => (S1 - In_By) / Texels];
            end Cut;

            X, Y, U, V : Lines;
            Verts : SDL_Vertex_Array (0 .. 15);
            Idxs  : Int_Array (0 .. 53);
         begin
            Cut (T.x, T.w, Area.x, Area.w, Tex.x, X, U);
            Cut (T.y, T.h, Area.y, Area.h, Tex.y, Y, V);
            for I in Verts'Range loop
               Verts (I) := (position  => (X (I mod 4), Y (I / 4)),
                             color     => (1.0, 1.0, 1.0, Opacity),
                             tex_coord => (U (I mod 4), V (I / 4)));
            end loop;
            for Q in 0 .. 8 loop
               declare
                  I : constant int := int (Q / 3 * 4 + Q mod 3);
               begin
                  Idxs (6 * Q .. 6 * Q + 5) := [I, I + 1, I + 5, I, I + 5, I + 4];
               end;
            end loop;
            Unused := SDL_RenderGeometry
              (Renderer, Lease.Texture, Verts (0)'Access, 16, Idxs (0)'Access, 54);
         end Draw_Within;

         procedure Draw (T : SDL_FRect) is
            Src, Dst : aliased SDL_FRect;
         begin
            if L.Gradient.Stop_Count > 0 then
               Render_Gradient_Rect (Renderer, T, L.Gradient, Opacity, Blend);
            elsif Is_Within (T) then
               Dst := T;
               Unused := SDL_RenderTexture (Renderer, Lease.Texture, null, Dst'Access);
            elsif Software then
               Fit (T.x, T.w, Area.x, Area.w, Tex.x, Src.x, Src.w, Dst.x, Dst.w);
               Fit (T.y, T.h, Area.y, Area.h, Tex.y, Src.y, Src.h, Dst.y, Dst.h);
               Unused := SDL_RenderTexture (Renderer, Lease.Texture, Src'Access, Dst'Access);
            elsif T.w = Tex.x and then T.h = Tex.y then
               --  Pixel by pixel: no filter reaches past the part shown.
               Dst.x := Float'Max (T.x, Area.x);
               Dst.y := Float'Max (T.y, Area.y);
               Dst.w := Float'Min (T.x + T.w, Area.x + Area.w) - Dst.x;
               Dst.h := Float'Min (T.y + T.h, Area.y + Area.h) - Dst.y;
               Src := (Dst.x - T.x, Dst.y - T.y, Dst.w, Dst.h);
               Unused := SDL_RenderTexture (Renderer, Lease.Texture, Src'Access, Dst'Access);
            else
               Draw_Within (T);
            end if;
         end Draw;
      begin
         if L.Gradient.Stop_Count = 0 then
            if Lease.Texture = null
              or else not Boolean (SDL_GetTextureSize (Lease.Texture, Tex.x'Access, Tex.y'Access))
              or else Tex.x <= 0.0 or else Tex.y <= 0.0
            then
               return;
            end if;
            Unused := SDL_SetTextureBlendMode (Lease.Texture, Blend);
            Unused := SDL_SetTextureColorModFloat (Lease.Texture, 1.0, 1.0, 1.0);
            Unused := SDL_SetTextureAlphaModFloat (Lease.Texture, Opacity);
         end if;
         if Clips then
            Clip := (int (Device_Round (Area.x)), int (Device_Round (Area.y)), 0, 0);
            Clip.w := int (Device_Round (Area.x + Area.w)) - Clip.x;
            Clip.h := int (Device_Round (Area.y + Area.h)) - Clip.y;
            Set_Clip (Renderer, Clip'Access, Image_Item);
         end if;
         for Row in Row_1 .. Row_N loop
            for Column in Column_1 .. Column_N loop
               Draw (Tile_At (Column, Row));
               Unflushed_Tiles := Unflushed_Tiles + 1;
               if Unflushed_Tiles >= Tiles_Per_Flush then
                  Unflushed_Tiles := 0;
                  Unused := SDL_FlushRenderer (Renderer);
               end if;
            end loop;
         end loop;
         if Clips then
            Restore_Clip (Renderer, Prev'Access, Saved, Image_Item);
         end if;
      end;
   end Render_Layer;

   function Drawn_Layer
     (L : Painted_Layer; Width, Height : Positive; Radii : Corner_Pixels) return Image_Owner
   is
      Surf     : constant SDL_Surface_Ptr :=
        SDL_Surface_Ptr (SDL_CreateSurface (int (Width), int (Height), SDL_PIXELFORMAT_ARGB8888));
      Renderer : constant SDL_Renderer_Ptr :=
        (if Surf = null then null else SDL_CreateSoftwareRenderer (Surf));
      Ctx      : Render_Context;
      Owner    : Image_Owner;
      Unused   : Adi.SDL.C_bool;

      --  Pixels a corner of radius R cuts are kept by how much of each
      --  is inside.
      procedure Round (R : Float; Right, Bottom : Boolean) is
         use type Interfaces.Unsigned_32;
         use type System.Storage_Elements.Storage_Offset;
         Side : constant Integer :=
           Integer'Min (Integer (Float'Ceiling (R)), Integer'Min (Width, Height));
      begin
         for Y in 0 .. Side - 1 loop
            declare
               Row : array (0 .. Width - 1) of Interfaces.Unsigned_32
                 with Import, Address => System.Storage_Elements."+"
                   (Surf.pixels,
                    System.Storage_Elements.Storage_Offset (if Bottom then Height - 1 - Y else Y)
                      * System.Storage_Elements.Storage_Offset (Surf.pitch));
               DY  : constant Float := Float'Max (0.0, R - Float (Y) - 0.5);
            begin
               for X in 0 .. Side - 1 loop
                  declare
                     DX     : constant Float := Float'Max (0.0, R - Float (X) - 0.5);
                     Inside : constant Float :=
                       Float'Max (0.0, Float'Min (1.0, R + 0.5 - Sqrt (DX * DX + DY * DY)));
                     Pixel  : Interfaces.Unsigned_32 renames
                       Row (if Right then Width - 1 - X else X);
                     Alpha  : constant Float := Float (Interfaces.Shift_Right (Pixel, 24)) * Inside;
                  begin
                     Pixel := (Pixel and 16#00FF_FFFF#)
                       or Interfaces.Shift_Left (Interfaces.Unsigned_32 (Alpha), 24);
                  end;
               end loop;
            end;
         end loop;
      end Round;
   begin
      if Renderer /= null then
         Create (Ctx, Renderer);
         Render_Layer
           (Ctx, (0.0, 0.0, Pixel_Type (Width), Pixel_Type (Height)),
            (0.0, 0.0, Float (Width), Float (Height)), L, 1.0, SDL_BLENDMODE_NONE);
         Unused := SDL_FlushRenderer (Renderer);
         Destroy (Ctx);
         SDL_DestroyRenderer (Renderer);
         Round (Radii.Top_Left, Right => False, Bottom => False);
         Round (Radii.Top_Right, Right => True, Bottom => False);
         Round (Radii.Bottom_Right, Right => True, Bottom => True);
         Round (Radii.Bottom_Left, Right => False, Bottom => True);
         Owner := Create_From_Surface (Surf);
      end if;
      if Surf /= null and then not Is_Owned (Owner) then
         SDL_DestroySurface (Surf);
      end if;
      return Owner;
   end Drawn_Layer;

   ---------------------------------------------------------------------------
   --  Public Rendering Interface
   ---------------------------------------------------------------------------

   procedure Draw_Debug_Rect
     (Renderer : SDL_Renderer_Ptr;
      Geom     : Rectangle;
      R, G, B, A : Uint8;
      Filled   : Boolean := False)
   is
      Rect : aliased SDL_FRect :=
        (x => Float (Geom.X),
         y => Float (Geom.Y),
         w => Float (Geom.Width),
         h => Float (Geom.Height));
   begin
      if Renderer = null or else not Has_Visible_Area (Geom) then
         return;
      end if;

      SDL_Assert (SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND),
                  "SDL_SetRenderDrawBlendMode");
      SDL_Assert (SDL_SetRenderDrawColor (Renderer, R, G, B, A),
                  "SDL_SetRenderDrawColor");
      if Filled then
         SDL_Assert (SDL_RenderFillRect (Renderer, Rect'Access),
                     "SDL_RenderFillRect");
      else
         SDL_Assert (SDL_RenderRect (Renderer, Rect'Access),
                     "SDL_RenderRect");
      end if;
   end Draw_Debug_Rect;

   procedure Debug_Item_Color
     (Index : Positive;
      Kind  : Item_Kind;
      R, G, B : out Uint8)
   is
      Seed : constant Natural := Index * 67 + Item_Kind'Pos (Kind) * 97;
   begin
      R := Uint8 (45 + ((Seed * 29) mod 160));
      G := Uint8 (45 + ((Seed * 53) mod 160));
      B := Uint8 (45 + ((Seed * 83) mod 160));
   end Debug_Item_Color;

   procedure Build_Items_W is new Wrap_Prim_Proc (Build_Items);
   procedure Build_Items (H : Widget_Handle) renames Build_Items_W;

   --  Where a stored rectangle is actually drawn this frame: layout
   --  keeps geometry unshifted and the render pass offsets by whatever
   --  the ancestors have scrolled, so anything compared against drawn
   --  pixels -- clips, scrollbars, debug outlines -- has to go through
   --  here or it ends up describing where the widget would be if nothing
   --  had scrolled.
   function In_Render_Space
     (R : Rectangle; Ctx : Render_Context) return Rectangle is
     ((X      => R.X + Pixel_Type (Get_Scroll_X (Ctx)),
       Y      => R.Y + Pixel_Type (Get_Scroll_Y (Ctx)),
       Width  => R.Width,
       Height => R.Height));

   function Clips_Own_Content (W : Widget) return Boolean is
      pragma Unreferenced (W);
   begin
      return False;
   end Clips_Own_Content;

   function Background_Layers
     (W : in out Widget; Index : Positive; Shape : Rectangle; Radii : Corner_Pixels)
      return Painted_Layer_Vectors.Vector
   is
      pragma Unreferenced (W, Index, Shape, Radii);
   begin
      return Painted_Layer_Vectors.Empty_Vector;
   end Background_Layers;

   --  Whether It's background, in Style, is for Background_Layers: a
   --  gradient by itself is the panel's own.
   function Has_Layers (It : Item; Style : Resolved_Style) return Boolean is
     (Style.Background_Image.Kind in Url_Image | Layered_Images
      or else (Style.Background_Image.Kind = Linear_Gradient_Image
               and then (Style.Background_Geometry /= No_Background_Geometry
                         or else It.Text_Offset_Y /= 0.0)));

   procedure Render_Items (W : in out Widget'Class; Ctx : in out Render_Context) is
      Renderer : constant SDL_Renderer_Ptr := Get_Renderer (Ctx);
      Main_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;

      --  The clip has to sit where the items are actually drawn.
      Scroll_Shift_X : constant Pixel_Type := Pixel_Type (Get_Scroll_X (Ctx));
      Scroll_Shift : constant Pixel_Type := Pixel_Type (Get_Scroll_Y (Ctx));
      Content    : constant Rectangle :=
        In_Render_Space (Padding_Box (Get_Geometry (W), Main_Style), Ctx);
      --  A widget given an axis's Scrollable flag clips that axis too.
      Clip_X : constant Boolean :=
        Overflow_Clips (Main_Style.Overflow_X) or else Has_Flag (W, Scrollable_X);
      Clip_Y : constant Boolean :=
        Overflow_Clips (Main_Style.Overflow_Y) or else Has_Flag (W, Scrollable_Y);
      --  A widget that scrolls its own content clips it on both axes,
      --  but only the parts it actually scrolls: a floating label sits
      --  outside the box on purpose. CSS overflow keeps its axes
      --  independent, as the sizing code already treats them.
      Clips_Own : constant Boolean := Clips_Own_Content (W);
      Clip_Whole_Widget : constant Boolean := Clip_X or else Clip_Y;

      --  Two clips, never merged into one. The widget clip is what CSS
      --  overflow asks for and applies to every item; the own-content
      --  clip adds both axes for a widget that scrolls its own line and
      --  applies only to the parts that move with it, so a part placed
      --  outside the box on purpose -- a floating label -- keeps the
      --  widget clip or none at all.
      type Item_Clip is (No_Clip, Widget_Clip, Own_Clip, Item_Own_Clip);

      --  Items carrying a clip of their own need the caller's saved too.
      Has_Item_Clips : constant Boolean :=
        (for some It of W.Items => It.Has_Clip);
      Item_Rect : aliased Adi.SDL.SDL_Rect;

      Prev_Clip   : aliased Adi.SDL.SDL_Rect := (0, 0, 0, 0);
      Widget_Rect : aliased Adi.SDL.SDL_Rect;
      Own_Rect    : aliased Adi.SDL.SDL_Rect;
      Clip_Was_Enabled : Boolean := False;
      Clip_Saved       : Boolean := False;
      Use_Clip     : Boolean := False;
      Widget_Valid : Boolean := False;
      Own_Valid    : Boolean := False;
      Active       : Item_Clip := No_Clip;
      Unused : Adi.SDL.C_bool;

      procedure Restore_Previous_Clip is
      begin
         if Renderer = null then
            return;
         end if;

         Restore_Clip (Renderer, Prev_Clip'Access, Clip_Saved, Item_List);
         Active := No_Clip;
      end Restore_Previous_Clip;

      --  Each rectangle is already intersected with the caller's clip,
      --  so switching between them is a plain set, not a narrowing.
      procedure Apply_Item_Clip (Want : Item_Clip) is
      begin
         if not Use_Clip or else Renderer = null or else Want = Active then
            return;
         end if;

         case Want is
            when No_Clip =>
               Restore_Previous_Clip;
            when Widget_Clip =>
               if Widget_Valid
                 and then Set_Clip (Renderer, Widget_Rect'Access, Item_List)
               then
                  Active := Widget_Clip;
               end if;
            when Own_Clip =>
               if Own_Valid
                 and then Set_Clip (Renderer, Own_Rect'Access, Item_List)
               then
                  Active := Own_Clip;
               end if;
            when Item_Own_Clip =>
               null;
         end case;
      end Apply_Item_Clip;

      --  An item's own clip, narrowed by the one it would get otherwise.
      --  False when nothing of it can be seen.
      function Set_Item_Clip (It : Item; Wants : Item_Clip) return Boolean is
         R : Rectangle := It.Clip;
      begin
         R.X := R.X + Scroll_Shift_X;
         R.Y := R.Y + Scroll_Shift;
         if Wants /= No_Clip then
            declare
               Clip_Box : constant Rectangle :=
                 (if Wants = Own_Clip or else (Clip_X and then Clip_Y)
                  then Content
                  elsif Clip_X then (Content.X, R.Y, Content.Width, R.Height)
                  else (R.X, Content.Y, R.Width, Content.Height));
               X1 : constant Pixel_Type := Pixel_Type'Max (R.X, Clip_Box.X);
               Y1 : constant Pixel_Type := Pixel_Type'Max (R.Y, Clip_Box.Y);
               X2 : constant Pixel_Type :=
                 Pixel_Type'Min (R.X + R.Width, Clip_Box.X + Clip_Box.Width);
               Y2 : constant Pixel_Type :=
                 Pixel_Type'Min (R.Y + R.Height, Clip_Box.Y + Clip_Box.Height);
            begin
               R := (X1, Y1, Pixel_Type'Max (0.0, X2 - X1), Pixel_Type'Max (0.0, Y2 - Y1));
            end;
         end if;

         --  Edges round to the nearest pixel: a clip is an edge of the
         --  content, not a box to cover.
         declare
            function Snap (V : Pixel_Type) return Integer renames Device_Round;
            X1 : Integer := Snap (R.X);
            Y1 : Integer := Snap (R.Y);
            X2 : Integer := Snap (R.X + R.Width);
            Y2 : Integer := Snap (R.Y + R.Height);
         begin
            if Clip_Saved then
               X1 := Integer'Max (X1, Integer (Prev_Clip.x));
               Y1 := Integer'Max (Y1, Integer (Prev_Clip.y));
               X2 := Integer'Min (X2, Integer (Prev_Clip.x) + Integer (Prev_Clip.w));
               Y2 := Integer'Min (Y2, Integer (Prev_Clip.y) + Integer (Prev_Clip.h));
            end if;
            if X2 <= X1 or else Y2 <= Y1 then
               return False;
            end if;
            Item_Rect := (x => int (X1), y => int (Y1), w => int (X2 - X1), h => int (Y2 - Y1));
         end;

         --  A clip the renderer refuses leaves the item drawn under the
         --  previous one, as everywhere else here.
         if Set_Clip (Renderer, Item_Rect'Access, Item_List) then
            Active := Item_Own_Clip;
         end if;
         return True;
      end Set_Item_Clip;

      function Clip_For (It : Item) return Item_Clip is
        (if It.Kind = Panel_Item and then It.Part = Main_Part then No_Clip
         elsif Clips_Own
           and then It.Part in Text_Part | Cursor_Part | Selected_Part
         then Own_Clip
         elsif Clip_Whole_Widget then Widget_Clip
         else No_Clip);

      function Clip_Is_Empty (Want : Item_Clip) return Boolean is
        (case Want is
            when No_Clip     => False,
            when Widget_Clip => not Widget_Valid,
            when Own_Clip    => not Own_Valid,
            when Item_Own_Clip => False);
   begin
      if Renderer /= null
        and then (Clip_Whole_Widget or else Clips_Own or else Has_Item_Clips)
      then
         if Has_Visible_Area (Content) or else Has_Item_Clips then
            Save_Clip (Renderer, Prev_Clip'Access, Clip_Was_Enabled, Clip_Saved,
               Item_List);
            --  An unsaveable clip stays untouched; items then render
            --  within the caller's clip instead of a narrower one.
            Use_Clip := Can_Replace_Clip (Clip_Was_Enabled, Clip_Saved);
            Widget_Valid := Use_Clip and then Clip_Whole_Widget
              and then Build_Content_Clip_Rect (
                Renderer  => Renderer,
                Content   => Content,
                Clip_X    => Clip_X,
                Clip_Y    => Clip_Y,
                Prev_Saved => Clip_Saved,
                Prev_Clip => Prev_Clip,
                Out_Clip  => Widget_Rect);
            Own_Valid := Use_Clip and then Clips_Own
              and then Build_Content_Clip_Rect (
                Renderer  => Renderer,
                Content   => Content,
                Clip_X    => True,
                Clip_Y    => True,
                Prev_Saved => Clip_Saved,
                Prev_Clip => Prev_Clip,
                Out_Clip  => Own_Rect);
         end if;
      end if;

      for I in 1 .. Natural (W.Items.Length) loop
         declare
            Current : Item renames W.Items.Reference (I).Element.all;
            Style   : Resolved_Style renames
              Ref (Current.Computed_Style).all;
            Wants : constant Item_Clip :=
              (if Use_Clip then Clip_For (Current) else No_Clip);
            --  Each axis shifted and not yet shifted back.
            Shifted_X, Shifted_Y : Boolean := False;
         begin
            Current.Geometry.X := Current.Geometry.X + Scroll_Shift_X;
            Shifted_X := True;
            Current.Geometry.Y := Current.Geometry.Y + Scroll_Shift;
            Shifted_Y := True;

            if Clip_Is_Empty (Wants) then
               --  Nothing of this item could be seen anyway.
               null;
            elsif not Item_Is_Rendered (Style) then
               null;
            elsif Current.Has_Clip and then Use_Clip
              and then not Set_Item_Clip (Current, Wants)
            then
               null;
            else
               if not (Current.Has_Clip and then Use_Clip) then
                  if Active = Item_Own_Clip then
                     Restore_Previous_Clip;
                  end if;
                  Apply_Item_Clip (Wants);
               end if;

               case Current.Kind is
                  when Panel_Item =>
                     if Style.Box_Shadow /= No_Shadow then
                        Render_Box_Shadow (Ctx, Current.Geometry, Style);
                     end if;
                     if Has_Layers (Current, Style) then
                        declare
                           Box : constant Rectangle := Current.Geometry;

                           procedure Paint (Shape : SDL_FRect; Radii : Corner_Pixels) is
                           begin
                              for L of reverse Background_Layers
                                (W, I,
                                 (Pixel_Type (Shape.x) - Box.X, Pixel_Type (Shape.y) - Box.Y,
                                  Pixel_Type (Shape.w), Pixel_Type (Shape.h)),
                                 Radii)
                              loop
                                 Render_Layer (Ctx, Box, Shape, L, Float (Style.Opacity));
                              end loop;
                           end Paint;
                        begin
                           Render_Panel (Renderer, Current.Geometry, Style, Paint'Access);
                        end;
                     else
                        Render_Panel (Renderer, Current.Geometry, Style);
                     end if;

                  when Text_Item =>
                     Render_Text_Item (Ctx, Current);

                  when Image_Item =>
                     Render_Image_Item (
                        Ctx,
                        Current.Geometry,
                        Current.Image_Source,
                        Style);
               end case;

               if Debug_Layout_Overlay_Enabled and then Renderer /= null then
                  declare
                     R, G, B : Uint8;
                  begin
                     Debug_Item_Color (I, Current.Kind, R, G, B);
                     Draw_Debug_Rect (Renderer, Current.Geometry, R, G, B, 26, True);
                     Draw_Debug_Rect (Renderer, Current.Geometry, R, G, B, 170, False);
                  end;
               end if;
            end if;

            Shifted_X := False;
            Current.Geometry.X := Current.Geometry.X - Scroll_Shift_X;
            Shifted_Y := False;
            Current.Geometry.Y := Current.Geometry.Y - Scroll_Shift;
         exception
            --  Each axis shifted back once, even if that raises.
            when others =>
               if Shifted_X then
                  Shifted_X := False;
                  Current.Geometry.X := Current.Geometry.X - Scroll_Shift_X;
               end if;
               if Shifted_Y then
                  Shifted_Y := False;
                  Current.Geometry.Y := Current.Geometry.Y - Scroll_Shift;
               end if;
               raise;
         end;
      end loop;

      if Active /= No_Clip then
         Restore_Previous_Clip;
      end if;
   exception
      --  Whatever raised, the items keep their geometry and the renderer
      --  its clip.
      when others =>
         if Active /= No_Clip then
            Restore_Previous_Clip;
         end if;
         raise;
   end Render_Items;

   procedure Render_Shared_Scrollbar
     (W   : in out Widget'Class;
      Ctx : in out Render_Context)
   is
      Renderer : constant SDL_Renderer_Ptr := Get_Renderer (Ctx);

      --  A scrollable widget inside another scrolled container moves
      --  with it; its scrollbar has to move too.
      procedure Draw (Track, Knob : Rectangle; Track_P, Knob_P : Part_Kind) is
      begin
         Render_Panel
           (Renderer, In_Render_Space (Track, Ctx),
            Ref (Get_Resolved_Part_Handle (W, Track_P)).all);
         Render_Panel
           (Renderer, In_Render_Space (Knob, Ctx),
            Ref (Get_Resolved_Part_Handle (W, Knob_P)).all);
      end Draw;
   begin
      if Renderer = null then
         return;
      end if;
      if W.Scroll_Show_Bar then
         Draw (W.Scroll_Track_Geom, W.Scroll_Knob_Geom, Scroll_Part, Knob_Part);
      end if;
      if W.Scroll_X_Show_Bar then
         Draw (W.Scroll_X_Track_Geom, W.Scroll_X_Knob_Geom,
               Scroll_X_Part, Knob_X_Part);
      end if;
   end Render_Shared_Scrollbar;

   procedure Render_Content (W    : in out Widget;
                             Ctx  : in out Render_Context;
                             Area : Rectangle) is
      pragma Unreferenced (Area);
   begin
      Render_Items (W, Ctx);
   end Render_Content;

   procedure Render_Tree_Impl
     (W                : in out Widget'Class;
      Ctx              : in out Render_Context;
      Parent_Visibility : Visibility_Value)
   is
      Renderer : constant SDL_Renderer_Ptr := Get_Renderer (Ctx);
      Widget_Visibility : constant Visibility_Value :=
        Resolve_Effective_Visibility (W, Parent_Visibility);
      Widget_Is_Visible : constant Boolean :=
        Widget_Visibility = Visibility_Visible;
      Prev_Clip  : aliased Adi.SDL.SDL_Rect := (0, 0, 0, 0);
      Clip_Rect  : aliased Adi.SDL.SDL_Rect;
      Clip_Was_Enabled : Boolean := False;
      Clip_Saved       : Boolean := False;
      Use_Clip   : Boolean := False;
      Skip_Children : Boolean := False;
      Unused    : Adi.SDL.C_bool;
   begin
      if not Widget_Participates (W) then
         return;
      end if;

      if Widget_Is_Visible then
         --  Render this widget's own visuals first; overflow clipping applies to
         --  descendant content, not the widget's own background/border panel.
         Render_Content (W, Ctx, In_Render_Space (Get_Geometry (W), Ctx));
      end if;

      if Widget_Is_Visible and then Debug_Layout_Overlay_Enabled and then Renderer /= null then
         declare
            Main_Style : Resolved_Style renames
              Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
            --  Outlines are compared against drawn pixels by eye, so
            --  they belong where the widget is drawn.
            Geom : constant Rectangle :=
              In_Render_Space (Get_Geometry (W), Ctx);
            Margin : constant Edge_Pixels := Get_Margin_Px (Main_Style);
            Margin_Box : constant Rectangle :=
              (X => Geom.X - Margin.Left,
               Y => Geom.Y - Margin.Top,
               Width => Geom.Width + Margin.Left + Margin.Right,
               Height => Geom.Height + Margin.Top + Margin.Bottom);
            Padding : constant Rectangle := Padding_Box (Geom, Main_Style);
            Content : constant Rectangle := Content_Box (Geom, Main_Style);
         begin
            Draw_Debug_Rect (Renderer, Margin_Box, 219, 153, 62, 20, True);
            Draw_Debug_Rect (Renderer, Padding, 59, 130, 246, 24, True);
            Draw_Debug_Rect (Renderer, Content, 34, 197, 94, 28, True);

            Draw_Debug_Rect (Renderer, Margin_Box, 219, 153, 62, 140, False);
            Draw_Debug_Rect (Renderer, Geom, 234, 88, 12, 170, False);
            Draw_Debug_Rect (Renderer, Padding, 59, 130, 246, 160, False);
            Draw_Debug_Rect (Renderer, Content, 34, 197, 94, 180, False);
         end;
      end if;

      if Renderer /= null then
         declare
            Main_Style : Resolved_Style renames
              Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
            --  Not Clips_Own_Content: that one clips the widget's own
            --  scrolled items, not its subtree, so a part placed
            --  outside the box on purpose still draws.
            Clip_X : constant Boolean :=
              Overflow_Clips (Main_Style.Overflow_X)
              or else Has_Flag (W, Scrollable_X);
            Clip_Y : constant Boolean :=
              Overflow_Clips (Main_Style.Overflow_Y)
              or else Has_Flag (W, Scrollable_Y);
            --  Descendants render shifted by the ancestors' scroll, so
            --  the rectangle that clips them has to move with them.
            Content : constant Rectangle :=
              In_Render_Space
                (Padding_Box (Get_Geometry (W), Main_Style), Ctx);
         begin
            if Clip_X or else Clip_Y then
               if not Has_Visible_Area (Content) then
                  Skip_Children := True;
               else
                  Save_Clip
                    (Renderer, Prev_Clip'Access, Clip_Was_Enabled, Clip_Saved,
                     Widget_Tree);
                  Use_Clip := Can_Replace_Clip (Clip_Was_Enabled, Clip_Saved);
                  if Use_Clip then
                     if Build_Content_Clip_Rect (
                        Renderer  => Renderer,
                        Content   => Content,
                        Clip_X    => Clip_X,
                        Clip_Y    => Clip_Y,
                        Prev_Saved => Clip_Saved,
                        Prev_Clip => Prev_Clip,
                        Out_Clip  => Clip_Rect)
                     then
                        Use_Clip :=
                          Set_Clip (Renderer, Clip_Rect'Access, Widget_Tree);
                     else
                        Use_Clip := False;
                        Skip_Children := True;
                     end if;
                  end if;
               end if;
            end if;
         end;
      end if;

      if not Skip_Children then
         declare
            Saved_Scroll_X : constant Float := Get_Scroll_X (Ctx);
            Saved_Scroll_Y : constant Float := Get_Scroll_Y (Ctx);
         begin
            --  Right to left an offset is negative.
            if W.Scroll_Offset_X /= 0.0 and then Is_Scroll_Enabled_X (W) then
               Set_Scroll_X (Ctx, Saved_Scroll_X - Float (W.Scroll_Offset_X));
            end if;
            if W.Scroll_Offset_Y /= 0.0 and then Is_Scroll_Enabled_Y (W) then
               Set_Scroll_Y (Ctx, Saved_Scroll_Y - Float (W.Scroll_Offset_Y));
            end if;
            for Child of W.Children loop
               Render_Tree_Impl (Child.all, Ctx, Widget_Visibility);
            end loop;
            Set_Scroll_X (Ctx, Saved_Scroll_X);
            Set_Scroll_Y (Ctx, Saved_Scroll_Y);
         exception
            when others =>
               Set_Scroll_X (Ctx, Saved_Scroll_X);
               Set_Scroll_Y (Ctx, Saved_Scroll_Y);
               raise;
         end;
      end if;

      if Use_Clip then
         Restore_Clip (Renderer, Prev_Clip'Access, Clip_Saved, Widget_Tree);
      end if;

      if Widget_Is_Visible then
         Render_Shared_Scrollbar (W, Ctx);
      end if;
   exception
      --  A widget that raises while drawing leaves the context's scroll
      --  and the renderer's clip as they were found.
      when others =>
         if Use_Clip then
            Restore_Clip (Renderer, Prev_Clip'Access, Clip_Saved, Widget_Tree);
         end if;
         raise;
   end Render_Tree_Impl;

   procedure Render_Tree (W : in out Widget'Class; Ctx : in out Render_Context) is
      Mark : Walk_Mark (W'Access, True);
      pragma Unreferenced (Mark);
   begin
      Render_Tree_Impl (W, Ctx, Visibility_Visible);
   end Render_Tree;

   procedure Update_And_Render (W : in out Widget'Class; Ctx : in out Render_Context) is
   begin
      Update (W);
      Render_Tree (W, Ctx);
   end Update_And_Render;
---------------------------------------------------------------------------
   --  Content Measurement
   ---------------------------------------------------------------------------

   function Measure_Content(W : Widget) return Size_2D is
      Result : Size_2D := (0.0, 0.0);


   begin
      for I in 1 .. Item_Count(W) loop
         declare
            Current : constant Item := Get_Item(W, I);
         begin
            if Ref (Current.Computed_Style).Display /= Display_None then
               case Current.Kind is
                  when Panel_Item =>
                     Result := Max(Result, (Current.Geometry.Width, Current.Geometry.Height));

                  when Text_Item =>
                     Result := Max(Result, (Current.Geometry.Width, Current.Geometry.Height));

                  when Image_Item =>
                     if not Current.Is_Background
                        and then Is_Valid (Current.Image_Source)
                     then
                        declare
                           Img_W, Img_H : Pixel_Type;
                           Style : Resolved_Style renames
                             Ref (Current.Computed_Style).all;
                           Width_Fixed  : constant Boolean := Style.Width.Kind = Fixed;
                           Height_Fixed : constant Boolean := Style.Height.Kind = Fixed;
                        begin
                           Get_Size (Current.Image_Source, Img_W, Img_H);

                           if Width_Fixed or Height_Fixed then
                              declare
                                 Intrinsic_W : constant Pixel_Type := Img_W;
                                 Intrinsic_H : constant Pixel_Type := Img_H;
                              begin
                                 if Width_Fixed then
                                    Img_W := Size_To_Px (Style.Width, W.Geometry.Width);
                                 end if;
                                 if Height_Fixed then
                                    Img_H := Size_To_Px (Style.Height, W.Geometry.Height);
                                 end if;

                                 if Width_Fixed and then not Height_Fixed
                                   and then Intrinsic_W > 0.0
                                 then
                                    Img_H := Img_W * Intrinsic_H / Intrinsic_W;
                                 elsif Height_Fixed and then not Width_Fixed
                                   and then Intrinsic_H > 0.0
                                 then
                                    Img_W := Img_H * Intrinsic_W / Intrinsic_H;
                                 end if;
                              end;
                           end if;

                           Result := Max(Result, (Img_W, Img_H));
                        end;
                     end if;
               end case;
            end if;
         end;
      end loop;

      for Child of W.Children loop
         if Widget_Participates (Child.all) then
            declare
               Child_Size : constant Size_2D := Measure_Content(Child.all);
            begin
               Result := Max(Result, Child_Size);
            end;
         end if;
      end loop;

      return Result;
   end Measure_Content;

   function Measure_Content_CW (W : Widget'Class) return Size_2D is
     (Measure_Content (W));
   function Measure_Content_W is new Wrap_Measure (Measure_Content_CW);
   function Measure_Content (H : Widget_Handle) return Size_2D
     renames Measure_Content_W;

   function Measure_Key_Of (W : Widget'Class) return Measure_Key is
     ((Epoch    => Current_Layout_Epoch,
       Laid_Out => W.Last_Layout_Epoch,
       Style    => W.Style_Version,
       Content  => W.Content_Version,
       States   => Get_States (W),
       Width    => W.Geometry.Width,
       Height   => W.Geometry.Height));

   --  Whether W has answered this since anything it depends on changed,
   --  and the answer. At_Width: Width is given.
   function Remembered
     (W : Widget'Class; Basis : Size_Basis; At_Width : Boolean; Width : Pixel_Type;
      Size : out Size_2D) return Boolean
   is
      M : Measured_Size renames W.Measured (Basis, At_Width);
   begin
      Size := M.Size;
      return M.Known and then M.Width = Width and then W.Measured_For = Measure_Key_Of (W);
   end Remembered;

   procedure Remember
     (W : Widget'Class; Basis : Size_Basis; At_Width : Boolean; Width : Pixel_Type;
      Size : Size_2D)
   is
      W_Mut : constant access Widget'Class := W'Unrestricted_Access;
      Key   : constant Measure_Key := Measure_Key_Of (W);
   begin
      if W_Mut.Measured_For /= Key then
         W_Mut.Measured_For := Key;
         W_Mut.Measured := [others => [others => <>]];
      end if;
      W_Mut.Measured (Basis, At_Width) := (True, Width, Size);
   end Remember;

   function Demanded_Size (W : Widget'Class) return Size_2D is
   begin
      return Size : Size_2D do
         if not Remembered (W, Demanded, False, 0.0, Size) then
            Size := Get_Min_Size (W);
            Remember (W, Demanded, False, 0.0, Size);
         end if;
      end return;
   end Demanded_Size;

   function Content_Least
     (W : Widget'Class; Width : Pixel_Type := Unknown_Assigned_Width) return Size_2D
   is
      At_Width : constant Boolean := Width /= Unknown_Assigned_Width;
   begin
      return Size : Size_2D do
         if not Remembered (W, Content_Minimum, At_Width, Width, Size) then
            Size := (if At_Width then Get_Content_Min_Size_At_Width (W, Width)
                     else Get_Content_Min_Size (W));
            Remember (W, Content_Minimum, At_Width, Width, Size);
         end if;
      end return;
   end Content_Least;

   --  A percentage counts as zero: its containing block is unknown here
   --  (CSS Sizing 3, 5.2.1, a cyclic percentage in an intrinsic
   --  contribution), and block layout applies it where it is known.
   --  Against the widget's own geometry each pass would feed the next
   --  its answer.
   function Get_Min_Size(W : Widget) return Size_2D is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      Min_W, Min_H : Pixel_Type := 0.0;
   begin
      if Style.Min_Width.Kind = Fixed
        and then not Adi.CSS_Calc.Has_Percent (Style.Min_Width.Size)
      then
         Min_W := Size_To_Px (Style.Min_Width, W.Geometry.Width);
      end if;

      if Style.Min_Height.Kind = Fixed
        and then not Adi.CSS_Calc.Has_Percent (Style.Min_Height.Size)
      then
         Min_H := Size_To_Px (Style.Min_Height, W.Geometry.Height);
      end if;

      --  When no explicit min is set, use 0 rather than Measure_Content.
      --  Measure_Content on containers reads item geometry from the previous
      --  frame, so during window shrink the stale (larger) size becomes the
      --  minimum, preventing the flex shrink algorithm from reducing items.
      --  Explicit min-width/min-height values are still respected above.

      return (Min_W, Min_H);
   end Get_Min_Size;

   ------------------------
   -- Get_Content_Min_Size --
   ------------------------

   function Get_Content_Min_Size (W : Widget) return Size_2D is
      pragma Unreferenced (W);
   begin
      return (0.0, 0.0);
   end Get_Content_Min_Size;

   function Get_Preferred_Size (W : Widget'Class) return Size_2D is
      Result : Size_2D;
   begin
      Inc_Sat (Perf_Pref_Calls);

      if Remembered (W, Preferred, False, 0.0, Result) then
         Inc_Sat (Perf_Pref_Hits);
         return Result;
      end if;

      declare
         Style : Resolved_Style renames
           Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
         --  Read before the dispatching calls below: a stored style does
         --  not stand across them.
         Height  : constant Size_Value := Style.Height;
         Padding : constant Edge_Pixels := Get_Padding_Px (Style);
         Border  : constant Edge_Pixels := Get_Border_Width_Px (Style);
         --  A box scrolling on either axis takes the floor across: what
         --  it holds is laid out at the width it is given and scrolled
         --  to, so its content does not size it.
         Scrollable_X : constant Boolean :=
           Is_Scroll_Enabled_X (W) or else Is_Scroll_Enabled_Y (W);
         Scrollable_Y : constant Boolean := Is_Scroll_Enabled_Y (W);
         --  A percentage resolves against a containing block this query
         --  knows nothing about, so it is left to the layout pass that
         --  does and the axis counts as auto here. Resolving it against
         --  the widget's own geometry would reapply it every pass: a
         --  height: 50% child already at 200 would come back as 100,
         --  then 50.
         Sized_W : constant Boolean :=
           Style.Width.Kind = Fixed and then not Adi.CSS_Calc.Has_Percent (Style.Width.Size);
         Sized_H : constant Boolean :=
           Style.Height.Kind = Fixed and then not Adi.CSS_Calc.Has_Percent (Style.Height.Size);

         Pref_W, Pref_H : Pixel_Type := 0.0;
         Need_Content_W : Boolean := False;
         Need_Content_H : Boolean := False;
      begin
         if Sized_W then
            Pref_W := Size_To_Px (Style.Width, W.Geometry.Width);
         elsif Scrollable_X then
            Pref_W := Outer_Size
              ((Demanded_Size (W).Width, 0.0), Padding, Border).Width;
         else
            Need_Content_W := True;
         end if;

         if Sized_H then
            Pref_H := Size_To_Px (Height, W.Geometry.Height);
         elsif Scrollable_Y then
            --  Scrollable containers should not report full content
            --  height as preferred size — use min-height instead so the
            --  window can shrink and let the scroll mechanism activate.
            --  Always include padding + border so the container chrome
            --  is never clipped.
            Pref_H := Outer_Size
              ((0.0, Demanded_Size (W).Height), Padding, Border).Height;
         else
            Need_Content_H := True;
         end if;

         if Need_Content_W or Need_Content_H then
            declare
               Content : constant Size_2D := Measure_Content (W);
            begin
               if Need_Content_W then
                  Pref_W := Content.Width;
               end if;
               if Need_Content_H then
                  Pref_H := Content.Height;
               end if;
            end;
         end if;

         Result := Max ((Pref_W, Pref_H), Outer_Size ((0.0, 0.0), Padding, Border));

         Remember (W, Preferred, False, 0.0, Result);
         return Result;
      end;
   end Get_Preferred_Size;

   function Get_Min_Size_CW (W : Widget'Class) return Size_2D is
     (Get_Min_Size (W));
   function Get_Min_Size_W is new Wrap_Measure (Get_Min_Size_CW);
   function Get_Min_Size (H : Widget_Handle) return Size_2D
     renames Get_Min_Size_W;

   function Get_Content_Min_Size_CW (W : Widget'Class) return Size_2D is
     (Get_Content_Min_Size (W));
   function Get_Content_Min_Size_W is new Wrap_Measure (Get_Content_Min_Size_CW);
   function Get_Content_Min_Size (H : Widget_Handle) return Size_2D
     renames Get_Content_Min_Size_W;

   function Effective_Wrap_Width
     (Attrs     : Adi.Font.Font_Attributes;
      Content   : String;
      Available : Pixel_Type) return Pixel_Type is
   begin
      if Available <= 0.0 or else Content'Length = 0 then
         return Available;
      end if;
      return Pixel_Type'Max
        (Available, Adi.Font.Measure_Min_Text_Width (Attrs, Content));
   end Effective_Wrap_Width;

   --  A widget whose size does not depend on the width it is given
   --  answers the width query with its ordinary measurement. That has to
   --  be the *widget's* measurement, not this base one: far more widgets
   --  override Measure_Content than override this, so calling
   --  Measure_Content on the Widget view here would answer for all of
   --  those out of the item list -- reporting, for instance, an image's
   --  intrinsic pixel height where Adi.Widget.Image deliberately reports
   --  nothing, because an image is scaled by the layout.
   function Measure_Content_At_Width
     (W : Widget; Assigned_Width : Pixel_Type) return Size_2D
   is
      pragma Unreferenced (Assigned_Width);
   begin
      return Measure_Content (Widget'Class (W));
   end Measure_Content_At_Width;

   --  Same shape as Get_Preferred_Size: a declared size wins, and only
   --  the axes left to the content are measured -- here at the width the
   --  caller says the widget will get.
   function Measure_At_Width
     (W : Widget'Class; Assigned_Width : Pixel_Type) return Size_2D
   is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      --  Read before the dispatching calls below: a stored style does
      --  not stand across them.
      Padding : constant Edge_Pixels := Get_Padding_Px (Style);
      Border  : constant Edge_Pixels := Get_Border_Width_Px (Style);
      Scrollable_Y : constant Boolean := Is_Scroll_Enabled_Y (W);
      Pref_H : Pixel_Type := 0.0;
      Need_Content_H : Boolean := False;
      Result : Size_2D;
   begin
      if Remembered (W, Preferred, True, Assigned_Width, Result) then
         return Result;
      end if;

      --  Assigned_Width is the width the caller resolved and will render
      --  at, so it is reported back unchanged. Resolving the widget's own
      --  width again here would apply a percentage twice: a width: 50%
      --  child already narrowed to 150 would come back as 75.

      --  A percentage height resolves against a container this query
      --  knows nothing about, so it is left to the layout pass that does.
      case Style.Height.Kind is
         when Fixed =>
            if not Adi.CSS_Calc.Has_Percent (Style.Height.Size) then
               Pref_H := Size_To_Px (Style.Height, W.Geometry.Height);
            else
               Need_Content_H := True;
            end if;
         when others =>
            if Scrollable_Y then
               --  A scroll container reports its floor, not its content:
               --  the content is what it scrolls.
               Pref_H :=
                 Outer_Size ((0.0, Demanded_Size (W).Height), Padding, Border).Height;
            else
               Need_Content_H := True;
            end if;
      end case;

      if Need_Content_H then
         Pref_H := Measure_Content_At_Width (W, Assigned_Width).Height;
      end if;

      Result := (Assigned_Width,
                 Pixel_Type'Max
                   (Pref_H, Outer_Size ((0.0, 0.0), Padding, Border).Height));
      Remember (W, Preferred, True, Assigned_Width, Result);
      return Result;
   end Measure_At_Width;

   function Capped (Content : Pixel_Type; Maximum : Size_Value) return Pixel_Type is
     (if Maximum.Kind = Fixed and then not Adi.CSS_Calc.Has_Percent (Maximum.Size)
      then Pixel_Type'Min (Content, Size_To_Px (Maximum))
      else Content);

   --  Effective_Min_Size, W's content minimum being Content.
   function Minimum_Over
     (W : Widget'Class; Content : Size_2D) return Size_2D
   is
      Style    : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      --  Read before the dispatching calls below: a stored style does
      --  not stand across them.
      Min_W    : constant Size_Value     := Style.Min_Width;
      Decl_W   : constant Size_Value     := Style.Width;
      Over_X   : constant Overflow_Value := Style.Overflow_X;
      Min_H    : constant Size_Value     := Style.Min_Height;
      Decl_H   : constant Size_Value     := Style.Height;
      Over_Y   : constant Overflow_Value := Style.Overflow_Y;
      Max_W    : constant Size_Value     := Style.Max_Width;
      Max_H    : constant Size_Value     := Style.Max_Height;
      Least    : constant Size_2D := Outer_Size ((0.0, 0.0), Style);
      Least_Own : constant Size_2D := Demanded_Size (W);
   begin
      return Max
        (Least,
         (Width  =>
            Axis_Minimum (Min_W, Decl_W, Over_X,
                          Least_Own.Width, Capped (Content.Width, Max_W)),
          Height =>
            Axis_Minimum (Min_H, Decl_H, Over_Y,
                          Least_Own.Height, Capped (Content.Height, Max_H))));
   end Minimum_Over;

   function Effective_Min_Size (W : Widget'Class) return Size_2D is
     (Minimum_Over (W, Content_Least (W)));

   function Effective_Min_Size_W is new Wrap_Measure (Effective_Min_Size);
   function Effective_Min_Size (H : Widget_Handle) return Size_2D
     renames Effective_Min_Size_W;

   function Get_Content_Min_Size_At_Width
     (W : Widget; Assigned_Width : Pixel_Type) return Size_2D
   is
      pragma Unreferenced (Assigned_Width);
   begin
      --  Class-wide, or a widget that overrides only the widthless
      --  primitive would be bypassed by its own default.
      return Content_Least (W);
   end Get_Content_Min_Size_At_Width;

   --  One construction of a flex item's inputs, used by the layout that
   --  places the children and by the measurement that only needs to know
   --  how wide each of them ends up. Assigned_Width, when known, makes
   --  the base and the automatic minimum reflect the width the child is
   --  actually given rather than its unconstrained preference.
   function Make_Flex_Child_Info
     (Child          : Widget'Class;
      Direction      : Flex_Direction_Value;
      Content        : Rectangle;
      Assigned_Width : Pixel_Type := Unknown_Assigned_Width)
      return Flex_Child_Info
   is
      Child_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Child, Main_Part)).all;
      --  Read before the dispatching calls below: a stored style does
      --  not stand across them.
      Width  : constant Size_Value := Child_Style.Width;
      Height : constant Size_Value := Child_Style.Height;
      Content_Size : constant Size_2D := (Content.Width, Content.Height);
      Sizes : Flex_Item_Sizes;

      --  A percentage needs a container to resolve against.
      function Declared_Px (S : Size_Value; Of_Size : Pixel_Type)
        return Pixel_Type is
        (if S.Kind = Fixed and then (not Adi.CSS_Calc.Has_Percent (S.Size) or else Of_Size > 0.0)
         then Size_To_Px (S, Of_Size) else Pixel_Type'Last);

      function Max_Px (S : Size_Value; Of_Size : Pixel_Type)
        return Pixel_Type is
        (if S.Kind = Fixed then Size_To_Px (S, Of_Size) else Pixel_Type'Last);
   begin
      Sizes.Preferred :=
        (if Assigned_Width = Unknown_Assigned_Width
         then Get_Preferred_Size (Child)
         else Measure_At_Width (Child, Assigned_Width));

      --  A declared cross percentage counts as definite, but the
      --  preferred size had no container to resolve it against; the
      --  line is that container.
      declare
         Declared_Cross : constant Size_Value :=
           (if Is_Row_Direction (Direction) then Height else Width);
      begin
         if Declared_Cross.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (Declared_Cross.Size)
         then
            Sizes.Preferred := Make_Size
              (Get_Main_Size (Sizes.Preferred, Direction),
               Size_To_Px (Declared_Cross,
                           Get_Cross_Size (Content_Size, Direction)),
               Direction);
         end if;
      end;

      Sizes.Demand := Demanded_Size (Child);

      --  No width assigned yet, so the base comes from the unconstrained
      --  preference; the pass after placement asks again once a width is
      --  known.
      Sizes.Base := Resolved_Flex_Base
        (Child          => Child,
         Direction      => Direction,
         Assigned_Width => Unknown_Assigned_Width,
         Container_Main => Get_Main_Size (Content_Size, Direction));

      Sizes.Content_Min := Content_Least (Child, Assigned_Width);
      Sizes.Declared    :=
        (Declared_Px (Width, Content.Width),
         Declared_Px (Height, Content.Height));

      declare
         Style : Resolved_Style renames Part_Style_Again (Child, Main_Part).all;
      begin
         Sizes.Max    :=
           (Max_Px (Style.Max_Width, Content.Width),
            Max_Px (Style.Max_Height, Content.Height));
         Sizes.Max_Caps :=
           Is_Row_Direction (Direction)
           or else Style.Max_Height.Kind /= Fixed
           or else not Adi.CSS_Calc.Has_Percent (Style.Max_Height.Size)
           or else Part_Style_Again (Child.Parent.all, Main_Part).Height.Kind = Fixed;
         Sizes.Margin := Get_Margin_Px (Style);
         Sizes.Least  := Outer_Size ((0.0, 0.0), Style);

         --  Down a column, an auto width is fit-content (CSS Flexbox 9.4).
         if not Is_Row_Direction (Direction) and then Width.Kind /= Fixed then
            Sizes.Preferred.Width := Pixel_Type'Min
              (Sizes.Preferred.Width,
               Pixel_Type'Max
                 (Sizes.Content_Min.Width,
                  Content.Width - Sizes.Margin.Left - Sizes.Margin.Right));
         end if;

         return Make_Flex_Child_Info (Style, Direction, Sizes);
      end;
   end Make_Flex_Child_Info;

   function Flex_Row_Child_Widths
     (W : Widget'Class; Content_Width : Pixel_Type) return Flex_Row_Items
   is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      --  Read before the dispatching calls below: a stored style does
      --  not stand across them.
      Direction : constant Flex_Direction_Value := Style.Flex_Direction;
      Wrap      : constant Flex_Wrap_Value      := Style.Flex_Wrap;
      Gap       : constant Pixel_Type :=
        Get_Main_Gap (Style.Gap, Style.Flex_Direction);
      Content : constant Rectangle :=
        (X => 0.0, Y => 0.0, Width => Content_Width, Height => 0.0);

      --  Same rule the containers use to decide who is on the line.
      function Counts (Child : Widget_Access) return Boolean is
        (Child /= null
         and then Has_Flag (Child.all, Visible)
         and then Ref (Get_Resolved_Part_Handle (Child.all, Main_Part)).Display
                    /= Display_None
         and then Ref (Get_Resolved_Part_Handle (Child.all, Main_Part)).Position
                    /= Absolute);

      N : Natural := 0;
   begin
      if (Style.Display /= Flex and then Style.Display /= Inline_Flex)
        or else not Is_Row_Direction (Direction)
        or else Content_Width <= 0.0
      then
         return [1 .. 0 => <>];
      end if;

      for Child of W.Children loop
         if Counts (Child) then
            N := N + 1;
         end if;
      end loop;

      if N = 0 then
         return [1 .. 0 => <>];
      end if;

      return Result : Flex_Row_Items (1 .. N) do
      declare
         Infos_H  : Heap_Flex_Infos.Holder (1, N);
         Infos    : Flex_Child_Info_Array renames Infos_H.Data.all;
         Ranges_H : Heap_Flex_Lines.Holder (1, N);
         Ranges   : Flex_Line_Array renames Ranges_H.Data.all;
         Lines    : Natural := 0;
         I      : Natural := 0;
      begin
         for Child of W.Children loop
            if Counts (Child) then
               I := I + 1;
               Infos (I) := Make_Flex_Child_Info
                 (Child     => Child.all,
                  Direction => Direction,
                  Content   => Content);
            end if;
         end loop;

         --  Lines first, then each line flexes within the same width:
         --  the arrangement measurement reports has to be the one
         --  layout will produce.
         Form_Flex_Lines
           (Container_Main => Content_Width,
            Main_Gap       => Gap,
            Direction      => Direction,
            Wrap           => Wrap,
            Children       => Infos,
            Lines          => Ranges,
            Count          => Lines);

         for L in 1 .. Lines loop
            Distribute_Main_Sizes
              (Container_Main => Content_Width,
               Main_Gap       => Gap,
               Direction      => Direction,
               Children       => Infos (Ranges (L).First .. Ranges (L).Last));
            for K in Ranges (L).First .. Ranges (L).Last loop
               Result (K) := (Width => Infos (K).Computed_Main, Line => L);
            end loop;
         end loop;
      end;
      end return;
   end Flex_Row_Child_Widths;

   function Outline_Expansion
     (Style : Adi.CSS_Styles.Resolved_Style) return Pixel_Type is
   begin
      if Style.Outline_Style = Outline_None
        or else Outline_Px (Style.Outline_Width) <= 0.0
      then
         return 0.0;
      end if;
      return Pixel_Type (Outline_Px (Style.Outline_Offset)
                         + Float'Max (1.0, Outline_Px (Style.Outline_Width)));
   end Outline_Expansion;

   function Resolve_Shadow_Geometry
     (Style : Adi.CSS_Styles.Resolved_Style;
      Geom  : Rectangle) return Shadow_Geometry
   is
      Shadow : Box_Shadow_Value renames Style.Box_Shadow;
      Offset_X : constant Pixel_Type :=
        Length_To_Px (Shadow.Offset_X, Geom.Width);
      Offset_Y : constant Pixel_Type :=
        Length_To_Px (Shadow.Offset_Y, Geom.Height);
      Blur : constant Natural :=
        Natural'Max (0, Device_Round (Length_To_Px (Shadow.Blur_Radius, Geom.Width)));
      Spread : constant Pixel_Type :=
        Length_To_Px (Shadow.Spread_Radius, Geom.Width);
      --  A blurred shadow fades out over three radii, so that is how far
      --  the texture reaches beyond the spread.
      Expand : constant Pixel_Type := Spread + 3.0 * Pixel_Type (Blur);
   begin
      return
        (Blur     => Blur,
         Spread   => Spread,
         Offset_X => Offset_X,
         Offset_Y => Offset_Y,
         Dst      =>
           (X      => Geom.X - Expand + Offset_X,
            Y      => Geom.Y - Expand + Offset_Y,
            Width  => Geom.Width  + 2.0 * Expand,
            Height => Geom.Height + 2.0 * Expand));
   end Resolve_Shadow_Geometry;

   function Item_Paint_Bounds
     (Style : Adi.CSS_Styles.Resolved_Style;
      Geom  : Rectangle) return Rectangle
   is
      Sh : constant Shadow_Geometry := Resolve_Shadow_Geometry (Style, Geom);

      Outline : constant Pixel_Type := Outline_Expansion (Style);

      --  Union of the box itself, its outline, and where the shadow
      --  lands after being offset.
      Left   : constant Pixel_Type :=
        Pixel_Type'Min (Geom.X - Outline, Sh.Dst.X);
      Top    : constant Pixel_Type :=
        Pixel_Type'Min (Geom.Y - Outline, Sh.Dst.Y);
      Right  : constant Pixel_Type :=
        Pixel_Type'Max (Geom.X + Geom.Width + Outline,
                        Sh.Dst.X + Sh.Dst.Width);
      Bottom : constant Pixel_Type :=
        Pixel_Type'Max (Geom.Y + Geom.Height + Outline,
                        Sh.Dst.Y + Sh.Dst.Height);
   begin
      return (X      => Left,
              Y      => Top,
              Width  => Pixel_Type'Max (0.0, Right - Left),
              Height => Pixel_Type'Max (0.0, Bottom - Top));
   end Item_Paint_Bounds;

   function Resolved_Flex_Base
     (Child          : Widget'Class;
      Direction      : Flex_Direction_Value;
      Assigned_Width : Pixel_Type;
      Container_Main : Pixel_Type) return Pixel_Type
   is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Child, Main_Part)).all;
      --  The child's padding and border, which its base holds. The
      --  measured sizes auto takes hold them already.
      function Least return Pixel_Type is
        (Get_Main_Size (Outer_Size ((0.0, 0.0), Style), Direction));
   begin
      case Style.Flex_Basis.Kind is
         when Fixed =>
            return Pixel_Type'Max
              (Least, Length_To_Px (Style.Flex_Basis.Size, Container_Main));
         when CSS_Styles.Content =>
            --  Sized from the content and nothing else. That is what
            --  separates it from auto, which lets a declared width or
            --  height stand in for the content first. Measure_Content
            --  and its width-aware form both leave CSS sizing off.
            declare
               --  Read before the dispatching calls below: a stored
               --  style does not stand across them.
               Floor : constant Pixel_Type := Least;
            begin
               return Pixel_Type'Max
                 (Floor,
                  Get_Main_Size
                    ((if Assigned_Width = Unknown_Assigned_Width
                      then Measure_Content (Child)
                      else Measure_Content_At_Width (Child, Assigned_Width)),
                     Direction));
            end;
         when Auto =>
            --  Defers to a declared main size, which is exactly what
            --  Measure_At_Width and Get_Preferred_Size apply on top --
            --  except for a percentage, which both report as auto for
            --  want of a containing block. This is that containing
            --  block, so the fraction is taken here.
            --
            --  Container_Main is the container's own content box and
            --  never the item's geometry, so no pass can narrow the
            --  basis the pass before it produced. Zero means the
            --  container is still being sized and has no size to take a
            --  fraction of; CSS falls back to the content there.
            declare
               Main_Size : constant Size_Value :=
                 (if Is_Row_Direction (Direction)
                  then Style.Width
                  else Style.Height);
            begin
               if Main_Size.Kind = Fixed
                 and then Adi.CSS_Calc.Has_Percent (Main_Size.Size)
                 and then Container_Main > 0.0
               then
                  return Pixel_Type'Max
                    (Least, Size_To_Px (Main_Size, Container_Main));
               end if;
            end;

            if Assigned_Width = Unknown_Assigned_Width then
               return Get_Main_Size (Get_Preferred_Size (Child), Direction);
            end if;
            return Get_Main_Size
              (Measure_At_Width (Child, Assigned_Width), Direction);
      end case;
   end Resolved_Flex_Base;

   function Effective_Min_Size_At_Width
     (W : Widget'Class; Assigned_Width : Pixel_Type) return Size_2D is
     (Minimum_Over (W, Content_Least (W, Assigned_Width)));

   function Effective_Min_Size_At_Width_W is
     new Wrap_Measure_At (Effective_Min_Size_At_Width);
   function Effective_Min_Size_At_Width
     (H : Widget_Handle; Assigned_Width : Pixel_Type) return Size_2D
     renames Effective_Min_Size_At_Width_W;

   function Measure_At_Width_W is new Wrap_Measure_At (Measure_At_Width);
   function Measure_At_Width
     (H : Widget_Handle; Assigned_Width : Pixel_Type) return Size_2D
     renames Measure_At_Width_W;

   function Get_Preferred_Size_W is new Wrap_Measure (Get_Preferred_Size);
   function Get_Preferred_Size (H : Widget_Handle) return Size_2D
     renames Get_Preferred_Size_W;

   procedure Layout_Walked (W : in out Widget'Class) is
      Walking : Walk_Mark (W'Access, True);
      pragma Unreferenced (Walking);
   begin
      Layout (W);
   end Layout_Walked;

   procedure Layout_W is new Wrap_CW_Proc (Layout_Walked);
   procedure Layout (H : Widget_Handle) renames Layout_W;

   ---------------------------------------------------------------------------
   --  Flex Layout
   ---------------------------------------------------------------------------

   function Is_Flex_Container(W : Widget'Class) return Boolean is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
   begin
      return Style.Display = Flex or Style.Display = Inline_Flex;
   end Is_Flex_Container;

   function Static_In_Flex
     (Container : Flex_Layout_Context; Box : Rectangle;
      Item      : Resolved_Style; M : Edge_Pixels; W, H : Pixel_Type) return Point
   is
      Is_Row  : constant Boolean := Is_Row_Direction (Container.Direction);
      Swapped : constant Boolean := Container.Wrap = Wrap_Reverse;
      Align   : constant Align_Self_Value :=
        Used_Align_Self
          (Item.Align_Self, Container.Align_Items,
           Swapped =>
             (not Is_Row and then Item.Direction /= Container.Inline_Direction) /= Swapped);
      Ctx     : Flex_Layout_Context := Container;
      Child   : Flex_Child_Info_Array (1 .. 1);
   begin
      Ctx.Container := Box;
      Ctx.Wrap := No_Wrap;
      --  wrap-reverse swaps the line's flex-start and flex-end, but not
      --  the start a baseline falls back to (CSS Box Alignment 3 4.2).
      Child (1) :=
        (Flex_Shrink       => 0.0,
         Flex_Basis        => (if Is_Row then W else H),
         Basis_Is_Definite => True,
         Align_Self        =>
           (if Align = Center then Center
            elsif Align = Baseline then Flex_Start
            elsif (Align = Flex_End) /= Swapped then Flex_End
            else Flex_Start),
         Content_Cross     => (if Is_Row then H else W),
         Cross_Is_Definite => True,
         Margin            => M,
         others            => <>);
      Compute_Flex_Layout (Ctx, Child);
      declare
         R : Rectangle renames Flex_To_Rectangles (Ctx, Child) (1);
      begin
         return (R.X, R.Y);
      end;
   end Static_In_Flex;

   function Absolute_Corner
     (Style      : Resolved_Style;
      RTL        : Boolean;
      CB         : Rectangle;
      L, R, T, B : Pixel_Type;
      W, H       : Pixel_Type;
      M          : Edge_Pixels;
      Static     : Point) return Point
   is
      None : constant Pixel_Type := Pixel_Type'Last;

      --  Along one axis, Room long. Holds: the start holds where the box
      --  is larger than its room, From_End: that start is the far edge.
      function Along
        (Room, First, Last, Size, M_First, M_Last, Static : Pixel_Type;
         Auto_First, Auto_Last, Holds, From_End : Boolean) return Pixel_Type
      is
         Free : Pixel_Type;
      begin
         if First = None and then Last = None then
            return Static;
         elsif Last = None then
            return First + M_First;
         end if;
         Free := Room - Last - M_Last - Size;
         if First = None then
            return Free;
         end if;
         Free := Free - First - M_First;
         return First + M_First
           + (if Auto_First and then Auto_Last and then (Free >= 0.0 or else not Holds)
              then Free / 2.0
              elsif Auto_First and then not Auto_Last then Free
              elsif From_End and then Auto_First = Auto_Last then Free
              else 0.0);
      end Along;

      function Is_Auto (Side : Edge) return Boolean is (Style.Margin (Side).Kind = Auto);
      X : constant Pixel_Type :=
        Along (CB.Width, L, R, W, M.Left, M.Right, Static.X - CB.X,
               Is_Auto (Left), Is_Auto (Right), Holds => True, From_End => RTL);
      Y : constant Pixel_Type :=
        Along (CB.Height, T, B, H, M.Top, M.Bottom, Static.Y - CB.Y,
               Is_Auto (Top), Is_Auto (Bottom), Holds => False, From_End => False);
   begin
      return (CB.X + X, CB.Y + Y);
   end Absolute_Corner;

   --  Resolve inset offsets and position an absolute child within a container
   --  content box.  Applies top/right/bottom/left offsets, with dual-inset
   --  sizing when both horizontal or both vertical insets are present and no
   --  explicit CSS width/height is set.
   procedure Position_Absolute_Child
     (Child       : in out Widget'Class;
      Child_Style : Resolved_Style;
      Container   : Rectangle)
   is
      function Px (V : Inset_Value; Of_Size : Pixel_Type) return Pixel_Type is
        (if V.Kind = Fixed then Inset_To_Px (V, Of_Size) else Pixel_Type'Last);

      function Limit (V : Size_Value; Of_Size, Unset : Pixel_Type) return Pixel_Type is
        (if V.Kind = Fixed then Size_To_Px (V, Of_Size) else Unset);

      None : constant Pixel_Type := Pixel_Type'Last;
      L : constant Pixel_Type := Px (Child_Style.Left, Container.Width);
      R : constant Pixel_Type := Px (Child_Style.Right, Container.Width);
      T : constant Pixel_Type := Px (Child_Style.Top, Container.Height);
      B : constant Pixel_Type := Px (Child_Style.Bottom, Container.Height);
      M : constant Edge_Pixels := Get_Margin_Px (Child_Style);
      --  Read before the dispatching calls below: Child_Style may be a
      --  stored value, which does not stand across them.
      Width  : constant Size_Value := Child_Style.Width;
      Height : constant Size_Value := Child_Style.Height;
      Low    : constant Size_2D :=
        (Limit (Child_Style.Min_Width, Container.Width, 0.0),
         Limit (Child_Style.Min_Height, Container.Height, 0.0));
      High   : constant Size_2D :=
        (Limit (Child_Style.Max_Width, Container.Width, None),
         Limit (Child_Style.Max_Height, Container.Height, None));
      Least  : constant Size_2D := Outer_Size ((0.0, 0.0), Child_Style);
      CW     : Pixel_Type := Get_Preferred_Size (Child).Width;
      CH     : Pixel_Type;
   begin
      if Width.Kind = Fixed then
         CW := Size_To_Px (Width, Container.Width);
      elsif L /= None and then R /= None then
         CW := Container.Width - L - R - M.Left - M.Right;
      end if;
      --  The minimum wins over the maximum (CSS 2.1 10.4, 10.7).
      CW := Pixel_Type'Max
        (Pixel_Type'Max (Low.Width, Least.Width), Pixel_Type'Min (CW, High.Width));

      if Height.Kind = Fixed then
         CH := Size_To_Px (Height, Container.Height);
      elsif T /= None and then B /= None then
         CH := Container.Height - T - B - M.Top - M.Bottom;
      else
         CH := Measure_At_Width (Child, CW).Height;
      end if;
      CH := Pixel_Type'Max
        (Pixel_Type'Max (Low.Height, Least.Height), Pixel_Type'Min (CH, High.Height));

      declare
         Style  : Resolved_Style renames Part_Style_Again (Child, Main_Part).all;
         Up     : Resolved_Style renames Part_Style_Again (Child.Parent.all, Main_Part).all;
         Static : constant Point :=
           (if Up.Display in Flex | Inline_Flex
            then Static_In_Flex (Make_Flex_Context (Up, Container), Container, Style, M, CW, CH)
            else (X => (if Up.Direction = Dir_RTL
                        then Container.X + Container.Width - M.Right - CW
                        else Container.X + M.Left),
                  Y => Container.Y + M.Top));
         At_Corner : constant Point :=
           Absolute_Corner
             (Style, Up.Direction = Dir_RTL, Container, L, R, T, B, CW, CH, M, Static);
      begin
         Set_Geometry (Child, (At_Corner.X, At_Corner.Y, CW, CH));
      end;
      Layout_Child (Child);
   end Position_Absolute_Child;

   --  Apply relative offset to a child after normal flow placement.
   --  Container is the parent content box, used as percentage basis.
   procedure Apply_Relative_Offset
     (Child     : in out Widget'Class;
      Container : Rectangle)
   is
      CS : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Child, Main_Part)).all;
   begin
      if CS.Position /= Relative then
         return;
      end if;
      declare
         G : Rectangle := Get_Geometry (Child);
         DX : constant Pixel_Type :=
           Inset_To_Px (CS.Left, Container.Width)
           - Inset_To_Px (CS.Right, Container.Width);
         DY : constant Pixel_Type :=
           Inset_To_Px (CS.Top, Container.Height)
           - Inset_To_Px (CS.Bottom, Container.Height);
      begin
         if DX /= 0.0 or else DY /= 0.0 then
            G.X := G.X + DX;
            G.Y := G.Y + DY;
            Set_Geometry (Child, G);
            --  Re-layout so descendants get updated coordinates
            Layout_Child (Child);
         end if;
      end;
   end Apply_Relative_Offset;

   procedure Perform_Flex_Layout(W : in out Widget'Class) is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      --  Read before the dispatching calls below: a stored style does
      --  not stand across them.
      Direction : constant Flex_Direction_Value := Style.Flex_Direction;
      Total_Children : constant Natural := Natural (W.Children.Length);
      Num_Children : Natural := 0;
      Num_Absolute : Natural := 0;

      Content : constant Rectangle := Content_Box(W.Geometry, Style);
   begin
      if Total_Children = 0 then
         return;
      end if;

      for Child of W.Children loop
         if Child /= null and then Widget_Participates (Child.all) then
            if Ref (Get_Resolved_Part_Handle (Child.all, Main_Part)).Position
                 = Absolute
            then
               Num_Absolute := Num_Absolute + 1;
            else
               Num_Children := Num_Children + 1;
            end if;
         end if;
      end loop;

      if Num_Children = 0 and then Num_Absolute = 0 then
         return;
      end if;

      declare
         Active_H : Heap_Children.Holder (1, Natural'Max (Num_Children, 1));
         Abs_H    : Heap_Children.Holder (1, Natural'Max (Num_Absolute, 1));
         Active_Children  : Child_Array renames Active_H.Data.all;
         Abs_Children     : Child_Array renames Abs_H.Data.all;
         Abs_Index        : Natural := 0;
         Context : Flex_Layout_Context;
         Children_Info_H : Heap_Flex_Infos.Holder (1, Natural'Max (Num_Children, 1));
         Children_Info   : Flex_Child_Info_Array renames Children_Info_H.Data.all;
         Child_Index : Natural := 0;
      begin
         Context := Make_Flex_Context (Style, Content);

         for Child of W.Children loop
            if Child /= null and then Widget_Participates (Child.all) then
               declare
                  Child_Style : Resolved_Style renames
                     Ref (Get_Resolved_Part_Handle (Child.all, Main_Part)).all;
               begin
                  if Child_Style.Position = Absolute then
                     Abs_Index := Abs_Index + 1;
                     Abs_Children (Abs_Index) := Child;
                  else
                     Child_Index := Child_Index + 1;
                     Active_Children (Child_Index) := Child;

                     declare
                        Info : Flex_Child_Info;
                     begin
                        Info := Make_Flex_Child_Info
                          (Child          => Child.all,
                           Direction      => Direction,
                           Content        => Content,
                           Assigned_Width => Unknown_Assigned_Width);
                        Children_Info(Child_Index) := Info;
                     end;
                  end if;
               end;
            end if;
         end loop;

         --  Run flex algorithm on flow children
         if Num_Children > 0 then
            Compute_Flex_Layout(Context,
              Children_Info (1 .. Num_Children));

            --  Convert to rectangles and apply
            declare
               Assigned : Rectangle_Array :=
                  Flex_To_Rectangles(Context,
                    Children_Info (1 .. Num_Children));

               --  The first pass sized every child from what it wants
               --  unconstrained, so a child whose height depends on its
               --  width -- wrapping text -- has not yet been asked the
               --  question that decides its height: how tall are you at
               --  the width you just got. Ask now, before any geometry
               --  is set, and re-run the algorithm if an answer differs.
               --  A declared height is not up for discussion.
               Remeasured : Boolean := False;
            begin
               for I in 1 .. Num_Children loop
                  declare
                     Child_Style : Resolved_Style renames
                       Ref (Get_Resolved_Part_Handle
                              (Active_Children (I).all, Main_Part)).all;
                     --  Read before the dispatching calls below: a stored style does
                     --  not stand across them.
                     Height_Kind : constant Size_Kind := Child_Style.Height.Kind;
                     Main_Over   : constant Overflow_Value :=
                       Main_Axis_Overflow (Child_Style, Direction);
                     Shrink      : constant Flex_Shrink_Value :=
                       Child_Style.Flex_Shrink;
                     Wanted : Size_2D;
                  begin
                     --  Direct flex sizing has already handled every
                     --  declared height, percentages included, so those
                     --  children are left alone here.
                     if Height_Kind /= Fixed
                       and then Assigned (I).Width > 0.0
                     then
                        Wanted := Measure_At_Width
                          (Active_Children (I).all, Assigned (I).Width);

                        if Is_Row_Direction (Direction) then
                           if abs (Wanted.Height
                                   - Children_Info (I).Content_Cross) > 0.5
                           then
                              Children_Info (I).Content_Cross := Wanted.Height;
                              Remeasured := True;
                           end if;
                        else
                           if abs (Wanted.Height
                                   - Children_Info (I).Content_Main) > 0.5
                           then
                              Children_Info (I).Content_Main := Wanted.Height;
                              Children_Info (I).Flex_Basis :=
                                Resolved_Flex_Base
                                  (Child          => Active_Children (I).all,
                                   Direction      => Direction,
                                   Assigned_Width => Assigned (I).Width,
                                   Container_Main => Get_Main_Size
                                     ((Content.Width, Content.Height),
                                      Direction));
                              Remeasured := True;
                           end if;

                           --  The automatic minimum is width-dependent
                           --  too, and it is wrong whether or not the base
                           --  size moved, so it is recomputed from the
                           --  same width every time. An item that scrolls
                           --  its own content still has none.
                           if not Is_Scroll_Container (Main_Over) then
                              declare
                                 Floor : constant Pixel_Type :=
                                   Pixel_Type'Max
                                     (Pixel_Type'Min
                                        (Effective_Min_Size_At_Width
                                           (Active_Children (I).all,
                                            Assigned (I).Width).Height,
                                         Children_Info (I).Cap_Main),
                                      (if Float (Shrink) = 0.0
                                       then Pixel_Type'Max
                                              (Children_Info (I).Main_Insets,
                                               Pixel_Type'Min
                                                 (Children_Info (I).Flex_Basis,
                                                  Children_Info (I).Max_Main))
                                       else Children_Info (I).Main_Insets));
                              begin
                                 if abs (Floor
                                         - Children_Info (I).Min_Main) > 0.5
                                 then
                                    Children_Info (I).Min_Main := Floor;
                                    Remeasured := True;
                                 end if;
                              end;
                           end if;
                        end if;
                     end if;
                  end;
               end loop;

               if Remeasured then
                  Compute_Flex_Layout
                    (Context, Children_Info (1 .. Num_Children));
                  Assigned := Flex_To_Rectangles
                    (Context, Children_Info (1 .. Num_Children));
               end if;

               for I in 1 .. Num_Children loop
                  Set_Geometry (Active_Children (I).all, Assigned (I));
               end loop;

               for I in 1 .. Num_Children loop
                  Layout_Child (Active_Children (I).all);
               end loop;

               --  Second pass: if any child grew (e.g. text wrapping
               --  increased height), re-run flex layout with updated
               --  sizes so siblings shift.
               declare
                  Any_Grew : Boolean := False;
               begin
                  for I in 1 .. Num_Children loop
                     declare
                        Child_Geom : constant Rectangle :=
                           Get_Geometry (Active_Children (I).all);
                        Actual_Main : constant Pixel_Type := Get_Main_Size
                          ((Child_Geom.Width, Child_Geom.Height),
                           Direction);
                        Assigned_Main : constant Pixel_Type := Get_Main_Size
                          ((Assigned(I).Width,
                            Assigned(I).Height),
                           Direction);
                     begin
                        if Actual_Main > Assigned_Main then
                           Children_Info(I).Flex_Basis := Actual_Main;
                           Children_Info(I).Min_Main := Actual_Main;
                           Children_Info(I).Content_Main := Actual_Main;
                           Any_Grew := True;
                        end if;
                     end;
                  end loop;

                  if Any_Grew then
                     Compute_Flex_Layout(Context,
                       Children_Info (1 .. Num_Children));
                     declare
                        Rects2 : constant Rectangle_Array :=
                           Flex_To_Rectangles(Context,
                             Children_Info (1 .. Num_Children));
                     begin
                        for I in 1 .. Num_Children loop
                           Set_Geometry
                             (Active_Children (I).all, Rects2 (I));
                           Layout_Child (Active_Children (I).all);
                        end loop;
                     end;
                  end if;
               end;
            end;

            for I in 1 .. Num_Children loop
               Apply_Relative_Offset (Active_Children (I).all, Content);
            end loop;
         end if;

         for I in 1 .. Abs_Index loop
            declare
               CS : Resolved_Style renames
                 Ref (Get_Resolved_Part_Handle
                        (Abs_Children (I).all, Main_Part)).all;
            begin
               Position_Absolute_Child
                 (Abs_Children (I).all, CS, Content);
            end;
         end loop;
      end;
   end Perform_Flex_Layout;

   ---------------------------------------------------------------------------
   --  Grid Layout
   ---------------------------------------------------------------------------

   type Size_Array is array (Positive range <>) of Size_2D;
   package Heap_Sizes is new Adi.Heap_Arrays (Size_2D, Size_Array, (0.0, 0.0));

   --  A grid's children in flow while they are placed.
   type Grid_Children (Count : Natural) is limited record
      Frame     : Grid_Frame (Count);
      Kids_H    : Heap_Children.Holder (1, Count);
      --  Border boxes: the least and the most their content takes, and
      --  what they come to.
      Low_H, High_H, Box_H : Heap_Sizes.Holder (1, Count);
   end record;

   function In_Flow (Child : Widget'Class) return Boolean is
     (Widget_Participates (Child)
      and then Ref (Get_Resolved_Part_Handle (Child, Main_Part)).Position /= Absolute);

   function In_Flow_Count (W : Widget'Class) return Natural is
      Count : Natural := 0;
   begin
      for Child of W.Children loop
         Count := Count + Boolean'Pos (In_Flow (Child.all));
      end loop;
      return Count;
   end In_Flow_Count;

   function In_Px (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type is
     (Length_To_Px (L, Of_Size));

   --  S of Of_Size, None where it leaves the size open; a percentage does
   --  where Of_Size is not known.
   function Set_Px
     (S : Size_Value; Of_Size : Pixel_Type := Unknown_Assigned_Width;
      None : Pixel_Type := Pixel_Type'Last) return Pixel_Type is
     (if S.Kind = Fixed
        and then (Of_Size /= Unknown_Assigned_Width or else not Adi.CSS_Calc.Has_Percent (S.Size))
      then Size_To_Px (S, Pixel_Type'Max (0.0, Of_Size)) else None);

   --  What a box of Style has across or down as it is written, of a cell
   --  of Of_Size, Content its content's: Item_Extent's arguments.
   function Extent_In_Cell
     (Style, Container : Resolved_Style; Axis : Grid_Axis; Of_Size : Pixel_Type;
      Low, High : Size_2D) return Pixel_Type
   is
      Margin : constant Edge_Pixels := Get_Margin_Px (Style);
      Insets : constant Size_2D := Outer_Size ((0.0, 0.0), Style);
   begin
      return
        (case Axis is
            when Column_Axis =>
              Item_Extent
                (Style.Width, Fills (Style, Container, Column_Axis),
                 Declared    => Set_Px (Style.Width, Of_Size),
                 Least       =>
                   Pixel_Type'Max (Insets.Width, Set_Px (Style.Min_Width, Of_Size, None => 0.0)),
                 Most        => Set_Px (Style.Max_Width, Of_Size),
                 Room        => Of_Size - Margin.Left - Margin.Right,
                 Min_Content => Low.Width,
                 Max_Content => High.Width,
                 Insets      => Insets.Width),
            when Row_Axis    =>
              Item_Extent
                (Style.Height, Fills (Style, Container, Row_Axis),
                 Declared    => Set_Px (Style.Height, Of_Size),
                 Least       =>
                   Pixel_Type'Max (Insets.Height, Set_Px (Style.Min_Height, Of_Size, None => 0.0)),
                 Most        => Set_Px (Style.Max_Height, Of_Size),
                 Room        => Of_Size - Margin.Top - Margin.Bottom,
                 Min_Content => Low.Height,
                 Max_Content => High.Height,
                 Insets      => Insets.Height));
   end Extent_In_Cell;

   --  W's children placed, and its columns sized, in a content box of
   --  Width by Height, each negative where it is not known.
   --  Any_Width: Width is room for any number of columns, and no more
   --  are repeated than the children reach.
   procedure Size_Grid_Columns
     (W : Widget'Class; G : in out Grid_Children; Style : Resolved_Style;
      Basis : Size_Basis; Width, Height : Pixel_Type; Any_Width : Boolean := False)
   is
      F      : Grid_Frame renames G.Frame;
      Insets : constant Size_2D := Outer_Size ((0.0, 0.0), Style);

      procedure Put_On_Lines is
         I : Natural := 0;
      begin
         Start_Grid (F, Style);
         for Child of W.Children loop
            if In_Flow (Child.all) then
               I := I + 1;
               G.Kids_H.Data (I) := Child;
               Put_On_Lines (F, I, Part_Style_Again (Child.all, Main_Part).all);
            end if;
         end loop;
      end Put_On_Lines;

      --  The room a size of the grid's own gives its tracks.
      function Own_Px (S : Size_Value; Insets, None : Pixel_Type) return Pixel_Type is
        (if Set_Px (S) = Pixel_Type'Last then None else Set_Px (S) - Insets);
      Repeats : Positive;
   begin
      Repeats := Repeats_Of
        (Style, Column_Axis,
         Size  => Width,
         Least => Own_Px (Style.Min_Width, Insets.Width, 0.0),
         Most  => Own_Px (Style.Max_Width, Insets.Width, Pixel_Type'Last),
         To_Px => In_Px'Access);
      F.Rows.Repeats := Repeats_Of
        (Style, Row_Axis,
         Size  => Height,
         Least => Own_Px (Style.Min_Height, Insets.Height, 0.0),
         Most  => Own_Px (Style.Max_Height, Insets.Height, Pixel_Type'Last),
         To_Px => In_Px'Access);
      if Any_Width then
         Put_On_Lines;
         Repeats := Positive'Min (Repeats, Columns_Reached (F));
      end if;
      F.Cols.Repeats := Repeats;
      Put_On_Lines;
      Place_Items (F, Style);

      for K in 1 .. G.Count loop
         declare
            Child : Widget'Class renames G.Kids_H.Data (K).all;
            Low   : Size_2D renames G.Low_H.Data (K);
            High  : Size_2D renames G.High_H.Data (K);
         begin
            if Basis = Demanded then
               Low := Demanded_Size (Child);
               High := Low;
            else
               Low := Content_Least (Child);
               High := Max (Low, Get_Preferred_Size (Child));
               --  How low the child goes, its own sizes counted.
               Low.Height := Minimum_Over (Child, Low).Height;
            end if;
            declare
               S      : Resolved_Style renames Part_Style_Again (Child, Main_Part).all;
               Margin : constant Edge_Pixels := Get_Margin_Px (S);
               Decl   : constant Pixel_Type := Set_Px (S.Width);
               Own    : constant Boolean := Basis /= Demanded and then Decl /= Pixel_Type'Last;
            begin
               Set_Need
                 (F, Column_Axis, K,
                  Least       =>
                    Pixel_Type'Max
                      (Outer_Size ((0.0, 0.0), S).Width, Set_Px (S.Min_Width, None => 0.0)),
                  Most        => Set_Px (S.Max_Width),
                  Min_Content => (if Own then Decl else Low.Width),
                  Max_Content => (if Own then Decl else High.Width),
                  Margins     => Margin.Left + Margin.Right,
                  Definite    =>
                    Basis = Demanded or else Own or else S.Width.Kind not in Auto | Fixed,
                  Automatic   =>
                    S.Min_Width.Kind = Auto and then not Is_Scroll_Container (S.Overflow_X));
            end;
         end;
      end loop;
      Size_Columns
        (F, Style,
         (if Width >= 0.0 then (Definite, Width)
          elsif Basis = Preferred then (Kind => Max_Content_Constraint, others => <>)
          else (Kind => Min_Content_Constraint, others => <>)),
         In_Px'Access);
   end Size_Grid_Columns;

   --  What the children need of its rows, at the widths their columns
   --  give them; Row_Height where they prefer no height.
   procedure Measure_Grid_Rows
     (W : Widget'Class; G : in out Grid_Children; Style : Resolved_Style;
      Basis : Size_Basis; Width : Pixel_Type; Row_Height : Pixel_Type := 0.0)
   is
      F : Grid_Frame renames G.Frame;
   begin
      Find_Cells
        (F, Style,
         (0.0, 0.0,
          (if Width >= 0.0 then Width else Tracks_Extent (F.Cols.Sizes.all, F.Cols.Gap)), 0.0));
      for K in 1 .. G.Count loop
         declare
            Child : Widget'Class renames G.Kids_H.Data (K).all;
            Box   : Size_2D renames G.Box_H.Data (K);
         begin
            Box.Width := Extent_In_Cell
              (Part_Style_Again (Child, Main_Part).all, Style, Column_Axis,
               F.Cells_H.Data (K).Width, G.Low_H.Data (K), G.High_H.Data (K));
            Box.Height :=
              (if Basis = Preferred then Measure_At_Width (Child, Box.Width).Height
               elsif Basis = Demanded or else Width < 0.0 then G.Low_H.Data (K).Height
               else Effective_Min_Size_At_Width (Child, Box.Width).Height);
            declare
               S      : Resolved_Style renames Part_Style_Again (Child, Main_Part).all;
               Margin : constant Edge_Pixels := Get_Margin_Px (S);
               Decl   : constant Pixel_Type := Set_Px (S.Height);
            begin
               if Basis /= Demanded and then Decl /= Pixel_Type'Last then
                  Box.Height := Decl;
               elsif Box.Height = 0.0 then
                  Box.Height := Row_Height;
               end if;
               Set_Need
                 (F, Row_Axis, K,
                  Least       =>
                    Pixel_Type'Max
                      (Outer_Size ((0.0, 0.0), S).Height, Set_Px (S.Min_Height, None => 0.0)),
                  Most        => Set_Px (S.Max_Height),
                  Min_Content => Box.Height,
                  Max_Content => Box.Height,
                  Margins     => Margin.Top + Margin.Bottom,
                  Definite    => Basis = Demanded or else Decl /= Pixel_Type'Last,
                  Automatic   =>
                    S.Min_Height.Kind /= Fixed
                    --  A widget that scrolls its rows does not squeeze them.
                    and then (Has_Flag (W, Scrollable_Y)
                              or else not Is_Scroll_Container (S.Overflow_Y)));
            end;
         end;
      end loop;
   end Measure_Grid_Rows;

   --  Its rows; Height is that of its content box, or what they come to
   --  where it is negative.
   procedure Size_Grid_Rows
     (G : in out Grid_Children; Style : Resolved_Style; Basis : Size_Basis;
      Height : in out Pixel_Type) is
   begin
      Size_Rows
        (G.Frame, Style,
         (if Height >= 0.0 then (Definite, Height)
          elsif Basis = Preferred then (Kind => Max_Content_Constraint, others => <>)
          else (Kind => Min_Content_Constraint, others => <>)),
         In_Px'Access, Height);
   end Size_Grid_Rows;

   function Grid_Content_Size
     (W : Widget'Class; Basis : Size_Basis; Width : Pixel_Type := Unknown_Assigned_Width)
      return Size_2D
   is
      --  Copied: a stored style does not stand across a dispatching call.
      Style : constant Resolved_Style := Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      Count : constant Natural := In_Flow_Count (W);

      --  What the tracks come to in Width; no rows, no height.
      function Extent
        (Width : Pixel_Type; Any_Width : Boolean := False; Rows : Boolean := True) return Size_2D
      is
         G      : Grid_Children (Count);
         Height : Pixel_Type := -1.0;
      begin
         Size_Grid_Columns (W, G, Style, Basis, Width, Height, Any_Width);
         if Rows then
            Measure_Grid_Rows
              (W, G, Style, Basis, (if Any_Width then Unknown_Assigned_Width else Width));
            Size_Grid_Rows (G, Style, Basis, Height);
         end if;
         return (Tracks_Extent (G.Frame.Cols.Sizes.all, G.Frame.Cols.Gap), Height);
      end Extent;

      Result : Size_2D;
   begin
      if Basis = Preferred then
         return Extent (Width);
      elsif Width < 0.0 and then Grid_Column_Tracks (Style).Repeat.Kind = No_Auto_Repeat then
         return Extent (Unknown_Assigned_Width);
      end if;
      Result := Extent (Unknown_Assigned_Width, Rows => False);
      Result.Height :=
        (if Width >= 0.0 then Extent (Width).Height
         --  A minimum height is one at any width: all the columns wanted.
         else Extent (1.0E6, Any_Width => True).Height);
      return Result;
   end Grid_Content_Size;

   procedure Perform_Grid_Layout
     (W : in out Widget'Class; Columns : out Natural; Row_Height : Pixel_Type := 0.0)
   is
      --  Copied: a stored style does not stand across a dispatching call.
      Style   : constant Resolved_Style := Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      Content : Rectangle := Content_Box (W.Geometry, Style);
      G       : Grid_Children (In_Flow_Count (W));
      Height  : Pixel_Type := Content.Height;
   begin
      Size_Grid_Columns (W, G, Style, Preferred, Content.Width, Content.Height);
      Measure_Grid_Rows (W, G, Style, Preferred, Content.Width, Row_Height);
      Size_Grid_Rows (G, Style, Preferred, Height);
      --  A height left to the content is no less than it, but for
      --  max-height.
      if Style.Height.Kind /= Fixed
        and then not Is_Scroll_Enabled_Y (W)
        and then not Is_Scroll_Container (Style.Overflow_Y)
        and then Tracks_Extent (G.Frame.Rows.Sizes.all, G.Frame.Rows.Gap) > Content.Height
      then
         Height := -1.0;
         Size_Grid_Rows (G, Style, Preferred, Height);
         Height := Pixel_Type'Max
           (Content.Height,
            (if Set_Px (Style.Max_Height) = Pixel_Type'Last then Height
             else Pixel_Type'Min
                    (Height,
                     Set_Px (Style.Max_Height) - Outer_Size ((0.0, 0.0), Style).Height)));
         Size_Grid_Rows (G, Style, Preferred, Height);
         W.Geometry.Height :=
           Pixel_Type'Max (W.Geometry.Height, Outer_Size ((0.0, Height), Style).Height);
         Content.Height := Height;
      end if;
      Find_Cells (G.Frame, Style, Content);
      Columns := G.Frame.Cols.Sizes'Length;
      for K in 1 .. G.Count loop
         declare
            Child : Widget'Class renames G.Kids_H.Data (K).all;
            Cell  : Rectangle renames G.Frame.Cells_H.Data (K);
            Box   : Size_2D renames G.Box_H.Data (K);
            S     : Resolved_Style renames Ref (Get_Resolved_Part_Handle (Child, Main_Part)).all;
         begin
            Box.Height := Extent_In_Cell (S, Style, Row_Axis, Cell.Height, Box, Box);
            Set_Geometry (Child, In_Cell (Cell, Box, Get_Margin_Px (S), S, Style));
            Layout_Child (Child);
            Apply_Relative_Offset (Child, Content);
         end;
      end loop;

      for Child of W.Children loop
         if Widget_Participates (Child.all) and then not In_Flow (Child.all) then
            Position_Absolute_Child
              (Child.all, Ref (Get_Resolved_Part_Handle (Child.all, Main_Part)).all, Content);
         end if;
      end loop;
   end Perform_Grid_Layout;

   ---------------------------------------------------------------------------
   --  Perform_Item_Flex_Layout - Flex layout for items within a widget
   ---------------------------------------------------------------------------

   procedure Perform_Item_Flex_Layout
      (Container_Geom  : Rectangle;
       Container_Style : Resolved_Style;
       Items           : in out Layout_Item_List.Vector)
   is
      Num_Items : constant Natural := Natural (Items.Length);
   begin
      if Num_Items = 0 then
         return;
      end if;

      declare
         Context       : Flex_Layout_Context;
         Children_Info_H : Heap_Flex_Infos.Holder (1, Num_Items);
         Rectangles_H    : Heap_Rectangles.Holder (1, Num_Items);
         Children_Info   : Flex_Child_Info_Array renames Children_Info_H.Data.all;
         Rectangles      : Rectangle_Array renames Rectangles_H.Data.all;
         Index         : Positive := 1;
      begin
         Context := Make_Flex_Context (Container_Style, Container_Geom);

         for Item of Items loop
            declare
               Info : Flex_Child_Info;
            begin
               --  Flex properties
               Info.Flex_Grow   := Item.Flex.Grow;
               Info.Flex_Shrink := Item.Flex.Shrink;
               Info.Flex_Basis  := Pixel_Type (Item.Flex.Basis);

               Info.Align_Self := Item.Flex.Align_Self;
               Info.Inline_Direction := Container_Style.Direction;

               --  Size constraints (convert to main/cross axis)
               if Is_Row_Direction (Container_Style.Flex_Direction) then
                  Info.Min_Main    := Pixel_Type (Item.Min_Width);
                  Info.Max_Main    := Pixel_Type (Item.Max_Width);
                  Info.Min_Cross   := Pixel_Type (Item.Min_Height);
                  Info.Max_Cross   := Pixel_Type (Item.Max_Height);
                  Info.Content_Main  := Pixel_Type (Item.Content_Width);
                  Info.Content_Cross := Pixel_Type (Item.Content_Height);
               else
                  Info.Min_Main    := Pixel_Type (Item.Min_Height);
                  Info.Max_Main    := Pixel_Type (Item.Max_Height);
                  Info.Min_Cross   := Pixel_Type (Item.Min_Width);
                  Info.Max_Cross   := Pixel_Type (Item.Max_Width);
                  Info.Content_Main  := Pixel_Type (Item.Content_Height);
                  Info.Content_Cross := Pixel_Type (Item.Content_Width);
               end if;

               --  Keep overflow-visible content floor for non-shrinkable
               --  items. A shrinkable item contracts down to its own min:
               --  wrapping text to its widest word, not its one-line width.
               if not Is_Scroll_Container
                   (Main_Axis_Overflow (Container_Style, Container_Style.Flex_Direction))
                 and then Info.Flex_Shrink = 0.0
               then
                  Info.Min_Main := Pixel_Type'Max (Info.Min_Main, Info.Content_Main);
               end if;

               Info.Margin := Zero_Edges;

               Children_Info (Index) := Info;
               Index := Index + 1;
            end;
         end loop;

         Compute_Flex_Layout (Context, Children_Info);

         Rectangles := Flex_To_Rectangles (Context, Children_Info);

         Index := 1;
         for Item of Items loop
            Item.Geometry := Rectangles (Index);

            pragma Assert (Item.Geometry.Width >= 0.0,
               "Item width must be non-negative");
            pragma Assert (Item.Geometry.Height >= 0.0,
               "Item height must be non-negative");

            Index := Index + 1;
         end loop;
      end;
   end Perform_Item_Flex_Layout;

    --  Descends whether a widget is dirty or not, which is what
    --  separates this from Mark_Render_Dirty: the point is to reach the
    --  ones nothing has touched.
    procedure Mark_Subtree_Dirty (W : in out Widget'Class) is
    begin
       W.Dirty := True;
       for Child of W.Children loop
          Mark_Subtree_Dirty (Child.all);
       end loop;
    end Mark_Subtree_Dirty;

    --  Cut when a walk below W, or W's own, stopped at
    --  Max_Update_Restarts: W and every widget above it are then left
    --  dirty, so the next frame walks down to what is left.
    procedure Update_Walk (W : in out Widget'Class; Cut : out Boolean) is
    begin
       Cut := False;
       if Is_Dirty (W) then
          --  Layout must have run before this.
          Build_Items (W);
          Build_Label_Overlay (W);
          Apply_Styles_To_Items (W);
       end if;

       --  A child's update may reach an application callback that
       --  removes it or another child, or destroys it: each child is
       --  pinned while it updates, and the walk goes by cursor, starting
       --  again whenever a node left the children (Children_Gen); the
       --  children updated are clean by then. Past Max_Update_Restarts
       --  the rest get another frame. Children that keep removing one
       --  another (an application's livelock) hold back those after them
       --  for as long as they do, and keep the frame loop busy.
       declare
          C         : Widget_List.Cursor := W.Children.First;
          Gen       : Children_Generation;
          Restarts  : Natural := 0;
          Child_Cut : Boolean;
       begin
          while Widget_List.Has_Element (C) loop
             declare
                Child : constant Widget_Access := Widget_List.Element (C);
             begin
                if Is_Dirty (Child.all) then
                   Gen := W.Children_Gen;
                   declare
                      Pin : Widget_Pin (Child);
                      pragma Unreferenced (Pin);
                   begin
                      Update_Walk (Child.all, Child_Cut);
                   end;
                   Cut := Cut or else Child_Cut;
                   if W.Children_Gen = Gen then
                      C := Widget_List.Next (C);
                   elsif Restarts = Max_Update_Restarts then
                      Cut := True;
                      exit;
                   else
                      Restarts := Restarts + 1;
                      C := W.Children.First;
                   end if;
                else
                   C := Widget_List.Next (C);
                end if;
             end;
          end loop;
       end;

       if Cut then
          W.Dirty := True;
       elsif Is_Dirty (W) then
          Mark_Clean (W);
       end if;
    end Update_Walk;

    procedure Update_Subtree (W : in out Widget'Class) is
       Cut : Boolean;
    begin
       Update_Walk (W, Cut);
    end Update_Subtree;

    --  The one point at which the resolved-style store clears, and the
    --  one at which a tree is told that it has.
    --
    --  An item holds its style by handle and Apply_Styles_To_Items is
    --  the only thing that puts a live one back, which the walk below
    --  reaches through Is_Dirty alone. Rendering reads the same handles
    --  with nothing behind them, so a widget that has gone clean would
    --  draw the default style for as long as nothing dirtied it again.
    --  The store is a process-wide thing and a clear reaches every
    --  holder at once, so the answer is here rather than at each of
    --  them: one comparison per tree per frame, and the walk that
    --  follows resolves everything again.
    --
    --  Collect comes first and is the only clear, so every handle minted
    --  since the last call keeps naming its value for the whole of the
    --  work between them -- the layout pass and the draw included.
    procedure Update (W : in out Widget'Class) is
    begin
       Adi.Resolved_Styles.Collect;

       if W.Target_Store_Gen /= Adi.Resolved_Styles.Generation then
          Mark_Subtree_Dirty (W);
       end if;

       Update_Subtree (W);
    end Update;

--  Cut as for Update_Walk: a walk below W stopped at
--  Max_Update_Restarts leaves W and those above it dirty.
procedure Rebuild_Walk (W : in out Widget'Class; Cut : out Boolean) is
begin
   Cut := False;
   Build_Items (W);
   Build_Label_Overlay (W);
   Apply_Styles_To_Items (W);

   --  As Update_Walk walks: pinned, by cursor, again from the first
   --  when a node left the children, at most Max_Update_Restarts times;
   --  a child rebuilt before a restart is rebuilt again.
   declare
      C         : Widget_List.Cursor := W.Children.First;
      Gen       : Children_Generation;
      Restarts  : Natural := 0;
      Child_Cut : Boolean;
   begin
      while Widget_List.Has_Element (C) loop
         Gen := W.Children_Gen;
         declare
            Pin : Widget_Pin (Widget_List.Element (C));
            pragma Unreferenced (Pin);
         begin
            Rebuild_Walk (Widget_List.Element (C).all, Child_Cut);
         end;
         Cut := Cut or else Child_Cut;
         if W.Children_Gen = Gen then
            C := Widget_List.Next (C);
         elsif Restarts = Max_Update_Restarts then
            Cut := True;
            exit;
         else
            Restarts := Restarts + 1;
            C := W.Children.First;
         end if;
      end loop;
   end;
   if Cut then
      W.Dirty := True;
   else
      Mark_Clean (W);
   end if;
end Rebuild_Walk;

procedure Rebuild_All_Items (W : in out Widget'Class) is
   Cut : Boolean;
begin
   Rebuild_Walk (W, Cut);
end Rebuild_All_Items;

procedure Rebuild_All_Items_W is new Wrap_CW_Proc (Rebuild_All_Items);
procedure Rebuild_All_Items (H : Widget_Handle)
  renames Rebuild_All_Items_W;


---------------------------------------------------------------------------
--  Layout_Child: lay out a single child and stamp the current epoch
--  so that Layout_Tree will not re-lay-out it.  Containers (flex, grid,
--  list_box, stack) should call this instead of bare Layout(Child.all).
---------------------------------------------------------------------------

procedure Layout_Child (Child : in out Widget'Class) is
   G    : constant Rectangle := Child.Geometry;
   Size : constant Size_2D := Max ((G.Width, G.Height), Least_Size (Child));
   --  The start edge stays: the right one in a right-to-left parent.
   X    : constant Pixel_Type :=
     (if Size.Width > G.Width and then Inherited_Direction (Child) = Dir_RTL
      then G.X + G.Width - Size.Width else G.X);
begin
   Set_Geometry (Child, (X, G.Y, Size.Width, Size.Height));
   Inc_Sat (Perf_Layout_Calls);
   Layout (Child);
   Child.Last_Layout_Epoch := Current_Layout_Epoch;
end Layout_Child;

---------------------------------------------------------------------------
--  Bump_Layout_Epoch: safely increment the global layout epoch counter.
--  Wraps to 1 (not 0) because 0 is the default value of
--  Last_Layout_Epoch in new widgets — wrapping to 0 would cause a
--  false cache hit for any widget that was never laid out.
---------------------------------------------------------------------------

procedure Bump_Layout_Epoch is
begin
   if Current_Layout_Epoch = Natural'Last then
      Current_Layout_Epoch := 1;
   else
      Current_Layout_Epoch := Current_Layout_Epoch + 1;
   end if;
end Bump_Layout_Epoch;

---------------------------------------------------------------------------
--  Layout_Tree_Impl: recursive layout with epoch-based duplicate
--  elimination.  Containers that call Layout_Child during their own
--  Layout stamp their children with the current epoch so that this
--  recursion skips the redundant call.
---------------------------------------------------------------------------

procedure Layout_Tree_Impl (W : in out Widget'Class) is
begin
   if not Widget_Participates (W) then
      W.Layout_Dirty := False;
      return;
   end if;

   if W.Last_Layout_Epoch = Current_Layout_Epoch then
      Inc_Sat (Perf_Layout_Skips);
   else
      Inc_Sat (Perf_Layout_Calls);
      Layout (W);
      W.Last_Layout_Epoch := Current_Layout_Epoch;
   end if;

   Update_Shared_Scroll_Layout (W);

   for Child of W.Children loop
      Layout_Tree_Impl (Child.all);
   end loop;
   W.Layout_Dirty := False;
end Layout_Tree_Impl;

---------------------------------------------------------------------------
--  Layout_Tree: public entry point.  Bumps the epoch once so that this
--  pass gets a fresh epoch distinct from any previous pass, then
--  delegates to Layout_Tree_Impl for recursive descent.  Every external
--  call (root, overlay, dialog subtree) gets its own epoch.
---------------------------------------------------------------------------

procedure Layout_Tree (W : in out Widget'Class) is
   Mark : Walk_Mark (W'Access, True);
   pragma Unreferenced (Mark);
begin
   Bump_Layout_Epoch;
   Layout_Tree_Impl (W);
end Layout_Tree;

procedure Layout_Tree_W is new Wrap_CW_Proc (Layout_Tree);
procedure Layout_Tree (H : Widget_Handle) renames Layout_Tree_W;

---------------------------------------------------------------------------
--  Performance counter accessors
---------------------------------------------------------------------------

procedure Reset_Perf_Counters is
begin
   Perf_Style_Resolves  := 0;
   Perf_Style_Hits      := 0;
   Perf_Style_Memo_Hits := 0;
   Perf_Style_Computes  := 0;
   Perf_Layout_Calls    := 0;
   Perf_Layout_Skips    := 0;
   Perf_Pref_Calls      := 0;
   Perf_Pref_Hits       := 0;
   Perf_Tick_Visits     := 0;
   Perf_Sel_Memo_Hits   := 0;
   Perf_Sel_Memo_Misses := 0;
end Reset_Perf_Counters;

function Get_Perf_Style_Resolves return Natural is (Perf_Style_Resolves);
function Get_Perf_Style_Hits return Natural is (Perf_Style_Hits);
function Get_Perf_Style_Memo_Hits return Natural is (Perf_Style_Memo_Hits);
function Get_Perf_Style_Computes return Natural is (Perf_Style_Computes);
function Get_Perf_Layout_Calls return Natural is (Perf_Layout_Calls);
function Get_Perf_Layout_Skips return Natural is (Perf_Layout_Skips);
function Get_Perf_Pref_Calls return Natural is (Perf_Pref_Calls);
function Get_Perf_Pref_Hits return Natural is (Perf_Pref_Hits);
function Get_Perf_Tick_Visits return Natural is (Perf_Tick_Visits);

procedure Note_Selector_Memo_Hit is
begin
   Inc_Sat (Perf_Sel_Memo_Hits);
end Note_Selector_Memo_Hit;

procedure Note_Selector_Memo_Miss is
begin
   Inc_Sat (Perf_Sel_Memo_Misses);
end Note_Selector_Memo_Miss;

function Get_Perf_Selector_Memo_Hits return Natural is (Perf_Sel_Memo_Hits);
function Get_Perf_Selector_Memo_Misses return Natural is
  (Perf_Sel_Memo_Misses);

---------------------------------------------------------------------------
--  Tick_Animations
---------------------------------------------------------------------------

procedure Tick_Animations (W : in out Widget'Class; DT : Duration) is
   Any_Active : Boolean := False;
   Had_Active : Boolean := False;
   DT_Float   : constant Float := Float (DT);
begin
   Inc_Sat (Perf_Tick_Visits);
   if not W.Ticks_Wanted then
      return;
   end if;

   --  Lowered here and raised only from here on, so a Request_Tick that
   --  On_Tick, an observer under it or a child makes stands.
   W.Ticks_Wanted := W.Always_Ticks;

   On_Tick (W, DT);

   for P in Part_Kind loop
      if W.Transitions (P).Active then
         Had_Active := True;
         declare
            Interpolated : Resolved_Handle;
         begin
            Advance (W.Transitions (P), DT_Float, Interpolated);

            for I in 1 .. Natural (W.Items.Length) loop
               declare
                  It : Item renames W.Items.Reference (I).Element.all;
               begin
                  if It.Part = P and then not It.Has_Style_Override then
                     It.Computed_Style := Interpolated;
                  end if;
               end;
            end loop;

            if W.Transitions (P).Active then
               Any_Active := True;
            end if;
         end;
      end if;
   end loop;

   W.Has_Any_Animation := Any_Active;
   if Any_Active or else Had_Active then
      --  If any transition animates layout-affecting properties, trigger
      --  relayout; otherwise a render-only dirty is sufficient.
      declare
         Needs_Layout : Boolean := False;
      begin
         for P in Part_Kind loop
            if W.Transitions (P).Active then
               declare
                  Props : Property_Set renames
                    Ref (W.Transitions (P).Target).Transition.Properties;
               begin
                  if Props (Prop_Padding) or else Props (Prop_Margin)
                    or else Props (Prop_Border_Width)
                    or else Props (Prop_Font_Size)
                  then
                     Needs_Layout := True;
                     exit;
                  end if;
               end;
            end if;
         end loop;
         if Needs_Layout then
            Mark_Dirty (W);
         else
            Mark_Render_Dirty (W);
         end if;
      end;
   end if;

   if Any_Active or else Has_Scroll_Work (W) then
      W.Ticks_Wanted := True;
   end if;

   --  Pinned and by cursor, as Update_Subtree walks: when a tick removed
   --  a node from the children, the rest tick in the next frame.
   declare
      C   : Widget_List.Cursor := W.Children.First;
      Gen : Children_Generation;
   begin
      while Widget_List.Has_Element (C) loop
         Gen := W.Children_Gen;
         declare
            Child : constant Widget_Access := Widget_List.Element (C);
            Pin   : Widget_Pin (Child);
            pragma Unreferenced (Pin);
         begin
            Tick_Animations (Child.all, DT);
            if Child.Ticks_Wanted then
               W.Ticks_Wanted := True;
            end if;
         end;
         if W.Children_Gen /= Gen then
            W.Ticks_Wanted := True;
            exit;
         end if;
         C := Widget_List.Next (C);
      end loop;
   end;

exception
   when others =>
      --  A tick that failed part-way answered nothing about what the
      --  widget wants next, and every frame it unwinds through skips
      --  its own answer too. Left down, one fault takes the subtree
      --  off the tick for the rest of the run, silently.
      W.Ticks_Wanted := True;
      raise;
end Tick_Animations;

end Adi.Widget;
