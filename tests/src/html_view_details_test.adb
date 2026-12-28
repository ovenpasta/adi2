pragma Ada_2022;

with Ada.Environment_Variables;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Core;
with Adi.CSS_Styles;
with Adi.Image;
with Adi.Resolved_Styles; use Adi.Resolved_Styles;
with Adi.SDL;
with Adi.SDL.Events;
with Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Text_Input;
with Adi.Widget_Styles;
with Adi.Window;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

procedure Html_View_Details_Test is

   package HV renames Adi.Widget.Html_View;
   package T renames Adi.Widget.Html_View.Testing;

   function "+" (H : HV.Html_View_Handle) return Adi.Widget.Widget_Handle renames HV."+";

   use type Adi.Core.Pixel_Type;
   use type Adi.Image.Image_Handle;
   use type Adi.Widget.Item_Kind;

   W : constant HV.Html_View_Handle := HV.Create_Handle;

   procedure Lay_Out (HTML : String) is
   begin
      HV.Set_HTML (W, HTML);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 600.0));
      Adi.Widget.Build_Items (+W);
   end Lay_Out;

   procedure Rebuild is
   begin
      Adi.Widget.Build_Items (+W);
   end Rebuild;

   --  The text item reading Needle, or 0.
   function Text_Item (Needle : String) return Natural is
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item and then To_String (It.Text_Content) = Needle then
               return I;
            end if;
         end;
      end loop;
      return 0;
   end Text_Item;

   function Shown (Needle : String) return Boolean is (Text_Item (Needle) > 0);

   --  The image item just before Needle's text, on its line, or none.
   function Marker_Of (Needle : String) return Adi.Image.Image_Handle is
      I : constant Natural := Text_Item (Needle);
   begin
      if I > 1 then
         declare
            Text : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            for K in reverse 1 .. I - 1 loop
               declare
                  It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, K);
               begin
                  if It.Kind = Adi.Widget.Image_Item then
                     return (if It.Geometry.Y < Text.Geometry.Y + Text.Geometry.Height
                               and then It.Geometry.Y + It.Geometry.Height > Text.Geometry.Y
                             then It.Image_Source else Adi.Image.Null_Image_Handle);
                  elsif It.Kind = Adi.Widget.Text_Item then
                     return Adi.Image.Null_Image_Handle;
                  end if;
               end;
            end loop;
         end;
      end if;
      return Adi.Image.Null_Image_Handle;
   end Marker_Of;

   function Colored (Needle : String; R, G, B : Natural) return Boolean is
      use type Adi.CSS_Styles.Color_Kind;
      I : constant Natural := Text_Item (Needle);
   begin
      if I = 0 then
         return False;
      end if;
      declare
         C : constant Adi.CSS_Styles.Color_Value :=
           Ref (Adi.Widget.Get_Item (+W, I).Computed_Style).Color;
      begin
         return C.Kind = Adi.CSS_Styles.RGB and then C.R = R and then C.G = G and then C.B = B;
      end;
   end Colored;

   --  The summaries' click areas, in document order.
   function Summary_Areas return Natural is
      N : Natural := 0;
   begin
      for I in 1 .. T.Document_Link_Count (W) loop
         if T.Document_Link_Href (W, I) = "" then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Summary_Areas;

   function Summary_Area (Nth : Positive) return Adi.Core.Rectangle is
      N : Natural := 0;
   begin
      for I in 1 .. T.Document_Link_Count (W) loop
         if T.Document_Link_Href (W, I) = "" then
            N := N + 1;
            if N = Nth then
               return T.Document_Link_Geometry (W, I);
            end if;
         end if;
      end loop;
      return (0.0, 0.0, 0.0, 0.0);
   end Summary_Area;

   procedure Click (X, Y : Adi.Core.Pixel_Type) is
   begin
      Adi.Widget.On_Mouse_Down (+W, X => X, Y => Y, Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up (+W, X => X, Y => Y, Button => Adi.Core.Left_Button);
      Rebuild;
   end Click;

   --  A click on the Nth summary's box: at its right end, past its text,
   --  or at its top left corner.
   procedure Click_Summary (Nth : Positive := 1; At_Start : Boolean := False) is
      A : constant Adi.Core.Rectangle := Summary_Area (Nth);
   begin
      if At_Start then
         Click (A.X + 4.0, A.Y + 4.0);
      else
         Click (A.X + A.Width - 4.0, A.Y + A.Height / 2.0);
      end if;
   end Click_Summary;

   Links_Clicked : Natural := 0;

   procedure On_Link (Self : HV.Html_View_Handle; Href : String) is
      pragma Unreferenced (Self, Href);
   begin
      Links_Clicked := Links_Clicked + 1;
   end On_Link;

   Assets_Asked : Natural := 0;

   function Load_Asset (Self : HV.Html_View_Handle; URI : String) return HV.Asset_Result is
      pragma Unreferenced (Self, URI);
   begin
      Assets_Asked := Assets_Asked + 1;
      return (State => HV.Pending);
   end Load_Asset;

   procedure Test_Static is
   begin
      Section ("closed and open");
      Lay_Out ("<details><summary>Sum</summary><p>Body</p>tail</details><p>After</p>");
      Assert (Shown ("Sum") and then not Shown ("Body") and then not Shown ("tail"),
              "closed: the summary alone");
      Assert (Shown ("After"), "what follows the details element is laid out");
      Assert (Marker_Of ("Sum") /= Adi.Image.Null_Image_Handle, "the summary has a marker");
      declare
         Closed : constant Adi.Image.Image_Handle := Marker_Of ("Sum");
      begin
         Lay_Out ("<details open><summary>Sum</summary><p>Body</p>tail</details>");
         Assert (Shown ("Sum") and then Shown ("Body") and then Shown ("tail"),
                 "open: everything");
         Assert (Marker_Of ("Sum") /= Adi.Image.Null_Image_Handle
                 and then Marker_Of ("Sum") /= Closed,
                 "the open marker is another one");
      end;
      Lay_Out ("<details OPEN=''><summary>Sum</summary><p>Body</p></details>");
      Assert (Shown ("Body"), "open written any way");

      Section ("no summary");
      Lay_Out ("<details><p>Body</p></details>");
      Assert (Shown ("Details") and then not Shown ("Body"), "a summary reading Details");
      Assert (Marker_Of ("Details") /= Adi.Image.Null_Image_Handle, "with its marker");
      Lay_Out ("<details open><p>Body</p></details>");
      Assert (Shown ("Details") and then Shown ("Body"), "open, above the content");
      declare
         D : constant Natural := Text_Item ("Details");
         B : constant Natural := Text_Item ("Body");
      begin
         Assert (D > 0 and then B > 0
                 and then Adi.Widget.Get_Item (+W, D).Geometry.Y
                          < Adi.Widget.Get_Item (+W, B).Geometry.Y,
                 "the made summary comes first");
      end;
      Lay_Out ("<details></details>");
      Assert (Shown ("Details"), "an empty details element");

      Section ("several summaries");
      Lay_Out ("<details><p>Lead</p><summary>One</summary><summary>Two</summary></details>");
      Assert (Shown ("One") and then not Shown ("Two") and then not Shown ("Lead"),
              "closed: the first summary alone");
      Assert (Summary_Areas = 1, "only the first answers clicks");
      Lay_Out ("<details open><p>Lead</p><summary>One</summary><summary>Two</summary></details>");
      Assert (Shown ("One") and then Shown ("Two") and then Shown ("Lead"),
              "open: all of them, in order");
      Assert (Marker_Of ("Two") = Adi.Image.Null_Image_Handle,
              "another summary has no marker");

      Section ("nested");
      Lay_Out ("<details open><summary>Outer</summary>"
               & "<details><summary>Inner</summary><p>Deep</p></details></details>");
      Assert (Shown ("Outer") and then Shown ("Inner") and then not Shown ("Deep"),
              "an open details element shows a closed one's summary");
      Lay_Out ("<details><summary>Outer</summary>"
               & "<details open><summary>Inner</summary><p>Deep</p></details></details>");
      Assert (Shown ("Outer") and then not Shown ("Inner") and then not Shown ("Deep"),
              "a closed one hides an open one inside it");

      Section ("display");
      Lay_Out ("<span>before</span><details><summary>Sum</summary></details>");
      Assert (Shown ("before") and then Shown ("Sum")
              and then Adi.Widget.Get_Item (+W, Text_Item ("Sum")).Geometry.Y
                       > Adi.Widget.Get_Item (+W, Text_Item ("before")).Geometry.Y,
              "details and summary are blocks");
   end Test_Static;

   procedure Test_Styling is
   begin
      Section ("styling");
      Lay_Out ("<style>summary { list-style: none }</style>"
               & "<details><summary>Sum</summary></details>");
      Assert (Shown ("Sum") and then Marker_Of ("Sum") = Adi.Image.Null_Image_Handle,
              "list-style: none takes the marker away");
      Lay_Out ("<style>summary { display: flex }</style>"
               & "<details><summary>Sum</summary></details>");
      Assert (Shown ("Sum") and then Marker_Of ("Sum") = Adi.Image.Null_Image_Handle,
              "a flex summary has no marker");
      Lay_Out ("<style>summary { list-style-type: square }</style>"
               & "<details><summary>Sum</summary></details>");
      Assert (Marker_Of ("Sum") /= Adi.Image.Null_Image_Handle,
              "a list-style-type of the summary's own");
      Lay_Out ("<style>details { display: none }</style>"
               & "<details open><summary>Sum</summary><p>Body</p></details>");
      Assert (not Shown ("Sum") and then not Shown ("Body"), "display: none hides it all");
      Lay_Out ("<style>details > p { display: block }</style>"
               & "<details><summary>Sum</summary><p>Body</p></details>");
      Assert (not Shown ("Body"), "a style does not show a closed element's content");

      Lay_Out ("<style>details[open] > summary { color: rgb(1, 2, 3) }"
               & " details:not([open]) summary { color: rgb(4, 5, 6) }"
               & " [open] p { color: rgb(7, 8, 9) }</style>"
               & "<details><summary>Sum</summary><p>Body</p></details>");
      Assert (Colored ("Sum", 4, 5, 6), "closed: :not([open])");
      Click_Summary;
      Assert (Shown ("Body"), "a click opens it");
      Assert (Colored ("Sum", 1, 2, 3), "open by a click: [open]");
      Assert (Colored ("Body", 7, 8, 9), "a rule filed by [open] alone");
      Click_Summary;
      Assert (not Shown ("Body") and then Colored ("Sum", 4, 5, 6), "a second click closes it");

      Lay_Out ("<style>[open] { color: rgb(2, 4, 6) }</style>"
               & "<details><summary>Sum</summary><p>Body</p></details>");
      Assert (not Colored ("Sum", 2, 4, 6), "closed: no [open] rule");
      Click_Summary;
      Assert (Colored ("Sum", 2, 4, 6) and then Colored ("Body", 2, 4, 6),
              "opened by a click: a rule whose subject is [open] alone");

      Lay_Out ("<style>details[open] > summary { color: rgb(1, 2, 3) }</style>"
               & "<details open><summary>Sum</summary><p>Body</p></details>");
      Assert (Colored ("Sum", 1, 2, 3), "written open: [open]");
      Click_Summary;
      Assert (not Shown ("Body") and then not Colored ("Sum", 1, 2, 3),
              "closed by a click: no longer [open]");
   end Test_Styling;

   type Form_List is array (Positive range <>) of Unbounded_String;

   function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

   Summary_Forms : constant Form_List :=
     [+"summary { display: flex; gap: 8px }",
      +"summary { display: grid }",
      +"summary { display: inline-block }",
      +"summary { display: inline }",
      +"details { display: flex; flex-direction: column } summary { display: block }",
      +"details { display: flex } summary { display: flex }",
      +"summary { position: relative; left: 30px }"];

   procedure Test_Toggle is
      Passes : T.Layout_Pass_Counter;
      use type T.Layout_Pass_Counter;
   begin
      Section ("toggling");
      HV.Connect_Link_Click (W, On_Link'Unrestricted_Access);
      Lay_Out ("<details><summary>Sum <a href='x'>link</a></summary><p>Body</p></details>"
               & "<p>After</p>");
      Assert (Summary_Areas = 1, "the summary's box answers clicks");
      declare
         A : constant Adi.Core.Rectangle := Summary_Area (1);
      begin
         Assert (A.Width > 600.0 and then A.Height > 0.0,
                 "over its whole width:" & A.Width'Image);
      end;
      declare
         L : constant Natural := Text_Item ("link");
         G : constant Adi.Core.Rectangle := Adi.Widget.Get_Item (+W, L).Geometry;
      begin
         Click (G.X + G.Width / 2.0, G.Y + G.Height / 2.0);
         Assert (Links_Clicked = 1 and then not Shown ("Body"),
                 "a link in a summary is followed, not toggled");
      end;
      Passes := T.Layout_Pass_Count (W);
      Click_Summary;
      Assert (Shown ("Body") and then T.Layout_Pass_Count (W) = Passes + 1,
              "a click on the summary opens it, laid out again once");
      Assert (Links_Clicked = 1, "no link callback for a summary");

      declare
         After_Y : constant Adi.Core.Pixel_Type :=
           Adi.Widget.Get_Item (+W, Text_Item ("After")).Geometry.Y;
         A : constant Adi.Core.Rectangle := Summary_Area (1);
      begin
         --  Pressed on the summary, released elsewhere: nothing.
         Adi.Widget.On_Mouse_Down
           (+W, X => A.X + A.Width - 4.0, Y => A.Y + 2.0, Button => Adi.Core.Left_Button,
            Clicks => 1);
         Adi.Widget.On_Mouse_Up (+W, X => A.X + 2.0, Y => After_Y + 2.0,
                                 Button => Adi.Core.Left_Button);
         Rebuild;
         Assert (Shown ("Body"), "a press that leaves the summary does not toggle");
         Click (A.X + 2.0, After_Y + 2.0);
         Assert (Shown ("Body"), "a click elsewhere does not toggle");
      end;

      Click_Summary;
      Assert (not Shown ("Body"), "closed again");

      --  The made summary toggles too.
      Lay_Out ("<details><p>Body</p></details>");
      Click_Summary;
      Assert (Shown ("Body") and then Shown ("Details"), "a made summary opens its details");

      --  Nested: the inner summary toggles the inner details alone.
      Lay_Out ("<details open><summary>Outer</summary>"
               & "<details><summary>Inner</summary><p>Deep</p></details><p>Shallow</p></details>");
      Assert (Summary_Areas = 2, "two summaries shown");
      Click_Summary (2);
      Assert (Shown ("Deep") and then Shown ("Shallow"), "the inner opens");
      Click_Summary (1);
      Assert (not Shown ("Deep") and then not Shown ("Inner"), "the outer closes over it");
      Click_Summary (1);
      Assert (Shown ("Deep"), "and opens to it as it was");

      --  A summary laid out otherwise than as a block toggles too.
      for Form of Summary_Forms loop
         Lay_Out ("<style>" & To_String (Form) & "</style>"
                  & "<details><summary>Sum <a href='y'>in</a></summary><p>Body</p></details>");
         declare
            A : constant Adi.Core.Rectangle := Summary_Area (1);
         begin
            Assert (Summary_Areas >= 1 and then A.Width > 0.0 and then A.Height > 0.0,
                    To_String (Form) & ": the summary answers clicks");
         end;
         Click_Summary (At_Start => True);
         Assert (Shown ("Body"), To_String (Form) & ": a click opens it");
         Click_Summary (At_Start => True);
         Assert (not Shown ("Body"), To_String (Form) & ": and closes it");
         declare
            L : constant Natural := Text_Item ("in");
            G : constant Adi.Core.Rectangle :=
              (if L = 0 then (0.0, 0.0, 0.0, 0.0) else Adi.Widget.Get_Item (+W, L).Geometry);
            Before : constant Natural := Links_Clicked;
         begin
            Click (G.X + G.Width / 2.0, G.Y + G.Height / 2.0);
            Assert (L > 0 and then Links_Clicked = Before + 1 and then not Shown ("Body"),
                    To_String (Form) & ": a link inside it is followed");
         end;
      end loop;

      --  A new document starts from what it says.
      Lay_Out ("<details><summary>Sum</summary><p>Body</p></details>");
      Click_Summary;
      Lay_Out ("<details><summary>Sum</summary><p>Body</p></details>");
      Assert (not Shown ("Body"), "Set_HTML starts closed again");
   end Test_Toggle;

   procedure Test_Hidden_Content_Loads_Nothing is
   begin
      Section ("hidden content");
      HV.Set_On_Load_Asset_Result (W, Load_Asset'Unrestricted_Access);
      Assets_Asked := 0;
      Lay_Out ("<details><summary>Sum</summary><img src='hidden.png'></details>");
      Assert (Assets_Asked = 0, "a closed details element's images are not asked for");
      Click_Summary;
      Assert (Assets_Asked > 0, "once open, they are");
      HV.Set_On_Load_Asset_Result (W, null);
   end Test_Hidden_Content_Loads_Nothing;

   --  Tab among a document's links and summaries, and Enter and Space on
   --  them, the view between two fields in a window.
   procedure Test_Keyboard_Focus is
      use Adi.CSS_Styles;
      use Adi.SDL.Events;
      use Adi.Window;
      use type Adi.Widget.Widget_Handle;
      use type T.Layout_Pass_Counter;
      use type HV.Failure_Stage;
      V        : constant HV.Html_View_Handle := HV.Create_Handle;
      Root     : constant Adi.Widget.Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Before   : constant Adi.Widget.Widget_Handle :=
        Adi.Widget.Text_Input."+" (Adi.Widget.Text_Input.Create_Handle);
      After    : constant Adi.Widget.Widget_Handle :=
        Adi.Widget.Text_Input."+" (Adi.Widget.Text_Input.Create_Handle);
      Win      : Window_Handle := Create_Window_Handle ("Keyboard", (300.0, 300.0));
      Followed : Unbounded_String;

      --  What following a link does besides.
      type Consequence is (Nothing, Replaced, Cleared);
      Then_It : Consequence := Nothing;

      procedure On_Link (Self : HV.Html_View_Handle; Href : String) is
      begin
         case Then_It is
            when Nothing  => null;
            when Replaced => HV.Set_HTML (Self, "<a href='new'>new</a>");
            when Cleared  => HV.Clear (Self);
         end case;
         Append (Followed, Href & ";");
      end On_Link;

      procedure Show (HTML : String) is
      begin
         HV.Set_HTML (V, "<style>body, p { margin: 0; font-size: 20px }</style>" & HTML);
         Render (Win);
      end Show;

      procedure Key
        (Code : SDL_Scancode; Mods : SDL_Keymod := 0; Repeat : Boolean := False) is
      begin
         On_Key_Down (Win, Code, 0, Mods, Repeat);
         Render (Win);
      end Key;

      procedure Tab is
      begin
         Key (SDL_SCANCODE_TAB);
      end Tab;
      procedure Back is
      begin
         Key (SDL_SCANCODE_TAB, SDL_KMOD_SHIFT);
      end Back;

      --  Enter follows Want, "" for no link.
      procedure At_Link (Want, What : String) is
      begin
         Followed := Null_Unbounded_String;
         Key (SDL_SCANCODE_RETURN);
         Assert (To_String (Followed) = (if Want = "" then "" else Want & ";"),
                 What & ": """ & To_String (Followed) & """");
      end At_Link;

      --  The text item holding Needle, or 0.
      function Item_Of (Needle : String) return Natural is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+V) loop
            if Adi.Widget.Get_Item (+V, I).Kind = Adi.Widget.Text_Item
              and then Index (Adi.Widget.Get_Item (+V, I).Text_Content, Needle) > 0
            then
               return I;
            end if;
         end loop;
         return 0;
      end Item_Of;

      procedure Click (Needle : String) is
         G : constant Adi.Core.Rectangle :=
           Adi.Widget.Get_Item (+V, Item_Of (Needle)).Geometry;
      begin
         On_Mouse_Down (Win, G.X + 3.0, G.Y + 10.0, Adi.Core.Left_Button, 1);
         On_Mouse_Up (Win, G.X + 3.0, G.Y + 10.0, Adi.Core.Left_Button);
         Render (Win);
      end Click;

      function Shown (Needle : String) return Boolean is (Item_Of (Needle) > 0);

      function Red (Needle : String) return Boolean is
         C : constant Color_Value :=
           Ref (Adi.Widget.Get_Item (+V, Item_Of (Needle)).Computed_Style).Color;
      begin
         return C.Kind = RGB and then C.R = 255;
      end Red;

      --  The boxes drawn with an outline.
      function Outlines return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+V) loop
            if Adi.Widget.Get_Item (+V, I).Kind = Adi.Widget.Panel_Item
              and then Ref (Adi.Widget.Get_Item (+V, I).Computed_Style).Outline_Style = Outline_Solid
            then
               N := N + 1;
            end if;
         end loop;
         return N;
      end Outlines;

      function Offset return Adi.Core.Pixel_Type is (Adi.Widget.Get_Scroll_Offset_Y (+V));

      Rules  : constant String :=
        "<style>a:focus { color: rgb(255, 0, 0) } a:focus-visible { outline: 2px solid }"
        & " p:focus-within { color: rgb(255, 0, 0) }</style>";
      Passes : T.Layout_Pass_Counter;
   begin
      Section ("links and summaries by keyboard");
      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Assert (Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO)), "the dummy driver starts");
      Adi.Widget.Set_Part_Style
        (+V, Adi.Widget.Main_Part,
         Adi.Widget_Styles.From
           (Style_Rules'(Overflow_Y => Set (Overflow_Auto), Height => Set (Size (Px (100.0))),
                         others => <>)).Build);
      HV.Connect_Link_Click (V, On_Link'Unrestricted_Access);
      Adi.Widget.Add_Child (Root, Before);
      Adi.Widget.Add_Child (Root, +V);
      Adi.Widget.Add_Child (Root, After);
      Set_Root (Win, Root);

      Show ("<p><a href='one'><b>o</b>ne</a> <a>none</a> <a href='skip' tabindex='-1'>skip</a>"
            & " <a href='two'>two</a></p><details><summary>sum</summary><a href='in'>in</a></details>"
            & "<p><a href='hid' style='visibility: hidden'>hid</a>"
            & " <a href='clear' style='opacity: 0'>clear</a>"
            & " <a href='first' tabindex='1'>first</a></p>"
            & "<details><a href='made'>made</a></details>");
      Set_Focus (Win, Before);
      Tab;
      Assert (Get_Focus_Handle (Win) = +V, "Tab enters the view");
      At_Link ("first", "at the lowest positive tabindex");
      Tab;
      At_Link ("one", "then the first link");
      Tab;
      At_Link ("two", "an a without href or with a negative tabindex passed over");
      Tab;
      Key (SDL_SCANCODE_RETURN);
      Assert (Shown ("in"), "Enter opens a summary's details");
      Key (SDL_SCANCODE_RETURN, Repeat => True);
      Assert (Shown ("in"), "held down, once");
      Tab;
      At_Link ("in", "whose links come next");
      Back;
      Key (SDL_SCANCODE_SPACE);
      Assert (not Shown ("in"), "Space closes it");
      Tab;
      At_Link ("clear", "a transparent link takes the focus, a hidden one does not");
      Tab;
      Key (SDL_SCANCODE_SPACE);
      Assert (Shown ("made"), "a summary the page does not write is one too");
      Key (SDL_SCANCODE_SPACE);
      Tab;
      Assert (Get_Focus_Handle (Win) = After, "past the last, the next widget");
      Back;
      Assert (Get_Focus_Handle (Win) = +V, "Shift+Tab enters the view");
      Key (SDL_SCANCODE_SPACE);
      Assert (Shown ("made"), "at the last");
      Key (SDL_SCANCODE_SPACE);
      for Step in 1 .. 4 loop
         Back;
      end loop;
      At_Link ("one", "and goes back through them");
      Back;
      At_Link ("first", "to the first");
      Back;
      Assert (Get_Focus_Handle (Win) = Before, "and out before it");

      Show ("<p><a href='one'>one</a> <a href='two'>two</a> mid <a href='three'>three</a></p>"
            & "<div style='height: 400px'></div><h1 id='far'>far</h1><a href='four' id='four'>four</a>"
            & "<div style='height: 400px'></div>");
      Click ("mid");
      Tab;
      At_Link ("three", "Tab goes on from a click");
      Click ("mid");
      Back;
      At_Link ("two", "either way");
      At_Link ("two", "and stays there");
      Click ("one");
      Tab;
      At_Link ("two", "from a link clicked too");
      Followed := Null_Unbounded_String;
      Key (SDL_SCANCODE_SPACE);
      Assert (Offset > 0.0 and then Length (Followed) = 0, "Space on a link scrolls");
      Assert (HV.Scroll_To_Id (V, ""), "to the top");
      Tab;
      Assert (Offset = 0.0, "a link in view is not scrolled to");
      for Step in 1 .. 3 loop
         Tab;
      end loop;
      declare
         G : constant Adi.Core.Rectangle :=
           Adi.Widget.Get_Item (+V, Item_Of ("four")).Geometry;
         Area : constant Adi.Core.Rectangle := Adi.Widget.Get_Geometry (+V);
      begin
         Assert (Offset > 300.0 and then G.Y >= Area.Y and then G.Y + G.Height <= Area.Y + Area.Height,
                 "one below is scrolled into view:" & Offset'Image);
      end;
      Assert (HV.Scroll_To_Id (V, "far"), "a jump");
      Render (Win);
      At_Link ("", "takes the focus from a link");
      Tab;
      At_Link ("four", "and Tab goes on from there");
      Assert (HV.Scroll_To_Id (V, "") and then HV.Scroll_To_Id (V, "four"), "a jump to a link");
      Render (Win);
      At_Link ("four", "focuses it");

      HV.Set_Selectable (V, False);
      Click ("four");
      Back;
      At_Link ("three", "a view not selectable has its links focused");
      HV.Set_Selectable (V, True);

      Show ("<p>in <a href='one'>one</a></p><p>out <a href='two'>two</a></p>");
      Passes := T.Layout_Pass_Count (V);
      Click ("one");
      Tab;
      Tab;
      Back;
      Assert (T.Layout_Pass_Count (V) = Passes, "a sheet without :focus is laid out no more");

      Show (Rules & "<p>in <a href='one'>one</a></p><p>out <a href='two'>two</a></p>");
      Click ("one");
      Assert (Red ("one") and then Red ("in") and then not Red ("two") and then not Red ("out"),
              ":focus and :focus-within match a link clicked");
      Assert (Outlines = 0, ":focus-visible does not");
      Tab;
      Assert (Red ("two") and then Red ("out") and then not Red ("one") and then Outlines = 1,
              "it does one Tab reached, drawing its outline");
      Set_Focus (Win, After);
      Render (Win);
      Assert (not Red ("two") and then Outlines = 0, "none while the view has not the focus");
      Set_Focus (Win, +V);
      HV.Set_Content_Scale (V, 1.5);
      Render (Win);
      Assert (Red ("two") and then Outlines = 1, "again once it has, laid out at another scale");
      At_Link ("two", "still focused");
      Show (Rules & "<p>in <a href='one'>one</a></p><p>out <a href='two'>two</a></p>");
      Assert (not Red ("two") and then not Red ("one"), "a new document has none");
      At_Link ("", "to follow");
      Tab;
      At_Link ("one", "and starts from its first");

      declare
         G : constant Adi.Core.Rectangle := Adi.Widget.Get_Item (+V, Item_Of ("two")).Geometry;
      begin
         HV.Set_HTML (V, "<p>short</p>");
         On_Mouse_Down (Win, G.X + 3.0, G.Y + 10.0, Adi.Core.Left_Button, 1);
         On_Mouse_Up (Win, G.X + 3.0, G.Y + 10.0, Adi.Core.Left_Button);
      end;
      Render (Win);
      Tab;
      Assert (Get_Focus_Handle (Win) = After,
              "a link pressed as another document is set focuses nothing in it");

      Show ("<p><a href='one' style='visibility: hidden'>one<b style='visibility: visible'>b</b></a>"
            & " <a href='two'><b style='visibility: hidden'>two</b>c</a></p>");
      Set_Focus (Win, Before);
      Tab;
      At_Link ("two", "a hidden link is passed over though a child shows, not a shown one");

      for What in Replaced .. Cleared loop
         Show ("<p><a href='one'>one</a> <a href='two'>two</a></p>");
         Set_Focus (Win, Before);
         Tab;
         Then_It := What;
         At_Link ("one", "a link whose callback leaves the document " & What'Image);
         Then_It := Nothing;
         Assert (HV.Last_Failure (V).Stage = HV.No_Failure, "without a failure");
         At_Link ("", "with nothing focused");
         Tab;
         At_Link ((if What = Replaced then "new" else ""), "and Tab at its first link, if any");
      end loop;

      Show ("<p><a href='one'>one</a> <a href='two'>two</a></p>");
      Set_Focus (Win, Before);
      Tab;
      Adi.Widget.Set_Visible (+V, False);
      Tab;
      Assert (Get_Focus_Handle (Win) = Before,
              "Tab leaves a view hidden since the last frame, as any widget, for the first");
      Adi.Widget.Set_Visible (+V, True);
      Render (Win);

      Adi.Widget.Set_Visible (Before, False);
      Adi.Widget.Set_Visible (After, False);
      Show ("<p><a href='one'>one</a> <a href='two'>two</a></p>");
      Tab;
      Tab;
      Tab;
      At_Link ("one", "past the last of the only widget, its first");
      Back;
      At_Link ("two", "and round the other way");
      Destroy (Win);
   end Test_Keyboard_Focus;

begin
   Start_Suite ("Html View Details Test");
   --  Made before Start_Suite set the tests' policy.
   HV.Set_Failure_Policy (W, HV.Propagate);
   Test_Static;
   Test_Styling;
   Test_Toggle;
   Test_Hidden_Content_Loads_Nothing;
   declare
      Handle : Adi.Widget.Widget_Handle := +W;
   begin
      Adi.Widget.Destroy (Handle);
   end;
   Test_Keyboard_Focus;

   Finish;
end Html_View_Details_Test;
