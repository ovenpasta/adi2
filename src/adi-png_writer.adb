--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Deallocation;
with Interfaces.C.Strings;
with System;
with Adi.SDL;
with Adi.SDL.IO;
with Adi.SDL.Pixelformat;
with Wuffs.Std.Adler32;
with Wuffs.Std.Crc32;

package body Adi.PNG_Writer is

   use Adi.SDL.Surface;
   use type Interfaces.C.int;
   use type System.Address;
   use type Wuffs.Index;
   use type Wuffs.U32;
   use type Wuffs.U8;

   subtype Index is Wuffs.Index;

   type Bytes_Access is access Wuffs.Bytes;
   procedure Free is new Ada.Unchecked_Deallocation (Wuffs.Bytes, Bytes_Access);

   --  A file being built: Data (1 .. Last), and bits not yet a byte.
   type Output is record
      Data  : Bytes_Access;
      Last  : Index := 0;
      Bits  : Wuffs.U32 := 0;
      Count : Natural := 0;
   end record;

   procedure Put (O : in out Output; B : Wuffs.U8) is
   begin
      O.Last := O.Last + 1;
      O.Data (O.Last) := B;
   end Put;

   procedure Put_32 (O : in out Output; V : Wuffs.U32) is
   begin
      for Shift in reverse 0 .. 3 loop
         Put (O, Wuffs.U8 (V / 2 ** (8 * Shift) mod 256));
      end loop;
   end Put_32;

   procedure Put_Text (O : in out Output; Text : String) is
   begin
      for C of Text loop
         Put (O, Character'Pos (C));
      end loop;
   end Put_Text;

   --  Deflate's bits: Width of them, the lowest first.
   procedure Put_Bits (O : in out Output; Value : Wuffs.U32; Width : Natural) is
   begin
      O.Bits := O.Bits + Value * 2 ** O.Count;
      O.Count := O.Count + Width;
      while O.Count >= 8 loop
         Put (O, Wuffs.U8 (O.Bits mod 256));
         O.Bits := O.Bits / 256;
         O.Count := O.Count - 8;
      end loop;
   end Put_Bits;

   --  A code of the fixed Huffman tree, which goes highest bit first.
   procedure Put_Code (O : in out Output; Symbol : Natural) is
      Code  : Wuffs.U32;
      Width : Natural;
      Turned : Wuffs.U32 := 0;
   begin
      case Symbol is
         when 0 .. 143   => Code := 16#30# + Wuffs.U32 (Symbol);        Width := 8;
         when 144 .. 255 => Code := 16#190# + Wuffs.U32 (Symbol - 144); Width := 9;
         when 256 .. 279 => Code := Wuffs.U32 (Symbol - 256);           Width := 7;
         when others     => Code := 16#C0# + Wuffs.U32 (Symbol - 280);  Width := 8;
      end case;
      for I in 1 .. Width loop
         Turned := Turned * 2 + Code mod 2;
         Code := Code / 2;
      end loop;
      Put_Bits (O, Turned, Width);
   end Put_Code;

   --  Length more of the byte before, 3 .. 258: a match one byte back.
   procedure Put_Run (O : in out Output; Length : Positive) is
   begin
      if Length <= 10 then
         Put_Code (O, 254 + Length);
      elsif Length = 258 then
         Put_Code (O, 285);
      else
         --  Four codes for each count of extra bits, from 11 on.
         for Extra in 1 .. 5 loop
            declare
               Base : constant Positive := 3 + 2 ** (Extra + 2);
            begin
               if Length < Base + 4 * 2 ** Extra then
                  Put_Code (O, 261 + 4 * Extra + (Length - Base) / 2 ** Extra);
                  Put_Bits (O, Wuffs.U32 ((Length - Base) mod 2 ** Extra), Extra);
                  exit;
               end if;
            end;
         end loop;
      end if;
      Put_Bits (O, 0, 5);
   end Put_Run;

   --  A chunk: its length, Name and data, which is Data (From .. O.Last),
   --  written after 8 bytes left for the first two, and their checksum.
   procedure Close_Chunk (O : in out Output; From : Index; Name : String) is
      Hasher : Wuffs.Std.Crc32.Ieee_Hasher;
      Length : constant Wuffs.U32 := Wuffs.U32 (O.Last - From + 1);
      Last   : constant Index := O.Last;
   begin
      O.Last := From - 9;
      Put_32 (O, Length);
      Put_Text (O, Name);
      O.Last := Last;
      Wuffs.Std.Crc32.Initialize (Hasher);
      Put_32 (O, Wuffs.Std.Crc32.Update_U32 (Hasher, O.Data (From - 4 .. Last)));
   end Close_Chunk;

   function Save (Surface : SDL_Surface_Ptr; Path : String) return Boolean is
      use Interfaces.C.Strings;
      Pixels : SDL_Surface_Ptr;
      Raw    : Bytes_Access;
      O      : Output;
      Saved  : Boolean := False;
   begin
      if Surface = null then
         return False;
      end if;
      --  Blue, green, red, alpha in memory.
      Pixels := SDL_ConvertSurface
        (Surface, Adi.SDL.Pixelformat.SDL_PIXELFORMAT_ARGB8888);
      if Pixels = null or else Pixels.pixels = System.Null_Address
        or else Pixels.w <= 0 or else Pixels.h <= 0
        --  A chunk's length has 31 bits, and a code 9 for each byte.
        or else Index (Pixels.h) > (2 ** 31 - 200) / (9 * (4 * Index (Pixels.w) + 1) / 8 + 1)
      then
         if Pixels /= null then
            SDL_DestroySurface (Pixels);
         end if;
         return False;
      end if;

      declare
         W      : constant Index := Index (Pixels.w);
         H      : constant Index := Index (Pixels.h);
         Pitch  : constant Index := Index (Pixels.pitch);
         Source : Wuffs.Bytes (0 .. Pitch * H - 1) with Import, Address => Pixels.pixels;
         Row    : constant Index := 4 * W + 1;
         Adler  : Wuffs.Std.Adler32.Hasher;
         Start  : Index;
         I      : Index := 1;
      begin
         --  Each row after a 2: its bytes less those above them.
         Raw := new Wuffs.Bytes (1 .. Row * H);
         for Y in 0 .. H - 1 loop
            Raw (Y * Row + 1) := 2;
            for X in 0 .. W - 1 loop
               for C in Index range 0 .. 3 loop
                  declare
                     --  Red first in the file.
                     From  : constant Index := 4 * X + (if C = 3 then 3 else 2 - C);
                     Above : constant Wuffs.U8 :=
                       (if Y = 0 then 0 else Source ((Y - 1) * Pitch + From));
                  begin
                     Raw (Y * Row + 2 + 4 * X + C) := Source (Y * Pitch + From) - Above;
                  end;
               end loop;
            end loop;
         end loop;

         --  A code is 9 bits at most.
         O.Data := new Wuffs.Bytes (1 .. Raw'Length + Raw'Length / 8 + 128);
         for B of Wuffs.Bytes'(16#89#, 16#50#, 16#4E#, 16#47#, 13, 10, 26, 10) loop
            Put (O, B);
         end loop;
         O.Last := O.Last + 8;
         Start := O.Last + 1;
         Put_32 (O, Wuffs.U32 (W));
         Put_32 (O, Wuffs.U32 (H));
         for B of Wuffs.Bytes'(8, 6, 0, 0, 0) loop
            Put (O, B);
         end loop;
         Close_Chunk (O, Start, "IHDR");

         O.Last := O.Last + 8;
         Start := O.Last + 1;
         Put (O, 16#78#);
         Put (O, 16#01#);
         Put_Bits (O, 3, 3);
         while I <= Raw'Last loop
            declare
               Run : Index := 0;
            begin
               Put_Code (O, Natural (Raw (I)));
               while I + Run < Raw'Last and then Raw (I + Run + 1) = Raw (I) loop
                  Run := Run + 1;
               end loop;
               I := I + 1;
               while Run >= 3 loop
                  Put_Run (O, Positive (Index'Min (Run, 258)));
                  I := I + Index'Min (Run, 258);
                  Run := Run - Index'Min (Run, 258);
               end loop;
            end;
         end loop;
         Put_Code (O, 256);
         Put_Bits (O, 0, 7);
         Wuffs.Std.Adler32.Initialize (Adler);
         Put_32 (O, Wuffs.Std.Adler32.Update_U32 (Adler, Raw.all));
         Close_Chunk (O, Start, "IDAT");

         O.Last := O.Last + 8;
         Close_Chunk (O, O.Last + 1, "IEND");
      end;

      declare
         Name : chars_ptr := New_String (Path);
      begin
         Saved := Boolean
           (Adi.SDL.IO.SDL_SaveFile
              (Name, O.Data.all'Address, Interfaces.C.size_t (O.Last)));
         Free (Name);
      end;
      SDL_DestroySurface (Pixels);
      Free (Raw);
      Free (O.Data);
      return Saved;
   exception
      when Storage_Error =>
         SDL_DestroySurface (Pixels);
         Free (Raw);
         Free (O.Data);
         return False;
   end Save;

end Adi.PNG_Writer;
