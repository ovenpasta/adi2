--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Value_Arenas is

   type Arena_State is record
      Open     : Boolean := False;
      Bytes    : Natural := 0;
      Refusals : Natural := 0;
      Resolved_Entries : Natural := 0;
      Resolved_Bytes   : Natural := 0;
   end record;

   States      : array (Arena_Number) of Arena_State;
   Last_Opened : Value_Arena := Global_Values;

   --  The open arenas' resolved entries and bytes together.
   Total_Resolved_Entries, Total_Resolved_Bytes : Natural := 0;

   --  Arena's resolved counts taken out of the totals, as it is emptied.
   procedure Forget_Resolved (Arena : Arena_Number) is
   begin
      Total_Resolved_Entries := Total_Resolved_Entries - States (Arena).Resolved_Entries;
      Total_Resolved_Bytes := Total_Resolved_Bytes - States (Arena).Resolved_Bytes;
   end Forget_Resolved;

   Hooks   : array (1 .. Max_Release_Hooks) of Release_Hook;
   N_Hooks : Natural := 0;

   procedure Enter (Arena : Value_Arena; Saved : out Value_Arena) is
   begin
      Saved := Target;
      Target := Destination (Arena);
   end Enter;

   procedure Leave (Saved : Value_Arena) is
   begin
      Target := Destination (Saved);
   end Leave;

   overriding procedure Initialize (S : in out Write_Scope) is
   begin
      Enter (S.Arena, S.Saved);
   end Initialize;

   overriding procedure Finalize (S : in out Write_Scope) is
   begin
      Leave (S.Saved);
   end Finalize;

   function Open return Value_Arena is
   begin
      if Live = Max_Live_Arenas then
         return Global_Values;
      end if;
      for Tries in Arena_Number loop
         Last_Opened :=
           (if Last_Opened in 1 .. Arena_Number'Last - 1 then Last_Opened + 1 else 1);
         if not States (Last_Opened).Open then
            States (Last_Opened) := (Open => True, others => 0);
            Live := Live + 1;
            return Last_Opened;
         end if;
      end loop;
      return Global_Values;
   end Open;

   procedure Release (Arena : in out Value_Arena) is
   begin
      if Arena in Arena_Number and then States (Arena).Open then
         Forget_Resolved (Arena);
         States (Arena) := (others => <>);
         Live := Live - 1;
         for I in 1 .. N_Hooks loop
            Hooks (I) (Arena);
         end loop;
      end if;
      Arena := Global_Values;
   end Release;

   procedure Empty (Arena : Value_Arena) is
   begin
      if Arena in Arena_Number and then States (Arena).Open then
         Forget_Resolved (Arena);
         States (Arena) := (Open => True, others => 0);
         for I in 1 .. N_Hooks loop
            Hooks (I) (Arena);
         end loop;
      end if;
   end Empty;

   function Is_Open (Arena : Value_Arena) return Boolean is
     (Arena in Arena_Number and then States (Arena).Open);

   function Charge (Arena : Value_Arena; Bytes : Natural) return Boolean is
   begin
      if not Is_Open (Arena) then
         return False;
      elsif Bytes > Max_Arena_Bytes - States (Arena).Bytes then
         States (Arena).Refusals := States (Arena).Refusals + 1;
         return False;
      end if;
      States (Arena).Bytes := States (Arena).Bytes + Bytes;
      return True;
   end Charge;

   function Take (Arena : Value_Arena; Held, Bytes : Natural) return Boolean is
   begin
      if Held >= Max_Arena_Values then
         if Is_Open (Arena) then
            States (Arena).Refusals := States (Arena).Refusals + 1;
         end if;
         return False;
      end if;
      return Charge (Arena, Bytes);
   end Take;

   function Charged_Bytes (Arena : Value_Arena) return Natural is
     (if Is_Open (Arena) then States (Arena).Bytes else 0);

   function Refusals (Arena : Value_Arena) return Natural is
     (if Is_Open (Arena) then States (Arena).Refusals else 0);

   procedure Count_Resolved (Arena : Arena_Number; Entries, Bytes : Natural) is
   begin
      if States (Arena).Open then
         Forget_Resolved (Arena);
         States (Arena).Resolved_Entries := Entries;
         States (Arena).Resolved_Bytes := Bytes;
         Total_Resolved_Entries := Total_Resolved_Entries + Entries;
         Total_Resolved_Bytes := Total_Resolved_Bytes + Bytes;
      end if;
   end Count_Resolved;

   function Resolved_Entries (Arena : Value_Arena) return Natural is
     (if Is_Open (Arena) then States (Arena).Resolved_Entries else 0);

   function Resolved_Bytes (Arena : Value_Arena) return Natural is
     (if Is_Open (Arena) then States (Arena).Resolved_Bytes else 0);

   function All_Resolved_Entries return Natural is (Total_Resolved_Entries);
   function All_Resolved_Bytes return Natural is (Total_Resolved_Bytes);

   procedure Add_Release_Hook (Hook : not null Release_Hook) is
   begin
      N_Hooks := N_Hooks + 1;
      Hooks (N_Hooks) := Hook;
   end Add_Release_Hook;

   function Hook_Count return Natural is (N_Hooks);

end Adi.Value_Arenas;
