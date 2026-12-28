--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  The library's UTF-8 byte arithmetic. A caller keeps its own policy
--  for malformed text, built from these pieces. Those Adi.Line_Breaks
--  calls use neither the heap nor the secondary stack, as it does.
private package Adi.UTF8 with SPARK_Mode, Always_Terminates is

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

   --  The code of the Length bytes at I: what they hold is not checked.
   function Code_Of (Text : String; I, Length : Positive) return Natural
   with Inline, Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations),
        Pre  => I in Text'Range
                and then Length = Sequence_Length (Text (I))
                and then Length - 1 <= Text'Last - I,
        Post => Code_Of'Result =
                  (case Length is
                      when 1      => Character'Pos (Text (I)),
                      when 2      => Character'Pos (Text (I)) mod 32 * 64
                                     + Character'Pos (Text (I + 1)) mod 64,
                      when 3      => (Character'Pos (Text (I)) mod 16 * 64
                                      + Character'Pos (Text (I + 1)) mod 64) * 64
                                     + Character'Pos (Text (I + 2)) mod 64,
                      when others => ((Character'Pos (Text (I)) mod 8 * 64
                                       + Character'Pos (Text (I + 1)) mod 64) * 64
                                      + Character'Pos (Text (I + 2)) mod 64) * 64
                                     + Character'Pos (Text (I + 3)) mod 64);

   --  The character at I, checked: a byte that starts no well-formed
   --  sequence (stray, cut short, overlong, a surrogate, past U+10FFFF)
   --  is one byte of code 0.
   procedure Decode
     (Text : String; I : Positive; Code : out Natural; Size : out Positive)
   with Inline,
        Pre  => I in Text'Range,
        Post => Code <= 16#10FFFF# and then Size <= 4 and then Size - 1 <= Text'Last - I;

   --  A surrogate is written as its three bytes.
   function Encode (Code : Natural) return String
   with Pre  => Code <= 16#10FFFF#,
        Post => Encode'Result'First = 1 and then Encode'Result'Length in 1 .. 4;

   --  I moved back over continuation bytes, not past Text'First.
   function Character_Start (Text : String; I : Integer) return Integer
   with Inline, Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations),
        Pre  => I <= Text'Last,
        Post => Character_Start'Result <= I
                and then (if I >= Text'First then Character_Start'Result >= Text'First)
                and then (for all K in Character_Start'Result .. I =>
                            K = Character_Start'Result or else Is_Continuation (Text (K)));

   --  A column is a byte offset from Text'First, 0 .. Text'Length. One
   --  inside a character moves back to its start (a lead byte and the
   --  continuation bytes after it, however many); one past the end is
   --  the end.
   function Normalize_Column (Text : String; Col : Natural) return Natural
   with Post => (if Col >= Text'Length then Normalize_Column'Result = Text'Length
                 else Normalize_Column'Result <= Col
                      and then (for all K in Normalize_Column'Result + 1 .. Col =>
                                  Is_Continuation (Text (Text'First + K))));
   function Prev_Column (Text : String; Col : Natural) return Natural
   with Post => Prev_Column'Result <= Natural'Min (Col, Text'Length)
                and then (if Col > 0 then Prev_Column'Result < Col);
   function Next_Column (Text : String; Col : Natural) return Natural
   with Post => (if Col < Text'Length then Next_Column'Result in Col + 1 .. Text'Length
                 else Next_Column'Result = Text'Length);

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
