--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Unchecked_Deallocation;
with Ada.Finalization;

--  An array as long as its input, on the heap rather than the stack: a
--  document sizes some, and the stack holds only a few megabytes. The
--  holder frees it as it goes. Read it through a renaming:
--
--     H : Flags.Holder (1, Count);
--     A : Flag_Array renames H.Data.all;
generic
   type Element_Type is private;
   type Array_Type is array (Positive range <>) of Element_Type;
   --  What each element starts as.
   Initial : Element_Type;
package Adi.Heap_Arrays is

   type Array_Access is access Array_Type;

   --  Indexed First .. Last.
   type Holder (First : Positive; Last : Natural) is
     new Ada.Finalization.Limited_Controlled with record
      Data : Array_Access := new Array_Type'(First .. Last => Initial);
   end record;

   overriding procedure Finalize (H : in out Holder);

private

   procedure Free is new Ada.Unchecked_Deallocation (Array_Type, Array_Access);

end Adi.Heap_Arrays;
