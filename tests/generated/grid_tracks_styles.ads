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

with Adi.CSS_Calc; use Adi.CSS_Calc;
pragma Elaborate_All (Adi.CSS_Calc);

package Grid_Tracks_Styles is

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
   --  Style for tag 'box'
   Box_Tag_Widget : constant Widget_Style :=
     Style_Of
        .Display (Grid)
        .Grid_Columns (Grid_Columns_Value (3))
        .Grid_Columns (Track_List ([1 => Fr_Track (1.0), 2 => Fr_Track (2.0), 3 => Fr_Track (1.0)]))
        .Grid_Rows (Grid_Rows_Value (3))
        .Grid_Rows (Default_Grid_Track_List)
     .Build;

   --  Part styles bundle for tag 'box'
   Box_Tag_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Box_Tag_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'plain'
   Plain_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (0))
        .Grid_Columns (Default_Grid_Track_List)
        .Grid_Rows (Grid_Rows_Value (0))
        .Grid_Rows (Default_Grid_Track_List)
     .Build;

   --  Part styles bundle for class 'plain'
   Plain_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Plain_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'wide'
   Wide_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (2))
        .Grid_Columns (Track_List ([1 => Length_Track (Px (120.0)), 2 => Fr_Track (1.0)]))
     .Build;

   --  Part styles bundle for class 'wide'
   Wide_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Wide_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'last-wins'
   Last_Wins_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (0))
        .Grid_Columns (Default_Grid_Track_List)
     .Build;

   --  Part styles bundle for class 'last-wins'
   Last_Wins_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Last_Wins_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'list-after-none'
   List_After_None_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (2))
        .Grid_Columns (Track_List ([1 => Length_Track (Px (60.0)), 2 => Length_Track (Px (40.0))]))
     .Build;

   --  Part styles bundle for class 'list-after-none'
   List_After_None_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => List_After_None_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for id 'pin'
   Pin_Id_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (0))
        .Grid_Columns (Default_Grid_Track_List)
     .Build;

   --  Part styles bundle for id 'pin'
   Pin_Id_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Pin_Id_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'bad-tracks'
   Bad_Tracks_Class_Widget : constant Widget_Style :=
     Style_Of
        .Display (Grid)
     .Build;

   --  Part styles bundle for class 'bad-tracks'
   Bad_Tracks_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Bad_Tracks_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'named'
   Named_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (3))
        .Grid_Columns (Track_List ([1 => Minmax_Track ((By_Length, Root_Em (1.0)), (By_Flex, 1.0)), 2 => Fr_Track (2.0), 3 => Fr_Track (1.0)], Line_Names ("1 full-start/2 content-start/3 content-end/4 full-end")))
        .Grid_Rows (Grid_Rows_Value (1))
        .Grid_Rows (Track_List ([1 => Auto_Track], Line_Names ("1 top/2 bottom")))
        .Grid_Line (Column_Start_Line, Grid_Line (Name => "content"))
        .Grid_Line (Column_End_Line, Grid_Line (Name => "content"))
        .Grid_Row_Span (Grid_Row_Span_Value (2))
        .Grid_Line (Row_Start_Line, Grid_Line (Name => "top"))
        .Grid_Line (Row_End_Line, Grid_Line (Number => 2, Span => True))
     .Build;

   --  Part styles bundle for class 'named'
   Named_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Named_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'named-row'
   Named_Row_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Row (Grid_Row_Value (3))
        .Grid_Line (Row_Start_Line, Grid_Line (Number => 3))
        .Grid_Line (Row_End_Line, Auto_Grid_Line)
     .Build;

   --  Part styles bundle for class 'named-row'
   Named_Row_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Named_Row_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'sizes'
   Sizes_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (4))
        .Grid_Columns (Track_List ([1 => Length_Track (Pct (50.0)), 2 => Length_Track (Calc (((+Pct (10.0)) + (+Em (2.0))))), 3 => Fit_Content_Track (Vw (20.0)), 4 => Minmax_Track ((Kind => By_Min_Content), (By_Flex, 0.0))]))
        .Grid_Rows (Grid_Rows_Value (4))
        .Grid_Rows (Track_List ([1 => Length_Track (Px (50.0)), 2 => Fr_Track (1.0), 3 .. 4 => Length_Track (Pct (10.0))]))
        .Grid_Auto_Rows (Track_List ([1 => Minmax_Track ((By_Length, Px (10.0)), (Kind => By_Auto)), 2 => Fr_Track (2.0)]))
        .Grid_Auto_Columns (Track_List ([1 => Length_Track (Dip (5.0))]))
        .Grid_Auto_Flow (Flow_Row_Dense)
     .Build;

   --  Part styles bundle for class 'sizes'
   Sizes_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Sizes_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'auto-repeat'
   Auto_Repeat_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (3))
        .Grid_Columns (Track_List ([1 => Length_Track (Px (10.0)), 2 => Minmax_Track ((By_Length, Px (100.0)), (By_Flex, 1.0)), 3 => Length_Track (Pct (5.0))], Line_Names ("1 a/3 d"), Repeat => (Auto_Fill, 2, 2, Line_Names ("1 b/2 c"))))
     .Build;

   --  Part styles bundle for class 'auto-repeat'
   Auto_Repeat_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Auto_Repeat_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'areas'
   Areas_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Auto_Flow (Flow_Column)
        .Grid_Rows (Grid_Rows_Value (2))
        .Grid_Rows (Track_List ([1 => Length_Track (Px (40.0)), 2 => Auto_Track], Line_Names ("1 top/3 end")))
        .Grid_Columns (Grid_Columns_Value (2))
        .Grid_Columns (Track_List ([1 => Auto_Track, 2 => Fr_Track (1.0)]))
        .Grid_Template_Areas ("'a b' 'c c'")
     .Build;

   --  Part styles bundle for class 'areas'
   Areas_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Areas_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'flow'
   Flow_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Rows (Grid_Rows_Value (0))
        .Grid_Rows (Default_Grid_Track_List)
        .Grid_Columns (Grid_Columns_Value (1))
        .Grid_Columns (Track_List ([1 => Length_Track (Px (100.0))]))
        .Grid_Template_Areas (No_Grid_Areas)
        .Grid_Auto_Rows (Track_List ([1 => Length_Track (Px (20.0))]))
        .Grid_Auto_Columns (Default_Grid_Track_List)
        .Grid_Auto_Flow (Flow_Row_Dense)
     .Build;

   --  Part styles bundle for class 'flow'
   Flow_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Flow_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'flow-columns'
   Flow_Columns_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Rows (Grid_Rows_Value (2))
        .Grid_Rows (Track_List ([1 => Fr_Track (1.0), 2 => Fr_Track (2.0)]))
        .Grid_Columns (Grid_Columns_Value (0))
        .Grid_Columns (Default_Grid_Track_List)
        .Grid_Template_Areas (No_Grid_Areas)
        .Grid_Auto_Rows (Default_Grid_Track_List)
        .Grid_Auto_Columns (Track_List ([1 => Length_Track (Calc (((+Px (1.0)) + (+Pct (1.0)))))]))
        .Grid_Auto_Flow (Flow_Column)
     .Build;

   --  Part styles bundle for class 'flow-columns'
   Flow_Columns_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Flow_Columns_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'flow-columns-dense'
   Flow_Columns_Dense_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Rows (Grid_Rows_Value (2))
        .Grid_Rows (Track_List ([1 => Fr_Track (1.0), 2 => Fr_Track (2.0)]))
        .Grid_Columns (Grid_Columns_Value (0))
        .Grid_Columns (Default_Grid_Track_List)
        .Grid_Template_Areas (No_Grid_Areas)
        .Grid_Auto_Rows (Default_Grid_Track_List)
        .Grid_Auto_Columns (Track_List ([1 => Min_Content_Track]))
        .Grid_Auto_Flow (Flow_Column_Dense)
     .Build;

   --  Part styles bundle for class 'flow-columns-dense'
   Flow_Columns_Dense_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Flow_Columns_Dense_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'edges'
   Edges_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Columns (Grid_Columns_Value (2))
        .Grid_Columns (Track_List ([1 => Length_Track (Px (0.0)), 2 => Minmax_Track ((By_Length, Calc (Min ((+Px (1.0)), (+Pct (2.0))))), (By_Length, Calc (Max ((+Px (3.0)), (+Em (4.0))))))]))
        .Grid_Rows (Grid_Rows_Value (1))
        .Grid_Rows (Track_List ([1 => Fit_Content_Track (Em (3.0))], Line_Names ("1 a/2 b")))
        .Grid_Auto_Rows (Default_Grid_Track_List)
        .Grid_Auto_Columns (Default_Grid_Track_List)
     .Build;

   --  Part styles bundle for class 'edges'
   Edges_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Edges_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Style for class 'area-names'
   Area_Names_Class_Widget : constant Widget_Style :=
     Style_Of
        .Grid_Rows (Grid_Rows_Value (2))
        .Grid_Rows (Track_List ([1 => Length_Track (Px (40.0)), 2 => Auto_Track], Line_Names ("1 x/2 y z/3 w")))
        .Grid_Columns (Grid_Columns_Value (2))
        .Grid_Columns (Track_List ([1 => Auto_Track, 2 => Fr_Track (1.0)], Line_Names ("1 e/3 f")))
        .Grid_Template_Areas ("'a b' 'c c'")
     .Build;

   --  Part styles bundle for class 'area-names'
   Area_Names_Class_Part_Styles : constant Part_Style_Array :=
     [
      Main_Part => (Style => Area_Names_Class_Widget, Enabled => True),
      others => <>
   ];

   --  Register every selector this stylesheet defines, in
   --  source order. A consumer that knows only the package
   --  name can install the whole sheet without reparsing the
   --  CSS or guessing which constants exist.
   procedure Register_Selectors
     (S : in out Adi.CSS_Source.Style_Source);

end Grid_Tracks_Styles;