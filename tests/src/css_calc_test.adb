pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.CSS_Calc;   use Adi.CSS_Calc;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Test_Support;   use Test_Support;

--  calc(), min(), max() and clamp(): what folds, what is kept, what
--  each evaluates to, and what the grammar refuses.
procedure Css_Calc_Test is

   --  A container 400 wide and a 16-pixel font.
   function Leaf (Part : Length_Value) return Float is
     (case Part.Unit is
         when Pct    => Part.Amount / 100.0 * 400.0,
         when Em     => Part.Amount * 16.0,
         when Root_Em => Part.Amount * 10.0,
         when others => Part.Amount);

   function Near (A, B : Float) return Boolean is (abs (A - B) < 0.001);

   function Read (Text : String) return Length_Value is
      L : Length_Value;
   begin
      Assert (Parse (Text, L), Text & " reads");
      return L;
   end Read;

   function Value_Of (Text : String) return Float is
     (Evaluate (Read (Text), Leaf'Access));

   procedure Folds (Text : String; Want : Length_Value) is
      L : constant Length_Value := Read (Text);
   begin
      Assert (L.Unit = Want.Unit and then Near (L.Amount, Want.Amount),
              Text & " folds to" & Want.Amount'Image & " " & Want.Unit'Image & ", got"
              & L.Amount'Image & " " & L.Unit'Image);
   end Folds;

   procedure Is_Kept (Text : String; Want : Float) is
      L : constant Length_Value := Read (Text);
   begin
      Assert (L.Unit = Calc, Text & " is kept as an expression");
      Assert (Near (Evaluate (L, Leaf'Access), Want),
              Text & " is" & Want'Image & ", got" & Evaluate (L, Leaf'Access)'Image);
   end Is_Kept;

   procedure Refused (Text : String) is
      L : Length_Value;
   begin
      Assert (not Parse (Text, L), Text & " is refused");
   end Refused;

   --  Before, Unit N times, After; built on the heap, as a page's text
   --  is.
   function Run (Before, Unit : String; N : Natural; After : String) return String is
      R : Unbounded_String := To_Unbounded_String (Before);
   begin
      for K in 1 .. N loop
         Append (R, Unit);
      end loop;
      Append (R, After);
      return To_String (R);
   end Run;

begin
   Start_Suite ("CSS Calc Test");

   Section ("one unit folds to a length");
   Folds ("calc(10px + 5px)", Px (15.0));
   Folds ("calc(2 * 3em)", Em (6.0));
   Folds ("calc(100% / 4)", Pct (25.0));
   Folds ("CALC(10PX - 4PX)", Px (6.0));
   Folds ("calc(10px - 10px)", Px (0.0));
   Folds ("calc(10px + 2px * 3)", Px (16.0));
   Folds ("calc((10px + 2px) * 3)", Px (36.0));
   Folds ("calc(calc(1rem) * 2)", Root_Em (2.0));
   Folds ("min(10px, 20px, 4px)", Px (4.0));
   Folds ("max(10px, 20px)", Px (20.0));
   Folds ("clamp(1px, 5px, 3px)", Px (3.0));
   Folds ("calc(-10px + 25px)", Px (15.0));
   Folds ("calc(1e1px)", Px (10.0));
   Folds ("calc(2em)", Em (2.0));
   Folds ("calc(.5em)", Em (0.5));
   Folds ("calc(1.5dp + 1dip)", Dip (2.5));
   Folds ("calc(3pix)", Pix (3.0));
   Folds ("calc(10vw)", Vw (10.0));
   Folds ("calc(7vh)", Vh (7.0));
   Folds ("calc(28svh)", Vh (28.0));
   Folds ("calc(2lvw + 1dvi)", Vw (3.0));
   Folds ("calc(4vb)", Vh (4.0));
   Folds ("calc(2vmin + 3svmin)", Vmin (5.0));
   Folds ("max(1vmax, 2dvmax)", Vmax (2.0));
   Folds ("calc(2ex)", Em (1.0));
   Folds ("calc(4ch + 1em)", Em (3.0));
   --  A division by zero is zero, folded as it is evaluated.
   Folds ("calc(100% / (1 - 1))", Px (0.0));
   Folds ("min(10px / (1 - 1), 5px)", Px (0.0));

   Section ("more than one unit is kept, and evaluated");
   Is_Kept ("calc(100% - 20px)", 380.0);
   Is_Kept ("calc(100% - -10px)", 410.0);
   Is_Kept ("calc(1em + 2px)", 18.0);
   Is_Kept ("calc(  ( 50% + 1em )  /  2 )", 108.0);
   Is_Kept ("min(100%, 300px)", 300.0);
   Is_Kept ("max(1em, 10px + 5%)", 30.0);
   Is_Kept ("clamp(10px, 50%, 20em)", 200.0);
   Is_Kept ("clamp(10px, 100%, 20em)", 320.0);
   Is_Kept ("calc(2rem + min(1em, 50%))", 36.0);
   Is_Kept ("calc(100% / 3 - 2 * 1em)", 400.0 / 3.0 - 32.0);

   Section ("an expression is kept once");
   declare
      A : constant Length_Value := Read ("calc(100% - 7px)");
      Count : constant Natural := Node_Count;
      B : constant Length_Value := Read ("calc( 100%  -  7px )");
   begin
      Assert (A = B, "the same expression is the same length");
      Assert (Node_Count = Count, "and takes no more room");
      Assert (Read ("calc(100% - 8px)") /= A, "another is another");
   end;

   Section ("close numbers are different expressions");
   Assert (Read ("calc(100% * 0.33333)") /= Read ("calc(100% * 0.33334)"),
           "a fifth decimal tells them apart");
   Assert (Read ("calc(1e20px + 10%)") /= Read ("calc(5e20px + 10%)"),
           "so do large magnitudes");

   Section ("Ada builds what the text reads");
   Assert (Calc (+Pct (100.0) - (+Px (16.0))) = Read ("calc(100% - 16px)"),
           "a difference");
   Assert (Calc (Clamp (+Px (10.0), +Pct (50.0), (+Em (20.0)))) = Read ("clamp(10px, 50%, 20em)"),
           "clamp()");
   Assert (Calc ((+Px (2.0)) * Num (3.0)) = Px (6.0), "one unit folds");
   Assert (Calc (Min (+Read ("calc(100% - 16px)"), +Px (300.0)))
           = Read ("min(calc(100% - 16px), 300px)"),
           "an expression nests in another");
   declare
      procedure Raises (E : access function return Length_Value; What : String) is
         L : Length_Value;
      begin
         L := E.all;
         Assert (False, What & " raises, got " & Image (L));
      exception
         when Constraint_Error =>
            Assert (True, What & " raises");
      end Raises;
      function Length_Times_Length return Length_Value is (Calc ((+Px (1.0)) * (+Px (2.0))));
      function Length_Plus_Number return Length_Value is (Calc (+Px (1.0) + Num (2.0)));
      function By_Zero return Length_Value is (Calc ((+Px (1.0)) / Num (0.0)));
      function A_Number return Length_Value is (Calc (Num (1.0) + Num (2.0)));
   begin
      Raises (Length_Times_Length'Access, "a length times a length");
      Raises (Length_Plus_Number'Access, "a length plus a number");
      Raises (By_Zero'Access, "a division by a literal zero");
      Raises (A_Number'Access, "a number");
   end;

   Section ("percentages");
   Assert (Has_Percent (Read ("calc(100% - 20px)")), "an expression with a percentage has one");
   Assert (not Has_Percent (Read ("calc(1em + 2px)")), "one without has none");
   Assert (Has_Percent (Pct (5.0)) and then not Has_Percent (Px (5.0)), "plain lengths say so too");

   Section ("text");
   Assert (Image (Read ("calc(100% - 20px)")) = "calc(100% - 20px)",
           "an expression's text: " & Image (Read ("calc(100% - 20px)")));
   Assert (Image (Read ("min(100%, 300px)")) = "calc(min(100%, 300px))",
           "a function's text: " & Image (Read ("min(100%, 300px)")));
   Assert (Image (Read ("calc(1.25em + 1px)")) = "calc(1.25em + 1px)",
           "a fraction's text: " & Image (Read ("calc(1.25em + 1px)")));
   Assert (Image (Px (12.0)) = "12px", "a length's text");
   Assert (Image (Read ("calc(5vmin + 1vmax)")) = "calc(5vmin + 1vmax)",
           "viewport units' text: " & Image (Read ("calc(5vmin + 1vmax)")));
   Assert (Image (Read ("calc(1234567px + 1%)")) = "calc(1234567px + 1%)",
           "a large whole number: " & Image (Read ("calc(1234567px + 1%)")));
   Assert (Image (Read ("calc(1e7px + 1%)")) = "calc(1.00000E+07px + 1%)",
           "and one past it, in E form: " & Image (Read ("calc(1e7px + 1%)")));
   Assert (Image (Read ("calc(0.00001px + 1%)")) = "calc(1.00000E-05px + 1%)",
           "a small one: " & Image (Read ("calc(0.00001px + 1%)")));
   Assert (Image (Read ("calc(0.5px + 1%)")) = "calc(0.5px + 1%)",
           "a fraction: " & Image (Read ("calc(0.5px + 1%)")));

   Section ("evaluation");
   Assert (Near (Evaluate (Px (12.0), Leaf'Access), 12.0), "a plain length is its leaf");
   Assert (Near (Evaluate ((Amount => 1.0E9, Unit => Calc), Leaf'Access), 0.0),
           "a Calc length naming nothing is zero");
   Assert (Near (Value_Of ("calc(100% * 0 + 1em)"), 16.0), "a zero factor");
   Assert (Near (Value_Of ("min(min(1e38px, 1%) * 1e38, 5px)"), 0.0),
           "an overflow while evaluating makes the whole zero");
   Assert (Read ("min(-0px, 5%)") = Calc (Min (+Px (0.0), +Pct (5.0))),
           "zero has no sign");

   Section ("what the grammar refuses");
   Refused ("10px");
   Refused ("calc(1svx)");
   Refused ("calc(1s)");
   Refused ("calc(1xvh)");
   Refused ("calc(10px+5px)");
   Refused ("calc(10px -5px)");
   Refused ("calc(10px * 5px)");
   Refused ("calc(10px / 2px)");
   Refused ("calc(10px / 0)");
   Refused ("calc(1e39px)");
   Refused ("calc(1e30px * 1e10)");
   Refused ("calc(1e30px * 1e10 + 1%)");
   Refused ("calc(5)");
   Refused ("calc(10px + 5)");
   Refused ("calc(10 foo)");
   Refused ("calc(10furlongs)");
   Refused ("calc()");
   Refused ("calc(var(--x))");
   Refused ("calc(10px");
   Refused ("calc(1px) 2px");
   Refused ("calc(1px))");
   Refused ("min(1px, 5)");
   Refused ("clamp(1px, 2px)");
   Refused ("calc(1px, 2px)");
   Refused ("calc(.px)");
   Refused ("calc(1.px)");
   declare
      Deep : constant String := [1 .. 40 => '('];
      Shut : constant String := [1 .. 40 => ')'];
   begin
      Refused ("calc(" & Deep & "1px" & Shut & ")");
   end;
   declare
      function Chain (N : Positive) return String is
        (if N = 1 then "1px + 1%" else "1px + 1% + " & Chain (N - 1));
   begin
      Refused ("calc(" & Chain (200) & ")");
      Is_Kept ("calc(" & Chain (20) & ")", 20.0 + 80.0);

      --  The longest chain Max_Expression_Nodes allows, 4 nodes a link:
      --  its tree is as deep as it has links twice over, and is
      --  folded, keyed, evaluated and printed by recursion.
      declare
         Links : constant := (Max_Expression_Nodes + 1) / 4;
         L     : Length_Value;
      begin
         Is_Kept ("calc(" & Chain (Links) & ")", Float (Links) * 5.0);
         Refused ("calc(" & Chain (Links + 1) & ")");
         L := Read ("calc(" & Chain (Links) & ")");
         --  "calc", each "1px" and "1%", and each "(... + ...)".
         Assert (Image (L)'Length = 4 + Links * 5 + (2 * Links - 1) * 5,
                 "and printed whole:" & Image (L)'Length'Image);
      end;
   end;

   Section ("resolutions");
   declare
      procedure Resolves (Text : String; Want : Float) is
         L  : Length_Value;
         Ok : constant Boolean := Parse (Text, L, Resolutions);
      begin
         Assert (Ok and then L.Unit = Px and then Near (L.Amount, Want),
                 Text & " is" & Want'Image & " dppx, got" & L.Amount'Image & " " & L.Unit'Image);
      end Resolves;
      procedure Not_A_Resolution (Text : String) is
         L : Length_Value;
      begin
         Assert (not Parse (Text, L, Resolutions), Text & " is no resolution");
      end Not_A_Resolution;
   begin
      Resolves ("calc(2dppx)", 2.0);
      Resolves ("calc(1x + 96dpi)", 2.0);
      Resolves ("calc(96dpcm)", 2.54);
      Resolves ("min(3x, 96dpcm * 2)", 3.0);
      Resolves ("min(3x, 2x)", 2.0);
      Resolves ("clamp(1x, 1.5e0x, 2x)", 1.5);
      Not_A_Resolution ("calc(1px)");
      Not_A_Resolution ("calc(1x + 1em)");
      Not_A_Resolution ("calc(50%)");
      Not_A_Resolution ("calc(2)");
      Not_A_Resolution ("calc(1dp)");
      Refused ("calc(2dppx)");
      Refused ("calc(1x)");
   end;

   Section ("page-sized input");
   declare
      L : Length_Value;
   begin
      Assert (not Parse (Run ("calc(", "1", 4_000_000, "px)"), L),
              "a number four million digits long is refused");
      Assert (Parse (Run ("calc(.", "0", 4_000_000, "1px)"), L)
              and then L.Unit = Px and then L.Amount = 0.0,
              "four million decimals fold to a length");
      Assert (not Parse (Run ("calc(", "a", 4_000_000, "(1px))"), L),
              "a function name four million letters long is refused");
   end;

   --  Fills the table, which is never emptied: last.
   Section ("the table holds Max_Nodes");
   declare
      L      : Length_Value;
      K      : Natural := 0;
      Filled : Boolean := True;

      --  A new expression of Terms + 1 leaves, 2 * Terms + 1 nodes.
      function Fresh (Terms : Positive) return String is
         R : Unbounded_String;
      begin
         K := K + 1;
         R := To_Unbounded_String ("calc(" & K'Image (2 .. K'Image'Last) & "px");
         for T in 1 .. Terms loop
            Append (R, (case T mod 3 is when 1 => " + 1%", when 2 => " + 1em", when others => " + 1rem"));
         end loop;
         Append (R, ")");
         return To_String (R);
      end Fresh;

      --  Fresh (Terms) is kept, taking its nodes.
      function Takes (Terms : Positive) return Boolean is
         Before : constant Natural := Node_Count;
      begin
         return Parse (Fresh (Terms), L) and then Node_Count = Before + 2 * Terms + 1;
      end Takes;

      Kept : constant Length_Value := Read ("calc(100% - 7px)");
   begin
      while Filled and then Max_Nodes - Node_Count > 7 loop
         Filled := Takes (1);
      end loop;
      if Max_Nodes - Node_Count = 6 then
         Filled := Filled and then Takes (1);
      end if;
      Assert (Filled and then Max_Nodes - Node_Count in 3 | 5 | 7,
              "3, 5 or 7 nodes left:" & Natural'(Max_Nodes - Node_Count)'Image);
      declare
         Left  : constant Natural := Max_Nodes - Node_Count;
         Terms : constant Positive := (Left - 1) / 2;
      begin
         Assert (not Parse (Fresh (Terms + 1), L) and then Node_Count = Max_Nodes - Left,
                 "an expression past what is left is refused whole");
         Assert (Takes (Terms) and then Node_Count = Max_Nodes,
                 "one reaching Max_Nodes is kept");
      end;
      Assert (not Parse (Fresh (1), L) and then Node_Count = Max_Nodes,
              "once full, a new one is refused");
      Assert (Read ("calc(100% - 7px)") = Kept, "and one kept before still reads");
   end;

   Finish;
end Css_Calc_Test;
