pragma Ada_2022;

with Ada.Text_IO; use Ada.Text_IO;
with Adi.Core; use type Adi.Core.Pixel_Type;
with Adi.Text_Buffer; use Adi.Text_Buffer;
with Adi.Widget; use Adi.Widget;
with Adi.Widget.Text_Editor; use Adi.Widget.Text_Editor;
with Adi.Widget.Context_Menu;
with Adi.SDL.Events; use Adi.SDL.Events;
with Test_Support;

procedure Text_Editor_Test is

   ---------------------------------------------------------------------------
   --  Buffer-level: Append_Text
   ---------------------------------------------------------------------------

   procedure Test_Append_Text_Basic is
      B : Text_Buffer;
   begin
      Put_Line ("Test: Append_Text basic");
      Clear (B);
      Insert_Text (B, "Hello");
      Move_To_Start (B);
      declare
         V_Before : constant Natural := Content_Version (B);
         C_Before : constant Position := Get_Caret (B);
      begin
         Append_Text (B, " World");
         Test_Support.Assert (Get_Text (B) = "Hello World",
                 "content is 'Hello World'");
         Test_Support.Assert (Get_Caret (B) = C_Before,
                 "caret unchanged after append");
         Test_Support.Assert (Content_Version (B) > V_Before,
                 "content version incremented");
      end;
      New_Line;
   end Test_Append_Text_Basic;

   procedure Test_Append_Text_With_Newlines is
      B : Text_Buffer;
      LF : constant Character := Character'Val (10);
   begin
      Put_Line ("Test: Append_Text with newlines");
      Clear (B);
      Insert_Text (B, "line1");
      Move_To_Start (B);
      Append_Text (B, LF & "line2" & LF & "line3");
      Test_Support.Assert (Get_Line_Count (B) = 3, "3 lines after append");
      Test_Support.Assert (Get_Line (B, 1) = "line1", "line 1 correct");
      Test_Support.Assert (Get_Line (B, 2) = "line2", "line 2 correct");
      Test_Support.Assert (Get_Line (B, 3) = "line3", "line 3 correct");
      Test_Support.Assert (Get_Caret (B) = (Line => 1, Column => 0),
              "caret still at start");
      New_Line;
   end Test_Append_Text_With_Newlines;

   procedure Test_Append_Text_Preserves_Selection is
      B : Text_Buffer;
   begin
      Put_Line ("Test: Append_Text preserves selection");
      Clear (B);
      Insert_Text (B, "ABCDEF");
      --  Select "BCD" (caret at col 1, extend to col 4)
      Set_Caret (B, (Line => 1, Column => 1));
      Set_Caret (B, (Line => 1, Column => 4), Extend_Selection => True);
      Test_Support.Assert (Has_Selection (B), "selection active before append");
      Test_Support.Assert (Get_Selected_Text (B) = "BCD", "selected text is BCD");

      Append_Text (B, "GHI");
      Test_Support.Assert (Has_Selection (B), "selection still active after append");
      Test_Support.Assert (Get_Selected_Text (B) = "BCD",
              "selected text unchanged after append");
      Test_Support.Assert (Get_Text (B) = "ABCDEFGHI", "full text correct");
      New_Line;
   end Test_Append_Text_Preserves_Selection;

   procedure Test_Append_Text_Is_Undoable is
      B : Text_Buffer;
   begin
      Put_Line ("Test: Append_Text is undoable");
      Clear (B);
      Insert_Text (B, "base");
      declare
         Dummy : Boolean;
      begin
         Dummy := Undo (B);
         Dummy := Redo (B);
      end;

      Append_Text (B, " extra");
      Test_Support.Assert (Get_Text (B) = "base extra", "text after append");
      Test_Support.Assert (Can_Undo (B), "can undo after append");

      declare
         Dummy : Boolean;
      begin
         Dummy := Undo (B);
      end;
      Test_Support.Assert (Get_Text (B) = "base", "undo restores pre-append text");
      New_Line;
   end Test_Append_Text_Is_Undoable;

   procedure Test_Append_Text_No_Undo is
      B : Text_Buffer;
   begin
      Put_Line ("Test: Append_Text with Record_Undo => False");
      --  Fresh buffer (no Clear — Clear records undo)
      Append_Text (B, "base", Record_Undo => False);
      Append_Text (B, " log", Record_Undo => False);
      Test_Support.Assert (Get_Text (B) = "base log", "text after no-undo append");
      Test_Support.Assert (not Can_Undo (B),
              "no undo after append with Record_Undo => False");
      New_Line;
   end Test_Append_Text_No_Undo;

   procedure Test_Append_No_Undo_Clears_Redo is
      B : Text_Buffer;
   begin
      Put_Line ("Test: Append_Text no-undo clears stale redo");
      Insert_Text (B, "hello");
      Test_Support.Assert (Can_Undo (B), "can undo after insert");
      declare
         Dummy : Boolean;
      begin
         Dummy := Undo (B);
      end;
      Test_Support.Assert (Get_Text (B) = "", "text empty after undo");
      Test_Support.Assert (Can_Redo (B), "redo available after undo");

      declare
         Dummy : Boolean;
      begin
         Dummy := Redo (B);
      end;
      Test_Support.Assert (Get_Text (B) = "hello", "text restored after redo");
      declare
         Dummy : Boolean;
      begin
         Dummy := Undo (B);
      end;
      Test_Support.Assert (Can_Redo (B), "redo available before append");

      --  Append with Record_Undo => False — must invalidate stale redo
      Append_Text (B, " world", Record_Undo => False);
      Test_Support.Assert (Get_Text (B) = " world", "appended to empty buffer");
      Test_Support.Assert (not Can_Redo (B),
              "redo cleared after no-undo append");
      New_Line;
   end Test_Append_No_Undo_Clears_Redo;

   ---------------------------------------------------------------------------
   --  Widget-level: Read-only mode
   ---------------------------------------------------------------------------

   procedure Test_Read_Only_Default is
      W : constant Text_Editor_Handle := Create_Handle ("test");
   begin
      Put_Line ("Test: Read-only default");
      Test_Support.Assert (not Is_Read_Only (W), "read-only is false by default");
      Set_Read_Only (W, True);
      Test_Support.Assert (Is_Read_Only (W), "read-only is true after set");
      Set_Read_Only (W, False);
      Test_Support.Assert (not Is_Read_Only (W), "read-only is false after unset");
      New_Line;
   end Test_Read_Only_Default;

   procedure Test_Read_Only_Blocks_Text_Input is
      W : constant Text_Editor_Handle := Create_Handle ("hello");
   begin
      Put_Line ("Test: Read-only blocks On_Text_Input");
      Set_Read_Only (W, True);
      On_Text_Input (+W, "xyz");
      Test_Support.Assert (Get_Text (W) = "hello",
              "text unchanged after On_Text_Input in read-only");
      New_Line;
   end Test_Read_Only_Blocks_Text_Input;

   procedure Test_Read_Only_Blocks_Editing_Keys is
      W : constant Text_Editor_Handle := Create_Handle ("hello");
   begin
      Put_Line ("Test: Read-only blocks editing keys");
      Set_Read_Only (W, True);

      --  Backspace
      On_Key_Down (+W, SDL_SCANCODE_BACKSPACE, 0, False);
      Test_Support.Assert (Get_Text (W) = "hello", "backspace blocked");

      --  Delete
      On_Key_Down (+W, SDL_SCANCODE_DELETE, 0, False);
      Test_Support.Assert (Get_Text (W) = "hello", "delete blocked");

      --  Return
      On_Key_Down (+W, SDL_SCANCODE_RETURN, 0, False);
      Test_Support.Assert (Get_Text (W) = "hello", "return blocked");

      --  Tab
      On_Key_Down (+W, SDL_SCANCODE_TAB, 0, False);
      Test_Support.Assert (Get_Text (W) = "hello", "tab blocked");

      --  Ctrl+V (paste) — may be a no-op if clipboard is empty, but
      --  should not modify text regardless
      On_Key_Down (+W, SDL_SCANCODE_V, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "hello", "ctrl+v blocked");

      On_Key_Down (+W, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "hello", "ctrl+z blocked");

      On_Key_Down (+W, SDL_SCANCODE_Y, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "hello", "ctrl+y blocked");

      On_Key_Down (+W, SDL_SCANCODE_X, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "hello", "ctrl+x blocked");
      New_Line;
   end Test_Read_Only_Blocks_Editing_Keys;

   procedure Test_Read_Only_Allows_Navigation is
      W : constant Text_Editor_Handle := Create_Handle ("hello");
   begin
      Put_Line ("Test: Read-only allows navigation");
      Set_Read_Only (W, True);

      --  Caret starts at end of "hello" (line 1, col 5)
      --  Press Home to go to start
      On_Key_Down (+W, SDL_SCANCODE_HOME, 0, False);
      On_Key_Down (+W, SDL_SCANCODE_A, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "hello",
              "navigation + select all works in read-only");

      --  Ctrl+C (copy) should not crash or modify
      On_Key_Down (+W, SDL_SCANCODE_C, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (W) = "hello",
              "ctrl+c works in read-only");
      New_Line;
   end Test_Read_Only_Allows_Navigation;

   ---------------------------------------------------------------------------
   --  Context menu: disabled items
   ---------------------------------------------------------------------------

   procedure Test_Context_Menu_Disabled_State is
      use Adi.Widget.Context_Menu;
      Menu : constant Menu_Handle := Create_Handle;
   begin
      Put_Line ("Test: Context_Menu disabled state");
      Add_Item (Menu, "Undo");
      Add_Item (Menu, "Redo");
      Add_Item (Menu, "Copy");

      Test_Support.Assert (not Is_Item_Disabled (Menu, 1),
              "item 1 enabled by default");
      Test_Support.Assert (not Is_Item_Disabled (Menu, 2),
              "item 2 enabled by default");

      Set_Item_Disabled (Menu, 1, True);
      Test_Support.Assert (Is_Item_Disabled (Menu, 1),
              "item 1 disabled after set");
      Test_Support.Assert (not Is_Item_Disabled (Menu, 2),
              "item 2 still enabled");

      Set_Item_Disabled (Menu, 1, False);
      Test_Support.Assert (not Is_Item_Disabled (Menu, 1),
              "item 1 re-enabled");
      New_Line;
   end Test_Context_Menu_Disabled_State;

   Undo_Changes : Natural := 0;

   procedure Count_Undo_Change (W : Widget_Handle; Text : String) is
      pragma Unreferenced (W, Text);
   begin
      Undo_Changes := Undo_Changes + 1;
   end Count_Undo_Change;

   procedure Test_Create_History is
      With_Text : constant Text_Editor_Handle := Create_Handle ("foo");
      Empty     : constant Text_Editor_Handle := Create_Handle ("");
   begin
      Put_Line ("Test: the history Create_Handle leaves");
      Connect_Changed (With_Text, Count_Undo_Change'Unrestricted_Access);
      Undo_Changes := 0;
      On_Key_Down (+With_Text, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (With_Text) = "" and then Undo_Changes = 1,
              "one undo takes the initial text back to empty");
      On_Key_Down (+With_Text, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Undo_Changes = 1,
              "and there is nothing before it");

      --  Create_Handle ("") clears the buffer, which is one step
      Connect_Changed (Empty, Count_Undo_Change'Unrestricted_Access);
      Undo_Changes := 0;
      On_Key_Down (+Empty, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      On_Key_Down (+Empty, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Test_Support.Assert (Get_Text (Empty) = "" and then Undo_Changes = 1,
              "an empty editor has the one step its clear made");
   end Test_Create_History;

   --  A log set again shorter, its caret still at the start.
   procedure Test_Offset_Ends_With_The_Text is
      E : constant Text_Editor_Handle := Create_Handle ("");

      procedure Show (Lines : Positive) is
      begin
         Set_Text (E, "");
         Append_Text (E, [1 .. Lines => ASCII.LF]);
         Set_Geometry (+E, (0.0, 0.0, Width => 100.0, Height => 100.0));
         Layout_Tree (+E);
         Build_Items (+E);
      end Show;
   begin
      Put_Line ("Test: the scroll offset ends with the text");
      Show (100);
      Set_Scroll_Offset_Y (+E, 1_000.0);
      Test_Support.Assert (Get_Scroll_Offset_Y (+E) = 1_000.0, "scrolled down");
      Show (20);
      Test_Support.Assert
        (Get_Scroll_Offset_Y (+E) > 0.0
         and then Get_Scroll_Offset_Y (+E) = Get_Scroll_Max_Offset_Y (+E),
         "a shorter text is shown at its end: at" & Get_Scroll_Offset_Y (+E)'Image
         & " of" & Get_Scroll_Max_Offset_Y (+E)'Image);
      New_Line;
   end Test_Offset_Ends_With_The_Text;

begin
   Put_Line ("Text editor test");
   Put_Line ("");

   Test_Append_Text_Basic;
   Test_Append_Text_With_Newlines;
   Test_Append_Text_Preserves_Selection;
   Test_Append_Text_Is_Undoable;
   Test_Append_Text_No_Undo;
   Test_Append_No_Undo_Clears_Redo;
   Test_Read_Only_Default;
   Test_Read_Only_Blocks_Text_Input;
   Test_Read_Only_Blocks_Editing_Keys;
   Test_Read_Only_Allows_Navigation;
   Test_Context_Menu_Disabled_State;
   Test_Create_History;
   Test_Offset_Ends_With_The_Text;

   Test_Support.Finish;
end Text_Editor_Test;
