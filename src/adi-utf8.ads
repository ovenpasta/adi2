--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  The library's UTF-8 byte arithmetic. A caller keeps its own policy
--  for malformed text, built from these pieces. Those Adi.Line_Breaks
--  calls use neither the heap nor the secondary stack, as it does.
private package Adi.UTF8 is

   function Is_Continuation (C : Character) return Boolean is
     (Character'Pos (C) in 16#80# .. 16#BF#)
   with Inline, Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations);

   --  The bytes a lead byte announces: 4 from 16#F0#, 3 from 16#E0#, 2
   --  from 16#C0#, else 1, whether or not it may start a sequence.
   function Sequence_Length (C : Character) return Positive is
     (case Character'Pos (C) is
         when 16#F0# .. 16#FF# => 4,
         when 16#E0# .. 16#EF# => 3,
         when 16#C0# .. 16#DF# => 2,
         when others           => 1)
   with Inline, Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations);

   --  The code of the Length bytes at I, Length being its lead byte's
   --  Sequence_Length: nothing is checked.
   function Code_Of (Text : String; I, Length : Positive) return Natural
   with Inline, Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations);

   --  The character at I, checked: a byte that starts no well-formed
   --  sequence (stray, cut short, overlong, a surrogate, past U+10FFFF)
   --  is one byte of code 0.
   procedure Decode
     (Text : String; I : Positive; Code : out Natural; Size : out Positive)
   with Inline;

   --  A surrogate is written as its three bytes.
   function Encode (Code : Natural) return String
   with Pre => Code <= 16#10FFFF#;

   --  I moved back over continuation bytes, not past Text'First.
   function Character_Start (Text : String; I : Integer) return Integer
   with Inline, Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations);

   --  A column is a byte offset from Text'First, 0 .. Text'Length. One
   --  inside a character moves back to its start (a lead byte and the
   --  continuation bytes after it, however many); one past the end is
   --  the end.
   function Normalize_Column (Text : String; Col : Natural) return Natural;
   function Prev_Column (Text : String; Col : Natural) return Natural;
   function Next_Column (Text : String; Col : Natural) return Natural;

   --  The letter Col is in, not at the end of Text: a character with the
   --  marks after it and all that zero width joiners join to it, from
   --  column First to Last.
   procedure Letter_At (Text : String; Col : Natural; First, Last : out Natural)
   with Pre  => Col < Text'Length,
        Post => First <= Col and then Col < Last and then Last <= Text'Length;

   --  The word Col is in, or before at the end of Text, as a double click
   --  selects it: from column First to Last, letters, digits, underscores
   --  and all past ASCII, or else the run of others there.
   procedure Word_At (Text : String; Col : Natural; First, Last : out Natural)
   with Post => First <= Last and then Last <= Text'Length;

end Adi.UTF8;
