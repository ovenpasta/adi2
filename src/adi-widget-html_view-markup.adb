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

   --  Named character references, HTML 4's and those HTML reads bare, sorted by
   --  name: each name, a colon, or an equals sign for one read without
   --  its semicolon too, its code points in hex joined by a plus sign,
   --  and a space.
   Named_References : constant String :=
     "AElig=C6 AMP=26 Aacute=C1 Acirc=C2 Agrave=C0 Alpha:391 Aring=C5 Atilde=C3 Auml=C4 Beta:392 "
     & "COPY=A9 Ccedil=C7 Chi:3A7 Dagger:2021 Delta:394 ETH=D0 Eacute=C9 Ecirc=CA Egrave=C8 "
     & "Epsilon:395 Eta:397 Euml=CB GT=3E Gamma:393 Iacute=CD Icirc=CE Igrave=CC Iota:399 Iuml=CF "
     & "Kappa:39A LT=3C Lambda:39B Mu:39C Ntilde=D1 Nu:39D OElig:152 Oacute=D3 Ocirc=D4 Ograve=D2 "
     & "Omega:3A9 Omicron:39F Oslash=D8 Otilde=D5 Ouml=D6 Phi:3A6 Pi:3A0 Prime:2033 Psi:3A8 QUOT=22 "
     & "REG=AE Rho:3A1 Scaron:160 Sigma:3A3 THORN=DE TRADE:2122 Tau:3A4 Theta:398 Uacute=DA "
     & "Ucirc=DB Ugrave=D9 Upsilon:3A5 Uuml=DC Xi:39E Yacute=DD Yuml:178 Zeta:396 aacute=E1 "
     & "acirc=E2 acute=B4 aelig=E6 agrave=E0 alefsym:2135 alpha:3B1 amp=26 and:2227 ang:2220 "
     & "apos:27 aring=E5 asymp:2248 atilde=E3 auml=E4 bdquo:201E beta:3B2 brvbar=A6 bull:2022 "
     & "cap:2229 ccedil=E7 cedil=B8 cent=A2 chi:3C7 circ:2C6 clubs:2663 cong:2245 copy=A9 "
     & "crarr:21B5 cup:222A curren=A4 dArr:21D3 dagger:2020 darr:2193 deg=B0 delta:3B4 diams:2666 "
     & "divide=F7 eacute=E9 ecirc=EA egrave=E8 empty:2205 emsp:2003 ensp:2002 epsilon:3B5 "
     & "equiv:2261 eta:3B7 eth=F0 euml=EB euro:20AC exist:2203 fnof:192 forall:2200 frac12=BD "
     & "frac14=BC frac34=BE frasl:2044 gamma:3B3 ge:2265 gt=3E hArr:21D4 harr:2194 hearts:2665 "
     & "hellip:2026 iacute=ED icirc=EE iexcl=A1 igrave=EC image:2111 infin:221E int:222B iota:3B9 "
     & "iquest=BF isin:2208 iuml=EF kappa:3BA lArr:21D0 lambda:3BB lang:27E8 laquo=AB larr:2190 "
     & "lceil:2308 ldquo:201C le:2264 lfloor:230A lowast:2217 loz:25CA lrm:200E lsaquo:2039 "
     & "lsquo:2018 lt=3C macr=AF mdash:2014 micro=B5 middot=B7 minus:2212 mu:3BC nabla:2207 nbsp=A0 "
     & "ndash:2013 ne:2260 ni:220B not=AC notin:2209 nsub:2284 ntilde=F1 nu:3BD oacute=F3 ocirc=F4 "
     & "oelig:153 ograve=F2 oline:203E omega:3C9 omicron:3BF oplus:2295 or:2228 ordf=AA ordm=BA "
     & "oslash=F8 otilde=F5 otimes:2297 ouml=F6 para=B6 part:2202 permil:2030 perp:22A5 phi:3C6 "
     & "pi:3C0 piv:3D6 plusmn=B1 pound=A3 prime:2032 prod:220F prop:221D psi:3C8 quot=22 rArr:21D2 "
     & "radic:221A rang:27E9 raquo=BB rarr:2192 rceil:2309 rdquo:201D real:211C reg=AE rfloor:230B "
     & "rho:3C1 rlm:200F rsaquo:203A rsquo:2019 sbquo:201A scaron:161 sdot:22C5 sect=A7 shy=AD "
     & "sigma:3C3 sigmaf:3C2 sim:223C spades:2660 sub:2282 sube:2286 sum:2211 sup:2283 sup1=B9 "
     & "sup2=B2 sup3=B3 supe:2287 szlig=DF tau:3C4 there4:2234 theta:3B8 thetasym:3D1 thinsp:2009 "
     & "thorn=FE tilde:2DC times=D7 trade:2122 uArr:21D1 uacute=FA uarr:2191 ucirc=FB ugrave=F9 "
     & "uml=A8 upsih:3D2 upsilon:3C5 uuml=FC weierp:2118 xi:3BE yacute=FD yen=A5 yuml=FF zeta:3B6 "
     & "zwj:200D zwnj:200C ";
   Longest_Reference      : constant := 8;
   Longest_Bare_Reference : constant := 6;

   --  Where each starts there.
   Reference_Starts : array (1 .. 260) of Positive;
   Reference_Count  : Natural := 0;

   --  Where Name's character codes start in Named_References, 0 for no
   --  such name, or, with Bare, one that needs its semicolon.
   function Find_Reference (Name : String; Bare : Boolean) return Natural is
      Low  : Positive := 1;
      High : Natural := Reference_Count;
   begin
      while Low <= High loop
         declare
            Middle : constant Positive := (Low + High) / 2;
            First  : constant Positive := Reference_Starts (Middle);
            Last   : Natural := First;
         begin
            while Named_References (Last + 1) not in ':' | '=' loop
               Last := Last + 1;
            end loop;
            if Named_References (First .. Last) = Name then
               return (if Bare and then Named_References (Last + 1) = ':' then 0 else Last + 2);
            elsif Named_References (First .. Last) < Name then
               Low := Middle + 1;
            else
               High := Middle - 1;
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
   for K in Named_References'First .. Named_References'Last - 1 loop
      if K = 1 or else Named_References (K - 1) = ' ' then
         Reference_Count := Reference_Count + 1;
         Reference_Starts (Reference_Count) := K;
      end if;
   end loop;
   Fill (SVG_Tag_Map, SVG_Tags);
   Fill (SVG_Attribute_Map, SVG_Attributes);
end Adi.Widget.Html_View.Markup;
