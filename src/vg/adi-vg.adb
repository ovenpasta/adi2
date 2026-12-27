--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Ada.Numerics.Elementary_Functions;

package body Adi.VG with SPARK_Mode is

   subtype U32 is Interfaces.Unsigned_32;
   use type U32;
   use all type Interfaces.Unsigned_32;

   use Ada.Numerics.Elementary_Functions;

   function Union (L, R : Rect) return Rect is
   begin
      if not Is_Valid (L) then
         return R;
      elsif not Is_Valid (R) then
         return L;
      end if;
      declare
         X : constant Float := Float'Min (L.X, R.X);
         Y : constant Float := Float'Min (L.Y, R.Y);
      begin
         return (X, Y,
                 Bounded (Float'Max (L.X + L.W, R.X + R.W) - X),
                 Bounded (Float'Max (L.Y + L.H, R.Y + R.H) - Y));
      end;
   end Union;

   function Rotation (Angle : Coordinate) return Matrix is
      C : constant Float := Cos (Angle);
      S : constant Float := Sin (Angle);
   begin
      return (C, S, -S, C, 0.0, 0.0);
   end Rotation;

   --  Bounded where the cosine nears 0.
   function Bounded_Tan (Angle : Coordinate) return Coordinate is
      C : constant Long_Float := Long_Float (Cos (Angle));
      S : constant Long_Float := Long_Float (Sin (Angle));
   begin
      return (if abs C < 1.0E-30 then 0.0 else Bounded (S / C));
   end Bounded_Tan;

   function Shearing (X, Y : Coordinate) return Matrix is
     ((1.0, Bounded_Tan (Y), Bounded_Tan (X), 1.0, 0.0, 0.0));

   function Multiply (Inner, Outer : Matrix) return Matrix is
     ((A => Bounded (Inner.A * Outer.A + Inner.B * Outer.C),
       B => Bounded (Inner.A * Outer.B + Inner.B * Outer.D),
       C => Bounded (Inner.C * Outer.A + Inner.D * Outer.C),
       D => Bounded (Inner.C * Outer.B + Inner.D * Outer.D),
       E => Bounded (Inner.E * Outer.A + Inner.F * Outer.C + Outer.E),
       F => Bounded (Inner.E * Outer.B + Inner.F * Outer.D + Outer.F)));

   --  Doubles: exact, and never 0 for want of range. An entry of a matrix,
   --  and what two products of two make.
   subtype Real is Long_Float;
   subtype Matrix_Entry is Real range -Max_Magnitude .. Max_Magnitude;
   subtype Product is Real range -1.0E31 .. 1.0E31;

   --  W X - Y Z.
   function Difference (W, X, Y, Z : Matrix_Entry) return Product is
     (W * X - Y * Z);

   function Determinant (M : Matrix) return Product is
     (Difference (Real (M.A), Real (M.D), Real (M.B), Real (M.C)));

   function Is_Invertible (M : Matrix) return Boolean is
     (abs Determinant (M) >= 1.0E-37);

   function Inverse (M : Matrix) return Matrix is
      subtype Divisor is Real range 1.0E-37 .. 1.0E31;

      function Reciprocal (D : Divisor) return Real is (1.0 / D)
        with Post => Reciprocal'Result in 0.0 .. 1.0E38;
      function Quotient (N : Product; D : Divisor) return Coordinate is
        (Bounded (N * Reciprocal (D)));

      Det  : constant Product := Determinant (M);
      Size : constant Divisor := abs Det;

      function Over_Det (N : Product) return Coordinate is
        (Quotient ((if Det > 0.0 then N else -N), Size));

      A : constant Matrix_Entry := Real (M.A);
      B : constant Matrix_Entry := Real (M.B);
      C : constant Matrix_Entry := Real (M.C);
      D : constant Matrix_Entry := Real (M.D);
      E : constant Matrix_Entry := Real (M.E);
      F : constant Matrix_Entry := Real (M.F);
   begin
      return (A => Over_Det (D),
              B => Over_Det (-B),
              C => Over_Det (-C),
              D => Over_Det (A),
              E => Over_Det (Difference (C, F, D, E)),
              F => Over_Det (Difference (B, E, A, F)));
   end Inverse;

   function Least (L, R : Coordinate) return Coordinate is (if L < R then L else R);
   function Greatest (L, R : Coordinate) return Coordinate is (if L > R then L else R);

   function Map (M : Matrix; R : Rect) return Rect is
      P1 : constant Point := Map (M, Point'(R.X, R.Y));
      P2 : constant Point := Map (M, Point'(Bounded (R.X + R.W), R.Y));
      P3 : constant Point := Map (M, Point'(Bounded (R.X + R.W), Bounded (R.Y + R.H)));
      P4 : constant Point := Map (M, Point'(R.X, Bounded (R.Y + R.H)));
      L  : constant Point := (Least (Least (P1.X, P2.X), Least (P3.X, P4.X)),
                              Least (Least (P1.Y, P2.Y), Least (P3.Y, P4.Y)));
      H  : constant Point := (Greatest (Greatest (P1.X, P2.X), Greatest (P3.X, P4.X)),
                              Greatest (Greatest (P1.Y, P2.Y), Greatest (P3.Y, P4.Y)));
   begin
      return (L.X, L.Y, Bounded (H.X - L.X), Bounded (H.Y - L.Y));
   end Map;

   function Premultiplied (P : U32) return U32 is
      A : constant U32 := Shift_Right (P, 24);
   begin
      if A = 255 then
         return P;
      end if;
      return Shift_Left (A, 24)
        or Shift_Left ((Shift_Right (P, 16) and 255) * A / 255, 16)
        or Shift_Left ((Shift_Right (P, 8) and 255) * A / 255, 8)
        or (P and 255) * A / 255;
   end Premultiplied;

   function Straight (P : U32) return U32 is
      A : constant U32 := Shift_Right (P, 24);

      function Divided (V : U32) return U32 is
        (U32'Min (255, ((V and 255) * 255 + A / 2) / A))
        with Pre => A > 0;
   begin
      if A = 255 then
         return P;
      elsif A = 0 then
         return 0;
      end if;
      return Shift_Left (A, 24)
        or Shift_Left (Divided (Shift_Right (P, 16)), 16)
        or Shift_Left (Divided (Shift_Right (P, 8)), 8)
        or Divided (P);
   end Straight;

end Adi.VG;
