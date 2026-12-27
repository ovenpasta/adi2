--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  A canvas and a decoder of nothing but their profiles: the renderer is
--  proven for any.
with Adi.SVG_DOM.Drawing;
with Adi.VG.Canvases;
with Adi.VG.Paths;
private package Adi.SVG_DOM.Proof_Drawing with SPARK_Mode is
   use Adi.VG;
   type Canvas is limited record
      Calls : Natural := 0;
   end record;
   procedure Fill
     (Self : in out Canvas; Path : Paths.Path; To_Device : Matrix; Rule : Fill_Rule;
      Paint : VG.Paint; Opacity : Unit)
     with Import, Global => null, Always_Terminates;
   procedure Stroke
     (Self : in out Canvas; Path : Paths.Path; To_Device : Matrix;
      Style : Stroke_Style; Paint : VG.Paint; Opacity : Unit)
     with Import, Global => null, Always_Terminates;
   procedure Fill_Picture
     (Self : in out Canvas; Path : Paths.Path; To_Device : Matrix; Image : Picture;
      Picture_To_User : Matrix; Opacity : Unit)
     with Import, Global => null, Always_Terminates;
   procedure Begin_Clip (Self : in out Canvas)
     with Import, Global => null, Always_Terminates;
   procedure Add_Clip
     (Self : in out Canvas; Path : Paths.Path; To_Device : Matrix; Rule : Fill_Rule)
     with Import, Global => null, Always_Terminates;
   procedure End_Clip (Self : in out Canvas)
     with Import, Global => null, Always_Terminates;
   procedure Pop_Clip (Self : in out Canvas)
     with Import, Global => null, Always_Terminates;
   procedure Push_Layer (Self : in out Canvas; Opacity : Unit)
     with Import, Global => null, Always_Terminates;
   procedure Pop_Layer (Self : in out Canvas)
     with Import, Global => null, Always_Terminates;
   function Pixel_Count (Data : String) return Natural
     with Import, Global => null;
   procedure Decode (Data : String; Image : out Picture_Access)
     with Import, Global => null, Always_Terminates;

   package Target is new Adi.VG.Canvases (Canvas);
   package Drawing is new Adi.SVG_DOM.Drawing (Target, Pixel_Count, Decode);
end Adi.SVG_DOM.Proof_Drawing;
