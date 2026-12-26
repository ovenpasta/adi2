pragma Ada_2022;

with Test_Support; use Test_Support;
with Adi.Core;     use Adi.Core;
with Adi.Widget;   use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Button;
with Adi.Widget.Button.Switch;
with Adi.Widget.Combo_Box;
with Adi.Widget.Dialog;
with Adi.Widget.Html_View;
with Adi.Widget.Image;
with Adi.Widget.Label;
with Adi.Widget.Text_Editor;
with Adi.Widget.Text_Input;
with Adi.SDL.Events;
with Adi.Widget.Testing;
with Test_Derived_Widgets;
with Test_Extension_Widgets; use Test_Extension_Widgets;

procedure Widget_Extension_Test is

   use Probes;

   procedure Test_New_Widget is
      H : constant Probes.Handle := Probes.New_Widget;
      W : Widget_Handle;
   begin
      Section ("New_Widget");

      Assert (Probes.Is_Valid (H), "New_Widget returns a valid handle");
      Assert (Adi.Widget.Is_Valid (+H), "the widened handle is valid too");
      Assert (Adi.Widget.Is_Visible (+H),
              "New_Widget sets Visible, as the library's own widgets do");

      W := +H;
      Destroy (W);
      Pump_Widget_Store;
      Assert (not Probes.Is_Valid (H),
              "Destroy through the widened handle stales the typed one");
   end Test_New_Widget;

   procedure Test_Try_As is
      P   : constant Probes.Handle := Probes.New_Widget;
      Box : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      W   : Widget_Handle;
   begin
      Section ("Try_As");

      Assert (Probes.Is_Valid (Probes.Try_As (+P)),
              "Try_As recovers the typed handle from a widened one");
      Assert (not Probes.Is_Valid (Probes.Try_As (Adi.Widget.Null_Handle)),
              "Try_As of Null_Handle is Null_Handle");
      Assert (not Probes.Is_Valid
                (Probes.Try_As (Adi.Widget.Box.To_Widget_Handle (Box))),
              "Try_As of another widget type is Null_Handle");

      W := +P;
      Destroy (W);
      W := Adi.Widget.Box.To_Widget_Handle (Box);
      Destroy (W);
      Pump_Widget_Store;
   end Test_Try_As;

   --  Try_As answers about a handle rather than dereferencing it, so a
   --  stale one is Null_Handle.  Borrow, which must produce a usable
   --  pointer, is the operation that raises instead.
   procedure Test_Try_As_Stale is
      P : constant Probes.Handle := Probes.New_Widget;
      W : Widget_Handle := +P;
   begin
      Section ("Try_As of a stale handle");

      Destroy (W);
      Pump_Widget_Store;
      Assert (not Probes.Is_Valid (P), "the widget is gone");

      declare
         Recovered : Probes.Handle := Probes.Null_Handle;
      begin
         Recovered := Probes.Try_As (Probes.To_Widget_Handle (P));
         Assert (not Probes.Is_Valid (Recovered),
                 "Try_As of a stale handle is Null_Handle");
      exception
         when Program_Error =>
            Assert (False,
                    "Try_As of a stale handle raised Program_Error");
      end;
   end Test_Try_As_Stale;

   procedure Test_Borrow_Mutates is
      H : constant Probes.Handle := Probes.New_Widget;
      W : Widget_Handle;
   begin
      Section ("Borrow reaches the concrete type");

      declare
         R : constant Probes.Ref := Probes.Borrow (H);
      begin
         Assert (R.Ptr /= null, "Borrow yields a non-null Ptr");
         Assert (R.Marker = 0, "a fresh widget is default-initialised");
         R.Marker := 42;
      end;

      declare
         R : constant Probes.Ref := Probes.Borrow (H);
      begin
         Assert (R.Marker = 42, "the mutation survives the borrow");
      end;

      W := +H;
      Destroy (W);
      Pump_Widget_Store;
   end Test_Borrow_Mutates;

   --  The property the store provides: a Destroy issued while a borrow is
   --  alive is recorded, not performed.  The handle stops answering at
   --  once; the storage stays readable through the Ref until the last one
   --  finalizes.
   procedure Test_Destroy_Deferred_While_Borrowed is
      H : constant Probes.Handle := Probes.New_Widget;
      W : Widget_Handle := +H;      --  a copy of the base handle
   begin
      Section ("Destroy is deferred while borrowed");

      declare
         R : constant Probes.Ref := Probes.Borrow (H);
      begin
         R.Marker := 7;

         Destroy (W);
         Assert (not Probes.Is_Valid (H),
                 "the handle goes invalid the moment Destroy is taken");
         Assert (R.Marker = 7,
                 "but its storage is still readable through the Ref");

         R.Marker := 8;
         Assert (R.Marker = 8, "and still writable");

         Pump_Widget_Store;
         Assert (R.Marker = 8,
                 "Pump does not collect a pinned widget");
      end;

      Assert (not Probes.Is_Valid (H),
              "the deferred destroy runs when the Ref finalizes");
   end Test_Destroy_Deferred_While_Borrowed;

   procedure Test_Nested_Borrows is
      H : constant Probes.Handle := Probes.New_Widget;
      W : Widget_Handle := +H;
   begin
      Section ("Nested borrows");

      declare
         Outer : constant Probes.Ref := Probes.Borrow (H);
      begin
         declare
            Inner : constant Probes.Ref := Probes.Borrow (H);
         begin
            Inner.Marker := 3;
            Destroy (W);
         end;

         Assert (Outer.Marker = 3,
                 "the outer borrow still holds the widget, and both refs"
                 & " see the same one");
      end;

      Assert (not Probes.Is_Valid (H),
              "the widget goes when the last borrow ends");
   end Test_Nested_Borrows;

   procedure Test_Borrow_Rejects is
      H : constant Probes.Handle := Probes.New_Widget;
      W : Widget_Handle := +H;
      Raised : Boolean;
   begin
      Section ("Borrow rejects handles it cannot honour");

      Raised := False;
      begin
         declare
            R : constant Probes.Ref := Probes.Borrow (Probes.Null_Handle);
            pragma Unreferenced (R);
         begin
            null;
         end;
      exception
         when Constraint_Error => Raised := True;
      end;
      Assert (Raised, "Borrow (Null_Handle) raises Constraint_Error");

      Destroy (W);
      Pump_Widget_Store;
      Assert (not Probes.Is_Valid (H),
              "a rejected borrow leaves the pin count alone");

      --  Borrow is the one operation that raises on a stale handle,
      --  matching Adi.Widget.Borrow.
      Raised := False;
      begin
         declare
            R : constant Probes.Ref := Probes.Borrow (H);
            pragma Unreferenced (R);
         begin
            null;
         end;
      exception
         when Constraint_Error => Raised := True;
      end;
      Assert (Raised, "Borrow of a stale handle raises Constraint_Error");
   end Test_Borrow_Rejects;

   procedure Test_Private_Component is
      G : constant Gauge_Handle := Create_Gauge;
      W : Widget_Handle;
   begin
      Section ("A private extension component through Borrow");

      Assert (Test_Extension_Widgets.Is_Valid (G),
              "Create_Gauge returns a valid handle");
      Assert (Get_Reading (G) = 0.0, "Reading defaults to 0.0");

      Set_Reading (G, 0.5);
      Assert (Get_Reading (G) = 0.5,
              "Set_Reading writes the private component");

      W := +G;
      Adi.Widget.Set_Geometry (W, (0.0, 0.0, 40.0, 10.0));
      Assert (Adi.Widget.Get_Geometry (W).Width = 40.0,
              "the widened handle drives the inherited Box behaviour");

      Destroy (W);
      Pump_Widget_Store;
      Assert (not Test_Extension_Widgets.Is_Valid (G),
              "Destroy stales the gauge handle");
   end Test_Private_Component;

   ---------------------------------------------------------------------------
   --  Construction: a type derived from a library widget and made through
   --  New_Widget starts as that widget's Create_Handle makes it.
   ---------------------------------------------------------------------------

   function Flags_Image (H : Widget_Handle) return String is
      Result : String (1 .. Widget_Flag'Pos (Widget_Flag'Last) + 1);
   begin
      for F in Widget_Flag loop
         Result (Widget_Flag'Pos (F) + 1) :=
           (if Has_Flag (H, F) then '1' else '0');
      end loop;
      return Result;
   end Flags_Image;

   --  Flags_Image of what the library's constructors set, one character
   --  per Widget_Flag in declaration order: Clickable, Focusable,
   --  Scrollable_X, Scrollable_Y, Draggable, Visible.
   Plain      : constant String := "000001";
   Pressable  : constant String := "110001";
   Scrolling  : constant String := "110101";
   Dragging   : constant String := "110011";
   Clicking   : constant String := "100001";

   --  Checks both against the flags the type's constructor sets, and
   --  destroys both.
   procedure Check_Same_Flags
     (Name : String; Expected : String; Library, Derived : Widget_Handle)
   is
      L : Widget_Handle := Library;
      D : Widget_Handle := Derived;
   begin
      Assert (Is_Valid (D), Name & ": New_Widget returns a valid handle");
      Assert (Flags_Image (L) = Expected,
              Name & ": Create_Handle's flags " & Flags_Image (L)
              & " are " & Expected);
      Assert (Flags_Image (D) = Expected,
              Name & ": derived flags " & Flags_Image (D)
              & " are " & Expected);
      Destroy (L);
      Destroy (D);
      Pump_Widget_Store;
   end Check_Same_Flags;

   procedure Test_Derived_Construction is
      use Test_Derived_Widgets;
   begin
      Section ("Derived widgets construct as their parent's Create_Handle");

      Check_Same_Flags
        ("box", Plain, Adi.Widget.Box.To_Widget_Handle (Adi.Widget.Box.Create_Handle),
         Boxes."+" (Boxes.New_Widget));
      Check_Same_Flags
        ("label", Plain,
         Adi.Widget.Label.To_Widget_Handle (Adi.Widget.Label.Create_Handle),
         Labels."+" (Labels.New_Widget));
      Check_Same_Flags
        ("image", Plain, Adi.Widget.Image."+" (Adi.Widget.Image.Create_Handle),
         Images."+" (Images.New_Widget));
      Check_Same_Flags
        ("button", Pressable,
         Adi.Widget.Button.To_Widget_Handle (Adi.Widget.Button.Create_Handle),
         Buttons."+" (Buttons.New_Widget));
      Check_Same_Flags
        ("switch", Pressable,
         Adi.Widget.Button.Switch."+" (Adi.Widget.Button.Switch.Create_Handle),
         Switches."+" (Switches.New_Widget));
      Check_Same_Flags
        ("text input", Pressable,
         Adi.Widget.Text_Input."+" (Adi.Widget.Text_Input.Create_Handle),
         Text_Inputs."+" (Text_Inputs.New_Widget));
      Check_Same_Flags
        ("text editor", Scrolling,
         Adi.Widget.Text_Editor."+" (Adi.Widget.Text_Editor.Create_Handle),
         Text_Editors."+" (Text_Editors.New_Widget));
      Check_Same_Flags
        ("list box", Scrolling, Label_Lists."+" (Label_Lists.Create_Handle),
         List_Boxes."+" (List_Boxes.New_Widget));
      Check_Same_Flags
        ("combo box", Pressable,
         Adi.Widget.Combo_Box."+" (Adi.Widget.Combo_Box.Create_Handle),
         Combo_Boxes."+" (Combo_Boxes.New_Widget));
      Check_Same_Flags
        ("slider", Dragging,
         Float_Sliders."+" (Float_Sliders.Create_Handle (0.0, 10.0, 5.0)),
         Sliders."+" (Sliders.New_Widget));
      Check_Same_Flags
        ("value input", Pressable,
         Float_Inputs."+" (Float_Inputs.Create_Handle (0.0, 10.0, 5.0)),
         Value_Inputs."+" (Value_Inputs.New_Widget));
      Check_Same_Flags
        ("html view", Pressable,
         Adi.Widget.Html_View."+" (Adi.Widget.Html_View.Create_Handle),
         Html_Views."+" (Html_Views.New_Widget));
      Check_Same_Flags
        ("dialog", Clicking, Adi.Widget.Dialog."+" (Adi.Widget.Dialog.Create_Handle),
         Dialogs."+" (Dialogs.New_Widget));
   end Test_Derived_Construction;

   procedure Test_Derived_State is
      use Test_Derived_Widgets;
      TI : Widget_Handle := Text_Inputs."+" (Text_Inputs.New_Widget);
      TE : Widget_Handle := Text_Editors."+" (Text_Editors.New_Widget);
      VI : Widget_Handle := Value_Inputs."+" (Value_Inputs.New_Widget);
      SW : Widget_Handle := Switches."+" (Switches.New_Widget);
      SL : Widget_Handle := Sliders."+" (Sliders.New_Widget);
      DL : Widget_Handle := Dialogs."+" (Dialogs.New_Widget);
      CB : Widget_Handle := Combo_Boxes."+" (Combo_Boxes.New_Widget);
      HV : Widget_Handle := Html_Views."+" (Html_Views.New_Widget);
      Lib_Dialog : Widget_Handle :=
        Adi.Widget.Dialog."+" (Adi.Widget.Dialog.Create_Handle);
   begin
      Section ("Derived widgets carry their parent's owned state");

      --  Start_Suite made the default Propagate, which no view starts at
      --  by itself.
      Assert (Adi.Widget.Html_View."="
                (Adi.Widget.Html_View.Get_Failure_Policy
                   (Adi.Widget.Html_View.Try_As_Html_View (HV)),
                 Adi.Widget.Html_View.Propagate),
              "a derived HTML view takes the default failure policy");

      Assert (Has_Context_Menu (TI),
              "a derived text input has the text context menu");
      Assert (Adi.Widget.Text_Input.Get_Text
                (Adi.Widget.Text_Input.Try_As_Text_Input (TI)) = "",
              "a derived text input starts empty");
      Assert (Has_Context_Menu (TE),
              "a derived text editor has the text context menu");
      Assert (Has_Context_Menu (VI),
              "a derived value input has the text context menu");
      Assert (Float_Inputs.Get_Value (Float_Inputs.Try_As_Value_Input (VI))
                = 0.0,
              "a derived value input starts at its default value");
      declare
         Lib : Widget_Handle :=
           Float_Inputs."+" (Float_Inputs.Create_Handle (0.0, 0.0, 0.0));
         Lib_Text : constant String := Adi.Widget.Text_Input.Get_Text
           (Adi.Widget.Text_Input.Try_As_Text_Input (Lib));
         Text : constant String := Adi.Widget.Text_Input.Get_Text
           (Adi.Widget.Text_Input.Try_As_Text_Input (VI));
      begin
         Assert (Text = Lib_Text and then Text'Length > 0,
                 "a derived value input shows its value, """ & Text
                 & """, as Create_Handle's does, """ & Lib_Text & """");
         Destroy (Lib);
      end;
      Assert (Adi.Widget.Button.Switch.Is_Toggleable
                (Adi.Widget.Button.Switch.Try_As_Switch (SW)),
              "a derived switch is toggleable");
      Assert (not Adi.Widget.Button.Switch.Is_Checked
                (Adi.Widget.Button.Switch.Try_As_Switch (SW)),
              "a derived switch starts unchecked");
      Assert (Float_Sliders.Get_Value (Float_Sliders.Try_As_Slider (SL))
                = 0.0,
              "a derived slider starts at its default value");
      Assert (Child_Count (DL) = Child_Count (Lib_Dialog)
                and then Child_Count (DL) > 0,
              "a derived dialog builds its content panel");

      declare
         C : constant Adi.Widget.Combo_Box.Combo_Box_Handle :=
           Adi.Widget.Combo_Box.Try_As_Combo_Box (CB);
      begin
         Adi.Widget.Combo_Box.Add_Item (C, "one");
         Adi.Widget.Combo_Box.Set_Selected_Index (C, 1);
         Assert (Adi.Widget.Combo_Box.Get_Selected_Text (C) = "one",
                 "a derived combo box takes items");
      end;

      Destroy (TI);
      Destroy (TE);
      Destroy (VI);
      Destroy (SW);
      Destroy (SL);
      Destroy (DL);
      Destroy (CB);
      Destroy (HV);
      Destroy (Lib_Dialog);
      Pump_Widget_Store;
   end Test_Derived_State;

   Changes : Natural := 0;

   procedure Count_Change (W : Widget_Handle; Text : String) is
      pragma Unreferenced (W, Text);
   begin
      Changes := Changes + 1;
   end Count_Change;

   procedure Test_Construction_Records_No_History is
      use Test_Derived_Widgets;
      use Adi.SDL.Events;
      D : Widget_Handle := Text_Inputs."+" (Text_Inputs.New_Widget);
      E : Widget_Handle := Text_Editors."+" (Text_Editors.New_Widget);
   begin
      Section ("Construction leaves no undo history");
      Changes := 0;
      Adi.Widget.Text_Input.Connect_Changed
        (Adi.Widget.Text_Input.Try_As_Text_Input (D),
         Count_Change'Unrestricted_Access);
      On_Key_Down (D, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Assert (Changes = 0, "a derived text input has nothing to undo");

      Adi.Widget.Text_Editor.Connect_Changed
        (Adi.Widget.Text_Editor.Try_As_Text_Editor (E),
         Count_Change'Unrestricted_Access);
      On_Key_Down (E, SDL_SCANCODE_Z, SDL_KMOD_CTRL, False);
      Assert (Changes = 0, "a derived text editor has nothing to undo");

      Destroy (D);
      Destroy (E);
      Pump_Widget_Store;
   end Test_Construction_Records_No_History;

   procedure Test_Construction_Failure is
      use Test_Derived_Widgets;
      Before : Natural;
      Raised : Boolean := False;
      H      : Self_Destroyings.Handle;
   begin
      Section ("A construction that raises leaves nothing behind");
      Pump_Widget_Store;
      Before := Adi.Widget.Testing.Live_Widgets;
      begin
         declare
            C : constant Raising_Combos.Handle := Raising_Combos.New_Widget;
            pragma Unreferenced (C);
         begin
            null;
         end;
      exception
         when Program_Error =>
            Raised := True;
      end;
      Pump_Widget_Store;
      Assert (Raised, "New_Widget propagates On_Created's exception");
      Assert (Adi.Widget.Testing.Live_Widgets = Before,
              "the combo box, its popup and its dismiss layer are gone:"
              & Natural'Image (Adi.Widget.Testing.Live_Widgets) & " live,"
              & Before'Image & " before");

      Raised := False;
      begin
         declare
            D : constant Raising_Dialogs.Handle := Raising_Dialogs.New_Widget;
            pragma Unreferenced (D);
         begin
            null;
         end;
      exception
         when Program_Error =>
            Raised := True;
      end;
      Pump_Widget_Store;
      Assert (Raised, "a dialog's failed construction propagates too");
      Assert (Adi.Widget.Testing.Live_Widgets = Before,
              "the dialog, its content panel, labels and button row are"
              & " gone:" & Natural'Image (Adi.Widget.Testing.Live_Widgets)
              & " live," & Before'Image & " before");

      Section ("On_Created may destroy its own widget");
      H := Self_Destroyings.New_Widget;
      Assert (not Self_Destroyings.Is_Valid (H),
              "the handle New_Widget returns is stale");
      Pump_Widget_Store;
      Assert (Adi.Widget.Testing.Live_Widgets = Before,
              "and the widget is freed");
   end Test_Construction_Failure;

   procedure Test_On_Created is
      use Test_Derived_Widgets;
      H : constant Created_Probes.Handle := Created_Probes.New_Widget;
      W : Widget_Handle := Created_Probes."+" (H);
      P : Widget_Handle := Probes."+" (Probes.New_Widget);
   begin
      Section ("On_Created runs once, after the library's construction");

      declare
         R : constant Created_Probes.Ref := Created_Probes.Borrow (H);
      begin
         Assert (R.Created_Calls = 1, "On_Created runs once");
         Assert (R.Focusable_At_Hook,
                 "the parent's flags are set before On_Created");
         Assert (R.Menu_At_Hook,
                 "the parent answers context-menu requests before"
                 & " On_Created");
      end;
      Assert (Is_Visible (P),
              "a type that does not override On_Created is still built");

      Destroy (W);
      Destroy (P);
      Pump_Widget_Store;
   end Test_On_Created;

begin
   Start_Suite ("Widget Extension Tests");

   Test_New_Widget;
   Test_Try_As;
   Test_Try_As_Stale;
   Test_Borrow_Mutates;
   Test_Destroy_Deferred_While_Borrowed;
   Test_Nested_Borrows;
   Test_Borrow_Rejects;
   Test_Private_Component;
   Test_Derived_Construction;
   Test_Derived_State;
   Test_On_Created;
   Test_Construction_Records_No_History;
   Test_Construction_Failure;

   Test_Support.Finish;
end Widget_Extension_Test;
