pragma Ada_2022;

with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.CSS_Imports;
with Adi.CSS_Styles;
with Adi.Resolved_Styles; use Adi.Resolved_Styles;
with Adi.Widget;
with Adi.Widget.Html_View;
with Test_Support; use Test_Support;

procedure CSS_Imports_Test is

   package Imports renames Adi.CSS_Imports;

   function "+" (H : Adi.Widget.Html_View.Html_View_Handle) return Adi.Widget.Widget_Handle
     renames Adi.Widget.Html_View."+";

   package Sheet_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (String, String, Ada.Strings.Hash, "=");

   --  The sheets there are, and every request made, in order, as
   --  "reference|media;".
   Sheets   : Sheet_Maps.Map;
   Requests : Unbounded_String;
   Fetches  : Natural := 0;

   function Fetch (Reference, Media : String) return String is
   begin
      Fetches := Fetches + 1;
      Append (Requests, Reference & "|" & Media & ";");
      return (if Sheets.Contains (Reference) then Sheets.Element (Reference) else "");
   end Fetch;

   function Expanded (Sheet : String; Base : String := "") return String is
      Result : Unbounded_String;
      Spent  : Imports.Budget;
   begin
      Requests := Null_Unbounded_String;
      Fetches := 0;
      Imports.Expand (Sheet, Base, Fetch'Access, Spent, Result);
      return To_String (Result);
   end Expanded;

   function Has (Text, Part : String) return Boolean is
     (Ada.Strings.Fixed.Index (Text, Part) > 0);

   function Before (Text, First, Second : String) return Boolean is
     (Has (Text, First) and then Has (Text, Second)
      and then Ada.Strings.Fixed.Index (Text, First) < Ada.Strings.Fixed.Index (Text, Second));

   procedure Expect (Got, Want, What : String) is
   begin
      Assert (Got = Want, What & ": got """ & Got & """, want """ & Want & """");
   end Expect;

   procedure Test_Resolve is
      function R (Base, Ref : String) return String renames Imports.Resolve;
   begin
      Section ("references");
      Expect (R ("", "a.css"), "a.css", "a document's own sheet");
      Expect (R ("", " a.css "), "a.css", "spaces trimmed");
      Expect (R ("css/main.css", "base.css"), "css/base.css", "beside the sheet");
      Expect (R ("css/main.css", "./base.css"), "css/base.css", "dot segment");
      Expect (R ("css/main.css", "../x.css"), "x.css", "up out of the sheet's directory");
      Expect (R ("../css/a.css", "b.css"), "../css/b.css", "a base above the document");
      Expect (R ("../a.css", "../b.css"), "../../b.css", "climbing keeps its ..");
      Expect (R ("a/b/c.css", "../.."), "./", "nothing left is the directory");
      Expect (R ("a/b.css", "c/../d.css"), "a/d.css", "dots inside the reference");
      Expect (R ("main.css", "x.css"), "x.css", "a base with no directory");
      Expect (R ("css/a.css", "/r.css"), "/r.css", "rooted, relative base");
      Expect (R ("css/a.css", "https://x/y.css"), "https://x/y.css", "absolute reference");
      Expect (R ("http://h/s/a.css", "b.css"), "http://h/s/b.css", "absolute base");
      Expect (R ("http://h", "b.css"), "http://h/b.css", "a host with no path");
      Expect (R ("http://h/s/a.css", "/r.css"), "http://h/r.css", "rooted, absolute base");
      Expect (R ("http://h/s/a.css", "//cdn/x.css"), "http://cdn/x.css", "scheme-relative");
      Expect (R ("//cdn/s/a.css", "b.css"), "//cdn/s/b.css", "scheme-relative base");
      Expect (R ("http://h/s/a.css?v=1#f", "b.css?v=2#g"), "http://h/s/b.css?v=2#g",
              "query and fragment of the reference kept, the base's dropped");
      Expect (R ("a/b.css?v=1", "?v=2"), "a/b.css?v=2", "a query alone");
      Expect (R ("a/b.css#x", ""), "a/b.css", "empty is the sheet itself");
      Expect (R ("a/b.css", "c:d.css"), "c:d.css", "a scheme, as RFC 3986 reads it");
      Expect (R ("a/b.css", "x/../c:d.css"), "a/c:d.css", "a colon after the first segment");
      Expect (R ("a:b/c.css", "../d:e.css"), "a:d:e.css", "a base with a scheme of its own");
   end Test_Resolve;

   --  The url()s of a sheet that has a reference.
   procedure Test_Images is
      procedure Check (Value, Want : String; Base : String := "css/a.css") is
      begin
         Expect (Expanded ("p{background:" & Value & "}", Base), "p{background:" & Want & "}", Value);
      end Check;
   begin
      Section ("url() against its sheet");
      Check ("url(../i.png) 0 0", "url(""i.png"") 0 0");
      Check ("URL( ""i(1).png"" ),url('b.png')", "url(""css/i(1).png"" ),url(""css/b.png"")");
      Check ("url(/i.png)", "url(""/i.png"")");
      Check ("url(i.png)", "url(""https://h/s/i.png"")", "https://h/s/a.css");
      Check ("url(i.png)", "url(""d%22%5C/i.png"")", "d""\/a.css");
      Check ("url(i.png)", "url(i.png)", "");
      Check ("url(#f)", "url(#f)");
      Check ("url(data:image/png;x)", "url(data:image/png;x)");
      Check ("url(http://h/i.png)", "url(http://h/i.png)");
      Check ("url()", "url()");
      Check ("""url(i.png)""", """url(i.png)""");
      Check ("my-url(i.png)", "my-url(i.png)");
      Sheets.Include ("css/b.css", "b{mask-image:url(b.svg)}");
      Assert (Has (Expanded ("@import 'b.css';", "css/a.css"), "url(""css/b.svg"")"),
              "an imported sheet's");
      Sheets.Clear;
   end Test_Images;

   procedure Test_Placement_And_Order is
      E : Unbounded_String;
   begin
      Section ("placement and order");
      Sheets.Clear;
      Sheets.Include ("a.css", "p{color:blue}");
      Sheets.Include ("b.css", "p{color:green}");

      E := To_Unbounded_String (Expanded ("@import 'a.css'; p{color:red}"));
      Assert (Before (To_String (E), "blue", "red"), "the import's rules come first");
      Assert (not Has (To_String (E), "@import"), "the import is replaced");

      E := To_Unbounded_String (Expanded ("@import 'a.css';@import ""b.css"";p{color:red}"));
      Assert (Before (To_String (E), "blue", "green") and then Before (To_String (E), "green", "red"),
              "imports in the order written, before the sheet's own rules");

      E := To_Unbounded_String
        (Expanded ("@charset ""utf-8""; /* c */ <!-- @layer x, y; --> @import url(a.css); q{}"));
      Assert (Fetches = 1 and then Has (To_String (E), "blue"),
              "after @charset, @layer statements, comments and HTML comment marks");
      Assert (Has (To_String (E), "@charset") and then Has (To_String (E), "@layer x, y;"),
              "the statements before an import are kept");

      E := To_Unbounded_String (Expanded ("p{} @import 'a.css';"));
      Assert (Fetches = 0, "an import after a rule is not followed");
      Assert (To_String (E) = "p{} @import 'a.css';", "and is left for the rule sheet to drop");

      E := To_Unbounded_String (Expanded ("@media screen { p{} } @import 'a.css';"));
      Assert (Fetches = 0, "an import after an @media block is not followed");

      E := To_Unbounded_String (Expanded ("@layer x { p{} } @import 'a.css';"));
      Assert (Fetches = 0, "an import after an @layer block is not followed");

      E := To_Unbounded_String (Expanded ("@IMPORT 'a.css'; q{}"));
      Assert (Fetches = 1 and then Has (To_String (E), "blue"), "the at-keyword in any case");

      E := To_Unbounded_String (Expanded ("@import 'missing.css'; q{color:red}"));
      Assert (Fetches = 1 and then To_String (E) = " q{color:red}",
              "an import with no sheet adds nothing");

      E := To_Unbounded_String (Expanded ("@import 'a.css'"));
      Assert (Has (To_String (E), "blue"), "the end of the sheet ends an import");
   end Test_Placement_And_Order;

   type Form_List is array (Positive range <>) of Unbounded_String;

   function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

   Followed_Forms : constant Form_List :=
     [+"@import url(a.css);",
      +"@import url( a.css );",
      +"@import url(""a.css"");",
      +"@import url( 'a.css' );",
      +"@import ""a.css"";",
      +"@import'a.css';",
      +"@import ""a\.css"";",
      +"@import url(a.css) layer;",
      +"@import url(a.css) layer(base.x);",
      +"@import url(a.css) LAYER(base);",
      +"@import url(a.css) supports(display: grid);",
      +"@import url(a.css) SUPPORTS( (display: grid) and (color: red) );",
      +"@import url(a.css) layer(x) supports(not (a:b));",
      +"@import url(a.css) supports(selector(a > b));"];

   Dropped_Forms : constant Form_List :=
     [+"@import;",
      +"@import a.css;",
      +"@import url(a.css;",
      +"@import url(a b.css);",
      +"@import '';",
      +"@import url(a.css) supports(display: frobnicate);",
      +"@import url(a.css) layer(x) supports(not (display: grid)) screen;",
      +"@import url(a.css) supports((a:b) or (c:d));",
      +"@import url(a.css) supports();",
      +"@import url(a.css) supports(display: grid;"];

   Bad_Media : constant Form_List :=
     [+"url(width", +"URL( width", +"screen url(x)", +"(x{)", +"print}", +"a;b",
      +"""x""", +"'x'", +"a\b", +"screen /* x */", +"screen /* x"];

   procedure Test_Syntax is
      E : Unbounded_String;
   begin
      Section ("syntax");
      Sheets.Clear;
      Sheets.Include ("a.css", "p{color:blue}");
      Sheets.Include ("a b.css", "p{color:teal}");

      for Form of Followed_Forms
      loop
         E := To_Unbounded_String (Expanded (To_String (Form)));
         Assert (Has (To_String (E), "blue") and then Requests = "a.css|;",
                 "followed: " & To_String (Form) & " asked " & To_String (Requests));
      end loop;

      E := To_Unbounded_String (Expanded ("@import 'a b.css';"));
      Assert (Has (To_String (E), "teal"), "a quoted reference with a space");

      for Form of Dropped_Forms
      loop
         E := To_Unbounded_String (Expanded (To_String (Form) & " q{}"));
         Assert (Fetches = 0 and then not Has (To_String (E), "blue"),
                 "not followed: " & To_String (Form));
      end loop;

      --  An invalid import is dropped like any other: those after it
      --  are still imports.
      E := To_Unbounded_String (Expanded ("@import a.css; @import 'a.css'; q{}"));
      Assert (Has (To_String (E), "blue"), "an import after an invalid one");

      --  A block where an import's ";" should be ends the imports.
      E := To_Unbounded_String (Expanded ("@import 'x.css' { } @import 'a.css';"));
      Assert (Fetches = 0, "an import written as a block ends the imports");
   end Test_Syntax;

   procedure Test_Media is
      E : Unbounded_String;
   begin
      Section ("media");
      Sheets.Clear;
      Sheets.Include ("a.css", "p{color:blue}");

      Assert (Imports.Plain_Media ("screen and (min-width: 100px), print"), "a plain list");
      Assert (Imports.Plain_Media (""), "an empty list");
      for Bad of Bad_Media loop
         Assert (not Imports.Plain_Media (To_String (Bad)), "not plain: " & To_String (Bad));
         --  A ";" ends the import before it.
         if Ada.Strings.Fixed.Index (To_String (Bad), ";") = 0 then
            E := To_Unbounded_String (Expanded ("@import 'a.css' " & To_String (Bad)));
            Assert (Fetches = 0, "an import under it is not followed: " & To_String (Bad));
         end if;
      end loop;

      E := To_Unbounded_String (Expanded ("@import url(a.css) screen and (min-width: 100px);"));
      Assert (Requests = "a.css|screen and (min-width: 100px);",
              "the media query list is handed to Fetch: " & To_String (Requests));
      Assert (Before (To_String (E), "@media screen and (min-width: 100px) {", "blue"),
              "and wraps what it brings: " & To_String (E));
      Assert (Has (To_String (E), "}"), "the block is closed");

      E := To_Unbounded_String (Expanded ("@import 'a.css' layer(x) print, screen;"));
      Assert (Requests = "a.css|print, screen;", "media after a layer");

      E := To_Unbounded_String
        (Expanded ("@import 'a.css' supports(display: grid) screen and (min-width: 1px);"));
      Assert (Requests = "a.css|screen and (min-width: 1px);",
              "media after supports: " & To_String (Requests));
      Assert (Before (To_String (E), "@media screen and (min-width: 1px) {", "blue"),
              "the sheet wrapped in the media list alone");

      --  A list that would open a block, string or comment around what
      --  follows it is no query: not followed.
      E := To_Unbounded_String (Expanded ("@import 'a.css' (x{); q{color:red}"));
      Assert (Fetches = 0, "a brace in the media list");
      E := To_Unbounded_String (Expanded ("@import 'a.css' screen ""x""; q{color:red}"));
      Assert (Fetches = 0, "a string in the media list");
      E := To_Unbounded_String (Expanded ("@import 'a.css' screen /* x"));
      Assert (Fetches = 0, "a comment in the media list");
   end Test_Media;

   procedure Test_Nesting is
      E : Unbounded_String;
   begin
      Section ("nesting, relative references, cycles");
      Sheets.Clear;
      Sheets.Include ("css/base.css", "@import '../reset.css'; p{color:green}");
      Sheets.Include ("reset.css", "p{color:white}");

      E := To_Unbounded_String (Expanded ("@import 'base.css'; p{color:red}", "css/main.css"));
      Assert (Requests = "css/base.css|;reset.css|;",
              "references resolved against the importing sheet: " & To_String (Requests));
      Assert (Before (To_String (E), "white", "green") and then Before (To_String (E), "green", "red"),
              "nested imports in cascade order");

      Sheets.Clear;
      Sheets.Include ("a.css", "@import 'b.css'; .a{}");
      Sheets.Include ("b.css", "@import 'a.css'; @import 'b.css'; .b{}");
      E := To_Unbounded_String (Expanded ("@import 'a.css'; .main{}"));
      Assert (Requests = "a.css|;b.css|;",
              "an import back into the chain is not followed: " & To_String (Requests));
      Assert (Before (To_String (E), ".b{}", ".a{}") and then Before (To_String (E), ".a{}", ".main{}"),
              "the cycle's sheets once each, in order");

      E := To_Unbounded_String (Expanded ("@import 'main.css'; .main{}", "main.css"));
      Assert (Fetches = 0, "a sheet importing itself");
      E := To_Unbounded_String (Expanded ("@import 'main.css'; .main{}", "./main.css"));
      Assert (Fetches = 0, "named ./main.css, importing main.css");
      E := To_Unbounded_String (Expanded ("@import '../s/main.css';", "s/./main.css"));
      Assert (Fetches = 0, "named s/./main.css, importing ../s/main.css");

      --  The same sheet twice, not in a cycle, is imported twice.
      Sheets.Clear;
      Sheets.Include ("x.css", ".x{}");
      E := To_Unbounded_String (Expanded ("@import 'x.css'; @import 'x.css';"));
      Assert (Fetches = 2, "a sheet imported twice is followed twice");

      --  A chain deeper than the limit.
      Sheets.Clear;
      for D in 1 .. Imports.Max_Import_Depth + 4 loop
         Sheets.Include
           ("s" & Ada.Strings.Fixed.Trim (D'Image, Ada.Strings.Both) & ".css",
            "@import 's" & Ada.Strings.Fixed.Trim (Natural'(D + 1)'Image, Ada.Strings.Both)
            & ".css'; .d" & Ada.Strings.Fixed.Trim (D'Image, Ada.Strings.Both) & "{}");
      end loop;
      E := To_Unbounded_String (Expanded ("@import 's1.css';"));
      Assert (Fetches = Imports.Max_Import_Depth,
              "imports followed Max_Import_Depth deep:" & Fetches'Image);
      Assert (Has (To_String (E), ".d8{}") and then not Has (To_String (E), ".d9{}"),
              "the sheet at the limit is in, the one past it is not");
   end Test_Nesting;

   procedure Test_Budget is
      Result : Unbounded_String;
      Spent  : Imports.Budget;
      Many   : Unbounded_String;
   begin
      Section ("budget");
      Sheets.Clear;
      for K in 1 .. Imports.Max_Imports + 10 loop
         Append (Many, "@import 'm" & K'Image & ".css';");
      end loop;
      Fetches := 0;
      Imports.Expand (To_String (Many), "", Fetch'Access, Spent, Result);
      Assert (Fetches = Imports.Max_Imports, "Max_Imports imports followed:" & Fetches'Image);
      Assert (Spent.Imports = Imports.Max_Imports, "and counted");
      Fetches := 0;
      Imports.Expand ("@import 'n.css';", "", Fetch'Access, Spent, Result);
      Assert (Fetches = 0, "the budget holds across the document's sheets");

      Sheets.Include ("ten.css", "p{a:12345}");
      Spent := (Imports => 0, Bytes => Imports.Max_Import_Bytes - 9);
      Result := Null_Unbounded_String;
      Imports.Expand ("@import 'ten.css';", "", Fetch'Access, Spent, Result);
      Assert (not Has (To_String (Result), "p{a:12345}")
              and then Spent.Bytes = Imports.Max_Import_Bytes - 9,
              "a sheet past Max_Import_Bytes is not imported");
      Spent := (Imports => 0, Bytes => Imports.Max_Import_Bytes - 10);
      Imports.Expand ("@import 'ten.css';", "", Fetch'Access, Spent, Result);
      Assert (Has (To_String (Result), "p{a:12345}")
              and then Spent.Bytes = Imports.Max_Import_Bytes,
              "one that just fits is");
   end Test_Budget;

   procedure Test_Closing is
      E : Unbounded_String;
      LF : constant String := [ASCII.LF];
      CR : constant String := [ASCII.CR];
   begin
      Section ("every sheet is closed");
      Sheets.Clear;
      Sheets.Include ("open.css", "p{color:blue");
      Sheets.Include ("stray.css", "} p{color:blue} }");
      Sheets.Include ("note.css", "p{color:blue}/* note");
      Sheets.Include ("quote.css", "p{content:""x");
      Sheets.Include ("media.css", "@media screen { p{color:blue}");
      Sheets.Include ("paren.css", "p{color:rgb(1,[2");
      Sheets.Include ("url.css", "p{background:url(a{b}c");
      Sheets.Include ("escape.css", "p{x:a\");
      Sheets.Include ("dangling.css", ".x");
      Sheets.Include ("at.css", "@media screen");
      Sheets.Include ("braces.css", "p{content:""{}"";x:\}}");
      Sheets.Include ("crlf.css", "p{content:""a\" & CR & LF & "}""}");

      E := To_Unbounded_String (Expanded ("@import 'open.css'; q{color:red}"));
      Expect (To_String (E), "p{color:blue}" & LF & " q{color:red}", "an open block");
      E := To_Unbounded_String (Expanded ("@import 'stray.css'; q{color:red}"));
      Expect (To_String (E), "\7d  p{color:blue} \7d {}" & LF & " q{color:red}",
              "a } closing nothing is an escape, its prelude ended");
      E := To_Unbounded_String (Expanded ("@import 'note.css'; q{color:red}"));
      Expect (To_String (E), "p{color:blue}/* note*/" & LF & " q{color:red}", "an open comment");
      E := To_Unbounded_String (Expanded ("@import 'quote.css'; q{color:red}"));
      Expect (To_String (E), "p{content:""x""}" & LF & " q{color:red}", "an open string");
      E := To_Unbounded_String (Expanded ("@import 'media.css' print; q{color:red}"));
      Expect (To_String (E),
              "@media print {" & LF & "@media screen { p{color:blue}}" & LF & "}" & LF
              & " q{color:red}",
              "an open @media closes inside the import's own");
      E := To_Unbounded_String (Expanded ("@import 'paren.css';"));
      Expect (To_String (E), "p{color:rgb(1,[2])}" & LF, "open parentheses and brackets");
      E := To_Unbounded_String (Expanded ("@import 'url.css';"));
      Expect (To_String (E), "p{background:url(a\7b b\7d c)}" & LF,
              "an open url(, its braces escaped");
      E := To_Unbounded_String (Expanded ("@import 'escape.css';"));
      Expect (To_String (E), "p{x:a\ }" & LF, "an escape with nothing to escape");
      E := To_Unbounded_String (Expanded ("@import 'dangling.css';"));
      Expect (To_String (E), ".x{}" & LF, "a prelude without its block");
      E := To_Unbounded_String (Expanded ("@import 'at.css';"));
      Expect (To_String (E), "@media screen{}" & LF, "an at-rule without its block");
      E := To_Unbounded_String (Expanded ("@import 'braces.css';"));
      Expect (To_String (E), "p{content:""\7b \7d "";x:\7d }" & LF,
              "braces in strings and escapes");
      E := To_Unbounded_String (Expanded ("@import 'crlf.css';"));
      Expect (To_String (E), "p{content:""a\" & CR & LF & "\7d ""}" & LF,
              "a backslash and CR LF continue a string");

      --  A string ends at a line break: what follows it is read.
      Sheets.Include ("bad.css", "a{content:""x" & LF & "/*");
      E := To_Unbounded_String (Expanded ("@import 'bad.css';"));
      Expect (To_String (E), "a{content:""x" & LF & "/**/}" & LF,
              "a line break ends a string; the comment after it closes");

      --  A sheet the document holds is closed too.
      Expect (Expanded ("p{color:red}/* x"), "p{color:red}/* x*/", "a document's sheet");
      Expect (Expanded ("p{color:red}"), "p{color:red}", "a whole sheet is as written");
      Expect (Expanded ("<!-- p{color:red} -->"), "     p{color:red}    ",
              "HTML comment marks outside blocks are blank, and end no prelude");
      Expect (Expanded ("p{content:""<!--""} q{x:<!--}"), "p{content:""<!--""} q{x:<!--}",
              "inside strings and blocks they are kept");
      Expect (Expanded ("p{content:""{x}""}"), "p{content:""\7b x\7d ""}",
              "braces in a string become escapes");
   end Test_Closing;

   ---------------------------------------------------------------------------
   --  Through a view.
   ---------------------------------------------------------------------------

   View_Sheets : Sheet_Maps.Map;
   Asked       : Unbounded_String;

   function Load_Resource
     (Self : Adi.Widget.Html_View.Html_View_Handle; URI : String) return String
   is
      pragma Unreferenced (Self);
   begin
      Append (Asked, URI & ";");
      return (if View_Sheets.Contains (URI) then View_Sheets.Element (URI) else "");
   end Load_Resource;

   function Text_Item
     (W : Adi.Widget.Html_View.Html_View_Handle; Needle : String) return Natural
   is
      use type Adi.Widget.Item_Kind;
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item and then To_String (It.Text_Content) = Needle then
               return I;
            end if;
         end;
      end loop;
      return 0;
   end Text_Item;

   --  Needle's text, laid out, is in rgb(R, G, B).
   function Colored
     (W : Adi.Widget.Html_View.Html_View_Handle; Needle : String; R, G, B : Natural)
      return Boolean
   is
      use type Adi.CSS_Styles.Color_Kind;
      I : constant Natural := Text_Item (W, Needle);
   begin
      if I = 0 then
         return False;
      end if;
      declare
         C : constant Adi.CSS_Styles.Color_Value :=
           Ref (Adi.Widget.Get_Item (+W, I).Computed_Style).Color;
      begin
         return C.Kind = Adi.CSS_Styles.RGB and then C.R = R and then C.G = G and then C.B = B;
      end;
   end Colored;

   procedure Lay_Out (W : Adi.Widget.Html_View.Html_View_Handle; HTML : String) is
   begin
      Asked := Null_Unbounded_String;
      Adi.Widget.Html_View.Set_HTML (W, HTML);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 400.0));
      Adi.Widget.Build_Items (+W);
   end Lay_Out;

   procedure Test_View is
      W : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Page : constant String :=
        "<link rel='stylesheet' href='css/main.css'><p>para</p><p><em>emph</em></p>";
   begin
      Section ("through a view");
      Adi.Widget.Html_View.Set_On_Load_Resource (W, Load_Resource'Unrestricted_Access);

      --  The imported sheet arrives after the one importing it.
      View_Sheets.Clear;
      View_Sheets.Include
        ("css/main.css", "@import 'base.css'; p { color: rgb(1, 2, 3); }");
      Lay_Out (W, Page);
      Assert (To_String (Asked) = "css/main.css;css/base.css;",
              "the import is asked for relative to its sheet: " & To_String (Asked));
      Assert (Colored (W, "para", 1, 2, 3), "the importing sheet applies before the import is in");

      View_Sheets.Include
        ("css/base.css", "p { color: rgb(9, 9, 9); } em { color: rgb(4, 5, 6); }");
      Lay_Out (W, Page);
      Assert (Colored (W, "para", 1, 2, 3), "the importing sheet's rules win over the import's");
      Assert (Colored (W, "emph", 4, 5, 6), "the import's rules apply once it is in");

      --  Two imports: whichever arrives first, the later one wins.
      View_Sheets.Clear;
      View_Sheets.Include ("css/main.css", "@import 'a.css'; @import 'b.css';");
      View_Sheets.Include ("css/b.css", "p { color: rgb(2, 2, 2); }");
      Lay_Out (W, Page);
      Assert (Colored (W, "para", 2, 2, 2), "the second import, in alone");
      View_Sheets.Include ("css/a.css", "p { color: rgb(1, 1, 1); }");
      Lay_Out (W, Page);
      Assert (Colored (W, "para", 2, 2, 2), "the first arriving after it does not win");
      View_Sheets.Exclude ("css/b.css");
      Lay_Out (W, Page);
      Assert (Colored (W, "para", 1, 1, 1), "the first, in alone");

      --  Media: a print sheet is not asked for; one for a wider view is,
      --  and does not apply.
      View_Sheets.Clear;
      View_Sheets.Include
        ("css/main.css",
         "@import 'print.css' print; @import 'wide.css' (min-width: 5000px);"
         & "@import 'narrow.css' (max-width: 5000px);");
      View_Sheets.Include ("css/print.css", "p { color: rgb(7, 7, 7); }");
      View_Sheets.Include ("css/wide.css", "p { color: rgb(8, 8, 8); }");
      View_Sheets.Include ("css/narrow.css", "em { color: rgb(3, 3, 3); }");
      Lay_Out (W, Page);
      Assert (To_String (Asked) = "css/main.css;css/wide.css;css/narrow.css;",
              "print is not asked for: " & To_String (Asked));
      Assert (not Colored (W, "para", 8, 8, 8), "a query that does not hold does not apply");
      Assert (Colored (W, "emph", 3, 3, 3), "one that holds does");

      --  A link's media holds over what its sheet imports.
      View_Sheets.Clear;
      View_Sheets.Include ("p.css", "@import 'q.css'; em { color: rgb(5, 5, 5); }");
      View_Sheets.Include ("q.css", "p { color: rgb(6, 6, 6); }");
      Lay_Out (W, "<link rel='stylesheet' href='p.css' media='(min-width: 5000px)'><p>para</p>");
      Assert (not Colored (W, "para", 6, 6, 6), "an import inside a link's media");

      --  In a style element, relative to the document.
      View_Sheets.Clear;
      View_Sheets.Include ("s.css", "p { color: rgb(4, 4, 4); }");
      Lay_Out (W, "<style>@import url(s.css); em { color: rgb(1, 1, 1); }</style><p>para</p>");
      Assert (To_String (Asked) = "s.css;" and then Colored (W, "para", 4, 4, 4),
              "a style element's import: " & To_String (Asked));

      --  Placed after a rule, an import is not followed.
      Lay_Out (W, "<style>em {} @import url(s.css);</style><p>para</p>");
      Assert (To_String (Asked) = "" and then not Colored (W, "para", 4, 4, 4),
              "an import after a rule is dropped");

      --  An import does not leak out of a sheet that left a block open.
      View_Sheets.Clear;
      View_Sheets.Include ("open.css", "em { color: rgb(1, 1, 1);");
      Lay_Out (W, "<style>@import 'open.css'; p { color: rgb(2, 3, 4); }</style><p>para</p>");
      Assert (Colored (W, "para", 2, 3, 4), "the importing sheet's rules after an open block");

      declare
         Handle : Adi.Widget.Widget_Handle := +W;
      begin
         Adi.Widget.Destroy (Handle);
      end;
   end Test_View;

   --  Sheets built to reach past their end, through a view: the rules
   --  after them still apply, and a wrapper still holds what it wraps.
   procedure Test_Hostile is
      W  : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      LF : constant String := [ASCII.LF];
      CR : constant String := [ASCII.CR];
      Page : constant String :=
        "<style>@import 'h.css'; @import 'p.css' print; em { color: rgb(2, 3, 4); }</style>"
        & "<style>strong { color: rgb(5, 6, 7); }</style>"
        & "<p><em>emph</em></p><p><strong>bold</strong></p><p><span class='evil'>evil</span></p>";

      --  Lays out Page with h.css and p.css (imported for print) as
      --  given: the document's rules hold, and nothing in p.css applies.
      procedure Check (H, P : String; What : String) is
      begin
         View_Sheets.Clear;
         View_Sheets.Include ("h.css", H);
         View_Sheets.Include ("p.css", P);
         Lay_Out (W, Page);
         Assert (Colored (W, "emph", 2, 3, 4), What & ": the importing sheet's rule");
         Assert (Colored (W, "bold", 5, 6, 7), What & ": the next style element's rule");
         Assert (not Colored (W, "evil", 9, 9, 9), What & ": the print wrapper holds");
      end Check;
   begin
      Section ("hostile sheets through a view");
      Adi.Widget.Html_View.Set_On_Load_Resource (W, Load_Resource'Unrestricted_Access);
      Lay_Out (W, "<p><span class='evil'>evil</span></p><style>.evil { color: rgb(9, 9, 9) }</style>");
      Assert (Colored (W, "evil", 9, 9, 9), "the check below can fail");

      Check ("a{content:""x" & LF & "/*", "", "a string a line ends, then an open comment");
      Check ("", """" & LF & "} .evil{color:rgb(9,9,9)}", "a string a line ends, then a }");
      Check ("", "a{content:""x" & LF & "}} .evil{color:rgb(9,9,9)}", "a stray } after a string");
      Check ("", "a{background:url(x})} .evil{color:rgb(9,9,9)}", "a } in an unquoted url(");
      Check ("", "a{content:""}""} .evil{color:rgb(9,9,9)}", "a } in a string");
      Check ("", "a{x:\}} .evil{color:rgb(9,9,9)}", "an escaped }");
      Check ("", "a{content:""a\" & CR & LF & "}""} .evil{color:rgb(9,9,9)}",
             "a backslash and CR LF in a string");
      Check ("a{color:rgb(1,1", "", "open parentheses");
      Check ("a{background:url(x", "", "an open url(");
      Check (".x", "", "a prelude without its block");
      Check ("@media screen", "", "an at-rule without its block");
      Check ("a{x:\", "", "a backslash at the end");
      Check ("/* open", "", "an open comment");

      --  A media list holding url( imported for print would take the
      --  wrapper's brace into a url.
      View_Sheets.Clear;
      View_Sheets.Include ("u.css", ".evil{color:rgb(9,9,9)}");
      Lay_Out (W, "<style>@import 'u.css' url(width</style>"
               & "<style>strong { color: rgb(5, 6, 7); }</style>"
               & "<p><strong>bold</strong></p><p><span class='evil'>evil</span></p>");
      Assert (To_String (Asked) = "" and then not Colored (W, "evil", 9, 9, 9)
              and then Colored (W, "bold", 5, 6, 7),
              "an import whose media holds url( is not followed: " & To_String (Asked));

      --  A brace in an attribute selector's value reaches the selector as
      --  an escape, which it reads back.
      Lay_Out (W, "<style>[title=""{x}""] { color: rgb(3, 1, 4) }</style>"
               & "<p title='{x}'><em>emph</em></p>");
      Assert (Colored (W, "emph", 3, 1, 4), "[title=""{x}""] matches title {x}");

      --  HTML comment marks around a style element's rules are blank.
      Lay_Out (W, "<style><!-- strong { color: rgb(5, 6, 7) } --></style>"
               & "<style>em { color: rgb(2, 3, 4) }</style>"
               & "<p><strong>bold</strong></p><p><em>emph</em></p>");
      Assert (Colored (W, "bold", 5, 6, 7) and then Colored (W, "emph", 2, 3, 4),
              "rules between <!-- and --> apply, and the next sheet's");

      --  A style element ending in an open comment does not swallow the
      --  next one.
      Lay_Out (W, "<style>em { color: rgb(1, 1, 1) } /* open</style>"
               & "<style>strong { color: rgb(5, 6, 7); }</style><p><strong>bold</strong></p>");
      Assert (Colored (W, "bold", 5, 6, 7), "an open comment in a style element");
      Lay_Out (W, "<style>em { content: ""x</style>"
               & "<style>strong { color: rgb(5, 6, 7); }</style><p><strong>bold</strong></p>");
      Assert (Colored (W, "bold", 5, 6, 7), "an open string in a style element");

      --  A linked sheet likewise.
      View_Sheets.Clear;
      View_Sheets.Include ("l.css", "em { color: rgb(1, 1, 1) } /* open");
      Lay_Out (W, "<link rel='stylesheet' href='l.css'>"
               & "<style>strong { color: rgb(5, 6, 7); }</style><p><strong>bold</strong></p>");
      Assert (Colored (W, "bold", 5, 6, 7), "an open comment in a linked sheet");

      --  A link's media that could break out of its wrapper: not asked for.
      View_Sheets.Include ("m.css", ".evil { color: rgb(9, 9, 9) }");
      Lay_Out (W, "<link rel='stylesheet' href='m.css' media='print{'>"
               & "<p><span class='evil'>evil</span></p>");
      Assert (To_String (Asked) = "" and then not Colored (W, "evil", 9, 9, 9),
              "a link whose media is not plain: " & To_String (Asked));
      Lay_Out (W, "<link rel='stylesheet' href='m.css' media='screen'>"
               & "<p><span class='evil'>evil</span></p>");
      Assert (To_String (Asked) = "m.css;" and then Colored (W, "evil", 9, 9, 9),
              "a plain one is");
      Lay_Out (W, "<link rel='stylesheet' href='m.css' media='url(width'>"
               & "<p><span class='evil'>evil</span></p>");
      Assert (To_String (Asked) = "" and then not Colored (W, "evil", 9, 9, 9),
              "a link whose media holds url(: " & To_String (Asked));

      declare
         Handle : Adi.Widget.Widget_Handle := +W;
      begin
         Adi.Widget.Destroy (Handle);
      end;
   end Test_Hostile;

begin
   Start_Suite ("CSS Imports Test");
   Test_Resolve;
   Test_Images;
   Test_Placement_And_Order;
   Test_Syntax;
   Test_Media;
   Test_Nesting;
   Test_Budget;
   Test_Closing;
   Test_View;
   Test_Hostile;
   Finish;
end CSS_Imports_Test;
