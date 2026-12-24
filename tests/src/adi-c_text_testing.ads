--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  What the private Adi.C_Text hands a C call, read by a call of its own.
package Adi.C_Text_Testing is

   --  With_Text on S: the copy the call is given holds S to its first
   --  NUL, byte for byte, a NUL after it, and its length is that count.
   function Copy_Is_Exact (S : String) return Boolean;

   --  With_Text on N bytes, its call raising: the exception reaches the
   --  caller.
   function Raise_Propagates (N : Natural) return Boolean;

   --  With_Text on Inner inside the call of With_Text on Outer: each call
   --  is given its exact copy, and the outer one is intact after the inner.
   function Nested_Is_Exact (Outer, Inner : String) return Boolean;

   --  Adi.C_Text.Heap_Copies.
   function Heap_Copies return Natural;

   --  The first check of the private Adi.UTF8 that fails, "" for none.
   function UTF8_Failure return String;

end Adi.C_Text_Testing;
