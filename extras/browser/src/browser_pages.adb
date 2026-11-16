--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Ada.Strings.Maps;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package body Browser_Pages is

   function Lower (S : String) return String
     renames Ada.Characters.Handling.To_Lower;

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   function Escape (S : String) return String is
      R : Unbounded_String;
   begin
      for C of S loop
         case C is
            when '&'    => Append (R, "&amp;");
            when '<'    => Append (R, "&lt;");
            when '>'    => Append (R, "&gt;");
            when '"'    => Append (R, "&quot;");
            when '''    => Append (R, "&#39;");
            when others => Append (R, C);
         end case;
      end loop;
      return To_String (R);
   end Escape;

   function Message_Page (Title, Detail : String) return String is
     ("<div style='margin: 40px auto; max-width: 560px; padding: 20px 24px; "
      & "border: 1px solid #d8dde6; border-radius: 10px; background-color: #f7f9fc'>"
      & "<h2 style='margin: 0 0 10px 0'>" & Escape (Title) & "</h2>"
      & "<p style='margin: 0; color: #4a5568'>" & Escape (Detail) & "</p></div>");

   function Text_Page (Text : String) return String is
     ("<pre style='white-space: pre-wrap; margin: 12px'>" & Escape (Text) & "</pre>");

   function Media_Type_Of (Content_Type : String) return String is
      K : constant Natural := Ada.Strings.Fixed.Index (Content_Type, ";");
   begin
      return Lower (Trim (if K = 0 then Content_Type
                          else Content_Type (Content_Type'First .. K - 1)));
   end Media_Type_Of;

   function Charset_Of (Content_Type : String) return String is
      L : constant String := Lower (Content_Type);
      K : constant Natural := Ada.Strings.Fixed.Index (L, "charset=");
   begin
      if K = 0 then
         return "";
      end if;
      declare
         V : constant String := L (K + 8 .. L'Last);
         E : Natural := Ada.Strings.Fixed.Index (V, ";");
      begin
         if E = 0 then
            E := V'Last + 1;
         end if;
         return Trim (Ada.Strings.Fixed.Trim
                        (V (V'First .. E - 1),
                         Ada.Strings.Maps.To_Set (" """),
                         Ada.Strings.Maps.To_Set (" """)));
      end;
   end Charset_Of;

   Replacement : constant String :=
     Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#);

   function Code_Point_UTF8 (Code : Natural) return String is
     (if Code < 16#80# then [Character'Val (Code)]
      else [Character'Val (16#C0# + Code / 64), Character'Val (16#80# + Code mod 64)]);

   --  Windows-1252's 0x80 .. 0x9F; 0 where it has nothing.
   CP1252 : constant array (16#80# .. 16#9F#) of Natural :=
     [16#20AC#, 0, 16#201A#, 16#0192#, 16#201E#, 16#2026#, 16#2020#, 16#2021#,
      16#02C6#, 16#2030#, 16#0160#, 16#2039#, 16#0152#, 0, 16#017D#, 0,
      0, 16#2018#, 16#2019#, 16#201C#, 16#201D#, 16#2022#, 16#2013#, 16#2014#,
      16#02DC#, 16#2122#, 16#0161#, 16#203A#, 16#0153#, 0, 16#017E#, 16#0178#];

   function Encode_UTF8 (Code : Natural) return String is
     (if Code < 16#800# then Code_Point_UTF8 (Code)
      else [Character'Val (16#E0# + Code / 4096),
            Character'Val (16#80# + (Code / 64) mod 64),
            Character'Val (16#80# + Code mod 64)]);

   function To_UTF8 (Data : String; Charset : String) return String is
      R : Unbounded_String;
   begin
      if Charset in "iso-8859-1" | "latin1" | "latin-1" | "us-ascii"
                  | "windows-1252" | "cp1252"
      then
         --  Pages that say Latin-1 are Windows-1252 in practice, as
         --  browsers take them.
         for C of Data loop
            declare
               B : constant Natural := Character'Pos (C);
            begin
               if B = 0 then
                  Append (R, Replacement);
               elsif B in CP1252'Range then
                  Append (R, (if CP1252 (B) = 0 then Replacement else Encode_UTF8 (CP1252 (B))));
               else
                  Append (R, Code_Point_UTF8 (B));
               end if;
            end;
         end loop;
         return To_String (R);
      end if;

      declare
         I : Natural := Data'First;

         function Byte (K : Positive) return Natural is (Character'Pos (Data (K)));
         function Cont (K : Positive) return Boolean is
           (K <= Data'Last and then Byte (K) in 16#80# .. 16#BF#);
      begin
         while I <= Data'Last loop
            declare
               B : constant Natural := Byte (I);
               N : Natural := 0;
            begin
               if B = 0 then
                  N := 0;
               elsif B < 16#80# then
                  N := 1;
               elsif B in 16#C2# .. 16#DF# and then Cont (I + 1) then
                  N := 2;
               elsif B in 16#E0# .. 16#EF# and then Cont (I + 1) and then Cont (I + 2)
                 and then not (B = 16#E0# and then Byte (I + 1) < 16#A0#)
                 and then not (B = 16#ED# and then Byte (I + 1) >= 16#A0#)
               then
                  N := 3;
               elsif B in 16#F0# .. 16#F4# and then Cont (I + 1) and then Cont (I + 2)
                 and then Cont (I + 3)
                 and then not (B = 16#F0# and then Byte (I + 1) < 16#90#)
                 and then not (B = 16#F4# and then Byte (I + 1) >= 16#90#)
               then
                  N := 4;
               end if;

               if N = 0 then
                  Append (R, Replacement);
                  I := I + 1;
               else
                  Append (R, Data (I .. I + N - 1));
                  I := I + N;
               end if;
            end;
         end loop;
      end;
      return To_String (R);
   end To_UTF8;

   function Sniff_Image (Data : String; Media_Type : String) return Image_Kind is
      function Starts (Magic : String) return Boolean is
        (Data'Length >= Magic'Length
         and then Data (Data'First .. Data'First + Magic'Length - 1) = Magic);
   begin
      if Media_Type = "image/png" then
         return (if Starts (Character'Val (16#89#) & "PNG") then Raster else None);
      elsif Media_Type in "image/jpeg" | "image/jpg" then
         return (if Starts (Character'Val (16#FF#) & Character'Val (16#D8#) & Character'Val (16#FF#))
                 then Raster else None);
      elsif Media_Type = "image/gif" then
         return (if Starts ("GIF87a") or else Starts ("GIF89a") then Raster else None);
      elsif Media_Type = "image/svg+xml" then
         --  Markup first, after any byte order mark and white space.
         declare
            K : Natural := Data'First;
         begin
            if Starts (Character'Val (16#EF#) & Character'Val (16#BB#) & Character'Val (16#BF#)) then
               K := K + 3;
            end if;
            while K <= Data'Last
              and then Data (K) in ' ' | ASCII.HT | ASCII.LF | ASCII.CR
            loop
               K := K + 1;
            end loop;
            return (if K <= Data'Last and then Data (K) = '<' then SVG else None);
         end;
      else
         return None;
      end if;
   end Sniff_Image;

   function Size_Acceptable (Data : String; Kind : Image_Kind) return Boolean is
      function Byte (K : Natural) return Long_Long_Integer is
        (if K in Data'Range then Long_Long_Integer (Character'Pos (Data (K))) else 0);
      function BE16 (K : Natural) return Long_Long_Integer is (Byte (K) * 256 + Byte (K + 1));
      function LE16 (K : Natural) return Long_Long_Integer is (Byte (K) + Byte (K + 1) * 256);
      function BE32 (K : Natural) return Long_Long_Integer is (BE16 (K) * 65536 + BE16 (K + 2));
      F : constant Natural := Data'First;

      function Fits (W, H : Long_Long_Integer) return Boolean is
        (W > 0 and then H > 0 and then W * H <= Max_Pixels);
   begin
      case Kind is
         when None =>
            return False;

         when Raster =>
            if Data'Length >= 24 and then Data (F + 1 .. F + 3) = "PNG" then
               return Fits (BE32 (F + 16), BE32 (F + 20));
            elsif Data'Length >= 10 and then Data (F .. F + 2) = "GIF" then
               return Fits (LE16 (F + 6), LE16 (F + 8));
            else
               --  JPEG: the first start-of-frame marker holds the size.
               declare
                  K : Natural := F + 2;
               begin
                  while K + 8 <= Data'Last loop
                     if Byte (K) /= 16#FF# then
                        return False;
                     end if;
                     declare
                        M : constant Long_Long_Integer := Byte (K + 1);
                     begin
                        if M in 16#C0# .. 16#CF# and then M not in 16#C4# | 16#C8# | 16#CC# then
                           return Fits (BE16 (K + 7), BE16 (K + 5));
                        elsif M = 16#FF# then
                           K := K + 1;
                        else
                           K := K + 2 + Natural (BE16 (K + 2));
                        end if;
                     end;
                  end loop;
                  return False;
               end;
            end if;

         when SVG =>
            --  The root's width, height and viewBox, where it gives them.
            declare
               L     : constant String := Lower (Data (F .. Natural'Min (Data'Last, F + 4095)));
               Start : constant Natural := Ada.Strings.Fixed.Index (L, "<svg");
               Stop  : constant Natural :=
                 (if Start = 0 then 0 else Ada.Strings.Fixed.Index (L, ">", From => Start));
            begin
               if Start = 0 or else Stop = 0 then
                  return False;
               end if;
               declare
                  Tag : constant String := L (Start .. Stop);

                  --  The numbers attribute Name gives, in order, or none.
                  type Numbers is array (1 .. 4) of Long_Float;
                  procedure Read (Name : String; N : out Numbers; Count : out Natural) is
                     K : Natural := Ada.Strings.Fixed.Index (Tag, " " & Name & "=");
                  begin
                     N := [others => 0.0];
                     Count := 0;
                     if K = 0 then
                        return;
                     end if;
                     K := K + Name'Length + 2;
                     if K <= Tag'Last and then Tag (K) in '"' | ''' then
                        K := K + 1;
                     end if;
                     while K <= Tag'Last and then Count < 4
                       and then Tag (K) not in '"' | ''' | '>'
                     loop
                        if Tag (K) in '0' .. '9' then
                           Count := Count + 1;
                           while K <= Tag'Last and then Tag (K) in '0' .. '9' loop
                              if N (Count) <= Max_SVG_Side * 10.0 then
                                 N (Count) := N (Count) * 10.0
                                   + Long_Float (Character'Pos (Tag (K)) - 48);
                              end if;
                              K := K + 1;
                           end loop;
                           --  A fraction does not change which side is too big.
                           while K <= Tag'Last and then Tag (K) in '.' | '0' .. '9' loop
                              K := K + 1;
                           end loop;
                        else
                           K := K + 1;
                        end if;
                     end loop;
                  end Read;

                  W, H, Box : Numbers;
                  WN, HN, BN : Natural;
               begin
                  Read ("width", W, WN);
                  Read ("height", H, HN);
                  Read ("viewbox", Box, BN);
                  if WN > 0 or else HN > 0 then
                     return W (1) <= Max_SVG_Side and then H (1) <= Max_SVG_Side;
                  elsif BN = 4 then
                     return Box (3) <= Max_SVG_Side and then Box (4) <= Max_SVG_Side;
                  else
                     return True;
                  end if;
               end;
            end;
      end case;
   end Size_Acceptable;

end Browser_Pages;
