--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Finalization;

--  Rule sets laid end to end in one block, each named by where it
--  starts and how many slots it holds: a holder of many rule sets --
--  a document's elements, a sheet's rules -- spends eight bytes a slot
--  on what each names, where a Rule_Slots spends room for every key.
--  A set is read in place and never changed once added; Clear drops
--  them all.
package Adi.CSS_Styles.Rule_Pools is

   type Rule_Pool is limited private;

   type Rule_Span is record
      First : Positive := 1;
      Count : Natural  := 0;
   end record;

   --  What names no slot, in any pool.
   Empty_Span : constant Rule_Span := (First => 1, Count => 0);

   --  A pool is bound by the first set added while the write scope names
   --  an arena (Adi.Value_Arenas), until Clear; resolving its sets
   --  interns there, and a development build refuses a set naming
   --  another arena's value. Sets added outside a scope bind nothing.
   procedure Add (Pool : in out Rule_Pool; L : Rule_Slots; Span : out Rule_Span);

   --  Every set dropped, and the binding; the block is kept for the next.
   procedure Clear (Pool : in out Rule_Pool);

   --  Into takes From's sets, their spans as they were, and its own go;
   --  From is left empty. Into takes From's binding too.
   procedure Move (From : in out Rule_Pool; Into : in out Rule_Pool);

   --  The slots the sets hold together, and the bytes the block holds
   --  room for. Instrumentation a test reads.
   function Slot_Total (Pool : Rule_Pool) return Natural;
   function Held_Bytes (Pool : Rule_Pool) return Natural;

   --  The set Span names, as a list of its own.
   function Slots_Of (Pool : Rule_Pool; Span : Rule_Span) return Rule_Slots;

   function Resolve (Pool : Rule_Pool; Span : Rule_Span) return Resolved_Style;

   function Set_Properties (Pool : Rule_Pool; Span : Rule_Span) return CSS_Property_Set;

   function State_Of
     (Pool : Rule_Pool;
      Span : Rule_Span;
      P    : CSS_Property;
      Part : Slot_Part := First_Part) return Slot_State;

   function Value_Of
     (Pool : Rule_Pool;
      Span : Rule_Span;
      P    : CSS_Property;
      Part : Slot_Part := First_Part) return Value_Ref;

   --  Merge_Into (L, Slots_Of (Pool, Span)), with no list beside L.
   procedure Merge_Into (L : in out Rule_Slots; Pool : Rule_Pool; Span : Rule_Span);

private

   type Slot_List_Access is access Slot_List;

   type Rule_Pool is new Ada.Finalization.Limited_Controlled with record
      Data  : Slot_List_Access := null;
      Last  : Natural := 0;
      --  The arena the pool is bound to; Scope_Values until its first set.
      Bound : Value_Arena := Scope_Values;
   end record;

   overriding procedure Finalize (Pool : in out Rule_Pool);

end Adi.CSS_Styles.Rule_Pools;
