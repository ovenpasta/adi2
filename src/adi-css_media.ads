--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Containers.Indefinite_Vectors;

--  Media queries and the at-rules around style rules, for a stylesheet
--  read against a viewport: @media blocks whose query holds are kept,
--  their rules taken out of the block, and the rest dropped, with the
--  other at-rules a rule sheet has no use for.
--
--  The viewport is a screen of Width by Height CSS pixels at Ratio
--  device pixels each, with a fine pointer that hovers, in light mode,
--  without reduced motion or scripting. A feature not known here makes
--  its query false, as CSS has it.
package Adi.CSS_Media is

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  @media and @layer blocks one inside another, and parentheses one
   --  inside another in a media query: a block past it is dropped, its
   --  queries not collected; a query past it does not hold.
   Max_Nesting : constant := 16;

   type Viewport is record
      Width, Height : Float := 0.0;
      Ratio         : Float := 1.0;
   end record;

   --  Whether a media query list (what follows "@media") holds.
   function Matches (Query : String; View : Viewport) return Boolean;

   --  CSS with every @media block resolved for View: a block whose query
   --  holds gives up its rules, nested blocks resolved likewise; one
   --  that does not is dropped. @layer blocks give up their rules too;
   --  @supports, @font-face, @keyframes, @page and other blocks are
   --  dropped, as are @import, @charset and @namespace statements.
   --  @property is kept.
   function Apply (CSS : String; View : Viewport) return String;

   --  The media queries of a sheet, nested ones included, to tell when
   --  a new viewport changes what Apply keeps.
   type Query_List is private;

   function Queries (CSS : String) return Query_List;

   --  One character per query, '1' where it holds: two viewports that
   --  give the same answers give the same sheet.
   function Answers (Q : Query_List; View : Viewport) return String;

private

   package String_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);

   type Query_List is record
      Items : String_Vectors.Vector;
   end record;

end Adi.CSS_Media;
