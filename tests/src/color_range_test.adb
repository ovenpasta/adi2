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
with Adi.Widget_Styles;   use Adi.Widget_Styles;
with Interfaces.C;        use Interfaces.C;
with Test_Support;        use Test_Support;

--  Colours past their range paint, clamped (CSS Color 4 §4, §5): a
--  widget styled from parsed declarations or from Ada values, and a
--  document, drawn with a software renderer.

procedure Color_Range_Test is

   package HV renames Adi.Widget.Html_View;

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
         SDL_DestroyRenderer (Renderer);
      end if;
      SDL_DestroySurface (Canvas);
   end if;

   Finish;
end Color_Range_Test;
