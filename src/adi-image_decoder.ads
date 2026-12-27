--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Vectors;
with System;
with System.Storage_Elements;
with Adi.SDL.Surface;

--  Raster images decoded in Ada, by wuffada (vendor/wuffada): PNG and
--  APNG, JPEG, GIF, WebP and BMP, told apart by their first bytes. Every
--  surface is ARGB8888 with straight alpha, and the caller's to destroy.
package Adi.Image_Decoder is

   subtype Surface_Ptr is Adi.SDL.Surface.SDL_Surface_Ptr;

   --------------
   --  Limits  --
   --------------

   --  Pixels of a picture, of an animation those of all its frames; past
   --  it there is none.
   Max_Pixels : constant := 128 * 1_024 * 1_024;

   --  The picture in Length bytes at Data, the first frame of an animation;
   --  of one cut short, what can be read. Null when nothing can, or when
   --  they are none of the formats.
   function Decode
     (Data   : System.Address;
      Length : System.Storage_Elements.Storage_Count) return Surface_Ptr;

   --  The same of a file's bytes; null also when it cannot be read.
   function Decode_File (Path : String) return Surface_Ptr;

   --  The pixels the header has Decode make, read without decoding; 0 when
   --  it would give null for the header alone.
   function Pixel_Count
     (Data   : System.Address;
      Length : System.Storage_Elements.Storage_Count) return Natural
     with Post => Pixel_Count'Result <= Max_Pixels;

   --  One frame of an animation as it is shown, the frames before it
   --  under it where the file has them stay.
   type Frame is record
      Surface  : Surface_Ptr;
      Delay_Ms : Natural := 0;
   end record;

   package Frame_Vectors is new Ada.Containers.Vectors (Positive, Frame);

   --  Every frame, one for a still picture, none where Decode gives null.
   --  A file broken after some frames gives those.
   function Decode_Frames
     (Data   : System.Address;
      Length : System.Storage_Elements.Storage_Count)
      return Frame_Vectors.Vector;

   function Decode_Frames_File (Path : String) return Frame_Vectors.Vector;

end Adi.Image_Decoder;
