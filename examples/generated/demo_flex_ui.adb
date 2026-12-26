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
with Demo_Flex_Styles;

package body Demo_Flex_UI is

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
      Result := Merge_Metadata (Result, Demo_Flex_Styles.Root_Metadata);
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
        Adi.Window.Create_Window_Handle ("Flex Layout Reference", Adi.Window.Extent (Px (617.0), Px (617.0)));
      Label_1 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Flex Layout Reference");
      Box_1 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_2 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-direction");
      Label_3 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Which way the main axis runs, and from which end it starts.");
      Box_2 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_3 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_4 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row");
      Box_4 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_5 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_6 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_7 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_5 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_8 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-reverse");
      Box_6 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_9 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_10 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_11 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_7 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_12 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("column");
      Box_8 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_13 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_14 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Box_9 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_15 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("column-reverse");
      Box_10 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_16 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_17 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Box_11 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_18 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-grow");
      Label_19 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Free space is shared by grow factor: 1, 2, 1. The last item has grow 0 and keeps its 70px.");
      Box_12 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_13 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_14 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_15 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_16 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_17 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_20 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-shrink");
      Label_21 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Three 160px items in a 320px row. The red one has shrink 0 and keeps its width; the overflow comes off the other two.");
      Box_18 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_19 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_20 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_21 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_22 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_22 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("padding and borders do not shrink");
      Label_23 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Both items ask for 140px of content; the second also has a purple border of 40px on each side. Shrinking takes from the content alone, so the two green parts stay equally wide and the borders whole. Below, the item with width: 0 is still as wide as its borders, and the green one takes the rest.");
      Label_24 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-basis: 140px and 220px");
      Box_23 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_24 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_25 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_25 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("width: 0 with a 40px border on each side");
      Box_26 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_27 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_28 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_29 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_26 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-basis");
      Label_27 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Starting sizes of 40, 120 and 200px. Equal grow factors add the same amount to each, so the differences survive.");
      Box_30 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_31 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_32 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_33 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_34 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_28 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a percentage main size");
      Label_29 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Two spellings of the same thing: flex-basis: auto, the default, means use the main size property, so a percentage width resolves against the container exactly as flex-basis would. Both rows are the same declared width, and both take half of what its padding and border leave inside. Neither item can grow or shrink, so the fraction is where they stay.");
      Label_30 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("width: 50%");
      Box_35 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_31 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("half");
      Label_32 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-basis: 50%");
      Box_36 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_33 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("half");
      Box_37 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_34 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("calc() widths");
      Label_35 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Each tile takes a third of the row less its share of the two 6px gaps: width: calc((100% - 12px) / 3). Three fill a line exactly, flush with both edges at any window width; a plain third would be too wide for the gaps and wrap after two.");
      Box_38 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_36 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_37 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_38 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_39 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Label_40 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("5");
      Label_41 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("6");
      Box_39 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_42 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("justify-content");
      Label_43 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Where leftover main-axis space goes. In a reversed row flex-start is the right edge; left and right name the sides of the box whatever the direction.");
      Box_40 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_41 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_44 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-start");
      Box_42 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_43 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_44 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_45 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_46 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_45 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("center");
      Box_47 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_48 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_49 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_50 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_51 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_46 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-end");
      Box_52 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_53 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_54 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_55 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_56 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_57 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_47 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("space-between");
      Box_58 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_59 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_60 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_61 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_62 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_48 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("space-around");
      Box_63 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_64 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_65 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_66 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_67 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_49 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("space-evenly");
      Box_68 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_69 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_70 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_71 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_72 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_73 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_50 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-reverse, flex-start");
      Box_74 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_51 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_52 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_53 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_75 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_54 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-reverse, left");
      Box_76 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_55 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_56 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_57 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_77 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_58 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-reverse, right");
      Box_78 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_59 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_60 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_61 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_79 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_62 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("align-items");
      Label_63 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Cross-axis placement. The third item has no height of its own, so only stretch gives it one.");
      Box_80 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_81 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_64 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-start");
      Box_82 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_83 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_84 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_85 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_86 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_65 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("center");
      Box_87 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_88 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_89 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_90 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_91 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_66 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-end");
      Box_92 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_93 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_94 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_95 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_96 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_67 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("stretch");
      Box_97 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_98 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_99 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_100 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_101 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_68 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("min-size freeze and redistribution");
      Label_69 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("620px of flex-basis in a 480px row. The two red items are already at their min-width and can give up nothing, so the green ones absorb the whole overflow and the row still ends flush with its border. Sharing the overflow by basis alone would leave the red items' share unabsorbed and the row would spill past the right edge.");
      Box_102 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_103 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_104 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_105 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_106 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_107 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_70 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("freezing where there is room to spare");
      Label_71 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("The red items cannot flex, so their widths are settled before any space is shared out. The green one grows into what the row has left over them, not into the whole row. A floor reserves the room it needs and a cap gives back the room it denies, so both rows end flush with their border.");
      Label_72 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("two 90px floors");
      Box_108 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_109 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_110 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_111 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_73 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a 220px basis capped at 90px");
      Box_112 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_113 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_114 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_115 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_74 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a factor under one");
      Label_75 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("A flex factor is a fraction of the free space, not only a ratio between the items. Where the factors on a line do not reach one between them they take that fraction and leave the rest of the row empty, which is why the same 0.5 fills half a row alone and all of it in company. The gap between the items is spent either way.");
      Label_76 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("one item at 0.5 — half the row");
      Box_116 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_117 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_77 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("one item at calc(1 / 3) — a third of the row");
      Box_118 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_119 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_78 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("two at 0.25 — a quarter each");
      Box_120 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_121 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_122 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_79 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("two at 0.5 — summing to one, the row is filled");
      Box_123 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_124 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_125 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_126 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_80 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("after a floor freezes");
      Label_81 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("The red item's floor takes more of the row than its factor was due, so it freezes and the rest is shared again. That share starts from each item's own basis, in the proportion of the factors: green begins at 160px and blue has three times the factor but nothing to begin with, so green stays the wider of the two. Below, the purple item's maximum is a ceiling rather than a target — with the floor above taking more than its share there is less to go round, and purple settles under its cap, level with the green beside it.");
      Label_82 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a floor, a basis of 160px, and three times the factor");
      Box_127 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_128 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_129 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_130 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_83 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a floor, a cap of 112px, and a plain share");
      Box_131 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_132 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_133 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_134 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_135 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_84 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-wrap");
      Label_85 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Four 40px tiles in a 170px row, aligned to the start of their line. nowrap keeps one line and lets it run past the border; wrap breaks where the next tile stops fitting; wrap-reverse builds the lines from the bottom up and takes the start of each line with it, so the short tile drops instead of rising.");
      Box_136 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_137 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_86 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("nowrap");
      Box_138 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_87 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_88 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_89 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_90 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_139 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_91 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("wrap");
      Box_140 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_92 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_93 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_94 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_95 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_141 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_96 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("wrap-reverse");
      Box_142 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_97 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_98 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_99 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_100 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_143 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_101 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-flow");
      Label_102 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Direction and wrapping in one property, in either order. A column that wraps fills from the top and starts the next column beside it; align-content then places the columns across the box, and wrap-reverse starts them from the right.");
      Box_144 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_145 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_103 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("column wrap");
      Box_146 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_104 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_105 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_106 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_107 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_147 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_108 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("wrap-reverse column");
      Box_148 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_109 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_110 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_111 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_112 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_149 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_113 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("column wrap, space-evenly");
      Box_150 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_114 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_115 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_116 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_117 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_151 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_118 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("align-content");
      Label_119 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Where the lines sit once they are formed. Each row wraps into two lines and has cross-axis space left over; stretch is the only value that grows the lines themselves to take it up.");
      Box_152 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_153 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_120 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-start");
      Box_154 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_121 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_122 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_123 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_124 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_155 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_125 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("center");
      Box_156 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_126 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_127 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_128 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_129 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_157 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_130 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-end");
      Box_158 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_131 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_132 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_133 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_134 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_159 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_135 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("space-between");
      Box_160 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_136 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_137 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_138 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_139 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_161 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_140 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("space-around");
      Box_162 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_141 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_142 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_143 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_144 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_163 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_145 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("space-evenly");
      Box_164 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_146 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_147 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_148 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_149 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_165 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_150 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("stretch");
      Box_166 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_151 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_152 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_153 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_154 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_167 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_155 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("align-self");
      Label_156 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("One item stepping out of the row's align-items: flex-start. Item 2 takes its own value; the others stay where the container put them.");
      Box_168 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_169 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_157 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("center");
      Box_170 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_158 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_159 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_160 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_171 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_161 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-end");
      Box_172 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_162 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_163 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_164 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_173 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_165 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("stretch");
      Box_174 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_166 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_167 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_168 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_175 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_169 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-gap and column-gap");
      Label_170 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("The two axes are separate. In a wrapping row, column-gap sits between items on a line and row-gap sits between the lines; gap names both at once, rows first.");
      Box_176 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_177 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_171 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("row-gap: 24px");
      Box_178 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_172 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_173 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_174 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_175 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_179 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_176 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("column-gap: 24px");
      Box_180 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_177 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_178 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_179 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_180 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_181 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_181 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("gap: 24px 6px");
      Box_182 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_182 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_183 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_184 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_185 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_183 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_186 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("align-items across lines");
      Label_187 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Each line is as deep as its own deepest item, and alignment happens inside that line rather than across the whole box. The first line is 46px deep and the second 34px, so the shallow item on each lands at a different offset under the same value.");
      Box_184 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_185 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_188 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-start");
      Box_186 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_189 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_190 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_191 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_192 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_187 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_193 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("center");
      Box_188 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_194 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_195 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_196 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_197 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_189 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_198 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-end");
      Box_190 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_199 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_200 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_201 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_202 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_191 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_203 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("margins on items");
      Label_204 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("An item's margins are part of the room it takes: side margins push its neighbours apart, and on the cross axis the margin offsets it inside its line. Item 2 has 12px each side, item 3 a 14px top margin under align-items: flex-start.");
      Box_192 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_205 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_206 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_207 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_208 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_193 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_209 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("auto margins");
      Label_210 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("An auto margin takes the free space on its side before justify-content and align-items see it. On both axes it centres the item; on one side it pushes the item, and what follows, to the other end.");
      Box_194 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_195 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_211 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("margin: auto");
      Box_196 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_212 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Box_197 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_213 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2: margin-top: auto");
      Box_198 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_214 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_215 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_216 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_217 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3: margin-left: auto");
      Box_199 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_218 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_219 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_220 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Label_221 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("4");
      Box_200 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_222 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("absolute children");
      Label_223 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("position: absolute takes a child out of the line: it gets no room and no gap, and its insets count from its parent's content box. The badge hangs over its card's top right corner; the yellow strip is held 8px from the left and right and stretches with its card. The red item sits between 1 and 2 in the source, and they stand side by side as if it were not there. The green item is centred by its auto margins between four insets of 0; the purple one has no insets, so its container's justify-content and align-items place it.");
      Box_201 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_202 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_224 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("top and right: -8px");
      Box_203 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_204 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_225 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("9");
      Box_205 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_226 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("left, right and bottom: 8px");
      Box_206 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_207 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_208 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_209 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_227 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("right: 0, bottom: 0");
      Box_210 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_228 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_229 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("A");
      Label_230 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Box_211 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_231 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("inset: 0, margin: auto");
      Box_212 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_232 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_233 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("A");
      Box_213 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_234 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("no insets, both flex-end");
      Box_214 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_235 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("A");
      Box_215 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_236 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("flex-basis: auto, 0 and content");
      Label_237 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("In the first two 480px rows both items grow by 1. With auto each starts from its own width, so the longer label stays wider; with 0 they start from nothing and come out equal. In the third neither grows: both declare width: 160px, and the second, with flex-basis: content, starts from its text instead.");
      Label_238 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("auto");
      Box_216 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_239 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("short");
      Label_240 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a much longer label");
      Label_241 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("0");
      Box_217 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_242 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("short");
      Label_243 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a much longer label");
      Label_244 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("content, against width: 160px");
      Box_218 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_245 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("width 160px");
      Label_246 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("content");
      Box_219 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_247 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("the automatic minimum");
      Label_248 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("Two labels that will not wrap in a 200px row. Left to min-width: auto they cannot shrink below their text and the row overflows; with min-width: 0 and overflow: hidden they shrink to share the row and clip.");
      Box_220 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_221 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_249 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("min-width: auto");
      Box_222 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_250 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("no shrinking past this");
      Label_251 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("nor this one");
      Box_223 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_252 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("min-width: 0");
      Box_224 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_253 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("no shrinking past this");
      Label_254 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("nor this one");
      Box_225 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_255 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a column's main axis");
      Label_256 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("In a 150px column, grow shares out height rather than width, and justify-content spreads the items down the column. A max-height holds there as a max-width does in a row: the red item stops at 30px and the other takes the rest.");
      Box_226 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_227 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_257 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("grow 1, 2");
      Box_228 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_229 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_230 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_231 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_258 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("space-between");
      Box_232 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_259 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Label_260 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("2");
      Label_261 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
      Box_233 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_262 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("max-height: 30px on the red one");
      Box_234 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_235 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_236 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Box_237 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_263 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("nesting");
      Label_264 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("An item can be a flex container itself. The middle item is a column of two and grows to take the row's free space; its own children keep their 26px.");
      Box_238 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_265 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("1");
      Box_239 : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Label_266 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("a");
      Label_267 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("b");
      Label_268 : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("3");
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
         Demo_Flex_Styles.Register_Selectors (Source);
         Adi.CSS_Source.Set_Static_Metadata (Source, Static_Root_Metadata);

         Adi.CSS_Source.Set_Dynamic_Sources
           (Source,
            [Adi.CSS_Source.CSS_File ("css/demo_flex.css")],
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
         Class_Name => "demo tall dir-row");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_5,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_6,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_7,
         Tag_Name   => "label",
         Class_Name => "item");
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
         Class_Name => "demo tall dir-row-rev");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_9,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_10,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_11,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_7,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_12,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_8,
         Tag_Name   => "box",
         Class_Name => "demo tall dir-col");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_13,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_14,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_9,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_15,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_10,
         Tag_Name   => "box",
         Class_Name => "demo tall dir-col-rev");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_16,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_17,
         Tag_Name   => "label",
         Class_Name => "item");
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
         Class_Name => "demo short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_13,
         Tag_Name   => "box",
         Class_Name => "item bar grow-1");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_14,
         Tag_Name   => "box",
         Class_Name => "item bar grow-2");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_15,
         Tag_Name   => "box",
         Class_Name => "item bar grow-1");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_16,
         Tag_Name   => "box",
         Class_Name => "item bar grow-0");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_17,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_20,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_21,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_18,
         Tag_Name   => "box",
         Class_Name => "demo short w320");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_19,
         Tag_Name   => "box",
         Class_Name => "item bar shrink-yes");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_20,
         Tag_Name   => "box",
         Class_Name => "item bar shrink-no");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_21,
         Tag_Name   => "box",
         Class_Name => "item bar shrink-yes");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_22,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_22,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_23,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_24,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_23,
         Tag_Name   => "box",
         Class_Name => "demo short w320");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_24,
         Tag_Name   => "box",
         Class_Name => "item bar inner-140");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_25,
         Tag_Name   => "box",
         Class_Name => "item bar inner-140 bordered");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_25,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_26,
         Tag_Name   => "box",
         Class_Name => "demo short w320");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_27,
         Tag_Name   => "box",
         Class_Name => "item bar bordered zero-wide");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_28,
         Tag_Name   => "box",
         Class_Name => "item bar greedy");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_29,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_26,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_27,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_30,
         Tag_Name   => "box",
         Class_Name => "demo short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_31,
         Tag_Name   => "box",
         Class_Name => "item bar basis-40");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_32,
         Tag_Name   => "box",
         Class_Name => "item bar basis-120");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_33,
         Tag_Name   => "box",
         Class_Name => "item bar basis-200");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_34,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_28,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_29,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_30,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_35,
         Tag_Name   => "box",
         Class_Name => "demo short w300");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_31,
         Tag_Name   => "label",
         Class_Name => "item pct-width");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_32,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_36,
         Tag_Name   => "box",
         Class_Name => "demo short w300");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_33,
         Tag_Name   => "label",
         Class_Name => "item pct-basis");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_37,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_34,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_35,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_38,
         Tag_Name   => "box",
         Class_Name => "demo wrap");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_36,
         Tag_Name   => "label",
         Class_Name => "item third");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_37,
         Tag_Name   => "label",
         Class_Name => "item third");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_38,
         Tag_Name   => "label",
         Class_Name => "item third");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_39,
         Tag_Name   => "label",
         Class_Name => "item third");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_40,
         Tag_Name   => "label",
         Class_Name => "item third");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_41,
         Tag_Name   => "label",
         Class_Name => "item third");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_39,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_42,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_43,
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
         W          => +Label_44,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_42,
         Tag_Name   => "box",
         Class_Name => "demo short just-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_43,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_44,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_45,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_46,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_45,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_47,
         Tag_Name   => "box",
         Class_Name => "demo short just-center");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_48,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_49,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_50,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_51,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_46,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_52,
         Tag_Name   => "box",
         Class_Name => "demo short just-end");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_53,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_54,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_55,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_56,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_57,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_47,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_58,
         Tag_Name   => "box",
         Class_Name => "demo short just-between");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_59,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_60,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_61,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_62,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_48,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_63,
         Tag_Name   => "box",
         Class_Name => "demo short just-around");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_64,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_65,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_66,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_67,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_49,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_68,
         Tag_Name   => "box",
         Class_Name => "demo short just-evenly");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_69,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_70,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_71,
         Tag_Name   => "box",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_72,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_73,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_50,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_74,
         Tag_Name   => "box",
         Class_Name => "demo short dir-row-rev just-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_51,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_52,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_53,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_75,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_54,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_76,
         Tag_Name   => "box",
         Class_Name => "demo short dir-row-rev just-left");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_55,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_56,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_57,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_77,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_58,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_78,
         Tag_Name   => "box",
         Class_Name => "demo short dir-row-rev just-right");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_59,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_60,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_61,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_79,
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
         W          => +Box_80,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_81,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_64,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_82,
         Tag_Name   => "box",
         Class_Name => "demo tall align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_83,
         Tag_Name   => "box",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_84,
         Tag_Name   => "box",
         Class_Name => "item h40");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_85,
         Tag_Name   => "box",
         Class_Name => "item h-auto");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_86,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_65,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_87,
         Tag_Name   => "box",
         Class_Name => "demo tall align-center");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_88,
         Tag_Name   => "box",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_89,
         Tag_Name   => "box",
         Class_Name => "item h40");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_90,
         Tag_Name   => "box",
         Class_Name => "item h-auto");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_91,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_66,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_92,
         Tag_Name   => "box",
         Class_Name => "demo tall align-end");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_93,
         Tag_Name   => "box",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_94,
         Tag_Name   => "box",
         Class_Name => "item h40");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_95,
         Tag_Name   => "box",
         Class_Name => "item h-auto");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_96,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_67,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_97,
         Tag_Name   => "box",
         Class_Name => "demo tall align-stretch");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_98,
         Tag_Name   => "box",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_99,
         Tag_Name   => "box",
         Class_Name => "item h40");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_100,
         Tag_Name   => "box",
         Class_Name => "item h-auto");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_101,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_68,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_69,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_102,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_103,
         Tag_Name   => "box",
         Class_Name => "item bar pinned");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_104,
         Tag_Name   => "box",
         Class_Name => "item bar elastic");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_105,
         Tag_Name   => "box",
         Class_Name => "item bar pinned");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_106,
         Tag_Name   => "box",
         Class_Name => "item bar elastic");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_107,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_70,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_71,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_72,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_108,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_109,
         Tag_Name   => "box",
         Class_Name => "item bar rigid");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_110,
         Tag_Name   => "box",
         Class_Name => "item bar rigid");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_111,
         Tag_Name   => "box",
         Class_Name => "item bar greedy");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_73,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_112,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_113,
         Tag_Name   => "box",
         Class_Name => "item bar capped");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_114,
         Tag_Name   => "box",
         Class_Name => "item bar greedy");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_115,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_74,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_75,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_76,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_116,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_117,
         Tag_Name   => "box",
         Class_Name => "item bar frac-half");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_77,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_118,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_119,
         Tag_Name   => "box",
         Class_Name => "item bar frac-third");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_78,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_120,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_121,
         Tag_Name   => "box",
         Class_Name => "item bar frac-quarter");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_122,
         Tag_Name   => "box",
         Class_Name => "item bar frac-quarter");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_79,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_123,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_124,
         Tag_Name   => "box",
         Class_Name => "item bar frac-half");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_125,
         Tag_Name   => "box",
         Class_Name => "item bar frac-half");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_126,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_80,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_81,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_82,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_127,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_128,
         Tag_Name   => "box",
         Class_Name => "item bar floored-wide");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_129,
         Tag_Name   => "box",
         Class_Name => "item bar based");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_130,
         Tag_Name   => "box",
         Class_Name => "item bar triple");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_83,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_131,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_132,
         Tag_Name   => "box",
         Class_Name => "item bar floored-wide");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_133,
         Tag_Name   => "box",
         Class_Name => "item bar ceiling");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_134,
         Tag_Name   => "box",
         Class_Name => "item bar plain-grow");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_135,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_84,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_85,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_136,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_137,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_86,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_138,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 nowrap align-start-items");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_87,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_88,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_89,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_90,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_139,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_91,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_140,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-start align-start-items");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_92,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_93,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_94,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_95,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_141,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_96,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_142,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap-reverse ac-start align-start-items");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_97,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_98,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_99,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_100,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_143,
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
         W          => +Box_144,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_145,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_103,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_146,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 flow-col-wrap ac-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_104,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_105,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_106,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_107,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_147,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_108,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_148,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 flow-col-reverse ac-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_109,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_110,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_111,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_112,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_149,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_113,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_150,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 flow-col-wrap ac-evenly");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_114,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_115,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_116,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_117,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_151,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_118,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_119,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_152,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_153,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_120,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_154,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_121,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_122,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_123,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_124,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_155,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_125,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_156,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-center");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_126,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_127,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_128,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_129,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_157,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_130,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_158,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-end");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_131,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_132,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_133,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_134,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_159,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_135,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_160,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-between");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_136,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_137,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_138,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_139,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_161,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_140,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_162,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-around");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_141,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_142,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_143,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_144,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_163,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_145,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_164,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-evenly");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_146,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_147,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_148,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_149,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_165,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_150,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_166,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-stretch");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_151,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_152,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_153,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_154,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_167,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_155,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_156,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_168,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_169,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_157,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_170,
         Tag_Name   => "box",
         Class_Name => "demo tall align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_158,
         Tag_Name   => "label",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_159,
         Tag_Name   => "label",
         Class_Name => "item h20 self-center");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_160,
         Tag_Name   => "label",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_171,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_161,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_172,
         Tag_Name   => "box",
         Class_Name => "demo tall align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_162,
         Tag_Name   => "label",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_163,
         Tag_Name   => "label",
         Class_Name => "item h20 self-end");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_164,
         Tag_Name   => "label",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_173,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_165,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_174,
         Tag_Name   => "box",
         Class_Name => "demo tall align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_166,
         Tag_Name   => "label",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_167,
         Tag_Name   => "label",
         Class_Name => "item self-stretch");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_168,
         Tag_Name   => "label",
         Class_Name => "item h20");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_175,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_169,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_170,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_176,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_177,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_171,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_178,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-start gap-row");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_172,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_173,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_174,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_175,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_179,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_176,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_180,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-start gap-column");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_177,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_178,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_179,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_180,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_181,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_181,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_182,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 wrap ac-start gap-both");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_182,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_183,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_184,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_185,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_183,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_186,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_187,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_184,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_185,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_188,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_186,
         Tag_Name   => "box",
         Class_Name => "demo h150 w110 wrap ac-start align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_189,
         Tag_Name   => "label",
         Class_Name => "item tile tile-deep");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_190,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_191,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_192,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_187,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_193,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_188,
         Tag_Name   => "box",
         Class_Name => "demo h150 w110 wrap ac-start align-center");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_194,
         Tag_Name   => "label",
         Class_Name => "item tile tile-deep");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_195,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_196,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_197,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_189,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_198,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_190,
         Tag_Name   => "box",
         Class_Name => "demo h150 w110 wrap ac-start align-end");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_199,
         Tag_Name   => "label",
         Class_Name => "item tile tile-deep");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_200,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_201,
         Tag_Name   => "label",
         Class_Name => "item tile");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_202,
         Tag_Name   => "label",
         Class_Name => "item tile tile-short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_191,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_203,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_204,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_192,
         Tag_Name   => "box",
         Class_Name => "demo tall align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_205,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_206,
         Tag_Name   => "label",
         Class_Name => "item m-side");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_207,
         Tag_Name   => "label",
         Class_Name => "item m-top");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_208,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_193,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_209,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_210,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_194,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_195,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_211,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_196,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_212,
         Tag_Name   => "label",
         Class_Name => "item m-auto");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_197,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_213,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_198,
         Tag_Name   => "box",
         Class_Name => "demo h120 w170 dir-col align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_214,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_215,
         Tag_Name   => "label",
         Class_Name => "item m-top-auto");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_216,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_217,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_199,
         Tag_Name   => "box",
         Class_Name => "demo short");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_218,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_219,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_220,
         Tag_Name   => "label",
         Class_Name => "item m-left-auto");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_221,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_200,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_222,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_223,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_201,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_202,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_224,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_203,
         Tag_Name   => "box",
         Class_Name => "demo tall align-stretch");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_204,
         Tag_Name   => "box",
         Class_Name => "item bar card");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_225,
         Tag_Name   => "label",
         Class_Name => "item badge");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_205,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_226,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_206,
         Tag_Name   => "box",
         Class_Name => "demo tall align-stretch");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_207,
         Tag_Name   => "box",
         Class_Name => "item bar card");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_208,
         Tag_Name   => "box",
         Class_Name => "item bar strip");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_209,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_227,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_210,
         Tag_Name   => "box",
         Class_Name => "demo tall align-start");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_228,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_229,
         Tag_Name   => "label",
         Class_Name => "item corner");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_230,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_211,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_231,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_212,
         Tag_Name   => "box",
         Class_Name => "demo tall");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_232,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_233,
         Tag_Name   => "label",
         Class_Name => "item centred");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_213,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_234,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_214,
         Tag_Name   => "box",
         Class_Name => "demo tall just-end align-end");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_235,
         Tag_Name   => "label",
         Class_Name => "item adrift");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_215,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_236,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_237,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_238,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_216,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_239,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar grow-even");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_240,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar grow-even");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_241,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_217,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_242,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar grow-even basis-zero");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_243,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar grow-even basis-zero");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_244,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_218,
         Tag_Name   => "box",
         Class_Name => "demo short w480");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_245,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar w160-item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_246,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar w160-item basis-content");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_219,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_247,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_248,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_220,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_221,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_249,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_222,
         Tag_Name   => "box",
         Class_Name => "demo short w200");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_250,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar nowrap-text");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_251,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar nowrap-text alt-item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_223,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_252,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_224,
         Tag_Name   => "box",
         Class_Name => "demo short w200");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_253,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar nowrap-text min-zero");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_254,
         Tag_Name   => "label",
         Class_Name => "item bar text-bar nowrap-text alt-item min-zero");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_225,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_255,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_256,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_226,
         Tag_Name   => "box",
         Class_Name => "cases");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_227,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_257,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_228,
         Tag_Name   => "box",
         Class_Name => "demo h150 dir-col align-stretch");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_229,
         Tag_Name   => "box",
         Class_Name => "item col-bar grow-1");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_230,
         Tag_Name   => "box",
         Class_Name => "item col-bar grow-2");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_231,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_258,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_232,
         Tag_Name   => "box",
         Class_Name => "demo h150 dir-col just-between");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_259,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_260,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_261,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_233,
         Tag_Name   => "box",
         Class_Name => "case");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_262,
         Tag_Name   => "label",
         Class_Name => "case-label");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_234,
         Tag_Name   => "box",
         Class_Name => "demo h150 dir-col align-stretch");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_235,
         Tag_Name   => "box",
         Class_Name => "item col-bar grow-1 low");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_236,
         Tag_Name   => "box",
         Class_Name => "item col-bar grow-1");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_237,
         Tag_Name   => "box",
         Class_Name => "section");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_263,
         Tag_Name   => "label",
         Class_Name => "caption");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_264,
         Tag_Name   => "label",
         Class_Name => "note");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_238,
         Tag_Name   => "box",
         Class_Name => "demo tall");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_265,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Box_239,
         Tag_Name   => "box",
         Class_Name => "item bar nested-col grow-1");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_266,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_267,
         Tag_Name   => "label",
         Class_Name => "item");
      Adi.CSS_Source.Bind_Selector_Set
        (Source     => Source,
         W          => +Label_268,
         Tag_Name   => "label",
         Class_Name => "item");

      --  Build hierarchy
      Adi.Widget.Add_Child (+Box_4, +Label_5);
      Adi.Widget.Add_Child (+Box_4, +Label_6);
      Adi.Widget.Add_Child (+Box_4, +Label_7);
      Adi.Widget.Add_Child (+Box_3, +Label_4);
      Adi.Widget.Add_Child (+Box_3, +Box_4);
      Adi.Widget.Add_Child (+Box_6, +Label_9);
      Adi.Widget.Add_Child (+Box_6, +Label_10);
      Adi.Widget.Add_Child (+Box_6, +Label_11);
      Adi.Widget.Add_Child (+Box_5, +Label_8);
      Adi.Widget.Add_Child (+Box_5, +Box_6);
      Adi.Widget.Add_Child (+Box_8, +Label_13);
      Adi.Widget.Add_Child (+Box_8, +Label_14);
      Adi.Widget.Add_Child (+Box_7, +Label_12);
      Adi.Widget.Add_Child (+Box_7, +Box_8);
      Adi.Widget.Add_Child (+Box_10, +Label_16);
      Adi.Widget.Add_Child (+Box_10, +Label_17);
      Adi.Widget.Add_Child (+Box_9, +Label_15);
      Adi.Widget.Add_Child (+Box_9, +Box_10);
      Adi.Widget.Add_Child (+Box_2, +Box_3);
      Adi.Widget.Add_Child (+Box_2, +Box_5);
      Adi.Widget.Add_Child (+Box_2, +Box_7);
      Adi.Widget.Add_Child (+Box_2, +Box_9);
      Adi.Widget.Add_Child (+Box_1, +Label_2);
      Adi.Widget.Add_Child (+Box_1, +Label_3);
      Adi.Widget.Add_Child (+Box_1, +Box_2);
      Adi.Widget.Add_Child (+Box_12, +Box_13);
      Adi.Widget.Add_Child (+Box_12, +Box_14);
      Adi.Widget.Add_Child (+Box_12, +Box_15);
      Adi.Widget.Add_Child (+Box_12, +Box_16);
      Adi.Widget.Add_Child (+Box_11, +Label_18);
      Adi.Widget.Add_Child (+Box_11, +Label_19);
      Adi.Widget.Add_Child (+Box_11, +Box_12);
      Adi.Widget.Add_Child (+Box_18, +Box_19);
      Adi.Widget.Add_Child (+Box_18, +Box_20);
      Adi.Widget.Add_Child (+Box_18, +Box_21);
      Adi.Widget.Add_Child (+Box_17, +Label_20);
      Adi.Widget.Add_Child (+Box_17, +Label_21);
      Adi.Widget.Add_Child (+Box_17, +Box_18);
      Adi.Widget.Add_Child (+Box_23, +Box_24);
      Adi.Widget.Add_Child (+Box_23, +Box_25);
      Adi.Widget.Add_Child (+Box_26, +Box_27);
      Adi.Widget.Add_Child (+Box_26, +Box_28);
      Adi.Widget.Add_Child (+Box_22, +Label_22);
      Adi.Widget.Add_Child (+Box_22, +Label_23);
      Adi.Widget.Add_Child (+Box_22, +Label_24);
      Adi.Widget.Add_Child (+Box_22, +Box_23);
      Adi.Widget.Add_Child (+Box_22, +Label_25);
      Adi.Widget.Add_Child (+Box_22, +Box_26);
      Adi.Widget.Add_Child (+Box_30, +Box_31);
      Adi.Widget.Add_Child (+Box_30, +Box_32);
      Adi.Widget.Add_Child (+Box_30, +Box_33);
      Adi.Widget.Add_Child (+Box_29, +Label_26);
      Adi.Widget.Add_Child (+Box_29, +Label_27);
      Adi.Widget.Add_Child (+Box_29, +Box_30);
      Adi.Widget.Add_Child (+Box_35, +Label_31);
      Adi.Widget.Add_Child (+Box_36, +Label_33);
      Adi.Widget.Add_Child (+Box_34, +Label_28);
      Adi.Widget.Add_Child (+Box_34, +Label_29);
      Adi.Widget.Add_Child (+Box_34, +Label_30);
      Adi.Widget.Add_Child (+Box_34, +Box_35);
      Adi.Widget.Add_Child (+Box_34, +Label_32);
      Adi.Widget.Add_Child (+Box_34, +Box_36);
      Adi.Widget.Add_Child (+Box_38, +Label_36);
      Adi.Widget.Add_Child (+Box_38, +Label_37);
      Adi.Widget.Add_Child (+Box_38, +Label_38);
      Adi.Widget.Add_Child (+Box_38, +Label_39);
      Adi.Widget.Add_Child (+Box_38, +Label_40);
      Adi.Widget.Add_Child (+Box_38, +Label_41);
      Adi.Widget.Add_Child (+Box_37, +Label_34);
      Adi.Widget.Add_Child (+Box_37, +Label_35);
      Adi.Widget.Add_Child (+Box_37, +Box_38);
      Adi.Widget.Add_Child (+Box_42, +Box_43);
      Adi.Widget.Add_Child (+Box_42, +Box_44);
      Adi.Widget.Add_Child (+Box_42, +Box_45);
      Adi.Widget.Add_Child (+Box_41, +Label_44);
      Adi.Widget.Add_Child (+Box_41, +Box_42);
      Adi.Widget.Add_Child (+Box_47, +Box_48);
      Adi.Widget.Add_Child (+Box_47, +Box_49);
      Adi.Widget.Add_Child (+Box_47, +Box_50);
      Adi.Widget.Add_Child (+Box_46, +Label_45);
      Adi.Widget.Add_Child (+Box_46, +Box_47);
      Adi.Widget.Add_Child (+Box_52, +Box_53);
      Adi.Widget.Add_Child (+Box_52, +Box_54);
      Adi.Widget.Add_Child (+Box_52, +Box_55);
      Adi.Widget.Add_Child (+Box_51, +Label_46);
      Adi.Widget.Add_Child (+Box_51, +Box_52);
      Adi.Widget.Add_Child (+Box_40, +Box_41);
      Adi.Widget.Add_Child (+Box_40, +Box_46);
      Adi.Widget.Add_Child (+Box_40, +Box_51);
      Adi.Widget.Add_Child (+Box_58, +Box_59);
      Adi.Widget.Add_Child (+Box_58, +Box_60);
      Adi.Widget.Add_Child (+Box_58, +Box_61);
      Adi.Widget.Add_Child (+Box_57, +Label_47);
      Adi.Widget.Add_Child (+Box_57, +Box_58);
      Adi.Widget.Add_Child (+Box_63, +Box_64);
      Adi.Widget.Add_Child (+Box_63, +Box_65);
      Adi.Widget.Add_Child (+Box_63, +Box_66);
      Adi.Widget.Add_Child (+Box_62, +Label_48);
      Adi.Widget.Add_Child (+Box_62, +Box_63);
      Adi.Widget.Add_Child (+Box_68, +Box_69);
      Adi.Widget.Add_Child (+Box_68, +Box_70);
      Adi.Widget.Add_Child (+Box_68, +Box_71);
      Adi.Widget.Add_Child (+Box_67, +Label_49);
      Adi.Widget.Add_Child (+Box_67, +Box_68);
      Adi.Widget.Add_Child (+Box_56, +Box_57);
      Adi.Widget.Add_Child (+Box_56, +Box_62);
      Adi.Widget.Add_Child (+Box_56, +Box_67);
      Adi.Widget.Add_Child (+Box_74, +Label_51);
      Adi.Widget.Add_Child (+Box_74, +Label_52);
      Adi.Widget.Add_Child (+Box_74, +Label_53);
      Adi.Widget.Add_Child (+Box_73, +Label_50);
      Adi.Widget.Add_Child (+Box_73, +Box_74);
      Adi.Widget.Add_Child (+Box_76, +Label_55);
      Adi.Widget.Add_Child (+Box_76, +Label_56);
      Adi.Widget.Add_Child (+Box_76, +Label_57);
      Adi.Widget.Add_Child (+Box_75, +Label_54);
      Adi.Widget.Add_Child (+Box_75, +Box_76);
      Adi.Widget.Add_Child (+Box_78, +Label_59);
      Adi.Widget.Add_Child (+Box_78, +Label_60);
      Adi.Widget.Add_Child (+Box_78, +Label_61);
      Adi.Widget.Add_Child (+Box_77, +Label_58);
      Adi.Widget.Add_Child (+Box_77, +Box_78);
      Adi.Widget.Add_Child (+Box_72, +Box_73);
      Adi.Widget.Add_Child (+Box_72, +Box_75);
      Adi.Widget.Add_Child (+Box_72, +Box_77);
      Adi.Widget.Add_Child (+Box_39, +Label_42);
      Adi.Widget.Add_Child (+Box_39, +Label_43);
      Adi.Widget.Add_Child (+Box_39, +Box_40);
      Adi.Widget.Add_Child (+Box_39, +Box_56);
      Adi.Widget.Add_Child (+Box_39, +Box_72);
      Adi.Widget.Add_Child (+Box_82, +Box_83);
      Adi.Widget.Add_Child (+Box_82, +Box_84);
      Adi.Widget.Add_Child (+Box_82, +Box_85);
      Adi.Widget.Add_Child (+Box_81, +Label_64);
      Adi.Widget.Add_Child (+Box_81, +Box_82);
      Adi.Widget.Add_Child (+Box_87, +Box_88);
      Adi.Widget.Add_Child (+Box_87, +Box_89);
      Adi.Widget.Add_Child (+Box_87, +Box_90);
      Adi.Widget.Add_Child (+Box_86, +Label_65);
      Adi.Widget.Add_Child (+Box_86, +Box_87);
      Adi.Widget.Add_Child (+Box_92, +Box_93);
      Adi.Widget.Add_Child (+Box_92, +Box_94);
      Adi.Widget.Add_Child (+Box_92, +Box_95);
      Adi.Widget.Add_Child (+Box_91, +Label_66);
      Adi.Widget.Add_Child (+Box_91, +Box_92);
      Adi.Widget.Add_Child (+Box_97, +Box_98);
      Adi.Widget.Add_Child (+Box_97, +Box_99);
      Adi.Widget.Add_Child (+Box_97, +Box_100);
      Adi.Widget.Add_Child (+Box_96, +Label_67);
      Adi.Widget.Add_Child (+Box_96, +Box_97);
      Adi.Widget.Add_Child (+Box_80, +Box_81);
      Adi.Widget.Add_Child (+Box_80, +Box_86);
      Adi.Widget.Add_Child (+Box_80, +Box_91);
      Adi.Widget.Add_Child (+Box_80, +Box_96);
      Adi.Widget.Add_Child (+Box_79, +Label_62);
      Adi.Widget.Add_Child (+Box_79, +Label_63);
      Adi.Widget.Add_Child (+Box_79, +Box_80);
      Adi.Widget.Add_Child (+Box_102, +Box_103);
      Adi.Widget.Add_Child (+Box_102, +Box_104);
      Adi.Widget.Add_Child (+Box_102, +Box_105);
      Adi.Widget.Add_Child (+Box_102, +Box_106);
      Adi.Widget.Add_Child (+Box_101, +Label_68);
      Adi.Widget.Add_Child (+Box_101, +Label_69);
      Adi.Widget.Add_Child (+Box_101, +Box_102);
      Adi.Widget.Add_Child (+Box_108, +Box_109);
      Adi.Widget.Add_Child (+Box_108, +Box_110);
      Adi.Widget.Add_Child (+Box_108, +Box_111);
      Adi.Widget.Add_Child (+Box_112, +Box_113);
      Adi.Widget.Add_Child (+Box_112, +Box_114);
      Adi.Widget.Add_Child (+Box_107, +Label_70);
      Adi.Widget.Add_Child (+Box_107, +Label_71);
      Adi.Widget.Add_Child (+Box_107, +Label_72);
      Adi.Widget.Add_Child (+Box_107, +Box_108);
      Adi.Widget.Add_Child (+Box_107, +Label_73);
      Adi.Widget.Add_Child (+Box_107, +Box_112);
      Adi.Widget.Add_Child (+Box_116, +Box_117);
      Adi.Widget.Add_Child (+Box_118, +Box_119);
      Adi.Widget.Add_Child (+Box_120, +Box_121);
      Adi.Widget.Add_Child (+Box_120, +Box_122);
      Adi.Widget.Add_Child (+Box_123, +Box_124);
      Adi.Widget.Add_Child (+Box_123, +Box_125);
      Adi.Widget.Add_Child (+Box_115, +Label_74);
      Adi.Widget.Add_Child (+Box_115, +Label_75);
      Adi.Widget.Add_Child (+Box_115, +Label_76);
      Adi.Widget.Add_Child (+Box_115, +Box_116);
      Adi.Widget.Add_Child (+Box_115, +Label_77);
      Adi.Widget.Add_Child (+Box_115, +Box_118);
      Adi.Widget.Add_Child (+Box_115, +Label_78);
      Adi.Widget.Add_Child (+Box_115, +Box_120);
      Adi.Widget.Add_Child (+Box_115, +Label_79);
      Adi.Widget.Add_Child (+Box_115, +Box_123);
      Adi.Widget.Add_Child (+Box_127, +Box_128);
      Adi.Widget.Add_Child (+Box_127, +Box_129);
      Adi.Widget.Add_Child (+Box_127, +Box_130);
      Adi.Widget.Add_Child (+Box_131, +Box_132);
      Adi.Widget.Add_Child (+Box_131, +Box_133);
      Adi.Widget.Add_Child (+Box_131, +Box_134);
      Adi.Widget.Add_Child (+Box_126, +Label_80);
      Adi.Widget.Add_Child (+Box_126, +Label_81);
      Adi.Widget.Add_Child (+Box_126, +Label_82);
      Adi.Widget.Add_Child (+Box_126, +Box_127);
      Adi.Widget.Add_Child (+Box_126, +Label_83);
      Adi.Widget.Add_Child (+Box_126, +Box_131);
      Adi.Widget.Add_Child (+Box_138, +Label_87);
      Adi.Widget.Add_Child (+Box_138, +Label_88);
      Adi.Widget.Add_Child (+Box_138, +Label_89);
      Adi.Widget.Add_Child (+Box_138, +Label_90);
      Adi.Widget.Add_Child (+Box_137, +Label_86);
      Adi.Widget.Add_Child (+Box_137, +Box_138);
      Adi.Widget.Add_Child (+Box_140, +Label_92);
      Adi.Widget.Add_Child (+Box_140, +Label_93);
      Adi.Widget.Add_Child (+Box_140, +Label_94);
      Adi.Widget.Add_Child (+Box_140, +Label_95);
      Adi.Widget.Add_Child (+Box_139, +Label_91);
      Adi.Widget.Add_Child (+Box_139, +Box_140);
      Adi.Widget.Add_Child (+Box_142, +Label_97);
      Adi.Widget.Add_Child (+Box_142, +Label_98);
      Adi.Widget.Add_Child (+Box_142, +Label_99);
      Adi.Widget.Add_Child (+Box_142, +Label_100);
      Adi.Widget.Add_Child (+Box_141, +Label_96);
      Adi.Widget.Add_Child (+Box_141, +Box_142);
      Adi.Widget.Add_Child (+Box_136, +Box_137);
      Adi.Widget.Add_Child (+Box_136, +Box_139);
      Adi.Widget.Add_Child (+Box_136, +Box_141);
      Adi.Widget.Add_Child (+Box_135, +Label_84);
      Adi.Widget.Add_Child (+Box_135, +Label_85);
      Adi.Widget.Add_Child (+Box_135, +Box_136);
      Adi.Widget.Add_Child (+Box_146, +Label_104);
      Adi.Widget.Add_Child (+Box_146, +Label_105);
      Adi.Widget.Add_Child (+Box_146, +Label_106);
      Adi.Widget.Add_Child (+Box_146, +Label_107);
      Adi.Widget.Add_Child (+Box_145, +Label_103);
      Adi.Widget.Add_Child (+Box_145, +Box_146);
      Adi.Widget.Add_Child (+Box_148, +Label_109);
      Adi.Widget.Add_Child (+Box_148, +Label_110);
      Adi.Widget.Add_Child (+Box_148, +Label_111);
      Adi.Widget.Add_Child (+Box_148, +Label_112);
      Adi.Widget.Add_Child (+Box_147, +Label_108);
      Adi.Widget.Add_Child (+Box_147, +Box_148);
      Adi.Widget.Add_Child (+Box_150, +Label_114);
      Adi.Widget.Add_Child (+Box_150, +Label_115);
      Adi.Widget.Add_Child (+Box_150, +Label_116);
      Adi.Widget.Add_Child (+Box_150, +Label_117);
      Adi.Widget.Add_Child (+Box_149, +Label_113);
      Adi.Widget.Add_Child (+Box_149, +Box_150);
      Adi.Widget.Add_Child (+Box_144, +Box_145);
      Adi.Widget.Add_Child (+Box_144, +Box_147);
      Adi.Widget.Add_Child (+Box_144, +Box_149);
      Adi.Widget.Add_Child (+Box_143, +Label_101);
      Adi.Widget.Add_Child (+Box_143, +Label_102);
      Adi.Widget.Add_Child (+Box_143, +Box_144);
      Adi.Widget.Add_Child (+Box_154, +Label_121);
      Adi.Widget.Add_Child (+Box_154, +Label_122);
      Adi.Widget.Add_Child (+Box_154, +Label_123);
      Adi.Widget.Add_Child (+Box_154, +Label_124);
      Adi.Widget.Add_Child (+Box_153, +Label_120);
      Adi.Widget.Add_Child (+Box_153, +Box_154);
      Adi.Widget.Add_Child (+Box_156, +Label_126);
      Adi.Widget.Add_Child (+Box_156, +Label_127);
      Adi.Widget.Add_Child (+Box_156, +Label_128);
      Adi.Widget.Add_Child (+Box_156, +Label_129);
      Adi.Widget.Add_Child (+Box_155, +Label_125);
      Adi.Widget.Add_Child (+Box_155, +Box_156);
      Adi.Widget.Add_Child (+Box_158, +Label_131);
      Adi.Widget.Add_Child (+Box_158, +Label_132);
      Adi.Widget.Add_Child (+Box_158, +Label_133);
      Adi.Widget.Add_Child (+Box_158, +Label_134);
      Adi.Widget.Add_Child (+Box_157, +Label_130);
      Adi.Widget.Add_Child (+Box_157, +Box_158);
      Adi.Widget.Add_Child (+Box_160, +Label_136);
      Adi.Widget.Add_Child (+Box_160, +Label_137);
      Adi.Widget.Add_Child (+Box_160, +Label_138);
      Adi.Widget.Add_Child (+Box_160, +Label_139);
      Adi.Widget.Add_Child (+Box_159, +Label_135);
      Adi.Widget.Add_Child (+Box_159, +Box_160);
      Adi.Widget.Add_Child (+Box_162, +Label_141);
      Adi.Widget.Add_Child (+Box_162, +Label_142);
      Adi.Widget.Add_Child (+Box_162, +Label_143);
      Adi.Widget.Add_Child (+Box_162, +Label_144);
      Adi.Widget.Add_Child (+Box_161, +Label_140);
      Adi.Widget.Add_Child (+Box_161, +Box_162);
      Adi.Widget.Add_Child (+Box_164, +Label_146);
      Adi.Widget.Add_Child (+Box_164, +Label_147);
      Adi.Widget.Add_Child (+Box_164, +Label_148);
      Adi.Widget.Add_Child (+Box_164, +Label_149);
      Adi.Widget.Add_Child (+Box_163, +Label_145);
      Adi.Widget.Add_Child (+Box_163, +Box_164);
      Adi.Widget.Add_Child (+Box_166, +Label_151);
      Adi.Widget.Add_Child (+Box_166, +Label_152);
      Adi.Widget.Add_Child (+Box_166, +Label_153);
      Adi.Widget.Add_Child (+Box_166, +Label_154);
      Adi.Widget.Add_Child (+Box_165, +Label_150);
      Adi.Widget.Add_Child (+Box_165, +Box_166);
      Adi.Widget.Add_Child (+Box_152, +Box_153);
      Adi.Widget.Add_Child (+Box_152, +Box_155);
      Adi.Widget.Add_Child (+Box_152, +Box_157);
      Adi.Widget.Add_Child (+Box_152, +Box_159);
      Adi.Widget.Add_Child (+Box_152, +Box_161);
      Adi.Widget.Add_Child (+Box_152, +Box_163);
      Adi.Widget.Add_Child (+Box_152, +Box_165);
      Adi.Widget.Add_Child (+Box_151, +Label_118);
      Adi.Widget.Add_Child (+Box_151, +Label_119);
      Adi.Widget.Add_Child (+Box_151, +Box_152);
      Adi.Widget.Add_Child (+Box_170, +Label_158);
      Adi.Widget.Add_Child (+Box_170, +Label_159);
      Adi.Widget.Add_Child (+Box_170, +Label_160);
      Adi.Widget.Add_Child (+Box_169, +Label_157);
      Adi.Widget.Add_Child (+Box_169, +Box_170);
      Adi.Widget.Add_Child (+Box_172, +Label_162);
      Adi.Widget.Add_Child (+Box_172, +Label_163);
      Adi.Widget.Add_Child (+Box_172, +Label_164);
      Adi.Widget.Add_Child (+Box_171, +Label_161);
      Adi.Widget.Add_Child (+Box_171, +Box_172);
      Adi.Widget.Add_Child (+Box_174, +Label_166);
      Adi.Widget.Add_Child (+Box_174, +Label_167);
      Adi.Widget.Add_Child (+Box_174, +Label_168);
      Adi.Widget.Add_Child (+Box_173, +Label_165);
      Adi.Widget.Add_Child (+Box_173, +Box_174);
      Adi.Widget.Add_Child (+Box_168, +Box_169);
      Adi.Widget.Add_Child (+Box_168, +Box_171);
      Adi.Widget.Add_Child (+Box_168, +Box_173);
      Adi.Widget.Add_Child (+Box_167, +Label_155);
      Adi.Widget.Add_Child (+Box_167, +Label_156);
      Adi.Widget.Add_Child (+Box_167, +Box_168);
      Adi.Widget.Add_Child (+Box_178, +Label_172);
      Adi.Widget.Add_Child (+Box_178, +Label_173);
      Adi.Widget.Add_Child (+Box_178, +Label_174);
      Adi.Widget.Add_Child (+Box_178, +Label_175);
      Adi.Widget.Add_Child (+Box_177, +Label_171);
      Adi.Widget.Add_Child (+Box_177, +Box_178);
      Adi.Widget.Add_Child (+Box_180, +Label_177);
      Adi.Widget.Add_Child (+Box_180, +Label_178);
      Adi.Widget.Add_Child (+Box_180, +Label_179);
      Adi.Widget.Add_Child (+Box_180, +Label_180);
      Adi.Widget.Add_Child (+Box_179, +Label_176);
      Adi.Widget.Add_Child (+Box_179, +Box_180);
      Adi.Widget.Add_Child (+Box_182, +Label_182);
      Adi.Widget.Add_Child (+Box_182, +Label_183);
      Adi.Widget.Add_Child (+Box_182, +Label_184);
      Adi.Widget.Add_Child (+Box_182, +Label_185);
      Adi.Widget.Add_Child (+Box_181, +Label_181);
      Adi.Widget.Add_Child (+Box_181, +Box_182);
      Adi.Widget.Add_Child (+Box_176, +Box_177);
      Adi.Widget.Add_Child (+Box_176, +Box_179);
      Adi.Widget.Add_Child (+Box_176, +Box_181);
      Adi.Widget.Add_Child (+Box_175, +Label_169);
      Adi.Widget.Add_Child (+Box_175, +Label_170);
      Adi.Widget.Add_Child (+Box_175, +Box_176);
      Adi.Widget.Add_Child (+Box_186, +Label_189);
      Adi.Widget.Add_Child (+Box_186, +Label_190);
      Adi.Widget.Add_Child (+Box_186, +Label_191);
      Adi.Widget.Add_Child (+Box_186, +Label_192);
      Adi.Widget.Add_Child (+Box_185, +Label_188);
      Adi.Widget.Add_Child (+Box_185, +Box_186);
      Adi.Widget.Add_Child (+Box_188, +Label_194);
      Adi.Widget.Add_Child (+Box_188, +Label_195);
      Adi.Widget.Add_Child (+Box_188, +Label_196);
      Adi.Widget.Add_Child (+Box_188, +Label_197);
      Adi.Widget.Add_Child (+Box_187, +Label_193);
      Adi.Widget.Add_Child (+Box_187, +Box_188);
      Adi.Widget.Add_Child (+Box_190, +Label_199);
      Adi.Widget.Add_Child (+Box_190, +Label_200);
      Adi.Widget.Add_Child (+Box_190, +Label_201);
      Adi.Widget.Add_Child (+Box_190, +Label_202);
      Adi.Widget.Add_Child (+Box_189, +Label_198);
      Adi.Widget.Add_Child (+Box_189, +Box_190);
      Adi.Widget.Add_Child (+Box_184, +Box_185);
      Adi.Widget.Add_Child (+Box_184, +Box_187);
      Adi.Widget.Add_Child (+Box_184, +Box_189);
      Adi.Widget.Add_Child (+Box_183, +Label_186);
      Adi.Widget.Add_Child (+Box_183, +Label_187);
      Adi.Widget.Add_Child (+Box_183, +Box_184);
      Adi.Widget.Add_Child (+Box_192, +Label_205);
      Adi.Widget.Add_Child (+Box_192, +Label_206);
      Adi.Widget.Add_Child (+Box_192, +Label_207);
      Adi.Widget.Add_Child (+Box_192, +Label_208);
      Adi.Widget.Add_Child (+Box_191, +Label_203);
      Adi.Widget.Add_Child (+Box_191, +Label_204);
      Adi.Widget.Add_Child (+Box_191, +Box_192);
      Adi.Widget.Add_Child (+Box_196, +Label_212);
      Adi.Widget.Add_Child (+Box_195, +Label_211);
      Adi.Widget.Add_Child (+Box_195, +Box_196);
      Adi.Widget.Add_Child (+Box_198, +Label_214);
      Adi.Widget.Add_Child (+Box_198, +Label_215);
      Adi.Widget.Add_Child (+Box_198, +Label_216);
      Adi.Widget.Add_Child (+Box_197, +Label_213);
      Adi.Widget.Add_Child (+Box_197, +Box_198);
      Adi.Widget.Add_Child (+Box_194, +Box_195);
      Adi.Widget.Add_Child (+Box_194, +Box_197);
      Adi.Widget.Add_Child (+Box_199, +Label_218);
      Adi.Widget.Add_Child (+Box_199, +Label_219);
      Adi.Widget.Add_Child (+Box_199, +Label_220);
      Adi.Widget.Add_Child (+Box_199, +Label_221);
      Adi.Widget.Add_Child (+Box_193, +Label_209);
      Adi.Widget.Add_Child (+Box_193, +Label_210);
      Adi.Widget.Add_Child (+Box_193, +Box_194);
      Adi.Widget.Add_Child (+Box_193, +Label_217);
      Adi.Widget.Add_Child (+Box_193, +Box_199);
      Adi.Widget.Add_Child (+Box_204, +Label_225);
      Adi.Widget.Add_Child (+Box_203, +Box_204);
      Adi.Widget.Add_Child (+Box_202, +Label_224);
      Adi.Widget.Add_Child (+Box_202, +Box_203);
      Adi.Widget.Add_Child (+Box_207, +Box_208);
      Adi.Widget.Add_Child (+Box_206, +Box_207);
      Adi.Widget.Add_Child (+Box_205, +Label_226);
      Adi.Widget.Add_Child (+Box_205, +Box_206);
      Adi.Widget.Add_Child (+Box_210, +Label_228);
      Adi.Widget.Add_Child (+Box_210, +Label_229);
      Adi.Widget.Add_Child (+Box_210, +Label_230);
      Adi.Widget.Add_Child (+Box_209, +Label_227);
      Adi.Widget.Add_Child (+Box_209, +Box_210);
      Adi.Widget.Add_Child (+Box_212, +Label_232);
      Adi.Widget.Add_Child (+Box_212, +Label_233);
      Adi.Widget.Add_Child (+Box_211, +Label_231);
      Adi.Widget.Add_Child (+Box_211, +Box_212);
      Adi.Widget.Add_Child (+Box_214, +Label_235);
      Adi.Widget.Add_Child (+Box_213, +Label_234);
      Adi.Widget.Add_Child (+Box_213, +Box_214);
      Adi.Widget.Add_Child (+Box_201, +Box_202);
      Adi.Widget.Add_Child (+Box_201, +Box_205);
      Adi.Widget.Add_Child (+Box_201, +Box_209);
      Adi.Widget.Add_Child (+Box_201, +Box_211);
      Adi.Widget.Add_Child (+Box_201, +Box_213);
      Adi.Widget.Add_Child (+Box_200, +Label_222);
      Adi.Widget.Add_Child (+Box_200, +Label_223);
      Adi.Widget.Add_Child (+Box_200, +Box_201);
      Adi.Widget.Add_Child (+Box_216, +Label_239);
      Adi.Widget.Add_Child (+Box_216, +Label_240);
      Adi.Widget.Add_Child (+Box_217, +Label_242);
      Adi.Widget.Add_Child (+Box_217, +Label_243);
      Adi.Widget.Add_Child (+Box_218, +Label_245);
      Adi.Widget.Add_Child (+Box_218, +Label_246);
      Adi.Widget.Add_Child (+Box_215, +Label_236);
      Adi.Widget.Add_Child (+Box_215, +Label_237);
      Adi.Widget.Add_Child (+Box_215, +Label_238);
      Adi.Widget.Add_Child (+Box_215, +Box_216);
      Adi.Widget.Add_Child (+Box_215, +Label_241);
      Adi.Widget.Add_Child (+Box_215, +Box_217);
      Adi.Widget.Add_Child (+Box_215, +Label_244);
      Adi.Widget.Add_Child (+Box_215, +Box_218);
      Adi.Widget.Add_Child (+Box_222, +Label_250);
      Adi.Widget.Add_Child (+Box_222, +Label_251);
      Adi.Widget.Add_Child (+Box_221, +Label_249);
      Adi.Widget.Add_Child (+Box_221, +Box_222);
      Adi.Widget.Add_Child (+Box_224, +Label_253);
      Adi.Widget.Add_Child (+Box_224, +Label_254);
      Adi.Widget.Add_Child (+Box_223, +Label_252);
      Adi.Widget.Add_Child (+Box_223, +Box_224);
      Adi.Widget.Add_Child (+Box_220, +Box_221);
      Adi.Widget.Add_Child (+Box_220, +Box_223);
      Adi.Widget.Add_Child (+Box_219, +Label_247);
      Adi.Widget.Add_Child (+Box_219, +Label_248);
      Adi.Widget.Add_Child (+Box_219, +Box_220);
      Adi.Widget.Add_Child (+Box_228, +Box_229);
      Adi.Widget.Add_Child (+Box_228, +Box_230);
      Adi.Widget.Add_Child (+Box_227, +Label_257);
      Adi.Widget.Add_Child (+Box_227, +Box_228);
      Adi.Widget.Add_Child (+Box_232, +Label_259);
      Adi.Widget.Add_Child (+Box_232, +Label_260);
      Adi.Widget.Add_Child (+Box_232, +Label_261);
      Adi.Widget.Add_Child (+Box_231, +Label_258);
      Adi.Widget.Add_Child (+Box_231, +Box_232);
      Adi.Widget.Add_Child (+Box_234, +Box_235);
      Adi.Widget.Add_Child (+Box_234, +Box_236);
      Adi.Widget.Add_Child (+Box_233, +Label_262);
      Adi.Widget.Add_Child (+Box_233, +Box_234);
      Adi.Widget.Add_Child (+Box_226, +Box_227);
      Adi.Widget.Add_Child (+Box_226, +Box_231);
      Adi.Widget.Add_Child (+Box_226, +Box_233);
      Adi.Widget.Add_Child (+Box_225, +Label_255);
      Adi.Widget.Add_Child (+Box_225, +Label_256);
      Adi.Widget.Add_Child (+Box_225, +Box_226);
      Adi.Widget.Add_Child (+Box_239, +Label_266);
      Adi.Widget.Add_Child (+Box_239, +Label_267);
      Adi.Widget.Add_Child (+Box_238, +Label_265);
      Adi.Widget.Add_Child (+Box_238, +Box_239);
      Adi.Widget.Add_Child (+Box_238, +Label_268);
      Adi.Widget.Add_Child (+Box_237, +Label_263);
      Adi.Widget.Add_Child (+Box_237, +Label_264);
      Adi.Widget.Add_Child (+Box_237, +Box_238);
      Adi.Widget.Add_Child (+Root, +Label_1);
      Adi.Widget.Add_Child (+Root, +Box_1);
      Adi.Widget.Add_Child (+Root, +Box_11);
      Adi.Widget.Add_Child (+Root, +Box_17);
      Adi.Widget.Add_Child (+Root, +Box_22);
      Adi.Widget.Add_Child (+Root, +Box_29);
      Adi.Widget.Add_Child (+Root, +Box_34);
      Adi.Widget.Add_Child (+Root, +Box_37);
      Adi.Widget.Add_Child (+Root, +Box_39);
      Adi.Widget.Add_Child (+Root, +Box_79);
      Adi.Widget.Add_Child (+Root, +Box_101);
      Adi.Widget.Add_Child (+Root, +Box_107);
      Adi.Widget.Add_Child (+Root, +Box_115);
      Adi.Widget.Add_Child (+Root, +Box_126);
      Adi.Widget.Add_Child (+Root, +Box_135);
      Adi.Widget.Add_Child (+Root, +Box_143);
      Adi.Widget.Add_Child (+Root, +Box_151);
      Adi.Widget.Add_Child (+Root, +Box_167);
      Adi.Widget.Add_Child (+Root, +Box_175);
      Adi.Widget.Add_Child (+Root, +Box_183);
      Adi.Widget.Add_Child (+Root, +Box_191);
      Adi.Widget.Add_Child (+Root, +Box_193);
      Adi.Widget.Add_Child (+Root, +Box_200);
      Adi.Widget.Add_Child (+Root, +Box_215);
      Adi.Widget.Add_Child (+Root, +Box_219);
      Adi.Widget.Add_Child (+Root, +Box_225);
      Adi.Widget.Add_Child (+Root, +Box_237);

      --  Auto-wire CSS live reload
      Adi.Window.Connect_Tick (W, Tick_Styles_CB'Unrestricted_Access);

      Adi.Window.Set_Root (W, +Root);
      return W;
   end Build;

   end Instance;

end Demo_Flex_UI;
