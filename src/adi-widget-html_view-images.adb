--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Strings;
with Ada.Strings.Fixed;
with Adi.SDL.Surface;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;

with Adi.Widget.Html_View.Documents;

package body Adi.Widget.Html_View.Images is

   --  Cached SVG marker images (created lazily on first use)
   Marker_White : constant Color_8 := (R => 255, G => 255, B => 255, A => 255);
   Marker_Clear : constant Color_8 := (R => 0, G => 0, B => 0, A => 0);
   Marker_SVG_Size : constant Size_2D := (16.0, 16.0);

   procedure Ensure_Marker_Images is
   begin
      if Adi.Image.Is_Owned (Disc_Marker) then
         return;
      end if;

      --  Filled circle (disc)
      Disc_Marker := Load_SVG_Path
        (Path_Data    => "M8 2 A6 6 0 1 0 8 14 A6 6 0 1 0 8 2 Z",
         Size         => Marker_SVG_Size,
         Fill         => Marker_White,
         Stroke_Width => 0.0,
         Stroke       => Marker_Clear,
         Tintable     => True);

      --  Hollow circle
      Circle_Marker := Load_SVG_Path
        (Path_Data    => "M8 2 A6 6 0 1 0 8 14 A6 6 0 1 0 8 2 Z",
         Size         => Marker_SVG_Size,
         Fill         => Marker_Clear,
         Stroke_Width => 1.5,
         Stroke       => Marker_White,
         Tintable     => True);

      --  Filled square
      Square_Marker := Load_SVG_Path
        (Path_Data    => "M3 3 H13 V13 H3 Z",
         Size         => Marker_SVG_Size,
         Fill         => Marker_White,
         Stroke_Width => 0.0,
         Stroke       => Marker_Clear,
         Tintable     => True);

      --  Disclosure triangles, pointing right and down
      Closed_Marker := Load_SVG_Path
        (Path_Data    => "M4 2 L13 8 L4 14 Z",
         Size         => Marker_SVG_Size,
         Fill         => Marker_White,
         Stroke_Width => 0.0,
         Stroke       => Marker_Clear,
         Tintable     => True);
      Open_Marker := Load_SVG_Path
        (Path_Data    => "M2 4 H14 L8 13 Z",
         Size         => Marker_SVG_Size,
         Fill         => Marker_White,
         Stroke_Width => 0.0,
         Stroke       => Marker_Clear,
         Tintable     => True);
   end Ensure_Marker_Images;

   --  Where this source is cached, or zero. Separate from what is
   --  cached there, because a stale borrowed entry has to be replaced
   --  rather than merely missed.
   function Cache_Index
     (Self : Html_View;
      Src  : String) return Natural
   is
      Position : constant Image_Index_Maps.Cursor := Self.Doc.Image_Index.Find (Src);
   begin
      return (if Image_Index_Maps.Has_Element (Position)
              then Image_Index_Maps.Element (Position) else 0);
   end Cache_Index;

   function Lookup_Image
     (Self : in out Html_View;
      Key  : String) return Adi.Image.Image_Handle
   is
      At_Index : constant Natural := Cache_Index (Self, Key);
   begin
      if At_Index = 0 then
         return Adi.Image.Null_Image_Handle;
      end if;
      Self.Doc.Image_Cache.Reference (At_Index).Used := Self.Layout_Passes;
      return Self.Doc.Image_Cache.Element (At_Index).Img;
   end Lookup_Image;

   function Peek_Image (Self : Html_View; Key : String) return Adi.Image.Image_Handle is
      At_Index : constant Natural := Cache_Index (Self, Key);
   begin
      return (if At_Index = 0 then Adi.Image.Null_Image_Handle
              else Self.Doc.Image_Cache.Element (At_Index).Img);
   end Peek_Image;

   procedure Add_Image
     (Self   : in out Html_View;
      Key    : String;
      Img    : Adi.Image.Image_Handle;
      Own    : Adi.Image.Image_Owner := Adi.Image.Null_Image_Owner;
      Pixels : Natural := 0) is
   begin
      Self.Doc.Image_Cache.Append
        (New_Item =>
           Cached_Image'(Src    => To_Unbounded_String (Key),
                         Img    => Img,
                         Own    => Own,
                         Used   => Self.Layout_Passes,
                         Pixels => Pixels));
      Self.Doc.Image_Index.Include (Key, Self.Doc.Image_Cache.Last_Index);
      if Adi.Image.Is_Owned (Own) then
         Self.Doc.Derived_Images := Self.Doc.Derived_Images + 1;
         Self.Doc.Mask_Pixels := Self.Doc.Mask_Pixels + Pixels;
      end if;
   end Add_Image;

   --  Entry I gone, the last moved into its place; an image the view
   --  derived is released.
   procedure Remove_Image (Self : in out Html_View; I : Positive) is
      procedure Give_Up (C : in out Cached_Image) is
      begin
         if Adi.Image.Is_Owned (C.Own) then
            Self.Doc.Derived_Images := Self.Doc.Derived_Images - 1;
            Self.Doc.Mask_Pixels := Self.Doc.Mask_Pixels - C.Pixels;
         end if;
         Adi.Image.Release (C.Own);
         C.Img := Adi.Image.Null_Image_Handle;
      end Give_Up;
      Last : constant Positive := Self.Doc.Image_Cache.Last_Index;
   begin
      Self.Doc.Image_Index.Delete (To_String (Self.Doc.Image_Cache (I).Src));
      Self.Doc.Image_Cache.Update_Element (I, Give_Up'Access);
      if I /= Last then
         Self.Doc.Image_Cache.Replace_Element (I, Self.Doc.Image_Cache.Last_Element);
         Self.Doc.Image_Index.Replace (To_String (Self.Doc.Image_Cache (I).Src), I);
      end if;
      Self.Doc.Image_Cache.Delete_Last;
   end Remove_Image;

   procedure Make_Room (Self : in out Html_View; Pixels : Natural := 0) is
   begin
      if (Self.Doc.Derived_Images >= Max_Derived_Images
          or else Pixels > Max_Mask_Pixels - Self.Doc.Mask_Pixels)
        and then Self.Doc.Swept_Pass /= Self.Layout_Passes
      then
         for I in reverse 1 .. Self.Doc.Image_Cache.Last_Index loop
            if Adi.Image.Is_Owned (Self.Doc.Image_Cache (I).Own)
              and then Self.Doc.Image_Cache (I).Used /= Self.Layout_Passes
            then
               Remove_Image (Self, I);
            end if;
         end loop;
         Self.Doc.Swept_Pass := Self.Layout_Passes;
      end if;
   end Make_Room;

   function May_Derive (Self : in out Html_View; Pixels : Natural := 0) return Boolean is
   begin
      Make_Room (Self, Pixels);
      return Self.Doc.Derived_Images < Max_Derived_Images
        and then Pixels <= Max_Mask_Pixels - Self.Doc.Mask_Pixels;
   end May_Derive;

   procedure Drop_Image_Cache (Self : in out Html_View) is
      procedure Give_Up (C : in out Cached_Image);

      procedure Give_Up (C : in out Cached_Image) is
      begin
         Adi.Image.Release (C.Own);
         C.Img := Adi.Image.Null_Image_Handle;
      end Give_Up;
   begin
      for I in 1 .. Natural (Self.Doc.Image_Cache.Length) loop
         Self.Doc.Image_Cache.Update_Element (I, Give_Up'Access);
      end loop;
      Self.Doc.Image_Cache.Clear;
      Self.Doc.Image_Index.Clear;
      Self.Doc.Derived_Images := 0;
      Self.Doc.Mask_Pixels := 0;
   end Drop_Image_Cache;

   function Load_Asset
     (Self : in out Html_View;
      Src  : String) return Asset_Result
   is
      Answer : Asset_Result := (State => Pending);
   begin
      if Src'Length = 0 then
         return Answer;
      end if;

      declare
         At_Index : constant Natural := Cache_Index (Self, Src);
      begin
         if At_Index /= 0 then
            declare
               Img : constant Adi.Image.Image_Handle := Self.Doc.Image_Cache.Element (At_Index).Img;
            begin
               --  A borrowed image whose owner has let go. Asking again
               --  is the only way this view can recover: it cannot
               --  reload what it never owned.
               if Adi.Image.Is_Valid (Img) then
                  return (State => Available, Image => Img);
               end if;
            end;
            Remove_Image (Self, At_Index);
         end if;
      end;

      if Self.On_Load_Asset /= null or else Self.On_Load_Asset_Result /= null then
         declare
            Self_H : constant Html_View_Handle :=
              Try_As_Html_View (Get_Handle (Widget'Class (Self)));
            Lent   : constant Document_Generation := Documents.Generation (Self.Doc_Owner);
         begin
            if Self.On_Load_Asset_Result /= null then
               Answer := Self.On_Load_Asset_Result (Self_H, Src);
            else
               --  The image callback's answer: an image or none yet.
               declare
                  Img : constant Adi.Image.Image_Handle := Self.On_Load_Asset (Self_H, Src);
               begin
                  if Adi.Image.Is_Valid (Img) then
                     Answer := (State => Available, Image => Img);
                  end if;
               end;
            end if;
            Documents.Check_Unreplaced (Self.Doc_Owner, Lent);
         exception
            --  The application's, not the document's (see Fail); an
            --  overflow is the document's depth.
            when Storage_Error =>
               raise;
            when others =>
               Self.Callback_Raised := True;
               raise;
         end;
      end if;

      if Answer.State = Available then
         if not Adi.Image.Is_Valid (Answer.Image) then
            return (State => Pending);
         end if;
         --  Borrowed: whoever answered the callback owns it.
         Add_Image (Self, Src, Answer.Image);
      end if;
      return Answer;
   end Load_Asset;

   function Resolve_Image
     (Self : in out Html_View;
      Src  : String) return Adi.Image.Image_Handle
   is
      Answer : constant Asset_Result := Load_Asset (Self, Src);
   begin
      return (if Answer.State = Available then Answer.Image else Adi.Image.Null_Image_Handle);
   end Resolve_Image;

   function Draws_Nothing (Source : String) return Boolean is
      L : constant String := Ada.Characters.Handling.To_Lower (Source);
      Root_Start : constant Natural := Ada.Strings.Fixed.Index (L, "<svg");
      Root_End : constant Natural :=
        (if Root_Start = 0 then 0 else Ada.Strings.Fixed.Index (L, ">", From => Root_Start));
      Root : String renames
        L ((if Root_End = 0 then L'First else Root_Start) .. (if Root_End = 0 then L'First - 1 else Root_End));
      --  An element named Tag, not one whose name only starts so
      --  (<line, not <linearGradient).
      function Has (Tag : String) return Boolean is
         K : Natural := L'First;
      begin
         loop
            K := Ada.Strings.Fixed.Index (L, Tag, From => K);
            exit when K = 0;
            if K + Tag'Length > L'Last
              or else L (K + Tag'Length) in ' ' | '>' | '/' | ASCII.HT | ASCII.LF | ASCII.CR
            then
               return True;
            end if;
            K := K + Tag'Length;
         end loop;
         return False;
      end Has;
      function Root_Has (Attribute : String) return Boolean is
        (Ada.Strings.Fixed.Index (Root, Attribute) > 0);
      K     : Natural := L'First;
      Found : Boolean := False;
   begin
      if Root_Has (" width=""0""") or else Root_Has (" width='0'")
        or else Root_Has (" height=""0""") or else Root_Has (" height='0'")
      then
         return True;
      end if;
      if Has ("<path") or else Has ("<rect") or else Has ("<circle")
        or else Has ("<ellipse") or else Has ("<line") or else Has ("<polyline")
        or else Has ("<polygon") or else Has ("<text") or else Has ("<image")
        or else Has ("<foreignobject")
      then
         return False;
      end if;
      loop
         K := Ada.Strings.Fixed.Index (L, "<use", From => K);
         exit when K = 0;
         Found := True;
         declare
            Stop : constant Natural := Ada.Strings.Fixed.Index (L, ">", From => K);
            Href : constant Natural :=
              (if Stop = 0 then 0
               else Ada.Strings.Fixed.Index (L (K .. Stop), "href="));
         begin
            if Href = 0 or else Href + 6 > Stop or else L (Href + 6) = '#' then
               return False;
            end if;
            K := Stop;
         end;
      end loop;
      return Found;
   end Draws_Nothing;

   function Mask_Silhouette
     (Self          : in out Html_View;
      URL           : String;
      Img           : Adi.Image.Image_Handle;
      Width, Height : Positive) return Adi.Image.Image_Handle
   is
      use type Adi.SDL.Surface.SDL_Surface_Ptr;

      Cache_Key : constant String :=
        Joined ("__adi_mask__:" & Width'Image & Height'Image & ":", URL);
      Found     : constant Adi.Image.Image_Handle := Lookup_Image (Self, Cache_Key);

      --  W by H pixels, as a count the budget can compare, capped past
      --  it; NaN as none.
      function Count (W, H : Pixel_Type) return Natural is
         function Side (V : Pixel_Type) return Long_Long_Integer is
           (if V >= 0.0 then Long_Long_Integer (Pixel_Type'Ceiling (Pixel_Type'Min (V, Max_Mask_Extent)))
            else 0);
      begin
         return Natural (Long_Long_Integer'Min
                           (Long_Long_Integer (Max_Mask_Pixels) + 1, Side (W) * Side (H)));
      end Count;

      Iw, Ih : Pixel_Type;
   begin
      if Found /= Adi.Image.Null_Image_Handle then
         return Found;
      end if;
      --  An SVG is drawn at Width by Height within Adi.Image's caps, a
      --  raster image at its own size.
      Adi.Image.Get_Size (Img, Iw, Ih);
      if not May_Derive
        (Self,
         (if Adi.Image.Get_Surface (Img) /= null then Count (Iw, Ih)
          else Natural'Min (Natural (Adi.Image.Max_SVG_Pixels),
                            Count (Pixel_Type (Width), Pixel_Type (Height)))))
      then
         return Adi.Image.Null_Image_Handle;
      end if;
      declare
         Own : Adi.Image.Image_Owner := Adi.Image.Silhouette (Img, Width, Height);
         Sw, Sh : Pixel_Type;
      begin
         if not Adi.Image.Is_Owned (Own) then
            return Adi.Image.Null_Image_Handle;
         end if;
         Adi.Image.Get_Size (Adi.Image.To_Handle (Own), Sw, Sh);
         if not May_Derive (Self, Count (Sw, Sh)) then
            Adi.Image.Release (Own);
            return Adi.Image.Null_Image_Handle;
         end if;
         Add_Image (Self, Cache_Key, Adi.Image.To_Handle (Own), Own, Count (Sw, Sh));
         return Adi.Image.To_Handle (Own);
      end;
   end Mask_Silhouette;

   function Current_Color_Of (Style : Resolved_Style) return Color_8 is
      R, G, B, A : Adi.SDL.Uint8;
   begin
      CSS_Color_To_SDL (Style.Color, R, G, B, A);
      return (R => R, G => G, B => B, A => A);
   end Current_Color_Of;

   function Inline_SVG_Key (Digest : String; Color : Color_8) return String is
      Key : Unbounded_String := To_Unbounded_String ("__adi_inline_svg__:");
   begin
      Append (Key, Color.R'Image);
      Append (Key, Color.G'Image);
      Append (Key, Color.B'Image);
      Append (Key, Color.A'Image);
      Append (Key, ':');
      Append (Key, Digest);
      return To_String (Key);
   end Inline_SVG_Key;

end Adi.Widget.Html_View.Images;
