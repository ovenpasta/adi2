--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Fixed;
with Adi.Log;
with Interfaces.C.Strings;
with System;

--  Linux: statx, whose struct has one layout on every architecture.
--  config/posix serves every target that is not Windows or macOS, and
--  this body assumes it is Linux: other POSIX systems have no statx.
package body Adi.OS.Modes is

   use type Interfaces.Unsigned_16;
   use type Interfaces.Unsigned_32;
   use Interfaces.C;

   AT_FDCWD            : constant int := -100;
   AT_SYMLINK_NOFOLLOW : constant int := 16#100#;
   STATX_TYPE          : constant unsigned := 1;
   STATX_MODE          : constant unsigned := 2;
   STATX_UID           : constant unsigned := 8;

   --  struct statx: stx_uid at byte 20, stx_mode at byte 28.
   type Statx_Buffer is array (0 .. 255) of Interfaces.Unsigned_8 with Alignment => 8;

   function C_Statx
     (Dir_Fd : int; Path : Strings.chars_ptr; Flags : int; Mask : unsigned;
      Buffer : System.Address) return int
     with Import, Convention => C, External_Name => "statx";
   function C_Getuid return unsigned
     with Import, Convention => C, External_Name => "getuid";
   function C_Mkdir (Path : Strings.chars_ptr; Mode : unsigned) return int
     with Import, Convention => C, External_Name => "mkdir";
   function C_Chmod (Path : Strings.chars_ptr; Mode : unsigned) return int
     with Import, Convention => C, External_Name => "chmod";

   function Supported return Boolean is (True);

   function User_Id return String is
     (Ada.Strings.Fixed.Trim (C_Getuid'Image, Ada.Strings.Left));

   function Lookup (Path : String) return Status is
      C_Path : Strings.chars_ptr := Strings.New_String (Path);
      Buffer : aliased Statx_Buffer := [others => 0];
      Got    : constant int :=
        C_Statx (AT_FDCWD, C_Path, AT_SYMLINK_NOFOLLOW,
                 STATX_TYPE or STATX_MODE or STATX_UID, Buffer'Address);
      Mask   : Interfaces.Unsigned_32 with Import, Address => Buffer (0)'Address;
      Uid    : Interfaces.Unsigned_32 with Import, Address => Buffer (20)'Address;
      Mode   : Interfaces.Unsigned_16 with Import, Address => Buffer (28)'Address;
      Wanted : constant Interfaces.Unsigned_32 :=
        Interfaces.Unsigned_32 (STATX_TYPE or STATX_MODE or STATX_UID);
   begin
      Strings.Free (C_Path);
      if Got /= 0 then
         return (others => <>);
      elsif (Mask and Wanted) /= Wanted then
         Adi.Log.Error ("statx gave no type, mode or owner for " & Path & ": taken as missing");
         return (others => <>);
      end if;
      return (Kind => (case Mode and 8#170000# is
                          when 8#040000# => Directory,
                          when 8#120000# => Symbolic_Link,
                          when others    => Other),
              Mode => Natural (Mode and 8#7777#),
              Mine => Uid = Interfaces.Unsigned_32 (C_Getuid));
   end Lookup;

   function Make_Directory (Path : String; Mode : Natural) return Boolean is
      C_Path : Strings.chars_ptr := Strings.New_String (Path);
      Made   : constant Boolean := C_Mkdir (C_Path, unsigned (Mode)) = 0;
   begin
      Strings.Free (C_Path);
      return Made;
   end Make_Directory;

   function Set_Mode (Path : String; Mode : Natural) return Boolean is
      C_Path : Strings.chars_ptr := Strings.New_String (Path);
      Set    : constant Boolean := C_Chmod (C_Path, unsigned (Mode)) = 0;
   begin
      Strings.Free (C_Path);
      return Set;
   end Set_Mode;

end Adi.OS.Modes;
