--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  Where UTF-8 text may break a line without a space: beside a CJK
--  ideograph, kana, hangul syllable or CJK symbol, as UAX #14 has it
--  for those classes, but never before closing punctuation, a small
--  kana or a prolonged sound mark, nor after opening punctuation.
--  No heap and no secondary stack: the whole unit carries the
--  restrictions.
package Adi.Line_Breaks
  with Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations)
is

   --  Text holds a place it may break without a space. Text without a
   --  byte past 16#E1# answers at once.
   function Has_Break (Text : String) return Boolean;

   --  The last byte of the first character from From that Text may break
   --  after; 0 when none before its end.
   function Next_Break (Text : String; From : Positive) return Natural;

end Adi.Line_Breaks;
