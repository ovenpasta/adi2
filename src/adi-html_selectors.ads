--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Containers.Hashed_Maps;
private with Ada.Containers.Vectors;
private with Ada.Strings.Unbounded;
private with Interfaces;

--  CSS selectors over a document tree, for a caller that cascades a
--  document itself.
--
--  A selector is compounds joined by combinators: descendant (space),
--  child (>), next sibling (+) and later sibling (~). A compound is a
--  type selector or *, then any of .class, #id, [attr], [attr=value] (and
--  ~=, |=, ^=, $= and *= in place of =) and
--  the pseudo-classes :hover, :active, :link, :visited, :first-child,
--  :last-child, :only-child, :first-of-type, :last-of-type,
--  :only-of-type, :nth-child(), :nth-last-child(), :nth-of-type(),
--  :nth-last-of-type() (An+B, odd, even), :root, :empty, :disabled,
--  :enabled, :checked, :dir(ltr) and :dir(rtl) (another argument
--  matches nothing), :focus, :focus-visible and :focus-within; :target,
--  :indeterminate, :placeholder-shown and :popover-open, which no
--  element of a document is in; :is(), :where() and :not(); and :has(),
--  of relative selectors (> img, + p, ~ li, or a descendant), none of
--  them holding another :has(). Names match
--  case-insensitively, CSS escapes decoded. A selector may end in
--  ::before or ::after (or :before, :after): it then matches the element
--  the pseudo-element is of, and says which. Any other pseudo-element or
--  pseudo-class makes the selector one that matches nothing; :is() and
--  :where() pass over a selector of theirs outside the grammar.
--
--  Matching takes time polynomial in the selector and the document: a
--  compound that failed at an element is not tried there again within
--  one match. Across the matches of a document, a Sibling_Memo keeps,
--  for each compound a later-sibling combinator (~) follows and each
--  parent, how far its children have been tried and the first that
--  matched: until the memo empties at Max_Sibling_Memo, the matches of
--  a selector over all of a parent's children try each child once for
--  each such compound, in whatever order the children are matched. Each
--  emptying starts the scans again from a parent's first child, so
--  thousands of rules with ~ over many parents cost more, which the
--  caller's Limit bounds. Inside a :has() argument, whose outcome depends
--  on the element :has() is tried at, the memo is not used: a ~ there
--  tries the siblings again for each element, in time quadratic in them,
--  which the caller's Limit bounds.
package Adi.HTML_Selectors is

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  A selector's text, and how deep :is(), :where(), :not() and :has()
   --  nest: past either, the selector is outside the grammar.
   Max_Selector_Length : constant := 4096;
   Max_Nesting         : constant := 16;
   --  Compounds a match tries before it remembers failures.
   Remember_After : constant := 64;
   --  Failures one match remembers: once it has remembered that many,
   --  the match gives up and the selector does not match.
   Max_Failures : constant := 2 ** 20;
   --  Scans one Sibling_Memo keeps: at it, the memo is emptied and fills
   --  again.
   Max_Sibling_Memo : constant := 2 ** 18;

   type Selector is private;

   --  False, with Result matching nothing, for text outside the grammar.
   function Parse (Text : String; Result : out Selector) return Boolean;

   --  CSS specificity: ids, then classes, attributes and pseudo-classes,
   --  then types.
   type Specificity is record
      Ids, Classes, Types : Natural := 0;
   end record;

   function "<" (L, R : Specificity) return Boolean;

   function Specificity_Of (S : Selector) return Specificity;

   type Pseudo_Element is (No_Pseudo, Before, After);

   --  The pseudo-element the selector ends in.
   function Pseudo_Of (S : Selector) return Pseudo_Element;

   --  The type and id the last compound requires, lower case, or "" for
   --  any: an element without them cannot match.
   function Subject_Tag (S : Selector) return String;
   function Subject_Id (S : Selector) return String;
   --  A class the last compound requires, lower case, or "".
   function Subject_Class (S : Selector) return String;
   --  An attribute the last compound requires present, lower case, or "".
   function Subject_Attribute (S : Selector) return String;

   --  The tags, ids and classes an ancestor of the subject must carry
   --  for the selector to match it: those of each compound joined to the
   --  next by a descendant or child combinator, lower case. A matcher
   --  passes over a selector one of whose names no ancestor has.
   type Name_Kind is (Tag_Name, Id_Name, Class_Name);

   procedure Each_Ancestor_Name
     (S       : Selector;
      Process : not null access procedure (Kind : Name_Kind; Name : String));

   --  What :hover, :active, :focus, :focus-visible and :focus-within
   --  ask of an element.
   type Dynamic_State is
     (Hovered, Activated, Focused, Focused_Visibly, Focused_Within);

   --  Whether any compound names State's pseudo-class, so a change in
   --  which element is in it can change what the selector matches.
   function Is_Dynamic (S : Selector; State : Dynamic_State) return Boolean;

   --  A document as the matcher reads it. Elements are positive indices,
   --  0 is none. Names come back as written; the matcher folds case.
   type Document is abstract tagged limited null record;

   function Tag_Of (D : Document; E : Positive) return String is abstract;
   function Id_Of (D : Document; E : Positive) return String is abstract;
   function Has_Class
     (D : Document; E : Positive; Name : String) return Boolean is abstract;
   --  The attribute's value, with Found False when E has none.
   function Attribute_Of
     (D : Document; E : Positive; Name : String; Found : out Boolean)
      return String is abstract;
   function Parent_Of (D : Document; E : Positive) return Natural is abstract;
   --  The element siblings either side, skipping text.
   function Previous_Sibling_Of (D : Document; E : Positive) return Natural is abstract;
   function Next_Sibling_Of (D : Document; E : Positive) return Natural is abstract;
   --  The first element child, skipping text.
   function First_Child_Of (D : Document; E : Positive) return Natural is abstract;
   function In_State
     (D : Document; E : Positive; State : Dynamic_State) return Boolean is abstract;
   --  E holds no node at all.
   function Has_No_Children (D : Document; E : Positive) return Boolean is abstract;
   --  E's directionality is right-to-left, which :dir(rtl) matches and
   --  :dir(ltr) does not.
   function Is_Right_To_Left (D : Document; E : Positive) return Boolean is abstract;

   --  E's place among its parent's element children, 1 for the first:
   --  counted from the last when From_End, and among those of E's type
   --  alone, case-insensitively, when Of_Type. What :nth-child() and
   --  its kin, :first-of-type, :last-of-type and :only-of-type read.
   --  This one walks E's siblings, so matching them on every child of a
   --  parent takes time quadratic in its children; a document that
   --  keeps its elements' places answers from them instead.
   function Sibling_Position
     (D : Document; E : Positive; From_End, Of_Type : Boolean) return Positive;

   function Matches
     (S : Selector; D : Document'Class; E : Positive) return Boolean;

   --  An attribute test counts one step more for each Step_Bytes
   --  characters of the value it reads.
   Step_Bytes : constant := 64;

   --  Matches, giving up once it has taken Limit steps, which then
   --  answers no match. Steps is the steps it took: one for each
   --  compound tried, each class and attribute it tests, and each
   --  Step_Bytes characters of an attribute's value; at most Limit but
   --  for the last compound's tests. It is the work a caller counts
   --  against a budget of its own.
   function Matches
     (S     : Selector;
      D     : Document'Class;
      E     : Positive;
      Limit : Natural;
      Steps : out Natural) return Boolean;

   --  What the matches of a document's selectors found following ~: for
   --  a selector, by the number its caller gives it (Owner), a compound a
   --  ~ follows and a parent, how far its children have been tried
   --  against that compound and those before it, and the first that
   --  matched. It holds while the document and every state its selectors
   --  read (pointer states, attributes, the tree) stay as they were: the
   --  caller clears it when any changes, and between documents. Children
   --  are placed by Sibling_Position, which a document answers in
   --  constant time for the memo to keep matching linear.
   type Sibling_Memo is limited private;

   procedure Clear (Memo : in out Sibling_Memo);

   --  Matches with Limit, Owner's scans kept in Memo and read from it.
   --  Gave_Up: it took Limit steps, or remembered Max_Failures failures,
   --  and answers no match for want of them; Memo keeps nothing it found
   --  after.
   function Matches
     (S       : Selector;
      D       : Document'Class;
      E       : Positive;
      Limit   : Natural;
      Owner   : Positive;
      Memo    : in out Sibling_Memo;
      Steps   : out Natural;
      Gave_Up : out Boolean) return Boolean;

private

   use Ada.Strings.Unbounded;

   type Combinator is (None, Descendant, Child, Next_Sibling, Later_Sibling);

   --  Never: a state a document never shows (:target, ...).
   type Pseudo_Class is
     (Hover, Active, Focus, Focus_Visible, Focus_Within,
      Link, Visited, First_Child, Last_Child, Never,
      Disabled, Enabled, Checked, Root, Empty,
      First_Of_Type, Last_Of_Type, Only_Child, Only_Of_Type,
      Dir_LTR, Dir_RTL);
   type Pseudo_Set is array (Pseudo_Class) of Boolean;

   --  [a=v], [a~=v] (a word of the value), [a|=v] (v or v-...), [a^=v],
   --  [a$=v] and [a*=v].
   type Attribute_Operator is (Equals, Word, Dash, Prefix, Suffix, Contains);

   type Attribute_Test is record
      Name      : Unbounded_String;
      Has_Value : Boolean := False;
      Operator  : Attribute_Operator := Equals;
      Value     : Unbounded_String;
   end record;

   package Name_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Unbounded_String);
   package Attribute_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Attribute_Test);

   --  :is(), :where(), :not() and :has(), each its selectors as a run of
   --  Alts. A :has() selector's first compound is joined to the element
   --  :has() is on by the combinator it starts with, Descendant if none.
   type Function_Kind is (Is_Any, Where_Any, Not_Any, Has_Any);

   type Selector_Function is record
      Kind                : Function_Kind := Is_Any;
      First_Alt, Last_Alt : Natural := 0;
   end record;

   package Function_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Selector_Function);

   --  :nth-child(An+B) and its kin: positions counted from the first or
   --  the last sibling, among all of them or those of the same type.
   type Nth_Test is record
      From_End : Boolean := False;
      Of_Type  : Boolean := False;
      A, B     : Integer := 0;
   end record;

   package Nth_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Nth_Test);

   --  One compound, and how it joins the compound written before it.
   type Compound is record
      Joined_By  : Combinator := None;
      Tag        : Unbounded_String;  --  "" for any
      Id         : Unbounded_String;  --  "" for none
      Classes    : Name_Vectors.Vector;
      Attributes : Attribute_Vectors.Vector;
      Pseudos    : Pseudo_Set := [others => False];
      Functions  : Function_Vectors.Vector;
      Nths       : Nth_Vectors.Vector;
   end record;

   package Compound_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Compound);

   --  A sequence of compounds, as indices into Parts.
   type Compound_Range is record
      First, Last : Natural := 0;
   end record;

   package Range_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Compound_Range);

   --  Every compound the selector holds, those of the selectors in its
   --  functions too, each sequence in one run, left to right; Top is the
   --  selector's own, Alts those its functions hold.
   type Selector is record
      Parts : Compound_Vectors.Vector;
      Top   : Compound_Range;
      Alts  : Range_Vectors.Vector;
      Valid : Boolean := False;
      Element : Pseudo_Element := No_Pseudo;
   end record;

   function Hash (Key : Interfaces.Unsigned_64) return Ada.Containers.Hash_Type;

   --  A parent's children tried, in order from its first, against a
   --  compound and those before it: up to the one at Tried_Place (Tried,
   --  0 for none yet), none matching before the one at Found_Place (0
   --  while none has matched).
   type Sibling_Scan is record
      Tried       : Natural := 0;
      Tried_Place : Natural := 0;
      Found_Place : Natural := 0;
   end record;

   --  By an owner's number, a compound's and a parent's, packed.
   package Sibling_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type        => Interfaces.Unsigned_64,
      Element_Type    => Sibling_Scan,
      Hash            => Hash,
      Equivalent_Keys => Interfaces."=");

   type Sibling_Memo is limited record
      Map : Sibling_Maps.Map;
   end record;

   --  Matches, and the compounds it tried on the way; read through
   --  Adi.HTML_Selectors.Testing.
   function Matches_Counted
     (S : Selector; D : Document'Class; E : Positive; Steps : out Natural)
      return Boolean;

end Adi.HTML_Selectors;
