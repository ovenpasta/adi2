--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Command_Line;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded;

with Adi.App;
with Adi.Assets;
with Adi.Font;
with Adi.RLottie;
with Adi.Widget.RLottie;
with Adi.Layout_Util;
with Adi.Log;
with Adi.MCP;
with Adi.OS;
with Adi.Settings;
with Adi.Settings.JSON_Backend;
with Adi.Widget.Context_Menu;
with Adi.Window;

with Browser_Net;
with Browser_Session;
with Browser_Styles;
with Browser_Trust;
with Browser_UI;
with Browser_URLs;

--  adi_browser [URL or words]: opens URL, searches for the words, or
--  shows the start page. The settings file (Adi.Settings, Org "Adi",
--  App "Browser") holds the search engine under Search_Engine_Key, a
--  URL with %s where the query goes, and under CA_Path_Key the absolute
--  path of a PEM file or directory of certificates that https trusts
--  instead of the system store ("" for none; Browser_Trust); it is
--  written with the defaults when there is no file yet, and never
--  rewritten. Trust is chosen once, here; a file or value that cannot
--  be read refuses https rather than drop the override.
procedure Adi_Browser is

   Search_Engine_Key : constant String := "search.engine";
   CA_Path_Key       : constant String := "tls.ca_path";
   CA_Path           : Ada.Strings.Unbounded.Unbounded_String;
   CA_Problem        : Ada.Strings.Unbounded.Unbounded_String;

   package UI is new Browser_UI.Instance;

   function Read_Asset (Name : String) return String is
      use Ada.Streams.Stream_IO;
      Path : constant String := Adi.OS.Base_Path & "../assets/" & Name;
      F    : File_Type;
   begin
      if not Ada.Directories.Exists (Path) then
         return "";
      end if;
      Open (F, In_File, Path);
      declare
         Buffer : String (1 .. Natural (Ada.Directories.Size (Path)));
      begin
         String'Read (Stream (F), Buffer);
         Close (F);
         return Buffer;
      end;
   end Read_Asset;

   A : Adi.App.App;
   W : Adi.Window.Window_Handle;
   Spinner : Adi.RLottie.Animation_Handle;
   Settings : Adi.Settings.Settings_Store;

begin
   A.Init;
   Adi.Layout_Util.Set_Px_Maps_To_Dip (True);
   A.Set_Target_FPS (60);
   --  A page's font-family names installed faces, not only generics.
   Adi.Font.Enable_System_Font_Search;

   UI.On_Back    := Browser_Session.On_Back'Access;
   UI.On_Forward := Browser_Session.On_Forward'Access;
   UI.On_Reload  := Browser_Session.On_Reload'Access;
   UI.On_Go      := Browser_Session.On_Go'Access;
   UI.On_Enter   := Browser_Session.On_Go'Access;

   Adi.Widget.Context_Menu.Set_Default_Menu_Styles
     (Browser_Styles.Context_Menu_Class_Part_Styles);
   Adi.Widget.Context_Menu.Set_Default_Item_Styles
     (Browser_Styles.Context_Menu_Item_Class_Part_Styles);

   --  Icons and the spinner come from the assets beside the binary.
   Adi.Assets.Add_Path (Adi.OS.Base_Path & "../assets/");

   W := UI.Build;

   Spinner := Adi.RLottie.Load_From_File (Adi.OS.Base_Path & "../assets/spinner.json");
   Adi.Widget.RLottie.Set_Animation (UI.Spinner, Spinner);

   Browser_Session.Attach
     (View        => UI.View,
      Address     => UI.Address,
      Status      => UI.Status,
      Back        => UI.Back_Button,
      Forward     => UI.Forward_Button,
      Reload      => UI.Reload_Button,
      Spinner     => UI.Spinner,
      Default_CSS => Read_Asset ("default.css"));

   --  No settings without a place for them.
   if Adi.OS.Pref_Path ("Adi", "Browser") /= "" then
      Settings.Initialize (Org => "Adi", App => "Browser");
      Settings.Load;
      declare
         Engine : constant String :=
           Settings.Get_String (Search_Engine_Key, Default => Browser_URLs.Default_Search_Engine);
      begin
         if Browser_URLs.Is_Search_Template (Engine) then
            Browser_Session.Set_Search_Engine (Engine);
         else
            Adi.Log.Warning ("adi_browser: " & Search_Engine_Key & " in " & Settings.File_Path
                             & " is no http or https URL with %s: the default is used");
         end if;
      end;
      --  Read apart from the store, which reads a file that does not
      --  parse as an empty one: that must not drop an override.
      declare
         Backend : Adi.Settings.JSON_Backend.JSON_Settings_Backend;
      begin
         Browser_Trust.Read_Override
           (Root     => Backend.Load (Settings.File_Path),
            Exists   => Ada.Directories.Exists (Settings.File_Path),
            File     => Settings.File_Path,
            Override => CA_Path,
            Problem  => CA_Problem);
      end;
      if not Ada.Directories.Exists (Settings.File_Path) then
         Settings.Set (Search_Engine_Key, Browser_URLs.Default_Search_Engine);
         Settings.Set (CA_Path_Key, "");
         begin
            Settings.Save;
         exception
            when others =>
               Adi.Log.Warning ("adi_browser: cannot write " & Settings.File_Path);
         end;
      end if;
   else
      Adi.Log.Info ("adi_browser: no place for settings, so none are read and "
                    & CA_Path_Key & " is not set");
   end if;

   declare
      Trust : constant Browser_Trust.Choice :=
        Browser_Trust.Choose (Ada.Strings.Unbounded.To_String (CA_Path),
                              Ada.Strings.Unbounded.To_String (CA_Problem));
   begin
      Browser_Session.Set_Trust (Trust);
      if Trust.Warning then
         Adi.Log.Warning ("adi_browser: " & Ada.Strings.Unbounded.To_String (Trust.Description));
      else
         Adi.Log.Info ("adi_browser: " & Ada.Strings.Unbounded.To_String (Trust.Description));
      end if;
   end;

   if Ada.Command_Line.Argument_Count >= 1 then
      Browser_Session.Go_To_Input (Ada.Command_Line.Argument (1));
   else
      Browser_Session.Show_Start;
   end if;

   Adi.Window.Connect_Frame (W, Browser_Session.Tick'Access);
   Adi.MCP.Initialize (W);
   A.Add_Window (W);
   A.Run;
   Adi.MCP.Finalize;
   Browser_Net.Stop;
exception
   --  The workers wait for Stop: without it the program never ends.
   when others =>
      Browser_Net.Stop;
      raise;
end Adi_Browser;
