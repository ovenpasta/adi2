--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Conversion;
with Interfaces.C.Strings;
with System;
with Adi.C_Text;
with Adi.UTF8;

package body Adi.C_Text_Testing is

   use type Interfaces.C.size_t;

   function To_Address is new Ada.Unchecked_Conversion
     (Interfaces.C.Strings.chars_ptr, System.Address);

   Raised : exception;

   --  S to its first NUL, found here byte by byte.
   function Shown (S : String) return String is
   begin
      for I in S'Range loop
         if S (I) = ASCII.NUL then
            return S (S'First .. I - 1);
         end if;
      end loop;
      return S;
   end Shown;

   --  The Length bytes at Text and the one after: Expected and a NUL.
   function Holds (Text : Interfaces.C.Strings.chars_ptr; Length : Interfaces.C.size_t;
                   Expected : String) return Boolean
   is
   begin
      if Length /= Interfaces.C.size_t (Expected'Length) then
         return False;
      end if;
      declare
         Seen : constant String (1 .. Expected'Length + 1)
           with Import, Address => To_Address (Text);
      begin
         return Seen (1 .. Expected'Length) = Expected
           and then Seen (Seen'Last) = ASCII.NUL;
      end;
   end Holds;

   function Copy_Is_Exact (S : String) return Boolean is
      Good : Boolean := False;

      procedure Check (Text : Interfaces.C.Strings.chars_ptr; Length : Interfaces.C.size_t) is
      begin
         Good := Holds (Text, Length, Shown (S));
      end Check;
   begin
      Adi.C_Text.With_Text (S, Check'Access);
      return Good;
   end Copy_Is_Exact;

   function Raise_Propagates (N : Natural) return Boolean is
      S : constant String (1 .. N) := [others => 'r'];

      procedure Fail (Text : Interfaces.C.Strings.chars_ptr; Length : Interfaces.C.size_t) is
         pragma Unreferenced (Text, Length);
      begin
         raise Raised;
      end Fail;
   begin
      Adi.C_Text.With_Text (S, Fail'Access);
      return False;
   exception
      when Raised =>
         return True;
   end Raise_Propagates;

   function Nested_Is_Exact (Outer, Inner : String) return Boolean is
      Good : Boolean := False;

      procedure Check_Outer (Text : Interfaces.C.Strings.chars_ptr; Length : Interfaces.C.size_t) is
         Inner_Good : Boolean := False;

         procedure Check_Inner (T : Interfaces.C.Strings.chars_ptr; L : Interfaces.C.size_t) is
         begin
            Inner_Good := Holds (T, L, Shown (Inner)) and then Holds (Text, Length, Shown (Outer));
         end Check_Inner;
      begin
         Adi.C_Text.With_Text (Inner, Check_Inner'Access);
         Good := Inner_Good and then Holds (Text, Length, Shown (Outer));
      end Check_Outer;
   begin
      Adi.C_Text.With_Text (Outer, Check_Outer'Access);
      return Good;
   end Nested_Is_Exact;

   function Heap_Copies return Natural is (Adi.C_Text.Heap_Copies);

   function UTF8_Failure return String is
      function B (V : Natural) return Character is (Character'Val (V));

      --  "" if Decode reads S, at a bound other than 1, as Code in Size.
      function Read (What, S : String; Code : Natural; Size : Positive) return String is
         T        : constant String (7 .. 6 + S'Length) := S;
         Got_Code : Natural;
         Got_Size : Positive;
      begin
         Adi.UTF8.Decode (T, T'First, Got_Code, Got_Size);
         return (if Got_Code = Code and then Got_Size = Size then "" else What & "; ");
      end Read;

      --  "" if Code is written in Size bytes and read back.
      function Round_Trip (Code : Natural; Size : Positive) return String is
        (Read ("round trip" & Code'Image, Adi.UTF8.Encode (Code), Code, Size));

      --  A, U+00E9, U+1F600, a stray continuation byte after it, B.
      Text : constant String (5 .. 13) :=
        ['A', B (16#C3#), B (16#A9#), B (16#F0#), B (16#9F#), B (16#98#), B (16#80#), B (16#80#), 'B'];
      Strays : constant String (5 .. 7) := [others => B (16#80#)];
      Starts : constant array (0 .. 10) of Natural := [0, 1, 1, 3, 3, 3, 3, 3, 8, 9, 9];
      Prevs  : constant array (0 .. 10) of Natural := [0, 0, 0, 1, 1, 1, 1, 1, 3, 8, 8];
      Nexts  : constant array (0 .. 10) of Natural := [1, 3, 3, 8, 8, 8, 8, 8, 9, 9, 9];
   begin
      return Round_Trip (0, 1) & Round_Trip (16#7F#, 1) & Round_Trip (16#80#, 2)
        & Round_Trip (16#7FF#, 2) & Round_Trip (16#800#, 3) & Round_Trip (16#FFFF#, 3)
        & Round_Trip (16#1_0000#, 4) & Round_Trip (16#10_FFFF#, 4)
        & Read ("stray", [B (16#80#), 'A'], 0, 1)
        & Read ("cut short", [B (16#E2#), B (16#82#)], 0, 1)
        & Read ("bad second byte", [B (16#C3#), 'A'], 0, 1)
        & Read ("bad last byte", [B (16#E2#), B (16#82#), 'A'], 0, 1)
        & Read ("overlong 2", [B (16#C1#), B (16#81#)], 0, 1)
        & Read ("overlong 3", [B (16#E0#), B (16#9F#), B (16#BF#)], 0, 1)
        & Read ("overlong 4", [B (16#F0#), B (16#8F#), B (16#BF#), B (16#BF#)], 0, 1)
        & Read ("surrogate", Adi.UTF8.Encode (16#D800#), 0, 1)
        & Read ("past U+10FFFF", [B (16#F4#), B (16#90#), B (16#80#), B (16#80#)], 0, 1)
        & Read ("F5", [B (16#F5#), B (16#80#), B (16#80#), B (16#80#)], 0, 1)
        & Read ("F6", [B (16#F6#), B (16#80#), B (16#80#), B (16#80#)], 0, 1)
        & Read ("F7", [B (16#F7#), B (16#BF#), B (16#BF#), B (16#BF#)], 0, 1)
        & Read ("FF", [B (16#FF#), B (16#BF#), B (16#BF#), B (16#BF#)], 0, 1)
        & (if Adi.UTF8.Sequence_Length (B (16#C0#)) = 2
             and then Adi.UTF8.Sequence_Length (B (16#C1#)) = 2
           then "" else "length of C0, C1; ")
        & (if Adi.UTF8.Character_Start (Strays, 7) = 5
           then "" else "start before 'First; ")
        & (if Adi.UTF8.Code_Of (Adi.UTF8.Encode (16#D800#), 1, 3) = 16#D800# then "" else "unchecked; ")
        & (if (for all C in Starts'Range =>
                 Adi.UTF8.Normalize_Column (Text, C) = Starts (C)
                 and then Adi.UTF8.Prev_Column (Text, C) = Prevs (C)
                 and then Adi.UTF8.Next_Column (Text, C) = Nexts (C)
                 and then Adi.UTF8.Next_Column ("", C) = 0)
           then "" else "columns; ");
   end UTF8_Failure;

end Adi.C_Text_Testing;
