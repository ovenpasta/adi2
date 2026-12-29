--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.UTF8;

package body Adi.Line_Breaks with SPARK_Mode is

   --  The code point at I and the index of its last byte; a malformed
   --  byte is a character of its own.
   procedure Decode (Text : String; I : Positive; Code : out Natural; Last : out Positive)
   with Pre => I in Text'Range, Post => Last in I .. Text'Last
   is
      Len : constant Positive := UTF8.Sequence_Length (Text (I));
   begin
      Last := (if Len - 1 > Text'Last - I then I else I + (Len - 1));
      Code := (if Last = I then Character'Pos (Text (I)) else UTF8.Code_Of (Text, I, Len));
   end Decode;

   --  Ideographs, kana, hangul, CJK symbols and fullwidth forms.
   function Is_Ideographic (C : Natural) return Boolean is
     (C in 16#2E80# .. 16#2FFF#    --  radicals
         | 16#3000# .. 16#303F#    --  CJK symbols and punctuation
         | 16#3040# .. 16#31FF#    --  kana, bopomofo, hangul jamo
         | 16#3200# .. 16#4DBF#    --  enclosed, compatibility, extension A
         | 16#4E00# .. 16#9FFF#    --  unified ideographs
         | 16#A000# .. 16#A4CF#    --  Yi
         | 16#AC00# .. 16#D7AF#    --  hangul syllables
         | 16#F900# .. 16#FAFF#    --  compatibility ideographs
         | 16#FE30# .. 16#FE4F#    --  compatibility forms
         | 16#FF00# .. 16#FFEF#    --  halfwidth and fullwidth forms
         | 16#20000# .. 16#3FFFF#);

   Soft_Hyphen : constant := 16#AD#;

   --  Closing punctuation and quotes, the ellipsis, small kana,
   --  iteration and prolonged sound marks, a soft hyphen: a line does
   --  not start with one.
   function No_Break_Before (C : Natural) return Boolean is
     (C in Character'Pos (')') | Character'Pos (']') | Character'Pos ('}')
         | Character'Pos (',') | Character'Pos ('.') | Character'Pos (':')
         | Character'Pos (';') | Character'Pos ('?') | Character'Pos ('!')
         | Character'Pos ('%') | Soft_Hyphen
         | 16#2019# | 16#201D# | 16#2026#            --  closing quotes, ellipsis
         | 16#3001# | 16#3002# | 16#3005# | 16#3009# | 16#300B# | 16#300D#
         | 16#300F# | 16#3011# | 16#3015# | 16#3017# | 16#3019# | 16#301B#
         | 16#301C# | 16#303B#
         | 16#3041# | 16#3043# | 16#3045# | 16#3047# | 16#3049# | 16#3063#
         | 16#3083# | 16#3085# | 16#3087# | 16#308E# | 16#3095# | 16#3096#
         | 16#309D# | 16#309E#
         | 16#30A1# | 16#30A3# | 16#30A5# | 16#30A7# | 16#30A9# | 16#30C3#
         | 16#30E3# | 16#30E5# | 16#30E7# | 16#30EE# | 16#30F5# | 16#30F6#
         | 16#30FB# | 16#30FC# | 16#30FD# | 16#30FE#
         | 16#FF01# | 16#FF05# | 16#FF09# | 16#FF0C# | 16#FF0E# | 16#FF1A#
         | 16#FF1B# | 16#FF1F# | 16#FF3D# | 16#FF5D# | 16#FF60# | 16#FF61#
         | 16#FF63# | 16#FF64#);

   --  Opening punctuation: a line does not end with one.
   function No_Break_After (C : Natural) return Boolean is
     (C in Character'Pos ('(') | Character'Pos ('[') | Character'Pos ('{')
         | 16#2018# | 16#201C#                          --  opening quotes
         | 16#3008# | 16#300A# | 16#300C# | 16#300E# | 16#3010# | 16#3014#
         | 16#3016# | 16#3018# | 16#301A# | 16#301D#
         | 16#FF08# | 16#FF3B# | 16#FF5B# | 16#FF5F# | 16#FF62#);

   --  A hyphen or a dash a line may break after, but not before.
   subtype Dash is Natural
     with Static_Predicate => Dash in Character'Pos ('-') | Soft_Hyphen | 16#2010# | 16#2012# | 16#2013#;

   --  A line may break between C and After, Before ahead of them, 0 for
   --  none: UAX #14 classes HY and BA, as browsers tailor them. A sign
   --  stays with its number, a path with its slash, a quote with the
   --  dash before it, but a straight one after a hyphen. A soft hyphen
   --  may start the word.
   function Breaks_After_Dash (Before, C, After : Natural) return Boolean is
     (C in Dash
      and then After not in Dash | Character'Pos ('/') | Character'Pos ('$')
                          | 16#AB# | 16#BB# | 16#2018# | 16#201C#
                          | 16#0300# .. 16#036F# | 16#2060#    --  combining marks, WJ
      and then (if C /= Character'Pos ('-')
                then (Before /= 0 or else C = Soft_Hyphen)
                     and then After not in Character'Pos ('"') | Character'Pos (''')
                elsif After in Character'Pos ('0') .. Character'Pos ('9')
                then Before in Character'Pos ('0') .. Character'Pos ('9')
                             | Character'Pos ('A') .. Character'Pos ('Z')
                             | Character'Pos ('a') .. Character'Pos ('z')));

   function Next_Break (Text : String; From : Positive) return Natural is
      Before          : Natural := 0;
      Code, Next_Code : Natural;
      Last, Next_Last : Positive;
   begin
      if From > Text'Last then
         return 0;
      end if;
      Decode (Text, From, Code, Last);
      while Last < Text'Last loop
         pragma Loop_Invariant (Last >= From);
         pragma Loop_Variant (Increases => Last);
         Decode (Text, Last + 1, Next_Code, Next_Last);
         if (Is_Ideographic (Code) or else Is_Ideographic (Next_Code)
             or else Breaks_After_Dash (Before, Code, Next_Code))
           and then not No_Break_Before (Next_Code)
           and then not No_Break_After (Code)
         then
            return Last;
         end if;
         Before := Code;
         Code := Next_Code;
         Last := Next_Last;
      end loop;
      return 0;
   end Next_Break;

   function Glues_Atomic (Text : String; Before : Boolean) return Boolean is
      I    : Integer := (if Before then Text'Last else Text'First);
      Code : Natural;
      Last : Positive;
   begin
      if Text'Length = 0 then
         return False;
      end if;
      if Before then
         I := UTF8.Character_Start (Text, I);
      end if;
      Decode (Text, I, Code, Last);
      return Code in 16#034F# | 16#035C# .. 16#0362# | 16#0F08# | 16#0F0C# | 16#0F12#
                   | 16#0FD9# .. 16#0FDA# | 16#180E# | 16#2007# | 16#2011# | 16#202F#  --  GL
                   | 16#2060# | 16#FEFF#                                                 --  WJ
                   | 16#200D#;                                                           --  ZWJ
   end Glues_Atomic;

   function Has_Break (Text : String) return Boolean is
     ((for some I in Text'Range =>
         Text (I) = '-' or else Character'Pos (Text (I)) >= 16#E2#
         or else (Character'Pos (Text (I)) = Soft_Hyphen and then I > Text'First
                  and then Character'Pos (Text (I - 1)) = 16#C2#))
      and then Next_Break (Text, Text'First) /= 0);

end Adi.Line_Breaks;
