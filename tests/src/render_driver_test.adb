--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Environment_Variables;
with Interfaces;        use Interfaces;
with Adi.Build_Target;  use Adi.Build_Target;
with Adi.Core;
with Adi.Render_Device; use Adi.Render_Device;
with Adi.Render_Device.SDL;
with Adi.Render_Drivers; use Adi.Render_Drivers;
with Adi.SDL;           use Adi.SDL;
with Adi.SDL.Pixelformat;
with Adi.SDL.Render;
with Adi.SDL.Surface;   use Adi.SDL.Surface;
with Adi.SDL.TTF;
with Adi.Window;
with Test_Support;      use Test_Support;

--  Prefer_Render_Driver under SDL's dummy video driver, which can build
--  the software renderer and nothing else; and Adi.Render_Device's driver
--  over that renderer
procedure Render_Driver_Test is

   --  The renderer a window created now gets
   function Driver_Of_New_Window return String is
      W : Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Render Driver Probe", (200.0, 100.0));
   begin
      return Name : constant String := Adi.Window.Render_Driver (W) do
         Adi.Window.Destroy (W);
      end return;
   end Driver_Of_New_Window;

   procedure Test_Names is
   begin
      Section ("SDL's names");
      Assert (Name (Direct3D) = "direct3d", "Direct3D");
      Assert (Name (Direct3D11) = "direct3d11", "Direct3D11");
      Assert (Name (Direct3D12) = "direct3d12", "Direct3D12");
      Assert (Name (Metal) = "metal", "Metal");
      Assert (Name (OpenGL) = "opengl", "OpenGL");
      Assert (Name (OpenGLES2) = "opengles2", "OpenGLES2");
      Assert (Name (Vulkan) = "vulkan", "Vulkan");
      Assert (Name (GPU) = "gpu", "GPU");
      Assert (Name (Software) = "software", "Software");
   end Test_Names;

   procedure Test_Platform_Drivers is
      --  Platform is static, so on any one platform some of these
      --  conditions are known at compile time
      pragma Warnings (Off, "condition is always*");
      function Allowed (D : Render_Driver_Kind) return Boolean is
        (D in Adi.Build_Target.Render_Driver);
   begin
      Section ("drivers this platform admits");
      Assert (Allowed (OpenGL) and then Allowed (OpenGLES2)
                and then Allowed (Vulkan) and then Allowed (GPU)
                and then Allowed (Software),
              "the portable drivers are admitted everywhere");
      Assert (Allowed (Metal) = (Platform = macOS),
              "Metal only on macOS");
      Assert (Allowed (Direct3D) = (Platform = Windows)
                and then Allowed (Direct3D11) = (Platform = Windows)
                and then Allowed (Direct3D12) = (Platform = Windows),
              "Direct3D only on Windows");
   end Test_Platform_Drivers;

   procedure Test_Preferences is
   begin
      Section ("preferences");

      Adi.Window.Prefer_Render_Driver (Software);
      Assert (Driver_Of_New_Window = "software",
              "a driver that can be built is used");

      Adi.Window.Prefer_Render_Driver ([OpenGL, Software]);
      Assert (Driver_Of_New_Window = "software",
              "the first of a list that can be built is used");

      Adi.Window.Prefer_Render_Driver (OpenGL);
      Assert (Driver_Of_New_Window = "software",
              "a driver that cannot be built falls back to SDL's default");
      Assert (Driver_Of_New_Window = "software",
              "after a fallback the next window has SDL's default");

      Adi.Window.Prefer_Render_Driver ([Vulkan, OpenGL]);
      Assert (Driver_Of_New_Window = "software",
              "so does a list of which none can be built");
   end Test_Preferences;

   --  The SDL driver drawing on a 16 by 16 surface
   procedure Test_Device is
      use type Adi.SDL.Render.SDL_Renderer_Ptr;

      Side : constant := 16;
      Surf : constant SDL_Surface_Ptr := SDL_Surface_Ptr
        (SDL_CreateSurface
           (Side, Side, Adi.SDL.Pixelformat.SDL_PIXELFORMAT_ARGB8888));
      Renderer : constant Adi.SDL.Render.SDL_Renderer_Ptr :=
        Adi.SDL.Render.SDL_CreateSoftwareRenderer (Surf);
      D : Adi.Render_Device.SDL.Renderer_Device :=
        Adi.Render_Device.SDL.Create (Renderer);

      All_Of_It : constant Adi.Core.Rectangle := (0.0, 0.0, 16.0, 16.0);
      Black     : constant Float_Color := (0.0, 0.0, 0.0, 1.0);
      Half      : constant Float_Color := (1.0, 1.0, 1.0, 0.5);

      type ARGB is record
         A, R, G, B : Natural;
      end record;

      function Pixel (X, Y : Natural) return ARGB is
         Rows : array (0 .. Side * Side - 1) of Unsigned_32
           with Import, Address => Surf.pixels;
         P    : Unsigned_32;
      begin
         D.Flush;
         P := Rows (Y * Natural (Surf.pitch) / 4 + X);
         return (Natural (Shift_Right (P, 24)),
                 Natural (Shift_Right (P, 16) and 255),
                 Natural (Shift_Right (P, 8) and 255),
                 Natural (P and 255));
      end Pixel;

      --  The software renderer rounds a half either way
      function Near (P, Want : ARGB) return Boolean is
        (abs (P.A - Want.A) <= 1 and then abs (P.R - Want.R) <= 1
         and then abs (P.G - Want.G) <= 1 and then abs (P.B - Want.B) <= 1);

      --  A white quad of Tint over all of it, of Source if any
      procedure Quad (Tint : Float_Color; Mode : Blend; Source : Texture) is
         V : Vertex_Array (0 .. 3) :=
           [((0.0, 0.0), Tint, (0.0, 0.0)), ((16.0, 0.0), Tint, (1.0, 0.0)),
            ((16.0, 16.0), Tint, (1.0, 1.0)), ((0.0, 16.0), Tint, (0.0, 1.0))];
      begin
         D.Fill_Rectangles ([All_Of_It], Black, Replace);
         D.Draw_Triangles (V, [0, 1, 2, 0, 2, 3], Source, Mode);
      end Quad;

      --  What half-transparent white leaves on black
      Left : constant array (Blend) of ARGB :=
        [Replace => (128, 255, 255, 255), Over => (255, 128, 128, 128)];

      Clip : Pixel_Rectangle;
      W, H : Natural;
      --  Blue, green, red, alpha in memory
      Blue_Red   : constant array (1 .. 2) of Unsigned_32 :=
        [16#FF00_00FF#, 16#FFFF_0000#];
      Half_White : constant array (1 .. 4) of Unsigned_32 :=
        [others => 16#80FF_FFFF#];
      Pair   : Texture;
      Veil   : Texture;
   begin
      Section ("the SDL device");
      if Renderer = null then
         Assert (False, "a software renderer on a surface");
         return;
      end if;

      Assert (D.Capability.Truncates, "a software renderer says so");

      Assert (not D.Is_Clipped and then D.Get_Clip (Clip)
                and then Clip = (0, 0, Side, Side),
              "unclipped, the clip is the target's area");
      Assert (D.Set_Clip ((1, 2, 3, 4)) and then D.Is_Clipped
                and then D.Get_Clip (Clip) and then Clip = (1, 2, 3, 4),
              "a clip set is the clip read");
      D.Fill_Rectangles ([All_Of_It], (1.0, 0.0, 0.0, 1.0), Replace);
      Assert (Pixel (1, 2) = (255, 255, 0, 0) and then Pixel (4, 2).R = 0
                and then Pixel (3, 6).R = 0,
              "nothing is drawn outside the clip");
      Assert (D.Clear_Clip and then not D.Is_Clipped
                and then D.Get_Clip (Clip) and then Clip = (0, 0, Side, Side),
              "a clip cleared is none");

      Pair := D.Create_Texture (Blue_Red'Address, 2, 1, 8, Nearest);
      Veil := D.Create_Texture (Half_White'Address, 2, 2, 8);
      D.Texture_Size (Pair, W, H);
      Assert (Pair /= No_Texture and then Veil /= No_Texture
                and then W = 2 and then H = 1,
              "a texture is made, of the size asked");

      for Mode in Blend loop
         Quad (Half, Mode, No_Texture);
         Assert (Near (Pixel (8, 8), Left (Mode)),
                 "triangles of a colour, " & Mode'Image);
         Quad ((others => 1.0), Mode, Veil);
         Assert (Near (Pixel (8, 8), Left (Mode)),
                 "triangles of a texture, " & Mode'Image);
      end loop;

      D.Draw_Texture
        (Pair, All_Of_It, Tint => (0.0, 1.0, 1.0, 1.0), Mode => Replace);
      Assert (Pixel (2, 8) = (255, 0, 0, 255) and then Pixel (13, 8).A = 255
                and then Pixel (13, 8).R = 0,
              "a texture's bytes are blue first, and a tint multiplies them");
      D.Draw_Texture
        (Pair, All_Of_It, From => (1.0, 0.0, 1.0, 1.0), Mode => Replace);
      Assert (Pixel (2, 8) = (255, 255, 0, 0), "part of a texture is drawn");

      --  SDL 3.4's software renderer lost a static texture's pixels so.
      declare
         Tile : constant array (1 .. 64) of Unsigned_32 :=
           [others => 16#FF00_FF00#];
         From : constant SDL_Surface_Ptr := SDL_Surface_Ptr
           (SDL_CreateSurface
              (8, 8, Adi.SDL.Pixelformat.SDL_PIXELFORMAT_ABGR8888));
         None : constant SDL_Surface_Ptr := SDL_Surface_Ptr
           (SDL_CreateSurface
              (0, 8, Adi.SDL.Pixelformat.SDL_PIXELFORMAT_ABGR8888));
         Rows : array (1 .. 64) of Unsigned_32
           with Import, Address => From.pixels;
         Kept : array (1 .. 2) of Texture;
      begin
         Rows := [others => 16#FF00_FF00#];
         Assert (D.Create_From_Surface (None) = No_Texture,
                 "an empty surface gives no texture");
         SDL_DestroySurface (None);
         Kept := [D.Create_Texture (Tile'Address, 8, 8, 32),
                  D.Create_From_Surface (From)];
         SDL_DestroySurface (From);
         for T of Kept loop
            D.Fill_Rectangles ([All_Of_It], Black, Replace);
            D.Draw_Texture (T, (0.0, 0.0, 8.0, 8.0));
            Assert (D.Set_Clip ((0, 0, 6, 16)), "a clip");
            D.Draw_Texture (T, (0.0, 0.0, 12.0, 12.0));
            Assert (D.Clear_Clip, "and none");
            D.Fill_Rectangles ([All_Of_It], Black, Replace);
            D.Draw_Texture (T, All_Of_It);
            Assert (Pixel (8, 8) = (255, 0, 255, 0),
                    "a texture drawn scaled across the clip is drawn again");
            D.Destroy_Texture (T);
         end loop;
      end;

      D.Destroy_Texture (Veil);
      D.Destroy_Texture (Pair);
      Assert (Pair = No_Texture, "a destroyed texture is none");
      Adi.SDL.Render.SDL_DestroyRenderer (Renderer);
      SDL_DestroySurface (Surf);
   end Test_Device;

begin
   Start_Suite ("Render Driver Test");

   Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
   if not Boolean (SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;

   Test_Names;
   Test_Platform_Drivers;
   Test_Preferences;
   Test_Device;

   Finish;
end Render_Driver_Test;
