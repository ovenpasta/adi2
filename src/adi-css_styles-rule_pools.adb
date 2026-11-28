--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Deallocation;

package body Adi.CSS_Styles.Rule_Pools is

   procedure Free is new Ada.Unchecked_Deallocation (Slot_List, Slot_List_Access);

   --  The block's first room, in slots.
   First_Room : constant := 256;

   procedure Add (Pool : in out Rule_Pool; L : Rule_Slots; Span : out Rule_Span) is
   begin
      if L.Count = 0 then
         Span := Empty_Span;
         return;
      end if;
      if Pool.Data = null or else Pool.Last + L.Count > Pool.Data'Length then
         declare
            Room  : constant Positive :=
              Positive'Max
                (Pool.Last + L.Count,
                 (if Pool.Data = null then First_Room else 2 * Pool.Data'Length));
            Grown : constant Slot_List_Access := new Slot_List (1 .. Room);
         begin
            if Pool.Data /= null then
               Grown (1 .. Pool.Last) := Pool.Data (1 .. Pool.Last);
               Free (Pool.Data);
            end if;
            Pool.Data := Grown;
         end;
      end if;
      Pool.Data (Pool.Last + 1 .. Pool.Last + L.Count) := L.Items (1 .. L.Count);
      Span := (First => Pool.Last + 1, Count => L.Count);
      Pool.Last := Pool.Last + L.Count;
   end Add;

   procedure Clear (Pool : in out Rule_Pool) is
   begin
      Pool.Last := 0;
   end Clear;

   procedure Move (From : in out Rule_Pool; Into : in out Rule_Pool) is
   begin
      Free (Into.Data);
      Into.Data := From.Data;
      Into.Last := From.Last;
      From.Data := null;
      From.Last := 0;
   end Move;

   function Slot_Total (Pool : Rule_Pool) return Natural is (Pool.Last);

   function Held_Bytes (Pool : Rule_Pool) return Natural is
     (if Pool.Data = null then 0
      else Pool.Data'Length * Prop_Slot'Max_Size_In_Storage_Elements);

   function Slots_Of (Pool : Rule_Pool; Span : Rule_Span) return Rule_Slots is
   begin
      return L : Rule_Slots do
         if Span.Count > 0 then
            L.Count := Span.Count;
            L.Items (1 .. Span.Count) := Pool.Data (Span.First .. Span.First + Span.Count - 1);
         end if;
      end return;
   end Slots_Of;

   function Resolve (Pool : Rule_Pool; Span : Rule_Span) return Resolved_Style is
     (if Span.Count = 0 then Resolve (Empty_Rule_Slots)
      else Resolve_List (Pool.Data (Span.First .. Span.First + Span.Count - 1)));

   function Set_Properties (Pool : Rule_Pool; Span : Rule_Span) return CSS_Property_Set is
     (if Span.Count = 0 then [others => False]
      else Set_Properties (Pool.Data (Span.First .. Span.First + Span.Count - 1)));

   function Where
     (Pool : Rule_Pool; Span : Rule_Span; P : CSS_Property; Part : Slot_Part) return Natural is
     (if Span.Count = 0 then 0
      else Find (Pool.Data (Span.First .. Span.First + Span.Count - 1), P, Part));

   function State_Of
     (Pool : Rule_Pool;
      Span : Rule_Span;
      P    : CSS_Property;
      Part : Slot_Part := First_Part) return Slot_State
   is
      I : constant Natural := Where (Pool, Span, P, Part);
   begin
      return (if I = 0 then Absent
              elsif Pool.Data (I).Op = Clear_Value then Cleared
              else Valued);
   end State_Of;

   function Value_Of
     (Pool : Rule_Pool;
      Span : Rule_Span;
      P    : CSS_Property;
      Part : Slot_Part := First_Part) return Value_Ref
   is
      I : constant Natural := Where (Pool, Span, P, Part);
   begin
      return (if I = 0 then No_Value_Ref else Pool.Data (I).Val);
   end Value_Of;

   procedure Merge_Into (L : in out Rule_Slots; Pool : Rule_Pool; Span : Rule_Span) is
   begin
      if Span.Count > 0 then
         Merge_Slots (L, Pool.Data (Span.First .. Span.First + Span.Count - 1));
      end if;
   end Merge_Into;

   overriding procedure Finalize (Pool : in out Rule_Pool) is
   begin
      Free (Pool.Data);
      Pool.Last := 0;
   end Finalize;

end Adi.CSS_Styles.Rule_Pools;
