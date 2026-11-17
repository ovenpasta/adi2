--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Containers.Indefinite_Vectors;

--  The back and forward list. A navigation changes it only once its page
--  is in: navigations that overlap, or one that is stopped, leave it as
--  the pages shown made it.
package Browser_History is

   type History is private;

   --  The entry shown, from 1; 0 before the first page.
   function Position (H : History) return Natural;
   function Length (H : History) return Natural;
   function Entry_At (H : History; Index : Positive) return String
     with Pre => Index <= Length (H);

   --  The entry Back and Forward count from: the one a return in flight
   --  goes to, so two quick clicks go two entries.
   function Base (H : History) return Natural;
   function Can_Back (H : History) return Boolean is (Base (H) > 1);
   function Can_Forward (H : History) return Boolean is
     (Base (H) in 1 .. Length (H) - 1);

   --  A navigation starts: to a new entry after the one shown, or back
   --  to the entry Target. It replaces any still in flight.
   procedure Start_New (H : in out History);
   procedure Start_Return (H : in out History; Target : Positive)
     with Pre => Target <= Length (H);

   --  The page of the navigation in flight is in, at Final.
   procedure Arrived (H : in out History; Final : String);

   --  The navigation in flight is dropped.
   procedure Cancel (H : in out History);

private

   package String_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);

   type History is record
      Entries  : String_Vectors.Vector;
      Shown    : Natural := 0;
      Pending  : Boolean := False;
      New_One  : Boolean := False;
      Target   : Natural := 0;
   end record;

end Browser_History;
