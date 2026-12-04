--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings;
with Adi.Clock;
with Adi.CSS_Styles.Rule_Pools;        use Adi.CSS_Styles.Rule_Pools;
with Adi.Build_Profile;
with Adi.Log;
with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Customs;     use Adi.Widget.Html_View.Customs;
with Adi.Widget.Html_View.Hints;       use Adi.Widget.Html_View.Hints;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;
with Adi.Widget.Html_View.SVG;         use Adi.Widget.Html_View.SVG;

package body Adi.Widget.Html_View.Cascade is

   function Default_Content_Style return Style_Rules is
   begin
      return
        (Display => Set (Inline),
         others => <>);
   end Default_Content_Style;

   --  The rules a tag starts from before any sheet, by kind.
   type Tag_Default is
     (Inline_Default, Block_Default, Img_Default, Pre_Default, UL_Default,
      OL_Default, Center_Default, Caption_Default, Table_Default, Row_Default,
      Sub_Default, Sup_Default, Quirks_Table_Default);

   function Tag_Default_Of (Tag : String) return Tag_Default is
   begin
      --  Lists: structural marker type and position defaults
      if Tag = "ul" then
         return UL_Default;
      elsif Tag = "ol" then
         return OL_Default;

      --  Center: structural text-align default
      elsif Tag = "center" then
         return Center_Default;

      --  Block elements
      elsif Tag = "html"
        or else Tag = "body"
        or else Tag = "div"
        or else Tag = "p"
        or else Tag = "h1"
        or else Tag = "h2"
        or else Tag = "h3"
        or else Tag = "h4"
        or else Tag = "h5"
        or else Tag = "h6"
        or else Tag = "li"
        or else Tag = "hr"
        or else Tag = "blockquote"
        or else Tag = "dl"
        or else Tag = "dt"
        or else Tag = "dd"
        or else Tag = "section"
        or else Tag = "article"
        or else Tag = "header"
        or else Tag = "footer"
        or else Tag = "nav"
        or else Tag = "main"
        or else Tag = "aside"
        or else Tag = "figure"
        or else Tag = "figcaption"
        or else Tag = "details"
        or else Tag = "summary"
      then
         return Block_Default;

      --  A table's caption wraps to the table's width.
      elsif Tag = "caption" then
         return Caption_Default;

      --  A table is as wide as its content unless told otherwise.
      elsif Tag = "table" then
         return Table_Default;

      --  Pre: block with whitespace preservation (structural, not visual)
      elsif Tag = "pre" then
         return Pre_Default;

      --  Table parts. Rows and their groups centre their cells' content
      --  by default, which cells inherit.
      elsif Tag = "tr" or else Tag = "tbody" or else Tag = "thead" or else Tag = "tfoot" then
         return Row_Default;
      elsif Tag = "td" or else Tag = "th" then
         return Block_Default;

      --  Subscripts and superscripts sit off the baseline; their size is
      --  the stylesheet's.
      elsif Tag = "sub" then
         return Sub_Default;
      elsif Tag = "sup" then
         return Sup_Default;

      --  Inline-block elements (atomic inline boxes)
      elsif Tag = "img" or else Tag = "svg" then
         return Img_Default;

      --  Inline elements, and unknown tags
      else
         return Inline_Default;
      end if;
   end Tag_Default_Of;

   function Default_Rules (Kind : Tag_Default) return Style_Rules is
     (case Kind is
         when Inline_Default  => Default_Content_Style,
         when Block_Default   => (Display => Set (Block), others => <>),
         when Img_Default     => (Display => Set (Inline_Block), others => <>),
         when Pre_Default     =>
           (Display     => Set (Block),
            White_Space => Set (WS_Pre_Wrap),
            others      => <>),
         when UL_Default      =>
           (Display             => Set (Block),
            List_Style_Type     => Set ((Kind => List_Style_Disc)),
            List_Style_Position => Set (List_Outside),
            others              => <>),
         when OL_Default      =>
           (Display             => Set (Block),
            List_Style_Type     => Set ((Kind => List_Style_Decimal)),
            List_Style_Position => Set (List_Outside),
            others              => <>),
         when Center_Default  =>
           (Display    => Set (Block),
            Text_Align => Set (Text_Center),
            others     => <>),
         when Caption_Default => (Display => Set (Table_Caption), others => <>),
         when Table_Default   => (Display => Set (Table), others => <>),
         --  In quirks mode a table inherits none of these: HTML's
         --  rendering section sets them to their initial values.
         when Quirks_Table_Default =>
           (Display     => Set (Table),
            Font_Size   => Set_Font (Default_Font_Size),
            Font_Weight => Set (Default_Font_Weight),
            Font_Style  => Set (Default_Font_Style),
            Line_Height => Set (Default_Line_Height),
            White_Space => Set (Default_White_Space),
            Text_Align  => Opt_Text_Align.Val (Default_Text_Align),
            others      => <>),
         when Row_Default     =>
           (Display        => Set (Block),
            Vertical_Align => Set (VA_Middle),
            others         => <>),
         when Sub_Default     =>
           (Display        => Set (Inline),
            Vertical_Align => Set (VA_Sub),
            others         => <>),
         when Sup_Default     =>
           (Display        => Set (Inline),
            Vertical_Align => Set (VA_Super),
            others         => <>));

   --  Default_Rules as slots, each made on first use.
   Default_Slots      : array (Tag_Default) of Rule_Slots;
   Default_Slots_Made : array (Tag_Default) of Boolean := [others => False];

   procedure Make_Default_Slots (Kind : Tag_Default) with No_Inline;

   procedure Make_Default_Slots (Kind : Tag_Default) is
   begin
      Default_Slots (Kind) := Slots_Of (Default_Rules (Kind));
      Default_Slots_Made (Kind) := True;
   end Make_Default_Slots;

   function Tag_Default_Slots (Tag : String; Quirks : Boolean := False) return Rule_Slots is
      Kind : constant Tag_Default :=
        (if Quirks and then Tag = "table" then Quirks_Table_Default else Tag_Default_Of (Tag));
   begin
      if not Default_Slots_Made (Kind) then
         Make_Default_Slots (Kind);
      end if;
      return Default_Slots (Kind);
   end Tag_Default_Slots;

   --  A style attribute's declarations, and its !important ones apart.
   --  A style attribute's declarations, parsed once per text.
   function Inline_Style
     (Self        : in out Html_View;
      Inline_Text : String) return Inline_Style_Cache_Entry
   is
      Key    : constant String := Trimmed (Inline_Text);
      Tmp    : Adi.CSS_Parser.Rule_Sheet;
      Ok     : Boolean := True;
      Result : Inline_Style_Cache_Entry;
      --  Result's rules, gathered before they go to Inline_Slots.
      Rules, Important : Rule_Slots;

      --  Written rule I merged into Into, its placement lines interned
      --  where it is read, which fixes their set's place in the store.
      procedure Take (Into : in out Rule_Slots; I : Positive) is
         Written : constant Rule_Slots := Adi.CSS_Parser.Written_Slots (Tmp, I);
      begin
         Intern_Lines (Written);
         Merge_Into (Into, Written);
      end Take;
   begin
      if Key'Length = 0 then
         return Result;
      end if;

      declare
         Position : constant Inline_Style_Cache_Maps.Cursor :=
           Self.Doc.Inline_Style_Cache.Find (Key);
      begin
         if Inline_Style_Cache_Maps.Has_Element (Position) then
            return Self.Doc.Inline_Style_Cache (Position);
         end if;
      end;

      declare
         --  Built on the heap: an attribute may be as large as its page.
         Sheet : Unbounded_String := To_Unbounded_String (".__inline__ { ");
      begin
         Append (Sheet, Key);
         Append (Sheet, " }");
         Adi.CSS_Parser.Load_Rules
           (Tmp, To_String (Sheet), Ok, Report => False, Quirks => Self.Doc.Mode = Quirks);
      end;

      if Ok then
         for I in 1 .. Adi.CSS_Parser.Written_Count (Tmp) loop
            --  A rule nested in the attribute is none of its
            --  declarations (CSS Style Attributes 3).
            if Adi.CSS_Parser.Written_Selector (Tmp, I) /= ".__inline__" then
               null;
            elsif Adi.CSS_Parser.Written_Important (Tmp, I) then
               Take (Important, I);
               Result.Important_Customs.Append (Adi.CSS_Parser.Written_Customs (Tmp, I));
               Result.Important_Pending.Append (Adi.CSS_Parser.Written_Pending (Tmp, I));
            else
               Take (Rules, I);
               Result.Customs.Append (Adi.CSS_Parser.Written_Customs (Tmp, I));
               Result.Pending.Append (Adi.CSS_Parser.Written_Pending (Tmp, I));
            end if;
         end loop;
      else
         Adi.Log.Debug ("Html_View: inline style parse failed: "
                        & Key (Key'First .. Natural'Min (Key'Last, Key'First + 79)));
      end if;

      Add (Self.Doc.Inline_Slots, Rules, Result.Rules);
      Add (Self.Doc.Inline_Slots, Important, Result.Important);
      Self.Doc.Inline_Style_Cache.Insert (Key, Result);
      return Result;
   end Inline_Style;

   --  What an element without a style attribute has of one.
   No_Inline_Style : constant Inline_Style_Cache_Entry := (others => <>);

   ---------------------------------------------------------------------------
   --  The document as Adi.HTML_Selectors reads it. Element 1, the parse
   --  root, stands for body, under an html element numbered one past the
   --  last node.
   ---------------------------------------------------------------------------

   type View_Document (View : not null access constant Html_View) is
     new Adi.HTML_Selectors.Document with null record;

   overriding function Tag_Of (D : View_Document; E : Positive) return String;
   overriding function Id_Of (D : View_Document; E : Positive) return String;
   overriding function Has_Class
     (D : View_Document; E : Positive; Name : String) return Boolean;
   overriding function Attribute_Of
     (D : View_Document; E : Positive; Name : String; Found : out Boolean)
      return String;
   overriding function Parent_Of (D : View_Document; E : Positive) return Natural;
   overriding function Previous_Sibling_Of
     (D : View_Document; E : Positive) return Natural;
   overriding function Next_Sibling_Of
     (D : View_Document; E : Positive) return Natural;
   overriding function In_State
     (D : View_Document; E : Positive; State : Adi.HTML_Selectors.Dynamic_State)
      return Boolean;
   overriding function Has_No_Children (D : View_Document; E : Positive) return Boolean;
   overriding function First_Child_Of (D : View_Document; E : Positive) return Natural;
   overriding function Is_Right_To_Left (D : View_Document; E : Positive) return Boolean;
   overriding function Sibling_Position
     (D : View_Document; E : Positive; From_End, Of_Type : Boolean) return Positive;

   --  Past the last node. Generated nodes, appended during a layout,
   --  move it: a cascade taken for element 1 is good for the node count
   --  it was taken at, which Drop_Generated restores before each layout.
   function Html_Element (D : View_Document'Class) return Positive is
     (Natural (D.View.Doc.Nodes.Length) + 1);

   overriding function Tag_Of (D : View_Document; E : Positive) return String is
     (if E = Html_Element (D) then "html"
      elsif E = 1 then "body"
      else To_String (D.View.Doc.Nodes (E).Tag_Name));

   overriding function Id_Of (D : View_Document; E : Positive) return String is
     (if E >= Html_Element (D) then ""
      else Trimmed (To_String (D.View.Doc.Nodes (E).Attrs.Id_Attr)));

   --  Work added to the cascades' (Cascade_Work_Factor), saturating.
   procedure Add_Work (Doc : not null Document_Access; Work : Natural) is
   begin
      Doc.Cascade_Work :=
        (if Work >= Natural'Last - Doc.Cascade_Work then Natural'Last
         else Doc.Cascade_Work + Work);
   end Add_Work;

   --  The id of Name, lower case, in Ids; made where Make and
   --  Max_Indexed_Name_Bytes allow it, else 0 when it has none.
   function Name_Id
     (Doc  : not null Document_Access;
      Ids  : in out Name_Id_Maps.Map;
      Name : String;
      Make : Boolean) return Natural
   is
      Position : constant Name_Id_Maps.Cursor := Ids.Find (Name);
   begin
      if Name_Id_Maps.Has_Element (Position) then
         return Name_Id_Maps.Element (Position);
      elsif not Make or else Name'Length > Max_Indexed_Name_Bytes - Doc.Index_Name_Bytes then
         return 0;
      end if;
      Ids.Insert (Name, Natural (Ids.Length) + 1);
      Doc.Index_Name_Bytes := Doc.Index_Name_Bytes + Name'Length;
      return Natural (Ids.Length);
   end Name_Id;

   --  Element E's span, grown to the nodes geometrically.
   procedure Grow_Spans
     (Doc : not null Document_Access; Spans : in out Index_Span_Vectors.Vector)
   is
      use type Ada.Containers.Count_Type;
   begin
      if Spans.Length < Doc.Nodes.Length then
         if Spans.Capacity < Doc.Nodes.Length then
            Spans.Reserve_Capacity
              (Ada.Containers.Count_Type'Max (Doc.Nodes.Length, 2 * Spans.Capacity));
         end if;
         while Spans.Length < Doc.Nodes.Length loop
            Spans.Append (Index_Span'(others => <>));
         end loop;
      end if;
   end Grow_Spans;

   function Span_Of (Spans : Index_Span_Vectors.Vector; E : Positive) return Index_Span is
     (if E <= Spans.Last_Index then Spans.Element (E) else (others => <>));

   package Sort_Ids is new Id_Vectors.Generic_Sorting;

   function Entry_Before (L, R : Attribute_Entry) return Boolean is
     (L.Name < R.Name or else (L.Name = R.Name and then L.First < R.First));

   package Sort_Entries is new Attribute_Entry_Vectors.Generic_Sorting (Entry_Before);

   --  The work reading Bytes of a tag's text stands for.
   function Read_Work (Bytes : Natural) return Natural is
     (Work_Compound * (1 + Bytes / Adi.HTML_Selectors.Step_Bytes));

   --  Whether Lower (a class of Value) is Name: a class attribute read as
   --  written.
   function Lists_Class (Value : String; Name : String) return Boolean is
      I : Natural := Value'First;
   begin
      while I <= Value'Last loop
         while I <= Value'Last and then Is_Whitespace (Value (I)) loop
            I := I + 1;
         end loop;
         declare
            Start : constant Natural := I;
         begin
            while I <= Value'Last and then not Is_Whitespace (Value (I)) loop
               I := I + 1;
            end loop;
            if I > Start and then I - Start = Name'Length
              and then (for all K in 0 .. Name'Length - 1 =>
                          Ada.Characters.Handling.To_Lower (Value (Start + K))
                          = Name (Name'First + K))
            then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Lists_Class;

   --  Element E's classes, lower case, indexed once: a class test then
   --  costs a binary search, however many classes E has.
   procedure Index_Classes (Doc : not null Document_Access; E : Positive)
   with No_Inline
   is
      Value : constant String := To_String (Doc.Nodes (E).Attrs.Class_Attr);
      I     : Natural := Value'First;
      Ids   : Id_Vectors.Vector;
      Room  : constant Natural := Max_Indexed_Classes - Natural (Doc.Class_Pool.Length);
      Fits  : Boolean := True;
   begin
      Grow_Spans (Doc, Doc.Class_Spans);
      while Fits and then I <= Value'Last loop
         while I <= Value'Last and then Is_Whitespace (Value (I)) loop
            I := I + 1;
         end loop;
         declare
            Start : constant Natural := I;
         begin
            while I <= Value'Last and then not Is_Whitespace (Value (I)) loop
               I := I + 1;
            end loop;
            if I > Start then
               Add_Work (Doc, Work_Compound);
               declare
                  Id : constant Natural :=
                    Name_Id (Doc, Doc.Class_Ids, Lower (Value (Start .. I - 1)), True);
               begin
                  --  Room for E's classes, written twice or not, or
                  --  E is not indexed.
                  Fits := Id /= 0 and then Natural (Ids.Length) < Room;
                  if Fits then
                     Ids.Append (Id);
                  end if;
               end;
            end if;
         end;
      end loop;
      if not Fits then
         Doc.Class_Spans.Replace_Element (E, (State => Past_Limit, others => <>));
         return;
      end if;
      Sort_Ids.Sort (Ids);
      declare
         First : constant Positive := Doc.Class_Pool.Last_Index + 1;
      begin
         for K in Ids.First_Index .. Ids.Last_Index loop
            if K = Ids.First_Index or else Ids (K) /= Ids (K - 1) then
               Doc.Class_Pool.Append (Ids (K));
            end if;
         end loop;
         Doc.Class_Spans.Replace_Element
           (E, (State => Indexed, First => First,
                Count => Doc.Class_Pool.Last_Index - First + 1));
      end;
   end Index_Classes;

   overriding function Has_Class
     (D : View_Document; E : Positive; Name : String) return Boolean
   is
      Doc : constant not null Document_Access := D.View.Doc;
   begin
      if E >= Html_Element (D) then
         return False;
      end if;
      if Span_Of (Doc.Class_Spans, E).State = Not_Indexed then
         Index_Classes (Doc, E);
      end if;
      declare
         Span : constant Index_Span := Doc.Class_Spans.Element (E);
      begin
         if Span.State = Past_Limit then
            Add_Work (Doc, Read_Work (Length (Doc.Nodes (E).Attrs.Class_Attr)));
            return Lists_Class (To_String (Doc.Nodes (E).Attrs.Class_Attr), Name);
         end if;
         declare
            Id   : constant Natural := Name_Id (Doc, Doc.Class_Ids, Name, Make => False);
            Low  : Natural := Span.First;
            High : Integer := Span.First + Span.Count - 1;
         begin
            if Id = 0 then
               return False;
            end if;
            while Low <= High loop
               declare
                  Mid : constant Natural := (Low + High) / 2;
                  At_Mid : constant Positive := Doc.Class_Pool.Element (Mid);
               begin
                  if At_Mid = Id then
                     return True;
                  elsif At_Mid < Id then
                     Low := Mid + 1;
                  else
                     High := Mid - 1;
                  end if;
               end;
            end loop;
            return False;
         end;
      end;
   end Has_Class;

   --  Element E's attributes indexed once, each the first written under
   --  its name, as Find_Attribute reads them: its value stays where the
   --  tag's text holds it.
   procedure Index_Attributes (Doc : not null Document_Access; E : Positive)
   with No_Inline
   is
      Found : Attribute_Entry_Vectors.Vector;
      Room  : constant Natural :=
        Max_Indexed_Attributes - Natural (Doc.Attribute_Pool.Length);
      Fits  : Boolean := True;

      procedure Take (Key : String; First : Positive; Last : Natural; Stop : out Boolean) is
         Id : constant Natural := Name_Id (Doc, Doc.Attribute_Ids, Key, True);
      begin
         Add_Work (Doc, Read_Work (Key'Length + Natural'Max (0, Last - First + 1)));
         Fits := Id /= 0 and then Natural (Found.Length) < Room;
         Stop := not Fits;
         if Fits then
            Found.Append (Attribute_Entry'(Name => Id, First => First, Last => Last));
         end if;
      end Take;
   begin
      Grow_Spans (Doc, Doc.Attribute_Spans);
      Scan_Attributes (To_String (Doc.Nodes (E).Attrs.Raw_Attrs), Take'Access);
      Sort_Entries.Sort (Found);
      if not Fits then
         Doc.Attribute_Spans.Replace_Element (E, (State => Past_Limit, others => <>));
         return;
      end if;
      declare
         First : constant Positive := Doc.Attribute_Pool.Last_Index + 1;
      begin
         for K in Found.First_Index .. Found.Last_Index loop
            if K = Found.First_Index or else Found (K).Name /= Found (K - 1).Name then
               Doc.Attribute_Pool.Append (Found (K));
            end if;
         end loop;
         Doc.Attribute_Spans.Replace_Element
           (E, (State => Indexed, First => First,
                Count => Doc.Attribute_Pool.Last_Index - First + 1));
      end;
   end Index_Attributes;

   --  Raw (First .. Last), character references decoded, from 1.
   function Value_At (Raw : Unbounded_String; First : Positive; Last : Natural) return String is
   begin
      if Last < First then
         return "";
      end if;
      declare
         S : String renames Slice (Raw, First, Last);
      begin
         if Ada.Strings.Fixed.Index (S, "&") > 0 then
            return Decode_Entities (S);
         end if;
         return R : String (1 .. S'Length) do
            R := S;
         end return;
      end;
   end Value_At;

   overriding function Attribute_Of
     (D : View_Document; E : Positive; Name : String; Found : out Boolean)
      return String
   is
      Doc : constant not null Document_Access := D.View.Doc;

      --  E's value for Name, from the index or, past its limits, from
      --  the tag's text as written.
      function Own_Value return String is
      begin
         if Span_Of (Doc.Attribute_Spans, E).State = Not_Indexed then
            Index_Attributes (Doc, E);
         end if;
         declare
            Span : constant Index_Span := Doc.Attribute_Spans.Element (E);
         begin
            if Span.State = Past_Limit then
               Add_Work (Doc, Read_Work (Length (Doc.Nodes (E).Attrs.Raw_Attrs)));
               return Find_Attribute (To_String (Doc.Nodes (E).Attrs.Raw_Attrs), Name, Found);
            end if;
            declare
               Id   : constant Natural :=
                 Name_Id (Doc, Doc.Attribute_Ids, Lower (Name), Make => False);
               Low  : Natural := Span.First;
               High : Integer := Span.First + Span.Count - 1;
            begin
               if Id /= 0 then
                  while Low <= High loop
                     declare
                        Mid    : constant Natural := (Low + High) / 2;
                        At_Mid : constant Attribute_Entry := Doc.Attribute_Pool.Element (Mid);
                     begin
                        if At_Mid.Name = Id then
                           Found := True;
                           return Value_At (Doc.Nodes (E).Attrs.Raw_Attrs, At_Mid.First, At_Mid.Last);
                        elsif At_Mid.Name < Id then
                           Low := Mid + 1;
                        else
                           High := Mid - 1;
                        end if;
                     end;
                  end loop;
               end if;
               return "";
            end;
         end;
      end Own_Value;
   begin
      Found := False;
      if E >= Html_Element (D) then
         return "";
      end if;
      declare
         Value : constant String := Own_Value;
      begin
         --  A details element's open is its state, which a click turns.
         if Name'Length = 4 and then Lower (Name) = "open"
           and then not Doc.Details.Is_Empty
           and then Doc.Details.Contains (E)
         then
            declare
               State : constant Details_State := Doc.Details.Element (E);
            begin
               Found := State.Open;
               return (if State.Open and then State.Written_Open then Value else "");
            end;
         end if;
         return Value;
      end;
   end Attribute_Of;

   overriding function Parent_Of (D : View_Document; E : Positive) return Natural is
     (if E >= Html_Element (D) then 0
      elsif E = 1 then Html_Element (D)
      else D.View.Doc.Nodes (E).Parent);

   --  The element sibling Step away from E among its parent's children.
   function Element_Sibling
     (D : View_Document'Class; E : Positive; Step : Integer) return Natural
   is
   begin
      if E = 1 or else E >= Html_Element (D) then
         return 0;
      end if;
      declare
         Kids : Node_Index_Vectors.Vector renames
           D.View.Doc.Nodes.Constant_Reference (D.View.Doc.Nodes (E).Parent).Children;
         K    : Integer := D.View.Doc.Nodes (E).Position;
      begin
         if K = 0 then
            return 0;
         end if;
         loop
            K := K + Step;
            exit when K < Kids.First_Index or else K > Kids.Last_Index;
            if Kids (K) > 0 and then D.View.Doc.Nodes (Kids (K)).Kind = Element_Node then
               return Kids (K);
            end if;
         end loop;
         return 0;
      end;
   end Element_Sibling;

   overriding function Previous_Sibling_Of
     (D : View_Document; E : Positive) return Natural is
     (Element_Sibling (D, E, -1));

   overriding function Next_Sibling_Of
     (D : View_Document; E : Positive) return Natural is
     (Element_Sibling (D, E, +1));

   package Type_Count_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Positive,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   --  The places of Parent's element children, made at once: the tags
   --  folded to lower case, each a count kept per tag, so a parent of N
   --  children costs N rather than N squared.
   procedure Place_Children (Doc : not null Document_Access; Parent : Positive)
   with No_Inline
   is
      use type Ada.Containers.Count_Type;
      Kids    : Node_Index_Vectors.Vector renames
        Doc.Nodes.Constant_Reference (Parent).Children;
      Count   : Natural := 0;
      Of_Type : Type_Count_Maps.Map;

      function Is_Element (K : Natural) return Boolean is
        (K > 0 and then Doc.Nodes (K).Kind = Element_Node);
   begin
      --  Grown geometrically, as Ensure_Cascade grows Cascades:
      --  generated nodes arrive one at a time.
      if Doc.Sibling_Places.Length < Doc.Nodes.Length then
         if Doc.Sibling_Places.Capacity < Doc.Nodes.Length then
            Doc.Sibling_Places.Reserve_Capacity
              (Ada.Containers.Count_Type'Max
                 (Doc.Nodes.Length, 2 * Doc.Sibling_Places.Capacity));
         end if;
         while Doc.Sibling_Places.Length < Doc.Nodes.Length loop
            Doc.Sibling_Places.Append (Sibling_Place'(others => 0));
         end loop;
      end if;
      for K of Kids loop
         if Is_Element (K) then
            Count := Count + 1;
            declare
               Tag : constant String := Lower (To_String (Doc.Nodes (K).Tag_Name));
               At_Tag : constant Type_Count_Maps.Cursor := Of_Type.Find (Tag);
               Seen   : Positive := 1;
            begin
               if Type_Count_Maps.Has_Element (At_Tag) then
                  Seen := Type_Count_Maps.Element (At_Tag) + 1;
                  Of_Type.Replace_Element (At_Tag, Seen);
               else
                  Of_Type.Insert (Tag, 1);
               end if;
               Doc.Sibling_Places (K) := (First         => Count,
                                          Last          => 0,
                                          First_Of_Type => Seen,
                                          Last_Of_Type  => 0);
            end;
         end if;
      end loop;
      for K of Kids loop
         if Is_Element (K) then
            declare
               Place : Sibling_Place renames Doc.Sibling_Places.Reference (K);
            begin
               Place.Last := Count - Place.First + 1;
               Place.Last_Of_Type :=
                 Of_Type (Lower (To_String (Doc.Nodes (K).Tag_Name)))
                 - Place.First_Of_Type + 1;
            end;
         end if;
      end loop;
   end Place_Children;

   --  Read from the places made for E's parent. body, the html element
   --  and a generated node have no element siblings.
   overriding function Sibling_Position
     (D : View_Document; E : Positive; From_End, Of_Type : Boolean) return Positive
   is
      use type Ada.Containers.Count_Type;
      Doc : constant not null Document_Access := D.View.Doc;

      function Place_Of (Place : Sibling_Place) return Positive is
        (if Of_Type then (if From_End then Place.Last_Of_Type else Place.First_Of_Type)
         else (if From_End then Place.Last else Place.First));
   begin
      if E = 1 or else E >= Html_Element (D) then
         return 1;
      end if;
      if Doc.Sibling_Places.Length >= Ada.Containers.Count_Type (E) then
         declare
            Place : constant Sibling_Place := Doc.Sibling_Places.Element (E);
         begin
            if Place.First /= 0 then
               return Place_Of (Place);
            end if;
         end;
      end if;
      declare
         Held : Node renames Doc.Nodes.Constant_Reference (E).Element.all;
      begin
         if Held.Kind /= Element_Node or else Held.Position = 0 then
            return Adi.HTML_Selectors.Sibling_Position
              (Adi.HTML_Selectors.Document (D), E, From_End, Of_Type);
         end if;
         if Doc.Sibling_Places.Length < Ada.Containers.Count_Type (E)
           or else Doc.Sibling_Places (E).First = 0
         then
            Place_Children (Doc, Held.Parent);
         end if;
      end;
      --  A node its parent does not list among its children has no
      --  place there: walked as the matcher would.
      if Doc.Sibling_Places.Element (E).First = 0 then
         return Adi.HTML_Selectors.Sibling_Position
           (Adi.HTML_Selectors.Document (D), E, From_End, Of_Type);
      end if;
      return Place_Of (Doc.Sibling_Places.Element (E));
   end Sibling_Position;

   --  The html element above body holds only body.
   overriding function First_Child_Of (D : View_Document; E : Positive) return Natural is
   begin
      if E = Html_Element (D) then
         return 1;
      elsif E > Html_Element (D) then
         return 0;
      end if;
      for K of D.View.Doc.Nodes.Constant_Reference (E).Children loop
         if K > 0 and then D.View.Doc.Nodes (K).Kind = Element_Node then
            return K;
         end if;
      end loop;
      return 0;
   end First_Child_Of;

   --  The html element above body holds it.
   overriding function Has_No_Children (D : View_Document; E : Positive) return Boolean is
     (E <= Natural (D.View.Doc.Nodes.Length)
      and then D.View.Doc.Nodes (E).Kind = Element_Node
      and then D.View.Doc.Nodes (E).Children.Is_Empty);

   --  The hovered or pressed element, and every element it is inside.
   overriding function In_State
     (D : View_Document; E : Positive; State : Adi.HTML_Selectors.Dynamic_State)
      return Boolean
   is
      use type Adi.HTML_Selectors.Dynamic_State;
      P : Natural :=
        (if State /= Adi.HTML_Selectors.Hovered then D.View.Doc.Active_Node
         elsif Get_States (D.View.all) (State_Hovered) then D.View.Doc.Hovered_Node
         else 0);
   begin
      while P /= 0 loop
         if P = E then
            return True;
         end if;
         P := Parent_Of (D, P);
      end loop;
      return False;
   end In_State;

   --  The names of the attributes a start tag's text holds, lower case.
   procedure Each_Attribute_Name
     (Tag_Content : String;
      Process     : not null access procedure (Name : String))
   is
      I : Integer := Tag_Content'First;

      procedure Skip_Spaces is
      begin
         while I <= Tag_Content'Last and then Is_Whitespace (Tag_Content (I)) loop
            I := I + 1;
         end loop;
      end Skip_Spaces;
   begin
      while I <= Tag_Content'Last loop
         Skip_Spaces;
         exit when I > Tag_Content'Last or else Tag_Content (I) = '>';
         declare
            Start : constant Integer := I;
         begin
            while I <= Tag_Content'Last
              and then not Is_Whitespace (Tag_Content (I))
              and then Tag_Content (I) /= '='
              and then Tag_Content (I) /= '>'
            loop
               I := I + 1;
            end loop;
            if I = Start then
               I := I + 1;
            else
               Process (Lower (Tag_Content (Start .. I - 1)));
               Skip_Spaces;
               --  Past its value.
               if I <= Tag_Content'Last and then Tag_Content (I) = '=' then
                  I := I + 1;
                  Skip_Spaces;
                  if I <= Tag_Content'Last
                    and then (Tag_Content (I) = '"' or else Tag_Content (I) = ''')
                  then
                     declare
                        Quote : constant Character := Tag_Content (I);
                     begin
                        I := I + 1;
                        while I <= Tag_Content'Last and then Tag_Content (I) /= Quote loop
                           I := I + 1;
                        end loop;
                        I := I + 1;
                     end;
                  else
                     while I <= Tag_Content'Last
                       and then not Is_Whitespace (Tag_Content (I))
                       and then Tag_Content (I) /= '>'
                     loop
                        I := I + 1;
                     end loop;
                  end if;
               end if;
            end if;
         end;
      end loop;
   end Each_Attribute_Name;

   function Ancestor_Key
     (Kind : Adi.HTML_Selectors.Name_Kind; Name : String) return Ada.Containers.Hash_Type is
     (Ada.Strings.Hash
        ((case Kind is
             when Adi.HTML_Selectors.Tag_Name   => "t:",
             when Adi.HTML_Selectors.Id_Name    => "i:",
             when Adi.HTML_Selectors.Class_Name => "c:") & Name));

   procedure Mark (S : in out Name_Signature; Key : Ada.Containers.Hash_Type) is
      use type Interfaces.Unsigned_64;
      K      : constant Interfaces.Unsigned_64 := Interfaces.Unsigned_64 (Key);
      First  : constant Natural := Natural (K mod 256);
      Second : constant Natural := Natural ((K / 256) mod 256);
   begin
      S (First / 64) := S (First / 64) or Interfaces.Shift_Left (1, First mod 64);
      S (Second / 64) := S (Second / 64) or Interfaces.Shift_Left (1, Second mod 64);
   end Mark;

   function Covers (Have, Need : Name_Signature) return Boolean is
     (for all W in Name_Signature'Range => Interfaces."=" (Interfaces."and" (Have (W), Need (W)), Need (W)));

   --  The names node P carries for the elements below it: its type, id
   --  and classes, lower case.
   procedure Mark_Own_Names
     (Doc : View_Document; P : Positive; Present : in out Name_Signature)
   with No_Inline
   is
   begin
      Mark (Present, Ancestor_Key (Adi.HTML_Selectors.Tag_Name, Lower (Doc.Tag_Of (P))));
      if Doc.Id_Of (P) /= "" then
         Mark (Present, Ancestor_Key (Adi.HTML_Selectors.Id_Name, Lower (Doc.Id_Of (P))));
      end if;
      if P <= Natural (Doc.View.Doc.Nodes.Length) then
         declare
            Classes : constant String :=
              Lower (To_String (Doc.View.Doc.Nodes (P).Attrs.Class_Attr));
            I       : Natural := Classes'First;
         begin
            while I <= Classes'Last loop
               while I <= Classes'Last and then Is_Whitespace (Classes (I)) loop
                  I := I + 1;
               end loop;
               declare
                  Start : constant Natural := I;
               begin
                  while I <= Classes'Last and then not Is_Whitespace (Classes (I)) loop
                     I := I + 1;
                  end loop;
                  if I > Start then
                     Mark (Present,
                           Ancestor_Key (Adi.HTML_Selectors.Class_Name, Classes (Start .. I - 1)));
                     Add_Work (Doc.View.Doc, 1);
                  end if;
               end;
            end loop;
         end;
      end if;
   end Mark_Own_Names;

   --  The names E's ancestors carry, each node's made from its parent's
   --  and kept until the cascades are dropped. The html element has
   --  none above it.
   function Names_Above (Doc : View_Document; E : Positive) return Name_Signature is
      use type Ada.Containers.Count_Type;
      State : constant not null Document_Access := Doc.View.Doc;
   begin
      if E > Natural (State.Nodes.Length) then
         return [others => 0];
      end if;
      --  Grown geometrically, as Place_Children grows Sibling_Places.
      if State.Ancestors_Above.Length < State.Nodes.Length then
         if State.Ancestors_Above.Capacity < State.Nodes.Length then
            State.Ancestors_Above.Reserve_Capacity
              (Ada.Containers.Count_Type'Max
                 (State.Nodes.Length, 2 * State.Ancestors_Above.Capacity));
         end if;
         while State.Ancestors_Above.Length < State.Nodes.Length loop
            State.Ancestors_Above.Append (Ancestor_Names'(others => <>));
         end loop;
      end if;
      if not State.Ancestors_Above (E).Made then
         declare
            Chain : Node_Index_Vectors.Vector;
            P     : Natural := E;
         begin
            while P /= 0 and then P <= Natural (State.Nodes.Length)
              and then not State.Ancestors_Above (P).Made
            loop
               Chain.Append (P);
               P := Doc.Parent_Of (P);
            end loop;
            for K in reverse Chain.First_Index .. Chain.Last_Index loop
               declare
                  Child  : constant Positive := Chain (K);
                  Parent : constant Natural := Doc.Parent_Of (Child);
                  Above  : Name_Signature := [others => 0];
               begin
                  if Parent /= 0 then
                     Above := Names_Above (Doc, Parent);
                     Mark_Own_Names (Doc, Parent, Above);
                  end if;
                  State.Ancestors_Above (Child) := (Made => True, Names => Above);
               end;
            end loop;
         end;
      end if;
      return State.Ancestors_Above (E).Names;
   end Names_Above;

   package Order_Key_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Interfaces.Unsigned_64,
      "=" => Interfaces."=");
   package Sort_Keys is new Order_Key_Vectors.Generic_Sorting (Interfaces."<");

   --  The bits of an Order key holding the rule's index.
   Index_Mask : constant Interfaces.Unsigned_64 :=
     Interfaces.Unsigned_64 (2 ** Order_Shift - 1);

   --  The work the cascades may do before the document's sheets are no
   --  longer matched.
   function Cascade_Budget (Self : Html_View) return Natural is
     (Natural'Max
        (Min_Cascade_Work,
         Natural'Min (Natural'Last / Cascade_Work_Factor, Natural (Self.Doc.Nodes.Length))
         * Cascade_Work_Factor));

   function Matching_Rules
     (Self  : Html_View;
      E     : Positive;
      Index : Rule_Index) return Rule_Index_Vectors.Vector
   is
      Doc   : View_Document (Self'Unrestricted_Access);
      State : constant not null Document_Access := Self.Doc;
      Tag   : constant String := Lower (Doc.Tag_Of (E));
      Id    : constant String := Lower (Doc.Id_Of (E));
      Real  : constant Boolean := E <= Natural (Self.Doc.Nodes.Length);
      Class_Value : constant String :=
        (if Real then Lower (To_String (Self.Doc.Nodes (E).Attrs.Class_Attr)) else "");
      --  The rules matched, each its Order with its index.
      Hits : Order_Key_Vectors.Vector;
      --  The names E's ancestors carry.
      Present : constant Name_Signature := Names_Above (Doc, E);
      Budget  : constant Natural := Cascade_Budget (Self);
      --  The work ran out while E was matched: it keeps the default
      --  sheet's rules alone.
      Cut_Here : Boolean := False;

      procedure Count (Work : Natural) is
      begin
         Add_Work (State, Work);
      end Count;

      --  Whether rule R matches E: its selector matched once for every
      --  rule written with it.
      function Rule_Matches (R : Positive; Filter : Rule_Filter) return Boolean is
         Memo  : constant Match_Memo := State.Match_Memos.Element (Filter.First_Same);
         Own   : constant Boolean := R <= State.Default_Rule_Last;
         Steps : Natural;
         Hit   : Boolean;
      begin
         Count (1);
         if Memo.Stamp = State.Match_Stamp then
            return Memo.Matched;
         end if;
         if not Own and then State.Cascade_Work >= Budget then
            Cut_Here := True;
            return False;
         end if;
         Steps := 0;
         Hit := Covers (Present, Filter.Ancestors)
           and then Adi.HTML_Selectors.Matches
             (State.Sheet_Rules.Constant_Reference (R).Selector, Doc, E,
              Limit => (if Own then Natural'Last
                        else (Budget - State.Cascade_Work + Work_Compound - 1) / Work_Compound),
              Steps => Steps);
         Count (Natural'Min (Steps, Natural'Last / Work_Compound) * Work_Compound);
         if not Own and then State.Cascade_Work >= Budget and then not Hit then
            --  It gave up for want of work, or used the last of it: an
            --  outcome either way is not kept.
            Cut_Here := True;
            return False;
         end if;
         State.Match_Memos.Replace_Element
           (Filter.First_Same, (Stamp => State.Match_Stamp, Matched => Hit));
         return Hit;
      end Rule_Matches;

      --  A bucket holds the default sheet's rules first: once the work
      --  has run out, the rest of it is the document's.
      procedure Try (Rules : Rule_Index_Vectors.Vector) is
      begin
         for R of Rules loop
            if R > State.Default_Rule_Last and then State.Cascade_Work >= Budget then
               Cut_Here := True;
               exit;
            end if;
            declare
               Filter : constant Rule_Filter := State.Rule_Filters.Element (R);
            begin
               if Rule_Matches (R, Filter) then
                  Count (Work_Matched_Rule);
                  Hits.Append (Interfaces."or" (Filter.Order, Interfaces.Unsigned_64 (R)));
               end if;
            end;
         end loop;
      end Try;

      procedure Add (Map : Rule_Buckets.Map; Key : String) is
         Position : constant Rule_Buckets.Cursor :=
           (if Key = "" then Rule_Buckets.No_Element else Map.Find (Key));
      begin
         if Rule_Buckets.Has_Element (Position) then
            Try (Map.Constant_Reference (Position));
         end if;
      end Add;

      procedure Add_Attribute (Name : String) is
      begin
         Count (1);
         Add (Index.By_Attribute, Name);
      end Add_Attribute;

      Unique : Rule_Index_Vectors.Vector;
   begin
      if State.Match_Stamp = Natural'Last then
         for M of State.Match_Memos loop
            M.Stamp := 0;
         end loop;
         State.Match_Stamp := 0;
      end if;
      State.Match_Stamp := State.Match_Stamp + 1;

      Try (Index.Any);
      Add (Index.By_Tag, Tag);
      Add (Index.By_Id, Id);
      declare
         I : Natural := Class_Value'First;
      begin
         while I <= Class_Value'Last loop
            while I <= Class_Value'Last and then Is_Whitespace (Class_Value (I)) loop
               I := I + 1;
            end loop;
            declare
               Start : constant Natural := I;
            begin
               while I <= Class_Value'Last and then not Is_Whitespace (Class_Value (I)) loop
                  I := I + 1;
               end loop;
               if I > Start then
                  Count (1);
                  Add (Index.By_Class, Class_Value (Start .. I - 1));
               end if;
            end;
         end loop;
      end;
      if Real and then not Index.By_Attribute.Is_Empty then
         Each_Attribute_Name
           (To_String (Self.Doc.Nodes (E).Attrs.Raw_Attrs), Add_Attribute'Access);
         --  A details element opened by a click, its tag without open.
         if not Self.Doc.Details.Is_Empty and then Self.Doc.Details.Contains (E)
           and then Self.Doc.Details.Element (E).Open
           and then not Self.Doc.Details.Element (E).Written_Open
         then
            Add_Attribute ("open");
         end if;
      end if;

      --  By specificity, then as written. A class or an attribute
      --  written twice files its rules twice.
      if not Sort_Keys.Is_Sorted (Hits) then
         Sort_Keys.Sort (Hits);
      end if;
      for Key of Hits loop
         declare
            R : constant Positive :=
              Positive (Interfaces."and" (Key, Index_Mask));
         begin
            if (Unique.Is_Empty or else Unique.Last_Element /= R)
              and then (not Cut_Here or else R <= State.Default_Rule_Last)
            then
               Unique.Append (R);
            end if;
         end;
      end loop;
      if Cut_Here then
         State.Cascade_Cut := True;
         if Adi.Build_Profile.Is_Development and then not State.Cut_Reported then
            State.Cut_Reported := True;
            Adi.Log.Warning
              ("Html_View: matching selectors took the cascades' work budget"
               & Natural'Image (Budget) & " (Cascade_Work_Factor); elements"
               & " cascaded from here on take the default sheet's rules alone");
         end if;
      end if;
      return Unique;
   end Matching_Rules;

   --  Element E's pseudo-element's rules: the sheet's, its !important
   --  ones last. It is inline unless they say otherwise.
   function Pseudo_Rules
     (Self   : in out Html_View;
      Hits   : Rule_Index_Vectors.Vector;
      Pseudo : Adi.HTML_Selectors.Pseudo_Element;
      Values : Adi.CSS_Parser.Custom_Property_Maps.Map) return Rule_Slots
   is
   begin
      return L : Rule_Slots := Tag_Default_Slots ("") do
         Merge_Matched (Self, L, Hits, False, Values, Pseudo);
         Merge_Matched (Self, L, Hits, True, Values, Pseudo);
         Intern_Lines (L);
      end return;
   end Pseudo_Rules;

   --  Element E is the document's html element, under the parse root.
   function Is_Root_Html (Self : Html_View; E : Positive) return Boolean is
     (Self.Doc.Nodes.Constant_Reference (E).Kind = Element_Node
      and then Self.Doc.Nodes.Constant_Reference (E).Parent = 1
      and then Self.Doc.Nodes.Constant_Reference (E).Namespace = HTML_Namespace
      and then Self.Doc.Nodes.Constant_Reference (E).Tag_Name = "html");

   --  L leaves overflow visible on both axes.
   function Overflow_Visible (L : Rule_Slots) return Boolean is
     ((State_Of (L, Prop_Overflow_X) /= Valued
       or else Overflow_Of (Value_Of (L, Prop_Overflow_X)) = Overflow_Visible)
      and then (State_Of (L, Prop_Overflow_Y) /= Valued
                or else Overflow_Of (Value_Of (L, Prop_Overflow_Y)) = Overflow_Visible));

   --  The background html's own rules give, for the canvas.
   procedure Note_Html_Background
     (Self      : in out Html_View;
      Html_Hits : Rule_Index_Vectors.Vector;
      Body_Hits : Rule_Index_Vectors.Vector;
      Inline    : Inline_Style_Cache_Entry;
      Values    : Adi.CSS_Parser.Custom_Property_Maps.Map)
   with No_Inline
   is
      L : Rule_Slots;
      function Names_Height (L : Rule_Slots) return Boolean is
        (Set_Properties (L) (Prop_Height));
   begin
      Merge_Matched (Self, L, Html_Hits, False, Values);
      Merge_Matched (Self, L, Html_Hits, True, Values);
      Intern_Lines (L);
      Self.Doc.Html_Background :=
        (case State_Of (L, Prop_Background_Color) is
            when Absent  => Opt_Bg_Color.Unset,
            when Cleared => Opt_Bg_Color.Cleared,
            when Valued  => Opt_Bg_Color.Val (Color_Of (Value_Of (L, Prop_Background_Color))));
      Self.Doc.Html_Background_Image :=
        (case State_Of (L, Prop_Background_Image) is
            when Absent  => Opt_Bg_Image.Unset,
            when Cleared => Opt_Bg_Image.Cleared,
            when Valued  =>
              Opt_Bg_Image.Val (Background_Image_Of (Value_Of (L, Prop_Background_Image))));
      Self.Doc.Html_Overflow_Visible := Overflow_Visible (L);
      Self.Doc.Html_Height :=
        (case State_Of (L, Prop_Height) is
            when Absent  => Opt_Size.Unset,
            when Cleared => Opt_Size.Cleared,
            when Valued  => Opt_Size.Val (Size_Of (Value_Of (L, Prop_Height))));
      --  What body's own rules name, each part asked in turn as the
      --  cascade reads them.
      L := Empty_Rule_Slots;
      Merge_Matched (Self, L, Body_Hits, False, Values);
      if Names_Height (L)
        or else Set_Properties (Self.Doc.Inline_Slots, Inline.Rules) (Prop_Height)
      then
         Self.Doc.Body_Sets_Height := True;
      else
         L := Empty_Rule_Slots;
         Merge_Matched (Self, L, Body_Hits, True, Values);
         Self.Doc.Body_Sets_Height :=
           Names_Height (L) or else Set_Properties (Self.Doc.Inline_Slots, Inline.Important) (Prop_Height);
      end if;
   end Note_Html_Background;

   --  An element's rules: its tag's defaults, then presentational
   --  attributes, then the sheet in cascade order, then its style
   --  attribute; and its custom properties, which settle the
   --  declarations naming a var().
   --  A cascade as computed, before its rules go to Cascade_Slots.
   type Computed_Cascade is record
      Valid      : Boolean := False;
      Customs    : Natural := 0;
      Align      : Descendant_Align := Align_None;
      Aligned_By : Descendant_Align := Align_None;
   end record;

   --  The root's overflow, or body's where the root's is visible, goes
   --  to the viewport, and the element it came from is visible (CSS
   --  Overflow 3, 3.3). html and body are one box here, so it is
   --  visible whichever gave it; the view is the viewport, which
   --  scrolls as the widget's own overflow says and never across.
   procedure Without_Overflow (L : in out Rule_Slots) is
   begin
      Remove_Property (L, Prop_Overflow_X);
      Remove_Property (L, Prop_Overflow_Y);
   end Without_Overflow;

   --  A ::before or ::after node's: its element's pseudo-element rules.
   procedure Generated_Cascade
     (Self    : in out Html_View;
      Tag     : String;
      Parent  : Positive;
      Rules   : out Rule_Slots;
      C       : out Computed_Cascade)
   with No_Inline
   is
      No_Hits : Rule_Index_Vectors.Vector;
   begin
      declare
         Pseudo  : constant Adi.HTML_Selectors.Pseudo_Element :=
           (if Tag = "::before" then Adi.HTML_Selectors.Before else Adi.HTML_Selectors.After);
         Hits    : constant Rule_Index_Vectors.Vector :=
           Matching_Rules (Self, Parent, Self.Doc.Pseudo_Index);
         Customs : constant Natural :=
           Custom_Set_Of (Self, Self.Doc.Cascades (Parent).Customs, Hits, No_Hits, (others => <>), Pseudo);
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
      begin
         Rules := Pseudo_Rules (Self, Hits, Pseudo, Values);
         C := (Valid => True, Customs => Customs,
               Align => Self.Doc.Cascades (Parent).Align,
               Aligned_By => Self.Doc.Cascades (Parent).Align);
      end;
   end Generated_Cascade;

   --  The parse root's, which is body: the html element above it has no
   --  box of its own, and its rules fold into body's.
   procedure Root_Cascade
     (Self  : in out Html_View;
      Attrs : Element_Attributes;
      L     : out Rule_Slots;
      C     : out Computed_Cascade)
   with No_Inline
   is
   begin
      declare
         Html_Hits : constant Rule_Index_Vectors.Vector :=
           Matching_Rules (Self, Natural (Self.Doc.Nodes.Length) + 1, Self.Doc.Element_Index);
         Body_Hits : constant Rule_Index_Vectors.Vector :=
           Matching_Rules (Self, 1, Self.Doc.Element_Index);
         Inline    : constant Inline_Style_Cache_Entry :=
           Inline_Style (Self, To_String (Attrs.Style_Attr));
         Customs   : constant Natural := Custom_Set_Of (Self, 0, Body_Hits, Html_Hits, Inline);
         Values    : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
      begin
         L := Tag_Default_Slots ("body");
         Merge_Into (L, Root_Direction_Hint (Self));
         Note_Html_Background (Self, Html_Hits, Body_Hits, Inline, Values);
         --  html's rules under body's, as a parent's values under its
         --  child's; each by origin first: the default sheet's, the
         --  document's, the style attribute, then the !important ones
         --  the other way.
         Merge_Matched (Self, L, Html_Hits, False, Values);
         Merge_Matched (Self, L, Body_Hits, False, Values);
         Merge_Into (L, Self.Doc.Inline_Slots, Inline.Rules);
         Merge_Settled (Self, L, Inline.Pending, Values);
         Merge_Matched (Self, L, Html_Hits, True, Values);
         Merge_Matched (Self, L, Body_Hits, True, Values, Origin => Document_Origin);
         Merge_Into (L, Self.Doc.Inline_Slots, Inline.Important);
         Merge_Settled (Self, L, Inline.Important_Pending, Values);
         Merge_Matched (Self, L, Body_Hits, True, Values, Origin => Default_Origin);
         Intern_Lines (L);
         Without_Overflow (L);
         C := (Valid      => True,
               Customs    => Customs,
               Align      => Align_None,
               Aligned_By => Align_None);
      end;
   end Root_Cascade;

   procedure Compute_Cascade_Rules
     (Self    : in out Html_View;
      Element : Positive;
      L       : out Rule_Slots;
      C       : out Computed_Cascade)
   is
      Tag    : constant String := To_String (Self.Doc.Nodes (Element).Tag_Name);
      Attrs  : constant Element_Attributes := Self.Doc.Nodes (Element).Attrs;
      Parent : constant Natural := Self.Doc.Nodes (Element).Parent;
      No_Hits : Rule_Index_Vectors.Vector;
   begin
      --  The parent's custom properties first: an element's start from them.
      if Parent /= 0 then
         Ensure_Cascade (Self, Parent);
      end if;

      if Self.Doc.Nodes (Element).Generated then
         Generated_Cascade (Self, Tag, Parent, L, C);
         return;
      end if;

      if Element = 1 then
         Root_Cascade (Self, Attrs, L, C);
         return;
      end if;

      --  The default sheet, presentational hints, the document's sheets,
      --  the style attribute; then the !important ones: the sheets', the
      --  attribute's, the default sheet's.
      declare
         Hits    : constant Rule_Index_Vectors.Vector :=
           Matching_Rules (Self, Element, Self.Doc.Element_Index);
         Inline  : constant Inline_Style_Cache_Entry :=
           (if Length (Attrs.Style_Attr) = 0 then No_Inline_Style
            else Inline_Style (Self, To_String (Attrs.Style_Attr)));
         Customs : constant Natural :=
           Custom_Set_Of (Self, (if Parent = 0 then 0 else Self.Doc.Cascades (Parent).Customs),
                       Hits, No_Hits, Inline);
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
         Hints     : Rule_Slots;
         Own       : Descendant_Align;
         Has_Align : Boolean;
         Inherited : constant Descendant_Align :=
           (if Parent = 0 then Align_None else Self.Doc.Cascades (Parent).Align);
         --  A text-align named by the document, the style attribute or a
         --  default !important rule: above where Own comes from, the tag
         --  (center, with the default sheet) or the hints.
         Above     : Boolean := False;
         --  One origin's rules, gathered to see whether they name
         --  text-align before they go into L.
         Group     : Rule_Slots;

         procedure Over (S : Rule_Slots) is
         begin
            if Slot_Count (S) > 0 then
               Above := Above or else Set_Properties (S) (Prop_Text_Align);
               Merge_Into (L, S);
            end if;
         end Over;

         procedure Over_Group is
         begin
            Over (Group);
            Group := Empty_Rule_Slots;
         end Over_Group;

         procedure Over (S : Rule_Span) is
         begin
            if S.Count > 0 then
               Above := Above or else Set_Properties (Self.Doc.Inline_Slots, S) (Prop_Text_Align);
               Merge_Into (L, Self.Doc.Inline_Slots, S);
            end if;
         end Over;
      begin
         --  A row is middle-aligned directly in a table; in a row group
         --  it takes the group's, as cells take the row's.
         L :=
           (if Tag = "tr" and then not Is_Tag (Self, Parent, "table") then Tag_Default_Slots ("div")
            else Tag_Default_Slots (Tag, Quirks => Self.Doc.Mode = Quirks));
         Presentational_Hints (Self, Element, Hints, Own, Has_Align);
         Direction_Hints (Self, Element, Tag, Hints);
         --  An outermost svg's presentation attributes stand with them.
         if Self.Doc.Nodes (Element).Namespace = SVG_Namespace then
            Add_Outer_Presentation_Hints (Self, Element, Hints);
         end if;
         --  The default sheet stands with the tag defaults: a text-align of
         --  its own on center leaves center's alignment.
         Merge_Matched (Self, L, Hits, False, Values, Origin => Default_Origin);
         Merge_Into (L, Hints);
         Merge_Matched (Self, Group, Hits, False, Values, Origin => Document_Origin);
         Over_Group;
         Over (Inline.Rules);
         Merge_Settled (Self, Group, Inline.Pending, Values);
         Over_Group;
         Merge_Matched (Self, Group, Hits, True, Values, Origin => Document_Origin);
         Over_Group;
         Over (Inline.Important);
         Merge_Settled (Self, Group, Inline.Important_Pending, Values);
         Over_Group;
         Merge_Matched (Self, Group, Hits, True, Values, Origin => Default_Origin);
         Over_Group;
         Intern_Lines (L);
         --  The html element's overflow goes to the viewport, and, while
         --  that is visible, that of the body element in it (Root_Cascade).
         --  html's is not visible when its rules as the root's
         --  (Note_Html_Background, first) or its own set one.
         if Is_Root_Html (Self, Element) then
            Self.Doc.Html_Overflow_Visible :=
              Self.Doc.Html_Overflow_Visible and then Overflow_Visible (L);
            Without_Overflow (L);
         elsif Element = Self.Doc.Body_Element
           and then Self.Doc.Html_Overflow_Visible
           and then (Parent = 1 or else Is_Root_Html (Self, Parent))
         then
            Without_Overflow (L);
         end if;
         --  The alignment travels with text-align, as browsers carry it:
         --  a text-align of the element's own ends it, and one of a rule
         --  overrides the element's own alignment.
         C := (Valid      => True,
               Customs    => Customs,
               Align      =>
                 (if Own /= Align_None and then not Above then Own
                  elsif State_Of (L, Prop_Text_Align) = Valued then Align_None
                  else Inherited),
               Aligned_By => (if Has_Align then Align_None else Inherited));
      end;
   end Compute_Cascade_Rules;

   procedure SVG_Content_Cascade
     (Self           : in out Html_View;
      Element        : Positive;
      Parent_Customs : Natural;
      Parent_Opacity : Opacity_Value;
      Parent_Display : Display_Value;
      Rules          : out Rule_Slots;
      Customs        : out Natural)
   is
      Attrs   : Element_Attributes renames Self.Doc.Nodes.Constant_Reference (Element).Attrs;
      No_Hits : Rule_Index_Vectors.Vector;
      --  The document's rules alone: the default sheet is HTML's.
      Hits    : Rule_Index_Vectors.Vector;
      Inline  : constant Inline_Style_Cache_Entry :=
        (if Length (Attrs.Style_Attr) = 0 then No_Inline_Style
         else Inline_Style (Self, To_String (Attrs.Style_Attr)));
      L       : Rule_Slots := Tag_Default_Slots ("");
   begin
      for R of Matching_Rules (Self, Element, Self.Doc.Element_Index) loop
         if R > Self.Doc.Default_Rule_Last then
            Hits.Append (R);
         end if;
      end loop;
      Customs := Custom_Set_Of (Self, Parent_Customs, Hits, No_Hits, Inline);
      declare
         Values : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
      begin
         Add_Presentation_Hints (Self, Element, Parent_Opacity, Parent_Display, L);
         Merge_Matched (Self, L, Hits, False, Values, Origin => Document_Origin);
         Merge_Into (L, Self.Doc.Inline_Slots, Inline.Rules);
         Merge_Settled (Self, L, Inline.Pending, Values);
         Merge_Matched (Self, L, Hits, True, Values, Origin => Document_Origin);
         Merge_Into (L, Self.Doc.Inline_Slots, Inline.Important);
         Merge_Settled (Self, L, Inline.Important_Pending, Values);
      end;
      Intern_Lines (L);
      Rules := L;
   end SVG_Content_Cascade;

   procedure Drop_Cascades (Self : in out Html_View) is
   begin
      Self.Doc.Cascades.Clear;
      Self.Doc.Sibling_Places.Clear;
      Self.Doc.Ancestors_Above.Clear;
      Self.Doc.Class_Ids.Clear;
      Self.Doc.Class_Spans.Clear;
      Self.Doc.Class_Pool.Clear;
      Self.Doc.Attribute_Ids.Clear;
      Self.Doc.Attribute_Spans.Clear;
      Self.Doc.Attribute_Pool.Clear;
      Self.Doc.Index_Name_Bytes := 0;
      Self.Doc.Cascade_Work := 0;
      Self.Doc.Cascade_Cut := False;
      Clear (Self.Doc.Cascade_Slots);
      Self.Doc.Generated_Current := False;
      Reset_Custom_Sets (Self);
      Self.Doc.SVG_Drawings.Clear;
      Self.Doc.SVG_Text_Bytes := 0;
   end Drop_Cascades;

   procedure Follow_Pointer (Self : in out Html_View) is
      Inside : constant Boolean := Get_States (Self) (State_Hovered);
   begin
      --  A document whose cascades ran out of work keeps them as they
      --  are: matching it again for each pointer move would spend the
      --  whole budget each time.
      if Self.Doc.Dynamic_Rules
        and then not Self.Doc.Cascade_Cut
        and then (Self.Doc.Cascade_Hover /= Self.Doc.Hovered_Node
                  or else Self.Doc.Cascade_Active /= Self.Doc.Active_Node
                  or else Self.Doc.Cascade_Inside /= Inside)
      then
         Drop_Cascades (Self);
         Self.Doc.Cascade_Hover := Self.Doc.Hovered_Node;
         Self.Doc.Cascade_Active := Self.Doc.Active_Node;
         Self.Doc.Cascade_Inside := Inside;
      end if;
   end Follow_Pointer;

   --  An svg's content is no CSS boxes: its display: contents makes
   --  none, as display: none does (CSS Display 3, appendix B, for
   --  elements whose content CSS does not lay out).
   procedure Contents_As_None (Self : Html_View; Element : Positive; L : in out Rule_Slots) is
   begin
      if Self.Doc.Nodes (Element).Namespace /= HTML_Namespace
        and then State_Of (L, Prop_Display) = Valued
        and then Display_Of (Value_Of (L, Prop_Display)) = Display_Contents
      then
         Apply_Property (L, Prop_Display, Intern (Display_None));
      end if;
   end Contents_As_None;

   --  Element's cascade computed and kept, its rules in Cascade_Slots.
   procedure Store_Cascade (Self : in out Html_View; Element : Positive)
   with No_Inline
   is
      L    : Rule_Slots;
      C    : Computed_Cascade;
      Span : Rule_Span;
   begin
      Compute_Cascade_Rules (Self, Element, L, C);
      Contents_As_None (Self, Element, L);
      Add (Self.Doc.Cascade_Slots, L, Span);
      Self.Doc.Cascades.Replace_Element
        (Element,
         (Valid      => True,
          Rules      => Span,
          Customs    => C.Customs,
          Align      => C.Align,
          Aligned_By => C.Aligned_By));
   end Store_Cascade;

   --  Element's cascade computed, if it is not; see Follow_Pointer.
   procedure Ensure_Cascade (Self : in out Html_View; Element : Positive) is
      use type Ada.Containers.Count_Type;
   begin
      Follow_Pointer (Self);

      --  Grown with entries that say they hold nothing, one at a time:
      --  Set_Length does not promise to initialise what it adds, and
      --  appending many at once builds them on the stack. Capacity at
      --  least doubles: generated nodes arrive one by one, and each
      --  reallocation initialises every entry.
      if Self.Doc.Cascades.Length < Self.Doc.Nodes.Length then
         if Self.Doc.Cascades.Capacity < Self.Doc.Nodes.Length then
            Self.Doc.Cascades.Reserve_Capacity
              (Ada.Containers.Count_Type'Max (Self.Doc.Nodes.Length, 2 * Self.Doc.Cascades.Capacity));
         end if;
         while Self.Doc.Cascades.Length < Self.Doc.Nodes.Length loop
            Self.Doc.Cascades.Append (Cascade_Entry'(Valid => False, Customs => 0, others => <>));
         end loop;
      end if;

      if Self.Doc.Cascades (Element).Valid then
         return;
      end if;

      --  Its ancestors first, from the top: each cascade starts from its
      --  parent's, and a deep element must not recurse through them all.
      declare
         Chain : Node_Index_Vectors.Vector;
         P     : Natural := Element;
      begin
         while P /= 0 and then not Self.Doc.Cascades (P).Valid loop
            Chain.Append (P);
            P := Self.Doc.Nodes (P).Parent;
         end loop;
         for K in reverse Chain.First_Index .. Chain.Last_Index loop
            declare
               Started : constant Adi.Clock.Time := Adi.Clock.Now;
               Entry_At : constant Positive := Chain (K);
            begin
               Store_Cascade (Self, Entry_At);
               Self.Stats.Cascade_Time := Self.Stats.Cascade_Time + Since (Started);
               Self.Stats.Cascades := Self.Stats.Cascades + 1;
               Self.Stats.Cascade_Work := Self.Doc.Cascade_Work;
               Self.Stats.Cascade_Cut := Self.Doc.Cascade_Cut;
            end;
         end loop;
      end;
   end Ensure_Cascade;

   function Element_Cascade_Rules
     (Self    : in out Html_View;
      Element : Positive) return Rule_Slots is
   begin
      Ensure_Cascade (Self, Element);
      return Slots_Of (Self.Doc.Cascade_Slots, Self.Doc.Cascades (Element).Rules);
   end Element_Cascade_Rules;

   function Cascaded
     (Self : Html_View; Element : Positive; P : CSS_Property) return Slot_State is
     (State_Of (Self.Doc.Cascade_Slots, Self.Doc.Cascades (Element).Rules, P));

   function Cascaded_Value
     (Self : Html_View; Element : Positive; P : CSS_Property) return Value_Ref is
     (Value_Of (Self.Doc.Cascade_Slots, Self.Doc.Cascades (Element).Rules, P));

   function Cascaded_Opacity (Self : Html_View; Element : Positive) return Opacity_Value is
     (if Cascaded (Self, Element, Prop_Opacity) = Valued
      then Opacity_Of (Cascaded_Value (Self, Element, Prop_Opacity))
      else Opt_Opacity.Get_Default);

   function Cascaded_Display (Self : Html_View; Element : Positive) return Display_Value is
     (if Cascaded (Self, Element, Prop_Display) = Valued
      then Display_Of (Cascaded_Value (Self, Element, Prop_Display))
      else Opt_Display.Get_Default);

   function Aligned_By
     (Self    : in out Html_View;
      Element : Positive) return Descendant_Align is
   begin
      Ensure_Cascade (Self, Element);
      return Self.Doc.Cascades (Element).Aligned_By;
   end Aligned_By;

   function Used_Color (C, Color : Color_Value) return Color_Value is
     (if C.Kind = Named and then C.Name = Current_Color then Color else C);

   function Intern_Used (Style : Resolved_Style) return Resolved_Handle is
      Result : Resolved_Style := Style;
   begin
      Use_Current_Color (Result);
      return Intern (Result);
   end Intern_Used;

   --  Result, resolved from an element's rules, taking what it takes from
   --  Parent: Names, the properties the rules name; Color_Set, whether
   --  they give color a value; Weight, the font-weight they give, when
   --  Weight_Set.
   procedure Inherit_Document
     (Result     : in out Resolved_Style;
      Names      : CSS_Property_Set;
      Color_Set  : Boolean;
      Weight_Set : Boolean;
      Weight     : Font_Weight_Value;
      Parent     : Resolved_Style;
      Has_Parent : Boolean)
   is
      function Color_Is_Inherit (C : Color_Value) return Boolean is
      begin
         return C.Kind = Named and then C.Name = Inherit;
      end Color_Is_Inherit;
   begin
      --  color: currentcolor is inherit; with no parent, of the initial
      --  value.
      if not Has_Parent then
         if Result.Color = C (Current_Color) then
            Result.Color := Opt_Text_Color.Get_Default;
         end if;
         return;
      end if;

      --  An inherited property takes the parent's value unless a rule
      --  names it; `initial` names it, and leaves Resolve's initial value.
      --  Color's is Default_Color, what an element no rule gives a color
      --  has at the root; `color: inherit` is a color value and takes the
      --  parent's, and `color: currentcolor` is `inherit` (CSS Color 4
      --  §6.4).
      if not Names (Prop_Color)
        or else (Color_Set
                 and then (Color_Is_Inherit (Result.Color)
                           or else Result.Color = C (Current_Color)))
      then
         Result.Color := Parent.Color;
      end if;
      --  A parent outside the document (the view's text part) may hold
      --  the keyword itself.
      if Result.Color = C (Current_Color) then
         Result.Color := Opt_Text_Color.Get_Default;
      end if;

      --  background-, outline- and border-color do not inherit, but take
      --  the parent's when told to.
      if Color_Is_Inherit (Result.Background_Color) then
         Result.Background_Color := Parent.Background_Color;
      end if;
      if Color_Is_Inherit (Result.Outline_Color) then
         Result.Outline_Color := Parent.Outline_Color;
      end if;

      --  A border colour told to inherit takes the parent's, edge by edge.
      declare
         function Edge_Color (B : Border_Color_Value; E : Edge) return Color_Value is
           (case B.Kind is
               when Gap_Uniform => B.All_Edges,
               when Per_Edge    => B.Edges (E));
         Any : Boolean := False;
      begin
         for E in Edge loop
            Any := Any or else Color_Is_Inherit (Edge_Color (Result.Border_Color, E));
         end loop;
         if Any then
            Result.Border_Color :=
              Border_Color
                (Top    => (if Color_Is_Inherit (Edge_Color (Result.Border_Color, Top))
                            then Edge_Color (Parent.Border_Color, Top)
                            else Edge_Color (Result.Border_Color, Top)),
                 Right  => (if Color_Is_Inherit (Edge_Color (Result.Border_Color, Right))
                            then Edge_Color (Parent.Border_Color, Right)
                            else Edge_Color (Result.Border_Color, Right)),
                 Bottom => (if Color_Is_Inherit (Edge_Color (Result.Border_Color, Bottom))
                            then Edge_Color (Parent.Border_Color, Bottom)
                            else Edge_Color (Result.Border_Color, Bottom)),
                 Left   => (if Color_Is_Inherit (Edge_Color (Result.Border_Color, Left))
                            then Edge_Color (Parent.Border_Color, Left)
                            else Edge_Color (Result.Border_Color, Left)));
         end if;
      end;

      for P in CSS_Property loop
         if Document_Inherited_Properties (P) and then P /= Prop_Color and then not Names (P) then
            Copy_Property (P, Parent, Result);
         end if;
      end loop;

      --  bolder and lighter step from the parent's weight.
      if Weight_Set then
         Result.Font_Weight := Computed_Weight (Weight, Parent.Font_Weight);
      end if;

      --  Opacity is of the element and everything in it, so what an item
      --  is drawn at is the product down its ancestors.
      Result.Opacity := Result.Opacity * Parent.Opacity;
   end Inherit_Document;

   function Resolve_Element_Style
     (Rules      : Rule_Slots;
      Parent     : Resolved_Style;
      Has_Parent : Boolean) return Resolved_Style
   is
      Weight_Set : constant Boolean := State_Of (Rules, Prop_Font_Weight) = Valued;
   begin
      return Result : Resolved_Style := Resolve (Rules) do
         Inherit_Document
           (Result, Set_Properties (Rules),
            Color_Set  => State_Of (Rules, Prop_Color) = Valued,
            Weight_Set => Weight_Set,
            Weight     =>
              (if Weight_Set then Font_Weight_Of (Value_Of (Rules, Prop_Font_Weight))
               else Default_Font_Weight),
            Parent     => Parent,
            Has_Parent => Has_Parent);
      end return;
   end Resolve_Element_Style;

   function Resolve_Element_Style
     (Self       : Html_View;
      Element    : Positive;
      Parent     : Resolved_Style;
      Has_Parent : Boolean) return Resolved_Style
   is
      Span       : constant Rule_Span := Self.Doc.Cascades (Element).Rules;
      Weight_Set : constant Boolean :=
        State_Of (Self.Doc.Cascade_Slots, Span, Prop_Font_Weight) = Valued;
   begin
      return Result : Resolved_Style := Resolve (Self.Doc.Cascade_Slots, Span) do
         Inherit_Document
           (Result, Set_Properties (Self.Doc.Cascade_Slots, Span),
            Color_Set  => State_Of (Self.Doc.Cascade_Slots, Span, Prop_Color) = Valued,
            Weight_Set => Weight_Set,
            Weight     =>
              (if Weight_Set
               then Font_Weight_Of (Value_Of (Self.Doc.Cascade_Slots, Span, Prop_Font_Weight))
               else Default_Font_Weight),
            Parent     => Parent,
            Has_Parent => Has_Parent);
      end return;
   end Resolve_Element_Style;

   function Is_Unseen (Style : Resolved_Style) return Boolean is
     (Style.Visibility /= Visibility_Visible or else Style.Opacity <= 0.0);

   overriding function Is_Right_To_Left (D : View_Document; E : Positive) return Boolean is
     (Is_RTL_Node (D.View.all, E));

   procedure Drop_Generated (Self : in out Html_View) is
      use type Ada.Containers.Count_Type;
   begin
      while not Self.Doc.Nodes.Is_Empty and then Self.Doc.Nodes.Last_Element.Generated loop
         Self.Doc.Nodes.Delete_Last;
      end loop;
      if Self.Doc.Cascades.Length > Self.Doc.Nodes.Length then
         Self.Doc.Cascades.Set_Length (Self.Doc.Nodes.Length);
      end if;
      if Self.Doc.Sibling_Places.Length > Self.Doc.Nodes.Length then
         Self.Doc.Sibling_Places.Set_Length (Self.Doc.Nodes.Length);
      end if;
      if Self.Doc.Ancestors_Above.Length > Self.Doc.Nodes.Length then
         Self.Doc.Ancestors_Above.Set_Length (Self.Doc.Nodes.Length);
      end if;
      if Self.Doc.Class_Spans.Length > Self.Doc.Nodes.Length then
         Self.Doc.Class_Spans.Set_Length (Self.Doc.Nodes.Length);
      end if;
      if Self.Doc.Attribute_Spans.Length > Self.Doc.Nodes.Length then
         Self.Doc.Attribute_Spans.Set_Length (Self.Doc.Nodes.Length);
      end if;
      Self.Doc.Pseudo_Nodes.Clear;
   end Drop_Generated;

   procedure Copy_Node (Self : Html_View; Index : Positive; N : out Node) is
      Held : Node renames Self.Doc.Nodes.Constant_Reference (Index).Element.all;
   begin
      if Held.Kind = Element_Node and then Held.Namespace /= HTML_Namespace then
         N := (Kind      => Element_Node,
               Parent    => Held.Parent,
               Position  => Held.Position,
               Generated => Held.Generated,
               Namespace => Held.Namespace,
               In_SVG    => Held.In_SVG,
               Tag_Name  => Held.Tag_Name,
               Attrs     => Held.Attrs,
               Children  => <>);
      else
         N := Held;
      end if;
   end Copy_Node;

   --  Index's ::before and ::after, made once where their content is
   --  text.
   procedure Ensure_Pseudo (Self : in out Html_View; Index : Positive) is
      --  The pseudo-element rules matching it, searched for once.
      Hits : Rule_Index_Vectors.Vector;

      function Make (Pseudo : Adi.HTML_Selectors.Pseudo_Element; Tag : String) return Natural is
         No_Hits : Rule_Index_Vectors.Vector;
         Customs : constant Natural :=
           Custom_Set_Of (Self, Self.Doc.Cascades (Index).Customs, Hits, No_Hits, (others => <>), Pseudo);
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
         Rules   : constant Rule_Slots := Pseudo_Rules (Self, Hits, Pseudo, Values);
         Content : constant Content_Value :=
           (if State_Of (Rules, Prop_Content) = Valued then Content_Of (Value_Of (Rules, Prop_Content))
            else Default_Content);
      begin
         if State_Of (Rules, Prop_Content) /= Valued or else Content.Kind /= Content_Text then
            return 0;
         end if;
         Self.Doc.Nodes.Append
           (Node'(Kind      => Element_Node,
                  Parent    => Index,
                  Position  => 0,
                  Generated => True,
                  Namespace => HTML_Namespace,
                  In_SVG    => False,
                  Tag_Name  => To_Unbounded_String (Tag),
                  Attrs     => <>,
                  Children  => <>));
         declare
            Made : constant Positive := Positive (Self.Doc.Nodes.Last_Index);
            Text : constant String := Text_Of (Content.Text);
         begin
            if Text'Length > 0 then
               if not Self.Doc.Bidi_Text and then Has_Bidi_Text (Text) then
                  Self.Doc.Bidi_Text := True;
               end if;
               Self.Doc.Nodes.Append
                 (Node'(Kind      => Text_Node,
                        Parent    => Made,
                        Position  => 1,
                        Generated => True,
                        Namespace => HTML_Namespace,
                        In_SVG    => False,
                        Text      => To_Unbounded_String (Text)));
               Self.Doc.Nodes.Reference (Made).Children.Append (Positive (Self.Doc.Nodes.Last_Index));
            end if;
            return Made;
         end;
      end Make;
   begin
      if not Self.Doc.Pseudo_Nodes.Contains (Index) then
         declare
            Pair : Pseudo_Pair;
         begin
            Hits := Matching_Rules (Self, Index, Self.Doc.Pseudo_Index);
            Ensure_Cascade (Self, Index);
            Pair.Before := Make (Adi.HTML_Selectors.Before, "::before");
            Pair.After := Make (Adi.HTML_Selectors.After, "::after");
            Self.Doc.Pseudo_Nodes.Insert (Index, Pair);
         end;
      end if;
   end Ensure_Pseudo;

   function With_Generated (Self : in out Html_View; Index : Positive) return Node is
      N : Node;

   begin
      Copy_Node (Self, Index, N);
      --  An svg is drawn as an image: it has no ::before or ::after.
      if N.Kind /= Element_Node or else N.Generated or else N.Namespace /= HTML_Namespace then
         return N;
      end if;
      if not Self.Doc.Details.Is_Empty then
         declare
            Position : constant Details_Maps.Cursor := Self.Doc.Details.Find (Index);
         begin
            if Details_Maps.Has_Element (Position)
              and then not Details_Maps.Element (Position).Open
            then
               N.Children.Clear;
               if Details_Maps.Element (Position).Summary /= 0 then
                  N.Children.Append (Details_Maps.Element (Position).Summary);
               end if;
            end if;
         end;
      end if;
      if not Self.Doc.Has_Pseudo_Rules then
         return N;
      end if;
      Ensure_Pseudo (Self, Index);
      declare
         Pair : constant Pseudo_Pair := Self.Doc.Pseudo_Nodes (Index);
      begin
         if Pair.Before /= 0 then
            N.Children.Prepend (Pair.Before);
         end if;
         if Pair.After /= 0 then
            N.Children.Append (Pair.After);
         end if;
      end;
      return N;
   end With_Generated;

   function Kids_Of (Self : in out Html_View; Index : Positive) return Kid_List is
      L : Kid_List := (Element => Index, others => <>);
   begin
      declare
         Held : Node renames Self.Doc.Nodes.Constant_Reference (Index).Element.all;
      begin
         if Held.Kind /= Element_Node then
            return L;
         elsif Held.Namespace /= HTML_Namespace then
            L.Closed := True;
            return L;
         end if;
         L.Own := Natural (Held.Children.Length);
         if Held.Generated then
            return L;
         end if;
      end;
      if not Self.Doc.Details.Is_Empty then
         declare
            Position : constant Details_Maps.Cursor := Self.Doc.Details.Find (Index);
         begin
            if Details_Maps.Has_Element (Position)
              and then not Details_Maps.Element (Position).Open
            then
               L.Closed := True;
               L.Summary := Details_Maps.Element (Position).Summary;
               L.Own := (if L.Summary /= 0 then 1 else 0);
            end if;
         end;
      end if;
      if Self.Doc.Has_Pseudo_Rules then
         Ensure_Pseudo (Self, Index);
         L.Before := Self.Doc.Pseudo_Nodes (Index).Before;
         L.After := Self.Doc.Pseudo_Nodes (Index).After;
      end if;
      return L;
   end Kids_Of;

   function Kid_Count (L : Kid_List) return Natural is
     ((if L.Before /= 0 then 1 else 0) + L.Own + (if L.After /= 0 then 1 else 0));

   function Kid (Self : Html_View; L : Kid_List; K : Positive) return Natural is
      J : constant Integer := K - (if L.Before /= 0 then 1 else 0);
   begin
      if J = 0 then
         return L.Before;
      elsif J > L.Own then
         return L.After;
      elsif L.Closed then
         return L.Summary;
      else
         return Self.Doc.Nodes.Constant_Reference (L.Element).Children (J);
      end if;
   end Kid;

end Adi.Widget.Html_View.Cascade;
