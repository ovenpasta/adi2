--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Strings;
with Ada.Strings.Fixed;
with Adi.C_Text;
with Adi.UTF8;

package body Adi.Widget.Html_View.Markup is

   package Fix renames Ada.Strings.Fixed;
   package Char renames Ada.Characters.Handling;

   function Joined (A, B : String) return String is
      Result : Unbounded_String := To_Unbounded_String (A);
   begin
      Append (Result, B);
      return To_String (Result);
   end Joined;

   function Lower (S : String) return String is (Char.To_Lower (S));

   function Trimmed (S : String) return String is
     (Fix.Trim (S, Ada.Strings.Both));

   function Is_Whitespace (C : Character) return Boolean is
     (C = ' ' or else C = ASCII.HT or else C = ASCII.LF or else C = ASCII.CR);

   --  U+FFFD in UTF-8.
   Replacement : constant String :=
     [Character'Val (16#EF#), Character'Val (16#BF#), Character'Val (16#BD#)];

   function Has_NUL (S : String) return Boolean is
     (Adi.C_Text.Shown_Last (S) < S'Last);

   --  Built on the heap: S may be as long as its page.
   function NUL_Replaced (S : String) return String is
      Result : Unbounded_String;
   begin
      for C of S loop
         if C = ASCII.NUL then
            Append (Result, Replacement);
         else
            Append (Result, C);
         end if;
      end loop;
      return To_String (Result);
   end NUL_Replaced;

   function NUL_Dropped (S : String) return String is
      Result : Unbounded_String;
   begin
      for C of S loop
         if C /= ASCII.NUL then
            Append (Result, C);
         end if;
      end loop;
      return To_String (Result);
   end NUL_Dropped;

   function LF_Newlines (S : String) return String is
      Result : Unbounded_String;
      From   : Positive := S'First;
   begin
      for I in S'Range loop
         if S (I) = ASCII.CR then
            Append (Result, S (From .. I - 1));
            if I = S'Last or else S (I + 1) /= ASCII.LF then
               Append (Result, ASCII.LF);
            end if;
            From := I + 1;
         end if;
      end loop;
      Append (Result, S (From .. S'Last));
      return To_String (Result);
   end LF_Newlines;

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
        or else Name = "listing"
        or else Name = "xmp"
        or else Name = "plaintext"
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

   package Tag_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => HTML_Tag,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");

   Tags_By_Name : Tag_Maps.Map;

   function Tag_Of (Name : String) return HTML_Tag is
      Position : constant Tag_Maps.Cursor :=
        (if Name'Length in 1 .. 10 then Tags_By_Name.Find (Name) else Tag_Maps.No_Element);
   begin
      return (if Tag_Maps.Has_Element (Position) then Tag_Maps.Element (Position) else Unknown);
   end Tag_Of;

   function Name_Of (Tag : HTML_Tag) return String is
     (ASCII_Lower (Ada.Strings.Fixed.Delete (Tag'Image, 1, 4)));

   --  An attribute's name and value in a tag's text, the value empty
   --  where none is written.
   type Attribute_Span is record
      Name_First, Value_First : Positive := 1;
      Name_Last, Value_Last   : Natural := 0;
   end record;

   --  HTML's tokenizer from "before attribute name": the attribute at or
   --  after I, I left after it. Found False at the tag's end, a > or the
   --  end of S, where I is left; Slash then tells whether a / came right
   --  before it. A quote no other closes leaves I past S.
   procedure Next_Attribute
     (S : String; I : in out Natural; Found : out Boolean; A : out Attribute_Span; Slash : out Boolean)
   is
      procedure Skip_Spaces is
      begin
         while I <= S'Last and then Is_HTML_Space (S (I)) loop
            I := I + 1;
         end loop;
      end Skip_Spaces;
   begin
      Slash := False;
      A := (others => <>);
      while I <= S'Last and then (S (I) = '/' or else Is_HTML_Space (S (I))) loop
         Slash := S (I) = '/';
         I := I + 1;
      end loop;
      Found := I <= S'Last and then S (I) /= '>';
      if not Found then
         return;
      end if;
      --  An = first is the name's.
      A.Name_First := I;
      loop
         I := I + 1;
         exit when I > S'Last or else S (I) in '/' | '>' | '=' or else Is_HTML_Space (S (I));
      end loop;
      A.Name_Last := I - 1;
      Skip_Spaces;
      if I > S'Last or else S (I) /= '=' then
         return;
      end if;
      I := I + 1;
      Skip_Spaces;
      if I <= S'Last and then S (I) in '"' | ''' then
         declare
            Quote : constant Character := S (I);
         begin
            I := I + 1;
            A.Value_First := I;
            while I <= S'Last and then S (I) /= Quote loop
               I := I + 1;
            end loop;
            A.Value_Last := I - 1;
            I := I + 1;
         end;
      elsif I <= S'Last then
         A.Value_First := I;
         while I <= S'Last and then S (I) /= '>' and then not Is_HTML_Space (S (I)) loop
            I := I + 1;
         end loop;
         A.Value_Last := I - 1;
      end if;
   end Next_Attribute;

   --  Past the name of the tag whose text S is, from I.
   procedure Skip_Tag_Name (S : String; I : in out Natural) is
   begin
      while I <= S'Last and then S (I) not in '/' | '>' and then not Is_HTML_Space (S (I)) loop
         I := I + 1;
      end loop;
   end Skip_Tag_Name;

   function Find_Tag_End (Source : String; First : Positive) return Natural is
      I            : Natural := First;
      Found, Slash : Boolean := True;
      A            : Attribute_Span;
   begin
      Skip_Tag_Name (Source, I);
      while Found loop
         Next_Attribute (Source, I, Found, A, Slash);
      end loop;
      return (if I <= Source'Last then I else 0);
   end Find_Tag_End;

   function Comment_End (Source : String; First : Positive) return Natural is
   begin
      --  <!--> and <!---> end where they start.
      if First <= Source'Last and then Source (First) = '>' then
         return First;
      elsif First < Source'Last and then Source (First .. First + 1) = "->" then
         return First + 1;
      end if;
      for I in First .. Source'Last - 2 loop
         if Source (I) = '-' and then Source (I + 1) = '-' then
            if Source (I + 2) = '>' then
               return I + 2;
            elsif Source (I + 2) = '!' and then I + 3 <= Source'Last and then Source (I + 3) = '>' then
               return I + 3;
            end if;
         end if;
      end loop;
      return 0;
   end Comment_End;

   function Text_End (Source : String; First : Positive; Name : String) return Positive is

      --  Name, in any case, is at I, and ends there as a tag's.
      function Names (I : Positive) return Boolean is
        (I + Name'Length <= Source'Last
         and then (Source (I + Name'Length) in '/' | '>' or else Is_HTML_Space (Source (I + Name'Length)))
         and then ASCII_Lower (Source (I .. I + Name'Length - 1)) = Name);

      --  In a script, after <!--; and inside it, after a script start tag.
      Escaped, Nested : Boolean := False;
      Script          : constant Boolean := Name = "script";
   begin
      for I in First .. Source'Last - 2 loop
         if Source (I) = '<' then
            if Source (I + 1) = '/' and then Names (I + 2) then
               if not Nested then
                  return I;
               end if;
               Nested := False;
            elsif not Script then
               null;
            elsif Escaped then
               Nested := Nested or else Names (I + 1);
            elsif I + 3 <= Source'Last and then Source (I + 1 .. I + 3) = "!--" then
               Escaped := True;
            end if;
         elsif Escaped and then Source (I .. I + 2) = "-->" then
            Escaped := False;
            Nested := False;
         end if;
      end loop;
      return Source'Last + 1;
   end Text_End;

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
               Stop := Comment_End (Source, I + 4);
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

   --  Built where the result is returned, on the secondary stack: a name
   --  may be as long as its page.
   function ASCII_Lower (S : String) return String is
   begin
      return Result : String (1 .. S'Length) do
         for K in S'Range loop
            Result (K - S'First + 1) :=
              (if S (K) in 'A' .. 'Z'
               then Character'Val (Character'Pos (S (K)) + 32) else S (K));
         end loop;
      end return;
   end ASCII_Lower;

   function Raw_Tag_Name (S : String; NULs : Boolean := True) return String is
      I : Natural := S'First;
   begin
      Skip_Tag_Name (S, I);
      return (if NULs and then Has_NUL (S (S'First .. I - 1))
              then NUL_Replaced (S (S'First .. I - 1)) else S (S'First .. I - 1));
   end Raw_Tag_Name;

   function Extract_Tag_Name (S : String; NULs : Boolean := True) return String is
     (ASCII_Lower (Raw_Tag_Name (S, NULs)));

   procedure Scan_Attributes
     (Tag_Content : String;
      Process     : not null access procedure
        (Key : String; First : Positive; Last : Natural; Stop : out Boolean))
   is
      I            : Natural := Tag_Content'First;
      Found, Slash : Boolean;
      Stop         : Boolean := False;
      A            : Attribute_Span;
   begin
      while not Stop loop
         Next_Attribute (Tag_Content, I, Found, A, Slash);
         exit when not Found;
         Process (ASCII_Lower (Tag_Content (A.Name_First .. A.Name_Last)), A.Value_First, A.Value_Last, Stop);
      end loop;
   end Scan_Attributes;

   function Find_Attribute
     (Tag_Content : String;
      Name        : String;
      Found       : out Boolean) return String
   is
      Name_Low : constant String := ASCII_Lower (Name);
      Hit      : Boolean := False;
      Result   : Unbounded_String;

      procedure Take (Key : String; First : Positive; Last : Natural; Stop : out Boolean) is
      begin
         Stop := Key = Name_Low;
         if Stop then
            Hit := True;
            Result := To_Unbounded_String (Decode_Entities (Tag_Content (First .. Last), In_Attribute => True));
         end if;
      end Take;
   begin
      Scan_Attributes (Tag_Content, Take'Access);
      Found := Hit;
      return To_String (Result);
   end Find_Attribute;

   function Extract_Attribute
     (Tag_Content : String;
      Name        : String) return String
   is
      Found : Boolean;
   begin
      return Find_Attribute (Tag_Content, Name, Found);
   end Extract_Attribute;

   function Attribute_Text (Raw_Tag : String; NULs : Boolean := True) return String is
      I : Natural := Raw_Tag'First;
   begin
      Skip_Tag_Name (Raw_Tag, I);
      if NULs and then Has_NUL (Raw_Tag (I .. Raw_Tag'Last)) then
         return NUL_Replaced (Raw_Tag (I .. Raw_Tag'Last));
      end if;
      return Raw_Tag (I .. Raw_Tag'Last);
   end Attribute_Text;

   function Hex_Digit (C : Character) return Natural is
     (case C is
         when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
         when 'a' .. 'f' => Character'Pos (C) - Character'Pos ('a') + 10,
         when 'A' .. 'F' => Character'Pos (C) - Character'Pos ('A') + 10,
         when others     => 0);

   function Is_Hex (C : Character) return Boolean is
     (C in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F');

   --  HTML's named character references, sorted by
   --  name: each name, a colon, or an equals sign for one read without
   --  its semicolon too, its code points in hex joined by a plus sign,
   --  and a space.
   Named_References : constant String :=
     "AElig=C6 AMP=26 Aacute=C1 Abreve:102 Acirc=C2 Acy:410 Afr:1D504 Agrave=C0 Alpha:391 "
     & "Amacr:100 And:2A53 Aogon:104 Aopf:1D538 ApplyFunction:2061 Aring=C5 Ascr:1D49C Assign:2254 "
     & "Atilde=C3 Auml=C4 Backslash:2216 Barv:2AE7 Barwed:2306 Bcy:411 Because:2235 Bernoullis:212C "
     & "Beta:392 Bfr:1D505 Bopf:1D539 Breve:2D8 Bscr:212C Bumpeq:224E CHcy:427 COPY=A9 Cacute:106 "
     & "Cap:22D2 CapitalDifferentialD:2145 Cayleys:212D Ccaron:10C Ccedil=C7 Ccirc:108 Cconint:2230 "
     & "Cdot:10A Cedilla:B8 CenterDot:B7 Cfr:212D Chi:3A7 CircleDot:2299 CircleMinus:2296 "
     & "CirclePlus:2295 CircleTimes:2297 ClockwiseContourIntegral:2232 CloseCurlyDoubleQuote:201D "
     & "CloseCurlyQuote:2019 Colon:2237 Colone:2A74 Congruent:2261 Conint:222F ContourIntegral:222E "
     & "Copf:2102 Coproduct:2210 CounterClockwiseContourIntegral:2233 Cross:2A2F Cscr:1D49E "
     & "Cup:22D3 CupCap:224D DD:2145 DDotrahd:2911 DJcy:402 DScy:405 DZcy:40F Dagger:2021 Darr:21A1 "
     & "Dashv:2AE4 Dcaron:10E Dcy:414 Del:2207 Delta:394 Dfr:1D507 DiacriticalAcute:B4 "
     & "DiacriticalDot:2D9 DiacriticalDoubleAcute:2DD DiacriticalGrave:60 DiacriticalTilde:2DC "
     & "Diamond:22C4 DifferentialD:2146 Dopf:1D53B Dot:A8 DotDot:20DC DotEqual:2250 "
     & "DoubleContourIntegral:222F DoubleDot:A8 DoubleDownArrow:21D3 DoubleLeftArrow:21D0 "
     & "DoubleLeftRightArrow:21D4 DoubleLeftTee:2AE4 DoubleLongLeftArrow:27F8 "
     & "DoubleLongLeftRightArrow:27FA DoubleLongRightArrow:27F9 DoubleRightArrow:21D2 "
     & "DoubleRightTee:22A8 DoubleUpArrow:21D1 DoubleUpDownArrow:21D5 DoubleVerticalBar:2225 "
     & "DownArrow:2193 DownArrowBar:2913 DownArrowUpArrow:21F5 DownBreve:311 "
     & "DownLeftRightVector:2950 DownLeftTeeVector:295E DownLeftVector:21BD DownLeftVectorBar:2956 "
     & "DownRightTeeVector:295F DownRightVector:21C1 DownRightVectorBar:2957 DownTee:22A4 "
     & "DownTeeArrow:21A7 Downarrow:21D3 Dscr:1D49F Dstrok:110 ENG:14A ETH=D0 Eacute=C9 Ecaron:11A "
     & "Ecirc=CA Ecy:42D Edot:116 Efr:1D508 Egrave=C8 Element:2208 Emacr:112 EmptySmallSquare:25FB "
     & "EmptyVerySmallSquare:25AB Eogon:118 Eopf:1D53C Epsilon:395 Equal:2A75 EqualTilde:2242 "
     & "Equilibrium:21CC Escr:2130 Esim:2A73 Eta:397 Euml=CB Exists:2203 ExponentialE:2147 Fcy:424 "
     & "Ffr:1D509 FilledSmallSquare:25FC FilledVerySmallSquare:25AA Fopf:1D53D ForAll:2200 "
     & "Fouriertrf:2131 Fscr:2131 GJcy:403 GT=3E Gamma:393 Gammad:3DC Gbreve:11E Gcedil:122 "
     & "Gcirc:11C Gcy:413 Gdot:120 Gfr:1D50A Gg:22D9 Gopf:1D53E GreaterEqual:2265 "
     & "GreaterEqualLess:22DB GreaterFullEqual:2267 GreaterGreater:2AA2 GreaterLess:2277 "
     & "GreaterSlantEqual:2A7E GreaterTilde:2273 Gscr:1D4A2 Gt:226B HARDcy:42A Hacek:2C7 Hat:5E "
     & "Hcirc:124 Hfr:210C HilbertSpace:210B Hopf:210D HorizontalLine:2500 Hscr:210B Hstrok:126 "
     & "HumpDownHump:224E HumpEqual:224F IEcy:415 IJlig:132 IOcy:401 Iacute=CD Icirc=CE Icy:418 "
     & "Idot:130 Ifr:2111 Igrave=CC Im:2111 Imacr:12A ImaginaryI:2148 Implies:21D2 Int:222C "
     & "Integral:222B Intersection:22C2 InvisibleComma:2063 InvisibleTimes:2062 Iogon:12E "
     & "Iopf:1D540 Iota:399 Iscr:2110 Itilde:128 Iukcy:406 Iuml=CF Jcirc:134 Jcy:419 Jfr:1D50D "
     & "Jopf:1D541 Jscr:1D4A5 Jsercy:408 Jukcy:404 KHcy:425 KJcy:40C Kappa:39A Kcedil:136 Kcy:41A "
     & "Kfr:1D50E Kopf:1D542 Kscr:1D4A6 LJcy:409 LT=3C Lacute:139 Lambda:39B Lang:27EA "
     & "Laplacetrf:2112 Larr:219E Lcaron:13D Lcedil:13B Lcy:41B LeftAngleBracket:27E8 "
     & "LeftArrow:2190 LeftArrowBar:21E4 LeftArrowRightArrow:21C6 LeftCeiling:2308 "
     & "LeftDoubleBracket:27E6 LeftDownTeeVector:2961 LeftDownVector:21C3 LeftDownVectorBar:2959 "
     & "LeftFloor:230A LeftRightArrow:2194 LeftRightVector:294E LeftTee:22A3 LeftTeeArrow:21A4 "
     & "LeftTeeVector:295A LeftTriangle:22B2 LeftTriangleBar:29CF LeftTriangleEqual:22B4 "
     & "LeftUpDownVector:2951 LeftUpTeeVector:2960 LeftUpVector:21BF LeftUpVectorBar:2958 "
     & "LeftVector:21BC LeftVectorBar:2952 Leftarrow:21D0 Leftrightarrow:21D4 LessEqualGreater:22DA "
     & "LessFullEqual:2266 LessGreater:2276 LessLess:2AA1 LessSlantEqual:2A7D LessTilde:2272 "
     & "Lfr:1D50F Ll:22D8 Lleftarrow:21DA Lmidot:13F LongLeftArrow:27F5 LongLeftRightArrow:27F7 "
     & "LongRightArrow:27F6 Longleftarrow:27F8 Longleftrightarrow:27FA Longrightarrow:27F9 "
     & "Lopf:1D543 LowerLeftArrow:2199 LowerRightArrow:2198 Lscr:2112 Lsh:21B0 Lstrok:141 Lt:226A "
     & "Map:2905 Mcy:41C MediumSpace:205F Mellintrf:2133 Mfr:1D510 MinusPlus:2213 Mopf:1D544 "
     & "Mscr:2133 Mu:39C NJcy:40A Nacute:143 Ncaron:147 Ncedil:145 Ncy:41D NegativeMediumSpace:200B "
     & "NegativeThickSpace:200B NegativeThinSpace:200B NegativeVeryThinSpace:200B "
     & "NestedGreaterGreater:226B NestedLessLess:226A NewLine:A Nfr:1D511 NoBreak:2060 "
     & "NonBreakingSpace:A0 Nopf:2115 Not:2AEC NotCongruent:2262 NotCupCap:226D "
     & "NotDoubleVerticalBar:2226 NotElement:2209 NotEqual:2260 NotEqualTilde:2242+338 "
     & "NotExists:2204 NotGreater:226F NotGreaterEqual:2271 NotGreaterFullEqual:2267+338 "
     & "NotGreaterGreater:226B+338 NotGreaterLess:2279 NotGreaterSlantEqual:2A7E+338 "
     & "NotGreaterTilde:2275 NotHumpDownHump:224E+338 NotHumpEqual:224F+338 NotLeftTriangle:22EA "
     & "NotLeftTriangleBar:29CF+338 NotLeftTriangleEqual:22EC NotLess:226E NotLessEqual:2270 "
     & "NotLessGreater:2278 NotLessLess:226A+338 NotLessSlantEqual:2A7D+338 NotLessTilde:2274 "
     & "NotNestedGreaterGreater:2AA2+338 NotNestedLessLess:2AA1+338 NotPrecedes:2280 "
     & "NotPrecedesEqual:2AAF+338 NotPrecedesSlantEqual:22E0 NotReverseElement:220C "
     & "NotRightTriangle:22EB NotRightTriangleBar:29D0+338 NotRightTriangleEqual:22ED "
     & "NotSquareSubset:228F+338 NotSquareSubsetEqual:22E2 NotSquareSuperset:2290+338 "
     & "NotSquareSupersetEqual:22E3 NotSubset:2282+20D2 NotSubsetEqual:2288 NotSucceeds:2281 "
     & "NotSucceedsEqual:2AB0+338 NotSucceedsSlantEqual:22E1 NotSucceedsTilde:227F+338 "
     & "NotSuperset:2283+20D2 NotSupersetEqual:2289 NotTilde:2241 NotTildeEqual:2244 "
     & "NotTildeFullEqual:2247 NotTildeTilde:2249 NotVerticalBar:2224 Nscr:1D4A9 Ntilde=D1 Nu:39D "
     & "OElig:152 Oacute=D3 Ocirc=D4 Ocy:41E Odblac:150 Ofr:1D512 Ograve=D2 Omacr:14C Omega:3A9 "
     & "Omicron:39F Oopf:1D546 OpenCurlyDoubleQuote:201C OpenCurlyQuote:2018 Or:2A54 Oscr:1D4AA "
     & "Oslash=D8 Otilde=D5 Otimes:2A37 Ouml=D6 OverBar:203E OverBrace:23DE OverBracket:23B4 "
     & "OverParenthesis:23DC PartialD:2202 Pcy:41F Pfr:1D513 Phi:3A6 Pi:3A0 PlusMinus:B1 "
     & "Poincareplane:210C Popf:2119 Pr:2ABB Precedes:227A PrecedesEqual:2AAF "
     & "PrecedesSlantEqual:227C PrecedesTilde:227E Prime:2033 Product:220F Proportion:2237 "
     & "Proportional:221D Pscr:1D4AB Psi:3A8 QUOT=22 Qfr:1D514 Qopf:211A Qscr:1D4AC RBarr:2910 "
     & "REG=AE Racute:154 Rang:27EB Rarr:21A0 Rarrtl:2916 Rcaron:158 Rcedil:156 Rcy:420 Re:211C "
     & "ReverseElement:220B ReverseEquilibrium:21CB ReverseUpEquilibrium:296F Rfr:211C Rho:3A1 "
     & "RightAngleBracket:27E9 RightArrow:2192 RightArrowBar:21E5 RightArrowLeftArrow:21C4 "
     & "RightCeiling:2309 RightDoubleBracket:27E7 RightDownTeeVector:295D RightDownVector:21C2 "
     & "RightDownVectorBar:2955 RightFloor:230B RightTee:22A2 RightTeeArrow:21A6 "
     & "RightTeeVector:295B RightTriangle:22B3 RightTriangleBar:29D0 RightTriangleEqual:22B5 "
     & "RightUpDownVector:294F RightUpTeeVector:295C RightUpVector:21BE RightUpVectorBar:2954 "
     & "RightVector:21C0 RightVectorBar:2953 Rightarrow:21D2 Ropf:211D RoundImplies:2970 "
     & "Rrightarrow:21DB Rscr:211B Rsh:21B1 RuleDelayed:29F4 SHCHcy:429 SHcy:428 SOFTcy:42C "
     & "Sacute:15A Sc:2ABC Scaron:160 Scedil:15E Scirc:15C Scy:421 Sfr:1D516 ShortDownArrow:2193 "
     & "ShortLeftArrow:2190 ShortRightArrow:2192 ShortUpArrow:2191 Sigma:3A3 SmallCircle:2218 "
     & "Sopf:1D54A Sqrt:221A Square:25A1 SquareIntersection:2293 SquareSubset:228F "
     & "SquareSubsetEqual:2291 SquareSuperset:2290 SquareSupersetEqual:2292 SquareUnion:2294 "
     & "Sscr:1D4AE Star:22C6 Sub:22D0 Subset:22D0 SubsetEqual:2286 Succeeds:227B SucceedsEqual:2AB0 "
     & "SucceedsSlantEqual:227D SucceedsTilde:227F SuchThat:220B Sum:2211 Sup:22D1 Superset:2283 "
     & "SupersetEqual:2287 Supset:22D1 THORN=DE TRADE:2122 TSHcy:40B TScy:426 Tab:9 Tau:3A4 "
     & "Tcaron:164 Tcedil:162 Tcy:422 Tfr:1D517 Therefore:2234 Theta:398 ThickSpace:205F+200A "
     & "ThinSpace:2009 Tilde:223C TildeEqual:2243 TildeFullEqual:2245 TildeTilde:2248 Topf:1D54B "
     & "TripleDot:20DB Tscr:1D4AF Tstrok:166 Uacute=DA Uarr:219F Uarrocir:2949 Ubrcy:40E Ubreve:16C "
     & "Ucirc=DB Ucy:423 Udblac:170 Ufr:1D518 Ugrave=D9 Umacr:16A UnderBar:5F UnderBrace:23DF "
     & "UnderBracket:23B5 UnderParenthesis:23DD Union:22C3 UnionPlus:228E Uogon:172 Uopf:1D54C "
     & "UpArrow:2191 UpArrowBar:2912 UpArrowDownArrow:21C5 UpDownArrow:2195 UpEquilibrium:296E "
     & "UpTee:22A5 UpTeeArrow:21A5 Uparrow:21D1 Updownarrow:21D5 UpperLeftArrow:2196 "
     & "UpperRightArrow:2197 Upsi:3D2 Upsilon:3A5 Uring:16E Uscr:1D4B0 Utilde:168 Uuml=DC "
     & "VDash:22AB Vbar:2AEB Vcy:412 Vdash:22A9 Vdashl:2AE6 Vee:22C1 Verbar:2016 Vert:2016 "
     & "VerticalBar:2223 VerticalLine:7C VerticalSeparator:2758 VerticalTilde:2240 "
     & "VeryThinSpace:200A Vfr:1D519 Vopf:1D54D Vscr:1D4B1 Vvdash:22AA Wcirc:174 Wedge:22C0 "
     & "Wfr:1D51A Wopf:1D54E Wscr:1D4B2 Xfr:1D51B Xi:39E Xopf:1D54F Xscr:1D4B3 YAcy:42F YIcy:407 "
     & "YUcy:42E Yacute=DD Ycirc:176 Ycy:42B Yfr:1D51C Yopf:1D550 Yscr:1D4B4 Yuml:178 ZHcy:416 "
     & "Zacute:179 Zcaron:17D Zcy:417 Zdot:17B ZeroWidthSpace:200B Zeta:396 Zfr:2128 Zopf:2124 "
     & "Zscr:1D4B5 aacute=E1 abreve:103 ac:223E acE:223E+333 acd:223F acirc=E2 acute=B4 acy:430 "
     & "aelig=E6 af:2061 afr:1D51E agrave=E0 alefsym:2135 aleph:2135 alpha:3B1 amacr:101 amalg:2A3F "
     & "amp=26 and:2227 andand:2A55 andd:2A5C andslope:2A58 andv:2A5A ang:2220 ange:29A4 angle:2220 "
     & "angmsd:2221 angmsdaa:29A8 angmsdab:29A9 angmsdac:29AA angmsdad:29AB angmsdae:29AC "
     & "angmsdaf:29AD angmsdag:29AE angmsdah:29AF angrt:221F angrtvb:22BE angrtvbd:299D angsph:2222 "
     & "angst:C5 angzarr:237C aogon:105 aopf:1D552 ap:2248 apE:2A70 apacir:2A6F ape:224A apid:224B "
     & "apos:27 approx:2248 approxeq:224A aring=E5 ascr:1D4B6 ast:2A asymp:2248 asympeq:224D "
     & "atilde=E3 auml=E4 awconint:2233 awint:2A11 bNot:2AED backcong:224C backepsilon:3F6 "
     & "backprime:2035 backsim:223D backsimeq:22CD barvee:22BD barwed:2305 barwedge:2305 bbrk:23B5 "
     & "bbrktbrk:23B6 bcong:224C bcy:431 bdquo:201E becaus:2235 because:2235 bemptyv:29B0 bepsi:3F6 "
     & "bernou:212C beta:3B2 beth:2136 between:226C bfr:1D51F bigcap:22C2 bigcirc:25EF bigcup:22C3 "
     & "bigodot:2A00 bigoplus:2A01 bigotimes:2A02 bigsqcup:2A06 bigstar:2605 bigtriangledown:25BD "
     & "bigtriangleup:25B3 biguplus:2A04 bigvee:22C1 bigwedge:22C0 bkarow:290D blacklozenge:29EB "
     & "blacksquare:25AA blacktriangle:25B4 blacktriangledown:25BE blacktriangleleft:25C2 "
     & "blacktriangleright:25B8 blank:2423 blk12:2592 blk14:2591 blk34:2593 block:2588 bne:3D+20E5 "
     & "bnequiv:2261+20E5 bnot:2310 bopf:1D553 bot:22A5 bottom:22A5 bowtie:22C8 boxDL:2557 "
     & "boxDR:2554 boxDl:2556 boxDr:2553 boxH:2550 boxHD:2566 boxHU:2569 boxHd:2564 boxHu:2567 "
     & "boxUL:255D boxUR:255A boxUl:255C boxUr:2559 boxV:2551 boxVH:256C boxVL:2563 boxVR:2560 "
     & "boxVh:256B boxVl:2562 boxVr:255F boxbox:29C9 boxdL:2555 boxdR:2552 boxdl:2510 boxdr:250C "
     & "boxh:2500 boxhD:2565 boxhU:2568 boxhd:252C boxhu:2534 boxminus:229F boxplus:229E "
     & "boxtimes:22A0 boxuL:255B boxuR:2558 boxul:2518 boxur:2514 boxv:2502 boxvH:256A boxvL:2561 "
     & "boxvR:255E boxvh:253C boxvl:2524 boxvr:251C bprime:2035 breve:2D8 brvbar=A6 bscr:1D4B7 "
     & "bsemi:204F bsim:223D bsime:22CD bsol:5C bsolb:29C5 bsolhsub:27C8 bull:2022 bullet:2022 "
     & "bump:224E bumpE:2AAE bumpe:224F bumpeq:224F cacute:107 cap:2229 capand:2A44 capbrcup:2A49 "
     & "capcap:2A4B capcup:2A47 capdot:2A40 caps:2229+FE00 caret:2041 caron:2C7 ccaps:2A4D "
     & "ccaron:10D ccedil=E7 ccirc:109 ccups:2A4C ccupssm:2A50 cdot:10B cedil=B8 cemptyv:29B2 "
     & "cent=A2 centerdot:B7 cfr:1D520 chcy:447 check:2713 checkmark:2713 chi:3C7 cir:25CB "
     & "cirE:29C3 circ:2C6 circeq:2257 circlearrowleft:21BA circlearrowright:21BB circledR:AE "
     & "circledS:24C8 circledast:229B circledcirc:229A circleddash:229D cire:2257 cirfnint:2A10 "
     & "cirmid:2AEF cirscir:29C2 clubs:2663 clubsuit:2663 colon:3A colone:2254 coloneq:2254 "
     & "comma:2C commat:40 comp:2201 compfn:2218 complement:2201 complexes:2102 cong:2245 "
     & "congdot:2A6D conint:222E copf:1D554 coprod:2210 copy=A9 copysr:2117 crarr:21B5 cross:2717 "
     & "cscr:1D4B8 csub:2ACF csube:2AD1 csup:2AD0 csupe:2AD2 ctdot:22EF cudarrl:2938 cudarrr:2935 "
     & "cuepr:22DE cuesc:22DF cularr:21B6 cularrp:293D cup:222A cupbrcap:2A48 cupcap:2A46 "
     & "cupcup:2A4A cupdot:228D cupor:2A45 cups:222A+FE00 curarr:21B7 curarrm:293C curlyeqprec:22DE "
     & "curlyeqsucc:22DF curlyvee:22CE curlywedge:22CF curren=A4 curvearrowleft:21B6 "
     & "curvearrowright:21B7 cuvee:22CE cuwed:22CF cwconint:2232 cwint:2231 cylcty:232D dArr:21D3 "
     & "dHar:2965 dagger:2020 daleth:2138 darr:2193 dash:2010 dashv:22A3 dbkarow:290F dblac:2DD "
     & "dcaron:10F dcy:434 dd:2146 ddagger:2021 ddarr:21CA ddotseq:2A77 deg=B0 delta:3B4 "
     & "demptyv:29B1 dfisht:297F dfr:1D521 dharl:21C3 dharr:21C2 diam:22C4 diamond:22C4 "
     & "diamondsuit:2666 diams:2666 die:A8 digamma:3DD disin:22F2 div:F7 divide=F7 "
     & "divideontimes:22C7 divonx:22C7 djcy:452 dlcorn:231E dlcrop:230D dollar:24 dopf:1D555 "
     & "dot:2D9 doteq:2250 doteqdot:2251 dotminus:2238 dotplus:2214 dotsquare:22A1 "
     & "doublebarwedge:2306 downarrow:2193 downdownarrows:21CA downharpoonleft:21C3 "
     & "downharpoonright:21C2 drbkarow:2910 drcorn:231F drcrop:230C dscr:1D4B9 dscy:455 dsol:29F6 "
     & "dstrok:111 dtdot:22F1 dtri:25BF dtrif:25BE duarr:21F5 duhar:296F dwangle:29A6 dzcy:45F "
     & "dzigrarr:27FF eDDot:2A77 eDot:2251 eacute=E9 easter:2A6E ecaron:11B ecir:2256 ecirc=EA "
     & "ecolon:2255 ecy:44D edot:117 ee:2147 efDot:2252 efr:1D522 eg:2A9A egrave=E8 egs:2A96 "
     & "egsdot:2A98 el:2A99 elinters:23E7 ell:2113 els:2A95 elsdot:2A97 emacr:113 empty:2205 "
     & "emptyset:2205 emptyv:2205 emsp:2003 emsp13:2004 emsp14:2005 eng:14B ensp:2002 eogon:119 "
     & "eopf:1D556 epar:22D5 eparsl:29E3 eplus:2A71 epsi:3B5 epsilon:3B5 epsiv:3F5 eqcirc:2256 "
     & "eqcolon:2255 eqsim:2242 eqslantgtr:2A96 eqslantless:2A95 equals:3D equest:225F equiv:2261 "
     & "equivDD:2A78 eqvparsl:29E5 erDot:2253 erarr:2971 escr:212F esdot:2250 esim:2242 eta:3B7 "
     & "eth=F0 euml=EB euro:20AC excl:21 exist:2203 expectation:2130 exponentiale:2147 "
     & "fallingdotseq:2252 fcy:444 female:2640 ffilig:FB03 fflig:FB00 ffllig:FB04 ffr:1D523 "
     & "filig:FB01 fjlig:66+6A flat:266D fllig:FB02 fltns:25B1 fnof:192 fopf:1D557 forall:2200 "
     & "fork:22D4 forkv:2AD9 fpartint:2A0D frac12=BD frac13:2153 frac14=BC frac15:2155 frac16:2159 "
     & "frac18:215B frac23:2154 frac25:2156 frac34=BE frac35:2157 frac38:215C frac45:2158 "
     & "frac56:215A frac58:215D frac78:215E frasl:2044 frown:2322 fscr:1D4BB gE:2267 gEl:2A8C "
     & "gacute:1F5 gamma:3B3 gammad:3DD gap:2A86 gbreve:11F gcirc:11D gcy:433 gdot:121 ge:2265 "
     & "gel:22DB geq:2265 geqq:2267 geqslant:2A7E ges:2A7E gescc:2AA9 gesdot:2A80 gesdoto:2A82 "
     & "gesdotol:2A84 gesl:22DB+FE00 gesles:2A94 gfr:1D524 gg:226B ggg:22D9 gimel:2137 gjcy:453 "
     & "gl:2277 glE:2A92 gla:2AA5 glj:2AA4 gnE:2269 gnap:2A8A gnapprox:2A8A gne:2A88 gneq:2A88 "
     & "gneqq:2269 gnsim:22E7 gopf:1D558 grave:60 gscr:210A gsim:2273 gsime:2A8E gsiml:2A90 gt=3E "
     & "gtcc:2AA7 gtcir:2A7A gtdot:22D7 gtlPar:2995 gtquest:2A7C gtrapprox:2A86 gtrarr:2978 "
     & "gtrdot:22D7 gtreqless:22DB gtreqqless:2A8C gtrless:2277 gtrsim:2273 gvertneqq:2269+FE00 "
     & "gvnE:2269+FE00 hArr:21D4 hairsp:200A half:BD hamilt:210B hardcy:44A harr:2194 harrcir:2948 "
     & "harrw:21AD hbar:210F hcirc:125 hearts:2665 heartsuit:2665 hellip:2026 hercon:22B9 hfr:1D525 "
     & "hksearow:2925 hkswarow:2926 hoarr:21FF homtht:223B hookleftarrow:21A9 hookrightarrow:21AA "
     & "hopf:1D559 horbar:2015 hscr:1D4BD hslash:210F hstrok:127 hybull:2043 hyphen:2010 iacute=ED "
     & "ic:2063 icirc=EE icy:438 iecy:435 iexcl=A1 iff:21D4 ifr:1D526 igrave=EC ii:2148 iiiint:2A0C "
     & "iiint:222D iinfin:29DC iiota:2129 ijlig:133 imacr:12B image:2111 imagline:2110 "
     & "imagpart:2111 imath:131 imof:22B7 imped:1B5 in:2208 incare:2105 infin:221E infintie:29DD "
     & "inodot:131 int:222B intcal:22BA integers:2124 intercal:22BA intlarhk:2A17 intprod:2A3C "
     & "iocy:451 iogon:12F iopf:1D55A iota:3B9 iprod:2A3C iquest=BF iscr:1D4BE isin:2208 isinE:22F9 "
     & "isindot:22F5 isins:22F4 isinsv:22F3 isinv:2208 it:2062 itilde:129 iukcy:456 iuml=EF "
     & "jcirc:135 jcy:439 jfr:1D527 jmath:237 jopf:1D55B jscr:1D4BF jsercy:458 jukcy:454 kappa:3BA "
     & "kappav:3F0 kcedil:137 kcy:43A kfr:1D528 kgreen:138 khcy:445 kjcy:45C kopf:1D55C kscr:1D4C0 "
     & "lAarr:21DA lArr:21D0 lAtail:291B lBarr:290E lE:2266 lEg:2A8B lHar:2962 lacute:13A "
     & "laemptyv:29B4 lagran:2112 lambda:3BB lang:27E8 langd:2991 langle:27E8 lap:2A85 laquo=AB "
     & "larr:2190 larrb:21E4 larrbfs:291F larrfs:291D larrhk:21A9 larrlp:21AB larrpl:2939 "
     & "larrsim:2973 larrtl:21A2 lat:2AAB latail:2919 late:2AAD lates:2AAD+FE00 lbarr:290C "
     & "lbbrk:2772 lbrace:7B lbrack:5B lbrke:298B lbrksld:298F lbrkslu:298D lcaron:13E lcedil:13C "
     & "lceil:2308 lcub:7B lcy:43B ldca:2936 ldquo:201C ldquor:201E ldrdhar:2967 ldrushar:294B "
     & "ldsh:21B2 le:2264 leftarrow:2190 leftarrowtail:21A2 leftharpoondown:21BD leftharpoonup:21BC "
     & "leftleftarrows:21C7 leftrightarrow:2194 leftrightarrows:21C6 leftrightharpoons:21CB "
     & "leftrightsquigarrow:21AD leftthreetimes:22CB leg:22DA leq:2264 leqq:2266 leqslant:2A7D "
     & "les:2A7D lescc:2AA8 lesdot:2A7F lesdoto:2A81 lesdotor:2A83 lesg:22DA+FE00 lesges:2A93 "
     & "lessapprox:2A85 lessdot:22D6 lesseqgtr:22DA lesseqqgtr:2A8B lessgtr:2276 lesssim:2272 "
     & "lfisht:297C lfloor:230A lfr:1D529 lg:2276 lgE:2A91 lhard:21BD lharu:21BC lharul:296A "
     & "lhblk:2584 ljcy:459 ll:226A llarr:21C7 llcorner:231E llhard:296B lltri:25FA lmidot:140 "
     & "lmoust:23B0 lmoustache:23B0 lnE:2268 lnap:2A89 lnapprox:2A89 lne:2A87 lneq:2A87 lneqq:2268 "
     & "lnsim:22E6 loang:27EC loarr:21FD lobrk:27E6 longleftarrow:27F5 longleftrightarrow:27F7 "
     & "longmapsto:27FC longrightarrow:27F6 looparrowleft:21AB looparrowright:21AC lopar:2985 "
     & "lopf:1D55D loplus:2A2D lotimes:2A34 lowast:2217 lowbar:5F loz:25CA lozenge:25CA lozf:29EB "
     & "lpar:28 lparlt:2993 lrarr:21C6 lrcorner:231F lrhar:21CB lrhard:296D lrm:200E lrtri:22BF "
     & "lsaquo:2039 lscr:1D4C1 lsh:21B0 lsim:2272 lsime:2A8D lsimg:2A8F lsqb:5B lsquo:2018 "
     & "lsquor:201A lstrok:142 lt=3C ltcc:2AA6 ltcir:2A79 ltdot:22D6 lthree:22CB ltimes:22C9 "
     & "ltlarr:2976 ltquest:2A7B ltrPar:2996 ltri:25C3 ltrie:22B4 ltrif:25C2 lurdshar:294A "
     & "luruhar:2966 lvertneqq:2268+FE00 lvnE:2268+FE00 mDDot:223A macr=AF male:2642 malt:2720 "
     & "maltese:2720 map:21A6 mapsto:21A6 mapstodown:21A7 mapstoleft:21A4 mapstoup:21A5 marker:25AE "
     & "mcomma:2A29 mcy:43C mdash:2014 measuredangle:2221 mfr:1D52A mho:2127 micro=B5 mid:2223 "
     & "midast:2A midcir:2AF0 middot=B7 minus:2212 minusb:229F minusd:2238 minusdu:2A2A mlcp:2ADB "
     & "mldr:2026 mnplus:2213 models:22A7 mopf:1D55E mp:2213 mscr:1D4C2 mstpos:223E mu:3BC "
     & "multimap:22B8 mumap:22B8 nGg:22D9+338 nGt:226B+20D2 nGtv:226B+338 nLeftarrow:21CD "
     & "nLeftrightarrow:21CE nLl:22D8+338 nLt:226A+20D2 nLtv:226A+338 nRightarrow:21CF nVDash:22AF "
     & "nVdash:22AE nabla:2207 nacute:144 nang:2220+20D2 nap:2249 napE:2A70+338 napid:224B+338 "
     & "napos:149 napprox:2249 natur:266E natural:266E naturals:2115 nbsp=A0 nbump:224E+338 "
     & "nbumpe:224F+338 ncap:2A43 ncaron:148 ncedil:146 ncong:2247 ncongdot:2A6D+338 ncup:2A42 "
     & "ncy:43D ndash:2013 ne:2260 neArr:21D7 nearhk:2924 nearr:2197 nearrow:2197 nedot:2250+338 "
     & "nequiv:2262 nesear:2928 nesim:2242+338 nexist:2204 nexists:2204 nfr:1D52B ngE:2267+338 "
     & "nge:2271 ngeq:2271 ngeqq:2267+338 ngeqslant:2A7E+338 nges:2A7E+338 ngsim:2275 ngt:226F "
     & "ngtr:226F nhArr:21CE nharr:21AE nhpar:2AF2 ni:220B nis:22FC nisd:22FA niv:220B njcy:45A "
     & "nlArr:21CD nlE:2266+338 nlarr:219A nldr:2025 nle:2270 nleftarrow:219A nleftrightarrow:21AE "
     & "nleq:2270 nleqq:2266+338 nleqslant:2A7D+338 nles:2A7D+338 nless:226E nlsim:2274 nlt:226E "
     & "nltri:22EA nltrie:22EC nmid:2224 nopf:1D55F not=AC notin:2209 notinE:22F9+338 "
     & "notindot:22F5+338 notinva:2209 notinvb:22F7 notinvc:22F6 notni:220C notniva:220C "
     & "notnivb:22FE notnivc:22FD npar:2226 nparallel:2226 nparsl:2AFD+20E5 npart:2202+338 "
     & "npolint:2A14 npr:2280 nprcue:22E0 npre:2AAF+338 nprec:2280 npreceq:2AAF+338 nrArr:21CF "
     & "nrarr:219B nrarrc:2933+338 nrarrw:219D+338 nrightarrow:219B nrtri:22EB nrtrie:22ED nsc:2281 "
     & "nsccue:22E1 nsce:2AB0+338 nscr:1D4C3 nshortmid:2224 nshortparallel:2226 nsim:2241 "
     & "nsime:2244 nsimeq:2244 nsmid:2224 nspar:2226 nsqsube:22E2 nsqsupe:22E3 nsub:2284 "
     & "nsubE:2AC5+338 nsube:2288 nsubset:2282+20D2 nsubseteq:2288 nsubseteqq:2AC5+338 nsucc:2281 "
     & "nsucceq:2AB0+338 nsup:2285 nsupE:2AC6+338 nsupe:2289 nsupset:2283+20D2 nsupseteq:2289 "
     & "nsupseteqq:2AC6+338 ntgl:2279 ntilde=F1 ntlg:2278 ntriangleleft:22EA ntrianglelefteq:22EC "
     & "ntriangleright:22EB ntrianglerighteq:22ED nu:3BD num:23 numero:2116 numsp:2007 nvDash:22AD "
     & "nvHarr:2904 nvap:224D+20D2 nvdash:22AC nvge:2265+20D2 nvgt:3E+20D2 nvinfin:29DE nvlArr:2902 "
     & "nvle:2264+20D2 nvlt:3C+20D2 nvltrie:22B4+20D2 nvrArr:2903 nvrtrie:22B5+20D2 nvsim:223C+20D2 "
     & "nwArr:21D6 nwarhk:2923 nwarr:2196 nwarrow:2196 nwnear:2927 oS:24C8 oacute=F3 oast:229B "
     & "ocir:229A ocirc=F4 ocy:43E odash:229D odblac:151 odiv:2A38 odot:2299 odsold:29BC oelig:153 "
     & "ofcir:29BF ofr:1D52C ogon:2DB ograve=F2 ogt:29C1 ohbar:29B5 ohm:3A9 oint:222E olarr:21BA "
     & "olcir:29BE olcross:29BB oline:203E olt:29C0 omacr:14D omega:3C9 omicron:3BF omid:29B6 "
     & "ominus:2296 oopf:1D560 opar:29B7 operp:29B9 oplus:2295 or:2228 orarr:21BB ord:2A5D "
     & "order:2134 orderof:2134 ordf=AA ordm=BA origof:22B6 oror:2A56 orslope:2A57 orv:2A5B "
     & "oscr:2134 oslash=F8 osol:2298 otilde=F5 otimes:2297 otimesas:2A36 ouml=F6 ovbar:233D "
     & "par:2225 para=B6 parallel:2225 parsim:2AF3 parsl:2AFD part:2202 pcy:43F percnt:25 period:2E "
     & "permil:2030 perp:22A5 pertenk:2031 pfr:1D52D phi:3C6 phiv:3D5 phmmat:2133 phone:260E pi:3C0 "
     & "pitchfork:22D4 piv:3D6 planck:210F planckh:210E plankv:210F plus:2B plusacir:2A23 "
     & "plusb:229E pluscir:2A22 plusdo:2214 plusdu:2A25 pluse:2A72 plusmn=B1 plussim:2A26 "
     & "plustwo:2A27 pm:B1 pointint:2A15 popf:1D561 pound=A3 pr:227A prE:2AB3 prap:2AB7 prcue:227C "
     & "pre:2AAF prec:227A precapprox:2AB7 preccurlyeq:227C preceq:2AAF precnapprox:2AB9 "
     & "precneqq:2AB5 precnsim:22E8 precsim:227E prime:2032 primes:2119 prnE:2AB5 prnap:2AB9 "
     & "prnsim:22E8 prod:220F profalar:232E profline:2312 profsurf:2313 prop:221D propto:221D "
     & "prsim:227E prurel:22B0 pscr:1D4C5 psi:3C8 puncsp:2008 qfr:1D52E qint:2A0C qopf:1D562 "
     & "qprime:2057 qscr:1D4C6 quaternions:210D quatint:2A16 quest:3F questeq:225F quot=22 "
     & "rAarr:21DB rArr:21D2 rAtail:291C rBarr:290F rHar:2964 race:223D+331 racute:155 radic:221A "
     & "raemptyv:29B3 rang:27E9 rangd:2992 range:29A5 rangle:27E9 raquo=BB rarr:2192 rarrap:2975 "
     & "rarrb:21E5 rarrbfs:2920 rarrc:2933 rarrfs:291E rarrhk:21AA rarrlp:21AC rarrpl:2945 "
     & "rarrsim:2974 rarrtl:21A3 rarrw:219D ratail:291A ratio:2236 rationals:211A rbarr:290D "
     & "rbbrk:2773 rbrace:7D rbrack:5D rbrke:298C rbrksld:298E rbrkslu:2990 rcaron:159 rcedil:157 "
     & "rceil:2309 rcub:7D rcy:440 rdca:2937 rdldhar:2969 rdquo:201D rdquor:201D rdsh:21B3 "
     & "real:211C realine:211B realpart:211C reals:211D rect:25AD reg=AE rfisht:297D rfloor:230B "
     & "rfr:1D52F rhard:21C1 rharu:21C0 rharul:296C rho:3C1 rhov:3F1 rightarrow:2192 "
     & "rightarrowtail:21A3 rightharpoondown:21C1 rightharpoonup:21C0 rightleftarrows:21C4 "
     & "rightleftharpoons:21CC rightrightarrows:21C9 rightsquigarrow:219D rightthreetimes:22CC "
     & "ring:2DA risingdotseq:2253 rlarr:21C4 rlhar:21CC rlm:200F rmoust:23B1 rmoustache:23B1 "
     & "rnmid:2AEE roang:27ED roarr:21FE robrk:27E7 ropar:2986 ropf:1D563 roplus:2A2E rotimes:2A35 "
     & "rpar:29 rpargt:2994 rppolint:2A12 rrarr:21C9 rsaquo:203A rscr:1D4C7 rsh:21B1 rsqb:5D "
     & "rsquo:2019 rsquor:2019 rthree:22CC rtimes:22CA rtri:25B9 rtrie:22B5 rtrif:25B8 "
     & "rtriltri:29CE ruluhar:2968 rx:211E sacute:15B sbquo:201A sc:227B scE:2AB4 scap:2AB8 "
     & "scaron:161 sccue:227D sce:2AB0 scedil:15F scirc:15D scnE:2AB6 scnap:2ABA scnsim:22E9 "
     & "scpolint:2A13 scsim:227F scy:441 sdot:22C5 sdotb:22A1 sdote:2A66 seArr:21D8 searhk:2925 "
     & "searr:2198 searrow:2198 sect=A7 semi:3B seswar:2929 setminus:2216 setmn:2216 sext:2736 "
     & "sfr:1D530 sfrown:2322 sharp:266F shchcy:449 shcy:448 shortmid:2223 shortparallel:2225 "
     & "shy=AD sigma:3C3 sigmaf:3C2 sigmav:3C2 sim:223C simdot:2A6A sime:2243 simeq:2243 simg:2A9E "
     & "simgE:2AA0 siml:2A9D simlE:2A9F simne:2246 simplus:2A24 simrarr:2972 slarr:2190 "
     & "smallsetminus:2216 smashp:2A33 smeparsl:29E4 smid:2223 smile:2323 smt:2AAA smte:2AAC "
     & "smtes:2AAC+FE00 softcy:44C sol:2F solb:29C4 solbar:233F sopf:1D564 spades:2660 "
     & "spadesuit:2660 spar:2225 sqcap:2293 sqcaps:2293+FE00 sqcup:2294 sqcups:2294+FE00 sqsub:228F "
     & "sqsube:2291 sqsubset:228F sqsubseteq:2291 sqsup:2290 sqsupe:2292 sqsupset:2290 "
     & "sqsupseteq:2292 squ:25A1 square:25A1 squarf:25AA squf:25AA srarr:2192 sscr:1D4C8 "
     & "ssetmn:2216 ssmile:2323 sstarf:22C6 star:2606 starf:2605 straightepsilon:3F5 "
     & "straightphi:3D5 strns:AF sub:2282 subE:2AC5 subdot:2ABD sube:2286 subedot:2AC3 submult:2AC1 "
     & "subnE:2ACB subne:228A subplus:2ABF subrarr:2979 subset:2282 subseteq:2286 subseteqq:2AC5 "
     & "subsetneq:228A subsetneqq:2ACB subsim:2AC7 subsub:2AD5 subsup:2AD3 succ:227B "
     & "succapprox:2AB8 succcurlyeq:227D succeq:2AB0 succnapprox:2ABA succneqq:2AB6 succnsim:22E9 "
     & "succsim:227F sum:2211 sung:266A sup:2283 sup1=B9 sup2=B2 sup3=B3 supE:2AC6 supdot:2ABE "
     & "supdsub:2AD8 supe:2287 supedot:2AC4 suphsol:27C9 suphsub:2AD7 suplarr:297B supmult:2AC2 "
     & "supnE:2ACC supne:228B supplus:2AC0 supset:2283 supseteq:2287 supseteqq:2AC6 supsetneq:228B "
     & "supsetneqq:2ACC supsim:2AC8 supsub:2AD4 supsup:2AD6 swArr:21D9 swarhk:2926 swarr:2199 "
     & "swarrow:2199 swnwar:292A szlig=DF target:2316 tau:3C4 tbrk:23B4 tcaron:165 tcedil:163 "
     & "tcy:442 tdot:20DB telrec:2315 tfr:1D531 there4:2234 therefore:2234 theta:3B8 thetasym:3D1 "
     & "thetav:3D1 thickapprox:2248 thicksim:223C thinsp:2009 thkap:2248 thksim:223C thorn=FE "
     & "tilde:2DC times=D7 timesb:22A0 timesbar:2A31 timesd:2A30 tint:222D toea:2928 top:22A4 "
     & "topbot:2336 topcir:2AF1 topf:1D565 topfork:2ADA tosa:2929 tprime:2034 trade:2122 "
     & "triangle:25B5 triangledown:25BF triangleleft:25C3 trianglelefteq:22B4 triangleq:225C "
     & "triangleright:25B9 trianglerighteq:22B5 tridot:25EC trie:225C triminus:2A3A triplus:2A39 "
     & "trisb:29CD tritime:2A3B trpezium:23E2 tscr:1D4C9 tscy:446 tshcy:45B tstrok:167 twixt:226C "
     & "twoheadleftarrow:219E twoheadrightarrow:21A0 uArr:21D1 uHar:2963 uacute=FA uarr:2191 "
     & "ubrcy:45E ubreve:16D ucirc=FB ucy:443 udarr:21C5 udblac:171 udhar:296E ufisht:297E "
     & "ufr:1D532 ugrave=F9 uharl:21BF uharr:21BE uhblk:2580 ulcorn:231C ulcorner:231C ulcrop:230F "
     & "ultri:25F8 umacr:16B uml=A8 uogon:173 uopf:1D566 uparrow:2191 updownarrow:2195 "
     & "upharpoonleft:21BF upharpoonright:21BE uplus:228E upsi:3C5 upsih:3D2 upsilon:3C5 "
     & "upuparrows:21C8 urcorn:231D urcorner:231D urcrop:230E uring:16F urtri:25F9 uscr:1D4CA "
     & "utdot:22F0 utilde:169 utri:25B5 utrif:25B4 uuarr:21C8 uuml=FC uwangle:29A7 vArr:21D5 "
     & "vBar:2AE8 vBarv:2AE9 vDash:22A8 vangrt:299C varepsilon:3F5 varkappa:3F0 varnothing:2205 "
     & "varphi:3D5 varpi:3D6 varpropto:221D varr:2195 varrho:3F1 varsigma:3C2 "
     & "varsubsetneq:228A+FE00 varsubsetneqq:2ACB+FE00 varsupsetneq:228B+FE00 "
     & "varsupsetneqq:2ACC+FE00 vartheta:3D1 vartriangleleft:22B2 vartriangleright:22B3 vcy:432 "
     & "vdash:22A2 vee:2228 veebar:22BB veeeq:225A vellip:22EE verbar:7C vert:7C vfr:1D533 "
     & "vltri:22B2 vnsub:2282+20D2 vnsup:2283+20D2 vopf:1D567 vprop:221D vrtri:22B3 vscr:1D4CB "
     & "vsubnE:2ACB+FE00 vsubne:228A+FE00 vsupnE:2ACC+FE00 vsupne:228B+FE00 vzigzag:299A wcirc:175 "
     & "wedbar:2A5F wedge:2227 wedgeq:2259 weierp:2118 wfr:1D534 wopf:1D568 wp:2118 wr:2240 "
     & "wreath:2240 wscr:1D4CC xcap:22C2 xcirc:25EF xcup:22C3 xdtri:25BD xfr:1D535 xhArr:27FA "
     & "xharr:27F7 xi:3BE xlArr:27F8 xlarr:27F5 xmap:27FC xnis:22FB xodot:2A00 xopf:1D569 "
     & "xoplus:2A01 xotime:2A02 xrArr:27F9 xrarr:27F6 xscr:1D4CD xsqcup:2A06 xuplus:2A04 xutri:25B3 "
     & "xvee:22C1 xwedge:22C0 yacute=FD yacy:44F ycirc:177 ycy:44B yen=A5 yfr:1D536 yicy:457 "
     & "yopf:1D56A yscr:1D4CE yucy:44E yuml=FF zacute:17A zcaron:17E zcy:437 zdot:17C zeetrf:2128 "
     & "zeta:3B6 zfr:1D537 zhcy:436 zigrarr:21DD zopf:1D56B zscr:1D4CF zwj:200D zwnj:200C ";
   Longest_Reference      : constant := 31;
   Longest_Bare_Reference : constant := 6;

   --  Where Name's character codes start in Named_References, 0 for no
   --  such name, or, with Bare, one that needs its semicolon.
   function Find_Reference (Name : String; Bare : Boolean) return Natural is
      --  What is left to search, whole entries, each ending in its space.
      Low  : Positive := Named_References'First;
      High : Natural := Named_References'Last;
   begin
      while Low < High loop
         declare
            First : Positive := (Low + High) / 2;
            Last  : Positive;
         begin
            while First > Low and then Named_References (First - 1) /= ' ' loop
               First := First - 1;
            end loop;
            Last := First;
            while Named_References (Last + 1) not in ':' | '=' loop
               Last := Last + 1;
            end loop;
            if Named_References (First .. Last) = Name then
               return (if Bare and then Named_References (Last + 1) = ':' then 0 else Last + 2);
            elsif Named_References (First .. Last) < Name then
               Low := Last + 1;
               while Named_References (Low - 1) /= ' ' loop
                  Low := Low + 1;
               end loop;
            else
               High := First - 1;
            end if;
         end;
      end loop;
      return 0;
   end Find_Reference;

   --  The characters whose codes start at First there.
   procedure Append_Reference (To : in out Unbounded_String; First : Positive) is
      Code : Natural := 0;
   begin
      for K in First .. Named_References'Last loop
         if Named_References (K) in ' ' | '+' then
            Append (To, UTF8.Encode (Code));
            exit when Named_References (K) = ' ';
            Code := 0;
         else
            Code := Code * 16 + Hex_Digit (Named_References (K));
         end if;
      end loop;
   end Append_Reference;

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

   function Decode_Entities
     (S            : String;
      Drop_NUL     : Boolean := False;
      In_Attribute : Boolean := False) return String
   is
      Result : Unbounded_String := Null_Unbounded_String;
      I      : Positive := S'First;

      --  The characters the numeric reference at I, an & and a #, stands
      --  for appended, I past it; False when no digit follows.
      function Numeric return Boolean is
         Hex  : constant Boolean := I + 2 <= S'Last and then S (I + 2) in 'x' | 'X';
         J    : Positive := I + (if Hex then 3 else 2);
         From : constant Positive := J;
         Code : Natural := 0;
      begin
         while J <= S'Last and then (if Hex then Is_Hex (S (J)) else S (J) in '0' .. '9') loop
            Code := Natural'Min (16#110000#, Code * (if Hex then 16 else 10) + Hex_Digit (S (J)));
            J := J + 1;
         end loop;
         if J = From then
            return False;
         end if;
         Append (Result, UTF8.Encode
           (if Code = 0 or else Code > 16#10FFFF# or else Code in 16#D800# .. 16#DFFF#
            then Replacement_Character
            elsif Code in Windows_1252'Range then Windows_1252 (Code)
            else Code));
         I := J + (if J <= S'Last and then S (J) = ';' then 1 else 0);
         return True;
      end Numeric;

      --  The same for a named reference: the longest name there, one of
      --  those HTML reads without its semicolon if it has none.
      function Named return Boolean is
         Last  : Natural := I;
         Entry_At : Natural;
      begin
         while Last < S'Last and then Last - I < Longest_Reference
           and then S (Last + 1) in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9'
         loop
            Last := Last + 1;
         end loop;
         if Last < S'Last and then S (Last + 1) = ';' then
            Entry_At := Find_Reference (S (I + 1 .. Last), Bare => False);
            if Entry_At > 0 then
               Append_Reference (Result, Entry_At);
               I := Last + 2;
               return True;
            end if;
         end if;
         for J in reverse I + 2 .. Natural'Min (Last, I + Longest_Bare_Reference) loop
            Entry_At := Find_Reference (S (I + 1 .. J), Bare => True);
            if Entry_At > 0 then
               if In_Attribute and then J < S'Last
                 and then S (J + 1) in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '='
               then
                  return False;
               end if;
               Append_Reference (Result, Entry_At);
               I := J + 1;
               return True;
            end if;
         end loop;
         return False;
      end Named;
   begin
      while I <= S'Last loop
         if S (I) = ASCII.NUL then
            if not Drop_NUL then
               Append (Result, Replacement);
            end if;
            I := I + 1;
         elsif S (I) /= '&' or else I = S'Last
           or else not (if S (I + 1) = '#' then Numeric else Named)
         then
            Append (Result, S (I));
            I := I + 1;
         end if;
      end loop;

      return To_String (Result);
   end Decode_Entities;

   ---------------------------------------------------------------------------
   --  Foreign content.
   ---------------------------------------------------------------------------

   --  Names HTML's parser spells otherwise than in lower case, by their
   --  lower-case spelling.
   package Name_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => String,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");

   --  HTML's SVG tag-name and attribute-name adjustment tables.
   SVG_Tags : constant String :=
     "altGlyph altGlyphDef altGlyphItem animateColor animateMotion animateTransform "
     & "clipPath feBlend feColorMatrix feComponentTransfer feComposite "
     & "feConvolveMatrix feDiffuseLighting feDisplacementMap feDistantLight "
     & "feDropShadow feFlood feFuncA feFuncB feFuncG feFuncR feGaussianBlur "
     & "feImage feMerge feMergeNode feMorphology feOffset fePointLight "
     & "feSpecularLighting feSpotLight feTile feTurbulence foreignObject glyphRef "
     & "linearGradient radialGradient textPath";

   SVG_Attributes : constant String :=
     "attributeName attributeType baseFrequency baseProfile calcMode clipPathUnits "
     & "diffuseConstant edgeMode filterUnits glyphRef gradientTransform gradientUnits "
     & "kernelMatrix kernelUnitLength keyPoints keySplines keyTimes lengthAdjust "
     & "limitingConeAngle markerHeight markerUnits markerWidth maskContentUnits "
     & "maskUnits numOctaves pathLength patternContentUnits patternTransform "
     & "patternUnits pointsAtX pointsAtY pointsAtZ preserveAlpha preserveAspectRatio "
     & "primitiveUnits refX refY repeatCount repeatDur requiredExtensions "
     & "requiredFeatures specularConstant specularExponent spreadMethod startOffset "
     & "stdDeviation stitchTiles surfaceScale systemLanguage tableValues targetX "
     & "targetY textLength viewBox viewTarget xChannelSelector yChannelSelector "
     & "zoomAndPan";

   --  The start tags that end foreign content, each between spaces; font
   --  ends it only with a color, face or size attribute.
   Breakout_Tags : constant String :=
     " b big blockquote body br center code dd div dl dt em embed h1 h2 h3 h4 h5 h6"
     & " head hr i img li listing menu meta nobr ol p pre ruby s small span strong"
     & " strike sub sup table tt u ul var ";
   Longest_Breakout : constant := 10;

   SVG_Tag_Map, SVG_Attribute_Map : Name_Maps.Map;

   procedure Fill (Map : in out Name_Maps.Map; Table : String) is
      First : Positive := Table'First;
   begin
      for K in Table'Range loop
         if K = Table'Last or else Table (K + 1) = ' ' then
            Map.Insert (Lower (Table (First .. K)), Table (First .. K));
            First := K + 2;
         end if;
      end loop;
   end Fill;

   function Adjusted (Map : Name_Maps.Map; Name : String) return String is
      Position : constant Name_Maps.Cursor := Map.Find (Name);
   begin
      return (if Name_Maps.Has_Element (Position) then Name_Maps.Element (Position) else Name);
   end Adjusted;

   function SVG_Tag_Name (Name : String) return String is (Adjusted (SVG_Tag_Map, Name));

   function SVG_Attribute_Name (Name : String) return String is
     (Adjusted (SVG_Attribute_Map, Name));

   function Foreign_Attribute_Namespace (Name : String) return Attribute_Namespace is
     (if Name = "xlink:actuate" or else Name = "xlink:arcrole" or else Name = "xlink:href"
        or else Name = "xlink:role" or else Name = "xlink:show" or else Name = "xlink:title"
        or else Name = "xlink:type"
      then XLink_Namespace
      elsif Name = "xml:lang" or else Name = "xml:space" then XML_Namespace
      elsif Name = "xmlns" or else Name = "xmlns:xlink" then XMLNS_Namespace
      else No_Namespace);

   function Breaks_Out (Name, Raw_Tag : String) return Boolean is
   begin
      if Name = "font" then
         declare
            Color, Face, Size : Boolean;
            Unused_C : constant String := Find_Attribute (Attribute_Text (Raw_Tag), "color", Color);
            Unused_F : constant String := Find_Attribute (Attribute_Text (Raw_Tag), "face", Face);
            Unused_S : constant String := Find_Attribute (Attribute_Text (Raw_Tag), "size", Size);
            pragma Unreferenced (Unused_C, Unused_F, Unused_S);
         begin
            return Color or else Face or else Size;
         end;
      end if;
      if Name'Length in 1 .. Longest_Breakout then
         for K in Breakout_Tags'First + 1 .. Breakout_Tags'Last - Name'Length loop
            if Breakout_Tags (K - 1) = ' ' and then Breakout_Tags (K + Name'Length) = ' '
              and then Breakout_Tags (K .. K + Name'Length - 1) = Name
            then
               return True;
            end if;
         end loop;
      end if;
      return False;
   end Breaks_Out;

   procedure Read_Foreign_Tag
     (Raw_Tag      : String;
      Attributes   : out Unbounded_String;
      Self_Closing : out Boolean;
      NULs         : Boolean := True)
   is
      I            : Natural := Raw_Tag'First;
      Found, Slash : Boolean;
      A            : Attribute_Span;
      Seen         : Name_Sets.Set;

      procedure Escaped (Text : String) is
      begin
         for C of Text loop
            case C is
               when '&' => Append (Attributes, "&amp;");
               when '"' => Append (Attributes, "&quot;");
               when '<' => Append (Attributes, "&lt;");
               when '>' => Append (Attributes, "&gt;");
               when ASCII.HT => Append (Attributes, "&#9;");
               when ASCII.LF => Append (Attributes, "&#10;");
               when ASCII.CR => Append (Attributes, "&#13;");
               when others => Append (Attributes, C);
            end case;
         end loop;
      end Escaped;

   begin
      Attributes := Null_Unbounded_String;
      Skip_Tag_Name (Raw_Tag, I);
      loop
         Next_Attribute (Raw_Tag, I, Found, A, Slash);
         exit when not Found;
         declare
            Written : String renames Raw_Tag (A.Name_First .. A.Name_Last);
            Name    : constant String :=
              (if NULs and then Has_NUL (Written)
               then NUL_Replaced (SVG_Attribute_Name (ASCII_Lower (Written)))
               else SVG_Attribute_Name (ASCII_Lower (Written)));
         begin
            --  The first of a name is kept.
            if not Seen.Contains (Name) then
               Seen.Insert (Name);
               Append (Attributes, ' ');
               Append (Attributes, Name);
               Append (Attributes, "=""");
               Escaped (Decode_Entities (Raw_Tag (A.Value_First .. A.Value_Last), In_Attribute => True));
               Append (Attributes, '"');
            end if;
         end;
      end loop;
      Self_Closing := Slash;
   end Read_Foreign_Tag;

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

   function Integer_Attribute (S : String; Value : out Natural) return Boolean is
      V     : Integer;
      Valid : constant Boolean := Parse_Integer (S, V) and then V >= 0;
   begin
      Value := (if Valid then Integer'Min (V, Integer (Max_Attribute_Value)) else 0);
      return Valid;
   end Integer_Attribute;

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
               elsif not UTF8.Is_Continuation (T (K)) then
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

begin
   for Tag in HTML_Tag range HTML_Tag'Succ (Unknown) .. HTML_Tag'Last loop
      Tags_By_Name.Insert (Name_Of (Tag), Tag);
   end loop;
   Fill (SVG_Tag_Map, SVG_Tags);
   Fill (SVG_Attribute_Map, SVG_Attributes);
end Adi.Widget.Html_View.Markup;
