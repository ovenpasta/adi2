--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

with Adi.CSS_Calc;
with Adi.CSS_Parser;
with Adi.CSS_Styles;
with Adi.HTML_Selectors;
with Adi.Log;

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

   --  The initial font size, which em and rem are of in a query (Media
   --  Queries 4, 1.3).
   Initial_Font_Px : constant := 16.0;

   --  What a feature's value is (Media Queries 4, 4-6): a length, a
   --  resolution, a ratio, or a plain number.
   type Value_Type is (Length_Type, Resolution_Type, Ratio_Type, Number_Type);

   function Type_Of (Name : String) return Value_Type is
     (if Name in "width" | "height" then Length_Type
      elsif Name = "resolution" then Resolution_Type
      elsif Name = "aspect-ratio" then Ratio_Type
      else Number_Type);

   --  calc(), min(), max() or clamp() of lengths in CSS pixels, or of
   --  resolutions in dppx (CSS Values 4, 10), within Depth parentheses
   --  already open. False for a ratio or a number, for a percentage,
   --  which a query has nothing to take of, for a length unit other
   --  than px, em and rem, for a dimension of the other type, for what
   --  Adi.CSS_Calc.Parse refuses, and for parentheses past Max_Nesting
   --  with Depth.
   function Math_Value
     (T : String; Kind : Value_Type; Depth : Natural; Value : out Float) return Boolean
   is
      Open, Deepest : Natural := 0;
      L     : Adi.CSS_Styles.Length_Value;
      Other : Boolean := False;

      --  A resolution comes back in px, its amount in dppx.
      function Leaf (Part : Adi.CSS_Styles.Length_Value) return Float is
      begin
         case Part.Unit is
            when Adi.CSS_Styles.Px =>
               return Part.Amount;
            when Adi.CSS_Styles.Em | Adi.CSS_Styles.Root_Em =>
               return Part.Amount * Initial_Font_Px;
            when others =>
               Other := True;
               return 0.0;
         end case;
      end Leaf;
   begin
      Value := 0.0;
      if Kind not in Length_Type | Resolution_Type then
         return False;
      end if;
      for C of T loop
         if C = '(' then
            Open := Open + 1;
            Deepest := Natural'Max (Deepest, Open);
         elsif C = ')' and then Open > 0 then
            Open := Open - 1;
         end if;
      end loop;
      if Depth + Deepest > Max_Nesting
        or else not Adi.CSS_Calc.Parse
                      (T, L, (if Kind = Length_Type then Adi.CSS_Calc.Lengths
                              else Adi.CSS_Calc.Resolutions))
        or else Adi.CSS_Calc.Has_Percent (L)
      then
         return False;
      end if;
      declare
         Result : constant Float := Adi.CSS_Calc.Evaluate (L, Leaf'Access);
      begin
         if Other or else not Result'Valid then
            return False;
         end if;
         Value := Result;
         return True;
      end;
   end Math_Value;

   --  A value of type Kind, as a number: a length in CSS pixels (px, em
   --  and rem, of the initial font size; 0 without a unit), a resolution
   --  in dppx (dppx, x, dpi, dpcm; infinite), a ratio a / b or a single
   --  number, each number not negative, or a number. Numbers are CSS
   --  numbers (Adi.CSS_Parser.Parse_Number), exponents and all; a
   --  negative length or resolution is valid and compares as it is
   --  (Media Queries 4, 2.4.3). False for anything else, a unit of the
   --  other type among it. Depth is the parentheses open around it,
   --  which a math function's own count against Max_Nesting with.
   function Number
     (Text : String; Kind : Value_Type; Value : out Float; Depth : Natural := 0) return Boolean
   is
      T : constant String := Lower (Trim (Text));
      N : Float;

      --  T is a number then Suffix, at Scale to the type's unit.
      function Unit (Suffix : String; Scale : Float) return Boolean is
      begin
         if T'Length > Suffix'Length
           and then T (T'Last - Suffix'Length + 1 .. T'Last) = Suffix
           and then not Is_Space (T (T'Last - Suffix'Length))
           and then Adi.CSS_Parser.Parse_Number (T (T'First .. T'Last - Suffix'Length), N)
           and then Float'(N * Scale)'Valid
         then
            Value := N * Scale;
            return True;
         end if;
         return False;
      end Unit;
   begin
      Value := 0.0;
      if Adi.CSS_Calc.Is_Math_Function (T) then
         return Math_Value (T, Kind, Depth, Value);
      end if;
      case Kind is
         when Length_Type =>
            if Adi.CSS_Parser.Parse_Number (T, N) then
               return N = 0.0;
            end if;
            return Unit ("px", 1.0) or else Unit ("rem", Initial_Font_Px)
              or else Unit ("em", Initial_Font_Px);
         when Resolution_Type =>
            if T = "infinite" then
               Value := Float'Last;
               return True;
            end if;
            return Unit ("dppx", 1.0) or else Unit ("x", 1.0)
              or else Unit ("dpi", 1.0 / 96.0) or else Unit ("dpcm", 2.54 / 96.0);
         when Number_Type =>
            if Adi.CSS_Parser.Parse_Number (T, N) then
               Value := N;
               return True;
            end if;
            return False;
         when Ratio_Type =>
            declare
               Slash : constant Natural := Ada.Strings.Fixed.Index (T, "/");
               D     : Float := 1.0;
            begin
               if Slash = 0 then
                  if not Adi.CSS_Parser.Parse_Number (T, N) then
                     return False;
                  end if;
               elsif not Adi.CSS_Parser.Parse_Number (T (T'First .. Slash - 1), N)
                 or else not Adi.CSS_Parser.Parse_Number (T (Slash + 1 .. T'Last), D)
                 or else D = 0.0
               then
                  return False;
               end if;
               if N < 0.0 or else D < 0.0 or else not Float'(N / D)'Valid then
                  return False;
               end if;
               Value := N / D;
               return True;
            end;
      end case;
   exception
      when Constraint_Error =>
         Value := 0.0;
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

   --  One "name: value", "name", or range "name op value", inside Depth
   --  parentheses.
   function Feature (Text : String; View : Viewport; Depth : Natural) return Boolean is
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
            elsif not Value_Of (Base, View, Have)
              or else not Number (Value, Type_Of (Base), Want, Depth)
            then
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
               Probe : Float;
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
                  --  The feature: the middle of three operands, or one of
                  --  two; the others are values of its type.
                  Name : constant String :=
                    (if N = 3 then Trim (To_String (Parts (2)))
                     elsif N = 2 and then Value_Of (Trim (To_String (Parts (1))), View, Probe)
                     then Trim (To_String (Parts (1)))
                     else Trim (To_String (Parts (2))));

                  function Operand (Text : String; Value : out Float) return Boolean is
                    (if Trim (Text) = Name then Value_Of (Name, View, Value)
                     else Number (Text, Type_Of (Name), Value, Depth));

                  function Holds (L, Op, R : String) return Boolean is
                     A, B : Float;
                     LN : constant Boolean := Operand (L, A);
                     RN : constant Boolean := Operand (R, B);
                  begin
                     --  One side is the feature, and only one.
                     if not (LN and then RN) or else (Trim (L) = Name) = (Trim (R) = Name) then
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
                     else Feature (Inner, View, Depth));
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

   function Sized_Query (Query : String) return Boolean is
      L : constant String := Ada.Characters.Handling.To_Lower (Query);
   begin
      return Ada.Strings.Fixed.Index (L, "width") > 0
        or else Ada.Strings.Fixed.Index (L, "height") > 0
        or else Ada.Strings.Fixed.Index (L, "aspect") > 0
        or else Ada.Strings.Fixed.Index (L, "orientation") > 0;
   end Sized_Query;

   ---------------------------------------------------------------------------
   --  Supports conditions
   ---------------------------------------------------------------------------

   --  Where a condition is read, and whether it went past Max_Nesting,
   --  which fails it whole.
   type Cursor is record
      I       : Positive;
      Gave_Up : Boolean := False;
   end record;

   --  Past blanks and comments from C.I.
   procedure Skip_Blank (T : String; C : in out Cursor) is
   begin
      while C.I <= T'Last loop
         if Is_Space (T (C.I)) then
            C.I := C.I + 1;
         elsif T (C.I) = '/' and then Literal_At (T, C.I).Kind = Comment then
            C.I := Literal_At (T, C.I).Stop;
         else
            exit;
         end if;
      end loop;
   end Skip_Blank;

   function Is_Name_Char (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_'
      or else Character'Pos (C) >= 128);

   --  T without the blanks either side.
   function Trim_Blank (T : String) return String is
      F : Positive := T'First;
      L : Natural := T'Last;
   begin
      while F <= L and then Is_Space (T (F)) loop
         F := F + 1;
      end loop;
      while L >= F and then Is_Space (T (L)) loop
         L := L - 1;
      end loop;
      return T (F .. L);
   end Trim_Blank;

   --  Past the name starting at I, or I itself.
   function Name_End (T : String; I : Positive) return Positive is
      K : Positive := I;
   begin
      while K <= T'Last and then Is_Name_Char (T (K)) loop
         K := K + 1;
      end loop;
      return K;
   end Name_End;

   --  The keyword Word at I, case aside, a blank or a comment after it.
   function Keyword_At (T : String; I : Positive; Word : String) return Boolean is
     (I + Word'Length <= T'Last
      and then Lower (T (I .. I + Word'Length - 1)) = Word
      and then (Is_Space (T (I + Word'Length))
                or else (T (I + Word'Length) = '/'
                         and then Literal_At (T, I + Word'Length).Kind = Comment)));

   --  The parenthesis closing the one opened before I, literals read
   --  whole; the end of T + 1 when none does.
   function Close_Of (T : String; I : Positive) return Positive is
      K     : Positive := I;
      Depth : Natural := 1;
   begin
      while K <= T'Last loop
         declare
            L : constant Literal := Literal_At (T, K);
         begin
            if L.Kind /= No_Literal then
               K := L.Stop;
            else
               if T (K) = '(' then
                  Depth := Depth + 1;
               elsif T (K) = ')' then
                  Depth := Depth - 1;
                  if Depth = 0 then
                     return K;
                  end if;
               end if;
               K := K + 1;
            end if;
         end;
      end loop;
      return T'Last + 1;
   end Close_Of;

   --  T with each comment a space, as the rule parser reads a value.
   function Without_Comments (T : String) return String is
      R : Unbounded_String;
      K : Positive := T'First;
   begin
      while K <= T'Last loop
         declare
            L : constant Literal := Literal_At (T, K);
         begin
            if L.Kind = Comment then
               Append (R, ' ');
            elsif L.Kind = No_Literal then
               Append (R, T (K));
            else
               Append (R, T (K .. L.Stop - 1));
            end if;
            K := (if L.Kind = No_Literal then K + 1 else L.Stop);
         end;
      end loop;
      return To_String (R);
   end Without_Comments;

   --  Whether T holds a comma outside parentheses, brackets and
   --  literals: a selector list rather than one selector.
   function Has_Top_Comma (T : String) return Boolean is
      K     : Positive := T'First;
      Depth : Natural := 0;
   begin
      while K <= T'Last loop
         declare
            L : constant Literal := Literal_At (T, K);
         begin
            if L.Kind /= No_Literal then
               K := L.Stop;
            else
               case T (K) is
                  when '(' | '[' =>
                     Depth := Depth + 1;
                  when ')' | ']' =>
                     Depth := (if Depth > 0 then Depth - 1 else 0);
                  when ',' =>
                     if Depth = 0 then
                        return True;
                     end if;
                  when others =>
                     null;
               end case;
               K := K + 1;
            end if;
         end;
      end loop;
      return False;
   end Has_Top_Comma;

   --  Name: Value as a document's rule keeps it, a trailing !important
   --  aside.
   function Plain_Holds (Name, Value : String) return Boolean;

   function Declaration_Holds (Name, Value : String) return Boolean is
     (if Ada.Strings.Fixed.Index (Value, "/*") = 0 then Plain_Holds (Name, Value)
      else Plain_Holds (Name, Without_Comments (Value)));

   --  Value without comments.
   function Plain_Holds (Name, Value : String) return Boolean is
      V    : constant String := Trim_Blank (Value);
      Last : Natural := V'Last;
   begin
      if Last - V'First + 1 >= 9 and then Lower (V (Last - 8 .. Last)) = "important" then
         Last := Last - 9;
         while Last >= V'First and then Is_Space (V (Last)) loop
            Last := Last - 1;
         end loop;
         if Last >= V'First and then V (Last) = '!' then
            Last := Last - 1;
         else
            Last := V'Last;
         end if;
      end if;
      return Adi.CSS_Parser.Accepts (Name, V (V'First .. Last));
   end Plain_Holds;

   function Read_In_Parens
     (T : String; C : in out Cursor; Depth : Natural; Holds : out Boolean) return Boolean;

   --  A condition from C.I, to the end or to a ")" it does not open:
   --  False where it leaves the grammar. Depth counts the parentheses
   --  it is inside.
   function Read_Condition
     (T : String; C : in out Cursor; Depth : Natural; Holds : out Boolean) return Boolean
   is
      --  'a' for and, 'o' for or, ' ' before either.
      Joiner : Character := ' ';
      Value  : Boolean;
   begin
      Holds := False;
      Skip_Blank (T, C);
      if C.I <= T'Last and then Keyword_At (T, C.I, "not") then
         C.I := C.I + 3;
         if not Read_In_Parens (T, C, Depth, Value) then
            return False;
         end if;
         Holds := not Value;
         return True;
      end if;
      if not Read_In_Parens (T, C, Depth, Holds) then
         return False;
      end if;
      loop
         Skip_Blank (T, C);
         exit when C.I > T'Last or else T (C.I) = ')';
         declare
            J : constant Character :=
              (if Keyword_At (T, C.I, "and") then 'a'
               elsif Keyword_At (T, C.I, "or") then 'o'
               else ' ');
         begin
            if J = ' ' or else (Joiner /= ' ' and then J /= Joiner) then
               return False;
            end if;
            Joiner := J;
            C.I := C.I + (if J = 'a' then 3 else 2);
         end;
         if not Read_In_Parens (T, C, Depth, Value) then
            return False;
         end if;
         Holds := (if Joiner = 'a' then Holds and then Value else Holds or else Value);
      end loop;
      return True;
   end Read_Condition;

   --  One operand from C.I: a condition or a declaration in parentheses,
   --  a function, or other text in parentheses.
   function Read_In_Parens
     (T : String; C : in out Cursor; Depth : Natural; Holds : out Boolean) return Boolean
   is
   begin
      Holds := False;
      Skip_Blank (T, C);
      if C.I > T'Last then
         return False;
      end if;

      if T (C.I) = '(' then
         if Depth >= Max_Nesting then
            C.Gave_Up := True;
            return False;
         end if;
         declare
            Open  : constant Positive := C.I + 1;
            Inner : Cursor := (I => Open, Gave_Up => False);
            Name_Stop : Positive;
         begin
            Skip_Blank (T, Inner);
            Name_Stop := Name_End (T, Inner.I);
            if Inner.I <= T'Last
              and then (T (Inner.I) = '('
                        or else Keyword_At (T, Inner.I, "not")
                        or else (Name_Stop > Inner.I and then Name_Stop <= T'Last
                                 and then T (Name_Stop) = '('))
            then
               --  A condition in parentheses; one outside the grammar
               --  is other text, which does not hold.
               if Read_Condition (T, Inner, Depth + 1, Holds) then
                  Skip_Blank (T, Inner);
                  if Inner.I > T'Last or else T (Inner.I) = ')' then
                     C.I := Inner.I + 1;
                     return True;
                  end if;
               end if;
               if Inner.Gave_Up then
                  C.Gave_Up := True;
                  return False;
               end if;
               Holds := False;
               C.I := Close_Of (T, Open) + 1;
               return True;
            end if;

            --  A declaration: a name, then a colon.
            declare
               Close : constant Positive := Close_Of (T, Open);
               K     : Cursor := (I => Name_Stop, Gave_Up => False);
            begin
               C.I := Close + 1;
               if Name_Stop > Inner.I then
                  Skip_Blank (T, K);
                  if K.I < Close and then T (K.I) = ':' then
                     Holds := Declaration_Holds
                       (T (Inner.I .. Name_Stop - 1), T (K.I + 1 .. Close - 1));
                  end if;
               end if;
            end;
            return True;
         end;
      end if;

      --  A function: selector() holds when its argument, one complex
      --  selector, parses.
      declare
         Name_Stop : constant Positive := Name_End (T, C.I);
      begin
         if Name_Stop = C.I or else Name_Stop > T'Last or else T (Name_Stop) /= '(' then
            return False;
         end if;
         declare
            Close  : constant Positive := Close_Of (T, Name_Stop + 1);
            Unused : Adi.HTML_Selectors.Selector;
         begin
            if Lower (T (C.I .. Name_Stop - 1)) = "selector" then
               Holds := not Has_Top_Comma (T (Name_Stop + 1 .. Close - 1))
                 and then Adi.HTML_Selectors.Parse (Trim_Blank (T (Name_Stop + 1 .. Close - 1)), Unused);
            end if;
            C.I := Close + 1;
            return True;
         end;
      end;
   end Read_In_Parens;

   function Supports
     (Condition : String; Declaration_Alone : Boolean := False) return Boolean
   is
      C     : Cursor := (I => Condition'First, Gave_Up => False);
      Holds : Boolean;
   begin
      if Read_Condition (Condition, C, 0, Holds) then
         Skip_Blank (Condition, C);
         if C.I > Condition'Last then
            return Holds;
         end if;
      end if;
      if Declaration_Alone and then not C.Gave_Up then
         declare
            K : Cursor := (I => Condition'First, Gave_Up => False);
            Name_Stop : Positive;
         begin
            Skip_Blank (Condition, K);
            Name_Stop := Name_End (Condition, K.I);
            if Name_Stop > K.I then
               declare
                  Colon : Cursor := (I => Name_Stop, Gave_Up => False);
               begin
                  Skip_Blank (Condition, Colon);
                  if Colon.I <= Condition'Last and then Condition (Colon.I) = ':' then
                     return Declaration_Holds
                       (Condition (K.I .. Name_Stop - 1),
                        Condition (Colon.I + 1 .. Condition'Last));
                  end if;
               end;
            end if;
         end;
      end if;
      return False;
   end Supports;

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
   --  name, prelude and body, and where it ends. Nested in a rule's
   --  block, a statement also ends before the "}" closing the block
   --  (CSS Syntax 3 5.4.2).
   procedure Read_At_Rule
     (CSS     : String;
      I       : Positive;
      Nested  : Boolean;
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
         while K <= CSS'Last and then CSS (K) not in '{' | ';'
           and then not (Nested and then CSS (K) = '}')
         loop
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
         After := (if K <= CSS'Last and then CSS (K) = '}' then K
                   else Positive'Min (K + 1, CSS'Last + 1));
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

   --  Calls Visit for every at-rule of CSS, and Copy for the text
   --  between them. Nested says the at-rule is inside a style rule's
   --  block (CSS Nesting 1 3.2): CSS is a block's content when In_Rule,
   --  and a "{" opens one.
   generic
      with procedure Copy (Text : String);
      with procedure Visit
        (Name, Prelude : String;
         Has_Body      : Boolean;
         Body_Text     : String;
         Nested        : Boolean);
   procedure Walk (CSS : String; In_Rule : Boolean);

   procedure Walk (CSS : String; In_Rule : Boolean) is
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
            elsif CSS (I) = '@' then
               declare
                  Nested        : constant Boolean := In_Rule or else Depth > 0;
                  Name, Prelude : Unbounded_String;
                  BF, BL        : Natural;
                  Has_Body      : Boolean;
                  After         : Positive;
               begin
                  Copy (CSS (Start .. I - 1));
                  Read_At_Rule (CSS, I, Nested, Name, Prelude, BF, BL, Has_Body, After);
                  Visit (To_String (Name), To_String (Prelude), Has_Body,
                         CSS (BF .. (if Has_Body then BL else BF - 1)), Nested);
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

   --  Apply for CSS inside Depth blocks, a style rule's block's content
   --  when In_Rule.
   function Apply_Nested
     (CSS     : String;
      View    : Viewport;
      Depth   : Natural;
      In_Rule : Boolean) return String
   is
      Result : Unbounded_String;

      procedure Copy (Text : String) is
      begin
         Append (Result, Text);
      end Copy;

      --  A block whose condition holds gives up its content; nested in
      --  a rule, as declarations and rules of that rule, ";" either side
      --  keeping them apart from the rule's own.
      procedure Give_Up (Body_Text : String; Nested : Boolean) is
      begin
         if Nested then
            Append (Result, ';');
         end if;
         Append (Result, Apply_Nested (Body_Text, View, Depth + 1, Nested));
         if Nested then
            Append (Result, ';');
         end if;
      end Give_Up;

      procedure Visit
        (Name, Prelude : String;
         Has_Body      : Boolean;
         Body_Text     : String;
         Nested        : Boolean)
      is
         Inside : constant Boolean := Has_Body and then Depth < Max_Nesting;
      begin
         if Name = "media" and then Inside then
            if Matches (Prelude, View) then
               Give_Up (Body_Text, Nested);
            end if;
         elsif Name = "supports" and then Inside then
            if Supports (Prelude) then
               Give_Up (Body_Text, Nested);
            end if;
         elsif Name = "layer" and then Inside then
            Give_Up (Body_Text, Nested);
         elsif Name = "property" and then not Nested then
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
      Run (CSS, In_Rule);
      return To_String (Result);
   end Apply_Nested;

   function Apply (CSS : String; View : Viewport) return String is
     (Apply_Nested (CSS, View, 0, In_Rule => False));

   function Apply_To_Widgets (CSS : String; View : Viewport) return String is
      Result : Unbounded_String;

      --  Built on the heap: a name may be as long as its sheet.
      procedure Report (What : String) is
         Message : Unbounded_String := To_Unbounded_String ("css: ");
      begin
         Append (Message, What);
         Append (Message, " inside @media is outside a widget stylesheet's"
                          & " grammar; it is dropped");
         Adi.Log.Warning (To_String (Message));
      end Report;

      procedure Copy (Text : String) is
      begin
         Append (Result, Text);
      end Copy;

      --  Rules of a block that holds, any :root left out.
      procedure Copy_Rules (Text : String) is
         I : Positive := Text'First;
         K : Positive;
      begin
         while I <= Text'Last loop
            K := Skip_Literal (Text, I);
            if K = I
              and then I + 4 <= Text'Last
              and then Text (I .. I + 4) = ":root"
            then
               Report (":root");
               K := Natural'Max
                 (I + 4, Ada.Strings.Fixed.Index (Text (I .. Text'Last), "}"));
               I := K + 1;
            else
               K := Positive'Max (K, I + 1);
               Append (Result, Text (I .. K - 1));
               I := K;
            end if;
         end loop;
      end Copy_Rules;

      procedure Refuse
        (Name, Prelude : String;
         Has_Body      : Boolean;
         Body_Text     : String;
         Nested        : Boolean)
      is
         pragma Unreferenced (Prelude, Has_Body, Body_Text, Nested);
         At_Name : Unbounded_String := To_Unbounded_String ("@");
      begin
         Append (At_Name, Name);
         Report (To_String (At_Name));
      end Refuse;

      procedure Take_Rules is new Walk (Copy_Rules, Refuse);

      procedure Visit
        (Name, Prelude : String;
         Has_Body      : Boolean;
         Body_Text     : String;
         Nested        : Boolean) is
      begin
         if Name = "media" and then Has_Body and then not Nested then
            if Matches (Prelude, View) then
               Take_Rules (Body_Text, In_Rule => False);
            end if;
         else
            Append (Result, '@');
            Append (Result, Name);
            Append (Result, Prelude);
            if Has_Body then
               Append (Result, '{');
               Append (Result, Body_Text);
               Append (Result, '}');
            elsif not Nested then
               Append (Result, ';');
            end if;
         end if;
      end Visit;

      procedure Run is new Walk (Copy, Visit);
   begin
      Run (CSS, In_Rule => False);
      return To_String (Result);
   end Apply_To_Widgets;

   function Queries (CSS : String) return Query_List is
      Result : Query_List;

      --  Collects the queries of Text, inside Depth blocks, a style
      --  rule's block's content when In_Rule.
      procedure Collect (Text : String; Depth : Natural; In_Rule : Boolean);

      procedure Collect (Text : String; Depth : Natural; In_Rule : Boolean) is
         procedure Copy (Text : String) is null;

         procedure Visit
           (Name, Prelude : String;
            Has_Body      : Boolean;
            Body_Text     : String;
            Nested        : Boolean) is
         begin
            if Has_Body and then Depth < Max_Nesting and then Name in "media" | "layer" | "supports" then
               if Name = "media" then
                  Result.Items.Append (Prelude);
               end if;
               Collect (Body_Text, Depth + 1, Nested);
            end if;
         end Visit;

         procedure Run is new Walk (Copy, Visit);
      begin
         Run (Text, In_Rule);
      end Collect;
   begin
      Collect (CSS, 0, In_Rule => False);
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

   function Sized (Q : Query_List) return Boolean is
     (for some Query of Q.Items => Sized_Query (Query));

end Adi.CSS_Media;
