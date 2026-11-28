pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.CSS_Media;         use Adi.CSS_Media;
with Test_Support;          use Test_Support;

--  Media queries against a viewport, and sheets resolved by them.
procedure CSS_Media_Test is

   Wide   : constant Viewport := (Width => 1200.0, Height => 800.0, Ratio => 1.0);
   Narrow : constant Viewport := (Width => 400.0, Height => 800.0, Ratio => 2.0);

   procedure Expect (Query : String; View : Viewport; Want : Boolean) is
   begin
      Assert (Matches (Query, View) = Want,
              "'" & Query & "' " & (if Want then "holds" else "does not hold")
              & " at" & Integer'Image (Integer (View.Width)) & "px");
   end Expect;

   procedure Expect_Sheet (CSS : String; View : Viewport; Want, What : String) is
      Got : constant String := Apply (CSS, View);
   begin
      Assert (Got = Want, What & ": got """ & Got & """");
   end Expect_Sheet;

   --  Open N times, then Inner, then Close N times; built on the heap,
   --  as a page's text is.
   function Nest (Open, Inner, Close : String; N : Natural) return String is
      R : Unbounded_String;
   begin
      for K in 1 .. N loop
         Append (R, Open);
      end loop;
      Append (R, Inner);
      for K in 1 .. N loop
         Append (R, Close);
      end loop;
      return To_String (R);
   end Nest;

   --  Before, Unit N times, After.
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
   Start_Suite ("css_media_test");

   Section ("width and height");
   Expect ("(min-width: 640px)", Wide, True);
   Expect ("(min-width: 640px)", Narrow, False);
   Expect ("(max-width: 639px)", Narrow, True);
   Expect ("(max-width: 639px)", Wide, False);
   Expect ("(min-width: 40em)", Wide, True);
   Expect ("(min-width:40em)", Narrow, False);
   Expect ("(width >= 640px)", Wide, True);
   Expect ("(width < 640px)", Narrow, True);
   Expect ("(400px <= width <= 700px)", Narrow, True);
   Expect ("(400px <= width <= 700px)", Wide, False);
   Expect ("(min-height: 700px)", Wide, True);
   Expect ("(orientation: landscape)", Wide, True);
   Expect ("(orientation: portrait)", Narrow, True);
   Expect ("(min-aspect-ratio: 4/3)", Wide, True);
   Expect ("(min-aspect-ratio: 4/3)", Narrow, False);

   Section ("math functions");
   Expect ("(max-width: calc(1120px - 1px))", Wide, False);
   Expect ("(max-width: calc(1120px - 1px))", Narrow, True);
   Expect ("(min-width:calc(1120px - 1px))", Wide, True);
   Expect ("(MIN-WIDTH: CALC(70EM + 20PX))", Wide, True);
   Expect ("(min-width: calc(70em + 81px))", Wide, False);
   Expect ("(max-width: min(1300px, 70rem))", Wide, False);
   Expect ("(max-width: min(1300px, 70rem))", Narrow, True);
   Expect ("(min-width: max(300px, 10em))", Narrow, True);
   Expect ("(min-width: max(300px, 30em))", Narrow, False);
   Expect ("(min-width: clamp(500px, 50em, 1000px))", Wide, True);
   Expect ("(min-width: clamp(500px, 50em, 1000px))", Narrow, False);
   Expect ("(max-width: calc(min(100em, 1300px) - max(1px, calc(0.5em - 7px))))", Wide, True);
   Expect ("(max-width: calc(min(100em, 1300px) - max(1px, calc(0.5em - 7px)) - 100px))", Wide, False);
   Expect ("(max-width: calc(2 * 300px))", Narrow, True);
   Expect ("(max-width: calc(1200px / 3))", Narrow, True);
   Expect ("(width <= calc(1200px + 0.5em))", Wide, True);
   Expect ("(calc(300px + 1em) < width < calc(50em))", Narrow, True);
   Expect ("(calc(300px + 1em) < width < calc(50em))", Wide, False);
   Expect ("screen and (max-width: calc(500px)), print", Narrow, True);
   --  A percentage is of nothing in a query; other units are not read.
   Expect ("(max-width: calc(100% - 1px))", Narrow, False);
   Expect ("(min-width: calc(100% - 1px))", Wide, False);
   Expect ("(max-width: min(100%, 2000px))", Narrow, False);
   Expect ("(min-width: calc(10vw))", Wide, False);
   Expect ("(max-width: calc(10vw))", Wide, False);
   --  What calc() refuses.
   Expect ("(max-width: calc(2))", Narrow, False);
   Expect ("(max-width: calc(5px * 2px))", Narrow, False);
   Expect ("(max-width: calc(5px / 0))", Narrow, False);
   Expect ("(max-width: calc(500px +))", Narrow, False);
   Expect ("(max-width: calc(500px)", Narrow, False);
   Expect ("(max-width: calc(500px) 1px)", Narrow, False);
   Expect ("(max-width: frobnicate(500px))", Narrow, False);

   Section ("values");
   --  Numbers are CSS numbers.
   Expect ("(min-width: 1e3px)", Wide, True);
   Expect ("(min-width: 1e3px)", Narrow, False);
   Expect ("(max-width: 4.5E2px)", Narrow, True);
   Expect ("(max-width: 25e-1em)", Narrow, False);
   Expect ("(min-width: +.5em)", Narrow, True);
   Expect ("(min-width: 5.px)", Wide, False);
   Expect ("(min-width: 2 px)", Wide, False);
   --  A length is 0 without a unit; another number wants one.
   Expect ("(min-width: 0)", Wide, True);
   Expect ("(max-width: 0)", Wide, False);
   Expect ("(min-width: 1e3)", Wide, False);
   --  A value of the feature's type, and no other.
   Expect ("(min-width: 2dppx)", Wide, False);
   Expect ("(min-resolution: 2px)", Narrow, False);
   Expect ("(min-resolution: 1e0x)", Narrow, True);
   Expect ("(-webkit-min-device-pixel-ratio: 2dppx)", Narrow, False);
   Expect ("(min-aspect-ratio: 4/3px)", Wide, False);
   Expect ("(min-aspect-ratio: 1.2)", Wide, True);
   Expect ("(max-aspect-ratio: 16 / 9)", Wide, True);
   Expect ("(min-aspect-ratio: -4/3)", Narrow, False);
   Expect ("(max-aspect-ratio: -4/3)", Wide, False);
   Expect ("(width < 2dppx)", Wide, False);
   Expect ("(resolution >= 2x)", Narrow, True);
   Expect ("(1x <= resolution)", Narrow, True);
   Expect ("(width < height)", Narrow, False);
   Expect ("(max-resolution: infinite)", Wide, True);
   Expect ("(min-resolution: infinite)", Wide, False);
   --  A negative length or resolution is valid and compares as it is
   --  (Media Queries 4, 2.4.3).
   Expect ("(min-width: -100px)", Wide, True);
   Expect ("(max-width: -1px)", Narrow, False);
   Expect ("(width > -5px)", Narrow, True);
   Expect ("(-100px < width)", Narrow, True);
   Expect ("(width <= -5px)", Narrow, False);
   Expect ("(min-width: calc(-100px))", Narrow, True);
   Expect ("(max-width: calc(100px - 200px))", Wide, False);
   Expect ("(max-resolution: -1dppx)", Narrow, False);
   Expect ("(min-resolution: -300dpi)", Narrow, True);
   --  Math functions of resolutions.
   Expect ("(min-resolution: calc(1dppx + 96dpi))", Narrow, True);
   Expect ("(min-resolution: calc(1dppx + 96dpi))", Wide, False);
   Expect ("(min-resolution: max(1x, 150dpi))", Narrow, True);
   Expect ("(max-resolution: clamp(1dppx, 2.54dpcm, 3x))", Wide, True);
   Expect ("(min-resolution: calc(1dppx + 1px))", Narrow, False);
   Expect ("(min-width: calc(1dppx))", Wide, False);
   Expect ("(min-resolution: calc(2dppx - 1))", Narrow, False);
   Expect ("(min-resolution: calc(50%))", Narrow, False);
   Expect ("(min-aspect-ratio: calc(4 / 3))", Wide, False);

   Section ("types and logic");
   Expect ("screen", Wide, True);
   Expect ("all", Wide, True);
   Expect ("print", Wide, False);
   Expect ("only screen and (min-width: 640px)", Wide, True);
   Expect ("screen and (min-width: 640px)", Narrow, False);
   Expect ("not print", Wide, True);
   Expect ("not screen and (min-width: 640px)", Narrow, True);
   Expect ("print, (max-width: 500px)", Narrow, True);
   Expect ("print, (max-width: 500px)", Wide, False);
   Expect ("(min-width: 640px) and (max-width: 1000px)", Wide, False);
   Expect ("(max-width: 500px) or (min-width: 1000px)", Wide, True);
   Expect ("not (min-width: 640px)", Narrow, True);
   Expect ("((min-width: 640px) and (orientation: landscape))", Wide, True);

   Section ("the environment");
   Expect ("(prefers-color-scheme: light)", Wide, True);
   Expect ("(prefers-color-scheme: dark)", Wide, False);
   Expect ("(prefers-reduced-motion: reduce)", Wide, False);
   Expect ("(hover: hover)", Wide, True);
   Expect ("(pointer: coarse)", Wide, False);
   Expect ("(min-resolution: 2dppx)", Narrow, True);
   Expect ("(min-resolution: 2dppx)", Wide, False);
   Expect ("(-webkit-min-device-pixel-ratio: 2)", Narrow, True);
   Expect ("(min-resolution: 192dpi)", Narrow, True);
   Expect ("(unknown-feature: 3)", Wide, False);
   Expect ("(min-width: banana)", Wide, False);
   Expect ("", Wide, True);

   Section ("sheets");
   Expect_Sheet ("a{b:c}@media (min-width: 640px){p{x:1}}d{e:f}", Wide,
                 "a{b:c}p{x:1}d{e:f}", "a matching block gives up its rules");
   Expect_Sheet ("a{b:c}@media (min-width: 640px){p{x:1}}d{e:f}", Narrow,
                 "a{b:c}d{e:f}", "one that does not is dropped");
   Expect_Sheet ("@media screen{@media (max-width: 500px){p{x:1}}q{y:2}}", Narrow,
                 "p{x:1}q{y:2}", "nested blocks resolve too");
   Expect_Sheet ("@media screen{@media (max-width: 500px){p{x:1}}q{y:2}}", Wide,
                 "q{y:2}", "a nested block that does not hold is dropped");
   Expect_Sheet ("@import url(x.css);@charset ""utf-8"";a{b:c}", Wide,
                 "a{b:c}", "statements are dropped");
   Expect_Sheet ("@font-face{font-family:x;src:url(y)}@keyframes k{from{a:b}to{a:c}}a{b:c}", Wide,
                 "a{b:c}", "font faces and keyframes are dropped");
   Expect_Sheet ("@supports (display:grid){a{b:c}}d{e:f}", Wide, "a{b:c}d{e:f}",
                 "a supports block that holds gives up its rules");
   Expect_Sheet ("@supports (display:frobnicate){a{b:c}}d{e:f}", Wide, "d{e:f}",
                 "one that does not is dropped");
   Expect_Sheet ("@supports (fill:red) and (stroke-dasharray:4 2){a{b:c}}d{e:f}", Wide,
                 "a{b:c}d{e:f}", "the SVG painting properties are supported");
   Expect_Sheet ("@supports (stroke-miterlimit:0.5){a{b:c}}d{e:f}", Wide, "d{e:f}",
                 "and their invalid values are not");
   Expect_Sheet ("@supports (display:grid){@media (max-width: 500px){p{x:1}}q{y:2}}", Narrow,
                 "p{x:1}q{y:2}", "@media inside @supports");
   Expect_Sheet ("@supports (display:grid){@media (max-width: 500px){p{x:1}}q{y:2}}", Wide,
                 "q{y:2}", "@media inside @supports that does not hold");
   Expect_Sheet ("@media screen{@supports not (display:grid){p{x:1}}@supports (color:red){q{y:2}}}",
                 Wide, "q{y:2}", "@supports inside @media");
   Assert (Answers (Queries ("@supports (x:y){@media (min-width: 640px){}}"), Wide) = "1",
           "the queries inside a supports block are collected, whether it holds or not");
   Expect_Sheet ("@layer base{a{b:c}}@layer x, y;d{e:f}", Wide, "a{b:c}d{e:f}", "layers give up their rules");
   --  Nested in a style rule (CSS Nesting 1 3.2).
   Expect_Sheet ("a{b:c;@media (min-width: 640px){d:e;&:hover{f:g}}h:i}", Wide,
                 "a{b:c;;d:e;&:hover{f:g};h:i}", "a nested @media gives its block to the rule");
   Expect_Sheet ("a{b:c;@media (min-width: 640px){d:e}h:i}", Narrow,
                 "a{b:c;h:i}", "and gives nothing when it does not hold");
   Expect_Sheet ("a{&:hover{@supports (display:grid){@layer x{d:e}}}}", Wide,
                 "a{&:hover{;;d:e;;}}", "nested in a nested rule, and @supports and @layer alike");
   Expect_Sheet ("a{@property --x{syntax:'*'}@frob x;@frob y}b{c:d}", Wide,
                 "a{}b{c:d}", "another at-rule nested in a rule is dropped, a statement to the "
                 & "block's end");
   Assert (Answers (Queries ("a{@media (min-width: 640px){b:c}}"), Narrow) = "0"
             and then Answers (Queries ("a{@media (min-width: 640px){b:c}}"), Wide) = "1",
           "a nested @media's query is collected");
   Expect_Sheet ("a{content:""@media print{""}b{c:d}", Wide, "a{content:""@media print{""}b{c:d}",
                 "an at sign in a string is text");
   Expect_Sheet ("/* @media print { */a{b:c}", Wide, "/* @media print { */a{b:c}",
                 "an at sign in a comment is text");
   Expect_Sheet ("@media print{a{content:""}""}}b{c:d}", Wide, "b{c:d}",
                 "a brace in a string does not end a block");
   Expect_Sheet ("@media (min-width: 640px){a{b:c}", Wide, "a{b:c}",
                 "an unclosed block runs to the end");

   Section ("supports conditions");
   declare
      procedure Expect_Supports (Condition : String; Want : Boolean; Alone : Boolean := False) is
      begin
         Assert (Supports (Condition, Declaration_Alone => Alone) = Want,
                 "'" & Condition & "' " & (if Want then "holds" else "does not hold"));
      end Expect_Supports;
   begin
      Expect_Supports ("(display: grid)", True);
      Expect_Supports ("( DISPLAY : Grid )", True);
      Expect_Supports ("(display: frobnicate)", False);
      Expect_Supports ("(frobnicate: 1)", False);
      Expect_Supports ("(-webkit-appearance: none)", False);
      Expect_Supports ("(display:)", False);
      Expect_Supports ("(--x: anything at all)", True);
      Expect_Supports ("(color: var(--c))", True);
      Expect_Supports ("(color: inherit)", True);
      Expect_Supports ("(display: unset)", True);
      Expect_Supports ("(display: inherit)", False);
      Expect_Supports ("(width: revert)", False);
      Expect_Supports ("(color: Revert-Layer)", False);
      Expect_Supports ("(color: red !important)", True);
      Expect_Supports ("(color: red ! IMPORTANT)", True);
      Expect_Supports ("(width: calc(1px + 2%))", True);
      Expect_Supports ("(content: "")"")", True);
      Expect_Supports ("(display: /* a comment */ grid)", True);
      Expect_Supports ("not (display: frobnicate)", True);
      Expect_Supports ("not (display: grid)", False);
      Expect_Supports ("NOT (display: grid)", False);
      Expect_Supports ("(display: grid) and (color: red)", True);
      Expect_Supports ("(display: grid) and (x: y)", False);
      Expect_Supports ("(x: y) or (display: flex)", True);
      Expect_Supports ("(x: y) or (z: w)", False);
      Expect_Supports ("(display: grid) and (color: red) or (x: y)", False);
      Expect_Supports ("(display: grid) or (x: y) and (color: red)", False);
      Expect_Supports ("((display: grid) or (x: y)) and (color: red)", True);
      Expect_Supports ("(not (x: y)) and (display: block)", True);
      Expect_Supports ("not ((x: y) or (display: grid))", False);
      Expect_Supports ("(display: grid)and (color: red)", True);
      Expect_Supports ("(display: grid) and(color: red)", False);
      Expect_Supports ("not(display: grid)", False);
      Expect_Supports ("not not (display: grid)", False);
      Expect_Supports ("selector(a > b.c)", True);
      Expect_Supports ("selector( p:has(> img) )", True);
      Expect_Supports ("SELECTOR(a::before)", True);
      Expect_Supports ("selector(:frobnicate)", False);
      Expect_Supports ("selector(a, b)", False);
      Expect_Supports ("selector(a > b ,c)", False);
      Expect_Supports ("selector(:is(a, b) > c)", True);
      Expect_Supports ("selector([title=""a,b""])", True);
      Expect_Supports ("selector()", False);
      Expect_Supports ("not selector(:frobnicate)", True);
      Expect_Supports ("font-tech(color-COLRv1)", False);
      Expect_Supports ("not font-format(woff2)", True);
      Expect_Supports ("(foo bar)", False);
      Expect_Supports ("not (foo bar)", True);
      Expect_Supports ("(foo bar) or (display: grid)", True);
      Expect_Supports ("()", False);
      Expect_Supports ("", False);
      Expect_Supports ("display: grid", False);
      Expect_Supports ("display: grid", True, Alone => True);
      Expect_Supports ("display: frobnicate", False, Alone => True);
      Expect_Supports ("not (display: grid)", False, Alone => True);
      Expect_Supports ("(display: grid) junk", False);
      Expect_Supports ("(display: grid))", False);
      Expect_Supports ("(display: grid", True);
   end;

   --  Literals as the rule parser reads them.
   Expect_Sheet ("@media print{a{content:""x" & ASCII.LF & "}}b{c:d}", Wide, "b{c:d}",
                 "a line break ends a string");
   Expect_Sheet ("@media print{a{content:""x\" & ASCII.CR & ASCII.LF & "}""}}b{c:d}", Wide,
                 "b{c:d}", "a backslash and CR LF continue it");
   Expect_Sheet ("@media print{a{b:url(x})}}b{c:d}", Wide, "b{c:d}",
                 "a brace in an unquoted url( does not end a block");
   Expect_Sheet ("@media print{a{b:url( ""x}"" )}}b{c:d}", Wide, "b{c:d}",
                 "nor in a quoted one");
   Expect_Sheet ("@media print{a{b:\}}}b{c:d}", Wide, "b{c:d}",
                 "an escaped brace is no brace");
   Expect_Sheet ("@media print{a{b:myurl(x})}}b{c:d}", Wide, "}b{c:d}",
                 "a function named otherwise is no url(");

   Section ("literals");
   declare
      use type Adi.CSS_Media.Literal_Kind;
      function K (S : String; I : Positive := 1) return Adi.CSS_Media.Literal_Kind is
        (Adi.CSS_Media.Literal_At (S, I).Kind);
      function Stop (S : String; I : Positive := 1) return Positive is
        (Adi.CSS_Media.Literal_At (S, I).Stop);
      function Open (S : String) return Boolean is (Adi.CSS_Media.Literal_At (S, 1).Open);
      function Esc (S : String) return Boolean is (Adi.CSS_Media.Literal_At (S, 1).In_Escape);
   begin
      Assert (K ("/* x */a") = Adi.CSS_Media.Comment and then Stop ("/* x */a") = 8
              and then not Open ("/* x */a"), "a comment");
      Assert (Open ("/* x") and then Stop ("/* x") = 5, "an open comment");
      Assert (K ("""a""b") = Adi.CSS_Media.Quoted and then Stop ("""a""b") = 4, "a string");
      Assert (Stop ("""a" & ASCII.LF & "b""") = 3 and then not Open ("""a" & ASCII.LF),
              "a line break ends a string before it");
      Assert (Stop ("'a\'b'c") = 7, "an escaped quote");
      Assert (Open ("""ab") and then not Esc ("""ab"), "an open string");
      Assert (Open ("""a\") and then Esc ("""a\"), "one ending in an escape");
      Assert (K ("url(a b)c") = Adi.CSS_Media.Unquoted_URL and then Stop ("url(a b)c") = 9,
              "an unquoted url(");
      Assert (K ("URL( x)") = Adi.CSS_Media.Unquoted_URL, "url( in any case, space before");
      Assert (K ("url(""x"")") = Adi.CSS_Media.No_Literal, "a quoted url( is its string");
      Assert (K ("aurl(x)", 2) = Adi.CSS_Media.No_Literal, "url( inside a name");
      Assert (Open ("url(x"), "an open url(");
      Assert (K ("\}") = Adi.CSS_Media.Escape and then Stop ("\}") = 3, "an escape");
      Assert (Open ("\") and then Esc ("\"), "a backslash at the end");
      Assert (K ("a") = Adi.CSS_Media.No_Literal and then Stop ("a") = 1, "no literal");
   end;

   Section ("answers");
   declare
      Q : constant Query_List :=
        Queries ("@media (min-width: 640px){a{b:c}}@media print{@media (max-width:1px){x{y:z}}}");
   begin
      Assert (Answers (Q, Wide) = "100", "one answer per query, nested included: " & Answers (Q, Wide));
      Assert (Answers (Q, Narrow) = "000", "and they change with the viewport");
      Assert (Answers (Q, (Width => 1300.0, Height => 900.0, Ratio => 1.0)) = Answers (Q, Wide),
              "a viewport that gives the same answers gives the same string");
   end;

   Expect_Sheet ("@media (max-width:calc(1120px - 1px)){a{b:c}}d{e:f}", Narrow,
                 "a{b:c}d{e:f}", "a block whose calc() query holds gives up its rules");
   Expect_Sheet ("@media (max-width:calc(1120px - 1px)){a{b:c}}d{e:f}", Wide,
                 "d{e:f}", "one whose does not is dropped");
   Assert (Answers (Queries ("@media (min-width: calc(30em - 1px)){}"), Narrow) = "0"
           and then Answers (Queries ("@media (min-width: calc(30em - 1px)){}"), Wide) = "1",
           "a calc() query's answer changes with the viewport");

   Section ("hostile input");
   Expect_Sheet (Nest ("@media all{", "a{b:c}", "}", Max_Nesting), Wide, "a{b:c}",
                 "blocks nested to the limit are kept");
   Expect_Sheet (Nest ("@layer x{", "a{b:c}", "}", Max_Nesting + 1), Wide, "",
                 "a block past it is dropped");
   Expect_Sheet (Nest ("@media all{", "a{b:c}", "}", 300_000), Wide, "",
                 "and so is one three hundred thousand deep");
   Assert (Answers (Queries (Nest ("@media all{", "a{b:c}", "}", 300_000)), Wide)
           = [1 .. Max_Nesting => '1'],
           "queries are collected to the limit");
   Expect (Nest ("(", "(min-width: 1px)", ")", Max_Nesting - 1), Wide, True);
   Expect (Nest ("(", "(min-width: 1px)", ")", Max_Nesting), Wide, False);
   Assert (not Matches (Nest ("(", "(min-width: 1px)", ")", 1_000_000), Wide),
           "a million parentheses deep does not hold");
   --  A math function's parentheses count with the query's.
   Expect ("(min-width: " & Nest ("calc(", "1px", ")", Max_Nesting - 1) & ")", Wide, True);
   Expect ("(min-width: " & Nest ("calc(", "1px", ")", Max_Nesting) & ")", Wide, False);
   Expect (Nest ("(", "(min-width: calc(1px))", ")", Max_Nesting - 2), Wide, True);
   Expect (Nest ("(", "(min-width: calc(1px))", ")", Max_Nesting - 1), Wide, False);
   Expect ("(min-width: calc(" & Nest ("(", "1px", ")", Max_Nesting - 2) & "))", Wide, True);
   Expect ("(min-width: calc(" & Nest ("(", "1px", ")", Max_Nesting - 1) & "))", Wide, False);
   Assert (not Matches (Nest ("(min-width: calc(", "1px", "))", 1_000_000), Wide),
           "a million calc() deep does not hold");
   Assert (not Matches (Run ("(min-width: calc(", "1px + ", 1_000_000, "1px))"), Wide),
           "nor a million terms");
   Assert (not Matches (Run ("(min-width: calc(", "(", 1_000_000, "1px))"), Wide),
           "nor a million unclosed parentheses in one");
   Assert (not Matches (Run ("(min-width: calc(1", "0", 4_000_000, "px))"), Wide),
           "nor a number four million digits long");
   Expect ("(min-aspect-ratio: 4/3)", Wide, True);
   --  Read as 4/3 or as 4/(3/1), it would hold at 1200 by 800.
   Assert (not Matches ("(min-aspect-ratio: 4/3/1)", Wide),
           "a ratio is two numbers: 4/3/1 is invalid");
   Assert (not Matches ("(max-aspect-ratio: 4/3/1)", Narrow),
           "invalid whichever way it compares");
   Expect ("(min-aspect-ratio: 3" & [1 .. 38 => '0'] & "/0.001)", Wide, False);
   Expect ("(max-width: 3" & [1 .. 38 => '0'] & "em)", Wide, False);
   Assert (not Matches (Run ("(min-aspect-ratio: 1", "/1", 1_000_000, ")"), Wide),
           "a million ratios in a row do not hold");
   Assert (not Matches (Run ("(min-width: ", "1", 4_000_000, "px)"), Wide),
           "four million digits do not hold");
   Assert (not Matches (Run ("(min-", "w", 4_000_000, ": 1px)"), Wide),
           "nor a feature four million letters long");
   Assert (not Matches (Run ("only ", "s", 4_000_000, ""), Wide),
           "nor a media type as long");
   Assert (Apply (Run ("@property --x{", "a", 4_000_000, "}"), Wide)'Length
           = 4_000_000 + 15,
           "a large @property block is kept whole");
   Assert (Answers (Queries (Run ("", "@media all{}", 1_000_000, "")), Wide)'Length = 1_000_000,
           "a million queries give a million answers");
   Expect_Sheet (Nest ("@supports (display:grid){", "a{b:c}", "}", Max_Nesting), Wide, "a{b:c}",
                 "supports blocks nested to the limit are kept");
   Expect_Sheet (Nest ("@supports (display:grid){", "a{b:c}", "}", Max_Nesting + 1), Wide, "",
                 "one past it is dropped");
   Expect_Sheet (Nest ("@media all{@supports (color:red){", "a{b:c}", "}}", Max_Nesting / 2), Wide,
                 "a{b:c}", "@media and @supports nesting together to the limit");
   Assert (Supports (Nest ("(", "(display: grid)", ")", Max_Nesting - 1)),
           "a condition nesting parentheses to the limit holds");
   Assert (not Supports (Nest ("(", "(display: grid)", ")", Max_Nesting)),
           "one past it does not");
   --  Read whole, an odd count of nots over a declaration that does
   --  not hold would hold.
   Assert (not Supports (Nest ("not (", "(display: frobnicate)", ")", Max_Nesting + 1)),
           "nor does one past it under not");
   Assert (not Supports (Nest ("(", "(display: grid)", ")", 1_000_000)),
           "a million parentheses deep does not hold");
   Assert (not Supports (Run ("", "(", 1_000_000, "")), "nor a million unclosed");
   Assert (Supports (Run ("(display: grid)", " and (color: red)", 100_000, "")),
           "a hundred thousand declarations joined by and hold");
   Assert (not Supports (Run ("(display: grid)", " and (color: red)", 100_000, " and (x: y)")),
           "and fail on the last");
   Assert (Supports (Run ("(x: y)", " or (x: y)", 100_000, " or (display: block)")),
           "or a hundred thousand long");
   Assert (not Supports (Run ("(width: ", "1", 4_000_000, "px) and (x: y)")),
           "a value four million characters long");
   Assert (not Supports (Run ("selector(", "a ", 1_000_000, ") and (x: y)")),
           "a selector two million characters long");
   Assert (Supports (Run ("(--x: ", "(", 1_000_000, ")")),
           "a custom property of a million parentheses");
   Assert (not Supports (Run ("", "(foo bar) or ", 100_000, "(x: y)")),
           "a hundred thousand general enclosed");

   Finish;
end CSS_Media_Test;
