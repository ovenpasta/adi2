--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

private with Adi.VG.Buffers;
private with Adi.VG.Raster;
private with Interfaces;
with Adi.VG.Paths;

--  Pixels in memory that shapes are drawn on, with clips and layers as
--  Adi.VG.Canvases describes them. A clip or layer popped that was not
--  pushed is ignored.
package Adi.VG.Software with SPARK_Mode, Always_Terminates is

   --  Limits listed in docs/limits.md. Layers within one another that have
   --  pixels of their own: past it a layer's opacity goes to each thing
   --  drawn in it.
   Max_Layers : constant := 8;

   --  Clips within one another: past it nothing is drawn.
   Max_Clips : constant := 16;

   type Software_Canvas (Width, Height : Side) is limited private;

   --  All that Self holds; it is then as new.
   procedure Free (Self : in out Software_Canvas);

   subtype Canvas_Pixels is Pixel_Array
     with Predicate =>
       Canvas_Pixels'First = 0 and then Canvas_Pixels'Last >= -1;

   --  Outside any layer, what is drawn so far: Width * Height pixels from 0,
   --  rows top down. Null when nothing is.
   function Pixels
     (Self : Software_Canvas) return access constant Canvas_Pixels;

   procedure Fill
     (Self      : in out Software_Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Rule      : Fill_Rule;
      Paint     : VG.Paint;
      Opacity   : Unit);
   procedure Stroke
     (Self      : in out Software_Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Style     : Stroke_Style;
      Paint     : VG.Paint;
      Opacity   : Unit);
   procedure Fill_Picture
     (Self            : in out Software_Canvas;
      Path            : Paths.Path;
      To_Device       : Matrix;
      Image           : Picture;
      Picture_To_User : Matrix;
      Opacity         : Unit);

   procedure Begin_Clip (Self : in out Software_Canvas);
   procedure Add_Clip
     (Self      : in out Software_Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Rule      : Fill_Rule);
   procedure End_Clip (Self : in out Software_Canvas);
   procedure Pop_Clip (Self : in out Software_Canvas);

   procedure Push_Layer (Self : in out Software_Canvas; Opacity : Unit);
   procedure Pop_Layer (Self : in out Software_Canvas);

private

   type Pixels_Access is access Canvas_Pixels;
   type Mask is array (Natural range <>) of Interfaces.Unsigned_8
     with Predicate => Mask'First = 0 and then Mask'Last >= -1;
   type Mask_Access is access Mask;

   --  Pixels X1 .. X2 of rows Y1 .. Y2, none at first.
   type Box is record
      X1, Y1 : Side := Side'Last;
      X2, Y2 : Integer range -1 .. Side'Last - 1 := -1;
   end record;

   --  The rows an array of pixels or a mask is of, Width a row.
   type Row_Range is record
      First, Count, Width : Side := 0;
   end record;

   subtype Clip_Number is Natural range 0 .. Max_Clips;
   subtype Layer_Number is Natural range 0 .. Max_Layers;

   --  A clip begun: while Open, the paths added so far, as Spans while
   --  there is one and in Union, by pixel of Rows, from the second on.
   type Clip is record
      Open    : Boolean := True;
      Spans   : Raster.Span_Buffers.Buffer;
      Union   : Mask_Access;
      Rows    : Row_Range;
      Covered : Box;
   end record;
   type Clip_Stack is array (Positive range 1 .. Max_Clips) of Clip;

   --  Outer_Clips is how many were begun before the layer: they apply to
   --  it as a whole and not to what is drawn in it. Pixels are those of
   --  Rows, all that such clips show; one popped keeps them, transparent.
   type Layer is record
      Pixels      : Pixels_Access;
      Rows        : Row_Range;
      Drawn       : Box;
      Opacity     : Unit := 1.0;
      Outer_Clips : Clip_Number := 0;
   end record;
   type Layer_Stack is array (Layer_Number) of Layer;

   --  A layer past Max_Layers; Outer_Fade is the canvas's Fade around it.
   type Flat_Layer is record
      Outer_Clips : Clip_Number := 0;
      Outer_Fade  : Unit := 1.0;
   end record;
   package Flat_Buffers is new Buffers (Flat_Layer, (others => <>));

   type Software_Canvas (Width, Height : Side) is limited record
      Clips      : Clip_Stack;
      --  Layer 0 is the canvas itself.
      Layers     : Layer_Stack;
      --  The innermost ones.
      Clip       : Clip_Number := 0;
      Layer      : Layer_Number := 0;
      --  Those past Max_Layers, and their opacities multiplied.
      Flat       : Flat_Buffers.Buffer;
      Fade       : Unit := 1.0;
      --  Clips past Max_Clips, and what is pushed within them.
      Skipped    : Natural := 0;
      --  A mask to use again, all 0.
      Spare      : Mask_Access;
      Work       : Raster.Workspace;
      --  What is being drawn, before and after clipping.
      Raw, Spans : Raster.Span_Buffers.Buffer;
   end record;

end Adi.VG.Software;
