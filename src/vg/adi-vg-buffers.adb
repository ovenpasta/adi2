--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Deallocation;

package body Adi.VG.Buffers with SPARK_Mode is

   Initial_Size : constant := 16;

   procedure Free_Data is
     new Ada.Unchecked_Deallocation (Elements, Elements_Access);

   procedure Reserve (B : in out Buffer; Extra : Size) is
      Count  : constant Size := B.Count;
      Wanted : constant Size := Count + Extra;
      Old    : constant Size := (if B.Data = null then 0 else B.Data'Last);
      Grown  : Elements_Access;
   begin
      if Wanted > Old then
         Grown := new Elements'
           (1 .. (if Old > Max_Count / 2 then Max_Count
                  else Size'Max (Size'Max (Wanted, 2 * Old),
                                 Size'Min (Initial_Size, Max_Count)))
              => Default);
         if B.Data /= null then
            Grown (1 .. Count) := B.Data (1 .. Count);
         end if;
         B.Count := 0;
         Free_Data (B.Data);
         B := (Data => Grown, Count => Count);
      end if;
   end Reserve;

   procedure Append (B : in out Buffer; Item : Element) is
   begin
      if B.Count < Max_Count then
         if B.Data = null or else B.Count = B.Data'Last then
            Reserve (B, 1);
         end if;
         B.Count := B.Count + 1;
         B.Data (B.Count) := Item;
      end if;
   end Append;

   procedure Resize (B : in out Buffer; Count : Size) is
      Old : constant Size := B.Count;
   begin
      if Count > Old then
         Reserve (B, Count - Old);
         B.Count := Count;
         B.Data (Old + 1 .. Count) := [others => Default];
      else
         B.Count := Count;
      end if;
   end Resize;

   procedure Clear (B : in out Buffer) is
   begin
      B.Count := 0;
   end Clear;

   procedure Free (B : in out Buffer) is
   begin
      B.Count := 0;
      Free_Data (B.Data);
   end Free;

end Adi.VG.Buffers;
