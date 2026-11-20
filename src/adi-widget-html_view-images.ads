--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Image;

--  The view's images: those the asset callback answers, cached by
--  source; those the view derives (inline SVGs, mask silhouettes) within
--  Max_Derived_Images, Max_Pass_SVG_Bytes and Max_Mask_Pixels; and the
--  list marker images every view shares.
private package Adi.Widget.Html_View.Images is

   --  Built once and kept for the life of the program: every view draws
   --  the same list markers, and nothing else can end them. A summary's
   --  disclosure triangle points right while its details element is
   --  closed, down while it is open.
   Disc_Marker   : Image_Owner := Adi.Image.Null_Image_Owner;
   Circle_Marker : Image_Owner := Adi.Image.Null_Image_Owner;
   Square_Marker : Image_Owner := Adi.Image.Null_Image_Owner;
   Closed_Marker : Image_Owner := Adi.Image.Null_Image_Owner;
   Open_Marker   : Image_Owner := Adi.Image.Null_Image_Owner;

   procedure Ensure_Marker_Images;

   --  Past Max_Derived_Images, or with the mask budget unable to take
   --  Pixels more, the derived images no item of this pass uses go, once
   --  a pass.
   procedure Make_Room (Self : in out Html_View; Pixels : Natural := 0);

   --  A vector finalises the elements it drops when it likes, so the
   --  images this view built are released here rather than by Clear.
   procedure Drop_Image_Cache (Self : in out Html_View);

   --  The image at Src, as the asset callback answers for it. One it
   --  answers with none for is not kept, so it is asked again.
   function Resolve_Image
     (Self : in out Html_View;
      Src  : String) return Adi.Image.Image_Handle;

   --  A white silhouette of Img, the image at URL, at Width by Height,
   --  made once and kept with the view's images while the mask budget
   --  holds it; none past it.
   function Mask_Silhouette
     (Self          : in out Html_View;
      URL           : String;
      Img           : Adi.Image.Image_Handle;
      Width, Height : Positive) return Adi.Image.Image_Handle;

   --  The color an element's currentColor is.
   function Current_Color_Of (Style : Resolved_Style) return Color_8;

   function Resolve_Inline_SVG
     (Self   : in out Html_View;
      Source : String;
      Color  : Color_8) return Adi.Image.Image_Handle;

end Adi.Widget.Html_View.Images;
