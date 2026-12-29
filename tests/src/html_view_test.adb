pragma Ada_2022;

with Ada.Calendar;
with Ada.Containers.Vectors;
with Ada.Environment_Variables;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.UTF_Encoding.Wide_Wide_Strings;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.CSS_Calc;
with Adi.CSS_Styles;
with Adi.Core;
with Adi.Font;
with Adi.Image;
with Adi.Layout_Util;
with Adi.OS;
with Adi.SDL;
with Adi.SDL.Events;
with Adi.SDL.Render;
with Adi.SDL.Surface;
with Adi.SDL.TTF;
with Adi.Resolved_Styles; use Adi.Resolved_Styles;
with Adi.Widget_Styles;
with Adi.Widget;
with Adi.CSS_Parser.Testing;
with Adi.Line_Breaks;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Adi.Window;
with Interfaces.C;
with Test_Support; use Test_Support;

procedure Html_View_Test is
   package WW_Encode renames Ada.Strings.UTF_Encoding.Wide_Wide_Strings;

   use type Adi.CSS_Styles.Color_Kind;
   use type Adi.CSS_Styles.Named_Color;
   use type Adi.CSS_Styles.CSS_Unit;
   use type Adi.CSS_Styles.Text_Decoration_Value;
   use type Adi.Core.Pixel_Type;
   use type Adi.Widget.Part_Kind;
   use type Adi.Image.Image_Handle;
   use type Adi.Widget.Html_View.Html_View_Handle;

   UTF8_Disc : constant String :=
     WW_Encode.Encode
       (Item => Wide_Wide_String'("•"),
        Output_BOM => False);
   UTF8_Square : constant String :=
     WW_Encode.Encode
       (Item => Wide_Wide_String'("■"),
        Output_BOM => False);

   function Find_Text_Item_Index
     (W      : Adi.Widget.Html_View.Html_View_Handle;
      Needle : String) return Natural
   is
      use type Adi.Widget.Item_Kind;
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item
              and then Ada.Strings.Fixed.Index (To_String (It.Text_Content), Needle) > 0
            then
               return I;
            end if;
         end;
      end loop;

      return 0;
   end Find_Text_Item_Index;

   function Line_Item
     (H : Adi.Widget.Html_View.Html_View_Handle; I : Positive) return Adi.Widget.Item
     renames Adi.Widget.Html_View.Testing.Line_Item;

   function Find_Link_Text_Item_Index
     (W      : Adi.Widget.Html_View.Html_View_Handle;
      Needle : String) return Natural
   is
      use type Adi.Widget.Item_Kind;
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item
              and then It.Part = Adi.Widget.Indicator_Part
              and then Ada.Strings.Fixed.Index (To_String (It.Text_Content), Needle) > 0
            then
               return I;
            end if;
         end;
      end loop;

      return 0;
   end Find_Link_Text_Item_Index;

   function Find_Exact_Text_Item_Index
     (W      : Adi.Widget.Html_View.Html_View_Handle;
      Needle : String) return Natural
   is
      use type Adi.Widget.Item_Kind;
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item
              and then To_String (It.Text_Content) = Needle
            then
               return I;
            end if;
         end;
      end loop;

      return 0;
   end Find_Exact_Text_Item_Index;

   function Find_First_Image_Item_Index
     (W : Adi.Widget.Html_View.Html_View_Handle) return Natural
   is
      use type Adi.Widget.Item_Kind;
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Image_Item then
               return I;
            end if;
         end;
      end loop;

      return 0;
   end Find_First_Image_Item_Index;

   function Has_Image_Item_Before
     (W    : Adi.Widget.Html_View.Html_View_Handle;
      Text : String) return Boolean
   is
      use type Adi.Widget.Item_Kind;
      Text_Idx : constant Natural := Find_Text_Item_Index (W, Text);
   begin
      if Text_Idx = 0 then
         return False;
      end if;
      for I in 1 .. Text_Idx - 1 loop
         declare
            It : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Image_Item then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Has_Image_Item_Before;

   function Is_RGB
     (C       : Adi.CSS_Styles.Color_Value;
      R, G, B : Natural) return Boolean
   is
   begin
      if C.Kind = Adi.CSS_Styles.RGB then
         return C.R = R and then C.G = G and then C.B = B;
      elsif C.Kind = Adi.CSS_Styles.RGBA then
         return C.RA = R and then C.GA = G and then C.BA = B;
      end if;

      return False;
   end Is_RGB;

   function Is_Named_Color
     (C    : Adi.CSS_Styles.Color_Value;
      Name : Adi.CSS_Styles.Named_Color) return Boolean
   is
   begin
      return C.Kind = Adi.CSS_Styles.Named and then C.Name = Name;
   end Is_Named_Color;

   function Nearly_Equal
     (L, R : Adi.Core.Pixel_Type;
      Eps  : Adi.Core.Pixel_Type := 0.5) return Boolean
   is
      Diff : constant Adi.Core.Pixel_Type := (if L > R then L - R else R - L);
   begin
      return Diff <= Eps;
   end Nearly_Equal;

   function Read_File (Path : String) return String is
      F      : File_Type;
      Buffer : String (1 .. 1024);
      Last   : Natural;
      Out_S  : Unbounded_String := Null_Unbounded_String;
      First  : Boolean := True;
   begin
      Open (F, In_File, Path);
      while not End_Of_File (F) loop
         Get_Line (F, Buffer, Last);
         if not First then
            Append (Out_S, ASCII.LF);
         end if;
         if Last > 0 then
            Append (Out_S, Buffer (1 .. Last));
         end if;
         First := False;
      end loop;
      Close (F);
      return To_String (Out_S);
   end Read_File;

   procedure Test_Set_Get_Clear is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      HTML : constant String :=
        "<div><h1>Doc</h1><p>Hello <a href='https://example.com'>world</a></p></div>";
   begin
      Put_Line ("Test: Set/Get/Clear");

      Assert (Adi.Widget.Html_View.Is_Valid (W), "Create_Handle returns valid handle");

      Adi.Widget.Html_View.Set_HTML (W, HTML);
      Assert
        (Adi.Widget.Html_View.Get_HTML (W) = HTML,
         "Set_HTML/Get_HTML roundtrip preserves source");

      Adi.Widget.Html_View.Clear (W);
      Assert
        (Adi.Widget.Html_View.Get_HTML (W) = "",
         "Clear resets source to empty string");

      New_Line;
   end Test_Set_Get_Clear;

   procedure Test_Callback_Registration_And_Mouse_Safety is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Link_Clicked : Boolean := False;

      procedure On_Link_Click
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         Href : String)
      is
         pragma Unreferenced (Self, Href);
      begin
         Link_Clicked := True;
      end On_Link_Click;

      function On_Load_Asset
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         URI  : String) return Adi.Widget.Html_View.Asset_Result
      is
         pragma Unreferenced (Self, URI);
      begin
         return (State => Adi.Widget.Html_View.Pending);
      end On_Load_Asset;
   begin
      Put_Line ("Test: Callback registration and mouse safety");

      Adi.Widget.Html_View.Connect_Link_Click
        (W, On_Link_Click'Unrestricted_Access);
      Adi.Widget.Html_View.Set_On_Load_Asset_Result
        (W, On_Load_Asset'Unrestricted_Access);

      Adi.Widget.Html_View.Set_HTML
        (W, "<p>safe <a href='https://example.com'>click</a> path</p>");

      --  No layout/build performed in this smoke test; these calls should
      --  remain safe and not raise.
      Adi.Widget.On_Mouse_Down
        (+W, X => 0.0, Y => 0.0, Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Move (+W, X => 0.0, Y => 0.0);
      Adi.Widget.On_Mouse_Up
        (+W, X => 0.0, Y => 0.0, Button => Adi.Core.Left_Button);

      Assert
        (not Link_Clicked,
         "no link callback without laid out link fragments");

      New_Line;
   end Test_Callback_Registration_And_Mouse_Safety;

   procedure Test_Embedded_And_Linked_CSS is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Resource_Hits : Natural := 0;
      Asset_Hits    : Natural := 0;

      function On_Load_Resource
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         URI  : String) return String
      is
         pragma Unreferenced (Self);
      begin
         if URI = "app://tests/theme.css" then
            Resource_Hits := Resource_Hits + 1;
            return "a { color: rgb(20, 80, 180); } strong { font-weight: 700; }";
         end if;
         return "";
      end On_Load_Resource;

      function On_Load_Asset
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         URI  : String) return Adi.Widget.Html_View.Asset_Result
      is
         pragma Unreferenced (Self);
      begin
         if URI = "app://tests/image.png" then
            Asset_Hits := Asset_Hits + 1;
         end if;
         return (State => Adi.Widget.Html_View.Pending);
      end On_Load_Asset;
   begin
      Put_Line ("Test: Embedded style and linked stylesheet");

      Adi.Widget.Html_View.Set_On_Load_Resource
        (W, On_Load_Resource'Unrestricted_Access);
      Adi.Widget.Html_View.Set_On_Load_Asset_Result
        (W, On_Load_Asset'Unrestricted_Access);

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<link rel='stylesheet' href='app://tests/theme.css'>" &
         "<style>h1 { font-size: 28px; }</style>" &
         "<h1>Title</h1><p><strong>strong</strong> and <a href='x'>link</a> " &
         "<img src='app://tests/image.png' alt='img'></p>");

      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 320.0));
      Adi.Widget.Build_Items (+W);

      Assert (Resource_Hits = 1, "link rel stylesheet uses resource callback exactly once");
      Assert (Asset_Hits = 1, "img src uses asset callback during build");

      New_Line;
   end Test_Embedded_And_Linked_CSS;

   --  A callback that owns what it hands out, and lets it go. The view
   --  keeps only a view, so releasing has to reach it.
   Reload_Owner : Adi.Image.Image_Owner;
   Reload_Hits  : Natural := 0;

   function Reload_Asset
     (Self : Adi.Widget.Html_View.Html_View_Handle;
      URI  : String) return Adi.Widget.Html_View.Asset_Result
   is
      pragma Unreferenced (Self);
      Q : constant Character := '"';
   begin
      if URI /= "app://tests/reload.svg" then
         return (State => Adi.Widget.Html_View.Pending);
      end if;

      Reload_Hits := Reload_Hits + 1;
      Reload_Owner := Adi.Image.Load_SVG_From_String
        ("<svg xmlns=" & Q & "http://www.w3.org/2000/svg" & Q
         & " width=" & Q & "8" & Q & " height=" & Q & "8" & Q & ">"
         & "<rect width=" & Q & "8" & Q & " height=" & Q & "8" & Q
         & "/></svg>");
      return (State => Adi.Widget.Html_View.Available, Image => Adi.Image.To_Handle (Reload_Owner));
   end Reload_Asset;

   procedure Test_Released_Asset_Is_Asked_For_Again is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      First_Seen : Adi.Image.Image_Handle;
   begin
      Put_Line ("Test: a released callback image is asked for again");

      Adi.Widget.Html_View.Set_On_Load_Asset_Result
        (W, Reload_Asset'Unrestricted_Access);
      Adi.Widget.Html_View.Set_HTML
        (W, "<p><img src='app://tests/reload.svg' alt='r'></p>");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 200.0, Height => 100.0));

      Adi.Widget.Build_Items (+W);
      Assert (Reload_Hits = 1, "the callback answers once");
      First_Seen := Adi.Image.To_Handle (Reload_Owner);
      Assert (Adi.Image.Is_Valid (First_Seen), "with a live image");

      --  Built again while it is still owned; re-laid out first so this actually re-resolves rather than reusing a clean layout.
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 220.0, Height => 100.0));
      Adi.Widget.Build_Items (+W);
      Assert (Reload_Hits = 1, "and is not asked again while it holds");

      Adi.Image.Release (Reload_Owner);
      Assert (not Adi.Image.Is_Valid (First_Seen),
              "releasing the owner stales the view the cache holds");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 240.0, Height => 100.0));
      Adi.Widget.Build_Items (+W);
      Assert (Reload_Hits = 2,
              "The view asks again rather than keeping the stale entry:"
              & " it never owned the image, so asking is the only way it"
              & " can get one back");
      Assert (Adi.Image.Is_Valid (Adi.Image.To_Handle (Reload_Owner)),
              "and what it gets is a live image again");
      Assert (Adi.Image.To_Handle (Reload_Owner) /= First_Seen,
              "of a later generation than the one that went");

      Adi.Image.Release (Reload_Owner);
      New_Line;
   end Test_Released_Asset_Is_Asked_For_Again;

   --  A callback with nothing to give yet, as while a fetch runs, and
   --  the image it has once the fetch is done.
   Late_Owner : Adi.Image.Image_Owner;
   Late_Ready : Boolean := False;
   Late_Hits  : Natural := 0;

   function Late_Asset
     (Self : Adi.Widget.Html_View.Html_View_Handle;
      URI  : String) return Adi.Widget.Html_View.Asset_Result
   is
      pragma Unreferenced (Self, URI);
   begin
      Late_Hits := Late_Hits + 1;
      return (if Late_Ready
              then (State => Adi.Widget.Html_View.Available, Image => Adi.Image.To_Handle (Late_Owner))
              else (State => Adi.Widget.Html_View.Pending));
   end Late_Asset;

   procedure Test_Assets_Changed_Asks_Again is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Q : constant Character := '"';

      function Has_Image return Boolean is
        (for some I in 1 .. Adi.Widget.Item_Count (+W) =>
           Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Image_Item));
   begin
      Put_Line ("Test: Assets_Changed asks again for missing images");
      Adi.Widget.Html_View.Set_On_Load_Asset_Result (W, Late_Asset'Unrestricted_Access);
      Adi.Widget.Html_View.Set_HTML
        (W, "<p><img src='late.svg' alt='waiting'></p>"
            & "<div style='height: 600px'></div><p>end</p>");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 200.0, Height => 100.0));
      Adi.Widget.Build_Items (+W);
      Assert (not Has_Image, "nothing to show while the image is on its way");
      Assert (Find_Text_Item_Index (W, "waiting") > 0, "but its alt text");

      Adi.Widget.Set_Scroll_Offset_Y (+W, 20.0);
      Adi.Widget.Build_Items (+W);
      declare
         Asked : constant Natural := Late_Hits;
      begin
         Late_Owner := Adi.Image.Load_SVG_From_String
           ("<svg xmlns=" & Q & "http://www.w3.org/2000/svg" & Q
            & " width=" & Q & "8" & Q & " height=" & Q & "8" & Q & ">"
            & "<rect width=" & Q & "8" & Q & " height=" & Q & "8" & Q & "/></svg>");
         Late_Ready := True;
         Adi.Widget.Build_Items (+W);
         Assert (Late_Hits = Asked, "an unchanged view does not ask again on its own");

         Adi.Widget.Html_View.Assets_Changed (W);
         Adi.Widget.Build_Items (+W);
         Assert (Late_Hits > Asked, "Assets_Changed asks again");
      end;
      Assert (Has_Image, "and the image that arrived is shown");
      Assert (abs (Adi.Widget.Get_Scroll_Offset_Y (+W) - 20.0) < 0.01,
              "where the reader had scrolled to");

      Adi.Image.Release (Late_Owner);
      New_Line;
   end Test_Assets_Changed_Asks_Again;

   procedure Test_Script_And_Title_Are_Not_Content is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
   begin
      Put_Line ("Test: script and title text is not content");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 200.0));
      Adi.Widget.Html_View.Set_HTML
        (W, "<html><head><title>Page title</title>"
            & "<script>if (a < b && c > d) { document.write('<p>injected</p>'); }</script>"
            & "</head><body><SCRIPT type='module'>var hidden = 1;</SCRIPT><p>visible</p></body></html>");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "visible") > 0, "the body's content shows");
      Assert (Find_Text_Item_Index (W, "title") = 0, "the title does not");
      Assert (Find_Text_Item_Index (W, "injected") = 0,
              "markup inside a script is not parsed");
      Assert (Find_Text_Item_Index (W, "hidden") = 0, "nor is any script's text shown");
      Assert (Find_Text_Item_Index (W, "document") = 0, "whatever its case");

      Adi.Widget.Html_View.Set_HTML
        (W, "<p>before</p><script>var x = '<p>after</p>';");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "before") > 0, "content before an unclosed script shows");
      Assert (Find_Text_Item_Index (W, "after") = 0 and then Find_Text_Item_Index (W, "var") = 0,
              "nothing of an unclosed script does");
      New_Line;
   end Test_Script_And_Title_Are_Not_Content;

   --  A document nested deeper than layout should recurse still lays out:
   --  past the cap no element opens, and the text goes on.
   procedure Test_Deep_Nesting_Is_Bounded is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Depth : constant := 50_000;
      --  Page-sized inputs, on the heap.
      Open  : constant Unbounded_String := Depth * "<div>";
   begin
      Put_Line ("Test: deep nesting is bounded");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 200.0));
      Adi.Widget.Html_View.Set_HTML (W, To_String (Open & "deepest" & "<p>sibling</p>"));
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "deepest") > 0, "the deepest text shows");
      Assert (Find_Text_Item_Index (W, "sibling") > 0, "and what follows it");

      --  A large document, set twice: what layout keeps per element is
      --  built for it each time without exhausting the stack.
      declare
         Many : constant Unbounded_String := 20_000 * "<p>x</p>";
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, To_String ("<style>p { color: red; }</style>" & Many & "<p>last</p>"));
         Adi.Widget.Build_Items (+W);
         Adi.Widget.Html_View.Set_HTML
           (W, To_String ("<style>p { color: red; }</style>" & Many & "<p>end</p>"));
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Get_Scroll_Max_Offset_Y (+W) > 100_000.0,
                 "a large document is laid out a second time");
      end;

      --  A closing tag for an element left unopened past the cap closes
      --  nothing that is open: what follows stays as deep as it was.
      declare
         Opens  : constant String := To_String (300 * "<div style='padding-left: 1px'>");
         Closes : constant String := To_String (44 * "</div>");
      begin
         Adi.Widget.Html_View.Set_HTML (W, Opens & "<p>deeptext</p>" & Closes & "<p>midtext</p>");
         Adi.Widget.Build_Items (+W);
         --  Past the cap the paragraphs are not opened either, so both
         --  words share a line at the depth the cap stopped at.
         Assert (Find_Text_Item_Index (W, "midtext") > 0
                 and then Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "midtext")).Geometry.X
                          >= Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "deeptext")).Geometry.X,
                 "closing tags of unopened elements leave the open ones open");
      end;

      --  An element past the cap is closed with what closes its open
      --  ancestors: a later element of its name opens and closes as usual.
      declare
         Opens : constant String := To_String (300 * "<div style='padding-left: 1px'>");
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<p>firsttext</p><section>" & Opens & "<p>deeptext</p></section>"
               & "<div style='padding-left: 50px'>indented</div><p>aftertext</p>");
         Adi.Widget.Build_Items (+W);
         Assert (Find_Text_Item_Index (W, "aftertext") > 0
                 and then Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "aftertext")).Geometry.X
                          = Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "firsttext")).Geometry.X,
                 "an element closed by an ancestor's end leaves later ones to close");
      end;

      --  A closing tag past the cap closes the unopened elements inside
      --  the one it names, and still nothing open.
      declare
         Opens  : constant String := To_String (300 * "<div style='padding-left: 1px'>");
         Closes : constant String := To_String (44 * "</div>");
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, Opens & "<p>deeptext</p><span><i>" & Closes & "<p>midtext</p>");
         Adi.Widget.Build_Items (+W);
         Assert (Find_Text_Item_Index (W, "midtext") > 0
                 and then Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "midtext")).Geometry.X
                          >= Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "deeptext")).Geometry.X,
                 "unopened elements inside the one closed do not close open ones");
      end;

      --  An end tag past the cap closes the innermost element left
      --  unopened of its name, in any case, and no other: not one whose
      --  name hashes alike (Ada.Strings.Hash: "x@a@z", "xaba;"), nor one
      --  open of its name. Each text's level below body in the tree: the
      --  deepest open is 255.
      declare
         Opens : constant String := To_String (300 * "<div>");
         --  An end tag of no rule of its own reaches past these.
         Spans : constant String := To_String (300 * "<span>");

         function Level (Text : String) return Integer is
            Tree : constant String := Adi.Widget.Html_View.Testing.Document_Tree (W);
            At_Text : constant Natural := Ada.Strings.Fixed.Index (Tree, """" & Text & """");
            First   : Natural := At_Text;
         begin
            if At_Text = 0 then
               return -1;
            end if;
            while First > Tree'First and then Tree (First - 1) /= ASCII.LF loop
               First := First - 1;
            end loop;
            return (At_Text - First) / 2;
         end Level;
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<x@a@z>" & Spans & "<x@a@z></xaba;></x@a@z>deep1</x@a@z>top1");
         Assert (Level ("deep1") = 255 and then Level ("top1") = 0,
                 "an end tag closes no element left unopened whose name hashes alike:"
                 & Level ("deep1")'Image & Level ("top1")'Image);
         Adi.Widget.Html_View.Set_HTML
           (W, "<b>" & Opens & "<b><B><b></B>deep1</b>deep2</B>deep3</b>top1");
         Assert (Level ("deep1") = 255 and then Level ("deep2") = 255 and then Level ("deep3") = 255
                 and then Level ("top1") = 0,
                 "each end tag of a name left unopened several times closes one, in any case:"
                 & Level ("deep1")'Image & Level ("deep2")'Image & Level ("deep3")'Image & Level ("top1")'Image);
         Adi.Widget.Html_View.Set_HTML
           (W, "<x@a@z>" & Spans & "<i><x@a@z><xaba;></i>deep1</x@a@z>top1");
         Assert (Level ("deep1") = 255 and then Level ("top1") = 0,
                 "it closes those left unopened inside the one it closes: an end tag of their name"
                 & " then closes one open:" & Level ("deep1")'Image & Level ("top1")'Image);

         --  Closing an open element closes all left unopened and forgets
         --  their names: x and y, unopened again later, are filed afresh.
         --  255 spans open, 145 left unopened, x among them closed; the
         --  145 unopened spans close, then 5 open: t at level 250.
         Adi.Widget.Html_View.Set_HTML
           (W, "<i>" & Opens & "<x><y></i>" & To_String (400 * "<span>") & "<x></x></x>"
               & To_String (150 * "</span>") & "t");
         Assert (Level ("t") = 250,
                 "names left unopened inside an open element closed are forgotten:" & Level ("t")'Image);
         Adi.Widget.Html_View.Set_HTML
           (W, "<i>" & To_String (252 * "<div>") & "<svg><g><x><y></i>" & To_String (253 * "<div>")
               & "<svg><g><a><x></x></x>");
         Assert (Adi.Widget.Html_View.Testing.Inline_SVG_Source (W, 2) = "<svg><g><a><x></x></x></a></g></svg>",
                 "and SVG ones: " & Adi.Widget.Html_View.Testing.Inline_SVG_Source (W, 2));
      end;

      --  A form's end tag leaves what is open in it open, and in it: the
      --  tree is no deeper for it.
      Adi.Widget.Html_View.Set_HTML (W, To_String (400 * "<form><div></form>" & "deepest"));
      Assert (Adi.Widget.Html_View.Testing.Tree_Depth (W) = Adi.Widget.Html_View.Max_Depth - 1,
              "forms ended early nest no deeper:" & Adi.Widget.Html_View.Testing.Tree_Depth (W)'Image);

      --  Unmatched closing tags in bulk parse. No count sees the parser's
      --  work: a hang guard.
      declare
         Many  : constant Unbounded_String := 100_000 * "</x>";
         Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;
         use type Ada.Calendar.Time;
      begin
         Adi.Widget.Html_View.Set_HTML (W, To_String ("<div><p>a</p>" & Many & "<p>strayend</p></div>"));
         Assert (Ada.Calendar.Clock - Started < Hang_Guard,
                 "100k stray closing tags parse within the hang guard");
      end;
      New_Line;
   end Test_Deep_Nesting_Is_Bounded;

   procedure Test_Heading_Line_Height_Is_Local is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
   begin
      Put_Line ("Test: Heading line-height does not leak");

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>h1 { font-size: 44px; font-weight: 700; }</style>" &
         "<h1>Header</h1><p>normal1<br>normal2</p>");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 360.0));
      Adi.Widget.Build_Items (+W);
      Assert (True, "large heading with following paragraph builds successfully");
      New_Line;
   exception
      when E : others =>
         Assert
           (False,
            "heading + normal text build without exceptions ("
            & Ada.Exceptions.Exception_Name (E) & ")");
         New_Line;
   end Test_Heading_Line_Height_Is_Local;

   --  `initial` names a property and takes its initial value, where a
   --  property no rule names takes the parent's.
   procedure Test_Initial_Is_Not_Inherited is
      use Adi.CSS_Styles;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Found_K, Found_I : Boolean;
   begin
      Put_Line ("Test: initial is the initial value, not the parent's");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 300.0));
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>#p { font-size: 30px; font-weight: bold; font-style: italic;"
         & " text-align: center; white-space: pre; line-height: 3;"
         & " visibility: hidden; direction: rtl; list-style-type: square;"
         & " text-wrap-mode: nowrap; color: rgb(1, 2, 3) }"
         & " #i { font-size: initial; font-weight: initial; font-style: initial;"
         & " text-align: initial; white-space: initial; line-height: initial;"
         & " visibility: initial; direction: initial; list-style-type: initial;"
         & " text-wrap-mode: initial; color: initial }</style>"
         & "<div id='p'><p id='k'>kept</p><p id='i'>reset</p></div>");
      Adi.Widget.Build_Items (+W);
      declare
         K : constant Resolved_Style :=
           Adi.Widget.Html_View.Testing.Element_Style (W, "k", Found_K);
         I : constant Resolved_Style :=
           Adi.Widget.Html_View.Testing.Element_Style (W, "i", Found_I);
         D : constant Resolved_Style := Resolve (Empty_Style);
      begin
         Assert (Found_K and then Found_I, "both paragraphs have a style");
         Assert (K.Font_Size = Px (30) and then K.Font_Weight = Weight_Bold
                   and then K.Font_Style = Style_Italic
                   and then K.Text_Align = Text_Center
                   and then K.White_Space = WS_Pre
                   and then K.Line_Height = Line_Height (3.0)
                   and then K.Visibility = Visibility_Hidden
                   and then K.Direction = Dir_RTL
                   and then K.List_Style_Type.Kind = List_Style_Square
                   and then K.Text_Wrap_Mode = TWM_Nowrap
                   and then K.Color = RGB (1, 2, 3),
                 "a paragraph naming none of them inherits each");
         Assert (I.Font_Size = Default_Font_Size, "font-size: initial is medium");
         Assert (I.Font_Weight = Default_Font_Weight, "font-weight: initial");
         Assert (I.Font_Style = Default_Font_Style, "font-style: initial");
         Assert (I.Text_Align = Default_Text_Align, "text-align: initial");
         Assert (I.White_Space = Default_White_Space, "white-space: initial");
         Assert (I.Line_Height = Default_Line_Height, "line-height: initial");
         Assert (I.Visibility = Visibility_Visible, "visibility: initial");
         Assert (I.Direction = Dir_LTR, "direction: initial");
         Assert (I.List_Style_Type = Default_List_Style_Type,
                 "list-style-type: initial");
         Assert (I.Text_Wrap_Mode = Default_Text_Wrap_Mode, "text-wrap-mode: initial");
         Assert (I.Color = D.Color, "color: initial is the root's color");
      end;

      --  `inherit`, and `unset` of what inherits, take the parent's over
      --  every rule beneath, the default sheet's among them.
      Adi.Widget.Html_View.Set_Default_Stylesheet_String
        (W, "h2 { font-size: 24px; font-weight: bold; white-space: pre; margin: 5px }");
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { font-size: 16px } h2 { font-size: inherit } "
            & "#b { font: inherit; white-space: unset; margin: unset } "
            & "#c { font-size: 20px } .d { font-size: inherit !important } #d { font-size: 9px } "
            & "#e { --s: inherit; font-size: 9px; font-size: var(--s) }</style>"
            & "<h2 id='a'>a</h2><h2 id='b'>b</h2><h2 id='c'>c</h2><h2 id='d' class='d'>d</h2>"
            & "<h2 id='e'>e</h2><h2 id='f' style='font-weight: inherit'>f</h2>");
      Adi.Widget.Build_Items (+W);
      declare
         function Of_Id (Id : String) return Resolved_Style is
            Found : Boolean;
         begin
            return S : constant Resolved_Style :=
              Adi.Widget.Html_View.Testing.Element_Style (W, Id, Found)
            do
               Assert (Found, Id & " has a style");
            end return;
         end Of_Id;

         A : constant Resolved_Style := Of_Id ("a");
         B : constant Resolved_Style := Of_Id ("b");
      begin
         Assert (A.Font_Size = Px (16) and then A.Font_Weight = Weight_Bold
                   and then A.White_Space = WS_Pre,
                 "font-size: inherit takes the parent's, and nothing else");
         Assert (B.Font_Size = Px (16) and then B.Font_Weight = Default_Font_Weight
                   and then B.White_Space = Default_White_Space
                   and then B.Margin (Top) = Default_Margin,
                 "a shorthand's inherit, and unset");
         Assert (Of_Id ("c").Font_Size = Px (20), "a later rule still wins");
         Assert (Of_Id ("d").Font_Size = Px (16), "an !important inherit over an id's rule");
         Assert (Of_Id ("e").Font_Size = Px (16), "one from a var()");
         Assert (Of_Id ("f").Font_Weight = Default_Font_Weight, "one of the style attribute");
      end;
   end Test_Initial_Is_Not_Inherited;

   procedure Test_Cascade_Precedence is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;
   begin
      Put_Line ("Test: CSS cascade precedence");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 300.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p { color: rgb(10, 20, 30); }" &
         ".note { color: rgb(20, 40, 60); }" &
         "#lead { color: rgb(30, 60, 90); }" &
         "</style>" &
         "<p id='lead' class='note' style='color: rgb(77, 88, 99);'>inline wins</p>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "inline");
      Assert (Idx > 0, "inline-style paragraph text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            Assert
              (Is_RGB (Ref (It.Computed_Style).Color, 77, 88, 99),
               "inline style overrides id/class/tag");
         end;
      end if;

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p { color: rgb(10, 20, 30); }" &
         ".note { color: rgb(20, 40, 60); }" &
         "#lead { color: rgb(30, 60, 90); }" &
         "</style>" &
         "<p id='lead' class='note'>id wins</p>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "id");
      Assert (Idx > 0, "id-style paragraph text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            Assert
              (Is_RGB (Ref (It.Computed_Style).Color, 30, 60, 90),
               "id selector overrides class and tag");
         end;
      end if;

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p { color: rgb(10, 20, 30); }" &
         ".note { color: rgb(20, 40, 60); }" &
         "</style>" &
         "<p class='note'>class wins</p>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "class");
      Assert (Idx > 0, "class-style paragraph text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            Assert
              (Is_RGB (Ref (It.Computed_Style).Color, 20, 40, 60),
               "class selector overrides tag");
         end;
      end if;

      New_Line;
   end Test_Cascade_Precedence;

   procedure Test_SVG_Named_Colors is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Body_Idx : Natural := 0;
      Span_Idx : Natural := 0;
      Alias_Idx : Natural := 0;
   begin
      Put_Line ("Test: SVG named colors in Html_View");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 260.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p { color: cornflowerblue; background-color: lightgoldenrodyellow; }" &
         "span { color: darkslategray; }" &
         "</style>" &
         "<p>named color <span>nested tone</span></p>");
      Adi.Widget.Build_Items (+W);

      Body_Idx := Find_Text_Item_Index (W, "named");
      Span_Idx := Find_Text_Item_Index (W, "nested");

      Assert (Body_Idx > 0, "named color text item exists");
      Assert (Span_Idx > 0, "nested named color text item exists");

      if Body_Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (Body_Idx));
         begin
            Assert
              (Is_Named_Color (Ref (It.Computed_Style).Color, Adi.CSS_Styles.Cornflower_Blue),
               "cornflowerblue maps to Named_Color enum");
         end;
      end if;

      if Span_Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (Span_Idx));
         begin
            Assert
              (Is_Named_Color (Ref (It.Computed_Style).Color, Adi.CSS_Styles.Dark_Slate_Gray),
               "darkslategray maps to Named_Color enum");
         end;
      end if;

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>em { color: grey; }</style><p><em>alias color</em></p>");
      Adi.Widget.Build_Items (+W);

      Alias_Idx := Find_Text_Item_Index (W, "alias");
      Assert (Alias_Idx > 0, "grey alias text item exists");
      if Alias_Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (Alias_Idx));
         begin
            Assert
              (Is_Named_Color (Ref (It.Computed_Style).Color, Adi.CSS_Styles.Gray),
               "grey alias resolves to Gray enum");
         end;
      end if;

      New_Line;
   end Test_SVG_Named_Colors;

   procedure Test_Inline_SVG_Element is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Image_Idx : Natural := 0;
   begin
      Put_Line ("Test: inline <svg> element rendering");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 480.0, Height => 220.0));
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<p>icon <svg viewBox='0 0 24 24'>" &
         "<path fill='tomato' d='M4 4 L20 4 L20 20 L4 20 Z'/>" &
         "</svg> inline</p>");
      Adi.Widget.Build_Items (+W);

      Image_Idx := Find_First_Image_Item_Index (W);
      Assert (Image_Idx > 0, "inline svg element produces an image item");
      if Image_Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (Image_Idx));
         begin
            Assert (It.Image_Source /= Adi.Image.Null_Image_Handle, "inline svg image item has image source");
            Assert (It.Geometry.Width > 0.0 and then It.Geometry.Height > 0.0,
                    "inline svg image item resolves non-zero geometry");
         end;
      end if;

      New_Line;
   end Test_Inline_SVG_Element;

   --  A replaced element's min- and max- sizes, its ratio kept where
   --  they let it (CSS 2.1 10.4, 10.7): inline, block-level and as a
   --  flex item, against definite and automatic heights.
   procedure Test_Replaced_Limits is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      --  200 by 100 natural, a ratio of 2.
      Pic : constant String :=
        "viewBox='0 0 200 100' width='200' height='100'><rect width='200' height='100'/></svg>";

      procedure Expect (What, Markup : String; Want_W, Want_H : Adi.Core.Pixel_Type) is
         Idx : Natural;
      begin
         --  The svg's width and height attributes are its declared sizes
         --  (SVG 2 8.2): auto here, they give its natural size alone.
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; font-size: 16px; } svg { width: auto; height: auto; }"
               & "</style>" & Markup);
         Adi.Widget.Build_Items (+W);
         Idx := Find_First_Image_Item_Index (W);
         Assert (Idx > 0, What & ": an image");
         if Idx > 0 then
            declare
               G : constant Adi.Core.Rectangle := Line_Item (W, Positive (Idx)).Geometry;
            begin
               Assert (abs (G.Width - Want_W) < 0.01 and then abs (G.Height - Want_H) < 0.01,
                       What & ":" & G.Width'Image & " x" & G.Height'Image);
            end;
         end if;
      end Expect;
   begin
      Put_Line ("Test: replaced elements' min and max sizes");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 480.0, Height => 400.0));

      Expect ("max-height scales the width", "<svg style='max-height: 50px' " & Pic, 100.0, 50.0);
      Expect ("min-height too", "<svg style='min-height: 150px' " & Pic, 300.0, 150.0);
      Expect ("both maxima: the tighter wins",
              "<svg style='max-width: 100px; max-height: 80px' " & Pic, 100.0, 50.0);
      Expect ("the other way",
              "<svg style='max-width: 300px; max-height: 40px' " & Pic, 80.0, 40.0);
      Expect ("a minimum and a maximum in conflict break the ratio",
              "<svg style='min-width: 300px; max-height: 120px' " & Pic, 300.0, 120.0);
      Expect ("too small and too tall: both limits",
              "<svg style='min-width: 300px; max-height: 50px' " & Pic, 300.0, 50.0);
      Expect ("both below their minima, the height's the larger shortfall",
              "<svg style='min-width: 300px; min-height: 200px' " & Pic, 400.0, 200.0);
      Expect ("the width's the larger",
              "<svg style='min-width: 500px; min-height: 120px' " & Pic, 500.0, 250.0);
      Expect ("too wide and too short: both limits",
              "<svg style='max-width: 150px; min-height: 120px' " & Pic, 150.0, 120.0);
      Expect ("a declared height, its width by the ratio, then capped",
              "<svg style='height: 60px; max-width: 100px' " & Pic, 100.0, 60.0);
      Expect ("a declared width, its height by the ratio, then floored",
              "<svg style='width: 100px; min-height: 80px' " & Pic, 100.0, 80.0);
      Expect ("a percentage max-height of a definite height",
              "<div style='height: 40px'><svg style='max-height: 100%' " & Pic & "</div>", 80.0, 40.0);
      Expect ("none of an automatic one",
              "<div><svg style='max-height: 10%' " & Pic & "</div>", 200.0, 100.0);
      Expect ("a percentage height of a definite height",
              "<div style='height: 40px'><svg style='height: 50%' " & Pic & "</div>", 40.0, 20.0);
      Expect ("auto in an automatic one",
              "<div><svg style='height: 50%' " & Pic & "</div>", 200.0, 100.0);
      Expect ("block-level",
              "<svg style='display: block; max-height: 30px' " & Pic, 60.0, 30.0);
      Expect ("a flex item, against its container's height",
              "<div style='display: flex; align-items: center; height: 56px'>"
              & "<svg style='max-height: 100%; max-width: 100%; width: auto' " & Pic & "</div>",
              112.0, 56.0);
      Expect ("html and body at 100% keep a percentage height definite",
              "<style>html, body { height: 100% }</style><svg style='height: 50%' " & Pic,
              400.0, 200.0);
      Expect ("and a percentage max-height below them",
              "<style>html, body { height: 100% }</style><div style='height: 20%'>"
              & "<svg style='max-height: 100%' " & Pic & "</div>", 160.0, 80.0);
      Expect ("an automatic body leaves it auto",
              "<style>html { height: 100% }</style><svg style='height: 50%' " & Pic,
              200.0, 100.0);
      Expect ("a percentage min-width counts against zero in a measured width",
              "<div style='float: left'><svg style='min-width: 50%' " & Pic & "</div>",
              200.0, 100.0);
      declare
         procedure Min_Content (What, Width : String; Want : Adi.Core.Pixel_Type) is
            Idx : Natural;
         begin
            Adi.Widget.Html_View.Set_HTML
              (W, "<style>body { margin: 0; font-size: 16px; }</style>"
                  & "<div style='display: flex; width: 20px'><div><svg style='" & Width & "' "
                  & Pic & "</div><span>next</span></div>");
            Adi.Widget.Build_Items (+W);
            Idx := Find_Text_Item_Index (W, "next");
            Assert (Idx > 0
                      and then abs (Adi.Widget.Get_Item (+W, Positive'Max (1, Idx)).Geometry.X - Want)
                               < 0.01,
                    What);
         end Min_Content;
      begin
         Min_Content ("a percentage width's min-content is its min-width",
                      "width: 50%; min-width: 60px", 60.0);
         Min_Content ("and a calc() width's, its percentage against zero",
                      "width: calc(50% + 70px)", 70.0);
         Min_Content ("a percentage max-width's likewise",
                      "max-width: 100%; min-width: 40px", 40.0);
      end;
      Expect ("an absolute image's percentage height is of its containing block",
              "<div style='position: relative; height: 70px'><svg style='position: absolute; "
              & "top: 0; left: 0; height: 100%' " & Pic & "</div>", 140.0, 70.0);
      New_Line;
   end Test_Replaced_Limits;

   --  Standard CSS never stretches replaced content (e.g. an image) to the line box height.
   procedure Test_Image_Not_Stretched_To_Line_Height is
      Tol : constant := 0.5;
   begin
      Put_Line ("Test: images keep their used size (no line-height stretch)");

      --  Explicit CSS box smaller than the surrounding line height
      declare
         W : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
         Idx : Natural := 0;
      begin
         Adi.Widget.Set_Geometry
           (+W, (X => 0.0, Y => 0.0, Width => 480.0, Height => 220.0));
         Adi.Widget.Html_View.Set_HTML
           (W,
            "<style>" &
            "p { font-size: 20px; line-height: 1.5; }" &
            "svg { width: 12px; height: 12px; }" &
            "</style>" &
            "<p>text <svg viewBox='0 0 24 24'>" &
            "<path fill='tomato' d='M4 4 L20 4 L20 20 L4 20 Z'/>" &
            "</svg> more</p>");
         Adi.Widget.Build_Items (+W);

         Idx := Find_First_Image_Item_Index (W);
         Assert (Idx > 0, "sized icon produces an image item");
         if Idx > 0 then
            declare
               It : constant Adi.Widget.Item :=
                 Line_Item (W, Positive (Idx));
            begin
               Assert (abs (It.Geometry.Width - 12.0) < Tol,
                       "sized icon keeps requested width");
               Assert (abs (It.Geometry.Height - 12.0) < Tol,
                       "sized icon keeps requested height " &
                       "(not floored to line height)");
            end;
         end if;
      end;

      --  Unsized image: intrinsic size, likewise never stretched
      declare
         W : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
         Idx : Natural := 0;
      begin
         Adi.Widget.Set_Geometry
           (+W, (X => 0.0, Y => 0.0, Width => 480.0, Height => 220.0));
         Adi.Widget.Html_View.Set_HTML
           (W,
            "<style>p { font-size: 40px; line-height: 1.5; }</style>" &
            "<p>text <svg width='24' height='24' viewBox='0 0 24 24'>" &
            "<path fill='tomato' d='M4 4 L20 4 L20 20 L4 20 Z'/>" &
            "</svg> more</p>");
         Adi.Widget.Build_Items (+W);

         Idx := Find_First_Image_Item_Index (W);
         Assert (Idx > 0, "unsized icon produces an image item");
         if Idx > 0 then
            declare
               It : constant Adi.Widget.Item :=
                 Line_Item (W, Positive (Idx));
            begin
               Assert (abs (It.Geometry.Height - 24.0) < Tol,
                       "unsized icon keeps intrinsic height " &
                       "(not stretched to 60px line box)");
            end;
         end if;
      end;

      New_Line;
   end Test_Image_Not_Stretched_To_Line_Height;

   --  40x20 intrinsic, so a kept aspect ratio is visible.
   Wide_Owner : Adi.Image.Image_Owner := Adi.Image.Null_Image_Owner;

   function Wide_Asset
     (Self : Adi.Widget.Html_View.Html_View_Handle;
      URI  : String) return Adi.Widget.Html_View.Asset_Result
   is
      pragma Unreferenced (Self, URI);
   begin
      return (State => Adi.Widget.Html_View.Available, Image => Adi.Image.To_Handle (Wide_Owner));
   end Wide_Asset;

   procedure Test_Img_Dimension_Attributes is
      Tol : constant := 0.5;

      procedure Check
        (Markup : String; Want_W, Want_H : Adi.Core.Pixel_Type; What : String;
         Default_CSS : String := "")
      is
         W : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
         Idx : Natural;
      begin
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (W, Wide_Asset'Unrestricted_Access);
         Adi.Widget.Html_View.Set_Default_Stylesheet_String (W, Default_CSS);
         Adi.Widget.Set_Geometry
           (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 300.0));
         Adi.Widget.Html_View.Set_HTML (W, Markup);
         Adi.Widget.Build_Items (+W);

         Idx := Find_First_Image_Item_Index (W);
         Assert (Idx > 0, What & ": image item exists");
         if Idx > 0 then
            declare
               G : constant Adi.Core.Rectangle :=
                 Line_Item (W, Positive (Idx)).Geometry;
            begin
               Assert (abs (G.Width - Want_W) < Tol and then abs (G.Height - Want_H) < Tol,
                       What & ": expected" & Want_W'Image & " x" & Want_H'Image
                       & ", got" & G.Width'Image & " x" & G.Height'Image);
            end;
         end if;
      end Check;
   begin
      Put_Line ("Test: img width/height attributes");

      Wide_Owner := Adi.Image.Load_SVG_From_String
        ("<svg xmlns='http://www.w3.org/2000/svg' width='40' height='20'>"
         & "<rect width='40' height='20'/></svg>");

      Check ("<p><img src='a'></p>", 40.0, 20.0, "no attributes keep intrinsic size");
      Check ("<p><img src='a' width='32' height='32'></p>", 32.0, 32.0, "both attributes");
      Check ("<p><img src='a' width='80'></p>", 80.0, 40.0, "width alone keeps aspect");
      Check ("<p><img src='a' height='10'></p>", 20.0, 10.0, "height alone keeps aspect");
      Check ("<p><img src='a' width='25%'></p>", 100.0, 50.0, "percentage of the line");
      Check ("<p><img src='a' width=' 60px'></p>", 60.0, 30.0, "trailing text after digits is ignored");
      Check ("<p><img src='a' width='wide'></p>", 40.0, 20.0, "no leading digit is ignored");
      Check ("<p><img src='a' width='12.5' height='7.5'></p>", 12.5, 7.5, "fractions");
      Check ("<style>img { width: 16px; }</style><p><img src='a' width='80'></p>",
             16.0, 8.0, "a stylesheet rule overrides the attribute");
      Check ("<p><img src='a' width='80' style='height: 10px'></p>",
             80.0, 10.0, "inline style and attribute combine");
      Check ("<style>.s { width: 16px; }</style><p><img class='s' src='a' width='80'></p>",
             16.0, 8.0, "a class rule overrides the attribute");
      Check ("<p><img src='a' width='80'></p>", 80.0, 40.0,
             "the attribute overrides the default stylesheet",
             Default_CSS => "img { width: 16px; }");
      Check ("<p><img src='a' width='" & ASCII.HT & ASCII.LF & "60'></p>",
             60.0, 30.0, "leading tab and newline are skipped");
      Check ("<p><img src='a' width='1e3'></p>", 1.0, 0.5, "an exponent is trailing text");
      Check ("<p><img src='a' width='-5'></p>", 40.0, 20.0, "a sign is not a digit");
      Check ("<p><img src='a' width='.5'></p>", 40.0, 20.0, "a leading point is not a digit");
      Check ("<p><img src='a' width='%'></p>", 40.0, 20.0, "a bare percent sign is ignored");
      Check ("<p><img src='a' width='99999999999999999999999999999999999999999999'></p>",
             1.0E7, 5.0E6, "a huge value saturates");

      Wide_Owner := Adi.Image.Null_Image_Owner;
      New_Line;
   end Test_Img_Dimension_Attributes;

   --  120x80 natural, for the replaced boxes below.
   Pic_Owner : Adi.Image.Image_Owner := Adi.Image.Null_Image_Owner;

   function Pic_Asset
     (Self : Adi.Widget.Html_View.Html_View_Handle;
      URI  : String) return Adi.Widget.Html_View.Asset_Result
   is
      pragma Unreferenced (Self);
   begin
      return (if URI = "pic"
              then (State => Adi.Widget.Html_View.Available, Image => Adi.Image.To_Handle (Pic_Owner))
              else (State => Adi.Widget.Html_View.Pending));
   end Pic_Asset;

   --  Replaced boxes as Chromium lays them out: edges and box-sizing,
   --  margins and the space before them on a line, floats, absolutely
   --  positioned boxes, flex and grid items, svg size attributes, and an
   --  img without its image (HTML 15.4.1).
   procedure Test_Replaced_Boxes is
      use type Adi.Widget.Item_Kind;
      W : constant Adi.Widget.Html_View.Html_View_Handle := Adi.Widget.Html_View.Create_Handle;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<!DOCTYPE html><style>body { margin: 0; font-size: 16px; line-height: normal; }"
               & " p { margin: 0; }</style>" & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;

      function Image (Nth : Positive := 1) return Adi.Core.Rectangle is
         Seen : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget.Get_Item (+W, I).Kind = Adi.Widget.Image_Item then
               Seen := Seen + 1;
               if Seen = Nth then
                  return Adi.Widget.Get_Item (+W, I).Geometry;
               end if;
            end if;
         end loop;
         return (-1.0, -1.0, 0.0, 0.0);
      end Image;

      function Images return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget.Get_Item (+W, I).Kind = Adi.Widget.Image_Item then
               N := N + 1;
            end if;
         end loop;
         return N;
      end Images;

      function Panel (R, G, B : Natural) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if It.Kind = Adi.Widget.Panel_Item and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (-1.0, -1.0, 0.0, 0.0);
      end Panel;

      function Text (Needle : String) return Adi.Core.Rectangle is
        (if Find_Text_Item_Index (W, Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
         else Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry);

      function Near (A, B : Adi.Core.Pixel_Type) return Boolean is (abs (A - B) < 0.6);

      function Is_At (G : Adi.Core.Rectangle; X, Y, Width, Height : Adi.Core.Pixel_Type) return Boolean is
        (Near (G.X, X) and then Near (G.Y, Y) and then Near (G.Width, Width)
         and then Near (G.Height, Height));

      function Image (G : Adi.Core.Rectangle) return String is
        (G.X'Image & G.Y'Image & G.Width'Image & G.Height'Image);

      function U (Code : Natural) return String is
        (WW_Encode.Encode
           (Item => [1 => Wide_Wide_Character'Val (Code)], Output_BOM => False));
   begin
      Put_Line ("Test: replaced boxes");
      Pic_Owner := Adi.Image.Load_SVG_From_String
        ("<svg xmlns='http://www.w3.org/2000/svg' width='120' height='80'>"
         & "<rect width='120' height='80'/></svg>");
      Adi.Widget.Html_View.Set_On_Load_Asset_Result (W, Pic_Asset'Unrestricted_Access);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 600.0));

      --  Padding and border around the picture, the panel the border box.
      Load ("<div><img src='pic' style='padding: 3px 5px 7px 11px; border: solid rgb(0, 0, 0);"
            & " border-width: 2px 4px 6px 8px; background: rgb(1, 2, 3)'></div>");
      Assert (Is_At (Panel (1, 2, 3), 0.0, 0.0, 148.0, 98.0),
              "the border box holds padding and border:" & Image (Panel (1, 2, 3)));
      Assert (Is_At (Image, 19.0, 5.0, 120.0, 80.0),
              "the picture is in the content box:" & Image (Image));
      Load ("<img src='pic' style='box-sizing: border-box; width: 100px; padding: 10px;"
            & " background: rgb(1, 2, 3)'>");
      Assert (Near (Panel (1, 2, 3).Width, 100.0) and then Near (Image.Width, 80.0)
              and then Near (Image.Height, 80.0 * 80.0 / 120.0),
              "border-box: the width is the border box's, the picture what the padding leaves:"
              & Image (Image));

      --  On a line: margins take room, the space before it stays, the
      --  baseline is the margin box's bottom.
      Load ("<p>a <img src='pic' style='margin: 0 7px 5px 9px'>b</p>");
      declare
         Space : constant Natural := Find_Exact_Text_Item_Index (W, " ");
      begin
         Assert (Space > 0
                 and then Near (Image.X, Adi.Widget.Get_Item (+W, Space).Geometry.X
                                         + Adi.Widget.Get_Item (+W, Space).Geometry.Width + 9.0)
                 and then Near (Adi.Widget.Get_Item (+W, Space).Geometry.X,
                                Text ("a").X + Text ("a").Width),
                 "the space before it, then its left margin:" & Image (Image));
      end;
      Assert (Near (Text ("b").X, Image.X + 120.0 + 7.0), "its right margin before the next text");
      Assert (Near (Image.Y, 0.0), "the line's top is its top margin edge");

      --  A float's percentage width is of its containing block, once.
      Load ("<div style='width: 400px'><img src='pic' style='float: left; width: 50%'></div>");
      Assert (Is_At (Image, 0.0, 0.0, 200.0, 200.0 * 80.0 / 120.0),
              "a floated percentage width:" & Image (Image));

      --  Absolutely positioned: its own size, auto margins centring it.
      Load ("<div style='position: relative; width: 400px; height: 300px'><img src='pic'"
            & " style='position: absolute; inset: 0; margin: auto'></div>");
      Assert (Is_At (Image, 140.0, 110.0, 120.0, 80.0),
              "insets do not stretch it; auto margins centre it:" & Image (Image));

      --  Flex and grid items: no line box around them; a grid's not stretched.
      Load ("<div style='display: flex; align-items: flex-start'><img src='pic'></div>"
            & "<div style='height: 5px; background: rgb(4, 5, 6)'></div>");
      Assert (Near (Panel (4, 5, 6).Y, 80.0), "a flex item takes no line box:" & Image (Panel (4, 5, 6)));
      Load ("<div style='display: grid; grid-template-columns: 200px'><img src='pic'"
            & " style='height: 30px'></div>");
      Assert (Is_At (Image, 0.0, 0.0, 45.0, 30.0),
              "a grid item keeps its ratio, not stretched to its column:" & Image (Image));

      --  An outer svg's width and height are its width and height.
      Load ("<p style='font-size: 20px'><svg width='1em' height='1em' viewBox='0 0 10 10'>"
            & "<rect width='10' height='10'/></svg></p>");
      Assert (Near (Image.Width, 20.0) and then Near (Image.Height, 20.0),
              "svg width='1em' is 1em:" & Image (Image));
      Load ("<style>svg { width: 50px; }</style><svg width='100' height='40' viewBox='0 0 10 10'>"
            & "<rect width='10' height='10'/></svg>");
      Assert (Near (Image.Width, 50.0) and then Near (Image.Height, 40.0),
              "a rule wins over them, the other attribute standing:" & Image (Image));
      --  Its natural size and ratio: absolute width and height first,
      --  the viewBox's ratio only without them (Chromium's sizes).
      declare
         procedure Svg (Attrs, Css : String; Want_W, Want_H : Adi.Core.Pixel_Type; What : String) is
         begin
            Load ("<div style='width: 400px'><svg " & Attrs & " style='" & Css & "'>"
                  & "<rect width='4' height='4'/></svg></div>");
            Assert (Near (Image.Width, Want_W) and then Near (Image.Height, Want_H),
                    What & ":" & Image (Image));
         end Svg;
      begin
         Svg ("width='100' height='50' viewBox='0 0 10 10'", "width: 100%; height: auto", 400.0, 200.0,
              "width and height give the ratio over the viewBox");
         Svg ("width='100' height='50' viewBox='0 0 10 40'", "width: 100%; height: auto", 400.0, 200.0,
              "whatever the viewBox");
         Svg ("width='100' height='50' viewBox='0 0 10 10'", "height: auto", 100.0, 50.0,
              "and the natural height");
         Svg ("width='100' height='50' viewBox='0 0 10 10'", "max-width: 60px; height: auto", 60.0, 30.0,
              "a max-width keeps their ratio");
         Svg ("width='100' height='50' viewBox='0 0 10 10'", "width: auto; height: auto", 100.0, 50.0,
              "both auto: the natural size");
         Svg ("width='10em' height='2em' viewBox='0 0 10 10'", "width: auto; height: auto", 160.0, 32.0,
              "em are lengths");
         Svg ("width=' 50 ' height='20 ' viewBox='0 0 40 20'", "width: auto; height: auto", 50.0, 20.0,
              "white space around them is not read");
         Svg ("width='100%' height='50' viewBox='0 0 10 10'", "width: auto; height: auto", 50.0, 50.0,
              "a percentage is no natural size: the viewBox's ratio");
      end;
      Load ("<div style='width: 400px; display: flex'><svg viewBox='0 0 40 20'>"
            & "<rect width='40' height='20'/></svg><span>M1</span></div>");
      Assert (Image.Width > 300.0 and then Near (Image.Height, Image.Width / 2.0),
              "a viewBox alone as a flex item: the room the line leaves it:" & Image (Image));
      Load ("<svg viewBox='0 0 40 20' style='display: block'><rect width='40' height='20'/></svg>");
      Assert (Near (Image.Width, 600.0) and then Near (Image.Height, 300.0),
              "a viewBox alone: as wide as a block, by its ratio:" & Image (Image));
      Load ("<svg style='display: block'><rect width='4' height='2'/></svg>");
      Assert (Near (Image.Width, 300.0) and then Near (Image.Height, 150.0),
              "nothing to go by: 300 by 150:" & Image (Image));

      --  An img without its image: with no size, its alt text.
      Load ("<div style='width: 300px'>x <img src='gone' width='100'"
            & " style='background: rgb(7, 8, 9)' alt='A long alternative text that does not fit in"
            & " the box at all'> y</div>");
      declare
         Box : constant Adi.Core.Rectangle := Panel (7, 8, 9);
         Inside : Boolean := True;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if It.Kind = Adi.Widget.Text_Item
                 and then (Ada.Strings.Fixed.Index (To_String (It.Text_Content), "long") > 0
                           or else Ada.Strings.Fixed.Index (To_String (It.Text_Content), "box") > 0)
                 and then It.Geometry.X + It.Geometry.Width > Box.X + Box.Width + 0.5
               then
                  Inside := False;
               end if;
            end;
         end loop;
         Assert (Near (Box.Width, 300.0)
                 and then Near (Box.Y + Box.Height, Text ("all").Y + Text ("all").Height),
                 "a width alone does not apply on a line: as wide as the line,"
                 & " as tall as its text:" & Image (Box));
         Assert (Inside and then Text ("all").Y > Text ("long").Y, "its text wraps inside it");
         Assert (Near (Text ("A").X, Box.X), "from the box's content edge");
         Assert (Images = 0, "and no picture is drawn");
      end;
      Load ("<p>x <img src='gone' width='100' height='40' alt='Some alt text'"
            & " style='background: rgb(7, 8, 9)'> y</p>");
      Assert (Near (Panel (7, 8, 9).Width, 100.0) and then Near (Panel (7, 8, 9).Height, 40.0)
              and then Find_Text_Item_Index (W, "alt") = 0,
              "sized, it is the empty box its image will fill:" & Image (Panel (7, 8, 9)));
      Load ("<img src='gone' alt='Some alt text' style='display: block; width: 60px;"
            & " background: rgb(7, 8, 9)'>");
      Assert (Near (Panel (7, 8, 9).Width, 60.0), "a block keeps its width:"
              & Image (Panel (7, 8, 9)));
      declare
         Idx : constant Natural := Find_Text_Item_Index (W, "alt");
      begin
         Assert (Idx > 0 and then Adi.Widget.Get_Item (+W, Idx).Has_Clip
                 and then Near (Adi.Widget.Get_Item (+W, Idx).Clip.Width, 60.0),
                 "its text clipped to it");
      end;
      Load ("<div style='display: flex; width: 100px'><img src='gone'"
            & " alt='Anunbreakablewordlongerthanitscontainer'></div>");
      declare
         Idx : constant Natural := Find_Text_Item_Index (W, "Anunbreakable");
      begin
         Assert (Idx > 0 and then Adi.Widget.Get_Item (+W, Idx).Geometry.Width > 100.0
                 and then (not Adi.Widget.Get_Item (+W, Idx).Has_Clip
                           or else Adi.Widget.Get_Item (+W, Idx).Clip.X
                                   + Adi.Widget.Get_Item (+W, Idx).Clip.Width
                                   >= Adi.Widget.Get_Item (+W, Idx).Geometry.X
                                      + Adi.Widget.Get_Item (+W, Idx).Geometry.Width - 0.01),
                 "a flex item grows to its word, which shows whole");
      end;
      --  Its widths are its text's as laid out: a box as wide as its
      --  max-content holds the text on its lines, one as wide as its
      --  min-content its widest piece, whatever the text and its
      --  white-space.
      declare
         type Text_Access is access constant String;
         Ideographs : aliased constant String :=
           U (16#65E5#) & U (16#672C#) & U (16#8A9E#) & U (16#306E#) & U (16#30C6#)
           & U (16#30AD#) & U (16#30B9#) & U (16#30C8#);
         Glued      : aliased constant String := "a" & U (16#A0#) & "long" & U (16#A0#) & "glued word";
         Words      : aliased constant String := "Some words of an alternative text, wrapped";
         Mixed      : aliased constant String := "Mixed " & U (16#65E5#) & U (16#672C#) & U (16#8A9E#) & " text";
         Lines_Text : aliased constant String := "First line" & ASCII.LF & "second, longer line";
         Texts : constant array (1 .. 5) of Text_Access :=
           [Ideographs'Access, Glued'Access, Words'Access, Mixed'Access, Lines_Text'Access];
         WS_Normal   : aliased constant String := "normal";
         WS_Nowrap   : aliased constant String := "nowrap";
         WS_Pre      : aliased constant String := "pre";
         WS_Pre_Line : aliased constant String := "pre-line";
         WS_Pre_Wrap : aliased constant String := "pre-wrap";
         Spaces : constant array (1 .. 5) of Text_Access :=
           [WS_Normal'Access, WS_Nowrap'Access, WS_Pre'Access, WS_Pre_Line'Access,
            WS_Pre_Wrap'Access];

         --  The right edge of the furthest text item.
         function Reach return Adi.Core.Pixel_Type is
            R : Adi.Core.Pixel_Type := 0.0;
         begin
            for I in 1 .. Adi.Widget.Item_Count (+W) loop
               declare
                  It    : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
                  T     : constant String := To_String (It.Text_Content);
                  Solid : constant Natural := Ada.Strings.Fixed.Trim (T, Ada.Strings.Right)'Length;
               begin
                  --  Of one advance; what hangs is not reached.
                  if It.Kind = Adi.Widget.Text_Item then
                     R := Adi.Core.Pixel_Type'Max
                       (R, It.Geometry.X
                           + It.Geometry.Width * Adi.Core.Pixel_Type (Solid) / Adi.Core.Pixel_Type (T'Length));
                  end if;
               end;
            end loop;
            return R;
         end Reach;

         procedure Check (T, WS, Room : String) is
         begin
            Load ("<div style='width: " & Room & "'><img src='gone' alt='" & T
                  & "' style='white-space: " & WS & "; background: rgb(7, 8, 9)'></div>");
            Assert (abs (Panel (7, 8, 9).X + Panel (7, 8, 9).Width - Reach) < 0.01,
                    "measured as laid out (" & WS & ", room " & Room & "):"
                    & Image (Panel (7, 8, 9)) & Reach'Image);
         end Check;
      begin
         for T of Texts loop
            for WS of Spaces loop
               Check (T.all, WS.all, "4000px");
               Check (T.all, WS.all, "0");
            end loop;
         end loop;
      end;
      --  Ideographs break between them, a no-break space does not.
      Load ("<div style='width: 60px'><img src='gone' alt='" & U (16#65E5#) & U (16#672C#)
            & U (16#8A9E#) & U (16#306E#) & U (16#30C6#) & U (16#30AD#) & U (16#30B9#) & U (16#30C8#)
            & "' style='background: rgb(7, 8, 9)'></div>");
      Assert (Panel (7, 8, 9).Width <= 60.0 and then Panel (7, 8, 9).Height > 30.0,
              "ideographs wrap in a narrow box:" & Image (Panel (7, 8, 9)));
      Load ("<div style='width: 40px'><img src='gone' alt='a" & U (16#A0#) & "glued" & U (16#A0#)
            & "word' style='background: rgb(7, 8, 9)'></div>");
      Assert (Panel (7, 8, 9).Width > 40.0 and then Panel (7, 8, 9).Height < 30.0,
              "no-break spaces keep one line:" & Image (Panel (7, 8, 9)));
      --  Its text never reaches out of it.
      Load ("<p>X <img src='gone' alt='Supercalifragilisticexpialidocious'"
            & " style='max-width: 60px; background: rgb(7, 8, 9)'> Y</p>");
      declare
         Idx : constant Natural := Find_Text_Item_Index (W, "Supercal");
      begin
         Assert (Near (Panel (7, 8, 9).Width, 60.0)
                 and then Idx > 0 and then Adi.Widget.Get_Item (+W, Idx).Has_Clip
                 and then Near (Adi.Widget.Get_Item (+W, Idx).Clip.Width, 60.0),
                 "a word longer than its max-width is clipped to its content box");
      end;
      Load ("<p>x<img src='gone' alt='' style='background: rgb(7, 8, 9)'>y</p>");
      Assert (Panel (7, 8, 9).Width <= 0.0 and then Near (Text ("y").X, Text ("x").X + Text ("x").Width),
              "an empty alt is nothing on a line");
      Load ("<p><img src='gone' width='60' height='40' style='background: rgb(7, 8, 9)'></p>");
      Assert (Is_At (Panel (7, 8, 9), 0.0, 0.0, 60.0, 40.0),
              "without alt text, sized, it is an empty box of its size:" & Image (Panel (7, 8, 9)));
      Load ("<img src='gone' width='600' height='300' style='max-width: 100px; height: auto;"
            & " display: block; background: rgb(7, 8, 9)'>");
      Assert (Is_At (Panel (7, 8, 9), 0.0, 0.0, 100.0, 50.0),
              "its attributes' ratio sizes it until its image comes:" & Image (Panel (7, 8, 9)));
      declare
         Long : constant String (1 .. 3 * Adi.Widget.Html_View.Testing.Max_Alt_Text_Bytes) :=
           [others => 'w'];
         Laid : Natural := 0;
      begin
         Load ("<p><img src='gone' alt='" & Long & "'></p>");
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget.Get_Item (+W, I).Kind = Adi.Widget.Text_Item then
               Laid := Laid + Length (Adi.Widget.Get_Item (+W, I).Text_Content);
            end if;
         end loop;
         Assert (Laid <= Adi.Widget.Html_View.Testing.Max_Alt_Text_Bytes,
                 "at most Max_Alt_Text_Bytes of its alt text:" & Laid'Image);
      end;

      --  Quirks mode: a size on one side is the other's.
      declare
         Q : constant Adi.Widget.Html_View.Html_View_Handle := Adi.Widget.Html_View.Create_Handle;
      begin
         Adi.Widget.Html_View.Set_Quirks_Detection (Q, True);
         Adi.Widget.Set_Geometry (+Q, (X => 0.0, Y => 0.0, Width => 600.0, Height => 600.0));
         Adi.Widget.Html_View.Set_HTML
           (Q, "<body style='margin: 0'><img src='gone' width='50'"
               & " style='display: block; background: rgb(7, 8, 9)'>");
         Adi.Widget.Build_Items (+Q);
         declare
            G : Adi.Core.Rectangle := (-1.0, -1.0, 0.0, 0.0);
         begin
            for I in 1 .. Adi.Widget.Item_Count (+Q) loop
               declare
                  It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+Q, I);
               begin
                  if It.Kind = Adi.Widget.Panel_Item and then It.Has_Style_Override
                    and then Adi.CSS_Styles."="
                      (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (7, 8, 9))
                  then
                     G := It.Geometry;
                  end if;
               end;
            end loop;
            Assert (Near (G.Width, 50.0) and then Near (G.Height, 50.0),
                    "quirks: a width alone is its height too:" & Image (G));
         end;
      end;

      Pic_Owner := Adi.Image.Null_Image_Owner;
      New_Line;
   end Test_Replaced_Boxes;

   --  What the result callback answers for every source, its image when
   --  Available, and how often each callback was asked.
   Answer_Now   : Adi.Widget.Html_View.Asset_State := Adi.Widget.Html_View.Pending;
   Answer_Owner : Adi.Image.Image_Owner := Adi.Image.Null_Image_Owner;
   Result_Calls : Natural := 0;
   Image_Calls  : Natural := 0;

   function Result_Asset
     (Self : Adi.Widget.Html_View.Html_View_Handle;
      URI  : String) return Adi.Widget.Html_View.Asset_Result
   is
      pragma Unreferenced (Self, URI);
   begin
      Result_Calls := Result_Calls + 1;
      return
        (case Answer_Now is
            when Adi.Widget.Html_View.Available =>
              (State => Adi.Widget.Html_View.Available, Image => Adi.Image.To_Handle (Answer_Owner)),
            when Adi.Widget.Html_View.Pending => (State => Adi.Widget.Html_View.Pending),
            when Adi.Widget.Html_View.Failed  => (State => Adi.Widget.Html_View.Failed));
   end Result_Asset;

   --  The image callback: none, or the image when Answer_Now says so.
   function Image_Asset
     (Self : Adi.Widget.Html_View.Html_View_Handle;
      URI  : String) return Adi.Image.Image_Handle
   is
      pragma Unreferenced (Self, URI);
      use type Adi.Widget.Html_View.Asset_State;
   begin
      Image_Calls := Image_Calls + 1;
      return (if Answer_Now = Adi.Widget.Html_View.Available
              then Adi.Image.To_Handle (Answer_Owner) else Adi.Image.Null_Image_Handle);
   end Image_Asset;

   --  An img whose image is on its way keeps the box of its size; one
   --  whose image will not come shows its alt text; the state is what
   --  the callback answers each time it is asked.
   procedure Test_Failed_Assets is
      use type Adi.Widget.Item_Kind;
      use Adi.Widget.Html_View;
      W : constant Html_View_Handle := Create_Handle;
      Sized : constant String :=
        "<!DOCTYPE html><style>body { margin: 0; font-size: 16px; }</style>"
        & "<p>x <img src='f' width='100' height='40' alt='Some alt text'"
        & " style='background: rgb(7, 8, 9)'> y</p>";

      function Panel (V : Html_View_Handle := W) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+V) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+V, I);
            begin
               if It.Kind = Adi.Widget.Panel_Item and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (7, 8, 9))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (-1.0, -1.0, 0.0, 0.0);
      end Panel;

      function Near (A, B : Adi.Core.Pixel_Type) return Boolean is (abs (A - B) < 0.6);

      function Items_Of (V : Html_View_Handle) return String is
         R : Unbounded_String;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+V) loop
            declare
               G : constant Adi.Core.Rectangle := Adi.Widget.Get_Item (+V, I).Geometry;
            begin
               Append (R, Adi.Widget.Item_Kind'Image (Adi.Widget.Get_Item (+V, I).Kind)
                          & G.X'Image & G.Y'Image & G.Width'Image & G.Height'Image & ";");
            end;
         end loop;
         return To_String (R);
      end Items_Of;

      function Fresh_View (Result : Boolean := True) return Html_View_Handle is
         V : constant Html_View_Handle := Create_Handle;
      begin
         if Result then
            Set_On_Load_Asset_Result (V, Result_Asset'Unrestricted_Access);
         else
            --  The obsolescent image callback, kept working.
            pragma Warnings (Off, "call to obsolescent procedure");
            Set_On_Load_Asset (V, Image_Asset'Unrestricted_Access);
            pragma Warnings (On, "call to obsolescent procedure");
         end if;
         Adi.Widget.Set_Geometry (+V, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
         return V;
      end Fresh_View;

      procedure Show (V : Html_View_Handle; Doc : String; State : Asset_State) is
      begin
         Answer_Now := State;
         Set_HTML (V, Doc);
         Adi.Widget.Build_Items (+V);
      end Show;
   begin
      Put_Line ("Test: failed assets");
      Answer_Owner := Adi.Image.Load_SVG_From_String
        ("<svg xmlns='http://www.w3.org/2000/svg' width='120' height='80'>"
         & "<rect width='120' height='80'/></svg>");
      --  An answer that changes between layouts lays out as that answer
      --  from the start: floats, cells, flex and grid items.
      declare
         Alt  : constant String :=
           " alt='A long alternative text that does not fit beside it at all'";
         type Page_Access is access constant String;
         Float_Page : aliased constant String :=
           "<div style='width: 300px'><img src='f' width='100' height='40'" & Alt
           & " style='float: left'>Text beside the float, long enough to wrap.</div>";
         Cell_Page  : aliased constant String :=
           "<table><tr><td><img src='f' width='100' height='40'" & Alt
           & "></td><td>Next cell</td></tr></table>";
         Flex_Page  : aliased constant String :=
           "<div style='display: flex; width: 300px'><img src='f' width='100'"
           & " height='40'" & Alt & "><span>after</span></div>";
         Grid_Page  : aliased constant String :=
           "<div style='display: grid; grid-template-columns: auto auto; width: 300px'>"
           & "<img src='f' width='100' height='40'" & Alt & "><span>after</span></div>";
         Pages : constant array (1 .. 4) of Page_Access :=
           [Float_Page'Access, Cell_Page'Access, Flex_Page'Access, Grid_Page'Access];
         type Change is record
            From, To : Asset_State;
         end record;
         --  An image given is kept until its owner lets it go, so it
         --  is not asked again.
         Changes : constant array (1 .. 4) of Change :=
           [(Pending, Failed), (Pending, Available), (Failed, Available), (Failed, Pending)];
      begin
         for P of Pages loop
            for Ch of Changes loop
               declare
                  Doc : constant String :=
                    "<!DOCTYPE html><style>body { margin: 0; font-size: 16px; }</style>" & P.all;
                  Late  : constant Html_View_Handle := Fresh_View;
                  Early : constant Html_View_Handle := Fresh_View;
               begin
                  Show (Late, Doc, Ch.From);
                  Answer_Now := Ch.To;
                  Assets_Changed (Late);
                  Adi.Widget.Build_Items (+Late);
                  Show (Early, Doc, Ch.To);
                  Assert (Items_Of (Late) = Items_Of (Early),
                          Ch.From'Image & " then " & Ch.To'Image & ", as " & Ch.To'Image
                          & " from the start: " & P.all);
               end;
            end loop;
         end loop;
      end;

      --  The image callback is the result callback answering Available or
      --  Pending, asked no more often.
      declare
         Old : constant Html_View_Handle := Fresh_View (Result => False);
         New_View : constant Html_View_Handle := Fresh_View;
         Doc : constant String := Sized & "<p><img src='f' alt='again'><img src='f'></p>";
         type State_List is array (1 .. 2) of Asset_State;
         States : constant State_List := [Pending, Available];
      begin
         for State of States loop
            Image_Calls := 0;
            Result_Calls := 0;
            Show (Old, Doc, State);
            Show (New_View, Doc, State);
            Assets_Changed (Old);
            Adi.Widget.Build_Items (+Old);
            Assets_Changed (New_View);
            Adi.Widget.Build_Items (+New_View);
            Assert (Items_Of (Old) = Items_Of (New_View),
                    "the image callback lays out as the result callback: " & State'Image);
            Assert (Result_Calls = Image_Calls,
                    "and is asked as often:" & Result_Calls'Image & Image_Calls'Image);
         end loop;
         --  Available with no image is Pending.
         Answer_Owner := Adi.Image.Null_Image_Owner;
         Show (New_View, Sized, Available);
         Assert (Near (Panel (New_View).Width, 100.0) and then Find_Text_Item_Index (New_View, "alt") = 0,
                 "Available without an image is Pending");
         Answer_Owner := Adi.Image.Load_SVG_From_String
           ("<svg xmlns='http://www.w3.org/2000/svg' width='120' height='80'>"
            & "<rect width='120' height='80'/></svg>");
      end;

      Set_On_Load_Asset_Result (W, Result_Asset'Unrestricted_Access);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Show (W, Sized, Pending);
      Assert (Near (Panel.Width, 100.0) and then Near (Panel.Height, 40.0)
              and then Find_Text_Item_Index (W, "alt") = 0,
              "on its way: the box of its size, empty");
      Answer_Now := Failed;
      Assets_Changed (W);
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "alt") > 0 and then not Near (Panel.Width, 100.0),
              "failed: its alt text, its sizes not applying on a line");
      --  One callback at a time, the last set; the obsolescent setter
      --  is under test here.
      pragma Warnings (Off, "call to obsolescent procedure");
      Set_On_Load_Asset (W, Image_Asset'Unrestricted_Access);
      pragma Warnings (On, "call to obsolescent procedure");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "alt") = 0, "the image callback set replaces it: on its way");
      Set_On_Load_Asset_Result (W, Result_Asset'Unrestricted_Access);
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "alt") > 0, "and the result callback set replaces that");
      --  The obsolescent setter's null clears the result callback.
      pragma Warnings (Off, "call to obsolescent procedure");
      Set_On_Load_Asset (W, null);
      pragma Warnings (On, "call to obsolescent procedure");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "alt") = 0, "null clears it: on its way");
      Set_On_Load_Asset_Result (W, Result_Asset'Unrestricted_Access);
      Set_On_Load_Asset_Result (W, null);
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "alt") = 0, "so does a null result callback");

      Set_On_Load_Asset_Result (W, Result_Asset'Unrestricted_Access);
      Show (W, "<!DOCTYPE html><style>body { margin: 0; font-size: 16px; }</style>"
               & "<span style='float: left'><img src='f' width='100' height='40'"
               & " alt='A long alternative text that does not fit'"
               & " style='display: inline-block; background: rgb(7, 8, 9)'></span>", Failed);
      Assert (Near (Panel.Width, 100.0) and then Near (Panel.Height, 40.0),
              "an author's inline-block keeps its sizes");
      declare
         Idx : constant Natural := Find_Text_Item_Index (W, "long");
      begin
         Assert (Idx > 0 and then Adi.Widget.Get_Item (+W, Idx).Has_Clip, "its text clipped");
      end;
      Show (W, "<!DOCTYPE html><style>body { margin: 0; font-size: 16px; }</style>"
               & "<p><img width='100' height='40' alt='No source'"
               & " style='background: rgb(7, 8, 9)'></p>", Pending);
      Assert (Find_Text_Item_Index (W, "source") > 0, "an img naming no source will not load");
      declare
         Q : constant Html_View_Handle := Fresh_View;
         G : Adi.Core.Rectangle := (-1.0, -1.0, 0.0, 0.0);
         Clipped : Boolean := False;
      begin
         Set_Quirks_Detection (Q, True);
         Show (Q, "<body style='margin: 0'><p><img src='f' width='100' height='40'"
                  & " alt='A long alternative text that does not fit'"
                  & " style='background: rgb(7, 8, 9)'></p>", Failed);
         for I in 1 .. Adi.Widget.Item_Count (+Q) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+Q, I);
            begin
               if It.Kind = Adi.Widget.Panel_Item and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (7, 8, 9))
               then
                  G := It.Geometry;
               elsif It.Kind = Adi.Widget.Text_Item and then It.Has_Clip then
                  Clipped := True;
               end if;
            end;
         end loop;
         Assert (Near (G.Width, 100.0) and then Near (G.Height, 40.0) and then Clipped,
                 "quirks: failed, a box of its size, its alt text clipped in it");
      end;
      Answer_Now := Pending;
      Answer_Owner := Adi.Image.Null_Image_Owner;
      New_Line;
   end Test_Failed_Assets;

   procedure Test_Grid_Px_Track_Follows_Content_Scale is
      W   : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural;
   begin
      Put_Line ("Test: grid px tracks follow the content scale");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 300.0));
      Adi.Widget.Html_View.Set_Content_Scale (W, 2.0);
      Adi.Widget.Html_View.Set_HTML
        (W, "<div style='display: grid; grid-template-columns: 100px 1fr'>"
            & "<div style='height: 10px'></div><div>r</div></div>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "r");
      Assert (Idx > 0, "second cell text exists");
      if Idx > 0 then
         Assert (abs (Line_Item (W, Positive (Idx)).Geometry.X - 200.0) < 0.5,
                 "a 100px track is 200 wide at content scale 2");
      end if;
      New_Line;
   end Test_Grid_Px_Track_Follows_Content_Scale;

   --  Twice the content scale in twice the width lays every nested text
   --  run, em and rem margin, root font size and line height out at
   --  exactly twice the geometry:
   --  the fallback metrics this test measures with are linear in size.
   procedure Test_Content_Scale_Is_Linear is
      Doc : constant String :=
        "<style>:root { font-size: 20px; } body { font-size: 18px; }"
        & " h1 { font-size: 2em; margin: 0.5em 0px; line-height: 1.5em; }"
        & " div { padding: 1em; } p { margin: 1rem 0px; line-height: 30px; }</style>"
        & "<div><div><h1>deep heading</h1><p>deep text</p>"
        & "<div style='display: flex; gap: 1em'><span>flex one</span><span>two</span></div>"
        & "</div></div>";

      function Geometry_Of
        (Scale : Adi.Core.Pixel_Type; Needle : String) return Adi.Core.Rectangle
      is
         W : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
         Idx : Natural;
      begin
         Adi.Widget.Set_Geometry
           (+W, (X => 0.0, Y => 0.0, Width => 600.0 * Scale, Height => 600.0 * Scale));
         Adi.Widget.Html_View.Set_Content_Scale (W, Scale);
         Adi.Widget.Html_View.Set_HTML (W, Doc);
         Adi.Widget.Build_Items (+W);
         Idx := Find_Text_Item_Index (W, Needle);
         Assert (Idx > 0, Needle & " exists at scale" & Scale'Image);
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry
                 else (0.0, 0.0, 0.0, 0.0));
      end Geometry_Of;

      procedure Check (Needle : String) is
         One : constant Adi.Core.Rectangle := Geometry_Of (1.0, Needle);
         Two : constant Adi.Core.Rectangle := Geometry_Of (2.0, Needle);
      begin
         Assert (Nearly_Equal (Two.X, 2.0 * One.X, 0.5)
                 and then Nearly_Equal (Two.Y, 2.0 * One.Y, 0.5)
                 and then Nearly_Equal (Two.Width, 2.0 * One.Width, 0.5)
                 and then Nearly_Equal (Two.Height, 2.0 * One.Height, 0.5),
                 Needle & " doubles at scale 2: " & One.X'Image & One.Y'Image
                 & One.Width'Image & One.Height'Image & " ->" & Two.X'Image
                 & Two.Y'Image & Two.Width'Image & Two.Height'Image);
      end Check;
   begin
      Put_Line ("Test: content scale is linear at depth");
      Check ("heading");
      Check ("text");
      Check ("one");
      Check ("two");
      New_Line;
   end Test_Content_Scale_Is_Linear;

   --  A percentage font size is of the parent's, and a percentage line
   --  height of the element's own font size. The fallback metrics this
   --  test measures with are linear in size, so the ratios are exact.
   procedure Test_Percent_Font_And_Line_Height is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Item_Of (Needle : String) return Adi.Widget.Item is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx))
                 else Adi.Widget.Get_Item (+W, 1));
      end Item_Of;
   begin
      Put_Line ("Test: percentage font size and line height");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { font-size: 16px; line-height: 1.0; }</style>"
            & "<p>base</p>"
            & "<p style='font-size: 150%'>half</p>"
            & "<div style='font-size: 200%'><p style='font-size: 50%'>back</p></div>"
            & "<p style='line-height: 200%'>tall</p>"
            & "<p style='font-size: 150%; line-height: 200%'>both</p>");
      Adi.Widget.Build_Items (+W);

      declare
         Base : constant Adi.Widget.Item := Item_Of ("base");
         Half : constant Adi.Widget.Item := Item_Of ("half");
         Back : constant Adi.Widget.Item := Item_Of ("back");
         Tall : constant Adi.Widget.Item := Item_Of ("tall");
         Both : constant Adi.Widget.Item := Item_Of ("both");
      begin
         Assert (Nearly_Equal (Half.Geometry.Width, 1.5 * Base.Geometry.Width),
                 "font-size: 150% is half again the parent's:"
                 & Base.Geometry.Width'Image & " ->" & Half.Geometry.Width'Image);
         Assert (Nearly_Equal (Back.Geometry.Width, Base.Geometry.Width),
                 "200% then 50% comes back to the parent's size:"
                 & Back.Geometry.Width'Image);
         Assert (Nearly_Equal (Tall.Geometry.Height, 32.0),
                 "line-height: 200% of a 16px font is 32px:"
                 & Tall.Geometry.Height'Image);
         Assert (Nearly_Equal (Both.Geometry.Height, 48.0),
                 "line-height: 200% follows the element's own 24px font:"
                 & Both.Geometry.Height'Image);
      end;
      --  A percentage root size is of the default 16px.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>:root { font-size: 150%; } body { font-size: 1rem; line-height: 1.0; }</style>"
            & "<p>root</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Nearly_Equal (Item_Of ("root").Geometry.Height, 24.0),
              "1rem under :root { font-size: 150% } is 24px:"
              & Item_Of ("root").Geometry.Height'Image);

      --  A percentage line height is a length once computed: a child
      --  with a bigger font inherits it rather than doubling it.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { font-size: 16px; line-height: 1.0; }</style>"
            & "<p style='line-height: 200%'>outer <span style='font-size: 200%'>inner</span></p>");
      Adi.Widget.Build_Items (+W);
      Assert (Nearly_Equal (Item_Of ("inner").Geometry.Height, 32.0),
              "a 32px font inherits the parent's computed 32px line:"
              & Item_Of ("inner").Geometry.Height'Image);
      New_Line;
   end Test_Percent_Font_And_Line_Height;

   --  Sheet rules select with compounds, combinators and pseudo-classes,
   --  and cascade by specificity, then by the order written. Under
   --  line-height: 1.0 a line is as tall as its largest font, so the
   --  height of a word alone on its line reads the size a rule set.
   procedure Test_Selectors is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Size_Of (Needle : String) return Float is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0
                 then Float (Line_Item (W, Positive (Idx)).Geometry.Height)
                 else 0.0);
      end Size_Of;

      procedure Expect (Needle : String; Px : Float; What : String) is
         Got : constant Float := Size_Of (Needle);
      begin
         Assert (abs (Got - Px) < 0.01, What & ":" & Got'Image);
      end Expect;

      Base : constant String :=
        "<style>body { font-size: 16px; line-height: 1.0; } ";
   begin
      Put_Line ("Test: sheet selectors");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Adi.Widget.Html_View.Set_HTML
        (W, Base
            & "p span { font-size: 20px; } "
            & "div > em { font-size: 24px; } "
            & ".a.b { font-size: 28px; } "
            & "h6 + p { font-size: 12px; } "
            & "h5 ~ p { font-size: 10px; } "
            & "li:first-child { font-size: 30px; } "
            & "li:last-child { font-size: 8px; } "
            & "a[href] { font-size: 19px; } "
            & "p::before, .kept { font-size: 18px; } "
            & "body div i { font-size: 22px; } "
            & "html i.top { font-size: 26px; } "
            & "b + u { font-size: 21px; } s ~ q { font-size: 23px; } "
            & "[data-k] { font-size: 25px; } [title=Hi] { font-size: 27px; } "
            & "[open] { font-size: 29px; } a[href=''] { font-size: 31px; } "
            & "[lang=en] { font-size: 33px; } [p] { font-size: 35px; }"
            & "</style>"
            & "<p><span>inside</span></p><div><span>outside</span></div>"
            & "<div><em>child</em><p><em>grandchild</em></p></div>"
            & "<p class='b a'>both</p><p class='a'>one</p>"
            & "<h6>h</h6><p>next</p><p>after</p>"
            & "<div><h5>h</h5><h4>x</h4><p>later</p></div>"
            & "<ul><li>first</li><li>middle</li><li>last</li></ul>"
            & "<p><a href='#x'>link</a></p><p><a>bare</a></p>"
            & "<p class='kept'>kept</p>"
            & "<div><i>deep</i></div><i class='top'>top</i>"
            & "<div><b>b</b> text <!-- note --> <u>skips text</u></div>"
            & "<div><s>s</s> <b>b</b><br><q>over others</q></div>"
            & "<p data-k='1'>data</p><p title='Hi'>titled</p><p title='hi'>case</p>"
            & "<p open>valueless attribute</p><p><a href=''>empty href</a></p>"
            & "<p lang=en>unquoted</p><p>tagname</p>");
      Adi.Widget.Build_Items (+W);

      Expect ("inside", 20.0, "p span selects a descendant");
      Expect ("outside", 16.0, "p span skips a span outside any p");
      Expect ("child", 24.0, "div > em selects a child");
      Expect ("grandchild", 16.0, "div > em skips a grandchild");
      Expect ("both", 28.0, ".a.b selects an element with both classes");
      Expect ("one", 16.0, ".a.b skips an element with one");
      Expect ("next", 12.0, "h6 + p selects the next sibling");
      Expect ("after", 16.0, "h6 + p skips a later one");
      Expect ("later", 10.0, "h5 ~ p selects a later sibling");
      Expect ("first", 30.0, ":first-child");
      Expect ("middle", 16.0, "neither first nor last");
      Expect ("last", 8.0, ":last-child");
      Expect ("link", 19.0, "a[href] selects a link");
      Expect ("bare", 16.0, "a[href] skips an a without one");
      Expect ("kept", 18.0, "a selector outside the grammar drops only itself");
      Expect ("deep", 22.0, "the document root is body");
      Expect ("top", 26.0, "body sits under html");
      Expect ("skips", 21.0, "+ looks past text and comments to the element before");
      Expect ("over", 23.0, "~ looks past other elements");
      Expect ("data", 25.0, "[data-k] selects any attribute");
      Expect ("titled", 27.0, "[title=Hi]");
      Expect ("case", 16.0, "attribute values match case-sensitively");
      Expect ("valueless", 29.0, "an attribute without a value is present");
      Expect ("empty", 31.0, "an empty value is present, and equals ''");
      Expect ("unquoted", 33.0, "an unquoted value");
      Expect ("tagname", 16.0, "a tag's name is not one of its attributes");

      --  Specificity outweighs order; at equal weight the later rule wins;
      --  the style attribute outweighs every rule.
      Adi.Widget.Html_View.Set_HTML
        (W, Base
            & "#i { font-size: 30px; } p.c { font-size: 24px; } "
            & ".c { font-size: 8px; } p { font-size: 9px; } "
            & ".d { font-size: 12px; } .e { font-size: 14px; }"
            & "</style>"
            & "<p id='i' class='c'>id</p><p class='c'>class</p>"
            & "<p class='e d'>order</p>"
            & "<p id='i' style='font-size: 11px'>inline</p>");
      Adi.Widget.Build_Items (+W);
      Expect ("id", 30.0, "an id outweighs classes written after it");
      Expect ("class", 24.0, "p.c outweighs a later .c");
      Expect ("order", 14.0, "the later of two equal rules wins");
      Expect ("inline", 11.0, "the style attribute outweighs an id");

      --  :hover and :active follow the link under the pointer, and the
      --  elements it is inside.
      Adi.Widget.Html_View.Set_HTML
        (W, Base
            & "a:hover { font-size: 24px; } p:hover .x { font-size: 20px; } "
            & "a:active { font-size: 32px; }"
            & "</style>"
            & "<p><a href='#a'>hot</a><br><span class='x'>near</span></p>"
            & "<p><span class='x'>far</span></p>");
      Adi.Widget.Build_Items (+W);
      Expect ("hot", 16.0, "nothing is hovered at first");
      Expect ("near", 16.0, "nor is its paragraph");

      Adi.Widget.Set_Hovered (+W);
      declare
         G : constant Adi.Core.Rectangle :=
           Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "hot")).Geometry;
         X : constant Adi.Core.Pixel_Type := G.X + G.Width / 2.0;
         Y : constant Adi.Core.Pixel_Type := G.Y + G.Height / 2.0;
      begin
         Adi.Widget.On_Mouse_Move (+W, X => X, Y => Y);
         Adi.Widget.Build_Items (+W);
         Expect ("hot", 24.0, "a:hover selects the link under the pointer");
         Expect ("near", 20.0, "p:hover selects the paragraph holding it");
         Expect ("far", 16.0, "another paragraph is not hovered");

         Adi.Widget.On_Mouse_Down
           (+W, X => X, Y => Y, Button => Adi.Core.Left_Button, Clicks => 1);
         Adi.Widget.Build_Items (+W);
         Expect ("hot", 32.0, "a:active selects the pressed link");
         Adi.Widget.On_Mouse_Up (+W, X => X, Y => Y, Button => Adi.Core.Left_Button);
         Adi.Widget.Build_Items (+W);
         Expect ("hot", 24.0, "releasing it leaves it hovered");
      end;

      Adi.Widget.Set_Hovered (+W, False);
      Adi.Widget.Build_Items (+W);
      Expect ("hot", 16.0, "a pointer outside the view hovers nothing in it");

      --  Generated content follows the pointer too, though generated
      --  nodes are kept from one layout to the next.
      Adi.Widget.Html_View.Set_HTML
        (W, Base & "a::after { content: 'rest'; } a:hover::after { content: 'over'; }</style>"
            & "<p><a href='#a'>link</a></p>");
      Adi.Widget.Build_Items (+W);
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "rest") > 0, "::after before the pointer comes");
      Adi.Widget.Set_Hovered (+W);
      declare
         G : constant Adi.Core.Rectangle :=
           Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "link")).Geometry;
      begin
         Adi.Widget.On_Mouse_Move (+W, X => G.X + G.Width / 2.0, Y => G.Y + G.Height / 2.0);
         Adi.Widget.Build_Items (+W);
         Assert (Find_Text_Item_Index (W, "over") > 0 and then Find_Text_Item_Index (W, "rest") = 0,
                 "a:hover::after takes over while hovered");
      end;
      Adi.Widget.Set_Hovered (+W, False);
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "rest") > 0 and then Find_Text_Item_Index (W, "over") = 0,
              "and gives way when the pointer leaves");

      --  A new document starts with nothing hovered or pressed.
      Adi.Widget.Set_Hovered (+W);
      Adi.Widget.Html_View.Set_HTML
        (W, Base & "a:hover { font-size: 24px; } a:active { font-size: 32px; }</style>"
            & "<p><a href='#a'>cold</a></p>");
      Adi.Widget.Build_Items (+W);
      Expect ("cold", 16.0, "a reparse forgets the hovered link");

      --  Places among siblings, counted once per parent: from either
      --  end, of all and of a type, text between them not counted.
      Adi.Widget.Html_View.Set_HTML
        (W, Base
            & "li:nth-child(2n+1) { font-size: 20px; } "
            & "li:nth-last-child(1) { font-size: 24px; } "
            & "p:nth-of-type(2) { font-size: 30px; } "
            & "p:nth-last-of-type(1) { font-size: 12px; } "
            & "h5:only-of-type { font-size: 26px; } "
            & "</style>"
            & "<ul><li>l1</li> gap <li>l2</li><li>l3</li><li>l4</li></ul>"
            & "<div><p>e1</p><h5>b1</h5><p>e2</p> text <p>e3</p>"
            & "<section><p>inner</p></section></div>");
      Adi.Widget.Build_Items (+W);
      Expect ("l1", 20.0, ":nth-child(2n+1) takes the first");
      Expect ("l2", 16.0, "not the second, text between them aside");
      Expect ("l3", 20.0, "the third");
      Expect ("l4", 24.0, ":nth-last-child(1) takes the last");
      Expect ("e1", 16.0, ":nth-of-type(2) leaves the first");
      Expect ("e2", 30.0, ":nth-of-type counts its type alone");
      Expect ("e3", 12.0, ":nth-last-of-type counts from the end");
      Expect ("b1", 26.0, ":only-of-type among siblings of other types");
      Expect ("inner", 12.0, "a nested element counts among its own siblings");

      --  The places hold across the pointer moving, which drops them
      --  with the cascades.
      Adi.Widget.Html_View.Set_HTML
        (W, Base
            & "li:nth-child(2):hover a { font-size: 24px; } "
            & "li:nth-last-child(2) a { font-size: 20px; }</style>"
            & "<ul><li><a href='#1'>one</a></li><li><a href='#2'>two</a></li>"
            & "<li><a href='#3'>three</a></li></ul>");
      Adi.Widget.Build_Items (+W);
      Expect ("two", 20.0, "before the pointer comes");
      Adi.Widget.Set_Hovered (+W);
      for Round in 1 .. 2 loop
         declare
            G : constant Adi.Core.Rectangle :=
              Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "three")).Geometry;
         begin
            Adi.Widget.On_Mouse_Move (+W, X => G.X + G.Width / 2.0, Y => G.Y + G.Height / 2.0);
            Adi.Widget.Build_Items (+W);
            Expect ("two", 20.0, "another item hovered, round" & Round'Image);
         end;
         declare
            G : constant Adi.Core.Rectangle :=
              Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "two")).Geometry;
         begin
            Adi.Widget.On_Mouse_Move (+W, X => G.X + G.Width / 2.0, Y => G.Y + G.Height / 2.0);
            Adi.Widget.Build_Items (+W);
            Expect ("two", 24.0, "the second item hovered, round" & Round'Image);
            Expect ("one", 16.0, "the first is not, round" & Round'Image);
         end;
      end loop;
      Adi.Widget.Set_Hovered (+W, False);
      Adi.Widget.Build_Items (+W);
      Expect ("two", 20.0, "and after the pointer leaves");

      --  A selector written more than once is matched once for all its
      --  rules, which still cascade in the order written.
      Adi.Widget.Html_View.Set_HTML
        (W, Base
            & ".r { font-size: 10px; } .q { font-size: 12px; } .r { font-size: 10px; } "
            & ".s { font-size: 10px; } .t { font-size: 12px; } "
            & "p.u { font-size: 14px; } .u { font-size: 18px; } p.u { font-size: 22px; } "
            & "</style>"
            & "<p class='q r'>rq</p><p class='t s'>st</p><p class='u'>u</p>");
      Adi.Widget.Build_Items (+W);
      Expect ("rq", 10.0, "the later copy of a repeated selector wins");
      Expect ("st", 12.0, "a later selector of equal weight wins");
      Expect ("u", 22.0, "copies of a weightier selector order among themselves");
      New_Line;
   end Test_Selectors;

   --  width, height, their limits and auto margins size a block in normal
   --  flow, border-box; a percentage height is of a declared one.
   procedure Test_Block_Sizing is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Geom (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry
                 else (0.0, 0.0, 0.0, 0.0));
      end Geom;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      function Gap (Above, Below : String) return Adi.Core.Pixel_Type is
        (Geom (Below).Y - Geom (Above).Y);
   begin
      Put_Line ("Test: block sizing");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { font-size: 16px; line-height: 1.0; } p { margin: 0; }</style>"
            & "<div style='width: 200px; margin-left: auto'>right</div>"
            & "<div style='max-width: 300px; margin: 0 auto'>centred</div>"
            & "<div style='width: 50%; margin: 0 auto'>half</div>"
            & "<div style='width: 200px; padding-left: 20px; margin-left: auto'>contentbox</div>"
            & "<div style='width: 200px; padding-left: 20px; margin-left: auto; "
            & "box-sizing: border-box'>borderbox</div>"
            & "<div style='min-width: 300px; max-width: 100px; margin-left: auto'>minwins</div>"
            & "<div style='width: 900px; margin: 0 auto'>toowide</div>"
            & "<div style='width: 200px; margin-right: auto; margin-left: 10px'>leftauto</div>"
            & "<div style='width: 100px'>narrow words wrap here</div>"
            & "<div style='height: 100px'>tall</div><div>aftertall</div>"
            & "<div style='height: 10px'>short<br>overflow</div><div>aftershort</div>"
            & "<div style='height: 100px; padding: 10px'>padded</div><div>afterpadded</div>"
            & "<div style='height: 100px; padding: 10px; box-sizing: border-box'>bpadded</div>"
            & "<div>afterbpadded</div>"
            & "<div style='min-height: 50px'>minh</div><div>afterminh</div>"
            & "<div style='max-height: 20px'>maxh<br>b<br>c</div><div>aftermaxh</div>"
            & "<div style='height: 200px'><div style='height: 50%'>pct</div><div>afterpct</div></div>"
            & "<div><div style='height: 50%'>autopct</div><div>afterautopct</div></div>"
            & "<div style='height: 50px'><p style='margin-bottom: 30px'>inner</p></div><div>afterinner</div>"
            & "<div style='display: flex'><div><div style='width: 150px'>fixed</div></div><div>beside</div></div>"
            & "<div style='display: flex'><div><div style='width: 50%'>pctin</div></div><div>pctbeside</div></div>"
            & "<p>flextop</p><div style='height: 200px'><div style='display: flex; "
            & "flex-direction: column; justify-content: flex-end; height: 50%'><div>flexend</div></div></div>"
            & "<div style='max-height: 100px'><p style='margin-bottom: 20px'>capm</p></div>"
            & "<p style='margin-top: 30px'>aftercapm</p>"
            & "<hr style='width: 50%; margin: 0 auto; height: 4px; border: none'>");
      Adi.Widget.Build_Items (+W);

      Expect ("margin-left: auto pushes a sized block right", Geom ("right").X, 400.0);
      Expect ("max-width with auto margins centres", Geom ("centred").X, 150.0);
      Expect ("a percentage width with auto margins centres", Geom ("half").X, 150.0);
      Expect ("width is the content box's", Geom ("contentbox").X, 400.0);
      Expect ("under border-box, the border box's", Geom ("borderbox").X, 420.0);
      Expect ("min-width outweighs max-width", Geom ("minwins").X, 300.0);
      Expect ("auto margins of an overwide block are zero", Geom ("toowide").X, 0.0);
      Expect ("margin-right: auto keeps the left margin", Geom ("leftauto").X, 10.0);
      Assert (Geom ("wrap").Y > Geom ("narrow").Y, "content wraps at the declared width");

      Expect ("height", Gap ("tall", "aftertall"), 100.0);
      Expect ("content overflows a short height", Gap ("short", "aftershort"), 10.0);
      Expect ("height is the content box's", Gap ("padded", "afterpadded"), 100.0 + 10.0);
      Expect ("a border-box height, the border box's", Gap ("bpadded", "afterbpadded"), 100.0 - 10.0);
      Expect ("min-height", Gap ("minh", "afterminh"), 50.0);
      Expect ("max-height", Gap ("maxh", "aftermaxh"), 20.0);
      Expect ("a percentage of a declared height", Gap ("pct", "afterpct"), 100.0);
      Expect ("a percentage of an auto height is auto", Gap ("autopct", "afterautopct"), 16.0);
      Expect ("a child's margin stays inside a declared height", Gap ("inner", "afterinner"), 50.0);
      Expect ("a sized block counts at its width in a flex item's measure",
              Geom ("beside").X, 150.0);
      Expect ("a percentage width counts as auto in a flex item's measure",
              Geom ("pctbeside").X, Geom ("pctin").Width);
      Expect ("a flex container's percentage height is of its block's",
              Gap ("flextop", "flexend"), 16.0 + 100.0 - 16.0);
      Expect ("max-height alone lets the last child's margin collapse",
              Gap ("capm", "aftercapm"), 16.0 + 30.0);

      declare
         Found : Boolean := False;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               G : constant Adi.Core.Rectangle := Adi.Widget.Get_Item (+W, I).Geometry;
            begin
               if abs (G.Height - 4.0) < 0.01 then
                  Found := True;
                  Expect ("hr width", G.Width, 300.0);
                  Expect ("hr centred by auto margins", G.X, 150.0);
               end if;
            end;
         end loop;
         Assert (Found, "the 4px hr is laid out");
      end;
      New_Line;
   end Test_Block_Sizing;

   --  box-sizing in a document (CSS Sizing 3, 3.3): each box's border
   --  box as Chromium lays the same document out.
   procedure Test_Box_Sizing is
      use type Adi.Core.Pixel_Type;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      --  The panel painted in rgb(10, 20, K).
      function Box (K : Natural) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (10, 20, K))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (-1.0, -1.0, -1.0, -1.0);
      end Box;

      procedure Expect
        (What : String; K : Natural; X, Y, Width, Height : Adi.Core.Pixel_Type)
      is
         G : constant Adi.Core.Rectangle := Box (K);
      begin
         Assert (abs (G.X - X) < 0.5 and then abs (G.Y - Y) < 0.5
                 and then abs (G.Width - Width) < 0.5
                 and then abs (G.Height - Height) < 0.5,
                 What & ", box" & K'Image & ":" & G.X'Image & G.Y'Image
                 & G.Width'Image & G.Height'Image);
      end Expect;

      procedure Load (Doc : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, Doc);
         Adi.Widget.Build_Items (+W);
      end Load;
   begin
      Put_Line ("Test: box-sizing");
      Adi.Widget.Html_View.Set_Quirks_Detection (W, True);
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 800.0, Height => 600.0));

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><div"
         & " id=B1 style=""width:100px;height:50px;padding:3px 5px 7px 11px;border:solid;"
         & "border-width:2px 4px 6px 8px;background:rgb(10,20,1);""></div><div id=B2 styl"
         & "e=""width:40%;height:calc(10% + 20px);padding:3px 5px 7px 11px;border:solid;b"
         & "order-width:2px 4px 6px 8px;background:rgb(10,20,2);""></div><div id=B3 style"
         & "=""min-width:150px;max-width:60px;max-height:20px;padding:3px 5px 7px 11px;bo"
         & "rder:solid;border-width:2px 4px 6px 8px;background:rgb(10,20,3);""><div style"
         & "=""width:50px;height:30px""></div></div></div>");
      declare
         What : constant String :=
           "content-box: a size, a percentage and calc, and limits size the content box";
      begin
         Expect (What, 1, 0.0, 0.0, 128.0, 68.0);
         Expect (What, 2, 0.0, 68.0, 188.0, 68.0);
         Expect (What, 3, 0.0, 136.0, 178.0, 38.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><div"
         & " id=B1 style=""box-sizing:border-box;width:100px;height:50px;padding:3px 5px "
         & "7px 11px;border:solid;border-width:2px 4px 6px 8px;background:rgb(10,20,1);"""
         & "></div><div id=B2 style=""box-sizing:border-box;width:10px;height:10px;paddin"
         & "g:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;background:rgb("
         & "10,20,2);""></div></div>");
      declare
         What : constant String :=
           "border-box: the border box, its content no less than nothing";
      begin
         Expect (What, 1, 0.0, 0.0, 100.0, 50.0);
         Expect (What, 2, 0.0, 50.0, 28.0, 18.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><div"
         & " id=B1 style=""box-sizing:border-box;width:200px;background:rgb(10,20,1);""><d"
         & "iv id=B2 style=""width:100px;height:20px;padding:3px 5px 7px 11px;border:soli"
         & "d;border-width:2px 4px 6px 8px;background:rgb(10,20,2);""></div></div></div>");
      declare
         What : constant String :=
           "border-box on a parent is not inherited";
      begin
         Expect (What, 1, 0.0, 0.0, 200.0, 38.0);
         Expect (What, 2, 0.0, 0.0, 128.0, 38.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}*,*::before,*::after{box-sizing:border-box}</style><div style=""positi"
         & "on:relative;width:400px;height:300px;""><div id=B1 style=""width:100px;height:"
         & "50px;padding:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;back"
         & "ground:rgb(10,20,1);""></div><div id=B2 style=""box-sizing:content-box;width:1"
         & "00px;height:50px;padding:3px 5px 7px 11px;border:solid;border-width:2px 4px "
         & "6px 8px;background:rgb(10,20,2);""></div></div>");
      declare
         What : constant String :=
           "a border-box reset, and content-box under it";
      begin
         Expect (What, 1, 0.0, 0.0, 100.0, 50.0);
         Expect (What, 2, 0.0, 50.0, 128.0, 68.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}html{box-sizing:border-box}*,*::before,*::after{box-sizing:inherit}</"
         & "style><div style=""position:relative;width:400px;height:300px;""><div id=B1 st"
         & "yle=""width:100px;height:50px;padding:3px 5px 7px 11px;border:solid;border-wi"
         & "dth:2px 4px 6px 8px;background:rgb(10,20,1);""></div><div style=""box-sizing:c"
         & "ontent-box""><div id=B2 style=""width:100px;height:20px;padding:3px 5px 7px 11"
         & "px;border:solid;border-width:2px 4px 6px 8px;background:rgb(10,20,2);""></div"
         & "></div></div>");
      declare
         What : constant String :=
           "inherit takes the parent's, down a chain";
      begin
         Expect (What, 1, 0.0, 0.0, 100.0, 50.0);
         Expect (What, 2, 0.0, 50.0, 128.0, 38.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}html{box-sizing:inherit;background:white}body{box-sizing:inherit;widt"
         & "h:100px;height:20px;padding:0 10px;background:rgb(10,20,1);}</style><body id"
         & "=B1></body>");
      declare
         What : constant String :=
           "html's inherit is the initial value";
      begin
         Expect (What, 1, 0.0, 0.0, 120.0, 20.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><div"
         & " id=B2 style=""float:left;width:60px;min-height:70px;padding:3px 5px 7px 11px"
         & ";border:solid;border-width:2px 4px 6px 8px;background:rgb(10,20,2);""></div><"
         & "div id=B1 style=""display:inline-block;vertical-align:top;width:100px;height:"
         & "50px;padding:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;back"
         & "ground:rgb(10,20,1);""></div></div>");
      declare
         What : constant String :=
           "floats and inline-blocks";
      begin
         Expect (What, 1, 88.0, 0.0, 128.0, 68.0);
         Expect (What, 2, 0.0, 0.0, 88.0, 88.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><div"
         & " id=B1 style=""position:absolute;left:10px;top:10px;width:100px;height:50px;p"
         & "adding:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;background"
         & ":rgb(10,20,1);""></div><div id=B2 style=""position:absolute;left:10px;right:10"
         & "px;bottom:10px;max-width:200px;height:20%;padding:3px 5px 7px 11px;border:so"
         & "lid;border-width:2px 4px 6px 8px;background:rgb(10,20,2);""></div></div>");
      declare
         What : constant String :=
           "absolutely positioned: sizes, and the insets' equations";
      begin
         Expect (What, 1, 10.0, 10.0, 128.0, 68.0);
         Expect (What, 2, 10.0, 212.0, 228.0, 78.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;displa"
         & "y:flex;align-items:flex-start""><div id=B1 style=""width:100px;height:50px;pad"
         & "ding:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;background:r"
         & "gb(10,20,1);""></div><div id=B2 style=""flex:0 0 80px;padding:3px 5px 7px 11px"
         & ";border:solid;border-width:2px 4px 6px 8px;background:rgb(10,20,2);""></div><"
         & "div id=B3 style=""flex:1;max-width:50px;padding:3px 5px 7px 11px;border:solid"
         & ";border-width:2px 4px 6px 8px;background:rgb(10,20,3);""></div></div>");
      declare
         What : constant String :=
           "flex items: width, flex-basis and max-width";
      begin
         Expect (What, 1, 0.0, 0.0, 128.0, 68.0);
         Expect (What, 2, 128.0, 0.0, 108.0, 18.0);
         Expect (What, 3, 236.0, 0.0, 78.0, 18.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0}</style><div style=""width:400px;display:flex;"
         & "flex-direction:column;align-items:flex-start""><div id=B1 style=""align-self:normal;"
         & "height:20px;background:rgb(10,20,1);""></div></div>");
      Expect ("flex items: align-self: normal stretches", 1, 0.0, 0.0, 400.0, 20.0);

      --  A template after its fallback is the one laid out: where the
      --  second of four items goes in 800 pixels.
      declare
         type Pair is record
            Css  : access constant String;
            X, W : Adi.Core.Pixel_Type;
         end record;
         Pairs : constant array (Positive range <>) of Pair :=
           [
            (new String'("grid-template-columns: 1fr 1fr;"
                         & "grid-template-columns: repeat(auto-fill, minmax(200px, 1fr))"), 200.0, 200.0),
            (new String'("gap: 10px; grid-template-columns: repeat(4, 1fr);"
                         & "grid-template-columns: repeat(auto-fit, minmax(100px, 1fr))"), 202.5, 192.5),
            (new String'("grid-template-columns: repeat(3, 1fr);"
                         & "grid-template-columns: repeat(3, minmax(min(100%, 100px), 1fr))"), 266.667, 266.667),
            (new String'("grid-template-columns: 200px 1fr} @media (min-width: 1px) {"
                         & " .g {grid-template-columns: 25% 75%}"), 200.0, 600.0),
            (new String'("grid-template-columns: 240px 1fr;"
                         & "grid-template-columns: 240px calc(100% - 240px)"), 240.0, 560.0),
            (new String'("grid-template-columns: auto 1fr;"
                         & "grid-template-columns: fit-content(200px) 1fr"), 18.0, 782.0),
            (new String'("grid-template-columns: 1fr 1fr; grid: auto-flow / 50% 50%"), 400.0, 400.0),
            (new String'("grid-template-areas: 'a b'; grid-template-columns: 200px 1fr;"
                         & "grid-template-columns: 30% 70%"), 240.0, 560.0)];
      begin
         for P of Pairs loop
            Load
              ("<!DOCTYPE html><style>body{margin:0} i{display:block;height:20px}"
               & "b{display:block;width:18px} .g{display:grid;width:800px;" & P.Css.all & "}</style>"
               & "<div class=g><i style='background:rgb(10,20,1)'><b></b></i>"
               & "<i style='background:rgb(10,20,2)'></i><i></i><i></i></div>");
            Expect ("grid: " & P.Css.all, 2, P.X, 0.0, P.W, 20.0);
         end loop;
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;displa"
         & "y:flex;flex-direction:column;align-items:flex-start""><div id=B1 style=""flex:"
         & "0 0 60px;padding:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;"
         & "background:rgb(10,20,1);""></div><div id=B2 style=""height:40px;min-width:120p"
         & "x;padding:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;backgro"
         & "und:rgb(10,20,2);""></div></div>");
      declare
         What : constant String :=
           "flex items in a column: flex-basis and min-width";
      begin
         Expect (What, 1, 0.0, 0.0, 28.0, 78.0);
         Expect (What, 2, 0.0, 78.0, 148.0, 58.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;displa"
         & "y:grid;grid-template-columns:200px 100px""><div id=B1 style=""width:100px;heig"
         & "ht:50px;padding:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;b"
         & "ackground:rgb(10,20,1);""></div><div id=B2 style=""padding:3px 5px 7px 11px;bo"
         & "rder:solid;border-width:2px 4px 6px 8px;background:rgb(10,20,2);""></div></di"
         & "v>");
      declare
         What : constant String :=
           "grid items";
      begin
         Expect (What, 1, 0.0, 0.0, 128.0, 68.0);
         Expect (What, 2, 200.0, 0.0, 100.0, 300.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><tab"
         & "le cellspacing=0 id=B1 style=""width:200px;height:50px;padding:3px 5px 7px 11"
         & "px;border:solid;border-width:2px 4px 6px 8px;background:rgb(10,20,1);""><tr><"
         & "td><div style=""width:50px;height:30px""></div></td></tr></table><div id=B2 st"
         & "yle=""display:table;width:200px;padding:3px 5px 7px 11px;border:solid;border-"
         & "width:2px 4px 6px 8px;background:rgb(10,20,2);""><div style=""width:50px;heigh"
         & "t:30px""></div></div><table cellspacing=0><tr><td id=B3 style=""width:100px;he"
         & "ight:40px;padding:3px 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px"
         & ";background:rgb(10,20,3);""></td></tr></table><table cellspacing=0 style=""wid"
         & "th:300px""><tr><td id=B4 style=""width:50%;height:10px;padding:3px 5px 7px 11p"
         & "x;border:solid;border-width:2px 4px 6px 8px;background:rgb(10,20,4);""></td><"
         & "td></td></tr></table></div>");
      declare
         What : constant String :=
           "tables: border-box; a cell's length, its content box; a percentage, its border box";
      begin
         Expect (What, 1, 0.0, 0.0, 200.0, 50.0);
         Expect (What, 2, 0.0, 50.0, 228.0, 48.0);
         Expect (What, 3, 0.0, 98.0, 128.0, 58.0);
         Expect (What, 4, 0.0, 156.0, 150.0, 28.0);
      end;

      Load
        ("<style>body{margin:0;font-size:16px;line-height:1.0}td,th{padding:0}</style>"
         & "<table cellspacing=0><tr><td id=B1 style=""width:100px;height:40px;padding:3p"
         & "x 5px 7px 11px;border:solid;border-width:2px 4px 6px 8px;background:rgb(10,2"
         & "0,1);""></td></tr></table>");
      declare
         What : constant String :=
           "in quirks mode a cell's height is its border box's";
      begin
         Expect (What, 1, 0.0, 0.0, 128.0, 40.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><hr id=B1 style=""margin:0;width:100px;height:4px;padding:0 5p"
         & "x;border:1px solid;background:rgb(10,20,1);"">");
      declare
         What : constant String :=
           "hr";
      begin
         Expect (What, 1, 0.0, 0.0, 112.0, 6.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><div"
         & " id=B1 style=""box-sizing:border-box;width:10px;height:10px;padding:20px;back"
         & "ground:rgb(10,20,1);""></div><div id=B2 style=""box-sizing:border-box;width:10"
         & "px;height:10px;padding:20px;border:3px solid;padding:0;background:rgb(10,20,"
         & "2);""></div></div>");
      declare
         What : constant String :=
           "a border box is no smaller than its padding and border: blocks";
      begin
         Expect (What, 1, 0.0, 0.0, 40.0, 40.0);
         Expect (What, 2, 0.0, 40.0, 10.0, 10.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><div"
         & " id=B1 style=""float:left;box-sizing:border-box;width:10px;height:10px;paddin"
         & "g:20px;background:rgb(10,20,1);""></div><div id=B2 style=""display:inline-bloc"
         & "k;vertical-align:top;box-sizing:border-box;width:10px;height:10px;padding:20"
         & "px;background:rgb(10,20,2);""></div></div>");
      declare
         What : constant String :=
           "the floor: floats and inline-blocks";
      begin
         Expect (What, 1, 0.0, 0.0, 40.0, 40.0);
         Expect (What, 2, 40.0, 0.0, 40.0, 40.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;""><div"
         & " id=B1 style=""position:absolute;left:0;top:0;box-sizing:border-box;width:10p"
         & "x;height:10px;padding:20px;background:rgb(10,20,1);""></div><div id=B2 style="
         & """position:absolute;left:100px;right:290px;top:100px;bottom:190px;box-sizing:"
         & "border-box;padding:20px;background:rgb(10,20,2);""></div><div id=B3 style=""po"
         & "sition:absolute;left:200px;top:200px;min-width:5px;max-width:8px;max-height:"
         & "8px;box-sizing:border-box;padding:20px;background:rgb(10,20,3);""></div></div"
         & ">");
      declare
         What : constant String :=
           "the floor: absolutely positioned, by size, limits and insets";
      begin
         Expect (What, 1, 0.0, 0.0, 40.0, 40.0);
         Expect (What, 2, 100.0, 100.0, 40.0, 40.0);
         Expect (What, 3, 200.0, 200.0, 40.0, 40.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;displa"
         & "y:flex;align-items:flex-start""><div id=B1 style=""box-sizing:border-box;width"
         & ":10px;height:10px;padding:20px;background:rgb(10,20,1);""></div><div id=B2 st"
         & "yle=""flex:0 0 10px;box-sizing:border-box;padding:20px;height:10px;background"
         & ":rgb(10,20,2);""></div><div id=B3 style=""flex:0 1 auto;width:300px;overflow:h"
         & "idden;padding:0 30px;background:rgb(10,20,3);""></div><div id=B4 style=""flex:"
         & "none;width:300px;height:10px;background:rgb(10,20,4);""></div></div>");
      declare
         What : constant String :=
           "the floor: flex items, flex-basis and a shrunk item";
      begin
         Expect (What, 1, 0.0, 0.0, 40.0, 40.0);
         Expect (What, 2, 40.0, 0.0, 40.0, 40.0);
         Expect (What, 3, 80.0, 0.0, 60.0, 0.0);
         Expect (What, 4, 140.0, 0.0, 300.0, 10.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;displa"
         & "y:flex;flex-direction:column;align-items:flex-start""><div id=B1 style=""box-s"
         & "izing:border-box;width:10px;height:10px;padding:20px;background:rgb(10,20,1)"
         & ";""></div><div id=B2 style=""flex:0 0 10px;box-sizing:border-box;padding:20px;"
         & "width:10px;background:rgb(10,20,2);""></div></div>");
      declare
         What : constant String :=
           "the floor: flex items in a column";
      begin
         Expect (What, 1, 0.0, 0.0, 40.0, 40.0);
         Expect (What, 2, 0.0, 40.0, 40.0, 40.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><div style=""position:relative;width:400px;height:300px;displa"
         & "y:grid;grid-template-columns:200px 50px""><div id=B1 style=""box-sizing:border"
         & "-box;width:10px;height:10px;padding:20px;background:rgb(10,20,1);""></div><di"
         & "v id=B2 style=""box-sizing:border-box;padding:0 40px;background:rgb(10,20,2);"
         & """></div></div>");
      declare
         What : constant String :=
           "the floor: grid items, past their cell";
      begin
         Expect (What, 1, 0.0, 0.0, 40.0, 40.0);
         Expect (What, 2, 200.0, 0.0, 80.0, 300.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><hr id=B1 style=""margin:0;box-sizing:border-box;width:10px;he"
         & "ight:10px;padding:5px;border:2px solid;background:rgb(10,20,1);""><hr id=B2 s"
         & "tyle=""margin:20px 0 0;width:50px;border:3px solid;padding:0;background:rgb(1"
         & "0,20,2);"">");
      declare
         What : constant String :=
           "the floor: hr";
      begin
         Expect (What, 1, 0.0, 0.0, 14.0, 14.0);
         Expect (What, 2, 0.0, 34.0, 56.0, 6.0);
      end;

      Load
        ("<!DOCTYPE html><style>body{margin:0;font-size:16px;line-height:1.0}td,th{pad"
         & "ding:0}</style><table cellspacing=0><tr><td id=B1 style=""box-sizing:border-b"
         & "ox;width:10px;height:10px;padding:20px;background:rgb(10,20,1);""></td></tr><"
         & "/table>");
      declare
         What : constant String :=
           "the floor: cells";
      begin
         Expect (What, 1, 0.0, 0.0, 40.0, 40.0);
      end;

      --  A maximum caps the automatic minimum too (CSS Flexbox 4.5).
      Load
        ("<!DOCTYPE html><style>body{margin:0}</style>"
         & "<div style='display:flex;flex-direction:column;width:100px;height:200px'>"
         & "<div style='height:40px;max-height:30px;background:rgb(10,20,1)'></div>"
         & "<div style='height:20px;background:rgb(10,20,2)'></div></div>"
         & "<div style='display:flex;width:100px;height:20px'>"
         & "<div style='max-width:30px;background:rgb(10,20,3)'><div style='width:50px'></div></div>"
         & "</div>");
      Expect ("a column item's max-height", 1, 0.0, 0.0, 100.0, 30.0);
      Expect ("and the item after it", 2, 0.0, 30.0, 100.0, 20.0);
      Expect ("a row item's max-width", 3, 0.0, 200.0, 30.0, 20.0);

      --  A column item shrinks below its declared height, down to its
      --  content (CSS Flexbox 4.5, 9.7), and what it holds is laid out
      --  in the height it comes to (9.8).
      Load
        ("<!DOCTYPE html><style>body{margin:0}.c{display:flex;flex-direction:column;"
         & "width:100px;height:50px}.c>div{height:40px}</style>"
         & "<div class=c><div style='background:rgb(10,20,1);display:flex;align-items:center'>"
         & "<p style='margin:0;width:10px;height:5px;background:rgb(10,20,2)'></p></div>"
         & "<div style='background:rgb(10,20,3)'></div></div>"
         & "<div class=c><div style='background:rgb(10,20,4)'><div style='height:30px'></div></div>"
         & "<div style='background:rgb(10,20,5)'></div></div>"
         & "<div class=c><div style='background:rgb(10,20,6);flex-shrink:0'></div>"
         & "<div style='background:rgb(10,20,7);min-height:15px'></div></div>"
         & "<div class=c style='height:100px'><div style='background:rgb(10,20,8);flex:1;height:80px'>"
         & "</div><div style='background:rgb(10,20,9);flex:1'></div></div>");
      Expect ("two 40px items share 50px", 1, 0.0, 0.0, 100.0, 25.0);
      Expect ("content centred in the shrunk box", 2, 0.0, 10.0, 10.0, 5.0);
      Expect ("the second of them", 3, 0.0, 25.0, 100.0, 25.0);
      Expect ("content holds an item", 4, 0.0, 50.0, 100.0, 30.0);
      Expect ("and the other gives way", 5, 0.0, 80.0, 100.0, 20.0);
      Expect ("flex-shrink: 0 keeps the height", 6, 0.0, 100.0, 100.0, 40.0);
      Expect ("a minimum holds", 7, 0.0, 140.0, 100.0, 15.0);
      Expect ("a zero basis stands over a height", 8, 0.0, 150.0, 100.0, 50.0);
      Expect ("both sharing alike", 9, 0.0, 200.0, 100.0, 50.0);

      --  Items shrink in proportion to their inner base size (9.7).
      Load
        ("<!DOCTYPE html><style>body{margin:0}.c{display:flex;width:50px;height:50px}"
         & ".c>div{box-sizing:border-box;width:40px;height:40px}</style>"
         & "<div class=c><div style='background:rgb(10,20,1);padding:0 15px'></div>"
         & "<div style='background:rgb(10,20,2)'></div></div>"
         & "<div class=c style='flex-direction:column'>"
         & "<div style='background:rgb(10,20,3);padding:10px 0;border:solid;border-width:5px 0'></div>"
         & "<div style='background:rgb(10,20,4)'></div></div>");
      Expect ("padding takes no part in shrinking", 1, 0.0, 0.0, 34.0, 40.0);
      Expect ("the item beside it gives more", 2, 34.0, 0.0, 16.0, 40.0);
      Expect ("nor does a border, down a column", 3, 0.0, 50.0, 40.0, 34.0);
      Expect ("the item under it", 4, 0.0, 84.0, 40.0, 16.0);

      --  A wrapped column's items stretch to their line (CSS Flexbox
      --  9.4 steps 7, 8 and 11).
      Load
        ("<!DOCTYPE html><style>body{margin:0}div div{height:40px}p{margin:0}</style>"
         & "<div style='display:flex;flex-flow:column wrap;align-content:flex-start;"
         & "width:100px;height:100px'>"
         & "<div style='background:rgb(10,20,1)'><p style='width:10px'></p></div>"
         & "<div style='background:rgb(10,20,2)'><p style='width:20px'></p></div>"
         & "<div style='background:rgb(10,20,3)'><p style='width:30px'></p></div></div>"
         & "<div style='display:flex;flex-flow:column wrap;width:100px;height:100px'>"
         & "<div style='background:rgb(10,20,4)'><p style='width:10px'></p></div>"
         & "<div style='background:rgb(10,20,5)'><p style='width:20px'></p></div>"
         & "<div style='background:rgb(10,20,6)'><p style='width:30px'></p></div></div>");
      Expect ("a wrapped column's first line", 1, 0.0, 0.0, 20.0, 40.0);
      Expect ("is as wide as its widest item", 2, 0.0, 40.0, 20.0, 40.0);
      Expect ("and the next starts there", 3, 20.0, 0.0, 30.0, 40.0);
      Expect ("stretched lines share the room left", 4, 0.0, 100.0, 45.0, 40.0);
      Expect ("as do their items", 5, 0.0, 140.0, 45.0, 40.0);
      Expect ("each with its own", 6, 45.0, 100.0, 55.0, 40.0);
      New_Line;
   end Test_Box_Sizing;

   --  body is a block box of its own; its background paints the canvas.
   procedure Test_Body_Box is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Geom (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry
                 else (0.0, 0.0, 0.0, 0.0));
      end Geom;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      procedure Load (CSS, Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; } p { margin: 0; } "
               & CSS & "</style>" & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;

      --  Panels spanning the whole canvas: the view is 600x900 and the
      --  documents here are short.
      function Canvas_Panels return Natural is
         Count : Natural := 0;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
               G  : constant Adi.Core.Rectangle := It.Geometry;
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then G.X = 0.0 and then G.Y = 0.0
                 and then G.Width = 600.0 and then G.Height = 900.0
               then
                  Count := Count + 1;
               end if;
            end;
         end loop;
         return Count;
      end Canvas_Panels;
   begin
      Put_Line ("Test: body box");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("body { max-width: 300px; margin: 0 auto; padding: 10px; }", "<p>page</p>");
      Expect ("body is centred by max-width and auto margins", Geom ("page").X, 150.0);
      Expect ("body's padding insets its content", Geom ("page").Y, 10.0);

      Load ("html { padding-left: 20px; }", "<p>outer</p>");
      Expect ("html's box folds into body's", Geom ("outer").X, 20.0);

      Load ("body { border: 2px solid black; }", "<p>bordered</p>");
      Expect ("body's border insets its content", Geom ("bordered").X, 2.0);

      Load ("body { margin-top: 10px; } p.m { margin-top: 30px; }", "<p class='m'>collapsed</p>");
      Expect ("body's top margin collapses with its first child's",
              Geom ("collapsed").Y, 30.0);

      Load ("body { display: flex; }", "<div>left</div><div>right</div>");
      Expect ("body lays its children out as flex items", Geom ("right").Y, Geom ("left").Y);
      Assert (Geom ("right").X > Geom ("left").X, "flex items sit side by side");

      Load ("", "<p>plain</p>");
      Assert (Canvas_Panels = 0, "no canvas panel without a body background");
      Load ("body { background-color: #ffeedd; max-width: 300px; margin: 0 auto; }",
            "<p>painted</p>");
      Assert (Canvas_Panels = 1, "body's background paints the whole canvas");
      --  body's own panel is the first item at its centred place.
      declare
         Own : Natural := 0;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget.Get_Item (+W, I).Geometry.X = 150.0 then
               Own := I;
               exit;
            end if;
         end loop;
         Assert (Own > 0, "body's own box is laid out at its centred place");
         Assert (Own > 0
                 and then Adi.CSS_Styles."="
                   (Ref (Adi.Widget.Get_Item (+W, Own).Style_Override).Background_Color,
                    Adi.CSS_Styles.Default_Background),
                 "body's own box does not paint the background again");
      end;

      --  The canvas covers a document taller than the view, body's bottom
      --  margin included.
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 100.0));
      Load ("body { margin: 50px 0; background-color: #ffeedd; }", "<p>tall</p>");
      Expect ("the scroll range counts body's bottom margin",
              Adi.Widget.Get_Scroll_Max_Offset_Y (+W), 50.0 + 16.0 + 50.0 - 100.0);
      Expect ("the canvas is as tall as the document",
              Adi.Widget.Get_Item (+W, 2).Geometry.Height, 116.0);

      --  html and body as tall as the view, overflowing it: the root's
      --  overflow goes to the viewport and the html and body elements
      --  clip nothing, so the document scrolls to its end (CSS Overflow
      --  3, 3.3).
      declare
         Blocks : constant String :=
           "<div style='height: 1500px'>top</div><div style='height: 1500px'>bottom</div>";

         procedure Scrolls (Doctype, CSS, What : String; Quirks : Boolean := False) is
         begin
            Adi.Widget.Html_View.Set_Quirks_Detection (W, Quirks);
            Adi.Widget.Html_View.Set_HTML
              (W, Doctype & "<html><head><style>" & CSS & "</style></head><body>"
                  & Blocks & "</body></html>");
            Adi.Widget.Build_Items (+W);
            Expect (What, Adi.Widget.Get_Scroll_Content_Height (+W), 3000.0);
            declare
               Unclipped : Boolean := False;
            begin
               for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
                  declare
                     It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
                  begin
                     if To_String (It.Text_Content) = "bottom" then
                        Unclipped := It.Geometry.Y = 1500.0 and then not It.Has_Clip;
                     end if;
                  end;
               end loop;
               Assert (Unclipped, What & ": the bottom block is there, unclipped");
            end;
         end Scrolls;

         All_Three : constant String :=
           "body { margin: 0 } html { overflow-x: hidden; overflow-y: scroll } body, html { height: 100% }";
      begin
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
         Scrolls ("<!doctype html>", All_Three, "html scrolling, html and body 100% high");
         Scrolls ("", All_Three, "the same in quirks mode", Quirks => True);
         Scrolls ("<!doctype html>",
                  "html { overflow-x: hidden; overflow-y: scroll } body, html { height: 100% }",
                  "without body's margin rule");
         Scrolls ("<!doctype html>", "body { margin: 0 } body, html { height: 100% }",
                  "without html's overflow");
         Scrolls ("<!doctype html>",
                  "body { margin: 0 } html { overflow-x: hidden; overflow-y: scroll } html { height: 100% }",
                  "with only html 100% high");
         Scrolls ("<!doctype html>",
                  "body { margin: 0 } html { overflow-x: hidden; overflow-y: scroll } body { height: 100% }",
                  "with only body 100% high");
         Scrolls ("<!doctype html>",
                  "body { margin: 0 } html { overflow-x: hidden; overflow-y: scroll }"
                  & " body, html { min-height: 100% }",
                  "with min-height");
         Scrolls ("<!doctype html>",
                  "body { margin: 0; overflow-x: hidden; overflow-y: scroll } body, html { height: 100% }",
                  "with body's overflow");
         Scrolls ("<!doctype html>",
                  "body { margin: 0 } html { overflow: hidden } body, html { height: 100% }",
                  "with html's overflow hidden");
         Adi.Widget.Html_View.Set_Quirks_Detection (W, False);
      end;

      --  Where html's overflow is not visible, it alone goes to the
      --  viewport: body keeps its own, clips its content and holds its
      --  floats and its children's margins (CSS Overflow 3, 3.3; CSS 2.1
      --  9.4.1).
      declare
         Blocks : constant String :=
           "<div>top</div><div style='height: 1500px'></div><div>bottom</div>";

         --  The document Y of the text item Needle, or -1.
         function Text_Y (Needle : String) return Adi.Core.Pixel_Type is
         begin
            for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
               declare
                  It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
               begin
                  if To_String (It.Text_Content) = Needle then
                     return It.Geometry.Y;
                  end if;
               end;
            end loop;
            return -1.0;
         end Text_Y;

         --  The text item Needle is drawn: no clip leaves it out.
         function Shown (Needle : String) return Boolean is
         begin
            for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
               declare
                  It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (W, I);
               begin
                  if To_String (It.Text_Content) = Needle then
                     return not It.Has_Clip
                       or else (It.Geometry.Y < It.Clip.Y + It.Clip.Height
                                and then It.Clip.Y < It.Geometry.Y + It.Geometry.Height);
                  end if;
               end;
            end loop;
            return False;
         end Shown;

         procedure Load (Doctype, CSS, Markup : String; Quirks : Boolean := False) is
         begin
            Adi.Widget.Html_View.Set_Quirks_Detection (W, Quirks);
            Adi.Widget.Html_View.Set_HTML
              (W, Doctype & "<html><head><style>" & CSS & "</style></head><body>"
                  & Markup & "</body></html>");
            Adi.Widget.Build_Items (+W);
         end Load;

         procedure Clipped (Doctype, CSS, What : String; Quirks : Boolean := False) is
         begin
            Load (Doctype, CSS, Blocks, Quirks);
            Expect (What & ": the document is the view's height",
                    Adi.Widget.Get_Scroll_Content_Height (+W), 400.0);
            Assert (Shown ("top") and then not Shown ("bottom"), What & ": body clips its content");
         end Clipped;

         Kept : constant String :=
           "html { overflow: hidden } body { overflow: hidden; margin: 0; position: relative }";
         Taken : constant String := "body { overflow: hidden; margin: 0; position: relative }";
         Margin : constant String :=
           "<div style='position: absolute; top: 0; left: 0'>edge</div><div style='margin-top: 30px'>in</div>";
         Float : constant String :=
           "<div style='float: left; width: 50px; height: 200px'></div>"
           & "<div style='position: absolute; bottom: 0; left: 100px; height: 20px'>foot</div>";
      begin
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
         Clipped ("<!doctype html>", "html { overflow: hidden } body { overflow: hidden; height: 100px; margin: 0 }",
                  "both hidden");
         Clipped ("", "html { overflow: hidden } body { overflow: hidden; height: 100px; margin: 0 }",
                  "both hidden, in quirks mode", Quirks => True);
         Clipped ("<!doctype html>", "html { overflow: clip } body { overflow: hidden; height: 100px; margin: 0 }",
                  "html clip, body hidden");
         Clipped ("<!doctype html>",
                  "html { overflow-x: hidden } body { overflow-y: hidden; height: 100px; margin: 0 }",
                  "html hidden across, body hidden down");
         Clipped ("<!doctype html>",
                  "html { overflow: hidden; height: 100% } body { overflow: hidden; height: 100%; margin: 0 }",
                  "both hidden, 100% high");
         --  html's overflow from its rules as the root's (:root, which
         --  matches the root) or the html element's own.
         Clipped ("<!doctype html>", ":root { overflow: hidden } body { margin: 0; overflow: hidden; height: 100px }",
                  ":root hidden, body hidden");
         Adi.Widget.Html_View.Set_HTML
           (W, "<!doctype html><html><head><style>html { overflow: hidden } body { margin: 0 }"
               & " .b { overflow: hidden; height: 100px }</style></head><body class='b'>"
               & Blocks & "</body></html>");
         Adi.Widget.Build_Items (+W);
         Expect ("html hidden, body hidden by its class: the document is the view's height",
                 Adi.Widget.Get_Scroll_Content_Height (+W), 400.0);
         Assert (Shown ("top") and then not Shown ("bottom"),
                 "html hidden, body hidden by its class: body clips its content");
         Load ("<!doctype html>", ":root { overflow: hidden } body { margin: 0 }", Blocks);
         Assert (Adi.Widget.Get_Scroll_Content_Height (+W) > 1500.0 and then Shown ("bottom"),
                 ":root's alone goes to the viewport, and nothing clips");
         --  A media query giving html its overflow, answered again as the
         --  view is resized.
         Load ("<!doctype html>",
               "@media (min-width: 500px) { :root { overflow: hidden } }"
               & " body { margin: 0; overflow: hidden; height: 100px }", Blocks);
         Assert (not Shown ("bottom"), ":root hidden by a query that holds: body clips");
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 400.0));
         Adi.Widget.Build_Items (+W);
         Assert (Shown ("bottom") and then Adi.Widget.Get_Scroll_Content_Height (+W) > 1500.0,
                 "narrower, the query fails: body's goes to the viewport");
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
         Adi.Widget.Build_Items (+W);
         Assert (not Shown ("bottom"), "wider again, body clips again");
         Load ("<!doctype html>", "body { overflow: hidden; height: 100px; margin: 0 }", Blocks);
         Assert (Adi.Widget.Get_Scroll_Content_Height (+W) > 1500.0,
                 "body's alone goes to the viewport:" & Adi.Widget.Get_Scroll_Content_Height (+W)'Image);
         Assert (Shown ("bottom"), "and body clips nothing");

         Load ("<!doctype html>", Kept, Margin);
         Expect ("body keeping its overflow keeps its child's margin", Text_Y ("edge"), 0.0);
         Expect ("inside it", Text_Y ("in"), 30.0);
         Load ("<!doctype html>", Taken, Margin);
         Expect ("body giving it up lets the margin through", Text_Y ("edge"), 30.0);
         Load ("<!doctype html>", Kept, Float);
         Expect ("body keeping its overflow holds its float", Text_Y ("foot"), 180.0);
         Load ("<!doctype html>", Taken, Float);
         Expect ("body giving it up does not", Text_Y ("foot"), -20.0);
         Adi.Widget.Html_View.Set_Quirks_Detection (W, False);
      end;
      New_Line;
   end Test_Body_Box;

   --  An inline element's horizontal margin, border and padding take room
   --  on the line; a background or border draws a box on each line's
   --  fragment, as tall as its font and vertical padding, leaving the line
   --  height alone.
   procedure Test_Inline_Boxes is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Geom (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry
                 else (0.0, 0.0, 0.0, 0.0));
      end Geom;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      --  The inline box panels (narrower than the view, unlike a block's)
      --  centred on the 16px line starting at Top, left to right.
      View_W : Adi.Core.Pixel_Type := 600.0;
      Clicks : Natural := 0;

      procedure On_Link_Click
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         Href : String)
      is
         pragma Unreferenced (Self, Href);
      begin
         Clicks := Clicks + 1;
      end On_Link_Click;

      procedure Click (X, Y : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.On_Mouse_Down
           (+W, X => X, Y => Y, Button => Adi.Core.Left_Button, Clicks => 1);
         Adi.Widget.On_Mouse_Up (+W, X => X, Y => Y, Button => Adi.Core.Left_Button);
      end Click;

      type Rect_Array is array (1 .. 8) of Adi.Core.Rectangle;
      Boxes : Rect_Array;
      Box_Count : Natural := 0;

      procedure Find_Boxes (Top : Adi.Core.Pixel_Type) is
      begin
         Box_Count := 0;
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
               G  : constant Adi.Core.Rectangle := It.Geometry;
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then G.Width < View_W
                 and then G.Y + G.Height / 2.0 >= Top
                 and then G.Y + G.Height / 2.0 < Top + 16.0
                 and then Box_Count < Boxes'Last
               then
                  Box_Count := Box_Count + 1;
                  Boxes (Box_Count) := G;
               end if;
            end;
         end loop;
      end Find_Boxes;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; } p { margin: 0; }</style>"
               & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;
   begin
      Put_Line ("Test: inline boxes");
      Adi.Widget.Html_View.Connect_Link_Click (W, On_Link_Click'Unrestricted_Access);
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("<p>ab<span style='padding: 0 10px; background-color: red'>cd</span>ef</p>"
            & "<p>gh<span style='padding: 5px 10px; background-color: red'>ij</span></p>");
      Expect ("left padding takes room before the content",
              Geom ("cd").X, Geom ("ab").X + Geom ("ab").Width + 10.0);
      Expect ("right padding takes room after it",
              Geom ("ef").X, Geom ("cd").X + Geom ("cd").Width + 10.0);
      Expect ("vertical padding leaves the line height alone", Geom ("ij").Height, 16.0);
      Find_Boxes (Geom ("cd").Y);
      Assert (Box_Count = 1, "one box on the first line:" & Box_Count'Image);
      if Box_Count = 1 then
         Expect ("the box starts at the left padding", Boxes (1).X, Geom ("cd").X - 10.0);
         Expect ("and ends past the right padding", Boxes (1).Width, Geom ("cd").Width + 20.0);
         declare
            Plain : constant Adi.Core.Rectangle := Boxes (1);
         begin
            Find_Boxes (Geom ("ij").Y);
            Assert (Box_Count = 1, "one box on the second line");
            if Box_Count = 1 then
               Expect ("vertical padding grows the box", Boxes (1).Height, Plain.Height + 10.0);
               Expect ("about the same baseline", Boxes (1).Y + 5.0 - Geom ("ij").Y,
                       Plain.Y - Geom ("cd").Y);
            end if;
         end;
      end if;

      --  Items draw in order, so a box comes before what it holds.
      declare
         Text_Index : constant Natural := Find_Text_Item_Index (W, "ij");
         Box_Index  : Natural := 0;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Panel_Item)
              and then Adi.Widget.Get_Item (+W, I).Geometry.Width < View_W
              and then abs (Adi.Widget.Get_Item (+W, I).Geometry.X
                            - (Geom ("ij").X - 10.0)) < 0.01
            then
               Box_Index := I;
            end if;
         end loop;
         Assert (Box_Index > 0 and then Box_Index < Text_Index,
                 "the box is drawn beneath its text:" & Box_Index'Image & Text_Index'Image);
      end;

      --  A block inside a box splits it: the block's lines are not in it,
      --  the box's edges are on lines of their own before and after.
      Load ("<span style='padding: 0 7px; background-color: red'><p>inblock</p></span>");
      Find_Boxes (Geom ("inblock").Y);
      Assert (Box_Count = 0, "the block's line is not in the box");
      Find_Boxes (Geom ("inblock").Y - 16.0);
      Assert (Box_Count = 1 and then abs (Boxes (1).Width - 7.0) < 0.01,
              "the start edge sits on the line before");
      Find_Boxes (Geom ("inblock").Y + 16.0);
      Assert (Box_Count = 1 and then abs (Boxes (1).Width - 7.0) < 0.01,
              "the end edge sits on the line after");

      --  Nested boxes draw outer first, the inner inside the outer.
      Load ("<p><span style='padding: 0 6px; background-color: red'>out "
            & "<span style='padding: 0 3px; background-color: blue'>in</span></span></p>");
      Find_Boxes (Geom ("in").Y);
      Assert (Box_Count = 2, "two nested boxes");
      if Box_Count = 2 then
         Assert (Boxes (1).X < Boxes (2).X
                 and then Boxes (1).X + Boxes (1).Width > Boxes (2).X + Boxes (2).Width,
                 "the outer box, drawn first, holds the inner");
         Expect ("the inner box is padded", Boxes (2).X, Geom ("in").X - 3.0);
      end if;

      --  Centred text moves its boxes with it.
      Load ("<p style='text-align: center'><span style='padding: 0 5px; "
            & "background-color: red'>mid</span></p>");
      Find_Boxes (Geom ("mid").Y);
      Assert (Box_Count = 1 and then abs (Boxes (1).X - (Geom ("mid").X - 5.0)) < 0.01,
              "a centred box stays around its text");

      --  A link's padding and border are in its hit area, drawn or not.
      Load ("<p><a href='#b' style='padding: 0 12px; border-left: 3px solid red'>btn</a></p>"
            & "<p><a href='#c' style='padding: 4px 12px; background-color: red'>btn2</a></p>"
            & "<p><span style='padding: 0 12px'>plain</span></p>"
            & "<p><a href='#d' style='padding: 0 12px'>padonly</a></p>");
      Clicks := 0;
      Click (Geom ("btn").X - 6.0, Geom ("btn").Y + 8.0);
      Assert (Clicks = 1, "a link's padding is clickable");
      Click (Geom ("btn").X - 13.5, Geom ("btn").Y + 8.0);
      Assert (Clicks = 2, "and so is its border");
      Click (Geom ("btn2").X - 6.0, Geom ("btn2").Y + 8.0);
      Assert (Clicks = 3, "a drawn link box's padding is clickable");
      Click (Geom ("plain").X - 6.0, Geom ("plain").Y + 8.0);
      Assert (Clicks = 3, "padding outside any link is not");
      Click (Geom ("padonly").X - 6.0, Geom ("padonly").Y + 8.0);
      Assert (Clicks = 4, "a link with padding alone is clickable there");
      Find_Boxes (Geom ("padonly").Y);
      Assert (Box_Count = 0, "and draws no box");

      --  An empty element without edges leaves no item behind.
      declare
         Before : Natural;
      begin
         Load ("<p>q</p>");
         Before := Adi.Widget.Item_Count (+W);
         Load ("<p>q<span style='background-color: red'></span></p>");
         Assert (Adi.Widget.Item_Count (+W) = Before,
                 "an empty element with a background adds no item:"
                 & Before'Image & Adi.Widget.Item_Count (+W)'Image);
         Load ("<p><span style='background-color: red'><p>q</p></span></p>");
         Find_Boxes (Geom ("q").Y - 16.0);
         Assert (Box_Count = 0, "nor does one emptied by a block");
      end;

      Load ("<p>xx <span style='background-color: red'> yy</span></p>");
      Find_Boxes (Geom ("yy").Y);
      Assert (Box_Count = 1, "a background alone draws a box");
      if Box_Count = 1 then
         Expect ("the space before the element is outside its box", Boxes (1).X, Geom ("yy").X);
         Expect ("and is not doubled inside it", Boxes (1).Width, Geom ("yy").Width);
      end if;

      Load ("<p>aa<span style='margin: 0 20px'>bb</span>cc</p>");
      Expect ("a margin alone moves the content", Geom ("bb").X,
              Geom ("aa").X + Geom ("aa").Width + 20.0);
      Find_Boxes (Geom ("bb").Y);
      Assert (Box_Count = 0, "a margin alone draws no box");

      View_W := 200.0;
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => View_W, Height => 900.0));
      Load ("<p>start <span style='border: 2px solid red; padding: 0 4px'>"
            & "one two three four five six seven</span></p>");
      declare
         First_Line : constant Adi.Core.Rectangle := Geom ("one");
         Last_Line  : constant Adi.Core.Rectangle := Geom ("seven");
      begin
         Assert (Last_Line.Y > First_Line.Y, "the element wraps");
         Find_Boxes (First_Line.Y);
         Assert (Box_Count = 1, "one fragment on the first line");
         if Box_Count = 1 then
            Expect ("the first fragment has the left edge", Boxes (1).X, First_Line.X - 6.0);
         end if;
         Find_Boxes (Last_Line.Y);
         Assert (Box_Count = 1, "one fragment on the last line");
         if Box_Count = 1 then
            Expect ("a later fragment starts at the line's start", Boxes (1).X, 0.0);
            Expect ("and has the right edge", Boxes (1).X + Boxes (1).Width,
                    Last_Line.X + Last_Line.Width + 6.0);
         end if;
      end;

      --  An element whose first word does not fit goes to the next line
      --  with its start edge.
      Load ("<p>aaaaaaaaaaaaaaaaaaa "
            & "<span style='padding: 0 10px; background-color: red'>wrapped</span></p>");
      Assert (Geom ("wrapped").Y > Geom ("aaaa").Y, "the element's word wraps");
      Expect ("its start padding comes with it", Geom ("wrapped").X, 10.0);
      Find_Boxes (Geom ("aaaa").Y);
      Assert (Box_Count = 0, "no edge is left on the line before");
      Find_Boxes (Geom ("wrapped").Y);
      Assert (Box_Count = 1 and then Boxes (1).X = 0.0
              and then abs (Boxes (1).Width - (Geom ("wrapped").Width + 20.0)) < 0.01,
              "one whole box on the new line");
      New_Line;
   end Test_Inline_Boxes;

   --  inline-block, inline-flex, inline-grid and inline-table: one box
   --  on its line, laid out inside in a flow of its own (CSS 2.1 9.2.2,
   --  10.3.9, 10.6.6, 10.8.1).
   procedure Test_Atomic_Inlines is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Clicks : Natural := 0;

      procedure On_Link_Click
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         Href : String)
      is
         pragma Unreferenced (Self, Href);
      begin
         Clicks := Clicks + 1;
      end On_Link_Click;

      procedure Click (X, Y : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.On_Mouse_Down
           (+W, X => X, Y => Y, Button => Adi.Core.Left_Button, Clicks => 1);
         Adi.Widget.On_Mouse_Up (+W, X => X, Y => Y, Button => Adi.Core.Left_Button);
      end Click;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }"
               & " .a { background: rgb(1, 2, 3); } .b { background: rgb(4, 5, 6); }"
               & " .c { background: rgb(7, 8, 9); }</style>" & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;

      function Item_Of (Needle : String) return Adi.Widget.Item is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return Adi.Widget.Get_Item (+W, (if Idx > 0 then Positive (Idx) else 1));
      end Item_Of;

      function Text (Needle : String) return Adi.Core.Rectangle is
        (Item_Of (Needle).Geometry);

      --  Runs of one font on one baseline start at the same height.
      function Glyph_Top (Needle : String) return Adi.Core.Pixel_Type is
        (Text (Needle).Y);

      --  The panel painted in rgb(R, G, B).
      function Panel (R, G, B : Natural) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         Assert (False, "a panel painted rgb(" & R'Image & G'Image & B'Image & ")");
         return (0.0, 0.0, 0.0, 0.0);
      end Panel;

      --  A space written as a run of its own.
      function Space return Adi.Core.Rectangle is
        (Adi.Widget.Get_Item (+W, Natural'Max (1, Find_Exact_Text_Item_Index (W, " "))).Geometry);

      --  Where the panel painted in rgb(R, G, B) is drawn among the items.
      function Panel_Index (R, G, B : Natural) return Natural is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return I;
               end if;
            end;
         end loop;
         return 0;
      end Panel_Index;

      function A return Adi.Core.Rectangle is (Panel (1, 2, 3));
      function B return Adi.Core.Rectangle is (Panel (4, 5, 6));
      function C return Adi.Core.Rectangle is (Panel (7, 8, 9));

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.51, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      type Display_Name is access constant String;
      Inline_Block : aliased constant String := "inline-block";
      Inline_Flex  : aliased constant String := "inline-flex";
      Inline_Grid  : aliased constant String := "inline-grid";
      Inline_Table : aliased constant String := "inline-table";
      Displays : constant array (1 .. 4) of Display_Name :=
        [Inline_Block'Access, Inline_Flex'Access, Inline_Grid'Access, Inline_Table'Access];

      --  The font's ascent: an empty box 30 tall stands on the baseline.
      Ascent : Adi.Core.Pixel_Type := 0.0;
   begin
      Put_Line ("Test: atomic inlines");
      Adi.Widget.Html_View.Connect_Link_Click (W, On_Link_Click'Unrestricted_Access);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      for D of Displays loop
         Load ("<p>before <span class='a' style='display: " & D.all & "'>aa</span> after</p>");
         Assert (Text ("before").Y = Text ("aa").Y and then Text ("aa").Y = Text ("after").Y,
                 D.all & ": one line");
         Expect (D.all & ": as wide as its content", A.Width, Text ("aa").Width);
         Expect (D.all & ": after the text before it and a space", A.X,
                 Space.X + Space.Width);
         Expect (D.all & ": the space after the text", Space.X,
                 Text ("before").X + Text ("before").Width);
         Expect (D.all & ": a space after it", Text (" after").X, A.X + A.Width);
         Expect (D.all & ": its content inside it", Text ("aa").X, A.X);
         Expect (D.all & ": its content on the line's baseline", Glyph_Top ("aa"),
                 Glyph_Top ("before"));
      end loop;
      Load ("<div>x<table style='display: inline-table' class='a'><tr><td>c1</td><td>c2</td></tr>"
            & "</table>y</div>");
      Assert (Text ("x").Y = Text ("c1").Y and then Text ("c2").Y = Text ("y").Y
              and then Text ("c1").X < Text ("c2").X,
              "a table displayed inline-table keeps its cells, on the line");

      --  Declared sizes; empty, it is still drawn, its bottom on the
      --  baseline.
      Load ("<p>ab<span class='a' style='display: inline-block; width: 40px; height: 30px'></span>"
            & "cd</p><p>below</p>");
      Expect ("its declared width", A.Width, 40.0);
      Expect ("its declared height", A.Height, 30.0);
      Expect ("after the text before it", A.X, Text ("ab").X + Text ("ab").Width);
      Expect ("the text after it follows it", Text ("cd").X, A.X + 40.0);
      Expect ("the line's top is the box's", A.Y, 0.0);
      Assert (Text ("below").Y > 30.0, "the line holds it and the text's descent:"
              & Text ("below").Y'Image);
      Ascent := 30.0 - Glyph_Top ("ab");
      Assert (Ascent > 8.0 and then Ascent < 20.0, "the font's ascent:" & Ascent'Image);

      Load ("<p>ab<span class='a' style='display: inline-block; padding: 4px 6px; "
            & "border: 2px solid red; margin: 10px 8px'>in</span>cd</p>");
      Expect ("margin before it", A.X, Text ("ab").X + Text ("ab").Width + 8.0);
      Expect ("padding and border inside it", Text ("in").X, A.X + 8.0);
      Expect ("border-box width", A.Width, Text ("in").Width + 16.0);
      Expect ("margin after it", Text ("cd").X, A.X + A.Width + 8.0);
      Expect ("its text on the baseline", Glyph_Top ("in"), Glyph_Top ("ab"));
      Expect ("its top margin and edges grow the line", A.Y, 10.0);

      --  Baselines: an inline-block's last line box; none, or overflow
      --  not visible: its bottom margin edge.
      Load ("<p>ab<span class='a' style='display: inline-block'>l1<br>l2</span>cd</p>");
      Expect ("an inline-block's last line on the baseline", Glyph_Top ("l2"), Glyph_Top ("ab"));
      Assert (Glyph_Top ("l1") < Glyph_Top ("ab"), "its first above it");
      Load ("<p>ab<span class='a' style='display: inline-block; overflow: hidden'>in<br>in2</span>"
            & "cd</p>");
      Expect ("overflow hidden: its bottom on the baseline", A.Y + A.Height,
              Glyph_Top ("ab") + Ascent);
      Load ("<p>ab<span class='a' style='display: inline-flex; flex-direction: column'>"
            & "<span>f1</span><span>f2</span></span>cd</p>");
      Expect ("an inline-flex container's first item on the baseline", Glyph_Top ("f1"),
              Glyph_Top ("ab"));
      Assert (Text ("f2").Y > Text ("f1").Y, "its next item below");
      Load ("<p>ab<span class='a' style='display: inline-grid'><span>g1</span><span>g2</span>"
            & "</span>cd</p>");
      Expect ("an inline-grid container's first item on the baseline", Glyph_Top ("g1"),
              Glyph_Top ("ab"));
      Load ("<p>ab<span class='a' style='display: inline-flex; width: 30px; height: 20px'></span>"
            & "cd</p>");
      Expect ("an empty inline-flex: its bottom on the baseline", A.Y + A.Height,
              Glyph_Top ("ab") + Ascent);
      Load ("<p>ab<span class='a' style='display: inline-block'><span class='b' "
            & "style='display: inline-block; padding: 5px'>nn</span> mm</span>cd</p>");
      Expect ("nested: the inner's text on the outer's baseline", Glyph_Top ("nn"),
              Glyph_Top ("mm"));
      Expect ("and on the line's", Glyph_Top ("mm"), Glyph_Top ("ab"));
      Expect ("the outer as wide as what it holds", A.Width,
              B.Width + Text (" mm").Width);

      --  vertical-align.
      Load ("<p>ab<span class='b' style='display: inline-block; height: 60px'></span>"
            & "<span class='a' style='display: inline-block; height: 20px; vertical-align: top'>"
            & "</span><span class='c' style='display: inline-block; height: 10px; "
            & "vertical-align: middle'></span></p>");
      Expect ("top: against the line's top", A.Y, B.Y);
      Assert (C.Y + C.Height / 2.0 < Glyph_Top ("ab") + Ascent
              and then C.Y + C.Height / 2.0 > Glyph_Top ("ab"),
              "middle: its middle above the baseline, by about half an x-height");

      --  Shrink-to-fit, and wrapping inside it.
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 200.0, Height => 900.0));
      Load ("<p><span class='a' style='display: inline-block'>one two three four five six seven"
            & " eight nine</span></p>");
      Expect ("long content: as wide as the line", A.Width, 200.0);
      Assert (Text ("nine").Y > Text ("one").Y, "its content wraps inside it");
      Load ("<p><span class='a' style='display: inline-block; max-width: 60px'>one two three"
            & "</span></p>");
      Expect ("max-width caps it", A.Width, 60.0);
      Assert (Text ("three").Y > Text ("one").Y, "and its content wraps to it");

      --  Breaking around it: it moves to the next line whole.
      Load ("<p>aaaa bbbb cccc dddd<span class='a' style='display: inline-block; width: 80px; "
            & "height: 10px'></span>ee</p>");
      Assert (A.Y > Text ("aaaa").Y, "a line breaks before a box that does not fit");
      Expect ("the box starts the next line", A.X, 0.0);
      Expect ("what is glued after it follows", Text ("ee").X, 80.0);
      Load ("<p style='text-align: right'>aaaa bbbb cccc dddd <span class='a' "
            & "style='display: inline-block; width: 80px; height: 10px'></span></p>");
      Expect ("a line broken before a box ends without the space before it",
              Text (" dddd").X + Text (" dddd").Width, 200.0);
      Expect ("the box alone on its line", A.X, 120.0);
      Load ("<p style='white-space: nowrap'>aaaa bbbb cccc dddd<span class='a' "
            & "style='display: inline-block; width: 80px; height: 10px'></span></p>");
      Expect ("nowrap: no break before it", A.Y + A.Height, Glyph_Top ("aaaa") + Ascent);
      Load ("<p><span class='a' style='display: inline-block; width: 120px'>x</span>"
            & "<span class='b' style='display: inline-block; width: 120px'>y</span></p>");
      Assert (B.Y > A.Y and then B.X = 0.0, "between two boxes a line may break");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      --  Its widths are what it contributes to a container measured.
      Load ("<div style='display: flex'><div class='b'><span class='a' style='display: "
            & "inline-block; width: 50px'>x</span><span style='display: inline-block; "
            & "width: 70px'>y</span></div></div>");
      Expect ("a flex item holds its inline-blocks side by side", B.Width, 120.0);
      Load ("<table><tr><td class='b'><span style='display: inline-block; width: 150px'>x"
            & "</span></td><td>z</td></tr></table>");
      Assert (B.Width >= 150.0, "a cell holds its inline-block:" & B.Width'Image);
      Load ("<div style='float: left' class='b'>f <span style='display: inline-block'>"
            & "one two</span></div>");
      Expect ("a float shrinks around it", B.Width,
              Text ("f").Width + Space.Width + Text ("one").Width + Text (" two").Width);
      Assert (Text ("one").Y = Text ("f").Y, "on one line");

      --  text-align and direction.
      Load ("<p style='text-align: center'><span class='a' style='display: inline-block; "
            & "width: 100px'>c</span></p>");
      Expect ("centred with its line", A.X, 250.0);
      Expect ("its content centred in it, text-align being inherited", Text ("c").X,
              250.0 + (100.0 - Text ("c").Width) / 2.0);
      Load ("<p dir='rtl'><span class='a' style='display: inline-block'>one</span>"
            & "<span class='b' style='display: inline-block'>two</span></p>");
      Expect ("rtl: the first at the right", A.X + A.Width, 600.0);
      Expect ("the second to its left", B.X + B.Width, A.X);
      Expect ("each with its content", Text ("two").X, B.X);
      Load ("<p dir='rtl'>" & WW_Encode.Encode (Wide_Wide_String'("אבג")) & " <span class='a' "
            & "style='display: inline-block'>one</span> "
            & WW_Encode.Encode (Wide_Wide_String'("דהו")) & "</p>");
      Assert (A.X + A.Width < Text (WW_Encode.Encode (Wide_Wide_String'("אבג"))).X
              and then A.X > Text (WW_Encode.Encode (Wide_Wide_String'("דהו"))).X,
              "reordered: between the rtl words around it");
      Expect ("its content with it", Text ("one").X, A.X);

      --  Links: its whole box is in the link's hit area.
      Load ("<p><a href='#x' class='a' style='display: inline-block; padding: 10px'>btn</a>"
            & " <a href='#y'><span class='b' style='display: inline-block; width: 30px; "
            & "height: 30px'></span></a> <span class='c' style='display: inline-block; "
            & "padding: 10px'>no</span></p>");
      Clicks := 0;
      Click (A.X + 3.0, A.Y + 3.0);
      Assert (Clicks = 1, "a link displayed inline-block takes a click on its padding");
      Click (B.X + 15.0, B.Y + 15.0);
      Assert (Clicks = 2, "an empty inline-block in a link takes a click");
      Click (C.X + 3.0, C.Y + 3.0);
      Assert (Clicks = 2, "one outside any link takes none");
      Click (Text ("btn").X + 2.0, Text ("btn").Y + 8.0);
      Assert (Clicks = 3, "a link's text inside it takes a click");

      --  A containing block, and no list item.
      Load ("<p>t <span class='a' style='display: inline-block; position: relative; "
            & "width: 100px; height: 50px'><span class='b' style='position: absolute; left: 10px; "
            & "top: 5px; width: 20px; height: 20px'></span></span></p>");
      Expect ("an absolute child placed in it, across", B.X, A.X + 10.0);
      Expect ("and down", B.Y, A.Y + 5.0);
      Load ("<ul><li style='display: inline-block'>item</li></ul>");
      Assert (Find_Text_Item_Index (W, UTF8_Disc) = 0, "an inline-block li has no marker");

      --  The baseline items: first and last in order-modified document
      --  order, a grid's in its first and last rows.
      Load ("<div>X <span class='a' style='display: inline-flex; align-items: flex-start'>"
            & "<div style='padding-top: 30px'>fa</div><div style='order: -1'>fb</div></span> Y</div>");
      Expect ("inline-flex: the item first in order gives the baseline", Glyph_Top ("fb"),
              Glyph_Top ("X"));
      Load ("<div>X <span class='a' style='display: inline-grid; grid-template-columns: auto auto; "
            & "align-items: start'><div style='padding-top: 30px'>ga</div>"
            & "<div style='order: -1'>gb</div></span> Y</div>");
      Expect ("inline-grid: the first row's item first in order", Glyph_Top ("gb"),
              Glyph_Top ("X"));
      Load ("<p>X <span class='a' style='display: inline-block'><span style='display: grid; "
            & "grid-template-columns: auto auto'><span>r1a</span><span>r1b</span><span>r2a</span>"
            & "</span></span> Y</p>");
      Expect ("a grid's last baseline is its last row's", Glyph_Top ("r2a"), Glyph_Top ("X"));
      Assert (Glyph_Top ("r1a") < Glyph_Top ("X"), "its first row above it");

      --  A character of class GL, WJ or ZWJ beside it keeps the line
      --  together; U+00A0 does not (CSS Text 3 5.1).
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 340.0, Height => 900.0));
      Load ("<p>x&#x2060;<span class='a' style='display: inline-block; width: 330px; height: 10px'>"
            & "</span></p>");
      Assert (A.X > Text ("x").X, "a word joiner before it: no break, it overflows");
      Load ("<p>x&#x202F;<span class='a' style='display: inline-block; width: 330px; height: 10px'>"
            & "</span></p>");
      Assert (A.X > Text ("x").X, "a narrow no-break space before it: no break");
      Load ("<p>x&nbsp;<span class='a' style='display: inline-block; width: 330px; height: 10px'>"
            & "</span></p>");
      Expect ("a no-break space before it: a break, for the web's sake", A.X, 0.0);
      Load ("<p><span class='a' style='display: inline-block; width: 330px; height: 10px'></span>"
            & "&#x2060;yy</p>");
      Assert (Text ("yy").X >= A.X + 330.0 - 0.5, "a word joiner after it: no break");
      Load ("<p><span class='a' style='display: inline-block; width: 330px; height: 10px'></span>"
            & "yy</p>");
      Expect ("a word after it without one breaks", Text ("yy").X, 0.0);

      --  An atomic wider than its line, at the line's start, stays there.
      Load ("<p><span class='a' style='display: inline-block; width: 500px; height: 10px'>"
            & "</span>x</p>");
      Expect ("wider than its line: at the start", A.X, 0.0);
      Assert (A.Y + A.Height <= Text ("x").Y + 0.5, "on the first line, what follows on the next");

      --  nowrap keeps it and the spaces around it on one line.
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 200.0, Height => 900.0));
      Load ("<p style='white-space: nowrap'>aaaa <span class='a' style='display: inline-block; "
            & "width: 120px'>p</span> bbbb <span class='b' style='display: inline-block; "
            & "width: 120px'>q</span> cccc</p>");
      Assert (Text ("aaaa").Y = Text (" bbbb").Y and then Text (" bbbb").Y = Text (" cccc").Y
              and then Glyph_Top ("p") = Glyph_Top ("aaaa"),
              "nowrap: one line, spaces and all");
      Expect ("the space after it is written", Text (" bbbb").X, A.X + 120.0);

      --  Min-content: its own min-content width, in a flex item and a float.
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));
      Load ("<div style='display: flex; width: 30px'><div class='b'><span class='a' "
            & "style='display: inline-block'>wwwwww vv</span> <span style='display: inline-block'>"
            & "uu</span></div></div>");
      Expect ("a flex item's minimum is its widest atomic's minimum", B.Width,
              Text ("wwwwww").Width);
      Expect ("the atomic at its min-content width", A.Width, Text ("wwwwww").Width);
      Load ("<div style='width: 30px'><div class='b' style='float: left'><span class='a' "
            & "style='display: inline-block'>wwwwww vv</span></div></div>");
      Expect ("a float at its atomic's min-content width", B.Width, Text ("wwwwww").Width);

      --  A negative margin taking it back past the line's start: what
      --  follows still has its space.
      Load ("<p>q <span class='a' style='display: inline-block; margin-left: -1000px'>neg2</span>"
            & " zz</p>");
      Assert (Find_Exact_Text_Item_Index (W, " zz") > 0, "the space after it is kept");

      --  A float inside it is laid out in its flow and paints with it.
      Load ("<p>t <span class='a' style='display: inline-block; width: 200px'><span class='b' "
            & "style='float: left; width: 50px; height: 20px'></span>in</span> after <span "
            & "class='c' style='display: inline-block'>later</span></p>");
      Expect ("the float at its start", B.X, A.X);
      Expect ("at its top", B.Y, A.Y);
      Expect ("its text beside the float", Text ("in").X, A.X + 50.0);
      Assert (Panel_Index (4, 5, 6) > Panel_Index (1, 2, 3)
              and then Panel_Index (4, 5, 6) < Panel_Index (7, 8, 9)
              and then Panel_Index (4, 5, 6) < Find_Text_Item_Index (W, "later"),
              "its float paints with it, before what follows it");

      --  What it holds moves with it as the line aligns it.
      Load ("<p style='text-align: center'><span class='a' style='display: inline-block; "
            & "width: 100px; height: 20px'><span class='b' style='position: absolute; width: 10px; "
            & "height: 10px'></span></span></p>"
            & "<p style='text-align: right'><span style='display: inline-block'><a href='#r'>lnk</a>"
            & "</span></p>");
      Expect ("an absolute child's static position moves with it", B.X, A.X);
      Expect ("centred", A.X, 250.0);
      Clicks := 0;
      Click (Text ("lnk").X + Text ("lnk").Width / 2.0, Text ("lnk").Y + 8.0);
      Assert (Clicks = 1 and then Text ("lnk").X > 500.0,
              "a link inside a right-aligned one takes a click where it is drawn");

      --  Reordered as one unit, its content in its own order.
      Load ("<p dir='rtl'>" & WW_Encode.Encode (Wide_Wide_String'("אבג")) & " <span class='a' "
            & "style='display: inline-block'>one two "
            & "three</span> " & WW_Encode.Encode (Wide_Wide_String'("דהו")) & "</p>");
      Assert (Text ("one").X >= A.X and then Text (" two").X > Text ("one").X
              and then Text (" three").X > Text (" two").X
              and then Text (" three").X + Text (" three").Width <= A.X + A.Width + 0.5,
              "its words inside it, left to right");

      --  Lists: an atomic li is no list item, nor counted.
      Load ("<ol><li>a</li><li style='display: inline-block'>b</li><li>c</li>"
            & "<li style='display: inline-flex'>d</li></ol>");
      Assert (Find_Text_Item_Index (W, "2.") > 0 and then Find_Text_Item_Index (W, "3.") = 0,
              "the items after an inline-block li count on from it");

      --  In a link, the whole box takes clicks, to its far corner.
      Load ("<p><a href='#w'><span class='a' style='display: inline-block; width: 100px; "
            & "height: 40px'></span></a></p>");
      Clicks := 0;
      Click (A.X + 98.0, A.Y + 38.0);
      Assert (Clicks = 1, "a click at its bottom right follows the link");
      New_Line;
   end Test_Atomic_Inlines;

   --  position: relative moves an element after the flow placed it;
   --  absolute takes it out of the flow, against its containing block.
   procedure Test_Positioning is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Clicked : Unbounded_String;

      procedure On_Link_Click
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         Href : String)
      is
         pragma Unreferenced (Self);
      begin
         Clicked := To_Unbounded_String (Href);
      end On_Link_Click;

      function Geom (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry
                 else (0.0, 0.0, 0.0, 0.0));
      end Geom;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; } p { margin: 0; }</style>"
               & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;
   begin
      Put_Line ("Test: positioning");
      Adi.Widget.Html_View.Connect_Link_Click (W, On_Link_Click'Unrestricted_Access);
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("<p>before</p><p style='position: relative; left: 20px; top: 5px'>moved</p>"
            & "<p style='position: relative; right: 10px; bottom: 4px'>back</p><p>after</p>"
            & "<p>aa<span style='position: relative; top: -3px'>up</span>bb</p>");
      Expect ("left moves right", Geom ("moved").X, 20.0);
      Expect ("top moves down", Geom ("moved").Y, 16.0 + 5.0);
      Expect ("right moves left", Geom ("back").X, -10.0);
      Expect ("bottom moves up", Geom ("back").Y, 32.0 - 4.0);
      Expect ("the flow is where it was", Geom ("after").Y, 48.0);
      Expect ("an inline element moves alone", Geom ("up").Y, Geom ("aa").Y - 3.0);
      Expect ("and its neighbours stay", Geom ("bb").X, Geom ("up").X + Geom ("up").Width);

      Load ("<p>first</p><div style='position: absolute; left: 100px; top: 50px'>abs</div>"
            & "<p>second</p>");
      Expect ("absolute left", Geom ("abs").X, 100.0);
      Expect ("absolute top", Geom ("abs").Y, 50.0);
      Expect ("out of the flow", Geom ("second").Y, 16.0);
      Assert (Find_Text_Item_Index (W, "abs") > Find_Text_Item_Index (W, "second"),
              "drawn after the flow, over it");

      Load ("<style>.n { position: absolute; margin: -10px -20px -30px -40px; width: 100px }</style>"
            & "<p>flow</p><div class='n' style='left: 100px; top: 100px'>topleft</div>"
            & "<div class='n' style='right: 100px; bottom: 100px'>lowright</div>"
            & "<div class='n'>static</div><div style='display: flex; margin-top: 84px'>"
            & "<div style='margin-top: -10px'>item</div></div>");
      Expect ("a negative left margin counts once", Geom ("topleft").X, 60.0);
      Expect ("a top one", Geom ("topleft").Y, 90.0);
      Expect ("a right one", Geom ("lowright").X, 420.0);
      Expect ("a bottom one", Geom ("lowright").Y, 900.0 - 100.0 + 30.0 - 16.0);
      Expect ("at the static position", Geom ("static").Y, 6.0);
      Expect ("and a flex item's", Geom ("item").Y, 90.0);
      Load ("<div style='position: relative; height: 200px'><div style='position: absolute; "
            & "top: 50%; margin-top: -10px; height: 20px'>centred</div></div>");
      Expect ("centring by half the height", Geom ("centred").Y, 90.0);

      --  An absolute box of automatic height under its limits.
      Load ("<style>.m { position: absolute; left: 0; bottom: 0 }</style>"
            & "<div style='position: relative; height: 200px'>"
            & "<div class='m' style='min-height: 25%'>least</div>"
            & "<div class='m' style='max-height: 10px'>most</div>"
            & "<div class='m' style='min-height: 60px'><div style='height: 50%; display: flex; "
            & "align-items: flex-end'><span>inside</span></div></div></div>");
      Expect ("min-height", Geom ("least").Y, 150.0);
      Expect ("max-height", Geom ("most").Y, 190.0);
      Expect ("which stays indefinite", Geom ("inside").Y, 140.0);

      --  Both insets and a width: the end one gives way.
      Load ("<style>.o { position: absolute; left: 10px; right: 20px; width: 100px }</style>"
            & "<div dir='rtl' style='position: relative; width: 300px'>"
            & "<div class='o' dir='ltr'>left</div></div>"
            & "<div style='position: relative; width: 300px'><div class='o' dir='rtl'>"
            & "<span dir='ltr' style='float: left'>right</span></div></div>");
      Expect ("left in rtl", Geom ("left").X, 180.0);
      Expect ("else right", Geom ("right").X, 10.0);

      Load ("<p>top</p><div style='position: relative; margin-left: 40px; padding: 10px; "
            & "height: 100px'><p>in</p><div style='position: absolute; right: 0; bottom: 0; "
            & "width: 50px'>corner</div></div>");
      Expect ("right: 0 against the positioned block's padding box",
              Geom ("corner").X, 40.0 + 560.0 - 50.0);
      Expect ("bottom: 0 against it", Geom ("corner").Y, Geom ("in").Y - 10.0 + 120.0 - 16.0);

      Load ("<p>xx</p><div style='position: absolute'>static</div>"
            & "<p>aa<span style='position: absolute'>inl</span></p>");
      Expect ("a block's static place is below", Geom ("static").Y, 16.0);
      Expect ("at the line's start", Geom ("static").X, 0.0);
      Expect ("an inline's static place is beside", Geom ("inl").X,
              Geom ("aa").X + Geom ("aa").Width);

      Load ("<div style='position: absolute; left: 10px; right: 20px; top: 0; "
            & "text-align: right'>span</div>");
      Expect ("left and right give the width", Geom ("span").X + Geom ("span").Width, 580.0);

      Load ("<div style='position: absolute; left: 100px; top: 200px; width: 200px; "
            & "height: 100px'><div style='position: absolute; right: 0; top: 10px'>nested</div></div>");
      Expect ("an absolute element contains its own", Geom ("nested").X + Geom ("nested").Width,
              300.0);
      Expect ("nested top", Geom ("nested").Y, 210.0);

      Load ("<div style='position: relative; left: 30px; top: 30px'><p>rel</p>"
            & "<div style='position: absolute; left: 0; top: 20px'>inrel</div></div>");
      Expect ("a relative block moves what it positions", Geom ("inrel").X, 30.0);
      Expect ("both ways", Geom ("inrel").Y, 30.0 + 20.0);

      Load ("<div style='display: flex'><div>f1</div>"
            & "<div style='position: absolute; left: 300px; top: 0'>fa</div><div>f2</div></div>");
      Expect ("an absolute flex child is no item", Geom ("f2").X, Geom ("f1").Width);
      Expect ("and is placed by its insets", Geom ("fa").X, 300.0);

      Load ("<div style='display: grid; position: relative; margin-left: 40px'><div>g1</div>"
            & "<div style='position: absolute; left: 7px; top: 0'>ga</div>"
            & "<div style='position: fixed; left: 5px; top: 300px'>gf</div></div>");
      Expect ("an absolute grid child is against the grid", Geom ("ga").X, 47.0);
      Expect ("a fixed one against the view", Geom ("gf").X, 5.0);

      Load ("<div style='display: flex; position: relative; margin-left: 40px'>"
            & "<div style='display: contents'><div style='position: absolute; left: 10px; top: 0'>"
            & "ca</div></div><div>c1</div></div>");
      Expect ("an absolute child of display: contents in a flex container", Geom ("ca").X, 50.0);
      Expect ("is no item either", Geom ("c1").X, 40.0);

      Load ("<div style='display: flex; position: relative; margin-left: 40px'>"
            & "<div style='position: absolute; left: 1px; top: 30px'>pa</div>"
            & "<div style='display: none'>gone</div><div>ia</div>"
            & "<div style='position: fixed; left: 3px; top: 300px'>pb</div>"
            & "<div style='position: absolute; left: 5px; top: 60px'>pc</div><div>ib</div></div>");
      Expect ("positioned and hidden flex children are no items", Geom ("ib").X,
              40.0 + Geom ("ia").Width);
      Expect ("the first positioned one is against the container", Geom ("pa").X, 41.0);
      Expect ("the fixed one against the view", Geom ("pb").X, 3.0);
      Expect ("the last against the container", Geom ("pc").X, 45.0);
      Expect ("at its own top", Geom ("pc").Y, 60.0);
      Assert (Find_Text_Item_Index (W, "gone") = 0, "a hidden flex child draws nothing");
      Assert (Find_Text_Item_Index (W, "pa") < Find_Text_Item_Index (W, "pb")
              and then Find_Text_Item_Index (W, "pb") < Find_Text_Item_Index (W, "pc"),
              "positioned flex children are laid out in document order");

      Load ("<div style='display: grid; grid-template-columns: 100px 100px; position: relative; "
            & "margin-left: 40px'><div style='position: absolute; left: 1px; top: 30px'>qa</div>"
            & "<div style='display: none'>gone</div><div>ja</div>"
            & "<div style='position: fixed; left: 3px; top: 300px'>qb</div>"
            & "<div style='position: absolute; left: 5px; top: 60px'>qc</div><div>jb</div></div>");
      Expect ("positioned and hidden grid children take no cell", Geom ("jb").X, 140.0);
      Expect ("the first positioned one is against the grid", Geom ("qa").X, 41.0);
      Expect ("the fixed one against the view", Geom ("qb").X, 3.0);
      Expect ("the last against the grid", Geom ("qc").X, 45.0);
      Assert (Find_Text_Item_Index (W, "qa") < Find_Text_Item_Index (W, "qb")
              and then Find_Text_Item_Index (W, "qb") < Find_Text_Item_Index (W, "qc"),
              "positioned grid children are laid out in document order");

      Load ("<div style='display: grid; grid-template-columns: 100px 100px; position: relative; "
            & "margin-left: 40px'><div>g1</div><div style='display: contents'><div>g2</div>"
            & "<div style='position: absolute; left: 6px; top: 50px'>ga</div></div></div>");
      Expect ("display: contents in a grid gives it its children", Geom ("g2").X, 140.0);
      Expect ("and its absolute child is against the grid", Geom ("ga").X, 46.0);

      Load ("<div style='position: relative; margin-left: 50px'><p>host</p>"
            & "<div style='position: fixed; left: 5px; top: 300px'>fixed</div></div>");
      Expect ("fixed is against the view, not a positioned block", Geom ("fixed").X, 5.0);

      Load ("<p style='margin-bottom: 20px'>above</p><div style='position: absolute'>gap</div>"
            & "<p style='margin-bottom: 20px'>above2</p><div style='display: flex'>"
            & "<span style='position: absolute'>flexgap</span><span>f</span></div>");
      Expect ("a static place follows the collapsed margin", Geom ("gap").Y, 16.0 + 20.0);
      Expect ("in a flex container too", Geom ("flexgap").Y, Geom ("f").Y);

      Load ("<div style='display: flex; height: 100px'><div style='position: relative'>"
            & "<p>item</p><div style='position: absolute; bottom: 0; left: 0'>low</div></div></div>");
      Expect ("a stretched flex item contains at its stretched height", Geom ("low").Y, 100.0 - 16.0);

      --  The height a container gives an item is definite for what it
      --  holds (CSS Flexbox 9.8, CSS Grid 6.2).
      declare
         procedure Check (Kind : String) is
            procedure Fill (Align, Text : String; Bottom : Adi.Core.Pixel_Type) is
            begin
               Load ("<div style='display: " & Kind & "'><div style='height: 80px'>tall</div>"
                     & "<div style='" & Align & "'><div style='height: 100%; display: flex; "
                     & "align-items: flex-end'><span>" & Text & "</span></div></div></div>");
               Expect (Kind & ", " & Text, Geom (Text).Y + Geom (Text).Height, Bottom);
            end Fill;
         begin
            Fill ("", "filled", 80.0);
            Fill ("align-self: flex-start", "unstretched", 16.0);
            Load ("<div style='display: " & Kind & "'><div style='height: 80px'>tall</div>"
                  & "<div style='display: flex; align-items: center'>nested</div></div>");
            Expect (Kind & ", a nested container", Geom ("nested").Y, 32.0);
         end Check;
      begin
         Check ("flex");
         Check ("grid; grid-template-columns: 100px 100px");
      end;
      Load ("<div style='display: flex; flex-direction: column; height: 200px'>"
            & "<div style='flex-grow: 1'><div style='height: 50%; display: flex; "
            & "align-items: flex-end'><span>column</span></div></div></div>");
      Expect ("a column's flexed item", Geom ("column").Y + Geom ("column").Height, 100.0);
      Load ("<div style='display: flex; flex-direction: column; min-height: 200px'>"
            & "<div style='flex-grow: 1; display: flex; align-items: center'><span>least</span>"
            & "<div style='height: 100%'><div style='height: 100%; display: flex; "
            & "align-items: flex-end'><span>auto</span></div></div></div></div>");
      Expect ("a nested container in a column of a least height", Geom ("least").Y, 92.0);
      Expect ("which is no base for percentages", Geom ("auto").Y, 92.0);

      --  The root's percentage height is of the view (CSS 2.1 10.1).
      Load ("<style>html, body { height: 100% }</style><div style='height: 50%; display: flex; "
            & "align-items: flex-end'><span>rootpct</span></div>");
      Expect ("html and body at 100% keep a child's percentage height definite",
              Geom ("rootpct").Y + Geom ("rootpct").Height, 450.0);
      Load ("<style>body { height: 100% }</style><div style='height: 50%; display: flex; "
            & "align-items: flex-end'><span>rootauto</span></div>");
      Expect ("an automatic html leaves it auto", Geom ("rootauto").Y, 0.0);
      Load ("<style>html { height: 100% }</style><div style='height: 50%; display: flex; "
            & "align-items: flex-end'><span>bodyauto</span></div>");
      Expect ("and so does an automatic body", Geom ("bodyauto").Y, 0.0);
      Load ("<style>html { height: 500px } body { height: 50% }</style><div style='height: 50%; "
            & "display: flex; align-items: flex-end'><span>rootlen</span></div>");
      Expect ("body's percentage is of html's height", Geom ("rootlen").Y + Geom ("rootlen").Height,
              125.0);
      Load ("<style>html { height: 100% } body { display: flex; flex-direction: column; "
            & "min-height: 100% }</style><div style='flex-grow: 1'>grow</div><div>tail</div>");
      Expect ("a body's min-height still fills the view", Geom ("tail").Y + Geom ("tail").Height,
              900.0);

      --  An absolute box whose height its insets or its own height
      --  determine has a definite height: what it holds aligns within
      --  it, and percentages resolve against it (CSS 2.1 10.6.4, CSS
      --  Position 3 4.1).
      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "inset: 0; display: flex; align-items: center; justify-content: center'>"
            & "<span>mid</span></div></div>");
      Expect ("inset: 0 centres a flex item down", Geom ("mid").Y, 150.0 - Geom ("mid").Height / 2.0);
      Expect ("and across", Geom ("mid").X, 300.0 - Geom ("mid").Width / 2.0);

      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "top: 10px; bottom: 10px; left: 0; right: 0; margin: 5px; padding: 10px; "
            & "border: 2px solid; display: flex; align-items: flex-end'><span>low</span></div></div>");
      Expect ("its content box is what top and bottom leave", Geom ("low").Y + Geom ("low").Height,
              300.0 - 10.0 - 5.0 - 2.0 - 10.0);

      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "top: 0; height: 50%; width: 100px; display: flex; align-items: center'>"
            & "<span>half</span></div></div>");
      Expect ("a percentage height is of the containing block", Geom ("half").Y,
              75.0 - Geom ("half").Height / 2.0);

      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "top: 0; min-height: 50%; display: flex; align-items: flex-end'>"
            & "<span>least</span></div></div>");
      Expect ("its percentage min-height is of the containing block too",
              Geom ("least").Y + Geom ("least").Height, 150.0);

      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "inset: 0'><div style='height: 50%; display: flex; align-items: flex-end'>"
            & "<span>pct</span></div></div></div>");
      Expect ("a child's percentage height resolves against it",
              Geom ("pct").Y + Geom ("pct").Height, 150.0);

      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "inset: 0; display: grid; grid-template-rows: 50% 50%'><span>c1</span>"
            & "<span>c2</span></div></div>");
      Expect ("a grid's percentage rows are of it", Geom ("c2").Y, 150.0);
      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "inset: 0; display: grid; grid-template-rows: 1fr 1fr'><span>f1</span>"
            & "<span>f2</span></div></div>");
      Expect ("and its flexible rows share it", Geom ("f2").Y, 150.0);

      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "left: 100px; right: 100px; top: 0'><div style='width: 50%; text-align: right'>"
            & "<span>wide</span></div></div></div>");
      Expect ("left and right give a definite width", Geom ("wide").X + Geom ("wide").Width, 300.0);

      Load ("<div style='position: relative; height: 300px'><div style='position: absolute; "
            & "inset: 20px 30px; display: flex; align-items: center; justify-content: flex-end'>"
            & "<span>pair</span></div></div>");
      Expect ("inset with two values: top and bottom", Geom ("pair").Y,
              150.0 - Geom ("pair").Height / 2.0);
      Expect ("and right and left", Geom ("pair").X + Geom ("pair").Width, 570.0);

      Load ("<span style='background-color: red'><div style='position: relative; left: 5px; "
            & "background-color: blue'>shifted</div></span>");
      declare
         Moved : Natural := 0;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Panel_Item)
              and then Adi.Widget.Get_Item (+W, I).Geometry.Width = 600.0
              and then Adi.Widget.Get_Item (+W, I).Geometry.X = 5.0
            then
               Moved := Moved + 1;
            end if;
         end loop;
         Assert (Moved = 1, "a relative block's panel moves with its text:" & Moved'Image);
         Expect ("its text", Geom ("shifted").X, 5.0);
      end;

      Load ("<p><a href='#box' style='position: relative; top: 30px; padding: 0 12px; "
            & "background-color: gray'>boxed</a></p>");
      Clicked := Null_Unbounded_String;
      Adi.Widget.On_Mouse_Down
        (+W, X => Geom ("boxed").X - 6.0, Y => Geom ("boxed").Y + 8.0,
         Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up
        (+W, X => Geom ("boxed").X - 6.0, Y => Geom ("boxed").Y + 8.0,
         Button => Adi.Core.Left_Button);
      Assert (To_String (Clicked) = "#box", "a moved link's padding moves with it");

      Load ("<p>flow</p><div style='position: absolute; top: 700px'>far</div>");
      --  The text is 19.2 tall on its line of 16, its lower 1.2 past it.
      Expect ("an absolute does not size the document", Adi.Widget.Get_Preferred_Size (+W).Height,
              17.2);

      Load ("<p><a href='#under'>underneath</a></p>"
            & "<a href='#over' style='position: absolute; left: 0; top: 0'>OVERLAY</a>");
      Adi.Widget.On_Mouse_Down
        (+W, X => 5.0, Y => 8.0, Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up (+W, X => 5.0, Y => 8.0, Button => Adi.Core.Left_Button);
      Assert (To_String (Clicked) = "#over", "the link on top takes the click: " & To_String (Clicked));
      New_Line;
   end Test_Positioning;

   --  Where absolute boxes with auto insets in a flex or grid container,
   --  in a grid area, or with auto margins between insets, land.
   procedure Test_Absolute_Alignment is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      Box : constant String := "<div id=a>x</div>";

      --  Columns at 5 to 35 and 45 to 85, rows at 5 to 25 and 35 to 85,
      --  in a padding box of 110px.
      Tracks : constant String :=
        "display: grid; grid-template: 20px 50px / 30px 40px; gap: 10px; padding: 5px";

      --  Three columns of 20px, 60px apart, or two 80px apart where one
      --  holds nothing and collapses.
      Fit : constant String :=
        "display: grid; gap: 10px; grid-template-columns: repeat(auto-fit, 20px); "
        & "justify-content: space-between";
      Gapped : constant String := "<b></b><b style='grid-column: 3'></b>" & Box & "</div>";

      --  Where Box, an absolute 20px square styled Child, is in Markup.
      --  #c is a positioned 100px square.
      procedure Expect_In (Markup, Child : String; X, Y : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<!DOCTYPE html><style>body { margin: 0; font-size: 10px; line-height: 1 } "
            & "#c { position: relative; width: 100px; height: 100px } .f { display: flex } "
            & "#a { position: absolute; width: 20px; height: 20px; background: rgb(1, 2, 3); "
            & Child & " }</style>" & Markup);
         Adi.Widget.Build_Items (+W);
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if It.Has_Style_Override
                 and then Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (1, 2, 3))
               then
                  Assert (abs (It.Geometry.X - X) < 0.01 and then abs (It.Geometry.Y - Y) < 0.01,
                          Markup & " | " & Child & ":" & It.Geometry.X'Image & It.Geometry.Y'Image);
                  return;
               end if;
            end;
         end loop;
         Assert (False, "a box for " & Markup & " | " & Child);
      end Expect_In;

      --  Box in #c styled Parent.
      procedure Expect (Parent, Child : String; X, Y : Adi.Core.Pixel_Type) is
      begin
         Expect_In ("<div id=c style='" & Parent & "'>" & Box & "</div>", Child, X, Y);
      end Expect;
   begin
      Put_Line ("Test: absolute alignment");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      --  The static position in a flex container (CSS Flexbox 4.1).
      Expect ("display: flex; justify-content: center; align-items: center", "", 40.0, 40.0);
      Expect ("display: flex; justify-content: flex-end", "align-self: flex-end", 80.0, 80.0);
      Expect ("display: flex", "", 0.0, 0.0);
      Expect ("display: flex; padding: 5px; justify-content: space-around", "margin: 4px 0 0 10px",
              50.0, 9.0);
      Expect ("display: flex; flex-direction: column; justify-content: center; align-items: flex-end",
              "", 80.0, 40.0);
      Expect ("display: flex; flex-direction: row-reverse; flex-wrap: wrap-reverse", "", 80.0, 80.0);
      Expect ("display: flex; direction: rtl; align-items: center", "", 80.0, 40.0);
      Expect ("display: flex; justify-content: center; align-items: center", "width: 140px",
              -20.0, 40.0);
      Expect ("display: flex; justify-content: center; align-items: center", "height: auto",
              40.0, 45.0);
      Expect ("display: flex; justify-content: center; align-items: center", "top: 3px", 40.0, 3.0);
      Expect ("display: flex; height: auto; min-height: 60px; align-items: center", "", 0.0, 20.0);
      Expect ("display: flex; flex-wrap: wrap-reverse; align-items: baseline", "", 0.0, 0.0);

      --  The container's height is its used one: stretched by the row,
      --  cell or column around it, its content's, or capped.
      Expect_In ("<div id=c class=f><div class=f style='flex: 1; align-items: center'>"
                 & Box & "</div></div>", "", 0.0, 40.0);
      Expect_In ("<div id=c class=f><div class=f style='flex: 1; align-items: flex-end; "
                 & "position: relative; padding: 5px'>" & Box & "</div></div>", "", 5.0, 75.0);
      Expect_In ("<div id=c class=f><div class=f style='flex: 1; align-items: center; "
                 & "position: relative'>" & Box & "</div></div>", "width: 100%; height: 100%",
                 0.0, 0.0);
      Expect_In ("<div id=c class=f style='flex-direction: column'>"
                 & "<div class=f style='flex: 1; align-items: center'>" & Box & "</div></div>",
                 "", 0.0, 40.0);
      Expect_In ("<div id=c style='display: grid; grid-template-columns: 1fr 1fr; height: auto'>"
                 & "<div style='height: 60px'></div><div class=f style='align-items: center'>"
                 & Box & "</div></div>", "", 50.0, 20.0);
      Expect_In ("<div id=c class=f style='height: auto'><div style='width: 10px; height: 60px'></div>"
                 & "<div class=f style='flex: 1; align-items: center'>"
                 & "<div style='width: 10px; height: 30px'></div>" & Box & "</div></div>",
                 "", 10.0, 20.0);
      Expect_In ("<div id=c class=f style='height: auto; align-items: center'>"
                 & "<div style='width: 10px; height: 80px'></div>" & Box & "</div>", "", 0.0, 30.0);
      Expect_In ("<div id=c class=f style='height: auto; max-height: 50px; align-items: flex-end'>"
                 & "<div style='width: 10px; height: 80px'></div>" & Box & "</div>", "", 0.0, 30.0);

      --  And in a grid container, or its area there (CSS Grid 9.2).
      Expect ("display: grid", "", 0.0, 0.0);
      Expect ("display: grid; justify-items: center; align-items: end", "", 40.0, 80.0);
      Expect ("display: grid; padding: 5px",
              "justify-self: end; align-self: center; margin: 4px 6px 0 0", 84.0, 47.0);
      Expect ("display: grid; direction: rtl", "", 80.0, 0.0);
      Expect ("display: grid; direction: rtl", "justify-self: end", 0.0, 0.0);
      Expect ("display: grid; direction: rtl", "direction: ltr; justify-self: self-start", 0.0, 0.0);
      Expect ("display: grid; place-items: center", "top: 3px", 40.0, 3.0);
      Expect ("display: grid", "margin: auto", 0.0, 0.0);
      Expect (Tracks, "grid-area: 2 / 2 / 3 / 3", 45.0, 35.0);
      Expect_In ("<div id=c><div style='display: grid; height: 60px; align-items: end'>" & Box
                 & "</div></div>", "", 0.0, 40.0);

      --  Its area in a grid is its containing block (CSS Grid 9.1).
      Expect (Tracks, "grid-area: 2 / 2 / 3 / 3; right: 0; bottom: 0", 65.0, 65.0);
      Expect (Tracks & "; position: static; transform: translate(10px, 20px)",
              "grid-area: 2 / 2 / 3 / 3; right: 0; bottom: 0", 75.0, 85.0);
      Expect (Tracks, "grid-area: 2 / 2 / 3 / 3; left: 50%; top: 50%", 65.0, 60.0);
      Expect (Tracks, "grid-area: 2 / 2 / 3 / 3; inset: 0; margin: auto", 55.0, 50.0);
      Expect (Tracks, "grid-area: 2 / 2 / 3 / 3; inset: 0 0 auto auto; width: 50%", 65.0, 35.0);
      Expect (Tracks, "grid-column: 2; left: 0; top: 0", 45.0, 0.0);
      Expect (Tracks, "grid-column: 2; right: 0; bottom: 0", 90.0, 90.0);
      Expect (Tracks, "grid-column: auto / 2; right: 0; top: 0", 15.0, 0.0);
      Expect (Tracks, "grid-column: 2 / 9; right: 0; top: 0", 90.0, 0.0);
      Expect (Tracks, "grid-column: span 2; right: 0; top: 0", 90.0, 0.0);
      Expect (Tracks & "; direction: rtl", "grid-column: 2 / 3; left: 0; top: 0", 25.0, 0.0);
      Expect (Tracks & "; direction: rtl", "grid-column: 2; right: 0; top: 0", 45.0, 0.0);
      Expect_In ("<div id=c style='" & Tracks & "; grid-auto-columns: 10px'>"
                 & "<div style='grid-column: 3'></div>" & Box & "</div>",
                 "grid-column: 3 / 4; left: 0; top: 0", 95.0, 0.0);
      Expect_In ("<div id=c style='" & Tracks & "'><div><div>" & Box & "</div></div></div>",
                 "grid-column: 2 / 3; left: 0; top: 0", 45.0, 0.0);
      Expect_In ("<div id=c style='display: grid; padding: 5px; gap: 10px; justify-content: end; "
                 & "grid-template-columns: repeat(auto-fit, 20px)'><div></div>" & Box & "</div>",
                 "grid-column: 1 / -1; right: 0; top: 0", 85.0, 0.0);
      Expect_In ("<div id=c style='" & Fit & "'>" & Gapped,
                 "grid-column: 1 / 3; right: 0; top: 0", 0.0, 0.0);
      Expect_In ("<div id=c style='" & Fit & "; direction: rtl'>" & Gapped,
                 "grid-column: 2 / 3; left: 0; top: 0", 20.0, 0.0);
      Expect_In ("<div id=c style='" & Fit & "; direction: rtl'>" & Gapped,
                 "grid-column: 2 / 3; right: 0; top: 0", 0.0, 0.0);
      Expect_In ("<div id=c style='" & Fit & "; padding: 5px'><b style='grid-column: 2'></b>"
                 & "<b style='grid-column: 3'></b>" & Box & "</div>",
                 "grid-column: auto / 2; right: 0; top: 0", -15.0, 0.0);
      Expect_In ("<div id=c style='display: grid; padding: 5px; border: 3px solid'><b></b>" & Box
                 & "</div>", "grid-area: 1 / 1 / 2 / 2; left: 0; top: 0", 8.0, 8.0);
      Expect_In ("<div id=c style='display: grid; height: auto; min-height: 80px; align-content: end'>"
                 & "<b style='height: 30px'></b>" & Box & "</div>",
                 "grid-row: 1 / 2; left: 0; top: 0", 0.0, 50.0);
      Expect_In ("<div id=c style='display: grid; grid-template-columns: 30px 40px; "
                 & "grid-auto-columns: 10px'><b style='grid-column: -5'></b>" & Box & "</div>",
                 "grid-column: 1; left: 0; top: 0", 20.0, 0.0);
      --  An area that ends before it starts, and a grid without tracks.
      Expect ("display: grid; justify-content: end; grid-template-columns: 150px",
              "grid-column: auto / 1; right: 0; top: 0", -20.0, 0.0);
      Expect ("display: grid; place-content: space-evenly",
              "grid-area: 1 / 1 / 2 / 2; left: 0; top: 0", 100.0, 100.0);
      --  No size is still what percentages are of.
      Expect_In ("<div id=c style='height: 0'><p style='height: 30px; margin: 0'></p>" & Box
                 & "</div>", "top: 50%", 0.0, 0.0);

      --  Percentage margins and padding of a grid item are of its cell.
      Expect_In ("<div id=c style='display: grid; grid-template-columns: 40px 60px'><div></div>"
                 & Box & "</div>", "position: static; margin: 10% 0 0 10%", 46.0, 6.0);
      Expect_In ("<div id=c style='display: grid; grid-template-columns: 40px 60px'><div></div>"
                 & "<div style='padding: 10%'>" & Box & "</div></div>", "", 46.0, 6.0);
      --  They do not widen the column, but do count in the item's own size.
      Expect_In ("<div id=c style='display: grid; grid-template-columns: auto auto; justify-content: "
                 & "start'><div style='padding: 0 10%'><p style='margin: 0; width: 50px'></p></div>"
                 & Box & "</div>", "position: static", 50.0, 0.0);
      Expect_In ("<div id=c style='display: grid'><div style='justify-self: end; padding: 0 10%'>"
                 & Box & "</div></div>", "position: static", 70.0, 0.0);
      Expect_In ("<div id=c style='display: grid; align-content: end'><div style='height: 20px; "
                 & "padding: 10% 0'>" & Box & "</div></div>", "position: static", 0.0, 70.0);
      Expect_In ("<div id=c style='display: grid; grid-template-columns: 50px'><table style='width: "
                 & "10px; place-self: start end; border-spacing: 0; padding: 0 10%'><tr>"
                 & "<td style='padding: 0'>" & Box & "</table></div>", "position: static", 25.0, 0.0);

      --  Auto margins between insets (CSS 2.1 10.3.7, 10.6.4).
      Expect ("", "inset: 0; margin: auto", 40.0, 40.0);
      Expect ("", "inset: 0; margin: auto 5px 5px auto", 75.0, 75.0);
      Expect ("", "left: 10px; right: 30px; margin: 0 auto", 30.0, 0.0);
      Expect ("", "inset: 0; margin: auto; width: 140px; height: 140px", 0.0, -20.0);
      Expect ("direction: rtl", "inset: 0; margin: auto; width: 140px", -40.0, 40.0);
      Expect ("", "inset: 0; margin: auto; width: auto; max-width: 60px; height: auto", 20.0, 0.0);
      Expect ("", "top: 0; bottom: 0; margin: auto", 0.0, 40.0);
      --  Where insets pass each other the end one gives way (CSS
      --  Position 3 4.1).
      Expect ("", "left: 70px; right: 50px; margin: auto", 70.0, 0.0);
      Expect ("direction: rtl", "left: 70px; right: 50px; margin: auto", 30.0, 0.0);
      Expect ("direction: rtl", "inset: 90px; margin: 0 -10px; width: auto; height: auto", 0.0, 90.0);
      Expect ("height: 20px", "top: 30px; bottom: 0; margin: auto; height: auto",
              0.0, 30.0);
      Expect ("height: 20px", "top: 30px; bottom: 0; margin: auto", 0.0, 20.0);
      Expect ("height: 20px", "top: 30px; bottom: 0; margin: auto 0 0", 0.0, 10.0);
      --  The containing block's direction, not the parent's or its own.
      Expect_In ("<div id=c><div style='direction: rtl'>" & Box & "</div></div>",
                 "inset: 0; margin: auto; width: 140px", 0.0, 40.0);
      Expect_In ("<div id=c style='direction: rtl'><div style='direction: ltr'>" & Box
                 & "</div></div>", "inset: 0; margin: auto; width: 140px", -40.0, 40.0);
      Expect ("", "direction: rtl; inset: 0; margin: auto; width: 140px", 0.0, 40.0);
      Expect ("direction: rtl", "position: fixed; left: 0; right: 0; margin: auto; width: 700px",
              0.0, 0.0);
      Expect_In ("<style>html { direction: rtl }</style><div id=c style='direction: ltr'>" & Box
                 & "</div>", "position: fixed; left: 0; right: 0; margin: auto; width: 700px",
                 -100.0, 0.0);
      Expect ("display: flex; justify-content: flex-end", "top: 0; bottom: 0; margin: auto",
              80.0, 40.0);
      New_Line;
   end Test_Absolute_Alignment;

   --  Painting order (CSS 2.1 9.9, Appendix E): stacking contexts and
   --  stack levels, and links found in the order they paint.
   procedure Test_Stacking is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Clicked : Unbounded_String;

      procedure On_Link_Click
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         Href : String)
      is
         pragma Unreferenced (Self);
      begin
         Clicked := To_Unbounded_String (Href);
      end On_Link_Click;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; margin: 0 } p { margin: 0; }</style>"
               & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;

      function At_Text (Needle : String) return Natural is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " is drawn");
         return Idx;
      end At_Text;

      --  The panel whose background is rgb(R, G, B), 0 for none.
      function At_Panel (R, G, B : Natural) return Natural is
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Is_RGB (Ref (It.Style_Override).Background_Color, R, G, B)
               then
                  return I;
               end if;
            end;
         end loop;
         Assert (False, "a panel of rgb(" & R'Image & G'Image & B'Image & ") is drawn");
         return 0;
      end At_Panel;

      --  How many panels of rgb(R, G, B) are drawn, and whether every
      --  one of them is drawn before item Before.
      function Panels (R, G, B : Natural; Before : Natural := Natural'Last) return Natural is
         Count : Natural := 0;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Is_RGB (Ref (It.Style_Override).Background_Color, R, G, B)
               then
                  if I > Before then
                     return 0;
                  end if;
                  Count := Count + 1;
               end if;
            end;
         end loop;
         return Count;
      end Panels;

      procedure Below (Lower, Upper : String) is
      begin
         Assert (At_Text (Lower) < At_Text (Upper), Lower & " paints below " & Upper);
      end Below;

      procedure Click (X, Y : Adi.Core.Pixel_Type; Want : String) is
      begin
         Clicked := Null_Unbounded_String;
         Adi.Widget.On_Mouse_Down (+W, X => X, Y => Y, Button => Adi.Core.Left_Button, Clicks => 1);
         Adi.Widget.On_Mouse_Up (+W, X => X, Y => Y, Button => Adi.Core.Left_Button);
         Assert (To_String (Clicked) = Want, "the click goes to " & Want & ", not " & To_String (Clicked));
      end Click;
   begin
      Put_Line ("Test: stacking");
      Adi.Widget.Html_View.Connect_Link_Click (W, On_Link_Click'Unrestricted_Access);
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      --  Negative levels paint beneath the in-flow content of their
      --  context, blocks' backgrounds included; positive ones above
      --  everything of level auto or 0.
      Load ("<div style='background-color: rgb(9, 9, 9)'>blocktext</div>"
            & "<div style='position: absolute; left: 0; top: 0; width: 100px; height: 40px; "
            & "z-index: -1; background-color: rgb(1, 2, 3)'>negative</div>");
      Assert (At_Panel (1, 2, 3) < At_Panel (9, 9, 9),
              "a negative level paints beneath an in-flow block's background");
      Below ("negative", "blocktext");
      Load ("<div style='position: absolute; z-index: 2'>high</div>"
            & "<div style='position: relative'>auto</div><p>flow</p>");
      Below ("auto", "high");
      Below ("flow", "auto");

      --  Positioned boxes of level auto paint after the in-flow content
      --  and floats, in tree order.
      Load ("<div style='position: relative'>rel</div><div style='float: left'>flt</div>"
            & "<p>inflow</p><div style='position: absolute; top: 0'>abs</div>");
      Below ("flt", "rel");
      Below ("inflow", "rel");
      Below ("rel", "abs");

      --  Level 0 makes a context, auto does not: a negative child of
      --  the first stays inside it, of the second goes beneath.
      Load ("<p>outside</p><div style='position: relative; z-index: 0; "
            & "background-color: rgb(10, 20, 30)'><div style='position: absolute; z-index: -1; "
            & "background-color: rgb(40, 50, 60)'>innerneg</div>in0</div>");
      Below ("outside", "innerneg");
      Below ("innerneg", "in0");
      Assert (At_Panel (10, 20, 30) < At_Panel (40, 50, 60),
              "a context's own background paints beneath its negative levels");
      Load ("<p>outside</p><div style='position: relative'>"
            & "<div style='position: absolute; z-index: -1'>innerneg</div>inauto</div>");
      Below ("innerneg", "outside");
      Below ("innerneg", "inauto");

      --  Contexts nest: what one holds cannot interleave with what is
      --  outside it.
      Load ("<div style='position: relative; z-index: 1'>"
            & "<span style='position: relative; z-index: 100'>a100</span></div>"
            & "<div style='position: relative; z-index: 2'>b2</div>");
      Below ("a100", "b2");
      Load ("<div style='position: relative; z-index: 3'>"
            & "<span style='position: relative; z-index: -100'>a3</span></div>"
            & "<div style='position: relative; z-index: 2'>b2</div>");
      Below ("b2", "a3");
      Load ("<div style='position: relative'>"
            & "<span style='position: relative; z-index: 100'>c100</span></div>"
            & "<div style='position: relative; z-index: 2'>d2</div>");
      Below ("d2", "c100");

      --  Equal levels keep tree order, lowest first otherwise.
      Load ("<div style='position: absolute; z-index: 5'>five</div>"
            & "<div style='position: absolute; z-index: 1'>one</div>"
            & "<div style='position: absolute; z-index: 1'>uno</div>"
            & "<div style='position: absolute; z-index: -2'>minustwo</div>"
            & "<div style='position: absolute; z-index: -7'>minusseven</div>");
      Below ("minusseven", "minustwo");
      Below ("minustwo", "one");
      Below ("one", "uno");
      Below ("uno", "five");

      --  z-index applies to flex and grid items unpositioned, and to no
      --  other static box.
      Load ("<div style='display: flex'><div style='z-index: 1'>item1</div><div>item2</div></div>");
      Below ("item2", "item1");
      Load ("<div style='display: grid'><div style='z-index: -1'>cellneg</div>"
            & "<div style='background-color: rgb(7, 7, 7)'>cell2</div></div>");
      Below ("cellneg", "cell2");
      Load ("<div style='z-index: 5'>static</div><div style='position: relative'>later</div>"
            & "<div>flowing</div>");
      Below ("static", "later");
      Below ("static", "flowing");

      --  An opacity below 1 makes a context painted as level 0; so does
      --  position: fixed.
      Load ("<div style='opacity: 0.5'><div style='position: absolute; z-index: -1'>oneg</div>"
            & "otext</div><p>later</p>");
      Below ("later", "otext");
      Below ("later", "oneg");
      Below ("oneg", "otext");
      Load ("<p>flowtext</p><div style='position: fixed; top: 0'>"
            & "<span style='position: relative; z-index: -1'>fixneg</span>fixtext</div>");
      Below ("flowtext", "fixneg");
      Below ("fixneg", "fixtext");

      --  Tree order: an absolute flex child among its relative siblings,
      --  an ::after after its element's content and before what follows.
      Load ("<div style='display: flex'><div style='position: relative'>r1</div>"
            & "<div style='position: absolute; top: 0'>a2</div>"
            & "<div style='position: relative'>r3</div></div>");
      Below ("r1", "a2");
      Below ("a2", "r3");
      Load ("<style>.g::after { content: 'AFTER'; position: absolute; left: 0; top: 0 }</style>"
            & "<div class='g' style='position: relative'><span style='position: relative'>kid</span></div>"
            & "<div style='position: relative'>next</div>");
      Below ("kid", "AFTER");
      Below ("AFTER", "next");

      --  An inline context's own background, every fragment of it,
      --  paints beneath its negative levels.
      Load ("<p><span style='position: relative; z-index: 0; background-color: rgb(1, 2, 3)'>"
            & "first<br>x<b style='position: relative; z-index: -1; background-color: rgb(4, 5, 6)'>"
            & "neg</b> last</span></p>");
      Assert (Panels (1, 2, 3, Before => At_Panel (4, 5, 6)) = 2,
              "both fragments of an inline context's background paint beneath its negative level");
      Below ("neg", "first");
      Below ("neg", "last");

      --  A flex or grid container's items paint in order-modified
      --  document order, at equal levels too.
      Load ("<div style='display: flex'><div style='position: relative; order: 2'>AAA</div>"
            & "<div style='position: relative; order: 1'>BBB</div></div>");
      Below ("BBB", "AAA");
      Load ("<div style='display: flex'><div style='z-index: 1; order: 2'>CCC</div>"
            & "<div style='z-index: 1; order: 1'>DDD</div><div style='z-index: 1'>EEE</div></div>");
      Below ("EEE", "DDD");
      Below ("DDD", "CCC");
      Load ("<div style='display: grid'><div style='order: 1'><span style='position: relative'>"
            & "inner</span></div><div style='position: relative'>outer</div></div>");
      Below ("outer", "inner");

      --  An outer box's fragments kept on a reordered line while an
      --  inner positioned box closes paint with the outer box, beneath
      --  the inner one.
      Load ("<p dir='rtl'>XYZ <span style='background-color: rgb(7, 8, 9)'>abc "
            & "<b style='position: relative; padding: 0 6px; background-color: rgb(1, 1, 1)'></b>"
            & " &#1488;&#1489;&#1490;</span> def</p>");
      Assert (Panels (7, 8, 9) >= 2, "the outer box keeps fragments at two levels:"
              & Panels (7, 8, 9)'Image);
      Assert (Panels (7, 8, 9, Before => At_Panel (1, 1, 1)) = Panels (7, 8, 9),
              "every fragment of the outer box paints beneath the inner positioned box");

      --  A clip reaches a layer however it is ordered.
      Load ("<div style='position: relative; overflow: hidden; height: 20px'>"
            & "<div style='position: relative; z-index: 4; height: 200px'>clipped</div></div>"
            & "<p>below</p>");
      Below ("below", "clipped");
      Assert (Adi.Widget.Get_Item (+W, At_Text ("clipped")).Has_Clip,
              "a raised layer keeps its clip");

      --  The link painted on top takes the click: by level, not tree
      --  order; an in-flow link over a negative one.
      Load ("<a href='#top' style='position: absolute; left: 0; top: 0; z-index: 2'>TOPTOPTOP</a>"
            & "<a href='#under' style='position: absolute; left: 0; top: 0; z-index: 1'>UNDERUNDER</a>");
      Click (5.0, 8.0, "#top");
      Load ("<p><a href='#flow'>flowlink</a></p>"
            & "<a href='#neg' style='position: absolute; left: 0; top: 0; z-index: -1'>NEGNEGNEG</a>");
      Click (5.0, 8.0, "#flow");
      Load ("<div style='position: relative; z-index: 1'><a href='#ctx' style='position: relative; "
            & "z-index: 50'>CTXCTXCTX</a></div>"
            & "<div style='position: absolute; left: 0; top: 0; z-index: 2'><a href='#cover'>COVERCOVER</a></div>");
      Click (5.0, 8.0, "#cover");
      Load ("<a href='#rel' style='position: relative'>RELRELREL</a>"
            & "<a href='#flowafter' style='display: block; margin-top: -16px'>FLOWFLOWFLOW</a>");
      Click (5.0, 8.0, "#rel");
      New_Line;
   end Test_Stacking;

   --  overflow: hidden clips a block's content to its padding box, per
   --  item, and keeps hidden links from taking clicks.
   --  A translated box and what it holds are drawn, clicked, hovered and
   --  selected where they went; the flow stays.
   procedure Test_Transforms is
      package HV renames Adi.Widget.Html_View;
      W       : constant HV.Html_View_Handle := HV.Create_Handle;
      Clicked : Unbounded_String;

      procedure On_Link (Self : HV.Html_View_Handle; Href : String) is
         pragma Unreferenced (Self);
      begin
         Clicked := To_Unbounded_String (Href);
      end On_Link;

      procedure Show (Body_HTML : String; Rules : String := "") is
      begin
         HV.Set_HTML
           (W, "<style>body { margin: 0; font-size: 10px; line-height: 20px } p { margin: 0 }"
               & Rules & "</style>" & Body_HTML);
         Adi.Widget.Set_Geometry (+W, (0.0, 0.0, 400.0, 300.0));
         Adi.Widget.Build_Items (+W);
      end Show;

      function Box (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " is drawn");
         return (if Idx = 0 then (others => 0.0) else Line_Item (W, Idx).Geometry);
      end Box;

      procedure At_Y (Needle : String; Want : Adi.Core.Pixel_Type) is
      begin
         Assert (Nearly_Equal (Box (Needle).Y, Want),
                 Needle & " is at" & Want'Image & ", not" & Box (Needle).Y'Image);
      end At_Y;

      procedure At_X (Needle : String; Want : Adi.Core.Pixel_Type) is
      begin
         Assert (Nearly_Equal (Box (Needle).X, Want),
                 Needle & " is from" & Want'Image & ", not" & Box (Needle).X'Image);
      end At_X;

      function Click (X, Y : Adi.Core.Pixel_Type) return String is
      begin
         Clicked := Null_Unbounded_String;
         Adi.Widget.On_Mouse_Down (+W, X, Y, Adi.Core.Left_Button, 1);
         Adi.Widget.On_Mouse_Up (+W, X, Y, Adi.Core.Left_Button);
         return To_String (Clicked);
      end Click;

      function Link_Size return Float is
        (Ref (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "link")).Style_Override)
           .Font_Size.Amount);

      Moved : constant String := "<p>first</p><p class='m'><a href='go'>link words</a></p><p>last</p>";
   begin
      Put_Line ("Test: transforms");
      HV.Connect_Link_Click (W, On_Link'Unrestricted_Access);

      --  Percentages are of its own border box; the flow stays.
      Show (Moved, ".m { transform: translate(50%, 100px); translate: 10px 100% }");
      At_X ("link", 210.0);
      At_Y ("link", 140.0);
      At_Y ("last", 40.0);
      Assert (Click (215.0, 150.0) = "go", "a click where the link went follows it");
      Assert (Click (5.0, 30.0) = "", "one where it was does not");

      Show (Moved, ".m { transform: translateY(100px) } a:hover { font-size: 8px }");
      Adi.Widget.Set_Hovered (+W);
      Adi.Widget.On_Mouse_Move (+W, 5.0, 30.0);
      Adi.Widget.Build_Items (+W);
      Assert (Link_Size = 10.0, "the pointer where the link was hovers nothing");
      Adi.Widget.On_Mouse_Move (+W, 5.0, 130.0);
      Adi.Widget.Build_Items (+W);
      Assert (Link_Size = 8.0, "where it went, the link");
      Adi.Widget.Set_Hovered (+W, False);

      --  A drag over the moved text selects it, highlighted there.
      Show (Moved, ".m { transform: translateY(100px) }");
      Adi.Widget.Set_Pressed (+W, True);
      Adi.Widget.On_Mouse_Down (+W, 1.0, 130.0, Adi.Core.Left_Button, 1);
      Adi.Widget.On_Mouse_Move (+W, 390.0, 130.0);
      Adi.Widget.On_Mouse_Up (+W, 390.0, 130.0, Adi.Core.Left_Button);
      Adi.Widget.Set_Pressed (+W, False);
      Adi.Widget.Build_Items (+W);
      Assert (HV.Selected_Text (W) = "link words", "a drag selects moved text: " & HV.Selected_Text (W));
      declare
         Marked : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Part, Adi.Widget.Selected_Part) then
                  Marked := Marked + 1;
                  Assert (Nearly_Equal (It.Geometry.Y, 120.0) and then Nearly_Equal (It.Geometry.Height, 20.0),
                          "and is highlighted where it is, not at" & It.Geometry.Y'Image);
               end if;
            end;
         end loop;
         Assert (Marked = 1, "by one highlight, not" & Marked'Image);
      end;

      --  What scrolls ends where the boxes went; what measures the
      --  document does not see them move, nor through a clip.
      Show (Moved, ".m { transform: translateY(500px) }");
      Assert (Nearly_Equal (Adi.Widget.Get_Scroll_Content_Height (+W), 540.0),
              "a box moved down scrolls:" & Adi.Widget.Get_Scroll_Content_Height (+W)'Image);
      Assert (Nearly_Equal (Adi.Widget.Measure_Content (+W).Height, 60.0),
              "and leaves the document's height:" & Adi.Widget.Measure_Content (+W).Height'Image);
      Show ("<div style='height: 400px'></div><p class='m'>up</p>", ".m { transform: translateY(-900px) }");
      Assert (Nearly_Equal (Adi.Widget.Get_Scroll_Content_Height (+W), 420.0)
              and then Nearly_Equal (Adi.Widget.Measure_Content (+W).Height, 420.0),
              "one moved off the top changes neither");
      Show ("<div style='height: 100px; overflow: hidden'><div class='m' style='height: 500px'>in</div></div>",
            ".m { transform: translateY(-50px) }");
      Assert (Nearly_Equal (Adi.Widget.Measure_Content (+W).Height, 100.0),
              "a clipped box moved under its clip measures as the clip:"
              & Adi.Widget.Measure_Content (+W).Height'Image);

      --  It contains absolute and fixed boxes, by its padding box, an
      --  absolute's own fixed ones too.
      Show ("<p>top</p><div class='m'><p style='position: fixed; top: 5px'>fixed</p>"
            & "<div style='position: absolute; top: 30px'>abs"
            & "<p style='position: fixed; top: 60px'>deep</p></div></div>",
            ".m { transform: translateY(0); border-top: 10px solid red; height: 90px }");
      At_Y ("fixed", 35.0);
      At_Y ("abs", 60.0);
      At_Y ("deep", 90.0);

      --  Nested moves add up; a stacking context paints over what follows.
      Show ("<div class='m'>outer<p class='m'>inner</p></div><p>after</p>", ".m { translate: 0 10px }");
      At_Y ("outer", 10.0);
      At_Y ("inner", 40.0);
      Assert (Find_Text_Item_Index (W, "after") < Find_Text_Item_Index (W, "outer"),
              "a translated box paints above the flow");
      Show ("<div class='m'><p class='m'><a href='go'>link words</a></p></div>", ".m { translate: 0 40px }");
      Assert (Click (5.0, 90.0) = "go", "a link in both goes where its text does");

      --  An em is of the box's own font; what it clips goes with it.
      Show ("<p class='m'>words</p>",
            ".m { font-size: 12px; translate: 2em 100px; height: 50px; overflow: hidden }");
      At_X ("words", 24.0);
      Assert (Adi.Core."=" (Line_Item (W, Find_Text_Item_Index (W, "words")).Clip, (24.0, 100.0, 400.0, 50.0)),
              "a moved box clips where it went");

      --  Not applied to a non-replaced inline box; to an inline-block
      --  it is, its line and the inline around it staying.
      Show ("<p>a <span class='m'>inline</span> <b style='background-color: rgb(1, 2, 3)'>x"
            & "<span class='m' style='display: inline-block'>atomic</span></b></p>",
            ".m { transform: translateY(50px) }");
      At_Y ("inline", 0.0);
      At_Y ("atomic", 50.0);
      At_Y ("x", 0.0);

      --  A marker is its item's, not the moved block's in it.
      Show ("<ol><li><div class='m'>entry</div></li></ol>",
            "ol { margin: 0 } .m { transform: translateY(50px) }");
      At_Y ("entry", 50.0);
      At_Y ("1.", 0.0);
      New_Line;
   end Test_Transforms;

   procedure Test_Overflow_Clip is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Clicks : Natural := 0;

      procedure On_Link_Click
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         Href : String)
      is
         pragma Unreferenced (Self, Href);
      begin
         Clicks := Clicks + 1;
      end On_Link_Click;

      function Get (Needle : String) return Adi.Widget.Item is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return Adi.Widget.Get_Item (+W, (if Idx > 0 then Positive (Idx) else 1));
      end Get;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; } p { margin: 0; }</style>"
               & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;
   begin
      Put_Line ("Test: overflow clip");
      Adi.Widget.Html_View.Connect_Link_Click (W, On_Link_Click'Unrestricted_Access);
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("<p>above</p><div style='height: 16px; overflow: hidden; padding: 5px; "
            & "border: 2px solid black'><p>one</p><p><a href='#x'>two</a></p><p>three</p></div>"
            & "<p>below</p>");
      declare
         Three : constant Adi.Widget.Item := Get ("three");
      begin
         Assert (Three.Has_Clip, "an item inside the block is clipped");
         Expect ("to the padding box's left", Three.Clip.X, 2.0);
         Expect ("top", Three.Clip.Y, 16.0 + 2.0);
         Expect ("width", Three.Clip.Width, 600.0 - 4.0);
         Expect ("height", Three.Clip.Height, 16.0 + 10.0);
      end;
      Assert (not Get ("below").Has_Clip, "what follows the block is not clipped");
      Assert (not Get ("above").Has_Clip, "nor what precedes it");

      --  "two" runs from 37 to 56.2, across the padding box's bottom edge
      --  at 44: a click above the edge takes, one below it does not.
      Expect ("the link line straddles the edge", Get ("two").Geometry.Y, 37.0);
      Clicks := 0;
      Adi.Widget.On_Mouse_Down
        (+W, X => Get ("two").Geometry.X + 4.0, Y => 50.0,
         Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up
        (+W, X => Get ("two").Geometry.X + 4.0, Y => 50.0, Button => Adi.Core.Left_Button);
      Assert (Clicks = 0, "a link where it is clipped away takes no click");
      Adi.Widget.On_Mouse_Down
        (+W, X => Get ("two").Geometry.X + 4.0, Y => 42.0,
         Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up
        (+W, X => Get ("two").Geometry.X + 4.0, Y => 42.0, Button => Adi.Core.Left_Button);
      Assert (Clicks = 1, "where it shows, it does");

      --  A scroll container on one axis is one on both: visible on the
      --  other computes to auto (CSS Overflow 3, 3.1). clip keeps to its
      --  axis.
      Load ("<div style='width: 100px; overflow-x: hidden'><p style='white-space: nowrap'>"
            & "wide line of text that runs on</p></div>");
      declare
         Wide : constant Adi.Widget.Item := Get ("wide");
      begin
         Assert (Wide.Has_Clip, "overflow-x clips");
         Expect ("across", Wide.Clip.Width, 100.0);
         Expect ("and down, overflow-y computing to auto", Wide.Clip.Height, 16.0);
      end;
      Load ("<div style='width: 100px; overflow-x: clip'><p style='white-space: nowrap'>"
            & "wide line of text that runs on</p></div>");
      declare
         Wide : constant Adi.Widget.Item := Get ("wide");
      begin
         Assert (Wide.Has_Clip, "overflow-x: clip clips");
         Expect ("across", Wide.Clip.Width, 100.0);
         Assert (Wide.Clip.Height > 1.0E6, "but not down");
      end;

      Load ("<div style='height: 10px; padding-top: 30px; overflow: hidden'>"
            & "<div style='height: 20px; overflow: hidden'><p>nested</p></div></div>");
      Expect ("nested clips meet", Get ("nested").Clip.Y, 30.0);
      Expect ("at the outer's bottom", Get ("nested").Clip.Height, 10.0);

      Load ("<div style='position: relative; top: 50px; height: 20px; overflow: hidden'>"
            & "<p style='position: relative; left: 7px'>moved</p></div>");
      Expect ("a moved block's clip moves with it", Get ("moved").Clip.Y, 50.0);
      Expect ("a moved child keeps its parent's clip", Get ("moved").Clip.X, 0.0);
      Expect ("while it moves", Get ("moved").Geometry.X, 7.0);

      --  An absolute element is clipped by the clips around its
      --  containing block, not by others between it and the flow.
      Load ("<div style='position: relative; height: 20px; overflow: hidden'>"
            & "<span style='position: absolute; top: 50px'>held</span></div>"
            & "<div style='height: 20px; overflow: hidden'>"
            & "<span style='position: absolute; top: 200px'>free</span></div>");
      Assert (Get ("held").Has_Clip, "its containing block clips it");
      Expect ("to the block's box", Get ("held").Clip.Height, 20.0);
      Assert (not Get ("free").Has_Clip, "a clip around it but not its containing block does not");

      Load ("<div style='position: relative; height: 20px; overflow-y: hidden'>"
            & "<p>tall</p><p>cut</p></div>");
      Expect ("overflow-y clips across too", Get ("cut").Clip.Width, 600.0);
      Expect ("and down", Get ("cut").Clip.Height, 20.0);
      Load ("<div style='position: relative; height: 20px; overflow: visible clip'>"
            & "<p>tall</p><p>cut</p></div>");
      Assert (Get ("cut").Clip.Width > 1.0E6, "overflow-y: clip does not clip across");
      Expect ("only down", Get ("cut").Clip.Height, 20.0);
      Load ("<div style='position: relative; height: 20px; overflow: hidden auto'>"
            & "<p>tall</p><p>cut</p></div>");
      Expect ("two values clip both axes", Get ("cut").Clip.Width, 600.0);

      --  The root's overflow, or body's, goes to the viewport and the
      --  element it came from clips nothing (CSS Overflow 3, 3.3).
      declare
         procedure Check (Sheet : String) is
         begin
            Load ("<style>" & Sheet & "</style>"
                  & "<div style='height: 200px'><p>lower</p></div>"
                  & "<div style='position: relative'><p style='position: absolute; top: 100px'>deep</p></div>");
            Assert (not Get ("lower").Has_Clip and then not Get ("deep").Has_Clip,
                    "nothing below the body box is clipped under " & Sheet);
         end Check;
      begin
         Check ("body { overflow: hidden; height: 50px }");
         Check ("html { overflow: hidden auto } body { height: 50px }");
      end;
      --  Where html's is not visible, body keeps its own and clips.
      Load ("<style>html, body { overflow-x: hidden; height: 50px }</style>"
            & "<div style='height: 200px'><p>lower</p></div>"
            & "<div style='position: relative'><p style='position: absolute; top: 100px'>deep</p></div>");
      Assert (Get ("deep").Has_Clip and then Get ("deep").Clip.Height < 60.0,
              "body clips under html, body { overflow-x: hidden; height: 50px }");
      New_Line;
   end Test_Overflow_Clip;

   --  CSS 2.1 10.8 and 10.8.1. No font opens here, so a 16px text is
   --  15.36 above its baseline and 3.84 below, 19.2 in all.
   procedure Test_Line_Boxes is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Text (Needle : String) return Adi.Core.Rectangle is
        (Adi.Widget.Get_Item (+W, Positive'Max (1, Find_Text_Item_Index (W, Needle))).Geometry);

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.02, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      --  Markup in a block of line height LH, then a text of line height
      --  20, whose own top is its line's: the block's height.
      procedure Check (What, LH, Markup : String; Height, Text_Y : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px } i { display: inline-block; width: 10px }</style>"
               & "<div style='line-height: " & LH & "'>" & Markup & "</div>"
               & "<div style='line-height: 20px'>next</div>");
         Adi.Widget.Build_Items (+W);
         Expect (What & ", its height", Text ("next").Y, Height);
         if Find_Text_Item_Index (W, "tx") > 0 then
            Expect (What & ", its text", Text ("tx").Y, Text_Y);
            Expect (What & ", as tall as the font", Text ("tx").Height, 19.2);
         end if;
      end Check;
   begin
      Put_Line ("Test: line boxes");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Check ("half the surplus above", "40px", "tx", 40.0, 10.0);
      Check ("half the lack too", "10px", "a<br>tx", 20.0, 5.0);
      Check ("no line height", "0", "tx", 0.0, -10.0);
      Check ("an empty line", "30px", "a<br><br>tx", 90.0, 65.0);
      Check ("a newline in pre", "30px", "<pre style='margin: 0'>a" & ASCII.LF & ASCII.LF & "tx</pre>",
             90.0, 65.0);
      Check ("the tallest inline box", "20px", "tx <b style='line-height: 40px'>b</b>", 40.0, 10.0);
      Check ("an empty one", "20px", "tx<b style='line-height: 40px'></b>", 40.0, 10.0);
      Check ("one around a box", "20px", "tx<b style='line-height: 40px'><i></i></b>", 40.0, 10.0);
      Check ("not one the line broke before", "20px",
             "<div style='width: 40px'>tx <b style='line-height: 40px'>bbbbb</b></div>", 60.0, 0.0);
      Check ("the strut below a tall box", "40px", "tx<i style='height: 50px'></i>", 64.64, 34.64);
      Check ("no strut below it", "0", "<i style='height: 50px'></i>", 50.0, 0.0);
      Check ("a text at the line's top", "60px",
             "a<b style='vertical-align: top; line-height: 20px'>tx</b>", 60.0, 0.0);
      Check ("at its bottom", "60px",
             "a<b style='vertical-align: bottom; line-height: 20px'>tx</b>", 60.0, 40.0);
      Check ("a taller box at the bottom grows it up", "20px",
             "tx<i style='vertical-align: bottom; height: 50px'></i>", 50.0, 30.0);
      Check ("one at the top, down", "20px",
             "tx<i style='vertical-align: top; height: 50px'></i>", 50.0, 0.0);
      Check ("at the parent's font's top", "60px",
             "a<b style='vertical-align: text-top; line-height: 30px'>tx</b>", 60.0, 25.0);
      Check ("the taller of them decides", "20px",
             "tx<i style='vertical-align: top; height: 30px'></i>"
             & "<i style='vertical-align: bottom; height: 50px'></i>", 50.0, 30.0);
      Check ("the space before a picture is the text's", "32px",
             "tx <svg width='9' height='9' style='font-size: 40px; vertical-align: text-bottom'></svg>",
             32.0, 6.0);
      Check ("a rule has no line", "40px", "tx<hr style='margin: 0; height: 4px'>", 44.0, 10.0);
      Check ("the line after one is new", "20px",
             "<b style='line-height: 60px'></b><hr style='margin: 0; height: 4px'>tx", 24.0, 4.0);
      Check ("and after a block picture", "20px",
             "<b style='line-height: 60px'></b><svg width='9' height='9' style='display: block'></svg>tx",
             29.0, 9.0);

      --  What is drawn and pressed is where the text is.
      Check ("a link", "40px", "<a href='#x' style='background-color: rgb(1, 2, 3)'>tx</a>", 40.0, 10.0);
      Assert (Adi.Core."=" (Adi.Widget.Html_View.Testing.Document_Link_Geometry (W, 1), Text ("tx")),
              "its link is its text's box");
      Check ("a block link", "40px", "<a href='#x' style='display: block'>tx</a>", 40.0, 10.0);
      Assert (Adi.Core."=" (Adi.Widget.Html_View.Testing.Document_Link_Geometry (W, 1),
                            (0.0, 0.0, 600.0, 40.0)),
              "its link is its box");
      Check ("a link stretched as a flex item", "40px",
             "<div style='display: flex; height: 60px'><a href='#x'>tx</a></div>", 60.0, 10.0);
      Expect ("its link is as tall", Adi.Widget.Html_View.Testing.Document_Link_Geometry (W, 1).Height, 60.0);
      Check ("a drawn link", "40px", "<a href='#x' style='background-color: rgb(1, 2, 3)'>tx</a>", 40.0, 10.0);
      Assert ((for some I in 2 .. Adi.Widget.Item_Count (+W) =>
                 Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Panel_Item)
                 and then abs (Adi.Widget.Get_Item (+W, I).Geometry.Y - 10.0) < 0.02
                 and then abs (Adi.Widget.Get_Item (+W, I).Geometry.Height - 19.2) < 0.02),
              "and so is its background");
   end Test_Line_Boxes;

   --  vertical-align moves a run off the baseline, or to the line's top
   --  or bottom, and sub and sup default to it. Runs of one font size
   --  compare by their text offsets alone.
   procedure Test_Vertical_Align is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Get (Needle : String) return Adi.Widget.Item is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return Adi.Widget.Get_Item (+W, (if Idx > 0 then Positive (Idx) else 1));
      end Get;

      function Top_Of (Needle : String) return Adi.Core.Pixel_Type is
        (Get (Needle).Geometry.Y);

      function Box_Top (Needle : String) return Adi.Core.Pixel_Type is
        (Line_Item (W, Positive'Max (1, Find_Text_Item_Index (W, Needle))).Geometry.Y);

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; } p { margin: 0; } "
               & "sub, sup { font-size: 16px; }</style>" & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;
   begin
      Put_Line ("Test: vertical-align");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("<p>xa<sup>up</sup></p><p>xb<sub>down</sub></p>"
            & "<p>xc<span style='vertical-align: super'>css</span></p>"
            & "<p>xd<sup><a href='#n'>inner</a></sup></p>"
            & "<p style='vertical-align: super'>block</p><p>plain</p>");
      Expect ("sup raises by half its font", Top_Of ("up"), Top_Of ("xa") - 8.0);
      Expect ("sub lowers by three tenths", Top_Of ("down"), Top_Of ("xb") + 4.8);
      Expect ("vertical-align: super from a stylesheet", Top_Of ("css"), Top_Of ("xc") - 8.0);
      Expect ("what is inside a sup rises with it", Top_Of ("inner"), Top_Of ("xd") - 8.0);
      Expect ("a block's own vertical-align does not move its text",
              Top_Of ("plain") - Top_Of ("block"), 16.0);
      Expect ("a raised run grows its line", Box_Top ("up"), 0.0);

      Load ("<p>big<span style='font-size: 40px'>BIG</span>"
            & "<span style='vertical-align: top'>tt</span>"
            & "<span style='vertical-align: bottom'>bb</span>"
            & "<span style='vertical-align: text-top; font-size: 8px'>xt</span></p>");
      Expect ("top sits at the line's top", Box_Top ("tt"), 0.0);
      Assert (Top_Of ("bb") > Top_Of ("big"), "bottom sits below the baseline's runs");
      Expect ("text-top lifts a small run to its parent's font top", Box_Top ("xt"),
              Top_Of ("big"));

      --  A top-aligned element's box sits against the line's top with
      --  its text, not on the baseline.
      Load ("<p>xx<span style='font-size: 40px'>BIG</span>"
            & "<span style='vertical-align: top; background-color: red'>tb</span></p>");
      declare
         Found : Boolean := False;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Geometry.Width < 600.0
                 and then abs (It.Geometry.X - Get ("tb").Geometry.X) < 0.01
               then
                  Found := True;
                  Expect ("the box's top is the line's", It.Geometry.Y, Get ("tb").Geometry.Y);
               end if;
            end;
         end loop;
         Assert (Found, "the top-aligned element draws its box");
      end;
      New_Line;
   end Test_Vertical_Align;

   --  Tables: cells on a grid, columns shared by content, rows as tall
   --  as their cells, implied end tags.
   procedure Test_Tables is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Geom (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry
                 else (0.0, 0.0, 0.0, 0.0));
      end Geom;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; } p { margin: 0; } "
               & "td, th { padding: 0; }</style>" & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;
   begin
      Put_Line ("Test: tables");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("<table><tr><td>aa</td><td>bbbb</td></tr><tr><td>cccccc</td><td>d</td></tr></table>"
            & "<p>after</p>");
      Expect ("cells sit side by side", Geom ("bbbb").Y, Geom ("aa").Y);
      Expect ("rows stack", Geom ("cccccc").Y, Geom ("aa").Y + 16.0);
      Expect ("a column is as wide as its widest cell", Geom ("bbbb").X, Geom ("cccccc").Width);
      Expect ("columns line up across rows", Geom ("d").X, Geom ("bbbb").X);
      Expect ("the table ends after its rows", Geom ("after").Y, 32.0);

      Load ("<table><tr><td>x<td>y<tr><td>z<td>w</table>");
      Expect ("an open cell closes at the next", Geom ("y").Y, Geom ("x").Y);
      Expect ("an open row closes at the next", Geom ("z").Y, Geom ("x").Y + 16.0);
      Expect ("and its cells line up", Geom ("w").X, Geom ("y").X);

      Load ("<table><tr><td colspan='2'>wide span here</td><td>ee</td></tr>"
            & "<tr><td>ff</td><td>gg</td><td>hh</td></tr></table>");
      Assert (Geom ("ee").X >= Geom ("wide").X + Geom ("wide").Width + Geom ("span").Width,
              "a cell after a colspan sits past it");
      Expect ("the spanned columns hold the span", Geom ("hh").X, Geom ("ee").X);

      Load ("<table><tr><td rowspan='2'>tall</td><td>r1</td></tr><tr><td>r2</td></tr></table>");
      Expect ("a cell beside a rowspan takes the next column", Geom ("r2").X, Geom ("r1").X);
      Expect ("a rowspan cell centres across its rows", Geom ("tall").Y, Geom ("r1").Y + 8.0);

      Load ("<table style='width: 100%'><tr><td style='width: 25%'>q</td><td>r</td></tr></table>");
      Expect ("a percentage cell width of the table", Geom ("r").X, 150.0);

      Load ("<table><tr><td style='vertical-align: top'>t</td><td style='vertical-align: bottom'>"
            & "b</td><td>m</td><td>1<br>2<br>3</td></tr></table>");
      Expect ("top", Geom ("t").Y, 0.0);
      Expect ("bottom", Geom ("b").Y, 32.0);
      Expect ("middle by default", Geom ("m").Y, 16.0);

      Load ("<table cellspacing='5'><tr><td>s1</td><td>s2</td></tr></table>");
      Expect ("cellspacing before the first cell", Geom ("s1").X, 5.0);
      Expect ("and between cells", Geom ("s2").X, 5.0 + Geom ("s1").Width + 5.0);

      --  border-spacing (CSS 2.1 17.6.1), over cellspacing's hint.
      Load ("<table cellspacing='5' style='border-spacing: 10px 4px; width: 230px'>"
            & "<tr><td style='width: 50%'>p1</td><td>p2</td></tr>"
            & "<tr><td colspan='2'>p3</td></tr>"
            & "<tr><td rowspan='2'>p4</td><td>p5</td></tr><tr><td>p6</td></tr></table><p>pz</p>");
      Expect ("spacing at the start edge", Geom ("p1").X, 10.0);
      Expect ("at the top edge", Geom ("p1").Y, 4.0);
      Expect ("a percentage is of the width without it", Geom ("p2").X, 10.0 + 100.0 + 10.0);
      Expect ("between rows", Geom ("p3").Y, 4.0 + 16.0 + 4.0);
      Expect ("a rowspan covers the spacing inside it", Geom ("p4").Y, 44.0 + 10.0);
      Expect ("and at the bottom edge", Geom ("pz").Y, 4.0 * 20.0 + 4.0);

      Load ("<table cellspacing='10'><tr><td colspan='9'>m1</td><td>m2</td></tr></table>");
      Expect ("columns only spanned have no spacing", Geom ("m2").X, 20.0 + Geom ("m1").Width);
      Load ("<table style='width: 400px'><tr><td colspan='2' style='width: 100px'>m3</td><td>m4</td></tr></table>");
      Expect ("but share the width", Geom ("m4").X, 400.0 * 100.0 / (100.0 + Geom ("m4").Width));
      Load ("<table width='100'><tr><td style='width: 1e-43%'>m5</td><td>m6</td></tr></table>");
      Assert (Geom ("m6").X > 0.0, "a tiny percentage does not overflow");
      Load ("<table cellspacing='5'><tr><td><table><tr><td>in1</td></tr></table></td></tr></table>");
      Expect ("a table inside takes none of it", Geom ("in1").X, 5.0);
      Load ("<table style='border-spacing: 5px'><tr></tr></table><p>none</p>");
      Expect ("a table of no cells has none", Geom ("none").Y, 0.0);
      Load ("<table style='font-size: 32px; border-spacing: 0.5em'><tr><td>em1</td></tr></table>");
      Expect ("em is of the table's font", Geom ("em1").X, 16.0);

      --  Its height, more than its rows', goes to them.
      Load ("<table style='height: 100px'><tr><td>h1</td></tr><tr><td>h2<br>h3</td></tr></table>");
      Expect ("a row grows in proportion to its height", Geom ("h1").Y, (100.0 / 3.0 - 16.0) / 2.0);
      Expect ("and so the next", Geom ("h2").Y, 100.0 / 3.0 + (200.0 / 3.0 - 32.0) / 2.0);
      Load ("<style>td { vertical-align: top }</style><table style='min-height: 100px'>"
            & "<tr style='height: 20px'><td>k1</td></tr><tr><td>k2</td></tr><tr><td>k3</td></tr></table>");
      Expect ("a row of a declared height keeps it", Geom ("k2").Y, 20.0);
      Expect ("the others share a min-height's room", Geom ("k3").Y, 60.0);
      Load ("<style>td { vertical-align: top }</style><table style='height: 200px'>"
            & "<thead style='height: 40px'><tr><td>t1</td></tr></thead><tbody>"
            & "<tr style='height: 50%'><td>t2</td></tr><tr><td>t3</td></tr></tbody></table>");
      Expect ("a row group's height goes to its rows", Geom ("t2").Y, 40.0);
      Expect ("a percentage row takes its part of the table", Geom ("t3").Y, 140.0);
      Load ("<style>td { vertical-align: top }</style><table style='height: 200px'>"
            & "<thead><tr><td>u1</td></tr></thead><tbody style='height: 100%'>"
            & "<tr><td style='height: 25%'>u2</td></tr><tr><td>u3</td></tr></tbody></table>");
      Expect ("a percentage group takes what room there is", Geom ("u2").Y, 16.0);
      Expect ("a percentage cell is of its group", Geom ("u3").Y, 16.0 + 46.0);
      Load ("<style>td { vertical-align: top }</style><table style='height: 30px'><tbody style='height: 60px'>"
            & "<tr><td></td></tr><tr><td></td></tr><tr><td>v1</td></tr></tbody></table>");
      Expect ("empty rows do not grow beside others", Geom ("v1").Y, 0.0);
      Load ("<style>td { vertical-align: top }</style><table style='height: 100px; border-spacing: 10px'>"
            & "<tr><td>w1</td></tr><tr><td>w2</td></tr></table>");
      Expect ("spacing keeps its size", Geom ("w2").Y, 10.0 + 35.0 + 10.0);
      declare
         --  Where "at" lands and what follows the table, each row 16px.
         procedure Heights (What, Table : String; At_Y, End_Y : Adi.Core.Pixel_Type) is
         begin
            Load ("<style>td { vertical-align: top }</style>" & Table & "</table><p>end</p>");
            Expect (What, Geom ("at").Y, At_Y);
            Expect (What & ", what follows", Geom ("end").Y, End_Y);
         end Heights;
      begin
         Heights ("a caption is outside the height, collapsed edges inside",
                  "<table style='height: 110px; border: 10px solid; border-collapse: collapse'>"
                  & "<caption>c</caption><tr><td>x<tr><td>at", 71.0, 126.0);
         Heights ("a rowspan cell's percentage asks nothing of its rows",
                  "<table style='height: 100px'><tr><td rowspan=2 style='height: 90%'>x<td>y"
                  & "<tr><td>at", 50.0, 100.0);
         Heights ("a percentage group takes what those before it left",
                  "<table style='height: 100px'><tbody style='height: 80%'><tr><td>x"
                  & "<tbody style='height: 80%'><tr><td>at", 80.0, 100.0);
         Heights ("rows all declared share by their heights",
                  "<table style='height: 100px'><tr style='height: 20px'><td>x"
                  & "<tr style='height: 30px'><td>at", 40.0, 100.0);
         Heights ("a cell's height is its row's",
                  "<table style='height: 100px'><tr><td style='height: 20px'>x<tr><td>at", 20.0, 100.0);
         Heights ("a tiny percentage does not overflow",
                  "<table style='height: 100px'><tr style='height: 1e-37%'><td>"
                  & "<tr><td>at", 0.0, 100.0);
         Heights ("a percentage in a cell is of the cell's own, its group's part",
                  "<table style='height: 200px'><tbody style='height: 100px'>"
                  & "<tr><td style='height: 50%'><div style='height: 50%'></div>at<tr><td>x", 25.0, 200.0);
         Heights ("a table is no shorter than its rows",
                  "<table style='height: 10px'><tr><td>x<tr><td>at", 16.0, 32.0);
         Heights ("nor is an inline one",
                  "<table style='display: inline-table; max-height: 10px'><tr><td>x<tr><td>at",
                  16.0, 32.0);
      end;

      Load ("<table><caption>cap</caption><tr><td>under</td></tr></table>");
      Expect ("the caption is above the rows", Geom ("under").Y, 16.0);

      Load ("<table style='margin: 0 auto'><tr><td>centred</td></tr></table>");
      Expect ("an auto-width table shrinks and centres", Geom ("centred").X,
              (600.0 - Geom ("centred").Width) / 2.0);

      --  Only a caption element is a table's caption: its content alone
      --  sizes a shrunk table in these.
      Load ("<style>.gc::before { content: 'genwordcaption'; display: table-caption }</style>"
            & "<table class='gc' style='margin: 0 auto'><tr><td>gencell</td></tr></table>");
      Expect ("a ::before displayed as a caption", Geom ("gencell").X,
              (600.0 - Geom ("gencell").Width) / 2.0);
      Load ("<table style='margin: 0 auto'><div style='display: table-caption'>divwordcaption</div>"
            & "<tr><td>divcell</td></tr></table>");
      Expect ("another element displayed as a caption", Geom ("divcell").X,
              (600.0 - Geom ("divcell").Width) / 2.0);
      Load ("<table style='margin: 0 auto'><div style='display: contents'>"
            & "<caption>wrapwordcaption</caption></div><tr><td>wrapcell</td></tr></table>");
      Expect ("the parser moves the wrapper out: the caption is the table's", Geom ("wrapcell").Y, 16.0);

      Load ("<table><tr><td><table><tr><td>in1</td><td>in2</td></tr></table></td>"
            & "<td>out</td></tr></table>");
      Expect ("a nested table lays out in its cell", Geom ("in2").X, Geom ("in1").Width);
      Expect ("and its cell is as wide as it", Geom ("out").X,
              Geom ("in1").Width + Geom ("in2").Width);

      --  A middle-aligned cell's panel fills its row; its content, its
      --  clip and its padding move with the alignment.
      Load ("<table><tr><td style='padding: 4px; overflow: hidden; margin: 30px'>mid</td>"
            & "<td>1<br>2<br>3</td></tr></table>");
      Expect ("cell margins are ignored", Geom ("mid").X, 4.0);
      Expect ("content centres in the padded cell", Geom ("mid").Y, (48.0 - 24.0) / 2.0 + 4.0);
      Assert (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "mid")).Has_Clip,
              "the cell clips its content");
      Expect ("to its whole box", Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "mid")).Clip.Y,
              0.0);
      Expect ("all its rows' height", Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "mid")).Clip.Height,
              48.0);

      Load ("<table style='margin: 0 auto'><caption style='margin-bottom: 10px'>"
            & "unbreakablecaptionword</caption><tr><td style='text-align: right'>zz</td></tr></table>");
      Expect ("a caption's margin stays below it", Geom ("zz").Y, 26.0);
      Expect ("a caption widens a shrunk table", Geom ("zz").X + Geom ("zz").Width,
              Geom ("unbreakablecaptionword").X + Geom ("unbreakablecaptionword").Width);

      Load ("<table><tr><td rowspan='2'>rs</td><td>t1</td><td>t2</td></tr>"
            & "<tr><td colspan='2'>both</td></tr></table>");
      Expect ("a colspan beside a rowspan starts past it", Geom ("both").X, Geom ("t1").X);

      Load ("<table><tr><td colspan='100000'>huge</td><td>after</td></tr>"
            & "<tr><td>row2</td></tr></table>");
      Assert (Geom ("after").X > 0.0, "a huge colspan is bounded");

      Load ("<ul><li>outer<table><tr><td><li>inner</li></td></tr></table> tail</li></ul>");
      Assert (Geom ("tail").Y > Geom ("inner").Y,
              "an li in a cell does not close the li around the table");

      Load ("<table><thead><tr><th>head</th></tr></thead><tr style='display: none'><td>gone</td></tr>"
            & "<tfoot><tr><td>foot</td></tr></tfoot><tr><td>body</td></tr></table>");
      Assert (Find_Text_Item_Index (W, "gone") = 0, "a hidden row is not laid out");
      Assert (Geom ("foot").Y > Geom ("head").Y and then Geom ("body").Y > Geom ("foot").Y,
              "rows keep document order, tfoot included");

      Load ("<table><tr style='background-color: red'><td>bg</td></tr></table>");
      declare
         Row_Panels : Natural := 0;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Panel_Item)
              and then Adi.Widget.Get_Item (+W, I).Has_Style_Override
              and then Adi.CSS_Styles."/="
                (Ref (Adi.Widget.Get_Item (+W, I).Style_Override).Background_Color,
                 Adi.CSS_Styles.Default_Background)
            then
               Row_Panels := Row_Panels + 1;
            end if;
         end loop;
         Assert (Row_Panels = 1, "a row's background is drawn once:" & Row_Panels'Image);
      end;
      New_Line;
   end Test_Tables;

   --  @media blocks apply as the view's width answers them, and again
   --  when a resize changes the answer.
   --  A page grid laid out by named areas, as Wikipedia's is: items in
   --  source order land on the areas they name.
   procedure Test_Grid_Template_Areas is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Box_Of (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry
                 else (0.0, 0.0, 0.0, 0.0));
      end Box_Of;
   begin
      Put_Line ("Test: grid-template-areas");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }"
            & ".page { display: grid; column-gap: 20px;"
            & " grid-template: min-content 1fr min-content / 7.5rem minmax(0,1fr);"
            & " grid-template-areas: 'notice notice' 'start content' 'footer footer'; }"
            & ".n { grid-area: notice; } .s { grid-area: start; }"
            & ".c { grid-area: content; } .f { grid-area: footer; }</style>"
            & "<div class='page'>"
            & "<div class='f'><p>footertext</p></div>"
            & "<div class='c'><p>contenttext</p></div>"
            & "<div class='s'><p>starttext</p></div>"
            & "<div class='n'><p>noticetext</p></div>"
            & "</div>");
      Adi.Widget.Build_Items (+W);
      declare
         Notice  : constant Adi.Core.Rectangle := Box_Of ("noticetext");
         Start   : constant Adi.Core.Rectangle := Box_Of ("starttext");
         Content : constant Adi.Core.Rectangle := Box_Of ("contenttext");
         Footer  : constant Adi.Core.Rectangle := Box_Of ("footertext");
      begin
         Assert (Notice.Y < Start.Y, "the notice row is first");
         Assert (abs (Start.Y - Content.Y) < 0.5, "start and content share a row");
         Assert (abs (Start.X) < 0.5, "start is the first column");
         Assert (abs (Content.X - 140.0) < 0.5,
                 "content follows a 7.5rem column and the gap:" & Content.X'Image);
         Assert (Footer.Y > Content.Y, "the footer row is last");
         Assert (abs (Footer.X) < 0.5, "the footer starts at the left");
      end;

      --  Track lengths at the view's fonts and scale: rem of the
      --  document's root, em of the container, and a minmax() px limit
      --  scaled as a px track is.
      declare
         procedure Second_At (Scale : Adi.Core.Pixel_Type; Columns, Want : String;
                              What : String; X : Adi.Core.Pixel_Type) is
         begin
            Adi.Widget.Html_View.Set_Content_Scale (W, Scale);
            Adi.Widget.Html_View.Set_HTML
              (W, "<style>:root { font-size: 20px; } body { margin: 0; }"
                  & " .g { display: grid; font-size: 10px; grid-template-columns: "
                  & Columns & "; }</style>"
                  & "<div class='g'><span>first</span><span>" & Want & "</span></div>");
            Adi.Widget.Build_Items (+W);
            Assert (abs (Box_Of (Want).X - X) < 0.5, What & ":" & Box_Of (Want).X'Image);
         end Second_At;
      begin
         Second_At (1.0, "5rem 1fr", "remcell", "a rem track is of the root font", 100.0);
         Second_At (1.0, "3em 1fr", "emcell", "an em track is of the container's font", 30.0);
         Second_At (2.0, "minmax(0, 60px) 1fr", "fitcell", "a minmax px limit is scaled", 120.0);
         Second_At (2.0, "60px 1fr", "pxcell", "as a px track is", 120.0);
         Adi.Widget.Html_View.Set_Content_Scale (W, 1.0);
      end;

      --  Twelve columns of 50px: an item from line 3 spanning 8 starts at
      --  100 and is 400 wide; one from 1 to -1 covers all twelve.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } p { margin: 0; }"
            & " .g { display: grid; width: 600px;"
            & " grid-template-columns: repeat(var(--cols, 12), minmax(0, 1fr)); }"
            & " .m { grid-column-start: 3; grid-column-end: span 8; }"
            & " .w { grid-column: 1 / -1; text-align: right; }</style>"
            & "<div class='g'><p class='m'>middlecell</p><p class='w'>widecell</p></div>");
      Adi.Widget.Build_Items (+W);
      Assert (abs (Box_Of ("middlecell").X - 100.0) < 0.5,
              "grid-column-start places an item:" & Box_Of ("middlecell").X'Image);
      Assert (Box_Of ("widecell").X + Box_Of ("widecell").Width > 590.0,
              "a span to -1 reaches the last column");

      --  An item that scrolls does not hold its track by its content,
      --  with a definite space or without: a code block beside a sidebar,
      --  a closed accordion, a dialog's body, a row of half the height.
      --  Clipped cards keep their heights in a list that scrolls.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } .s { overflow: auto; }</style>"
            & "<div style='display: flex'><div style='width: 150px'>side</div>"
            & "<div style='flex: 1; display: grid'><div class='s'><div style='width: 900px'>pre</div>"
            & "</div><div style='text-align: right'>besidecode</div></div></div>");
      Adi.Widget.Build_Items (+W);
      Assert (abs (Box_Of ("besidecode").X + Box_Of ("besidecode").Width - 600.0) < 1.0,
              "a code block leaves its grid the room a flex row has:" & Box_Of ("besidecode").X'Image);
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } .h { height: 20px; }"
            & " .s { overflow: auto; } .t { height: 200px; } .g { display: grid; }"
            & " .c { overflow: hidden; } .c > div { height: 50px; }</style>"
            & "<div class='g' style='grid-template-rows: 0fr'><div style='overflow: hidden'>"
            & "<div class='t'>closed</div></div></div>"
            & "<div class='g' style='max-height: 100px; grid-template-rows: auto 1fr auto'>"
            & "<div class='h'>dialoghead</div><div class='s'><div class='t'>body</div></div>"
            & "<div class='h'>dialogfoot</div></div>"
            & "<div class='g' style='height: 100px; grid-template-rows: 1fr 1fr'>"
            & "<div class='s'><div class='t'>half</div></div><div>otherhalf</div></div>"
            & "<div class='g s' style='max-height: 100px; gap: 10px'>"
            & "<div class='c'><div></div></div><div class='c'><div>nextcard</div></div>"
            & "<div class='c'><div></div></div></div>");
      Adi.Widget.Build_Items (+W);
      Assert (abs Box_Of ("dialoghead").Y < 0.5,
              "a closed accordion has no height:" & Box_Of ("dialoghead").Y'Image);
      Assert (abs (Box_Of ("dialogfoot").Y - 80.0) < 0.5,
              "a dialog's body leaves its foot in sight:" & Box_Of ("dialogfoot").Y'Image);
      Assert (abs (Box_Of ("otherhalf").Y - 150.0) < 0.5,
              "a scrolling item's row is its share:" & Box_Of ("otherhalf").Y'Image);
      Assert (abs (Box_Of ("nextcard").Y - 260.0) < 0.5,
              "a capped list scrolls its cards:" & Box_Of ("nextcard").Y'Image);

      --  Named lines (CSS Grid 7.2.2, 8.3): MDN's content column between
      --  two gutters, and the Guardian's centre column between two
      --  zero-width viewport tracks.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } p { margin: 0; }"
            & " .m { display: grid; width: 600px; grid-template-columns: [full-start]"
            & " minmax(1rem,1fr) [content-start] minmax(0,20rem) [content-end]"
            & " minmax(1rem,1fr) [full-end]; grid-template-rows: [top] auto [mid] auto; }"
            & " .m > * { grid-column: content; }"
            & " .m > .bleed { grid-column: full-start / full-end; text-align: right; }"
            & " .m > .low { grid-row: mid; }"
            & " .g { display: grid; width: 600px; column-gap: 20px;"
            & " grid-template-columns: [viewport-start] 0px [centre-column-start]"
            & " repeat(4, minmax(0, 1fr)) [centre-column-end] 0px [viewport-end]; }"
            & " .a { grid-column: centre-column-start / span 2; }"
            & " .b { grid-column: span 2 / centre-column-end; }"
            & " .c { grid-column: centre-column; text-align: right; }</style>"
            & "<div class='m'><p class='low'>lowcell</p><p class='bleed'>bleedcell</p>"
            & "<p>contentcell</p></div>"
            & "<div class='g'><p class='a'>acell</p><p class='b'>bcell</p>"
            & "<p class='c'>ccell</p></div>");
      Adi.Widget.Build_Items (+W);
      Assert (abs (Box_Of ("contentcell").X - 140.0) < 0.5,
              "grid-column: content takes the named column:" & Box_Of ("contentcell").X'Image);
      Assert (abs (Box_Of ("bleedcell").X + Box_Of ("bleedcell").Width - 600.0) < 1.0,
              "full-start / full-end spans the grid");
      Assert (Box_Of ("bleedcell").Y < Box_Of ("lowcell").Y
              and then Box_Of ("lowcell").Y < Box_Of ("contentcell").Y,
              "grid-row: mid is the second row, the content item's column taken"
              & " there it goes to the third");
      Assert (abs (Box_Of ("acell").X - 20.0) < 0.5,
              "centre-column-start is past the gutter:" & Box_Of ("acell").X'Image);
      Assert (abs (Box_Of ("bcell").X - 310.0) < 0.5,
              "span 2 / centre-column-end ends at the centre's end:"
              & Box_Of ("bcell").X'Image);
      Assert (abs (Box_Of ("ccell").X + Box_Of ("ccell").Width - 580.0) < 1.0,
              "a name alone spans its -start and -end lines");
      New_Line;
   end Test_Grid_Template_Areas;

   --  visibility: hidden and opacity: 0 draw nothing of an element and
   --  leave its space; a visible descendant shows; hidden links take no
   --  click.
   procedure Test_Visibility_And_Opacity is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Clicks : Natural := 0;

      procedure On_Link_Click
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         Href : String)
      is
         pragma Unreferenced (Self, Href);
      begin
         Clicks := Clicks + 1;
      end On_Link_Click;

      procedure Click (X, Y : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.On_Mouse_Down
           (+W, X => X, Y => Y, Button => Adi.Core.Left_Button, Clicks => 1);
         Adi.Widget.On_Mouse_Up (+W, X => X, Y => Y, Button => Adi.Core.Left_Button);
      end Click;

      function Y_Of (Needle : String) return Adi.Core.Pixel_Type is
        (Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry.Y);

      Shown_Y : Adi.Core.Pixel_Type;
   begin
      Put_Line ("Test: visibility and opacity");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Html_View.Connect_Link_Click (W, On_Link_Click'Unrestricted_Access);
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }</style>"
            & "<p>firstline</p><p>afterline</p>");
      Adi.Widget.Build_Items (+W);
      Shown_Y := Y_Of ("afterline");

      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }</style>"
            & "<p style='visibility: hidden; background: red'>hiddenline"
            & " <span style='visibility: visible'>peekword</span></p>"
            & "<p style='opacity: 0'>clearline</p>"
            & "<div style='opacity: 0.5'><p style='opacity: 0'>nestedclear</p></div>"
            & "<p>afterline</p>"
            & "<p style='visibility: collapse'><a href='a'>hiddenlink</a></p>"
            & "<p><a href='b'>shownlink</a></p>");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "hiddenline") = 0, "hidden text is not drawn");
      Assert (Find_Text_Item_Index (W, "peekword") > 0, "a visible descendant is drawn");
      Assert (Find_Text_Item_Index (W, "clearline") = 0, "transparent text is not drawn");
      Assert (Find_Text_Item_Index (W, "nestedclear") = 0,
              "opacity multiplies down the tree");
      Assert (Find_Text_Item_Index (W, "afterline") > 0
              and then Y_Of ("afterline") > Shown_Y + 30.0,
              "unseen elements keep their space");
      --  The hidden paragraph's box is the first line; only the page's
      --  canvas, which covers everything, starts there.
      for I in 2 .. Adi.Widget.Item_Count (+W) loop
         declare
            G : constant Adi.Core.Rectangle := Adi.Widget.Get_Item (+W, I).Geometry;
         begin
            Assert (not Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Panel_Item)
                    or else G.Y > 1.0 or else G.Height > 20.0,
                    "a hidden element's background is not drawn");
         end;
      end loop;

      Click (5.0, Y_Of ("afterline") + 24.0);
      Assert (Clicks = 0, "a hidden link takes no click");
      Click (5.0, Y_Of ("shownlink") + 8.0);
      Assert (Clicks = 1, "a shown link does");

      --  Partial opacity reaches text as the product down the tree, which
      --  the item renderer folds into the text colour's alpha.
      Adi.Widget.Html_View.Set_HTML
        (W, "<div style='opacity: 0.5'><p style='opacity: 0.5'>halfhalf</p></div>");
      Adi.Widget.Build_Items (+W);
      declare
         Idx : constant Natural := Find_Text_Item_Index (W, "halfhalf");
         It  : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive'Max (1, Idx));
      begin
         Assert (Idx > 0 and then It.Has_Style_Override
                 and then abs (Float (Adi.Resolved_Styles.Ref (It.Style_Override).Opacity) - 0.25)
                          < 0.001,
                 "text draws at the product of its ancestors' opacity");
      end;

      --  An inline svg that only uses another file (an icon sprite) is
      --  not loaded; one drawing for itself is.
      declare
         function Images return Natural is
            N : Natural := 0;
         begin
            for I in 1 .. Adi.Widget.Item_Count (+W) loop
               if Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Image_Item) then
                  N := N + 1;
               end if;
            end loop;
            return N;
         end Images;
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<p>a<svg viewBox='0 0 10 10'><use href='/i.svg?v=1#burger'></use></svg>b</p>");
         Adi.Widget.Build_Items (+W);
         Assert (Images = 0, "an svg using only another file draws nothing");
         Adi.Widget.Html_View.Set_HTML
           (W, "<p>a<svg width='0' height='0'><defs><linearGradient id='g'/></defs>"
               & "<path d='M0 0h1v1z'/></svg>b</p>");
         Adi.Widget.Build_Items (+W);
         Assert (Images = 0, "an svg sized zero draws nothing");
         Adi.Widget.Html_View.Set_HTML
           (W, "<p>a<svg width='0' height='0'><linearGradient id='g'/></svg>b"
               & "<svg viewBox='0 0 10 10'><line x1='0' y1='0' x2='10' y2='10'"
               & " stroke='black'/></svg></p>");
         Adi.Widget.Build_Items (+W);
         Assert (Images = 1, "a line is drawn, a linearGradient is not one");
         Adi.Widget.Html_View.Set_HTML
           (W, "<p>a<svg viewBox='0 0 10 10'><defs><symbol id='s'><path d='M0 0h10v10z'/>"
               & "</symbol></defs><use href='#s'></use></svg>b</p>");
         Adi.Widget.Build_Items (+W);
         Assert (Images = 1, "an svg drawing for itself is loaded");
      end;

      --  A selector list splits at its own commas, not those inside :is()
      --  or an attribute value: Wikipedia's rule naming
      --  ":is(p,table,thead + tbody)" under .client-js hides no table.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>.client-js .x:is(p,table,thead + tbody), .y[title=""a,b""] { display: none }"
            & " .z, .w { display: none }</style>"
            & "<table><tr><td>tablecell</td></tr></table><p>plainpara</p>"
            & "<p class='z'>zpara</p><p class='w'>wpara</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "tablecell") > 0
              and then Find_Text_Item_Index (W, "plainpara") > 0,
              "commas inside :is() do not split a selector list");
      Assert (Find_Text_Item_Index (W, "zpara") = 0 and then Find_Text_Item_Index (W, "wpara") = 0,
              "commas between selectors still do");

      --  Attribute operators: ~= a word, |= a value or its dash prefix,
      --  ^= $= *= its start, end and any part.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>[typeof~='mw:File/Thumb'], [lang|=en], [href^='http:'],"
            & " [href$='.pdf'], [title*=secret], [data~=''] { display: none }</style>"
            & "<p typeof='mw:File/Thumb x'>wordhit</p><p typeof='mw:File/Thumbnail'>wordmiss</p>"
            & "<p lang='en-GB'>dashhit</p><p lang='english'>dashmiss</p>"
            & "<p href='http://a'>prefixhit</p><p href='https://a'>prefixmiss</p>"
            & "<p href='a/b.pdf'>suffixhit</p><p href='a/b.pdfx'>suffixmiss</p>"
            & "<p title='top secret'>containshit</p><p data='x'>emptymiss</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "wordhit") = 0 and then Find_Text_Item_Index (W, "wordmiss") > 0,
              "~= matches a whole word");
      Assert (Find_Text_Item_Index (W, "dashhit") = 0 and then Find_Text_Item_Index (W, "dashmiss") > 0,
              "|= matches a value or its dash prefix");
      Assert (Find_Text_Item_Index (W, "prefixhit") = 0 and then Find_Text_Item_Index (W, "prefixmiss") > 0,
              "^= matches the start");
      Assert (Find_Text_Item_Index (W, "suffixhit") = 0 and then Find_Text_Item_Index (W, "suffixmiss") > 0,
              "$= matches the end");
      Assert (Find_Text_Item_Index (W, "containshit") = 0, "*= matches any part");
      Assert (Find_Text_Item_Index (W, "emptymiss") > 0, "an empty ~= value matches nothing");

      --  background-color: inherit takes the parent's, here none: the
      --  caption paints no background of its own.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } figure { margin: 0; }"
            & " figcaption { background-color: inherit; }</style>"
            & "<figure><figcaption>captiontext</figcaption></figure>");
      Adi.Widget.Build_Items (+W);
      for I in 2 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item) and then It.Has_Style_Override then
               Assert (Adi.CSS_Styles."=" (Adi.Resolved_Styles.Ref (It.Style_Override).Background_Color,
                                           Adi.CSS_Styles.Default_Background),
                       "an inherited background is the parent's");
            end if;
         end;
      end loop;

      --  border-color: inherit takes the parent's, edge by edge.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } .o { border: 2px solid rgb(200, 0, 0); padding: 4px; }"
            & " .i { border: 2px solid; border-color: inherit; }</style>"
            & "<div class='o'><div class='i'>bordertext</div></div>");
      Adi.Widget.Build_Items (+W);
      declare
         Red_Borders : Natural := 0;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item) and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Adi.Resolved_Styles.Ref (It.Style_Override).Border_Color,
                    Adi.CSS_Styles.Border_Color (Adi.CSS_Styles.RGB (200, 0, 0),
                                                 Adi.CSS_Styles.RGB (200, 0, 0),
                                                 Adi.CSS_Styles.RGB (200, 0, 0),
                                                 Adi.CSS_Styles.RGB (200, 0, 0)))
               then
                  Red_Borders := Red_Borders + 1;
               end if;
            end;
         end loop;
         Assert (Red_Borders >= 1, "an inherited border colour is the parent's");
      end;

      --  !important wins over a more specific rule and over the style
      --  attribute; [x-cloak] hides, as Tailwind pages expect.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; line-height: 1.0; } p { margin: 0; }"
            & " .big { font-size: 40px !important; } #k.big { font-size: 10px; }"
            & " [x-cloak] { display: none!important; } .show { display: block; }</style>"
            & "<p id='k' class='big' style='font-size: 12px'>importanttext</p>"
            & "<p class='show' x-cloak>cloaktext</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "importanttext") > 0
              and then Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "importanttext")).Geometry.Height > 30.0,
              "!important beats specificity and the style attribute");
      Assert (Find_Text_Item_Index (W, "cloaktext") = 0, "display: none!important hides");
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; line-height: 1.0; } p { margin: 0; }"
            & " p { font-size: 40px !important; }</style>"
            & "<p style='font-size: 10px !important'>inlinewins</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "inlinewins")).Geometry.Height < 20.0,
              "an !important style attribute beats an !important rule");

      --  Tailwind's pattern: an escaped class name under a media query
      --  undoes a utility, and :where/:not narrow a rule.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>.hidden { display: none } @media (min-width: 48rem) { .md\:block { display: block } }"
            & " :where(p):not(.keep) { display: none }</style>"
            & "<div class='hidden md:block'>wideonly</div><p class='keep'>keptpara</p><p>droppara</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "wideonly") = 0, "a utility hides below the breakpoint");
      Assert (Find_Text_Item_Index (W, "keptpara") > 0 and then Find_Text_Item_Index (W, "droppara") = 0,
              ":where and :not select as written");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 1000.0, Height => 400.0));
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "wideonly") > 0, "an escaped class name matches past the breakpoint");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      --  A hidden body still gives the canvas its background, as Chromium
      --  paints it; a visible child still shows.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { visibility: hidden; background: red; }</style>"
            & "<p>bodytext <span style='visibility: visible'>stillshown</span></p>");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "bodytext") = 0
              and then Find_Text_Item_Index (W, "stillshown") > 0,
              "a hidden body hides its text, not a visible child");
      Assert (Adi.Widget."=" (Adi.Widget.Get_Item (+W, 2).Kind, Adi.Widget.Panel_Item)
              and then Adi.Widget.Get_Item (+W, 2).Geometry.Height >= 400.0,
              "a hidden body's background paints the canvas");

      --  The widget's own opacity and visibility do not pass to the page.
      declare
         Faded : constant Adi.Widget_Styles.Widget_Style :=
           Adi.Widget_Styles.Style_Of.Opacity (0.0).Build;
      begin
         Adi.Widget.Set_Part_Style (+W, Adi.Widget.Text_Part, Faded);
         Adi.Widget.Html_View.Set_HTML (W, "<p>widgettext</p>");
         Adi.Widget.Build_Items (+W);
         Assert (Find_Text_Item_Index (W, "widgettext") > 0,
                 "the widget's text-part opacity is not the page's");
      end;
      New_Line;
   end Test_Visibility_And_Opacity;

   --  A linked sheet for media the view is not is not fetched; one it
   --  is applies under its query.
   procedure Test_Link_Media is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Asked : Unbounded_String;

      function On_Load_Resource
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         URI  : String) return String
      is
         pragma Unreferenced (Self);
      begin
         Append (Asked, URI & " ");
         return ".x { font-size: 40px; }";
      end On_Load_Resource;
   begin
      Put_Line ("Test: link media");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Html_View.Set_On_Load_Resource (W, On_Load_Resource'Unrestricted_Access);
      Adi.Widget.Html_View.Set_HTML
        (W, "<link rel='stylesheet' href='print.css' media='print'>"
            & "<link rel='stylesheet' href='huge.css' media='(min-width: 2000px)'>"
            & "<link rel='stylesheet' href='screen.css' media='screen'>"
            & "<p class='x'>bigtext</p>");
      Adi.Widget.Build_Items (+W);
      Assert (To_String (Asked) = "huge.css screen.css ",
              "a print sheet is not fetched; one a resize may answer is: "
              & To_String (Asked));
      Assert (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "bigtext")).Geometry.Height > 30.0,
              "and it applies");
      New_Line;
   end Test_Link_Media;

   --  overflow-wrap (CSS Text 3, 5.5): where a run too wide for its line
   --  is cut, and what a min-content width makes of it.
   procedure Test_Overflow_Wrap is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; font-size: 16px; line-height: 1; } p, pre { margin: 0; }"
               & " pre { font: inherit } .b { overflow-wrap: break-word; }"
               & " .a { overflow-wrap: anywhere; }</style>" & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;

      --  The text drawn, its lines apart by "|".
      function Lines return String is
         R    : Unbounded_String;
         Last : Adi.Core.Pixel_Type := 0.0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item) then
                  if Length (R) > 0 and then abs (It.Geometry.Y - Last) > 2.0 then
                     Append (R, "|");
                  end if;
                  Last := It.Geometry.Y;
                  Append (R, It.Text_Content);
               end if;
            end;
         end loop;
         return To_String (R);
      end Lines;

      --  The width of the box painted red.
      function Red return Adi.Core.Pixel_Type is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item) and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (255, 0, 0))
               then
                  return It.Geometry.Width;
               end if;
            end;
         end loop;
         return -1.0;
      end Red;

      Unit : Adi.Core.Pixel_Type;

      --  A style wide enough for Letters of the letter a, and half another.
      function Wide (Letters : Natural) return String is
        ("width:" & Integer'Image (Integer (Unit * (Adi.Core.Pixel_Type (Letters) + 0.5))) & "px");

      procedure Expect (Markup, Want, What : String) is
      begin
         Load (Markup);
         Assert (Lines = Want, What & ": " & Lines);
      end Expect;

      function Para (Class, Text : String; Style : String := "") return String is
        ("<p class='" & Class & "' style='" & Wide (4) & ";" & Style & "'>" & Text & "</p>");

      Run   : constant String := "aaaaaaaaaa";
      Cut   : constant String := "aaaa|aaaa|aa";
      Acute : constant String := WW_Encode.Encode (Wide_Wide_String'("e" & Wide_Wide_Character'Val (16#301#)));
      E_Acute : constant String := WW_Encode.Encode (Wide_Wide_String'("é"));
      Zhong : constant String := WW_Encode.Encode (Wide_Wide_String'("中"));
      Alef  : constant String := WW_Encode.Encode (Wide_Wide_String'("א"));
      Dash  : constant String := WW_Encode.Encode (Wide_Wide_String'("–"));
   begin
      Put_Line ("Test: overflow-wrap");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 800.0, Height => 600.0));
      Load ("<span>" & Run & Run & "</span>");
      Unit := Line_Item (W, Find_Text_Item_Index (W, Run)).Geometry.Width / 20.0;

      Expect (Para ("", Run), Run, "normal keeps a word whole");
      Expect (Para ("b", Run), Cut, "break-word cuts it where the line ends");
      Expect (Para ("a", Run), Cut, "as anywhere does");
      Expect (Para ("", Run, "word-wrap: break-word"), Cut, "word-wrap is its other name");
      Expect (Para ("", Run, "word-break: break-word"), Cut, "word-break: break-word is anywhere");
      Expect ("<div class='b'>" & Para ("", Run) & "</div>", Cut, "inherited");
      Expect (Para ("b", Run & " a"), Cut & " a", "the words after it go on beside its end");
      Expect (Para ("b", "a " & Run), "a|" & Cut, "a space before it is used first");
      Expect (Para ("b", "aa aa"), "aa|aa", "and words that fit are not cut");
      Expect (Para ("b", Run, "white-space: nowrap"), Run, "nowrap is not cut");
      Expect (Para ("b", Run, "white-space: pre"), Run, "nor pre");
      Expect (Para ("b", Run, "white-space: pre-wrap"), Cut, "pre-wrap is");
      Expect (Para ("b", "a " & Run & "  a", "white-space: pre-wrap"), "a |" & Cut & "  |a",
              "with its spaces hanging");
      Expect (Para ("b", "a" & ASCII.LF & Run, "white-space: pre-line"), "a|" & Cut, "and pre-line");

      Expect ("<div style='" & Wide (4) & "'><div style='float: left; height: 20px; " & Wide (4)
              & "'></div>" & Para ("b", Run) & "</div>", Cut, "below a float that leaves no room");
      declare
         One_Each : Boolean := True;
      begin
         for Width in 20 .. 80 loop
            Load ("<p class='b' style='width:" & Width'Image & "px'>" & Run & Run & "</p>");
            declare
               Shown : constant String := Lines;
               Items : Natural := 0;
            begin
               for I in 1 .. Adi.Widget.Item_Count (+W) loop
                  if Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Text_Item) then
                     Items := Items + 1;
                  end if;
               end loop;
               One_Each := One_Each and then Items = 1 + Ada.Strings.Fixed.Count (Shown, "|");
            end;
         end loop;
         Assert (One_Each, "a full line takes no more, whatever a letter by itself measures");
      end;

      --  All its letters but the last fit: the longest search for them.
      Load ("<p class='b' style='font: 1px/20px sans-serif; width:"
            & Integer'Image (Integer (Unit / 16.0 * 120_000.0)) & "px'>"
            & To_String (120_001 * 'a') & "</p>");
      Assert (Index (To_Unbounded_String (Lines), "|") = 120_001, "a word of 120,001 letters");

      Expect (Para ("b", "<b style='font-weight: normal'>aa</b>" & Run), "aaaa|aaaa|aaaa",
              "no opportunity between elements: the rest of the line is filled");
      Expect (Para ("b", "<a href='x'>" & Run & "</a>"), Cut, "a link");
      Expect (Para ("b", "<span style='padding-left:" & Integer'Image (Integer (Unit)) & "px'>" & Run & "</span>"),
              "aaa|aaaa|aaa", "beside the padding of the box it starts");
      Expect (Para ("b", "<b style='font-weight: normal; padding-right:" & Integer'Image (Integer (Unit))
                         & "px'>aaaa</b>"),
              "aaa|a", "room is left for the end of the box it ends");
      Expect (Para ("b", "aa<span style='white-space: nowrap'>aa a</span>"), "aa|aa a",
              "text that does not wrap goes to the next line");
      Expect (Para ("b", "aa<span style='white-space: pre'>aa a</span>"), "aa|aa a", "preserved too");
      Expect (Para ("", "aa<span style='white-space: nowrap'>aa a</span>"), "aaaa a", "but not after normal");
      Expect (Para ("b", "aa<wbr>aaaa"), "aa|aaaa", "a wbr is used before a cut");
      Expect (Para ("", "a aa<wbr>aaaa"), "a aa|aaaa", "and without one: what is before it stays");
      Expect (Para ("", "aa<wbr>aaaa", "white-space: nowrap"), "aa|aaaa", "where nothing else wraps too");
      Expect (Para ("", "aa<wbr>aaaa", "white-space: pre"), "aa|aaaa", "or is preserved");
      Expect (Para ("b", Zhong & Run), Zhong & "|" & Cut, "the break beside an ideograph is used first");
      Expect (Para ("b", "<svg width='5' height='5'></svg>" & Run), Cut, "and the one after a picture");
      Expect ("<p class='b' style='width: 0'>" & Acute & E_Acute & Acute & "</p>",
              Acute & "|" & E_Acute & "|" & Acute, "one letter at least, its marks with it");
      Load (Para ("b", "<span dir='rtl'>" & Alef & Alef & Alef & Alef & Alef & Alef & Alef & Alef & Alef & Alef & "</span>", "direction: rtl"));
      declare
         Shown : constant String := Lines;
         Total : Natural := 0;
         Inside : Boolean := True;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item) then
                  Total := Total + Length (It.Text_Content);
                  Inside := Inside and then It.Geometry.X >= -0.1
                    and then It.Geometry.X + It.Geometry.Width <= 4.6 * Unit;
               end if;
            end;
         end loop;
         Assert (Inside and then Total = 20 and then (for some C of Shown => C = '|'),
                 "right to left, inside its box: " & Shown);
      end;

      for Kind in 1 .. 3 loop
         declare
            --  A float, a table cell and a flex item, each with no room.
            function Box (Class : String) return String is
              (case Kind is
                 when 1 => "<div style='width: 0'><div class='" & Class
                           & "' style='float: left; background: rgb(255, 0, 0)'>" & Run & "</div></div>",
                 when 2 => "<table style='width: 1px; border-spacing: 0'><tr><td class='" & Class
                           & "' style='padding: 0; background: rgb(255, 0, 0)'>" & Run & "</table>",
                 when others => "<div style='display: flex; width: 1px'><div class='" & Class
                           & "' style='background: rgb(255, 0, 0)'>" & Run & "</div></div>");
         begin
            Load (Box ("a"));
            Assert (abs (Red - Unit) < 1.0,
                    "anywhere is one letter wide at the narrowest:" & Kind'Image & Red'Image);
            Load (Box ("b"));
            Assert (abs (Red - 10.0 * Unit) < 1.0,
                    "break-word its whole word:" & Kind'Image & Red'Image);
         end;
      end loop;

      Put_Line ("Test: line breaks at an element's edges");
      declare
         Pad   : constant String := Integer'Image (Integer (Unit)) & "px";
         Plain : constant String := "<b style='font-weight: normal'>";
         Held  : constant String := "<span style='white-space: nowrap'>";
         Float : constant String := "<div style='float: left; height: 30px; " & Wide (4) & "'></div>";

         function First_Text return Adi.Widget.Item is (Line_Item (W, Find_Text_Item_Index (W, "aa")));
      begin
         Expect (Para ("", "aaa" & Plain & "aaa</b>"), "aaaaaa", "none between letters");
         Expect (Para ("", "a aa" & Plain & "aaa</b>", "white-space: pre-wrap"), "a |aaaaa",
                 "pre-wrap looks past the edge");
         Expect (Para ("", "a aa" & Plain & "aaa</b>", "white-space: pre-line"), "a|aaaaa",
                 "as does pre-line");
         Expect ("<p style='width: 1px'>" & Held & Zhong & Zhong & "</span>" & Held & Zhong & Zhong
                 & "</span></p>", Zhong & Zhong & "|" & Zhong & Zhong,
                 "the parent's between two that do not wrap");
         Expect ("<ul style='padding: 0; list-style-type: ""-""; " & Wide (4) & "'><li>" & Run & "</li></ul>",
                 "-" & Run, "none after an outside marker");

         Load (Para ("", Zhong & Zhong & " <span style='padding-left:" & Pad & "'>aa</span>"));
         Assert (abs (First_Text.Geometry.X - Unit) < 1.5,
                 "the start edge goes with the first word:" & First_Text.Geometry.X'Image);

         Load (Para ("", "aa <a href='x'>aaa</a>", "text-align: right"));
         Assert (abs (First_Text.Geometry.X - 2.5 * Unit) < 1.5,
                 "the space the line breaks at is not aligned:" & First_Text.Geometry.X'Image);

         Load ("<table style='width: 1px; border-spacing: 0'><tr><td style='padding: 0;"
               & " background: rgb(255, 0, 0)'><span style='padding: 0" & Pad & "'>aa</span></table>");
         Assert (abs (Red - 4.0 * Unit) < 1.5, "a min-content width has the edges:" & Red'Image);

         Load ("<div style='" & Wide (8) & "'>" & Float & Held & "aa aaaa</span></div>");
         Assert (First_Text.Geometry.Y > 25.0, "nowrap text too wide for a float's side goes below");
         Load ("<div style='white-space: nowrap; " & Wide (8) & "'>" & Float & "aa aaaa</div>");
         Assert (First_Text.Geometry.Y < 25.0, "in a block that does not wrap it stays");

         Expect (Para ("", "<span class='a'>aa</span>aaaa"), "aa|aaaa",
                 "text that is not cut goes below text that may be");
         Expect (Para ("", "<span class='a' style='white-space: normal'>aa</span> aaaa", "white-space: nowrap"),
                 "aa|aaaa", "also after a space that does not wrap");
         Expect (Para ("", "a <b style='white-space: normal'>a</b>aaaa", "white-space: nowrap"),
                 "a aaaaa", "a space that does not wrap is no place to break");
         Expect (Para ("", "a<b style='overflow-wrap: normal; white-space: pre-wrap'>a</b>aaaa",
                       "overflow-wrap: anywhere"),
                 "aaaa|aa", "a later cut is as good");
         Load ("<table style='width: 1px; border-spacing: 0'><tr><td class='a' style='padding: 0;"
               & " background: rgb(255, 0, 0)'>aa" & Plain & "aa</b>aa" & Plain & "a</b></table>");
         Assert (abs (Red - Unit) < 1.0, "one letter wide across elements:" & Red'Image);
         Expect ("<div class='a' style='" & Wide (8) & "'>" & Float
                 & "<b style='font-size: 14px'>b </b>" & Run & "</div>",
                 "b |aaa|aaaaaaa", "a word is cut beside a float, after an element's space");
         Load ("<ul style='padding: 0; list-style: ""-"" inside; " & Wide (5) & "'><li>"
               & "<a href='x' style='padding-left:" & Pad & "'> aaaaa</a></li></ul>");
         Assert (abs (First_Text.Geometry.X - Unit) < 1.5,
                 "a start edge does not stay with an inside marker:" & First_Text.Geometry.X'Image);
         Load ("<span style='background: rgb(255, 0, 0); margin-right: -2px'>aa </span><a></a>");
         Assert (abs (Red - 2.0 * Unit) < 1.0, "a background keeps all its letters:" & Red'Image);
      end;

      Expect (Para ("", "<b>aa" & Dash & "</b>aa"), "aa" & Dash & "|aa",
              "a line breaks after a dash that ends an element");
      New_Line;
   end Test_Overflow_Wrap;

   --  display: table sizes an element to its content, whatever its tag;
   --  table markup displayed as a block fills its line.
   procedure Test_Floats is
      use type Adi.Core.Pixel_Type;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      Head : constant String :=
        "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }"
        & " .l { float: left; width: 100px; height: 50px; background: rgb(1, 2, 3); }"
        & " .r { float: right; width: 100px; height: 50px; background: rgb(4, 5, 6); }"
        & " .b { background: rgb(7, 8, 9); }</style>";

      procedure Load (Body_HTML : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, Head & Body_HTML);
         Adi.Widget.Build_Items (+W);
      end Load;

      --  The panel painted in rgb(R, G, B), the first from Nth on; 0 for none.
      function Panel_Index (R, G, B : Natural; Nth : Positive := 1) return Natural is
         Seen : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  Seen := Seen + 1;
                  if Seen = Nth then
                     return I;
                  end if;
               end if;
            end;
         end loop;
         return 0;
      end Panel_Index;

      function Panel (R, G, B : Natural; Nth : Positive := 1) return Adi.Core.Rectangle is
        (if Panel_Index (R, G, B, Nth) = 0 then (0.0, 0.0, 0.0, 0.0)
         else Adi.Widget.Get_Item (+W, Panel_Index (R, G, B, Nth)).Geometry);

      function Text (Needle : String) return Adi.Core.Rectangle is
        (if Find_Text_Item_Index (W, Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
         else Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry);

      function Near (A, B : Adi.Core.Pixel_Type) return Boolean is (abs (A - B) < 1.0);

      --  Numbered words, wrapping over many lines.
      function Words (Count : Positive) return String is
         R : Unbounded_String;
      begin
         for K in 1 .. Count loop
            Append (R, " w" & Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Left));
         end loop;
         return To_String (R);
      end Words;

      --  Every text item that shares a row with Box keeps out of it.
      function Text_Clear_Of (Box : Adi.Core.Rectangle) return Boolean is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
               G  : constant Adi.Core.Rectangle := It.Geometry;
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item)
                 and then G.Y < Box.Y + Box.Height and then Box.Y < G.Y + G.Height
                 and then G.X < Box.X + Box.Width - 0.5 and then Box.X < G.X + G.Width - 0.5
               then
                  return False;
               end if;
            end;
         end loop;
         return True;
      end Text_Clear_Of;
   begin
      Put_Line ("Test: float and clear");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Load ("<div class='l'></div><p>besideword" & Words (150) & " lastword</p>");
      declare
         F : constant Adi.Core.Rectangle := Panel (1, 2, 3);
      begin
         Assert (Near (F.X, 0.0) and then Near (F.Y, 0.0) and then Near (F.Width, 100.0)
                 and then Near (F.Height, 50.0),
                 "a left float sits at the left edge, its own size:"
                 & F.X'Image & F.Y'Image & F.Width'Image & F.Height'Image);
         Assert (Text ("besideword").X >= 100.0, "the lines beside it start after it:"
                 & Text ("besideword").X'Image);
         Assert (Text_Clear_Of (F), "no text overlaps it");
         declare
            Below_At_Edge : Boolean := False;
         begin
            for I in 1 .. Adi.Widget.Item_Count (+W) loop
               declare
                  It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
               begin
                  if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item)
                    and then It.Geometry.Y >= 50.0 and then It.Geometry.X < 1.0
                  then
                     Below_At_Edge := True;
                  end if;
               end;
            end loop;
            Assert (Below_At_Edge, "the lines below it start at the left edge");
         end;
      end;

      Load ("<div class='r'></div><p>rightside" & Words (150) & "</p>");
      Assert (Near (Panel (4, 5, 6).X, 500.0), "a right float sits at the right edge:"
              & Panel (4, 5, 6).X'Image);
      Assert (Text_Clear_Of (Panel (4, 5, 6)), "and the lines beside it end before it");

      Load ("<div class='l'></div><div class='l'></div><div class='r'></div><p>three</p>");
      Assert (Near (Panel (1, 2, 3, 2).X, 100.0) and then Near (Panel (1, 2, 3, 2).Y, 0.0),
              "a second left float goes beside the first");
      Assert (Text ("three").X >= 200.0 and then Text ("three").X < 500.0,
              "a line between floats on both sides fits between them");

      Load ("<div class='l'></div><p style='clear: left'>clearedword</p>"
            & "<div class='r'></div><p style='clear: both'>clearboth</p>");
      Assert (Text ("clearedword").Y >= 50.0, "clear: left goes below the left float");
      Assert (Text ("clearboth").Y >= Panel (4, 5, 6).Y + 50.0,
              "clear: both goes below every float");
      Load ("<div class='l'></div><p style='clear: right'>notcleared</p>");
      Assert (Text ("notcleared").Y < 50.0, "clear: right leaves a left float beside it");

      --  Floats filling the row leave a line no room: it starts below
      --  the one that ends first, beside the other.
      Load ("<div class='l' style='width: 200px; height: 100px'></div>"
            & "<div class='r' style='width: 400px; height: 30px'></div>"
            & "<p>squeezedword after</p>");
      Assert (Text ("squeezedword").Y >= 30.0 and then Near (Text ("squeezedword").X, 200.0),
              "a line floats leave no room starts below them, beside what remains:"
              & Text ("squeezedword").Y'Image & Text ("squeezedword").X'Image);
      Load ("<div class='l' style='width: 200px; height: 100px'></div>"
            & "<div class='r' style='width: 300px; height: 30px'></div>"
            & "<p>fits</p>");
      Assert (Text ("fits").Y < 30.0, "one with room enough stays beside them");
      Load ("<div class='l' style='width: 200px; height: 100px'></div>"
            & "<div class='r' style='width: 400px; height: 30px'></div>"
            & "<ul style='margin: 0; list-style-position: inside'><li>listedword</li></ul>");
      Assert (Text ("listedword").Y >= 30.0,
              "so does a list item's, its marker with it:" & Text ("listedword").Y'Image);
      Load ("<div class='l' style='width: 200px; height: 100px'></div>"
            & "<div class='r' style='width: 400px; height: 30px'></div>"
            & "<p><span style='padding-left: 10px; background: rgb(7, 8, 9)'>boxedword</span></p>");
      Assert (Text ("boxedword").Y >= 30.0
              and then Near (Panel (7, 8, 9).X, 200.0)
              and then Panel (7, 8, 9).Y
                = Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "boxedword")).Geometry.Y,
              "and an inline box's background goes with its text:"
              & Panel (7, 8, 9).X'Image & Panel (7, 8, 9).Y'Image);
      Load ("<div class='l' style='width: 200px; height: 100px'></div>"
            & "<div class='r' style='width: 400px; height: 30px'></div>"
            & "<p><svg width='50' height='10'><rect width='50' height='10'/></svg></p>");
      declare
         Image : constant Natural := Find_First_Image_Item_Index (W);
      begin
         Assert (Image > 0 and then Adi.Widget.Get_Item (+W, Image).Geometry.Y >= 30.0,
                 "and so does an image");
      end;

      --  CJK text breaks between its characters, never before closing
      --  punctuation.
      declare
         function B (V : Natural) return Character is (Character'Val (V));
         Zhong : constant String := [B (16#E4#), B (16#B8#), B (16#AD#)];
         Wen   : constant String := [B (16#E6#), B (16#96#), B (16#87#)];
         Stop  : constant String := [B (16#E3#), B (16#80#), B (16#82#)];
         Pair  : constant String := Zhong & Wen;
         Long  : constant String :=
           Pair & Pair & Pair & Pair & Pair & Pair & Pair & Pair & Stop & Pair & Stop;
         Lines : Natural := 0;
         Inside, Never_Leads : Boolean := True;
         Open  : constant String := [B (16#EF#), B (16#BC#), B (16#88#)];  --  U+FF08
      begin
         Assert (not Adi.Line_Breaks.Has_Break ("plain"), "Latin letters have no break without a space");
         Assert (Adi.Line_Breaks.Has_Break ("plain-latin")
                 and then Adi.Line_Breaks.Next_Break ("plain-latin", 1) = 6, "one after a hyphen");
         Assert (Adi.Line_Breaks.Next_Break ("2010-01", 1) = 5, "between numbers too");
         Assert (Adi.Line_Breaks.Next_Break ("a" & B (16#E2#) & B (16#80#) & B (16#93#) & "b", 1) = 4,
                 "and after an en dash");
         Assert (not Adi.Line_Breaks.Has_Break ("-5"), "a sign stays with its number");
         Assert (not Adi.Line_Breaks.Has_Break ("a-,") and then not Adi.Line_Breaks.Has_Break ("a-/b"),
                 "none before a comma or a slash");
         Assert (not Adi.Line_Breaks.Has_Break ("a-" & B (16#C2#) & B (16#AB#) & "b")
                 and then not Adi.Line_Breaks.Has_Break ("a-" & B (16#E2#) & B (16#80#) & B (16#98#) & "b")
                 and then not Adi.Line_Breaks.Has_Break ("a" & B (16#E2#) & B (16#80#) & B (16#93#) & "'b"),
                 "or a quotation mark");
         Assert (Adi.Line_Breaks.Next_Break ("a-'b", 1) = 2, "but a straight one after a hyphen");
         Assert (not Adi.Line_Breaks.Has_Break ("a-" & B (16#CC#) & B (16#81#) & "b"),
                 "none before a combining mark");
         Assert (Adi.Line_Breaks.Next_Break ("ab" & Zhong & Wen, 1) = 2,
                 "a break between Latin and an ideograph");
         Assert (Adi.Line_Breaks.Next_Break (Zhong & Stop & Wen, 1) = 6,
                 "none before closing punctuation, one after it");
         Assert (Adi.Line_Breaks.Next_Break (Open & Zhong & Wen, 1) = 6,
                 "none after opening punctuation");
         Assert (Adi.Line_Breaks.Next_Break (Zhong, 1) = 0, "none at the end");
         Assert (not Adi.Line_Breaks.Glues_Atomic (Zhong (1 .. -1), Before => True),
                 "an empty slice of any bounds glues nothing");
         declare
            Close_Q : constant String := [B (16#E2#), B (16#80#), B (16#9D#)];  --  U+201D
            Open_Q  : constant String := [B (16#E2#), B (16#80#), B (16#9C#)];  --  U+201C
         begin
            Assert (Adi.Line_Breaks.Next_Break (Zhong & Close_Q & Wen, 1) = 6,
                    "none before a closing quote");
            Assert (Adi.Line_Breaks.Next_Break (Open_Q & Zhong & Wen, 1) = 6,
                    "none after an opening quote");
         end;
         Load ("<div style='width: 100px'>" & Long & "</div>");
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
               T  : constant String := To_String (It.Text_Content);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item) and then T'Length > 0 then
                  Lines := Lines + 1;
                  Inside := Inside and then It.Geometry.X + It.Geometry.Width <= 101.0;
                  Never_Leads := Never_Leads
                    and then (T'Length < 3 or else T (T'First .. T'First + 2) /= Stop);
               end if;
            end;
         end loop;
         Assert (Lines > 1 and then Inside,
                 "CJK text wraps between its characters, within its block:" & Lines'Image);
         Assert (Never_Leads, "and no line starts with closing punctuation");

         Load ("<div style='width: 0'><div style='float: left; background: rgb(1, 2, 3)'>"
               & Pair & Pair & Pair & "</div></div>");
         Assert (Panel (1, 2, 3).Width > 0.0 and then Panel (1, 2, 3).Width < 40.0,
                 "its narrowest is one character:" & Panel (1, 2, 3).Width'Image);
         Load ("<div style='width: 0'><div style='float: left; background: rgb(1, 2, 3)'>"
               & "<span style='white-space: nowrap'>" & Pair & Pair & Pair & "</span></div></div>");
         Assert (Panel (1, 2, 3).Width > 60.0, "and nowrap keeps it whole");
      end;

      --  A percentage cell width is what its column would have, not a
      --  minimum: beside another column it gives way.
      Load ("<table style='width: 300px; border-spacing: 0'><tr>"
            & "<td style='width: 50px'>icon</td>"
            & "<td style='width: 100%'>" & Words (30) & "</td></tr></table>");
      Assert (Text ("w1").X >= 50.0 and then Text ("w30").X + Text ("w30").Width <= 301.0,
              "a 100% cell beside another keeps within its table:"
              & Text ("w30").X'Image & Text ("w30").Width'Image);

      --  Negative margins pull a block up; margins of both signs collapse
      --  to the largest positive plus the most negative.
      Load ("<div class='b' style='height: 10px'></div>"
            & "<div style='margin-top: -4px; height: 10px; background: rgb(4, 5, 6)'></div>");
      Assert (Near (Panel (4, 5, 6).Y, 6.0), "a negative top margin pulls a block up:"
              & Panel (4, 5, 6).Y'Image);
      Load ("<div style='height: 10px; margin-bottom: 20px'></div>"
            & "<div style='margin-top: -5px; height: 10px; background: rgb(4, 5, 6)'></div>");
      Assert (Near (Panel (4, 5, 6).Y, 25.0), "20px and -5px collapse to 15px:"
              & Panel (4, 5, 6).Y'Image);
      Load ("<div style='display: flex'><div><div style='margin: -10px 0; padding: 10px 0;"
            & " line-height: 20px; background: rgb(4, 5, 6)'>pulled</div></div>"
            & "<div style='background: rgb(1, 2, 3)'>beside</div></div>");
      Assert (Near (Panel (1, 2, 3).Height, 20.0) and then Near (Panel (4, 5, 6).Y, -10.0),
              "a flex item's height leaves out its child's negative margins:"
              & Panel (1, 2, 3).Height'Image & Panel (4, 5, 6).Y'Image);

      --  A flex row laid out in its min-height aligns its items in it.
      Load ("<div style='min-height: 100px'><div style='display: flex; min-height: 60px;"
            & " align-items: center; line-height: 20px'><span>centred</span></div></div>");
      Assert (Near (Text ("centred").Y, 20.0),
              "align-items: center centres in the height min-height gives:" & Text ("centred").Y'Image);

      --  display: contents makes no box: its children are its parent's.
      Load ("<div style='display: flex'><span>flexfirst</span>"
            & "<div style='display: contents; background: rgb(4, 5, 6)'>"
            & "<b>flexsecond</b> loose <i>flexthird</i></div></div>");
      Assert (Near (Text ("flexsecond").Y, Text ("flexfirst").Y)
              and then Near (Text ("flexthird").Y, Text ("flexfirst").Y)
              and then Text ("flexsecond").X > Text ("flexfirst").X
              and then Text ("flexthird").X > Text ("loose").X
              and then Text ("loose").X > Text ("flexsecond").X,
              "a display: contents child of a flex container gives it its children as items");
      Assert (Panel (4, 5, 6).Width <= 0.0, "and paints no box");
      Load ("<p>inflow <span style='display: contents; color: rgb(1, 2, 3)'>"
            & "<b>held</b></span> after</p>");
      Assert (Near (Text ("held").Y, Text ("inflow").Y), "in a flow its children stand in its place");
      Load ("<div style='display: flex'><div style='display: contents; line-height: 40px;"
            & " background: rgb(1, 1, 1)'><div style='background: rgb(4, 5, 6)'>tall</div></div>"
            & "<div style='position: relative'><div style='display: contents'>"
            & "<div style='position: absolute; background: rgb(7, 8, 9); width: 5px; height: 5px'>"
            & "</div></div></div></div>");
      Assert (Near (Panel (4, 5, 6).Height, 40.0),
              "an item held in display: contents inherits from it:" & Panel (4, 5, 6).Height'Image);
      Load ("<div style='display: flex; position: relative'><div style='display: contents'>"
            & "<div style='position: absolute; left: 3px; background: rgb(7, 8, 9); width: 5px;"
            & " height: 5px'></div></div></div>");
      Assert (Near (Panel (7, 8, 9).Width, 5.0), "and a positioned one is laid out");

      Load ("<div style='float: right; background: rgb(4, 5, 6)'>shortfloat</div><p>x</p>");
      Assert (Panel (4, 5, 6).Width < 200.0
              and then Near (Panel (4, 5, 6).X + Panel (4, 5, 6).Width, 600.0),
              "a float without a width is as wide as its content:" & Panel (4, 5, 6).Width'Image);

      Load ("<div class='l'></div><div class='b' style='height: 20px'></div>");
      Assert (Panel_Index (1, 2, 3) > Panel_Index (7, 8, 9),
              "a float paints above a later block's background");
      Assert (Near (Panel (7, 8, 9).X, 0.0) and then Near (Panel (7, 8, 9).Width, 600.0),
              "which still spans its containing block");

      Load ("<div class='l'></div><div class='b' style='overflow: hidden'>bfcword</div>");
      Assert (Panel (7, 8, 9).X >= 100.0 and then Panel (7, 8, 9).X + Panel (7, 8, 9).Width <= 600.5,
              "a block with its own context keeps beside the float:" & Panel (7, 8, 9).X'Image);
      Load ("<div class='l' style='width: 200px'></div>"
            & "<table class='b' style='width: 450px'><tr><td>tableword</td></tr></table>");
      Assert (Panel (7, 8, 9).Y >= 50.0, "a table too wide for the room beside it goes below:"
              & Panel (7, 8, 9).Y'Image);

      Load ("<div class='b' style='overflow: hidden'><div class='l' style='height: 80px'></div></div>"
            & "<p>afterbfc</p>");
      Assert (Panel (7, 8, 9).Height >= 80.0, "a context of its own holds its floats:"
              & Panel (7, 8, 9).Height'Image);
      Assert (Text ("afterbfc").Y >= 80.0 and then Text ("afterbfc").X < 1.0,
              "and what follows it comes after them");
      Load ("<div class='b'><div class='l' style='height: 80px'></div></div><p>beside</p>");
      Assert (Text ("beside").Y < 80.0 and then Text ("beside").X >= 100.0,
              "a plain block does not, and what follows flows beside them");

      Load ("<svg width='100' height='40' style='float: right'><rect width='100' height='40'/></svg>"
            & "<p>imagetext</p>");
      declare
         Found : Boolean := False;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Image_Item) then
               Found := Near (Adi.Widget.Get_Item (+W, I).Geometry.X, 500.0);
            end if;
         end loop;
         Assert (Found, "an image floats right");
         Assert (Text ("imagetext").Y < 40.0, "with the text beside it");
      end;

      Load ("<div style='display: flex'><div style='float: right'>flexitem</div></div>");
      Assert (Text ("flexitem").X < 1.0, "a flex item does not float");

      Load ("<div class='b' style='display: table'><div class='r' style='height: 10px'></div>"
            & "tw</div>");
      Assert (Panel (7, 8, 9).Width < 300.0,
              "a right float leaves a shrink-to-fit box its content's width:"
              & Panel (7, 8, 9).Width'Image);

      Load ("<div class='r' style='clear: right'></div><div class='r' style='clear: right'></div>");
      Assert (Near (Panel (4, 5, 6, 2).Y, 50.0) and then Near (Panel (4, 5, 6, 2).X, 500.0),
              "floats that clear their side stack");

      Load ("<p>firstword <span style='float: left; width: 30px; height: 10px;"
            & " background: rgb(1, 2, 3)'></span>secondword</p>");
      Assert (Panel (1, 2, 3).Y >= 15.0, "a float met mid-line goes below the line:"
              & Panel (1, 2, 3).Y'Image);

      Load ("<p style='margin-top: 30px'>nomargin</p>"
            & "<div class='l' style='margin: 10px'></div><p style='margin-top: 20px'>margined</p>");
      Assert (Near (Panel (1, 2, 3).X, 10.0), "a float's margins push it in:"
              & Panel (1, 2, 3).X'Image);
      Assert (Text ("margined").X >= 120.0, "and the lines beside it start after them:"
              & Text ("margined").X'Image);

      Load ("<div class='l' style='position: relative; left: 15px; top: 5px'></div>");
      Assert (Near (Panel (1, 2, 3).X, 15.0) and then Near (Panel (1, 2, 3).Y, 5.0),
              "a relatively positioned float moves by its offset:"
              & Panel (1, 2, 3).X'Image & Panel (1, 2, 3).Y'Image);

      Load ("<div class='l'></div><hr style='clear: left; margin: 0'><p>afterrule</p>");
      Assert (Text ("afterrule").Y >= 50.0, "an hr clears");

      Load ("<div style='position: absolute; left: 0; top: 0; width: 300px'>"
            & "<div class='l'></div><div class='b' style='height: 20px'></div></div>");
      Assert (Panel_Index (1, 2, 3) > Panel_Index (7, 8, 9),
              "a float paints above a later block inside an absolute too");

      --  The line after a tall one starts beside the float there, not
      --  beside one only the tall line's height would reach.
      Load ("<div class='l' style='height: 70px'></div>"
            & "<div style='float: left; clear: left; width: 200px; height: 10px'></div>"
            & "<p><svg width='50' height='50'><rect width='50' height='50'/></svg>"
            & Words (60) & "</p>");
      declare
         Second_Start : Adi.Core.Pixel_Type := Adi.Core.Pixel_Type'Last;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item)
                 and then It.Geometry.Y > 45.0 and then It.Geometry.Y < 68.0
               then
                  Second_Start := Adi.Core.Pixel_Type'Min (Second_Start, It.Geometry.X);
               end if;
            end;
         end loop;
         Assert (Second_Start < 110.0, "the second line starts beside the first float:"
                 & Second_Start'Image);
      end;

      --  A line breaks at the space before an element that does not
      --  wrap, and not at the spaces inside it.
      Load ("<p style='width: 200px'>alpha beta gamma"
            & " <span style='white-space: nowrap'>nowrapone nowraptwo</span></p>");
      Assert (Text ("nowrapone").Y > Text ("alpha").Y,
              "the unwrapped element moves to the next line");
      Assert (Near (Text ("nowraptwo").Y, Text ("nowrapone").Y),
              "whole");
      Assert (Text ("nowrapone").X < 1.0, "to its start:" & Text ("nowrapone").X'Image);
      Load ("<pre style='width: 100px; white-space: pre'>foo <span>   prestaysonthislinefarpastitsend</span></pre>");
      Assert (Near (Text ("prestays").Y, Text ("foo").Y),
              "preformatted text does not wrap at its own spaces");
      Load ("<p style='width: 120px; white-space: pre-wrap; margin: 0'>first   second   third   fourth</p>");
      Assert (Text ("fourth").Y > Text ("third").Y and then Text ("third").Y > Text ("first").Y - 0.1
                and then Text ("first").X < 1.0 and then Text ("fourth").X < 1.0
                and then Text ("first").Width <= 120.02 and then Text ("fourth").Width <= 120.02,
              "pre-wrap text breaks at its spaces:" & Text ("fourth").Y'Image);
      Load ("<div style='float: left; white-space: pre-wrap; background: rgb(1, 2, 3)'>aa bb</div>");
      Assert (Near (Text ("aa bb").Width, Panel (1, 2, 3).Width), "and is as wide as its line where there is room");
      declare
         HT : constant Character := ASCII.HT;
         LF : constant Character := ASCII.LF;
      begin
         Load ("<pre style='margin: 0 0 0 30px'>" & HT & "one" & LF & "ii" & HT & "two" & LF & HT & HT & "three" & LF
               & "jj        kk" & LF & "jjkk</pre>");
         Assert (Near (Text ("one").X - 30.0, Text ("jj  ").Width - Text ("jjkk").Width)
                   and then Near (Text ("two").X, Text ("one").X)
                   and then Near (Text ("three").X - 30.0, 2.0 * (Text ("one").X - 30.0)),
                 "tabs reach the next multiple of eight spaces:" & Text ("one").X'Image
                 & Text ("two").X'Image & Text ("three").X'Image);
      end;
      --  What hangs at the end of a line that wraps (CSS Text 3, 4.1.3),
      --  in lines of ten characters, C wide.
      declare
         HT : constant Character := ASCII.HT;
         LF : constant Character := ASCII.LF;
         C, Line : Adi.Core.Pixel_Type;

         procedure Lay (Content : String; Style : String := "") is
         begin
            Load ("<div style='font-family: monospace; white-space: pre-wrap; width:"
                  & Adi.Core.Pixel_Type'Image (10.0 * C + 1.0) & "px; background: rgb(7, 8, 9); " & Style
                  & "'>" & Content & "</div>");
         end Lay;

         procedure At_Place (What, Word : String; Column, Row : Adi.Core.Pixel_Type) is
         begin
            Assert (abs (Text (Word).X - Column * C) < 1.1
                      and then abs (Text (Word).Y - Row * Line) < 1.1,
                    What & ":" & Text (Word).X'Image & Text (Word).Y'Image);
         end At_Place;
      begin
         Load ("<pre style='font-family: monospace; margin: 0'>aaaaaaaaaa" & LF & "b</pre>");
         C := Text ("aaaa").Width / 10.0;
         Line := Text ("b").Y - Text ("aaaa").Y;

         Lay ("aaaa bbb      cc", "text-align: right");
         At_Place ("spaces at a wrapped line's end are not aligned", "aaaa", 2.0, 0.0);
         At_Place ("nor kept on the next", "cc", 8.0, 1.0);
         Lay ("aaaa  " & LF & "bb", "text-align: right");
         At_Place ("those that fit before a newline are", "aaaa", 4.0, 0.0);
         Lay ("aaaa        " & LF & "bb", "text-align: right");
         At_Place ("those past the line are not", "aaaa", 0.0, 0.0);

         Lay ("<i style='background: rgb(1, 2, 3)'>aaaaaaa      </i>bb");
         Assert (abs (Panel (1, 2, 3).Width - 13.0 * C) < 1.1,
                 "an inline background covers what hangs:" & Panel (1, 2, 3).Width'Image);
         At_Place ("after which the line is full", "bb", 0.0, 1.0);
         Lay ("aaaaaaaaaa<i>   </i>bb");
         At_Place ("spaces starting an element hang too", "bb", 0.0, 1.0);
         Lay ("aaaaaaaaaaaa<i>   </i>bb");
         At_Place ("where the line is over full already", "bb", 0.0, 1.0);
         Lay ("aaaaaaaaaa" & HT & HT & "bb");
         At_Place ("and tabs", "bb", 0.0, 1.0);
         Lay ("aaa <span style='white-space: pre'>ccccccccc</span>");
         At_Place ("a line breaks after them before text that does not wrap", "ccc", 0.0, 1.0);
         Lay ("<span style='white-space: normal'>qrs </span> <i>tuvwxyzab cd</i>");
         At_Place ("a collapsed space before preserved ones makes no line", "tuv", 0.0, 1.0);

         Lay ("              x", "margin-top: 20px");
         Assert (abs (Text ("x").Y - Panel (7, 8, 9).Y - Line) < 1.1
                   and then abs (Panel (7, 8, 9).Height - 2.0 * Line) < 1.1
                   and then abs (Panel (7, 8, 9).Y - 20.0) < 1.1,
                 "spaces alone make a line, below its margin:" & Text ("x").Y'Image
                 & Panel (7, 8, 9).Y'Image & Panel (7, 8, 9).Height'Image);

         Lay ("<span style='float: left; height: 5px; width:" & Adi.Core.Pixel_Type'Image (6.0 * C)
              & "px'></span>aaaaaa bb");
         Assert (abs (Text ("aaaaaa").X) < 1.1 and then abs (Text ("aaaaaa").Y - Text ("bb").Y) < 0.1
                   and then Text ("aaaaaa").Y > 4.0,
                 "what does not fit beside a float is measured below it:" & Text ("bb").X'Image
                 & Text ("bb").Y'Image);
         Lay ("<span style='float: left; height: 5px; width:" & Adi.Core.Pixel_Type'Image (6.0 * C)
              & "px'></span><b style='padding-left: 8px'>aaaaaa</b> bb");
         Assert (abs (Text ("aaaaaa").X - 8.0) < 1.1 and then Text ("aaaaaa").Y > 4.0,
                 "with the box it starts:" & Text ("aaaaaa").X'Image & Text ("aaaaaa").Y'Image);

         Load ("<pre style='margin: 0; font-family: monospace'>ab<b style='font-size: 2em'>" & HT & "cd</b></pre>");
         Assert (abs (Text ("cd").X - 8.0 * C) < 1.1,
                 "tab stops are the block's:" & Text ("cd").X'Image);
         Load ("<pre>" & Ada.Strings.Fixed."*" (1_000, HT) & "x</pre>");
         Assert (Adi.Widget.Item_Count (+W) < 10,
                 "tabs in a row share an item:" & Adi.Widget.Item_Count (+W)'Image);
      end;
      Load ("<div style='white-space: nowrap; width: 100px'>"
            & "<svg width='10' height='10'><rect width='10' height='10'/></svg>"
            & " afterimagenowrapwordfarpasttheend</div>");
      Assert (Text ("afterimage").Y < 15.0, "nor nowrap text after an image");

      --  A size, padding or gap whose calc() comes out negative is zero.
      Load ("<div style='width: calc(10px - 40px); height: calc(10px - 40px); padding: 10px;"
            & " background: rgb(4, 5, 6)'></div>"
            & "<div style='width: 50px; height: 10px; padding: calc(10px - 40px);"
            & " background: rgb(7, 8, 9)'></div>"
            & "<div style='display: flex; gap: calc(10px - 40px)'><div style='width: 50px'></div>"
            & "<div style='width: 50px; height: 10px; background: rgb(1, 2, 3)'></div></div>");
      Assert (Near (Panel (4, 5, 6).Width, 20.0) and then Near (Panel (4, 5, 6).Height, 20.0),
              "a negative calc() size leaves the padding:"
              & Panel (4, 5, 6).Width'Image & Panel (4, 5, 6).Height'Image);
      Assert (Near (Panel (7, 8, 9).Width, 50.0) and then Near (Panel (7, 8, 9).Height, 10.0),
              "a negative calc() padding is none:" & Panel (7, 8, 9).Width'Image);
      Assert (Near (Panel (1, 2, 3).X, 50.0),
              "nor does a negative calc() gap overlap items:" & Panel (1, 2, 3).X'Image);
      Load ("<div style='display: flex; width: 300px; height: 10px'>"
            & "<div style='flex: 1 1 calc(10px - 40px); background: rgb(4, 5, 6)'></div>"
            & "<div style='flex: 1 1 0px; background: rgb(7, 8, 9)'></div></div>");
      Assert (Near (Panel (4, 5, 6).Width, 150.0) and then Near (Panel (7, 8, 9).Width, 150.0),
              "a negative calc() flex basis grows as 0 does:"
              & Panel (4, 5, 6).Width'Image & Panel (7, 8, 9).Width'Image);

      --  calc() in a document: a width of the containing block less a
      --  length, a float beside it sized the same way.
      Load ("<div class='b' style='width: calc(100% - 100px); height: 10px'></div>"
            & "<div class='l' style='width: max(10%, 2em)'></div>");
      Assert (Near (Panel (7, 8, 9).Width, 500.0), "width: calc(100% - 100px) is 500:"
              & Panel (7, 8, 9).Width'Image);
      Assert (Near (Panel (1, 2, 3).Width, 60.0), "max(10%, 2em) is 60:"
              & Panel (1, 2, 3).Width'Image);
      New_Line;
   end Test_Floats;

   procedure Test_Pseudo_Elements is
      use type Adi.Core.Pixel_Type;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      procedure Load (CSS, Body_HTML : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }"
               & CSS & "</style>" & Body_HTML);
         Adi.Widget.Build_Items (+W);
      end Load;

      function Text (Needle : String) return Adi.Core.Rectangle is
        (if Find_Text_Item_Index (W, Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
         else Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry);

      function Count (Needle : String) return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item)
                 and then Ada.Strings.Fixed.Index (To_String (It.Text_Content), Needle) > 0
               then
                  N := N + 1;
               end if;
            end;
         end loop;
         return N;
      end Count;

      function Panel (R, G, B : Natural) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (0.0, 0.0, 0.0, 0.0);
      end Panel;
   begin
      Put_Line ("Test: ::before and ::after");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Load (".m::before { content: 'beforetext '; } .m::after { content: ' aftertext'; }",
            "<p class='m'>middletext</p>");
      Assert (Text ("beforetext").X >= 0.0 and then Text ("middletext").X > Text ("beforetext").X
              and then Text ("aftertext").X > Text ("middletext").X,
              "::before comes before the content and ::after after it");
      Adi.Widget.Build_Items (+W);
      Assert (Count ("beforetext") = 1, "a second layout makes it once");

      Load (".m:before { content: ""escaped\2192"" ""joined""; }", "<p class='m'>x</p>");
      Assert (Count ("escaped" & Character'Val (16#E2#) & Character'Val (16#86#)
                     & Character'Val (16#92#) & "joined") = 1,
              "escapes decode to UTF-8, and strings join; the old one-colon form reads");

      Load (".n::before { content: none; } .o::before { content: normal; } .p::before { color: red; }",
            "<p class='n o p'>alone</p>");
      Assert (Text ("alone").X < 1.0, "none, normal or no content make no box");

      Load (".f { float: left; width: 100px; height: 50px; background: rgb(1, 2, 3); }"
            & " .c::before { content: ''; display: block; clear: both; }",
            "<div class='f'></div><div class='c'>clearedtext</div>");
      Assert (Text ("clearedtext").Y >= 50.0 and then Text ("clearedtext").X < 1.0,
              "an empty ::before that clears puts what follows below the float:"
              & Text ("clearedtext").Y'Image);

      Load (".m::before { content: 'gen'; } b:first-child { display: block; background: rgb(4, 5, 6); }",
            "<p class='m'><b>bold</b></p>");
      Assert (Panel (4, 5, 6).Width > 0.0, "selectors do not see it: the b is still a first child");

      Load (".x::after { content: 'flexafter'; } .x { display: flex; }",
            "<div class='x'><span>flexfirst</span></div>");
      Assert (Text ("flexafter").X > Text ("flexfirst").X
              and then abs (Text ("flexafter").Y - Text ("flexfirst").Y) < 1.0,
              "in a flex container it is an item");

      Load (".m::before { content: 'weak'; } p.m::before { content: 'strong' !important; }"
            & " #i.m::before { content: 'loses'; }",
            "<p class='m' id='i'>t</p>");
      Assert (Count ("strong") = 1 and then Count ("loses") = 0 and then Count ("weak") = 0,
              "the cascade decides its content, !important included");

      --  Rules found by attribute, and through the ancestor filter.
      Load ("[data-k] { display: block; background: rgb(4, 5, 6); height: 5px; }"
            & " [data-v='X']::before { content: 'attrgen'; }"
            & " .outer .deep span::after { content: 'deepgen'; }"
            & " #top > p .leaf::after { content: 'childgen'; }"
            & " .absent span::after { content: 'nevergen'; }",
            "<div DATA-K='1' data-v='X'></div>"
            & "<div class='outer'><div><div class='deep'><p><span>s</span></p></div></div></div>"
            & "<div id='top'><p><b class='leaf'>l</b></p></div>");
      Assert (Panel (4, 5, 6).Height > 0.0, "a rule filed by attribute name matches it in any case");
      Assert (Count ("attrgen") = 1, "and so does a pseudo-element one");
      Assert (Count ("deepgen") = 1 and then Count ("childgen") = 1,
              "descendant and child rules pass the ancestor filter");
      Assert (Count ("nevergen") = 0, "one whose ancestors are missing does not");

      --  In a table, whose cells are measured and laid out from their
      --  row's node.
      Load ("td::before { content: 'cellbefore'; } td p::after { content: 'cellafter'; }",
            "<table><tr><td><p>cellword</p></td><td>other</td></tr></table>");
      Assert (Count ("cellbefore") = 2 and then Count ("cellafter") = 1,
              "a table's cells have theirs");
      New_Line;
   end Test_Pseudo_Elements;

   --  A box's max-width caps what it asks of a measure; it is not what
   --  it asks (CSS Sizing 3 5.2, CSS 2.1 10.3.5 and 10.3.7).
   --  One image that arrives late, among many that never do.
   Nested_Owner : Adi.Image.Image_Owner;
   Nested_Ready : Boolean := False;

   function Nested_Asset
     (Self : Adi.Widget.Html_View.Html_View_Handle;
      URI  : String) return Adi.Widget.Html_View.Asset_Result
   is
      pragma Unreferenced (Self);
   begin
      return (if Nested_Ready and then URI = "late.svg"
              then (State => Adi.Widget.Html_View.Available, Image => Adi.Image.To_Handle (Nested_Owner))
              else (State => Adi.Widget.Html_View.Pending));
   end Nested_Asset;

   --  A measurement kept of an item stands for laying the item out
   --  again inside a later measurement, and is kept by the width and the
   --  percentage base it was made at: what an item measures as is what
   --  it lays out as.
   procedure Test_Kept_Measurements is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      procedure Load (Body_HTML : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; font-size: 16px; line-height: 20px; } ol { margin: 0; }</style>"
               & Body_HTML);
         Adi.Widget.Build_Items (+W);
      end Load;

      --  The first panel of background R, G, B; with Lowest, the bottom
      --  of the lowest such panel in Height.
      function Panel (R, G, B : Natural; Lowest : Boolean := False) return Adi.Core.Rectangle is
         Found : Adi.Core.Rectangle := (0.0, 0.0, -1.0, 0.0);
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  if not Lowest then
                     return It.Geometry;
                  end if;
                  Found.Height := Adi.Core.Pixel_Type'Max
                    (Found.Height, It.Geometry.Y + It.Geometry.Height);
               end if;
            end;
         end loop;
         return Found;
      end Panel;

      function Text (Needle : String) return Adi.Core.Rectangle is
        (if Find_Text_Item_Index (W, Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
         else Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry);

      Raised : constant String :=
        "<span style='font-size: 32px; line-height: 40px'>Big</span> "
        & "<span style='display: inline-flex'><span style='padding-top: 48px'>x</span><span>y</span></span>"
        & " tail";
      Item, Block, Tail_In_Item, Tail_In_Block : Adi.Core.Rectangle;
   begin
      Put_Line ("Test: kept measurements");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 800.0));

      --  An inline-flex whose first item is padded raises its line: the
      --  flex item measures its line by the baseline its nested items
      --  give, as a block lays it out.
      Load ("<div style='display: flex'><div style='width: 300px; background: rgb(1, 2, 3)'>"
            & Raised & "</div></div>");
      Item := Panel (1, 2, 3);
      Tail_In_Item := Text ("tail");
      Load ("<div style='width: 300px; background: rgb(1, 2, 3)'>" & Raised & "</div>");
      Block := Panel (1, 2, 3);
      Tail_In_Block := Text ("tail");
      Assert (Item.Height > 60.0, "the padded item raises the line:" & Item.Height'Image);
      Assert (Nearly_Equal (Item.Height, Block.Height, 0.01)
              and then Nearly_Equal (Tail_In_Item.Y, Tail_In_Block.Y, 0.01),
              "the flex item measures its line as a block lays it out:" & Item.Height'Image
              & Block.Height'Image);

      --  Floats numbered by the list around them, measured inside the
      --  flex item's measurement: laying one out counts in the
      --  numbering there too, so each is as wide as its marker, as in a
      --  block.
      declare
         List   : Unbounded_String := To_Unbounded_String ("<ol style='list-style-position: inside; padding: 0'>");
         Floats : array (1 .. 2) of Adi.Widget.Items_List.Vector;
      begin
         for I in 1 .. 12 loop
            Append (List, "<li style='float: left; background: rgb(7, 8, 9)'>fish</li>");
         end loop;
         Append (List, "</ol>");
         for Pass in Floats'Range loop
            Load ((if Pass = 1 then "<div style='display: flex'>" else "<div>")
                  & "<div style='width: 160px; overflow: hidden; background: rgb(4, 5, 6)'>" & To_String (List)
                  & "</div></div>");
            for I in 1 .. Adi.Widget.Item_Count (+W) loop
               declare
                  It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
               begin
                  if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                    and then It.Has_Style_Override
                    and then Adi.CSS_Styles."="
                      (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (7, 8, 9))
                  then
                     Floats (Pass).Append (It);
                  end if;
               end;
            end loop;
            if Pass = 1 then
               Item := Panel (4, 5, 6);
            end if;
         end loop;
         Block := Panel (4, 5, 6);
         Assert (Natural (Floats (1).Length) = 12 and then Natural (Floats (2).Length) = 12,
                 "twelve floats each way");
         Assert ((for all I in 1 .. Natural'Min (12, Natural (Floats (1).Length)) =>
                    I <= Natural (Floats (2).Length)
                    and then Adi.Core."=" (Floats (1) (I).Geometry, Floats (2) (I).Geometry)),
                 "the floats in the flex item lay out as in a block");
         Assert (Nearly_Equal (Item.Height, Block.Height, 0.01) and then Block.Height > 60.0,
                 "and the item is as tall:" & Item.Height'Image & Block.Height'Image);
      end;

      --  An item measured at no percentage base inside its container's
      --  measurement, and at its container's width once that is laid
      --  out, lays out as in a container of that width.
      declare
         Words : constant String :=
           "<div style='display: flex; background: rgb(10, 11, 12)'>"
           & "<div style='padding-left: 25%'>some words here and more</div></div>";
         Some_In_Item, More_In_Item : Adi.Core.Rectangle;

         --  P in CSS, to ten-thousandths.
         function Px (P : Adi.Core.Pixel_Type) return String is
            Whole : constant Natural := Natural (Adi.Core.Pixel_Type'Floor (P));
            Frac  : constant Natural :=
              Natural (Adi.Core.Pixel_Type'Rounding ((P - Adi.Core.Pixel_Type (Whole)) * 10_000.0));
            F     : constant String := Ada.Strings.Fixed.Trim (Natural'Image (10_000 + Frac), Ada.Strings.Left);
         begin
            return Ada.Strings.Fixed.Trim (Natural'Image (Whole), Ada.Strings.Left) & "." & F (F'Last - 3 .. F'Last)
              & "px";
         end Px;
      begin
         Load ("<div style='display: flex; width: 300px'>" & Words & "</div>");
         Item := Panel (10, 11, 12);
         Some_In_Item := Text ("some");
         More_In_Item := Text ("more");
         Load ("<div style='width: " & Px (Item.Width) & "'>" & Words & "</div>");
         Assert (Nearly_Equal (Panel (10, 11, 12).Width, Item.Width, 0.01)
                 and then Nearly_Equal (Text ("some").X, Some_In_Item.X, 0.01)
                 and then Nearly_Equal (Text ("more").X, More_In_Item.X, 0.01)
                 and then Nearly_Equal (Text ("more").Y, More_In_Item.Y, 0.01),
                 "the item lays out as at that width");
         Assert (Some_In_Item.X > 0.5, "its padding is a share of that width:" & Some_In_Item.X'Image);
      end;

      --  Images not loaded yet, deep in nested flex items: each
      --  measurement notes those it lays out and the measurements it
      --  takes, so the work stays linear; once one image arrives, every
      --  measurement holding it, however deep, goes.
      declare
         Q      : constant Character := '"';
         Levels : constant := 40;
         Page   : Unbounded_String;
         Late   : Adi.Widget.Items_List.Vector;
         Same   : Boolean;
         Fresh  : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
      begin
         Append (Page, Levels * "<div style='display: flex'>a ");
         for I in 1 .. 300 loop
            Append (Page, "<img src='never" & I'Image & ".svg' width='4' height='4'>");
         end loop;
         Append (Page, "<img src='late.svg'> end");
         Append (Page, Levels * "</div>");
         Nested_Owner := Adi.Image.Load_SVG_From_String
           ("<svg xmlns=" & Q & "http://www.w3.org/2000/svg" & Q
            & " width=" & Q & "120" & Q & " height=" & Q & "90" & Q & ">"
            & "<rect width=" & Q & "120" & Q & " height=" & Q & "90" & Q & "/></svg>");
         Nested_Ready := False;
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (W, Nested_Asset'Unrestricted_Access);
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         declare
            S : constant Adi.Widget.Html_View.Html_Statistics := Adi.Widget.Html_View.Statistics (W);
            Units : constant Natural := Natural
              (Adi.Widget.Html_View.Testing.Layout_Units (W, Adi.Widget.Html_View.Testing.Layout_Share)
               + Adi.Widget.Html_View.Testing.Layout_Units (W, Adi.Widget.Html_View.Testing.Float_Share) / 1024);
         begin
            Assert (not Adi.Widget.Html_View.Testing.Counts_Work or else Units <= 24 * S.Nodes,
                    "images not loaded yet keep the work linear:" & Units'Image
                    & " for" & S.Nodes'Image & " nodes");
         end;
         Nested_Ready := True;
         Adi.Widget.Html_View.Assets_Changed (W);
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Html_View.Testing.Kept_Trial_Count (W) > 0, "measurements are kept");
         for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (W) loop
            Late.Append (Adi.Widget.Html_View.Testing.Document_Item (W, I));
         end loop;

         Adi.Widget.Set_Geometry (+Fresh, (X => 0.0, Y => 0.0, Width => 600.0, Height => 800.0));
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (Fresh, Nested_Asset'Unrestricted_Access);
         Adi.Widget.Html_View.Set_HTML (Fresh, To_String (Page));
         Adi.Widget.Build_Items (+Fresh);
         Same := Adi.Widget.Html_View.Testing.Document_Item_Count (Fresh) = Natural (Late.Length);
         for I in 1 .. (if Same then Natural (Late.Length) else 0) loop
            Same := Same and then Adi.Core."="
              (Adi.Widget.Html_View.Testing.Document_Item (Fresh, I).Geometry, Late (I).Geometry);
         end loop;
         Assert (Same, "the arrived image lays out as in a view that had it from the start");
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (W, null);
         Adi.Image.Release (Nested_Owner);
      end;
      New_Line;
   end Test_Kept_Measurements;

   --  A measurement is kept for the context it was made in: what the
   --  content's percentage heights are of is part of it.
   procedure Test_Measurement_Contexts is
      Q : constant Character := '"';

      --  The first panel of background R, G, B in V's last layout.
      function Panel
        (V : Adi.Widget.Html_View.Html_View_Handle; R, G, B : Natural) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Html_View.Testing.Document_Item_Count (V) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Html_View.Testing.Document_Item (V, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (0.0, 0.0, -1.0, -1.0);
      end Panel;
   begin
      Put_Line ("Test: measurements and their contexts");

      --  An image arriving in an absolutely positioned box's containing
      --  block makes the box taller, and the percentage heights inside
      --  it with it: the flex item there whose width follows its height
      --  is measured again, not taken as measured under the old height.
      declare
         Page : constant String :=
           "<style>body { margin: 0 }</style>"
           & "<div style='position: relative; width: 400px'>"
           & "<img src='late.svg' style='display: block'>"
           & "<div style='position: absolute; top: 0; bottom: 0; left: 0; width: 300px; display: flex'>"
           & "<div style='height: 100%; background: rgb(4, 5, 6)'>"
           & "<svg viewBox='0 0 10 10' style='display: block; height: 100%'></svg></div></div>"
           & "<div style='height: 40px'></div></div>";
         V     : constant Adi.Widget.Html_View.Html_View_Handle := Adi.Widget.Html_View.Create_Handle;
         Fresh : constant Adi.Widget.Html_View.Html_View_Handle := Adi.Widget.Html_View.Create_Handle;
         Before, After, Expected : Adi.Core.Rectangle;
      begin
         Nested_Owner := Adi.Image.Load_SVG_From_String
           ("<svg xmlns=" & Q & "http://www.w3.org/2000/svg" & Q
            & " width=" & Q & "120" & Q & " height=" & Q & "90" & Q & ">"
            & "<rect width=" & Q & "120" & Q & " height=" & Q & "90" & Q & "/></svg>");
         Nested_Ready := False;
         Adi.Widget.Set_Geometry (+V, (X => 0.0, Y => 0.0, Width => 600.0, Height => 800.0));
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (V, Nested_Asset'Unrestricted_Access);
         Adi.Widget.Html_View.Set_HTML (V, Page);
         Adi.Widget.Build_Items (+V);
         Before := Panel (V, 4, 5, 6);
         Nested_Ready := True;
         Adi.Widget.Html_View.Assets_Changed (V);
         Adi.Widget.Build_Items (+V);
         After := Panel (V, 4, 5, 6);
         Adi.Widget.Set_Geometry (+Fresh, (X => 0.0, Y => 0.0, Width => 600.0, Height => 800.0));
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (Fresh, Nested_Asset'Unrestricted_Access);
         Adi.Widget.Html_View.Set_HTML (Fresh, Page);
         Adi.Widget.Build_Items (+Fresh);
         Expected := Panel (Fresh, 4, 5, 6);
         Assert (Nearly_Equal (Before.Width, 40.0, 0.01) and then Nearly_Equal (Before.Height, 40.0, 0.01),
                 "the item is as wide as the box is tall:" & Before.Width'Image & Before.Height'Image);
         Assert (Nearly_Equal (Expected.Width, 130.0, 0.01)
                 and then Nearly_Equal (Expected.Height, 130.0, 0.01),
                 "with the image, the box is taller:" & Expected.Width'Image & Expected.Height'Image);
         Assert (Adi.Core."=" (After, Expected),
                 "the arrived image lays the item out as in a view that had it from the start:"
                 & After.Width'Image & After.Height'Image);
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (V, null);
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (Fresh, null);
         Adi.Image.Release (Nested_Owner);
         Nested_Ready := False;
      end;
      New_Line;
   end Test_Measurement_Contexts;

   --  Where grid and flex put an item that holds 40 by 10 (CSS Grid
   --  10, CSS Box Alignment 3): boxes Chromium gives, but for the auto
   --  margins that overflow, which CSS Grid 10.2 decides.
   procedure Test_Grid_Alignment is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      --  An item of a container 300 wide, Before it another; Image: an
      --  svg four times as wide as high.
      procedure Check
        (Container, Item : String; X, Y, Width, Height : Adi.Core.Pixel_Type; Before : String := "";
         Image : Boolean := False)
      is
         Box : Adi.Core.Rectangle := (-1.0, -1.0, 0.0, 0.0);
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; }</style><div style='width: 300px; " & Container & "'>"
               & Before & (if Image then "<svg viewBox='0 0 40 10'" else "<div")
               & " style='background: rgb(1, 2, 3); " & Item
               & (if Image then "'></svg></div>"
                  else "'><div style='width: 40px; height: 10px'></div></div></div>"));
         Adi.Widget.Build_Items (+W);
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (1, 2, 3))
               then
                  Box := It.Geometry;
               end if;
            end;
         end loop;
         Assert (abs (Box.X - X) < 0.5 and then abs (Box.Y - Y) < 0.5
                 and then abs (Box.Width - Width) < 0.5 and then abs (Box.Height - Height) < 0.5,
                 Container & " / " & Item & ":" & Box'Image);
      end Check;

      Cell   : constant String :=
        "display: grid; grid-template-columns: 100px; grid-template-rows: 50px; ";
      Tracks : constant String :=
        "display: grid; grid-template-columns: 60px 60px; grid-template-rows: 20px; ";
      First  : constant String := "<div></div>";
   begin
      Put_Line ("Test: grid alignment");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 800.0, Height => 600.0));

      Check (Tracks & "justify-content: end", "", 240.0, 0.0, 60.0, 20.0, First);
      Check (Tracks & "justify-content: space-between", "", 240.0, 0.0, 60.0, 20.0, First);
      Check (Tracks & "justify-content: space-around; direction: rtl", "",
             45.0, 0.0, 60.0, 20.0, First);
      Check (Tracks & "justify-content: left; direction: rtl", "",
             0.0, 0.0, 60.0, 20.0, First);
      Check ("display: flex; justify-content: left; flex-direction: row-reverse", "",
             0.0, 0.0, 40.0, 10.0);
      Check (Tracks & "justify-content: space-between", "grid-column: span 2",
             0.0, 0.0, 300.0, 20.0);
      Check (Tracks & "height: 100px; align-content: center", "", 0.0, 40.0, 60.0, 20.0);
      Check ("display: grid; grid-template-columns: 200px 200px; justify-content: center", "",
             150.0, 0.0, 200.0, 10.0, First);
      --  Collapsed tracks take no share, with a gap or without.
      Check ("display: grid; grid-template-columns: repeat(auto-fit, 60px); "
             & "justify-content: space-evenly", "", 180.0, 0.0, 60.0, 10.0, First);
      Check ("display: grid; grid-template-columns: repeat(auto-fit, 60px); column-gap: 15px; "
             & "justify-content: space-between", "", 240.0, 0.0, 60.0, 10.0, First);

      Check (Cell, "", 0.0, 0.0, 100.0, 50.0);
      Check (Cell & "place-items: end center", "", 30.0, 40.0, 40.0, 10.0);
      Check (Cell & "place-items: center", "place-self: stretch", 0.0, 0.0, 100.0, 50.0);
      Check (Cell, "", 0.0, 0.0, 100.0, 25.0, Image => True);
      Check (Cell, "place-self: stretch", 0.0, 0.0, 100.0, 50.0, Image => True);
      Check (Cell, "margin: 5px 10px; place-self: end", 50.0, 35.0, 40.0, 10.0);
      Check (Cell, "margin: auto", 30.0, 20.0, 40.0, 10.0);
      Check (Cell, "margin-left: auto; justify-self: start", 60.0, 0.0, 40.0, 50.0);
      Check (Cell, "margin: 0 auto; width: 140px; justify-self: center", -20.0, 0.0, 140.0, 50.0);
      Check ("display: grid; grid-template-columns: 0px; grid-template-rows: 0px",
             "width: 50%; height: 50%; place-self: center", 0.0, 0.0, 0.0, 0.0);
      Check (Cell & "direction: rtl", "margin-left: auto", 260.0, 0.0, 40.0, 50.0);
      Check (Cell & "direction: rtl", "justify-self: left", 200.0, 0.0, 40.0, 50.0);
      Check (Cell & "direction: rtl", "direction: ltr; justify-self: self-start",
             200.0, 0.0, 40.0, 50.0);
      Check ("display: grid; grid-template-rows: minmax(auto, 0px)", "align-self: start",
             0.0, 0.0, 300.0, 10.0);

      Check ("display: flex; flex-wrap: wrap-reverse; height: 50px", "align-self: self-start",
             0.0, 0.0, 40.0, 10.0);
      Check ("display: flex; flex-direction: column; direction: rtl",
             "direction: ltr; align-self: self-start", 0.0, 0.0, 40.0, 10.0);
      Check ("display: flex; flex-direction: column; align-items: self-end", "direction: rtl",
             0.0, 0.0, 40.0, 10.0);
      Check ("display: flex; flex-direction: column; direction: rtl; position: relative",
             "position: absolute; direction: ltr; align-self: self-start", 0.0, 0.0, 40.0, 10.0);
      New_Line;
   end Test_Grid_Alignment;

   procedure Test_Max_Width_Measures_Content is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      procedure Load (CSS, Body_HTML : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }"
               & " .cap { max-width: 448px; }" & CSS & "</style>" & Body_HTML);
         Adi.Widget.Build_Items (+W);
      end Load;

      function Panel (R, G, B : Natural) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (0.0, 0.0, -1.0, 0.0);
      end Panel;

      function Text (Needle : String) return Adi.Core.Rectangle is
        (if Find_Text_Item_Index (W, Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
         else Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry);

      --  Wider than the text, narrower than the cap.
      function Fits (G : Adi.Core.Rectangle; Want : Adi.Core.Pixel_Type) return Boolean is
        (G.Width >= Want - 1.0 and then G.Width <= Want + 1.0);
   begin
      Put_Line ("Test: max-width caps a measure");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 800.0, Height => 600.0));

      Load (".f { display: flex; } .i { background: rgb(1, 2, 3); }",
            "<div class='f'><div class='i'><div class='cap'>xxword</div></div><div>nextitem</div></div>");
      Assert (Fits (Panel (1, 2, 3), Text ("xxword").Width),
              "a flex item holding a max-width box is as wide as its text:"
              & Panel (1, 2, 3).Width'Image);
      Assert (abs (Text ("nextitem").X - Text ("xxword").Width) < 1.0,
              "and the next item follows it:" & Text ("nextitem").X'Image);

      Load (".l { float: left; background: rgb(1, 2, 3); }",
            "<div class='l'><div class='cap'>floatword</div></div>");
      Assert (Fits (Panel (1, 2, 3), Text ("floatword").Width),
              "so is a float:" & Panel (1, 2, 3).Width'Image);

      Load (".p { position: relative; } .a { position: absolute; top: 0; left: 0;"
            & " background: rgb(1, 2, 3); }",
            "<div class='p'><div class='a'><div class='cap'>absword</div></div></div>");
      Assert (Fits (Panel (1, 2, 3), Text ("absword").Width),
              "an absolutely positioned box of auto width:" & Panel (1, 2, 3).Width'Image);

      Load ("table { border-spacing: 0; } td { padding: 0; } .c { background: rgb(1, 2, 3); }",
            "<table><tr><td class='c'><div class='cap'>cellword</div></td><td>other</td></tr></table>");
      Assert (Fits (Panel (1, 2, 3), Text ("cellword").Width),
              "a table cell:" & Panel (1, 2, 3).Width'Image);

      Load (".g { display: grid; grid-template-columns: min-content max-content; }"
            & " .i { background: rgb(1, 2, 3); } .j { background: rgb(4, 5, 6); }",
            "<div class='g'><div class='i'><div class='cap'>aaaa bb</div></div>"
            & "<div class='j'><div class='cap'>widecell</div></div></div>");
      Assert (Fits (Panel (1, 2, 3), Text ("aaaa").Width),
              "a min-content column holds its narrowest content:" & Panel (1, 2, 3).Width'Image);
      Assert (Fits (Panel (4, 5, 6), Text ("widecell").Width),
              "a max-content column its widest:" & Panel (4, 5, 6).Width'Image);

      Load (".f { display: flex; } .i { background: rgb(1, 2, 3); } .n { max-width: 100px; }",
            "<div class='f'><div class='i'><div class='n'>one two three four five six seven</div></div></div>");
      Assert (Panel (1, 2, 3).Width <= 100.5 and then Panel (1, 2, 3).Width > 80.0,
              "content wider than the cap wraps at it, and asks no more:" & Panel (1, 2, 3).Width'Image);

      Load (".f { display: flex; } .i { background: rgb(1, 2, 3); } .m { min-width: 120px; }",
            "<div class='f'><div class='i'><div class='m'>yy</div></div></div>");
      Assert (Fits (Panel (1, 2, 3), 120.0),
              "a min-width is what it asks at least:" & Panel (1, 2, 3).Width'Image);

      --  A 300px image no line can break.
      Load (".f { display: flex; } .i { background: rgb(1, 2, 3); } .n { max-width: 100px; }",
            "<div class='f'><div class='i'><div class='n'><img width='300' height='10'></div></div></div>");
      Assert (Fits (Panel (1, 2, 3), 100.0),
              "content that cannot shrink to the cap still asks only the cap:" & Panel (1, 2, 3).Width'Image);

      Load (".g { display: grid; grid-template-columns: min-content 1fr; } .i { background: rgb(1, 2, 3); }"
            & " .n { max-width: 100px; }",
            "<div class='g'><div class='i'><div class='n'><img width='300' height='10'></div></div><div>x</div></div>");
      Assert (Fits (Panel (1, 2, 3), 100.0),
              "and so does its min-content:" & Panel (1, 2, 3).Width'Image);

      Load (".f { display: flex; } .i { background: rgb(1, 2, 3); } .n { max-width: 100px; min-width: 150px; }",
            "<div class='f'><div class='i'><div class='n'><img width='300' height='10'></div></div></div>");
      Assert (Fits (Panel (1, 2, 3), 150.0),
              "a min-width over the cap wins:" & Panel (1, 2, 3).Width'Image);

      Load ("table { border-spacing: 0; } td { padding: 0; } .c { background: rgb(1, 2, 3); }"
            & " .n { max-width: 100px; }",
            "<table><tr><td class='c'><div class='n'><img width='300' height='10'></div></td></tr></table>");
      Assert (Fits (Panel (1, 2, 3), 100.0),
              "a table cell sees the capped contribution too:" & Panel (1, 2, 3).Width'Image);

      Load (".f { display: flex; } .i { background: rgb(1, 2, 3); }",
            "<div class='f'><div class='i'><div style='width: 0; margin-right: 100px'></div></div></div>");
      Assert (Fits (Panel (1, 2, 3), 100.0),
              "a zero width still asks for its margin:" & Panel (1, 2, 3).Width'Image);

      Load (".f { display: flex; } .i { background: rgb(1, 2, 3); }",
            "<div class='f'><div class='i'><div style='max-width: 0; margin-right: 100px'>xx</div></div></div>");
      Assert (Fits (Panel (1, 2, 3), 100.0),
              "and a zero max-width caps its content at nothing:" & Panel (1, 2, 3).Width'Image);

      Load (".f { display: flex; } .i { background: rgb(1, 2, 3); } .s { width: 300px; max-width: 200px; }",
            "<div class='f'><div class='i'><div class='s'>zz</div></div></div>");
      Assert (Fits (Panel (1, 2, 3), 200.0),
              "a declared width asks for itself, capped:" & Panel (1, 2, 3).Width'Image);
      New_Line;
   end Test_Max_Width_Measures_Content;

   --  An img or svg of a block-level display is a block-level replaced
   --  box (CSS 2.1 9.2.1, 10.3.4).
   procedure Test_Block_Images is
      use type Adi.Widget.Item_Kind;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      procedure Load (CSS, Body_HTML : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }"
               & CSS & "</style>" & Body_HTML);
         Adi.Widget.Build_Items (+W);
      end Load;

      --  The Nth image item.
      function Image (Nth : Positive) return Adi.Core.Rectangle is
         Seen : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget.Get_Item (+W, I).Kind = Adi.Widget.Image_Item then
               Seen := Seen + 1;
               if Seen = Nth then
                  return Adi.Widget.Get_Item (+W, I).Geometry;
               end if;
            end if;
         end loop;
         return (-1.0, -1.0, 0.0, 0.0);
      end Image;

      function Panel (R, G, B : Natural) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if It.Kind = Adi.Widget.Panel_Item
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (0.0, 0.0, -1.0, 0.0);
      end Panel;

      function Text (Needle : String) return Adi.Core.Rectangle is
        (if Find_Text_Item_Index (W, Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
         else Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry);

      function Near (A, B : Adi.Core.Pixel_Type) return Boolean is (abs (A - B) < 1.0);

      Clicked : Unbounded_String;

      procedure On_Click (Self : Adi.Widget.Html_View.Html_View_Handle; Href : String) is
         pragma Unreferenced (Self);
      begin
         Clicked := To_Unbounded_String (Href);
      end On_Click;
   begin
      Put_Line ("Test: block-level images");
      Adi.Widget.Html_View.Connect_Link_Click (W, On_Click'Unrestricted_Access);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Load (".f { display: flex; } .l { background: rgb(1, 2, 3); } .l img { display: block; margin: 0 auto; }",
            "<div class='f'><span class='l'><img width='140' height='20'><img width='100' height='12'></span>"
            & "<span>besidelogo</span></div>");
      Assert (Near (Image (1).Y, 0.0) and then Near (Image (2).Y, 20.0),
              "two block images stack, with no line box between them:" & Image (2).Y'Image);
      Assert (Near (Image (2).X, 20.0), "auto margins centre the narrower one:" & Image (2).X'Image);
      Assert (Near (Panel (1, 2, 3).Width, 140.0) and then Near (Panel (1, 2, 3).Height, 32.0),
              "the item measures the wider, not their sum:" & Panel (1, 2, 3).Width'Image);
      Assert (Near (Text ("besidelogo").X, 140.0), "and the next item follows it");

      Load ("img { display: block; margin: 8px auto; }",
            "<p>beforeimg <img width='64' height='32'> afterimg</p>");
      Assert (Image (1).Y >= Text ("beforeimg").Y + Text ("beforeimg").Height + 8.0 - 0.5
              and then Near (Image (1).X, 268.0),
              "in an inline context it breaks the line and centres:" & Image (1).X'Image & Image (1).Y'Image);
      Assert (Near (Text ("afterimg").Y, Image (1).Y + 32.0 + 8.0) and then Near (Text ("afterimg").X, 0.0),
              "what follows starts a line below its bottom margin:" & Text ("afterimg").Y'Image);

      Load (".b { background: rgb(1, 2, 3); } img { display: flex; margin-left: auto; }",
            "<div class='b'><img width='48' height='16'></div>");
      Assert (Near (Image (1).X, 552.0) and then Near (Panel (1, 2, 3).Height, 16.0),
              "display: flex is block-level too, and margin-left: auto pushes it right:"
              & Image (1).X'Image & Panel (1, 2, 3).Height'Image);

      Load (".b { background: rgb(1, 2, 3); } svg { display: block; margin: 0 auto; }",
            "<div class='b'><svg width='40' height='20'><rect width='40' height='20'/></svg></div>");
      Assert (Near (Image (1).X, 280.0) and then Near (Panel (1, 2, 3).Height, 20.0),
              "so is an svg:" & Image (1).X'Image & Panel (1, 2, 3).Height'Image);

      Load (".l { float: left; width: 60px; height: 60px; }",
            "<div class='l'></div><img width='80' height='20' style='display: block'>");
      Assert (Near (Image (1).X, 60.0), "it does not overlap a float:" & Image (1).X'Image);

      Load ("", "<p><a href='#blockimg'><img width='32' height='32' style='display: block'></a></p>");
      Adi.Widget.On_Mouse_Down
        (+W, X => 16.0, Y => 16.0, Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up (+W, X => 16.0, Y => 16.0, Button => Adi.Core.Left_Button);
      Assert (To_String (Clicked) = "#blockimg", "a link holding one is followed from it");

      Load ("", "<p>inlineimg <img width='64' height='32'> afterimg</p>");
      Assert (Image (1).X >= Text ("inlineimg").X + Text ("inlineimg").Width - 0.5
              and then Text ("afterimg").X >= Image (1).X + 64.0 - 0.5
              and then Near (Text ("afterimg").Y, Text ("inlineimg").Y)
              and then Near
                (Image (1).Y + 32.0,
                 Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "inlineimg")).Geometry.Y + 15.36),
              "an inline one stands on the baseline of the text around it:"
              & Image (1).X'Image & Image (1).Y'Image & Text ("afterimg").X'Image & Text ("afterimg").Y'Image);
      New_Line;
   end Test_Block_Images;

   --  mask-image paints an element's background through an image's alpha.
   procedure Test_Masks is
      use type Adi.Core.Pixel_Type;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Icon : Adi.Image.Image_Owner :=
        Adi.Image.Load_SVG_From_String
          ("<svg xmlns='http://www.w3.org/2000/svg' width='20' height='20'>"
           & "<rect width='20' height='20'/></svg>");
      Serve : Boolean := True;

      function Loader
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         URI  : String) return Adi.Widget.Html_View.Asset_Result
      is
         pragma Unreferenced (Self);
      begin
         return (if Serve and then URI = "icon.svg"
                 then (State => Adi.Widget.Html_View.Available, Image => Adi.Image.To_Handle (Icon))
                 else (State => Adi.Widget.Html_View.Pending));
      end Loader;

      --  The item painted in rgb(9, 8, 7), an image's tint or a panel's
      --  background; Kind says which was found.
      function Painted (Image : Boolean) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if It.Has_Style_Override then
                  if Image
                    and then Adi.Widget."=" (It.Kind, Adi.Widget.Image_Item)
                    and then Adi.CSS_Styles."=" (Ref (It.Style_Override).Color, Adi.CSS_Styles.RGB (9, 8, 7))
                  then
                     return It.Geometry;
                  elsif not Image
                    and then Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                    and then Adi.CSS_Styles."="
                      (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (9, 8, 7))
                  then
                     return It.Geometry;
                  end if;
               end if;
            end;
         end loop;
         return (0.0, 0.0, -1.0, 0.0);
      end Painted;

      function Near (A, B : Adi.Core.Pixel_Type) return Boolean is (abs (A - B) < 1.0);

      Page : constant String :=
        "<style>body { margin: 0; } .i { width: 40px; height: 30px; background-color: rgb(9, 8, 7);"
        & " mask-image: url(icon.svg); mask-size: 10px; mask-position: center; }</style>"
        & "<div class='i'></div>";
   begin
      Put_Line ("Test: mask-image");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Html_View.Set_On_Load_Asset_Result (W, Loader'Unrestricted_Access);
      Adi.Widget.Html_View.Set_HTML (W, Page);
      Adi.Widget.Build_Items (+W);
      declare
         G : constant Adi.Core.Rectangle := Painted (Image => True);
      begin
         Assert (Near (G.X, 15.0) and then Near (G.Y, 10.0)
                 and then Near (G.Width, 10.0) and then Near (G.Height, 10.0),
                 "the image is drawn mask-size big at mask-position, in the background color:"
                 & G.X'Image & G.Y'Image & G.Width'Image & G.Height'Image);
         Assert (Painted (Image => False).Width < 0.0, "and the box paints no color of its own");
      end;

      Serve := False;
      Adi.Widget.Html_View.Set_HTML (W, Page & " ");
      Adi.Widget.Build_Items (+W);
      Assert (Painted (Image => True).Width < 0.0 and then Painted (Image => False).Width < 0.0,
              "an image not loaded yet paints nothing");
      Assert (Adi.Widget.Html_View.Testing.Image_Cache_Count (W) = 0,
              "and is not kept, so it is asked for again");
      Serve := True;

      --  A huge mask-size: the silhouette is made within the SVG caps.
      declare
         procedure Huge (Size : String) is
            Found  : Boolean := False;
            Sw, Sh : Adi.Core.Pixel_Type := 0.0;
         begin
            Adi.Widget.Html_View.Set_HTML
              (W, "<style>body { margin: 0; } .i { width: 40px; height: 30px; background-color: rgb(9, 8, 7);"
                  & " mask-image: url(icon.svg); mask-size: " & Size & "; }</style><div class='i'></div>");
            Adi.Widget.Build_Items (+W);
            for I in 1 .. Adi.Widget.Item_Count (+W) loop
               declare
                  It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
               begin
                  if Adi.Widget."=" (It.Kind, Adi.Widget.Image_Item) then
                     Found := True;
                     Adi.Image.Get_Size (It.Image_Source, Sw, Sh);
                  end if;
               end;
            end loop;
            Assert (Found, "mask-size: " & Size & " lays out and draws");
            Assert (Sw <= Adi.Core.Pixel_Type (Adi.Image.Max_SVG_Side)
                    and then Sh <= Adi.Core.Pixel_Type (Adi.Image.Max_SVG_Side)
                    and then Sw * Sh <= Adi.Core.Pixel_Type (Adi.Image.Max_SVG_Pixels),
                    "its silhouette is within the SVG caps:" & Sw'Image & Sh'Image);
         end Huge;
      begin
         Huge ("1e9px");
         Huge ("1e12px");
         Huge ("1e30px 10px");
      end;

      --  Masks of a thousand pixels a side, more than the budget holds
      --  together: the view keeps as many as fit and draws the rest bare.
      declare
         Page : Unbounded_String := To_Unbounded_String
           ("<style>body { margin: 0; } div { width: 10px; height: 10px; background-color: rgb(9, 8, 7);"
            & " mask-image: url(icon.svg); }");
      begin
         for K in 1 .. 40 loop
            Append (Page, " .m" & K'Image (2 .. K'Image'Last) & " { mask-size:" & Natural'Image (1_000 + K) & "px; }");
         end loop;
         Append (Page, "</style>");
         for K in 1 .. 40 loop
            Append (Page, "<div class='m" & K'Image (2 .. K'Image'Last) & "'></div>");
         end loop;
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Html_View.Testing.Mask_Pixel_Count (W) <= 32 * 2 ** 20
                 and then Adi.Widget.Html_View.Testing.Derived_Image_Count (W) in 20 .. 39,
                 "mask silhouettes stop at the pixel budget:"
                 & Adi.Widget.Html_View.Testing.Derived_Image_Count (W)'Image
                 & Adi.Widget.Html_View.Testing.Mask_Pixel_Count (W)'Image);
      end;

      --  A mask sized by its box, at a new size each layout: those no
      --  layout uses any more go past the derived-image cap.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } .i { height: 4px; background-color: rgb(9, 8, 7);"
            & " mask-image: url(icon.svg); mask-size: 100% 100%; }</style><div class='i'></div>");
      for K in 1 .. 600 loop
         Adi.Widget.Set_Geometry
           (+W, (X => 0.0, Y => 0.0, Width => Adi.Core.Pixel_Type (10 + K), Height => 400.0));
         Adi.Widget.Build_Items (+W);
      end loop;
      Assert (Painted (Image => True).Width > 600.0, "the last size is drawn");
      Assert (Adi.Widget.Html_View.Testing.Derived_Image_Count (W) <= 512,
              "and the derived images stay within their cap:"
              & Adi.Widget.Html_View.Testing.Derived_Image_Count (W)'Image);

      --  Inline SVGs, all different, in one layout: the view makes no
      --  more than it may hold, and parses no more source than a layout
      --  may.
      declare
         Page : Unbounded_String;
      begin
         for K in 1 .. 600 loop
            Append (Page, "<svg width='4' height='4'><rect width='4' height='" & K'Image & "'/></svg>");
         end loop;
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Html_View.Testing.Derived_Image_Count (W) = 512,
                 "a layout derives 512 images at most:"
                 & Adi.Widget.Html_View.Testing.Derived_Image_Count (W)'Image);
      end;
      declare
         Pad  : constant Unbounded_String := 2 ** 20 * ' ';
         Page : Unbounded_String;
      begin
         for K in 1 .. 12 loop
            Append (Page, "<svg width='4' height='4'><rect width='4' height='" & K'Image & "'/>");
            Append (Page, Pad);
            Append (Page, "</svg>");
         end loop;
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Html_View.Testing.Derived_Image_Count (W) in 1 .. 8,
                 "and parses 8 MiB of inline SVG at most:"
                 & Adi.Widget.Html_View.Testing.Derived_Image_Count (W)'Image);
      end;

      --  Distinct sources the loader has nothing for keep nothing.
      declare
         Page : Unbounded_String;
      begin
         for K in 1 .. 2_000 loop
            Append (Page, "<img src='missing" & K'Image (2 .. K'Image'Last) & ".png'>");
         end loop;
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Html_View.Testing.Image_Cache_Count (W) = 0,
                 "missing images are not kept:"
                 & Adi.Widget.Html_View.Testing.Image_Cache_Count (W)'Image);
      end;
      Adi.Image.Release (Icon);
   end Test_Masks;

   procedure Test_Custom_Properties is
      use type Adi.Core.Pixel_Type;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      --  The page is built on the heap: a test's CSS may be a megabyte.
      procedure Load (CSS, Body_HTML : String) is
         Page : Unbounded_String := To_Unbounded_String
           ("<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }"
            & " .box { height: 5px; }");
      begin
         Append (Page, CSS);
         Append (Page, "</style>");
         Append (Page, Body_HTML);
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
      end Load;

      function Panel (R, G, B : Natural) return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (0.0, 0.0, -1.0, 0.0);
      end Panel;

      function Near (A, B : Adi.Core.Pixel_Type) return Boolean is (abs (A - B) < 1.0);
   begin
      Put_Line ("Test: custom properties");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      --  :has(), through the view's own document.
      Load (".box { height: 10px; } .box:has(> b) { background: rgb(4, 5, 6); }"
            & " .box:has(+ .later) { background: rgb(7, 8, 9); }"
            & " body:has(.none) { background: rgb(1, 1, 1); }",
            "<div class='box'><b>x</b></div><div class='box'></div><p class='later'>y</p>");
      Assert (Panel (4, 5, 6).Width > 0.0 and then Panel (7, 8, 9).Width > 0.0
              and then Panel (4, 5, 6).Y < Panel (7, 8, 9).Y,
              ":has() matches by children and later siblings");
      Assert (Panel (1, 1, 1).Width < 0.0, "and not by what is absent");

      Load (":root { --paint: rgb(1, 2, 3); } .a { background: var(--paint); }",
            "<div class='a box'></div>");
      Assert (Panel (1, 2, 3).Width > 0.0, "a :root property reaches every element");

      Load (".outer { --w: 120px; } .w { width: var(--w); background: rgb(4, 5, 6); }"
            & " .narrow { --w: 50px; } .n { width: var(--w); background: rgb(7, 8, 9); }",
            "<div class='outer'><div><div class='w box'></div></div>"
            & "<div class='narrow'><div class='n box'></div></div></div>");
      Assert (Near (Panel (4, 5, 6).Width, 120.0), "an ancestor's property is inherited:"
              & Panel (4, 5, 6).Width'Image);
      Assert (Near (Panel (7, 8, 9).Width, 50.0), "and a nearer one overrides it");

      Load (".p { --w: 64px; } .k { width: var(--w); background: rgb(2, 4, 6); }"
            & " .s { --w: 24px; width: var(--w); background: rgb(3, 5, 7); }"
            & " .k2 { width: var(--w); background: rgb(8, 6, 4); }",
            "<div class='p'><div class='k box'></div><div class='s box'></div>"
            & "<div class='k2 box'></div></div>");
      Assert (Near (Panel (2, 4, 6).Width, 64.0), "a child declaring none reads its parent's:"
              & Panel (2, 4, 6).Width'Image);
      Assert (Near (Panel (3, 5, 7).Width, 24.0), "a sibling reads its own");
      Assert (Near (Panel (8, 6, 4).Width, 64.0), "and the next one its parent's again");

      Load (".w { width: var(--w); background: rgb(4, 5, 6); }",
            "<div style='--w: 70px'><div class='w box'></div></div>");
      Assert (Near (Panel (4, 5, 6).Width, 70.0), "a style attribute declares one");

      Load (".w { width: var(--missing, 33px); background: rgb(4, 5, 6); }"
            & " .c { --a: var(--b); --b: var(--a); width: var(--a, 44px); background: rgb(7, 8, 9); }",
            "<div class='w box'></div><div class='c box'></div>");
      Assert (Near (Panel (4, 5, 6).Width, 33.0), "a missing one takes the fallback");
      Assert (Near (Panel (7, 8, 9).Width, 44.0), "so does one in a cycle");

      Load (".w { --x: 10px; --y: calc(var(--x) * 3); width: var(--y); background: rgb(4, 5, 6); }",
            "<div class='w box'></div>");
      Assert (Near (Panel (4, 5, 6).Width, 30.0), "a value names another, calc() and all:"
              & Panel (4, 5, 6).Width'Image);

      Load (".w { --w: 90px; width: 20px; width: var(--nope); background: rgb(4, 5, 6); }"
            & " .s { --w: 80px; width: var(--w) !important; background: rgb(7, 8, 9); }",
            "<div class='w box'></div><div class='s box' style='width: 10px'></div>");
      Assert (Near (Panel (4, 5, 6).Width, 600.0),
              "one that does not settle is unset, not the width before it:"
              & Panel (4, 5, 6).Width'Image);
      Assert (Near (Panel (7, 8, 9).Width, 80.0), "!important holds with a var()");

      --  An image's max-width, and what a percentage one asks of a flex
      --  item's minimum.
      Load (".n { width: 100px; } svg { max-width: 100%; height: auto; }"
            & " .f { display: flex; } .i { flex: 1; background: rgb(4, 5, 6); }",
            "<div class='n'><svg width='400' height='200'><rect width='400' height='200'/></svg></div>"
            & "<div class='f'><div class='i box'><svg width='2000' height='10'>"
            & "<rect width='2000' height='10'/></svg></div></div>");
      declare
         First : constant Natural := Find_First_Image_Item_Index (W);
         G     : constant Adi.Core.Rectangle :=
           (if First = 0 then (0.0, 0.0, 0.0, 0.0) else Adi.Widget.Get_Item (+W, First).Geometry);
      begin
         Assert (Near (G.Width, 100.0) and then Near (G.Height, 50.0),
                 "max-width caps an image, keeping its ratio:" & G.Width'Image & G.Height'Image);
      end;
      Assert (Panel (4, 5, 6).Width <= 600.5,
              "a wide image does not widen the flex item it sits in:" & Panel (4, 5, 6).Width'Image);

      Load (".o { --x: 70px; width: var(--x); width: 15px; background: rgb(4, 5, 6); }"
            & " .r { --c: red; width: 20px; width: var(--c); background: rgb(7, 8, 9); }",
            "<div class='o box'></div><div class='r box'></div>");
      Assert (Near (Panel (4, 5, 6).Width, 15.0),
              "the last declaration of a property wins, var() or not:" & Panel (4, 5, 6).Width'Image);
      Assert (Near (Panel (7, 8, 9).Width, 20.0),
              "one that reads as nothing once replaced is dropped, as one Adi cannot read:"
              & Panel (7, 8, 9).Width'Image);

      Load (".w { --a: var(--missing); --b: var(--a, 55px); --z: var(--a, 66px);"
            & " width: var(--b); background: rgb(4, 5, 6); }"
            & " .p { --a: 11px; } .q { --a: var(--a-self-cycle); --a-self-cycle: var(--a);"
            & " width: var(--a); background: rgb(7, 8, 9); }",
            "<div class='w box'></div><div class='p'><div class='q box'></div></div>");
      Assert (Near (Panel (4, 5, 6).Width, 55.0),
              "an invalid property makes another fall back, whatever order they hash in:"
              & Panel (4, 5, 6).Width'Image);
      Assert (Near (Panel (7, 8, 9).Width, 11.0),
              "and one in a cycle keeps its parent's value:" & Panel (7, 8, 9).Width'Image);

      Load (".m::before { --c: 'ownvar'; content: var(--c); }", "<p class='m'>x</p>");
      Assert (Find_Text_Item_Index (W, "ownvar") > 0, "a pseudo-element declares its own");

      Load ("svg { max-width: 100px; height: 300px; }",
            "<svg width='400' height='200'><rect width='400' height='200'/></svg>");
      declare
         First : constant Natural := Find_First_Image_Item_Index (W);
         G     : constant Adi.Core.Rectangle :=
           (if First = 0 then (0.0, 0.0, 0.0, 0.0) else Adi.Widget.Get_Item (+W, First).Geometry);
      begin
         Assert (Near (G.Width, 100.0) and then Near (G.Height, 300.0),
                 "max-width leaves a declared height alone:" & G.Width'Image & G.Height'Image);
      end;

      Load (".m { --t: 'fromvar'; } .m::before { content: var(--t); }", "<p class='m'>x</p>");
      Assert (Find_Text_Item_Index (W, "fromvar") > 0, "a pseudo-element takes its element's");

      --  Each value names the next twice: 2 ** 35 copies of the last
      --  unless a value's length is capped.
      declare
         function N (K : Positive) return String is ("--a" & K'Image (2 .. K'Image'Last));
         CSS : Unbounded_String := To_Unbounded_String (".e {");
      begin
         for K in 1 .. 34 loop
            Append (CSS, " " & N (K) & ": var(" & N (K + 1) & ") var(" & N (K + 1) & ");");
         end loop;
         Append (CSS, " --a35: 1px; width: var(--a1, 44px); background: rgb(4, 5, 6); }");
         Load (To_String (CSS), "<div class='e box'></div>");
         Assert (Near (Panel (4, 5, 6).Width, 44.0),
                 "a value past the length cap is invalid:" & Panel (4, 5, 6).Width'Image);
      end;

      --  A value exactly Max_Custom_Length long, a length padded with
      --  decimals, is valid: the width takes it (37), not the fallback
      --  (44). One character more is invalid: the fallback. A width that
      --  read neither would be auto, the view's 600.
      declare
         Head : constant String := "calc(37.";
         Tail : constant String := "px)";
         CSS  : Unbounded_String := To_Unbounded_String (".e { --x: " & Head);
      begin
         Append (CSS, (Adi.Widget.Html_View.Testing.Max_Custom_Length - Head'Length - Tail'Length) * '0');
         Append (CSS, Tail & "; --y: var(--x); --z: var(--x)0; }"
                 & " .e .a { width: var(--y, 44px); background: rgb(4, 5, 6); }"
                 & " .e .b { width: var(--z, 44px); background: rgb(7, 8, 9); }");
         Load (To_String (CSS), "<div class='e'><div class='a box'></div><div class='b box'></div></div>");
         Assert (Near (Panel (4, 5, 6).Width, 37.0),
                 "a value at the length cap is valid:" & Panel (4, 5, 6).Width'Image);
         Assert (Near (Panel (7, 8, 9).Width, 44.0),
                 "one past it is invalid:" & Panel (7, 8, 9).Width'Image);
      end;

      --  Chains: each name's value is the next's, the last a length.
      declare
         function Chain (Class : String; Names : Positive; Fallback : String) return String is
            CSS : Unbounded_String := To_Unbounded_String ("." & Class & " {");
            function N (K : Positive) return String is ("--" & Class & K'Image (2 .. K'Image'Last));
         begin
            for K in 1 .. Names - 1 loop
               Append (CSS, " " & N (K) & ": var(" & N (K + 1) & ");");
            end loop;
            Append (CSS, " " & N (Names) & ": 12px; width: var(" & N (1) & Fallback & "); }");
            return To_String (CSS);
         end Chain;
      begin
         Load (Chain ("c", 64, "") & " .c { background: rgb(4, 5, 6); }"
               & Chain ("d", 65, ", 44px") & " .d { background: rgb(7, 8, 9); }",
               "<div class='c box'></div><div class='d box'></div>");
         Assert (Near (Panel (4, 5, 6).Width, 12.0),
                 "a chain of 64 values resolves:" & Panel (4, 5, 6).Width'Image);
         Assert (Near (Panel (7, 8, 9).Width, 44.0),
                 "one of 65 is invalid, whatever order they hash in:" & Panel (7, 8, 9).Width'Image);

         Load (Chain ("c", 5_000, ", 44px") & " .c { background: rgb(4, 5, 6); }",
               "<div class='c box'></div>");
         Assert (Near (Panel (4, 5, 6).Width, 44.0),
                 "so is one of 5,000, without recursing through it:" & Panel (4, 5, 6).Width'Image);
      end;

      declare
         Deep : constant Natural := 70;
         CSS  : Unbounded_String := To_Unbounded_String (".e { --f: ");
      begin
         for K in 1 .. Deep loop
            Append (CSS, "var(--m, ");
         end loop;
         Append (CSS, "7px");
         for K in 1 .. Deep loop
            Append (CSS, ")");
         end loop;
         Append (CSS, "; width: var(--f, 44px); background: rgb(4, 5, 6); }");
         Load (To_String (CSS), "<div class='e box'></div>");
         Assert (Near (Panel (4, 5, 6).Width, 44.0),
                 "and so are fallbacks nested past the depth cap:" & Panel (4, 5, 6).Width'Image);
      end;

      --  A declaration naming a long value many times: replacing stops
      --  at the length cap, and the declaration is unset.
      declare
         Long : constant Unbounded_String := 60_000 * 'x';
         Refs : Unbounded_String;
         Values : Adi.CSS_Parser.Custom_Property_Maps.Map;
         Fits   : Boolean;
      begin
         Values.Include ("--a", Long);
         Values.Include ("--s", To_Unbounded_String ("7px"));
         Assert (Adi.CSS_Parser.Substitute_Vars ("var(--s) var(--s, 1px)", Values, Fits) = "7px 7px"
                 and then Fits, "a short replacement fits");
         Assert (Adi.CSS_Parser.Substitute_Vars ("var(--a)var(--a)", Values, Fits) = ""
                 and then not Fits, "one past Max_Var_Length does not");
         Assert (Adi.CSS_Parser.Substitute_Vars (To_String (Adi.CSS_Parser.Max_Var_Length * 'x'),
                                                 Values, Fits)'Length
                   = Adi.CSS_Parser.Max_Var_Length
                 and then Fits, "text exactly Max_Var_Length long, naming no var(), fits");
         Values.Include ("--l", Adi.CSS_Parser.Max_Var_Length * 'x');
         Assert (Adi.CSS_Parser.Substitute_Vars ("var(--l)", Values, Fits)'Length
                   = Adi.CSS_Parser.Max_Var_Length
                 and then Fits, "a replacement exactly Max_Var_Length long fits");
         Assert (Adi.CSS_Parser.Substitute_Vars ("var(--l)y", Values, Fits) = ""
                 and then not Fits, "one character more does not");
         Assert (Adi.CSS_Parser.Substitute_Vars (To_String (Values ("--l") & "y"), Values, Fits) = ""
                 and then not Fits, "nor does text that long to start with");
         for K in 1 .. 10_000 loop
            Append (Refs, "var(--a)");
         end loop;
         Load (To_String
                 (".w { --a: " & Long & "; --w: 30px; width: 20px; width: " & Refs
                  & "; background: rgb(4, 5, 6); } .v { width: var(--w); background: rgb(7, 8, 9); }"),
               "<div class='w box'><div class='v box'></div></div>");
         Assert (Near (Panel (4, 5, 6).Width, 600.0),
                 "a declaration replaced past the cap is unset:" & Panel (4, 5, 6).Width'Image);
         Assert (Near (Panel (7, 8, 9).Width, 30.0), "and the rest still read");
      end;

      --  Many names each resolving long: the set stops at its byte cap.
      declare
         Long : constant String := To_String (60_000 * 'x');
         CSS  : Unbounded_String := ".w { --a: " & To_Unbounded_String (Long) & ";";
      begin
         for K in 1 .. 30 loop
            Append (CSS, " --b" & K'Image (2 .. K'Image'Last) & ": var(--a);");
         end loop;
         Append (CSS, " background: rgb(4, 5, 6); }");
         Load (To_String (CSS), "<div class='w box'></div>");
         Assert (Adi.Widget.Html_View.Testing.Largest_Custom_Set (W) in 900_000 .. 2 ** 20,
                 "an element's custom properties stop at 1 MiB:"
                 & Adi.Widget.Html_View.Testing.Largest_Custom_Set (W)'Image);
      end;

      --  A big inherited set, and many elements each changing one of
      --  it: the document's sets stop at their total budget, and those
      --  past it share their parent's.
      declare
         Long : constant String := To_String (60_000 * 'x');
         CSS  : Unbounded_String := To_Unbounded_String (":root {");
         Page : Unbounded_String;
      begin
         for K in 1 .. 16 loop
            Append (CSS, " --a" & K'Image (2 .. K'Image'Last) & ": ");
            Append (CSS, Long);
            Append (CSS, ";");
         end loop;
         Append (CSS, " } .w { width: var(--x, 33px); background: rgb(4, 5, 6); }");
         for K in 1 .. 100 loop
            Append (Page, "<div style='--x:" & K'Image & "px'></div>");
         end loop;
         Load (To_String (CSS), To_String (Page) & "<div class='w box'></div>");
         Assert (Adi.Widget.Html_View.Testing.Custom_Total_Bytes (W)
                   <= Adi.Widget.Html_View.Testing.Max_Custom_Total_Bytes
                 and then Adi.Widget.Html_View.Testing.Custom_Total_Bytes (W)
                   > Adi.Widget.Html_View.Testing.Max_Custom_Total_Bytes - 2 * Adi.Widget.Html_View.Testing.Max_Custom_Set_Bytes,
                 "a document's custom-property sets stop at their budget:"
                 & Adi.Widget.Html_View.Testing.Custom_Total_Bytes (W)'Image);
         Assert (Adi.Widget.Html_View.Testing.Custom_Set_Count (W) < 100,
                 "and the elements past it make no set:"
                 & Adi.Widget.Html_View.Testing.Custom_Set_Count (W)'Image);
         Assert (Near (Panel (4, 5, 6).Width, 33.0), "an element of its own still reads");

         --  Each way the sets are reset starts the budget over: the
         --  cascade again makes the sets it made the first time.
         declare
            Sets  : constant Natural := Adi.Widget.Html_View.Testing.Custom_Set_Count (W);
            Total : constant Natural := Adi.Widget.Html_View.Testing.Counted_Custom_Total (W);

            procedure Expect_Again (How : String) is
            begin
               Adi.Widget.Build_Items (+W);
               Assert (Adi.Widget.Html_View.Testing.Custom_Set_Count (W) = Sets
                       and then Adi.Widget.Html_View.Testing.Counted_Custom_Total (W) = Total
                       and then Total = Adi.Widget.Html_View.Testing.Custom_Total_Bytes (W),
                       How & " starts the budget over:"
                       & Adi.Widget.Html_View.Testing.Custom_Set_Count (W)'Image
                       & Adi.Widget.Html_View.Testing.Counted_Custom_Total (W)'Image);
            end Expect_Again;
         begin
            Adi.Widget.Html_View.Set_Default_Stylesheet_String (W, "p { margin: 0; }");
            Expect_Again ("a stylesheet reload");

            Adi.Widget.Html_View.Set_HTML
              (W, "<style>a:hover { color: red; }</style><style>body { margin: 0; } .box { height: 5px; }"
                  & To_String (CSS) & "</style><a href='x'>x</a>" & To_String (Page)
                  & "<div class='w box'></div>");
            Adi.Widget.Build_Items (+W);
            declare
               Sets  : constant Natural := Adi.Widget.Html_View.Testing.Custom_Set_Count (W);
               Total : constant Natural := Adi.Widget.Html_View.Testing.Counted_Custom_Total (W);
            begin
               Adi.Widget.Set_Hovered (+W);
               Adi.Widget.Build_Items (+W);
               Assert (Adi.Widget.Html_View.Testing.Custom_Set_Count (W) = Sets
                       and then Adi.Widget.Html_View.Testing.Counted_Custom_Total (W) = Total,
                       "a hover cascade reset starts the budget over:"
                       & Adi.Widget.Html_View.Testing.Custom_Set_Count (W)'Image
                       & Adi.Widget.Html_View.Testing.Counted_Custom_Total (W)'Image);
               Adi.Widget.Set_Hovered (+W, False);
            end;

            Adi.Widget.Html_View.Set_HTML (W, "<p style='--x: 1px'>a</p><p style='--x: 2px'>b</p>");
            Assert (Adi.Widget.Html_View.Testing.Counted_Custom_Total (W)
                      = Adi.Widget.Html_View.Testing.Initial_Custom_Bytes (W)
                    and then Adi.Widget.Html_View.Testing.Custom_Set_Count (W) = 1,
                    "a new document starts at the initial set:"
                    & Adi.Widget.Html_View.Testing.Counted_Custom_Total (W)'Image);
            Adi.Widget.Build_Items (+W);
            Assert (Adi.Widget.Html_View.Testing.Custom_Set_Count (W) = 3,
                    "and its elements make sets again:"
                    & Adi.Widget.Html_View.Testing.Custom_Set_Count (W)'Image);
            Adi.Widget.Html_View.Set_Default_Stylesheet_String (W, "");
         end;
      end;

      --  An element declaring what it inherits shares its parent's set.
      declare
         Nested : Unbounded_String;
      begin
         for K in 1 .. 200 loop
            Append (Nested, "<div>");
         end loop;
         Append (Nested, "<div class='w box'></div>");
         for K in 1 .. 200 loop
            Append (Nested, "</div>");
         end loop;
         Load (":root { --w: 40px; } * { --z: 1px; --w: 40px; } .w { width: var(--w); background: rgb(4, 5, 6); }",
               To_String (Nested));
         Assert (Near (Panel (4, 5, 6).Width, 40.0), "a redeclared property reads the same");
         Assert (Adi.Widget.Html_View.Testing.Custom_Set_Count (W) <= 3,
                 "and makes no set per element:"
                 & Adi.Widget.Html_View.Testing.Custom_Set_Count (W)'Image);
      end;
      --  Elements whose custom properties come from their rules alone
      --  share a set for each parent's set and rules: 1,000 siblings
      --  declaring one through the same rule, under 50 declared on
      --  every element, hold one set between them; and each reads what
      --  its own parent's set and rules give.
      declare
         Star : Unbounded_String := To_Unbounded_String ("* {");
         Page : Unbounded_String;
      begin
         for K in 1 .. 50 loop
            Append (Star, " --s" & K'Image (2 .. K'Image'Last) & ": " & K'Image & "px;");
         end loop;
         Append (Star, " } .k { --k: 3px; }");
         for K in 1 .. 1_000 loop
            Append (Page, "<i class='k'></i>");
         end loop;
         Load (To_String (Star) & " .w { width: calc(var(--s50) + var(--k)); background: rgb(4, 5, 6); }",
               To_String (Page) & "<div class='k w box'></div>");
         Assert (Near (Panel (4, 5, 6).Width, 53.0), "1,000 siblings read their rules' values:"
                 & Panel (4, 5, 6).Width'Image);
         Assert (Adi.Widget.Html_View.Testing.Custom_Set_Count (W) <= 4,
                 "and hold one set between them:"
                 & Adi.Widget.Html_View.Testing.Custom_Set_Count (W)'Image);

         Page := Null_Unbounded_String;
         for K in 1 .. 100 loop
            Append (Page, "<div class='d'>");
         end loop;
         Append (Page, "<div class='w box'></div><div class='mid'>");
         for K in 1 .. 100 loop
            Append (Page, "<div class='d'>");
         end loop;
         Append (Page, "<div class='v box'></div>");
         for K in 1 .. 201 loop
            Append (Page, "</div>");
         end loop;
         Append (Page, "<div class='u box'></div>");
         Load (To_String (Star) & " .mid { --m: 60px; } .d { --k: 1px; }"
               & " .w { width: calc(var(--m, 9px) + var(--k)); background: rgb(4, 5, 6); }"
               & " .v { width: calc(var(--m, 9px) + var(--k)); background: rgb(7, 8, 9); }"
               & " .u { width: var(--m, 50px); background: rgb(1, 2, 3); }",
               To_String (Page));
         Assert (Near (Panel (4, 5, 6).Width, 10.0) and then Near (Panel (7, 8, 9).Width, 61.0)
                 and then Near (Panel (1, 2, 3).Width, 50.0),
                 "100 deep, a property overridden in the middle of the chain reaches its subtree alone:"
                 & Panel (4, 5, 6).Width'Image & Panel (7, 8, 9).Width'Image & Panel (1, 2, 3).Width'Image);
      end;

      --  The same rules over different parents' sets, different rules
      --  over the same, and the same rules beside a style attribute.
      Load (".a { --x: 10px; } .b { --x: 20px; } .y { --w: var(--x); width: var(--w); }"
            & " .a > .y { background: rgb(4, 5, 6); } .b > .y { background: rgb(7, 8, 9); }",
            "<div class='a'><div class='y box'></div></div><div class='b'><div class='y box'></div></div>");
      Assert (Near (Panel (4, 5, 6).Width, 10.0) and then Near (Panel (7, 8, 9).Width, 20.0),
              "the same rules read each parent's values:"
              & Panel (4, 5, 6).Width'Image & Panel (7, 8, 9).Width'Image);
      Load (".m { --w: 30px; } .n { --w: 40px; } .m, .n { width: var(--w); }"
            & " .m { background: rgb(4, 5, 6); } .n { background: rgb(7, 8, 9); }",
            "<div><div class='m box'></div><div class='n box'></div></div>");
      Assert (Near (Panel (4, 5, 6).Width, 30.0) and then Near (Panel (7, 8, 9).Width, 40.0),
              "different rules over the same parent's set give their own:"
              & Panel (4, 5, 6).Width'Image & Panel (7, 8, 9).Width'Image);
      Load (".y { --x: 1px; width: var(--x); } .p { background: rgb(4, 5, 6); } .q { background: rgb(7, 8, 9); }",
            "<div><div class='y p box' style='--x: 5px'></div><div class='y q box' style='--x: 7px'></div>"
            & "<div class='y box' style='background: rgb(1, 2, 3)'></div></div>");
      Assert (Near (Panel (4, 5, 6).Width, 5.0) and then Near (Panel (7, 8, 9).Width, 7.0)
              and then Near (Panel (1, 2, 3).Width, 1.0),
              "a style attribute's own properties are its element's alone:"
              & Panel (4, 5, 6).Width'Image & Panel (7, 8, 9).Width'Image & Panel (1, 2, 3).Width'Image);

      --  An element's ::before and ::after, from the same parent's set,
      --  each with rules of its own: each reads its own.
      declare
         function Count (Text : String) return Natural is
            N : Natural := 0;
         begin
            for I in 1 .. Adi.Widget.Item_Count (+W) loop
               if To_String (Adi.Widget.Get_Item (+W, I).Text_Content) = Text then
                  N := N + 1;
               end if;
            end loop;
            return N;
         end Count;
      begin
         Load (".e::before { --c: ""B""; content: var(--c, ""-""); }"
               & " .e::after { --c: ""A""; content: var(--c, ""-""); } .f { --c: ""F""; }",
               "<div><p class='e'>x</p><p class='e'>x</p><p class='e'>x</p><p class='e f'>y</p></div>");
         Assert (Count ("B") = 4 and then Count ("A") = 4 and then Count ("-") = 0 and then Count ("F") = 0,
                 "each ::before reads its own value and each ::after its own:" & Count ("B")'Image
                 & Count ("A")'Image & Count ("-")'Image & Count ("F")'Image);
      end;

      --  Values that hang on the pointer follow it, the sets made again
      --  each time the cascades are.
      Load (".h { --w: 30px; } .h:hover { --w: 70px; } .h i { --z: 1px; }"
            & " .t { display: inline-block; height: 5px; width: var(--w); background: rgb(4, 5, 6); }",
            "<p><a href='#h' class='h'>link<i class='t'></i></a></p><p><a href='#g' class='h'>more<i></i></a></p>");
      Adi.Widget.Set_Hovered (+W);
      for Round in 1 .. 2 loop
         declare
            G : constant Adi.Core.Rectangle :=
              Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "link")).Geometry;
         begin
            Adi.Widget.On_Mouse_Move (+W, X => G.X + G.Width / 2.0, Y => G.Y + G.Height / 2.0);
            Adi.Widget.Build_Items (+W);
            Assert (Near (Panel (4, 5, 6).Width, 70.0), "hovered, the box reads its hover value:"
                    & Panel (4, 5, 6).Width'Image);
            Adi.Widget.On_Mouse_Move (+W, X => 599.0, Y => 399.0);
            Adi.Widget.Build_Items (+W);
            Assert (Near (Panel (4, 5, 6).Width, 30.0), "and left, its own again:"
                    & Panel (4, 5, 6).Width'Image);
         end;
      end loop;
      Adi.Widget.Set_Hovered (+W, False);
      New_Line;
   end Test_Custom_Properties;

   --  A table is never narrower than its content's minimum (CSS 2.1
   --  17.5.2.2, CSS Tables 3 3.9.3): width, a percentage, max-width
   --  and the item sizes of flex and grid do not take it below it.
   procedure Test_Table_Min_Width is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Panel_Index (R, G, B : Natural) return Natural is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return I;
               end if;
            end;
         end loop;
         return 0;
      end Panel_Index;

      function Panel (R, G, B : Natural) return Adi.Core.Rectangle is
        (if Panel_Index (R, G, B) = 0 then (0.0, 0.0, 0.0, 0.0)
         else Adi.Widget.Get_Item (+W, Panel_Index (R, G, B)).Geometry);

      function Text (Needle : String) return Adi.Core.Rectangle is
        (if Find_Text_Item_Index (W, Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
         else Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry);

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      Cell : constant String :=
        "<tr><td style='white-space: nowrap'>alphaword omegaword</td></tr>";

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; margin: 0 } td { padding: 0 } "
               & "table { border: 1px solid black; background-color: rgb(1, 2, 3) }</style>"
               & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;

      --  The table's width at its content's minimum: the unbreakable
      --  line and the table's border.
      function Least return Adi.Core.Pixel_Type is
        (Text ("omegaword").X + Text ("omegaword").Width - Text ("alphaword").X + 2.0);

      --  The table's content inside its border.
      procedure Expect_Inside (What : String) is
         P : constant Adi.Core.Rectangle := Panel (1, 2, 3);
      begin
         Expect (What & ": the cell starts inside the border", Text ("alphaword").X, P.X + 1.0);
         Expect (What & ": and ends inside it", Text ("omegaword").X + Text ("omegaword").Width,
                 P.X + P.Width - 1.0);
      end Expect_Inside;
   begin
      Put_Line ("Test: a table's minimum width");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("<table>" & Cell & "</table>");
      declare
         Min_W : constant Adi.Core.Pixel_Type := Least;
      begin
         Assert (Min_W > 100.0 and then Min_W < 300.0, "the line is wider than 100px:" & Min_W'Image);
         Expect ("an auto-width table is its content's", Panel (1, 2, 3).Width, Min_W);

         Load ("<table style='width: 100px'>" & Cell & "</table>");
         Expect ("a declared width below the minimum", Panel (1, 2, 3).Width, Min_W);
         Expect_Inside ("block");

         Load ("<table style='width: 400px'>" & Cell & "</table>");
         Expect ("a declared width above it holds", Panel (1, 2, 3).Width, 400.0);

         Load ("<table style='width: 10%'>" & Cell & "</table>");
         Expect ("a percentage below it", Panel (1, 2, 3).Width, Min_W);
         Load ("<table style='width: 90%'>" & Cell & "</table>");
         Expect ("a percentage above it holds", Panel (1, 2, 3).Width, 540.0);

         Load ("<table style='max-width: 50px'>" & Cell & "</table>");
         Expect ("max-width does not go below it", Panel (1, 2, 3).Width, Min_W);
         Load ("<table style='width: 400px; max-width: 50px'>" & Cell & "</table>");
         Expect ("nor with a width", Panel (1, 2, 3).Width, Min_W);
         Load ("<table style='width: 100px; min-width: 300px'>" & Cell & "</table>");
         Expect ("min-width still raises it", Panel (1, 2, 3).Width, 300.0);

         Load ("<div style='width: 600px'><table style='float: right; width: 100px'>"
               & Cell & "</table></div>");
         Expect ("a float", Panel (1, 2, 3).Width, Min_W);
         Expect ("placed by its used width", Panel (1, 2, 3).X + Panel (1, 2, 3).Width, 600.0);
         Expect_Inside ("float");

         Load ("<div>x <table style='display: inline-table; width: 100px'>" & Cell & "</table> y</div>");
         Expect ("an inline table", Panel (1, 2, 3).Width, Min_W);
         Expect ("its line goes on after it", Text ("y").X,
                 Panel (1, 2, 3).X + Panel (1, 2, 3).Width);
         Expect_Inside ("inline table");

         Load ("<div style='position: relative; width: 600px; height: 50px'>"
               & "<table style='position: absolute; right: 0; top: 0; width: 100px'>"
               & Cell & "</table></div>");
         Expect ("an absolutely positioned table", Panel (1, 2, 3).Width, Min_W);
         Expect ("placed by its used width", Panel (1, 2, 3).X + Panel (1, 2, 3).Width, 600.0);
         Expect_Inside ("absolute");

         Load ("<div style='position: relative; width: 600px; height: 50px'>"
               & "<table style='position: absolute; left: 0; right: 550px'>"
               & Cell & "</table></div>");
         Expect ("nor do its insets narrow it", Panel (1, 2, 3).Width, Min_W);

         Load ("<div style='display: flex; width: 600px'><table style='width: 100px'>"
               & Cell & "</table></div>");
         Expect ("a flex item", Panel (1, 2, 3).Width, Min_W);
         Expect_Inside ("flex item");
         Load ("<div style='display: flex; width: 600px'><table style='flex: 0 1 100px; "
               & "min-width: 0; max-width: 60px'>" & Cell & "</table></div>");
         Expect ("whatever its basis and limits", Panel (1, 2, 3).Width, Min_W);
         Load ("<div style='display: flex; flex-direction: column; width: 600px'>"
               & "<table style='width: 100px'>" & Cell & "</table></div>");
         Expect ("in a column", Panel (1, 2, 3).Width, Min_W);

         Load ("<div style='display: grid; grid-template-columns: 50px'><table style='width: 100px'>"
               & Cell & "</table></div>");
         Expect ("a grid item", Panel (1, 2, 3).Width, Min_W);
         Load ("<div style='display: grid; grid-template-columns: 50px'><table>"
               & Cell & "</table></div>");
         Expect ("stretched in a narrower cell", Panel (1, 2, 3).Width, Min_W);

         Load ("<div style='float: left; background-color: rgb(4, 5, 6)'>"
               & "<table style='width: 100px'>" & Cell & "</table></div>");
         Expect ("a shrink-to-fit box around it holds it", Panel (4, 5, 6).Width, Min_W);

         Load ("<div style='display: table; width: 50px; background-color: rgb(4, 5, 6)'>"
               & "unbreakablewordinadiv</div>");
         Expect ("any box displayed as a table", Panel (4, 5, 6).Width,
                 Text ("unbreakablewordinadiv").Width);
      end;
      New_Line;
   end Test_Table_Min_Width;

   --  border-collapse: collapse (CSS 2.1 17.6.2): no table padding or
   --  spacing, half the outer border inside the table's width, each
   --  shared edge drawn once, and the border it takes chosen as
   --  17.6.2.1 says.
   procedure Test_Border_Collapse is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      package CS renames Adi.CSS_Styles;
      use type CS.Border_Style_Kind;
      use type CS.Border_Style_Value_Kind;
      use type CS.Edge;
      use type CS.Border_Width_Kind;

      function Panel_Index (R, G, B : Natural) return Natural is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then CS."=" (Ref (It.Style_Override).Background_Color, CS.RGB (R, G, B))
               then
                  return I;
               end if;
            end;
         end loop;
         return 0;
      end Panel_Index;

      function Panel (R, G, B : Natural) return Adi.Core.Rectangle is
        (if Panel_Index (R, G, B) = 0 then (0.0, 0.0, 0.0, 0.0)
         else Adi.Widget.Get_Item (+W, Panel_Index (R, G, B)).Geometry);

      function Text (Needle : String) return Adi.Core.Rectangle is
        (if Find_Text_Item_Index (W, Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
         else Line_Item (W, Find_Text_Item_Index (W, Needle)).Geometry);

      function Right (R : Adi.Core.Rectangle) return Adi.Core.Pixel_Type is (R.X + R.Width);

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      --  A drawn edge: a panel bordered on Side alone.
      function Is_Edge (I : Positive; Side : CS.Edge) return Boolean is
         It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
      begin
         if not Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
           or else not It.Has_Style_Override
         then
            return False;
         end if;
         declare
            S : constant CS.Resolved_Style := Ref (It.Style_Override).all;
         begin
            return S.Border_Style.Kind = CS.Per_Edge
              and then S.Border_Width.Kind = CS.Per_Edge
              and then (for all E in CS.Edge =>
                          (E = Side) = (S.Border_Style.Edges (E) /= CS.None_Style
                                        and then Adi.CSS_Calc.Plain_Amount
                                                   (S.Border_Width.Edges (E)) > 0.0));
         end;
      end Is_Edge;

      --  The edges drawn on Side.
      function Edges (Side : CS.Edge) return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Is_Edge (I, Side) then
               N := N + 1;
            end if;
         end loop;
         return N;
      end Edges;

      --  The vertical edge drawn across X, 0 for none.
      function Vertical_At (X : Adi.Core.Pixel_Type) return Natural is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Is_Edge (I, CS.Left) then
               declare
                  G : constant Adi.Core.Rectangle := Adi.Widget.Get_Item (+W, I).Geometry;
               begin
                  if X > G.X and then X < G.X + G.Width then
                     return I;
                  end if;
               end;
            end if;
         end loop;
         return 0;
      end Vertical_At;

      function Style_Of (I : Natural) return CS.Resolved_Style is
        (if I = 0 then (others => <>) else Ref (Adi.Widget.Get_Item (+W, I).Style_Override).all);

      function Left_Kind (I : Natural) return CS.Border_Style_Kind is
        (if I = 0 then CS.None_Style else Style_Of (I).Border_Style.Edges (CS.Left));

      function Left_Color_Is (I : Natural; R, G, B : Natural) return Boolean is
        (I /= 0 and then CS."=" (Style_Of (I).Border_Color.All_Edges, CS.RGB (R, G, B)));

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px; line-height: 1.0; margin: 0 } td { padding: 0 } "
               & "table { border-collapse: collapse; background-color: rgb(9, 9, 9) }</style>"
               & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;
   begin
      Put_Line ("Test: border-collapse");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("<table style='border: 2px solid rgb(1, 2, 3); padding: 10px'>"
            & "<tr><td>aa</td><td>bb</td></tr></table>");
      Expect ("no table padding, half the outer border and the cell's half", Text ("aa").X, 2.0);
      Expect ("cells without borders meet", Text ("bb").X, Right (Text ("aa")));
      Expect ("the table holds half its border each side",
              Panel (9, 9, 9).Width, Text ("aa").Width + Text ("bb").Width + 4.0);
      Expect ("and its height", Panel (9, 9, 9).Height, 16.0 + 4.0);
      Expect ("text below the top border's halves", Text ("aa").Y, 2.0);
      Assert (Edges (CS.Top) = 2 and then Edges (CS.Left) = 2,
              "the outer edges are drawn, the inner one is not:" & Edges (CS.Top)'Image
              & Edges (CS.Left)'Image);
      declare
         Top_Line : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Is_Edge (I, CS.Top) and then Top_Line = 0 then
               Top_Line := I;
            end if;
         end loop;
         Assert (Top_Line /= 0, "a top line is drawn");
         if Top_Line /= 0 then
            declare
               G : constant Adi.Core.Rectangle := Adi.Widget.Get_Item (+W, Top_Line).Geometry;
            begin
               Expect ("the outer line inside the table's top", G.Y, 0.0);
               Expect ("as wide as its border", G.Height, 2.0);
               Expect ("across the whole table, corners too", G.Width, Panel (9, 9, 9).Width);
            end;
         end if;
      end;
      Assert (Panel_Index (9, 9, 9) /= 0
              and then Adi.CSS_Calc.Plain_Amount
                         (Style_Of (Panel_Index (9, 9, 9)).Border_Width.Edges (CS.Top)) = 0.0,
              "the table's own border is not drawn by its box");

      --  A caption is outside its table's box (CSS 2.1 17.4).
      for Model in CS.Border_Collapse_Value loop
         Load ("<table style='border: 4px solid; padding: 3px; overflow: hidden; margin-top: 5px;"
               & (if CS."=" (Model, CS.Separate_Borders) then " border-collapse: separate" else "")
               & "'><caption style='text-align: right'>cap</caption><tr><td>boxed</td></tr></table>");
         declare
            Box : constant Adi.Core.Rectangle := Panel (9, 9, 9);
            In_By : constant Adi.Core.Pixel_Type :=
              (if CS."=" (Model, CS.Separate_Borders) then 7.0 else 4.0);
         begin
            Expect (Model'Image & ": the margin is above the caption", Text ("cap").Y, 5.0);
            Expect (Model'Image & ": the table's box starts below it", Box.Y, 21.0);
            Expect (Model'Image & ": its border and padding inside", Text ("boxed").Y, 21.0 + In_By);
            Expect (Model'Image & ": and ends with its rows", Box.Height, 16.0 + 2.0 * In_By);
            Expect (Model'Image & ": the caption is as wide as the box",
                    Right (Text ("cap")), Right (Box));
         end;
      end loop;

      --  Its clip is around the caption too, absolute boxes in it as well.
      Load ("<table style='border-collapse: separate; position: relative; overflow: hidden;"
            & " border: 4px solid'><caption>cap<div style='position: absolute; top: 0; left: 0;"
            & " width: 33px; height: 10px; background: rgb(8, 8, 8)'></div></caption>"
            & "<tr><td>clipped</td></tr></table>");
      Expect ("an absolute box over the caption", Panel (8, 8, 8).Y, 4.0);
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Has_Clip then
               Expect ("a captioned table's clip, its caption's top", It.Clip.Y, 0.0);
               Expect ("to its box's bottom border edge", It.Clip.Height, 16.0 + 24.0);
            end if;
         end;
      end loop;
      Assert (Adi.Widget.Get_Item (+W, Panel_Index (8, 8, 8)).Has_Clip, "the box is clipped by it");

      Load ("<table style='border-collapse: separate; width: 300px; border: 4px solid; padding: 5px'>"
            & "<caption style='margin-left: 10%; text-align: left'>pct</caption><tr><td>x</td></tr></table>");
      Expect ("a caption's percentage is of the table's border box", Text ("pct").X, 30.0);

      Load ("<table style='border: 4px solid; margin-bottom: 5px; height: 50px; caption-side: bottom'>"
            & "<caption style='margin-top: 3px'>low</caption><caption style='caption-side: top'>high</caption>"
            & "<tr><td>mid</td></tr></table>after");
      Expect ("caption-side: top, over its table's", Text ("high").Y, 0.0);
      Expect ("the box between the captions", Panel (9, 9, 9).Y, 16.0);
      Expect ("as tall as the table's height", Panel (9, 9, 9).Height, 50.0);
      Expect ("caption-side: bottom, inherited, its margin above it", Text ("low").Y, 69.0);
      Expect ("the table's margin below it", Text ("after").Y, 90.0);

      Load ("<table style='border: 1px solid'><tr><td style='white-space: nowrap'>cc</td></tr></table>");
      Expect ("a 1px border: the cell half a pixel in", Panel (9, 9, 9).Width, Text ("cc").Width + 2.0);
      Expect ("its content past the other half", Text ("cc").X, 1.0);

      Load ("<style>td { border: 2px solid rgb(200, 0, 0) }</style>"
            & "<table><tr><td>dd</td><td>ee</td></tr><tr><td>ff</td><td>gg</td></tr></table>");
      Expect ("adjacent borders are not doubled", Text ("ee").X, Right (Text ("dd")) + 2.0);
      Expect ("nor between rows", Text ("ff").Y, Text ("dd").Y + 16.0 + 2.0);
      Assert (Edges (CS.Top) = 3, "one run per horizontal line:" & Edges (CS.Top)'Image);
      Assert (Edges (CS.Left) = 3, "one run per vertical line:" & Edges (CS.Left)'Image);
      Assert (Vertical_At (Right (Text ("dd")) + 1.0) /= 0, "the shared line is drawn once");

      Load ("<table cellspacing='5'><tr><td>hh</td><td>ii</td></tr></table>");
      Expect ("cellspacing is ignored", Text ("hh").X, 0.0);
      Expect ("between cells too", Text ("ii").X, Right (Text ("hh")));

      Load ("<table><tr><td style='border-right: 4px solid'>jj</td>"
            & "<td style='border-left: 2px solid'>kk</td></tr></table>");
      Expect ("the wider border wins", Text ("kk").X, Right (Text ("jj")) + 4.0);

      Load ("<table><tr><td style='border-right: 4px solid'>ll</td>"
            & "<td style='border-left: 2px hidden'>mm</td></tr></table>");
      Expect ("hidden suppresses the edge", Text ("mm").X, Right (Text ("ll")));
      Assert (Edges (CS.Left) = 0, "and nothing is drawn there");

      Load ("<table><tr><td style='border-right: 3px solid'>nn</td>"
            & "<td style='border-left: 3px double'>oo</td></tr></table>");
      Assert (Left_Kind (Vertical_At (Right (Text ("nn")) + 1.5)) = CS.Double,
              "of one width, double beats solid");

      Load ("<table><tr><td style='border-right: 2px dotted'>pp</td>"
            & "<td style='border-left: 2px dashed'>qq</td></tr></table>");
      Assert (Left_Kind (Vertical_At (Right (Text ("pp")) + 1.0)) = CS.Dashed,
              "dashed beats dotted");

      Load ("<table><tr><td style='border-right: 2px solid rgb(7, 7, 7)'>rr</td>"
            & "<td style='border-left: 2px solid rgb(8, 8, 8)'>ss</td></tr></table>");
      Assert (Left_Color_Is (Vertical_At (Right (Text ("rr")) + 1.0), 7, 7, 7),
              "of one style, the left cell wins");
      Load ("<table dir='rtl'><tr><td style='border-left: 2px solid rgb(7, 7, 7)'>tt</td>"
            & "<td style='border-right: 2px solid rgb(8, 8, 8)'>uu</td></tr></table>");
      Assert (Left_Color_Is (Vertical_At (Text ("tt").X - 1.0), 7, 7, 7),
              "in rtl the right cell wins");

      Load ("<table style='border: 2px solid rgb(1, 2, 3)'><tr>"
            & "<td style='border-left: 2px solid rgb(4, 5, 6)'>vv</td></tr></table>");
      Assert (Left_Color_Is (Vertical_At (1.0), 4, 5, 6), "a cell's border beats the table's");
      Load ("<table style='border: 2px solid rgb(1, 2, 3)'><tr style='border: 2px solid rgb(4, 5, 6)'>"
            & "<td>ww</td></tr></table>");
      Assert (Left_Color_Is (Vertical_At (1.0), 4, 5, 6), "a row's beats the table's");
      Load ("<table style='border: 2px solid rgb(1, 2, 3)'><tbody style='border: 2px solid rgb(4, 5, 6)'>"
            & "<tr><td>xx</td></tr></tbody></table>");
      Assert (Left_Color_Is (Vertical_At (1.0), 4, 5, 6), "a row group's beats the table's");
      Load ("<table><tr style='border-bottom: 3px solid'><td style='border-bottom: 1px solid'>"
            & "yy</td></tr><tr><td>zz</td></tr></table>");
      Expect ("a wider row border beats a cell's", Text ("zz").Y, Text ("yy").Y + 16.0 + 3.0);

      Load ("<table><tr><td rowspan='2' style='border: 2px solid'>span</td><td>r1</td></tr>"
            & "<tr><td>r2</td></tr></table>");
      Expect ("a spanning cell centres across both rows", Text ("span").Y,
              1.0 + 1.0 + (32.0 - 2.0 - 16.0) / 2.0);
      Assert (Edges (CS.Top) = 2, "and has no line across it:" & Edges (CS.Top)'Image);

      Load ("<div style='display: table; border-collapse: collapse; padding: 10px; "
            & "border: 2px solid; background-color: rgb(4, 5, 6)'>box</div>");
      Expect ("any box displayed as a table has no padding", Text ("box").X, 2.0);

      Load ("<table style='border-collapse: separate; border: 2px solid; padding: 3px' "
            & "cellspacing='5'><tr><td>sep</td></tr></table>");
      Expect ("separate keeps padding and spacing", Text ("sep").X, 2.0 + 3.0 + 5.0);

      Load ("<table style='width: 100px; border: 2px solid'><tr><td style='white-space: nowrap'>"
            & "a much longer unbreakable line</td></tr></table>");
      Expect ("collapsed, a table's minimum holds its halves", Panel (9, 9, 9).Width,
              Right (Text ("line")) - Text ("a").X + 4.0);

      --  The table's start and end edges are its first row's; a wider
      --  one below spills past its box (CSS 2.1 17.6.2).
      Load ("<table style='border: 2px solid'><tr><td>first</td></tr>"
            & "<tr><td style='border-left: 6px solid'>second</td></tr></table>");
      Expect ("the first row's edge insets the table", Text ("first").X, 2.0);
      Expect ("a wider one below insets its cell", Text ("second").X, 1.0 + 3.0);
      Expect ("and spills out of the table's box", Panel (9, 9, 9).X, 0.0);
      declare
         Spilled : constant Natural := Vertical_At (-1.5);
      begin
         Assert (Spilled /= 0, "the wider edge is drawn past the box");
         if Spilled /= 0 then
            Expect ("centred on the grid's edge",
                    Adi.Widget.Get_Item (+W, Spilled).Geometry.X, 1.0 - 3.0);
         end if;
      end;

      --  inset is ridge and outset groove (CSS 2.1 17.6.3): ridge beats
      --  groove, where inset would lose to outset.
      Load ("<table><tr><td style='border-right: 2px inset'>in</td>"
            & "<td style='border-left: 2px outset'>out</td></tr></table>");
      Assert (Left_Kind (Vertical_At (Right (Text ("in")) + 1.0)) = CS.Ridge,
              "inset is drawn and ranked as ridge");

      Load ("<table style='border: 2px solid rgb(1, 2, 3); width: 100px'></table>");
      Assert (Edges (CS.Top) = 2, "a table of no cells keeps its border:" & Edges (CS.Top)'Image);
      Expect ("as tall as its two halves", Panel (9, 9, 9).Height, 2.0);
      Expect ("at its declared width", Panel (9, 9, 9).Width, 100.0);

      Load ("<table style='width: 204px; border: 2px solid'><tr><td style='width: 50%'>pc</td>"
            & "<td>qc</td></tr></table>");
      Expect ("a percentage is of the width the grid gets", Text ("qc").X, 1.0 + 101.0);
      New_Line;
   end Test_Border_Collapse;

   --  What a hostile document's tables and var()s may hold.
   procedure Test_Table_And_Declaration_Caps is
      use type Adi.Core.Pixel_Type;
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Painted (R, G, B : Natural) return Boolean is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (R, G, B))
               then
                  return True;
               end if;
            end;
         end loop;
         return False;
      end Painted;

      function Rows (Count : Natural) return String is
         Row    : constant String := "<tr></tr>";
         Result : String (1 .. Row'Length * Count);
      begin
         for K in 0 .. Count - 1 loop
            Result (K * Row'Length + 1 .. (K + 1) * Row'Length) := Row;
         end loop;
         return Result;
      end Rows;

      Wide : constant String :=
        "<tr><td colspan=256>a</td><td colspan=256>b</td><td colspan=256>c</td>"
        & "<td style='background: rgb(4, 5, 6)'>d</td></tr>";
   begin
      Put_Line ("Test: table and declaration caps");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } tr { height: 1px; }</style><table>" & Rows (70_000) & "</table>");
      Adi.Widget.Build_Items (+W);
      Assert (Adi.Widget.Measure_Content (+W).Height in 65_536.0 .. 65_537.0,
              "a table lays out 65,536 rows at most:" & Adi.Widget.Measure_Content (+W).Height'Image);

      Adi.Widget.Html_View.Set_HTML (W, "<table>" & Wide & Rows (100) & "</table>");
      Adi.Widget.Build_Items (+W);
      Assert (Painted (4, 5, 6), "a wide row's last cell is drawn in a short table");
      Adi.Widget.Html_View.Set_HTML (W, "<table>" & Wide & Rows (8_192) & "</table>");
      Adi.Widget.Build_Items (+W);
      Assert (not Painted (4, 5, 6), "but not past the grid's cells, in a long one");

      --  Every element reads a value of its own.
      declare
         Page : Unbounded_String :=
           To_Unbounded_String ("<style>body { margin: 0; } div { height: 1px; width: var(--w); }</style>");
      begin
         for K in 1 .. 5_000 loop
            Append (Page, "<div style='--w:" & K'Image & "px'></div>");
         end loop;
         Adi.Widget.Html_View.Set_HTML (W, To_String (Page));
         Adi.Widget.Build_Items (+W);
         Assert (Adi.Widget.Html_View.Testing.Declaration_Cache_Count (W) in 1 .. 4_096,
                 "the declarations read stay within their cap:"
                 & Adi.Widget.Html_View.Testing.Declaration_Cache_Count (W)'Image);
      end;
      New_Line;
   end Test_Table_And_Declaration_Caps;

   procedure Test_Display_Table is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Panel_Width_At (Y_Min : Adi.Core.Pixel_Type; Wide : Boolean) return Adi.Core.Pixel_Type is
         Best : Adi.Core.Pixel_Type := (if Wide then 0.0 else Adi.Core.Pixel_Type'Last);
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item) and then It.Geometry.Y >= Y_Min
                 and then It.Geometry.Height < 100.0
               then
                  Best := (if Wide then Adi.Core.Pixel_Type'Max (Best, It.Geometry.Width)
                           else Adi.Core.Pixel_Type'Min (Best, It.Geometry.Width));
               end if;
            end;
         end loop;
         return Best;
      end Panel_Width_At;
   begin
      Put_Line ("Test: display: table");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; }"
            & " .t { display: table; margin: 0 auto; background: rgb(1, 2, 3); }</style>"
            & "<div class='t'>shortcell</div>");
      Adi.Widget.Build_Items (+W);
      declare
         Text : constant Adi.Core.Rectangle :=
           Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "shortcell")).Geometry;
         Box_W : constant Adi.Core.Pixel_Type := Panel_Width_At (0.0, Wide => False);
      begin
         Assert (Box_W < 200.0, "a div displayed as a table is as wide as its content:" & Box_W'Image);
         Assert (abs ((Text.X + Text.Width / 2.0) - 300.0) < 2.0,
                 "and auto margins centre it:" & Text.X'Image);
      end;

      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; } table { background: rgb(1, 2, 3); }</style>"
            & "<table style='display: block'><tr><td>cellword</td></tr></table>");
      Adi.Widget.Build_Items (+W);
      Assert (Panel_Width_At (0.0, Wide => True) > 590.0,
              "table markup displayed as a block fills its line");
      Assert (Find_Text_Item_Index (W, "cellword") > 0, "and still lays out its cells");

      --  A caption wraps to its table's width rather than widening it:
      --  the figure is as wide as its image.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; }"
            & " figure { display: table; margin: 0; } figcaption { display: table-caption; }</style>"
            & "<figure><svg width='100' height='40'><rect width='100' height='40'/></svg>"
            & "<figcaption>captionstart a long caption that would be far wider than the"
            & " picture it sits under if it set the width captionend</figcaption></figure>");
      Adi.Widget.Build_Items (+W);
      declare
         Last : constant Adi.Core.Rectangle :=
           Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "captionend")).Geometry;
         First : constant Adi.Core.Rectangle :=
           Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "captionstart")).Geometry;
      begin
         Assert (Last.Y > First.Y + 30.0, "the caption wraps over several lines");
         Assert (Last.X + Last.Width <= 140.0, "within about the image's width:" & Last.X'Image);
      end;

      --  So does a table's own caption element.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; }</style>"
            & "<table><caption>capfirst a caption far longer than the single narrow cell of this"
            & " table, which must not set its width caplast</caption>"
            & "<tr><td>cellonly</td></tr></table>");
      Adi.Widget.Build_Items (+W);
      Assert (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "caplast")).Geometry.Y
                > Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "capfirst")).Geometry.Y + 30.0,
              "a caption element wraps to its table's width");

      --  As a flex or grid item, too: the item's sizes are its table
      --  wrapper's, the caption widening it to its narrowest only (CSS
      --  Tables 3, 3.9.3).
      declare
         procedure Check (Container : String) is
         begin
            Adi.Widget.Html_View.Set_HTML
              (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; }"
                  & " figure { display: table; margin: 0; } figcaption { display: table-caption; }</style>"
                  & "<div style='" & Container & "'>"
                  & "<figure><svg width='100' height='40'><rect width='100' height='40'/></svg>"
                  & "<figcaption>captionstart a long caption that would be far wider than the"
                  & " picture it sits under if it set the width captionend</figcaption></figure></div>");
            Adi.Widget.Build_Items (+W);
            declare
               Last : constant Adi.Core.Rectangle :=
                 Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "captionend")).Geometry;
               First : constant Adi.Core.Rectangle :=
                 Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, "captionstart")).Geometry;
            begin
               Assert (Last.Y > First.Y + 30.0, Container & ": the caption wraps over several lines");
               Assert (Last.X + Last.Width <= 140.0,
                       Container & ": within about the image's width:" & Last.X'Image);
            end;
         end Check;
      begin
         Check ("display: flex");
         Check ("display: grid; grid-template-columns: max-content");
         Check ("display: inline-flex");
         Check ("display: flex; flex-direction: column; align-items: flex-start");
      end;
      New_Line;
   end Test_Display_Table;

   procedure Test_Media_Queries is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Height_Of (Needle : String) return Adi.Core.Pixel_Type is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry.Height else 0.0);
      end Height_Of;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      procedure Size (Width : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => Width, Height => 400.0));
         Adi.Widget.Build_Items (+W);
      end Size;
   begin
      Put_Line ("Test: media queries");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { font-size: 16px; line-height: 1.0; } p { margin: 0; }"
            & "@font-face { font-family: x; src: url(y.woff); }"
            & "@media (min-width: 500px) { .wide { font-size: 32px; } }"
            & "@media screen and (max-width: 499px) { .narrow { font-size: 24px; } }"
            & "@media print { .print { font-size: 40px; } }"
            & "@supports (display: grid) { .sup { font-size: 40px; } }"
            & "@supports not (display: grid) { .nosup { font-size: 40px; } }"
            & "@supports (display: grid) { @media (max-width: 499px) { .supnarrow { font-size: 24px; } } }"
            & "@media (min-width: min(500px, 40em)) { .calcwide { font-size: 32px; } }"
            & "@media (max-width: calc(500px - 1px)) { .calcnarrow { font-size: 24px; } }"
            & "@media (max-width: calc(100% + 1px)) { .calcpct { font-size: 40px; } }"
            & ".after { font-size: 20px; }</style>"
            & "<p class='calcwide'>calcwide</p><p class='calcnarrow'>calcnarrow</p>"
            & "<p class='calcpct'>calcpct</p>"
            & "<p class='wide'>wide</p><p class='narrow'>narrow</p>"
            & "<p class='print'>print</p><p class='sup'>sup</p><p class='nosup'>nosup</p>"
            & "<p class='supnarrow'>supnarrow</p><p class='after'>after</p>");
      Adi.Widget.Build_Items (+W);
      Expect ("a min-width block applies to a wide view", Height_Of ("wide"), 32.0);
      Expect ("a max-width block does not", Height_Of ("narrow"), 16.0);
      Expect ("print never applies", Height_Of ("print"), 16.0);
      Expect ("a supports block that holds applies", Height_Of ("sup"), 40.0);
      Expect ("one that does not is dropped", Height_Of ("nosup"), 16.0);
      Expect ("a narrow block inside a supports block, wide", Height_Of ("supnarrow"), 16.0);
      Expect ("rules after dropped blocks still apply", Height_Of ("after"), 20.0);
      Expect ("a min() query applies to a wide view", Height_Of ("calcwide"), 32.0);
      Expect ("a calc() max-width one does not", Height_Of ("calcnarrow"), 16.0);
      Expect ("a percentage in a query never holds", Height_Of ("calcpct"), 16.0);

      Size (400.0);
      Expect ("narrowed past the breakpoint, the wide rule goes", Height_Of ("wide"), 16.0);
      Expect ("and the narrow one comes", Height_Of ("narrow"), 24.0);
      Expect ("inside a supports block too", Height_Of ("supnarrow"), 24.0);
      Expect ("the min() query goes", Height_Of ("calcwide"), 16.0);
      Expect ("the calc() one comes", Height_Of ("calcnarrow"), 24.0);
      Expect ("the percentage one still does not", Height_Of ("calcpct"), 16.0);

      Size (700.0);
      Expect ("widened again, back", Height_Of ("wide"), 32.0);
      Expect ("both ways", Height_Of ("narrow"), 16.0);
      New_Line;
   end Test_Media_Queries;

   --  A block's content is inset by the border it draws, and at a content
   --  scale the drawn width follows it.
   procedure Test_Border_Insets_At_Scale is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
   begin
      Put_Line ("Test: borders inset content and scale with it");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 1200.0, Height => 600.0));
      Adi.Widget.Html_View.Set_Content_Scale (W, 2.0);
      Adi.Widget.Html_View.Set_HTML
        (W, "<div style='border: 10px solid black; padding: 5px'>inset</div>");
      Adi.Widget.Build_Items (+W);

      declare
         Idx : constant Natural := Find_Text_Item_Index (W, "inset");
      begin
         Assert (Idx > 0, "the text exists");
         if Idx > 0 then
            declare
               Text  : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
               Panel : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (Idx) - 1);
               Edges : constant Adi.Layout_Util.Edge_Pixels :=
                 Adi.Layout_Util.Get_Border_Width_Px (Ref (Panel.Computed_Style).all);
            begin
               Assert (Nearly_Equal (Text.Geometry.X - Panel.Geometry.X, 30.0)
                       and then Nearly_Equal (Text.Geometry.Y - Panel.Geometry.Y, 30.0),
                       "a 10px border and 5px padding at scale 2 inset the text by 30:"
                       & Float'Image (Float (Text.Geometry.X - Panel.Geometry.X)));
               Assert (Nearly_Equal (Edges.Left, 20.0) and then Nearly_Equal (Edges.Bottom, 20.0),
                       "the panel draws its 10px border 20 wide at scale 2:"
                       & Float'Image (Float (Edges.Left)));
            end;
         end if;
      end;
      New_Line;
   end Test_Border_Insets_At_Scale;

   --  Character references decode to UTF-8: the HTML 4 names, numeric
   --  references to any code point, and what HTML maps the rest to.
   procedure Test_Character_References is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function U (Code : Natural) return String is
        (WW_Encode.Encode
           (Item => [1 => Wide_Wide_Character'Val (Code)], Output_BOM => False));

      --  Spelled out: the Ada library refuses to encode these two.
      FFFE : constant String := Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BE#);
      FFFF : constant String := Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BF#);

      --  Decodes one reference between brackets, so it lands in one text
      --  item, and compares what was drawn.
      procedure Check (Reference, Expected, What : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, "<p>[" & Reference & "]</p>");
         Adi.Widget.Build_Items (+W);
         declare
            Idx : constant Natural := Find_Text_Item_Index (W, "[");
            Got : constant String :=
              (if Idx = 0 then "<none>"
               else To_String (Line_Item (W, Positive (Idx)).Text_Content));
         begin
            Assert (Got = "[" & Expected & "]", What & ": got " & Got);
         end;
      end Check;
   begin
      Put_Line ("Test: character references");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 200.0));

      Check ("&amp;", "&", "amp");
      Check ("&AMP;", "&", "AMP");
      Check ("&Amp;", "&Amp;", "Amp is no name");
      Check ("&nbsp;", U (16#A0#), "nbsp is a no-break space");
      Check ("&copy;", U (16#A9#), "copy");
      Check ("&eacute;", U (16#E9#), "eacute");
      Check ("&Eacute;", U (16#C9#), "Eacute is a different character");
      Check ("&mdash;", U (16#2014#), "mdash");
      Check ("&hellip;", U (16#2026#), "hellip");
      Check ("&euro;", U (16#20AC#), "euro");
      Check ("&#233;", U (16#E9#), "a decimal reference past 127 is UTF-8, not a raw byte");
      Check ("&#8364;", U (16#20AC#), "a decimal reference past 255");
      Check ("&#x20AC;", U (16#20AC#), "a hex reference");
      Check ("&#X1F600;", U (16#1F600#), "a reference outside the basic plane");
      Check ("&#150;", U (16#2013#), "128 .. 159 map as windows-1252 does");
      Check ("&#0;", U (16#FFFD#), "zero is the replacement character");
      Check ("&#xD800;", U (16#FFFD#), "a surrogate is the replacement character");
      Check ("&#99999999;", U (16#FFFD#), "past U+10FFFF is the replacement character");
      Check ("&bogus;", "&bogus;", "an unknown name stays as written");
      Check ("&Copy;", "&Copy;", "a name in the wrong case is unknown");
      Check ("&#x;", "&#x;", "a reference with no digits stays as written");
      Check ("&#;", "&#;", "a bare # stays as written");
      Check ("&lArr;", U (16#21D0#), "lArr");
      Check ("&larr;", U (16#2190#), "larr is a different arrow");
      Check ("&Delta;", U (16#394#), "Delta");
      Check ("&delta;", U (16#3B4#), "delta");
      Check ("&#x41;", "A", "a lowercase x");
      Check ("&#00000000065;", "A", "leading zeros");
      Check ("&#128;", U (16#20AC#), "128 is the euro sign");
      Check ("&#159;", U (16#178#), "159 is Y with diaeresis");
      Check ("&#x10FFFF;", U (16#10FFFF#), "the last code point");
      Check ("&#x110000;", U (16#FFFD#), "one past it");
      Check ("&#xDFFF;", U (16#FFFD#), "the last surrogate");
      Check ("&#99999999999999999999;", U (16#FFFD#), "a number past 64 bits");
      Check ("&#xFFFE;", FFFE, "a noncharacter is itself");
      Check ("&#xFFFF;", FFFF, "the last code of the basic plane");
      Check ("&#x1FFFE;", U (16#1FFFE#), "a noncharacter past the basic plane");
      Check ("&#xFDD0;", U (16#FDD0#), "a noncharacter within it");
      Check ("&#x81;", U (16#81#), "a C1 code windows-1252 leaves unmapped");
      Check ("&&amp;", "&&", "a bare ampersand before a reference");
      Check ("&amp", "&", "HTML's oldest names need no semicolon");
      Check ("&copy2020", U (16#A9#) & "2020", "whatever follows");
      Check ("&check;&NotEqualTilde;&Kopf;", U (16#2713#) & U (16#2242#) & U (16#338#) & U (16#1D542#),
             "names of HTML's, one of two characters, one past the basic plane");
      Check ("&lang;&notinva;", U (16#27E8#) & U (16#2209#), "and as HTML maps them");
      Check ("&notit;", U (16#AC#) & "it;", "the longest one there");
      Check ("&hellip", "&hellip", "other names do");
      Check ("&#65b", "Ab", "a numeric reference does not");
      Check ("&lt;b&gt;", "<b>", "decoded angle brackets are text, not a tag");
      Check ("a&nbsp;&nbsp;b", "a" & U (16#A0#) & U (16#A0#) & "b",
             "no-break spaces neither collapse nor break the word");

      --  Attribute values are decoded too.
      Adi.Widget.Html_View.Set_HTML
        (W, "<p><img src='missing.png' alt='Caf&eacute; &amp; more'></p>");
      Adi.Widget.Build_Items (+W);
      declare
         Idx  : constant Natural := Find_Text_Item_Index (W, "Caf");
         --  The alt text is laid out as text, a run a word.
         Text : Unbounded_String;
      begin
         if Idx > 0 then
            for I in Idx .. Natural'Min (Idx + 2, Adi.Widget.Item_Count (+W)) loop
               Append (Text, Adi.Widget.Get_Item (+W, I).Text_Content);
            end loop;
         end if;
         Assert (Idx > 0 and then To_String (Text) = "Caf" & U (16#E9#) & " & more",
                 "an img alt attribute is decoded");
      end;

      Adi.Widget.Html_View.Set_HTML
        (W, "<p class='a&#xFFFE;' style='color: red; --x: &#xFFFE;'>before</p>"
            & "<p><img src='missing.png' alt='[&#xFFFF;&#x80;&#xD800;]'>"
            & "<a href='x&#xFFFF;'>after</a></p>");
      Adi.Widget.Build_Items (+W);
      declare
         Idx : constant Natural := Find_Text_Item_Index (W, "[");
      begin
         Assert (Idx > 0
                 and then To_String (Adi.Widget.Get_Item (+W, Idx).Text_Content)
                          = "[" & FFFF & U (16#20AC#) & U (16#FFFD#) & "]"
                 and then Find_Text_Item_Index (W, "before") > 0
                 and then Find_Text_Item_Index (W, "after") > 0,
                 "attributes holding noncharacters are decoded, and the page shows");
      end;
      New_Line;
   end Test_Character_References;

   --  An outside marker lies outside its item's border box, 5.6 before
   --  it in a 16px font, and takes no room.
   procedure Test_Outside_Markers is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Text return Adi.Core.Rectangle is
        (Adi.Widget.Get_Item (+W, Positive'Max (1, Find_Text_Item_Index (W, "tx"))).Geometry);

      type Name_List is array (Positive range <>) of Unbounded_String;

      --  Marker N's box, or one at -999.
      function Marker (N : Positive) return Adi.Core.Rectangle is
         Seen : Natural := 0;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget."=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Image_Item) then
               Seen := Seen + 1;
               if Seen = N then
                  return Adi.Widget.Get_Item (+W, I).Geometry;
               end if;
            end if;
         end loop;
         return (-999.0, -999.0, 0.0, 0.0);
      end Marker;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.02, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      --  The text's left edge, and the first marker's right one.
      procedure Check (What, Markup : String; Text_X, Marker_End : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { font-size: 16px } ul { padding-left: 40px }"
               & " .f { float: left; height: 30px }</style>" & Markup);
         Adi.Widget.Build_Items (+W);
         Expect (What & ", its text", Text.X, Text_X);
         Expect (What & ", its marker", Marker (1).X + Marker (1).Width, Marker_End);
      end Check;
   begin
      Put_Line ("Test: outside markers");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Check ("in the list's padding", "<ul><li>tx</ul>", 40.0, 34.4);
      Check ("no padding", "<ul style='padding: 0'><li>tx</ul>", 0.0, -5.6);
      Check ("the item's own padding", "<ul><li style='padding-left: 20px'>tx</ul>", 60.0, 34.4);
      Check ("its border", "<ul><li style='border-left: 10px solid red'>tx</ul>", 50.0, 34.4);
      Check ("a block opening it", "<ul><li><div style='margin-left: 30px'>tx</div></ul>", 70.0, 34.4);
      Check ("an inline box opening it",
             "<ul><li><b style='background-color: red; padding-left: 3px'>tx</b></ul>", 43.0, 34.4);
      Check ("its start edge, on the line of its first word",
             "<ul><li style='width: 5px'><b style='background-color: red; padding-left: 3px'>tx</b></ul>",
             43.0, 34.4);
      Check ("a float in it", "<ul><li><div class='f' style='width: 30px'></div>tx</ul>", 70.0, 34.4);
      Check ("a float beside it", "<div class='f' style='width: 90px'></div><ul><li>tx</ul>", 90.0, 84.4);
      Check ("a narrower one", "<div class='f' style='width: 30px'></div><ul><li>tx</ul>", 40.0, 34.4);
      Check ("one its line goes below",
             "<div class='f' style='width: 550px'></div><ul><li>tx" & String'(1 .. 60 => 'x') & "</ul>", 40.0, 34.4);
      Expect ("beside it", Marker (1).Y, Text.Y + 4.8);
      Check ("a clipped block opening it", "<ul><li><div style='overflow: hidden'>tx</div></ul>", 40.0, 34.4);
      Assert ((for all I in 1 .. Adi.Widget.Item_Count (+W) =>
                 Adi.Widget."/=" (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Image_Item)
                 or else not Adi.Widget.Get_Item (+W, I).Has_Clip),
              "does not clip its marker");
      Check ("an absolute item", "<ul><li style='position: absolute; left: 200px'>tx</ul>", 200.0, 194.4);
      --  A line of 30 reaches 20.36 above its baseline, one of 10 10.36.
      Check ("a block of smaller lines opening it",
             "<ul><li style='line-height: 30px; vertical-align: top'>"
             & "<div style='line-height: 10px'>tx</div></ul>", 40.0, 34.4);
      Expect ("is on its baseline", Text.Y, 5.0);
      Check ("an aligned item", "<ul><li style='vertical-align: super'>tx</ul>", 40.0, 34.4);
      Expect ("has it on its baseline", Marker (1).Y, Text.Y + 4.8);
      Check ("a nested list opening it", "<ul><li><ul><li>tx</ul></ul>", 80.0, 34.4);
      Expect ("and the nested item's own", Marker (2).X + Marker (2).Width, 74.4);

      Check ("a float as wide as its text", "<ul class='f' style='padding: 0'><li>tx</ul>x", 0.0, -5.6);
      Expect ("what follows it is beside the text",
              Adi.Widget.Get_Item
                (+W, Positive'Max (1, Find_Exact_Text_Item_Index (W, "x"))).Geometry.X, Text.Width);

      --  The marker stays where its item starts whatever the alignment.
      Check ("centred", "<ul><li style='text-align: center'>tx</ul>", 320.0 - Text.Width / 2.0, 34.4);
      Adi.Widget.Html_View.Set_HTML
        (W, "<ul dir='rtl' style='font-size: 16px; padding-right: 40px'><li>tx</ul>");
      Adi.Widget.Build_Items (+W);
      Expect ("rtl, its text", Text.X + Text.Width, 560.0);
      Expect ("rtl, its marker", Marker (1).X, 565.6);

      --  Any other display makes no list item.
      for Display of Name_List'
        [To_Unbounded_String ("flex"), To_Unbounded_String ("flow-root"),
         To_Unbounded_String ("inline-block")]
      loop
         Check (To_String (Display), "<ul><li style='display: " & To_String (Display) & "'>tx</ul>",
                40.0, -999.0);
      end loop;
   end Test_Outside_Markers;

   --  An outside marker sits on its item's first line box, even when a
   --  block opens the item.
   procedure Test_Marker_Beside_Opening_Block is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Marker, Text : Natural;
   begin
      Put_Line ("Test: an outside marker beside a block that opens its item");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 300.0));
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>p { margin: 0px; }</style>"
            & "<ol><li><p>first</p></li><li><div><p>nested</p></div></li></ol>");
      Adi.Widget.Build_Items (+W);

      Marker := Find_Text_Item_Index (W, "1.");
      Text := Find_Text_Item_Index (W, "first");
      Assert (Marker > 0 and then Text > 0
              and then Nearly_Equal (Adi.Widget.Get_Item (+W, Marker).Geometry.Y,
                                     Adi.Widget.Get_Item (+W, Text).Geometry.Y),
              "the marker is on the paragraph's first line");

      Marker := Find_Text_Item_Index (W, "2.");
      Text := Find_Text_Item_Index (W, "nested");
      Assert (Marker > 0 and then Text > 0
              and then Nearly_Equal (Adi.Widget.Get_Item (+W, Marker).Geometry.Y,
                                     Adi.Widget.Get_Item (+W, Text).Geometry.Y),
              "and on the first line of a paragraph nested deeper");
      New_Line;
   end Test_Marker_Beside_Opening_Block;

   --  One newline right after <pre> is dropped, as HTML parsing does;
   --  a second one is content.
   procedure Test_Pre_Leading_Newline is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Top_Of (Needle : String) return Adi.Core.Pixel_Type is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry.Y else -1.0);
      end Top_Of;
   begin
      Put_Line ("Test: a newline right after <pre> is dropped");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 300.0));

      Adi.Widget.Html_View.Set_HTML (W, "<pre>" & ASCII.LF & "one</pre>");
      Adi.Widget.Build_Items (+W);
      Assert (Nearly_Equal (Top_Of ("one"), 0.0), "the first line holds the text");

      Adi.Widget.Html_View.Set_HTML
        (W, "<pre>" & ASCII.CR & ASCII.LF & "crlf</pre>");
      Adi.Widget.Build_Items (+W);
      Assert (Nearly_Equal (Top_Of ("crlf"), 0.0), "a CR LF counts as one newline");

      Adi.Widget.Html_View.Set_HTML
        (W, "<pre>" & ASCII.LF & ASCII.LF & "two</pre>");
      Adi.Widget.Build_Items (+W);
      Assert (Top_Of ("two") > 1.0, "a second newline is kept");
      New_Line;
   end Test_Pre_Leading_Newline;

   --  An ordered list counts from its start attribute, an item's value
   --  resets the count, and both may be zero or negative.
   procedure Test_Ordered_List_Start is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      procedure Expect (Markup, Marker, What : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, Markup);
         Adi.Widget.Build_Items (+W);
         Assert (Find_Text_Item_Index (W, Marker) > 0, What & ": no " & Marker);
      end Expect;
   begin
      Put_Line ("Test: ordered list start");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 300.0));
      Expect ("<ol start='5'><li>a</li><li>b</li></ol>", "6.", "start 5 then 6");
      Expect ("<ol start=' 3x'><li>a</li></ol>", "3.", "trailing text after the digits");
      Expect ("<ol start='0'><li>a</li></ol>", "0.", "zero");
      Expect ("<ol start='-2'><li>a</li><li>b</li></ol>", "-1.", "negative");
      Expect ("<ol start='9'><li>a</li><li value='20'>b</li><li>c</li></ol>", "21.",
              "a value resets the count after start");
      Expect ("<ol start='x'><li>a</li></ol>", "1.", "no digits counts from 1");
      Expect ("<ol start='2147483647'><li>a</li><li>b</li></ol>", "2147483647.",
              "the count stops at the largest integer");
      New_Line;
   end Test_Ordered_List_Start;

   procedure Test_Mixed_Inline_Baseline is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx : Natural := 0;
      B_Idx : Natural := 0;
      C_Idx : Natural := 0;
   begin
      Put_Line ("Test: Mixed inline baseline alignment");

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p { font-size: 16px; }" &
         "strong { font-size: 34px; }" &
         "em { font-size: 12px; }" &
         "</style>" &
         "<p>alpha <strong>BETA</strong> <em>gamma</em></p>");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 700.0, Height => 260.0));
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "alpha");
      B_Idx := Find_Text_Item_Index (W, "BETA");
      C_Idx := Find_Text_Item_Index (W, "gamma");

      Assert (A_Idx > 0 and then B_Idx > 0 and then C_Idx > 0,
              "mixed inline runs are present");

      if A_Idx > 0 and then B_Idx > 0 and then C_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
            C : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (C_Idx));
         begin
            --  No font opens here: its ascent is .96 of the font size.
            Assert
              (Nearly_Equal (A.Geometry.Y + 0.96 * 16.0, B.Geometry.Y + 0.96 * 34.0, 0.01)
               and then Nearly_Equal (C.Geometry.Y + 0.96 * 12.0, B.Geometry.Y + 0.96 * 34.0, 0.01),
               "mixed inline runs share the baseline");

            Assert
              (B.Geometry.Y < A.Geometry.Y and then A.Geometry.Y < C.Geometry.Y,
               "the larger the run, the higher its top");
         end;
      end if;

      New_Line;
   end Test_Mixed_Inline_Baseline;

   --  A fresh view brings nothing of its own -- no background, border,
   --  padding, and no scrolling either. Appearance and layout behaviour
   --  both belong to the stylesheet that uses it.
   procedure Test_Fresh_View_Is_Neutral is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      use Adi.CSS_Styles;
      R : constant Resolved_Style :=
        Adi.Widget.Get_Resolved_Part_Style (+W, Adi.Widget.Main_Part);
   begin
      Put_Line ("Test: a fresh Html_View brings no appearance of its own");

      --  Including its layout behaviour: scrolling is opt-in, declared
      --  by whoever wants a viewport, not assumed by the widget.
      Assert (R.Overflow_Y = Overflow_Visible,
              "no scrolling of its own until asked for");
      Assert (R.Background_Color = Default_Background,
              "no background of its own");
      Assert (R.Border_Width = Default_Border_Width,
              "no border of its own");
      Assert (R.Padding = CSS_Box (Zero_Length),
              "no padding of its own");
      New_Line;
   end Test_Fresh_View_Is_Neutral;

   --  Clearing the document clears the document. The styling an
   --  application applied is not the widget's to throw away.
   procedure Test_Clear_Keeps_Applied_Styles is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      use Adi.CSS_Styles;
      use Adi.Widget_Styles;
      Rules : constant Style_Rules :=
        (Padding => Set (CSS_Box (Px (7.0))), others => <>);
   begin
      Put_Line ("Test: Clear keeps the styles the application applied");

      Adi.Widget.Set_Part_Styles
        (+W,
         [Adi.Widget.Main_Part =>
            (Style => From (Rules).Build, Enabled => True),
          others => <>]);
      --  A document big enough to scroll, laid out and scrolled, so the
      --  measurements and offset Clear has to reset are non-zero.
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<p>one</p><p>two</p><p>three</p><p>four</p><p>five</p>" &
         "<p>six</p><p>seven</p><p>eight</p><p>nine</p><p>ten</p>");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 200.0, Height => 40.0));
      Adi.Widget.Build_Items (+W);
      Adi.Widget.Set_Scroll_Offset_Y (+W, 20.0);

      Assert (Adi.Widget.Get_Scroll_Offset_Y (+W) > 0.0,
              "the document scrolled before clearing");
      Assert (Adi.Widget.Measure_Content (+W).Height > 40.0,
              "and measures taller than the viewport");

      Adi.Widget.Html_View.Clear (W);

      Assert
        (Adi.Widget.Get_Resolved_Part_Style
           (+W, Adi.Widget.Main_Part).Padding
         = CSS_Box (Px (7.0)),
         "the applied padding survives Clear");
      Assert (Adi.Widget.Html_View.Get_HTML (W) = "",
              "the document is gone");
      Assert (Adi.Widget.Get_Scroll_Offset_Y (+W) = 0.0,
              "the scroll offset goes with it");
      declare
         Fresh : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
      begin
         Adi.Widget.Set_Part_Styles
           (+Fresh,
            [Adi.Widget.Main_Part =>
               (Style => From (Rules).Build, Enabled => True),
             others => <>]);
         Assert (abs (Adi.Widget.Measure_Content (+W).Height
                      - Adi.Widget.Measure_Content (+Fresh).Height) < 0.5,
                 "and it measures like a view that never had one");
      end;
      New_Line;
   end Test_Clear_Keeps_Applied_Styles;

   procedure Test_Clipping_Aware_Link_Hit_Test is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Clicks : Natural := 0;

      procedure On_Link_Click
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         Href : String)
      is
         pragma Unreferenced (Self, Href);
      begin
         Clicks := Clicks + 1;
      end On_Link_Click;
   begin
      Put_Line ("Test: Clipping-aware link hit testing");

      Adi.Widget.Html_View.Connect_Link_Click
        (W, On_Link_Click'Unrestricted_Access);
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<p><a href='app://clip'>clip target link text for hit testing</a></p>" &
         "<p>second line</p><p>third line</p><p>fourth line</p>" &
         "<p>fifth line</p><p>sixth line</p>");

      --  The coordinates below assume this padding and text size, so the
      --  test states them rather than leaning on widget defaults. The
      --  overflow is what makes the scrolled-out half unclickable.
      declare
         use Adi.CSS_Styles;
         use Adi.Widget_Styles;
         Main_Rules : constant Style_Rules :=
           (Padding    => Set (CSS_Box (Px (14.0))),
            Overflow_Y => Set_Overflow_Y (Overflow_Auto),
            others     => <>);
         Text_Rules : constant Style_Rules :=
           (Font_Size => Set_Font (Px (15.0)), others => <>);
      begin
         Adi.Widget.Set_Part_Styles
           (+W,
            [Adi.Widget.Main_Part =>
               (Style => From (Main_Rules).Build, Enabled => True),
             Adi.Widget.Text_Part =>
               (Style => From (Text_Rules).Build, Enabled => True),
             --  Links are drawn from Indicator_Part; same size as the
             --  body text, or the line box changes height and the
             --  coordinates below stop meaning what they say.
             Adi.Widget.Indicator_Part =>
               (Style => From (Text_Rules).Build, Enabled => True),
             others => <>]);
      end;

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 360.0, Height => 52.0));
      Adi.Widget.Build_Items (+W);

      Adi.Widget.On_Mouse_Down
        (+W, X => 26.0, Y => 26.0, Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up
        (+W, X => 26.0, Y => 26.0, Button => Adi.Core.Left_Button);
      Assert (Clicks = 1, "visible clipped link area remains clickable");

      --  Scroll the link fully out of the viewport. The document has to
      --  be tall enough for that: a short one clamps the offset and the
      --  link stays half visible, which proves nothing.
      Assert (Adi.Widget.Get_Scroll_Max_Offset_Y (+W) >= 40.0,
              "the document is tall enough to scroll the link away");
      Adi.Widget.Set_Scroll_Offset_Y (+W, 40.0);
      Adi.Widget.Build_Items (+W);

      Adi.Widget.On_Mouse_Down
        (+W, X => 26.0, Y => 20.0, Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up
        (+W, X => 26.0, Y => 20.0, Button => Adi.Core.Left_Button);
      Assert (Clicks = 1, "scrolled-out link area is not clickable");

      New_Line;
   end Test_Clipping_Aware_Link_Hit_Test;

   ---------------------------------------------------------------------------
   --  A link-click callback may destroy the view it is running under.
   --
   --  On_Mouse_Up (Widget_Handle, ...) borrows for the length of the
   --  call, so the Link_Click subscriber array — which lives inside the
   --  view — is still there when the emit moves on to the next
   --  subscriber.
   ---------------------------------------------------------------------------

   Doomed_View     : Adi.Widget.Widget_Handle := Adi.Widget.Null_Handle;
   First_Link_Ran  : Boolean := False;
   Late_Link_Ran   : Boolean := False;

   procedure Destroy_Own_View
     (Self : Adi.Widget.Html_View.Html_View_Handle; Href : String)
   is
      pragma Unreferenced (Href);
      Target : Adi.Widget.Widget_Handle :=
        Adi.Widget.Html_View.To_Widget_Handle (Self);
   begin
      First_Link_Ran := True;
      Adi.Widget.Destroy (Target);
   end Destroy_Own_View;

   procedure Late_Link
     (Self : Adi.Widget.Html_View.Html_View_Handle; Href : String)
   is
      pragma Unreferenced (Self, Href);
   begin
      Late_Link_Ran := True;
   end Late_Link;

   procedure Test_Link_Click_Destroys_Own_View is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
   begin
      Put_Line ("Test: link-click callback destroys its own view");

      First_Link_Ran := False;
      Late_Link_Ran  := False;
      Doomed_View    := Adi.Widget.Html_View.To_Widget_Handle (W);

      Adi.Widget.Html_View.Connect_Link_Click
        (W, Destroy_Own_View'Unrestricted_Access);
      Adi.Widget.Html_View.Connect_Link_Click
        (W, Late_Link'Unrestricted_Access);
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<p><a href='app://gone'>a link long enough to click</a></p>");

      --  Same padding and text size as the hit-testing test above, so
      --  the click coordinate below means what it says.
      declare
         use Adi.CSS_Styles;
         use Adi.Widget_Styles;
         Main_Rules : constant Style_Rules :=
           (Padding => Set (CSS_Box (Px (14.0))), others => <>);
         Text_Rules : constant Style_Rules :=
           (Font_Size => Set_Font (Px (15.0)), others => <>);
      begin
         Adi.Widget.Set_Part_Styles
           (+W,
            [Adi.Widget.Main_Part =>
               (Style => From (Main_Rules).Build, Enabled => True),
             Adi.Widget.Text_Part =>
               (Style => From (Text_Rules).Build, Enabled => True),
             Adi.Widget.Indicator_Part =>
               (Style => From (Text_Rules).Build, Enabled => True),
             others => <>]);
      end;

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 360.0, Height => 52.0));
      Adi.Widget.Build_Items (+W);

      Adi.Widget.On_Mouse_Down
        (+W, X => 26.0, Y => 26.0, Button => Adi.Core.Left_Button, Clicks => 1);
      Adi.Widget.On_Mouse_Up
        (+W, X => 26.0, Y => 26.0, Button => Adi.Core.Left_Button);

      Assert (First_Link_Ran, "the destroying link callback ran");
      Assert (Late_Link_Ran,
              "a Link_Click subscriber queued behind the destroying one"
              & " still runs");

      Adi.Widget.Pump_Widget_Store;
      Assert (not Adi.Widget.Is_Valid (Doomed_View),
              "the view is gone once the dispatch has unwound");

      New_Line;
   end Test_Link_Click_Destroys_Own_View;

   procedure Test_Link_Does_Not_Consume_Leading_Space is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;
   begin
      Put_Line ("Test: link run excludes preceding collapsed space");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 420.0, Height => 120.0));
      Adi.Widget.Html_View.Set_HTML
        (W, "<p>alpha <a href='app://x'>beta</a> gamma</p>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Link_Text_Item_Index (W, "beta");
      Assert (Idx > 0, "link text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
            S  : constant String := To_String (It.Text_Content);
         begin
            Assert
              (S'Length > 0 and then S (S'First) /= ' ',
               "link text item does not begin with previous collapsed space");
         end;
      end if;

      --  Beside an element of another font too, the space is of the text
      --  it is written in.
      declare
         function Start_Of (Markup, Word : String) return Adi.Core.Pixel_Type is
            At_Item : Natural;
         begin
            Adi.Widget.Html_View.Set_HTML
              (W, "<style>p { font-size: 16px } b { font: 48px sans-serif }</style><p>" & Markup);
            Adi.Widget.Build_Items (+W);
            At_Item := Find_Text_Item_Index (W, Word);
            return (if At_Item = 0 then -1.0
                    else Adi.Widget.Get_Item (+W, At_Item).Geometry.X);
         end Start_Of;

         Pre_Kinds : constant array (1 .. 2) of String (1 .. 8) := ["pre     ", "pre-wrap"];

         Small : constant Adi.Core.Pixel_Type :=
           Start_Of ("aa <span style='padding-left: 1px'>bb</span>", "bb")
           - Start_Of ("aa<span style='padding-left: 1px'>bb</span>", "bb");
         Large : constant Adi.Core.Pixel_Type :=
           Start_Of ("<b>aa </b><a href='x'>bb</a>", "bb") - Start_Of ("<b>aa</b><a href='x'>bb</a>", "bb");
      begin
         Assert (Nearly_Equal (Large, 3.0 * Small, 1.0), "a space's width follows its own font:"
                 & Small'Image & Large'Image);
         Assert (Nearly_Equal
                   (Start_Of ("aa <b>bb</b>", "bb") - Start_Of ("aa<b>bb</b>", "bb"), Small, 0.1),
                 "before an element of another font, it is the outer text's");
         Assert (Nearly_Equal
                   (Start_Of ("<b>aa </b>bb", "bb") - Start_Of ("<b>aa</b>bb", "bb"), Large, 0.1),
                 "at the end of one, the element's");
         Assert (Nearly_Equal
                   (Start_Of ("<b>aa </b><img width='9' height='9'>bb", "bb")
                    - Start_Of ("<b>aa</b><img width='9' height='9'>bb", "bb"), Large, 0.1),
                 "before an image too");
         Assert (Start_Of ("aa <b>" & [1 .. 60 => 'x'] & "</b>", [1 .. 60 => 'x']) = 0.0,
                 "and none starts a line");
         for White_Space of Pre_Kinds loop
            declare
               Open : constant String := "<b style='white-space: " & White_Space & "'>";
            begin
               Assert (Nearly_Equal
                         (Start_Of ("aa " & Open & "bb</b>", "bb") - Start_Of ("aa" & Open & "bb</b>", "bb"),
                          Small, 0.1),
                       "nor is it lost before preserved text," & White_Space);
               Assert (Start_Of ("aa " & Open & [1 .. 60 => 'x'] & "</b>", [1 .. 60 => 'x']) = 0.0,
                       "which goes to the next line whole," & White_Space);
            end;
         end loop;
      end;

      New_Line;
   end Test_Link_Does_Not_Consume_Leading_Space;

   procedure Test_Scroll_Content_Height_Stability is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      H1 : Adi.Core.Pixel_Type := 0.0;
      H2 : Adi.Core.Pixel_Type := 0.0;
      M1 : Adi.Core.Pixel_Type := 0.0;
      M2 : Adi.Core.Pixel_Type := 0.0;
      Html : Unbounded_String := Null_Unbounded_String;
   begin
      Put_Line ("Test: scroll content height stability");

      Append (Html, "<h2>Scroll Probe</h2>");
      for I in 1 .. 80 loop
         Append
           (Html,
            "<p>row " & Integer'Image (I)
            & " - this is a long line to guarantee document overflow in the viewport.</p>");
      end loop;

      Adi.Widget.Html_View.Set_HTML (W, To_String (Html));
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 480.0, Height => 180.0));
      Adi.Widget.Build_Items (+W);

      H1 := Adi.Widget.Get_Scroll_Content_Height (+W);
      M1 := Adi.Widget.Get_Scroll_Max_Offset_Y (+W);
      Assert (M1 > 0.0, "long html document overflows viewport");

      Adi.Widget.Set_Scroll_Offset_Y (+W, M1 * 0.75);
      Adi.Widget.Build_Items (+W);

      H2 := Adi.Widget.Get_Scroll_Content_Height (+W);
      M2 := Adi.Widget.Get_Scroll_Max_Offset_Y (+W);

      Assert (Nearly_Equal (H1, H2, 2.0),
              "content height stays stable after scrolling");
      Assert (Nearly_Equal (M1, M2, 2.0),
              "max scroll offset stays stable after scrolling");

      New_Line;
   end Test_Scroll_Content_Height_Stability;

   procedure Test_Center_Alignment is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;
   begin
      Put_Line ("Test: center and text-align center");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 620.0, Height => 220.0));

      Adi.Widget.Html_View.Set_HTML
        (W, "<center>center probe</center>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "center");
      Assert (Idx > 0, "center tag text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            Assert (It.Geometry.X > 120.0, "center tag shifts text away from left edge");
         end;
      end if;

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>p { text-align: center; }</style><p>css center probe</p>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "css");
      Assert (Idx > 0, "text-align center paragraph text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            Assert (It.Geometry.X > 120.0, "text-align center shifts text away from left edge");
         end;
      end if;

      Adi.Widget.Html_View.Set_HTML
        (W, "<center style='text-align: inherit'><div style='width: 50px'>block</div></center>");
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "block");
      Assert (Idx > 0 and then Adi.Widget.Get_Item (+W, Positive (Idx)).Geometry.X = 0.0,
              "text-align: inherit ends center's alignment of blocks");

      New_Line;
   end Test_Center_Alignment;

   procedure Test_Body_Font_Inheritance is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;
      H1  : Adi.Core.Pixel_Type := 0.0;
      H2  : Adi.Core.Pixel_Type := 0.0;
   begin
      Put_Line ("Test: body font-size inheritance");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 620.0, Height => 240.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>body { font-size: 16px; }</style><p>inherit probe</p>");
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "inherit");
      Assert (Idx > 0, "baseline inherited text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            H1 := It.Geometry.Height;
            Assert
              (Ref (It.Computed_Style).Font_Size.Unit in Adi.CSS_Styles.Px | Adi.CSS_Styles.Dip,
               "baseline inherited unit is px");
            Assert
              (Ref (It.Computed_Style).Font_Size.Amount >= 15.0
               and then Ref (It.Computed_Style).Font_Size.Amount <= 17.0,
               "baseline inherited size is near body font-size");
         end;
      end if;

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>body { font-size: 40px; }</style><p>inherit probe</p>");
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "inherit");
      Assert (Idx > 0, "large inherited text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            H2 := It.Geometry.Height;
            Assert
              (Ref (It.Computed_Style).Font_Size.Unit in Adi.CSS_Styles.Px | Adi.CSS_Styles.Dip,
               "large inherited unit is px");
            Assert
              (Ref (It.Computed_Style).Font_Size.Amount >= 39.0,
               "large inherited size tracks body font-size");
            Assert (H2 > H1 + 10.0, "larger body font-size increases line box height");
         end;
      end if;

      New_Line;
   end Test_Body_Font_Inheritance;

   procedure Test_Line_Height_Parsing_And_Layout is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx : Natural := 0;
      B_Idx : Natural := 0;
   begin
      Put_Line ("Test: line-height parsing and layout");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 560.0, Height => 260.0));
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>p { font-size: 16px; line-height: 3; }</style>" &
         "<p>lineA<br>lineB</p>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "lineA");
      B_Idx := Find_Text_Item_Index (W, "lineB");
      Assert (A_Idx > 0 and then B_Idx > 0, "line-height sample lines exist");
      if A_Idx > 0 and then B_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
         begin
            Assert (B.Geometry.Y - A.Geometry.Y > 30.0,
                    "line-height multiplier increases line advance");
         end;
      end if;

      New_Line;
   end Test_Line_Height_Parsing_And_Layout;

   procedure Test_List_Markers_And_LI_Value is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Star_Idx   : Natural := 0;
      Four_Idx   : Natural := 0;
      Five_Idx   : Natural := 0;
   begin
      Put_Line ("Test: list markers and li value override");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 280.0));
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<ol><li value='4'>alpha</li><li>beta</li></ol>" &
         "<ul><li>gamma</li></ul>");
      Adi.Widget.Build_Items (+W);

      Four_Idx := Find_Exact_Text_Item_Index (W, "4.");
      Five_Idx := Find_Exact_Text_Item_Index (W, "5.");
      Star_Idx := Find_Text_Item_Index (W, "*");

      Assert (Four_Idx > 0, "li value attribute overrides ordered-list marker number");
      Assert (Five_Idx > 0, "ordered-list numbering continues after li value override");
      Assert (Has_Image_Item_Before (W, "gamma"),
              "unordered list default marker renders as disc bullet");
      Assert (Star_Idx = 0, "unordered list markers no longer render as asterisk text");

      New_Line;
   end Test_List_Markers_And_LI_Value;

   procedure Test_List_Style_Shorthand_And_Image_Callback is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Marker_Asset_Hits : Natural := 0;
      Arrow_Idx : Natural := 0;

      function On_Load_Asset
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         URI  : String) return Adi.Widget.Html_View.Asset_Result
      is
         pragma Unreferenced (Self);
      begin
         if URI = "app://tests/marker.png" then
            Marker_Asset_Hits := Marker_Asset_Hits + 1;
         end if;

         return (State => Adi.Widget.Html_View.Pending);
      end On_Load_Asset;
   begin
      Put_Line ("Test: list-style shorthand and image markers");

      Adi.Widget.Html_View.Set_On_Load_Asset_Result
        (W, On_Load_Asset'Unrestricted_Access);
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 320.0));
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         ".custom { list-style: ""-> "" inside; }" &
         ".icons { list-style: url(app://tests/marker.png) square outside; }" &
         "</style>" &
         "<ul class='custom'><li>inline marker</li></ul>" &
         "<ul class='icons'><li>icon marker a</li><li>icon marker b</li></ul>");
      Adi.Widget.Build_Items (+W);

      Arrow_Idx := Find_Exact_Text_Item_Index (W, "-> ");

      Assert (Arrow_Idx > 0, "list-style shorthand supports quoted custom marker text");
      Assert (Has_Image_Item_Before (W, "icon"),
              "list-style shorthand falls back to type when marker image is unavailable");
      Assert (Marker_Asset_Hits > 0,
              "list-style-image URL uses asset callback for marker resolution");

      New_Line;
   end Test_List_Style_Shorthand_And_Image_Callback;

   procedure Test_Unclosed_Li_Items is
      use type Adi.Widget.Item_Kind;

      procedure Check_Li_Siblings
        (W      : Adi.Widget.Html_View.Html_View_Handle;
         Label  : String;
         First  : String;
         Second : String;
         Third  : String)
      is
         First_Idx  : constant Natural := Find_Text_Item_Index (W, First);
         Second_Idx : constant Natural := Find_Text_Item_Index (W, Second);
         Third_Idx  : constant Natural := Find_Text_Item_Index (W, Third);
         First_X    : Adi.Core.Pixel_Type;
         Second_X   : Adi.Core.Pixel_Type;
         Third_X    : Adi.Core.Pixel_Type;
      begin
         Assert (First_Idx > 0,  Label & ": first li text present");
         Assert (Second_Idx > 0, Label & ": second li text present");
         Assert (Third_Idx > 0,  Label & ": third li text present");

         if First_Idx > 0 and then Second_Idx > 0 and then Third_Idx > 0 then
            First_X  := Adi.Widget.Get_Item (+W, First_Idx).Geometry.X;
            Second_X := Adi.Widget.Get_Item (+W, Second_Idx).Geometry.X;
            Third_X  := Adi.Widget.Get_Item (+W, Third_Idx).Geometry.X;
            Assert (Nearly_Equal (First_X, Second_X),
                    Label & ": second li at same indent as first (not nested)");
            Assert (Nearly_Equal (Second_X, Third_X),
                    Label & ": third li at same indent as second (not nested)");
         end if;
      end Check_Li_Siblings;

      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
   begin
      Put_Line ("Test: unclosed li items treated as siblings");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 300.0));

      --  Case 1: all implicit closes — no </li> at all
      Adi.Widget.Html_View.Set_HTML
        (W, "<ul><li>alpha<li>beta<li>gamma</ul>");
      Adi.Widget.Build_Items (+W);
      Check_Li_Siblings (W, "all-implicit", "alpha", "beta", "gamma");

      --  Case 2: mixed explicit and implicit closes
      Adi.Widget.Html_View.Set_HTML
        (W, "<ul><li>alpha</li><li>beta<li>gamma</ul>");
      Adi.Widget.Build_Items (+W);
      Check_Li_Siblings (W, "mixed-explicit", "alpha", "beta", "gamma");

      New_Line;
   end Test_Unclosed_Li_Items;

   procedure Test_Overline_Decoration_Style is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;
   begin
      Put_Line ("Test: overline decoration style");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 560.0, Height => 220.0));
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>p { text-decoration: overline; }</style><p>overline probe</p>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "overline");
      Assert (Idx > 0, "overline text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            Assert
              (Adi.CSS_Styles.Decoration_Of (Ref (It.Computed_Style).Decorations).Line
                 = Adi.CSS_Styles.Decoration_Overline,
               "overline text decoration is parsed and applied");
         end;
      end if;

      New_Line;
   end Test_Overline_Decoration_Style;

   --  The lines the text with Needle is drawn with, from the outermost
   --  box in: the line, its colour's red, and its thickness in pixels.
   procedure Test_Decoration_Propagation is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      procedure Check (Body_HTML, Want, What : String) is
         use Adi.CSS_Styles;

         function Lines (Id : Decorations_Id) return String is
            D : constant Decoration_Value := Decoration_Of (Id);
         begin
            return
              (if Id = No_Decorations then ""
               else Lines (D.Above)
                    & (if D.Line = Decoration_None then ""
                       else " " & (case D.Line is
                                      when Decoration_Underline    => "under",
                                      when Decoration_Line_Through => "through",
                                      when others                  => "other")
                            & D.Used_Color.R'Image
                            & (if D.Style = Decoration_Solid then "" else " styled")
                            & (if D.Thickness.Kind = Thickness_Length
                               then Integer (D.Thickness.Length.Amount)'Image else "")));
         end Lines;
         Idx : Natural;
      begin
         Adi.Widget.Html_View.Set_HTML
           (W,
            "<style>body{color:rgb(1,0,0)} a{color:rgb(2,0,0);text-decoration:underline}"
            & " b{color:rgb(3,0,0)}</style>" & Body_HTML);
         Adi.Widget.Build_Items (+W);
         Idx := Find_Text_Item_Index (W, "probe");
         declare
            Got : constant String :=
              (if Idx = 0 then "no text"
               else Lines (Ref (Line_Item (W, Idx).Computed_Style).Decorations));
         begin
            Assert (Got = Want, What & ": [" & Got & "], wanted [" & Want & "]");
            Assert (Idx = 0
                      or else Ref (Line_Item (W, Idx).Computed_Style).Text_Decoration
                                = Decoration_None,
                    What & ", and no line as a widget's");
         end;
      end Check;
   begin
      Put_Line ("Test: text decorations reach the text in their box");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 560.0, Height => 220.0));
      Check ("<a><b>probe</b></a>", " under 2", "the decorating box's colour");
      Check ("<a><b style='text-decoration:none'>probe</b></a>", " under 2",
             "none on a descendant takes nothing away");
      Check ("<a><p>probe</p></a>", " under 2", "a block in it");
      Check ("<a><b style='text-decoration:line-through dotted rgb(9,0,0) 3px'>probe</b></a>",
             " under 2 through 9 styled 3", "two boxes' lines");
      Check ("<a><b style='display:inline-block'>probe</b></a>", "", "an inline-block");
      Check ("<a><b style='float:left'>probe</b></a>", "", "a float");
      Check ("<a><b style='position:absolute'>probe</b></a>", "", "an absolute box");
      Check ("<a style='display:flex'><b style='display:inline-block'>probe</b></a>", " under 2",
             "a flex item is in flow");
      Check ("<a style='display:flex'>probe</a>", " under 2", "a flex container's own text");
      Check ("<a style='display:contents'>probe</a>", "", "an element without a box");
      Check ("<ol style='text-decoration:underline'><li>x</ol><a>probe</a>", " under 2",
             "after a list");
      Check ("<a style='text-decoration-style:wavy'><b style='text-decoration:inherit'>probe</b>"
             & "</a>",
             " under 2 styled under 3 styled", "inherit, whose currentcolor is the child's");
      Check ("<a><b style='text-decoration:underline;text-decoration:unset'>probe</b></a>",
             " under 2", "unset is initial");
      Check ("<a style='--d:line-through 2em rgb(7,0,0);font-size:10px;text-decoration:var(--d)'>"
             & "probe</a>", " through 7 20", "var(), and em of the box");
      Check ("<a style='text-decoration:underline rgb(8,0,0);text-decoration:underline'>probe</a>",
             " under 2", "the shorthand resets what it omits");
      Check ("<ol style='text-decoration:underline;list-style-type:""probe""'><li>x</ol>", "",
             "a marker beside its item");
      New_Line;
   end Test_Decoration_Propagation;

   procedure Test_Content_Scale is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;
      W1  : Adi.Core.Pixel_Type := 0.0;
      W2  : Adi.Core.Pixel_Type := 0.0;
      VW1 : Adi.Core.Pixel_Type := 0.0;
      VW2 : Adi.Core.Pixel_Type := 0.0;
   begin
      Put_Line ("Test: html content scale");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 620.0, Height => 260.0));

      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { font-size: 18px; }</style><p>scale plain probe</p>");

      Adi.Widget.Html_View.Set_Content_Scale (W, 1.0);
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "scale");
      Assert (Idx > 0, "scale baseline text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            W1 := It.Geometry.Width;
         end;
      end if;

      Adi.Widget.Html_View.Set_Content_Scale (W, 2.0);
      Assert (Adi.Widget.Html_View.Get_Content_Scale (W) >= 1.99,
              "content scale getter returns updated value");
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "scale");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            W2 := It.Geometry.Width;
            Assert (W2 > W1 * 1.7, "content scale increases absolute-unit text metrics");
         end;
      end if;

      Adi.Widget.Html_View.Set_HTML
        (W, "<style>p { font-size: 10vw; }</style><p>scale vw probe</p>");
      Adi.Widget.Html_View.Set_Content_Scale (W, 1.0);
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "vw");
      Assert (Idx > 0, "vw sample text item exists");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            VW1 := It.Geometry.Width;
         end;
      end if;

      Adi.Widget.Html_View.Set_Content_Scale (W, 2.0);
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "vw");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            VW2 := It.Geometry.Width;
            Assert (Nearly_Equal (VW1, VW2, 2.0),
                    "content scale does not multiply vw-resolved text size");
         end;
      end if;

      New_Line;
   end Test_Content_Scale;

   procedure Test_VW_VH_Context is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;
      H1  : Adi.Core.Pixel_Type := 0.0;
      H2  : Adi.Core.Pixel_Type := 0.0;
   begin
      Put_Line ("Test: vw/vh context behavior");

      Adi.Layout_Util.Set_Active_Viewport_Size (Width => 800.0, Height => 600.0);
      Assert
        (Nearly_Equal (Adi.Layout_Util.Length_To_Px (Adi.CSS_Styles.Vw (10.0)), 80.0, 0.2),
         "global vw resolves against active viewport width");
      Assert
        (Nearly_Equal (Adi.Layout_Util.Length_To_Px (Adi.CSS_Styles.Vh (10.0)), 60.0, 0.2),
         "global vh resolves against active viewport height");
      Assert
        (Nearly_Equal (Adi.Layout_Util.Length_To_Px (Adi.CSS_Styles.Vmin (10.0)), 60.0, 0.2)
           and then Nearly_Equal
                      (Adi.Layout_Util.Length_To_Px (Adi.CSS_Styles.Vmax (10.0)), 80.0, 0.2),
         "vmin and vmax resolve against the smaller and larger side");

      Adi.Widget.Html_View.Set_Content_Scale (W, 1.0);
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>p { font-size: 10vw; line-height: 10vh; }</style><p>vwvh probe</p>");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 300.0, Height => 200.0));
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "vwvh");
      Assert (Idx > 0, "vw/vh html text item exists at small viewport");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            H1 := It.Geometry.Height;
            Assert
              (Ref (It.Computed_Style).Font_Size.Unit in Adi.CSS_Styles.Px | Adi.CSS_Styles.Dip,
               "vw font-size is materialized to px for final text rendering");
         end;
      end if;

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Build_Items (+W);
      Idx := Find_Text_Item_Index (W, "vwvh");
      if Idx > 0 then
         declare
            It : constant Adi.Widget.Item := Line_Item (W, Positive (Idx));
         begin
            H2 := It.Geometry.Height;
            Assert (H2 > H1 * 1.7, "html vw/vh resolve against html viewport size");
         end;
      end if;

      --  The other viewport units, against the view's 600 by 400.
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } div { margin: 0; }"
            & "</style><div style='padding-top: 28svh'>svhprobe</div>"
            & "<div style='height: 10vmin'></div><div style='height: 5dvmax'></div>"
            & "<div style='height: calc(10lvh - 2vb)'></div><div>vmprobe</div>"
            & "<div style='margin-left: 10vi'>viprobe</div>");
      Adi.Widget.Build_Items (+W);
      declare
         function Geom (Needle : String) return Adi.Core.Rectangle is
           (Line_Item (W, Positive'Max (1, Find_Text_Item_Index (W, Needle))).Geometry);
      begin
         Assert (Nearly_Equal (Geom ("svhprobe").Y, 112.0, 0.01),
                 "28svh is 28% of the view's height:" & Geom ("svhprobe").Y'Image);
         Assert (Nearly_Equal (Geom ("vmprobe").Y, 112.0 + 16.0 + 40.0 + 30.0 + 32.0, 0.01),
                 "vmin, vmax and lvh and vb in calc():" & Geom ("vmprobe").Y'Image);
         Assert (Nearly_Equal (Geom ("viprobe").X, 60.0, 0.01),
                 "vi is vw:" & Geom ("viprobe").X'Image);
      end;

      New_Line;
   end Test_VW_VH_Context;

   procedure Test_HTML_Folder_Stress is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function On_Load_Asset
        (Self : Adi.Widget.Html_View.Html_View_Handle;
         URI  : String) return Adi.Widget.Html_View.Asset_Result
      is
         pragma Unreferenced (Self, URI);
      begin
         return (State => Adi.Widget.Html_View.Pending);
      end On_Load_Asset;

      procedure Parse_Build_And_Probe (Path : String) is
         HTML : constant String := Read_File (Path);
      begin
         Adi.Widget.Html_View.Set_HTML (W, HTML);
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 720.0, Height => 480.0));
         Adi.Widget.Build_Items (+W);

         --  Probe mouse paths after building item/link fragments.
         Adi.Widget.On_Mouse_Move (+W, X => 12.0, Y => 12.0);
         Adi.Widget.On_Mouse_Down
           (+W, X => 12.0, Y => 12.0, Button => Adi.Core.Left_Button, Clicks => 1);
         Adi.Widget.On_Mouse_Up
           (+W, X => 12.0, Y => 12.0, Button => Adi.Core.Left_Button);

         Assert (True, "parsed/built " & Path);
      exception
         when E : others =>
            Assert (False, "no exception for " & Path & " (" & Ada.Exceptions.Exception_Name (E) & ")");
      end Parse_Build_And_Probe;
   begin
      Put_Line ("Test: HTML folder stress cases");

      Adi.Widget.Html_View.Set_On_Load_Asset_Result
        (W, On_Load_Asset'Unrestricted_Access);

      Parse_Build_And_Probe ("tests/html/basic_nested.html");
      Parse_Build_And_Probe ("tests/html/deep_nesting.html");
      Parse_Build_And_Probe ("tests/html/mixed_tags.html");
      Parse_Build_And_Probe ("tests/html/lists_and_blocks.html");
      Parse_Build_And_Probe ("tests/html/images_and_links.html");
      Parse_Build_And_Probe ("tests/html/entities_and_spacing.html");
      Parse_Build_And_Probe ("tests/html/malformed_unclosed.html");
      Parse_Build_And_Probe ("tests/html/malformed_mismatched.html");
      Parse_Build_And_Probe ("tests/html/malformed_broken_attrs.html");
      Parse_Build_And_Probe ("tests/html/malformed_stray_angles.html");

      New_Line;
   end Test_HTML_Folder_Stress;

   Default_CSS : constant String :=
     "body { font-size: 16px; }" & ASCII.LF &
     "h1 { font-size: 2em; font-weight: 700; }" & ASCII.LF &
     "strong { font-weight: 700; }" & ASCII.LF &
     "a { text-decoration: underline; }";

   procedure Test_Line_Height_Number_Uses_Font_Size is
      --  line-height: <number> multiplies font-size, not line-skip: font-size 20px with line-height 2 should produce ~40px line advance.
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx : Natural := 0;
      B_Idx : Natural := 0;
   begin
      Put_Line ("Test: line-height number multiplies font-size");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 200.0));
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>p { font-size: 20px; line-height: 2; }</style>" &
         "<p>topLine<br>botLine</p>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "topLine");
      B_Idx := Find_Text_Item_Index (W, "botLine");
      Assert (A_Idx > 0 and then B_Idx > 0,
              "line-height number: both lines exist");
      if A_Idx > 0 and then B_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
            Advance : constant Adi.Core.Pixel_Type := B.Geometry.Y - A.Geometry.Y;
         begin
            --  line-height: 2 * font-size: 20px = 40px expected advance.
            --  Allow +-4px tolerance for font metrics rounding.
            Assert (Advance >= 36.0 and then Advance <= 44.0,
                    "line-height number: advance ~40px (got" & Advance'Image & ")");
            Assert (Advance < 46.0,
                    "line-height number: not inflated by line-skip");
         end;
      end if;

      New_Line;
   end Test_Line_Height_Number_Uses_Font_Size;

   procedure Test_Margin_Collapsing is
      --  Adjacent block margins should collapse to max(bottom, top).
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx : Natural := 0;
      B_Idx : Natural := 0;
      C_Idx : Natural := 0;
   begin
      Put_Line ("Test: vertical margin collapsing");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 400.0));

      --  h1 margin-bottom: 30px, h2 margin-top: 20px → collapsed gap = 30px
      --  h2 margin-bottom: 20px, p margin-top: 10px → collapsed gap = 20px
      --  Without collapsing: gaps would be 50px and 30px respectively.
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "h1 { font-size: 16px; line-height: 1; margin: 0 0 30px 0; }" &
         "h2 { font-size: 16px; line-height: 1; margin: 20px 0 20px 0; }" &
         "p  { font-size: 16px; line-height: 1; margin: 10px 0 0 0; }" &
         "</style>" &
         "<h1>heading1</h1><h2>heading2</h2><p>para</p>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "heading1");
      B_Idx := Find_Text_Item_Index (W, "heading2");
      C_Idx := Find_Text_Item_Index (W, "para");
      Assert (A_Idx > 0 and then B_Idx > 0 and then C_Idx > 0,
              "margin collapse: all three blocks exist");

      if A_Idx > 0 and then B_Idx > 0 and then C_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
            C : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (C_Idx));
            --  Gap between text baselines includes line height + margin
            Gap_AB : constant Adi.Core.Pixel_Type := B.Geometry.Y - (A.Geometry.Y + A.Geometry.Height);
            Gap_BC : constant Adi.Core.Pixel_Type := C.Geometry.Y - (B.Geometry.Y + B.Geometry.Height);
         begin
            --  Collapsed gap h1→h2: max(30, 20) = 30px (±4px tolerance)
            Assert (Gap_AB >= 26.0 and then Gap_AB <= 34.0,
                    "margin collapse h1-h2: gap ~30px (got" & Gap_AB'Image & ")");
            --  Without collapsing it would be 50px
            Assert (Gap_AB < 42.0,
                    "margin collapse h1-h2: not sum of both margins");
            --  Collapsed gap h2→p: max(20, 10) = 20px (±4px tolerance)
            Assert (Gap_BC >= 16.0 and then Gap_BC <= 24.0,
                    "margin collapse h2-p: gap ~20px (got" & Gap_BC'Image & ")");
            Assert (Gap_BC < 26.0,
                    "margin collapse h2-p: not sum of both margins");
         end;
      end if;

      New_Line;
   end Test_Margin_Collapsing;

   procedure Test_Margin_Collapse_Through_Last_Child is
      --  Pretty-printed HTML: a transparent <center> wraps a styled
      --  heading. The heading's bottom margin must collapse with the next
      --  sibling's top margin even though center sits between them, and
      --  whitespace-only text nodes from indentation must not commit any
      --  margin or insert a blank line.
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx, B_Idx, C_Idx : Natural := 0;
   begin
      Put_Line ("Test: margin collapse-through last child (pretty-printed)");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 400.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "h1 { font-size: 16px; line-height: 1; margin: 30px 0 30px 0; }" &
         "p  { font-size: 16px; line-height: 1; margin: 10px 0 0 0; }" &
         "center { margin: 0px; padding: 0px; }" &
         "</style>" &
         "<h1>aaa</h1>" & ASCII.LF &
         "<center>" & ASCII.LF &
         "  <h1>bbb</h1>" & ASCII.LF &
         "</center>" & ASCII.LF &
         "<p>ccc</p>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "aaa");
      B_Idx := Find_Text_Item_Index (W, "bbb");
      C_Idx := Find_Text_Item_Index (W, "ccc");
      Assert (A_Idx > 0 and then B_Idx > 0 and then C_Idx > 0,
              "collapse-through last child: all three blocks exist");

      if A_Idx > 0 and then B_Idx > 0 and then C_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
            C : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (C_Idx));
            Gap_AB : constant Adi.Core.Pixel_Type :=
              B.Geometry.Y - (A.Geometry.Y + A.Geometry.Height);
            Gap_BC : constant Adi.Core.Pixel_Type :=
              C.Geometry.Y - (B.Geometry.Y + B.Geometry.Height);
         begin
            --  h1 #1 -> h1 #2 sibling collapse through transparent
            --  center: max(30, 30) = 30, not 30 + 30 = 60.
            Assert (Gap_AB >= 26.0 and then Gap_AB <= 34.0,
                    "collapse-through: h1->h1 gap ~30px (got" & Gap_AB'Image & ")");
            --  h1 #2 -> p collapse-through center's last-child boundary: max(30, 10) = 30.
            Assert (Gap_BC >= 26.0 and then Gap_BC <= 34.0,
                    "collapse-through last child: h1->p gap ~30px (got" & Gap_BC'Image & ")");
            Assert (Gap_BC > 16.0,
                    "collapse-through last child: not just next sibling's margin");
         end;
      end if;

      New_Line;
   end Test_Margin_Collapse_Through_Last_Child;

   procedure Test_Margin_Collapse_Through_First_Child is
      --  Symmetric to last-child: the prior sibling's bottom margin must
      --  collapse with the first child's top margin even though center
      --  sits between them.
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx, B_Idx : Natural := 0;
   begin
      Put_Line ("Test: margin collapse-through first child (pretty-printed)");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 400.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p  { font-size: 16px; line-height: 1; margin: 0 0 10px 0; }" &
         "h1 { font-size: 16px; line-height: 1; margin: 30px 0 0 0; }" &
         "center { margin: 0px; padding: 0px; }" &
         "</style>" &
         "<p>aaa</p>" & ASCII.LF &
         "<center>" & ASCII.LF &
         "  <h1>bbb</h1>" & ASCII.LF &
         "</center>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "aaa");
      B_Idx := Find_Text_Item_Index (W, "bbb");
      Assert (A_Idx > 0 and then B_Idx > 0,
              "collapse-through first child: both blocks exist");

      if A_Idx > 0 and then B_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
            Gap : constant Adi.Core.Pixel_Type :=
              B.Geometry.Y - (A.Geometry.Y + A.Geometry.Height);
         begin
            --  Should be max(10, 30, 0) = 30, not 10 + 30 = 40.
            Assert (Gap >= 26.0 and then Gap <= 34.0,
                    "collapse-through first child: gap ~30px (got" & Gap'Image & ")");
            Assert (Gap < 36.0,
                    "collapse-through first child: not sum of margins");
         end;
      end if;

      New_Line;
   end Test_Margin_Collapse_Through_First_Child;

   --  Box lengths in each unit, and a negative zero.
   procedure Test_Box_Lengths is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Geom (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " exists");
         return (if Idx > 0 then Line_Item (W, Positive (Idx)).Geometry
                 else (0.0, 0.0, 0.0, 0.0));
      end Geom;

      procedure Expect (What : String; Got, Want : Adi.Core.Pixel_Type) is
      begin
         Assert (abs (Got - Want) < 0.01, What & ":" & Got'Image & " /=" & Want'Image);
      end Expect;

      procedure Load (Markup : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; font-size: 16px; line-height: 1.0; } p { margin: 0; }</style>"
               & Markup);
         Adi.Widget.Build_Items (+W);
      end Load;

      Bottom_Without : Adi.Core.Pixel_Type;
   begin
      Put_Line ("Test: box lengths");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 900.0));

      Load ("<p style='margin: -0px 0 0 -0px'>negzero</p><p>afterzero</p>");
      Expect ("a -0px margin is none", Geom ("negzero").X, 0.0);
      Expect ("on top too", Geom ("negzero").Y, 0.0);
      Expect ("and moves nothing after it", Geom ("afterzero").X, 0.0);

      Load ("<div style='font-size: 20px; padding: 1em 1rem 0 10%'>padzero</div><p>below</p>");
      Bottom_Without := Geom ("below").Y;
      Load ("<div style='font-size: 20px; padding: 1em 1rem calc(1em + 2px) 10%'>pad</div>"
            & "<p>below</p>");
      Expect ("padding-left in % of the width", Geom ("pad").X, 60.0);
      Expect ("padding-top in em of the element's font", Geom ("pad").Y, 20.0);
      Expect ("padding-bottom in calc(em + px)", Geom ("below").Y - Bottom_Without, 22.0);
      Load ("<div style='font-size: 10px; padding-left: calc(0.5em + 3px); padding-top: 1rem'>"
            & "pad2</div>");
      Expect ("calc() of em and px", Geom ("pad2").X, 8.0);
      Expect ("rem of the root's font", Geom ("pad2").Y, 16.0);
      Load ("<div style='padding-left: 7px'>padpx</div>");
      Expect ("px", Geom ("padpx").X, 7.0);
      New_Line;
   end Test_Box_Lengths;

   procedure Test_Margin_Padding_Stops_Collapse is
      --  A parent with non-zero top padding traps the inner block's top
      --  margin: collapse-through stops at the padding edge.
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx, B_Idx : Natural := 0;
   begin
      Put_Line ("Test: padding/border stops margin collapse-through");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 400.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p { font-size: 16px; line-height: 1; margin: 0 0 20px 0; }" &
         ".padbox { padding: 14px; margin: 0px; }" &
         "</style>" &
         "<p>aaa</p>" & ASCII.LF &
         "<div class=""padbox"">" & ASCII.LF &
         "  <p style=""margin: 20px 0 0 0;"">bbb</p>" & ASCII.LF &
         "</div>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "aaa");
      B_Idx := Find_Text_Item_Index (W, "bbb");
      Assert (A_Idx > 0 and then B_Idx > 0,
              "padding stops collapse: both blocks exist");

      if A_Idx > 0 and then B_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
            Gap : constant Adi.Core.Pixel_Type :=
              B.Geometry.Y - (A.Geometry.Y + A.Geometry.Height);
         begin
            --  Outside collapse: max(p.bottom=20, div.top=0) = 20.
            --  Then div has padding-top 14 which traps the inner p's
            --  top margin (20).
            --  So total gap = 20 + 14 + 20 = 54 (±5 tolerance).
            Assert (Gap >= 49.0 and then Gap <= 59.0,
                    "padding traps inner margin: gap ~54px (got" & Gap'Image & ")");
         end;
      end if;

      New_Line;
   end Test_Margin_Padding_Stops_Collapse;

   procedure Test_Br_Stops_Collapse_Through is
      --  <br> is rendered content; it must commit pending margins so the
      --  h1 below cannot collapse-through with the parent's own outer
      --  margin context.
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx, B_Idx : Natural := 0;
   begin
      Put_Line ("Test: <br> blocks margin collapse-through");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 400.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p  { font-size: 16px; line-height: 1; margin: 0 0 20px 0; }" &
         "h1 { font-size: 16px; line-height: 1; margin: 30px 0 0 0; }" &
         "div { margin: 0px; padding: 0px; }" &
         "</style>" &
         "<p>aaa</p>" & ASCII.LF &
         "<div>" & ASCII.LF &
         "  <br>" & ASCII.LF &
         "  <h1>bbb</h1>" & ASCII.LF &
         "</div>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "aaa");
      B_Idx := Find_Text_Item_Index (W, "bbb");
      Assert (A_Idx > 0 and then B_Idx > 0,
              "br stops collapse-through: both blocks exist");

      if A_Idx > 0 and then B_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
            Gap : constant Adi.Core.Pixel_Type :=
              B.Geometry.Y - (A.Geometry.Y + A.Geometry.Height);
         begin
            --  Without <br> blocking, this would be max(20, 30) = 30.
            --  With <br>, p.margin_bottom=20 commits, then <br> adds a
            --  line height (~16), then h1.margin_top=30 collapses with
            --  no pending margin (br already committed) so adds 30.
            --  Total ≥ 30 + line_height ≈ 46+.
            Assert (Gap > 40.0,
                    "br stops collapse-through: gap > 40px (got" & Gap'Image & ")");
         end;
      end if;

      New_Line;
   end Test_Br_Stops_Collapse_Through;

   procedure Test_Pre_Line_Newline_Stops_Collapse_Through is
      --  A rendered newline inside white-space: pre-line is real content
      --  (it produces a visible line break), so it must commit pending
      --  margins. Otherwise the following block child can collapse-through
      --  with the previous sibling's bottom margin past content that
      --  should separate them.
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx, B_Idx : Natural := 0;
   begin
      Put_Line ("Test: pre-line rendered newline blocks margin collapse-through");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 400.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p { font-size: 16px; line-height: 1; margin: 0 0 20px 0; }" &
         "h1 { font-size: 16px; line-height: 1; margin: 30px 0 0 0; }" &
         "div { margin: 0; padding: 0; white-space: pre-line; }" &
         "</style>" &
         "<p>aaa</p>" & ASCII.LF &
         "<div>" & ASCII.LF &
         "  <h1>bbb</h1>" & ASCII.LF &
         "</div>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "aaa");
      B_Idx := Find_Text_Item_Index (W, "bbb");
      Assert (A_Idx > 0 and then B_Idx > 0,
              "pre-line newline stops collapse: both blocks exist");

      if A_Idx > 0 and then B_Idx > 0 then
         declare
            A : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
            B : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (B_Idx));
            Gap : constant Adi.Core.Pixel_Type :=
              B.Geometry.Y - (A.Geometry.Y + A.Geometry.Height);
         begin
            --  With the rendered \n committing margins:
            --    p.bottom (20) + line_h (~16) + h1.top (30) ≈ 66.
            --  Without (bug): h1.top collapses past the \n with p.bottom,
            --    giving line_h + max(30, 20) ≈ 46.
            Assert (Gap > 55.0,
                    "pre-line newline stops collapse: gap > 55px (got" & Gap'Image & ")");
         end;
      end if;

      New_Line;
   end Test_Pre_Line_Newline_Stops_Collapse_Through;

   procedure Test_Hr_Margin_Collapse is
      --  <hr> margins must participate in the unified collapse model.
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      A_Idx, C_Idx : Natural := 0;

      function Find_Hr_Item_Index return Natural is
         use type Adi.Widget.Item_Kind;
      begin
         --  hr renders as a Panel_Item with very small height.
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item :=
                 Adi.Widget.Get_Item (+W, I);
            begin
               if It.Kind = Adi.Widget.Panel_Item
                 and then It.Geometry.Height > 0.0
                 and then It.Geometry.Height <= 3.0
                 and then It.Geometry.Width > 100.0
               then
                  return I;
               end if;
            end;
         end loop;
         return 0;
      end Find_Hr_Item_Index;
   begin
      Put_Line ("Test: <hr> participates in margin collapsing");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 400.0));

      --  Sibling collapse: <p m_bot=20><hr m_top=30> should be max(20, 30) = 30.
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>" &
         "p { font-size: 16px; line-height: 1; margin: 0 0 20px 0; }" &
         ".after { margin: 30px 0 0 0; }" &
         "hr { height: 1px; margin: 30px 0 30px 0; }" &
         "</style>" &
         "<p>aaa</p>" & ASCII.LF &
         "<hr>" & ASCII.LF &
         "<p class=""after"">ccc</p>");
      Adi.Widget.Build_Items (+W);

      A_Idx := Find_Text_Item_Index (W, "aaa");
      C_Idx := Find_Text_Item_Index (W, "ccc");
      declare
         Hr_Idx : constant Natural := Find_Hr_Item_Index;
      begin
         Assert (A_Idx > 0 and then C_Idx > 0 and then Hr_Idx > 0,
                 "hr collapse: text and hr items exist");

         if A_Idx > 0 and then C_Idx > 0 and then Hr_Idx > 0 then
            declare
               A  : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (A_Idx));
               H  : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (Hr_Idx));
               C  : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, Positive (C_Idx));
            begin
               --  Each line is 16px, its text as far over it as the other's.
               Assert (abs (H.Geometry.Y - 16.0 - 30.0) < 0.01,
                       "hr's top margin collapses:" & H.Geometry.Y'Image);
               Assert (abs (C.Geometry.Y - A.Geometry.Y - 46.0 - 1.0 - 30.0) < 0.01,
                       "and its bottom one, the rule as tall as its height:" & C.Geometry.Y'Image);
            end;
         end if;
      end;

      New_Line;
   end Test_Hr_Margin_Collapse;

   procedure Test_Default_Stylesheet is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      H1_Idx : Natural := 0;
      P_Idx  : Natural := 0;
   begin
      Put_Line ("Test: default stylesheet");

      --  Set_Default_Stylesheet_String / Get round-trip
      Adi.Widget.Html_View.Set_Default_Stylesheet_String
        (W, Default_CSS);
      Assert
        (Adi.Widget.Html_View.Get_Default_Stylesheet (W) = Default_CSS,
         "get default stylesheet returns set CSS text");

      --  Set_Default_Stylesheet from file path
      Adi.Widget.Html_View.Set_Default_Stylesheet
        (W, "examples/assets/html/default.css");
      Assert
        (Adi.Widget.Html_View.Get_Default_Stylesheet (W)'Length > 0,
         "set default stylesheet from file loads non-empty CSS");

      --  Set_Default_Stylesheet from bad path logs error, clears CSS
      Adi.Widget.Html_View.Set_Default_Stylesheet
        (W, "/nonexistent/path/bad.css");
      Assert
        (Adi.Widget.Html_View.Get_Default_Stylesheet (W)'Length = 0,
         "set default stylesheet from bad path clears CSS gracefully");

      --  Use string variant for remaining tests
      Adi.Widget.Html_View.Set_Default_Stylesheet_String
        (W, Default_CSS);

      --  Default heading size: h1 font size > p font size
      Adi.Widget.Html_View.Set_HTML
        (W, "<h1>Big</h1><p>Normal</p>");
      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Build_Items (+W);

      H1_Idx := Find_Text_Item_Index (W, "Big");
      P_Idx  := Find_Text_Item_Index (W, "Normal");
      Assert (H1_Idx > 0 and then P_Idx > 0,
              "default stylesheet h1 and p text items exist");
      if H1_Idx > 0 and then P_Idx > 0 then
         declare
            H1_It : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, Positive (H1_Idx));
            P_It  : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, Positive (P_Idx));
         begin
            Assert
              (Ref (H1_It.Computed_Style).Font_Size.Amount >
               Ref (P_It.Computed_Style).Font_Size.Amount,
               "default stylesheet h1 font-size > p font-size");
            --  h1 is 2em with body 16px = 32px; verify it's near 32px.
            Assert
              (Nearly_Equal
                 (Adi.Core.Pixel_Type (Ref (H1_It.Computed_Style).Font_Size.Amount),
                  32.0, 4.0),
               "default stylesheet h1 em resolves near 32px (2em * 16px)");
            Assert
              (Adi.Core.Pixel_Type (Ref (H1_It.Computed_Style).Font_Size.Amount) < 100.0,
               "default stylesheet h1 em does not resolve against viewport");
         end;
      end if;

      --  User CSS overrides defaults
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>h1 { font-size: 40px; }</style><h1>Custom</h1>");
      Adi.Widget.Build_Items (+W);

      H1_Idx := Find_Text_Item_Index (W, "Custom");
      Assert (H1_Idx > 0, "custom override h1 text item exists");
      if H1_Idx > 0 then
         declare
            It : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, Positive (H1_Idx));
         begin
            Assert
              (Ref (It.Computed_Style).Font_Size.Unit in Adi.CSS_Styles.Px | Adi.CSS_Styles.Dip,
               "user CSS override h1 font-size is in px");
            Assert
              (Nearly_Equal
                 (Adi.Core.Pixel_Type (Ref (It.Computed_Style).Font_Size.Amount),
                  40.0, 1.0),
               "user CSS overrides default h1 font-size to 40px");
         end;
      end if;

      --  Defaults survive Clear + re-set
      Adi.Widget.Html_View.Clear (W);
      Adi.Widget.Html_View.Set_HTML
        (W, "<h1>After</h1><p>Clear</p>");
      Adi.Widget.Build_Items (+W);

      H1_Idx := Find_Text_Item_Index (W, "After");
      P_Idx  := Find_Text_Item_Index (W, "Clear");
      Assert (H1_Idx > 0 and then P_Idx > 0,
              "defaults survive clear: h1 and p text items exist");
      if H1_Idx > 0 and then P_Idx > 0 then
         declare
            H1_It : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, Positive (H1_Idx));
            P_It  : constant Adi.Widget.Item :=
              Adi.Widget.Get_Item (+W, Positive (P_Idx));
         begin
            Assert
              (Ref (H1_It.Computed_Style).Font_Size.Amount >
               Ref (P_It.Computed_Style).Font_Size.Amount,
               "defaults survive clear: h1 still larger than p");
         end;
      end if;

      --  Set_Default_Stylesheet_String after Set_HTML triggers reparse
      declare
         W2 : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
         Idx : Natural := 0;
      begin
         Adi.Widget.Html_View.Set_HTML
           (W2, "<h1>Late</h1>");
         Adi.Widget.Set_Geometry
           (+W2, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
         Adi.Widget.Build_Items (+W2);
         Idx := Find_Text_Item_Index (W2, "Late");
         if Idx > 0 then
            declare
               Before : constant Float :=
                 Ref (Adi.Widget.Get_Item (+W2, Positive (Idx))
                        .Computed_Style).Font_Size.Amount;
            begin
               Adi.Widget.Html_View.Set_Default_Stylesheet_String
                 (W2, "h1 { font-size: 48px; }");
               Adi.Widget.Build_Items (+W2);
               Idx := Find_Text_Item_Index (W2, "Late");
               Assert (Idx > 0, "late default reparse: text item exists");
               if Idx > 0 then
                  declare
                     After : constant Float :=
                       Ref (Adi.Widget.Get_Item (+W2, Positive (Idx))
                              .Computed_Style).Font_Size.Amount;
                  begin
                     Assert
                       (After > Before,
                        "set default stylesheet string after set_html triggers reparse");
                  end;
               end if;
            end;
         end if;
      end;

      New_Line;
   end Test_Default_Stylesheet;

   --  A view parses the document's own CSS and every inline style
   --  attribute in it, on every Set_HTML. Two things must hold of what
   --  that leaves: nothing reaches a store that never releases, and
   --  nothing outlives the view.
   procedure Test_Parsing_A_Document_Leaves_Nothing_Behind is
      Before : constant Natural := Adi.CSS_Parser.Testing.Live_Sheets;

      --  One document per call, no two alike: a rule block the stores
      --  have seen already interns onto the entry it is already holding,
      --  so only distinct blocks show what a parse leaves behind.
      function Doc (N : Natural) return String is
        ("<style>p { color: rgb(" & Natural'Image (N) & ", 20, 30); }"
         & " .n { color: rgb(1," & Natural'Image (N) & ",3); }"
         & "</style>"
         & "<p class='n' style='color: rgb(11," & Natural'Image (N)
         & ", 13);'>one</p>"
         & "<p style='color: rgb(21, 22," & Natural'Image (N)
         & ");'>two</p>");

      Documents : constant := 8;
      Rules_Before : constant Natural :=
        Adi.CSS_Parser.Testing.Live_Rule_Sheets;

      Peak       : Natural := 0;
      After      : Natural := 0;
      Rules_Peak : Natural := 0;

      Rule_Sets_Before : Natural := 0;
      Styles_Before    : Natural := 0;
   begin
      Put_Line ("Test: parsing a document leaves nothing behind");

      declare
         W : constant Adi.Widget.Html_View.Html_View_Handle :=
           Adi.Widget.Html_View.Create_Handle;
         Doomed : Adi.Widget.Widget_Handle;
      begin
         Adi.Widget.Set_Geometry
           (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 300.0));

         --  A first document, so the measurement below starts with the
         --  view warm and every store it touches for other reasons
         --  already holding what it will hold.
         Adi.Widget.Html_View.Set_HTML (W, Doc (0));
         Adi.Widget.Build_Items (+W);

         Rule_Sets_Before := Adi.CSS_Styles.Interned_Rule_Sets;
         Styles_Before    := Adi.Widget_Styles.Interned_Styles;

         for N in 1 .. Documents loop
            Adi.Widget.Html_View.Set_HTML (W, Doc (N));
            Adi.Widget.Build_Items (+W);
         end loop;

         Put_Line ("  interned by" & Natural'Image (Documents)
                   & " distinct documents: rule sets"
                   & Natural'Image (Adi.CSS_Styles.Interned_Rule_Sets
                                    - Rule_Sets_Before)
                   & ", styles"
                   & Natural'Image (Adi.Widget_Styles.Interned_Styles
                                    - Styles_Before));
         Assert (Adi.CSS_Styles.Interned_Rule_Sets = Rule_Sets_Before,
                 "a document the view cascades itself interns no rule set");
         Assert (Adi.Widget_Styles.Interned_Styles = Styles_Before,
                 "and no style");

         Peak := Adi.CSS_Parser.Testing.Live_Sheets;
         Rules_Peak := Adi.CSS_Parser.Testing.Live_Rule_Sheets;

         Doomed := +W;
         Adi.Widget.Destroy (Doomed);
      end;
      Adi.Widget.Pump_Widget_Store;
      After := Adi.CSS_Parser.Testing.Live_Sheets;

      Put_Line ("  sheet impls live:" & Before'Image & " before,"
                & Peak'Image & " at peak," & After'Image & " after");
      Put_Line ("  rule sheets live:" & Rules_Before'Image & " before,"
                & Rules_Peak'Image & " at peak,"
                & Natural'Image (Adi.CSS_Parser.Testing.Live_Rule_Sheets)
                & " after");

      Assert (Peak <= Before,
              "cascading a document holds no sheet in the store");
      Assert (After = Before,
              "and a destroyed view leaves none of them behind");

      --  One per view for the document, and none for the inline styles:
      --  each of those is parsed into a sheet that dies with the call.
      Assert (Rules_Peak = Rules_Before + 1,
              "a view holds one rule sheet, for its document");
      Assert (Adi.CSS_Parser.Testing.Live_Rule_Sheets = Rules_Before,
              "and releases it with itself");

      New_Line;
   end Test_Parsing_A_Document_Leaves_Nothing_Behind;

   --  :root { font-size } is the document's rem base, and it reaches the
   --  view through the Rule_Sheet: Load_Rules copies it out of the
   --  parse metadata, Load_Combined_CSS reads it back, and every rem in
   --  the document resolves against it. A break anywhere on that seam
   --  changes no colour and fails no parse -- it silently re-sizes the
   --  whole document to the default 16px base.
   procedure Test_Root_Font_Size_Drives_Rem is
      W   : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;

      Rooted  : Adi.Core.Pixel_Type := 0.0;
      Default : Adi.Core.Pixel_Type := 0.0;

      --  The resolved font size of the paragraph, in pixels.
      function Probe_Font_Size return Adi.Core.Pixel_Type is
         It : constant Adi.Widget.Item :=
           Line_Item (W, Positive (Idx));
      begin
         return Adi.Core.Pixel_Type
           (Ref (It.Computed_Style).Font_Size.Amount);
      end Probe_Font_Size;
   begin
      Put_Line ("Test: :root font-size drives rem");

      Adi.Widget.Set_Geometry
        (+W, (X => 0.0, Y => 0.0, Width => 620.0, Height => 300.0));

      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>:root { font-size: 20px; } p { font-size: 2rem; }</style>" &
         "<p>remprobe</p>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "remprobe");
      Assert (Idx > 0, "the rem paragraph lays out to a text item");
      if Idx > 0 then
         Rooted := Probe_Font_Size;
         Put_Line ("  2rem against a 20px :root:"
                   & Adi.Core.Pixel_Type'Image (Rooted) & " px");
         Assert (Nearly_Equal (Rooted, 40.0),
                 "2rem resolves against the document's own :root font-size");
      end if;

      --  The same document with no :root block: the base falls back to
      --  16px, so the same rule resolves smaller. This is also what
      --  pins the seam being read afresh per document rather than left
      --  standing from the last one.
      Adi.Widget.Html_View.Set_HTML
        (W,
         "<style>p { font-size: 2rem; }</style><p>remprobe</p>");
      Adi.Widget.Build_Items (+W);

      Idx := Find_Text_Item_Index (W, "remprobe");
      Assert (Idx > 0, "the same paragraph without :root lays out too");
      if Idx > 0 then
         Default := Probe_Font_Size;
         Put_Line ("  2rem against the default base:"
                   & Adi.Core.Pixel_Type'Image (Default) & " px");
         Assert (Nearly_Equal (Default, 32.0),
                 "and against the default 16px base with no :root");
      end if;

      Assert (Rooted > Default + 4.0,
              "so a :root font-size is what separates the two");

      New_Line;
   end Test_Root_Font_Size_Drives_Rem;

   --  html and body are elements of their own: the parser makes one of
   --  each, as HTML's tree builder does, and each is a box, matched and
   --  cascaded once with its own attributes.
   procedure Test_Html_And_Body_Boxes is
      W  : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      LF : constant Character := ASCII.LF;

      procedure Load (Source : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, Source);
         Adi.Widget.Build_Items (+W);
      end Load;

      function Tree return String is
        (Adi.Widget.Html_View.Testing.Document_Tree (W, Whole => True));

      procedure Expect_Tree (Source, Expected, What : String) is
      begin
         Load (Source);
         Assert (Tree = Expected, What & ":" & LF & Tree & "expected:" & LF & Expected);
      end Expect_Tree;

      function At_Text (Needle : String) return Adi.Widget.Item is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " is drawn");
         return Line_Item (W, (if Idx > 0 then Idx else 1));
      end At_Text;

      procedure Expect_At (Needle : String; X, Y : Adi.Core.Pixel_Type; What : String) is
         G : constant Adi.Core.Rectangle := At_Text (Needle).Geometry;
      begin
         Assert (Nearly_Equal (G.X, X) and then Nearly_Equal (G.Y, Y),
                 What & ": at" & G.X'Image & G.Y'Image & ", not" & X'Image & Y'Image);
      end Expect_At;

      type Heights is array (1 .. 4) of Adi.Core.Pixel_Type;

      --  The panels of rgb(R, G, B).
      function Panels (R, G, B : Natural) return Natural is
         Count : Natural := 0;
      begin
         for I in 2 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
                 and then It.Has_Style_Override
                 and then Is_RGB (Ref (It.Style_Override).Background_Color, R, G, B)
               then
                  Count := Count + 1;
               end if;
            end;
         end loop;
         return Count;
      end Panels;

      --  Item 2 is the canvas, as wide and tall as the view, of rgb(R, G, B).
      function Canvas_Is (R, G, B : Natural) return Boolean is
         It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, 2);
      begin
         return Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item)
           and then It.Has_Style_Override
           and then Is_RGB (Ref (It.Style_Override).Background_Color, R, G, B)
           and then Nearly_Equal (It.Geometry.Width, 600.0)
           and then It.Geometry.Height >= 400.0;
      end Canvas_Is;
   begin
      Put_Line ("Test: html and body boxes");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      --  The tree.
      Expect_Tree
        ("<p>x</p>",
         "<html>" & LF & "  <head>" & LF & "  <body>" & LF & "    <p>" & LF & "      ""x""" & LF,
         "a fragment gets html, head and body");
      Expect_Tree
        ("", "<html>" & LF & "  <head>" & LF & "  <body>" & LF, "so does an empty source");
      Expect_Tree
        ("<!doctype html><title>t</title><meta charset=""u"">hello",
         "<html>" & LF & "  <head>" & LF & "    <meta charset=""u"">" & LF
         & "  <body>" & LF & "    ""hello""" & LF,
         "head's elements go to head; text starts the body");
      Expect_Tree
        ("<html class=a>" & LF & "<head></head>" & LF & "<body id=b><p>x</p></body></html><div>after</div>",
         "<html class=a>" & LF & "  <head>" & LF & "  <body id=b>" & LF & "    <p>" & LF
         & "      ""x""" & LF & "    <div>" & LF & "      ""after""" & LF,
         "white space before body is dropped; what follows </body> and </html> is body's");
      Expect_Tree
        ("<body class=a><p>x</p><body class=b id=c style='margin: 0'><p>y</p>",
         "<html>" & LF & "  <head>" & LF & "  <body class=a id=""c"" style=""margin: 0"">" & LF
         & "    <p>" & LF & "      ""x""" & LF & "    <p>" & LF & "      ""y""" & LF,
         "a second body gives the body the attributes it lacks");
      Expect_Tree
        ("x<html lang=en><body><div><html dir=rtl lang=fr></div>",
         "<html lang=en dir=""rtl"">" & LF & "  <head>" & LF & "  <body>" & LF
         & "    ""x""" & LF & "    <div>" & LF,
         "html start tags anywhere add to html");
      Expect_Tree
        ("<head><meta name=a></head><meta name=b><body><head><meta name=c>",
         "<html>" & LF & "  <head>" & LF & "    <meta name=a>" & LF & "    <meta name=b>" & LF
         & "  <body>" & LF & "    <meta name=c>" & LF,
         "head's elements after it go back into it, but not once body is open");
      Expect_Tree
        ("<base href=x><p>y</p>",
         "<html>" & LF & "  <head>" & LF & "    <base href=x>" & LF & "  <body>" & LF
         & "    <p>" & LF & "      ""y""" & LF,
         "base is void");

      --  One cascade each.
      Load ("<style>body { margin: 20px; border: 1px solid } html { padding: 5px }</style><p>one</p>");
      Expect_At ("one", 26.0, 26.0, "html's padding and body's margin and border once");
      Load ("<html><head><style>body { margin: 20px; border: 1px solid } html { padding: 5px }"
            & "</style></head><body><p>two</p></body></html>");
      Expect_At ("two", 26.0, 26.0, "with the tags, once too");
      Load ("<html class=k><style>:root.k { padding: 12px } html:not(.k) { margin: 40px }"
            & " body { margin: 0 }</style><p>root</p>");
      Expect_At ("root", 12.0, 12.0, ":root is the html element, with its classes");
      Load ("<style>.k { padding: 3px } body { margin: 9px }</style>"
            & "<body class=k style='margin: 0'><p>attrs</p>");
      Expect_At ("attrs", 3.0, 3.0, "body's class and style attribute");
      Load ("<style>body:first-child { margin: 50px } head + body { margin: 7px }</style><p>kin</p>");
      Expect_At ("kin", 7.0, 7.0, "head comes before body");
      Load ("<html style='font-size: 10px'><style>body { margin: 0 } p { font-size: 2rem;"
            & " line-height: 1; margin: 0 }</style><p>big</p><p>next</p>");
      Expect_At ("next", 0.0, 20.0, "rem is of html's font-size, its style attribute among it");

      --  Heights, margins and direction.
      Load ("<style>html { height: 200px } body { height: 50%; margin: 0 }"
            & " div { height: 50% } p { margin: 0 }</style><div></div><p>half</p>");
      Expect_At ("half", 0.0, 50.0, "body's percentage height is of html's, html's of the view");
      Load ("<style>body { height: 50%; margin: 0 } div { height: 50% } p { margin: 0 }</style>"
            & "<div></div><p>auto</p>");
      Expect_At ("auto", 0.0, 0.0, "and auto under an automatic html");
      Load ("<style>body { margin: 8px } p { margin: 30px 0 0 }</style><p>collapse</p>");
      Expect_At ("collapse", 8.0, 30.0, "body's margin collapses with its first child's");
      Load ("<style>html { margin-top: 10px } body { margin: 8px } p { margin: 30px 0 0 }</style>"
            & "<p>root</p>");
      Expect_At ("root", 8.0, 40.0, "not through html, which holds a context of its own");
      Load ("<style>html { display: inline; margin: 20px } body { margin: 0 }</style><p>inline</p>");
      Expect_At ("inline", 20.0, 20.0, "the root is a block whatever its display");

      --  The canvas.
      Load ("<style>body { background: #ff0000; margin: 50px }</style><p>c</p>");
      Assert (Canvas_Is (255, 0, 0) and then Panels (255, 0, 0) = 1,
              "body's background is the canvas's, and its box paints none");
      Load ("<style>html { background: #0000ff } body { background: #ff0000; margin: 50px }</style><p>c</p>");
      Assert (Canvas_Is (0, 0, 255) and then Panels (0, 0, 255) = 1 and then Panels (255, 0, 0) = 1,
              "html's background is the canvas's, and body paints its own");
      Load ("<body bgcolor='#00ff00'><p>c</p>");
      Assert (Canvas_Is (0, 255, 0), "body's bgcolor reaches the canvas");
      Load ("<style>body { background: #ff0000; display: none }</style><p>c</p>");
      Assert (Panels (255, 0, 0) = 0, "a body without a box gives the canvas nothing");

      --  Quirks mode: html fills the view, body html, less their margins.
      Adi.Widget.Html_View.Set_Quirks_Detection (W, True);
      Load ("<style>body { margin: 8px } div { height: 50% } p { margin: 0 }</style><div></div><p>q</p>");
      Expect_At ("q", 8.0, 200.0, "in quirks mode a percentage height is of body's filled height");
      Load ("<!doctype html><style>body { margin: 8px } div { height: 50% } p { margin: 0 }</style>"
            & "<div></div><p>s</p>");
      Expect_At ("s", 8.0, 8.0, "not in standards mode");

      --  The document's height, as Chromium has it: a taller one keeps its
      --  trailing margins; a short one, whose margins collapse through
      --  body's, is as tall as the view.
      declare
         procedure Expect_Height (Source : String; Want : Adi.Core.Pixel_Type; What : String) is
         begin
            Load ("<style>body { line-height: 20px }</style>" & Source);
            Assert (Nearly_Equal (Adi.Widget.Get_Scroll_Content_Height (+W), Want),
                    What & ":" & Adi.Widget.Get_Scroll_Content_Height (+W)'Image & " /=" & Want'Image);
         end Expect_Height;
      begin
         Expect_Height ("<style>body { margin: 8px }</style><div style='height: 1000px'></div>",
                        1016.0, "body's margins below a tall document");
         Expect_Height ("<style>body { margin: 10px } div { margin-bottom: 40px }</style>"
                        & "<div style='height: 1000px'></div>", 1050.0, "and its last child's");
         Expect_Height ("<style>body { margin: 0 } div { margin-bottom: 900px }</style><div>line</div>",
                        920.0, "a margin past the view through body");
         Expect_Height ("<style>body { margin: 20px 0 }</style><div style='height: 1000px'></div>",
                        1040.0, "top and bottom");
         Expect_Height ("<style>body { margin: 8px }</style><div style='margin-top: 30px'>x</div>",
                        400.0, "a first child's top margin collapses with body's");
         Expect_Height ("<style>body { margin: 0 }</style><div style='margin: 50px 0'>x</div>",
                        400.0, "both of them");
         Expect_Height ("<style>div { margin: 40px 0 }</style><div><div>x</div></div>",
                        400.0, "nested");
         Expect_Height ("<style>body { margin: 8px; overflow: hidden }</style>"
                        & "<div style='margin-top: 10px'>x</div>", 400.0, "under overflow");
      end;

      --  A flex body is filled without stretching its items; a table body
      --  is not filled.
      Load ("<style>body { margin: 10px; display: flex; flex-direction: column; line-height: 20px }"
            & " #a { flex: 1 }</style><div id=a>a</div><div>after</div>");
      Expect_At ("after", 10.0, 30.0, "a flex body's items keep their heights");
      Load ("<style>body { margin: 10px; display: table; line-height: 20px } #a { height: 100% }</style>"
            & "<div id=a>a</div><div>after</div>");
      Expect_At ("after", 10.0, 30.0, "a table body is not filled");

      --  What the fill takes is the view's, not the content's: the
      --  measured height is the content's whatever height the view had.
      Load ("<style>body { margin: 0; line-height: 20px } p { margin: 0 }</style><p>Short</p>");
      for H of Heights'(600.0, 100.0, 1000.0, 300.0) loop
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => H));
         Adi.Widget.Build_Items (+W);
         Assert (Nearly_Equal (Adi.Widget.Measure_Content (+W).Height, 20.0),
                 "the measured height leaves the fill out at" & H'Image & ":"
                 & Adi.Widget.Measure_Content (+W).Height'Image);
      end loop;
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));
      Adi.Widget.Html_View.Set_Quirks_Detection (W, False);
      New_Line;
   end Test_Html_And_Body_Boxes;

   --  The bounds an end tag, or a start tag closing an element, stops at
   --  however the open elements are found: an HTML end tag at an
   --  integration point, an SVG end tag at an HTML element, an implied
   --  li end at an SVG element, a breakout at an integration point; and
   --  an end tag of another name hashing alike closes nothing.
   procedure Test_End_Tag_Bounds is
      W  : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      LF : constant Character := ASCII.LF;

      procedure Expect_Tree (Source, Expected, What : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, Source);
         declare
            Got : constant String := Adi.Widget.Html_View.Testing.Document_Tree (W);
         begin
            Assert (Got = Expected, What & ":" & LF & Got & "expected:" & LF & Expected);
         end;
      end Expect_Tree;
   begin
      Put_Line ("Test: end tag bounds");
      Expect_Tree ("<div><svg><foreignObject><p>x</div>y",
         "<div>" & LF
         & "  <svg:svg>" & LF
         & "    <svg:foreignObject> ^" & LF
         & "      <p> ^" & LF
         & "        ""x"" ^" & LF
         & "        ""y"" ^" & LF,
         "an HTML end tag stops at an integration point");
      Expect_Tree ("<svg><g><foreignObject><div><svg><rect></g>w",
         "<svg:svg>" & LF
         & "  <svg:g> ^" & LF
         & "    <svg:foreignObject> ^" & LF
         & "      <div> ^" & LF
         & "        <svg:svg> ^" & LF
         & "          <svg:rect> ^" & LF
         & "            ""w"" ^" & LF,
         "an SVG end tag stops at an HTML element");
      Expect_Tree ("<ul><li><svg><foreignObject><li>z",
         "<ul>" & LF
         & "  <li>" & LF
         & "    <svg:svg>" & LF
         & "      <svg:foreignObject> ^" & LF
         & "        <li> ^" & LF
         & "          ""z"" ^" & LF,
         "an implied li end stops at an SVG element");
      Expect_Tree ("<svg><foreignObject><svg><g><p>q",
         "<svg:svg>" & LF
         & "  <svg:foreignObject> ^" & LF
         & "    <svg:svg> ^" & LF
         & "      <svg:g> ^" & LF
         & "    <p> ^" & LF
         & "      ""q"" ^" & LF,
         "a breakout stops at an integration point");
      --  Names whose hashes are the same are told apart.
      Expect_Tree ("<x@a@z>a</xaba;>b",
         "<x@a@z>" & LF
         & "  ""a""" & LF
         & "  ""b""" & LF,
         "an end tag of a name hashing alike closes nothing");
      New_Line;
   end Test_End_Tag_Bounds;

   --  Markup as pages write it, end tags left out, mis-nested or never
   --  finished: what shows, and where, by HTML's tree construction.
   procedure Test_Everyday_Markup is
      W  : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      LF : constant Character := ASCII.LF;

      function Place (Needle : String) return Adi.Core.Rectangle is
         Idx : constant Natural := Find_Text_Item_Index (W, Needle);
      begin
         Assert (Idx > 0, Needle & " is drawn");
         return Adi.Widget.Get_Item (+W, (if Idx > 0 then Idx else 1)).Geometry;
      end Place;

      procedure Load (Source : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, Source);
         Adi.Widget.Build_Items (+W);
      end Load;

      --  Source draws Expected, spaces apart.
      procedure Expect_Text (Source, Expected : String) is
         Got : Unbounded_String;
      begin
         Load (Source);
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            for C of To_String (Adi.Widget.Get_Item (+W, I).Text_Content) loop
               if C /= ' ' then
                  Append (Got, C);
               end if;
            end loop;
         end loop;
         Assert (Got = Expected, Source & " draws " & To_String (Got) & ", not " & Expected);
      end Expect_Text;

      --  In Source, First is drawn above Second, both as far from the
      --  left: neither is inside the other's padding.
      procedure Expect_Below (Source, First, Second : String) is
      begin
         Load ("<style>p, h1, h2, li, dt, dd, option, table, div { padding-left: 10px; display: block }</style>"
               & Source);
         Assert (Place (First).Y < Place (Second).Y and then Nearly_Equal (Place (First).X, Place (Second).X),
                 Source & ":" & Place (First).X'Image & Place (Second).X'Image);
      end Expect_Below;

      procedure Expect_Tree (Source, Expected : String) is
      begin
         Load (Source);
         declare
            Got : constant String := Adi.Widget.Html_View.Testing.Document_Tree (W);
         begin
            Assert (Got = Expected, Source & ":" & LF & Got & "expected:" & LF & Expected);
         end;
      end Expect_Tree;
   begin
      Put_Line ("Test: everyday markup");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      --  Implied end tags.
      Expect_Below ("<p>One<p>Two", "One", "Two");
      Expect_Below ("<p>One<div>Two</div>", "One", "Two");
      Expect_Below ("<p><span>One<h2>Two</h2>", "One", "Two");
      Expect_Below ("<h1>One<h2>Two</h2>", "One", "Two");
      Expect_Below ("<dl><dt>One<dd>Two<dt>Three</dl>", "One", "Two");
      Expect_Below ("<dl><dt>One<dd>Two<dt>Three</dl>", "Two", "Three");
      Expect_Below ("<select><option>One<option>Two</select>", "One", "Two");
      Expect_Below ("<ul><li><p>One<li><p>Two</ul>", "One", "Two");
      Expect_Tree ("<button><p>a<button>b", "<button>" & LF & "  <p>" & LF & "    ""a""" & LF
                   & "<button>" & LF & "  ""b""" & LF);
      Expect_Tree ("<div/>a", "<div/>" & LF & "  ""a""" & LF);
      Expect_Tree ("<form><div></form>a", "<form>" & LF & "  <div>" & LF & "    ""a""" & LF);

      --  Text that starts no tag, and tags and comments that never end.
      Expect_Text ("<p>FOO <", "FOO<");
      Expect_Text ("<p>a < b, 3<4, </ i>x", "a<b,3<4,x");
      Expect_Text ("<p>FOO<!-- a --!>BAZ", "FOOBAZ");
      Expect_Text ("<p>FOO<!-->BAZ<!--->QUX", "FOOBAZQUX");
      Expect_Text ("<p>FOO<!-- BAZ", "FOO");
      Expect_Text ("<p>FOO<a href='BAZ>QUX", "FOO");
      Expect_Text ("<p title=don't>FOO</p>BAZ", "FOOBAZ");

      --  Tables without their row groups, rows or cell ends.
      Load ("<style>table > tbody > tr > td { padding: 0 0 0 40px }</style>"
            & "<table><colgroup><col><col><td>One<td>Two<tr><td>Three</table>");
      Assert (Nearly_Equal (Place ("One").Y, Place ("Two").Y) and then Place ("One").X < Place ("Two").X,
              "cells without a row share one");
      Assert (Place ("Three").Y > Place ("One").Y and then Nearly_Equal (Place ("Three").X, Place ("One").X),
              "the next row's cell is under the first");
      Assert (Place ("One").X >= 40.0, "a sheet's tbody and tr select the ones implied");
      Load ("<table>stray<tr><td>cell<tr><b>bold</b></table>after");
      Assert (Place ("stray").Y < Place ("cell").Y and then Place ("bold").Y < Place ("cell").Y
              and then Place ("cell").Y < Place ("after").Y,
              "what a table cannot hold goes before it");
      Expect_Tree ("<table><form><input type=hidden><tr></table>",
                   "<table>" & LF & "  <form>" & LF & "  <input type=hidden>" & LF & "  <tbody>" & LF
                   & "    <tr>" & LF);

      Expect_Tree ("<table> <tr></table>", "<table>" & LF & "  "" """ & LF & "  <tbody>" & LF
                   & "    <tr>" & LF);
      Adi.Widget.Html_View.Set_Quirks_Detection (W, True);
      Expect_Tree ("<p>a<table></table>", "<p>" & LF & "  ""a""" & LF & "  <table>" & LF);
      Adi.Widget.Html_View.Set_Quirks_Detection (W, False);

      --  An end tag that is none of head's, body's, html's or br's comes
      --  before the head.
      Load ("</s><head id=x>");
      Assert (Ada.Strings.Fixed.Index
                (Adi.Widget.Html_View.Testing.Document_Tree (W, Whole => True), "<head id=x>") > 0,
              "a stray end tag before the head leaves it its attributes");

      --  Mis-nested formatting: an element open across a block is opened
      --  again in it, or after it.
      Expect_Tree ("<b>a<p>b</b>c", "<b>" & LF & "  ""a""" & LF & "<p>" & LF & "  <b>" & LF
                   & "    ""b""" & LF & "  ""c""" & LF);
      Expect_Tree ("<p><i class=x>a<p>b", "<p>" & LF & "  <i class=x>" & LF & "    ""a""" & LF
                   & "<p>" & LF & "  <i class=x>" & LF & "    ""b""" & LF);
      Expect_Tree ("<b>a<i>b</b>c</i>d", "<b>" & LF & "  ""a""" & LF & "  <i>" & LF & "    ""b""" & LF
                   & "<i>" & LF & "  ""c""" & LF & """d""" & LF);
      Expect_Tree ("<a href=1>a<a href=2>b", "<a href=1>" & LF & "  ""a""" & LF & "<a href=2>" & LF
                   & "  ""b""" & LF);
      Expect_Tree ("<table><td><b>x<td>y</table>", "<table>" & LF & "  <tbody>" & LF & "    <tr>" & LF
                   & "      <td>" & LF & "        <b>" & LF & "          ""x""" & LF
                   & "      <td>" & LF & "        ""y""" & LF);
      Expect_Tree ("<p><b><b><b><b>x<p>y", "<p>" & LF & "  <b>" & LF & "    <b>" & LF & "      <b>" & LF
                   & "        <b>" & LF & "          ""x""" & LF & "<p>" & LF & "  <b>" & LF & "    <b>" & LF
                   & "      <b>" & LF & "        ""y""" & LF);
      --  An object its table closed leaves its marker in the list.
      Expect_Tree ("<em><u><table><object></table><em id=1></u></em>x",
                   "<em>" & LF & "  <u>" & LF & "    <object>" & LF & "    <table>" & LF
                   & "    <em id=1>" & LF & "  ""x""" & LF);
      --  The parent a node is given last still hands its direction on.
      Load ("<b dir=rtl><div><p>one</p></b></div>");
      Assert (Place ("one").X > 300.0, "a block in a copied element is right to left as it is");

      --  A reference without its semicolon stays as written in a URL.
      Load ("<a href='?a=1&copy=2&amp;b'>link</a>");
      Assert (Adi.Widget.Html_View.Testing.Document_Link_Href (W, 1) = "?a=1&copy=2&b",
              Adi.Widget.Html_View.Testing.Document_Link_Href (W, 1));

      --  Elements whose content is text, shown or not.
      Expect_Text ("<textarea><b>a</b> &amp; b</textarea>c", "<b>a</b>&bc");
      Expect_Text ("<xmp><b>a</b> &amp;</xmp>c", "<b>a</b>&amp;c");
      Expect_Text ("<iframe><p>a</iframe><noembed><p>b</noembed><noframes><p>c</noframes>d", "d");
      Expect_Text ("<template><p>a</template>b", "b");
      Expect_Text ("<script>'<!--<script>'</script>'-->'</script>a", "a");
      Expect_Text ("<plaintext>a</plaintext><b>", "a</plaintext><b>");

      --  Newlines: CR LF and CR are read as LF; a CR written as a
      --  reference stays one, and draws nothing where spaces are kept.
      Expect_Tree ("<p id='a" & ASCII.CR & LF & "b'>c" & ASCII.CR & "d" & ASCII.CR & LF & "e&#13;f",
                   "<p id='a" & LF & "b'>" & LF & "  ""c" & LF & "d" & LF & "e" & ASCII.CR & "f""" & LF);
      Expect_Tree ("<pre>&#10;" & LF & "a</pre><textarea>&#x0a;b</textarea><listing>" & ASCII.CR & "c",
                   "<pre>" & LF & "  """ & LF & "a""" & LF & "<textarea>" & LF & "  ""b""" & LF
                   & "<listing>" & LF & "  ""c""" & LF);
      Expect_Tree ("<pre><b>" & LF & "a</b>", "<pre>" & LF & "  <b>" & LF & "    """ & LF & "a""" & LF);
      for Wraps in Boolean loop
         Load ("<p style='float: left; white-space: pre" & (if Wraps then "-wrap" else "")
               & "'>one&#13;two</p>");
         Assert (Nearly_Equal (Place ("two").Y, Place ("one").Y)
                 and then Nearly_Equal (Place ("two").X, Place ("one").X + Place ("one").Width),
                 "a carriage return kept takes no room, wrapping " & Wraps'Image);
      end loop;

      --  A br is an element: rules reach it, and siblings count it.
      Expect_Tree ("a<br class=b>c</br>", """a""" & LF & "<br class=b>" & LF & """c""" & LF & "<br>" & LF);
      Load ("<style>.off { display: none } br + b { margin-left: 50px } #tall { line-height: 90px }"
            & " i { float: left; height: 200px } .clear { clear: both; float: left }</style>"
            & "one<br class=off>two<br><b>three</b><br>four<br id=tall>five<i>zz</i><br class=clear>six");
      Assert (Nearly_Equal (Place ("two").Y, Place ("one").Y), "a br of display none does not break");
      Assert (Place ("three").Y > Place ("two").Y and then Place ("three").X >= 50.0, "a br is a sibling");
      Assert (Place ("five").Y - Place ("four").Y > 50.0, "a br's line-height raises its line");
      Assert (Place ("six").Y >= Place ("zz").Y + 200.0, "and its clear moves the next below the floats");
      Load ("<div style='display: flex'>one<br>two</div>");
      Assert (Place ("two").Y > Place ("one").Y and then Nearly_Equal (Place ("two").X, Place ("one").X),
              "in a flex container it is part of the text around it");
      New_Line;
   end Test_Everyday_Markup;

   --  U+0000 in a page, as HTML's tokenizer and tree builder read it: in
   --  text, dropped (a NUL character token is ignored in body); in
   --  foreign content's text and CDATA, U+FFFD, but dropped at an
   --  integration point, whose text HTML's rules take; in a tag's name, an
   --  attribute's name or value, and a style element's text, U+FFFD; in a
   --  comment or a script, nothing that shows. No NUL is left in the
   --  document, an inline svg's source, or a URI handed to a callback.
   procedure Test_NUL_In_Source is
      W   : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      LF  : constant Character := ASCII.LF;
      NUL : constant Character := ASCII.NUL;
      R   : constant String :=
        [Character'Val (16#EF#), Character'Val (16#BF#), Character'Val (16#BD#)];

      function No_NUL (S : String) return Boolean is
        (Ada.Strings.Fixed.Index (S, [1 => NUL]) = 0);

      procedure Expect_Tree (Source, Expected, What : String) is
      begin
         Adi.Widget.Html_View.Set_HTML (W, Source);
         declare
            Got : constant String := Adi.Widget.Html_View.Testing.Document_Tree (W);
         begin
            Assert (Got = Expected, What & ":" & LF & Got & "expected:" & LF & Expected);
         end;
      end Expect_Tree;

      --  No NUL in the document built from Source, its inline svgs'
      --  sources, nor in what it shows.
      procedure Expect_Clean (Source, What : String) is
         Clean : Boolean;
      begin
         Adi.Widget.Html_View.Set_HTML (W, Source);
         Adi.Widget.Build_Items (+W);
         Clean := No_NUL (Adi.Widget.Html_View.Testing.Document_Tree (W, Whole => True));
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            Clean := Clean and then No_NUL (To_String (Adi.Widget.Get_Item (+W, I).Text_Content));
         end loop;
         for K in 1 .. 8 loop
            Clean := Clean
              and then No_NUL (Adi.Widget.Html_View.Testing.Inline_SVG_Source (W, K));
         end loop;
         Assert (Clean, What & ": no NUL is left in the document or what it shows");
      end Expect_Clean;
   begin
      Put_Line ("Test: NUL in a page");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 400.0, Height => 300.0));

      Expect_Tree ("<p>n" & NUL & "m x</p>", "<p>" & LF & "  ""nm x""" & LF,
                   "a NUL in text is dropped");
      Expect_Tree ("<p>" & NUL & NUL & "</p>x", "<p>" & LF & """x""" & LF,
                   "a text of NULs alone makes no text");
      Expect_Tree ("<p>a&#0;b" & NUL & "</p>", "<p>" & LF & "  ""a" & R & "b""" & LF,
                   "a reference to zero is U+FFFD still");
      Expect_Tree ("<p>&" & NUL & "amp; &#" & NUL & "65; &l" & NUL & "t;</p>",
                   "<p>" & LF & "  ""&amp; &#65; &lt;""" & LF,
                   "a NUL ends a character reference before it is dropped");
      Expect_Tree (NUL & "<p>x</p>", "<p>" & LF & "  ""x""" & LF,
                   "a NUL before the body starts it, and is dropped");
      Expect_Tree ("<table><tr><td>a" & NUL & "b</td></tr></table>",
                   "<table>" & LF & "  <tbody>" & LF & "    <tr>" & LF & "      <td>" & LF
                   & "        ""ab""" & LF,
                   "in a table cell too");

      Expect_Tree ("<svg><g>a" & NUL & "b</g></svg>",
                   "<svg:svg>" & LF & "  <svg:g> ^" & LF & "    ""a" & R & "b"" ^" & LF,
                   "in foreign content's text it is U+FFFD");
      Expect_Tree ("<svg><desc>a" & NUL & "b</desc></svg>",
                   "<svg:svg>" & LF & "  <svg:desc> ^" & LF & "    ""ab"" ^" & LF,
                   "at an integration point, HTML's text: dropped");
      Expect_Tree ("<svg><g><![CDATA[a" & NUL & "b]]></g></svg>",
                   "<svg:svg>" & LF & "  <svg:g> ^" & LF & "    ""a" & R & "b"" ^" & LF,
                   "in foreign CDATA, U+FFFD");
      Expect_Tree ("<svg><desc><![CDATA[a" & NUL & "b]]></desc></svg>",
                   "<svg:svg>" & LF & "  <svg:desc> ^" & LF & "    ""ab"" ^" & LF,
                   "in CDATA at an integration point, dropped");
      Expect_Tree ("<svg><g a" & NUL & "b=""c" & NUL & "d""/></svg>",
                   "<svg:svg>" & LF & "  <svg:g a" & R & "b=""c" & R & "d""> ^" & LF,
                   "in a foreign attribute's name and value, U+FFFD");

      Expect_Tree ("<p title=""a" & NUL & "b"" lang='c" & NUL & "' dir=e" & NUL & "f>x</p>",
                   "<p title=""a" & R & "b"" lang='c" & R & "' dir=e" & R & "f>" & LF
                   & "  ""x""" & LF,
                   "in an attribute value, quoted or not, U+FFFD");
      Expect_Tree ("<p a" & NUL & "b=1>x</p>",
                   "<p a" & R & "b=1>" & LF & "  ""x""" & LF,
                   "in an attribute's name, U+FFFD");
      Expect_Tree ("<p" & NUL & ">x</p" & NUL & ">y",
                   "<p" & R & ">" & LF & "  ""x""" & LF & """y""" & LF,
                   "in a tag's name, U+FFFD: an element of another name, its end tag closing it");
      Expect_Tree ("<p>x</p" & NUL & ">y",
                   "<p>" & LF & "  ""x""" & LF & "  ""y""" & LF,
                   "which does not close a p");

      Adi.Widget.Html_View.Set_HTML (W, "<img alt=""a" & NUL & "b"">");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "a" & R & "b") > 0,
              "an img's alt text shows its NUL as U+FFFD");
      Adi.Widget.Html_View.Set_HTML (W, "<img alt=""&" & NUL & "amp;"">");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "&" & R & "amp;") > 0,
              "and a NUL ends a reference in it too");
      Adi.Widget.Html_View.Set_HTML
        (W, "<style>p::before { content: ""a" & NUL & "b"" }</style><p>x</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Find_Text_Item_Index (W, "a" & R & "b") > 0,
              "a style element's NUL is U+FFFD in the sheet");

      Expect_Tree ("<p>a<!--x" & NUL & "y-->b</p>", "<p>" & LF & "  ""a""" & LF & "  ""b""" & LF,
                   "a comment's NUL shows nowhere");
      Expect_Tree ("<script>a" & NUL & "b</script><p>c</p>", "<p>" & LF & "  ""c""" & LF,
                   "nor a script's");

      Expect_Clean ("<p>abc" & NUL, "a NUL at the end");
      Expect_Clean ("<p" & NUL, "a NUL in a tag the source ends in");
      Expect_Clean ("<p title=""" & NUL, "in a value the source ends in");
      Expect_Clean ([1 => NUL], "a NUL alone");
      Expect_Clean ("<" & NUL & "p>x", "a NUL after <");
      Expect_Clean ("<!DOCTYPE ht" & NUL & "ml><p>x" & NUL & "<?a" & NUL & "?><!" & NUL & ">",
                    "in a doctype, a processing instruction and a declaration");
      Expect_Clean ("<svg><foreignObject><p>a" & NUL & "</p></foreignObject>"
                    & "<style>g{fill:red" & NUL & "}</style></svg>",
                    "in an svg's foreignObject and style");
      Expect_Clean ("<svg>" & NUL & NUL & "</svg>", "in an svg's text");
      Expect_Clean ("<svg><g a=""" & NUL & """></g></svg" & NUL & ">x", "in an svg's tags");

      --  Every URI the view hands the application: resources (linked and
      --  imported sheets), assets (images, from attributes and from url()
      --  in sheets, style attributes and imported sheets), links.
      declare
         Asked : Unbounded_String;

         function Resource
           (Self : Adi.Widget.Html_View.Html_View_Handle; URI : String) return String
         is
            pragma Unreferenced (Self);
         begin
            Append (Asked, URI & LF);
            if Ada.Strings.Fixed.Index (URI, "e") > 0 then
               return "@import ""i" & NUL & ".css""; div { background: url(j" & NUL & ".png) }";
            end if;
            return "li { list-style-image: url(q" & NUL & ".png) }";
         end Resource;

         function Asset
           (Self : Adi.Widget.Html_View.Html_View_Handle; URI : String)
           return Adi.Widget.Html_View.Asset_Result
         is
            pragma Unreferenced (Self);
         begin
            Append (Asked, URI & LF);
            return (State => Adi.Widget.Html_View.Failed);
         end Asset;

         Links : Boolean := True;
      begin
         Adi.Widget.Html_View.Set_On_Load_Resource (W, Resource'Unrestricted_Access);
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (W, Asset'Unrestricted_Access);
         Adi.Widget.Html_View.Set_HTML
           (W, "<base href=""http://h" & NUL & "/x/"">"
               & "<link rel=stylesheet href=""e" & NUL & "f.css"">"
               & "<style>@import ""a" & NUL & "b.css""; @import url(c" & NUL & "d.css);"
               & " p { background-image: url(g" & NUL & ".png) }"
               & " ul { list-style-image: url(h" & NUL & ".png) }</style>"
               & "<img src=""a" & NUL & ".png""><img srcset=""b" & NUL & ".png 1x, c.png 2x"">"
               & "<a href=""k" & NUL & """>x</a><object data=""l" & NUL & """></object>"
               & "<embed src=""m" & NUL & """>"
               & "<svg><image href=""n" & NUL & ".png"" width=""4"" height=""4""/></svg>"
               & "<p style=""background-image: url(o" & NUL & ".png)"">p</p>"
               & "<ul><li>i</li></ul><div>d</div>");
         Adi.Widget.Build_Items (+W);
         for I in 1 .. Adi.Widget.Html_View.Testing.Document_Link_Count (W) loop
            Links := Links and then No_NUL (Adi.Widget.Html_View.Testing.Document_Link_Href (W, I));
         end loop;
         Assert (Length (Asked) > 0 and then No_NUL (To_String (Asked)) and then Links,
                 "no URI handed to a callback, nor a link, holds a NUL:" & LF & To_String (Asked));
         Adi.Widget.Html_View.Set_On_Load_Resource (W, null);
         Adi.Widget.Html_View.Set_On_Load_Asset_Result (W, null);
      end;
      New_Line;
   end Test_NUL_In_Source;

   --  A box whose height a declared height, a min-height or a
   --  max-height decides: the automatic height first, holding the last
   --  child's bottom margin where that margin cannot collapse with the
   --  box's own, then the limits (CSS 2.1 8.3.1, 10.6.3, 10.7; the
   --  values are Chromium's).
   procedure Test_Height_Limits_And_Margins is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Kid : constant String := "<div style='margin-bottom: 30px; height: 100px'></div>";

      procedure Expect_Next (Box_Style, What : String; Want : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (W, "<style>body { margin: 0; line-height: 20px }</style>"
               & "<div style='" & Box_Style & "'>" & Kid & "</div><p style='margin: 0'>next</p>");
         Adi.Widget.Build_Items (+W);
         declare
            Idx : constant Natural := Find_Text_Item_Index (W, "next");
            Y   : constant Adi.Core.Pixel_Type :=
              (if Idx = 0 then -1.0 else Adi.Widget.Get_Item (+W, Idx).Geometry.Y);
         begin
            Assert (Nearly_Equal (Y, Want), What & ":" & Y'Image & " /=" & Want'Image);
         end;
      end Expect_Next;
   begin
      Put_Line ("Test: height limits and the last child's margin");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 600.0, Height => 400.0));

      Expect_Next ("display: flow-root; min-height: 10px", "a formatting context holds the margin", 130.0);
      Expect_Next ("overflow: hidden; min-height: 10px", "overflow too", 130.0);
      Expect_Next ("display: flow-root; min-height: 115px", "a min-height under it", 130.0);
      Expect_Next ("display: flow-root; min-height: 140px", "a min-height over it", 140.0);
      Expect_Next ("display: flow-root; max-height: 110px", "a max-height cuts it off", 110.0);
      Expect_Next ("border-bottom: 2px solid; min-height: 10px", "bottom border holds it", 132.0);
      Expect_Next ("min-height: 10px", "a plain block lets it collapse through", 130.0);
      Expect_Next ("min-height: 10px; margin-bottom: 20px", "with its own", 130.0);
      Expect_Next ("min-height: 100px", "a min-height that adds nothing", 130.0);
      Expect_Next ("min-height: 115px", "one that adds closes the box, the margin inside", 115.0);
      Expect_Next ("min-height: 115px; margin-bottom: 20px", "its own margin after", 135.0);
      Expect_Next ("max-height: 110px", "a max-height that cuts nothing", 130.0);
      Expect_Next ("max-height: 50px", "one that cuts", 50.0);
      Expect_Next ("height: 120px", "a declared height", 120.0);

      --  The root holds a formatting context: body's bottom margin is in
      --  html's height whatever its min-height.
      Adi.Widget.Html_View.Set_HTML
        (W, "<!doctype html><style>html { min-height: 100% } body { margin: 10px }</style>"
            & "<div style='height: 1000px'></div>");
      Adi.Widget.Build_Items (+W);
      Assert (Nearly_Equal (Adi.Widget.Get_Scroll_Content_Height (+W), 1020.0),
              "html's min-height keeps body's margin:"
              & Adi.Widget.Get_Scroll_Content_Height (+W)'Image);
      New_Line;
   end Test_Height_Limits_And_Margins;

   --  The document's text as Select_All and Selected_Text give it.
   procedure Test_Selected_Text is
      package HV renames Adi.Widget.Html_View;
      use type HV.Testing.Layout_Pass_Counter;
      LF : constant Character := ASCII.LF;
      HT : constant Character := ASCII.HT;
      W  : constant HV.Html_View_Handle := HV.Create_Handle;

      procedure Lay_Out (Width : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => Width, Height => 400.0));
         Adi.Widget.Build_Items (+W);
      end Lay_Out;

      procedure Expect
        (HTML, Want, What : String; Width : Adi.Core.Pixel_Type := 600.0) is
      begin
         HV.Set_HTML (W, HTML);
         Lay_Out (Width);
         HV.Select_All (W);
         Assert (HV.Selected_Text (W) = Want, What & ": """ & HV.Selected_Text (W) & """");
      end Expect;

      CJK  : constant String := WW_Encode.Encode (Wide_Wide_String'("漢字仮名交じり文の折り返しを確かめる"));
      RTL  : constant String := WW_Encode.Encode (Wide_Wide_String'("שלום abc 12 עולם"));
      Code : constant String := "<code style='padding: 0 4px; background: red'>";
      Line : constant String :=
        "<p>one two <b>three</b> four " & Code & "five six</code> seven "
        & "<span style='display: inline-block'>eight</span> <a href='x'>nine</a> ten, eleven</p>";
      Said : constant String := "one two three four five six seven eight nine ten, eleven";
   begin
      Put_Line ("Test: selected text");

      Expect ("<p>one <b>two</b> th<i>ree</i> <i> four</i></p>", "one two three four",
              "inline elements add nothing");
      Expect ("<p>run " & Code & "ls  -l</code>, " & Code & "cd</code>now</p>", "run ls -l, cdnow",
              "nor do padded ones");
      Expect (Line, Said, "a sentence on one line");
      for Width in 4 .. 16 loop
         Expect (Line, Said, "wrapped at" & Integer'Image (Width * 10),
                 Adi.Core.Pixel_Type (Width * 10));
      end loop;
      for Width in 1 .. 8 loop
         Expect ("<p>aa <b style='font-size: 32px'>bb </b>cc <a href='x' style='font-size: 9px'> dd</a> ee</p>",
                 "aa bb cc dd ee", "spaces between fonts, wrapped at" & Integer'Image (Width * 25),
                 Adi.Core.Pixel_Type (Width * 25));
      end loop;
      for Width in 1 .. 4 loop
         Expect ("<p>aa <code style='white-space: pre'>b  b</code> cc</p>", "aa b  b cc",
                 "a space before preserved text, wrapped at" & Integer'Image (Width * 25),
                 Adi.Core.Pixel_Type (Width * 25));
      end loop;
      Expect ("<p>" & CJK & "</p>", CJK, "CJK wrapped", 60.0);
      Expect ("<p style='white-space: pre-wrap; overflow-wrap: anywhere'>onelongword  two</p>",
              "onelongword  two", "a word cut over lines", 30.0);
      Expect ("<p style='overflow-wrap: anywhere'>a onelongword <b>anotherlongword</b> two</p>",
              "a onelongword anotherlongword two", "words cut over lines", 30.0);
      Expect ("<p>a<br>b <br><br> c<br></p>", "a" & LF & "b" & LF & LF & "c", "br");
      Expect ("<pre>a  b" & LF & "<b> c</b>d" & ASCII.CR & LF & LF & "e" & LF & "</pre>",
              "a  b" & LF & " cd" & LF & LF & "e", "pre across spans");
      Expect ("<pre>a" & ASCII.CR & "b" & ASCII.CR & LF & "c</pre>", "a" & LF & "b" & LF & "c",
              "a CR alone is a newline");
      for Width in 0 .. 9 loop
         Expect ("<pre><span>if</span> <span>(x)</span>" & LF & "  <span>y;</span>  <b>  z</b></pre>",
                 "if (x)" & LF & "  y;    z", "preserved spaces, wrapped at" & Integer'Image (3 + Width * 13),
                 Adi.Core.Pixel_Type (3 + Width * 13));
      end loop;
      for Width in 0 .. 9 loop
         Expect ("<p style='white-space: pre-wrap'>  if" & ASCII.HT & "(x)   <b> y </b>  z" & LF & LF
                 & ASCII.HT & ASCII.HT & "end  " & LF & "f</p>",
                 "  if" & ASCII.HT & "(x)    y   z" & LF & LF & ASCII.HT & ASCII.HT & "end  " & LF & "f",
                 "preserved text that wraps, at" & Integer'Image (3 + Width * 13),
                 Adi.Core.Pixel_Type (3 + Width * 13));
      end loop;
      Expect ("<p style='white-space: pre-line'>a  b" & LF & " c</p>", "a b" & LF & "c", "pre-line");
      Expect ("<div><div> a </div></div><div>b<div>c</div>d</div><p>e</p><p>f</p><div>g</div>",
              "a" & LF & "b" & LF & "c" & LF & "d" & LF & LF & "e" & LF & LF & "f" & LF & LF & "g",
              "blocks and paragraphs");
      Expect ("<ul><li>a<li>b<ol style='list-style-position: inside'><li>c</ol></ul>",
              "a" & LF & "b" & LF & "c", "lists, without their markers");
      Expect ("<table><caption>t</caption><tr><th>a<td>b<td><tr><td><td>c <b>d</b></table>x",
              "t" & LF & "a" & HT & "b" & HT & LF & HT & "c d" & LF & "x", "a table");
      Expect ("<table><caption style='caption-side: bottom'>t</caption><tr><td>a</table>x",
              "t" & LF & "a" & LF & "x", "a caption below its table, in document order");
      Expect ("<div>a</div><div style='position: absolute; top: 0'>b</div><div>c</div>",
              "a" & LF & "b" & LF & "c", "an absolute box, in document order");
      Expect ("<style>.g::before { content: 'g ' } .g::after { content: ' g' }</style>"
              & "<p class='g'>a<span style='visibility: hidden'> b<br></span>"
              & "<span style='opacity: 0'>c</span><span style='display: none'>d</span>e"
              & " <img alt='f' src='x'> h</p>",
              "ae h", "what is hidden, generated or an alt text is left out");
      Expect ("<style>.c::before { display: block; content: '' }</style>"
              & "<p>one <span class='c'>two</span></p><p>three </p>four <br> five",
              "one two" & LF & LF & "three" & LF & LF & "four" & LF & "five",
              "a generated block does not join the words around it");
      Expect ("<p dir='rtl'>" & RTL & "</p>", RTL, "right to left, in logical order");
      Expect ("<details><summary>s</summary><div>t</div></details>", "s", "a closed details");
      Expect ("<details open>t</details>", "t", "a made summary is no text of the page");
      Expect ("", "", "an empty document");

      HV.Set_HTML (W, "<p>one <b>two</b></p><table><tr><td>a<td>three four</table>");
      Lay_Out (600.0);
      Assert (HV.Selected_Text (W) = "", "nothing is selected at first");
      HV.Testing.Select_Between (W, "e", "a");
      Assert (HV.Selected_Text (W) = "e two" & LF & LF & "a",
              "from one text to another: """ & HV.Selected_Text (W) & """");
      HV.Testing.Select_Between (W, "ree", "ee f");
      Assert (HV.Selected_Text (W) = "ree f",
              "within a text: """ & HV.Selected_Text (W) & """");

      Expect ("<style>details:not([open]) b { color: red }</style>"
              & "<details><summary>s</summary><div>a b</div></details>", "s", "closed");
      declare
         Passes : constant HV.Testing.Layout_Pass_Counter := HV.Testing.Layout_Pass_Count (W);
         Box    : constant Adi.Core.Rectangle := HV.Testing.Document_Link_Geometry (W, 1);
      begin
         HV.Select_All (W);
         Adi.Widget.Build_Items (+W);
         Assert (HV.Testing.Layout_Pass_Count (W) = Passes, "selecting lays nothing out");
         Adi.Widget.On_Mouse_Down (+W, Box.X + 2.0, Box.Y + 2.0, Adi.Core.Left_Button, 1);
         Adi.Widget.On_Mouse_Up (+W, Box.X + 2.0, Box.Y + 2.0, Adi.Core.Left_Button);
         HV.Select_All (W);
         Assert (HV.Selected_Text (W) = "s", "as last laid out");
         Lay_Out (300.0);
         Assert (HV.Selected_Text (W) = "s" & LF & "a b",
                 "the selection outlives a resize and a details opened");
         HV.Set_Default_Stylesheet_String (W, "p { color: red }");
         Lay_Out (300.0);
         Assert (HV.Selected_Text (W) = "", "not the document read again");
         HV.Select_All (W);
         HV.Set_HTML (W, "<p>new</p>");
         Lay_Out (300.0);
         Assert (HV.Selected_Text (W) = "", "nor replaced");
      end;

      declare
         Refused : Boolean := False;

         function Asset (Self : HV.Html_View_Handle; URI : String) return HV.Asset_Result is
            pragma Unreferenced (URI);
         begin
            Refused := HV.Selected_Text (Self) = "not reached";
            return (State => HV.Pending);
         exception
            when HV.Document_Busy =>
               Refused := True;
               return (State => HV.Pending);
         end Asset;
      begin
         HV.Set_On_Load_Asset_Result (W, Asset'Unrestricted_Access);
         HV.Set_HTML (W, "<img src='a.png'><p>new</p>");
         Lay_Out (300.0);
         Assert (Refused, "a callback under layout is refused the text");
         HV.Set_On_Load_Asset_Result (W, null);
      end;

      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Assert (Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO)), "the dummy driver starts");
      declare
         use Adi.SDL.Events;

         function Takes (Key : SDL_Scancode; Mods : SDL_Keymod) return Boolean is
           (Adi.Widget.Takes_Key (+W, Key, Mods));
      begin
         Assert (Adi.OS.Set_Clipboard_Text ("before"), "the clipboard takes text");
         Adi.Widget.On_Key_Down (+W, SDL_SCANCODE_C, SDL_KMOD_CTRL, False);
         Assert (Adi.OS.Get_Clipboard_Text = "before", "Ctrl+C copies no empty selection");
         Adi.Widget.On_Key_Down (+W, SDL_SCANCODE_A, SDL_KMOD_CTRL, False);
         Adi.Widget.On_Key_Down (+W, SDL_SCANCODE_C, SDL_KMOD_CTRL, False);
         Assert (Adi.OS.Get_Clipboard_Text = "new", "Ctrl+A, Ctrl+C copies the document");
         Assert (Takes (SDL_SCANCODE_A, SDL_KMOD_CTRL) and then Takes (SDL_SCANCODE_C, SDL_KMOD_CTRL)
                 and then not Takes (SDL_SCANCODE_C, 0)
                 and then not Takes (SDL_SCANCODE_SPACE, 0)
                 and then not Takes (SDL_SCANCODE_DOWN, 0)
                 and then not Takes (SDL_SCANCODE_PAGEDOWN, 0),
                 "the other keys scroll");
      end;
      New_Line;
   end Test_Selected_Text;

   use type Adi.Core.Rectangle;
   package Panel_Vectors is new Ada.Containers.Vectors (Positive, Adi.Core.Rectangle);

   --  The panels lying under the selected text of W.
   function Highlights
     (W : Adi.Widget.Html_View.Html_View_Handle) return Panel_Vectors.Vector is
   begin
      return Result : Panel_Vectors.Vector do
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget.Get_Item (+W, I).Part = Adi.Widget.Selected_Part then
               Result.Append (Adi.Widget.Get_Item (+W, I).Geometry);
            end if;
         end loop;
      end return;
   end Highlights;

   procedure Test_Find is
      package HV renames Adi.Widget.Html_View;
      use all type HV.Find_Step;
      W : constant HV.Html_View_Handle := HV.Create_Handle;

      function U (Text : Wide_Wide_String) return String is (WW_Encode.Encode (Text));

      procedure Show (HTML : String; Width : Adi.Core.Pixel_Type := 600.0) is
      begin
         HV.Set_HTML (W, HTML);
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => Width, Height => 400.0));
         Adi.Widget.Build_Items (+W);
      end Show;

      --  Finding Text selects Want, or finds nothing for "".
      procedure Expect
        (Text, Want, What : String; Step : HV.Find_Step := Find_Here)
      is
         Found : constant Boolean := HV.Find (W, Text, Step);
      begin
         Assert (Found = (Want /= "") and then HV.Selected_Text (W) = Want,
                 What & ": " & Found'Image & " """ & HV.Selected_Text (W) & """");
      end Expect;
   begin
      Put_Line ("Test: find");

      for Width in 1 .. 8 loop
         Show ("<p>so <b>One</b>" & ASCII.LF & "  T<i>w</i>o <a href='x'>three</a></p>",
               Adi.Core.Pixel_Type (Width * 25));
         Expect ("ONE twO th", "One Two th",
                 "over elements, wrapped at" & Integer'Image (Width * 25));
      end loop;
      Show ("<p>a <span style='visibility: hidden'>gone</span><span style='display: none'>gone</span></p>"
            & "<details><summary>s</summary>gone</details><p>b<br>c</p>");
      Expect ("gone", "", "hidden text");
      Expect ("b c", "", "over a br");
      Expect ("", "", "nothing");
      Show ("<p>" & U ("ÉTÉ Straße ПРИВЕТ İ x") & "</p>");
      Expect (U ("été"), U ("ÉTÉ"), "accents");
      Expect (U ("привет"), U ("ПРИВЕТ"), "Cyrillic");
      Expect ("X", "x", "after a letter whose lower case is shorter");
      Expect ("ete", "", "an accent counts");
      Show ("<p>a" & Character'Val (16#C3#) & "B</p>");
      Expect ("b", "B", "after a byte that is no character");

      declare
         NBSP : constant String := U ([1 => Wide_Wide_Character'Val (16#A0#)]);
         Kept : constant String := "A" & NBSP & "km";
      begin
         Show ("<p>&nbsp;A&nbsp;km a KM&nbsp;</p>");
         Expect ("a km", Kept, "a space finds a no-break space, copied as it is");
         Expect ("a" & NBSP & "km", "a KM", "which finds a space", Find_Next);
         Expect ("a" & NBSP & "km", Kept, "and itself", Find_Next);
         Expect ("", "", "from the top");
         Expect (" a", NBSP & "A", "one that starts the text");
         Expect ("m" & NBSP, "M" & NBSP, "one that ends it", Find_Previous);
      end;

      --  Told apart by their case.
      Show ("<p>the THE</p><div style='position: absolute; top: 0'>The</div><p>tHe thin</p>");
      Expect ("th", "th", "the first");
      Expect ("the", "the", "typed on, the same");
      Expect ("the", "THE", "the next", Find_Next);
      Expect ("the", "The", "in document order", Find_Next);
      Expect ("the", "tHe", "the last", Find_Next);
      Expect ("the", "the", "around the end", Find_Next);
      Expect ("the", "tHe", "around the start", Find_Previous);
      Expect ("the", "The", "the previous", Find_Previous);
      Expect ("thin", "thin", "typed on, to the next that matches");
      Expect ("thing", "", "no more");
      Expect (" thin", "thin", "a space before it");
      Expect (" thin", "thin", "alone, the next is itself", Find_Next);
      Expect (" thin", "thin", "and the previous", Find_Previous);

      HV.Set_Selectable (W, False);
      Expect ("thin", "thin", "in a view not selectable");
      Adi.Widget.Build_Items (+W);
      Assert (not Highlights (W).Is_Empty, "where it shows");
      Expect ("", "", "and goes");
      HV.Set_Selectable (W, True);

      Show ("<p>top</p><div style='height: 1000px'></div><p>needle</p>");
      Expect ("needle", "needle", "below a view that does not scroll");
      Assert (Nearly_Equal (Adi.Widget.Get_Scroll_Offset_Y (+W), 0.0), "which stays where it is");

      Adi.Widget.Set_Part_Style
        (+W, Adi.Widget.Main_Part,
         Adi.Widget_Styles.From
           (Adi.CSS_Styles.Style_Rules'
              (Overflow_Y => Adi.CSS_Styles.Set (Adi.CSS_Styles.Overflow_Auto), others => <>)).Build);
      Show ("<p>Word</p><div style='height: 1000px'></div><p>wOrd</p>"
            & "<div style='height: 1000px'></div><p>woRd</p>");
      Adi.Widget.Set_Scroll_Offset_Y (+W, 900.0);
      Expect ("word", "wOrd", "from the view's position");
      Assert (Nearly_Equal (Adi.Widget.Get_Scroll_Offset_Y (+W), 900.0), "which it is in already");
      for Step in HV.Find_Step range Find_Next .. Find_Previous loop
         Expect ("word", (if Step = Find_Next then "woRd" else "wOrd"), "another", Step);
         Adi.Widget.Build_Items (+W);
         Assert (Highlights (W).Last_Index = 1
                 and then Highlights (W).First_Element.Y >= 0.0
                 and then Highlights (W).First_Element.Y + Highlights (W).First_Element.Height <= 400.0,
                 "is scrolled to");
      end loop;
      New_Line;
   end Test_Find;

   --  CSS Text 3, 5.4: a soft hyphen shows, as a hyphen, only at the end
   --  of a line broken after it. The one test here with a font: the last,
   --  so that the others go on without.
   procedure Test_Soft_Hyphen is
      package HV renames Adi.Widget.Html_View;
      W   : constant HV.Html_View_Handle := HV.Create_Handle;
      Shy : constant String := [Character'Val (16#C2#), Character'Val (16#AD#)];
      --  A word with U+2010, which another face draws.
      Other : constant String :=
        WW_Encode.Encode (Wide_Wide_String'(Wide_Wide_Character'Val (16#2010#) & "i"));

      type Texts is array (Positive range <>) of Unbounded_String;
      function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

      Ready : constant Boolean := Boolean (Adi.SDL.TTF.TTF_Init);
      --  A face whose hyphen is a hyphen-minus.
      Face : constant Adi.CSS_Styles.Font_Handle :=
        Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf", "Shy Sans")
      with Unreferenced;

      procedure Load (Markup : String) is
      begin
         HV.Set_HTML
           (W, "<style>body { margin: 0; font: 20px 'Shy Sans' } p { margin: 0 }</style>" & Markup);
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 800.0, Height => 600.0));
         Adi.Widget.Build_Items (+W);
      end Load;

      --  The text drawn, "~" for a soft hyphen, its lines apart by "|".
      function Lines return String is
         R    : Unbounded_String;
         Last : Adi.Core.Pixel_Type := 0.0;
         Hit  : Natural;
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Text_Item) then
                  if Length (R) > 0 and then abs (It.Geometry.Y - Last) > 8.0 then
                     Append (R, "|");
                  end if;
                  Last := It.Geometry.Y;
                  Append (R, It.Text_Content);
               end if;
            end;
         end loop;
         loop
            Hit := Index (R, Shy);
            exit when Hit = 0;
            Replace_Slice (R, Hit, Hit + 1, "~");
         end loop;
         return To_String (R);
      end Lines;

      function Text_Box (Needle : String) return Adi.Core.Rectangle is
        (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, Needle)).Geometry);

      --  The box painted red.
      function Red return Adi.Core.Rectangle is
      begin
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            declare
               It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
            begin
               if Adi.Widget."=" (It.Kind, Adi.Widget.Panel_Item) and then It.Has_Style_Override
                 and then Adi.CSS_Styles."="
                   (Ref (It.Style_Override).Background_Color, Adi.CSS_Styles.RGB (255, 0, 0))
               then
                  return It.Geometry;
               end if;
            end;
         end loop;
         return (others => 0.0);
      end Red;

      --  How wide Text is on a line of its own.
      function Wide (Text : String) return Adi.Core.Pixel_Type is
      begin
         Load ("<p style='white-space: nowrap'>" & Text & "</p>");
         return Text_Box (Text).Width;
      end Wide;

      --  Text in a block Width wide.
      function Para (Width : Adi.Core.Pixel_Type; Text : String; Style : String := "") return String is
        ("<p style='width:" & Integer'Image (Integer (Width)) & "px;" & Style & "'>" & Text & "</p>");

      procedure Expect (Markup, Want, What : String) is
      begin
         Load (Markup);
         Assert (Lines = Want, What & ": " & Lines);
      end Expect;

      Exam   : constant Adi.Core.Pixel_Type := Wide ("exam");
      Hyphen : constant Adi.Core.Pixel_Type := Wide ("exam-") - Exam;
      Whole  : constant Adi.Core.Pixel_Type := Wide ("example");
      Beside : constant Adi.Core.Pixel_Type :=
        Wide ("a" & Character'Val (16#C2#) & Character'Val (16#A0#) & "exam");
      Word   : constant String := "exam&shy;ple";
      Room   : constant Adi.Core.Pixel_Type := Exam + Hyphen + 1.0;
   begin
      Put_Line ("Test: soft hyphens");
      Assert (Ready, "SDL_ttf starts");
      Assert (Adi.Line_Breaks.Has_Break ("a" & Shy & "b")
              and then Adi.Line_Breaks.Next_Break ("a" & Shy & "b", 1) = 3
              and then Adi.Line_Breaks.Next_Break (Shy & "b", 1) = 2, "a break after one");
      Assert (not Adi.Line_Breaks.Has_Break ("a" & Shy)
              and then not Adi.Line_Breaks.Has_Break ("a" & Shy & ",")
              and then not Adi.Line_Breaks.Has_Break ([Character'Val (16#C3#), Character'Val (16#AD#), 'b']),
              "none at the end, before a comma, or after a letter that shares its last byte");

      Load ("<p style='white-space: nowrap'>" & Word & "</p>");
      Assert (abs (Text_Box ("exam").Width - Whole) < 0.5, "of no width in a line");
      Load ("exam<b>&shy;</b>ple");
      Assert (abs (Text_Box ("ple").X - Exam) < 0.5, "nor alone in an element:" & Text_Box ("ple").X'Image);

      Expect (Para (Whole + 1.0, Word), "exam~ple", "no break where the word fits");
      Expect (Para (Room, Word), "exam~-|ple", "a hyphen where the line breaks");
      Expect (Para (Room, Word & " " & Other & " " & Word),
              "exam~-|ple " & Other & "|exam~-|ple", "the face's own, whatever another face has");
      Expect (Para (Whole - 2.0, "exam&shy;i"), "exam~i", "nor where the word does, and a hyphen may not");
      Expect (Para (Beside + 1.0, "a " & Word), "a|exam~-|ple",
              "its width counts: without room for it the line breaks before");
      Expect (Para (Wide ("ab-cdef-") + 1.0, "ab&shy;cd&shy;ef&shy;gh"), "ab~cd~ef~-|gh", "the last that fits");
      Expect (Para (Beside + Hyphen + 1.0, "a " & Word), "a exam~-|ple", "a hyphen after a second word");
      Expect (Para (Room, "exam&shy; ple"), "exam~|ple", "none where it breaks at a space");
      Expect (Para (Room, Word, "white-space: nowrap") & Para (Room, Word, "white-space: pre"),
              "exam~ple|exam~ple", "no break in nowrap or pre");
      Expect (Para (Room, Word, "white-space: pre-wrap"), "exam~-|ple", "one in pre-wrap");
      Expect (Para (Beside + 1.0, "a exam&shy; ple", "white-space: pre-wrap"), "a exam~ |ple",
              "but none counted before its spaces");
      Expect (Para (Exam + 1.0, "exam&shy; ple", "white-space: pre-wrap; overflow-wrap: anywhere"),
              "exam~ |ple", "nor for a cut");
      Expect (Para (Beside + 1.0, "a exam&shy;&#9;ple", "white-space: pre-wrap"), "a exam~ |ple",
              "nor before a tab");
      Expect (Para (Wide ("mmmm") + 1.0, "ab&shy;mmmmmmmm", "overflow-wrap: break-word"),
              "ab~-|mmmm|mmmm", "it breaks there before a word is cut");
      Expect (Para (Exam + 1.0, "exam&shy;example", "overflow-wrap: anywhere"),
              "exa|m~-|exam|ple", "and a cut leaves it with a letter, and room for the hyphen");
      for Markup of Texts'
        [+"exam<b style='font-weight: normal'>&shy;</b>ple", +"exam&shy;<b style='font-weight: normal'>ple</b>",
         +"<b style='font-weight: normal'>exam&shy;</b>ple"]
      loop
         Expect (Para (Room, To_String (Markup)), "exam~-|ple", "at an element's edge");
         Expect (Para (Beside + 1.0, "a " & To_String (Markup)), "a|exam~-|ple",
                 "its width counting there too");
      end loop;

      --  What is after it on the line, and the width the line is aligned by.
      Load (Para (200.0, "<a href='x' style='padding-right: 8px; background: rgb(255, 0, 0)'>"
                         & "abcdefghijkl exam&shy;</a>examexamexamexam", "text-align: right"));
      Assert (Lines = "abcdefghijkl exam~-|examexamexamexam", "beside the end of its element: " & Lines);
      declare
         Box  : constant Adi.Core.Rectangle := Text_Box ("exam" & Shy);
         Over : constant Adi.Core.Pixel_Type := Red.X + Red.Width;
      begin
         Assert (abs (Box.X + Box.Width - 192.0) < 0.6 and then abs (Over - 200.0) < 0.6,
                 "which goes on over the hyphen:" & Box.Width'Image & Over'Image);
      end;

      for Class in 1 .. 2 loop
         Load ("<div style='width: 0'><div style='float: left; background: rgb(255, 0, 0)"
               & (if Class = 2 then "; overflow-wrap: anywhere" else "") & "'>" & Word & "</div></div>");
         Assert ((if Class = 1 then abs (Red.Width - Exam - Hyphen) < 1.0 else Red.Width < Exam / 2.0),
                 "the min-content width:" & Class'Image & Red.Width'Image);
      end loop;

      Expect (Para (20.0, "<img src='gone' alt='" & Word & "'>"), "exam~-|ple", "in alt text, its box");
      Assert (abs (Text_Box ("exam").Width - Exam - Hyphen) < 0.5
              and then (for some I in 1 .. Adi.Widget.Item_Count (+W) =>
                          abs (Adi.Widget.Get_Item (+W, I).Geometry.Width - Exam - Hyphen) < 0.5
                          and then not Adi.Widget."="
                                     (Adi.Widget.Get_Item (+W, I).Kind, Adi.Widget.Text_Item)),
              "as wide as with the hyphen");

      --  Selected, copied and found: the soft hyphen is, the hyphen is not.
      Load (Para (Room, Word));
      HV.Select_All (W);
      Assert (HV.Selected_Text (W) = "exam" & Shy & "ple", "copied as it is: " & HV.Selected_Text (W));
      declare
         Box : constant Adi.Core.Rectangle := Text_Box ("exam");
         Mid : constant Adi.Core.Pixel_Type := Box.Y + Box.Height / 2.0;

         --  The text a drag selects from the start to X.
         function Dragged (X : Adi.Core.Pixel_Type) return String is
         begin
            Adi.Widget.Set_Pressed (+W, True);
            Adi.Widget.On_Mouse_Down (+W, 0.5, Mid, Adi.Core.Left_Button, 1);
            Adi.Widget.On_Mouse_Move (+W, X, Mid);
            Adi.Widget.On_Mouse_Up (+W, X, Mid, Adi.Core.Left_Button);
            Adi.Widget.Set_Pressed (+W, False);
            return HV.Selected_Text (W);
         end Dragged;
      begin
         Assert (Dragged (Exam + Hyphen) = "exam" & Shy, "a drag to the hyphen's end stops before the next line");
         Assert (Dragged (Exam - 1.0) in "exam" | "exam" & Shy, "and one to its letter's after that");
      end;
      for Width of Texts'[+"300", +Integer'Image (Integer (Room))] loop
         Load ("<p style='width:" & To_String (Width) & "px'>so Exam&shy;ple</p>");
         Assert (HV.Find (W, "example") and then HV.Selected_Text (W) = "Exam" & Shy & "ple",
                 "found across it, " & To_String (Width) & " wide: " & HV.Selected_Text (W));
         Adi.Widget.Build_Items (+W);
         declare
            Marked : Adi.Core.Pixel_Type := 0.0;
         begin
            for P of Highlights (W) loop
               Marked := Marked + P.Width;
            end loop;
            Assert (abs (Marked - Whole - (if Lines = "so Exam~ple" then 0.0 else Hyphen)) < 5.0,
                    "all of it highlighted:" & Marked'Image);
         end;
         Assert (HV.Find (W, "ex" & Shy & "ample"), "one in the text sought counts for nothing");
         Assert (HV.Find (W, "ple") and then HV.Selected_Text (W) = "ple", "nor before a match");
      end loop;
      New_Line;
   end Test_Soft_Hyphen;

   procedure Test_Selection_Highlight is
      package HV renames Adi.Widget.Html_View;
      use type HV.Testing.Layout_Pass_Counter;
      W : constant HV.Html_View_Handle := HV.Create_Handle;

      procedure Show (HTML : String; Width : Adi.Core.Pixel_Type := 600.0) is
      begin
         HV.Set_HTML (W, "<style>body { margin: 0; font-size: 20px }</style>" & HTML);
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => Width, Height => 400.0));
         Adi.Widget.Build_Items (+W);
      end Show;

      procedure Select_From (First, Last : String) is
      begin
         HV.Testing.Select_Between (W, First, Last);
         Adi.Widget.Build_Items (+W);
      end Select_From;

      function Text_Box (Needle : String) return Adi.Core.Rectangle is
        (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, Needle)).Geometry);

      function Right_Of (R : Adi.Core.Rectangle) return Adi.Core.Pixel_Type is (R.X + R.Width);

      procedure Expect (Got, Left, Right : Adi.Core.Pixel_Type; Panel_Right : Adi.Core.Pixel_Type;
                        What : String) is
      begin
         Assert (Nearly_Equal (Got, Left, 1.0) and then Nearly_Equal (Panel_Right, Right, 1.0),
                 What & ":" & Got'Image & " .." & Panel_Right'Image
                 & " /=" & Left'Image & " .." & Right'Image);
      end Expect;

      procedure Expect (Panel : Adi.Core.Rectangle; Left, Right : Adi.Core.Pixel_Type; What : String) is
      begin
         Expect (Panel.X, Left, Right, Right_Of (Panel), What);
      end Expect;

      P : Panel_Vectors.Vector;
   begin
      Put_Line ("Test: selection highlight");

      Show ("<div>one two <b>three</b></div>");
      Assert (Highlights (W).Is_Empty, "nothing selected, nothing highlighted");
      declare
         Passes : constant HV.Testing.Layout_Pass_Counter := HV.Testing.Layout_Pass_Count (W);
         First  : constant Positive := Find_Text_Item_Index (W, "one");
      begin
         HV.Select_All (W);
         Assert (Adi.Widget.Is_Dirty (+W), "selecting repaints");
         Adi.Widget.Build_Items (+W);
         P := Highlights (W);
         Assert (HV.Testing.Layout_Pass_Count (W) = Passes, "without a layout");
         Assert (P.Last_Index = 1, "words side by side share a panel");
         Expect (P (1), Text_Box ("one").X, Right_Of (Text_Box ("three")), "over all of them");
         Assert (P (1).Y = Text_Box ("one").Y
                 and then Nearly_Equal (P (1).Height, Text_Box ("one").Height, 0.01),
                 "as tall as their line");
         Assert (Adi.Widget.Get_Item (+W, First).Part = Adi.Widget.Selected_Part
                 and then Find_Text_Item_Index (W, "one") = First + 1,
                 "drawn just before the text");
      end;

      Show ("<div>one two three four</div>", 100.0);
      Select_From ("two", "three");
      P := Highlights (W);
      Assert (P.Last_Index = 2, "a panel a line:" & P.Last_Index'Image);
      Assert (P (1).Y + P (1).Height = P (2).Y, "the lines' panels meet");

      Show ("<p style='margin: 0; line-height: 1.5'>one <span style='font-size: 10px'>two</span>"
            & " <big style='font-size: 25px'>three</big> x<sup>2</sup><br>four</p>");
      HV.Select_All (W);
      Adi.Widget.Build_Items (+W);
      P := Highlights (W);
      Assert (P.Last_Index = 2 and then P (1).Y = 0.0 and then P (1).Height > 37.0
              and then P (2) = (0.0, P (1).Height, Text_Box ("four").Width, 30.0),
              "one panel a line, as tall as it, whatever its fonts");

      --  Its edges fall between two pixels.
      Show ("<p style='margin: 0; font-size: 15px; line-height: 27.5px'>a<br>one "
            & "<span style='font-size: 10px'>two</span></p>");
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 1.0, Width => 600.0, Height => 400.0));
      Select_From ("one", "two");
      P := Highlights (W);
      Assert (P.Last_Index = 1, "and where that is:" & P'Image);

      Show ("<div>A<span>BC</span>D</div><p>ABCD</p>");
      Select_From ("BCD", "BC");
      P := Highlights (W);
      Assert (P.Last_Index = 1, "one panel in a word");
      Expect (P (1), Text_Box ("ABCD").X + Text_Box ("BC").X - Text_Box ("A").X,
              Text_Box ("ABCD").X + Right_Of (Text_Box ("BC")) - Text_Box ("A").X,
              "part of a word");

      declare
         Word   : constant String := WW_Encode.Encode (Wide_Wide_String'("שלום"));
         Letter : constant String := WW_Encode.Encode (Wide_Wide_String'("ש"));
         Next   : constant String := WW_Encode.Encode (Wide_Wide_String'("גד"));
         Box    : Adi.Core.Rectangle;
      begin
         Show ("<div>" & Word & "</div>");
         Select_From (Letter, Letter);
         Box := Text_Box (Word);
         P := Highlights (W);
         Assert (P.Last_Index = 1 and then Nearly_Equal (Right_Of (P (1)), Right_Of (Box), 1.0)
                 and then P (1).Width > 0.0 and then P (1).Width < 0.6 * Box.Width,
                 "the first letter right to left is at the right");
         Show ("<div dir='rtl'>" & Word & " <b>" & Next & "</b></div>");
         Select_From (Word, Next);
         P := Highlights (W);
         Assert (P.Last_Index = 1 and then Nearly_Equal (P (1).X, Text_Box (Next).X, 1.0)
                 and then Nearly_Equal (Right_Of (P (1)), Right_Of (Text_Box (Word)), 1.0),
                 "words right to left share a panel");
      end;

      Show ("<table cellspacing='6'><tr><td>a<td>b</table>");
      Select_From ("a", "b");
      P := Highlights (W);
      Assert (P.Last_Index = 2 and then Right_Of (P (1)) + 5.0 <= P (2).X, "a panel a cell");

      Show ("<div style='overflow: hidden; width: 40px; height: 20px; white-space: nowrap'>"
            & "one two three</div>");
      Select_From ("one", "three");
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            Assert (It.Part /= Adi.Widget.Selected_Part
                    or else (It.Has_Clip and then It.Clip.Width = 40.0),
                    "a clipped text's panel is clipped with it");
         end;
      end loop;

      Show ("<div>one<span style='display: inline-block; overflow: hidden; vertical-align: top'>two</span></div>");
      Select_From ("one", "two");
      P := Highlights (W);
      Assert (P.Last_Index = 2 and then P (1).Y = P (2).Y, "one clipped apart has its own");
      New_Line;
   end Test_Selection_Highlight;

   --  Neighbouring selected words under a translucent colour, drawn by the
   --  software renderer: panels that meet, with no gap and no overlap.
   procedure Test_Highlight_Pixels is
      package HV renames Adi.Widget.Html_View;
      use Adi.SDL;
      use Adi.SDL.Surface;
      use Adi.CSS_Styles;
      W     : constant HV.Html_View_Handle := HV.Create_Handle;
      Win   : Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Selection", (300.0, 80.0));
      Frame : SDL_Surface_Ptr;
      Band  : Panel_Vectors.Vector;

      procedure Capture
        (Win : Adi.Window.Window_Handle; Renderer : Adi.SDL.Render.SDL_Renderer_Ptr)
      is
         pragma Unreferenced (Win);
      begin
         if Frame /= null then
            SDL_DestroySurface (Frame);
         end if;
         Frame := Adi.SDL.Render.SDL_RenderReadPixels (Renderer, Rect => null);
      end Capture;

      function Red (X, Y : Integer) return Integer is
         R, G, B, A : aliased Uint8 := 0;
      begin
         return (if Boolean (SDL_ReadSurfacePixel
                               (Frame, Interfaces.C.int (X), Interfaces.C.int (Y), R'Access, G'Access, B'Access, A'Access))
                 then Integer (R) else -1);
      end Red;
   begin
      Put_Line ("Test: selection pixels");
      HV.Set_HTML
        (W, "<style>body { margin: 7.3px; background: white; font-size: 17px;"
            & " color: rgba(0, 0, 0, 0) }"
            --  White images over black: the highlight lies over them.
            & " div, i { background: linear-gradient(white, white) 0 0/9px 9px, black }</style>"
            & "<div>one two <i>three</i> four</div>");
      Adi.Widget.Set_Part_Style
        (+W, Adi.Widget.Selected_Part,
         Adi.Widget_Styles.From
           (Style_Rules'(Background_Color => Set_Bg (RGBA (0, 0, 255, 0.5)), others => <>)).Build);
      Adi.Window.Set_Enforce_Layout_Min_Size (Win, False);
      Adi.Window.Set_Root (Win, +W);
      Adi.Window.Connect_Post_Render (Win, Capture'Unrestricted_Access);
      Adi.Window.Render (Win);
      HV.Select_All (W);
      Adi.Window.Render (Win);
      Band := Highlights (W);
      Assert (Band.Last_Index > 1, "a background between the words parts their panels");
      declare
         X1    : constant Integer := Integer (Band.First_Element.X);
         X2    : constant Integer := Integer (Band.Last_Element.X + Band.Last_Element.Width) - 1;
         Y     : constant Integer := Integer (Band.First_Element.Y + 3.0);
         Shade : constant Integer := Red (X1, Y);
      begin
         Assert (Shade in 120 .. 135, "the colour is blended once:" & Shade'Image);
         Assert (X2 > X1 + 100 and then (for all X in X1 .. X2 => Red (X, Y) = Shade),
                 "an even band");
         Assert (Red (X1 - 1, Y) = 255 and then Red (X2 + 1, Y) = 255, "and nothing beside it");
      end;
      SDL_DestroySurface (Frame);
      Adi.Window.Destroy (Win);
      New_Line;
   end Test_Highlight_Pixels;

   procedure Test_Selection_By_Pointer is
      package HV renames Adi.Widget.Html_View;
      use type HV.Testing.Layout_Pass_Counter;
      LF     : constant Character := ASCII.LF;
      W      : constant HV.Html_View_Handle := HV.Create_Handle;
      Clicks : Natural := 0;

      procedure On_Link (Self : HV.Html_View_Handle; Href : String) is
         pragma Unreferenced (Self, Href);
      begin
         Clicks := Clicks + 1;
      end On_Link;

      procedure Show (HTML : String; Width : Adi.Core.Pixel_Type := 600.0) is
      begin
         HV.Set_HTML (W, "<style>body { margin: 0; font-size: 20px }</style>" & HTML);
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => Width, Height => 400.0));
         Adi.Widget.Build_Items (+W);
      end Show;

      function Text_Box (Needle : String) return Adi.Core.Rectangle is
        (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, Needle)).Geometry);

      --  The pointer at the start or the end of the item showing Needle.
      type End_Kind is (Start, Stop);

      function X_Of (Needle : String; Side : End_Kind) return Adi.Core.Pixel_Type is
        (if Side = Start then Text_Box (Needle).X + 1.0
         else Text_Box (Needle).X + Text_Box (Needle).Width - 1.0);
      function Y_Of (Needle : String) return Adi.Core.Pixel_Type is
        (Text_Box (Needle).Y + Text_Box (Needle).Height / 2.0);

      procedure Press (X, Y : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Set_Pressed (+W, True);
         Adi.Widget.On_Mouse_Down (+W, X, Y, Adi.Core.Left_Button, 1);
      end Press;

      procedure Release (X, Y : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.On_Mouse_Up (+W, X, Y, Adi.Core.Left_Button);
         Adi.Widget.Set_Pressed (+W, False);
      end Release;

      procedure Drag (From : String; From_Side : End_Kind; To : String; To_Side : End_Kind) is
      begin
         Press (X_Of (From, From_Side), Y_Of (From));
         Adi.Widget.On_Mouse_Move (+W, X_Of (To, To_Side), Y_Of (To));
         Release (X_Of (To, To_Side), Y_Of (To));
      end Drag;

      procedure Expect (Want, What : String) is
      begin
         Assert (HV.Selected_Text (W) = Want, What & ": """ & HV.Selected_Text (W) & """");
      end Expect;
   begin
      Put_Line ("Test: selection by pointer");
      HV.Connect_Link_Click (W, On_Link'Unrestricted_Access);

      Show ("<p style='margin: 0'>one two three</p><p style='margin: 0'>four <a href='x'>five</a> six</p>");
      declare
         Passes : constant HV.Testing.Layout_Pass_Counter := HV.Testing.Layout_Pass_Count (W);
      begin
         Drag ("one", Start, "two", Stop);
         Expect ("one two", "a drag selects");
         Drag ("four", Stop, "three", Start);
         Expect ("three" & LF & LF & "four", "backwards and over lines too");
         Drag ("five", Start, "six", Stop);
         Expect ("five six", "from a link");
         Assert (Clicks = 0, "which it does not follow");
         Adi.Widget.Build_Items (+W);
         Assert (HV.Testing.Layout_Pass_Count (W) = Passes, "without a layout");
      end;

      Press (X_Of ("five", Start), Y_Of ("five"));
      Adi.Widget.On_Mouse_Move (+W, X_Of ("five", Start) + 3.0, Y_Of ("five") + 3.0);
      Release (X_Of ("five", Start) + 3.0, Y_Of ("five") + 3.0);
      Assert (Clicks = 1, "a press moved within the threshold follows it");
      Expect ("", "and clears the selection");

      Press (X_Of ("one", Start), Y_Of ("one"));
      Release (X_Of ("one", Start), Y_Of ("one"));
      Adi.SDL.Events.SDL_SetModState (Adi.SDL.Events.SDL_KMOD_SHIFT);
      Press (X_Of ("two", Stop), Y_Of ("two"));
      Release (X_Of ("two", Stop), Y_Of ("two"));
      Expect ("one two", "Shift+press moves the end");
      Press (X_Of ("five", Stop), Y_Of ("five"));
      Release (X_Of ("five", Stop), Y_Of ("five"));
      Assert (Clicks = 1, "and follows no link");
      Press (X_Of ("one", Stop), Y_Of ("one"));
      Release (X_Of ("one", Stop), Y_Of ("one"));
      Expect ("one", "again from where it started");
      Adi.SDL.Events.SDL_SetModState (0);

      Adi.Widget.On_Mouse_Down (+W, 1.0, 1.0, Adi.Core.Right_Button, 1);
      Expect ("one", "a right press leaves it");
      Press (590.0, 390.0);
      Release (590.0, 390.0);
      Expect ("", "a press on empty space clears it");
      Press (590.0, 390.0);
      Adi.Widget.On_Mouse_Move (+W, X_Of ("five", Start), Y_Of ("five"));
      Expect ("five six", "a drag from there starts at the nearest text");
      Adi.Widget.Set_Pressed (+W, False);
      Adi.Widget.On_Mouse_Move (+W, X_Of ("one", Start), Y_Of ("one"));
      Expect ("five six", "and ends with the press, its release unseen");
      Press (590.0, 390.0);
      Adi.Widget.On_Mouse_Move (+W, X_Of ("five", Start), Y_Of ("five"));

      --  The document replaced under a held button.
      Show ("<p>new text</p>");
      Adi.Widget.On_Mouse_Move (+W, 300.0, 5.0);
      Adi.Widget.On_Mouse_Move (+W, X_Of ("new", Start), Y_Of ("new"));
      Expect ("", "a new document ends the drag");
      Release (300.0, 5.0);

      Adi.SDL.Events.SDL_SetModState (Adi.SDL.Events.SDL_KMOD_SHIFT);
      Press (X_Of ("text", Start), Y_Of ("text"));
      Release (X_Of ("text", Start), Y_Of ("text"));
      Expect ("", "Shift+press with nothing to extend starts there");
      Adi.SDL.Events.SDL_SetModState (0);

      declare
         Word : constant String := WW_Encode.Encode (Wide_Wide_String'("שלום"));
      begin
         Show ("<p>" & Word & "</p>");
         Press (X_Of (Word, Stop), Y_Of (Word));
         Adi.Widget.On_Mouse_Move (+W, X_Of (Word, Start), Y_Of (Word));
         Expect (Word, "right to left, from the right edge to the left");
         Release (X_Of (Word, Start), Y_Of (Word));
      end;

      --  A press anywhere on a letter of several characters, then a drag
      --  to the end of the text, takes it whole or not at all.
      declare
         type Letters is array (Positive range <>) of Unbounded_String;
         function Of_Text (T : Wide_Wide_String) return Unbounded_String is
           (To_Unbounded_String (WW_Encode.Encode (T)));
      begin
         for Letter of Letters'
           (Of_Text ("e" & Wide_Wide_Character'Val (16#301#)),
            Of_Text ([Wide_Wide_Character'Val (16#5E9#), Wide_Wide_Character'Val (16#5C1#),
                      Wide_Wide_Character'Val (16#5B8#)]),
            Of_Text ([Wide_Wide_Character'Val (16#1F469#), Wide_Wide_Character'Val (16#200D#),
                      Wide_Wide_Character'Val (16#1F467#)]))
         loop
            declare
               L : constant String := To_String (Letter);
               Split : Unbounded_String;
            begin
               Show ("<p>" & L & "</p><p>end</p>");
               for K in 0 .. 10 loop
                  Press (Text_Box (L).X + Text_Box (L).Width * Adi.Core.Pixel_Type (K) / 10.0, Y_Of (L));
                  Adi.Widget.On_Mouse_Move (+W, X_Of ("end", Stop), Y_Of ("end"));
                  Release (X_Of ("end", Stop), Y_Of ("end"));
                  if HV.Selected_Text (W) not in L & LF & LF & "end" | "end" then
                     Append (Split, K'Image & " [" & HV.Selected_Text (W) & "]");
                  end if;
               end loop;
               Assert (Length (Split) = 0, "a letter is not split: " & L & To_String (Split));
            end;
         end loop;
      end;

      Show ("<div style='overflow: hidden; height: 24px; line-height: 24px'>in<br>cut</div>"
            & "<div style='margin-top: 24px'>out</div>");
      Press (X_Of ("in", Start), Y_Of ("in"));
      Adi.Widget.On_Mouse_Move (+W, 500.0, 30.0);
      Expect ("in", "what is clipped away is passed over");
      Release (0.0, 0.0);

      Show ("<div style='line-height: 60px'>up<br>low</div>");
      Press (X_Of ("up", Start), 1.0);
      Adi.Widget.On_Mouse_Move (+W, 500.0, 59.0);
      Expect ("up", "a line is reached over all its height");
      Adi.Widget.On_Mouse_Move (+W, 500.0, 61.0);
      Expect ("up" & LF & "low", "up to the next");
      Release (500.0, 61.0);

      Show ("<div style='line-height: 12px'>up<br>low</div>");
      Press (X_Of ("up", Start), 1.0);
      Adi.Widget.On_Mouse_Move (+W, 500.0, 11.0);
      Expect ("up", "where lines overlap, by their height too");
      Adi.Widget.Build_Items (+W);
      Assert (Highlights (W).First_Element.Y = Adi.Core.Pixel_Type'Rounding (Text_Box ("up").Y)
              and then Highlights (W).First_Element.Height >= 23.0,
              "with all of the text highlighted");
      Release (500.0, 11.0);

      Show ("<div style='line-height: 0'>flat</div>");
      Drag ("flat", Start, "flat", Stop);
      Expect ("flat", "one of no height too");

      Show ("<style>a:hover { color: red }</style><p><a href='x'>link</a> text more</p>");
      Adi.Widget.Set_Hovered (+W, True);
      Adi.Widget.Build_Items (+W);
      declare
         Passes : HV.Testing.Layout_Pass_Counter;
      begin
         Press (X_Of ("more", Stop), Y_Of ("more"));
         Adi.Widget.On_Mouse_Move (+W, X_Of ("text", Stop), Y_Of ("text"));
         Adi.Widget.Build_Items (+W);
         Passes := HV.Testing.Layout_Pass_Count (W);
         Adi.Widget.On_Mouse_Move (+W, X_Of ("link", Start), Y_Of ("link"));
         Adi.Widget.Set_Hovered (+W, False);
         Adi.Widget.Build_Items (+W);
         Assert (HV.Testing.Layout_Pass_Count (W) = Passes, "a drag over a link restyles nothing");
         Adi.Widget.Set_Hovered (+W, True);
         Release (X_Of ("link", Start), Y_Of ("link"));
         Adi.Widget.Build_Items (+W);
         Assert (HV.Testing.Layout_Pass_Count (W) /= Passes, "its release does");
         Expect ("link text more", "and the selection stays");
         Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 60.0, Height => 400.0));
         Adi.Widget.Build_Items (+W);
         Expect ("link text more", "over a resize too");
         Assert (Highlights (W).Last_Index > 1, "highlighted on each line");
      end;
      New_Line;
   end Test_Selection_By_Pointer;

   procedure Test_Link_At is
      package HV renames Adi.Widget.Html_View;
      W : constant HV.Html_View_Handle := HV.Create_Handle;

      function Box (Needle : String) return Adi.Core.Rectangle is
        (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, Needle)).Geometry);

      --  The link in the middle of G, moved by DX and DY.
      function At_Middle
        (G : Adi.Core.Rectangle; DX, DY : Adi.Core.Pixel_Type := 0.0) return String is
        (HV.Link_At (W, G.X + G.Width / 2.0 + DX, G.Y + G.Height / 2.0 + DY));

      procedure Expect (Got, Want, What : String) is
      begin
         Assert (Got = Want, What & ": """ & Got & """");
      end Expect;
   begin
      Put_Line ("Test: Link_At");
      Expect (HV.Link_At (HV.Null_Html_View_Handle, 0.0, 0.0), "", "no view");
      Expect (HV.Link_At (W, 5.0, 5.0), "", "no document");
      HV.Set_HTML
        (W, "<style>body { margin: 0; font-size: 20px }</style>"
            & "<a href='../a b?c#d'>first<br>second</a> plain"
            & "<div style='height: 600px'></div><a href='far'>third</a>");
      Expect (HV.Link_At (W, 5.0, 5.0), "", "not laid out yet");
      --  Away from the origin: the point is not relative to the view.
      Adi.Widget.Set_Geometry (+W, (X => 100.0, Y => 50.0, Width => 300.0, Height => 200.0));
      Adi.Widget.Build_Items (+W);

      Expect (At_Middle (Box ("first")), "../a b?c#d", "on a link, as written");
      Expect (At_Middle (Box ("second")), "../a b?c#d", "on its second line");
      Expect (At_Middle (Box ("first"), DX => 150.0), "", "beside it");
      Expect (At_Middle (Box ("plain")), "", "on the text after it");

      Adi.Widget.Set_Scroll_Offset_Y (+W, 500.0);
      Adi.Widget.Build_Items (+W);
      Assert (Adi.Widget.Get_Scroll_Offset_Y (+W) > 400.0, "the view scrolled");
      Expect (At_Middle (Box ("third")), "far", "scrolled, where the link shows");
      Expect (HV.Link_At (W, 105.0, 60.0), "", "and not where one was");

      Adi.Widget.Set_Part_Style
        (+W, Adi.Widget.Main_Part,
         Adi.Widget_Styles.From
           (Adi.CSS_Styles.Style_Rules'
              (Overflow_Y => Adi.CSS_Styles.Set (Adi.CSS_Styles.Overflow_Auto),
               others     => <>)).Build);
      Adi.Widget.Set_Part_Style
        (+W, Adi.Widget.Scroll_Part,
         Adi.Widget_Styles.From
           (Adi.CSS_Styles.Style_Rules'
              (Width  => Adi.CSS_Styles.Set (Adi.CSS_Styles.Size (Adi.CSS_Styles.Px (10.0))),
               others => <>)).Build);
      HV.Set_HTML
        (W, "<body style='margin: 0'><a href='tall' style='display: block; height: 900px'>x</a>");
      Adi.Widget.Build_Items (+W);
      Assert (Adi.Widget.Is_Scrollbar_Part (Adi.Widget.Get_Part_At (+W, 395.0, 150.0)),
              "a scrollbar at the right edge");
      Expect (HV.Link_At (W, 380.0, 150.0), "tall", "beside the scrollbar");
      Expect (HV.Link_At (W, 395.0, 150.0), "", "on the scrollbar");
   end Test_Link_At;

   procedure Test_Scroll_To_Id is
      package HV renames Adi.Widget.Html_View;
      use Adi.CSS_Styles;
      W     : constant HV.Html_View_Handle := HV.Create_Handle;
      Owner : Adi.Image.Image_Owner;
      Ready : Boolean := False;
      Seen  : Adi.Core.Pixel_Type := -1.0;

      function Late
        (Self : HV.Html_View_Handle with Unreferenced; URI : String with Unreferenced)
         return HV.Asset_Result is
        (if Ready then (State => HV.Available, Image => Adi.Image.To_Handle (Owner))
         else (State => HV.Pending));

      procedure On_Scroll (S : not null access Adi.Widget.Widget'Class) is
      begin
         Seen := Adi.Widget.Get_Scroll_Offset_Y (S.all);
      end On_Scroll;

      function Offset return Adi.Core.Pixel_Type is (Adi.Widget.Get_Scroll_Offset_Y (+W));

      procedure Build is
      begin
         Adi.Widget.Build_Items (+W);
      end Build;

      --  Content below a 300px block, with room to scroll to all of it.
      procedure Show
        (HTML  : String;
         Above : String := "<div style='height: 300px'></div>";
         Below : String := "<div style='height: 1000px'></div>") is
      begin
         HV.Set_HTML
           (W, "<style>body, p, ul { margin: 0; font-size: 20px; line-height: 40px }</style>"
               & Above & HTML & Below);
      end Show;

      procedure Goes (Id : String; Want : Adi.Core.Pixel_Type; What : String) is
         Found : constant Boolean := HV.Scroll_To_Id (W, Id);
      begin
         Build;
         Assert (Found and then abs (Offset - Want) < 0.01,
                 What & ": at" & Offset'Image & ", not" & Want'Image);
      end Goes;

      --  Goes to Id, whose place is the text Needle's.
      procedure Goes_To_Text (Id, Needle, What : String) is
         Found : constant Boolean := HV.Scroll_To_Id (W, Id);
         I     : Natural;
      begin
         Build;
         I := Find_Text_Item_Index (W, Needle);
         Assert (Found and then I > 0 and then Offset >= 300.0
                 and then abs (Adi.Widget.Get_Item (+W, Positive'Max (1, I)).Geometry.Y) < 0.01,
                 What & ": at" & Offset'Image);
      end Goes_To_Text;
      Watch : constant Adi.Widget.Scroll_Signals.Connection_Id :=
        Adi.Widget.Connect_Scroll_Changed (On_Scroll'Unrestricted_Access);

      --  30px down in a box measured before it is laid out, after another.
      Inside : constant String :=
        "'><p>a</p><div style='width: 50px'><div style='height: 30px'></div><p id='i'>x</p></div></div>";
      Image  : constant String := "<img id='i' src='i.svg' width='50' height='100'>";

      function U (Text : String) return Unbounded_String
        renames To_Unbounded_String;
      type Place is record
         HTML : Unbounded_String;
         Y    : Adi.Core.Pixel_Type;
      end record;
      Places : constant array (Positive range <>) of Place :=
        [(U ("<div style='display: flex" & Inside), 330.0),
         (U ("<div style='display: grid" & Inside), 370.0),
         (U ("<div style='float: left" & Inside), 370.0),
         (U ("<div style='display: inline-block" & Inside), 370.0),
         (U (Image), 300.0),
         (U ("<p>text " & Image & "</p>"), 300.0),
         (U ("<table id='i'><caption>c</caption><tr><td>x</td></tr></table>"), 300.0),
         (U ("<div style='position: relative; top: 5px'><table id='i'><caption>c</caption>"
             & "<tr><td>x</td></tr></table></div>"), 305.0),
         (U ("<p id='i' style='transform: translateY(-30px)'>x</p>"), 270.0)];

      Fling_Ids : constant array (1 .. 2) of Unbounded_String := [U ("b"), U ("")];

      --  What happens before an image above the target arrives.
      type Event is (Nothing, Scrolled, Summary_Clicked, At_The_End);
   begin
      Put_Line ("Test: Scroll_To_Id");
      Adi.Widget.Set_Part_Style
        (+W, Adi.Widget.Main_Part,
         Adi.Widget_Styles.From (Style_Rules'(Overflow_Y => Set (Overflow_Auto), others => <>)).Build);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 200.0, Height => 100.0));

      Show ("<div id='a' style='margin-top: 30px; border: 5px solid; padding: 5px'>block</div>");
      Goes ("a", 330.0, "before any layout, a block's border box");
      Assert (Seen = Offset, "observers are told");
      Goes ("", 0.0, "the empty id is the top");
      Goes ("a", 330.0, "once laid out");
      Goes ("ToP", 0.0, "and so is top, in any case");
      Goes ("a", 330.0, "there again");
      Assert (not HV.Scroll_To_Id (W, "A"), "ids match by case");
      Build;
      Assert (Offset = 330.0, "a missing id scrolls nothing");

      Show ("<p>one <a id='b'>two</a> <a name='n'></a>three</p><p><a name='m'></a>four</p>"
            & "<ul><li><a id='l'></a>five</li></ul><p id='top'>six</p><p>seven<a id='e'></a></p>"
            & "<p>eight<br id='br'>nine</p>");
      Goes_To_Text ("b", "two", "an inline element");
      Goes_To_Text ("n", "two", "an empty a by name, on its line");
      Goes_To_Text ("m", "four", "one starting a line");
      Goes_To_Text ("l", "five", "one after an outside marker");
      Goes_To_Text ("e", "seven", "an empty one ending a block");
      Goes_To_Text ("br", "eight", "a br");
      Goes ("top", 420.0, "an element whose id is top");

      --  A fling running ends.
      Adi.Widget.Set_Scroll_Inertia_Enabled (True);
      for Id of Fling_Ids loop
         Adi.Widget.Set_Scroll_Velocity_Y (+W, 500.0);
         Assert (Adi.Widget.Get_Scroll_Velocity_Y (+W) = 500.0
                 and then HV.Scroll_To_Id (W, To_String (Id))
                 and then Adi.Widget.Get_Scroll_Velocity_Y (+W) = 0.0,
                 "a fling ends: " & To_String (Id));
      end loop;
      Adi.Widget.Set_Scroll_Inertia_Enabled (False);

      Show ("<p><a name='x'>name</a></p><p id='x'>id</p><p id='x'>again</p>");
      Goes ("x", 340.0, "the first id goes before a name");

      Show ("<div style='position: relative; top: 7px; margin-top: 10px'><div style='height: 50px'></div>"
            & "<div style='position: absolute; top: 20px'><div style='height: 8px'></div>"
            & "<b id='deep' style='display: block'>x</b></div></div>");
      Goes ("deep", 345.0, "inside nested positioned boxes");

      Show ("<table style='border-spacing: 0'><tbody id='g'><tr id='r1'><td style='padding: 0'>1</td></tr>"
            & "<tr id='r2'><td style='padding: 0; vertical-align: bottom'>2</td>"
            & "<td style='padding: 0; height: 90px'></td></tr></tbody></table>");
      Goes ("g", 300.0, "a row group");
      Goes ("r2", 340.0, "a row");

      Show ("<p id='none' style='display: none'>x</p><details><summary id='s'>sum</summary>"
            & "<p style='height: 60px'>y</p><p id='in'>z</p></details>");
      Goes ("none", 0.0, "an element without a box is found, and scrolls nothing");
      Goes ("s", 300.0, "a closed details' summary");
      Assert (Find_Text_Item_Index (W, "z") = 0, "which opens nothing");
      Goes ("in", 400.0, "inside a closed details, opened");
      Assert (Find_Text_Item_Index (W, "z") > 0, "and shown");

      HV.Set_HTML (W, "<div style='height: 300px'></div><p id='end'>end</p>");
      Assert (HV.Scroll_To_Id (W, "end"), "the last element is found");
      Build;
      Assert (Offset > 0.0 and then Offset = Adi.Widget.Get_Scroll_Max_Offset_Y (+W),
              "the end of the document bounds it");

      Owner := Adi.Image.Load_SVG_From_String
        ("<svg xmlns='http://www.w3.org/2000/svg' width='50' height='50'/>");
      HV.Set_On_Load_Asset_Result (W, Late'Unrestricted_Access);
      Ready := True;
      for P of Places loop
         Show (To_String (P.HTML));
         Goes ("i", P.Y, To_String (P.HTML));
      end loop;

      for Before_It in Event loop
         Ready := False;
         Show ("<p id='t'>t</p><details><summary>sum</summary>in</details>",
               Above => "<img src='i.svg' style='display: block'><div style='height: 300px'></div>",
               Below => (if Before_It = At_The_End then ""
                         else "<div style='height: 1000px'></div>"));
         Assert (HV.Scroll_To_Id (W, "t"), "the target is found");
         Build;
         case Before_It is
            when Nothing | At_The_End =>
               null;
            when Scrolled =>
               Adi.Widget.Set_Scroll_Offset_Y (+W, 120.0);
            when Summary_Clicked =>
               Adi.Widget.On_Mouse_Down
                 (+W, X => 100.0, Y => 60.0, Button => Adi.Core.Left_Button, Clicks => 1);
               Adi.Widget.On_Mouse_Up (+W, X => 100.0, Y => 60.0, Button => Adi.Core.Left_Button);
               Build;
               Assert (Find_Text_Item_Index (W, "in") > 0, "the click opens the details");
         end case;
         declare
            Before : constant Adi.Core.Pixel_Type := Offset;
         begin
            Ready := True;
            HV.Assets_Changed (W);
            Build;
            case Before_It is
               when Scrolled | Summary_Clicked =>
                  Assert (Offset = Before, "a reader is left there: " & Before_It'Image);
               when Nothing =>
                  Assert (Offset = 350.0 and then Before < Offset and then Seen = Offset,
                          "the target is kept at the top as an image arrives");
               when At_The_End =>
                  Assert (Before < Offset and then Offset < 350.0
                          and then Offset = Adi.Widget.Get_Scroll_Max_Offset_Y (+W),
                          "and one near the end, as near as it goes");
            end case;
         end;
      end loop;
      Adi.Widget.Disconnect_Scroll_Changed (Watch);
      Adi.Image.Release (Owner);
      New_Line;
   end Test_Scroll_To_Id;

   --  A layout that shortens the document leaves the view no further down
   --  than its new end.
   procedure Test_Offset_Ends_With_The_Document is
      package HV renames Adi.Widget.Html_View;
      use Adi.CSS_Styles;
      W    : constant HV.Html_View_Handle := HV.Create_Handle;
      Told : Natural := 0;
      Seen : Adi.Core.Pixel_Type := -1.0;

      --  Scroll_To_Id raises within the view's work.
      procedure On_Scroll (S : not null access Adi.Widget.Widget'Class) is
      begin
         Told := Told + 1;
         Seen := Adi.Widget.Get_Scroll_Offset_Y (S.all);
         Assert (not HV.Scroll_To_Id (W, "none"), "observers run outside the view's work");
      end On_Scroll;

      --  A frame of a window Width wide.
      procedure Frame (Width : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Set_Geometry (+W, (0.0, 0.0, Width => Width, Height => 100.0));
         Adi.Widget.Layout_Tree (+W);
         Adi.Widget.Build_Items (+W);
      end Frame;

      procedure Expect (Offset : Adi.Core.Pixel_Type; What : String) is
      begin
         Assert (Adi.Widget.Get_Scroll_Offset_Y (+W) = Offset,
                 What & ": at" & Adi.Widget.Get_Scroll_Offset_Y (+W)'Image);
      end Expect;

      Watch : constant Adi.Widget.Scroll_Signals.Connection_Id :=
        Adi.Widget.Connect_Scroll_Changed (On_Scroll'Unrestricted_Access);
      Boxes : Unbounded_String;
   begin
      Put_Line ("Test: the scroll offset ends with the document");
      Adi.Widget.Set_Part_Style
        (+W, Adi.Widget.Main_Part,
         Adi.Widget_Styles.From (Style_Rules'(Overflow_Y => Set (Overflow_Auto), others => <>)).Build);
      for I in 1 .. 40 loop
         Append (Boxes, "<b" & (if I = 21 then " id='t'" else "") & "></b>");
      end loop;
      HV.Set_HTML
        (W, "<style>body, p { margin: 0 } b { float: left; width: 50px; height: 40px;"
            & " background: red }</style>" & To_String (Boxes) & "<p style='clear: left'>end</p>");

      --  Two boxes a row, then eight: 800px of them, then 200.
      Frame (100.0);
      Adi.Widget.Set_Scroll_Offset_Y (+W, 10_000.0);
      Adi.Widget.Set_Scroll_Inertia_Enabled (True);
      Adi.Widget.Set_Scroll_Velocity_Y (+W, -500.0);
      Told := 0;
      Frame (400.0);
      Expect (Adi.Widget.Get_Scroll_Max_Offset_Y (+W), "a wider view at its end stays there");
      Assert (Find_Text_Item_Index (W, "end") > 0, "and shows it");
      Assert (Told = 1 and then Seen = Adi.Widget.Get_Scroll_Offset_Y (+W),
              "observers are told once:" & Told'Image);
      Assert (Adi.Widget.Get_Scroll_Velocity_Y (+W) = -500.0, "a fling goes on");
      Adi.Widget.Set_Scroll_Inertia_Enabled (False);
      Frame (4_000.0);
      Expect (0.0, "one that shows it all has no offset");

      Frame (100.0);
      Assert (HV.Scroll_To_Id (W, "t"), "the target is found");
      Frame (100.0);
      Expect (400.0, "at the target");
      Frame (400.0);
      Expect (80.0, "a wider view follows it");
      Frame (100.0);
      Expect (400.0, "and back");

      Adi.Widget.Set_Scroll_Offset_Y (+W, 90.0);
      Told := 0;
      Frame (400.0);
      Expect (90.0, "an offset within the document stays");
      Assert (Told = 0, "and nobody is told");
      Adi.Widget.Disconnect_Scroll_Changed (Watch);
      New_Line;
   end Test_Offset_Ends_With_The_Document;

   procedure Test_Selection_In_Window is
      package HV renames Adi.Widget.Html_View;
      use Adi.CSS_Styles;
      use Adi.Window;
      LF     : constant Character := ASCII.LF;
      W      : constant HV.Html_View_Handle := HV.Create_Handle;
      Win    : Window_Handle := Create_Window_Handle ("Selection", (300.0, 100.0));
      Clicks : Natural := 0;
      Old    : Adi.Core.Pixel_Type;

      procedure On_Link (Self : HV.Html_View_Handle; Href : String) is
      begin
         Clicks := Clicks + 1;
         if Href = "next" then
            HV.Set_HTML (Self, "<p><a href='last'>link</a></p>");
         end if;
      end On_Link;

      procedure Show (HTML : String) is
      begin
         HV.Set_HTML (W, "<style>body, p { margin: 0; font-size: 20px }</style>" & HTML);
         Render (Win);
      end Show;

      --  The middle of the item showing Needle, By from its left.
      function Point (Needle : String; By : Adi.Core.Pixel_Type := 3.0) return Adi.Core.Rectangle is
        (Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, Needle)).Geometry with delta
         X => Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, Needle)).Geometry.X + By,
         Y => Adi.Widget.Get_Item (+W, Find_Text_Item_Index (W, Needle)).Geometry.Y + 10.0);

      procedure Click (Needle : String; Times : Positive; By : Adi.Core.Pixel_Type := 3.0) is
         P : constant Adi.Core.Rectangle := Point (Needle, By);
      begin
         On_Mouse_Down (Win, P.X, P.Y, Adi.Core.Left_Button, Times);
         On_Mouse_Up (Win, P.X, P.Y, Adi.Core.Left_Button);
      end Click;

      --  A long press on Needle, from At_Time.
      procedure Hold (Needle : String; At_Time : Duration) is
         P : constant Adi.Core.Rectangle := Point (Needle);
      begin
         On_Finger_Down (Win, 1, P.X, P.Y, At_Time);
         Tick (Win, 0.1);
         Tick (Win, 2.0);
         On_Finger_Up (Win, 1, P.X, P.Y, At_Time + 2.1);
      end Hold;

      procedure Expect (Want, What : String) is
      begin
         Assert (HV.Selected_Text (W) = Want, What & ": """ & HV.Selected_Text (W) & """");
      end Expect;

      function Offset return Adi.Core.Pixel_Type is (Adi.Widget.Get_Scroll_Offset_Y (+W));
   begin
      Put_Line ("Test: selection of words and blocks, and by scrolling");
      Adi.Widget.Set_Part_Style
        (+W, Adi.Widget.Main_Part,
         Adi.Widget_Styles.From (Style_Rules'(Overflow_Y => Set (Overflow_Auto), others => <>)).Build);
      HV.Connect_Link_Click (W, On_Link'Unrestricted_Access);
      Set_Enforce_Layout_Min_Size (Win, False);
      Set_Root (Win, +W);

      Show ("<div>lead<p>one t_2-x <b>bo</b>ld <a href='x'>link</a></p><p>next</p>tail</div>");
      Click ("t_2-x", 2, 16.0);
      Expect ("t_2", "a double click selects the word");
      Click ("link", 2);
      Expect ("link", "of a link");
      Assert (Clicks = 1, "and follows it");
      Click ("one", 3);
      Expect ("one t_2-x bold link", "a triple click selects the block");
      Click ("bo", 3);
      Expect ("one t_2-x bold link", "from inside an inline element too");
      Click ("one", 2, Point ("one", 0.0).Width - 1.0);
      Expect ("one", "a double click on a word's last letter, the word");
      Click ("tail", 3);
      Expect ("tail", "and beside blocks, the text between them");
      Click ("lead", 3);
      Expect ("lead", "on either side");

      Hold ("link", 1.0);
      Expect ("link", "a long press selects the word");
      Assert (Clicks = 1, "and follows no link");

      Clicks := 0;
      Show ("<p><a href='next'>link</a></p>");
      for Count in 1 .. 2 loop
         Click ("link", Count);
         Render (Win);
      end loop;
      Assert (Clicks = 2, "a quick second click follows a link of the document the first loaded");
      Clicks := 0;
      Show ("<p><a href='next'>link</a></p>");
      for Count in 1 .. 2 loop
         declare
            P : constant Adi.Core.Rectangle := Point ("link");
         begin
            On_Finger_Down (Win, 1, P.X, P.Y, 10.0 + 0.15 * Count);
            On_Finger_Up (Win, 1, P.X, P.Y, 10.05 + 0.15 * Count);
            Render (Win);
         end;
      end loop;
      Assert (Clicks = 2, "and a quick second tap");

      Show ("<details><summary>sum</summary>body</details>");
      for Count in 1 .. 4 loop
         Click ("sum", Count);
         Render (Win);
         Assert ((Find_Text_Item_Index (W, "body") > 0) = (Count mod 2 = 1),
                 "quick clicks each toggle a summary:" & Count'Image);
      end loop;
      Hold ("sum", 20.0);
      Render (Win);
      Expect ("sum", "a long press selects its word");
      Assert (Find_Text_Item_Index (W, "body") = 0, "and does not toggle it");

      Show ("<details open><summary>sum</summary>body</details><p>after</p>");
      Click ("after", 2);
      Click ("sum", 1);
      Render (Win);
      Expect ("", "a click on a summary clears");
      HV.Select_All (W);
      Expect ("sum" & LF & LF & "after", "what a closed details hides is not text");

      Show ("<p>top</p>" & [for I in 1 .. 60 => 'x'] & "<div style='height: 400px'></div><p>end</p>");
      declare
         P : constant Adi.Core.Rectangle := Point ("top", 0.0);
      begin
         On_Mouse_Down (Win, P.X, P.Y, Adi.Core.Left_Button, 1);
         On_Mouse_Move (Win, 290.0, 60.0);
         Tick (Win, 0.1);
         Assert (Offset = 0.0, "a drag inside does not scroll");
         On_Mouse_Move (Win, 290.0, 140.0);
         Tick (Win, 0.1);
         Old := Offset;
         Assert (Old > 0.0, "one below the view does");
         Tick (Win, 0.1);
         Assert (Offset > Old, "for as long as it is there");
         for I in 1 .. 50 loop
            Tick (Win, 0.1);
         end loop;
         Old := Offset;
         Assert (Nearly_Equal
                   (Old, Adi.Widget.Get_Scroll_Content_Height (+W) - 100.0, 1.0),
                 "to the end:" & Old'Image);
         Expect ("top" & LF & LF & [for I in 1 .. 60 => 'x'] & LF & LF & "end", "selecting on the way");
         On_Mouse_Move (Win, 0.0, -20.0);
         Tick (Win, 0.1);
         Assert (Offset < Old, "and back above it");
         On_Mouse_Up (Win, 0.0, -20.0, Adi.Core.Left_Button);
         Old := Offset;
         Tick (Win, 0.1);
         Assert (Offset = Old, "until the release");
      end;

      Show ("<p>some words <a href='x'>link</a> <span>more</span></p>");
      HV.Select_All (W);
      HV.Set_Selectable (W, False);
      Expect ("", "a view made not selectable drops its selection");
      HV.Select_All (W);
      Adi.Widget.On_Key_Down
        (+W, Adi.SDL.Events.SDL_SCANCODE_A, Adi.SDL.Events.SDL_KMOD_CTRL, False);
      Click ("words", 2, 16.0);
      declare
         P : constant Adi.Core.Rectangle := Point ("some");
         Q : constant Adi.Core.Rectangle := Point ("more");
      begin
         On_Mouse_Down (Win, P.X, P.Y, Adi.Core.Left_Button, 1);
         On_Mouse_Move (Win, Q.X, Q.Y);
         On_Mouse_Up (Win, Q.X, Q.Y, Adi.Core.Left_Button);
      end;
      Hold ("some", 100.0);
      Expect ("", "and takes none by call, key, click, drag or finger");
      Assert (not Adi.Widget.Takes_Key
                    (+W, Adi.SDL.Events.SDL_SCANCODE_C, Adi.SDL.Events.SDL_KMOD_CTRL),
              "nor the keys of one");
      Clicks := 0;
      Click ("link", 1);
      Assert (Clicks = 1, "its links work:" & Clicks'Image);
      HV.Set_Selectable (W, True);
      Click ("words", 2, 16.0);
      Expect ("words", "until it is selectable again");
      Destroy (Win);
      New_Line;
   end Test_Selection_In_Window;

begin
   Test_Support.Start_Suite ("HTML view widget test");

   Test_Set_Get_Clear;
   Test_Callback_Registration_And_Mouse_Safety;
   Test_Embedded_And_Linked_CSS;
   Test_Released_Asset_Is_Asked_For_Again;
   Test_Assets_Changed_Asks_Again;
   Test_Script_And_Title_Are_Not_Content;
   Test_Deep_Nesting_Is_Bounded;
   Test_Heading_Line_Height_Is_Local;
   Test_Cascade_Precedence;
   Test_SVG_Named_Colors;
   Test_Inline_SVG_Element;
   Test_Image_Not_Stretched_To_Line_Height;
   Test_Replaced_Limits;
   Test_Img_Dimension_Attributes;
   Test_Replaced_Boxes;
   Test_Failed_Assets;
   Test_Content_Scale_Is_Linear;
   Test_Percent_Font_And_Line_Height;
   Test_Selectors;
   Test_Block_Sizing;
   Test_Box_Sizing;
   Test_Body_Box;
   Test_Inline_Boxes;
   Test_Atomic_Inlines;
   Test_Positioning;
   Test_Absolute_Alignment;
   Test_Stacking;
   Test_Transforms;
   Test_Overflow_Clip;
   Test_Line_Boxes;
   Test_Vertical_Align;
   Test_Tables;
   Test_Media_Queries;
   Test_Display_Table;
   Test_Overflow_Wrap;
   Test_Floats;
   Test_Pseudo_Elements;
   Test_Custom_Properties;
   Test_Table_And_Declaration_Caps;
   Test_Table_Min_Width;
   Test_Border_Collapse;
   Test_Masks;
   Test_Max_Width_Measures_Content;
   Test_Block_Images;
   Test_Link_Media;
   Test_Visibility_And_Opacity;
   Test_Grid_Template_Areas;
   Test_Grid_Alignment;
   Test_Border_Insets_At_Scale;
   Test_Character_References;
   Test_Outside_Markers;
   Test_Marker_Beside_Opening_Block;
   Test_Pre_Leading_Newline;
   Test_Ordered_List_Start;
   Test_Grid_Px_Track_Follows_Content_Scale;
   Test_Mixed_Inline_Baseline;
   Test_Fresh_View_Is_Neutral;
   Test_Clear_Keeps_Applied_Styles;
   Test_Clipping_Aware_Link_Hit_Test;
   Test_Kept_Measurements;
   Test_Measurement_Contexts;
   Test_Link_Click_Destroys_Own_View;
   Test_Link_Does_Not_Consume_Leading_Space;
   Test_Scroll_Content_Height_Stability;
   Test_Center_Alignment;
   Test_Body_Font_Inheritance;
   Test_Line_Height_Parsing_And_Layout;
   Test_List_Markers_And_LI_Value;
   Test_List_Style_Shorthand_And_Image_Callback;
   Test_Unclosed_Li_Items;
   Test_Overline_Decoration_Style;
   Test_Decoration_Propagation;
   Test_Content_Scale;
   Test_VW_VH_Context;
   Test_HTML_Folder_Stress;
   Test_Line_Height_Number_Uses_Font_Size;
   Test_Margin_Collapsing;
   Test_Margin_Collapse_Through_Last_Child;
   Test_Margin_Collapse_Through_First_Child;
   Test_Margin_Padding_Stops_Collapse;
   Test_Box_Lengths;
   Test_Br_Stops_Collapse_Through;
   Test_Pre_Line_Newline_Stops_Collapse_Through;
   Test_Hr_Margin_Collapse;
   Test_Default_Stylesheet;
   Test_Parsing_A_Document_Leaves_Nothing_Behind;
   Test_Root_Font_Size_Drives_Rem;
   Test_Html_And_Body_Boxes;
   Test_End_Tag_Bounds;
   Test_Everyday_Markup;
   Test_NUL_In_Source;
   Test_Height_Limits_And_Margins;
   Test_Initial_Is_Not_Inherited;
   Test_Selected_Text;
   Test_Find;
   Test_Selection_Highlight;
   Test_Highlight_Pixels;
   Test_Selection_By_Pointer;
   Test_Link_At;
   Test_Selection_In_Window;
   Test_Scroll_To_Id;
   Test_Offset_Ends_With_The_Document;
   Test_Soft_Hyphen;

   Test_Support.Finish;
end Html_View_Test;
