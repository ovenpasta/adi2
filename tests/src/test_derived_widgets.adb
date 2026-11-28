pragma Ada_2022;

package body Test_Derived_Widgets is

   overriding procedure On_Created (W : in out Created_Probe) is
   begin
      W.Created_Calls     := W.Created_Calls + 1;
      W.Focusable_At_Hook := Has_Flag (Get_Handle (W), Focusable);
      W.Menu_At_Hook      := Has_Context_Menu (W);
   end On_Created;

   overriding procedure On_Created (W : in out Raising_Combo) is
      pragma Unreferenced (W);
   begin
      raise Program_Error with "On_Created raises";
   end On_Created;

   overriding procedure On_Created (W : in out Raising_Dialog) is
      pragma Unreferenced (W);
   begin
      raise Program_Error with "On_Created raises";
   end On_Created;

   overriding procedure On_Created (W : in out Self_Destroying) is
      H : Widget_Handle := Get_Handle (W);
   begin
      Destroy (H);
      W.Written := True;   --  the pin keeps W allocated
   end On_Created;

end Test_Derived_Widgets;
