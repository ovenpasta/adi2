pragma Ada_2022;

with Adi.Core;   use Adi.Core;
with Adi.Render; use Adi.Render;
with Adi.Widget; use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Extension;

--  A box that runs an action when it is built, ticked, measured, laid
--  out, drawn or destroyed, for tree_walk_test.
package Tree_Walk_Widgets is

   type Action is access procedure (Self : Widget_Handle);

   type Hooked is new Adi.Widget.Box.Box_Widget with record
      On_Build, On_Tick_Do, On_Measure, On_Draw, On_Layout : Action := null;
      On_Destroy_Do : Action := null;
      Builds : Natural := 0;
   end record;

   overriding procedure Build_Items (W : in out Hooked);
   overriding procedure On_Destroy (W : in out Hooked);
   overriding procedure On_Tick (W : in out Hooked; DT : Duration);
   overriding function Get_Min_Size (W : Hooked) return Size_2D;
   overriding procedure Layout (W : in out Hooked);
   overriding procedure Render_Content
     (W : in out Hooked; Ctx : in out Render_Context; Area : Rectangle);

   package Hooks is new Adi.Widget.Extension (Hooked);

end Tree_Walk_Widgets;
