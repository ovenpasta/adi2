--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.JSON;
with Adi.Render;
with Adi.Window;

package Adi.MCP is

   --  This user's IPC directory: adi_mcp-<uid> in the system temp
   --  directory, or adi_mcp in the user's own temp directory on Windows,
   --  which has no uid.
   function Default_Base_Dir return String;

   --  Initialize the MCP command processor for a window. Base_Dir must
   --  be this user's alone; an existing one looser than mode 0700 is
   --  set to 0700 only when it is Default_Base_Dir, and refused
   --  otherwise.
   --  Creates <Base_Dir>/<PID>/ with a "ready" sentinel file, which is
   --  rewritten as the application runs: a directory whose "ready" has
   --  stopped being touched belongs to a process that is gone.
   --  Registers callbacks that poll for commands each frame.
   procedure Initialize
     (Win      : Adi.Window.Window_Handle;
      Base_Dir : String := Default_Base_Dir);

   --  Shut down and clean up the MCP directory.
   procedure Finalize;

   function Is_Active return Boolean;



private

   --  The texture-cache section of perf_stats. Reachable from the testing
   --  child so its schema can be asserted without a running application:
   --  a renamed or dropped field would otherwise only show up against a
   --  live process. Writes one object; the caller supplies the key.
   procedure Write_Texture_Cache
     (W     : in out Adi.JSON.JSON_Writer;
      Stats : Adi.Render.Texture_Stats);

   --  The frame timings and per-frame counters of perf_stats, written as
   --  keys into an object the caller has opened. Reachable from the
   --  testing child for the same reason.
   procedure Write_Frame_Stats
     (W     : in out Adi.JSON.JSON_Writer;
      Stats : Adi.Window.Frame_Stats);

   --  The style_stores section of perf_stats, read from the stores
   --  themselves. Reachable from the testing child for the same reason.
   procedure Write_Style_Stores (W : in out Adi.JSON.JSON_Writer);

   --  Answer the command file Dir/Cmd_Name (cmd_<req_id>.json): delete it
   --  and write Dir/resp_<req_id>.json. The frame handler calls it for
   --  each command it finds. Reachable from the testing child so the
   --  handling of a command file can be asserted without a running
   --  application.
   procedure Process_Command_File
     (Win      : Adi.Window.Window_Handle;
      Dir      : String;
      Cmd_Name : String);

end Adi.MCP;
