--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Interfaces.C;
with System;
with Adi.Core;

--  What draws a window's pixels. Widgets and canvases draw through a
--  Device; a driver is a type that implements one, chosen when the window
--  is created from those built in. Coordinates are in pixels of the target,
--  x to the right and y down; colors are straight, not premultiplied,
--  unless a blend says so.
package Adi.Render_Device is

   type Device is limited interface;
   type Device_Access is access all Device'Class;

   --  What a driver can do beyond the operations below, asked once.
   type Capabilities is record
      --  A rectangle's position and its size are each cut to whole pixels,
      --  and a texture is read at whole texels, as SDL's software renderer
      --  does: what draws on it places edges on pixels itself.
      Truncates : Boolean := False;
   end record;

   function Capability (Self : Device) return Capabilities is abstract;

   ---------------------------------------------------------------------
   --  Textures
   ---------------------------------------------------------------------

   --  A picture the device holds; No_Texture is none. One made by a device
   --  is drawn and destroyed by that device only.
   type Texture is private;
   No_Texture : constant Texture;

   type Filter is (Nearest, Linear);

   --  How what is drawn meets what is there.
   type Blend is
     (Replace,  --  takes its place
      Over);    --  straight alpha

   --  Width by Height pixels of 32 bits, alpha highest, then red, green
   --  and blue, rows Pitch bytes apart from Pixels. No_Texture on failure.
   function Create_Texture
     (Self          : in out Device;
      Pixels        : System.Address;
      Width, Height : Positive;
      Pitch         : Positive;
      Scaling       : Filter := Linear) return Texture is abstract;

   procedure Destroy_Texture
     (Self : in out Device; Item : in out Texture) is abstract
     with Post'Class => Item = No_Texture;

   --  0 by 0 when the device cannot say.
   procedure Texture_Size
     (Self          : Device;
      Item          : Texture;
      Width, Height : out Natural) is abstract;

   ---------------------------------------------------------------------
   --  Drawing
   ---------------------------------------------------------------------

   type Float_Point is record
      X, Y : Float := 0.0;
   end record
     with Convention => C;

   type Float_Color is record
      R, G, B, A : Float := 1.0;
   end record
     with Convention => C;

   --  A corner of a triangle: where, its color, and the point of the
   --  texture there, 0 .. 1 across it.
   type Vertex is record
      Position  : Float_Point;
      Color     : Float_Color;
      Tex_Coord : Float_Point;
   end record
     with Convention => C;

   type Vertex_Array is array (Natural range <>) of aliased Vertex
     with Convention => C;
   type Index_Array is array (Natural range <>) of aliased Interfaces.C.int
     with Convention => C;

   --  Triangles of three Indices each into Vertices, counted from its
   --  first; colors between corners blend. With a Source, each pixel is
   --  the texture's there times the color. Vertices are the driver's to
   --  alter: their values after the call are undefined.
   procedure Draw_Triangles
     (Self     : in out Device;
      Vertices : in out Vertex_Array;
      Indices  : Index_Array;
      Source   : Texture := No_Texture;
      Mode     : Blend := Over) is abstract
     with Pre'Class =>
       Indices'Length mod 3 = 0
       and then (for all I of Indices =>
                   Integer (I) in 0 .. Vertices'Length - 1);

   --  As From: all of the texture.
   Whole : constant Adi.Core.Rectangle;

   --  Part From of Source, all of it by default, stretched over To and
   --  multiplied by Tint.
   procedure Draw_Texture
     (Self   : in out Device;
      Source : Texture;
      To     : Adi.Core.Rectangle;
      From   : Adi.Core.Rectangle := Whole;
      Tint   : Float_Color := (others => <>);
      Mode   : Blend := Over) is abstract
     with Pre'Class => Source /= No_Texture;

   --  Whole pixels of one color: the rectangles filled, or one outlined a
   --  pixel wide.
   type Rectangle_List is
     array (Positive range <>) of aliased Adi.Core.Rectangle;

   procedure Fill_Rectangles
     (Self  : in out Device;
      Items : Rectangle_List;
      Tint  : Float_Color;
      Mode  : Blend := Over) is abstract;

   procedure Outline_Rectangle
     (Self : in out Device;
      Item : Adi.Core.Rectangle;
      Tint : Float_Color;
      Mode : Blend := Over) is abstract;

   ---------------------------------------------------------------------
   --  Where drawing lands
   ---------------------------------------------------------------------

   type Pixel_Rectangle is record
      X, Y          : Integer := 0;
      Width, Height : Natural := 0;
   end record;

   --  Nothing is drawn outside the clip. Get_Clip gives it, or unclipped
   --  the target's whole area. Get, Set and Clear are False, and nothing
   --  changed, when the device fails.
   function Is_Clipped (Self : Device) return Boolean is abstract;
   function Get_Clip
     (Self : Device; Item : out Pixel_Rectangle) return Boolean is abstract;
   function Set_Clip
     (Self : in out Device; To : Pixel_Rectangle) return Boolean is abstract;
   function Clear_Clip (Self : in out Device) return Boolean is abstract;

   --  What was drawn reaches the target now, for a reader of its pixels.
   procedure Flush (Self : in out Device) is abstract;

private

   use type Adi.Core.Pixel_Type;

   --  A driver's own value: an address for those that hold a pointer.
   type Texture is new System.Address;
   No_Texture : constant Texture := Texture (System.Null_Address);

   Whole : constant Adi.Core.Rectangle :=
     (X => 0.0, Y => 0.0, Width => -1.0, Height => -1.0);

end Adi.Render_Device;
