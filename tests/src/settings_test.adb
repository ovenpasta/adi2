pragma Ada_2022;

with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Ada.Text_IO; use Ada.Text_IO;

with Adi.Settings;              use Adi.Settings;
with Adi.Settings.JSON_Backend; use Adi.Settings.JSON_Backend;

with Test_Support;
with Adi.OS;

procedure Settings_Test is

   procedure Assert (Cond : Boolean; Msg : String)
     renames Test_Support.Assert;

   Tmp_Dir : constant String :=
     Adi.OS.Temp_Path ("adi_settings_test") & Adi.OS.Path_Separator;

   procedure Ensure_Tmp_Dir is
   begin
      if not Ada.Directories.Exists (Tmp_Dir) then
         Ada.Directories.Create_Path (Tmp_Dir);
      end if;
   end Ensure_Tmp_Dir;

   procedure Cleanup is
   begin
      if Ada.Directories.Exists (Tmp_Dir & "settings.json") then
         Ada.Directories.Delete_File (Tmp_Dir & "settings.json");
      end if;
      if Ada.Directories.Exists (Tmp_Dir & "settings.json.tmp") then
         Ada.Directories.Delete_File (Tmp_Dir & "settings.json.tmp");
      end if;
      if Ada.Directories.Exists (Tmp_Dir) then
         Ada.Directories.Delete_Directory (Tmp_Dir);
      end if;
   exception
      when others => null;
   end Cleanup;

   ---------------------------------------------------------------------------
   --  Test: Setting_Value scalar constructors and extractors
   ---------------------------------------------------------------------------

   procedure Test_Scalar_Values is
   begin
      Put_Line ("-- Scalar Value Tests --");

      --  Null
      declare
         V : constant Setting_Value := Null_Value;
      begin
         Assert (Kind (V) = Null_Kind, "Null_Value kind");
      end;

      --  String
      declare
         V : constant Setting_Value := To_Value ("hello");
      begin
         Assert (Kind (V) = String_Kind, "String kind");
         Assert (As_String (V) = "hello", "String value");
      end;

      --  Integer
      declare
         V : constant Setting_Value := To_Value (Long_Integer (42));
      begin
         Assert (Kind (V) = Integer_Kind, "Integer kind");
         Assert (As_Integer (V) = 42, "Integer value");
      end;

      declare
         V : constant Setting_Value := To_Value (Long_Integer (-99));
      begin
         Assert (As_Integer (V) = -99, "Negative integer value");
      end;

      --  Float
      declare
         V : constant Setting_Value := To_Value (Long_Float (3.14));
      begin
         Assert (Kind (V) = Float_Kind, "Float kind");
         Assert (abs (As_Float (V) - 3.14) < 0.001, "Float value");
      end;

      --  Boolean
      declare
         V_True  : constant Setting_Value := To_Value (True);
         V_False : constant Setting_Value := To_Value (False);
      begin
         Assert (Kind (V_True) = Boolean_Kind, "Boolean kind");
         Assert (As_Boolean (V_True) = True, "Boolean true");
         Assert (As_Boolean (V_False) = False, "Boolean false");
      end;
   end Test_Scalar_Values;

   ---------------------------------------------------------------------------
   --  Test: Wrong kind extractors raise Constraint_Error
   ---------------------------------------------------------------------------

   procedure Test_Wrong_Kind is
      V : constant Setting_Value := To_Value ("text");
   begin
      Put_Line ("-- Wrong Kind Tests --");

      begin
         declare
            Dummy : constant Long_Integer := As_Integer (V);
            pragma Unreferenced (Dummy);
         begin
            Assert (False, "As_Integer on string should raise");
         end;
      exception
         when Constraint_Error =>
            Assert (True, "As_Integer on string raises Constraint_Error");
      end;

      begin
         declare
            Dummy : constant Boolean := As_Boolean (V);
            pragma Unreferenced (Dummy);
         begin
            Assert (False, "As_Boolean on string should raise");
         end;
      exception
         when Constraint_Error =>
            Assert (True, "As_Boolean on string raises Constraint_Error");
      end;
   end Test_Wrong_Kind;

   ---------------------------------------------------------------------------
   --  Test: List operations
   ---------------------------------------------------------------------------

   procedure Test_List is
   begin
      Put_Line ("-- List Tests --");

      declare
         L : Setting_Value := Empty_List;
      begin
         Assert (Kind (L) = List_Kind, "Empty list kind");
         Assert (Length (L) = 0, "Empty list length");

         Append (L, To_Value ("first"));
         Append (L, To_Value ("second"));
         Append (L, To_Value (Long_Integer (3)));

         Assert (Length (L) = 3, "List length after appends");
         Assert (As_String (Element (L, 1)) = "first", "List element 1");
         Assert (As_String (Element (L, 2)) = "second", "List element 2");
         Assert (As_Integer (Element (L, 3)) = 3, "List element 3");
      end;
   end Test_List;

   ---------------------------------------------------------------------------
   --  Test: Map operations
   ---------------------------------------------------------------------------

   procedure Test_Map is
   begin
      Put_Line ("-- Map Tests --");

      declare
         M : Setting_Value := Empty_Map;
      begin
         Assert (Kind (M) = Map_Kind, "Empty map kind");
         Assert (not Contains (M, "key"), "Empty map contains");

         Insert (M, "name", To_Value ("Adi"));
         Insert (M, "version", To_Value (Long_Integer (2)));

         Assert (Contains (M, "name"), "Map contains 'name'");
         Assert (As_String (Get (M, "name")) = "Adi", "Map get 'name'");
         Assert (As_Integer (Get (M, "version")) = 2, "Map get 'version'");
         Assert (Kind (Get (M, "missing")) = Null_Kind,
                 "Map get missing returns Null");

         Insert (M, "name", To_Value ("Adi2"));
         Assert (As_String (Get (M, "name")) = "Adi2",
                 "Map replace existing key");
      end;
   end Test_Map;

   ---------------------------------------------------------------------------
   --  Test: Value assignment produces independent deep copies
   ---------------------------------------------------------------------------

   procedure Test_Deep_Copy is
   begin
      Put_Line ("-- Deep Copy Tests --");

      declare
         A : constant Setting_Value := To_Value ("original");
         B : Setting_Value := A;
         pragma Unreferenced (B);
      begin
         B := To_Value ("modified");
         Assert (As_String (A) = "original",
                 "Scalar assignment produces independent copy");
      end;

      declare
         M1 : Setting_Value := Empty_Map;
         M2 : Setting_Value;
      begin
         Insert (M1, "key", To_Value ("val1"));
         M2 := M1;
         Insert (M2, "key", To_Value ("val2"));
         Assert (As_String (Get (M1, "key")) = "val1",
                 "Map copy is independent");
         Assert (As_String (Get (M2, "key")) = "val2",
                 "Map copy has new value");
      end;

      declare
         L1 : Setting_Value := Empty_List;
         L2 : Setting_Value;
      begin
         Append (L1, To_Value ("a"));
         L2 := L1;
         Append (L2, To_Value ("b"));
         Assert (Length (L1) = 1, "List copy: original unchanged");
         Assert (Length (L2) = 2, "List copy: copy has new element");
      end;
   end Test_Deep_Copy;

   ---------------------------------------------------------------------------
   --  Test: Settings_Store basic operations (no file I/O)
   ---------------------------------------------------------------------------

   procedure Test_Store_Basic is
      Store : Settings_Store;
      B     : aliased JSON_Settings_Backend;
   begin
      Put_Line ("-- Store Basic Tests --");

      Store.Initialize ("test_org", "test_app",
                        Backend => B'Unchecked_Access);

      Store.Set ("name", "Adi");
      Store.Set ("width", Long_Integer (800));
      Store.Set ("scale", Long_Float (1.5));
      Store.Set ("fullscreen", True);

      Assert (Store.Get_String ("name") = "Adi", "Store get string");
      Assert (Store.Get_Integer ("width") = 800, "Store get integer");
      Assert (abs (Store.Get_Float ("scale") - 1.5) < 0.001,
              "Store get float");
      Assert (Store.Get_Boolean ("fullscreen") = True, "Store get boolean");

      Assert (Store.Get_String ("missing", "def") = "def",
              "Default string");
      Assert (Store.Get_Integer ("missing", 99) = 99,
              "Default integer");
      Assert (Store.Get_Float ("missing", 2.0) = 2.0,
              "Default float");
      Assert (Store.Get_Boolean ("missing", True) = True,
              "Default boolean");

      --  Contains
      Assert (Store.Contains ("name"), "Contains existing key");
      Assert (not Store.Contains ("missing"), "Contains missing key");

      --  Remove
      Store.Remove ("name");
      Assert (not Store.Contains ("name"), "Remove key");

      --  Clear
      Store.Set ("a", "1");
      Store.Set ("b", "2");
      Store.Clear;
      Assert (not Store.Contains ("a"), "Clear removes all (a)");
      Assert (not Store.Contains ("b"), "Clear removes all (b)");
   end Test_Store_Basic;

   ---------------------------------------------------------------------------
   --  Test: Dot-path navigation and auto-creation
   ---------------------------------------------------------------------------

   procedure Test_Dot_Paths is
      Store : Settings_Store;
      B     : aliased JSON_Settings_Backend;
   begin
      Put_Line ("-- Dot-Path Tests --");

      Store.Initialize ("test_org", "test_app",
                        Backend => B'Unchecked_Access);

      Store.Set ("window.width", Long_Integer (1024));
      Store.Set ("window.height", Long_Integer (768));
      Store.Set ("window.title", "My App");

      Assert (Store.Get_Integer ("window.width") = 1024,
              "Dot-path get nested integer");
      Assert (Store.Get_String ("window.title") = "My App",
              "Dot-path get nested string");

      Store.Set ("ui.theme.name", "dark");
      Assert (Store.Get_String ("ui.theme.name") = "dark",
              "Dot-path 3-level nesting");

      declare
         Window_Val : constant Setting_Value := Store.Get ("window");
      begin
         Assert (Kind (Window_Val) = Map_Kind,
                 "Dot-path parent is a map");
         Assert (As_Integer (Get (Window_Val, "width")) = 1024,
                 "Dot-path parent map contents");
      end;

      Store.Remove ("window.title");
      Assert (not Store.Contains ("window.title"),
              "Remove nested key");
      Assert (Store.Contains ("window.width"),
              "Remove nested key preserves siblings");
   end Test_Dot_Paths;

   ---------------------------------------------------------------------------
   --  Test: Escaped dots in key segments
   ---------------------------------------------------------------------------

   procedure Test_Escaped_Dots is
      Store : Settings_Store;
      B     : aliased JSON_Settings_Backend;
   begin
      Put_Line ("-- Escaped Dot Tests --");

      Store.Initialize ("test_org", "test_app",
                        Backend => B'Unchecked_Access);

      --  "app\.version" -> single segment "app.version"
      Store.Set ("app\.version", "1.0");
      Assert (Store.Get_String ("app\.version") = "1.0",
              "Escaped dot in key");

      --  "meta.app\.name" -> segments ["meta", "app.name"]
      Store.Set ("meta.app\.name", "MyApp");
      Assert (Store.Get_String ("meta.app\.name") = "MyApp",
              "Escaped dot in nested key");
   end Test_Escaped_Dots;

   ---------------------------------------------------------------------------
   --  Test: JSON save/load round-trip
   ---------------------------------------------------------------------------

   procedure Test_JSON_Round_Trip is
   begin
      Put_Line ("-- JSON Round-Trip Tests --");

      Ensure_Tmp_Dir;

      declare
         B    : aliased JSON_Settings_Backend;
         Path : constant String := Tmp_Dir & "settings.json";
         Data : Setting_Value := Empty_Map;
      begin
         Insert (Data, "name", To_Value ("TestApp"));
         Insert (Data, "count", To_Value (Long_Integer (42)));
         Insert (Data, "ratio", To_Value (Long_Float (2.5)));
         Insert (Data, "enabled", To_Value (True));

         declare
            Window : Setting_Value := Empty_Map;
         begin
            Insert (Window, "width", To_Value (Long_Integer (800)));
            Insert (Window, "height", To_Value (Long_Integer (600)));
            Insert (Data, "window", Window);
         end;

         --  List
         declare
            Tags : Setting_Value := Empty_List;
         begin
            Append (Tags, To_Value ("gui"));
            Append (Tags, To_Value ("ada"));
            Insert (Data, "tags", Tags);
         end;

         --  Null
         Insert (Data, "optional", Null_Value);

         --  Save
         B.Save (Path, Data);

         Assert (Ada.Directories.Exists (Path),
                 "JSON file created");

         declare
            Loaded : constant Setting_Value := B.Load (Path);
         begin
            Assert (Kind (Loaded) = Map_Kind, "Loaded is a map");
            Assert (As_String (Get (Loaded, "name")) = "TestApp",
                    "Round-trip string");
            Assert (As_Integer (Get (Loaded, "count")) = 42,
                    "Round-trip integer");
            Assert (abs (As_Float (Get (Loaded, "ratio")) - 2.5) < 0.001,
                    "Round-trip float");
            Assert (As_Boolean (Get (Loaded, "enabled")) = True,
                    "Round-trip boolean");
            Assert (Kind (Get (Loaded, "optional")) = Null_Kind,
                    "Round-trip null");

            declare
               W : constant Setting_Value := Get (Loaded, "window");
            begin
               Assert (Kind (W) = Map_Kind, "Round-trip nested map kind");
               Assert (As_Integer (Get (W, "width")) = 800,
                       "Round-trip nested integer");
            end;

            --  List
            declare
               T : constant Setting_Value := Get (Loaded, "tags");
            begin
               Assert (Kind (T) = List_Kind, "Round-trip list kind");
               Assert (Length (T) = 2, "Round-trip list length");
               Assert (As_String (Element (T, 1)) = "ada"
                       or else As_String (Element (T, 1)) = "gui",
                       "Round-trip list element present");
            end;
         end;
      end;
   end Test_JSON_Round_Trip;

   ---------------------------------------------------------------------------
   --  Test: Special character string preservation
   ---------------------------------------------------------------------------

   procedure Test_Special_Chars is
   begin
      Put_Line ("-- Special Character Tests --");

      declare
         B    : aliased JSON_Settings_Backend;
         Path : constant String := Tmp_Dir & "settings.json";
         Data : Setting_Value := Empty_Map;
      begin
         Ensure_Tmp_Dir;

         Insert (Data, "quotes", To_Value ("He said ""hello"""));
         Insert (Data, "backslash", To_Value ("path\to\file"));
         Insert (Data, "newlines", To_Value ("line1" & ASCII.LF & "line2"));
         Insert (Data, "tabs", To_Value ("col1" & ASCII.HT & "col2"));
         Insert (Data, "empty", To_Value (""));

         B.Save (Path, Data);

         declare
            Loaded : constant Setting_Value := B.Load (Path);
         begin
            Assert (As_String (Get (Loaded, "quotes")) =
                    "He said ""hello""",
                    "Escaped quotes round-trip");
            Assert (As_String (Get (Loaded, "backslash")) =
                    "path\to\file",
                    "Backslash round-trip");
            Assert (As_String (Get (Loaded, "newlines")) =
                    "line1" & ASCII.LF & "line2",
                    "Newline round-trip");
            Assert (As_String (Get (Loaded, "tabs")) =
                    "col1" & ASCII.HT & "col2",
                    "Tab round-trip");
            Assert (As_String (Get (Loaded, "empty")) = "",
                    "Empty string round-trip");
         end;
      end;
   end Test_Special_Chars;

   ---------------------------------------------------------------------------
   --  Test: The file holds the bytes of the strings saved
   ---------------------------------------------------------------------------

   procedure Test_Saved_Bytes is
      function B (Code : Natural) return Character is (Character'Val (Code));

      --  UTF-8 for U+00C8 and U+20AC
      E_Grave : constant String := B (16#C3#) & B (16#88#);
      Euro    : constant String := B (16#E2#) & B (16#82#) & B (16#AC#);

      function File_Bytes (Path : String) return String is
         package SIO renames Ada.Streams.Stream_IO;
         F : SIO.File_Type;
      begin
         SIO.Open (F, SIO.In_File, Path);
         return Result : String (1 .. Natural (SIO.Size (F))) do
            String'Read (SIO.Stream (F), Result);
            SIO.Close (F);
         end return;
      end File_Bytes;
   begin
      Put_Line ("-- Saved Bytes Tests --");

      declare
         Backend : aliased JSON_Settings_Backend;
         Path    : constant String := Tmp_Dir & "settings.json";
         Data    : Setting_Value := Empty_Map;
      begin
         Ensure_Tmp_Dir;

         Insert (Data, "text", To_Value (E_Grave & Euro));
         Backend.Save (Path, Data);

         Assert (Ada.Strings.Fixed.Index
                   (File_Bytes (Path), """" & E_Grave & Euro & """") > 0,
                 "Saved bytes: UTF-8 text is written unchanged");
      end;
   end Test_Saved_Bytes;

   ---------------------------------------------------------------------------
   --  Test: Non-ASCII text survives a save and load
   ---------------------------------------------------------------------------

   procedure Test_Non_ASCII is
      function B (Code : Natural) return Character is (Character'Val (Code));

      --  The second byte of each is in 16#80# .. 16#9F#
      E_Grave : constant String := B (16#C3#) & B (16#88#);
      Euro    : constant String := B (16#E2#) & B (16#82#) & B (16#AC#);
      Em_Dash : constant String := B (16#E2#) & B (16#80#) & B (16#94#);
   begin
      Put_Line ("-- Non-ASCII Tests --");

      declare
         Backend : aliased JSON_Settings_Backend;
         Path    : constant String := Tmp_Dir & "settings.json";
         Data    : Setting_Value := Empty_Map;
      begin
         Ensure_Tmp_Dir;

         Insert (Data, "e_grave", To_Value (E_Grave));
         Insert (Data, "euro", To_Value (Euro));
         Insert (Data, "em_dash", To_Value (Em_Dash));
         Insert (Data, "plain", To_Value ("kept"));

         Backend.Save (Path, Data);

         declare
            Loaded : constant Setting_Value := Backend.Load (Path);
         begin
            Assert (Kind (Loaded) = Map_Kind,
                    "Non-ASCII: the file loads back as a map");
            if Kind (Loaded) = Map_Kind then
               Assert (As_String (Get (Loaded, "e_grave")) = E_Grave,
                       "Non-ASCII: U+00C8 round-trip");
               Assert (As_String (Get (Loaded, "euro")) = Euro,
                       "Non-ASCII: U+20AC round-trip");
               Assert (As_String (Get (Loaded, "em_dash")) = Em_Dash,
                       "Non-ASCII: U+2014 round-trip");
               Assert (As_String (Get (Loaded, "plain")) = "kept",
                       "Non-ASCII: the other settings are kept");
            end if;
         end;
      end;
   end Test_Non_ASCII;

   ---------------------------------------------------------------------------
   --  Test: Control characters survive a save and load
   ---------------------------------------------------------------------------

   procedure Test_Control_Chars is
      --  Escape_String writes these as backslash-u escapes
      Esc_Text  : constant String := "a" & Character'Val (16#1B#) & "b";
      Soh_Text  : constant String := [1 => Character'Val (16#01#)];
   begin
      Put_Line ("-- Control Character Tests --");

      declare
         Backend : aliased JSON_Settings_Backend;
         Path    : constant String := Tmp_Dir & "settings.json";
         Data    : Setting_Value := Empty_Map;
      begin
         Ensure_Tmp_Dir;

         Insert (Data, "esc", To_Value (Esc_Text));
         Insert (Data, "soh", To_Value (Soh_Text));
         Insert (Data, "plain", To_Value ("kept"));

         Backend.Save (Path, Data);

         declare
            Loaded : constant Setting_Value := Backend.Load (Path);
         begin
            Assert (Kind (Loaded) = Map_Kind,
                    "Control chars: the file loads back as a map");
            if Kind (Loaded) = Map_Kind then
               Assert (As_String (Get (Loaded, "esc")) = Esc_Text,
                       "Control chars: ESC round-trip");
               Assert (As_String (Get (Loaded, "soh")) = Soh_Text,
                       "Control chars: U+0001 round-trip");
               Assert (As_String (Get (Loaded, "plain")) = "kept",
                       "Control chars: the other settings are kept");
            end if;
         end;
      end;
   end Test_Control_Chars;

   --  Keys the file must escape: Load looks each one up by its decoded
   --  name, and one it cannot find loses the whole file
   procedure Test_Escaped_Keys is
      Quote_Key : constant String := "say ""hi""";
      Slash_Key : constant String := "a\b";
      Esc_Key   : constant String := "x" & Character'Val (16#1B#) & "y";
   begin
      Put_Line ("-- Escaped Key Tests --");

      declare
         Backend : aliased JSON_Settings_Backend;
         Path    : constant String := Tmp_Dir & "settings.json";
         Data    : Setting_Value := Empty_Map;
      begin
         Ensure_Tmp_Dir;

         Insert (Data, Quote_Key, To_Value ("q"));
         Insert (Data, Slash_Key, To_Value ("s"));
         Insert (Data, Esc_Key, To_Value ("e"));
         Insert (Data, "plain", To_Value ("kept"));

         Backend.Save (Path, Data);

         declare
            Loaded : constant Setting_Value := Backend.Load (Path);
         begin
            Assert (Kind (Loaded) = Map_Kind,
                    "Escaped keys: the file loads back as a map");
            if Kind (Loaded) = Map_Kind then
               Assert (As_String (Get (Loaded, Quote_Key)) = "q",
                       "Escaped keys: a key holding quotes");
               Assert (As_String (Get (Loaded, Slash_Key)) = "s",
                       "Escaped keys: a key holding a backslash");
               Assert (As_String (Get (Loaded, Esc_Key)) = "e",
                       "Escaped keys: a key holding ESC");
               Assert (As_String (Get (Loaded, "plain")) = "kept",
                       "Escaped keys: the other settings are kept");
            end if;
         end;
      end;
   end Test_Escaped_Keys;

   ---------------------------------------------------------------------------
   --  Test: Load from non-existent file returns Null_Value
   ---------------------------------------------------------------------------

   procedure Test_Missing_File is
   begin
      Put_Line ("-- Missing File Tests --");

      declare
         B : aliased JSON_Settings_Backend;
         V : constant Setting_Value :=
           B.Load (Adi.OS.Temp_Path ("adi_settings_test_nonexistent")
                   & Adi.OS.Path_Separator & "settings.json");
      begin
         Assert (Kind (V) = Null_Kind,
                 "Load non-existent file returns Null");
      end;
   end Test_Missing_File;

   ---------------------------------------------------------------------------
   --  Test: Is_Loaded tells a damaged file from an absent one
   ---------------------------------------------------------------------------

   procedure Test_Is_Loaded is
      Store : Settings_Store;

      procedure Remove_File is
      begin
         if Ada.Directories.Exists (Store.File_Path) then
            Ada.Directories.Delete_File (Store.File_Path);
         end if;
      end Remove_File;

      procedure Expect
        (Text : String; Loaded : Boolean; Value : Long_Integer; What : String)
      is
         F : File_Type;
      begin
         Create (F, Out_File, Store.File_Path);
         Put (F, Text);
         Close (F);
         Store.Load;
         Assert (Store.Is_Loaded = Loaded, "Is_Loaded: " & What);
         Assert (Store.Get_Integer ("a", Default => 7) = Value,
                 "Value after loading: " & What);
      end Expect;
   begin
      Put_Line ("-- Is_Loaded Tests --");

      Store.Initialize ("test_org", "settings_test");
      Remove_File;
      Assert (not Store.Is_Loaded, "Is_Loaded: before any Load");
      Store.Load;
      Assert (Store.Is_Loaded, "Is_Loaded: absent file");
      Assert (Store.Get_Integer ("a", Default => 7) = 7,
              "Value after loading: absent file");

      Expect ("{""a"": 1}", True, 1, "good file");
      Expect ("{""a"": 2", False, 7, "damaged file");
      Expect ("{""a"": 3}", True, 3, "good file after a damaged one");
      Expect ("[1]", False, 7, "a list");
      Expect ("null", False, 7, "null");
      Expect ("", False, 7, "an empty file");

      Remove_File;
      Ada.Directories.Create_Directory (Store.File_Path);
      Store.Load;
      Assert (not Store.Is_Loaded, "Is_Loaded: a file that cannot be read");
      Ada.Directories.Delete_Directory (Store.File_Path);
   end Test_Is_Loaded;

   ---------------------------------------------------------------------------
   --  Test: Save to an unwritable path propagates the failure
   ---------------------------------------------------------------------------

   procedure Test_Save_Failure_Raises is
      B : aliased JSON_Settings_Backend;
      V : Setting_Value := Empty_Map;
   begin
      Put_Line ("-- Save Failure Tests --");

      Insert (V, "key", To_Value ("value"));
      begin
         B.Save ("/nonexistent_adi_dir/settings.json", V);
         Assert (False, "Save to unwritable path should raise");
      exception
         when others =>
            Assert (True, "Save to unwritable path raises");
      end;
   end Test_Save_Failure_Raises;

   ---------------------------------------------------------------------------
   --  Test: Empty store
   ---------------------------------------------------------------------------

   procedure Test_Empty_Store is
      Store : Settings_Store;
      B     : aliased JSON_Settings_Backend;
   begin
      Put_Line ("-- Empty Store Tests --");

      Store.Initialize ("test_org", "test_app",
                        Backend => B'Unchecked_Access);

      Assert (Store.Get_String ("any") = "", "Empty store default string");
      Assert (Store.Get_Integer ("any") = 0, "Empty store default integer");
      Assert (not Store.Contains ("any"), "Empty store contains");
   end Test_Empty_Store;

   ---------------------------------------------------------------------------
   --  Test: Nested structure operations
   ---------------------------------------------------------------------------

   procedure Test_Nested_Structures is
      Store : Settings_Store;
      B     : aliased JSON_Settings_Backend;
   begin
      Put_Line ("-- Nested Structure Tests --");

      Store.Initialize ("test_org", "test_app",
                        Backend => B'Unchecked_Access);

      declare
         Servers : Setting_Value := Empty_List;
         S1      : Setting_Value := Empty_Map;
         S2      : Setting_Value := Empty_Map;
      begin
         Insert (S1, "host", To_Value ("localhost"));
         Insert (S1, "port", To_Value (Long_Integer (8080)));
         Insert (S2, "host", To_Value ("remote.example.com"));
         Insert (S2, "port", To_Value (Long_Integer (443)));
         Append (Servers, S1);
         Append (Servers, S2);
         Store.Set ("network.servers", Servers);
      end;

      declare
         V : constant Setting_Value := Store.Get ("network.servers");
      begin
         Assert (Kind (V) = List_Kind, "Nested list via store");
         Assert (Length (V) = 2, "Nested list length");

         declare
            First : constant Setting_Value := Element (V, 1);
         begin
            Assert (As_String (Get (First, "host")) = "localhost",
                    "Nested list element map field");
            Assert (As_Integer (Get (First, "port")) = 8080,
                    "Nested list element map int field");
         end;
      end;
   end Test_Nested_Structures;

   ---------------------------------------------------------------------------
   --  Test: Contains with null-valued keys
   ---------------------------------------------------------------------------

   procedure Test_Null_Value_Contains is
      Store : Settings_Store;
      B     : aliased JSON_Settings_Backend;
   begin
      Put_Line ("-- Null Value Contains Tests --");

      Store.Initialize ("test_org", "test_app",
                        Backend => B'Unchecked_Access);

      Store.Set ("explicit_null", Null_Value);

      Assert (Store.Contains ("explicit_null"),
              "Contains returns True for explicitly-set null key");

      Assert (Kind (Store.Get ("explicit_null")) = Null_Kind,
              "Get returns Null_Kind for null-valued key");

      Assert (not Store.Contains ("never_set"),
              "Contains returns False for never-set key");
   end Test_Null_Value_Contains;

   ---------------------------------------------------------------------------
   --  Test: Default backend (Initialize with null)
   ---------------------------------------------------------------------------

   procedure Test_Default_Backend is
      Store : Settings_Store;
   begin
      Put_Line ("-- Default Backend Tests --");

      --  Initialize with no backend argument (defaults to null -> JSON)
      Store.Initialize ("test_org", "test_app");

      Store.Set ("key", "value");
      Assert (Store.Get_String ("key") = "value",
              "Default backend: set/get works");
      Assert (Store.Contains ("key"),
              "Default backend: contains works");
   end Test_Default_Backend;

   ---------------------------------------------------------------------------
   --  Test: Long JSON lines (>4096 chars)
   ---------------------------------------------------------------------------

   procedure Test_Long_Lines is
   begin
      Put_Line ("-- Long Line Tests --");

      declare
         B    : aliased JSON_Settings_Backend;
         Path : constant String := Tmp_Dir & "settings.json";
         Data : Setting_Value := Empty_Map;
         Long : constant String (1 .. 8000) := [others => 'x'];
      begin
         Ensure_Tmp_Dir;

         Insert (Data, "long_value", To_Value (Long));

         B.Save (Path, Data);

         declare
            Loaded : constant Setting_Value := B.Load (Path);
         begin
            Assert (Kind (Loaded) = Map_Kind,
                    "Long line: loaded as map");
            Assert (As_String (Get (Loaded, "long_value"))'Length = 8000,
                    "Long line: value length preserved");
            Assert (As_String (Get (Loaded, "long_value")) = Long,
                    "Long line: value content preserved");
         end;
      end;
   end Test_Long_Lines;

begin
   Test_Support.Start_Suite ("Adi.Settings Test Suite");
   Put_Line ("");

   Test_Scalar_Values;
   Test_Wrong_Kind;
   Test_List;
   Test_Map;
   Test_Deep_Copy;
   Test_Store_Basic;
   Test_Dot_Paths;
   Test_Escaped_Dots;
   Test_JSON_Round_Trip;
   Test_Special_Chars;
   Test_Saved_Bytes;
   Test_Non_ASCII;
   Test_Control_Chars;
   Test_Escaped_Keys;
   Test_Missing_File;
   Test_Is_Loaded;
   Test_Save_Failure_Raises;
   Test_Empty_Store;
   Test_Nested_Structures;
   Test_Null_Value_Contains;
   Test_Default_Backend;
   Test_Long_Lines;

   Cleanup;

   Test_Support.Finish;
end Settings_Test;
