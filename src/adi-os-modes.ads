--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  File modes and owners, where the platform has them. POSIX does;
--  Windows does not, and there Supported is False, Lookup reports no
--  mode and no owner, and Set_Mode fails. Each platform has its own
--  body, under config/: Linux, through statx (glibc 2.28 or later), and
--  macOS. Other POSIX systems build config/posix, the Linux one, and
--  are not supported.
package Adi.OS.Modes is

   function Supported return Boolean;

   --  The user this process runs as, in decimal; "" where there is no
   --  uid.
   function User_Id return String;

   type Entry_Kind is (Missing, Directory, Symbolic_Link, Other);

   type Status is record
      Kind : Entry_Kind := Missing;
      --  The permission bits, setuid, setgid and sticky among them.
      Mode : Natural := 0;
      --  Owned by the user this process runs as.
      Mine : Boolean := False;
   end record;

   --  Path itself, a symbolic link not followed. Missing when it cannot
   --  be read.
   function Lookup (Path : String) return Status;

   --  A new directory at Path, of Mode as the umask narrows it. False
   --  when none is made, Path existing included.
   function Make_Directory (Path : String; Mode : Natural) return Boolean;

   --  Path's mode set to Mode, a symbolic link followed.
   function Set_Mode (Path : String; Mode : Natural) return Boolean;

end Adi.OS.Modes;
