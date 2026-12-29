--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Containers.Indefinite_Vectors;

--  Media queries, supports conditions and the at-rules around style
--  rules, for a stylesheet read against a viewport: @media and
--  @supports blocks whose condition holds are kept, their rules taken
--  out of the block, and the rest dropped, with the other at-rules a
--  rule sheet has no use for.
--
--  The viewport is a screen of Width by Height CSS pixels at Ratio
--  device pixels each, with a fine pointer that hovers, in light mode,
--  without reduced motion or scripting. A feature not known here makes
--  its query false, as CSS has it, and so does a value not of the
--  feature's type. A length is px, em or rem (of the initial 16px) or
--  0, a resolution dppx, x, dpi or dpcm, either possibly calc(), min(),
--  max() or clamp() of its units, read by Adi.CSS_Calc; a percentage
--  makes its query false.
package Adi.CSS_Media is

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  @media, @supports and @layer blocks one inside another, and
   --  parentheses in a query or condition: a block past it is dropped,
   --  a query or condition past it does not hold.
   Max_Nesting : constant := 16;

   type Viewport is record
      Width, Height : Float := 0.0;
      Ratio         : Float := 1.0;
   end record;

   --  Whether a media query list (what follows "@media") holds.
   function Matches (Query : String; View : Viewport) return Boolean;

   --  Whether a supports condition (what follows "@supports") holds. A
   --  declaration in parentheses holds when a document's rule keeps it
   --  (Adi.CSS_Parser.Accepts); selector() when its argument is one
   --  selector, not a list, that Adi.HTML_Selectors parses; not, and, or and parentheses combine them,
   --  and and or not mixed at one level. Another function, or other text
   --  in parentheses, does not hold; a condition outside the grammar, or
   --  one nesting parentheses past Max_Nesting, does not hold at all.
   --  With Declaration_Alone, a declaration without parentheses may
   --  stand for the whole, as in an import's supports().
   function Supports
     (Condition : String; Declaration_Alone : Boolean := False) return Boolean;

   --  A sheet's comments and literals, read as Adi.CSS_Parser reads them
   --  once it has taken the comments out: a comment to "*/"; a string to
   --  its quote, or unclosed to the line break it stops before, where a
   --  backslash escapes the character after it, or a CR LF together; an
   --  unquoted url( to its ")", a backslash escaping as in a string; a
   --  backslash outside them and the character after it. Everything that
   --  walks a sheet here, @media blocks and the imports Adi.CSS_Imports
   --  follows, reads them this way.
   type Literal_Kind is (No_Literal, Comment, Quoted, Unquoted_URL, Escape);

   type Literal is record
      Kind      : Literal_Kind := No_Literal;
      --  Past its end, the end of the text + 1 at most; where it starts
      --  for No_Literal.
      Stop      : Positive := 1;
      --  It runs to the end of the text without its end: a comment,
      --  string or url without the mark that ends it, an escape without
      --  the character it escapes.
      Open      : Boolean := False;
      --  Open, the text ending in the backslash of an escape.
      In_Escape : Boolean := False;
   end record;

   --  The literal starting at I of CSS, if any.
   function Literal_At (CSS : String; I : Positive) return Literal;

   --  Whether a media query's answer can change with the viewport's size.
   function Sized_Query (Query : String) return Boolean;

   --  A widget sheet with its @media blocks resolved for View, those not
   --  inside another block: the rules of one that holds are taken out of
   --  it, a :root rule or an at-rule among them dropped and reported.
   --  The rest is left for Adi.CSS_Parser to read or refuse.
   function Apply_To_Widgets (CSS : String; View : Viewport) return String;

   --  CSS with every @media and @supports block resolved for View: a
   --  block whose condition holds gives up its rules, nested blocks
   --  resolved likewise; one whose does not is dropped. @layer blocks
   --  give up their rules too; @font-face, @keyframes, @page and other
   --  blocks are dropped, as are @import, @charset and @namespace
   --  statements. @property is kept. Nested in a style rule's block
   --  (CSS Nesting 1 3.2), a block that holds gives up its declarations
   --  and rules to that rule, between ";"s, and any other at-rule is
   --  dropped.
   function Apply (CSS : String; View : Viewport) return String;

   --  The media queries of a sheet, nested ones included (in @supports
   --  blocks too, whether they hold or not), to tell when
   --  a new viewport changes what Apply keeps.
   type Query_List is private;

   function Queries (CSS : String) return Query_List;

   --  One character per query, '1' where it holds: two viewports that
   --  give the same answers give the same sheet.
   function Answers (Q : Query_List; View : Viewport) return String;

   --  Whether any of Q is a Sized_Query.
   function Sized (Q : Query_List) return Boolean;

private

   package String_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);

   type Query_List is record
      Items : String_Vectors.Vector;
   end record;

end Adi.CSS_Media;
