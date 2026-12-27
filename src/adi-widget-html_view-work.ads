--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  The document's work meter. Each pass over the document (reading it,
--  laying it out) starts it at zero; the parser, the cascades and layout
--  charge it in units of their own, each phase's weighed by what one
--  costs, so that a unit of work takes about as long whoever does it.
--  Past the document's budget (Min_Document_Work, Document_Work_Factor)
--  a charge raises Work_Exhausted. Drawing is not charged.
--
--  A phase's units:
--  - Parse_Phase: an entry read finding what a tag closes: a look-up,
--    filing or removal by name among the elements left unopened, each
--    name it compares, and each slot probed in the table of the names
--    open.
--  - Node_Phase: a node the parse makes.
--  - Cascade_Phase: a rule a bucket offers an element, one; a step the
--    matcher takes (Adi.HTML_Selectors.Matches) and a class or
--    attribute an element's index takes in, Compound_Units, an
--    attribute value or class list read as written Compound_Units more
--    for each Adi.HTML_Selectors.Step_Bytes of it; a rule that matches,
--    Matched_Rule_Units more, for sorting and merging it; a class an
--    element's names carry for those below it, one.
--  - Layout_Phase: a node laid out, one, a text node one more for each
--    Text_Bytes_Per_Unit of its text (and so an alt text), those laid
--    out to measure content among them; a measurement standing for
--    laying an item out, one; a table row read, a border line drawn,
--    one, and one for each cell or segment; a grid's axis sized, one,
--    and one for each Tracks_Per_Unit tracks it has and items cover;
--    one for each Steps_Per_Unit steps Adi.Grid_Placement takes.
--  - Run_Phase: a run preserved text, or a word cut (overflow-wrap),
--    makes on a line, those laid out to measure content among them.
--  - Float_Phase: a step a float query takes (Adi.HTML_Floats).
private package Adi.Widget.Html_View.Work is

   Compound_Units      : constant := 4;
   Matched_Rule_Units  : constant := 16;
   Text_Bytes_Per_Unit : constant := 64;
   Tracks_Per_Unit     : constant := 16;
   Steps_Per_Unit      : constant := 256;

   --  What one unit of Phase weighs in the meter.
   function Weight (Phase : Work_Phase) return Long_Long_Integer
     with Inline;

   --  The budget of a document of Size: Min_Document_Work, or
   --  Document_Work_Factor times Size.
   function Size_Budget (Size : Long_Long_Integer) return Long_Long_Integer;

   --  A pass reading the document begins: the meter at zero, the budget,
   --  until Fix_Budget, that of the nodes the parse has made so far.
   procedure Start_Load (Self : in out Html_View);

   --  The parse has read the tree, and the sheets' text, Sheet_Bytes
   --  with the default sheet's, is known: the document's size and budget
   --  fixed, for this pass and every later one.
   procedure Fix_Budget (Self : in out Html_View; Sheet_Bytes : Natural);

   --  A pass laying the document out begins: the meter at zero.
   procedure Start_Layout (Self : in out Html_View);

   --  The pass ends, done or failed: its work recorded in the view's
   --  statistics (Load_Work, Layout_Work).
   procedure End_Load (Self : in out Html_View);
   procedure End_Layout (Self : in out Html_View);

   --  Units of Phase charged to the pass under way: past the budget,
   --  Work_Exhausted.
   procedure Charge
     (Doc   : not null Document_Access;
      Phase : Work_Phase;
      Units : Natural)
     with Inline;
   procedure Charge_Long
     (Doc   : not null Document_Access;
      Phase : Work_Phase;
      Units : Long_Long_Integer)
     with Inline;

   --  Work_Exhausted, for a pass whose work cannot go on: a selector
   --  match that gave up, at the steps the budget left it or past
   --  Adi.HTML_Selectors.Max_Failures.
   procedure Exhaust (Doc : not null Document_Access)
     with No_Return;

   --  How many steps of Per_Step units of Phase the pass may still
   --  charge before it is past the budget, one more: a charge of that
   --  many raises. At most Natural'Last.
   function Steps_Left
     (Doc      : not null Document_Access;
      Phase    : Work_Phase;
      Per_Step : Positive) return Natural
     with Inline;

end Adi.Widget.Html_View.Work;
