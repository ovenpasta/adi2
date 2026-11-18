--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Directories;

--  Windows: no POSIX modes or owners.
package body Adi.OS.Modes is

   function Supported return Boolean is (False);

   function User_Id return String is ("");

   function Lookup (Path : String) return Status is
      use type Ada.Directories.File_Kind;
   begin
      if not Ada.Directories.Exists (Path) then
         return (others => <>);
      end if;
      return (Kind => (if Ada.Directories.Kind (Path) = Ada.Directories.Directory
                       then Directory else Other),
              others => <>);
   exception
      when others =>
         return (others => <>);
   end Lookup;

   function Make_Directory (Path : String; Mode : Natural) return Boolean is
      pragma Unreferenced (Mode);
   begin
      if Ada.Directories.Exists (Path) then
         return False;
      end if;
      Ada.Directories.Create_Directory (Path);
      return True;
   exception
      when others =>
         return False;
   end Make_Directory;

   function Set_Mode (Path : String; Mode : Natural) return Boolean is
      pragma Unreferenced (Path, Mode);
   begin
      return False;
   end Set_Mode;

end Adi.OS.Modes;
