--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Unbounded;

--  A document's stylesheet with the @import rules that open it followed:
--  each replaced by the sheet it names, inside an @media block for its
--  media query list, so the imported rules stand where the rule does in
--  cascade order, before the importing sheet's own. Imported sheets'
--  imports are followed likewise.
--
--  An @import is one of "@import url(...)" or "@import "..."", then
--  optionally layer or layer(...), supports(...) and a media query
--  list, up to ";". It opens the sheet: only @charset and @layer
--  statements may come before it; any other rule ends the imports, and
--  an @import after it is left in place for the rule sheet to drop.
--  layer is read and ignored, as @layer blocks apply as plain rules; an
--  import whose supports() does not hold (Adi.CSS_Media.Supports, a
--  declaration alone standing for the condition) is not followed.
--
--  References stay relative to the document: one written in an imported
--  sheet is resolved against the reference that named the sheet
--  (Resolve), so a caller resolving references against the document's
--  address reads it against the sheet's.
--
--  Every sheet Expand appends, imported or not, is closed: what it
--  leaves open at its end (a comment, a string, an unquoted url(, an
--  escape, parentheses and brackets, a prelude without its block, blocks)
--  is ended there, so it cannot reach into what follows it. Comments and
--  literals are read as Adi.CSS_Media.Literal_At reads them, as
--  Adi.CSS_Parser does. A brace inside a literal, and a "}" that closes
--  nothing, are written as escapes (\7b, \7d), which no walk of the text
--  counts as a brace: the same text to CSS, but for the stray "}", which
--  still spoils the rule it starts. HTML comment marks outside blocks
--  are written as spaces, as CSS ignores them there.
package Adi.CSS_Imports is

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  Sheets one inside another through imports, a document's own at 0:
   --  an import deeper than this is not followed.
   Max_Import_Depth : constant := 8;
   --  Imports one document follows: past it, the rest are not.
   Max_Imports : constant := 256;
   --  Characters the sheets one document imports bring, a sheet counted
   --  each time it is imported, with what closing it adds: an import
   --  whose sheet would pass it is not followed. Closing is counted once
   --  the sheet is in, so the last one followed may pass it by what
   --  closing it added, at most three times its length.
   Max_Import_Bytes : constant := 16 * 2 ** 20;

   --  What one document's imports have spent of those limits, carried
   --  from one of its sheets to the next.
   type Budget is record
      Imports : Natural := 0;
      Bytes   : Natural := 0;
   end record;

   --  Appends Sheet to Result with the imports that open it followed.
   --  Base is the reference that named Sheet, "" for a sheet the
   --  document holds. Fetch answers with the text of the sheet a
   --  reference names, given the import's media query list ("" for
   --  none), or with "" when it has none or does not want it. An import
   --  is not followed when its supports() does not hold, when it would
   --  make a cycle with the sheets it is inside, past the limits, or
   --  when its media query list is not Plain_Media.
   procedure Expand
     (Sheet  : String;
      Base   : String;
      Fetch  : not null access function (Reference, Media : String) return String;
      Spent  : in out Budget;
      Result : in out Ada.Strings.Unbounded.Unbounded_String);

   --  Whether a media query list, of an import or a link, may wrap a
   --  sheet: it holds no brace, ";", quote, backslash, comment or url(,
   --  which no query does and which could open or close something
   --  around the sheet.
   function Plain_Media (Media : String) return Boolean;

   --  Ref, written in the sheet Base names, as a reference relative to
   --  what Base is relative to; Ref itself when it is absolute or Base
   --  is "". RFC 3986 resolution, dot segments removed; a relative
   --  result keeps the ".." segments that climb out of Base.
   function Resolve (Base, Ref : String) return String;

end Adi.CSS_Imports;
