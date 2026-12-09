--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Finalization;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded;

with Adi.CSS_Styles;
with Adi.Handle_Store;
with Adi.Widget;

package Adi.CSS_Parser is

   pragma Elaborate_Body;

   type Selector_Kind is (Tag_Selector, Class_Selector, Id_Selector);

   --  Custom properties by name, their values as written.
   package Custom_Property_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Ada.Strings.Unbounded.Unbounded_String,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=",
      "="             => Ada.Strings.Unbounded."=");

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  A document value with its var()s replaced: past it, Substitute_Vars
   --  stops and reports it does not fit.
   Max_Var_Length : constant := 65_536;
   --  Passes that replace var()s brought in by a replacement: what is
   --  left after them stays as written.
   Max_Var_Passes : constant := 10;
   --  Characters of a sheet's text a report quotes: the rest is cut,
   --  shown as "...".
   Max_Report_Quote : constant := 200;
   --  Style rules nested one inside another (CSS Nesting 1), the
   --  outermost counted: a rule deeper is dropped with what it holds.
   Max_Rule_Nesting : constant := 16;
   --  A nested rule's selector list with its parents' written in: past
   --  it, the rule is dropped with what it holds.
   Max_Nested_Selector_Length : constant := 4096;
   --  Selector text the rules nested in one sheet write beyond the
   --  sheet's own, each copy counted: past it, the nested rules left
   --  and the declarations after them are dropped.
   Max_Nesting_Bytes : constant := 16 * 2 ** 20;
   --  Rules a document's sheet (a Rule_Sheet) keeps, one per selector of
   --  a group and a block's !important declarations one of their own:
   --  past it, the rules left are dropped, counted (Dropped_Rules) and,
   --  the first time, reported. A rule held costs about
   --  1.2 KB, its selector parsed and as written with the slots it names,
   --  so some 80 MB at the cap.
   Max_Document_Rules : constant := 65_536;

   --  Text with each var() in it replaced by Values' value for its name,
   --  else by its fallback; one with neither stays as written. A value
   --  that names others is replaced in turn, Max_Var_Passes deep. Fits
   --  False, with "" returned, once the text would pass Max_Var_Length:
   --  the replacing stops there.
   function Substitute_Vars
     (Text   : String;
      Values : Custom_Property_Maps.Map;
      Fits   : out Boolean) return String;

   --  A declaration as written, its !important dropped.
   type Declaration is record
      Name  : Ada.Strings.Unbounded.Unbounded_String;
      Value : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   package Declaration_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Declaration);

   --  Name: Value as a document's rule reads it; a declaration it drops
   --  is no rule. Quirks reads it for a quirks-mode document, as
   --  Load_Rules does.
   function Declaration_Rules
     (Name, Value : String;
      Quirks      : Boolean := False) return Adi.CSS_Styles.Style_Rules;

   --  The same as the slots the parse fills, which a runtime caller
   --  folds without building the record.
   function Declaration_Slots
     (Name, Value : String;
      Quirks      : Boolean := False) return Adi.CSS_Styles.Rule_Slots;

   --  Whether a document's rule keeps Name: Value: a custom property;
   --  a property in the parser's table with a value naming a var()
   --  (read where it applies), or with a value the parser takes, a
   --  CSS-wide keyword included where it does. revert and revert-layer
   --  are not taken. Nothing is reported or counted.
   function Accepts (Name, Value : String) return Boolean;

   --  A CSS <number> (CSS Syntax 3 4.3.12), the whole of S but for
   --  blanks either side: an optional sign, digits with an optional
   --  fraction or a fraction alone, and an optional exponent -- `.5`
   --  and `1e3`, not `5.`, `1_0` or `16#A#`, which Float'Value would
   --  take. A magnitude no Float holds is refused.
   function Parse_Number (S : String; Value : out Float) return Boolean;

   type Stylesheet_Metadata is record
      Has_Root_Style     : Boolean := False;
      Root_Styles        : Adi.Widget.Part_Style_Array :=
        Adi.Widget.Empty_Part_Styles;
      Has_Root_Font_Size : Boolean := False;
      Root_Font_Size     : Adi.CSS_Styles.Length_Value :=
        Adi.CSS_Styles.Default_Font_Size;
   end record;

   type Stylesheet is tagged private;

   procedure Load_File (Sheet   : in out Stylesheet;
                        Path    : String;
                        Success : out Boolean);

   procedure Load_String (Sheet       : in out Stylesheet;
                          CSS_Content : String;
                          Success     : out Boolean);

   --  Release what the sheet holds -- its selectors, its bindings and
   --  around a quarter of a megabyte of metadata -- and stop it being
   --  reached when a widget is destroyed. Every copy of the sheet
   --  answers Is_Valid False from here on, and reads through one answer
   --  as they do for a sheet that holds nothing. Destroying it again, or
   --  destroying a copy, does nothing. Loading into it again builds a
   --  fresh one.
   procedure Destroy (Sheet : in out Stylesheet);

   procedure Reload_If_Changed (Sheet    : in out Stylesheet;
                                Reloaded : out Boolean;
                                Success  : out Boolean);

   function Has (Sheet : Stylesheet;
                 Kind : Selector_Kind;
                 Name : String) return Boolean;

   function Has_Class (Sheet : Stylesheet; Class_Name : String) return Boolean;
   function Has_Id (Sheet : Stylesheet; Id_Name : String) return Boolean;
   function Has_Tag (Sheet : Stylesheet; Tag_Name : String) return Boolean;

   function Styles_For (Sheet : Stylesheet;
                        Kind  : Selector_Kind;
                        Name  : String) return Adi.Widget.Part_Style_Array;

   function Styles_For_Class (Sheet : Stylesheet;
                              Class_Name : String) return Adi.Widget.Part_Style_Array;
   function Styles_For_Id (Sheet : Stylesheet;
                           Id_Name : String) return Adi.Widget.Part_Style_Array;
   function Styles_For_Tag (Sheet : Stylesheet;
                            Tag_Name : String) return Adi.Widget.Part_Style_Array;

   function Styles_For (Sheet : Stylesheet;
                        Class_Name : String) return Adi.Widget.Part_Style_Array;

   function Get_Metadata (Sheet : Stylesheet) return Stylesheet_Metadata;
   function Has_Custom_Property (Sheet : Stylesheet; Name : String) return Boolean;
   function Get_Custom_Property (Sheet : Stylesheet; Name : String) return String;

   procedure Apply_Root_Metadata
     (Sheet : Stylesheet;
      W     : in out Adi.Widget.Widget'Class);
   procedure Bind_Root_Metadata
     (Sheet : in out Stylesheet;
      W     : access Adi.Widget.Widget'Class);
   procedure Bind_Root_Metadata
     (Sheet : in out Stylesheet;
      W     : Adi.Widget.Widget_Handle);

   procedure Apply (Sheet : Stylesheet;
                    Kind  : Selector_Kind;
                    Name  : String;
                    W     : in out Adi.Widget.Widget'Class);

   procedure Apply_Class (Sheet      : Stylesheet;
                          Class_Name : String;
                          W          : in out Adi.Widget.Widget'Class);
   procedure Apply_Id (Sheet   : Stylesheet;
                       Id_Name : String;
                       W       : in out Adi.Widget.Widget'Class);
   procedure Apply_Tag (Sheet   : Stylesheet;
                        Tag_Name : String;
                        W        : in out Adi.Widget.Widget'Class);

   procedure Bind (Sheet : in out Stylesheet;
                   Kind  : Selector_Kind;
                   Name  : String;
                   W     : access Adi.Widget.Widget'Class);

   procedure Bind_Class (Sheet      : in out Stylesheet;
                         Class_Name : String;
                         W          : access Adi.Widget.Widget'Class);
   procedure Bind_Id (Sheet   : in out Stylesheet;
                      Id_Name : String;
                      W       : access Adi.Widget.Widget'Class);
   procedure Bind_Tag (Sheet   : in out Stylesheet;
                       Tag_Name : String;
                       W        : access Adi.Widget.Widget'Class);

   procedure Bind (Sheet : in out Stylesheet;
                   Kind  : Selector_Kind;
                   Name  : String;
                   W     : Adi.Widget.Widget_Handle);
   procedure Bind_Class (Sheet      : in out Stylesheet;
                         Class_Name : String;
                         W          : Adi.Widget.Widget_Handle);
   procedure Bind_Id (Sheet   : in out Stylesheet;
                      Id_Name : String;
                      W       : Adi.Widget.Widget_Handle);
   procedure Bind_Tag (Sheet    : in out Stylesheet;
                       Tag_Name : String;
                       W        : Adi.Widget.Widget_Handle);

   function Get_Last_Error (Sheet : Stylesheet) return String;
   function Get_Source_Path (Sheet : Stylesheet) return String;

   --  True while the sheet holds a loaded stylesheet: from the first
   --  Load until Destroy, for this value and for every copy of it.
   function Is_Valid (Sheet : Stylesheet) return Boolean;

   ---------------------------------------------------------------------------
   --  Rules, without interning
   ---------------------------------------------------------------------------

   --  A caller that cascades a stylesheet itself -- Adi.Widget.Html_View
   --  does, per document element -- reads the rules a selector names and
   --  folds them into rules of its own. It asks for no part and no
   --  state, so it needs nothing a Widget_Style carries, and a
   --  Stylesheet's round trip through Intern_Rules and Intern leaves an
   --  entry in the rule-set store and the style store per distinct rule
   --  block for the life of the process.
   --
   --  A Rule_Sheet answers the same question and interns none of it: it
   --  holds the Style_Rules each selector's main part folds to and
   --  releases them with itself. It is an ordinary object rather than a
   --  handle into a store, so it lives and dies with the variable
   --  holding it. Text a rule names still reaches Intern_Text, which is
   --  where a Style_Rules holds text at all.
   --
   --  Load_Rules shares the whole parse with Load_String -- one
   --  Parse_Rules over the same grammar. What diverges is what the parse
   --  is folded into.
   type Rule_Sheet is tagged limited private;

   --  Report False keeps what the sheet drops out of the log, for CSS
   --  written for browsers rather than for Adi; the counts in Testing
   --  are kept either way.
   --
   --  A Rule_Sheet is a document's: a number other than 0 is a length
   --  in none of its properties, and a negative length is refused where
   --  the property's grammar has none. Quirks reads the sheet of a
   --  quirks-mode document, where a number is a px length in the
   --  properties CSS Values 4 appendix C names.
   procedure Load_Rules (Sheet       : in out Rule_Sheet;
                         CSS_Content : String;
                         Success     : out Boolean;
                         Report      : Boolean := True;
                         Quirks      : Boolean := False);

   function Has (Sheet : Rule_Sheet;
                 Kind  : Selector_Kind;
                 Name  : String) return Boolean;

   --  What the selector's main part carries with no state selector,
   --  which is the whole of what a document cascade reads.
   --  Empty_Style for a selector the sheet does not name.
   function Base_Rules (Sheet : Rule_Sheet;
                        Kind  : Selector_Kind;
                        Name  : String) return Adi.CSS_Styles.Style_Rules;

   --  The :root font size. The block's other declarations are parsed and
   --  dropped: answering them as styles is what would intern them.
   function Has_Root_Font_Size (Sheet : Rule_Sheet) return Boolean;
   function Root_Font_Size (Sheet : Rule_Sheet)
     return Adi.CSS_Styles.Length_Value;

   function Last_Error (Sheet : Rule_Sheet) return String;

   --  The rules the last load left out past Max_Document_Rules; the
   --  first load in the process to leave any out reports it.
   function Dropped_Rules (Sheet : Rule_Sheet) return Natural;

   --  Every rule the sheet was given, one per selector of a group, in
   --  the order written: the selector as written and the rules its block
   --  declares, whatever the selector is. A caller with a selector
   --  grammar of its own matches these; Has and Base_Rules answer only
   --  the selectors this package's grammar holds.
   function Written_Count (Sheet : Rule_Sheet) return Natural;
   function Written_Selector (Sheet : Rule_Sheet; Index : Positive) return String
     with Pre => Index <= Written_Count (Sheet);
   function Written_Rules (Sheet : Rule_Sheet; Index : Positive)
     return Adi.CSS_Styles.Style_Rules
     with Pre => Index <= Written_Count (Sheet);
   --  The same as slots.
   function Written_Slots (Sheet : Rule_Sheet; Index : Positive)
     return Adi.CSS_Styles.Rule_Slots
     with Pre => Index <= Written_Count (Sheet);
   --  Whether the rule holds a block's !important declarations, which
   --  follow the rest of its block as a rule of their own.
   function Written_Important (Sheet : Rule_Sheet; Index : Positive) return Boolean
     with Pre => Index <= Written_Count (Sheet);
   --  The rule's custom properties (--name: value), and, for a rule one
   --  of whose declarations names a var(), every other declaration of it,
   --  as written, in order: the document holding the element a rule
   --  matches resolves them, which a sheet alone cannot.
   --  Only a document's sheet keeps them; :root is one of its rules,
   --  and @property gives initial values (Initial_Values).
   function Written_Customs (Sheet : Rule_Sheet; Index : Positive)
     return Declaration_Vectors.Vector
     with Pre => Index <= Written_Count (Sheet);
   function Written_Pending (Sheet : Rule_Sheet; Index : Positive)
     return Declaration_Vectors.Vector
     with Pre => Index <= Written_Count (Sheet);
   --  The initial values @property rules give custom properties.
   function Initial_Values (Sheet : Rule_Sheet) return Custom_Property_Maps.Map;

private

   --  The CSS with each comment dropped; one left unterminated runs to
   --  the end. A run of comments after a name character and before the
   --  start of a name, an escape or a number leaves a space, so the
   --  tokens either side stay apart, and elsewhere leaves nothing, so a
   --  compound selector such as .a/**/:hover stays one. A unit the
   --  tokenizer reads whole keeps any "/*" inside it: a string, ended by
   --  its quote or a newline (LF, CR or FF), an unquoted url(), or an
   --  escape. Read through Adi.CSS_Parser.Testing.
   function Strip_Comments (Content : String) return String;

   --  What one parsed selector costs to hold; a sheet keeps one per
   --  selector it names. Read through Adi.CSS_Parser.Testing.
   function Selector_Entry_Bytes return Natural;

   --  Bindings a sheet holds, one per widget bound. Read through
   --  Adi.CSS_Parser.Testing: a destroyed widget must take its entry
   --  with it.
   function Binding_Count (Sheet : Stylesheet) return Natural;

   --  Stored keys the binding map has compared against, over every
   --  bind, every prune and every lookup, on every sheet alive in the
   --  process -- one counter for all of them. A bucket's worth per
   --  operation while the lookup is a hash; every binding held were it
   --  ever a scan.
   --
   --  Modular, so instrumentation that runs for the life of the process
   --  wraps rather than raising.
   type Binding_Counter is mod 2 ** 32;
   Probed_Bindings : Binding_Counter := 0;

   --  Declarations dropped for naming a property outside the parser's
   --  table, over every sheet parsed in the process. Each is warned
   --  about as it goes; the count is what a test can hold. Modular for
   --  the reason Probed_Bindings is.
   Unsupported_Declarations : Binding_Counter := 0;

   --  Declarations read (Apply_Declaration), for tests to bound the work
   --  a sheet takes; counted in a development build only.
   Declarations_Read : Binding_Counter := 0;

   --  Selectors passed over, on the same terms. One of these costs the
   --  whole rule block behind it, where a dropped declaration costs
   --  just itself.
   Unsupported_Selectors : Binding_Counter := 0;

   --  Declarations whose property is one the parser carries and whose
   --  value is one that property can hold none of. Counted apart from
   --  the two above: what a sheet gets wrong here is the value, where
   --  there it is the name.
   Invalid_Declarations : Binding_Counter := 0;

   --  Reports a parse made, logged or not: the three counts above and
   --  those that drop nothing, such as an ignored !important. On the
   --  same terms.
   Reports_Made : Binding_Counter := 0;

   --  Impls allocated and not yet destroyed, over all sheets.
   function Live_Impl_Count return Natural;

   --  Rule sheets holding rules and not yet finalized, over all of
   --  them. Read through Adi.CSS_Parser.Testing: a Rule_Sheet released
   --  with the scope or the widget that held it leaves none.
   function Live_Rule_Sheets return Natural;

   --  The selectors a sheet names, and the scan the selector index
   --  replaced -- the answer Styles_For must agree with. Read through
   --  Adi.CSS_Parser.Testing.
   function Selector_Count (Sheet : Stylesheet) return Natural;
   function Selector_Kind_At (Sheet : Stylesheet;
                              Index : Positive) return Selector_Kind;
   function Selector_Name_At (Sheet : Stylesheet;
                              Index : Positive) return String;
   function Styles_For_Scanned
     (Sheet : Stylesheet;
      Kind  : Selector_Kind;
      Name  : String) return Adi.Widget.Part_Style_Array;

   --  The store owns what a sheet holds, and a Stylesheet is a
   --  generational handle into it. Copying one copies the handle: every
   --  copy answers Is_Valid False once any of them is destroyed, and a
   --  second Destroy does nothing.
   type Sheet_Impl_Base is abstract tagged limited null record;
   type Sheet_Impl_Access is access all Sheet_Impl_Base'Class;

   package Sheet_Stores is new Adi.Handle_Store
     (Sheet_Impl_Base, Sheet_Impl_Access);

   type Stylesheet is tagged record
      Id : Sheet_Stores.Object_Id := Sheet_Stores.Null_Id;
   end record;

   --  Completed in the body, so the containers a Rule_Sheet holds stay
   --  out of this spec.
   type Rule_Sheet_Data;
   type Rule_Sheet_Data_Ptr is access Rule_Sheet_Data;

   type Rule_Sheet is limited new Ada.Finalization.Limited_Controlled with
   record
      Data : Rule_Sheet_Data_Ptr := null;
   end record;

   overriding procedure Finalize (Sheet : in out Rule_Sheet);

end Adi.CSS_Parser;
