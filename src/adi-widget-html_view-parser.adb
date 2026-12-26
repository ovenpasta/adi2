--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Indefinite_Hashed_Sets;
with Ada.Containers.Indefinite_Ordered_Maps;
with Ada.Finalization;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings.Maps.Constants;
with Ada.Unchecked_Deallocation;
with Adi.CSS_Imports;
with Adi.Log;
with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Sheets;      use Adi.Widget.Html_View.Sheets;
with Adi.Widget.Html_View.Work;
with Adi.Value_Arenas;

with Adi.Build_Profile;

package body Adi.Widget.Html_View.Parser is

   package Fix renames Ada.Strings.Fixed;

   --  Where an end tag's text Pattern (lower case) starts in Source,
   --  searching from From, in any case; 0 for none.
   function Index_Folded (Source, Pattern : String; From : Positive) return Natural is
     (Fix.Index (Source, Pattern, From, Mapping => Ada.Strings.Maps.Constants.Lower_Case_Map));

   package Name_Sets is new Ada.Containers.Indefinite_Hashed_Sets
     (Element_Type        => String,
      Hash                => Ada.Strings.Hash,
      Equivalent_Elements => "=");

   --  The names Name_Less compared since Names_Compared was cleared. An
   --  operation on Unopened_Maps runs no code of the application's, only
   --  Name_Less, so another parse (a resource callback setting a view's
   --  document) starts only between operations; a parser clears the
   --  count before each operation and reads it after.
   Names_Compared : Natural := 0;

   --  Whether Left sorts before Right, two names compared among the
   --  elements left unopened: counted.
   function Name_Less (Left, Right : String) return Boolean is
   begin
      if Names_Compared < Natural'Last then
         Names_Compared := Names_Compared + 1;
      end if;
      return Left < Right;
   end Name_Less;

   --  The elements a parser leaves unopened past Max_Depth, HTML or SVG,
   --  filed by name, in ASCII lower case: the place of the innermost of
   --  that name. A red-black tree ordered by name, so a look-up, an
   --  insertion or a removal compares at most 2 log2 (N + 1) + 1 of the
   --  N names filed, however they hash, each comparison reading at most
   --  the shorter name. A name leaves when its last element left
   --  unopened closes.
   package Unopened_Maps is new Ada.Containers.Indefinite_Ordered_Maps
     (Key_Type => String, Element_Type => Positive, "<" => Name_Less);

   --  What a self-closed outermost <svg/> draws from.
   Empty_SVG : constant String := "<svg xmlns=""http://www.w3.org/2000/svg""></svg>";

   --  An SVG element HTML's parser reads the content of as HTML.
   function Is_Integration_Point (Name : String) return Boolean is
     (Name = "foreignObject" or else Name = "desc" or else Name = "title");
   function Is_Integration_Point (Name : Unbounded_String) return Boolean is
     (Name = "foreignObject" or else Name = "desc" or else Name = "title");

   --  What an element left unopened is.
   Unopened_HTML        : constant := 0;
   Unopened_SVG_Element : constant := 1;
   Unopened_Integration : constant := 2;

   --  Slots of the parser's table of the names of the elements open: a
   --  power of two at least four times the names open at once, at most
   --  Max_Depth + 1, so the table stays at most a quarter full.
   Open_Name_Slots : constant := 2048;
   pragma Compile_Time_Error
     (Open_Name_Slots < 4 * (Max_Depth + 1), "Open_Name_Slots below four times Max_Depth + 1");

   --  Ada.Strings.Hash of Name, of a name past 16 characters its first
   --  and last eight with its length, the bits mixed so that the low
   --  ones, which pick a slot, depend on all of them. A probe passes at
   --  most the names open, however they hash.
   function Mixed_Hash (Name : String) return Ada.Containers.Hash_Type is
      use type Ada.Containers.Hash_Type;
      Ends : String (1 .. 16);
      H    : Ada.Containers.Hash_Type;
   begin
      if Name'Length <= 16 then
         H := Ada.Strings.Hash (Name);
      else
         Ends (1 .. 8) := Name (Name'First .. Name'First + 7);
         Ends (9 .. 16) := Name (Name'Last - 7 .. Name'Last);
         H := Ada.Strings.Hash (Ends) + Ada.Containers.Hash_Type'Mod (Name'Length) * 16#9E37_79B9#;
      end if;
      H := (H xor H / 2 ** 16) * 16#45D9_F3B#;
      H := (H xor H / 2 ** 16) * 16#45D9_F3B#;
      return H xor H / 2 ** 16;
   end Mixed_Hash;

   --  The elements open at once: html, and Max_Depth inside it.
   Max_Open : constant := Max_Depth + 1;
   type Open_Array is array (1 .. Max_Open) of Natural;
   type Open_Bits is array (1 .. Max_Open) of Boolean;
   type Slot_Array is array (1 .. Open_Name_Slots) of Natural;

   --  The parser's elements open, filed by name. The names of the
   --  elements open each have an id while an element of that name is
   --  open, at most Max_Open: Slots, hashed by name (linear probing, 0
   --  for a free slot), hold the ids; by id, the slot its hash picks and
   --  the slot it is in, the places of the innermost HTML and SVG
   --  elements of that name, 0 for none, whose tag names it, and whether
   --  its SVG elements' tag differs from the name in case (SVG's
   --  camel-case names). A name leaves when its last element closes; its
   --  id waits in Free. By place
   --  on the stack, the element's name id and the place of the next
   --  element below it of the same name and namespace; and the places of
   --  the HTML elements, of the SVG elements and of the integration
   --  points, innermost last.
   type Open_Table is record
      Slots              : Slot_Array := [others => 0];
      Home, Slot_Of      : Open_Array := [others => 0];
      Innermost_HTML     : Open_Array := [others => 0];
      Innermost_SVG      : Open_Array := [others => 0];
      Folded             : Open_Bits := [others => False];
      Ids                : Natural := 0;
      Free               : Open_Array := [others => 0];
      Free_Count         : Natural := 0;
      Place_Name         : Open_Array := [others => 0];
      Below_Same         : Open_Array := [others => 0];
      HTML_At, SVG_At    : Open_Array := [others => 0];
      Integration_At     : Open_Array := [others => 0];
      HTML_Count         : Natural := 0;
      SVG_Count          : Natural := 0;
      Integration_Count  : Natural := 0;
   end record;

   type Open_Table_Access is access Open_Table;

   procedure Free is new Ada.Unchecked_Deallocation (Open_Table, Open_Table_Access);

   --  An Open_Table on the heap, as long as the holder.
   type Open_Table_Holder is new Ada.Finalization.Limited_Controlled with record
      Table : Open_Table_Access := new Open_Table;
   end record;

   overriding procedure Finalize (H : in out Open_Table_Holder);

   overriding procedure Finalize (H : in out Open_Table_Holder) is
   begin
      Free (H.Table);
   end Finalize;

   --  The open elements a start tag Name closes when in scope (li the
   --  open li, a cell the open cell, ...): HTML's implied end tags.
   function Implied_Targets (Name : String) return String is
     (if Name = "li" then "li"
      elsif Name = "td" or else Name = "th" then "td th"
      elsif Name = "tr" then "tr"
      elsif Name = "tbody" or else Name = "thead" or else Name = "tfoot" then "tbody thead tfoot"
      else "");

   --  Node Index is an svg element's content: under an SVG element, or an
   --  SVG element itself.
   function Under_SVG (Self : Html_View; Index : Positive) return Boolean is
     (Self.Doc.Nodes (Index).Namespace = SVG_Namespace or else Self.Doc.Nodes (Index).In_SVG);

   --  An element's attributes: those the view reads, from Raw (a start
   --  tag's text, or attribute text alone), and Text, its attribute text.
   function Attributes_Of (Raw : String; Text : Unbounded_String) return Element_Attributes is
     ((Id_Attr         => To_Unbounded_String (Extract_Attribute (Raw, "id")),
       Class_Attr      => To_Unbounded_String (Extract_Attribute (Raw, "class")),
       Style_Attr      => To_Unbounded_String (Extract_Attribute (Raw, "style")),
       Href_Attr       => To_Unbounded_String (Extract_Attribute (Raw, "href")),
       Src_Attr        => To_Unbounded_String (Extract_Attribute (Raw, "src")),
       Alt_Attr        => To_Unbounded_String (Extract_Attribute (Raw, "alt")),
       Value_Attr      => To_Unbounded_String (Extract_Attribute (Raw, "value")),
       Start_Attr      => To_Unbounded_String (Extract_Attribute (Raw, "start")),
       Width_Attr      => To_Unbounded_String (Extract_Attribute (Raw, "width")),
       Height_Attr     => To_Unbounded_String (Extract_Attribute (Raw, "height")),
       Svg_Source_Attr => Null_Unbounded_String,
       Raw_Attrs       => Text));

   procedure Append_Child
     (Self         : in out Html_View;
      Parent_Index : Positive;
      Child_Index  : Positive)
   is
      Position : Natural;
   begin
      --  In place: a copy of the parent would copy all its children.
      declare
         Parent_Node : Node renames Self.Doc.Nodes.Reference (Parent_Index).Element.all;
      begin
         if Parent_Node.Kind /= Element_Node then
            return;
         end if;
         Parent_Node.Children.Append (Natural (Child_Index));
         Position := Parent_Node.Children.Last_Index;
      end;
      Self.Doc.Nodes (Child_Index).Position := Position;
   end Append_Child;

   function Append_Element_Node
     (Self   : in out Html_View;
      Parent : Natural;
      Tag    : String;
      Attrs  : Element_Attributes;
      Space  : Node_Namespace := HTML_Namespace) return Positive
   is
      Idx : Positive;
   begin
      Work.Charge (Self.Doc, Node_Phase, 1);
      Self.Doc.Nodes.Append
        (New_Item =>
           Node'
             (Kind      => Element_Node,
              Parent    => Parent,
              Position  => 0,
              Generated => False,
              Namespace => Space,
              In_SVG    => Parent > 0 and then Under_SVG (Self, Parent),
              Tag_Name  => To_Unbounded_String (Tag),
              Attrs     => Attrs,
              Children  => <>));

      Idx := Positive (Self.Doc.Nodes.Last_Index);

      if Parent > 0 then
         Append_Child (Self, Positive (Parent), Idx);
      end if;

      return Idx;
   end Append_Element_Node;

   --  A text node of Text, its character references decoded when Decode,
   --  its NULs U+FFFD in foreign content (Foreign) and dropped in HTML's;
   --  none when nothing is left. NULs False: Text holds none.
   procedure Append_Text
     (Self         : in out Html_View;
      Parent_Index : Positive;
      Text         : String;
      Foreign      : Boolean;
      Decode       : Boolean := False;
      NULs         : Boolean := True)
   is
      Value : Unbounded_String;
      Idx   : Positive;
   begin
      if Text'Length = 0 or else Natural (Self.Doc.Nodes.Length) >= Max_Document_Nodes then
         return;
      elsif not NULs or else not Has_NUL (Text) then
         if Decode then
            Value := To_Unbounded_String (Decode_Entities (Text));
         else
            Value := To_Unbounded_String (Text);
         end if;
      elsif Foreign then
         --  The decoding makes a NUL U+FFFD.
         if Decode then
            Value := To_Unbounded_String (Decode_Entities (Text));
         else
            Value := To_Unbounded_String (NUL_Replaced (Text));
         end if;
      else
         if Decode then
            Value := To_Unbounded_String (Decode_Entities (Text, Drop_NUL => True));
         else
            Value := To_Unbounded_String (NUL_Dropped (Text));
         end if;
         if Length (Value) = 0 then
            return;
         end if;
      end if;

      Work.Charge (Self.Doc, Node_Phase, 1);
      Self.Doc.Nodes.Append
        (New_Item =>
           Node'
             (Kind      => Text_Node,
              Parent    => Natural (Parent_Index),
              Position  => 0,
              Generated => False,
              Namespace => HTML_Namespace,
              In_SVG    => Under_SVG (Self, Parent_Index),
              Text      => Value));
      Idx := Positive (Self.Doc.Nodes.Last_Index);
      Append_Child (Self, Parent_Index, Idx);
   end Append_Text;

   --  A text node of S, its character references decoded.
   procedure Append_Text_Node
     (Self         : in out Html_View;
      Parent_Index : Positive;
      S            : String;
      Foreign      : Boolean := False;
      NULs         : Boolean := True)
   is
   begin
      Append_Text (Self, Parent_Index, S, Foreign, Decode => True, NULs => NULs);
   end Append_Text_Node;

   procedure Append_Break_Node
     (Self         : in out Html_View;
      Parent_Index : Positive)
   is
      Idx : Positive;
   begin
      if Natural (Self.Doc.Nodes.Length) >= Max_Document_Nodes then
         return;
      end if;
      Work.Charge (Self.Doc, Node_Phase, 1);
      Self.Doc.Nodes.Append
        (New_Item =>
           Node'
             (Kind      => Break_Node,
              Parent    => Natural (Parent_Index),
              Position  => 0,
              Generated => False,
              Namespace => HTML_Namespace,
              In_SVG    => Under_SVG (Self, Parent_Index)));
      Idx := Positive (Self.Doc.Nodes.Last_Index);
      Append_Child (Self, Parent_Index, Idx);
   end Append_Break_Node;

   --  The document's details elements, open or not, each with the
   --  summary it shows: its first summary child, else one made for it
   --  holding "Details", as its first child, while the document has room
   --  for it. One inside an svg is the svg's content.
   procedure Find_Details (Self : in out Html_View) is
      Last : constant Natural := Natural (Self.Doc.Nodes.Length);
   begin
      Self.Doc.Source_Nodes := Last;
      Self.Doc.Details.Clear;
      for E in 1 .. Last loop
         if Self.Doc.Nodes (E).Kind = Element_Node and then Self.Doc.Nodes (E).Tag_Name = "details"
           and then Self.Doc.Nodes (E).Namespace = HTML_Namespace and then not Self.Doc.Nodes (E).In_SVG
         then
            declare
               Found  : Boolean;
               Unused : constant String :=
                 Find_Attribute (To_String (Self.Doc.Nodes (E).Attrs.Raw_Attrs), "open", Found);
               pragma Unreferenced (Unused);
               State  : Details_State := (Open => Found, Written_Open => Found, Summary => 0);
            begin
               for K in 1 .. Natural (Self.Doc.Nodes (E).Children.Length) loop
                  declare
                     C : constant Natural := Self.Doc.Nodes (E).Children (K);
                  begin
                     if C > 0 and then Self.Doc.Nodes (C).Kind = Element_Node
                       and then Self.Doc.Nodes (C).Tag_Name = "summary"
                     then
                        State.Summary := C;
                        exit;
                     end if;
                  end;
               end loop;
               if State.Summary = 0
                 and then Natural (Self.Doc.Nodes.Length) + 2 <= Max_Document_Nodes
               then
                  Self.Doc.Nodes.Append
                    (Node'(Kind      => Element_Node,
                           Parent    => E,
                           Position  => 1,
                           Generated => False,
                           Namespace => HTML_Namespace,
                           In_SVG    => False,
                           Tag_Name  => To_Unbounded_String ("summary"),
                           Attrs     => <>,
                           Children  => <>));
                  State.Summary := Positive (Self.Doc.Nodes.Last_Index);
                  Self.Doc.Nodes.Append
                    (Node'(Kind      => Text_Node,
                           Parent    => State.Summary,
                           Position  => 1,
                           Generated => False,
                           Namespace => HTML_Namespace,
                           In_SVG    => False,
                           Text      => To_Unbounded_String ("Details")));
                  Self.Doc.Nodes.Reference (State.Summary).Children.Append
                    (Positive (Self.Doc.Nodes.Last_Index));
                  declare
                     Kids : Node_Index_Vectors.Vector := Self.Doc.Nodes (E).Children;
                  begin
                     Kids.Prepend (State.Summary);
                     for K in 2 .. Kids.Last_Index loop
                        if Kids (K) > 0 then
                           Self.Doc.Nodes.Reference (Kids (K)).Position := K;
                        end if;
                     end loop;
                     Self.Doc.Nodes.Reference (E).Children := Kids;
                  end;
               end if;
               Self.Doc.Details.Insert (E, State);
            end;
         end if;
      end loop;
   end Find_Details;

   procedure Parse_HTML (Self : in out Html_View; Source : String) is
      --  One search of the source for a NUL: a document without one is
      --  not searched again, token by token.
      Source_NULs : constant Boolean := Has_NUL (Source);
      Values     : Adi.Value_Arenas.Write_Scope
        (Document_Scope (Self.Doc, Has_Content => Source'Length > 0));
      pragma Unreferenced (Values);
      Stack      : Node_Index_Vectors.Vector;
      --  How each element on Stack is spelled in the source, for the end
      --  tags an svg's source is closed with.
      Stack_Raw  : Source_Vectors.Vector;
      --  Elements past Max_Depth, not opened but waiting for their end:
      --  each one's name in ASCII lower case, as written, and what it is
      --  (Unopened_HTML, Unopened_SVG_Element, Unopened_Integration).
      Unopened       : Source_Vectors.Vector;
      Unopened_Raw   : Source_Vectors.Vector;
      Unopened_Space : Node_Index_Vectors.Vector;
      --  Where the HTML ones are and where the SVG ones are among them;
      --  and, by place, the next one below of the same name and kind
      --  (HTML or SVG), 0 for none. HTML_Names and SVG_Names file them
      --  by name.
      HTML_At, SVG_At : Node_Index_Vectors.Vector;
      Unopened_Below  : Node_Index_Vectors.Vector;
      --  The elements open, filed by name (Open_Table): Push and Pop keep
      --  them, so a tag finds the open element it closes, or that there is
      --  none, probing a table that holds the names open alone. An HTML
      --  element is filed under its name, an SVG element under its name
      --  in ASCII lower case.
      Open_Names : Open_Table_Holder;
      T          : Open_Table renames Open_Names.Table.all;
      CSS_Buffer : Unbounded_String := Null_Unbounded_String;
      --  What the document's imports have spent of their limits.
      Imports    : Adi.CSS_Imports.Budget;
      --  The svg element open outside any other, or 0; where its start
      --  tag begins in Source, and its place on Stack.
      SVG_Root     : Natural := 0;
      SVG_First    : Positive := 1;
      SVG_Position : Natural := 0;
      --  The head element (the html element is node 1), whether it is
      --  open, and whether a head start tag has given it its attributes.
      Head          : Natural := 0;
      Head_Open     : Boolean := False;
      Head_Tag_Seen : Boolean := False;
      --  What html's and body's start tags give them, as attribute text
      --  and names, added to while their tags repeat and given to the
      --  elements once read: each name is looked up once.
      type Held_Attributes is record
         Text  : Unbounded_String;
         Names : Name_Sets.Set;
      end record;
      Html_Held, Body_Held : Held_Attributes;

      --  An imported sheet, unless its media cannot match with any view
      --  size: as for a link.
      function Fetch_Import (Reference, Media : String) return String is
      begin
         if Media = "" or else Sized_Query (Media)
           or else Adi.CSS_Media.Matches (Media, Media_Viewport (Self))
         then
            declare
               Text : constant String := Load_Text_Resource (Self, Reference);
            begin
               return (if Has_NUL (Text) then NUL_Replaced (Text) else Text);
            end;
         end if;
         return "";
      end Fetch_Import;

      --  A sheet named by Base ("" for one in the document), under the
      --  media query list Media, its imports followed, appended to Into.
      --  Each sheet's text, and each import's, is read as CSS reads its
      --  input (CSS Syntax 3.3) and HTML a style element's: a NUL in it
      --  is U+FFFD before anything reads it.
      procedure Append_Sheet_To
        (Into : in out Unbounded_String; Sheet, Base, Media : String) is
      begin
         if Sheet'Length = 0 then
            return;
         end if;
         if Media /= "" then
            Append (Into, "@media ");
            Append (Into, Media);
            Append (Into, " {");
         end if;
         if Has_NUL (Sheet) then
            Adi.CSS_Imports.Expand
              (NUL_Replaced (Sheet), Base, Fetch_Import'Access, Imports, Into);
         else
            Adi.CSS_Imports.Expand (Sheet, Base, Fetch_Import'Access, Imports, Into);
         end if;
         if Media /= "" then
            Append (Into, ASCII.LF);
            Append (Into, '}');
         end if;
         Append (Into, ASCII.LF);
      end Append_Sheet_To;

      procedure Append_Sheet (Sheet, Base, Media : String) is
      begin
         Append_Sheet_To (CSS_Buffer, Sheet, Base, Media);
      end Append_Sheet;

      --  The SVG style elements, in tree order: each one's node, its sheet,
      --  and where that goes in CSS_Buffer, after the characters of the
      --  sheets before it; and those open, innermost last, by their place.
      SVG_Sheet_Nodes   : Node_Index_Vectors.Vector;
      SVG_Sheet_Offsets : Node_Index_Vectors.Vector;
      SVG_Sheet_Texts   : Source_Vectors.Vector;
      SVG_Styles_Open   : Node_Index_Vectors.Vector;

      --  An SVG style element opened: its sheet goes where the document's
      --  sheets have reached.
      procedure Open_SVG_Style (Idx : Positive) is
      begin
         SVG_Sheet_Nodes.Append (Idx);
         SVG_Sheet_Offsets.Append (Length (CSS_Buffer));
         SVG_Sheet_Texts.Append (Null_Unbounded_String);
         SVG_Styles_Open.Append (SVG_Sheet_Nodes.Last_Index);
      end Open_SVG_Style;

      --  The innermost SVG style element open closed: its child text is a
      --  CSS sheet when its type is CSS, under its media (SVG 2 6.4).
      procedure Close_SVG_Style is
         Place : constant Positive := SVG_Styles_Open.Last_Element;
         Idx   : constant Positive := SVG_Sheet_Nodes (Place);
         Raw   : constant String := To_String (Self.Doc.Nodes (Idx).Attrs.Raw_Attrs);
         Kind  : constant String := Lower (Trimmed (Extract_Attribute (Raw, "type")));
         Media : constant String := Trimmed (Extract_Attribute (Raw, "media"));
         Text  : Unbounded_String;
      begin
         SVG_Styles_Open.Delete_Last;
         if (Kind = "" or else Kind = "text/css") and then Adi.CSS_Imports.Plain_Media (Media) then
            declare
               Kids : Node_Index_Vectors.Vector renames
                 Self.Doc.Nodes.Constant_Reference (Idx).Children;
            begin
               for K of Kids loop
                  if K > 0 and then Self.Doc.Nodes.Constant_Reference (K).Kind = Text_Node then
                     Append (Text, Self.Doc.Nodes.Constant_Reference (K).Text);
                  end if;
               end loop;
            end;
            Append_Sheet_To (SVG_Sheet_Texts.Reference (Place), To_String (Text), "", Media);
         end if;
      end Close_SVG_Style;

      --  CSS_Buffer with the SVG style elements' sheets in their places.
      procedure Place_SVG_Sheets is
         Placed : Unbounded_String;
         From   : Positive := 1;
      begin
         while not SVG_Styles_Open.Is_Empty loop
            Close_SVG_Style;
         end loop;
         if SVG_Sheet_Nodes.Is_Empty then
            return;
         end if;
         for K in 1 .. SVG_Sheet_Nodes.Last_Index loop
            if SVG_Sheet_Offsets (K) >= From then
               Append (Placed, Unbounded_Slice (CSS_Buffer, From, SVG_Sheet_Offsets (K)));
               From := SVG_Sheet_Offsets (K) + 1;
            end if;
            Append (Placed, SVG_Sheet_Texts (K));
         end loop;
         if From <= Length (CSS_Buffer) then
            Append (Placed, Unbounded_Slice (CSS_Buffer, From, Length (CSS_Buffer)));
         end if;
         CSS_Buffer := Placed;
      end Place_SVG_Sheets;

      function Current_Parent return Positive is
      begin
         return Positive (Stack.Element (Positive (Stack.Last_Index)));
      end Current_Parent;

      --  The document holds Max_Document_Nodes: nothing more is read.
      function Full return Boolean is
        (Natural (Self.Doc.Nodes.Length) >= Max_Document_Nodes);

      --  HTML elements open, and left unopened, whose content HTML keeps
      --  inert (template) or reads as text (textarea, xmp, iframe,
      --  noembed, noframes, plaintext): counted as they open and close,
      --  so a meta asks in constant time.
      Inert_Open, Inert_Unopened : Natural := 0;

      function Inert (Tag : Unbounded_String) return Boolean is
        (Tag = "template" or else Tag = "textarea" or else Tag = "xmp"
         or else Tag = "iframe" or else Tag = "noembed" or else Tag = "noframes"
         or else Tag = "plaintext");

      function Inside_Inert return Boolean is (Inert_Open + Inert_Unopened > 0);

      function Is_SVG (Idx : Positive) return Boolean is
        (Self.Doc.Nodes (Idx).Namespace = SVG_Namespace);

      function Integration_At (Idx : Positive) return Boolean is
        (Is_SVG (Idx) and then Is_Integration_Point (Self.Doc.Nodes (Idx).Tag_Name));

      --  Checking the tables in a development build, whose reads are
      --  not the document's work.
      Checking : Boolean := False;

      --  Entries read finding what a tag closes, charged to the pass
      --  (Work.Parse_Phase).
      procedure Visit (Entries : Natural := 1) with Inline is
      begin
         if not Checking then
            Work.Charge (Self.Doc, Parse_Phase, Entries);
         end if;
      end Visit;

      --  By name, in ASCII lower case, the place of the innermost element
      --  of that name left unopened, HTML or SVG (Unopened_Maps).
      HTML_Names, SVG_Names : Unopened_Maps.Map;

      --  The names the operation on HTML_Names or SVG_Names just done
      --  compared, each read; Names_Compared cleared before it.
      procedure Read_Compared is
         Compared : constant Natural := Names_Compared;
      begin
         Names_Compared := 0;
         Visit (Compared);
      end Read_Compared;

      --  Whether Name, in ASCII lower case, is the name id Id files: the
      --  tag of an HTML element of that name, which is in lower case, or
      --  of an SVG element, folded to lower case where SVG gives the name
      --  another case (Folded).
      function Is_Name (Id : Positive; Name : String) return Boolean is
         HTML  : constant Boolean := T.Innermost_HTML (Id) /= 0;
         Place : constant Positive :=
           (if HTML then T.Innermost_HTML (Id) else T.Innermost_SVG (Id));
         Tag   : Unbounded_String renames Self.Doc.Nodes.Constant_Reference (Stack.Element (Place)).Tag_Name;
      begin
         if HTML or else not T.Folded (Id) then
            return Tag = Name;
         end if;
         return ASCII_Lower (To_String (Tag)) = Name;
      end Is_Name;

      --  The slot after Slot, the first after the last.
      function Next_Slot (Slot : Positive) return Positive is
        (if Slot = Open_Name_Slots then 1 else Slot + 1);

      --  The slot of Name, whose Mixed_Hash picks Home: the one holding
      --  its id, else the free one it would take; each slot probed read.
      function Name_Slot (Name : String; Home : Positive) return Positive is
         Slot : Positive := Home;
      begin
         loop
            Visit;
            declare
               Id : constant Natural := T.Slots (Slot);
            begin
               exit when Id = 0 or else (T.Home (Id) = Home and then Is_Name (Id, Name));
            end;
            Slot := Next_Slot (Slot);
         end loop;
         return Slot;
      end Name_Slot;

      --  The slot Name's hash picks.
      function Home_Of (Name : String) return Positive is
        (Natural (Ada.Containers."mod" (Mixed_Hash (Name), Open_Name_Slots)) + 1);

      --  The id of Name, 0 when no element of that name is open.
      function Name_Id (Name : String) return Natural is
        (T.Slots (Name_Slot (Name, Home_Of (Name))));

      --  The id of Name, it filed when no element of that name is open.
      procedure File_Name (Name : String; Id : out Positive) is
         Home : constant Positive := Home_Of (Name);
         Slot : constant Positive := Name_Slot (Name, Home);
      begin
         if T.Slots (Slot) /= 0 then
            Id := T.Slots (Slot);
            return;
         end if;
         if T.Free_Count = 0 then
            T.Ids := T.Ids + 1;
            Id := T.Ids;
         else
            Id := T.Free (T.Free_Count);
            T.Free_Count := T.Free_Count - 1;
         end if;
         T.Home (Id) := Home;
         T.Slot_Of (Id) := Slot;
         T.Folded (Id) := False;
         T.Slots (Slot) := Id;
      end File_Name;

      --  Id's name out of the table, its last element closed. Names enter
      --  and leave last in, first out: one is filed when its outermost
      --  element opens and leaves when that element closes, and elements
      --  close in reverse. So each name after the freed slot in its run
      --  was filed before it, while that slot was taken, and a probe from
      --  its home still finds it: nothing moves (development builds check).
      procedure Remove_Name (Id : Positive) is
         Hole : constant Positive := T.Slot_Of (Id);
      begin
         T.Slots (Hole) := 0;
         T.Slot_Of (Id) := 0;
         T.Free_Count := T.Free_Count + 1;
         T.Free (T.Free_Count) := Id;
         if Adi.Build_Profile.Is_Development then
            declare
               Slot : Positive := Next_Slot (Hole);
            begin
               while T.Slots (Slot) /= 0 loop
                  declare
                     Home : constant Positive := T.Home (T.Slots (Slot));
                  begin
                     --  A name whose home is outside (Hole, Slot] would
                     --  have to move back into the hole.
                     if (if Hole <= Slot then Home <= Hole or else Home > Slot
                         else Home <= Hole and then Home > Slot)
                     then
                        raise Program_Error with "Html_View: a name would have to move in the table of open names";
                     end if;
                  end;
                  Slot := Next_Slot (Slot);
               end loop;
            end;
         end if;
      end Remove_Name;

      --  The innermost HTML element, SVG element and integration point
      --  open, 0 for none.
      function Last_HTML return Natural is
        (if T.HTML_Count = 0 then 0 else T.HTML_At (T.HTML_Count));
      function Last_SVG return Natural is
        (if T.SVG_Count = 0 then 0 else T.SVG_At (T.SVG_Count));
      function Last_Integration return Natural is
        (if T.Integration_Count = 0 then 0 else T.Integration_At (T.Integration_Count));

      --  Where the elements a tag may close are filed by name: those left
      --  unopened, HTML (Left_HTML) or SVG (Left_SVG), and those open.
      type Filing is (Left_HTML, Left_SVG, Open_HTML, Open_SVG);

      --  The innermost element named Name among those filed in Filed, or
      --  0: the look-up read, and each name it compares, among those
      --  left unopened; each slot probed among those open.
      function Innermost (Filed : Filing; Name : String) return Natural is

         function Last_Placed (Names : Unopened_Maps.Map) return Natural is
            Position : Unopened_Maps.Cursor;
         begin
            Visit;
            Names_Compared := 0;
            Position := Names.Find (Name);
            Read_Compared;
            return (if Unopened_Maps.Has_Element (Position) then Unopened_Maps.Element (Position) else 0);
         end Last_Placed;

         Id : Natural;
      begin
         case Filed is
            when Left_HTML =>
               return Last_Placed (HTML_Names);
            when Left_SVG =>
               return Last_Placed (SVG_Names);
            when Open_HTML | Open_SVG =>
               Id := Name_Id (Name);
               return (if Id = 0 then 0
                       elsif Filed = Open_HTML then T.Innermost_HTML (Id)
                       else T.Innermost_SVG (Id));
         end case;
      end Innermost;

      --  The innermost of those named by a word of List.
      function Innermost_Of (Filed : Filing; List : String) return Natural is
         Result : Natural := 0;
         First  : Positive := List'First;
      begin
         for K in List'Range loop
            if List (K) = ' ' then
               if K > First then
                  Result := Natural'Max (Result, Innermost (Filed, List (First .. K - 1)));
               end if;
               First := K + 1;
            elsif K = List'Last then
               Result := Natural'Max (Result, Innermost (Filed, List (First .. K)));
            end if;
         end loop;
         return Result;
      end Innermost_Of;

      function Last_Of (V : Node_Index_Vectors.Vector) return Natural is
        (if V.Is_Empty then 0 else V.Last_Element);

      --  The innermost integration point left unopened, or 0.
      function Innermost_Integration return Natural is
        (Innermost_Of (Left_SVG, "foreignobject desc title"));

      --  HTML's adjusted current node: the innermost element left
      --  unopened, else the current node. Is it an SVG element, an
      --  integration point?
      function Current_Is_SVG return Boolean is
        (if Unopened.Is_Empty then Is_SVG (Current_Parent)
         else Unopened_Space.Last_Element /= Unopened_HTML);

      function Current_Is_Integration return Boolean is
        (if Unopened.Is_Empty then Integration_At (Current_Parent)
         else Unopened_Space.Last_Element = Unopened_Integration);

      --  What is read now belongs to an svg left unopened, while the
      --  deepest element open is outside it: it is dropped.
      function Lost return Boolean is
        (not SVG_At.Is_Empty and then not Under_SVG (Self, Current_Parent));

      --  The name an SVG element is filed under.
      function SVG_Key (Idx : Positive) return String is
        (ASCII_Lower (To_String (Self.Doc.Nodes (Idx).Tag_Name)));

      procedure Push (Idx : Positive; Raw : String) is
         N     : Node renames Self.Doc.Nodes.Constant_Reference (Idx).Element.all;
         Place : Positive;
         Id    : Positive;
      begin
         Stack.Append (New_Item => Natural (Idx));
         Stack_Raw.Append (To_Unbounded_String (Raw));
         Place := Positive (Stack.Length);
         if N.Namespace = SVG_Namespace then
            declare
               Key : constant String := ASCII_Lower (To_String (N.Tag_Name));
            begin
               File_Name (Key, Id);
               T.Folded (Id) := N.Tag_Name /= Key;
            end;
            T.Below_Same (Place) := T.Innermost_SVG (Id);
            T.Innermost_SVG (Id) := Place;
            T.SVG_Count := T.SVG_Count + 1;
            T.SVG_At (T.SVG_Count) := Place;
            if Is_Integration_Point (N.Tag_Name) then
               T.Integration_Count := T.Integration_Count + 1;
               T.Integration_At (T.Integration_Count) := Place;
            end if;
         else
            File_Name (To_String (N.Tag_Name), Id);
            T.Below_Same (Place) := T.Innermost_HTML (Id);
            T.Innermost_HTML (Id) := Place;
            T.HTML_Count := T.HTML_Count + 1;
            T.HTML_At (T.HTML_Count) := Place;
            if Inert (N.Tag_Name) then
               Inert_Open := Inert_Open + 1;
            end if;
         end if;
         T.Place_Name (Place) := Id;
      end Push;

      procedure Pop is
         Idx   : constant Positive := Positive (Stack.Last_Element);
         Place : constant Positive := Positive (Stack.Length);
         Id    : constant Positive := T.Place_Name (Place);
         SVG   : constant Boolean := Last_SVG = Place;
      begin
         if SVG then
            T.Innermost_SVG (Id) := T.Below_Same (Place);
            T.SVG_Count := T.SVG_Count - 1;
            if Last_Integration = Place then
               T.Integration_Count := T.Integration_Count - 1;
            end if;
         else
            T.Innermost_HTML (Id) := T.Below_Same (Place);
            T.HTML_Count := T.HTML_Count - 1;
         end if;
         if T.Innermost_HTML (Id) = 0 and then T.Innermost_SVG (Id) = 0 then
            Remove_Name (Id);
         end if;
         if not SVG and then Inert (Self.Doc.Nodes (Idx).Tag_Name) then
            Inert_Open := Inert_Open - 1;
         elsif not SVG_Styles_Open.Is_Empty
           and then SVG_Sheet_Nodes (SVG_Styles_Open.Last_Element) = Idx
         then
            Close_SVG_Style;
         end if;
         Stack.Delete_Last;
         Stack_Raw.Delete_Last;
      end Pop;

      --  The element left unopened at Place, the innermost, filed under
      --  Name in Names; the one of that name it was filed over is below
      --  it. The insertion read, and each name it compares.
      procedure Note (Names : in out Unopened_Maps.Map; Name : String; Place : Positive) is
         Position : Unopened_Maps.Cursor;
         Inserted : Boolean;
      begin
         Visit;
         Names_Compared := 0;
         Names.Insert (Name, Place, Position, Inserted);
         Read_Compared;
         if Inserted then
            Unopened_Below.Append (0);
         else
            Unopened_Below.Append (Unopened_Maps.Element (Position));
            Names.Replace_Element (Position, Place);
         end if;
      end Note;

      --  The innermost element left unopened, filed under Name in Names,
      --  closed: the one below it of that name is filed, or the name
      --  leaves. The look-up read, and each name it compares.
      procedure Forget (Names : in out Unopened_Maps.Map; Name : String) is
         Below    : constant Natural := Unopened_Below.Last_Element;
         Position : Unopened_Maps.Cursor;
      begin
         Visit;
         Names_Compared := 0;
         Position := Names.Find (Name);
         Read_Compared;
         if Below = 0 then
            Names.Delete (Position);
         else
            Names.Replace_Element (Position, Below);
         end if;
         Unopened_Below.Delete_Last;
      end Forget;

      --  An element left unopened: Name in ASCII lower case, Raw as
      --  written; an SVG element when SVG.
      procedure Push_Unopened (Name, Raw : String; SVG : Boolean) is
         Place : constant Positive := Natural (Unopened.Length) + 1;
      begin
         Unopened.Append (To_Unbounded_String (Name));
         Unopened_Raw.Append (To_Unbounded_String (Raw));
         if SVG then
            Unopened_Space.Append
              (if Is_Integration_Point (SVG_Tag_Name (Name))
               then Unopened_Integration else Unopened_SVG_Element);
            SVG_At.Append (Place);
            Note (SVG_Names, Name, Place);
         else
            Unopened_Space.Append (Unopened_HTML);
            HTML_At.Append (Place);
            Note (HTML_Names, Name, Place);
            if Inert (Unopened.Last_Element) then
               Inert_Unopened := Inert_Unopened + 1;
            end if;
         end if;
      end Push_Unopened;

      procedure Pop_Unopened is
         Name : constant String := To_String (Unopened.Last_Element);
      begin
         if Unopened_Space.Last_Element /= Unopened_HTML then
            SVG_At.Delete_Last;
            Forget (SVG_Names, Name);
         else
            HTML_At.Delete_Last;
            Forget (HTML_Names, Name);
            if Inert (Unopened.Last_Element) then
               Inert_Unopened := Inert_Unopened - 1;
            end if;
         end if;
         Unopened.Delete_Last;
         Unopened_Raw.Delete_Last;
         Unopened_Space.Delete_Last;
      end Pop_Unopened;

      --  Those left unopened from place Place up closed.
      procedure Pop_Unopened_To (Place : Positive) is
      begin
         while Natural (Unopened.Length) >= Place loop
            Pop_Unopened;
         end loop;
      end Pop_Unopened_To;

      --  None left unopened: nothing is filed, each name having left with
      --  its last element.
      procedure Clear_Unopened is
      begin
         if Unopened.Is_Empty then
            return;
         end if;
         Unopened.Clear;
         Unopened_Raw.Clear;
         Unopened_Space.Clear;
         HTML_At.Clear;
         SVG_At.Clear;
         Unopened_Below.Clear;
         HTML_Names.Clear;
         SVG_Names.Clear;
         Inert_Unopened := 0;
      end Clear_Unopened;

      --  The outermost svg's source, which it is drawn from: from its
      --  start tag through Last, then, unless its own end tag is there
      --  (Closed), end tags, spelled as their start tags, for the
      --  elements still open inside it.
      procedure Finish_SVG (Last : Natural; Closed : Boolean) is
         Text : Unbounded_String;
      begin
         --  A NUL in it is U+FFFD, as in the tree.
         if Last < SVG_First then
            null;
         elsif Source_NULs and then Has_NUL (Source (SVG_First .. Last)) then
            Append (Text, NUL_Replaced (Source (SVG_First .. Last)));
         else
            Append (Text, Source (SVG_First .. Last));
         end if;
         if not Closed then
            for U in reverse 1 .. Natural (Unopened.Length) loop
               Append (Text, "</");
               Append (Text, Unopened_Raw (U));
               Append (Text, '>');
            end loop;
            for S in reverse SVG_Position .. Natural (Stack.Length) loop
               Append (Text, "</");
               Append (Text, Stack_Raw (S));
               Append (Text, '>');
            end loop;
         end if;
         Self.Doc.Nodes.Reference (SVG_Root).Attrs.Svg_Source_Attr := Text;
         SVG_Root := 0;
      end Finish_SVG;

      --  The elements open from place Pos of Stack up closed, the source
      --  read through Last; Closed when the tag there is the outermost
      --  svg's own end tag.
      procedure Pop_To (Pos : Positive; Last : Natural; Closed : Boolean := False) is
      begin
         if SVG_Root /= 0 and then Pos <= SVG_Position then
            Finish_SVG (Last, Closed);
         end if;
         while Natural (Stack.Length) >= Pos loop
            Pop;
         end loop;
      end Pop_To;

      --  Room for one more element open inside html: Max_Depth of them,
      --  body among them.
      function Has_Room return Boolean is (Natural (Stack.Length) <= Max_Depth);

      --  The attributes of Raw, a start tag's text, that Held lacks, added
      --  to it; all of them to an empty one, as written.
      procedure Merge_Attributes (Held : in out Held_Attributes; Raw : String)
      with No_Inline;
      procedure Merge_Attributes (Held : in out Held_Attributes; Raw : String) is
         Text : constant String := Attribute_Text (Raw, Source_NULs);
         Copy : constant Boolean := Held.Names.Is_Empty;

         procedure Add (Key : String; First : Positive; Last : Natural; Stop : out Boolean) is
         begin
            Stop := False;
            if not Held.Names.Contains (Key) then
               Held.Names.Insert (Key);
               if not Copy then
                  Append (Held.Text, ' ');
                  Append (Held.Text, Key);
                  if Last >= First then
                     Append (Held.Text, "=""");
                     for C of Text (First .. Last) loop
                        if C = '"' then
                           Append (Held.Text, "&quot;");
                        else
                           Append (Held.Text, C);
                        end if;
                     end loop;
                     Append (Held.Text, '"');
                  end if;
               end if;
            end if;
         end Add;
      begin
         Scan_Attributes (Text, Add'Access);
         if Copy then
            Held.Text := To_Unbounded_String (Text);
         end if;
      end Merge_Attributes;

      --  The body element, under html, given the attributes of Raw (a
      --  start tag's text, "" for none); head and what is open in it are
      --  closed first.
      procedure Start_Body (Raw : String) with No_Inline;
      procedure Start_Body (Raw : String) is
      begin
         if Full then
            return;
         end if;
         if Head_Open then
            while Natural (Stack.Length) > 1 loop
               Pop;
            end loop;
            Head_Open := False;
         end if;
         Self.Doc.Body_Element :=
           Append_Element_Node (Self, 1, "body", (others => Null_Unbounded_String));
         Push (Self.Doc.Body_Element, "body");
         if Raw /= "" then
            Merge_Attributes (Body_Held, Raw);
         end if;
      end Start_Body;

      --  What is read now comes before the body element, in html or head:
      --  HTML's "in head" and "after head" insertion modes.
      function Before_Body return Boolean is
        (Self.Doc.Body_Element = 0 and then Unopened.Is_Empty
         and then (Current_Parent = 1 or else Current_Parent = Head));

      --  An element that belongs in head when met before the body.
      function In_Head (Name : String) return Boolean is
        (Name = "base" or else Name = "basefont" or else Name = "bgsound"
         or else Name = "link" or else Name = "meta" or else Name = "noframes"
         or else Name = "script" or else Name = "style" or else Name = "template"
         or else Name = "title");

      --  A tag met before the body element: head's content goes into
      --  head, opened again after its end tag; html, head and body start
      --  tags are taken below; any other start tag, and a body, html or br
      --  end tag, starts the body. head's end tag closes it.
      procedure Before_Body_Tag (Name : String; Closing : Boolean) with No_Inline;
      procedure Before_Body_Tag (Name : String; Closing : Boolean) is
      begin
         if Closing then
            if Name = "head" then
               if Head_Open and then Current_Parent = Head then
                  Pop;
                  Head_Open := False;
               end if;
            elsif Name = "body" or else Name = "html" or else Name = "br" then
               Start_Body ("");
            end if;
         elsif Name = "html" or else Name = "head" or else Name = "body" then
            null;
         elsif In_Head (Name) then
            if not Head_Open then
               Push (Head, "head");
               Head_Open := True;
            end if;
         else
            Start_Body ("");
         end if;
      end Before_Body_Tag;

      --  head's start tag gives head its attributes.
      procedure Head_Attributes (Raw : String) with No_Inline;
      procedure Head_Attributes (Raw : String) is
      begin
         Self.Doc.Nodes.Reference (Head).Attrs :=
           Attributes_Of (Raw, To_Unbounded_String (Attribute_Text (Raw, Source_NULs)));
      end Head_Attributes;

      --  The end of the source: a document that ends before its body
      --  still has one; html and body take what their start tags gave
      --  them.
      procedure Finish_Html_Body with No_Inline;
      procedure Finish_Html_Body is
      begin
         if Self.Doc.Body_Element = 0 then
            while Natural (Stack.Length) > 1 loop
               Pop;
            end loop;
            Head_Open := False;
            Start_Body ("");
         end if;
         Self.Doc.Nodes.Reference (1).Attrs :=
           Attributes_Of (To_String (Html_Held.Text), Html_Held.Text);
         if Self.Doc.Body_Element /= 0 then
            Self.Doc.Nodes.Reference (Self.Doc.Body_Element).Attrs :=
              Attributes_Of (To_String (Body_Held.Text), Body_Held.Text);
         end if;
      end Finish_Html_Body;

      --  Where an HTML end tag Name finds its element: among those left
      --  unopened or open, the innermost HTML element of that name. SVG
      --  elements are passed over, but an integration point bounds the
      --  search, as HTML's special elements and scopes do. 0 for none.
      --  Found by name: one look-up among those left unopened, a probe
      --  of the names open.
      procedure Find_HTML_End (Name : String; Unopened_At, Stack_At : out Natural) is
      begin
         Unopened_At := 0;
         Stack_At := 0;
         if not Unopened.Is_Empty then
            declare
               Found : constant Natural := Innermost (Left_HTML, Name);
               Bound : constant Natural := Innermost_Integration;
            begin
               if Found > Bound then
                  Unopened_At := Found;
                  return;
               elsif Bound > 0 then
                  return;
               end if;
            end;
         end if;
         declare
            Found : constant Natural := Innermost (Open_HTML, Name);
         begin
            if Found > Last_Integration then
               Stack_At := Found;
            end if;
         end;
      end Find_HTML_End;

      --  Development builds: the elements open, filed by name, are those
      --  on Stack, each under its own name and in its place; the table
      --  holds the names open alone, each where a probe finds it; closing
      --  them all, innermost first, leaves no name with one open.
      procedure Check_Open_Names with No_Inline;
      procedure Check_Open_Names is
         HTML_Left        : Natural := T.HTML_Count;
         SVG_Left         : Natural := T.SVG_Count;
         Integration_Left : Natural := T.Integration_Count;
         Innermost_HTML   : Open_Array := T.Innermost_HTML;
         Innermost_SVG    : Open_Array := T.Innermost_SVG;

         procedure Out_Of_Step is
         begin
            raise Program_Error with "Html_View: the open elements filed by name are out of step";
         end Out_Of_Step;

         procedure Expect (At_List : Open_Array; Left : in out Natural; Place : Positive) is
         begin
            if Left = 0 or else At_List (Left) /= Place then
               Out_Of_Step;
            end if;
            Left := Left - 1;
         end Expect;

         --  The innermost element named Id in Places is at Place: the next
         --  below it becomes the innermost.
         procedure Take (Places : in out Open_Array; Id : Positive; Place : Positive) is
         begin
            if Places (Id) /= Place then
               Out_Of_Step;
            end if;
            Places (Id) := T.Below_Same (Place);
         end Take;

         Filed : Natural := 0;
      begin
         Checking := True;
         for Slot in T.Slots'Range loop
            declare
               Id : constant Natural := T.Slots (Slot);
            begin
               if Id /= 0 then
                  Filed := Filed + 1;
                  if T.Slot_Of (Id) /= Slot
                    or else Name_Slot (ASCII_Lower (To_String (Self.Doc.Nodes (Stack.Element
                                         (if T.Innermost_HTML (Id) /= 0 then T.Innermost_HTML (Id)
                                          else T.Innermost_SVG (Id))).Tag_Name)), T.Home (Id)) /= Slot
                    or else (T.Innermost_HTML (Id) = 0 and then T.Innermost_SVG (Id) = 0)
                  then
                     Out_Of_Step;
                  end if;
               end if;
            end;
         end loop;
         Checking := False;
         if Filed + T.Free_Count /= T.Ids then
            Out_Of_Step;
         end if;
         for S in reverse 1 .. Natural (Stack.Length) loop
            declare
               Idx : constant Positive := Positive (Stack (S));
               Id  : constant Positive := T.Place_Name (S);
            begin
               if Is_SVG (Idx) then
                  if not Is_Name (Id, SVG_Key (Idx)) then
                     Out_Of_Step;
                  end if;
                  Expect (T.SVG_At, SVG_Left, S);
                  Take (Innermost_SVG, Id, S);
                  if Integration_At (Idx) then
                     Expect (T.Integration_At, Integration_Left, S);
                  end if;
               else
                  if not Is_Name (Id, To_String (Self.Doc.Nodes (Idx).Tag_Name)) then
                     Out_Of_Step;
                  end if;
                  Expect (T.HTML_At, HTML_Left, S);
                  Take (Innermost_HTML, Id, S);
               end if;
            end;
         end loop;
         if HTML_Left + SVG_Left + Integration_Left > 0
           or else (for some Place of Innermost_HTML => Place /= 0)
           or else (for some Place of Innermost_SVG => Place /= 0)
         then
            Out_Of_Step;
         end if;
      end Check_Open_Names;

      --  Development builds: the elements left unopened, filed by name,
      --  are those on Unopened: from each name's entry, the places below
      --  descend through elements of that name and kind alone, and reach
      --  each element once, so each name's entry is its innermost.
      procedure Check_Unopened_Names with No_Inline;
      procedure Check_Unopened_Names is
         Reached : Natural := 0;

         procedure Walk (Names : Unopened_Maps.Map; Kind_HTML : Boolean) is
         begin
            for Position in Names.Iterate loop
               declare
                  Place : Natural := Unopened_Maps.Element (Position);
                  Above : Natural := Natural'Last;
               begin
                  while Place /= 0 loop
                     if Place >= Above or else Place > Natural (Unopened.Length)
                       or else (Unopened_Space (Place) = Unopened_HTML) /= Kind_HTML
                       or else Unopened (Place) /= Unopened_Maps.Key (Position)
                     then
                        raise Program_Error with "Html_View: the elements left unopened filed by name are out of step";
                     end if;
                     Reached := Reached + 1;
                     Above := Place;
                     Place := Unopened_Below (Place);
                  end loop;
               end;
            end loop;
         end Walk;
      begin
         Walk (HTML_Names, Kind_HTML => True);
         Walk (SVG_Names, Kind_HTML => False);
         if Reached /= Natural (Unopened.Length) or else Natural (Unopened_Below.Length) /= Natural (Unopened.Length) then
            raise Program_Error with "Html_View: the elements left unopened filed by name are out of step";
         end if;
      end Check_Unopened_Names;
   begin
      --  Anything that rebuilds the document invalidates a layout of
      --  the previous one.
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Work.Start_Load (Self);
      Self.Doc.Nodes.Clear;
      Self.Doc.Pseudo_Nodes.Clear;
      Drop_Cascades (Self);
      Self.Doc.Hovered_Node := 0;
      Self.Doc.Active_Node := 0;
      Self.Doc.Pressed_Summary := 0;
      Self.Doc.Details.Clear;
      --  An empty source is no document, in no quirks, as after Clear.
      Self.Doc.Mode :=
        (if Self.Quirks_Detection and then Source'Length > 0 then Document_Mode_Of (Source)
         else No_Quirks);
      Self.Doc.Has_Cell_Hints := False;
      Self.Doc.Refresh := Adi.HTML_Refresh.No_Refresh;
      Self.Doc.Body_Element := 0;
      Self.Doc.Link_Color := Opt_Text_Color.Unset;
      Self.Doc.Table_Hints.Clear;
      Self.Doc.Directions.Clear;
      Self.Doc.Bidi_Text := False;
      Self.Doc.Bidi_Dir := False;
      Self.Doc.Bidi_RTL_Seen := False;

      Self.Doc.Nodes.Append
        (New_Item =>
           Node'
             (Kind      => Element_Node,
              Parent    => 0,
              Position  => 0,
              Generated => False,
              Namespace => HTML_Namespace,
              In_SVG    => False,
              Tag_Name  => To_Unbounded_String ("html"),
              Attrs     => (others => Null_Unbounded_String),
              Children  => <>));
      Push (1, "html");
      Head := Append_Element_Node (Self, 1, "head", (others => Null_Unbounded_String));
      Push (Head, "head");
      Head_Open := True;

      if Source'Length = 0 then
         Start_Body ("");
         if Adi.Build_Profile.Is_Development then
            Check_Open_Names;
         end if;
         Work.Fix_Budget (Self, Length (Self.Default_Closed));
         Load_Combined_CSS (Self, "");
         Work.End_Load (Self);
         return;
      end if;

      declare
         I            : Positive := Source'First;
         Text_Start   : Positive := Source'First;

         --  Source (First .. Last) as text, unless it is lost; in foreign
         --  content, NULs read as U+FFFD.
         --  Before the body, leading white space is dropped, as it
         --  renders nothing, and the rest starts the body.
         procedure Add_Text (First, Last : Positive) is
            From : Positive := First;
         begin
            if Lost then
               return;
            elsif Before_Body then
               while From <= Last
                 and then Source (From) in ' ' | ASCII.HT | ASCII.LF | ASCII.FF | ASCII.CR
               loop
                  From := From + 1;
               end loop;
               if From > Last then
                  return;
               end if;
               Start_Body ("");
            end if;
            Append_Text_Node
              (Self, Current_Parent, Source (From .. Last),
               Foreign => Current_Is_SVG and then not Current_Is_Integration,
               NULs    => Source_NULs);
         end Add_Text;

         procedure Flush_Text (Stop_At : Natural) is
         begin
            if Stop_At >= Text_Start and then Text_Start <= Source'Last then
               Add_Text (Text_Start, Stop_At);
            end if;
         end Flush_Text;

         --  Foreign content ends at a breakout tag: the SVG elements open
         --  are closed down to an HTML element or an integration point.
         procedure Break_Out is
            --  Those left unopened above an HTML element or an
            --  integration point are SVG elements, closed.
            Bound : constant Natural :=
              Natural'Max (Last_Of (HTML_At), Innermost_Integration);
            S     : Natural := Natural (Stack.Length);
         begin
            if Bound = 0 then
               --  Down to the innermost HTML element or integration point.
               S := Natural'Max (Last_HTML, Last_Integration);
               --  The svg's source closed before what is open in it goes.
               if SVG_Root /= 0 and then S < SVG_Position then
                  Finish_SVG (I - 1, Closed => False);
               end if;
            end if;
            Pop_Unopened_To (Bound + 1);
            if Bound = 0 and then S < Natural (Stack.Length) then
               Pop_To (S + 1, I - 1);
            end if;
         end Break_Out;

         --  HTML's "any other end tag" in foreign content: the innermost
         --  open element named Name (ASCII case-insensitively), searched
         --  through SVG elements alone, is closed with all inside it; the
         --  outermost svg's own end tag, ending at Tag_Last, closes its
         --  source. False when the search reaches an HTML element, whose
         --  rules then take the tag.
         function End_Foreign (Name : String; Tag_Last : Positive) return Boolean is
         begin
            if not Unopened.Is_Empty then
               declare
                  Found : constant Natural := Innermost (Left_SVG, Name);
                  Bound : constant Natural := Last_Of (HTML_At);
               begin
                  if Found > Bound then
                     Pop_Unopened_To (Found);
                     return True;
                  elsif Bound > 0 then
                     return False;
                  end if;
               end;
            end if;
            --  The innermost SVG element open of that name, unless an HTML
            --  element is open inside it.
            declare
               Found : constant Natural := Innermost (Open_SVG, Name);
            begin
               if Found > Last_HTML then
                  declare
                     Idx : constant Positive := Positive (Stack.Element (Found));
                  begin
                     Pop_To (Found, (if Idx = SVG_Root then Tag_Last else I - 1),
                             Closed => Idx = SVG_Root);
                     Clear_Unopened;
                     return True;
                  end;
               end if;
            end;
            return False;
         end End_Foreign;

         --  HTML's "any other start tag" in foreign content: an SVG
         --  element, its name and attributes adjusted.
         procedure Start_Foreign (Raw_Tag, Name : String) is
            Tag          : constant String := SVG_Tag_Name (Name);
            Text         : Unbounded_String;
            Self_Closing : Boolean;
         begin
            Read_Foreign_Tag (Raw_Tag, Text, Self_Closing, Source_NULs);
            if Full then
               null;
            elsif Has_Room then
               declare
                  Idx : constant Positive :=
                    Append_Element_Node
                      (Self, Current_Parent, Tag, Attributes_Of (To_String (Text), Text),
                       SVG_Namespace);
               begin
                  if not Self_Closing then
                     Push (Idx, Raw_Tag_Name (Raw_Tag, Source_NULs));
                     if Tag = "style" then
                        Open_SVG_Style (Idx);
                     end if;
                  end if;
               end;
            elsif not Self_Closing then
               Push_Unopened (Name, Raw_Tag_Name (Raw_Tag, Source_NULs), SVG => True);
            end if;
         end Start_Foreign;

         --  A tag in foreign content, by HTML's "rules for parsing tokens
         --  in foreign content": True when done with; False when HTML's
         --  own rules take it, after a breakout tag has closed the SVG
         --  elements open, or an end tag has found none of its name.
         --  Inside an integration point, a start tag is HTML's.
         function Foreign_Token
           (Raw_Tag, Name : String; Closing : Boolean; Tag_Last : Positive) return Boolean is
         begin
            if not Current_Is_SVG or else (not Closing and then Current_Is_Integration) then
               return False;
            elsif (if Closing then Name = "br" or else Name = "p" else Breaks_Out (Name, Raw_Tag)) then
               Break_Out;
               return False;
            elsif Closing then
               return End_Foreign (Name, Tag_Last);
            else
               Start_Foreign (Raw_Tag, Name);
               return True;
            end if;
         end Foreign_Token;
      begin
         while I <= Source'Last loop
            exit when Full;
            if Source (I) /= '<' then
               I := I + 1;
            else
               if I > Text_Start then
                  Flush_Text (I - 1);
               end if;

               if I + 3 <= Source'Last and then Source (I + 1 .. I + 3) = "!--" then
                  declare
                     Comment_End : constant Natural := Fix.Index (Source, "-->", From => I + 4);
                  begin
                     if Comment_End = 0 then
                        exit;
                     end if;

                     I := Comment_End + 3;
                     Text_Start := I;
                  end;

               --  CDATA, where the adjusted current node is an SVG
               --  element: text as written, to its ]]> or the end.
               elsif I + 8 <= Source'Last and then Source (I + 1 .. I + 8) = "![CDATA["
                 and then Current_Is_SVG
               then
                  declare
                     Close : constant Natural :=
                       (if I + 9 > Source'Last then 0
                        else Fix.Index (Source, "]]>", From => I + 9));
                     Last  : constant Natural := (if Close = 0 then Source'Last else Close - 1);
                  begin
                     if Last >= I + 9 and then not Lost then
                        Append_Text (Self, Current_Parent, Source (I + 9 .. Last),
                                     Foreign => not Current_Is_Integration,
                                     NULs    => Source_NULs);
                     end if;
                     I := (if Close = 0 then Source'Last + 1 else Close + 3);
                     Text_Start := I;
                  end;
               else
                  declare
                     --  A declaration or processing instruction ends at
                     --  its first >, quotes or not, as a bogus comment.
                     End_Pos : Natural :=
                       (if I + 1 <= Source'Last and then Source (I + 1) in '!' | '?'
                        then Fix.Index (Source, ">", From => I + 1)
                        else Find_Tag_End (Source, I + 1));
                  begin
                     if End_Pos = 0 then
                        End_Pos := Fix.Index (Source, ">", From => I + 1);
                     end if;

                     if End_Pos = 0 then
                        Add_Text (I, Source'Last);
                        exit;
                     elsif End_Pos <= I + 1 then
                        I := End_Pos + 1;
                        Text_Start := I;
                     else
                        declare
                           Raw_Tag      : String renames Source (I + 1 .. End_Pos - 1);
                           Name         : constant String := Extract_Tag_Name (Raw_Tag, Source_NULs);
                           Closing      : constant Boolean := Is_Closing_Tag (Raw_Tag);
                           Consumed_Tag : Boolean := False;
                           Was_Foreign  : Boolean := False;
                        begin
                           if Name'Length > 0 and then Name (Name'First) not in '!' | '?'
                             and then Before_Body
                           then
                              Before_Body_Tag (Name, Closing);
                           end if;

                           if Name'Length = 0 then
                              Add_Text (I, End_Pos);

                           --  A declaration (a doctype) or a processing
                           --  instruction is no element.
                           elsif Name (Name'First) = '!' or else Name (Name'First) = '?' then
                              null;

                           elsif Foreign_Token (Raw_Tag, Name, Closing, End_Pos) then
                              Was_Foreign := True;

                           --  HTML's tree builder makes one html, head and
                           --  body element: their start tags met again add
                           --  their attributes, or are ignored, and their
                           --  end tags close nothing (what follows </body>
                           --  is the body's).
                           elsif Name = "html" and then not Closing then
                              Merge_Attributes (Html_Held, Raw_Tag);
                           elsif Name = "head" and then not Closing then
                              if Head_Open and then not Head_Tag_Seen
                                and then Current_Parent = Head
                              then
                                 Head_Attributes (Raw_Tag);
                              end if;
                              Head_Tag_Seen := True;
                           --  In head's template or the like, a body start
                           --  tag is ignored.
                           elsif Name = "body" and then not Closing then
                              if Self.Doc.Body_Element /= 0 then
                                 Merge_Attributes (Body_Held, Raw_Tag);
                              elsif Before_Body then
                                 Start_Body (Raw_Tag);
                              end if;
                           elsif Closing
                             and then (Name = "html" or else Name = "head" or else Name = "body")
                           then
                              null;

                           elsif Name = "style" and then not Closing then
                              declare
                                 Close_Pos : constant Natural :=
                                   Index_Folded (Source, "</style>", From => End_Pos + 1);
                              begin
                                 if Close_Pos = 0 then
                                    if End_Pos + 1 <= Source'Last then
                                       Append_Sheet (Source (End_Pos + 1 .. Source'Last), "", "");
                                    end if;
                                    exit;
                                 end if;

                                 if Close_Pos > End_Pos + 1 then
                                    Append_Sheet (Source (End_Pos + 1 .. Close_Pos - 1), "", "");
                                 end if;

                                 I := Close_Pos + 8;
                                 Text_Start := I;
                                 Consumed_Tag := True;
                              end;

                           --  A script's text is code and a title's is not
                           --  page content: neither is parsed or shown.
                           elsif (Name = "script" or else Name = "title")
                             and then not Closing
                           then
                              declare
                                 Close_Pos : constant Natural :=
                                   Index_Folded (Source, "</" & Name, From => End_Pos + 1);
                                 Gt : constant Natural :=
                                   (if Close_Pos = 0 then 0
                                    else Fix.Index (Source, ">", From => Close_Pos));
                              begin
                                 --  Unclosed: the rest of the source is its text.
                                 if Close_Pos = 0 or else Gt = 0 then
                                    Text_Start := Source'Last + 1;
                                    exit;
                                 end if;
                                 I := Gt + 1;
                                 Text_Start := I;
                                 Consumed_Tag := True;
                              end;

                           elsif Name = "link" and then not Closing then
                              declare
                                 Rel   : constant String := Lower (Extract_Attribute (Raw_Tag, "rel"));
                                 Href  : constant String := Extract_Attribute (Raw_Tag, "href");
                                 Media : constant String := Extract_Attribute (Raw_Tag, "media");
                              begin
                                 --  A sheet whose media cannot depend on the
                                 --  view's size, and does not match, print
                                 --  most often, is not fetched, nor one whose
                                 --  media could break out of the block that
                                 --  wraps it. The rest stay under their
                                 --  query, for a resize to answer again.
                                 if Rel = "stylesheet" and then Href'Length > 0
                                   and then Adi.CSS_Imports.Plain_Media (Media)
                                   and then (Media = ""
                                             or else Sized_Query (Media)
                                             or else Adi.CSS_Media.Matches
                                                       (Media, Media_Viewport (Self)))
                                 then
                                    declare
                                       CSS_Text : constant String := Load_Text_Resource (Self, Href);
                                    begin
                                       if CSS_Text'Length > 0 then
                                          Append_Sheet (CSS_Text, Href, Media);
                                       else
                                          Adi.Log.Debug ("Html_View: stylesheet not available yet: "
                                                         & Href (Href'First .. Natural'Min (Href'Last, Href'First + 79)));
                                       end if;
                                    end;
                                 end if;
                              end;

                           elsif Name = "br" and then not Closing then
                              if not Lost then
                                 Append_Break_Node (Self, Current_Parent);
                              end if;

                           --  An svg element: an image drawn from its
                           --  source when outside any other, its content
                           --  foreign.
                           elsif Name = "svg" and then not Closing then
                              declare
                                 Text         : Unbounded_String;
                                 Self_Closing : Boolean;
                                 Outermost    : constant Boolean := not Under_SVG (Self, Current_Parent);
                              begin
                                 Read_Foreign_Tag (Raw_Tag, Text, Self_Closing, Source_NULs);
                                 if Full then
                                    null;
                                 elsif Has_Room then
                                    declare
                                       Attrs : Element_Attributes := Attributes_Of (To_String (Text), Text);
                                       Idx   : Positive;
                                    begin
                                       if Outermost and then Self_Closing then
                                          Attrs.Svg_Source_Attr := To_Unbounded_String (Empty_SVG);
                                       end if;
                                       Idx := Append_Element_Node
                                         (Self, Current_Parent, Name, Attrs, SVG_Namespace);
                                       if not Self_Closing then
                                          Push (Idx, Raw_Tag_Name (Raw_Tag, Source_NULs));
                                          if Outermost then
                                             SVG_Root := Idx;
                                             SVG_First := I;
                                             SVG_Position := Natural (Stack.Length);
                                          end if;
                                       end if;
                                    end;
                                 elsif not Self_Closing then
                                    Push_Unopened (Name, Raw_Tag_Name (Raw_Tag, Source_NULs), SVG => True);
                                 end if;
                              end;

                           --  The closing tag of an element left unopened past
                           --  Max_Depth closes it, and those left unopened
                           --  inside it, but nothing that is open; that of
                           --  an open element closes it, and all inside.
                           elsif Closing then
                              declare
                                 Unopened_At, Stack_At : Natural;
                              begin
                                 Find_HTML_End (Name, Unopened_At, Stack_At);
                                 if Unopened_At > 0 then
                                    Pop_Unopened_To (Unopened_At);
                                 elsif Stack_At > 1 then
                                    Pop_To (Stack_At, I - 1);
                                    --  What was left unopened sat inside them.
                                    Clear_Unopened;
                                 end if;
                              end;

                           else
                              --  Implied close: a start tag closes the open element
                              --  it cannot sit in, within its scope: an li the
                              --  open li in its list, a cell the open cell in its
                              --  row, a row the open row in its table section, a
                              --  section the open section in its table.
                              --  Inside elements left unopened, it closes
                              --  among them alone. An SVG element, an
                              --  integration point, bounds the scope.
                              if Implied_Scope (Name) /= "" and then not Unopened.Is_Empty then
                                 declare
                                    Target : constant Natural :=
                                      Innermost_Of (Left_HTML, Implied_Targets (Name));
                                    Bound  : constant Natural :=
                                      Natural'Max (Innermost_Of (Left_HTML, Implied_Scope (Name)),
                                                   Last_Of (SVG_At));
                                 begin
                                    if Target > Bound then
                                       Pop_Unopened_To (Target);
                                    end if;
                                 end;

                              elsif Implied_Scope (Name) /= "" then
                                 --  The innermost target open, unless an
                                 --  element bounding its scope, or an SVG
                                 --  element, is open inside it (none is
                                 --  when it is the current node).
                                 declare
                                    Target : constant Natural :=
                                      Innermost_Of (Open_HTML, Implied_Targets (Name));
                                 begin
                                    if Target > Last_SVG
                                      and then (Target = Natural (Stack.Length)
                                                or else Target >= Innermost_Of (Open_HTML, Implied_Scope (Name)))
                                    then
                                       Pop_To (Target, I - 1);
                                    end if;
                                 end;
                              end if;

                              --  The first refresh whose content parses
                              --  is the document's, but for one in
                              --  inert content or what HTML reads as
                              --  text.
                              if Name = "meta" and then not Self.Doc.Refresh.Present
                                and then Adi.HTML_Refresh.Is_Refresh
                                           (Extract_Attribute (Raw_Tag, "http-equiv"))
                                and then not Inside_Inert
                              then
                                 Self.Doc.Refresh :=
                                   Adi.HTML_Refresh.Parse (Extract_Attribute (Raw_Tag, "content"));
                              end if;

                              declare
                                 Attrs : constant Element_Attributes :=
                                   Attributes_Of (Raw_Tag, To_Unbounded_String (Attribute_Text (Raw_Tag, Source_NULs)));
                                 New_Node_Idx : Positive;
                              begin
                                 --  Past Max_Depth an element is not opened;
                                 --  its text goes to the deepest one open.
                                 if Full then
                                    null;
                                 elsif Has_Room then
                                    New_Node_Idx :=
                                      Append_Element_Node
                                        (Self,
                                         Parent => Natural (Current_Parent),
                                         Tag    => Name,
                                         Attrs  => Attrs);

                                    if not Is_Self_Closing (Raw_Tag, Name) then
                                       Push (New_Node_Idx, Raw_Tag_Name (Raw_Tag, Source_NULs));
                                    end if;
                                    if Self.Doc.Nodes (New_Node_Idx).In_SVG then
                                       null;
                                    elsif Name = "table" and then not Self.Doc.Has_Cell_Hints then
                                       declare
                                          Raw : constant String := To_String (Attrs.Raw_Attrs);
                                          Padded, Bordered : Boolean;
                                          Unused_P : constant String :=
                                            Find_Attribute (Raw, "cellpadding", Padded);
                                          Unused_B : constant String :=
                                            Find_Attribute (Raw, "border", Bordered);
                                          pragma Unreferenced (Unused_P, Unused_B);
                                       begin
                                          Self.Doc.Has_Cell_Hints := Padded or else Bordered;
                                       end;
                                    end if;
                                 elsif not Is_Self_Closing (Raw_Tag, Name) then
                                    Push_Unopened (Name, Raw_Tag_Name (Raw_Tag, Source_NULs), SVG => False);
                                 end if;
                              end;
                           end if;

                           if not Consumed_Tag then
                              I := End_Pos + 1;

                              --  HTML drops one newline right after the start
                              --  tag of pre, listing and textarea.
                              if not Closing and then not Was_Foreign
                                and then (Name = "pre" or else Name = "listing"
                                          or else Name = "textarea")
                                and then I <= Source'Last
                              then
                                 if Source (I) = ASCII.LF then
                                    I := I + 1;
                                 elsif Source (I) = ASCII.CR then
                                    I := I + 1;
                                    if I <= Source'Last and then Source (I) = ASCII.LF then
                                       I := I + 1;
                                    end if;
                                 end if;
                              end if;

                              Text_Start := I;
                           end if;
                        end;
                     end if;
                  end;
               end if;
            end if;
         end loop;

         if Text_Start <= Source'Last then
            Flush_Text (Source'Last);
         end if;

         --  An svg still open at the end: its source is what was read.
         if SVG_Root /= 0 then
            Finish_SVG (Natural'Min (I - 1, Source'Last), Closed => False);
         end if;
      end;

      Finish_Html_Body;
      if Adi.Build_Profile.Is_Development then
         Check_Open_Names;
         Check_Unopened_Names;
      end if;

      --  The body's link attribute colours every link.
      if Self.Doc.Body_Element /= 0 then
         declare
            Found : Boolean;
            Text  : constant String :=
              Find_Attribute
                (To_String (Self.Doc.Nodes (Self.Doc.Body_Element).Attrs.Raw_Attrs), "link", Found);
            Col   : Color_Value;
         begin
            if Found and then Legacy_Color (Text, Col) then
               Self.Doc.Link_Color := Set (Col);
            end if;
         end;
      end if;

      Place_SVG_Sheets;
      Find_Details (Self);
      Note_Directions (Self);
      Work.Fix_Budget (Self, Length (Self.Default_Closed) + Length (CSS_Buffer));
      Load_Combined_CSS (Self, To_String (CSS_Buffer));
      Work.End_Load (Self);
      if Adi.Build_Profile.Is_Development and then Self.Test_Fault = Loading then
         raise Constraint_Error with "Html_View test fault";
      end if;
   end Parse_HTML;

   function Details_Of_Summary (Self : Html_View; Index : Positive) return Natural is
   begin
      if Self.Doc.Details.Is_Empty or else Index > Natural (Self.Doc.Nodes.Length) then
         return 0;
      end if;
      declare
         Parent   : constant Natural := Self.Doc.Nodes (Index).Parent;
         Position : constant Details_Maps.Cursor :=
           (if Parent = 0 then Details_Maps.No_Element else Self.Doc.Details.Find (Parent));
      begin
         return (if Details_Maps.Has_Element (Position)
                   and then Details_Maps.Element (Position).Summary = Index
                 then Parent else 0);
      end;
   end Details_Of_Summary;

end Adi.Widget.Html_View.Parser;
