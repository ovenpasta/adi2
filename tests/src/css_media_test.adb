pragma Ada_2022;

with Adi.CSS_Media; use Adi.CSS_Media;
with Test_Support;  use Test_Support;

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

   Finish;
end CSS_Media_Test;
