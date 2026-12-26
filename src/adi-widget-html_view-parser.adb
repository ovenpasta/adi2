--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Indefinite_Ordered_Maps;
with Ada.Containers.Vectors;
with Ada.Strings.Fixed;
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

   --  The names Name_Less compared since Names_Compared was cleared. An
   --  operation on Name_Maps runs no code of the application's, only
   --  Name_Less, so another parse (a resource callback setting a view's
   --  document) starts only between operations; a parser clears the
   --  count before each operation and reads it after.
   Names_Compared : Natural := 0;

   --  Whether Left sorts before Right, two names of elements on the
   --  stack: counted.
   function Name_Less (Left, Right : String) return Boolean is
   begin
      if Names_Compared < Natural'Last then
         Names_Compared := Names_Compared + 1;
      end if;
      return Left < Right;
   end Name_Less;

   --  The elements on a parser's stack whose names HTML_Tag does not have,
   --  HTML or SVG, filed by name, in ASCII lower case: the place of the
   --  innermost of that name. A red-black tree ordered by name, so a
   --  look-up, an insertion or a removal compares at most
   --  2 log2 (N + 1) + 1 of the N names filed, each comparison reading at
   --  most the shorter name. A name leaves when its last element closes.
   package Name_Maps is new Ada.Containers.Indefinite_Ordered_Maps
     (Key_Type => String, Element_Type => Positive, "<" => Name_Less);

   --  Those whose names it has: the place of the innermost, 0 for none.
   type Tag_Places is array (HTML_Tag) of Natural;

   --  What a self-closed outermost <svg/> draws from.
   Empty_SVG : constant String := "<svg xmlns=""http://www.w3.org/2000/svg""></svg>";

   --  An SVG element HTML's parser reads the content of as HTML.
   function Is_Integration_Point (Name : String) return Boolean is
     (Name = "foreignObject" or else Name = "desc" or else Name = "title");

   --  What the tree builder asks the stack of open elements for the
   --  innermost of: an HTML or an SVG element, an integration point; an
   --  element of HTML's special category, or one that stops the search of
   --  an li, dd or dt start tag; one that bounds a scope; one that sets
   --  the insertion mode; a p, a template.
   type Open_Group is
     (Any_HTML, Any_SVG, Integration, Special, Item_Bound, Scope, List_Scope, Button_Scope,
      Table_Scope, Mode_Setter, Paragraph, Heading, Template);

   function Belongs (Tag : HTML_Tag; Group : Open_Group) return Boolean is
     (case Group is
         when Any_HTML     => True,
         when Any_SVG | Integration => False,
         when Special      =>
           Tag /= Tag_Dialog and then
           Tag in Block_Tag | Heading_Tag | Void_Tag | Text_Tag | Table_Part_Tag
                | Tag_Applet | Tag_Body | Tag_Button | Tag_Dd | Tag_Dt | Tag_Form | Tag_Frame
                | Tag_Frameset | Tag_Head | Tag_Html | Tag_Li | Tag_Marquee | Tag_Noscript | Tag_Object
                | Tag_P | Tag_Plaintext | Tag_Select | Tag_Table | Tag_Template,
         when Item_Bound   =>
           Tag not in Tag_Address | Tag_Div | Tag_P and then Belongs (Tag, Special),
         when Scope        =>
           Tag in Cell_Tag | Tag_Applet | Tag_Caption | Tag_Html | Tag_Marquee | Tag_Object
                | Tag_Select | Tag_Table | Tag_Template,
         when List_Scope   => Tag in Tag_Ol | Tag_Ul or else Belongs (Tag, Scope),
         when Button_Scope => Tag = Tag_Button or else Belongs (Tag, Scope),
         when Table_Scope  => Tag in Tag_Html | Tag_Table | Tag_Template,
         when Mode_Setter  =>
           Tag in Table_Part_Tag | Tag_Html | Tag_Head | Tag_Body | Tag_Table | Tag_Template,
         when Paragraph    => Tag = Tag_P,
         when Heading      => Tag in Heading_Tag,
         when Template     => Tag = Tag_Template);

   --  The elements whose content the list of active formatting elements
   --  marks off; and those of a table whose stray content is moved out.
   subtype Marker_Tag is HTML_Tag
     with Static_Predicate =>
       Marker_Tag in Cell_Tag | Tag_Caption | Tag_Applet | Tag_Marquee | Tag_Object | Tag_Template;
   subtype Table_Context_Tag is HTML_Tag
     with Static_Predicate => Table_Context_Tag in Tag_Table | Row_Group_Tag | Tag_Tr;

   type Group_Set is array (Open_Group) of Boolean;
   Groups_Of : constant array (HTML_Tag) of Group_Set :=
     [for Tag in HTML_Tag => [for Group in Open_Group => Belongs (Tag, Group)]];
   SVG_Groups : constant Group_Set := [Any_SVG => True, others => False];
   Integration_Groups : constant Group_Set :=
     [Any_SVG | Integration | Special | Item_Bound | Scope | List_Scope | Button_Scope => True,
      others => False];

   type Group_Places is array (Open_Group) of Natural;

   --  An element on the stack of open elements.
   type Open_Element is record
      --  Its node; 0 for one past Max_Depth, left unopened but waiting
      --  for its end.
      Node   : Natural := 0;
      --  Unknown for an SVG element too.
      Tag    : HTML_Tag := Unknown;
      Groups : Group_Set := [others => False];
      --  Its name as written, in the source; empty for one it implies.
      Raw_First : Positive := 1;
      Raw_Last  : Natural := 0;
      --  The place of the next one below it of the same name, of HTML's
      --  or SVG's as it is.
      Below  : Natural := 0;
      --  How many elements taken off the stack (Remove) still hold it.
      Around : Natural := 0;
      --  By group, the place of the innermost, itself included, 0 for
      --  none.
      Innermost : Group_Places := [others => 0];
   end record;

   package Open_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Open_Element);

   --  An entry of the list of active formatting elements: an element's
   --  node and its place when it was opened, or a marker, Node 0.
   type Active_Element is record
      Node  : Natural := 0;
      Tag   : HTML_Tag := Unknown;
      Place : Natural := 0;
   end record;

   package Active_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Active_Element);

   --  Of a formatting element written again and again, how many the list
   --  keeps, and the adoption agency algorithm's two loops: HTML's.
   Max_Alike       : constant := 3;
   Adoption_Rounds : constant := 8;
   Adopted_Inner   : constant := 3;

   --  Node Index is an svg element's content: under an SVG element, or an
   --  SVG element itself.
   function Under_SVG (Self : Html_View; Index : Positive) return Boolean is
     (Self.Doc.Nodes (Index).Namespace = SVG_Namespace or else Self.Doc.Nodes (Index).In_SVG);

   --  An element's attributes: Text, its start tag's text after its name,
   --  and those the view reads, the first of each name.
   function Attributes_Of (Text : Unbounded_String) return Element_Attributes is
      Result : Element_Attributes := (Raw_Attrs => Text, others => Null_Unbounded_String);
      Raw    : constant String := To_String (Text);

      type Read_Attribute is
        (Id, Class, Style, Href, Src, Alt, Value, Start, Width, Height);
      Seen : array (Read_Attribute) of Boolean := [others => False];

      procedure Take (Key : String; First : Positive; Last : Natural; Stop : out Boolean) is
         procedure Set (Which : Read_Attribute; Field : in out Unbounded_String) is
         begin
            if not Seen (Which) then
               Seen (Which) := True;
               Field := To_Unbounded_String (Decode_Entities (Raw (First .. Last), In_Attribute => True));
            end if;
         end Set;
      begin
         Stop := False;
         if Key = "id" then
            Set (Id, Result.Id_Attr);
         elsif Key = "class" then
            Set (Class, Result.Class_Attr);
         elsif Key = "style" then
            Set (Style, Result.Style_Attr);
         elsif Key = "href" then
            Set (Href, Result.Href_Attr);
         elsif Key = "src" then
            Set (Src, Result.Src_Attr);
         elsif Key = "alt" then
            Set (Alt, Result.Alt_Attr);
         elsif Key = "value" then
            Set (Value, Result.Value_Attr);
         elsif Key = "start" then
            Set (Start, Result.Start_Attr);
         elsif Key = "width" then
            Set (Width, Result.Width_Attr);
         elsif Key = "height" then
            Set (Height, Result.Height_Attr);
         end if;
      end Take;
   begin
      Scan_Attributes (Raw, Take'Access);
      return Result;
   end Attributes_Of;

   --  The positions of element Parent's children from the From-th on set
   --  again, each charged.
   procedure Number_Children (Self : in out Html_View; Parent, From : Positive) is
      Kids : Node_Index_Vectors.Vector renames Self.Doc.Nodes.Constant_Reference (Parent).Children;
   begin
      for K in From .. Kids.Last_Index loop
         Work.Charge (Self.Doc, Parse_Phase, 1);
         Self.Doc.Nodes.Reference (Kids (K)).Position := K;
      end loop;
   end Number_Children;

   --  Child, in no element, becomes a child of element Parent: the last,
   --  or the one before its child Before, 0 for none.
   procedure Attach (Self : in out Html_View; Parent, Child : Positive; Before : Natural := 0) is
      Position : Positive;
   begin
      if Before = 0 then
         --  In place: a copy of the parent would copy all its children.
         declare
            Kids : Node_Index_Vectors.Vector renames Self.Doc.Nodes.Reference (Parent).Children;
         begin
            Kids.Append (Child);
            Position := Kids.Last_Index;
         end;
         Self.Doc.Nodes.Reference (Child).Position := Position;
      else
         Position := Self.Doc.Nodes (Before).Position;
         Self.Doc.Nodes.Reference (Parent).Children.Insert (Position, Child);
         Number_Children (Self, Parent, Position);
      end if;
      Self.Doc.Nodes.Reference (Child).Parent := Parent;
   end Attach;

   procedure Detach (Self : in out Html_View; Child : Positive) is
      Parent   : constant Natural := Self.Doc.Nodes (Child).Parent;
      Position : constant Natural := Self.Doc.Nodes (Child).Position;
   begin
      if Parent /= 0 then
         Self.Doc.Nodes.Reference (Parent).Children.Delete (Position);
         Number_Children (Self, Parent, Position);
         Self.Doc.Nodes.Reference (Child).Parent := 0;
      end if;
   end Detach;

   --  A new element, under Parent before its child Before (Attach), or
   --  in no element for Parent 0.
   function Append_Element_Node
     (Self   : in out Html_View;
      Parent : Natural;
      Tag    : String;
      Attrs  : Element_Attributes;
      Space  : Node_Namespace := HTML_Namespace;
      Before : Natural := 0) return Positive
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
         Attach (Self, Parent, Idx, Before);
      end if;
      return Idx;
   end Append_Element_Node;

   --  The characters of Text, its character references decoded when
   --  Decode, its NULs U+FFFD in foreign content (Foreign) and dropped in
   --  HTML's. NULs False: Text holds none.
   function Characters
     (Text : String; Foreign, Decode : Boolean; NULs : Boolean) return Unbounded_String is
     (To_Unbounded_String
        (if Decode then Decode_Entities (Text, Drop_NUL => not Foreign)
         elsif not NULs or else not Has_NUL (Text) then Text
         elsif Foreign then NUL_Replaced (Text)
         else NUL_Dropped (Text)));

   --  A text node of Text, none for none, placed as Attach places it.
   procedure Append_Text
     (Self   : in out Html_View;
      Parent : Positive;
      Text   : Unbounded_String;
      Before : Natural := 0) is
   begin
      if Length (Text) = 0 or else Natural (Self.Doc.Nodes.Length) >= Max_Document_Nodes then
         return;
      end if;
      Work.Charge (Self.Doc, Node_Phase, 1);
      Self.Doc.Nodes.Append
        (New_Item =>
           Node'
             (Kind      => Text_Node,
              Parent    => Parent,
              Position  => 0,
              Generated => False,
              Namespace => HTML_Namespace,
              In_SVG    => Under_SVG (Self, Parent),
              Text      => Text));
      Attach (Self, Parent, Self.Doc.Nodes.Last_Index, Before);
   end Append_Text;

   procedure Append_Break_Node (Self : in out Html_View; Parent : Positive; Before : Natural) is
   begin
      if Natural (Self.Doc.Nodes.Length) >= Max_Document_Nodes then
         return;
      end if;
      Work.Charge (Self.Doc, Node_Phase, 1);
      Self.Doc.Nodes.Append
        (New_Item =>
           Node'
             (Kind      => Break_Node,
              Parent    => Parent,
              Position  => 0,
              Generated => False,
              Namespace => HTML_Namespace,
              In_SVG    => Under_SVG (Self, Parent)));
      Attach (Self, Parent, Self.Doc.Nodes.Last_Index, Before);
   end Append_Break_Node;

   --  The nodes numbered in document order, as they are but for those
   --  placed before others or moved: a node before its content, and that
   --  before what follows it. The view takes that order for granted.
   procedure Order_Nodes (Self : in out Html_View) is
      Nodes          : Node_Vectors.Vector renames Self.Doc.Nodes;
      Ordered        : Node_Vectors.Vector;
      --  The nodes by their new numbers, and the new numbers by node;
      --  and those to visit, last first.
      Order, New_Of, Todo : Node_Index_Vectors.Vector;
   begin
      Work.Charge (Self.Doc, Parse_Phase, Natural (Nodes.Length));
      New_Of.Set_Length (Nodes.Length);
      Todo.Append (1);
      while not Todo.Is_Empty loop
         declare
            N : constant Positive := Todo.Last_Element;
         begin
            Todo.Delete_Last;
            Order.Append (N);
            New_Of.Replace_Element (N, Order.Last_Index);
            if Nodes (N).Kind = Element_Node then
               for Child of reverse Nodes.Constant_Reference (N).Children loop
                  Todo.Append (Child);
               end loop;
            end if;
         end;
      end loop;
      Ordered.Reserve_Capacity (Nodes.Length);
      for N of Order loop
         declare
            Parent : constant Natural := Nodes (N).Parent;
            Kids   : Node_Index_Vectors.Vector;
         begin
            if Nodes (N).Kind = Element_Node then
               Kids.Move (Nodes.Reference (N).Children);
               for Child of Kids loop
                  Child := New_Of (Child);
               end loop;
            end if;
            Ordered.Append (Nodes (N));
            Ordered.Reference (Ordered.Last_Index).Parent := (if Parent = 0 then 0 else New_Of (Parent));
            if Ordered.Last_Element.Kind = Element_Node then
               Ordered.Reference (Ordered.Last_Index).Children.Move (Kids);
            end if;
         end;
      end loop;
      Nodes.Move (Ordered);
      if Self.Doc.Body_Element /= 0 then
         Self.Doc.Body_Element := New_Of (Self.Doc.Body_Element);
      end if;
   end Order_Nodes;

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
      --  HTML's stack of open elements, html first: Opened of them, then
      --  those left unopened past Max_Depth, waiting for their end.
      Open   : Open_Vectors.Vector;
      Opened : Natural := 0;
      --  They are filed by name, HTML's and SVG's apart: the place of the
      --  innermost of each, for an end tag to find what it closes.
      Tags_Open  : Tag_Places := [others => 0];
      HTML_Names, SVG_Names : Name_Maps.Map;
      --  HTML's list of active formatting elements. Those after its last
      --  marker were all open when the last was added, so they are at
      --  most Max_Depth.
      Active     : Active_Vectors.Vector;
      CSS_Buffer : Unbounded_String := Null_Unbounded_String;
      --  What the document's imports have spent of their limits.
      Imports    : Adi.CSS_Imports.Budget;
      --  The svg element open outside any other, or 0; where its start
      --  tag begins in Source, and its place on Open.
      SVG_Root     : Natural := 0;
      SVG_First    : Positive := 1;
      SVG_Position : Natural := 0;
      --  The head element (the html element is node 1), and whether
      --  nothing that belongs in it has been met, its start tag among it.
      Head        : Natural := 0;
      Before_Head : Boolean := True;
      --  A node was placed before another, or moved: Order_Nodes is due.
      Out_Of_Order : Boolean := False;
      --  HTML's form element pointer.
      Form        : Natural := 0;
      --  Where the token being read starts in Source, and a start tag's
      --  name ends.
      Token_First : Positive := Source'First;
      Name_Last   : Natural := 0;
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

      --  The document holds Max_Document_Nodes: nothing more is read.
      function Full return Boolean is
        (Natural (Self.Doc.Nodes.Length) >= Max_Document_Nodes);

      --  Entries read finding what a tag closes, charged to the pass
      --  (Work.Parse_Phase).
      procedure Visit (Entries : Natural := 1) with Inline is
      begin
         Work.Charge (Self.Doc, Parse_Phase, Entries);
      end Visit;

      --  The names the operation on HTML_Names or SVG_Names just done
      --  compared, each read; Names_Compared cleared before it.
      procedure Read_Compared is
         Compared : constant Natural := Names_Compared;
      begin
         Names_Compared := 0;
         Visit (Compared);
      end Read_Compared;

      --  The current node's place, and what is there: copies, so no call
      --  holds a reference into the stack.
      function Top return Natural is (Natural (Open.Length));
      function Tag_At (Place : Positive) return HTML_Tag is (Open.Constant_Reference (Place).Tag);
      function Node_At (Place : Positive) return Natural is (Open.Constant_Reference (Place).Node);
      function Below_At (Place : Positive) return Natural is (Open.Constant_Reference (Place).Below);
      function Around_At (Place : Positive) return Natural is (Open.Constant_Reference (Place).Around);
      function In_Group (Place : Positive; Group : Open_Group) return Boolean is
        (Open.Constant_Reference (Place).Groups (Group));
      function Current_Tag return HTML_Tag is (Tag_At (Top));

      --  The innermost element in Group at Place or below it, of all by
      --  default, open or left unopened: its place, 0 for none.
      function Last (Group : Open_Group; Place : Positive) return Natural is
        (Open.Constant_Reference (Place).Innermost (Group));
      function Last (Group : Open_Group) return Natural is (Last (Group, Top));

      --  The element at Place's name as its start tag spells it, or, for
      --  one it implies or opened again, its node's; and in the case the
      --  tables file it under.
      function Spelled (Place : Positive) return String is
         E : constant Open_Element := Open (Place);
      begin
         if E.Raw_Last >= E.Raw_First then
            return (if Source_NULs then NUL_Replaced (Source (E.Raw_First .. E.Raw_Last))
                    else Source (E.Raw_First .. E.Raw_Last));
         elsif E.Tag /= Unknown then
            return Name_Of (E.Tag);
         end if;
         return To_String (Self.Doc.Nodes.Constant_Reference (E.Node).Tag_Name);
      end Spelled;

      function Is_SVG (Place : Positive) return Boolean is (In_Group (Place, Any_SVG));

      function Filed_Name (Place : Positive) return String is (ASCII_Lower (Spelled (Place)));

      --  The innermost element of Names named Name, in ASCII lower case:
      --  its place, 0 for none. The look-up read, and each name it
      --  compares.
      function Named (Names : Name_Maps.Map; Name : String) return Natural is
         Position : Name_Maps.Cursor;
      begin
         Visit;
         Names_Compared := 0;
         Position := Names.Find (Name);
         Read_Compared;
         return (if Name_Maps.Has_Element (Position) then Name_Maps.Element (Position) else 0);
      end Named;

      --  The innermost HTML element of Tag, or, of an Unknown one, named
      --  Name: its place, 0 for none.
      function Innermost (Tag : HTML_Tag; Name : String := "") return Natural is
        (if Tag = Unknown then Named (HTML_Names, Name) else Tags_Open (Tag));

      --  The element at Place filed in Names over the one of its name
      --  filed before it, Below: the insertion read, and each name it
      --  compares.
      procedure Note (Names : in out Name_Maps.Map; Place : Positive; Below : out Natural) is
         Position : Name_Maps.Cursor;
         Inserted : Boolean;
      begin
         Visit;
         Names_Compared := 0;
         Names.Insert (Filed_Name (Place), Place, Position, Inserted);
         Read_Compared;
         Below := (if Inserted then 0 else Name_Maps.Element (Position));
         if not Inserted then
            Names.Replace_Element (Position, Place);
         end if;
      end Note;

      --  The one at Place, the innermost, out of Names.
      procedure Forget (Names : in out Name_Maps.Map; Place : Positive) is
         Position : Name_Maps.Cursor;
         Below    : constant Natural := Below_At (Place);
      begin
         Visit;
         Names_Compared := 0;
         Position := Names.Find (Filed_Name (Place));
         Read_Compared;
         if Below = 0 then
            Names.Delete (Position);
         else
            Names.Replace_Element (Position, Below);
         end if;
      end Forget;

      --  New_Element becomes the current node, filed by name.
      procedure File (New_Element : Open_Element) is
         Place : constant Positive := Top + 1;
         E     : Open_Element := New_Element;
      begin
         E.Innermost := (if Place = 1 then [others => 0] else Open (Place - 1).Innermost);
         for Group in Open_Group loop
            if E.Groups (Group) then
               E.Innermost (Group) := Place;
            end if;
         end loop;
         if E.Tag /= Unknown then
            E.Below := Tags_Open (E.Tag);
            Tags_Open (E.Tag) := Place;
            Open.Append (E);
         else
            Open.Append (E);
            if Is_SVG (Place) then
               Note (SVG_Names, Place, E.Below);
            else
               Note (HTML_Names, Place, E.Below);
            end if;
            Open.Reference (Place).Below := E.Below;
         end if;
         if E.Node > 0 then
            Opened := Place;
            if E.Node = SVG_Root then
               SVG_Position := Place;
            end if;
         end if;
      end File;

      --  The current node off the stack, nothing else done.
      procedure Unfile is
         Place : constant Positive := Top;
      begin
         if Current_Tag /= Unknown then
            Tags_Open (Current_Tag) := Below_At (Place);
         elsif Is_SVG (Place) then
            Forget (SVG_Names, Place);
         else
            Forget (HTML_Names, Place);
         end if;
         Open.Delete_Last;
         Opened := Natural'Min (Opened, Top);
      end Unfile;

      --  HTML's "clear the list of active formatting elements up to the
      --  last marker".
      procedure Clear_Active is
      begin
         while not Active.Is_Empty loop
            declare
               Marker : constant Boolean := Active.Last_Element.Node = 0;
            begin
               Active.Delete_Last;
               exit when Marker;
            end;
         end loop;
      end Clear_Active;

      --  The current node closed; a cell, caption or template with what
      --  the list holds of its content. (An object's is cleared by its
      --  end tag alone.)
      procedure Pop is
         Node : constant Natural := Node_At (Top);
         Tag  : constant HTML_Tag := Current_Tag;
      begin
         Unfile;
         if Node = 0 then
            return;
         elsif Tag in Cell_Tag | Tag_Caption | Tag_Template then
            Clear_Active;
         elsif not SVG_Styles_Open.Is_Empty
           and then SVG_Sheet_Nodes (SVG_Styles_Open.Last_Element) = Node
         then
            Close_SVG_Style;
         end if;
      end Pop;

      --  The outermost svg's source, which it is drawn from: from its
      --  start tag through Last_Read, then, unless its own end tag is
      --  there (Closed), end tags, spelled as their start tags, for the
      --  elements still open inside it.
      procedure Finish_SVG (Last_Read : Natural; Closed : Boolean) is
         Text : Unbounded_String;
      begin
         --  A NUL in it is U+FFFD, as in the tree.
         if Last_Read < SVG_First then
            null;
         elsif Source_NULs and then Has_NUL (Source (SVG_First .. Last_Read)) then
            Append (Text, NUL_Replaced (Source (SVG_First .. Last_Read)));
         else
            Append (Text, Source (SVG_First .. Last_Read));
         end if;
         if not Closed then
            for Place in reverse SVG_Position .. Top loop
               Append (Text, "</");
               Append (Text, Spelled (Place));
               Append (Text, '>');
            end loop;
         end if;
         Self.Doc.Nodes.Reference (SVG_Root).Attrs.Svg_Source_Attr := Text;
         SVG_Root := 0;
      end Finish_SVG;

      --  The elements from Place up closed, the source read up to the
      --  token being read; or, for the outermost svg's own end tag,
      --  through its end, Tag_Last.
      procedure Pop_To (Place : Positive; Tag_Last : Natural := 0) is
      begin
         if SVG_Root /= 0 and then Place <= SVG_Position then
            Finish_SVG ((if Tag_Last > 0 then Tag_Last else Token_First - 1), Closed => Tag_Last > 0);
         end if;
         while Top >= Place loop
            Pop;
         end loop;
      end Pop_To;

      --  Room for one more element inside html and those around it:
      --  Max_Depth of them, body among them.
      function Has_Room return Boolean is
        (Opened = Top and then Top + Around_At (Top) <= Max_Depth);

      --  HTML's appropriate place for inserting a node with the element
      --  opened at Place the target: in it; for one of a table's
      --  elements, when Foster, before the table it is in (foster
      --  parenting). head's content met after </head> goes in head.
      procedure Find_Place
        (Place : Positive; Foster : Boolean; Parent : out Positive; Before : out Natural)
      is
         Tag : constant HTML_Tag := Tag_At (Place);
      begin
         Parent := (if Tag = Tag_Html then Head else Node_At (Place));
         Before := 0;
         if Foster and then Tag in Table_Context_Tag then
            declare
               Table : constant Positive := Last (Table_Scope, Place);
            begin
               Parent := Node_At (Table);
               if Tag_At (Table) = Tag_Table then
                  Out_Of_Order := True;
                  Before := Parent;
                  Parent := Self.Doc.Nodes (Before).Parent;
               end if;
            end;
         end if;
      end Find_Place;

      --  An element named Name inserted for a start tag, its name written
      --  at Raw_First .. Raw_Last, and, but for a Leaf, made the current
      --  node; past Max_Depth it is left unopened.
      procedure Insert
        (Name      : String;
         Tag       : HTML_Tag;
         Attrs     : Element_Attributes := (others => <>);
         Raw_First : Positive := 1;
         Raw_Last  : Natural := 0;
         Leaf      : Boolean := False;
         Foster    : Boolean := True;
         SVG       : Boolean := False)
      is
         Idx, Before : Natural := 0;
         Parent      : Positive;
      begin
         if Full then
            return;
         elsif Has_Room then
            Find_Place (Top, Foster, Parent, Before);
            Idx := Append_Element_Node
              (Self, Parent, Name, Attrs, (if SVG then SVG_Namespace else HTML_Namespace), Before);
         end if;
         if not Leaf then
            File ((Node      => Idx,
                   Tag       => Tag,
                   Groups    => (if not SVG then Groups_Of (Tag)
                                 elsif Is_Integration_Point (Name) then Integration_Groups
                                 else SVG_Groups),
                   Raw_First => Raw_First,
                   Raw_Last  => Raw_Last,
                   Around    => Around_At (Top),
                   others    => <>));
            if Idx > 0 and then Tag in Marker_Tag then
               Active.Append (Active_Element'(others => <>));
            end if;
         end if;
      end Insert;

      --  An element HTML implies, without attributes.
      procedure Insert_Implied (Tag : HTML_Tag) is
      begin
         Insert (Name_Of (Tag), Tag, Foster => False);
      end Insert_Implied;

      function Is_Open (E : Active_Element) return Boolean is
        (E.Place <= Opened and then Node_At (E.Place) = E.Node);

      --  A copy of element Node, without its content, in no element.
      function Copy_Of (Node : Positive) return Positive is
         Tag_Name : constant String := To_String (Self.Doc.Nodes (Node).Tag_Name);
         Attrs    : constant Element_Attributes := Self.Doc.Nodes (Node).Attrs;
         Result   : constant Positive := Append_Element_Node (Self, 0, Tag_Name, Attrs);
      begin
         Visit (Length (Attrs.Raw_Attrs));
         Self.Doc.Nodes.Reference (Result).In_SVG := Self.Doc.Nodes (Node).In_SVG;
         return Result;
      end Copy_Of;

      --  HTML's "reconstruct the active formatting elements": those
      --  closed but by their end tags opened again, while there is room.
      --  What reads a copy reads its attributes again: they are charged,
      --  as Copy_Of charges them.
      procedure Reconstruct is
         First : Positive := Active.Last_Index + 1;
      begin
         while First > 1 and then Active (First - 1).Node /= 0 and then not Is_Open (Active (First - 1)) loop
            First := First - 1;
            Visit;
         end loop;
         for K in First .. Active.Last_Index loop
            exit when Full or else not Has_Room;
            declare
               Closed : constant Active_Element := Active (K);
               Attrs  : constant Element_Attributes := Self.Doc.Nodes (Closed.Node).Attrs;
            begin
               Visit (Length (Attrs.Raw_Attrs));
               Insert (Name_Of (Closed.Tag), Closed.Tag, Attrs);
               Active.Replace_Element (K, (Node_At (Top), Closed.Tag, Top));
            end;
         end loop;
      end Reconstruct;

      --  The index in the list of Node, a Tag, or, for none, of the last
      --  Tag after its last marker; 0 where there is none.
      function Last_Active (Tag : HTML_Tag; Node : Natural := 0) return Natural is
      begin
         for K in reverse 1 .. Active.Last_Index loop
            exit when Active (K).Node = 0 and then Node = 0;
            Visit;
            if Active (K).Tag = Tag and then (Node = 0 or else Active (K).Node = Node) then
               return K;
            end if;
         end loop;
         return 0;
      end Last_Active;

      --  The current node, a formatting element, joins the list, unless
      --  left unopened; past Max_Alike of the same name and attributes
      --  since the last marker the earliest leaves it.
      procedure Add_Active is
         Node     : constant Natural := Node_At (Top);
         Alike    : Natural := 0;
         Earliest : Natural := 0;
      begin
         if Node = 0 then
            return;
         end if;
         for K in reverse 1 .. Active.Last_Index loop
            exit when Active (K).Node = 0;
            Visit;
            if Active (K).Tag = Current_Tag
              and then Self.Doc.Nodes.Constant_Reference (Active (K).Node).Attrs.Raw_Attrs
                         = Self.Doc.Nodes.Constant_Reference (Node).Attrs.Raw_Attrs
            then
               Alike := Alike + 1;
               Earliest := K;
            end if;
         end loop;
         if Alike >= Max_Alike then
            Active.Delete (Earliest);
         end if;
         Active.Append (Active_Element'(Node, Current_Tag, Top));
      end Add_Active;

      --  The stack from place First on becomes Moved, elements that were
      --  on it, none left unopened: each read, and the name filed again.
      procedure Replace_From (First : Positive; Moved : Open_Vectors.Vector) is
      begin
         while Top >= First loop
            Unfile;
            Visit;
         end loop;
         for E of Moved loop
            File (E);
            if E.Tag = Unknown and then E.Raw_Last > E.Raw_First then
               Visit (E.Raw_Last - E.Raw_First);
            end if;
            if E.Tag in Formatting_Tag then
               declare
                  K : constant Natural := Last_Active (E.Tag, E.Node);
               begin
                  if K > 0 then
                     Active.Reference (K).Place := Top;
                  end if;
               end;
            end if;
         end loop;
      end Replace_From;

      --  The element at Place off the stack, those inside it staying
      --  open; past Max_Depth, closed with them.
      procedure Remove (Place : Positive) is
         Inside : Open_Vectors.Vector;
      begin
         if Place = Top or else Opened < Top then
            Pop_To (Place);
         else
            for Above in Place + 1 .. Top loop
               Inside.Append ((Open (Above) with delta Around => Around_At (Above) + 1));
            end loop;
            Replace_From (Place, Inside);
         end if;
      end Remove;

      --  HTML's "any other end tag": the innermost element of that name
      --  closed, unless a special element is open inside it.
      procedure Any_Other_End (Tag : HTML_Tag; Name : String := "") is
         Place : constant Natural := Innermost (Tag, Name);
      begin
         if Place > 1 and then Place >= Last (Special) then
            Pop_To (Place);
         end if;
      end Any_Other_End;

      --  A round of the adoption agency algorithm: the block at place
      --  Block (HTML's furthest block) moves out of the formatting element
      --  at First, entry Index of the list, and its content into a copy of
      --  that element.
      procedure Adopt (Index, First, Block : Positive) is
         Formatting : constant Open_Element := Open (First);
         Block_Node : constant Positive := Node_At (Block);
         Bookmark   : Positive := Index;
         Last_Node  : Positive := Block_Node;
         Inner      : Natural := 0;
         New_Node   : Positive;
         Parent     : Positive;
         Before     : Natural;
         Kept       : Open_Vectors.Vector;
         Stack      : Open_Vectors.Vector;
      begin
         Out_Of_Order := True;
         --  Of the elements between them, copies of the innermost
         --  formatting ones hold the block; the others leave the stack.
         for Place in reverse First + 1 .. Block - 1 loop
            declare
               E : Open_Element := Open (Place);
               K : constant Natural := (if E.Tag in Formatting_Tag then Last_Active (E.Tag, E.Node) else 0);
            begin
               Visit;
               Inner := Inner + 1;
               if K > 0 and then Inner > Adopted_Inner then
                  Active.Delete (K);
                  if K < Bookmark then
                     Bookmark := Bookmark - 1;
                  end if;
               elsif K > 0 then
                  E.Node := Copy_Of (E.Node);
                  Active.Reference (K).Node := E.Node;
                  if Last_Node = Block_Node then
                     Bookmark := K + 1;
                  end if;
                  Detach (Self, Last_Node);
                  Attach (Self, E.Node, Last_Node);
                  Last_Node := E.Node;
                  Kept.Append (E);
               end if;
            end;
         end loop;
         Detach (Self, Last_Node);
         Find_Place (First - 1, Foster => True, Parent => Parent, Before => Before);
         Attach (Self, Parent, Last_Node, Before);

         New_Node := Copy_Of (Formatting.Node);
         Self.Doc.Nodes.Reference (New_Node).Children.Move
           (Self.Doc.Nodes.Reference (Block_Node).Children);
         for K in 1 .. Self.Doc.Nodes (New_Node).Children.Last_Index loop
            Visit;
            Self.Doc.Nodes.Reference (Self.Doc.Nodes (New_Node).Children (K)).Parent := New_Node;
         end loop;
         Attach (Self, Block_Node, New_Node);

         --  The copy takes the element's entry in the list, at Bookmark,
         --  and its place on the stack, right inside the block.
         declare
            Old : constant Positive := Last_Active (Formatting.Tag, Formatting.Node);
         begin
            Active.Insert (Bookmark, Active_Element'(New_Node, Formatting.Tag, 0));
            Active.Delete (if Old < Bookmark then Old else Old + 1);
         end;
         for E of reverse Kept loop
            Stack.Append (E);
         end loop;
         Stack.Append (Open (Block));
         Stack.Append ((Formatting with delta Node => New_Node));
         for Place in Block + 1 .. Top loop
            Stack.Append (Open (Place));
         end loop;
         Replace_From (First, Stack);
      end Adopt;

      --  A formatting element's end tag: HTML's adoption agency
      --  algorithm. Past Max_Depth, or with no node left, nothing is moved:
      --  the element is closed with all inside it.
      procedure Formatting_End (Tag : HTML_Tag) is
         Index, Place, Block : Natural;
      begin
         if Current_Tag = Tag
           and then (Opened < Top or else Last_Active (Tag, Node_At (Top)) = 0)
         then
            Pop;
            return;
         end if;
         for Round in 1 .. Adoption_Rounds loop
            Index := (if Opened < Top and then Innermost (Tag) > Opened then 0 else Last_Active (Tag));
            if Index = 0 then
               Any_Other_End (Tag);
               return;
            elsif not Is_Open (Active (Index)) then
               Active.Delete (Index);
               return;
            end if;
            Place := Active (Index).Place;
            if Place < Last (Scope) then
               return;
            elsif Place > Last (Special) or else Opened < Top
              or else Natural (Self.Doc.Nodes.Length) + Adopted_Inner + 1 > Max_Document_Nodes
            then
               Pop_To (Place);
               Active.Delete (Index);
               return;
            end if;
            Block := Place + 1;
            while not In_Group (Block, Special) loop
               Visit;
               Block := Block + 1;
            end loop;
            Adopt (Index, Place, Block);
         end loop;
      end Formatting_End;

      --  Development builds: each element on the stack is linked to the
      --  one of its name below it, and the innermost of each name filed.
      procedure Check_Open with No_Inline;
      procedure Check_Open is
         use type Name_Maps.Map;
         Tags_Seen           : Tag_Places := [others => 0];
         HTML_Seen, SVG_Seen : Name_Maps.Map;
         Below               : Natural;
         Linked              : Boolean := True;
      begin
         for Place in 1 .. Top loop
            if Tag_At (Place) /= Unknown then
               Below := Tags_Seen (Tag_At (Place));
               Tags_Seen (Tag_At (Place)) := Place;
            elsif Is_SVG (Place) then
               Below := (if SVG_Seen.Contains (Filed_Name (Place)) then SVG_Seen (Filed_Name (Place)) else 0);
               SVG_Seen.Include (Filed_Name (Place), Place);
            else
               Below := (if HTML_Seen.Contains (Filed_Name (Place)) then HTML_Seen (Filed_Name (Place)) else 0);
               HTML_Seen.Include (Filed_Name (Place), Place);
            end if;
            Linked := Linked and then Below = Below_At (Place);
         end loop;
         if not Linked or else Tags_Seen /= Tags_Open or else HTML_Seen /= HTML_Names
           or else SVG_Seen /= SVG_Names
         then
            raise Program_Error with "Html_View: the open elements filed by name are out of step";
         end if;
      end Check_Open;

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
         Pop_To (2);
         Self.Doc.Body_Element :=
           Append_Element_Node (Self, 1, "body", (others => Null_Unbounded_String));
         File ((Node => Self.Doc.Body_Element, Tag => Tag_Body, Groups => Groups_Of (Tag_Body), others => <>));
         if Raw /= "" then
            Merge_Attributes (Body_Held, Raw);
         end if;
      end Start_Body;

      --  The end of the source: a document that ends before its body
      --  still has one; html and body take what their start tags gave
      --  them.
      procedure Finish_Html_Body with No_Inline;
      procedure Finish_Html_Body is
      begin
         if Self.Doc.Body_Element = 0 then
            Start_Body ("");
         end if;
         Self.Doc.Nodes.Reference (1).Attrs :=
           Attributes_Of (Html_Held.Text);
         if Self.Doc.Body_Element /= 0 then
            Self.Doc.Nodes.Reference (Self.Doc.Body_Element).Attrs :=
              Attributes_Of (Body_Held.Text);
         end if;
      end Finish_Html_Body;
      --  The element setting HTML's insertion mode: html after head, and
      --  before the body; head; body or template; a table or one of its
      --  parts.
      function Mode return HTML_Tag is (Tag_At (Last (Mode_Setter)));

      --  Characters Text (not of foreign content), its first and later
      --  ones white space to a point: by HTML's rules, white space before
      --  the body is dropped, as it renders nothing, and the rest starts
      --  it; in a colgroup it stays and the rest ends that; in a table,
      --  among its rows, text that is not all white space goes before the
      --  table; elsewhere it goes in the current node, the active
      --  formatting elements reconstructed.
      procedure Add_Characters (Text : Unbounded_String) is
         First  : Positive := 1;
         Foster : Boolean := True;
         Parent : Positive;
         Before : Natural;
      begin
         if Length (Text) = 0 then
            return;
         elsif Current_Tag in Table_Context_Tag | Tag_Colgroup or else Mode in Tag_Html | Tag_Head then
            while First <= Length (Text) and then Is_HTML_Space (Element (Text, First)) loop
               First := First + 1;
            end loop;
            if Mode in Tag_Html | Tag_Head then
               if First <= Length (Text) then
                  Start_Body ("");
               end if;
            elsif Current_Tag = Tag_Colgroup then
               Append_Text (Self, Node_At (Opened), Unbounded_Slice (Text, 1, First - 1));
               if First <= Length (Text) then
                  Pop;
               end if;
            else
               Foster := First <= Length (Text);
               First := 1;
            end if;
            if First > Length (Text) or else Full then
               return;
            end if;
         end if;
         if Foster then
            Reconstruct;
         end if;
         Find_Place (Opened, Foster, Parent, Before);
         Append_Text
           (Self, Parent, (if First = 1 then Text else Unbounded_Slice (Text, First, Length (Text))), Before);
      end Add_Characters;

      --  What is read now belongs to an svg left unopened, while the
      --  deepest element opened is outside it: it is dropped.
      function Lost return Boolean is
        (Last (Any_SVG) > Opened and then not Under_SVG (Self, Node_At (Opened)));

      procedure Add_Break is
         Parent : Positive;
         Before : Natural;
      begin
         if not Lost then
            Find_Place (Opened, Foster => True, Parent => Parent, Before => Before);
            Append_Break_Node (Self, Parent, Before);
         end if;
      end Add_Break;

      --  Source (First .. Last_Read) as text, its character references
      --  decoded when Decode; in foreign content it goes in the current
      --  node, NULs read as U+FFFD.
      procedure Add_Text (First : Positive; Last_Read : Natural; Decode : Boolean := True) is
         Foreign : constant Boolean := Last (Any_SVG) = Top and then Last (Integration) < Top;
      begin
         if Last_Read < First or else Lost then
            return;
         end if;
         declare
            Text : constant Unbounded_String :=
              Characters (Source (First .. Last_Read), Foreign, Decode, NULs => Source_NULs);
         begin
            if Foreign then
               Append_Text (Self, Node_At (Opened), Text);
            else
               Add_Characters (Text);
            end if;
         end;
      end Add_Text;

      --  HTML's "generate implied end tags", but for Except.
      procedure Imply_End_Tags (Except : HTML_Tag := Unknown) is
      begin
         while Current_Tag in Implied_End_Tag and then Current_Tag /= Except loop
            Pop;
         end loop;
      end Imply_End_Tags;

      --  HTML's "close a p element", when one is in button scope.
      procedure Close_P is
      begin
         if Last (Paragraph) > Last (Button_Scope) then
            Pop_To (Last (Paragraph));
         end if;
      end Close_P;

      --  A select is in scope: as it bounds one, nothing else bounds it
      --  inside.
      function Select_In_Scope return Boolean is (Tag_At (Last (Scope)) = Tag_Select);

      --  A sheet the document links to.
      procedure Load_Linked_Sheet (Raw_Tag : String) with No_Inline;
      procedure Load_Linked_Sheet (Raw_Tag : String) is
         Rel   : constant String := Lower (Extract_Attribute (Raw_Tag, "rel"));
         Href  : constant String := Extract_Attribute (Raw_Tag, "href");
         Media : constant String := Extract_Attribute (Raw_Tag, "media");
      begin
         --  A sheet whose media cannot depend on the view's size, and does
         --  not match, print most often, is not fetched, nor one whose
         --  media could break out of the block that wraps it. The rest stay
         --  under their query, for a resize to answer again.
         if Rel = "stylesheet" and then Href'Length > 0
           and then Last (Template) = 0
           and then Adi.CSS_Imports.Plain_Media (Media)
           and then (Media = ""
                     or else Sized_Query (Media)
                     or else Adi.CSS_Media.Matches (Media, Media_Viewport (Self)))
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
      end Load_Linked_Sheet;

      --  The start tag of an svg element, or of an element of its content
      --  (HTML's "any other start tag" in foreign content): its name and
      --  attributes adjusted. An svg outside any other is an image drawn
      --  from its source.
      procedure Start_Foreign (Raw_Tag, Name : String) is
         Tag          : constant String := SVG_Tag_Name (Name);
         Outermost    : constant Boolean := Last (Any_SVG) = 0;
         Outside      : constant Natural := Opened;
         Text         : Unbounded_String;
         Self_Closing : Boolean;
         Attrs        : Element_Attributes;
      begin
         Read_Foreign_Tag (Raw_Tag, Text, Self_Closing, Source_NULs);
         Attrs := Attributes_Of (Text);
         if Outermost and then Self_Closing then
            Attrs.Svg_Source_Attr := To_Unbounded_String (Empty_SVG);
         end if;
         Insert (Tag, Unknown, Attrs, Token_First + 1, Name_Last,
                 Leaf => Self_Closing, SVG => True);
         if Opened > Outside then
            if Outermost then
               SVG_Root := Node_At (Top);
               SVG_First := Token_First;
               SVG_Position := Top;
            elsif Tag = "style" then
               Open_SVG_Style (Node_At (Top));
            end if;
         end if;
      end Start_Foreign;

      --  A tag in foreign content, by HTML's "rules for parsing tokens
      --  in foreign content": True when done with; False when HTML's
      --  own rules take it, after a breakout tag has closed the SVG
      --  elements open, or an end tag has found none of its name, SVG's
      --  up to an HTML element. Inside an integration point, a start tag
      --  is HTML's.
      function Foreign_Token
        (Raw_Tag, Name : String; Closing : Boolean; Tag_Last : Positive) return Boolean
      is
         Place : Natural;
      begin
         if Last (Any_SVG) < Top or else (not Closing and then Last (Integration) = Top) then
            return False;
         elsif (if Closing then Name = "br" or else Name = "p" else Breaks_Out (Name, Raw_Tag)) then
            Pop_To (Natural'Max (Last (Any_HTML), Last (Integration)) + 1);
            return False;
         elsif not Closing then
            Start_Foreign (Raw_Tag, Name);
            return True;
         end if;
         Place := Named (SVG_Names, Name);
         if Place < Last (Any_HTML) then
            return False;
         end if;
         Pop_To (Place, Tag_Last => (if Node_At (Place) = SVG_Root then Tag_Last else 0));
         return True;
      end Foreign_Token;

      --  HTML's start tag Name, Raw_Tag its text.
      procedure Start_Tag (Tag : HTML_Tag; Name, Raw_Tag : String) is

         --  The element the tag names, inserted.
         procedure Insert_It (Foster : Boolean := True; Leaf : Boolean := False) is
            Text : constant Unbounded_String :=
              To_Unbounded_String (Attribute_Text (Raw_Tag, Source_NULs));
         begin
            Insert (Name, Tag, Attributes_Of (Text), Token_First + 1, Name_Last,
                    Leaf => Leaf, Foster => Foster);
            if Tag = Tag_Table and then not Self.Doc.Has_Cell_Hints and then Last (Any_SVG) = 0 then
               declare
                  Raw : constant String := To_String (Text);
                  Padded, Bordered : Boolean;
                  Unused_P : constant String := Find_Attribute (Raw, "cellpadding", Padded);
                  Unused_B : constant String := Find_Attribute (Raw, "border", Bordered);
                  pragma Unreferenced (Unused_P, Unused_B);
               begin
                  Self.Doc.Has_Cell_Hints := Padded or else Bordered;
               end;
            end if;
         end Insert_It;

         --  HTML's "in body" insertion mode.
         procedure In_Body is
         begin
            case Tag is
               when Tag_Html =>
                  if Last (Template) = 0 then
                     Merge_Attributes (Html_Held, Raw_Tag);
                  end if;
               when Tag_Body =>
                  if Self.Doc.Body_Element /= 0 and then Last (Template) = 0 then
                     Merge_Attributes (Body_Held, Raw_Tag);
                  end if;
               when Tag_Head | Tag_Frame | Tag_Frameset | Table_Part_Tag
                  | Tag_Script | Tag_Style | Tag_Title =>
                  --  No element: the last three's text is read apart.
                  null;
               when Tag_Link =>
                  Load_Linked_Sheet (Raw_Tag);
                  Insert_It (Leaf => True);
               when Tag_Meta =>
                  --  The first refresh whose content parses is the
                  --  document's, but for one in a template.
                  if not Self.Doc.Refresh.Present and then Last (Template) = 0
                    and then Adi.HTML_Refresh.Is_Refresh (Extract_Attribute (Raw_Tag, "http-equiv"))
                  then
                     Self.Doc.Refresh :=
                       Adi.HTML_Refresh.Parse (Extract_Attribute (Raw_Tag, "content"));
                  end if;
                  Insert_It (Leaf => True);
               when Tag_Base | Tag_Basefont | Tag_Bgsound | Tag_Param | Tag_Source | Tag_Track =>
                  Insert_It (Leaf => True);
               when Tag_Iframe | Tag_Noembed | Tag_Noframes | Tag_Template | Tag_Textarea =>
                  Insert_It;
               when Block_Tag | Tag_P | Tag_Plaintext =>
                  Close_P;
                  Insert_It;
               when Heading_Tag =>
                  Close_P;
                  if Current_Tag in Heading_Tag then
                     Pop;
                  end if;
                  Insert_It;
               when Tag_Form =>
                  if Form = 0 or else Last (Template) > 0 then
                     Close_P;
                     Insert_It;
                     if Last (Template) = 0 and then Tag_At (Top) = Tag_Form then
                        Form := Node_At (Top);
                     end if;
                  end if;
               when Tag_Li | Tag_Dd | Tag_Dt =>
                  if (if Tag = Tag_Li then Tag_At (Last (Item_Bound)) = Tag_Li
                      else Tag_At (Last (Item_Bound)) in Tag_Dd | Tag_Dt)
                  then
                     Pop_To (Last (Item_Bound));
                  end if;
                  Close_P;
                  Insert_It;
               when Tag_Button =>
                  if Tag_At (Last (Button_Scope)) = Tag_Button then
                     Pop_To (Last (Button_Scope));
                  end if;
                  Reconstruct;
                  Insert_It;
               when Tag_A =>
                  declare
                     Index : constant Natural := Last_Active (Tag_A);
                     Old   : constant Active_Element :=
                       (if Index = 0 then (others => <>) else Active (Index));
                  begin
                     if Index > 0 then
                        Formatting_End (Tag_A);
                        if Last_Active (Tag_A, Old.Node) > 0 then
                           Active.Delete (Last_Active (Tag_A, Old.Node));
                        end if;
                        if Is_Open (Old) then
                           Remove (Old.Place);
                        end if;
                     end if;
                  end;
                  Reconstruct;
                  Insert_It;
                  Add_Active;
               when Tag_Nobr =>
                  Reconstruct;
                  if Innermost (Tag) > Last (Scope) then
                     Formatting_End (Tag_Nobr);
                     Reconstruct;
                  end if;
                  Insert_It;
                  Add_Active;
               when Tag_B | Tag_Big | Tag_Code | Tag_Em | Tag_Font | Tag_I | Tag_S | Tag_Small
                  | Tag_Strike | Tag_Strong | Tag_Tt | Tag_U =>
                  Reconstruct;
                  Insert_It;
                  Add_Active;
               when Tag_Table =>
                  if Self.Doc.Mode /= Quirks then
                     Close_P;
                  end if;
                  Insert_It;
               when Tag_Br =>
                  Reconstruct;
                  Add_Break;
               when Tag_Area | Tag_Embed | Tag_Img | Tag_Keygen | Tag_Wbr =>
                  Reconstruct;
                  Insert_It (Leaf => True);
               when Tag_Input =>
                  if Select_In_Scope then
                     Pop_To (Last (Scope));
                  end if;
                  Reconstruct;
                  Insert_It (Leaf => True);
               when Tag_Hr =>
                  Close_P;
                  if Select_In_Scope then
                     Imply_End_Tags;
                  end if;
                  Insert_It (Leaf => True);
               when Tag_Image =>
                  Start_Tag (Tag_Img, Name_Of (Tag_Img), Raw_Tag);
               when Tag_Xmp =>
                  Close_P;
                  Reconstruct;
                  Insert_It;
               when Tag_Select =>
                  if Select_In_Scope then
                     Pop_To (Last (Scope));
                  else
                     Reconstruct;
                     Insert_It;
                  end if;
               when Tag_Option | Tag_Optgroup =>
                  if Select_In_Scope then
                     Imply_End_Tags (Except => (if Tag = Tag_Option then Tag_Optgroup else Unknown));
                  elsif Current_Tag = Tag_Option then
                     Pop;
                  end if;
                  Reconstruct;
                  Insert_It;
               when Tag_Rb | Tag_Rtc | Tag_Rp | Tag_Rt =>
                  if Innermost (Tag_Ruby) > Last (Scope) then
                     Imply_End_Tags (Except => (if Tag in Tag_Rp | Tag_Rt then Tag_Rtc else Unknown));
                  end if;
                  Insert_It;
               when Tag_Svg =>
                  Reconstruct;
                  Start_Foreign (Raw_Tag, Name);
               when Tag_Applet | Tag_Marquee | Tag_Object | Tag_Noscript | Tag_Ruby | Unknown =>
                  Reconstruct;
                  --  MathML is read as HTML, but for its empty elements.
                  Insert_It
                    (Leaf => Tag = Unknown and then Raw_Tag (Raw_Tag'Last) = '/'
                             and then Innermost (Unknown, "math") > Last (Scope));
            end case;
         end In_Body;

         Place : Positive;
      begin
         if Tag /= Tag_Html and then Tag /= Tag_Head then
            Before_Head := False;
         end if;
         --  The tag is taken by the rules of the insertion mode, and again
         --  by the next one's where they end or imply an element and
         --  reprocess it.
         while not Full loop
            Place := Last (Mode_Setter);
            case Mode is
               when Tag_Html | Tag_Head =>
                  if Current_Tag = Tag_Noscript and then Tag not in Tag_Html | Tag_Head | Tag_Noscript
                    and then Tag not in Tag_Basefont | Tag_Bgsound | Tag_Link | Tag_Meta | Tag_Noframes | Tag_Style
                  then
                     Pop;
                  elsif Tag in Head_Content_Tag | Tag_Html then
                     In_Body;
                     return;
                  elsif Tag = Tag_Head then
                     if Before_Head then
                        Self.Doc.Nodes.Reference (Head).Attrs :=
                          Attributes_Of (To_Unbounded_String (Attribute_Text (Raw_Tag, Source_NULs)));
                        Before_Head := False;
                     end if;
                     return;
                  elsif Tag = Tag_Noscript and then Mode = Tag_Head then
                     if Current_Tag = Tag_Head then
                        Insert_It;
                     end if;
                     return;
                  elsif Tag = Tag_Frameset then
                     return;
                  elsif Tag = Tag_Body then
                     Start_Body (Raw_Tag);
                     return;
                  else
                     Start_Body ("");
                  end if;

               when Tag_Caption | Cell_Tag =>
                  if Tag not in Table_Part_Tag then
                     In_Body;
                     return;
                  end if;
                  Pop_To (Place);

               when Tag_Colgroup =>
                  if Tag = Tag_Col then
                     Insert_It (Foster => False, Leaf => True);
                     return;
                  elsif Tag in Tag_Html | Tag_Template then
                     In_Body;
                     return;
                  end if;
                  Pop_To (Place);

               when Tag_Table | Row_Group_Tag | Tag_Tr =>
                  if Tag in Table_Part_Tag then
                     --  Down to the row, the row group or the table, then
                     --  out of it when the tag starts what cannot be in it.
                     if Mode = Tag_Tr and then Tag not in Cell_Tag then
                        Pop_To (Place);
                     elsif Mode in Row_Group_Tag and then Tag not in Cell_Tag | Tag_Tr then
                        Pop_To (Place);
                     else
                        Pop_To (Place + 1);
                        if Mode in Row_Group_Tag and then Tag in Cell_Tag then
                           Insert_Implied (Tag_Tr);
                        elsif Mode = Tag_Table and then Tag in Cell_Tag | Tag_Tr then
                           Insert_Implied (Tag_Tbody);
                        elsif Tag = Tag_Col then
                           Insert_Implied (Tag_Colgroup);
                        else
                           Insert_It (Foster => False);
                           return;
                        end if;
                     end if;
                  elsif Tag = Tag_Table then
                     Pop_To (Last (Table_Scope));
                  elsif Tag = Tag_Form then
                     if Form = 0 then
                        Insert_It (Foster => False, Leaf => True);
                        if Has_Room then
                           Form := Self.Doc.Nodes.Last_Index;
                        end if;
                     end if;
                     return;
                  elsif Tag = Tag_Template
                    or else (Tag = Tag_Input
                             and then Lower (Extract_Attribute (Raw_Tag, "type")) = "hidden")
                  then
                     Insert_It (Foster => False, Leaf => Tag = Tag_Input);
                     return;
                  else
                     In_Body;
                     return;
                  end if;

               when others =>
                  In_Body;
                  return;
            end case;
         end loop;
      end Start_Tag;

      --  HTML's end tag Name.
      procedure End_Tag (Tag : HTML_Tag; Name : String) is

         --  HTML's "in body" insertion mode.
         procedure In_Body is
            Place : Natural;
         begin
            case Tag is
               when Tag_Body | Tag_Html =>
                  --  What follows is the body's all the same.
                  null;
               when Tag_Br =>
                  Reconstruct;
                  Add_Break;
               when Tag_P =>
                  if Last (Paragraph) <= Last (Button_Scope) then
                     Insert (Name, Tag);
                  end if;
                  Close_P;
               when Tag_Form =>
                  if Last (Template) > 0 then
                     Place := Innermost (Tag);
                     if Place >= Last (Scope) and then Place > 0 then
                        Pop_To (Place);
                     end if;
                     return;
                  end if;
                  Place := Innermost (Tag);
                  if Place <= Opened then
                     while Place > 0 and then Node_At (Place) /= Form loop
                        Visit;
                        Place := Below_At (Place);
                     end loop;
                     Form := 0;
                  end if;
                  if Place > 0 and then Place >= Last (Scope) then
                     Imply_End_Tags;
                     Remove (Place);
                  end if;
               when Heading_Tag =>
                  if Last (Heading) > Last (Scope) then
                     Pop_To (Last (Heading));
                  end if;
               when Block_Tag | Tag_Button | Tag_Select | Tag_Dd | Tag_Dt | Tag_Li
                  | Tag_Applet | Tag_Marquee | Tag_Object =>
                  Place := Innermost (Tag);
                  if Place > 0 and then Place >= Last (if Tag = Tag_Li then List_Scope else Scope) then
                     if Tag in Marker_Tag and then Place <= Opened then
                        Clear_Active;
                     end if;
                     Pop_To (Place);
                  end if;
               when Formatting_Tag =>
                  Formatting_End (Tag);
               when Tag_Template =>
                  if Last (Template) > 0 then
                     Pop_To (Last (Template));
                  end if;
               when others =>
                  Any_Other_End (Tag, Name);
            end case;
         end In_Body;

         Place : Positive;
      begin
         if Tag in Tag_Head | Tag_Body | Tag_Html | Tag_Br then
            Before_Head := False;
         end if;
         while not Full loop
            Place := Last (Mode_Setter);
            case Mode is
               when Tag_Html | Tag_Head =>
                  if Current_Tag = Tag_Noscript and then Tag in Tag_Noscript | Tag_Br then
                     Pop;
                     if Tag = Tag_Noscript then
                        return;
                     end if;
                  elsif Tag = Tag_Br
                    or else (Tag in Tag_Body | Tag_Html and then Current_Tag /= Tag_Noscript)
                  then
                     Start_Body ("");
                  else
                     if Tag = Tag_Head and then Current_Tag = Tag_Head then
                        Pop;
                     end if;
                     return;
                  end if;

               when Tag_Caption =>
                  if Tag in Tag_Caption | Tag_Table then
                     Pop_To (Place);
                     if Tag = Tag_Caption then
                        return;
                     end if;
                  elsif Tag in Table_Part_Tag | Tag_Body | Tag_Html then
                     return;
                  else
                     In_Body;
                     return;
                  end if;

               when Tag_Colgroup =>
                  if Tag /= Tag_Col then
                     Pop_To (Place);
                  end if;
                  if Tag in Tag_Col | Tag_Colgroup then
                     return;
                  end if;

               when Cell_Tag | Tag_Table | Row_Group_Tag | Tag_Tr =>
                  if Tag in Tag_Body | Tag_Html then
                     return;
                  elsif Tag not in Table_Part_Tag | Tag_Table then
                     In_Body;
                     return;
                  elsif Mode = Tag then
                     Pop_To (Place);
                     return;
                  elsif Tag not in Tag_Table | Tag_Tr | Row_Group_Tag
                    or else Innermost (Tag) < Last (Table_Scope)
                  then
                     return;
                  end if;
                  --  A cell, a row or a row group ends with what it is in.
                  Pop_To (Place);

               when others =>
                  In_Body;
                  return;
            end case;
         end loop;
      end End_Tag;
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
      File ((Node => 1, Tag => Tag_Html, Groups => Groups_Of (Tag_Html), others => <>));
      Head := Append_Element_Node (Self, 1, "head", (others => Null_Unbounded_String));
      File ((Node => Head, Tag => Tag_Head, Groups => Groups_Of (Tag_Head), others => <>));

      if Source'Length = 0 then
         Start_Body ("");
         if Adi.Build_Profile.Is_Development then
            Check_Open;
         end if;
         Work.Fix_Budget (Self, Length (Self.Default_Closed));
         Load_Combined_CSS (Self, "");
         Work.End_Load (Self);
         return;
      end if;
      declare
         I            : Positive := Source'First;
         Text_Start   : Positive := Source'First;

         --  What Source (I) starts, a <: Characters where none of the
         --  others can start.
         type Token_Kind is (Characters, Comment, CDATA, Bogus_Comment, Tag);

         function Kind_At return Token_Kind is
            Next : constant Character := (if I < Source'Last then Source (I + 1) else ' ');
         begin
            if Next in 'a' .. 'z' | 'A' .. 'Z' then
               return Tag;
            elsif Next = '/' and then I + 2 <= Source'Last then
               return (if Source (I + 2) in 'a' .. 'z' | 'A' .. 'Z' then Tag else Bogus_Comment);
            elsif Next = '!' then
               if I + 3 <= Source'Last and then Source (I + 2 .. I + 3) = "--" then
                  return Comment;
               elsif I + 8 <= Source'Last and then Source (I + 2 .. I + 8) = "[CDATA["
                 and then Last (Any_SVG) = Top
               then
                  return CDATA;
               end if;
               return Bogus_Comment;
            end if;
            return (if Next = '?' then Bogus_Comment else Characters);
         end Kind_At;

         --  The text of element Name, a Text_Tag whose start tag ends
         --  before I, read, and its end tag. A script's is code and a
         --  title's not page content: they are dropped.
         procedure Read_Text (Tag : Text_Tag; Name : String) is
            Stop     : constant Positive := Text_End (Source, I, Name);
            Tag_Last : Natural;
         begin
            if Tag = Tag_Style then
               if Last (Template) = 0 then
                  Append_Sheet (Source (I .. Stop - 1), "", "");
               end if;
            elsif Tag not in Tag_Script | Tag_Title and then not Full then
               --  Past Max_Depth, a textarea's or an xmp's shows in the
               --  deepest element opened.
               if Opened = Top or else Tag in Tag_Textarea | Tag_Xmp then
                  Append_Text
                    (Self, Node_At (Opened),
                     Characters (Source (I .. Stop - 1), Foreign => True,
                                 Decode => Tag = Tag_Textarea, NULs => Source_NULs));
               end if;
               Pop;
            end if;
            Tag_Last := (if Stop > Source'Last then 0 else Find_Tag_End (Source, Stop + 2));
            I := (if Tag_Last = 0 then Source'Last + 1 else Tag_Last + 1);
         end Read_Text;

         --  The tag at I, ending at Tag_Last, I left after it and what its
         --  start takes with it.
         procedure Read_Tag (Tag_Last : Positive) is
            Closing : constant Boolean := Source (I + 1) = '/';
            Raw_Tag : String renames Source (I + (if Closing then 2 else 1) .. Tag_Last - 1);
            Name    : constant String := Extract_Tag_Name (Raw_Tag, Source_NULs);
            Tag     : constant HTML_Tag := Tag_Of (Name);
         begin
            I := Tag_Last + 1;
            Name_Last := Token_First + Raw_Tag_Name (Raw_Tag, NULs => False)'Length;
            if Foreign_Token (Raw_Tag, Name, Closing, Tag_Last) then
               return;
            elsif Closing then
               End_Tag (Tag, Name);
               return;
            end if;
            Start_Tag (Tag, Name, Raw_Tag);
            --  HTML drops one newline right after the start tag of pre,
            --  listing and textarea.
            if Tag in Tag_Pre | Tag_Listing | Tag_Textarea and then I <= Source'Last then
               if Source (I) = ASCII.CR then
                  I := I + 1;
               end if;
               if I <= Source'Last and then Source (I) = ASCII.LF then
                  I := I + 1;
               end if;
            end if;
            if Tag in Text_Tag then
               Read_Text (Tag, Name);
            elsif Tag = Tag_Plaintext then
               --  As in the other elements of text, a NUL is U+FFFD.
               Add_Characters
                 (Characters (Source (I .. Source'Last), Foreign => True, Decode => False, NULs => Source_NULs));
               I := Source'Last + 1;
            end if;
         end Read_Tag;

         Kind : Token_Kind;
         Stop : Natural;
      begin
         while I <= Source'Last and then not Full loop
            Kind := (if Source (I) = '<' then Kind_At else Characters);
            if Kind = Characters then
               I := I + 1;
            else
               Token_First := I;
               Add_Text (Text_Start, I - 1);
               --  A comment, a tag, ... the source ends in is dropped, but
               --  for CDATA, which is text to there.
               Stop :=
                 (case Kind is
                     when Comment       => Comment_End (Source, I + 4),
                     when Bogus_Comment => Fix.Index (Source, ">", From => I + 1),
                     when CDATA         => (if I + 9 > Source'Last then 0
                                            else Fix.Index (Source, "]]>", From => I + 9)),
                     when others        => Find_Tag_End (Source, I + (if Source (I + 1) = '/' then 2 else 1)));
               if Kind = CDATA then
                  Add_Text (I + 9, (if Stop = 0 then Source'Last else Stop - 1), Decode => False);
                  Stop := (if Stop = 0 then 0 else Stop + 2);
               end if;
               if Stop = 0 then
                  I := Source'Last + 1;
               elsif Kind = Tag and then not Full then
                  Read_Tag (Stop);
               else
                  I := Stop + 1;
               end if;
               Text_Start := I;
            end if;
         end loop;

         Token_First := Natural'Min (I, Source'Last + 1);
         Add_Text (Text_Start, Source'Last);

         --  An svg still open at the end: its source is what was read.
         if SVG_Root /= 0 then
            Finish_SVG (Token_First - 1, Closed => False);
         end if;
      end;

      Finish_Html_Body;
      if Adi.Build_Profile.Is_Development then
         Check_Open;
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
      if Out_Of_Order then
         Order_Nodes (Self);
      end if;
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
