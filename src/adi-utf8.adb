--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Bidi.Algorithm;
with Adi.Bidi_Data;

package body Adi.UTF8 with SPARK_Mode is

   --  Proved, and costly to check at each step of a loop.
   pragma Assertion_Policy (Loop_Invariant => Ignore);

   function Code_Of (Text : String; I, Length : Positive) return Natural is
      B    : constant Natural := Character'Pos (Text (I));
      Lead : constant Natural :=
        (case Length is
            when 1      => B,
            when 2      => B mod 16#20#,
            when 3      => B mod 16#10#,
            when others => B mod 16#08#);
      Code : Natural := Lead;
   begin
      for K in 1 .. Length - 1 loop
         Code := Code * 64 + Character'Pos (Text (I + K)) mod 64;
         pragma Loop_Invariant
           (Code =
              (case K is
                  when 1      => Lead * 64 + Character'Pos (Text (I + 1)) mod 64,
                  when 2      => (Lead * 64 + Character'Pos (Text (I + 1)) mod 64) * 64
                                 + Character'Pos (Text (I + 2)) mod 64,
                  when others => ((Lead * 64 + Character'Pos (Text (I + 1)) mod 64) * 64
                                  + Character'Pos (Text (I + 2)) mod 64) * 64
                                 + Character'Pos (Text (I + 3)) mod 64));
      end loop;
      return Code;
   end Code_Of;

   procedure Decode
     (Text : String; I : Positive; Code : out Natural; Size : out Positive)
   is
      B    : constant Natural := Character'Pos (Text (I));
      Len  : Positive;
      Next : Natural;
   begin
      Code := (if B < 16#80# then B else 0);
      Size := 1;
      if B not in 16#C2# .. 16#F4# then
         return;
      end if;
      Len := Sequence_Length (Text (I));
      if I > Text'Last - (Len - 1) then
         return;
      end if;
      Next := Character'Pos (Text (I + 1));
      if (B = 16#E0# and then Next < 16#A0#)
        or else (B = 16#ED# and then Next >= 16#A0#)
        or else (B = 16#F0# and then Next < 16#90#)
        or else (B = 16#F4# and then Next >= 16#90#)
        or else (for some K in I + 1 .. I + (Len - 1) => not Is_Continuation (Text (K)))
      then
         return;
      end if;
      Code := Code_Of (Text, I, Len);
      Size := Len;
   end Decode;

   function Encode (Code : Natural) return String is
      subtype Byte is Natural range 0 .. 255;
      function B (V : Byte) return Character is (Character'Val (V));
      --  The continuation byte whose lowest bit is worth Unit.
      function C (Unit : Positive) return Character is
        (B (16#80# + (Code / Unit) mod 64));
   begin
      return (if Code < 16#80# then [B (Code)]
              elsif Code < 16#800# then [B (16#C0# + Code / 64), C (1)]
              elsif Code < 16#1_0000# then [B (16#E0# + Code / 4096), C (64), C (1)]
              else [B (16#F0# + Code / 262144), C (4096), C (64), C (1)]);
   end Encode;

   function Character_Start (Text : String; I : Integer) return Integer is
   begin
      return Start : Integer := I do
         while Start > Text'First and then Is_Continuation (Text (Start)) loop
            pragma Loop_Invariant
              (Start <= I and then (for all K in Start .. I => Is_Continuation (Text (K))));
            pragma Loop_Variant (Decreases => Start);
            Start := Start - 1;
         end loop;
      end return;
   end Character_Start;

   function Normalize_Column (Text : String; Col : Natural) return Natural is
     (if Col >= Text'Length then Text'Length
      else Character_Start (Text, Text'First + Col) - Text'First);

   function Prev_Column (Text : String; Col : Natural) return Natural is
      C : constant Natural := Normalize_Column (Text, Col);
   begin
      return (if C = 0 then 0 else Normalize_Column (Text, C - 1));
   end Prev_Column;

   function Next_Column (Text : String; Col : Natural) return Natural is
      Start : constant Natural := Normalize_Column (Text, Col);
      C     : Natural := Start;
   begin
      loop
         exit when C >= Text'Length;
         C := C + 1;
         exit when C = Text'Length or else not Is_Continuation (Text (Text'First + C));
         pragma Loop_Invariant (C in Start + 1 .. Text'Length - 1);
         pragma Loop_Variant (Increases => C);
      end loop;
      return C;
   end Next_Column;

   procedure Letter_At (Text : String; Col : Natural; First, Last : out Natural) is
      use type Adi.Bidi_Data.Code_Point;
      Joiner : constant := 16#200D#;

      function Code_At (C : Natural) return Adi.Bidi_Data.Code_Point
      with Pre => C < Text'Length
      is
         Code : Natural;
         Size : Positive;
      begin
         Decode (Text, Text'First + C, Code, Size);
         return Adi.Bidi_Data.Code_Point (Code);
      end Code_At;

      --  Whether the character at C belongs to the letter before it.
      function Continues (C : Natural) return Boolean is
        (Code_At (C) = Joiner
         or else Adi.Bidi.Algorithm.Class_Of (Code_At (C)) in Adi.Bidi_Data.NSM
         or else Code_At (Prev_Column (Text, C)) = Joiner)
      with Pre => C < Text'Length;
   begin
      First := Normalize_Column (Text, Col);
      Last := Next_Column (Text, Col);
      while First > 0 and then Continues (First) loop
         pragma Loop_Invariant (First <= Col);
         pragma Loop_Variant (Decreases => First);
         First := Prev_Column (Text, First);
      end loop;
      while Last < Text'Length and then Continues (Last) loop
         pragma Loop_Invariant (Last > Col);
         pragma Loop_Variant (Increases => Last);
         Last := Next_Column (Text, Last);
      end loop;
   end Letter_At;

   procedure Word_At (Text : String; Col : Natural; First, Last : out Natural) is
      function In_Word (C : Natural) return Boolean is
        (Text (Text'First + C) in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_'
                                  | Character'Val (16#80#) .. Character'Val (16#FF#))
      with Pre => C < Text'Length;
      Word : Boolean;
   begin
      First := Normalize_Column (Text, Col);
      if First = Text'Length then
         First := Prev_Column (Text, First);
      end if;
      Last := First;
      if Text'Length = 0 then
         return;
      end if;
      Word := In_Word (First);
      while First > 0 and then In_Word (Prev_Column (Text, First)) = Word loop
         pragma Loop_Invariant (First <= Last);
         pragma Loop_Variant (Decreases => First);
         First := Prev_Column (Text, First);
      end loop;
      while Last < Text'Length and then In_Word (Last) = Word loop
         pragma Loop_Invariant (First <= Last);
         pragma Loop_Variant (Increases => Last);
         Last := Next_Column (Text, Last);
      end loop;
   end Word_At;

end Adi.UTF8;
