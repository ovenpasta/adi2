--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package body Adi.CSS_Media is

   function Lower (S : String) return String
     renames Ada.Characters.Handling.To_Lower;

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF);

   ---------------------------------------------------------------------------
   --  Queries
   ---------------------------------------------------------------------------

   --  A length or number in CSS pixels, or dppx for a resolution; False
   --  for anything else. em and rem are of the initial 16px.
   function Number (Text : String; Value : out Float) return Boolean is
      T : constant String := Lower (Trim (Text));
      K : Natural := T'First;
   begin
      Value := 0.0;
      while K <= T'Last and then T (K) in '0' .. '9' | '.' | '-' | '+' loop
         K := K + 1;
      end loop;
      if K = T'First then
         return False;
      end if;
      declare
         Unit : constant String := Trim (T (K .. T'Last));
         N    : Float;
      begin
         --  A ratio is two numbers, a / b: 4/3/1 is invalid.
         if Ada.Strings.Fixed.Index (Unit, "/") = Unit'First then
            declare
               D : Float;
            begin
               N := Float'Value (T (T'First .. K - 1));
               if not N'Valid
                 or else Ada.Strings.Fixed.Index (Unit (Unit'First + 1 .. Unit'Last), "/") > 0
                 or else not Number (Unit (Unit'First + 1 .. Unit'Last), D)
                 or else D = 0.0
               then
                  return False;
               end if;
               declare
                  Ratio : constant Float := N / D;
               begin
                  if Ratio'Valid then
                     Value := Ratio;
                  end if;
                  return Ratio'Valid;
               end;
            end;
         end if;
         declare
            --  Float'Value wants digits on both sides of a point.
            Image : Unbounded_String := To_Unbounded_String (T (T'First .. K - 1));
         begin
            if T (T'First) = '.' then
               Insert (Image, 1, "0");
            end if;
            if T (K - 1) = '.' then
               Append (Image, '0');
            end if;
            N := Float'Value (To_String (Image));
         end;
         --  Float'Value reads too many digits as infinite.
         if not N'Valid then
            return False;
         end if;
         declare
            Scaled : Float;
         begin
            if Unit in "" | "px" | "dppx" | "x" then
               Scaled := N;
            elsif Unit in "em" | "rem" then
               Scaled := N * 16.0;
            elsif Unit = "dpi" then
               Scaled := N / 96.0;
            elsif Unit = "dpcm" then
               Scaled := N * 2.54 / 96.0;
            else
               return False;
            end if;
            if Scaled'Valid then
               Value := Scaled;
            end if;
            return Scaled'Valid;
         end;
      end;
   exception
      when Constraint_Error =>
         return False;
   end Number;

   --  What the viewport has of a feature, as a number; False for one
   --  without a number.
   function Value_Of (Name : String; View : Viewport; Value : out Float) return Boolean is
   begin
      if Name = "width" then
         Value := View.Width;
      elsif Name = "height" then
         Value := View.Height;
      elsif Name = "aspect-ratio" then
         Value := (if View.Height > 0.0 then View.Width / View.Height else 0.0);
      elsif Name in "resolution" | "-webkit-device-pixel-ratio" | "device-pixel-ratio" then
         Value := View.Ratio;
      elsif Name = "color" then
         Value := 8.0;
      elsif Name in "monochrome" | "grid" | "color-index" then
         Value := 0.0;
      else
         Value := 0.0;
         return False;
      end if;
      return True;
   end Value_Of;

   --  One "name: value", "name", or range "name op value".
   function Feature (Text : String; View : Viewport) return Boolean is
      T     : constant String := Lower (Trim (Text));
      Colon : constant Natural := Ada.Strings.Fixed.Index (T, ":");
   begin
      if Colon > 0 then
         declare
            Name  : constant String := Trim (T (T'First .. Colon - 1));
            Value : constant String := Trim (T (Colon + 1 .. T'Last));
            --  Name without its min- or max-.
            function Base_Of return String is
            begin
               if Name'Length > 4 and then Name (Name'First .. Name'First + 3) in "min-" | "max-" then
                  return Name (Name'First + 4 .. Name'Last);
               elsif Name'Length > 12
                 and then Name (Name'First .. Name'First + 11) in "-webkit-min-" | "-webkit-max-"
               then
                  return To_String (To_Unbounded_String ("-webkit-") & Name (Name'First + 12 .. Name'Last));
               end if;
               return Name;
            end Base_Of;
            Base  : constant String := Base_Of;
            Have, Want : Float;
         begin
            if Name = "orientation" then
               return (if View.Height >= View.Width then Value = "portrait" else Value = "landscape");
            elsif Name = "prefers-color-scheme" then
               return Value = "light";
            elsif Name in "prefers-reduced-motion" | "prefers-reduced-transparency"
                        | "prefers-contrast" | "prefers-reduced-data"
            then
               return Value = "no-preference";
            elsif Name = "forced-colors" then
               return Value = "none";
            elsif Name in "hover" | "any-hover" then
               return Value = "hover";
            elsif Name in "pointer" | "any-pointer" then
               return Value = "fine";
            elsif Name = "scripting" then
               return Value = "none";
            elsif Name = "display-mode" then
               return Value = "browser";
            elsif Name = "update" then
               return Value = "fast";
            elsif not Value_Of (Base, View, Have) or else not Number (Value, Want) then
               return False;
            elsif Name (Name'First .. Name'First + 2) = "min"
              or else (Name'Length > 12 and then Name (Name'First + 8 .. Name'First + 10) = "min")
            then
               return Have >= Want;
            elsif Name (Name'First .. Name'First + 2) = "max"
              or else (Name'Length > 12 and then Name (Name'First + 8 .. Name'First + 10) = "max")
            then
               return Have <= Want;
            else
               return abs (Have - Want) < 0.001;
            end if;
         end;
      end if;

      --  A range: a < name, name >= b, a <= name < b.
      for K in T'Range loop
         if T (K) in '<' | '>' | '=' then
            declare
               --  Split into up to three operands around the operators.
               Ops   : array (1 .. 2) of Unbounded_String;
               Parts : array (1 .. 3) of Unbounded_String;
               N     : Natural := 1;
               I     : Natural := T'First;
            begin
               while I <= T'Last loop
                  if T (I) in '<' | '>' | '=' then
                     if N > 2 then
                        return False;
                     end if;
                     declare
                        J : Natural := I;
                     begin
                        while J <= T'Last and then T (J) in '<' | '>' | '=' loop
                           J := J + 1;
                        end loop;
                        Ops (N) := To_Unbounded_String (T (I .. J - 1));
                        N := N + 1;
                        I := J;
                     end;
                  else
                     Append (Parts (N), T (I));
                     I := I + 1;
                  end if;
               end loop;

               declare
                  function Holds (L, Op, R : String) return Boolean is
                     A, B : Float;
                     LN : constant Boolean := Number (L, A) or else Value_Of (Trim (L), View, A);
                     RN : constant Boolean := Number (R, B) or else Value_Of (Trim (R), View, B);
                  begin
                     if not (LN and then RN) then
                        return False;
                     end if;
                     return (if Op = "<" then A < B elsif Op = "<=" then A <= B
                             elsif Op = ">" then A > B elsif Op = ">=" then A >= B
                             elsif Op = "=" then abs (A - B) < 0.001 else False);
                  end Holds;
               begin
                  if N = 2 then
                     return Holds (To_String (Parts (1)), To_String (Ops (1)), To_String (Parts (2)));
                  elsif N = 3 then
                     return Holds (To_String (Parts (1)), To_String (Ops (1)), To_String (Parts (2)))
                       and then Holds (To_String (Parts (2)), To_String (Ops (2)), To_String (Parts (3)));
                  end if;
                  return False;
               end;
            end;
         end if;
      end loop;

      --  A bare name: whether the feature is there at all.
      declare
         V : Float;
      begin
         if T in "hover" | "any-hover" | "pointer" | "any-pointer" | "orientation"
                | "prefers-color-scheme" | "update" | "display-mode"
         then
            return True;
         elsif Value_Of (T, View, V) then
            return V /= 0.0;
         end if;
         return False;
      end;
   end Feature;

   --  A condition: features in parentheses joined by "and" or "or",
   --  each possibly preceded by "not", and nested. Depth counts the
   --  conditions it is inside, itself included.
   function Condition (Text : String; View : Viewport; Depth : Positive := 1) return Boolean is
      T : constant String := Trim (Text);
      I : Natural := T'First;
      Result : Boolean := True;
      Joiner : Unbounded_String := To_Unbounded_String ("and");
      Negate : Boolean := False;

      function Word return String is
         Start : constant Natural := I;
      begin
         while I <= T'Last and then not Is_Space (T (I)) and then T (I) /= '(' loop
            I := I + 1;
         end loop;
         return Lower (T (Start .. I - 1));
      end Word;
   begin
      if T = "" or else Depth > Max_Nesting then
         return False;
      end if;
      while I <= T'Last loop
         while I <= T'Last and then Is_Space (T (I)) loop
            I := I + 1;
         end loop;
         exit when I > T'Last;
         if T (I) = '(' then
            declare
               Open  : Natural := 0;
               Start : constant Natural := I + 1;
               Value : Boolean;
            begin
               loop
                  if T (I) = '(' then
                     Open := Open + 1;
                  elsif T (I) = ')' then
                     Open := Open - 1;
                  end if;
                  exit when Open = 0 or else I = T'Last;
                  I := I + 1;
               end loop;
               if Open /= 0 then
                  return False;
               end if;
               declare
                  Inner : constant String := Trim (T (Start .. I - 1));
               begin
                  --  A nested condition starts with "(" or "not"; a
                  --  feature does not.
                  Value :=
                    (if Inner'Length > 0
                       and then (Inner (Inner'First) = '('
                                 or else (Inner'Length > 4
                                          and then Lower (Inner (Inner'First .. Inner'First + 3)) = "not "))
                     then Condition (Inner, View, Depth + 1)
                     else Feature (Inner, View));
               end;
               I := I + 1;
               if Negate then
                  Value := not Value;
                  Negate := False;
               end if;
               Result := (if Joiner = "or" then Result or else Value else Result and then Value);
            end;
         else
            declare
               W : constant String := Word;
            begin
               if W = "and" or else W = "or" then
                  Joiner := To_Unbounded_String (W);
               elsif W = "not" then
                  Negate := True;
               else
                  return False;
               end if;
            end;
         end if;
      end loop;
      return Result;
   end Condition;

   --  One query of a list: [not|only] type [and condition], or a
   --  condition alone.
   function One_Query (Text : String; View : Viewport) return Boolean is
      T : constant String := Lower (Trim (Text));
      I : Natural := T'First;

      function Next_Word return String is
      begin
         while I <= T'Last and then Is_Space (T (I)) loop
            I := I + 1;
         end loop;
         declare
            Start : constant Natural := I;
         begin
            while I <= T'Last and then not Is_Space (T (I)) and then T (I) /= '(' loop
               I := I + 1;
            end loop;
            return T (Start .. I - 1);
         end;
      end Next_Word;
   begin
      if T = "" then
         return False;
      elsif T (T'First) = '(' then
         return Condition (T, View);
      end if;

      --  "not (condition)": a negated condition without a type.
      if T'Length > 4 and then T (T'First .. T'First + 3) = "not "
        and then Trim (T (T'First + 4 .. T'Last))'Length > 0
        and then Trim (T (T'First + 4 .. T'Last)) (Trim (T (T'First + 4 .. T'Last))'First) = '('
      then
         return not Condition (T (T'First + 4 .. T'Last), View);
      end if;

      declare
         First  : constant String := Next_Word;
         Negate : constant Boolean := First = "not";
         --  The media type, after any "not" or "only".
         Holds  : Boolean :=
           (if First in "not" | "only" then Next_Word in "all" | "screen"
            else First in "all" | "screen");
         Rest   : constant String := Trim (T (I .. T'Last));
      begin
         if Rest'Length > 0 then
            if Rest'Length > 3 and then Rest (Rest'First .. Rest'First + 2) = "and" then
               Holds := Holds and then Condition (Rest (Rest'First + 3 .. Rest'Last), View);
            else
               return False;
            end if;
         end if;
         return Holds /= Negate;
      end;
   end One_Query;

   function Matches (Query : String; View : Viewport) return Boolean is
      Depth : Natural := 0;
      Start : Natural := Query'First;
   begin
      if Trim (Query) = "" then
         return True;
      end if;
      for K in Query'Range loop
         if Query (K) = '(' then
            Depth := Depth + 1;
         elsif Query (K) = ')' and then Depth > 0 then
            Depth := Depth - 1;
         elsif Query (K) = ',' and then Depth = 0 then
            if One_Query (Query (Start .. K - 1), View) then
               return True;
            end if;
            Start := K + 1;
         end if;
      end loop;
      return One_Query (Query (Start .. Query'Last), View);
   end Matches;

   ---------------------------------------------------------------------------
   --  Sheets
   ---------------------------------------------------------------------------

   function Literal_At (CSS : String; I : Positive) return Literal is
      Last : constant Natural := CSS'Last;

      function Name_Char (C : Character) return Boolean is
        (C in 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '-'
         or else Character'Pos (C) >= 128);
   begin
      if I < Last and then CSS (I .. I + 1) = "/*" then
         declare
            K : constant Natural := Ada.Strings.Fixed.Index (CSS (I + 2 .. Last), "*/");
         begin
            return (Kind      => Comment,
                    Stop      => (if K = 0 then Last + 1 else K + 2),
                    Open      => K = 0,
                    In_Escape => False);
         end;
      elsif CSS (I) in '"' | ''' then
         declare
            Quote : constant Character := CSS (I);
            K     : Positive := I + 1;
         begin
            while K <= Last and then CSS (K) not in Quote | ASCII.LF | ASCII.CR | ASCII.FF loop
               if CSS (K) /= '\' then
                  K := K + 1;
               elsif K + 2 <= Last and then CSS (K + 1 .. K + 2) = ASCII.CR & ASCII.LF then
                  K := K + 3;
               else
                  K := K + 2;
               end if;
            end loop;
            if K > Last then
               return (Quoted, Last + 1, True, K > Last + 1);
            elsif CSS (K) = Quote then
               return (Quoted, K + 1, False, False);
            else
               --  Unclosed, it ends before the line break.
               return (Quoted, K, False, False);
            end if;
         end;
      elsif CSS (I) in 'u' | 'U'
        and then I + 3 <= Last
        and then Lower (CSS (I .. I + 3)) = "url("
        and then (I = CSS'First or else not Name_Char (CSS (I - 1)))
      then
         declare
            K : Positive := I + 4;
         begin
            while K <= Last and then CSS (K) in ' ' | ASCII.HT | ASCII.LF | ASCII.CR loop
               K := K + 1;
            end loop;
            if K <= Last and then CSS (K) not in '"' | ''' | ')' then
               while K <= Last and then CSS (K) /= ')' loop
                  K := K + (if CSS (K) = '\' then 2 else 1);
               end loop;
               if K > Last then
                  return (Unquoted_URL, Last + 1, True, K > Last + 1);
               end if;
               return (Unquoted_URL, K + 1, False, False);
            end if;
         end;
      elsif CSS (I) = '\' then
         return (Escape, Positive'Min (I + 2, Last + 1), I = Last, I = Last);
      end if;
      return (No_Literal, I, False, False);
   end Literal_At;

   --  Past the literal that starts at I, or I itself.
   function Skip_Literal (CSS : String; I : Positive) return Positive is
     (Literal_At (CSS, I).Stop);

   --  The at-rule at I ("@name prelude" then "{ body }" or ";"): its
   --  name, prelude and body, and where it ends.
   procedure Read_At_Rule
     (CSS     : String;
      I       : Positive;
      Name    : out Unbounded_String;
      Prelude : out Unbounded_String;
      Body_First, Body_Last : out Natural;
      Has_Body : out Boolean;
      After   : out Positive)
   is
      K : Positive := I + 1;
   begin
      while K <= CSS'Last and then CSS (K) in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' loop
         K := K + 1;
      end loop;
      Name := To_Unbounded_String (Lower (CSS (I + 1 .. K - 1)));

      declare
         P : constant Positive := K;
      begin
         while K <= CSS'Last and then CSS (K) not in '{' | ';' loop
            declare
               L : constant Positive := Skip_Literal (CSS, K);
            begin
               K := (if L > K then L else K + 1);
            end;
         end loop;
         Prelude := To_Unbounded_String (CSS (P .. Natural'Min (K - 1, CSS'Last)));
      end;

      Has_Body := K <= CSS'Last and then CSS (K) = '{';
      Body_First := K + 1;
      Body_Last := K;
      if not Has_Body then
         After := Positive'Min (K + 1, CSS'Last + 1);
         return;
      end if;

      declare
         Depth : Natural := 1;
      begin
         K := K + 1;
         while K <= CSS'Last loop
            declare
               L : constant Positive := Skip_Literal (CSS, K);
            begin
               if L > K then
                  K := L;
               else
                  if CSS (K) = '{' then
                     Depth := Depth + 1;
                  elsif CSS (K) = '}' then
                     Depth := Depth - 1;
                     exit when Depth = 0;
                  end if;
                  K := K + 1;
               end if;
            end;
         end loop;
      end;
      Body_Last := K - 1;
      After := Positive'Min (K + 1, CSS'Last + 1);
   end Read_At_Rule;

   --  Calls Visit for every top-level at-rule of CSS, and Copy for the
   --  text between them, braces counted so an "@" inside a rule's block
   --  is left alone.
   generic
      with procedure Copy (Text : String);
      with procedure Visit
        (Name, Prelude : String; Has_Body : Boolean; Body_Text : String);
   procedure Walk (CSS : String);

   procedure Walk (CSS : String) is
      I     : Positive := CSS'First;
      Start : Positive := CSS'First;
      Depth : Natural := 0;
   begin
      while I <= CSS'Last loop
         declare
            L : constant Positive := Skip_Literal (CSS, I);
         begin
            if L > I then
               I := L;
            elsif CSS (I) = '{' then
               Depth := Depth + 1;
               I := I + 1;
            elsif CSS (I) = '}' then
               Depth := (if Depth > 0 then Depth - 1 else 0);
               I := I + 1;
            elsif CSS (I) = '@' and then Depth = 0 then
               declare
                  Name, Prelude : Unbounded_String;
                  BF, BL        : Natural;
                  Has_Body      : Boolean;
                  After         : Positive;
               begin
                  Copy (CSS (Start .. I - 1));
                  Read_At_Rule (CSS, I, Name, Prelude, BF, BL, Has_Body, After);
                  Visit (To_String (Name), To_String (Prelude), Has_Body,
                         CSS (BF .. (if Has_Body then BL else BF - 1)));
                  I := After;
                  Start := After;
               end;
            else
               I := I + 1;
            end if;
         end;
      end loop;
      if Start <= CSS'Last then
         Copy (CSS (Start .. CSS'Last));
      end if;
   end Walk;

   --  Apply for CSS inside Depth blocks.
   function Apply_Nested (CSS : String; View : Viewport; Depth : Natural) return String is
      Result : Unbounded_String;

      procedure Copy (Text : String) is
      begin
         Append (Result, Text);
      end Copy;

      procedure Visit (Name, Prelude : String; Has_Body : Boolean; Body_Text : String) is
         Inside : constant Boolean := Has_Body and then Depth < Max_Nesting;
      begin
         if Name = "media" and then Inside then
            if Matches (Prelude, View) then
               Append (Result, Apply_Nested (Body_Text, View, Depth + 1));
            end if;
         elsif Name = "layer" and then Inside then
            Append (Result, Apply_Nested (Body_Text, View, Depth + 1));
         elsif Name = "property" then
            Append (Result, "@property");
            Append (Result, Prelude);
            if Has_Body then
               Append (Result, '{');
               Append (Result, Body_Text);
               Append (Result, '}');
            else
               Append (Result, ';');
            end if;
         end if;
      end Visit;

      procedure Run is new Walk (Copy, Visit);
   begin
      Run (CSS);
      return To_String (Result);
   end Apply_Nested;

   function Apply (CSS : String; View : Viewport) return String is
     (Apply_Nested (CSS, View, 0));

   function Queries (CSS : String) return Query_List is
      Result : Query_List;

      --  Collects the queries of Text, inside Depth blocks.
      procedure Collect (Text : String; Depth : Natural);

      procedure Collect (Text : String; Depth : Natural) is
         procedure Copy (Text : String) is null;

         procedure Visit (Name, Prelude : String; Has_Body : Boolean; Body_Text : String) is
         begin
            if Has_Body and then Depth < Max_Nesting and then Name in "media" | "layer" then
               if Name = "media" then
                  Result.Items.Append (Prelude);
               end if;
               Collect (Body_Text, Depth + 1);
            end if;
         end Visit;

         procedure Run is new Walk (Copy, Visit);
      begin
         Run (Text);
      end Collect;
   begin
      Collect (CSS, 0);
      return Result;
   end Queries;

   function Answers (Q : Query_List; View : Viewport) return String is
      R : Unbounded_String;
   begin
      for Query of Q.Items loop
         Append (R, (if Matches (Query, View) then '1' else '0'));
      end loop;
      return To_String (R);
   end Answers;

end Adi.CSS_Media;
