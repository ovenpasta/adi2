--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.SDL;         use Adi.SDL;
with Adi.SDL.Surface; use Adi.SDL.Surface;
with Adi.PNG_Writer;

package body Adi.Screenshot is

   procedure Capture
     (Renderer : SDL_Renderer_Ptr;
      Path     : String)
   is
      Surf : constant SDL_Surface_Ptr :=
        SDL_RenderReadPixels (Renderer, Rect => null);
   begin
      if Surf = null then
         raise Program_Error with "SDL_RenderReadPixels failed";
      end if;

      declare
         Ok : constant Boolean := Adi.PNG_Writer.Save (Surf, Path);
      begin
         SDL_DestroySurface (Surf);
         if not Ok then
            raise Program_Error with "the screenshot could not be written";
         end if;
      end;
   end Capture;

end Adi.Screenshot;
