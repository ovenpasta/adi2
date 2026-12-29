--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Directories;
with Ada.Exceptions;
with Adi.App;
with Adi_Android_Programs;
with Android_App;
with Android_Log;
with Interfaces.C.Strings;

package body Adi_Android_Main is

   use Interfaces.C;
   use Interfaces.C.Strings;

   Tag : constant String := "adi";

   --  Read by Java's main thread. Set by code, not by the elaboration,
   --  which that thread may come before.
   Running : Boolean with Atomic, Import, Convention => C,
     External_Name => "adi_android_running";

   procedure Elaborate
     with Import, Convention => C, External_Name => "maininit";

   --  Null-terminated; the string is SDL's
   function SDL_GetAndroidInternalStoragePath return chars_ptr
     with Import, Convention => C,
          External_Name => "SDL_GetAndroidInternalStoragePath";

   procedure Run_Program (Argc : int; Argv : System.Address);
   procedure Abort_With (E : Ada.Exceptions.Exception_Occurrence) with No_Return;

   procedure Run_Program (Argc : int; Argv : System.Address) is
      Args : constant chars_ptr_array (0 .. size_t (Argc))
        with Import, Address => Argv;
      Name : constant String :=
        (if Argc > 1 then Value (Args (1)) else Adi_Android_Programs.First);
   begin
      Android_Log.Log_Unhandled_Exceptions (Tag);
      Android_Log.Redirect_Standard_Output (Tag);

      --  Where AdiActivity unpacked the assets, and SDL's pref path
      Ada.Directories.Set_Directory
        (Value (SDL_GetAndroidInternalStoragePath));

      Android_Log.Put ("program " & Name & " starts", Tag => Tag);
      Running := True;
      Adi_Android_Programs.Run (Name);
      Running := False;
      Android_Log.Put ("program " & Name & " ended", Tag => Tag);
   end Run_Program;

   ----------------
   -- Abort_With --
   ----------------

   --  Logs E and ends the process with Android's crash report, which has it
   --  as well.
   procedure Abort_With (E : Ada.Exceptions.Exception_Occurrence) is
      procedure Set_Abort_Message (Text : System.Address)
        with Import, Convention => C, External_Name => "android_set_abort_message";
      procedure C_Abort
        with Import, Convention => C, External_Name => "abort", No_Return;

      Text : constant String :=
        "unhandled Ada exception: " & Ada.Exceptions.Exception_Information (E) & ASCII.NUL;
   begin
      Android_Log.Put (Text (Text'First .. Text'Last - 1), Android_Log.Fatal, Tag);
      Set_Abort_Message (Text'Address);
      C_Abort;
   end Abort_With;

   --------------
   -- SDL_Main --
   --------------

   --  Nothing here may need the elaboration that it starts. An exception must
   --  not reach Java: on armeabi-v7a the process would hang, unlogged.
   function SDL_Main (Argc : int; Argv : System.Address) return int is
   begin
      Android_App.Initialize (Elaborate'Access);
      Run_Program (Argc, Argv);
      return 0;
   exception
      when E : others =>
         Abort_With (E);
   end SDL_Main;

   -------------------
   -- Request_Close --
   -------------------

   function Request_Close
     (Env, Class : System.Address) return unsigned_char
   is
      pragma Unreferenced (Env, Class);
   begin
      if not Running then
         return 0;
      end if;
      Adi.App.Request_Quit;
      return 1;
   exception
      when others =>
         return 0;
   end Request_Close;

end Adi_Android_Main;
