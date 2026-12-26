--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Ada.Strings.Maps;
with Ada.Unchecked_Deallocation;

with Adi.CSS_Media;

package body Adi.CSS_Imports is

   use Ada.Strings.Unbounded;

   function Lower (S : String) return String
     renames Ada.Characters.Handling.To_Lower;

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF);

   function Is_Name_Char (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_');

   Spaces : constant Ada.Strings.Maps.Character_Set :=
     Ada.Strings.Maps.To_Set (" " & ASCII.HT & ASCII.LF & ASCII.CR & ASCII.FF);

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Spaces, Spaces));

   --  S at I starts with Word, case aside.
   function Starts_With (S : String; I : Positive; Word : String) return Boolean is
     (I + Word'Length - 1 <= S'Last
      and then Lower (S (I .. I + Word'Length - 1)) = Word);

   ---------------------------------------------------------------------------
   --  References
   ---------------------------------------------------------------------------

   --  Where S's scheme ends, at its ":", or 0 when it has none.
   function Scheme_End (S : String) return Natural is
   begin
      if S'Length = 0 or else S (S'First) not in 'a' .. 'z' | 'A' .. 'Z' then
         return 0;
      end if;
      for K in S'First + 1 .. S'Last loop
         if S (K) = ':' then
            return K;
         elsif S (K) not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '+' | '-' | '.' then
            return 0;
         end if;
      end loop;
      return 0;
   end Scheme_End;

   --  The end of S's path: before its query or fragment.
   function Path_End (S : String; From : Positive) return Natural is
   begin
      for K in From .. S'Last loop
         if S (K) in '?' | '#' then
            return K - 1;
         end if;
      end loop;
      return S'Last;
   end Path_End;

   --  Path with its "." and ".." segments taken out. A relative one keeps
   --  the ".." that climb past its start, and is "" when nothing is left.
   function Without_Dots (Path : String) return String is
      Absolute : constant Boolean := Path'Length > 0 and then Path (Path'First) = '/';
      --  The segments kept, each as "/" and its text.
      Kept     : Unbounded_String;
      Trailing : Boolean := False;
      K        : Positive := (if Absolute then Path'First + 1 else Path'First);

      function Ends_In_Up return Boolean is
        (Length (Kept) >= 3 and then Slice (Kept, Length (Kept) - 2, Length (Kept)) = "/..");
   begin
      if Path'Length = 0 then
         return "";
      end if;
      loop
         declare
            Slash : constant Natural := Ada.Strings.Fixed.Index (Path (K .. Path'Last), "/");
            Last  : constant Natural := (if Slash = 0 then Path'Last else Slash - 1);
            Seg   : String renames Path (K .. Last);
         begin
            if Seg = "." then
               Trailing := True;
            elsif Seg = ".." then
               if Length (Kept) > 0 and then not Ends_In_Up then
                  Delete (Kept, Index (Kept, "/", Ada.Strings.Backward), Length (Kept));
               elsif not Absolute then
                  Append (Kept, "/..");
               end if;
               Trailing := True;
            else
               Append (Kept, "/");
               Append (Kept, Seg);
               Trailing := False;
            end if;
            exit when Slash = 0;
            K := Slash + 1;
            if K > Path'Last then
               --  A path ending in "/" ends in an empty segment.
               Append (Kept, "/");
               Trailing := False;
               exit;
            end if;
         end;
      end loop;
      if Trailing then
         Append (Kept, "/");
      end if;
      if Absolute then
         return (if Length (Kept) = 0 then "/" else To_String (Kept));
      elsif Length (Kept) <= 1 then
         return "";
      else
         return Slice (Kept, 2, Length (Kept));
      end if;
   end Without_Dots;


   function Resolve (Base, Ref : String) return String is
      R : constant String := Trim (Ref);
   begin
      if Base = "" or else Scheme_End (R) > 0 then
         return R;
      end if;
      declare
         Colon     : constant Natural := Scheme_End (Base);
         After     : constant Positive := (if Colon = 0 then Base'First else Colon + 1);
         Has_Auth  : constant Boolean :=
           After + 1 <= Base'Last and then Base (After .. After + 1) = "//";
         Auth_End  : Natural := After - 1;
         Frag      : constant Natural := Ada.Strings.Fixed.Index (Base, "#");
         No_Frag   : constant Natural := (if Frag = 0 then Base'Last else Frag - 1);
         --  Built on the heap: a reference may be as long as a sheet.
         Result    : Unbounded_String;
      begin
         if Has_Auth then
            Auth_End := After + 1;
            while Auth_End < Base'Last and then Base (Auth_End + 1) not in '/' | '?' | '#' loop
               Auth_End := Auth_End + 1;
            end loop;
         end if;
         declare
            Prefix : String renames Base (Base'First .. Auth_End);
            B_Last : constant Natural := Path_End (Base, Auth_End + 1);
            B_Path : String renames Base (Auth_End + 1 .. B_Last);
         begin
            if R'Length = 0 or else R (R'First) = '#' then
               Append (Result, Base (Base'First .. No_Frag));
               Append (Result, R);
               return To_String (Result);
            elsif R (R'First) = '?' then
               Append (Result, Prefix);
               Append (Result, B_Path);
               Append (Result, R);
               return To_String (Result);
            elsif R'Length >= 2 and then R (R'First .. R'First + 1) = "//" then
               Append (Result, Base (Base'First .. After - 1));
               Append (Result, R);
               return To_String (Result);
            end if;
            declare
               R_Last : constant Natural := Path_End (R, R'First);
               R_Path : String renames R (R'First .. R_Last);
               Suffix : String renames R (R_Last + 1 .. R'Last);
               Merged : Unbounded_String;
            begin
               Append (Result, Prefix);
               if R (R'First) = '/' then
                  Append (Result, Without_Dots (R_Path));
               else
                  declare
                     Slash : constant Natural :=
                       Ada.Strings.Fixed.Index (B_Path, "/", Ada.Strings.Backward);
                  begin
                     if Has_Auth and then B_Path'Length = 0 then
                        Append (Merged, "/");
                     elsif Slash > 0 then
                        Append (Merged, B_Path (B_Path'First .. Slash));
                     end if;
                     Append (Merged, R_Path);
                     Merged := To_Unbounded_String (Without_Dots (To_String (Merged)));
                     --  Relative to the document: "./" for its directory,
                     --  and before a first segment that would read as a
                     --  scheme.
                     if Prefix = ""
                       and then (Length (Merged) = 0 or else Scheme_End (To_String (Merged)) > 0)
                     then
                        Append (Result, "./");
                     end if;
                     Append (Result, Merged);
                  end;
               end if;
               Append (Result, Suffix);
               return To_String (Result);
            end;
         end;
      end;
   end Resolve;

   ---------------------------------------------------------------------------
   --  Sheets
   ---------------------------------------------------------------------------

   --  The literal at I, read as Adi.CSS_Media reads it.
   function Literal_At (S : String; I : Positive) return Adi.CSS_Media.Literal
     renames Adi.CSS_Media.Literal_At;

   use type Adi.CSS_Media.Literal_Kind;

   --  Past the space, comments and HTML comment marks from I.
   function Skip_Blank (S : String; I : Positive) return Positive is
      K : Positive := I;
   begin
      while K <= S'Last loop
         if Is_Space (S (K)) then
            K := K + 1;
         elsif Literal_At (S, K).Kind = Adi.CSS_Media.Comment then
            K := Literal_At (S, K).Stop;
         elsif K + 3 <= S'Last and then S (K .. K + 3) = "<!--" then
            K := K + 4;
         elsif K + 2 <= S'Last and then S (K .. K + 2) = "-->" then
            K := K + 3;
         else
            exit;
         end if;
      end loop;
      return K;
   end Skip_Blank;

   --  Where the statement from I ends: its ";", or the "{" that makes it
   --  a block (Block), outside literals and parentheses; the end of S + 1
   --  when neither comes.
   function Statement_End (S : String; I : Positive; Block : out Boolean) return Positive is
      K     : Positive := I;
      Depth : Natural := 0;
   begin
      Block := False;
      while K <= S'Last loop
         declare
            L : constant Adi.CSS_Media.Literal := Literal_At (S, K);
         begin
            if L.Kind /= Adi.CSS_Media.No_Literal then
               K := L.Stop;
            else
               case S (K) is
                  when '(' =>
                     Depth := Depth + 1;
                  when ')' =>
                     Depth := (if Depth > 0 then Depth - 1 else 0);
                  when ';' =>
                     if Depth = 0 then
                        return K;
                     end if;
                  when '{' =>
                     if Depth = 0 then
                        Block := True;
                        return K;
                     end if;
                  when others =>
                     null;
               end case;
               K := K + 1;
            end if;
         end;
      end loop;
      return S'Last + 1;
   end Statement_End;

   --  Past the parenthesis opened before I, the one closing it included.
   function Close_Paren (S : String; I : Positive) return Positive is
      K     : Positive := I;
      Depth : Natural := 1;
   begin
      while K <= S'Last loop
         declare
            L : constant Adi.CSS_Media.Literal := Literal_At (S, K);
         begin
            if L.Kind /= Adi.CSS_Media.No_Literal then
               K := L.Stop;
            else
               if S (K) = '(' then
                  Depth := Depth + 1;
               elsif S (K) = ')' then
                  Depth := Depth - 1;
                  if Depth = 0 then
                     return K + 1;
                  end if;
               end if;
               K := K + 1;
            end if;
         end;
      end loop;
      return S'Last + 1;
   end Close_Paren;

   --  The text of the string at I, its escapes read, and past it in Next;
   --  Closed when it ends with its quote.
   function String_Text
     (S : String; I : Positive; Next : out Positive; Closed : out Boolean) return String
   is
      L    : constant Adi.CSS_Media.Literal := Literal_At (S, I);
      Text : Unbounded_String;
      K    : Positive := I + 1;
   begin
      Next := L.Stop;
      Closed := not L.Open and then L.Stop - 1 > I and then S (L.Stop - 1) = S (I);
      while K < L.Stop - (if Closed then 1 else 0) loop
         if S (K) = '\' and then K < S'Last then
            K := K + 1;
            if S (K) not in ASCII.LF | ASCII.CR | ASCII.FF then
               Append (Text, S (K));
            end if;
         else
            Append (Text, S (K));
         end if;
         K := K + 1;
      end loop;
      return To_String (Text);
   end String_Text;

   --  An @import's prelude, what follows "@import": the sheet it names,
   --  whether its supports() condition holds (True without one), and its
   --  media query list. False when it names none.
   procedure Read_Import
     (Prelude  : String;
      Valid    : out Boolean;
      URL      : out Unbounded_String;
      Supports : out Boolean;
      Media    : out Unbounded_String)
   is
      K      : Positive := Skip_Blank (Prelude, Prelude'First);
      Closed : Boolean := True;
   begin
      Valid := False;
      Supports := True;
      URL := Null_Unbounded_String;
      Media := Null_Unbounded_String;
      if K > Prelude'Last then
         return;
      end if;
      if Prelude (K) in '"' | ''' then
         URL := To_Unbounded_String (String_Text (Prelude, K, K, Closed));
      elsif Starts_With (Prelude, K, "url(") then
         K := K + 4;
         while K <= Prelude'Last and then Is_Space (Prelude (K)) loop
            K := K + 1;
         end loop;
         if K <= Prelude'Last and then Prelude (K) in '"' | ''' then
            URL := To_Unbounded_String (String_Text (Prelude, K, K, Closed));
         else
            declare
               First : constant Positive := K;
            begin
               while K <= Prelude'Last and then Prelude (K) /= ')'
                 and then not Is_Space (Prelude (K))
               loop
                  K := K + 1;
               end loop;
               URL := To_Unbounded_String (Prelude (First .. K - 1));
            end;
         end if;
         while K <= Prelude'Last and then Is_Space (Prelude (K)) loop
            K := K + 1;
         end loop;
         if K > Prelude'Last or else Prelude (K) /= ')' then
            return;
         end if;
         K := K + 1;
      else
         return;
      end if;
      --  A string its line ends is no reference.
      if not Closed then
         return;
      end if;

      K := Skip_Blank (Prelude, K);
      if Starts_With (Prelude, K, "layer(") then
         K := Skip_Blank (Prelude, Close_Paren (Prelude, K + 6));
      elsif Starts_With (Prelude, K, "layer")
        and then (K + 5 > Prelude'Last or else not Is_Name_Char (Prelude (K + 5)))
      then
         K := Skip_Blank (Prelude, K + 5);
      end if;
      if Starts_With (Prelude, K, "supports(") then
         declare
            Past : constant Positive := Close_Paren (Prelude, K + 9);
            Last : constant Natural :=
              (if Past - 1 <= Prelude'Last and then Prelude (Past - 1) = ')' then Past - 2
               else Prelude'Last);
         begin
            Supports := Adi.CSS_Media.Supports
              (Prelude (K + 9 .. Last), Declaration_Alone => True);
            K := Skip_Blank (Prelude, Past);
         end;
      end if;
      Media := To_Unbounded_String (Trim (Prelude (K .. Prelude'Last)));
      Valid := Length (URL) > 0;
   end Read_Import;

   --  "url(" at K, case aside: an unquoted one would reach past the list
   --  into what follows it, as Literal_At reads it there.
   function URL_At (Media : String; K : Positive) return Boolean is
     (K + 3 <= Media'Last
      and then Media (K) in 'u' | 'U' and then Media (K + 1) in 'r' | 'R'
      and then Media (K + 2) in 'l' | 'L' and then Media (K + 3) = '(');

   function Plain_Media (Media : String) return Boolean is
     (for all K in Media'Range =>
        Media (K) not in '{' | '}' | ';' | '"' | ''' | '\'
        and then not URL_At (Media, K)
        and then Literal_At (Media, K).Kind = Adi.CSS_Media.No_Literal);

   ---------------------------------------------------------------------------
   --  Closing
   ---------------------------------------------------------------------------

   --  A sheet's text as it is appended: what it holds open, as
   --  Adi.CSS_Media walks it and Adi.CSS_Parser reads it.
   type Closer is record
      --  Blocks open, a "}" closing each.
      Depth   : Natural := 0;
      --  Parentheses and brackets open since the last brace, innermost
      --  last.
      Open    : Unbounded_String;
      --  Text outside every block since the last rule or statement ended:
      --  a prelude still waiting for its block.
      Pending : Boolean := False;
      --  That text is an at-rule's, which a ";" ends.
      In_At   : Boolean := False;
      --  What ends the literal the text ended inside, if any.
      Tail    : Unbounded_String;
      --  Characters the closing and the references resolved added.
      Extra   : Natural := 0;
   end record;

   --  A brace as an escape, which no walk counts.
   function Escaped (Brace : Character) return String is
     (if Brace = '{' then "\7b " else "\7d ");

   --  S as a double-quoted string may hold it: its Unsafe characters as
   --  a reference writes them.
   function Percent_Encoded (S : String; Unsafe : Ada.Strings.Maps.Character_Set) return String is
      Hex    : constant String := "0123456789ABCDEF";
      Result : Unbounded_String;
   begin
      for Ch of S loop
         if Ada.Strings.Maps.Is_In (Ch, Unsafe) then
            Append (Result, '%' & Hex (Character'Pos (Ch) / 16 + 1)
                            & Hex (Character'Pos (Ch) mod 16 + 1));
         else
            Append (Result, Ch);
         end if;
      end loop;
      return To_String (Result);
   end Percent_Encoded;

   --  Appends Text, of the sheet Base names, to Result, its braces inside
   --  literals escaped and the references of its url()s resolved, and
   --  notes what it leaves open.
   procedure Feed
     (C      : in out Closer;
      Text   : String;
      Base   : String;
      Spent  : in out Budget;
      Result : in out Unbounded_String)
   is
      K    : Positive := Text'First;
      From : Positive := Text'First;

      --  Text (At_K .. Past - 1) goes out as Instead.
      procedure Replace (At_K, Past : Positive; Instead : String) is
      begin
         Append (Result, Text (From .. At_K - 1));
         Append (Result, Instead);
         C.Extra := Integer'Max (0, C.Extra + Instead'Length - (Past - At_K));
         From := Past;
      end Replace;

      --  Writes the reference of the url( at K resolved, and goes past it.
      --  Left as it is: a fragment, which names an element of the document
      --  whatever the sheet, an absolute one, one with a brace, and those
      --  past Max_Import_Bytes.
      procedure Resolve_Reference is
         First : Positive := K + 4;
      begin
         while First < Text'Last and then Is_Space (Text (First)) loop
            First := First + 1;
         end loop;
         declare
            Quoted : constant Boolean := First <= Text'Last and then Text (First) in '"' | ''';
            L      : constant Adi.CSS_Media.Literal := Literal_At (Text, (if Quoted then First else K));
            --  At the ")", or past the quote.
            Stop   : constant Positive := (if Quoted then L.Stop else Positive'Max (1, L.Stop - 1));
            Ref    : String renames
              Text ((if Quoted then First + 1 else First) .. (if Quoted then Stop - 2 else Stop - 1));
         begin
            if L.Open or else L.Kind = Adi.CSS_Media.No_Literal or else Ref'Length = 0
              or else (Quoted and then Text (Stop - 1) /= Text (First))
              or else Ref (Ref'First) = '#' or else Scheme_End (Ref) > 0
              or else (for some Ch of Ref => Ch in '{' | '}')
              or else Base'Length > Max_Import_Bytes - Integer'Min (Spent.Bytes, Max_Import_Bytes)
            then
               return;
            end if;
            Spent.Bytes := Spent.Bytes + Base'Length;
            Replace (K, Stop,
                     "url(" & '"'
                     & Percent_Encoded (Resolve (Base, Ref), Ada.Strings.Maps.To_Set ('"')) & '"');
            Append (C.Open, '(');
            C.Pending := C.Pending or else C.Depth = 0;
            K := Stop;
         end;
      end Resolve_Reference;
   begin
      while K <= Text'Last loop
         if Base /= "" and then URL_At (Text, K)
           and then (K = Text'First or else not Is_Name_Char (Text (K - 1)))
         then
            Resolve_Reference;
         end if;
         declare
            L : constant Adi.CSS_Media.Literal := Literal_At (Text, K);
         begin
            case L.Kind is
               when Adi.CSS_Media.Comment =>
                  if L.Open then
                     C.Tail := To_Unbounded_String ("*/");
                  end if;
                  K := L.Stop;

               when Adi.CSS_Media.Escape | Adi.CSS_Media.Quoted | Adi.CSS_Media.Unquoted_URL =>
                  if C.Depth = 0 then
                     C.Pending := True;
                  end if;
                  --  The braces in it, escaped or not, as escapes.
                  declare
                     J : Positive := K + (if L.Kind = Adi.CSS_Media.Escape then 0 else 1);
                  begin
                     while J < L.Stop loop
                        if Text (J) = '\' and then J < Text'Last then
                           if Text (J + 1) in '{' | '}' then
                              Replace (J, J + 2, Escaped (Text (J + 1)));
                           end if;
                           J := J + (if J + 2 <= Text'Last
                                       and then Text (J + 1 .. J + 2) = ASCII.CR & ASCII.LF
                                     then 3 else 2);
                        else
                           if Text (J) in '{' | '}' then
                              Replace (J, J + 1, Escaped (Text (J)));
                           end if;
                           J := J + 1;
                        end if;
                     end loop;
                  end;
                  if L.Open then
                     C.Tail := Null_Unbounded_String;
                     if L.In_Escape then
                        Append (C.Tail, ' ');
                     end if;
                     if L.Kind = Adi.CSS_Media.Quoted then
                        Append (C.Tail, Text (K));
                     elsif L.Kind = Adi.CSS_Media.Unquoted_URL then
                        Append (C.Tail, ')');
                     end if;
                  end if;
                  K := L.Stop;

               when Adi.CSS_Media.No_Literal =>
                  --  HTML comment marks outside every block are blank, as
                  --  CSS has them: written as spaces, which the rule
                  --  parser, reading them as a selector's, would not.
                  if C.Depth = 0 and then K + 3 <= Text'Last and then Text (K .. K + 3) = "<!--" then
                     Replace (K, K + 4, "    ");
                     K := K + 3;
                  elsif C.Depth = 0 and then K + 2 <= Text'Last and then Text (K .. K + 2) = "-->" then
                     Replace (K, K + 3, "   ");
                     K := K + 2;
                  else
                     case Text (K) is
                        when '{' =>
                           C.Depth := C.Depth + 1;
                           C.Open := Null_Unbounded_String;
                           C.Pending := False;
                           C.In_At := False;
                        when '}' =>
                           if C.Depth = 0 then
                              --  It closes nothing: as an escape, it keeps
                              --  the prelude it starts from selecting.
                              Replace (K, K + 1, Escaped ('}'));
                              C.Pending := True;
                           else
                              C.Depth := C.Depth - 1;
                              C.Open := Null_Unbounded_String;
                              C.Pending := False;
                           end if;
                        when '(' | '[' =>
                           Append (C.Open, Text (K));
                           C.Pending := C.Pending or else C.Depth = 0;
                        when ')' | ']' =>
                           if Length (C.Open) > 0
                             and then Element (C.Open, Length (C.Open))
                                      = (if Text (K) = ')' then '(' else '[')
                           then
                              Delete (C.Open, Length (C.Open), Length (C.Open));
                           end if;
                           C.Pending := C.Pending or else C.Depth = 0;
                        when ';' =>
                           if C.Depth = 0 and then C.In_At then
                              C.Pending := False;
                              C.In_At := False;
                           end if;
                        when '@' =>
                           if C.Depth = 0 and then not C.Pending then
                              C.In_At := True;
                           end if;
                           C.Pending := C.Pending or else C.Depth = 0;
                        when ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF =>
                           null;
                        when others =>
                           C.Pending := C.Pending or else C.Depth = 0;
                     end case;
                  end if;
                  K := K + 1;
            end case;
         end;
      end loop;
      Append (Result, Text (From .. Text'Last));
   end Feed;

   --  Appends what ends all the text fed left open.
   procedure Finish (C : in out Closer; Result : in out Unbounded_String) is
      Before : constant Natural := Length (Result);
   begin
      Append (Result, C.Tail);
      for K in reverse 1 .. Length (C.Open) loop
         Append (Result, (if Element (C.Open, K) = '(' then ')' else ']'));
      end loop;
      if C.Depth = 0 and then C.Pending then
         Append (Result, "{}");
      end if;
      for D in 1 .. C.Depth loop
         Append (Result, '}');
      end loop;
      C.Extra := C.Extra + (Length (Result) - Before);
   end Finish;

   ---------------------------------------------------------------------------
   --  Expansion
   ---------------------------------------------------------------------------

   --  The references of the sheets an import is inside, by depth.
   type Chain_Array is array (0 .. Max_Import_Depth) of Unbounded_String;

   --  An imported sheet's text, on the heap while its imports are followed.
   type Text_Access is access String;
   procedure Free is new Ada.Unchecked_Deallocation (String, Text_Access);

   procedure Expand_At
     (Sheet  : String;
      Depth  : Natural;
      Chain  : in out Chain_Array;
      Fetch  : not null access function (Reference, Media : String) return String;
      Spent  : in out Budget;
      Result : in out Unbounded_String;
      Extra  : out Natural);

   --  Follows the import whose prelude is Prelude, in the sheet at Depth.
   procedure Follow
     (Prelude : String;
      Depth   : Natural;
      Chain   : in out Chain_Array;
      Fetch   : not null access function (Reference, Media : String) return String;
      Spent   : in out Budget;
      Result  : in out Unbounded_String)
   is
      Valid, Supports : Boolean;
      URL, Media      : Unbounded_String;
   begin
      Read_Import (Prelude, Valid, URL, Supports, Media);
      if not Valid or else not Supports or else Depth >= Max_Import_Depth
        or else Spent.Imports >= Max_Imports
        or else not Plain_Media (To_String (Media))
      then
         return;
      end if;
      declare
         Ref : constant String := Resolve (To_String (Chain (Depth)), To_String (URL));

         --  The sheet, copied to the heap: a level of the recursion holds
         --  none of it on a stack.
         function Fetched return Text_Access is
           (new String'(Fetch (Ref, To_String (Media))));

         Text  : Text_Access;
         Extra : Natural;
      begin
         for D in 0 .. Depth loop
            if Chain (D) = Ref then
               return;
            end if;
         end loop;
         Spent.Imports := Spent.Imports + 1;
         Text := Fetched;
         if Text'Length = 0 or else Spent.Bytes >= Max_Import_Bytes
           or else Text'Length > Max_Import_Bytes - Spent.Bytes
         then
            Free (Text);
            return;
         end if;
         Spent.Bytes := Spent.Bytes + Text'Length;
         if Length (Media) > 0 then
            Append (Result, "@media ");
            Append (Result, Media);
            Append (Result, " {");
            Append (Result, ASCII.LF);
         end if;
         Chain (Depth + 1) := To_Unbounded_String (Ref);
         Expand_At (Text.all, Depth + 1, Chain, Fetch, Spent, Result, Extra);
         Free (Text);
         --  What closing added counts too.
         Spent.Bytes := Natural'Min (Natural'Last - Extra, Spent.Bytes) + Extra;
         if Length (Media) > 0 then
            Append (Result, ASCII.LF);
            Append (Result, '}');
         end if;
         Append (Result, ASCII.LF);
      exception
         when others =>
            Free (Text);
            raise;
      end;
   end Follow;

   procedure Expand_At
     (Sheet  : String;
      Depth  : Natural;
      Chain  : in out Chain_Array;
      Fetch  : not null access function (Reference, Media : String) return String;
      Spent  : in out Budget;
      Result : in out Unbounded_String;
      Extra  : out Natural)
   is
      K      : Positive := Sheet'First;
      Copied : Positive := Sheet'First;
      C      : Closer;
      Base   : constant String :=
        Percent_Encoded (To_String (Chain (Depth)),
                         Ada.Strings.Maps.To_Set ("\{}" & '"' & ASCII.LF & ASCII.CR & ASCII.FF));
   begin
      loop
         K := Skip_Blank (Sheet, K);
         exit when K > Sheet'Last or else Sheet (K) /= '@';
         declare
            Name_End : Positive := K + 1;
         begin
            while Name_End <= Sheet'Last and then Is_Name_Char (Sheet (Name_End)) loop
               Name_End := Name_End + 1;
            end loop;
            declare
               Name  : constant String := Lower (Sheet (K + 1 .. Name_End - 1));
               Block : Boolean;
               Stop  : constant Positive := Statement_End (Sheet, Name_End, Block);
            begin
               exit when Block or else Name not in "import" | "charset" | "layer";
               if Name = "import" then
                  Feed (C, Sheet (Copied .. K - 1), Base, Spent, Result);
                  Follow (Sheet (Name_End .. Stop - 1), Depth, Chain, Fetch, Spent, Result);
                  Copied := Stop + 1;
               end if;
               K := Stop + 1;
            end;
         end;
      end loop;
      if Copied <= Sheet'Last then
         Feed (C, Sheet (Copied .. Sheet'Last), Base, Spent, Result);
      end if;
      Finish (C, Result);
      Extra := C.Extra;
   end Expand_At;

   procedure Expand
     (Sheet  : String;
      Base   : String;
      Fetch  : not null access function (Reference, Media : String) return String;
      Spent  : in out Budget;
      Result : in out Ada.Strings.Unbounded.Unbounded_String)
   is
      Chain : Chain_Array;
      Extra : Natural;
   begin
      --  As its imports' references are, so a sheet named "./a.css" that
      --  imports "a.css" is a cycle.
      Chain (0) := To_Unbounded_String (if Base = "" then "" else Resolve ("./", Base));
      Expand_At (Sheet, 0, Chain, Fetch, Spent, Result, Extra);
   end Expand;

end Adi.CSS_Imports;
