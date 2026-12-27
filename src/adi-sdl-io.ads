--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Interfaces.C.Strings;
with System;

package Adi.SDL.IO is

   ---------------------------------------------------------------------------
   --  Opaque Types
   ---------------------------------------------------------------------------

   type SDL_IOStream is limited null record;
   type SDL_IOStream_Ptr is access all SDL_IOStream;

   function SDL_IOFromConstMem
     (Mem  : System.Address;
      Size : size_t) return SDL_IOStream_Ptr
      with Import        => True,
           Convention    => C,
           External_Name => "SDL_IOFromConstMem";

   --  A file's bytes, with a 0 after them; Datasize is how many. Null on
   --  failure. Free with SDL_free.
   function SDL_LoadFile
     (File     : Interfaces.C.Strings.chars_ptr;
      Datasize : access Interfaces.C.size_t) return System.Address
     with Import => True,
          Convention => C,
          External_Name => "SDL_LoadFile";

   --  False on failure.
   function SDL_SaveFile
     (File     : Interfaces.C.Strings.chars_ptr;
      Data     : System.Address;
      Datasize : Interfaces.C.size_t) return C_bool
     with Import => True,
          Convention => C,
          External_Name => "SDL_SaveFile";

   function SDL_CloseIO
     (Context : SDL_IOStream_Ptr) return C_bool
      with Import        => True,
           Convention    => C,
           External_Name => "SDL_CloseIO";

end Adi.SDL.IO;
