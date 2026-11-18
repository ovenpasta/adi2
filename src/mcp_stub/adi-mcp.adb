--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.OS;
with Adi.OS.Modes;

package body Adi.MCP is

   function Default_Base_Dir return String is
     (Adi.OS.Temp_Path
        (if Adi.OS.Modes.Supported
         then "adi_mcp-" & Adi.OS.Modes.User_Id
         else "adi_mcp"));

   procedure Initialize
     (Win      : Adi.Window.Window_Handle;
      Base_Dir : String := Default_Base_Dir)
   is
      pragma Unreferenced (Win, Base_Dir);
   begin
      null;
   end Initialize;

   procedure Finalize is
   begin
      null;
   end Finalize;

   function Is_Active return Boolean is
   begin
      return False;
   end Is_Active;

end Adi.MCP;
