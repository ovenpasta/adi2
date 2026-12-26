--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Calendar;
with Ada.Characters.Handling;
with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with GNAT.OS_Lib;

with Adi.App;
with Adi.Clock;
with Adi.Core;                   use Adi.Core;
with Adi.Font;
with Adi.CSS_Styles;             use Adi.CSS_Styles;
with Adi.CSS_Calc;
with Adi.Resolved_Styles;
with Adi.Value_Arenas;
with Adi.Screenshot;
with Adi.SDL.Events;             use Adi.SDL.Events;
with Adi.Texture_Cache;
with Adi.SDL.Render;             use Adi.SDL.Render;
with Adi.SDL.Video;
with Adi.Widget;                 use Adi.Widget;
with Adi.Widget.Introspection;   use Adi.Widget.Introspection;
with Adi.Widget.Label;
with Adi.Widget.Text_Input;
with Adi.Widget.Text_Editor;
with Adi.Widget.Html_View;
with Adi.Widget_Properties;
with Adi.Widget_Styles;          use Adi.Widget_Styles;
with Ada.Exceptions;
with Adi.Log;
with Adi.OS;
with Adi.OS.Modes;

package body Adi.MCP is

   use type Adi.JSON.JSON_Integer;

   procedure Write_Frame_Stats
     (W     : in out Adi.JSON.JSON_Writer;
      Stats : Adi.Window.Frame_Stats)
   is
      procedure Count (Key : String; Value : Natural) is
      begin
         W.Key_Value (Key, Adi.JSON.JSON_Integer (Value));
      end Count;
   begin
      Count ("frame_no", Stats.Frame_No);
      Count ("render_us", Stats.Render_Us);
      Count ("update_us", Stats.Update_Us);
      Count ("layout_us", Stats.Layout_Us);
      Count ("draw_us", Stats.Draw_Us);
      Count ("present_us", Stats.Present_Us);
      W.Key_Value ("last_dt_ms", Long_Float (Float (Stats.Last_DT) * 1000.0));
      Count ("layout_count", Stats.Layout_Count);

      --  style_hits, style_memo_hits and style_computes partition
      --  style_resolves: the per-widget cache, the global memo and the
      --  cascade, over the whole frame.
      Count ("style_resolves", Stats.Style_Resolves);
      Count ("style_hits", Stats.Style_Hits);
      Count ("style_memo_hits", Stats.Style_Memo_Hits);
      Count ("style_computes", Stats.Style_Computes);
      Count ("layout_calls", Stats.Layout_Calls);
      Count ("layout_skips", Stats.Layout_Skips);
      Count ("pref_calls", Stats.Pref_Calls);
      Count ("pref_hits", Stats.Pref_Hits);

      Count ("tick_visits", Stats.Tick_Visits);

      --  A layer above them: the styles a (tag, classes, id) triple
      --  folds to, answered from Adi.CSS_Source's memo or recomputed.
      Count ("selector_memo_hits", Stats.Selector_Memo_Hits);
      Count ("selector_memo_misses", Stats.Selector_Memo_Misses);

      if Stats.Last_DT > 0.0 then
         W.Key_Value ("fps",
           Long_Float (Float'Min (9999.0, 1.0 / Float (Stats.Last_DT))));
      else
         W.Key_Value ("fps", Long_Float (0.0));
      end if;
   end Write_Frame_Stats;

   --  What the style stores are holding, right now. Every one of them
   --  is interned and none of them evicts except the resolved store, so
   --  a count that keeps climbing across a steady scene names the store
   --  something is feeding.
   procedure Write_Style_Stores (W : in out Adi.JSON.JSON_Writer) is
      --  A byte figure reaches the wire at the width it is kept in.
      --  Adi.Font.Byte_Count runs past what Natural holds, and the
      --  budget behind it is the application's to set.
      procedure Store (Name  : String;
                       Count : Natural;
                       Bytes : Adi.JSON.JSON_Integer) is
      begin
         W.Key (Name);
         W.Start_Object;
         W.Key_Value ("count", Adi.JSON.JSON_Integer (Count));
         W.Key_Value ("bytes", Bytes);
         W.End_Object;
      end Store;

      procedure Store (Name : String; Count, Bytes : Natural) is
      begin
         Store (Name, Count, Adi.JSON.JSON_Integer (Bytes));
      end Store;

      procedure Store (Name : String; Count, Bytes, Held : Natural) is
      begin
         W.Key (Name);
         W.Start_Object;
         W.Key_Value ("count", Adi.JSON.JSON_Integer (Count));
         W.Key_Value ("bytes", Adi.JSON.JSON_Integer (Bytes));
         W.Key_Value ("held_bytes", Adi.JSON.JSON_Integer (Held));
         W.End_Object;
      end Store;
   begin
      W.Key ("style_stores");
      W.Start_Object;
      Store ("rule_sets",
             Adi.CSS_Styles.Interned_Rule_Sets,
             Adi.CSS_Styles.Interned_Rule_Bytes);
      Store ("styles",
             Adi.Widget_Styles.Interned_Styles,
             Adi.Widget_Styles.Interned_Style_Bytes);
      Store ("resolved",
             Adi.Resolved_Styles.Entry_Count,
             Adi.Resolved_Styles.Entry_Bytes);
      --  What the documents' regions hold, all of them together: each
      --  goes with its document, outside the store's count and cap.
      Store ("resolved_documents",
             Adi.Value_Arenas.All_Resolved_Entries,
             Adi.Value_Arenas.All_Resolved_Bytes);
      Store ("text",
             Adi.CSS_Styles.Interned_Texts,
             Adi.CSS_Styles.Interned_Text_Bytes);
      Store ("gradients",
             Adi.CSS_Styles.Interned_Gradients,
             Adi.CSS_Styles.Interned_Gradient_Bytes);
      Store ("paints",
             Adi.CSS_Styles.Interned_Paints,
             Adi.CSS_Styles.Interned_Paint_Bytes,
             Adi.CSS_Styles.Store_Statistics.Held_Bytes
               (Adi.CSS_Styles.Store_Statistics.Paint_Store));
      Store ("dash_arrays",
             Adi.CSS_Styles.Interned_Dash_Arrays,
             Adi.CSS_Styles.Interned_Dash_Array_Bytes);
      Store ("calc",
             Adi.CSS_Calc.Node_Count,
             Adi.CSS_Calc.Node_Bytes);

      --  The per-type value stores, each under its type, the paint store
      --  being paints above: bytes its entries, held_bytes its
      --  containers, the entries among them.
      declare
         package Stats renames Adi.CSS_Styles.Store_Statistics;
         use all type Stats.Value_Store_Name;
      begin
         W.Key ("values");
         W.Start_Object;
         for S in Stats.Value_Store_Name loop
            if S /= Paint_Store then
               Store (Stats.Store_Key (S), Stats.Entries (S),
                      Stats.Entry_Bytes (S), Stats.Held_Bytes (S));
            end if;
         end loop;
         W.End_Object;
      end;
      --  Its bytes are the registry and the set store, both fixed; the
      --  count is what an application's declarations move.
      Store ("widget_properties",
             Adi.Widget_Properties.Set_Count,
             Adi.Widget_Properties.Store_Bytes
               + Adi.Widget_Properties.Name_Bytes);

      --  Sized faces, which the others differ from twice over: they hold
      --  an operating-system handle each, and a budget closes them.
      Store ("fonts",
             Adi.Font.Faces_Held,
             Adi.JSON.JSON_Integer (Adi.Font.Face_Bytes_Used));

      --  The resolved store is the one that lets go, at this many
      --  entries; the rest hold what they have for the process.
      W.Key_Value ("resolved_cap",
        Adi.JSON.JSON_Integer (Adi.Resolved_Styles.Entry_Cap));
      W.Key_Value ("resolved_generation",
        Adi.JSON.JSON_Integer (Adi.Resolved_Styles.Generation));
      W.Key_Value ("font_idle_bytes",
        Adi.JSON.JSON_Integer (Adi.Font.Idle_Face_Bytes));
      W.Key_Value ("font_budget",
        Adi.JSON.JSON_Integer (Adi.Font.Face_Budget));
      W.Key_Value ("font_evictions",
        Adi.JSON.JSON_Integer (Long_Long_Integer (Adi.Font.Face_Evictions)));
      W.End_Object;

      --  The style composer's fixed pool of chain buffers. Reclaimed
      --  counts buffers taken back from a chain that ended in neither
      --  .Build nor .Discard, and dropped_slots the steps a full buffer
      --  refused: both stay at zero for a program whose chains finish.
      W.Key ("style_chains");
      W.Start_Object;
      W.Key_Value ("open",
        Adi.JSON.JSON_Integer (Adi.Widget_Styles.Open_Chains));
      W.Key_Value ("capacity",
        Adi.JSON.JSON_Integer (Adi.Widget_Styles.Max_Open_Chains));
      W.Key_Value ("slot_capacity",
        Adi.JSON.JSON_Integer (Adi.Widget_Styles.Max_Chain_Slots));
      W.Key_Value ("reclaimed",
        Adi.JSON.JSON_Integer (Adi.Widget_Styles.Reclaimed_Chains));
      W.Key_Value ("dropped_slots",
        Adi.JSON.JSON_Integer (Adi.Widget_Styles.Dropped_Chain_Slots));
      W.End_Object;
   end Write_Style_Stores;

   procedure Write_Texture_Cache
     (W     : in out Adi.JSON.JSON_Writer;
      Stats : Adi.Render.Texture_Stats)
   is
      procedure Emit_Kind
        (Name : String; K : Adi.Texture_Cache.Texture_Kind)
      is
         S : Adi.Texture_Cache.Kind_Stats renames Stats.By_Kind (K);
      begin
         W.Key (Name);
         W.Start_Object;
         W.Key_Value ("bytes", Adi.JSON.JSON_Integer (S.Bytes));
         W.Key_Value ("peak_bytes", Adi.JSON.JSON_Integer (S.Peak_Bytes));
         W.Key_Value ("count", Adi.JSON.JSON_Integer (S.Count));
         W.Key_Value ("peak_count", Adi.JSON.JSON_Integer (S.Peak_Count));
         --  How that residency divides now: the budget governs idle only,
         --  so idle_bytes is what to read against it.
         W.Key_Value ("active_bytes", Adi.JSON.JSON_Integer (S.Active_Bytes));
         W.Key_Value ("active_count", Adi.JSON.JSON_Integer (S.Active_Count));
         W.Key_Value ("idle_bytes", Adi.JSON.JSON_Integer (S.Idle_Bytes));
         W.Key_Value ("idle_count", Adi.JSON.JSON_Integer (S.Idle_Count));
         W.Key_Value
           ("retired_bytes", Adi.JSON.JSON_Integer (S.Retired_Bytes));
         W.Key_Value
           ("retired_count", Adi.JSON.JSON_Integer (S.Retired_Count));
         W.Key_Value ("hits", Adi.JSON.JSON_Integer (S.Hits));
         W.Key_Value ("misses", Adi.JSON.JSON_Integer (S.Misses));
         W.Key_Value ("stores", Adi.JSON.JSON_Integer (S.Stores));
         --  Counts the kind evicted, not the kind whose arrival caused
         --  the pressure.
         W.Key_Value
           ("pressure_evictions", Adi.JSON.JSON_Integer (S.Pressure));
         W.Key_Value
           ("headroom_evictions", Adi.JSON.JSON_Integer (S.Headroom));
         --  Borrowed entries are charged nothing, so a figure here says
         --  the count bounding them was reached, not that the budget was.
         W.Key_Value
           ("crowded_evictions", Adi.JSON.JSON_Integer (S.Crowded));
         W.Key_Value ("replaced", Adi.JSON.JSON_Integer (S.Replaced));
         W.Key_Value ("cleared", Adi.JSON.JSON_Integer (S.Cleared));
         W.Key_Value ("discarded", Adi.JSON.JSON_Integer (S.Discarded));
         --  Dropped because their group was released. Like cleared and
         --  discarded, this is the program's own doing, not the budget's.
         W.Key_Value ("released", Adi.JSON.JSON_Integer (S.Released));
         W.Key_Value ("refused", Adi.JSON.JSON_Integer (S.Refused));
         W.Key_Value ("build_us",
           Adi.JSON.JSON_Integer (Adi.Clock.To_Duration (S.Build_Time)
                         * 1_000_000.0));
         W.End_Object;
      end Emit_Kind;
   begin
      W.Start_Object;
      W.Key_Value ("budget", Adi.JSON.JSON_Integer (Stats.Budget));
      W.Key_Value ("bytes", Adi.JSON.JSON_Integer (Stats.Bytes_Used));
      W.Key_Value ("peak_bytes", Adi.JSON.JSON_Integer (Stats.Peak_Bytes));
      W.Key_Value ("idle_bytes", Adi.JSON.JSON_Integer (Stats.Idle_Bytes));
      W.Key_Value ("count", Adi.JSON.JSON_Integer (Stats.Count));
      W.Key_Value ("frames", Adi.JSON.JSON_Integer (Stats.Frames));
      Emit_Kind ("shadow", Adi.Texture_Cache.Shadow_Texture);
      Emit_Kind ("raster", Adi.Texture_Cache.Raster_Texture);
      Emit_Kind ("svg", Adi.Texture_Cache.SVG_Texture);
      Emit_Kind ("view", Adi.Texture_Cache.View_Texture);
      W.End_Object;
   end Write_Texture_Cache;

   Active     : Boolean := False;
   MCP_Dir    : Unbounded_String;

   --  How often the running application rewrites its "ready" file, and
   --  how far behind one may fall before its directory is reaped.
   Heartbeat_Period : constant Duration := 5.0;
   Stale_After      : constant Duration := 120.0;

   Last_Heartbeat : Ada.Calendar.Time := Ada.Calendar.Clock;
   MCP_Pid_Str    : Unbounded_String;
   MCP_Window : Adi.Window.Window_Handle := Adi.Window.Null_Window_Handle;

   --  Connection IDs for signal-based disconnect in Finalize
   Frame_Conn       : Adi.Window.Frame_Signals.Connection_Id :=
     Adi.Window.Frame_Signals.No_Connection;
   Post_Render_Conn : Adi.Window.Post_Render_Signals.Connection_Id :=
     Adi.Window.Post_Render_Signals.No_Connection;

   --  Deferred screenshot: queued by the frame callback, executed by the
   --  post-render callback (which has a valid renderer with fresh content).
   Pending_Screenshot    : Boolean := False;
   Pending_Screenshot_Id : Unbounded_String;

   ---------------------------------------------------------------------------
   --  File Helpers
   ---------------------------------------------------------------------------

   function Read_File (Path : String) return String is
      use Ada.Text_IO;
      F      : File_Type;
      Result : Unbounded_String;
   begin
      Open (F, In_File, Path);
      while not End_Of_File (F) loop
         if Length (Result) > 0 then
            Append (Result, ASCII.LF);
         end if;
         --  The function form reads the whole line. A fixed buffer split
         --  longer lines, and the LF added between the pieces broke any
         --  JSON string it fell into.
         Append (Result, Get_Line (F));
      end loop;
      Close (F);
      return To_String (Result);
   exception
      when others =>
         if Is_Open (F) then Close (F); end if;
         return "";
   end Read_File;

   procedure Write_File (Path : String; Content : String) is
      use Ada.Text_IO;
      F : File_Type;
   begin
      Create (F, Out_File, Path);
      Put (F, Content);
      Close (F);
   exception
      when others =>
         if Is_Open (F) then Close (F); end if;
   end Write_File;

   procedure Atomic_Write (Path : String; Content : String) is
      Tmp     : constant String := Path & ".tmp";
      Success : Boolean;
   begin
      Write_File (Tmp, Content);
      GNAT.OS_Lib.Rename_File (Tmp, Path, Success);
      if not Success then
         Write_File (Path, Content);
         Ada.Directories.Delete_File (Tmp);
      end if;
   end Atomic_Write;

   ---------------------------------------------------------------------------
   --  Command Parsing (uses json-ada)
   ---------------------------------------------------------------------------

   --  The parser runs inside a block in each body below: an exception
   --  raised while elaborating a subprogram's own declarations skips
   --  that subprogram's handler, so a text that does not parse would
   --  otherwise escape these functions instead of giving the default.

   function JSON_Get_String
     (JSON_Text : String; Key : String) return String
   is
      use Adi.JSON;
   begin
      declare
         P    : Parsers.Parser := Parsers.Create (JSON_Text);
         Root : constant Types.JSON_Value := P.Parse;
      begin
         if Root.Contains (Key) then
            return Root.Get (Key).Value;
         else
            return "";
         end if;
      end;
   exception
      when others => return "";
   end JSON_Get_String;

   --  Byte counts reach past what Integer holds, and the JSON layer
   --  already parses this width, so narrowing on the way in would reject
   --  figures the cache can represent.
   function JSON_Get_Long
     (JSON_Text : String;
      Key       : String;
      Default   : Adi.JSON.JSON_Integer := 0) return Adi.JSON.JSON_Integer
   is
      use Adi.JSON;
   begin
      declare
         P    : Parsers.Parser := Parsers.Create (JSON_Text);
         Root : constant Types.JSON_Value := P.Parse;
      begin
         if Root.Contains (Key) then
            return Adi.JSON.JSON_Integer'(Root.Get (Key).Value);
         end if;
         return Default;
      end;
   exception
      when others =>
         return Default;
   end JSON_Get_Long;

   function JSON_Get_Int
     (JSON_Text : String; Key : String; Default : Integer := 0) return Integer
   is
      use Adi.JSON;
   begin
      declare
         P    : Parsers.Parser := Parsers.Create (JSON_Text);
         Root : constant Types.JSON_Value := P.Parse;
      begin
         if Root.Contains (Key) then
            return Integer (Adi.JSON.JSON_Integer'(Root.Get (Key).Value));
         end if;
         return Default;
      end;
   exception
      when others => return Default;
   end JSON_Get_Int;

   function JSON_Get_Bool
     (JSON_Text : String; Key : String; Default : Boolean := False)
      return Boolean
   is
      use Adi.JSON;
   begin
      declare
         P    : Parsers.Parser := Parsers.Create (JSON_Text);
         Root : constant Types.JSON_Value := P.Parse;
      begin
         if Root.Contains (Key) then
            return Boolean'(Root.Get (Key).Value);
         end if;
         return Default;
      end;
   exception
      when others => return Default;
   end JSON_Get_Bool;

   --  What a command file holds, from one parse. Error is why the text
   --  does not parse ("" when it does); Command and Req_Id are "" when
   --  absent or not strings.
   type Command_Envelope is record
      Error   : Unbounded_String;
      Command : Unbounded_String;
      Req_Id  : Unbounded_String;
   end record;

   function Read_Envelope (JSON_Text : String) return Command_Envelope is
      use Adi.JSON;
   begin
      declare
         P    : Parsers.Parser := Parsers.Create (JSON_Text);
         Root : constant Types.JSON_Value := P.Parse;

         function Field (Key : String) return Unbounded_String is
         begin
            if Root.Contains (Key) then
               return To_Unbounded_String (String'(Root.Get (Key).Value));
            end if;
            return Null_Unbounded_String;
         exception
            when others => return Null_Unbounded_String;
         end Field;
      begin
         return (Error   => Null_Unbounded_String,
                 Command => Field ("command"),
                 Req_Id  => Field ("req_id"));
      end;
   exception
      when E : others =>
         return (Error   => To_Unbounded_String
                              (Ada.Exceptions.Exception_Message (E)),
                 others  => Null_Unbounded_String);
   end Read_Envelope;

   ---------------------------------------------------------------------------
   --  Error Response Helper
   ---------------------------------------------------------------------------

   function Error_Response (Req_Id : String; Msg : String) return String is
      W : Adi.JSON.JSON_Writer := Adi.JSON.Create;
   begin
      W.Start_Object;
      W.Key_Value ("status", "error");
      W.Key_Value ("req_id", Req_Id);
      W.Key_Value ("error", Msg);
      W.End_Object;
      return W.To_String;
   end Error_Response;

   ---------------------------------------------------------------------------
   --  Widget Resolution (by ID or path, scanning root + overlays)
   ---------------------------------------------------------------------------


   function Resolve_Widget
     (JSON   : String;
      Result_Path : out Unbounded_String) return Widget_Handle
   is
      Win      : constant Adi.Window.Window_Ref := Adi.Window.Borrow (MCP_Window);
      Id       : constant Integer := JSON_Get_Int (JSON, "id");
      Path_Str : constant String := JSON_Get_String (JSON, "path");
      Root_H   : constant Widget_Handle :=
        Adi.Window.Get_Root_Handle (Win);
   begin
      Result_Path := Null_Unbounded_String;

      if Id > 0 then
         --  Search by ID: root first, then overlays
         if Is_Valid (Root_H) then
            declare
               Root     : constant Widget_Handle := Root_H;
               W        : constant Widget_Handle := Find_By_Id (Root, Id);
            begin
               if Is_Valid (W) then
                  Result_Path := To_Unbounded_String (Find_Path (Root, W));
                  return W;
               end if;
            end;
         end if;
         for I in 1 .. Adi.Window.Overlay_Count (Win) loop
            declare
               OV_H   : constant Widget_Handle :=
                 Adi.Window.Get_Overlay_Handle (Win, I);
               OV     : constant Widget_Handle := OV_H;
               W      : constant Widget_Handle := Find_By_Id (OV, Id);
            begin
               if Is_Valid (W) then
                  Result_Path := To_Unbounded_String
                    ("overlay" & Ada.Strings.Fixed.Trim
                       (Positive'Image (I), Ada.Strings.Left) &
                     ":" & Find_Path (OV, W));
                  return W;
               end if;
            end;
         end loop;
         return Null_Handle;

      elsif Path_Str'Length > 0 then
         --  Search by path: root first, then overlays.
         --  Overlay paths use "overlayN:subpath" syntax (e.g. "overlay1:1.2").
         declare
            use Ada.Strings.Fixed;
            Colon : constant Natural := Index (Path_Str, ":");
         begin
            if Colon > 0
              and then Path_Str'Length >= 8
              and then Path_Str (Path_Str'First .. Path_Str'First + 6)
                         = "overlay"
            then
               declare
                  OV_Idx_Str : constant String :=
                    Path_Str (Path_Str'First + 7 .. Colon - 1);
                  OV_Idx     : constant Positive :=
                    Positive'Value (OV_Idx_Str);
                  Sub_Path   : constant String :=
                    Path_Str (Colon + 1 .. Path_Str'Last);
                  OV_Count   : constant Natural :=
                    Adi.Window.Overlay_Count (Win);
               begin
                  if OV_Idx <= OV_Count then
                     declare
                        OV_H   : constant Widget_Handle :=
                          Adi.Window.Get_Overlay_Handle (Win, OV_Idx);
                        W      : constant Widget_Handle :=
                          Find_By_Path (OV_H, Sub_Path);
                     begin
                        if Is_Valid (W) then
                           Result_Path := To_Unbounded_String (Path_Str);
                           return W;
                        end if;
                     end;
                  end if;
               end;
               return Null_Handle;
            end if;
         exception
            when Constraint_Error => null;
         end;

         --  Plain root path
         if Is_Valid (Root_H) then
            declare
               W : constant Widget_Handle := Find_By_Path (Root_H, Path_Str);
            begin
               if Is_Valid (W) then
                  Result_Path := To_Unbounded_String (Path_Str);
                  return W;
               end if;
            end;
         end if;

         --  Fallback: try each overlay with the plain path
         for I in 1 .. Adi.Window.Overlay_Count (Win) loop
            declare
               OV_H   : constant Widget_Handle :=
                 Adi.Window.Get_Overlay_Handle (Win, I);
               OV     : constant Widget_Handle := OV_H;
               W      : constant Widget_Handle := Find_By_Path (OV, Path_Str);
            begin
               if Is_Valid (W) then
                  Result_Path := To_Unbounded_String
                    ("overlay" & Ada.Strings.Fixed.Trim
                       (Positive'Image (I), Ada.Strings.Left) &
                     ":" & Path_Str);
                  return W;
               end if;
            end;
         end loop;
         return Null_Handle;

      else
         if Is_Valid (Root_H) then
            Result_Path := To_Unbounded_String ("");
         end if;
         return Root_H;
      end if;
   end Resolve_Widget;

   --  The point an interaction aims at: the centre of the widget named by
   --  id or path, else x and y, else the middle of the window. "" when
   --  found, else what is wrong. The point is in window space, so widgets
   --  are located there too rather than in the layout space Get_Geometry
   --  reports: once an ancestor has scrolled, the two no longer agree.
   function Aim_Point
     (JSON          : String;
      Cmd           : String;
      PX, PY        : out Pixel_Type;
      Resolved_Path : out Unbounded_String) return String
   is
      Id_Val   : constant Integer := JSON_Get_Int (JSON, "id");
      Path_Val : constant String  := JSON_Get_String (JSON, "path");
      --  Coordinates are never negative, so -1 reads as "not given"
      X_Val    : constant Integer := JSON_Get_Int (JSON, "x", -1);
      Y_Val    : constant Integer := JSON_Get_Int (JSON, "y", -1);
   begin
      PX := 0.0;
      PY := 0.0;
      Resolved_Path := Null_Unbounded_String;

      if Id_Val /= 0 or else Path_Val'Length > 0 then
         declare
            Target : constant Widget_Handle :=
              Resolve_Widget (JSON, Resolved_Path);
         begin
            if not Is_Valid (Target) then
               return "widget not found";
            end if;
            declare
               Geom : constant Rectangle :=
                 Adi.Window.Geometry_In_Window (Target);
            begin
               PX := Geom.X + Geom.Width / 2.0;
               PY := Geom.Y + Geom.Height / 2.0;
            end;
         end;
      elsif (X_Val >= 0) /= (Y_Val >= 0) then
         return Cmd & " needs both x and y, or neither";
      elsif X_Val >= 0 then
         PX := Pixel_Type (X_Val);
         PY := Pixel_Type (Y_Val);
      else
         declare
            Size : constant Size_2D := Adi.Window.Actual_Size (MCP_Window);
         begin
            PX := Size.Width / 2.0;
            PY := Size.Height / 2.0;
         end;
      end if;
      return "";
   end Aim_Point;

   --  Touch event times: any steady clock serves
   MCP_Epoch : constant Adi.Clock.Time := Adi.Clock.Now;
   function Touch_Time return Duration is
     (Adi.Clock.To_Duration (Adi.Clock."-" (Adi.Clock.Now, MCP_Epoch)));

   ---------------------------------------------------------------------------
   --  Widget Tree Serialization
   ---------------------------------------------------------------------------

   procedure Serialize_Widget_Tree
     (Target : Widget_Handle;
      Path   : String;
      W      : in out Adi.JSON.JSON_Writer)
   is
      Info : constant Widget_Info := Get_Info (Target, Path);
      Txt        : constant String := To_String (Info.Text);
      Lbl        : constant String := To_String (Info.Label);
   begin
      W.Start_Object;
      W.Key_Value ("type", To_String (Info.Tag_Name));
      W.Key_Value ("id", Adi.JSON.JSON_Integer (Info.Id));
      W.Key_Value ("path", Path);
      W.Key_Value ("x", Long_Float (Info.Geometry.X));
      W.Key_Value ("y", Long_Float (Info.Geometry.Y));
      W.Key_Value ("w", Long_Float (Info.Geometry.Width));
      W.Key_Value ("h", Long_Float (Info.Geometry.Height));

      --  Text (truncated to 200 chars in tree view)
      if Txt'Length > 0 then
         if Txt'Length <= 200 then
            W.Key_Value ("text", Txt);
         else
            W.Key_Value ("text", Txt (Txt'First .. Txt'First + 199));
         end if;
      end if;

      --  Overlay label, when the widget has one (truncated likewise)
      if Lbl'Length > 0 then
         if Lbl'Length <= 200 then
            W.Key_Value ("label", Lbl);
         else
            W.Key_Value ("label", Lbl (Lbl'First .. Lbl'First + 199));
         end if;
      end if;

      --  States
      W.Key ("states");
      W.Start_Array;
      for St in Widget_State loop
         if Info.States (St) then
            W.Write_Value
              (Ada.Characters.Handling.To_Lower (Widget_State'Image (St)));
         end if;
      end loop;
      W.End_Array;

      W.Key_Value ("visible", Info.Flags (Visible));
      W.Key_Value ("clickable", Info.Flags (Clickable));
      W.Key_Value ("focusable", Info.Flags (Focusable));

      W.Key_Value ("child_count", Adi.JSON.JSON_Integer (Info.Child_Count));
      W.Key_Value ("items_count", Adi.JSON.JSON_Integer (Info.Items_Count));

      --  Children
      if Info.Child_Count > 0 then
         W.Key ("children");
         W.Start_Array;
         for I in 1 .. Info.Child_Count loop
            declare
               Child_Path : constant String :=
                 (if Path'Length = 0
                  then Ada.Strings.Fixed.Trim
                    (Positive'Image (I), Ada.Strings.Left)
                  else Path & "." & Ada.Strings.Fixed.Trim
                    (Positive'Image (I), Ada.Strings.Left));
               C : constant Widget_Handle := Get_Child_Handle (Target, I);
            begin
               Serialize_Widget_Tree (C, Child_Path, W);
            end;
         end loop;
         W.End_Array;
      end if;

      W.End_Object;
   end Serialize_Widget_Tree;

   ---------------------------------------------------------------------------
   --  Widget Info Serialization
   ---------------------------------------------------------------------------

   procedure Serialize_Widget_Info
     (Target : Widget_Handle;
      Path   : String;
      W      : in out Adi.JSON.JSON_Writer)
   is
      Info : constant Widget_Info := Get_Info (Target, Path);
   begin
      W.Start_Object;
      W.Key_Value ("type", To_String (Info.Tag_Name));
      W.Key_Value ("id", Adi.JSON.JSON_Integer (Info.Id));
      W.Key_Value ("path", Path);
      W.Key_Value ("text", To_String (Info.Text));
      W.Key_Value ("label", To_String (Info.Label));
      W.Key_Value ("x", Long_Float (Info.Geometry.X));
      W.Key_Value ("y", Long_Float (Info.Geometry.Y));
      W.Key_Value ("w", Long_Float (Info.Geometry.Width));
      W.Key_Value ("h", Long_Float (Info.Geometry.Height));
      W.Key_Value ("child_count", Adi.JSON.JSON_Integer (Info.Child_Count));
      W.Key_Value ("items_count", Adi.JSON.JSON_Integer (Info.Items_Count));

      --  States
      for St in Widget_State loop
         W.Key_Value
           ("state_" &
              Ada.Characters.Handling.To_Lower (Widget_State'Image (St)),
            Info.States (St));
      end loop;

      --  Flags
      for Fl in Widget_Flag loop
         W.Key_Value
           ("flag_" &
              Ada.Characters.Handling.To_Lower (Widget_Flag'Image (Fl)),
            Info.Flags (Fl));
      end loop;

      W.End_Object;
   end Serialize_Widget_Info;

   ---------------------------------------------------------------------------
   --  Match Serialization
   ---------------------------------------------------------------------------

   procedure Serialize_Match
     (M : Widget_Match;
      W : in out Adi.JSON.JSON_Writer)
   is
   begin
      W.Start_Object;
      W.Key_Value ("id", Adi.JSON.JSON_Integer (M.Id));
      W.Key_Value ("path", To_String (M.Path));
      W.Key_Value ("type", To_String (M.Tag_Name));
      W.Key_Value ("text", To_String (M.Text));
      W.Key_Value ("label", To_String (M.Label));
      W.Key_Value
        ("matched",
         (case M.Matched is
             when Text_Field  => "text",
             when Label_Field => "label",
             when Type_Field  => "type"));
      W.End_Object;
   end Serialize_Match;

   procedure Serialize_Matches
     (Matches : Match_Vectors.Vector;
      W       : in out Adi.JSON.JSON_Writer)
   is
   begin
      W.Start_Array;
      for M of Matches loop
         Serialize_Match (M, W);
      end loop;
      W.End_Array;
   end Serialize_Matches;

   ---------------------------------------------------------------------------
   --  CSS Value Serialization
   ---------------------------------------------------------------------------

   function Serialize_Color (C : Color_Value) return String is
   begin
      case C.Kind is
         when Named =>
            return Ada.Characters.Handling.To_Lower
              (Named_Color'Image (C.Name));
         when RGB =>
            return "rgb(" &
              Ada.Strings.Fixed.Trim (Natural'Image (C.R), Ada.Strings.Left) &
              "," &
              Ada.Strings.Fixed.Trim (Natural'Image (C.G), Ada.Strings.Left) &
              "," &
              Ada.Strings.Fixed.Trim (Natural'Image (C.B), Ada.Strings.Left) &
              ")";
         when RGBA =>
            return "rgba(" &
              Ada.Strings.Fixed.Trim
                (Natural'Image (C.RA), Ada.Strings.Left) & "," &
              Ada.Strings.Fixed.Trim
                (Natural'Image (C.GA), Ada.Strings.Left) & "," &
              Ada.Strings.Fixed.Trim
                (Natural'Image (C.BA), Ada.Strings.Left) & "," &
              Ada.Strings.Fixed.Trim
                (Float'Image (C.Alpha), Ada.Strings.Left) & ")";
      end case;
   end Serialize_Color;

   function Serialize_Length (L : Length_Value) return String is
      Amt : constant String := Ada.Strings.Fixed.Trim
        (Float'Image (L.Amount), Ada.Strings.Left);
   begin
      case L.Unit is
         when Px      => return Amt & "px";
         when Pix     => return Amt & "pix";
         when Dip     => return Amt & "dip";
         when Em      => return Amt & "em";
         when Root_Em => return Amt & "rem";
         when Pct     => return Amt & "%";
         when Vw      => return Amt & "vw";
         when Vh      => return Amt & "vh";
         when Vmin    => return Amt & "vmin";
         when Vmax    => return Amt & "vmax";
         when Calc    => return Adi.CSS_Calc.Image (L);
      end case;
   end Serialize_Length;

   function Serialize_Size (S : Size_Value) return String is
   begin
      case S.Kind is
         when Fixed       => return Serialize_Length (S.Size);
         when Auto        => return "auto";
         when Min_Content => return "min-content";
         when Max_Content => return "max-content";
         when Fit_Content => return "fit-content";
      end case;
   end Serialize_Size;

   procedure Serialize_CSS_Values
     (Target : Widget_Handle;
      Part   : Part_Kind;
      W      : in out Adi.JSON.JSON_Writer)
   is
      use Ada.Characters.Handling;
      S          : Resolved_Style renames
        Adi.Resolved_Styles.Ref (Get_Resolved_Part_Handle (Target, Part)).all;
   begin
      W.Start_Object;

      --  Colors
      W.Key_Value ("color", Serialize_Color (S.Color));
      W.Key_Value ("background_color",
                   Serialize_Color (S.Background_Color));

      --  Border width (4 edges)
      case S.Border_Width.Kind is
         when Gap_Uniform =>
            W.Key_Value ("border_width",
                         Serialize_Length (S.Border_Width.All_Edges));
         when Per_Edge =>
            W.Key_Value ("border_width_top",
                         Serialize_Length (S.Border_Width.Edges (Top)));
            W.Key_Value ("border_width_right",
                         Serialize_Length (S.Border_Width.Edges (Right)));
            W.Key_Value ("border_width_bottom",
                         Serialize_Length (S.Border_Width.Edges (Bottom)));
            W.Key_Value ("border_width_left",
                         Serialize_Length (S.Border_Width.Edges (Left)));
      end case;

      --  Border color (4 edges)
      case S.Border_Color.Kind is
         when Gap_Uniform =>
            W.Key_Value ("border_color",
                         Serialize_Color (S.Border_Color.All_Edges));
         when Per_Edge =>
            W.Key_Value ("border_color_top",
                         Serialize_Color (S.Border_Color.Edges (Top)));
            W.Key_Value ("border_color_right",
                         Serialize_Color (S.Border_Color.Edges (Right)));
            W.Key_Value ("border_color_bottom",
                         Serialize_Color (S.Border_Color.Edges (Bottom)));
            W.Key_Value ("border_color_left",
                         Serialize_Color (S.Border_Color.Edges (Left)));
      end case;

      --  Border radius (4 corners)
      case S.Border_Radius.Kind is
         when Gap_Uniform =>
            W.Key_Value ("border_radius",
                         Serialize_Length (S.Border_Radius.All_Corners));
         when Per_Corner =>
            W.Key_Value ("border_radius_tl",
                         Serialize_Length
                           (S.Border_Radius.Corners (Top_Left)));
            W.Key_Value ("border_radius_tr",
                         Serialize_Length
                           (S.Border_Radius.Corners (Top_Right)));
            W.Key_Value ("border_radius_br",
                         Serialize_Length
                           (S.Border_Radius.Corners (Bottom_Right)));
            W.Key_Value ("border_radius_bl",
                         Serialize_Length
                           (S.Border_Radius.Corners (Bottom_Left)));
      end case;

      --  Padding (4 sides)
      case S.Padding.Kind is
         when Gap_Uniform =>
            W.Key_Value ("padding",
                         Serialize_Length (S.Padding.All_Sides));
         when Axis =>
            W.Key_Value ("padding_vertical",
                         Serialize_Length (S.Padding.Vertical));
            W.Key_Value ("padding_horizontal",
                         Serialize_Length (S.Padding.Horizontal));
         when Per_Side =>
            W.Key_Value ("padding_top",
                         Serialize_Length (S.Padding.Sides (Top)));
            W.Key_Value ("padding_right",
                         Serialize_Length (S.Padding.Sides (Right)));
            W.Key_Value ("padding_bottom",
                         Serialize_Length (S.Padding.Sides (Bottom)));
            W.Key_Value ("padding_left",
                         Serialize_Length (S.Padding.Sides (Left)));
      end case;

      --  Margin (4 sides, each may be a length or auto)
      declare
         function Serialize_Margin_Side (M : Margin_Value) return String is
           (if M.Kind = Auto then "auto" else Serialize_Length (M.Length));
      begin
         W.Key_Value ("margin_top",
                      Serialize_Margin_Side (S.Margin (Top)));
         W.Key_Value ("margin_right",
                      Serialize_Margin_Side (S.Margin (Right)));
         W.Key_Value ("margin_bottom",
                      Serialize_Margin_Side (S.Margin (Bottom)));
         W.Key_Value ("margin_left",
                      Serialize_Margin_Side (S.Margin (Left)));
      end;

      --  Sizing
      W.Key_Value ("width", Serialize_Size (S.Width));
      W.Key_Value ("height", Serialize_Size (S.Height));
      W.Key_Value ("min_width", Serialize_Size (S.Min_Width));
      W.Key_Value ("max_width", Serialize_Size (S.Max_Width));
      W.Key_Value ("min_height", Serialize_Size (S.Min_Height));
      W.Key_Value ("max_height", Serialize_Size (S.Max_Height));

      --  Typography
      W.Key_Value ("font_size", Serialize_Length (S.Font_Size));
      W.Key_Value ("font_weight", To_Lower
        (Font_Weight_Value'Image (S.Font_Weight)));
      W.Key_Value ("font_style", To_Lower
        (Font_Style_Value'Image (S.Font_Style)));
      W.Key_Value ("text_align", To_Lower
        (Text_Align_Value'Image (S.Text_Align)));
      W.Key_Value ("vertical_align", To_Lower
        (Vertical_Align_Value'Image (S.Vertical_Align)));

      --  Layout
      W.Key_Value ("display", To_Lower
        (Display_Value'Image (S.Display)));
      W.Key_Value ("position", To_Lower
        (Position_Value'Image (S.Position)));
      W.Key_Value ("overflow_x", To_Lower
        (Overflow_Value'Image (S.Overflow_X)));
      W.Key_Value ("overflow_y", To_Lower
        (Overflow_Value'Image (S.Overflow_Y)));
      W.Key_Value ("visibility", To_Lower
        (Visibility_Value'Image (S.Visibility)));

      --  Flex
      W.Key_Value ("flex_direction", To_Lower
        (Flex_Direction_Value'Image (S.Flex_Direction)));
      W.Key_Value ("flex_wrap", To_Lower
        (Flex_Wrap_Value'Image (S.Flex_Wrap)));
      W.Key_Value ("justify_content", To_Lower
        (Justify_Content_Value'Image (S.Justify_Content)));
      W.Key_Value ("align_items", To_Lower
        (Align_Items_Value'Image (S.Align_Items)));

      --  Gap
      case S.Gap.Kind is
         when Gap_Uniform =>
            W.Key_Value ("gap", Serialize_Length (S.Gap.All_Gap));
         when Gap_Separate =>
            W.Key_Value ("row_gap", Serialize_Length (S.Gap.Row_Gap));
            W.Key_Value ("column_gap",
                         Serialize_Length (S.Gap.Column_Gap));
      end case;

      --  Visual
      W.Key_Value ("opacity", Long_Float (S.Opacity));
      W.Key_Value ("cursor", To_Lower
        (Cursor_Value'Image (S.Cursor)));

      W.End_Object;
   end Serialize_CSS_Values;

   ---------------------------------------------------------------------------
   --  Part Name Resolution
   ---------------------------------------------------------------------------

   function Resolve_Part (Name : String) return Part_Kind is
      use Ada.Characters.Handling;
      LN : constant String := To_Lower (Name);
   begin
      if LN = "main" then return Main_Part;
      elsif LN = "label" then return Label_Part;
      elsif LN = "icon" then return Icon_Part;
      elsif LN = "text" then return Text_Part;
      elsif LN = "cursor" then return Cursor_Part;
      elsif LN = "selected" then return Selected_Part;
      elsif LN = "indicator" then return Indicator_Part;
      elsif LN = "scroll" then return Scroll_Part;
      elsif LN = "knob" then return Knob_Part;
      elsif LN = "scroll-x" then return Scroll_X_Part;
      elsif LN = "knob-x" then return Knob_X_Part;
      elsif LN = "items" then return Items_Part;
      else return Main_Part;
      end if;
   end Resolve_Part;

   ---------------------------------------------------------------------------
   --  send_keys: Key Token Parsing
   ---------------------------------------------------------------------------

   procedure Parse_And_Send_Keys
     (Win  : not null access Adi.Window.Window'Class;
      Keys : String)
   is
      I : Positive := Keys'First;
   begin
      while I <= Keys'Last loop
         if Keys (I) = '{' then
            declare
               Close : Natural := 0;
            begin
               for J in I + 1 .. Keys'Last loop
                  if Keys (J) = '}' then
                     Close := J;
                     exit;
                  end if;
               end loop;

               if Close = 0 then
                  --  Malformed: treat rest as literal
                  Adi.Window.On_Text_Input (Win.all, Keys (I .. I));
                  I := I + 1;
               else
                  declare
                     use Ada.Characters.Handling;
                     Name : constant String :=
                       To_Lower (Keys (I + 1 .. Close - 1));
                     SC   : SDL_Scancode := 0;
                  begin
                     if Name = "return" or else Name = "enter" then
                        SC := SDL_SCANCODE_RETURN;
                     elsif Name = "escape" or else Name = "esc" then
                        SC := SDL_SCANCODE_ESCAPE;
                     elsif Name = "backspace" then
                        SC := SDL_SCANCODE_BACKSPACE;
                     elsif Name = "tab" then
                        SC := SDL_SCANCODE_TAB;
                     elsif Name = "space" then
                        SC := SDL_SCANCODE_SPACE;
                     elsif Name = "delete" or else Name = "del" then
                        SC := SDL_SCANCODE_DELETE;
                     elsif Name = "home" then
                        SC := SDL_SCANCODE_HOME;
                     elsif Name = "end" then
                        SC := SDL_SCANCODE_END;
                     elsif Name = "pageup" then
                        SC := SDL_SCANCODE_PAGEUP;
                     elsif Name = "pagedown" then
                        SC := SDL_SCANCODE_PAGEDOWN;
                     elsif Name = "right" then
                        SC := SDL_SCANCODE_RIGHT;
                     elsif Name = "left" then
                        SC := SDL_SCANCODE_LEFT;
                     elsif Name = "down" then
                        SC := SDL_SCANCODE_DOWN;
                     elsif Name = "up" then
                        SC := SDL_SCANCODE_UP;
                     elsif Name'Length in 2 .. 3
                       and then Name (Name'First) = 'f'
                       and then (for all C of
                                 Name (Name'First + 1 .. Name'Last)
                                 => C in '0' .. '9')
                     then
                        --  {f1}..{f12} — SDL_SCANCODE_F1=58, F12=69.
                        declare
                           N : constant Integer :=
                             Integer'Value
                               (Name (Name'First + 1 .. Name'Last));
                        begin
                           if N in 1 .. 12 then
                              SC := SDL_Scancode (57 + N);
                           end if;
                        end;
                     end if;

                     if SC /= 0 then
                        --  Named MCP keys (return/escape/arrows/…) carry no
                        --  printable character — pass Keycode => 0.  Apps
                        --  match these on Scancode anyway.
                        Adi.Window.On_Key_Down
                          (Win.all, SC, Keycode => 0,
                           Key_Mod => 0, Repeat => False);
                        Adi.Window.On_Key_Up
                          (Win.all, SC, Key_Mod => 0, Repeat => False);
                     end if;
                  end;
                  I := Close + 1;
               end if;
            end;
         else
            Adi.Window.On_Text_Input (Win.all, Keys (I .. I));
            I := I + 1;
         end if;
      end loop;
   end Parse_And_Send_Keys;

   ---------------------------------------------------------------------------
   --  Command Execution
   ---------------------------------------------------------------------------

   function Execute_Command
     (Cmd      : String;
      Req_Id   : String) return String
   is
      Win : constant Adi.Window.Window_Ref := Adi.Window.Borrow (MCP_Window);
   begin
      if Cmd = "widget_tree" then
         declare
            Root : constant Widget_Handle :=
              Adi.Window.Get_Root_Handle (Win);
            W    : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            if Is_Valid (Root) then
               W.Key ("tree");
               Serialize_Widget_Tree (Root, "", W);
            else
               W.Key_Null ("tree");
            end if;

            --  Overlays
            declare
               OC : constant Natural :=
                 Adi.Window.Overlay_Count (Win);
            begin
               if OC > 0 then
                  W.Key ("overlays");
                  W.Start_Array;
                  for I in 1 .. OC loop
                     declare
                        OV : constant Widget_Handle :=
                          Adi.Window.Get_Overlay_Handle (Win, I);
                     begin
                        Serialize_Widget_Tree
                          (OV,
                           "overlay" & Ada.Strings.Fixed.Trim
                             (Positive'Image (I), Ada.Strings.Left),
                           W);
                     end;
                  end loop;
                  W.End_Array;
               end if;
            end;

            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "perf_stats" then
         declare
            W : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            Write_Frame_Stats (W, Adi.Window.Get_Frame_Stats (Win));

            W.Key ("texture_cache");
            Write_Texture_Cache (W, Adi.Window.Get_Texture_Stats (Win));

            Write_Style_Stores (W);

            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "get_focus" then
         declare
            Focused : constant Widget_Handle :=
              Adi.Window.Get_Focus_Handle (Win);
            Root    : constant Widget_Handle :=
              Adi.Window.Get_Root_Handle (Win);
            W       : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            if Is_Valid (Focused) and then Is_Valid (Root) then
               declare
                  Path : constant String := Find_Path (Root, Focused);
               begin
                  W.Key ("widget");
                  Serialize_Widget_Info (Focused, Path, W);
               end;
            else
               W.Key_Null ("widget");
            end if;
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "quit" then
         declare
            W : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            --  Goes through the ordinary quit path, so the app finalizes
            --  as it would on a window close -- including any close
            --  handler, which may refuse. The reply below is written, but
            --  a caller asking to quit should not wait for it: Finalize
            --  removes the directory it would be read from.
            Adi.App.Request_Quit;
            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.End_Object;
            return W.To_String;
         end;

      else
         return Error_Response (Req_Id, "unknown command: " & Cmd);
      end if;
   end Execute_Command;

   --  Extended version that receives full JSON for commands with parameters
   function Execute_Command_Full
     (JSON     : String;
      Cmd      : String;
      Req_Id   : String) return String
   is
      Win : Adi.Window.Window_Ref := Adi.Window.Borrow (MCP_Window);
   begin
      if Cmd = "widget_info" then
         declare
            Resolved_Path : Unbounded_String;
            Target        : constant Widget_Handle :=
              Resolve_Widget (JSON, Resolved_Path);
            W             : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if not Is_Valid (Target) then
               return Error_Response (Req_Id, "widget not found");
            end if;

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key ("widget");
            Serialize_Widget_Info
              (Target, To_String (Resolved_Path), W);
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "find_by_text" then
         declare
            Query : constant String := JSON_Get_String (JSON, "query");
            Exact : constant Boolean := JSON_Get_Bool (JSON, "exact");
            Root  : constant Widget_Handle :=
              Adi.Window.Get_Root_Handle (Win);
            Results : Match_Vectors.Vector;
            W       : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if Query'Length = 0 then
               return Error_Response (Req_Id, "missing query parameter");
            end if;

            if Is_Valid (Root) then
               Results := Find_By_Text (Root, Query, Exact);
            end if;

            for I in 1 .. Adi.Window.Overlay_Count (Win) loop
               declare
                  OV      : constant Widget_Handle :=
                    Adi.Window.Get_Overlay_Handle (Win, I);
                  OV_Hits : constant Match_Vectors.Vector :=
                    Find_By_Text (OV, Query, Exact);
               begin
                  for M of OV_Hits loop
                     Results.Append (M);
                  end loop;
               end;
            end loop;

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("count", Adi.JSON.JSON_Integer (Results.Length));
            W.Key ("matches");
            Serialize_Matches (Results, W);
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "find_by_type" then
         declare
            Type_Name : constant String :=
              JSON_Get_String (JSON, "type_name");
            Root    : constant Widget_Handle :=
              Adi.Window.Get_Root_Handle (Win);
            Results : Match_Vectors.Vector;
            W       : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if Type_Name'Length = 0 then
               return Error_Response (Req_Id, "missing type_name parameter");
            end if;

            if Is_Valid (Root) then
               Results := Find_By_Type (Root, Type_Name);
            end if;

            for I in 1 .. Adi.Window.Overlay_Count (Win) loop
               declare
                  OV      : constant Widget_Handle :=
                    Adi.Window.Get_Overlay_Handle (Win, I);
                  OV_Hits : constant Match_Vectors.Vector :=
                    Find_By_Type (OV, Type_Name);
               begin
                  for M of OV_Hits loop
                     Results.Append (M);
                  end loop;
               end;
            end loop;

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("count", Adi.JSON.JSON_Integer (Results.Length));
            W.Key ("matches");
            Serialize_Matches (Results, W);
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "click_widget" then
         declare
            Id_Val        : constant Integer := JSON_Get_Int (JSON, "id");
            Path_Val      : constant String := JSON_Get_String (JSON, "path");
            Resolved_Path : Unbounded_String;
            Target        : Widget_Handle;
            W             : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if Id_Val = 0 and then Path_Val'Length = 0 then
               return Error_Response
                 (Req_Id, "click_widget requires id or path");
            end if;

            Target := Resolve_Widget (JSON, Resolved_Path);
            if not Is_Valid (Target) then
               return Error_Response (Req_Id, "widget not found");
            end if;

            declare
               --  Window space, not the layout space Get_Geometry reports:
               --  a scrolled ancestor puts the two in different places.
               Geom       : constant Rectangle :=
                 Adi.Window.Geometry_In_Window (Target);
               CX   : constant Pixel_Type :=
                 Geom.X + Geom.Width / 2.0;
               CY   : constant Pixel_Type :=
                 Geom.Y + Geom.Height / 2.0;
            begin
               Adi.Window.On_Mouse_Down
                 (Win, CX, CY, Left_Button, 1);
               Adi.Window.On_Mouse_Up
                 (Win, CX, CY, Left_Button);
            end;

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("id", Adi.JSON.JSON_Integer (Get_Id (Target)));
            W.Key_Value ("path", To_String (Resolved_Path));
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "scroll" then
         declare
            Delta_X  : constant Integer := JSON_Get_Int (JSON, "dx", 0);
            Delta_Y  : constant Integer := JSON_Get_Int (JSON, "dy", 0);
            Resolved_Path : Unbounded_String;
            PX, PY        : Pixel_Type;
            W             : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if Delta_X = 0 and then Delta_Y = 0 then
               return Error_Response
                 (Req_Id, "scroll requires a non-zero dx or dy");
            end if;

            --  A wheel event goes to whichever scrollable widget sits under
            --  the pointer, so the caller has to aim it
            declare
               Problem : constant String :=
                 Aim_Point (JSON, Cmd, PX, PY, Resolved_Path);
            begin
               if Problem'Length > 0 then
                  return Error_Response (Req_Id, Problem);
               end if;
            end;

            Adi.Window.On_Mouse_Wheel
              (Win, PX, PY,
               Pixel_Type (Delta_X), Pixel_Type (Delta_Y));
            Adi.Window.Request_Redraw (Win);

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("x", Adi.JSON.JSON_Integer (PX));
            W.Key_Value ("y", Adi.JSON.JSON_Integer (PY));
            W.Key_Value ("dx", Adi.JSON.JSON_Integer (Delta_X));
            W.Key_Value ("dy", Adi.JSON.JSON_Integer (Delta_Y));
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "touch" or else Cmd = "tap" or else Cmd = "swipe" then
         declare
            Action   : constant String := JSON_Get_String (JSON, "action");
            Finger   : constant Adi.Window.Finger_Id :=
              Adi.Window.Finger_Id
                (Integer'Max (0, JSON_Get_Int (JSON, "finger", 1)));
            Delta_X  : constant Integer := JSON_Get_Int (JSON, "dx", 0);
            Delta_Y  : constant Integer := JSON_Get_Int (JSON, "dy", 0);
            Millis   : constant Integer :=
              JSON_Get_Int (JSON, "duration_ms", 150);
            Steps    : constant Integer := JSON_Get_Int (JSON, "steps", 10);
            Resolved_Path : Unbounded_String;
            PX, PY        : Pixel_Type;
            T0            : constant Duration := Touch_Time;
            W             : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if Cmd = "touch"
              and then Action not in "down" | "move" | "up" | "cancel"
            then
               return Error_Response
                 (Req_Id, "touch action must be down, move, up or cancel");
            end if;
            if Cmd = "swipe" then
               if Delta_X = 0 and then Delta_Y = 0 then
                  return Error_Response
                    (Req_Id, "swipe requires a non-zero dx or dy");
               end if;
               if Millis <= 0 or else Steps <= 0 then
                  return Error_Response
                    (Req_Id, "swipe needs a positive duration_ms and steps");
               end if;
            end if;

            declare
               Problem : constant String :=
                 Aim_Point (JSON, Cmd, PX, PY, Resolved_Path);
            begin
               if Problem'Length > 0 then
                  return Error_Response (Req_Id, Problem);
               end if;
            end;

            if Cmd = "tap" then
               Adi.Window.On_Finger_Down (Win, Finger, PX, PY, T0);
               Adi.Window.On_Finger_Up (Win, Finger, PX, PY, T0);
            elsif Cmd = "swipe" then
               --  All within this frame, with the times the moves would
               --  have had, so that a fast swipe flings
               Adi.Window.On_Finger_Down (Win, Finger, PX, PY, T0);
               for K in 1 .. Steps loop
                  declare
                     F : constant Pixel_Type :=
                       Pixel_Type (K) / Pixel_Type (Steps);
                  begin
                     Adi.Window.On_Finger_Move
                       (Win, Finger,
                        PX + Pixel_Type (Delta_X) * F,
                        PY + Pixel_Type (Delta_Y) * F,
                        T0 + Duration (Millis) / 1000 * K / Steps);
                  end;
               end loop;
               Adi.Window.On_Finger_Up
                 (Win, Finger,
                  PX + Pixel_Type (Delta_X), PY + Pixel_Type (Delta_Y),
                  T0 + Duration (Millis) / 1000);
            elsif Action = "down" then
               Adi.Window.On_Finger_Down (Win, Finger, PX, PY, T0);
            elsif Action = "move" then
               Adi.Window.On_Finger_Move (Win, Finger, PX, PY, T0);
            elsif Action = "up" then
               Adi.Window.On_Finger_Up (Win, Finger, PX, PY, T0);
            else
               Adi.Window.On_Finger_Cancel (Win, Finger);
            end if;
            Adi.Window.Request_Redraw (Win);

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("x", Adi.JSON.JSON_Integer (PX));
            W.Key_Value ("y", Adi.JSON.JSON_Integer (PY));
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "resize_window" then
         declare
            Width  : constant Integer := JSON_Get_Int (JSON, "width");
            Height : constant Integer := JSON_Get_Int (JSON, "height");
            SDL_Win : constant Adi.SDL.Video.SDL_Window_Ptr :=
              Adi.Window.Get_SDL_Window (MCP_Window);
            W       : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if Width <= 0 or else Height <= 0 then
               return Error_Response
                 (Req_Id, "resize_window needs a positive width and height");
            end if;
            --  As the window manager would: SDL keeps the window at its
            --  minimum, and the window gets the size SDL settles on
            if not Boolean (Adi.SDL.Video.SDL_SetWindowSize
                              (SDL_Win, Interfaces.C.int (Width),
                               Interfaces.C.int (Height)))
            then
               return Error_Response
                 (Req_Id, "resize_window: SDL refused the size");
            end if;
            --  A window manager that does not act in time leaves the old
            --  size, which the reply then reports
            declare
               Ignored : constant Adi.SDL.C_bool :=
                 Adi.SDL.Video.SDL_SyncWindow (SDL_Win);
               pragma Unreferenced (Ignored);
            begin
               null;
            end;
            Adi.Window.Handle_Resize
              (MCP_Window, Adi.Window.Actual_Size (MCP_Window));
            Adi.Window.Request_Redraw (Win);

            declare
               Pixels : constant Size_2D :=
                 Adi.Window.Actual_Size (MCP_Window);
               Got_W, Got_H : aliased Interfaces.C.int := 0;
               Got : constant Boolean := Boolean
                 (Adi.SDL.Video.SDL_GetWindowSize
                    (SDL_Win, Got_W'Access, Got_H'Access));
            begin
               W.Start_Object;
               W.Key_Value ("status", "ok");
               W.Key_Value ("req_id", Req_Id);
               --  In the units of the request, and in pixels, which
               --  differ on a HiDPI display
               if Got then
                  W.Key_Value ("width", Adi.JSON.JSON_Integer (Got_W));
                  W.Key_Value ("height", Adi.JSON.JSON_Integer (Got_H));
               end if;
               W.Key_Value ("pixel_width", Adi.JSON.JSON_Integer (Pixels.Width));
               W.Key_Value
                 ("pixel_height", Adi.JSON.JSON_Integer (Pixels.Height));
               W.End_Object;
               return W.To_String;
            end;
         end;

      elsif Cmd = "send_keys" then
         declare
            Keys : constant String := JSON_Get_String (JSON, "keys");
            W    : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if Keys'Length = 0 then
               return Error_Response (Req_Id, "missing keys parameter");
            end if;

            Parse_And_Send_Keys (Win.Ptr, Keys);

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "set_text" then
         declare
            Resolved_Path : Unbounded_String;
            Target        : constant Widget_Handle :=
              Resolve_Widget (JSON, Resolved_Path);
            Text          : constant String := JSON_Get_String (JSON, "text");
            W             : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if not Is_Valid (Target) then
               return Error_Response (Req_Id, "widget not found");
            end if;

            declare
               R : constant Widget_Ref := Borrow (Target);
            begin
               if R.Ptr.all in Label.Label_Widget'Class then
                  Label.Set_Text
                    (Label.Label_Widget'Class (R.Ptr.all), Text);
               elsif R.Ptr.all in Text_Input.Text_Input_Widget'Class then
                  Text_Input.Set_Text
                    (Text_Input.Text_Input_Widget'Class (R.Ptr.all), Text);
               elsif R.Ptr.all in Text_Editor.Text_Editor_Widget'Class then
                  Text_Editor.Set_Text
                    (Text_Editor.Text_Editor_Widget'Class (R.Ptr.all), Text);
               else
                  return Error_Response
                    (Req_Id, "widget does not support set_text");
               end if;
            end;

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("id", Adi.JSON.JSON_Integer (Get_Id (Target)));
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "set_html" or else Cmd = "html_stats" then
         declare
            Resolved_Path : Unbounded_String;
            Target        : constant Widget_Handle :=
              Resolve_Widget (JSON, Resolved_Path);
            W             : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if not Is_Valid (Target) then
               return Error_Response (Req_Id, "widget not found");
            end if;

            declare
               R : constant Widget_Ref := Borrow (Target);
            begin
               if R.Ptr.all not in Adi.Widget.Html_View.Html_View'Class then
                  return Error_Response (Req_Id, "widget is not an HTML view");
               end if;

               declare
                  View : Adi.Widget.Html_View.Html_View'Class renames
                    Adi.Widget.Html_View.Html_View'Class (R.Ptr.all);
               begin
                  W.Start_Object;
                  W.Key_Value ("status", "ok");
                  W.Key_Value ("req_id", Req_Id);
                  W.Key_Value ("id", Adi.JSON.JSON_Integer (Get_Id (Target)));
                  if Cmd = "set_html" then
                     Adi.Widget.Html_View.Set_HTML (View, JSON_Get_String (JSON, "html"));
                  else
                     declare
                        S : constant Adi.Widget.Html_View.Html_Statistics :=
                          Adi.Widget.Html_View.Statistics (View);

                        procedure Milliseconds (Key : String; D : Duration) is
                        begin
                           W.Key_Value (Key, Long_Float (D) * 1000.0);
                        end Milliseconds;
                     begin
                        W.Key_Value ("nodes", Adi.JSON.JSON_Integer (S.Nodes));
                        W.Key_Value ("sheet_rules", Adi.JSON.JSON_Integer (S.Sheet_Rules));
                        W.Key_Value ("dropped_rules", Adi.JSON.JSON_Integer (S.Dropped_Rules));
                        Milliseconds ("parse_ms", S.Parse_Time);
                        Milliseconds ("style_ms", S.Style_Time);
                        Milliseconds ("layout_ms", S.Layout_Time);
                        Milliseconds ("cascade_ms", S.Cascade_Time);
                        Milliseconds ("emit_ms", S.Emit_Time);
                        W.Key_Value ("cascades", Adi.JSON.JSON_Integer (S.Cascades));
                        W.Key_Value ("trials", Adi.JSON.JSON_Integer (S.Trials));
                        W.Key_Value ("text_measures", Adi.JSON.JSON_Integer (S.Text_Measures));
                        Milliseconds ("text_ms", S.Text_Time);
                        W.Key_Value ("load_work", Adi.JSON.JSON_Integer (S.Load_Work));
                        W.Key_Value ("layout_work", Adi.JSON.JSON_Integer (S.Layout_Work));
                        W.Key_Value ("work_budget", Adi.JSON.JSON_Integer (S.Work_Budget));
                        W.Key_Value ("value_bytes", Adi.JSON.JSON_Integer (S.Value_Bytes));
                        W.Key_Value ("values_refused",
                                     Adi.JSON.JSON_Integer (S.Values_Refused));
                        W.Key_Value ("resolved_entries",
                                     Adi.JSON.JSON_Integer (S.Resolved_Entries));
                        W.Key_Value ("resolved_bytes",
                                     Adi.JSON.JSON_Integer (S.Resolved_Bytes));
                        W.Key_Value ("layouts", Adi.JSON.JSON_Integer (S.Layouts));
                     end;
                  end if;
                  W.End_Object;
               end;
            end;
            return W.To_String;
         end;

      elsif Cmd = "set_texture_budget" then
         --  Development only, for measurement. Safe to apply after
         --  startup: the budget governs idle residency, and a scene's
         --  active textures are outside it either way. A harness should
         --  still check that the baseline reports no idle bytes, since
         --  lowering the budget over an existing idle set would evict
         --  what the run was meant to observe.
         declare
            Bytes : constant Adi.JSON.JSON_Integer :=
              JSON_Get_Long (JSON, "bytes", Default => -1);
            Limit : constant Adi.JSON.JSON_Integer :=
              Adi.JSON.JSON_Integer (Adi.Texture_Cache.Byte_Count'Last);
            W     : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if Bytes < 0 then
               return Error_Response (Req_Id, "bytes must be non-negative");
            end if;
            if Bytes > Limit then
               return Error_Response
                 (Req_Id, "bytes exceeds what the cache can account for");
            end if;

            Adi.Window.Set_Texture_Budget
              (Win, Adi.Texture_Cache.Byte_Count (Bytes));

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("budget", Adi.JSON.JSON_Integer
              (Adi.Window.Get_Texture_Stats (Win).Budget));
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "set_focus" then
         declare
            Resolved_Path : Unbounded_String;
            Target        : constant Widget_Handle :=
              Resolve_Widget (JSON, Resolved_Path);
            W             : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if not Is_Valid (Target) then
               return Error_Response (Req_Id, "widget not found");
            end if;

            if not Adi.Window.Set_Focus (Win, Target) then
               return Error_Response
                 (Req_Id, "focus did not move: the widget cannot take focus"
                  & " or is not in this window");
            end if;

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("id", Adi.JSON.JSON_Integer (Get_Id (Target)));
            W.End_Object;
            return W.To_String;
         end;

      elsif Cmd = "css_values" then
         declare
            Resolved_Path : Unbounded_String;
            Target        : constant Widget_Handle :=
              Resolve_Widget (JSON, Resolved_Path);
            Part_Str      : constant String :=
              JSON_Get_String (JSON, "part");
            Part          : Part_Kind;
            W             : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         begin
            if not Is_Valid (Target) then
               return Error_Response (Req_Id, "widget not found");
            end if;

            Part := Resolve_Part
              (if Part_Str'Length > 0 then Part_Str else "main");

            W.Start_Object;
            W.Key_Value ("status", "ok");
            W.Key_Value ("req_id", Req_Id);
            W.Key_Value ("id", Adi.JSON.JSON_Integer (Get_Id (Target)));
            W.Key_Value ("part",
              Ada.Characters.Handling.To_Lower
                (Part_Kind'Image (Part)));
            W.Key ("values");
            Serialize_CSS_Values (Target, Part, W);
            W.End_Object;
            return W.To_String;
         end;

      else
         return Execute_Command (Cmd, Req_Id);
      end if;
   end Execute_Command_Full;

   ---------------------------------------------------------------------------
   --  Polling & Callbacks
   ---------------------------------------------------------------------------

   procedure Post_Render_Handler
     (Win      : Adi.Window.Window_Handle;
      Renderer : SDL_Renderer_Ptr)
   is
      pragma Unreferenced (Win);
   begin
      if not Pending_Screenshot then return; end if;

      declare
         Req_Id : constant String := To_String (Pending_Screenshot_Id);
         Dir    : constant String := To_String (MCP_Dir);
         Path   : constant String :=
           Dir & "/screenshot_" & Req_Id & ".png";
         W      : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         Resp_Path : constant String :=
           Dir & "/resp_" & Req_Id & ".json";
      begin
         Pending_Screenshot := False;
         Adi.Screenshot.Capture (Renderer, Path);
         W.Start_Object;
         W.Key_Value ("status", "ok");
         W.Key_Value ("req_id", Req_Id);
         W.Key_Value ("path", Path);
         W.End_Object;
         Atomic_Write (Resp_Path, W.To_String);
      exception
         when others =>
            Pending_Screenshot := False;
            declare
               Err_W : Adi.JSON.JSON_Writer := Adi.JSON.Create;
            begin
               Err_W.Start_Object;
               Err_W.Key_Value ("status", "error");
               Err_W.Key_Value ("req_id", Req_Id);
               Err_W.Key_Value ("error", "screenshot capture failed");
               Err_W.End_Object;
               Atomic_Write (Resp_Path, Err_W.To_String);
            end;
      end;
   exception
      when E : others =>
         Adi.Log.Error ("MCP screenshot: "
                        & Ada.Exceptions.Exception_Information (E));
   end Post_Render_Handler;

   procedure Process_Command_File
     (Win      : Adi.Window.Window_Handle;
      Dir      : String;
      Cmd_Name : String)
   is
      use Ada.Directories;
      Cmd_Path  : constant String := Dir & "/" & Cmd_Name;
      JSON      : constant String := Read_File (Cmd_Path);
      Envelope  : constant Command_Envelope := Read_Envelope (JSON);
      Parse_Err : constant String := To_String (Envelope.Error);
      Cmd       : constant String := To_String (Envelope.Command);
      Req_Id_J  : constant String := To_String (Envelope.Req_Id);

      function Req_Id_From_Filename return String is
         Prefix : constant String := "cmd_";
         Suffix : constant String := ".json";
      begin
         if Cmd_Name'Length > Prefix'Length + Suffix'Length
           and then Cmd_Name (Cmd_Name'First ..
             Cmd_Name'First + Prefix'Length - 1) = Prefix
           and then Cmd_Name (Cmd_Name'Last - Suffix'Length + 1 ..
             Cmd_Name'Last) = Suffix
         then
            return Cmd_Name (Cmd_Name'First + Prefix'Length ..
              Cmd_Name'Last - Suffix'Length);
         end if;
         return "";
      end Req_Id_From_Filename;

      Req_Id : constant String :=
        (if Req_Id_J'Length > 0 then Req_Id_J
         else Req_Id_From_Filename);
   begin
      if Exists (Cmd_Path) then
         Delete_File (Cmd_Path);
      end if;

      if Req_Id'Length = 0 then
         return;
      end if;

      --  Answer a command that cannot be read, or the client only
      --  learns of it by timing out
      if Parse_Err'Length > 0 then
         Atomic_Write (Dir & "/resp_" & Req_Id & ".json",
           Error_Response (Req_Id, "invalid command JSON: " & Parse_Err));
         return;
      end if;

      if Cmd'Length = 0 then
         declare
            Resp_Path : constant String :=
              Dir & "/resp_" & Req_Id & ".json";
         begin
            Atomic_Write (Resp_Path,
              Error_Response (Req_Id, "missing command field"));
         end;
         return;
      end if;

      if Cmd = "screenshot" then
         Pending_Screenshot := True;
         Pending_Screenshot_Id := To_Unbounded_String (Req_Id);
         Adi.Window.Request_Redraw (Win);
      else
         declare
            Response  : constant String :=
              Execute_Command_Full (JSON, Cmd, Req_Id);
            Resp_Path : constant String :=
              Dir & "/resp_" & Req_Id & ".json";
         begin
            Atomic_Write (Resp_Path, Response);
         end;
      end if;
   end Process_Command_File;

   procedure Frame_Handler
     (Win : Adi.Window.Window_Handle)
   is
      use Ada.Directories;
      Dir  : constant String := To_String (MCP_Dir);
      Srch : Search_Type;
      Ent  : Directory_Entry_Type;

      Entry_Name : Unbounded_String;

      use type Ada.Calendar.Time;
      Now : constant Ada.Calendar.Time := Ada.Calendar.Clock;
   begin
      if Now - Last_Heartbeat >= Heartbeat_Period then
         Last_Heartbeat := Now;
         Write_File (Dir & "/ready", To_String (MCP_Pid_Str));
      end if;

      Start_Search (Srch, Dir, "cmd_*.json",
                    [Ordinary_File => True, others => False]);
      if More_Entries (Srch) then
         Get_Next_Entry (Srch, Ent);

         --  Read the entry out before ending the search rather than
         --  after it.
         Entry_Name := To_Unbounded_String (Simple_Name (Ent));
         End_Search (Srch);

         Process_Command_File (Win, Dir, To_String (Entry_Name));
      else
         End_Search (Srch);
      end if;
   exception
      when E : others =>
         Adi.Log.Error ("MCP command: "
                        & Ada.Exceptions.Exception_Information (E));
   end Frame_Handler;

   ---------------------------------------------------------------------------
   --  Public API
   ---------------------------------------------------------------------------

   function Default_Base_Dir return String is
     (Adi.OS.Temp_Path
        (if Adi.OS.Modes.Supported
         then "adi_mcp-" & Adi.OS.Modes.User_Id
         else "adi_mcp"));

   procedure Remove_Directory_Recursive (Path : String) is
      use Ada.Directories;
      Srch : Search_Type;
      Ent  : Directory_Entry_Type;
   begin
      if not Exists (Path) then return; end if;
      Start_Search (Srch, Path, "",
                    [Ordinary_File => True, others => False]);
      while More_Entries (Srch) loop
         Get_Next_Entry (Srch, Ent);
         Delete_File (Full_Name (Ent));
      end loop;
      End_Search (Srch);
      Delete_Directory (Path);
   exception
      when E : others =>
         Adi.Log.Debug ("MCP remove " & Path & ": "
                        & Ada.Exceptions.Exception_Name (E));
   end Remove_Directory_Recursive;

   procedure Cleanup_Stale_Dirs (Parent : String) is
      use Ada.Directories;
      Srch : Search_Type;
      Ent  : Directory_Entry_Type;
   begin
      if not Exists (Parent) then return; end if;
      Start_Search (Srch, Parent, "",
                    [Directory => True, others => False]);
      while More_Entries (Srch) loop
         Get_Next_Entry (Srch, Ent);
         declare
            Name   : constant String := Simple_Name (Ent);
            Status : constant Adi.OS.Modes.Status := Adi.OS.Modes.Lookup (Full_Name (Ent));
         begin
            --  Only a directory of this user's: not another's, and not
            --  a symbolic link to one elsewhere.
            if Name /= "." and then Name /= ".."
              and then (not Adi.OS.Modes.Supported
                        or else (Adi.OS.Modes."=" (Status.Kind, Adi.OS.Modes.Directory)
                                 and then Status.Mine))
            then
               declare
                  use type Ada.Calendar.Time;
                  Ready : constant String := Full_Name (Ent) & "/ready";
               begin
                  if not Exists (Ready)
                    or else Ada.Calendar.Clock - Modification_Time (Ready)
                              > Stale_After
                  then
                     Remove_Directory_Recursive (Full_Name (Ent));
                  end if;
               exception
                  when E : others =>
                     Adi.Log.Debug ("MCP stale check: "
                                    & Ada.Exceptions.Exception_Name (E));
               end;
            end if;
         end;
      end loop;
      End_Search (Srch);
   exception
      when E : others =>
         Adi.Log.Debug ("MCP cleanup: "
                        & Ada.Exceptions.Exception_Name (E));
   end Cleanup_Stale_Dirs;

   --  The parent, this user's alone: made at mode 0700, or, existing,
   --  taken when it is a directory, not a symbolic link, of this user's
   --  at 0700. One looser is set to 0700 only when it is the default
   --  directory (Expected) or made here; one made here and left unfit
   --  goes.
   function Prepare_Parent (Parent : String; Expected : Boolean) return Boolean is
      package M renames Adi.OS.Modes;
      use type M.Entry_Kind;
   begin
      if not M.Supported then
         if not Ada.Directories.Exists (Parent) then
            Ada.Directories.Create_Directory (Parent);
         end if;
         return True;
      end if;
      declare
         Made : constant Boolean := M.Make_Directory (Parent, 8#700#);
         S    : constant M.Status := M.Lookup (Parent);
         Fit  : constant Boolean :=
           S.Kind = M.Directory and then S.Mine
           and then (S.Mode = 8#700#
                     or else ((Made or else Expected)
                              and then M.Set_Mode (Parent, 8#700#)
                              and then M.Lookup (Parent).Mode = 8#700#));
      begin
         if Made and then not Fit then
            Ada.Directories.Delete_Directory (Parent);
         end if;
         return Fit;
      end;
   end Prepare_Parent;

   --  Dir, this process's own, in the private parent: made, or, existing
   --  (left by an earlier process of the same PID), kept when it is a
   --  directory, not a symbolic link, of this user's.
   function Prepare_Own (Dir : String) return Boolean is
      package M renames Adi.OS.Modes;
      use type M.Entry_Kind;
   begin
      if not Ada.Directories.Exists (Dir) and then M.Lookup (Dir).Kind = M.Missing then
         Ada.Directories.Create_Directory (Dir);
         return True;
      end if;
      return not M.Supported
        or else (M.Lookup (Dir).Kind = M.Directory and then M.Lookup (Dir).Mine);
   end Prepare_Own;

   procedure Initialize
     (Win      : Adi.Window.Window_Handle;
      Base_Dir : String := Default_Base_Dir)
   is
      use GNAT.OS_Lib;
      Pid_Str : constant String := Ada.Strings.Fixed.Trim
        (Integer'Image (Pid_To_Integer (Current_Process_Id)),
         Ada.Strings.Left);
      --  Symbolic links kept, so that one is seen for what it is.
      Parent  : constant String := Normalize_Pathname (Base_Dir, Resolve_Links => False);
      Dir     : constant String := Parent & "/" & Pid_Str;
   begin
      if Active or else not Adi.Window.Is_Valid (Win) then
         return;
      end if;

      begin
         if not Prepare_Parent
           (Parent,
            Expected => Parent = Normalize_Pathname (Default_Base_Dir, Resolve_Links => False))
         then
            Adi.Log.Error ("MCP off: " & Parent & " cannot be this user's alone");
            return;
         end if;
         Cleanup_Stale_Dirs (Parent);
         if not Prepare_Own (Dir) then
            Adi.Log.Error ("MCP off: " & Dir & " is not a directory of this user's");
            return;
         end if;
      exception
         when E : others =>
            Adi.Log.Error ("MCP off: " & Ada.Exceptions.Exception_Name (E)
                           & " making " & Dir);
            return;
      end;

      MCP_Dir := To_Unbounded_String (Dir);
      MCP_Window := Win;
      Active := True;

      MCP_Pid_Str := To_Unbounded_String (Pid_Str);
      Last_Heartbeat := Ada.Calendar.Clock;
      Write_File (Dir & "/ready", Pid_Str);

      Frame_Conn := Adi.Window.Connect_Frame
        (MCP_Window, Frame_Handler'Access);
      Post_Render_Conn := Adi.Window.Connect_Post_Render
        (MCP_Window, Post_Render_Handler'Access);
   end Initialize;

   procedure Finalize is
      use Ada.Directories;
      Dir : constant String := To_String (MCP_Dir);
   begin
      if not Active then return; end if;

      if Adi.Window.Is_Valid (MCP_Window) then
         declare
            Win : constant Adi.Window.Window_Ref := Adi.Window.Borrow (MCP_Window);
         begin
            Adi.Window.Disconnect_Frame (Win, Frame_Conn);
            Adi.Window.Disconnect_Post_Render (Win, Post_Render_Conn);
         end;
      end if;
      Frame_Conn := Adi.Window.Frame_Signals.No_Connection;
      Post_Render_Conn := Adi.Window.Post_Render_Signals.No_Connection;

      if Exists (Dir) then
         declare
            Srch : Search_Type;
            Ent  : Directory_Entry_Type;
         begin
            Start_Search (Srch, Dir, "",
                          [Ordinary_File => True, others => False]);
            while More_Entries (Srch) loop
               Get_Next_Entry (Srch, Ent);
               Delete_File (Full_Name (Ent));
            end loop;
            End_Search (Srch);
         exception
            when E : others =>
               Adi.Log.Debug ("MCP finalize files: "
                              & Ada.Exceptions.Exception_Name (E));
         end;
         begin
            Delete_Directory (Dir);
         exception
            when E : others =>
               Adi.Log.Debug ("MCP finalize dir: "
                              & Ada.Exceptions.Exception_Name (E));
         end;
      end if;

      Active := False;
      MCP_Window := Adi.Window.Null_Window_Handle;
   end Finalize;

   function Is_Active return Boolean is
   begin
      return Active;
   end Is_Active;

end Adi.MCP;
