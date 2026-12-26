--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Adi.HTML_Selectors;

--  Each element's cascade: user-agent defaults, the sheet's rules matched
--  through Adi.HTML_Selectors, presentational hints and the style
--  attribute, kept per element while the pointer state it read holds;
--  resolved styles; the ::before and ::after nodes made from them.
private package Adi.Widget.Html_View.Cascade is

   --  The rules a tag starts from before any sheet; a table's in a
   --  quirks-mode document when Quirks.
   function Tag_Default_Slots (Tag : String; Quirks : Boolean := False) return Rule_Slots;

   function Ancestor_Key
     (Kind : Adi.HTML_Selectors.Name_Kind; Name : String) return Ada.Containers.Hash_Type;

   --  Key's two bits added to S.
   procedure Mark (S : in out Name_Signature; Key : Ada.Containers.Hash_Type);

   --  The rules of Index matching element E, by specificity and then by
   --  the order written, normal and !important alike: each element is
   --  searched once, and its rules then taken in two parts.
   function Matching_Rules
     (Self  : Html_View;
      E     : Positive;
      Index : Rule_Index) return Rule_Index_Vectors.Vector;

   --  An element's rules: its tag's defaults, then presentational
   --  attributes, then the sheet in cascade order, then its style
   --  attribute.
   procedure Ensure_Cascade (Self : in out Html_View; Element : Positive);

   --  The pointer is over the view, for :hover: while it selects, as when
   --  it started to.
   function Pointer_Inside (Self : Html_View) return Boolean is
     (if Self.Doc.Gesture = Drag_Selecting then Self.Doc.Cascade_Inside
      else Get_States (Self) (State_Hovered));

   --  Every cascade dropped when the pointer has moved and the sheet
   --  selects on it: what the pointer is over is part of the cascade
   --  only for a sheet that does.
   procedure Follow_Pointer (Self : in out Html_View);

   --  Every element's cascade dropped, and what was made from them: the
   --  generated nodes, the custom-property sets, the svgs' drawings.
   procedure Drop_Cascades (Self : in out Html_View);

   --  Element, an SVG element inside an outermost svg, whose parent's
   --  custom properties are set Parent_Customs: its rules, made for
   --  drawing the svg and not kept, and its custom-property set. The
   --  document's rules apply to it, and its presentation attributes
   --  below them; the default sheet and HTML's presentational hints do
   --  not.
   --  Parent_Opacity and Parent_Display are the parent's computed values,
   --  which a presentation attribute inherit takes.
   procedure SVG_Content_Cascade
     (Self           : in out Html_View;
      Element        : Positive;
      Parent_Customs : Natural;
      Parent_Opacity : Opacity_Value;
      Parent_Display : Display_Value;
      Rules          : out Rule_Slots;
      Customs        : out Natural)
   with No_Inline;

   function Element_Cascade_Rules
     (Self    : in out Html_View;
      Element : Positive) return Rule_Slots;

   --  The html element's font-size by its rules and style attribute,
   --  which rem is of; the initial one without a document. Kept by no
   --  cascade, so a sheet's load may ask it.
   function Root_Font_Size (Self : in out Html_View) return Length_Value;

   --  What Element's cascade, computed, holds under P.
   function Cascaded
     (Self : Html_View; Element : Positive; P : CSS_Property) return Slot_State;
   function Cascaded_Value
     (Self : Html_View; Element : Positive; P : CSS_Property) return Value_Ref;

   --  Element's opacity and display as its cascade, computed, gives
   --  them: the initial value where it names none.
   function Cascaded_Opacity (Self : Html_View; Element : Positive) return Opacity_Value;
   function Cascaded_Display (Self : Html_View; Element : Positive) return Display_Value;

   --  How Element's ancestors align its box.
   function Aligned_By
     (Self    : in out Html_View;
      Element : Positive) return Descendant_Align;

   --  An element's style from its rules and its parent's: the
   --  properties Document_Inherited_Properties names take the parent's
   --  where no rule names them. currentcolor in a colour property other
   --  than color stays the keyword, so a child inheriting it takes the
   --  keyword (CSS Color 4 §6.4); color never holds it.
   function Resolve_Element_Style
     (Rules      : Rule_Slots;
      Parent     : Resolved_Style;
      Has_Parent : Boolean) return Resolved_Style;

   --  The same from Element's cascade, computed, read in place.
   function Resolve_Element_Style
     (Self       : Html_View;
      Element    : Positive;
      Parent     : Resolved_Style;
      Has_Parent : Boolean) return Resolved_Style;

   --  C, or Color where C is currentcolor: its used value.
   function Used_Color (C, Color : Color_Value) return Color_Value;

   --  Style interned with currentcolor at its used value, as
   --  Use_Current_Color takes it: how an item's style is interned.
   function Intern_Used (Style : Resolved_Style) return Resolved_Handle
     with No_Inline;

   --  What an element draws nothing of: hidden, collapsed, or fully
   --  transparent. It is still laid out.
   function Is_Unseen (Style : Resolved_Style) return Boolean
     with Inline;

   --  The nodes the last layout made for ::before and ::after, dropped:
   --  each layout makes its own from the cascade it reads.
   procedure Drop_Generated (Self : in out Html_View);

   --  Element Index as layout reads it: of a closed details element, the
   --  summary it shows alone; its ::before first among its children and
   --  its ::after last, made the first time it is asked for where their
   --  content is text.
   function With_Generated (Self : in out Html_View; Index : Positive) return Node;

   --  An element's children as With_Generated gives them, read in place
   --  rather than copied: its own, or a closed details element's summary,
   --  none for an svg; with its ::before first and its ::after last.
   type Kid_List is record
      Element       : Natural := 0;
      Before, After : Natural := 0;
      Closed        : Boolean := False;
      Summary       : Natural := 0;
      Own           : Natural := 0;
   end record;

   --  Makes Index's ::before and ::after as With_Generated does.
   function Kids_Of (Self : in out Html_View; Index : Positive) return Kid_List;

   function Kid_Count (L : Kid_List) return Natural;

   --  The K-th of L, K in 1 .. Kid_Count (L); 0 for a child removed.
   function Kid (Self : Html_View; L : Kid_List; K : Positive) return Natural;

   --  Node Index copied as layout reads it: an svg without its children,
   --  its image's content, which layout never reads.
   procedure Copy_Node (Self : Html_View; Index : Positive; N : out Node)
   with No_Inline;

end Adi.Widget.Html_View.Cascade;
