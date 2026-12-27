--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Directories;
with Interfaces.C.Extensions;
with System.Storage_Elements;
with Adi.Image_Decoder;      use Adi.Image_Decoder;
with Adi.PNG_Writer;
with Adi.SDL;                use Adi.SDL;
with Adi.SDL.Pixelformat;
with Adi.SDL.Surface;        use Adi.SDL.Surface;
with Test_Support;           use Test_Support;

--  Pictures decoded in Ada against what tests/assets/images/make.py drew,
--  and a PNG written and read back.
procedure Image_Decoder_Test is

   use System.Storage_Elements;
   use type Ada.Directories.File_Size;
   use type Interfaces.C.int;
   use type Interfaces.C.Extensions.Unsigned_32;

   Dir : constant String := "tests/assets/images/";

   Red   : constant := 16#FFFF_0000#;
   Green : constant := 16#FF00_FF00#;
   Blue  : constant := 16#FF00_00FF#;
   Clear : constant := 0;

   function Pixel (S : Surface_Ptr; X, Y : Natural) return Uint32 is
      Row : array (0 .. Natural (S.w) - 1) of Uint32
        with Import, Address => S.pixels + Storage_Offset (Y * Natural (S.pitch));
   begin
      return Row (X);
   end Pixel;

   --  Each channel within Tolerance; color under no alpha is not looked at.
   function Near (Got, Want : Uint32; Tolerance : Natural := 0) return Boolean is
     ((Got / 2 ** 24 = 0 and then Want / 2 ** 24 = 0)
      or else (for all Shift in 0 .. 3 =>
                 abs (Integer (Got / 2 ** (8 * Shift) mod 256)
                      - Integer (Want / 2 ** (8 * Shift) mod 256)) <= Tolerance));

   --  What make.py's base picture has at X, Y.
   function Drawn (X, Y : Natural; Alpha : Boolean) return Uint32 is
     (Uint32 (if Alpha and then (X + Y) mod 3 = 0 then 96 else 255) * 2 ** 24
      + Uint32 (X * 36) * 2 ** 16 + Uint32 (Y * 60) * 2 ** 8 + Uint32 ((X + Y) * 20));

   procedure Test_Stills is
      procedure Check (Name : String; Alpha : Boolean) is
         S    : constant Surface_Ptr := Decode_File (Dir & Name);
         Same : Boolean := True;
      begin
         Assert (S /= null and then S.w = 7 and then S.h = 5, Name & " decodes, 7 by 5");
         if S /= null then
            for Y in 0 .. 4 loop
               for X in 0 .. 6 loop
                  Same := Same and then Near (Pixel (S, X, Y), Drawn (X, Y, Alpha));
               end loop;
            end loop;
            Assert (Same, Name & ": every pixel");
            SDL_DestroySurface (S);
         end if;
      end Check;

      procedure Check_Blocks (Name : String) is
         S : constant Surface_Ptr := Decode_File (Dir & Name);
      begin
         Assert (S /= null and then S.w = 32 and then S.h = 16, Name & " decodes, 32 by 16");
         if S /= null then
            Assert (Near (Pixel (S, 4, 8), 16#FFC8_1E28#, 6)
                    and then Near (Pixel (S, 27, 8), 16#FF14_3CDC#, 6),
                    Name & ": both halves, nearly");
            SDL_DestroySurface (S);
         end if;
      end Check_Blocks;

      S : Surface_Ptr;
   begin
      Section ("still pictures");
      Check ("rgba.png", Alpha => True);
      Check ("rgba_lossless.webp", Alpha => True);
      Check ("rgb.bmp", Alpha => False);
      Check_Blocks ("blocks.jpg");
      Check_Blocks ("blocks_lossy.webp");
      Check_Blocks ("cut.jpg");
      S := Decode_File (Dir & "palette.gif");
      Assert (S /= null and then S.w = 7 and then Pixel (S, 6, 4) = 16#FFD8_F0C8#,
              "a GIF's palette");
      if S /= null then
         SDL_DestroySurface (S);
      end if;
      S := Decode_File (Dir & "anim_d0.png");
      Assert (S /= null and then Pixel (S, 1, 1) = Red, "an animation's first frame");
      if S /= null then
         SDL_DestroySurface (S);
      end if;
   end Test_Stills;

   procedure Test_Refused is
      Text  : aliased constant String := "<svg xmlns='http://www.w3.org/2000/svg'/>";
      Start : aliased constant String := Character'Val (16#89#) & "PNG" & ASCII.CR & ASCII.LF;
      Full  : constant String := [1 .. 2 => Character'Val (255)];

      --  A GIF 65,535 pixels wide, of its headers alone.
      function Wide (Height : Natural) return String is
        ("GIF89a" & Full & Character'Val (Height mod 256) & Character'Val (Height / 256)
         & [1 .. 3 => ASCII.NUL] & ',' & [1 .. 12 => ASCII.NUL]);
      Most  : aliased constant String := Wide (2_048);
      Past  : aliased constant String := Wide (2_049);
   begin
      Section ("what is no picture");
      Assert (Decode (Text'Address, Text'Length) = null, "another format");
      Assert (Decode (Start'Address, Start'Length) = null, "a PNG's first bytes alone");
      Assert (Decode_File (Dir & "headers.jpg") = null, "a JPEG cut before its pixels");
      Assert (Decode (System.Null_Address, 0) = null, "nothing");
      Assert (Pixel_Count (Most'Address, Most'Length) = 65_535 * 2_048
              and then Pixel_Count (Past'Address, Past'Length) = 0,
              "no more than Max_Pixels");
      Assert (Decode_File (Dir & "none.png") = null, "no such file");
      Assert (Decode_Frames_File (Dir & "none.gif").Is_Empty, "no such animation");
   end Test_Refused;

   procedure Test_Animations is
      type Colors is array (1 .. 3, 1 .. 3) of Uint32;

      --  Frame by frame, the pixels at 0,0, 1,1 and 3,2.
      procedure Check (Name : String; Want : Colors) is
         Frames : Frame_Vectors.Vector := Decode_Frames_File (Dir & Name);
         Same   : Boolean := True;
      begin
         Assert (Natural (Frames.Length) = 3, Name & ": 3 frames");
         if Natural (Frames.Length) = 3 then
            for I in 1 .. 3 loop
               Same := Same
                 and then Near (Pixel (Frames (I).Surface, 0, 0), Want (I, 1))
                 and then Near (Pixel (Frames (I).Surface, 1, 1), Want (I, 2))
                 and then Near (Pixel (Frames (I).Surface, 3, 2), Want (I, 3));
            end loop;
            Assert (Same, Name & ": each frame as it is shown");
            Assert (Frames (1).Delay_Ms = 30 and then Frames (2).Delay_Ms = 40
                    and then Frames (3).Delay_Ms = 50, Name & ": the delays");
         end if;
         for F of Frames loop
            SDL_DestroySurface (F.Surface);
         end loop;
      end Check;

      Black : constant := 16#FF00_0000#;
   begin
      Section ("animations");
      Check ("anim_d0.png", [[Red, Red, Red], [Red, Green, Red], [Red, Green, Blue]]);
      Check ("anim_d1.png", [[Red, Red, Red], [Clear, Green, Clear], [Clear, Clear, Blue]]);
      Check ("anim_d2.png", [[Red, Red, Red], [Clear, Green, Clear], [Clear, Clear, Blue]]);
      Check ("anim.webp", [[Red, Red, Red], [Clear, Green, Clear], [Clear, Clear, Blue]]);
      Check ("anim_d0.gif", [[Red, Red, Red], [Black, Green, Black], [Black, Black, Blue]]);
      Check ("anim_empty.gif", [[Red, Red, Red], [Red, Green, Red], [Red, Clear, Red]]);
   end Test_Animations;

   procedure Test_Written is
      Path : constant String := "tests/obj/image_decoder_test.png";
      W    : constant := 300;
      H    : constant := 40;
      S    : constant Surface_Ptr := Surface_Ptr
        (SDL_CreateSurface (W, H, Adi.SDL.Pixelformat.SDL_PIXELFORMAT_ARGB8888));
      Back : Surface_Ptr;
      Same : Boolean := True;
      Seed : Uint32 := 1;
   begin
      Section ("a PNG written, and read back");
      --  Flat rows, rows that repeat the one above, and noise.
      for Y in 0 .. H - 1 loop
         declare
            Row : array (0 .. W - 1) of Uint32
              with Import, Address => S.pixels + Storage_Offset (Y * Natural (S.pitch));
         begin
            for X in 0 .. W - 1 loop
               Seed := Seed * 1_664_525 + 1_013_904_223;
               Row (X) := (if Y < 10 then 16#FF20_4060#
                           elsif Y < 20 then Uint32 (X) * 16#0001_0203# + 16#8000_0000#
                           else Seed);
            end loop;
         end;
      end loop;
      Assert (Adi.PNG_Writer.Save (S, Path), "written");
      Back := Decode_File (Path);
      Assert (Back /= null and then Back.w = W and then Back.h = H, "read back at its size");
      if Back /= null then
         for Y in 0 .. H - 1 loop
            for X in 0 .. W - 1 loop
               Same := Same and then Pixel (Back, X, Y) = Pixel (S, X, Y);
            end loop;
         end loop;
         Assert (Same, "every pixel as it was");
         SDL_DestroySurface (Back);
      end if;
      Assert (Ada.Directories.Size (Path) < 60_000, "runs are shortened");
      Assert (not Adi.PNG_Writer.Save (S, "tests/obj/no/such/directory.png"),
              "a path that cannot be written");
      SDL_DestroySurface (S);
      Ada.Directories.Delete_File (Path);
   end Test_Written;

begin
   Start_Suite ("Image Decoder Test");
   Test_Stills;
   Test_Refused;
   Test_Animations;
   Test_Written;
   Finish;
end Image_Decoder_Test;
