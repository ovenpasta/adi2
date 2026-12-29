--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with System;
with System.Storage_Elements;
with Adi.Core;       use Adi.Core;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Adi.SDL.TTF;    use Adi.SDL.TTF;

package Adi.Font is

   Default_Font_Size_Px : constant Float := Default_Font_Size.Amount;

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  The size a face opens at: Make_Attributes and Quantize_Size take a
   --  larger one as this.
   Max_Font_Size_Px : constant := 2048.0;

   --  Font files the system font search indexes, in the order the font
   --  directories are walked: those past it are not indexed, so never
   --  found; the first time is reported through Adi.Log.
   Max_System_Font_Files : constant := 65_536;
   --  Family names the system font search remembers it did not find:
   --  past it a new miss is not remembered, so asking for that family
   --  again looks it up in the index again (no directory is walked); the
   --  first time is reported through Adi.Log.
   Max_Missed_Families : constant := 4_096;
   --  Characters of a family name the system font search looks for: a
   --  longer one is not searched for and finds nothing.
   Max_Family_Name_Length : constant := 256;
   --  Times the system font search tries to open a font file it indexed:
   --  one that has not opened by then is passed over until
   --  Rescan_System_Fonts.
   Max_Font_Open_Tries : constant := 3;

   --  SDL aligns wrapped lines three ways, and only per font.
   type Wrap_Alignment is (Wrap_Left, Wrap_Center, Wrap_Right);

   --  A font's full identity, layout state included. Line skip and wrap
   --  alignment are font-level state in SDL: setting either re-lays every
   --  TTF_Text built from that font. Carrying them here makes each
   --  combination its own cached instance, set once when it is opened and
   --  never mutated, so widgets that share a family and size but differ in
   --  line-height or alignment cannot disturb each other.
   type Font_Attributes is record
      Family     : Font_Handle := Default_Font;
      Size       : Float := Default_Font_Size_Px;
      Weight     : Font_Weight_Value := Default_Font_Weight;
      Style      : Font_Style_Value := Default_Font_Style;
      Decoration : Text_Decoration_Value := Default_Text_Decoration;
      --  The exact integer handed to TTF_SetFontLineSkip, or 0 to leave
      --  the font's own spacing alone. Storing what is applied rather
      --  than a rounded-off pixel value keeps identity and applied state
      --  from ever disagreeing.
      Line_Skip  : Natural := 0;
      Wrap_Align : Wrap_Alignment := Wrap_Left;
   end record;

   function "=" (L, R : Font_Attributes) return Boolean;

   Default_Font_Attributes : constant Font_Attributes :=
     (Family     => Default_Font,
      Size       => Default_Font_Size_Px,
      Weight     => Default_Font_Weight,
      Style      => Default_Font_Style,
      Decoration => Default_Text_Decoration,
      Line_Skip  => 0,
      Wrap_Align => Wrap_Left);

   function Quantize_Size (Size : Float) return Natural;

   function Make_Attributes (Family     : Font_Handle;
                             Size       : Float;
                             Weight     : Font_Weight_Value;
                             Style      : Font_Style_Value;
                             Decoration : Text_Decoration_Value;
                             Line_Skip  : Natural := 0;
                             Wrap_Align : Wrap_Alignment := Wrap_Left)
      return Font_Attributes;

   --  The wrap alignment an attribute set should carry. SDL aligns lines
   --  within the wrap width, so text that does not wrap has no box to be
   --  aligned in and always asks for Wrap_Left; Label positions that case
   --  itself. `start` and `end` follow Direction (start is right in
   --  rtl); `justify` is not implemented and reads as start.
   function Wrap_Alignment_For
     (Align     : Text_Align_Value;
      Wraps     : Boolean;
      Direction : Direction_Value := Dir_LTR) return Wrap_Alignment;

   --  The line skip an attribute set should carry for a CSS line-height:
   --  0 when the font's own spacing is wanted (`normal`), otherwise the
   --  integer SDL will be given. Needs no font, so the cache key can be
   --  built before one is opened.
   function Line_Skip_Override
     (Line_Height  : Line_Height_Value;
      Font_Size_Px : Pixel_Type) return Natural;

   ---------------------------------------------------------------------------
   --  Font loading — registers a font family file, returns a handle.
   --  Sized TTF_Font instances are created on demand and cached internally.
   --
   --  Load(Path) opens the font temporarily to auto-detect family name,
   --  weight, and style from TTF metadata.  If a font with the same family
   --  name was already loaded, the new file is registered as a variant of
   --  the existing handle (same handle is returned).
   --
   --  Load(Path, Name) uses the provided Name instead of the auto-detected
   --  family name for registry lookup/insertion.
   ---------------------------------------------------------------------------

   function Load (Path : String) return Font_Handle;
   function Load (Path : String; Name : String) return Font_Handle;

   ---------------------------------------------------------------------------
   --  Memory-based font loading — register a font from in-memory data.
   --
   --  Data must point to a static-lifetime buffer (e.g. a library-level
   --  Storage_Array constant) because TTF_OpenFontIO reads glyphs on demand.
   --  The buffer must outlive all sized font instances derived from this handle.
   --
   --  If Name is empty, the family name is auto-detected from TTF metadata.
   ---------------------------------------------------------------------------

   function Load_From_Memory
     (Data   : System.Address;
      Length : System.Storage_Elements.Storage_Count;
      Name   : String := "") return Font_Handle;
   procedure Register_Variant (Base   : Font_Handle;
                               Weight : Font_Weight_Value;
                               Style  : Font_Style_Value;
                               Path   : String);

   ---------------------------------------------------------------------------
   --  Name registry — register / look up fonts by family name.
   --
   --  Register_Name  — create a case-insensitive alias for an existing handle.
   --  Lookup         — return the handle for a registered name, or Null_Font.
   ---------------------------------------------------------------------------

   procedure Register_Name (Name : String; Handle : Font_Handle);
   function Lookup (Name : String) return Font_Handle;

   ---------------------------------------------------------------------------
   --  System font search.
   --
   --  Find searches system font directories recursively for a font whose TTF
   --  family name matches Name (case-insensitive).  If found, all weight/style
   --  variants are loaded and the family handle is returned.
   --
   --  Checks the name registry first; already-loaded fonts are returned
   --  immediately without scanning.  Names that were previously searched and
   --  not found are cached, so repeated misses are cheap.
   --
   --  The directories are walked once, on the first search, into an index
   --  of their font files' names, and a file is opened to read its family
   --  the first time a search's file-name stem matches it, once: a search
   --  costs a lookup in the index. A font installed or removed while the
   --  program runs is seen after Rescan_System_Fonts.
   --
   --  System directories searched:
   --    Linux:   /usr/share/fonts, /usr/local/share/fonts,
   --             /usr/share/fonts/truetype, /system/fonts (Android)
   --    macOS:   /System/Library/Fonts (incl. Supplemental/),
   --             /Library/Fonts, $HOME/Library/Fonts
   --    Windows: C:\Windows\Fonts, C:\WINNT\Fonts
   ---------------------------------------------------------------------------

   function Find (Name : String) return Font_Handle;

   --  Drops the index of the system font directories, which the next
   --  search walks again, and the families remembered as missing. Faces
   --  already loaded stay; Environment_Generation moves.
   procedure Rescan_System_Fonts;

   --  Font files the index holds (0 before the first search), and those
   --  of them opened and read.
   function System_Font_Files return Natural;
   function System_Font_Files_Read return Natural;

   ---------------------------------------------------------------------------
   --  CSS font-family resolution mode.
   --
   --  By default, CSS font-family only resolves names registered via Load,
   --  Find, or Register_Name.  Calling Enable_System_Font_Search switches
   --  the resolver to use Find, so unregistered names trigger a system font
   --  search on first use.
   --
   --  The generic families resolve in either mode. They are names CSS
   --  defines rather than names of anything installed, so an application
   --  that has not opened lookup to arbitrary families still gets a
   --  monospace face from "monospace". All thirteen of CSS Fonts 4
   --  §2.1.1 are read:
   --
   --    serif        sans-serif     monospace
   --    cursive      fantasy        system-ui
   --    ui-serif     ui-sans-serif  ui-monospace
   --    ui-rounded   math           emoji
   --    fangsong
   --
   --  Each is tried against a per-platform list of candidates and
   --  answered by the first one present; a name registered for the
   --  generic itself wins over that. Resolution happens on first use
   --  and is kept, so nothing is scanned for a generic the program
   --  never asks about.
   --
   --  A generic whose candidates are all absent -- math, emoji and
   --  fangsong are the usual ones -- resolves to nothing and stops
   --  there, leaving the default face to answer. The name itself stays
   --  out of the ordinary family search, which would walk every font
   --  directory for a family that lives only in the stylesheet.
   ---------------------------------------------------------------------------

   procedure Enable_System_Font_Search;

   ---------------------------------------------------------------------------
   --  Asset-relative loading — resolve via Adi.Assets then Load.
   ---------------------------------------------------------------------------

   function Load_Asset (Asset_Path : String) return Font_Handle;
   function Load_Asset (Asset_Path : String; Name : String) return Font_Handle;

   ---------------------------------------------------------------------------
   --  Default font — set the font used when a widget has no font-family.
   --  Overrides the automatic system font fallback (DejaVu Sans, etc.).
   ---------------------------------------------------------------------------

   procedure Set_Default_Font (Handle : Font_Handle);

   --  Advances whenever anything that changes text metrics changes: a
   --  variant registered, a family's faces replaced, a different default
   --  font chosen. Family, size and the scales can all stay put across
   --  such a change, so a cache keyed on those alone would not notice
   --  it. Compare this alongside them.
   --
   --  Modular, so it wraps instead of raising: only equality matters,
   --  and two keys can only alias after exactly 2**32 changes between
   --  storing one and comparing it.
   --
   --  It makes the next resolution correct; it does not repaint what is
   --  already on screen. Nothing here can mark a widget dirty -- widgets
   --  depend on fonts, not the other way round -- so a font registered
   --  while a window is up reaches it when something else invalidates
   --  that widget, or when the caller asks for a rebuild, the way CSS
   --  live reload does.
   type Font_Generation is mod 2 ** 32;
   function Environment_Generation return Font_Generation;

   ---------------------------------------------------------------------------
   --  Font access — returns a TTF_Font opened at the given point size.
   --  Each (Handle, Size) pair is cached: first call opens the font,
   --  subsequent calls return the cached instance.
   --  When Handle is Null_Font, returns a fallback system font.
   ---------------------------------------------------------------------------

   function Get_TTF_Font (Handle : Font_Handle;
                          Size   : Float) return TTF_Font_Access;

   function Get_TTF_Font (Handle     : Font_Handle;
                          Size       : Float;
                          Weight     : Font_Weight_Value;
                          Style      : Font_Style_Value;
                          Decoration : Text_Decoration_Value)
      return TTF_Font_Access;

   function Get_TTF_Font (Attrs : Font_Attributes) return TTF_Font_Access;

   --  Before Font measures or draws Content: when Content holds a
   --  character Font has no glyph for, the platform's coverage faces
   --  (CJK, symbols, wide-coverage sans) become its fallbacks, at its
   --  size and style, once. ASCII Content returns at once. A coverage
   --  face stays open while a face holds it, and closes after the last.
   procedure Cover (Font : TTF_Font_Access; Content : String);

   --  The face Attrs opens, measured once, when first asked, and kept
   --  with it until it is evicted: its ascent and descent, both
   --  positive; its line skip as set, an override included; and the
   --  size an "M" measures, a widget's character cell. Valid is False
   --  when no face opens.
   type Font_Metrics is record
      Valid     : Boolean := False;
      Ascent    : Float := 0.0;
      Descent   : Float := 0.0;
      Line_Skip : Float := 0.0;
      M_Width   : Float := 0.0;
      M_Height  : Float := 0.0;
   end record;

   function Metrics (Attrs : Font_Attributes) return Font_Metrics;

   --  An "M" in the face Attrs opens, as Measure_Text sizes it, read
   --  from Metrics; (0, 0) when no face opens.
   function M_Cell (Attrs : Font_Attributes) return Size_2D;

   ---------------------------------------------------------------------------
   --  Sized-face residency
   --
   --  Each distinct key opens a face of its own, holding memory and an
   --  operating-system handle. The budget below bounds the set. See
   --  docs/architecture.md, "Sized-face budget".
   ---------------------------------------------------------------------------

   type Byte_Count is range 0 .. 2 ** 40;

   --  Wraps rather than raising, and one bit short of the word so every
   --  value converts to a signed 64-bit integer.
   type Event_Count is mod 2 ** 63;

   Default_Face_Budget : constant Byte_Count := 8 * 1024 * 1024;

   --  The budget bounds idle residency and not what the frame is
   --  drawing, so Face_Bytes_Used exceeds it by whatever is in use.
   --  Lowering it trims idle faces at once, and only those.
   procedure Set_Face_Budget (Bytes : Byte_Count);
   function Face_Budget return Byte_Count;

   function Faces_Held return Natural;
   function Face_Bytes_Used return Byte_Count;

   --  What the budget is compared against.
   function Idle_Face_Bytes return Byte_Count;

   --  Rising while a program does the same thing says the budget sits
   --  below its working set.
   function Face_Evictions return Event_Count;

   --  Holds a face open for as long as a durable holder depends on it.
   --  SDL_ttf requires every TTF_Text be destroyed before the font it
   --  was built from is closed, so whoever keeps one pins the face and
   --  drops the pin where it destroys that text or repoints it.
   --
   --  Pins count, and a face is a candidate for eviction only at zero.
   --  A pointer that reached no durable holder needs none: a face handed
   --  out in this render or the one before it counts as in use.
   procedure Pin_Face (Font : TTF_Font_Access);
   procedure Unpin_Face (Font : TTF_Font_Access);

   --  Call before a drawn frame reads any face. The counter is
   --  process-wide where a renderer's is per window, so several windows
   --  drawing in one tick advance it several times and the distance
   --  above is measured in window renders. That costs nothing either
   --  way: the pin is what covers a holder outliving a call, and the
   --  distance is a grace window for one that does not, which no caller
   --  holds across a render. Frames above one covers a stretch that
   --  went undrawn.
   --
   --  Eviction happens here, at Set_Face_Budget, and as a face is
   --  opened.
   procedure Advance_Frame (Frames : Positive := 1);

   ---------------------------------------------------------------------------
   --  Text measurement
   --
   --  A text ends at its first NUL, as SDL_ttf draws it: what follows is
   --  not measured.
   ---------------------------------------------------------------------------

   function Measure_Text (Handle    : Font_Handle;
                          Content   : String;
                          Font_Size : Float) return Size_2D;

   function Measure_Text (Handle     : Font_Handle;
                          Content    : String;
                          Font_Size  : Float;
                          Weight     : Font_Weight_Value;
                          Style      : Font_Style_Value;
                          Decoration : Text_Decoration_Value) return Size_2D;

   function Measure_Text (Attrs   : Font_Attributes;
                          Content : String) return Size_2D;

   --  As Measure_Text, shaped right-to-left when RTL, else left-to-right,
   --  rather than as the shaper guesses: through a text object of its
   --  own, the font's direction left alone.
   function Measure_Text (Attrs   : Font_Attributes;
                          Content : String;
                          RTL     : Boolean) return Size_2D;

   function Measure_Text_Wrapped (Handle     : Font_Handle;
                                  Content    : String;
                                  Font_Size  : Float;
                                  Wrap_Width : Pixel_Type) return Size_2D;

   function Measure_Text_Wrapped (Handle     : Font_Handle;
                                  Content    : String;
                                  Font_Size  : Float;
                                  Wrap_Width : Pixel_Type;
                                  Weight     : Font_Weight_Value;
                                  Style      : Font_Style_Value;
                                  Decoration : Text_Decoration_Value)
      return Size_2D;

   --  Wrapped height follows Attrs.Line_Skip, so the caller resolves the
   --  CSS line-height into the attributes it asks with. Taking it as a
   --  separate argument here would let it contradict the identity the
   --  rest of Font_Attributes now carries.
   function Measure_Text_Wrapped (Attrs      : Font_Attributes;
                                  Content    : String;
                                  Wrap_Width : Pixel_Type) return Size_2D;

   --  Words split on spaces, tabs, and newlines; this is the minimum intrinsic width for wrappable text.
   function Measure_Min_Text_Width (Attrs   : Font_Attributes;
                                    Content : String) return Pixel_Type;

   ---------------------------------------------------------------------------
   --  Line spacing
   ---------------------------------------------------------------------------

   --  Font's intrinsic line skip in pixels, captured on first acquisition
   --  before any TTF_SetFontLineSkip override may have mutated it.  Cached
   --  per Font pointer.
   function Natural_Line_Skip_Px (Font : TTF_Font_Access) return Pixel_Type;

   --  Resolve a CSS line-height into an absolute pixel line-skip:
   --    LH_Normal -> Natural_Line_Skip_Px (Font)
   --    LH_Number -> Font_Size_Px * Multiplier
   --    LH_Length -> length resolved against the font size, percentages
   --                 included
   --  Applying this to a font is Get_TTF_Font's job, through the Line_Skip
   --  field of Font_Attributes; nothing else may set it on a shared font.
   function Resolve_Line_Skip_Px
     (Line_Height  : Line_Height_Value;
      Font_Size_Px : Pixel_Type;
      Font         : TTF_Font_Access) return Pixel_Type;


private

   --  Read through Adi.Font.Testing.
   function Face_Resident (Font : TTF_Font_Access) return Boolean;
   function Face_Pins (Font : TTF_Font_Access) return Natural;
   function Face_Last_Used (Font : TTF_Font_Access) return Natural;
   function Has_Natural_Skip (Font : TTF_Font_Access) return Boolean;
   function Face_Covered (Font : TTF_Font_Access) return Boolean;
   function Coverage_Faces_Open return Natural;

   --  Drops a name from the registry, so a test can put back the state
   --  a section before it changed. Registration is one-way for an
   --  application: a name it has bound stays bound for the run.
   procedure Forget_Name (Name : String);

   --  Whether the font directories have been walked for this name as an
   --  ordinary family and came back empty. The miss cache is keyed by
   --  the family together with the stem, so this answers for the stem
   --  Find derives from the name and leaves the curated stems of the
   --  generic tables to answer for themselves.
   function Family_Search_Missed (Name : String) return Boolean;

end Adi.Font;
