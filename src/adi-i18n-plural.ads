--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package Adi.I18N.Plural with SPARK_Mode, Always_Terminates is

   ---------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ---------------------------------------------------------------------

   --  Parentheses, '!' and ternaries a formula nests: past it the
   --  formula is invalid.
   Max_Nesting : constant := 32;

   --  What a formula comes to: its value, or that it is not one.
   type Evaluation (Valid : Boolean := False) is record
      case Valid is
         when True  => Value : Natural;
         when False => null;
      end case;
   end record;

   --  A gettext plural formula at N: the plural form's index. The
   --  formula is C-like: integer literals, the variable n, the operators
   --  ! % * + - < > <= >= == != && ||, the ternary ? : and parentheses.
   --  Invalid: one with anything but n, a number or a parenthesis where
   --  an operand is due, the empty one among them; one that nests past
   --  Max_Nesting; one that holds a value past Natural'Last. What
   --  follows a whole expression is not read, and a missing ')' or ':'
   --  passes: "n foo" and "n/10" are n, "(n != 1" is n != 1.
   function Evaluate (Formula : String; N : Natural) return Evaluation
   with Pre => Formula'Last < Positive'Last;

end Adi.I18N.Plural;
