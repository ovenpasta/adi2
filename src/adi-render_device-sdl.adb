--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with System.Address_To_Access_Conversions;
with Interfaces.C.Strings;
with Adi.SDL.Pixelformat;

package body Adi.Render_Device.SDL is

   use Adi.SDL;
   use Adi.SDL.Render;
   use Interfaces.C;

   --  A Vertex is an SDL_Vertex and a Rectangle an SDL_FRect, both laid
   --  out as C has them: arrays of them reach SDL where they lie.
   pragma Compile_Time_Error
     (Vertex'Size /= SDL_Vertex'Size
      or else Adi.Core.Rectangle'Size /= SDL_FRect'Size,
      "Adi.Render_Device types no longer match SDL's");

   package Textures is new System.Address_To_Access_Conversions (SDL_Texture);

   function To_Texture (Item : SDL_Texture_Ptr) return Texture is
     (Texture (Textures.To_Address (Textures.Object_Pointer (Item))));

   function To_SDL (Item : Texture) return SDL_Texture_Ptr is
     (SDL_Texture_Ptr (Textures.To_Pointer (System.Address (Item))));

   To_Blend : constant array (Blend) of SDL_BlendMode :=
     [Replace => SDL_BLENDMODE_NONE, Over => SDL_BLENDMODE_BLEND];

   To_Scale : constant array (Filter) of SDL_ScaleMode :=
     [Nearest => SDL_SCALEMODE_NEAREST, Linear => SDL_SCALEMODE_LINEAR];

   function To_FRect (R : Adi.Core.Rectangle) return SDL_FRect is
     (Float (R.X), Float (R.Y), Float (R.Width), Float (R.Height));

   procedure Set_Draw_State
     (Self : Renderer_Device; Tint : Float_Color; Mode : Blend) is
   begin
      SDL_Assert (SDL_SetRenderDrawBlendMode (Self.Renderer, To_Blend (Mode)),
                  "SDL_SetRenderDrawBlendMode");
      SDL_Assert (SDL_SetRenderDrawColorFloat
                    (Self.Renderer, Tint.R, Tint.G, Tint.B, Tint.A),
                  "SDL_SetRenderDrawColorFloat");
   end Set_Draw_State;

   ------------
   -- Create --
   ------------

   function Create (Renderer : SDL_Renderer_Ptr) return Renderer_Device is
      use Interfaces.C.Strings;
      Name : constant chars_ptr := SDL_GetRendererName (Renderer);
   begin
      return
        (Renderer => Renderer,
         Can      =>
           (Truncates =>
              Name /= Null_Ptr and then String'(Value (Name)) = "software"));
   end Create;

   function Renderer (Self : Renderer_Device) return SDL_Renderer_Ptr is
     (Self.Renderer);

   overriding function Capability
     (Self : Renderer_Device) return Capabilities is (Self.Can);

   --------------
   -- Textures --
   --------------

   --  From 3.4.0 to 3.4.22 SDL's software renderer packs a static texture
   --  with alpha, and loses its pixels when one drawn at its own size is
   --  then drawn scaled across the clip's edge: it vanishes, or crashes as
   --  triangles. A streaming one is never packed. Can go when no SDL from
   --  3.4.0 to 3.4.22 is supported.
   function Lasting (Self : Renderer_Device'Class) return SDL_TextureAccess is
     (if Self.Can.Truncates then SDL_TEXTUREACCESS_STREAMING
      else SDL_TEXTUREACCESS_STATIC);

   overriding function Create_Texture
     (Self          : in out Renderer_Device;
      Pixels        : System.Address;
      Width, Height : Positive;
      Pitch         : Positive;
      Scaling       : Filter := Linear) return Texture
   is
      Result : constant SDL_Texture_Ptr := SDL_CreateTexture
        (Self.Renderer, Adi.SDL.Pixelformat.SDL_PIXELFORMAT_ARGB8888,
         Lasting (Self), int (Width), int (Height));
      Unused : Adi.SDL.C_bool;
   begin
      if Result = null then
         return No_Texture;
      end if;
      if not SDL_UpdateTexture (Result, null, Pixels, int (Pitch)) then
         SDL_DestroyTexture (Result);
         return No_Texture;
      end if;
      Unused := SDL_SetTextureScaleMode (Result, To_Scale (Scaling));
      return To_Texture (Result);
   end Create_Texture;

   function Create_From_Surface
     (Self    : in out Renderer_Device'Class;
      Surface : not null Adi.SDL.Surface.SDL_Surface_Ptr) return Texture
   is
      use Adi.SDL.Pixelformat;
      use Adi.SDL.Surface;
      use type System.Address;

      --  What the software renderer packs.
      function Packed (Format : SDL_PixelFormat) return Boolean is
        (Lasting (Self) = SDL_TEXTUREACCESS_STREAMING
         and then Format in
           SDL_PIXELFORMAT_ARGB8888 | SDL_PIXELFORMAT_RGBA8888
           | SDL_PIXELFORMAT_ABGR8888 | SDL_PIXELFORMAT_BGRA8888);

      function Of_Pixels (S : SDL_Surface_Ptr) return Texture is
        (Self.Create_Texture
           (S.pixels, Positive (S.w), Positive (S.h), Positive (S.pitch)));

      Result : Texture := No_Texture;
      Copy   : SDL_Surface_Ptr;
   begin
      --  One empty, or whose pixels SDL holds packed, is SDL's to read.
      if not Packed (Surface.format) or else Surface.w <= 0 or else Surface.h <= 0
        or else Surface.pixels = System.Null_Address
      then
         Result :=
           To_Texture (SDL_CreateTextureFromSurface (Self.Renderer, Surface));
         --  SDL gives a colour key or a palette's clear colours alpha.
         if Result = No_Texture or else not Packed (To_SDL (Result).Format) then
            return Result;
         end if;
         Self.Destroy_Texture (Result);
      elsif Surface.format = SDL_PIXELFORMAT_ARGB8888
        and then not Boolean (SDL_SurfaceHasColorKey (Surface))
      then
         return Of_Pixels (Surface);
      end if;
      Copy := SDL_ConvertSurface (Surface, SDL_PIXELFORMAT_ARGB8888);
      if Copy /= null then
         Result := Of_Pixels (Copy);
         SDL_DestroySurface (Copy);
      end if;
      return Result;
   end Create_From_Surface;

   overriding procedure Destroy_Texture
     (Self : in out Renderer_Device; Item : in out Texture) is
   begin
      if Item /= No_Texture then
         SDL_DestroyTexture (To_SDL (Item));
         Item := No_Texture;
      end if;
   end Destroy_Texture;

   overriding procedure Texture_Size
     (Self          : Renderer_Device;
      Item          : Texture;
      Width, Height : out Natural)
   is
      W, H : aliased Float := 0.0;
   begin
      if Item /= No_Texture
        and then Boolean (SDL_GetTextureSize (To_SDL (Item), W'Access, H'Access))
        and then W > 0.0 and then H > 0.0
      then
         Width := Natural (W);
         Height := Natural (H);
      else
         Width := 0;
         Height := 0;
      end if;
   end Texture_Size;

   -------------
   -- Drawing --
   -------------

   --  SDL's software renderer truncates each corner of an untextured
   --  triangle to a pixel: a hair more keeps the end of an arc, 22.999998,
   --  on its line. From SDL 3.4 on it draws two that make a rectangle of
   --  one colour by its position and its size, truncated apart, which can
   --  leave a line bare before the next piece: a colour a hair off, less
   --  than a level, keeps them triangles.
   overriding procedure Draw_Triangles
     (Self     : in out Renderer_Device;
      Vertices : in out Vertex_Array;
      Indices  : Index_Array;
      Source   : Texture := No_Texture;
      Mode     : Blend := Over)
   is
      Hair   : constant := 1.0 / 256.0;
      Unused : Adi.SDL.C_bool;
   begin
      if Indices'Length = 0 then
         return;
      end if;
      if Source /= No_Texture then
         Unused := SDL_SetTextureBlendMode (To_SDL (Source), To_Blend (Mode));
      else
         if Self.Can.Truncates then
            for I in Vertices'Range loop
               Vertices (I).Position.X := @ + Hair;
               Vertices (I).Position.Y := @ + Hair;
               if I mod 2 = 1 then
                  Vertices (I).Color.R := @ - Hair / 256.0;
               end if;
            end loop;
         end if;
         SDL_Assert
           (SDL_SetRenderDrawBlendMode (Self.Renderer, To_Blend (Mode)),
            "SDL_SetRenderDrawBlendMode");
      end if;
      declare
         Verts : SDL_Vertex_Array (Vertices'Range)
           with Import, Address => Vertices (Vertices'First)'Address;
         Idxs  : Int_Array (Indices'Range)
           with Import, Address => Indices (Indices'First)'Address;
      begin
         Unused := SDL_RenderGeometry
           (Self.Renderer, To_SDL (Source),
            Verts (Verts'First)'Access, Verts'Length,
            Idxs (Idxs'First)'Access, Idxs'Length);
      end;
   end Draw_Triangles;

   overriding procedure Draw_Texture
     (Self   : in out Renderer_Device;
      Source : Texture;
      To     : Adi.Core.Rectangle;
      From   : Adi.Core.Rectangle := Whole;
      Tint   : Float_Color := (others => <>);
      Mode   : Blend := Over)
   is
      use type Adi.Core.Rectangle;
      Item   : constant SDL_Texture_Ptr := To_SDL (Source);
      Src    : aliased constant SDL_FRect := To_FRect (From);
      Dst    : aliased constant SDL_FRect := To_FRect (To);
      Unused : Adi.SDL.C_bool;
   begin
      Unused := SDL_SetTextureBlendMode (Item, To_Blend (Mode));
      Unused := SDL_SetTextureColorModFloat (Item, Tint.R, Tint.G, Tint.B);
      Unused := SDL_SetTextureAlphaModFloat (Item, Tint.A);
      Unused := SDL_RenderTexture
        (Self.Renderer, Item,
         (if From = Whole then null else Src'Access), Dst'Access);
   end Draw_Texture;

   overriding procedure Fill_Rectangles
     (Self  : in out Renderer_Device;
      Items : Rectangle_List;
      Tint  : Float_Color;
      Mode  : Blend := Over) is
   begin
      if Items'Length = 0 then
         return;
      end if;
      Set_Draw_State (Self, Tint, Mode);
      declare
         type FRects is array (Items'Range) of aliased SDL_FRect;
         Rects : FRects with Import, Address => Items (Items'First)'Address;
      begin
         SDL_Assert (SDL_RenderFillRects
                       (Self.Renderer, Rects (Rects'First)'Access, Items'Length),
                     "SDL_RenderFillRects");
      end;
   end Fill_Rectangles;

   overriding procedure Outline_Rectangle
     (Self : in out Renderer_Device;
      Item : Adi.Core.Rectangle;
      Tint : Float_Color;
      Mode : Blend := Over)
   is
      Rect : aliased constant SDL_FRect := To_FRect (Item);
   begin
      Set_Draw_State (Self, Tint, Mode);
      SDL_Assert (SDL_RenderRect (Self.Renderer, Rect'Access),
                  "SDL_RenderRect");
   end Outline_Rectangle;

   ----------
   -- Clip --
   ----------

   overriding function Is_Clipped (Self : Renderer_Device) return Boolean is
     (Boolean (SDL_RenderClipEnabled (Self.Renderer)));

   overriding function Get_Clip
     (Self : Renderer_Device; Item : out Pixel_Rectangle) return Boolean
   is
      Rect : aliased SDL_Rect := (0, 0, 0, 0);
      Ok   : constant Boolean := Boolean
        (if SDL_RenderClipEnabled (Self.Renderer)
         then SDL_GetRenderClipRect (Self.Renderer, Rect'Access)
         else SDL_GetRenderViewport (Self.Renderer, Rect'Access));
   begin
      Item := (Integer (Rect.x), Integer (Rect.y),
               Natural'Max (0, Integer (Rect.w)),
               Natural'Max (0, Integer (Rect.h)));
      return Ok;
   end Get_Clip;

   overriding function Set_Clip
     (Self : in out Renderer_Device; To : Pixel_Rectangle) return Boolean
   is
      Rect : aliased constant SDL_Rect :=
        (int (To.X), int (To.Y), int (To.Width), int (To.Height));
   begin
      return Boolean (SDL_SetRenderClipRect (Self.Renderer, Rect'Access));
   end Set_Clip;

   overriding function Clear_Clip
     (Self : in out Renderer_Device) return Boolean
   is (Boolean (SDL_SetRenderClipRect (Self.Renderer, null)));

   overriding procedure Flush (Self : in out Renderer_Device) is
      Unused : constant Adi.SDL.C_bool := SDL_FlushRenderer (Self.Renderer);
   begin
      null;
   end Flush;

end Adi.Render_Device.SDL;
