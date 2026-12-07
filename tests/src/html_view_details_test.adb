pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Core;
with Adi.CSS_Styles;
with Adi.Image;
with Adi.Resolved_Styles; use Adi.Resolved_Styles;
with Adi.Widget;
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
   Finish;
end Html_View_Details_Test;
