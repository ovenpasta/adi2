--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Build_Profile;
with Adi.Log;

package body Adi.SDL is

   ---------------------------------------------------------------------------
   --  SDL_Assert
   ---------------------------------------------------------------------------

   procedure SDL_Assert (Result : C_bool; Func_Name : String) is
   begin
      if Adi.Build_Profile.Is_Development and then not Boolean (Result) then
         Adi.Log.Error
           (Func_Name & " failed: " & Interfaces.C.Strings.Value (SDL_GetError));
      end if;
   end SDL_Assert;

end Adi.SDL;
