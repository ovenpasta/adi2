pragma Ada_2022;

with Adi.Widget; use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Button;
with Adi.Widget.Button.Switch;
with Adi.Widget.Combo_Box;
with Adi.Widget.Dialog;
with Adi.Widget.Extension;
with Adi.Widget.Html_View;
with Adi.Widget.Image;
with Adi.Widget.Label;
with Adi.Widget.List_Box;
with Adi.Widget.Slider;
with Adi.Widget.Text_Editor;
with Adi.Widget.Text_Input;
with Adi.Widget.Value_Input;

--  Types an application derives from the library's widgets and makes
--  through Adi.Widget.Extension, for widget_extension_test to compare
--  with what each library Create_Handle makes.  Library level, as the
--  widget store requires.
package Test_Derived_Widgets is

   package Label_Lists is new Adi.Widget.List_Box
     (Adi.Widget.Label.Label_Widget);
   package Float_Sliders is new Adi.Widget.Slider (Float);
   package Float_Inputs is new Adi.Widget.Value_Input (Float);

   type Derived_Box is new Adi.Widget.Box.Box_Widget with null record;
   type Derived_Label is new Adi.Widget.Label.Label_Widget with null record;
   type Derived_Image is new Adi.Widget.Image.Image_Widget with null record;
   type Derived_Button is
     new Adi.Widget.Button.Button_Widget with null record;
   type Derived_Switch is
     new Adi.Widget.Button.Switch.Switch_Widget with null record;
   type Derived_Text_Input is
     new Adi.Widget.Text_Input.Text_Input_Widget with null record;
   type Derived_Text_Editor is
     new Adi.Widget.Text_Editor.Text_Editor_Widget with null record;
   type Derived_List_Box is
     new Label_Lists.List_Box_Widget with null record;
   type Derived_Combo_Box is
     new Adi.Widget.Combo_Box.Combo_Box_Widget with null record;
   type Derived_Slider is
     new Float_Sliders.Slider_Widget with null record;
   type Derived_Value_Input is
     new Float_Inputs.Value_Input_Widget with null record;
   type Derived_Html_View is
     new Adi.Widget.Html_View.Html_View with null record;
   type Derived_Dialog is
     new Adi.Widget.Dialog.Dialog_Widget with null record;

   package Boxes        is new Adi.Widget.Extension (Derived_Box);
   package Labels       is new Adi.Widget.Extension (Derived_Label);
   package Images       is new Adi.Widget.Extension (Derived_Image);
   package Buttons      is new Adi.Widget.Extension (Derived_Button);
   package Switches     is new Adi.Widget.Extension (Derived_Switch);
   package Text_Inputs  is new Adi.Widget.Extension (Derived_Text_Input);
   package Text_Editors is new Adi.Widget.Extension (Derived_Text_Editor);
   package List_Boxes   is new Adi.Widget.Extension (Derived_List_Box);
   package Combo_Boxes  is new Adi.Widget.Extension (Derived_Combo_Box);
   package Sliders      is new Adi.Widget.Extension (Derived_Slider);
   package Value_Inputs is new Adi.Widget.Extension (Derived_Value_Input);
   package Html_Views   is new Adi.Widget.Extension (Derived_Html_View);
   package Dialogs      is new Adi.Widget.Extension (Derived_Dialog);

   --  Records, from On_Created, what the library's construction had
   --  already set up by then.
   type Created_Probe is
     new Adi.Widget.Text_Input.Text_Input_Widget with record
      Created_Calls      : Natural := 0;
      Focusable_At_Hook  : Boolean := False;
      Menu_At_Hook       : Boolean := False;
   end record;

   overriding procedure On_Created (W : in out Created_Probe);

   package Created_Probes is new Adi.Widget.Extension (Created_Probe);

   --  A combo box, which owns a popup and a dismiss layer, whose
   --  On_Created raises.
   type Raising_Combo is
     new Adi.Widget.Combo_Box.Combo_Box_Widget with null record;
   overriding procedure On_Created (W : in out Raising_Combo);
   package Raising_Combos is new Adi.Widget.Extension (Raising_Combo);

   --  A dialog, which owns a content panel, labels and a button row,
   --  whose On_Created raises.
   type Raising_Dialog is
     new Adi.Widget.Dialog.Dialog_Widget with null record;
   overriding procedure On_Created (W : in out Raising_Dialog);
   package Raising_Dialogs is new Adi.Widget.Extension (Raising_Dialog);

   --  Destroys its own widget from On_Created, then writes to it.
   type Self_Destroying is new Adi.Widget.Box.Box_Widget with record
      Written : Boolean := False;
   end record;
   overriding procedure On_Created (W : in out Self_Destroying);
   package Self_Destroyings is new Adi.Widget.Extension (Self_Destroying);

end Test_Derived_Widgets;
