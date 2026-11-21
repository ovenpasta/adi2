--  Auto-generated from CSS
--  Do not edit manually

pragma Ada_2022;

with Adi.CSS_Parser;
with Adi.CSS_Source;
with Adi.CSS_Styles;   use Adi.CSS_Styles;
with Adi.Widget;       use Adi.Widget;
with Adi.Widget_Styles; use Adi.Widget_Styles;

--  The constants below intern as this package elaborates, so the
--  stores behind Intern_Rules and Build are wanted first.
pragma Elaborate_All (Adi.Widget_Styles);

package SVG_Paint_Styles is

   function Has_Root_Font_Size return Boolean is (False);
   function Root_Font_Size return Length_Value is (Default_Font_Size);

   function Has_Root_Styles return Boolean is (False);
   Root_Part_Styles : constant Part_Style_Array := Empty_Part_Styles;

   function Root_Metadata return Adi.CSS_Parser.Stylesheet_Metadata is
     (
      Has_Root_Style => Has_Root_Styles,
      Root_Styles => Root_Part_Styles,
      Has_Root_Font_Size => Has_Root_Font_Size,
      Root_Font_Size => Root_Font_Size);
   --  Style for class 'paint-colors'
   Paint_Colors_Class_Widget : constant Widget_Style :=
     Style_Of
        .Fill (Paint (RGB (10, 20, 30)))
        .Stroke (Paint (C (Current_Color)))
        .Stroke_Width (Px (2.5))
        .Fill_Opacity (0.5)
        .Stroke_Opacity (1.0)
        .Fill_Rule (Fill_Evenodd)
        .Stroke_Linecap (Cap_Round)
        .Stroke_Linejoin (Join_Bevel)
        .Stroke_Dasharray (Dashes ([Px (4.0), Px (2.0), Px (1.0)]))
        .Stroke_Dashoffset (Px (-3.0))
        .Stroke_Miterlimit (8.0)
     .Build;

   --  Part styles bundle for class 'paint-colors'
   Paint_Colors_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Paint_Colors_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'paint-urls'
   Paint_Urls_Class_Widget : constant Widget_Style :=
     Style_Of
        .Fill (Paint_URL ("#grad", Fallback_Color, C (Red)))
        .Stroke (Paint_URL ("#pattern", Fallback_None))
        .Stroke_Width (Pct (10.0))
        .Stroke_Dasharray (No_Dashes)
     .Build;

   --  Part styles bundle for class 'paint-urls'
   Paint_Urls_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Paint_Urls_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'paint-context'
   Paint_Context_Class_Widget : constant Widget_Style :=
     Style_Of
        .Fill (Context_Stroke_Paint)
        .Stroke (Context_Fill_Paint)
        .Stroke_Width (Em (1.0))
        .Stroke_Dasharray (Dashes ([Pct (10.0), Px (2.0)]))
     .Build;

   --  Part styles bundle for class 'paint-context'
   Paint_Context_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Paint_Context_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'paint-initial'
   Paint_Initial_Class_Widget : constant Widget_Style :=
     Style_Of
        .Fill (No_Paint)
        .Stroke (Paint_URL ("#bare"))
        .Clear (Prop_Fill_Opacity)
        .Clear (Prop_Stroke_Miterlimit)
     .Build;

   --  Part styles bundle for class 'paint-initial'
   Paint_Initial_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Paint_Initial_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Register every selector this stylesheet defines, in
   --  source order. A consumer that knows only the package
   --  name can install the whole sheet without reparsing the
   --  CSS or guessing which constants exist.
   procedure Register_Selectors
     (S : in out Adi.CSS_Source.Style_Source);

end SVG_Paint_Styles;