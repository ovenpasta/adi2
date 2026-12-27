--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutosvg, Copyright (c) 2020-2026 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Adi.CSS_Color;
with Adi.CSS_Styles;

--  Outside SPARK: Adi.CSS_Color is.
package body Adi.SVG_DOM.Colors with SPARK_Mode => Off is

   procedure Parse (Text : String; Value : out Adi.VG.Color; Valid : out Boolean) is
      use Adi.CSS_Styles;
      use Adi.VG;
      Parsed  : Color_Value;
      R, G, B : Natural;
      A       : Float;
   begin
      Value := (others => <>);
      Valid := Adi.CSS_Color.Parse (Text, Parsed)
        and then Parsed /= CSS_Styles.C (Inherit)
        and then Parsed /= CSS_Styles.C (Current_Color);
      if Valid then
         Normalize_Color (Parsed, R, G, B, A);
         Value := (Clamp (Float (R) / 255.0), Clamp (Float (G) / 255.0),
                   Clamp (Float (B) / 255.0), Clamp (A));
      end if;
   end Parse;

end Adi.SVG_DOM.Colors;
