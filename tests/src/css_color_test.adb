pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.CSS_Color;
with Adi.CSS_Parser;
with Adi.CSS_Styles;    use Adi.CSS_Styles;
with Adi.Widget;        use Adi.Widget;
with Adi.Widget_Styles; use Adi.Widget_Styles;
with Colors_Styles;
with Test_Support;      use Test_Support;

--  CSS Color 4 and color-mix(): conversions against the specification's
--  sample values, the limits, and tools/css_to_ada.py agreeing with the
--  runtime parser on tests/css/colors.css.
procedure Css_Color_Test is

   function Parse (Text : String; Col : out Color_Value) return Boolean
     renames Adi.CSS_Color.Parse;

   function Reads (Text : String) return Boolean is
      Unused : Color_Value;
   begin
      return Parse (Text, Unused);
   end Reads;

   function Channels (Col : Color_Value; R, G, B : Natural; Tol : Natural := 0) return Boolean is
      CR, CG, CB : Natural;
      A          : Float;
   begin
      Normalize_Color (Col, CR, CG, CB, A);
      return abs (CR - R) <= Tol and then abs (CG - G) <= Tol and then abs (CB - B) <= Tol;
   end Channels;

   function Image (Col : Color_Value) return String is
      CR, CG, CB : Natural;
      A          : Float;
   begin
      Normalize_Color (Col, CR, CG, CB, A);
      return CR'Image & CG'Image & CB'Image & " /" & A'Image & " " & Col.Kind'Image;
   end Image;

   --  Text converts to R, G, B within one per channel.
   procedure Expect (Text : String; R, G, B : Natural; Tol : Natural := 1) is
      Col : Color_Value;
   begin
      if not Parse (Text, Col) then
         Assert (False, Text & " parses");
      else
         Assert (Channels (Col, R, G, B, Tol), Text & " is" & Image (Col));
      end if;
   end Expect;

   procedure Expect_Alpha (Text : String; A : Float) is
      Col : Color_Value;
      R, G, B : Natural;
      CA      : Float;
   begin
      if not Parse (Text, Col) then
         Assert (False, Text & " parses");
      else
         Normalize_Color (Col, R, G, B, CA);
         Assert (abs (CA - A) < 0.001, Text & " has alpha" & CA'Image);
      end if;
   end Expect_Alpha;

   procedure Test_Samples is
   begin
      Section ("CSS Color 4 sample values to sRGB");
      Expect ("oklch(62.8% 0.2577 29.23)", 255, 0, 0);
      Expect ("oklch(51.975% 0.17686 142.495)", 0, 128, 0);
      Expect ("oklch(45.2% 0.313 264.05)", 0, 0, 255);
      Expect ("oklab(0.628 0.2249 0.1258)", 255, 0, 0);
      Expect ("lab(54.29% 80.82 69.91)", 255, 0, 0);
      Expect ("lab(46.28% -47.55 48.59)", 0, 128, 0);
      Expect ("lch(54.29% 106.84 40.85)", 255, 0, 0);
      --  rebeccapurple in each space.
      Expect ("lab(32.39% 38.43 -47.69)", 102, 51, 153);
      Expect ("lch(32.39% 61.24 308.86)", 102, 51, 153);
      Expect ("oklab(0.4403 0.0883 -0.1339)", 102, 51, 153);
      Expect ("oklch(44.03% 0.1603 303.37)", 102, 51, 153);
      Expect ("rebeccapurple", 102, 51, 153, 0);
      Expect ("hsl(120 100% 25%)", 0, 128, 0, 0);
      Expect ("hsl(120deg, 100%, 25%)", 0, 128, 0, 0);
      Expect ("hwb(120 0% 49.8%)", 0, 128, 0);
      Expect ("hwb(90 70% 50%)", 149, 149, 149, 0);
      Expect ("lab(100% 0 0)", 255, 255, 255, 0);
      Expect ("lab(0% 0 0)", 0, 0, 0, 0);
      Expect ("oklch(100% 0 0)", 255, 255, 255, 0);

      Section ("Tailwind v4 palette (published sRGB)");
      Expect ("oklch(63.7% 0.237 25.331)", 16#fb#, 16#2c#, 16#36#);
      Expect ("oklch(62.3% 0.214 259.815)", 16#2b#, 16#7f#, 16#ff#);
      Expect ("oklch(72.3% 0.219 149.579)", 16#00#, 16#c9#, 16#50#);
      Expect ("oklch(79.5% 0.184 86.047)", 16#f0#, 16#b1#, 16#00#);
      Expect ("oklch(20.8% 0.042 265.755)", 16#0f#, 16#17#, 16#2b#);
      Expect ("oklch(70.7% 0.022 261.325)", 16#99#, 16#a1#, 16#af#);
   end Test_Samples;

   procedure Test_Gamut is
      Col : Color_Value;
   begin
      Section ("Out of gamut: the CSS gamut-mapping algorithm");
      --  Chroma reduced at constant OKLCh lightness and hue: not the
      --  clipped (255, 0, 226).
      Expect ("lab(50% 200 0)", 255, 0, 137, 0);
      Expect ("oklch(1 0.4 0)", 255, 255, 255, 0);
      Expect ("oklch(0 0.4 0)", 0, 0, 0, 0);
      Assert (Parse ("oklch(0.9 0.4 140 / 30%)", Col)
              and then Channels (Col, 98, 255, 49) and then Col.Kind = RGBA,
              "a vivid oklch maps into sRGB:" & Image (Col));
   end Test_Gamut;

   procedure Test_Mix is
   begin
      Section ("color-mix()");
      Expect ("color-mix(in srgb, red, blue)", 128, 0, 128, 0);
      Expect ("color-mix(in srgb, red 40%, blue)", 102, 0, 153, 0);
      Expect ("color-mix(in srgb, 40% red, blue)", 102, 0, 153, 0);
      Expect ("color-mix(in hsl, red, blue)", 255, 0, 255, 0);
      Expect ("color-mix(in hsl, hsl(120deg 10% 20%), hsl(30deg 30% 40%))", 84, 92, 61, 0);
      Expect ("color-mix(in oklab, red, blue)", 140, 83, 162);
      Expect ("color-mix(in srgb, rgb(none 0 0), blue)", 0, 0, 128, 0);
      --  Percentages summing under 100% scale the alpha.
      Expect ("color-mix(in srgb, red 20%, blue 20%)", 128, 0, 128, 0);
      Expect_Alpha ("color-mix(in srgb, red 20%, blue 20%)", 0.4);
      --  Premultiplied: a transparent colour lends no hue.
      Expect ("color-mix(in srgb, transparent, blue)", 0, 0, 255, 0);
      Expect_Alpha ("color-mix(in srgb, transparent, blue)", 0.5);
      --  Over 100%, scaled down.
      Expect ("color-mix(in srgb, red 100%, blue 100%)", 128, 0, 128, 0);
      Expect ("color-mix(in lch longer hue, red, blue)", 0, 110, 80);
      Expect ("color-mix(in xyz, red, blue)", 188, 0, 188);

      --  A powerless hue written in the mixing space acts as normal
      --  (CSS Color 4 §4.4.1; §13 makes it missing only where the colour
      --  is converted): 120 and 240 meet at 180.
      Expect ("color-mix(in oklch, oklch(0.5 0 120), oklch(0.5 0.2 240))", 0, 117, 101, 0);
      Expect ("oklch(0.5 0.1 180)", 0, 117, 101, 0);
      --  Converted into the space, a grey's hue is missing and takes the
      --  other's; so does `none`.
      Expect ("color-mix(in oklch, rgb(118 118 118), oklch(0.5 0.2 240))", 43, 115, 160, 0);
      Expect ("color-mix(in oklch, oklch(0.5 0 none), oklch(0.5 0.2 240))", 31, 106, 150, 0);
      Expect ("oklch(0.5 0.1 240)", 31, 106, 150, 0);
   end Test_Mix;

   procedure Test_Limits is
      Col  : Color_Value;
      Deep : Unbounded_String;
   begin
      Section ("Limits");
      --  Max_Mix_Depth color-mix()es nest; one more is invalid.
      for K in 1 .. Adi.CSS_Color.Max_Mix_Depth loop
         Append (Deep, "color-mix(in srgb, ");
      end loop;
      Append (Deep, "red");
      for K in 1 .. Adi.CSS_Color.Max_Mix_Depth loop
         Append (Deep, ", blue)");
      end loop;
      Assert (Reads (To_String (Deep)), "Max_Mix_Depth color-mix()es nest");
      Assert (not Reads ("color-mix(in srgb, " & To_String (Deep) & ", red)"),
              "one more is invalid");

      --  A value past Max_Color_Length is invalid, and is not copied:
      --  1.5 MB under the test's 1 MiB stack.
      declare
         Huge : Unbounded_String := To_Unbounded_String ("rgb(0 0 ");
         Fits : Unbounded_String := To_Unbounded_String ("rgb(0 0 ");
      begin
         for K in 1 .. 1_500_000 loop
            Append (Huge, '0');
         end loop;
         Append (Huge, ")");
         Assert (not Reads (To_String (Huge)), "a 1.5 MB colour is invalid");
         Assert (not Opt_Text_Color.Is_Set
                   (Adi.CSS_Parser.Declaration_Rules ("color", To_String (Huge)).Color),
                 "and so is the declaration");
         while Length (Fits) < Adi.CSS_Color.Max_Color_Length - 2 loop
            Append (Fits, '0');
         end loop;
         Append (Fits, "1)");
         Assert (Length (Fits) = Adi.CSS_Color.Max_Color_Length
                 and then Parse ("  " & To_String (Fits) & "  ", Col)
                 and then Channels (Col, 0, 0, 1),
                 "one of Max_Color_Length reads, white space aside");
         Append (Fits, " ");
         Assert (Reads (To_String (Fits)), "trailing white space is not counted");
         Insert (Fits, 5, "0");
         Assert (not Reads (To_String (Fits)), "one character more is invalid");
      end;

      --  A component past Max_Component clamps to it; nothing overflows.
      Assert (Parse ("rgb(1e400 0 0)", Col) and then Channels (Col, 255, 0, 0),
              "an infinite channel clamps");
      Assert (Reads ("lab(50% 1e30 -1e30 / 1e30)"), "a huge lab coordinate reads");
      Assert (Reads ("oklch(0.5 1e30 1e30deg)"), "a huge chroma and hue read");
      Assert (Reads ("hsl(1e30turn 1e30% -1e30%)"), "huge hsl components read");
      Assert (Reads ("hwb(0 -1e30 1e30)"), "huge hwb components read");
   end Test_Limits;

   procedure Test_Pipeline_Agreement is
      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean := False;

      procedure Compare (Label : String; G : Widget_Style) is
         P : constant Style_Rules :=
           Rules_Of (Definition (Adi.CSS_Parser.Styles_For_Class (Sheet, Label)
                                   (Main_Part).Style).Base);
      begin
         Assert (Intern_Rules (Rules_Of (Definition (G).Base)) = Intern_Rules (P),
                 Label & ": tools/css_to_ada.py and the parser agree");
      end Compare;
   begin
      Section ("tools/css_to_ada.py and the runtime parser agree");
      Adi.CSS_Parser.Load_File (Sheet, "tests/css/colors.css", OK);
      Assert (OK, "the corpus is readable from the repository root");
      if not OK then
         return;
      end if;
      Compare ("c01", Colors_Styles.C01_Class_Widget);
      Compare ("c02", Colors_Styles.C02_Class_Widget);
      Compare ("c03", Colors_Styles.C03_Class_Widget);
      Compare ("c04", Colors_Styles.C04_Class_Widget);
      Compare ("c05", Colors_Styles.C05_Class_Widget);
      Compare ("c06", Colors_Styles.C06_Class_Widget);
      Compare ("c07", Colors_Styles.C07_Class_Widget);
      Compare ("c08", Colors_Styles.C08_Class_Widget);
      Compare ("c09", Colors_Styles.C09_Class_Widget);
      Compare ("c10", Colors_Styles.C10_Class_Widget);
      Compare ("c11", Colors_Styles.C11_Class_Widget);
      Compare ("c12", Colors_Styles.C12_Class_Widget);
      Compare ("c13", Colors_Styles.C13_Class_Widget);
      Compare ("c14", Colors_Styles.C14_Class_Widget);
      Compare ("c15", Colors_Styles.C15_Class_Widget);
      Compare ("c16", Colors_Styles.C16_Class_Widget);
      Compare ("c17", Colors_Styles.C17_Class_Widget);
      Compare ("c18", Colors_Styles.C18_Class_Widget);
      Compare ("c19", Colors_Styles.C19_Class_Widget);
      Compare ("c20", Colors_Styles.C20_Class_Widget);
      Compare ("c21", Colors_Styles.C21_Class_Widget);
      Compare ("c22", Colors_Styles.C22_Class_Widget);
      Compare ("c23", Colors_Styles.C23_Class_Widget);
      Compare ("c24", Colors_Styles.C24_Class_Widget);
      Compare ("c25", Colors_Styles.C25_Class_Widget);
      Compare ("c26", Colors_Styles.C26_Class_Widget);
      Compare ("c27", Colors_Styles.C27_Class_Widget);
      Compare ("c28", Colors_Styles.C28_Class_Widget);
      Compare ("c29", Colors_Styles.C29_Class_Widget);
      Compare ("c30", Colors_Styles.C30_Class_Widget);
      Compare ("c31", Colors_Styles.C31_Class_Widget);
      Compare ("c32", Colors_Styles.C32_Class_Widget);
      Compare ("c33", Colors_Styles.C33_Class_Widget);
      Compare ("c34", Colors_Styles.C34_Class_Widget);
      Compare ("c35", Colors_Styles.C35_Class_Widget);
      Compare ("c36", Colors_Styles.C36_Class_Widget);
      Compare ("c37", Colors_Styles.C37_Class_Widget);
      Compare ("c38", Colors_Styles.C38_Class_Widget);
      Compare ("c39", Colors_Styles.C39_Class_Widget);
      Compare ("c40", Colors_Styles.C40_Class_Widget);
      Compare ("c41", Colors_Styles.C41_Class_Widget);
      Compare ("c42", Colors_Styles.C42_Class_Widget);
      Compare ("c43", Colors_Styles.C43_Class_Widget);
      Compare ("c44", Colors_Styles.C44_Class_Widget);
      Compare ("c45", Colors_Styles.C45_Class_Widget);
      Compare ("c46", Colors_Styles.C46_Class_Widget);
      Compare ("edges", Colors_Styles.Edges_Class_Widget);
      Compare ("shadow", Colors_Styles.Shadow_Class_Widget);
      Compare ("shadow2", Colors_Styles.Shadow2_Class_Widget);
      Compare ("grad", Colors_Styles.Grad_Class_Widget);
   end Test_Pipeline_Agreement;

begin
   Start_Suite ("CSS Color Test");
   Test_Samples;
   Test_Gamut;
   Test_Mix;
   Test_Limits;
   Test_Pipeline_Agreement;
   Finish;
end Css_Color_Test;
