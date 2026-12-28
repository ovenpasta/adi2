pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Adi.HTML_Selectors; use Adi.HTML_Selectors;
with Adi.HTML_Selectors.Testing;
with Test_Support;       use Test_Support;

--  Adi.HTML_Selectors against a small fixed tree:
--
--    1 html
--      2 body
--        3 div#main.note
--          4 p.first
--            5 a[href=x]          (hovered)
--          6 p.second.extra
--        7 ul                   (right-to-left, with its items)
--          8 li
--          9 li
procedure Html_Selectors_Test is

   type Element is record
      Tag     : String (1 .. 4);
      Id      : String (1 .. 4);
      Classes : String (1 .. 13);
      Parent  : Natural;
      Href    : String (1 .. 1);
   end record;

   Tree : constant array (1 .. 9) of Element :=
     [1 => ("html", "    ", "             ", 0, " "),
      2 => ("body", "    ", "             ", 1, " "),
      3 => ("div ", "main", "note         ", 2, " "),
      4 => ("p   ", "    ", "first        ", 3, " "),
      5 => ("a   ", "    ", "             ", 4, "x"),
      6 => ("p   ", "    ", "second extra ", 3, " "),
      7 => ("ul  ", "    ", "             ", 2, " "),
      8 => ("li  ", "    ", "             ", 7, " "),
      9 => ("li  ", "    ", "             ", 7, " ")];

   Hovered_Element : constant := 5;

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   type Fixed_Document is new Document with null record;

   overriding function Tag_Of (D : Fixed_Document; E : Positive) return String is
     (Ada.Characters.Handling.To_Upper (Trim (Tree (E).Tag)));
   overriding function Id_Of (D : Fixed_Document; E : Positive) return String is
     (Trim (Tree (E).Id));
   overriding function Has_Class
     (D : Fixed_Document; E : Positive; Name : String) return Boolean is
     (Ada.Strings.Fixed.Index (" " & Tree (E).Classes, " " & Name & " ") > 0);
   overriding function Attribute_Of
     (D : Fixed_Document; E : Positive; Name : String; Found : out Boolean)
      return String;
   overriding function Parent_Of (D : Fixed_Document; E : Positive) return Natural is
     (Tree (E).Parent);
   overriding function Previous_Sibling_Of
     (D : Fixed_Document; E : Positive) return Natural;
   overriding function Next_Sibling_Of
     (D : Fixed_Document; E : Positive) return Natural;
   overriding function In_State
     (D : Fixed_Document; E : Positive; State : Dynamic_State) return Boolean;
   overriding function First_Child_Of (D : Fixed_Document; E : Positive) return Natural;
   overriding function Has_No_Children (D : Fixed_Document; E : Positive) return Boolean is
     (for all K in Tree'Range => Tree (K).Parent /= E);

   overriding function Is_Right_To_Left (D : Fixed_Document; E : Positive) return Boolean is
     (E >= 7);

   overriding function Attribute_Of
     (D : Fixed_Document; E : Positive; Name : String; Found : out Boolean)
      return String is
   begin
      Found := Name = "href" and then Tree (E).Href /= " ";
      return (if Found then Tree (E).Href else "");
   end Attribute_Of;

   overriding function Previous_Sibling_Of
     (D : Fixed_Document; E : Positive) return Natural is
   begin
      for K in reverse 1 .. E - 1 loop
         if Tree (K).Parent = Tree (E).Parent then
            return K;
         end if;
      end loop;
      return 0;
   end Previous_Sibling_Of;

   overriding function First_Child_Of (D : Fixed_Document; E : Positive) return Natural is
   begin
      for K in E + 1 .. Tree'Last loop
         if Tree (K).Parent = E then
            return K;
         end if;
      end loop;
      return 0;
   end First_Child_Of;

   overriding function Next_Sibling_Of
     (D : Fixed_Document; E : Positive) return Natural is
   begin
      for K in E + 1 .. Tree'Last loop
         if Tree (K).Parent = Tree (E).Parent then
            return K;
         end if;
      end loop;
      return 0;
   end Next_Sibling_Of;

   overriding function In_State
     (D : Fixed_Document; E : Positive; State : Dynamic_State) return Boolean
   is
      P : Natural := (if State = Hovered then Hovered_Element else 0);
   begin
      while P /= 0 loop
         if P = E then
            return True;
         end if;
         P := Tree (P).Parent;
      end loop;
      return False;
   end In_State;

   Doc : Fixed_Document;

   procedure Expect (Text : String; E : Positive; Want : Boolean) is
      S : Selector;
   begin
      Assert (Parse (Text, S), "'" & Text & "' parses");
      Assert (Matches (S, Doc, E) = Want,
              "'" & Text & "' " & (if Want then "matches " else "does not match ")
              & "element" & E'Image);
   end Expect;

   procedure Rejects (Text : String) is
      S : Selector;
   begin
      Assert (not Parse (Text, S), "'" & Text & "' is refused");
      Assert (not Matches (S, Doc, 4), "'" & Text & "' then matches nothing");
   end Rejects;

   --  A chain for backtracking: b.p, then Run elements i.x, then Run
   --  i.y, then div. Nested, each is the parent of the next; flat, each
   --  the previous sibling of the next, none with a parent.
   Run   : constant := 40;
   Chain : constant := 2 * Run + 2;

   type Chain_Document (Flat : Boolean) is new Document with null record;

   overriding function Tag_Of (D : Chain_Document; E : Positive) return String is
     (if E = 1 then "b" elsif E = Chain then "div" else "i");
   overriding function Id_Of (D : Chain_Document; E : Positive) return String is ("");
   overriding function Has_Class
     (D : Chain_Document; E : Positive; Name : String) return Boolean is
     ((E = 1 and then Name = "p")
      or else (E in 2 .. Run + 1 and then Name = "x")
      or else (E in Run + 2 .. 2 * Run + 1 and then Name = "y"));
   overriding function Attribute_Of
     (D : Chain_Document; E : Positive; Name : String; Found : out Boolean)
      return String;
   overriding function Parent_Of (D : Chain_Document; E : Positive) return Natural is
     (if D.Flat then 0 else E - 1);
   overriding function Previous_Sibling_Of
     (D : Chain_Document; E : Positive) return Natural is
     (if D.Flat then E - 1 else 0);
   overriding function Next_Sibling_Of
     (D : Chain_Document; E : Positive) return Natural is
     (if D.Flat and then E < Chain then E + 1 else 0);
   overriding function First_Child_Of (D : Chain_Document; E : Positive) return Natural is
     (if not D.Flat and then E < Chain then E + 1 else 0);
   overriding function In_State
     (D : Chain_Document; E : Positive; State : Dynamic_State) return Boolean is (False);
   overriding function Has_No_Children (D : Chain_Document; E : Positive) return Boolean is
     (D.First_Child_Of (E) = 0);

   overriding function Is_Right_To_Left (D : Chain_Document; E : Positive) return Boolean is
     (False);

   overriding function Attribute_Of
     (D : Chain_Document; E : Positive; Name : String; Found : out Boolean)
      return String is
   begin
      Found := False;
      return "";
   end Attribute_Of;

   --  Part, Times over.
   function Repeat (Part : String; Times : Natural) return String is
      Result : String (1 .. Part'Length * Times);
   begin
      for K in 0 .. Times - 1 loop
         Result (K * Part'Length + 1 .. (K + 1) * Part'Length) := Part;
      end loop;
      return Result;
   end Repeat;

   --  A match on the chain gives Want, trying no more compounds than a
   --  polynomial bound: one try per compound (at most 2 * Run), element
   --  and ancestor or earlier sibling. Without remembering failures, a
   --  selector naming one more .x than the chain holds tries some
   --  2 ** Run.
   procedure Expect_Bounded
     (Text : String; D : Chain_Document; E : Positive; Want : Boolean)
   is
      S      : Selector;
      Result : Boolean;
      Steps  : Natural;
   begin
      Assert (Parse (Text, S), "a chain selector parses");
      Steps := Adi.HTML_Selectors.Testing.Match_Steps (S, D, E, Result);
      Assert (Result = Want, "a chain selector of" & Text'Length'Image & " characters "
              & (if Want then "matches" else "does not match") & " element" & E'Image
              & (if D.Flat then " (flat)" else ""));
      Assert (Steps <= 2 * Run * Chain * Chain,
              "a chain match tries a bounded number of compounds:" & Steps'Image);
   end Expect_Bounded;

   --  A line of elements as long as a selector has compounds, all i but
   --  the last, a b. Flat, each is the previous sibling of the next;
   --  nested, the parent.
   Line : constant := Max_Selector_Length / 2;
   --  An element with fewer elements before it than such a selector
   --  has compounds.
   Shallow : constant := 256;

   type Line_Document (Flat : Boolean) is new Document with null record;

   overriding function Tag_Of (D : Line_Document; E : Positive) return String is
     (if E = Line then "b" else "i");
   overriding function Id_Of (D : Line_Document; E : Positive) return String is ("");
   overriding function Has_Class
     (D : Line_Document; E : Positive; Name : String) return Boolean is (False);
   overriding function Attribute_Of
     (D : Line_Document; E : Positive; Name : String; Found : out Boolean)
      return String;
   overriding function Parent_Of (D : Line_Document; E : Positive) return Natural is
     (if D.Flat then 0 else E - 1);
   overriding function Previous_Sibling_Of
     (D : Line_Document; E : Positive) return Natural is
     (if D.Flat then E - 1 else 0);
   overriding function Next_Sibling_Of
     (D : Line_Document; E : Positive) return Natural is
     (if D.Flat and then E < Line then E + 1 else 0);
   overriding function First_Child_Of (D : Line_Document; E : Positive) return Natural is
     (if not D.Flat and then E < Line then E + 1 else 0);
   overriding function In_State
     (D : Line_Document; E : Positive; State : Dynamic_State) return Boolean is (False);
   overriding function Has_No_Children (D : Line_Document; E : Positive) return Boolean is
     (D.First_Child_Of (E) = 0);

   overriding function Is_Right_To_Left (D : Line_Document; E : Positive) return Boolean is
     (False);

   overriding function Attribute_Of
     (D : Line_Document; E : Positive; Name : String; Found : out Boolean)
      return String is
   begin
      Found := False;
      return "";
   end Attribute_Of;

   --  The flat chain and line, their elements the children of one more,
   --  a body: a Sibling_Memo follows only siblings that have a parent.
   type Parented_Chain is new Chain_Document (Flat => True) with null record;

   overriding function Tag_Of (D : Parented_Chain; E : Positive) return String is
     (if E > Chain then "body" else Tag_Of (Chain_Document (D), E));
   overriding function Parent_Of (D : Parented_Chain; E : Positive) return Natural is
     (if E > Chain then 0 else Chain + 1);
   overriding function Previous_Sibling_Of
     (D : Parented_Chain; E : Positive) return Natural is
     (if E > Chain then 0 else E - 1);
   overriding function First_Child_Of (D : Parented_Chain; E : Positive) return Natural is
     (if E > Chain then 1 else 0);

   type Parented_Line is new Line_Document (Flat => True) with null record;

   overriding function Tag_Of (D : Parented_Line; E : Positive) return String is
     (if E > Line then "body" else Tag_Of (Line_Document (D), E));
   overriding function Parent_Of (D : Parented_Line; E : Positive) return Natural is
     (if E > Line then 0 else Line + 1);
   overriding function Previous_Sibling_Of
     (D : Parented_Line; E : Positive) return Natural is
     (if E > Line then 0 else E - 1);
   overriding function First_Child_Of (D : Parented_Line; E : Positive) return Natural is
     (if E > Line then 1 else 0);

   --  A selector within Max_Selector_Length gives Want at the line's
   --  last element, trying Tries compounds on the way to a match: each
   --  once.
   procedure Expect_Line
     (Text : String; D : Line_Document; Want : Boolean; Tries : Positive := Line)
   is
      S      : Selector;
      Result : Boolean;
      Steps  : Natural;
   begin
      Assert (Text'Length <= Max_Selector_Length, "a line selector is within the cap");
      Assert (Parse (Text, S), "a line selector parses");
      Steps := Adi.HTML_Selectors.Testing.Match_Steps (S, D, Line, Result);
      Assert (Result = Want, "a line selector of" & Text'Length'Image & " characters "
              & (if Want then "matches" else "does not match")
              & (if D.Flat then " (flat)" else " (nested)"));
      Assert (not Want or else Steps = Tries,
              "a line match tries each compound once:" & Steps'Image);
   end Expect_Line;

   --  Text gives Want at element E of D after trying Tries compounds,
   --  as many as the recursive matcher it replaces tried.
   procedure Expect_Tries
     (Text : String; D : Document'Class; E : Positive; Want : Boolean; Tries : Natural)
   is
      S      : Selector;
      Result : Boolean;
      Steps  : Natural;
   begin
      Assert (Text'Length <= Max_Selector_Length and then Parse (Text, S),
              "a selector of" & Text'Length'Image & " characters parses");
      Steps := Adi.HTML_Selectors.Testing.Match_Steps (S, D, E, Result);
      Assert (Result = Want and then Steps = Tries,
              "a selector of" & Text'Length'Image & " characters "
              & (if Want then "matches" else "does not match") & " element" & E'Image
              & " after" & Tries'Image & " tries; got " & Result'Image & Steps'Image);
   end Expect_Tries;

   --  One chain for a failure that depends on the :has() anchor:
   --  r.a > x1.x.a > x2.x > y.y > Pad plain i > div, each the parent of
   --  the next. The padding is enough tries for failures to be
   --  remembered before the anchors are reached.
   Pad    : constant := 70;
   Anchor_Last : constant := 4 + Pad + 1;

   type Anchor_Document is new Document with null record;

   overriding function Tag_Of (D : Anchor_Document; E : Positive) return String is
     (if E = Anchor_Last then "div" else "i");
   overriding function Id_Of (D : Anchor_Document; E : Positive) return String is ("");
   overriding function Has_Class
     (D : Anchor_Document; E : Positive; Name : String) return Boolean is
     ((Name = "a" and then E in 1 | 2)
      or else (Name = "x" and then E in 2 | 3)
      or else (Name = "y" and then E = 4));
   overriding function Attribute_Of
     (D : Anchor_Document; E : Positive; Name : String; Found : out Boolean)
      return String;
   overriding function Parent_Of (D : Anchor_Document; E : Positive) return Natural is (E - 1);
   overriding function Previous_Sibling_Of
     (D : Anchor_Document; E : Positive) return Natural is (0);
   overriding function Next_Sibling_Of
     (D : Anchor_Document; E : Positive) return Natural is (0);
   overriding function First_Child_Of (D : Anchor_Document; E : Positive) return Natural is
     (if E < Anchor_Last then E + 1 else 0);
   overriding function In_State
     (D : Anchor_Document; E : Positive; State : Dynamic_State) return Boolean is (False);
   overriding function Has_No_Children (D : Anchor_Document; E : Positive) return Boolean is
     (E = Anchor_Last);

   overriding function Is_Right_To_Left (D : Anchor_Document; E : Positive) return Boolean is
     (False);

   overriding function Attribute_Of
     (D : Anchor_Document; E : Positive; Name : String; Found : out Boolean)
      return String is
   begin
      Found := False;
      return "";
   end Attribute_Of;

   function Weight (Text : String) return Specificity is
      S : Selector;
   begin
      Assert (Parse (Text, S), "'" & Text & "' parses");
      return Specificity_Of (S);
   end Weight;

begin
   Start_Suite ("html_selectors_test");

   Section ("compounds");
   Expect ("p", 4, True);
   Expect ("P", 4, True);
   Expect ("*", 7, True);
   Expect ("div", 4, False);
   Expect ("p.first", 4, True);
   Expect ("p.second", 4, False);
   Expect ("p.second.extra", 6, True);
   Expect (".extra.second", 6, True);
   Expect ("p.second.missing", 6, False);
   Expect ("#main", 3, True);
   Expect ("#MAIN.note", 3, True);
   Expect ("div#other", 3, False);
   Expect ("a[href]", 5, True);
   Expect ("a[ href = x ]", 5, True);
   Expect ("a[href=""x""]", 5, True);
   Expect ("a[href='y']", 5, False);
   Expect ("a[href=""\78""]", 5, True);
   Expect ("a[href='\78 ']", 5, True);
   Expect ("a[href=""\x""]", 5, True);
   Expect ("a[href=""x\" & ASCII.LF & """]", 5, True);
   Expect ("a[href=""\""x""]", 5, False);
   Expect ("a[href=""\78\78""]", 5, False);
   Expect ("p[href]", 4, False);
   Expect ("a[href~=x]", 5, True);
   Expect ("a[href|=x]", 5, True);
   Expect ("a[href^=x]", 5, True);
   Expect ("a[href$=x]", 5, True);
   Expect ("a[href*=x]", 5, True);
   Expect ("a[href^=y]", 5, False);
   Rejects ("a[href~x]");

   Section ("combinators");
   Expect ("div p", 4, True);
   Expect ("body p", 4, True);
   Expect ("html body div p a", 5, True);
   Expect ("div > p", 4, True);
   Expect ("div>p", 4, True);
   Expect ("body > p", 4, False);
   Expect ("ul p", 4, False);
   Expect ("p + p", 6, True);
   Expect ("p + p", 4, False);
   Expect ("p ~ p", 6, True);
   Expect ("div ~ ul", 7, True);
   Expect ("div + ul > li", 9, True);
   Expect (".note p.second", 6, True);
   Expect ("#main > .first > a", 5, True);
   Expect ("li + li", 9, True);
   Expect ("li + li", 8, False);

   Section ("pseudo-classes");
   Expect ("a:hover", 5, True);
   Expect ("p:hover", 4, True);
   Expect ("div:hover a", 5, True);
   Expect ("p.second:hover", 6, False);
   Expect ("a:active", 5, False);
   Expect ("a:link", 5, True);
   Expect ("p:link", 4, False);
   Expect ("a:visited", 5, False);
   Expect ("li:first-child", 8, True);
   Expect ("li:first-child", 9, False);
   Expect ("li:last-child", 9, True);
   Expect ("p:first-child", 4, True);
   Expect ("p:last-child", 6, True);

   Section ("structural and state pseudo-classes");
   Expect (":root", 1, True);
   Expect (":root", 2, False);
   Expect ("a:empty", 5, True);
   Expect ("p:empty", 4, False);
   Expect ("p:first-of-type", 4, True);
   Expect ("p:first-of-type", 6, False);
   Expect ("p:last-of-type", 6, True);
   Expect ("div:only-of-type", 3, True);
   Expect ("p:only-of-type", 4, False);
   Expect ("a:only-child", 5, True);
   Expect ("li:only-child", 8, False);
   Expect ("li:nth-child(2)", 9, True);
   Expect ("li:nth-child(2)", 8, False);
   Expect ("li:nth-child(odd)", 8, True);
   Expect ("li:nth-child(even)", 9, True);
   Expect ("li:nth-child( 2n + 1 )", 8, True);
   Expect ("li:nth-child(2n+1)", 9, False);
   Expect ("li:nth-child(-n+1)", 8, True);
   Expect ("li:nth-child(-n+1)", 9, False);
   Expect ("li:nth-child(n)", 9, True);
   Expect ("li:nth-last-child(1)", 9, True);
   Expect ("li:nth-last-child(1)", 8, False);
   Expect ("p:nth-of-type(2)", 6, True);
   Expect ("p:nth-last-of-type(2)", 4, True);
   Expect ("a:focus", 5, False);
   Expect ("a:not(:focus)", 5, True);
   Expect ("a:focus-visible", 5, False);
   Expect ("a:disabled", 5, False);
   Expect ("a:checked", 5, False);
   Rejects ("li:nth-child()");
   Rejects ("li:nth-child(foo)");
   Rejects ("li:nth-child(2n1)");
   Assert (Weight ("p:nth-child(2)") = (Ids => 0, Classes => 1, Types => 1),
           ":nth-child weighs as a class");

   Section ("outside the grammar");
   Rejects ("");
   Rejects ("   ");
   Rejects ("p::first-line");
   Rejects ("p::before span");
   Rejects ("p::before.x");
   Rejects ("p::before > a");
   Expect ("p:is(::before)", 4, False);
   Rejects ("p::before()");
   Rejects ("p::hover");
   Expect ("a:nth-child(2)", 5, False);
   Rejects ("> p");
   Rejects ("p >");
   Rejects ("p..x");
   Rejects ("#");
   Rejects ("[href");
   Rejects ("p ! q");
   Rejects ("p, q");

   Section (":dir()");
   Expect ("ul:dir(rtl)", 7, True);
   Expect ("li:dir(rtl)", 8, True);
   Expect ("li:dir(ltr)", 8, False);
   Expect ("p:dir(ltr)", 4, True);
   Expect (":dir( RTL )", 3, False);
   Expect (":dir(rtl) li", 9, True);
   Expect (":dir(ltr) > ul", 7, True);
   Expect ("li:dir(auto)", 8, False);
   Expect ("p:not(:dir(rtl))", 4, True);
   Rejects ("p:dir()");
   Rejects ("p:dir(rtl");
   Assert (Weight ("li:dir(rtl)") = (Ids => 0, Classes => 1, Types => 1),
           ":dir() counts as a pseudo-class");

   Section ("pseudo-elements");
   declare
      procedure Pseudo (Text : String; E : Positive; Want : Pseudo_Element) is
         S : Selector;
      begin
         Assert (Parse (Text, S), "'" & Text & "' parses");
         Assert (Pseudo_Of (S) = Want, "'" & Text & "' is " & Want'Image);
         Assert (Matches (S, Doc, E), "'" & Text & "' matches its element");
      end Pseudo;
      S : Selector;
   begin
      Pseudo ("p::before", 4, Before);
      Pseudo ("p::AFTER", 4, After);
      Pseudo ("p:before", 4, Before);
      Pseudo ("div > p.first::after", 4, After);
      Pseudo ("p:hover::before ", 4, Before);
      Pseudo ("::before", 4, Before);
      Assert (Parse ("p", S) and then Pseudo_Of (S) = No_Pseudo, "a plain selector has none");
      Expect ("div::before", 4, False);
      Assert (Weight ("p::before") = (Ids => 0, Classes => 0, Types => 2),
              "a pseudo-element weighs as a type");
   end;

   Section ("specificity");
   Assert (Weight ("#a .b c") = (Ids => 1, Classes => 1, Types => 1), "#a .b c is 1,1,1");
   Assert (Weight ("a:hover") = (Ids => 0, Classes => 1, Types => 1), "a:hover is 0,1,1");
   Assert (Weight ("a[href].x") = (Ids => 0, Classes => 2, Types => 1), "an attribute counts as a class");
   Assert (Weight ("*") = (Ids => 0, Classes => 0, Types => 0), "* is 0,0,0");
   Assert (Weight ("p:is(.x, #a)") = (Ids => 1, Classes => 0, Types => 1),
           ":is weighs as its weightiest selector");
   Assert (Weight ("p:not(.x)") = (Ids => 0, Classes => 1, Types => 1), ":not weighs as its selector");
   Assert (Weight (":where(#a .b) p") = (Ids => 0, Classes => 0, Types => 1), ":where weighs nothing");

   Section (":is, :where, :not");
   Expect ("p:not(.first)", 6, True);
   Expect ("p:not(.first)", 4, False);
   Expect ("p:not(.x, .second)", 6, False);
   Expect (":is(p, li)", 8, True);
   Expect (":is(p, li)", 3, False);
   Expect (":where(div p) a", 5, True);
   Expect ("div :is(.second, a)", 6, True);
   Expect (":is(ul > li)", 9, True);
   Expect (":is(:nth-child(2), .first)", 4, True);
   Expect ("p:is(.second:not(.extra))", 6, False);
   Expect ("p:not(:nth-child(2))", 4, True);
   Expect ("p:not(:nth-child(2))", 6, False);
   Rejects ("p:not()");
   Rejects ("p:is(.x");

   Section ("escapes");
   Expect (".second.\65 xtra", 6, True);
   Expect (".fir\st", 4, True);
   Expect (":is(.fir\st, .x\))", 4, True);
   Expect ("\70 .first", 4, True);
   Assert (Weight ("p") < Weight (".x"), "a class outweighs a type");
   Assert (Weight (".x .y .z") < Weight ("#a"), "an id outweighs any number of classes");
   Assert (not (Weight ("p") < Weight ("p")), "equal is not less");

   Section (":has()");
   Expect ("div:has(> p.first)", 3, True);
   Expect ("div:has(> a)", 3, False);
   Expect ("div:has(a)", 3, True);
   Expect ("body:has(p a)", 2, True);
   Expect ("body:has(> div > p)", 2, True);
   Expect ("html:has(> div)", 1, False);
   Expect ("ul:has(> li + li)", 7, True);
   Expect ("ul:has(> li + p)", 7, False);
   Expect ("p:has(+ p)", 4, True);
   Expect ("p:has(~ p.second)", 4, True);
   Expect ("p.second:has(+ p)", 6, False);
   Expect ("div:has(+ ul)", 3, True);
   Expect ("div:has(~ ul > li)", 3, True);
   Expect ("div:has(~ ul > p)", 3, False);
   Expect ("p:has(> b, > a)", 4, True);
   Expect ("li:not(:has(a))", 8, True);
   Expect ("div:has(:is(.first, .none) > a)", 3, True);
   Expect ("div:has(a:hover)", 3, True);
   Expect ("body:has(> p)", 2, False);
   Rejects ("div:has()");
   Rejects ("div:has(:has(a))");
   Rejects ("div:has(> p, )");
   Rejects ("div:has(::before)");
   Assert (Weight ("div:has(> p.first)") = (Ids => 0, Classes => 1, Types => 2),
           ":has() weighs as its weightiest argument");
   declare
      S : Selector;
   begin
      Assert (Parse ("div:has(a:hover)", S) and then Is_Dynamic (S, Hovered), "a :hover in :has() is dynamic");
   end;

   Section ("backtracking");
   declare
      Nested : Chain_Document (Flat => False);
      Flat   : Chain_Document (Flat => True);
   begin
      Expect_Bounded (Repeat (".x ", Run + 1) & "div", Nested, Chain, False);
      Expect_Bounded (Repeat (".x ", Run) & "div", Nested, Chain, True);
      Expect_Bounded (Repeat (".x .y ", 10) & "div", Nested, Chain, False);
      Expect_Bounded (Repeat (".x ", 20) & Repeat (".y ", 20) & "div", Nested, Chain, True);
      Expect_Bounded (".p > .x .y div", Nested, Chain, True);
      Expect_Bounded (".p > .x > .y div", Nested, Chain, False);
      Expect_Bounded (".p > .x .y .y > div", Nested, Chain, True);
      Expect_Bounded (Repeat (".x ~ ", Run + 1) & "div", Flat, Chain, False);
      Expect_Bounded (".p + .x ~ .y ~ div", Flat, Chain, True);
      Expect_Bounded (".p + .y ~ div", Flat, Chain, False);
      Expect_Bounded (".p:has(" & Repeat (".x ", Run + 1) & ".y)", Nested, 1, False);
      Expect_Bounded (".p:has(" & Repeat (".x ", Run) & ".y)", Nested, 1, True);
      Expect_Bounded (".p:has(~ " & Repeat (".x ~ ", Run + 1) & "div)", Flat, 1, False);
      Expect_Bounded (":is(" & Repeat (".x ", Run + 1) & "div, .p > .x .y div)", Nested, Chain, True);
      Expect_Bounded (":not(" & Repeat (".x ", Run + 1) & "div)", Nested, Chain, True);
   end;

   --  Under anchor x1, the second .x at x2 fails, there being no .x
   --  between them; under r it holds, x1 being one. A failure kept
   --  without its anchor would make the selector miss.
   declare
      Doc_A : Anchor_Document;
      S     : Selector;
      Result : Boolean;
      Steps  : Natural;
   begin
      Assert (Parse (".a:has(.x .x .y) div", S), "an anchored selector parses");
      Steps := Adi.HTML_Selectors.Testing.Match_Steps (S, Doc_A, Anchor_Last, Result);
      Assert (Result and then Steps > 64,
              "a failure under one :has() anchor does not hold under another:" & Steps'Image);
      Assert (Parse (".a:has(.x .x .x .y) div", S), "an anchored selector parses");
      Assert (not Matches (S, Doc_A, Anchor_Last), "and three .x are not there to match");
   end;

   Section ("longest chains");
   declare
      Nested : Line_Document (Flat => False);
      Flat   : Line_Document (Flat => True);
   begin
      Expect_Line (Repeat ("*~", Line - 1) & "b", Flat, True);
      Expect_Line (Repeat ("*+", Line - 1) & "b", Flat, True);
      Expect_Line (Repeat ("*>", Line - 1) & "b", Nested, True);
      Expect_Line (Repeat ("* ", Line - 1) & "b", Nested, True);
      Expect_Line ("b+" & Repeat ("*+", Line - 2) & "b", Flat, False);
      Expect_Line ("b>" & Repeat ("*>", Line - 2) & "b", Nested, False);
      Expect_Line (Repeat ("*+", Line - 1) & "i", Flat, False);
      Expect_Line (":is(" & Repeat ("*>", Line - 4) & "b)", Nested, True, Tries => Line - 2);
      Expect_Tries ("i:has(~" & Repeat ("*~", Line - 5) & "b)", Flat, 1, True, 4091);

      --  Failing at the cap, below too few elements to match: every way
      --  is tried, failures remembered past Remember_After.
      Expect_Tries ("b " & Repeat ("* ", Line - 2) & "*", Nested, Shallow, False, 2_763_776);
      Expect_Tries ("b~" & Repeat ("*~", Line - 2) & "*", Flat, Shallow, False, 2_763_776);

      --  Each element a :has() anchor whose argument fails at every
      --  element after it, with more frames held than are kept near:
      --  Max_Failures is reached and the match gives up, at about half
      --  the tries a full search takes.
      Expect_Tries ("*:has(.x b)" & Repeat (" *", 20) & " b", Nested, Line, False, 2_139_082);
      Expect_Tries ("*:has(~ .x ~ b)" & Repeat (" ~ *", 20) & " ~ b", Flat, Line, False, 2_139_082);

      --  The pseudo-classes nested Max_Nesting deep, their chain matched
      --  while the outer one holds more frames than are kept near. Under
      --  an odd count of :not(), some ancestor's chain still fails.
      Expect_Tries (Repeat (":is(", Max_Nesting) & Repeat ("* ", 20) & "i" & Repeat (")", Max_Nesting)
                    & " " & Repeat ("* ", 20) & "b", Nested, Line, True, 58);
      Expect_Tries (Repeat (":not(", Max_Nesting - 1) & ":is(" & Repeat ("* ", 20) & "i"
                    & Repeat (")", Max_Nesting) & " " & Repeat ("* ", 20) & "b", Nested, Line, True,
                    75_456);
      Expect_Tries (Repeat (":is(", Max_Nesting - 1) & "i:has(" & Repeat ("* ", 20) & "b)"
                    & Repeat (")", Max_Nesting - 1) & " " & Repeat ("* ", 20) & "i",
                    Nested, Line - 1, True, 79);
   end;

   --  Chains about as long as the frames kept near, matching and
   --  failing with backtracking.
   declare
      Nested : Chain_Document (Flat => False);
      Flat   : Chain_Document (Flat => True);
      type Tries_By_Length is array (14 .. 18) of Natural;
      Hits   : constant Tries_By_Length := [others => 42];
      Misses : constant Tries_By_Length := [7502, 7908, 8286, 8637, 8962];
      Sibling_Misses : constant Tries_By_Length := Misses;
   begin
      for N in Hits'Range loop
         Expect_Tries (".x " & Repeat (".y ", N - 2) & "div", Nested, Chain, True, Hits (N));
         Expect_Tries (".y " & Repeat (".x ", N - 2) & "div", Nested, Chain, False, Misses (N));
         Expect_Tries (".y ~ " & Repeat (".x ~ ", N - 2) & "div", Flat, Chain, False,
                       Sibling_Misses (N));
      end loop;
      Expect_Tries (Repeat (".x ", Run + 1) & "div", Nested, Chain, False, 11_562);
   end;

   Section ("selector caps");
   Rejects (Repeat (":is(", 100_000) & "p" & Repeat (")", 100_000));
   Rejects (Repeat ("p ", Max_Selector_Length / 2) & "p");
   Expect (Repeat ("p ", Max_Selector_Length / 2 - 1) & "p", 4, False);
   Expect (Repeat (":is(", Max_Nesting) & "p" & Repeat (")", Max_Nesting), 4, True);
   Expect (Repeat (":not(", Max_Nesting - 1) & ":is(p" & Repeat (")", Max_Nesting), 4, False);
   Rejects (Repeat (":is(", Max_Nesting + 1) & "p" & Repeat (")", Max_Nesting + 1));
   Rejects (":is(p, " & Repeat (":where(", Max_Nesting) & "p" & Repeat (")", Max_Nesting + 1));

   Section ("places among siblings");
   Assert (Sibling_Position (Doc, 9, From_End => False, Of_Type => False) = 2
             and then Sibling_Position (Doc, 9, From_End => True, Of_Type => False) = 1
             and then Sibling_Position (Doc, 4, From_End => True, Of_Type => True) = 2
             and then Sibling_Position (Doc, 6, From_End => False, Of_Type => True) = 2,
           "a document's places walk its siblings, the type folded to lower case");
   Expect ("li:nth-child(2)", 9, True);
   Expect ("li:nth-last-child(2)", 8, True);
   Expect ("p:nth-of-type(2)", 6, True);
   Expect ("p:nth-last-of-type(2)", 4, True);
   Expect ("p:only-of-type", 4, False);
   Expect ("ul:only-of-type", 7, True);

   Section ("a match given a limit");
   declare
      S      : Selector;
      Result : Boolean;
      Full   : Natural;
      Steps  : Natural := 0;
   begin
      Assert (Parse ("html body div p a", S), "the chain parses");
      Full := Adi.HTML_Selectors.Testing.Match_Steps (S, Doc, 5, Result);
      Assert (Result and then Full >= 5, "unlimited, it matches in" & Full'Image & " compounds");
      Assert (Matches (S, Doc, 5, Limit => Full, Steps => Steps) and then Steps = Full,
              "a limit it reaches lets it match");
      Assert (not Matches (S, Doc, 5, Limit => Full - 1, Steps => Steps)
                and then Steps <= Full - 1,
              "one short, it gives up without a match:" & Steps'Image);
      Assert (not Matches (S, Doc, 5, Limit => 0, Steps => Steps) and then Steps = 0,
              "a limit of none tries nothing");
   end;
   declare
      S      : Selector;
      Steps  : Natural := 0;
      Flat   : Chain_Document (Flat => True);
   begin
      Assert (Parse ("b:has(~ div)", S), "a :has() selector parses");
      Assert (Matches (S, Flat, 1, Limit => Natural'Last, Steps => Steps) and then Steps > 10,
              "unlimited, it walks the line of siblings to the div:" & Steps'Image);
      Assert (not Matches (S, Flat, 1, Limit => 10, Steps => Steps) and then Steps <= 10,
              "a :has() walk stops at the limit:" & Steps'Image);
   end;

   --  A Sibling_Memo kept across the matches of a selector over every
   --  element answers as matching each alone does, in any order, and
   --  makes the matches over a parent's children try each child once
   --  for each compound a ~ follows.
   Section ("sibling memo");
   declare
      Nested   : Chain_Document (Flat => False);
      Parented : Parented_Chain;
      type Text_Access is access constant String;
      Texts  : constant array (Positive range <>) of Text_Access :=
        [new String'(".p ~ .x"), new String'(".p ~ .y"), new String'(".x ~ .y ~ div"),
         new String'(".p + .x ~ .y"), new String'(".y ~ .x"), new String'("i ~ i ~ i"),
         new String'(".p ~ :not(.x)"), new String'(":is(.p, .y) ~ .y"),
         new String'(".p ~ .x:has(~ div)"), new String'("b ~ i.y ~ div"),
         new String'(".x ~ .x ~ .y"), new String'("* ~ div"), new String'(".x ~ .p"),
         new String'(":not(.p ~ .x)"), new String'(".p ~ :is(.x ~ .y)"), new String'(".p > .x"),
         new String'(".p .x ~ .y"), new String'(".p ~ .x + .x ~ .y"), new String'(".x + .y ~ div"),
         new String'(".x ~ .y:first-child"), new String'(".p ~ .y ~ .x"),
         new String'("body > .p ~ .y"), new String'("body .x ~ div"), new String'("div ~ .p ~ .x"),
         new String'(":is(.p ~ .x, .y) ~ div"), new String'(".x:not(.p ~ .y) ~ .y"),
         new String'(".x ~ :has(~ .y) ~ .y"), new String'(":nth-child(3n) ~ .y:nth-child(even)"),
         new String'(".p ~ .x:last-child"), new String'("body:has(> .p ~ div) .x ~ .y")];
      Tree_Texts : constant array (Positive range <>) of Text_Access :=
        [new String'("p ~ *"), new String'("* ~ li"), new String'("div ~ *"), new String'("p ~ p"),
         new String'(":is(p, li) ~ *"), new String'("* ~ :not(p)"), new String'("div ~ ul > li ~ li"),
         new String'("body > * ~ *"), new String'("#main > p ~ .extra")];

      --  The order elements are matched in: forward, backward, and odd
      --  places forward then even ones backward.
      type Order is (Forward, Backward, Interleaved);

      function Nth (O : Order; N, Last : Positive) return Positive is
        (case O is
            when Forward  => N,
            when Backward => Last + 1 - N,
            when Interleaved =>
              (if N <= (Last + 1) / 2 then 2 * N - 1
               else 2 * (Last / 2 - (N - (Last + 1) / 2) + 1)));

      --  The memo's answers, matching in each order, against each match
      --  alone.
      procedure Same (Text : String; D : Document'Class; Last : Positive) is
         S       : Selector;
         Steps   : Natural;
         Gave_Up : Boolean;
      begin
         Assert (Parse (Text, S), "'" & Text & "' parses");
         for O in Order loop
            declare
               Memo : Sibling_Memo;
               Same : Boolean := True;
               Seen : array (1 .. Last) of Boolean := [others => False];
            begin
               for N in 1 .. Last loop
                  declare
                     E : constant Positive := Nth (O, N, Last);
                  begin
                     Seen (E) := True;
                     Same := Same
                       and then Matches (S, D, E, Natural'Last, 1, Memo, Steps, Gave_Up)
                                = Matches (S, D, E)
                       and then not Gave_Up;
                  end;
               end loop;
               Assert (Same and then (for all B of Seen => B),
                       "'" & Text & "' with a memo, " & O'Image & ", answers as without");
            end;
         end loop;
      end Same;

      Line_Flat : Parented_Line;

      --  Text over the first Run elements of the line, each after the
      --  last, matching those from From on (none if From is 0): the steps
      --  with a memo, within Most (exactly Most if Exact), and the scans
      --  it keeps; without one, for a selector of two compounds, at least
      --  half the square of Run.
      Run : constant := 1_000;

      procedure Linear
        (Text : String; Most : Natural; Scans : Natural; Quadratic : Boolean := False;
         From : Natural := 0; Exact : Boolean := False)
      is
         S       : Selector;
         Memo    : Sibling_Memo;
         Steps   : Natural;
         Gave_Up : Boolean;
         Right   : Boolean := True;
         With_Memo, Without : Natural := 0;
      begin
         Assert (Parse (Text, S), "'" & Text & "' parses");
         for E in 1 .. Run loop
            Right := Right
              and then Matches (S, Line_Flat, E, Natural'Last, 7, Memo, Steps, Gave_Up)
                         = (From /= 0 and then E >= From);
            With_Memo := With_Memo + Steps;
            if Quadratic and then not Matches (S, Line_Flat, E, Natural'Last, Steps) then
               Without := Without + Steps;
            end if;
         end loop;
         Assert (Right, "'" & Text & "' matches the elements of the line it selects");
         Assert ((if Exact then With_Memo = Most else With_Memo <= Most),
                 "'" & Text & "' over" & Run'Image & " siblings:" & With_Memo'Image
                 & " steps with a memo, " & (if Exact then "" else "within") & Most'Image);
         Assert (not Quadratic or else Without >= Run * Run / 2,
                 "and" & Without'Image & " without one");
         Assert (Adi.HTML_Selectors.Testing.Memo_Entries (Memo) = Scans,
                 "the memo keeping a scan for each compound a ~ follows:"
                 & Adi.HTML_Selectors.Testing.Memo_Entries (Memo)'Image);
         Clear (Memo);
         Assert (Adi.HTML_Selectors.Testing.Memo_Entries (Memo) = 0, "and none once cleared");
      end Linear;
   begin
      for T of Texts loop
         Same (T.all, Nested, Chain);
         Same (T.all, Parented, Chain + 1);
      end loop;
      --  The fixed tree: siblings under three parents.
      for T of Tree_Texts loop
         Same (T.all, Doc, Tree'Last);
      end loop;
      Linear ("b ~ i", 3 * Run, Scans => 1, Quadratic => True);
      Linear ("b ~ i ~ i ~ i", 8 * Run, Scans => 3);
      Linear ("b ~ * ~ i", 6 * Run, Scans => 2);
      --  Found at the 500th: each element a step and a look-up, each of
      --  the first 500 tried once, the first one matching kept.
      Linear (":nth-child(500) ~ i", 2 * Run + 500 - 1, Scans => 1, From => 501, Exact => True);
      declare
         S       : Selector;
         Memo    : Sibling_Memo;
         Steps   : Natural;
         Gave_Up : Boolean;
      begin
         Assert (Parse ("b " & Repeat ("* ", 40) & "*", S), "a long selector parses");
         Assert (not Matches (S, Nested, Chain, 10, 1, Memo, Steps, Gave_Up) and then Gave_Up,
                 "a match past its limit says it gave up:" & Steps'Image);
         Assert (Matches (S, Nested, Chain, Natural'Last, 1, Memo, Steps, Gave_Up) = Matches (S, Nested, Chain)
                 and then not Gave_Up,
                 "and one within it does not");
      end;

      --  A match that gives up keeps nothing: ".x ~ .y" stopped three
      --  steps in at the last .y keeps no scan, and the next match
      --  answers right.
      declare
         S       : Selector;
         Memo    : Sibling_Memo;
         Steps   : Natural;
         Gave_Up : Boolean;
      begin
         Assert (Parse (".x ~ .y", S), "'.x ~ .y' parses");
         Assert (not Matches (S, Parented, Chain - 1, 3, 1, Memo, Steps, Gave_Up) and then Gave_Up,
                 "a scan past its limit gives up");
         Assert (Adi.HTML_Selectors.Testing.Memo_Entries (Memo) = 0, "and keeps no scan");
         Assert (Matches (S, Parented, Chain - 1, Natural'Last, 1, Memo, Steps, Gave_Up)
                 and then not Gave_Up, "the next match finds the .x");
      end;

      --  At Max_Sibling_Memo scans the memo empties and fills again: one
      --  scan for each of that many owners and one more, then every
      --  owner's answers as before.
      declare
         S, T    : Selector;
         Memo    : Sibling_Memo;
         Steps   : Natural;
         Gave_Up : Boolean;
         Right   : Boolean := True;
      begin
         Assert (Parse (".p ~ .x", S) and then Parse (".y ~ .x", T), "'.p ~ .x', '.y ~ .x' parse");
         for Owner in 1 .. Max_Sibling_Memo + 1 loop
            Right := Right and then Matches (S, Parented, 3, Natural'Last, Owner, Memo, Steps, Gave_Up);
         end loop;
         Assert (Right, "every owner's scan finds the .p");
         Assert (Adi.HTML_Selectors.Testing.Memo_Entries (Memo) = 1,
                 "the memo emptied at its cap, then kept the last:"
                 & Adi.HTML_Selectors.Testing.Memo_Entries (Memo)'Image);
         for Owner in Max_Sibling_Memo - 1 .. Max_Sibling_Memo + 1 loop
            Right := Right and then Matches (S, Parented, 4, Natural'Last, Owner, Memo, Steps, Gave_Up)
              and then not Matches (T, Parented, 4, Natural'Last, Owner + 2 ** 19, Memo, Steps, Gave_Up);
         end loop;
         Assert (Right, "and they answer as before");
      end;
   end;

   Section ("dynamic");
   declare
      S : Selector;
   begin
      Assert (Parse ("div:hover p", S) and then Is_Dynamic (S, Hovered), ":hover is dynamic");
      Assert (Parse ("a:active", S) and then Is_Dynamic (S, Activated), ":active is dynamic");
      Assert (Parse ("li:first-child", S)
              and then (for all State in Dynamic_State => not Is_Dynamic (S, State)),
              ":first-child is not");
      Assert (Parse ("p:not(:focus-within) a", S) and then Is_Dynamic (S, Focused_Within)
              and then not Is_Dynamic (S, Focused) and then not Is_Dynamic (S, Hovered),
              ":focus-within is, by the focus alone");
   end;

   Finish;
end Html_Selectors_Test;
