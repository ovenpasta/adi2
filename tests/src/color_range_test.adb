pragma Ada_2022;

with Ada.Exceptions;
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
with Adi.Widget.Box;      use Adi.Widget.Box;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Adi.Widget_Styles;   use Adi.Widget_Styles;
with Interfaces.C;        use Interfaces.C;
with Test_Support;        use Test_Support;

--  Colours as they paint, drawn with a software renderer: past their
--  range, clamped (CSS Color 4 §4, §5), in a widget styled from parsed
--  declarations or from Ada values and in a document; the Color 4
--  forms; and currentColor in a document.

procedure Color_Range_Test is

   package HV renames Adi.Widget.Html_View;
   package HVT renames Adi.Widget.Html_View.Testing;

   Canvas_W : constant := 120;
   Canvas_H : constant := 120;

   type RGB_Pixel is record
      R, G, B : Natural;
   end record;

   Backdrop : constant RGB_Pixel := (60, 60, 60);

   Canvas   : SDL_Surface_Ptr;
   Renderer : SDL_Renderer_Ptr;

   function Pixel (X, Y : Natural) return RGB_Pixel is
      PR, PG, PB, PA : aliased Uint8;
   begin
      if Boolean (SDL_ReadSurfacePixel
                    (Canvas, int (X), int (Y),
                     PR'Access, PG'Access, PB'Access, PA'Access))
      then
         return (Natural (PR), Natural (PG), Natural (PB));
      end if;
      return (0, 0, 0);
   end Pixel;

   function Near (P, Want : RGB_Pixel) return Boolean is
     (abs (P.R - Want.R) <= 2
      and then abs (P.G - Want.G) <= 2
      and then abs (P.B - Want.B) <= 2);

   function Image (P : RGB_Pixel) return String is
     (P.R'Image & P.G'Image & P.B'Image);

   procedure Clear is
      Unused : Adi.SDL.C_bool;
   begin
      Unused := SDL_SetRenderDrawColor
        (Renderer, Uint8 (Backdrop.R), Uint8 (Backdrop.G),
         Uint8 (Backdrop.B), 255);
      Unused := SDL_RenderClear (Renderer);
      --  As a window draws: blending, so an alpha shows.
      Unused := SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND);
   end Clear;

   --  Draws H at 20, 20 in 80 by 80; False if drawing raised.
   function Paint (H : Widget_Handle; What : String) return Boolean is
      Ctx    : Adi.Render.Render_Context;
      Unused : Adi.SDL.C_bool;
   begin
      Clear;
      Adi.Render.Create (Ctx, Renderer);
      Set_Geometry (H, (X => 20.0, Y => 20.0, Width => 80.0, Height => 80.0));
      Build_Items (H);
      Render_Tree (H, Ctx);
      Unused := SDL_RenderPresent (Renderer);
      Adi.Render.Destroy (Ctx);
      return True;
   exception
      when E : others =>
         Adi.Render.Destroy (Ctx);
         Assert (False, What & ": drawing raised "
                 & Ada.Exceptions.Exception_Name (E) & " "
                 & Ada.Exceptions.Exception_Message (E));
         return False;
   end Paint;

   function Rules (Pairs : String) return Style_Rules is
      R     : Style_Rules := (others => <>);
      First : Positive := Pairs'First;
   begin
      --  "name:value;name:value"
      for K in Pairs'Range loop
         if Pairs (K) = ';' or else K = Pairs'Last then
            declare
               Last : constant Natural := (if Pairs (K) = ';' then K - 1 else K);
               D    : String renames Pairs (First .. Last);
            begin
               for J in D'Range loop
                  if D (J) = ':' then
                     R := Merge (R, Adi.CSS_Parser.Declaration_Rules
                                      (D (D'First .. J - 1), D (J + 1 .. D'Last)));
                     exit;
                  end if;
               end loop;
            end;
            First := K + 1;
         end if;
      end loop;
      return R;
   end Rules;

   procedure Paint_Box (S : Style_Rules; What : String; Want : RGB_Pixel) is
      Box : constant Box_Handle := Create_Handle;
   begin
      Set_Part_Styles
        (+Box, [Main_Part => (Style => From (S).Build, Enabled => True),
                others    => <>]);
      if Paint (+Box, What) then
         Assert (Near (Pixel (60, 60), Want),
                 What & ": the middle is" & Image (Pixel (60, 60)));
      end if;
   end Paint_Box;

   procedure Test_Parsed is
   begin
      Section ("Parsed declarations paint clamped");
      Paint_Box (Rules ("background-color:rgb(300,0,0)"),
                 "rgb(300,0,0)", (255, 0, 0));
      Paint_Box (Rules ("background-color:rgba(0,0,255,2)"),
                 "rgba(0,0,255,2)", (0, 0, 255));
      Paint_Box (Rules ("background-color:rgba(0,0,255,-1)"),
                 "rgba(0,0,255,-1)", Backdrop);
      Paint_Box (Rules ("background-color:#00ff00;border:8px solid rgba(9999,0,0,7);"
                        & "outline:4px solid rgb(0,999,0);"
                        & "box-shadow:2px 2px 4px rgba(0,0,0,9)"),
                 "border, outline and shadow past range", (0, 255, 0));
      Paint_Box (Rules ("background-image:linear-gradient(rgba(400,0,0,3),rgba(400,0,0,3))"),
                 "gradient stops past range", (255, 0, 0));
   end Test_Parsed;

   procedure Test_Values is
   begin
      Section ("Ada values past range paint clamped");
      Paint_Box ((Background_Color => Set_Bg (RGB (300, 0, 0)), others => <>),
                 "RGB (300, 0, 0)", (255, 0, 0));
      Paint_Box ((Background_Color => Set_Bg (RGBA (0, 0, 255, 2.0)), others => <>),
                 "RGBA (0, 0, 255, 2.0)", (0, 0, 255));
      Paint_Box ((Background_Color => Set_Bg (RGBA (0, 0, 255, -0.5)), others => <>),
                 "RGBA (0, 0, 255, -0.5)", Backdrop);
   end Test_Values;

   procedure Test_Document is
      W : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      Section ("A document paints clamped");
      HV.Set_HTML
        (W,
         "<body style='margin:0'>"
         & "<div style='height:30px;background:rgb(300,0,0);"
         & "border-bottom:4px solid rgba(0,0,0,5);outline:2px solid rgba(1,2,3,-4)'></div>"
         & "<p style='margin:0;color:rgba(0,0,0,2);text-decoration:underline;"
         & "text-decoration-color:rgba(999,0,0,3)'>text</p>"
         & "<div style='height:30px;background:linear-gradient(rgba(0,0,999,9),blue)'></div>"
         & "</body>");
      if Paint (HV."+" (W), "document") then
         Assert (Near (Pixel (60, 30), (255, 0, 0)),
                 "document: rgb(300,0,0) paints red:" & Image (Pixel (60, 30)));
      end if;
   end Test_Document;

   --  Whether any pixel of the canvas is near Want.
   function Painted (Want : RGB_Pixel) return Boolean is
   begin
      for Y in 0 .. Canvas_H - 1 loop
         for X in 0 .. Canvas_W - 1 loop
            if Near (Pixel (X, Y), Want) then
               return True;
            end if;
         end loop;
      end loop;
      return False;
   end Painted;

   procedure Paint_Only (W : HV.Html_View_Handle) is
   begin
      if not Paint (HV."+" (W), "document") then
         null;
      end if;
   end Paint_Only;

   procedure Paint_Document (HTML, What : String) is
      W : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      HV.Set_HTML (W, "<body style='margin:0'>" & HTML & "</body>");
      if not Paint (HV."+" (W), What) then
         null;
      end if;
   end Paint_Document;

   procedure Test_Document_Syntax is
   begin
      Section ("A document paints the CSS Color 4 forms");
      Paint_Document ("<div style='height:40px;background:oklch(62.8% 0.2577 29.23)'></div>",
                      "oklch()");
      Assert (Near (Pixel (60, 30), (255, 0, 0)), "oklch() paints red:" & Image (Pixel (60, 30)));
      Paint_Document ("<div style='height:40px;background:color-mix(in srgb, red 40%, blue)'></div>",
                      "color-mix()");
      Assert (Near (Pixel (60, 30), (102, 0, 153)), "color-mix() paints:" & Image (Pixel (60, 30)));
      Paint_Document ("<div style='height:40px;background:hsl(120 100% 25%)'></div>", "hsl()");
      Assert (Near (Pixel (60, 30), (0, 128, 0)), "hsl() paints:" & Image (Pixel (60, 30)));
   end Test_Document_Syntax;

   --  currentcolor is the element's own color (CSS Color 4 §6.4).
   procedure Test_Current_Color is
   begin
      Section ("currentColor paints the element's color");
      Paint_Document ("<div style='height:40px;color:rgb(0,0,255);border:8px solid'></div>",
                      "border without a colour");
      Assert (Near (Pixel (60, 23), (0, 0, 255)),
              "a border without a colour is the color:" & Image (Pixel (60, 23)));

      Paint_Document ("<div style='height:40px;color:lime;border:8px solid currentColor'></div>",
                      "border: currentColor");
      Assert (Near (Pixel (60, 23), (0, 255, 0)),
              "border: currentColor is the color:" & Image (Pixel (60, 23)));

      Paint_Document ("<div style='color:red;border:4px solid'>"
                      & "<div style='height:40px;margin:8px;color:blue;border:8px solid'></div></div>",
                      "nested borders");
      Assert (Near (Pixel (60, 21), (255, 0, 0)), "the outer border is the outer color:"
              & Image (Pixel (60, 21)));
      Assert (Near (Pixel (60, 36), (0, 0, 255)), "the inner border is the inner color:"
              & Image (Pixel (60, 36)));

      --  Inherited as the keyword, used against each element's color.
      Paint_Document ("<div style='color:red;border:4px solid'>"
                      & "<div style='height:40px;margin:8px;color:blue;border:8px solid;"
                      & "border-color:inherit'></div></div>",
                      "border-color: inherit of currentColor");
      Assert (Near (Pixel (60, 21), (255, 0, 0)), "the parent's border is its color:"
              & Image (Pixel (60, 21)));
      Assert (Near (Pixel (60, 36), (0, 0, 255)),
              "border-color: inherit takes the keyword, so the child's color:"
              & Image (Pixel (60, 36)));
      Paint_Document ("<div style='color:lime;background:currentColor'>"
                      & "<div style='height:40px;color:blue;background:inherit'></div></div>",
                      "background: inherit of currentColor");
      Assert (Near (Pixel (60, 30), (0, 0, 255)),
              "background: inherit takes the keyword:" & Image (Pixel (60, 30)));

      Paint_Document ("<div style='height:40px;color:rgb(0,128,0);background:currentColor'></div>",
                      "background: currentColor");
      Assert (Near (Pixel (60, 30), (0, 128, 0)),
              "background: currentColor is the color:" & Image (Pixel (60, 30)));

      Paint_Document ("<div style='color:rgb(200,0,200)'><div style='height:40px;color:currentColor;"
                      & "background:currentColor'></div></div>",
                      "color: currentColor");
      Assert (Near (Pixel (60, 30), (200, 0, 200)),
              "color: currentColor inherits:" & Image (Pixel (60, 30)));

      Paint_Document ("<div style='height:40px;width:40px;margin:20px;color:rgb(255,128,0);"
                      & "box-shadow:0 0 0 6px currentColor'></div>",
                      "box-shadow: currentColor");
      Assert (Painted ((255, 128, 0)), "a box-shadow in currentColor is the color");

      Paint_Document ("<p style='margin:0;font-size:30px;color:rgb(0,160,255);"
                      & "text-decoration:underline'>____</p>",
                      "underline");
      Assert (Painted ((0, 160, 255)), "text and underline paint in the color");

      Paint_Document ("<svg width='40' height='40' style='color:rgb(255,0,128)'>"
                      & "<rect width='40' height='40' fill='currentColor'/></svg>",
                      "svg fill");
      Assert (Painted ((255, 0, 128)), "an svg fill of currentColor is the color");

      --  At the root, color: currentColor inherits the view's text color.
      declare
         W : constant HV.Html_View_Handle := HV.Create_Handle;
      begin
         Set_Part_Styles
           (HV."+" (W),
            [Text_Part => (Style => From ((Color => Set (RGB (0, 0, 255)), others => <>)).Build,
                           Enabled => True),
             others    => <>]);
         HV.Set_HTML (W, "<html style='color:currentColor'><body style='margin:0'>"
                      & "<div style='height:40px;border:8px solid'></div></body></html>");
         if Paint (HV."+" (W), "root color: currentColor") then
            Assert (Near (Pixel (60, 23), (0, 0, 255)),
                    "root color: currentColor is the view's text color:" & Image (Pixel (60, 23)));
         end if;
      end;

      --  With no parent, color: currentColor is the initial color, so no
      --  style keeps the keyword.
      declare
         W     : constant HV.Html_View_Handle := HV.Create_Handle;
         Found : Boolean;
      begin
         HV.Set_HTML (W, "<body style='color:currentColor;border:2px solid'></body>");
         Paint_Only (W);
         declare
            S : constant Resolved_Style := HVT.Element_Style (W, "", Found);
         begin
            Assert (Found and then S.Color = Default_Color,
                    "a root color: currentColor with no parent is the initial color");
            Assert (S.Border_Color = Border_Color (C (Current_Color)),
                    "and its border colour stays the keyword");
         end;
      end;
   end Test_Current_Color;

begin
   Start_Suite ("Color Range Test");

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
         Test_Parsed;
         Test_Values;
         Test_Document;
         Test_Document_Syntax;
         Test_Current_Color;
         SDL_DestroyRenderer (Renderer);
      end if;
      SDL_DestroySurface (Canvas);
   end if;

   Finish;
end Color_Range_Test;
