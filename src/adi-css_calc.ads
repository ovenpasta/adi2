--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles; use Adi.CSS_Styles;

private with Ada.Containers.Vectors;

--  calc(), min(), max() and clamp() lengths: + - * / over lengths,
--  percentages and numbers, nested. An expression in a single unit is
--  that length; any other is kept in a table shared by every style and
--  named by a length in the Calc unit, evaluated when it is converted.
--  The table keeps each expression once and is never emptied; past
--  Max_Nodes it takes no more. Like the style value stores, it is for
--  the task that loads styles.
--
--  Ada builds one with Expr: Calc (+Pct (100.0) - (+Px (16.0))) is
--  calc(100% - 16px), the length Parse reads from that text.
package Adi.CSS_Calc is

   ---------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ---------------------------------------------------------------------

   --  Nodes the global table holds at most; past it Calc and Parse
   --  refuse. An arena's table holds what the arena's budget pays for.
   Max_Nodes : constant := 2 ** 20;
   --  Nodes one expression holds: past it the expression is refused. A
   --  tree of this many is at most half as deep, which bounds the
   --  recursion that folds, evaluates and prints it.
   Max_Expression_Nodes : constant := 256;
   --  Parentheses and functions Parse reads one inside another: past it
   --  the text is refused.
   Max_Expression_Depth : constant := 32;

   ---------------------------------------------------------------------
   --  Building
   ---------------------------------------------------------------------

   --  An expression being built, a length or a number. Each operation
   --  is typed as CSS types it: lengths add to lengths and numbers to
   --  numbers, a product has a number in it, and a quotient divides by
   --  a number other than a literal zero. One that is not, or one past
   --  Max_Expression_Nodes nodes, raises Constraint_Error.
   type Expr is private;

   --  A length, an expression in the Calc unit among them.
   function "+" (L : Length_Value) return Expr;
   function Num (V : Float) return Expr;

   function "+" (A, B : Expr) return Expr;
   function "-" (A, B : Expr) return Expr;
   function "*" (A, B : Expr) return Expr;
   function "/" (A, B : Expr) return Expr;
   function Min (A, B : Expr) return Expr;
   function Max (A, B : Expr) return Expr;
   --  max(Low, min(Value, High)).
   function Clamp (Low, Value, High : Expr) return Expr;

   --  E as a length: folded, or kept in the table. Constraint_Error for
   --  a number, for a fold no Float holds, and once the table is full.
   function Calc (E : Expr) return Length_Value;

   ---------------------------------------------------------------------
   --  Reading
   ---------------------------------------------------------------------

   --  Text names one of the four functions, whatever it holds.
   function Is_Math_Function (Text : String) return Boolean;

   --  Text, the whole value: calc(...), min(...), max(...) or
   --  clamp(...), built as Expr builds it. False for anything else, for
   --  what Expr refuses, past Max_Expression_Depth levels of nesting,
   --  and once the table is full.
   --  The dimensions Parse reads: lengths and percentages, or
   --  resolutions (dppx, x, dpi, dpcm), which come back as a length in
   --  px whose amount is dppx.
   type Dimension_Kind is (Lengths, Resolutions);

   function Parse
     (Text : String;
      L    : out Length_Value;
      Kind : Dimension_Kind := Lengths) return Boolean;

   --  Name, a unit, as a viewport-percentage one (CSS Values 4 6.1.2):
   --  vw, vh, vmin, vmax, vi, vb, each also with an s, l or d before it.
   --  Adi's viewports are never resized by UI chrome, so the small,
   --  large and dynamic ones are the viewport itself; its writing mode is
   --  horizontal, so vi is vw and vb vh. False for any other name.
   function Viewport_Unit (Name : String; Unit : out CSS_Unit) return Boolean;

   --  Name, a lower-case unit, as an absolute length (CSS Values 4 6.2):
   --  the px one of it holds, 1in being 96px, 2.54cm, 25.4mm, 101.6q,
   --  72pt and 6pc. False for any other name.
   function Absolute_Unit (Name : String; Px_Per_Unit : out Float) return Boolean;

   --  Text, the whole value, as Parse reads it, when it is a number
   --  rather than a length: its value. False otherwise, and for a result
   --  or a step no Float holds. A division by zero counts as zero.
   function Parse_Number (Text : String; Value : out Float) return Boolean;

   ---------------------------------------------------------------------
   --  Using
   ---------------------------------------------------------------------

   --  L in pixels, Leaf converting each length in it, which is never in
   --  the Calc unit. A length in another unit is Leaf (L). A division by
   --  zero counts as zero, as it does when one unit folds; a result no
   --  Float holds counts as zero too.
   function Evaluate
     (L    : Length_Value;
      Leaf : not null access function (Part : Length_Value) return Float)
      return Float;

   --  L depends on the size it is a percentage of: a percentage, or an
   --  expression holding one.
   function Has_Percent (L : Length_Value) return Boolean;

   --  L's number, read without its unit, as code that takes a length's
   --  number for pixels reads it: an expression with each of its own
   --  lengths read so.
   function Plain_Amount (L : Length_Value) return Float;

   --  L in CSS: "calc(100% - 20px)" for an expression.
   function Image (L : Length_Value) return String;

   --  Nodes the table holds now.
   function Node_Count return Natural;

   --  The storage the table holds: the node vector's capacity, and the
   --  index from an expression's text to its root, keys among it.
   --  Allocator headers are not in it. It walks the index.
   function Node_Bytes return Natural;

private

   --  The nodes and expressions arena Arena's table holds (the global
   --  table's for 0; zero for an arena holding none): instrumentation a
   --  test reads (Adi.CSS_Calc.Testing).
   procedure Table_Figures (Arena : Natural; Nodes, Expressions : out Natural);

   subtype Plain_Unit is CSS_Unit range Px .. Pix;

   type Node_Kind is (Leaf, Number, Add, Sub, Mul, Div, Min, Max);

   --  Left and Right are node indices: in the table, or in the tree an
   --  Expr holds.
   type Node is record
      Kind        : Node_Kind := Number;
      Value       : Float := 0.0;
      Unit        : Plain_Unit := Px;
      Left, Right : Natural := 0;
      --  A length, a percentage among them; else a number.
      Is_Length   : Boolean := False;
      Has_Pct     : Boolean := False;
   end record;

   package Node_Vectors is new Ada.Containers.Vectors (Positive, Node);

   --  Its root is its last node.
   type Expr is record
      Tree : Node_Vectors.Vector;
   end record;

end Adi.CSS_Calc;
