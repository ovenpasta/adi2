--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Image;
with Adi.Widget.Html_View.Layout_Types;  use Adi.Widget.Html_View.Layout_Types;

--  The view's images: those the asset callback answers, cached by
--  source; those the view derives (inline SVGs, mask silhouettes) within
--  Max_Derived_Images and Max_Mask_Pixels; and the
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

   --  What the asset callback in force answers for Src: an image cached
   --  from before, else its answer (Ask_Asset_Callback), Available with
   --  an image that is not valid as Pending. An image answered is kept;
   --  an absent one is not, so it is asked again. The one place the
   --  view asks.
   function Load_Asset
     (Self : in out Html_View;
      Src  : String) return Asset_Result;

   --  The image Load_Asset answers for Src, or none.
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

   --  Where an image of Natural_W by Natural_H goes in Box: at Size and
   --  Position, as CSS Backgrounds 3 3.6 and 3.9 and CSS Masking 1 have
   --  it. One without a size of its own (zero), as a gradient, fills
   --  Box where Size leaves it to. Px resolves a length, a percentage
   --  of Of_Size. Empty where nothing is drawn.
   function Placed_Image
     (Box                  : Rectangle;
      Size                 : Mask_Size_Value;
      Position             : Object_Position_Value;
      Natural_W, Natural_H : Pixel_Type;
      Px                   : not null access function
        (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type) return Rectangle;

   --  The images L's shown backgrounds name, asked for (Load_Asset), one
   --  not there once a layout: Absent has those.
   procedure Load_Backgrounds
     (Self   : in out Html_View;
      L      : Document_Layout;
      Absent : in out Absent_Maps.Map);

   --  A layer of more than Few_Tiles tiles, none over Pattern_Side
   --  pixels a side, is drawn from an image of them repeated into about
   --  that: a draw call each would make a tiny tile cost a frame.
   Few_Tiles    : constant := 64.0;
   Pattern_Side : constant := 256.0;

   --  Adi.Widget.Background_Layers for item Index of the view: the
   --  images there are by now. One of many small tiles, or one a rounded
   --  corner cuts, is drawn from an image kept among the derived ones;
   --  past their budget the first draws nothing, the second is square.
   function Painted_Layers
     (Self : in out Html_View; Index : Positive; Shape : Rectangle; Radii : Corner_Pixels)
      return Painted_Layer_Vectors.Vector;

   --  The color an element's currentColor is.
   function Current_Color_Of (Style : Resolved_Style) return Color_8;

   --  Whether an inline svg drawn from Source draws nothing of its own:
   --  it is sized zero, as a container of definitions is, or draws only
   --  through <use> elements naming another file (an icon sprite), which
   --  is not fetched.
   function Draws_Nothing (Source : String) return Boolean;

   --  The image cached under Key, marked used by this layout pass; or
   --  none.
   function Lookup_Image
     (Self : in out Html_View;
      Key  : String) return Adi.Image.Image_Handle;

   --  The image cached under Key, or none, leaving it as it is.
   function Peek_Image (Self : Html_View; Key : String) return Adi.Image.Image_Handle;

   --  Img cached under Key; owned by the view when Own holds it, and then
   --  counted among the derived images, a silhouette's Pixels with it.
   procedure Add_Image
     (Self   : in out Html_View;
      Key    : String;
      Img    : Adi.Image.Image_Handle;
      Own    : Adi.Image.Image_Owner := Adi.Image.Null_Image_Owner;
      Pixels : Natural := 0);

   --  Whether one more derived image fits, of Pixels if a silhouette,
   --  once room is made.
   function May_Derive (Self : in out Html_View; Pixels : Natural := 0) return Boolean;

   --  The cache key of an inline svg's image: the SHA-256 of the text it
   --  is drawn from, and its currentColor.
   function Inline_SVG_Key (Digest : String; Color : Color_8) return String;

end Adi.Widget.Html_View.Images;
