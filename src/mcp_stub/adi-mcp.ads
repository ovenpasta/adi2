--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Window;

package Adi.MCP is

   --  Stub: MCP support excluded from this build profile.
   --  All operations are no-ops.

   --  This user's IPC directory: adi_mcp-<uid> in the system temp
   --  directory, or adi_mcp in the user's own temp directory on Windows,
   --  which has no uid.
   function Default_Base_Dir return String;

   procedure Initialize
     (Win      : Adi.Window.Window_Handle;
      Base_Dir : String := Default_Base_Dir);
   procedure Finalize;
   function Is_Active return Boolean;

end Adi.MCP;
