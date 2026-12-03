pragma Ada_2022;

with Ada.Exceptions;
with Ada.Text_IO; use Ada.Text_IO;
with Test_Support;
with Adi.Core;
with Adi.Widget;          use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Label;
with Adi.Widget.Button;
with Adi.Widget.Button.Switch;
with Adi.Widget.Slider;
with Adi.Widget.Value_Input;
with Adi.Widget.Integer_Value_Input;
with Adi.Image;
with Adi.Animated_Image;
with Adi.RLottie;
with Adi.Widget.Image;
with Adi.Widget.Animated_Image;
with Adi.Widget.RLottie;
with Adi.Widget.Html_View;
with Adi.Widget.Animated_Widget;
with Adi.Widget.Text_Input;
with Adi.Widget.Text_Editor;
with Adi.Widget.Combo_Box;
with Adi.Widget.Dialog;
with Adi.Widget.Stack;
with Adi.Widget.List_Box;
with Adi.SDL.Events;
with Adi.Widget.Window_Bridge;
with Test_Extension_Widgets;

procedure Widget_Handle_Test is

   use type Adi.Widget.Box.Box_Handle;
   use type Adi.Widget.Label.Label_Handle;
   use type Adi.Widget.Button.Button_Handle;

   package Float_Slider is new Adi.Widget.Slider (Float);
   package Float_Input is new Adi.Widget.Value_Input (Float);
   package Int_Input is new Adi.Widget.Integer_Value_Input (Integer);

   type Test_Page is (Page_A, Page_B);
   package Test_Stack is new Adi.Widget.Stack (Test_Page);
   package Test_List_Box is new Adi.Widget.List_Box
     (Adi.Widget.Label.Label_Widget);

   ---------------------------------------------------------------------------
   --  Test: Freshly created widgets have valid handles
   ---------------------------------------------------------------------------

   procedure Test_Create_Handle is
      Btn : constant Button.Button_Handle := Button.Create_Handle ("OK");
      H   : constant Widget_Handle := +Btn;
   begin
      Put_Line ("-- Create handle tests --");
      Test_Support.Assert (Is_Valid (H), "handle from Create should be valid");

      declare
         Lbl : constant Label.Label_Handle := Label.Create_Handle ("Hi");
         H2  : constant Widget_Handle := +Lbl;
      begin
         Test_Support.Assert (Is_Valid (H2), "label handle should be valid");
      end;
   end Test_Create_Handle;

   ---------------------------------------------------------------------------
   --  Test: Null_Handle is invalid
   ---------------------------------------------------------------------------

   procedure Test_Null_Handle is
   begin
      Put_Line ("-- Null_Handle tests --");
      Test_Support.Assert (not Is_Valid (Null_Handle), "Null_Handle should be invalid");
   end Test_Null_Handle;

   ---------------------------------------------------------------------------
   --  Test: Destroy makes handle stale
   ---------------------------------------------------------------------------

   procedure Test_Destroy_Stale is
      Btn : constant Button.Button_Handle := Button.Create_Handle ("X");
      H   : Widget_Handle := +Btn;
   begin
      Put_Line ("-- Destroy/stale tests --");
      Test_Support.Assert (Is_Valid (H), "before destroy: valid");
      Destroy (H);
      Test_Support.Assert (not Is_Valid (H), "after destroy: stale");
   end Test_Destroy_Stale;

   ---------------------------------------------------------------------------
   --  Test: a stale handle degrades rather than raising
   ---------------------------------------------------------------------------

   procedure Test_Stale_Handle_Degrades is
      Lbl    : constant Label.Label_Handle := Label.Create_Handle ("before");
      Kept   : constant Widget_Handle := +Lbl;
      H      : Widget_Handle := Kept;
      Raised : Boolean := False;
   begin
      Put_Line ("-- Stale handle degradation tests --");
      Test_Support.Assert (Label.Get_Text (Lbl) = "before",
                           "the label starts out readable");

      Destroy (H);
      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept), "the copy went stale too");

      --  Procedures no-op.
      Label.Set_Text (Lbl, "after");
      Set_Visible (Kept, True);

      --  Functions answer the value that means "no object".
      Test_Support.Assert (Label.Get_Text (Lbl) = "",
                           "Get_Text of a destroyed label is empty");
      Test_Support.Assert (not Is_Visible (Kept),
                           "Is_Visible of a destroyed widget is False");
      Test_Support.Assert (Get_Id (Kept) = 0,
                           "Get_Id of a destroyed widget is 0");
      Test_Support.Assert (Get_Parent_Handle (Kept) = Null_Handle,
                           "Get_Parent_Handle of a destroyed widget is null");
      Test_Support.Assert (Child_Count (Kept) = 0,
                           "Child_Count of a destroyed widget is 0");
      Test_Support.Assert (not Label.Is_Valid (Lbl),
                           "the typed handle reports itself invalid");

      --  Borrow is the exception: its purpose is a usable pointer.
      begin
         declare
            R : constant Widget_Ref := Borrow (Kept);
            pragma Unreferenced (R);
         begin
            null;
         end;
      exception
         when Constraint_Error => Raised := True;
      end;
      Test_Support.Assert
        (Raised, "Borrow of a stale handle raises Constraint_Error");
   end Test_Stale_Handle_Degrades;

   ---------------------------------------------------------------------------
   --  Test: Destroy under a borrow invalidates at once
   ---------------------------------------------------------------------------

   procedure Test_Destroy_Under_Borrow is
      Lbl  : constant Label.Label_Handle := Label.Create_Handle ("pinned");
      Kept : constant Widget_Handle := +Lbl;
      H    : Widget_Handle := Kept;
   begin
      Put_Line ("-- Destroy under borrow tests --");
      declare
         R : constant Widget_Ref := Borrow (Kept);
      begin
         Test_Support.Assert (Is_Valid (Kept), "valid inside the borrow");
         Destroy (H);
         Test_Support.Assert
           (not Is_Valid (Kept),
            "Destroy under a borrow flips Is_Valid at once");
         Test_Support.Assert (R.Ptr /= null,
                              "the borrowed pointer is still there");
         Test_Support.Assert (Label.Get_Text (Lbl) = "",
                              "but the handle no longer reaches it");
      end;
      --  The pin is gone; the slot is retired.
      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept), "still stale afterwards");
   end Test_Destroy_Under_Borrow;

   ---------------------------------------------------------------------------
   --  Test: Destroy with parent detaches child
   ---------------------------------------------------------------------------

   procedure Test_Destroy_Detaches is
      Root : constant Box.Box_Handle := Box.Create_Handle;
      Btn  : constant Button.Button_Handle := Button.Create_Handle ("Go");
      H    : Widget_Handle := +Btn;
   begin
      Put_Line ("-- Destroy detaches from parent --");
      Add_Child (+Root, H);
      Test_Support.Assert (Child_Count (+Root) = 1, "child added");

      Destroy (H);
      Test_Support.Assert (Child_Count (+Root) = 0,
              "child removed after destroy, got" &
              Child_Count (+Root)'Image);
      Test_Support.Assert (not Is_Valid (H), "destroyed handle is stale");
   end Test_Destroy_Detaches;

   ---------------------------------------------------------------------------
   --  Test: Destroy recursively marks children
   ---------------------------------------------------------------------------

   procedure Test_Destroy_Recursive is
      Root : constant Box.Box_Handle := Box.Create_Handle;
      C1   : constant Label.Label_Handle := Label.Create_Handle ("A");
      C2   : constant Label.Label_Handle := Label.Create_Handle ("B");

      H_Root : Widget_Handle := +Root;
      H_C1   : constant Widget_Handle := +C1;
      H_C2   : constant Widget_Handle := +C2;
   begin
      Put_Line ("-- Destroy recursive tests --");
      Add_Child (H_Root, H_C1);
      Add_Child (H_Root, H_C2);
      Test_Support.Assert (Is_Valid (H_C1), "child1 valid before");
      Test_Support.Assert (Is_Valid (H_C2), "child2 valid before");

      Destroy (H_Root);
      Test_Support.Assert (not Is_Valid (H_Root), "root destroyed");
      Test_Support.Assert (not Is_Valid (H_C1), "child1 destroyed recursively");
      Test_Support.Assert (not Is_Valid (H_C2), "child2 destroyed recursively");
   end Test_Destroy_Recursive;

   ---------------------------------------------------------------------------
   --  Test: Pump drains deferred widget destroys
   ---------------------------------------------------------------------------

   procedure Test_Pump is
      Btn : constant Button.Button_Handle := Button.Create_Handle ("P");
      H   : Widget_Handle := +Btn;
   begin
      Put_Line ("-- Pump tests --");
      Test_Support.Assert (Is_Valid (H), "before destroy: valid");
      Destroy (H);
      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (H), "after destroy+pump: stale");
   end Test_Pump;

   ---------------------------------------------------------------------------
   --  Test: Get_Handle round-trips correctly
   ---------------------------------------------------------------------------

   procedure Test_Get_Handle_Roundtrip is
      Lbl : constant Label.Label_Handle := Label.Create_Handle ("RT");
      H   : constant Widget_Handle := +Lbl;
   begin
      Put_Line ("-- Get_Handle roundtrip tests --");
      Test_Support.Assert (Is_Valid (H), "handle valid");

      declare
         H2 : constant Widget_Handle := +Lbl;
      begin
         Test_Support.Assert (Is_Valid (H2), "second Get_Handle also valid");
      end;
   end Test_Get_Handle_Roundtrip;

   ---------------------------------------------------------------------------
   --  Test: two borrows of one handle reach one widget
   ---------------------------------------------------------------------------

   procedure Test_Borrow_Identity is
      Btn : constant Button.Button_Handle := Button.Create_Handle ("RH");
      H   : constant Widget_Handle := +Btn;
   begin
      Put_Line ("-- Borrow identity tests --");

      declare
         A : constant Widget_Ref := Borrow (H);
         B : constant Widget_Ref := Borrow (+Btn);
      begin
         Test_Support.Assert (A.Ptr /= null, "Borrow of a valid handle");
         Test_Support.Assert (A.Ptr = B.Ptr,
                 "the typed handle and the widened one reach one widget");
      end;
   end Test_Borrow_Identity;

   ---------------------------------------------------------------------------
   --  Test: Create_Handle returns valid handle
   ---------------------------------------------------------------------------

   procedure Test_Create_Handle_Fn is
      H : constant Widget_Handle := Button.To_Widget_Handle
                                          (Button.Create_Handle ("CH"));
   begin
      Put_Line ("-- Create_Handle function tests --");
      Test_Support.Assert (Is_Valid (H), "Create_Handle returns valid handle");

      declare
         R : constant Widget_Ref := Borrow (H);
      begin
         Test_Support.Assert (R.Ptr /= null,
                 "Create_Handle handle borrows to non-null");
      end;
   end Test_Create_Handle_Fn;

   ---------------------------------------------------------------------------
   --  Test: Add_Child with Widget_Handle
   ---------------------------------------------------------------------------

   procedure Test_Add_Child_Handle is
      Root : constant Box.Box_Handle := Box.Create_Handle;
      H    : constant Widget_Handle := Label.To_Widget_Handle
                                          (Label.Create_Handle ("ACH"));
   begin
      Put_Line ("-- Add_Child(handle) tests --");
      Add_Child (+Root, H);
      Test_Support.Assert (Child_Count (+Root) = 1,
              "Add_Child with handle adds child, got" &
              Child_Count (+Root)'Image);
   end Test_Add_Child_Handle;

   ---------------------------------------------------------------------------
   --  Test: Add_Child of a widget that has a parent moves it; one that
   --  would hold itself or an ancestor raises Program_Error
   ---------------------------------------------------------------------------

   procedure Test_Add_Child_Moves is
      P1 : constant Widget_Handle := +Box.Create_Handle;
      P2 : constant Widget_Handle := +Box.Create_Handle;
      A  : constant Widget_Handle := +Box.Create_Handle;
      B  : constant Widget_Handle := +Box.Create_Handle;
      C  : Widget_Handle := +Box.Create_Handle;
      Raised : Boolean;
   begin
      Put_Line ("-- Add_Child moves a child from its parent --");
      Add_Child (P1, C);
      Add_Child (P2, C);
      Test_Support.Assert (Child_Count (P1) = 0 and then Child_Count (P2) = 1
                           and then Get_Parent_Handle (C) = P2,
                           "the child left its first parent");
      Box.Add_Child (Box.Try_As_Box (P1), C);
      Test_Support.Assert (Child_Count (P1) = 1 and then Child_Count (P2) = 0
                           and then Get_Parent_Handle (C) = P1,
                           "and the typed overload moves it back");
      Add_Child (P1, C);
      Test_Support.Assert (Child_Count (P1) = 1,
                           "adding it to the parent it has keeps one entry");

      Add_Child (P2, A);
      Add_Child (P2, B);
      Add_Child (P2, A);
      Test_Support.Assert (Child_Count (P2) = 2
                           and then Get_Child_Handle (P2, 1) = B
                           and then Get_Child_Handle (P2, 2) = A,
                           "and goes last");

      --  The parent left behind holds no pointer to it.
      Destroy (C);
      Pump_Widget_Store;
      Mark_Dirty (P1);
      Update (P1);
      Test_Support.Assert (Child_Count (P1) = 0,
                           "destroying the moved child leaves both parents"
                           & " without it");

      Add_Child (A, B);
      Raised := False;
      begin
         Add_Child (B, P2);
      exception
         when Program_Error =>
            Raised := True;
      end;
      Test_Support.Assert (Raised and then Get_Parent_Handle (P2) = Null_Handle
                           and then Child_Count (B) = 0,
                           "a widget under its own child raises, the tree kept");
      Raised := False;
      begin
         Add_Child (A, A);
      exception
         when Program_Error =>
            Raised := True;
      end;
      Test_Support.Assert (Raised and then Get_Parent_Handle (A) = P2,
                           "and so does a widget under itself");
   end Test_Add_Child_Moves;

   ---------------------------------------------------------------------------
   --  Test: Set_Parent through handles
   ---------------------------------------------------------------------------

   procedure Test_Set_Parent_Handle is
      P1 : constant Widget_Handle := +Box.Create_Handle;
      P2 : constant Widget_Handle := +Box.Create_Handle;
      C  : constant Widget_Handle := +Box.Create_Handle;
   begin
      Put_Line ("-- Set_Parent(handle, handle) --");
      Set_Parent (C, P1);
      Test_Support.Assert (Get_Parent_Handle (C) = P1 and then Child_Count (P1) = 1,
                           "Set_Parent puts the widget under the parent");
      Set_Parent (C, P2);
      Test_Support.Assert (Get_Parent_Handle (C) = P2 and then Child_Count (P1) = 0
                           and then Child_Count (P2) = 1,
                           "and moves it to another");
      Set_Parent (C, Null_Handle);
      Test_Support.Assert (Get_Parent_Handle (C) = Null_Handle
                           and then Child_Count (P2) = 0,
                           "and takes it out with no parent");
   exception
      when E : others =>
         Test_Support.Assert (False, "Set_Parent(handle, handle) raised "
                              & Ada.Exceptions.Exception_Information (E));
   end Test_Set_Parent_Handle;

   ---------------------------------------------------------------------------
   --  Test: Add_Child with Null_Handle is a no-op
   ---------------------------------------------------------------------------

   procedure Test_Add_Child_Null_Handle is
      Root : constant Box.Box_Handle := Box.Create_Handle;
   begin
      Put_Line ("-- Add_Child(Null_Handle) tests --");
      Add_Child (+Root, Null_Handle);
      Test_Support.Assert (Child_Count (+Root) = 0,
              "Add_Child with Null_Handle is no-op, got" &
              Child_Count (+Root)'Image);
   end Test_Add_Child_Null_Handle;

   ---------------------------------------------------------------------------
   --  Test: Label_Handle typed create and methods
   ---------------------------------------------------------------------------

   procedure Test_Label_Handle is
      H : constant Label.Label_Handle := Label.Create_Handle ("Typed");
      W : constant Widget_Handle := Label.To_Widget_Handle (H);
   begin
      Put_Line ("-- Label_Handle tests --");
      Test_Support.Assert (Label.Is_Valid (H), "Label_Handle should be valid");
      Test_Support.Assert (Is_Valid (W), "To_Widget_Handle should be valid");

      Test_Support.Assert (Label.Get_Text (H) = "Typed",
              "Get_Text via handle should return initial text");
      Label.Set_Text (H, "Changed");
      Test_Support.Assert (Label.Get_Text (H) = "Changed",
              "Get_Text via handle should return updated text");

      declare
         H2 : constant Label.Label_Handle := Label.Try_As_Label (W);
      begin
         Test_Support.Assert (Label.Is_Valid (H2),
                 "Try_As_Label on label handle should succeed");
         Test_Support.Assert (Label.Get_Text (H2) = "Changed",
                 "Try_As_Label roundtrip preserves identity");
      end;

      Test_Support.Assert (not Label.Is_Valid (Label.Null_Label_Handle),
              "Null_Label_Handle should be invalid");
   end Test_Label_Handle;

   ---------------------------------------------------------------------------
   --  Test: Button_Handle typed create and methods
   ---------------------------------------------------------------------------

   procedure On_Test_Click (W : Widget_Handle) is
      pragma Unreferenced (W);
   begin
      null;
   end On_Test_Click;

   procedure Test_Button_Handle is
      H : constant Button.Button_Handle := Button.Create_Handle ("Click Me");
      W : constant Widget_Handle := Button.To_Widget_Handle (H);
   begin
      Put_Line ("-- Button_Handle tests --");
      Test_Support.Assert (Button.Is_Valid (H), "Button_Handle should be valid");
      Test_Support.Assert (Is_Valid (W), "To_Widget_Handle should be valid");

      Button.Set_Toggleable (H);
      Button.Set_Toggled (H, True);

      --  Connect_Clicked via handle (function form returns connection id)
      declare
         Id : constant Button.Click_Signals.Connection_Id :=
           Button.Connect_Clicked (H, On_Test_Click'Unrestricted_Access);
         pragma Unreferenced (Id);
      begin
         Test_Support.Assert (True, "Connect_Clicked via handle compiled and ran");
      end;

      declare
         H2 : constant Button.Button_Handle := Button.Try_As_Button (W);
      begin
         Test_Support.Assert (Button.Is_Valid (H2),
                 "Try_As_Button on button handle should succeed");
      end;
   end Test_Button_Handle;

   ---------------------------------------------------------------------------
   --  Test: Box_Handle typed create and Add_Child
   ---------------------------------------------------------------------------

   procedure Test_Box_Handle is
      H  : constant Box.Box_Handle := Box.Create_Handle;
      WH : constant Widget_Handle := Box.To_Widget_Handle (H);
      Ch : constant Widget_Handle :=
        Label.To_Widget_Handle (Label.Create_Handle ("child"));
   begin
      Put_Line ("-- Box_Handle tests --");
      Test_Support.Assert (Box.Is_Valid (H), "Box_Handle should be valid");
      Test_Support.Assert (Is_Valid (WH), "To_Widget_Handle should be valid");

      Box.Add_Child (H, Ch);
      Test_Support.Assert (Is_Valid (WH) and then Child_Count (WH) = 1,
              "Add_Child via Box_Handle should add child");

      declare
         H2 : constant Box.Box_Handle := Box.Try_As_Box (WH);
      begin
         Test_Support.Assert (Box.Is_Valid (H2),
                 "Try_As_Box on box handle should succeed");
      end;
   end Test_Box_Handle;

   ---------------------------------------------------------------------------
   --  Test: Try_As_Foo on wrong type returns null handle
   ---------------------------------------------------------------------------

   procedure Test_Try_As_Wrong_Type is
      LH : constant Label.Label_Handle := Label.Create_Handle ("lbl");
      WH : constant Widget_Handle := Label.To_Widget_Handle (LH);

      BH : constant Button.Button_Handle := Button.Try_As_Button (WH);
   begin
      Put_Line ("-- Try_As wrong type tests --");
      Test_Support.Assert (not Button.Is_Valid (BH),
              "Try_As_Button on Label should return null handle");

      declare
         XH : constant Box.Box_Handle := Box.Try_As_Box (WH);
      begin
         Test_Support.Assert (not Box.Is_Valid (XH),
                 "Try_As_Box on Label should return null handle");
      end;

      declare
         BtnH : constant Button.Button_Handle := Button.Create_Handle ("b");
         BtnW : constant Widget_Handle := Button.To_Widget_Handle (BtnH);
         LH2  : constant Label.Label_Handle := Label.Try_As_Label (BtnW);
      begin
         --  Button inherits from Label, so Try_As_Label should succeed!
         Test_Support.Assert (Label.Is_Valid (LH2),
                 "Try_As_Label on Button should succeed (Button is a Label)");
      end;
   end Test_Try_As_Wrong_Type;

   ---------------------------------------------------------------------------
   --  Test: Slider_Handle typed create and methods
   ---------------------------------------------------------------------------

   procedure On_Slider_Changed (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (W, Value);
   begin
      null;
   end On_Slider_Changed;

   procedure Test_Slider_Handle is
      H  : constant Float_Slider.Slider_Handle :=
        Float_Slider.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
      WH : constant Widget_Handle := Float_Slider.To_Widget_Handle (H);
   begin
      Put_Line ("-- Slider_Handle tests --");
      Test_Support.Assert (Float_Slider.Is_Valid (H), "Slider_Handle should be valid");
      Test_Support.Assert (Is_Valid (WH), "To_Widget_Handle should be valid");

      Test_Support.Assert (Float_Slider.Get_Value (H) = 50.0,
              "Get_Value via handle should return initial value");
      Float_Slider.Set_Value (H, 75.0);
      Test_Support.Assert (Float_Slider.Get_Value (H) = 75.0,
              "Get_Value via handle should return updated value");

      declare
         Id : constant Float_Slider.Value_Changed_Connection_Id :=
           Float_Slider.Connect_Changed
             (H, On_Slider_Changed'Unrestricted_Access);
         pragma Unreferenced (Id);
      begin
         Test_Support.Assert (True, "Connect_Changed via handle compiled and ran");
      end;

      declare
         H2 : constant Float_Slider.Slider_Handle :=
           Float_Slider.Try_As_Slider (WH);
      begin
         Test_Support.Assert (Float_Slider.Is_Valid (H2),
                 "Try_As_Slider on slider handle should succeed");
         Test_Support.Assert (Float_Slider.Get_Value (H2) = 75.0,
                 "Try_As_Slider roundtrip preserves identity");
      end;

      declare
         LH : constant Label.Label_Handle := Label.Create_Handle ("nope");
         LW : constant Widget_Handle := Label.To_Widget_Handle (LH);
         SH : constant Float_Slider.Slider_Handle :=
           Float_Slider.Try_As_Slider (LW);
      begin
         Test_Support.Assert (not Float_Slider.Is_Valid (SH),
                 "Try_As_Slider on Label should return null handle");
      end;

      Test_Support.Assert (not Float_Slider.Is_Valid (Float_Slider.Null_Slider_Handle),
              "Null_Slider_Handle should be invalid");
   end Test_Slider_Handle;

   ---------------------------------------------------------------------------
   --  Test: "+" operator returns valid Widget_Handle for all typed handles
   ---------------------------------------------------------------------------

   procedure Test_Plus_Operator is
      use type Adi.Widget.Box.Box_Handle;
      use type Adi.Widget.Label.Label_Handle;
      use type Adi.Widget.Button.Button_Handle;
      use type Float_Slider.Slider_Handle;
      use type Float_Input.Value_Input_Handle;

      BxH : constant Adi.Widget.Box.Box_Handle := Box.Create_Handle;
      LbH : constant Adi.Widget.Label.Label_Handle :=
        Label.Create_Handle ("plus");
      BtH : constant Adi.Widget.Button.Button_Handle :=
        Button.Create_Handle ("plus");
      SlH : constant Float_Slider.Slider_Handle :=
        Float_Slider.Create_Handle (Min => 0.0, Max => 1.0, Value => 0.5);
      ViH : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 1.0, Value => 0.5);
   begin
      Put_Line ("-- Plus operator tests --");
      Test_Support.Assert (Is_Valid (+BxH), """+""(Box_Handle) returns valid Widget_Handle");
      Test_Support.Assert (Is_Valid (+LbH),
              """+""(Label_Handle) returns valid Widget_Handle");
      Test_Support.Assert (Is_Valid (+BtH),
              """+""(Button_Handle) returns valid Widget_Handle");
      Test_Support.Assert (Is_Valid (+SlH),
              """+""(Slider_Handle) returns valid Widget_Handle");
      Test_Support.Assert (Is_Valid (+ViH),
              """+""(Value_Input_Handle) returns valid Widget_Handle");
   end Test_Plus_Operator;

   ---------------------------------------------------------------------------
   --  Test: Full Slider handle overloads
   ---------------------------------------------------------------------------

   procedure Test_Slider_Full_Overloads is
      H : constant Float_Slider.Slider_Handle :=
        Float_Slider.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
   begin
      Put_Line ("-- Slider full overloads tests --");

      Float_Slider.Set_Step (H, 5.0);
      Test_Support.Assert (Float_Slider.Get_Step (H) = 5.0,
              "Slider Set_Step/Get_Step via handle");

      Float_Slider.Set_Range (H, 10.0, 200.0);
      Test_Support.Assert (Float_Slider.Get_Min (H) = 10.0,
              "Slider Get_Min via handle after Set_Range");
      Test_Support.Assert (Float_Slider.Get_Max (H) = 200.0,
              "Slider Get_Max via handle after Set_Range");

      Test_Support.Assert (Float_Slider.Get_Value (H) >= 10.0
              and then Float_Slider.Get_Value (H) <= 200.0,
              "Slider value clamped after Set_Range");

      --  Disconnect_Changed
      declare
         Id : constant Float_Slider.Value_Changed_Connection_Id :=
           Float_Slider.Connect_Changed
             (H, On_Slider_Changed'Unrestricted_Access);
      begin
         Float_Slider.Disconnect_Changed (H, Id);
         Test_Support.Assert (True, "Disconnect_Changed via handle");
      end;
   end Test_Slider_Full_Overloads;

   ---------------------------------------------------------------------------
   --  Test: Full Button handle overloads
   ---------------------------------------------------------------------------

   procedure On_Test_Toggle (W : Widget_Handle; Toggled : Boolean) is
      pragma Unreferenced (W, Toggled);
   begin
      null;
   end On_Test_Toggle;

   procedure Test_Button_Full_Overloads is
      H : constant Button.Button_Handle := Button.Create_Handle ("Btn");
   begin
      Put_Line ("-- Button full overloads tests --");

      Test_Support.Assert (not Button.Is_Toggleable (H),
              "Button not toggleable initially");

      Button.Set_Toggleable (H);
      Test_Support.Assert (Button.Is_Toggleable (H),
              "Button toggleable after Set_Toggleable");

      Test_Support.Assert (not Button.Is_Toggled (H),
              "Button not toggled initially");

      Button.Set_Toggled (H, True);
      Test_Support.Assert (Button.Is_Toggled (H),
              "Button toggled after Set_Toggled(True)");

      Button.Set_Text (H, "NewText");
      Test_Support.Assert (Button.Get_Text (H) = "NewText",
              "Button Set_Text/Get_Text via handle");

      declare
         Id : constant Button.Toggle_Signals.Connection_Id :=
           Button.Connect_Toggled
             (H, On_Test_Toggle'Unrestricted_Access);
      begin
         Button.Disconnect_Toggled (H, Id);
         Test_Support.Assert (True, "Connect/Disconnect_Toggled via handle");
      end;

      --  Disconnect_Clicked
      declare
         Id : constant Button.Click_Signals.Connection_Id :=
           Button.Connect_Clicked
             (H, On_Test_Click'Unrestricted_Access);
      begin
         Button.Disconnect_Clicked (H, Id);
         Test_Support.Assert (True, "Connect/Disconnect_Clicked via handle");
      end;
   end Test_Button_Full_Overloads;

   ---------------------------------------------------------------------------
   --  Test: Value_Input_Handle (float)
   ---------------------------------------------------------------------------

   procedure On_Float_Input_Changed (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (W, Value);
   begin
      null;
   end On_Float_Input_Changed;

   procedure Test_Value_Input_Handle is
      H : constant Float_Input.Value_Input_Handle :=
        Float_Input.Create_Handle (Min => 0.0, Max => 100.0, Value => 42.0);
   begin
      Put_Line ("-- Value_Input_Handle tests --");
      Test_Support.Assert (Float_Input.Is_Valid (H),
              "Value_Input_Handle should be valid");

      Test_Support.Assert (Float_Input.Get_Value (H) = 42.0,
              "Get_Value via handle should return initial value");
      Float_Input.Set_Value (H, 77.0);
      Test_Support.Assert (Float_Input.Get_Value (H) = 77.0,
              "Get_Value via handle should return updated value");

      Float_Input.Set_Step (H, 0.5);
      Test_Support.Assert (Float_Input.Get_Step (H) = 0.5,
              "Set_Step/Get_Step via handle");

      Float_Input.Set_Range (H, 10.0, 50.0);
      Test_Support.Assert (Float_Input.Get_Min (H) = 10.0,
              "Get_Min via handle after Set_Range");
      Test_Support.Assert (Float_Input.Get_Max (H) = 50.0,
              "Get_Max via handle after Set_Range");

      Test_Support.Assert (Float_Input.Get_Value (H) <= 50.0,
              "Value clamped after Set_Range");

      declare
         Id : constant Float_Input.Value_Changed_Connection_Id :=
           Float_Input.Connect_Value_Changed
             (H, On_Float_Input_Changed'Unrestricted_Access);
      begin
         Float_Input.Disconnect_Value_Changed (H, Id);
         Test_Support.Assert (True, "Connect/Disconnect_Value_Changed via handle");
      end;

      declare
         WH : constant Widget_Handle := Float_Input.To_Widget_Handle (H);
         H2 : constant Float_Input.Value_Input_Handle :=
           Float_Input.Try_As_Value_Input (WH);
      begin
         Test_Support.Assert (Float_Input.Is_Valid (H2),
                 "Try_As_Value_Input roundtrip should succeed");
      end;

      Test_Support.Assert (not Float_Input.Is_Valid (Float_Input.Null_Value_Input_Handle),
              "Null_Value_Input_Handle should be invalid");
   end Test_Value_Input_Handle;

   ---------------------------------------------------------------------------
   --  Test: Integer Value_Input_Handle
   ---------------------------------------------------------------------------

   procedure On_Int_Input_Changed (W : Widget_Handle; Value : Integer) is
      pragma Unreferenced (W, Value);
   begin
      null;
   end On_Int_Input_Changed;

   procedure Test_Integer_Value_Input_Handle is
      H : constant Int_Input.Value_Input_Handle :=
        Int_Input.Create_Handle (Min => 0, Max => 255, Value => 128);
   begin
      Put_Line ("-- Integer Value_Input_Handle tests --");
      Test_Support.Assert (Int_Input.Is_Valid (H),
              "Int Value_Input_Handle should be valid");

      Test_Support.Assert (Int_Input.Get_Value (H) = 128,
              "Int Get_Value via handle");
      Int_Input.Set_Value (H, 200);
      Test_Support.Assert (Int_Input.Get_Value (H) = 200,
              "Int Get_Value via handle after set");

      Int_Input.Set_Step (H, 5);
      Test_Support.Assert (Int_Input.Get_Step (H) = 5,
              "Int Set_Step/Get_Step via handle");

      declare
         Id : constant Int_Input.Value_Changed_Connection_Id :=
           Int_Input.Connect_Value_Changed
             (H, On_Int_Input_Changed'Unrestricted_Access);
      begin
         Int_Input.Disconnect_Value_Changed (H, Id);
         Test_Support.Assert (True, "Int Connect/Disconnect_Value_Changed via handle");
      end;
   end Test_Integer_Value_Input_Handle;

   ---------------------------------------------------------------------------
   --  Test: Image_Handle
   ---------------------------------------------------------------------------

   procedure Test_Image_Handle is
      use Adi.Widget.Image;
      H  : constant Image_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Image_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Image_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "Image To_Widget_Handle valid");

      declare
         H2 : constant Image_Handle := Try_As_Image (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Image roundtrip succeeds");
      end;

      Test_Support.Assert (Adi.Widget.Is_Valid (+H),
              """+""(Image_Handle) returns valid Widget_Handle");

      declare
         use type Adi.Image.Image_Handle;
      begin
         Test_Support.Assert (Get_Image (H) = Adi.Image.Null_Image_Handle, "Image initially null");
      end;

      Test_Support.Assert (not Is_Valid (Null_Image_Handle),
              "null should be invalid");
   end Test_Image_Handle;

   ---------------------------------------------------------------------------
   --  Test: Animated_Image_Handle
   ---------------------------------------------------------------------------

   procedure Test_Animated_Image_Handle is
      use Adi.Widget.Animated_Image;
      H  : constant Animated_Image_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Animated_Image_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Animated_Image_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "AI To_Widget_Handle valid");

      declare
         H2 : constant Animated_Image_Handle :=
           Try_As_Animated_Image (WH);
      begin
         Test_Support.Assert (Is_Valid (H2),
                 "Try_As_Animated_Image roundtrip succeeds");
      end;

      Test_Support.Assert (Adi.Widget.Is_Valid (+H),
              """+""(Animated_Image_Handle) returns valid Widget_Handle");

      Test_Support.Assert (not Is_Playing (H), "AI not playing initially");
      Test_Support.Assert (not Is_Looping (H), "AI not looping without animation");

      declare
         use type Adi.Animated_Image.Animation_Handle;
      begin
         Test_Support.Assert
           (Get_Animation (H) = Adi.Animated_Image.Null_Animation_Handle,
            "AI animation initially null");
      end;

      Test_Support.Assert (not Is_Valid (Null_Animated_Image_Handle),
              "Null_Animated_Image_Handle should be invalid");
   end Test_Animated_Image_Handle;

   ---------------------------------------------------------------------------
   --  Test: RLottie_Handle
   ---------------------------------------------------------------------------

   procedure Test_RLottie_Handle is
      use Adi.Widget.RLottie;
      H  : constant RLottie_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- RLottie_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "RLottie_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "RL To_Widget_Handle valid");

      declare
         H2 : constant RLottie_Handle := Try_As_RLottie (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_RLottie roundtrip succeeds");
      end;

      Test_Support.Assert (Adi.Widget.Is_Valid (+H),
              """+""(RLottie_Handle) returns valid Widget_Handle");

      Test_Support.Assert (not Is_Playing (H), "RL not playing initially");

      Test_Support.Assert (Is_Looping (H), "RL looping by default");

      Set_Looping (H, False);
      Test_Support.Assert (not Is_Looping (H), "RL not looping after Set_Looping(False)");

      declare
         use type Adi.RLottie.Animation_Handle;
      begin
         Test_Support.Assert (Get_Animation (H) = Adi.RLottie.Null_Animation_Handle,
            "RL animation initially null");
      end;

      Test_Support.Assert (not Is_Valid (Null_RLottie_Handle),
              "Null_RLottie_Handle should be invalid");
   end Test_RLottie_Handle;

   ---------------------------------------------------------------------------
   --  Test: Html_View_Handle
   ---------------------------------------------------------------------------

   procedure Test_Html_View_Handle is
      use Adi.Widget.Html_View;
      H  : constant Html_View_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Html_View_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Html_View_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "HV To_Widget_Handle valid");

      declare
         H2 : constant Html_View_Handle := Try_As_Html_View (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Html_View roundtrip succeeds");
      end;

      Test_Support.Assert (Adi.Widget.Is_Valid (+H),
              """+""(Html_View_Handle) returns valid Widget_Handle");

      Test_Support.Assert (Get_HTML (H) = "", "HV initially empty HTML");
      Set_HTML (H, "<p>Hello</p>");
      Test_Support.Assert (Get_HTML (H) = "<p>Hello</p>", "HV Set/Get_HTML");

      --  Clear
      Clear (H);
      Test_Support.Assert (Get_HTML (H) = "", "HV empty after Clear");

      declare
         use type Adi.Core.Pixel_Type;
      begin
         Test_Support.Assert (Get_Content_Scale (H) = 1.0,
                 "HV default content scale 1.0");
         Set_Content_Scale (H, 2.0);
         Test_Support.Assert (Get_Content_Scale (H) = 2.0, "HV Set/Get_Content_Scale");
      end;

      Test_Support.Assert (Get_Default_Stylesheet (H) = "",
              "HV default stylesheet initially empty");
      Set_Default_Stylesheet_String (H, "body { color: red; }");
      Test_Support.Assert (Get_Default_Stylesheet (H) = "body { color: red; }",
              "HV Set/Get default stylesheet string");

      Test_Support.Assert (not Is_Valid (Null_Html_View_Handle),
              "Null_Html_View_Handle should be invalid");
   end Test_Html_View_Handle;

   ---------------------------------------------------------------------------
   --  Test: Animated_Widget_Handle
   ---------------------------------------------------------------------------

   procedure Test_Animated_Widget_Handle is
      use Adi.Widget.Animated_Widget;
      H  : constant Animated_Widget_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Animated_Widget_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Animated_Widget_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "AW To_Widget_Handle valid");

      declare
         H2 : constant Animated_Widget_Handle := Try_As_Animated_Widget (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Animated_Widget roundtrip succeeds");
      end;

      Test_Support.Assert (not Is_Playing (H), "Not playing initially");

      Test_Support.Assert (not Is_Valid (Null_Animated_Widget_Handle),
              "Null_Animated_Widget_Handle should be invalid");
   end Test_Animated_Widget_Handle;

   ---------------------------------------------------------------------------
   --  Test: Switch_Handle
   ---------------------------------------------------------------------------

   procedure Test_Switch_Handle is
      use Adi.Widget.Button.Switch;
      H  : constant Switch_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Switch_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Switch_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "Switch To_Widget_Handle valid");

      declare
         H2 : constant Switch_Handle := Try_As_Switch (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Switch roundtrip succeeds");
      end;

      Test_Support.Assert (not Is_Checked (H), "Switch not checked initially");
      Set_Checked (H, True);
      Test_Support.Assert (Is_Checked (H), "Switch checked after Set_Checked(True)");

      --  Is_Toggleable
      Test_Support.Assert (Is_Toggleable (H), "Switch should be toggleable");

      Test_Support.Assert (not Is_Valid (Null_Switch_Handle),
              "Null_Switch_Handle should be invalid");
   end Test_Switch_Handle;

   ---------------------------------------------------------------------------
   --  Test: Text_Input_Handle
   ---------------------------------------------------------------------------

   procedure Test_Text_Input_Handle is
      use Adi.Widget.Text_Input;
      H  : constant Text_Input_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Text_Input_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Text_Input_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "TI To_Widget_Handle valid");

      declare
         H2 : constant Text_Input_Handle := Try_As_Text_Input (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Text_Input roundtrip succeeds");
      end;

      Test_Support.Assert (Get_Text (H) = "", "Text_Input initially empty");
      Set_Text (H, "Hello");
      Test_Support.Assert (Get_Text (H) = "Hello", "Text_Input Set/Get_Text");

      Test_Support.Assert (not Is_Valid (Null_Text_Input_Handle),
              "Null_Text_Input_Handle should be invalid");
   end Test_Text_Input_Handle;

   ---------------------------------------------------------------------------
   --  Test: Text_Editor_Handle
   ---------------------------------------------------------------------------

   procedure Test_Text_Editor_Handle is
      use Adi.Widget.Text_Editor;
      H  : constant Text_Editor_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Text_Editor_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Text_Editor_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "TE To_Widget_Handle valid");

      declare
         H2 : constant Text_Editor_Handle := Try_As_Text_Editor (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Text_Editor roundtrip succeeds");
      end;

      Set_Text (H, "Line1");
      Test_Support.Assert (Get_Text (H) = "Line1", "Text_Editor Set/Get_Text");

      --  Append_Text
      Append_Text (H, " more");
      Test_Support.Assert (Get_Text (H) = "Line1 more", "Text_Editor Append_Text");

      Test_Support.Assert (not Is_Read_Only (H), "Not read-only initially");
      Set_Read_Only (H, True);
      Test_Support.Assert (Is_Read_Only (H), "Read-only after Set_Read_Only(True)");

      Test_Support.Assert (not Is_Valid (Null_Text_Editor_Handle),
              "Null_Text_Editor_Handle should be invalid");
   end Test_Text_Editor_Handle;

   ---------------------------------------------------------------------------
   --  Test: Combo_Box_Handle
   ---------------------------------------------------------------------------

   procedure Test_Combo_Box_Handle is
      use Adi.Widget.Combo_Box;
      H  : constant Combo_Box_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Combo_Box_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Combo_Box_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "CB To_Widget_Handle valid");

      declare
         H2 : constant Combo_Box_Handle := Try_As_Combo_Box (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Combo_Box roundtrip succeeds");
      end;

      Test_Support.Assert (Option_Count (H) = 0, "Combo_Box initially empty");
      Add_Item (H, "Apple");
      Add_Item (H, "Banana");
      Test_Support.Assert (Option_Count (H) = 2, "Option_Count after 2 adds");
      Test_Support.Assert (Get_Selected_Index (H) = 1, "First item auto-selected");
      Test_Support.Assert (Get_Selected_Text (H) = "Apple", "Selected text is Apple");

      --  Set_Selected_Index
      Set_Selected_Index (H, 2);
      Test_Support.Assert (Get_Selected_Index (H) = 2, "Selected index after set");
      Test_Support.Assert (Get_Selected_Text (H) = "Banana", "Selected text is Banana");

      --  Clear_Items
      Clear_Items (H);
      Test_Support.Assert (Option_Count (H) = 0, "Option_Count after clear");

      --  Is_Open
      Test_Support.Assert (not Is_Open (H), "Combo_Box not open initially");

      Test_Support.Assert (not Is_Valid (Null_Combo_Box_Handle),
              "Null_Combo_Box_Handle should be invalid");
   end Test_Combo_Box_Handle;

   ---------------------------------------------------------------------------
   --  Test: Dialog_Handle
   ---------------------------------------------------------------------------

   procedure Test_Dialog_Handle is
      use Adi.Widget.Dialog;
      H  : constant Dialog_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Dialog_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Dialog_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "Dlg To_Widget_Handle valid");

      declare
         H2 : constant Dialog_Handle := Try_As_Dialog (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Dialog roundtrip succeeds");
      end;

      Set_Title (H, "Test Dialog");
      Set_Message (H, "Are you sure?");

      declare
         Idx : constant Positive := Add_Button (H, "OK");
      begin
         Test_Support.Assert (Idx = 1, "Add_Button returns 1 for first button");
      end;
      Add_Button (H, "Cancel");

      --  Get_Button_Handle
      declare
         Btn : constant Button.Button_Handle := Get_Button_Handle (H, 1);
      begin
         Test_Support.Assert (Button.Is_Valid (Btn), "Get_Button_Handle(1) returns valid");
      end;

      Test_Support.Assert (not Is_Shown (H), "Dialog not shown initially");

      --  Clear_Buttons
      Clear_Buttons (H);
      declare
         Btn : constant Button.Button_Handle := Get_Button_Handle (H, 1);
      begin
         Test_Support.Assert (not Button.Is_Valid (Btn),
                 "Get_Button_Handle(1) invalid after Clear_Buttons");
      end;

      Set_OK_Button (H);
      Set_OK_Cancel (H);
      Set_Yes_No (H);
      Set_Yes_No_Cancel (H);

      Set_Dismiss_On_Backdrop (H, False);
      Set_Dismiss_On_Escape (H, False);

      Test_Support.Assert (not Is_Valid (Null_Dialog_Handle),
              "Null_Dialog_Handle should be invalid");
   end Test_Dialog_Handle;

   ---------------------------------------------------------------------------
   --  Test: Stack_Handle (generic)
   ---------------------------------------------------------------------------

   procedure Test_Stack_Handle is
      use Test_Stack;
      H  : constant Stack_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Stack_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "Stack_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "Stack To_Widget_Handle valid");

      declare
         H2 : constant Stack_Handle := Try_As_Stack (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_Stack roundtrip succeeds");
      end;

      declare
         PA : constant Label.Label_Handle := Label.Create_Handle ("PageA");
         PB : constant Label.Label_Handle := Label.Create_Handle ("PageB");
      begin
         Add_Page (H, Page_A, Label."+" (PA));
         Add_Page (H, Page_B, Label."+" (PB));
      end;

      --  Get_Active
      Test_Support.Assert (Get_Active (H) = Page_A, "First page is active");

      --  Set_Active
      Set_Active (H, Page_B);
      Test_Support.Assert (Get_Active (H) = Page_B, "Page_B active after set");

      Test_Support.Assert (Adi.Widget.Is_Valid (Get_Active_Widget_Handle (H)),
              "Active widget handle valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (Get_Page_Handle (H, Page_A)),
              "Page_A handle valid");

      Test_Support.Assert (not Is_Valid (Null_Stack_Handle),
              "Null_Stack_Handle should be invalid");

      --  A page that leaves the stack is no longer one.
      declare
         Other : constant Widget_Handle := +Box.Create_Handle;
         PA    : Widget_Handle := Get_Page_Handle (H, Page_A);
      begin
         Add_Child (Other, PA);
         Test_Support.Assert (Get_Page_Handle (H, Page_A) = Null_Handle
                              and then Child_Count (WH) = 1,
                              "a page moved to another parent leaves the stack");
         Set_Active (H, Page_A);
         Test_Support.Assert (Get_Active (H) = Page_B,
                              "and cannot be made active");
         Destroy (PA);
         declare
            PB : Widget_Handle := Get_Page_Handle (H, Page_B);
         begin
            Destroy (PB);
         end;
         Pump_Widget_Store;
         Test_Support.Assert (Get_Active_Widget_Handle (H) = Null_Handle
                              and then Get_Page_Handle (H, Page_B) = Null_Handle,
                              "a destroyed page is gone from the stack");
         Set_Active (H, Page_A);
         Set_Active (H, Page_B);
         Test_Support.Assert (Get_Active (H) = Page_B,
                              "switching to destroyed pages does nothing");
      end;
   end Test_Stack_Handle;

   --  A page has one id; the page shown stays shown.
   Page_Changes : Natural := 0;

   procedure Count_Page_Change (Id : Test_Page) is
      pragma Unreferenced (Id);
   begin
      Page_Changes := Page_Changes + 1;
   end Count_Page_Change;

   procedure Test_Stack_Page_Ids is
      use Test_Stack;
      S : constant Stack_Handle := Create_Handle;
      A : Widget_Handle := +Box.Create_Handle;
      B : constant Widget_Handle := +Box.Create_Handle;
      C : constant Widget_Handle := +Box.Create_Handle;
   begin
      Put_Line ("-- Stack: a page added again, replaced, gone --");
      Page_Changes := 0;
      Connect_Changed (S, Count_Page_Change'Unrestricted_Access);
      Add_Page (S, Page_A, A);
      Test_Support.Assert (Page_Changes = 1, "the first page shown is announced");
      Add_Page (S, Page_B, B);
      Add_Page (S, Page_B, A);
      Test_Support.Assert (Get_Active (S) = Page_B
                           and then Get_Active_Widget_Handle (S) = A
                           and then Has_Flag (A, Visible)
                           and then not Has_Flag (B, Visible)
                           and then Get_Page_Handle (S, Page_A) = Null_Handle
                           and then Child_Count (+S) = 2,
                           "the shown page added under another id stays shown"
                           & " there, the page it replaced hidden");
      Add_Page (S, Page_A, C);
      Test_Support.Assert (Get_Active (S) = Page_B and then not Has_Flag (C, Visible),
                           "a page added under another id is hidden");
      Destroy (A);
      Test_Support.Assert (Get_Active (S) = Page_B
                           and then Get_Active_Widget_Handle (S) = Null_Handle,
                           "the shown page gone: the id stays, nothing shown");
      Add_Page (S, Page_B, B);
      Test_Support.Assert (Get_Active_Widget_Handle (S) = B and then Has_Flag (B, Visible),
                           "and the next page added is shown");
      Test_Support.Assert (Page_Changes = 3,
                           "each change of the page shown or its id announced:"
                           & Page_Changes'Image);

      --  The shown page taken out and put back is an ordinary child.
      declare
         Other : constant Widget_Handle := +Box.Create_Handle;
      begin
         Add_Child (Other, B);
         Add_Child (+S, B);
         Set_Geometry (+S, (0.0, 0.0, 100.0, 100.0));
         Layout (+S);
         Test_Support.Assert (Get_Page_Handle (S, Page_B) = Null_Handle
                              and then Get_Active_Widget_Handle (S) = Null_Handle
                              and then not Has_Flag (B, Visible),
                              "a page put back with Add_Child has no id and is"
                              & " hidden");
      end;
   end Test_Stack_Page_Ids;

   ---------------------------------------------------------------------------
   --  Test: List_Box_Handle (generic)
   ---------------------------------------------------------------------------

   procedure Test_List_Box_Handle is
      use Test_List_Box;
      use type Adi.Widget.Label.Label_Handle;
      H  : constant List_Box_Handle := Create_Handle;
      WH : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- List_Box_Handle tests --");
      Test_Support.Assert (Is_Valid (H), "List_Box_Handle should be valid");
      Test_Support.Assert (Adi.Widget.Is_Valid (WH), "LB To_Widget_Handle valid");

      declare
         H2 : constant List_Box_Handle := Try_As_List_Box (WH);
      begin
         Test_Support.Assert (Is_Valid (H2), "Try_As_List_Box roundtrip succeeds");
      end;

      Test_Support.Assert (Row_Count (H) = 0, "List_Box initially empty");
      Append_Row (H, +Label.Create_Handle ("Row1"));
      Append_Row (H, +Label.Create_Handle ("Row2"));
      Append_Row (H, +Label.Create_Handle ("Row3"));
      Test_Support.Assert (Row_Count (H) = 3, "Row_Count after 3 appends");

      --  Get_Row_Handle
      Test_Support.Assert (Adi.Widget.Is_Valid (Get_Row_Handle (H, 1)),
              "Get_Row_Handle(1) valid");

      --  Selection
      Set_Selection_Mode (H, Single_Selection);
      Test_Support.Assert (Get_Selection_Mode (H) = Single_Selection,
              "Selection mode is Single");
      Select_Row (H, 2);
      Test_Support.Assert (Is_Row_Selected (H, 2), "Row 2 selected");
      Test_Support.Assert (Get_Selected_Count (H) = 1, "Selected count is 1");

      Set_Current_Row (H, 3);
      Test_Support.Assert (Get_Current_Row (H) = 3, "Current row is 3");

      --  Clear
      Clear_Selection (H);
      Test_Support.Assert (Get_Selected_Count (H) = 0, "Selected count 0 after clear");

      --  Clear_Rows
      Clear_Rows (H);
      Test_Support.Assert (Row_Count (H) = 0, "Row_Count 0 after Clear_Rows");

      Test_Support.Assert (not Is_Valid (Null_List_Box_Handle),
              "Null_List_Box_Handle should be invalid");
   end Test_List_Box_Handle;

   ---------------------------------------------------------------------------
   --  Test: Widget_Handle base overloads
   ---------------------------------------------------------------------------

   procedure Test_Widget_Handle_Base_Overloads is
      H : constant Widget_Handle :=
        Label.To_Widget_Handle (Label.Create_Handle ("base"));
   begin
      Put_Line ("-- Widget_Handle base overloads tests --");

      Test_Support.Assert (Is_Visible (H), "Widget visible by default");
      Set_Visible (H, False);
      Test_Support.Assert (not Is_Visible (H), "Widget invisible after Set_Visible(False)");
      Set_Visible (H, True);
      Test_Support.Assert (Is_Visible (H), "Widget visible after Set_Visible(True)");

      Test_Support.Assert (not Is_Disabled (H), "Widget not disabled by default");
      Set_Disabled (H, True);
      Test_Support.Assert (Is_Disabled (H), "Widget disabled after Set_Disabled(True)");
      Set_Disabled (H, False);
      Test_Support.Assert (not Is_Disabled (H), "Widget not disabled after Set_Disabled(False)");

      Set_Focusable (H, True);

      Test_Support.Assert (Get_Label (H) = "", "Label empty by default");
      Set_Label (H, "my label");
      Test_Support.Assert (Get_Label (H) = "my label", "Get_Label after Set_Label");

      Mark_Dirty (H);

      Test_Support.Assert (not Is_Visible (Null_Handle), "Null_Handle Is_Visible=False");
      Test_Support.Assert (not Is_Disabled (Null_Handle), "Null_Handle Is_Disabled=False");
      Test_Support.Assert (Get_Label (Null_Handle) = "", "Null_Handle Get_Label=empty");
   end Test_Widget_Handle_Base_Overloads;

   ---------------------------------------------------------------------------
   --  Test: Widget_Ref / Borrow
   ---------------------------------------------------------------------------

   procedure Test_Widget_Ref is
      use Adi.Widget.Label;
      H : constant Label_Handle := Create_Handle ("Ref");
      W : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Widget_Ref / Borrow tests --");

      declare
         R : constant Widget_Ref := Borrow (W);
      begin
         Test_Support.Assert (R.Ptr /= null, "Borrow valid handle: Ptr not null");
      end;

      begin
         declare
            R : constant Widget_Ref := Borrow (Null_Handle);
            pragma Unreferenced (R);
         begin
            Test_Support.Assert (False,
                    "Borrow Null_Handle should raise Constraint_Error");
         end;
      exception
         when Constraint_Error =>
            Test_Support.Assert (True, "Borrow Null_Handle raises Constraint_Error");
      end;

      declare
         R : constant Widget_Ref := Borrow (W);
      begin
         Test_Support.Assert (R.Ptr.all in Adi.Widget.Widget'Class,
                 "Implicit deref: Ptr is Widget'Class");
      end;

      declare
         H2 : Widget_Handle := To_Widget_Handle
           (Create_Handle ("Temp"));
      begin
         Destroy (H2);
         Pump_Widget_Store;
         begin
            declare
               R : constant Widget_Ref := Borrow (H2);
               pragma Unreferenced (R);
            begin
               Test_Support.Assert (False,
                       "Borrow destroyed handle should raise");
            end;
         exception
            when Constraint_Error =>
               Test_Support.Assert (True,
                       "Borrow destroyed handle raises Constraint_Error");
         end;
      end;
   end Test_Widget_Ref;

   ---------------------------------------------------------------------------
   --  Test: Text_Input context menu binding after Create_Handle
   ---------------------------------------------------------------------------

   procedure Test_Text_Input_Context_Menu_Binding is
      use Adi.Widget.Text_Input;
      H : constant Text_Input_Handle := Create_Handle ("test");
   begin
      Put_Line ("-- Text_Input context menu binding regression --");
      --  After Create_Handle the widget must already have a context menu
      --  subscriber (the text context menu's Show handler).
      Test_Support.Assert (Has_Context_Menu (+H),
              "Text_Input via Create_Handle has context menu");
   end Test_Text_Input_Context_Menu_Binding;

   ---------------------------------------------------------------------------
   --  Test: Text_Editor context menu binding after Create_Handle
   ---------------------------------------------------------------------------

   procedure Test_Text_Editor_Context_Menu_Binding is
      use Adi.Widget.Text_Editor;
      H : constant Text_Editor_Handle := Create_Handle;
   begin
      Put_Line ("-- Text_Editor context menu binding regression --");
      Test_Support.Assert (Has_Context_Menu (+H),
              "Text_Editor via Create_Handle has context menu");
   end Test_Text_Editor_Context_Menu_Binding;

   ---------------------------------------------------------------------------
   --  Test: a callback may destroy the widget whose dispatch is running
   --
   --  Two tests, saying different things.  The first states the contract
   --  an application sees: the destroy is accepted, the handle answers
   --  invalid from that moment, further handle operations degrade
   --  instead of raising, and the dispatch returns normally.  It holds
   --  whether or not the dispatch pinned the widget, so it is not
   --  evidence for the pin.  The second is: it reaches a second
   --  subscriber through a list that lives inside the widget, which is
   --  only possible while the widget is still there.
   ---------------------------------------------------------------------------

   Doomed_Button   : Widget_Handle := Null_Handle;
   Valid_In_Click  : Boolean := True;
   First_Click_Ran : Boolean := False;
   Late_Click_Ran  : Boolean := False;

   procedure Destroy_Own_Button (W : Widget_Handle) is
      Target : Widget_Handle := W;
   begin
      First_Click_Ran := True;
      Destroy (Target);
      --  The widget's teardown has run: the handle answers, it does not
      --  reach.  Set_Visible has to be a no-op rather than a raise.
      Valid_In_Click := Is_Valid (Doomed_Button);
      Set_Visible (Doomed_Button, True);
   end Destroy_Own_Button;

   procedure Late_Click (W : Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Late_Click_Ran := True;
   end Late_Click;

   --  The contract, not the pin.
   procedure Test_Click_Destroy_Contract is
      Btn : constant Button.Button_Handle := Button.Create_Handle ("boom");
   begin
      Put_Line ("-- click callback destroys its own button --");
      Doomed_Button   := +Btn;
      Valid_In_Click  := True;
      First_Click_Ran := False;

      Button.Connect_Clicked (Btn, Destroy_Own_Button'Unrestricted_Access);
      On_Click (+Btn);

      Test_Support.Assert (First_Click_Ran, "the click callback ran");
      Test_Support.Assert (not Valid_In_Click,
              "destroying a button from its own callback invalidates the"
              & " handle at once");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Doomed_Button),
              "the button is gone once the dispatch has unwound");
   end Test_Click_Destroy_Contract;

   --  The pin.
   procedure Test_Click_Destroy_With_Queued_Subscriber is
      Btn : constant Button.Button_Handle := Button.Create_Handle ("boom2");
   begin
      Put_Line ("-- destroying callback leaves a queued subscriber --");
      Doomed_Button   := +Btn;
      Valid_In_Click  := True;
      First_Click_Ran := False;
      Late_Click_Ran  := False;

      Button.Connect_Clicked (Btn, Destroy_Own_Button'Unrestricted_Access);
      Button.Connect_Clicked (Btn, Late_Click'Unrestricted_Access);
      On_Click (+Btn);

      Test_Support.Assert (First_Click_Ran, "the destroying callback ran");
      Test_Support.Assert (not Valid_In_Click,
              "the handle is invalid from the destroy onwards");
      --  The signal's subscriber list lives in the button.  Reaching the
      --  second subscriber at all is the pin doing its work: without it
      --  the object behind that list would already be freed.
      Test_Support.Assert (Late_Click_Ran,
              "a subscriber queued behind the destroying one still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Doomed_Button),
              "the button is gone once the dispatch has unwound");
   end Test_Click_Destroy_With_Queued_Subscriber;

   ---------------------------------------------------------------------------
   --  Test: a dialog result callback may destroy the dialog
   ---------------------------------------------------------------------------

   Doomed_Dialog     : Widget_Handle := Null_Handle;
   Valid_In_Result   : Boolean := True;
   First_Result_Ran  : Boolean := False;
   Late_Result_Ran   : Boolean := False;

   procedure Destroy_Own_Dialog
     (W : Widget_Handle; Button_Index : Natural; Button_Text : String)
   is
      pragma Unreferenced (Button_Index, Button_Text);
      Target : Widget_Handle := W;
   begin
      First_Result_Ran := True;
      Destroy (Target);
      Valid_In_Result := Is_Valid (Doomed_Dialog);
   end Destroy_Own_Dialog;

   procedure Late_Result
     (W : Widget_Handle; Button_Index : Natural; Button_Text : String)
   is
      pragma Unreferenced (W, Button_Index, Button_Text);
   begin
      Late_Result_Ran := True;
   end Late_Result;

   procedure Test_Dialog_Result_Destroys_Dialog is
      use Adi.Widget.Dialog;
      D : constant Dialog_Handle := Create_Handle;
   begin
      Put_Line ("-- dialog result callback destroys its dialog --");
      Doomed_Dialog    := +D;
      Valid_In_Result  := True;
      First_Result_Ran := False;
      Late_Result_Ran  := False;

      Add_Button (D, "OK");
      Connect_Result (D, Destroy_Own_Dialog'Unrestricted_Access);
      Connect_Result (D, Late_Result'Unrestricted_Access);

      On_Click (+Get_Button_Handle (D, 1));

      Test_Support.Assert (First_Result_Ran, "the result callback ran");
      Test_Support.Assert (not Valid_In_Result,
              "the handle is invalid from the destroy onwards");
      --  The Result signal lives inside the dialog; reaching the second
      --  subscriber is the pin holding the object across the emit.
      Test_Support.Assert (Late_Result_Ran,
              "a result subscriber queued behind the destroying one runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Doomed_Dialog),
              "the dialog is gone once the dispatch has unwound");
   end Test_Dialog_Result_Destroys_Dialog;

   ---------------------------------------------------------------------------
   --  Test: destroy under the hand-written event overloads
   --
   --  Every one of these drives a signal whose subscriber array lives
   --  inside the widget.  A second subscriber queued behind the
   --  destroying one is reached only while that array is still there, so
   --  it is the observable that tells a pinned dispatch from an unpinned
   --  one.
   ---------------------------------------------------------------------------

   First_Change_Ran : Boolean := False;
   Late_Change_Ran  : Boolean := False;

   procedure Destroy_Own_Input (W : Widget_Handle; Text : String) is
      pragma Unreferenced (Text);
      Target : Widget_Handle := W;
   begin
      First_Change_Ran := True;
      Destroy (Target);
   end Destroy_Own_Input;

   procedure Late_Change (W : Widget_Handle; Text : String) is
      pragma Unreferenced (W, Text);
   begin
      Late_Change_Ran := True;
   end Late_Change;

   --  On_Key_Down (Widget_Handle, ...): backspace fires Changed.
   procedure Test_Key_Down_Destroys_Own_Input is
      use Adi.SDL.Events;
      package TI renames Adi.Widget.Text_Input;
      Inp  : constant TI.Text_Input_Handle := TI.Create_Handle ("ab");
      Kept : constant Widget_Handle := TI.To_Widget_Handle (Inp);
   begin
      Put_Line ("-- key-down callback destroys its own text input --");
      First_Change_Ran := False;
      Late_Change_Ran  := False;

      TI.Connect_Changed (Inp, Destroy_Own_Input'Unrestricted_Access);
      TI.Connect_Changed (Inp, Late_Change'Unrestricted_Access);

      On_Key_Down (Kept, SDL_SCANCODE_BACKSPACE, 0, False);

      Test_Support.Assert (First_Change_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Change_Ran,
              "a Changed subscriber queued behind the destroying one"
              & " still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the text input is gone once the dispatch has unwound");
   end Test_Key_Down_Destroys_Own_Input;

   --  On_Text_Input (Widget_Handle, ...): inserting text fires Changed.
   procedure Test_Text_Input_Destroys_Own_Input is
      package TI renames Adi.Widget.Text_Input;
      Inp  : constant TI.Text_Input_Handle := TI.Create_Handle ("");
      Kept : constant Widget_Handle := TI.To_Widget_Handle (Inp);
   begin
      Put_Line ("-- text-input callback destroys its own text input --");
      First_Change_Ran := False;
      Late_Change_Ran  := False;

      TI.Connect_Changed (Inp, Destroy_Own_Input'Unrestricted_Access);
      TI.Connect_Changed (Inp, Late_Change'Unrestricted_Access);

      On_Text_Input (Kept, "x");

      Test_Support.Assert (First_Change_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Change_Ran,
              "a Changed subscriber queued behind the destroying one"
              & " still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the text input is gone once the dispatch has unwound");
   end Test_Text_Input_Destroys_Own_Input;

   First_Slide_Ran : Boolean := False;
   Late_Slide_Ran  : Boolean := False;

   procedure Destroy_Own_Slider (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (Value);
      Target : Widget_Handle := W;
   begin
      First_Slide_Ran := True;
      Destroy (Target);
   end Destroy_Own_Slider;

   procedure Late_Slide (W : Widget_Handle; Value : Float) is
      pragma Unreferenced (W, Value);
   begin
      Late_Slide_Ran := True;
   end Late_Slide;

   --  On_Mouse_Down (Widget_Handle, ...): a click on the track moves the
   --  slider and fires Changed.
   procedure Test_Mouse_Down_Destroys_Own_Slider is
      S : constant Float_Slider.Slider_Handle :=
        Float_Slider.Create_Handle (Min => 0.0, Max => 100.0, Value => 0.0);
      Kept : constant Widget_Handle := Float_Slider.To_Widget_Handle (S);
   begin
      Put_Line ("-- mouse-down callback destroys its own slider --");
      First_Slide_Ran := False;
      Late_Slide_Ran  := False;

      Set_Geometry
        (Kept, (X => 0.0, Y => 0.0, Width => 200.0, Height => 24.0));
      Build_Items (Kept);

      Float_Slider.Connect_Changed (S, Destroy_Own_Slider'Unrestricted_Access);
      Float_Slider.Connect_Changed (S, Late_Slide'Unrestricted_Access);

      On_Mouse_Down (Kept, 150.0, 12.0, Adi.Core.Left_Button);

      Test_Support.Assert (First_Slide_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Slide_Ran,
              "a Changed subscriber queued behind the destroying one"
              & " still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the slider is gone once the dispatch has unwound");
   end Test_Mouse_Down_Destroys_Own_Slider;

   --  On_Mouse_Move (Widget_Handle, ...): a drag moves the slider and
   --  fires Changed.  The mouse-down that starts the drag lands on the
   --  knob, so it records a drag offset and fires nothing itself.
   procedure Test_Mouse_Move_Destroys_Own_Slider is
      S : constant Float_Slider.Slider_Handle :=
        Float_Slider.Create_Handle (Min => 0.0, Max => 100.0, Value => 0.0);
      Kept : constant Widget_Handle := Float_Slider.To_Widget_Handle (S);
   begin
      Put_Line ("-- mouse-move callback destroys its own slider --");
      First_Slide_Ran := False;
      Late_Slide_Ran  := False;

      Set_Geometry
        (Kept, (X => 0.0, Y => 0.0, Width => 200.0, Height => 24.0));
      Build_Items (Kept);
      On_Mouse_Down (Kept, 5.0, 12.0, Adi.Core.Left_Button);

      Float_Slider.Connect_Changed (S, Destroy_Own_Slider'Unrestricted_Access);
      Float_Slider.Connect_Changed (S, Late_Slide'Unrestricted_Access);

      On_Mouse_Move (Kept, 150.0, 12.0);

      Test_Support.Assert (First_Slide_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Slide_Ran,
              "a Changed subscriber queued behind the destroying one"
              & " still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the slider is gone once the dispatch has unwound");
   end Test_Mouse_Move_Destroys_Own_Slider;

   --  On_Mouse_Wheel (Widget_Handle, ...): a wheel step fires Changed.
   procedure Test_Mouse_Wheel_Destroys_Own_Slider is
      S : constant Float_Slider.Slider_Handle :=
        Float_Slider.Create_Handle (Min => 0.0, Max => 100.0, Value => 50.0);
      Kept : constant Widget_Handle := Float_Slider.To_Widget_Handle (S);
   begin
      Put_Line ("-- mouse-wheel callback destroys its own slider --");
      First_Slide_Ran := False;
      Late_Slide_Ran  := False;

      Float_Slider.Connect_Changed (S, Destroy_Own_Slider'Unrestricted_Access);
      Float_Slider.Connect_Changed (S, Late_Slide'Unrestricted_Access);

      On_Mouse_Wheel (Kept, 0.0, 1.0);

      Test_Support.Assert (First_Slide_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Slide_Ran,
              "a Changed subscriber queued behind the destroying one"
              & " still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the slider is gone once the dispatch has unwound");
   end Test_Mouse_Wheel_Destroys_Own_Slider;

   --  On_Key_Up (Widget_Handle, ...): releasing Space on a pressed
   --  button clicks it.
   procedure Test_Key_Up_Destroys_Own_Button is
      use Adi.SDL.Events;
      Btn : constant Button.Button_Handle := Button.Create_Handle ("boom3");
   begin
      Put_Line ("-- key-up callback destroys its own button --");
      Doomed_Button   := +Btn;
      Valid_In_Click  := True;
      First_Click_Ran := False;
      Late_Click_Ran  := False;

      Set_Pressed (+Btn, True);
      Button.Connect_Clicked (Btn, Destroy_Own_Button'Unrestricted_Access);
      Button.Connect_Clicked (Btn, Late_Click'Unrestricted_Access);

      On_Key_Up (+Btn, SDL_SCANCODE_SPACE, 0, False);

      Test_Support.Assert (First_Click_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Click_Ran,
              "a Clicked subscriber queued behind the destroying one"
              & " still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Doomed_Button),
              "the button is gone once the dispatch has unwound");
   end Test_Key_Up_Destroys_Own_Button;

   ---------------------------------------------------------------------------
   --  Test: destroy from a typed-handle setter that emits
   --
   --  Set_Active and Select_Row are not event dispatch — they are
   --  ordinary setters — but each ends in an emit, so each has to hold
   --  the widget for the length of its call.
   ---------------------------------------------------------------------------

   Doomed_Stack   : Widget_Handle := Null_Handle;
   First_Page_Ran : Boolean := False;
   Late_Page_Ran  : Boolean := False;

   procedure Destroy_Own_Stack (Id : Test_Page) is
      pragma Unreferenced (Id);
      Target : Widget_Handle := Doomed_Stack;
   begin
      First_Page_Ran := True;
      Destroy (Target);
   end Destroy_Own_Stack;

   procedure Late_Page (Id : Test_Page) is
      pragma Unreferenced (Id);
   begin
      Late_Page_Ran := True;
   end Late_Page;

   procedure Test_Set_Active_Destroys_Own_Stack is
      use Test_Stack;
      S : constant Stack_Handle := Create_Handle;
   begin
      Put_Line ("-- Set_Active callback destroys its own stack --");
      Add_Page (S, Page_A, +Adi.Widget.Box.Create_Handle);
      Add_Page (S, Page_B, +Adi.Widget.Box.Create_Handle);
      Set_Active (S, Page_A);

      Doomed_Stack   := To_Widget_Handle (S);
      First_Page_Ran := False;
      Late_Page_Ran  := False;
      Connect_Changed (S, Destroy_Own_Stack'Unrestricted_Access);
      Connect_Changed (S, Late_Page'Unrestricted_Access);

      Set_Active (S, Page_B);

      Test_Support.Assert (First_Page_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Page_Ran,
              "a Page_Changed subscriber queued behind the destroying one"
              & " still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Doomed_Stack),
              "the stack is gone once Set_Active has unwound");
   end Test_Set_Active_Destroys_Own_Stack;

   First_Select_Ran : Boolean := False;
   Late_Select_Ran  : Boolean := False;

   procedure Destroy_Own_List (W : Widget_Handle) is
      Target : Widget_Handle := W;
   begin
      First_Select_Ran := True;
      Destroy (Target);
   end Destroy_Own_List;

   procedure Late_Select (W : Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Late_Select_Ran := True;
   end Late_Select;

   procedure Test_Select_Row_Destroys_Own_List is
      use Test_List_Box;
      H    : constant List_Box_Handle := Create_Handle;
      Kept : constant Widget_Handle := To_Widget_Handle (H);
   begin
      Put_Line ("-- Select_Row callback destroys its own list box --");
      Append_Row (H, +Label.Create_Handle ("Row1"));
      Append_Row (H, +Label.Create_Handle ("Row2"));
      Set_Selection_Mode (H, Single_Selection);

      First_Select_Ran := False;
      Late_Select_Ran  := False;
      Connect_Selection_Changed (H, Destroy_Own_List'Unrestricted_Access);
      Connect_Selection_Changed (H, Late_Select'Unrestricted_Access);

      Select_Row (H, 2);

      Test_Support.Assert (First_Select_Ran, "the destroying callback ran");
      Test_Support.Assert (Late_Select_Ran,
              "a Selection_Changed subscriber queued behind the destroying"
              & " one still runs");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the list box is gone once Select_Row has unwound");
   end Test_Select_Row_Destroys_Own_List;

   --  A row destroyed, or moved to another parent, is no longer the
   --  list's: it takes no room and nothing reaches it through the list.
   procedure Test_List_Box_Row_Leaves is
      use Test_List_Box;
      H     : constant List_Box_Handle := Create_Handle;
      R1    : Widget_Handle := +Label.Create_Handle ("Row1");
      R2    : constant Widget_Handle := +Label.Create_Handle ("Row2");
      R3    : constant Widget_Handle := +Label.Create_Handle ("Row3");
      Other : constant Widget_Handle := +Box.Create_Handle;
      Top   : Adi.Core.Pixel_Type;
   begin
      Put_Line ("-- a list box row destroyed or moved away --");
      Append_Row (H, R1);
      Append_Row (H, R2);
      Append_Row (H, R3);
      Set_Geometry (+H, (0.0, 0.0, 200.0, 200.0));
      Layout (+H);
      Top := Get_Geometry (R1).Y;
      Destroy (R1);
      Pump_Widget_Store;
      Add_Child (Other, R2);
      Test_Support.Assert (Row_Count (H) = 3
                           and then Get_Row_Handle (H, 1) = Null_Handle
                           and then Get_Row_Handle (H, 2) = Null_Handle
                           and then Get_Row_Handle (H, 3) = R3,
                           "the list holds neither");
      Set_Selection_Mode (H, Multi_Selection);
      Select_Row (H, 1);
      Select_Row (H, 2);
      Select_Row (H, 3);
      Ensure_Row_Visible (H, 1);
      Mark_Dirty (+H);
      Layout (+H);
      Update (+H);
      Test_Support.Assert (Adi.Core."=" (Get_Geometry (R3).Y, Top)
                           and then Get_Parent_Handle (R2) = Other,
                           "the rows left take no room, the moved one is"
                           & " left where it went");
      Clear_Rows (H);
      Test_Support.Assert (Row_Count (H) = 0 and then Child_Count (Other) = 1
                           and then Child_Count (To_Widget_Handle (H)) = 0,
                           "clearing the rows leaves the moved one alone");
   end Test_List_Box_Row_Leaves;

   ---------------------------------------------------------------------------
   --  Test: destroy under the wrapper generics
   --
   --  Update and Get_Min_Size reach no application callback inside the
   --  library, so the path a callback gets onto them by is an
   --  application widget overriding Build_Items or Get_Min_Size.
   --  Test_Extension_Widgets.Reentrant is such a widget.
   ---------------------------------------------------------------------------

   Reentrant_Destroy_Ran : Boolean := False;
   Reentrant_Late_Ran    : Boolean := False;

   procedure Destroy_Own_Reentrant (W : Widget_Handle) is
      Target : Widget_Handle := W;
   begin
      Reentrant_Destroy_Ran := True;
      Destroy (Target);
   end Destroy_Own_Reentrant;

   procedure Late_Reentrant_Click (W : Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Reentrant_Late_Ran := True;
   end Late_Reentrant_Click;

   procedure Arm_Reentrant (Kept : Widget_Handle) is
      B : constant Adi.Widget.Button.Button_Handle :=
        Adi.Widget.Button.Try_As_Button (Kept);
   begin
      Reentrant_Destroy_Ran := False;
      Reentrant_Late_Ran    := False;
      Adi.Widget.Button.Connect_Clicked
        (B, Destroy_Own_Reentrant'Unrestricted_Access);
      Adi.Widget.Button.Connect_Clicked
        (B, Late_Reentrant_Click'Unrestricted_Access);
   end Arm_Reentrant;

   --  Update (Widget_Handle) is a Wrap_CW_Proc instantiation.
   ---------------------------------------------------------------------------
   --  A destroy notice reaches its subscriber for the whole subtree, and
   --  never during library finalization -- where the subscriber itself
   --  may already have been torn down.
   ---------------------------------------------------------------------------

   Destroy_Notices : Natural := 0;

   procedure Count_Destroy (H : Widget_Handle) is
      pragma Unreferenced (H);
   begin
      Destroy_Notices := Destroy_Notices + 1;
   end Count_Destroy;

   procedure Test_Destroy_Notice_Scope is
      Parent : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Child  : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("leaf");
      H      : Widget_Handle;
   begin
      Put_Line ("-- destroy notices: whole subtree, never while finalizing --");

      Adi.Widget.Window_Bridge.Install_Destroy_Notice
        (Count_Destroy'Unrestricted_Access);

      Add_Child (+Parent, +Child);
      Destroy_Notices := 0;
      H := +Parent;
      Destroy (H);

      Test_Support.Assert (Destroy_Notices = 2,
                           "a destroy notifies for the widget and its child");

      declare
         Late_Parent : constant Adi.Widget.Box.Box_Handle :=
           Adi.Widget.Box.Create_Handle;
         Late_Child  : constant Adi.Widget.Label.Label_Handle :=
           Adi.Widget.Label.Create_Handle ("late");
         Late        : Widget_Handle;
      begin
         Add_Child (+Late_Parent, +Late_Child);
         Destroy_Notices := 0;

         Begin_Library_Finalization;
         Late := +Late_Parent;
         Destroy (Late);
         End_Library_Finalization;

         Test_Support.Assert (Destroy_Notices = 0,
                              "and none at all during library finalization");
      end;
   end Test_Destroy_Notice_Scope;

   procedure Test_Update_Destroys_Own_Widget is
      use Test_Extension_Widgets;
      H    : constant Reentrants.Handle := Reentrants.New_Widget;
      Kept : constant Widget_Handle := Reentrants.To_Widget_Handle (H);
   begin
      Put_Line ("-- Build_Items callback destroys its widget under Update --");
      Arm_Reentrant (Kept);
      Click_On_Next_Build (H);

      Mark_Dirty (Kept);
      Update (Kept);

      Test_Support.Assert (Reentrant_Destroy_Ran,
              "the destroying callback ran");
      Test_Support.Assert (Reentrant_Late_Ran,
              "a click subscriber queued behind the destroying one still"
              & " runs under Update");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the widget is gone once Update has unwound");
   end Test_Update_Destroys_Own_Widget;

   --  Get_Min_Size (Widget_Handle) is a Wrap_Prim_Func instantiation.
   procedure Test_Min_Size_Destroys_Own_Widget is
      use Test_Extension_Widgets;
      H    : constant Reentrants.Handle := Reentrants.New_Widget;
      Kept : constant Widget_Handle := Reentrants.To_Widget_Handle (H);
   begin
      Put_Line ("-- Get_Min_Size callback destroys its own widget --");
      Arm_Reentrant (Kept);
      Click_On_Next_Min_Size (H);

      declare
         use type Adi.Core.Pixel_Type;
         Min : constant Adi.Core.Size_2D := Get_Min_Size (Kept);
      begin
         Test_Support.Assert (Min.Width >= 0.0,
                 "Get_Min_Size still answers after the callback destroyed"
                 & " the widget");
      end;

      Test_Support.Assert (Reentrant_Destroy_Ran,
              "the destroying callback ran");
      Test_Support.Assert (Reentrant_Late_Ran,
              "a click subscriber queued behind the destroying one still"
              & " runs under Get_Min_Size");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the widget is gone once Get_Min_Size has unwound");
   end Test_Min_Size_Destroys_Own_Widget;

   --  Get_Preferred_Size (Widget_Handle) is a Wrap_CW_Func instantiation;
   --  for a widget with auto width and height it dispatches to
   --  Measure_Content on the way.
   procedure Test_Preferred_Size_Destroys_Own_Widget is
      use Test_Extension_Widgets;
      use type Adi.Core.Pixel_Type;
      H    : constant Reentrants.Handle := Reentrants.New_Widget;
      Kept : constant Widget_Handle := Reentrants.To_Widget_Handle (H);
   begin
      Put_Line ("-- Get_Preferred_Size callback destroys its own widget --");
      Arm_Reentrant (Kept);
      Click_On_Next_Measure (H);

      declare
         Pref : constant Adi.Core.Size_2D := Get_Preferred_Size (Kept);
      begin
         Test_Support.Assert (Pref.Width >= 0.0,
                 "Get_Preferred_Size still answers after the callback"
                 & " destroyed the widget");
      end;

      Test_Support.Assert (Reentrant_Destroy_Ran,
              "the destroying callback ran");
      Test_Support.Assert (Reentrant_Late_Ran,
              "a click subscriber queued behind the destroying one still"
              & " runs under Get_Preferred_Size");

      Pump_Widget_Store;
      Test_Support.Assert (not Is_Valid (Kept),
              "the widget is gone once Get_Preferred_Size has unwound");
   end Test_Preferred_Size_Destroys_Own_Widget;

   ---------------------------------------------------------------------------
   --  Test: Bubble_Context_Menu walks parent chain without crash: Widget_Access(Get_Parent(...)) can raise PROGRAM_ERROR from the accessibility check on a local access value.
   ---------------------------------------------------------------------------

   procedure Test_Bubble_Context_Menu_Parent_Walk is
      use Adi.Core;
      use type Adi.Widget.Box.Box_Handle;
      use type Adi.Widget.Button.Button_Handle;
      Root  : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Child : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      Leaf  : constant Adi.Widget.Button.Button_Handle :=
        Adi.Widget.Button.Create_Handle ("click");

      Got_Menu : Boolean := False;

      procedure Menu_CB (W : Widget_Handle; X, Y : Pixel_Type) is
         pragma Unreferenced (W, X, Y);
      begin
         Got_Menu := True;
      end Menu_CB;
   begin
      Put_Line ("-- Bubble_Context_Menu parent walk regression --");
      Add_Child (+Root, +Child);
      Add_Child (+Child, +Leaf);

      Connect_Context_Menu (+Root, Menu_CB'Unrestricted_Access);

      --  Bubble from Leaf — must walk up through Child to Root without crash
      declare
         Result : Boolean;
      begin
         Result := Bubble_Context_Menu (+Leaf, 10.0, 10.0);
         Test_Support.Assert (Result, "Bubble_Context_Menu reached Root's handler");
         Test_Support.Assert (Got_Menu, "Context menu callback was invoked");
      end;

      --  Bubble from a widget with no context menu in hierarchy
      declare
         Alone  : constant Adi.Widget.Box.Box_Handle :=
           Adi.Widget.Box.Create_Handle;
         Result : Boolean;
      begin
         Result := Bubble_Context_Menu (+Alone, 10.0, 10.0);
         Test_Support.Assert (not Result,
                 "Bubble_Context_Menu returns False with no handler");
      end;
   end Test_Bubble_Context_Menu_Parent_Walk;

begin
   Test_Support.Start_Suite ("Widget Handle Tests");

   Test_Create_Handle;
   Test_Null_Handle;
   Test_Destroy_Stale;
   Test_Stale_Handle_Degrades;
   Test_Destroy_Under_Borrow;
   Test_Destroy_Detaches;
   Test_Destroy_Recursive;
   Test_Pump;
   Test_Get_Handle_Roundtrip;
   Test_Borrow_Identity;
   Test_Create_Handle_Fn;
   Test_Add_Child_Handle;
   Test_Add_Child_Moves;
   Test_Set_Parent_Handle;
   Test_Add_Child_Null_Handle;

   --  Typed handle tests
   Test_Label_Handle;
   Test_Button_Handle;
   Test_Box_Handle;
   Test_Try_As_Wrong_Type;
   Test_Slider_Handle;

   --  Ergonomic handle tests
   Test_Plus_Operator;
   Test_Slider_Full_Overloads;
   Test_Button_Full_Overloads;
   Test_Value_Input_Handle;
   Test_Integer_Value_Input_Handle;

   --  New widget handle tests
   Test_Image_Handle;
   Test_Animated_Image_Handle;
   Test_RLottie_Handle;
   Test_Html_View_Handle;
   Test_Animated_Widget_Handle;
   Test_Switch_Handle;
   Test_Text_Input_Handle;
   Test_Text_Editor_Handle;
   Test_Combo_Box_Handle;
   Test_Dialog_Handle;
   Test_Stack_Handle;
   Test_Stack_Page_Ids;
   Test_List_Box_Handle;
   Test_Widget_Handle_Base_Overloads;
   Test_Widget_Ref;

   --  Regression tests
   Test_Text_Input_Context_Menu_Binding;
   Test_Text_Editor_Context_Menu_Binding;
   Test_Bubble_Context_Menu_Parent_Walk;
   Test_Click_Destroy_Contract;
   Test_Click_Destroy_With_Queued_Subscriber;
   Test_Dialog_Result_Destroys_Dialog;
   Test_Key_Down_Destroys_Own_Input;
   Test_Text_Input_Destroys_Own_Input;
   Test_Mouse_Down_Destroys_Own_Slider;
   Test_Mouse_Move_Destroys_Own_Slider;
   Test_Mouse_Wheel_Destroys_Own_Slider;
   Test_Key_Up_Destroys_Own_Button;
   Test_Set_Active_Destroys_Own_Stack;
   Test_Select_Row_Destroys_Own_List;
   Test_List_Box_Row_Leaves;
   Test_Update_Destroys_Own_Widget;
   Test_Min_Size_Destroys_Own_Widget;
   Test_Preferred_Size_Destroys_Own_Widget;
   Test_Destroy_Notice_Scope;

   New_Line;
   Test_Support.Finish;
end Widget_Handle_Test;
