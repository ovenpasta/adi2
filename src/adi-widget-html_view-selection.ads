--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  What of a document is selected (Document_State.Selected), and its
--  text as copied, read from the runs the last layout recorded.
private package Adi.Widget.Html_View.Selection is

   --  L comes before R in the document, whose nodes are indexed in order.
   function Precedes (L, R : Text_Position) return Boolean is
     (L.Node < R.Node or else (L.Node = R.Node and then L.Offset < R.Offset));

   --  The whole document, with what a later layout shows of it.
   procedure Select_All (Doc : in out Document_State);

   --  The selected text the last layout drew, as HTML's innerText puts
   --  it: one space for collapsed white space, a line feed for each br,
   --  preserved newline and row, at least one between blocks and two
   --  around a p, a tab between cells; none at either end.
   function Text (Doc : Document_State) return String;

end Adi.Widget.Html_View.Selection;
