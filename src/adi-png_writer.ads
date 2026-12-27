--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.SDL.Surface;

--  Pixels written as a PNG file: 8 bits a channel with alpha, each row as
--  its difference from the one above, runs of equal bytes shortened.
package Adi.PNG_Writer is

   --  False when Surface cannot be read or Path cannot be written.
   function Save
     (Surface : Adi.SDL.Surface.SDL_Surface_Ptr;
      Path    : String) return Boolean;

end Adi.PNG_Writer;
