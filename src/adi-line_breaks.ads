--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  Where UTF-8 text may break a line without a space: beside a CJK
--  ideograph, kana, hangul syllable or CJK symbol, as UAX #14 has it
--  for those classes, and after a hyphen, a soft one or an en dash, but
--  never before closing punctuation, a small kana or a prolonged sound
--  mark, nor after opening punctuation.
--  No heap and no secondary stack: the whole unit carries the
--  restrictions.
package Adi.Line_Breaks
  with SPARK_Mode, Always_Terminates,
       Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations)
is

   --  Text holds a place it may break without a space. Text without a
   --  hyphen, a soft one or a byte past 16#E1# answers at once.
   function Has_Break (Text : String) return Boolean;

   --  The last byte of the first character from From that Text may break
   --  after; 0 when none before its end.
   function Next_Break (Text : String; From : Positive) return Natural
   with Pre  => From >= Text'First,
        Post => Next_Break'Result = 0 or else Next_Break'Result in From .. Text'Last;

   --  Text, beside an atomic inline, ends with (Before it) or starts with
   --  a character that keeps a line from breaking there: one of UAX #14
   --  class GL, WJ or ZWJ, but U+00A0, at which web content breaks
   --  beside an atomic inline (CSS Text 3 5.1).
   function Glues_Atomic (Text : String; Before : Boolean) return Boolean;

end Adi.Line_Breaks;
