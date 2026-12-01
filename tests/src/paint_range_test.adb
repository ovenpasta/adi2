pragma Ada_2022;

with Ada.Exceptions;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Core;            use Adi.Core;
with Adi.CSS_Parser;
with Adi.CSS_Styles;      use Adi.CSS_Styles;
with Adi.Font;
with Adi.Render;
with Adi.SDL;             use Adi.SDL;
with Adi.SDL.Render;      use Adi.SDL.Render;
with Adi.SDL.Surface;     use Adi.SDL.Surface;
with Adi.SDL.PixelFormat; use Adi.SDL.PixelFormat;
with Adi.SDL.TTF;
with Adi.Widget;          use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Html_View;
with Adi.Widget_Styles;   use Adi.Widget_Styles;
with Interfaces.C;        use Interfaces.C;
with Test_Support;        use Test_Support;

--  Geometry past what a pixel coordinate holds, drawn with a software
--  renderer: lengths as large as a float, infinite or not a number once
--  computed, on clipped, positioned, scrolled and decorated boxes, and
--  widgets placed there. Each draws without raising.

procedure Paint_Range_Test is

   package HV renames Adi.Widget.Html_View;

   Canvas_W : constant := 120;
   Canvas_H : constant := 120;

   Canvas   : SDL_Surface_Ptr;
   Renderer : SDL_Renderer_Ptr;

   procedure Clear is
      Unused : Adi.SDL.C_bool;
   begin
      Unused := SDL_SetRenderDrawColor (Renderer, 60, 60, 60, 255);
      Unused := SDL_RenderClear (Renderer);
      Unused := SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND);
   end Clear;

   --  Draws H in Box, twice (the second from the kept layout); asserts
   --  it does not raise.
   procedure Paint (H : Widget_Handle; Box : Rectangle; What : String) is
      Ctx    : Adi.Render.Render_Context;
      Unused : Adi.SDL.C_bool;
   begin
      Adi.Render.Create (Ctx, Renderer);
      for Pass in 1 .. 2 loop
         Clear;
         Set_Geometry (H, Box);
         Build_Items (H);
         Render_Tree (H, Ctx);
         Unused := SDL_RenderPresent (Renderer);
      end loop;
      Adi.Render.Destroy (Ctx);
      Assert (True, What);
   exception
      when E : others =>
         Adi.Render.Destroy (Ctx);
         Assert (False, What & ": drawing raised "
                 & Ada.Exceptions.Exception_Name (E) & " "
                 & Ada.Exceptions.Exception_Message (E));
   end Paint;

   Canvas_Box : constant Rectangle := (20.0, 20.0, 80.0, 80.0);

   --  "name:value;name:value" as the view's main part style.
   procedure Set_Style (H : Widget_Handle; Pairs : String) is
      R     : Style_Rules := (others => <>);
      First : Positive := Pairs'First;
   begin
      for K in Pairs'Range loop
         if Pairs (K) = ';' or else K = Pairs'Last then
            declare
               Last : constant Natural :=
                 (if Pairs (K) = ';' then K - 1 else K);
               D    : String renames Pairs (First .. Last);
            begin
               for J in D'Range loop
                  if D (J) = ':' then
                     R := Merge (R, Adi.CSS_Parser.Declaration_Rules
                                      (D (D'First .. J - 1),
                                       D (J + 1 .. D'Last)));
                     exit;
                  end if;
               end loop;
            end;
            First := K + 1;
         end if;
      end loop;
      Set_Part_Styles
        (H, [Main_Part => (Style => From (R).Build, Enabled => True),
             others    => <>]);
   end Set_Style;

   procedure Paint_Document (HTML, What : String; CSS : String := "") is
      W : constant HV.Html_View_Handle := HV.Create_Handle;
      S : Unbounded_String;
   begin
      Append (S, "<html><head><style>body{margin:0}");
      Append (S, CSS);
      Append (S, "</style></head><body>");
      Append (S, HTML);
      Append (S, "</body></html>");
      HV.Set_HTML (W, To_String (S));
      Paint (HV."+" (W), Canvas_Box, What);
   exception
      when E : others =>
         Assert (False, What & ": loading raised "
                 & Ada.Exceptions.Exception_Name (E) & " "
                 & Ada.Exceptions.Exception_Message (E));
   end Paint_Document;

   --  Each length in turn, in each place it sets geometry.
   type Text is access constant String;

   Lengths : constant array (Positive range <>) of Text :=
     [new String'("3e9px"),
      new String'("-3e9px"),
      new String'("3.4e38px"),
      new String'("-3.4e38px"),
      new String'("calc(3.4e38px * 10)"),
      new String'("calc(-3.4e38px * 10)"),
      new String'("calc(3.4e38px * 10 - 3.4e38px * 10)"),
      new String'("1e30em"),
      new String'("1e30vw"),
      new String'("1e30%")];

   procedure Test_Clipped_Boxes is
   begin
      Section ("clipped boxes past the coordinate range");
      for L of Lengths loop
         Paint_Document ("<div style='overflow:hidden;width:" & L.all
                         & "'>x</div>", "overflow:hidden width " & L.all);
         Paint_Document ("<div style='overflow:hidden;height:" & L.all
                         & "'>x</div>", "overflow:hidden height " & L.all);
         Paint_Document ("<div style='overflow:hidden;margin-left:" & L.all
                         & ";height:20px'>x</div>",
                         "overflow:hidden margin-left " & L.all);
         Paint_Document ("<div style='overflow:clip;padding:" & L.all
                         & "'>x</div>", "overflow:clip padding " & L.all);
         Paint_Document ("<div style='overflow:hidden;border:solid " & L.all
                         & "'>x</div>", "overflow:hidden border " & L.all);
      end loop;
   end Test_Clipped_Boxes;

   Sides : constant array (1 .. 4) of Text :=
     [new String'("left"), new String'("top"),
      new String'("right"), new String'("bottom")];

   procedure Test_Positioned_Boxes is
   begin
      Section ("positioned boxes past the coordinate range");
      for L of Lengths loop
         for Side of Sides loop
            Paint_Document
              ("<div style='position:relative;height:40px'>"
               & "<div style='position:absolute;" & Side.all & ":" & L.all
               & ";overflow:hidden;width:10px;height:10px'>x</div></div>",
               "absolute " & Side.all & " " & L.all);
            Paint_Document
              ("<div style='position:relative;" & Side.all & ":" & L.all
               & ";overflow:hidden;width:10px;height:10px'>x</div>",
               "relative " & Side.all & " " & L.all);
         end loop;
         Paint_Document
           ("<div style='position:fixed;left:" & L.all
            & ";width:" & L.all & ";height:10px;overflow:hidden'>x</div>",
            "fixed left and width " & L.all);
      end loop;
   end Test_Positioned_Boxes;

   procedure Test_Decorated_Boxes is
   begin
      Section ("decorations past the coordinate range");
      for L of Lengths loop
         Paint_Document
           ("<div style='width:20px;height:20px;box-shadow:" & L.all & " "
            & L.all & " 4px red'>x</div>", "box-shadow offset " & L.all);
         Paint_Document
           ("<div style='width:20px;height:20px;box-shadow:0 0 " & L.all
            & " red'>x</div>", "box-shadow blur " & L.all);
         Paint_Document
           ("<div style='width:20px;height:20px;box-shadow:0 0 4px " & L.all
            & " red'>x</div>", "box-shadow spread " & L.all);
         Paint_Document
           ("<div style='width:20px;height:20px;outline:2px solid red;"
            & "outline-offset:" & L.all & "'>x</div>",
            "outline-offset " & L.all);
         Paint_Document
           ("<div style='width:20px;height:20px;outline:" & L.all
            & " solid red'>x</div>", "outline width " & L.all);
         Paint_Document
           ("<div style='width:20px;height:20px;border-radius:" & L.all
            & ";background:red;border:2px solid blue'>x</div>",
            "border-radius " & L.all);
         Paint_Document
           ("<div style='width:" & L.all & ";height:20px;background:"
            & "linear-gradient(red,blue)'>x</div>",
            "gradient width " & L.all);
         Paint_Document
           ("<div style='width:20px;height:20px;background:"
            & "linear-gradient(red " & L.all & ",blue)'>x</div>",
            "gradient stop " & L.all);
         Paint_Document
           ("<p style='text-decoration:underline;font-size:20px;"
            & "line-height:" & L.all & "'>text</p>",
            "line-height " & L.all);
         Paint_Document
           ("<p style='font-size:" & L.all & "'>text</p>",
            "font-size " & L.all);
         Paint_Document
           ("<svg style='width:" & L.all & ";height:20px'>"
            & "<rect width='10' height='10'/></svg>",
            "svg width " & L.all);
         Paint_Document
           ("<hr style='width:" & L.all & "'>", "hr width " & L.all);
         Paint_Document
           ("<ul><li style='font-size:" & L.all & "'>item</li></ul>",
            "list marker font-size " & L.all);
         Paint_Document
           ("<table style='border-collapse:collapse'><tr><td style='"
            & "border:" & L.all & " solid red;width:" & L.all
            & "'>c</td></tr></table>", "table cell " & L.all);
      end loop;
   end Test_Decorated_Boxes;

   procedure Test_Item_Layouts is
   begin
      Section ("flex, grid and table lengths past the coordinate range");
      for L of Lengths loop
         Paint_Document
           ("<div style='display:flex;gap:" & L.all & ";width:" & L.all
            & "'><div style='flex-basis:" & L.all & "'>a</div>"
            & "<div style='min-width:" & L.all & "'>b</div></div>",
            "flex gap, basis and min-width " & L.all);
         Paint_Document
           ("<div style='display:flex;flex-direction:column;height:" & L.all
            & "'><div style='flex-grow:1;margin:" & L.all & "'>a</div>"
            & "<div style='max-height:" & L.all & "'>b</div></div>",
            "flex column " & L.all);
         Paint_Document
           ("<div style='display:grid;grid-template-columns:" & L.all & " "
            & L.all & ";gap:" & L.all & "'><div>a</div><div>b</div>"
            & "<div style='overflow:hidden'>c</div></div>",
            "grid tracks " & L.all);
         Paint_Document
           ("<table style='border-spacing:" & L.all & ";width:" & L.all
            & "'><tr><td style='padding:" & L.all & ";height:" & L.all
            & "'>c</td><td>d</td></tr></table>", "table " & L.all);
         Paint_Document
           ("<div style='float:left;width:" & L.all & ";height:" & L.all
            & "'>f</div><p>text beside</p><div style='clear:both;margin-top:"
            & L.all & "'>after</div>", "float " & L.all);
         Paint_Document
           ("<p>text <span style='display:inline-block;width:" & L.all
            & ";vertical-align:" & L.all & "'>ib</span> <img alt='i' "
            & "style='width:" & L.all & ";height:" & L.all & "'></p>",
            "atomic inlines " & L.all);
      end loop;
   end Test_Item_Layouts;

   --  Numbers as large as a float where lengths are taken of them.
   procedure Test_Numbers is
      Numbers : constant array (1 .. 3) of Text :=
        [new String'("3e9"), new String'("3.4e38"), new String'("1e30")];
   begin
      Section ("numbers past the coordinate range");
      for N of Numbers loop
         Paint_Document
           ("<div style='display:flex;width:100px'><div style='flex-grow:"
            & N.all & "'>a</div><div style='flex-grow:" & N.all
            & "'>b</div></div>", "flex-grow " & N.all);
         Paint_Document
           ("<div style='display:flex;width:10px'><div style='width:100px;"
            & "flex-shrink:" & N.all & "'>a</div><div style='width:100px;"
            & "flex-shrink:" & N.all & "'>b</div></div>",
            "flex-shrink " & N.all);
         Paint_Document
           ("<div style='display:grid;grid-template-columns:" & N.all
            & "fr " & N.all & "fr'><div>a</div><div>b</div></div>",
            "grid fr " & N.all);
         Paint_Document
           ("<p style='line-height:" & N.all & "'>a<br>b</p>",
            "line-height " & N.all);
         Paint_Document
           ("<div style='position:relative;z-index:" & N.all & "'>a</div>"
            & "<div style='display:flex'><div style='order:" & N.all
            & "'>b</div><div>c</div></div>", "z-index and order " & N.all);
         Paint_Document
           ("<ol start='" & N.all & "'><li>a</li></ol>"
            & "<table><tr><td colspan='" & N.all & "' rowspan='" & N.all
            & "'>c</td></tr></table>", "start, colspan, rowspan " & N.all);
      end loop;
   end Test_Numbers;

   --  Grey value of the canvas at X, Y.
   function Grey (X, Y : Natural) return Natural is
      R, G, B, A : aliased Uint8;
   begin
      if Boolean (SDL_ReadSurfacePixel
                    (Canvas, int (X), int (Y), R'Access, G'Access, B'Access, A'Access))
      then
         return (Natural (R) + Natural (G) + Natural (B)) / 3;
      end if;
      return 0;
   end Grey;

   --  A box far taller than the canvas has its shadow's nine-grid cut to
   --  the canvas: its side shadow reads as that of a box that fits.
   procedure Test_Cut_Shadow is
      type Profile is array (0 .. 39) of Natural;

      function Side_Profile (Box : Rectangle) return Profile is
         B : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
         P : Profile;
      begin
         Set_Style (Adi.Widget.Box.To_Widget_Handle (B), "background-color:white;box-shadow:0 0 20px black");
         Paint (Adi.Widget.Box.To_Widget_Handle (B), Box, "shadowed box" & Box.Height'Image);
         for X in P'Range loop
            P (X) := Grey (X, 60);
         end loop;
         return P;
      end Side_Profile;

      Fits : constant Profile := Side_Profile ((40.0, 0.0, 40.0, 120.0));
      Tall : constant Profile := Side_Profile ((40.0, -20_000.0, 40.0, 40_000.0));
      Worst : Natural := 0;
   begin
      Section ("a shadow cut to the canvas");
      for X in Profile'Range loop
         Worst := Natural'Max (Worst, abs (Fits (X) - Tall (X)));
      end loop;
      Assert (Worst <= 2, "the side shadow of a 40,000px box matches one that fits,"
              & " off by" & Worst'Image);
      Assert (Fits (39) < Fits (0), "and the reference has a shadow:"
              & Fits (0)'Image & Fits (39)'Image);
   end Test_Cut_Shadow;

   --  What a shadow and an outline reach, as culling reads it: finite.
   procedure Test_Shadow_Bounds is
      Amounts : constant array (1 .. 4) of Float :=
        [3.0E9, -3.0E9, Float'Last, -Float'Last];
      S : Resolved_Style;
   begin
      Section ("shadow and outline bounds past the coordinate range");
      for A of Amounts loop
         for B of Amounts loop
            S.Box_Shadow := Shadow (Px (A), Px (A), Px (abs B), Px (B),
                                    RGB (255, 0, 0));
            S.Outline_Style := Outline_Solid;
            S.Outline_Width := Px (abs A);
            S.Outline_Offset := Px (B);
            declare
               R : constant Rectangle :=
                 Item_Paint_Bounds (S, (0.0, 0.0, 20.0, 20.0));
            begin
               Assert (abs R.X <= 2.0 ** 30 and then abs R.Y <= 2.0 ** 30
                       and then R.Width <= 2.0 ** 30
                       and then R.Height <= 2.0 ** 30,
                       "paint bounds of shadow" & A'Image & " and"
                       & B'Image & " are bounded");
            end;
         end loop;
      end loop;
   exception
      when E : others =>
         Assert (False, "paint bounds raised "
                 & Ada.Exceptions.Exception_Name (E) & " "
                 & Ada.Exceptions.Exception_Message (E));
   end Test_Shadow_Bounds;

   procedure Test_Scrolled_Documents is
   begin
      Section ("scrolled documents past the coordinate range");
      for L of Lengths loop
         Paint_Document
           ("<div style='height:" & L.all & "'>x</div><p>y</p>",
            "scrolled document height " & L.all,
            CSS => "body{overflow-y:auto}");
         declare
            W : constant HV.Html_View_Handle := HV.Create_Handle;
         begin
            Set_Style (HV."+" (W), "overflow-y:auto");
            HV.Set_HTML (W, "<div style='height:" & L.all
                         & "'>x</div><p>y</p>");
            Paint (HV."+" (W), Canvas_Box, "view overflow-y:auto, "
                   & "document height " & L.all);
         exception
            when E : others =>
               Assert (False, "view overflow-y:auto " & L.all & " raised "
                       & Ada.Exceptions.Exception_Name (E));
         end;
      end loop;
   end Test_Scrolled_Documents;

   procedure Test_Widget_Geometry is
      Big : constant Pixel_Type := 3.0E9;
      Boxes : constant array (1 .. 6) of Rectangle :=
        [(Big, Big, 10.0, 10.0),
         (-Big, -Big, 10.0, 10.0),
         (0.0, 0.0, Big, Big),
         (-Big, 0.0, 2.0 * Big, 10.0),
         (0.0, 0.0, 1.0E30, 1.0E30),
         (-1.0E30, -1.0E30, 10.0, 10.0)];
   begin
      Section ("a widget placed past the coordinate range");
      for B of Boxes loop
         declare
            W : constant HV.Html_View_Handle := HV.Create_Handle;
         begin
            Set_Style (HV."+" (W), "overflow:hidden;background:red;"
                       & "border:2px solid blue;border-radius:4px;"
                       & "box-shadow:2px 2px 4px black");
            HV.Set_HTML (W, "<p style='overflow:hidden'>text</p>");
            Paint (HV."+" (W), B, "view at" & B.X'Image & B.Y'Image
                   & B.Width'Image & B.Height'Image);
         end;
      end loop;
   end Test_Widget_Geometry;

begin
   Start_Suite ("Paint Range Test");

   if not Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;
   Adi.Font.Set_Default_Font
     (Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf"));

   Canvas := SDL_CreateSurface (int (Canvas_W), int (Canvas_H),
                                SDL_PIXELFORMAT_RGBA32);
   Assert (Canvas /= null, "SDL should provide a surface");
   if Canvas /= null then
      Renderer := SDL_CreateSoftwareRenderer (Canvas);
      Assert (Renderer /= null, "SDL should provide a software renderer");
      if Renderer /= null then
         Test_Clipped_Boxes;
         Test_Positioned_Boxes;
         Test_Decorated_Boxes;
         Test_Shadow_Bounds;
         Test_Cut_Shadow;
         Test_Item_Layouts;
         Test_Numbers;
         Test_Scrolled_Documents;
         Test_Widget_Geometry;
         SDL_DestroyRenderer (Renderer);
      end if;
      SDL_DestroySurface (Canvas);
   end if;

   Finish;
end Paint_Range_Test;
