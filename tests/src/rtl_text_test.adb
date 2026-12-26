pragma Ada_2022;

with Interfaces.C;           use Interfaces.C;
with Interfaces.C.Strings;
with Adi.App;
with Adi.Bidi;               use Adi.Bidi;
with Adi.Core;               use Adi.Core;
with Adi.CSS_Styles;         use Adi.CSS_Styles;
with Adi.Font;
with Adi.Image;
with Adi.SDL;
with Adi.SDL.TTF;            use Adi.SDL.TTF;
with Adi.SDL.TTF.TextEngine; use Adi.SDL.TTF.TextEngine;
with Adi.Widget;             use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Button;
with Adi.Widget.Button.Switch;
with Adi.Widget.Label;
with Adi.Widget_Styles;      use Adi.Widget_Styles;
with Test_Support;           use Test_Support;

--  Right-to-left text without bidi reordering: Adi.Bidi's classes and
--  run directions, SDL_ttf shaping a run in the direction it is given
--  (with the vendored Noto Hebrew and Arabic faces), and widgets that
--  honour `direction`.
procedure Rtl_Text_Test is

   A : Adi.App.App;

   type Code_Points is array (Positive range <>) of Natural;

   --  Codes in UTF-8.
   function U (Codes : Code_Points) return String is
      function Enc (C : Natural) return String is
        (if C < 16#80# then [Character'Val (C)]
         elsif C < 16#800# then
           [Character'Val (16#C0# + C / 64), Character'Val (16#80# + C mod 64)]
         else
           [Character'Val (16#E0# + C / 4096), Character'Val (16#80# + (C / 64) mod 64),
            Character'Val (16#80# + C mod 64)]);
   begin
      if Codes'Length = 0 then
         return "";
      end if;
      return Enc (Codes (Codes'First)) & U (Codes (Codes'First + 1 .. Codes'Last));
   end U;

   use type Adi.Widget.Box.Box_Handle;
   use type Adi.Widget.Label.Label_Handle;
   use type Adi.Widget.Button.Switch.Switch_Handle;
   use type Adi.Widget.Button.Button_Handle;

   Hebrew : constant String := U ([16#5D0#, 16#5D1#, 16#5D2#]);      --  three letters, two bytes each
   Arabic_Beh : constant String := U ([16#628#]);
   Arabic_Word : constant String := U ([16#628#, 16#628#, 16#628#]);

   procedure Test_Classes is
   begin
      Section ("first strong character");
      Assert (First_Strong ("abc") = Strong_LTR, "Latin is left-to-right");
      Assert (First_Strong (Hebrew) = Strong_RTL, "Hebrew is right-to-left");
      Assert (First_Strong (U ([16#645#, 16#631#, 16#62D#, 16#628#, 16#627#])) = Strong_RTL, "Arabic is right-to-left");
      Assert (First_Strong ("12 (" & Hebrew & ") abc") = Strong_RTL,
              "digits and punctuation are passed over");
      Assert (First_Strong ("12, ()") = No_Strong, "digits and punctuation alone have none");
      Assert (First_Strong ("") = No_Strong, "empty text has none");
      Assert (First_Strong (U ([16#E9#, 16#61#])) = Strong_LTR, "Latin-1 letters are left-to-right");
      Assert (First_Strong (U ([16#3A9#, 16#5DE#])) = Strong_LTR, "Greek is left-to-right");
      Assert (First_Strong (U ([16#663#, 16#664#, 16#628#])) = Strong_RTL, "Arabic-Indic digits are not strong");
      Assert (First_Strong ([Character'Val (16#FF#), Character'Val (16#C3#)] & Hebrew)
                = Strong_RTL,
              "invalid UTF-8 is neutral");
      Assert (First_Strong (U ([16#2014#]) & Hebrew) = Strong_RTL, "general punctuation is neutral");
      Assert (Is_RTL (16#200F#) and then Is_LTR (16#200E#), "RLM and LRM are strong");
      Assert (Is_RTL (16#07C0#) and then Is_RTL (16#0710#) and then Is_RTL (16#0780#),
              "NKo, Syriac and Thaana are right-to-left");
      Assert (not Is_LTR (16#0301#) and then not Is_LTR (16#1AB0#)
                and then not Is_LTR (16#1DC0#) and then not Is_LTR (16#20D0#)
                and then not Is_LTR (16#FE20#),
              "combining marks are not strong");
      Assert (Is_LTR (16#AA#) and then Is_LTR (16#B5#) and then Is_LTR (16#BA#),
              "the Latin-1 ordinals and micro sign are left-to-right");
      Assert ((for all C of Code_Points'[16#600#, 16#605#, 16#8E2#, 16#60C#, 16#FD3E#, 16#FD3F#]
                 => not Is_RTL (C) and then not Is_LTR (C)),
              "Arabic number signs and separators and the ornate parentheses are not strong");
      Assert (Is_RTL (16#5D0#) and then Is_RTL (16#627#) and then Is_RTL (16#FB50#),
              "Hebrew, Arabic and presentation forms are right-to-left");
      --  Bytes that are not UTF-8 stand for no character; were they read
      --  as their code points, each would be strong.
      Assert (First_Strong ([Character'Val (16#E0#), Character'Val (16#80#), Character'Val (16#80#)])
                = No_Strong,
              "an overlong three-byte form is neutral");
      Assert (First_Strong ([Character'Val (16#F0#), Character'Val (16#80#),
                             Character'Val (16#80#), Character'Val (16#80#)]) = No_Strong,
              "an overlong four-byte form is neutral");
      Assert (First_Strong ([Character'Val (16#ED#), Character'Val (16#A0#), Character'Val (16#80#)])
                = No_Strong,
              "a surrogate is neutral");
      Assert (First_Strong ([Character'Val (16#F4#), Character'Val (16#90#),
                             Character'Val (16#80#), Character'Val (16#80#)]) = No_Strong,
              "past U+10FFFF is neutral");
      Assert (First_Strong ([Character'Val (16#F0#), Character'Val (16#90#),
                             Character'Val (16#A0#), Character'Val (16#80#)]) = Strong_RTL,
              "a valid four-byte form decodes (U+10800, right-to-left)");
      Assert (First_Strong ([Character'Val (16#E0#), Character'Val (16#A0#), Character'Val (16#80#)])
                = Strong_RTL,
              "a valid three-byte form decodes (U+0800, Samaritan)");

      Section ("shaping direction of a run");
      Assert (Shaping_Direction (Hebrew, Dir_LTR) = Shape_Default,
              "ltr leaves every run to the shaper");
      Assert (Shaping_Direction ("abc", Dir_RTL) = Shape_LTR,
              "an ltr word in rtl keeps its order");
      Assert (Shaping_Direction (Hebrew, Dir_RTL) = Shape_RTL, "Hebrew in rtl");
      Assert (Shaping_Direction ("2024", Dir_RTL) = Shape_LTR,
              "digits in rtl keep their order");
      Assert (Shaping_Direction ("(", Dir_RTL) = Shape_RTL,
              "punctuation alone takes the rtl box's direction");
      Assert (Shaping_Direction ("abc", Dir_RTL, Bidi_Override) = Shape_RTL
                and then Shaping_Direction ("abc", Dir_RTL, Bidi_Isolate_Override) = Shape_RTL,
              "an override shapes in its direction whatever the run holds");
      Assert (Shaping_Direction (Hebrew, Dir_LTR, Bidi_Override) = Shape_LTR,
              "an ltr override shapes Hebrew left-to-right");
      Assert (Shaping_Direction ("abc", Dir_RTL, Bidi_Isolate) = Shape_LTR
                and then Shaping_Direction ("abc", Dir_RTL, Bidi_Embed) = Shape_LTR
                and then Shaping_Direction ("abc", Dir_RTL, Bidi_Plaintext) = Shape_LTR,
              "the other unicode-bidi values read as normal");
      Assert (Is_Shaped_RTL (Hebrew, Dir_LTR) and then not Is_Shaped_RTL ("abc", Dir_LTR)
                and then not Is_Shaped_RTL ("2024", Dir_RTL)
                and then Is_Shaped_RTL ("abc", Dir_RTL, Bidi_Override),
              "whether a run comes out right-to-left");

      Section ("text-align made physical");
      Assert (Physical_Align (Text_Start, Dir_RTL) = Text_Right
                and then Physical_Align (Text_End, Dir_RTL) = Text_Left
                and then Physical_Align (Text_Start, Dir_LTR) = Text_Left
                and then Physical_Align (Text_End, Dir_LTR) = Text_Right
                and then Physical_Align (Text_Left, Dir_RTL) = Text_Left
                and then Physical_Align (Text_Center, Dir_RTL) = Text_Center
                and then Physical_Align (Text_Justify, Dir_RTL) = Text_Justify,
              "start and end follow the direction");
   end Test_Classes;

   --  The x of the cluster holding byte Offset of T.
   function Cluster_X (T : TTF_Text_Access; Offset : Natural) return int is
      Sub : aliased TTF_SubString;
   begin
      if not Boolean (TTF_GetTextSubString (T, int (Offset), Sub'Access)) then
         return -1;
      end if;
      return Sub.rect.x;
   end Cluster_X;

   procedure Test_Shaping is
      Engine : constant TTF_TextEngine_Access := TTF_CreateSurfaceTextEngine;
      function Open (Path : String) return TTF_Font_Access is
         C : Interfaces.C.Strings.chars_ptr := Interfaces.C.Strings.New_String (Path);
         F : constant TTF_Font_Access := TTF_OpenFont (C, 24.0);
      begin
         Interfaces.C.Strings.Free (C);
         return F;
      end Open;

      He     : constant TTF_Font_Access := Open ("vendor/noto-rtl/NotoSansHebrew-Regular.ttf");
      Ar     : constant TTF_Font_Access := Open ("vendor/noto-rtl/NotoSansArabic-Regular.ttf");

      function Make (Font : TTF_Font_Access; Content : String) return TTF_Text_Access is
         C : Interfaces.C.Strings.chars_ptr := Interfaces.C.Strings.New_String (Content);
         T : constant TTF_Text_Access := TTF_CreateText (Engine, Font, C, Content'Length);
      begin
         Interfaces.C.Strings.Free (C);
         return T;
      end Make;

      function Width (Font : TTF_Font_Access; Content : String) return int is
         C    : Interfaces.C.Strings.chars_ptr := Interfaces.C.Strings.New_String (Content);
         W, H : aliased int := 0;
         Ok   : constant Adi.SDL.C_bool := TTF_GetStringSize (Font, C, Content'Length, W'Access, H'Access);
      begin
         Interfaces.C.Strings.Free (C);
         return (if Boolean (Ok) then W else -1);
      end Width;
   begin
      Section ("SDL_ttf shapes a run in the direction it is given");
      Assert (Engine /= null and then He /= null and then Ar /= null,
              "the surface engine and the vendored faces open");
      if Engine = null or else He = null or else Ar = null then
         return;
      end if;

      declare
         T : constant TTF_Text_Access := Make (He, Hebrew);
      begin
         Assert (Boolean (TTF_SetTextDirection (T, TTF_DIRECTION_RTL)),
                 "a text takes a direction of its own");
         Assert (TTF_GetTextDirection (T) = TTF_DIRECTION_RTL, "and reports it");
         Assert (Cluster_X (T, 0) > Cluster_X (T, 2)
                   and then Cluster_X (T, 2) > Cluster_X (T, 4),
                 "rtl: glyph x falls in logical order");
         Assert (Boolean (TTF_SetTextDirection (T, TTF_DIRECTION_LTR))
                   and then Cluster_X (T, 0) < Cluster_X (T, 2)
                   and then Cluster_X (T, 2) < Cluster_X (T, 4),
                 "forced ltr: glyph x rises in logical order");
         Assert (Boolean (TTF_SetTextDirection (T, TTF_DIRECTION_INVALID))
                   and then Cluster_X (T, 0) > Cluster_X (T, 2),
                 "left to the shaper, Hebrew is guessed right-to-left");
         TTF_DestroyText (T);
      end;

      declare
         T : constant TTF_Text_Access := Make (Ar, U ([16#645#, 16#631#, 16#62D#, 16#628#, 16#627#]));
      begin
         Assert (Boolean (TTF_SetTextDirection (T, TTF_DIRECTION_RTL))
                   and then Cluster_X (T, 0) > Cluster_X (T, 8),
                 "Arabic in rtl: the first letter rightmost");
         TTF_DestroyText (T);
      end;

      --  Joined, a letter takes its initial, medial and final forms,
      --  narrower than three isolated ones.
      Assert (Width (Ar, Arabic_Word) > 0
                and then Width (Ar, Arabic_Word) < 3 * Width (Ar, Arabic_Beh),
              "Arabic letters join");

      --  A text's direction is its own: the shared face is untouched.
      declare
         T1 : constant TTF_Text_Access := Make (He, Hebrew);
         T2 : constant TTF_Text_Access := Make (He, Hebrew);
      begin
         Assert (Boolean (TTF_SetTextDirection (T1, TTF_DIRECTION_LTR))
                   and then TTF_GetTextDirection (T2) /= TTF_DIRECTION_LTR,
                 "one text's direction leaves another on the same face alone");
         TTF_DestroyText (T1);
         TTF_DestroyText (T2);
      end;

      TTF_CloseFont (He);
      TTF_CloseFont (Ar);
      TTF_DestroySurfaceTextEngine (Engine);
   end Test_Shaping;

   function Parts (Rules : Style_Rules) return Part_Style_Array is
     [Main_Part => (Style => From (Rules).Build, Enabled => True), others => <>];

   procedure Test_Spaces is
      Face  : constant Font_Handle := Adi.Font.Load ("vendor/noto-rtl/NotoSansHebrew-Regular.ttf");
      Attrs : Adi.Font.Font_Attributes :=
        Adi.Font.Make_Attributes
          (Face, 24.0, Default_Font_Weight, Default_Font_Style, Default_Text_Decoration);

      function Guessed (S : String) return Pixel_Type is
        (Adi.Font.Measure_Text (Attrs, S).Width);
      function As_RTL (S : String) return Pixel_Type is
        (Adi.Font.Measure_Text (Attrs, S, RTL => True).Width);

      Space : Pixel_Type := Guessed (" ");

      --  Text is Hebrew and Spaces spaces: whole pixels of the sum.
      procedure Check (Text : String; Spaces : Positive; Name : String) is
      begin
         Assert (abs (Guessed (Text) - Guessed (Hebrew) - Pixel_Type (Spaces) * Space) <= 1.0
                   and then As_RTL (Text) = Guessed (Text),
                 Name);
      end Check;
   begin
      Section ("the spaces of a right-to-left run are measured");
      Assert (Space > 2.0 and then As_RTL (" ") = Space, "a lone space");
      Check (" " & Hebrew, 1, "a leading space");
      Check ("  " & Hebrew, 2, "two of them");
      Check (Hebrew & " ", 1, "a trailing space");
      Check (" " & Hebrew & " ", 2, "one at each end");
      Check (U ([16#A0#]) & Hebrew, 1, "a leading no-break space");
      Assert (abs (As_RTL (" abc 12 ") - Guessed (" abc 12 ")) <= 1.0, "Latin forced right-to-left");

      declare
         Tall : Adi.Font.Font_Attributes := Attrs;
      begin
         Tall.Line_Skip := 90;
         Assert (Adi.Font.Measure_Text (Tall, Hebrew).Height
                   = Adi.Font.Measure_Text (Tall, "abc").Height,
                 "a line skip leaves one line as tall in either direction");
      end;

      --  The face has no bold: SDL_ttf thickens it, and widens a space too.
      Attrs := Adi.Font.Make_Attributes
        (Face, 24.0, Weight_Bold, Default_Font_Style, Default_Text_Decoration);
      Space := Guessed (" ");
      Check (" " & Hebrew, 1, "a leading space in a synthesized bold");
   end Test_Spaces;

   procedure Test_Label is
      Lbl : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("abc");
      W   : constant Widget_Handle := +Lbl;

      function Text_Offset return Pixel_Type is
      begin
         Set_Geometry (W, (0.0, 0.0, 300.0, 40.0));
         Layout (W);
         Build_Items (W);
         for I in 1 .. Item_Count (W) loop
            if Get_Item (W, I).Kind = Text_Item then
               return Get_Item (W, I).Text_Offset_X;
            end if;
         end loop;
         return -1.0;
      end Text_Offset;

      function Icon_X return Pixel_Type is
      begin
         for I in 1 .. Item_Count (W) loop
            if Get_Item (W, I).Kind = Image_Item then
               return Get_Item (W, I).Geometry.X;
            end if;
         end loop;
         return -1.0;
      end Icon_X;
   begin
      --  Text that does not wrap is placed by the label; wrapped text by
      --  SDL, within its wrap width (Adi.Font.Wrap_Alignment_For).
      Section ("a label's text and icon in rtl");
      Set_Part_Styles (W, Parts ((Width => Set (Size (Px (300.0))), Text_Wrap_Mode => Set (TWM_Nowrap), others => <>)));
      Assert (Text_Offset = 0.0, "ltr: the text at the left");

      Set_Part_Styles (W, Parts ((Width => Set (Size (Px (300.0))), Text_Wrap_Mode => Set (TWM_Nowrap),
                                  Direction => Set (Dir_RTL), others => <>)));
      Assert (Text_Offset > 200.0, "rtl: start is the right");

      Set_Part_Styles (W, Parts ((Width => Set (Size (Px (300.0))), Text_Wrap_Mode => Set (TWM_Nowrap),
                                  Direction => Set (Dir_RTL),
                                  Text_Align => Set (Text_End), others => <>)));
      Assert (Text_Offset = 0.0, "rtl: end is the left");

      Set_Part_Styles (W, Parts ((Width => Set (Size (Px (300.0))), Text_Wrap_Mode => Set (TWM_Nowrap),
                                  Text_Align => Set (Text_End), others => <>)));
      Assert (Text_Offset > 200.0, "ltr: end is the right");

      Adi.Widget.Label.Set_Icon (Lbl, Keep (Adi.Image.Create_Empty));
      Set_Part_Styles (W, Parts ((Width => Set (Size (Px (300.0))), Text_Wrap_Mode => Set (TWM_Nowrap), others => <>)));
      declare
         Unused : constant Pixel_Type := Text_Offset;
      begin
         Assert (Icon_X < 10.0, "ltr: the icon before the text, at the left");
      end;
      Set_Part_Styles (W, Parts ((Width => Set (Size (Px (300.0))), Text_Wrap_Mode => Set (TWM_Nowrap),
                                  Direction => Set (Dir_RTL), others => <>)));
      declare
         Unused : constant Pixel_Type := Text_Offset;
      begin
         Assert (Icon_X > 250.0, "rtl: the icon before the text, at the right");
      end;
   end Test_Label;

   procedure Test_Switch is
      S : constant Adi.Widget.Button.Switch.Switch_Handle :=
        Adi.Widget.Button.Switch.Create_Handle (Checked => True);
      W : constant Widget_Handle := +S;

      function Knob_X return Pixel_Type is
      begin
         Set_Geometry (W, (0.0, 0.0, 60.0, 20.0));
         Layout (W);
         Build_Items (W);
         return Get_Item (W, 2).Geometry.X;
      end Knob_X;
   begin
      Section ("a switch in rtl");
      Assert (Knob_X > 30.0, "ltr: on is at the right");
      Set_Part_Styles (W, Parts ((Direction => Set (Dir_RTL), others => <>)));
      Assert (Knob_X < 30.0, "rtl: on is at the left");
   end Test_Switch;

   --  A widget whose rules name no direction takes its parent widget's,
   --  read when a layout resolves the tree from its root down.
   procedure Test_Tree is
      Root  : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Inner : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Lbl   : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("one");
      Btn   : constant Widget_Handle := +Adi.Widget.Button.Create_Handle ("two");
      Own   : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("three");
      Loose : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("four");

      function Dir (W : Widget_Handle; P : Part_Kind := Main_Part) return Direction_Value is
        (Get_Resolved_Part_Style (W, P).Direction);

      procedure Lay_Out is
      begin
         Set_Geometry (Root, (0.0, 0.0, 400.0, 40.0));
         Layout (Root);
      end Lay_Out;
   begin
      Section ("direction descends the widget tree");
      Add_Child (Root, Inner);
      Add_Child (Inner, Lbl);
      Add_Child (Inner, Btn);
      Add_Child (Inner, Own);
      Set_Part_Styles (Own, Parts ((Direction => Set (Dir_LTR), others => <>)));
      Set_Part_Styles (Inner, Parts ((Display => Set (Flex), Flex_Direction => Set (Row),
                                      others => <>)));
      Lay_Out;
      Assert (Dir (Lbl) = Dir_LTR and then Dir (Btn) = Dir_LTR, "ltr while nothing says rtl");

      Set_Part_Styles (Root, Parts ((Display => Set (Flex), Flex_Direction => Set (Row),
                                     Direction => Set (Dir_RTL), others => <>)));
      Lay_Out;
      Assert (Dir (Root) = Dir_RTL, "the root's own rtl");
      Assert (Dir (Inner) = Dir_RTL, "a child box takes it");
      Assert (Dir (Lbl) = Dir_RTL and then Dir (Lbl, Label_Part) = Dir_RTL,
              "a grandchild label takes it, parts too");
      Assert (Dir (Btn) = Dir_RTL, "a button takes it");
      Assert (Dir (Own) = Dir_LTR, "a widget's own direction wins");
      Assert (Dir (Loose) = Dir_LTR, "a widget outside the tree stays ltr");
      Assert (Get_Geometry (Lbl).X > Get_Geometry (Btn).X,
              "the inherited rtl lays the child box's row out from the right");

      Remove_Child (Inner, Lbl);
      Assert (Dir (Lbl) = Dir_LTR, "removed, it is ltr");
      Add_Child (Inner, Lbl);
      Lay_Out;
      Assert (Dir (Lbl) = Dir_RTL, "added again, it takes it again");

      Set_Part_Styles (Root, Parts ((Direction => Set (Dir_LTR), others => <>)));
      Lay_Out;
      Assert (Dir (Btn) = Dir_LTR, "the root back to ltr reaches its descendants");
   end Test_Tree;

   --  A label laid out once keeps its geometry when an ancestor's
   --  direction changes; its icon and text still move.
   procedure Test_Tree_Relayout is
      Root  : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Inner : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Other : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Lbl   : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("abc");
      L     : constant Widget_Handle := +Lbl;

      Column_Rules : constant Style_Rules :=
        (Display => Set (Flex), Flex_Direction => Set (Column),
         Align_Items => Set (Stretch), others => <>);

      function Column_With (D : Direction_Value) return Part_Style_Array is
      begin
         return Parts ((Display => Set (Flex), Flex_Direction => Set (Column),
                        Align_Items => Set (Stretch), Direction => Set (D),
                        others => <>));
      end Column_With;

      Icon_X, Offset : Pixel_Type;

      procedure Frame (Top : Widget_Handle) is
      begin
         Set_Geometry (Top, (0.0, 0.0, 300.0, 200.0));
         Layout (Top);
         Build_Items (L);
         Icon_X := -1.0;
         Offset := -1.0;
         for I in 1 .. Item_Count (L) loop
            case Get_Item (L, I).Kind is
               when Image_Item => Icon_X := Get_Item (L, I).Geometry.X;
               when Text_Item  => Offset := Get_Item (L, I).Text_Offset_X;
               when others     => null;
            end case;
         end loop;
      end Frame;
   begin
      Section ("an ancestor's direction relays a label out");
      Adi.Widget.Label.Set_Icon (Lbl, Keep (Adi.Image.Create_Empty));
      Set_Part_Styles (L, Parts ((Text_Wrap_Mode => Set (TWM_Nowrap), others => <>)));
      Set_Part_Styles (Root, Parts (Column_Rules));
      Set_Part_Styles (Inner, Parts (Column_Rules));
      Add_Child (Root, Inner);
      Add_Child (Inner, L);

      Frame (Root);
      Assert (Icon_X < 10.0 and then Offset = 0.0, "ltr: the icon and the text at the left");

      Set_Part_Styles (Root, Column_With (Dir_RTL));
      Frame (Root);
      Assert (Icon_X > 250.0, "the root made rtl: the icon at the right");
      Assert (Offset > 100.0, "and the text at the right of its slot");

      Set_Part_Styles (Root, Column_With (Dir_LTR));
      Frame (Root);
      Assert (Icon_X < 10.0 and then Offset = 0.0, "the root back to ltr: back at the left");

      Set_Part_Styles (Other, Column_With (Dir_RTL));
      Frame (Other);
      Remove_Child (Inner, L);
      Add_Child (Other, L);
      Frame (Other);
      Assert (Icon_X > 250.0 and then Offset > 100.0,
              "moved under an rtl box: the icon and text at the right");
   end Test_Tree_Relayout;

   --  A state that names a direction of its own is a layout change
   --  against what the widget takes from its parent.
   procedure Test_State_Direction is
      Root : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Lbl  : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("abc");
      Hover_LTR : constant Widget_Style :=
        From (Style_Rules'(others => <>))
          .On (When_State (State_Hovered), (Direction => Set (Dir_LTR), others => <>))
          .Build;

      procedure Frame is
      begin
         Set_Geometry (Root, (0.0, 0.0, 300.0, 40.0));
         Layout_Tree (Root);
      end Frame;
   begin
      Section ("a state's direction against the inherited one");
      Add_Child (Root, Lbl);
      Set_Part_Styles (Lbl, [Main_Part => (Style => Hover_LTR, Enabled => True), others => <>]);

      Set_Part_Styles (Root, Parts ((Direction => Set (Dir_LTR), others => <>)));
      Frame;
      Set_Hovered (Lbl, True);
      Assert (not Is_Layout_Dirty (Lbl), "ltr under ltr: hovering changes no layout");
      Set_Hovered (Lbl, False);

      Set_Part_Styles (Root, Parts ((Direction => Set (Dir_RTL), others => <>)));
      Frame;
      Assert (Get_Resolved_Part_Style (Lbl, Main_Part).Direction = Dir_RTL, "it takes rtl");
      Assert (not Is_Layout_Dirty (Lbl), "laid out");
      Set_Hovered (Lbl, True);
      Assert (Is_Layout_Dirty (Lbl), "ltr on hover under rtl is a layout change");
      Assert (Get_Resolved_Part_Style (Lbl, Main_Part).Direction = Dir_LTR, "and hovered it is ltr");
   end Test_State_Direction;

   procedure Test_Box_Row is
      Bar : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      L1  : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("one");
      L2  : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("two");
   begin
      Section ("a box row in rtl");
      Add_Child (Bar, L1);
      Add_Child (Bar, L2);
      Set_Part_Styles (Bar, Parts ((Display => Set (Flex), Flex_Direction => Set (Row),
                                    Direction => Set (Dir_RTL), others => <>)));
      Set_Geometry (Bar, (0.0, 0.0, 400.0, 40.0));
      Layout (Bar);
      Assert (Get_Geometry (L1).X > Get_Geometry (L2).X,
              "the first child is rightmost");
      Assert (abs (Get_Geometry (L1).X + Get_Geometry (L1).Width - 400.0) < 0.5,
              "flex-start is the right edge");
   end Test_Box_Row;

begin
   A.Init;
   Start_Suite ("rtl_text_test");

   Test_Classes;
   Test_Shaping;
   Test_Spaces;
   Test_Label;
   Test_Switch;
   Test_Box_Row;
   Test_Tree;
   Test_Tree_Relayout;
   Test_State_Direction;

   Finish;
end Rtl_Text_Test;
