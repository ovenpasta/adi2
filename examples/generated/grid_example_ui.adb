--  Auto-generated from XML
--  Do not edit manually

pragma Wide_Character_Encoding (Brackets);
pragma Ada_2022;

with Adi.CSS_Parser;
with Adi.CSS_Source; use Adi.CSS_Source;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Adi.Widget; use Adi.Widget;
with Adi.Widget.Box; use Adi.Widget.Box;
with Adi.Widget.Label; use Adi.Widget.Label;
with Grid_Example_Styles;

package body Grid_Example_UI is

   package body Instance is
   Source : aliased Adi.CSS_Source.Style_Source;

   function Merge_Metadata
     (Base, Override : Adi.CSS_Parser.Stylesheet_Metadata)
      return Adi.CSS_Parser.Stylesheet_Metadata is
      Result : Adi.CSS_Parser.Stylesheet_Metadata := Base;
   begin
      if Override.Has_Root_Style then
         if Result.Has_Root_Style then
            Result.Root_Styles :=
              Merge_Part_Styles
                (Result.Root_Styles, Override.Root_Styles);
         else
            Result.Root_Styles := Override.Root_Styles;
            Result.Has_Root_Style := True;
         end if;
      end if;
      if Override.Has_Root_Font_Size then
         Result.Has_Root_Font_Size := True;
         Result.Root_Font_Size := Override.Root_Font_Size;
      end if;
      return Result;
   end Merge_Metadata;

   function Static_Root_Metadata return Adi.CSS_Parser.Stylesheet_Metadata is
      Result : Adi.CSS_Parser.Stylesheet_Metadata := (others => <>);
   begin
      Result := Merge_Metadata (Result, Grid_Example_Styles.Root_Metadata);
      return Result;
   end Static_Root_Metadata;

   procedure Tick_Styles (Reloaded : out Boolean;
                          Success  : out Boolean) is
   begin
      Reloaded := False;
      Success := True;
      declare
         Local_Reloaded : Boolean := False;
         Local_Success  : Boolean := True;
      begin
         Adi.CSS_Source.Tick (Source, Local_Reloaded, Local_Success);
         Reloaded := Reloaded or Local_Reloaded;
         Success := Success and Local_Success;
      end;
   end Tick_Styles;

   procedure Tick_Styles_CB (DT : Duration) is
      pragma Unreferenced (DT);
      Reloaded, Success : Boolean;
   begin
      Tick_Styles (Reloaded, Success);
   end Tick_Styles_CB;

   procedure Set_CSS_File (Path : String; Success : out Boolean) is
      Mode_OK : Boolean;
   begin
      Adi.CSS_Source.Set_Dynamic_Sources
        (Source, [Adi.CSS_Source.CSS_File (Path)], Success);
      if Success then
         Adi.CSS_Source.Set_Mode
           (Source, Adi.CSS_Source.Dynamic_Mode, Mode_OK);
         Adi.CSS_Source.Set_Auto_Reload (Source, True);
         Success := Mode_OK;
      end if;
   end Set_CSS_File;

   function Build
      return Adi.Window.Window_Handle is
      W : constant Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Grid Layout Reference", Adi.Window.Extent (Px (617.0), Px (617.0)));
      Label_1 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Grid Layout Reference");
      Box_1 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_2 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("grid-template-columns");
      Label_3 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Track sizes across the row. repeat(N, size) expands to N tracks of that size.");
      Box_2 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_3 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_4 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("repeat(3, 1fr)");
      Box_4 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_5 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_6 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_7 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_5 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_8 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("80px 1fr");
      Box_6 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_9 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("80px");
      Label_10 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Box_7 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_11 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("auto 1fr");
      Box_8 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_12 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("auto");
      Label_13 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Box_9 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_14 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr 2fr 1fr");
      Box_10 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_15 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_16 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_17 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Box_11 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_18 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("mixed track kinds");
      Label_19 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("120px 2fr 0.5fr auto. The px track is fixed, auto takes its content, and what is left is split between the two fr tracks by factor.");
      Box_12 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_20 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("120px");
      Label_21 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2fr");
      Label_22 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("0.5fr");
      Label_23 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("auto");
      Box_13 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_24 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("minmax()");
      Label_25 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("A least and a greatest size for one track. The first grid is minmax(150px, 1fr) 1fr 1fr: three equal columns while a third of the row is more than 150px, and the first stays at 150px where it is less, as in the 300px grid under it. The third is minmax(60px, 160px) 1fr: its first column stops growing at 160px and the second takes the rest. In the last the second column keeps 200px of the 300px, and the first has the 78px between.");
      Label_26 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("minmax(150px, 1fr) 1fr 1fr");
      Box_14 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_27 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("at least 150px");
      Label_28 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Label_29 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Box_15 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_30 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("at least 150px");
      Label_31 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Label_32 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Label_33 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("minmax(60px, 160px) 1fr");
      Box_16 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_34 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("at most 160px");
      Label_35 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Label_36 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("minmax(60px, 160px) minmax(200px, 1fr)");
      Box_17 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_37 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("78px");
      Label_38 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("at least 200px");
      Box_18 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_39 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("grid-column and grid-row");
      Label_40 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Four columns, three rows. Items take a start line, a span, or both.");
      Box_19 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_41 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1 / span 2");
      Label_42 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("col 3, 1 / span 2");
      Label_43 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("col 4, row 1");
      Label_44 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("col 1, row 2");
      Label_45 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("col 2, row 2");
      Label_46 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("col 4, row 2");
      Label_47 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("col 1, row 3");
      Label_48 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2 / span 3");
      Box_20 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_49 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("named lines");
      Label_50 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Three columns with names on their lines: full from edge to edge, content the 300px in the middle. grid-column: full or content takes the span between a name's start and end; the third row runs from content-start to full-end, and the last from line 1 to line -1, the end of the grid. As the window narrows the side columns give way first.");
      Box_21 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_51 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("full");
      Label_52 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("content");
      Label_53 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("content-start / full-end");
      Label_54 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1 / -1");
      Box_22 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_55 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("grid-template-areas");
      Label_56 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("The template draws the page: 'head head head' over 'nav main side' over 'foot foot foot', with columns of 90px, 1fr and 90px and rows of auto, 1fr and auto in a height of 180px. Each item names its area, so main stands in the middle although it is written first.");
      Box_23 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_57 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("main");
      Label_58 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("head");
      Label_59 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("nav");
      Label_60 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("side");
      Label_61 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("foot");
      Box_24 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_62 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("as many columns as fit");
      Label_63 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("repeat(auto-fill, minmax(110px, 1fr)) makes a column for each 110px of the row and shares what is left. repeat(auto-fit, ...) drops the columns no item is in, so three items fill the row.");
      Label_64 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("repeat(auto-fill, minmax(110px, 1fr))");
      Box_25 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_65 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_66 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_67 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_68 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("repeat(auto-fit, minmax(110px, 1fr))");
      Box_26 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_69 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_70 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_71 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_27 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_72 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("alignment in a cell");
      Label_73 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("justify-self moves an item across its cell and align-self up and down; justify-items and align-items on the grid do it for all of its items. An item that is not stretched is as large as its content.");
      Box_28 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_74 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("stretch");
      Label_75 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("start");
      Label_76 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("center");
      Label_77 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("end");
      Box_29 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_78 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-gap and column-gap");
      Label_79 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("gap sets both axes; the longhands set one each and leave the other alone.");
      Box_30 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_31 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_80 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("gap: 14px");
      Box_32 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_81 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_82 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_83 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_84 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Label_85 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("5");
      Label_86 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("6");
      Box_33 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_87 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-gap 20px, col 2px");
      Box_34 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_88 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_89 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_90 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_91 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Label_92 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("5");
      Label_93 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("6");
      Box_35 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_94 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-gap 2px, col 20px");
      Box_36 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_95 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_96 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_97 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_98 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Label_99 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("5");
      Label_100 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("6");
      Box_37 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_101 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flexible tracks and their items' minimums");
      Label_102 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Three 1fr tracks in a 300px grid. A bare Nfr is minmax(auto, Nfr), so a track never shrinks below its item's minimum: the first two hold their tracks open and the third takes what is left.");
      Box_38 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_103 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("min 150px");
      Label_104 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("min 90px");
      Label_105 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("rest");
      Box_39 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_106 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("an item that clips does not hold its track open");
      Label_107 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("An item's automatic minimum is the room its content needs. An item that hides its overflow shows that content a piece at a time, so it asks for nothing and its 1fr track keeps its equal share. Same grid, same label, same width: only overflow differs.");
      Box_40 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_41 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_108 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("overflow: visible");
      Box_42 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_109 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a wide label with no minimum");
      Label_110 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Box_43 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_111 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("overflow: hidden");
      Box_44 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_112 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a wide label with no minimum");
      Label_113 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Box_45 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_114 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a grid that scrolls");
      Label_115 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("overflow-y on the grid container itself: rows past the fixed height scroll instead of growing it.");
      Box_46 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_116 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_117 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_118 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_119 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Label_120 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("5");
      Label_121 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("6");
      Label_122 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("7");
      Label_123 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("8");
      Label_124 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("9");
      Label_125 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("10");
      Label_126 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("11");
      Label_127 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("12");
      Label_128 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("13");
      Label_129 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("14");
      Label_130 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("15");
      Label_131 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("16");
      Label_132 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("17");
      Label_133 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("18");
      Label_134 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("19");
      Label_135 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("20");
      Label_136 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("21");
      Label_137 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("22");
      Label_138 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("23");
      Label_139 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("24");
      Box_47 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_140 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("auto-placement");
      Label_141 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Items without a line follow a cursor through the grid and skip what is taken. The row-only item is placed first, in the first free column of row 3. The spans take the first cells that fit and the plain items flow around them. The column-only item comes last: the cursor is past column 2, so it moves to the next row, and down until column 2 is free.");
      Box_48 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_142 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("span 2");
      Label_143 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row span 2");
      Label_144 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a");
      Label_145 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("b");
      Label_146 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("c");
      Label_147 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("d");
      Label_148 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("column 2");
      Label_149 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row 3");
      Label_150 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("With grid-auto-flow: column the items go down the rows first, and each further column is an implicit one, of the size grid-auto-columns gives.");
      Box_49 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_151 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_152 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_153 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_154 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Label_155 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("5");
      Label_156 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("6");
      Label_157 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("7");
      Box_50 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_158 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row heights");
      Label_159 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("A row is as tall as its tallest item: the long label wraps in its 1fr column and takes its neighbour with it. With a declared height and grid-template-rows: repeat(2, 1fr), the rows share that height instead, and 40px 1fr 30px gives each its own.");
      Box_51 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_52 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_160 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("from content");
      Box_53 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_161 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a label long enough to wrap onto several lines");
      Label_162 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_163 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_164 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_54 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_165 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("height: 160px, two rows");
      Box_55 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_166 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_167 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_168 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_169 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_56 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_170 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("40px 1fr 30px");
      Box_57 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_171 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("40px");
      Label_172 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1fr");
      Label_173 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("30px");
      Box_58 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_174 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a column count");
      Label_175 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("grid-template-columns: 3 asks for three equal columns without naming their sizes; five items fill one row and part of the next.");
      Box_59 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_176 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_177 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_178 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_179 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Label_180 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("5");
      Box_60 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_181 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("nesting");
      Label_182 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("A cell can be a flex row or another grid.");
      Box_61 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_62 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_183 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex");
      Label_184 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("in a cell");
      Box_63 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_185 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("grid");
      Label_186 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("in a cell");
   begin
      --  Create widgets
      Root := Adi.Widget.Box.Create_Handle;

      --  Install the stylesheets as one batch: precompiled
      --  styles as static fallback, then dynamic CSS and the mode
      declare
         Update : Adi.CSS_Source.Update_Scope (Source'Access);
         pragma Unreferenced (Update);
         Loaded, Mode_OK : Boolean;
      begin
         Adi.CSS_Source.Clear_Static_Entries (Source);
         Grid_Example_Styles.Register_Selectors (Source);
         Adi.CSS_Source.Set_Static_Metadata (Source, Static_Root_Metadata);

         Adi.CSS_Source.Set_Dynamic_Sources
           (Source,
            [Adi.CSS_Source.CSS_File ("css/grid_example.css")],
            Loaded);
         if Loaded then
            Adi.CSS_Source.Set_Mode
              (Source, Adi.CSS_Source.Dynamic_Mode, Mode_OK);
         else
            Mode_OK := False;
         end if;
         if not Mode_OK then
            Adi.CSS_Source.Set_Mode
              (Source, Adi.CSS_Source.Static_Mode, Mode_OK);
         end if;
      end;

      Adi.CSS_Source.Attach_Window (Source, W);
      --  Bind every widget under the selectors naming it
      Adi.CSS_Source.Bind_Root_Metadata (Source, +Root);
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Root,
         Tag_Name   => "box",
         Class_Name => "root",
         Id_Name    => "Root");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_1,
         Tag_Name   => "label",
         Class_Name => "title");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_1,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_2,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_3,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_2,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_3,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_4,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_4,
         Tag_Name   => "box",
         Class_Name => "demo cols-3fr");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_5,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_6,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_7,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_5,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_8,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_6,
         Tag_Name   => "box",
         Class_Name => "demo cols-px-fr");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_9,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_10,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_7,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_11,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_8,
         Tag_Name   => "box",
         Class_Name => "demo cols-auto");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_12,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_13,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_9,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_14,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_10,
         Tag_Name   => "box",
         Class_Name => "demo cols-weight");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_15,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_16,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_17,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_11,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_18,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_19,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_12,
         Tag_Name   => "box",
         Class_Name => "demo cols-mixed");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_20,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_21,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_22,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_23,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_13,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_24,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_25,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_26,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_14,
         Tag_Name   => "box",
         Class_Name => "demo minmax-least");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_27,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_28,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_29,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_15,
         Tag_Name   => "box",
         Class_Name => "demo minmax-least w300");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_30,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_31,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_32,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_33,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_16,
         Tag_Name   => "box",
         Class_Name => "demo minmax-most");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_34,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_35,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_36,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_17,
         Tag_Name   => "box",
         Class_Name => "demo minmax-both w300");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_37,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_38,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_18,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_39,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_40,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_19,
         Tag_Name   => "box",
         Class_Name => "demo board");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_41,
         Tag_Name   => "label",
         Class_Name => "cell span-2col");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_42,
         Tag_Name   => "label",
         Class_Name => "cell rose span-2row");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_43,
         Tag_Name   => "label",
         Class_Name => "cell at-4-1");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_44,
         Tag_Name   => "label",
         Class_Name => "cell alt at-1-2");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_45,
         Tag_Name   => "label",
         Class_Name => "cell alt at-2-2");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_46,
         Tag_Name   => "label",
         Class_Name => "cell at-4-2");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_47,
         Tag_Name   => "label",
         Class_Name => "cell at-1-3");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_48,
         Tag_Name   => "label",
         Class_Name => "cell warm span-3col");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_20,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_49,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_50,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_21,
         Tag_Name   => "box",
         Class_Name => "demo lines");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_51,
         Tag_Name   => "label",
         Class_Name => "cell on-full");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_52,
         Tag_Name   => "label",
         Class_Name => "cell alt on-content");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_53,
         Tag_Name   => "label",
         Class_Name => "cell rose on-breakout");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_54,
         Tag_Name   => "label",
         Class_Name => "cell warm on-ends");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_22,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_55,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_56,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_23,
         Tag_Name   => "box",
         Class_Name => "demo areas");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_57,
         Tag_Name   => "label",
         Class_Name => "cell alt area-main");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_58,
         Tag_Name   => "label",
         Class_Name => "cell area-head");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_59,
         Tag_Name   => "label",
         Class_Name => "cell warm area-nav");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_60,
         Tag_Name   => "label",
         Class_Name => "cell warm area-side");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_61,
         Tag_Name   => "label",
         Class_Name => "cell area-foot");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_24,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_62,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_63,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_64,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_25,
         Tag_Name   => "box",
         Class_Name => "demo cols-fill");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_65,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_66,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_67,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_68,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_26,
         Tag_Name   => "box",
         Class_Name => "demo cols-fit");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_69,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_70,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_71,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_27,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_72,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_73,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_28,
         Tag_Name   => "box",
         Class_Name => "demo aligned");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_74,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_75,
         Tag_Name   => "label",
         Class_Name => "cell alt at-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_76,
         Tag_Name   => "label",
         Class_Name => "cell warm at-center");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_77,
         Tag_Name   => "label",
         Class_Name => "cell rose at-end");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_29,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_78,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_79,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_30,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_31,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_80,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_32,
         Tag_Name   => "box",
         Class_Name => "demo gap-both");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_81,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_82,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_83,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_84,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_85,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_86,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_33,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_87,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_34,
         Tag_Name   => "box",
         Class_Name => "demo gap-row");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_88,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_89,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_90,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_91,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_92,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_93,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_35,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_94,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_36,
         Tag_Name   => "box",
         Class_Name => "demo gap-col");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_95,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_96,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_97,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_98,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_99,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_100,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_37,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_101,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_102,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_38,
         Tag_Name   => "box",
         Class_Name => "demo floor-grid");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_103,
         Tag_Name   => "label",
         Class_Name => "cell red floor-wide");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_104,
         Tag_Name   => "label",
         Class_Name => "cell warm floor-medium");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_105,
         Tag_Name   => "label",
         Class_Name => "cell alt floor-rest");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_39,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_106,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_107,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_40,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_41,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_108,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_42,
         Tag_Name   => "box",
         Class_Name => "demo clip-grid");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_109,
         Tag_Name   => "label",
         Class_Name => "cell red wide");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_110,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_43,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_111,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_44,
         Tag_Name   => "box",
         Class_Name => "demo clip-grid");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_112,
         Tag_Name   => "label",
         Class_Name => "cell alt wide clipped");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_113,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_45,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_114,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_115,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_46,
         Tag_Name   => "box",
         Class_Name => "demo scroll-grid");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_116,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_117,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_118,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_119,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_120,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_121,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_122,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_123,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_124,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_125,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_126,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_127,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_128,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_129,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_130,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_131,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_132,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_133,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_134,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_135,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_136,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_137,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_138,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_139,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_47,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_140,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_141,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_48,
         Tag_Name   => "box",
         Class_Name => "demo auto-board");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_142,
         Tag_Name   => "label",
         Class_Name => "cell auto-span-2col");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_143,
         Tag_Name   => "label",
         Class_Name => "cell rose auto-span-2row");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_144,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_145,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_146,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_147,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_148,
         Tag_Name   => "label",
         Class_Name => "cell warm col-only-2");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_149,
         Tag_Name   => "label",
         Class_Name => "cell red row-only-3");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_150,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_49,
         Tag_Name   => "box",
         Class_Name => "demo auto-columns");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_151,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_152,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_153,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_154,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_155,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_156,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_157,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_50,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_158,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_159,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_51,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_52,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_160,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_53,
         Tag_Name   => "box",
         Class_Name => "demo cols-2fr");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_161,
         Tag_Name   => "label",
         Class_Name => "cell wrapping");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_162,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_163,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_164,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_54,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_165,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_55,
         Tag_Name   => "box",
         Class_Name => "demo rows-shared");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_166,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_167,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_168,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_169,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_56,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_170,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_57,
         Tag_Name   => "box",
         Class_Name => "demo rows-each");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_171,
         Tag_Name   => "label",
         Class_Name => "cell warm low");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_172,
         Tag_Name   => "label",
         Class_Name => "cell low");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_173,
         Tag_Name   => "label",
         Class_Name => "cell rose low");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_58,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_174,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_175,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_59,
         Tag_Name   => "box",
         Class_Name => "demo cols-count");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_176,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_177,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_178,
         Tag_Name   => "label",
         Class_Name => "cell");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_179,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_180,
         Tag_Name   => "label",
         Class_Name => "cell warm");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_60,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_181,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_182,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_61,
         Tag_Name   => "box",
         Class_Name => "demo cols-2fr");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_62,
         Tag_Name   => "box",
         Class_Name => "cell nested-row");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_183,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_184,
         Tag_Name   => "label",
         Class_Name => "cell alt");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_63,
         Tag_Name   => "box",
         Class_Name => "demo cols-2fr nested-grid");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_185,
         Tag_Name   => "label",
         Class_Name => "cell rose");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_186,
         Tag_Name   => "label",
         Class_Name => "cell rose");

      --  Build hierarchy
      Adi.Widget.Add_Child (+Box_4, +Label_5);
      Adi.Widget.Add_Child (+Box_4, +Label_6);
      Adi.Widget.Add_Child (+Box_4, +Label_7);
      Adi.Widget.Add_Child (+Box_3, +Label_4);
      Adi.Widget.Add_Child (+Box_3, +Box_4);
      Adi.Widget.Add_Child (+Box_6, +Label_9);
      Adi.Widget.Add_Child (+Box_6, +Label_10);
      Adi.Widget.Add_Child (+Box_5, +Label_8);
      Adi.Widget.Add_Child (+Box_5, +Box_6);
      Adi.Widget.Add_Child (+Box_8, +Label_12);
      Adi.Widget.Add_Child (+Box_8, +Label_13);
      Adi.Widget.Add_Child (+Box_7, +Label_11);
      Adi.Widget.Add_Child (+Box_7, +Box_8);
      Adi.Widget.Add_Child (+Box_10, +Label_15);
      Adi.Widget.Add_Child (+Box_10, +Label_16);
      Adi.Widget.Add_Child (+Box_10, +Label_17);
      Adi.Widget.Add_Child (+Box_9, +Label_14);
      Adi.Widget.Add_Child (+Box_9, +Box_10);
      Adi.Widget.Add_Child (+Box_2, +Box_3);
      Adi.Widget.Add_Child (+Box_2, +Box_5);
      Adi.Widget.Add_Child (+Box_2, +Box_7);
      Adi.Widget.Add_Child (+Box_2, +Box_9);
      Adi.Widget.Add_Child (+Box_1, +Label_2);
      Adi.Widget.Add_Child (+Box_1, +Label_3);
      Adi.Widget.Add_Child (+Box_1, +Box_2);
      Adi.Widget.Add_Child (+Box_12, +Label_20);
      Adi.Widget.Add_Child (+Box_12, +Label_21);
      Adi.Widget.Add_Child (+Box_12, +Label_22);
      Adi.Widget.Add_Child (+Box_12, +Label_23);
      Adi.Widget.Add_Child (+Box_11, +Label_18);
      Adi.Widget.Add_Child (+Box_11, +Label_19);
      Adi.Widget.Add_Child (+Box_11, +Box_12);
      Adi.Widget.Add_Child (+Box_14, +Label_27);
      Adi.Widget.Add_Child (+Box_14, +Label_28);
      Adi.Widget.Add_Child (+Box_14, +Label_29);
      Adi.Widget.Add_Child (+Box_15, +Label_30);
      Adi.Widget.Add_Child (+Box_15, +Label_31);
      Adi.Widget.Add_Child (+Box_15, +Label_32);
      Adi.Widget.Add_Child (+Box_16, +Label_34);
      Adi.Widget.Add_Child (+Box_16, +Label_35);
      Adi.Widget.Add_Child (+Box_17, +Label_37);
      Adi.Widget.Add_Child (+Box_17, +Label_38);
      Adi.Widget.Add_Child (+Box_13, +Label_24);
      Adi.Widget.Add_Child (+Box_13, +Label_25);
      Adi.Widget.Add_Child (+Box_13, +Label_26);
      Adi.Widget.Add_Child (+Box_13, +Box_14);
      Adi.Widget.Add_Child (+Box_13, +Box_15);
      Adi.Widget.Add_Child (+Box_13, +Label_33);
      Adi.Widget.Add_Child (+Box_13, +Box_16);
      Adi.Widget.Add_Child (+Box_13, +Label_36);
      Adi.Widget.Add_Child (+Box_13, +Box_17);
      Adi.Widget.Add_Child (+Box_19, +Label_41);
      Adi.Widget.Add_Child (+Box_19, +Label_42);
      Adi.Widget.Add_Child (+Box_19, +Label_43);
      Adi.Widget.Add_Child (+Box_19, +Label_44);
      Adi.Widget.Add_Child (+Box_19, +Label_45);
      Adi.Widget.Add_Child (+Box_19, +Label_46);
      Adi.Widget.Add_Child (+Box_19, +Label_47);
      Adi.Widget.Add_Child (+Box_19, +Label_48);
      Adi.Widget.Add_Child (+Box_18, +Label_39);
      Adi.Widget.Add_Child (+Box_18, +Label_40);
      Adi.Widget.Add_Child (+Box_18, +Box_19);
      Adi.Widget.Add_Child (+Box_21, +Label_51);
      Adi.Widget.Add_Child (+Box_21, +Label_52);
      Adi.Widget.Add_Child (+Box_21, +Label_53);
      Adi.Widget.Add_Child (+Box_21, +Label_54);
      Adi.Widget.Add_Child (+Box_20, +Label_49);
      Adi.Widget.Add_Child (+Box_20, +Label_50);
      Adi.Widget.Add_Child (+Box_20, +Box_21);
      Adi.Widget.Add_Child (+Box_23, +Label_57);
      Adi.Widget.Add_Child (+Box_23, +Label_58);
      Adi.Widget.Add_Child (+Box_23, +Label_59);
      Adi.Widget.Add_Child (+Box_23, +Label_60);
      Adi.Widget.Add_Child (+Box_23, +Label_61);
      Adi.Widget.Add_Child (+Box_22, +Label_55);
      Adi.Widget.Add_Child (+Box_22, +Label_56);
      Adi.Widget.Add_Child (+Box_22, +Box_23);
      Adi.Widget.Add_Child (+Box_25, +Label_65);
      Adi.Widget.Add_Child (+Box_25, +Label_66);
      Adi.Widget.Add_Child (+Box_25, +Label_67);
      Adi.Widget.Add_Child (+Box_26, +Label_69);
      Adi.Widget.Add_Child (+Box_26, +Label_70);
      Adi.Widget.Add_Child (+Box_26, +Label_71);
      Adi.Widget.Add_Child (+Box_24, +Label_62);
      Adi.Widget.Add_Child (+Box_24, +Label_63);
      Adi.Widget.Add_Child (+Box_24, +Label_64);
      Adi.Widget.Add_Child (+Box_24, +Box_25);
      Adi.Widget.Add_Child (+Box_24, +Label_68);
      Adi.Widget.Add_Child (+Box_24, +Box_26);
      Adi.Widget.Add_Child (+Box_28, +Label_74);
      Adi.Widget.Add_Child (+Box_28, +Label_75);
      Adi.Widget.Add_Child (+Box_28, +Label_76);
      Adi.Widget.Add_Child (+Box_28, +Label_77);
      Adi.Widget.Add_Child (+Box_27, +Label_72);
      Adi.Widget.Add_Child (+Box_27, +Label_73);
      Adi.Widget.Add_Child (+Box_27, +Box_28);
      Adi.Widget.Add_Child (+Box_32, +Label_81);
      Adi.Widget.Add_Child (+Box_32, +Label_82);
      Adi.Widget.Add_Child (+Box_32, +Label_83);
      Adi.Widget.Add_Child (+Box_32, +Label_84);
      Adi.Widget.Add_Child (+Box_32, +Label_85);
      Adi.Widget.Add_Child (+Box_32, +Label_86);
      Adi.Widget.Add_Child (+Box_31, +Label_80);
      Adi.Widget.Add_Child (+Box_31, +Box_32);
      Adi.Widget.Add_Child (+Box_34, +Label_88);
      Adi.Widget.Add_Child (+Box_34, +Label_89);
      Adi.Widget.Add_Child (+Box_34, +Label_90);
      Adi.Widget.Add_Child (+Box_34, +Label_91);
      Adi.Widget.Add_Child (+Box_34, +Label_92);
      Adi.Widget.Add_Child (+Box_34, +Label_93);
      Adi.Widget.Add_Child (+Box_33, +Label_87);
      Adi.Widget.Add_Child (+Box_33, +Box_34);
      Adi.Widget.Add_Child (+Box_36, +Label_95);
      Adi.Widget.Add_Child (+Box_36, +Label_96);
      Adi.Widget.Add_Child (+Box_36, +Label_97);
      Adi.Widget.Add_Child (+Box_36, +Label_98);
      Adi.Widget.Add_Child (+Box_36, +Label_99);
      Adi.Widget.Add_Child (+Box_36, +Label_100);
      Adi.Widget.Add_Child (+Box_35, +Label_94);
      Adi.Widget.Add_Child (+Box_35, +Box_36);
      Adi.Widget.Add_Child (+Box_30, +Box_31);
      Adi.Widget.Add_Child (+Box_30, +Box_33);
      Adi.Widget.Add_Child (+Box_30, +Box_35);
      Adi.Widget.Add_Child (+Box_29, +Label_78);
      Adi.Widget.Add_Child (+Box_29, +Label_79);
      Adi.Widget.Add_Child (+Box_29, +Box_30);
      Adi.Widget.Add_Child (+Box_38, +Label_103);
      Adi.Widget.Add_Child (+Box_38, +Label_104);
      Adi.Widget.Add_Child (+Box_38, +Label_105);
      Adi.Widget.Add_Child (+Box_37, +Label_101);
      Adi.Widget.Add_Child (+Box_37, +Label_102);
      Adi.Widget.Add_Child (+Box_37, +Box_38);
      Adi.Widget.Add_Child (+Box_42, +Label_109);
      Adi.Widget.Add_Child (+Box_42, +Label_110);
      Adi.Widget.Add_Child (+Box_41, +Label_108);
      Adi.Widget.Add_Child (+Box_41, +Box_42);
      Adi.Widget.Add_Child (+Box_44, +Label_112);
      Adi.Widget.Add_Child (+Box_44, +Label_113);
      Adi.Widget.Add_Child (+Box_43, +Label_111);
      Adi.Widget.Add_Child (+Box_43, +Box_44);
      Adi.Widget.Add_Child (+Box_40, +Box_41);
      Adi.Widget.Add_Child (+Box_40, +Box_43);
      Adi.Widget.Add_Child (+Box_39, +Label_106);
      Adi.Widget.Add_Child (+Box_39, +Label_107);
      Adi.Widget.Add_Child (+Box_39, +Box_40);
      Adi.Widget.Add_Child (+Box_46, +Label_116);
      Adi.Widget.Add_Child (+Box_46, +Label_117);
      Adi.Widget.Add_Child (+Box_46, +Label_118);
      Adi.Widget.Add_Child (+Box_46, +Label_119);
      Adi.Widget.Add_Child (+Box_46, +Label_120);
      Adi.Widget.Add_Child (+Box_46, +Label_121);
      Adi.Widget.Add_Child (+Box_46, +Label_122);
      Adi.Widget.Add_Child (+Box_46, +Label_123);
      Adi.Widget.Add_Child (+Box_46, +Label_124);
      Adi.Widget.Add_Child (+Box_46, +Label_125);
      Adi.Widget.Add_Child (+Box_46, +Label_126);
      Adi.Widget.Add_Child (+Box_46, +Label_127);
      Adi.Widget.Add_Child (+Box_46, +Label_128);
      Adi.Widget.Add_Child (+Box_46, +Label_129);
      Adi.Widget.Add_Child (+Box_46, +Label_130);
      Adi.Widget.Add_Child (+Box_46, +Label_131);
      Adi.Widget.Add_Child (+Box_46, +Label_132);
      Adi.Widget.Add_Child (+Box_46, +Label_133);
      Adi.Widget.Add_Child (+Box_46, +Label_134);
      Adi.Widget.Add_Child (+Box_46, +Label_135);
      Adi.Widget.Add_Child (+Box_46, +Label_136);
      Adi.Widget.Add_Child (+Box_46, +Label_137);
      Adi.Widget.Add_Child (+Box_46, +Label_138);
      Adi.Widget.Add_Child (+Box_46, +Label_139);
      Adi.Widget.Add_Child (+Box_45, +Label_114);
      Adi.Widget.Add_Child (+Box_45, +Label_115);
      Adi.Widget.Add_Child (+Box_45, +Box_46);
      Adi.Widget.Add_Child (+Box_48, +Label_142);
      Adi.Widget.Add_Child (+Box_48, +Label_143);
      Adi.Widget.Add_Child (+Box_48, +Label_144);
      Adi.Widget.Add_Child (+Box_48, +Label_145);
      Adi.Widget.Add_Child (+Box_48, +Label_146);
      Adi.Widget.Add_Child (+Box_48, +Label_147);
      Adi.Widget.Add_Child (+Box_48, +Label_148);
      Adi.Widget.Add_Child (+Box_48, +Label_149);
      Adi.Widget.Add_Child (+Box_49, +Label_151);
      Adi.Widget.Add_Child (+Box_49, +Label_152);
      Adi.Widget.Add_Child (+Box_49, +Label_153);
      Adi.Widget.Add_Child (+Box_49, +Label_154);
      Adi.Widget.Add_Child (+Box_49, +Label_155);
      Adi.Widget.Add_Child (+Box_49, +Label_156);
      Adi.Widget.Add_Child (+Box_49, +Label_157);
      Adi.Widget.Add_Child (+Box_47, +Label_140);
      Adi.Widget.Add_Child (+Box_47, +Label_141);
      Adi.Widget.Add_Child (+Box_47, +Box_48);
      Adi.Widget.Add_Child (+Box_47, +Label_150);
      Adi.Widget.Add_Child (+Box_47, +Box_49);
      Adi.Widget.Add_Child (+Box_53, +Label_161);
      Adi.Widget.Add_Child (+Box_53, +Label_162);
      Adi.Widget.Add_Child (+Box_53, +Label_163);
      Adi.Widget.Add_Child (+Box_53, +Label_164);
      Adi.Widget.Add_Child (+Box_52, +Label_160);
      Adi.Widget.Add_Child (+Box_52, +Box_53);
      Adi.Widget.Add_Child (+Box_55, +Label_166);
      Adi.Widget.Add_Child (+Box_55, +Label_167);
      Adi.Widget.Add_Child (+Box_55, +Label_168);
      Adi.Widget.Add_Child (+Box_55, +Label_169);
      Adi.Widget.Add_Child (+Box_54, +Label_165);
      Adi.Widget.Add_Child (+Box_54, +Box_55);
      Adi.Widget.Add_Child (+Box_57, +Label_171);
      Adi.Widget.Add_Child (+Box_57, +Label_172);
      Adi.Widget.Add_Child (+Box_57, +Label_173);
      Adi.Widget.Add_Child (+Box_56, +Label_170);
      Adi.Widget.Add_Child (+Box_56, +Box_57);
      Adi.Widget.Add_Child (+Box_51, +Box_52);
      Adi.Widget.Add_Child (+Box_51, +Box_54);
      Adi.Widget.Add_Child (+Box_51, +Box_56);
      Adi.Widget.Add_Child (+Box_50, +Label_158);
      Adi.Widget.Add_Child (+Box_50, +Label_159);
      Adi.Widget.Add_Child (+Box_50, +Box_51);
      Adi.Widget.Add_Child (+Box_59, +Label_176);
      Adi.Widget.Add_Child (+Box_59, +Label_177);
      Adi.Widget.Add_Child (+Box_59, +Label_178);
      Adi.Widget.Add_Child (+Box_59, +Label_179);
      Adi.Widget.Add_Child (+Box_59, +Label_180);
      Adi.Widget.Add_Child (+Box_58, +Label_174);
      Adi.Widget.Add_Child (+Box_58, +Label_175);
      Adi.Widget.Add_Child (+Box_58, +Box_59);
      Adi.Widget.Add_Child (+Box_62, +Label_183);
      Adi.Widget.Add_Child (+Box_62, +Label_184);
      Adi.Widget.Add_Child (+Box_63, +Label_185);
      Adi.Widget.Add_Child (+Box_63, +Label_186);
      Adi.Widget.Add_Child (+Box_61, +Box_62);
      Adi.Widget.Add_Child (+Box_61, +Box_63);
      Adi.Widget.Add_Child (+Box_60, +Label_181);
      Adi.Widget.Add_Child (+Box_60, +Label_182);
      Adi.Widget.Add_Child (+Box_60, +Box_61);
      Adi.Widget.Add_Child (+Root, +Label_1);
      Adi.Widget.Add_Child (+Root, +Box_1);
      Adi.Widget.Add_Child (+Root, +Box_11);
      Adi.Widget.Add_Child (+Root, +Box_13);
      Adi.Widget.Add_Child (+Root, +Box_18);
      Adi.Widget.Add_Child (+Root, +Box_20);
      Adi.Widget.Add_Child (+Root, +Box_22);
      Adi.Widget.Add_Child (+Root, +Box_24);
      Adi.Widget.Add_Child (+Root, +Box_27);
      Adi.Widget.Add_Child (+Root, +Box_29);
      Adi.Widget.Add_Child (+Root, +Box_37);
      Adi.Widget.Add_Child (+Root, +Box_39);
      Adi.Widget.Add_Child (+Root, +Box_45);
      Adi.Widget.Add_Child (+Root, +Box_47);
      Adi.Widget.Add_Child (+Root, +Box_50);
      Adi.Widget.Add_Child (+Root, +Box_58);
      Adi.Widget.Add_Child (+Root, +Box_60);

      --  Auto-wire CSS live reload
      Adi.Window.Connect_Tick (W, Tick_Styles_CB'Unrestricted_Access);

      Adi.Window.Set_Root (W, +Root);
      return W;
   end Build;

   end Instance;

end Grid_Example_UI;
