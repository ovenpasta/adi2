--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Window;

--  Framework-internal: how the layers above Adi.Widget learn that a
--  widget is being destroyed, without Adi.Widget naming them.  Adi.Window
--  drops its references to it; Adi.CSS_Source and Adi.CSS_Parser prune
--  its bindings.  Applications have no reason to name this package; it is
--  visible only because Ada gives no narrower way to let one library unit
--  reach another.
--
--  Adi.Widget's spec cannot mention Adi.Window, since Adi.Window withs
--  Adi.Widget.  A child of Adi.Widget can name both, and reaches the
--  slot in its parent's private part.
--
--  For the widget Destroy was called on, the notice runs while the
--  handle still resolves and the widget is still in its host window's
--  tree, because that membership is how the host is found.  It returns
--  before the widget is detached from its parent and before the subtree
--  is destroyed, so it must not retain anything it is passed.
--
--  Every widget under that one is notified too, as the subtree is walked
--  and after it has been detached -- so a descendant's notice can no
--  longer reach the window through the tree, and a subscriber that needs
--  the window must do its work from the first call.
package Adi.Widget.Window_Bridge is

   type Destroy_Notice is access procedure (H : Widget_Handle);

   --  Installed at elaboration, once per subscriber. Installing the
   --  same notice again does nothing.
   procedure Install_Destroy_Notice (Notice : not null Destroy_Notice);

   --  Whether the window holding H is laying out, measuring or drawing
   --  any of its trees: Destroy, Add_Child and Remove_Child of a widget
   --  in it then raise Tree_Busy.
   type Busy_Query is access function (H : Widget_Handle) return Boolean;

   --  Whether the widget, or one above it, is being destroyed: it may
   --  not become a window's root or overlay (Tree_Busy).
   function Is_Destroying (H : Widget_Handle) return Boolean;
   procedure Install_Busy_Query (Query : not null Busy_Query);

   --  How a list opened as a popup shows the row the keys reached: the
   --  hover of the window holding H moves to it.
   type Hover_Mover is access procedure (H : Widget_Handle);
   procedure Install_Hover_Mover (Move : not null Hover_Mover);

   --  Called when W, or the scale its pixels are read at, has changed.
   type Viewport_Notice is access procedure (W : Adi.Window.Window_Handle);
   procedure Install_Viewport_Notice (Notice : not null Viewport_Notice);
   procedure Viewport_Changed (W : Adi.Window.Window_Handle);

   --  Whether H is a window's root or one of its overlays, as the window
   --  marks it when it takes or drops one: then Add_Child of it raises
   --  Program_Error, and making it another root or overlay too.
   function Is_Window_Top (H : Widget_Handle) return Boolean;
   procedure Set_Window_Top (H : Widget_Handle; Top : Boolean);

   --  Tab among what H, focused, holds that is no widget
   --  (Adi.Widget.Tab_Within).
   function Tab_Within
     (H : Widget_Handle; Backward, Entering : Boolean) return Boolean;

end Adi.Widget.Window_Bridge;
