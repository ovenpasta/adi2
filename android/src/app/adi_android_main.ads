--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

with Interfaces.C;
with System;

--  What AdiActivity and SDL's Java part call in libmain.so. Compiled into
--  every app, with the programs in Adi_Android_Programs, which the
--  Makefile generates.
package Adi_Android_Main is

   --  Runs the program that Argv (1) names, or the first. AdiActivity calls
   --  it once in a process, in a thread of its own, which becomes Ada's
   --  environment task. It elaborates the library before anything else.
   function SDL_Main
     (Argc : Interfaces.C.int; Argv : System.Address) return Interfaces.C.int
   with Export, Convention => C, External_Name => "SDL_main";

   --  The back button, in Java's main thread: asks the running program to
   --  close its window, as a desktop's close button does. False when there
   --  is none.
   function Request_Close
     (Env, Class : System.Address) return Interfaces.C.unsigned_char
   with Export, Convention => C,
        External_Name => "Java_adi_android_AdiActivity_requestClose";

end Adi_Android_Main;
