--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Unchecked_Deallocation;
with Adi.SDL.IO;
with Adi.SDL.Image;
with Adi.SDL.Pixelformat;
with Adi.SDL.Surface;
with Adi.SVG_DOM.Drawing;
with Adi.VG.Canvases;
with Adi.VG.Software;
with System.Storage_Elements;

package body Adi.SVG is

   use type Adi.SVG_DOM.Document_Access;

   package Software renames Adi.VG.Software;
   package Pixels is new Adi.VG.Canvases
     (Software.Software_Canvas, Software.Fill, Software.Stroke, Software.Fill_Picture,
      Software.Begin_Clip, Software.Add_Clip, Software.End_Clip, Software.Pop_Clip,
      Software.Push_Layer, Software.Pop_Layer);
   package Drawing is new Adi.SVG_DOM.Drawing (Pixels, Decode);

   procedure Free is
     new Ada.Unchecked_Deallocation (Adi.SVG_DOM.Document, Adi.SVG_DOM.Document_Access);

   procedure Drop (Tree : in out Adi.SVG_DOM.Document_Access) is
   begin
      if Tree /= null then
         Adi.SVG_DOM.Free (Tree.all);
         Free (Tree);
      end if;
   end Drop;

   function Is_Valid (Doc : Document) return Boolean is (Doc.Tree /= null);

   function Tree (Doc : Document) return not null Adi.SVG_DOM.Document_Access is
     (Doc.Tree);

   procedure Get_Size
     (Doc    : Document;
      Width  : out Pixel_Type;
      Height : out Pixel_Type) is
   begin
      Width := Doc.Width;
      Height := Doc.Height;
   end Get_Size;

   function Load_From_String (Source : String) return Document_Access is
      procedure Free is new Ada.Unchecked_Deallocation (Document'Class, Document_Access);
      Doc           : constant Document_Access := new Document;
      Held          : Document_Access := Doc;
      Width, Height : Adi.VG.Length;
      Loaded        : Boolean;
   begin
      Doc.Tree := new Adi.SVG_DOM.Document;
      Adi.SVG_DOM.Load (Doc.Tree.all, Source, Loaded);
      if Loaded then
         Drawing.Get_Size (Doc.Tree.all, Width, Height);
         if Width > 0.0 and then Height > 0.0 then
            Doc.Width := Pixel_Type (Width);
            Doc.Height := Pixel_Type (Height);
            return Doc;
         end if;
      end if;
      Drop (Doc.Tree);
      return Doc;
   exception
      when others =>
         Drop (Doc.Tree);
         Free (Held);
         raise;
   end Load_From_String;

   function Load_From_File (Path : String) return Document_Access is
      use Ada.Streams.Stream_IO;
      type String_Access is access String;
      procedure Free is new Ada.Unchecked_Deallocation (String, String_Access);

      File   : File_Type;
      Source : String_Access;
   begin
      Open (File, In_File, Path);
      Source := new String (1 .. Natural (Ada.Directories.Size (Path)));
      String'Read (Stream (File), Source.all);
      Close (File);
      return Doc : constant Document_Access := Load_From_String (Source.all) do
         Free (Source);
      end return;
   exception
      when Name_Error | Use_Error | Device_Error | End_Error | Constraint_Error =>
         if Is_Open (File) then
            Close (File);
         end if;
         Free (Source);
         return new Document;
   end Load_From_File;

   --  SDL_image takes any format it knows by its first bytes.
   function Is_PNG_Or_JPEG (Data : String) return Boolean is
      PNG  : constant String := Character'Val (16#89#) & "PNG";
      JPEG : constant String :=
        Character'Val (16#FF#) & Character'Val (16#D8#) & Character'Val (16#FF#);
   begin
      return Data'Length > PNG'Length
        and then (Data (Data'First .. Data'First + 3) = PNG
                  or else Data (Data'First .. Data'First + 2) = JPEG);
   end Is_PNG_Or_JPEG;

   procedure Decode (Data : String; Image : out Adi.VG.Picture_Access) is
      use Adi.SDL.Surface;
      use System.Storage_Elements;
      Loaded, Straight : SDL_Surface_Ptr := null;
   begin
      Image := null;
      if not Is_PNG_Or_JPEG (Data) then
         return;
      end if;
      Loaded := Adi.SDL.Image.IMG_Load_IO
        (Adi.SDL.IO.SDL_IOFromConstMem (Data'Address, Data'Length),
         Adi.SDL.C_bool (True));
      if Loaded = null then
         return;
      end if;
      if Natural (Loaded.w) in 1 .. Adi.VG.Side'Last
        and then Natural (Loaded.h) in 1 .. Adi.VG.Side'Last
      then
         Straight := SDL_ConvertSurface
           (Loaded, Adi.SDL.Pixelformat.SDL_PIXELFORMAT_ARGB8888);
      end if;
      SDL_DestroySurface (Loaded);
      if Straight = null then
         return;
      end if;

      declare
         W : constant Positive := Natural (Straight.w);
         H : constant Positive := Natural (Straight.h);
      begin
         Image := new Adi.VG.Picture (W, H, W * H - 1);
         for Y in 0 .. H - 1 loop
            declare
               Row : Adi.VG.Pixel_Array (0 .. W - 1)
                 with Import, Address =>
                   Straight.pixels + Storage_Offset (Y * Natural (Straight.pitch));
            begin
               for X in Row'Range loop
                  Image.Pixels (Y * W + X) := Adi.VG.Premultiplied (Row (X));
               end loop;
            end;
         end loop;
      end;
      SDL_DestroySurface (Straight);
   exception
      when others =>
         SDL_DestroySurface (Straight);
         raise;
   end Decode;

   function Render_ARGB32
     (Doc     : Document;
      Width   : Positive;
      Height  : Positive;
      Current : Color_8 := (R => 0, G => 0, B => 0, A => 255)) return Pixel_Buffer_Access
   is
      use Adi.VG;
      type Canvas_Access is access Software.Software_Canvas;
      procedure Free is
        new Ada.Unchecked_Deallocation (Software.Software_Canvas, Canvas_Access);
      procedure Free is
        new Ada.Unchecked_Deallocation (Pixel_Buffer, Pixel_Buffer_Access);
      Canvas : Canvas_Access;
      Result : Pixel_Buffer_Access;

      --  Width and Height are Doc's own, scaled and brought to whole pixels:
      --  it fills them.
      Is_Own_Shape : constant Boolean :=
        abs (Float (Width) * Float (Doc.Height) - Float (Height) * Float (Doc.Width))
        <= Float'Max (Float (Doc.Width), Float (Doc.Height));
   begin
      if not Is_Valid (Doc) or else Width > Side'Last or else Height > Side'Last then
         return null;
      end if;
      Canvas := new Software.Software_Canvas (Width, Height);
      Drawing.Draw
        (Doc.Tree.all, Canvas.all,
         (if Is_Own_Shape
          then Scaling (Bounded (Float (Width) / Float (Doc.Width)),
                        Bounded (Float (Height) / Float (Doc.Height)))
          else Identity),
         (Float (Current.R) / 255.0, Float (Current.G) / 255.0,
          Float (Current.B) / 255.0, Float (Current.A) / 255.0),
         Width  => (if Is_Own_Shape then 0.0 else Float (Width)),
         Height => (if Is_Own_Shape then 0.0 else Float (Height)));
      Result := new Pixel_Buffer'(0 .. Width * Height - 1 => 0);
      declare
         Drawn : constant access constant Software.Canvas_Pixels :=
           Software.Pixels (Canvas.all);
      begin
         if Drawn /= null then
            for I in Result'Range loop
               Result (I) := Uint32 (Straight (Drawn (I)));
            end loop;
         end if;
      end;
      Software.Free (Canvas.all);
      Free (Canvas);
      return Result;
   exception
      when others =>
         if Canvas /= null then
            Software.Free (Canvas.all);
            Free (Canvas);
         end if;
         Free (Result);
         raise;
   end Render_ARGB32;

   procedure Destroy (Doc : in out Document) is
   begin
      Drop (Doc.Tree);
      Doc.Width := 0.0;
      Doc.Height := 0.0;
   end Destroy;

   function Backend_Name return String is ("ada");

end Adi.SVG;
