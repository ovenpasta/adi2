--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Strings;
with Ada.Strings.Fixed;
with Adi.Layout_Util;                   use Adi.Layout_Util;
with Adi.SDL.Surface;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;

with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Documents;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;
with Adi.Widget.Html_View.Work;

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

      if Has_Asset_Callback (Self) then
         declare
            Self_H : constant Html_View_Handle :=
              Try_As_Html_View (Get_Handle (Widget'Class (Self)));
            Lent   : constant Document_Generation := Documents.Generation (Self.Doc_Owner);
         begin
            Answer := Ask_Asset_Callback (Self, Self_H, Src);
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

   function Placed_Image
     (Box                  : Rectangle;
      Size                 : Mask_Size_Value;
      Position             : Object_Position_Value;
      Natural_W, Natural_H : Pixel_Type;
      Px                   : not null access function
        (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type) return Rectangle
   is
      Sized : constant Boolean := Natural_W > 0.0 and then Natural_H > 0.0;
      Nat_W : constant Pixel_Type := (if Sized then Natural_W else Box.Width);
      Nat_H : constant Pixel_Type := (if Sized then Natural_H else Box.Height);
      W, H  : Pixel_Type := 0.0;
   begin
      case Size.Kind is
         when Mask_Auto =>
            W := Nat_W;
            H := Nat_H;
         when Mask_Contain | Mask_Cover =>
            declare
               R : constant Pixel_Type :=
                 (if Size.Kind = Mask_Contain
                  then Pixel_Type'Min (Box.Width / Nat_W, Box.Height / Nat_H)
                  else Pixel_Type'Max (Box.Width / Nat_W, Box.Height / Nat_H));
            begin
               W := Nat_W * R;
               H := Nat_H * R;
            end;
         when Mask_Lengths =>
            if not Size.Auto_Width then
               W := Px (Size.Width, Box.Width);
            end if;
            if not Size.Auto_Height then
               H := Px (Size.Height, Box.Height);
            end if;
            if Size.Auto_Width then
               W := (if Size.Auto_Height or else not Sized then Nat_W else H * Nat_W / Nat_H);
            end if;
            if Size.Auto_Height then
               H := (if Size.Auto_Width or else not Sized then Nat_H else W * Nat_H / Nat_W);
            end if;
      end case;
      --  NaN too.
      if not (W > 0.0 and then H > 0.0) then
         return (0.0, 0.0, 0.0, 0.0);
      end if;
      W := Pixel_Type'Min (W, Max_Mask_Extent);
      H := Pixel_Type'Min (H, Max_Mask_Extent);
      return
        (X      => Box.X + Px (Position.X_Offset, Box.Width - W),
         Y      => Box.Y + Px (Position.Y_Offset, Box.Height - H),
         Width  => W,
         Height => H);
   end Placed_Image;

   --  A style's images as a list, one of its own for a single image.
   function Image_List (Style : Resolved_Style) return Background_Layer is
     (case Style.Background_Image.Kind is
         when No_Image       => (others => <>),
         when Layered_Images =>
           (if Style.Background_Image.Layers = No_Background_Layers then (others => <>)
            else Layer_Of (Style.Background_Image.Layers)),
         when others         => (Image => Style.Background_Image, others => <>));

   procedure Load_Backgrounds
     (Self   : in out Html_View;
      L      : Document_Layout;
      Absent : in out Absent_Maps.Map)
   is
      procedure Ask (URI : String) is
         Key : constant Unbounded_String := To_Unbounded_String (URI);
      begin
         if not Absent.Contains (Key) then
            declare
               Answer : constant Asset_Result := Load_Asset (Self, URI);
            begin
               if Answer.State /= Available then
                  Absent.Include (Key, Answer.State = Failed);
               end if;
            end;
         end if;
      end Ask;

      Last : Resolved_Handle := Default_Handle;
   begin
      for It of L.Items loop
         if It.Has_Style_Override and then It.Kind = Panel_Item
           and then It.Style_Override /= Last and then Has_Visible_Area (It.Geometry)
         then
            Last := It.Style_Override;
            declare
               Style : Resolved_Style renames Ref (It.Style_Override).all;
               Layer : Background_Layer;
            begin
               if Style.Background_Image.Kind in Url_Image | Layered_Images
                 and then not Is_Unseen (Style)
               then
                  Layer := Image_List (Style);
                  loop
                     Work.Charge (Self.Doc, Layout_Phase, 1);
                     if Layer.Image.Kind = Url_Image then
                        Ask (Text_Of (Layer.Image.URI));
                     end if;
                     exit when Layer.Next = No_Background_Layers;
                     Layer := Layer_Of (Layer.Next);
                  end loop;
               end if;
            end;
         end if;
      end loop;
   end Load_Backgrounds;

   function Painted_Layers
     (Self : in out Html_View; Index : Positive; Shape : Rectangle; Radii : Corner_Pixels)
      return Painted_Layer_Vectors.Vector
   is
      It      : Item renames Self.Items.Reference (Index).Element.all;
      Style   : Resolved_Style renames Ref (It.Computed_Style).all;
      Border  : constant Edge_Pixels := Get_Border_Width_Px (Style);
      Laid    : Document_Layout renames Self.Doc.Layout_Cache;
      View    : constant Rectangle :=
        Content_Box (Self.Geometry, Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all);
      Font    : constant Pixel_Type :=
        Html_Font_Size_Px
          (Style.Font_Size, Self.Content_Scale, Laid.Root_Font_Px, View.Width, View.Height);
      --  The padding box. Text_Offset_Y tells a panel that is not its own:
      --  the canvas's (negative) is the root element's; a piece of an inline
      --  box (its index in Strips) starts Text_Offset_X into the whole box's.
      Box     : constant Rectangle :=
        (if It.Text_Offset_Y < 0.0 then Laid.Canvas_Area
         else (X      => Border.Left - It.Text_Offset_X,
               Y      => Border.Top,
               Width  =>
                 (if It.Text_Offset_Y > 0.0 then Laid.Strips (Positive (It.Text_Offset_Y))
                  else Pixel_Type'Max (0.0, It.Geometry.Width - Border.Left - Border.Right)),
               Height =>
                 Pixel_Type'Max (0.0, It.Geometry.Height - Border.Top - Border.Bottom)));

      function Px (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type is
        (Html_Length_To_Px
           (L, Self.Content_Scale, Of_Size, Font, Laid.Root_Font_Px, View.Width, View.Height));

      --  Each list goes round again where the images outnumber it.
      Geometry : constant Background_Geometry := Geometry_Of (Style.Background_Geometry);
      At_Id    : Background_Geometry := Geometry;

      function Next_Of (K : Background_Longhand) return Background_Layer is
         V : constant Background_Layer :=
           (if At_Id (K) = No_Background_Layers then (others => <>) else Layer_Of (At_Id (K)));
      begin
         At_Id (K) := (if V.Next = No_Background_Layers then Geometry (K) else V.Next);
         return V;
      end Next_Of;

      Layer  : Background_Layer := Image_List (Style);
      Result : Painted_Layer_Vectors.Vector;

      --  P over Width by Height, which its tile is relative to, drawn
      --  once; none past the budget.
      function As_Image
        (P : Painted_Layer; Width, Height : Pixel_Type; Radii : Corner_Pixels)
         return Image_Handle
      is
         Side : constant Pixel_Type := Pixel_Type (Adi.Image.Max_SVG_Side);
         W    : constant Positive := Positive (Pixel_Type'Max (1.0, Pixel_Type'Min (Side, Width)));
         H    : constant Positive := Positive (Pixel_Type'Max (1.0, Pixel_Type'Min (Side, Height)));
         Ink  : constant Color_8 := Current_Color_Of (Style);
         --  Field by field: 'Image of a record needs a unit the
         --  WebAssembly runtime leaves out.
         Key  : constant String :=
           "__adi_layer__:" & Self.Doc_Generation'Image & Layer.Image.Kind'Image
           & (case Layer.Image.Kind is
                 when Url_Image             => Layer.Image.URI'Image,
                 when Linear_Gradient_Image => Layer.Image.Gradient'Image,
                 when others                => "")
           & Ink.R'Image & Ink.G'Image & Ink.B'Image & Ink.A'Image
           & P.Tile.X'Image & P.Tile.Y'Image & P.Tile.Width'Image & P.Tile.Height'Image
           & P.Repeat_X'Image & P.Repeat_Y'Image & W'Image & H'Image
           & Radii.Top_Left'Image & Radii.Top_Right'Image
           & Radii.Bottom_Right'Image & Radii.Bottom_Left'Image;
         Held : constant Image_Handle := Lookup_Image (Self, Key);
         Own  : Image_Owner;
      begin
         if Held /= Null_Image_Handle then
            return Held;
         elsif Width > Side or else Height > Side or else not May_Derive (Self, W * H) then
            return Null_Image_Handle;
         end if;
         Own := Drawn_Layer (P, W, H, Radii);
         if Is_Owned (Own) then
            Add_Image (Self, Key, To_Handle (Own), Own, W * H);
         end if;
         return To_Handle (Own);
      end As_Image;

      --  How many times a tile Size wide goes into a pattern: as many as
      --  come nearest to whole pixels.
      function Times (Size : Pixel_Type; Repeat : Boolean) return Pixel_Type is
         function Off (N : Integer) return Pixel_Type is
           (abs (Pixel_Type (N) * Size - Pixel_Type'Rounding (Pixel_Type (N) * Size)));
         Best : Positive := 1;
      begin
         if Repeat then
            for N in 2 .. Integer (Pixel_Type'Floor (Pattern_Side / Size)) loop
               if Off (N) <= Off (Best) + 0.01 then
                  Best := N;
               end if;
            end loop;
         end if;
         return Pixel_Type (Best);
      end Times;

      --  What P shows of Shape is at one of its rounded corners.
      function Is_Cut (P : Painted_Layer) return Boolean is
         function Left (R : Float) return Boolean is
           (R >= 1.0 and then (P.Repeat_X or else P.Tile.X < Shape.X + Pixel_Type (R)));
         function Top (R : Float) return Boolean is
           (R >= 1.0 and then (P.Repeat_Y or else P.Tile.Y < Shape.Y + Pixel_Type (R)));
         function Right (R : Float) return Boolean is
           (R >= 1.0
            and then (P.Repeat_X
                      or else P.Tile.X + P.Tile.Width > Shape.X + Shape.Width - Pixel_Type (R)));
         function Bottom (R : Float) return Boolean is
           (R >= 1.0
            and then (P.Repeat_Y
                      or else P.Tile.Y + P.Tile.Height > Shape.Y + Shape.Height - Pixel_Type (R)));
      begin
         return (Left (Radii.Top_Left) and then Top (Radii.Top_Left))
           or else (Right (Radii.Top_Right) and then Top (Radii.Top_Right))
           or else (Right (Radii.Bottom_Right) and then Bottom (Radii.Bottom_Right))
           or else (Left (Radii.Bottom_Left) and then Bottom (Radii.Bottom_Left));
      end Is_Cut;

      procedure Take (P : in out Painted_Layer) is
         W : Pixel_Type renames P.Tile.Width;
         H : Pixel_Type renames P.Tile.Height;
      begin
         if not (W > 0.0 and then H > 0.0) then
            return;
         end if;
         if Pixel_Type'Max (W, H) <= Pattern_Side
           and then (if P.Repeat_X then Shape.Width / Pixel_Type'Max (1.0, W) else 1.0)
                      * (if P.Repeat_Y then Shape.Height / Pixel_Type'Max (1.0, H) else 1.0)
                    > Few_Tiles
         then
            W := Pixel_Type'Max (1.0, W);
            H := Pixel_Type'Max (1.0, H);
            declare
               Wide : constant Pixel_Type := Times (W, P.Repeat_X) * W;
               High : constant Pixel_Type := Times (H, P.Repeat_Y) * H;
               Tile : constant Rectangle := (0.0, 0.0, W, H);
            begin
               P.Image := As_Image ((P with delta Tile => Tile), Wide, High, (others => 0.0));
               P.Gradient.Stop_Count := 0;
               W := Wide;
               H := High;
               if not Is_Valid (P.Image) then
                  return;
               end if;
            end;
         end if;
         if Is_Cut (P) then
            declare
               Tile : constant Rectangle :=
                 (P.Tile.X - Shape.X, P.Tile.Y - Shape.Y, P.Tile.Width, P.Tile.Height);
               Whole : constant Image_Handle :=
                 As_Image ((P with delta Tile => Tile), Shape.Width, Shape.Height, Radii);
            begin
               if Is_Valid (Whole) then
                  P := (Image => Whole, Tile => Shape, others => <>);
               end if;
            end;
         end if;
         Result.Append (P);
      end Take;
   begin
      loop
         declare
            Position : constant Object_Position_Value := Next_Of (Layer_Position).Position;
            Size     : constant Mask_Size_Value := Next_Of (Layer_Size).Size;
            Repeat   : constant Background_Layer := Next_Of (Layer_Repeat);
            P        : Painted_Layer :=
              (Repeat_X => Repeat.Repeat_X, Repeat_Y => Repeat.Repeat_Y, others => <>);
            W, H     : Pixel_Type := 0.0;
         begin
            case Layer.Image.Kind is
               when Url_Image | Picture_Image =>
                  P.Image :=
                    (if Layer.Image.Kind = Picture_Image then Layer.Image.Image
                     else Peek_Image (Self, Text_Of (Layer.Image.URI)));
                  if Is_Valid (P.Image) then
                     Get_Size (P.Image, W, H);
                  end if;
               when Linear_Gradient_Image =>
                  declare
                     G : constant access constant Linear_Gradient_Value :=
                       Gradient_Of (Layer.Image.Gradient);
                  begin
                     if G /= null then
                        P.Gradient := G.all;
                        for I in 1 .. G.Stop_Count loop
                           P.Gradient.Stops (I).Color :=
                             Used_Color (G.Stops (I).Color, Used_Current_Color (Style));
                        end loop;
                     end if;
                  end;
               when No_Image | Layered_Images =>
                  null;
            end case;
            if P.Gradient.Stop_Count > 0 or else (W > 0.0 and then H > 0.0) then
               P.Tile :=
                 Placed_Image (Box, Size, Position, W * Self.Content_Scale,
                               H * Self.Content_Scale, Px'Access);
               Take (P);
            end if;
         end;
         exit when Layer.Next = No_Background_Layers;
         Layer := Layer_Of (Layer.Next);
      end loop;
      return Result;
   end Painted_Layers;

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
