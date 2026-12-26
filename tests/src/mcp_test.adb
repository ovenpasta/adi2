pragma Ada_2022;

with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Streams.Stream_IO;
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Characters.Handling;
with Ada.Tags;
with GNAT.Expect;
with GNAT.OS_Lib;

with Adi.Build_Target;
with Adi.Core;                 use Adi.Core;
with Adi.CSS_Calc;
with Adi.CSS_Styles;           use Adi.CSS_Styles;
with Adi.Resolved_Styles;
use Adi.CSS_Styles.Store_Statistics;
with Adi.Font;
with Adi.JSON;
with Adi.Widget;               use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Button;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
use type Adi.Widget.Box.Box_Handle;
with Adi.Widget.Label;
with Adi.Widget.Introspection; use Adi.Widget.Introspection;
with Adi.Widget_Styles;        use Adi.Widget_Styles;
with Adi.MCP;
with Adi.MCP.Testing;
with Adi.OS;
with Adi.OS.Modes;
with Adi.Render;
with Adi.SDL;
with Adi.SDL.TTF;
with Adi.Texture_Cache;
with Adi.Window;

with Test_Support; use Test_Support;

procedure MCP_Test is

   function New_Box return Widget_Handle is
     (Adi.Widget.Box.To_Widget_Handle (Adi.Widget.Box.Create_Handle));

   function New_Label (Text : String := "") return Widget_Handle is
     (Adi.Widget.Label.To_Widget_Handle
        (Adi.Widget.Label.Create_Handle (Text)));

   ---------------------------------------------------------------------------
   --  Test: JSON parsing with json-ada (replaces hand-rolled parser tests)
   ---------------------------------------------------------------------------

   procedure Test_JSON_Parsing is
      use Adi.JSON;
   begin
      Section ("JSON Parsing Tests");

      --  Basic key extraction (no spaces after colon — old format)
      declare
         P    : Parsers.Parser := Parsers.Create
           ("{""command"":""widget_tree"",""req_id"":""abc123""}");
         Root : constant Types.JSON_Value := P.Parse;
      begin
         Assert (Root.Get ("command").Value = "widget_tree",
                 "parse compact: command field");
         Assert (Root.Get ("req_id").Value = "abc123",
                 "parse compact: req_id field");
      end;

      --  Spaces after colons (Python json.dumps format)
      declare
         P    : Parsers.Parser := Parsers.Create
           ("{""command"": ""perf_stats"", ""req_id"": ""def456""}");
         Root : constant Types.JSON_Value := P.Parse;
      begin
         Assert (Root.Get ("command").Value = "perf_stats",
                 "parse with spaces: command field");
         Assert (Root.Get ("req_id").Value = "def456",
                 "parse with spaces: req_id field");
      end;

      --  Optional field: Contains check
      declare
         P    : Parsers.Parser := Parsers.Create
           ("{""command"": ""widget_info"", ""req_id"": ""x"", ""path"": ""1.2""}");
         Root : constant Types.JSON_Value := P.Parse;
      begin
         Assert (Root.Contains ("path"),
                 "contains existing key");
         Assert (Root.Get ("path").Value = "1.2",
                 "optional path field value");
         Assert (not Root.Contains ("nonexistent"),
                 "does not contain missing key");
      end;

      --  Missing optional field
      declare
         P    : Parsers.Parser := Parsers.Create
           ("{""command"": ""widget_tree"", ""req_id"": ""y""}");
         Root : constant Types.JSON_Value := P.Parse;
      begin
         Assert (not Root.Contains ("path"),
                 "path absent when not provided");
      end;

      --  Escaped strings in values
      declare
         P    : Parsers.Parser := Parsers.Create
           ("{""msg"": ""say \""hi\""""}");
         Root : constant Types.JSON_Value := P.Parse;
      begin
         Assert (Root.Get ("msg").Value = "say ""hi""",
                 "parse escaped quotes in value");
      end;

      --  Newlines in values
      declare
         P    : Parsers.Parser := Parsers.Create
           ("{""text"": ""line1\nline2""}");
         Root : constant Types.JSON_Value := P.Parse;
      begin
         Assert (Root.Get ("text").Value = "line1" & ASCII.LF & "line2",
                 "parse escaped newline in value");
      end;

      --  Integer values
      declare
         P    : Parsers.Parser := Parsers.Create
           ("{""id"": 42, ""name"": ""test""}");
         Root : constant Types.JSON_Value := P.Parse;
      begin
         Assert (Integer (JSON_Integer'(Root.Get ("id").Value)) = 42,
                 "parse integer value");
      end;

      --  Boolean values
      declare
         P    : Parsers.Parser := Parsers.Create
           ("{""exact"": true, ""flag"": false}");
         Root : constant Types.JSON_Value := P.Parse;
      begin
         Assert (Boolean'(Root.Get ("exact").Value) = True,
                 "parse boolean true");
         Assert (Boolean'(Root.Get ("flag").Value) = False,
                 "parse boolean false");
      end;
   end Test_JSON_Parsing;

   ---------------------------------------------------------------------------
   --  Test: MCP Initialize / Finalize lifecycle
   ---------------------------------------------------------------------------

   procedure Test_Lifecycle is
   begin
      Section ("MCP Lifecycle Tests");

      Assert (not Adi.MCP.Is_Active, "not active before init");

      Assert (not Adi.MCP.Is_Active, "still not active without init");

      --  Finalize should be safe when not active
      Adi.MCP.Finalize;
      Assert (not Adi.MCP.Is_Active, "finalize when not active is no-op");
   end Test_Lifecycle;

   ---------------------------------------------------------------------------
   --  Test: Widget tree structure
   ---------------------------------------------------------------------------

   procedure Test_Widget_Tree_Structure is
   begin
      Section ("Widget Tree Structure Tests");

      declare
         Root   : constant Widget_Handle := New_Box;
         Child1 : constant Widget_Handle := New_Box;
         Child2 : constant Widget_Handle := New_Box;
      begin
         Add_Child (Root, Child1);
         Add_Child (Root, Child2);

         Assert (Child_Count (Root) = 2, "root has 2 children");

         declare
            C1 : constant Widget_Handle := Get_Child_Handle (Root, 1);
            C2 : constant Widget_Handle := Get_Child_Handle (Root, 2);
         begin
            Assert (Is_Valid (C1), "child 1 not null");
            Assert (Is_Valid (C2), "child 2 not null");
         end;

         --  External_Tag gives the type name
         declare
            Tag_Str : constant String :=
              Ada.Characters.Handling.To_Lower
                (Ada.Tags.External_Tag (Borrow (Root).Ptr.all'Tag));
         begin
            Assert (Ada.Strings.Fixed.Index (Tag_Str, "box") > 0,
                    "external tag contains 'box': " & Tag_Str);
         end;

         --  Nested children
         declare
            Nested : constant Widget_Handle := New_Box;
         begin
            Add_Child (Child1, Nested);
            Assert (Child_Count (Child1) = 1, "child1 has 1 nested child");

            declare
               Deep : constant Widget_Handle := Get_Child_Handle (Child1, 1);
            begin
               Assert (Is_Valid (Deep), "nested child not null");
            end;

            Remove_Child (Child1, Nested);
         end;

         Remove_Child (Root, Child2);
         Remove_Child (Root, Child1);
      end;
   end Test_Widget_Tree_Structure;

   ---------------------------------------------------------------------------
   --  Test: Widget states and flags
   ---------------------------------------------------------------------------

   procedure Test_Widget_States_Flags is
   begin
      Section ("Widget States & Flags Tests");

      declare
         W : constant Widget_Handle := New_Box;
      begin
         --  Default states
         declare
            States : constant Widget_States := Get_States (W);
         begin
            Assert (not States (State_Hovered), "not hovered by default");
            Assert (not States (State_Pressed), "not pressed by default");
            Assert (not States (State_Disabled), "not disabled by default");
         end;

         --  Set a state
         Set_Hovered (W, True);
         Assert (Has_State (W, State_Hovered), "hovered after set");

         Assert (Has_Flag (W, Visible), "visible by default");
         Assert (not Has_Flag (W, Focusable), "not focusable by default (Box)");

         Set_Hovered (W, False);
      end;
   end Test_Widget_States_Flags;

   ---------------------------------------------------------------------------
   --  Test: Unique Widget IDs
   ---------------------------------------------------------------------------

   procedure Test_Widget_Ids is
   begin
      Section ("Widget ID Tests");

      declare
         W1 : constant Widget_Handle := New_Box;
         W2 : constant Widget_Handle := New_Box;
         W3 : constant Widget_Handle := New_Label;
      begin
         --  IDs should be unique
         Assert (Get_Id (W1) /= Get_Id (W2),
                 "w1 and w2 have different IDs");
         Assert (Get_Id (W2) /= Get_Id (W3),
                 "w2 and w3 have different IDs");

         --  IDs should be monotonically increasing
         Assert (Get_Id (W1) < Get_Id (W2),
                 "w1 ID < w2 ID (monotonic)");
         Assert (Get_Id (W2) < Get_Id (W3),
                 "w2 ID < w3 ID (monotonic)");

         --  IDs should be positive
         Assert (Get_Id (W1) > 0, "widget ID > 0");
      end;
   end Test_Widget_Ids;

   ---------------------------------------------------------------------------
   --  Test: Introspection - Get_Text
   ---------------------------------------------------------------------------

   procedure Test_Introspection_Get_Text is
   begin
      Section ("Introspection Get_Text Tests");

      --  Label widget
      declare
         L : constant Widget_Handle := New_Label ("Hello World");
      begin
         Assert (Get_Text (L) = "Hello World",
                 "Get_Text for label");
      end;

      --  Box widget (no text by default)
      declare
         B : constant Widget_Handle := New_Box;
      begin
         Assert (Get_Text (B) = "",
                 "Get_Text for box (empty)");
      end;

      --  Box with floating label
      declare
         B : constant Widget_Handle := New_Box;
      begin
         Set_Label (B, "My Label");
         Assert (Get_Text (B) = "",
                 "Get_Text for box with floating label: the label is not"
                 & " text");
         Assert (To_String (Get_Info (B, "").Label) = "My Label",
                 "Get_Info reports the floating label as the label");
      end;
   end Test_Introspection_Get_Text;

   ---------------------------------------------------------------------------
   --  Test: Introspection - Find_By_Id / Find_By_Path
   ---------------------------------------------------------------------------

   procedure Test_Introspection_Find is
   begin
      Section ("Introspection Find Tests");

      declare
         Root   : constant Widget_Handle := New_Box;
         Child1 : constant Widget_Handle := New_Box;
         Child2 : constant Widget_Handle := New_Label;
         Nested : constant Widget_Handle := New_Box;
         Root_Acc   : constant Widget_Handle := Root;
         Child2_Acc : constant Widget_Handle := Child2;
         Nested_Acc : constant Widget_Handle := Nested;
      begin
         Add_Child (Root, Child1);
         Add_Child (Root, Child2);
         Add_Child (Child1, Nested);

         --  Find_By_Id
         declare
            Target_Id : constant Natural := Get_Id (Child2);
            Found     : constant Widget_Handle :=
              Find_By_Id (Root_Acc, Target_Id);
         begin
            Assert (Is_Valid (Found), "Find_By_Id: found widget");
            Assert (Found = Child2_Acc, "Find_By_Id: correct widget");
         end;

         --  Find_By_Id for nested
         declare
            Target_Id : constant Natural := Get_Id (Nested);
            Found     : constant Widget_Handle :=
              Find_By_Id (Root_Acc, Target_Id);
         begin
            Assert (Is_Valid (Found), "Find_By_Id: found nested widget");
            Assert (Found = Nested_Acc, "Find_By_Id: correct nested widget");
         end;

         --  Find_By_Id for non-existent
         declare
            Found : constant Widget_Handle :=
              Find_By_Id (Root_Acc, 999999);
         begin
            Assert (not Is_Valid (Found), "Find_By_Id: null for non-existent ID");
         end;

         --  Find_By_Path
         declare
            Found : constant Widget_Handle :=
              Find_By_Path (Root_Acc, "2");
         begin
            Assert (Is_Valid (Found), "Find_By_Path '2': found widget");
            Assert (Found = Child2_Acc, "Find_By_Path '2': correct widget");
         end;

         --  Find_By_Path nested
         declare
            Found : constant Widget_Handle :=
              Find_By_Path (Root_Acc, "1.1");
         begin
            Assert (Is_Valid (Found), "Find_By_Path '1.1': found widget");
            Assert (Found = Nested_Acc,
                    "Find_By_Path '1.1': correct nested widget");
         end;

         --  Find_Path (reverse lookup)
         declare
            Path : constant String := Find_Path (Root_Acc, Nested_Acc);
         begin
            Assert (Path = "1.1",
                    "Find_Path for nested: " & Path);
         end;

         --  Round-trip: Find_By_Id -> Find_Path
         declare
            Target_Id : constant Natural := Get_Id (Nested);
            Found     : constant Widget_Handle :=
              Find_By_Id (Root_Acc, Target_Id);
            Path      : constant String :=
              Find_Path (Root_Acc, Found);
            Found2    : constant Widget_Handle :=
              Find_By_Path (Root_Acc, Path);
         begin
            Assert (Found2 = Found,
                    "round-trip Find_By_Id -> Find_Path -> Find_By_Path");
         end;

         Remove_Child (Child1, Nested);
         Remove_Child (Root, Child2);
         Remove_Child (Root, Child1);
      end;
   end Test_Introspection_Find;

   ---------------------------------------------------------------------------
   --  Test: Introspection - Find_By_Text
   ---------------------------------------------------------------------------

   procedure Test_Introspection_Find_By_Text is
   begin
      Section ("Introspection Find_By_Text Tests");

      declare
         Root     : constant Widget_Handle := New_Box;
         Label1   : constant Widget_Handle := New_Label ("Save File");
         Label2   : constant Widget_Handle := New_Label ("Save As...");
         Label3   : constant Widget_Handle := New_Label ("Open File");
         Root_Acc : constant Widget_Handle := Root;
      begin
         Add_Child (Root, Label1);
         Add_Child (Root, Label2);
         Add_Child (Root, Label3);

         --  Substring match
         declare
            Matches : constant Match_Vectors.Vector :=
              Find_By_Text (Root_Acc, "Save");
         begin
            Assert (Integer (Matches.Length) = 2,
                    "Find_By_Text 'Save': 2 matches");
         end;

         --  Exact match
         declare
            Matches : constant Match_Vectors.Vector :=
              Find_By_Text (Root_Acc, "save file", Exact => True);
         begin
            Assert (Integer (Matches.Length) = 1,
                    "Find_By_Text exact 'save file': 1 match");
         end;

         --  Case insensitive
         declare
            Matches : constant Match_Vectors.Vector :=
              Find_By_Text (Root_Acc, "OPEN");
         begin
            Assert (Integer (Matches.Length) = 1,
                    "Find_By_Text 'OPEN': 1 match (case insensitive)");
         end;

         --  No match
         declare
            Matches : constant Match_Vectors.Vector :=
              Find_By_Text (Root_Acc, "Delete");
         begin
            Assert (Integer (Matches.Length) = 0,
                    "Find_By_Text 'Delete': 0 matches");
         end;

         Remove_Child (Root, Label3);
         Remove_Child (Root, Label2);
         Remove_Child (Root, Label1);
      end;
   end Test_Introspection_Find_By_Text;

   ---------------------------------------------------------------------------
   --  Test: Introspection - Find_By_Type
   ---------------------------------------------------------------------------

   procedure Test_Introspection_Find_By_Type is
   begin
      Section ("Introspection Find_By_Type Tests");

      declare
         Root     : constant Widget_Handle := New_Box;
         Child1   : constant Widget_Handle := New_Box;
         Label1   : constant Widget_Handle := New_Label;
         Root_Acc : constant Widget_Handle := Root;
      begin
         Add_Child (Root, Child1);
         Add_Child (Root, Label1);

         --  Find boxes
         declare
            Matches : constant Match_Vectors.Vector :=
              Find_By_Type (Root_Acc, "box");
         begin
            --  Root + Child1 = 2 boxes
            Assert (Integer (Matches.Length) = 2,
                    "Find_By_Type 'box': 2 matches");
         end;

         --  Find labels
         declare
            Matches : constant Match_Vectors.Vector :=
              Find_By_Type (Root_Acc, "label");
         begin
            Assert (Integer (Matches.Length) = 1,
                    "Find_By_Type 'label': 1 match");
         end;

         Remove_Child (Root, Label1);
         Remove_Child (Root, Child1);
      end;
   end Test_Introspection_Find_By_Type;

   ---------------------------------------------------------------------------
   --  Test: Introspection - Get_Info
   ---------------------------------------------------------------------------

   procedure Test_Introspection_Get_Info is
   begin
      Section ("Introspection Get_Info Tests");

      declare
         L : constant Widget_Handle := New_Label ("Test Label");
      begin
         declare
            Info : constant Widget_Info :=
              Get_Info (L, "1");
         begin
            Assert (Info.Id = Get_Id (L),
                    "Get_Info: correct ID");
            Assert (To_String (Info.Text) = "Test Label",
                    "Get_Info: correct text");
            Assert (To_String (Info.Path) = "1",
                    "Get_Info: correct path");
            Assert (Ada.Strings.Fixed.Index
                      (To_String (Info.Tag_Name), "label") > 0,
                    "Get_Info: tag contains 'label'");
            Assert (Info.Flags (Visible),
                    "Get_Info: visible flag");
            Assert (To_String (Info.Label) = "",
                    "Get_Info: no label when none is set");
         end;
      end;

      declare
         B : constant Widget_Handle :=
           Adi.Widget.Button.To_Widget_Handle
             (Adi.Widget.Button.Create_Handle ("Caption"));
         Root : constant Widget_Handle := New_Box;
      begin
         Set_Label (B, "Field name");
         Add_Child (Root, B);
         declare
            Info : constant Widget_Info := Get_Info (B, "1");
            Text_Matches : constant Match_Vectors.Vector :=
              Find_By_Text (Root, "Caption");
            Type_Matches : constant Match_Vectors.Vector :=
              Find_By_Type (Root, "button");
         begin
            Assert (To_String (Info.Text) = "Caption",
                    "Get_Info: a button's text is its caption");
            Assert (To_String (Info.Label) = "Field name",
                    "Get_Info: the overlay label is reported apart");
            Assert (Integer (Text_Matches.Length) = 1
                      and then To_String (Text_Matches (1).Label)
                                 = "Field name",
                    "Find_By_Text: a match carries the label");
            Assert (Integer (Type_Matches.Length) = 1
                      and then To_String (Type_Matches (1).Label)
                                 = "Field name",
                    "Find_By_Type: a match carries the label");
         end;
      end;
   end Test_Introspection_Get_Info;

   --  The perf_stats texture_cache section. Asserted here rather than
   --  against a running application, so a renamed or dropped field fails
   --  the gate instead of surfacing the next time someone looks.
   procedure Test_Texture_Cache_Schema is
      use Adi.Texture_Cache;
      use Ada.Strings.Fixed;

      Stats : Adi.Render.Texture_Stats;
      W     : Adi.JSON.JSON_Writer := Adi.JSON.Create;
   begin
      Section ("perf_stats texture cache schema");

      Stats.Budget     := 64 * 1024 * 1024;
      Stats.Bytes_Used := 3_000;
      Stats.Peak_Bytes := 4_000;
      Stats.Idle_Bytes := 1_000;
      Stats.Count      := 2;
      Stats.Frames     := 17;

      --  Distinct per kind, so a serializer emitting one kind four times
      --  would not agree with what it was given.
      Stats.By_Kind (Shadow_Texture).Bytes    := 111;
      Stats.By_Kind (Raster_Texture).Bytes    := 222;
      Stats.By_Kind (SVG_Texture).Bytes       := 333;
      Stats.By_Kind (View_Texture).Bytes      := 444;
      Stats.By_Kind (Shadow_Texture).Pressure := 7;
      Stats.By_Kind (Shadow_Texture).Headroom := 9;

      W.Start_Object;
      W.Key ("texture_cache");
      Adi.MCP.Testing.Write_Texture_Cache (W, Stats);
      W.End_Object;

      declare
         Doc : constant String := W.To_String;

         function Occurrences (Field : String) return Natural is
            Needle : constant String := """" & Field & """";
            Found  : Natural := 0;
            From   : Natural := Doc'First;
            At_Pos : Natural;
         begin
            loop
               exit when From > Doc'Last;
               At_Pos := Index (Doc (From .. Doc'Last), Needle);
               exit when At_Pos = 0;
               Found := Found + 1;
               From := At_Pos + Needle'Length;
            end loop;
            return Found;
         end Occurrences;

         procedure Expect (Field : String) is
         begin
            Assert (Occurrences (Field) > 0,
                    "perf_stats texture_cache should carry " & Field);
         end Expect;

         --  Per-kind fields appear once for each of the four producers.
         --  Counting matters for names the outer object also uses: a
         --  missing per-kind figure would otherwise be masked by the
         --  total that shares its name.
         procedure Expect_Per_Kind (Field : String) is
         begin
            Assert (Occurrences (Field) >= 4,
                    "every producer should report " & Field);
         end Expect_Per_Kind;
      begin
         Expect ("texture_cache");
         Expect ("budget");
         Expect_Per_Kind ("bytes");
         Expect_Per_Kind ("peak_bytes");
         Expect_Per_Kind ("idle_bytes");
         Expect_Per_Kind ("count");
         Expect ("frames");
         Expect ("shadow");
         Expect ("raster");
         Expect ("svg");
         Expect ("view");
         Expect_Per_Kind ("active_bytes");
         Expect_Per_Kind ("active_count");
         Expect_Per_Kind ("idle_count");
         Expect_Per_Kind ("retired_bytes");
         Expect_Per_Kind ("retired_count");
         Expect_Per_Kind ("peak_count");
         Expect_Per_Kind ("hits");
         Expect_Per_Kind ("misses");
         Expect_Per_Kind ("stores");
         Expect_Per_Kind ("pressure_evictions");
         Expect_Per_Kind ("headroom_evictions");
         Expect_Per_Kind ("crowded_evictions");
         Expect_Per_Kind ("replaced");
         Expect_Per_Kind ("cleared");
         Expect_Per_Kind ("discarded");
         Expect_Per_Kind ("released");
         Expect_Per_Kind ("refused");
         Expect_Per_Kind ("build_us");

         Assert (Index (Doc, "111") > 0
                   and then Index (Doc, "222") > 0
                   and then Index (Doc, "333") > 0
                   and then Index (Doc, "444") > 0,
                 "and each kind's own figures, not one kind four times");
         Assert (Index (Doc, "7") > 0 and then Index (Doc, "9") > 0,
                 "with pressure and headroom both reported");
      end;
   end Test_Texture_Cache_Schema;

   ---------------------------------------------------------------------------
   --  Test: the rest of the perf_stats payload, from figures supplied
   --  rather than from a running window.
   ---------------------------------------------------------------------------

   procedure Test_Frame_Stats_Schema is
      use Adi.JSON;

      --  Distinct in every field, so a serializer reading one field for
      --  another would not agree with what it was given; and the three
      --  style layers add up, as the wire format says they do.
      Stats : constant Adi.Window.Frame_Stats :=
        (Frame_No             => 11,
         Render_Us            => 12,
         Update_Us            => 13,
         Layout_Us            => 14,
         Draw_Us              => 15,
         Present_Us           => 16,
         Last_DT              => 0.02,
         Layout_Count         => 17,
         Style_Resolves       => 100,
         Style_Hits           => 70,
         Style_Memo_Hits      => 20,
         Style_Computes       => 10,
         Layout_Calls         => 31,
         Layout_Skips         => 32,
         Pref_Calls           => 33,
         Pref_Hits            => 34,
         Tick_Visits          => 37,
         Selector_Memo_Hits   => 35,
         Selector_Memo_Misses => 36);

      W : Adi.JSON.JSON_Writer := Adi.JSON.Create;
   begin
      Section ("perf_stats frame stats schema");

      W.Start_Object;
      Adi.MCP.Testing.Write_Frame_Stats (W, Stats);
      W.End_Object;

      declare
         P    : Parsers.Parser := Parsers.Create (W.To_String);
         Root : constant Types.JSON_Value := P.Parse;

         function Field (Key : String) return Integer is
           (Integer (JSON_Integer'(Root.Get (Key).Value)));

         procedure Expect (Key : String; Value : Integer) is
         begin
            Assert (Field (Key) = Value,
                    "perf_stats should carry " & Key & " as given");
         end Expect;
      begin
         Expect ("frame_no", 11);
         Expect ("render_us", 12);
         Expect ("update_us", 13);
         Expect ("layout_us", 14);
         Expect ("draw_us", 15);
         Expect ("present_us", 16);
         Expect ("layout_count", 17);
         Expect ("style_resolves", 100);
         Expect ("style_hits", 70);
         Expect ("style_memo_hits", 20);
         Expect ("style_computes", 10);
         Expect ("layout_calls", 31);
         Expect ("layout_skips", 32);
         Expect ("pref_calls", 33);
         Expect ("pref_hits", 34);
         Expect ("tick_visits", 37);
         Expect ("selector_memo_hits", 35);
         Expect ("selector_memo_misses", 36);

         Assert (Field ("style_hits") + Field ("style_memo_hits")
                   + Field ("style_computes") = Field ("style_resolves"),
                 "the three style layers partition the resolve calls");

         Assert (abs (Long_Float'(Root.Get ("last_dt_ms").Value) - 20.0)
                   < 0.001,
                 "last_dt_ms reports the frame time in milliseconds");
         Assert (abs (Long_Float'(Root.Get ("fps").Value) - 50.0) < 0.001,
                 "fps derives from the frame time");
      end;
   end Test_Frame_Stats_Schema;

   ---------------------------------------------------------------------------
   --  Test: the style_stores section. It reads the stores rather than
   --  figures a caller supplies, so what can be asserted here is the
   --  schema and that every count and byte figure is answered -- which
   --  is what a reader looking for the store something is feeding needs.
   ---------------------------------------------------------------------------

   procedure Test_Style_Stores_Schema is
      use Adi.JSON;

      --  Something in every store the section reports, so no figure it
      --  answers is a zero that would read alike whatever it named.
      Marker : constant Widget_Style :=
        From ((Background_Color => Set_Bg (RGB (7, 8, 9)),
               Background_Image =>
                 Set_Bg_Image (Background_Image_URL ("mcp-store-probe.png")),
               others           => <>)).Build;
      Probe : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;

      W : Adi.JSON.JSON_Writer := Adi.JSON.Create;
   begin
      Section ("perf_stats style stores schema");

      Adi.Widget.Set_Part_Style (+Probe, Main_Part, Marker);
      Adi.Widget.Set_Geometry
        (+Probe, (X => 0.0, Y => 0.0, Width => 40.0, Height => 20.0));
      Adi.Widget.Update (Adi.Widget.Widget_Handle'(+Probe));

      W.Start_Object;
      Adi.MCP.Testing.Write_Style_Stores (W);
      W.End_Object;

      declare
         P    : Parsers.Parser := Parsers.Create (W.To_String);
         Root : constant Types.JSON_Value := P.Parse;
         Stores : constant Types.JSON_Value := Root.Get ("style_stores");

         procedure Expect (Name : String) is
            Store : constant Types.JSON_Value := Stores.Get (Name);
         begin
            Assert (Integer (JSON_Integer'(Store.Get ("count").Value)) > 0,
                    "style_stores." & Name & " reports what it holds");
            Assert (Integer (JSON_Integer'(Store.Get ("bytes").Value)) > 0,
                    "and what that occupies");
         end Expect;
      begin
         Expect ("rule_sets");
         Expect ("styles");
         Expect ("resolved");
         Expect ("text");
         Expect ("widget_properties");
         --  The paint store starts with none, black and the two context
         --  keywords.
         Expect ("paints");

         --  Nothing in this process has built a gradient, so this one
         --  is reported empty rather than left out -- and an empty
         --  store must answer zero on both figures, not one of them.
         declare
            Count : constant Integer := Integer (JSON_Integer'
              (Stores.Get ("gradients").Get ("count").Value));
            Bytes : constant Integer := Integer (JSON_Integer'
              (Stores.Get ("gradients").Get ("bytes").Value));
         begin
            Assert ((Count = 0) = (Bytes = 0),
                    "style_stores.gradients agrees with itself when empty");
         end;

         declare
            Count : constant Integer := Integer (JSON_Integer'
              (Stores.Get ("dash_arrays").Get ("count").Value));
            Bytes : constant Integer := Integer (JSON_Integer'
              (Stores.Get ("dash_arrays").Get ("bytes").Value));
         begin
            Assert ((Count = 0) = (Bytes = 0),
                    "style_stores.dash_arrays agrees with itself");
         end;

         --  What the documents' regions hold: no view holds a document
         --  here.
         declare
            Count : constant Integer := Integer (JSON_Integer'
              (Stores.Get ("resolved_documents").Get ("count").Value));
            Bytes : constant Integer := Integer (JSON_Integer'
              (Stores.Get ("resolved_documents").Get ("bytes").Value));
         begin
            Assert ((Count = 0) = (Bytes = 0),
                    "style_stores.resolved_documents agrees with itself");
         end;

         Assert (Integer (JSON_Integer'
                   (Stores.Get ("resolved_cap").Value)) > 0,
                 "with the cap the resolved store clears at");
         Assert (Integer (JSON_Integer'
                   (Stores.Get ("resolved_generation").Value)) >= 0,
                 "and the generation a clear raises");
      end;
   end Test_Style_Stores_Schema;

   ---------------------------------------------------------------------------
   --  Test: the value stores one at a time. A value new to its store
   --  moves that store's count and no other one, and an equal value
   --  moves nothing, so each name answers for its own store.
   ---------------------------------------------------------------------------

   procedure Test_Value_Stores_By_Name is
      use Adi.JSON;

      type Store_Figures is record
         Count, Bytes, Held : Integer := 0;
      end record;

      type Figure_Array is array (Value_Store_Name) of Store_Figures;

      --  What one response reports; a parsed value lives no longer
      --  than its parser, so the figures are copied out.
      type Snapshot is record
         Values      : Figure_Array;
         Calc_Count  : Integer := 0;
         Paint_Bytes : Integer := 0;
         Paint_Held  : Integer := 0;
      end record;

      function Take return Snapshot is
         W      : Adi.JSON.JSON_Writer := Adi.JSON.Create;
         Result : Snapshot;
      begin
         W.Start_Object;
         Adi.MCP.Testing.Write_Style_Stores (W);
         W.End_Object;
         declare
            P      : Parsers.Parser := Parsers.Create (W.To_String);
            Root   : constant Types.JSON_Value := P.Parse;
            Stores : constant Types.JSON_Value := Root.Get ("style_stores");

            function Field (V : Types.JSON_Value; Name : String) return Integer is
              (Integer (JSON_Integer'(V.Get (Name).Value)));
         begin
            for S in Value_Store_Name loop
               if S /= Paint_Store then
                  declare
                     V : constant Types.JSON_Value := Stores.Get ("values").Get (Store_Key (S));
                  begin
                     Result.Values (S) := (Count => Field (V, "count"),
                                           Bytes => Field (V, "bytes"),
                                           Held  => Field (V, "held_bytes"));
                  end;
               end if;
            end loop;
            Result.Calc_Count  := Field (Stores.Get ("calc"), "count");
            Result.Paint_Bytes := Field (Stores.Get ("paints"), "bytes");
            Result.Paint_Held  := Field (Stores.Get ("paints"), "held_bytes");
         end;
         return Result;
      end Take;

      Fresh_Color  : constant Color_Value := RGBA (11, 22, 33, 0.371);
      Fresh_Length : constant Length_Value := Px (12.375);

      procedure Intern_Fresh is
         R : Value_Ref;
         L : Length_Value;
         pragma Unreferenced (R, L);
      begin
         R := Intern (Fresh_Color);
         R := Intern (Fresh_Length);
         L := Adi.CSS_Calc.Calc
           (Adi.CSS_Calc."-" (Adi.CSS_Calc."+" (Pct (100.0)),
                              Adi.CSS_Calc."+" (Px (17.125))));
      end Intern_Fresh;

      Before : constant Snapshot := Take;
   begin
      Section ("perf_stats value stores by name");

      Intern_Fresh;
      declare
         After : constant Snapshot := Take;
         Sum   : Natural := 0;
      begin
         for S in Value_Store_Name loop
            if S /= Paint_Store then
               declare
                  F     : Store_Figures renames After.Values (S);
                  Moved : constant Integer := F.Count - Before.Values (S).Count;
               begin
                  Assert (Moved = (if S in Color_Store | Length_Store then 1 else 0),
                          "values." & Store_Key (S) & " moves with its own store only:" & Moved'Image);
                  Assert (F.Count = Entries (S) and then F.Bytes = Entry_Bytes (S),
                          "values." & Store_Key (S) & " reports its store's figures");
                  Assert ((F.Count = 0) = (F.Bytes = 0) and then F.Held >= F.Bytes,
                          "values." & Store_Key (S) & " holds at least its entries");
                  Sum := Sum + F.Count;
               end;
            end if;
         end loop;
         Assert (Sum = Interned_Values,
                 "the per-store counts add up to Interned_Values:" & Sum'Image
                 & Interned_Values'Image);
         Assert (After.Calc_Count > Before.Calc_Count
                 and then After.Calc_Count = Adi.CSS_Calc.Node_Count,
                 "calc reports the expression table's nodes");
         Assert (After.Paint_Held >= After.Paint_Bytes and then After.Paint_Bytes > 0,
                 "paints holds at least its entries");

         Intern_Fresh;
         declare
            Again : constant Snapshot := Take;
         begin
            for S in Value_Store_Name loop
               if S /= Paint_Store then
                  Assert (Again.Values (S).Count = After.Values (S).Count,
                          "an equal value moves values." & Store_Key (S) & " no further");
               end if;
            end loop;
            Assert (Again.Calc_Count = After.Calc_Count,
                    "nor an equal expression calc");
         end;
      end;
   end Test_Value_Stores_By_Name;

   --  Adi.Font.Byte_Count reaches 2**40 and the budget behind it is the
   --  application's to set, so the figures leaving here are asserted at
   --  a width no Natural holds. Getting that wrong raises inside the
   --  writer, where Frame_Handler's catch-all swallows it and the
   --  caller waits for a reply that is never written.
   procedure Test_Font_Budget_Beyond_A_Natural is
      use Adi.JSON;

      --  Three gigabytes: inside Byte_Count, past Natural'Last.
      Huge : constant Adi.Font.Byte_Count := 3_000_000_000;
      Kept : constant Adi.Font.Byte_Count := Adi.Font.Face_Budget;
      W    : Adi.JSON.JSON_Writer := Adi.JSON.Create;
   begin
      Section ("perf_stats carries a budget wider than a Natural");

      Adi.Font.Set_Face_Budget (Huge);
      W.Start_Object;
      Adi.MCP.Testing.Write_Style_Stores (W);
      W.End_Object;
      Adi.Font.Set_Face_Budget (Kept);

      declare
         P    : Parsers.Parser := Parsers.Create (W.To_String);
         Root : constant Types.JSON_Value := P.Parse;
         Stores : constant Types.JSON_Value := Root.Get ("style_stores");
      begin
         Assert (Long_Long_Integer (JSON_Integer'
                   (Stores.Get ("font_budget").Value))
                   = Long_Long_Integer (Huge),
                 "the budget reaches the response at the width it is set");
      end;
   exception
      when others =>
         Adi.Font.Set_Face_Budget (Kept);
         raise;
   end Test_Font_Budget_Beyond_A_Natural;

   ---------------------------------------------------------------------------
   --  Test: command files, answered without a window
   ---------------------------------------------------------------------------

   Cmd_Dir : constant String := Adi.OS.Temp_Path ("adi_mcp_test_commands");

   procedure Write_Bytes (Path : String; Content : String) is
      package SIO renames Ada.Streams.Stream_IO;
      F : SIO.File_Type;
   begin
      SIO.Create (F, SIO.Out_File, Path);
      String'Write (SIO.Stream (F), Content);
      SIO.Close (F);
   end Write_Bytes;

   function Read_Bytes (Path : String) return String is
      package SIO renames Ada.Streams.Stream_IO;
      F : SIO.File_Type;
   begin
      SIO.Open (F, SIO.In_File, Path);
      return Result : String (1 .. Natural (SIO.Size (F))) do
         String'Read (SIO.Stream (F), Result);
         SIO.Close (F);
      end return;
   end Read_Bytes;

   --  Write cmd_<Req_Id>.json holding Content, let the MCP code handle
   --  it, and return the response file, or "" when there is none.
   --  Raised is set if the handling raised.
   function Answer
     (Req_Id  : String;
      Content : String;
      Raised  : out Boolean) return String
   is
      use Ada.Directories;
      Cmd_Name  : constant String := "cmd_" & Req_Id & ".json";
      Resp_Path : constant String := Cmd_Dir & "/resp_" & Req_Id & ".json";
   begin
      if not Exists (Cmd_Dir) then
         Create_Path (Cmd_Dir);
      end if;
      Write_Bytes (Cmd_Dir & "/" & Cmd_Name, Content);

      Raised := False;
      begin
         Adi.MCP.Testing.Process_Command_File (Cmd_Dir, Cmd_Name);
      exception
         when others =>
            Raised := True;
      end;

      if Exists (Cmd_Dir & "/" & Cmd_Name) then
         Delete_File (Cmd_Dir & "/" & Cmd_Name);
      end if;
      if not Exists (Resp_Path) then
         return "";
      end if;
      return Response : constant String := Read_Bytes (Resp_Path) do
         Delete_File (Resp_Path);
      end return;
   end Answer;

   --  The "error" field of Response, or "" if it has none
   function Error_Of (Response : String) return String is
      use Adi.JSON;
   begin
      declare
         P    : Parsers.Parser := Parsers.Create (Response);
         Root : constant Types.JSON_Value := P.Parse;
      begin
         return (if Root.Contains ("error") then Root.Get ("error").Value
                 else "");
      end;
   exception
      when others =>
         return "";
   end Error_Of;

   procedure Test_Unreadable_Command is
      Raised   : Boolean;
      Response : constant String :=
        Answer ("bad1", "{""command"": ""widget_tree"", ""req_id"": ""bad1"",}",
                Raised);
   begin
      Section ("Command file that does not parse");

      Assert (not Raised, "an unreadable command does not raise");
      Assert (Response'Length > 0,
              "an unreadable command gets a response");
      Assert (Ada.Strings.Fixed.Index
                (Error_Of (Response), "invalid command JSON") = 1,
              "the response says the command JSON is invalid");
   end Test_Unreadable_Command;

   procedure Test_Long_Command is
      Pad      : constant String (1 .. 5000) := [others => 'x'];
      Raised   : Boolean;
      --  No command field: answered without a window, after a full read
      Response : constant String :=
        Answer ("long1", "{""req_id"": ""long1"", ""pad"": """ & Pad & """}",
                Raised);
   begin
      Section ("Command line longer than 4096 bytes");

      Assert (not Raised, "a long command does not raise");
      Assert (Error_Of (Response) = "missing command field",
              "a long command is read whole and parses");
   end Test_Long_Command;

   procedure Test_Envelope_Fields is
      Raised : Boolean;
   begin
      Section ("Command fields that are not strings");

      Assert (Error_Of (Answer ("num1",
                "{""command"": 5, ""req_id"": ""num1""}", Raised))
              = "missing command field",
              "a numeric command counts as missing");
      Assert (not Raised, "a numeric command does not raise");

      Assert (Error_Of (Answer ("num2", "{""req_id"": 7}", Raised))
              = "missing command field",
              "a numeric req_id falls back to the file name");
      Assert (not Raised, "a numeric req_id does not raise");

      Assert (Error_Of (Answer ("arr1", "[1, 2]", Raised))
              = "missing command field",
              "an array command counts as missing a command");
      Assert (not Raised, "an array command does not raise");

      if Ada.Directories.Exists (Cmd_Dir) then
         Ada.Directories.Delete_Tree (Cmd_Dir);
      end if;
   end Test_Envelope_Fields;

   ---------------------------------------------------------------------------
   --  Test: touch and resize commands, answered through a window
   ---------------------------------------------------------------------------

   Window_Clicks : Natural := 0;

   procedure Count_Click (W : Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Window_Clicks := Window_Clicks + 1;
   end Count_Click;

   --  Field Key of Response as an integer, or -1 if it has none
   function Int_Of (Response : String; Key : String) return Integer is
      use Adi.JSON;
   begin
      declare
         P    : Parsers.Parser := Parsers.Create (Response);
         Root : constant Types.JSON_Value := P.Parse;
      begin
         if not Root.Contains (Key) then
            return -1;
         end if;
         return Integer (JSON_Integer'(Root.Get (Key).Value));
      end;
   exception
      when others =>
         return -1;
   end Int_Of;

   --  Field Key of the "widget" object in Response, or "" if absent
   function Widget_Field (Response : String; Key : String) return String is
      use Adi.JSON;
   begin
      declare
         P    : Parsers.Parser := Parsers.Create (Response);
         Root : constant Types.JSON_Value := P.Parse;
      begin
         if not Root.Contains ("widget")
           or else not Root.Get ("widget").Contains (Key)
         then
            return "";
         end if;
         return Root.Get ("widget").Get (Key).Value;
      end;
   exception
      when others =>
         return "";
   end Widget_Field;

   function Count_Of (Response : String; Needle : String) return Natural
   is (Ada.Strings.Fixed.Count (Response, Needle));

   procedure Test_Window_Commands is
      use type Adi.Widget.Button.Button_Handle;
      Probe_File : Ada.Text_IO.File_Type;
      use type Adi.SDL.SDL_InitFlags;
      Raised : Boolean;
      Ready  : Boolean;
      W      : Adi.Window.Window_Handle;
      Root   : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Root_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Adi.CSS_Styles.Column),
         Overflow_Y     => Set (Overflow_Auto),
         others         => <>);
      Item_Rules : constant Style_Rules :=
        (Height     => Set (Size (Px (80.0))),
         Min_Height => Set (Size (Px (80.0))),
         others     => <>);

      function Ask (Req_Id, Fields : String) return String is
        (Answer (Req_Id, "{""req_id"": """ & Req_Id & """, " & Fields & "}",
                 Raised));
   begin
      Section ("Touch and resize commands through a window");

      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Ready := Boolean (Adi.SDL.SDL_Init
                          (Adi.SDL.SDL_INIT_VIDEO or Adi.SDL.SDL_INIT_EVENTS))
        and then Boolean (Adi.SDL.TTF.TTF_Init);
      Assert (Ready, "SDL and SDL_ttf initialise");
      if not Ready then
         return;
      end if;

      Set_Part_Style (+Root, Main_Part, From (Root_Rules).Build);
      for I in 1 .. 10 loop
         declare
            B : constant Adi.Widget.Button.Button_Handle :=
              Adi.Widget.Button.Create_Handle ("Item" & I'Image);
         begin
            Set_Part_Style (+B, Main_Part, From (Item_Rules).Build);
            Adi.Widget.Button.Connect_Clicked
              (B, Count_Click'Unrestricted_Access);
            Add_Child (+Root, +B);
         end;
      end loop;
      W := Adi.Window.Create_Window_Handle ("MCP Touch", (300.0, 200.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (W, False);
      Adi.Window.Set_Root (W, +Root);
      Adi.Window.Render (W);
      if Adi.Build_Target."=" (Adi.Build_Target.Platform, Adi.Build_Target.Linux) then
         declare
            --  Symbolic links kept: those below are made and removed.
            function Path (Name : String) return String is
              (GNAT.OS_Lib.Normalize_Pathname (Adi.OS.Temp_Path (Name), Resolve_Links => False));
            Pid : constant String :=
              Ada.Strings.Fixed.Trim
                (Integer'Image (GNAT.OS_Lib.Pid_To_Integer (GNAT.OS_Lib.Current_Process_Id)),
                 Ada.Strings.Left);
            Parent : constant String := Path ("adi_mcp_test_window");
            Linked : constant String := Path ("adi_mcp_test_linked");
            Target : constant String := Path ("adi_mcp_test_target");
            Alias  : constant String := Path ("adi_mcp_test_alias");

            function Run (Program : String; Args : GNAT.OS_Lib.Argument_List) return String is
               Status : aliased Integer;
            begin
               return Ada.Strings.Fixed.Trim
                 (GNAT.Expect.Get_Command_Output (Program, Args, "", Status'Access),
                  Ada.Strings.Both);
            end Run;

            function Mode_Of (Path : String) return String is
              (Run ("stat", [new String'("-c"), new String'("%a"), new String'(Path)]));

            procedure Link (To, At_Path : String) is
               Ignore : constant String :=
                 Run ("ln", [new String'("-s"), new String'(To), new String'(At_Path)]);
            begin
               null;
            end Link;

            procedure Remove (Path : String) is
               Ignore : constant String :=
                 Run ("rm", [new String'("-rf"), new String'(Path)]);
            begin
               null;
            end Remove;
         begin
            Remove (Parent);
            Remove (Linked);
            Remove (Target);
            Remove (Alias);
            Ada.Directories.Create_Directory (Target);
            Ada.Text_IO.Create (Probe_File, Ada.Text_IO.Out_File, Target & "/keep");
            Ada.Text_IO.Close (Probe_File);

            Assert (Ada.Strings.Fixed.Tail (Adi.MCP.Default_Base_Dir, 8 + Run ("id", [new String'("-u")])'Length)
                      = "adi_mcp-" & Run ("id", [new String'("-u")]),
                    "the IPC directory is this user's: " & Adi.MCP.Default_Base_Dir);

            --  A parent that is a symbolic link is refused. One of
            --  another user's needs another user, and is not tried.
            Put_Line ("  (a parent of another user's is not tried: it needs another user)");
            Link (Target, Alias);
            Assert (Adi.OS.Modes."=" (Adi.OS.Modes.Lookup (Alias).Kind, Adi.OS.Modes.Symbolic_Link)
                    and then Adi.OS.Modes."=" (Adi.OS.Modes.Lookup (Target).Kind, Adi.OS.Modes.Directory)
                    and then Adi.OS.Modes.Lookup (Target).Mine,
                    "a link, a directory and its owner are told apart");
            Adi.MCP.Initialize (W, Alias);
            Assert (not Adi.MCP.Is_Active, "a parent that is a symbolic link is refused");

            --  Inside a parent of ours, a <PID> that is a symbolic link is
            --  not followed.
            declare
               Before : constant String := Mode_Of (Target);
            begin
               Ada.Directories.Create_Directory (Linked);
               declare
                  Ignore : constant String :=
                    Run ("chmod", [new String'("700"), new String'(Linked)]);
               begin
                  null;
               end;
               Link (Target, Linked & "/" & Pid);
               Adi.MCP.Initialize (W, Linked);
               Assert (not Adi.MCP.Is_Active, "a <PID> that is a symbolic link is refused");
               Assert (Ada.Directories.Exists (Target & "/keep") and then Mode_Of (Target) = Before,
                       "and what it leads to is left alone: " & Before & " -> " & Mode_Of (Target));
            end;

            --  A base directory named by the caller, existing and open
            --  to others, is refused and left as it is.
            Ada.Directories.Create_Directory (Parent);
            declare
               Ignore : constant String :=
                 Run ("chmod", [new String'("777"), new String'(Parent)]);
            begin
               Adi.MCP.Initialize (W, Parent);
               Assert (not Adi.MCP.Is_Active and then Mode_Of (Parent) = "777",
                       "an open base directory named by the caller is refused, unchanged: "
                       & Mode_Of (Parent));
            end;
            Remove (Parent);

            --  Made fresh: the parent at 700; a <PID> left behind in it
            --  is reused.
            Adi.MCP.Initialize (W, Parent);
            Assert (Adi.MCP.Is_Active and then Mode_Of (Parent) = "700"
                    and then Ada.Directories.Exists (Parent & "/" & Pid),
                    "a new parent is 700: " & Mode_Of (Parent));
            Adi.MCP.Finalize;
            Ada.Directories.Create_Directory (Parent & "/" & Pid);
            Adi.MCP.Initialize (W, Parent);
            Assert (Adi.MCP.Is_Active, "a <PID> of ours left behind is reused");
            Adi.MCP.Finalize;

            --  The default directory, under a temp directory of the
            --  test's own, is closed to 700 when found open.
            declare
               Had_Tmp : constant Boolean := Ada.Environment_Variables.Exists ("TMPDIR");
               Old_Tmp : constant String :=
                 (if Had_Tmp then Ada.Environment_Variables.Value ("TMPDIR") else "");
               Tmp     : constant String := Path ("adi_mcp_test_tmp");
            begin
               Remove (Tmp);
               Ada.Directories.Create_Directory (Tmp);
               Ada.Environment_Variables.Set ("TMPDIR", Tmp);
               declare
                  Default : constant String := Adi.MCP.Default_Base_Dir;
                  Ignore  : constant String :=
                    Run ("mkdir", [new String'("-m"), new String'("777"), new String'(Default)]);
               begin
                  Assert (Mode_Of (Default) = "777", "the default directory starts open");
                  Adi.MCP.Initialize (W);
                  Assert (Adi.MCP.Is_Active and then Mode_Of (Default) = "700",
                          "the default directory, found open, is closed to 700: " & Mode_Of (Default));
               end;
               if Had_Tmp then
                  Ada.Environment_Variables.Set ("TMPDIR", Old_Tmp);
               else
                  Ada.Environment_Variables.Clear ("TMPDIR");
               end if;
            end;

            Remove (Linked & "/" & Pid);
            Remove (Linked);
            Remove (Alias);
            Remove (Target);
         end;
      else
         Adi.MCP.Initialize (W, Adi.OS.Temp_Path ("adi_mcp_test_window"));
      end if;

      Window_Clicks := 0;
      Assert (Error_Of (Ask ("tap1", """command"": ""tap"", ""x"": 150, ""y"": 40"))
              = "" and then Window_Clicks = 1,
              "tap at a point clicks what is there");
      Assert (Error_Of (Ask ("tap2", """command"": ""tap"", ""path"": ""2"""))
              = "" and then Window_Clicks = 2,
              "tap at a widget clicks it");
      Assert (Error_Of (Ask ("tap3", """command"": ""tap"", ""x"": 150"))
              = "tap needs both x and y, or neither",
              "tap with half a point is refused");

      Window_Clicks := 0;
      Assert (Error_Of (Ask ("tch1", """command"": ""touch"", ""action"": ""down"", ""x"": 150, ""y"": 40"))
              = "", "touch down");
      Assert (Error_Of (Ask ("tch2", """command"": ""touch"", ""action"": ""down"", ""x"": 150, ""y"": 120"))
              = "", "touch down again, its lift lost");
      Assert (Error_Of (Ask ("tch3", """command"": ""touch"", ""action"": ""up"", ""x"": 150, ""y"": 120"))
              = "" and then Window_Clicks = 1,
              "the second down and its lift make a tap");
      Assert (Error_Of (Ask ("tch4", """command"": ""touch"", ""action"": ""poke"""))
              = "touch action must be down, move, up or cancel",
              "an unknown touch action is refused");

      Window_Clicks := 0;
      Assert (Error_Of (Ask ("sw1", """command"": ""swipe"", ""x"": 150, ""y"": 180, ""dy"": -120, ""duration_ms"": 2000"))
              = "", "a slow swipe");
      Assert (Get_Scroll_Offset_Y (+Root) > 100.0
                and then Get_Scroll_Offset_Y (+Root) <= 120.0,
              "scrolls by its travel less the slop");
      Assert (Window_Clicks = 0, "and clicks nothing");
      Assert (Error_Of (Ask ("sw2", """command"": ""swipe"", ""x"": 150, ""y"": 180"))
              = "swipe requires a non-zero dx or dy",
              "a swipe without travel is refused");

      declare
         R : constant String :=
           Ask ("rs1", """command"": ""resize_window"", ""width"": 400, ""height"": 300");
      begin
         Assert (Error_Of (R) = "", "resize_window");
         Assert (Int_Of (R, "width") = 400 and then Int_Of (R, "height") = 300,
                 "replies with the size in window coordinates");
         Assert (Int_Of (R, "pixel_width") = 400,
                 "and in pixels, the same at density 1");
         Assert (Get_Geometry (+Root).Width = 400.0,
                 "and the layout follows");
      end;
      Assert (Error_Of (Ask ("rs2", """command"": ""resize_window"", ""width"": 0, ""height"": 300"))
              = "resize_window needs a positive width and height",
              "a zero size is refused");

      declare
         First : constant Widget_Handle := Get_Child_Handle (+Root, 1);
      begin
         Assert (Error_Of (Ask ("sf1", """command"": ""set_focus"", ""path"": ""1"""))
                 = "", "set_focus on a button");
         Assert (Adi.Window.Get_Focus_Handle (W) = First,
                 "the button holds focus");
         Assert (Error_Of (Ask ("sf2", """command"": ""set_focus"", ""path"": """""))
                 = "focus did not move: the widget cannot take focus or is"
                   & " not in this window",
                 "set_focus on a box that is not focusable is an error");
         Assert (Adi.Window.Get_Focus_Handle (W) = First,
                 "and the button keeps focus");
         Set_Disabled (Get_Child_Handle (+Root, 2));
         Assert (Error_Of (Ask ("sf3", """command"": ""set_focus"", ""path"": ""2"""))
                 /= "", "set_focus on a disabled button is an error");
         Assert (Adi.Window.Get_Focus_Handle (W) = First,
                 "and the first button keeps focus");
         Set_Disabled (Get_Child_Handle (+Root, 2), False);

         Set_Label (First, "Caption");
         declare
            Info : constant String :=
              Ask ("wi1", """command"": ""widget_info"", ""path"": ""1""");
            Tree : constant String :=
              Ask ("wt1", """command"": ""widget_tree""");
            Found : constant String :=
              Ask ("ft1", """command"": ""find_by_text"", ""query"": ""Item 1"","
                   & " ""exact"": true");
         begin
            Assert (Widget_Field (Info, "label") = "Caption",
                    "widget_info reports the overlay label");
            Assert (Widget_Field (Info, "text") = "Item 1",
                    "widget_info keeps the caption as the text");
            Assert (Count_Of (Tree, """label""") = 1
                      and then Count_Of (Tree, """Caption""") = 1,
                    "widget_tree carries a label only where one is set");
            Assert (Count_Of (Found, """label""") = 1
                      and then Count_Of (Found, """Caption""") = 1,
                    "find_by_text matches carry the label");
            Assert (Count_Of (Found, """text""") = 2,
                    "a match on the text says so: " & Found);
         end;
         declare
            By_Label : constant String :=
              Ask ("ft2", """command"": ""find_by_text"", ""query"": ""capt""");
         begin
            Assert (Count_Of (By_Label, """id""") = 1,
                    "find_by_text finds a widget by its label: " & By_Label);
            Assert (Count_Of (By_Label, """label""") = 2,
                    "and says the label matched");
         end;
         Set_Label (First, "");
      end;

      --  A strip scrolling across: scroll's dx moves it, and click_widget
      --  aims at a button where the strip draws it.
      declare
         Strip  : constant Adi.Widget.Box.Box_Handle :=
           Adi.Widget.Box.Create_Handle;
         Wide   : constant Adi.Widget.Box.Box_Handle :=
           Adi.Widget.Box.Create_Handle;
         Spacer : constant Adi.Widget.Box.Box_Handle :=
           Adi.Widget.Box.Create_Handle;
         Far    : constant Adi.Widget.Button.Button_Handle :=
           Adi.Widget.Button.Create_Handle ("Far");
         Strip_Id : constant String := Natural'Image (Get_Id (+Strip));
         Step     : Pixel_Type;
      begin
         Set_Part_Style
           (+Strip, Main_Part,
            From (Style_Rules'(Overflow_X => Set (Overflow_Auto),
                               Height     => Set (Size (Px (60.0))),
                               Min_Height => Set (Size (Px (60.0))),
                               others     => <>)).Build);
         Set_Part_Style
           (+Wide, Main_Part,
            From (Style_Rules'(Display        => Set (Flex),
                               Flex_Direction => Set (Adi.CSS_Styles.Row),
                               Width          => Set (Size (Px (900.0))),
                               Height         => Set (Size (Px (50.0))),
                               others         => <>)).Build);
         Set_Part_Style
           (+Spacer, Main_Part,
            From (Style_Rules'(Width  => Set (Size (Px (800.0))),
                               others => <>)).Build);
         Set_Part_Style
           (+Far, Main_Part,
            From (Style_Rules'(Width  => Set (Size (Px (80.0))),
                               others => <>)).Build);
         Adi.Widget.Button.Connect_Clicked
           (Far, Count_Click'Unrestricted_Access);
         Add_Child (+Wide, +Spacer);
         Add_Child (+Wide, +Far);
         Add_Child (+Strip, +Wide);
         Add_Child (+Root, +Strip);
         Adi.Window.Render (W);
         Set_Scroll_Offset_Y (+Root, Get_Scroll_Max_Offset_Y (+Root));
         Adi.Window.Render (W);

         Assert (Error_Of (Ask ("sx1", """command"": ""scroll"", ""id"":"
                                & Strip_Id & ", ""dx"": 1")) = "",
                 "scroll with dx alone answers");
         Step := Get_Scroll_Offset_X (+Strip);
         Assert (Step > 0.0, "and moves the strip across");
         Assert (Error_Of (Ask ("sx2", """command"": ""scroll"", ""id"":"
                                & Strip_Id & ", ""dx"": -1")) = ""
                 and then Get_Scroll_Offset_X (+Strip) = 0.0,
                 "back again with a negative dx");
         Assert (Error_Of (Ask ("sx3", """command"": ""scroll"", ""id"":"
                                & Strip_Id & ", ""dx"": 1000")) = ""
                 and then Get_Scroll_Offset_X (+Strip)
                            = Get_Scroll_Max_Offset_X (+Strip)
                 and then Get_Scroll_Max_Offset_X (+Strip) > 0.0,
                 "and as far as it goes");
         Adi.Window.Render (W);

         Window_Clicks := 0;
         Assert (Error_Of (Ask ("sx4", """command"": ""click_widget"", ""id"":"
                                & Natural'Image (Get_Id (+Far)))) = ""
                 and then Window_Clicks = 1,
                 "click_widget lands on a button scrolled into view");
      end;

      --  An HTML view's document, set and measured.
      declare
         V   : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
         Id  : Natural;
         One : constant Adi.Widget.Button.Button_Handle :=
           Adi.Widget.Button.Create_Handle ("not a view");
      begin
         Add_Child (+Root, Adi.Widget.Html_View."+" (V));
         Add_Child (+Root, +One);
         Id := Natural (Get_Id (Adi.Widget.Html_View."+" (V)));
         Assert (Error_Of (Ask ("sh1", """command"": ""set_html"", ""id"":" & Id'Image
                                & ", ""html"": ""<p>set over mcp</p>""")) = "",
                 "set_html answers");
         Assert (Adi.Widget.Html_View.Get_HTML (V) = "<p>set over mcp</p>",
                 "and sets the view's document");
         Adi.Window.Render (W);
         declare
            R : constant String :=
              Ask ("hs1", """command"": ""html_stats"", ""id"":" & Id'Image);
         begin
            Assert (Error_Of (R) = "" and then Int_Of (R, "nodes") > 0
                    and then Int_Of (R, "layouts") > 0,
                    "html_stats reports the document and its layouts: " & R);
            declare
               package HVT renames Adi.Widget.Html_View.Testing;
               S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (V);
               --  The work of the last load, by who charged it.
               Load : Long_Long_Integer := 0;
            begin
               for P in HVT.Work_Phase_Name loop
                  Load := Load + HVT.Load_Units (V, P) * HVT.Work_Weight (P);
               end loop;
               Assert (Long_Long_Integer (Int_Of (R, "load_work")) = S.Load_Work
                       and then Long_Long_Integer (Int_Of (R, "layout_work")) = S.Layout_Work
                       and then Long_Long_Integer (Int_Of (R, "work_budget")) = S.Work_Budget
                       and then S.Work_Budget = Adi.Widget.Html_View.Min_Document_Work,
                       "and the work its passes did, and their budget: " & R);
               Assert (not HVT.Counts_Work
                       or else (HVT.Load_Units (V, HVT.Parse_Share) = 5 and then S.Load_Work = Load),
                       "the load's, its parse's a probe for each of html, head, body and p"
                       & " filed and one for its end tag:" & Load'Image & " " & R);
            end;
            Assert (Ada.Strings.Fixed.Index (R, """values_refused"":0") > 0
                    and then Ada.Strings.Fixed.Index (R, """value_bytes"":") > 0,
                    "and the document's own style values: " & R);
            Assert (Int_Of (R, "resolved_entries") >= 0 and then Int_Of (R, "resolved_bytes") >= 0,
                    "and its resolved styles: " & R);
         end;
         Assert (Error_Of (Ask ("hs2", """command"": ""html_stats"", ""id"":"
                                & Natural (Get_Id (+One))'Image)) = "widget is not an HTML view",
                 "another widget is refused");

         --  An item kept from a document navigated away from reads the
         --  default style; the view answers for itself.
         Set_Part_Style
           (Adi.Widget.Html_View."+" (V), Main_Part,
            From (Item_Rules).Build);
         Assert (Error_Of (Ask ("sh2", """command"": ""set_html"", ""id"":" & Id'Image
                                & ", ""html"": ""<html style='background-image:"
                                & "linear-gradient(rgb(5,6,7),rgb(7,6,5))'><p>g</p>""")) = "",
                 "set_html a gradient canvas");
         Adi.Window.Render (W);
         declare
            Kept  : Item;
            Found : Boolean := False;
            Gone  : constant String :=
              "<p style='background-image:linear-gradient(red,blue)'>next</p>";
         begin
            for K in 1 .. Item_Count (Adi.Widget.Html_View."+" (V)) loop
               Kept := Get_Item (Adi.Widget.Html_View."+" (V), K);
               Found := Kept.Has_Style_Override
                 and then Adi.Resolved_Styles.Ref (Kept.Style_Override).Background_Image.Kind
                            = Linear_Gradient_Image
                 and then Gradient_Of
                   (Adi.Resolved_Styles.Ref (Kept.Style_Override).Background_Image.Gradient)
                   /= null;
               exit when Found;
            end loop;
            Assert (Found, "the canvas item paints the gradient");
            Assert (Error_Of (Ask ("sh3", """command"": ""set_html"", ""id"":" & Id'Image
                                   & ", ""html"": """ & Gone & """")) = "",
                    "set_html navigates away");
            Adi.Window.Render (W);
            Assert (Found
                    and then not Adi.Resolved_Styles.Is_Held (Kept.Style_Override)
                    and then Adi.Resolved_Styles.Ref (Kept.Style_Override).Background_Image.Kind
                               = No_Image,
                    "the kept item's style reads as the default style");
            declare
               R : constant String :=
                 Ask ("cv1", """command"": ""css_values"", ""id"":" & Id'Image);
            begin
               Assert (Error_Of (R) = ""
                       and then Ada.Strings.Fixed.Index (R, """background_color"":") > 0,
                       "css_values answers for the view after the navigation: " & R);
            end;
            Assert (Error_Of (Ask ("wi1", """command"": ""widget_info"", ""id"":" & Id'Image))
                      = "",
                    "and widget_info");
         end;
      end;
      Assert (not Raised, "no command raised");

      Adi.MCP.Finalize;
      Adi.Window.Destroy (W);
      if Ada.Directories.Exists (Cmd_Dir) then
         Ada.Directories.Delete_Tree (Cmd_Dir);
      end if;
   end Test_Window_Commands;

begin
   Start_Suite ("MCP Test Suite");
   Put_Line ("");

   Test_JSON_Parsing;
   Test_Lifecycle;
   Test_Widget_Tree_Structure;
   Test_Widget_States_Flags;
   Test_Widget_Ids;
   Test_Introspection_Get_Text;
   Test_Introspection_Find;
   Test_Introspection_Find_By_Text;
   Test_Introspection_Find_By_Type;
   Test_Introspection_Get_Info;

   Test_Texture_Cache_Schema;
   Test_Frame_Stats_Schema;
   Test_Style_Stores_Schema;
   Test_Value_Stores_By_Name;
   Test_Font_Budget_Beyond_A_Natural;
   Test_Unreadable_Command;
   Test_Long_Command;
   Test_Envelope_Fields;
   Test_Window_Commands;

   Test_Support.Finish;
end MCP_Test;
