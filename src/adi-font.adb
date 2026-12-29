--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Indefinite_Ordered_Maps;
with Ada.Containers.Indefinite_Ordered_Sets;
with Ada.Containers.Ordered_Maps;
with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Adi.Assets;
with Adi.Bidi;
with Adi.Build_Target;
with Adi.C_Text;
with Adi.Layout_Util;
with Adi.Build_Profile;
with Adi.Log;
with Adi.SDL;
with Adi.SDL.TTF.TextEngine;
with Adi.SDL.IO;            use Adi.SDL.IO;
with Adi.UTF8;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings;  use Interfaces.C.Strings;

package body Adi.Font is
   use type System.Address;
   use type Adi.Assets.Asset_Mode;

   Debug_Font_Loading : constant Boolean := False;

   procedure Log (Msg : String) is
   begin
      if Debug_Font_Loading then
         Adi.Log.Debug ("[Adi.Font] " & Msg);
      end if;
   end Log;

   package Path_Vector is new Ada.Containers.Vectors (Positive, Unbounded_String);
   package Nat_Vector  is new Ada.Containers.Vectors (Positive, Natural);

   Family_Registry    : Path_Vector.Vector;
   Family_Generation  : Nat_Vector.Vector;

   --  Name → Font_Handle registry (keys lowercased)
   package Name_Maps is new Ada.Containers.Indefinite_Ordered_Maps
     (Key_Type     => String,
      Element_Type => Font_Handle);

   Name_Registry : Name_Maps.Map;

   --  Negative cache: lowercased names that were searched and not found.
   --  Prevents repeated filesystem scans for the same missing name.
   package Name_Sets is new Ada.Containers.Indefinite_Ordered_Sets (String);
   Name_Miss_Cache : Name_Sets.Set;
   --  The cache holds Max_Missed_Families: a new miss is not remembered.
   Missed_Full : Boolean := False;

   -------------------------------------------------
   --  TTF metadata helpers
   -------------------------------------------------

   function TTF_Weight_To_Ada (W : int) return Font_Weight_Value is
   begin
      if W <= 150 then return Weight_Thin;
      elsif W <= 250 then return Weight_Extra_Light;
      elsif W <= 350 then return Weight_Light;
      elsif W <= 450 then return Weight_Normal;
      elsif W <= 550 then return Weight_Medium;
      elsif W <= 650 then return Weight_Semi_Bold;
      elsif W <= 750 then return Weight_Bold;
      elsif W <= 850 then return Weight_Extra_Bold;
      else return Weight_Black;
      end if;
   end TTF_Weight_To_Ada;

   function Contains_Substring (Haystack, Needle : String) return Boolean is
   begin
      if Needle'Length > Haystack'Length then
         return False;
      end if;
      for I in Haystack'First .. Haystack'Last - Needle'Length + 1 loop
         if Haystack (I .. I + Needle'Length - 1) = Needle then
            return True;
         end if;
      end loop;
      return False;
   end Contains_Substring;

   function TTF_Style_Name_To_Ada (Style_Name : String) return Font_Style_Value is
      Lower : constant String := Ada.Characters.Handling.To_Lower (Style_Name);
   begin
      if Contains_Substring (Lower, "italic") then
         return Style_Italic;
      elsif Contains_Substring (Lower, "oblique") then
         return Style_Oblique;
      else
         return Style_Normal;
      end if;
   end TTF_Style_Name_To_Ada;

   type Variant_Key is record
      Handle : Font_Handle;
      Weight : Font_Weight_Value;
      Style  : Font_Style_Value;
   end record;

   function "<" (L, R : Variant_Key) return Boolean is
   begin
      if L.Handle /= R.Handle then
         return L.Handle < R.Handle;
      end if;
      if L.Weight /= R.Weight then
         return Font_Weight_Value'Pos (L.Weight) < Font_Weight_Value'Pos (R.Weight);
      end if;
      return Font_Style_Value'Pos (L.Style) < Font_Style_Value'Pos (R.Style);
   end "<";

   package Variant_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type     => Variant_Key,
      Element_Type => Unbounded_String);

   Variant_Registry : Variant_Maps.Map;

   --  Memory-based font variants: same key as Variant_Maps but stores
   --  a pointer to the in-memory font data rather than a file path.
   type Memory_Font_Entry is record
      Addr   : System.Address := System.Null_Address;
      Length : Storage_Count := 0;
   end record;

   package Memory_Font_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type     => Variant_Key,
      Element_Type => Memory_Font_Entry);

   Memory_Variants : Memory_Font_Maps.Map;

   type Sized_Font_Key is record
      Attrs      : Font_Attributes;
      Size_Q     : Natural := 0;
      Generation : Natural := 0;
   end record;

   function "<" (L, R : Sized_Font_Key) return Boolean is
   begin
      if L.Attrs.Family /= R.Attrs.Family then
         return L.Attrs.Family < R.Attrs.Family;
      end if;
      if L.Size_Q /= R.Size_Q then
         return L.Size_Q < R.Size_Q;
      end if;
      if L.Attrs.Weight /= R.Attrs.Weight then
         return Font_Weight_Value'Pos (L.Attrs.Weight) < Font_Weight_Value'Pos (R.Attrs.Weight);
      end if;
      if L.Attrs.Style /= R.Attrs.Style then
         return Font_Style_Value'Pos (L.Attrs.Style) < Font_Style_Value'Pos (R.Attrs.Style);
      end if;
      if L.Attrs.Decoration /= R.Attrs.Decoration then
         return Text_Decoration_Value'Pos (L.Attrs.Decoration) < Text_Decoration_Value'Pos (R.Attrs.Decoration);
      end if;
      if L.Attrs.Line_Skip /= R.Attrs.Line_Skip then
         return L.Attrs.Line_Skip < R.Attrs.Line_Skip;
      end if;
      if L.Attrs.Wrap_Align /= R.Attrs.Wrap_Align then
         return Wrap_Alignment'Pos (L.Attrs.Wrap_Align)
                  < Wrap_Alignment'Pos (R.Attrs.Wrap_Align);
      end if;
      return L.Generation < R.Generation;
   end "<";

   --  Compared only as a difference, so the wrap costs nothing.
   type Frame_Serial is mod 2 ** 32;

   --  The order a face was opened in, which settles a tie between two
   --  last used in the same frame. Wide enough that it never wraps, so
   --  the order it imposes is total.
   type Open_Serial is range 0 .. 2 ** 62;

   package Key_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Sized_Font_Key);

   type Face_Record is record
      Font      : TTF_Font_Access := null;
      --  For a coverage face, the faces holding it as a fallback.
      Pins      : Natural := 0;
      Last_Used : Frame_Serial := 0;
      Serial    : Open_Serial := 0;
      --  Read on the first Metrics call.
      Measured  : Font_Metrics;
      --  Cover has attached its fallbacks, for the font environment
      --  Covered_At; see Cover.
      Covered    : Boolean := False;
      Covered_At : Font_Generation := 0;
      --  The coverage faces Cover attached, open while this holds them.
      Fallbacks  : Key_Vectors.Vector;
   end record;

   package Sized_Font_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type     => Sized_Font_Key,
      Element_Type => Face_Record);

   Sized_Cache : Sized_Font_Maps.Map;

   --  Faces opened to be fallbacks, by the key a face of theirs would
   --  have. One closes once no face holds it.
   Coverage_Faces : Sized_Font_Maps.Map;

   --  Each font's natural line skip, read once: TTF_SetFontLineSkip later
   --  overwrites what TTF_GetFontLineSkip answers. Keyed by pointer address.
   function Font_Addr_Lt (L, R : TTF_Font_Access) return Boolean is
     (System.Storage_Elements.To_Integer (L.all'Address) <
      System.Storage_Elements.To_Integer (R.all'Address));

   package Font_Skip_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type     => TTF_Font_Access,
      Element_Type => Pixel_Type,
      "<"          => Font_Addr_Lt);

   Natural_Skip_Cache : Font_Skip_Maps.Map;

   --  A face by the pointer callers hold, so a pin can be taken against
   --  the only name a holder has for it.
   package Face_Index_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type     => TTF_Font_Access,
      Element_Type => Sized_Font_Key,
      "<"          => Font_Addr_Lt);

   Face_Index : Face_Index_Maps.Map;

   --  Measured resident growth per open face, glyph cache included; see
   --  docs/architecture.md, "Sized-face budget".
   Face_Charge : constant Byte_Count := 144 * 1024;

   Face_Limit  : Byte_Count := Default_Face_Budget;
   Frame_Now   : Frame_Serial := 0;
   Next_Serial : Open_Serial := 0;
   Evictions   : Event_Count := 0;

   Default_Fallback_Handle : Font_Handle := Null_Font;
   Fallback_Found : Boolean := False;

   --  Named (not anonymous) so the string-table allocators below have
   --  an explicit designated type.
   type Font_Path_Ref is access constant String;

   Linux_Fallback_Paths : constant array (Positive range 1 .. 4) of Font_Path_Ref :=
     [1 => new String'("/usr/share/fonts"),
      2 => new String'("/usr/local/share/fonts"),
      3 => new String'("/usr/share/fonts/truetype"),
      4 => new String'("/system/fonts")];  --  Android

   --  macOS bundles UI fonts (Helvetica, Menlo, …) under /System/Library/Fonts,
   --  bundled-but-not-system fonts (Arial, Courier New, Georgia, …) under its
   --  Supplemental/ subdirectory (covered by Scan_Dir's recursion), admin-
   --  installed fonts under /Library/Fonts, and per-user fonts under
   --  $HOME/Library/Fonts (resolved at runtime in Search_System_Font).
   macOS_Fallback_Paths : constant array (Positive range 1 .. 2) of Font_Path_Ref :=
     [1 => new String'("/System/Library/Fonts"),
      2 => new String'("/Library/Fonts")];

   Windows_Fallback_Paths : constant array (Positive range 1 .. 2) of Font_Path_Ref :=
     [1 => new String'("C:\Windows\Fonts"),
      2 => new String'("C:\WINNT\Fonts")];

   type Fallback_Font_Entry is record
      File_Prefix : Font_Path_Ref;
      Family_Name : Font_Path_Ref;  --  lowercased expected TTF family name
   end record;

   --  Roboto is Android's, last here and below, as Droid Sans Mono is.
   Linux_Fallback_Fonts : constant array (Positive range 1 .. 3) of Fallback_Font_Entry :=
     [1 => (File_Prefix => new String'("DejaVuSans"),
            Family_Name => new String'("dejavu sans")),
      2 => (File_Prefix => new String'("NotoSans"),
            Family_Name => new String'("noto sans")),
      3 => (File_Prefix => new String'("Roboto"),
            Family_Name => new String'("roboto"))];

   --  macOS UI fonts. Helvetica and HelveticaNeue ship on every install;
   --  Arial is in /System/Library/Fonts/Supplemental on consumer macOS.
   --  (SFNS.ttf reports its family as "System Font", not stable enough to
   --  match against.)
   macOS_Fallback_Fonts : constant array (Positive range 1 .. 3) of Fallback_Font_Entry :=
     [1 => (File_Prefix => new String'("Helvetica"),
            Family_Name => new String'("helvetica")),
      2 => (File_Prefix => new String'("HelveticaNeue"),
            Family_Name => new String'("helvetica neue")),
      3 => (File_Prefix => new String'("Arial"),
            Family_Name => new String'("arial"))];

   Windows_Fallback_Fonts : constant array (Positive range 1 .. 2) of Fallback_Font_Entry :=
     [1 => (File_Prefix => new String'("segoeui"),
            Family_Name => new String'("segoe ui")),
      2 => (File_Prefix => new String'("arial"),
            Family_Name => new String'("arial"))];

   ---------------------------------------------------------------------------
   --  CSS generic families.
   --
   --  Aliases the language defines rather than names of anything on disk,
   --  so they resolve whichever mode the CSS resolver is in: an app that
   --  has not opened system font lookup to arbitrary names still gets
   --  "monospace" to mean a monospace face. First candidate present wins.
   --
   --  Several of the thirteen describe a face a platform keeps only one
   --  of, and those share the list that already names it. The rest --
   --  math, emoji and fangsong especially -- describe faces an install
   --  often omits; each carries a real list so a present one is found,
   --  and a generic that reaches none of its candidates resolves to
   --  nothing, which leaves the default face to answer.
   ---------------------------------------------------------------------------

   --  CSS Fonts 4 §2.1.1, in the order it lists them.
   type Generic_Family is
     (Generic_Serif,    Generic_Sans,      Generic_Mono,
      Generic_Cursive,  Generic_Fantasy,   Generic_System_UI,
      Generic_UI_Serif, Generic_UI_Sans,   Generic_UI_Mono,
      Generic_UI_Round, Generic_Math,      Generic_Emoji,
      Generic_Fangsong);

   Generic_Names : constant array (Generic_Family) of Font_Path_Ref :=
     [Generic_Serif     => new String'("serif"),
      Generic_Sans      => new String'("sans-serif"),
      Generic_Mono      => new String'("monospace"),
      Generic_Cursive   => new String'("cursive"),
      Generic_Fantasy   => new String'("fantasy"),
      Generic_System_UI => new String'("system-ui"),
      Generic_UI_Serif  => new String'("ui-serif"),
      Generic_UI_Sans   => new String'("ui-sans-serif"),
      Generic_UI_Mono   => new String'("ui-monospace"),
      Generic_UI_Round  => new String'("ui-rounded"),
      Generic_Math      => new String'("math"),
      Generic_Emoji     => new String'("emoji"),
      Generic_Fangsong  => new String'("fangsong")];

   type Fallback_Font_List is
     array (Positive range <>) of Fallback_Font_Entry;
   type Fallback_List_Ref is access constant Fallback_Font_List;

   Linux_Sans : aliased constant Fallback_Font_List :=
     [(new String'("DejaVuSans"),      new String'("dejavu sans")),
      (new String'("NotoSans"),        new String'("noto sans")),
      (new String'("LiberationSans"),  new String'("liberation sans")),
      (new String'("Roboto"),          new String'("roboto"))];

   Linux_Serif : aliased constant Fallback_Font_List :=
     [(new String'("DejaVuSerif"),     new String'("dejavu serif")),
      (new String'("NotoSerif"),       new String'("noto serif")),
      (new String'("LiberationSerif"), new String'("liberation serif"))];

   Linux_Mono : aliased constant Fallback_Font_List :=
     [(new String'("DejaVuSansMono"),  new String'("dejavu sans mono")),
      (new String'("NotoSansMono"),    new String'("noto sans mono")),
      (new String'("LiberationMono"),  new String'("liberation mono")),
      (new String'("DroidSansMono"),   new String'("droid sans mono"))];

   --  The desktop UI face ahead of the sans list, in the order
   --  fontconfig's 60-latin.conf prefers it. Distributions differ on
   --  which of the two they ship, and a machine carrying neither still
   --  wants an answer.
   Linux_UI_Sans : aliased constant Fallback_Font_List :=
     [(new String'("AdwaitaSans"),     new String'("adwaita sans")),
      (new String'("Cantarell"),       new String'("cantarell")),
      (new String'("DejaVuSans"),      new String'("dejavu sans")),
      (new String'("NotoSans"),        new String'("noto sans")),
      (new String'("LiberationSans"),  new String'("liberation sans")),
      (new String'("Roboto"),          new String'("roboto"))];

   --  Z003 is URW's Chancery, which the ghostscript fonts install;
   --  Comic Sans MS arrives with the Microsoft core fonts. fontconfig
   --  names both ends of the same range.
   Linux_Cursive : aliased constant Fallback_Font_List :=
     [(new String'("Z003"),            new String'("z003")),
      (new String'("Comic"),           new String'("comic sans ms"))];

   --  Impact is the display face a distribution is likely to carry,
   --  again through the Microsoft core fonts. The three Adobe faces
   --  fontconfig lists beside it ship with neither, so the table stops
   --  where the odds do.
   Linux_Fantasy : aliased constant Fallback_Font_List :=
     [(new String'("impact"),          new String'("impact"))];

   --  DejaVu's own OpenType MATH face leads, the way DejaVu leads the
   --  lists above; the other two are what fontconfig prefers among the
   --  faces a Linux install actually carries.
   Linux_Math : aliased constant Fallback_Font_List :=
     [(new String'("DejaVuMath"),      new String'("dejavu math tex gyre")),
      (new String'("STIXTwoMath"),     new String'("stix two math")),
      (new String'("latinmodern-math"), new String'("latin modern math"))];

   Linux_Emoji : aliased constant Fallback_Font_List :=
     [(new String'("NotoColorEmoji"),  new String'("noto color emoji")),
      (new String'("NotoEmoji"),       new String'("noto emoji"))];

   --  Fangsong reaches Linux through the Microsoft core fonts or a
   --  Chinese font package, distributions shipping none of their own,
   --  so the default face answering here is the ordinary outcome.
   Linux_Fangsong : aliased constant Fallback_Font_List :=
     [(new String'("simfang"),         new String'("fangsong")),
      (new String'("STFang"),          new String'("stfangsong"))];

   macOS_Sans : aliased constant Fallback_Font_List :=
     [(new String'("HelveticaNeue"),   new String'("helvetica neue")),
      (new String'("Helvetica"),       new String'("helvetica")),
      (new String'("Arial"),           new String'("arial"))];

   macOS_Serif : aliased constant Fallback_Font_List :=
     [(new String'("Times"),           new String'("times new roman")),
      (new String'("Georgia"),         new String'("georgia"))];

   macOS_Mono : aliased constant Fallback_Font_List :=
     [(new String'("Menlo"),           new String'("menlo")),
      (new String'("Monaco"),          new String'("monaco")),
      (new String'("Courier"),         new String'("courier new"))];

   --  New York is Apple's UI serif, beside the San Francisco faces in
   --  /System/Library/Fonts; the supplemental serifs stand behind it.
   macOS_UI_Serif : aliased constant Fallback_Font_List :=
     [(new String'("NewYork"),         new String'("new york")),
      (new String'("Times"),           new String'("times new roman")),
      (new String'("Georgia"),         new String'("georgia"))];

   --  SF Rounded ships as SFNSRounded.ttf. Its sibling SFNS.ttf reports
   --  a family of "System Font", so the family this entry expects is
   --  worth doubting, and macOS_Sans stands behind it entire.
   macOS_UI_Rounded : aliased constant Fallback_Font_List :=
     [(new String'("SFNSRounded"),     new String'("sf pro rounded")),
      (new String'("HelveticaNeue"),   new String'("helvetica neue")),
      (new String'("Helvetica"),       new String'("helvetica")),
      (new String'("Arial"),           new String'("arial"))];

   macOS_Cursive : aliased constant Fallback_Font_List :=
     [(new String'("Apple Chancery"),  new String'("apple chancery")),
      (new String'("Zapfino"),         new String'("zapfino"))];

   macOS_Fantasy : aliased constant Fallback_Font_List :=
     [(new String'("Papyrus"),         new String'("papyrus")),
      (new String'("Impact"),          new String'("impact"))];

   macOS_Math : aliased constant Fallback_Font_List :=
     [(new String'("STIXTwoMath"),     new String'("stix two math")),
      (new String'("STIXGeneral"),     new String'("stixgeneral"))];

   macOS_Emoji : aliased constant Fallback_Font_List :=
     [(new String'("Apple Color Emoji"),
       new String'("apple color emoji"))];

   --  macOS keeps STFangsong inside a collection whose first face is
   --  another family, and a scan reads a collection's first face, so a
   --  stock install has nothing here for a scan to reach. The generic
   --  resolves to nothing and the default face answers, which is what
   --  the platform gives us.
   macOS_Fangsong : aliased constant Fallback_Font_List := [];

   Windows_Sans : aliased constant Fallback_Font_List :=
     [(new String'("segoeui"),         new String'("segoe ui")),
      (new String'("arial"),           new String'("arial"))];

   Windows_Serif : aliased constant Fallback_Font_List :=
     [(new String'("times"),           new String'("times new roman")),
      (new String'("georgia"),         new String'("georgia"))];

   Windows_Mono : aliased constant Fallback_Font_List :=
     [(new String'("consola"),         new String'("consolas")),
      (new String'("cour"),            new String'("courier new"))];

   Windows_Cursive : aliased constant Fallback_Font_List :=
     [(new String'("comic"),           new String'("comic sans ms")),
      (new String'("segoesc"),         new String'("segoe script"))];

   Windows_Fantasy : aliased constant Fallback_Font_List :=
     [(new String'("impact"),          new String'("impact"))];

   --  Windows keeps Cambria Math inside cambria.ttc behind face 0
   --  "Cambria", and a scan reads a collection's first face, so a stock
   --  install answers here with the default face. These two reach a
   --  machine whose owner installed them, which is who asks for math.
   Windows_Math : aliased constant Fallback_Font_List :=
     [(new String'("STIXTwoMath"),     new String'("stix two math")),
      (new String'("latinmodern-math"), new String'("latin modern math"))];

   Windows_Emoji : aliased constant Fallback_Font_List :=
     [(new String'("seguiemj"),        new String'("segoe ui emoji"))];

   Windows_Fangsong : aliased constant Fallback_Font_List :=
     [(new String'("simfang"),         new String'("fangsong"))];

   type Generic_Table is array (Generic_Family) of Fallback_List_Ref;

   --  A generic a platform draws from a face it already names points at
   --  that list rather than repeating it. Linux settles system-ui on
   --  the desktop UI faces, which ui-rounded shares for want of a
   --  rounded one of its own.
   Linux_Generics : constant Generic_Table :=
     [Generic_Serif     => Linux_Serif'Access,
      Generic_Sans      => Linux_Sans'Access,
      Generic_Mono      => Linux_Mono'Access,
      Generic_Cursive   => Linux_Cursive'Access,
      Generic_Fantasy   => Linux_Fantasy'Access,
      Generic_System_UI => Linux_UI_Sans'Access,
      Generic_UI_Serif  => Linux_Serif'Access,
      Generic_UI_Sans   => Linux_UI_Sans'Access,
      Generic_UI_Mono   => Linux_Mono'Access,
      Generic_UI_Round  => Linux_UI_Sans'Access,
      Generic_Math      => Linux_Math'Access,
      Generic_Emoji     => Linux_Emoji'Access,
      Generic_Fangsong  => Linux_Fangsong'Access];

   --  SFNS.ttf reports a family of "System Font", leaving the San
   --  Francisco text face with no name to match, so system-ui takes the
   --  sans list -- Helvetica Neue, which is what the platform reaches
   --  for anyway. New York and SF Rounded do carry families of their
   --  own and get lists of their own.
   macOS_Generics : constant Generic_Table :=
     [Generic_Serif     => macOS_Serif'Access,
      Generic_Sans      => macOS_Sans'Access,
      Generic_Mono      => macOS_Mono'Access,
      Generic_Cursive   => macOS_Cursive'Access,
      Generic_Fantasy   => macOS_Fantasy'Access,
      Generic_System_UI => macOS_Sans'Access,
      Generic_UI_Serif  => macOS_UI_Serif'Access,
      Generic_UI_Sans   => macOS_Sans'Access,
      Generic_UI_Mono   => macOS_Mono'Access,
      Generic_UI_Round  => macOS_UI_Rounded'Access,
      Generic_Math      => macOS_Math'Access,
      Generic_Emoji     => macOS_Emoji'Access,
      Generic_Fangsong  => macOS_Fangsong'Access];

   --  Segoe UI already heads the sans list and Consolas the mono one,
   --  both of them the UI faces, so the ui- names share those lists.
   Windows_Generics : constant Generic_Table :=
     [Generic_Serif     => Windows_Serif'Access,
      Generic_Sans      => Windows_Sans'Access,
      Generic_Mono      => Windows_Mono'Access,
      Generic_Cursive   => Windows_Cursive'Access,
      Generic_Fantasy   => Windows_Fantasy'Access,
      Generic_System_UI => Windows_Sans'Access,
      Generic_UI_Serif  => Windows_Serif'Access,
      Generic_UI_Sans   => Windows_Sans'Access,
      Generic_UI_Mono   => Windows_Mono'Access,
      Generic_UI_Round  => Windows_Sans'Access,
      Generic_Math      => Windows_Math'Access,
      Generic_Emoji     => Windows_Emoji'Access,
      Generic_Fangsong  => Windows_Fangsong'Access];

   function Generic_Candidates (G : Generic_Family) return Fallback_List_Ref
   is (case Adi.Build_Target.Platform is
          when Adi.Build_Target.Linux   => Linux_Generics (G),
          when Adi.Build_Target.macOS   => macOS_Generics (G),
          when Adi.Build_Target.Windows => Windows_Generics (G));

   --  Resolved once and kept. Nothing here runs at elaboration: a program
   --  that never asks for a generic never scans for one.
   Generic_Cache : array (Generic_Family) of Font_Handle :=
     [others => Null_Font];

   function Generic_Of (Key : String; G : out Generic_Family) return Boolean
   is
   begin
      for Candidate in Generic_Family loop
         if Key = Generic_Names (Candidate).all then
            G := Candidate;
            return True;
         end if;
      end loop;
      G := Generic_Sans;
      return False;
   end Generic_Of;

   function Is_Valid_Handle (Handle : Font_Handle) return Boolean is
   begin
      return Handle /= Null_Font
        and then Positive (Handle) <= Positive (Family_Registry.Length);
   end Is_Valid_Handle;

   function Canonical_Handle (Handle : Font_Handle) return Font_Handle is
   begin
      if Is_Valid_Handle (Handle) then
         return Handle;
      end if;
      return Null_Font;
   end Canonical_Handle;

   function Path_Separator (Path : String) return String is
   begin
      for C of Path loop
         if C = '\' then
            return "\";
         end if;
      end loop;
      return "/";
   end Path_Separator;

   function Load_Internal (Path : String; Override_Name : String) return Font_Handle;

   ---------------------------------------------------------------------------
   --  System font scanning — shared infrastructure for Find and Find_Fallback
   ---------------------------------------------------------------------------

   function Has_Font_Extension (Name : String) return Boolean is
      Len : constant Natural := Name'Length;
   begin
      if Len < 4 then
         return False;
      end if;
      declare
         Ext : constant String :=
           Ada.Characters.Handling.To_Lower (Name (Name'Last - 3 .. Name'Last));
      begin
         return Ext = ".ttf" or else Ext = ".otf" or else Ext = ".ttc";
      end;
   end Has_Font_Extension;

   function Derive_File_Prefix (Family_Name : String) return String is
      Result : String (1 .. Family_Name'Length);
      Len    : Natural := 0;
   begin
      for C of Family_Name loop
         if C /= ' ' then
            Len := Len + 1;
            Result (Len) := C;
         end if;
      end loop;
      return Result (1 .. Len);
   end Derive_File_Prefix;

   type Scan_Candidate is record
      Path   : Unbounded_String;
      Score  : Natural := 0;
   end record;
   type Scan_Candidate_Array is array (1 .. 64) of Scan_Candidate;

   type Scan_State is record
      Candidates : Scan_Candidate_Array;
      Count      : Natural := 0;
   end record;

   --  A font file of the system font directories, in the order they are
   --  walked: each directory's files, then its subdirectories, depth
   --  first. Its family, weight and style are read the first time a
   --  search's stem matches its name and it opens, and kept: Read says
   --  whether that is done, a file that does not open being tried again
   --  by later searches up to Max_Font_Open_Tries times in all; Opened
   --  whether it opened, Family is lower case, Score its distance from a
   --  regular face.
   type Indexed_Font is record
      Path       : Unbounded_String;
      Lower_Name : Unbounded_String;
      Read       : Boolean := False;
      Tries      : Natural := 0;
      Opened     : Boolean := False;
      Family     : Unbounded_String;
      Score      : Natural := 0;
   end record;

   package Indexed_Font_Vectors is new Ada.Containers.Vectors
     (Positive, Indexed_Font);
   package Entry_Vectors is new Ada.Containers.Vectors (Positive, Positive);

   --  The index, made on the first search and kept until
   --  Rescan_System_Fonts, and its entries by name, then walk order.
   Font_Index    : Indexed_Font_Vectors.Vector;
   By_Name       : Entry_Vectors.Vector;
   Index_Made    : Boolean := False;
   Files_Dropped : Boolean := False;

   function Name_Before (L, R : Positive) return Boolean is
     (Font_Index (L).Lower_Name < Font_Index (R).Lower_Name
      or else (Font_Index (L).Lower_Name = Font_Index (R).Lower_Name
               and then L < R));

   package Sort_By_Name is new Entry_Vectors.Generic_Sorting (Name_Before);
   package Sort_By_Walk is new Entry_Vectors.Generic_Sorting;

   procedure Index_Dir (Dir : String) is
      use Ada.Directories;
      Search  : Search_Type;
      Dir_Ent : Directory_Entry_Type;
      Sep     : constant String := Path_Separator (Dir);
   begin
      if not Exists (Dir) then
         return;
      end if;

      Start_Search
        (Search,
         Directory => Dir,
         Pattern   => "",
         Filter    => [Ordinary_File => True, others => False]);

      while More_Entries (Search) loop
         Get_Next_Entry (Search, Dir_Ent);
         declare
            SN : constant String := Simple_Name (Dir_Ent);
         begin
            if Has_Font_Extension (SN) then
               if Natural (Font_Index.Length) < Max_System_Font_Files then
                  Font_Index.Append
                    (Indexed_Font'(Path       => To_Unbounded_String (Dir & Sep & SN),
                      Lower_Name => To_Unbounded_String
                                      (Ada.Characters.Handling.To_Lower (SN)),
                      others     => <>));
               else
                  Files_Dropped := True;
               end if;
            end if;
         end;
      end loop;

      End_Search (Search);

      declare
         Sub_Search  : Search_Type;
         Sub_Dir_Ent : Directory_Entry_Type;
      begin
         Start_Search
           (Sub_Search,
            Directory => Dir,
            Pattern   => "",
            Filter    => [Ada.Directories.Directory => True, others => False]);

         while More_Entries (Sub_Search) loop
            Get_Next_Entry (Sub_Search, Sub_Dir_Ent);
            declare
               Sub_Name : constant String := Simple_Name (Sub_Dir_Ent);
            begin
               if Sub_Name /= "." and then Sub_Name /= ".." then
                  Index_Dir (Dir & Sep & Sub_Name);
               end if;
            end;
         end loop;

         End_Search (Sub_Search);
      end;
   end Index_Dir;

   procedure Make_Index is
   begin
      if Index_Made then
         return;
      end if;
      Index_Made := True;
      case Adi.Build_Target.Platform is
         when Adi.Build_Target.Windows =>
            for Dir of Windows_Fallback_Paths loop
               Index_Dir (Dir.all);
            end loop;
         when Adi.Build_Target.macOS =>
            for Dir of macOS_Fallback_Paths loop
               Index_Dir (Dir.all);
            end loop;
            declare
               Home : constant String :=
                 Ada.Environment_Variables.Value ("HOME", "");
            begin
               if Home'Length > 0 then
                  Index_Dir (Home & "/Library/Fonts");
               end if;
            end;
         when Adi.Build_Target.Linux =>
            for Dir of Linux_Fallback_Paths loop
               Index_Dir (Dir.all);
            end loop;
      end case;
      if Adi.Build_Profile.Is_Development and then Files_Dropped then
         Adi.Log.Warning
           ("font directories hold more than" & Natural'Image (Max_System_Font_Files)
            & " font files; the rest are not searched");
      end if;
      for I in 1 .. Natural (Font_Index.Length) loop
         By_Name.Append (I);
      end loop;
      Sort_By_Name.Sort (By_Name);
      if Debug_Font_Loading then
         Log ("system font index: " & Natural'Image (Natural (Font_Index.Length)) & " files");
      end if;
   end Make_Index;

   --  Entry I's family, weight and style, read once it opens.
   procedure Read_Entry (I : Positive) is
      E      : Indexed_Font renames Font_Index.Reference (I);
      C_Path : chars_ptr;
      F      : TTF_Font_Access;
   begin
      if E.Read then
         return;
      end if;
      E.Tries := E.Tries + 1;
      C_Path := New_String (To_String (E.Path));
      F := TTF_OpenFont (C_Path, Default_Font_Size_Px);
      Free (C_Path);
      if F = null then
         E.Read := E.Tries >= Max_Font_Open_Tries;
         return;
      end if;
      E.Read := True;
      declare
         Fam_Ptr   : constant chars_ptr := TTF_GetFontFamilyName (F);
         W         : constant int := TTF_GetFontWeight (F);
         Style_Ptr : constant chars_ptr := TTF_GetFontStyleName (F);
         St        : constant Font_Style_Value :=
           (if Style_Ptr /= Null_Ptr
            then TTF_Style_Name_To_Ada (Value (Style_Ptr))
            else Style_Normal);
      begin
         E.Opened := True;
         E.Family := To_Unbounded_String
           (if Fam_Ptr /= Null_Ptr
            then Ada.Characters.Handling.To_Lower (Value (Fam_Ptr))
            else "");
         E.Score := Natural (abs (W - 400))
           + (if St /= Style_Normal then 1000 else 0);
      end;
      TTF_CloseFont (F);
   end Read_Entry;

   --  Returns the base (most-regular) face's handle, or Null_Font if nothing matched.
   function Load_Scanned (State : in out Scan_State) return Font_Handle is
   begin
      if State.Count = 0 then
         return Null_Font;
      end if;

      for I in 1 .. State.Count - 1 loop
         declare
            Min_J : Natural := I;
         begin
            for J in I + 1 .. State.Count loop
               if State.Candidates (J).Score < State.Candidates (Min_J).Score then
                  Min_J := J;
               end if;
            end loop;
            if Min_J /= I then
               declare
                  Tmp : constant Scan_Candidate := State.Candidates (I);
               begin
                  State.Candidates (I) := State.Candidates (Min_J);
                  State.Candidates (Min_J) := Tmp;
               end;
            end if;
         end;
      end loop;

      declare
         H : constant Font_Handle :=
           Load_Internal (To_String (State.Candidates (1).Path), "");
      begin
         if H /= Null_Font then
            if Debug_Font_Loading then
               Log ("system font loaded: " & To_String (State.Candidates (1).Path));
            end if;

            --  Load remaining as variants (auto-merge by family name)
            for I in 2 .. State.Count loop
               declare
                  Ignore : Font_Handle;
               begin
                  Ignore := Load_Internal (To_String (State.Candidates (I).Path), "");
               end;
            end loop;
         end if;
         return H;
      end;
   end Load_Scanned;

   --  File_Prefix filters filenames, case-insensitively; the lowercased
   --  Family_Name in the TTF metadata is what matches. The first
   --  candidates in walk order are taken. Null_Font when nothing matched.
   function Search_System_Font
     (Family_Name : String;
      File_Prefix : String) return Font_Handle
   is
      Prefix : constant String := Ada.Characters.Handling.To_Lower (File_Prefix);
      State  : Scan_State;
      Found  : Entry_Vectors.Vector;
      Low    : Positive := 1;
      High   : Natural;
   begin
      Make_Index;
      High := Natural (By_Name.Length);
      --  The first name not below Prefix: those starting with it follow.
      while Low <= High loop
         declare
            Mid : constant Positive := (Low + High) / 2;
         begin
            if Font_Index (By_Name (Mid)).Lower_Name < Prefix then
               Low := Mid + 1;
            else
               High := Mid - 1;
            end if;
         end;
      end loop;
      for K in Low .. Natural (By_Name.Length) loop
         declare
            Name : Unbounded_String renames Font_Index (By_Name (K)).Lower_Name;
         begin
            exit when Length (Name) < Prefix'Length
              or else Slice (Name, 1, Prefix'Length) /= Prefix;
            Found.Append (By_Name (K));
         end;
      end loop;
      Sort_By_Walk.Sort (Found);
      for I of Found loop
         exit when State.Count = State.Candidates'Last;
         Read_Entry (I);
         if Font_Index (I).Opened and then Font_Index (I).Family = Family_Name then
            State.Count := State.Count + 1;
            State.Candidates (State.Count) :=
              (Path => Font_Index (I).Path, Score => Font_Index (I).Score);
         end if;
      end loop;
      return Load_Scanned (State);
   end Search_System_Font;


   function System_Font_Files return Natural is (Natural (Font_Index.Length));

   function System_Font_Files_Read return Natural is
      Count : Natural := 0;
   begin
      for E of Font_Index loop
         if E.Opened then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end System_Font_Files_Read;

   ---------------------------------------------------------------------------
   --  Find_Fallback — locate a default system font
   ---------------------------------------------------------------------------

   procedure Search_Fallback is
      Pinned : constant String :=
        Ada.Environment_Variables.Value ("ADI_FALLBACK_FONT", "");
   begin
      if Fallback_Found then
         return;
      end if;

      --  Reproducible text measurement across machines, which the system
      --  scan cannot give: each platform ships its own faces, and glyph
      --  advances and line height differ between them.
      if Pinned'Length > 0 then
         Default_Fallback_Handle := Load (Pinned);
         if Default_Fallback_Handle /= Null_Font then
            Fallback_Found := True;
            return;
         end if;
         --  Fallback_Found stays False so the scan below still runs: a
         --  system face beats none at all. Reported through Adi.Log
         --  rather than the local Log, which is compiled out -- a pin
         --  that failed quietly would present as an unexplained
         --  difference between two machines.
         Adi.Log.Error ("ADI_FALLBACK_FONT unreadable; ignored: " & Pinned);
      end if;

      case Adi.Build_Target.Platform is
         when Adi.Build_Target.Windows =>
            for FE of Windows_Fallback_Fonts loop
               declare
                  H : constant Font_Handle :=
                    Search_System_Font (FE.Family_Name.all, FE.File_Prefix.all);
               begin
                  if H /= Null_Font then
                     Default_Fallback_Handle := H;
                     Fallback_Found := True;
                     return;
                  end if;
               end;
            end loop;
         when Adi.Build_Target.macOS =>
            for FE of macOS_Fallback_Fonts loop
               declare
                  H : constant Font_Handle :=
                    Search_System_Font (FE.Family_Name.all, FE.File_Prefix.all);
               begin
                  if H /= Null_Font then
                     Default_Fallback_Handle := H;
                     Fallback_Found := True;
                     return;
                  end if;
               end;
            end loop;
         when Adi.Build_Target.Linux =>
            for FE of Linux_Fallback_Fonts loop
               declare
                  H : constant Font_Handle :=
                    Search_System_Font (FE.Family_Name.all, FE.File_Prefix.all);
               begin
                  if H /= Null_Font then
                     Default_Fallback_Handle := H;
                     Fallback_Found := True;
                     return;
                  end if;
               end;
            end loop;
      end case;

      if Debug_Font_Loading then
         Log ("ERROR: No fallback font found");
      end if;
      Fallback_Found := True;
   end Search_Fallback;

   --  Reached on every measurement: the environment is read only by the
   --  search.
   procedure Find_Fallback is
   begin
      if not Fallback_Found then
         Search_Fallback;
      end if;
   end Find_Fallback;

   function Get_Path (Handle : Font_Handle) return String is
      H : constant Font_Handle := Canonical_Handle (Handle);
   begin
      if H /= Null_Font then
         return To_String (Family_Registry.Element (Positive (H)));
      end if;

      Find_Fallback;
      if Default_Fallback_Handle /= Null_Font then
         return To_String (Family_Registry.Element (Positive (Default_Fallback_Handle)));
      end if;
      return "";
   end Get_Path;

   ---------------------------------------------------------------------------
   --  Sized-face residency
   ---------------------------------------------------------------------------

   function Faces_Held return Natural is (Natural (Sized_Cache.Length));

   function Face_Bytes_Used return Byte_Count is
     (Byte_Count (Sized_Cache.Length) * Face_Charge);

   function Face_Budget return Byte_Count is (Face_Limit);

   function Face_Evictions return Event_Count is (Evictions);

   --  A face the frame is not using. The distance is modular, so the
   --  serial wrapping does not turn a just-used face into an ancient one.
   function Is_Idle (E : Face_Record) return Boolean is
     (E.Pins = 0 and then Frame_Now - E.Last_Used > 1);

   function Idle_Face_Bytes return Byte_Count is
      Total : Byte_Count := 0;
   begin
      for E of Sized_Cache loop
         if Is_Idle (E) then
            Total := Total + Face_Charge;
         end if;
      end loop;
      return Total;
   end Idle_Face_Bytes;

   --  Each of Held, a coverage face, held once less, and closed once
   --  nothing holds it. The faces that held them have let go of them.
   procedure Release_Fallbacks (Held : Key_Vectors.Vector) is
   begin
      for Key of Held loop
         declare
            Cur : constant Sized_Font_Maps.Cursor := Coverage_Faces.Find (Key);
         begin
            if Sized_Font_Maps.Has_Element (Cur) then
               declare
                  E : Face_Record := Sized_Font_Maps.Element (Cur);
               begin
                  E.Pins := E.Pins - Natural'Min (1, E.Pins);
                  if E.Pins > 0 then
                     Coverage_Faces.Replace_Element (Cur, E);
                  else
                     Natural_Skip_Cache.Exclude (E.Font);
                     Coverage_Faces.Delete (Key);
                     TTF_CloseFont (E.Font);
                  end if;
               end;
            end if;
         end;
      end loop;
   end Release_Fallbacks;

   --  The line-skip cache keys on the pointer and a face opened later
   --  can land on the address this one gives up, so its entry goes
   --  before the close rather than after it.
   procedure Close_Face (Key : Sized_Font_Key) is
      Cur : constant Sized_Font_Maps.Cursor := Sized_Cache.Find (Key);
   begin
      if not Sized_Font_Maps.Has_Element (Cur) then
         return;
      end if;
      declare
         F    : constant TTF_Font_Access := Sized_Font_Maps.Element (Cur).Font;
         Held : constant Key_Vectors.Vector := Sized_Font_Maps.Element (Cur).Fallbacks;
      begin
         Natural_Skip_Cache.Exclude (F);
         Face_Index.Exclude (F);
         Sized_Cache.Delete (Key);
         --  Its fallbacks are let go before they can close.
         TTF_ClearFallbackFonts (F);
         TTF_CloseFont (F);
         Release_Fallbacks (Held);
         if Debug_Font_Loading then
            Log ("close face: family=" & Font_Handle'Image (Key.Attrs.Family)
                 & ", size_q=" & Natural'Image (Key.Size_Q));
         end if;
      end;
   end Close_Face;

   --  Close idle faces, least recently used first, until idle residency
   --  is at or below the budget or nothing idle remains.
   procedure Trim_Idle is
      Idle : Byte_Count := Idle_Face_Bytes;
   begin
      while Idle > Face_Limit loop
         declare
            Found  : Boolean := False;
            Victim : Sized_Font_Key;
            Oldest : Frame_Serial := 0;
            First  : Open_Serial := 0;
         begin
            for Cur in Sized_Cache.Iterate loop
               declare
                  E   : Face_Record renames
                    Sized_Font_Maps.Constant_Reference (Sized_Cache, Cur)
                      .Element.all;
                  Age : constant Frame_Serial := Frame_Now - E.Last_Used;
               begin
                  if Is_Idle (E)
                    and then (not Found
                              or else Age > Oldest
                              or else (Age = Oldest and then E.Serial < First))
                  then
                     Found  := True;
                     Victim := Sized_Font_Maps.Key (Cur);
                     Oldest := Age;
                     First  := E.Serial;
                  end if;
               end;
            end loop;

            exit when not Found;

            Close_Face (Victim);
            Evictions := Evictions + 1;
            Idle := (if Idle > Face_Charge then Idle - Face_Charge else 0);
         end;
      end loop;
   end Trim_Idle;

   procedure Set_Face_Budget (Bytes : Byte_Count) is
   begin
      Face_Limit := Bytes;
      Trim_Idle;
   end Set_Face_Budget;

   procedure Advance_Frame (Frames : Positive := 1) is
   begin
      --  The frame moves first, so what was used two frames ago becomes
      --  idle on this pass.
      Frame_Now := Frame_Now + Frame_Serial (Frames);
      Trim_Idle;
   end Advance_Frame;

   --  The face a caller's pointer names, or no element.
   function Find_Face (Font : TTF_Font_Access) return Sized_Font_Maps.Cursor is
   begin
      if Font = null then
         return Sized_Font_Maps.No_Element;
      end if;
      declare
         Cur : constant Face_Index_Maps.Cursor := Face_Index.Find (Font);
      begin
         if not Face_Index_Maps.Has_Element (Cur) then
            return Sized_Font_Maps.No_Element;
         end if;
         return Sized_Cache.Find (Face_Index_Maps.Element (Cur));
      end;
   end Find_Face;

   procedure Pin_Face (Font : TTF_Font_Access) is
      Cur : constant Sized_Font_Maps.Cursor := Find_Face (Font);
   begin
      if Sized_Font_Maps.Has_Element (Cur) then
         declare
            E : Face_Record renames Sized_Cache.Reference (Cur).Element.all;
         begin
            E.Pins := E.Pins + 1;
            E.Last_Used := Frame_Now;
         end;
      end if;
   end Pin_Face;

   procedure Unpin_Face (Font : TTF_Font_Access) is
      Cur : constant Sized_Font_Maps.Cursor := Find_Face (Font);
   begin
      if Sized_Font_Maps.Has_Element (Cur) then
         declare
            E : Face_Record renames Sized_Cache.Reference (Cur).Element.all;
         begin
            if E.Pins > 0 then
               E.Pins := E.Pins - 1;
            end if;
         end;
      end if;
   end Unpin_Face;

   function Face_Resident (Font : TTF_Font_Access) return Boolean is
     (Sized_Font_Maps.Has_Element (Find_Face (Font)));

   function Face_Pins (Font : TTF_Font_Access) return Natural is
      Cur : constant Sized_Font_Maps.Cursor := Find_Face (Font);
   begin
      if Sized_Font_Maps.Has_Element (Cur) then
         return Sized_Font_Maps.Element (Cur).Pins;
      end if;
      return 0;
   end Face_Pins;

   function Face_Last_Used (Font : TTF_Font_Access) return Natural is
      Cur : constant Sized_Font_Maps.Cursor := Find_Face (Font);
   begin
      if Sized_Font_Maps.Has_Element (Cur) then
         return Natural (Sized_Font_Maps.Element (Cur).Last_Used);
      end if;
      return 0;
   end Face_Last_Used;

   function Has_Natural_Skip (Font : TTF_Font_Access) return Boolean is
     (Font /= null and then Natural_Skip_Cache.Contains (Font));

   function Get_Generation (Handle : Font_Handle) return Natural is
      H : constant Font_Handle := Canonical_Handle (Handle);
   begin
      if H = Null_Font then
         return 0;
      end if;
      return Family_Generation.Element (Positive (H));
   end Get_Generation;

   --  The handle a sized-font key is built from. A null one stands for
   --  whatever Find_Fallback settled on, so naming that handle is what
   --  lets the key follow it: to another face when Set_Default_Font
   --  names one, and to another generation when a variant of the face
   --  in hand arrives. Reaching for the global environment counter here
   --  instead would answer both, and would also answer every unrelated
   --  font load, each one stranding a TTF_Font the cache holds for the
   --  life of the process.
   function Effective_Handle (Handle : Font_Handle) return Font_Handle is
      H : constant Font_Handle := Canonical_Handle (Handle);
   begin
      if H /= Null_Font then
         return H;
      end if;
      Find_Fallback;
      return Default_Fallback_Handle;
   end Effective_Handle;

   Env_Generation : Font_Generation := 0;

   function Environment_Generation return Font_Generation is (Env_Generation);

   procedure Rescan_System_Fonts is
   begin
      Font_Index.Clear;
      By_Name.Clear;
      Index_Made := False;
      Files_Dropped := False;
      Name_Miss_Cache.Clear;
      Missed_Full := False;
      Env_Generation := Env_Generation + 1;
   end Rescan_System_Fonts;

   procedure Bump_Generation (Handle : Font_Handle) is
      H     : constant Font_Handle := Canonical_Handle (Handle);
      Index : Positive;
      Value : Natural;
   begin
      Env_Generation := Env_Generation + 1;

      if H = Null_Font then
         return;
      end if;

      Index := Positive (H);
      Value := Family_Generation.Element (Index);
      Family_Generation.Replace_Element (Index, Value + 1);
   end Bump_Generation;

   --  Sizes are keyed to a half-pixel grid so nearby sizes share one face.
   Size_Quantum : constant := 2.0;  --  steps per pixel (1/2 px grain)

   function Quantize_Size (Size : Float) return Natural is
      --  NaN as 0.
      Clamped : constant Float :=
        (if Size >= 0.0 then Float'Min (Size, Max_Font_Size_Px) else 0.0);
      Q : constant Integer := Integer (Float'Rounding (Clamped * Size_Quantum));
   begin
      if Q < 1 then
         return 1;
      end if;
      return Natural (Q);
   end Quantize_Size;

   function "=" (L, R : Font_Attributes) return Boolean is
   begin
      return L.Family = R.Family
        and then Quantize_Size (L.Size) = Quantize_Size (R.Size)
        and then L.Weight = R.Weight
        and then L.Style = R.Style
        and then L.Decoration = R.Decoration
        and then L.Line_Skip = R.Line_Skip
        and then L.Wrap_Align = R.Wrap_Align;
   end "=";

   function Make_Attributes (Family     : Font_Handle;
                             Size       : Float;
                             Weight     : Font_Weight_Value;
                             Style      : Font_Style_Value;
                             Decoration : Text_Decoration_Value;
                             Line_Skip  : Natural := 0;
                             Wrap_Align : Wrap_Alignment := Wrap_Left)
      return Font_Attributes
   is
      Actual_Size : constant Float :=
        (if Size > 0.0 then Float'Min (Size, Max_Font_Size_Px) else Default_Font_Size_Px);
   begin
      return (Family     => Canonical_Handle (Family),
              Size       => Actual_Size,
              Weight     => Weight,
              Style      => Style,
              Decoration => Decoration,
              Line_Skip  => Line_Skip,
              Wrap_Align => Wrap_Align);
   end Make_Attributes;

   function Wrap_Alignment_For
     (Align     : Text_Align_Value;
      Wraps     : Boolean;
      Direction : Direction_Value := Dir_LTR) return Wrap_Alignment is
   begin
      if not Wraps then
         return Wrap_Left;
      end if;
      case Adi.Bidi.Physical_Align (Align, Direction) is
         when Text_Center => return Wrap_Center;
         when Text_Right  => return Wrap_Right;
         when Text_Left   => return Wrap_Left;
         when Text_Justify | Text_Start | Text_End =>
            return (if Direction = Dir_RTL then Wrap_Right else Wrap_Left);
      end case;
   end Wrap_Alignment_For;

   function Line_Skip_Override
     (Line_Height  : Line_Height_Value;
      Font_Size_Px : Pixel_Type) return Natural is
   begin
      --  `normal` is the font's own spacing, which is what it already has.
      if Line_Height.Kind = LH_Normal then
         return 0;
      end if;
      return Natural
        (Pixel_Type'Max
           (1.0,
            Pixel_Type'Rounding
              (Resolve_Line_Skip_Px (Line_Height, Font_Size_Px, null))));
   end Line_Skip_Override;

   function Decoration_To_Flags (Decoration : Text_Decoration_Value)
      return TTF_FontStyleFlags
   is
      Flags : TTF_FontStyleFlags := TTF_STYLE_NORMAL;
   begin
      case Decoration is
         when Decoration_Underline =>
            Flags := Flags or TTF_STYLE_UNDERLINE;
         when Decoration_Line_Through =>
            Flags := Flags or TTF_STYLE_STRIKETHROUGH;
         when others =>
            null;
      end case;
      return Flags;
   end Decoration_To_Flags;

   function Needs_Bold (Weight : Font_Weight_Value) return Boolean is
   begin
      return Weight in Weight_Semi_Bold | Weight_Bold | Weight_Extra_Bold | Weight_Black;
   end Needs_Bold;

   function Needs_Italic (Style : Font_Style_Value) return Boolean is
   begin
      return Style /= Style_Normal;
   end Needs_Italic;

   type Resolved_Request is record
      Path     : Unbounded_String;
      Flags    : TTF_FontStyleFlags := TTF_STYLE_NORMAL;
      From_Mem : Boolean := False;
      Mem_Addr : System.Address := System.Null_Address;
      Mem_Len  : Storage_Count := 0;
   end record;

   function Find_With_Prefix (Family : String; Prefix : String) return Font_Handle;

   --  Handle has a face of Style: of Style_Italic or Style_Oblique, an
   --  italic or oblique one; at any weight.
   function Has_Style (Handle : Font_Handle; Style : Font_Style_Value) return Boolean is
      First : constant Variant_Key :=
        (Handle => Handle, Weight => Font_Weight_Value'First, Style => Font_Style_Value'First);
      Slanted : constant Boolean := Style /= Style_Normal;
   begin
      declare
         P : Variant_Maps.Cursor := Variant_Registry.Ceiling (First);
      begin
         while Variant_Maps.Has_Element (P) and then Variant_Maps.Key (P).Handle = Handle loop
            if (Variant_Maps.Key (P).Style /= Style_Normal) = Slanted then
               return True;
            end if;
            Variant_Maps.Next (P);
         end loop;
      end;
      declare
         P : Memory_Font_Maps.Cursor := Memory_Variants.Ceiling (First);
      begin
         while Memory_Font_Maps.Has_Element (P) and then Memory_Font_Maps.Key (P).Handle = Handle loop
            if (Memory_Font_Maps.Key (P).Style /= Style_Normal) = Slanted then
               return True;
            end if;
            Memory_Font_Maps.Next (P);
         end loop;
      end;
      return False;
   end Has_Style;

   package Partner_Maps is new Ada.Containers.Ordered_Maps
     (Key_Type => Font_Handle, Element_Type => Font_Handle);

   --  Slant_Family's answers, for the font environment of Partners_Of.
   Partners    : Partner_Maps.Map;
   Partners_Of : Font_Generation := 0;
   Partners_Up : Boolean := False;

   --  The family a slanted request for Handle takes its face from:
   --  Handle when it has a slanted one; else the first other family, in
   --  a generic family's list naming Handle, that has one; else Handle,
   --  slanted by SDL_ttf.
   function Slant_Family (Handle : Font_Handle) return Font_Handle is
      Result : Font_Handle := Handle;
   begin
      if Handle = Null_Font or else Has_Style (Handle, Style_Italic) then
         return Handle;
      end if;
      if Partners_Up and then Partners_Of = Env_Generation and then Partners.Contains (Handle) then
         return Partners (Handle);
      end if;

      Search :
      for G in Generic_Family loop
         declare
            List : constant Fallback_List_Ref := Generic_Candidates (G);
         begin
            if (for some FE of List.all => Lookup (FE.Family_Name.all) = Handle) then
               for FE of List.all loop
                  declare
                     C : constant Font_Handle :=
                       Find_With_Prefix (FE.Family_Name.all, FE.File_Prefix.all);
                  begin
                     if C /= Null_Font and then C /= Handle and then Has_Style (C, Style_Italic) then
                        Result := C;
                        exit Search;
                     end if;
                  end;
               end loop;
            end if;
         end;
      end loop Search;

      --  The search may have loaded families, a new environment.
      if not Partners_Up or else Partners_Of /= Env_Generation then
         Partners.Clear;
         Partners_Of := Env_Generation;
         Partners_Up := True;
      end if;
      Partners.Include (Handle, Result);
      return Result;
   end Slant_Family;

   function Resolve_Request (Attrs : Font_Attributes)
      return Resolved_Request
   is
      H              : constant Font_Handle := Effective_Handle (Attrs.Family);
      Result         : Resolved_Request :=
        (Path => To_Unbounded_String (Get_Path (H)), others => <>);
      Weight_Matched : Boolean := False;
      Style_Matched  : Boolean := False;

      --  Family's face of Weight and Style into Result, an embedded one
      --  first; italic and oblique stand for each other.
      function Take (Family : Font_Handle; Weight : Font_Weight_Value) return Boolean is
         Other : constant Font_Style_Value :=
           (case Attrs.Style is
               when Style_Italic  => Style_Oblique,
               when Style_Oblique => Style_Italic,
               when others        => Attrs.Style);
         type Style_Pair is array (1 .. 2) of Font_Style_Value;
         Styles : constant Style_Pair := [Attrs.Style, Other];
      begin
         for S of Styles loop
            declare
               M : constant Memory_Font_Maps.Cursor :=
                 Memory_Variants.Find ((Handle => Family, Weight => Weight, Style => S));
            begin
               if Memory_Font_Maps.Has_Element (M) then
                  Result.From_Mem := True;
                  Result.Mem_Addr := Memory_Font_Maps.Element (M).Addr;
                  Result.Mem_Len  := Memory_Font_Maps.Element (M).Length;
                  return True;
               end if;
            end;
         end loop;
         for S of Styles loop
            declare
               V : constant Variant_Maps.Cursor :=
                 Variant_Registry.Find ((Handle => Family, Weight => Weight, Style => S));
            begin
               if Variant_Maps.Has_Element (V) then
                  Result.Path := Variant_Maps.Element (V);
                  return True;
               end if;
            end;
         end loop;
         return False;
      end Take;

      --  Family's face of the weight asked for; of a bold one, the
      --  nearest bold face there is, heavier ones first (CSS Fonts 4, 5.2).
      function Take_Weight (Family : Font_Handle) return Boolean is
        (if Needs_Bold (Attrs.Weight)
         then (for some W in Attrs.Weight .. Weight_Black => Take (Family, W))
           or else (for some W in reverse Weight_Semi_Bold .. Attrs.Weight => Take (Family, W))
         else Take (Family, Attrs.Weight));
   begin
      if H /= Null_Font then
         if Take_Weight (H) then
            Weight_Matched := True;
            Style_Matched := True;
         elsif Needs_Italic (Attrs.Style) then
            --  A real slanted face, emboldened if it must be, before a
            --  slanted regular one: another family's where this has none.
            declare
               S : constant Font_Handle := Slant_Family (H);
            begin
               if Take_Weight (S) then
                  Weight_Matched := True;
                  Style_Matched := True;
               elsif Take (S, Weight_Normal) then
                  Style_Matched := True;
               end if;
            end;
         end if;

         --  A family held only in memory has no path: any face of it.
         if not Style_Matched and then not Memory_Variants.Is_Empty then
            declare
               P : constant Memory_Font_Maps.Cursor :=
                 Memory_Variants.Ceiling
                   ((Handle => H, Weight => Font_Weight_Value'First, Style => Font_Style_Value'First));
            begin
               if Memory_Font_Maps.Has_Element (P) and then Memory_Font_Maps.Key (P).Handle = H then
                  Result.From_Mem := True;
                  Result.Mem_Addr := Memory_Font_Maps.Element (P).Addr;
                  Result.Mem_Len  := Memory_Font_Maps.Element (P).Length;
               end if;
            end;
         end if;
      end if;

      if Needs_Bold (Attrs.Weight) and then not Weight_Matched then
         Result.Flags := Result.Flags or TTF_STYLE_BOLD;
      end if;

      if Needs_Italic (Attrs.Style) and then not Style_Matched then
         Result.Flags := Result.Flags or TTF_STYLE_ITALIC;
      end if;

      Result.Flags := Result.Flags or Decoration_To_Flags (Attrs.Decoration);
      return Result;
   end Resolve_Request;

   function Open_Sized_From_Memory
     (Addr  : System.Address;
      Len   : Storage_Count;
      Size  : Float;
      Flags : TTF_FontStyleFlags) return TTF_Font_Access
   is
      Stream : SDL_IOStream_Ptr;
      F      : TTF_Font_Access;
   begin
      if Addr = System.Null_Address or else Len = 0 then
         return null;
      end if;

      Stream := SDL_IOFromConstMem (Addr, Interfaces.C.size_t (Len));
      if Stream = null then
         if Debug_Font_Loading then
            Log ("ERROR: Failed to create IO stream for memory font");
         end if;
         return null;
      end if;

      F := TTF_OpenFontIO (Stream, True, Size);
      if F /= null then
         TTF_SetFontHinting (F, TTF_HINTING_LIGHT_SUBPIXEL);
         TTF_SetFontStyle (F, Flags);
         if Debug_Font_Loading then
            Log ("open sized memory font: size=" & Float'Image (Size)
                 & ", flags=" & TTF_FontStyleFlags'Image (Flags));
         end if;
      else
         declare
            Err : constant chars_ptr := Adi.SDL.SDL_GetError;
         begin
            if Debug_Font_Loading then
               Log ("ERROR: Failed to open memory font at size"
                    & Float'Image (Size) & " - " & Value (Err));
            end if;
         end;
      end if;

      return F;
   end Open_Sized_From_Memory;

   function Open_Sized (Path  : String;
                        Size  : Float;
                        Flags : TTF_FontStyleFlags) return TTF_Font_Access
   is
      C_Path : chars_ptr;
      F      : TTF_Font_Access;
   begin
      if Path'Length = 0 then
         return null;
      end if;

      C_Path := New_String (Path);
      F := TTF_OpenFont (C_Path, Size);
      Free (C_Path);

      if F /= null then
         TTF_SetFontHinting (F, TTF_HINTING_LIGHT_SUBPIXEL);
         TTF_SetFontStyle (F, Flags);
      end if;

      if F = null then
         declare
            Err : constant chars_ptr := Adi.SDL.SDL_GetError;
         begin
            if Debug_Font_Loading then
               Log ("ERROR: Failed to open font " & Path
                                     & " at size" & Float'Image (Size)
                                     & " - " & Value (Err));
            end if;
         end;
      end if;

      if F /= null then
         if Debug_Font_Loading then
            Log ("open sized font: path=" & Path
                 & ", size=" & Float'Image (Size)
                 & ", flags=" & TTF_FontStyleFlags'Image (Flags));
         end if;
      end if;

      return F;
   end Open_Sized;

   function Load_Internal (Path : String; Override_Name : String) return Font_Handle is
      C_Path     : chars_ptr;
      F          : TTF_Font_Access;
      Family_Str : Unbounded_String;
      Det_Weight : Font_Weight_Value := Weight_Normal;
      Det_Style  : Font_Style_Value  := Style_Normal;
   begin
      C_Path := New_String (Path);
      F := TTF_OpenFont (C_Path, Default_Font_Size_Px);
      Free (C_Path);

      if F = null then
         declare
            Err : constant chars_ptr := Adi.SDL.SDL_GetError;
         begin
            if Debug_Font_Loading then
               Log ("ERROR: Failed to open font for metadata: " & Path
                    & " - " & Value (Err));
            end if;
         end;
         return Null_Font;
      end if;

      if Override_Name'Length > 0 then
         Family_Str := To_Unbounded_String (Override_Name);
      else
         declare
            Name_Ptr : constant chars_ptr := TTF_GetFontFamilyName (F);
         begin
            if Name_Ptr /= Null_Ptr then
               Family_Str := To_Unbounded_String (Value (Name_Ptr));
            else
               Family_Str := To_Unbounded_String ("Unknown");
            end if;
         end;
      end if;

      Det_Weight := TTF_Weight_To_Ada (TTF_GetFontWeight (F));

      declare
         Style_Ptr : constant chars_ptr := TTF_GetFontStyleName (F);
      begin
         if Style_Ptr /= Null_Ptr then
            Det_Style := TTF_Style_Name_To_Ada (Value (Style_Ptr));
         end if;
      end;

      TTF_CloseFont (F);

      declare
         Key : constant String :=
           Ada.Characters.Handling.To_Lower (To_String (Family_Str));
         Existing : constant Font_Handle := Lookup (Key);
      begin
         if Existing /= Null_Font then
            Register_Variant (Existing, Det_Weight, Det_Style, Path);
            if Debug_Font_Loading then
               Log ("load variant: handle=" & Font_Handle'Image (Existing)
                    & ", family=" & To_String (Family_Str)
                    & ", weight=" & Det_Weight'Image
                    & ", style=" & Det_Style'Image
                    & ", path=" & Path);
            end if;
            return Existing;
         end if;

         Family_Registry.Append (To_Unbounded_String (Path));
         Family_Generation.Append (0);

         declare
            H : constant Font_Handle :=
              Font_Handle (Family_Registry.Last_Index);
         begin
            Register_Name (To_String (Family_Str), H);
            Register_Variant (H, Det_Weight, Det_Style, Path);
            if Debug_Font_Loading then
               Log ("load family: handle=" & Font_Handle'Image (H)
                    & ", family=" & To_String (Family_Str)
                    & ", weight=" & Det_Weight'Image
                    & ", style=" & Det_Style'Image
                    & ", path=" & Path);
            end if;
            return H;
         end;
      end;
   end Load_Internal;

   function Load (Path : String) return Font_Handle is
   begin
      return Load_Internal (Path, "");
   end Load;

   function Load (Path : String; Name : String) return Font_Handle is
   begin
      return Load_Internal (Path, Name);
   end Load;

   function Load_From_Memory
     (Data   : System.Address;
      Length : System.Storage_Elements.Storage_Count;
      Name   : String := "") return Font_Handle
   is
      Stream     : SDL_IOStream_Ptr;
      F          : TTF_Font_Access;
      Family_Str : Unbounded_String;
      Det_Weight : Font_Weight_Value := Weight_Normal;
      Det_Style  : Font_Style_Value  := Style_Normal;
   begin
      if Data = System.Null_Address or else Length = 0 then
         return Null_Font;
      end if;

      Stream := SDL_IOFromConstMem (Data, Interfaces.C.size_t (Length));
      if Stream = null then
         if Debug_Font_Loading then
            Log ("ERROR: Failed to create IO stream for memory font metadata");
         end if;
         return Null_Font;
      end if;

      F := TTF_OpenFontIO (Stream, True, Default_Font_Size_Px);
      if F = null then
         declare
            Err : constant chars_ptr := Adi.SDL.SDL_GetError;
         begin
            if Debug_Font_Loading then
               Log ("ERROR: Failed to open memory font for metadata - "
                    & Value (Err));
            end if;
         end;
         return Null_Font;
      end if;

      if Name'Length > 0 then
         Family_Str := To_Unbounded_String (Name);
      else
         declare
            Name_Ptr : constant chars_ptr := TTF_GetFontFamilyName (F);
         begin
            if Name_Ptr /= Null_Ptr then
               Family_Str := To_Unbounded_String (Value (Name_Ptr));
            else
               Family_Str := To_Unbounded_String ("Unknown");
            end if;
         end;
      end if;

      Det_Weight := TTF_Weight_To_Ada (TTF_GetFontWeight (F));

      declare
         Style_Ptr : constant chars_ptr := TTF_GetFontStyleName (F);
      begin
         if Style_Ptr /= Null_Ptr then
            Det_Style := TTF_Style_Name_To_Ada (Value (Style_Ptr));
         end if;
      end;

      TTF_CloseFont (F);

      declare
         Key : constant String :=
           Ada.Characters.Handling.To_Lower (To_String (Family_Str));
         Existing : constant Font_Handle := Lookup (Key);
         H        : Font_Handle;
      begin
         if Existing /= Null_Font then
            H := Existing;
         else
            Family_Registry.Append
              (To_Unbounded_String ("(memory:" & To_String (Family_Str) & ")"));
            Family_Generation.Append (0);
            H := Font_Handle (Family_Registry.Last_Index);
            Register_Name (To_String (Family_Str), H);
         end if;

         declare
            VK : constant Variant_Key :=
              (Handle => H, Weight => Det_Weight, Style => Det_Style);
         begin
            if Memory_Variants.Contains (VK) then
               Memory_Variants.Replace (VK, (Addr => Data, Length => Length));
            else
               Memory_Variants.Insert (VK, (Addr => Data, Length => Length));
            end if;
         end;

         Bump_Generation (H);
         if Debug_Font_Loading then
            Log ("load memory font: handle=" & Font_Handle'Image (H)
                 & ", family=" & To_String (Family_Str)
                 & ", weight=" & Det_Weight'Image
                 & ", style=" & Det_Style'Image);
         end if;
         return H;
      end;
   end Load_From_Memory;

   procedure Register_Variant (Base   : Font_Handle;
                               Weight : Font_Weight_Value;
                               Style  : Font_Style_Value;
                               Path   : String)
   is
      H   : constant Font_Handle := Canonical_Handle (Base);
      Key : constant Variant_Key := (Handle => H, Weight => Weight, Style => Style);
   begin
      if H = Null_Font or else Path'Length = 0 then
         return;
      end if;

      if Variant_Registry.Contains (Key) then
         Variant_Registry.Replace (Key, To_Unbounded_String (Path));
      else
         Variant_Registry.Insert (Key, To_Unbounded_String (Path));
      end if;

      if Debug_Font_Loading then
         Log ("register variant: handle=" & Font_Handle'Image (H)
              & ", weight=" & Weight'Image
              & ", style=" & Style'Image
              & ", path=" & Path);
      end if;

      Bump_Generation (H);
   end Register_Variant;

   procedure Register_Name (Name : String; Handle : Font_Handle) is
      Key : constant String := Ada.Characters.Handling.To_Lower (Name);
   begin
      Env_Generation := Env_Generation + 1;
      if Name_Registry.Contains (Key) then
         Name_Registry.Replace (Key, Handle);
      else
         Name_Registry.Insert (Key, Handle);
      end if;
      if Debug_Font_Loading then
         Log ("register name: """ & Name & """ -> handle=" & Font_Handle'Image (Handle));
      end if;
   end Register_Name;

   procedure Forget_Name (Name : String) is
   begin
      Env_Generation := Env_Generation + 1;
      Name_Registry.Exclude (Ada.Characters.Handling.To_Lower (Name));
   end Forget_Name;

   function Lookup (Name : String) return Font_Handle is
      Key    : constant String := Ada.Characters.Handling.To_Lower (Name);
      Cursor : constant Name_Maps.Cursor := Name_Registry.Find (Key);
   begin
      if Name_Maps.Has_Element (Cursor) then
         return Name_Maps.Element (Cursor);
      end if;
      return Null_Font;
   end Lookup;

   --  The system font search for Key, a family name in lower case, under
   --  the stem Prefix, its misses remembered.
   function Search_Family (Key : String; Prefix : String) return Font_Handle;

   --  Prefix is the filename stem to look for, which is not always
   --  derivable from the family name: Consolas ships as consola.ttf and
   --  Courier New as cour.ttf. A name past Max_Family_Name_Length is
   --  not searched for.
   function Find_With_Prefix
     (Family : String; Prefix : String) return Font_Handle
   is
      Key : constant String := Ada.Characters.Handling.To_Lower (Family);
      H   : Font_Handle;
   begin
      H := Lookup (Key);
      if H /= Null_Font or else Family'Length > Max_Family_Name_Length then
         return H;
      end if;
      return Search_Family (Key, Prefix);
   end Find_With_Prefix;

   function Search_Family (Key : String; Prefix : String) return Font_Handle is
      Miss_Key : constant String :=
        Key & '|' & Ada.Characters.Handling.To_Lower (Prefix);
      H : Font_Handle;
   begin

      --  Keyed by stem plus family: Find looks a family up under a derived stem
      --  and the generic tables under a curated one, and a miss on one must not
      --  answer for the other ("Consolas" misses where "consola" finds consola.ttf).
      if Name_Miss_Cache.Contains (Miss_Key) then
         return Null_Font;
      end if;

      H := Search_System_Font (Key, Prefix);
      if H /= Null_Font then
         if Debug_Font_Loading then
            Log ("find: resolved """ & Key & """ from system fonts");
         end if;
      else
         if Debug_Font_Loading then
            Log ("find: """ & Key & """ not found in system fonts");
         end if;
         if Natural (Name_Miss_Cache.Length) < Max_Missed_Families then
            Name_Miss_Cache.Include (Miss_Key);
         elsif Adi.Build_Profile.Is_Development and then not Missed_Full then
            Missed_Full := True;
            Adi.Log.Warning
              ("font search remembers" & Natural'Image (Max_Missed_Families)
               & " missing families; a new one is searched for each time");
         end if;
      end if;
      return H;
   end Search_Family;

   function Find (Name : String) return Font_Handle
   is (Find_With_Prefix (Name, Derive_File_Prefix (Name)));

   function Family_Search_Missed (Name : String) return Boolean is
      Key : constant String := Ada.Characters.Handling.To_Lower (Name);
   begin
      return Name_Miss_Cache.Contains
        (Key & '|'
         & Ada.Characters.Handling.To_Lower (Derive_File_Prefix (Name)));
   end Family_Search_Missed;

   --  A generic is resolved by asking for each candidate family in turn,
   --  with the filename stem the table gives rather than one derived from
   --  the family name. Going through Find_With_Prefix means a family
   --  already registered or embedded answers without touching the
   --  filesystem, and one that is not installed is remembered as a miss
   --  and not scanned for again.
   function Resolve_Generic (G : Generic_Family) return Font_Handle is
      Cached : constant Font_Handle := Generic_Cache (G);
      H      : Font_Handle := Null_Font;
   begin
      if Cached /= Null_Font and then Is_Valid_Handle (Cached) then
         return Cached;
      end if;

      for FE of Generic_Candidates (G).all loop
         H := Find_With_Prefix (FE.Family_Name.all, FE.File_Prefix.all);
         exit when H /= Null_Font;
      end loop;

      --  Only a hit is kept. A miss costs nothing to retry, since every
      --  candidate it asked about is in the miss cache by now, and an app
      --  may register a face for the generic later.
      if H /= Null_Font then
         Generic_Cache (G) := H;
         if Debug_Font_Loading then
            Log ("generic " & Generic_Family'Image (G)
                 & " resolved to handle=" & Font_Handle'Image (H));
         end if;
      end if;
      return H;
   end Resolve_Generic;

   --  What CSS font-family names resolve through. Anything registered
   --  wins, including a name registered for a generic. Then the generics
   --  themselves -- and one that finds nothing stops there, since no
   --  family is called "monospace" and searching for one would only cost
   --  a walk of the font directories. Anything else is an ordinary
   --  family name, searched for or not according to the mode.
   function Resolve_Family
     (Name : String; Search_System : Boolean) return Font_Handle
   is
      H : constant Font_Handle := Lookup (Name);
      G : Generic_Family;
   begin
      if H /= Null_Font then
         return H;
      end if;

      if Generic_Of (Ada.Characters.Handling.To_Lower (Name), G) then
         return Resolve_Generic (G);
      end if;

      if Search_System then
         return Find (Name);
      end if;
      return Null_Font;
   end Resolve_Family;

   function Resolve_Registered (Name : String) return Font_Handle
   is (Resolve_Family (Name, Search_System => False));

   function Resolve_With_System (Name : String) return Font_Handle
   is (Resolve_Family (Name, Search_System => True));

   function Load_Asset (Asset_Path : String) return Font_Handle is
   begin
      Adi.Assets.Mark_Asset_Loaded;
      if Adi.Assets.Get_Mode = Adi.Assets.Bundle_Mode then
         declare
            BD : constant Adi.Assets.Asset_Data :=
              Adi.Assets.Bundle_Lookup (Asset_Path);
         begin
            if BD.Addr /= System.Null_Address then
               return Load_From_Memory (BD.Addr, BD.Length);
            end if;
            if Debug_Font_Loading then
               Log ("ERROR: Load_Asset bundle not found: " & Asset_Path);
            end if;
            return Null_Font;
         end;
      end if;

      declare
         Resolved : constant String := Adi.Assets.Resolve_Path (Asset_Path);
      begin
         if Resolved = "" then
            if Debug_Font_Loading then
               Log ("ERROR: Load_Asset could not resolve: " & Asset_Path);
            end if;
            return Null_Font;
         end if;
         return Load (Resolved);
      end;
   end Load_Asset;

   function Load_Asset (Asset_Path : String; Name : String) return Font_Handle is
   begin
      Adi.Assets.Mark_Asset_Loaded;
      if Adi.Assets.Get_Mode = Adi.Assets.Bundle_Mode then
         declare
            BD : constant Adi.Assets.Asset_Data :=
              Adi.Assets.Bundle_Lookup (Asset_Path);
         begin
            if BD.Addr /= System.Null_Address then
               return Load_From_Memory (BD.Addr, BD.Length, Name);
            end if;
            if Debug_Font_Loading then
               Log ("ERROR: Load_Asset bundle not found: " & Asset_Path);
            end if;
            return Null_Font;
         end;
      end if;

      declare
         Resolved : constant String := Adi.Assets.Resolve_Path (Asset_Path);
      begin
         if Resolved = "" then
            if Debug_Font_Loading then
               Log ("ERROR: Load_Asset could not resolve: " & Asset_Path);
            end if;
            return Null_Font;
         end if;
         return Load (Resolved, Name);
      end;
   end Load_Asset;

   function Get_TTF_Font (Handle : Font_Handle;
                          Size   : Float) return TTF_Font_Access is
   begin
      return Get_TTF_Font
        (Make_Attributes (Family     => Handle,
                          Size       => Size,
                          Weight     => Default_Font_Weight,
                          Style      => Default_Font_Style,
                          Decoration => Default_Text_Decoration));
   end Get_TTF_Font;

   function Get_TTF_Font (Handle     : Font_Handle;
                          Size       : Float;
                          Weight     : Font_Weight_Value;
                          Style      : Font_Style_Value;
                          Decoration : Text_Decoration_Value)
      return TTF_Font_Access
   is
   begin
      return Get_TTF_Font
        (Make_Attributes (Family     => Handle,
                          Size       => Size,
                          Weight     => Weight,
                          Style      => Style,
                          Decoration => Decoration));
   end Get_TTF_Font;

   --  The record of the face Attrs opens, opened if it is not yet, or
   --  No_Element when none opens.
   --  What a face of H in Style is keyed by: H's generation, and for a
   --  slanted one that of the family its slant comes from too, so a face
   --  either family gains opens anew.
   function Face_Generation (H : Font_Handle; Style : Font_Style_Value) return Natural is
   begin
      if Style = Style_Normal or else H = Null_Font then
         return Get_Generation (H);
      end if;
      declare
         S : constant Font_Handle := Slant_Family (H);
      begin
         return Get_Generation (H) + (if S = H then 0 else Get_Generation (S));
      end;
   end Face_Generation;

   function Face_Of (Attrs : Font_Attributes) return Sized_Font_Maps.Cursor
   is
      Norm   : constant Font_Attributes := Make_Attributes
        (Family     => Attrs.Family,
         Size       => Attrs.Size,
         Weight     => Attrs.Weight,
         Style      => Attrs.Style,
         Decoration => Attrs.Decoration,
         Line_Skip  => Attrs.Line_Skip,
         Wrap_Align => Attrs.Wrap_Align);
      H      : constant Font_Handle := Effective_Handle (Norm.Family);
      Key    : constant Sized_Font_Key :=
        (Attrs      => (Family     => H,
                        Size       => Norm.Size,
                        Weight     => Norm.Weight,
                        Style      => Norm.Style,
                        Decoration => Norm.Decoration,
                        Line_Skip  => Norm.Line_Skip,
                        Wrap_Align => Norm.Wrap_Align),
         Size_Q     => Quantize_Size (Norm.Size),
         Generation => Face_Generation (H, Norm.Style));
      Cursor : constant Sized_Font_Maps.Cursor := Sized_Cache.Find (Key);
   begin
      if Sized_Font_Maps.Has_Element (Cursor) then
         --  A layout asks for a face per run of text: the message is
         --  built only when it is wanted.
         if Debug_Font_Loading then
            if Debug_Font_Loading then
               Log ("cache hit: family=" & Font_Handle'Image (Key.Attrs.Family)
                    & ", size_q=" & Natural'Image (Key.Size_Q)
                    & ", weight=" & Key.Attrs.Weight'Image
                    & ", style=" & Key.Attrs.Style'Image
                    & ", deco=" & Key.Attrs.Decoration'Image
                    & ", gen=" & Natural'Image (Key.Generation));
            end if;
         end if;
         Sized_Cache.Reference (Cursor).Last_Used := Frame_Now;
         return Cursor;
      end if;

      declare
         Request : constant Resolved_Request := Resolve_Request (Key.Attrs);
         F : TTF_Font_Access;
         Ignore_Natural : Pixel_Type;
      begin
         if Request.From_Mem then
            F := Open_Sized_From_Memory (Request.Mem_Addr, Request.Mem_Len,
                                         Key.Attrs.Size, Request.Flags);
            if Debug_Font_Loading then
               Log ("cache miss -> resolve (memory): family="
                    & Font_Handle'Image (Key.Attrs.Family)
                    & ", size=" & Float'Image (Key.Attrs.Size)
                    & ", flags=" & TTF_FontStyleFlags'Image (Request.Flags));
            end if;
         else
            F := Open_Sized (To_String (Request.Path),
                             Key.Attrs.Size, Request.Flags);
            if Debug_Font_Loading then
               Log ("cache miss -> resolve: family="
                    & Font_Handle'Image (Key.Attrs.Family)
                    & ", size=" & Float'Image (Key.Attrs.Size)
                    & ", size_q=" & Natural'Image (Key.Size_Q)
                    & ", weight=" & Key.Attrs.Weight'Image
                    & ", style=" & Key.Attrs.Style'Image
                    & ", deco=" & Key.Attrs.Decoration'Image
                    & ", resolved_path=" & To_String (Request.Path)
                    & ", flags=" & TTF_FontStyleFlags'Image (Request.Flags));
            end if;
         end if;
         if F /= null then
            --  Snapshot the face's own spacing first. Natural_Line_Skip_Px
            --  caches whatever it finds on its first query, so it has to
            --  see the font before the override below lands.
            Ignore_Natural := Natural_Line_Skip_Px (F);

            --  Set once, here, and never again: this instance belongs to
            --  this key alone, so nothing else shares its layout state.
            if Key.Attrs.Line_Skip > 0 then
               TTF_SetFontLineSkip (F, int (Key.Attrs.Line_Skip));
            end if;
            TTF_SetFontWrapAlignment
              (F,
               (case Key.Attrs.Wrap_Align is
                   when Wrap_Left   => TTF_HORIZONTAL_ALIGN_LEFT,
                   when Wrap_Center => TTF_HORIZONTAL_ALIGN_CENTER,
                   when Wrap_Right  => TTF_HORIZONTAL_ALIGN_RIGHT));

            Next_Serial := Next_Serial + 1;
            Sized_Cache.Insert
              (Key,
               (Font      => F,
                Pins      => 0,
                Last_Used => Frame_Now,
                Serial    => Next_Serial,
                Measured  => <>,
                Covered   => False,
                Covered_At => 0,
                Fallbacks => <>));
            Face_Index.Insert (F, Key);

            --  A frame that opens many faces need not wait for the next
            --  one. Nothing this frame reached is a candidate.
            Trim_Idle;
            return Sized_Cache.Find (Key);
         end if;
         return Sized_Font_Maps.No_Element;
      end;
   end Face_Of;

   ---------------------------------------------------------------------------
   --  Glyph coverage: faces a face falls back to for characters it lacks.
   ---------------------------------------------------------------------------

   --  In order of preference; the first present of each answers what it
   --  holds. Wide-coverage sans faces close each list for the scripts
   --  a Latin face omits.
   Linux_Coverage : aliased constant Fallback_Font_List :=
     [(new String'("NotoSansCJK"),        new String'("noto sans cjk jp")),
      (new String'("NotoSansCJK"),        new String'("noto sans cjk sc")),
      (new String'("NotoSansCJK"),        new String'("noto sans cjk tc")),
      (new String'("NotoSansCJK"),        new String'("noto sans cjk kr")),
      (new String'("SourceHanSans"),      new String'("source han sans")),
      (new String'("wqy-zenhei"),         new String'("wenquanyi zen hei")),
      (new String'("wqy-microhei"),       new String'("wenquanyi micro hei")),
      (new String'("DroidSansFallback"),  new String'("droid sans fallback")),
      (new String'("NotoSansSymbols2"),   new String'("noto sans symbols 2")),
      (new String'("NotoSansSymbols"),    new String'("noto sans symbols")),
      (new String'("DejaVuSans"),         new String'("dejavu sans")),
      (new String'("NotoSans"),           new String'("noto sans"))];

   macOS_Coverage : aliased constant Fallback_Font_List :=
     [(new String'("PingFang"),           new String'("pingfang sc")),
      (new String'("Hiragino Sans GB"),   new String'("hiragino sans gb")),
      (new String'("AppleSDGothicNeo"),   new String'("apple sd gothic neo")),
      (new String'("Arial Unicode"),      new String'("arial unicode ms")),
      (new String'("Apple Symbols"),      new String'("apple symbols"))];

   Windows_Coverage : aliased constant Fallback_Font_List :=
     [(new String'("msyh"),               new String'("microsoft yahei")),
      (new String'("YuGoth"),             new String'("yu gothic")),
      (new String'("malgun"),             new String'("malgun gothic")),
      (new String'("simsun"),             new String'("simsun")),
      (new String'("Nirmala"),            new String'("nirmala ui")),
      (new String'("seguisym"),           new String'("segoe ui symbol")),
      (new String'("segoeui"),            new String'("segoe ui"))];

   function Coverage_Candidates return Fallback_List_Ref
   is (case Adi.Build_Target.Platform is
          when Adi.Build_Target.Linux   => Linux_Coverage'Access,
          when Adi.Build_Target.macOS   => macOS_Coverage'Access,
          when Adi.Build_Target.Windows => Windows_Coverage'Access);

   --  The coverage face for Attrs, opened if none is, held once more;
   --  Key is what Release_Fallbacks lets it go by.
   function Coverage_Face
     (Attrs : Font_Attributes; Key : out Sized_Font_Key) return TTF_Font_Access
   is
      Cur : Sized_Font_Maps.Cursor;
   begin
      Key := (Attrs      => Attrs,
              Size_Q     => Quantize_Size (Attrs.Size),
              Generation => Get_Generation (Attrs.Family));
      Cur := Coverage_Faces.Find (Key);
      if Sized_Font_Maps.Has_Element (Cur) then
         declare
            E : Face_Record renames Coverage_Faces.Reference (Cur).Element.all;
         begin
            E.Pins := E.Pins + 1;
            return E.Font;
         end;
      end if;
      declare
         Request : constant Resolved_Request := Resolve_Request (Attrs);
         F       : constant TTF_Font_Access :=
           (if Request.From_Mem
            then Open_Sized_From_Memory (Request.Mem_Addr, Request.Mem_Len, Attrs.Size, Request.Flags)
            else Open_Sized (To_String (Request.Path), Attrs.Size, Request.Flags));
      begin
         if F /= null then
            Coverage_Faces.Insert (Key, (Font => F, Pins => 1, others => <>));
         end if;
         return F;
      end;
   end Coverage_Face;

   --  Font lacks a glyph for a character of Content.
   function Lacks_Glyph (Font : TTF_Font_Access; Content : String) return Boolean is
      I : Natural := Content'First;
   begin
      while I <= Content'Last loop
         declare
            Len  : constant Positive := UTF8.Sequence_Length (Content (I));
            Code : Natural;
         begin
            if Len > 1 and then I + Len - 1 <= Content'Last then
               Code := UTF8.Code_Of (Content, I, Len);
               --  Joiners, selectors and spaces draw nothing to fall back for.
               if Code > 16#A0#
                 and then Code not in 16#200B# .. 16#200F# | 16#FE00# .. 16#FE0F#
                 and then not Boolean (TTF_FontHasGlyph (Font, Adi.SDL.Uint32 (Code)))
               then
                  return True;
               end if;
            end if;
            I := I + Len;
         end;
      end loop;
      return False;
   end Lacks_Glyph;

   function Coverage_Faces_Open return Natural is (Natural (Coverage_Faces.Length));

   function Face_Covered (Font : TTF_Font_Access) return Boolean is
     (Sized_Font_Maps.Has_Element (Find_Face (Font))
      and then Sized_Font_Maps.Element (Find_Face (Font)).Covered);

   procedure Cover (Font : TTF_Font_Access; Content : String) is
   begin
      if Font = null or else (for all C of Content => Character'Pos (C) < 16#80#) then
         return;
      end if;
      declare
         Cur : constant Sized_Font_Maps.Cursor := Find_Face (Font);
      begin
         --  Tried again once the fonts change: a family found since may
         --  cover what none did.
         if not Sized_Font_Maps.Has_Element (Cur)
           or else (Sized_Font_Maps.Element (Cur).Covered
                    and then Sized_Font_Maps.Element (Cur).Covered_At = Env_Generation)
           or else not Lacks_Glyph (Font, Content)
         then
            return;
         end if;
         declare
            Attrs : constant Font_Attributes := Sized_Font_Maps.Key (Cur).Attrs;
            Old   : constant Key_Vectors.Vector := Sized_Font_Maps.Element (Cur).Fallbacks;
            Held  : Key_Vectors.Vector;
         begin
            TTF_ClearFallbackFonts (Font);
            begin
               for FE of Coverage_Candidates.all loop
                  declare
                     C : constant Font_Handle :=
                       Find_With_Prefix (FE.Family_Name.all, FE.File_Prefix.all);
                  begin
                     if C /= Null_Font and then C /= Attrs.Family then
                        declare
                           Key      : Sized_Font_Key;
                           Fallback : constant TTF_Font_Access :=
                             Coverage_Face ((Attrs with delta Family => C), Key);
                        begin
                           if Fallback /= null then
                              Held.Append (Key);
                              if not Boolean (TTF_AddFallbackFont (Font, Fallback)) then
                                 if Debug_Font_Loading then
                                    Log ("ERROR: fallback face refused: " & FE.Family_Name.all);
                                 end if;
                              end if;
                           end if;
                        end;
                     end if;
                  end;
               end loop;
            exception
               when others =>
                  --  The face is left with no fallbacks, holding none.
                  TTF_ClearFallbackFonts (Font);
                  Release_Fallbacks (Held);
                  Release_Fallbacks (Old);
                  if Sized_Font_Maps.Has_Element (Find_Face (Font)) then
                     Sized_Cache.Reference (Find_Face (Font)).Fallbacks.Clear;
                  end if;
                  raise;
            end;
            --  Held before the old ones go, so one in both stays open.
            Release_Fallbacks (Old);
            --  After the search, which may have loaded families.
            declare
               E : Face_Record renames Sized_Cache.Reference (Find_Face (Font)).Element.all;
            begin
               E.Covered := True;
               E.Covered_At := Env_Generation;
               E.Fallbacks := Held;
            end;
         end;
      end;
   end Cover;

   function Get_TTF_Font (Attrs : Font_Attributes) return TTF_Font_Access is
      Cursor : constant Sized_Font_Maps.Cursor := Face_Of (Attrs);
   begin
      return (if Sized_Font_Maps.Has_Element (Cursor)
              then Sized_Font_Maps.Element (Cursor).Font else null);
   end Get_TTF_Font;

   function Metrics (Attrs : Font_Attributes) return Font_Metrics is
      Cursor : constant Sized_Font_Maps.Cursor := Face_Of (Attrs);
   begin
      if not Sized_Font_Maps.Has_Element (Cursor) then
         return (others => <>);
      elsif Sized_Font_Maps.Element (Cursor).Measured.Valid then
         return Sized_Font_Maps.Element (Cursor).Measured;
      end if;
      declare
         F : constant TTF_Font_Access := Sized_Font_Maps.Element (Cursor).Font;
         --  Measured before the record is written: measuring asks for
         --  the face again, and finds it.
         M : constant Size_2D := Measure_Text (Attrs, "M");
         Measured : constant Font_Metrics :=
           (Valid     => True,
            Ascent    => Float (TTF_GetFontAscent (F)),
            Descent   => abs Float (TTF_GetFontDescent (F)),
            Line_Skip => Float (TTF_GetFontLineSkip (F)),
            M_Width   => Float (M.Width),
            M_Height  => Float (M.Height));
      begin
         Sized_Cache.Reference (Cursor).Measured := Measured;
         return Measured;
      end;
   end Metrics;

   function M_Cell (Attrs : Font_Attributes) return Size_2D is
      M : constant Font_Metrics := Metrics (Attrs);
   begin
      return (Width  => Pixel_Type (M.M_Width), Height => Pixel_Type (M.M_Height));
   end M_Cell;

   function Measure_Text (Handle    : Font_Handle;
                          Content   : String;
                          Font_Size : Float) return Size_2D is
   begin
      return Measure_Text
        (Attrs   => Make_Attributes (Family     => Handle,
                                     Size       => Font_Size,
                                     Weight     => Default_Font_Weight,
                                     Style      => Default_Font_Style,
                                     Decoration => Default_Text_Decoration),
         Content => Content);
   end Measure_Text;

   function Measure_Text (Handle     : Font_Handle;
                          Content    : String;
                          Font_Size  : Float;
                          Weight     : Font_Weight_Value;
                          Style      : Font_Style_Value;
                          Decoration : Text_Decoration_Value) return Size_2D
   is
   begin
      return Measure_Text
        (Attrs   => Make_Attributes (Family     => Handle,
                                     Size       => Font_Size,
                                     Weight     => Weight,
                                     Style      => Style,
                                     Decoration => Decoration),
         Content => Content);
   end Measure_Text;

   function Measure_Text (Attrs   : Font_Attributes;
                          Content : String) return Size_2D
   is
      use type Adi.Bidi.Strong_Direction;
      F      : constant TTF_Font_Access := Get_TTF_Font (Attrs);
      Shown  : String renames Content (Content'First .. Adi.C_Text.Shown_Last (Content));
      W, H   : aliased int;
      Ok     : Adi.SDL.C_bool := False;

      procedure Size (Text : chars_ptr; Length : size_t) is
      begin
         Ok := TTF_GetStringSize (F, Text, Length, W'Access, H'Access);
      end Size;
   begin
      if F = null or else Shown'Length = 0 then
         return (0.0, 0.0);
      end if;

      Cover (F, Shown);
      Adi.C_Text.With_Text (Shown, Size'Access);

      --  A failed call leaves W and H untouched, so returning them would
      --  hand layout whatever the stack held.
      if not Boolean (Ok) then
         return (0.0, 0.0);
      end if;

      --  Right-to-left as the shaper guesses it: with the space it begins
      --  with, which W is without.
      return
        ((if Adi.Bidi.First_Strong (Shown) = Adi.Bidi.Strong_RTL
          then Pixel_Type'Max (Pixel_Type (W), Measure_Text (Attrs, Shown, RTL => True).Width)
          else Pixel_Type (W)),
         Pixel_Type (H));
   end Measure_Text;

   function Measure_Text (Attrs   : Font_Attributes;
                          Content : String;
                          RTL     : Boolean) return Size_2D
   is
      use Adi.SDL.TTF.TextEngine;
      F      : constant TTF_Font_Access := Get_TTF_Font (Attrs);
      Shown  : String renames Content (Content'First .. Adi.C_Text.Shown_Last (Content));
      Text   : TTF_Text_Access := null;
      W, H   : aliased int;
      Start  : aliased TTF_SubString;
      Ok     : Adi.SDL.C_bool;

      procedure Create (C_Text : chars_ptr; Length : size_t) is
      begin
         Text := TTF_CreateText (null, F, C_Text, Length);
      end Create;
   begin
      if F = null or else Shown'Length = 0 then
         return (0.0, 0.0);
      end if;

      Cover (F, Shown);
      Adi.C_Text.With_Text (Shown, Create'Access);
      if Text = null then
         return (0.0, 0.0);
      end if;
      --  Without HarfBuzz it keeps the font's direction.
      if not Boolean (TTF_SetTextDirection
                        (Text, (if RTL then TTF_DIRECTION_RTL else TTF_DIRECTION_LTR)))
      then
         null;
      end if;
      Ok := TTF_GetTextSize (Text, W'Access, H'Access);
      --  SDL_ttf sizes a right-to-left text to where its rightmost glyph
      --  starts or its ink ends, so without the space it begins with,
      --  drawn there: the text reaches that glyph's far edge.
      if RTL and then Boolean (Ok)
        and then Boolean (TTF_SetTextWrapWhitespaceVisible (Text, True))
        and then Boolean (TTF_GetTextSubString (Text, 0, Start'Access))
      then
         W := int'Max (W, Start.rect.x + Start.rect.w);
      end if;
      TTF_DestroyText (Text);
      if not Boolean (Ok) then
         return (0.0, 0.0);
      end if;
      return (Pixel_Type (W), Pixel_Type (H));
   end Measure_Text;

   function Measure_Text_Wrapped (Handle     : Font_Handle;
                                  Content    : String;
                                  Font_Size  : Float;
                                  Wrap_Width : Pixel_Type) return Size_2D is
   begin
      return Measure_Text_Wrapped
        (Attrs      => Make_Attributes (Family     => Handle,
                                        Size       => Font_Size,
                                        Weight     => Default_Font_Weight,
                                        Style      => Default_Font_Style,
                                        Decoration => Default_Text_Decoration),
         Content    => Content,
         Wrap_Width => Wrap_Width);
   end Measure_Text_Wrapped;

   function Measure_Text_Wrapped (Handle     : Font_Handle;
                                  Content    : String;
                                  Font_Size  : Float;
                                  Wrap_Width : Pixel_Type;
                                  Weight     : Font_Weight_Value;
                                  Style      : Font_Style_Value;
                                  Decoration : Text_Decoration_Value)
      return Size_2D
   is
   begin
      return Measure_Text_Wrapped
        (Attrs      => Make_Attributes (Family     => Handle,
                                        Size       => Font_Size,
                                        Weight     => Weight,
                                        Style      => Style,
                                        Decoration => Decoration),
         Content    => Content,
         Wrap_Width => Wrap_Width);
   end Measure_Text_Wrapped;

   function Measure_Text_Wrapped (Attrs      : Font_Attributes;
                                  Content    : String;
                                  Wrap_Width : Pixel_Type) return Size_2D
   is
      --  TTF_GetStringSizeWrapped reads the font's line skip for the
      --  multi-line height, and this instance already carries the caller's.
      F      : constant TTF_Font_Access := Get_TTF_Font (Attrs);
      Shown  : String renames Content (Content'First .. Adi.C_Text.Shown_Last (Content));
      W, H   : aliased int;
      Ok     : Adi.SDL.C_bool := False;

      procedure Size (Text : chars_ptr; Length : size_t) is
      begin
         Ok := TTF_GetStringSizeWrapped (F, Text, Length, int (Wrap_Width), W'Access, H'Access);
      end Size;
   begin
      if F = null or else Shown'Length = 0 then
         return (0.0, 0.0);
      end if;

      Cover (F, Shown);
      Adi.C_Text.With_Text (Shown, Size'Access);

      if not Boolean (Ok) then
         return (0.0, 0.0);
      end if;

      return (Pixel_Type (W), Pixel_Type (H));
   end Measure_Text_Wrapped;

   function Measure_Min_Text_Width (Attrs   : Font_Attributes;
                                    Content : String) return Pixel_Type
   is
      function Is_Break (C : Character) return Boolean is
        (C = ' ' or else C = ASCII.HT or else C = ASCII.LF or else C = ASCII.CR);

      Shown      : String renames Content (Content'First .. Adi.C_Text.Shown_Last (Content));
      Max_W      : Pixel_Type := 0.0;
      Word_Start : Integer := Shown'First;
      I          : Integer := Shown'First;
   begin
      if Shown'Length = 0 then
         return 0.0;
      end if;

      while I <= Shown'Last loop
         if Is_Break (Shown (I)) then
            if I > Word_Start then
               declare
                  W : constant Size_2D :=
                    Measure_Text (Attrs, Shown (Word_Start .. I - 1));
               begin
                  if W.Width > Max_W then
                     Max_W := W.Width;
                  end if;
               end;
            end if;
            Word_Start := I + 1;
         end if;
         I := I + 1;
      end loop;

      if Word_Start <= Shown'Last then
         declare
            W : constant Size_2D :=
              Measure_Text (Attrs, Shown (Word_Start .. Shown'Last));
         begin
            if W.Width > Max_W then
               Max_W := W.Width;
            end if;
         end;
      end if;

      return Max_W;
   end Measure_Min_Text_Width;

   ---------------------------------------------------------------------------
   --  Line spacing
   ---------------------------------------------------------------------------

   function Natural_Line_Skip_Px (Font : TTF_Font_Access) return Pixel_Type is
      Cur : Font_Skip_Maps.Cursor;
   begin
      if Font = null then
         return 0.0;
      end if;
      Cur := Natural_Skip_Cache.Find (Font);
      if Font_Skip_Maps.Has_Element (Cur) then
         return Font_Skip_Maps.Element (Cur);
      end if;
      declare
         Skip : constant Pixel_Type := Pixel_Type (TTF_GetFontLineSkip (Font));
      begin
         Natural_Skip_Cache.Insert (Font, Skip);
         return Skip;
      end;
   end Natural_Line_Skip_Px;

   function Resolve_Line_Skip_Px
     (Line_Height  : Line_Height_Value;
      Font_Size_Px : Pixel_Type;
      Font         : TTF_Font_Access) return Pixel_Type
   is
      Natural_Skip : constant Pixel_Type :=
        (if Font = null then Font_Size_Px else Natural_Line_Skip_Px (Font));
   begin
      case Line_Height.Kind is
         when LH_Normal =>
            return Pixel_Type'Max (1.0, Natural_Skip);
         when LH_Number =>
            return Pixel_Type'Max
              (1.0, Clamp_Length (Clamp_Length (Font_Size_Px)
                                  * Pixel_Type (Clamp_Length (Line_Height.Multiplier))));
         when LH_Length =>
            return Pixel_Type'Max
              (1.0,
               Adi.Layout_Util.Length_To_Px
                 (Line_Height.Height,
                  Container_Size => Font_Size_Px,
                  Font_Size      => Font_Size_Px));
      end case;
   end Resolve_Line_Skip_Px;

   procedure Set_Default_Font (Handle : Font_Handle) is
   begin
      Env_Generation := Env_Generation + 1;
      Default_Fallback_Handle := Handle;
      Fallback_Found := Handle /= Null_Font;
   end Set_Default_Font;

   procedure Enable_System_Font_Search is
   begin
      Env_Generation := Env_Generation + 1;
      Adi.CSS_Styles.Set_Font_Name_Resolver (Resolve_With_System'Access);
   end Enable_System_Font_Search;

begin
   Adi.CSS_Styles.Set_Font_Name_Resolver (Resolve_Registered'Access);
end Adi.Font;
