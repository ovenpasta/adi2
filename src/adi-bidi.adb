--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Bidi.Algorithm;
with Adi.Bidi_Data; use type Adi.Bidi_Data.Bidi_Class;
with Adi.UTF8;

package body Adi.Bidi with SPARK_Mode is

   function Is_Digit (Code : Natural) return Boolean is
     (Code in 16#30# .. 16#39# | 16#660# .. 16#669# | 16#6F0# .. 16#6F9#);

   function Class (Code : Natural) return Adi.Bidi_Data.Bidi_Class is
     (if Code > 16#10FFFF# then Adi.Bidi_Data.ON
      else Adi.Bidi.Algorithm.Class_Of (Adi.Bidi_Data.Code_Point (Code)));

   function Is_RTL (Code : Natural) return Boolean is
     (Class (Code) in Adi.Bidi_Data.R | Adi.Bidi_Data.AL);

   function Is_LTR (Code : Natural) return Boolean is
     (Class (Code) = Adi.Bidi_Data.L);

   procedure Decode
     (Text : String; I : Positive; Code : out Natural; Size : out Positive)
      renames Adi.UTF8.Decode;

   function First_Strong (Text : String) return Strong_Direction is
      I    : Integer := Text'First;
      Code : Natural;
      Size : Positive;
   begin
      while I <= Text'Last loop
         pragma Loop_Invariant (I >= Text'First);
         pragma Loop_Variant (Increases => I);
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

   function Has_Digit (Text : String) return Boolean
   with Pre => Text'Last < Positive'Last
   is
      I    : Integer := Text'First;
      Code : Natural;
      Size : Positive;
   begin
      while I <= Text'Last loop
         pragma Loop_Invariant (I >= Text'First);
         pragma Loop_Variant (Increases => I);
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
