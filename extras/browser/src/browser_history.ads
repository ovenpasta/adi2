--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Containers.Indefinite_Vectors;

with Adi.Core;

--  The back and forward list. A navigation changes it only once its page
--  is in: navigations that overlap, or one that is stopped, leave it as
--  the pages shown made it. No secondary stack: every subprogram but
--  Entry_At, which returns an entry, carries Local_Restrictions =>
--  (No_Secondary_Stack).
package Browser_History is

   type History is private;

   --  The scroll offset an entry was left at; not Known, its fragment.
   type Place (Known : Boolean := False) is record
      case Known is
         when True  => Offset : Adi.Core.Pixel_Type;
         when False => null;
      end case;
   end record;

   --  The entry shown, from 1; 0 before the first page.
   function Position (H : History) return Natural
     with Local_Restrictions => (No_Secondary_Stack);
   function Length (H : History) return Natural
     with Local_Restrictions => (No_Secondary_Stack);
   function Entry_At (H : History; Index : Positive) return String
     with Pre => Index <= Length (H);

   --  The entry shown is left, or read again, at To: a return to it
   --  goes there. Nothing before the first page.
   procedure Leave (H : in out History; To : Place)
     with Local_Restrictions => (No_Secondary_Stack);
   function Place_At (H : History; Index : Positive) return Place
     with Pre                => Index <= Length (H),
          Local_Restrictions => (No_Secondary_Stack);

   --  The entry Back and Forward count from: the one a return in flight
   --  goes to, so two quick clicks go two entries.
   function Base (H : History) return Natural
     with Local_Restrictions => (No_Secondary_Stack);
   function Can_Back (H : History) return Boolean is (Base (H) > 1)
     with Local_Restrictions => (No_Secondary_Stack);
   function Can_Forward (H : History) return Boolean is
     (Base (H) in 1 .. Length (H) - 1)
     with Local_Restrictions => (No_Secondary_Stack);

   --  A navigation starts: to a new entry after the one shown, or back
   --  to the entry Target. It replaces any still in flight.
   procedure Start_New (H : in out History)
     with Local_Restrictions => (No_Secondary_Stack);
   procedure Start_Return (H : in out History; Target : Positive)
     with Pre                => Target <= Length (H),
          Local_Restrictions => (No_Secondary_Stack);

   --  The page of the navigation in flight is in, at Final.
   procedure Arrived (H : in out History; Final : String)
     with Local_Restrictions => (No_Secondary_Stack);

   --  The navigation in flight is dropped.
   procedure Cancel (H : in out History)
     with Local_Restrictions => (No_Secondary_Stack);

private

   type History_Entry (Last : Natural) is record
      URL  : String (1 .. Last);
      Left : Place;
   end record;

   package Entry_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, History_Entry);

   type History is record
      Entries  : Entry_Vectors.Vector;
      Shown    : Natural := 0;
      Pending  : Boolean := False;
      New_One  : Boolean := False;
      Target   : Natural := 0;
   end record;

end Browser_History;
