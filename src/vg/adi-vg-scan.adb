--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Ada.Numerics;

package body Adi.VG.Scan with SPARK_Mode is

   function Lower (C : Character) return Character is
     (if C in 'A' .. 'Z' then Character'Val (Character'Pos (C) + 32) else C);

   procedure Skip_Spaces (S : String; Pos : in out Positive) is
      From : constant Positive := Pos;
   begin
      while Pos <= S'Last and then Is_Space (S (Pos)) loop
         Pos := Pos + 1;
         pragma Loop_Invariant (Pos in From + 1 .. S'Last + 1);
         pragma Loop_Variant (Increases => Pos);
      end loop;
   end Skip_Spaces;

   procedure Skip
     (S : String; Pos : in out Positive; C : Character; Found : out Boolean) is
   begin
      Found := Pos <= S'Last and then S (Pos) = C;
      if Found then
         Pos := Pos + 1;
      end if;
   end Skip;

   procedure Skip_Separator
     (S     : String;
      Pos   : in out Positive;
      Found : out Boolean;
      Mark  : Character := ',') is
   begin
      Skip_Spaces (S, Pos);
      Skip (S, Pos, Mark, Found);
      if Found then
         Skip_Spaces (S, Pos);
      end if;
   end Skip_Separator;

   procedure Skip_Separator (S : String; Pos : in out Positive) is
      Ignored : Boolean;
   begin
      Skip_Separator (S, Pos, Ignored);
   end Skip_Separator;

   --  Word is in S at Pos, whatever follows.
   function Matches (S : String; Pos : Positive; Word : String) return Boolean is
     (Pos <= S'Last
      and then Word'Length <= S'Last - Pos + 1
      and then (for all I in Word'Range =>
                  Lower (S (Pos + (I - Word'First))) = Word (I)))
     with Pre => Is_Place (S, Pos) and then Word'Length in 1 .. 64;

   procedure Skip_Word
     (S : String; Pos : in out Positive; Word : String; Found : out Boolean)
   is
      After : Positive;
   begin
      Found := False;
      if Matches (S, Pos, Word) then
         After := Pos + Word'Length;
         if After > S'Last
           or else S (After) not in '0' .. '9' | 'a' .. 'z' | 'A' .. 'Z' | '-'
         then
            Pos := After;
            Found := True;
         end if;
      end if;
   end Skip_Word;

   function Is_Word (S, Word : String) return Boolean is
     (S'Length = Word'Length
      and then (for all I in Word'Range =>
                  Lower (S (S'First + (I - Word'First))) = Word (I)));

   subtype Real is Long_Float;

   function Value_Of (C : Digit) return Real is
     (Real (Character'Pos (C) - Character'Pos ('0')))
     with Post => Value_Of'Result in 0.0 .. 9.0;

   function Is_Digit (S : String; Pos : Positive) return Boolean is
     (Pos <= S'Last and then S (Pos) in Digit)
     with Pre => Is_Place (S, Pos);

   --  The digits at Pos as a number, Most past it; Pos is after them.
   procedure Digit_Run
     (S : String; Pos : in out Positive; Most : Real; Value : out Real)
     with Pre  => Is_Place (S, Pos) and then Most in 1.0 .. 1.0E30,
          Post => Value in 0.0 .. Most
            and then Pos >= Pos'Old
            and then (Pos = Pos'Old or else Pos <= S'Last + 1)
            and then (if Is_Digit (S, Pos'Old) then Pos > Pos'Old);

   procedure Digit_Run
     (S : String; Pos : in out Positive; Most : Real; Value : out Real)
   is
      From : constant Positive := Pos;
   begin
      Value := 0.0;
      while Is_Digit (S, Pos) loop
         Value := Real'Min (10.0 * Value + Value_Of (S (Pos)), Most);
         Pos := Pos + 1;
         pragma Loop_Invariant (Value in 0.0 .. Most);
         pragma Loop_Invariant (Pos in From + 1 .. S'Last + 1);
         pragma Loop_Variant (Increases => Pos);
      end loop;
   end Digit_Run;

   --  Value, brought within 0 .. 1.0E30, by ten to the Exponent.
   function Scaled (Value : Real; Exponent : Integer) return Real
     with Pre  => Value in 0.0 .. 1.0E30 and then Exponent in -60 .. 60,
          Post => Scaled'Result in 0.0 .. 1.0E30;

   function Scaled (Value : Real; Exponent : Integer) return Real is
      Power : Real := 1.0;
   begin
      for I in 1 .. abs Exponent loop
         Power := Real'Min (Power * 10.0, 1.0E60);
         pragma Loop_Invariant (Power in 1.0 .. 1.0E60);
      end loop;
      return (if Exponent < 0
              then Real'Max (0.0, Real'Min (Value / Power, 1.0E30))
              else Real'Min (Value * Power, 1.0E30));
   end Scaled;

   procedure Number
     (S     : String;
      Pos   : in out Positive;
      Value : out Coordinate;
      Found : out Boolean)
   is
      From      : constant Positive := Pos;
      I         : Positive := Pos;
      Negative  : Boolean := False;
      Magnitude : Real;
      Fraction  : Real := 0.0;
      Divisor   : Real := 1.0;
   begin
      Value := 0.0;
      Found := False;
      if I <= S'Last and then S (I) in '+' | '-' then
         Negative := S (I) = '-';
         I := I + 1;
      end if;
      if not Is_Digit (S, I)
        and then not (I <= S'Last and then S (I) = '.'
                      and then Is_Digit (S, I + 1))
      then
         return;
      end if;

      Digit_Run (S, I, 1.0E30, Magnitude);

      if I <= S'Last and then S (I) = '.' then
         if not Is_Digit (S, I + 1) then
            return;
         end if;
         I := I + 1;
         while Is_Digit (S, I) loop
            --  Later digits no longer count.
            if Divisor < 1.0E17 then
               Fraction := Real'Min (10.0 * Fraction + Value_Of (S (I)), 1.0E18);
               Divisor := Real'Min (10.0 * Divisor, 1.0E18);
            end if;
            I := I + 1;
            pragma Loop_Invariant (Fraction in 0.0 .. 1.0E18);
            pragma Loop_Invariant (Divisor in 1.0 .. 1.0E18);
            pragma Loop_Invariant (I in From + 1 .. S'Last + 1);
            pragma Loop_Variant (Increases => I);
         end loop;
         Magnitude := Real'Min (Magnitude + Fraction / Divisor, 1.0E30);
      end if;

      if I < S'Last and then S (I) in 'e' | 'E'
        and then (Is_Digit (S, I + 1)
                  or else (S (I + 1) in '+' | '-'
                           and then Is_Digit (S, I + 2)))
      then
         declare
            Down     : constant Boolean := S (I + 1) = '-';
            Read     : Real;
            Exponent : Natural range 0 .. 60;
         begin
            I := I + (if S (I + 1) in Digit then 1 else 2);
            Digit_Run (S, I, 60.0, Read);
            Exponent := Natural (Real'Min (Real'Max (Read, 0.0), 60.0));
            Magnitude := Scaled
              (Magnitude,
               (if Down then -Exponent else Exponent));
         end;
      end if;

      Value := Bounded (if Negative then -Magnitude else Magnitude);
      Pos := I;
      Found := True;
   end Number;

   procedure Transform (S : String; M : out Matrix; Valid : out Boolean) is
      Radians : constant := Ada.Numerics.Pi / 180.0;

      subtype Value_Count is Natural range 0 .. 6;
      type Values is array (Positive range 1 .. 6) of Coordinate;

      Pos    : Positive := S'First;
      V      : Values := [others => 0.0];
      Count  : Value_Count;
      Result : Matrix := Identity;
      Comma  : Boolean := False;
      Known  : Boolean;

      --  Word at Pos, then Least or Most numbers in parentheses. Valid is
      --  False past a Word that they do not follow.
      procedure Read
        (Word : String; Least, Most : Value_Count; Known : out Boolean)
        with Pre  => Is_Place (S, Pos) and then Word'Length in 1 .. 64
                     and then Most > 0,
             Post => Pos >= Pos'Old
               and then (Pos = Pos'Old or else Pos <= S'Last + 1)
               and then Known = (Pos > Pos'Old);

      procedure Read
        (Word : String; Least, Most : Value_Count; Known : out Boolean)
      is
         Comma, Found : Boolean;
      begin
         V := [others => 0.0];
         Count := 0;
         Skip_Word (S, Pos, Word, Known);
         if not Known then
            return;
         end if;
         Skip_Separator (S, Pos, Found, '(');
         if not Found then
            Valid := False;
            return;
         end if;
         Comma := False;
         for I in 1 .. Most loop
            pragma Loop_Invariant (Pos in Pos'Loop_Entry .. S'Last + 1);
            Number (S, Pos, V (I), Found);
            exit when not Found;
            Count := I;
            Skip_Separator (S, Pos, Comma);
         end loop;
         Skip (S, Pos, ')', Found);
         if Comma or else not Found or else Count not in Least | Most then
            Valid := False;
         end if;
      end Read;

      procedure Apply (Inner : Matrix) is
      begin
         Result := Multiply (Inner, Result);
      end Apply;

      function Angle return Coordinate is (Bounded (V (1) * Radians));
   begin
      M := Identity;
      Valid := True;
      Skip_Spaces (S, Pos);
      while Pos <= S'Last loop
         pragma Loop_Invariant (Pos >= S'First and then Valid);
         pragma Loop_Variant (Increases => Pos);
         Read ("matrix", 6, 6, Known);
         if Known then
            Apply ((V (1), V (2), V (3), V (4), V (5), V (6)));
         else
            Read ("translate", 1, 2, Known);
            if Known then
               Apply (Translation (V (1), V (2)));
            end if;
         end if;
         if not Known then
            Read ("scale", 1, 2, Known);
            if Known then
               Apply (Scaling (V (1), (if Count = 2 then V (2) else V (1))));
            end if;
         end if;
         if not Known then
            Read ("rotate", 1, 3, Known);
            if Known then
               --  About a point, the origin without one.
               Apply (Translation (V (2), V (3)));
               Apply (Rotation (Angle));
               Apply (Translation (-V (2), -V (3)));
            end if;
         end if;
         if not Known then
            Read ("skewx", 1, 1, Known);
            if Known then
               Apply (Shearing (Angle, 0.0));
            end if;
         end if;
         if not Known then
            Read ("skewy", 1, 1, Known);
            if Known then
               Apply (Shearing (0.0, Angle));
            end if;
         end if;
         if not Known or else not Valid then
            Valid := False;
            return;
         end if;
         Skip_Separator (S, Pos, Comma);
      end loop;
      Valid := not Comma;
      if Valid then
         M := Result;
      end if;
   end Transform;

end Adi.VG.Scan;
