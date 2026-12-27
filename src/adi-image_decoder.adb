--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Deallocation;
with Interfaces.C.Strings;
with Adi.SDL;
with Adi.SDL.IO;
with Adi.SDL.Pixelformat;
with Wuffs.Base.IO;
with Wuffs.Base.Pixel_Buffers;
with Wuffs.Base.Pixel_Formats;
with Wuffs.Base.Ranges;
with Wuffs.Runtime;
with Wuffs.Std.Bmp;
with Wuffs.Std.Gif;
with Wuffs.Std.Jpeg;
with Wuffs.Std.Png;
with Wuffs.Std.Webp;

package body Adi.Image_Decoder is

   use Adi.SDL.Surface;
   use System.Storage_Elements;
   use type Interfaces.C.int;
   use type System.Address;
   use type Wuffs.Index;
   use type Wuffs.U32;
   use type Wuffs.U64;
   use type Wuffs.U8;

   package PB renames Wuffs.Base.Pixel_Buffers;
   package PF renames Wuffs.Base.Pixel_Formats;
   use type PF.Animation_Disposal;

   --  The decoders hold their own state, megabytes of it for WebP.
   type Decoder_Access is access Wuffs.Runtime.Image_Decoder'Class;
   procedure Free is new Ada.Unchecked_Deallocation
     (Wuffs.Runtime.Image_Decoder'Class, Decoder_Access);

   type Bytes_Access is access Wuffs.Bytes;
   procedure Free is new Ada.Unchecked_Deallocation (Wuffs.Bytes, Bytes_Access);

   --  The decoder of the format Source starts as, ready; null for none.
   function Decoder_Of (Source : Wuffs.Bytes) return Decoder_Access is
      function Starts (Text : String; At_Byte : Wuffs.Index := 0) return Boolean is
        (Source'Length >= At_Byte + Text'Length
         and then (for all I in Text'Range =>
                     Source (Source'First + At_Byte + Wuffs.Index (I - Text'First))
                     = Character'Pos (Text (I))));
      Result : Decoder_Access;
   begin
      if Starts (Character'Val (16#89#) & "PNG") then
         Result := new Wuffs.Std.Png.Decoder;
         Wuffs.Std.Png.Initialize (Wuffs.Std.Png.Decoder (Result.all));
      elsif Starts (Character'Val (16#FF#) & Character'Val (16#D8#) & Character'Val (16#FF#)) then
         Result := new Wuffs.Std.Jpeg.Decoder;
         Wuffs.Std.Jpeg.Initialize (Wuffs.Std.Jpeg.Decoder (Result.all));
      elsif Starts ("GIF8") then
         Result := new Wuffs.Std.Gif.Decoder;
         Wuffs.Std.Gif.Initialize (Wuffs.Std.Gif.Decoder (Result.all));
      elsif Starts ("RIFF") and then Starts ("WEBP", At_Byte => 8) then
         Result := new Wuffs.Std.Webp.Decoder;
         Wuffs.Std.Webp.Initialize (Wuffs.Std.Webp.Decoder (Result.all));
      elsif Starts ("BM") then
         Result := new Wuffs.Std.Bmp.Decoder;
         Wuffs.Std.Bmp.Initialize (Wuffs.Std.Bmp.Decoder (Result.all));
      end if;
      return Result;
   end Decoder_Of;

   procedure Destroy (Surface : in out Surface_Ptr) is
   begin
      if Surface /= null then
         SDL_DestroySurface (Surface);
         Surface := null;
      end if;
   end Destroy;

   procedure Destroy (Frames : in out Frame_Vectors.Vector) is
   begin
      for F of Frames loop
         SDL_DestroySurface (F.Surface);
      end loop;
      Frames.Clear;
   end Destroy;

   --  Source's header read by Decoder; Pixels is 0 when it is refused.
   procedure Read_Header
     (Decoder : in out Wuffs.Runtime.Image_Decoder'Class;
      Source  : Wuffs.Bytes;
      Meta    : in out Wuffs.Base.IO.Buffer_Meta;
      Width, Height : out Wuffs.U32;
      Pixels  : out Natural)
   is
      Image  : PF.Image_Config;
      Status : constant Wuffs.Status :=
        Decoder.Decode_Image_Config (Image, False, Source, Meta);
      Size   : Wuffs.U64;
   begin
      Width := PF.Width (Image.Pixcfg);
      Height := PF.Height (Image.Pixcfg);
      Size := Wuffs.U64 (Width) * Wuffs.U64 (Height);
      Pixels := (if Wuffs.Is_Ok (Status) and then Size <= Max_Pixels
                 then Natural (Size) else 0);
   end Read_Header;

   --  Source's frames, the first alone when First_Only.
   function Frames_Of
     (Source : Wuffs.Bytes; First_Only : Boolean) return Frame_Vectors.Vector
   is
      Result  : Frame_Vectors.Vector;
      Decoder : Decoder_Access;
      Work    : Bytes_Access;
      Tail    : Bytes_Access;
      Canvas  : Surface_Ptr;
      --  A copy for the frame being shown, and one of what was under it.
      Shown   : Surface_Ptr;
      Kept    : Surface_Ptr;
      Meta    : Wuffs.Base.IO.Buffer_Meta :=
        (Wi => Source'Length, Ri => 0, Pos => 0, Closed => True);
      Config  : PF.Pixel_Config;
      Buffer  : PB.Pixel_Buffer;
      Options : Wuffs.Runtime.Decode_Frame_Options;
      Status  : Wuffs.Status;
      Width, Height : Wuffs.U32;
      Count         : Natural;
      No_Palette    : Wuffs.Bytes (1 .. 0);
      End_Marker    : constant Wuffs.Bytes (1 .. 2) := [16#FF#, 16#D9#];

      procedure Release is
      begin
         Free (Decoder);
         Free (Work);
         Free (Tail);
         Destroy (Canvas);
         Destroy (Shown);
         Destroy (Kept);
      end Release;
   begin
      Decoder := Decoder_Of (Source);
      Meta.Closed := Decoder = null or else Decoder.all not in Wuffs.Std.Jpeg.Decoder;
      if Decoder = null then
         return Result;
      end if;
      Read_Header (Decoder.all, Source, Meta, Width, Height, Count);
      if Count = 0
        or else Decoder.Workbuf_Len.Max_Incl > Wuffs.U64 (Interfaces.C.int'Last)
      then
         Release;
         return Result;
      end if;
      Canvas := Surface_Ptr
        (SDL_CreateSurface
           (Interfaces.C.int (Width), Interfaces.C.int (Height),
            Adi.SDL.Pixelformat.SDL_PIXELFORMAT_ARGB8888));
      if Canvas = null or else Canvas.pixels = System.Null_Address
        or else Wuffs.U64 (Canvas.pitch) < 4 * Wuffs.U64 (Width)
      then
         Release;
         return Result;
      end if;
      Work := new Wuffs.Bytes (1 .. Wuffs.Index (Decoder.Workbuf_Len.Max_Incl));

      declare
         Stride : constant Wuffs.Index := Wuffs.Index (Canvas.pitch);
         Size   : constant Wuffs.Index := Stride * Wuffs.Index (Height);
         Pixels : Wuffs.Bytes (1 .. Size) with Import, Address => Canvas.pixels;
         Frame  : PF.Frame_Config;

         --  The frame Frame is of, drawn from From.
         function Draw
           (From : Wuffs.Bytes; Read : in out Wuffs.Base.IO.Buffer_Meta) return Wuffs.Status is
           (Decoder.Decode_Frame
              (A_Dst         => Buffer,
               A_Dst_Pixels  => Pixels,
               A_Dst_Palette => No_Palette,
               A_Src         => From,
               A_Src_Meta    => Read,
               A_Blend       => (if PF.Overwrite_Instead_Of_Blend (Frame)
                                 then PF.Blend_Src else PF.Blend_Src_Over),
               A_Workbuf     => Work.all,
               A_Opts        => Options,
               A_Opts_Null   => True));
      begin
         Pixels := [others => 0];
         PF.Set (Config, PF.Repr_BGRA_Nonpremul, 0, Width, Height);
         PB.Set_Interleaved
           (PB             => Buffer,
            Pixcfg         => Config,
            Primary        => (Offset => 0, Width => 4 * Wuffs.Index (Width),
                               Height => Wuffs.Index (Height), Stride => Stride),
            Pixels_Length  => Size,
            Palette_Length => 0,
            Result         => Status);
         while Wuffs.Is_Ok (Status) loop
            Status := Decoder.Decode_Frame_Config (Frame, False, Source, Meta);
            exit when not Wuffs.Is_Ok (Status);
            if not First_Only
              and then PF.Disposal (Frame) = PF.Disposal_Restore_Previous
            then
               Kept := Surface_Ptr (SDL_DuplicateSurface (Canvas));
               exit when Kept = null;
            end if;
            Status := Draw (Source, Meta);
            --  A JPEG cut short goes on with the end marker it lacks, or
            --  its last pixels would wait for more.
            if Wuffs."=" (Status, Wuffs.Base.Suspension_Short_Read) then
               Tail := new Wuffs.Bytes'
                 (Wuffs."&" (Source (Source'First + Meta.Ri .. Source'Last), End_Marker));
               Meta := (Wi => Tail'Length, Ri => 0, Pos => Meta.Pos + Wuffs.U64 (Meta.Ri), Closed => True);
               Status := Draw (Tail.all, Meta);
            end if;
            --  Of a file cut short, what the first frame shows so far.
            exit when (Tail /= null or else not Wuffs.Is_Ok (Status))
              and then (not Result.Is_Empty or else (for all P of Pixels => P = 0));
            if First_Only then
               Result.Append (Image_Decoder.Frame'(Canvas, 0));
               Canvas := null;
               exit;
            end if;
            if Natural (Result.Length) >= Max_Pixels / Count then
               Destroy (Result);
               exit;
            end if;
            Shown := Surface_Ptr (SDL_DuplicateSurface (Canvas));
            exit when Shown = null;
            Result.Append
              (Image_Decoder.Frame'(Shown,
                Natural (Wuffs.U64'Min
                           (PF.Get_Duration (Frame) / PF.Flicks_Per_Millisecond,
                            Wuffs.U64 (Natural'Last)))));
            Shown := null;
            exit when Tail /= null;
            --  What the next frame is drawn over.
            if Kept /= null then
               declare
                  Before : Wuffs.Bytes (1 .. Size) with Import, Address => Kept.pixels;
               begin
                  Pixels := Before;
               end;
               Destroy (Kept);
            elsif PF.Disposal (Frame) = PF.Disposal_Restore_Background
              and then not Wuffs.Base.Ranges.Is_Empty (PF.Bounds (Frame))
            then
               declare
                  B : constant Wuffs.Base.Ranges.Rect_IE_U32 := PF.Bounds (Frame);
               begin
                  for Y in B.Min_Incl_Y .. Wuffs.U32'Min (B.Max_Excl_Y, Height) - 1 loop
                     for X in 4 * Wuffs.Index (B.Min_Incl_X) + 1
                       .. 4 * Wuffs.Index (Wuffs.U32'Min (B.Max_Excl_X, Width))
                     loop
                        Pixels (Wuffs.Index (Y) * Stride + X) := 0;
                     end loop;
                  end loop;
               end;
            end if;
         end loop;
      end;
      Release;
      return Result;
   exception
      when others =>
         Release;
         Destroy (Result);
         return Result;
   end Frames_Of;

   function Pixel_Count
     (Data   : System.Address;
      Length : Storage_Count) return Natural is
   begin
      if Data = System.Null_Address or else Length = 0 then
         return 0;
      end if;
      declare
         Source  : Wuffs.Bytes (1 .. Wuffs.Index (Length)) with Import, Address => Data;
         Decoder : Decoder_Access;
         Meta    : Wuffs.Base.IO.Buffer_Meta :=
           (Wi => Source'Length, Ri => 0, Pos => 0, Closed => True);
         Width, Height : Wuffs.U32;
         Result  : Natural := 0;
      begin
         Decoder := Decoder_Of (Source);
         if Decoder /= null then
            Read_Header (Decoder.all, Source, Meta, Width, Height, Result);
         end if;
         Free (Decoder);
         return Result;
      exception
         when others =>
            Free (Decoder);
            return 0;
      end;
   end Pixel_Count;

   function Decode_Frames
     (Data   : System.Address;
      Length : Storage_Count) return Frame_Vectors.Vector is
   begin
      if Data = System.Null_Address or else Length = 0 then
         return Frame_Vectors.Empty_Vector;
      end if;
      declare
         Source : Wuffs.Bytes (1 .. Wuffs.Index (Length)) with Import, Address => Data;
      begin
         return Frames_Of (Source, First_Only => False);
      end;
   end Decode_Frames;

   function Decode
     (Data   : System.Address;
      Length : Storage_Count) return Surface_Ptr is
   begin
      if Data = System.Null_Address or else Length = 0 then
         return null;
      end if;
      declare
         Source : Wuffs.Bytes (1 .. Wuffs.Index (Length)) with Import, Address => Data;
         Frames : constant Frame_Vectors.Vector := Frames_Of (Source, First_Only => True);
      begin
         return (if Frames.Is_Empty then null else Frames.First_Element.Surface);
      end;
   end Decode;

   --  Do with a file's bytes; False when it cannot be read.
   generic
      with procedure Process
        (Data : System.Address; Length : Storage_Count);
   procedure With_File (Path : String);

   procedure With_File (Path : String) is
      use Interfaces.C.Strings;
      Name : chars_ptr := New_String (Path);
      Size : aliased Interfaces.C.size_t := 0;
      Data : constant System.Address :=
        Adi.SDL.IO.SDL_LoadFile (Name, Size'Access);
   begin
      Free (Name);
      if Data /= System.Null_Address then
         begin
            Process (Data, Storage_Count (Size));
         exception
            when others =>
               Adi.SDL.SDL_free (Data);
               raise;
         end;
         Adi.SDL.SDL_free (Data);
      end if;
   end With_File;

   function Decode_File (Path : String) return Surface_Ptr is
      Result : Surface_Ptr;
      procedure Process (Data : System.Address; Length : Storage_Count) is
      begin
         Result := Decode (Data, Length);
      end Process;
      procedure Read is new With_File (Process);
   begin
      Read (Path);
      return Result;
   end Decode_File;

   function Decode_Frames_File (Path : String) return Frame_Vectors.Vector is
      Result : Frame_Vectors.Vector;
      procedure Process (Data : System.Address; Length : Storage_Count) is
      begin
         Result := Decode_Frames (Data, Length);
      end Process;
      procedure Read is new With_File (Process);
   begin
      Read (Path);
      return Result;
   end Decode_Frames_File;

end Adi.Image_Decoder;
