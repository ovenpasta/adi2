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

package Colors_Styles is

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
   --  Style for class 'c01'
   C01_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (255, 0, 0, 0.5333333333333333))
     .Build;

   --  Part styles bundle for class 'c01'
   C01_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C01_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c02'
   C02_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (17, 34, 51, 0.5019607843137255))
     .Build;

   --  Part styles bundle for class 'c02'
   C02_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C02_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c03'
   C03_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (26, 51, 77))
     .Build;

   --  Part styles bundle for class 'c03'
   C03_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C03_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c04'
   C04_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (1, 2, 3, 0.5))
     .Build;

   --  Part styles bundle for class 'c04'
   C04_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C04_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c05'
   C05_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (1, 2, 3))
     .Build;

   --  Part styles bundle for class 'c05'
   C05_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C05_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c06'
   C06_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (1, 2, 3, 0.25))
     .Build;

   --  Part styles bundle for class 'c06'
   C06_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C06_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c07'
   C07_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (128, 0, 255))
     .Build;

   --  Part styles bundle for class 'c07'
   C07_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C07_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c08'
   C08_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (0, 128, 255, 0.0))
     .Build;

   --  Part styles bundle for class 'c08'
   C08_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C08_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c09'
   C09_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (128, 0, 0))
     .Build;

   --  Part styles bundle for class 'c09'
   C09_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C09_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c10'
   C10_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (0, 128, 0))
     .Build;

   --  Part styles bundle for class 'c10'
   C10_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C10_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c11'
   C11_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (51, 102, 153, 0.5))
     .Build;

   --  Part styles bundle for class 'c11'
   C11_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C11_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c12'
   C12_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (184, 122, 122))
     .Build;

   --  Part styles bundle for class 'c12'
   C12_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C12_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c13'
   C13_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (112, 194, 194))
     .Build;

   --  Part styles bundle for class 'c13'
   C13_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C13_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c14'
   C14_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (159, 194, 112))
     .Build;

   --  Part styles bundle for class 'c14'
   C14_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C14_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c15'
   C15_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (0, 195, 255))
     .Build;

   --  Part styles bundle for class 'c15'
   C15_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C15_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c16'
   C16_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (149, 149, 149))
     .Build;

   --  Part styles bundle for class 'c16'
   C16_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C16_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c17'
   C17_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (255, 0, 0))
     .Build;

   --  Part styles bundle for class 'c17'
   C17_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C17_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c18'
   C18_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (255, 0, 0))
     .Build;

   --  Part styles bundle for class 'c18'
   C18_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C18_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c19'
   C19_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (255, 0, 0))
     .Build;

   --  Part styles bundle for class 'c19'
   C19_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C19_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c20'
   C20_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (255, 0, 0))
     .Build;

   --  Part styles bundle for class 'c20'
   C20_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C20_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c21'
   C21_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (251, 44, 54))
     .Build;

   --  Part styles bundle for class 'c21'
   C21_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C21_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c22'
   C22_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (43, 127, 255))
     .Build;

   --  Part styles bundle for class 'c22'
   C22_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C22_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c23'
   C23_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (255, 0, 137))
     .Build;

   --  Part styles bundle for class 'c23'
   C23_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C23_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c24'
   C24_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (98, 255, 49, 0.3))
     .Build;

   --  Part styles bundle for class 'c24'
   C24_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C24_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c25'
   C25_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (113, 0, 149))
     .Build;

   --  Part styles bundle for class 'c25'
   C25_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C25_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c26'
   C26_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (111, 191, 0))
     .Build;

   --  Part styles bundle for class 'c26'
   C26_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C26_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c27'
   C27_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (128, 0, 128))
     .Build;

   --  Part styles bundle for class 'c27'
   C27_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C27_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c28'
   C28_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (149, 0, 218))
     .Build;

   --  Part styles bundle for class 'c28'
   C28_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C28_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c29'
   C29_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (0, 255, 0))
     .Build;

   --  Part styles bundle for class 'c29'
   C29_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C29_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c30'
   C30_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (255, 255, 0, 0.4))
     .Build;

   --  Part styles bundle for class 'c30'
   C30_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C30_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c31'
   C31_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (255, 162, 132))
     .Build;

   --  Part styles bundle for class 'c31'
   C31_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C31_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c32'
   C32_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (205, 0, 126))
     .Build;

   --  Part styles bundle for class 'c32'
   C32_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C32_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c33'
   C33_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (101, 78, 194, 0.75))
     .Build;

   --  Part styles bundle for class 'c33'
   C33_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C33_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c34'
   C34_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (183, 0, 190))
     .Build;

   --  Part styles bundle for class 'c34'
   C34_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C34_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c35'
   C35_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (188, 0, 188))
     .Build;

   --  Part styles bundle for class 'c35'
   C35_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C35_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c36'
   C36_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (137, 0, 225))
     .Build;

   --  Part styles bundle for class 'c36'
   C36_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C36_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c37'
   C37_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (203, 30, 209))
     .Build;

   --  Part styles bundle for class 'c37'
   C37_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C37_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c38'
   C38_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (C (Rebecca_Purple))
     .Build;

   --  Part styles bundle for class 'c38'
   C38_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C38_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c39'
   C39_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (255, 0, 255))
     .Build;

   --  Part styles bundle for class 'c39'
   C39_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C39_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c40'
   C40_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (0, 0, 0, 1.0))
     .Build;

   --  Part styles bundle for class 'c40'
   C40_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C40_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c41'
   C41_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (128, 128, 128))
     .Build;

   --  Part styles bundle for class 'c41'
   C41_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C41_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c42'
   C42_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (C (Transparent))
     .Build;

   --  Part styles bundle for class 'c42'
   C42_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C42_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c43'
   C43_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (C (Current_Color))
     .Build;

   --  Part styles bundle for class 'c43'
   C43_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C43_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c44'
   C44_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGB (1, 2, 3))
     .Build;

   --  Part styles bundle for class 'c44'
   C44_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C44_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c45'
   C45_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (148, 75, 64, 0.0))
     .Build;

   --  Part styles bundle for class 'c45'
   C45_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C45_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'c46'
   C46_Class_Widget : constant Widget_Style :=
     Style_Of
        .Text_Color (RGBA (64, 191, 64, 0.5))
     .Build;

   --  Part styles bundle for class 'c46'
   C46_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => C46_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'edges'
   Edges_Class_Widget : constant Widget_Style :=
     Style_Of
        .Outline_Width (Px (1.0))
        .Outline_Style (Outline_Solid)
        .Outline_Color (RGBA (230, 128, 25, 0.5))
        .Background (RGB (177, 207, 255))
        .Border_Width (Border_Width (Px (2.0)))
        .Border_Style (Border_Style (Solid))
        .Border_Color (Border_Color (RGB (0, 183, 192)))
     .Build;

   --  Part styles bundle for class 'edges'
   Edges_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Edges_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'shadow'
   Shadow_Class_Widget : constant Widget_Style :=
     Style_Of
        .Box_Shadow (Shadow (Px (0.0), Px (1.0), Px (3.0), Px (0.0), RGBA (0, 0, 0, 0.1)))
     .Build;

   --  Part styles bundle for class 'shadow'
   Shadow_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Shadow_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'shadow2'
   Shadow2_Class_Widget : constant Widget_Style :=
     Style_Of
        .Box_Shadow (Shadow (Px (0.0), Px (0.0), Px (4.0), Px (0.0), RGBA (255, 0, 0, 0.5)))
     .Build;

   --  Part styles bundle for class 'shadow2'
   Shadow2_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Shadow2_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'grad'
   Grad_Class_Widget : constant Widget_Style :=
     Style_Of
        .Background_Image (Linear_Gradient (90.0, [Gradient_Stop_At (RGB (222, 62, 45), 0.1), Gradient_Stop_Auto (RGBA (64, 149, 191, 0.5)), Gradient_Stop_At (RGB (128, 0, 128), 0.9), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black)), Gradient_Stop_Auto (C (Black))], 3))
     .Build;

   --  Part styles bundle for class 'grad'
   Grad_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Grad_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Register every selector this stylesheet defines, in
   --  source order. A consumer that knows only the package
   --  name can install the whole sheet without reparsing the
   --  CSS or guessing which constants exist.
   procedure Register_Selectors
     (S : in out Adi.CSS_Source.Style_Source);

end Colors_Styles;