--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Float_Text_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded;
with Ada.Unchecked_Conversion;
with Ada.Unchecked_Deallocation;
with Interfaces;
with Adi.Build_Profile;
with Adi.Capped;
with Adi.Value_Arenas;
with Adi.Intern_Trace;

package body Adi.CSS_Calc is

   use type Ada.Containers.Count_Type;

   package Root_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Positive,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   package Arenas renames Adi.Value_Arenas;
   use type Arenas.Value_Arena;

   --  The nodes an arena's budget pays for, each charged its size at
   --  least (Node'Max_Size_In_Storage_Elements: 24 bytes on x86-64); a
   --  table holds that many, or Max_Nodes, the global table's limit,
   --  whichever is more (the global table is held to Max_Nodes where it
   --  appends).
   Arena_Nodes : constant Natural :=
     Arenas.Max_Arena_Bytes / Node'Max_Size_In_Storage_Elements;
   Table_Nodes : constant Natural := Natural'Max (Max_Nodes, Arena_Nodes);

   package Node_Tables is new Adi.Capped.Vectors (Node_Vectors, Table_Nodes);

   package Root_Vectors is new Ada.Containers.Vectors (Positive, Positive);

   --  Expressions, each kept once: the global table, whose expressions
   --  are named by their root node, and one per value arena that has
   --  interned one, whose expressions are named by number (Exprs, each
   --  one's root node), so that the index a local id carries counts
   --  expressions, each charged Arenas.Entry_Overhead.
   type Calc_Table is limited record
      Nodes : Node_Tables.Capped_Vector;
      Roots : Root_Maps.Map;
      Exprs : Root_Vectors.Vector;
   end record;

   type Table_Access is access all Calc_Table;

   Shared       : aliased Calc_Table;
   Arena_Tables : array (Arenas.Arena_Number) of Table_Access;

   --  An arena's table meets its budget before the index a local id
   --  carries fills, each expression charged Entry_Overhead at least
   --  (Adi.Value_Arenas' check), and before its nodes fill the table,
   --  each node charged its size at least (Table_Nodes).

   procedure Free is new Ada.Unchecked_Deallocation (Calc_Table, Table_Access);

   --  An arena's table goes with it (Value_Arenas' release hook).
   procedure Drop_Table (Arena : Arenas.Arena_Number) is
   begin
      Free (Arena_Tables (Arena));
   exception
      when others =>
         Arena_Tables (Arena) := null;
   end Drop_Table;

   --  The table L's expression is in and its root there; null and zero
   --  when L names none, or names one in a table since dropped.
   procedure Locate (L : Length_Value; T : out Table_Access; Root : out Natural) is
   begin
      if L.Unit = Calc and then L.Amount >= 1.0 then
         --  The global table's: a whole amount, the root.
         T := Shared'Access;
         Root := 0;
         if L.Amount <= Float (Shared.Nodes.Last_Index)
           and then L.Amount = Float'Truncation (L.Amount)
         then
            Root := Natural (L.Amount);
         end if;
      else
         --  An arena's: the local id the amount's bits carry.
         declare
            Id   : constant Natural :=
              (if L.Unit = Calc then Arenas.Calc_Id (L.Amount) else 0);
            Expr : constant Natural := Arenas.Local_Index (Id);
         begin
            T := (if Id = 0 then null
                  else Arena_Tables (Arenas.Arena_Of_Id (Id)));
            Root := (if T /= null and then Expr in 1 .. T.Exprs.Last_Index
                     then T.Exprs.Element (Expr) else 0);
         end;
      end if;
      if T = null or else Root = 0 or else Root > T.Nodes.Last_Index then
         T := null;
         Root := 0;
      end if;
   end Locate;

   function Node_Count return Natural is (Shared.Nodes.Length);

   procedure Table_Figures (Arena : Natural; Nodes, Expressions : out Natural) is
      T : constant Table_Access :=
        (if Arena = 0 then Shared'Access
         elsif Arena <= Natural (Arenas.Arena_Number'Last)
         then Arena_Tables (Arenas.Arena_Number (Arena)) else null);
   begin
      Nodes := (if T = null then 0 else T.Nodes.Length);
      Expressions := (if T = null then 0
                      elsif Arena = 0 then Natural (T.Roots.Length)
                      else T.Exprs.Last_Index);
   end Table_Figures;

   --  Tells Adi.Intern_Trace of an expression the table answered: its
   --  root node, zero when the table refused it.
   procedure Trace (Key : String; Root : Natural) with Inline is
      use type Adi.Intern_Trace.Hook;
   begin
      if Adi.Build_Profile.Is_Development
        and then Adi.Intern_Trace.Current /= null
      then
         Adi.Intern_Trace.Current ("calc", Ada.Strings.Hash (Key), Root);
      end if;
   end Trace;

   function Node_Bytes return Natural is
      Link  : constant Natural := Standard'Address_Size / 8;
      Total : Natural :=
        Natural (Shared.Nodes.Contents.Capacity) * Node'Max_Size_In_Storage_Elements
        + Natural (Shared.Roots.Capacity) * Link;
   begin
      for C in Shared.Roots.Iterate loop
         Total := Total + Root_Maps.Key (C)'Length
           + 2 * Integer'Max_Size_In_Storage_Elements
           + Positive'Max_Size_In_Storage_Elements + 3 * Link;
      end loop;
      return Total;
   end Node_Bytes;

   function Is_Math_Function (Text : String) return Boolean is
      T : constant String :=
        Ada.Characters.Handling.To_Lower (Ada.Strings.Fixed.Trim (Text, Ada.Strings.Both));

      function Starts (Prefix : String) return Boolean is
        (T'Length > Prefix'Length
         and then T (T'First .. T'First + Prefix'Length - 1) = Prefix);
   begin
      return (Starts ("calc(") or else Starts ("min(") or else Starts ("max(")
              or else Starts ("clamp("))
        and then T (T'Last) = ')';
   end Is_Math_Function;

   ---------------------------------------------------------------------
   --  Folding: an expression that is a sum of lengths in one unit, each
   --  scaled by numbers, is that length. A division by zero is zero, as
   --  Evaluate has it.
   ---------------------------------------------------------------------

   type Coefficients is array (Plain_Unit) of Float;

   type Linear_Form is record
      Linear : Boolean := True;
      C      : Coefficients := [others => 0.0];
      Num    : Float := 0.0;
   end record;

   function Units_In (C : Coefficients) return Natural is
      Count : Natural := 0;
   begin
      for U in Plain_Unit loop
         if C (U) /= 0.0 then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end Units_In;

   --  An overflow raises, whatever checks the build has: an expression
   --  that overflows as it folds is refused, as tools/css_calc.py has it.
   function Checked (V : Float) return Float is
   begin
      if not V'Valid then
         raise Constraint_Error with "calc(): a number no Float holds";
      end if;
      return V;
   end Checked;

   function Checked (C : Coefficients) return Coefficients is
     ([for U in Plain_Unit => Checked (C (U))]);

   function Fold (Tree : Node_Vectors.Vector; I : Positive) return Linear_Form is
      N : constant Node := Tree (I);
      R : Linear_Form;
   begin
      case N.Kind is
         when Leaf =>
            R.C (N.Unit) := N.Value;
         when Number =>
            R.Num := N.Value;
         when Add | Sub | Mul | Div | Min | Max =>
            declare
               A : constant Linear_Form := Fold (Tree, N.Left);
               B : constant Linear_Form := Fold (Tree, N.Right);
               Sign : constant Float := (if N.Kind = Sub then -1.0 else 1.0);
            begin
               if not A.Linear or else not B.Linear then
                  R.Linear := False;
                  return R;
               end if;
               case N.Kind is
                  when Add | Sub =>
                     R.C := [for U in Plain_Unit => A.C (U) + Sign * B.C (U)];
                     R.Num := A.Num + Sign * B.Num;
                  when Mul =>
                     if Tree (N.Left).Is_Length then
                        R.C := [for U in Plain_Unit => A.C (U) * B.Num];
                     elsif Tree (N.Right).Is_Length then
                        R.C := [for U in Plain_Unit => B.C (U) * A.Num];
                     else
                        R.Num := A.Num * B.Num;
                     end if;
                  when Div =>
                     if B.Num /= 0.0 then
                        R.C := [for U in Plain_Unit => A.C (U) / B.Num];
                        R.Num := A.Num / B.Num;
                     end if;
                  when Min | Max =>
                     if not N.Is_Length then
                        R.Num := (if N.Kind = Min then Float'Min (A.Num, B.Num)
                                  else Float'Max (A.Num, B.Num));
                     elsif Units_In
                             (Checked ([for U in Plain_Unit => abs A.C (U) + abs B.C (U)])) > 1
                     then
                        --  Comparable only in one unit.
                        R.Linear := False;
                     else
                        R.C := [for U in Plain_Unit =>
                                  (if N.Kind = Min then Float'Min (A.C (U), B.C (U))
                                   else Float'Max (A.C (U), B.C (U)))];
                     end if;
                  when Leaf | Number =>
                     null;
               end case;
            end;
      end case;
      if R.Linear then
         R.C := Checked (R.C);
         R.Num := Checked (R.Num);
      end if;
      return R;
   end Fold;

   ---------------------------------------------------------------------
   --  Text
   ---------------------------------------------------------------------

   function Unit_Suffix (U : Plain_Unit) return String is
     (case U is
         when Px      => "px",
         when Dip     => "dp",
         when Em      => "em",
         when Root_Em => "rem",
         when Pct     => "%",
         when Vw      => "vw",
         when Vh      => "vh",
         when Vmin    => "vmin",
         when Vmax    => "vmax",
         when Pix     => "pix");

   function Trimmed (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   --  A CSS number: whole, else six decimals at most, else in E form.
   function Number_Image (F : Float) return String is
   begin
      if F = Float'Truncation (F) and then abs F < 1.0E7 then
         return Trimmed (Integer (F)'Image);
      elsif abs F >= 1.0E-4 and then abs F < 1.0E7 then
         declare
            Buffer : String (1 .. 40);
            Last   : Natural := Buffer'Last;
         begin
            Ada.Float_Text_IO.Put (Buffer, F, Aft => 6, Exp => 0);
            while Buffer (Last) = '0' loop
               Last := Last - 1;
            end loop;
            if Buffer (Last) = '.' then
               Last := Last - 1;
            end if;
            return Trimmed (Buffer (1 .. Last));
         end;
      end if;
      return Trimmed (F'Image);
   end Number_Image;

   --  The tree at I in CSS, appended to Text. Built on the heap: a tree
   --  is as deep as it has nodes.
   procedure Append_Infix
     (Text : in out Ada.Strings.Unbounded.Unbounded_String;
      Tree : Node_Vectors.Vector;
      I    : Positive)
   is
      use Ada.Strings.Unbounded;
      N : constant Node := Tree (I);
   begin
      case N.Kind is
         when Leaf =>
            Append (Text, Number_Image (N.Value));
            Append (Text, Unit_Suffix (N.Unit));
         when Number =>
            Append (Text, Number_Image (N.Value));
         when Min | Max =>
            Append (Text, (if N.Kind = Min then "min(" else "max("));
            Append_Infix (Text, Tree, N.Left);
            Append (Text, ", ");
            Append_Infix (Text, Tree, N.Right);
            Append (Text, ')');
         when Add | Sub | Mul | Div =>
            Append (Text, '(');
            Append_Infix (Text, Tree, N.Left);
            Append (Text, (case N.Kind is
                              when Add => " + ", when Sub => " - ", when Mul => " * ",
                              when others => " / "));
            Append_Infix (Text, Tree, N.Right);
            Append (Text, ')');
      end case;
   end Append_Infix;

   --  What tells two trees apart: every number to its last bit; appended
   --  to Text.
   procedure Append_Key
     (Text : in out Ada.Strings.Unbounded.Unbounded_String;
      Tree : Node_Vectors.Vector;
      I    : Positive)
   is
      use Ada.Strings.Unbounded;
      function Bits is new Ada.Unchecked_Conversion (Float, Interfaces.Unsigned_32);
      N : constant Node := Tree (I);
   begin
      case N.Kind is
         when Leaf =>
            Append (Text, 'L');
            Append (Text, Plain_Unit'Pos (N.Unit)'Image);
            Append (Text, Bits (N.Value)'Image);
         when Number =>
            Append (Text, 'N');
            Append (Text, Bits (N.Value)'Image);
         when others =>
            Append (Text, Node_Kind'Pos (N.Kind)'Image);
            Append (Text, '(');
            Append_Key (Text, Tree, N.Left);
            Append (Text, ',');
            Append_Key (Text, Tree, N.Right);
            Append (Text, ')');
      end case;
   end Append_Key;

   function Key (Tree : Node_Vectors.Vector; I : Positive) return String is
      Text : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Append_Key (Text, Tree, I);
      return Ada.Strings.Unbounded.To_String (Text);
   end Key;

   function Image (L : Length_Value) return String is
      T    : Table_Access;
      Root : Natural;
   begin
      if L.Unit /= Calc then
         return Number_Image (L.Amount) & Unit_Suffix (L.Unit);
      end if;
      Locate (L, T, Root);
      if Root = 0 then
         return "calc(0px)";
      end if;
      declare
         use Ada.Strings.Unbounded;
         Text : Unbounded_String := To_Unbounded_String ("calc");
      begin
         Append_Infix (Text, T.Nodes.Contents, Root);
         --  A sum is already parenthesised.
         if Element (Text, 5) /= '(' then
            Insert (Text, 5, "(");
            Append (Text, ')');
         end if;
         return To_String (Text);
      end;
   end Image;

   ---------------------------------------------------------------------
   --  Building
   ---------------------------------------------------------------------

   function Root (E : Expr) return Positive is
   begin
      if E.Tree.Is_Empty then
         raise Constraint_Error with "an empty calc() expression";
      end if;
      return E.Tree.Last_Index;
   end Root;

   --  T's node From and what is under it, appended to Tree.
   procedure Copy
     (T : not null Table_Access; From : Positive; Tree : in out Node_Vectors.Vector)
   is
      N : Node := T.Nodes (From);
   begin
      if N.Kind in Leaf | Number then
         Tree.Append (N);
         return;
      end if;
      Copy (T, N.Left, Tree);
      N.Left := Tree.Last_Index;
      Copy (T, N.Right, Tree);
      N.Right := Tree.Last_Index;
      Tree.Append (N);
   end Copy;

   function "+" (L : Length_Value) return Expr is
      E : Expr;
   begin
      if L.Unit = Calc then
         declare
            T    : Table_Access;
            Root : Natural;
         begin
            Locate (L, T, Root);
            if Root = 0 then
               raise Constraint_Error with "a Calc length naming no expression";
            end if;
            Copy (T, Root, E.Tree);
         end;
      else
         --  Zero has no sign here: text and Ada literals agree on it.
         E.Tree.Append
           (Node'(Kind => Leaf, Value => (if L.Amount = 0.0 then 0.0 else L.Amount), Unit => L.Unit, Is_Length => True,
             Has_Pct => L.Unit = Pct, others => <>));
      end if;
      return E;
   end "+";

   function Num (V : Float) return Expr is
      E : Expr;
   begin
      E.Tree.Append (Node'(Kind => Number, Value => (if V = 0.0 then 0.0 else V), others => <>));
      return E;
   end Num;

   function Join (Kind : Node_Kind; A, B : Expr) return Expr is
      RA : constant Positive := Root (A);
      RB : constant Positive := Root (B);
      LA : constant Boolean := A.Tree (RA).Is_Length;
      LB : constant Boolean := B.Tree (RB).Is_Length;
      Length : Boolean;
      E      : Expr := A;
      Offset : constant Natural := Natural (A.Tree.Length);
   begin
      case Kind is
         when Add | Sub | Min | Max =>
            if LA /= LB then
               raise Constraint_Error with "calc(): a length and a number together";
            end if;
            Length := LA;
         when Mul =>
            if LA and then LB then
               raise Constraint_Error with "calc(): a length times a length";
            end if;
            Length := LA or else LB;
         when Div =>
            if LB then
               raise Constraint_Error with "calc(): a division by a length";
            elsif B.Tree (RB).Kind = Number and then B.Tree (RB).Value = 0.0 then
               raise Constraint_Error with "calc(): a division by zero";
            end if;
            Length := LA;
         when Leaf | Number =>
            raise Program_Error;
      end case;
      if Natural (A.Tree.Length) + Natural (B.Tree.Length) + 1 > Max_Expression_Nodes then
         raise Constraint_Error with
           "calc(): an expression past" & Natural'Image (Max_Expression_Nodes) & " nodes";
      end if;
      for N of B.Tree loop
         E.Tree.Append
           ((N with delta
               Left  => (if N.Left = 0 then 0 else N.Left + Offset),
               Right => (if N.Right = 0 then 0 else N.Right + Offset)));
      end loop;
      E.Tree.Append
        (Node'(Kind      => Kind,
          Left      => RA,
          Right     => Offset + RB,
          Is_Length => Length,
          Has_Pct   => A.Tree (RA).Has_Pct or else B.Tree (RB).Has_Pct,
          others    => <>));
      return E;
   end Join;

   function "+" (A, B : Expr) return Expr is (Join (Add, A, B));
   function "-" (A, B : Expr) return Expr is (Join (Sub, A, B));
   function "*" (A, B : Expr) return Expr is (Join (Mul, A, B));
   function "/" (A, B : Expr) return Expr is (Join (Div, A, B));
   function Min (A, B : Expr) return Expr is (Join (Min, A, B));
   function Max (A, B : Expr) return Expr is (Join (Max, A, B));
   function Clamp (Low, Value, High : Expr) return Expr is
     (Join (Max, Low, Join (Min, Value, High)));

   --  Kept in the table of the arena the write scope names
   --  (Adi.Value_Arenas), the global one outside a scope.
   function Calc (E : Expr) return Length_Value is
      R : constant Positive := Root (E);
   begin
      if not E.Tree (R).Is_Length then
         raise Constraint_Error with "calc(): a number, not a length";
      end if;

      declare
         F : constant Linear_Form := Fold (E.Tree, R);
         L : Length_Value := Zero_Length;
      begin
         if F.Linear and then Units_In (F.C) <= 1 then
            for U in Plain_Unit loop
               if F.C (U) /= 0.0 then
                  L := (Amount => F.C (U), Unit => U);
               end if;
            end loop;
            if not L.Amount'Valid then
               raise Constraint_Error with "calc(): a length no Float holds";
            end if;
            return L;
         end if;
      end;

      declare
         Where : constant Arenas.Value_Arena := Arenas.Target;
         N     : constant Natural := (if Where in Arenas.Arena_Number then Natural (Where) else 0);
      begin
         if N > 0 and then not Arenas.Is_Open (Where) then
            raise Constraint_Error with "calc(): an arena since released";
         elsif N > 0 and then Arena_Tables (Where) = null then
            Arena_Tables (Where) := new Calc_Table;
         end if;

         declare
            T     : constant not null Table_Access :=
              (if N = 0 then Shared'Access else Arena_Tables (Where));
            K     : constant String := Key (E.Tree, R);
            Found : constant Root_Maps.Cursor := T.Roots.Find (K);
            Base  : constant Natural := T.Nodes.Length;
            Moved : Node_Vectors.Vector;

            --  The length naming the expression Name names: its root in
            --  the global table, its number in an arena's.
            function Named (Name : Positive) return Length_Value is
              (if N = 0 then (Amount => Float (Name), Unit => Calc)
               else (Amount => Arenas.Calc_Amount (Arenas.Local_Id (Where, Name)),
                     Unit   => Calc));
         begin
            if Root_Maps.Has_Element (Found) then
               declare
                  Held : constant Positive := Root_Maps.Element (Found);
               begin
                  Trace (K, Arenas.Id (Where, Held));
                  return Named (Held);
               end;
            end if;
            for M of E.Tree loop
               Moved.Append
                 ((M with delta
                     Left  => (if M.Left = 0 then 0 else M.Left + Base),
                     Right => (if M.Right = 0 then 0 else M.Right + Base)));
            end loop;
            if N > 0
              and then not Arenas.Take
                             (Where, T.Exprs.Last_Index,
                              Natural (Moved.Length) * Node'Max_Size_In_Storage_Elements
                              + 2 * K'Length + Arenas.Entry_Overhead)
            then
               Trace (K, 0);
               raise Constraint_Error with "calc(): the arena's table is full";
            end if;
            if (N = 0 and then Base + Natural (Moved.Length) > Max_Nodes)
              or else not T.Nodes.Append (Moved)
            then
               Trace (K, 0);
               raise Constraint_Error with "calc(): the expression table is full";
            end if;
            declare
               Name : Positive := Base + R;
            begin
               if N > 0 then
                  T.Exprs.Append (Base + R);
                  Name := T.Exprs.Last_Index;
               end if;
               T.Roots.Insert (K, Name);
               Trace (K, Arenas.Id (Where, Name));
               return Named (Name);
            end;
         end;
      end;
   end Calc;

   ---------------------------------------------------------------------
   --  Reading
   ---------------------------------------------------------------------

   function Viewport_Unit (Name : String; Unit : out CSS_Unit) return Boolean is
      Skip : constant Natural :=
        (if Name'Length > 2 and then Name (Name'First) in 's' | 'l' | 'd' then 1 else 0);
      Base : String renames Name (Name'First + Skip .. Name'Last);
   begin
      Unit := Px;
      if Base = "vw" or else Base = "vi" then
         Unit := Vw;
      elsif Base = "vh" or else Base = "vb" then
         Unit := Vh;
      elsif Base = "vmin" then
         Unit := Vmin;
      elsif Base = "vmax" then
         Unit := Vmax;
      else
         return False;
      end if;
      return True;
   end Viewport_Unit;

   function Absolute_Unit (Name : String; Px_Per_Unit : out Float) return Boolean is
   begin
      if Name = "in" then
         Px_Per_Unit := 96.0;
      elsif Name = "cm" then
         Px_Per_Unit := 96.0 / 2.54;
      elsif Name = "mm" then
         Px_Per_Unit := 96.0 / 25.4;
      elsif Name = "q" then
         Px_Per_Unit := 96.0 / 101.6;
      elsif Name = "pt" then
         Px_Per_Unit := 96.0 / 72.0;
      elsif Name = "pc" then
         Px_Per_Unit := 16.0;
      else
         Px_Per_Unit := 1.0;
         return False;
      end if;
      return True;
   end Absolute_Unit;

   --  Text read into E, as Parse reads it; False when Parse refuses it
   --  before building a length.
   function Read
     (Text : String;
      E    : out Expr;
      Kind : Dimension_Kind) return Boolean
   is
      S : constant String :=
        Ada.Characters.Handling.To_Lower (Ada.Strings.Fixed.Trim (Text, Ada.Strings.Both));
      P     : Positive := S'First;
      Depth : Natural := 0;
      Refused : exception;

      function At_End return Boolean is (P > S'Last);

      function Is_Space (C : Character) return Boolean is
        (C = ' ' or else C = ASCII.HT or else C = ASCII.LF or else C = ASCII.CR
         or else C = ASCII.FF);

      procedure Skip_Space is
      begin
         while not At_End and then Is_Space (S (P)) loop
            P := P + 1;
         end loop;
      end Skip_Space;

      procedure Expect (C : Character) is
      begin
         Skip_Space;
         if At_End or else S (P) /= C then
            raise Refused;
         end if;
         P := P + 1;
      end Expect;

      function Sum return Expr;

      --  A number, with its unit if it has one.
      function Dimension return Expr is
         Start : constant Positive := P;
         Value : Float;

         function Digit_At (I : Positive) return Boolean is
           (I <= S'Last and then S (I) in '0' .. '9');

         function Takes (Suffix : String) return Boolean is
         begin
            if P + Suffix'Length - 1 <= S'Last
              and then S (P .. P + Suffix'Length - 1) = Suffix
              and then (P + Suffix'Length > S'Last
                        or else S (P + Suffix'Length) not in 'a' .. 'z')
            then
               P := P + Suffix'Length;
               return True;
            end if;
            return False;
         end Takes;
      begin
         if not At_End and then S (P) in '+' | '-' then
            P := P + 1;
         end if;
         if not (Digit_At (P) or else (not At_End and then S (P) = '.' and then Digit_At (P + 1))) then
            raise Refused;
         end if;
         while Digit_At (P) loop
            P := P + 1;
         end loop;
         if not At_End and then S (P) = '.' then
            P := P + 1;
            if not Digit_At (P) then
               raise Refused;
            end if;
            while Digit_At (P) loop
               P := P + 1;
            end loop;
         end if;
         --  An exponent, not the e of em.
         if not At_End and then S (P) = 'e'
           and then (Digit_At (P + 1)
                     or else (P + 1 <= S'Last and then S (P + 1) in '+' | '-'
                              and then Digit_At (P + 2)))
         then
            P := P + 2;
            while Digit_At (P) loop
               P := P + 1;
            end loop;
         end if;

         declare
            use Ada.Strings.Unbounded;
            Image : Unbounded_String := To_Unbounded_String (S (Start .. P - 1));
         begin
            --  Float'Value wants digits on both sides of a point.
            if Element (Image, 1) = '.' then
               Insert (Image, 1, "0");
            elsif Length (Image) > 1 and then Element (Image, 1) in '+' | '-'
              and then Element (Image, 2) = '.'
            then
               Insert (Image, 2, "0");
            end if;
            Value := Float'Value (To_String (Image));
            if not Value'Valid then
               raise Refused;
            end if;
         exception
            when Constraint_Error =>
               raise Refused;
         end;

         if Kind = Resolutions then
            if Takes ("dppx") or else Takes ("x") then return +Px (Value);
            elsif Takes ("dpi") then return +Px (Value / 96.0);
            elsif Takes ("dpcm") then return +Px (Value * 2.54 / 96.0);
            elsif not At_End and then S (P) in 'a' .. 'z' | '%' then
               raise Refused;
            end if;
            return Num (Value);
         end if;

         if not At_End and then S (P) = '%' then
            P := P + 1;
            return +Pct (Value);
         elsif Takes ("pix") then return +Pix (Value);
         elsif Takes ("px") then return +Px (Value);
         elsif Takes ("dip") or else Takes ("dp") then return +Dip (Value);
         elsif Takes ("rem") then return +Root_Em (Value);
         elsif Takes ("em") then return +Em (Value);
         --  Half an em, as Adi.CSS_Parser reads them.
         elsif Takes ("ex") or else Takes ("ch") then return +Em (Value * 0.5);
         elsif not At_End and then S (P) in 'a' .. 'z' then
            declare
               Q : Positive := P;
               U : CSS_Unit;
               Per : Float;
            begin
               while Q <= S'Last and then S (Q) in 'a' .. 'z' loop
                  Q := Q + 1;
               end loop;
               if Absolute_Unit (S (P .. Q - 1), Per) then
                  P := Q;
                  declare
                     Amount : constant Float := Value * Per;
                  begin
                     if not Amount'Valid then
                        raise Refused;
                     end if;
                     return +Px (Amount);
                  end;
               elsif not Viewport_Unit (S (P .. Q - 1), U) then
                  raise Refused;
               end if;
               P := Q;
               return +Length_Value'(Amount => Value, Unit => U);
            end;
         end if;
         return Num (Value);
      end Dimension;

      --  A dimension, a parenthesised sum or one of the four functions.
      function Value return Expr is
         Result : Expr;
      begin
         Skip_Space;
         if At_End then
            raise Refused;
         elsif S (P) /= '(' and then S (P) not in 'a' .. 'z' then
            return Dimension;
         end if;

         Depth := Depth + 1;
         if Depth > Max_Expression_Depth then
            raise Refused;
         end if;
         if S (P) = '(' then
            P := P + 1;
            Result := Sum;
         else
            declare
               Name_Start : constant Positive := P;
            begin
               while not At_End and then S (P) in 'a' .. 'z' loop
                  P := P + 1;
               end loop;
               if At_End or else S (P) /= '(' then
                  raise Refused;
               end if;
               declare
                  Name : String renames S (Name_Start .. P - 1);
               begin
                  P := P + 1;
                  if Name = "calc" then
                     Result := Sum;
                  elsif Name = "min" or else Name = "max" then
                     Result := Sum;
                     loop
                        Skip_Space;
                        exit when At_End or else S (P) /= ',';
                        P := P + 1;
                        Result := (if Name = "min" then Min (Result, Sum) else Max (Result, Sum));
                     end loop;
                  elsif Name = "clamp" then
                     declare
                        Low, Mid : Expr;
                     begin
                        Low := Sum;
                        Expect (',');
                        Mid := Sum;
                        Expect (',');
                        Result := Clamp (Low, Mid, Sum);
                     end;
                  else
                     raise Refused;
                  end if;
               end;
            end;
         end if;
         Expect (')');
         Depth := Depth - 1;
         return Result;
      end Value;

      function Product return Expr is
         Result : Expr := Value;
         Before : Positive;
      begin
         loop
            --  The space before a + or - is the sum's to read.
            Before := P;
            Skip_Space;
            if At_End or else S (P) not in '*' | '/' then
               P := Before;
               exit;
            end if;
            if S (P) = '*' then
               P := P + 1;
               Result := Result * Value;
            else
               P := P + 1;
               Result := Result / Value;
            end if;
         end loop;
         return Result;
      end Product;

      --  + and - between terms take white space on both sides, as CSS
      --  has them, which is what tells them from a number's sign.
      function Sum return Expr is
         Result : Expr := Product;
      begin
         loop
            exit when At_End or else not Is_Space (S (P));
            Skip_Space;
            exit when At_End or else S (P) not in '+' | '-';
            if P = S'Last or else not Is_Space (S (P + 1)) then
               raise Refused;
            end if;
            if S (P) = '+' then
               P := P + 1;
               Result := Result + Product;
            else
               P := P + 1;
               Result := Result - Product;
            end if;
         end loop;
         return Result;
      end Sum;

   begin
      if not Is_Math_Function (S) then
         return False;
      end if;
      E := Value;
      Skip_Space;
      return At_End;
   exception
      when Refused | Constraint_Error =>
         return False;
   end Read;

   function Parse
     (Text : String;
      L    : out Length_Value;
      Kind : Dimension_Kind := Lengths) return Boolean
   is
      E : Expr;
   begin
      L := Zero_Length;
      if not Read (Text, E, Kind) then
         return False;
      end if;
      L := Calc (E);
      return True;
   exception
      when Constraint_Error =>
         L := Zero_Length;
         return False;
   end Parse;

   function Parse_Number (Text : String; Value : out Float) return Boolean is
      E : Expr;

      --  Checked as Evaluate checks: an overflow refuses the whole.
      function Eval (I : Positive) return Float is
         N : constant Node := E.Tree (I);
         R : Float;
      begin
         case N.Kind is
            when Number => R := N.Value;
            when Add    => R := Eval (N.Left) + Eval (N.Right);
            when Sub    => R := Eval (N.Left) - Eval (N.Right);
            when Mul    => R := Eval (N.Left) * Eval (N.Right);
            when Div    =>
               declare
                  D : constant Float := Eval (N.Right);
               begin
                  R := (if D = 0.0 then 0.0 else Eval (N.Left) / D);
               end;
            when Min    => R := Float'Min (Eval (N.Left), Eval (N.Right));
            when Max    => R := Float'Max (Eval (N.Left), Eval (N.Right));
            when Leaf   => raise Constraint_Error;
         end case;
         if not R'Valid then
            raise Constraint_Error;
         end if;
         return R;
      end Eval;
   begin
      Value := 0.0;
      if not Read (Text, E, Lengths) or else E.Tree (Root (E)).Is_Length then
         return False;
      end if;
      Value := Eval (Root (E));
      return True;
   exception
      when Constraint_Error =>
         Value := 0.0;
         return False;
   end Parse_Number;

   ---------------------------------------------------------------------
   --  Using
   ---------------------------------------------------------------------

   function Evaluate
     (L    : Length_Value;
      Leaf : not null access function (Part : Length_Value) return Float)
      return Float
   is
      --  Every step is checked, so an overflow anywhere makes the whole
      --  zero whatever checks the build has.
      T    : Table_Access;
      Root : Natural;

      function Eval (I : Positive) return Float is
         N : constant Node := T.Nodes (I);
      begin
         case N.Kind is
            when Adi.CSS_Calc.Leaf => return Checked (Leaf ((Amount => N.Value, Unit => N.Unit)));
            when Number => return N.Value;
            when Add    => return Checked (Eval (N.Left) + Eval (N.Right));
            when Sub    => return Checked (Eval (N.Left) - Eval (N.Right));
            when Mul    => return Checked (Eval (N.Left) * Eval (N.Right));
            when Div    =>
               declare
                  D : constant Float := Eval (N.Right);
               begin
                  return (if D = 0.0 then 0.0 else Checked (Eval (N.Left) / D));
               end;
            when Min    => return Float'Min (Eval (N.Left), Eval (N.Right));
            when Max    => return Float'Max (Eval (N.Left), Eval (N.Right));
         end case;
      end Eval;
   begin
      if L.Unit /= Calc then
         return Leaf (L);
      end if;
      Locate (L, T, Root);
      if Root = 0 then
         return 0.0;
      end if;
      declare
         R : constant Float := Eval (Root);
      begin
         return (if R'Valid then R else 0.0);
      end;
   exception
      when Constraint_Error =>
         return 0.0;
   end Evaluate;

   function Has_Percent (L : Length_Value) return Boolean is
   begin
      case L.Unit is
         when Pct    => return True;
         when Calc   =>
            declare
               T    : Table_Access;
               Root : Natural;
            begin
               Locate (L, T, Root);
               return Root /= 0 and then T.Nodes (Root).Has_Pct;
            end;
         when others => return False;
      end case;
   end Has_Percent;

   function Plain_Amount (L : Length_Value) return Float is
      function Part (P : Length_Value) return Float is (P.Amount);
   begin
      return Evaluate (L, Part'Access);
   end Plain_Amount;

begin
   Arenas.Add_Release_Hook (Drop_Table'Access);
end Adi.CSS_Calc;
