--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.I18N.Plural with SPARK_Mode is

   --  Recursive descent parser for gettext plural expressions.
   --  Grammar (precedence low to high):
   --    ternary   := or_expr ('?' ternary ':' ternary)?
   --    or_expr   := and_expr ('||' and_expr)*
   --    and_expr  := eq_expr  ('&&' eq_expr)*
   --    eq_expr   := rel_expr (('=='|'!=') rel_expr)*
   --    rel_expr  := add_expr (('<'|'>'|'<='|'>=') add_expr)*
   --    add_expr  := mul_expr (('+'|'-') mul_expr)*
   --    mul_expr  := unary    (('*'|'%') unary)*
   --    unary     := '!' unary | primary
   --    primary   := 'n' | integer | '(' ternary ')'
   --
   --  Each rule reads Source from Pos and leaves Pos after what it read.
   --  Ok turns False at what is no formula, and the value read is then
   --  of no account. Depth counts the parentheses, '!' and ternaries the
   --  rule is inside.

   --  Pos is at a character of Source or just past its end.
   function Within (Source : String; Pos : Positive) return Boolean is
     (Source'First >= 1 and then Source'Last < Positive'Last
      and then Pos in Source'First .. Source'Last + 1);

   procedure Skip_Spaces (Source : String; Pos : in out Positive)
   with Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old
   is
   begin
      while Pos <= Source'Last and then Source (Pos) = ' ' loop
         pragma Loop_Invariant (Within (Source, Pos) and then Pos >= Pos'Loop_Entry);
         pragma Loop_Variant (Increases => Pos);
         Pos := Pos + 1;
      end loop;
   end Skip_Spaces;

   function At_End (Source : String; Pos : Positive) return Boolean is
     (Pos > Source'Last);

   function Peek (Source : String; Pos : Positive) return Character is
     (if At_End (Source, Pos) then ASCII.NUL else Source (Pos))
   with Pre => Within (Source, Pos);

   function Match (Source : String; Pos : in out Positive; C : Character) return Boolean
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos)
                and then (if Match'Result then Pos > Pos'Old else Pos >= Pos'Old)
   is
   begin
      Skip_Spaces (Source, Pos);
      if not At_End (Source, Pos) and then Source (Pos) = C then
         Pos := Pos + 1;
         return True;
      end if;
      return False;
   end Match;

   function Match2
     (Source : String; Pos : in out Positive; C1, C2 : Character) return Boolean
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos)
                and then (if Match2'Result then Pos > Pos'Old else Pos >= Pos'Old)
   is
   begin
      Skip_Spaces (Source, Pos);
      if Pos < Source'Last
        and then Source (Pos) = C1
        and then Source (Pos + 1) = C2
      then
         Pos := Pos + 2;
         return True;
      end if;
      return False;
   end Match2;

   --  The rules call each other: each call is of a rule further down
   --  the grammar, or is one deeper.
   subtype Nesting is Natural range 0 .. Max_Nesting;
   type Rule is (Primary, Unary, Mul, Add, Rel, Eq, Logical_And, Logical_Or, Ternary);

   function Parse_Ternary
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Ternary));

   function Parse_Primary
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Primary))
   is
      Result : Natural := 0;
   begin
      Skip_Spaces (Source, Pos);
      if not At_End (Source, Pos) and then Source (Pos) = 'n' then
         Pos := Pos + 1;
         return N;
      elsif not At_End (Source, Pos) and then Source (Pos) = '(' then
         Pos := Pos + 1;
         if Depth = Max_Nesting then
            Ok := False;
            return 0;
         end if;
         Result := Parse_Ternary (Source, Pos, N, Depth + 1, Ok);
         Skip_Spaces (Source, Pos);
         if not At_End (Source, Pos) and then Source (Pos) = ')' then
            Pos := Pos + 1;
         end if;
         return Result;
      elsif not At_End (Source, Pos)
        and then Source (Pos) in '0' .. '9'
      then
         while not At_End (Source, Pos)
           and then Source (Pos) in '0' .. '9'
         loop
            pragma Loop_Invariant (Within (Source, Pos) and then Pos >= Pos'Loop_Entry);
            pragma Loop_Variant (Increases => Pos);
            if Result > (Natural'Last - Character'Pos (Source (Pos))) / 10 then
               Ok := False;
            else
               Result := Result * 10
                 + Character'Pos (Source (Pos)) - Character'Pos ('0');
            end if;
            Pos := Pos + 1;
         end loop;
         return Result;
      else
         Ok := False;
         return 0;
      end if;
   end Parse_Primary;

   function Parse_Unary
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Unary))
   is
      Found : Boolean;
      Value : Natural;
   begin
      Found := Match (Source, Pos, '!');
      if Found then
         if Depth = Max_Nesting then
            Ok := False;
            return 0;
         end if;
         Value := Parse_Unary (Source, Pos, N, Depth + 1, Ok);
         return (if Value = 0 then 1 else 0);
      end if;
      Value := Parse_Primary (Source, Pos, N, Depth, Ok);
      return Value;
   end Parse_Unary;

   function Parse_Mul
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Mul))
   is
      Left, Right : Natural;
      Found       : Boolean;
   begin
      Left := Parse_Unary (Source, Pos, N, Depth, Ok);
      loop
         pragma Loop_Invariant (Within (Source, Pos) and then Pos >= Pos'Loop_Entry);
         pragma Loop_Variant (Increases => Pos);
         Skip_Spaces (Source, Pos);
         Found := Match (Source, Pos, '%');
         if Found then
            Right := Parse_Unary (Source, Pos, N, Depth, Ok);
            Left := (if Right = 0 then 0 else Left mod Right);
         else
            Found := Match (Source, Pos, '*');
            exit when not Found;
            Right := Parse_Unary (Source, Pos, N, Depth, Ok);
            if Right /= 0 and then Left > Natural'Last / Right then
               Ok := False;
               Left := 0;
            else
               Left := Left * Right;
            end if;
         end if;
      end loop;
      return Left;
   end Parse_Mul;

   function Parse_Add
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Add))
   is
      Left, Right : Natural;
      Found       : Boolean;
   begin
      Left := Parse_Mul (Source, Pos, N, Depth, Ok);
      loop
         pragma Loop_Invariant (Within (Source, Pos) and then Pos >= Pos'Loop_Entry);
         pragma Loop_Variant (Increases => Pos);
         Skip_Spaces (Source, Pos);
         Found := Match (Source, Pos, '+');
         if Found then
            Right := Parse_Mul (Source, Pos, N, Depth, Ok);
            if Left > Natural'Last - Right then
               Ok := False;
               Left := 0;
            else
               Left := Left + Right;
            end if;
         else
            Found := Match (Source, Pos, '-');
            exit when not Found;
            Right := Parse_Mul (Source, Pos, N, Depth, Ok);
            Left := (if Right > Left then 0 else Left - Right);
         end if;
      end loop;
      return Left;
   end Parse_Add;

   function Parse_Rel
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Rel))
   is
      Left, Right : Natural;
      Found       : Boolean;
   begin
      Left := Parse_Add (Source, Pos, N, Depth, Ok);
      Skip_Spaces (Source, Pos);
      Found := Match2 (Source, Pos, '<', '=');
      if Found then
         Right := Parse_Add (Source, Pos, N, Depth, Ok);
         return (if Left <= Right then 1 else 0);
      end if;
      Found := Match2 (Source, Pos, '>', '=');
      if Found then
         Right := Parse_Add (Source, Pos, N, Depth, Ok);
         return (if Left >= Right then 1 else 0);
      end if;
      if not At_End (Source, Pos) and then Peek (Source, Pos) = '<'
        and then (Pos + 1 > Source'Last or else Source (Pos + 1) /= '=')
      then
         Found := Match (Source, Pos, '<');
         if Found then
            Right := Parse_Add (Source, Pos, N, Depth, Ok);
            return (if Left < Right then 1 else 0);
         end if;
      elsif not At_End (Source, Pos) and then Peek (Source, Pos) = '>'
        and then (Pos + 1 > Source'Last or else Source (Pos + 1) /= '=')
      then
         Found := Match (Source, Pos, '>');
         if Found then
            Right := Parse_Add (Source, Pos, N, Depth, Ok);
            return (if Left > Right then 1 else 0);
         end if;
      end if;
      return Left;
   end Parse_Rel;

   function Parse_Eq
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Eq))
   is
      Left, Right : Natural;
      Found       : Boolean;
   begin
      Left := Parse_Rel (Source, Pos, N, Depth, Ok);
      loop
         pragma Loop_Invariant (Within (Source, Pos) and then Pos >= Pos'Loop_Entry);
         pragma Loop_Variant (Increases => Pos);
         Skip_Spaces (Source, Pos);
         Found := Match2 (Source, Pos, '=', '=');
         if Found then
            Right := Parse_Rel (Source, Pos, N, Depth, Ok);
            Left := (if Left = Right then 1 else 0);
         else
            Found := Match2 (Source, Pos, '!', '=');
            exit when not Found;
            Right := Parse_Rel (Source, Pos, N, Depth, Ok);
            Left := (if Left /= Right then 1 else 0);
         end if;
      end loop;
      return Left;
   end Parse_Eq;

   function Parse_And
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Logical_And))
   is
      Left, Right : Natural;
      Found       : Boolean;
   begin
      Left := Parse_Eq (Source, Pos, N, Depth, Ok);
      loop
         pragma Loop_Invariant (Within (Source, Pos) and then Pos >= Pos'Loop_Entry);
         pragma Loop_Variant (Increases => Pos);
         Skip_Spaces (Source, Pos);
         Found := Match2 (Source, Pos, '&', '&');
         exit when not Found;
         Right := Parse_Eq (Source, Pos, N, Depth, Ok);
         Left := (if Left /= 0 and then Right /= 0 then 1 else 0);
      end loop;
      return Left;
   end Parse_And;

   function Parse_Or
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   with Side_Effects,
        Pre  => Within (Source, Pos),
        Post => Within (Source, Pos) and then Pos >= Pos'Old,
        Subprogram_Variant =>
          (Decreases => Max_Nesting - Depth, Decreases => Rule'Pos (Logical_Or))
   is
      Left, Right : Natural;
      Found       : Boolean;
   begin
      Left := Parse_And (Source, Pos, N, Depth, Ok);
      loop
         pragma Loop_Invariant (Within (Source, Pos) and then Pos >= Pos'Loop_Entry);
         pragma Loop_Variant (Increases => Pos);
         Skip_Spaces (Source, Pos);
         Found := Match2 (Source, Pos, '|', '|');
         exit when not Found;
         Right := Parse_And (Source, Pos, N, Depth, Ok);
         Left := (if Left /= 0 or else Right /= 0 then 1 else 0);
      end loop;
      return Left;
   end Parse_Or;

   function Parse_Ternary
     (Source : String;
      Pos    : in out Positive;
      N      : Natural;
      Depth  : Nesting;
      Ok     : in out Boolean) return Natural
   is
      Cond, Then_Val, Else_Val : Natural;
      Found, Discard           : Boolean;
   begin
      Cond := Parse_Or (Source, Pos, N, Depth, Ok);
      Skip_Spaces (Source, Pos);
      Found := Match (Source, Pos, '?');
      if Found then
         if Depth = Max_Nesting then
            Ok := False;
            return 0;
         end if;
         Then_Val := Parse_Ternary (Source, Pos, N, Depth + 1, Ok);
         Skip_Spaces (Source, Pos);
         Discard := Match (Source, Pos, ':');
         Else_Val := Parse_Ternary (Source, Pos, N, Depth + 1, Ok);
         return (if Cond /= 0 then Then_Val else Else_Val);
      end if;
      return Cond;
   end Parse_Ternary;

   function Evaluate (Formula : String; N : Natural) return Evaluation is
      Pos   : Positive;
      Ok    : Boolean := True;
      Value : Natural;
   begin
      if Formula'Length = 0 then
         return (Valid => False);
      end if;
      Pos := Formula'First;
      Value := Parse_Ternary (Formula, Pos, N, 0, Ok);
      return (if Ok then (Valid => True, Value => Value) else (Valid => False));
   end Evaluate;

end Adi.I18N.Plural;
