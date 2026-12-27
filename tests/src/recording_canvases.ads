--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Unbounded;
with Adi.VG.Canvases;
with Adi.VG.Paths;

--  A canvas that writes down what it is asked to draw.
package Recording_Canvases is

   type Canvas is limited record
      Log : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   procedure Fill
     (Self      : in out Canvas;
      Path      : Adi.VG.Paths.Path;
      To_Device : Adi.VG.Matrix;
      Rule      : Adi.VG.Fill_Rule;
      Paint     : Adi.VG.Paint;
      Opacity   : Adi.VG.Unit);
   procedure Stroke
     (Self      : in out Canvas;
      Path      : Adi.VG.Paths.Path;
      To_Device : Adi.VG.Matrix;
      Style     : Adi.VG.Stroke_Style;
      Paint     : Adi.VG.Paint;
      Opacity   : Adi.VG.Unit);
   procedure Fill_Picture
     (Self            : in out Canvas;
      Path            : Adi.VG.Paths.Path;
      To_Device       : Adi.VG.Matrix;
      Image           : Adi.VG.Picture;
      Picture_To_User : Adi.VG.Matrix;
      Opacity         : Adi.VG.Unit);
   procedure Begin_Clip (Self : in out Canvas);
   procedure Add_Clip
     (Self      : in out Canvas;
      Path      : Adi.VG.Paths.Path;
      To_Device : Adi.VG.Matrix;
      Rule      : Adi.VG.Fill_Rule);
   procedure End_Clip (Self : in out Canvas);
   procedure Pop_Clip (Self : in out Canvas);
   procedure Push_Layer (Self : in out Canvas; Opacity : Adi.VG.Unit);
   procedure Pop_Layer (Self : in out Canvas);

   package Target is new Adi.VG.Canvases (Canvas);

end Recording_Canvases;
