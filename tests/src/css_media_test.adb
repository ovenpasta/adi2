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
   Expect_Sheet ("@supports (display:grid){a{b:c}}d{e:f}", Wide, "d{e:f}", "supports blocks are dropped");
   Expect_Sheet ("@layer base{a{b:c}}@layer x, y;d{e:f}", Wide, "a{b:c}d{e:f}", "layers give up their rules");
   Expect_Sheet ("a{content:""@media print{""}b{c:d}", Wide, "a{content:""@media print{""}b{c:d}",
                 "an at sign in a string is text");
   Expect_Sheet ("/* @media print { */a{b:c}", Wide, "/* @media print { */a{b:c}",
                 "an at sign in a comment is text");
   Expect_Sheet ("@media print{a{content:""}""}}b{c:d}", Wide, "b{c:d}",
                 "a brace in a string does not end a block");
   Expect_Sheet ("@media (min-width: 640px){a{b:c}", Wide, "a{b:c}",
                 "an unclosed block runs to the end");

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

   Finish;
end CSS_Media_Test;
