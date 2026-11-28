--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.CSS_Calc;

package body Adi.CSS_Color is

   use Adi.CSS_Styles;

   subtype Real is Long_Float;

   --  libm, as Python's math module calls it: tools/css_color.py rounds
   --  alike.
   function Pow (X, Y : Real) return Real
     with Import, Convention => C, External_Name => "pow";
   function Sin (X : Real) return Real
     with Import, Convention => C, External_Name => "sin";
   function Cos (X : Real) return Real
     with Import, Convention => C, External_Name => "cos";
   function Atan2 (Y, X : Real) return Real
     with Import, Convention => C, External_Name => "atan2";
   function Sqrt (X : Real) return Real
     with Import, Convention => C, External_Name => "sqrt";

   --  Steps the gamut-mapping search takes at most.
   Max_Map_Steps : constant := 64;

   --  Each constant is the double tools/css_color.py computes or
   --  writes, as the shortest literal reading back as it.
   Pi : constant Real := 3.141592653589793;

   D50_X : constant Real := 0.9642956764295677;
   D50_Z : constant Real := 0.8251046025104602;
   Epsilon : constant Real := 0.008856451679035631;  --  216/24389
   Kappa   : constant Real := 903.2962962962963;     --  24389/27

   One_Third : constant Real := 0.3333333333333333;
   Inv_Gamma : constant Real := 0.4166666666666667;   --  1/2.4

   --  CSS Color 4 §13.2.
   JND         : constant Real := 0.02;
   Map_Epsilon : constant Real := 0.0001;

   type Matrix is array (1 .. 3, 1 .. 3) of Real;
   type Triple is array (1 .. 3) of Real;

   Lin_To_XYZ : constant Matrix :=
     [[0.4123907992659595, 0.35758433938387796, 0.1804807884018343],
      [0.21263900587151036, 0.7151686787677559, 0.07219231536073371],
      [0.01933081871559185, 0.11919477979462599, 0.9505321522496606]];
   XYZ_To_Lin : constant Matrix :=
     [[3.2409699419045213, -1.5373831775700935, -0.4986107602930033],
      [-0.9692436362808798, 1.8759675015077206, 0.04155505740717561],
      [0.05563007969699361, -0.20397695888897657, 1.0569715142428786]];
   D65_To_D50 : constant Matrix :=
     [[1.0479297925449969, 0.022946870601609652, -0.05019226628920524],
      [0.02962780877005599, 0.9904344267538799, -0.017073799063418826],
      [-0.009243040646204504, 0.015055191490298152, 0.7518742814281371]];
   D50_To_D65 : constant Matrix :=
     [[0.955473421488075, -0.02309845494876471, 0.06325924320057072],
      [-0.0283697093338637, 1.0099953980813041, 0.021041441191917323],
      [0.012314014864481998, -0.020507649298898964, 1.330365926242124]];
   XYZ_To_LMS : constant Matrix :=
     [[0.819022437996703, 0.3619062600528904, -0.1288737815209879],
      [0.0329836539323885, 0.9292868615863434, 0.0361446663506424],
      [0.0481771893596242, 0.2642395317527308, 0.6335478284694309]];
   LMS_To_OKLab : constant Matrix :=
     [[0.210454268309314, 0.7936177747023054, -0.0040720430116193],
      [1.9779985324311684, -2.42859224204858, 0.450593709617411],
      [0.0259040424655478, 0.7827717124575296, -0.8086757549230774]];
   LMS_To_XYZ : constant Matrix :=
     [[1.2268798758459243, -0.5578149944602171, 0.2813910456659647],
      [-0.0405757452148008, 1.112286803280317, -0.0717110580655164],
      [-0.0763729366746601, -0.4214933324022432, 1.5869240198367816]];
   OKLab_To_LMS : constant Matrix :=
     [[1.0, 0.3963377773761749, 0.2158037573099136],
      [1.0, -0.1055613458156586, -0.0638541728258133],
      [1.0, -0.0894841775298119, -1.2914855480194092]];

   type Space is
     (Srgb, Srgb_Linear, Hsl, Hwb, Lab, Lch, Oklab, Oklch, Xyz_D50, Xyz_D65);
   subtype Rgb_Family is Space range Srgb .. Hwb;

   function Is_Polar (S : Space) return Boolean is
     (S in Hsl | Hwb | Lch | Oklch);

   --  Where a polar space keeps its hue.
   function Hue_Index (S : Space) return Positive is
     (if S in Hsl | Hwb then 1 else 3);

   --  Analogous components (CSS Color 4 §13.4).
   type Category is
     (No_Category, Red, Green, Blue, Hue, Colorfulness, Lightness,
      Opp_A, Opp_B);
   type Categories is array (1 .. 3) of Category;

   function Categories_Of (S : Space) return Categories is
     (case S is
         when Srgb | Srgb_Linear | Xyz_D50 | Xyz_D65 => [Red, Green, Blue],
         when Hsl           => [Hue, Colorfulness, Lightness],
         when Hwb           => [Hue, No_Category, No_Category],
         when Lab | Oklab   => [Lightness, Opp_A, Opp_B],
         when Lch | Oklch   => [Lightness, Colorfulness, Hue]);

   --  4 is the alpha.
   type Flags is array (1 .. 4) of Boolean;

   type Color is record
      In_Space      : Space   := Srgb;
      C             : Triple  := [others => 0.0];
      Alpha         : Real    := 1.0;
      Missing       : Flags   := [others => False];
      Alpha_Written : Boolean := False;
   end record;

   ---------------------------------------------------------------------
   --  Arithmetic, as tools/css_color.py writes it
   ---------------------------------------------------------------------

   function Mul (M : Matrix; V : Triple) return Triple is
     [M (1, 1) * V (1) + M (1, 2) * V (2) + M (1, 3) * V (3),
      M (2, 1) * V (1) + M (2, 2) * V (2) + M (2, 3) * V (3),
      M (3, 1) * V (1) + M (3, 2) * V (2) + M (3, 3) * V (3)];

   function Cbrt (X : Real) return Real is
     (if X < 0.0 then -Pow (-X, One_Third) else Pow (X, One_Third));

   function Hue_Mod (H : Real) return Real is
      R : constant Real := H - 360.0 * Real'Floor (H / 360.0);
   begin
      return (if R >= 360.0 then 0.0 else R);
   end Hue_Mod;

   function Lin (V : Real) return Real is
      A : constant Real := (if V < 0.0 then -V else V);
      R : constant Real :=
        (if A <= 0.04045 then A / 12.92 else Pow ((A + 0.055) / 1.055, 2.4));
   begin
      return (if V < 0.0 then -R else R);
   end Lin;

   function Gam (V : Real) return Real is
      A : constant Real := (if V < 0.0 then -V else V);
      R : constant Real :=
        (if A > 0.0031308 then 1.055 * Pow (A, Inv_Gamma) - 0.055 else 12.92 * A);
   begin
      return (if V < 0.0 then -R else R);
   end Gam;

   function Lin3 (V : Triple) return Triple is [Lin (V (1)), Lin (V (2)), Lin (V (3))];
   function Gam3 (V : Triple) return Triple is [Gam (V (1)), Gam (V (2)), Gam (V (3))];

   function Clip (V : Real) return Real is
     (if V >= 1.0 then 1.0 elsif V >= 0.0 then V else 0.0);

   function Clip3 (V : Triple) return Triple is [Clip (V (1)), Clip (V (2)), Clip (V (3))];

   function Max3 (V : Triple) return Real is
      M : Real := V (1);
   begin
      if V (2) > M then
         M := V (2);
      end if;
      if V (3) > M then
         M := V (3);
      end if;
      return M;
   end Max3;

   function Min3 (V : Triple) return Real is
      M : Real := V (1);
   begin
      if V (2) < M then
         M := V (2);
      end if;
      if V (3) < M then
         M := V (3);
      end if;
      return M;
   end Min3;

   function Hsl_To_Rgb (Hue, Sat, Light : Real) return Triple is
      H : constant Real := Hue_Mod (Hue);
      S : constant Real := Sat / 100.0;
      L : constant Real := Light / 100.0;

      function F (N : Real) return Real is
         K0 : constant Real := N + H / 30.0;
         K  : constant Real := K0 - 12.0 * Real'Floor (K0 / 12.0);
         A  : constant Real := S * (if L < 1.0 - L then L else 1.0 - L);
         M  : Real := K - 3.0;
      begin
         if 9.0 - K < M then
            M := 9.0 - K;
         end if;
         if 1.0 < M then
            M := 1.0;
         end if;
         if M < -1.0 then
            M := -1.0;
         end if;
         return L - A * M;
      end F;
   begin
      return [F (0.0), F (8.0), F (4.0)];
   end Hsl_To_Rgb;

   function Rgb_To_Hsl (V : Triple) return Triple is
      R  : constant Real := V (1);
      G  : constant Real := V (2);
      B  : constant Real := V (3);
      Mx : constant Real := Max3 (V);
      Mn : constant Real := Min3 (V);
      Hue   : Real := 0.0;
      Sat   : Real := 0.0;
      Light : constant Real := (Mn + Mx) / 2.0;
      D     : constant Real := Mx - Mn;
   begin
      if D /= 0.0 then
         if Light = 0.0 or else Light = 1.0 then
            Sat := 0.0;
         else
            Sat := (Mx - Light) / (if Light < 1.0 - Light then Light else 1.0 - Light);
         end if;
         if Mx = R then
            Hue := (G - B) / D + (if G < B then 6.0 else 0.0);
         elsif Mx = G then
            Hue := (B - R) / D + 2.0;
         else
            Hue := (R - G) / D + 4.0;
         end if;
         Hue := Hue * 60.0;
      end if;
      if Sat < 0.0 then
         Hue := Hue + 180.0;
         Sat := -Sat;
      end if;
      if Hue >= 360.0 then
         Hue := Hue - 360.0;
      end if;
      return [Hue, Sat * 100.0, Light * 100.0];
   end Rgb_To_Hsl;

   function Hwb_To_Rgb (Hue, White, Black : Real) return Triple is
      W : constant Real := White / 100.0;
      B : constant Real := Black / 100.0;
   begin
      if W + B >= 1.0 then
         declare
            Gray : constant Real := W / (W + B);
         begin
            return [Gray, Gray, Gray];
         end;
      end if;
      declare
         Rgb : constant Triple := Hsl_To_Rgb (Hue, 100.0, 50.0);
      begin
         return [for I in 1 .. 3 => Rgb (I) * (1.0 - W - B) + W];
      end;
   end Hwb_To_Rgb;

   function Rgb_To_Hwb (V : Triple) return Triple is
      H : constant Triple := Rgb_To_Hsl (V);
   begin
      return [H (1), Min3 (V) * 100.0, (1.0 - Max3 (V)) * 100.0];
   end Rgb_To_Hwb;

   function Lab_To_XYZ50 (L : Triple) return Triple is
      F1 : constant Real := (L (1) + 16.0) / 116.0;
      F0 : constant Real := L (2) / 500.0 + F1;
      F2 : constant Real := F1 - L (3) / 200.0;
      X  : Real := F0 * F0 * F0;
      Y  : Real;
      Z  : Real := F2 * F2 * F2;
   begin
      if not (X > Epsilon) then
         X := (116.0 * F0 - 16.0) / Kappa;
      end if;
      if L (1) > Kappa * Epsilon then
         Y := F1 * F1 * F1;
      else
         Y := L (1) / Kappa;
      end if;
      if not (Z > Epsilon) then
         Z := (116.0 * F2 - 16.0) / Kappa;
      end if;
      return [X * D50_X, Y * 1.0, Z * D50_Z];
   end Lab_To_XYZ50;

   function XYZ50_To_Lab (XYZ : Triple) return Triple is
      Whites : constant Triple := [D50_X, 1.0, D50_Z];
      F      : Triple;
   begin
      for I in 1 .. 3 loop
         declare
            V : constant Real := XYZ (I) / Whites (I);
         begin
            F (I) := (if V > Epsilon then Cbrt (V) else (Kappa * V + 16.0) / 116.0);
         end;
      end loop;
      return [116.0 * F (2) - 16.0, 500.0 * (F (1) - F (2)), 200.0 * (F (2) - F (3))];
   end XYZ50_To_Lab;

   function OKLab_To_XYZ (L : Triple) return Triple is
      LMS : constant Triple := Mul (OKLab_To_LMS, L);
   begin
      return Mul (LMS_To_XYZ, [for I in 1 .. 3 => LMS (I) * LMS (I) * LMS (I)]);
   end OKLab_To_XYZ;

   function XYZ_To_OKLab (XYZ : Triple) return Triple is
      LMS : constant Triple := Mul (XYZ_To_LMS, XYZ);
   begin
      return Mul (LMS_To_OKLab, [for I in 1 .. 3 => Cbrt (LMS (I))]);
   end XYZ_To_OKLab;

   function To_Polar (L : Triple) return Triple is
      C : constant Real := Sqrt (L (2) * L (2) + L (3) * L (3));
      H : Real := Atan2 (L (3), L (2)) * 180.0 / Pi;
   begin
      if H < 0.0 then
         H := H + 360.0;
      end if;
      return [L (1), C, H];
   end To_Polar;

   function From_Polar (L : Triple) return Triple is
      R : constant Real := L (3) * Pi / 180.0;
   begin
      return [L (1), L (2) * Cos (R), L (2) * Sin (R)];
   end From_Polar;

   function To_Rgb01 (S : Rgb_Family; V : Triple) return Triple is
     (case S is
         when Srgb        => [V (1) / 255.0, V (2) / 255.0, V (3) / 255.0],
         when Srgb_Linear => Gam3 (V),
         when Hsl         => Hsl_To_Rgb (V (1), V (2), V (3)),
         when Hwb         => Hwb_To_Rgb (V (1), V (2), V (3)));

   function From_Rgb01 (S : Rgb_Family; V : Triple) return Triple is
     (case S is
         when Srgb        => [V (1) * 255.0, V (2) * 255.0, V (3) * 255.0],
         when Srgb_Linear => Lin3 (V),
         when Hsl         => Rgb_To_Hsl (V),
         when Hwb         => Rgb_To_Hwb (V));

   function To_XYZ65 (S : Space; V : Triple) return Triple is
     (case S is
         when Srgb_Linear       => Mul (Lin_To_XYZ, V),
         when Srgb | Hsl | Hwb  => Mul (Lin_To_XYZ, Lin3 (To_Rgb01 (S, V))),
         when Lab               => Mul (D50_To_D65, Lab_To_XYZ50 (V)),
         when Lch               => Mul (D50_To_D65, Lab_To_XYZ50 (From_Polar (V))),
         when Oklab             => OKLab_To_XYZ (V),
         when Oklch             => OKLab_To_XYZ (From_Polar (V)),
         when Xyz_D50           => Mul (D50_To_D65, V),
         when Xyz_D65           => V);

   function From_XYZ65 (S : Space; XYZ : Triple) return Triple is
     (case S is
         when Srgb_Linear       => Mul (XYZ_To_Lin, XYZ),
         when Srgb | Hsl | Hwb  => From_Rgb01 (S, Gam3 (Mul (XYZ_To_Lin, XYZ))),
         when Lab               => XYZ50_To_Lab (Mul (D65_To_D50, XYZ)),
         when Lch               => To_Polar (XYZ50_To_Lab (Mul (D65_To_D50, XYZ))),
         when Oklab             => XYZ_To_OKLab (XYZ),
         when Oklch             => To_Polar (XYZ_To_OKLab (XYZ)),
         when Xyz_D50           => Mul (D65_To_D50, XYZ),
         when Xyz_D65           => XYZ);

   function Convert (From, To : Space; V : Triple) return Triple is
   begin
      if From = To then
         return V;
      elsif From in Rgb_Family and then To in Rgb_Family then
         return From_Rgb01 (To, To_Rgb01 (From, V));
      elsif From in Lab | Lch and then To in Lab | Lch then
         declare
            L : constant Triple := (if From = Lab then V else From_Polar (V));
         begin
            return (if To = Lab then L else To_Polar (L));
         end;
      elsif From in Oklab | Oklch and then To in Oklab | Oklch then
         declare
            L : constant Triple := (if From = Oklab then V else From_Polar (V));
         begin
            return (if To = Oklab then L else To_Polar (L));
         end;
      end if;
      return From_XYZ65 (To, To_XYZ65 (From, V));
   end Convert;

   --  A powerless hue, by the epsilons of CSS Color 4 §7-§9.
   function Powerless (S : Space; V : Triple) return Boolean is
     (case S is
         when Hsl   => abs V (2) <= 0.001,
         when Hwb   => V (2) + V (3) >= 99.999,
         when Lch   => V (2) <= 0.0015,
         when Oklch => V (2) <= 0.000004,
         when others => False);

   function Values_Of (Col : Color) return Triple is
     [for I in 1 .. 3 => (if Col.Missing (I) then 0.0 else Col.C (I))];

   --  Col in S for interpolation (CSS Color 4 §13): missing components
   --  carried to the analogous ones, and a hue the conversion leaves
   --  powerless missing (§4.4.1). In its own space a colour is as
   --  written: a powerless component written acts as normal.
   function To_Space (Col : Color; S : Space) return Color is
   begin
      if Col.In_Space = S then
         return Col;
      end if;
      declare
         Result : Color :=
           (In_Space      => S,
            C             => Convert (Col.In_Space, S, Values_Of (Col)),
            Alpha         => Col.Alpha,
            Missing       => [4 => Col.Missing (4), others => False],
            Alpha_Written => Col.Alpha_Written);
         From : constant Categories := Categories_Of (Col.In_Space);
         To   : constant Categories := Categories_Of (S);
      begin
         for J in 1 .. 3 loop
            if To (J) /= No_Category then
               for I in 1 .. 3 loop
                  if Col.Missing (I) and then From (I) = To (J) then
                     Result.Missing (J) := True;
                  end if;
               end loop;
            end if;
         end loop;
         if Is_Polar (S) and then Powerless (S, Result.C) then
            Result.Missing (Hue_Index (S)) := True;
         end if;
         return Result;
      end;
   end To_Space;

   ---------------------------------------------------------------------
   --  To sRGB
   ---------------------------------------------------------------------

   function In_Gamut (V : Triple) return Boolean is
     (for all X of V => X >= 0.0 and then X <= 1.0);

   function OKLCh_To_Rgb01 (L : Triple) return Triple is
     (Gam3 (Mul (XYZ_To_Lin, OKLab_To_XYZ (From_Polar (L)))));

   function Delta_EOK (Rgb, L : Triple) return Real is
      A  : constant Triple := XYZ_To_OKLab (Mul (Lin_To_XYZ, Lin3 (Rgb)));
      B  : constant Triple := From_Polar (L);
      D0 : constant Real := A (1) - B (1);
      D1 : constant Real := A (2) - B (2);
      D2 : constant Real := A (3) - B (3);
   begin
      return Sqrt (D0 * D0 + D1 * D1 + D2 * D2);
   end Delta_EOK;

   --  The CSS gamut-mapping algorithm (CSS Color 4 §13.2) into sRGB,
   --  0 to 1.
   function Gamut_Map (S : Space; V : Triple) return Triple is
      Origin : constant Triple := Convert (S, Oklch, V);
   begin
      if Origin (1) >= 1.0 then
         return [1.0, 1.0, 1.0];
      elsif not (Origin (1) > 0.0) then
         return [0.0, 0.0, 0.0];
      end if;

      declare
         Direct : constant Triple := Gam3 (Mul (XYZ_To_Lin, To_XYZ65 (S, V)));
      begin
         if In_Gamut (Direct) then
            return Direct;
         end if;
      end;

      declare
         Current : Triple := Origin;
         Clipped : Triple := Clip3 (OKLCh_To_Rgb01 (Current));
         Lo      : Real := 0.0;
         Hi      : Real := Origin (2);
         Lo_In   : Boolean := True;
      begin
         if Delta_EOK (Clipped, Current) < JND then
            return Clipped;
         end if;
         for Step in 1 .. Max_Map_Steps loop
            exit when not (Hi - Lo > Map_Epsilon);
            declare
               Chroma : constant Real := (Lo + Hi) / 2.0;
               Rgb    : Triple;
            begin
               Current (2) := Chroma;
               Rgb := OKLCh_To_Rgb01 (Current);
               if Lo_In and then In_Gamut (Rgb) then
                  Lo := Chroma;
               else
                  Clipped := Clip3 (Rgb);
                  declare
                     E : constant Real := Delta_EOK (Clipped, Current);
                  begin
                     if E < JND then
                        if JND - E < Map_Epsilon then
                           return Clipped;
                        end if;
                        Lo_In := False;
                        Lo := Chroma;
                     else
                        Hi := Chroma;
                     end if;
                  end;
               end if;
            end;
         end loop;
         return Clipped;
      end;
   end Gamut_Map;

   function Byte (X : Real) return Natural is
     (if not (X >= 0.0) then 0
      elsif X >= 255.0 then 255
      else Natural (Real'Floor (X + 0.5)));

   function To_Value (Col : Color) return Color_Value is
      V     : constant Triple := Values_Of (Col);
      Alpha : constant Real := (if Col.Missing (4) then 0.0 else Clip (Col.Alpha));
      Out01 : Triple;
      R, G, B : Natural;
   begin
      if Col.In_Space = Srgb then
         R := Byte (V (1));
         G := Byte (V (2));
         B := Byte (V (3));
      else
         if Col.In_Space in Rgb_Family then
            Out01 := Clip3 (To_Rgb01 (Col.In_Space, V));
         else
            Out01 := Gamut_Map (Col.In_Space, V);
         end if;
         R := Byte (Out01 (1) * 255.0);
         G := Byte (Out01 (2) * 255.0);
         B := Byte (Out01 (3) * 255.0);
      end if;
      if Col.Alpha_Written or else Alpha < 1.0 then
         return RGBA (R, G, B, Float (Alpha));
      end if;
      return RGB (R, G, B);
   end To_Value;

   ---------------------------------------------------------------------
   --  Reading
   ---------------------------------------------------------------------

   function Is_Space_Char (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF);

   function Is_Digit (C : Character) return Boolean is (C in '0' .. '9');

   function Limit (V : Real) return Real is
     (if V > Max_Component then Max_Component
      elsif V < -Max_Component then -Max_Component
      else V);

   function Ends_With (T, Tail : String) return Boolean is
     (T'Length >= Tail'Length and then T (T'Last - Tail'Length + 1 .. T'Last) = Tail);

   --  A CSS <number>, the whole of T, clamped to Max_Component.
   function Read_Number (T : String; V : out Real) return Boolean is
      P     : Integer := T'First;
      Ints  : Natural := 0;
      Fracs : Natural := 0;
   begin
      V := 0.0;
      if P <= T'Last and then T (P) in '+' | '-' then
         P := P + 1;
      end if;
      while P <= T'Last and then Is_Digit (T (P)) loop
         P := P + 1;
         Ints := Ints + 1;
      end loop;
      if P <= T'Last and then T (P) = '.' then
         P := P + 1;
         while P <= T'Last and then Is_Digit (T (P)) loop
            P := P + 1;
            Fracs := Fracs + 1;
         end loop;
         if Fracs = 0 then
            return False;
         end if;
      end if;
      if Ints + Fracs = 0 then
         return False;
      end if;
      if P <= T'Last and then T (P) in 'e' | 'E' then
         P := P + 1;
         if P <= T'Last and then T (P) in '+' | '-' then
            P := P + 1;
         end if;
         if not (P <= T'Last and then Is_Digit (T (P))) then
            return False;
         end if;
         while P <= T'Last and then Is_Digit (T (P)) loop
            P := P + 1;
         end loop;
      end if;
      if P <= T'Last then
         return False;
      end if;

      declare
         Signed : constant Boolean := T (T'First) in '+' | '-';
         Big    : constant Real :=
           (if T (T'First) = '-' then -Max_Component else Max_Component);
      begin
         --  'Value wants a digit before the point.
         if Ints = 0 then
            declare
               Image : Unbounded_String := To_Unbounded_String (T);
            begin
               Insert (Image, (if Signed then 2 else 1), "0");
               V := Real'Value (To_String (Image));
            end;
         else
            V := Real'Value (T);
         end if;
         --  An exponent past the range reads as infinite.
         V := (if V'Valid then Limit (V) else Big);
      exception
         when Constraint_Error =>
            V := Big;
      end;
      return True;
   end Read_Number;

   type Comp_Kind is (K_None, K_Number, K_Percent, K_Angle);

   --  A component: none, a number, a percentage or an angle in degrees.
   function Classify (T : String; K : out Comp_Kind; V : out Real) return Boolean is
      F : Float;
   begin
      K := K_None;
      V := 0.0;
      if T = "none" then
         return True;
      elsif Adi.CSS_Calc.Is_Math_Function (T) then
         if not Adi.CSS_Calc.Parse_Number (T, F) then
            return False;
         end if;
         K := K_Number;
         V := Limit (Real (F));
         return True;
      elsif Ends_With (T, "%") then
         K := K_Percent;
         return Read_Number (T (T'First .. T'Last - 1), V);
      elsif Read_Number (T, V) then
         K := K_Number;
         return True;
      end if;

      declare
         type Unit is record
            Name  : String (1 .. 4);
            Len   : Positive;
            Scale : Real;
         end record;
         Units : constant array (1 .. 4) of Unit :=
           [("deg ", 3, 1.0), ("grad", 4, 0.9),
            ("rad ", 3, 57.29577951308232),  --  180/pi
            ("turn", 4, 360.0)];
      begin
         for U of Units loop
            if Ends_With (T, U.Name (1 .. U.Len)) then
               if Read_Number (T (T'First .. T'Last - U.Len), V) then
                  K := K_Angle;
                  V := Limit (V * U.Scale);
                  return True;
               end if;
            end if;
         end loop;
      end;
      return False;
   end Classify;

   --  Arguments split at the top level: values, commas and slashes.
   type Item_Kind is (Value_Item, Comma_Item, Slash_Item);
   type Item is record
      Kind        : Item_Kind := Value_Item;
      First, Last : Natural := 0;
   end record;
   --  More than any form takes, so a longer list is invalid.
   Max_Items : constant := 8;
   type Item_Array is array (1 .. Max_Items) of Item;

   function Split_Items
     (Args : String; Items : out Item_Array; Count : out Natural) return Boolean
   is
      I : Integer := Args'First;
   begin
      Count := 0;
      Items := [others => <>];
      while I <= Args'Last loop
         if Is_Space_Char (Args (I)) then
            I := I + 1;
         else
            if Count = Max_Items then
               return False;
            end if;
            Count := Count + 1;
            if Args (I) = ',' then
               Items (Count) := (Comma_Item, I, I);
               I := I + 1;
            elsif Args (I) = '/' then
               Items (Count) := (Slash_Item, I, I);
               I := I + 1;
            else
               declare
                  Start : constant Integer := I;
                  Depth : Natural := 0;
               begin
                  while I <= Args'Last loop
                     declare
                        Ch : constant Character := Args (I);
                     begin
                        if Ch = '(' then
                           Depth := Depth + 1;
                        elsif Ch = ')' then
                           if Depth = 0 then
                              return False;
                           end if;
                           Depth := Depth - 1;
                        elsif Depth = 0
                          and then (Is_Space_Char (Ch) or else Ch in ',' | '/')
                        then
                           exit;
                        end if;
                     end;
                     I := I + 1;
                  end loop;
                  if Depth /= 0 then
                     return False;
                  end if;
                  Items (Count) := (Value_Item, Start, I - 1);
               end;
            end if;
         end if;
      end loop;
      return True;
   end Split_Items;

   --  Three components and an alpha, the legacy comma form where
   --  Legacy_Allowed, or the space-separated one.
   type Component_List is record
      Legacy    : Boolean := False;
      Comps     : Item_Array;
      Has_Alpha : Boolean := False;
      Alpha     : Item;
   end record;

   function Split_Components
     (Args           : String;
      Legacy_Allowed : Boolean;
      L              : out Component_List) return Boolean
   is
      Items : Item_Array;
      Count : Natural;
      Any_Comma, Any_Slash : Boolean := False;
   begin
      L := (others => <>);
      if not Split_Items (Args, Items, Count) then
         return False;
      end if;
      for K in 1 .. Count loop
         Any_Comma := Any_Comma or else Items (K).Kind = Comma_Item;
         Any_Slash := Any_Slash or else Items (K).Kind = Slash_Item;
      end loop;

      if Any_Comma then
         if not Legacy_Allowed or else Any_Slash or else Count not in 5 | 7 then
            return False;
         end if;
         for K in 1 .. Count loop
            if (K mod 2 = 0) /= (Items (K).Kind = Comma_Item) then
               return False;
            end if;
         end loop;
         L.Legacy := True;
         L.Comps (1 .. 3) := [Items (1), Items (3), Items (5)];
         if Count = 7 then
            L.Has_Alpha := True;
            L.Alpha := Items (7);
         end if;
         return True;
      elsif Count = 3 then
         L.Comps (1 .. 3) := Items (1 .. 3);
         return True;
      elsif Count = 5 and then Items (4).Kind = Slash_Item
        and then Items (1).Kind = Value_Item and then Items (2).Kind = Value_Item
        and then Items (3).Kind = Value_Item and then Items (5).Kind = Value_Item
      then
         L.Comps (1 .. 3) := Items (1 .. 3);
         L.Has_Alpha := True;
         L.Alpha := Items (5);
         return True;
      end if;
      return False;
   end Split_Components;

   function With_Alpha
     (Col    : in out Color;
      Args   : String;
      L      : Component_List) return Boolean
   is
      K : Comp_Kind;
      V : Real;
   begin
      if not L.Has_Alpha then
         return True;
      end if;
      if not Classify (Args (L.Alpha.First .. L.Alpha.Last), K, V) then
         return False;
      end if;
      case K is
         when K_None =>
            if L.Legacy then
               return False;
            end if;
            Col.Alpha := 0.0;
            Col.Missing (4) := True;
         when K_Number  => Col.Alpha := Clip (V);
         when K_Percent => Col.Alpha := Clip (V / 100.0);
         when K_Angle   => return False;
      end case;
      Col.Alpha_Written := True;
      return True;
   end With_Alpha;

   function Read_Rgb (Args : String; Col : out Color) return Boolean is
      L     : Component_List;
      Kinds : array (1 .. 3) of Comp_Kind;
      Vals  : Triple;
   begin
      Col := (others => <>);
      if not Split_Components (Args, True, L) then
         return False;
      end if;
      for I in 1 .. 3 loop
         if not Classify (Args (L.Comps (I).First .. L.Comps (I).Last), Kinds (I), Vals (I)) then
            return False;
         end if;
      end loop;
      if L.Legacy
        and then not (for all K of Kinds => K = K_Number)
        and then not (for all K of Kinds => K = K_Percent)
      then
         return False;
      end if;
      for I in 1 .. 3 loop
         case Kinds (I) is
            when K_None =>
               if L.Legacy then
                  return False;
               end if;
               Col.Missing (I) := True;
               Col.C (I) := 0.0;
            when K_Number  => Col.C (I) := Vals (I);
            when K_Percent => Col.C (I) := Vals (I) * 255.0 / 100.0;
            when K_Angle   => return False;
         end case;
         if Col.C (I) > 255.0 then
            Col.C (I) := 255.0;
         elsif Col.C (I) < 0.0 then
            Col.C (I) := 0.0;
         end if;
      end loop;
      return With_Alpha (Col, Args, L);
   end Read_Rgb;

   function Read_Hsl_Hwb (Args : String; Is_Hwb : Boolean; Col : out Color) return Boolean is
      L : Component_List;
      K : Comp_Kind;
      V : Real;
   begin
      Col := (In_Space => (if Is_Hwb then Hwb else Hsl), others => <>);
      if not Split_Components (Args, not Is_Hwb, L) then
         return False;
      end if;
      for I in 1 .. 3 loop
         if not Classify (Args (L.Comps (I).First .. L.Comps (I).Last), K, V) then
            return False;
         end if;
         if K = K_None and then not L.Legacy then
            Col.Missing (I) := True;
            V := 0.0;
         elsif I = 1 then
            if K not in K_Number | K_Angle then
               return False;
            end if;
         elsif L.Legacy then
            if K /= K_Percent then
               return False;
            end if;
         elsif K not in K_Number | K_Percent then
            return False;
         end if;
         Col.C (I) := V;
      end loop;
      if not Is_Hwb and then Col.C (2) < 0.0 then
         Col.C (2) := 0.0;
      end if;
      return With_Alpha (Col, Args, L);
   end Read_Hsl_Hwb;

   function Read_Lab (Args : String; S : Space; Col : out Color) return Boolean is
      L      : Component_List;
      K      : Comp_Kind;
      V      : Real;
      Ok     : constant Boolean := S in Oklab | Oklch;
      Polar  : constant Boolean := S in Lch | Oklch;
      L_Max  : constant Real := (if Ok then 1.0 else 100.0);
      --  What 100% is: of L, and of a and b or C.
      L_Pct  : constant Real := (if Ok then 0.01 else 1.0);
      AB_Pct : constant Real :=
        (if Ok then 0.004 elsif Polar then 1.5 else 1.25);
   begin
      Col := (In_Space => S, others => <>);
      if not Split_Components (Args, False, L) then
         return False;
      end if;
      for I in 1 .. 3 loop
         if not Classify (Args (L.Comps (I).First .. L.Comps (I).Last), K, V) then
            return False;
         end if;
         if K = K_None then
            Col.Missing (I) := True;
            V := 0.0;
         elsif Polar and then I = 3 then
            if K not in K_Number | K_Angle then
               return False;
            end if;
         elsif K = K_Percent then
            V := V * (if I = 1 then L_Pct else AB_Pct);
         elsif K /= K_Number then
            return False;
         end if;
         Col.C (I) := V;
      end loop;
      if Col.C (1) > L_Max then
         Col.C (1) := L_Max;
      elsif Col.C (1) < 0.0 then
         Col.C (1) := 0.0;
      end if;
      if Polar and then Col.C (2) < 0.0 then
         Col.C (2) := 0.0;
      end if;
      return With_Alpha (Col, Args, L);
   end Read_Lab;

   function Read_Hex (T : String; Col : out Color) return Boolean is
      Digits_N : constant Natural := T'Length - 1;

      function Hex (C : Character) return Natural is
        (case C is
            when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
            when 'a' .. 'f' => Character'Pos (C) - Character'Pos ('a') + 10,
            when others     => 0);

      Vals : array (1 .. 4) of Natural := [others => 0];
      N    : Natural;
   begin
      Col := (others => <>);
      if Digits_N not in 3 | 4 | 6 | 8
        or else (for some C of T (T'First + 1 .. T'Last) =>
                   C not in '0' .. '9' | 'a' .. 'f')
      then
         return False;
      end if;
      if Digits_N <= 4 then
         N := Digits_N;
         for K in 1 .. N loop
            Vals (K) := Hex (T (T'First + K)) * 17;
         end loop;
      else
         N := Digits_N / 2;
         for K in 1 .. N loop
            Vals (K) := Hex (T (T'First + 2 * K - 1)) * 16 + Hex (T (T'First + 2 * K));
         end loop;
      end if;
      Col.C := [Real (Vals (1)), Real (Vals (2)), Real (Vals (3))];
      if N = 4 then
         Col.Alpha := Real (Vals (4)) / 255.0;
         Col.Alpha_Written := True;
      end if;
      return True;
   end Read_Hex;

   function Parse_Nested (T : String; Depth : Natural; Col : out Color) return Boolean;

   type Hue_Method is (Shorter, Longer, Increasing, Decreasing);

   function Space_Named (Name : String; S : out Space) return Boolean is
   begin
      S := Srgb;
      if Name = "srgb" then S := Srgb;
      elsif Name = "srgb-linear" then S := Srgb_Linear;
      elsif Name = "hsl" then S := Hsl;
      elsif Name = "hwb" then S := Hwb;
      elsif Name = "lab" then S := Lab;
      elsif Name = "lch" then S := Lch;
      elsif Name = "oklab" then S := Oklab;
      elsif Name = "oklch" then S := Oklch;
      elsif Name = "xyz-d50" then S := Xyz_D50;
      elsif Name = "xyz-d65" or else Name = "xyz" then S := Xyz_D65;
      else
         return False;
      end if;
      return True;
   end Space_Named;

   --  Words: values only, at most Max_Items.
   function Split_Words
     (Text : String; Items : out Item_Array; Count : out Natural) return Boolean is
   begin
      if not Split_Items (Text, Items, Count) then
         return False;
      end if;
      return (for all K in 1 .. Count => Items (K).Kind = Value_Item);
   end Split_Words;

   function Read_Mix (Args : String; Depth : Natural; Col : out Color) return Boolean is
      --  Where the two top-level commas are.
      Comma1, Comma2 : Natural := 0;
      Commas         : Natural := 0;
      Nesting        : Integer := 0;
      S              : Space;
      Method         : Hue_Method := Shorter;
      Cols           : array (1 .. 2) of Color;
      Pcts           : array (1 .. 2) of Real := [others => 0.0];
      Has_Pct        : array (1 .. 2) of Boolean := [others => False];
   begin
      Col := (others => <>);
      for I in Args'Range loop
         if Args (I) = '(' then
            Nesting := Nesting + 1;
         elsif Args (I) = ')' then
            Nesting := Nesting - 1;
         elsif Args (I) = ',' and then Nesting = 0 then
            Commas := Commas + 1;
            if Commas = 1 then
               Comma1 := I;
            elsif Commas = 2 then
               Comma2 := I;
            else
               return False;
            end if;
         end if;
      end loop;
      if Commas /= 2 then
         return False;
      end if;

      declare
         Part  : String renames Args (Args'First .. Comma1 - 1);
         Words : Item_Array;
         N     : Natural;
         function W (K : Positive) return String is (Part (Words (K).First .. Words (K).Last));
      begin
         if not Split_Words (Part, Words, N)
           or else N not in 2 | 4
           or else W (1) /= "in"
           or else not Space_Named (W (2), S)
         then
            return False;
         end if;
         if N = 4 then
            if not Is_Polar (S) or else W (4) /= "hue" then
               return False;
            end if;
            if W (3) = "shorter" then Method := Shorter;
            elsif W (3) = "longer" then Method := Longer;
            elsif W (3) = "increasing" then Method := Increasing;
            elsif W (3) = "decreasing" then Method := Decreasing;
            else
               return False;
            end if;
         end if;
      end;

      for P in 1 .. 2 loop
         declare
            Part  : String renames
              Args ((if P = 1 then Comma1 + 1 else Comma2 + 1)
                    .. (if P = 1 then Comma2 - 1 else Args'Last));
            Words : Item_Array;
            N     : Natural;
            Got   : Boolean := False;
         begin
            if not Split_Words (Part, Words, N) or else N not in 1 | 2 then
               return False;
            end if;
            for K in 1 .. N loop
               declare
                  T : String renames Part (Words (K).First .. Words (K).Last);
                  V : Real;
               begin
                  if Ends_With (T, "%") and then not Adi.CSS_Calc.Is_Math_Function (T) then
                     if not Read_Number (T (T'First .. T'Last - 1), V)
                       or else Has_Pct (P)
                       or else not (V >= 0.0 and then V <= 100.0)
                     then
                        return False;
                     end if;
                     Pcts (P) := V;
                     Has_Pct (P) := True;
                  elsif not Got then
                     if not Parse_Nested (T, Depth + 1, Cols (P)) then
                        return False;
                     end if;
                     Got := True;
                  else
                     return False;
                  end if;
               end;
            end loop;
            if not Got then
               return False;
            end if;
         end;
      end loop;

      --  Percentages (CSS Color 5 §2.1).
      if not Has_Pct (1) and then not Has_Pct (2) then
         Pcts := [50.0, 50.0];
      elsif not Has_Pct (2) then
         Pcts (2) := 100.0 - Pcts (1);
      elsif not Has_Pct (1) then
         Pcts (1) := 100.0 - Pcts (2);
      end if;

      declare
         Total : constant Real := Pcts (1) + Pcts (2);
         Mult  : Real;
         P1, P2 : Real;
         A, B   : Color;
         Missing : Flags;
         H       : Natural := 0;
         AA, BA, Alpha : Real;
      begin
         if Total = 0.0 then
            return False;
         end if;
         Mult := (if Total < 100.0 then Total / 100.0 else 1.0);
         P1 := Pcts (1) / Total;
         P2 := Pcts (2) / Total;

         A := To_Space (Cols (1), S);
         B := To_Space (Cols (2), S);
         for I in 1 .. 4 loop
            declare
               AV : Real := (if I = 4 then A.Alpha else A.C (I));
               BV : Real := (if I = 4 then B.Alpha else B.C (I));
            begin
               if A.Missing (I) and then not B.Missing (I) then
                  AV := BV;
               elsif B.Missing (I) and then not A.Missing (I) then
                  BV := AV;
               end if;
               if I = 4 then
                  A.Alpha := AV;
                  B.Alpha := BV;
               else
                  A.C (I) := AV;
                  B.C (I) := BV;
               end if;
            end;
            Missing (I) := A.Missing (I) and then B.Missing (I);
         end loop;

         if Is_Polar (S) then
            H := Hue_Index (S);
            if not Missing (H) then
               declare
                  T1 : Real := Hue_Mod (A.C (H));
                  T2 : Real := Hue_Mod (B.C (H));
                  D  : constant Real := T2 - T1;
               begin
                  case Method is
                     when Shorter =>
                        if D > 180.0 then
                           T1 := T1 + 360.0;
                        elsif D < -180.0 then
                           T2 := T2 + 360.0;
                        end if;
                     when Longer =>
                        if 0.0 < D and then D < 180.0 then
                           T1 := T1 + 360.0;
                        elsif -180.0 < D and then D <= 0.0 then
                           T2 := T2 + 360.0;
                        end if;
                     when Increasing =>
                        if D < 0.0 then
                           T2 := T2 + 360.0;
                        end if;
                     when Decreasing =>
                        if 0.0 < D then
                           T1 := T1 + 360.0;
                        end if;
                  end case;
                  A.C (H) := T1;
                  B.C (H) := T2;
               end;
            end if;
         end if;

         AA := (if Missing (4) then 1.0 else A.Alpha);
         BA := (if Missing (4) then 1.0 else B.Alpha);
         Alpha := AA * P1 + BA * P2;
         Col := (In_Space => S, Missing => Missing, others => <>);
         for I in 1 .. 3 loop
            if I = H then
               Col.C (I) := Hue_Mod (A.C (I) * P1 + B.C (I) * P2);
            else
               declare
                  V : constant Real := A.C (I) * AA * P1 + B.C (I) * BA * P2;
               begin
                  Col.C (I) := (if Alpha /= 0.0 then V / Alpha else V);
               end;
            end if;
         end loop;
         Col.Alpha := Alpha * Mult;
      end;
      return True;
   end Read_Mix;

   function Parse_Nested (T : String; Depth : Natural; Col : out Color) return Boolean is
      Open_At : Natural := 0;
      Nesting : Integer := 0;
      Name    : Named_Color;
   begin
      Col := (others => <>);
      if Depth > Max_Mix_Depth or else T'Length = 0 then
         return False;
      end if;
      if T (T'First) = '#' then
         return Read_Hex (T, Col);
      end if;

      for I in T'Range loop
         if T (I) = '(' then
            Open_At := I;
            exit;
         end if;
      end loop;
      if Open_At > T'First and then T (T'Last) = ')' then
         for I in Open_At .. T'Last loop
            if T (I) = '(' then
               Nesting := Nesting + 1;
            elsif T (I) = ')' then
               Nesting := Nesting - 1;
               if Nesting = 0 and then I /= T'Last then
                  return False;
               end if;
            end if;
         end loop;
         if Nesting /= 0 then
            return False;
         end if;
         declare
            Fn   : String renames T (T'First .. Open_At - 1);
            Args : String renames T (Open_At + 1 .. T'Last - 1);
         begin
            if Fn = "rgb" or else Fn = "rgba" then
               return Read_Rgb (Args, Col);
            elsif Fn = "hsl" or else Fn = "hsla" then
               return Read_Hsl_Hwb (Args, False, Col);
            elsif Fn = "hwb" then
               return Read_Hsl_Hwb (Args, True, Col);
            elsif Fn = "lab" then
               return Read_Lab (Args, Lab, Col);
            elsif Fn = "lch" then
               return Read_Lab (Args, Lch, Col);
            elsif Fn = "oklab" then
               return Read_Lab (Args, Oklab, Col);
            elsif Fn = "oklch" then
               return Read_Lab (Args, Oklch, Col);
            elsif Fn = "color-mix" then
               return Read_Mix (Args, Depth, Col);
            end if;
            return False;
         end;
      end if;

      --  A name: inherit and currentcolor are not colours here.
      if not Parse_Named_Color (T, Name)
        or else Name in Inherit | Current_Color
      then
         return False;
      end if;
      if Name = Transparent then
         Col.Alpha := 0.0;
         return True;
      end if;
      declare
         R, G, B : Natural;
         A       : Float;
      begin
         Normalize_Color (C (Name), R, G, B, A);
         Col.C := [Real (R), Real (G), Real (B)];
      end;
      return True;
   end Parse_Nested;

   --  S lower-cased without the white space either side; S is at most
   --  Max_Color_Length then.
   function Lower_Trimmed (S : String; First, Last : Natural) return String is
   begin
      return R : String (1 .. Last - First + 1) do
         for I in R'Range loop
            declare
               Ch : constant Character := S (First + I - 1);
            begin
               R (I) := (if Ch in 'A' .. 'Z'
                         then Character'Val (Character'Pos (Ch) + 32)
                         else Ch);
            end;
         end loop;
      end return;
   end Lower_Trimmed;

   --  T, lower-cased and trimmed.
   function Parse_Trimmed (T : String; Result : out Color_Value) return Boolean is
      Name : Named_Color;
      Col  : Color;
   begin
      Result := C (Black);
      if Parse_Named_Color (T, Name) then
         Result := C (Name);
         return True;
      end if;
      if not Parse_Nested (T, 0, Col) then
         return False;
      end if;
      Result := To_Value (Col);
      return True;
   end Parse_Trimmed;

   function Parse
     (Input  : String;
      Result : out Color_Value) return Boolean
   is
      First : Integer := Input'First;
      Last  : Integer := Input'Last;
   begin
      Result := C (Black);
      while First <= Last and then Is_Space_Char (Input (First)) loop
         First := First + 1;
      end loop;
      while Last >= First and then Is_Space_Char (Input (Last)) loop
         Last := Last - 1;
      end loop;
      if Last - First + 1 > Max_Color_Length then
         return False;
      end if;
      return Parse_Trimmed (Lower_Trimmed (Input, First, Last), Result);
   end Parse;

end Adi.CSS_Color;
