--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Adi.VG.Paths;

--  A signature: its instances use what it names.
pragma Warnings (Off, "*is not referenced*");


--  What a drawing is drawn on: an instance names a back end's own type and
--  operations. Adi.VG.Software fills pixels in memory; one over a GPU
--  renderer would tessellate what Paths.Flatten and Strokes.Outline give
--  it. Every call carries all it needs, so a canvas keeps no state but its
--  clips and layers.
generic
   type Canvas (<>) is limited private;

   --  To_Device maps the path, and the paint's user space, to pixels.
   with procedure Fill
     (Self      : in out Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Rule      : Fill_Rule;
      Paint     : VG.Paint;
      Opacity   : Unit) is <>;

   with procedure Stroke
     (Self      : in out Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Style     : Stroke_Style;
      Paint     : VG.Paint;
      Opacity   : Unit) is <>;

   --  Path filled with Image, which Picture_To_User maps, a pixel a unit, to
   --  the path's user space.
   with procedure Fill_Picture
     (Self            : in out Canvas;
      Path            : Paths.Path;
      To_Device       : Matrix;
      Image           : Picture;
      Picture_To_User : Matrix;
      Opacity         : Unit) is <>;

   --  A clip is the union of the paths added between Begin_Clip and
   --  End_Clip, within the clip in force; from End_Clip to its Pop_Clip
   --  nothing is drawn outside it. Nothing added clips everything. Clips
   --  nest, also between Begin_Clip and End_Clip, where a clip pushed
   --  bounds the paths added until it is popped.
   with procedure Begin_Clip (Self : in out Canvas) is <>;
   with procedure Add_Clip
     (Self      : in out Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Rule      : Fill_Rule) is <>;
   with procedure End_Clip (Self : in out Canvas) is <>;
   with procedure Pop_Clip (Self : in out Canvas) is <>;

   --  What is drawn until the matching Pop_Layer is drawn together, then
   --  composited once at Opacity.
   with procedure Push_Layer (Self : in out Canvas; Opacity : Unit) is <>;
   with procedure Pop_Layer (Self : in out Canvas) is <>;
package Adi.VG.Canvases with SPARK_Mode is
end Adi.VG.Canvases;
