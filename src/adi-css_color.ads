--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles;

--  The <color> grammar of CSS Color 4 and color-mix() of CSS Color 5,
--  converted to sRGB as it is read:
--
--    * the named colours, transparent, currentcolor, and inherit (the
--      widget convention, see docs/css_styling.md), as names;
--    * #rgb, #rgba, #rrggbb, #rrggbbaa;
--    * rgb() and rgba(), hsl() and hsla(): the legacy comma form and
--      the space-separated form with `/ alpha`; hwb(), lab(), lch(),
--      oklab(), oklch(), space-separated only;
--    * color-mix(in <space> [<hue-method> hue]?, <color> <pct>?,
--      <color> <pct>?), the space one of srgb, srgb-linear, hsl, hwb,
--      lab, lch, oklab, oklch, xyz, xyz-d50, xyz-d65.
--
--  A component is a number, a percentage, `none` (in the space-separated
--  form), or a calc() that Adi.CSS_Calc.Parse_Number reads as a number;
--  a hue is a number or an angle (deg, grad, rad, turn). Out of range,
--  rgb() channels, alpha, lab/oklab lightness and lch/oklch chroma clamp
--  (CSS Color 4 §5.1, §9). `none` is 0 in a colour on its own and a
--  missing component in color-mix(), which takes the other colour's
--  (CSS Color 4 §13.4). A colour outside sRGB is brought into it with
--  the CSS gamut-mapping algorithm (CSS Color 4 §13.2): it keeps the
--  colour's OKLCh lightness and hue and reduces its chroma.
--
--  A colour without a written alpha is RGB, with one (or an alpha below
--  1 from color-mix()) RGBA; channels round to the nearest, halves up.
--  tools/css_color.py mirrors this unit: both compute in doubles with
--  the same constants, this unit calling libm, which Python's math must
--  match to the last bit for both pipelines to store the same value.
--
--  Not read: relative colours (`rgb(from ...)`), color(), the system
--  colours, light-dark(), and currentcolor inside color-mix().
package Adi.CSS_Color is

   ---------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ---------------------------------------------------------------------

   --  color-mix() nested in color-mix(): past it the colour is invalid.
   Max_Mix_Depth : constant := 16;

   --  Characters a colour holds, white space either side aside: a
   --  longer value is invalid.
   Max_Color_Length : constant := 4096;

   --  The magnitude a component or a hue in degrees is clamped to as it
   --  is read (CSS Values 4 §4: past the supported range a value
   --  clamps). It keeps every conversion finite.
   Max_Component : constant := 1.0E6;

   --  Input, the whole value but for white space either side, in any
   --  case: the colour, or False.
   function Parse
     (Input  : String;
      Result : out Adi.CSS_Styles.Color_Value) return Boolean;

end Adi.CSS_Color;
