--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Build_Profile;
with Adi.Value_Arenas;

package body Adi.Resolved_Styles.Testing is

   procedure Set_Entry_Cap (Entries : Positive) is
   begin
      Adi.Resolved_Styles.Lower_Cap (Entries);
   end Set_Entry_Cap;

   function Cap_Lowers return Boolean is (Adi.Build_Profile.Is_Development);

   function Default_Entry_Cap return Positive is (Adi.Resolved_Styles.Cap_Entries);

   function V (A : Arena) return Adi.Value_Arenas.Value_Arena is
     (Adi.Value_Arenas.Value_Arena (A));

   function Intern_Into (A : Arena; S : Resolved_Style) return Resolved_Handle is
     (Intern_In (V (A), S));

   function Region_Entries (A : Arena) return Natural is
     (Adi.Value_Arenas.Resolved_Entries (V (A)));
   function Region_Bytes (A : Arena) return Natural is
     (Adi.Value_Arenas.Resolved_Bytes (V (A)));
   function All_Region_Entries return Natural is (Adi.Value_Arenas.All_Resolved_Entries);
   function All_Region_Bytes return Natural is (Adi.Value_Arenas.All_Resolved_Bytes);

   function Region_Entry_Bytes return Natural is (Adi.Resolved_Styles.Region_Entry_Bytes);

   function Allocated_Regions return Natural is (Adi.Resolved_Styles.Allocated_Regions);
   function Allocated_Region_Bytes return Natural is
     (Adi.Resolved_Styles.Allocated_Region_Cells * Resolved_Style'Max_Size_In_Storage_Elements);

   function Index_Of (H : Resolved_Handle) return Natural is (H.Index);
   function Gen_Of (H : Resolved_Handle) return Natural is (H.Gen);
   function Handle (Index, Gen : Natural) return Resolved_Handle is
     ((Index => Index, Gen => Gen));

end Adi.Resolved_Styles.Testing;
