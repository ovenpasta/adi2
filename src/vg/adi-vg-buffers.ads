--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  An array that grows, its elements read and written in place. Cleared, it
--  keeps its storage. Its owner frees it: GNATprove reports one that does not.
generic
   type Element is private;
   Default : Element;
   --  Elements past it are not added.
   Max_Count : Positive := 2 ** 26;
package Adi.VG.Buffers with SPARK_Mode, Always_Terminates is

   subtype Size is Natural range 0 .. Max_Count;
   type Elements is array (Positive range <>) of Element;
   type Elements_Access is access Elements;

   type Buffer is record
      --  Data (1 .. Count) is in use.
      Data  : Elements_Access;
      Count : Size := 0;
   end record
     with Predicate =>
       (if Buffer.Data = null then Buffer.Count = 0
        else Buffer.Data'First = 1
          and then Buffer.Data'Last in Buffer.Count .. Max_Count);

   --  Room for Extra elements past Count.
   procedure Reserve (B : in out Buffer; Extra : Size)
     with Pre  => B.Count <= Max_Count - Extra,
          Post => B.Count = B.Count'Old
            and then
              (if Extra > 0 then B.Data /= null
                 and then B.Data'Last >= B.Count + Extra);

   procedure Append (B : in out Buffer; Item : Element)
     with Inline,
          Post => B.Count = Size'Min (B.Count'Old, Max_Count - 1) + 1;

   --  Count set to Size, the elements added Default.
   procedure Resize (B : in out Buffer; Count : Size)
     with Post => B.Count = Count;

   procedure Clear (B : in out Buffer)
     with Inline, Post => B.Count = 0;

   procedure Free (B : in out Buffer)
     with Post => B.Data = null and then B.Count = 0;

end Adi.VG.Buffers;
