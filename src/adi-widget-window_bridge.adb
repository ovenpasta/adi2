--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Widget.Window_Bridge is

   procedure Install_Destroy_Notice (Notice : not null Destroy_Notice) is
      P : constant Adi.Widget.Destroy_Notice_Proc :=
        Adi.Widget.Destroy_Notice_Proc (Notice);
   begin
      --  Installing the same notice twice would call it twice per
      --  widget, which a subscriber counting what it prunes would feel.
      for Installed of Adi.Widget.Destroy_Notices loop
         if Installed = P then
            return;
         end if;
      end loop;

      Adi.Widget.Destroy_Notices.Append (P);
   end Install_Destroy_Notice;

   function Is_Destroying (H : Widget_Handle) return Boolean is
      Obj : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Obj /= null and then In_Destroyed_Tree (Obj.all);
   end Is_Destroying;

   procedure Install_Busy_Query (Query : not null Busy_Query) is
   begin
      Adi.Widget.Window_Busy := Adi.Widget.Busy_Query_Func (Query);
   end Install_Busy_Query;

   procedure Install_Hover_Mover (Move : not null Hover_Mover) is
   begin
      Adi.Widget.Hover_In_Window := Adi.Widget.Hover_Proc (Move);
   end Install_Hover_Mover;

   On_Viewport : Viewport_Notice := null;

   procedure Install_Viewport_Notice (Notice : not null Viewport_Notice) is
   begin
      On_Viewport := Notice;
   end Install_Viewport_Notice;

   procedure Viewport_Changed (W : Adi.Window.Window_Handle) is
   begin
      if On_Viewport /= null then
         On_Viewport (W);
      end if;
   end Viewport_Changed;

   function Is_Window_Top (H : Widget_Handle) return Boolean is
      Obj : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Obj /= null and then Obj.Window_Top;
   end Is_Window_Top;

   procedure Set_Window_Top (H : Widget_Handle; Top : Boolean) is
      Obj : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Obj /= null then
         Obj.Window_Top := Top;
      end if;
   end Set_Window_Top;

   function Tab_Within
     (H : Widget_Handle; Backward, Entering : Boolean) return Boolean
   is
      Obj : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Obj /= null and then Tab_Within (Obj.all, Backward, Entering);
   end Tab_Within;

end Adi.Widget.Window_Bridge;
