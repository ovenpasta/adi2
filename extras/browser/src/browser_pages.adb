--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Ada.Strings.Maps;
with Ada.Strings.Maps.Constants;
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

   procedure Append_Link (R : in out Unbounded_String; Text, URL : String) is
   begin
      Append (R, "<a href=""");
      Append (R, Escape (URL));
      Append (R, """>");
      Append (R, Escape (Text));
      Append (R, "</a>");
   end Append_Link;

   function Message_Page
     (Title, Detail : String; Link_Text, Link_URL : String := "") return String
   is
      R : Unbounded_String :=
        To_Unbounded_String
          ("<div style='margin: 40px auto; max-width: 560px; padding: 20px 24px; "
           & "border: 1px solid #d8dde6; border-radius: 10px; background-color: #f7f9fc'>"
           & "<h2 style='margin: 0 0 10px 0'>");
   begin
      Append (R, Escape (Title));
      Append (R, "</h2><p style='margin: 0; color: #4a5568'>");
      Append (R, Escape (Detail));
      Append (R, "</p>");
      if Link_Text /= "" and then Link_URL /= "" then
         Append (R, "<p style='margin: 12px 0 0 0'>");
         Append_Link (R, Link_Text, Link_URL);
         Append (R, "</p>");
      end if;
      Append (R, "</div>");
      return To_String (R);
   end Message_Page;

   function Failure_Page return String is
     (Message_Page
        (Failure_Title,
         "Reading or laying it out failed, so it was dropped. Back, Forward, "
         & "Reload and the address bar still work."));

   function Refresh_Delay_Text (Seconds : Natural) return String is
     (if Seconds = 1 then "This page moves on after a second."
      elsif Seconds <= Max_Shown_Delay
      then "This page moves on after " & Trim (Natural'Image (Seconds)) & " seconds."
      else "This page moves on after more than an hour.");

   function With_Notice (HTML, Text, Link_Text, Link_URL : String) return String is
      Body_Tag : constant Natural :=
        Ada.Strings.Fixed.Index
          (HTML, "<body", Mapping => Ada.Strings.Maps.Constants.Lower_Case_Map);
      --  Where the bar goes: past the body tag's ">", outside quotes.
      At_Pos   : Natural := HTML'Last + 1;
      R        : Unbounded_String;
   begin
      if Body_Tag > 0
        and then Body_Tag + 5 <= HTML'Last
        and then HTML (Body_Tag + 5)
                   in '>' | '/' | ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF
      then
         declare
            Quote : Character := ASCII.NUL;
         begin
            for K in Body_Tag + 5 .. HTML'Last loop
               if Quote /= ASCII.NUL then
                  if HTML (K) = Quote then
                     Quote := ASCII.NUL;
                  end if;
               elsif HTML (K) in '"' | ''' then
                  Quote := HTML (K);
               elsif HTML (K) = '>' then
                  At_Pos := K + 1;
                  exit;
               end if;
            end loop;
         end;
      end if;
      Append (R, HTML (HTML'First .. At_Pos - 1));
      Append (R, "<div style='margin: 0 0 8px 0; padding: 8px 12px; "
                 & "background-color: #fff8e1; border-bottom: 1px solid #e0c97a; "
                 & "color: #333333; font-size: 14px'>");
      Append (R, Escape (Text));
      Append (R, " ");
      Append_Link (R, Link_Text, Link_URL);
      Append (R, "</div>");
      Append (R, HTML (At_Pos .. HTML'Last));
      return To_String (R);
   end With_Notice;

   function Text_Page (Text : String) return String is
      --  A parser drops the newline that opens a pre.
      R : Unbounded_String :=
        To_Unbounded_String ("<pre style='white-space: pre-wrap; overflow-wrap: anywhere; margin: 12px'>" & ASCII.LF);
   begin
      Append (R, Escape (Text));
      Append (R, "</pre>");
      return To_String (R);
   end Text_Page;

   --  What the MIME Sniffing Standard takes a resource without a type
   --  for, from its first bytes.
   function Sniffed_Form (Data : String) return Page_Form is
      Last : constant Natural := Natural'Min (Data'Last, Data'First + 1444);
      From : Positive := Data'First;

      function Is_Space (C : Character) return Boolean is
        (C in ' ' | ASCII.HT | ASCII.LF | ASCII.FF | ASCII.CR);

      --  Tag opens it, ended by white space, as Chromium has it, or ">".
      function Opens (Tag : String) return Boolean is
        (Last - From >= Tag'Length
         and then Lower (Data (From .. From + Tag'Length - 1)) = Tag
         and then (Is_Space (Data (From + Tag'Length)) or else Data (From + Tag'Length) = '>'));
   begin
      while From <= Last and then Is_Space (Data (From)) loop
         From := From + 1;
      end loop;
      if (Last - From >= 3 and then Data (From .. From + 3) = "<!--")
        or else Opens ("<!doctype html") or else Opens ("<html") or else Opens ("<head")
        or else Opens ("<script") or else Opens ("<iframe") or else Opens ("<h1")
        or else Opens ("<div") or else Opens ("<font") or else Opens ("<table")
        or else Opens ("<a") or else Opens ("<style") or else Opens ("<title")
        or else Opens ("<b") or else Opens ("<body") or else Opens ("<br") or else Opens ("<p")
      then
         return Markup;
      elsif Sniff_Image (Data, "") /= None then
         return Picture;
      elsif Data'Length >= 5 and then Data (Data'First .. Data'First + 4) = "%PDF-" then
         return Unknown;
      end if;
      return (if (for some C of Data (Data'First .. Last) =>
                    C in Character'Val (0) .. Character'Val (8) | Character'Val (16#B#)
                       | Character'Val (16#E#) .. Character'Val (16#1A#)
                       | Character'Val (16#1C#) .. Character'Val (16#1F#))
              then Unknown else Text);
   end Sniffed_Form;

   function Form_Of (Media_Type, Data : String) return Page_Form is
      M : String renames Media_Type;

      function Starts (Prefix : String) return Boolean is
        (M'Length >= Prefix'Length
         and then M (M'First .. M'First + Prefix'Length - 1) = Prefix);
      function Ends (Suffix : String) return Boolean is
        (M'Length >= Suffix'Length and then M (M'Last - Suffix'Length + 1 .. M'Last) = Suffix);
   begin
      return
        (if M = "" then Sniffed_Form (Data)
         elsif M in "text/html" | "application/xhtml+xml" then Markup
         elsif Starts ("image/") then Picture
         elsif Starts ("text/") or else Ends ("+json") or else Ends ("+xml")
           or else M in "application/json" | "application/xml"
                      | "application/javascript" | "application/x-javascript"
                      | "application/ecmascript" | "application/x-ecmascript"
                      | "application/x-ndjson" | "application/ndjson" | "application/jsonl"
                      | "application/json5" | "application/sql" | "application/x-sh"
                      | "application/yaml" | "application/x-yaml" | "application/toml"
         then Text
         else Unknown);
   end Form_Of;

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
         V : String renames L (K + 8 .. L'Last);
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
      BOM : constant String :=
        Character'Val (16#EF#) & Character'Val (16#BB#) & Character'Val (16#BF#);
      Marked : constant Boolean :=
        Data'Length >= 3 and then Data (Data'First .. Data'First + 2) = BOM;
      R : Unbounded_String;
   begin
      if not Marked
        and then Charset in "iso-8859-1" | "latin1" | "latin-1" | "us-ascii"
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
         I : Natural := Data'First + (if Marked then 3 else 0);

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

      Named : constant Boolean := Media_Type /= "";
   begin
      if (Media_Type = "image/png" or else not Named)
        and then Starts (Character'Val (16#89#) & "PNG")
      then
         return Raster;
      elsif (Media_Type in "image/jpeg" | "image/jpg" or else not Named)
        and then Starts (Character'Val (16#FF#) & Character'Val (16#D8#) & Character'Val (16#FF#))
      then
         return Raster;
      elsif (Media_Type = "image/gif" or else not Named)
        and then (Starts ("GIF87a") or else Starts ("GIF89a"))
      then
         return Raster;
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

   function Image_Pixels (Data : String; Kind : Image_Kind) return Natural is
      function Byte (K : Natural) return Long_Long_Integer is
        (if K in Data'Range then Long_Long_Integer (Character'Pos (Data (K))) else 0);
      function BE16 (K : Natural) return Long_Long_Integer is (Byte (K) * 256 + Byte (K + 1));
      function LE16 (K : Natural) return Long_Long_Integer is (Byte (K) + Byte (K + 1) * 256);
      function BE32 (K : Natural) return Long_Long_Integer is (BE16 (K) * 65536 + BE16 (K + 2));
      F : constant Natural := Data'First;

      function Area (W, H : Long_Long_Integer) return Natural is
        (if W > 0 and then H > 0 and then W <= Max_Pixels and then H <= Max_Pixels
            and then W * H <= Max_Pixels
         then Natural (W * H) else 0);
   begin
      case Kind is
         when None =>
            return 0;

         when Raster =>
            if Data'Length >= 24 and then Data (F + 1 .. F + 3) = "PNG" then
               return Area (BE32 (F + 16), BE32 (F + 20));
            elsif Data'Length >= 10 and then Data (F .. F + 2) = "GIF" then
               return Area (LE16 (F + 6), LE16 (F + 8));
            else
               --  JPEG: the first start-of-frame marker holds the size.
               declare
                  K : Natural := F + 2;
               begin
                  while K + 8 <= Data'Last loop
                     if Byte (K) /= 16#FF# then
                        return 0;
                     end if;
                     declare
                        M : constant Long_Long_Integer := Byte (K + 1);
                     begin
                        if M in 16#C0# .. 16#CF# and then M not in 16#C4# | 16#C8# | 16#CC# then
                           return Area (BE16 (K + 7), BE16 (K + 5));
                        elsif M = 16#FF# then
                           K := K + 1;
                        else
                           K := K + 2 + Natural (BE16 (K + 2));
                        end if;
                     end;
                  end loop;
                  return 0;
               end;
            end if;

         when SVG =>
            --  The root's width and height, else its viewBox, else the
            --  300 by 150 an SVG without either is drawn at. Read as XML
            --  is: the root after the prolog, attribute names in their
            --  case, values in their quotes. Whatever does not read
            --  plainly is refused.
            declare
               Last : constant Natural := Natural'Min (Data'Last, F + 65_535);
               K    : Natural := F;

               function At_Text (Text : String) return Boolean is
                 (K + Text'Length - 1 <= Last and then Data (K .. K + Text'Length - 1) = Text);

               function Space (C : Character) return Boolean is
                 (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR);

               procedure Skip_Space is
               begin
                  while K <= Last and then Space (Data (K)) loop
                     K := K + 1;
                  end loop;
               end Skip_Space;

               --  Past the next Text; False when there is none.
               function Skip_Past (Text : String) return Boolean is
                  E : constant Natural := Ada.Strings.Fixed.Index (Data (K .. Last), Text);
               begin
                  if E = 0 then
                     return False;
                  end if;
                  K := E + Text'Length;
                  return True;
               end Skip_Past;

               --  Where each attribute's value is in Data, empty when absent.
               Width_First, Height_First, Box_First : Positive := F;
               Width_Last, Height_Last, Box_Last    : Natural := F - 1;
               Has_Width, Has_Height, Has_Box : Boolean := False;
               Too_Big : constant Long_Float := Max_SVG_Side + 1.0;
            begin
               if At_Text (Character'Val (16#EF#) & Character'Val (16#BB#) & Character'Val (16#BF#)) then
                  K := K + 3;
               end if;

               --  The prolog: declarations, comments and a DOCTYPE with no
               --  internal subset.
               loop
                  Skip_Space;
                  if At_Text ("<?") then
                     exit when not Skip_Past ("?>");
                  elsif At_Text ("<!--") then
                     exit when not Skip_Past ("-->");
                  elsif At_Text ("<!") then
                     declare
                        E : constant Natural := Ada.Strings.Fixed.Index (Data (K .. Last), ">");
                     begin
                        if E = 0 or else Ada.Strings.Fixed.Index (Data (K .. E), "[") > 0 then
                           return 0;
                        end if;
                        K := E + 1;
                     end;
                  else
                     exit;
                  end if;
               end loop;

               if not At_Text ("<svg") or else K + 4 > Last
                 or else not (Space (Data (K + 4)) or else Data (K + 4) in '/' | '>')
               then
                  return 0;
               end if;
               K := K + 4;

               --  Its attributes, up to the end of the tag.
               loop
                  Skip_Space;
                  exit when K <= Last and then Data (K) in '/' | '>';
                  declare
                     Name_Start : constant Natural := K;
                  begin
                     while K <= Last and then not Space (Data (K)) and then Data (K) not in '=' | '/' | '>' loop
                        K := K + 1;
                     end loop;
                     if K = Name_Start then
                        return 0;
                     end if;
                     declare
                        Name : String renames Data (Name_Start .. K - 1);
                     begin
                        Skip_Space;
                        if K > Last or else Data (K) /= '=' then
                           return 0;
                        end if;
                        K := K + 1;
                        Skip_Space;
                        if K > Last or else Data (K) not in '"' | ''' then
                           return 0;
                        end if;
                        declare
                           Q : constant Character := Data (K);
                           E : constant Natural :=
                             Ada.Strings.Fixed.Index (Data (K + 1 .. Last), [1 => Q]);
                        begin
                           if E = 0 then
                              return 0;
                           end if;
                           if Name = "width" then
                              if Has_Width then
                                 return 0;
                              end if;
                              Has_Width := True;
                              Width_First := K + 1;
                              Width_Last := E - 1;
                           elsif Name = "height" then
                              if Has_Height then
                                 return 0;
                              end if;
                              Has_Height := True;
                              Height_First := K + 1;
                              Height_Last := E - 1;
                           elsif Name = "viewBox" then
                              if Has_Box then
                                 return 0;
                              end if;
                              Has_Box := True;
                              Box_First := K + 1;
                              Box_Last := E - 1;
                           end if;
                           K := E + 1;
                        end;
                     end;
                  end;
               end loop;

               declare
                  --  The bounds of Text without the spaces Trim takes off.
                  function Trim_First (Text : String) return Positive is
                    (Natural'Max (Ada.Strings.Fixed.Index_Non_Blank (Text), Text'First));
                  function Trim_Last (Text : String) return Natural is
                    (if Ada.Strings.Fixed.Index_Non_Blank (Text) = 0 then Text'First - 1
                     else Ada.Strings.Fixed.Index_Non_Blank (Text, Ada.Strings.Backward));

                  --  A length in pixels: -1 for none (absent or a
                  --  percentage), Too_Big for anything that will not be
                  --  read as a plain number, an exponent included.
                  function Length_Of (Text : String) return Long_Float is
                     T : String renames Text (Trim_First (Text) .. Trim_Last (Text));
                     J : Natural := T'First;
                     V : Long_Float := 0.0;
                     Scale : Long_Float := 1.0;
                  begin
                     if T = "" then
                        return -1.0;
                     end if;
                     if T (J) = '+' then
                        J := J + 1;
                     end if;
                     while J <= T'Last and then T (J) in '0' .. '9' loop
                        if V <= Max_SVG_Side then
                           V := V * 10.0 + Long_Float (Character'Pos (T (J)) - 48);
                        end if;
                        J := J + 1;
                     end loop;
                     if J <= T'Last and then T (J) = '.' then
                        J := J + 1;
                        while J <= T'Last and then T (J) in '0' .. '9' loop
                           Scale := Scale / 10.0;
                           V := V + Scale * Long_Float (Character'Pos (T (J)) - 48);
                           J := J + 1;
                        end loop;
                     end if;
                     if J = T'First or else (J = T'First + 1 and then T (T'First) in '+' | '.') then
                        return Too_Big;
                     end if;
                     declare
                        Rest : String renames T (J .. T'Last);
                        Unit : String renames Rest (Trim_First (Rest) .. Trim_Last (Rest));
                     begin
                        return
                          (if Unit in "" | "px" then V
                           elsif Unit = "%" then -1.0
                           elsif Unit in "em" | "rem" then V * 16.0
                           elsif Unit = "pt" then V * 4.0 / 3.0
                           elsif Unit = "pc" then V * 16.0
                           elsif Unit = "in" then V * 96.0
                           elsif Unit = "cm" then V * 96.0 / 2.54
                           elsif Unit = "mm" then V * 96.0 / 25.4
                           else Too_Big);
                     end;
                  end Length_Of;

                  --  The viewBox's width and height, or -1 for none.
                  procedure View_Box (BW, BH : out Long_Float) is
                     Box    : String renames Data (Box_First .. Box_Last);
                     Values : array (1 .. 4) of Long_Float := [others => 0.0];
                     N      : Natural := 0;
                     J      : Natural := Box'First;
                  begin
                     BW := -1.0;
                     BH := -1.0;
                     while J <= Box'Last loop
                        if Space (Box (J)) or else Box (J) = ',' then
                           J := J + 1;
                        else
                           declare
                              S : constant Natural := J;
                           begin
                              while J <= Box'Last and then not Space (Box (J)) and then Box (J) /= ',' loop
                                 J := J + 1;
                              end loop;
                              N := N + 1;
                              if N > 4 then
                                 return;
                              end if;
                              --  The origin may be negative; the size not.
                              Values (N) :=
                                (if N <= 2 and then Box (S) = '-' then Length_Of (Box (S + 1 .. J - 1))
                                 else Length_Of (Box (S .. J - 1)));
                           end;
                        end if;
                     end loop;
                     if N = 4 then
                        BW := Values (3);
                        BH := Values (4);
                     end if;
                  end View_Box;

                  W  : Long_Float := Length_Of (Data (Width_First .. Width_Last));
                  H  : Long_Float := Length_Of (Data (Height_First .. Height_Last));
                  BW, BH : Long_Float;
               begin
                  View_Box (BW, BH);
                  if Has_Box and then (BW <= 0.0 or else BH <= 0.0) then
                     return 0;
                  end if;
                  --  One side given: the other keeps the viewBox's shape.
                  if W < 0.0 and then H < 0.0 then
                     W := (if BW > 0.0 then BW else 300.0);
                     H := (if BH > 0.0 then BH else 150.0);
                  elsif W < 0.0 then
                     W := (if BW > 0.0 then H * BW / BH else 300.0);
                  elsif H < 0.0 then
                     H := (if BH > 0.0 then W * BH / BW else 150.0);
                  end if;
                  if W > Max_SVG_Side or else H > Max_SVG_Side then
                     return 0;
                  end if;
                  return Natural (Long_Float'Max (1.0, Long_Float'Ceiling (W))
                                  * Long_Float'Max (1.0, Long_Float'Ceiling (H)));
               end;
            end;
      end case;
   end Image_Pixels;

   function Size_Acceptable (Data : String; Kind : Image_Kind) return Boolean is
     (Image_Pixels (Data, Kind) > 0);

end Browser_Pages;
