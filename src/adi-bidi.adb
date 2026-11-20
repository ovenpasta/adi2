--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Bidi is

   function Is_Digit (Code : Natural) return Boolean is
     (Code in 16#30# .. 16#39# | 16#660# .. 16#669# | 16#6F0# .. 16#6F9#);

   --  In the right-to-left blocks but not strong: Arabic number signs
   --  and separators (AN, CS), and the ornate parentheses (ON).
   function Is_RTL_Weak (Code : Natural) return Boolean is
     (Code in 16#600# .. 16#605# | 16#60C# | 16#66B# .. 16#66C# | 16#8E2#
              | 16#FD3E# .. 16#FD3F#);

   function Is_RTL (Code : Natural) return Boolean is
     (Code = 16#200F#
      or else ((Code in 16#0590# .. 16#08FF# | 16#FB1D# .. 16#FDFF# | 16#FE70# .. 16#FEFE#)
               and then not Is_Digit (Code) and then not Is_RTL_Weak (Code))
      or else Code in 16#1_0800# .. 16#1_0FFF#
      or else Code in 16#1_E800# .. 16#1_EFFF#);

   function Is_LTR (Code : Natural) return Boolean is
   begin
      if Code = 16#200E#
        or else Code in Character'Pos ('A') .. Character'Pos ('Z')
        or else Code in Character'Pos ('a') .. Character'Pos ('z')
        or else Code in 16#AA# | 16#B5# | 16#BA#
      then
         return True;
      end if;
      return Code >= 16#C0#
        and then Code not in 16#D7# | 16#F7#
        and then Code not in 16#0300# .. 16#036F#
        and then Code not in 16#1AB0# .. 16#1AFF#
        and then Code not in 16#1DC0# .. 16#1DFF#
        and then Code not in 16#2000# .. 16#2BFF#
        and then Code not in 16#2E00# .. 16#2E7F#
        and then Code not in 16#3000# .. 16#303F#
        and then Code not in 16#D800# .. 16#DFFF#
        and then Code not in 16#FE00# .. 16#FE6F#
        and then Code not in 16#FF00# .. 16#FF20#
        and then Code not in 16#FFF0# .. 16#FFFF#
        and then Code not in 16#1_F000# .. 16#1_FAFF#
        and then Code not in 16#E_0000# .. 16#E_007F#
        and then not Is_RTL (Code)
        and then not Is_RTL_Weak (Code)
        and then not Is_Digit (Code);
   end Is_LTR;

   --  The code point at Text (I) and the bytes it takes; an invalid
   --  sequence is one byte standing for no character.
   procedure Decode
     (Text : String; I : Positive; Code : out Natural; Size : out Positive)
   is
      B : constant Natural := Character'Pos (Text (I));
      Need : Natural;
   begin
      Code := 0;
      Size := 1;
      if B < 16#80# then
         Code := B;
         return;
      elsif B in 16#C2# .. 16#DF# then
         Need := 1;
         Code := B mod 32;
      elsif B in 16#E0# .. 16#EF# then
         Need := 2;
         Code := B mod 16;
      elsif B in 16#F0# .. 16#F4# then
         Need := 3;
         Code := B mod 8;
      else
         return;
      end if;
      if I > Text'Last - Need then
         Code := 0;
         return;
      end if;
      --  Overlong forms, surrogates and past U+10FFFF are no character.
      declare
         C1 : constant Natural := Character'Pos (Text (I + 1));
      begin
         if (B = 16#E0# and then C1 < 16#A0#)
           or else (B = 16#ED# and then C1 >= 16#A0#)
           or else (B = 16#F0# and then C1 < 16#90#)
           or else (B = 16#F4# and then C1 >= 16#90#)
         then
            Code := 0;
            return;
         end if;
      end;
      for K in 1 .. Need loop
         declare
            C : constant Natural := Character'Pos (Text (I + K));
         begin
            if C not in 16#80# .. 16#BF# then
               Code := 0;
               return;
            end if;
            Code := Code * 64 + C mod 64;
         end;
      end loop;
      Size := Need + 1;
   end Decode;

   function First_Strong (Text : String) return Strong_Direction is
      I    : Natural := Text'First;
      Code : Natural;
      Size : Positive;
   begin
      while I <= Text'Last loop
         Decode (Text, I, Code, Size);
         if Is_RTL (Code) then
            return Strong_RTL;
         elsif Is_LTR (Code) then
            return Strong_LTR;
         end if;
         I := I + Size;
      end loop;
      return No_Strong;
   end First_Strong;

   function Has_Digit (Text : String) return Boolean is
      I    : Natural := Text'First;
      Code : Natural;
      Size : Positive;
   begin
      while I <= Text'Last loop
         Decode (Text, I, Code, Size);
         if Is_Digit (Code) then
            return True;
         end if;
         I := I + Size;
      end loop;
      return False;
   end Has_Digit;

   function Shaping_Direction
     (Text      : String;
      Direction : Direction_Value;
      Bidi      : Unicode_Bidi_Value := Bidi_Normal) return Shaping is
   begin
      if Bidi in Bidi_Override | Bidi_Isolate_Override then
         return (if Direction = Dir_RTL then Shape_RTL else Shape_LTR);
      elsif Direction = Dir_LTR then
         return Shape_Default;
      end if;
      case First_Strong (Text) is
         when Strong_RTL => return Shape_RTL;
         when Strong_LTR => return Shape_LTR;
         when No_Strong =>
            return (if Has_Digit (Text) then Shape_LTR else Shape_RTL);
      end case;
   end Shaping_Direction;

   function Is_Shaped_RTL
     (Text      : String;
      Direction : Direction_Value;
      Bidi      : Unicode_Bidi_Value := Bidi_Normal) return Boolean is
     (case Shaping_Direction (Text, Direction, Bidi) is
         when Shape_RTL     => True,
         when Shape_LTR     => False,
         when Shape_Default => First_Strong (Text) = Strong_RTL);

   function Physical_Align
     (Align     : Text_Align_Value;
      Direction : Direction_Value) return Text_Align_Value is
   begin
      case Align is
         when Text_Start =>
            return (if Direction = Dir_RTL then Text_Right else Text_Left);
         when Text_End =>
            return (if Direction = Dir_RTL then Text_Left else Text_Right);
         when others =>
            return Align;
      end case;
   end Physical_Align;

end Adi.Bidi;
