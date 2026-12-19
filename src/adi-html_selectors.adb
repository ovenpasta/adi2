--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Hashed_Sets;
with Ada.Strings.Fixed;
with Ada.Unchecked_Deallocation;

package body Adi.HTML_Selectors is

   function Lower (S : String) return String
     renames Ada.Characters.Handling.To_Lower;

   function Is_Space (C : Character) return Boolean is
     (C = ' ' or else C = ASCII.HT or else C = ASCII.LF
      or else C = ASCII.CR or else C = ASCII.FF);

   function Is_Name_Char (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_'
      or else Character'Pos (C) >= 128);

   -----------
   -- Parse --
   -----------

   function Parse (Text : String; Result : out Selector) return Boolean is
      I     : Natural := Text'First;
      --  The last character the sequence being read may use.
      Limit : Natural := Text'Last;

      function At_End return Boolean is (I > Limit);

      --  The pseudo-element read, which ends the selector.
      Element : Pseudo_Element := No_Pseudo;

      function Skip_Spaces return Boolean is
         Start : constant Natural := I;
      begin
         while not At_End and then Is_Space (Text (I)) loop
            I := I + 1;
         end loop;
         return I > Start;
      end Skip_Spaces;

      function Is_Hex (C : Character) return Boolean is
        (C in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F');

      --  A code point as UTF-8.
      function UTF8 (Code : Natural) return String is
         function B (V : Natural) return Character is (Character'Val (V));
      begin
         if Code < 16#80# then
            return [B (Code)];
         elsif Code < 16#800# then
            return [B (16#C0# + Code / 64), B (16#80# + Code mod 64)];
         elsif Code < 16#10000# then
            return [B (16#E0# + Code / 4096), B (16#80# + (Code / 64) mod 64),
                    B (16#80# + Code mod 64)];
         elsif Code <= 16#10FFFF# then
            return [B (16#F0# + Code / 262144), B (16#80# + (Code / 4096) mod 64),
                    B (16#80# + (Code / 64) mod 64), B (16#80# + Code mod 64)];
         end if;
         return UTF8 (16#FFFD#);
      end UTF8;

      --  The escape whose backslash is just before I, decoded into Into:
      --  \: a colon, \31 a 1.
      procedure Read_Escape (Into : in out Unbounded_String) is
      begin
         if Is_Hex (Text (I)) then
            declare
               Code  : Natural := 0;
               Count : Natural := 0;
            begin
               while not At_End and then Count < 6 and then Is_Hex (Text (I)) loop
                  Code := Code * 16 + Natural'Value ("16#" & Text (I) & "#");
                  I := I + 1;
                  Count := Count + 1;
               end loop;
               if not At_End and then Is_Space (Text (I)) then
                  I := I + 1;
               end if;
               Append (Into, UTF8 (if Code = 0 then 16#FFFD# else Code));
            end;
         else
            Append (Into, Text (I));
            I := I + 1;
         end if;
      end Read_Escape;

      --  A name, its CSS escapes decoded.
      function Read_Name return String is
         Name : Unbounded_String;
      begin
         while not At_End loop
            if Is_Name_Char (Text (I)) then
               Append (Name, Text (I));
               I := I + 1;
            elsif Text (I) = '\' and then I < Limit then
               I := I + 1;
               Read_Escape (Name);
            else
               exit;
            end if;
         end loop;
         return To_String (Name);
      end Read_Name;

      function Parse_Sequence (R : out Compound_Range; Relative : Boolean := False) return Boolean;

      function Read_Attribute (Into : in out Compound) return Boolean is
         Test : Attribute_Test;
      begin
         I := I + 1;
         if Skip_Spaces then
            null;
         end if;
         declare
            Name : constant String := Read_Name;
         begin
            if Name = "" then
               return False;
            end if;
            Test.Name := To_Unbounded_String (Lower (Name));
         end;
         if Skip_Spaces then
            null;
         end if;
         if At_End then
            return False;
         end if;

         if Text (I) in '~' | '|' | '^' | '$' | '*'
           and then I < Text'Last and then Text (I + 1) = '='
         then
            Test.Operator :=
              (case Text (I) is
                  when '~' => Word, when '|' => Dash, when '^' => Prefix,
                  when '$' => Suffix, when others => Contains);
            I := I + 1;
         end if;
         if Text (I) = '=' then
            I := I + 1;
            if Skip_Spaces then
               null;
            end if;
            if At_End then
               return False;
            end if;
            Test.Has_Value := True;
            if Text (I) in '"' | ''' then
               --  A string, its escapes decoded; a backslash before a
               --  line break is no character.
               declare
                  Quote : constant Character := Text (I);
                  Value : Unbounded_String;
               begin
                  I := I + 1;
                  while not At_End and then Text (I) /= Quote loop
                     if Text (I) = '\' and then I < Limit then
                        I := I + 1;
                        if Text (I) in ASCII.LF | ASCII.FF then
                           I := I + 1;
                        elsif Text (I) = ASCII.CR then
                           I := I + 1;
                           if not At_End and then Text (I) = ASCII.LF then
                              I := I + 1;
                           end if;
                        else
                           Read_Escape (Value);
                        end if;
                     else
                        Append (Value, Text (I));
                        I := I + 1;
                     end if;
                  end loop;
                  if At_End then
                     return False;
                  end if;
                  Test.Value := Value;
                  I := I + 1;
               end;
            else
               declare
                  Value : constant String := Read_Name;
               begin
                  if Value = "" then
                     return False;
                  end if;
                  Test.Value := To_Unbounded_String (Value);
               end;
            end if;
            if Skip_Spaces then
               null;
            end if;
         end if;

         if At_End or else Text (I) /= ']' then
            return False;
         end if;
         I := I + 1;
         Into.Attributes.Append (Test);
         return True;
      end Read_Attribute;

      --  Inside a :has(), which may hold no other.
      In_Has : Boolean := False;

      --  The functions open around I, and whether one went past
      --  Max_Nesting, which refuses the whole selector.
      Nesting  : Natural := 0;
      Too_Deep : Boolean := False;

      --  :is(...), :where(...), :not(...) or :has(...): the selectors
      --  between the parentheses, each parsed into Result.Parts. :is and
      --  :where pass over one they cannot read, as CSS has it; :not and
      --  :has cannot.
      function Read_Arguments (Kind : Function_Kind; Into : in out Compound) return Boolean is
         Open  : constant Positive := I;
         Close : Natural := 0;
         Depth : Natural := 0;
         Quote : Character := ' ';
         F     : Selector_Function := (Kind => Kind, First_Alt => 0, Last_Alt => 0);
         Saved : constant Natural := Limit;
      begin
         declare
            K : Natural := Open;
         begin
            while K <= Limit loop
               if Text (K) = '\' then
                  --  An escaped character is part of a name.
                  K := K + 1;
               elsif Quote /= ' ' then
                  if Text (K) = Quote then
                     Quote := ' ';
                  end if;
               elsif Text (K) = '"' or else Text (K) = ''' then
                  Quote := Text (K);
               elsif Text (K) = '(' or else Text (K) = '[' then
                  Depth := Depth + 1;
               elsif Text (K) = ')' or else Text (K) = ']' then
                  Depth := Depth - 1;
                  if Depth = 0 then
                     Close := K;
                     exit;
                  end if;
               end if;
               K := K + 1;
            end loop;
         end;
         if Close = 0 then
            return False;
         end if;

         declare
            --  Gathered here and filed together once read: a function
            --  nested in one of them files its own alternatives first.
            Mine  : Range_Vectors.Vector;
            Start : Positive := Open + 1;
            D     : Natural := 0;
            Q     : Character := ' ';
            Escaped : Boolean := False;
         begin
            for K in Open + 1 .. Close loop
               declare
                  C : constant Character := Text (K);
               begin
                  if Escaped then
                     Escaped := False;
                  elsif C = '\' then
                     Escaped := True;
                  elsif Q /= ' ' then
                     if C = Q then
                        Q := ' ';
                     end if;
                  elsif C = '"' or else C = ''' then
                     Q := C;
                  elsif C = '(' or else C = '[' then
                     D := D + 1;
                  elsif (C = ')' or else C = ']') and then D > 0 then
                     D := D - 1;
                  elsif (C = ',' and then D = 0) or else K = Close then
                     declare
                        R : Compound_Range;
                     begin
                        I := Start;
                        Limit := K - 1;
                        if Skip_Spaces then
                           null;
                        end if;
                        if not At_End and then Parse_Sequence (R, Relative => Kind = Has_Any) then
                           Mine.Append (R);
                        elsif Too_Deep or else Kind in Not_Any | Has_Any then
                           Limit := Saved;
                           return False;
                        end if;
                     end;
                     Start := K + 1;
                  end if;
               end;
            end loop;
            F.First_Alt := Natural (Result.Alts.Length) + 1;
            Result.Alts.Append (Mine);
            F.Last_Alt := Natural (Result.Alts.Length);
         end;
         Limit := Saved;
         I := Close + 1;
         if F.Last_Alt < F.First_Alt and then Kind in Not_Any | Has_Any then
            return False;
         end if;
         Into.Functions.Append (F);
         return True;
      end Read_Arguments;

      function Read_Function (Kind : Function_Kind; Into : in out Compound) return Boolean is
      begin
         if Nesting = Max_Nesting then
            Too_Deep := True;
            return False;
         end if;
         Nesting := Nesting + 1;
         return OK : constant Boolean := Read_Arguments (Kind, Into) do
            Nesting := Nesting - 1;
         end return;
      end Read_Function;

      --  The argument of an :nth-* pseudo-class: An+B, odd or even, at I's
      --  opening parenthesis.
      function Read_Nth (Name : String; Into : in out Compound) return Boolean is
         Close : constant Natural := Ada.Strings.Fixed.Index (Text (I .. Limit), ")");
         Test  : Nth_Test :=
           (From_End => Name in "nth-last-child" | "nth-last-of-type",
            Of_Type  => Name in "nth-of-type" | "nth-last-of-type",
            A | B    => 0);
      begin
         if Close = 0 then
            return False;
         end if;
         declare
            Raw : constant String := Lower (Text (I + 1 .. Close - 1));
            Arg : String (1 .. Raw'Length);
            Len : Natural := 0;
         begin
            for C of Raw loop
               if not Is_Space (C) then
                  Len := Len + 1;
                  Arg (Len) := C;
               end if;
            end loop;
            if Len = 0 then
               return False;
            end if;
            declare
               V : constant String := Arg (1 .. Len);
               N : constant Natural := Ada.Strings.Fixed.Index (V, "n");

               function Number (S : String; Default : Integer) return Integer is
                 (if S = "" or else S = "+" then Default
                  elsif S = "-" then -Default
                  else Integer'Value (S));
            begin
               if V = "odd" then
                  Test.A := 2;
                  Test.B := 1;
               elsif V = "even" then
                  Test.A := 2;
                  Test.B := 0;
               elsif N = 0 then
                  Test.B := Integer'Value (V);
               else
                  Test.A := Number (V (V'First .. N - 1), 1);
                  Test.B := Number (V (N + 1 .. V'Last), 0);
                  --  "n-1" leaves "-1", "n+1" "+1": a sign is required.
                  if N < V'Last and then V (N + 1) not in '+' | '-' then
                     return False;
                  end if;
               end if;
            exception
               when Constraint_Error =>
                  return False;
            end;
         end;
         Into.Nths.Append (Test);
         I := Close + 1;
         return True;
      end Read_Nth;

      function Read_Pseudo (Into : in out Compound) return Boolean is
         Double : Boolean := False;
      begin
         I := I + 1;
         if not At_End and then Text (I) = ':' then
            Double := True;
            I := I + 1;
         end if;
         if At_End then
            return False;
         end if;
         declare
            Name : constant String := Lower (Read_Name);
         begin
            --  A pseudo-element, outside any function: the last thing
            --  the selector holds.
            if Name in "before" | "after" then
               if Limit /= Text'Last or else (not At_End and then Text (I) = '(') then
                  return False;
               end if;
               Element := (if Name = "before" then Before else After);
               return True;
            elsif Double then
               return False;
            end if;
            if not At_End and then Text (I) = '(' then
               if Name in "nth-child" | "nth-last-child" | "nth-of-type" | "nth-last-of-type" then
                  return Read_Nth (Name, Into);
               elsif Name in "is" | "matches" | "any" then
                  return Read_Function (Is_Any, Into);
               elsif Name = "where" then
                  return Read_Function (Where_Any, Into);
               elsif Name = "not" then
                  return Read_Function (Not_Any, Into);
               elsif Name = "has" and then not In_Has then
                  In_Has := True;
                  return OK : constant Boolean := Read_Function (Has_Any, Into) do
                     In_Has := False;
                  end return;
               elsif Name = "dir" then
                  declare
                     Close : constant Natural :=
                       Ada.Strings.Fixed.Index (Text (I .. Limit), ")");
                  begin
                     if Close = 0 then
                        return False;
                     end if;
                     declare
                        Arg : constant String :=
                          Lower (Ada.Strings.Fixed.Trim (Text (I + 1 .. Close - 1), Ada.Strings.Both));
                     begin
                        if Arg = "ltr" then
                           Into.Pseudos (Dir_LTR) := True;
                        elsif Arg = "rtl" then
                           Into.Pseudos (Dir_RTL) := True;
                        elsif Arg = "" then
                           return False;
                        else
                           Into.Pseudos (Never) := True;
                        end if;
                     end;
                     I := Close + 1;
                     return True;
                  end;
               end if;
               return False;
            elsif Name = "hover" then
               Into.Pseudos (Hover) := True;
            elsif Name = "active" then
               Into.Pseudos (Active) := True;
            elsif Name = "link" then
               Into.Pseudos (Link) := True;
            elsif Name = "visited" then
               Into.Pseudos (Visited) := True;
            elsif Name = "first-child" then
               Into.Pseudos (First_Child) := True;
            elsif Name = "last-child" then
               Into.Pseudos (Last_Child) := True;
            elsif Name in "focus" | "focus-visible" | "focus-within" | "target"
                        | "indeterminate" | "placeholder-shown" | "popover-open"
            then
               Into.Pseudos (Never) := True;
            elsif Name = "disabled" then
               Into.Pseudos (Disabled) := True;
            elsif Name = "enabled" then
               Into.Pseudos (Enabled) := True;
            elsif Name = "checked" then
               Into.Pseudos (Checked) := True;
            elsif Name = "root" then
               Into.Pseudos (Root) := True;
            elsif Name = "empty" then
               Into.Pseudos (Empty) := True;
            elsif Name = "first-of-type" then
               Into.Pseudos (First_Of_Type) := True;
            elsif Name = "last-of-type" then
               Into.Pseudos (Last_Of_Type) := True;
            elsif Name = "only-child" then
               Into.Pseudos (Only_Child) := True;
            elsif Name = "only-of-type" then
               Into.Pseudos (Only_Of_Type) := True;
            else
               return False;
            end if;
         end;
         return True;
      end Read_Pseudo;

      function Read_Compound (Into : out Compound) return Boolean is
         Named : Boolean := False;
      begin
         Into := (others => <>);
         if At_End then
            return False;
         end if;

         if Text (I) = '*' then
            I := I + 1;
            Named := True;
         elsif Text (I) in 'a' .. 'z' | 'A' .. 'Z' | '\' then
            Into.Tag := To_Unbounded_String (Lower (Read_Name));
            Named := True;
         end if;

         while not At_End loop
            case Text (I) is
               when '.' | '#' =>
                  declare
                     Kind : constant Character := Text (I);
                  begin
                     I := I + 1;
                     declare
                        Name : constant String := Lower (Read_Name);
                     begin
                        if Name = "" then
                           return False;
                        elsif Kind = '.' then
                           Into.Classes.Append (To_Unbounded_String (Name));
                        else
                           Into.Id := To_Unbounded_String (Name);
                        end if;
                     end;
                  end;
               when '[' =>
                  if not Read_Attribute (Into) then
                     return False;
                  end if;
               when ':' =>
                  if not Read_Pseudo (Into) then
                     return False;
                  end if;
                  --  Nothing follows a pseudo-element, which alone
                  --  is any element's.
                  if Element /= No_Pseudo then
                     Named := True;
                     exit;
                  end if;
               when others =>
                  exit;
            end case;
            Named := True;
         end loop;

         return Named;
      end Read_Compound;

      --  Compounds joined by combinators up to Limit, appended to
      --  Result.Parts together once read, after what they nest, so a
      --  sequence's compounds stay in one run.
      --  Relative, it may start with a combinator, which joins its first
      --  compound to the element it is relative to.
      function Parse_Sequence (R : out Compound_Range; Relative : Boolean := False) return Boolean is
         Seq     : Compound_Vectors.Vector;
         Pending : Combinator := None;
         Lead    : Combinator := Descendant;
      begin
         R := (0, 0);
         if Skip_Spaces then
            null;
         end if;
         if Relative and then not At_End and then Text (I) in '>' | '+' | '~' then
            Lead := (case Text (I) is
                        when '>'    => Child,
                        when '+'    => Next_Sibling,
                        when others => Later_Sibling);
            I := I + 1;
            if Skip_Spaces then
               null;
            end if;
         end if;
         loop
            declare
               C : Compound;
            begin
               if not Read_Compound (C) then
                  return False;
               end if;
               C.Joined_By :=
                 (if not Seq.Is_Empty then Pending elsif Relative then Lead else None);
               Seq.Append (C);
            end;

            if Element /= No_Pseudo then
               if Skip_Spaces then
                  null;
               end if;
               if not At_End then
                  return False;
               end if;
               exit;
            end if;

            declare
               Spaced : constant Boolean := Skip_Spaces;
            begin
               exit when At_End;

               case Text (I) is
                  when '>' => Pending := Child;
                  when '+' => Pending := Next_Sibling;
                  when '~' => Pending := Later_Sibling;
                  when others =>
                     if not Spaced then
                        return False;
                     end if;
                     Pending := Descendant;
               end case;

               if Pending /= Descendant then
                  I := I + 1;
                  if Skip_Spaces then
                     null;
                  end if;
               end if;
            end;
         end loop;
         R.First := Natural (Result.Parts.Length) + 1;
         Result.Parts.Append (Seq);
         R.Last := Natural (Result.Parts.Length);
         return True;
      end Parse_Sequence;

      Top : Compound_Range;
   begin
      Result := (others => <>);
      if Text'Length > Max_Selector_Length then
         return False;
      end if;
      if Parse_Sequence (Top) and then not Too_Deep then
         Result.Top := Top;
         Result.Valid := True;
         Result.Element := Element;
         return True;
      end if;
      Result := (others => <>);
      return False;
   end Parse;


   -----------------
   -- Specificity --
   -----------------

   function "<" (L, R : Specificity) return Boolean is
     (if L.Ids /= R.Ids then L.Ids < R.Ids
      elsif L.Classes /= R.Classes then L.Classes < R.Classes
      else L.Types < R.Types);

   --  The specificity of the run of compounds R.
   function Run_Specificity (S : Selector; R : Compound_Range) return Specificity is
      Result : Specificity;
   begin
      for K in R.First .. R.Last loop
         declare
            C : Compound renames S.Parts (K);
         begin
            if Length (C.Id) > 0 then
               Result.Ids := Result.Ids + 1;
            end if;
            Result.Classes := Result.Classes
              + Natural (C.Classes.Length) + Natural (C.Attributes.Length)
              + Natural (C.Nths.Length);
            for P in Pseudo_Class loop
               if C.Pseudos (P) then
                  Result.Classes := Result.Classes + 1;
               end if;
            end loop;
            if Length (C.Tag) > 0 then
               Result.Types := Result.Types + 1;
            end if;
            --  :is() and :not() weigh as their weightiest selector,
            --  :where() as nothing.
            for F of C.Functions loop
               if F.Kind /= Where_Any then
                  declare
                     Most : Specificity;
                  begin
                     for A in F.First_Alt .. F.Last_Alt loop
                        declare
                           W : constant Specificity := Run_Specificity (S, S.Alts (A));
                        begin
                           if Most < W then
                              Most := W;
                           end if;
                        end;
                     end loop;
                     Result := (Ids     => Result.Ids + Most.Ids,
                                Classes => Result.Classes + Most.Classes,
                                Types   => Result.Types + Most.Types);
                  end;
               end if;
            end loop;
         end;
      end loop;
      return Result;
   end Run_Specificity;

   --  A pseudo-element weighs as a type.
   function Specificity_Of (S : Selector) return Specificity is
     (if not S.Valid then (others => <>)
      else (Run_Specificity (S, S.Top) with delta
              Types => Run_Specificity (S, S.Top).Types
                       + (if S.Element = No_Pseudo then 0 else 1)));

   function Pseudo_Of (S : Selector) return Pseudo_Element is
     (if S.Valid then S.Element else No_Pseudo);

   function Subject_Tag (S : Selector) return String is
     (if not S.Valid then "" else To_String (S.Parts (S.Top.Last).Tag));

   function Subject_Id (S : Selector) return String is
     (if not S.Valid then "" else To_String (S.Parts (S.Top.Last).Id));

   function Subject_Class (S : Selector) return String is
     (if not S.Valid or else S.Parts (S.Top.Last).Classes.Is_Empty then ""
      else To_String (S.Parts (S.Top.Last).Classes.First_Element));

   function Subject_Attribute (S : Selector) return String is
     (if not S.Valid or else S.Parts (S.Top.Last).Attributes.Is_Empty then ""
      else Ada.Characters.Handling.To_Lower
             (To_String (S.Parts (S.Top.Last).Attributes.First_Element.Name)));

   procedure Each_Ancestor_Name
     (S       : Selector;
      Process : not null access procedure (Kind : Name_Kind; Name : String)) is
   begin
      if not S.Valid then
         return;
      end if;
      for K in S.Top.First .. S.Top.Last - 1 loop
         if S.Parts (K + 1).Joined_By in Descendant | Child then
            declare
               C : Compound renames S.Parts (K);
            begin
               if Length (C.Tag) > 0 then
                  Process (Tag_Name, To_String (C.Tag));
               end if;
               if Length (C.Id) > 0 then
                  Process (Id_Name, To_String (C.Id));
               end if;
               for Class of C.Classes loop
                  Process (Class_Name, To_String (Class));
               end loop;
            end;
         end if;
      end loop;
   end Each_Ancestor_Name;

   function Is_Dynamic (S : Selector) return Boolean is
     (for some C of S.Parts => C.Pseudos (Hover) or else C.Pseudos (Active));

   --------------
   -- Matching --
   --------------

   --  Whether an attribute's value passes a test of it. An empty value
   --  matches no ~=, ^=, $= or *= test, as in CSS.
   function Value_Matches (Value : String; A : Attribute_Test) return Boolean is
      Want : constant String := To_String (A.Value);
   begin
      case A.Operator is
         when Equals =>
            return Value = Want;
         when Dash =>
            return Value = Want
              or else (Value'Length > Want'Length
                       and then Value (Value'First .. Value'First + Want'Length - 1) = Want
                       and then Value (Value'First + Want'Length) = '-');
         when Prefix =>
            return Want'Length > 0 and then Value'Length >= Want'Length
              and then Value (Value'First .. Value'First + Want'Length - 1) = Want;
         when Suffix =>
            return Want'Length > 0 and then Value'Length >= Want'Length
              and then Value (Value'Last - Want'Length + 1 .. Value'Last) = Want;
         when Contains =>
            return Want'Length > 0 and then Ada.Strings.Fixed.Index (Value, Want) > 0;
         when Word =>
            if Want'Length = 0
              or else (for some C of Want => C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF)
            then
               return False;
            end if;
            declare
               K : Natural := Value'First;
            begin
               while K <= Value'Last loop
                  while K <= Value'Last and then Value (K) in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF loop
                     K := K + 1;
                  end loop;
                  declare
                     Start : constant Positive := K;
                  begin
                     while K <= Value'Last
                       and then Value (K) not in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF
                     loop
                        K := K + 1;
                     end loop;
                     if K > Start and then Value (Start .. K - 1) = Want then
                        return True;
                     end if;
                  end;
               end loop;
               return False;
            end;
      end case;
   end Value_Matches;

   --  A compound that failed at an element, for a :has() argument
   --  relative to Anchor (0 outside one). Compounds are numbered across
   --  every sequence of the selector, so K alone says which sequence.
   type Failure is record
      K      : Positive;
      E      : Positive;
      Anchor : Natural;
   end record;

   function Hash (F : Failure) return Ada.Containers.Hash_Type is
      use type Ada.Containers.Hash_Type;
   begin
      return Ada.Containers.Hash_Type'Mod (F.K) * 16#9E37_79B1#
        xor Ada.Containers.Hash_Type'Mod (F.E) * 16#85EB_CA77#
        xor Ada.Containers.Hash_Type'Mod (F.Anchor) * 16#C2B2_AE3D#;
   end Hash;

   package Failure_Sets is new Ada.Containers.Hashed_Sets
     (Element_Type => Failure, Hash => Hash, Equivalent_Elements => "=");

   type Failure_Set_Access is access Failure_Sets.Set;

   procedure Free is new Ada.Unchecked_Deallocation
     (Failure_Sets.Set, Failure_Set_Access);

   --  A compound K whose combinator is being followed: compound K - 1
   --  is tried at P. Following a ~ through the memo, P is the child at
   --  Place among its parent's, tried forward up to the sibling before
   --  the element compound K matched; Place is 0 otherwise.
   --  Uninitialised: a frame is read only once Push writes it.
   type Match_Frame is record
      K     : Positive;
      P     : Positive;
      Place : Natural;
   end record;

   --  Frames a match holds without allocating; the rest go on the heap.
   Near_Frames : constant := 16;

   type Near_Frame_Array is array (1 .. Near_Frames) of Match_Frame;

   package Frame_Vectors is new Ada.Containers.Vectors (Positive, Match_Frame);

   type Frame_Vector_Access is access Frame_Vectors.Vector;

   procedure Free is new Ada.Unchecked_Deallocation
     (Frame_Vectors.Vector, Frame_Vector_Access);

   --  One top-level match: the compounds tried, the failures remembered
   --  once Remember_After is passed, whether it gave up, and the frames
   --  of each Matches_From in progress, a nested one's above its
   --  caller's. Depth frames: the first Near_Frames in Near, the rest in
   --  Far. Limited, so passed by reference: Near is never copied.
   type Match_State is limited record
      Steps     : Natural := 0;
      --  Steps past the compounds: the classes and attributes tested and
      --  the values read (Step_Bytes).
      Extra     : Natural := 0;
      --  Steps the match may take, Extra among them, before it gives up.
      Limit     : Natural := Natural'Last;
      Failed    : Failure_Set_Access;
      Overflown : Boolean := False;
      Depth     : Natural := 0;
      Near      : Near_Frame_Array;
      Far       : Frame_Vector_Access;
      --  The memo kept across matches, or null, the owner's number, and
      --  whether a frame has followed a ~ through it.
      Memo      : access Sibling_Memo;
      Owner     : Natural := 0;
      Scanned   : Boolean := False;
   end record;

   procedure Push (State : in out Match_State; F : Match_Frame)
   with Inline
   is
   begin
      State.Depth := State.Depth + 1;
      if State.Depth <= Near_Frames then
         State.Near (State.Depth) := F;
      else
         if State.Far = null then
            State.Far := new Frame_Vectors.Vector;
         end if;
         State.Far.Append (F);
      end if;
   end Push;

   function Top (State : Match_State) return Match_Frame is
     (if State.Depth <= Near_Frames then State.Near (State.Depth)
      else State.Far.Last_Element);

   procedure Replace_Top (State : in out Match_State; F : Match_Frame)
   with Inline
   is
   begin
      if State.Depth <= Near_Frames then
         State.Near (State.Depth) := F;
      else
         State.Far.Replace_Element (State.Far.Last_Index, F);
      end if;
   end Replace_Top;

   --  Down to Depth frames.
   procedure Cut (State : in out Match_State; Depth : Natural) is
   begin
      if State.Far /= null then
         State.Far.Set_Length
           (Ada.Containers.Count_Type (Natural'Max (0, Depth - Near_Frames)));
      end if;
      State.Depth := Depth;
   end Cut;

   function Matches_From
     (S : Selector; State : in out Match_State; First, K : Positive;
      D : Document'Class; E : Positive; Anchor : Natural := 0) return Boolean;

   function Has_Match
     (S : Selector; State : in out Match_State; R : Compound_Range;
      D : Document'Class; E : Positive) return Boolean;

   --  Bytes of a value read, one more step for each Step_Bytes of them.
   procedure Count_Bytes (State : in out Match_State; Bytes : Natural) is
      More : constant Natural := Bytes / Step_Bytes;
   begin
      State.Extra :=
        (if More >= Natural'Last - State.Extra then Natural'Last else State.Extra + More);
   end Count_Bytes;

   --  The steps taken, Extra among them.
   function Taken (State : Match_State) return Natural is
     (if State.Extra >= Natural'Last - State.Steps then Natural'Last
      else State.Steps + State.Extra);

   --  Lower (Written) = Name, without making either string.
   function Same_Lower (Written : String; Name : Unbounded_String) return Boolean is
     (Written'Length = Length (Name)
      and then (for all K in Written'Range =>
                  Ada.Characters.Handling.To_Lower (Written (K))
                  = Element (Name, K - Written'First + 1)));

   function Compound_Matches
     (S : Selector; State : in out Match_State; C : Compound;
      D : Document'Class; E : Positive) return Boolean is
   begin
      if Length (C.Tag) > 0 and then not Same_Lower (D.Tag_Of (E), C.Tag) then
         return False;
      end if;

      if Length (C.Id) > 0 and then not Same_Lower (D.Id_Of (E), C.Id) then
         return False;
      end if;

      --  Each loop below only where its list holds something: iterating
      --  an empty one still costs its iterator.
      if not C.Classes.Is_Empty then
         for Name of C.Classes loop
            Count_Bytes (State, Step_Bytes);
            if not D.Has_Class (E, To_String (Name)) then
               return False;
            end if;
         end loop;
      end if;

      if not C.Attributes.Is_Empty then
         for A of C.Attributes loop
            declare
               Found : Boolean;
               Value : constant String := D.Attribute_Of (E, To_String (A.Name), Found);
            begin
               Count_Bytes (State, Step_Bytes + Value'Length);
               if not Found
                 or else (A.Has_Value and then not Value_Matches (Value, A))
               then
                  return False;
               end if;
            end;
         end loop;
      end if;

      if (C.Pseudos (Hover) and then not D.In_State (E, Hovered))
        or else (C.Pseudos (Active) and then not D.In_State (E, Activated))
        or else C.Pseudos (Visited)
        or else (C.Pseudos (First_Child) and then D.Previous_Sibling_Of (E) /= 0)
        or else (C.Pseudos (Last_Child) and then D.Next_Sibling_Of (E) /= 0)
      then
         return False;
      end if;

      if C.Pseudos (Never)
        or else (C.Pseudos (Dir_LTR) and then D.Is_Right_To_Left (E))
        or else (C.Pseudos (Dir_RTL) and then not D.Is_Right_To_Left (E))
        or else (C.Pseudos (Root) and then D.Parent_Of (E) /= 0)
        or else (C.Pseudos (Empty) and then not D.Has_No_Children (E))
        or else (C.Pseudos (Only_Child)
                 and then (D.Previous_Sibling_Of (E) /= 0 or else D.Next_Sibling_Of (E) /= 0))
      then
         return False;
      end if;

      if C.Pseudos (Disabled) or else C.Pseudos (Enabled) or else C.Pseudos (Checked) then
         declare
            Tag : constant String := Lower (D.Tag_Of (E));

            function Has_Attribute (Name : String) return Boolean is
               Found : Boolean;
               Value : constant String := D.Attribute_Of (E, Name, Found);
               pragma Unreferenced (Value);
            begin
               return Found;
            end Has_Attribute;

            Off      : constant Boolean := Has_Attribute ("disabled");
            On       : constant Boolean := Has_Attribute ("checked");
            Selected : constant Boolean := Has_Attribute ("selected");
            Control  : constant Boolean :=
              Tag in "button" | "input" | "select" | "textarea" | "option" | "optgroup" | "fieldset";
         begin
            if (C.Pseudos (Disabled) and then not (Control and then Off))
              or else (C.Pseudos (Enabled) and then not (Control and then not Off))
              or else (C.Pseudos (Checked)
                       and then not ((Tag = "input" and then On) or else (Tag = "option" and then Selected)))
            then
               return False;
            end if;
         end;
      end if;

      if C.Pseudos (First_Of_Type) or else C.Pseudos (Last_Of_Type)
        or else C.Pseudos (Only_Of_Type) or else not C.Nths.Is_Empty
      then
         declare
            function Position (From_End, Of_Type : Boolean) return Positive is
              (D.Sibling_Position (E, From_End, Of_Type));

            --  An+B names P for some n >= 0.
            function Names (T : Nth_Test; P : Positive) return Boolean is
              (if T.A = 0 then P = T.B
               else (P - T.B) mod abs T.A = 0 and then (P - T.B) / T.A >= 0);
         begin
            if (C.Pseudos (First_Of_Type) and then Position (False, True) /= 1)
              or else (C.Pseudos (Last_Of_Type) and then Position (True, True) /= 1)
              or else (C.Pseudos (Only_Of_Type)
                       and then (Position (False, True) /= 1 or else Position (True, True) /= 1))
            then
               return False;
            end if;
            for T of C.Nths loop
               if not Names (T, Position (T.From_End, T.Of_Type)) then
                  return False;
               end if;
            end loop;
         end;
      end if;

      if C.Pseudos (Link) then
         declare
            Found : Boolean;
            Href  : constant String := D.Attribute_Of (E, "href", Found);
            pragma Unreferenced (Href);
         begin
            if Lower (D.Tag_Of (E)) /= "a" or else not Found then
               return False;
            end if;
         end;
      end if;

      if not C.Functions.Is_Empty then
         for F of C.Functions loop
            declare
               Any : Boolean := False;
            begin
               for A in F.First_Alt .. F.Last_Alt loop
                  if (if F.Kind = Has_Any then Has_Match (S, State, S.Alts (A), D, E)
                      else Matches_From (S, State, S.Alts (A).First, S.Alts (A).Last, D, E))
                  then
                     Any := True;
                     exit;
                  end if;
               end loop;
               if Any = (F.Kind = Not_Any) then
                  return False;
               end if;
            end;
         end loop;
      end if;

      return True;
   end Compound_Matches;

   --  Compound K at E, apart from the compounds before it: Decided
   --  True with Outcome when that settles the match, else False with P
   --  the first element compound K - 1 is tried at, Join the combinator
   --  that reaches it.
   procedure Start_Compound
     (S       : Selector;
      State   : in out Match_State;
      First   : Positive;
      K       : Positive;
      D       : Document'Class;
      E       : Positive;
      Anchor  : Natural;
      Decided : out Boolean;
      Outcome : out Boolean;
      P       : out Positive;
      Join    : out Combinator)
   with No_Inline
   is
      C : Compound renames S.Parts (K);
      Q : Natural;
   begin
      Decided := True;
      Outcome := False;
      P := 1;
      Join := C.Joined_By;
      if Taken (State) >= State.Limit then
         State.Overflown := True;
      else
         State.Steps := State.Steps + 1;
      end if;
      if State.Overflown
        or else (State.Failed /= null and then State.Failed.Contains ((K, E, Anchor)))
      then
         return;
      end if;
      if not Compound_Matches (S, State, C, D, E) then
         return;
      elsif K = First then
         if Anchor = 0 then
            Outcome := True;
            return;
         end if;
         case C.Joined_By is
            when None | Descendant =>
               Q := D.Parent_Of (E);
               while Q /= 0 and then Q /= Anchor loop
                  Q := D.Parent_Of (Q);
               end loop;
               Outcome := Q = Anchor;
            when Child =>
               Outcome := D.Parent_Of (E) = Anchor;
            when Next_Sibling =>
               Outcome := D.Previous_Sibling_Of (E) = Anchor;
            when Later_Sibling =>
               Q := D.Previous_Sibling_Of (E);
               while Q /= 0 and then Q /= Anchor loop
                  Q := D.Previous_Sibling_Of (Q);
               end loop;
               Outcome := Q = Anchor;
         end case;
         return;
      end if;

      case C.Joined_By is
         when None =>
            Outcome := True;
            return;
         when Child | Descendant =>
            Q := D.Parent_Of (E);
         when Next_Sibling | Later_Sibling =>
            Q := D.Previous_Sibling_Of (E);
      end case;
      --  Descendant and Later_Sibling stop at Anchor; Child and
      --  Next_Sibling try what they reach.
      if Q = 0 or else (C.Joined_By in Descendant | Later_Sibling and then Q = Anchor) then
         return;
      end if;
      Decided := False;
      P := Q;
   end Start_Compound;

   --  Compound K - 1 failed at P, remembered once Remember_After is
   --  passed.
   procedure Remember
     (State : in out Match_State; K : Positive; P : Positive; Anchor : Natural) is
   begin
      if State.Steps > Remember_After then
         if State.Failed = null then
            State.Failed := new Failure_Sets.Set;
         end if;
         if Natural (State.Failed.Length) >= Max_Failures then
            State.Overflown := True;
         else
            State.Failed.Include ((K - 1, P, Anchor));
         end if;
      end if;
   end Remember;

   function Hash (Key : Interfaces.Unsigned_64) return Ada.Containers.Hash_Type is
      use type Interfaces.Unsigned_64;
   begin
      return Ada.Containers.Hash_Type'Mod ((Key * 16#9E37_79B9_7F4A_7C15#) / 2 ** 32);
   end Hash;

   procedure Clear (Memo : in out Sibling_Memo) is
   begin
      Memo.Map.Clear;
   end Clear;

   --  Owners', compounds' and parents' numbers past which no key packs
   --  them.
   Owner_Bits    : constant := 21;
   Compound_Bits : constant := 13;
   Parent_Bits   : constant := 30;

   --  State's memo, outside a :has() argument, follows a ~ to compound K
   --  among Parent's children: for numbers that pack. Elements without a
   --  parent are tried as they are reached.
   function Memo_Follows (State : Match_State; K : Positive; Parent : Natural) return Boolean is
     (Parent /= 0 and then State.Owner < 2 ** Owner_Bits and then K < 2 ** Compound_Bits
      and then Parent < 2 ** Parent_Bits);

   function Key (State : Match_State; K, Parent : Positive) return Interfaces.Unsigned_64 is
      use type Interfaces.Unsigned_64;
   begin
      return (Interfaces.Unsigned_64 (State.Owner) * 2 ** Compound_Bits
              + Interfaces.Unsigned_64 (K)) * 2 ** Parent_Bits + Interfaces.Unsigned_64 (Parent);
   end Key;

   --  The scan of compound K among P's siblings kept as Scan, unless the
   --  match has given up, its outcomes not to be trusted; the memo
   --  emptied first at Max_Sibling_Memo.
   procedure Keep
     (State : in out Match_State; D : Document'Class; K, P : Positive; Scan : Sibling_Scan)
   with No_Inline
   is
      Code : constant Interfaces.Unsigned_64 := Key (State, K, D.Parent_Of (P));
   begin
      if State.Overflown then
         return;
      end if;
      if Natural (State.Memo.Map.Length) >= Max_Sibling_Memo
        and then not State.Memo.Map.Contains (Code)
      then
         State.Memo.Map.Clear;
      end if;
      State.Memo.Map.Include (Code, Scan);
   end Keep;

   --  A match: each scan the memo follows, in State's frames past Base,
   --  found its compound at the child it reached, the first to match.
   procedure Note_Found (State : in out Match_State; D : Document'Class; Base : Natural)
   with No_Inline
   is
   begin
      for Level in Base + 1 .. State.Depth loop
         declare
            F : constant Match_Frame :=
              (if Level <= Near_Frames then State.Near (Level)
               else State.Far.Element (Level - Near_Frames));
         begin
            if F.Place /= 0 then
               Keep (State, D, F.K - 1, F.P,
                     (Tried => F.P, Tried_Place => F.Place, Found_Place => F.Place));
            end if;
         end;
      end loop;
   end Note_Found;

   --  A ~ from compound K to P or a sibling before it, through the memo,
   --  a step: what the scan kept settles it (Decided, Outcome), or the
   --  scan goes on from Y, the child after the last it tried, a frame
   --  pushed for it.
   procedure Follow_Scan
     (State   : in out Match_State;
      D       : Document'Class;
      K, P    : Positive;
      Decided : out Boolean;
      Outcome : out Boolean;
      Y       : out Natural)
   with No_Inline
   is
      Parent : constant Positive := D.Parent_Of (P);
      Last   : constant Positive := D.Sibling_Position (P, From_End => False, Of_Type => False);
      Kept   : constant Sibling_Maps.Cursor := State.Memo.Map.Find (Key (State, K - 1, Parent));
      Scan   : Sibling_Scan;
   begin
      Decided := True;
      Outcome := False;
      Y := 0;
      if Taken (State) >= State.Limit then
         State.Overflown := True;
         return;
      end if;
      State.Steps := State.Steps + 1;
      if Sibling_Maps.Has_Element (Kept) then
         Scan := Sibling_Maps.Element (Kept);
      end if;
      if Scan.Found_Place /= 0 then
         Outcome := Scan.Found_Place <= Last;
         return;
      elsif Scan.Tried_Place >= Last then
         return;
      end if;
      Y := (if Scan.Tried = 0 then D.First_Child_Of (Parent) else D.Next_Sibling_Of (Scan.Tried));
      if Y /= 0 then
         Decided := False;
         State.Scanned := True;
         Push (State, (K => K, P => Y, Place => Scan.Tried_Place + 1));
      end if;
   end Follow_Scan;

   --  Compound K matches E, and the compounds before it match the
   --  elements its combinator reaches. Matched right to left, as browsers
   --  do: the last compound is the most selective. With an Anchor, the
   --  sequence is a :has() argument: its first compound's element must
   --  stand to Anchor as the combinator it starts with says. A compound
   --  joined by a combinator keeps its place in State's frames while
   --  the ones before it are tried, not on the stack: a selector holds
   --  up to half Max_Selector_Length compounds.
   function Matches_From
     (S : Selector; State : in out Match_State; First, K : Positive;
      D : Document'Class; E : Positive; Anchor : Natural := 0) return Boolean
   is
      Base    : constant Natural := State.Depth;
      At_K    : Positive := K;
      At_E    : Positive := E;
      Decided : Boolean;
      Outcome : Boolean;
      P       : Positive;
      Join    : Combinator;
      Y       : Natural;
   begin
      loop
         Start_Compound (S, State, First, At_K, D, At_E, Anchor, Decided, Outcome, P, Join);
         if not Decided then
            if Join = Later_Sibling and then State.Memo /= null and then Anchor = 0
              and then Memo_Follows (State, At_K - 1, D.Parent_Of (P))
            then
               Follow_Scan (State, D, At_K, P, Decided, Outcome, Y);
               if not Decided then
                  At_K := At_K - 1;
                  At_E := Y;
               end if;
            else
               Push (State, (K => At_K, P => P, Place => 0));
               At_K := At_K - 1;
               At_E := P;
            end if;
         end if;
         if Decided then
            --  A match settles every compound waiting on it. A failure
            --  sends the one waiting to the next element its
            --  combinator reaches, or fails it too.
            loop
               if Outcome then
                  if State.Scanned and then Anchor = 0 then
                     Note_Found (State, D, Base);
                  end if;
                  Cut (State, Base);
                  return True;
               elsif State.Depth = Base then
                  Cut (State, Base);
                  return False;
               end if;
               declare
                  F    : constant Match_Frame := Top (State);
                  Join : constant Combinator := S.Parts (F.K).Joined_By;
                  Q    : Natural := 0;
               begin
                  if F.Place /= 0 then
                     --  A scan through the memo, on to the next child up
                     --  to the one before where compound F.K matched (E,
                     --  or the frame below's); past it, kept.
                     Q := D.Next_Sibling_Of (F.P);
                     if Q = (if State.Depth = Base + 1 then E
                             elsif State.Depth - 1 <= Near_Frames then State.Near (State.Depth - 1).P
                             else State.Far.Element (State.Depth - 1 - Near_Frames).P)
                     then
                        Q := 0;
                     end if;
                     if Q /= 0 then
                        Replace_Top (State, (F.K, Q, F.Place + 1));
                        At_K := F.K - 1;
                        At_E := Q;
                        exit;
                     end if;
                     Keep (State, D, F.K - 1, F.P, (Tried => F.P, Tried_Place => F.Place, Found_Place => 0));
                  else
                     if Join in Descendant | Later_Sibling then
                        Remember (State, F.K, F.P, Anchor);
                        Q := (if Join = Descendant then D.Parent_Of (F.P)
                              else D.Previous_Sibling_Of (F.P));
                     end if;
                     if Q /= 0 and then Q /= Anchor then
                        Replace_Top (State, (F.K, Q, 0));
                        At_K := F.K - 1;
                        At_E := Q;
                        exit;
                     end if;
                  end if;
                  Cut (State, State.Depth - 1);
               end;
            end loop;
         end if;
      end loop;
   end Matches_From;

   --  The :has() argument R matches an element E reaches: its last
   --  compound is tried at each element it could be, in E's subtree for
   --  one starting with > or a descendant, among E's later siblings and
   --  theirs for one starting with + or ~; only E's children, or its
   --  next sibling, when the argument is one compound.
   function Has_Match
     (S : Selector; State : in out Match_State; R : Compound_Range;
      D : Document'Class; E : Positive) return Boolean
   is
      Lead : constant Combinator := S.Parts (R.First).Joined_By;
      Single : constant Boolean := R.First = R.Last;

      function Try (X : Positive) return Boolean is
        (Matches_From (S, State, R.First, R.Last, D, X, Anchor => E));

      --  Each element in Root's subtree, Root excluded, in document order.
      function Any_Below (Root : Positive) return Boolean is
         X : Natural := D.First_Child_Of (Root);
      begin
         while X /= 0 and then not State.Overflown loop
            if Try (X) then
               return True;
            end if;
            declare
               Down : constant Natural := D.First_Child_Of (X);
            begin
               if Down /= 0 then
                  X := Down;
               else
                  --  The next sibling of X or of its nearest ancestor
                  --  below Root that has one.
                  loop
                     exit when D.Next_Sibling_Of (X) /= 0;
                     X := D.Parent_Of (X);
                     exit when X = 0 or else X = Root;
                  end loop;
                  X := (if X = 0 or else X = Root then 0 else D.Next_Sibling_Of (X));
               end if;
            end;
         end loop;
         return False;
      end Any_Below;
   begin
      case Lead is
         when None | Descendant | Child =>
            if Single and then Lead = Child then
               declare
                  X : Natural := D.First_Child_Of (E);
               begin
                  while X /= 0 and then not State.Overflown loop
                     if Try (X) then
                        return True;
                     end if;
                     X := D.Next_Sibling_Of (X);
                  end loop;
                  return False;
               end;
            end if;
            return Any_Below (E);
         when Next_Sibling | Later_Sibling =>
            declare
               X : Natural := D.Next_Sibling_Of (E);
            begin
               if Single and then Lead = Next_Sibling then
                  return X /= 0 and then Try (X);
               end if;
               while X /= 0 and then not State.Overflown loop
                  if Try (X) or else (not Single and then Any_Below (X)) then
                     return True;
                  end if;
                  X := D.Next_Sibling_Of (X);
               end loop;
               return False;
            end;
      end case;
   end Has_Match;

   function Sibling_Position
     (D : Document; E : Positive; From_End, Of_Type : Boolean) return Positive
   is
      This  : Document'Class renames Document'Class (D);
      Tag   : constant String := (if Of_Type then Lower (This.Tag_Of (E)) else "");
      P     : Positive := 1;
      Other : Natural :=
        (if From_End then This.Next_Sibling_Of (E) else This.Previous_Sibling_Of (E));
   begin
      while Other /= 0 loop
         if not Of_Type or else Lower (This.Tag_Of (Other)) = Tag then
            P := P + 1;
         end if;
         Other := (if From_End then This.Next_Sibling_Of (Other)
                   else This.Previous_Sibling_Of (Other));
      end loop;
      return P;
   end Sibling_Position;

   function Matches
     (S     : Selector;
      D     : Document'Class;
      E     : Positive;
      Limit : Natural;
      Steps : out Natural) return Boolean
   is
      State  : Match_State;
      Result : Boolean;
   begin
      Steps := 0;
      if not S.Valid then
         return False;
      end if;
      State.Limit := Limit;
      Result := Matches_From (S, State, S.Top.First, S.Top.Last, D, E)
        and then not State.Overflown;
      Free (State.Failed);
      Free (State.Far);
      Steps := Taken (State);
      return Result;
   exception
      when others =>
         Free (State.Failed);
         Free (State.Far);
         raise;
   end Matches;

   function Matches
     (S       : Selector;
      D       : Document'Class;
      E       : Positive;
      Limit   : Natural;
      Owner   : Positive;
      Memo    : in out Sibling_Memo;
      Steps   : out Natural;
      Gave_Up : out Boolean) return Boolean
   is
      State  : Match_State;
      Result : Boolean;
   begin
      Steps := 0;
      Gave_Up := False;
      if not S.Valid then
         return False;
      end if;
      State.Limit := Limit;
      State.Memo := Memo'Unrestricted_Access;
      State.Owner := Owner;
      Result := Matches_From (S, State, S.Top.First, S.Top.Last, D, E)
        and then not State.Overflown;
      Free (State.Failed);
      Free (State.Far);
      Steps := Taken (State);
      Gave_Up := State.Overflown;
      return Result;
   exception
      when others =>
         Free (State.Failed);
         Free (State.Far);
         raise;
   end Matches;

   function Matches_Counted
     (S : Selector; D : Document'Class; E : Positive; Steps : out Natural)
      return Boolean
   is
      State  : Match_State;
      Result : Boolean;
   begin
      Steps := 0;
      if not S.Valid then
         return False;
      end if;
      Result := Matches_From (S, State, S.Top.First, S.Top.Last, D, E)
        and then not State.Overflown;
      Free (State.Failed);
      Free (State.Far);
      Steps := State.Steps;
      return Result;
   exception
      when others =>
         Free (State.Failed);
         Free (State.Far);
         raise;
   end Matches_Counted;

   function Matches
     (S : Selector; D : Document'Class; E : Positive) return Boolean
   is
      Steps : Natural;
   begin
      return Matches_Counted (S, D, E, Steps);
   end Matches;

end Adi.HTML_Selectors;
