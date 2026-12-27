--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Fixed;

package body Recording_Canvases is

   use Ada.Strings.Unbounded;
   use Adi.VG;

   function Image (V : Float) return String is
     (Ada.Strings.Fixed.Trim (Integer (V)'Image, Ada.Strings.Left));

   function Image (R : Rect) return String is
     (Image (R.X) & "," & Image (R.Y) & "," & Image (R.W) & "," & Image (R.H));

   function Image (P : Paint) return String is
      Hex : constant String := "0123456789ABCDEF";
      function Channel (V : Unit) return String is
        (Hex (Integer (V * 255.0) / 16 + 1) & Hex (Integer (V * 255.0) mod 16 + 1));
   begin
      return (case P.Kind is
                 when Solid  => "#" & Channel (P.Color.R) & Channel (P.Color.G) & Channel (P.Color.B),
                 when others => P.Kind'Image);
   end Image;

   procedure Fill
     (Self      : in out Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Rule      : Fill_Rule;
      Paint     : Adi.VG.Paint;
      Opacity   : Unit) is
   begin
      Append (Self.Log, "fill(" & Image (Paths.Extents (Path, To_Device)) & " " & Image (Paint) & ") ");
   end Fill;

   procedure Stroke
     (Self      : in out Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Style     : Stroke_Style;
      Paint     : Adi.VG.Paint;
      Opacity   : Unit) is
   begin
      Append (Self.Log,
              "stroke(" & Image (Paths.Extents (Path, To_Device)) & " " & Image (Paint)
              & " w" & Image (Style.Width) & " d" & Image (Float (Style.Dash_Count)) & ") ");
   end Stroke;

   procedure Fill_Picture
     (Self            : in out Canvas;
      Path            : Paths.Path;
      To_Device       : Matrix;
      Image           : Picture;
      Picture_To_User : Matrix;
      Opacity         : Unit) is
   begin
      Append (Self.Log, "picture(" & Recording_Canvases.Image (Paths.Extents (Path, To_Device)) & ") ");
   end Fill_Picture;

   procedure Begin_Clip (Self : in out Canvas) is
   begin
      Append (Self.Log, "begin-clip ");
   end Begin_Clip;

   procedure Add_Clip
     (Self      : in out Canvas;
      Path      : Paths.Path;
      To_Device : Matrix;
      Rule      : Fill_Rule) is
   begin
      Append (Self.Log, "add-clip(" & Image (Paths.Extents (Path, To_Device)) & ") ");
   end Add_Clip;

   procedure End_Clip (Self : in out Canvas) is
   begin
      Append (Self.Log, "end-clip ");
   end End_Clip;

   procedure Pop_Clip (Self : in out Canvas) is
   begin
      Append (Self.Log, "pop-clip ");
   end Pop_Clip;

   procedure Push_Layer (Self : in out Canvas; Opacity : Unit) is
   begin
      Append (Self.Log, "push-layer(" & Image (Opacity * 100.0) & ") ");
   end Push_Layer;

   procedure Pop_Layer (Self : in out Canvas) is
   begin
      Append (Self.Log, "pop-layer ");
   end Pop_Layer;

end Recording_Canvases;
