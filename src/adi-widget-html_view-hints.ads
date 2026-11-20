--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  Presentational hints: the attributes HTML's rendering section maps
--  to CSS, at author level below every rule of the document's sheets;
--  and what an element's directionality gives it.
private package Adi.Widget.Html_View.Hints is

   --  Whether node E is an element named Tag, without copying its name.
   function Is_Tag (Self : Html_View; E : Natural; Tag : String) return Boolean;

   --  Element's presentational hints; how it aligns its descendants'
   --  boxes, Align_None for as its parent does; and whether it has an
   --  align attribute, which keeps its own box from its ancestors'.
   procedure Presentational_Hints
     (Self      : in out Html_View;
      Element   : Positive;
      Hints     : out Rule_Slots;
      Align     : out Descendant_Align;
      Has_Align : out Boolean);

   --  Hints merged with what HTML's rendering section gives an element
   --  for its directionality: an element with a dir attribute, or a
   --  bdi, its direction and unicode-bidi: isolate; a bdo
   --  isolate-override.
   procedure Direction_Hints
     (Self    : Html_View;
      Element : Positive;
      Tag     : String;
      Hints   : in out Rule_Slots)
     with No_Inline;

   --  The parse root's direction, from html's or body's dir.
   function Root_Direction_Hint (Self : Html_View) return Rule_Slots;

end Adi.Widget.Html_View.Hints;
