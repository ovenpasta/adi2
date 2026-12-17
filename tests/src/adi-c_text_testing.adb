--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Conversion;
with Interfaces.C.Strings;
with System;
with Adi.C_Text;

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

end Adi.C_Text_Testing;
