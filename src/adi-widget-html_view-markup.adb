--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Hashed_Sets;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings.UTF_Encoding.Wide_Wide_Strings;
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
        or else Name = "base"
        or else Name = "basefont"
        or else Name = "bgsound"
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
      I : Positive := S'First;
      J : Natural := 0;
   begin
      while I <= S'Last and then Is_HTML_Space (S (I)) loop
         I := I + 1;
      end loop;

      if I <= S'Last and then S (I) = '/' then
         I := I + 1;
      end if;

      J := I;
      while J <= S'Last loop
         exit when Is_HTML_Space (S (J))
           or else S (J) = '/'
           or else S (J) = '>';
         J := J + 1;
      end loop;

      if I > S'Last or else J <= I then
         return "";
      end if;

      if NULs and then Has_NUL (S (I .. J - 1)) then
         return NUL_Replaced (S (I .. J - 1));
      end if;
      return S (I .. J - 1);
   end Raw_Tag_Name;

   function Extract_Tag_Name (S : String; NULs : Boolean := True) return String is
     (ASCII_Lower (Raw_Tag_Name (S, NULs)));

   function Is_Closing_Tag (S : String) return Boolean is
      I : Positive := S'First;
   begin
      while I <= S'Last and then Is_HTML_Space (S (I)) loop
         I := I + 1;
      end loop;

      return I <= S'Last and then S (I) = '/';
   end Is_Closing_Tag;

   procedure Scan_Attributes
     (Tag_Content : String;
      Process     : not null access procedure
        (Key : String; First : Positive; Last : Natural; Stop : out Boolean))
   is
      I    : Integer := Tag_Content'First;
      Stop : Boolean := False;

      procedure Skip_Spaces is
      begin
         while I <= Tag_Content'Last and then Is_HTML_Space (Tag_Content (I)) loop
            I := I + 1;
         end loop;
      end Skip_Spaces;

      function Read_Ident return String is
         Start : constant Integer := I;
      begin
         while I <= Tag_Content'Last loop
            exit when Is_HTML_Space (Tag_Content (I))
              or else Tag_Content (I) = '='
              or else Tag_Content (I) = '>';
            I := I + 1;
         end loop;

         if Start > Tag_Content'Last or else I <= Start then
            return "";
         end if;

         return Lower (Tag_Content (Start .. I - 1));
      end Read_Ident;

      --  The value at I: First .. Last of Tag_Content, empty (Last
      --  below First) where there is none or its quote is not closed.
      procedure Read_Value (First : out Positive; Last : out Natural) is
         Quote : Character;
      begin
         First := I;
         Last := I - 1;
         if I > Tag_Content'Last then
            return;
         end if;

         if Tag_Content (I) = '"' or else Tag_Content (I) = ''' then
            Quote := Tag_Content (I);
            I := I + 1;
            First := I;
            while I <= Tag_Content'Last and then Tag_Content (I) /= Quote loop
               I := I + 1;
            end loop;

            Last := (if I <= Tag_Content'Last then I - 1 else First - 1);
            --  Past the closing quote, which starts no attribute.
            if I <= Tag_Content'Last then
               I := I + 1;
            end if;
            return;
         end if;

         while I <= Tag_Content'Last loop
            exit when Is_HTML_Space (Tag_Content (I)) or else Tag_Content (I) = '>';
            I := I + 1;
         end loop;
         Last := I - 1;
      end Read_Value;
   begin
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
                     First : Positive;
                     Last  : Natural;
                  begin
                     Read_Value (First, Last);
                     Process (Key, First, Last, Stop);
                  end;
               else
                  Process (Key, I, I - 1, Stop);
               end if;
               exit when Stop;
            end if;
         end;
      end loop;
   end Scan_Attributes;

   function Find_Attribute
     (Tag_Content : String;
      Name        : String;
      Found       : out Boolean) return String
   is
      Name_Low : constant String := Lower (Name);
      Hit      : Boolean := False;
      Result   : Unbounded_String;

      procedure Take (Key : String; First : Positive; Last : Natural; Stop : out Boolean) is
      begin
         Stop := Key = Name_Low;
         if Stop then
            Hit := True;
            Result := To_Unbounded_String (Decode_Entities (Tag_Content (First .. Last)));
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
      while I <= Raw_Tag'Last and then Is_HTML_Space (Raw_Tag (I)) loop
         I := I + 1;
      end loop;
      while I <= Raw_Tag'Last
        and then not Is_HTML_Space (Raw_Tag (I))
        and then Raw_Tag (I) /= '/'
      loop
         I := I + 1;
      end loop;
      if NULs and then Has_NUL (Raw_Tag (I .. Raw_Tag'Last)) then
         return NUL_Replaced (Raw_Tag (I .. Raw_Tag'Last));
      end if;
      return Raw_Tag (I .. Raw_Tag'Last);
   end Attribute_Text;

   --  The HTML 4 named character references, sorted by name.
   type Named_Reference is record
      Name : String (1 .. 8);
      Last : Positive;
      Code : Natural;
   end record;

   function Named (Name : String; Code : Natural) return Named_Reference is
      Result : Named_Reference := (Name => [others => ' '], Last => Name'Length, Code => Code);
   begin
      Result.Name (1 .. Name'Length) := Name;
      return Result;
   end Named;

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
   --  written. A NUL is U+FFFD, or dropped when Drop_NUL.
   function Decode_Entities (S : String; Drop_NUL : Boolean := False) return String is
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
         if S (I) = ASCII.NUL then
            if not Drop_NUL then
               Append (Result, Replacement);
            end if;
            I := I + 1;
         elsif S (I) /= '&' then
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

   ---------------------------------------------------------------------------
   --  Foreign content.
   ---------------------------------------------------------------------------

   --  Names HTML's parser spells otherwise than in lower case, by their
   --  lower-case spelling.
   package Name_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => String,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");

   package Name_Sets is new Ada.Containers.Indefinite_Hashed_Sets
     (Element_Type => String, Hash => Ada.Strings.Hash, Equivalent_Elements => "=");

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
      --  HTML's tokenizer states from "before attribute name" on; the
      --  tag's > ends the text.
      type State is
        (Before_Name, In_Name, After_Name, Before_Value, Quoted, Unquoted,
         After_Quoted, Slash);
      S           : State := Before_Name;
      Quote       : Character := '"';
      Name_First  : Positive := Raw_Tag'First;
      Name_Last   : Natural := 0;
      Value_First : Positive := Raw_Tag'First;
      Value_Last  : Natural := 0;
      Has_Value   : Boolean := False;
      Seen        : Name_Sets.Set;
      I           : Natural := Raw_Tag'First;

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

      --  The attribute read so far, kept unless one of its name was.
      procedure Finish is
      begin
         if Name_Last >= Name_First then
            declare
               Written : String renames Raw_Tag (Name_First .. Name_Last);
               Name    : constant String :=
                 (if NULs and then Has_NUL (Written)
                  then NUL_Replaced (SVG_Attribute_Name (ASCII_Lower (Written)))
                  else SVG_Attribute_Name (ASCII_Lower (Written)));
            begin
               if not Seen.Contains (Name) then
                  Seen.Insert (Name);
                  Append (Attributes, ' ');
                  Append (Attributes, Name);
                  Append (Attributes, "=""");
                  if Has_Value and then Value_Last >= Value_First then
                     Escaped (Decode_Entities (Raw_Tag (Value_First .. Value_Last)));
                  end if;
                  Append (Attributes, '"');
               end if;
            end;
         end if;
         Name_First := Raw_Tag'First;
         Name_Last := Raw_Tag'First - 1;
         Has_Value := False;
      end Finish;

      procedure Start_Name is
      begin
         Name_First := I;
         Name_Last := I;
         S := In_Name;
      end Start_Name;
   begin
      Attributes := Null_Unbounded_String;
      Self_Closing := False;
      Name_Last := Raw_Tag'First - 1;
      --  Past the tag's name.
      while I <= Raw_Tag'Last and then Is_HTML_Space (Raw_Tag (I)) loop
         I := I + 1;
      end loop;
      if I <= Raw_Tag'Last and then Raw_Tag (I) = '/' then
         I := I + 1;
      end if;
      while I <= Raw_Tag'Last and then not Is_HTML_Space (Raw_Tag (I))
        and then Raw_Tag (I) /= '/'
      loop
         I := I + 1;
      end loop;
      while I <= Raw_Tag'Last loop
         declare
            C     : constant Character := Raw_Tag (I);
            Again : Boolean := False;
         begin
            case S is
               when Before_Name =>
                  if C = '/' then
                     S := Slash;
                  elsif not Is_HTML_Space (C) then
                     Start_Name;
                  end if;
               when In_Name =>
                  if Is_HTML_Space (C) then
                     S := After_Name;
                  elsif C = '/' then
                     Finish;
                     S := Slash;
                  elsif C = '=' and then I > Name_First then
                     S := Before_Value;
                  else
                     Name_Last := I;
                  end if;
               when After_Name =>
                  if C = '/' then
                     Finish;
                     S := Slash;
                  elsif C = '=' then
                     S := Before_Value;
                  elsif not Is_HTML_Space (C) then
                     Finish;
                     Start_Name;
                  end if;
               when Before_Value =>
                  if C = '"' or else C = ''' then
                     Quote := C;
                     Has_Value := True;
                     Value_First := I + 1;
                     Value_Last := I;
                     S := Quoted;
                  elsif not Is_HTML_Space (C) then
                     Has_Value := True;
                     Value_First := I;
                     Value_Last := I;
                     S := Unquoted;
                  end if;
               when Quoted =>
                  if C = Quote then
                     Finish;
                     S := After_Quoted;
                  else
                     Value_Last := I;
                  end if;
               when Unquoted =>
                  if Is_HTML_Space (C) then
                     Finish;
                     S := Before_Name;
                  else
                     Value_Last := I;
                  end if;
               when After_Quoted =>
                  if Is_HTML_Space (C) then
                     S := Before_Name;
                  elsif C = '/' then
                     S := Slash;
                  else
                     S := Before_Name;
                     Again := True;
                  end if;
               when Slash =>
                  --  A / not right before the tag's end is nothing.
                  S := Before_Name;
                  Again := True;
            end case;
            if not Again then
               I := I + 1;
            end if;
         end;
      end loop;
      case S is
         when In_Name | After_Name | Before_Value | Quoted | Unquoted =>
            Finish;
         when Slash =>
            Self_Closing := True;
         when Before_Name | After_Quoted =>
            null;
      end case;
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

   function Hex_Digit (C : Character) return Natural is
     (case C is
         when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
         when 'a' .. 'f' => Character'Pos (C) - Character'Pos ('a') + 10,
         when 'A' .. 'F' => Character'Pos (C) - Character'Pos ('A') + 10,
         when others     => 0);

   function Is_Hex (C : Character) return Boolean is
     (C in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F');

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
   Fill (SVG_Tag_Map, SVG_Tags);
   Fill (SVG_Attribute_Map, SVG_Attributes);
end Adi.Widget.Html_View.Markup;
