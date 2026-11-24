--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Adi.Bidi;
with Adi.Bidi.Algorithm;
with Adi.Bidi_Data;
with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;

package body Adi.Widget.Html_View.Bidi_Levels is

   procedure Prepare_Bidi
     (C : in out Layout_Context; Block : Positive; N : Node; Style : Resolved_Style)
   is
      Self : Html_View renames C.View.all;
      Flow : Flow_State renames C.Flow;
      Bidi_Nodes : Bidi_Node_Vectors.Vector renames C.Bidi_Nodes;
      Bidi_Store : Level_Byte_Vectors.Vector renames C.Bidi_Store;
      Bidi_Gate : Boolean renames C.Bidi_Gate;
      use Adi.Bidi.Algorithm;
      use type Adi.Bidi_Data.Bidi_Class;

      LRE_C : constant := 16#202A#;
      RLE_C : constant := 16#202B#;
      PDF_C : constant := 16#202C#;
      LRO_C : constant := 16#202D#;
      RLO_C : constant := 16#202E#;
      LRI_C : constant := 16#2066#;
      RLI_C : constant := 16#2067#;
      FSI_C : constant := 16#2068#;
      PDI_C : constant := 16#2069#;
      PS_C  : constant := 16#2029#;
      --  What a dropped byte stands for: a boundary neutral.
      None_C : constant := 16#200B#;

      Codes  : Code_Vectors.Vector;
      Parts  : Bidi_Part_Vectors.Vector;
      Frames : Bidi_Frame_Vectors.Vector;
      Starts : Node_Index_Vectors.Vector;
      Needs  : Boolean := Style.Direction = Dir_RTL;
      RTL    : constant Boolean := Style.Direction = Dir_RTL;
      Dir    : constant Paragraph_Direction :=
        (if Style.Unicode_Bidi = Bidi_Plaintext then Auto
         elsif RTL then Given_RTL else Given_LTR);
      --  An override on the block covers its content.
      Block_Override : constant Natural :=
        (if Style.Unicode_Bidi in Bidi_Override | Bidi_Isolate_Override
         then (if RTL then RLO_C else LRO_C) else 0);

      --  The block holds more than Max_Bidi_Block_Characters.
      Over : Boolean := False;

      procedure Add (C : Natural) is
      begin
         if Natural (Codes.Length) >= Max_Bidi_Block_Characters then
            Over := True;
            return;
         end if;
         Codes.Append (Adi.Bidi_Data.Code_Point (C));
         if C >= 16#80#
           and then Class_Of (Adi.Bidi_Data.Code_Point (C))
                      in Adi.Bidi_Data.R | Adi.Bidi_Data.AL | Adi.Bidi_Data.AN
                       | Adi.Bidi_Data.RLE | Adi.Bidi_Data.RLO | Adi.Bidi_Data.RLI
                       | Adi.Bidi_Data.FSI
         then
            Needs := True;
         end if;
      end Add;

      procedure Start_Paragraph is
      begin
         Starts.Append (Natural (Codes.Length) + 1);
         if Block_Override /= 0 then
            Add (Block_Override);
         end if;
         declare
            Count : Natural := (if Block_Override /= 0 then 1 else 0);
         begin
            for F in 2 .. Natural (Frames.Length) loop
               declare
                  Fr   : Bidi_Frame renames Frames.Reference (F).Element.all;
                  Need : constant Natural :=
                    (if Fr.Open_1 = 0 then 0 elsif Fr.Open_2 = 0 then 1 else 2);
               begin
                  Fr.Opened := Need > 0 and then Count + Need <= Max_Bidi_Reopened;
                  if Fr.Opened then
                     Add (Fr.Open_1);
                     if Fr.Open_2 /= 0 then
                        Add (Fr.Open_2);
                     end if;
                     Count := Count + Need;
                  end if;
               end;
            end loop;
         end;
      end Start_Paragraph;

      procedure Break_Paragraph is
      begin
         Add (PS_C);
         Start_Paragraph;
      end Break_Paragraph;

      procedure Add_Text (Node_Index : Positive; Mode : White_Space_Value) is
         Text : constant String := To_String (Self.Nodes (Node_Index).Text);
         I    : Natural := Text'First;
         Code : Natural;
         Size : Positive;
      begin
         Parts.Append (Bidi_Part'(Node  => Node_Index,
                                  First => Natural (Codes.Length) + 1,
                                  Kind  => Text_Part_Kind));
         while I <= Text'Last and then not Over loop
            Adi.Bidi.Decode (Text, I, Code, Size);
            case Mode is
               when WS_Pre | WS_Pre_Wrap =>
                  if Code = 16#0A# then
                     Add (Code);
                     Start_Paragraph;
                  elsif Code = 16#0D# then
                     Add (None_C);
                  else
                     Add (Code);
                  end if;
               when WS_Pre_Line =>
                  if Code = 16#0D#
                    or else (Code = 16#0A# and then (I = Text'First or else Text (I - 1) /= ASCII.CR))
                  then
                     Add (16#0A#);
                     Start_Paragraph;
                  elsif Code = 16#0A# then
                     Add (None_C);
                  elsif Code = 16#09# then
                     Add (16#20#);
                  else
                     Add (Code);
                  end if;
               when others =>
                  Add (if Code in 16#09# | 16#0A# | 16#0D# then 16#20# else Code);
            end case;
            --  Any other paragraph separator ends a paragraph too.
            if (Code in 16#1C# .. 16#1E#
                or else (Code in 16#80# .. 16#10FFFF#
                         and then Class_Of (Adi.Bidi_Data.Code_Point (Code))
                                  = Adi.Bidi_Data.B))
            then
               Start_Paragraph;
            end if;
            I := I + Size;
         end loop;
      end Add_Text;

      procedure Push
        (Element  : Positive;
         Children : Node_Index_Vectors.Vector;
         S        : Resolved_Style;
         Controls : Boolean)
      is
         F : Bidi_Frame;
         L_Or_R : constant Boolean := S.Direction = Dir_RTL;
      begin
         F.Children := Children;
         F.Style := S;
         if Controls
           and then S.Unicode_Bidi in Bidi_Isolate | Bidi_Isolate_Override | Bidi_Plaintext
         then
            F.Isolates := Element;
            Parts.Append (Bidi_Part'(Node  => Element,
                                     First => Natural (Codes.Length) + 1,
                                     Kind  => Isolate_Open));
         end if;
         if Controls then
            case S.Unicode_Bidi is
               when Bidi_Normal =>
                  null;
               when Bidi_Embed =>
                  F.Open_1 := (if L_Or_R then RLE_C else LRE_C);
                  F.Close_1 := PDF_C;
               when Bidi_Isolate =>
                  F.Open_1 := (if L_Or_R then RLI_C else LRI_C);
                  F.Close_1 := PDI_C;
               when Bidi_Override =>
                  F.Open_1 := (if L_Or_R then RLO_C else LRO_C);
                  F.Close_1 := PDF_C;
               when Bidi_Isolate_Override =>
                  F.Open_1 := (if L_Or_R then RLI_C else LRI_C);
                  F.Open_2 := (if L_Or_R then RLO_C else LRO_C);
                  F.Close_1 := PDF_C;
                  F.Close_2 := PDI_C;
               when Bidi_Plaintext =>
                  F.Open_1 := FSI_C;
                  F.Close_1 := PDI_C;
            end case;
         end if;
         if F.Open_1 /= 0 then
            Add (F.Open_1);
         end if;
         if F.Open_2 /= 0 then
            Add (F.Open_2);
         end if;
         Frames.Append (F);
      end Push;

      function Generated (C : Positive) return Node is
        (if Self.Has_Pseudo_Rules or else not Self.Details.Is_Empty
         then With_Generated (Self, C) else Self.Nodes (C));

      --  Element C, a child of the element of frame Top: a frame of
      --  its own when it is inline, a character when atomic, a break
      --  when a block.
      procedure Visit_Element (C : Positive; Top : Positive) with No_Inline is
         S   : constant Resolved_Style := Element_Style (Prepare_Bidi.C, C, Frames (Top).Style);
         Tag : constant String := To_String (Self.Nodes (C).Tag_Name);
         Display_Set : constant Boolean :=
           Opt_Display.Is_Set (Self.Cascade_Rules (Self.Cascades (C).Rules_At).Display);
      begin
         if S.Display = Display_Contents then
            Push (C, Generated (C).Children, S, Controls => False);
         elsif S.Display = Display_None
           or else S.Position in Absolute | Fixed
           or else S.Float_Mode /= Float_None
         then
            null;
         elsif ((Tag = "img" or else Tag = "svg") and then not Is_Block_Level (S))
           or else Is_Atomic_Inline (Tag, Display_Set, S)
         then
            Parts.Append (Bidi_Part'(Node  => C,
                                     First => Natural (Codes.Length) + 1,
                                     Kind  => Atomic_Part));
            Add (if S.Unicode_Bidi in Bidi_Embed | Bidi_Override
                 then (if S.Direction = Dir_RTL then 16#200F# else 16#200E#)
                 else 16#FFFC#);
         elsif Tag = "hr" or else Tag = "img" or else Tag = "svg"
           or else Is_Block_Element (Tag, Display_Set, S)
         then
            Break_Paragraph;
         else
            Push (C, Generated (C).Children, S, Controls => True);
         end if;
      end Visit_Element;

      procedure Push_Root with No_Inline is
      begin
         Frames.Append (Bidi_Frame'(Children => N.Children, Style => Style, others => <>));
      end Push_Root;

      procedure Grow_Nodes is
         use type Ada.Containers.Count_Type;
      begin
         while Bidi_Nodes.Length < Self.Nodes.Length loop
            Bidi_Nodes.Append (Bidi_Node'(others => <>));
         end loop;
      end Grow_Nodes;
   begin
      Flow.Bidi_Block := False;
      Flow.Bidi_Para := (if RTL then 1 else 0);
      Flow.Space_Level := Flow.Bidi_Para;
      if not Bidi_Gate then
         return;
      end if;
      Grow_Nodes;
      if Bidi_Nodes (Block).Prepared then
         Flow.Bidi_Block := Bidi_Nodes (Block).Bidi;
         if Flow.Bidi_Block then
            Flow.Bidi_Para := Bidi_Nodes (Block).Para;
            Flow.Space_Level := Flow.Bidi_Para;
         end if;
         return;
      end if;
      Bidi_Nodes.Reference (Block).Prepared := True;

      Push_Root;
      Start_Paragraph;
      while not Frames.Is_Empty and then not Over loop
         declare
            Top : constant Positive := Frames.Last_Index;
         begin
            if Frames (Top).Next > Natural (Frames (Top).Children.Length) then
               if Frames (Top).Close_1 /= 0 and then Frames (Top).Opened then
                  Add (Frames (Top).Close_1);
               end if;
               if Frames (Top).Close_2 /= 0 and then Frames (Top).Opened then
                  Add (Frames (Top).Close_2);
               end if;
               if Frames (Top).Isolates /= 0 and then Frames (Top).Opened then
                  Parts.Append (Bidi_Part'(Node  => Frames (Top).Isolates,
                                           First => Natural (Codes.Length),
                                           Kind  => Isolate_Close));
               end if;
               Frames.Delete_Last;
            else
               declare
                  C : constant Natural := Frames (Top).Children (Frames (Top).Next);
               begin
                  Frames.Reference (Top).Next := Frames (Top).Next + 1;
                  if C > 0 then
                     case Self.Nodes (C).Kind is
                        when Text_Node =>
                           Add_Text (C, Frames (Top).Style.White_Space);
                        when Break_Node =>
                           Break_Paragraph;
                        when Element_Node =>
                           Visit_Element (C, Top);
                     end case;
                  end if;
               end;
            end if;
         end;
      end loop;

      if Over then
         Self.Stats.Bidi_Unordered := Self.Stats.Bidi_Unordered + 1;
      end if;
      if Over or else not Needs or else Codes.Is_Empty then
         Bidi_Nodes.Reference (Block).Bidi := False;
         return;
      end if;
      Bidi_Nodes.Reference (Block).Bidi := True;
      Self.Stats.Bidi_Blocks := Self.Stats.Bidi_Blocks + 1;

      declare
         Count    : constant Positive := Natural (Codes.Length);
         Codes_H  : Code_Arrays.Holder (1, Count);
         All_Codes : Code_Array renames Codes_H.Data.all;
         Lv_H     : Level_Arrays.Holder (1, Count);
         Lv       : Level_Array renames Lv_H.Data.all;
         Para_H   : Level_Arrays.Holder (1, Count);
         Para_Of  : Level_Array renames Para_H.Data.all;
         First_Para : Level := 0;
      begin
         for K in 1 .. Count loop
            All_Codes (K) := Codes (K);
         end loop;
         for P in 1 .. Natural (Starts.Length) loop
            declare
               A : constant Positive := Starts (P);
               B : constant Natural :=
                 (if P < Natural (Starts.Length) then Starts (P + 1) - 1 else Count);
               Got : Level;
            begin
               if A <= B then
                  Resolve (All_Codes (A .. B), Dir, Lv (A .. B), Got);
                  for K in A .. B loop
                     Para_Of (K) := Got;
                  end loop;
                  if P = 1 then
                     First_Para := Got;
                  end if;
               end if;
            end;
         end loop;

         Grow_Nodes;
         for Part of Parts loop
            if Part.Kind = Isolate_Close then
               if Bidi_Nodes (Part.Node).Close_At = 0 then
                  Bidi_Nodes.Reference (Part.Node).Close_At := Natural (Bidi_Store.Length) + 1;
                  Bidi_Store.Append (Level_Byte (Lv (Part.First)));
               end if;
            elsif Bidi_Nodes (Part.Node).First = 0 then
               Bidi_Nodes.Reference (Part.Node).First := Natural (Bidi_Store.Length) + 1;
               if Part.Kind in Atomic_Part | Isolate_Open then
                  Bidi_Store.Append
                    (Level_Byte (Lv (Part.First))
                     + (if Para_Of (Part.First) = 1 then Bidi_RTL_Para else 0));
               else
                  declare
                     Text : constant String := To_String (Self.Nodes (Part.Node).Text);
                     I    : Natural := Text'First;
                     K    : Natural := Part.First;
                     Code : Natural;
                     Size : Positive;
                  begin
                     while I <= Text'Last loop
                        Adi.Bidi.Decode (Text, I, Code, Size);
                        for B in 1 .. Size loop
                           Bidi_Store.Append
                             (Level_Byte (Lv (K))
                              + (if Para_Of (K) = 1 then Bidi_RTL_Para else 0));
                        end loop;
                        K := K + 1;
                        I := I + Size;
                     end loop;
                  end;
               end if;
            end if;
         end loop;
         Bidi_Nodes.Reference (Block).Para := First_Para;
         Flow.Bidi_Block := True;
         Flow.Bidi_Para := First_Para;
         Flow.Space_Level := First_Para;
      end;
   end Prepare_Bidi;

end Adi.Widget.Html_View.Bidi_Levels;
