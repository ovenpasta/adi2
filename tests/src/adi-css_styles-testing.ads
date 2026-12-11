--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Adi.CSS_Parser;
with Adi.CSS_Styles.Rule_Pools;

--  Instrumentation the tests need and applications do not.
package Adi.CSS_Styles.Testing is

   --  Called on every intern that reaches a style store, in a
   --  development build, once the store has answered: the store's key
   --  in perf_stats' style_stores (Store_Statistics.Store_Key for a
   --  value store, else "text", "gradients", "dash_arrays" or "calc"),
   --  the value's digest, and the index answered, zero for a refusal; a
   --  calc() expression's index is its root node in the global table,
   --  its number in an arena's. A value held in the
   --  reference, or a calc() folded to a length, reaches no store and
   --  is not reported; neither is a lookup that interns nothing
   --  (Line_Fits). Two builds interning the same values in the same
   --  order report the same sequence.
   type Intern_Trace is access procedure
     (Store : String; Digest : Ada.Containers.Hash_Type; Index : Natural);

   --  Null stops the trace.
   procedure Set_Intern_Trace (Trace : Intern_Trace);

   --  R's 32 bits, for a test of the reference layout.
   function Bits (R : Value_Ref) return Long_Long_Integer;
   --  The reference with those bits.
   function Ref_Of_Bits (Bits : Long_Long_Integer) return Value_Ref;

   ---------------------------------------------------------------------
   --  Value arenas (Adi.Value_Arenas, private to the library), for
   --  tests: an arena by number, 0 the global stores, -1 the scope's.
   ---------------------------------------------------------------------

   type Arena is range -1 .. 1_023;
   Global : constant Arena := 0;

   function Max_Arena_Values return Natural;
   function Max_Arena_Bytes return Natural;
   function Max_Live_Arenas return Natural;

   function Open return Arena;
   procedure Release (A : in out Arena);
   function Is_Open (A : Arena) return Boolean;
   function Live_Arenas return Natural;
   --  The entries A's stores hold: value-store entries, texts, gradients
   --  and dash lists. Not calc() nodes, which Value_Bytes charges.
   function Value_Count (A : Arena) return Natural;
   function Value_Bytes (A : Arena) return Natural;
   --  A's text store, Global's the global one: texts, index entries and
   --  characters.
   procedure Text_Figures (A : Arena; Count, Keys, Chars : out Natural);
   function Refused (A : Arena) return Natural;

   function Arena_Of (R : Value_Ref) return Arena;
   function Arena_Of (Id : CSS_Text_Id) return Arena;
   function Arena_Of (Id : Paint_Id) return Arena;
   function Arena_Of (Id : Dash_Array_Id) return Arena;
   function Arena_Of (Id : Grid_Lines_Id) return Arena;
   function Arena_Of (Id : Grid_Tracks_Id) return Arena;
   function Arena_Of (L : Length_Value) return Arena;
   function Arena_Of (G : Gradient_Id) return Arena;

   --  G's index in its store, global or its arena's.
   function Gradient_Index (G : Gradient_Id) return Natural;

   --  Whether a slot of L names a value in an arena.
   function Names_Arena (L : Rule_Slots) return Boolean;

   function Target return Arena;
   procedure Enter (A : Arena; Saved : out Arena);
   procedure Leave (Saved : Arena);

   --  Adi.Value_Arenas.Writers.
   procedure Load_Rules
     (Sheet : in out Adi.CSS_Parser.Rule_Sheet; CSS : String;
      Success : out Boolean; Into : Arena);
   function Declaration_Slots (Name, Value : String; Into : Arena) return Rule_Slots;
   function Resolve (L : Rule_Slots; Into : Arena) return Resolved_Style;
   procedure Add
     (Pool : in out Rule_Pools.Rule_Pool; L : Rule_Slots;
      Span : out Rule_Pools.Rule_Span; Into : Arena);
   procedure Use_Current_Color (Style : in out Resolved_Style; Into : Arena);
   function Paint_URL (Reference : String; Into : Arena) return Paint_Id;
   function Dashes (Lengths : Dash_Lengths; Into : Arena) return Dash_Array_Id;
   function Parse_Calc (Text : String; L : out Length_Value; Into : Arena) return Boolean;

   --  The index a calc() length of an arena carries (its expression's
   --  number), zero for any other length; and the length carrying Index
   --  in A, whether A holds it or not.
   function Calc_Index (L : Length_Value) return Natural;
   function Calc_Length (A : Arena; Index : Natural) return Length_Value
   with Pre => A /= Global and then Index < 2 ** 20;

end Adi.CSS_Styles.Testing;
