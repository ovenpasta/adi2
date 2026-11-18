--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Conversion;
with Ada.Strings.Fixed;
with Interfaces.C.Strings;
with System.Storage_Elements;

--  macOS: lstat into the struct stat of 64-bit inodes. That lstat is
--  lstat$INODE64 on x86_64, where plain lstat fills the older struct,
--  and plain lstat on arm64, which has no other; dlsym finds whichever
--  the system has, so one body serves both.
package body Adi.OS.Modes is

   use type Interfaces.Unsigned_16;
   use type Interfaces.Unsigned_32;
   use type System.Address;
   use Interfaces.C;

   --  struct stat: st_mode at byte 4, st_uid at byte 16.
   type Stat_Buffer is array (0 .. 143) of Interfaces.Unsigned_8 with Alignment => 8;

   type Lstat_Function is access function
     (Path : Strings.chars_ptr; Buffer : System.Address) return int
     with Convention => C;

   function To_Lstat is new Ada.Unchecked_Conversion (System.Address, Lstat_Function);

   function C_Dlsym (Handle : System.Address; Name : Strings.chars_ptr) return System.Address
     with Import, Convention => C, External_Name => "dlsym";

   --  RTLD_DEFAULT, ((void *) -2): every image loaded.
   RTLD_Default : constant System.Address :=
     System.Storage_Elements.To_Address
       (System.Storage_Elements."-" (System.Storage_Elements.Integer_Address'Last, 1));

   function Find (Name : String) return System.Address is
      C_Name : Strings.chars_ptr := Strings.New_String (Name);
      Found  : constant System.Address := C_Dlsym (RTLD_Default, C_Name);
   begin
      Strings.Free (C_Name);
      return Found;
   end Find;

   function Lstat_Of return Lstat_Function is
      Inode64 : constant System.Address := Find ("lstat$INODE64");
   begin
      return To_Lstat (if Inode64 /= System.Null_Address then Inode64 else Find ("lstat"));
   end Lstat_Of;

   --  Null when neither is found: every Lookup then finds nothing.
   C_Lstat : constant Lstat_Function := Lstat_Of;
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
      Buffer : aliased Stat_Buffer := [others => 0];
      Got    : constant int := (if C_Lstat = null then -1 else C_Lstat (C_Path, Buffer'Address));
      Mode   : Interfaces.Unsigned_16 with Import, Address => Buffer (4)'Address;
      Uid    : Interfaces.Unsigned_32 with Import, Address => Buffer (16)'Address;
   begin
      Strings.Free (C_Path);
      if Got /= 0 then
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
