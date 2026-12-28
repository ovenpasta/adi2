--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles; use Adi.CSS_Styles;

--  Text direction by the Unicode bidi classes (Adi.Bidi_Data, from the
--  Unicode Character Database): a character is right-to-left when its
--  class is R or AL, left-to-right when it is L, and neutral otherwise
--  (numbers, separators, marks, controls), as is a byte that is not
--  UTF-8 (overlong forms and surrogates among them). The algorithm that
--  orders mixed text is Adi.Bidi.Algorithm; what is here shapes a run
--  as one, in the direction its first strong character gives.
package Adi.Bidi with SPARK_Mode, Always_Terminates is

   type Strong_Direction is (No_Strong, Strong_LTR, Strong_RTL);

   --  Bidi class R or AL; L. A Code past U+10FFFF is neither.
   function Is_RTL (Code : Natural) return Boolean;
   function Is_LTR (Code : Natural) return Boolean;
   --  ASCII, Arabic-Indic and extended Arabic-Indic digits.
   function Is_Digit (Code : Natural) return Boolean;

   --  The code point at Text (I) and the bytes it takes; a byte that
   --  starts no valid UTF-8 sequence is one byte standing for U+0000.
   procedure Decode
     (Text : String; I : Positive; Code : out Natural; Size : out Positive)
   with Pre  => I in Text'Range,
        Post => Code <= 16#10FFFF# and then Size - 1 <= Text'Last - I;

   --  The class of Text's first strong character, decoding UTF-8; an
   --  invalid byte is neutral.
   function First_Strong (Text : String) return Strong_Direction
   with Pre => Text'Last < Positive'Last;

   --  The direction a shaper is asked for. Shape_Default leaves it to
   --  the shaper, which guesses from the script.
   type Shaping is (Shape_Default, Shape_LTR, Shape_RTL);

   --  How a run of Text inside a box of Direction and Unicode_Bidi is
   --  shaped:
   --    bidi-override, isolate-override  in Direction, whatever it holds
   --    ltr                              Shape_Default
   --    rtl                              by its first strong character;
   --                                     with none, left-to-right when
   --                                     it holds a digit, else
   --                                     right-to-left
   function Shaping_Direction
     (Text      : String;
      Direction : Direction_Value;
      Bidi      : Unicode_Bidi_Value := Bidi_Normal) return Shaping
   with Pre => Text'Last < Positive'Last;

   --  Whether such a run comes out right-to-left: Shape_RTL, or
   --  Shape_Default with a right-to-left first strong character, as the
   --  shaper guesses it.
   function Is_Shaped_RTL
     (Text      : String;
      Direction : Direction_Value;
      Bidi      : Unicode_Bidi_Value := Bidi_Normal) return Boolean
   with Pre => Text'Last < Positive'Last;

   --  text-align with start and end made physical for Direction: start
   --  is left in ltr and right in rtl. Other values are returned as
   --  they are.
   function Physical_Align
     (Align     : Text_Align_Value;
      Direction : Direction_Value) return Text_Align_Value
   with Post => Physical_Align'Result not in Text_Start | Text_End;

end Adi.Bidi;
