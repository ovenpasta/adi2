--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Bidi_Data; use Adi.Bidi_Data;
with Adi.Heap_Arrays;

--  The Unicode Bidirectional Algorithm (UAX #9) over a paragraph of code
--  points or of bidi classes: its embedding level (P2, P3, or given:
--  HL1), explicit levels and directions (X1 to X10, isolates among
--  them), weak types (W1 to W7), paired brackets and neutrals (N0 to
--  N2), implicit levels (I1, I2); then, per line, the levels of
--  trailing white space reset (L1) and the visual order (L2). Mirrored
--  glyphs (L4) are the shaper's: HarfBuzz mirrors in right-to-left runs.
--
--  The work is linear in the paragraph's length, bracket pairs taking at
--  most Max_Bracket_Depth times it, and every array it keeps is on the
--  heap; nothing recurses. Classes come from Adi.Bidi_Data, generated
--  from the Unicode Character Database.
package Adi.Bidi.Algorithm with SPARK_Mode, Always_Terminates is

   ---------------------------------------------------------------------------
   --  Limits (UAX #9 BD2, BD16)
   ---------------------------------------------------------------------------

   --  Explicit embedding depth: an embedding, override or isolate that
   --  would go deeper overflows and leaves the level as it is.
   Max_Depth : constant := 125;

   --  Opening brackets waiting for their pair at once: past it, the rest
   --  of the isolating run sequence pairs no brackets.
   Max_Bracket_Depth : constant := 63;

   ---------------------------------------------------------------------------

   --  I1 and I2 raise an explicit level, Max_Depth at most, to
   --  Max_Depth + 1 at most.
   subtype Level is Natural range 0 .. Max_Depth + 1;

   type Level_Array is array (Positive range <>) of Level;
   type Class_Array is array (Positive range <>) of Bidi_Class;
   type Code_Array  is array (Positive range <>) of Code_Point;
   type Index_Array is array (Positive range <>) of Positive;

   --  Their holders are controlled: outside SPARK.
   package Heap with SPARK_Mode => Off is
      package Level_Arrays is new Adi.Heap_Arrays (Level, Level_Array, 0);
      package Class_Arrays is new Adi.Heap_Arrays (Bidi_Class, Class_Array, L);
      package Code_Arrays  is new Adi.Heap_Arrays (Code_Point, Code_Array, 0);
      package Index_Arrays is new Adi.Heap_Arrays (Positive, Index_Array, 1);
   end Heap;
   package Level_Arrays renames Heap.Level_Arrays;
   package Class_Arrays renames Heap.Class_Arrays;
   package Code_Arrays  renames Heap.Code_Arrays;
   package Index_Arrays renames Heap.Index_Arrays;

   --  The paragraph's direction: given (HL1) or by its first strong
   --  character (P2, P3), left-to-right without one.
   type Paragraph_Direction is (Auto, Given_LTR, Given_RTL);

   function Class_Of (Code : Code_Point) return Bidi_Class;

   --  The classes X9 removes: their level is not the algorithm's.
   function Is_Removed (Class : Bidi_Class) return Boolean is
     (Class in RLE | LRE | RLO | LRO | PDF | BN);

   --  The levels of Codes, a paragraph: Levels'Range is Codes'Range.
   --  A paragraph separator (B) ends one paragraph and starts another,
   --  each resolved with Direction (P1). A character X9 removes takes the
   --  level of the character before it, the paragraph's for the first.
   --  Para is the first paragraph's level.
   procedure Resolve
     (Codes     : Code_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   with Pre => Levels'First = Codes'First and then Levels'Last = Codes'Last
               and then Codes'Last < Positive'Last;

   --  As Resolve, from classes alone: no bracket pairs (N0).
   procedure Resolve_Classes
     (Classes   : Class_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   with Pre => Levels'First = Classes'First and then Levels'Last = Classes'Last
               and then Classes'Last < Positive'Last;

   --  L1 over a line, Classes and Levels its characters' original classes
   --  and resolved levels: segment and paragraph separators, and the
   --  white space and isolate formatting characters before them or at the
   --  line's end, take the paragraph level Para. Characters X9 removes
   --  count as white space there.
   procedure Reset_Whitespace
     (Classes : Class_Array;
      Para    : Level;
      Levels  : in out Level_Array)
   with Pre => Levels'First = Classes'First and then Levels'Last = Classes'Last;

   --  L2 over a line: Order (K) is the index into Levels of the character
   --  shown K-th from the left. Order'Range is Levels'Range.
   procedure Visual_Order
     (Levels : Level_Array;
      Order  : out Index_Array)
   with Relaxed_Initialization => Order,
        Pre  => Order'First = Levels'First and then Order'Last = Levels'Last
                and then Levels'Last < Positive'Last,
        Post => Order'Initialized;

end Adi.Bidi.Algorithm;
