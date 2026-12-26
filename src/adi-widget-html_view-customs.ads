--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Parser;
with Adi.HTML_Selectors;

--  Custom properties: each element's set, its parent's with its own
--  declarations settled over it, within the view's custom-property
--  limits; and sheet rules merged with their var() declarations settled.
private package Adi.Widget.Html_View.Customs is

   --  The custom properties of set Id.
   --  No set but the initial one, which is set 1 and what 0 names.
   procedure Reset_Custom_Sets (Self : in out Html_View);

   --  Set Id, read in place: a set can hold thousands of properties.
   function Values_Ref (Self : aliased Html_View; Id : Natural)
     return Custom_Set_Vectors.Constant_Reference_Type;

   --  Which sheets' rules: all, the default sheet's, or the document's.
   type Rule_Origin is (Any_Origin, Default_Origin, Document_Origin);

   --  Hits' rules for Pseudo, normal or !important, merged into Into in
   --  order, each rule's declarations naming a var() settled from Values
   --  after the rest of it. Origin comes before specificity, as in CSS:
   --  of all of them, the default sheet's normal rules give way to the
   --  document's, and the document's !important ones to the default
   --  sheet's. A property a declaration has take the parent's value
   --  goes out of Into, and out of the rules Beneath that Into is to be
   --  merged over: it inherits as one no rule names.
   procedure Merge_Matched
     (Self      : in out Html_View;
      Into      : in out Rule_Slots;
      Hits      : Rule_Index_Vectors.Vector;
      Important : Boolean;
      Values    : Adi.CSS_Parser.Custom_Property_Maps.Map;
      Pseudo    : Adi.HTML_Selectors.Pseudo_Element := Adi.HTML_Selectors.No_Pseudo;
      Origin    : Rule_Origin := Any_Origin;
      Beneath   : access Rule_Slots := null);

   --  Declarations naming a var(), settled from Values and merged into
   --  Into, Beneath as for Merge_Matched.
   procedure Merge_Settled
     (Self    : in out Html_View;
      Into    : in out Rule_Slots;
      Pending : Adi.CSS_Parser.Declaration_Vectors.Vector;
      Values  : Adi.CSS_Parser.Custom_Property_Maps.Map;
      Beneath : access Rule_Slots := null);

   --  Customs_Of, answering Parent without building anything for an
   --  element that declares no custom property, and for one whose own
   --  come from its rules alone the set made before from the same
   --  parent's set and rules: sets are not changed once made.
   function Custom_Set_Of
     (Self   : in out Html_View;
      Parent : Natural;
      Hits   : Rule_Index_Vectors.Vector;
      Inline : Inline_Style_Cache_Entry;
      Pseudo : Adi.HTML_Selectors.Pseudo_Element := Adi.HTML_Selectors.No_Pseudo)
      return Natural;

end Adi.Widget.Html_View.Customs;
