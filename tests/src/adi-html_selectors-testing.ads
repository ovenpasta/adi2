--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  Instrumentation the tests need and applications do not.
package Adi.HTML_Selectors.Testing is

   --  Matches, and how many compounds it tried on the way, which a test
   --  bounds to say a match does not backtrack without end.
   function Match_Steps
     (S : Selector; D : Document'Class; E : Positive; Result : out Boolean)
      return Natural;

   --  The scans Memo keeps.
   function Memo_Entries (Memo : Sibling_Memo) return Natural;

end Adi.HTML_Selectors.Testing;
