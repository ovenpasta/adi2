--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles; use Adi.CSS_Styles;

--  Text direction without bidi reordering: a run of text is shaped as
--  one run, in the direction its first strong character gives, and a
--  line is laid out in its box's direction. Characters are classed by
--  script ranges, an approximation of the Unicode bidi classes:
--
--    right-to-left  Hebrew, Arabic, Syriac, Thaana, NKo, Samaritan,
--                   Mandaic, their presentation forms, the historic
--                   right-to-left blocks of plane 1, and U+200F; not
--                   the Arabic number signs and separators (U+0600 to
--                   U+0605, U+060C, U+066B, U+066C, U+08E2) nor the
--                   ornate parentheses (U+FD3E, U+FD3F)
--    digits         ASCII, Arabic-Indic and extended Arabic-Indic
--    left-to-right  ASCII letters, U+00AA, U+00B5, U+00BA, U+200E, and
--                   any other character from U+00C0 outside combining
--                   marks, punctuation, symbols, emoji and specials
--    neutral        everything else, and bytes that are not UTF-8
--                   (overlong forms and surrogates among them)
--
--  A run mixing directions keeps one order: its embedded opposite runs
--  are not reordered.
package Adi.Bidi is

   type Strong_Direction is (No_Strong, Strong_LTR, Strong_RTL);

   function Is_RTL (Code : Natural) return Boolean;
   function Is_LTR (Code : Natural) return Boolean;
   function Is_Digit (Code : Natural) return Boolean;

   --  The class of Text's first strong character, decoding UTF-8; an
   --  invalid byte is neutral.
   function First_Strong (Text : String) return Strong_Direction;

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
      Bidi      : Unicode_Bidi_Value := Bidi_Normal) return Shaping;

   --  Whether such a run comes out right-to-left: Shape_RTL, or
   --  Shape_Default with a right-to-left first strong character, as the
   --  shaper guesses it.
   function Is_Shaped_RTL
     (Text      : String;
      Direction : Direction_Value;
      Bidi      : Unicode_Bidi_Value := Bidi_Normal) return Boolean;

   --  text-align with start and end made physical for Direction: start
   --  is left in ltr and right in rtl. Other values are returned as
   --  they are.
   function Physical_Align
     (Align     : Text_Align_Value;
      Direction : Direction_Value) return Text_Align_Value
   with Post => Physical_Align'Result not in Text_Start | Text_End;

end Adi.Bidi;
