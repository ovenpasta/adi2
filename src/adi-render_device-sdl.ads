--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.SDL.Render;
with Adi.SDL.Surface;

--  The driver over an SDL_Renderer, whichever backend SDL gave it.
package Adi.Render_Device.SDL is

   type Renderer_Device is limited new Device with private;

   --  Draws with Renderer, which the caller keeps and destroys after.
   function Create
     (Renderer : Adi.SDL.Render.SDL_Renderer_Ptr) return Renderer_Device;

   function Renderer
     (Self : Renderer_Device) return Adi.SDL.Render.SDL_Renderer_Ptr;

   --  The same texture, for code that holds SDL's own.
   function To_Texture (Item : Adi.SDL.Render.SDL_Texture_Ptr) return Texture;
   function To_SDL (Item : Texture) return Adi.SDL.Render.SDL_Texture_Ptr;

   --  A texture of Surface, whatever its pixel format. No_Texture on
   --  failure.
   function Create_From_Surface
     (Self    : in out Renderer_Device'Class;
      Surface : not null Adi.SDL.Surface.SDL_Surface_Ptr) return Texture;

   overriding function Capability (Self : Renderer_Device) return Capabilities;

   overriding function Create_Texture
     (Self          : in out Renderer_Device;
      Pixels        : System.Address;
      Width, Height : Positive;
      Pitch         : Positive;
      Scaling       : Filter := Linear) return Texture;

   overriding procedure Destroy_Texture
     (Self : in out Renderer_Device; Item : in out Texture);

   overriding procedure Texture_Size
     (Self          : Renderer_Device;
      Item          : Texture;
      Width, Height : out Natural);

   overriding procedure Draw_Triangles
     (Self     : in out Renderer_Device;
      Vertices : in out Vertex_Array;
      Indices  : Index_Array;
      Source   : Texture := No_Texture;
      Mode     : Blend := Over);

   overriding procedure Draw_Texture
     (Self   : in out Renderer_Device;
      Source : Texture;
      To     : Adi.Core.Rectangle;
      From   : Adi.Core.Rectangle := Whole;
      Tint   : Float_Color := (others => <>);
      Mode   : Blend := Over);

   overriding procedure Fill_Rectangles
     (Self  : in out Renderer_Device;
      Items : Rectangle_List;
      Tint  : Float_Color;
      Mode  : Blend := Over);

   overriding procedure Outline_Rectangle
     (Self : in out Renderer_Device;
      Item : Adi.Core.Rectangle;
      Tint : Float_Color;
      Mode : Blend := Over);

   overriding function Is_Clipped (Self : Renderer_Device) return Boolean;
   overriding function Get_Clip
     (Self : Renderer_Device; Item : out Pixel_Rectangle) return Boolean;
   overriding function Set_Clip
     (Self : in out Renderer_Device; To : Pixel_Rectangle) return Boolean;
   overriding function Clear_Clip
     (Self : in out Renderer_Device) return Boolean;

   overriding procedure Flush (Self : in out Renderer_Device);

private

   type Renderer_Device is limited new Device with record
      Renderer : Adi.SDL.Render.SDL_Renderer_Ptr;
      Can      : Capabilities;
   end record;

end Adi.Render_Device.SDL;
