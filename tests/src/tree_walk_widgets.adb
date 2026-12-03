pragma Ada_2022;

package body Tree_Walk_Widgets is

   overriding procedure Build_Items (W : in out Hooked) is
   begin
      W.Builds := W.Builds + 1;
      Adi.Widget.Box.Build_Items (Adi.Widget.Box.Box_Widget (W));
      if W.On_Build /= null then
         W.On_Build (Get_Handle (W));
      end if;
   end Build_Items;

   overriding procedure On_Destroy (W : in out Hooked) is
   begin
      if W.On_Destroy_Do /= null then
         W.On_Destroy_Do (Get_Handle (W));
      end if;
   end On_Destroy;

   overriding procedure On_Tick (W : in out Hooked; DT : Duration) is
   begin
      Adi.Widget.Box.On_Tick (Adi.Widget.Box.Box_Widget (W), DT);
      if W.On_Tick_Do /= null then
         W.On_Tick_Do (Get_Handle (W));
      end if;
   end On_Tick;

   overriding function Get_Min_Size (W : Hooked) return Size_2D is
   begin
      if W.On_Measure /= null then
         W.On_Measure (Get_Handle (W));
      end if;
      return Adi.Widget.Box.Get_Min_Size (Adi.Widget.Box.Box_Widget (W));
   end Get_Min_Size;

   overriding procedure Layout (W : in out Hooked) is
   begin
      Adi.Widget.Box.Layout (Adi.Widget.Box.Box_Widget (W));
      if W.On_Layout /= null then
         W.On_Layout (Get_Handle (W));
      end if;
   end Layout;

   overriding procedure Render_Content
     (W : in out Hooked; Ctx : in out Render_Context; Area : Rectangle) is
   begin
      Adi.Widget.Box.Render_Content (Adi.Widget.Box.Box_Widget (W), Ctx, Area);
      if W.On_Draw /= null then
         W.On_Draw (Get_Handle (W));
      end if;
   end Render_Content;

end Tree_Walk_Widgets;
