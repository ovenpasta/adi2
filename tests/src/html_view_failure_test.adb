pragma Ada_2022;

with Ada.Exceptions;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Adi.Build_Profile;
with Adi.Build_Target;
with Adi.Core;
with Adi.Dispatch;
with Adi.CSS_Styles;      use Adi.CSS_Styles;
with Adi.CSS_Styles.Testing;
with Adi.Font;
with Adi.Render;
with Adi.Resolved_Styles;
with Adi.Resolved_Styles.Testing;
with Adi.SDL;             use Adi.SDL;
with Adi.SDL.PixelFormat; use Adi.SDL.PixelFormat;
with Adi.SDL.Render;      use Adi.SDL.Render;
with Adi.SDL.Surface;     use Adi.SDL.Surface;
with Adi.SDL.TTF;
with Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Adi.Widget_Styles;   use Adi.Widget_Styles;
with Test_Support;        use Test_Support;

--  A document that fails, by overflowing the stack or raising as it is
--  read, laid out or drawn: the view drops it whole, reports it, shows
--  its failure document under Contain or raises under Propagate, lets
--  an application callback's exception through, leaves the renderer as
--  it found it, and lays out the next document. The fault tests use
--  hooks read in development builds only: another build skips them.

procedure Html_View_Failure_Test is

   package HV  renames Adi.Widget.Html_View;
   package HVT renames Adi.Widget.Html_View.Testing;
   use type HV.Failure_Stage;
   use type HV.Failure_Report;
   use type HV.Failure_Policy;

   Box : constant Adi.Core.Rectangle := (0.0, 0.0, 600.0, 400.0);

   function New_View return HV.Html_View_Handle is
      V : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      Adi.Widget.Set_Geometry (HV."+" (V), Box);
      return V;
   end New_View;

   --  Whether the last layout of V shows Text.
   function Shows (V : HV.Html_View_Handle; Text : String) return Boolean is
   begin
      for I in 1 .. HVT.Document_Item_Count (V) loop
         declare
            It : constant Adi.Widget.Item := HVT.Document_Item (V, I);
         begin
            if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item)
              and then Index (It.Text_Content, Text) > 0
            then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Shows;

   --  Lays out a plain document in V: whether it shows, nothing raised
   --  and no failure is left reported.
   function Reusable (V : HV.Html_View_Handle) return Boolean is
   begin
      HVT.Set_Test_Fault (V, HV.No_Failure);
      HV.Set_HTML (V, "<p>after</p>");
      Adi.Widget.Build_Items (HV."+" (V));
      return Shows (V, "after") and then HV.Last_Failure (V).Stage = HV.No_Failure;
   exception
      when others =>
         return False;
   end Reusable;

   function Image (E : Ada.Exceptions.Exception_Occurrence) return String is
     (Ada.Exceptions.Exception_Name (E) & " " & Ada.Exceptions.Exception_Message (E));

   --  The failure reports emitted, those queued for Adi.Dispatch with
   --  them.
   Report_Count : Natural := 0;
   Last_Report  : HV.Failure_Report;

   function Reports return Natural is
   begin
      Adi.Dispatch.Drain;
      return Report_Count;
   end Reports;

   procedure On_Failure (Self : HV.Html_View_Handle; Failure : HV.Failure_Report) is
      pragma Unreferenced (Self);
   begin
      Report_Count := Report_Count + 1;
      Last_Report := Failure;
   end On_Failure;

   ---------------------------------------------------------------------
   --  A document past the stack: tables nested Max_Depth deep, laid out
   --  on task stacks too small for them, overflowing at many depths.
   ---------------------------------------------------------------------

   function Deep_Tables return String is
      Page : Unbounded_String;
   begin
      Append (Page, HV.Max_Depth * "<table><tr><td>");
      Append (Page, "deepest");
      Append (Page, HV.Max_Depth * "</td></tr></table>");
      return To_String (Page);
   end Deep_Tables;

   task type Lay_Out_On (Stack : Natural) with Storage_Size => Stack is
      entry Run (V : HV.Html_View_Handle);
      entry Done (Escaped : out Unbounded_String);
   end Lay_Out_On;

   task body Lay_Out_On is
      View : HV.Html_View_Handle;
      What : Unbounded_String;
   begin
      accept Run (V : HV.Html_View_Handle) do
         View := V;
      end Run;
      begin
         HV.Set_HTML (View, Deep_Tables);
         Adi.Widget.Build_Items (HV."+" (View));
      exception
         when E : others =>
            What := To_Unbounded_String (Image (E));
      end;
      accept Done (Escaped : out Unbounded_String) do
         Escaped := What;
      end Done;
   end Lay_Out_On;

   procedure Test_Stack_Overflow is
      Overflowed : Natural := 0;
   begin
      --  From 96 KiB: near 40 there is no room for the failure document
      --  either, which stays fatal, and frames are larger on Windows.
      for K in 6 .. 17 loop
         --  Named first: an overflow a platform cannot unwind ends the
         --  program there.
         Section ("a document past a stack of" & Natural'Image (K * 16) & " KiB");
         declare
            V       : constant HV.Html_View_Handle := New_View;
            Stack   : constant Natural := K * 16 * 1024;
            Escaped : Unbounded_String;
         begin
            HV.Set_Failure_HTML (V, "<p>Undisplayable</p>");
            declare
               T : Lay_Out_On (Stack);
            begin
               T.Run (V);
               T.Done (Escaped);
            end;
            Assert (Length (Escaped) = 0, "on" & Stack'Image
                    & " bytes nothing escapes the view: " & To_String (Escaped));
            if HV.Last_Failure (V).Stage /= HV.No_Failure then
               Overflowed := Overflowed + 1;
               Assert (HV.Last_Failure (V).Stage = HV.Laying_Out,
                       "on" & Stack'Image & " bytes it failed laying out");
               Assert (HV.Get_HTML (V) = "<p>Undisplayable</p>"
                       and then Shows (V, "Undisplayable"),
                       "on" & Stack'Image & " bytes the failure document shows");
            else
               Assert (Shows (V, "deepest"), "on" & Stack'Image & " bytes it lays out whole");
            end if;
            Assert (Reusable (V), "on" & Stack'Image & " bytes the view lays out the next document");
            declare
               W : Adi.Widget.Widget_Handle := HV."+" (V);
            begin
               Adi.Widget.Destroy (W);
            end;
         end;
      end loop;
      Assert (Overflowed >= 4, "the smaller stacks overflow:" & Overflowed'Image);
   end Test_Stack_Overflow;

   ---------------------------------------------------------------------
   --  Raising while reading and laying out.
   ---------------------------------------------------------------------

   function Nested_Fault return String is
      Page : Unbounded_String;
   begin
      Append (Page, 50 * "<div><table><tr><td>");
      Append (Page, "<span id='fault'>x</span>");
      Append (Page, 50 * "</td></tr></table></div>");
      return To_String (Page);
   end Nested_Fault;

   procedure Test_Contained is
      V : constant HV.Html_View_Handle := New_View;
   begin
      Section ("contained: laying out");
      HV.Connect_Failure (V, On_Failure'Unrestricted_Access);
      HV.Set_Failure_HTML (V, "<p>Undisplayable</p>");
      HVT.Set_Test_Fault (V, HV.Laying_Out);
      Report_Count := 0;
      begin
         HV.Set_HTML (V, Nested_Fault);
         Adi.Widget.Build_Items (HV."+" (V));
         Assert (True, "a raise deep in layout does not escape");
      exception
         when E : others =>
            Assert (False, "a raise deep in layout escaped: " & Image (E));
      end;
      Assert (Reports = 1, "one failure reported:" & Report_Count'Image);
      Assert (Last_Report.Stage = HV.Laying_Out
              and then To_String (Last_Report.Name) = "CONSTRAINT_ERROR"
              and then To_String (Last_Report.Message) = "Html_View test fault",
              "the report says where and what: " & To_String (Last_Report.Name)
              & " " & To_String (Last_Report.Message));
      Assert (HV.Last_Failure (V) = Last_Report, "and Last_Failure says it too");
      Assert (Shows (V, "Undisplayable") and then not Shows (V, "x"),
              "the failure document is laid out in its place");
      Assert (HV.Get_HTML (V) = "<p>Undisplayable</p>", "and is the document");

      --  The failure document fails too: an empty view, one report.
      Section ("contained: reading, the failure document failing too");
      HVT.Set_Test_Fault (V, HV.Loading);
      Report_Count := 0;
      begin
         HV.Set_HTML (V, "<p>read</p>");
         Adi.Widget.Build_Items (HV."+" (V));
         Assert (True, "a raise while reading does not escape");
      exception
         when E : others =>
            Assert (False, "a raise while reading escaped: " & Image (E));
      end;
      Assert (Reports = 1 and then Last_Report.Stage = HV.Loading,
              "one failure reported, while reading:" & Report_Count'Image);
      Assert (HV.Get_HTML (V) = "" and then Adi.Widget.Item_Count (HV."+" (V)) = 1,
              "the view is left empty, its own box drawn:"
              & Adi.Widget.Item_Count (HV."+" (V))'Image);
      Assert (Reusable (V), "the view lays out the next document");
      Assert (Reports = 1, "which reports nothing");
   end Test_Contained;

   --  A document dropped by a fault goes with its value arena and the
   --  region of its resolved styles: the arena's number is free, and
   --  what named a value in it reads as none, a style the default one.
   procedure Test_Arena_Dropped is
      package VA renames Adi.CSS_Styles.Testing;
      package RS renames Adi.Resolved_Styles;
      package RT renames Adi.Resolved_Styles.Testing;
      use type VA.Arena;
      V       : constant HV.Html_View_Handle := New_View;
      Live    : constant Natural := VA.Live_Arenas;
      Regions : constant Natural := RT.All_Region_Entries;
      Held    : constant Natural := RS.Entry_Count;
      Allocated : constant Natural := RT.Allocated_Regions;
      Allocated_Bytes : constant Natural := RT.Allocated_Region_Bytes;
      A       : VA.Arena;
      Saved   : VA.Arena;
      R       : Paint_Id;
      Styled  : RS.Resolved_Handle;
   begin
      Section ("a fault drops the document's value arena");
      HV.Set_HTML (V, "<p>held</p>");
      Adi.Widget.Build_Items (HV."+" (V));
      A := HVT.Document_Arena (V);
      Assert (VA.Is_Open (A) and then VA.Live_Arenas = Live + 1,
              "the document opens an arena when asked");
      VA.Enter (A, Saved);
      R := Intern_Paint ((Kind => Paint_Color, Color => RGBA (1, 2, 3, 0.5)));
      Styled := RS.Intern ((Resolved_Style'(others => <>) with delta Color => RGB (3, 4, 5)));
      VA.Leave (Saved);
      Assert (VA.Arena_Of (R) = A and then Paint_Of (R).Color = RGBA (1, 2, 3, 0.5),
              "a value goes into it");
      Assert (RT.Region_Entries (A) > 0 and then RS.Is_Held (Styled)
              and then RS.Ref (Styled).Color = RGB (3, 4, 5) and then RS.Entry_Count = Held,
              "and a style into its region");
      HVT.Set_Test_Fault (V, HV.Laying_Out);
      HV.Set_HTML
        (V, "<p style='color:rgb(6,7,8);background-color:rgb(8,7,6)'>first</p>" & Nested_Fault);
      Adi.Widget.Build_Items (HV."+" (V));
      Assert (HV.Last_Failure (V).Stage = HV.Laying_Out, "the document fails");
      Assert (not VA.Is_Open (A) and then VA.Live_Arenas = Live,
              "its arena is released, the number free");
      Assert (Paint_Of (R).Kind = Paint_None, "a stale reference reads as none");
      Assert (not RS.Is_Held (Styled) and then RS.Ref (Styled).Color = Default_Color,
              "a stale style reads the default style");
      Assert (RT.All_Region_Entries = Regions and then RS.Entry_Count = Held,
              "the failed document's styles went with it, the store untouched");
      Assert (RT.Allocated_Regions = Allocated
              and then RT.Allocated_Region_Bytes = Allocated_Bytes,
              "its region and the one before it are freed");
      Assert (Reusable (V), "the view lays out the next document");
      HV.Set_HTML (V, "<p style='color:rgb(10,11,12)'>next</p>");
      Adi.Widget.Build_Items (HV."+" (V));
      declare
         Found : Boolean := False;
      begin
         for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (HV."+" (V), K);
            begin
               if It.Has_Style_Override and then RS.Is_Held (It.Style_Override)
                 and then RS.Ref (It.Style_Override).Color = RGB (10, 11, 12)
                 and then RT.Index_Of (It.Style_Override) >= 2 ** 30
               then
                  Found := True;
               end if;
            end;
         end loop;
         Assert (Found and then HV.Statistics (V).Resolved_Entries > 0
                 and then RS.Entry_Count = Held,
                 "and the next document's styles go to its own region");
      end;
      declare
         W : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      begin
         Adi.Widget.Set_Part_Style
           (Adi.Widget.Box."+" (W), Adi.Widget.Main_Part,
            From (Style_Rules'(Color => Set (RGB (13, 14, 15)), others => <>)).Build);
         Assert (RS.Ref (Adi.Widget.Get_Resolved_Part_Handle
                           (Adi.Widget.Box."+" (W), Adi.Widget.Main_Part)).Color
                   = RGB (13, 14, 15)
                 and then RS.Entry_Count > Held,
                 "while a widget's style goes to the store");
      end;

      --  Closing the view releases its document's arena.
      declare
         Closing : HV.Html_View_Handle := New_View;
         W       : Adi.Widget.Widget_Handle;
         --  The first view's next document holds one.
         Live    : constant Natural := VA.Live_Arenas;
         Before  : constant Natural := RT.Allocated_Regions;
         Before_Bytes : constant Natural := RT.Allocated_Region_Bytes;
      begin
         HV.Set_HTML (Closing, "<p style='color:rgb(1,2,3)'>closing</p>");
         Adi.Widget.Build_Items (HV."+" (Closing));
         A := HVT.Document_Arena (Closing);
         Assert (VA.Is_Open (A), "a second view's document opens an arena");
         Assert (RT.Allocated_Regions = Before + 1, "and a region for its styles");
         W := HV."+" (Closing);
         Adi.Widget.Destroy (W);
         Closing := HV.Null_Html_View_Handle;
         Assert (not VA.Is_Open (A) and then VA.Live_Arenas = Live,
                 "destroying the view releases it");
         Assert (RT.Allocated_Regions = Before
                 and then RT.Allocated_Region_Bytes = Before_Bytes,
                 "and frees its document's region");
      end;
   end Test_Arena_Dropped;

   --  A fault while an item is measured, its texts' sizes kept by its
   --  document: the next document measures the same texts as a fresh
   --  view does, in this view and in any other.
   procedure Test_Measure_Fault is
      Texts : constant String :=
        "<p>Words measured before the fault, kept as they were measured.</p>";
      Faulty : constant String :=
        Texts & "<div style='display: flex'><div>Measured item words"
        & "<span id='fault'>x</span></div></div>";
      Next  : constant String := Texts & "<div style='display: flex'><div>Measured item words</div></div>";
      V     : constant HV.Html_View_Handle := New_View;
      Other : constant HV.Html_View_Handle := New_View;
      Fresh : constant HV.Html_View_Handle := New_View;

      function Items (W : HV.Html_View_Handle) return String is
         R : Unbounded_String;
      begin
         for I in 1 .. HVT.Document_Item_Count (W) loop
            declare
               G : constant Adi.Core.Rectangle := HVT.Document_Item (W, I).Geometry;
            begin
               Append (R, G.X'Image & G.Y'Image & G.Width'Image & G.Height'Image & ";");
            end;
         end loop;
         return To_String (R);
      end Items;
   begin
      Section ("contained: a fault while an item is measured");
      HV.Set_Failure_HTML (V, "<p>Undisplayable</p>");
      HV.Set_HTML (Other, Texts);
      Adi.Widget.Build_Items (HV."+" (Other));
      HVT.Set_Test_Fault (V, HV.Laying_Out);
      begin
         HV.Set_HTML (V, Faulty);
         Adi.Widget.Build_Items (HV."+" (V));
         Assert (True, "a fault in a measurement does not escape");
      exception
         when E : others =>
            Assert (False, "a fault in a measurement escaped: " & Image (E));
      end;
      Assert (HV.Last_Failure (V).Stage = HV.Laying_Out, "it is reported");
      HVT.Set_Test_Fault (V, HV.No_Failure);
      HV.Set_HTML (V, Next);
      Adi.Widget.Build_Items (HV."+" (V));
      HV.Set_HTML (Other, Next);
      Adi.Widget.Build_Items (HV."+" (Other));
      HV.Set_HTML (Fresh, Next);
      Adi.Widget.Build_Items (HV."+" (Fresh));
      Assert (Shows (V, "Measured") and then Items (V) = Items (Fresh),
              "the view lays the next document out and measures it as a fresh view");
      Assert (Items (Other) = Items (Fresh), "and so does another view");
   end Test_Measure_Fault;

   procedure Test_Propagated is
      V : constant HV.Html_View_Handle := New_View;
      Raised : Boolean := False;
   begin
      Section ("propagated");
      HV.Set_Failure_Policy (V, HV.Propagate);
      HV.Connect_Failure (V, On_Failure'Unrestricted_Access);
      HVT.Set_Test_Fault (V, HV.Laying_Out);
      Report_Count := 0;
      begin
         HV.Set_HTML (V, Nested_Fault);
         Adi.Widget.Build_Items (HV."+" (V));
      exception
         when E : Constraint_Error =>
            Raised := Ada.Exceptions.Exception_Message (E) = "Html_View test fault";
      end;
      Assert (Raised, "Propagate raises the exception itself");
      Assert (Reports = 0, "and emits nothing");
      Assert (HV.Last_Failure (V).Stage = HV.Laying_Out, "Last_Failure records it");
      Assert (Reusable (V), "the view lays out the next document");

      HV.Set_Default_Failure_Policy (HV.Propagate);
      Assert (HV.Get_Failure_Policy (New_View) = HV.Propagate,
              "a view made after Set_Default_Failure_Policy starts with it");
      HV.Set_Default_Failure_Policy (HV.Contain);
      Assert (HV.Get_Failure_Policy (New_View) = HV.Contain, "and Contain again");
   end Test_Propagated;

   --  An application callback's exception is the application's.
   function Raising_Asset
     (Self : HV.Html_View_Handle; URI : String) return HV.Asset_Result
   is
      pragma Unreferenced (Self, URI);
   begin
      raise Program_Error with "application callback";
      return (State => HV.Pending);
   end Raising_Asset;

   function Raising_Sheet (Self : HV.Html_View_Handle; URI : String) return String is
      pragma Unreferenced (Self, URI);
   begin
      raise Tasking_Error with "application callback";
      return "";
   end Raising_Sheet;

   procedure Test_Callbacks is
      V : constant HV.Html_View_Handle := New_View;
      Raised : Boolean := False;
   begin
      Section ("an application callback raising");
      HV.Connect_Failure (V, On_Failure'Unrestricted_Access);
      HV.Set_On_Load_Asset_Result (V, Raising_Asset'Unrestricted_Access);
      Report_Count := 0;
      begin
         HV.Set_HTML (V, "<div><p><img src='a.png'></p></div>");
         Adi.Widget.Build_Items (HV."+" (V));
      exception
         when E : Program_Error =>
            Raised := Ada.Exceptions.Exception_Message (E) = "application callback";
      end;
      Assert (Raised, "the asset callback's exception reaches the caller under Contain");
      Assert (Reports = 0, "and is not reported as the document's");
      HV.Set_On_Load_Asset_Result (V, null);
      Assert (Reusable (V), "the view lays out the next document");

      Raised := False;
      HV.Set_On_Load_Resource (V, Raising_Sheet'Unrestricted_Access);
      begin
         HV.Set_HTML (V, "<link rel='stylesheet' href='a.css'><p>x</p>");
      exception
         when E : Tasking_Error =>
            Raised := Ada.Exceptions.Exception_Message (E) = "application callback";
      end;
      Assert (Raised, "so does the resource callback's, while reading");
      HV.Set_On_Load_Resource (V, null);
      Assert (Reusable (V), "and the view lays out the next document");
   end Test_Callbacks;

   ---------------------------------------------------------------------
   --  A callback changing the view's document while it is laid out: the
   --  view refuses, raising Document_Busy.
   ---------------------------------------------------------------------

   Busy_View  : HV.Html_View_Handle;
   Saw_Busy   : Boolean := False;
   Catch_Busy : Boolean := False;
   --  The document the callback sets: one that fails, or one that would
   --  not.
   Inner_Fails : Boolean := True;

   function Replacing_Asset
     (Self : HV.Html_View_Handle; URI : String) return HV.Asset_Result
   is
      pragma Unreferenced (Self, URI);
   begin
      if Inner_Fails then
         HVT.Set_Test_Fault (Busy_View, HV.Laying_Out);
         HV.Set_HTML (Busy_View, "<p><span id='fault'>inner</span></p>");
      else
         HV.Set_HTML (Busy_View, "<p>inner</p>");
      end if;
      return (State => HV.Pending);
   exception
      when HV.Document_Busy =>
         Saw_Busy := True;
         if Catch_Busy then
            return (State => HV.Pending);
         end if;
         raise;
   end Replacing_Asset;

   procedure Test_Reentry is
      Raised : Boolean := False;
   begin
      Section ("a callback setting the document under way");
      Busy_View := New_View;
      HV.Set_On_Load_Asset_Result (Busy_View, Replacing_Asset'Unrestricted_Access);
      begin
         HV.Set_HTML (Busy_View, "<div><p>outer <img src='a.png'></p></div>");
         Adi.Widget.Build_Items (HV."+" (Busy_View));
      exception
         when HV.Document_Busy =>
            Raised := True;
      end;
      Assert (Saw_Busy, "Set_HTML of a failing document from the callback raises Document_Busy");
      Assert (Raised, "which reaches the caller as the callback's exception");
      HV.Set_On_Load_Asset_Result (Busy_View, null);
      Assert (Reusable (Busy_View), "the view lays out the next document");

      Saw_Busy := False;
      Raised := False;
      Inner_Fails := False;
      HV.Set_On_Load_Asset_Result (Busy_View, Replacing_Asset'Unrestricted_Access);
      begin
         HV.Set_HTML (Busy_View, "<div><p>outer <img src='a.png'></p></div>");
         Adi.Widget.Build_Items (HV."+" (Busy_View));
      exception
         when HV.Document_Busy =>
            Raised := True;
      end;
      Assert (Saw_Busy and then Raised, "so does a document that would not fail");
      HV.Set_On_Load_Asset_Result (Busy_View, null);
      Assert (Reusable (Busy_View), "and the view lays out the next document");

      Saw_Busy := False;
      Catch_Busy := True;
      HV.Set_On_Load_Asset_Result (Busy_View, Replacing_Asset'Unrestricted_Access);
      HVT.Set_Test_Fault (Busy_View, HV.No_Failure);
      HV.Set_HTML (Busy_View, "<div><p>outer <img src='a.png'></p></div>");
      Adi.Widget.Build_Items (HV."+" (Busy_View));
      Assert (Saw_Busy and then Shows (Busy_View, "outer") and then not Shows (Busy_View, "inner")
              and then HV.Last_Failure (Busy_View).Stage = HV.No_Failure,
              "a callback that takes the refusal leaves the layout whole");
      Assert (HV.Get_HTML (Busy_View) = "<div><p>outer <img src='a.png'></p></div>",
              "and the document as it was");
      HV.Set_On_Load_Asset_Result (Busy_View, null);
      HVT.Set_Test_Fault (Busy_View, HV.No_Failure);
   end Test_Reentry;

   --  A Failure handler setting a new document, and one destroying the
   --  view: both run outside the view's work.
   Handled_View : HV.Html_View_Handle;

   procedure Replace_On_Failure (Self : HV.Html_View_Handle; Failure : HV.Failure_Report) is
      pragma Unreferenced (Failure);
   begin
      HVT.Set_Test_Fault (Self, HV.No_Failure);
      HV.Set_HTML (Self, "<p>replaced</p>");
   end Replace_On_Failure;

   procedure Destroy_On_Failure (Self : HV.Html_View_Handle; Failure : HV.Failure_Report) is
      pragma Unreferenced (Failure);
      W : Adi.Widget.Widget_Handle := HV."+" (Self);
   begin
      Adi.Widget.Destroy (W);
   end Destroy_On_Failure;

   procedure Test_Handlers is
   begin
      Section ("Failure handlers");
      Handled_View := New_View;
      HV.Connect_Failure (Handled_View, Replace_On_Failure'Unrestricted_Access);
      HVT.Set_Test_Fault (Handled_View, HV.Laying_Out);
      HV.Set_HTML (Handled_View, Nested_Fault);
      Adi.Widget.Build_Items (HV."+" (Handled_View));
      Adi.Dispatch.Drain;
      Adi.Widget.Build_Items (HV."+" (Handled_View));
      Assert (Shows (Handled_View, "replaced"),
              "a handler sets a new document, laid out next");

      Handled_View := New_View;
      HV.Connect_Failure (Handled_View, Destroy_On_Failure'Unrestricted_Access);
      HVT.Set_Test_Fault (Handled_View, HV.Laying_Out);
      HV.Set_HTML (Handled_View, Nested_Fault);
      Adi.Widget.Build_Items (HV."+" (Handled_View));
      begin
         Adi.Dispatch.Drain;
         Assert (not HV.Is_Valid (Handled_View), "a handler destroys the view");
      exception
         when E : others =>
            Assert (False, "a handler destroying the view: " & Image (E));
      end;
   end Test_Handlers;

   ---------------------------------------------------------------------
   --  A callback destroying its own view: from Set_HTML through the
   --  handle, and from a frame's update of the view's parent.
   ---------------------------------------------------------------------

   function Destroying_Sheet (Self : HV.Html_View_Handle; URI : String) return String is
      pragma Unreferenced (URI);
      W : Adi.Widget.Widget_Handle := HV."+" (Self);
   begin
      Adi.Widget.Destroy (W);
      return "p { color: red }";
   end Destroying_Sheet;

   function Destroying_Asset
     (Self : HV.Html_View_Handle; URI : String) return HV.Asset_Result
   is
      pragma Unreferenced (URI);
      W : Adi.Widget.Widget_Handle := HV."+" (Self);
   begin
      Adi.Widget.Destroy (W);
      return (State => HV.Pending);
   end Destroying_Asset;

   procedure Test_Destroyed_By_Callback is
      V : constant HV.Html_View_Handle := New_View;
   begin
      Section ("a callback destroying its own view");
      HV.Set_On_Load_Resource (V, Destroying_Sheet'Unrestricted_Access);
      begin
         HV.Set_HTML (V, "<link rel='stylesheet' href='a.css'><p>x</p>");
         Assert (not HV.Is_Valid (V), "from Set_HTML: the view is gone, nothing raised");
      exception
         when E : others =>
            Assert (False, "from Set_HTML: " & Image (E));
      end;

      declare
         Parent : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
         P      : constant Adi.Widget.Widget_Handle := Adi.Widget.Box.To_Widget_Handle (Parent);
         Other  : constant HV.Html_View_Handle := New_View;
         Child  : constant HV.Html_View_Handle := New_View;
      begin
         Adi.Widget.Box.Add_Child (Parent, HV."+" (Other));
         Adi.Widget.Box.Add_Child (Parent, HV."+" (Child));
         Adi.Widget.Set_Geometry (P, Box);
         HV.Set_HTML (Other, "<p>other</p>");
         HV.Set_On_Load_Asset_Result (Child, Destroying_Asset'Unrestricted_Access);
         HV.Set_HTML (Child, "<div><p><img src='a.png'></p></div>");
         Adi.Widget.Update (P);
         Assert (not HV.Is_Valid (Child) and then Adi.Widget.Child_Count (P) = 1,
                 "from a frame's update: the view is gone, its sibling stays");
         Assert (Shows (Other, "other"), "and the sibling is laid out");
      exception
         when E : others =>
            Assert (False, "from a frame's update: " & Image (E));
      end;
   end Test_Destroyed_By_Callback;

   --  A callback moving its view out of its parent and back in, under a
   --  frame's update: the walk starts again rather than follow a node
   --  that left. One destroying its view and adding a fresh one each
   --  time: the walk gives up past Max_Update_Restarts, the rest next
   --  frame. One destroying an ancestor under a rebuild of the tree.
   Walk_Parent : Adi.Widget.Widget_Handle;
   Moves       : Natural := 0;
   Max_Moves   : Natural := 1;
   Spawn       : Boolean := False;

   function Moving_Asset
     (Self : HV.Html_View_Handle; URI : String) return HV.Asset_Result;

   function Moving_Asset
     (Self : HV.Html_View_Handle; URI : String) return HV.Asset_Result
   is
      pragma Unreferenced (URI);
   begin
      if Moves < Max_Moves then
         Moves := Moves + 1;
         if Spawn then
            declare
               W     : Adi.Widget.Widget_Handle := HV."+" (Self);
               Fresh : constant HV.Html_View_Handle := New_View;
            begin
               Adi.Widget.Destroy (W);
               HV.Set_On_Load_Asset_Result (Fresh, Moving_Asset'Unrestricted_Access);
               HV.Set_HTML (Fresh, "<div><p><img src='a.png'></p></div>");
               Adi.Widget.Add_Child (Walk_Parent, HV."+" (Fresh));
            end;
         else
            Adi.Widget.Remove_Child (Walk_Parent, HV."+" (Self));
            Adi.Widget.Add_Child (Walk_Parent, HV."+" (Self));
         end if;
      end if;
      return (State => HV.Pending);
   end Moving_Asset;

   Doomed : Adi.Widget.Widget_Handle;

   function Ancestor_Destroying_Asset
     (Self : HV.Html_View_Handle; URI : String) return HV.Asset_Result
   is
      pragma Unreferenced (Self, URI);
   begin
      if Adi.Widget.Is_Valid (Doomed) then
         Adi.Widget.Destroy (Doomed);
      end if;
      return (State => HV.Pending);
   end Ancestor_Destroying_Asset;

   procedure Test_Walks is
   begin
      Section ("callbacks changing the tree under a walk");
      declare
         Parent : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
         Other  : constant HV.Html_View_Handle := New_View;
         Mover  : constant HV.Html_View_Handle := New_View;
      begin
         Walk_Parent := Adi.Widget.Box.To_Widget_Handle (Parent);
         Adi.Widget.Set_Geometry (Walk_Parent, Box);
         Adi.Widget.Add_Child (Walk_Parent, HV."+" (Mover));
         Adi.Widget.Add_Child (Walk_Parent, HV."+" (Other));
         HV.Set_HTML (Other, "<p>other</p>");
         HV.Set_On_Load_Asset_Result (Mover, Moving_Asset'Unrestricted_Access);
         HV.Set_HTML (Mover, "<div><p><img src='a.png'></p></div>");
         Moves := 0;
         Max_Moves := 1;
         Spawn := False;
         Adi.Widget.Update (Walk_Parent);
         Assert (Moves = 1 and then HV.Is_Valid (Mover)
                 and then Adi.Widget.Child_Count (Walk_Parent) = 2
                 and then Shows (Other, "other"),
                 "a view moved out and back in: both children updated");

         Moves := 0;
         Max_Moves := 1_000;
         Spawn := True;
         HV.Set_HTML (Mover, "<div><p><img src='b.png'></p></div>");
         Adi.Widget.Update (Walk_Parent);
         Assert (Moves = Adi.Widget.Max_Update_Restarts + 1,
                 "a view replacing itself each update: the walk stops past"
                 & " Max_Update_Restarts:" & Moves'Image);
         Max_Moves := Moves;
         Adi.Widget.Update (Walk_Parent);
         Assert (Adi.Widget.Child_Count (Walk_Parent) = 2,
                 "and the next frame goes on:"
                 & Adi.Widget.Child_Count (Walk_Parent)'Image);
      exception
         when E : others =>
            Assert (False, "a walk raised: " & Image (E));
      end;

      declare
         Root   : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
         Middle : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
         V      : constant HV.Html_View_Handle := New_View;
         R      : constant Adi.Widget.Widget_Handle := Adi.Widget.Box.To_Widget_Handle (Root);
      begin
         Doomed := Adi.Widget.Box.To_Widget_Handle (Middle);
         Adi.Widget.Add_Child (R, Doomed);
         Adi.Widget.Add_Child (Doomed, HV."+" (V));
         HV.Set_On_Load_Asset_Result (V, Ancestor_Destroying_Asset'Unrestricted_Access);
         HV.Set_HTML (V, "<div><p><img src='a.png'></p></div>");
         Adi.Widget.Rebuild_All_Items (R);
         Assert (not Adi.Widget.Is_Valid (Doomed) and then not HV.Is_Valid (V)
                 and then Adi.Widget.Child_Count (R) = 0,
                 "a view's callback destroying its parent under a rebuild");
      exception
         when E : others =>
            Assert (False, "a rebuild raised: " & Image (E));
      end;
   end Test_Walks;

   --  A document failing after the failure document was shown: the
   --  failure document is shown again, not an empty view.
   procedure Test_Failing_Twice is
      V : constant HV.Html_View_Handle := New_View;
   begin
      Section ("two documents failing in turn");
      HV.Set_Failure_HTML (V, "<p>Undisplayable</p>");
      HVT.Set_Test_Fault (V, HV.Laying_Out);
      for K in 1 .. 2 loop
         HV.Set_HTML (V, Nested_Fault);
         Adi.Widget.Build_Items (HV."+" (V));
         Assert (HV.Last_Failure (V).Stage = HV.Laying_Out
                 and then Shows (V, "Undisplayable"),
                 "document" & K'Image & " fails and the failure document shows");
      end loop;
      HVT.Set_Test_Fault (V, HV.No_Failure);
   end Test_Failing_Twice;

   --  A report queued for a document set over before it is emitted is
   --  dropped.
   procedure Test_Stale_Report is
      V : constant HV.Html_View_Handle := New_View;
   begin
      Section ("a report for a document set over");
      HV.Connect_Failure (V, On_Failure'Unrestricted_Access);
      HVT.Set_Test_Fault (V, HV.Laying_Out);
      HV.Set_HTML (V, Nested_Fault);
      Adi.Widget.Build_Items (HV."+" (V));
      HVT.Set_Test_Fault (V, HV.No_Failure);
      HV.Set_HTML (V, "<p>next</p>");
      Report_Count := 0;
      Assert (Reports = 0, "is not emitted:" & Report_Count'Image);
      HVT.Set_Test_Fault (V, HV.Laying_Out);
      HV.Set_HTML (V, Nested_Fault);
      Adi.Widget.Build_Items (HV."+" (V));
      Assert (Reports = 1, "one for the document shown is");
      HVT.Set_Test_Fault (V, HV.No_Failure);
   end Test_Stale_Report;

   ---------------------------------------------------------------------
   --  Raising while drawing, with a software renderer.
   ---------------------------------------------------------------------

   --  A scroll observer removing a sibling of the scrolled view.
   Scrolled_View, Scroll_Sibling : HV.Html_View_Handle;
   Scroll_Calls : Natural := 0;

   procedure On_Scroll (Scrolled : not null access Adi.Widget.Widget'Class) is
   begin
      if Adi.Widget."=" (Adi.Widget.Get_Handle (Scrolled.all), HV."+" (Scrolled_View)) then
         Scroll_Calls := Scroll_Calls + 1;
         if HV.Is_Valid (Scroll_Sibling) then
            declare
               W : Adi.Widget.Widget_Handle := HV."+" (Scroll_Sibling);
            begin
               Adi.Widget.Destroy (W);
            end;
         end if;
      end if;
   end On_Scroll;

   procedure Test_Drawing is
      Canvas   : SDL_Surface_Ptr;
      Renderer : SDL_Renderer_Ptr;
      Ctx      : Adi.Render.Render_Context;
      V        : constant HV.Html_View_Handle := New_View;

      procedure Draw (What : String; Update : Boolean := True) is
      begin
         if Update then
            Adi.Widget.Update (HV."+" (V));
         end if;
         Adi.Widget.Render_Tree (HV."+" (V), Ctx);
         Assert (True, What);
      exception
         when E : others =>
            Assert (False, What & ": " & Image (E));
      end Draw;

      Hidden : constant Style_Rules :=
        (Overflow_X => Set_Overflow_X (Overflow_Hidden),
         Overflow_Y => Set_Overflow_Y (Overflow_Hidden),
         others     => <>);
   begin
      Section ("contained: drawing");
      Canvas := SDL_CreateSurface (200, 200, SDL_PIXELFORMAT_RGBA32);
      Renderer := (if Canvas = null then null else SDL_CreateSoftwareRenderer (Canvas));
      if Renderer = null then
         Assert (False, "SDL should provide a software renderer");
         return;
      end if;
      Adi.Render.Create (Ctx, Renderer);
      Adi.Widget.Set_Geometry (HV."+" (V), (10.0, 10.0, 180.0, 180.0));
      HV.Set_Part_Styles
        (V, [Adi.Widget.Main_Part => (Style => From (Hidden).Build, Enabled => True),
             others => <>]);
      HV.Connect_Failure (V, On_Failure'Unrestricted_Access);
      HV.Set_Failure_HTML (V, "<p>Undisplayable</p>");

      HV.Set_HTML (V, "<p>drawn</p><p>and more</p>");
      HVT.Set_Test_Fault (V, HV.Drawing);
      Report_Count := 0;
      Draw ("a raise while drawing does not escape");
      HVT.Set_Test_Fault (V, HV.No_Failure);
      Assert (Reports = 1 and then Last_Report.Stage = HV.Drawing,
              "one failure reported, while drawing:" & Report_Count'Image);
      Draw ("the next frame draws");
      Assert (Shows (V, "Undisplayable"), "and lays out the failure document");

      --  An item that cannot be read raises in the item loop, the
      --  view's clip set: the renderer gets its clip back.
      HV.Set_HTML (V, "<p>drawn</p><p>and more</p>");
      Draw ("a document drawn whole");
      Assert (not Boolean (SDL_RenderClipEnabled (Renderer)), "no clip before");
      HVT.Corrupt_Item (V, Adi.Widget.Item_Count (HV."+" (V)));
      Report_Count := 0;
      Draw ("an unreadable item does not escape", Update => False);
      Assert (Reports = 1 and then Last_Report.Stage = HV.Drawing,
              "it is reported, while drawing:" & Report_Count'Image & " "
              & To_String (Last_Report.Name));
      Assert (not Boolean (SDL_RenderClipEnabled (Renderer)),
              "and the renderer's clip is as it was");
      Draw ("the next frame draws");
      Assert (Reusable (V), "the view lays out the next document");

      --  The failure document failing while drawing: an empty view, not
      --  a failure every frame.
      Section ("contained: the failure document failing while drawing");
      HV.Set_HTML (V, "<p>drawn</p>");
      HVT.Set_Test_Fault (V, HV.Drawing);
      Report_Count := 0;
      for Frame in 1 .. 4 loop
         Draw ("frame" & Frame'Image & " does not escape");
      end loop;
      Assert (Reports = 2, "the document and the failure document fail once each:"
              & Report_Count'Image);
      Assert (HV.Get_HTML (V) = "", "and the view is left empty");
      HVT.Set_Test_Fault (V, HV.No_Failure);
      Assert (Reusable (V), "the view lays out the next document");

      --  A drawing failure resets the scroll offset and tells observers
      --  only at the next layout, outside the render walk: one that
      --  changes the tree there may.
      Section ("contained: drawing, a scrolled view");
      declare
         Parent  : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
         P       : constant Adi.Widget.Widget_Handle := Adi.Widget.Box.To_Widget_Handle (Parent);
         Scrolly : constant Style_Rules :=
           (Overflow_Y => Set_Overflow_Y (Overflow_Auto), others => <>);
         Long    : Unbounded_String;
      begin
         Scrolled_View := New_View;
         Scroll_Sibling := New_View;
         Adi.Widget.Set_Geometry (P, (0.0, 0.0, 180.0, 180.0));
         Adi.Widget.Add_Child (P, HV."+" (Scrolled_View));
         Adi.Widget.Add_Child (P, HV."+" (Scroll_Sibling));
         Adi.Widget.Set_Geometry (HV."+" (Scrolled_View), (0.0, 0.0, 180.0, 120.0));
         HV.Set_Part_Styles
           (Scrolled_View,
            [Adi.Widget.Main_Part => (Style => From (Scrolly).Build, Enabled => True),
             others => <>]);
         for K in 1 .. 40 loop
            Append (Long, "<p>line</p>");
         end loop;
         HV.Set_HTML (Scrolled_View, To_String (Long));
         Adi.Widget.Update (P);
         Adi.Widget.Set_Scroll_Offset_Y (HV."+" (Scrolled_View), 50.0);
         Adi.Widget.Connect_Scroll_Changed (On_Scroll'Unrestricted_Access);
         Scroll_Calls := 0;
         HVT.Set_Test_Fault (Scrolled_View, HV.Drawing);
         Adi.Widget.Render_Tree (P, Ctx);
         HVT.Set_Test_Fault (Scrolled_View, HV.No_Failure);
         Assert (Scroll_Calls = 0
                 and then Adi.Core."=" (Adi.Widget.Get_Scroll_Offset_Y (HV."+" (Scrolled_View)), 0.0),
                 "the offset is reset, observers not told while drawing:"
                 & Scroll_Calls'Image);
         Adi.Widget.Update (P);
         Assert (Scroll_Calls = 1 and then Adi.Widget.Child_Count (P) = 1,
                 "the next update tells them, and one may remove a sibling:"
                 & Scroll_Calls'Image);
      exception
         when E : others =>
            Assert (False, "a scrolled view failing while drawing: " & Image (E));
      end;

      Adi.Render.Destroy (Ctx);
      SDL_DestroyRenderer (Renderer);
      SDL_DestroySurface (Canvas);
   end Test_Drawing;

begin
   Start_Suite ("Html View Failure Test");
   --  What this test is about; Start_Suite has every other test raise.
   HV.Set_Default_Failure_Policy (HV.Contain);
   if not Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;
   Adi.Font.Set_Default_Font
     (Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf"));

   --  GNAT's runtime for macOS on arm64 ends the program there: no
   --  handler is reached (docs/html_view_spec.md, "What stays fatal").
   if Adi.Build_Target."=" (Adi.Build_Target.Platform, Adi.Build_Target.macOS) then
      Ada.Text_IO.Put_Line
        ("skipped: a document past the stack: a stack overflow is fatal on macOS");
   else
      Test_Stack_Overflow;
   end if;
   Test_Callbacks;
   Test_Destroyed_By_Callback;
   Test_Walks;
   Test_Measure_Fault;
   --  The rest raise through test hooks, read in development builds
   --  only, and read invalid data through its validity checks.
   if Adi.Build_Profile.Is_Development then
      Test_Contained;
      Test_Arena_Dropped;
      Test_Propagated;
      Test_Reentry;
      Test_Handlers;
      Test_Failing_Twice;
      Test_Stale_Report;
      Test_Drawing;
   else
      Ada.Text_IO.Put_Line ("skipped: the fault tests need a development build");
   end if;
   Finish;
end Html_View_Failure_Test;
