--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles.Testing;

--  Instrumentation the tests need and applications do not.
package Adi.Resolved_Styles.Testing is

   --  The cap the store clears at (Lower_Cap). Lowering it puts the
   --  eviction path within reach of a handful of distinct styles. A
   --  development build alone honours it (Cap_Lowers).
   procedure Set_Entry_Cap (Entries : Positive);
   function Cap_Lowers return Boolean;

   --  What the cap is when nothing has moved it.
   function Default_Entry_Cap return Positive;

   ---------------------------------------------------------------------
   --  Regions, by the arenas of Adi.CSS_Styles.Testing.
   ---------------------------------------------------------------------

   subtype Arena is Adi.CSS_Styles.Testing.Arena;

   --  Intern_In.
   function Intern_Into (A : Arena; S : Resolved_Style) return Resolved_Handle;

   --  What A's region holds (Adi.Value_Arenas.Resolved_Entries and
   --  Resolved_Bytes), and every region together.
   function Region_Entries (A : Arena) return Natural;
   function Region_Bytes (A : Arena) return Natural;
   function All_Region_Entries return Natural;
   function All_Region_Bytes return Natural;

   --  What A region's entry is charged.
   function Region_Entry_Bytes return Natural;

   --  The regions allocated and not yet freed, and the bytes of the
   --  cells their blocks hold, as Adi.Resolved_Styles counts its own
   --  allocations and frees (not Adi.Value_Arenas' counts, which a
   --  release zeroes whether or not anything is freed).
   function Allocated_Regions return Natural;
   function Allocated_Region_Bytes return Natural;

   --  A handle's two fields, and the handle with those fields.
   function Index_Of (H : Resolved_Handle) return Natural;
   function Gen_Of (H : Resolved_Handle) return Natural;
   function Handle (Index, Gen : Natural) return Resolved_Handle;

end Adi.Resolved_Styles.Testing;
