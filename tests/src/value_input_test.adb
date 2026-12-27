pragma Ada_2022;
with Ada.Text_IO;      use Ada.Text_IO;
with Adi.Core;         use type Adi.Core.Pixel_Type;
with Adi.Widget;       use Adi.Widget;
with Adi.SDL.Events;   use Adi.SDL.Events;
with Adi.Widget.Text_Input;  use type Adi.Widget.Text_Input.Text_Input_Handle;
with Adi.Widget.Value_Input;
with Adi.Widget.Integer_Value_Input;
with Test_Support;     use Test_Support;

procedure Value_Input_Test is

   function Get_Text_Via_Handle (H : Widget_Handle) return String is
      TI : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Try_As_Text_Input (H);
   begin
      return Adi.Widget.Text_Input.Get_Text (TI);
   end Get_Text_Via_Handle;

   procedure Set_Text_Via_Handle (H : Widget_Handle; Text : String) is
      TI : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Try_As_Text_Input (H);
   begin
      Adi.Widget.Text_Input.Set_Text (TI, Text);
   end Set_Text_Via_Handle;

   -------------------------------------------
   --  Float value input tests
   -------------------------------------------
   package Float_Input is new Adi.Widget.Value_Input (Float);
   use type Float_Input.Value_Input_Handle;

   procedure Test_Create is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
   begin
      Put_Line ("Test: Float value input Create");
      Assert (Float_Input.Get_Value (V) = 50.0,
              "Value should be 50.0");
      Assert (Float_Input.Get_Min (V) = 0.0,
              "Min should be 0.0");
      Assert (Float_Input.Get_Max (V) = 100.0,
              "Max should be 100.0");
   end Test_Create;

   procedure Test_Set_Value is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 0.0);
   begin
      Put_Line ("Test: Float value input Set_Value");
      Float_Input.Set_Value (V, 75.0);
      Assert (Float_Input.Get_Value (V) = 75.0,
              "Value should be 75.0 after Set_Value");
   end Test_Set_Value;

   procedure Test_Clamp is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 0.0);
   begin
      Put_Line ("Test: Float value input clamp");
      Float_Input.Set_Value (V, 200.0);
      Assert (Float_Input.Get_Value (V) = 100.0,
              "Value should be clamped to 100.0");
      Float_Input.Set_Value (V, -10.0);
      Assert (Float_Input.Get_Value (V) = 0.0,
              "Value should be clamped to 0.0");
   end Test_Clamp;

   procedure Test_Create_Clamps is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 50.0, Value => 999.0);
   begin
      Put_Line ("Test: Float value input Create clamps value");
      Assert (Float_Input.Get_Value (V) = 50.0,
              "Value should be clamped to max on create");
   end Test_Create_Clamps;

   procedure Test_Set_Range is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 80.0);
   begin
      Put_Line ("Test: Float value input Set_Range reclamps");
      Float_Input.Set_Range (V, Min => 0.0, Max => 50.0);
      Assert (Float_Input.Get_Value (V) = 50.0,
              "Value should be reclamped to new max");
   end Test_Set_Range;

   procedure Test_Step is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 0.0);
   begin
      Put_Line ("Test: Float value input step");
      Assert (Float_Input.Get_Step (V) = 0.0,
              "Default step should be 0.0");
      Float_Input.Set_Step (V, 5.0);
      Assert (Float_Input.Get_Step (V) = 5.0,
              "Step should be 5.0 after Set_Step");
   end Test_Step;

   procedure Test_Flags is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 0.0);
   begin
      Put_Line ("Test: Float value input flags");
      Assert (Has_Flag (+V, Clickable),
              "Should be Clickable");
      Assert (Has_Flag (+V, Focusable),
              "Should be Focusable");
      Assert (Has_Flag (+V, Visible),
              "Should be Visible");
   end Test_Flags;

   -----------------------------------------------
   --  Text <-> Value synchronization tests
   -----------------------------------------------

   procedure Test_Text_After_Create is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
      Text : constant String := Get_Text_Via_Handle (+V);
   begin
      Put_Line ("Test: Text after Create matches value (50.0)");
      Assert (Text = "50.0",
              "Text should be ""50.0"", got """ & Text & """");
   end Test_Text_After_Create;

   procedure Test_Text_After_Create_Zero is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => -10.0, Max => 10.0, Value => 0.0);
      Text : constant String := Get_Text_Via_Handle (+V);
   begin
      Put_Line ("Test: Text after Create matches value (0.0)");
      Assert (Text = "0.0",
              "Text should be ""0.0"", got """ & Text & """");
   end Test_Text_After_Create_Zero;

   procedure Test_Text_After_Create_Negative is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => -100.0, Max => 100.0, Value => -22.5);
      Text : constant String := Get_Text_Via_Handle (+V);
   begin
      Put_Line ("Test: Text after Create matches value (-22.5)");
      Assert (Text = "-22.5",
              "Text should be ""-22.5"", got """ & Text & """");
   end Test_Text_After_Create_Negative;

   procedure Test_Text_After_Set_Value is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 0.0);
   begin
      Put_Line ("Test: Text after Set_Value matches value");
      Float_Input.Set_Value (V, 75.0);
      declare
         T : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (T = "75.0",
                 "Text should be ""75.0"", got """ & T & """");
      end;

      Float_Input.Set_Value (V, 0.5);
      declare
         T : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (T = "0.5",
                 "Text should be ""0.5"", got """ & T & """");
      end;

      Float_Input.Set_Value (V, 100.0);
      declare
         T : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (T = "100.0",
                 "Text should be ""100.0"", got """ & T & """");
      end;
   end Test_Text_After_Set_Value;

   procedure Test_Text_After_Set_Value_Clamped is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 50.0, Value => 25.0);
   begin
      Put_Line ("Test: Text after Set_Value with clamping");
      Float_Input.Set_Value (V, 999.0);
      declare
         T : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (Float_Input.Get_Value (V) = 50.0,
                 "Value should be clamped to 50.0");
         Assert (T = "50.0",
                 "Text should be ""50.0"", got """ & T & """");
      end;
   end Test_Text_After_Set_Value_Clamped;

   procedure Test_Text_After_Type_And_Focus_Lost is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 10.0);
   begin
      Put_Line ("Test: Value after typing and focus lost");

      Set_Text_Via_Handle (+V, "42.5");

      --  Value should NOT have changed yet (text was set directly)
      --  Only focus lost triggers parse
      On_Focus_Lost (+V);

      declare
         Val  : constant Float := Float_Input.Get_Value (V);
         Text : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (Val = 42.5,
                 "Value should be 42.5 after focus lost, got "
                 & Float'Image (Val));
         Assert (Text = "42.5",
                 "Text should be ""42.5"", got """ & Text & """");
      end;
   end Test_Text_After_Type_And_Focus_Lost;

   procedure Test_Text_After_Type_Integer_And_Focus_Lost is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 10.0);
   begin
      Put_Line ("Test: Value after typing integer string and focus lost");

      Set_Text_Via_Handle (+V, "75");

      On_Focus_Lost (+V);

      declare
         Val  : constant Float := Float_Input.Get_Value (V);
         Text : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (Val = 75.0,
                 "Value should be 75.0 after focus lost, got "
                 & Float'Image (Val));
         Assert (Text = "75.0",
                 "Text should be ""75.0"", got """ & Text & """");
      end;
   end Test_Text_After_Type_Integer_And_Focus_Lost;

   procedure Test_Text_After_Type_Over_Max_And_Focus_Lost is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 1.0, Value => 0.5);
   begin
      Put_Line ("Test: Value clamped after typing over max and focus lost");

      Set_Text_Via_Handle (+V, "5");

      On_Focus_Lost (+V);

      declare
         Val  : constant Float := Float_Input.Get_Value (V);
         Text : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (Val = 1.0,
                 "Value should be clamped to 1.0, got "
                 & Float'Image (Val));
         Assert (Text = "1.0",
                 "Text should be ""1.0"", got """ & Text & """");
      end;
   end Test_Text_After_Type_Over_Max_And_Focus_Lost;

   Callback_Fired : Boolean := False;
   Callback_Value : Float := 0.0;

   procedure On_Val_Changed
     (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (W);
   begin
      Callback_Fired := True;
      Callback_Value := Value;
   end On_Val_Changed;

   procedure Test_Callback_Value_Matches_Text is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
   begin
      Put_Line ("Test: Callback value matches text after focus lost");
      Float_Input.Set_Step (V, 1.0);
      Float_Input.Connect_Value_Changed
        (V, On_Val_Changed'Unrestricted_Access);

      Set_Text_Via_Handle (+V, "33.3");
      Callback_Fired := False;
      On_Focus_Lost (+V);

      declare
         Text : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (Callback_Fired,
                 "Callback should fire on focus lost");
         Assert (Callback_Value = 33.3,
                 "Callback value should be 33.3, got "
                 & Float'Image (Callback_Value));
         Assert (Text = "33.3",
                 "Text should be ""33.3"", got """ & Text & """");
         Assert (Float_Input.Get_Value (V) = 33.3,
                 "Get_Value should be 33.3");
      end;
   end Test_Callback_Value_Matches_Text;

   procedure Test_Callback_On_Step is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
   begin
      Put_Line ("Test: Float value input callback on step");
      Float_Input.Set_Step (V, 1.0);
      Float_Input.Connect_Value_Changed
        (V, On_Val_Changed'Unrestricted_Access);
      Callback_Fired := False;
      Set_Geometry (+V, (X => 0.0, Y => 0.0, Width => 120.0, Height => 28.0));
      On_Key_Down
        (+V,
         Scancode => SDL_SCANCODE_UP,
         Key_Mod  => 0,
         Repeat   => False);
      Assert (Callback_Fired, "Callback should fire on Up key");
      Assert (Callback_Value > 50.0, "Value should increase");

      declare
         Text : constant String := Get_Text_Via_Handle (+V);
         Val  : constant Float := Float_Input.Get_Value (V);
      begin
         Assert (Val = 51.0,
                 "Value should be 51.0 after step up, got "
                 & Float'Image (Val));
         Assert (Text = "51.0",
                 "Text should be ""51.0"" after step up, got """
                 & Text & """");
      end;
   end Test_Callback_On_Step;

   Value_Activations : Natural := 0;

   procedure Count_Value_Activation (W : Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Value_Activations := Value_Activations + 1;
   end Count_Value_Activation;

   procedure Test_Enter_Commits_And_Activates is
      V  : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
      TI : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Try_As_Text_Input (+V);
   begin
      Put_Line ("Test: Return and keypad Enter commit, then activate");
      Adi.Widget.Text_Input.Connect_Activated
        (TI, Count_Value_Activation'Unrestricted_Access);
      Float_Input.Connect_Value_Changed
        (V, On_Val_Changed'Unrestricted_Access);
      Value_Activations := 0;

      Set_Text_Via_Handle (+V, "20");
      Callback_Fired := False;
      On_Key_Down (+V, SDL_SCANCODE_RETURN, 0, False);
      Assert (Float_Input.Get_Value (V) = 20.0, "Return commits the text");
      Assert (Callback_Fired, "Return fires Value_Changed");
      Assert (Value_Activations = 1, "Return fires Activated once");

      Set_Text_Via_Handle (+V, "500");
      Callback_Fired := False;
      On_Key_Down (+V, SDL_SCANCODE_KP_ENTER, 0, False);
      Assert (Float_Input.Get_Value (V) = 100.0,
              "keypad Enter commits the text, clamped");
      Assert (Callback_Fired, "keypad Enter fires Value_Changed");
      Assert (Value_Activations = 2, "keypad Enter fires Activated once");

      On_Key_Down (+V, SDL_SCANCODE_UP, 0, False);
      Assert (Value_Activations = 2, "a step does not activate");
   end Test_Enter_Commits_And_Activates;

   -------------------------------------------
   --  Integer value input tests
   -------------------------------------------
   package Int_Input is new Adi.Widget.Integer_Value_Input (Integer);
   use type Int_Input.Value_Input_Handle;

   procedure Test_Int_Create is
      V : constant Int_Input.Value_Input_Handle :=
        Int_Input.Create_Handle (Min => 0, Max => 255, Value => 128);
   begin
      Put_Line ("Test: Integer value input Create");
      Assert (Int_Input.Get_Value (V) = 128,
              "Value should be 128");
      Assert (Int_Input.Get_Min (V) = 0,
              "Min should be 0");
      Assert (Int_Input.Get_Max (V) = 255,
              "Max should be 255");
   end Test_Int_Create;

   procedure Test_Int_Clamp is
      V : constant Int_Input.Value_Input_Handle :=
        Int_Input.Create_Handle (Min => 0, Max => 100, Value => 200);
   begin
      Put_Line ("Test: Integer value input clamp");
      Assert (Int_Input.Get_Value (V) = 100,
              "Value should be clamped to 100");
   end Test_Int_Clamp;

   procedure Test_Int_Step is
      V : constant Int_Input.Value_Input_Handle :=
        Int_Input.Create_Handle (Min => 0, Max => 100, Value => 50);
   begin
      Put_Line ("Test: Integer value input step");
      Int_Input.Set_Step (V, 5);
      Assert (Int_Input.Get_Step (V) = 5,
              "Step should be 5");
   end Test_Int_Step;

   procedure Test_Int_Text_After_Create is
      V : constant Int_Input.Value_Input_Handle :=
        Int_Input.Create_Handle (Min => 0, Max => 255, Value => 128);
      Text : constant String := Get_Text_Via_Handle (+V);
   begin
      Put_Line ("Test: Integer text after Create (128)");
      Assert (Text = "128",
              "Text should be ""128"", got """ & Text & """");
   end Test_Int_Text_After_Create;

   procedure Test_Int_Text_After_Set_Value is
      V : constant Int_Input.Value_Input_Handle :=
        Int_Input.Create_Handle (Min => 0, Max => 255, Value => 0);
   begin
      Put_Line ("Test: Integer text after Set_Value");
      Int_Input.Set_Value (V, 200);
      declare
         T : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (T = "200",
                 "Text should be ""200"", got """ & T & """");
      end;
   end Test_Int_Text_After_Set_Value;

   procedure Test_Int_Text_After_Focus_Lost is
      V : constant Int_Input.Value_Input_Handle :=
        Int_Input.Create_Handle (Min => 0, Max => 255, Value => 100);
   begin
      Put_Line ("Test: Integer value after typing and focus lost");

      Set_Text_Via_Handle (+V, "42");

      On_Focus_Lost (+V);

      declare
         Val  : constant Integer := Int_Input.Get_Value (V);
         Text : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (Val = 42,
                 "Value should be 42, got " & Integer'Image (Val));
         Assert (Text = "42",
                 "Text should be ""42"", got """ & Text & """");
      end;
   end Test_Int_Text_After_Focus_Lost;

   procedure Test_Text_Filter is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
   begin
      Put_Line ("Test: Text input filter (non-numeric rejected)");
      Set_Geometry (+V,
        (X => 0.0, Y => 0.0, Width => 120.0, Height => 28.0));
      Build_Items (+V);
      On_Text_Input (+V, "abc");
      Assert (Float_Input.Get_Value (V) = 50.0,
              "Value should remain 50.0 after non-numeric input");
   end Test_Text_Filter;

   --  Test the exact round-trip: value -> text -> parse -> value
   procedure Test_Round_Trip is
      V : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => -100.0, Max => 100.0, Value => 0.0);
      Test_Values : constant array (Positive range <>) of Float :=
        (0.0, 1.0, -1.0, 0.5, -0.5, 22.5, 99.99, 100.0, -100.0,
         0.1, 0.01, 33.333);
   begin
      Put_Line ("Test: Round-trip value -> text -> parse -> value");
      for FV of Test_Values loop
         Float_Input.Set_Value (V, FV);
         declare
            Text : constant String := Get_Text_Via_Handle (+V);
            Parsed : constant Float := Float'Value (Text);
         begin
            Assert (Parsed = Float_Input.Get_Value (V),
                    "Round-trip failed for " & Float'Image (FV)
                    & ": text=""" & Text
                    & """, parsed=" & Float'Image (Parsed)
                    & ", get_value=" & Float'Image (Float_Input.Get_Value (V)));
         end;
      end loop;
   end Test_Round_Trip;

   -------------------------------------------
   --  Text_Input label tests
   -------------------------------------------

   procedure Test_Label_API is
      W : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle;
   begin
      Put_Line ("Test: Set_Label / Get_Label");
      Assert (Adi.Widget.Get_Label (+W) = "",
              "Label should be empty after Create");
      Adi.Widget.Set_Label (+W, "Name");
      Assert (Adi.Widget.Get_Label (+W) = "Name",
              "Label should be 'Name' after Set_Label");
      Adi.Widget.Set_Label (+W, "");
      Assert (Adi.Widget.Get_Label (+W) = "",
              "Label should be empty after Set_Label('')");
   end Test_Label_API;

   procedure Test_Label_Create is
      W : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle (Label => "Email");
   begin
      Put_Line ("Test: Create with label parameter");
      Assert (Adi.Widget.Get_Label (+W) = "Email",
              "Label should be 'Email' from Create");
   end Test_Label_Create;

   procedure Test_Label_Build_Items_Count is
      W : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle (Label => "Test");
   begin
      Put_Line ("Test: Rebuild_All_Items creates 6 items (panel+sel+text+cursor+lbl_bg+lbl)");
      Set_Geometry (+W,
        (X => 10.0, Y => 20.0, Width => 200.0, Height => 40.0));
      Rebuild_All_Items (+W);
      Assert (Item_Count (+W) = 6,
              "Should have exactly 6 items, got" & Item_Count (+W)'Image);
      Rebuild_All_Items (+W);
      Assert (Item_Count (+W) = 6,
              "Should still have 6 items after second Rebuild_All_Items");
   end Test_Label_Build_Items_Count;

   procedure Test_Label_Empty_Geometry is
      use Adi.Widget.Items_List;
      W : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle;
   begin
      Put_Line ("Test: Empty label -> no label items created");
      Set_Geometry (+W,
        (X => 10.0, Y => 20.0, Width => 200.0, Height => 40.0));
      Rebuild_All_Items (+W);
      declare
         Label_Items : constant Items_List.Vector :=
           Get_Items_For_Part (+W, Label_Part);
      begin
         Assert (Natural (Label_Items.Length) = 0,
                 "Should have 0 label-part items when label is empty");
      end;
   end Test_Label_Empty_Geometry;

   procedure Test_Label_Items_Part is
      use Adi.Widget.Items_List;
      W : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle (Label => "Addr");
   begin
      Put_Line ("Test: Label items have Label_Part");
      Set_Geometry (+W,
        (X => 0.0, Y => 0.0, Width => 200.0, Height => 40.0));
      Rebuild_All_Items (+W);
      declare
         Label_Items : constant Items_List.Vector :=
           Get_Items_For_Part (+W, Label_Part);
      begin
         Assert (Natural (Label_Items.Length) = 2,
                 "Should have exactly 2 label-part items");
         Assert (Label_Items.Element (1).Kind = Panel_Item,
                 "Label item 1 should be Panel_Item");
         Assert (Label_Items.Element (2).Kind = Text_Item,
                 "Label item 2 should be Text_Item");
      end;
   end Test_Label_Items_Part;

   procedure Test_Int_Step_Takes_Text is
      V     : constant Int_Input.Value_Input_Handle :=
        Int_Input.Create_Handle (Min => 0, Max => 1000, Value => 5);
      Fired : Natural := 0;

      procedure On_Changed (W : Widget_Handle; Value : Integer) is
         pragma Unreferenced (W, Value);
      begin
         Fired := Fired + 1;
      end On_Changed;

      --  The value and the text are Expected, Value_Changed fired Fires times
      procedure Check (Expected : String; Fires : Natural; Message : String) is
         Value : constant String := Int_Input.Get_Value (V)'Image;
         Text  : constant String := Get_Text_Via_Handle (+V);
      begin
         Assert (Value = " " & Expected and then Text = Expected
                 and then Fired = Fires,
                 Message & ": value" & Value & ", text """ & Text
                 & """, fired" & Fired'Image);
         Fired := 0;
      end Check;
   begin
      Put_Line ("Test: a step starts from the text");
      Int_Input.Connect_Value_Changed (V, On_Changed'Unrestricted_Access);
      Set_Text_Via_Handle (+V, "42");
      On_Key_Down (+V, SDL_SCANCODE_UP, 0, False);
      Check ("52", 1, "Up adds a step to it");
      Set_Text_Via_Handle (+V, "300");
      On_Mouse_Wheel (+V, 0.0, -1.0);
      Check ("290", 1, "so does the wheel");
      Set_Text_Via_Handle (+V, "5000");
      On_Key_Down (+V, SDL_SCANCODE_PAGEDOWN, 0, False);
      Check ("900", 1, "it is clamped first");
      Set_Text_Via_Handle (+V, "1-2");
      On_Key_Down (+V, SDL_SCANCODE_UP, 0, False);
      Check ("910", 1, "not a number: from the last value");
      Set_Text_Via_Handle (+V, "900");
      On_Key_Down (+V, SDL_SCANCODE_UP, 0, False);
      Check ("910", 0, "back at the last value: no change to report");
      Set_Text_Via_Handle (+V, "1000");
      On_Key_Down (+V, SDL_SCANCODE_UP, 0, False);
      Check ("1000", 1, "at the limit: the typed value is reported");
      Set_Text_Via_Handle (+V, "");
      On_Key_Down (+V, SDL_SCANCODE_RETURN, 0, False);
      Check ("1000", 0, "Return on no number: the last value, no report");
   end Test_Int_Step_Takes_Text;

   --  The text shows six decimals at most.
   procedure Test_Shown_Text_Keeps_Precision is
      Third : constant Float := 1.0 / 3.0 / 1024.0;
      V     : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => Third);
   begin
      Put_Line ("Test: text nobody edited keeps the value's digits");
      On_Focus_Lost (+V);
      Assert (Float_Input.Get_Value (V) = Third, "when the focus goes");
   end Test_Shown_Text_Keeps_Precision;

begin
   Start_Suite ("Value Input Widget Tests");
   New_Line;

   Test_Create;
   Test_Set_Value;
   Test_Clamp;
   Test_Create_Clamps;
   Test_Set_Range;
   Test_Step;
   Test_Flags;
   New_Line;

   Put_Line ("--- Text <-> Value Sync Tests ---");
   Test_Text_After_Create;
   Test_Text_After_Create_Zero;
   Test_Text_After_Create_Negative;
   Test_Text_After_Set_Value;
   Test_Text_After_Set_Value_Clamped;
   Test_Text_After_Type_And_Focus_Lost;
   Test_Text_After_Type_Integer_And_Focus_Lost;
   Test_Text_After_Type_Over_Max_And_Focus_Lost;
   Test_Callback_Value_Matches_Text;
   Test_Callback_On_Step;
   Test_Enter_Commits_And_Activates;
   Test_Round_Trip;
   New_Line;

   Test_Int_Create;
   Test_Int_Clamp;
   Test_Int_Step;
   Test_Int_Text_After_Create;
   Test_Int_Text_After_Set_Value;
   Test_Int_Text_After_Focus_Lost;
   Test_Int_Step_Takes_Text;
   Test_Shown_Text_Keeps_Precision;
   New_Line;

   Test_Text_Filter;
   New_Line;

   Put_Line ("--- Text_Input Label Tests ---");
   Test_Label_API;
   Test_Label_Create;
   Test_Label_Build_Items_Count;
   Test_Label_Empty_Geometry;
   Test_Label_Items_Part;
   New_Line;

   Finish;
end Value_Input_Test;
