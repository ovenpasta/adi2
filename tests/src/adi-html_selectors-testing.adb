--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.HTML_Selectors.Testing is

   function Match_Steps
     (S : Selector; D : Document'Class; E : Positive; Result : out Boolean)
      return Natural
   is
      Steps : Natural;
   begin
      Result := Matches_Counted (S, D, E, Steps);
      return Steps;
   end Match_Steps;

   function Memo_Entries (Memo : Sibling_Memo) return Natural is (Natural (Memo.Map.Length));

end Adi.HTML_Selectors.Testing;
