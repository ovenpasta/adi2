--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  What of a document is selected (Document_State.Selected), and its
--  text as copied, read from the runs the last layout recorded.
private package Adi.Widget.Html_View.Selection is

   --  L comes before R in the document, whose nodes are indexed in order.
   function Precedes (L, R : Text_Position) return Boolean is
     (L.Node < R.Node or else (L.Node = R.Node and then L.Offset < R.Offset));

   --  The place in the document's text nearest X, Y: in the last layout's
   --  nearest line down, then its nearest item across, the nearest edge
   --  between characters or, Under, where the character there starts.
   --  Node 0 without text.
   function Position_At
     (Self : in out Html_View; X, Y : Pixel_Type; Under : Boolean := False) return Text_Position;

   --  Everything between P and the end that stays (Document_State.Anchor)
   --  selected, or, with Restart, nothing, P being that end.
   procedure Move_To (Self : in out Html_View; P : Text_Position; Restart : Boolean := False);

   --  The word at X, Y selected, within its text node (Adi.UTF8.Word_At);
   --  or the block's own text there, up to the blocks beside or in it.
   procedure Select_Word (Self : in out Html_View; X, Y : Pixel_Type);
   procedure Select_Block (Self : in out Html_View; X, Y : Pixel_Type);

   --  The whole document, with what a later layout shows of it.
   procedure Select_All (Doc : in out Document_State);

   --  The selected text the last layout drew, as HTML's innerText puts
   --  it: one space for collapsed white space, a line feed for each br,
   --  preserved newline and row, at least one between blocks and two
   --  around a p, a tab between cells; none at either end.
   function Text (Doc : Document_State) return String;

   --  Adi.Widget.Html_View.Find, on the document's whole Text.
   function Find
     (Self : in out Html_View; Pattern : String; Step : Find_Step) return Boolean;

   --  What is selected of an item drawing Run, its text Length bytes
   --  long: the bytes after From up to To; none when they are equal.
   procedure Selected_Columns
     (Doc      : Document_State;
      Run      : Text_Run;
      Length   : Natural;
      From, To : out Natural)
   with Post => From <= To and then To <= Length;

   --  It, an item drawing Run, from its line's top to its bottom: the
   --  same for all of a line, and the next line's begins where it ends.
   function Line_Band (Run : Text_Run; It : Item) return Rectangle is
     (It.Geometry with delta
        Y      => It.Geometry.Y - Run.Above,
        Height => Pixel_Type'Max (0.0, It.Geometry.Height + Run.Above + Run.Below));

   --  Where in It, a text item, the first Column bytes of its text end:
   --  its right edge for none of a right-to-left one. Measured in the
   --  item's own style.
   function Edge_Of (Self : in out Html_View; It : Item; Column : Natural) return Pixel_Type;

end Adi.Widget.Html_View.Selection;
