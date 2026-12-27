--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

--  Reading the attribute values of SVG: every call reads S from Pos on,
--  and leaves Pos past what it took, S'Last + 1 at the end. Unless a
--  comment says otherwise, Pos is unmoved when Found is False.
package Adi.VG.Scan with SPARK_Mode, Always_Terminates is

   --  What every call needs of Pos.
   function Is_Place (S : String; Pos : Positive) return Boolean is
     (S'Last < Positive'Last and then Pos >= S'First);

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF);

   subtype Digit is Character range '0' .. '9';

   procedure Skip_Spaces (S : String; Pos : in out Positive)
     with Pre => Is_Place (S, Pos), Post => Pos >= Pos'Old
       and then (Pos = Pos'Old or else Pos <= S'Last + 1);

   procedure Skip
     (S : String; Pos : in out Positive; C : Character; Found : out Boolean)
     with Pre => Is_Place (S, Pos), Post => Pos >= Pos'Old
       and then (Pos = Pos'Old or else Pos <= S'Last + 1)
       and then Found = (Pos > Pos'Old);

   --  White space holding at most one Mark: Found when Mark was there.
   procedure Skip_Separator
     (S     : String;
      Pos   : in out Positive;
      Found : out Boolean;
      Mark  : Character := ',')
     with Pre => Is_Place (S, Pos), Post => Pos >= Pos'Old
       and then (Pos = Pos'Old or else Pos <= S'Last + 1);
   procedure Skip_Separator (S : String; Pos : in out Positive)
     with Pre => Is_Place (S, Pos), Post => Pos >= Pos'Old
       and then (Pos = Pos'Old or else Pos <= S'Last + 1);

   --  Word, a lower-case one, in any case, not followed by a letter, a
   --  digit or `-`.
   procedure Skip_Word
     (S : String; Pos : in out Positive; Word : String; Found : out Boolean)
     with Pre => Is_Place (S, Pos) and then Word'Length in 1 .. 64,
          Post => Pos >= Pos'Old
       and then (Pos = Pos'Old or else Pos <= S'Last + 1)
       and then Found = (Pos > Pos'Old);

   --  S is Word, a lower-case one, in any case.
   function Is_Word (S, Word : String) return Boolean;

   --  A number of SVG 2 9.3.9, brought within Max_Magnitude. An `e` that
   --  no digit follows is left, a unit's first letter.
   procedure Number
     (S     : String;
      Pos   : in out Positive;
      Value : out Coordinate;
      Found : out Boolean)
     with Pre => Is_Place (S, Pos), Post => Pos >= Pos'Old
       and then (Pos = Pos'Old or else Pos <= S'Last + 1)
       and then Found = (Pos > Pos'Old);

   --  An SVG transform list (SVG 2 8.5), the whole of S: False, and M
   --  Identity, when it is not one.
   procedure Transform (S : String; M : out Matrix; Valid : out Boolean)
     with Pre => S'First >= 1 and then S'Last < Positive'Last;

end Adi.VG.Scan;
