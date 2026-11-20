--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Unchecked_Deallocation;
with Ada.Containers.Indefinite_Ordered_Sets;
with Ada.Containers.Ordered_Maps;
with Ada.Strings.Hash;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.UTF_Encoding.Wide_Wide_Strings;
with Adi.Bidi;
with Adi.Bidi.Algorithm;
with Adi.Bidi_Data;
with Adi.Clock;
with Adi.Line_Breaks;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.Capped;
with Adi.CSS_Calc;
with Adi.CSS_Imports;
with Adi.HTML_Floats;
with Adi.Heap_Arrays;
with Adi.Log;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.SDL.Surface;
with Adi.SDL.TTF;           use Adi.SDL.TTF;

package body Adi.Widget.Html_View is

   package Fix renames Ada.Strings.Fixed;
   package Char renames Ada.Characters.Handling;

   --  Arrays a document sizes, held on the heap.
   type Flag_Array is array (Positive range <>) of Boolean;
   package Heap_Flags is new Adi.Heap_Arrays (Boolean, Flag_Array, False);
   package Heap_Pixels is new Adi.Heap_Arrays
     (Pixel_Type, Adi.Layout_Util.Pixel_Array, 0.0);
   package Heap_Rectangles is new Adi.Heap_Arrays
     (Rectangle, Adi.Layout_Util.Rectangle_Array, (others => 0.0));
   package Heap_Flex_Infos is new Adi.Heap_Arrays
     (Flex_Child_Info, Flex_Child_Info_Array, (others => <>));
   package Heap_Flex_Lines is new Adi.Heap_Arrays
     (Flex_Line_Range, Flex_Line_Array, (others => <>));
   package Heap_Grid_Infos is new Adi.Heap_Arrays
     (Grid_Child_Info, Grid_Child_Info_Array, (others => <>));

   --  A custom property's resolved value.
   package Custom_Values is new Adi.Capped.Strings (Max_Custom_Length);

   --  A table's rows, as layout reads them. Here rather than in the
   --  layout, whose frame would hold the instance's dispatch table.
   type Row_Record is record
      Element : Positive;
      Style   : Resolved_Style;
   end record;

   package Row_Vectors is new Ada.Containers.Vectors (Positive, Row_Record);
   package Row_Lists is new Adi.Capped.Vectors (Row_Vectors, Max_Table_Rows);

   --  A table's cells, as layout reads them.
   type Table_Cell is record
      Element            : Positive;
      Row_Element        : Positive;
      Row_Style          : Resolved_Style;
      Style              : Resolved_Style;
      Row, Col           : Positive := 1;
      Row_Span, Col_Span : Positive := 1;
      Min_W, Max_W       : Pixel_Type := 0.0;
      Content_H          : Pixel_Type := 0.0;
   end record;

   package Table_Cell_Vectors is new Ada.Containers.Vectors (Positive, Table_Cell);

   --  A table's columns and rows as layout sizes them: each column's
   --  narrowest and widest content, its width and start, and whether a
   --  single cell declares its width, and as a percentage; each row's
   --  height and start.
   type Table_Sizes (Cols, Rows : Positive) is limited record
      Col_Min, Col_Max, Col_W, Col_X : Heap_Pixels.Holder (1, Cols);
      Declared, Pct_Col              : Heap_Flags.Holder (1, Cols);
      Row_H, Row_Y                   : Heap_Pixels.Holder (1, Rows);
   end record;

   type Table_Sizes_Access is access Table_Sizes;
   procedure Free is new Ada.Unchecked_Deallocation (Table_Sizes, Table_Sizes_Access);

   --  A & B, built on the heap: either may be as long as its page.
   function Joined (A, B : String) return String is
      Result : Unbounded_String := To_Unbounded_String (A);
   begin
      Append (Result, B);
      return To_String (Result);
   end Joined;

   --  Cached SVG marker images (created lazily on first use)
   Marker_White : constant Color_8 := (R => 255, G => 255, B => 255, A => 255);
   Marker_Clear : constant Color_8 := (R => 0, G => 0, B => 0, A => 0);
   Marker_SVG_Size : constant Size_2D := (16.0, 16.0);

   --  Built once and kept for the life of the program: every view draws
   --  the same list markers, and nothing else can end them. A summary's
   --  disclosure triangle points right while its details element is
   --  closed, down while it is open.
   Disc_Marker   : Image_Owner := Adi.Image.Null_Image_Owner;
   Circle_Marker : Image_Owner := Adi.Image.Null_Image_Owner;
   Square_Marker : Image_Owner := Adi.Image.Null_Image_Owner;
   Closed_Marker : Image_Owner := Adi.Image.Null_Image_Owner;
   Open_Marker   : Image_Owner := Adi.Image.Null_Image_Owner;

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

   function Read_File (Path : String) return String is
      use Ada.Directories;
      File_Size : constant Natural := Natural (Size (Path));
   begin
      if File_Size = 0 then
         return "";
      end if;
      declare
         subtype Content_String is String (1 .. File_Size);
         F : Ada.Streams.Stream_IO.File_Type;
         S : Ada.Streams.Stream_IO.Stream_Access;
         Result : Content_String;
      begin
         Ada.Streams.Stream_IO.Open (F, Ada.Streams.Stream_IO.In_File, Path);
         S := Ada.Streams.Stream_IO.Stream (F);
         Content_String'Read (S, Result);
         Ada.Streams.Stream_IO.Close (F);
         return Result;
      end;
   end Read_File;

   function Lower (S : String) return String is (Char.To_Lower (S));

   function Trimmed (S : String) return String is
     (Fix.Trim (S, Ada.Strings.Both));

   function Is_Whitespace (C : Character) return Boolean is
     (C = ' ' or else C = ASCII.HT or else C = ASCII.LF or else C = ASCII.CR);

   function Is_Block_Tag (Name : String) return Boolean is
   begin
      return Name = "html"
        or else Name = "body"
        or else Name = "div"
        or else Name = "p"
        or else Name = "h1"
        or else Name = "h2"
        or else Name = "h3"
        or else Name = "h4"
        or else Name = "h5"
        or else Name = "h6"
        or else Name = "ul"
        or else Name = "ol"
        or else Name = "li"
        or else Name = "pre"
        or else Name = "blockquote"
        or else Name = "dl"
        or else Name = "dt"
        or else Name = "dd"
        or else Name = "hr"
        or else Name = "center"
        or else Name = "section"
        or else Name = "article"
        or else Name = "header"
        or else Name = "footer"
        or else Name = "nav"
        or else Name = "main"
        or else Name = "aside"
        or else Name = "figure"
        or else Name = "figcaption"
        or else Name = "details"
        or else Name = "summary"
        or else Name = "table"
        or else Name = "caption";
   end Is_Block_Tag;

   --  Whether a start tag Name closes an open element Open, and the
   --  elements, space separated, whose content bounds that search; ""
   --  for a tag that closes nothing.
   function Closed_By (Name, Open : String) return Boolean is
     (if Name = "li" then Open = "li"
      elsif Name = "td" or else Name = "th" then Open = "td" or else Open = "th"
      elsif Name = "tr" then Open = "tr"
      elsif Name = "tbody" or else Name = "thead" or else Name = "tfoot" then
        Open = "tbody" or else Open = "thead" or else Open = "tfoot"
      else False);

   function Implied_Scope (Name : String) return String is
     (if Name = "li" then " ul ol table td th "
      elsif Name = "td" or else Name = "th" then " tr table "
      elsif Name = "tr" then " tbody thead tfoot table "
      elsif Name = "tbody" or else Name = "thead" or else Name = "tfoot" then " table "
      else "");

   function Is_Void_Tag (Name : String) return Boolean is
   begin
      return Name = "br"
        or else Name = "hr"
        or else Name = "img"
        or else Name = "link"
        or else Name = "meta"
        or else Name = "input";
   end Is_Void_Tag;

   function Is_Self_Closing
     (Raw_Tag : String;
      Name    : String) return Boolean
   is
      T : constant String := Trimmed (Raw_Tag);
   begin
      if Is_Void_Tag (Name) then
         return True;
      end if;

      return T'Length > 0 and then T (T'Last) = '/';
   end Is_Self_Closing;

   function Find_Tag_End
     (Source   : String;
      Open_Pos : Positive) return Natural
   is
      I        : Positive := Open_Pos;
      In_Quote : Character := ASCII.NUL;
   begin
      while I <= Source'Last loop
         if In_Quote = ASCII.NUL then
            if Source (I) = '"' or else Source (I) = ''' then
               In_Quote := Source (I);
            elsif Source (I) = '>' then
               return I;
            end if;
         elsif Source (I) = In_Quote then
            In_Quote := ASCII.NUL;
         end if;

         I := I + 1;
      end loop;

      return 0;
   end Find_Tag_End;

   ---------------------------------------------------------------------------
   --  The document's mode, as HTML's initial insertion mode sets it.
   ---------------------------------------------------------------------------

   --  Public identifiers a quirks-mode doctype starts with, lower case,
   --  each ended by a line feed.
   Quirks_Public_Prefixes : constant String :=
     "+//silmaril//dtd html pro v0r11 19970101//" & ASCII.LF
     & "-//as//dtd html 3.0 aswedit + extensions//" & ASCII.LF
     & "-//advasoft ltd//dtd html 3.0 aswedit + extensions//" & ASCII.LF
     & "-//ietf//dtd html 2.0 level 1//" & ASCII.LF
     & "-//ietf//dtd html 2.0 level 2//" & ASCII.LF
     & "-//ietf//dtd html 2.0 strict level 1//" & ASCII.LF
     & "-//ietf//dtd html 2.0 strict level 2//" & ASCII.LF
     & "-//ietf//dtd html 2.0 strict//" & ASCII.LF
     & "-//ietf//dtd html 2.0//" & ASCII.LF
     & "-//ietf//dtd html 2.1e//" & ASCII.LF
     & "-//ietf//dtd html 3.0//" & ASCII.LF
     & "-//ietf//dtd html 3.2 final//" & ASCII.LF
     & "-//ietf//dtd html 3.2//" & ASCII.LF
     & "-//ietf//dtd html 3//" & ASCII.LF
     & "-//ietf//dtd html level 0//" & ASCII.LF
     & "-//ietf//dtd html level 1//" & ASCII.LF
     & "-//ietf//dtd html level 2//" & ASCII.LF
     & "-//ietf//dtd html level 3//" & ASCII.LF
     & "-//ietf//dtd html strict level 0//" & ASCII.LF
     & "-//ietf//dtd html strict level 1//" & ASCII.LF
     & "-//ietf//dtd html strict level 2//" & ASCII.LF
     & "-//ietf//dtd html strict level 3//" & ASCII.LF
     & "-//ietf//dtd html strict//" & ASCII.LF
     & "-//ietf//dtd html//" & ASCII.LF
     & "-//metrius//dtd metrius presentational//" & ASCII.LF
     & "-//microsoft//dtd internet explorer 2.0 html strict//" & ASCII.LF
     & "-//microsoft//dtd internet explorer 2.0 html//" & ASCII.LF
     & "-//microsoft//dtd internet explorer 2.0 tables//" & ASCII.LF
     & "-//microsoft//dtd internet explorer 3.0 html strict//" & ASCII.LF
     & "-//microsoft//dtd internet explorer 3.0 html//" & ASCII.LF
     & "-//microsoft//dtd internet explorer 3.0 tables//" & ASCII.LF
     & "-//netscape comm. corp.//dtd html//" & ASCII.LF
     & "-//netscape comm. corp.//dtd strict html//" & ASCII.LF
     & "-//o'reilly and associates//dtd html 2.0//" & ASCII.LF
     & "-//o'reilly and associates//dtd html extended 1.0//" & ASCII.LF
     & "-//o'reilly and associates//dtd html extended relaxed 1.0//" & ASCII.LF
     & "-//sq//dtd html 2.0 hotmetal + extensions//" & ASCII.LF
     & "-//softquad software//dtd hotmetal pro 6.0::19990601::extensions to html 4.0//" & ASCII.LF
     & "-//softquad//dtd hotmetal pro 4.0::19971010::extensions to html 4.0//" & ASCII.LF
     & "-//spyglass//dtd html 2.0 extended//" & ASCII.LF
     & "-//sun microsystems corp.//dtd hotjava html//" & ASCII.LF
     & "-//sun microsystems corp.//dtd hotjava strict html//" & ASCII.LF
     & "-//w3c//dtd html 3 1995-03-24//" & ASCII.LF
     & "-//w3c//dtd html 3.2 draft//" & ASCII.LF
     & "-//w3c//dtd html 3.2 final//" & ASCII.LF
     & "-//w3c//dtd html 3.2//" & ASCII.LF
     & "-//w3c//dtd html 3.2s draft//" & ASCII.LF
     & "-//w3c//dtd html 4.0 frameset//" & ASCII.LF
     & "-//w3c//dtd html 4.0 transitional//" & ASCII.LF
     & "-//w3c//dtd html experimental 19960712//" & ASCII.LF
     & "-//w3c//dtd html experimental 970421//" & ASCII.LF
     & "-//w3c//dtd w3 html//" & ASCII.LF
     & "-//w3o//dtd w3 html 3.0//" & ASCII.LF
     & "-//webtechs//dtd mozilla html 2.0//" & ASCII.LF
     & "-//webtechs//dtd mozilla html//" & ASCII.LF;

   --  HTML's whitespace, form feed included.
   function Is_HTML_Space (C : Character) return Boolean is
     (Is_Whitespace (C) or else C = ASCII.FF);

   --  Whether S, lower-cased, starts with Prefix (lower case).
   function Starts_With (S, Prefix : String) return Boolean is
     (S'Length >= Prefix'Length
      and then Lower (S (S'First .. S'First + Prefix'Length - 1)) = Prefix);

   --  The mode a doctype gives, its text from just after `<!doctype`.
   --  It is read as HTML's tokenizer reads one; an unterminated or
   --  malformed one forces quirks.
   function Doctype_Mode (S : String) return Document_Mode is
      I : Natural := S'First;
      Name_First, Public_First, System_First : Natural := S'First;
      Name_Last, Public_Last, System_Last    : Natural := S'First - 1;
      Has_Public, Has_System    : Boolean := False;
      Force                     : Boolean := False;

      procedure Skip_Spaces is
      begin
         while I <= S'Last and then Is_HTML_Space (S (I)) loop
            I := I + 1;
         end loop;
      end Skip_Spaces;

      --  A quoted identifier at I, its bounds; False, forcing quirks,
      --  when it is not quoted or a > or the end cuts it short.
      function Quoted (First, Last : in out Natural) return Boolean is
      begin
         if I > S'Last or else (S (I) /= '"' and then S (I) /= ''') then
            return False;
         end if;
         declare
            Quote : constant Character := S (I);
         begin
            I := I + 1;
            First := I;
            while I <= S'Last and then S (I) /= Quote and then S (I) /= '>' loop
               I := I + 1;
            end loop;
            Last := I - 1;
            if I > S'Last or else S (I) = '>' then
               return False;
            end if;
            I := I + 1;
            return True;
         end;
      end Quoted;

      function Mode return Document_Mode is
         Name : String renames S (Name_First .. Name_Last);
         Public : String renames S (Public_First .. Public_Last);
         System : String renames S (System_First .. System_Last);

         function Public_Is (Id : String) return Boolean is
           (Has_Public and then Public'Length = Id'Length and then Lower (Public) = Id);
         function Public_Starts (Prefix : String) return Boolean is
           (Has_Public and then Starts_With (Public, Prefix));
         HTML4 : constant Boolean :=
           Public_Starts ("-//w3c//dtd html 4.01 frameset//")
           or else Public_Starts ("-//w3c//dtd html 4.01 transitional//");
      begin
         if Force or else Name'Length /= 4 or else Lower (Name) /= "html"
           or else Public_Is ("-//w3o//dtd w3 html strict 3.0//en//")
           or else Public_Is ("-/w3c/dtd html 4.0 transitional/en")
           or else Public_Is ("html")
           or else (Has_System and then System'Length = 58
                    and then Lower (System)
                             = "http://www.ibm.com/data/dtd/v11/ibmxhtml1-transitional.dtd")
           or else (not Has_System and then HTML4)
         then
            return Quirks;
         end if;
         if Has_Public then
            declare
               First : Positive := Quirks_Public_Prefixes'First;
               Last  : Natural;
            begin
               while First <= Quirks_Public_Prefixes'Last loop
                  Last := Fix.Index (Quirks_Public_Prefixes, [ASCII.LF], From => First) - 1;
                  if Starts_With (Public, Quirks_Public_Prefixes (First .. Last)) then
                     return Quirks;
                  end if;
                  First := Last + 2;
               end loop;
            end;
         end if;
         if Public_Starts ("-//w3c//dtd xhtml 1.0 frameset//")
           or else Public_Starts ("-//w3c//dtd xhtml 1.0 transitional//")
           or else (Has_System and then HTML4)
         then
            return Limited_Quirks;
         end if;
         return No_Quirks;
      end Mode;
   begin
      Skip_Spaces;
      if I > S'Last or else S (I) = '>' then
         return Quirks;
      end if;
      Name_First := I;
      while I <= S'Last and then not Is_HTML_Space (S (I)) and then S (I) /= '>' loop
         I := I + 1;
      end loop;
      Name_Last := I - 1;
      Skip_Spaces;
      if I > S'Last then
         return Quirks;
      elsif S (I) = '>' then
         return Mode;
      end if;

      declare
         Keyword : constant Boolean :=
           Starts_With (S (I .. S'Last), "public") or else Starts_With (S (I .. S'Last), "system");
         Public  : constant Boolean := Keyword and then Lower (S (I .. I)) = "p";
      begin
         if not Keyword then
            return Quirks;
         end if;
         I := I + 6;
         Skip_Spaces;
         if Public then
            Has_Public := Quoted (Public_First, Public_Last);
            if not Has_Public then
               return Quirks;
            end if;
            Skip_Spaces;
            if I > S'Last then
               return Quirks;
            elsif S (I) = '>' then
               return Mode;
            end if;
         end if;
         Has_System := Quoted (System_First, System_Last);
         if not Has_System then
            return Quirks;
         end if;
      end;
      --  The end cutting it short forces quirks; text after the system
      --  identifier is ignored.
      Skip_Spaces;
      Force := I > S'Last;
      return Mode;
   end Doctype_Mode;

   --  Whitespace, comments and processing instructions may come before
   --  the doctype; anything else first, or none, is quirks.
   function Document_Mode_Of (Source : String) return Document_Mode is
      BOM : constant String :=
        [Character'Val (16#EF#), Character'Val (16#BB#), Character'Val (16#BF#)];
      I : Natural := Source'First;
   begin
      if Source'Length >= 3 and then Source (I .. I + 2) = BOM then
         I := I + 3;
      end if;
      loop
         while I <= Source'Last and then Is_HTML_Space (Source (I)) loop
            I := I + 1;
         end loop;
         if I + 1 > Source'Last or else Source (I) /= '<' then
            return Quirks;
         end if;
         declare
            Rest : String renames Source (I .. Source'Last);
            Stop : Natural;
         begin
            if Starts_With (Rest, "<!doctype") then
               return Doctype_Mode (Source (I + 9 .. Source'Last));
            elsif Starts_With (Rest, "<!--") then
               --  <!--> and <!---> end where they start.
               if Starts_With (Source (I + 4 .. Source'Last), ">") then
                  Stop := I + 4;
               elsif Starts_With (Source (I + 4 .. Source'Last), "->") then
                  Stop := I + 5;
               else
                  Stop := Fix.Index (Source (I + 4 .. Source'Last), "-->");
                  Stop := (if Stop = 0 then 0 else Stop + 2);
               end if;
            elsif Rest (I + 1) = '!' or else Rest (I + 1) = '?' then
               --  A bogus comment, to the next >.
               Stop := Fix.Index (Source (I + 2 .. Source'Last), ">");
            else
               return Quirks;
            end if;
            if Stop = 0 then
               return Quirks;
            end if;
            I := Stop + 1;
         end;
      end loop;
   end Document_Mode_Of;

   function Extract_Tag_Name (S : String) return String is
      I : Positive := S'First;
      J : Natural := 0;
   begin
      while I <= S'Last and then Is_Whitespace (S (I)) loop
         I := I + 1;
      end loop;

      if I <= S'Last and then S (I) = '/' then
         I := I + 1;
      end if;

      J := I;
      while J <= S'Last loop
         exit when Is_Whitespace (S (J))
           or else S (J) = '/'
           or else S (J) = '>';
         J := J + 1;
      end loop;

      if I > S'Last or else J <= I then
         return "";
      end if;

      return Lower (S (I .. J - 1));
   end Extract_Tag_Name;

   function Is_Closing_Tag (S : String) return Boolean is
      I : Positive := S'First;
   begin
      while I <= S'Last and then Is_Whitespace (S (I)) loop
         I := I + 1;
      end loop;

      return I <= S'Last and then S (I) = '/';
   end Is_Closing_Tag;

   function Decode_Entities (S : String) return String;

   --  The value of attribute Name in a tag's text, character references
   --  decoded; Found False when the tag has none. An attribute written
   --  without a value is found, with value "".
   function Find_Attribute
     (Tag_Content : String;
      Name        : String;
      Found       : out Boolean) return String
   is
      Name_Low : constant String := Lower (Name);
      I        : Integer := Tag_Content'First;

      procedure Skip_Spaces is
      begin
         while I <= Tag_Content'Last and then Is_Whitespace (Tag_Content (I)) loop
            I := I + 1;
         end loop;
      end Skip_Spaces;

      function Read_Ident return String is
         Start : constant Integer := I;
      begin
         while I <= Tag_Content'Last loop
            exit when Is_Whitespace (Tag_Content (I))
              or else Tag_Content (I) = '='
              or else Tag_Content (I) = '>';
            I := I + 1;
         end loop;

         if Start > Tag_Content'Last or else I <= Start then
            return "";
         end if;

         return Lower (Tag_Content (Start .. I - 1));
      end Read_Ident;

      function Read_Value return String is
         Quote : Character;
         Start : Integer;
      begin
         if I > Tag_Content'Last then
            return "";
         end if;

         if Tag_Content (I) = '"' or else Tag_Content (I) = ''' then
            Quote := Tag_Content (I);
            I := I + 1;
            Start := I;
            while I <= Tag_Content'Last and then Tag_Content (I) /= Quote loop
               I := I + 1;
            end loop;

            if I <= Tag_Content'Last then
               return Tag_Content (Start .. I - 1);
            end if;

            return "";
         end if;

         Start := I;
         while I <= Tag_Content'Last loop
            exit when Is_Whitespace (Tag_Content (I)) or else Tag_Content (I) = '>';
            I := I + 1;
         end loop;

         if I <= Start then
            return "";
         end if;

         return Tag_Content (Start .. I - 1);
      end Read_Value;
   begin
      Found := False;
      while I <= Tag_Content'Last loop
         Skip_Spaces;
         exit when I > Tag_Content'Last;
         exit when Tag_Content (I) = '>';

         declare
            Key : constant String := Read_Ident;
         begin
            if Key'Length = 0 then
               I := I + 1;
            else
               Skip_Spaces;
               if I <= Tag_Content'Last and then Tag_Content (I) = '=' then
                  I := I + 1;
                  Skip_Spaces;
                  declare
                     Value : constant String := Read_Value;
                  begin
                     if Key = Name_Low then
                        Found := True;
                        return Decode_Entities (Value);
                     end if;
                  end;
               elsif Key = Name_Low then
                  Found := True;
                  return "";
               end if;
            end if;
         end;
      end loop;

      return "";
   exception
      when others =>
         Found := False;
         return "";
   end Find_Attribute;

   --  The value of attribute Name in a tag's text, or "" when it has none.
   function Extract_Attribute
     (Tag_Content : String;
      Name        : String) return String
   is
      Found : Boolean;
   begin
      return Find_Attribute (Tag_Content, Name, Found);
   end Extract_Attribute;

   --  A tag's text after its name: the attributes alone.
   function Attribute_Text (Raw_Tag : String) return String is
      I : Natural := Raw_Tag'First;
   begin
      while I <= Raw_Tag'Last and then Is_Whitespace (Raw_Tag (I)) loop
         I := I + 1;
      end loop;
      while I <= Raw_Tag'Last
        and then not Is_Whitespace (Raw_Tag (I))
        and then Raw_Tag (I) /= '/'
      loop
         I := I + 1;
      end loop;
      return Raw_Tag (I .. Raw_Tag'Last);
   end Attribute_Text;

   --  The HTML 4 named character references, sorted by name.
   type Named_Reference is record
      Name : String (1 .. 8);
      Last : Positive;
      Code : Natural;
   end record;

   function Named (Name : String; Code : Natural) return Named_Reference is
     ((Name => Name & [1 .. 8 - Name'Length => ' '], Last => Name'Length, Code => Code));

   Named_References : constant array (Positive range <>) of Named_Reference :=
     [Named ("AElig", 198), Named ("Aacute", 193), Named ("Acirc", 194),
      Named ("Agrave", 192), Named ("Alpha", 913), Named ("Aring", 197),
      Named ("Atilde", 195), Named ("Auml", 196), Named ("Beta", 914),
      Named ("Ccedil", 199), Named ("Chi", 935), Named ("Dagger", 8225),
      Named ("Delta", 916), Named ("ETH", 208), Named ("Eacute", 201),
      Named ("Ecirc", 202), Named ("Egrave", 200), Named ("Epsilon", 917),
      Named ("Eta", 919), Named ("Euml", 203), Named ("Gamma", 915),
      Named ("Iacute", 205), Named ("Icirc", 206), Named ("Igrave", 204),
      Named ("Iota", 921), Named ("Iuml", 207), Named ("Kappa", 922),
      Named ("Lambda", 923), Named ("Mu", 924), Named ("Ntilde", 209),
      Named ("Nu", 925), Named ("OElig", 338), Named ("Oacute", 211),
      Named ("Ocirc", 212), Named ("Ograve", 210), Named ("Omega", 937),
      Named ("Omicron", 927), Named ("Oslash", 216), Named ("Otilde", 213),
      Named ("Ouml", 214), Named ("Phi", 934), Named ("Pi", 928),
      Named ("Prime", 8243), Named ("Psi", 936), Named ("Rho", 929),
      Named ("Scaron", 352), Named ("Sigma", 931), Named ("THORN", 222),
      Named ("Tau", 932), Named ("Theta", 920), Named ("Uacute", 218),
      Named ("Ucirc", 219), Named ("Ugrave", 217), Named ("Upsilon", 933),
      Named ("Uuml", 220), Named ("Xi", 926), Named ("Yacute", 221),
      Named ("Yuml", 376), Named ("Zeta", 918), Named ("aacute", 225),
      Named ("acirc", 226), Named ("acute", 180), Named ("aelig", 230),
      Named ("agrave", 224), Named ("alefsym", 8501), Named ("alpha", 945),
      Named ("amp", 38), Named ("and", 8743), Named ("ang", 8736),
      Named ("aring", 229), Named ("asymp", 8776), Named ("atilde", 227),
      Named ("auml", 228), Named ("bdquo", 8222), Named ("beta", 946),
      Named ("brvbar", 166), Named ("bull", 8226), Named ("cap", 8745),
      Named ("ccedil", 231), Named ("cedil", 184), Named ("cent", 162),
      Named ("chi", 967), Named ("circ", 710), Named ("clubs", 9827),
      Named ("cong", 8773), Named ("copy", 169), Named ("crarr", 8629),
      Named ("cup", 8746), Named ("curren", 164), Named ("dArr", 8659),
      Named ("dagger", 8224), Named ("darr", 8595), Named ("deg", 176),
      Named ("delta", 948), Named ("diams", 9830), Named ("divide", 247),
      Named ("eacute", 233), Named ("ecirc", 234), Named ("egrave", 232),
      Named ("empty", 8709), Named ("emsp", 8195), Named ("ensp", 8194),
      Named ("epsilon", 949), Named ("equiv", 8801), Named ("eta", 951),
      Named ("eth", 240), Named ("euml", 235), Named ("euro", 8364),
      Named ("exist", 8707), Named ("fnof", 402), Named ("forall", 8704),
      Named ("frac12", 189), Named ("frac14", 188), Named ("frac34", 190),
      Named ("frasl", 8260), Named ("gamma", 947), Named ("ge", 8805),
      Named ("gt", 62), Named ("hArr", 8660), Named ("harr", 8596),
      Named ("hearts", 9829), Named ("hellip", 8230), Named ("iacute", 237),
      Named ("icirc", 238), Named ("iexcl", 161), Named ("igrave", 236),
      Named ("image", 8465), Named ("infin", 8734), Named ("int", 8747),
      Named ("iota", 953), Named ("iquest", 191), Named ("isin", 8712),
      Named ("iuml", 239), Named ("kappa", 954), Named ("lArr", 8656),
      Named ("lambda", 955), Named ("lang", 9001), Named ("laquo", 171),
      Named ("larr", 8592), Named ("lceil", 8968), Named ("ldquo", 8220),
      Named ("le", 8804), Named ("lfloor", 8970), Named ("lowast", 8727),
      Named ("loz", 9674), Named ("lrm", 8206), Named ("lsaquo", 8249),
      Named ("lsquo", 8216), Named ("lt", 60), Named ("macr", 175),
      Named ("mdash", 8212), Named ("micro", 181), Named ("middot", 183),
      Named ("minus", 8722), Named ("mu", 956), Named ("nabla", 8711),
      Named ("nbsp", 160), Named ("ndash", 8211), Named ("ne", 8800),
      Named ("ni", 8715), Named ("not", 172), Named ("notin", 8713),
      Named ("nsub", 8836), Named ("ntilde", 241), Named ("nu", 957),
      Named ("oacute", 243), Named ("ocirc", 244), Named ("oelig", 339),
      Named ("ograve", 242), Named ("oline", 8254), Named ("omega", 969),
      Named ("omicron", 959), Named ("oplus", 8853), Named ("or", 8744),
      Named ("ordf", 170), Named ("ordm", 186), Named ("oslash", 248),
      Named ("otilde", 245), Named ("otimes", 8855), Named ("ouml", 246),
      Named ("para", 182), Named ("part", 8706), Named ("permil", 8240),
      Named ("perp", 8869), Named ("phi", 966), Named ("pi", 960),
      Named ("piv", 982), Named ("plusmn", 177), Named ("pound", 163),
      Named ("prime", 8242), Named ("prod", 8719), Named ("prop", 8733),
      Named ("psi", 968), Named ("quot", 34), Named ("rArr", 8658),
      Named ("radic", 8730), Named ("rang", 9002), Named ("raquo", 187),
      Named ("rarr", 8594), Named ("rceil", 8969), Named ("rdquo", 8221),
      Named ("real", 8476), Named ("reg", 174), Named ("rfloor", 8971),
      Named ("rho", 961), Named ("rlm", 8207), Named ("rsaquo", 8250),
      Named ("rsquo", 8217), Named ("sbquo", 8218), Named ("scaron", 353),
      Named ("sdot", 8901), Named ("sect", 167), Named ("shy", 173),
      Named ("sigma", 963), Named ("sigmaf", 962), Named ("sim", 8764),
      Named ("spades", 9824), Named ("sub", 8834), Named ("sube", 8838),
      Named ("sum", 8721), Named ("sup", 8835), Named ("sup1", 185),
      Named ("sup2", 178), Named ("sup3", 179), Named ("supe", 8839),
      Named ("szlig", 223), Named ("tau", 964), Named ("there4", 8756),
      Named ("theta", 952), Named ("thetasym", 977), Named ("thinsp", 8201),
      Named ("thorn", 254), Named ("tilde", 732), Named ("times", 215),
      Named ("trade", 8482), Named ("uArr", 8657), Named ("uacute", 250),
      Named ("uarr", 8593), Named ("ucirc", 251), Named ("ugrave", 249),
      Named ("uml", 168), Named ("upsih", 978), Named ("upsilon", 965),
      Named ("uuml", 252), Named ("weierp", 8472), Named ("xi", 958),
      Named ("yacute", 253), Named ("yen", 165), Named ("yuml", 255),
      Named ("zeta", 950), Named ("zwj", 8205), Named ("zwnj", 8204)];

   --  What HTML decodes a numeric reference to 128 .. 159 as: the
   --  windows-1252 character there, or the code itself where that has
   --  none.
   Windows_1252 : constant array (128 .. 159) of Natural :=
     [16#20AC#, 16#81#, 16#201A#, 16#192#, 16#201E#, 16#2026#, 16#2020#,
      16#2021#, 16#2C6#, 16#2030#, 16#160#, 16#2039#, 16#152#, 16#8D#,
      16#17D#, 16#8F#, 16#90#, 16#2018#, 16#2019#, 16#201C#, 16#201D#,
      16#2022#, 16#2013#, 16#2014#, 16#2DC#, 16#2122#, 16#161#, 16#203A#,
      16#153#, 16#9D#, 16#17E#, 16#178#];

   Replacement_Character : constant := 16#FFFD#;

   function UTF_8 (Code : Natural) return String is
     (Ada.Strings.UTF_Encoding.Wide_Wide_Strings.Encode
        ([1 => Wide_Wide_Character'Val (Code)]));

   --  Character references: the HTML 4 names, case-sensitive, with the
   --  five XML ones in any case; and numeric ones, decimal or hex, to any
   --  Unicode scalar value. A reference that names nothing stays as
   --  written.
   function Decode_Entities (S : String) return String is
      Result : Unbounded_String := Null_Unbounded_String;
      I      : Positive := S'First;

      function Hex_Value (C : Character) return Integer is
      begin
         if C in '0' .. '9' then
            return Character'Pos (C) - Character'Pos ('0');
         elsif C in 'a' .. 'f' then
            return 10 + Character'Pos (C) - Character'Pos ('a');
         elsif C in 'A' .. 'F' then
            return 10 + Character'Pos (C) - Character'Pos ('A');
         else
            return -1;
         end if;
      end Hex_Value;

      --  The code a named reference stands for, or -1.
      function Named_Code (Name : String) return Integer is
      begin
         for R of Named_References loop
            if R.Name (1 .. R.Last) = Name then
               return R.Code;
            end if;
         end loop;

         if Name'Length > 4 then
            return -1;
         end if;

         declare
            Folded : constant String := Lower (Name);
         begin
            return (if Folded = "amp" then 38
                    elsif Folded = "lt" then 60
                    elsif Folded = "gt" then 62
                    elsif Folded = "quot" then 34
                    elsif Folded = "apos" then 39
                    else -1);
         end;
      end Named_Code;

      --  The code a numeric reference ("#65", "#x41") stands for, -1 when
      --  it is not one, or the replacement character when it names no
      --  Unicode scalar value.
      function Numeric_Code (Body_Text : String) return Integer is
         Hex   : constant Boolean :=
           Body_Text'Length > 1
           and then Body_Text (Body_Text'First) in 'x' | 'X';
         First : constant Positive := Body_Text'First + (if Hex then 1 else 0);
         Code  : Long_Long_Integer := 0;
      begin
         if First > Body_Text'Last then
            return -1;
         end if;
         for K in First .. Body_Text'Last loop
            declare
               D : constant Integer :=
                 (if Hex then Hex_Value (Body_Text (K))
                  elsif Body_Text (K) in '0' .. '9'
                  then Character'Pos (Body_Text (K)) - Character'Pos ('0')
                  else -1);
            begin
               if D < 0 then
                  return -1;
               end if;
               Code := Long_Long_Integer'Min
                 (16#110000#, Code * (if Hex then 16 else 10) + Long_Long_Integer (D));
            end;
         end loop;

         if Code = 0 or else Code > 16#10FFFF#
           or else Code in 16#D800# .. 16#DFFF#
         then
            return Replacement_Character;
         elsif Code in 128 .. 159 then
            return Windows_1252 (Integer (Code));
         end if;
         return Integer (Code);
      end Numeric_Code;
   begin
      while I <= S'Last loop
         if S (I) /= '&' then
            Append (Result, S (I));
            I := I + 1;
         else
            declare
               --  A reference is letters and digits after an optional #, and
               --  ends at a semicolon; the search stops at anything else.
               function Reference_End return Natural is
                  J : Positive := I + 1;
               begin
                  if J <= S'Last and then S (J) = '#' then
                     J := J + 1;
                  end if;
                  while J <= S'Last
                    and then S (J) in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9'
                  loop
                     J := J + 1;
                  end loop;
                  return (if J <= S'Last and then S (J) = ';' then J else 0);
               end Reference_End;

               Semi : constant Natural := Reference_End;
               Code : Integer := -1;
            begin
               if Semi > I + 1 then
                  declare
                     Ref_Text : String renames S (I + 1 .. Semi - 1);
                  begin
                     Code :=
                       (if Ref_Text (Ref_Text'First) = '#'
                        then Numeric_Code (Ref_Text (Ref_Text'First + 1 .. Ref_Text'Last))
                        else Named_Code (Ref_Text));
                  end;
               end if;

               if Code >= 0 then
                  Append (Result, UTF_8 (Code));
                  I := Semi + 1;
               else
                  Append (Result, '&');
                  I := I + 1;
               end if;
            end;
         end if;
      end loop;

      return To_String (Result);
   end Decode_Entities;

   procedure Append_Child
     (Self         : in out Html_View;
      Parent_Index : Positive;
      Child_Index  : Positive)
   is
      Position : Natural;
   begin
      --  In place: a copy of the parent would copy all its children.
      declare
         Parent_Node : Node renames Self.Nodes.Reference (Parent_Index).Element.all;
      begin
         if Parent_Node.Kind /= Element_Node then
            return;
         end if;
         Parent_Node.Children.Append (Natural (Child_Index));
         Position := Parent_Node.Children.Last_Index;
      end;
      Self.Nodes (Child_Index).Position := Position;
   end Append_Child;

   function Append_Element_Node
     (Self   : in out Html_View;
      Parent : Natural;
      Tag    : String;
      Attrs  : Element_Attributes) return Positive
   is
      Idx : Positive;
   begin
      Self.Nodes.Append
        (New_Item =>
           Node'
             (Kind     => Element_Node,
              Parent   => Parent,
              Position => 0,
              Generated => False,
              Tag_Name => To_Unbounded_String (Lower (Tag)),
              Attrs    => Attrs,
              Children => <>));

      Idx := Positive (Self.Nodes.Last_Index);

      if Parent > 0 then
         Append_Child (Self, Positive (Parent), Idx);
      end if;

      return Idx;
   end Append_Element_Node;

   procedure Append_Text_Node
     (Self         : in out Html_View;
      Parent_Index : Positive;
      S            : String)
   is
      Decoded : constant String := Decode_Entities (S);
      Idx     : Positive;
   begin
      if Decoded'Length = 0 or else Natural (Self.Nodes.Length) >= Max_Document_Nodes then
         return;
      end if;

      Self.Nodes.Append
        (New_Item =>
           Node'
             (Kind   => Text_Node,
              Parent => Natural (Parent_Index),
              Position => 0,
              Generated => False,
              Text   => To_Unbounded_String (Decoded)));
      Idx := Positive (Self.Nodes.Last_Index);
      Append_Child (Self, Parent_Index, Idx);
   end Append_Text_Node;

   procedure Append_Break_Node
     (Self         : in out Html_View;
      Parent_Index : Positive)
   is
      Idx : Positive;
   begin
      if Natural (Self.Nodes.Length) >= Max_Document_Nodes then
         return;
      end if;
      Self.Nodes.Append
        (New_Item =>
           Node'
             (Kind   => Break_Node,
              Parent => Natural (Parent_Index),
              Position => 0, Generated => False));
      Idx := Positive (Self.Nodes.Last_Index);
      Append_Child (Self, Parent_Index, Idx);
   end Append_Break_Node;

   function Default_Content_Style return Style_Rules is
   begin
      return
        (Display => Set (Inline),
         others => <>);
   end Default_Content_Style;

   --  The rules a tag starts from before any sheet, by kind.
   type Tag_Default is
     (Inline_Default, Block_Default, Img_Default, Pre_Default, UL_Default,
      OL_Default, Center_Default, Caption_Default, Table_Default, Row_Default,
      Sub_Default, Sup_Default, Quirks_Table_Default);

   function Tag_Default_Of (Tag : String) return Tag_Default is
   begin
      --  Lists: structural marker type and position defaults
      if Tag = "ul" then
         return UL_Default;
      elsif Tag = "ol" then
         return OL_Default;

      --  Center: structural text-align default
      elsif Tag = "center" then
         return Center_Default;

      --  Block elements
      elsif Tag = "html"
        or else Tag = "body"
        or else Tag = "div"
        or else Tag = "p"
        or else Tag = "h1"
        or else Tag = "h2"
        or else Tag = "h3"
        or else Tag = "h4"
        or else Tag = "h5"
        or else Tag = "h6"
        or else Tag = "li"
        or else Tag = "hr"
        or else Tag = "blockquote"
        or else Tag = "dl"
        or else Tag = "dt"
        or else Tag = "dd"
        or else Tag = "section"
        or else Tag = "article"
        or else Tag = "header"
        or else Tag = "footer"
        or else Tag = "nav"
        or else Tag = "main"
        or else Tag = "aside"
        or else Tag = "figure"
        or else Tag = "figcaption"
        or else Tag = "details"
        or else Tag = "summary"
      then
         return Block_Default;

      --  A table's caption wraps to the table's width.
      elsif Tag = "caption" then
         return Caption_Default;

      --  A table is as wide as its content unless told otherwise.
      elsif Tag = "table" then
         return Table_Default;

      --  Pre: block with whitespace preservation (structural, not visual)
      elsif Tag = "pre" then
         return Pre_Default;

      --  Table parts. Rows and their groups centre their cells' content
      --  by default, which cells inherit.
      elsif Tag = "tr" or else Tag = "tbody" or else Tag = "thead" or else Tag = "tfoot" then
         return Row_Default;
      elsif Tag = "td" or else Tag = "th" then
         return Block_Default;

      --  Subscripts and superscripts sit off the baseline; their size is
      --  the stylesheet's.
      elsif Tag = "sub" then
         return Sub_Default;
      elsif Tag = "sup" then
         return Sup_Default;

      --  Inline-block elements (atomic inline boxes)
      elsif Tag = "img" or else Tag = "svg" then
         return Img_Default;

      --  Inline elements, and unknown tags
      else
         return Inline_Default;
      end if;
   end Tag_Default_Of;

   function Default_Rules (Kind : Tag_Default) return Style_Rules is
     (case Kind is
         when Inline_Default  => Default_Content_Style,
         when Block_Default   => (Display => Set (Block), others => <>),
         when Img_Default     => (Display => Set (Inline_Block), others => <>),
         when Pre_Default     =>
           (Display     => Set (Block),
            White_Space => Set (WS_Pre_Wrap),
            others      => <>),
         when UL_Default      =>
           (Display             => Set (Block),
            List_Style_Type     => Set ((Kind => List_Style_Disc)),
            List_Style_Position => Set (List_Outside),
            others              => <>),
         when OL_Default      =>
           (Display             => Set (Block),
            List_Style_Type     => Set ((Kind => List_Style_Decimal)),
            List_Style_Position => Set (List_Outside),
            others              => <>),
         when Center_Default  =>
           (Display    => Set (Block),
            Text_Align => Set (Text_Center),
            others     => <>),
         when Caption_Default => (Display => Set (Table_Caption), others => <>),
         when Table_Default   => (Display => Set (Table), others => <>),
         --  In quirks mode a table inherits none of these: HTML's
         --  rendering section sets them to their initial values.
         when Quirks_Table_Default =>
           (Display     => Set (Table),
            Font_Size   => Set_Font (Default_Font_Size),
            Font_Weight => Set (Default_Font_Weight),
            Font_Style  => Set (Default_Font_Style),
            Line_Height => Set (Default_Line_Height),
            White_Space => Set (Default_White_Space),
            Text_Align  => Opt_Text_Align.Val (Default_Text_Align),
            others      => <>),
         when Row_Default     =>
           (Display        => Set (Block),
            Vertical_Align => Set (VA_Middle),
            others         => <>),
         when Sub_Default     =>
           (Display        => Set (Inline),
            Vertical_Align => Set (VA_Sub),
            others         => <>),
         when Sup_Default     =>
           (Display        => Set (Inline),
            Vertical_Align => Set (VA_Super),
            others         => <>));

   function Tag_Default_Style (Tag : String) return Style_Rules is
     (Default_Rules (Tag_Default_Of (Tag)));

   --  Default_Rules as slots, each made on first use.
   Default_Slots      : array (Tag_Default) of Rule_Slots;
   Default_Slots_Made : array (Tag_Default) of Boolean := [others => False];

   function Tag_Default_Slots (Tag : String; Quirks : Boolean := False) return Rule_Slots is
      Kind : constant Tag_Default :=
        (if Quirks and then Tag = "table" then Quirks_Table_Default else Tag_Default_Of (Tag));
   begin
      if not Default_Slots_Made (Kind) then
         Default_Slots (Kind) := Slots_Of (Default_Rules (Kind));
         Default_Slots_Made (Kind) := True;
      end if;
      return Default_Slots (Kind);
   end Tag_Default_Slots;

   --  A style attribute's declarations, and its !important ones apart.
   --  A style attribute's declarations, parsed once per text.
   function Inline_Style
     (Self        : in out Html_View;
      Inline_Text : String) return Inline_Style_Cache_Entry
   is
      Key    : constant String := Trimmed (Inline_Text);
      Tmp    : Adi.CSS_Parser.Rule_Sheet;
      Ok     : Boolean := True;
      Result : Inline_Style_Cache_Entry;
   begin
      if Key'Length = 0 then
         return Result;
      end if;

      declare
         Position : constant Inline_Style_Cache_Maps.Cursor :=
           Self.Inline_Style_Cache.Find (Key);
      begin
         if Inline_Style_Cache_Maps.Has_Element (Position) then
            return Self.Inline_Style_Cache (Position);
         end if;
      end;

      declare
         --  Built on the heap: an attribute may be as large as its page.
         Sheet : Unbounded_String := To_Unbounded_String (".__inline__ { ");
      begin
         Append (Sheet, Key);
         Append (Sheet, " }");
         Adi.CSS_Parser.Load_Rules (Tmp, To_String (Sheet), Ok, Report => False);
      end;

      if Ok then
         for I in 1 .. Adi.CSS_Parser.Written_Count (Tmp) loop
            if Adi.CSS_Parser.Written_Important (Tmp, I) then
               Result.Important :=
                 Merge (Result.Important, Slots_Of (Adi.CSS_Parser.Written_Rules (Tmp, I)));
               Result.Important_Customs.Append (Adi.CSS_Parser.Written_Customs (Tmp, I));
               Result.Important_Pending.Append (Adi.CSS_Parser.Written_Pending (Tmp, I));
            else
               Result.Rules :=
                 Merge (Result.Rules, Slots_Of (Adi.CSS_Parser.Written_Rules (Tmp, I)));
               Result.Customs.Append (Adi.CSS_Parser.Written_Customs (Tmp, I));
               Result.Pending.Append (Adi.CSS_Parser.Written_Pending (Tmp, I));
            end if;
         end loop;
      else
         Adi.Log.Debug ("Html_View: inline style parse failed: "
                        & Key (Key'First .. Natural'Min (Key'Last, Key'First + 79)));
      end if;

      Self.Inline_Style_Cache.Insert (Key, Result);
      return Result;
   end Inline_Style;

   --  What an element without a style attribute has of one.
   No_Inline_Style : constant Inline_Style_Cache_Entry := (others => <>);

   --  An HTML dimension attribute: digits with an optional fraction, then
   --  an optional `%`, after leading whitespace; anything after is
   --  ignored. No leading digit yields Unset, and so does zero when
   --  Nonzero (HTML's "rules for parsing nonzero dimension values").
   function Dimension_Attribute
     (S : String; Nonzero : Boolean := False) return Opt_Size.Optional
   is
      I     : Integer := S'First;
      Value : Float := 0.0;
      Place : Float := 0.1;
   begin
      while I <= S'Last and then Is_Whitespace (S (I)) loop
         I := I + 1;
      end loop;

      if I > S'Last or else S (I) not in '0' .. '9' then
         return Opt_Size.Unset;
      end if;

      while I <= S'Last and then S (I) in '0' .. '9' loop
         Value := Float'Min
           (Max_Attribute_Value,
            Value * 10.0 + Float (Character'Pos (S (I)) - Character'Pos ('0')));
         I := I + 1;
      end loop;

      if I <= S'Last and then S (I) = '.' then
         I := I + 1;
         while I <= S'Last and then S (I) in '0' .. '9' loop
            Value := Value + Place * Float (Character'Pos (S (I)) - Character'Pos ('0'));
            Place := Place / 10.0;
            I := I + 1;
         end loop;
      end if;

      if Nonzero and then Value = 0.0 then
         return Opt_Size.Unset;
      elsif I <= S'Last and then S (I) = '%' then
         return Set (Size (Pct (Value)));
      end if;
      return Set (Size (Px (Value)));
   end Dimension_Attribute;

   --  HTML's rules for parsing non-negative integers: whitespace, an
   --  optional sign, digits; anything after is ignored. False for no
   --  digits or a value below zero.
   function Integer_Attribute (S : String; Value : out Natural) return Boolean is
      I        : Integer := S'First;
      Negative : Boolean := False;
      V        : Float := 0.0;
   begin
      Value := 0;
      while I <= S'Last and then Is_Whitespace (S (I)) loop
         I := I + 1;
      end loop;
      if I <= S'Last and then S (I) in '+' | '-' then
         Negative := S (I) = '-';
         I := I + 1;
      end if;
      if I > S'Last or else S (I) not in '0' .. '9' then
         return False;
      end if;
      while I <= S'Last and then S (I) in '0' .. '9' loop
         V := Float'Min
           (Max_Attribute_Value,
            V * 10.0 + Float (Character'Pos (S (I)) - Character'Pos ('0')));
         I := I + 1;
      end loop;
      if Negative and then V > 0.0 then
         return False;
      end if;
      Value := Natural (V);
      return True;
   end Integer_Attribute;

   function Hex_Digit (C : Character) return Natural is
     (case C is
         when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
         when 'a' .. 'f' => Character'Pos (C) - Character'Pos ('a') + 10,
         when 'A' .. 'F' => Character'Pos (C) - Character'Pos ('A') + 10,
         when others     => 0);

   function Is_Hex (C : Character) return Boolean is
     (C in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F');

   --  HTML's rules for parsing a legacy colour value (bgcolor, text,
   --  color, ...): a named colour, #rgb, or else any text read leniently
   --  as hex digits, past Max_Legacy_Color_Length ignored. False for
   --  none or transparent.
   function Legacy_Color (Value : String; Result : out Color_Value) return Boolean
   is
      First : Natural := Value'First;
      Last  : Natural := Value'Last;
      Name  : Named_Color;
      --  Room for the digits and what pads them to a multiple of three.
      Buf   : String (1 .. Max_Legacy_Color_Length + 2);
      N     : Natural := 0;

      procedure Put (C : Character) is
      begin
         if N < Max_Legacy_Color_Length then
            N := N + 1;
            Buf (N) := C;
         end if;
      end Put;
   begin
      Result := Default_Color;
      if Value'Length = 0 then
         return False;
      end if;
      while First <= Last and then Is_HTML_Space (Value (First)) loop
         First := First + 1;
      end loop;
      while Last >= First and then Is_HTML_Space (Value (Last)) loop
         Last := Last - 1;
      end loop;

      declare
         T : String renames Value (First .. Last);
      begin
         if T'Length = 11 and then Lower (T) = "transparent" then
            return False;
         end if;
         if T'Length in 3 .. 20
           and then Adi.CSS_Styles.Parse_Named_Color (T, Name)
           and then Name not in Transparent | Inherit | Current_Color
         then
            Result := C (Name);
            return True;
         end if;
         if T'Length = 4 and then T (T'First) = '#'
           and then (for all K in T'First + 1 .. T'Last => Is_Hex (T (K)))
         then
            Result := RGB (Hex_Digit (T (T'First + 1)) * 17,
                           Hex_Digit (T (T'First + 2)) * 17,
                           Hex_Digit (T (T'First + 3)) * 17);
            return True;
         end if;

         --  A code point past U+FFFF is two zeros, any other non-ASCII
         --  one is one non-digit, so one zero.
         for K in T'Range loop
            exit when N >= Max_Legacy_Color_Length;
            declare
               B : constant Natural := Character'Pos (T (K));
            begin
               if B < 16#80# then
                  Put (T (K));
               elsif B in 16#F0# .. 16#F7# then
                  Put ('0');
                  Put ('0');
               elsif B not in 16#80# .. 16#BF# then
                  Put ('0');
               end if;
            end;
         end loop;
      end;

      declare
         Start : Positive := 1;
      begin
         if N >= 1 and then Buf (1) = '#' then
            Start := 2;
         end if;
         for K in Start .. N loop
            if not Is_Hex (Buf (K)) then
               Buf (K) := '0';
            end if;
         end loop;
         while N - Start + 1 = 0 or else (N - Start + 1) mod 3 /= 0 loop
            N := N + 1;
            Buf (N) := '0';
         end loop;

         declare
            Len  : constant Positive := (N - Start + 1) / 3;
            Skip : Natural := Natural'Max (0, Len - 8);
            Keep : Natural;

            function Component (Index : Natural) return Natural is
               From : constant Positive := Start + Index * Len + Skip;
               V    : Natural := 0;
            begin
               for K in From .. From + Keep - 1 loop
                  V := V * 16 + Hex_Digit (Buf (K));
               end loop;
               return V;
            end Component;
         begin
            Keep := Len - Skip;
            --  Leading zeros common to all three go, while more than two
            --  digits are left; then two are kept.
            while Keep > 2
              and then Buf (Start + Skip) = '0'
              and then Buf (Start + Len + Skip) = '0'
              and then Buf (Start + 2 * Len + Skip) = '0'
            loop
               Skip := Skip + 1;
               Keep := Keep - 1;
            end loop;
            Keep := Natural'Min (Keep, 2);
            Result := RGB (Component (0), Component (1), Component (2));
            return True;
         end;
      end;
   end Legacy_Color;

   --  HTML's rules for parsing a legacy font size (font's size): 1 to 7,
   --  or relative to 3 with a sign; as the CSS absolute size keywords
   --  x-small to xxx-large, in pixels.
   function Legacy_Font_Size (S : String; Size_Px : out Natural) return Boolean is
      Sizes : constant array (1 .. 7) of Natural := [10, 13, 16, 18, 24, 32, 48];
      I     : Integer := S'First;
      Sign  : Character := ' ';
      V     : Natural := 0;
   begin
      Size_Px := 0;
      while I <= S'Last and then Is_HTML_Space (S (I)) loop
         I := I + 1;
      end loop;
      if I <= S'Last and then S (I) in '+' | '-' then
         Sign := S (I);
         I := I + 1;
      end if;
      if I > S'Last or else S (I) not in '0' .. '9' then
         return False;
      end if;
      while I <= S'Last and then S (I) in '0' .. '9' loop
         V := Natural'Min (100, V * 10 + Character'Pos (S (I)) - Character'Pos ('0'));
         I := I + 1;
      end loop;
      declare
         Level : constant Integer :=
           (case Sign is when '+' => 3 + V, when '-' => 3 - V, when others => V);
      begin
         Size_Px := Sizes (Integer'Max (1, Integer'Min (7, Level)));
      end;
      return True;
   end Legacy_Font_Size;

   ---------------------------------------------------------------------------
   --  The document as Adi.HTML_Selectors reads it. Element 1, the parse
   --  root, stands for body, under an html element numbered one past the
   --  last node.
   ---------------------------------------------------------------------------

   type View_Document (View : not null access constant Html_View) is
     new Adi.HTML_Selectors.Document with null record;

   overriding function Tag_Of (D : View_Document; E : Positive) return String;
   overriding function Id_Of (D : View_Document; E : Positive) return String;
   overriding function Has_Class
     (D : View_Document; E : Positive; Name : String) return Boolean;
   overriding function Attribute_Of
     (D : View_Document; E : Positive; Name : String; Found : out Boolean)
      return String;
   overriding function Parent_Of (D : View_Document; E : Positive) return Natural;
   overriding function Previous_Sibling_Of
     (D : View_Document; E : Positive) return Natural;
   overriding function Next_Sibling_Of
     (D : View_Document; E : Positive) return Natural;
   overriding function In_State
     (D : View_Document; E : Positive; State : Adi.HTML_Selectors.Dynamic_State)
      return Boolean;
   overriding function Has_No_Children (D : View_Document; E : Positive) return Boolean;
   overriding function First_Child_Of (D : View_Document; E : Positive) return Natural;
   overriding function Is_Right_To_Left (D : View_Document; E : Positive) return Boolean;

   --  Past the last node. Generated nodes, appended during a layout,
   --  move it: a cascade taken for element 1 is good for the node count
   --  it was taken at, which Drop_Generated restores before each layout.
   function Html_Element (D : View_Document'Class) return Positive is
     (Natural (D.View.Nodes.Length) + 1);

   overriding function Tag_Of (D : View_Document; E : Positive) return String is
     (if E = Html_Element (D) then "html"
      elsif E = 1 then "body"
      else To_String (D.View.Nodes (E).Tag_Name));

   overriding function Id_Of (D : View_Document; E : Positive) return String is
     (if E >= Html_Element (D) then ""
      else Trimmed (To_String (D.View.Nodes (E).Attrs.Id_Attr)));

   overriding function Has_Class
     (D : View_Document; E : Positive; Name : String) return Boolean
   is
   begin
      if E >= Html_Element (D) then
         return False;
      end if;
      declare
         Value : constant String := To_String (D.View.Nodes (E).Attrs.Class_Attr);
         I     : Natural := Value'First;
      begin
         while I <= Value'Last loop
            while I <= Value'Last and then Is_Whitespace (Value (I)) loop
               I := I + 1;
            end loop;
            declare
               Start : constant Natural := I;
            begin
               while I <= Value'Last and then not Is_Whitespace (Value (I)) loop
                  I := I + 1;
               end loop;
               if I > Start and then Lower (Value (Start .. I - 1)) = Name then
                  return True;
               end if;
            end;
         end loop;
         return False;
      end;
   end Has_Class;

   overriding function Attribute_Of
     (D : View_Document; E : Positive; Name : String; Found : out Boolean)
      return String
   is
   begin
      Found := False;
      if E >= Html_Element (D) then
         return "";
      end if;
      declare
         Value : constant String :=
           Find_Attribute (To_String (D.View.Nodes (E).Attrs.Raw_Attrs), Name, Found);
      begin
         --  A details element's open is its state, which a click turns.
         if Name'Length = 4 and then Lower (Name) = "open"
           and then not D.View.Details.Is_Empty
           and then D.View.Details.Contains (E)
         then
            declare
               State : constant Details_State := D.View.Details.Element (E);
            begin
               Found := State.Open;
               return (if State.Open and then State.Written_Open then Value else "");
            end;
         end if;
         return Value;
      end;
   end Attribute_Of;

   overriding function Parent_Of (D : View_Document; E : Positive) return Natural is
     (if E >= Html_Element (D) then 0
      elsif E = 1 then Html_Element (D)
      else D.View.Nodes (E).Parent);

   --  The element sibling Step away from E among its parent's children.
   function Element_Sibling
     (D : View_Document'Class; E : Positive; Step : Integer) return Natural
   is
   begin
      if E = 1 or else E >= Html_Element (D) then
         return 0;
      end if;
      declare
         Kids : Node_Index_Vectors.Vector renames
           D.View.Nodes (D.View.Nodes (E).Parent).Children;
         K    : Integer := D.View.Nodes (E).Position;
      begin
         if K = 0 then
            return 0;
         end if;
         loop
            K := K + Step;
            exit when K < Kids.First_Index or else K > Kids.Last_Index;
            if Kids (K) > 0 and then D.View.Nodes (Kids (K)).Kind = Element_Node then
               return Kids (K);
            end if;
         end loop;
         return 0;
      end;
   end Element_Sibling;

   overriding function Previous_Sibling_Of
     (D : View_Document; E : Positive) return Natural is
     (Element_Sibling (D, E, -1));

   overriding function Next_Sibling_Of
     (D : View_Document; E : Positive) return Natural is
     (Element_Sibling (D, E, +1));

   --  The html element above body holds only body.
   overriding function First_Child_Of (D : View_Document; E : Positive) return Natural is
   begin
      if E = Html_Element (D) then
         return 1;
      elsif E > Html_Element (D) then
         return 0;
      end if;
      for K of D.View.Nodes (E).Children loop
         if K > 0 and then D.View.Nodes (K).Kind = Element_Node then
            return K;
         end if;
      end loop;
      return 0;
   end First_Child_Of;

   --  The html element above body holds it.
   overriding function Has_No_Children (D : View_Document; E : Positive) return Boolean is
     (E <= Natural (D.View.Nodes.Length)
      and then D.View.Nodes (E).Kind = Element_Node
      and then D.View.Nodes (E).Children.Is_Empty);

   --  The hovered or pressed element, and every element it is inside.
   overriding function In_State
     (D : View_Document; E : Positive; State : Adi.HTML_Selectors.Dynamic_State)
      return Boolean
   is
      use type Adi.HTML_Selectors.Dynamic_State;
      P : Natural :=
        (if State /= Adi.HTML_Selectors.Hovered then D.View.Active_Node
         elsif Get_States (D.View.all) (State_Hovered) then D.View.Hovered_Node
         else 0);
   begin
      while P /= 0 loop
         if P = E then
            return True;
         end if;
         P := Parent_Of (D, P);
      end loop;
      return False;
   end In_State;

   --  The time from Start to now.
   function Since (Start : Adi.Clock.Time) return Duration is
     (Adi.Clock.To_Duration (Adi.Clock."-" (Adi.Clock.Now, Start)));

   --  The names of the attributes a start tag's text holds, lower case.
   procedure Each_Attribute_Name
     (Tag_Content : String;
      Process     : not null access procedure (Name : String))
   is
      I : Integer := Tag_Content'First;

      procedure Skip_Spaces is
      begin
         while I <= Tag_Content'Last and then Is_Whitespace (Tag_Content (I)) loop
            I := I + 1;
         end loop;
      end Skip_Spaces;
   begin
      while I <= Tag_Content'Last loop
         Skip_Spaces;
         exit when I > Tag_Content'Last or else Tag_Content (I) = '>';
         declare
            Start : constant Integer := I;
         begin
            while I <= Tag_Content'Last
              and then not Is_Whitespace (Tag_Content (I))
              and then Tag_Content (I) /= '='
              and then Tag_Content (I) /= '>'
            loop
               I := I + 1;
            end loop;
            if I = Start then
               I := I + 1;
            else
               Process (Lower (Tag_Content (Start .. I - 1)));
               Skip_Spaces;
               --  Past its value.
               if I <= Tag_Content'Last and then Tag_Content (I) = '=' then
                  I := I + 1;
                  Skip_Spaces;
                  if I <= Tag_Content'Last
                    and then (Tag_Content (I) = '"' or else Tag_Content (I) = ''')
                  then
                     declare
                        Quote : constant Character := Tag_Content (I);
                     begin
                        I := I + 1;
                        while I <= Tag_Content'Last and then Tag_Content (I) /= Quote loop
                           I := I + 1;
                        end loop;
                        I := I + 1;
                     end;
                  else
                     while I <= Tag_Content'Last
                       and then not Is_Whitespace (Tag_Content (I))
                       and then Tag_Content (I) /= '>'
                     loop
                        I := I + 1;
                     end loop;
                  end if;
               end if;
            end if;
         end;
      end loop;
   end Each_Attribute_Name;

   function Ancestor_Key
     (Kind : Adi.HTML_Selectors.Name_Kind; Name : String) return Ada.Containers.Hash_Type is
     (Ada.Strings.Hash
        ((case Kind is
             when Adi.HTML_Selectors.Tag_Name   => "t:",
             when Adi.HTML_Selectors.Id_Name    => "i:",
             when Adi.HTML_Selectors.Class_Name => "c:") & Name));

   --  Key's two bits added to S.
   procedure Mark (S : in out Name_Signature; Key : Ada.Containers.Hash_Type) is
      use type Interfaces.Unsigned_64;
      K      : constant Interfaces.Unsigned_64 := Interfaces.Unsigned_64 (Key);
      First  : constant Natural := Natural (K mod 256);
      Second : constant Natural := Natural ((K / 256) mod 256);
   begin
      S (First / 64) := S (First / 64) or Interfaces.Shift_Left (1, First mod 64);
      S (Second / 64) := S (Second / 64) or Interfaces.Shift_Left (1, Second mod 64);
   end Mark;

   function Covers (Have, Need : Name_Signature) return Boolean is
     (for all W in Name_Signature'Range => Interfaces."=" (Interfaces."and" (Have (W), Need (W)), Need (W)));

   --  The rules of Index matching element E, by specificity and then by
   --  the order written, normal and !important alike: each element is
   --  searched once, and its rules then taken in two parts.
   function Matching_Rules
     (Self  : Html_View;
      E     : Positive;
      Index : Rule_Index) return Rule_Index_Vectors.Vector
   is
      Doc   : View_Document (Self'Unrestricted_Access);
      Tag   : constant String := Lower (Doc.Tag_Of (E));
      Id    : constant String := Lower (Doc.Id_Of (E));
      Real  : constant Boolean := E <= Natural (Self.Nodes.Length);
      Class_Value : constant String :=
        (if Real then Lower (To_String (Self.Nodes (E).Attrs.Class_Attr)) else "");
      Hits : Rule_Index_Vectors.Vector;
      --  The names E's ancestors carry.
      Present : Name_Signature := [others => 0];

      procedure Try (Rules : Rule_Index_Vectors.Vector) is
      begin
         for R of Rules loop
            if Covers (Present, Self.Sheet_Rules (R).Ancestors)
              and then Adi.HTML_Selectors.Matches (Self.Sheet_Rules (R).Selector, Doc, E)
            then
               Hits.Append (R);
            end if;
         end loop;
      end Try;

      procedure Add (Map : Rule_Buckets.Map; Key : String) is
         Position : constant Rule_Buckets.Cursor :=
           (if Key = "" then Rule_Buckets.No_Element else Map.Find (Key));
      begin
         if Rule_Buckets.Has_Element (Position) then
            Try (Map.Constant_Reference (Position));
         end if;
      end Add;

      procedure Add_Attribute (Name : String) is
      begin
         Add (Index.By_Attribute, Name);
      end Add_Attribute;

      function Before (L, R : Positive) return Boolean is
        (Adi.HTML_Selectors."<" (Self.Sheet_Rules (L).Weight, Self.Sheet_Rules (R).Weight)
         or else (not Adi.HTML_Selectors."<" (Self.Sheet_Rules (R).Weight,
                                              Self.Sheet_Rules (L).Weight)
                  and then L < R));

      package Sort_Hits is new Rule_Index_Vectors.Generic_Sorting ("<" => Before);
      Unique : Rule_Index_Vectors.Vector;
   begin
      declare
         P : Natural := Doc.Parent_Of (E);
      begin
         while P /= 0 loop
            Mark (Present, Ancestor_Key (Adi.HTML_Selectors.Tag_Name, Lower (Doc.Tag_Of (P))));
            if Doc.Id_Of (P) /= "" then
               Mark (Present, Ancestor_Key (Adi.HTML_Selectors.Id_Name, Lower (Doc.Id_Of (P))));
            end if;
            if P <= Natural (Self.Nodes.Length) then
               declare
                  Classes : constant String := Lower (To_String (Self.Nodes (P).Attrs.Class_Attr));
                  I       : Natural := Classes'First;
               begin
                  while I <= Classes'Last loop
                     while I <= Classes'Last and then Is_Whitespace (Classes (I)) loop
                        I := I + 1;
                     end loop;
                     declare
                        Start : constant Natural := I;
                     begin
                        while I <= Classes'Last and then not Is_Whitespace (Classes (I)) loop
                           I := I + 1;
                        end loop;
                        if I > Start then
                           Mark (Present,
                                 Ancestor_Key (Adi.HTML_Selectors.Class_Name, Classes (Start .. I - 1)));
                        end if;
                     end;
                  end loop;
               end;
            end if;
            P := Doc.Parent_Of (P);
         end loop;
      end;

      Try (Index.Any);
      Add (Index.By_Tag, Tag);
      Add (Index.By_Id, Id);
      declare
         I : Natural := Class_Value'First;
      begin
         while I <= Class_Value'Last loop
            while I <= Class_Value'Last and then Is_Whitespace (Class_Value (I)) loop
               I := I + 1;
            end loop;
            declare
               Start : constant Natural := I;
            begin
               while I <= Class_Value'Last and then not Is_Whitespace (Class_Value (I)) loop
                  I := I + 1;
               end loop;
               if I > Start then
                  Add (Index.By_Class, Class_Value (Start .. I - 1));
               end if;
            end;
         end loop;
      end;
      if Real and then not Index.By_Attribute.Is_Empty then
         Each_Attribute_Name
           (To_String (Self.Nodes (E).Attrs.Raw_Attrs), Add_Attribute'Access);
         --  A details element opened by a click, its tag without open.
         if not Self.Details.Is_Empty and then Self.Details.Contains (E)
           and then Self.Details.Element (E).Open
           and then not Self.Details.Element (E).Written_Open
         then
            Add_Attribute ("open");
         end if;
      end if;

      --  A class or an attribute written twice files its rules twice.
      Sort_Hits.Sort (Hits);
      for R of Hits loop
         if Unique.Is_Empty or else Unique.Last_Element /= R then
            Unique.Append (R);
         end if;
      end loop;
      return Unique;
   end Matching_Rules;

   --  The custom properties of set Id.
   --  No set but the initial one, which is set 1 and what 0 names.
   procedure Reset_Custom_Sets (Self : in out Html_View) is
      Bytes : Natural := 0;
   begin
      for Position in Self.Initial_Customs.Iterate loop
         Bytes := Bytes + Custom_Entry_Bytes + Adi.CSS_Parser.Custom_Property_Maps.Key (Position)'Length
           + Length (Adi.CSS_Parser.Custom_Property_Maps.Element (Position));
      end loop;
      Self.Custom_Sets.Clear;
      Self.Custom_Sets.Append (Self.Initial_Customs);
      Self.Custom_Set_Bytes.Clear;
      Self.Custom_Set_Bytes.Append (Bytes);
      Self.Custom_Total := Natural'Min (Bytes, Max_Custom_Total_Bytes);
   end Reset_Custom_Sets;

   --  Set Id, read in place: a set can hold thousands of properties.
   function Values_Ref (Self : aliased Html_View; Id : Natural)
     return Custom_Set_Vectors.Constant_Reference_Type is
     (Self.Custom_Sets.Constant_Reference (Natural'Max (1, Id)));

   --  A declaration naming a var(), its var()s replaced from Values and
   --  then read. One Values cannot settle, or that would pass
   --  Max_Var_Length replaced, is unset, as CSS has a value invalid where
   --  it is computed.
   function Resolved_Rules
     (Self   : in out Html_View;
      D      : Adi.CSS_Parser.Declaration;
      Values : Adi.CSS_Parser.Custom_Property_Maps.Map) return Style_Rules
   is
      Name : constant String := To_String (D.Name);
      Fits : Boolean;
      Text : constant String := Adi.CSS_Parser.Substitute_Vars (To_String (D.Value), Values, Fits);
      Key  : constant String := Name & ":" & Text;
      Position : constant Declaration_Rule_Maps.Cursor := Self.Declaration_Cache.Find (Key);
   begin
      if not Fits then
         return Adi.CSS_Parser.Declaration_Rules (Name, "unset");
      elsif Declaration_Rule_Maps.Has_Element (Position) then
         return Declaration_Rule_Maps.Element (Position);
      end if;
      declare
         --  One that reads as nothing once replaced is dropped: a value
         --  Adi does not read is not always one CSS calls invalid.
         Settles : constant Boolean := Ada.Strings.Fixed.Index (Lower (Text), "var(") = 0;
         Rules   : constant Style_Rules :=
           Adi.CSS_Parser.Declaration_Rules (Name, (if Settles then Text else "unset"));
      begin
         --  All forgotten once Max_Declarations, or keys of
         --  Max_Declaration_Bytes, would be kept.
         if Natural (Self.Declaration_Cache.Length) >= Max_Declarations
           or else Key'Length > Max_Declaration_Bytes - Self.Declaration_Bytes
         then
            Self.Declaration_Cache.Clear;
            Self.Declaration_Bytes := 0;
         end if;
         if Key'Length <= Max_Declaration_Bytes then
            Self.Declaration_Cache.Insert (Key, Rules);
            Self.Declaration_Bytes := Self.Declaration_Bytes + Key'Length;
         end if;
         return Rules;
      end;
   end Resolved_Rules;

   --  Which sheets' rules: all, the default sheet's, or the document's.
   type Rule_Origin is (Any_Origin, Default_Origin, Document_Origin);

   --  Hits' rules for Pseudo, normal or !important, merged in order, each
   --  rule's declarations naming a var() settled from Values after the
   --  rest of it. Origin comes before specificity, as in CSS: of all of
   --  them, the default sheet's normal rules give way to the document's,
   --  and the document's !important ones to the default sheet's.
   function Merged
     (Self      : in out Html_View;
      Hits      : Rule_Index_Vectors.Vector;
      Important : Boolean;
      Values    : Adi.CSS_Parser.Custom_Property_Maps.Map;
      Pseudo    : Adi.HTML_Selectors.Pseudo_Element := Adi.HTML_Selectors.No_Pseudo;
      Origin    : Rule_Origin := Any_Origin)
      return Rule_Slots
   is
      use type Adi.HTML_Selectors.Pseudo_Element;
      Result : Rule_Slots;
   begin
      for Pass in 1 .. (if Origin = Any_Origin then 2 else 1) loop
         declare
            --  The first pass takes the document's !important rules, or
            --  the default sheet's normal ones.
            From : constant Rule_Origin :=
              (if Origin /= Any_Origin then Origin
               elsif Important = (Pass = 1) then Document_Origin
               else Default_Origin);
         begin
            for R of Hits loop
               if Self.Sheet_Rules (R).Important = Important
                 and then Self.Sheet_Rules (R).Pseudo = Pseudo
                 and then (if From = Default_Origin then R <= Self.Default_Rule_Last
                           else R > Self.Default_Rule_Last)
               then
                  Result := Merge (Result, Self.Sheet_Rules (R).Rules);
                  for D of Self.Sheet_Rules (R).Pending loop
                     Result := Merge (Result, Slots_Of (Resolved_Rules (Self, D, Values)));
                  end loop;
               end if;
            end loop;
         end;
      end loop;
      return Result;
   end Merged;

   --  Declarations naming a var(), settled from Values and merged.
   function Settled
     (Self    : in out Html_View;
      Pending : Adi.CSS_Parser.Declaration_Vectors.Vector;
      Values  : Adi.CSS_Parser.Custom_Property_Maps.Map) return Rule_Slots
   is
      Result : Rule_Slots;
   begin
      for D of Pending loop
         Result := Merge (Result, Slots_Of (Resolved_Rules (Self, D, Values)));
      end loop;
      return Result;
   end Settled;

   --  How far a custom property's resolution has got, how deep it
   --  reached, and the names an element declares, for Customs_Of.
   type Progress is (Visiting, Valid, Invalid);
   package Progress_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => Progress,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");
   package Height_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => Natural,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");
   package Name_Sets is new Ada.Containers.Indefinite_Ordered_Sets (String);

   --  The custom properties of an element whose parent's are set Parent,
   --  whose rules are Hits (and Extra, for element 1), those for Pseudo
   --  alone, and whose style attribute is Inline: Parent's set where it
   --  declares none, changes nothing in it or would take the document
   --  past Max_Custom_Total_Bytes, else a new one. A declared
   --  value has each var() in it replaced: by the value the element has
   --  for the name, else by the fallback. One that cannot be, naming a
   --  property it lacks without a fallback, in a cycle, too long or too
   --  deep, is invalid, and the property keeps the parent's value, as an
   --  unset one does.
   function Customs_Of
     (Self   : in out Html_View;
      Parent : Natural;
      Hits   : Rule_Index_Vectors.Vector;
      Extra  : Rule_Index_Vectors.Vector;
      Inline : Inline_Style_Cache_Entry;
      Pseudo : Adi.HTML_Selectors.Pseudo_Element)
      return Natural
   is
      use Adi.CSS_Parser;
      use type Adi.HTML_Selectors.Pseudo_Element;

      Declared : Custom_Property_Maps.Map;
      Resolved : Custom_Property_Maps.Map;
      State    : Progress_Maps.Map;
      --  How deep a valid value's resolution reached below it.
      Height   : Height_Maps.Map;
      --  A resolution went past Max_Custom_Depth: every value on its way
      --  gives up, and only the one it started from is invalid.
      Too_Deep : Boolean := False;

      --  What the parent's set holds, what this one may add to it, and
      --  what its valid values have added so far.
      Parent_Bytes : constant Natural :=
        Self.Custom_Set_Bytes.Element (Natural'Max (1, Parent));
      Available    : constant Natural :=
        Max_Custom_Set_Bytes - Natural'Min (Max_Custom_Set_Bytes, Parent_Bytes);
      Used         : Natural := 0;

      procedure Take (Customs : Declaration_Vectors.Vector) is
      begin
         for D of Customs loop
            Declared.Include (To_String (D.Name), D.Value);
         end loop;
      end Take;

      procedure Take_Rules
        (From : Rule_Index_Vectors.Vector; Important : Boolean; Origin : Rule_Origin) is
      begin
         for R of From loop
            if Self.Sheet_Rules (R).Important = Important
              and then Self.Sheet_Rules (R).Pseudo = Pseudo
              and then (if Origin = Default_Origin then R <= Self.Default_Rule_Last
                        else R > Self.Default_Rule_Last)
            then
               Take (Self.Sheet_Rules (R).Customs);
            end if;
         end loop;
      end Take_Rules;

      function Resolve_Name
        (Name : String; Level : Natural; Reach : in out Natural; OK : out Boolean)
         return String;

      --  Text with every var() replaced; OK False when one cannot be.
      --  Level is how deep it is read, Reach the deepest reached.
      function Resolve_Text
        (Text : String; Level : Natural; Reach : in out Natural; OK : out Boolean)
         return String
      is
         Result : Custom_Values.Capped_String;
         I      : Natural := Text'First;
      begin
         if Level > Max_Custom_Depth then
            Too_Deep := True;
         end if;
         if Too_Deep then
            OK := False;
            return "";
         end if;
         Reach := Natural'Max (Reach, Level);
         OK := True;
         while I <= Text'Last loop
            if I + 3 <= Text'Last
              and then Lower (Text (I .. I + 3)) = "var("
              and then (I = Text'First
                        or else Text (I - 1) not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_')
            then
               declare
                  Depth : Natural := 1;
                  J     : Natural := I + 4;
                  Comma : Natural := 0;
               begin
                  while J <= Text'Last and then Depth > 0 loop
                     if Text (J) = '(' then
                        Depth := Depth + 1;
                     elsif Text (J) = ')' then
                        Depth := Depth - 1;
                     elsif Text (J) = ',' and then Depth = 1 and then Comma = 0 then
                        Comma := J;
                     end if;
                     J := J + 1;
                  end loop;
                  if Depth > 0 then
                     OK := False;
                     return "";
                  end if;
                  declare
                     --  J is past the closing parenthesis.
                     Name : constant String :=
                       Ada.Strings.Fixed.Trim
                         (Text (I + 4 .. (if Comma > 0 then Comma - 1 else J - 2)), Ada.Strings.Both);
                     Has_Fallback : constant Boolean := Comma > 0;
                     Name_OK : Boolean;
                     Value   : constant String := Resolve_Name (Name, Level, Reach, Name_OK);
                  begin
                     if Name_OK then
                        if not Result.Append (Value) then
                           OK := False;
                           return "";
                        end if;
                     elsif Has_Fallback and then not Too_Deep then
                        declare
                           Fallback_OK : Boolean;
                           Fallback : constant String :=
                             Resolve_Text
                               (Ada.Strings.Fixed.Trim (Text (Comma + 1 .. J - 2), Ada.Strings.Both),
                                Level + 1, Reach, Fallback_OK);
                        begin
                           if not Fallback_OK or else not Result.Append (Fallback) then
                              OK := False;
                              return "";
                           end if;
                        end;
                     else
                        OK := False;
                        return "";
                     end if;
                  end;
                  I := J;
               end;
            elsif Result.Append (Text (I)) then
               I := I + 1;
            else
               OK := False;
               return "";
            end if;
         end loop;
         return Result.To_String;
      end Resolve_Text;

      --  The element's value for Name: declared here, resolved, else the
      --  parent's; OK False when it has none or it is invalid.
      function Resolve_Name
        (Name : String; Level : Natural; Reach : in out Natural; OK : out Boolean)
         return String is
      begin
         if not Declared.Contains (Name) then
            declare
               From_Parent : Custom_Property_Maps.Map renames Values_Ref (Self, Parent).Element.all;
            begin
               OK := From_Parent.Contains (Name);
               return (if OK then To_String (From_Parent (Name)) else "");
            end;
         elsif State.Contains (Name) then
            case State (Name) is
               when Valid =>
                  if Level + Height (Name) > Max_Custom_Depth then
                     Too_Deep := True;
                     OK := False;
                     return "";
                  end if;
                  Reach := Natural'Max (Reach, Level + Height (Name));
                  OK := True;
                  return To_String (Resolved (Name));
               when Visiting | Invalid =>
                  --  Visiting again: a cycle, every member of it invalid.
                  State.Include (Name, Invalid);
                  OK := False;
                  return "";
            end case;
         end if;
         State.Include (Name, Visiting);
         declare
            Below : Natural := Level + 1;
            Text  : constant String := Resolve_Text (To_String (Declared (Name)), Level + 1, Below, OK);
         begin
            if Too_Deep then
               --  Settled by a resolution that starts nearer.
               if State (Name) = Visiting then
                  State.Delete (Name);
               end if;
               OK := False;
               return "";
            elsif OK and then State (Name) = Visiting
              and then Custom_Entry_Bytes + Name'Length + Text'Length <= Available - Used
            then
               Used := Used + Custom_Entry_Bytes + Name'Length + Text'Length;
               State.Include (Name, Valid);
               Resolved.Include (Name, To_Unbounded_String (Text));
               Height.Include (Name, Below - Level);
               Reach := Natural'Max (Reach, Below);
               return Text;
            end if;
            State.Include (Name, Invalid);
            OK := False;
            return "";
         end;
      end Resolve_Name;

      Names   : Name_Sets.Set;
      Changed : Boolean := False;
   begin
      --  As the cascade takes declarations: origin first, html's (Extra)
      --  under the element's.
      Take_Rules (Extra, False, Default_Origin);
      Take_Rules (Extra, False, Document_Origin);
      Take_Rules (Hits, False, Default_Origin);
      Take_Rules (Hits, False, Document_Origin);
      Take (Inline.Customs);
      Take_Rules (Extra, True, Document_Origin);
      Take_Rules (Extra, True, Default_Origin);
      Take_Rules (Hits, True, Document_Origin);
      Take (Inline.Important_Customs);
      Take_Rules (Hits, True, Default_Origin);
      if Declared.Is_Empty then
         return Parent;
      end if;

      --  Each declared name settles, valid or not, in name order; State
      --  records which.
      for Position in Declared.Iterate loop
         Names.Insert (Custom_Property_Maps.Key (Position));
      end loop;
      for Name of Names loop
         declare
            OK    : Boolean;
            Reach : Natural := 0;
            pragma Warnings (Off, OK);
            Ignore : constant String := Resolve_Name (Name, 0, Reach, OK);
            pragma Unreferenced (Ignore);
         begin
            if Too_Deep then
               State.Include (Name, Invalid);
               Too_Deep := False;
            end if;
         end;
      end loop;

      declare
         From_Parent : Custom_Property_Maps.Map renames Values_Ref (Self, Parent).Element.all;
      begin
         for Position in Resolved.Iterate loop
            declare
               Name : constant String := Custom_Property_Maps.Key (Position);
            begin
               if State (Name) = Valid
                 and then (not From_Parent.Contains (Name)
                           or else From_Parent (Name) /= Resolved (Position))
               then
                  Changed := True;
                  exit;
               end if;
            end;
         end loop;
      end;
      if not Changed then
         return Parent;
      end if;

      declare
         Bytes : Natural := Parent_Bytes;
      begin
         declare
            From_Parent : Custom_Property_Maps.Map renames Values_Ref (Self, Parent).Element.all;
         begin
            for Position in Resolved.Iterate loop
               declare
                  Name : constant String := Custom_Property_Maps.Key (Position);
               begin
                  if State (Name) = Valid then
                     if From_Parent.Contains (Name) then
                        Bytes := Bytes - Natural'Min
                          (Bytes, Custom_Entry_Bytes + Name'Length + Length (From_Parent (Name)));
                     end if;
                     Bytes := Bytes + Custom_Entry_Bytes + Name'Length + Length (Resolved (Position));
                  end if;
               end;
            end loop;
         end;
         --  Past the document's budget the element declares nothing.
         if Bytes > Max_Custom_Total_Bytes - Self.Custom_Total then
            return Parent;
         end if;
         declare
            Values : Custom_Property_Maps.Map := Values_Ref (Self, Parent).Element.all;
         begin
            for Position in Resolved.Iterate loop
               if State (Custom_Property_Maps.Key (Position)) = Valid then
                  Values.Include (Custom_Property_Maps.Key (Position), Resolved (Position));
               end if;
            end loop;
            Self.Custom_Sets.Append (Values);
         end;
         Self.Custom_Set_Bytes.Append (Bytes);
         Self.Custom_Total := Self.Custom_Total + Bytes;
         return Natural (Self.Custom_Sets.Last_Index);
      end;
   end Customs_Of;

   --  Customs_Of, answering Parent without building anything for an
   --  element that declares no custom property.
   function Custom_Set_Of
     (Self   : in out Html_View;
      Parent : Natural;
      Hits   : Rule_Index_Vectors.Vector;
      Extra  : Rule_Index_Vectors.Vector;
      Inline : Inline_Style_Cache_Entry;
      Pseudo : Adi.HTML_Selectors.Pseudo_Element := Adi.HTML_Selectors.No_Pseudo)
      return Natural
   is
      use type Adi.HTML_Selectors.Pseudo_Element;

      function Declares (From : Rule_Index_Vectors.Vector) return Boolean is
        (for some R of From =>
           Self.Sheet_Rules (R).Pseudo = Pseudo
           and then not Self.Sheet_Rules (R).Customs.Is_Empty);
   begin
      if Inline.Customs.Is_Empty and then Inline.Important_Customs.Is_Empty
        and then not Declares (Hits) and then not Declares (Extra)
      then
         return Parent;
      end if;
      return Customs_Of (Self, Parent, Hits, Extra, Inline, Pseudo);
   end Custom_Set_Of;

   --  Element E's pseudo-element's rules: the sheet's, its !important
   --  ones last. It is inline unless they say otherwise.
   function Pseudo_Rules
     (Self   : in out Html_View;
      Hits   : Rule_Index_Vectors.Vector;
      Pseudo : Adi.HTML_Selectors.Pseudo_Element;
      Values : Adi.CSS_Parser.Custom_Property_Maps.Map) return Style_Rules
   is
      Normal : constant Rule_Slots := Merged (Self, Hits, False, Values, Pseudo);
   begin
      return Rules_Of
        (Merge (Merge (Slots_Of (Default_Content_Style), Normal),
                Merged (Self, Hits, True, Values, Pseudo)));
   end Pseudo_Rules;

   ---------------------------------------------------------------------------
   --  Presentational hints: the attributes HTML's rendering section maps
   --  to CSS, at author level below every rule of the document's sheets.
   ---------------------------------------------------------------------------

   --  Whether node E is an element named Tag, without copying its name.
   function Is_Tag (Self : Html_View; E : Natural; Tag : String) return Boolean is
     (E /= 0 and then Self.Nodes (E).Kind = Element_Node and then Self.Nodes (E).Tag_Name = Tag);

   --  The table whose attributes reach cell Cell: its row's, the row in
   --  a row group or not; 0 for none.
   function Table_Of_Cell (Self : Html_View; Cell : Positive) return Natural is
      P : Natural := Self.Nodes (Cell).Parent;
   begin
      if not Is_Tag (Self, P, "tr") then
         return 0;
      end if;
      P := Self.Nodes (P).Parent;
      if Is_Tag (Self, P, "tbody") or else Is_Tag (Self, P, "thead") or else Is_Tag (Self, P, "tfoot") then
         P := Self.Nodes (P).Parent;
      end if;
      return (if Is_Tag (Self, P, "table") then P else 0);
   end Table_Of_Cell;

   --  What table Table gives its cells, read once a document.
   function Cell_Hints (Self : in out Html_View; Table : Positive) return Table_Cell_Hints is
      Position : constant Table_Hint_Maps.Cursor := Self.Table_Hints.Find (Table);
      Result   : Table_Cell_Hints;
   begin
      if Table_Hint_Maps.Has_Element (Position) then
         return Table_Hint_Maps.Element (Position);
      end if;
      declare
         Raw     : constant String := To_String (Self.Nodes (Table).Attrs.Raw_Attrs);
         Found   : Boolean;
         V       : Natural;
         Padding : constant String := Find_Attribute (Raw, "cellpadding", Found);
      begin
         if Found and then Integer_Attribute (Padding, V) then
            Result.Padding_Set := True;
            Result.Padding := Float (V);
         end if;
         declare
            Border : constant String := Find_Attribute (Raw, "border", Found);
         begin
            --  A border that is no number is one pixel.
            if Found then
               Result.Bordered := (if Integer_Attribute (Border, V) then V > 0 else True);
            end if;
         end;
      end;
      Self.Table_Hints.Insert (Table, Result);
      return Result;
   end Cell_Hints;

   --  Whether an element Tag takes presentational attributes.
   function Takes_Hints (Self : Html_View; Tag : String) return Boolean is
     (Tag = "td" or else Tag = "th" or else Tag = "tr" or else Tag = "table"
      or else Tag = "thead" or else Tag = "tbody" or else Tag = "tfoot"
      or else Tag = "div" or else Tag = "p" or else Tag = "img" or else Tag = "hr"
      or else Tag = "font" or else Tag = "body"
      or else (Tag'Length = 2 and then Tag (Tag'First) = 'h' and then Tag (Tag'Last) in '1' .. '6')
      or else (Tag = "a" and then Opt_Text_Color.Is_Set (Self.Link_Color)));

   --  Presentational_Hints, below, for an element Tag that takes them.
   procedure Attribute_Hints
     (Self      : in out Html_View;
      Element   : Positive;
      Tag       : String;
      Hints     : out Rule_Slots;
      Align     : out Descendant_Align;
      Has_Align : out Boolean)
   with No_Inline
   is
      Raw  : constant String := To_String (Self.Nodes (Element).Attrs.Raw_Attrs);
      Cell : constant Boolean := Tag = "td" or else Tag = "th";
      R    : Style_Rules;
      Any  : Boolean := False;

      function Is_Heading return Boolean is
        (Tag'Length = 2 and then Tag (Tag'First) = 'h' and then Tag (Tag'Last) in '1' .. '6');

      function Is_Table_Part return Boolean is
        (Cell or else Tag = "tr" or else Tag = "thead" or else Tag = "tbody"
         or else Tag = "tfoot");

      procedure Color_Hint (Name : String; Background : Boolean) is
         Found : Boolean;
         Text  : constant String := Find_Attribute (Raw, Name, Found);
         Col   : Color_Value;
      begin
         if Found and then Legacy_Color (Text, Col) then
            if Background then
               R.Background_Color := Set_Bg (Col);
            else
               R.Color := Set (Col);
            end if;
            Any := True;
         end if;
      end Color_Hint;

      procedure Size_Hint
        (Name : String; Target : in out Opt_Size.Optional; Nonzero : Boolean := False)
      is
         Found : Boolean;
         Text  : constant String := Find_Attribute (Raw, Name, Found);
         D     : constant Opt_Size.Optional :=
           (if Found then Dimension_Attribute (Text, Nonzero) else Opt_Size.Unset);
      begin
         if Opt_Size.Is_Set (D) then
            Target := D;
            Any := True;
         end if;
      end Size_Hint;

      --  A dimension attribute as two margins.
      procedure Margin_Hint (Name : String; Side_1, Side_2 : Edge) is
         Found : Boolean;
         Text  : constant String := Find_Attribute (Raw, Name, Found);
         D     : constant Opt_Size.Optional :=
           (if Found then Dimension_Attribute (Text) else Opt_Size.Unset);
      begin
         if Opt_Size.Is_Set (D) then
            R.Margin (Side_1) := Set_Margin_Side (D.Value.Size);
            R.Margin (Side_2) := Set_Margin_Side (D.Value.Size);
            Any := True;
         end if;
      end Margin_Hint;

      --  align as text-align: center also as middle, and absmiddle, on
      --  table parts; descendants aligned with it when Descendants.
      procedure Text_Align_Hint (Value : String; Descendants : Boolean) is
         V    : constant String := Lower (Value);
         Text : Text_Align_Value;
         Kind : Descendant_Align;
      begin
         if V = "left" then
            Text := Text_Left;
            Kind := Align_Left;
         elsif V = "right" then
            Text := Text_Right;
            Kind := Align_Right;
         elsif V = "center" or else (V = "middle" and then Descendants) then
            Text := Text_Center;
            Kind := Align_Center;
         elsif V = "justify" then
            Text := Text_Justify;
            Kind := Align_Left;
         elsif V = "absmiddle" and then Is_Table_Part then
            Text := Text_Center;
            Kind := Align_None;
         else
            return;
         end if;
         R.Text_Align := Opt_Text_Align.Val (Text);
         Any := True;
         if Descendants then
            Align := Kind;
         end if;
      end Text_Align_Hint;

      procedure Valign_Hint is
         Found : Boolean;
         V     : constant String := Lower (Find_Attribute (Raw, "valign", Found));
      begin
         if V = "top" then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Top);
         elsif V = "middle" then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Middle);
         elsif V = "bottom" then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Bottom);
         elsif V = "baseline" then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Baseline);
         else
            return;
         end if;
         Any := True;
      end Valign_Hint;

      procedure Image_Align_Hint (Value : String) is
         V : constant String := Lower (Value);
      begin
         if V = "left" then
            R.Float_Mode := Opt_Float.Val (Float_Left);
         elsif V = "right" then
            R.Float_Mode := Opt_Float.Val (Float_Right);
         elsif V = "top" then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Top);
         elsif V = "texttop" then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Text_Top);
         elsif V = "middle" or else V = "center" or else V = "absmiddle"
           or else V = "abscenter"
         then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Middle);
         elsif V = "bottom" then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Bottom);
         elsif V = "baseline" then
            R.Vertical_Align := Opt_Vertical_Align.Val (VA_Baseline);
         else
            return;
         end if;
         Any := True;
      end Image_Align_Hint;

      procedure Table_Hints (Align_Text : String) is
         Found : Boolean;
         V     : Natural;
         A     : constant String := Lower (Align_Text);
      begin
         Color_Hint ("bgcolor", Background => True);
         Size_Hint ("width", R.Width, Nonzero => True);
         Size_Hint ("height", R.Height);
         if A = "left" then
            R.Float_Mode := Opt_Float.Val (Float_Left);
            Any := True;
         elsif A = "right" then
            R.Float_Mode := Opt_Float.Val (Float_Right);
            Any := True;
         elsif A = "center" then
            R.Margin (Left) := Opt_Margin.Val (Auto_Margin);
            R.Margin (Right) := Opt_Margin.Val (Auto_Margin);
            Any := True;
         end if;
         declare
            Border : constant String := Find_Attribute (Raw, "border", Found);
         begin
            if Found then
               if not Integer_Attribute (Border, V) then
                  V := 1;
               end if;
               if V > 0 then
                  R.Border_Width := Set (Border_Width (Px (V)));
                  R.Border_Style := Set (Border_Style (Outset));
                  R.Border_Color := Set (Border_Color (C (Gray)));
                  Any := True;
               end if;
            end if;
         end;
      end Table_Hints;

      procedure Font_Hints is
         Found : Boolean;
         Size  : Natural;
      begin
         Color_Hint ("color", Background => False);
         declare
            Face : constant String := Find_Attribute (Raw, "face", Found);
         begin
            if Found and then Face'Length > 0 then
               R.Font_Family := Set_Font_Family (Face);
               Any := True;
            end if;
         end;
         declare
            Text : constant String := Find_Attribute (Raw, "size", Found);
         begin
            if Found and then Legacy_Font_Size (Text, Size) then
               R.Font_Size := Set_Font (Px (Size));
               Any := True;
            end if;
         end;
      end Font_Hints;

      procedure Cell_Table_Hints is
         Table : constant Natural :=
           (if Self.Has_Cell_Hints then Table_Of_Cell (Self, Element) else 0);
      begin
         if Table = 0 then
            return;
         end if;
         declare
            T : constant Table_Cell_Hints := Cell_Hints (Self, Table);
         begin
            if T.Padding_Set then
               R.Padding := Set (CSS_Box (Px (T.Padding)));
               Any := True;
            end if;
            if T.Bordered then
               R.Border_Width := Set (Border_Width (Px (1)));
               R.Border_Style := Set (Border_Style (Inset));
               R.Border_Color := Set (Border_Color (C (Gray)));
               Any := True;
            end if;
         end;
      end Cell_Table_Hints;
   begin
      Hints := Slots_Of (Empty_Style);
      Align := Align_None;
      Has_Align := False;

      if Tag = "a" then
         if Opt_Text_Color.Is_Set (Self.Link_Color) and then Raw'Length > 0 then
            declare
               Found  : Boolean;
               Unused : constant String := Find_Attribute (Raw, "href", Found);
               pragma Unreferenced (Unused);
            begin
               if Found then
                  R.Color := Self.Link_Color;
                  Hints := Slots_Of (R);
               end if;
            end;
         end if;
         return;
      end if;

      if Cell then
         --  The table's first: the cell's own attributes come after.
         Cell_Table_Hints;
      end if;

      if Raw'Length = 0 then
         if Any then
            Hints := Slots_Of (R);
         end if;
         return;
      end if;

      declare
         Align_Text : constant String := Find_Attribute (Raw, "align", Has_Align);
      begin
         if Tag = "body" then
            Color_Hint ("bgcolor", Background => True);
            Color_Hint ("text", Background => False);
         elsif Tag = "table" then
            Table_Hints (Align_Text);
         elsif Is_Table_Part then
            Color_Hint ("bgcolor", Background => True);
            if Has_Align then
               Text_Align_Hint (Align_Text, Descendants => True);
            end if;
            Valign_Hint;
            if not Cell then
               Size_Hint ("height", R.Height);
            else
               Size_Hint ("width", R.Width, Nonzero => True);
               Size_Hint ("height", R.Height, Nonzero => True);
               declare
                  Found  : Boolean;
                  Unused : constant String := Find_Attribute (Raw, "nowrap", Found);
                  pragma Unreferenced (Unused);
               begin
                  if Found then
                     --  In quirks mode, not with a width in pixels.
                     R.White_Space :=
                       (if Self.Mode = Quirks and then Opt_Size.Is_Set (R.Width)
                          and then R.Width.Value.Size.Unit = Px
                        then Set (WS_Normal) else Set (WS_Nowrap));
                     Any := True;
                  end if;
               end;
            end if;
         elsif Tag = "div" then
            if Has_Align then
               Text_Align_Hint (Align_Text, Descendants => True);
            end if;
         elsif Tag = "p" or else Is_Heading then
            if Has_Align then
               Text_Align_Hint (Align_Text, Descendants => False);
            end if;
         elsif Tag = "img" then
            Size_Hint ("width", R.Width);
            Size_Hint ("height", R.Height);
            if Has_Align then
               Image_Align_Hint (Align_Text);
            end if;
            Margin_Hint ("hspace", Left, Right);
            Margin_Hint ("vspace", Top, Bottom);
         elsif Tag = "hr" then
            Size_Hint ("width", R.Width);
         elsif Tag = "font" then
            Font_Hints;
         end if;
      end;

      if Any then
         Hints := Slots_Of (R);
      end if;
   end Attribute_Hints;

   --  Element's presentational hints; how it aligns its descendants'
   --  boxes, Align_None for as its parent does; and whether it has an
   --  align attribute, which keeps its own box from its ancestors'.
   procedure Presentational_Hints
     (Self      : in out Html_View;
      Element   : Positive;
      Hints     : out Rule_Slots;
      Align     : out Descendant_Align;
      Has_Align : out Boolean)
   is
      Tag   : constant String := To_String (Self.Nodes (Element).Tag_Name);
      Empty : Rule_Slots;
   begin
      if Takes_Hints (Self, Tag) then
         Attribute_Hints (Self, Element, Tag, Hints, Align, Has_Align);
      else
         Hints := Empty;
         Align := (if Tag = "center" then Align_Center else Align_None);
         Has_Align := False;
      end if;
   end Presentational_Hints;

   --  Hints merged with what HTML's rendering section gives an element
   --  for its directionality: an element with a dir attribute, or a
   --  bdi, its direction and unicode-bidi: isolate; a bdo
   --  isolate-override.
   procedure Direction_Hints
     (Self    : Html_View;
      Element : Positive;
      Tag     : String;
      Hints   : in out Rule_Slots)
   with No_Inline
   is
      Own : constant Boolean :=
        Element <= Natural (Self.Directions.Length)
        and then Self.Directions (Element).Attribute /= Dir_None;
      R   : Style_Rules;
   begin
      if not Own and then Tag /= "bdo" then
         return;
      end if;
      if Own then
         R.Direction := Set (if Self.Directions (Element).RTL then Dir_RTL else Dir_LTR);
         R.Unicode_Bidi := Set (Bidi_Isolate);
      end if;
      if Tag = "bdo" then
         R.Unicode_Bidi := Set (Bidi_Isolate_Override);
      end if;
      Hints := Merge (Hints, Slots_Of (R));
   end Direction_Hints;

   --  The parse root's direction, from html's or body's dir.
   function Root_Direction_Hint (Self : Html_View) return Rule_Slots is
      R : Style_Rules;
   begin
      if not Self.Directions.Is_Empty and then Self.Directions (1).RTL then
         R.Direction := Set (Dir_RTL);
      end if;
      return Slots_Of (R);
   end Root_Direction_Hint;

   --  An element's rules: its tag's defaults, then presentational
   --  attributes, then the sheet in cascade order, then its style
   --  attribute.
   procedure Ensure_Cascade (Self : in out Html_View; Element : Positive);

   --  The background html's own rules give, for the canvas.
   procedure Note_Html_Background
     (Self      : in out Html_View;
      Html_Hits : Rule_Index_Vectors.Vector;
      Values    : Adi.CSS_Parser.Custom_Property_Maps.Map)
   with No_Inline
   is
      Html : constant Style_Rules :=
        Rules_Of (Merge (Merged (Self, Html_Hits, False, Values),
                         Merged (Self, Html_Hits, True, Values)));
   begin
      Self.Html_Background := Html.Background_Color;
      Self.Html_Background_Image := Html.Background_Image;
   end Note_Html_Background;

   --  An element's rules: its tag's defaults, then presentational
   --  attributes, then the sheet in cascade order, then its style
   --  attribute; and its custom properties, which settle the
   --  declarations naming a var().
   function Compute_Cascade_Rules
     (Self    : in out Html_View;
      Element : Positive) return Cascade_Entry
   is
      Tag    : constant String := To_String (Self.Nodes (Element).Tag_Name);
      Attrs  : constant Element_Attributes := Self.Nodes (Element).Attrs;
      Parent : constant Natural := Self.Nodes (Element).Parent;
      No_Hits : Rule_Index_Vectors.Vector;

      --  Override merged into L; most of what an element merges is empty.
      procedure Add (L : in out Rule_Slots; Override : Rule_Slots) is
      begin
         if Slot_Count (Override) > 0 then
            L := Merge (L, Override);
         end if;
      end Add;

      procedure Add_Settled
        (L : in out Rule_Slots;
         Pending : Adi.CSS_Parser.Declaration_Vectors.Vector;
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map) is
      begin
         if not Pending.Is_Empty then
            Add (L, Settled (Self, Pending, Values));
         end if;
      end Add_Settled;
   begin
      --  The parent's custom properties first: an element's start from them.
      if Parent /= 0 then
         Ensure_Cascade (Self, Parent);
      end if;

      if Self.Nodes (Element).Generated then
         declare
            Pseudo  : constant Adi.HTML_Selectors.Pseudo_Element :=
              (if Tag = "::before" then Adi.HTML_Selectors.Before else Adi.HTML_Selectors.After);
            Hits    : constant Rule_Index_Vectors.Vector :=
              Matching_Rules (Self, Parent, Self.Pseudo_Index);
            Customs : constant Natural :=
              Custom_Set_Of (Self, Self.Cascades (Parent).Customs, Hits, No_Hits, (others => <>), Pseudo);
            Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
              Values_Ref (Self, Customs).Element.all;
            Rules   : constant Style_Rules := Pseudo_Rules (Self, Hits, Pseudo, Values);
         begin
            return (Valid => True, Customs => Customs, Rules => Rules,
                    Align => Self.Cascades (Parent).Align,
                    Aligned_By => Self.Cascades (Parent).Align);
         end;
      end if;

      --  The parse root is body, and the html element above it has no box
      --  of its own: its rules fold into body's.
      if Element = 1 then
         declare
            Html_Hits : constant Rule_Index_Vectors.Vector :=
              Matching_Rules (Self, Natural (Self.Nodes.Length) + 1, Self.Element_Index);
            Body_Hits : constant Rule_Index_Vectors.Vector :=
              Matching_Rules (Self, 1, Self.Element_Index);
            Inline    : constant Inline_Style_Cache_Entry :=
              Inline_Style (Self, To_String (Attrs.Style_Attr));
            Customs   : constant Natural := Custom_Set_Of (Self, 0, Body_Hits, Html_Hits, Inline);
            Values    : Adi.CSS_Parser.Custom_Property_Maps.Map renames
              Values_Ref (Self, Customs).Element.all;
            L : Rule_Slots := Merge (Tag_Default_Slots ("body"), Root_Direction_Hint (Self));
         begin
            Note_Html_Background (Self, Html_Hits, Values);
            --  html's rules under body's, as a parent's values under its
            --  child's; each by origin first: the default sheet's, the
            --  document's, the style attribute, then the !important ones
            --  the other way.
            Add (L, Merged (Self, Html_Hits, False, Values));
            Add (L, Merged (Self, Body_Hits, False, Values));
            Add (L, Inline.Rules);
            Add_Settled (L, Inline.Pending, Values);
            Add (L, Merged (Self, Html_Hits, True, Values));
            Add (L, Merged (Self, Body_Hits, True, Values, Origin => Document_Origin));
            Add (L, Inline.Important);
            Add_Settled (L, Inline.Important_Pending, Values);
            Add (L, Merged (Self, Body_Hits, True, Values, Origin => Default_Origin));
            return
              (Valid      => True,
               Customs    => Customs,
               Rules      => Rules_Of (L),
               Align      => Align_None,
               Aligned_By => Align_None);
         end;
      end if;

      --  The default sheet, presentational hints, the document's sheets,
      --  the style attribute; then the !important ones: the sheets', the
      --  attribute's, the default sheet's.
      declare
         Hits    : constant Rule_Index_Vectors.Vector :=
           Matching_Rules (Self, Element, Self.Element_Index);
         Inline  : constant Inline_Style_Cache_Entry :=
           (if Length (Attrs.Style_Attr) = 0 then No_Inline_Style
            else Inline_Style (Self, To_String (Attrs.Style_Attr)));
         Customs : constant Natural :=
           Custom_Set_Of (Self, (if Parent = 0 then 0 else Self.Cascades (Parent).Customs),
                       Hits, No_Hits, Inline);
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
         --  A row is middle-aligned directly in a table; in a row group
         --  it takes the group's, as cells take the row's.
         L : Rule_Slots :=
           (if Tag = "tr" and then not Is_Tag (Self, Parent, "table") then Tag_Default_Slots ("div")
            else Tag_Default_Slots (Tag, Quirks => Self.Mode = Quirks));
         Hints     : Rule_Slots;
         Own       : Descendant_Align;
         Has_Align : Boolean;
         Inherited : constant Descendant_Align :=
           (if Parent = 0 then Align_None else Self.Cascades (Parent).Align);
         --  A text-align named by the document, the style attribute or a
         --  default !important rule: above where Own comes from, the tag
         --  (center, with the default sheet) or the hints.
         Above     : Boolean := False;

         procedure Over (S : Rule_Slots) is
         begin
            if Slot_Count (S) > 0 then
               Above := Above or else Set_Properties (S) (Prop_Text_Align);
               L := Merge (L, S);
            end if;
         end Over;
      begin
         Presentational_Hints (Self, Element, Hints, Own, Has_Align);
         Direction_Hints (Self, Element, Tag, Hints);
         --  The default sheet stands with the tag defaults: a text-align of
         --  its own on center leaves center's alignment.
         Add (L, Merged (Self, Hits, False, Values, Origin => Default_Origin));
         Add (L, Hints);
         Over (Merged (Self, Hits, False, Values, Origin => Document_Origin));
         Over (Inline.Rules);
         if not Inline.Pending.Is_Empty then
            Over (Settled (Self, Inline.Pending, Values));
         end if;
         Over (Merged (Self, Hits, True, Values, Origin => Document_Origin));
         Over (Inline.Important);
         if not Inline.Important_Pending.Is_Empty then
            Over (Settled (Self, Inline.Important_Pending, Values));
         end if;
         Over (Merged (Self, Hits, True, Values, Origin => Default_Origin));
         declare
            Rules : constant Style_Rules := Rules_Of (L);
         begin
            --  The alignment travels with text-align, as browsers carry
            --  it: a text-align of the element's own ends it, and one of
            --  a rule overrides the element's own alignment.
            return (Valid      => True,
                    Rules      => Rules,
                    Customs    => Customs,
                    Align      =>
                      (if Own /= Align_None and then not Above then Own
                       elsif Opt_Text_Align.Is_Set (Rules.Text_Align) then Align_None
                       else Inherited),
                    Aligned_By => (if Has_Align then Align_None else Inherited));
         end;
      end;
   end Compute_Cascade_Rules;

   --  Every cascade dropped when the pointer has moved and the sheet
   --  selects on it: what the pointer is over is part of the cascade
   --  only for a sheet that does.
   procedure Follow_Pointer (Self : in out Html_View) is
      Inside : constant Boolean := Get_States (Self) (State_Hovered);
   begin
      if Self.Dynamic_Rules
        and then (Self.Cascade_Hover /= Self.Hovered_Node
                  or else Self.Cascade_Active /= Self.Active_Node
                  or else Self.Cascade_Inside /= Inside)
      then
         Self.Cascades.Clear;
         Self.Generated_Current := False;
         Reset_Custom_Sets (Self);
         Self.Cascade_Hover := Self.Hovered_Node;
         Self.Cascade_Active := Self.Active_Node;
         Self.Cascade_Inside := Inside;
      end if;
   end Follow_Pointer;

   --  Element's cascade computed, if it is not; see Follow_Pointer.
   procedure Ensure_Cascade (Self : in out Html_View; Element : Positive) is
      use type Ada.Containers.Count_Type;
   begin
      Follow_Pointer (Self);

      --  Grown with entries that say they hold nothing, one at a time:
      --  Set_Length does not promise to initialise what it adds, and
      --  appending many at once builds them on the stack. Capacity at
      --  least doubles: generated nodes arrive one by one, and each
      --  reallocation initialises every entry.
      if Self.Cascades.Length < Self.Nodes.Length then
         if Self.Cascades.Capacity < Self.Nodes.Length then
            Self.Cascades.Reserve_Capacity
              (Ada.Containers.Count_Type'Max (Self.Nodes.Length, 2 * Self.Cascades.Capacity));
         end if;
         while Self.Cascades.Length < Self.Nodes.Length loop
            Self.Cascades.Append (Cascade_Entry'(Valid => False, Rules => <>, Customs => 0, others => <>));
         end loop;
      end if;

      if Self.Cascades (Element).Valid then
         return;
      end if;

      --  Its ancestors first, from the top: each cascade starts from its
      --  parent's, and a deep element must not recurse through them all.
      declare
         Chain : Node_Index_Vectors.Vector;
         P     : Natural := Element;
      begin
         while P /= 0 and then not Self.Cascades (P).Valid loop
            Chain.Append (P);
            P := Self.Nodes (P).Parent;
         end loop;
         for K in reverse Chain.First_Index .. Chain.Last_Index loop
            declare
               Started : constant Adi.Clock.Time := Adi.Clock.Now;
               Entry_At : constant Positive := Chain (K);
            begin
               Self.Cascades.Replace_Element (Entry_At, Compute_Cascade_Rules (Self, Entry_At));
               Self.Stats.Cascade_Time := Self.Stats.Cascade_Time + Since (Started);
               Self.Stats.Cascades := Self.Stats.Cascades + 1;
            end;
         end loop;
      end;
   end Ensure_Cascade;

   function Element_Cascade_Rules
     (Self    : in out Html_View;
      Element : Positive) return Style_Rules is
   begin
      Ensure_Cascade (Self, Element);
      return Self.Cascades (Element).Rules;
   end Element_Cascade_Rules;

   --  How Element's ancestors align its box.
   function Aligned_By
     (Self    : in out Html_View;
      Element : Positive) return Descendant_Align is
   begin
      Ensure_Cascade (Self, Element);
      return Self.Cascades (Element).Aligned_By;
   end Aligned_By;

   function Resolve_Element_Style
     (Rules      : Style_Rules;
      Parent     : Resolved_Style;
      Has_Parent : Boolean) return Resolved_Style
   is
      Result : Resolved_Style := Resolve (Rules);

      function Color_Is_Inherit (C : Color_Value) return Boolean is
      begin
         return C.Kind = Named and then C.Name = Inherit;
      end Color_Is_Inherit;
   begin
      if not Has_Parent then
         return Result;
      end if;

      if (not Opt_Text_Color.Is_Set (Rules.Color)) or else Color_Is_Inherit (Result.Color) then
         Result.Color := Parent.Color;
      end if;

      --  background-, outline- and border-color do not inherit, but take
      --  the parent's when told to.
      if Color_Is_Inherit (Result.Background_Color) then
         Result.Background_Color := Parent.Background_Color;
      end if;
      if Color_Is_Inherit (Result.Outline_Color) then
         Result.Outline_Color := Parent.Outline_Color;
      end if;

      --  A border colour told to inherit takes the parent's, edge by edge.
      declare
         function Edge_Color (B : Border_Color_Value; E : Edge) return Color_Value is
           (case B.Kind is
               when Gap_Uniform => B.All_Edges,
               when Per_Edge    => B.Edges (E));
         Any : Boolean := False;
      begin
         for E in Edge loop
            Any := Any or else Color_Is_Inherit (Edge_Color (Result.Border_Color, E));
         end loop;
         if Any then
            Result.Border_Color :=
              Border_Color
                (Top    => (if Color_Is_Inherit (Edge_Color (Result.Border_Color, Top))
                            then Edge_Color (Parent.Border_Color, Top)
                            else Edge_Color (Result.Border_Color, Top)),
                 Right  => (if Color_Is_Inherit (Edge_Color (Result.Border_Color, Right))
                            then Edge_Color (Parent.Border_Color, Right)
                            else Edge_Color (Result.Border_Color, Right)),
                 Bottom => (if Color_Is_Inherit (Edge_Color (Result.Border_Color, Bottom))
                            then Edge_Color (Parent.Border_Color, Bottom)
                            else Edge_Color (Result.Border_Color, Bottom)),
                 Left   => (if Color_Is_Inherit (Edge_Color (Result.Border_Color, Left))
                            then Edge_Color (Parent.Border_Color, Left)
                            else Edge_Color (Result.Border_Color, Left)));
         end if;
      end;

      if not Opt_Font.Is_Set (Rules.Font_Family) then
         Result.Font_Family := Parent.Font_Family;
      end if;

      if not Opt_Font_Size.Is_Set (Rules.Font_Size) then
         Result.Font_Size := Parent.Font_Size;
      end if;

      if not Opt_Font_Weight.Is_Set (Rules.Font_Weight) then
         Result.Font_Weight := Parent.Font_Weight;
      end if;

      if not Opt_Font_Style.Is_Set (Rules.Font_Style) then
         Result.Font_Style := Parent.Font_Style;
      end if;

      if not Opt_Text_Decoration.Is_Set (Rules.Text_Decoration) then
         Result.Text_Decoration := Parent.Text_Decoration;
      end if;

      if not Opt_List_Style_Type.Is_Set (Rules.List_Style_Type) then
         Result.List_Style_Type := Parent.List_Style_Type;
      end if;

      if not Opt_List_Style_Image.Is_Set (Rules.List_Style_Image) then
         Result.List_Style_Image := Parent.List_Style_Image;
      end if;

      if not Opt_List_Style_Position.Is_Set (Rules.List_Style_Position) then
         Result.List_Style_Position := Parent.List_Style_Position;
      end if;

      if not Opt_Text_Align.Is_Set (Rules.Text_Align) then
         Result.Text_Align := Parent.Text_Align;
      end if;

      if not Opt_White_Space.Is_Set (Rules.White_Space) then
         Result.White_Space := Parent.White_Space;
      end if;

      if not Opt_Direction.Is_Set (Rules.Direction) then
         Result.Direction := Parent.Direction;
      end if;

      if not Opt_Text_Wrap_Mode.Is_Set (Rules.Text_Wrap_Mode) then
         Result.Text_Wrap_Mode := Parent.Text_Wrap_Mode;
      end if;

      if not Opt_Line_Height.Is_Set (Rules.Line_Height) then
         Result.Line_Height := Parent.Line_Height;
      end if;

      if not Opt_Visibility.Is_Set (Rules.Visibility) then
         Result.Visibility := Parent.Visibility;
      end if;

      --  Opacity is of the element and everything in it, so what an item
      --  is drawn at is the product down its ancestors.
      Result.Opacity := Result.Opacity * Parent.Opacity;

      --  What sits inside a raised or lowered inline element moves with
      --  it; a block resets this for its own content.
      if not Opt_Vertical_Align.Is_Set (Rules.Vertical_Align) then
         Result.Vertical_Align := Parent.Vertical_Align;
      end if;

      return Result;
   end Resolve_Element_Style;

   --  What an element draws nothing of: hidden, collapsed, or fully
   --  transparent. It is still laid out.
   function Is_Unseen (Style : Resolved_Style) return Boolean is
     (Style.Visibility /= Visibility_Visible or else Style.Opacity <= 0.0);

   function Load_Text_Resource
     (Self : in out Html_View;
      URI  : String) return String
   is
   begin
      if Self.On_Load_Resource /= null then
         declare
            Self_H : constant Html_View_Handle :=
              Try_As_Html_View (Get_Handle (Widget'Class (Self)));
            Txt : constant String := Self.On_Load_Resource (Self_H, URI);
         begin
            if Txt'Length > 0 then
               return Txt;
            end if;
         end;
      end if;

      return "";
   end Load_Text_Resource;

   function Html_Length_To_Px
     (L               : Length_Value;
      Scale           : Pixel_Type;
      Container_Size  : Pixel_Type := 0.0;
      Font_Size       : Pixel_Type := Default_Root_Font_Size_Px;
      Root_Font_Size  : Pixel_Type := Default_Root_Font_Size_Px;
      Viewport_Width  : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0) return Pixel_Type;

   --  The viewport media queries are asked about: the content box in
   --  CSS pixels, before the view has a size a common desktop one.
   function Media_Viewport (Self : Html_View) return Adi.CSS_Media.Viewport is
      Main_Style : constant Resolved_Style := Get_Resolved_Part_Style (Self, Main_Part);
      Content    : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
      One_Px     : constant Pixel_Type :=
        Pixel_Type'Max (0.01, Html_Length_To_Px (Px (1.0), Self.Content_Scale));
   begin
      if Content.Width <= 0.0 then
         return (Width => 1024.0, Height => 768.0, Ratio => Float (One_Px));
      end if;
      return (Width  => Float (Content.Width / One_Px),
              Height => Float (Content.Height / One_Px),
              Ratio  => Float (One_Px));
   end Media_Viewport;

   --  The default sheet, then CSS_Text: Combined. Page-sized text is
   --  passed by reference or built on the heap, never copied onto the
   --  stack.
   procedure Load_Sheets
     (Self     : in out Html_View;
      CSS_Text : String;
      Combined : String);

   procedure Load_Combined_CSS
     (Self     : in out Html_View;
      CSS_Text : String) is
   begin
      if Length (Self.Default_Closed) = 0 then
         Load_Sheets (Self, CSS_Text, CSS_Text);
      else
         declare
            Combined : Unbounded_String := Self.Default_Closed;
         begin
            Append (Combined, ASCII.LF);
            Append (Combined, CSS_Text);
            Load_Sheets (Self, CSS_Text, To_String (Combined));
         end;
      end if;
   end Load_Combined_CSS;

   procedure Load_Sheets
     (Self     : in out Html_View;
      CSS_Text : String;
      Combined : String)
   is
      Started : constant Adi.Clock.Time := Adi.Clock.Now;
      Success : Boolean := True;
      View : constant Adi.CSS_Media.Viewport := Media_Viewport (Self);
      Default_Count : Natural := 0;
   begin
      --  Anything that rebuilds the document invalidates a layout of
      --  the previous one.
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Self.Document_CSS := To_Unbounded_String (CSS_Text);
      Self.Media_Queries := Adi.CSS_Media.Queries (Combined);
      Self.Media_Answers :=
        To_Unbounded_String (Adi.CSS_Media.Answers (Self.Media_Queries, View));
      --  A document's CSS is written for browsers, and what Adi does not
      --  read of it is no fault to log.
      Adi.CSS_Parser.Load_Rules
        (Self.CSS_Sheet, Adi.CSS_Media.Apply (Combined, View), Success,
         Report => False);
      Self.Sheet_Rules.Clear;
      Self.Dynamic_Rules := False;
      Self.Has_Pseudo_Rules := False;
      Self.Element_Index := (others => <>);
      Self.Pseudo_Index := (others => <>);
      Self.Initial_Customs := Adi.CSS_Parser.Initial_Values (Self.CSS_Sheet);
      Self.Declaration_Cache.Clear;
      Self.Declaration_Bytes := 0;
      Self.Cascades.Clear;
      Self.Generated_Current := False;
      Reset_Custom_Sets (Self);
      Self.Default_Rule_Last := 0;
      --  The default sheet leads Combined, closed: its rules are the
      --  first Default_Count written, counted again only when its text
      --  or its media queries' answers change.
      if Length (Self.Default_Closed) > 0 then
         declare
            Answers : constant String := Adi.CSS_Media.Answers (Self.Default_Queries, View);
         begin
            if not Self.Default_Counted or else Self.Default_Answers /= Answers then
               declare
                  Default_Sheet : Adi.CSS_Parser.Rule_Sheet;
                  Default_Ok    : Boolean;
               begin
                  Adi.CSS_Parser.Load_Rules
                    (Default_Sheet,
                     Adi.CSS_Media.Apply (To_String (Self.Default_Closed), View),
                     Default_Ok, Report => False);
                  Self.Default_Count := Adi.CSS_Parser.Written_Count (Default_Sheet);
                  Self.Default_Answers := To_Unbounded_String (Answers);
                  Self.Default_Counted := True;
               end;
            end if;
            Default_Count := Self.Default_Count;
         end;
      end if;
      for I in 1 .. Adi.CSS_Parser.Written_Count (Self.CSS_Sheet) loop
         if I = Default_Count + 1 then
            Self.Default_Rule_Last := Natural (Self.Sheet_Rules.Length);
         end if;
         declare
            Sel : Adi.HTML_Selectors.Selector;
         begin
            if Adi.HTML_Selectors.Parse
                 (Adi.CSS_Parser.Written_Selector (Self.CSS_Sheet, I), Sel)
            then
               Self.Sheet_Rules.Append
                 (Sheet_Rule'(Selector => Sel,
                   Tag      => To_Unbounded_String (Adi.HTML_Selectors.Subject_Tag (Sel)),
                   Id       => To_Unbounded_String (Adi.HTML_Selectors.Subject_Id (Sel)),
                   Weight   => Adi.HTML_Selectors.Specificity_Of (Sel),
                   Rules    => Slots_Of (Adi.CSS_Parser.Written_Rules (Self.CSS_Sheet, I)),
                   Important => Adi.CSS_Parser.Written_Important (Self.CSS_Sheet, I),
                   Pseudo   => Adi.HTML_Selectors.Pseudo_Of (Sel),
                   Ancestors => <>,
                   Customs  => Adi.CSS_Parser.Written_Customs (Self.CSS_Sheet, I),
                   Pending  => Adi.CSS_Parser.Written_Pending (Self.CSS_Sheet, I)));
               Self.Has_Pseudo_Rules :=
                 Self.Has_Pseudo_Rules
                 or else Adi.HTML_Selectors."/="
                           (Adi.HTML_Selectors.Pseudo_Of (Sel), Adi.HTML_Selectors.No_Pseudo);
               Self.Dynamic_Rules :=
                 Self.Dynamic_Rules or else Adi.HTML_Selectors.Is_Dynamic (Sel);
               declare
                  Index : constant Positive := Positive (Self.Sheet_Rules.Last_Index);

                  procedure File (Map : in out Rule_Buckets.Map; Key : String) is
                     Position : constant Rule_Buckets.Cursor := Map.Find (Key);
                  begin
                     if Rule_Buckets.Has_Element (Position) then
                        Map.Reference (Position).Append (Index);
                     else
                        Map.Insert (Key, Rule_Index_Vectors.To_Vector (Index, 1));
                     end if;
                  end File;

                  Id    : constant String := Adi.HTML_Selectors.Subject_Id (Sel);
                  Class : constant String := Adi.HTML_Selectors.Subject_Class (Sel);
                  Tag   : constant String := Adi.HTML_Selectors.Subject_Tag (Sel);
                  Attr  : constant String := Adi.HTML_Selectors.Subject_Attribute (Sel);

                  procedure Note (Kind : Adi.HTML_Selectors.Name_Kind; Name : String) is
                  begin
                     Mark (Self.Sheet_Rules.Reference (Index).Ancestors, Ancestor_Key (Kind, Name));
                  end Note;

                  procedure File_In (Into : in out Rule_Index) is
                  begin
                     if Id /= "" then
                        File (Into.By_Id, Id);
                     elsif Class /= "" then
                        File (Into.By_Class, Class);
                     elsif Tag /= "" then
                        File (Into.By_Tag, Tag);
                     elsif Attr /= "" then
                        File (Into.By_Attribute, Attr);
                     else
                        Into.Any.Append (Index);
                     end if;
                  end File_In;
               begin
                  Adi.HTML_Selectors.Each_Ancestor_Name (Sel, Note'Access);
                  if Adi.HTML_Selectors."=" (Adi.HTML_Selectors.Pseudo_Of (Sel),
                                             Adi.HTML_Selectors.No_Pseudo)
                  then
                     File_In (Self.Element_Index);
                  else
                     File_In (Self.Pseudo_Index);
                  end if;
               end;
            end if;
         end;
      end loop;

      if Adi.CSS_Parser.Written_Count (Self.CSS_Sheet) <= Default_Count then
         Self.Default_Rule_Last := Natural (Self.Sheet_Rules.Length);
      end if;

      Self.Stats.Style_Time := Since (Started);
      Self.Stats.Sheet_Rules := Natural (Self.Sheet_Rules.Length);

      if not Success then
         Adi.Log.Error
           ("Html_View CSS parse failed: " &
            Adi.CSS_Parser.Last_Error (Self.CSS_Sheet));
      end if;

      --  rem is of the html element's font-size, which the rules matching
      --  it (:root among them) decide.
      declare
         Html    : constant Positive := Natural (Self.Nodes.Length) + 1;
         Hits    : constant Rule_Index_Vectors.Vector :=
           Matching_Rules (Self, Html, Self.Element_Index);
         No_Hits : Rule_Index_Vectors.Vector;
         Customs : constant Natural := Custom_Set_Of (Self, 0, Hits, No_Hits, (others => <>));
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
         Root    : constant Style_Rules :=
           Rules_Of (Merge (Merged (Self, Hits, False, Values), Merged (Self, Hits, True, Values)));
      begin
         Self.Root_Font_Size :=
           (if Opt_Font_Size.Is_Set (Root.Font_Size) then Root.Font_Size.Value
            else Default_Font_Size);
      end;
      Reset_Custom_Sets (Self);
   end Load_Sheets;

   --  Whether a media query's answer can change with the view's size.
   function Sized_Query (Media : String) return Boolean is
      L : constant String := Ada.Characters.Handling.To_Lower (Media);
   begin
      return Ada.Strings.Fixed.Index (L, "width") > 0
        or else Ada.Strings.Fixed.Index (L, "height") > 0
        or else Ada.Strings.Fixed.Index (L, "aspect") > 0
        or else Ada.Strings.Fixed.Index (L, "orientation") > 0;
   end Sized_Query;

   --  The document's details elements, open or not, each with the
   --  summary it shows: its first summary child, else one made for it
   --  holding "Details", as its first child, while the document has room
   --  for it.
   procedure Find_Details (Self : in out Html_View) is
      Last : constant Natural := Natural (Self.Nodes.Length);
   begin
      Self.Details.Clear;
      for E in 1 .. Last loop
         if Self.Nodes (E).Kind = Element_Node and then Self.Nodes (E).Tag_Name = "details" then
            declare
               Found  : Boolean;
               Unused : constant String :=
                 Find_Attribute (To_String (Self.Nodes (E).Attrs.Raw_Attrs), "open", Found);
               pragma Unreferenced (Unused);
               State  : Details_State := (Open => Found, Written_Open => Found, Summary => 0);
            begin
               for K in 1 .. Natural (Self.Nodes (E).Children.Length) loop
                  declare
                     C : constant Natural := Self.Nodes (E).Children (K);
                  begin
                     if C > 0 and then Self.Nodes (C).Kind = Element_Node
                       and then Self.Nodes (C).Tag_Name = "summary"
                     then
                        State.Summary := C;
                        exit;
                     end if;
                  end;
               end loop;
               if State.Summary = 0
                 and then Natural (Self.Nodes.Length) + 2 <= Max_Document_Nodes
               then
                  Self.Nodes.Append
                    (Node'(Kind      => Element_Node,
                           Parent    => E,
                           Position  => 1,
                           Generated => False,
                           Tag_Name  => To_Unbounded_String ("summary"),
                           Attrs     => <>,
                           Children  => <>));
                  State.Summary := Positive (Self.Nodes.Last_Index);
                  Self.Nodes.Append
                    (Node'(Kind      => Text_Node,
                           Parent    => State.Summary,
                           Position  => 1,
                           Generated => False,
                           Text      => To_Unbounded_String ("Details")));
                  Self.Nodes.Reference (State.Summary).Children.Append
                    (Positive (Self.Nodes.Last_Index));
                  declare
                     Kids : Node_Index_Vectors.Vector := Self.Nodes (E).Children;
                  begin
                     Kids.Prepend (State.Summary);
                     for K in 2 .. Kids.Last_Index loop
                        if Kids (K) > 0 then
                           Self.Nodes.Reference (Kids (K)).Position := K;
                        end if;
                     end loop;
                     Self.Nodes.Reference (E).Children := Kids;
                  end;
               end if;
               Self.Details.Insert (E, State);
            end;
         end if;
      end loop;
   end Find_Details;

   --  Text holds a right-to-left character, an Arabic number or a
   --  right-to-left embedding, override or isolate control.
   function Has_Bidi_Text (Text : String) return Boolean is
      use type Adi.Bidi_Data.Bidi_Class;
      I    : Natural := Text'First;
      Code : Natural;
      Size : Positive;
   begin
      while I <= Text'Last loop
         if Character'Pos (Text (I)) < 16#80# then
            I := I + 1;
         else
            Adi.Bidi.Decode (Text, I, Code, Size);
            if Code <= 16#10FFFF#
              and then Adi.Bidi.Algorithm.Class_Of (Adi.Bidi_Data.Code_Point (Code))
                         in Adi.Bidi_Data.R | Adi.Bidi_Data.AL | Adi.Bidi_Data.AN
                          | Adi.Bidi_Data.RLE | Adi.Bidi_Data.RLO | Adi.Bidi_Data.RLI
                          | Adi.Bidi_Data.FSI
            then
               return True;
            end if;
            I := I + Size;
         end if;
      end loop;
      return False;
   end Has_Bidi_Text;

   --  Every node's directionality, as HTML gives it: an element's dir
   --  attribute, ltr or rtl, or auto: rtl when the first strong
   --  character of its text (Adi.Bidi) is right-to-left, passing over
   --  the text of bdi, script, style and textarea elements and of
   --  elements with a dir of their own; with none, its parent's; text,
   --  its parent's. The parse root takes the html element's dir, failing
   --  that the body element's, and is ltr without either. And whether
   --  the document holds what bidi reordering needs (Bidi_Possible).
   procedure Note_Directions (Self : in out Html_View) with No_Inline is
      N : constant Natural := Natural (Self.Nodes.Length);

      function Attribute_Of (E : Positive) return Dir_Attribute is
         Found : Boolean;
      begin
         if Self.Nodes (E).Kind /= Element_Node then
            return Dir_None;
         end if;
         declare
            Value : constant String :=
              Lower (Trimmed (Find_Attribute
                (To_String (Self.Nodes (E).Attrs.Raw_Attrs), "dir", Found)));
         begin
            if Found and then Value = "ltr" then
               return Dir_Is_LTR;
            elsif Found and then Value = "rtl" then
               return Dir_Is_RTL;
            elsif (Found and then Value = "auto") or else Self.Nodes (E).Tag_Name = "bdi" then
               return Dir_Auto;
            end if;
            return Dir_None;
         end;
      end Attribute_Of;

      --  Whether the first strong character of E's text is
      --  right-to-left.
      function Auto_RTL (E : Positive) return Boolean is
         Stack : Node_Index_Vectors.Vector;
      begin
         for K in reverse 1 .. Natural (Self.Nodes (E).Children.Length) loop
            Stack.Append (Self.Nodes (E).Children (K));
         end loop;
         while not Stack.Is_Empty loop
            declare
               C : constant Natural := Stack.Last_Element;
            begin
               Stack.Delete_Last;
               if C /= 0 then
                  case Self.Nodes (C).Kind is
                     when Text_Node =>
                        case Adi.Bidi.First_Strong (To_String (Self.Nodes (C).Text)) is
                           when Adi.Bidi.Strong_RTL => return True;
                           when Adi.Bidi.Strong_LTR => return False;
                           when Adi.Bidi.No_Strong  => null;
                        end case;
                     when Element_Node =>
                        if Self.Directions (C).Attribute = Dir_None
                          and then Self.Nodes (C).Tag_Name /= "script"
                          and then Self.Nodes (C).Tag_Name /= "style"
                          and then Self.Nodes (C).Tag_Name /= "textarea"
                        then
                           for K in reverse 1 .. Natural (Self.Nodes (C).Children.Length) loop
                              Stack.Append (Self.Nodes (C).Children (K));
                           end loop;
                        end if;
                     when Break_Node =>
                        null;
                  end case;
               end if;
            end;
         end loop;
         return False;
      end Auto_RTL;

      function Resolve (E : Positive; Parent_RTL : Boolean) return Boolean is
        (case Self.Directions (E).Attribute is
            when Dir_Is_LTR => False,
            when Dir_Is_RTL => True,
            when Dir_Auto   => Auto_RTL (E),
            when Dir_None   => Parent_RTL);

      Html : Natural := 0;
   begin
      Self.Directions.Clear;
      Self.Directions.Set_Length (Ada.Containers.Count_Type (N));
      for E in 1 .. N loop
         Self.Directions.Replace_Element (E, (Attribute => Attribute_Of (E), RTL => False));
         if Html = 0 and then Self.Nodes (E).Kind = Element_Node
           and then Self.Nodes (E).Tag_Name = "html"
         then
            Html := E;
         end if;
      end loop;
      if N = 0 then
         return;
      end if;
      declare
         Root : constant Natural :=
           (if Html /= 0 and then Self.Directions (Html).Attribute /= Dir_None then Html
            elsif Self.Body_Element /= 0
              and then Self.Directions (Self.Body_Element).Attribute /= Dir_None
            then Self.Body_Element
            else 0);
      begin
         Self.Directions.Reference (1).RTL := Root /= 0 and then Resolve (Root, False);
      end;
      --  A parent comes before its children.
      for E in 2 .. N loop
         declare
            P : constant Natural := Self.Nodes (E).Parent;
         begin
            Self.Directions.Reference (E).RTL :=
              Resolve (E, P /= 0 and then Self.Directions (P).RTL);
         end;
      end loop;
      for E in 1 .. N loop
         Self.Bidi_Dir := Self.Bidi_Dir or else Self.Directions (E).RTL;
         if not Self.Bidi_Text and then Self.Nodes (E).Kind = Text_Node then
            Self.Bidi_Text := Has_Bidi_Text (To_String (Self.Nodes (E).Text));
         end if;
      end loop;
   end Note_Directions;

   --  E's directionality: a node made after the document was read, a
   --  ::before or ::after, and the html element above the parse root
   --  take their parent's and the root's.
   function Is_RTL_Node (Self : Html_View; E : Positive) return Boolean is
     (if E <= Natural (Self.Directions.Length) then Self.Directions (E).RTL
      elsif E <= Natural (Self.Nodes.Length) and then Self.Nodes (E).Parent /= 0
      then Is_RTL_Node (Self, Self.Nodes (E).Parent)
      else not Self.Directions.Is_Empty and then Self.Directions (1).RTL);

   overriding function Is_Right_To_Left (D : View_Document; E : Positive) return Boolean is
     (Is_RTL_Node (D.View.all, E));

   procedure Parse_HTML (Self : in out Html_View; Source : String) is
      Stack      : Node_Index_Vectors.Vector;
      package Name_Vectors is new Ada.Containers.Vectors (Positive, Unbounded_String);
      --  Elements past Max_Depth, not opened but waiting for their end.
      Unopened   : Name_Vectors.Vector;
      CSS_Buffer : Unbounded_String := Null_Unbounded_String;
      --  What the document's imports have spent of their limits.
      Imports    : Adi.CSS_Imports.Budget;

      --  An imported sheet, unless its media cannot match with any view
      --  size: as for a link.
      function Fetch_Import (Reference, Media : String) return String is
        (if Media = "" or else Sized_Query (Media)
            or else Adi.CSS_Media.Matches (Media, Media_Viewport (Self))
         then Load_Text_Resource (Self, Reference)
         else "");

      --  A sheet named by Base ("" for one in the document), under the
      --  media query list Media, its imports followed.
      procedure Append_Sheet (Sheet, Base, Media : String) is
      begin
         if Sheet'Length = 0 then
            return;
         end if;
         if Media /= "" then
            Append (CSS_Buffer, "@media ");
            Append (CSS_Buffer, Media);
            Append (CSS_Buffer, " {");
         end if;
         Adi.CSS_Imports.Expand
           (Sheet, Base, Fetch_Import'Access, Imports, CSS_Buffer);
         if Media /= "" then
            Append (CSS_Buffer, ASCII.LF);
            Append (CSS_Buffer, '}');
         end if;
         Append (CSS_Buffer, ASCII.LF);
      end Append_Sheet;

      function Current_Parent return Positive is
      begin
         return Positive (Stack.Element (Positive (Stack.Last_Index)));
      end Current_Parent;

      --  The document holds Max_Document_Nodes: nothing more is read.
      function Full return Boolean is
        (Natural (Self.Nodes.Length) >= Max_Document_Nodes);

      --  Elements open, and left unopened, whose content HTML keeps
      --  inert (template) or reads as text (textarea, xmp, iframe,
      --  noembed, noframes, plaintext): counted as they open and close,
      --  so a meta asks in constant time.
      Inert_Open, Inert_Unopened : Natural := 0;

      function Inert (Tag : Unbounded_String) return Boolean is
        (Tag = "template" or else Tag = "textarea" or else Tag = "xmp"
         or else Tag = "iframe" or else Tag = "noembed" or else Tag = "noframes"
         or else Tag = "plaintext");

      function Inside_Inert return Boolean is (Inert_Open + Inert_Unopened > 0);

      procedure Push (Idx : Positive) is
      begin
         Stack.Append (New_Item => Natural (Idx));
         if Inert (Self.Nodes (Idx).Tag_Name) then
            Inert_Open := Inert_Open + 1;
         end if;
      end Push;

      procedure Pop is
      begin
         if Inert (Self.Nodes (Positive (Stack.Last_Element)).Tag_Name) then
            Inert_Open := Inert_Open - 1;
         end if;
         Stack.Delete_Last;
      end Pop;

      procedure Push_Unopened (Name : Unbounded_String) is
      begin
         Unopened.Append (Name);
         if Inert (Name) then
            Inert_Unopened := Inert_Unopened + 1;
         end if;
      end Push_Unopened;

      procedure Pop_Unopened is
      begin
         if Inert (Unopened.Last_Element) then
            Inert_Unopened := Inert_Unopened - 1;
         end if;
         Unopened.Delete_Last;
      end Pop_Unopened;

      --  The innermost element named Name left unopened, or 0.
      function Unopened_Index (Name : String) return Natural is
      begin
         for U in reverse 1 .. Natural (Unopened.Length) loop
            if To_String (Unopened (U)) = Name then
               return U;
            end if;
         end loop;
         return 0;
      end Unopened_Index;
   begin
      --  Anything that rebuilds the document invalidates a layout of
      --  the previous one.
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Self.Nodes.Clear;
      Self.Pseudo_Nodes.Clear;
      Self.Cascades.Clear;
      Self.Generated_Current := False;
      Reset_Custom_Sets (Self);
      Self.Hovered_Node := 0;
      Self.Active_Node := 0;
      Self.Pressed_Summary := 0;
      Self.Details.Clear;
      --  An empty source is no document, in no quirks, as after Clear.
      Self.Mode :=
        (if Self.Quirks_Detection and then Source'Length > 0 then Document_Mode_Of (Source)
         else No_Quirks);
      Self.Has_Cell_Hints := False;
      Self.Refresh := Adi.HTML_Refresh.No_Refresh;
      Self.Body_Element := 0;
      Self.Link_Color := Opt_Text_Color.Unset;
      Self.Table_Hints.Clear;
      Self.Directions.Clear;
      Self.Bidi_Text := False;
      Self.Bidi_Dir := False;
      Self.Bidi_RTL_Seen := False;

      Self.Nodes.Append
        (New_Item =>
           Node'
             (Kind     => Element_Node,
              Parent   => 0,
              Position => 0,
              Generated => False,
              Tag_Name => To_Unbounded_String ("__root__"),
              Attrs    => (others => Null_Unbounded_String),
              Children => <>));
      Stack.Append (New_Item => 1);

      if Source'Length = 0 then
         Load_Combined_CSS (Self, "");
         return;
      end if;

      declare
         I            : Positive := Source'First;
         Text_Start   : Positive := Source'First;
         Lower_Source : constant String := Lower (Source);

         procedure Flush_Text (Stop_At : Natural) is
         begin
            if Stop_At >= Text_Start and then Text_Start <= Source'Last then
               Append_Text_Node (Self, Current_Parent, Source (Text_Start .. Stop_At));
            end if;
         end Flush_Text;

         function Find_Inline_SVG_Close_End
           (Start_After_Open_Tag : Positive) return Natural
         is
            Pos   : Integer := Start_After_Open_Tag;
            Depth : Natural := 1;
         begin
            while Pos <= Source'Last loop
               declare
                  L : constant Natural := Fix.Index (Source, "<", From => Pos);
               begin
                  exit when L = 0;

                  if L + 3 <= Source'Last and then Source (L + 1 .. L + 3) = "!--" then
                     declare
                        Comment_End : constant Natural := Fix.Index (Source, "-->", From => L + 4);
                     begin
                        exit when Comment_End = 0;
                        Pos := Integer (Comment_End) + 3;
                     end;
                  else
                     declare
                        Tag_End : Natural := Find_Tag_End (Source, L + 1);
                     begin
                        if Tag_End = 0 then
                           Tag_End := Fix.Index (Source, ">", From => L + 1);
                        end if;
                        exit when Tag_End = 0;

                        declare
                           Raw_Tag  : String renames Source (L + 1 .. Tag_End - 1);
                           Tag_Name : constant String := Extract_Tag_Name (Raw_Tag);
                        begin
                           if Tag_Name = "svg" then
                              if Is_Closing_Tag (Raw_Tag) then
                                 if Depth = 1 then
                                    return Tag_End;
                                 end if;
                                 Depth := Depth - 1;
                              elsif not Is_Self_Closing (Raw_Tag, Tag_Name) then
                                 Depth := Depth + 1;
                              end if;
                           end if;
                        end;

                        Pos := Integer (Tag_End) + 1;
                     end;
                  end if;
               end;
            end loop;

            return 0;
         end Find_Inline_SVG_Close_End;
      begin
         while I <= Source'Last loop
            exit when Full;
            if Source (I) /= '<' then
               I := I + 1;
            else
               if I > Text_Start then
                  Flush_Text (I - 1);
               end if;

               if I + 3 <= Source'Last and then Source (I + 1 .. I + 3) = "!--" then
                  declare
                     Comment_End : constant Natural := Fix.Index (Source, "-->", From => I + 4);
                  begin
                     if Comment_End = 0 then
                        exit;
                     end if;

                     I := Comment_End + 3;
                     Text_Start := I;
                  end;
               else
                  declare
                     --  A declaration or processing instruction ends at
                     --  its first >, quotes or not, as a bogus comment.
                     End_Pos : Natural :=
                       (if I + 1 <= Source'Last and then Source (I + 1) in '!' | '?'
                        then Fix.Index (Source, ">", From => I + 1)
                        else Find_Tag_End (Source, I + 1));
                  begin
                     if End_Pos = 0 then
                        End_Pos := Fix.Index (Source, ">", From => I + 1);
                     end if;

                     if End_Pos = 0 then
                        Append_Text_Node (Self, Current_Parent, Source (I .. Source'Last));
                        exit;
                     elsif End_Pos <= I + 1 then
                        I := End_Pos + 1;
                        Text_Start := I;
                     else
                        declare
                           Raw_Tag      : String renames Source (I + 1 .. End_Pos - 1);
                           Name         : constant String := Extract_Tag_Name (Raw_Tag);
                           Closing      : constant Boolean := Is_Closing_Tag (Raw_Tag);
                           Consumed_Tag : Boolean := False;
                        begin
                           if Name'Length = 0 then
                              Append_Text_Node (Self, Current_Parent, Source (I .. End_Pos));

                           --  A declaration (a doctype) or a processing
                           --  instruction is no element.
                           elsif Name (Name'First) = '!' or else Name (Name'First) = '?' then
                              null;

                           elsif Name = "style" and then not Closing then
                              declare
                                 Close_Pos : constant Natural :=
                                   Fix.Index (Lower_Source, "</style>", From => End_Pos + 1);
                              begin
                                 if Close_Pos = 0 then
                                    if End_Pos + 1 <= Source'Last then
                                       Append_Sheet (Source (End_Pos + 1 .. Source'Last), "", "");
                                    end if;
                                    exit;
                                 end if;

                                 if Close_Pos > End_Pos + 1 then
                                    Append_Sheet (Source (End_Pos + 1 .. Close_Pos - 1), "", "");
                                 end if;

                                 I := Close_Pos + 8;
                                 Text_Start := I;
                                 Consumed_Tag := True;
                              end;

                           --  A script's text is code and a title's is not
                           --  page content: neither is parsed or shown.
                           elsif (Name = "script" or else Name = "title")
                             and then not Closing
                           then
                              declare
                                 Close_Pos : constant Natural :=
                                   Fix.Index (Lower_Source, "</" & Name, From => End_Pos + 1);
                                 Gt : constant Natural :=
                                   (if Close_Pos = 0 then 0
                                    else Fix.Index (Source, ">", From => Close_Pos));
                              begin
                                 --  Unclosed: the rest of the source is its text.
                                 if Close_Pos = 0 or else Gt = 0 then
                                    Text_Start := Source'Last + 1;
                                    exit;
                                 end if;
                                 I := Gt + 1;
                                 Text_Start := I;
                                 Consumed_Tag := True;
                              end;

                           elsif Name = "link" and then not Closing then
                              declare
                                 Rel   : constant String := Lower (Extract_Attribute (Raw_Tag, "rel"));
                                 Href  : constant String := Extract_Attribute (Raw_Tag, "href");
                                 Media : constant String := Extract_Attribute (Raw_Tag, "media");
                              begin
                                 --  A sheet whose media cannot depend on the
                                 --  view's size, and does not match, print
                                 --  most often, is not fetched, nor one whose
                                 --  media could break out of the block that
                                 --  wraps it. The rest stay under their
                                 --  query, for a resize to answer again.
                                 if Rel = "stylesheet" and then Href'Length > 0
                                   and then Adi.CSS_Imports.Plain_Media (Media)
                                   and then (Media = ""
                                             or else Sized_Query (Media)
                                             or else Adi.CSS_Media.Matches
                                                       (Media, Media_Viewport (Self)))
                                 then
                                    declare
                                       CSS_Text : constant String := Load_Text_Resource (Self, Href);
                                    begin
                                       if CSS_Text'Length > 0 then
                                          Append_Sheet (CSS_Text, Href, Media);
                                       else
                                          Adi.Log.Debug ("Html_View: stylesheet not available yet: "
                                                         & Href (Href'First .. Natural'Min (Href'Last, Href'First + 79)));
                                       end if;
                                    end;
                                 end if;
                              end;

                           elsif Name = "br" and then not Closing then
                              Append_Break_Node (Self, Current_Parent);

                           elsif Name = "svg" and then not Closing then
                              declare
                                 Attrs : Element_Attributes :=
                                   (Id_Attr    => To_Unbounded_String (Extract_Attribute (Raw_Tag, "id")),
                                    Class_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "class")),
                                    Style_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "style")),
                                    Href_Attr  => To_Unbounded_String (Extract_Attribute (Raw_Tag, "href")),
                                    Src_Attr   => To_Unbounded_String (Extract_Attribute (Raw_Tag, "src")),
                                    Alt_Attr   => To_Unbounded_String (Extract_Attribute (Raw_Tag, "alt")),
                                    Value_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "value")),
                                    Start_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "start")),
                                    Width_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "width")),
                                    Height_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "height")),
                                    Svg_Source_Attr => Null_Unbounded_String,
                                    Raw_Attrs  => To_Unbounded_String (Attribute_Text (Raw_Tag)));
                                 Svg_End : Natural := 0;
                                 begin
                                 if Full then
                                    null;
                                 elsif Is_Self_Closing (Raw_Tag, Name) then
                                    declare
                                       Empty_Svg : constant String :=
                                         "<svg xmlns=""http://www.w3.org/2000/svg""></svg>";
                                       Unused_Node_Idx : Positive;
                                    begin
                                       Attrs.Svg_Source_Attr := To_Unbounded_String (Empty_Svg);
                                       Unused_Node_Idx :=
                                         Append_Element_Node
                                         (Self,
                                          Parent => Natural (Current_Parent),
                                          Tag    => Name,
                                          Attrs  => Attrs);
                                       pragma Unreferenced (Unused_Node_Idx);
                                    end;
                                 else
                                    Svg_End := Find_Inline_SVG_Close_End (End_Pos + 1);
                                    if Svg_End > End_Pos then
                                       declare
                                          Unused_Node_Idx : Positive;
                                       begin
                                       Attrs.Svg_Source_Attr := To_Unbounded_String (Source (I .. Svg_End));
                                       Unused_Node_Idx :=
                                         Append_Element_Node
                                         (Self,
                                          Parent => Natural (Current_Parent),
                                          Tag    => Name,
                                          Attrs  => Attrs);
                                       pragma Unreferenced (Unused_Node_Idx);
                                       end;
                                       I := Svg_End + 1;
                                       Text_Start := I;
                                       Consumed_Tag := True;
                                    else
                                       Append_Text_Node (Self, Current_Parent, Source (I .. End_Pos));
                                    end if;
                                 end if;
                              end;

                           --  The closing tag of an element left unopened past
                           --  Max_Depth closes it, and those left unopened
                           --  inside it, but nothing that is open.
                           elsif Closing and then Unopened_Index (Name) > 0 then
                              declare
                                 Match : constant Positive := Unopened_Index (Name);
                              begin
                                 while Natural (Unopened.Length) >= Match loop
                                    Pop_Unopened;
                                 end loop;
                              end;

                           elsif Closing then
                              declare
                                 Match_Pos : Natural := 0;
                              begin
                                 for S_Pos in reverse 1 .. Natural (Stack.Length) loop
                                    declare
                                       --  Read in place: a copy of the node would
                                       --  copy its children too.
                                       Candidate_Idx : constant Positive :=
                                         Positive (Stack.Element (Positive (S_Pos)));
                                    begin
                                       if Self.Nodes (Candidate_Idx).Kind = Element_Node
                                         and then To_String (Self.Nodes (Candidate_Idx).Tag_Name) = Name
                                       then
                                          Match_Pos := S_Pos;
                                          exit;
                                       end if;
                                    end;
                                 end loop;

                                 if Match_Pos > 1 then
                                    while Natural (Stack.Length) >= Match_Pos loop
                                       Pop;
                                    end loop;
                                    --  What was left unopened sat inside them.
                                    Unopened.Clear;
                                    Inert_Unopened := 0;
                                 end if;
                              end;

                           else
                              --  Implied close: a start tag closes the open element
                              --  it cannot sit in, within its scope: an li the
                              --  open li in its list, a cell the open cell in its
                              --  row, a row the open row in its table section, a
                              --  section the open section in its table.
                              --  Inside elements left unopened, it closes
                              --  among them alone.
                              if Implied_Scope (Name) /= "" and then not Unopened.Is_Empty then
                                 for U in reverse 1 .. Natural (Unopened.Length) loop
                                    declare
                                       T : constant String := To_String (Unopened (U));
                                    begin
                                       if Closed_By (Name, T) then
                                          while Natural (Unopened.Length) >= U loop
                                             Pop_Unopened;
                                          end loop;
                                          exit;
                                       end if;
                                       exit when Ada.Strings.Fixed.Index
                                                   (Implied_Scope (Name), " " & T & " ") > 0;
                                    end;
                                 end loop;

                              elsif Implied_Scope (Name) /= "" then
                                 declare
                                    Implied_Pos : Natural := 0;
                                 begin
                                    for S_Pos in reverse 1 .. Natural (Stack.Length) loop
                                       declare
                                          Candidate_Idx : constant Positive :=
                                            Positive (Stack.Element (Positive (S_Pos)));
                                       begin
                                          if Self.Nodes (Candidate_Idx).Kind = Element_Node then
                                             declare
                                                T : constant String :=
                                                  To_String (Self.Nodes (Candidate_Idx).Tag_Name);
                                             begin
                                                if Closed_By (Name, T) then
                                                   Implied_Pos := S_Pos;
                                                   exit;
                                                elsif Ada.Strings.Fixed.Index
                                                        (Implied_Scope (Name), " " & T & " ") > 0
                                                then
                                                   exit;
                                                end if;
                                             end;
                                          end if;
                                       end;
                                    end loop;

                                    if Implied_Pos > 0 then
                                       while Natural (Stack.Length) >= Implied_Pos loop
                                          Pop;
                                       end loop;
                                    end if;
                                 end;
                              end if;

                              --  The first refresh whose content parses
                              --  is the document's, but for one in
                              --  inert content or what HTML reads as
                              --  text.
                              if Name = "meta" and then not Self.Refresh.Present
                                and then Adi.HTML_Refresh.Is_Refresh
                                           (Extract_Attribute (Raw_Tag, "http-equiv"))
                                and then not Inside_Inert
                              then
                                 Self.Refresh :=
                                   Adi.HTML_Refresh.Parse (Extract_Attribute (Raw_Tag, "content"));
                              end if;

                              declare
                                 Attrs : constant Element_Attributes :=
                                   (Id_Attr    => To_Unbounded_String (Extract_Attribute (Raw_Tag, "id")),
                                    Class_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "class")),
                                    Style_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "style")),
                                    Href_Attr  => To_Unbounded_String (Extract_Attribute (Raw_Tag, "href")),
                                    Src_Attr   => To_Unbounded_String (Extract_Attribute (Raw_Tag, "src")),
                                    Alt_Attr   => To_Unbounded_String (Extract_Attribute (Raw_Tag, "alt")),
                                    Value_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "value")),
                                    Start_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "start")),
                                    Width_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "width")),
                                    Height_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "height")),
                                    Svg_Source_Attr => Null_Unbounded_String,
                                    Raw_Attrs  => To_Unbounded_String (Attribute_Text (Raw_Tag)));
                                 New_Node_Idx : Positive;
                              begin
                                 --  Past Max_Depth an element is not opened;
                                 --  its text goes to the deepest one open.
                                 if Full then
                                    null;
                                 elsif Natural (Stack.Length) < Max_Depth then
                                    New_Node_Idx :=
                                      Append_Element_Node
                                        (Self,
                                         Parent => Natural (Current_Parent),
                                         Tag    => Name,
                                         Attrs  => Attrs);

                                    if not Is_Self_Closing (Raw_Tag, Name) then
                                       Push (New_Node_Idx);
                                    end if;
                                    if Name = "body" and then Self.Body_Element = 0 then
                                       Self.Body_Element := New_Node_Idx;
                                    elsif Name = "table" and then not Self.Has_Cell_Hints then
                                       declare
                                          Raw : constant String := To_String (Attrs.Raw_Attrs);
                                          Padded, Bordered : Boolean;
                                          Unused_P : constant String :=
                                            Find_Attribute (Raw, "cellpadding", Padded);
                                          Unused_B : constant String :=
                                            Find_Attribute (Raw, "border", Bordered);
                                          pragma Unreferenced (Unused_P, Unused_B);
                                       begin
                                          Self.Has_Cell_Hints := Padded or else Bordered;
                                       end;
                                    end if;
                                 elsif not Is_Self_Closing (Raw_Tag, Name) then
                                    Push_Unopened (To_Unbounded_String (Name));
                                 end if;
                              end;
                           end if;

                           if not Consumed_Tag then
                              I := End_Pos + 1;

                              --  HTML drops one newline right after the start
                              --  tag of pre, listing and textarea.
                              if not Closing
                                and then (Name = "pre" or else Name = "listing"
                                          or else Name = "textarea")
                                and then I <= Source'Last
                              then
                                 if Source (I) = ASCII.LF then
                                    I := I + 1;
                                 elsif Source (I) = ASCII.CR then
                                    I := I + 1;
                                    if I <= Source'Last and then Source (I) = ASCII.LF then
                                       I := I + 1;
                                    end if;
                                 end if;
                              end if;

                              Text_Start := I;
                           end if;
                        end;
                     end if;
                  end;
               end if;
            end if;
         end loop;

         if Text_Start <= Source'Last then
            Flush_Text (Source'Last);
         end if;
      end;

      --  The body's link attribute colours every link.
      if Self.Body_Element /= 0 then
         declare
            Found : Boolean;
            Text  : constant String :=
              Find_Attribute
                (To_String (Self.Nodes (Self.Body_Element).Attrs.Raw_Attrs), "link", Found);
            Col   : Color_Value;
         begin
            if Found and then Legacy_Color (Text, Col) then
               Self.Link_Color := Set (Col);
            end if;
         end;
      end if;

      Find_Details (Self);
      Note_Directions (Self);
      Load_Combined_CSS (Self, To_String (CSS_Buffer));
   end Parse_HTML;

   --  Where this source is cached, or zero. Separate from what is
   --  cached there, because a stale borrowed entry has to be replaced
   --  rather than merely missed.
   function Cache_Index
     (Self : Html_View;
      Src  : String) return Natural
   is
      Position : constant Image_Index_Maps.Cursor := Self.Image_Index.Find (Src);
   begin
      return (if Image_Index_Maps.Has_Element (Position)
              then Image_Index_Maps.Element (Position) else 0);
   end Cache_Index;

   --  The image cached for Src, marked used by this pass.
   function Lookup_Image
     (Self : in out Html_View;
      Src  : String) return Adi.Image.Image_Handle
   is
      At_Index : constant Natural := Cache_Index (Self, Src);
   begin
      if At_Index = 0 then
         return Adi.Image.Null_Image_Handle;
      end if;
      Self.Image_Cache.Reference (At_Index).Used := Self.Layout_Passes;
      return Self.Image_Cache.Element (At_Index).Img;
   end Lookup_Image;

   procedure Add_Image
     (Self   : in out Html_View;
      Src    : String;
      Img    : Adi.Image.Image_Handle;
      Own    : Adi.Image.Image_Owner := Adi.Image.Null_Image_Owner;
      Pixels : Natural := 0) is
   begin
      Self.Image_Cache.Append
        (New_Item =>
           Cached_Image'(Src    => To_Unbounded_String (Src),
                         Img    => Img,
                         Own    => Own,
                         Used   => Self.Layout_Passes,
                         Pixels => Pixels));
      Self.Image_Index.Include (Src, Self.Image_Cache.Last_Index);
      if Adi.Image.Is_Owned (Own) then
         Self.Derived_Images := Self.Derived_Images + 1;
         Self.Mask_Pixels := Self.Mask_Pixels + Pixels;
      end if;
   end Add_Image;

   --  Entry I gone, the last moved into its place; an image the view
   --  derived is released.
   procedure Remove_Image (Self : in out Html_View; I : Positive) is
      procedure Give_Up (C : in out Cached_Image) is
      begin
         if Adi.Image.Is_Owned (C.Own) then
            Self.Derived_Images := Self.Derived_Images - 1;
            Self.Mask_Pixels := Self.Mask_Pixels - C.Pixels;
         end if;
         Adi.Image.Release (C.Own);
         C.Img := Adi.Image.Null_Image_Handle;
      end Give_Up;
      Last : constant Positive := Self.Image_Cache.Last_Index;
   begin
      Self.Image_Index.Delete (To_String (Self.Image_Cache (I).Src));
      Self.Image_Cache.Update_Element (I, Give_Up'Access);
      if I /= Last then
         Self.Image_Cache.Replace_Element (I, Self.Image_Cache.Last_Element);
         Self.Image_Index.Replace (To_String (Self.Image_Cache (I).Src), I);
      end if;
      Self.Image_Cache.Delete_Last;
   end Remove_Image;

   --  Past Max_Derived_Images, or with the mask budget unable to take
   --  Pixels more, the derived images no item of this pass uses go, once
   --  a pass.
   procedure Make_Room (Self : in out Html_View; Pixels : Natural := 0) is
   begin
      if (Self.Derived_Images >= Max_Derived_Images
          or else Pixels > Max_Mask_Pixels - Self.Mask_Pixels)
        and then Self.Swept_Pass /= Self.Layout_Passes
      then
         for I in reverse 1 .. Self.Image_Cache.Last_Index loop
            if Adi.Image.Is_Owned (Self.Image_Cache (I).Own)
              and then Self.Image_Cache (I).Used /= Self.Layout_Passes
            then
               Remove_Image (Self, I);
            end if;
         end loop;
         Self.Swept_Pass := Self.Layout_Passes;
      end if;
   end Make_Room;

   --  Whether one more derived image fits, of Pixels if a silhouette,
   --  once room is made.
   function May_Derive (Self : in out Html_View; Pixels : Natural := 0) return Boolean is
   begin
      Make_Room (Self, Pixels);
      return Self.Derived_Images < Max_Derived_Images
        and then Pixels <= Max_Mask_Pixels - Self.Mask_Pixels;
   end May_Derive;

   --  A vector finalises the elements it drops when it likes, so the
   --  images this view built are released here rather than by Clear.
   procedure Drop_Image_Cache (Self : in out Html_View);

   procedure Drop_Image_Cache (Self : in out Html_View) is
      procedure Give_Up (C : in out Cached_Image);

      procedure Give_Up (C : in out Cached_Image) is
      begin
         Adi.Image.Release (C.Own);
         C.Img := Adi.Image.Null_Image_Handle;
      end Give_Up;
   begin
      for I in 1 .. Natural (Self.Image_Cache.Length) loop
         Self.Image_Cache.Update_Element (I, Give_Up'Access);
      end loop;
      Self.Image_Cache.Clear;
      Self.Image_Index.Clear;
      Self.Derived_Images := 0;
      Self.Mask_Pixels := 0;
   end Drop_Image_Cache;

   --  The image at Src, as the asset callback answers for it. One it
   --  answers with none for is not kept, so it is asked again.
   function Resolve_Image
     (Self : in out Html_View;
      Src  : String) return Adi.Image.Image_Handle
   is
      Img : Adi.Image.Image_Handle := Adi.Image.Null_Image_Handle;
   begin
      if Src'Length = 0 then
         return Adi.Image.Null_Image_Handle;
      end if;

      declare
         At_Index : constant Natural := Cache_Index (Self, Src);
      begin
         if At_Index /= 0 then
            Img := Self.Image_Cache.Element (At_Index).Img;

            --  A borrowed image whose owner has let go. Asking again is
            --  the only way this view can recover: it cannot reload what
            --  it never owned.
            if Adi.Image.Is_Valid (Img) then
               return Img;
            end if;
            Remove_Image (Self, At_Index);
         end if;
      end;

      if Self.On_Load_Asset /= null then
         declare
            Self_H : constant Html_View_Handle :=
              Try_As_Html_View (Get_Handle (Widget'Class (Self)));
         begin
            Img := Self.On_Load_Asset (Self_H, Src);
         end;
      end if;

      --  Borrowed: whoever answered the callback owns it.
      if Adi.Image.Is_Valid (Img) then
         Add_Image (Self, Src, Img);
      end if;
      return Img;
   end Resolve_Image;

   --  Whether an inline svg draws nothing of its own: it is sized zero,
   --  as a container of definitions is, or draws only through <use>
   --  elements naming another file (an icon sprite), which is not
   --  fetched.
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

   --  A white silhouette of Img, the image at URL, at Width by Height,
   --  made once and kept with the view's images while the mask budget
   --  holds it; none past it.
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

   --  The color an element's currentColor is.
   function Current_Color_Of (Style : Resolved_Style) return Color_8 is
      R, G, B, A : Adi.SDL.Uint8;
   begin
      CSS_Color_To_SDL (Style.Color, R, G, B, A);
      return (R => R, G => G, B => B, A => A);
   end Current_Color_Of;

   --  Source drawn with currentColor painting Color, built once per
   --  source and color.
   --  The cache key of Source drawn in Color, built on the heap: a
   --  source may be as large as its page.
   function Inline_SVG_Key (Source : String; Color : Color_8) return String is
      Key : Unbounded_String := To_Unbounded_String
        ("__adi_inline_svg__:" & Color.R'Image & Color.G'Image & Color.B'Image & Color.A'Image & ":");
   begin
      Append (Key, Source);
      return To_String (Key);
   end Inline_SVG_Key;

   function Resolve_Inline_SVG
     (Self   : in out Html_View;
      Source : String;
      Color  : Color_8) return Adi.Image.Image_Handle
   is
      Cache_Key : constant String := Inline_SVG_Key (Source, Color);
      Img       : Adi.Image.Image_Handle := Adi.Image.Null_Image_Handle;
   begin
      if Source'Length = 0 or else Draws_Nothing (Source) then
         return Adi.Image.Null_Image_Handle;
      end if;

      Img := Lookup_Image (Self, Cache_Key);
      if Img /= Adi.Image.Null_Image_Handle then
         return Img;
      end if;

      --  Built here, so this view owns it and must end it when the
      --  cache goes; within what this layout may parse.
      if Self.SVG_Pass /= Self.Layout_Passes then
         Self.SVG_Pass := Self.Layout_Passes;
         Self.SVG_Parsed := 0;
      end if;
      if Source'Length > Max_Pass_SVG_Bytes - Self.SVG_Parsed or else not May_Derive (Self) then
         return Adi.Image.Null_Image_Handle;
      end if;
      Self.SVG_Parsed := Self.SVG_Parsed + Source'Length;
      declare
         Own : constant Adi.Image.Image_Owner :=
           Adi.Image.Load_SVG_From_String (Source => Source, Current_Color => Color);
      begin
         Img := Adi.Image.To_Handle (Own);
         if Adi.Image.Is_Owned (Own) then
            Add_Image (Self, Cache_Key, Img, Own);
         end if;
      end;
      return Img;
   end Resolve_Inline_SVG;

   --  The default font size in device pixels at a content scale.
   function Default_Font_Px (Scale : Pixel_Type) return Pixel_Type is
     (Default_Root_Font_Size_Px * Pixel_Type'Max (0.01, Scale));

   function Html_Root_Font_Size_Px
     (Root_Font       : Length_Value;
      Scale           : Pixel_Type;
      Viewport_Width  : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0) return Pixel_Type
   is
      Base : constant Pixel_Type :=
        Length_To_Px
          (Root_Font,
           Container_Size  => Default_Root_Font_Size_Px,
           Font_Size       => Default_Root_Font_Size_Px,
           Root_Font_Size  => Default_Root_Font_Size_Px,
           Viewport_Width  => Viewport_Width,
           Viewport_Height => Viewport_Height);
      --  An expression scales each of its lengths as they come.
      function Part (P : Length_Value) return Float is
        (Float (Html_Root_Font_Size_Px (P, Scale, Viewport_Width, Viewport_Height)));
   begin
      if Root_Font.Unit = Calc then
         return Pixel_Type (Adi.CSS_Calc.Evaluate (Root_Font, Part'Access));
      end if;
      --  Resolved against the default size, which carries no content
      --  scale, so em, rem and % take it here along with px and dip.
      if Root_Font.Unit not in Vw | Vh | Pix then
         return Base * Pixel_Type'Max (0.01, Scale);
      end if;

      return Base;
   end Html_Root_Font_Size_Px;

   --  Only px and dip take the content scale. Em and rem take it from
   --  Font_Size and Root_Font_Size, which are device pixels with the
   --  scale already in them; Pct, Vw and Vh from a container or viewport
   --  that moves with it; Pix is already device pixels.
   function Html_Length_To_Px
     (L               : Length_Value;
      Scale           : Pixel_Type;
      Container_Size  : Pixel_Type := 0.0;
      Font_Size       : Pixel_Type := Default_Root_Font_Size_Px;
      Root_Font_Size  : Pixel_Type := Default_Root_Font_Size_Px;
      Viewport_Width  : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0) return Pixel_Type
   is
      --  An expression scales each of its lengths as they come.
      function Part (P : Length_Value) return Float is
        (Float (Html_Length_To_Px
                  (P, Scale, Container_Size, Font_Size, Root_Font_Size,
                   Viewport_Width, Viewport_Height)));
   begin
      if L.Unit = Calc then
         return Pixel_Type (Adi.CSS_Calc.Evaluate (L, Part'Access));
      elsif L.Unit in Px | Dip | Pix and then L.Amount = 0.0 then
         --  What the positive scales below leave of a zero, its sign kept.
         return Pixel_Type (L.Amount);
      end if;

      declare
         Base : constant Pixel_Type :=
           Length_To_Px
             (L,
              Container_Size  => Container_Size,
              Font_Size       => Font_Size,
              Root_Font_Size  => Root_Font_Size,
              Viewport_Width  => Viewport_Width,
              Viewport_Height => Viewport_Height);
      begin
         if L.Unit in Px | Dip then
            return Base * Pixel_Type'Max (0.01, Scale);
         end if;
         return Base;
      end;
   end Html_Length_To_Px;

   --  Resolve a style's font-size to device pixels, mirroring the global
   --  Font_Length_To_Px: Html_Length_To_Px plus the active text scale. The
   --  render path draws Text_Part items through Font_Length_To_Px (which
   --  applies the text scale), so measurement must apply it too — otherwise
   --  measured word advances come out narrower than the drawn glyphs and
   --  words overlap horizontally under an active text scale.
   function Html_Font_Size_To_Px
     (Style           : Resolved_Style;
      Scale           : Pixel_Type;
      Root_Font_Size  : Pixel_Type;
      Viewport_Width  : Pixel_Type;
      Viewport_Height : Pixel_Type) return Pixel_Type
   is
   begin
      return Pixel_Type'Max
        (1.0,
         Html_Length_To_Px
           (Style.Font_Size,
            Scale,
            Container_Size  => Default_Font_Px (Scale),
            Font_Size       => Default_Font_Px (Scale),
            Root_Font_Size  => Root_Font_Size,
            Viewport_Width  => Viewport_Width,
            Viewport_Height => Viewport_Height)
         * Get_Active_Text_Scale);
   end Html_Font_Size_To_Px;

   --  Text measured, and the time it took, since the view started:
   --  each layout reports what it added.
   Text_Measures : Natural := 0;
   Text_Time     : Duration := 0.0;

   function Measure_Text
     (Style : Resolved_Style;
      S     : String;
      Scale : Pixel_Type;
      Root_Font_Size : Pixel_Type;
      Viewport_Width : Pixel_Type;
      Viewport_Height : Pixel_Type;
      Shaping : Adi.Bidi.Shaping := Adi.Bidi.Shape_Default) return Size_2D
   is
      use type Adi.Bidi.Shaping;
      Started : constant Adi.Clock.Time := Adi.Clock.Now;
      Font_Px : constant Pixel_Type :=
        Html_Font_Size_To_Px
          (Style, Scale, Root_Font_Size, Viewport_Width, Viewport_Height);
      Font_Attrs : constant Adi.Font.Font_Attributes :=
        Adi.Font.Make_Attributes
          (Family     => Style.Font_Family,
           Size       => Float (Font_Px),
           Weight     => Style.Font_Weight,
           Style      => Style.Font_Style,
           Decoration => Style.Text_Decoration);
      Measured : Size_2D;
   begin
      Measured :=
        (if Shaping = Adi.Bidi.Shape_Default
         then Adi.Font.Measure_Text (Attrs => Font_Attrs, Content => S)
         else Adi.Font.Measure_Text
                (Attrs => Font_Attrs, Content => S, RTL => Shaping = Adi.Bidi.Shape_RTL));
      Text_Measures := Text_Measures + 1;
      Text_Time := Text_Time + Since (Started);

      if S'Length > 0 and then (Measured.Width <= 0.0 or else Measured.Height <= 0.0) then
         return
           (Width  => Pixel_Type'Max (1.0, Pixel_Type (S'Length) * Font_Px * 0.55),
            Height => Pixel_Type'Max (1.0, Font_Px * 1.2));
      end if;

      return Measured;
   end Measure_Text;

   --  The face a style's text is set in, as Adi.Font measured it.
   function Face_Metrics
     (Style           : Resolved_Style;
      Font_Px         : Pixel_Type) return Adi.Font.Font_Metrics is
     (Adi.Font.Metrics
        (Adi.Font.Make_Attributes
           (Family     => Style.Font_Family,
            Size       => Float (Font_Px),
            Weight     => Style.Font_Weight,
            Style      => Style.Font_Style,
            Decoration => Style.Text_Decoration)));

   --  A line's height in Style's face, Face, at Font_Px.
   function Line_Height_In
     (Style : Resolved_Style;
      Face  : Adi.Font.Font_Metrics;
      Font_Px : Pixel_Type;
      Scale : Pixel_Type;
      Root_Font_Size : Pixel_Type;
      Viewport_Width : Pixel_Type;
      Viewport_Height : Pixel_Type) return Pixel_Type
   is
      --  An M's height, or what a face that does not open would give it.
      M_H     : constant Pixel_Type :=
        (if Face.Valid and then Face.M_Height > 0.0 then Pixel_Type (Face.M_Height)
         else Pixel_Type'Max (1.0, Font_Px * 1.2));
      Natural_Line : Pixel_Type := Pixel_Type'Max (1.0, M_H);
      Result : Pixel_Type := 0.0;
   begin
      if Face.Valid then
         Natural_Line := Pixel_Type'Max (Natural_Line, Pixel_Type (Face.Line_Skip));
      end if;

      case Style.Line_Height.Kind is
         when LH_Normal =>
            Result := Natural_Line;
         when LH_Number =>
            Result := Pixel_Type'Max (1.0, Font_Px * Pixel_Type (Style.Line_Height.Multiplier));
         when LH_Length =>
            Result := Pixel_Type'Max
              (1.0,
               Html_Length_To_Px
                 (Style.Line_Height.Height,
                  Scale,
                  Container_Size => Font_Px,
                  Font_Size      => Font_Px,
                  Root_Font_Size => Root_Font_Size,
                  Viewport_Width => Viewport_Width,
                  Viewport_Height => Viewport_Height));
      end case;

      return Pixel_Type'Max (1.0, Result);
   end Line_Height_In;

   function Measure_Line_Height
     (Style : Resolved_Style;
      Scale : Pixel_Type;
      Root_Font_Size : Pixel_Type;
      Viewport_Width : Pixel_Type;
      Viewport_Height : Pixel_Type) return Pixel_Type
   is
      Font_Px : constant Pixel_Type :=
        Html_Font_Size_To_Px
          (Style, Scale, Root_Font_Size, Viewport_Width, Viewport_Height);
   begin
      return Line_Height_In
        (Style, Face_Metrics (Style, Font_Px), Font_Px,
         Scale, Root_Font_Size, Viewport_Width, Viewport_Height);
   end Measure_Line_Height;

   --  The ascent of a line Line_H high in Face.
   function Ascent_In (Face : Adi.Font.Font_Metrics; Line_H : Pixel_Type) return Pixel_Type is
      Asc : Pixel_Type := (if Face.Valid then Pixel_Type (Face.Ascent) else Line_H * 0.8);
   begin
      if Asc <= 0.0 then
         Asc := Line_H * 0.8;
      end if;
      return Pixel_Type'Min (Line_H, Pixel_Type'Max (1.0, Asc));
   end Ascent_In;

   --  A line of Style's text: Measure_Line_Height, and the ascent and
   --  descent of a line that high, from one look at its face.
   type Line_Metrics is record
      Height, Ascent, Descent : Pixel_Type := 0.0;
   end record;

   function Measure_Line
     (Style           : Resolved_Style;
      Scale           : Pixel_Type;
      Root_Font_Size  : Pixel_Type;
      Viewport_Width  : Pixel_Type;
      Viewport_Height : Pixel_Type) return Line_Metrics
   is
      Font_Px : constant Pixel_Type :=
        Html_Font_Size_To_Px
          (Style, Scale, Root_Font_Size, Viewport_Width, Viewport_Height);
      Face    : constant Adi.Font.Font_Metrics := Face_Metrics (Style, Font_Px);
      Desc    : constant Pixel_Type := (if Face.Valid then Pixel_Type (Face.Descent) else 0.0);
      Line_H  : constant Pixel_Type :=
        Line_Height_In
          (Style, Face, Font_Px, Scale, Root_Font_Size, Viewport_Width, Viewport_Height);
      Ascent  : constant Pixel_Type := Ascent_In (Face, Line_H);
   begin
      --  No face, or one that says nothing: what the ascent leaves.
      return (Height  => Line_H,
              Ascent  => Ascent,
              Descent =>
                (if Desc <= 0.0 then Pixel_Type'Max (0.0, Line_H - Ascent)
                 else Pixel_Type'Min (Line_H, Desc)));
   end Measure_Line;

   --  What of a style Measure_Line reads.
   type Line_Key is record
      Font_Family     : Font_Handle;
      Font_Size       : Length_Value;
      Font_Weight     : Font_Weight_Value;
      Font_Style      : Font_Style_Value;
      Text_Decoration : Text_Decoration_Value;
      Line_Height     : Line_Height_Value;
   end record;

   function Line_Key_Of (S : Resolved_Style) return Line_Key is
     ((S.Font_Family, S.Font_Size, S.Font_Weight, S.Font_Style, S.Text_Decoration,
       S.Line_Height));

   --  The link fragment under (X, Y), or 0.
   --  A link under it wins over a summary's box, which may be laid out
   --  after the links inside it.
   function Link_At
     (Self : Html_View;
      X, Y : Pixel_Type) return Natural
   is
      Summary : Natural := 0;
   begin
      --  Last first: what was laid out later is drawn on top.
      for I in reverse 1 .. Natural (Self.Links.Length) loop
         declare
            G : constant Rectangle := Self.Links.Element (Positive (I)).Geometry;
         begin
            if Has_Visible_Area (G)
              and then X >= G.X and then X <= G.X + G.Width
              and then Y >= G.Y and then Y <= G.Y + G.Height
            then
               if Length (Self.Links.Element (Positive (I)).Href) > 0 then
                  return I;
               elsif Summary = 0 then
                  Summary := I;
               end if;
            end if;
         end;
      end loop;

      return Summary;
   end Link_At;

   function Find_Link_At
     (Self : Html_View;
      X, Y : Pixel_Type) return String
   is
      I : constant Natural := Link_At (Self, X, Y);
   begin
      return (if I = 0 then "" else To_String (Self.Links (I).Href));
   end Find_Link_At;

   --  The a element under (X, Y), or 0.
   function Link_Node_At
     (Self : Html_View;
      X, Y : Pixel_Type) return Natural
   is
      I : constant Natural := Link_At (Self, X, Y);
   begin
      return (if I = 0 then 0 else Self.Links (I).Node);
   end Link_Node_At;

   --  The nodes the last layout made for ::before and ::after, dropped:
   --  each layout makes its own from the cascade it reads.
   procedure Drop_Generated (Self : in out Html_View) is
      use type Ada.Containers.Count_Type;
   begin
      while not Self.Nodes.Is_Empty and then Self.Nodes.Last_Element.Generated loop
         Self.Nodes.Delete_Last;
      end loop;
      if Self.Cascades.Length > Self.Nodes.Length then
         Self.Cascades.Set_Length (Self.Nodes.Length);
      end if;
      Self.Pseudo_Nodes.Clear;
   end Drop_Generated;

   --  The details element whose shown summary Index is, or 0.
   function Details_Of_Summary (Self : Html_View; Index : Positive) return Natural is
   begin
      if Self.Details.Is_Empty or else Index > Natural (Self.Nodes.Length) then
         return 0;
      end if;
      declare
         Parent   : constant Natural := Self.Nodes (Index).Parent;
         Position : constant Details_Maps.Cursor :=
           (if Parent = 0 then Details_Maps.No_Element else Self.Details.Find (Parent));
      begin
         return (if Details_Maps.Has_Element (Position)
                   and then Details_Maps.Element (Position).Summary = Index
                 then Parent else 0);
      end;
   end Details_Of_Summary;

   --  Element Index as layout reads it: of a closed details element, the
   --  summary it shows alone; its ::before first among its children and
   --  its ::after last, made the first time it is asked for where their
   --  content is text.
   function With_Generated (Self : in out Html_View; Index : Positive) return Node is
      N : Node := Self.Nodes.Element (Index);
      --  The pseudo-element rules matching it, searched for once.
      Hits : Rule_Index_Vectors.Vector;

      function Make (Pseudo : Adi.HTML_Selectors.Pseudo_Element; Tag : String) return Natural is
         No_Hits : Rule_Index_Vectors.Vector;
         Customs : constant Natural :=
           Custom_Set_Of (Self, Self.Cascades (Index).Customs, Hits, No_Hits, (others => <>), Pseudo);
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
         Rules   : constant Style_Rules := Pseudo_Rules (Self, Hits, Pseudo, Values);
      begin
         if not Opt_Content.Is_Set (Rules.Content)
           or else Rules.Content.Value.Kind /= Content_Text
         then
            return 0;
         end if;
         Self.Nodes.Append
           (Node'(Kind      => Element_Node,
                  Parent    => Index,
                  Position  => 0,
                  Generated => True,
                  Tag_Name  => To_Unbounded_String (Tag),
                  Attrs     => <>,
                  Children  => <>));
         declare
            Made : constant Positive := Positive (Self.Nodes.Last_Index);
            Text : constant String := Text_Of (Rules.Content.Value.Text);
         begin
            if Text'Length > 0 then
               if not Self.Bidi_Text and then Has_Bidi_Text (Text) then
                  Self.Bidi_Text := True;
               end if;
               Self.Nodes.Append
                 (Node'(Kind      => Text_Node,
                        Parent    => Made,
                        Position  => 1,
                        Generated => True,
                        Text      => To_Unbounded_String (Text)));
               Self.Nodes.Reference (Made).Children.Append (Positive (Self.Nodes.Last_Index));
            end if;
            return Made;
         end;
      end Make;
   begin
      if N.Kind /= Element_Node or else N.Generated then
         return N;
      end if;
      if not Self.Details.Is_Empty then
         declare
            Position : constant Details_Maps.Cursor := Self.Details.Find (Index);
         begin
            if Details_Maps.Has_Element (Position)
              and then not Details_Maps.Element (Position).Open
            then
               N.Children.Clear;
               if Details_Maps.Element (Position).Summary /= 0 then
                  N.Children.Append (Details_Maps.Element (Position).Summary);
               end if;
            end if;
         end;
      end if;
      if not Self.Has_Pseudo_Rules then
         return N;
      end if;
      if not Self.Pseudo_Nodes.Contains (Index) then
         declare
            Pair : Pseudo_Pair;
         begin
            Hits := Matching_Rules (Self, Index, Self.Pseudo_Index);
            Ensure_Cascade (Self, Index);
            Pair.Before := Make (Adi.HTML_Selectors.Before, "::before");
            Pair.After := Make (Adi.HTML_Selectors.After, "::after");
            Self.Pseudo_Nodes.Insert (Index, Pair);
         end;
      end if;
      declare
         Pair : constant Pseudo_Pair := Self.Pseudo_Nodes (Index);
      begin
         if Pair.Before /= 0 then
            N.Children.Prepend (Pair.Before);
         end if;
         if Pair.After /= 0 then
            N.Children.Append (Pair.After);
         end if;
      end;
      return N;
   end With_Generated;

   ---------------------------------------------------------------------------
   --  Layout_Document's types, here rather than in its frame, where an
   --  instance or an access type would hold its dispatch tables.
   ---------------------------------------------------------------------------

   --  Panels whose top Y was tentatively set while a margin was still
   --  pending. Their Geometry.Y is rewritten to the committed Y when
   --  Flush_Pending_Margin actually advances Y.
   package Pending_Top_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Positive);

   type List_Marker_Kind is (No_Marker, Text_Marker, Image_Marker);

   type List_Marker_Run (Kind : List_Marker_Kind := No_Marker) is record
      case Kind is
         when No_Marker =>
            null;
         when Text_Marker =>
            Text : Unbounded_String := Null_Unbounded_String;
         when Image_Marker =>
            Img : Adi.Image.Image_Handle := Adi.Image.Null_Image_Handle;
      end case;
   end record;

   type List_Context is record
      Node_Index  : Positive := 1;
      Ordered     : Boolean := False;
      Next_Number : Integer := 1;
   end record;

   package List_Context_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => List_Context);

   subtype Bidi_Level is Adi.Bidi.Algorithm.Level;

   type Line_Run_Record is record
      Item_Index : Positive := 1;
      Link_Index : Natural := 0;
      --  vertical-align: top or bottom place the run against the
      --  finished line; it is Height tall.
      Align      : Vertical_Align_Value := VA_Baseline;
      Height     : Pixel_Type := 0.0;
      --  An outside list marker, which sits beside the line rather than
      --  in it.
      Marker     : Boolean := False;
      --  In a block whose lines are reordered (Flow_State.Bidi_Block):
      --  its bidi level, and the innermost inline box around it on the
      --  line, an index into Flow_State.Line_Boxes, 0 for none.
      Level      : Bidi_Level := 0;
      Box        : Natural := 0;
      --  Room it takes past its end, in its level's direction: an inside
      --  list marker's gap.
      Gap        : Pixel_Type := 0.0;
   end record;

   package Line_Run_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Line_Run_Record);

   --  Normal_Sizing lays out for real. The other two are trial passes
   --  that only measure how far content reaches (Flow_State.Extent):
   --  at zero width for the min-content size, at unbounded width for
   --  the max-content size.

   --  An outside list marker, and where its item's content starts: its
   --  left edge, or its right edge in rtl.
   type Pending_Marker is record
      Marker : List_Marker_Run;
      Width  : Pixel_Type := 0.0;
      Height : Pixel_Type := 0.0;
      Gap    : Pixel_Type := 0.0;
      Left   : Pixel_Type := 0.0;
      Style  : Resolved_Style;
   end record;

   package Pending_Marker_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Pending_Marker);

   --  An inline element with a box: one that draws a background or a
   --  border, or a link's padded or bordered element, whose box is in
   --  the link's hit area. Its line fragments sit on the baseline, as
   --  tall as its font with its vertical padding and border, and do
   --  not change the line's height.
   type Inline_Box is record
      Style   : Resolved_Style;
      Drawn   : Boolean := True;
      --  The link it is in, and that link's a element; "" and 0 when
      --  none. For a shown summary's box, the summary.
      Href    : Unbounded_String;
      Node    : Natural := 0;
      --  It is a shown summary's box, which answers clicks.
      Toggles : Boolean := False;
      Border  : Edge_Pixels := Zero_Edges;
      Padding : Edge_Pixels := Zero_Edges;
      Ascent  : Pixel_Type := 0.0;
      Descent : Pixel_Type := 0.0;
      --  Where its fragment on the current line starts; negative
      --  until its content reaches the line.
      Frag_X  : Pixel_Type := -1.0;
      --  No fragment of it is on an earlier line.
      First   : Boolean := True;
      --  The item kept for its fragment on the current line, ahead of
      --  the fragment's content so it draws beneath it; 0 while none.
      Slot    : Natural := 0;
      --  Its start margin, and its start border and padding.
      Lead, Edge  : Pixel_Type := 0.0;
      --  Any of its content is laid out.
      Has_Content : Boolean := False;
      --  A wrap is moving it, start edge and all, to the next line.
      Carry       : Boolean := False;
      --  The relative range open around it.
      Shift       : Natural := 0;
      --  vertical-align: top or bottom put it against the line's edge.
      Align       : Vertical_Align_Value := VA_Baseline;
      --  Reordered lines (Flow_State.Bidi_Block): its margins; its
      --  parent's direction is rtl, so its right edges are its start
      --  ones; its entry in Flow_State.Line_Boxes, 0 while it has none
      --  on the line; and the level its last kept item was for, the next
      --  content at another level keeping one more.
      Margin      : Edge_Pixels := Zero_Edges;
      Parent_RTL  : Boolean := False;
      Line_Box    : Natural := 0;
      Slot_Level  : Integer := -1;
   end record;

   package Inline_Box_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Inline_Box);

   --  An inline box on a line being reordered: what the line's visual
   --  order places its edges and fragments by. Has_Start: its start
   --  edges are on this line, its first; Has_End: its end edges, it
   --  closing on it. Run_Pos: the runs on the line before it joined, for
   --  one with nothing in it on the line, placed as a run of no width.
   type Line_Box is record
      Box       : Inline_Box;
      Parent    : Natural := 0;
      Run_Pos   : Natural := 0;
      Has_Start : Boolean := False;
      Has_End   : Boolean := False;
      --  Its item kept for this line, 0 for none.
      Primary   : Natural := 0;
      --  Its place among the marks and boxes joining the line.
      Seq       : Natural := 0;
   end record;

   package Line_Box_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Line_Box);

   --  An item kept for a fragment of the box Owner (an index into the
   --  line's boxes), past its first: content at another level.
   type Line_Slot is record
      Owner : Positive := 1;
      Slot  : Positive := 1;
   end record;

   package Line_Slot_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Line_Slot);

   --  An isolate initiator or PDI an inline element puts on a reordered
   --  line: no width, but a level that takes part in the line's order.
   --  Run_Pos: the runs on the line before it; Seq: its place among the
   --  marks and boxes joining the line.
   type Line_Mark is record
      Run_Pos : Natural := 0;
      Seq     : Natural := 0;
      Level   : Bidi_Level := 0;
   end record;

   package Line_Mark_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Line_Mark);

   --  A run, or an empty box, on a line being reordered: Run indexes the
   --  line's runs, 0 for the empty Box.
   type Line_Atom is record
      Run   : Natural := 0;
      Box   : Natural := 0;
      Width : Pixel_Type := 0.0;
      Level : Bidi_Level := 0;
      --  Of Width, the run's Gap.
      Gap   : Pixel_Type := 0.0;
   end record;

   package Line_Atom_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Line_Atom);

   --  What reordering a line keeps of each of its boxes: the visual
   --  places of its first and last atom, its own atoms and inner boxes,
   --  whether a fragment of it is open and where, and the items it has
   --  used of the ones it kept past its first.
   type Box_Walk is record
      Min_P       : Natural := Natural'Last;
      Max_P       : Natural := 0;
      --  Those of its runs alone; Run_Max 0 for none.
      Run_Min     : Natural := Natural'Last;
      Run_Max     : Natural := 0;
      Own, Kids   : Natural := 0;
      Open        : Boolean := False;
      X1          : Pixel_Type := 0.0;
      Has_Left    : Boolean := False;
      Primary_Used : Boolean := False;
      Extra_First : Natural := 0;
      Extra_Count : Natural := 0;
      Extra_Used  : Natural := 0;
   end record;

   package Box_Walk_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Box_Walk);

   --  A text node's or an atomic inline's resolved bidi levels: from
   --  First in the layout's level store, one per byte of its text (one
   --  for an atomic inline), each the level of the character holding it,
   --  plus Bidi_RTL_Para when its paragraph is right-to-left. 0: none.
   --  For a block, whether its inline content was read, whether its
   --  lines are reordered, and its first paragraph's level.
   type Bidi_Node is record
      First    : Natural := 0;
      Prepared : Boolean := False;
      Bidi     : Boolean := False;
      Para     : Bidi_Level := 0;
      --  For an inline element whose unicode-bidi isolates, First is the
      --  level of the isolate initiator it opens with, Close_At that of
      --  the PDI it closes with; 0: none.
      Close_At : Natural := 0;
   end record;

   package Bidi_Node_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Bidi_Node);

   package Code_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Adi.Bidi_Data.Code_Point,
      "=" => Adi.Bidi_Data."=");

   --  A text node or an atomic inline read into a block's bidi text, and
   --  its first character there.
   type Bidi_Part_Kind is (Text_Part_Kind, Atomic_Part, Isolate_Open, Isolate_Close);

   type Bidi_Part is record
      Node  : Positive := 1;
      First : Positive := 1;
      Kind  : Bidi_Part_Kind := Text_Part_Kind;
   end record;

   package Bidi_Part_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Bidi_Part);

   --  An element open while a block's inline content is read: its
   --  children and the next one, its style, and the bidi controls its
   --  unicode-bidi opens and closes it with (CSS Writing Modes 3, 2.4.2),
   --  0 for none.
   type Bidi_Frame is record
      Children         : Node_Index_Vectors.Vector;
      Next             : Positive := 1;
      --  The element, when it isolates; else 0.
      Isolates         : Natural := 0;
      Style            : Resolved_Style;
      Open_1, Open_2   : Natural := 0;
      Close_1, Close_2 : Natural := 0;
      --  Its controls are open in the paragraph being read: not when a
      --  break left them out past Max_Bidi_Reopened.
      Opened           : Boolean := True;
   end record;

   package Bidi_Frame_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Bidi_Frame);

   type Level_Byte is mod 2 ** 8;
   Bidi_RTL_Para : constant Level_Byte := 128;

   package Level_Byte_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Level_Byte);

   --  Text resolved as a paragraph of its own at level Para: Levels
   --  holds one entry per byte, as Bidi_Node's do.
   procedure Resolve_Own_Levels
     (Text   : String;
      Para   : Bidi_Level;
      Levels : out Level_Byte_Vectors.Vector)
   with No_Inline
   is
      use Adi.Bidi.Algorithm;
      Count : Natural := 0;
      I     : Natural := Text'First;
      Code  : Natural;
      Size  : Positive;
   begin
      Levels.Clear;
      while I <= Text'Last loop
         Adi.Bidi.Decode (Text, I, Code, Size);
         Count := Count + 1;
         I := I + Size;
      end loop;
      if Count = 0 then
         return;
      end if;
      declare
         Codes_H  : Code_Arrays.Holder (1, Count);
         Codes    : Code_Array renames Codes_H.Data.all;
         Lv_H     : Level_Arrays.Holder (1, Count);
         Lv       : Level_Array renames Lv_H.Data.all;
         Got_Para : Level;
         K        : Natural := 0;
      begin
         I := Text'First;
         while I <= Text'Last loop
            Adi.Bidi.Decode (Text, I, Code, Size);
            K := K + 1;
            Codes (K) := Adi.Bidi_Data.Code_Point (Code);
            I := I + Size;
         end loop;
         Resolve (Codes, (if Para mod 2 = 1 then Given_RTL else Given_LTR), Lv, Got_Para);
         Levels.Reserve_Capacity (Ada.Containers.Count_Type (Text'Length));
         I := Text'First;
         K := 0;
         while I <= Text'Last loop
            Adi.Bidi.Decode (Text, I, Code, Size);
            K := K + 1;
            for B in 1 .. Size loop
               Levels.Append
                 (Level_Byte (Lv (K)) + (if Got_Para = 1 then Bidi_RTL_Para else 0));
            end loop;
            I := I + Size;
         end loop;
      end;
   end Resolve_Own_Levels;

   --  The document may hold what bidi reordering changes: a character
   --  that is right-to-left, an Arabic number or a right-to-left
   --  embedding, override or isolate control; an element whose
   --  directionality is rtl; or a style seen giving direction: rtl.
   function Bidi_Possible (Self : Html_View) return Boolean is
     (Self.Bidi_Text or else Self.Bidi_Dir or else Self.Bidi_RTL_Seen);

   --  A fragment of an inline box on the current line, drawn once the
   --  line's baseline is final. The side edges are on its first and
   --  last fragments only.
   type Box_Fragment is record
      Box       : Inline_Box;
      Slot      : Natural := 0;
      X1, X2    : Pixel_Type := 0.0;
      Has_Left  : Boolean := True;
      Has_Right : Boolean := True;
   end record;

   package Box_Fragment_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Box_Fragment);

   --  The flow cursor, in one record so it can be saved and restored
   --  whole. Document space: the origin is the top-left of the
   --  content box and the scroll offset is not in it. Emit_Items
   --  places the result where the widget currently is and however
   --  far it is scrolled, which is what lets one layout outlive both.
   type Flow_State is record
      Block_Left  : Pixel_Type := 0.0;
      Block_Right : Pixel_Type := 0.0;
      X : Pixel_Type := 0.0;
      Y : Pixel_Type := 0.0;

      Line_Base_H       : Pixel_Type := 1.0;
      Line_Base_Ascent  : Pixel_Type := 1.0;
      Line_Base_Descent : Pixel_Type := 0.0;
      Current_Line_H       : Pixel_Type := 1.0;
      Current_Line_Ascent  : Pixel_Type := 1.0;
      Current_Line_Descent : Pixel_Type := 0.0;
      Current_Line_Align   : Text_Align_Value := Text_Start;
      --  The block's direction is rtl: its lines run from the right.
      Current_Line_RTL     : Boolean := False;
      Pending_Space : Boolean := False;

      --  Vertical margin collapsing: the margins pending, adjacent ones
      --  and those reaching through transparent parents, as the largest
      --  positive and the most negative of them, whose sum is the gap.
      Pending_Pos : Pixel_Type := 0.0;
      Pending_Neg : Pixel_Type := 0.0;

      Pending_Tops : Pending_Top_Vectors.Vector;
      Line_Runs    : Line_Run_Vectors.Vector;

      --  Right margins and padding of the open blocks, from the line's
      --  right edge out to the box being laid out.
      Right_Inset : Pixel_Type := 0.0;
      --  The furthest any content reached, right insets included.
      Extent      : Pixel_Type := 0.0;
      Sizing      : Sizing_Mode := Normal_Sizing;
      --  What a flex or grid item's own percentage margins and
      --  padding resolve against: its container's width. Negative
      --  outside Lay_Out_Item.
      Item_Base   : Pixel_Type := -1.0;

      --  Outside list markers waiting for the first line their items
      --  put content on.
      Pending_Markers : Pending_Marker_Vectors.Vector;

      --  The inline boxes open around the content, innermost last,
      --  and the fragments the current line has closed.
      Open_Boxes     : Inline_Box_Vectors.Vector;
      Line_Fragments : Box_Fragment_Vectors.Vector;
      --  The line's content ends in a space, which a following one
      --  collapses into.
      Ends_In_Space  : Boolean := False;
      --  The pending space was written where lines may wrap: a line
      --  may break at it whatever follows it.
      Space_Breaks   : Boolean := True;

      --  The floats of the block formatting context being laid out.
      Floats         : Adi.HTML_Floats.Float_Area;

      --  The block's paragraphs are resolved by the bidi algorithm: each
      --  line is reordered by its runs' levels. The paragraph's level,
      --  the level of the pending space, and the inline boxes on the
      --  line with the items they keep past their first.
      Bidi_Block  : Boolean := False;
      Bidi_Para   : Bidi_Level := 0;
      Space_Level : Bidi_Level := 0;
      Line_Boxes  : Line_Box_Vectors.Vector;
      Line_Slots  : Line_Slot_Vectors.Vector;
      Line_Marks  : Line_Mark_Vectors.Vector;
      Line_Seq    : Natural := 0;
   end record;

   --  Absolutely positioned elements, out of the flow and laid out
   --  after it, over it: each with where the flow would have put it and
   --  its containing block, an index into Containing or 0 for the view.
   type Absolute_Entry is record
      Element      : Positive;
      Parent_Style : Resolved_Style;
      Link         : Unbounded_String;
      Static_X     : Pixel_Type := 0.0;
      Static_Y     : Pixel_Type := 0.0;
      Block        : Natural := 0;
      --  The a element it is in, or 0.
      Link_Node    : Natural := 0;
   end record;

   package Absolute_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Absolute_Entry);

   --  A positioned block: its panel, its border, and the relative
   --  offsets open around it, which move it once the layout is done.
   --  Its padding box is read from the panel when its absolutes are
   --  laid out, after anything that sizes the panel late.
   type Containing_Block is record
      Panel  : Positive := 1;
      Border : Edge_Pixels := Zero_Edges;
      DX, DY : Pixel_Type := 0.0;
      --  The innermost clip at it or around it: what clips the
      --  absolutes it contains.
      Clip   : Natural := 0;
   end record;

   package Containing_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Containing_Block);

   --  Each float's items, which paint above the in-flow blocks around
   --  it once the layout is done.
   type Item_Range is record
      First, Last : Positive := 1;
   end record;

   package Item_Range_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Item_Range);

   --  A relatively positioned element's items and links, moved by its
   --  offset once the layout is done; and the sum of the offsets open
   --  around the flow, which what is placed later must take on.
   type Shift_Entry is record
      First_Item, Last_Item : Natural := 0;
      First_Link, Last_Link : Natural := 0;
      DX, DY                : Pixel_Type := 0.0;
      --  The entry open around it, and whether its range is closed.
      Parent                : Natural := 0;
      Closed                : Boolean := False;
   end record;

   package Shift_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Shift_Entry);

   --  A block that clips what overflows it, on one axis or both: its
   --  panel and border, and the items and links inside it. Applied
   --  once everything has moved, the panel with the rest.
   type Clip_Entry is record
      Panel                 : Positive := 1;
      Border                : Edge_Pixels := Zero_Edges;
      Clip_X, Clip_Y        : Boolean := True;
      First_Item, Last_Item : Natural := 0;
      First_Link, Last_Link : Natural := 0;
      --  The clip open around it, or 0.
      Parent                : Natural := 0;
   end record;

   package Clip_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Clip_Entry);

   --  One flex or grid item: an element child, or a run of text and
   --  breaks among the children of Holder (the container when 0), First
   --  to Last. Held in an element of display: contents, it inherits
   --  from that element's style and is in its link.
   type Item_Source is record
      Element     : Natural := 0;
      First, Last : Positive := 1;
      Holder      : Natural := 0;
      --  The holder's style, interned; unset while Holder is 0.
      Held_Style  : Resolved_Handle := Default_Handle;
      Held_Link   : Unbounded_String;
   end record;

   package Item_Source_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Item_Source);

   type Flow_State_Access is access Flow_State;

   procedure Free is new Ada.Unchecked_Deallocation (Flow_State, Flow_State_Access);

   --  What a trial undoes: how long what layout makes was before it,
   --  and the list contexts open.
   type Trial_Marks is record
      Items, Links, Absolutes, Floats, Shifts, Clips, Masks : Ada.Containers.Count_Type := 0;
      Unloaded : Natural := 0;
      Lists    : List_Context_Vectors.Vector;
   end record;

   --  What a flex or grid container learns about each of its items
   --  before it places them.
   type Item_Measure is record
      Style       : aliased Resolved_Style;
      --  What the solver places the item by.
      Margin      : Edge_Pixels := Zero_Edges;
      --  What the item's own flow places it by: an atomic item places
      --  nothing, and hr keeps its margins in its own flow.
      Flow_Margin : Edge_Pixels := Zero_Edges;
      Min_C       : Pixel_Type := 0.0;
      Max_C       : Pixel_Type := 0.0;
      Decl_W      : Pixel_Type := Pixel_Type'Last;
      Decl_H      : Pixel_Type := Pixel_Type'Last;
   end record;

   type Item_Measure_Array is array (Positive range <>) of Item_Measure;

   --  An item's measured style, read while it is laid out.
   type Style_Ref is access constant Resolved_Style;

   --  What a flex container keeps while its items are measured and
   --  laid out: on the heap.
   type Flex_State (Count : Natural) is limited record
      Dir        : Flex_Direction_Value := Row;
      Is_Row     : Boolean := True;
      Left       : Pixel_Type := 0.0;
      Avail      : Pixel_Type := 0.0;
      --  A trial pass sizes content, not a box: percentages of the
      --  container count as nothing there.
      Pct_Base   : Pixel_Type := 0.0;
      Fixed_H    : Pixel_Type := 0.0;
      --  Lines are laid out in no less than min-height asks for.
      Min_H      : Pixel_Type := 0.0;
      Of_H       : Pixel_Type := 0.0;
      Column_Gap : Pixel_Type := 0.0;
      Row_Gap    : Pixel_Type := 0.0;
      Main_Gap   : Pixel_Type := 0.0;
      Cross_Gap  : Pixel_Type := 0.0;
      Top        : Pixel_Type := 0.0;
      Ctx        : Flex_Layout_Context;
      Infos_H    : Heap_Flex_Infos.Holder (1, Count);
   end record;

   type Flex_State_Access is access Flex_State;

   procedure Free is new Ada.Unchecked_Deallocation (Flex_State, Flex_State_Access);

   --  What a grid container keeps while its items are measured and
   --  laid out: on the heap.
   type Grid_State (Count : Positive) is limited record
      Left, Avail, Pct_Base, Of_H, Top : Pixel_Type := 0.0;
      Ctx         : Grid_Layout_Context;
      Cols        : Heap_Pixels.Array_Access;
      Kids_H      : Heap_Grid_Infos.Holder (1, Count);
      Box_W_H     : Heap_Pixels.Holder (1, Count);
      Boxes_H     : Heap_Rectangles.Holder (1, Count);
      Bottom_Edge : Pixel_Type := 0.0;
   end record;

   type Grid_State_Access is access Grid_State;

   procedure Free is new Ada.Unchecked_Deallocation (Grid_State, Grid_State_Access);

   procedure Free is new Ada.Unchecked_Deallocation
     (Layout_Util.Pixel_Array, Heap_Pixels.Array_Access);

   procedure Release (G : in out Grid_State_Access) is
   begin
      if G /= null then
         Free (G.Cols);
         Free (G);
      end if;
   end Release;

   --  The rows, captions and cells Collect_Table found, and the table's
   --  sizes; on the heap, held while its cells are laid out.
   type Table_State is limited record
      Left, Avail : Pixel_Type := 0.0;
      Measuring   : Boolean := False;
      Pct_Base    : Pixel_Type := 0.0;
      Rows        : Row_Lists.Capped_Vector;
      Cells       : Table_Cell_Vectors.Vector;
      Captions    : Node_Index_Vectors.Vector;
      Spacing     : Pixel_Type := 0.0;
      Col_Count   : Natural := 0;
      Row_Count   : Natural := 0;
      Sizes       : Table_Sizes_Access;
      Used_W      : Pixel_Type := 0.0;
      Top         : Pixel_Type := 0.0;
      --  Its direction is rtl: column 1 is at the right.
      RTL         : Boolean := False;
   end record;

   type Table_State_Access is access Table_State;

   procedure Free is new Ada.Unchecked_Deallocation (Table_State, Table_State_Access);

   procedure Release (T : in out Table_State_Access) is
   begin
      if T /= null then
         Free (T.Sizes);
         Free (T);
      end if;
   end Release;

   --  What an inline element's end adds after its content: its end
   --  edges, and its box closed when it has one.
   --  Its end edges: the right ones, or in an rtl line the left ones.
   type Inline_Ends is record
      Boxed       : Boolean := False;
      Margin_End  : Pixel_Type := 0.0;
      Border_End  : Pixel_Type := 0.0;
      Padding_End : Pixel_Type := 0.0;
   end record;

   --  What Layout_Node does with an element Begin_Element opened: lay
   --  out its children in its place, lay it out as a float, or as a
   --  box; or nothing more.
   type Element_Step is (Step_Done, Step_Contents, Step_Float, Step_Box);

   --  What laying out an element keeps while its content is laid out.
   --  On the heap: elements nest Max_Depth deep, each level holding
   --  one, and Layout_Node's frame holds only the access.
   type Element_State is record
      N               : Node;
      Style           : Resolved_Style;
      Link_Href       : Unbounded_String;
      Outer_Link_Node : Natural := 0;
      Rel_Shift       : Natural := 0;
      Step            : Element_Step := Step_Done;
      --  A box: laid out as a block, or inline.
      Block_Flow        : Boolean := False;
      Prev_Right_Inset  : Pixel_Type := 0.0;
      Prev_Base_H       : Pixel_Type := 0.0;
      Prev_Base_Ascent  : Pixel_Type := 0.0;
      Prev_Base_Descent : Pixel_Type := 0.0;
      Prev_Block_Left   : Pixel_Type := 0.0;
      Prev_Block_Right  : Pixel_Type := 0.0;
      --  The edges it is laid out between: its containing block's,
      --  narrowed by the floats beside it when it lays out floats of
      --  its own.
      Outer_Left        : Pixel_Type := 0.0;
      Outer_Right       : Pixel_Type := 0.0;
      --  It is a block formatting context of its own: its floats stay
      --  inside it, and it keeps clear of the floats around it.
      New_Context       : Boolean := False;
      Outer_Floats      : Adi.HTML_Floats.Float_Area;
      Prev_Line_Align   : Text_Align_Value := Text_Start;
      Prev_Line_RTL     : Boolean := False;
      Prev_Bidi_Block   : Boolean := False;
      Prev_Bidi_Para    : Bidi_Level := 0;
      Local_Container_W : Pixel_Type := 0.0;
      Margin_Edges      : Edge_Pixels := Zero_Edges;
      Padding_Edges     : Edge_Pixels := Zero_Edges;
      Border_Px         : Edge_Pixels := Zero_Edges;
      --  Padding and border together: what separates the content from
      --  the panel's edge.
      Inset_Edges       : Edge_Pixels := Zero_Edges;
      List_Context_Pushed : Boolean := False;
      --  A shown summary: its entry in the links, which its box answers
      --  clicks for; 0 otherwise.
      Toggle_Link       : Natural := 0;
      Block_Item_Index  : Natural := 0;
      Block_Top_Y       : Pixel_Type := 0.0;
      Block_Left_X      : Pixel_Type := 0.0;
      Panel_Width       : Pixel_Type := 0.0;
      --  A border-box width that width, min-width or max-width
      --  decided, and the border-box height limits; a flex or grid
      --  item's container decides those instead.
      Box_W_Set         : Boolean := False;
      Box_W             : Pixel_Type := 0.0;
      Height_Set        : Boolean := False;
      Decl_Box_H        : Pixel_Type := Pixel_Type'Last;
      Min_Box_H         : Pixel_Type := 0.0;
      Max_Box_H         : Pixel_Type := Pixel_Type'Last;
      Prev_Def_H        : Pixel_Type := 0.0;
      Prev_Min_H        : Pixel_Type := 0.0;
      Box_Closed        : Boolean := False;
      --  Inline boxes open around this block: it splits them, and its
      --  own lines are not part of them.
      Outer_Boxes       : Inline_Box_Vectors.Vector;
      --  This block's entry in Containing when it is positioned, and
      --  in Clips when it clips; 0 otherwise.
      Containing_Index  : Natural := 0;
      Clip_Index        : Natural := 0;
      --  A table sized by its content, and its content's widths.
      Measure_Table     : Boolean := False;
      Fit_Min, Fit_Max  : Pixel_Type := -1.0;
   end record;

   type Element_State_Access is access Element_State;

   procedure Free is new Ada.Unchecked_Deallocation
     (Element_State, Element_State_Access);

   procedure Layout_Document
     (Self : in out Html_View; Result : out Document_Layout) is
      Main_Style       : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      --  Copied: read again 1400+ lines down, well past any call this
      --  function makes in between.
      --  What the document inherits from the widget. The widget's own
      --  opacity and visibility are its own, drawn by its renderer, and
      --  not the page's to inherit.
      Text_Part_Style : constant Resolved_Style :=
        (Get_Resolved_Part_Style (Self, Text_Part)
         with delta Opacity => Opacity_Opaque, Visibility => Visibility_Visible);
      Content          : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
      Root_Font_Px     : constant Pixel_Type :=
        Pixel_Type'Max
          (1.0,
           Html_Root_Font_Size_Px
             (Self.Root_Font_Size,
              Self.Content_Scale,
              Content.Width,
              Content.Height));

      Document_Rules   : Style_Rules := Tag_Default_Style ("body");
      Document_Style   : Resolved_Style;
      --  The item painting body's background over the canvas, or 0.
      Canvas_Index     : Natural := 0;
      --  The body element whose background the canvas took, or 0: its
      --  own box paints none.
      Canvas_Body      : Natural := 0;
      Flow_Items       : Natural := 0;

      List_Stack : List_Context_Vectors.Vector;

      Flow : Flow_State := (Block_Right => Content.Width, others => <>);

      --  The a element whose content is being laid out, or 0.
      Link_Node : Natural := 0;

      --  The content height of the innermost block with a declared one,
      --  what a percentage height is of; negative while that is auto.
      Block_Def_H : Pixel_Type := -1.0;
      --  The content height the innermost block's min-height asks for, 0
      --  for none: what a flex container lays its lines out in, at least.
      Block_Min_H : Pixel_Type := 0.0;

      Absolutes : Absolute_Vectors.Vector;

      --  Each float's items.
      Float_Ranges : Item_Range_Vectors.Vector;
      --  The items each absolute added, laid out after the flow: the
      --  floats inside one paint above the rest of it.
      Absolute_Ranges : Item_Range_Vectors.Vector;
      --  The table whose widest content is being measured, whose
      --  captions that measure passes over; 0 for none.
      Captionless : Natural := 0;
      --  The positioned blocks, and the ones open around the flow,
      --  innermost last.
      Containing      : Containing_Vectors.Vector;
      Open_Containing : Node_Index_Vectors.Vector;

      Clips : Clip_Vectors.Vector;

      --  Panels of elements with a mask-image, each followed by the
      --  item its mask is drawn in, filled once the layout is final.
      Masked : Node_Index_Vectors.Vector;
      --  The innermost clip open around the flow, or 0.
      Open_Clip : Natural := 0;

      Shifts : Shift_Vectors.Vector;
      --  The innermost open entry, or 0.
      Open_Shift : Natural := 0;
      Rel_DX, Rel_DY : Pixel_Type := 0.0;

      --  Bidi: the document may hold what needs reordering; the levels of
      --  the text nodes and atomic inlines whose blocks Prepare_Bidi read;
      --  the text node being laid out, 0 for none.
      Bidi_Gate   : constant Boolean := Bidi_Possible (Self);
      Bidi_Nodes  : Bidi_Node_Vectors.Vector;
      Bidi_Store  : Level_Byte_Vectors.Vector;
      Bidi_Source : Natural := 0;
      --  An inside list marker is being added: one run at the paragraph's
      --  level, shaped as it is.
      Placing_Inside_Marker : Boolean := False;

      --  The level Bidi_Store holds for byte Byte of node Node's text, its
      --  paragraph's level in Para; -1 when it holds none.
      function Stored_Level
        (Node : Natural; Byte : Positive; Para : out Bidi_Level) return Integer
      is
      begin
         Para := Flow.Bidi_Para;
         if Node = 0 or else Node > Natural (Bidi_Nodes.Length)
           or else Bidi_Nodes (Node).First = 0
           or else Bidi_Nodes (Node).First + Byte - 1 > Natural (Bidi_Store.Length)
         then
            return -1;
         end if;
         declare
            V : constant Level_Byte := Bidi_Store (Bidi_Nodes (Node).First + Byte - 1);
         begin
            Para := (if V >= Bidi_RTL_Para then 1 else 0);
            return Integer (V mod Bidi_RTL_Para);
         end;
      end Stored_Level;

      --  Drops the last item, a kept item nothing filled. A range opened
      --  after it starts where the next item now goes.
      procedure Drop_Last_Item is
         S : Natural := Open_Shift;
      begin
         Result.Items.Delete_Last;
         --  A reordered line's boxes no longer keep it.
         if not Flow.Line_Slots.Is_Empty
           and then Flow.Line_Slots.Last_Element.Slot > Natural (Result.Items.Length)
         then
            Flow.Line_Slots.Delete_Last;
         end if;
         for LB of Flow.Line_Boxes loop
            if LB.Primary > Natural (Result.Items.Length) then
               LB.Primary := 0;
            end if;
         end loop;
         while S /= 0 loop
            if Shifts (S).First_Item > Natural (Result.Items.Length) + 1 then
               Shifts.Reference (S).First_Item := Natural (Result.Items.Length) + 1;
            end if;
            S := Shifts (S).Parent;
         end loop;
      end Drop_Last_Item;

      --  The offsets of the closed ranges from S outward: what a link
      --  added after they closed must take on itself.
      procedure Closed_Offsets (S : Natural; DX, DY : out Pixel_Type) is
         K : Natural := S;
      begin
         DX := 0.0;
         DY := 0.0;
         while K /= 0 loop
            if Shifts (K).Closed then
               DX := DX + Shifts (K).DX;
               DY := DY + Shifts (K).DY;
            end if;
            K := Shifts (K).Parent;
         end loop;
      end Closed_Offsets;

      Block_Left  : Pixel_Type renames Flow.Block_Left;
      Block_Right : Pixel_Type renames Flow.Block_Right;
      X : Pixel_Type renames Flow.X;
      Y : Pixel_Type renames Flow.Y;
      Line_Base_H       : Pixel_Type renames Flow.Line_Base_H;
      Line_Base_Ascent  : Pixel_Type renames Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames Flow.Line_Base_Descent;
      Current_Line_H       : Pixel_Type renames Flow.Current_Line_H;
      Current_Line_Ascent  : Pixel_Type renames Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames Flow.Current_Line_Descent;
      Current_Line_Align   : Text_Align_Value renames Flow.Current_Line_Align;
      Current_Line_RTL     : Boolean renames Flow.Current_Line_RTL;
      Pending_Space : Boolean renames Flow.Pending_Space;

      --  The gap the margins pending make, and the one they would make
      --  with M among them.
      function Pending_Margin return Pixel_Type is (Flow.Pending_Pos + Flow.Pending_Neg);
      function Pending_With (M : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max (Flow.Pending_Pos, M) + Pixel_Type'Min (Flow.Pending_Neg, M));

      procedure Collapse_Into (M : Pixel_Type) is
      begin
         Flow.Pending_Pos := Pixel_Type'Max (Flow.Pending_Pos, M);
         Flow.Pending_Neg := Pixel_Type'Min (Flow.Pending_Neg, M);
      end Collapse_Into;

      procedure Set_Pending (M : Pixel_Type) is
      begin
         Flow.Pending_Pos := Pixel_Type'Max (0.0, M);
         Flow.Pending_Neg := Pixel_Type'Min (0.0, M);
      end Set_Pending;
      Pending_Tops : Pending_Top_Vectors.Vector renames Flow.Pending_Tops;
      Line_Runs    : Line_Run_Vectors.Vector renames Flow.Line_Runs;
      --  The style the last text run was drawn in, and its handle: the
      --  runs of one element share it, and interning hashes all of it.
      Last_Run_Style  : Resolved_Style;
      Last_Run_Handle : Resolved_Handle;
      Last_Run_Valid  : Boolean := False;

      --  Likewise the last block's panel: siblings are often styled
      --  alike, and each is laid out again by every measurement.
      Last_Panel_Style  : Resolved_Style;
      Last_Panel_Handle : Resolved_Handle;
      Last_Panel_Valid  : Boolean := False;
      --  The style a flex or grid item was measured with, and the item,
      --  while it is laid out as one: its Begin_Element takes it rather
      --  than resolving it again. 0 for none.
      Item_Style     : Style_Ref;
      Item_Style_For : Natural := 0;

      --  Measure_Line in this layout, whose other inputs it holds still,
      --  and the last line it gave: blocks and runs alike repeat a face.
      Last_Line_Key   : Line_Key;
      Last_Line       : Line_Metrics;
      Last_Line_Valid : Boolean := False;

      function Line_Of (Style : Resolved_Style) return Line_Metrics is
         Key : constant Line_Key := Line_Key_Of (Style);
      begin
         if not Last_Line_Valid or else Key /= Last_Line_Key then
            Last_Line :=
              Measure_Line (Style, Self.Content_Scale, Root_Font_Px, Content.Width, Content.Height);
            Last_Line_Key := Key;
            Last_Line_Valid := True;
         end if;
         return Last_Line;
      end Line_Of;

      --  Space_Break: Text starts with a space a line may break at,
      --  whether or not Style lets Text itself wrap. Source: where Text
      --  past its first Lead bytes, spaces the run puts before it, starts
      --  in the text node being laid out (Bidi_Source); 0 when it is not
      --  from it. On a reordered line a run takes its characters' levels:
      --  the node's, the pending space's for the Lead bytes and for a
      --  run of spaces, else those Text has as a paragraph of its own.
      procedure Add_Text_Run
        (Text        : String;
         Href        : String;
         Style       : Resolved_Style;
         Space_Break : Boolean := False;
         Source      : Natural := 0;
         Lead        : Natural := 0);

      --  Node: the img or svg element, whose level a reordered line
      --  places it by.
      procedure Add_Image_Run
        (Img        : Adi.Image.Image_Handle;
         Width      : Pixel_Type;
         Height     : Pixel_Type;
         Href       : String;
         Style      : Resolved_Style;
         Node       : Natural := 0);

      procedure Flush_Pending_Margin;

      function Resolve_Box_Edges
        (Box             : CSS_Box_Value;
         Style           : Resolved_Style;
         Container_Width : Pixel_Type) return Edge_Pixels;

      --  Auto margins resolve to zero here: html_view lays out its own
      --  block flow and does not distribute leftover width.
      function Resolve_Margin_Edges
        (M               : Margin_Sides;
         Style           : Resolved_Style;
         Container_Width : Pixel_Type) return Edge_Pixels;

      function Local_Font_Size_Px (Style : Resolved_Style) return Pixel_Type is
      begin
         return Pixel_Type'Max
           (1.0,
            Html_Length_To_Px
              (Style.Font_Size,
               Self.Content_Scale,
               Container_Size => Default_Font_Px (Self.Content_Scale),
               Font_Size      => Default_Font_Px (Self.Content_Scale),
               Root_Font_Size => Root_Font_Px,
               Viewport_Width => Content.Width,
               Viewport_Height => Content.Height));
      end Local_Font_Size_Px;

      --  Fold the child's font-size against the parent's already-resolved
      --  size and store the result in place, so em/rem/% resolve against
      --  the actual parent chain instead of the default 16px. Storing as
      --  Pix marks the value as final: Local_Font_Size_Px reads it back
      --  as a literal (Pix is excluded from content_scale re-application)
      --  and passes it as the em basis when this node's own children go
      --  through the same fold.
      procedure Cascade_Font_Size
        (Result       : in out Resolved_Style;
         Parent_Style : Resolved_Style)
      is
         Parent_Px : constant Pixel_Type := Local_Font_Size_Px (Parent_Style);
         Raw       : constant Pixel_Type :=
           Length_To_Px
             (Result.Font_Size,
              Container_Size  => Parent_Px,
              Font_Size       => Parent_Px,
              Root_Font_Size  => Root_Font_Px,
              Viewport_Width  => Content.Width,
              Viewport_Height => Content.Height);
         --  Px and dip take the content scale; em and rem have it
         --  through Parent_Px and Root_Font_Px, an inherited Pix is
         --  already final, and vw/vh resolve against a viewport that is
         --  not scaled here.
         --  An expression scales each of its lengths so.
         Own_Px : constant Pixel_Type :=
           Pixel_Type'Max
             (1.0,
              (if Result.Font_Size.Unit = Calc then
                  Html_Length_To_Px
                    (Result.Font_Size, Self.Content_Scale,
                     Container_Size  => Parent_Px,
                     Font_Size       => Parent_Px,
                     Root_Font_Size  => Root_Font_Px,
                     Viewport_Width  => Content.Width,
                     Viewport_Height => Content.Height)
               elsif Result.Font_Size.Unit in Px | Dip then
                  Raw * Pixel_Type'Max (0.01, Self.Content_Scale)
               else
                  Raw));
      begin
         Result.Font_Size := Pix (Float (Own_Px));

         --  A line height in em or % is computed here, against the size
         --  just settled, so descendants inherit the length rather than
         --  apply the factor to their own fonts.
         if Result.Line_Height.Kind = LH_Length
           and then Result.Line_Height.Height.Unit in Em | Pct
         then
            Result.Line_Height :=
              (Kind   => LH_Length,
               Height =>
                 Pix (Result.Line_Height.Height.Amount
                      / (if Result.Line_Height.Height.Unit = Pct then 100.0 else 1.0)
                      * Float (Own_Px * Get_Active_Text_Scale)));

         --  So is an expression: its em and % as above, its other lengths
         --  as a line height in them is measured.
         elsif Result.Line_Height.Kind = LH_Length
           and then Result.Line_Height.Height.Unit = Calc
         then
            declare
               function Part (P : Length_Value) return Float is
                 (case P.Unit is
                     when Em  => P.Amount * Float (Own_Px * Get_Active_Text_Scale),
                     when Pct => P.Amount / 100.0 * Float (Own_Px * Get_Active_Text_Scale),
                     when others =>
                       Float (Html_Length_To_Px
                                (P, Self.Content_Scale,
                                 Container_Size  => Own_Px,
                                 Font_Size       => Own_Px,
                                 Root_Font_Size  => Root_Font_Px,
                                 Viewport_Width  => Content.Width,
                                 Viewport_Height => Content.Height)));
            begin
               Result.Line_Height :=
                 (Kind   => LH_Length,
                  Height => Pix (Adi.CSS_Calc.Evaluate (Result.Line_Height.Height, Part'Access)));
            end;
         end if;
      end Cascade_Font_Size;

      function Local_Length_To_Px
        (L              : Length_Value;
         Container_Size : Pixel_Type := 0.0;
         Font_Size      : Pixel_Type := Default_Font_Px (Self.Content_Scale))
         return Pixel_Type
      is
      begin
         return Html_Length_To_Px
           (L,
            Scale           => Self.Content_Scale,
            Container_Size  => Container_Size,
            Font_Size       => Font_Size,
            Root_Font_Size  => Root_Font_Px,
            Viewport_Width  => Content.Width,
            Viewport_Height => Content.Height);
      end Local_Length_To_Px;

      --  A declared size in pixels, or Pixel_Type'Last when there is none
      --  or it is a percentage of nothing.
      function Declared_Px
        (S : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style)
         return Pixel_Type is
        (if S.Kind = Fixed and then (not Adi.CSS_Calc.Has_Percent (S.Size) or else Of_Size > 0.0)
         then Local_Length_To_Px (S.Size, Of_Size, Local_Font_Size_Px (Style))
         else Pixel_Type'Last);

      --  A block's border-box width in normal flow, from width, min-width
      --  and max-width, with leftover space given to auto margins. Set is
      --  False when none of them applies and the block fills Avail less
      --  its margins. Percentages and auto margins drop out of intrinsic
      --  measuring.
      --  Fit_Min and Fit_Max, when not negative, are the content's widths
      --  an auto-width box shrinks to, as a table's does.
      procedure Size_Block_Width
        (Style    : Resolved_Style;
         Avail    : Pixel_Type;
         Of_W     : Pixel_Type;
         Insets_W : Pixel_Type;
         Margins  : in out Edge_Pixels;
         Set      : out Boolean;
         W        : out Pixel_Type;
         Fit_Min  : Pixel_Type := -1.0;
         Fit_Max  : Pixel_Type := -1.0;
         Aligned  : Descendant_Align := Align_None)
      is
         Normal : constant Boolean := Flow.Sizing = Normal_Sizing;
         Pct_Of : constant Pixel_Type := (if Normal then Of_W else 0.0);
         Auto_W : constant Pixel_Type :=
           Pixel_Type'Max (0.0, Avail - Margins.Left - Margins.Right);
         Min_W  : constant Pixel_Type := Declared_Px (Style.Min_Width, Pct_Of, Style);
      begin
         W := Declared_Px (Style.Width, Pct_Of, Style);
         if W = Pixel_Type'Last then
            W := (if Fit_Max < 0.0 then Auto_W
                  else Pixel_Type'Max (Fit_Min, Pixel_Type'Min (Fit_Max, Auto_W)));
         end if;
         W := Pixel_Type'Min (W, Declared_Px (Style.Max_Width, Pct_Of, Style));
         if Min_W /= Pixel_Type'Last then
            W := Pixel_Type'Max (W, Min_W);
         end if;
         W := Pixel_Type'Max (W, Insets_W);
         Set := W /= Auto_W;

         if Set and then Normal and then Style.Margin (Left).Kind = Auto then
            declare
               Free : constant Pixel_Type := Avail - W - Margins.Left - Margins.Right;
            begin
               if Free > 0.0 then
                  Margins.Left := Margins.Left
                    + (if Style.Margin (Right).Kind = Auto then Free / 2.0 else Free);
               end if;
            end;

         --  A box narrower than its room, without auto margins, sits
         --  where an ancestor's align attribute or center puts it.
         elsif Set and then Normal and then Aligned in Align_Center | Align_Right
           and then Style.Margin (Right).Kind /= Auto
         then
            declare
               Free : constant Pixel_Type := Avail - W - Margins.Left - Margins.Right;
            begin
               if Free > 0.0 then
                  Margins.Left := Margins.Left
                    + (if Aligned = Align_Center then Free / 2.0 else Free);
               end if;
            end;

         --  Over-constrained in an rtl containing block, a width, min- or
         --  max-width deciding it, the left margin gives way: the box
         --  sits at the right, and one too wide reaches out at the left.
         elsif Set and then Normal and then Current_Line_RTL
           and then Aligned = Align_None
           and then Style.Margin (Right).Kind /= Auto
         then
            Margins.Left := Avail - W - Margins.Right;
         end if;
      end Size_Block_Width;

      --  The containing block's content edges, and its width: what
      --  percentages, nested blocks and containers are measured against.
      function Block_Width return Pixel_Type is
        (Pixel_Type'Max (0.0, Block_Right - Block_Left));

      --  Where the line being filled goes down from: below any margin
      --  still pending above it.
      function Line_Top return Pixel_Type is (Y + Pending_Margin);

      --  Where the line being filled may start and must end: the block's
      --  edges, less the floats beside the line.
      procedure Line_Range (Start, Stop : out Pixel_Type) is
      begin
         if Adi.HTML_Floats.Is_Empty (Flow.Floats) then
            Start := Block_Left;
            Stop := Block_Right;
         else
            Adi.HTML_Floats.Free_Range
              (Flow.Floats, Line_Top, Current_Line_H, Block_Left, Block_Right, Start, Stop);
         end if;
      end Line_Range;

      function Line_Start return Pixel_Type is
         Start, Stop : Pixel_Type;
      begin
         Line_Range (Start, Stop);
         return Start;
      end Line_Start;

      function Line_End return Pixel_Type is
         Start, Stop : Pixel_Type;
      begin
         Line_Range (Start, Stop);
         return Stop;
      end Line_End;

      function Current_Line_Width return Pixel_Type is
      begin
         return Pixel_Type'Max (0.0, Line_End - Line_Start);
      end Current_Line_Width;

      function Has_Line_Content return Boolean is
      begin
         return X > Line_Start or else Natural (Line_Runs.Length) > 0;
      end Has_Line_Content;

      --  A line nothing is on yet, beside floats leaving it too little
      --  room for its first content Need wide and Height high, goes down
      --  to where that fits, or below the floats; what is before the
      --  content on it, an indent or a box's start, goes along.
      --  Whether Make_Room could move the line: nothing on it, and floats
      --  narrowing it. Cheap, so a caller measures only when it is True.
      function Room_Wanted return Boolean is
        (Natural (Line_Runs.Length) = 0
         and then not Adi.HTML_Floats.Is_Empty (Flow.Floats)
         and then Current_Line_Width < Block_Width);

      procedure Make_Room (Need, Height : Pixel_Type) is
         Old_Start : constant Pixel_Type := Line_Start;
         New_Y, Start, Stop : Pixel_Type;
      begin
         if not Room_Wanted or else X + Need <= Line_End then
            return;
         end if;
         Adi.HTML_Floats.Fit
           (Flow.Floats, Need + (X - Old_Start), Pixel_Type'Max (Height, Current_Line_H), Line_Top,
            Block_Left, Block_Right, New_Y, Start, Stop);
         if New_Y > Line_Top then
            Y := New_Y - Pending_Margin;
            declare
               Shift : constant Pixel_Type := Line_Start - Old_Start;
            begin
               X := X + Shift;
               --  A box already open on the line starts where it now is.
               for B of Flow.Open_Boxes loop
                  if B.Frag_X >= 0.0 then
                     B.Frag_X := B.Frag_X + Shift;
                  end if;
               end loop;
            end;
         end if;
      end Make_Room;

      --  An HTML integer: leading whitespace, an optional sign, then
      --  digits; anything after them is ignored.
      function Parse_Integer
        (Text  : String;
         Value : out Integer) return Boolean
      is
         I        : Natural := Text'First;
         Negative : Boolean := False;
         Mag      : Long_Long_Integer := 0;
      begin
         Value := 0;
         while I <= Text'Last and then Is_Whitespace (Text (I)) loop
            I := I + 1;
         end loop;
         if I <= Text'Last and then Text (I) in '+' | '-' then
            Negative := Text (I) = '-';
            I := I + 1;
         end if;
         if I > Text'Last or else Text (I) not in '0' .. '9' then
            return False;
         end if;
         while I <= Text'Last and then Text (I) in '0' .. '9' loop
            Mag := Long_Long_Integer'Min
              (Long_Long_Integer (Integer'Last),
               Mag * 10 + Long_Long_Integer (Character'Pos (Text (I)) - Character'Pos ('0')));
            I := I + 1;
         end loop;
         Value := Integer (if Negative then -Mag else Mag);
         return True;
      end Parse_Integer;

      function Find_List_Context (Node_Index : Natural) return Natural is
      begin
         if Node_Index = 0 then
            return 0;
         end if;

         for I in reverse 1 .. Natural (List_Stack.Length) loop
            if List_Stack.Element (Positive (I)).Node_Index = Positive (Node_Index) then
               return I;
            end if;
         end loop;

         return 0;
      end Find_List_Context;

      function Marker_Image_For
        (Kind : List_Style_Type_Kind) return Image_Handle
      is
      begin
         Ensure_Marker_Images;
         case Kind is
            when List_Style_Disc   =>
               return Adi.Image.To_Handle (Disc_Marker);
            when List_Style_Circle =>
               return Adi.Image.To_Handle (Circle_Marker);
            when List_Style_Square =>
               return Adi.Image.To_Handle (Square_Marker);
            when others            => return Adi.Image.Null_Image_Handle;
         end case;
      end Marker_Image_For;

      function Marker_Text_For
        (Style          : Resolved_Style;
         Ordered_Number : Integer) return String
      is
      begin
         case Style.List_Style_Type.Kind is
            --  In rtl the full stop goes left of the number, where the
            --  bidi algorithm puts it.
            when List_Style_Decimal =>
               return (if Style.Direction = Dir_RTL
                       then "." & Trimmed (Integer'Image (Ordered_Number))
                       else Trimmed (Integer'Image (Ordered_Number)) & ".");
            when List_Style_Custom_String =>
               return Text_Of (Style.List_Style_Type.Marker);
            when others =>
               return "";
         end case;
      end Marker_Text_For;

      procedure Resolve_List_Marker
        (Style          : Resolved_Style;
         Ordered_Number : Integer;
         Marker         : out List_Marker_Run;
         Marker_Width   : out Pixel_Type;
         Marker_Height  : out Pixel_Type)
      is
      begin
         Marker := (Kind => No_Marker);
         Marker_Width := 0.0;
         Marker_Height := 0.0;

         --  list-style-image takes precedence
         if Style.List_Style_Image.Kind = List_Image_URL then
            declare
               URI : constant String := Text_Of (Style.List_Style_Image.URI);
               Img : constant Adi.Image.Image_Handle := Resolve_Image (Self, URI);
               W   : Pixel_Type := 0.0;
               H   : Pixel_Type := 0.0;
               Target_H : constant Pixel_Type := Pixel_Type'Max
                 (4.0,
                 Measure_Line_Height
                    (Style,
                     Self.Content_Scale,
                     Root_Font_Px,
                     Content.Width,
                     Content.Height) * 0.72);
            begin
               if Adi.Image.Is_Valid (Img) then
                  Adi.Image.Get_Size (Img, W, H);
                  if H > 0.0 then
                     Marker_Height := Target_H;
                     Marker_Width := Pixel_Type'Max (1.0, Target_H * (W / H));
                     Marker := (Kind => Image_Marker,
                                Img  => Img);
                     return;
                  end if;
               end if;
            end;
         end if;

         --  SVG image markers for disc/circle/square
         case Style.List_Style_Type.Kind is
            when List_Style_Disc | List_Style_Circle | List_Style_Square =>
               declare
                  Img : constant Image_Handle :=
                    Marker_Image_For (Style.List_Style_Type.Kind);
                  Target_H : constant Pixel_Type := Pixel_Type'Max
                    (4.0,
                     Measure_Line_Height
                       (Style,
                        Self.Content_Scale,
                        Root_Font_Px,
                        Content.Width,
                        Content.Height) * 0.55);
               begin
                  if Img /= Adi.Image.Null_Image_Handle then
                     Marker_Height := Target_H;
                     Marker_Width := Target_H;
                     Marker := (Kind => Image_Marker,
                                Img  => Img);
                     return;
                  end if;
               end;
            when others =>
               null;
         end case;

         --  Text markers (decimal, custom)
         declare
            Marker_Text : constant String :=
              Marker_Text_For (Style, Ordered_Number);
            Marker_Size : Size_2D;
         begin
            if Marker_Text'Length = 0 then
               return;
            end if;

            Marker_Size :=
              Measure_Text
                (Style,
                 Marker_Text,
                 Self.Content_Scale,
                 Root_Font_Px,
                 Content.Width,
                 Content.Height);
            Marker_Width := Pixel_Type'Max (1.0, Marker_Size.Width);
            Marker_Height := Pixel_Type'Max
              (1.0,
               Measure_Line_Height
                 (Style,
                  Self.Content_Scale,
                  Root_Font_Px,
                  Content.Width,
                  Content.Height));
            Marker := (Kind => Text_Marker,
                       Text => To_Unbounded_String (Marker_Text));
         end;
      end Resolve_List_Marker;

      --  A shown summary's marker: a disclosure triangle, pointing down
      --  while Details is open, unless the summary's own rules name a
      --  list-style-type or list-style-image; inside unless they name a
      --  list-style-position.
      procedure Resolve_Summary_Marker
        (Summary, Details : Positive;
         Style            : Resolved_Style;
         Marker           : out List_Marker_Run;
         Marker_Width     : out Pixel_Type;
         Marker_Height    : out Pixel_Type;
         Outside          : out Boolean)
      is
         Own_Type, Own_Position : Boolean;
      begin
         Ensure_Cascade (Self, Summary);
         declare
            Rules : Style_Rules renames Self.Cascades (Summary).Rules;
         begin
            Own_Type := Opt_List_Style_Type.Is_Specified (Rules.List_Style_Type)
              or else Opt_List_Style_Image.Is_Specified (Rules.List_Style_Image);
            Own_Position := Opt_List_Style_Position.Is_Specified (Rules.List_Style_Position);
         end;
         Outside := Own_Position and then Style.List_Style_Position = List_Outside;
         if Own_Type then
            Resolve_List_Marker (Style, 0, Marker, Marker_Width, Marker_Height);
            return;
         end if;
         Ensure_Marker_Images;
         Marker_Height := Pixel_Type'Max
           (4.0,
            Measure_Line_Height
              (Style, Self.Content_Scale, Root_Font_Px, Content.Width, Content.Height)
            * 0.55);
         Marker_Width := Marker_Height;
         Marker := (Kind => Image_Marker,
                    Img  => Adi.Image.To_Handle
                              (if Self.Details.Element (Details).Open then Open_Marker
                               else Closed_Marker));
      end Resolve_Summary_Marker;

      --  An outside marker is being placed: beside the line, never
      --  wrapping it.
      Placing_Marker : Boolean := False;

      procedure Add_Outside_Marker_Run
        (Marker       : List_Marker_Run;
         Marker_Width : Pixel_Type;
         Marker_Height : Pixel_Type;
         Marker_Gap   : Pixel_Type;
         Style        : Resolved_Style)
      is
         Saved_X  : constant Pixel_Type := X;
         --  Before the content edge Saved_X: at its right in rtl.
         Marker_X : constant Pixel_Type :=
           (if Style.Direction = Dir_RTL then Saved_X + Marker_Gap
            else Saved_X - Marker_Gap - Marker_Width);
         Runs     : constant Natural := Natural (Line_Runs.Length);
      begin
         Placing_Marker := True;
         case Marker.Kind is
            when No_Marker =>
               null;
            when Text_Marker =>
               X := Marker_X;
               Add_Text_Run (To_String (Marker.Text), "", Style);
               X := Saved_X;
            when Image_Marker =>
               X := Marker_X;
               Add_Image_Run (Marker.Img, Marker_Width, Marker_Height, "",
                              Style);
               X := Saved_X;
         end case;
         Placing_Marker := False;
         for R in Runs + 1 .. Natural (Line_Runs.Length) loop
            Line_Runs.Reference (R).Marker := True;
         end loop;
      end Add_Outside_Marker_Run;

      --  Places the outside markers still waiting for a line on the
      --  current one, each at its own item's content edge. CSS puts an
      --  outside marker on its item's first line box, which may be inside
      --  a block that opens the item.
      procedure Place_Pending_Markers is
         Waiting : constant Pending_Marker_Vectors.Vector := Flow.Pending_Markers;
         Saved_X : constant Pixel_Type := X;
      begin
         Flow.Pending_Markers.Clear;
         for M of Waiting loop
            X := M.Left;
            Add_Outside_Marker_Run (M.Marker, M.Width, M.Height, M.Gap, M.Style);
         end loop;
         X := Saved_X;
      end Place_Pending_Markers;

      procedure Add_Inside_Marker_Run
        (Marker       : List_Marker_Run;
         Marker_Width : Pixel_Type;
         Marker_Height : Pixel_Type;
         Marker_Gap   : Pixel_Type;
         Style        : Resolved_Style)
      is
         Runs : constant Natural := Natural (Line_Runs.Length);
      begin
         case Marker.Kind is
            when No_Marker =>
               null;
            when Text_Marker =>
               Placing_Inside_Marker := True;
               Add_Text_Run (To_String (Marker.Text), "", Style);
               Placing_Inside_Marker := False;
               X := X + Marker_Gap;
            when Image_Marker =>
               Placing_Inside_Marker := True;
               Add_Image_Run (Marker.Img, Marker_Width, Marker_Height, "",
                              Style);
               Placing_Inside_Marker := False;
               X := X + Marker_Gap;
         end case;
         --  A reordered line places the marker with its gap.
         if Marker.Kind /= No_Marker and then Natural (Line_Runs.Length) > Runs then
            Line_Runs.Reference (Line_Runs.Last_Index).Gap := Marker_Gap;
         end if;
      end Add_Inside_Marker_Run;

      procedure Sync_Line_Heights is
      begin
         for Run of Line_Runs loop
            declare
               Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
            begin
               --  Images are replaced content: they render at their used
               --  size (explicit CSS box or intrinsic dimensions) and are
               --  never stretched to the line box — standard CSS
               --  behavior. Only text runs take the line-box height;
               --  their geometry is the line box (selection/backgrounds)
               --  and the glyphs are unaffected by it.
               if Item_Ref.Kind /= Image_Item then
                  Item_Ref.Geometry.Height := Pixel_Type'Max (Item_Ref.Geometry.Height, Current_Line_H);
               end if;
            end;
         end loop;
      end Sync_Line_Heights;

      procedure Shift_Line (Delta_Y : Pixel_Type) is
      begin
         if Delta_Y <= 0.0 then
            return;
         end if;

         for Run of Line_Runs loop
            declare
               Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
            begin
               if Item_Ref.Kind = Text_Item then
                  Item_Ref.Text_Offset_Y := Item_Ref.Text_Offset_Y + Delta_Y;
               else
                  Item_Ref.Geometry.Y := Item_Ref.Geometry.Y + Delta_Y;
               end if;
            end;

            if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
               declare
                  Link_Ref : Link_Fragment renames
                    Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
               begin
                  Link_Ref.Geometry.Y := Link_Ref.Geometry.Y + Delta_Y;
               end;
            end if;
         end loop;
      end Shift_Line;

      procedure Emit_Box_Fragments (Shift_X : Pixel_Type);
      procedure Join_Line (Upto : Natural);

      --  The line's boxes forgotten, once it is laid out.
      procedure Clear_Line_Boxes is
      begin
         for B of Flow.Open_Boxes loop
            B.Line_Box := 0;
            B.Slot_Level := -1;
         end loop;
         Flow.Line_Boxes.Clear;
         Flow.Line_Slots.Clear;
         Flow.Line_Marks.Clear;
         Flow.Line_Seq := 0;
      end Clear_Line_Boxes;

      procedure Finalize_Line is
         Used_Width : Pixel_Type := Pixel_Type'Max (0.0, X - Line_Start);
         Available_Width : constant Pixel_Type := Current_Line_Width;
         Shift_X : Pixel_Type := 0.0;
         --  How far an outside marker moves: with the line's start edge.
         Marker_Shift : Pixel_Type := 0.0;

         --  An rtl line is laid out from the left and mirrored within the
         --  width it takes, its markers aside: its first run ends up
         --  rightmost, and an inline box's first fragment holds its
         --  right edge.
         procedure Mirror_Line is
            Sum : constant Pixel_Type := 2.0 * Line_Start + Used_Width;
         begin
            for Run of Line_Runs loop
               if not Run.Marker then
                  declare
                     It : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
                  begin
                     It.Geometry.X := Sum - It.Geometry.X - It.Geometry.Width;
                  end;
                  if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
                     declare
                        Link_Ref : Link_Fragment renames
                          Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
                     begin
                        Link_Ref.Geometry.X :=
                          Sum - Link_Ref.Geometry.X - Link_Ref.Geometry.Width;
                     end;
                  end if;
               end if;
            end loop;
            for F of Flow.Line_Fragments loop
               declare
                  X1   : constant Pixel_Type := F.X1;
                  Left : constant Boolean := F.Has_Left;
               begin
                  F.X1 := Sum - F.X2;
                  F.X2 := Sum - X1;
                  F.Has_Left := F.Has_Right;
                  F.Has_Right := Left;
               end;
            end loop;
         end Mirror_Line;

         --  The line in visual order (UAX #9 L1, L2) from Line_Start: its
         --  runs by their levels, white space at its end at the
         --  paragraph's; each box broken into the fragments its content
         --  makes there, its edges assigned in visual order (CSS Writing
         --  Modes 3, 2.4.5 Reordering-induced Box Fragmentation): by its
         --  parent's direction, its start edges on the outermost fragment
         --  of its first line, its end edges on that of its last.
         procedure Reorder_Line is
            Boxes  : Line_Box_Vectors.Vector renames Flow.Line_Boxes;
            NB     : constant Natural := Natural (Boxes.Length);
            Atoms  : Line_Atom_Vectors.Vector;
            Walk   : Box_Walk_Vectors.Vector;
            Extras : Node_Index_Vectors.Vector;
            Stack  : Node_Index_Vectors.Vector;
            Path   : Node_Index_Vectors.Vector;
            Cursor : Pixel_Type := Line_Start;

            function All_Spaces (It : Item) return Boolean is
               T : constant String := To_String (It.Text_Content);
            begin
               return It.Kind = Text_Item
                 and then (for all C of T => C = ' ' or else C = ASCII.HT);
            end All_Spaces;

            function Left_Edge (E : Positive) return Boolean is
              (if Boxes (E).Box.Parent_RTL then Boxes (E).Has_End else Boxes (E).Has_Start);
            function Right_Edge (E : Positive) return Boolean is
              (if Boxes (E).Box.Parent_RTL then Boxes (E).Has_Start else Boxes (E).Has_End);

            procedure Open_Fragment (E : Positive; P : Positive) is
               B : Inline_Box renames Boxes (E).Box;
               W : Box_Walk renames Walk.Reference (E).Element.all;
            begin
               W.Has_Left := P = W.Min_P and then Left_Edge (E);
               if W.Has_Left then
                  Cursor := Cursor + B.Margin.Left;
                  W.X1 := Cursor;
                  Cursor := Cursor + B.Border.Left + B.Padding.Left;
               else
                  W.X1 := Cursor;
               end if;
               W.Open := True;
            end Open_Fragment;

            --  The next item E kept, 0 when none is left.
            function Next_Slot (E : Positive) return Natural is
               W : Box_Walk renames Walk.Reference (E).Element.all;
            begin
               if not W.Primary_Used and then Boxes (E).Primary /= 0 then
                  W.Primary_Used := True;
                  return Boxes (E).Primary;
               elsif W.Extra_Used < W.Extra_Count then
                  W.Extra_Used := W.Extra_Used + 1;
                  return Flow.Line_Slots (Extras (W.Extra_First + W.Extra_Used)).Slot;
               end if;
               return 0;
            end Next_Slot;

            procedure Close_Fragment (E : Positive; P : Natural) with No_Inline is
               B         : Inline_Box := Boxes (E).Box;
               Has_Right : constant Boolean := P = Walk (E).Max_P and then Right_Edge (E);
               X2        : Pixel_Type;
               Slot      : Natural := 0;
            begin
               if Has_Right then
                  Cursor := Cursor + B.Padding.Right + B.Border.Right;
               end if;
               X2 := Cursor;
               if Has_Right then
                  Cursor := Cursor + B.Margin.Right;
               end if;
               Walk.Reference (E).Open := False;
               if B.Drawn then
                  Slot := Next_Slot (E);
                  if Slot = 0 then
                     B.Drawn := False;
                     Self.Stats.Bidi_Undrawn := Self.Stats.Bidi_Undrawn + 1;
                  end if;
               end if;
               if B.Drawn or else Length (B.Href) > 0 or else B.Toggles then
                  Flow.Line_Fragments.Append
                    (Box_Fragment'(Box => B, Slot => Slot, X1 => Walk (E).X1, X2 => X2,
                                   Has_Left => Walk (E).Has_Left, Has_Right => Has_Right));
               end if;
            end Close_Fragment;
            --  Kept items no fragment took draw nothing.
            procedure Blank_Spares with No_Inline is
               Blank : Resolved_Handle := Default_Handle;
               Have_Blank : Boolean := False;
            begin
               for E in 1 .. NB loop
                  declare
                     Spare : Natural := Next_Slot (E);
                  begin
                     while Spare /= 0 loop
                        if not Have_Blank then
                           Blank := Intern (Resolved_Style'(others => <>));
                           Have_Blank := True;
                        end if;
                        declare
                           It : Item := Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0);
                        begin
                           It.Has_Style_Override := True;
                           It.Style_Override := Blank;
                           Result.Items.Replace_Element (Spare, It);
                        end;
                        Spare := Next_Slot (E);
                     end loop;
                  end;
               end loop;
            end Blank_Spares;
            --  An empty box takes the level of the nearest atom inside the
            --  box around it, so that it does not split that box; with
            --  none, the level before it stands.
            procedure Level_Empty_Boxes with No_Inline is
            begin
               for K in 1 .. Natural (Atoms.Length) loop
                  if Atoms (K).Run = 0 and then Atoms (K).Box /= 0
                    and then Boxes (Atoms (K).Box).Parent /= 0
                  then
                     declare
                        Around : constant Positive := Boxes (Atoms (K).Box).Parent;

                        --  The nearest atom from K by Step that is not a mark,
                        --  0 for none.
                        function Neighbour (Step : Integer) return Natural is
                           J : Integer := K + Step;
                        begin
                           while J in 1 .. Natural (Atoms.Length) loop
                              if Atoms (J).Run /= 0 or else Atoms (J).Box /= 0 then
                                 return J;
                              end if;
                              J := J + Step;
                           end loop;
                           return 0;
                        end Neighbour;

                        function Inside (J : Natural) return Boolean is
                           E : Natural := (if J = 0 then 0 else Atoms (J).Box);
                        begin
                           while E /= 0 loop
                              if E = Around then
                                 return True;
                              end if;
                              E := Boxes (E).Parent;
                           end loop;
                           return False;
                        end Inside;

                        Before : constant Natural := Neighbour (-1);
                        After  : constant Natural := Neighbour (1);
                     begin
                        if Inside (Before) then
                           Atoms.Reference (K).Level := Atoms (Before).Level;
                        elsif Inside (After) then
                           Atoms.Reference (K).Level := Atoms (After).Level;
                        end if;
                     end;
                  end if;
               end loop;
            end Level_Empty_Boxes;

            --  The atoms placed in visual order, and the fragments of the
            --  boxes around them.
            procedure Place_Atoms with No_Inline is
            begin
               declare
                  N_Atoms : constant Positive := Natural (Atoms.Length);
                  Levels_H : Adi.Bidi.Algorithm.Level_Arrays.Holder (1, N_Atoms);
                  Levels   : Adi.Bidi.Algorithm.Level_Array renames Levels_H.Data.all;
                  Order_H  : Adi.Bidi.Algorithm.Index_Arrays.Holder (1, N_Atoms);
                  Order    : Adi.Bidi.Algorithm.Index_Array renames Order_H.Data.all;
                  --  The last run placed, and the last empty box.
                  Last_Placed : Natural := 0;
                  Last_Empty  : Natural := 0;
                  --  The fragments of boxes holding no runs open, innermost
                  --  last.
                  Empty_Stack : Node_Index_Vectors.Vector;

                  procedure Close_Empty (At_P : Natural) is
                  begin
                     while not Empty_Stack.Is_Empty loop
                        Close_Fragment (Empty_Stack.Last_Element, At_P);
                        Empty_Stack.Delete_Last;
                     end loop;
                  end Close_Empty;
               begin
                  for K in 1 .. N_Atoms loop
                     Levels (K) := Atoms (K).Level;
                  end loop;
                  Adi.Bidi.Algorithm.Visual_Order (Levels, Order);

                  --  Each box's first and last visual place, its inner boxes'
                  --  counted in (they come after it): of its runs when it has
                  --  any, else of its empty boxes. An empty box takes no part
                  --  in the fragments of a box around it that holds runs.
                  for P in 1 .. N_Atoms loop
                     declare
                        A : constant Line_Atom := Atoms (Order (P));
                     begin
                        if A.Box /= 0 then
                           declare
                              W : Box_Walk renames Walk.Reference (A.Box).Element.all;
                           begin
                              if A.Run /= 0 then
                                 W.Run_Min := Natural'Min (W.Run_Min, P);
                                 W.Run_Max := Natural'Max (W.Run_Max, P);
                              end if;
                              W.Min_P := Natural'Min (W.Min_P, P);
                              W.Max_P := Natural'Max (W.Max_P, P);
                           end;
                        end if;
                     end;
                  end loop;
                  for E in reverse 1 .. NB loop
                     if Boxes (E).Parent /= 0 then
                        declare
                           W : Box_Walk renames Walk.Reference (Boxes (E).Parent).Element.all;
                        begin
                           W.Run_Min := Natural'Min (W.Run_Min, Walk (E).Run_Min);
                           W.Run_Max := Natural'Max (W.Run_Max, Walk (E).Run_Max);
                           W.Min_P := Natural'Min (W.Min_P, Walk (E).Min_P);
                           W.Max_P := Natural'Max (W.Max_P, Walk (E).Max_P);
                        end;
                     end if;
                  end loop;
                  for E in 1 .. NB loop
                     if Walk (E).Run_Max > 0 then
                        Walk.Reference (E).Min_P := Walk (E).Run_Min;
                        Walk.Reference (E).Max_P := Walk (E).Run_Max;
                     end if;
                  end loop;

                  for P in 1 .. N_Atoms loop
                     declare
                        A : constant Line_Atom := Atoms (Order (P));
                        E : Natural := A.Box;
                     begin
                        --  A mark has no width and no box: fragments go on
                        --  over it.
                        if A.Run /= 0 then
                           Close_Empty (Last_Empty);
                           Path.Clear;
                           while E /= 0 and then not Walk (E).Open loop
                              Path.Append (E);
                              E := Boxes (E).Parent;
                           end loop;
                           while not Stack.Is_Empty and then Stack.Last_Element /= E loop
                              Close_Fragment (Stack.Last_Element, Last_Placed);
                              Stack.Delete_Last;
                           end loop;
                           for K in reverse 1 .. Natural (Path.Length) loop
                              Open_Fragment (Path (K), P);
                              Stack.Append (Path (K));
                           end loop;
                           declare
                              Run : constant Line_Run_Record := Line_Runs (A.Run);
                              --  A gap is on the run's end side.
                              Item_X : constant Pixel_Type :=
                                (if A.Level mod 2 = 1 then Cursor + A.Gap else Cursor);
                           begin
                              Result.Items.Reference (Run.Item_Index).Geometry.X := Item_X;
                              if Run.Link_Index > 0
                                and then Run.Link_Index <= Natural (Result.Links.Length)
                              then
                                 Result.Links.Reference (Run.Link_Index).Geometry.X := Item_X;
                              end if;
                           end;
                           Cursor := Cursor + A.Width;
                           Last_Placed := P;
                        elsif A.Box /= 0 then
                           --  An empty box opens its own fragment and those
                           --  of the boxes around it that hold no runs, beside
                           --  the fragments open around it.
                           Path.Clear;
                           while E /= 0 and then Walk (E).Run_Max = 0 loop
                              Path.Append (E);
                              E := Boxes (E).Parent;
                           end loop;
                           while not Empty_Stack.Is_Empty
                             and then not Path.Contains (Empty_Stack.Last_Element)
                           loop
                              Close_Fragment (Empty_Stack.Last_Element, Last_Empty);
                              Empty_Stack.Delete_Last;
                           end loop;
                           for K in reverse 1 .. Natural (Path.Length) loop
                              if not Walk (Path (K)).Open then
                                 Open_Fragment (Path (K), P);
                                 Empty_Stack.Append (Path (K));
                              end if;
                           end loop;
                           Last_Empty := P;
                        end if;
                     end;
                  end loop;
                  Close_Empty (Last_Empty);
                  while not Stack.Is_Empty loop
                     Close_Fragment (Stack.Last_Element, Last_Placed);
                     Stack.Delete_Last;
                  end loop;
               end;
            end Place_Atoms;

         begin
            Flow.Line_Fragments.Clear;
            Walk.Set_Length (Ada.Containers.Count_Type (NB));
            for E in 1 .. NB loop
               Walk.Replace_Element (E, (others => <>));
            end loop;
            for R of Line_Runs loop
               if not R.Marker and then R.Box /= 0 then
                  Walk.Reference (R.Box).Own := Walk (R.Box).Own + 1;
               end if;
            end loop;
            for E in 1 .. NB loop
               if Boxes (E).Parent /= 0 then
                  Walk.Reference (Boxes (E).Parent).Kids := Walk (Boxes (E).Parent).Kids + 1;
               end if;
            end loop;

            --  The atoms in logical order: a box with nothing in it on the
            --  line stands where it joined it, and the marks where they
            --  were made, in the order both came.
            declare
               Marks    : Line_Mark_Vectors.Vector renames Flow.Line_Marks;
               Next_Box : Positive := 1;
               Next_Mark : Positive := 1;

               procedure Add_Empty_Boxes (Upto : Natural) is
               begin
                  loop
                     declare
                        Box_Due  : constant Boolean :=
                          Next_Box <= NB and then Boxes (Next_Box).Run_Pos <= Upto;
                        Mark_Due : constant Boolean :=
                          Next_Mark <= Natural (Marks.Length)
                          and then Marks (Next_Mark).Run_Pos <= Upto;
                     begin
                        exit when not Box_Due and then not Mark_Due;
                        if Mark_Due
                          and then (not Box_Due or else Marks (Next_Mark).Seq < Boxes (Next_Box).Seq)
                        then
                           Atoms.Append
                             (Line_Atom'(Run => 0, Box => 0, Width => 0.0,
                                         Level => Marks (Next_Mark).Level, Gap => 0.0));
                           Next_Mark := Next_Mark + 1;
                        else
                           if Walk (Next_Box).Own = 0 and then Walk (Next_Box).Kids = 0 then
                              Atoms.Append
                                (Line_Atom'(Run   => 0,
                                            Box   => Next_Box,
                                            Width => 0.0,
                                            Level => (if Atoms.Is_Empty then Flow.Bidi_Para
                                                      else Atoms.Last_Element.Level),
                                            Gap   => 0.0));
                           end if;
                           Next_Box := Next_Box + 1;
                        end if;
                     end;
                  end loop;
               end Add_Empty_Boxes;
            begin
               for K in 1 .. Natural (Line_Runs.Length) loop
                  Add_Empty_Boxes (K - 1);
                  if not Line_Runs (K).Marker then
                     Atoms.Append
                       (Line_Atom'(Run   => K,
                                   Box   => Line_Runs (K).Box,
                                   Width => Result.Items (Line_Runs (K).Item_Index).Geometry.Width
                                            + Line_Runs (K).Gap,
                                   Level => Line_Runs (K).Level,
                                   Gap   => Line_Runs (K).Gap));
                  end if;
               end loop;
               Add_Empty_Boxes (Natural'Last);
            end;
            if Atoms.Is_Empty then
               return;
            end if;

            Level_Empty_Boxes;

            --  L1: white space at the line's end, and the isolate controls
            --  among it. An empty box is no character, and white space in
            --  a box keeps its level: drawing nothing, it would only split
            --  the box.
            for K in reverse 1 .. Natural (Atoms.Length) loop
               if Atoms (K).Box /= 0 then
                  exit when Atoms (K).Run /= 0
                    and then not All_Spaces (Result.Items (Line_Runs (Atoms (K).Run).Item_Index));
               else
                  exit when Atoms (K).Run /= 0
                    and then not All_Spaces (Result.Items (Line_Runs (Atoms (K).Run).Item_Index));
                  Atoms.Reference (K).Level := Flow.Bidi_Para;
               end if;
            end loop;

            --  The items each box kept past its first, grouped by box.
            declare
               Fill : Natural := 0;
            begin
               for S of Flow.Line_Slots loop
                  Walk.Reference (S.Owner).Extra_Count := Walk (S.Owner).Extra_Count + 1;
               end loop;
               for E in 1 .. NB loop
                  Walk.Reference (E).Extra_First := Fill;
                  Fill := Fill + Walk (E).Extra_Count;
               end loop;
               Extras.Set_Length (Ada.Containers.Count_Type (Fill));
               for E in 1 .. NB loop
                  Walk.Reference (E).Extra_Used := 0;
               end loop;
               for K in 1 .. Natural (Flow.Line_Slots.Length) loop
                  declare
                     W : Box_Walk renames Walk.Reference (Flow.Line_Slots (K).Owner).Element.all;
                  begin
                     W.Extra_Used := W.Extra_Used + 1;
                     Extras.Replace_Element (W.Extra_First + W.Extra_Used, K);
                  end;
               end loop;
               for E in 1 .. NB loop
                  Walk.Reference (E).Extra_Used := 0;
               end loop;
            end;

            Place_Atoms;

            Blank_Spares;

            Used_Width := Pixel_Type'Max (0.0, Cursor - Line_Start);
            X := Line_Start + Used_Width;
         end Reorder_Line;
      begin
         Sync_Line_Heights;

         --  Runs aligned to the line's top or bottom, now that its height
         --  is known.
         for Run of Line_Runs loop
            if Run.Align in VA_Top | VA_Bottom then
               declare
                  It  : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
                  Off : constant Pixel_Type :=
                    (if Run.Align = VA_Top then 0.0 else Current_Line_H - Run.Height);
               begin
                  if It.Kind = Text_Item then
                     It.Text_Offset_Y := Off;
                  else
                     It.Geometry.Y := Y + Off;
                     if Run.Link_Index > 0 then
                        Result.Links.Reference (Run.Link_Index).Geometry.Y := Y + Off;
                     end if;
                  end if;
               end;
            end if;
         end loop;

         --  On a reordered line, an open box with nothing in it yet but
         --  its start edges stands where it opened.
         if Flow.Bidi_Block then
            for I in 1 .. Natural (Flow.Open_Boxes.Length) loop
               if Flow.Open_Boxes (I).Frag_X >= 0.0 and then not Flow.Open_Boxes (I).Carry then
                  Join_Line (I);
               end if;
            end loop;
         end if;

         --  An open box's fragment on this line runs to its end.
         for B of Flow.Open_Boxes loop
            if B.Frag_X >= 0.0 and then not B.Carry then
               Flow.Line_Fragments.Append
                 (Box_Fragment'(Box => B, Slot => B.Slot, X1 => B.Frag_X, X2 => X,
                                Has_Left => B.First, Has_Right => False));
               B.First := False;
               B.Frag_X := -1.0;
               B.Slot := 0;
            end if;
         end loop;

         if Flow.Bidi_Block then
            Reorder_Line;
         elsif Current_Line_RTL then
            Mirror_Line;
         end if;
         Clear_Line_Boxes;

         if Natural (Line_Runs.Length) = 0 then
            Emit_Box_Fragments (0.0);
            return;
         end if;

         Flow.Extent := Pixel_Type'Max (Flow.Extent, X + Flow.Right_Inset);

         --  start and end by the line's direction; justify, not
         --  implemented, as start.
         case Adi.Bidi.Physical_Align
                (Current_Line_Align, (if Current_Line_RTL then Dir_RTL else Dir_LTR))
         is
            when Text_Center =>
               if Used_Width < Available_Width then
                  Shift_X := (Available_Width - Used_Width) / 2.0;
               end if;
            when Text_Right =>
               if Used_Width < Available_Width then
                  Shift_X := Available_Width - Used_Width;
               end if;
            when Text_Justify | Text_Start | Text_End =>
               if Current_Line_RTL and then Used_Width < Available_Width then
                  Shift_X := Available_Width - Used_Width;
               end if;
            when Text_Left =>
               null;
         end case;
         Marker_Shift :=
           (if Current_Line_RTL and then Used_Width < Available_Width
            then Shift_X - (Available_Width - Used_Width) else Shift_X);

         for Run of Line_Runs loop
            declare
               Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
               Shift : constant Pixel_Type := (if Run.Marker then Marker_Shift else Shift_X);
            begin
               Item_Ref.Geometry.X := Item_Ref.Geometry.X + Shift;
               if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
                  declare
                     Link_Ref : Link_Fragment renames
                       Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
                  begin
                     Link_Ref.Geometry.X := Link_Ref.Geometry.X + Shift;
                  end;
               end if;
            end;
         end loop;

         Emit_Box_Fragments (Shift_X);
      end Finalize_Line;

      --  Keeps an item, ahead of the content about to be appended, for
      --  every open box that has none on this line.
      --  On a reordered line, content at Level, 0 or more, keeps one more
      --  item for a box whose content on the line so far is at another:
      --  the fragments a box breaks into there are at most its runs of
      --  one level.
      procedure Reserve_Box_Slots (Level : Integer := -1) is
      begin
         for B of Flow.Open_Boxes loop
            if B.Drawn and then B.Slot = 0 then
               Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
               B.Slot := Natural (Result.Items.Last_Index);
               B.Slot_Level := Level;
            elsif B.Drawn and then Level >= 0 and then B.Line_Box /= 0
              and then B.Slot_Level /= Level
              and then Natural (Flow.Line_Slots.Length) < Max_Bidi_Line_Slots
            then
               Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
               Flow.Line_Slots.Append
                 (Line_Slot'(Owner => B.Line_Box, Slot => Natural (Result.Items.Last_Index)));
               B.Slot_Level := Level;
            end if;
         end loop;
      end Reserve_Box_Slots;

      --  The open boxes up to Upto with an entry in Flow.Line_Boxes, the
      --  outer ones first.
      procedure Join_Line (Upto : Natural) is
         Parent : Natural := 0;
      begin
         for I in 1 .. Upto loop
            declare
               B : Inline_Box renames Flow.Open_Boxes.Reference (I).Element.all;
            begin
               if B.Line_Box = 0 then
                  Flow.Line_Boxes.Append
                    (Line_Box'(Box       => B,
                               Parent    => Parent,
                               Run_Pos   => Natural (Line_Runs.Length),
                               Has_Start => B.First,
                               Has_End   => False,
                               Primary   => B.Slot,
                               Seq       => Flow.Line_Seq));
                  Flow.Line_Seq := Flow.Line_Seq + 1;
                  B.Line_Box := Natural (Flow.Line_Boxes.Last_Index);
               end if;
               Parent := B.Line_Box;
            end;
         end loop;
      end Join_Line;

      --  Content at Run_X starts the fragment of every open box that has
      --  none on this line yet; on a reordered line, at Level.
      procedure Note_Run (Run_X : Pixel_Type; Level : Integer := -1) is
      begin
         for B of Flow.Open_Boxes loop
            if B.Frag_X < 0.0 then
               B.Frag_X := Run_X;
            end if;
            B.Has_Content := True;
         end loop;
         if Flow.Bidi_Block then
            Join_Line (Natural (Flow.Open_Boxes.Length));
            for B of Flow.Open_Boxes loop
               if B.Slot_Level < 0 then
                  B.Slot_Level := Level;
               end if;
            end loop;
         end if;
      end Note_Run;

      --  The innermost open box's entry in Flow.Line_Boxes, 0 for none.
      function Innermost_Box return Natural is
        (if Flow.Open_Boxes.Is_Empty then 0 else Flow.Open_Boxes.Last_Element.Line_Box);

      procedure New_Line is
      begin
         Finalize_Line;
         Y := Y + Current_Line_H;
         Current_Line_H := Line_Base_H;
         Current_Line_Ascent := Line_Base_Ascent;
         Current_Line_Descent := Line_Base_Descent;
         X := Line_Start;
         Line_Runs.Clear;
         Pending_Space := False;
         Flow.Ends_In_Space := False;
      end New_Line;

      --  How far vertical-align moves a run's baseline down from the
      --  line's, for a run Ascent above it and Descent below. The parent's
      --  font is taken from the enclosing block's line metrics.
      function Baseline_Shift
        (Style : Resolved_Style; Ascent, Descent : Pixel_Type) return Pixel_Type
      is
         Font : constant Pixel_Type := Local_Font_Size_Px (Style);
      begin
         case Style.Vertical_Align is
            when VA_Baseline | VA_Top | VA_Bottom => return 0.0;
            when VA_Sub      => return 0.3 * Font;
            when VA_Super    => return -0.5 * Font;
            when VA_Text_Top => return Ascent - Line_Base_Ascent;
            when VA_Text_Bottom => return Line_Base_Descent - Descent;
            --  The middle of the run on the parent's baseline raised by
            --  half its x-height, taken as half its ascent.
            when VA_Middle   => return (Ascent - Descent) / 2.0 - Line_Base_Ascent / 4.0;
         end case;
      end Baseline_Shift;

      --  A run aligned to the line's top or bottom sits outside the
      --  baseline's metrics; the line is at least as tall as it.
      function Line_Edge_Aligned (Style : Resolved_Style) return Boolean is
        (Style.Vertical_Align in VA_Top | VA_Bottom);

      --  A break before content that does not fit. A box whose content
      --  has not started yet goes to the next line whole, its start edge
      --  with it, rather than leaving that edge behind.
      procedure Wrap_Line is
         Back_To : Pixel_Type := -1.0;
      begin
         for B of Flow.Open_Boxes loop
            if B.Frag_X >= 0.0 and then not B.Has_Content then
               B.Carry := True;
               if Back_To < 0.0 then
                  Back_To := B.Frag_X - B.Lead;
               end if;
            end if;
         end loop;
         if Back_To >= 0.0 then
            X := Back_To;
         end if;

         New_Line;

         for B of Flow.Open_Boxes loop
            if B.Carry then
               X := X + B.Lead;
               B.Frag_X := X;
               X := X + B.Edge;
               B.Carry := False;
            end if;
         end loop;
      end Wrap_Line;

      function Wrap_Allowed (Style : Resolved_Style) return Boolean is
      begin
         return Style.Text_Wrap_Mode = TWM_Wrap
           and then Style.White_Space /= WS_Nowrap
           and then Style.White_Space /= WS_Pre;
      end Wrap_Allowed;

      function Add_Link_Fragment
        (Geom   : Rectangle;
         Href   : String;
         Hidden : Boolean) return Natural is
      begin
         if Href'Length = 0 then
            return 0;
         end if;

         Result.Links.Append
           (New_Item => Link_Fragment'(Geometry => Geom,
                                       Href     => To_Unbounded_String (Href),
                                       Node     => Link_Node,
                                       Hidden   => Hidden));
         return Natural (Result.Links.Last_Index);
      end Add_Link_Fragment;

      --  Leading spaces a run draws on the far side of its glyphs, it
      --  being shaped against its line's direction: drawn that much
      --  over, they fall between it and the run before it.
      function Lead_Offset (Text : String; Style : Resolved_Style) return Pixel_Type is
         Last : Natural := Text'First - 1;
      begin
         while Last < Text'Last and then Text (Last + 1) = ' ' loop
            Last := Last + 1;
         end loop;
         if Last < Text'First or else Last = Text'Last
           or else Adi.Bidi.Is_Shaped_RTL (Text, Style.Direction, Style.Unicode_Bidi)
                   = Current_Line_RTL
         then
            return 0.0;
         end if;
         declare
            W : constant Pixel_Type :=
              Measure_Text
                (Style, Text (Text'First .. Last), Self.Content_Scale, Root_Font_Px,
                 Content.Width, Content.Height).Width;
         begin
            return (if Current_Line_RTL then -W else W);
         end;
      end Lead_Offset;

      procedure Add_Text_Run
        (Text        : String;
         Href        : String;
         Style       : Resolved_Style;
         Space_Break : Boolean := False;
         Source      : Natural := 0;
         Lead        : Natural := 0)
      is
         Slice_First : Integer := Text'First;
         Slice_Last  : constant Integer := Text'Last;
         Draw_Text   : Unbounded_String := Null_Unbounded_String;
         Run_W       : Pixel_Type := 0.0;
         Run_H       : Pixel_Type := 1.0;
         Run_Ascent  : Pixel_Type := 1.0;
         Run_Descent : Pixel_Type := 0.0;
      begin
         if Text'Length = 0 then
            return;
         end if;

         Flush_Pending_Margin;

         --  Before a marker goes on the line, which it would then hold;
         --  a leading space is not drawn at the start of a line.
         if Room_Wanted then
            declare
               First : Integer := Text'First;
            begin
               while First <= Text'Last and then Text (First) = ' ' loop
                  First := First + 1;
               end loop;
               if First <= Text'Last then
                  declare
                     Size : constant Size_2D :=
                       Measure_Text
                         (Style, Text (First .. Text'Last), Self.Content_Scale, Root_Font_Px,
                          Content.Width, Content.Height);
                  begin
                     Make_Room (Size.Width, Size.Height);
                  end;
               end if;
            end;
         end if;

         if not Flow.Pending_Markers.Is_Empty then
            Place_Pending_Markers;
         end if;

         if (Wrap_Allowed (Style) or else Space_Break)
           and then not Placing_Marker
           and then X > Line_Start
            and then X
              + Measure_Text
                  (Style,
                   Text,
                   Self.Content_Scale,
                   Root_Font_Px,
                   Content.Width,
                   Content.Height).Width > Line_End
         then
            Wrap_Line;
            while Slice_First <= Slice_Last and then Text (Slice_First) = ' ' loop
               Slice_First := Slice_First + 1;
            end loop;
         end if;

         if Slice_First > Slice_Last then
            return;
         end if;

         declare
            S : String renames Text (Slice_First .. Slice_Last);
         begin
            Draw_Text := To_Unbounded_String (S);
         end;

         Run_W :=
           Measure_Text
             (Style,
              To_String (Draw_Text),
              Self.Content_Scale,
              Root_Font_Px,
              Content.Width,
              Content.Height).Width;
         declare
            Line : constant Line_Metrics := Line_Of (Style);
         begin
            Run_H := Line.Height;
            Run_Ascent := Line.Ascent;
            Run_Descent := Line.Descent;
         end;

         if Line_Edge_Aligned (Style) then
            Current_Line_H :=
              Pixel_Type'Max (Current_Line_H, Run_Ascent + Run_Descent);
         else
            declare
               Shift : constant Pixel_Type := Baseline_Shift (Style, Run_Ascent, Run_Descent);
            begin
               Run_Ascent := Run_Ascent - Shift;
               Run_Descent := Run_Descent + Shift;
            end;

            if Run_Ascent > Current_Line_Ascent then
               declare
                  Shift_Amount : constant Pixel_Type := Run_Ascent - Current_Line_Ascent;
               begin
                  Current_Line_Ascent := Run_Ascent;
                  Shift_Line (Shift_Amount);
               end;
            end if;

            if Run_Descent > Current_Line_Descent then
               Current_Line_Descent := Run_Descent;
            end if;

            Current_Line_H :=
              Pixel_Type'Max
                (Current_Line_H,
                 Pixel_Type'Max (Run_H, Current_Line_Ascent + Current_Line_Descent));
         end if;

         declare
            function Piece_Shaping (Level : Natural) return Adi.Bidi.Shaping is
              (if Level mod 2 = 1 then Adi.Bidi.Shape_RTL else Adi.Bidi.Shape_LTR);

            --  One item of Piece at X0, W wide; Level, 0 or more, on a
            --  reordered line, shaped in its direction when Shape.
            procedure Emit_Piece
              (Piece : String; X0, W : Pixel_Type; Level : Integer; Shape : Boolean)
            is
               Geom : constant Rectangle :=
                 (X => X0, Y => Y, Width => W, Height => Current_Line_H);
               It : Item :=
                 Make_Text
                    ((if Href'Length > 0 then Indicator_Part else Text_Part),
                     Geom,
                     Piece,
                     1);
               Item_Index : Positive;
               Link_Index : Natural := 0;
               Render_Style : Resolved_Style := Style;
            begin
               It.Wrap_Text := False;
               It.Text_Offset_Y := Current_Line_Ascent - Run_Ascent;
               It.Text_Offset_X := (if Level >= 0 then 0.0 else Lead_Offset (Piece, Style));
               It.Has_Style_Override := True;
               Render_Style.Font_Size := Pixels_As_Length (Local_Font_Size_Px (Style));
               if Level >= 0 and then Shape then
                  It.Shaping := Piece_Shaping (Level);
               end if;
               if not Last_Run_Valid or else Render_Style /= Last_Run_Style then
                  Last_Run_Style := Render_Style;
                  Last_Run_Handle := Intern (Render_Style);
                  Last_Run_Valid := True;
               end if;
               It.Style_Override := Last_Run_Handle;
               Reserve_Box_Slots (Level);
               Result.Items.Append (It);

               Item_Index := Positive (Result.Items.Last_Index);
               Link_Index := Add_Link_Fragment (Geom, Href, Is_Unseen (Style));
               Note_Run (Geom.X, Level);
               Flow.Ends_In_Space := False;
               Line_Runs.Append
                 (New_Item =>
                    Line_Run_Record'
                      (Item_Index => Item_Index,
                       Link_Index => Link_Index,
                       Align      => Style.Vertical_Align,
                       Height     => Run_Ascent + Run_Descent,
                       Marker     => False,
                       Level      => Bidi_Level (Integer'Max (0, Level)),
                       Box        => Innermost_Box,
                       Gap        => 0.0));
            end Emit_Piece;
         begin
            if not Flow.Bidi_Block or else Placing_Marker then
               Emit_Piece (To_String (Draw_Text), X, Run_W, -1, False);
               X := X + Run_W;
               return;
            elsif Placing_Inside_Marker then
               Emit_Piece (To_String (Draw_Text), X, Run_W, Integer (Flow.Bidi_Para), False);
               X := X + Run_W;
               return;
            end if;

            --  On a reordered line: one item per run of a level.
            declare
               Body_First : constant Integer := Text'First + Lead;
               Para       : Bidi_Level;
               Sourced    : constant Boolean :=
                 Source > 0 and then Stored_Level (Bidi_Source, Source, Para) >= 0;
               Spaces     : constant Boolean :=
                 (for all I in Slice_First .. Slice_Last => Text (I) = ' ');
               --  Text's levels as a paragraph of its own, when they are
               --  not the node's.
               Own        : Level_Byte_Vectors.Vector;

               function Level_At (I : Integer) return Natural is
                  P : Bidi_Level;
               begin
                  if I < Body_First then
                     return Flow.Space_Level;
                  elsif Sourced then
                     return Natural'Max
                       (0, Stored_Level (Bidi_Source, Source + (I - Body_First), P));
                  elsif Spaces then
                     return Flow.Space_Level;
                  else
                     return Natural (Own (I - Text'First + 1) mod Bidi_RTL_Para);
                  end if;
               end Level_At;

               A      : Integer := Slice_First;
               Pieces : Natural := 0;
            begin
               if Sourced then
                  --  The paragraph of its last character, after any
                  --  separator in it.
                  if Stored_Level (Bidi_Source, Source + (Slice_Last - Body_First), Para) >= 0 then
                     Flow.Bidi_Para := Para;
                  end if;
               elsif not Spaces then
                  Resolve_Own_Levels (Text, Flow.Bidi_Para, Own);
               end if;
               while A <= Slice_Last loop
                  declare
                     Lv : constant Natural := Level_At (A);
                     B  : Integer := A;
                  begin
                     Pieces := Pieces + 1;
                     if Pieces = Max_Bidi_Run_Pieces then
                        B := Slice_Last;
                     end if;
                     while B < Slice_Last and then Level_At (B + 1) = Lv loop
                        B := B + 1;
                     end loop;
                     declare
                        Piece : String renames Text (A .. B);
                        --  Measured as it is shaped, when that is not
                        --  the shaper's guess.
                        Guess : constant Boolean :=
                          Adi.Bidi."=" (Adi.Bidi.First_Strong (Piece), Adi.Bidi.Strong_RTL)
                          = (Lv mod 2 = 1);
                        W     : constant Pixel_Type :=
                          (if A = Slice_First and then B = Slice_Last and then Guess then Run_W
                           else Measure_Text
                                  (Style, Piece, Self.Content_Scale, Root_Font_Px,
                                   Content.Width, Content.Height,
                                   (if Guess then Adi.Bidi.Shape_Default
                                    else Piece_Shaping (Lv))).Width);
                     begin
                        Emit_Piece (Piece, X, W, Lv, True);
                        X := X + W;
                     end;
                     A := B + 1;
                  end;
               end loop;
            end;
         end;
      end Add_Text_Run;

      --  Border widths as drawn: a side whose style is none or hidden has
      --  none. Lengths resolve at the content scale.
      function Border_Edges (Style : Resolved_Style) return Edge_Pixels is
         Font : constant Pixel_Type := Local_Font_Size_Px (Style);

         function Side (E : Edge) return Pixel_Type is
            Kind : constant Border_Style_Kind :=
              (case Style.Border_Style.Kind is
                  when Gap_Uniform => Style.Border_Style.All_Edges,
                  when Per_Edge    => Style.Border_Style.Edges (E));
            Width : constant Length_Value :=
              (case Style.Border_Width.Kind is
                  when Gap_Uniform => Style.Border_Width.All_Edges,
                  when Per_Edge    => Style.Border_Width.Edges (E));
         begin
            return (if Kind in None_Style | Hidden then 0.0
                    else Pixel_Type'Max (0.0, Local_Length_To_Px (Width, 0.0, Font)));
         end Side;
      begin
         return (Top    => Side (Top),
                 Right  => Side (Right),
                 Bottom => Side (Bottom),
                 Left   => Side (Left));
      end Border_Edges;

      --  Style as a block's panel draws it: border widths the layout
      --  resolved, so the drawn border is the one the content is inset by.
      function Panel_Style
        (Style : Resolved_Style; Border : Edge_Pixels) return Resolved_Style
      is
         Result : Resolved_Style := Style;
      begin
         Result.Border_Width :=
           (Kind  => Per_Edge,
            Edges => [Top    => Pixels_As_Length (Border.Top),
                      Right  => Pixels_As_Length (Border.Right),
                      Bottom => Pixels_As_Length (Border.Bottom),
                      Left   => Pixels_As_Length (Border.Left)]);
         return Result;
      end Panel_Style;

      procedure Emit_Box_Fragments (Shift_X : Pixel_Type) is
         Baseline : constant Pixel_Type := Y + Current_Line_Ascent;
      begin
         for F of Flow.Line_Fragments loop
            declare
               B      : Inline_Box renames F.Box;
               Border : Edge_Pixels := B.Border;
               Left   : constant Pixel_Type := F.X1;
               --  Its content area: on the baseline, or against the line's
               --  top or bottom edge.
               Content_Top : constant Pixel_Type :=
                 (case B.Align is
                     when VA_Top    => Y,
                     when VA_Bottom => Y + Current_Line_H - (B.Ascent + B.Descent),
                     when others    => Baseline - B.Ascent);
               Top    : constant Pixel_Type :=
                 Content_Top - B.Padding.Top - Border.Top;
               Bottom : constant Pixel_Type :=
                 Content_Top + B.Ascent + B.Descent + B.Padding.Bottom + Border.Bottom;
               Style  : Resolved_Style;
               It     : Item :=
                 Make_Panel
                   (Any_Part,
                    (X      => Left + Shift_X,
                     Y      => Top,
                     Width  => Pixel_Type'Max (0.0, F.X2 - Left),
                     Height => Bottom - Top),
                    0);
            begin
               if not F.Has_Left then
                  Border.Left := 0.0;
               end if;
               if not F.Has_Right then
                  Border.Right := 0.0;
               end if;
               Style := Panel_Style (B.Style, Border);
               --  A box broken across lines is sliced: no rounding where
               --  it breaks.
               if not (F.Has_Left and then F.Has_Right) then
                  declare
                     R : Corner_Radii :=
                       (case Style.Border_Radius.Kind is
                           when Gap_Uniform => [others => Style.Border_Radius.All_Corners],
                           when Per_Corner  => Style.Border_Radius.Corners);
                  begin
                     if not F.Has_Left then
                        R (Top_Left) := Zero_Length;
                        R (Bottom_Left) := Zero_Length;
                     end if;
                     if not F.Has_Right then
                        R (Top_Right) := Zero_Length;
                        R (Bottom_Right) := Zero_Length;
                     end if;
                     Style.Border_Radius := (Kind => Per_Corner, Corners => R);
                  end;
               end if;
               It.Has_Style_Override := True;
               It.Style_Override := Intern (Style);
               if B.Drawn then
                  Result.Items.Replace_Element (F.Slot, It);
               end if;
               if Length (B.Href) > 0 or else B.Toggles then
                  declare
                     DX, DY : Pixel_Type;
                     G      : Rectangle := It.Geometry;
                  begin
                     Closed_Offsets (B.Shift, DX, DY);
                     G.X := G.X + DX;
                     G.Y := G.Y + DY;
                     Result.Links.Append
                       (Link_Fragment'(Geometry => G, Href => B.Href, Node => B.Node,
                                       Hidden => Is_Unseen (B.Style)));
                  end;
               end if;
            end;
         end loop;
         Flow.Line_Fragments.Clear;
      end Emit_Box_Fragments;

      procedure Add_Image_Run
        (Img        : Adi.Image.Image_Handle;
         Width      : Pixel_Type;
         Height     : Pixel_Type;
         Href       : String;
         Style      : Resolved_Style;
         Node       : Natural := 0)
      is
         Run_Ascent  : Pixel_Type := Height;
         Run_Descent : Pixel_Type := 0.0;
         Top_Y       : Pixel_Type := 0.0;
         Full_Geom   : Rectangle := (0.0, 0.0, 0.0, 0.0);
      begin
         if Width <= 0.0 or else Height <= 0.0 then
            return;
         end if;

         Flush_Pending_Margin;
         Make_Room (Width, Height);
         if not Flow.Pending_Markers.Is_Empty then
            Place_Pending_Markers;
         end if;

         if Wrap_Allowed (Style)
           and then not Placing_Marker
           and then X > Line_Start
           and then X + Width > Line_End
         then
            Wrap_Line;
         end if;

         if Line_Edge_Aligned (Style) then
            Current_Line_H := Pixel_Type'Max (Current_Line_H, Height);
         else
            declare
               Shift : constant Pixel_Type := Baseline_Shift (Style, Run_Ascent, Run_Descent);
            begin
               Run_Ascent := Run_Ascent - Shift;
               Run_Descent := Run_Descent + Shift;
            end;

            if Run_Ascent > Current_Line_Ascent then
               declare
                  Shift_Amount : constant Pixel_Type := Run_Ascent - Current_Line_Ascent;
               begin
                  Current_Line_Ascent := Run_Ascent;
                  Shift_Line (Shift_Amount);
               end;
            end if;

            if Run_Descent > Current_Line_Descent then
               Current_Line_Descent := Run_Descent;
            end if;

            Current_Line_H :=
              Pixel_Type'Max
                (Current_Line_H,
                 Pixel_Type'Max (Height, Current_Line_Ascent + Current_Line_Descent));
         end if;

         Top_Y := Y + (Current_Line_Ascent - Run_Ascent);
         Full_Geom :=
           (X      => X,
            Y      => Top_Y,
            Width  => Width,
            Height => Height);

         declare
            It : Item := Make_Image (Icon_Part, Full_Geom, Img, 1);
            Item_Index : Positive;
            Link_Index : Natural := 0;
            Para       : Bidi_Level;
            Stored     : constant Integer := Stored_Level (Node, 1, Para);
            Level      : constant Integer :=
              (if not Flow.Bidi_Block then -1
               elsif Stored >= 0 and then not Placing_Inside_Marker then Stored
               else Integer (Flow.Bidi_Para));
         begin
            It.Has_Style_Override := True;
            declare
               Override : Resolved_Style := Panel_Style (Style, Border_Edges (Style));
            begin
               if Img /= Adi.Image.Null_Image_Handle
                 and then Adi.Image.Is_Tintable (Img)
               then
                  Override.Object_Fit := Fit_Scale_Down;
                  Override.Object_Position :=
                    Object_Position (Pos_Center, Pos_Top);
               end if;
               It.Style_Override := Intern (Override);
            end;
            Reserve_Box_Slots (Level);
            Result.Items.Append (It);

            Item_Index := Positive (Result.Items.Last_Index);
            Link_Index := Add_Link_Fragment (Full_Geom, Href, Is_Unseen (Style));
            Note_Run (Full_Geom.X, Level);
            Flow.Ends_In_Space := False;
            if Level >= 0 then
               Flow.Space_Level := Bidi_Level (Level);
            end if;
            Line_Runs.Append
              (New_Item =>
                 Line_Run_Record'
                   (Item_Index => Item_Index,
                    Link_Index => Link_Index,
                    Align      => Style.Vertical_Align,
                    Height     => Height,
                    Marker     => False,
                    Level      => Bidi_Level (Integer'Max (0, Level)),
                    Box        => Innermost_Box,
                    Gap        => 0.0));
         end;

         X := X + Width;
      end Add_Image_Run;

      --  An element with a mask-image paints its background through the
      --  image's alpha: its panel, Panel, gives up its color to a
      --  silhouette of the image in the item after it, sized by mask-size
      --  and placed by mask-position in the panel's padding box. Nothing
      --  is painted until the image has loaded.
      procedure Fill_Mask (Panel : Positive) is
         Style  : constant Resolved_Style := Ref (Result.Items (Panel).Style_Override).all;
         Border : constant Edge_Pixels := Border_Edges (Style);
         Outer  : constant Rectangle := Result.Items (Panel).Geometry;
         Box    : constant Rectangle :=
           (X      => Outer.X + Border.Left,
            Y      => Outer.Y + Border.Top,
            Width  => Pixel_Type'Max (0.0, Outer.Width - Border.Left - Border.Right),
            Height => Pixel_Type'Max (0.0, Outer.Height - Border.Top - Border.Bottom));
         URL   : constant String := Text_Of (Style.Mask_Image.URI);
         Img   : constant Adi.Image.Image_Handle := Resolve_Image (Self, URL);
         Scale : constant Pixel_Type := Pixel_Type'Max (0.01, Self.Content_Scale);
         Font  : constant Pixel_Type := Local_Font_Size_Px (Style);
         Iw, Ih, W, H : Pixel_Type := 0.0;

         --  Where along an axis Free wide the image starts.
         function Offset (V : Length_Value; Free : Pixel_Type) return Pixel_Type is
           (Local_Length_To_Px (V, Container_Size => Free, Font_Size => Font));

         function Keyword_Offset (K : Object_Position_Keyword; Free : Pixel_Type) return Pixel_Type is
           (case K is
               when Pos_Left | Pos_Top     => 0.0,
               when Pos_Right | Pos_Bottom => Free,
               when others                 => Free / 2.0);
      begin
         declare
            P : Item renames Result.Items.Reference (Panel).Element.all;
         begin
            if P.Has_Style_Override then
               declare
                  Clear : Resolved_Style := Ref (P.Style_Override).all;
               begin
                  Clear.Background_Color := Default_Background;
                  P.Style_Override := Intern (Clear);
               end;
            end if;
         end;

         if not Adi.Image.Is_Valid (Img) or else Box.Width <= 0.0 or else Box.Height <= 0.0 then
            return;
         end if;
         Adi.Image.Get_Size (Img, Iw, Ih);
         Iw := Iw * Scale;
         Ih := Ih * Scale;
         if Iw <= 0.0 or else Ih <= 0.0 then
            return;
         end if;

         case Style.Mask_Size.Kind is
            when Mask_Auto =>
               W := Iw;
               H := Ih;
            when Mask_Contain | Mask_Cover =>
               declare
                  R : constant Pixel_Type :=
                    (if Style.Mask_Size.Kind = Mask_Contain
                     then Pixel_Type'Min (Box.Width / Iw, Box.Height / Ih)
                     else Pixel_Type'Max (Box.Width / Iw, Box.Height / Ih));
               begin
                  W := Iw * R;
                  H := Ih * R;
               end;
            when Mask_Lengths =>
               declare
                  M : Mask_Size_Value renames Style.Mask_Size;
               begin
                  if not M.Auto_Width then
                     W := Local_Length_To_Px (M.Width, Container_Size => Box.Width, Font_Size => Font);
                  end if;
                  if not M.Auto_Height then
                     H := Local_Length_To_Px (M.Height, Container_Size => Box.Height, Font_Size => Font);
                  end if;
                  if M.Auto_Width and then M.Auto_Height then
                     W := Iw;
                     H := Ih;
                  elsif M.Auto_Width then
                     W := H * Iw / Ih;
                  elsif M.Auto_Height then
                     H := W * Ih / Iw;
                  end if;
               end;
         end case;
         --  NaN too.
         if not (W >= 0.5 and then H >= 0.5) then
            return;
         end if;
         W := Pixel_Type'Min (W, Max_Mask_Extent);
         H := Pixel_Type'Min (H, Max_Mask_Extent);

         declare
            P  : Object_Position_Value renames Style.Mask_Position;
            DX : constant Pixel_Type :=
              (if P.Kind = Keyword_Pos then Keyword_Offset (P.H_Keyword, Box.Width - W)
               else Offset (P.X_Offset, Box.Width - W));
            DY : constant Pixel_Type :=
              (if P.Kind = Keyword_Pos then Keyword_Offset (P.V_Keyword, Box.Height - H)
               else Offset (P.Y_Offset, Box.Height - H));
            PW : constant Positive := Positive (Pixel_Type'Max (1.0, Pixel_Type'Rounding (W)));
            PH : constant Positive := Positive (Pixel_Type'Max (1.0, Pixel_Type'Rounding (H)));
            Sil : constant Adi.Image.Image_Handle := Mask_Silhouette (Self, URL, Img, PW, PH);
         begin
            if Adi.Image.Is_Valid (Sil) then
               declare
                  It       : Item := Make_Image (Any_Part, (Box.X + DX, Box.Y + DY, W, H), Sil, 1);
                  Override : Resolved_Style := Panel_Style (Style, Zero_Edges);
               begin
                  Override.Background_Color := Default_Background;
                  Override.Color := Style.Background_Color;
                  Override.Object_Fit := Fit_Fill;
                  It.Has_Style_Override := True;
                  It.Style_Override := Intern (Override);
                  Result.Items.Replace_Element (Panel + 1, It);
               end;
            end if;
         end;
      end Fill_Mask;

      function Clear_Side_Of (Mode : Clear_Kind) return Adi.HTML_Floats.Clear_Side is
        (case Mode is
            when Clear_None  => Adi.HTML_Floats.None,
            when Clear_Left  => Adi.HTML_Floats.Left,
            when Clear_Right => Adi.HTML_Floats.Right,
            when Clear_Both  => Adi.HTML_Floats.Both);

      --  clear: a block about to open, Margin_Top above its border edge,
      --  has that edge below the floats on the sides Mode names.
      procedure Clear_Floats (Mode : Clear_Kind; Margin_Top : Pixel_Type) is
      begin
         if Mode = Clear_None or else Adi.HTML_Floats.Is_Empty (Flow.Floats) then
            return;
         end if;
         declare
            Natural_Top : constant Pixel_Type :=
              Y + Pending_With (Margin_Top);
            Cleared : constant Pixel_Type :=
              Adi.HTML_Floats.Clear_Y (Flow.Floats, Clear_Side_Of (Mode), Natural_Top);
         begin
            if Cleared > Natural_Top then
               Flush_Pending_Margin;
               Y := Cleared - Pixel_Type'Max (0.0, Margin_Top);
            end if;
         end;
      end Clear_Floats;

      procedure Add_Horizontal_Rule (Style : Resolved_Style; Aligned : Descendant_Align) is
         Margin_Edges : Edge_Pixels :=
           Resolve_Margin_Edges (Style.Margin, Style, Block_Width);
         Rule_H : Pixel_Type := 1.0;
         Rule_W : Pixel_Type;
         Sized  : Boolean;
         Rule_Geom : Rectangle;
      begin
         Size_Block_Width
           (Style, Block_Width, Block_Width, 0.0, Margin_Edges, Sized, Rule_W,
            Aligned => Aligned);

         if Has_Line_Content or else Pending_Space then
            New_Line;
         end if;

         Clear_Floats (Style.Clear_Mode, Margin_Edges.Top);

         --  Collapse hr's top margin with anything pending (siblings or a
         --  transparent parent), then commit Y so the rule lands beneath
         --  the collapsed gap.
         Collapse_Into (Margin_Edges.Top);
         Flush_Pending_Margin;

         declare
            Decl_H : constant Pixel_Type :=
              Declared_Px (Style.Height, Pixel_Type'Max (0.0, Block_Def_H), Style);
         begin
            if Decl_H /= Pixel_Type'Last then
               Rule_H := Pixel_Type'Max (1.0, Decl_H);
            end if;
         end;

          Current_Line_H := Pixel_Type'Max (Current_Line_H, Rule_H);
          Rule_Geom :=
            (X      => Block_Left + Margin_Edges.Left,
             Y      => Y + (Current_Line_H - Rule_H) / 2.0,
             Width  => Rule_W,
             Height => Rule_H);

         declare
            It : Item := Make_Panel (Any_Part, Rule_Geom, 1);
         begin
            It.Has_Style_Override := True;
            It.Style_Override := Intern (Panel_Style (Style, Border_Edges (Style)));
            Result.Items.Append (It);
         end;

         New_Line;

         --  Defer hr's bottom margin so it collapses with the next
         --  sibling or propagates outward through a transparent parent.
         Set_Pending (Margin_Edges.Bottom);
      end Add_Horizontal_Rule;

      --  A word that may break between its characters (CJK) as runs,
      --  each the longest that fits what is left of its line, cut where
      --  it may break: one run per line it takes, and its narrowest
      --  piece what a minimum it is measured for sees.
      procedure Add_Breakable_Word
        (Prefix, Word : String;
         Href         : String;
         Style        : Resolved_Style)
      is
         --  The last bytes of the pieces it may end with, its end last,
         --  found once: each piece starts after one of them.
         Ends  : Node_Index_Vectors.Vector;
         First : Integer := Word'First;
         Start : Positive;
         Lead  : Boolean := True;
         B     : Natural := Adi.Line_Breaks.Next_Break (Word, Word'First);
      begin
         while B /= 0 loop
            Ends.Append (B);
            B := Adi.Line_Breaks.Next_Break (Word (B + 1 .. Word'Last), B + 1);
         end loop;
         Ends.Append (Word'Last);
         Start := Ends.First_Index;

         while First <= Word'Last loop
            declare
               Head : constant String := (if Lead then Prefix else "");
               Room : constant Pixel_Type := Line_End - X;
               Last : constant Positive := Ends.Last_Index;

               function Fits (Index : Positive) return Boolean is
                 (Measure_Text
                    (Style, Joined (Head, Word (First .. Ends (Index))), Self.Content_Scale,
                     Root_Font_Px, Content.Width, Content.Height).Width <= Room);

               --  The longest piece that fits, else the shortest: pieces
               --  of twice the length are tried until one does not fit,
               --  then the gap is halved, so a piece costs measurements of
               --  about its own length rather than the rest of the word.
               Good  : Natural := 0;
               Bad   : Positive := Last + 1;
               Probe : Positive := Start;
               Step  : Positive := 1;
               Pick  : Positive := Start;
               Lo, Hi : Natural;
            begin
               loop
                  if Fits (Probe) then
                     Good := Probe;
                     exit when Probe = Last;
                     Probe := Natural'Min (Last, Probe + Step);
                     Step := Step * 2;
                  else
                     Bad := Probe;
                     exit;
                  end if;
               end loop;
               if Good /= 0 then
                  Pick := Good;
                  Lo := Good + 1;
                  Hi := Bad - 1;
                  while Lo <= Hi loop
                     declare
                        Mid : constant Positive := (Lo + Hi) / 2;
                     begin
                        if Fits (Mid) then
                           Pick := Mid;
                           Lo := Mid + 1;
                        else
                           Hi := Mid - 1;
                        end if;
                     end;
                  end loop;
               end if;

               Add_Text_Run
                 (Joined (Head, Word (First .. Ends (Pick))), Href, Style,
                  Space_Break => Head'Length > 0 and then Flow.Space_Breaks,
                  Source      => First,
                  Lead        => Head'Length);
               First := Ends (Pick) + 1;
               Start := Pick + 1;
               Lead := False;
            end;
         end loop;
      end Add_Breakable_Word;

      procedure Process_Collapsed_Text
        (Text  : String;
         Href  : String;
         Style : Resolved_Style)
      is
         Start : Integer := Text'First;
         Stop  : Integer := Text'First;
      begin
         while Start <= Text'Last loop
            if Is_Whitespace (Text (Start)) then
               --  Only latch a pending space when there is real preceding
               --  inline content. Inter-block indentation/newlines must not
               --  set this flag, otherwise block-enter would call New_Line
               --  and bump Y by a line height for nothing.
               if Has_Line_Content and then not Flow.Ends_In_Space then
                  if not Pending_Space and then Flow.Bidi_Block then
                     declare
                        Para : Bidi_Level;
                        Lv   : constant Integer := Stored_Level (Bidi_Source, Start, Para);
                     begin
                        Flow.Space_Level :=
                          (if Lv >= 0 then Bidi_Level (Lv) else Flow.Bidi_Para);
                     end;
                  end if;
                  Pending_Space := True;
                  Flow.Space_Breaks := Wrap_Allowed (Style);
               end if;
               Start := Start + 1;
            else
               Stop := Start;
               while Stop <= Text'Last and then not Is_Whitespace (Text (Stop)) loop
                  Stop := Stop + 1;
               end loop;

               declare
                  Prefix : constant String :=
                    (if Pending_Space and then X > Line_Start then " " else "");
                  Word : String renames Text (Start .. Stop - 1);
               begin
                  if Wrap_Allowed (Style) and then Adi.Line_Breaks.Has_Break (Word) then
                     Add_Breakable_Word (Prefix, Word, Href, Style);
                  else
                     Add_Text_Run
                       (Joined (Prefix, Word), Href, Style,
                        Space_Break => Prefix'Length > 0 and then Flow.Space_Breaks,
                        Source      => Word'First,
                        Lead        => Prefix'Length);
                  end if;
               end;

               Pending_Space := False;
               Start := Stop;
            end if;
         end loop;
      end Process_Collapsed_Text;

      --  A forced line break: rendered content, so it commits a pending
      --  margin, and the line it ends is its item's first line box if
      --  nothing came before it.
      procedure Forced_Break is
      begin
         Flush_Pending_Margin;
         if not Flow.Pending_Markers.Is_Empty then
            Place_Pending_Markers;
         end if;
         New_Line;
      end Forced_Break;

      procedure Process_Pre_Text
        (Text  : String;
         Href  : String;
         Style : Resolved_Style)
      is
         Buffer : Unbounded_String := Null_Unbounded_String;
         --  Where Buffer starts in Text, 0 once a dropped CR breaks it.
         Buffer_At : Natural := 0;
      begin
         for I in Text'Range loop
            declare
               C : constant Character := Text (I);
            begin
               if C = ASCII.CR then
                  if Length (Buffer) > 0 then
                     Buffer_At := 0;
                  end if;
               elsif C = ASCII.LF then
                  if Length (Buffer) > 0 then
                     Add_Text_Run (To_String (Buffer), Href, Style, Source => Buffer_At);
                     Buffer := Null_Unbounded_String;
                  end if;
                  --  A rendered newline is real content, like <br>.
                  Forced_Break;
               else
                  if Length (Buffer) = 0 then
                     Buffer_At := I;
                  end if;
                  Append (Buffer, C);
               end if;
            end;
         end loop;

         if Length (Buffer) > 0 then
            Add_Text_Run (To_String (Buffer), Href, Style, Source => Buffer_At);
         end if;

         Pending_Space := False;
      end Process_Pre_Text;

      procedure Process_Pre_Line_Text
        (Text  : String;
         Href  : String;
         Style : Resolved_Style)
      is
         Segment_Start : Integer := Text'First;
         I             : Integer := Text'First;
      begin
         while I <= Text'Last loop
            if Text (I) = ASCII.LF or else Text (I) = ASCII.CR then
               if I > Segment_Start then
                  Process_Collapsed_Text (Text (Segment_Start .. I - 1), Href, Style);
               end if;

               --  A rendered newline is real content, like <br>.
               Forced_Break;
               Pending_Space := False;

               if Text (I) = ASCII.CR and then I < Text'Last and then Text (I + 1) = ASCII.LF then
                  I := I + 1;
               end if;
               Segment_Start := I + 1;
            end if;

            I := I + 1;
         end loop;

         if Segment_Start <= Text'Last then
            Process_Collapsed_Text (Text (Segment_Start .. Text'Last), Href, Style);
         end if;
      end Process_Pre_Line_Text;

      --  Commit any deferred margin and finalize the top Y of any panels
      --  whose position was tentatively set while waiting for collapse.
      procedure Flush_Pending_Margin is
      begin
         if Pending_Margin /= 0.0 then
            Y := Y + Pending_Margin;
            Set_Pending (0.0);
         end if;
         for Idx of Pending_Tops loop
            Result.Items.Reference (Idx).Geometry.Y := Y;
         end loop;
         Pending_Tops.Clear;
      end Flush_Pending_Margin;

      procedure Process_Text_Node
        (Text  : String;
         Href  : String;
         Style : Resolved_Style)
      is
      begin
         if Text'Length = 0 then
            return;
         end if;

         --  Flush_Pending_Margin is called inside Add_Text_Run / Add_Image_Run; whitespace-only text in collapsed mode never reaches those, so it must not commit a pending margin here.

         case Style.White_Space is
            when WS_Pre | WS_Pre_Wrap =>
               Process_Pre_Text (Text, Href, Style);
            when WS_Pre_Line =>
               Process_Pre_Line_Text (Text, Href, Style);
            when others =>
               Process_Collapsed_Text (Text, Href, Style);
         end case;
      end Process_Text_Node;

      --  Display_Set: the element's rules name its display.
      function Is_Block_Element
        (Tag         : String;
         Display_Set : Boolean;
         Style       : Resolved_Style) return Boolean
      is
      begin
         if Display_Set then
            return Style.Display in Block | Flex | Inline_Flex | Grid | Inline_Grid
                                  | Table | Inline_Table | Table_Caption;
         end if;

         return Is_Block_Tag (Tag);
      end Is_Block_Element;

      function Resolve_Box_Edges
        (Box             : CSS_Box_Value;
         Style           : Resolved_Style;
         Container_Width : Pixel_Type) return Edge_Pixels
      is
         --  Read only by em and calc() lengths.
         Font_Px : constant Pixel_Type :=
           (if (case Box.Kind is
                   when Gap_Uniform => Box.All_Sides.Unit in Em | Calc,
                   when Axis        => Box.Vertical.Unit in Em | Calc
                                       or else Box.Horizontal.Unit in Em | Calc,
                   when Per_Side    => (for some L of Box.Sides => L.Unit in Em | Calc))
            then Local_Font_Size_Px (Style) else 0.0);

         function To_Px (L : Length_Value) return Pixel_Type is
         begin
            return Local_Length_To_Px
              (L,
               Container_Size => Container_Width,
               Font_Size => Font_Px);
         end To_Px;
      begin
         case Box.Kind is
            when Gap_Uniform =>
               declare
                  V : constant Pixel_Type := To_Px (Box.All_Sides);
               begin
                  return (Top => V, Right => V, Bottom => V, Left => V);
               end;

            when Axis =>
               declare
                  Vert  : constant Pixel_Type := To_Px (Box.Vertical);
                  Horiz : constant Pixel_Type := To_Px (Box.Horizontal);
               begin
                  return (Top => Vert, Right => Horiz, Bottom => Vert, Left => Horiz);
               end;

            when Per_Side =>
               return
                 (Top    => To_Px (Box.Sides (Top)),
                  Right  => To_Px (Box.Sides (Right)),
                  Bottom => To_Px (Box.Sides (Bottom)),
                  Left   => To_Px (Box.Sides (Left)));
         end case;
      end Resolve_Box_Edges;

      function Resolve_Margin_Edges
        (M               : Margin_Sides;
         Style           : Resolved_Style;
         Container_Width : Pixel_Type) return Edge_Pixels
      is
         --  Read only by em and calc() lengths.
         Font_Px : constant Pixel_Type :=
           (if (for some Side of M => Side.Kind = Fixed and then Side.Length.Unit in Em | Calc)
            then Local_Font_Size_Px (Style) else 0.0);

         function To_Px (Side : Margin_Value) return Pixel_Type is
         begin
            if Side.Kind = Auto then
               return 0.0;
            end if;
            return Local_Length_To_Px
              (Side.Length,
               Container_Size => Container_Width,
               Font_Size => Font_Px);
         end To_Px;
      begin
         return
           (Top    => To_Px (M (Top)),
            Right  => To_Px (M (Right)),
            Bottom => To_Px (M (Bottom)),
            Left   => To_Px (M (Left)));
      end Resolve_Margin_Edges;

      procedure Resolve_Image_Run_Size
        (Style : Resolved_Style;
         W     : in out Pixel_Type;
         H     : in out Pixel_Type)
      is
         Target_W : Pixel_Type := 0.0;
         Target_H : Pixel_Type := 0.0;
         Font_Px  : constant Pixel_Type := Local_Font_Size_Px (Style);
      begin
         if H <= 0.0 then
            H := Pixel_Type'Max
              (1.0,
               Measure_Line_Height
                 (Style,
                  Self.Content_Scale,
                  Root_Font_Px,
                  Content.Width,
                  Content.Height));
         end if;

         if Style.Width.Kind = Fixed then
            Target_W := Local_Length_To_Px
              (Style.Width.Size,
               Container_Size => Block_Width,
               Font_Size => Font_Px);
         end if;

         if Style.Height.Kind = Fixed then
            Target_H := Local_Length_To_Px
              (Style.Height.Size,
               Container_Size => Content.Height,
               Font_Size => Font_Px);
         end if;

         if Target_W > 0.0 and then Target_H > 0.0 then
            W := Target_W;
            H := Target_H;
         elsif Target_W > 0.0 then
            if W > 0.0 and then H > 0.0 then
               H := H * (Target_W / W);
            end if;
            W := Target_W;
         elsif Target_H > 0.0 then
            if W > 0.0 and then H > 0.0 then
               W := W * (Target_H / H);
            end if;
            H := Target_H;
         end if;

         --  max-width caps the width, the height keeping the ratio.
         if Style.Max_Width.Kind = Fixed then
            declare
               Limit : constant Pixel_Type :=
                 Pixel_Type'Max
                   (0.0,
                    Local_Length_To_Px
                      (Style.Max_Width.Size, Container_Size => Block_Width, Font_Size => Font_Px));
            begin
               if W > Limit then
                  --  A declared height stands; an automatic one keeps
                  --  the ratio.
                  if W > 0.0 and then Target_H <= 0.0 then
                     H := H * (Limit / W);
                  end if;
                  W := Limit;
               end if;
            end;
         end if;

         --  An image sized by a percentage gives way to its container: it
         --  asks for no width of a minimum it is measured for.
         if Flow.Sizing = Min_Content_Sizing
           and then ((Style.Width.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (Style.Width.Size))
                     or else (Style.Max_Width.Kind = Fixed
                              and then Adi.CSS_Calc.Has_Percent (Style.Max_Width.Size)))
         then
            W := 0.0;
         end if;

         W := Pixel_Type'Max (0.0, W);
         H := Pixel_Type'Max (0.0, H);
      end Resolve_Image_Run_Size;

      function Resolve_List_Item_Number
        (Node_Index : Positive;
         Attrs      : Element_Attributes) return Integer
      is
         Ctx_Idx : constant Natural :=
           Find_List_Context (Self.Nodes.Element (Node_Index).Parent);
         Ctx : List_Context;
         Explicit_Value : Integer := 0;
         Number : Integer := 0;
      begin
         if Ctx_Idx = 0 then
            return 0;
         end if;

         Ctx := List_Stack.Element (Positive (Ctx_Idx));
         if not Ctx.Ordered then
            return 0;
         end if;

         if Length (Attrs.Value_Attr) > 0
           and then Parse_Integer (To_String (Attrs.Value_Attr), Explicit_Value)
         then
            Ctx.Next_Number := Explicit_Value;
         end if;

         Number := Ctx.Next_Number;
         if Ctx.Next_Number < Integer'Last then
            Ctx.Next_Number := Ctx.Next_Number + 1;
         end if;
         List_Stack.Replace_Element (Positive (Ctx_Idx), Ctx);
         return Number;
      end Resolve_List_Item_Number;

      procedure Layout_Node
        (Node_Index   : Positive;
         Parent_Style : Resolved_Style;
         Active_Link  : String;
         As_Item      : Boolean := False);

      function Is_Atomic (Tag : String) return Boolean is
        (Tag = "img" or else Tag = "svg" or else Tag = "hr");

      function Element_Style
        (Element : Positive; Parent_Style : Resolved_Style) return Resolved_Style
      is
      begin
         Ensure_Cascade (Self, Element);
         declare
            --  Read in place: nothing here changes the cascades.
            Style : Resolved_Style :=
              Resolve_Element_Style (Self.Cascades (Element).Rules, Parent_Style, True);
         begin
            Cascade_Font_Size (Style, Parent_Style);
            return Style;
         end;
      end Element_Style;

      --  The in-flow items of Parent. Whitespace-only runs and elements
      --  with display: none are not items.
      --  Takes an absolutely positioned element out of the flow, to be
      --  laid out after it. Where the flow is now is where it would have
      --  gone: at the line's start, below any content on it, for a block.
      --  A fixed element's containing block is the view's.
      procedure Enqueue_Absolute
        (Element      : Positive;
         Parent_Style : Resolved_Style;
         Link         : String;
         Block_Level  : Boolean;
         Fixed        : Boolean) is
      begin
         Absolutes.Append
           (Absolute_Entry'
              (Element      => Element,
               Parent_Style => Parent_Style,
               Link         => To_Unbounded_String (Link),
               Static_X     => (if Block_Level then Block_Left else X) + Rel_DX,
               Static_Y     =>
                 (if not Block_Level then Y
                  elsif Has_Line_Content then Y + Current_Line_H
                  else Y + Pending_Margin) + Rel_DY,
               Block        =>
                 (if Fixed or else Open_Containing.Is_Empty then 0
                  else Open_Containing.Last_Element),
               Link_Node    => Link_Node));
      end Enqueue_Absolute;

      --  A flex or grid container's absolutely positioned children, which
      --  are not its items; they start from its content box's corner.
      procedure Enqueue_Absolute_Children
        (Parent : Node; Parent_Style : Resolved_Style; Link : String) is
      begin
         for Idx of Parent.Children loop
            if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node then
               declare
                  S : constant Resolved_Style := Element_Style (Idx, Parent_Style);
               begin
                  --  Those of a display: contents child are its own.
                  if S.Display = Display_Contents then
                     Enqueue_Absolute_Children (With_Generated (Self, Idx), S, Link);
                  elsif S.Display /= Display_None and then S.Position in Absolute | Fixed then
                     Enqueue_Absolute (Idx, Parent_Style, Link, Block_Level => True,
                                       Fixed => S.Position = Fixed);
                  end if;
               end;
            end if;
         end loop;
      end Enqueue_Absolute_Children;

      --  Reads a block's inline content for the bidi algorithm before its
      --  lines are laid out. Each paragraph, the content between block
      --  boundaries and forced breaks (CSS Writing Modes 3, 2.4), is
      --  resolved at the block's direction, or by its first strong
      --  character under unicode-bidi: plaintext; an inline element's
      --  unicode-bidi stands for the controls it maps to (2.4.2), opened
      --  again after a break inside it (2.4.4); an image or an svg is
      --  U+FFFC, or a strong character when embedded or overridden
      --  (2.4.3); out-of-flow elements take no part. When any paragraph
      --  holds a right-to-left character, an Arabic number or control, or
      --  the block is rtl, the block's lines are reordered and the levels
      --  of its text and images kept; else they are laid out as they are.
      --  Once per block and layout; iterative.
      procedure Prepare_Bidi (Block : Positive; N : Node; Style : Resolved_Style)
      with No_Inline
      is
         use Adi.Bidi.Algorithm;
         use type Adi.Bidi_Data.Bidi_Class;

         LRE_C : constant := 16#202A#;
         RLE_C : constant := 16#202B#;
         PDF_C : constant := 16#202C#;
         LRO_C : constant := 16#202D#;
         RLO_C : constant := 16#202E#;
         LRI_C : constant := 16#2066#;
         RLI_C : constant := 16#2067#;
         FSI_C : constant := 16#2068#;
         PDI_C : constant := 16#2069#;
         PS_C  : constant := 16#2029#;
         --  What a dropped byte stands for: a boundary neutral.
         None_C : constant := 16#200B#;

         Codes  : Code_Vectors.Vector;
         Parts  : Bidi_Part_Vectors.Vector;
         Frames : Bidi_Frame_Vectors.Vector;
         Starts : Node_Index_Vectors.Vector;
         Needs  : Boolean := Style.Direction = Dir_RTL;
         RTL    : constant Boolean := Style.Direction = Dir_RTL;
         Dir    : constant Paragraph_Direction :=
           (if Style.Unicode_Bidi = Bidi_Plaintext then Auto
            elsif RTL then Given_RTL else Given_LTR);
         --  An override on the block covers its content.
         Block_Override : constant Natural :=
           (if Style.Unicode_Bidi in Bidi_Override | Bidi_Isolate_Override
            then (if RTL then RLO_C else LRO_C) else 0);

         --  The block holds more than Max_Bidi_Block_Characters.
         Over : Boolean := False;

         procedure Add (C : Natural) is
         begin
            if Natural (Codes.Length) >= Max_Bidi_Block_Characters then
               Over := True;
               return;
            end if;
            Codes.Append (Adi.Bidi_Data.Code_Point (C));
            if C >= 16#80#
              and then Class_Of (Adi.Bidi_Data.Code_Point (C))
                         in Adi.Bidi_Data.R | Adi.Bidi_Data.AL | Adi.Bidi_Data.AN
                          | Adi.Bidi_Data.RLE | Adi.Bidi_Data.RLO | Adi.Bidi_Data.RLI
                          | Adi.Bidi_Data.FSI
            then
               Needs := True;
            end if;
         end Add;

         procedure Start_Paragraph is
         begin
            Starts.Append (Natural (Codes.Length) + 1);
            if Block_Override /= 0 then
               Add (Block_Override);
            end if;
            declare
               Count : Natural := (if Block_Override /= 0 then 1 else 0);
            begin
               for F in 2 .. Natural (Frames.Length) loop
                  declare
                     Fr   : Bidi_Frame renames Frames.Reference (F).Element.all;
                     Need : constant Natural :=
                       (if Fr.Open_1 = 0 then 0 elsif Fr.Open_2 = 0 then 1 else 2);
                  begin
                     Fr.Opened := Need > 0 and then Count + Need <= Max_Bidi_Reopened;
                     if Fr.Opened then
                        Add (Fr.Open_1);
                        if Fr.Open_2 /= 0 then
                           Add (Fr.Open_2);
                        end if;
                        Count := Count + Need;
                     end if;
                  end;
               end loop;
            end;
         end Start_Paragraph;

         procedure Break_Paragraph is
         begin
            Add (PS_C);
            Start_Paragraph;
         end Break_Paragraph;

         procedure Add_Text (Node_Index : Positive; Mode : White_Space_Value) is
            Text : constant String := To_String (Self.Nodes (Node_Index).Text);
            I    : Natural := Text'First;
            Code : Natural;
            Size : Positive;
         begin
            Parts.Append (Bidi_Part'(Node  => Node_Index,
                                     First => Natural (Codes.Length) + 1,
                                     Kind  => Text_Part_Kind));
            while I <= Text'Last and then not Over loop
               Adi.Bidi.Decode (Text, I, Code, Size);
               case Mode is
                  when WS_Pre | WS_Pre_Wrap =>
                     if Code = 16#0A# then
                        Add (Code);
                        Start_Paragraph;
                     elsif Code = 16#0D# then
                        Add (None_C);
                     else
                        Add (Code);
                     end if;
                  when WS_Pre_Line =>
                     if Code = 16#0D#
                       or else (Code = 16#0A# and then (I = Text'First or else Text (I - 1) /= ASCII.CR))
                     then
                        Add (16#0A#);
                        Start_Paragraph;
                     elsif Code = 16#0A# then
                        Add (None_C);
                     elsif Code = 16#09# then
                        Add (16#20#);
                     else
                        Add (Code);
                     end if;
                  when others =>
                     Add (if Code in 16#09# | 16#0A# | 16#0D# then 16#20# else Code);
               end case;
               --  Any other paragraph separator ends a paragraph too.
               if (Code in 16#1C# .. 16#1E#
                   or else (Code in 16#80# .. 16#10FFFF#
                            and then Class_Of (Adi.Bidi_Data.Code_Point (Code))
                                     = Adi.Bidi_Data.B))
               then
                  Start_Paragraph;
               end if;
               I := I + Size;
            end loop;
         end Add_Text;

         procedure Push
           (Element  : Positive;
            Children : Node_Index_Vectors.Vector;
            S        : Resolved_Style;
            Controls : Boolean)
         is
            F : Bidi_Frame;
            L_Or_R : constant Boolean := S.Direction = Dir_RTL;
         begin
            F.Children := Children;
            F.Style := S;
            if Controls
              and then S.Unicode_Bidi in Bidi_Isolate | Bidi_Isolate_Override | Bidi_Plaintext
            then
               F.Isolates := Element;
               Parts.Append (Bidi_Part'(Node  => Element,
                                        First => Natural (Codes.Length) + 1,
                                        Kind  => Isolate_Open));
            end if;
            if Controls then
               case S.Unicode_Bidi is
                  when Bidi_Normal =>
                     null;
                  when Bidi_Embed =>
                     F.Open_1 := (if L_Or_R then RLE_C else LRE_C);
                     F.Close_1 := PDF_C;
                  when Bidi_Isolate =>
                     F.Open_1 := (if L_Or_R then RLI_C else LRI_C);
                     F.Close_1 := PDI_C;
                  when Bidi_Override =>
                     F.Open_1 := (if L_Or_R then RLO_C else LRO_C);
                     F.Close_1 := PDF_C;
                  when Bidi_Isolate_Override =>
                     F.Open_1 := (if L_Or_R then RLI_C else LRI_C);
                     F.Open_2 := (if L_Or_R then RLO_C else LRO_C);
                     F.Close_1 := PDF_C;
                     F.Close_2 := PDI_C;
                  when Bidi_Plaintext =>
                     F.Open_1 := FSI_C;
                     F.Close_1 := PDI_C;
               end case;
            end if;
            if F.Open_1 /= 0 then
               Add (F.Open_1);
            end if;
            if F.Open_2 /= 0 then
               Add (F.Open_2);
            end if;
            Frames.Append (F);
         end Push;

         function Generated (C : Positive) return Node is
           (if Self.Has_Pseudo_Rules or else not Self.Details.Is_Empty
            then With_Generated (Self, C) else Self.Nodes (C));

         --  Element C, a child of the element of frame Top: a frame of
         --  its own when it is inline, a character when atomic, a break
         --  when a block.
         procedure Visit_Element (C : Positive; Top : Positive) with No_Inline is
            S   : constant Resolved_Style := Element_Style (C, Frames (Top).Style);
            Tag : constant String := To_String (Self.Nodes (C).Tag_Name);
            Display_Set : constant Boolean :=
              Opt_Display.Is_Set (Self.Cascades (C).Rules.Display);
         begin
            if S.Display = Display_Contents then
               Push (C, Generated (C).Children, S, Controls => False);
            elsif S.Display = Display_None
              or else S.Position in Absolute | Fixed
              or else S.Float_Mode /= Float_None
            then
               null;
            elsif Tag = "img" or else Tag = "svg" then
               Parts.Append (Bidi_Part'(Node  => C,
                                        First => Natural (Codes.Length) + 1,
                                        Kind  => Atomic_Part));
               Add (if S.Unicode_Bidi in Bidi_Embed | Bidi_Override
                    then (if S.Direction = Dir_RTL then 16#200F# else 16#200E#)
                    else 16#FFFC#);
            elsif Tag = "hr" or else Is_Block_Element (Tag, Display_Set, S) then
               Break_Paragraph;
            else
               Push (C, Generated (C).Children, S, Controls => True);
            end if;
         end Visit_Element;

         procedure Push_Root with No_Inline is
         begin
            Frames.Append (Bidi_Frame'(Children => N.Children, Style => Style, others => <>));
         end Push_Root;

         procedure Grow_Nodes is
            use type Ada.Containers.Count_Type;
         begin
            while Bidi_Nodes.Length < Self.Nodes.Length loop
               Bidi_Nodes.Append (Bidi_Node'(others => <>));
            end loop;
         end Grow_Nodes;
      begin
         Flow.Bidi_Block := False;
         Flow.Bidi_Para := (if RTL then 1 else 0);
         Flow.Space_Level := Flow.Bidi_Para;
         if not Bidi_Gate then
            return;
         end if;
         Grow_Nodes;
         if Bidi_Nodes (Block).Prepared then
            Flow.Bidi_Block := Bidi_Nodes (Block).Bidi;
            if Flow.Bidi_Block then
               Flow.Bidi_Para := Bidi_Nodes (Block).Para;
               Flow.Space_Level := Flow.Bidi_Para;
            end if;
            return;
         end if;
         Bidi_Nodes.Reference (Block).Prepared := True;

         Push_Root;
         Start_Paragraph;
         while not Frames.Is_Empty and then not Over loop
            declare
               Top : constant Positive := Frames.Last_Index;
            begin
               if Frames (Top).Next > Natural (Frames (Top).Children.Length) then
                  if Frames (Top).Close_1 /= 0 and then Frames (Top).Opened then
                     Add (Frames (Top).Close_1);
                  end if;
                  if Frames (Top).Close_2 /= 0 and then Frames (Top).Opened then
                     Add (Frames (Top).Close_2);
                  end if;
                  if Frames (Top).Isolates /= 0 and then Frames (Top).Opened then
                     Parts.Append (Bidi_Part'(Node  => Frames (Top).Isolates,
                                              First => Natural (Codes.Length),
                                              Kind  => Isolate_Close));
                  end if;
                  Frames.Delete_Last;
               else
                  declare
                     C : constant Natural := Frames (Top).Children (Frames (Top).Next);
                  begin
                     Frames.Reference (Top).Next := Frames (Top).Next + 1;
                     if C > 0 then
                        case Self.Nodes (C).Kind is
                           when Text_Node =>
                              Add_Text (C, Frames (Top).Style.White_Space);
                           when Break_Node =>
                              Break_Paragraph;
                           when Element_Node =>
                              Visit_Element (C, Top);
                        end case;
                     end if;
                  end;
               end if;
            end;
         end loop;

         if Over then
            Self.Stats.Bidi_Unordered := Self.Stats.Bidi_Unordered + 1;
         end if;
         if Over or else not Needs or else Codes.Is_Empty then
            Bidi_Nodes.Reference (Block).Bidi := False;
            return;
         end if;
         Bidi_Nodes.Reference (Block).Bidi := True;
         Self.Stats.Bidi_Blocks := Self.Stats.Bidi_Blocks + 1;

         declare
            Count    : constant Positive := Natural (Codes.Length);
            Codes_H  : Code_Arrays.Holder (1, Count);
            All_Codes : Code_Array renames Codes_H.Data.all;
            Lv_H     : Level_Arrays.Holder (1, Count);
            Lv       : Level_Array renames Lv_H.Data.all;
            Para_H   : Level_Arrays.Holder (1, Count);
            Para_Of  : Level_Array renames Para_H.Data.all;
            First_Para : Level := 0;
         begin
            for K in 1 .. Count loop
               All_Codes (K) := Codes (K);
            end loop;
            for P in 1 .. Natural (Starts.Length) loop
               declare
                  A : constant Positive := Starts (P);
                  B : constant Natural :=
                    (if P < Natural (Starts.Length) then Starts (P + 1) - 1 else Count);
                  Got : Level;
               begin
                  if A <= B then
                     Resolve (All_Codes (A .. B), Dir, Lv (A .. B), Got);
                     for K in A .. B loop
                        Para_Of (K) := Got;
                     end loop;
                     if P = 1 then
                        First_Para := Got;
                     end if;
                  end if;
               end;
            end loop;

            Grow_Nodes;
            for Part of Parts loop
               if Part.Kind = Isolate_Close then
                  if Bidi_Nodes (Part.Node).Close_At = 0 then
                     Bidi_Nodes.Reference (Part.Node).Close_At := Natural (Bidi_Store.Length) + 1;
                     Bidi_Store.Append (Level_Byte (Lv (Part.First)));
                  end if;
               elsif Bidi_Nodes (Part.Node).First = 0 then
                  Bidi_Nodes.Reference (Part.Node).First := Natural (Bidi_Store.Length) + 1;
                  if Part.Kind in Atomic_Part | Isolate_Open then
                     Bidi_Store.Append
                       (Level_Byte (Lv (Part.First))
                        + (if Para_Of (Part.First) = 1 then Bidi_RTL_Para else 0));
                  else
                     declare
                        Text : constant String := To_String (Self.Nodes (Part.Node).Text);
                        I    : Natural := Text'First;
                        K    : Natural := Part.First;
                        Code : Natural;
                        Size : Positive;
                     begin
                        while I <= Text'Last loop
                           Adi.Bidi.Decode (Text, I, Code, Size);
                           for B in 1 .. Size loop
                              Bidi_Store.Append
                                (Level_Byte (Lv (K))
                                 + (if Para_Of (K) = 1 then Bidi_RTL_Para else 0));
                           end loop;
                           K := K + 1;
                           I := I + Size;
                        end loop;
                     end;
                  end if;
               end if;
            end loop;
            Bidi_Nodes.Reference (Block).Para := First_Para;
            Flow.Bidi_Block := True;
            Flow.Bidi_Para := First_Para;
            Flow.Space_Level := First_Para;
         end;
      end Prepare_Bidi;

      --  The absolutely positioned children the last Item_Sources met
      --  among its container's own, in order, each as its index and then
      --  1 when it is fixed, else 0; and whether it met an element of
      --  display: contents, whose own it leaves out.
      Sourced_Absolutes : Node_Index_Vectors.Vector;
      Sourced_Contents  : Boolean := False;

      --  The items of a flex or grid container: its element children,
      --  and runs of its other children holding text. An element of
      --  display: contents is no item: its children are, gathered alike.
      function Item_Sources
        (Parent : Node; Parent_Style : Resolved_Style)
         return Item_Source_Vectors.Vector
      is
         Result_Items : Item_Source_Vectors.Vector;

         --  What a child of a holder is to Gather.
         type Child_Kind is
           (Not_Element, Contents_Child, Item_Child, Absolute_Child, Fixed_Child, No_Item);

         --  Child Idx of a holder of style Holder_Style: its kind; for a
         --  text node, whether it holds more than white space; for an
         --  element of display: contents, its style interned and its
         --  link.
         procedure Classify
           (Idx          : Positive;
            Holder_Style : Resolved_Style;
            Holder_Link  : Unbounded_String;
            Kind         : out Child_Kind;
            Has_Text     : out Boolean;
            Style_H      : out Resolved_Handle;
            Link         : out Unbounded_String)
         with No_Inline
         is
            C : Node renames Self.Nodes.Constant_Reference (Idx).Element.all;
         begin
            Has_Text := False;
            Style_H := Default_Handle;
            Link := Holder_Link;
            if C.Kind = Element_Node then
               declare
                  S : constant Resolved_Style := Element_Style (Idx, Holder_Style);
               begin
                  if S.Display = Display_Contents then
                     Kind := Contents_Child;
                     Style_H := Intern (S);
                     if To_String (C.Tag_Name) = "a" then
                        Link := C.Attrs.Href_Attr;
                     end if;
                  --  An absolutely positioned child is not an item.
                  elsif S.Display /= Display_None
                    and then S.Position not in Absolute | Fixed
                  then
                     Kind := Item_Child;
                  elsif S.Display /= Display_None then
                     Kind := (if S.Position = Fixed then Fixed_Child else Absolute_Child);
                  else
                     Kind := No_Item;
                  end if;
               end;
            else
               Kind := Not_Element;
               Has_Text :=
                 C.Kind = Text_Node
                 and then (for some Ch of To_String (C.Text) => not Is_Whitespace (Ch));
            end if;
         end Classify;

         function Generated_Children (Idx : Positive) return Node_Index_Vectors.Vector is
           (With_Generated (Self, Idx).Children)
         with No_Inline;

         --  Holder_Style is what Held names when Holder_Index is not 0.
         procedure Gather
           (Children     : Node_Index_Vectors.Vector;
            Holder_Index : Natural;
            Holder_Style : Resolved_Style;
            Held         : Resolved_Handle;
            Holder_Link  : Unbounded_String)
         is
            Run_First    : Natural := 0;
            Run_Has_Text : Boolean := False;

            procedure Close_Run (Last : Natural) is
            begin
               if Run_First > 0 and then Run_Has_Text then
                  Result_Items.Append
                    (Item_Source'(Element => 0, First => Run_First, Last => Last,
                                  Holder => Holder_Index, Held_Style => Held,
                                  Held_Link => Holder_Link));
               end if;
               Run_First := 0;
               Run_Has_Text := False;
            end Close_Run;
         begin
            for K in 1 .. Natural (Children.Length) loop
               declare
                  Idx : constant Natural := Children.Element (K);
               begin
                  if Idx > 0 then
                     declare
                        Kind     : Child_Kind;
                        Has_Text : Boolean;
                        Style_H  : Resolved_Handle;
                        Link     : Unbounded_String;
                     begin
                        Classify (Idx, Holder_Style, Holder_Link, Kind, Has_Text, Style_H, Link);
                        case Kind is
                           when Contents_Child =>
                              Close_Run (K - 1);
                              Sourced_Contents := True;
                              Gather (Generated_Children (Idx), Idx, Ref (Style_H).all, Style_H, Link);
                           when Item_Child =>
                              Close_Run (K - 1);
                              Result_Items.Append
                                (Item_Source'(Element => Idx, First => K, Last => K,
                                              Holder => Holder_Index, Held_Style => Held,
                                              Held_Link => Holder_Link));
                           when Absolute_Child | Fixed_Child =>
                              Close_Run (K - 1);
                              if Holder_Index = 0 then
                                 Sourced_Absolutes.Append (Idx);
                                 Sourced_Absolutes.Append (Boolean'Pos (Kind = Fixed_Child));
                              end if;
                           when No_Item =>
                              Close_Run (K - 1);
                           when Not_Element =>
                              if Run_First = 0 then
                                 Run_First := K;
                              end if;
                              if Has_Text then
                                 Run_Has_Text := True;
                              end if;
                        end case;
                     end;
                  end if;
               end;
            end loop;
            Close_Run (Natural (Children.Length));
         end Gather;
      begin
         Sourced_Absolutes.Clear;
         Sourced_Contents := False;
         Gather (Parent.Children, 0, Parent_Style, Default_Handle, Null_Unbounded_String);
         return Result_Items;
      end Item_Sources;

      --  Enqueue_Absolute_Children for the container Item_Sources has
      --  just gathered, from what it met.
      procedure Enqueue_Sourced_Absolutes
        (Parent : Node; Parent_Style : Resolved_Style; Link : String) is
      begin
         if Sourced_Contents then
            Enqueue_Absolute_Children (Parent, Parent_Style, Link);
            return;
         end if;
         for K in 1 .. Natural (Sourced_Absolutes.Length) / 2 loop
            Enqueue_Absolute
              (Sourced_Absolutes (2 * K - 1), Parent_Style, Link, Block_Level => True,
               Fixed => Sourced_Absolutes (2 * K) = 1);
         end loop;
      end Enqueue_Sourced_Absolutes;

      --  The link an item's content is in: its holder's, else Link.
      function Held_Link_Of (Src : Item_Source; Link : String) return String is
        (if Length (Src.Held_Link) > 0 then To_String (Src.Held_Link) else Link);

      --  Starts the flow of its own an item is laid out in, from Outer,
      --  the flow around it.
      procedure Open_Item_Flow
        (Outer    : Flow_State;
         Box      : Rectangle;
         Margin   : Edge_Pixels;
         Pct_Base : Pixel_Type;
         Sizing   : Sizing_Mode)
      with No_Inline
      is
      begin
         Flow :=
           (Block_Left            => Box.X - Margin.Left,
            Block_Right           => Box.X + Box.Width + Margin.Right,
            X                    => Box.X - Margin.Left,
            Y                    => Box.Y - Pixel_Type'Max (0.0, Margin.Top),
            Line_Base_H          => Outer.Line_Base_H,
            Line_Base_Ascent     => Outer.Line_Base_Ascent,
            Line_Base_Descent    => Outer.Line_Base_Descent,
            Current_Line_H       => Outer.Line_Base_H,
            Current_Line_Ascent  => Outer.Line_Base_Ascent,
            Current_Line_Descent => Outer.Line_Base_Descent,
            Current_Line_Align   => Outer.Current_Line_Align,
            Current_Line_RTL     => Outer.Current_Line_RTL,
            Extent               => Box.X,
            Sizing               => Sizing,
            Item_Base            => Pct_Base,
            others               => <>);
      end Open_Item_Flow;

      --  A run of text and breaks inside an element of display: contents.
      procedure Lay_Out_Held_Run (Src : Item_Source; Link : String) with No_Inline is
         Holder : constant Node := With_Generated (Self, Src.Holder);
         Held   : constant String := Held_Link_Of (Src, Link);
      begin
         for K in Src.First .. Src.Last loop
            if Holder.Children.Element (K) > 0 then
               Layout_Node (Holder.Children.Element (K), Ref (Src.Held_Style).all, Held);
            end if;
         end loop;
      end Lay_Out_Held_Run;

      --  Ends an item's flow: where it ended, and the flow around it back.
      procedure Close_Item_Flow
        (Outer  : Flow_State;
         Bottom : out Pixel_Type;
         Extent : out Pixel_Type)
      with No_Inline
      is
      begin
         --  Text, or an image, left on an unfinished line.
         if Has_Line_Content or else Pending_Space then
            New_Line;
         end if;

         --  Its floats are inside it.
         Bottom := Adi.HTML_Floats.Bottom (Flow.Floats, Flow.Y);
         Extent := Flow.Extent;
         Flow := Outer;
      end Close_Item_Flow;

      --  Lay out one item with its border box at Box.X, Box.Y, Box.Width,
      --  in a flow of its own, and report where it ended. Box.Height is
      --  not read: the content decides. Margin is the item's as its own
      --  block entry will resolve it against Pct_Base; zero for an
      --  atomic item, which places none. The flow around it waits on the
      --  heap.
      procedure Lay_Out_Item
        (Parent       : Node;
         Src          : Item_Source;
         Parent_Style : Resolved_Style;
         Link         : String;
         Box          : Rectangle;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Sizing       : Sizing_Mode;
         Bottom       : out Pixel_Type;
         Extent       : out Pixel_Type)
      is
         Outer : Flow_State_Access := new Flow_State'(Flow);
      begin
         Open_Item_Flow (Outer.all, Box, Margin, Pct_Base, Sizing);

         if Src.Element > 0 then
            if Src.Holder > 0 then
               Layout_Node
                 (Src.Element, Ref (Src.Held_Style).all, Held_Link_Of (Src, Link),
                  As_Item => True);
            else
               Layout_Node (Src.Element, Parent_Style, Link, As_Item => True);
            end if;
         elsif Src.Holder > 0 then
            Lay_Out_Held_Run (Src, Link);
         else
            for K in Src.First .. Src.Last loop
               if Parent.Children.Element (K) > 0 then
                  Layout_Node (Parent.Children.Element (K), Parent_Style, Link);
               end if;
            end loop;
         end if;

         Close_Item_Flow (Outer.all, Bottom, Extent);
         Free (Outer);
      exception
         when others =>
            Free (Outer);
            raise;
      end Lay_Out_Item;

      function Sixty_Fourths (P : Pixel_Type) return Long_Integer is
        (Long_Integer (Long_Float'Rounding (Long_Float (P) * 64.0)));

      --  Images laid out before they loaded, so a measurement can tell
      --  which it holds.
      Unloaded_Images : Source_Vectors.Vector;

      function First_Node (Parent : Node; Src : Item_Source) return Positive is
        (if Src.Element > 0 then Src.Element
         elsif Src.Holder > 0
         then With_Generated (Self, Src.Holder).Children.Element (Src.First)
         else Parent.Children.Element (Src.First))
      with No_Inline;

      function Trial_Key_Of
        (Parent   : Node;
         Src      : Item_Source;
         Pct_Base : Pixel_Type;
         Sizing   : Sizing_Mode;
         Width    : Pixel_Type) return Trial_Key
      is
        ((Node   => First_Node (Parent, Src),
          Sizing => Sizing,
          Width  => (if Sizing = Normal_Sizing then Sixty_Fourths (Width) else 0),
          Base   => Sixty_Fourths (Pct_Base),
          Captionless => Captionless));

      --  The measurement kept for Key, if any, in R.
      function Kept_Trial (Key : Trial_Key; R : in out Trial_Result) return Boolean
      with No_Inline
      is
         Found : constant Trial_Maps.Cursor := Self.Trials.Find (Key);
      begin
         if Trial_Maps.Has_Element (Found) then
            Unloaded_Images.Append_Vector (Trial_Maps.Element (Found).Unloaded);
            R := Trial_Maps.Element (Found);
            return True;
         end if;
         return False;
      end Kept_Trial;

      procedure Mark_Trial (M : out Trial_Marks) with No_Inline is
      begin
         Self.Stats.Trials := Self.Stats.Trials + 1;
         M.Items := Result.Items.Length;
         M.Links := Result.Links.Length;
         M.Lists := List_Stack;
         M.Absolutes := Absolutes.Length;
         M.Floats := Float_Ranges.Length;
         M.Shifts := Shifts.Length;
         M.Clips := Clips.Length;
         M.Masks := Masked.Length;
         M.Unloaded := Natural (Unloaded_Images.Length);
      end Mark_Trial;

      --  Throws away what a trial laid out, and keeps its result for Key.
      procedure Undo_Trial (M : Trial_Marks; Key : Trial_Key; R : in out Trial_Result)
      with No_Inline
      is
      begin
         Result.Items.Set_Length (M.Items);
         Result.Links.Set_Length (M.Links);
         Absolutes.Set_Length (M.Absolutes);
         Float_Ranges.Set_Length (M.Floats);
         Shifts.Set_Length (M.Shifts);
         Clips.Set_Length (M.Clips);
         Masked.Set_Length (M.Masks);
         List_Stack := M.Lists;
         --  Each once: an item nested in many measured ones repeats.
         for K in M.Unloaded + 1 .. Natural (Unloaded_Images.Length) loop
            if not R.Unloaded.Contains (Unloaded_Images (K)) then
               R.Unloaded.Append (Unloaded_Images (K));
            end if;
         end loop;
         Self.Trials.Insert (Key, R);
      end Undo_Trial;

      --  Lay Src out at Width and throw the result away, keeping only
      --  how tall it came out and how far its content reached.
      function Trial
        (Parent       : Node;
         Src          : Item_Source;
         Parent_Style : Resolved_Style;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Sizing       : Sizing_Mode;
         Width        : Pixel_Type) return Trial_Result
      is
         --  Margin follows from Pct_Base, so the key need not carry it.
         Key   : constant Trial_Key := Trial_Key_Of (Parent, Src, Pct_Base, Sizing, Width);
         Marks : Trial_Marks;
         R     : Trial_Result;
      begin
         if Kept_Trial (Key, R) then
            return R;
         end if;
         Mark_Trial (Marks);
         Lay_Out_Item
           (Parent, Src, Parent_Style, "", (0.0, 0.0, Width, 0.0), Margin,
            Pct_Base, Sizing, R.Bottom, R.Extent);
         Undo_Trial (Marks, Key, R);
         return R;
      end Trial;

      Unbounded_Width : constant Pixel_Type := 1.0E6;

      --  An item's min-content and max-content border-box widths.
      procedure Content_Widths
        (Parent       : Node;
         Src          : Item_Source;
         Parent_Style : Resolved_Style;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Min_W, Max_W : out Pixel_Type) is
      begin
         Min_W := Pixel_Type'Max
           (0.0, Trial (Parent, Src, Parent_Style, Margin, Pct_Base,
                        Min_Content_Sizing, 0.0).Extent - Margin.Right);
         Max_W := Pixel_Type'Max
           (Min_W, Trial (Parent, Src, Parent_Style, Margin, Pct_Base,
                          Max_Content_Sizing, Unbounded_Width).Extent - Margin.Right);
      end Content_Widths;

      --  An item's border-box height at border-box width Width.
      function Height_At
        (Parent       : Node;
         Src          : Item_Source;
         Parent_Style : Resolved_Style;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Width        : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max
           (0.0, Trial (Parent, Src, Parent_Style, Margin, Pct_Base,
                        Normal_Sizing, Width).Bottom));

      --  Some child of Table, a table's own node, is displayed as a
      --  caption. Its display is its rules' alone: nothing inherits it.
      function Has_Caption (Table : Node) return Boolean with No_Inline is
      begin
         for C of Table.Children loop
            if C > 0 and then Self.Nodes (C).Kind = Element_Node then
               Ensure_Cascade (Self, C);
               if Resolve (Self.Cascades (C).Rules).Display = Table_Caption then
                  return True;
               end if;
            end if;
         end loop;
         return False;
      end Has_Caption;

      --  An element displayed as a table: its content's widths, its
      --  captions wrapping to its width, so that they widen it to their
      --  narrowest rather than their widest.
      procedure Table_Content_Widths
        (Parent       : Node;
         Element      : Positive;
         Parent_Style : Resolved_Style;
         Margin       : Edge_Pixels;
         Pct_Base     : Pixel_Type;
         Min_W, Max_W : out Pixel_Type)
      is
         Src   : constant Item_Source := (Element => Element, First => 1, Last => 1, others => <>);
         Saved : constant Natural := Captionless;
         Bare_Min, Bare_Max : Pixel_Type;
      begin
         Content_Widths (Parent, Src, Parent_Style, Margin, Pct_Base, Min_W, Max_W);
         --  Without a caption the measure passing over captions is this one.
         if not Has_Caption (Parent) then
            return;
         end if;
         Captionless := Element;
         Content_Widths (Parent, Src, Parent_Style, Margin, Pct_Base, Bare_Min, Bare_Max);
         Captionless := Saved;
         Max_W := Pixel_Type'Max (Bare_Max, Min_W);
      exception
         when others =>
            Captionless := Saved;
            raise;
      end Table_Content_Widths;

      --  A float: as wide as its width says, or as its content within
      --  the room its containing block has; placed beside the floats
      --  before it, at the top of the line when nothing is on the line
      --  yet and below it otherwise; laid out there in a flow of its own.
      --  In an intrinsic measure every float is a left one, so that they
      --  add up rather than reach the measure's far edge. N is the
      --  element's node, what its measures take as their parent.
      procedure Lay_Out_Float
        (Element      : Positive;
         N            : Node;
         Style        : Resolved_Style;
         Parent_Style : Resolved_Style;
         Link         : String)
      is
         use type Ada.Containers.Count_Type;
         Tag      : constant String := To_String (N.Tag_Name);
         Src      : constant Item_Source := (Element => Element, First => 1, Last => 1, others => <>);
         Normal   : constant Boolean := Flow.Sizing = Normal_Sizing;
         CB_W     : constant Pixel_Type := Block_Width;
         Pct_Base : constant Pixel_Type := (if Normal then CB_W else 0.0);
         M        : constant Edge_Pixels := Resolve_Margin_Edges (Style.Margin, Style, CB_W);
         --  An atomic float places no margin of its own.
         Flow_M   : constant Edge_Pixels :=
           (if Is_Atomic (Tag) and then Tag /= "hr" then Zero_Edges else M);
         None     : constant Pixel_Type := Pixel_Type'Last;
         Side     : constant Adi.HTML_Floats.Float_Side :=
           (if Style.Float_Mode = Float_Right and then Normal
            then Adi.HTML_Floats.Right else Adi.HTML_Floats.Left);
         Clear    : constant Adi.HTML_Floats.Clear_Side := Clear_Side_Of (Style.Clear_Mode);
         Was_Empty : constant Boolean := not Has_Line_Content;
         Old_Start : constant Pixel_Type := Line_Start;
         W, H, Decl_H, Lo, Bottom, Extent : Pixel_Type;
         Box       : Rectangle;
         Mark      : constant Ada.Containers.Count_Type := Result.Items.Length;
      begin
         W := Declared_Px (Style.Width, Pct_Base, Style);
         if W = None then
            declare
               Min_C, Max_C : Pixel_Type;
            begin
               if Style.Display in Table | Inline_Table then
                  Table_Content_Widths (N, Element, Parent_Style, Flow_M, Pct_Base, Min_C, Max_C);
               else
                  Content_Widths (N, Src, Parent_Style, Flow_M, Pct_Base, Min_C, Max_C);
               end if;
               W := Pixel_Type'Min
                 (Max_C, Pixel_Type'Max (Min_C, CB_W - M.Left - M.Right));
            end;
         end if;
         W := Pixel_Type'Min (W, Declared_Px (Style.Max_Width, Pct_Base, Style));
         Lo := Declared_Px (Style.Min_Width, Pct_Base, Style);
         if Lo /= None then
            W := Pixel_Type'Max (W, Lo);
         end if;
         W := Pixel_Type'Max (0.0, W);

         declare
            Of_H : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Def_H);
         begin
            Decl_H := Declared_Px (Style.Height, Of_H, Style);
            H := (if Decl_H /= None then Decl_H
                  else Height_At (N, Src, Parent_Style, Flow_M, Pct_Base, W));
            H := Pixel_Type'Min (H, Declared_Px (Style.Max_Height, Of_H, Style));
            Lo := Declared_Px (Style.Min_Height, Of_H, Style);
            if Lo /= None then
               H := Pixel_Type'Max (H, Lo);
            end if;
         end;

         declare
            Top : constant Pixel_Type :=
              Adi.HTML_Floats.Clear_Y
                (Flow.Floats, Clear,
                 (if Was_Empty then Line_Top else Y + Current_Line_H));
         begin
            Box := Adi.HTML_Floats.Place
              (Flow.Floats, Side,
               W + M.Left + M.Right, H + M.Top + M.Bottom, Top,
               Block_Left, Block_Right);
         end;

         Lay_Out_Item
           (N, Src, Parent_Style, Link,
            (Box.X + M.Left, Box.Y + M.Top, W, 0.0), Flow_M,
            Pct_Base, Normal_Sizing, Bottom, Extent);

         if Result.Items.Length > Mark then
            --  A declared height or a limit sizes its panel, the first
            --  thing a block adds; an atomic float is its own size.
            if not Is_Atomic (Tag) then
               Result.Items.Reference (Positive (Mark) + 1).Geometry.Height := H;
            end if;
            Float_Ranges.Append
              (Item_Range'(First => Positive (Mark) + 1, Last => Positive (Result.Items.Length)));
         end if;

         Flow.Extent :=
           Pixel_Type'Max (Flow.Extent, Box.X + Box.Width + Flow.Right_Inset);

         --  A line nothing is on yet starts beside it.
         if Was_Empty then
            X := X + (Line_Start - Old_Start);
         end if;
      end Lay_Out_Float;

      function Gap_Px
        (G : Gap_Value; Row_Gap : Boolean; Of_Size : Pixel_Type;
         Style : Resolved_Style) return Pixel_Type
      is
         L : constant Length_Value :=
           (case G.Kind is
               when Gap_Uniform  => G.All_Gap,
               when Gap_Separate => (if Row_Gap then G.Row_Gap else G.Column_Gap));
      begin
         return Local_Length_To_Px (L, Of_Size, Local_Font_Size_Px (Style));
      end Gap_Px;

      function Tag_Of (Src : Item_Source) return String is
        (if Src.Element > 0
         then To_String (Self.Nodes (Src.Element).Tag_Name)
         else "");

      --  An item's style and margins.
      procedure Measure_Style
        (It       : in out Item_Measure;
         Src      : Item_Source;
         Style    : Resolved_Style;
         Pct_Base : Pixel_Type)
      with No_Inline
      is
      begin
         It.Style :=
           (if Src.Element > 0 then Element_Style (Src.Element, Style)
            else Resolve_Element_Style (Empty_Style, Style, True));
         It.Margin :=
           (if Src.Element > 0 and then Tag_Of (Src) /= "hr"
            then Resolve_Margin_Edges (It.Style.Margin, It.Style, Pct_Base)
            else Zero_Edges);
         It.Flow_Margin :=
           (if Is_Atomic (Tag_Of (Src)) then Zero_Edges else It.Margin);
      end Measure_Style;

      --  Src's measured style for its Begin_Element, until Item_Style_For
      --  is reset: an item held in an element of display: contents
      --  inherits from that element instead.
      procedure Know_Item (Src : Item_Source; Style : aliased Resolved_Style) is
      begin
         if Src.Element > 0 and then Src.Holder = 0 then
            Item_Style := Style'Unchecked_Access;
            Item_Style_For := Src.Element;
         end if;
      end Know_Item;

      --  Styles, margins, declared sizes and min-/max-content widths.
      --  Percentages resolve against Pct_Base across and Of_H down.
      function Measure_Items
        (Parent   : Node;
         Style    : Resolved_Style;
         Sources  : Item_Source_Vectors.Vector;
         Pct_Base : Pixel_Type;
         Of_H     : Pixel_Type) return Item_Measure_Array
      is
      begin
         --  Built where it is returned, off the stack.
         return Items : Item_Measure_Array (1 .. Natural (Sources.Length)) do
         for I in Items'Range loop
            declare
               Src : constant Item_Source := Sources.Element (I);
               It  : Item_Measure renames Items (I);
            begin
               Measure_Style (It, Src, Style, Pct_Base);
               Know_Item (Src, It.Style);
               Content_Widths
                 (Parent, Src, Style, It.Flow_Margin, Pct_Base, It.Min_C, It.Max_C);
               Item_Style_For := 0;
               It.Decl_W := Declared_Px (It.Style.Width, Pct_Base, It.Style);
               It.Decl_H := Declared_Px (It.Style.Height, Of_H, It.Style);
            end;
         end loop;
         end return;
      end Measure_Items;

      --  Lay each item out at its border box and make its panel that box.
      procedure Place_Items
        (Parent   : Node;
         Style    : Resolved_Style;
         Link     : String;
         Sources  : Item_Source_Vectors.Vector;
         Items    : Item_Measure_Array;
         Boxes    : Rectangle_Array;
         Pct_Base : Pixel_Type)
      is
         use type Ada.Containers.Count_Type;
      begin
         for I in Items'Range loop
            declare
               Src    : constant Item_Source := Sources.Element (I);
               Mark   : constant Ada.Containers.Count_Type := Result.Items.Length;
               Bottom : Pixel_Type;
               Extent : Pixel_Type;
            begin
               Know_Item (Src, Items (I).Style);
               Lay_Out_Item
                 (Parent, Src, Style, Link, Boxes (I), Items (I).Flow_Margin,
                  Pct_Base, Normal_Sizing, Bottom, Extent);
               Item_Style_For := 0;
               --  The item's own panel is the first thing it added; the
               --  box the layout gave it overrides its content.
               if Src.Element > 0
                 and then not Is_Atomic (Tag_Of (Src))
                 and then Result.Items.Length > Mark
               then
                  Result.Items.Reference (Positive (Mark) + 1).Geometry := Boxes (I);
               end if;
            end;
         end loop;
      end Place_Items;

      --  A declared minimum that does not resolve is none.
      function Minimum_Px
        (V : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style)
         return Pixel_Type
      is
         P : constant Pixel_Type := Declared_Px (V, Of_Size, Style);
      begin
         return (if P = Pixel_Type'Last then 0.0 else P);
      end Minimum_Px;

      --  The container's content height when its own height is declared,
      --  else Pixel_Type'Last.
      --  The container's declared content height, as its block resolved
      --  it, or Pixel_Type'Last while that is auto.
      function Fixed_Content_Height return Pixel_Type is
        (if Block_Def_H < 0.0 then Pixel_Type'Last else Block_Def_H);

      --  A flex or grid container lays out no lines of its own, so outside
      --  markers waiting for one go beside its top edge, on a line that
      --  is closed without moving down.
      procedure Place_Markers_At_Top is
      begin
         if Flow.Pending_Markers.Is_Empty then
            return;
         end if;
         Place_Pending_Markers;
         Finalize_Line;
         Line_Runs.Clear;
         X := Line_Start;
         Current_Line_H := Line_Base_H;
         Current_Line_Ascent := Line_Base_Ascent;
         Current_Line_Descent := Line_Base_Descent;
      end Place_Markers_At_Top;

      procedure Start_Flex (F : in out Flex_State; Style : Resolved_Style) with No_Inline is
      begin
         F.Dir := Style.Flex_Direction;
         F.Is_Row := Is_Row_Direction (F.Dir);
         F.Left := Block_Left;
         F.Avail := Block_Width;
         F.Pct_Base := (if Flow.Sizing = Normal_Sizing then F.Avail else 0.0);
         F.Fixed_H := Fixed_Content_Height;
         F.Min_H := Block_Min_H;
         F.Of_H := (if F.Fixed_H = Pixel_Type'Last then 0.0 else F.Fixed_H);
         F.Column_Gap := Gap_Px (Style.Gap, False, F.Pct_Base, Style);
         F.Row_Gap := Gap_Px (Style.Gap, True, F.Of_H, Style);
         F.Main_Gap := (if F.Is_Row then F.Column_Gap else F.Row_Gap);
         F.Cross_Gap := (if F.Is_Row then F.Row_Gap else F.Column_Gap);
      end Start_Flex;

      --  A trial pass only wants to know how wide the container's
      --  content gets.
      procedure Measure_Flex_Extent
        (F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
      with No_Inline
      is
         Wide : Pixel_Type := 0.0;
      begin
         for I in 1 .. F.Count loop
            declare
               Own : constant Pixel_Type :=
                 (if Items (I).Decl_W /= Pixel_Type'Last then Items (I).Decl_W
                  elsif Flow.Sizing = Min_Content_Sizing then Items (I).Min_C
                  else Items (I).Max_C)
                 + Items (I).Margin.Left + Items (I).Margin.Right;
            begin
               if F.Is_Row
                 and then (Flow.Sizing = Max_Content_Sizing
                           or else Style.Flex_Wrap = No_Wrap)
               then
                  Wide := Wide + Own + (if I > 1 then F.Main_Gap else 0.0);
               else
                  Wide := Pixel_Type'Max (Wide, Own);
               end if;
            end;
         end loop;
         Flow.Extent :=
           Pixel_Type'Max (Flow.Extent, F.Left + Wide + Flow.Right_Inset);
      end Measure_Flex_Extent;

      function Stretches
        (Items : Item_Measure_Array; I : Positive; Style : Resolved_Style) return Boolean
      is
        ((Items (I).Style.Align_Self = Stretch
          or else (Items (I).Style.Align_Self = Auto
                   and then Style.Align_Items = Stretch))
         and then Items (I).Decl_W = Pixel_Type'Last);

      --  Item I's sizes as far as its preferred height, and the width
      --  that height is measured at when it is not declared.
      procedure Start_Flex_Item
        (F      : Flex_State;
         Items  : Item_Measure_Array;
         I      : Positive;
         Style  : Resolved_Style;
         Sizes  : out Flex_Item_Sizes;
         Across : out Pixel_Type)
      with No_Inline
      is
         Avail    : constant Pixel_Type := F.Avail;
         Pct_Base : constant Pixel_Type := F.Pct_Base;
         Of_H     : constant Pixel_Type := F.Of_H;
         It    : Item_Measure renames Items (I);
         S     : Resolved_Style renames It.Style;
         M     : Edge_Pixels renames It.Margin;
         Max_W : constant Pixel_Type := Declared_Px (S.Max_Width, Pct_Base, S);
         Max_H : constant Pixel_Type := Declared_Px (S.Max_Height, Of_H, S);
         Min_W : constant Pixel_Type := Minimum_Px (S.Min_Width, Pct_Base, S);
         Min_H : constant Pixel_Type := Minimum_Px (S.Min_Height, Of_H, S);

         function Clamp_W (W : Pixel_Type) return Pixel_Type is
           (Pixel_Type'Max (Min_W, Pixel_Type'Min (Max_W, W)));
      begin
         Sizes.Demand   := (Min_W, Min_H);
         Sizes.Declared := (It.Decl_W, It.Decl_H);
         Sizes.Max      := (Max_W, Max_H);
         Sizes.Margin   := M;

         if F.Is_Row then
            declare
               Pref_W : constant Pixel_Type :=
                 (if It.Decl_W /= Pixel_Type'Last then It.Decl_W else It.Max_C);
            begin
               Sizes.Base :=
                 (case S.Flex_Basis.Kind is
                     when Fixed =>
                        Local_Length_To_Px
                          (S.Flex_Basis.Size, Pct_Base, Local_Font_Size_Px (S)),
                     when CSS_Styles.Content => It.Max_C,
                     when Auto => Pref_W);
               Sizes.Content_Min := (It.Min_C, 0.0);
               Sizes.Preferred.Width := Pref_W;
               Across :=
                 Clamp_W (Pixel_Type'Min
                            (Sizes.Base,
                             Pixel_Type'Max
                               (0.0, Avail - M.Left - M.Right)));
            end;
         else
            declare
               Room : constant Pixel_Type :=
                 Pixel_Type'Max (0.0, Avail - M.Left - M.Right);
            begin
               Sizes.Preferred.Width := Clamp_W
                 (if It.Decl_W /= Pixel_Type'Last then It.Decl_W
                  elsif Stretches (Items, I, Style) then Room
                  else Pixel_Type'Min (It.Max_C, Pixel_Type'Max (It.Min_C, Room)));
               Across := Sizes.Preferred.Width;
            end;
         end if;
      end Start_Flex_Item;

      --  Item I's sizes from its preferred height H, and what the solver
      --  places it by.
      procedure Finish_Flex_Item
        (F     : in out Flex_State;
         It    : Item_Measure;
         I     : Positive;
         Sizes : in out Flex_Item_Sizes;
         H     : Pixel_Type)
      with No_Inline
      is
         S : Resolved_Style renames It.Style;
      begin
         if F.Is_Row then
            Sizes.Preferred.Height := H;
         else
            Sizes.Base :=
              (if S.Flex_Basis.Kind = Fixed
               then Local_Length_To_Px
                      (S.Flex_Basis.Size, F.Of_H, Local_Font_Size_Px (S))
               else H);
            Sizes.Content_Min := (It.Min_C, H);
            Sizes.Preferred.Height := H;
         end if;
         F.Infos_H.Data (I) := Make_Flex_Child_Info (S, F.Dir, Sizes);
      end Finish_Flex_Item;

      --  Cross size of the lines the items form, gaps included.
      function Lines_Cross
        (F : Flex_State; Items : Item_Measure_Array; Style : Resolved_Style) return Pixel_Type
      is
         Infos    : Flex_Child_Info_Array renames F.Infos_H.Data.all;
         Ranges_H : Heap_Flex_Lines.Holder (1, F.Count);
         Ranges   : Flex_Line_Array renames Ranges_H.Data.all;
         Lines  : Natural;
         Total  : Pixel_Type := 0.0;
      begin
         Form_Flex_Lines
           (Get_Main_Size ((F.Ctx.Container.Width, F.Ctx.Container.Height), F.Dir),
            F.Main_Gap, F.Dir, Style.Flex_Wrap, Infos, Ranges, Lines);
         for L in 1 .. Lines loop
            declare
               Deepest : Pixel_Type := 0.0;
            begin
               for I in Ranges (L).First .. Ranges (L).Last loop
                  Deepest := Pixel_Type'Max
                    (Deepest,
                     Pixel_Type'Max
                       (Infos (I).Min_Cross,
                        Pixel_Type'Min (Infos (I).Max_Cross, Infos (I).Content_Cross))
                     + (if F.Is_Row
                        then Items (I).Margin.Top + Items (I).Margin.Bottom
                        else Items (I).Margin.Left + Items (I).Margin.Right));
               end loop;
               Total := Total + Deepest;
            end;
         end loop;
         return Total + F.Cross_Gap * Pixel_Type (Natural'Max (0, Lines - 1));
      end Lines_Cross;

      --  The container's lines, the items' main sizes given out.
      procedure Start_Flex_Lines
        (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
      with No_Inline
      is
         Infos : Flex_Child_Info_Array renames F.Infos_H.Data.all;
      begin
         F.Ctx := Make_Flex_Context (Style, (F.Left, F.Top, F.Avail, 0.0));
         F.Ctx.Main_Gap  := F.Main_Gap;
         F.Ctx.Cross_Gap := F.Cross_Gap;

         if F.Is_Row then
            F.Ctx.Container.Height :=
              (if F.Fixed_H /= Pixel_Type'Last then F.Fixed_H
               else Pixel_Type'Max (Lines_Cross (F, Items, Style), F.Min_H));
            Compute_Flex_Layout (F.Ctx, Infos);
         else
            if F.Fixed_H /= Pixel_Type'Last then
               F.Ctx.Container.Height := F.Fixed_H;
            else
               for I in 1 .. F.Count loop
                  F.Ctx.Container.Height := F.Ctx.Container.Height
                    + Hypothetical_Main_Size (Infos (I))
                    + Items (I).Margin.Top + Items (I).Margin.Bottom
                    + (if I > 1 then F.Main_Gap else 0.0);
               end loop;
               F.Ctx.Container.Height := Pixel_Type'Max (F.Ctx.Container.Height, F.Min_H);
            end if;
            Compute_Flex_Layout (F.Ctx, Infos);
         end if;
      end Start_Flex_Lines;

      --  Item I's height at the width given out; True when it is not
      --  what the lines were formed by.
      function Reheight (F : in out Flex_State; I : Positive; H : Pixel_Type) return Boolean
      with No_Inline
      is
         Info : Flex_Child_Info renames F.Infos_H.Data (I);
      begin
         if abs (H - Info.Content_Cross) > 0.5 then
            Info.Content_Cross := H;
            return True;
         end if;
         return False;
      end Reheight;

      --  The lines again, from the heights the widths gave.
      procedure Reform_Flex_Lines
        (F : in out Flex_State; Items : Item_Measure_Array; Style : Resolved_Style)
      with No_Inline
      is
      begin
         if F.Fixed_H = Pixel_Type'Last then
            F.Ctx.Container.Height := Pixel_Type'Max (Lines_Cross (F, Items, Style), F.Min_H);
         end if;
         Compute_Flex_Layout (F.Ctx, F.Infos_H.Data.all);
      end Reform_Flex_Lines;

      --  Lay out Parent's children as flex items in the content box the
      --  enclosing block left open: Block_Left .. Block_Right from Y down.
      --  Leaves Y at the bottom of the container's content. What the
      --  container keeps while its items are laid out is on the heap.
      procedure Layout_Flex_Container
        (Parent  : Node;
         Style   : Resolved_Style;
         Link    : String)
      is
         Sources : constant Item_Source_Vectors.Vector :=
           Item_Sources (Parent, Style);
         F : Flex_State_Access := new Flex_State (Natural (Sources.Length));
      begin
         Start_Flex (F.all, Style);
         Enqueue_Sourced_Absolutes (Parent, Style, Link);
         Flush_Pending_Margin;
         Place_Markers_At_Top;
         F.Top := Y;

         if F.Count = 0 then
            Y := F.Top + F.Of_H;
            Free (F);
            return;
         end if;

         declare
            Items : constant Item_Measure_Array :=
              Measure_Items (Parent, Style, Sources, F.Pct_Base, F.Of_H);
         begin
            if Flow.Sizing /= Normal_Sizing then
               Measure_Flex_Extent (F.all, Items, Style);
               Y := F.Top + F.Of_H;
               Free (F);
               return;
            end if;

            for I in 1 .. F.Count loop
               declare
                  Sizes  : Flex_Item_Sizes;
                  Across : Pixel_Type;
               begin
                  Start_Flex_Item (F.all, Items, I, Style, Sizes, Across);
                  Know_Item (Sources.Element (I), Items (I).Style);
                  Finish_Flex_Item
                    (F.all, Items (I), I, Sizes,
                     (if Items (I).Decl_H /= Pixel_Type'Last then Items (I).Decl_H
                      else Height_At (Parent, Sources.Element (I), Style,
                                      Items (I).Flow_Margin, F.Pct_Base, Across)));
                  Item_Style_For := 0;
               end;
            end loop;

            Start_Flex_Lines (F.all, Items, Style);

            --  Heights depend on the widths just given out.
            if F.Is_Row then
               declare
                  Changed : Boolean := False;
               begin
                  for I in 1 .. F.Count loop
                     if Items (I).Decl_H = Pixel_Type'Last then
                        Know_Item (Sources.Element (I), Items (I).Style);
                        if Reheight
                          (F.all, I,
                           Height_At (Parent, Sources.Element (I), Style, Items (I).Flow_Margin,
                                      F.Pct_Base, F.Infos_H.Data (I).Computed_Main))
                        then
                           Changed := True;
                        end if;
                        Item_Style_For := 0;
                     end if;
                  end loop;
                  if Changed then
                     Reform_Flex_Lines (F.all, Items, Style);
                  end if;
               end;
            end if;

            Place_Items
              (Parent, Style, Link, Sources, Items,
               Flex_To_Rectangles (F.Ctx, F.Infos_H.Data.all), F.Pct_Base);

            Y := F.Top + F.Ctx.Container.Height;
         end;

         X := Line_Start;
         Pending_Space := False;
         Set_Pending (0.0);
         Free (F);
      exception
         when others =>
            Free (F);
            raise;
      end Layout_Flex_Container;

      function Across (M : Edge_Pixels) return Pixel_Type is (M.Left + M.Right);
      function Down (M : Edge_Pixels) return Pixel_Type is (M.Top + M.Bottom);

      --  A grid item's percentage sizes are of its cell, which the
      --  tracks are still being sized from: none, until it has one.
      function Is_Pct (S : Size_Value) return Boolean is
        (S.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (S.Size));
      function Before_Cell (S : Size_Value; Declared : Pixel_Type)
        return Pixel_Type is
        (if Is_Pct (S) then Pixel_Type'Last else Declared);

      --  A grid's tracks and its items' places on them, from what its
      --  items need across.
      procedure Size_Grid
        (G     : in out Grid_State;
         Items : Item_Measure_Array;
         Style : Resolved_Style)
      with No_Inline
      is
         Count    : constant Positive := G.Count;
         Avail    : constant Pixel_Type := G.Avail;
         Pct_Base : constant Pixel_Type := G.Pct_Base;
         Of_H     : constant Pixel_Type := G.Of_H;
         Kids     : Grid_Child_Info_Array renames G.Kids_H.Data.all;
         --  Its columns and declared rows within the view's limits.
         function Bounded (C : Grid_Layout_Context) return Grid_Layout_Context is
           ((C with delta Columns       => Natural'Min (C.Columns, Max_Grid_Columns),
                          Explicit_Rows => Natural'Min (C.Explicit_Rows, Max_Grid_Row_Line)));
         Row_Spans : Natural := 0;
      begin
         G.Ctx := Bounded (Make_Grid_Context (Style, (G.Left, G.Top, Pct_Base, Of_H)));
         G.Cols := new Layout_Util.Pixel_Array (1 .. Natural'Max (1, G.Ctx.Columns));
         G.Bottom_Edge := G.Top;
         declare
            Ctx  : Grid_Layout_Context renames G.Ctx;
            Cols : Layout_Util.Pixel_Array renames G.Cols.all;
         begin
            Ctx.Column_Gap := Gap_Px (Style.Gap, False, Pct_Base, Style);
            Ctx.Row_Gap    := Gap_Px (Style.Gap, True, Of_H, Style);
            --  Rows fit their content. Columns take their items' content
            --  widths only while the container is being measured; laid out
            --  for real, they share the width and content wraps.
            Ctx.Use_Preferred_Floor_X := Flow.Sizing /= Normal_Sizing;
            Ctx.Use_Preferred_Floor_Y := True;
            --  Track lengths at the view's scale: px scaled as every other
            --  length is, em and rem of the view's own fonts, which are
            --  scaled already and so become renderer pixels.
            for T in 1 .. Ctx.Column_Tracks.Count loop
               declare
                  Track : Grid_Track_Spec renames Ctx.Column_Tracks.Tracks (T);
                  Scale : constant Float := Float (Pixel_Type'Max (0.01, Self.Content_Scale));
               begin
                  case Track.Kind is
                     when Track_Px | Track_Fit_Px =>
                        Track.Value := Track.Value * Scale;
                     when Track_Em =>
                        Track := (Track_Pix, Track.Value * Float (Local_Font_Size_Px (Style)));
                     when Track_Fit_Em =>
                        Track := (Track_Fit_Pix, Track.Value * Float (Local_Font_Size_Px (Style)));
                     when Track_Rem =>
                        Track := (Track_Pix, Track.Value * Float (Root_Font_Px));
                     when Track_Fit_Rem =>
                        Track := (Track_Fit_Pix, Track.Value * Float (Root_Font_Px));
                     when Track_Auto | Track_Fr | Track_Pix | Track_Fit_Pix
                        | Track_Min_Content =>
                        null;
                  end case;
               end;
            end loop;

            --  The row spans the grid's items take so far.
            Row_Spans := 0;
            for I in 1 .. Count loop
               declare
                  It     : Item_Measure renames Items (I);
                  S      : Resolved_Style renames It.Style;
                  Decl_W : constant Pixel_Type := Before_Cell (S.Width, It.Decl_W);
                  Max_W  : constant Pixel_Type :=
                    Before_Cell (S.Max_Width, Declared_Px (S.Max_Width, Pct_Base, S));
                  Min_W  : constant Pixel_Type :=
                    Pixel_Type'Min
                      (Max_W,
                       Automatic_Minimum
                         (Minimum_Declared => S.Min_Width.Kind = Fixed
                                              and then not Is_Pct (S.Min_Width),
                          Declared_Size    => Decl_W,
                          Overflow         => S.Overflow_X,
                          Demand           => Minimum_Px (S.Min_Width, 0.0, S),
                          Content_Min      => It.Min_C));
                  Pref_W : constant Pixel_Type :=
                    Pixel_Type'Max
                      (Min_W,
                       Pixel_Type'Min
                         (Max_W,
                          (if Decl_W /= Pixel_Type'Last then Decl_W
                           elsif Flow.Sizing = Min_Content_Sizing then Min_W
                           elsif Flow.Sizing = Max_Content_Sizing then It.Max_C
                           else Pixel_Type'Min
                                  (It.Max_C,
                                   Pixel_Type'Max (Min_W, Avail - Across (It.Margin))))));
                  --  Measured for its max-content width, a flexible
                  --  column holds its widest content.
                  Floor_W : constant Pixel_Type :=
                    (if Flow.Sizing = Max_Content_Sizing then Pref_W else Min_W);
               begin
                  Kids (I) := Make_Grid_Child_Info
                    (Ctx, S,
                     Preferred => (Pref_W + Across (It.Margin),
                                   (if It.Decl_H /= Pixel_Type'Last
                                    then It.Decl_H + Down (It.Margin) else 0.0)),
                     Minimum   => (Floor_W + Across (It.Margin),
                                   Minimum_Px (S.Min_Height, Of_H, S) + Down (It.Margin)));
                  Kids (I).Grid_Row := Natural'Min (Kids (I).Grid_Row, Max_Grid_Row_Line);
                  Kids (I).Grid_Row_Span := Natural'Min (Kids (I).Grid_Row_Span, Max_Grid_Row_Line);
                  --  The rows past its first an item spans are charged to
                  --  the grid's budget; past it, the item spans one.
                  if Natural'Max (1, Kids (I).Grid_Row_Span) - 1 > Max_Grid_Row_Spans - Row_Spans then
                     Kids (I).Grid_Row_Span := 1;
                  end if;
                  Row_Spans := Row_Spans + (Natural'Max (1, Kids (I).Grid_Row_Span) - 1);
               end;
            end loop;

            Compute_Grid_Layout (Ctx, Kids, Cols);
         end;
      end Size_Grid;

      --  Measured, each column holds its own content; flexible
      --  columns then grow to one shared fraction, as wide as the
      --  widest of them needs per fr, which is what they get when
      --  the container is laid out at the width reported here.
      procedure Measure_Grid_Extent (G : Grid_State) with No_Inline is
         Ctx      : Grid_Layout_Context renames G.Ctx;
         Cols     : Layout_Util.Pixel_Array renames G.Cols.all;
         Listed   : constant Boolean := Ctx.Column_Tracks.Count = Cols'Length;
         Fraction : Pixel_Type := 0.0;
         Wide     : Pixel_Type :=
           Ctx.Column_Gap * Pixel_Type (Cols'Length - 1);

         function Fr (C : Positive) return Pixel_Type is
           (if not Listed then 1.0
            elsif Ctx.Column_Tracks.Tracks (C).Kind = Track_Fr
            then Pixel_Type (Ctx.Column_Tracks.Tracks (C).Value)
            else 0.0);
      begin
         for C in Cols'Range loop
            if Fr (C) > 0.0 then
               Fraction := Pixel_Type'Max (Fraction, Cols (C) / Fr (C));
            end if;
         end loop;
         for C in Cols'Range loop
            Wide := Wide
              + (if Fr (C) > 0.0
                 then Pixel_Type'Max (Cols (C), Fraction * Fr (C))
                 else Cols (C));
         end loop;
         Flow.Extent :=
           Pixel_Type'Max (Flow.Extent, G.Left + Wide + Flow.Right_Inset);
      end Measure_Grid_Extent;

      --  Item I's border-box width in its cell.
      procedure Size_Grid_Box (G : in out Grid_State; It : Item_Measure; I : Positive)
      with No_Inline
      is
         S    : Resolved_Style renames It.Style;
         Cell : constant Pixel_Type := G.Kids_H.Data (I).Computed_Width;
      begin
         G.Box_W_H.Data (I) := Pixel_Type'Max
           (Minimum_Px (S.Min_Width, Cell, S),
            Pixel_Type'Min
              (Declared_Px (S.Max_Width, Cell, S),
               (if Declared_Px (S.Width, Cell, S) /= Pixel_Type'Last
                then Declared_Px (S.Width, Cell, S)
                else Pixel_Type'Max (0.0, Cell - Across (It.Margin)))));
      end Size_Grid_Box;

      --  The rows from the heights its items need, and each item's box.
      procedure Place_Grid_Boxes (G : in out Grid_State; Items : Item_Measure_Array)
      with No_Inline
      is
         Kids  : Grid_Child_Info_Array renames G.Kids_H.Data.all;
         Box_W : Layout_Util.Pixel_Array renames G.Box_W_H.Data.all;
         Boxes : Rectangle_Array renames G.Boxes_H.Data.all;
         Of_H  : constant Pixel_Type := G.Of_H;
      begin
         Compute_Grid_Layout (G.Ctx, Kids);

         declare
            Cells : constant Rectangle_Array := Grid_To_Rectangles (Kids);
         begin
            for I in 1 .. G.Count loop
               declare
                  It : Item_Measure renames Items (I);
                  S  : Resolved_Style renames It.Style;
                  M  : Edge_Pixels renames It.Margin;
               begin
                  Boxes (I) :=
                    --  At its cell's start: the right in rtl.
                    (X      =>
                       (if G.Ctx.Inline_Direction = Dir_RTL
                        then Cells (I).X + Cells (I).Width - M.Right - Box_W (I)
                        else Cells (I).X + M.Left),
                     Y      => Cells (I).Y + M.Top,
                     Width  => Box_W (I),
                     Height =>
                       (if It.Decl_H /= Pixel_Type'Last then It.Decl_H
                        else Pixel_Type'Max
                               (Minimum_Px (S.Min_Height, Of_H, S),
                                Pixel_Type'Min
                                  (Declared_Px (S.Max_Height, Of_H, S),
                                   Pixel_Type'Max (0.0, Cells (I).Height - Down (M))))));
                  G.Bottom_Edge := Pixel_Type'Max
                    (G.Bottom_Edge, Cells (I).Y + Cells (I).Height);
               end;
            end loop;
         end;
      end Place_Grid_Boxes;

      --  Lay out Parent's children as grid items, as Layout_Flex_Container
      --  does for flex items. What the grid keeps while its items are
      --  laid out is on the heap.
      procedure Layout_Grid_Container
        (Parent  : Node;
         Style   : Resolved_Style;
         Link    : String)
      is
         Left    : constant Pixel_Type := Block_Left;
         Avail   : constant Pixel_Type := Block_Width;
         Pct_Base : constant Pixel_Type :=
           (if Flow.Sizing = Normal_Sizing then Avail else 0.0);
         Sources : constant Item_Source_Vectors.Vector :=
           Item_Sources (Parent, Style);
         Count   : constant Natural := Natural (Sources.Length);

         Fixed_H : constant Pixel_Type := Fixed_Content_Height;
         Of_H : constant Pixel_Type :=
           (if Fixed_H = Pixel_Type'Last then 0.0 else Fixed_H);
         Top     : Pixel_Type;
         G       : Grid_State_Access;
      begin
         Enqueue_Sourced_Absolutes (Parent, Style, Link);
         Flush_Pending_Margin;
         Place_Markers_At_Top;
         Top := Y;

         if Count = 0 then
            Y := Top + Of_H;
            return;
         end if;

         declare
            Items : constant Item_Measure_Array :=
              Measure_Items (Parent, Style, Sources, Pct_Base, Of_H);
         begin
            G := new Grid_State (Count);
            G.Left := Left;
            G.Avail := Avail;
            G.Pct_Base := Pct_Base;
            G.Of_H := Of_H;
            G.Top := Top;
            Size_Grid (G.all, Items, Style);

            if Flow.Sizing /= Normal_Sizing then
               Measure_Grid_Extent (G.all);
               Y := Top + Of_H;
               Release (G);
               return;
            end if;

            --  Rows grow to what each item needs at its column's width.
            for I in 1 .. Count loop
               Size_Grid_Box (G.all, Items (I), I);
               if Items (I).Decl_H = Pixel_Type'Last then
                  Know_Item (Sources.Element (I), Items (I).Style);
                  G.Kids_H.Data (I).Pref_Height :=
                    Height_At (Parent, Sources.Element (I), Style, Items (I).Flow_Margin,
                               Pct_Base, G.Box_W_H.Data (I))
                    + Down (Items (I).Margin);
                  Item_Style_For := 0;
               end if;
            end loop;

            Place_Grid_Boxes (G.all, Items);
            Place_Items (Parent, Style, Link, Sources, Items, G.Boxes_H.Data.all, Pct_Base);

            Y := (if Fixed_H /= Pixel_Type'Last then Top + Fixed_H else G.Bottom_Edge);
            Release (G);
         end;

         X := Line_Start;
         Pending_Space := False;
         Set_Pending (0.0);
      exception
         when others =>
            Release (G);
            raise;
      end Layout_Grid_Container;

      --  A table's cellspacing, captions, and rows in document order, in
      --  or out of a group; then its cells on the grid, each taking the
      --  first column its row has free and holding the rows and columns
      --  it spans; then the sizes it is laid out by.
      procedure Collect_Table
        (T      : in out Table_State;
         Parent : Node;
         Style  : Resolved_Style)
      with No_Inline
      is
         --  The grid within the Max_Table_* limits.
         Max_Span       : constant := Max_Table_Span;
         Max_Columns    : constant := Max_Table_Columns;
         Max_Grid_Cells : constant := Max_Table_Cells;

         Rows     : Row_Lists.Capped_Vector renames T.Rows;
         Cells    : Table_Cell_Vectors.Vector renames T.Cells;
         Captions : Node_Index_Vectors.Vector renames T.Captions;

         function Span_Attribute (Element : Positive; Name : String) return Integer is
            Found : Boolean;
            Text  : constant String :=
              Find_Attribute (To_String (Self.Nodes (Element).Attrs.Raw_Attrs), Name, Found);
            V     : Integer := 1;
         begin
            if not Found or else not Parse_Integer (Trimmed (Text), V) then
               return 1;
            end if;
            return Integer'Max (0, Integer'Min (V, Max_Span));
         end Span_Attribute;

         procedure Add_Row (Element : Positive; Group_Style : Resolved_Style) is
            S : constant Resolved_Style := Element_Style (Element, Group_Style);
         begin
            if S.Display /= Display_None then
               if not Rows.Append (Row_Record'(Element => Element, Style => S)) then
                  null;  --  Past Max_Table_Rows: not laid out.
               end if;
            end if;
         end Add_Row;

         procedure Add_Rows (Group : Node; Group_Style : Resolved_Style) is
         begin
            for Idx of Group.Children loop
               if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
                 and then To_String (Self.Nodes (Idx).Tag_Name) = "tr"
               then
                  Add_Row (Idx, Group_Style);
               end if;
            end loop;
         end Add_Rows;
      begin
         declare
            V : Integer;
            Found : Boolean;
            Text : constant String :=
              Find_Attribute
                (To_String (Parent.Attrs.Raw_Attrs), "cellspacing", Found);
         begin
            if Found and then Parse_Integer (Trimmed (Text), V) and then V > 0 then
               T.Spacing := Pixel_Type (V) * Pixel_Type'Max (0.01, Self.Content_Scale);
            end if;
         end;

         --  Captions, and rows in document order, in or out of a group.
         for Idx of Parent.Children loop
            if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node then
               declare
                  Tag : constant String := To_String (Self.Nodes (Idx).Tag_Name);
               begin
                  if Tag = "caption" then
                     if Element_Style (Idx, Style).Display /= Display_None then
                        Captions.Append (Idx);
                     end if;
                  elsif Tag = "tr" then
                     Add_Row (Idx, Style);
                  elsif Tag = "thead" or else Tag = "tbody" or else Tag = "tfoot" then
                     declare
                        G : constant Resolved_Style := Element_Style (Idx, Style);
                     begin
                        if G.Display /= Display_None then
                           Add_Rows (Self.Nodes.Element (Idx), G);
                        end if;
                     end;
                  end if;
               end;
            end if;
         end loop;

         --  Cells on the grid: each takes the first column its row has
         --  free, and holds the rows and columns it spans.
         declare
            Row_Count : constant Natural := Rows.Length;
            type Bool_Grid is array (Positive range <>, Positive range <>) of Boolean;
            Max_Cols  : Natural := 0;
         begin
            --  Columns can be no more than the widest row's spans.
            for R of Rows.Contents loop
               declare
                  Row_Node : constant Node := Self.Nodes (R.Element);
                  Total    : Natural := 0;
               begin
                  for Idx of Row_Node.Children loop
                     if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
                       and then To_String (Self.Nodes (Idx).Tag_Name) in "td" | "th"
                     then
                        Total := Total + Integer'Max (1, Span_Attribute (Idx, "colspan"));
                     end if;
                  end loop;
                  Max_Cols := Natural'Max (Max_Cols, Total);
               end;
            end loop;
            --  A rowspan can push a row's cells past its own count.
            Max_Cols := Natural'Min (Max_Columns, Max_Cols + Natural'Min (Max_Rowspan_Columns, Row_Count));
            Max_Cols := Natural'Min (Max_Cols, Max_Grid_Cells / Natural'Max (1, Row_Count));

            declare
               type Bool_Grid_Access is access Bool_Grid;
               procedure Free is new Ada.Unchecked_Deallocation (Bool_Grid, Bool_Grid_Access);
               Grid : Bool_Grid_Access :=
                 new Bool_Grid'(1 .. Natural'Max (1, Row_Count) =>
                                  [1 .. Natural'Max (1, Max_Cols) => False]);
               Taken : Bool_Grid renames Grid.all;

               --  Columns From .. From + Span - 1 of row Row are free.
               function Free_At (Row, From, Span : Positive) return Boolean is
                 (From + Span - 1 <= Max_Cols
                  and then (for all K in From .. From + Span - 1 => not Taken (Row, K)));
            begin
               for RI in 1 .. Row_Count loop
                  declare
                     R   : constant Row_Record := Rows (RI);
                     Row_Node : constant Node := Self.Nodes (R.Element);
                     Col : Positive := 1;
                  begin
                     for Idx of Row_Node.Children loop
                        if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
                          and then To_String (Self.Nodes (Idx).Tag_Name) in "td" | "th"
                        then
                           declare
                              S  : constant Resolved_Style := Element_Style (Idx, R.Style);
                              CS : Positive :=
                                Positive'Max (1, Span_Attribute (Idx, "colspan"));
                              RS_Attr : constant Integer := Span_Attribute (Idx, "rowspan");
                              RS : constant Positive :=
                                Positive'Min
                                  (Row_Count - RI + 1,
                                   (if RS_Attr = 0 then Row_Count - RI + 1
                                    else Positive'Max (1, RS_Attr)));
                           begin
                              while Col <= Max_Cols and then not Free_At (RI, Col, 1) loop
                                 Col := Col + 1;
                              end loop;
                              --  A span runs to the first column taken or
                              --  the last there is.
                              if Col <= Max_Cols then
                                 declare
                                    Fits : Positive := 1;
                                 begin
                                    while Fits < CS and then Free_At (RI, Col + Fits, 1) loop
                                       Fits := Fits + 1;
                                    end loop;
                                    CS := Fits;
                                 end;
                              end if;
                              if S.Display /= Display_None and then Col + CS - 1 <= Max_Cols then
                                 for RR in RI .. RI + RS - 1 loop
                                    for CC in Col .. Col + CS - 1 loop
                                       Taken (RR, CC) := True;
                                    end loop;
                                 end loop;
                                 Cells.Append
                                   (Table_Cell'
                                      (Element     => Idx,
                                       Row_Element => R.Element,
                                       Row_Style   => R.Style,
                                       Style       => S,
                                       Row         => RI,
                                       Col         => Col,
                                       Row_Span    => RS,
                                       Col_Span    => CS,
                                       others      => <>));
                                 Col := Col + CS;
                              end if;
                           end;
                        end if;
                     end loop;
                  end;
               end loop;
               Free (Grid);
            exception
               when others =>
                  Free (Grid);
                  raise;
            end;
         end;

         T.Row_Count := Rows.Length;
         for C of Cells loop
            T.Col_Count := Natural'Max (T.Col_Count, C.Col + C.Col_Span - 1);
         end loop;
         T.Sizes := new Table_Sizes
           (Cols => Natural'Max (1, T.Col_Count), Rows => Natural'Max (1, T.Row_Count));
         T.Top := Y;
      end Collect_Table;

      --  What a spanning cell needs beyond its columns, spread evenly
      --  over them.
      procedure Widen
        (Cols : in out Layout_Util.Pixel_Array; Spacing : Pixel_Type;
         C    : Table_Cell; Need : Pixel_Type)
      is
         Have : Pixel_Type := Spacing * Pixel_Type (C.Col_Span - 1);
      begin
         for K in C.Col .. C.Col + C.Col_Span - 1 loop
            Have := Have + Cols (K);
         end loop;
         if Need > Have then
            for K in C.Col .. C.Col + C.Col_Span - 1 loop
               Cols (K) := Cols (K) + (Need - Have) / Pixel_Type (C.Col_Span);
            end loop;
         end if;
      end Widen;

      --  A cell's width across its columns and the spacing between them.
      --  Where cell C's box starts: at its first column, or in rtl at
      --  its last, the leftmost it spans.
      function Cell_X (T : Table_State; C : Table_Cell) return Pixel_Type is
        (T.Sizes.Col_X.Data (if T.RTL then C.Col + C.Col_Span - 1 else C.Col));

      function Span_Width (T : Table_State; C : Table_Cell) return Pixel_Type is
         Col_W : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
         W     : Pixel_Type := T.Spacing * Pixel_Type (C.Col_Span - 1);
      begin
         for K in C.Col .. C.Col + C.Col_Span - 1 loop
            W := W + Col_W (K);
         end loop;
         return W;
      end Span_Width;

      --  A cell's declared width, once its content's widths are known:
      --  a length is a minimum too; a percentage of the table only what
      --  the column would have, which the other columns' minimums come
      --  out of.
      procedure Declare_Cell_Width (T : in out Table_State; CI : Positive) with No_Inline is
         C        : Table_Cell renames T.Cells (CI);
         Declared : Flag_Array renames T.Sizes.Declared.Data.all;
         Pct_Col  : Flag_Array renames T.Sizes.Pct_Col.Data.all;
         Decl     : constant Pixel_Type := Declared_Px (C.Style.Width, T.Pct_Base, C.Style);
      begin
         if Decl /= Pixel_Type'Last then
            if not (C.Style.Width.Kind = Fixed
                    and then Adi.CSS_Calc.Has_Percent (C.Style.Width.Size))
            then
               C.Min_W := Pixel_Type'Max (C.Min_W, Pixel_Type'Min (Decl, C.Max_W));
            end if;
            C.Max_W := Pixel_Type'Max (C.Min_W, Decl);
            if C.Col_Span = 1 then
               Declared (C.Col) := True;
               Pct_Col (C.Col) := Pct_Col (C.Col)
                 or else (C.Style.Width.Kind = Fixed
                          and then Adi.CSS_Calc.Has_Percent (C.Style.Width.Size));
            end if;
         end if;
      end Declare_Cell_Width;

      --  The columns' widths from their cells' widths: those of single
      --  cells first, then what spans add; and the table's width, as wide
      --  as the box when laid out for real, else as its content allows
      --  within it.
      procedure Share_Columns (T : in out Table_State) with No_Inline is
         Col_Count : constant Natural := T.Col_Count;
         Spacing   : constant Pixel_Type := T.Spacing;
         Col_Min   : Layout_Util.Pixel_Array renames T.Sizes.Col_Min.Data.all;
         Col_Max   : Layout_Util.Pixel_Array renames T.Sizes.Col_Max.Data.all;
         Col_W     : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
         Declared  : Flag_Array renames T.Sizes.Declared.Data.all;
         Pct_Col   : Flag_Array renames T.Sizes.Pct_Col.Data.all;
         Sum_Min, Sum_Max : Pixel_Type := 0.0;
      begin
         for Pass in 1 .. 2 loop
            for C of T.Cells loop
               if (Pass = 1) = (C.Col_Span = 1) then
                  Widen (Col_Min, Spacing, C, C.Min_W);
                  Widen (Col_Max, Spacing, C, C.Max_W);
               end if;
            end loop;
         end loop;

         for K in 1 .. Col_Count loop
            Col_Max (K) := Pixel_Type'Max (Col_Max (K), Col_Min (K));
            Sum_Min := Sum_Min + Col_Min (K);
            Sum_Max := Sum_Max + Col_Max (K);
         end loop;

         declare
            Gaps  : constant Pixel_Type := Spacing * Pixel_Type (Col_Count + 1);
            Space : Pixel_Type;
         begin
            T.Used_W :=
              (if T.Measuring
               then Pixel_Type'Max (Sum_Min + Gaps, Pixel_Type'Min (T.Avail, Sum_Max + Gaps))
               else Pixel_Type'Max (Sum_Min + Gaps, T.Avail));
            Space := T.Used_W - Gaps;
            declare
               --  What the columns that take the room left over want.
               All_Declared : constant Boolean :=
                 (for all K in 1 .. Col_Count => Declared (K));
               Grow_Max : Pixel_Type := 0.0;
               Grow_N   : Natural := 0;
            begin
               for K in 1 .. Col_Count loop
                  if All_Declared or else not Declared (K) then
                     Grow_Max := Grow_Max + Col_Max (K);
                     Grow_N := Grow_N + 1;
                  end if;
               end loop;
               if Space >= Sum_Max then
                  for K in 1 .. Col_Count loop
                     Col_W (K) :=
                       (if not All_Declared and then Declared (K) then Col_Max (K)
                        elsif Grow_Max > 0.0
                        then Col_Max (K) + (Space - Sum_Max) * Col_Max (K) / Grow_Max
                        else Col_Max (K) + (Space - Sum_Max) / Pixel_Type (Grow_N));
                  end loop;
               else
                  --  Each column from its minimum toward what it
                  --  wants, as far as the room goes: those of a
                  --  declared length first, then those of a
                  --  percentage, then the rest, each group sharing
                  --  by what it still wants.
                  declare
                     Left_Over : Pixel_Type := Space - Sum_Min;

                     function In_Phase (K : Positive; Phase : Positive) return Boolean is
                       (case Phase is
                           when 1      => Declared (K) and then not Pct_Col (K),
                           when 2      => Pct_Col (K),
                           when others => not Declared (K));
                  begin
                     for K in 1 .. Col_Count loop
                        Col_W (K) := Col_Min (K);
                     end loop;
                     for Phase in 1 .. 3 loop
                        declare
                           Want : Pixel_Type := 0.0;
                        begin
                           for K in 1 .. Col_Count loop
                              if In_Phase (K, Phase) then
                                 Want := Want + (Col_Max (K) - Col_W (K));
                              end if;
                           end loop;
                           if Want > 0.0 and then Left_Over > 0.0 then
                              declare
                                 Share : constant Pixel_Type :=
                                   Pixel_Type'Min (1.0, Left_Over / Want);
                              begin
                                 for K in 1 .. Col_Count loop
                                    if In_Phase (K, Phase) then
                                       Col_W (K) := Col_W (K) + (Col_Max (K) - Col_W (K)) * Share;
                                    end if;
                                 end loop;
                                 Left_Over := Left_Over - Pixel_Type'Min (Left_Over, Want);
                              end;
                           end if;
                        end;
                     end loop;
                  end;
               end if;
            end;
         end;
      end Share_Columns;

      --  The rows' declared heights, and where the columns start.
      procedure Start_Rows (T : in out Table_State) with No_Inline is
         Col_W : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
         Col_X : Layout_Util.Pixel_Array renames T.Sizes.Col_X.Data.all;
         Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
      begin
         if T.RTL and then T.Col_Count > 0 then
            Col_X (1) := T.Left + T.Used_W - T.Spacing - Col_W (1);
            for K in 2 .. T.Col_Count loop
               Col_X (K) := Col_X (K - 1) - T.Spacing - Col_W (K);
            end loop;
         else
            Col_X (1) := T.Left + T.Spacing;
            for K in 2 .. T.Col_Count loop
               Col_X (K) := Col_X (K - 1) + Col_W (K - 1) + T.Spacing;
            end loop;
         end if;

         --  Rows as tall as their cells, a declared row height at
         --  least; a spanning cell grows its last row.
         for RI in 1 .. T.Row_Count loop
            declare
               D : constant Pixel_Type :=
                 Declared_Px (T.Rows (RI).Style.Height, 0.0, T.Rows (RI).Style);
            begin
               if D /= Pixel_Type'Last then
                  Row_H (RI) := D;
               end if;
            end;
         end loop;
      end Start_Rows;

      --  A cell's rows grown to what it needs, its content's height or a
      --  declared height.
      procedure Fit_Cell_Rows (T : in out Table_State; CI : Positive) with No_Inline is
         C    : Table_Cell renames T.Cells (CI);
         Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
         Decl : constant Pixel_Type := Declared_Px (C.Style.Height, 0.0, C.Style);
         Have : Pixel_Type := T.Spacing * Pixel_Type (C.Row_Span - 1);
         Last : constant Positive := C.Row + C.Row_Span - 1;
      begin
         for RR in C.Row .. Last loop
            Have := Have + Row_H (RR);
         end loop;
         declare
            Need : constant Pixel_Type :=
              Pixel_Type'Max
                (C.Content_H, (if Decl = Pixel_Type'Last then 0.0 else Decl));
         begin
            if Need > Have then
               Row_H (Last) := Row_H (Last) + Need - Have;
            end if;
         end;
      end Fit_Cell_Rows;

      --  Where the rows start, and the backgrounds of those that draw
      --  one, beneath their cells.
      procedure Place_Rows (T : in out Table_State) with No_Inline is
         Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
         Row_Y : Layout_Util.Pixel_Array renames T.Sizes.Row_Y.Data.all;
      begin
         Row_Y (1) := T.Top + T.Spacing;
         for RI in 2 .. T.Row_Count loop
            Row_Y (RI) := Row_Y (RI - 1) + Row_H (RI - 1) + T.Spacing;
         end loop;

         for RI in 1 .. T.Row_Count loop
            declare
               S : constant Resolved_Style := T.Rows (RI).Style;
            begin
               if S.Background_Color /= Default_Background
                 or else S.Background_Image /= Default_Background_Image
               then
                  declare
                     It : Item :=
                       Make_Panel
                         (Any_Part,
                          (T.Left + T.Spacing, Row_Y (RI),
                           Pixel_Type'Max (0.0, T.Used_W - 2.0 * T.Spacing), Row_H (RI)),
                          0);
                  begin
                     It.Has_Style_Override := True;
                     It.Style_Override := Intern (Panel_Style (S, Zero_Edges));
                     Result.Items.Append (It);
                  end;
               end if;
            end;
         end loop;
      end Place_Rows;

      --  A cell laid out: its own panel, the first thing it added, fills
      --  its rows; what it holds moves down by its vertical-align.
      procedure Stretch_Cell
        (T         : Table_State;
         C         : Table_Cell;
         Mark      : Natural;
         Link_Mark : Natural)
      with No_Inline
      is
         Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
         Row_Y : Layout_Util.Pixel_Array renames T.Sizes.Row_Y.Data.all;
         Last : constant Positive := C.Row + C.Row_Span - 1;
         H    : constant Pixel_Type :=
           Row_Y (Last) + Row_H (Last) - Row_Y (C.Row);
         W    : constant Pixel_Type := Span_Width (T, C);
         Off  : constant Pixel_Type :=
           (case C.Style.Vertical_Align is
               when VA_Middle => (H - C.Content_H) / 2.0,
               when VA_Bottom | VA_Text_Bottom => H - C.Content_H,
               when others => 0.0);
         Down : constant Pixel_Type := Pixel_Type'Max (0.0, Off);
      begin
         if Natural (Result.Items.Length) > Mark then
            Result.Items.Reference (Mark + 1).Geometry :=
              (Cell_X (T, C), Row_Y (C.Row), W, H);
            for K in Mark + 2 .. Natural (Result.Items.Length) loop
               Result.Items.Reference (K).Geometry.Y :=
                 Result.Items (K).Geometry.Y + Down;
            end loop;
            for K in Link_Mark + 1 .. Natural (Result.Links.Length) loop
               Result.Links.Reference (K).Geometry.Y :=
                 Result.Links (K).Geometry.Y + Down;
            end loop;
         end if;
      end Stretch_Cell;

      --  The source of item an element is.
      function Element_Source (Element : Positive) return Item_Source is
        ((Element => Element, First => 1, Last => 1, others => <>));

      --  The margins of a caption, of style S, in a table Used_W wide.
      function Caption_Margins (Idx : Positive; Style : Resolved_Style; Used_W : Pixel_Type)
        return Edge_Pixels
      with No_Inline
      is
         S : constant Resolved_Style := Element_Style (Idx, Style);
      begin
         return Resolve_Margin_Edges (S.Margin, S, Used_W);
      end Caption_Margins;

      --  What each cell needs across.
      procedure Measure_Table_Cells (T : in out Table_State; Parent : Node) with No_Inline is
      begin
         for CI in 1 .. Natural (T.Cells.Length) loop
            Content_Widths
              (Parent, Element_Source (T.Cells (CI).Element), T.Cells (CI).Row_Style,
               Zero_Edges, T.Pct_Base, T.Cells (CI).Min_W, T.Cells (CI).Max_W);
            Declare_Cell_Width (T, CI);
         end loop;
      end Measure_Table_Cells;

      --  The captions: none narrower than its content can be; then each
      --  above the rows, with its margins.
      procedure Lay_Out_Captions
        (T : in out Table_State; Parent : Node; Style : Resolved_Style; Link : String)
      with No_Inline
      is
      begin
         for Idx of T.Captions loop
            declare
               Min_C, Max_C : Pixel_Type;
            begin
               Content_Widths
                 (Parent, Element_Source (Idx), Style, Zero_Edges,
                  T.Pct_Base, Min_C, Max_C);
               T.Used_W := Pixel_Type'Max (T.Used_W, Min_C);
            end;
         end loop;

         Flow.Extent := Pixel_Type'Max (Flow.Extent, T.Left + T.Used_W + Flow.Right_Inset);

         for Idx of T.Captions loop
            declare
               M : constant Edge_Pixels := Caption_Margins (Idx, Style, T.Used_W);
               Bottom, Extent : Pixel_Type;
            begin
               Lay_Out_Item
                 (Parent, Element_Source (Idx), Style, Link,
                  (T.Left + M.Left, T.Top + M.Top,
                   Pixel_Type'Max (0.0, T.Used_W - M.Left - M.Right), 0.0),
                  M, T.Pct_Base, Flow.Sizing, Bottom, Extent);
               T.Top := Bottom + M.Bottom;
            end;
         end loop;
      end Lay_Out_Captions;

      --  Rows as tall as their cells: single-row cells first, then those
      --  spanning rows, measured at the widths now known.
      procedure Fit_Table_Rows (T : in out Table_State; Parent : Node) with No_Inline is
      begin
         for Pass in 1 .. 2 loop
            for CI in 1 .. Natural (T.Cells.Length) loop
               if (Pass = 1) = (T.Cells (CI).Row_Span = 1) then
                  if Pass = 1 then
                     T.Cells (CI).Content_H :=
                       Height_At (Parent, Element_Source (T.Cells (CI).Element),
                                  T.Cells (CI).Row_Style, Zero_Edges, T.Pct_Base,
                                  Span_Width (T, T.Cells (CI)));
                  end if;
                  Fit_Cell_Rows (T, CI);
               end if;
            end loop;
            if Pass = 1 then
               for CI in 1 .. Natural (T.Cells.Length) loop
                  if T.Cells (CI).Row_Span > 1 then
                     T.Cells (CI).Content_H :=
                       Height_At (Parent, Element_Source (T.Cells (CI).Element),
                                  T.Cells (CI).Row_Style, Zero_Edges, T.Pct_Base,
                                  Span_Width (T, T.Cells (CI)));
                  end if;
               end loop;
            end if;
         end loop;
      end Fit_Table_Rows;

      --  Cells, stretched to their rows, their content where their
      --  vertical-align puts it.
      procedure Lay_Out_Table_Cells (T : in out Table_State; Parent : Node; Link : String)
      with No_Inline
      is
      begin
         for CI in 1 .. Natural (T.Cells.Length) loop
            declare
               Mark      : constant Natural := Natural (Result.Items.Length);
               Link_Mark : constant Natural := Natural (Result.Links.Length);
               Bottom, Extent : Pixel_Type;
            begin
               Lay_Out_Item
                 (Parent, Element_Source (T.Cells (CI).Element),
                  T.Cells (CI).Row_Style, Link,
                  (Cell_X (T, T.Cells (CI)), T.Sizes.Row_Y.Data (T.Cells (CI).Row),
                   Span_Width (T, T.Cells (CI)), 0.0),
                  Zero_Edges, T.Pct_Base, Normal_Sizing, Bottom, Extent);
               Stretch_Cell (T, T.Cells (CI), Mark, Link_Mark);
            end;
         end loop;
      end Lay_Out_Table_Cells;

      --  Lay out a table's captions and rows in the content box its block
      --  left open, as Layout_Grid_Container does for grid items. Cells
      --  sit on a grid by colspan and rowspan; columns share the width by
      --  their cells' min- and max-content widths; rows are as tall as
      --  their tallest cell, and every cell stretches to its rows, its
      --  content placed by its vertical-align. cellspacing spaces cells.
      --  What the table holds is on the heap; a cell, an element item,
      --  is measured and laid out with the table as its parent, which an
      --  element item's layout does not read.
      procedure Layout_Table_Container
        (Parent : Node;
         Style  : Resolved_Style;
         Link   : String)
      is
         T : Table_State_Access := new Table_State;
      begin
         T.Left := Block_Left;
         T.Avail := Block_Width;
         T.RTL := Style.Direction = Dir_RTL;
         T.Measuring := Flow.Sizing /= Normal_Sizing;
         T.Pct_Base := (if T.Measuring then 0.0 else T.Avail);

         Enqueue_Absolute_Children (Parent, Style, Link);
         Flush_Pending_Margin;
         Place_Markers_At_Top;

         Collect_Table (T.all, Parent, Style);
         Measure_Table_Cells (T.all, Parent);
         Share_Columns (T.all);
         Lay_Out_Captions (T.all, Parent, Style, Link);

         if T.Measuring then
            Y := T.Top;
         else
            Start_Rows (T.all);
            Fit_Table_Rows (T.all, Parent);
            Place_Rows (T.all);
            Lay_Out_Table_Cells (T.all, Parent, Link);
            Y := (if T.Row_Count > 0
                  then T.Sizes.Row_Y.Data (T.Row_Count) + T.Sizes.Row_H.Data (T.Row_Count) + T.Spacing
                  else T.Top);
         end if;

         X := Line_Start;
         Pending_Space := False;
         Set_Pending (0.0);
         Release (T);
      exception
         when others =>
            Release (T);
            raise;
      end Layout_Table_Container;

      --  An inline element's start: its start edges, and its box opened
      --  when it draws one.
      --  Toggle: the element is a shown summary, whose box answers clicks.
      procedure Open_Inline
        (Style       : Resolved_Style;
         Outer_Style : Resolved_Style;
         Link        : String;
         Outer_Link  : String;
         Ends        : out Inline_Ends;
         Toggle      : Natural := 0)
      with No_Inline
      is
         Of_W    : constant Pixel_Type := Block_Width;
         Margin  : constant Edge_Pixels := Resolve_Margin_Edges (Style.Margin, Style, Of_W);
         Border  : constant Edge_Pixels := Border_Edges (Style);
         Padding : constant Edge_Pixels := Resolve_Box_Edges (Style.Padding, Style, Of_W);
         Drawn   : constant Boolean :=
           Style.Background_Color /= Default_Background
           or else Style.Background_Image /= Default_Background_Image
           or else Border /= Zero_Edges;
         Offsets : constant Boolean :=
           Margin.Left /= 0.0 or else Margin.Right /= 0.0
           or else Border.Left > 0.0 or else Border.Right > 0.0
           or else Padding.Left > 0.0 or else Padding.Right > 0.0;
         Linked  : constant Boolean :=
           Link'Length > 0 and then (Border /= Zero_Edges or else Padding /= Zero_Edges);
         --  On reordered lines its side edges move with its content, so it
         --  is a box whenever it has any.
         Boxed   : constant Boolean :=
           Drawn or else Toggle /= 0 or else Linked
           or else (Flow.Bidi_Block and then Offsets);
         Font_Line    : constant Line_Metrics := Line_Of (Style);
         Font_Ascent  : Pixel_Type renames Font_Line.Ascent;
         Font_Descent : Pixel_Type renames Font_Line.Descent;
         --  Its box is off the baseline as its text is.
         Box_Shift    : constant Pixel_Type :=
           Baseline_Shift (Style, Font_Ascent, Font_Descent);
         Box_Ascent   : constant Pixel_Type := Font_Ascent - Box_Shift;
         Box_Descent  : constant Pixel_Type := Font_Descent + Box_Shift;
         --  The line is laid out from its start and mirrored when rtl, so
         --  the start edges are the right ones there: once mirrored they
         --  sit at the right, as physical edges do.
         RTL           : constant Boolean := Current_Line_RTL;
         Margin_Start  : constant Pixel_Type := (if RTL then Margin.Right else Margin.Left);
         Border_Start  : constant Pixel_Type := (if RTL then Border.Right else Border.Left);
         Padding_Start : constant Pixel_Type := (if RTL then Padding.Right else Padding.Left);
      begin
         Ends := (Boxed       => Boxed,
                  Margin_End  => (if RTL then Margin.Left else Margin.Right),
                  Border_End  => (if RTL then Border.Left else Border.Right),
                  Padding_End => (if RTL then Padding.Left else Padding.Right));
         if Drawn or else Offsets then
            --  A space before the element is outside its box.
            if Pending_Space and then Has_Line_Content then
               Add_Text_Run (" ", Outer_Link, Outer_Style);
               Pending_Space := False;
               Flow.Ends_In_Space := True;
            end if;
            X := X + Margin_Start;
         end if;

         if Boxed then
            Flow.Open_Boxes.Append
              (Inline_Box'
                 (Style   => Style,
                  Drawn   => Drawn,
                  Href    =>
                    (if Drawn or else Toggle /= 0 or else Linked
                     then To_Unbounded_String (Link) else Null_Unbounded_String),
                  Node    => (if Toggle /= 0 and then Link'Length = 0 then Toggle else Link_Node),
                  Toggles => Toggle /= 0 and then Link'Length = 0,
                  Border  => Border,
                  Padding => Padding,
                  Ascent  => Box_Ascent,
                  Descent => Box_Descent,
                  Frag_X  => X,
                  First   => True,
                  Slot    => 0,
                  Lead    => Margin_Start,
                  Edge    => Border_Start + Padding_Start,
                  Shift   => Open_Shift,
                  Align   => Style.Vertical_Align,
                  Margin  => Margin,
                  Parent_RTL => Outer_Style.Direction = Dir_RTL,
                  others  => <>));
            Reserve_Box_Slots;
         end if;
         X := X + Border_Start + Padding_Start;
      end Open_Inline;

      procedure Close_Inline (Ends : Inline_Ends) with No_Inline is
         Boxed : Boolean renames Ends.Boxed;
      begin
         --  Its end edges start a fragment of their own on a line its
         --  content has not reached, after a block inside it.
         if Boxed and then Flow.Open_Boxes.Last_Element.Frag_X < 0.0
           and then Ends.Padding_End + Ends.Border_End > 0.0
         then
            Reserve_Box_Slots;
            Note_Run (X);
         end if;
         X := X + Ends.Padding_End + Ends.Border_End;
         if Boxed then
            declare
               B : constant Inline_Box := Flow.Open_Boxes.Last_Element;
            begin
               --  On a reordered line its end edges are on this line.
               if Flow.Bidi_Block and then B.Frag_X >= 0.0
                 and then (not (not B.Has_Content and then B.Frag_X = X)
                           or else B.Margin.Left /= 0.0 or else B.Margin.Right /= 0.0)
               then
                  Join_Line (Natural (Flow.Open_Boxes.Length));
                  Flow.Line_Boxes.Reference (Flow.Open_Boxes.Last_Element.Line_Box).Has_End := True;
                  --  Empty on this line, it may stand apart from the rest
                  --  of the boxes around it: each keeps an item more.
                  if B.Slot_Level < 0 then
                     for I in 1 .. Natural (Flow.Open_Boxes.Length) - 1 loop
                        declare
                           Outer : constant Inline_Box := Flow.Open_Boxes (I);
                        begin
                           if Outer.Drawn and then Outer.Line_Box /= 0
                             and then Natural (Flow.Line_Slots.Length) < Max_Bidi_Line_Slots
                           then
                              Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
                              Flow.Line_Slots.Append
                                (Line_Slot'(Owner => Outer.Line_Box,
                                            Slot  => Natural (Result.Items.Last_Index)));
                           end if;
                        end;
                     end loop;
                  end if;
               end if;
               Flow.Open_Boxes.Delete_Last;
               --  An empty element without edges has nothing to draw: its
               --  item, the last one kept, goes.
               if not B.Has_Content and then B.Frag_X = X then
                  if B.Slot > 0 and then B.Slot = Natural (Result.Items.Last_Index) then
                     Drop_Last_Item;
                  end if;
               elsif B.Frag_X >= 0.0 then
                  Flow.Line_Fragments.Append
                    (Box_Fragment'(Box => B, Slot => B.Slot, X1 => B.Frag_X, X2 => X,
                                   Has_Left => B.First, Has_Right => True));
               end if;
            end;
         end if;
         X := X + Ends.Margin_End;
      end Close_Inline;

      --  An inline element's content. Its horizontal margin, border and
      --  padding take room on the line at its start and end; a background
      --  or border draws a box around each line's fragment of it.
      --  Toggle: as for Open_Inline.
      --  On a reordered line, the isolate initiator Element opens with,
      --  or the PDI it closes with, as a Line_Mark; if it isolates.
      procedure Mark_Isolate (Element : Natural; Closing : Boolean) with No_Inline is
         At_Index : Natural := 0;
      begin
         if Flow.Bidi_Block and then Element /= 0
           and then Element <= Natural (Bidi_Nodes.Length)
           and then Bidi_Nodes (Element).Close_At /= 0
         then
            At_Index := (if Closing then Bidi_Nodes (Element).Close_At
                         else Bidi_Nodes (Element).First);
         end if;
         if At_Index /= 0 and then At_Index <= Natural (Bidi_Store.Length) then
            Flow.Line_Marks.Append
              (Line_Mark'(Run_Pos => Natural (Line_Runs.Length),
                          Seq     => Flow.Line_Seq,
                          Level   => Bidi_Level (Bidi_Store (At_Index) mod Bidi_RTL_Para)));
            Flow.Line_Seq := Flow.Line_Seq + 1;
            --  A mark between two runs of one level can part them: the
            --  boxes around it keep an item more for what comes next.
            for B of Flow.Open_Boxes loop
               B.Slot_Level := Integer'First;
            end loop;
         end if;
      end Mark_Isolate;

      --  Element: Parent's index, for Mark_Isolate.
      procedure Layout_Inline_Element
        (Parent       : Node;
         Style        : Resolved_Style;
         Outer_Style  : Resolved_Style;
         Link         : String;
         Outer_Link   : String;
         Toggle       : Natural := 0;
         Element      : Natural := 0)
      is
         Ends : Inline_Ends;
      begin
         Open_Inline (Style, Outer_Style, Link, Outer_Link, Ends, Toggle);
         Mark_Isolate (Element, Closing => False);
         for K in 1 .. Natural (Parent.Children.Length) loop
            if Parent.Children.Element (K) > 0 then
               Layout_Node (Parent.Children.Element (K), Style, Link);
            end if;
         end loop;
         Mark_Isolate (Element, Closing => True);
         Close_Inline (Ends);
      end Layout_Inline_Element;

      --  A text node or a line break.
      procedure Lay_Out_Leaf
        (Node_Index   : Positive;
         Parent_Style : Resolved_Style;
         Active_Link  : String)
      with No_Inline
      is
         --  What With_Generated would answer: a leaf has nothing generated.
         Kind : constant Node_Kind := Self.Nodes (Node_Index).Kind;
      begin
         case Kind is
            when Text_Node =>
               declare
                  Text : constant String := To_String (Self.Nodes (Node_Index).Text);
               begin
                  Bidi_Source := Node_Index;
                  Process_Text_Node (Text, Active_Link, Parent_Style);
                  Bidi_Source := 0;
               exception
                  when others =>
                     Bidi_Source := 0;
                     raise;
               end;
            when Break_Node =>
               Forced_Break;
            when Element_Node =>
               null;
         end case;
      end Lay_Out_Leaf;

      --  A block's start, up to its width: the line before it closed, its
      --  edges and its height limits.
      procedure Open_Block
        (E          : in out Element_State;
         Node_Index : Positive;
         As_Item    : Boolean)
      with No_Inline
      is
         N                 : Node renames E.N;
         Tag               : constant String := To_String (N.Tag_Name);
         Style             : Resolved_Style renames E.Style;
         Outer_Boxes       : Inline_Box_Vectors.Vector renames E.Outer_Boxes;
         Margin_Edges      : Edge_Pixels renames E.Margin_Edges;
         Padding_Edges     : Edge_Pixels renames E.Padding_Edges;
         Border_Px         : Edge_Pixels renames E.Border_Px;
         Inset_Edges       : Edge_Pixels renames E.Inset_Edges;
         Local_Container_W : Pixel_Type renames E.Local_Container_W;
         Outer_Left        : Pixel_Type renames E.Outer_Left;
         Outer_Right       : Pixel_Type renames E.Outer_Right;
         Decl_Box_H        : Pixel_Type renames E.Decl_Box_H;
         Min_Box_H         : Pixel_Type renames E.Min_Box_H;
         Max_Box_H         : Pixel_Type renames E.Max_Box_H;
      begin
         if Has_Line_Content or else Pending_Space then
            New_Line;
         end if;

         --  vertical-align is not inherited in CSS: a
         --  block's content starts on the baseline.
         Style.Vertical_Align := VA_Baseline;

         Outer_Boxes := Flow.Open_Boxes;
         Flow.Open_Boxes.Clear;
         --  Boxes still empty here have kept items, the
         --  last ones, that nothing will fill.
         for K in reverse 1 .. Natural (Outer_Boxes.Length) loop
            if Outer_Boxes (K).Slot > 0
              and then Outer_Boxes (K).Slot = Natural (Result.Items.Last_Index)
            then
               Drop_Last_Item;
            end if;
         end loop;
         for B of Outer_Boxes loop
            if B.Frag_X >= 0.0 then
               B.First := False;
            end if;
            B.Frag_X := -1.0;
            B.Slot := 0;
            B.Line_Box := 0;
            B.Slot_Level := -1;
         end loop;
         Flow.Line_Boxes.Clear;
         Flow.Line_Slots.Clear;
         Flow.Line_Marks.Clear;

         if Tag = "ul" or else Tag = "ol" then
            declare
               Start : Integer := 1;
            begin
               if Tag = "ol"
                 and then not Parse_Integer
                                (To_String (N.Attrs.Start_Attr), Start)
               then
                  Start := 1;
               end if;
               List_Stack.Append
                 (New_Item =>
                    List_Context'
                      (Node_Index  => Node_Index,
                       Ordered     => Tag = "ol",
                       Next_Number => Start));
            end;
            E.List_Context_Pushed := True;
         end if;

         --  A table cell has no margins.
         Margin_Edges :=
           (if Tag = "td" or else Tag = "th" then Zero_Edges
            else Resolve_Margin_Edges (Style.Margin, Style, Local_Container_W));
         Padding_Edges := Resolve_Box_Edges (Style.Padding, Style, Local_Container_W);
         Border_Px := Border_Edges (Style);
         Inset_Edges :=
           (Top    => Padding_Edges.Top + Border_Px.Top,
            Right  => Padding_Edges.Right + Border_Px.Right,
            Bottom => Padding_Edges.Bottom + Border_Px.Bottom,
            Left   => Padding_Edges.Left + Border_Px.Left);

         --  clear puts its border edge below the floats on
         --  the sides it names.
         if not As_Item then
            Clear_Floats (Style.Clear_Mode, Margin_Edges.Top);
         end if;

         --  A new context starts beside the floats at its
         --  top; Size_Block_Width below may move it lower.
         if E.New_Context and then not Adi.HTML_Floats.Is_Empty (Flow.Floats) then
            Adi.HTML_Floats.Free_Range
              (Flow.Floats,
               Y + Pending_With (Margin_Edges.Top), 1.0,
               E.Prev_Block_Left, E.Prev_Block_Right, Outer_Left, Outer_Right);
            Outer_Right := Pixel_Type'Max (Outer_Left, Outer_Right);
         end if;

         declare
            Of_H     : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Def_H);
            Insets_H : constant Pixel_Type := Inset_Edges.Top + Inset_Edges.Bottom;
         begin
            Decl_Box_H := Declared_Px (Style.Height, Of_H, Style);
            Max_Box_H := Declared_Px (Style.Max_Height, Of_H, Style);
            Min_Box_H := Declared_Px (Style.Min_Height, Of_H, Style);
            if Min_Box_H = Pixel_Type'Last then
               Min_Box_H := 0.0;
            end if;
            Block_Min_H := Pixel_Type'Max (0.0, Min_Box_H - Insets_H);
            Block_Def_H :=
              (if Decl_Box_H = Pixel_Type'Last then -1.0
               else Pixel_Type'Max
                      (0.0,
                       Pixel_Type'Max
                         (Min_Box_H, Pixel_Type'Min (Decl_Box_H, Max_Box_H))
                       - Insets_H));

            if not As_Item then
               E.Height_Set :=
                 Decl_Box_H /= Pixel_Type'Last
                 or else Max_Box_H /= Pixel_Type'Last
                 or else Min_Box_H > 0.0;
               --  A table without a width is as wide as
               --  its content, within the room it has:
               --  any element displayed as one, and not
               --  table markup displayed as a block.
               E.Measure_Table :=
                 Style.Display in Table | Inline_Table
                 and then Style.Width.Kind /= Fixed;
            end if;
         end;
      end Open_Block;

      --  A block's width, its panel, where its content starts, and its
      --  list marker.
      procedure Place_Block
        (E          : in out Element_State;
         Node_Index : Positive;
         As_Item    : Boolean)
      with No_Inline
      is
         N                 : Node renames E.N;
         Tag               : constant String := To_String (N.Tag_Name);
         Style             : Resolved_Style renames E.Style;
         Margin_Edges      : Edge_Pixels renames E.Margin_Edges;
         Border_Px         : Edge_Pixels renames E.Border_Px;
         Inset_Edges       : Edge_Pixels renames E.Inset_Edges;
         Local_Container_W : Pixel_Type renames E.Local_Container_W;
         Outer_Left        : Pixel_Type renames E.Outer_Left;
         Outer_Right       : Pixel_Type renames E.Outer_Right;
         Box_W_Set         : Boolean renames E.Box_W_Set;
         Box_W             : Pixel_Type renames E.Box_W;
         Block_Item_Index  : Natural renames E.Block_Item_Index;
         Block_Top_Y       : Pixel_Type renames E.Block_Top_Y;
         Block_Left_X      : Pixel_Type renames E.Block_Left_X;
         Panel_Width       : Pixel_Type renames E.Panel_Width;
         Marker          : List_Marker_Run := (Kind => No_Marker);
         Marker_W        : Pixel_Type := 0.0;
         Marker_H        : Pixel_Type := 0.0;
         Marker_Gap      : Pixel_Type := 0.0;
         Marker_Gutter   : Pixel_Type := 0.0;
         Ordered_Number  : Integer := 0;
         Outside         : Boolean := False;
         Summary_Of      : constant Natural :=
           (if Tag = "summary" then Details_Of_Summary (Self, Node_Index) else 0);
      begin
         if not As_Item then
            declare
               Given_Margins : constant Edge_Pixels := Margin_Edges;
            begin
               Size_Block_Width
                 (Style, Outer_Right - Outer_Left,
                  Local_Container_W, Inset_Edges.Left + Inset_Edges.Right,
                  Margin_Edges, Box_W_Set, Box_W, E.Fit_Min, E.Fit_Max,
                  Aligned_By (Self, Node_Index));
               --  Too wide for the room beside the
               --  floats: lower, where it fits.
               if E.New_Context and then Box_W_Set
                 and then not Adi.HTML_Floats.Is_Empty (Flow.Floats)
                 and then Box_W + Given_Margins.Left + Given_Margins.Right
                          > Outer_Right - Outer_Left + 0.5
               then
                  declare
                     Top : constant Pixel_Type :=
                       Y + Pending_With (Given_Margins.Top);
                     Fit_Y : Pixel_Type;
                  begin
                     Adi.HTML_Floats.Fit
                       (Flow.Floats,
                        Box_W + Given_Margins.Left + Given_Margins.Right, 1.0,
                        Top, E.Prev_Block_Left, E.Prev_Block_Right,
                        Fit_Y, Outer_Left, Outer_Right);
                     Outer_Right := Pixel_Type'Max (Outer_Left, Outer_Right);
                     if Fit_Y > Top then
                        Flush_Pending_Margin;
                        Y := Fit_Y - Pixel_Type'Max (0.0, Given_Margins.Top);
                     end if;
                     Margin_Edges := Given_Margins;
                     Size_Block_Width
                       (Style, Outer_Right - Outer_Left,
                        Local_Container_W,
                        Inset_Edges.Left + Inset_Edges.Right,
                        Margin_Edges, Box_W_Set, Box_W, E.Fit_Min, E.Fit_Max,
                        Aligned_By (Self, Node_Index));
                  end;
               end if;
            end;
         end if;

         --  Vertical margin collapsing. Defer the commit
         --  when there is no top padding/border so the
         --  parent's top margin can collapse-through with
         --  its first child's top margin (CSS spec).
         declare
            Has_Top_Sep : constant Boolean :=
              As_Item or else Inset_Edges.Top > 0.0;
            Combined : constant Pixel_Type := Pending_With (Margin_Edges.Top);
         begin
            Collapse_Into (Margin_Edges.Top);
            Block_Top_Y := Y + Combined;
            Block_Left_X := Outer_Left + Margin_Edges.Left;
            Panel_Width :=
              (if Box_W_Set then Box_W
               else Pixel_Type'Max
                      (0.0,
                       (Outer_Right - Outer_Left)
                       - Margin_Edges.Left - Margin_Edges.Right));

            declare
               It : Item :=
                 Make_Panel
                   (Any_Part,
                    (X      => Block_Left_X,
                     Y      => Block_Top_Y,
                     Width  => Panel_Width,
                     Height => 0.0),
                    0);
               Box_Style : Resolved_Style := Panel_Style (Style, Border_Px);
            begin
               --  body's background is the canvas's.
               if Node_Index = 1 or else Node_Index = Canvas_Body then
                  Box_Style.Background_Color := Default_Background;
                  Box_Style.Background_Image := Default_Background_Image;
               end if;
               It.Has_Style_Override := True;
               if not Last_Panel_Valid or else Box_Style /= Last_Panel_Style then
                  Last_Panel_Style := Box_Style;
                  Last_Panel_Handle := Intern (Box_Style);
                  Last_Panel_Valid := True;
               end if;
               It.Style_Override := Last_Panel_Handle;
               Result.Items.Append (It);
               Block_Item_Index := Natural (Result.Items.Last_Index);
               if Style.Mask_Image.Kind = Url_Image then
                  Result.Items.Append
                    (Make_Image (Any_Part, (0.0, 0.0, 0.0, 0.0),
                                 Adi.Image.Null_Image_Handle, 1));
                  Masked.Append (Block_Item_Index);
               end if;
               if Style.Overflow_X /= Overflow_Visible
                 or else Style.Overflow_Y /= Overflow_Visible
               then
                  Clips.Append
                    (Clip_Entry'
                       (Panel      => Block_Item_Index,
                        Border     => Border_Px,
                        Clip_X     => Style.Overflow_X /= Overflow_Visible,
                        Clip_Y     => Style.Overflow_Y /= Overflow_Visible,
                        First_Item => Block_Item_Index + 1,
                        First_Link => Natural (Result.Links.Length) + 1,
                        Parent     => Open_Clip,
                        others     => <>));
                  E.Clip_Index := Natural (Clips.Last_Index);
                  Open_Clip := E.Clip_Index;
               end if;
               if Style.Position /= Static then
                  Containing.Append
                    (Containing_Block'
                       (Panel  => Block_Item_Index,
                        Border => Border_Px,
                        DX     => Rel_DX,
                        DY     => Rel_DY,
                        Clip   => Open_Clip));
                  E.Containing_Index := Natural (Containing.Last_Index);
                  Open_Containing.Append (E.Containing_Index);
               end if;
            end;

            if Has_Top_Sep then
               Flush_Pending_Margin;
               Y := Block_Top_Y + Inset_Edges.Top;
            else
               Pending_Tops.Append (Positive (Block_Item_Index));
               --  Y stays put; first content commits via
               --  Flush_Pending_Margin and the panel's Y
               --  is rewritten to the committed Y at that
               --  point.
            end if;
         end;

         Block_Left := Outer_Left + Margin_Edges.Left + Inset_Edges.Left;
         Block_Right :=
           (if Box_W_Set then Block_Left_X + Box_W - Inset_Edges.Right
            else Outer_Right - Margin_Edges.Right - Inset_Edges.Right);
         Flow.Right_Inset :=
           E.Prev_Right_Inset + Margin_Edges.Right + Inset_Edges.Right;
         if Block_Right < Block_Left then
            Block_Right := Block_Left;
         end if;

         X := Line_Start;
         Current_Line_Align := Style.Text_Align;
         Current_Line_RTL := Style.Direction = Dir_RTL;
         --  A block whose children are its inline content has it read for
         --  bidi before its marker goes on its first line; a flex, grid or
         --  table container's lines are not reordered.
         if Style.Display in Flex | Inline_Flex | Grid | Inline_Grid
           or else N.Tag_Name = "table"
         then
            Flow.Bidi_Block := False;
            Flow.Bidi_Para := (if Style.Direction = Dir_RTL then 1 else 0);
            Flow.Space_Level := Flow.Bidi_Para;
         else
            Prepare_Bidi (Node_Index, N, Style);
         end if;

         declare
            Line : constant Line_Metrics := Line_Of (Style);
         begin
            Line_Base_H := Pixel_Type'Max (1.0, Line.Height);
            Line_Base_Ascent := Pixel_Type'Max (1.0, Line.Ascent);
            Line_Base_Descent := Pixel_Type'Max (0.0, Line.Descent);
         end;
         Current_Line_H := Line_Base_H;
         Current_Line_Ascent := Line_Base_Ascent;
         Current_Line_Descent := Line_Base_Descent;
         Pending_Space := False;

         --  A shown summary answers clicks over its box, and, laid out
         --  as a block, has a marker as a list item does.
         if Summary_Of /= 0 then
            Result.Links.Append
              (Link_Fragment'(Geometry => (0.0, 0.0, 0.0, 0.0),
                              Href     => Null_Unbounded_String,
                              Node     => Node_Index,
                              Hidden   => Is_Unseen (Style)));
            E.Toggle_Link := Natural (Result.Links.Last_Index);
         end if;

         if Tag = "li" or else (Summary_Of /= 0 and then Style.Display = Block) then
            if Tag = "li" then
               Ordered_Number := Resolve_List_Item_Number (Node_Index, N.Attrs);
               Resolve_List_Marker
                 (Style,
                  Ordered_Number,
                  Marker,
                  Marker_W,
                  Marker_H);
               Outside := Style.List_Style_Position = List_Outside;
            else
               Resolve_Summary_Marker
                 (Node_Index, Summary_Of, Style, Marker, Marker_W, Marker_H, Outside);
            end if;

            if Marker.Kind /= No_Marker then
               Marker_Gap := Pixel_Type'Max (4.0, Local_Font_Size_Px (Style) * 0.35);

               if Outside then
                  --  The gutter is on the item's start side: the right
                  --  in rtl.
                  Marker_Gutter := Marker_W + Marker_Gap;
                  if Style.Direction = Dir_RTL then
                     Block_Right := Block_Right - Marker_Gutter;
                     if Block_Right < Block_Left then
                        Block_Left := Block_Right;
                     end if;
                  else
                     Block_Left := Block_Left + Marker_Gutter;
                     if Block_Right < Block_Left then
                        Block_Right := Block_Left;
                     end if;
                  end if;

                  X := Line_Start;
                  Flow.Pending_Markers.Append
                    (Pending_Marker'
                       (Marker => Marker,
                        Width  => Marker_W,
                        Height => Marker_H,
                        Gap    => Marker_Gap,
                        Left   =>
                          (if Style.Direction = Dir_RTL then Block_Right else Block_Left),
                        Style  => Style));
               else
                  Add_Inside_Marker_Run
                    (Marker,
                     Marker_W,
                     Marker_H,
                     Marker_Gap,
                     Style);
               end if;
            end if;
         end if;

         if E.New_Context then
            E.Outer_Floats := Flow.Floats;
            Adi.HTML_Floats.Reset (Flow.Floats);
         end if;
      end Place_Block;

      --  A block's end, once its content is laid out: its height, its
      --  bottom margin, and the flow as it was around it.
      procedure Close_Block
        (E       : in out Element_State;
         As_Item : Boolean)
      with No_Inline
      is
         Margin_Edges     : Edge_Pixels renames E.Margin_Edges;
         Inset_Edges      : Edge_Pixels renames E.Inset_Edges;
         Box_W_Set        : Boolean renames E.Box_W_Set;
         Box_W            : Pixel_Type renames E.Box_W;
         Decl_Box_H       : Pixel_Type renames E.Decl_Box_H;
         Min_Box_H        : Pixel_Type renames E.Min_Box_H;
         Max_Box_H        : Pixel_Type renames E.Max_Box_H;
         Box_Closed       : Boolean renames E.Box_Closed;
         Block_Item_Index : Natural renames E.Block_Item_Index;
         Block_Left_X     : Pixel_Type renames E.Block_Left_X;
         Panel_Width      : Pixel_Type renames E.Panel_Width;
         Clip_Index       : Natural renames E.Clip_Index;
         Prev_Right_Inset : Pixel_Type renames E.Prev_Right_Inset;
      begin
         --  An item with no content of its own still
         --  shows its marker.
         if (E.N.Tag_Name = "li" or else E.Toggle_Link /= 0)
           and then not Flow.Pending_Markers.Is_Empty
         then
            Place_Pending_Markers;
         end if;

         if Has_Line_Content or else Pending_Space then
            New_Line;
         end if;

         if E.List_Context_Pushed
           and then Natural (List_Stack.Length) > 0
         then
            List_Stack.Delete_Last;
         end if;

         --  A context of its own grows to hold its floats,
         --  and the floats around it are back.
         if E.New_Context or else As_Item then
            declare
               Floats_End : constant Pixel_Type :=
                 Adi.HTML_Floats.Bottom (Flow.Floats, Y);
            begin
               if Floats_End > Y then
                  Flush_Pending_Margin;
                  Y := Pixel_Type'Max (Y, Floats_End);
               end if;
            end;
         end if;
         if E.New_Context then
            Flow.Floats := E.Outer_Floats;
         end if;

         --  A declared height or a height limit closes the
         --  box: what is inside stays inside, and the box
         --  is as tall as the limits make it.
         --  A declared height or min-height closes the box:
         --  what is inside stays inside. max-height alone
         --  closes it only when it cuts the content short.
         if E.Height_Set then
            declare
               Top : constant Pixel_Type :=
                 Result.Items.Reference (Positive (Block_Item_Index)).Geometry.Y;
               Auto_H : constant Pixel_Type :=
                 Pixel_Type'Max (Y, Top + Inset_Edges.Top) - Top
                 + Inset_Edges.Bottom;
               H : Pixel_Type :=
                 (if Decl_Box_H /= Pixel_Type'Last then Decl_Box_H else Auto_H);
            begin
               H := Pixel_Type'Min (H, Max_Box_H);
               H := Pixel_Type'Max (H, Min_Box_H);
               H := Pixel_Type'Max (H, Inset_Edges.Top + Inset_Edges.Bottom);
               Box_Closed :=
                 Decl_Box_H /= Pixel_Type'Last or else Min_Box_H > 0.0
                 or else H /= Auto_H;
               if Box_Closed then
                  Flush_Pending_Margin;
                  declare
                     Final_Top : constant Pixel_Type :=
                       Result.Items.Reference
                         (Positive (Block_Item_Index)).Geometry.Y;
                  begin
                     Y := Final_Top + H - Inset_Edges.Bottom;
                  end;
               end if;
            end;
         end if;

         declare
            Has_Bot_Sep : constant Boolean :=
              As_Item or else Box_Closed or else Inset_Edges.Bottom > 0.0;
         begin
            if Has_Bot_Sep then
               --  Bottom padding/border anchors the box;
               --  flush any descendant pending margin
               --  and then add our padding.
               Flush_Pending_Margin;
               Y := Y + Inset_Edges.Bottom;
               Set_Pending (Margin_Edges.Bottom);
            else
               --  No bottom separation: collapse-through.
               --  Our bottom margin merges with whatever
               --  the last child deferred.
               Collapse_Into (Margin_Edges.Bottom);
            end if;
         end;

         if Block_Item_Index > 0 then
            declare
               --  Re-read panel Y in case Flush_Pending_Margin
               --  moved it after this block was added.
               Final_Top : constant Pixel_Type :=
                 Result.Items.Reference
                   (Positive (Block_Item_Index)).Geometry.Y;
               Block_Bottom_Y : constant Pixel_Type := Y;
               Box : constant Rectangle :=
                 (X      => Block_Left_X,
                  Y      => Final_Top,
                  Width  => Panel_Width,
                  Height => Pixel_Type'Max (0.0, Block_Bottom_Y - Final_Top));
            begin
               Result.Items.Reference (Positive (Block_Item_Index)).Geometry := Box;
               if E.Toggle_Link in 1 .. Natural (Result.Links.Length) then
                  Result.Links.Reference (E.Toggle_Link).Geometry := Box;
               end if;
            end;
         end if;

         if E.Containing_Index > 0 then
            Open_Containing.Delete_Last;
         end if;
         if Clip_Index > 0 then
            Clips.Reference (Clip_Index).Last_Item := Natural (Result.Items.Length);
            Clips.Reference (Clip_Index).Last_Link := Natural (Result.Links.Length);
            Open_Clip := Clips (Clip_Index).Parent;
         end if;

         --  An empty block still spans its own insets, and
         --  a sized one its width.
         Flow.Extent :=
           Pixel_Type'Max (Flow.Extent, Block_Left + Flow.Right_Inset);
         if Box_W_Set then
            Flow.Extent :=
              Pixel_Type'Max
                (Flow.Extent,
                 Block_Left_X + Box_W + Margin_Edges.Right + Prev_Right_Inset);
         end if;
         Flow.Right_Inset := Prev_Right_Inset;
         Block_Def_H := E.Prev_Def_H;
         Block_Min_H := E.Prev_Min_H;
         Flow.Open_Boxes := E.Outer_Boxes;
         Clear_Line_Boxes;

         Block_Left := E.Prev_Block_Left;
         Block_Right := E.Prev_Block_Right;
         Current_Line_Align := E.Prev_Line_Align;
         Current_Line_RTL := E.Prev_Line_RTL;
         Flow.Bidi_Block := E.Prev_Bidi_Block;
         Flow.Bidi_Para := E.Prev_Bidi_Para;

         Line_Base_H := E.Prev_Base_H;
         Line_Base_Ascent := E.Prev_Base_Ascent;
         Line_Base_Descent := E.Prev_Base_Descent;
         Current_Line_H := Line_Base_H;
         Current_Line_Ascent := Line_Base_Ascent;
         Current_Line_Descent := Line_Base_Descent;
         X := Line_Start;
         Pending_Space := False;
      end Close_Block;

      --  An element up to its content: its style and link; then, as it
      --  is laid out, an absolutely positioned one queued, a relative
      --  one's shift opened, an image, an svg or a rule added, or a
      --  block opened. E.Step says what is left to do.
      procedure Begin_Element
        (E            : in out Element_State;
         Node_Index   : Positive;
         Parent_Style : Resolved_Style;
         Active_Link  : String;
         As_Item      : Boolean)
      with No_Inline
      is
         N     : Node renames E.N;
         Style : Resolved_Style renames E.Style;
      begin
         --  What With_Generated answers when no rule makes a ::before or
         --  an ::after and no details element hides its content.
         if Self.Has_Pseudo_Rules or else not Self.Details.Is_Empty then
            N := With_Generated (Self, Node_Index);
         else
            N := Self.Nodes (Node_Index);
         end if;
         declare
            Tag : constant String := To_String (N.Tag_Name);
            --  An item's style is known; and its rules are read only to
            --  tell a block from an inline, which an item is not asked.
            Known : constant Boolean := As_Item and then Node_Index = Item_Style_For;
            Display_Set : Boolean := False;
         begin
            if Known then
               Style := Item_Style.all;
            else
               Ensure_Cascade (Self, Node_Index);
               declare
                  --  Read in place: nothing here changes the cascades.
                  Rules : Style_Rules renames Self.Cascades (Node_Index).Rules;
               begin
                  Style := Resolve_Element_Style (Rules, Parent_Style, True);
                  Display_Set := Opt_Display.Is_Set (Rules.Display);
               end;
               Cascade_Font_Size (Style, Parent_Style);
            end if;
            if Style.Direction = Dir_RTL then
               Self.Bidi_RTL_Seen := True;
            end if;
            E.Link_Href :=
              (if Tag = "a" then N.Attrs.Href_Attr else To_Unbounded_String (Active_Link));
            E.Outer_Link_Node := Link_Node;
            E.Rel_Shift := 0;
            if Tag = "a" then
               Link_Node := Node_Index;
            end if;
            --  Keep separator space preceding a link outside the link run
            --  so underline/click hit regions do not extend into that
            --  left-side collapsed gap.
            if Tag = "a" and then Pending_Space and then X > Line_Start then
               Add_Text_Run (" ", "", Parent_Style);
               Pending_Space := False;
            end if;

            --  An element of display: contents makes no box: its
            --  children are laid out in its place.
            if Style.Display = Display_Contents then
               E.Step := Step_Contents;
               return;
            end if;

            if Style.Display /= Display_None
              and then Style.Position in Absolute | Fixed
              and then not As_Item
            then
               Enqueue_Absolute
                 (Node_Index, Parent_Style, Active_Link,
                  Block_Level => Is_Block_Element (Tag, Display_Set, Style),
                  Fixed       => Style.Position = Fixed);
               E.Step := Step_Done;
               return;
            end if;

            --  A float leaves the flow, which goes on beside it. A
            --  flex or grid item does not float.
            if Style.Display /= Display_None
              and then Style.Float_Mode /= Float_None
              and then not As_Item
            then
               E.Step := Step_Float;
               return;
            end if;

            --  A relatively positioned element lays out where it
            --  would, then moves by its offset with all it holds.
            if Style.Position = Relative then
               declare
                  Font : constant Pixel_Type := Local_Font_Size_Px (Style);
                  Of_W : constant Pixel_Type := Block_Width;
                  Of_H : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Def_H);
                  function Px (V : Inset_Value; Of_Size : Pixel_Type) return Pixel_Type is
                    (if V.Kind = Fixed
                       and then (not Adi.CSS_Calc.Has_Percent (V.Length) or else Of_Size > 0.0)
                     then Local_Length_To_Px (V.Length, Of_Size, Font)
                     else 0.0);
               begin
                  Shifts.Append
                    (Shift_Entry'
                       (DX         =>
                          (if Style.Left.Kind = Fixed then Px (Style.Left, Of_W)
                           else -Px (Style.Right, Of_W)),
                        DY         =>
                          (if Style.Top.Kind = Fixed then Px (Style.Top, Of_H)
                           else -Px (Style.Bottom, Of_H)),
                        First_Item => Natural (Result.Items.Length) + 1,
                        First_Link => Natural (Result.Links.Length) + 1,
                        Parent     => Open_Shift,
                        others     => <>));
                  E.Rel_Shift := Natural (Shifts.Last_Index);
                  Open_Shift := E.Rel_Shift;
                  Rel_DX := Rel_DX + Shifts (E.Rel_Shift).DX;
                  Rel_DY := Rel_DY + Shifts (E.Rel_Shift).DY;
               end;
            end if;

            --  A caption of the table being measured for its widest
            --  content does not widen it.
            if Style.Display = Display_None
              or else (Style.Display = Table_Caption
                       and then Captionless /= 0 and then N.Parent = Captionless)
            then
               null;

            elsif Tag = "img" then
               declare
                  Link_Href : constant String := To_String (E.Link_Href);
                  Src : constant String := To_String (N.Attrs.Src_Attr);
                  Alt : constant String := To_String (N.Attrs.Alt_Attr);
                  Img : constant Adi.Image.Image_Handle := Resolve_Image (Self, Src);
                  W   : Pixel_Type := 0.0;
                  H   : Pixel_Type := 0.0;
               begin
                  if Adi.Image.Is_Valid (Img) then
                     Adi.Image.Get_Size (Img, W, H);
                     W := W * Pixel_Type'Max (0.01, Self.Content_Scale);
                     H := H * Pixel_Type'Max (0.01, Self.Content_Scale);
                  elsif Src'Length > 0 then
                     Unloaded_Images.Append (To_Unbounded_String (Src));
                  end if;

                  Resolve_Image_Run_Size (Style, W, H);

                  if W > 0.0 then
                     Add_Image_Run (Img, W, H, Link_Href, Style, Node_Index);
                  elsif Alt'Length > 0 then
                     Add_Text_Run (Alt, Link_Href, Style);
                  end if;

                  Pending_Space := True;
                  Flow.Space_Breaks := Wrap_Allowed (Style);
               end;

            elsif Tag = "svg" then
               declare
                  Link_Href : constant String := To_String (E.Link_Href);
                  Src : constant String := To_String (N.Attrs.Svg_Source_Attr);
                  Img : constant Adi.Image.Image_Handle :=
                    Resolve_Inline_SVG (Self, Src, Current_Color_Of (Style));
                  W   : Pixel_Type := 0.0;
                  H   : Pixel_Type := 0.0;
               begin
                  if Adi.Image.Is_Valid (Img) then
                     Adi.Image.Get_Size (Img, W, H);
                     W := W * Pixel_Type'Max (0.01, Self.Content_Scale);
                     H := H * Pixel_Type'Max (0.01, Self.Content_Scale);
                  end if;

                  Resolve_Image_Run_Size (Style, W, H);

                  if W > 0.0 then
                     Add_Image_Run (Img, W, H, Link_Href, Style, Node_Index);
                  end if;

                  Pending_Space := True;
                  Flow.Space_Breaks := Wrap_Allowed (Style);
               end;

            elsif Tag = "hr" then
               Add_Horizontal_Rule (Style, Aligned_By (Self, Node_Index));

            else
               --  A flex or grid item is a block whatever its tag,
               --  and its margins do not collapse with what is
               --  inside it.
               E.Step := Step_Box;
               E.Block_Flow := As_Item or else Is_Block_Element (Tag, Display_Set, Style);
               E.Prev_Right_Inset := Flow.Right_Inset;
               E.Prev_Base_H := Line_Base_H;
               E.Prev_Base_Ascent := Line_Base_Ascent;
               E.Prev_Base_Descent := Line_Base_Descent;
               E.Prev_Block_Left := Block_Left;
               E.Prev_Block_Right := Block_Right;
               E.Outer_Left := Block_Left;
               E.Outer_Right := Block_Right;
               E.New_Context :=
                 not As_Item
                 and then (Node_Index = 1
                           or else Style.Overflow_X /= Overflow_Visible
                           or else Style.Overflow_Y /= Overflow_Visible
                           or else Style.Display in Flex | Inline_Flex | Grid | Inline_Grid
                                                  | Table | Inline_Table);
               E.Prev_Line_Align := Current_Line_Align;
               E.Prev_Line_RTL := Current_Line_RTL;
               E.Prev_Bidi_Block := Flow.Bidi_Block;
               E.Prev_Bidi_Para := Flow.Bidi_Para;
               E.Local_Container_W :=
                 (if As_Item and then Flow.Item_Base >= 0.0
                  then Flow.Item_Base else Block_Width);
               E.Prev_Def_H := Block_Def_H;
               E.Prev_Min_H := Block_Min_H;
               if E.Block_Flow then
                  Open_Block (E, Node_Index, As_Item);
               end if;
            end if;
         end;
      end Begin_Element;

      --  An element's end: its relative shift closed, the link around it
      --  back.
      procedure End_Element (E : in out Element_State) with No_Inline is
      begin
         if E.Rel_Shift > 0 then
            declare
               S : Shift_Entry renames Shifts.Reference (E.Rel_Shift);
            begin
               S.Last_Item := Natural (Result.Items.Length);
               S.Last_Link := Natural (Result.Links.Length);
               S.Closed := True;
               Open_Shift := S.Parent;
               Rel_DX := Rel_DX - S.DX;
               Rel_DY := Rel_DY - S.DY;
            end;
         end if;
         Link_Node := E.Outer_Link_Node;
      end End_Element;

      function Is_Element (Node_Index : Positive) return Boolean is
        (Self.Nodes (Node_Index).Kind = Element_Node)
      with No_Inline;

      --  The recursion over the page's nesting: each element's state is
      --  on the heap and its steps in the helpers above, whose frames are
      --  gone before its content is laid out.
      procedure Layout_Node
        (Node_Index   : Positive;
         Parent_Style : Resolved_Style;
         Active_Link  : String;
         As_Item      : Boolean := False)
      is
         E : Element_State_Access;
      begin
         if not Is_Element (Node_Index) then
            Lay_Out_Leaf (Node_Index, Parent_Style, Active_Link);
            return;
         end if;

         E := new Element_State;
         Begin_Element (E.all, Node_Index, Parent_Style, Active_Link, As_Item);
         case E.Step is
            when Step_Done =>
               null;

            when Step_Contents =>
               for K in 1 .. Natural (E.N.Children.Length) loop
                  if E.N.Children.Element (K) > 0 then
                     Layout_Node (E.N.Children.Element (K), E.Style, To_String (E.Link_Href));
                  end if;
               end loop;

            when Step_Float =>
               Lay_Out_Float (Node_Index, E.N, E.Style, Parent_Style, Active_Link);

            when Step_Box =>
               if E.Block_Flow then
                  if E.Measure_Table then
                     Table_Content_Widths
                       (E.N, Node_Index, Parent_Style, E.Margin_Edges,
                        E.Local_Container_W, E.Fit_Min, E.Fit_Max);
                  end if;
                  Place_Block (E.all, Node_Index, As_Item);
               end if;

               if E.Block_Flow and then E.Style.Display in Flex | Inline_Flex then
                  Layout_Flex_Container (E.N, E.Style, To_String (E.Link_Href));
               elsif E.Block_Flow and then E.Style.Display in Grid | Inline_Grid then
                  Layout_Grid_Container (E.N, E.Style, To_String (E.Link_Href));
               elsif E.Block_Flow and then E.N.Tag_Name = "table" then
                  Layout_Table_Container (E.N, E.Style, To_String (E.Link_Href));
               elsif E.Block_Flow then
                  for K in 1 .. Natural (E.N.Children.Length) loop
                     if E.N.Children.Element (K) > 0 then
                        Layout_Node (E.N.Children.Element (K), E.Style, To_String (E.Link_Href));
                     end if;
                  end loop;
               else
                  Layout_Inline_Element
                    (E.N, E.Style, Parent_Style, To_String (E.Link_Href), Active_Link,
                     Toggle => (if E.N.Tag_Name = "summary"
                                  and then Details_Of_Summary (Self, Node_Index) /= 0
                                then Node_Index else 0),
                     Element => Node_Index);
               end if;

               if E.Block_Flow then
                  Close_Block (E.all, As_Item);
               end if;
         end case;
         End_Element (E.all);
         Free (E);
      exception
         when others =>
            Free (E);
            raise;
      end Layout_Node;

      --  Lays out each absolutely positioned element against its
      --  containing block: by its insets where it has them, else where the
      --  flow would have put it; as wide as its width, its two horizontal
      --  insets or its content allow. Those it positions in turn join the
      --  queue.
      procedure Lay_Out_Absolutes is
         use type Ada.Containers.Count_Type;
         I : Positive := 1;
      begin
         while I <= Natural (Absolutes.Length) loop
            declare
               E     : constant Absolute_Entry := Absolutes (I);
               function Padding_Box (C : Containing_Block) return Rectangle is
                  G : constant Rectangle := Result.Items (C.Panel).Geometry;
               begin
                  return
                    (X      => G.X + C.Border.Left + C.DX,
                     Y      => G.Y + C.Border.Top + C.DY,
                     Width  => Pixel_Type'Max (0.0, G.Width - C.Border.Left - C.Border.Right),
                     Height => Pixel_Type'Max (0.0, G.Height - C.Border.Top - C.Border.Bottom));
               end Padding_Box;

               --  Its padding box, where it will end up.
               CB    : constant Rectangle :=
                 (if E.Block = 0 then (0.0, 0.0, Content.Width, Content.Height)
                  else Padding_Box (Containing (E.Block)));
               Style : constant Resolved_Style := Element_Style (E.Element, E.Parent_Style);
               Font  : constant Pixel_Type := Local_Font_Size_Px (Style);
               N     : constant Node := Self.Nodes (E.Element);
               Src   : constant Item_Source := (Element => E.Element, First => 1, Last => 1, others => <>);
               M     : constant Edge_Pixels :=
                 Resolve_Margin_Edges (Style.Margin, Style, CB.Width);

               function Px (V : Inset_Value; Of_Size : Pixel_Type) return Pixel_Type is
                 (if V.Kind = Fixed
                    and then (not Adi.CSS_Calc.Has_Percent (V.Length) or else Of_Size > 0.0)
                  then Local_Length_To_Px (V.Length, Of_Size, Font)
                  else Pixel_Type'Last);

               None : constant Pixel_Type := Pixel_Type'Last;
               L : constant Pixel_Type := Px (Style.Left, CB.Width);
               R : constant Pixel_Type := Px (Style.Right, CB.Width);
               T : constant Pixel_Type := Px (Style.Top, CB.Height);
               B : constant Pixel_Type := Px (Style.Bottom, CB.Height);

               function Clamped
                 (V : Pixel_Type; Min_S, Max_S : Size_Value; Of_Size : Pixel_Type)
                  return Pixel_Type
               is
                  Lo : constant Pixel_Type := Declared_Px (Min_S, Of_Size, Style);
               begin
                  return Pixel_Type'Max
                    ((if Lo = None then 0.0 else Lo),
                     Pixel_Type'Min (V, Declared_Px (Max_S, Of_Size, Style)));
               end Clamped;

               W, H, Box_X, Box_Y : Pixel_Type;
               Bottom, Extent     : Pixel_Type;
               Mark : constant Ada.Containers.Count_Type := Result.Items.Length;
            begin
               W := Declared_Px (Style.Width, CB.Width, Style);
               if W = None then
                  if L /= None and then R /= None then
                     W := Pixel_Type'Max (0.0, CB.Width - L - R - M.Left - M.Right);
                  else
                     declare
                        Min_C, Max_C : Pixel_Type;
                        Room : constant Pixel_Type := Pixel_Type'Max
                          (0.0, CB.Width - (if L = None then 0.0 else L)
                                - (if R = None then 0.0 else R) - M.Left - M.Right);
                     begin
                        Content_Widths (N, Src, E.Parent_Style, M, CB.Width, Min_C, Max_C);
                        W := Pixel_Type'Min (Max_C, Pixel_Type'Max (Min_C, Room));
                     end;
                  end if;
               end if;
               W := Clamped (W, Style.Min_Width, Style.Max_Width, CB.Width);

               H := Declared_Px (Style.Height, CB.Height, Style);
               if H = None and then T /= None and then B /= None then
                  H := Pixel_Type'Max (0.0, CB.Height - T - B - M.Top - M.Bottom);
               end if;
               if H /= None then
                  H := Clamped (H, Style.Min_Height, Style.Max_Height, CB.Height);
               end if;

               Box_X :=
                 (if L /= None then CB.X + L + M.Left
                  elsif R /= None then CB.X + CB.Width - R - M.Right - W
                  else E.Static_X + M.Left);
               Box_Y :=
                 (if T /= None then CB.Y + T + M.Top
                  elsif B /= None then
                    CB.Y + CB.Height - B - M.Bottom
                    - (if H /= None then H
                       else Height_At (N, Src, E.Parent_Style, M, CB.Width, W))
                  else E.Static_Y + M.Top);

               declare
                  --  The clips at or around its containing block clip it,
                  --  and whatever it positions in turn.
                  Outer_Clip : constant Natural :=
                    (if E.Block = 0 then 0 else Containing (E.Block).Clip);
                  Link_Mark  : constant Natural := Natural (Result.Links.Length);
                  C          : Natural := Outer_Clip;
               begin
                  Link_Node := E.Link_Node;
                  Open_Clip := Outer_Clip;
                  Lay_Out_Item
                    (N, Src, E.Parent_Style, To_String (E.Link), (Box_X, Box_Y, W, 0.0), M,
                     CB.Width, Normal_Sizing, Bottom, Extent);
                  Link_Node := 0;
                  Open_Clip := 0;
                  while C /= 0 loop
                     declare
                        Around : constant Clip_Entry := Clips (C);
                     begin
                        Clips.Append
                          (Clip_Entry'
                             (Panel      => Around.Panel,
                              Border     => Around.Border,
                              Clip_X     => Around.Clip_X,
                              Clip_Y     => Around.Clip_Y,
                              First_Item => Natural (Mark) + 1,
                              Last_Item  => Natural (Result.Items.Length),
                              First_Link => Link_Mark + 1,
                              Last_Link  => Natural (Result.Links.Length),
                              Parent     => 0));
                        C := Around.Parent;
                     end;
                  end loop;
               end;

               --  Its own panel is the first thing it added.
               if H /= None and then Result.Items.Length > Mark then
                  Result.Items.Reference (Positive (Mark) + 1).Geometry.Height := H;
               end if;
               if Result.Items.Length > Mark then
                  Absolute_Ranges.Append
                    (Item_Range'(First => Positive (Mark) + 1,
                                 Last  => Positive (Result.Items.Length)));
               end if;
            end;
            I := I + 1;
         end loop;
      end Lay_Out_Absolutes;

      --  Floats paint above the in-flow blocks around them, whose
      --  backgrounds would otherwise cover them: within the flow, and
      --  within each absolute's items, their items go after the rest, in
      --  their own order. The absolutes' items stay after the flow's.
      procedure Raise_Floats is
         Count    : constant Natural := Natural (Result.Items.Length);
         Raised_H : Heap_Flags.Holder (1, Count);
         Raised   : Flag_Array renames Raised_H.Data.all;
         Moved    : Items_List.Vector;

         procedure Lift (First, Last : Natural) is
            Back : Items_List.Vector;
         begin
            for K in First .. Last loop
               if Raised (K) then
                  Back.Append (Result.Items (K));
               else
                  Moved.Append (Result.Items (K));
               end if;
            end loop;
            Moved.Append_Vector (Back);
         end Lift;

         Next : Positive := Flow_Items + 1;
      begin
         if Float_Ranges.Is_Empty then
            return;
         end if;
         for R of Float_Ranges loop
            for K in R.First .. Natural'Min (R.Last, Count) loop
               Raised (K) := True;
            end loop;
         end loop;
         Lift (1, Flow_Items);
         --  The absolutes' ranges follow one another, from the flow's end.
         for R of Absolute_Ranges loop
            Lift (Next, R.First - 1);
            Lift (R.First, R.Last);
            Next := R.Last + 1;
         end loop;
         Lift (Next, Count);
         Result.Items := Moved;
      end Raise_Floats;

      --  Each clipping block's padding box, where it ended up, clips the
      --  items inside it on the axes it clips, and the links too, so
      --  what is hidden takes no clicks.
      procedure Apply_Clips is
         function Meet (A, B : Rectangle) return Rectangle is
            X1 : constant Pixel_Type := Pixel_Type'Max (A.X, B.X);
            Y1 : constant Pixel_Type := Pixel_Type'Max (A.Y, B.Y);
            X2 : constant Pixel_Type := Pixel_Type'Min (A.X + A.Width, B.X + B.Width);
            Y2 : constant Pixel_Type := Pixel_Type'Min (A.Y + A.Height, B.Y + B.Height);
         begin
            return (X1, Y1, Pixel_Type'Max (0.0, X2 - X1), Pixel_Type'Max (0.0, Y2 - Y1));
         end Meet;

         Far : constant Pixel_Type := 1.0E7;
      begin
         for C of Clips loop
            declare
               G   : constant Rectangle := Result.Items (C.Panel).Geometry;
               Box : constant Rectangle :=
                 (X      => (if C.Clip_X then G.X + C.Border.Left else -Far),
                  Y      => (if C.Clip_Y then G.Y + C.Border.Top else -Far),
                  Width  =>
                    (if C.Clip_X
                     then Pixel_Type'Max (0.0, G.Width - C.Border.Left - C.Border.Right)
                     else 2.0 * Far),
                  Height =>
                    (if C.Clip_Y
                     then Pixel_Type'Max (0.0, G.Height - C.Border.Top - C.Border.Bottom)
                     else 2.0 * Far));
            begin
               for K in C.First_Item .. Natural'Min (C.Last_Item, Natural (Result.Items.Length)) loop
                  declare
                     It : Item renames Result.Items.Reference (K);
                  begin
                     It.Clip := (if It.Has_Clip then Meet (It.Clip, Box) else Box);
                     It.Has_Clip := True;
                  end;
               end loop;
               for K in C.First_Link .. Natural'Min (C.Last_Link, Natural (Result.Links.Length)) loop
                  Result.Links.Reference (K).Geometry :=
                    Meet (Result.Links (K).Geometry, Box);
               end loop;
            end;
         end loop;
      end Apply_Clips;

      procedure Apply_Shifts is
      begin
         for S of Shifts loop
            for K in S.First_Item .. Natural'Min (S.Last_Item, Natural (Result.Items.Length)) loop
               Result.Items.Reference (K).Geometry.X := Result.Items (K).Geometry.X + S.DX;
               Result.Items.Reference (K).Geometry.Y := Result.Items (K).Geometry.Y + S.DY;
            end loop;
            for K in S.First_Link .. Natural'Min (S.Last_Link, Natural (Result.Links.Length)) loop
               Result.Links.Reference (K).Geometry.X := Result.Links (K).Geometry.X + S.DX;
               Result.Links.Reference (K).Geometry.Y := Result.Links (K).Geometry.Y + S.DY;
            end loop;
         end loop;
      end Apply_Shifts;
   begin
      Self.Stats.Bidi_Blocks := 0;
      Self.Stats.Bidi_Unordered := 0;
      Self.Stats.Bidi_Undrawn := 0;
      Result.Items.Clear;
      Result.Links.Clear;
      --  A placeholder so every index below lines up; emission gives it
      --  the widget's own box, which is not part of the document.
      Result.Items.Append
        (Make_Panel (Main_Part, (0.0, 0.0, 0.0, 0.0), 0));

      if not Has_Visible_Area (Content) then
         return;
      end if;

      if not Self.Nodes.Is_Empty then
         Document_Rules := Element_Cascade_Rules (Self, 1);
      end if;

      Document_Style := Resolve_Element_Style (Document_Rules, Text_Part_Style, True);
      Cascade_Font_Size (Document_Style, Text_Part_Style);

      declare
         Line : constant Line_Metrics := Line_Of (Document_Style);
      begin
         Line_Base_H := Pixel_Type'Max (1.0, Line.Height);
         Line_Base_Ascent := Pixel_Type'Max (1.0, Line.Ascent);
         Line_Base_Descent := Pixel_Type'Max (0.0, Line.Descent);
      end;
      Current_Line_H := Line_Base_H;
      Current_Line_Ascent := Line_Base_Ascent;
      Current_Line_Descent := Line_Base_Descent;
      Current_Line_Align := Document_Style.Text_Align;
      Current_Line_RTL := Document_Style.Direction = Dir_RTL;

      if Natural (Self.Nodes.Length) > 0 then
         --  The canvas, behind everything, takes html's background; else
         --  the body element's, which then paints none of its own. Without
         --  a body element, the root (html and body rules) is the body.
         declare
            function Painted (S : Resolved_Style) return Boolean is
              (S.Background_Color /= Default_Background
               or else S.Background_Image /= Default_Background_Image);
            From : Resolved_Style := Document_Style;
         begin
            if Self.Body_Element /= 0 then
               if Opt_Bg_Color.Is_Set (Self.Html_Background)
                 or else Opt_Bg_Image.Is_Set (Self.Html_Background_Image)
               then
                  declare
                     Html : constant Resolved_Style :=
                       Resolve_Element_Style
                         ((Background_Color => Self.Html_Background,
                           Background_Image => Self.Html_Background_Image,
                           others           => <>),
                          Text_Part_Style, True);
                  begin
                     From.Background_Color := Html.Background_Color;
                     From.Background_Image := Html.Background_Image;
                  end;
               else
                  declare
                     Body_Style : constant Resolved_Style :=
                       Resolve_Element_Style
                         (Element_Cascade_Rules (Self, Self.Body_Element), Document_Style, True);
                  begin
                     From.Background_Color := Body_Style.Background_Color;
                     From.Background_Image := Body_Style.Background_Image;
                     if Painted (Body_Style) then
                        Canvas_Body := Self.Body_Element;
                     end if;
                  end;
               end if;
            end if;
            if Painted (From) then
               declare
                  Canvas : Resolved_Style;
                  It     : Item := Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0);
               begin
                  Canvas.Background_Color := From.Background_Color;
                  Canvas.Background_Image := From.Background_Image;
                  Canvas.Opacity := From.Opacity;
                  Canvas.Visibility := From.Visibility;
                  It.Has_Style_Override := True;
                  It.Style_Override := Intern (Canvas);
                  Result.Items.Append (It);
                  Canvas_Index := Natural (Result.Items.Last_Index);
               end;
            end if;
         end;

         if Self.Nodes (1).Kind = Element_Node then
            Layout_Node (1, Text_Part_Style, "");
         end if;
      end if;

      Flush_Pending_Margin;
      Finalize_Line;

      --  The flow's own items: absolutes scroll, but do not size the
      --  document for a container that measures it.
      Flow_Items := Natural (Result.Items.Length);
      Lay_Out_Absolutes;
      Apply_Shifts;
      for Panel of Masked loop
         Fill_Mask (Panel);
      end loop;
      Apply_Clips;
      Raise_Floats;

      declare
         Content_End_Y : Pixel_Type :=
           (if Has_Line_Content then Y + Current_Line_H else Y);
         Flow_End_Y    : Pixel_Type := Content_End_Y;
      begin
         for I in 2 .. Natural (Result.Items.Length) loop
            declare
               It : constant Item := Result.Items.Element (I);
               Bottom : constant Pixel_Type := It.Geometry.Y + It.Geometry.Height;
            begin
               if Bottom > Content_End_Y then
                  Content_End_Y := Bottom;
               end if;
               if I <= Flow_Items and then Bottom > Flow_End_Y then
                  Flow_End_Y := Bottom;
               end if;
            end;
         end loop;

         Result.Scroll_H :=
           Pixel_Type'Max (Content.Height, Content_End_Y);
         if Canvas_Index > 0 then
            Result.Items.Reference (Canvas_Index).Geometry :=
              (0.0, 0.0, Content.Width, Result.Scroll_H);
         end if;

         --  Track the document's intrinsic size so Measure_Content can
         --  return it.  Cached_Content_H is the real (un-clamped) bottom
         --  of the last block — what the parent flex should size to,
         --  not the max(viewport, content) value that Scroll_Content_H
         --  holds for scrollbar math.
         Result.Content_W := Content.Width;
         Result.Content_H := Pixel_Type'Max (0.0, Flow_End_Y);
      end;

      Result.Viewport_H := Content.Height;
      --  Reached only when the widget had somewhere to lay out. An early
      --  return leaves the previous metrics standing, as before.
      Result.Sized := True;
   end Layout_Document;
   procedure Emit_Items (Self : in out Html_View; L : Document_Layout) is
      Main_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      Content : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
      Origin_X : constant Pixel_Type := Content.X;
      Origin_Y : constant Pixel_Type := Content.Y - Get_Scroll_Offset_Y (Self);

      function Placed (R : Rectangle) return Rectangle is
        ((X => R.X + Origin_X, Y => R.Y + Origin_Y,
          Width => R.Width, Height => R.Height));

      --  A link scrolled out of the viewport must not answer a click
      --  inside it, so the clip is applied where the viewport is known.
      function Clipped (R : Rectangle) return Rectangle is
         X1 : constant Pixel_Type := Pixel_Type'Max (R.X, Content.X);
         Y1 : constant Pixel_Type := Pixel_Type'Max (R.Y, Content.Y);
         X2 : constant Pixel_Type :=
           Pixel_Type'Min (R.X + R.Width, Content.X + Content.Width);
         Y2 : constant Pixel_Type :=
           Pixel_Type'Min (R.Y + R.Height, Content.Y + Content.Height);
      begin
         return (X => X1, Y => Y1,
                 Width  => Pixel_Type'Max (0.0, X2 - X1),
                 Height => Pixel_Type'Max (0.0, Y2 - Y1));
      end Clipped;

      --  A band above and below the viewport. It covers what paints
      --  outside a rectangle in ways this cannot measure -- an
      --  antialiased fringe, a glyph that overhangs its line box -- and
      --  keeps the emitted set from churning at the exact boundary
      --  while a scroll is under way.
      Overscan : constant Pixel_Type :=
        Pixel_Type'Max (64.0, Content.Height / 2.0);

      Band : constant Rectangle :=
        (X      => Content.X,
         Y      => Content.Y - Overscan,
         Width  => Content.Width,
         Height => Content.Height + 2.0 * Overscan);

      --  What an item can actually paint over. The same helper the
      --  renderer's expansion is derived from, so an item is never
      --  dropped while its shadow still reaches the viewport.
      function Paint_Bounds (It : Item; R : Rectangle) return Rectangle is
        (if It.Has_Style_Override
         then Item_Paint_Bounds (Ref (It.Style_Override).all, R)
         else Item_Paint_Bounds
                (Ref (Get_Resolved_Part_Handle (Self, It.Part)).all, R));

      function Overlaps_Band (R : Rectangle) return Boolean is
        (R.Y + R.Height >= Band.Y and then R.Y <= Band.Y + Band.Height);

      First : Boolean := True;
   begin
      Clear_Items (Self);
      for It of L.Items loop
         declare
            Placed_Item : Item := It;
         begin
            --  The main panel is the widget's own box, not part of the
            --  document that scrolls inside it, and it is always drawn.
            if First then
               Placed_Item.Geometry := Self.Geometry;
               First := False;
               Add_Item (Self, Placed_Item);
            else
               Placed_Item.Geometry := Placed (It.Geometry);
               if It.Has_Clip then
                  Placed_Item.Clip := Placed (It.Clip);
               end if;
               --  Only what the viewport can show is emitted. The
               --  document's size and scroll extent come from the whole
               --  layout, so what is left out costs nothing but the
               --  copy. Order and z-order survive because this walks
               --  the layout in order and only skips. What an unseen
               --  element holds is left out too.
               if not (It.Has_Style_Override
                       and then Is_Unseen (Ref (It.Style_Override).all))
                 and then Overlaps_Band (Paint_Bounds (It, Placed_Item.Geometry))
               then
                  Add_Item (Self, Placed_Item);
               end if;
            end if;
         end;
      end loop;

      --  Hit testing cannot reach outside the viewport either, so the
      --  same band decides which links are worth keeping.
      Self.Links.Clear;
      for Frag of L.Links loop
         declare
            Placed_Frag : constant Rectangle := Placed (Frag.Geometry);
         begin
            if not Frag.Hidden and then Overlaps_Band (Placed_Frag) then
               Self.Links.Append
                 (Link_Fragment'(Geometry => Clipped (Placed_Frag),
                                 Href     => Frag.Href,
                                 Node     => Frag.Node,
                                 Hidden   => False));
            end if;
         end;
      end loop;

      if L.Sized then
         Self.Scroll_Content_H  := L.Scroll_H;
         Self.Cached_Content_W  := L.Content_W;
         Self.Cached_Content_H  := L.Content_H;
         Self.Scroll_Viewport_H := L.Viewport_H;
         Update_Scrollbar_Geometry (Self);
      end if;
   end Emit_Items;

   function Current_Key (Self : Html_View) return Cache_Key is
      Main_Style : constant Resolved_Style :=
        Get_Resolved_Part_Style (Self, Main_Part);
      Content : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
   begin
      return
        (Valid      => True,
         Doc_Gen    => Self.Doc_Generation,
         Font_Gen   => Adi.Font.Environment_Generation,
         Store_Gen  => Adi.Resolved_Styles.Generation,
         Content_W  => Content.Width,
         Content_H  => Content.Height,
         DIP_Scale  => Get_Active_DIP_Scale,
         UI_Scale   => Get_Active_UI_Scale,
         Text_Scale => Get_Active_Text_Scale,
         HTML_Scale => Self.Content_Scale,
         Px_To_Dip  => Get_Px_Maps_To_Dip,
         Root_Font  => Self.Root_Font_Size,
         Main_Style => Main_Style,
         Text_Style => Get_Resolved_Part_Style (Self, Text_Part),
         --  A pointer that has left the view hovers nothing in it.
         Hover_Node  =>
           (if Self.Dynamic_Rules and then Get_States (Self) (State_Hovered)
            then Self.Hovered_Node else 0),
         Active_Node => (if Self.Dynamic_Rules then Self.Active_Node else 0));
   end Current_Key;

   --  The buffer must never have been rendered: rendering fills the
   --  TTF and font caches on the items it draws, and those belong to
   --  the copies in Self.Items, not to a layout that outlives them.
   function Unrendered (L : Document_Layout) return Boolean is
      use type Adi.SDL.TTF.TextEngine.TTF_Text_Access;
   begin
      return (for all It of L.Items =>
                It.Cached_TTF_Text = null and then It.Cached_Font = null);
   end Unrendered;

   --  The sheet again for a viewport whose media queries answer
   --  otherwise than the one it was loaded for.
   procedure Follow_Media (Self : in out Html_View) is
   begin
      if Adi.CSS_Media.Answers (Self.Media_Queries, Media_Viewport (Self))
           /= To_String (Self.Media_Answers)
      then
         Load_Combined_CSS (Self, To_String (Self.Document_CSS));
      end if;
   end Follow_Media;

   --  What of the measurements kept still holds for a layout of Key:
   --  none once anything a measurement reads has changed (the document,
   --  its styles, fonts, size, scale, what is hovered or pressed); else
   --  all but those of generated nodes, made again by each layout, and
   --  those holding an image that has loaded since.
   procedure Keep_Trials (Self : in out Html_View; Key : Cache_Key) is
      Last_Node : constant Natural := Natural (Self.Nodes.Length);
      Env       : Cache_Key := Key;

      package Loaded_Maps is new Ada.Containers.Indefinite_Hashed_Maps
        (Key_Type => String, Element_Type => Boolean,
         Hash => Ada.Strings.Hash, Equivalent_Keys => "=");
      --  Each image asked about once.
      Asked : Loaded_Maps.Map;

      function Loaded (Src : Unbounded_String) return Boolean is
         S : constant String := To_String (Src);
         C : constant Loaded_Maps.Cursor := Asked.Find (S);
      begin
         if Loaded_Maps.Has_Element (C) then
            return Loaded_Maps.Element (C);
         end if;
         declare
            Now : constant Boolean := Adi.Image.Is_Valid (Resolve_Image (Self, S));
         begin
            Asked.Insert (S, Now);
            return Now;
         end;
      end Loaded;
   begin
      Env.Valid := True;
      if not Self.Trials_Key.Valid or else Self.Trials_Key /= Env then
         Self.Trials.Clear;
         Self.Trials_Key := Env;
         return;
      end if;
      declare
         Position : Trial_Maps.Cursor := Self.Trials.First;
         Next     : Trial_Maps.Cursor;
      begin
         while Trial_Maps.Has_Element (Position) loop
            Next := Trial_Maps.Next (Position);
            if Trial_Maps.Key (Position).Node > Last_Node
              or else (for some Src of Trial_Maps.Element (Position).Unloaded => Loaded (Src))
            then
               Self.Trials.Delete (Position);
            end if;
            Position := Next;
         end loop;
      end;
   end Keep_Trials;

   procedure Layout_And_Build (Self : in out Html_View) is
   begin
      Follow_Media (Self);
      declare
         Key : constant Cache_Key := Current_Key (Self);
      begin
      if not Self.Layout_Key.Valid or else Self.Layout_Key /= Key then
         Self.Layout_Passes := Self.Layout_Passes + 1;
         --  Generated nodes go only with the cascade they came from.
         Follow_Pointer (Self);
         if not Self.Generated_Current then
            Drop_Generated (Self);
            Self.Generated_Current := True;
         end if;
         Keep_Trials (Self, Key);
         Self.Stats.Cascade_Time := 0.0;
         Self.Stats.Cascades := 0;
         Self.Stats.Trials := 0;
         declare
            Started  : constant Adi.Clock.Time := Adi.Clock.Now;
            Measures : constant Natural := Text_Measures;
            Spent    : constant Duration := Text_Time;
         begin
            declare
               Gate : constant Boolean := Bidi_Possible (Self);
            begin
               Layout_Document (Self, Self.Layout_Cache);
               --  The layout met what needs bidi reordering only as it
               --  went, a style with direction: rtl or generated text: once
               --  more with every block read for it.
               if Bidi_Possible (Self) /= Gate then
                  Self.Trials.Clear;
                  Layout_Document (Self, Self.Layout_Cache);
               end if;
            end;
            --  The measurements hold for what the layout left: fonts it
            --  loaded were loaded before anything measured with them.
            Self.Trials_Key := Current_Key (Self);
            Self.Stats.Layout_Time := Since (Started);
            Self.Stats.Text_Measures := Text_Measures - Measures;
            Self.Stats.Text_Time := Text_Time - Spent;
         end;
         Self.Stats.Layouts := Self.Stats.Layouts + 1;
         Self.Layout_Key := Key;
         pragma Assert (Unrendered (Self.Layout_Cache),
                        "a rendered layout must not be cached");
      end if;

      pragma Assert (Unrendered (Self.Layout_Cache),
                     "the cached layout must still be unrendered");
      declare
         Started : constant Adi.Clock.Time := Adi.Clock.Now;
      begin
         Emit_Items (Self, Self.Layout_Cache);
         Self.Stats.Emit_Time := Since (Started);
      end;
      end;
   end Layout_And_Build;

   function Create return Html_View_Access is
      Result : constant Html_View_Access := new Html_View;
   begin
      Set_Flag (Result.all, Visible, True);
      Set_Flag (Result.all, Clickable, True);
      --  No styles of its own: a fresh view brings neither appearance
      --  nor layout behaviour. Scrolling is opt-in, like any other
      --  widget -- declare overflow-y: auto to make it a viewport, or
      --  leave it visible to size the widget to its document.
      Register_Widget (Widget_Access (Result));
      return Result;
   end Create;

   -------------------
   -- Create_Handle --
   -------------------

   function Create_Handle return Html_View_Handle is
   begin
      return (Id => Get_Handle (Create.all).Id);
   end Create_Handle;

   ----------------------
   -- Handle bridge --
   ----------------------

   function To_Widget_Handle (H : Html_View_Handle) return Widget_Handle is
   begin
      return (Id => H.Id);
   end To_Widget_Handle;

   function Try_As_Html_View (H : Widget_Handle) return Html_View_Handle is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null and then Ptr.all in Html_View'Class then
         return (Id => H.Id);
      end if;
      return Null_Html_View_Handle;
   end Try_As_Html_View;

   function Is_Valid (H : Html_View_Handle) return Boolean is
   begin
      return Widget_Stores.Is_Valid (H.Id);
   end Is_Valid;

   function "+" (H : Html_View_Handle) return Widget_Handle is
   begin
      return To_Widget_Handle (H);
   end "+";

   procedure Set_Part_Styles
     (H : Html_View_Handle; Styles : Part_Style_Array) is
   begin
      Adi.Widget.Set_Part_Styles (To_Widget_Handle (H), Styles);
   end Set_Part_Styles;

   --------------------
   -- Handle methods --
   --------------------

   procedure Assets_Changed (Self : in out Html_View) is
   begin
      Self.Layout_Key.Valid := False;
      --  An image that arrives may change the document's height.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Assets_Changed;

   procedure Assets_Changed (H : Html_View_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Assets_Changed (Html_View (Ptr.all));
      end if;
   end Assets_Changed;

   procedure Set_HTML (H : Html_View_Handle; Source : String) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_HTML (Html_View (Ptr.all), Source);
      end if;
   end Set_HTML;

   function Get_HTML (H : Html_View_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_HTML (Html_View (Ptr.all));
      end if;
      return "";
   end Get_HTML;

   procedure Clear (H : Html_View_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Clear (Html_View (Ptr.all));
      end if;
   end Clear;

   procedure Set_Content_Scale (H : Html_View_Handle; Scale : Pixel_Type) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Content_Scale (Html_View (Ptr.all), Scale);
      end if;
   end Set_Content_Scale;

   function Get_Content_Scale (H : Html_View_Handle) return Pixel_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Content_Scale (Html_View (Ptr.all));
      end if;
      return 1.0;
   end Get_Content_Scale;

   procedure Connect_Link_Click
     (H : Html_View_Handle; CB : Link_Click_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Link_Click (Html_View (Ptr.all), CB);
      end if;
   end Connect_Link_Click;

   function Connect_Link_Click
     (H : Html_View_Handle; CB : Link_Click_Callback)
      return Link_Click_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Connect_Link_Click (Html_View (Ptr.all), CB);
      end if;
      return Link_Click_Signals.No_Connection;
   end Connect_Link_Click;

   procedure Disconnect_Link_Click
     (H : Html_View_Handle; Id : Link_Click_Signals.Connection_Id)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Link_Click (Html_View (Ptr.all), Id);
      end if;
   end Disconnect_Link_Click;

   procedure Set_On_Load_Asset
     (H : Html_View_Handle; Callback : Asset_Load_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_On_Load_Asset (Html_View (Ptr.all), Callback);
      end if;
   end Set_On_Load_Asset;

   procedure Set_On_Load_Resource
     (H : Html_View_Handle; Callback : Resource_Load_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_On_Load_Resource (Html_View (Ptr.all), Callback);
      end if;
   end Set_On_Load_Resource;

   procedure Set_Default_Stylesheet
     (H : Html_View_Handle; Path : String)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Default_Stylesheet (Html_View (Ptr.all), Path);
      end if;
   end Set_Default_Stylesheet;

   procedure Set_Default_Stylesheet_String
     (H : Html_View_Handle; CSS : String)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Default_Stylesheet_String (Html_View (Ptr.all), CSS);
      end if;
   end Set_Default_Stylesheet_String;

   function Get_Default_Stylesheet (H : Html_View_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Default_Stylesheet (Html_View (Ptr.all));
      end if;
      return "";
   end Get_Default_Stylesheet;

   procedure Set_HTML
     (Self   : in out Html_View;
      Source : String)
   is
   begin
      Self.Source := To_Unbounded_String (Source);
      Drop_Image_Cache (Self);
      Self.Inline_Style_Cache.Clear;
      Set_Scroll_Offset_Y (Self, 0.0);
      declare
         Started : constant Adi.Clock.Time := Adi.Clock.Now;
      begin
         Parse_HTML (Self, Source);
         --  Parse_HTML ends by loading the style, timed apart.
         Self.Stats.Parse_Time :=
           Duration'Max (0.0, Since (Started) - Self.Stats.Style_Time);
         Self.Stats.Nodes := Natural (Self.Nodes.Length);
      end;
      --  Invalidate measure cache so next layout pass re-measures the
      --  document — the new source may be a different height.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Set_HTML;

   function Get_HTML (Self : Html_View) return String is
   begin
      return To_String (Self.Source);
   end Get_HTML;

   function Get_Document_Mode (Self : Html_View) return Document_Mode is (Self.Mode);

   function Get_Document_Mode (H : Html_View_Handle) return Document_Mode is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then No_Quirks else Html_View (Ptr.all).Mode);
   end Get_Document_Mode;

   procedure Set_Quirks_Detection (Self : in out Html_View; Detect : Boolean) is
   begin
      if Self.Quirks_Detection = Detect then
         return;
      end if;
      Self.Quirks_Detection := Detect;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Quirks_Detection;

   function Get_Quirks_Detection (Self : Html_View) return Boolean is (Self.Quirks_Detection);

   function Get_Refresh (Self : Html_View) return Adi.HTML_Refresh.Refresh is (Self.Refresh);

   function Get_Refresh (H : Html_View_Handle) return Adi.HTML_Refresh.Refresh is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then Adi.HTML_Refresh.No_Refresh else Html_View (Ptr.all).Refresh);
   end Get_Refresh;

   procedure Set_Quirks_Detection (H : Html_View_Handle; Detect : Boolean) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Quirks_Detection (Html_View (Ptr.all), Detect);
      end if;
   end Set_Quirks_Detection;

   function Get_Quirks_Detection (H : Html_View_Handle) return Boolean is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Ptr /= null and then Html_View (Ptr.all).Quirks_Detection;
   end Get_Quirks_Detection;

   function Statistics (Self : Html_View) return Html_Statistics is (Self.Stats);

   function Statistics (H : Html_View_Handle) return Html_Statistics is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then (others => <>) else Html_View (Ptr.all).Stats);
   end Statistics;

   procedure Clear (Self : in out Html_View) is
   begin
      Self.Source := Null_Unbounded_String;
      Self.Nodes.Clear;
      Self.Pseudo_Nodes.Clear;
      Self.Details.Clear;
      Self.Pressed_Summary := 0;
      Self.Mode := No_Quirks;
      Self.Refresh := Adi.HTML_Refresh.No_Refresh;
      Self.Body_Element := 0;
      Self.Link_Color := Opt_Text_Color.Unset;
      Self.Table_Hints.Clear;
      Self.Directions.Clear;
      Self.Bidi_Text := False;
      Self.Bidi_Dir := False;
      Self.Bidi_RTL_Seen := False;
      Self.Links.Clear;
      Drop_Image_Cache (Self);
      Self.Inline_Style_Cache.Clear;
      Load_Combined_CSS (Self, "");

      --  Everything derived from the document goes with it: the cached
      --  measurements would otherwise report the old size until another
      --  layout ran, and the offset would scroll an empty view.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Set_Scroll_Offset_Y (Self, 0.0);

      --  Styling belongs to whoever applied it, and stays.
      Mark_Dirty (Self);
   end Clear;

   procedure Set_Content_Scale
     (Self  : in out Html_View;
      Scale : Pixel_Type)
   is
      New_Scale : constant Pixel_Type := Pixel_Type'Max (0.01, Scale);
   begin
      if abs (Self.Content_Scale - New_Scale) <= 0.0001 then
         return;
      end if;

      Self.Content_Scale := New_Scale;
      Mark_Dirty (Self);
   end Set_Content_Scale;

   function Get_Content_Scale (Self : Html_View) return Pixel_Type is
   begin
      return Self.Content_Scale;
   end Get_Content_Scale;

   procedure Connect_Link_Click
     (Self : in out Html_View; CB : Link_Click_Callback)
   is
   begin
      Self.Link_Click.Connect (CB);
   end Connect_Link_Click;

   function Connect_Link_Click
     (Self : in out Html_View; CB : Link_Click_Callback)
      return Link_Click_Signals.Connection_Id
   is
   begin
      return Self.Link_Click.Connect (CB);
   end Connect_Link_Click;

   procedure Disconnect_Link_Click
     (Self : in out Html_View; Id : Link_Click_Signals.Connection_Id)
   is
   begin
      Self.Link_Click.Disconnect (Id);
   end Disconnect_Link_Click;

   procedure Set_On_Load_Asset
     (Self     : in out Html_View;
      Callback : Asset_Load_Callback)
   is
   begin
      Self.On_Load_Asset := Callback;
      Drop_Image_Cache (Self);
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Mark_Dirty (Self);
   end Set_On_Load_Asset;

   procedure Set_On_Load_Resource
     (Self     : in out Html_View;
      Callback : Resource_Load_Callback)
   is
   begin
      Self.On_Load_Resource := Callback;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_On_Load_Resource;

   --  The default sheet's text, and the same closed at its end, as a
   --  document's sheets are; its imports are not followed.
   procedure Set_Default_Text (Self : in out Html_View; CSS : String) is
      function No_Fetch (Reference, Media : String) return String is
         pragma Unreferenced (Reference, Media);
      begin
         return "";
      end No_Fetch;
      Spent  : Adi.CSS_Imports.Budget;
      Closed : Unbounded_String;
   begin
      Self.Default_CSS := To_Unbounded_String (CSS);
      if CSS'Length > 0 then
         Adi.CSS_Imports.Expand (CSS, "", No_Fetch'Access, Spent, Closed);
      end if;
      Self.Default_Closed := Closed;
      Self.Default_Queries := Adi.CSS_Media.Queries (To_String (Closed));
      Self.Default_Counted := False;
   end Set_Default_Text;

   procedure Set_Default_Stylesheet
     (Self : in out Html_View;
      Path : String)
   is
   begin
      if Path'Length = 0 then
         Set_Default_Text (Self, "");
      else
         begin
            Set_Default_Text (Self, Read_File (Path));
         exception
            when others =>
               Adi.Log.Error
                 ("Html_View: failed to read default stylesheet: " & Path);
               Set_Default_Text (Self, "");
         end;
      end if;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Default_Stylesheet;

   procedure Set_Default_Stylesheet_String
     (Self : in out Html_View;
      CSS  : String)
   is
   begin
      Set_Default_Text (Self, CSS);
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Default_Stylesheet_String;

   function Get_Default_Stylesheet (Self : Html_View) return String is
   begin
      return To_String (Self.Default_CSS);
   end Get_Default_Stylesheet;

   overriding procedure Build_Items (Self : in out Html_View) is
   begin
      Layout_And_Build (Self);
   end Build_Items;

   overriding procedure Layout (Self : in out Html_View) is
   begin
      null;
   end Layout;

   overriding function Measure_Content (Self : Html_View) return Size_2D is
      Main_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      --  Before Layout_And_Build has run this reports a stub, so the parent
      --  flex has something to assign; afterwards the document size.
      --  Scroll_Content_H is independent of the slot.
      W : constant Pixel_Type :=
        (if Self.Cached_Content_W > 0.0 then Self.Cached_Content_W
         else 320.0);
      H : constant Pixel_Type :=
        (if Self.Cached_Content_H > 0.0 then Self.Cached_Content_H
         else 120.0);
   begin
      return Outer_Size ((W, H), Main_Style);
   end Measure_Content;

   --  Opens or closes the details element whose shown summary is
   --  Summary: the document is styled and laid out again.
   procedure Toggle_Summary (Self : in out Html_View; Summary : Positive) is
      Details : constant Natural := Details_Of_Summary (Self, Summary);
   begin
      if Details = 0 then
         return;
      end if;
      Self.Details.Reference (Details).Open := not Self.Details.Element (Details).Open;
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Self.Cascades.Clear;
      Self.Generated_Current := False;
      Reset_Custom_Sets (Self);
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Toggle_Summary;

   overriding procedure On_Mouse_Down
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1)
   is
      pragma Unreferenced (Clicks);
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      if Button /= Left_Button then
         return;
      end if;

      if Handle_Scroll_Mouse_Down (Self, X, Y, Button) then
         return;
      end if;

      if Href'Length > 0 then
         Self.Pressed_Is_Link := True;
         Self.Pressed_Href := To_Unbounded_String (Href);
      else
         Self.Pressed_Is_Link := False;
         Self.Pressed_Href := Null_Unbounded_String;
      end if;

      Self.Active_Node := Link_Node_At (Self, X, Y);
      Self.Pressed_Summary :=
        (if Href'Length = 0 and then Self.Active_Node /= 0
           and then Details_Of_Summary (Self, Self.Active_Node) /= 0
         then Self.Active_Node else 0);
      if Self.Dynamic_Rules and then Self.Active_Node /= 0 then
         Mark_Dirty (Self);
      end if;
   end On_Mouse_Down;

   overriding procedure On_Mouse_Move
     (Self : in out Html_View;
      X, Y : Pixel_Type)
   is
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      Handle_Scroll_Mouse_Move (Self, X, Y);

      if Href /= To_String (Self.Hovered_Href) then
         Self.Hovered_Href := To_Unbounded_String (Href);
         Mark_Dirty (Self);
      end if;

      declare
         Node : constant Natural := Link_Node_At (Self, X, Y);
      begin
         if Node /= Self.Hovered_Node then
            Self.Hovered_Node := Node;
            Mark_Dirty (Self);
         end if;
      end;
   end On_Mouse_Move;

   overriding procedure On_Mouse_Up
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button)
   is
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      Handle_Scroll_Mouse_Up (Self, Button);

      if Button = Left_Button
        and then Self.Pressed_Is_Link
        and then Href'Length > 0
        and then Href = To_String (Self.Pressed_Href)
        and then Self.Link_Click.Subscriber_Count > 0
      then
         declare
            S_H : constant Html_View_Handle :=
              Try_As_Html_View (Get_Handle (Widget'Class (Self)));
            H : constant String := Href;
            procedure Call (CB : Link_Click_Callback) is
            begin CB (S_H, H); end Call;
            procedure Emit is new Link_Click_Signals.For_Each (Call);
         begin
            Emit (Self.Link_Click);
         end;
      elsif Button = Left_Button and then Self.Pressed_Is_Link then
         Adi.Log.Debug ("Html_View: link click did not resolve on mouse up");
      elsif Button = Left_Button and then Self.Pressed_Summary /= 0
        and then Href'Length = 0
        and then Link_Node_At (Self, X, Y) = Self.Pressed_Summary
      then
         Toggle_Summary (Self, Self.Pressed_Summary);
      end if;

      Self.Pressed_Is_Link := False;
      Self.Pressed_Summary := 0;
      Self.Pressed_Href := Null_Unbounded_String;
      if Self.Active_Node /= 0 then
         Self.Active_Node := 0;
         Mark_Dirty (Self);
      end if;
   end On_Mouse_Up;

end Adi.Widget.Html_View;
