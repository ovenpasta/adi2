--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Conversion;
with Ada.Unchecked_Deallocation;
with System.Storage_Elements;
with Adi.Build_Profile;

package body Adi.C_Text is

   --  GNAT's chars_ptr is a C char pointer, so an address converts to it.
   function To_Pointer is new Ada.Unchecked_Conversion
     (System.Address, Interfaces.C.Strings.chars_ptr);

   type String_Access is access String;
   procedure Deallocate is new Ada.Unchecked_Deallocation (String, String_Access);

   Held : Natural := 0;

   function Heap_Copies return Natural is (Held);

   procedure Free (Copy : in out String_Access) is
   begin
      if Adi.Build_Profile.Is_Development and then Copy /= null then
         Held := Held - 1;
      end if;
      Deallocate (Copy);
   end Free;

   function Memchr
     (S : System.Address; C : Interfaces.C.int; N : Interfaces.C.size_t) return System.Address
     with Import, Convention => C, External_Name => "memchr";

   function Shown_Last (S : String) return Integer is
      use type System.Address;
      Hit : System.Address;
   begin
      if S'Length = 0 then
         return S'First - 1;
      end if;
      Hit := Memchr (S (S'First)'Address, 0, Interfaces.C.size_t (S'Length));
      if Hit = System.Null_Address then
         return S'Last;
      end if;
      return S'First + Integer (System.Storage_Elements."-" (Hit, S (S'First)'Address)) - 1;
   end Shown_Last;

   procedure With_Text
     (S    : String;
      Call : not null access procedure
        (Text : Interfaces.C.Strings.chars_ptr; Length : Interfaces.C.size_t))
   is
      Shown : String renames S (S'First .. Shown_Last (S));
   begin
      if Shown'Length <= Stack_Bytes then
         declare
            Copy : aliased String (1 .. Stack_Bytes + 1);
         begin
            Copy (1 .. Shown'Length) := Shown;
            Copy (Shown'Length + 1) := ASCII.NUL;
            Call (To_Pointer (Copy (1)'Address), Interfaces.C.size_t (Shown'Length));
         end;
      else
         declare
            Copy : String_Access := new String (1 .. Shown'Length + 1);
         begin
            if Adi.Build_Profile.Is_Development then
               Held := Held + 1;
            end if;
            Copy (1 .. Shown'Length) := Shown;
            Copy (Copy'Last) := ASCII.NUL;
            Call (To_Pointer (Copy (1)'Address), Interfaces.C.size_t (Shown'Length));
            Free (Copy);
         exception
            when others =>
               Free (Copy);
               raise;
         end;
      end if;
   end With_Text;

end Adi.C_Text;
