--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Browser_History is

   function Position (H : History) return Natural is (H.Shown);

   function Length (H : History) return Natural is (Natural (H.Entries.Length));

   function Entry_At (H : History; Index : Positive) return String is
     (H.Entries (Index).URL);

   procedure Leave (H : in out History; To : Place) is
   begin
      if H.Shown > 0 then
         H.Entries.Reference (H.Shown).Left := To;
      end if;
   end Leave;

   function Place_At (H : History; Index : Positive) return Place is
     (H.Entries.Constant_Reference (Index).Left);

   function Base (H : History) return Natural is
     (if H.Pending and then not H.New_One then H.Target else H.Shown);

   procedure Start_New (H : in out History) is
   begin
      H.Pending := True;
      H.New_One := True;
      H.Target := 0;
   end Start_New;

   procedure Start_Return (H : in out History; Target : Positive) is
   begin
      H.Pending := True;
      H.New_One := False;
      H.Target := Target;
   end Start_Return;

   procedure Arrived (H : in out History; Final : String) is
   begin
      if not H.Pending then
         return;
      end if;
      if H.New_One then
         while Natural (H.Entries.Length) > H.Shown loop
            H.Entries.Delete_Last;
         end loop;
         H.Entries.Append (History_Entry'(Final'Length, Final, (Known => False)));
         H.Shown := Natural (H.Entries.Length);
      elsif H.Target in 1 .. Natural (H.Entries.Length) then
         H.Shown := H.Target;
         H.Entries.Replace_Element
           (H.Shown, History_Entry'(Final'Length, Final, Place_At (H, H.Shown)));
      end if;
      H.Pending := False;
   end Arrived;

   procedure Cancel (H : in out History) is
   begin
      H.Pending := False;
   end Cancel;

end Browser_History;
