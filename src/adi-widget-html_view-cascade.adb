--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Hash;
with Ada.Strings;
with Adi.Clock;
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

   function Tag_Default_Style (Tag : String) return Style_Rules is
     (Default_Rules (Tag_Default_Of (Tag)));

   --  Default_Rules as slots, each made on first use.
   Default_Slots      : array (Tag_Default) of Rule_Slots;
   Default_Slots_Made : array (Tag_Default) of Boolean := [others => False];

   function Tag_Default_Slots (Tag : String; Quirks : Boolean := False) return Rule_Slots is
      Kind : constant Tag_Default :=
        (if Quirks and then Tag = "table" then Quirks_Table_Default else Tag_Default_Of (Tag));
   begin
      if not Default_Slots_Made (Kind) then
         Default_Slots (Kind) := Slots_Of (Default_Rules (Kind));
         Default_Slots_Made (Kind) := True;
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
   begin
      if Key'Length = 0 then
         return Result;
      end if;

      declare
         Position : constant Inline_Style_Cache_Maps.Cursor :=
           Self.Inline_Style_Cache.Find (Key);
      begin
         if Inline_Style_Cache_Maps.Has_Element (Position) then
            return Self.Inline_Style_Cache (Position);
         end if;
      end;

      declare
         --  Built on the heap: an attribute may be as large as its page.
         Sheet : Unbounded_String := To_Unbounded_String (".__inline__ { ");
      begin
         Append (Sheet, Key);
         Append (Sheet, " }");
         Adi.CSS_Parser.Load_Rules
           (Tmp, To_String (Sheet), Ok, Report => False, Quirks => Self.Mode = Quirks);
      end;

      if Ok then
         for I in 1 .. Adi.CSS_Parser.Written_Count (Tmp) loop
            --  A rule nested in the attribute is none of its
            --  declarations (CSS Style Attributes 3).
            if Adi.CSS_Parser.Written_Selector (Tmp, I) /= ".__inline__" then
               null;
            elsif Adi.CSS_Parser.Written_Important (Tmp, I) then
               Result.Important :=
                 Merge (Result.Important, Slots_Of (Adi.CSS_Parser.Written_Rules (Tmp, I)));
               Result.Important_Customs.Append (Adi.CSS_Parser.Written_Customs (Tmp, I));
               Result.Important_Pending.Append (Adi.CSS_Parser.Written_Pending (Tmp, I));
            else
               Result.Rules :=
                 Merge (Result.Rules, Slots_Of (Adi.CSS_Parser.Written_Rules (Tmp, I)));
               Result.Customs.Append (Adi.CSS_Parser.Written_Customs (Tmp, I));
               Result.Pending.Append (Adi.CSS_Parser.Written_Pending (Tmp, I));
            end if;
         end loop;
      else
         Adi.Log.Debug ("Html_View: inline style parse failed: "
                        & Key (Key'First .. Natural'Min (Key'Last, Key'First + 79)));
      end if;

      Self.Inline_Style_Cache.Insert (Key, Result);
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

   --  Past the last node. Generated nodes, appended during a layout,
   --  move it: a cascade taken for element 1 is good for the node count
   --  it was taken at, which Drop_Generated restores before each layout.
   function Html_Element (D : View_Document'Class) return Positive is
     (Natural (D.View.Nodes.Length) + 1);

   overriding function Tag_Of (D : View_Document; E : Positive) return String is
     (if E = Html_Element (D) then "html"
      elsif E = 1 then "body"
      else To_String (D.View.Nodes (E).Tag_Name));

   overriding function Id_Of (D : View_Document; E : Positive) return String is
     (if E >= Html_Element (D) then ""
      else Trimmed (To_String (D.View.Nodes (E).Attrs.Id_Attr)));

   overriding function Has_Class
     (D : View_Document; E : Positive; Name : String) return Boolean
   is
   begin
      if E >= Html_Element (D) then
         return False;
      end if;
      declare
         Value : constant String := To_String (D.View.Nodes (E).Attrs.Class_Attr);
         I     : Natural := Value'First;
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
               if I > Start and then Lower (Value (Start .. I - 1)) = Name then
                  return True;
               end if;
            end;
         end loop;
         return False;
      end;
   end Has_Class;

   overriding function Attribute_Of
     (D : View_Document; E : Positive; Name : String; Found : out Boolean)
      return String
   is
   begin
      Found := False;
      if E >= Html_Element (D) then
         return "";
      end if;
      declare
         Value : constant String :=
           Find_Attribute (To_String (D.View.Nodes (E).Attrs.Raw_Attrs), Name, Found);
      begin
         --  A details element's open is its state, which a click turns.
         if Name'Length = 4 and then Lower (Name) = "open"
           and then not D.View.Details.Is_Empty
           and then D.View.Details.Contains (E)
         then
            declare
               State : constant Details_State := D.View.Details.Element (E);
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
      else D.View.Nodes (E).Parent);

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
           D.View.Nodes (D.View.Nodes (E).Parent).Children;
         K    : Integer := D.View.Nodes (E).Position;
      begin
         if K = 0 then
            return 0;
         end if;
         loop
            K := K + Step;
            exit when K < Kids.First_Index or else K > Kids.Last_Index;
            if Kids (K) > 0 and then D.View.Nodes (Kids (K)).Kind = Element_Node then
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

   --  The html element above body holds only body.
   overriding function First_Child_Of (D : View_Document; E : Positive) return Natural is
   begin
      if E = Html_Element (D) then
         return 1;
      elsif E > Html_Element (D) then
         return 0;
      end if;
      for K of D.View.Nodes (E).Children loop
         if K > 0 and then D.View.Nodes (K).Kind = Element_Node then
            return K;
         end if;
      end loop;
      return 0;
   end First_Child_Of;

   --  The html element above body holds it.
   overriding function Has_No_Children (D : View_Document; E : Positive) return Boolean is
     (E <= Natural (D.View.Nodes.Length)
      and then D.View.Nodes (E).Kind = Element_Node
      and then D.View.Nodes (E).Children.Is_Empty);

   --  The hovered or pressed element, and every element it is inside.
   overriding function In_State
     (D : View_Document; E : Positive; State : Adi.HTML_Selectors.Dynamic_State)
      return Boolean
   is
      use type Adi.HTML_Selectors.Dynamic_State;
      P : Natural :=
        (if State /= Adi.HTML_Selectors.Hovered then D.View.Active_Node
         elsif Get_States (D.View.all) (State_Hovered) then D.View.Hovered_Node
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

   function Matching_Rules
     (Self  : Html_View;
      E     : Positive;
      Index : Rule_Index) return Rule_Index_Vectors.Vector
   is
      Doc   : View_Document (Self'Unrestricted_Access);
      Tag   : constant String := Lower (Doc.Tag_Of (E));
      Id    : constant String := Lower (Doc.Id_Of (E));
      Real  : constant Boolean := E <= Natural (Self.Nodes.Length);
      Class_Value : constant String :=
        (if Real then Lower (To_String (Self.Nodes (E).Attrs.Class_Attr)) else "");
      Hits : Rule_Index_Vectors.Vector;
      --  The names E's ancestors carry.
      Present : Name_Signature := [others => 0];

      procedure Try (Rules : Rule_Index_Vectors.Vector) is
      begin
         for R of Rules loop
            if Covers (Present, Self.Sheet_Rules (R).Ancestors)
              and then Adi.HTML_Selectors.Matches (Self.Sheet_Rules (R).Selector, Doc, E)
            then
               Hits.Append (R);
            end if;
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
         Add (Index.By_Attribute, Name);
      end Add_Attribute;

      function Before (L, R : Positive) return Boolean is
        (Adi.HTML_Selectors."<" (Self.Sheet_Rules (L).Weight, Self.Sheet_Rules (R).Weight)
         or else (not Adi.HTML_Selectors."<" (Self.Sheet_Rules (R).Weight,
                                              Self.Sheet_Rules (L).Weight)
                  and then L < R));

      package Sort_Hits is new Rule_Index_Vectors.Generic_Sorting ("<" => Before);
      Unique : Rule_Index_Vectors.Vector;
   begin
      declare
         P : Natural := Doc.Parent_Of (E);
      begin
         while P /= 0 loop
            Mark (Present, Ancestor_Key (Adi.HTML_Selectors.Tag_Name, Lower (Doc.Tag_Of (P))));
            if Doc.Id_Of (P) /= "" then
               Mark (Present, Ancestor_Key (Adi.HTML_Selectors.Id_Name, Lower (Doc.Id_Of (P))));
            end if;
            if P <= Natural (Self.Nodes.Length) then
               declare
                  Classes : constant String := Lower (To_String (Self.Nodes (P).Attrs.Class_Attr));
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
                        end if;
                     end;
                  end loop;
               end;
            end if;
            P := Doc.Parent_Of (P);
         end loop;
      end;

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
                  Add (Index.By_Class, Class_Value (Start .. I - 1));
               end if;
            end;
         end loop;
      end;
      if Real and then not Index.By_Attribute.Is_Empty then
         Each_Attribute_Name
           (To_String (Self.Nodes (E).Attrs.Raw_Attrs), Add_Attribute'Access);
         --  A details element opened by a click, its tag without open.
         if not Self.Details.Is_Empty and then Self.Details.Contains (E)
           and then Self.Details.Element (E).Open
           and then not Self.Details.Element (E).Written_Open
         then
            Add_Attribute ("open");
         end if;
      end if;

      --  A class or an attribute written twice files its rules twice.
      Sort_Hits.Sort (Hits);
      for R of Hits loop
         if Unique.Is_Empty or else Unique.Last_Element /= R then
            Unique.Append (R);
         end if;
      end loop;
      return Unique;
   end Matching_Rules;

   --  Element E's pseudo-element's rules: the sheet's, its !important
   --  ones last. It is inline unless they say otherwise.
   function Pseudo_Rules
     (Self   : in out Html_View;
      Hits   : Rule_Index_Vectors.Vector;
      Pseudo : Adi.HTML_Selectors.Pseudo_Element;
      Values : Adi.CSS_Parser.Custom_Property_Maps.Map) return Style_Rules
   is
      Normal : constant Rule_Slots := Merged (Self, Hits, False, Values, Pseudo);
   begin
      return Rules_Of
        (Merge (Merge (Slots_Of (Default_Content_Style), Normal),
                Merged (Self, Hits, True, Values, Pseudo)));
   end Pseudo_Rules;

   --  The background html's own rules give, for the canvas.
   procedure Note_Html_Background
     (Self      : in out Html_View;
      Html_Hits : Rule_Index_Vectors.Vector;
      Body_Hits : Rule_Index_Vectors.Vector;
      Inline    : Inline_Style_Cache_Entry;
      Values    : Adi.CSS_Parser.Custom_Property_Maps.Map)
   with No_Inline
   is
      Html : constant Style_Rules :=
        Rules_Of (Merge (Merged (Self, Html_Hits, False, Values),
                         Merged (Self, Html_Hits, True, Values)));
      function Names_Height (L : Rule_Slots) return Boolean is
        (Set_Properties (L) (Prop_Height));
   begin
      Self.Html_Background := Html.Background_Color;
      Self.Html_Background_Image := Html.Background_Image;
      Self.Html_Height := Html.Height;
      Self.Body_Sets_Height :=
        Names_Height (Merged (Self, Body_Hits, False, Values))
        or else Names_Height (Inline.Rules)
        or else Names_Height (Merged (Self, Body_Hits, True, Values))
        or else Names_Height (Inline.Important);
   end Note_Html_Background;

   --  An element's rules: its tag's defaults, then presentational
   --  attributes, then the sheet in cascade order, then its style
   --  attribute; and its custom properties, which settle the
   --  declarations naming a var().
   --  A cascade as computed, before its rules go to Cascade_Rules.
   type Computed_Cascade is record
      Valid      : Boolean := False;
      Rules      : Style_Rules;
      Customs    : Natural := 0;
      Align      : Descendant_Align := Align_None;
      Aligned_By : Descendant_Align := Align_None;
   end record;

   --  The root's overflow, or body's where the root's is visible, goes
   --  to the viewport, and the element it came from is visible (CSS
   --  Overflow 3, 3.3). html and body are one box here, so it is
   --  visible whichever gave it; the view is the viewport, which
   --  scrolls as the widget's own overflow says and never across.
   function Without_Overflow (R : Style_Rules) return Style_Rules is
     ((R with delta Overflow_X => Opt_Overflow.Unset, Overflow_Y => Opt_Overflow.Unset));

   function Compute_Cascade_Rules
     (Self    : in out Html_View;
      Element : Positive) return Computed_Cascade
   is
      Tag    : constant String := To_String (Self.Nodes (Element).Tag_Name);
      Attrs  : constant Element_Attributes := Self.Nodes (Element).Attrs;
      Parent : constant Natural := Self.Nodes (Element).Parent;
      No_Hits : Rule_Index_Vectors.Vector;

      --  Override merged into L; most of what an element merges is empty.
      procedure Add (L : in out Rule_Slots; Override : Rule_Slots) is
      begin
         if Slot_Count (Override) > 0 then
            L := Merge (L, Override);
         end if;
      end Add;

      procedure Add_Settled
        (L : in out Rule_Slots;
         Pending : Adi.CSS_Parser.Declaration_Vectors.Vector;
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map) is
      begin
         if not Pending.Is_Empty then
            Add (L, Settled (Self, Pending, Values));
         end if;
      end Add_Settled;
   begin
      --  The parent's custom properties first: an element's start from them.
      if Parent /= 0 then
         Ensure_Cascade (Self, Parent);
      end if;

      if Self.Nodes (Element).Generated then
         declare
            Pseudo  : constant Adi.HTML_Selectors.Pseudo_Element :=
              (if Tag = "::before" then Adi.HTML_Selectors.Before else Adi.HTML_Selectors.After);
            Hits    : constant Rule_Index_Vectors.Vector :=
              Matching_Rules (Self, Parent, Self.Pseudo_Index);
            Customs : constant Natural :=
              Custom_Set_Of (Self, Self.Cascades (Parent).Customs, Hits, No_Hits, (others => <>), Pseudo);
            Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
              Values_Ref (Self, Customs).Element.all;
            Rules   : constant Style_Rules := Pseudo_Rules (Self, Hits, Pseudo, Values);
         begin
            return (Valid => True, Customs => Customs, Rules => Rules,
                    Align => Self.Cascades (Parent).Align,
                    Aligned_By => Self.Cascades (Parent).Align);
         end;
      end if;

      --  The parse root is body, and the html element above it has no box
      --  of its own: its rules fold into body's.
      if Element = 1 then
         declare
            Html_Hits : constant Rule_Index_Vectors.Vector :=
              Matching_Rules (Self, Natural (Self.Nodes.Length) + 1, Self.Element_Index);
            Body_Hits : constant Rule_Index_Vectors.Vector :=
              Matching_Rules (Self, 1, Self.Element_Index);
            Inline    : constant Inline_Style_Cache_Entry :=
              Inline_Style (Self, To_String (Attrs.Style_Attr));
            Customs   : constant Natural := Custom_Set_Of (Self, 0, Body_Hits, Html_Hits, Inline);
            Values    : Adi.CSS_Parser.Custom_Property_Maps.Map renames
              Values_Ref (Self, Customs).Element.all;
            L : Rule_Slots := Merge (Tag_Default_Slots ("body"), Root_Direction_Hint (Self));
         begin
            Note_Html_Background (Self, Html_Hits, Body_Hits, Inline, Values);
            --  html's rules under body's, as a parent's values under its
            --  child's; each by origin first: the default sheet's, the
            --  document's, the style attribute, then the !important ones
            --  the other way.
            Add (L, Merged (Self, Html_Hits, False, Values));
            Add (L, Merged (Self, Body_Hits, False, Values));
            Add (L, Inline.Rules);
            Add_Settled (L, Inline.Pending, Values);
            Add (L, Merged (Self, Html_Hits, True, Values));
            Add (L, Merged (Self, Body_Hits, True, Values, Origin => Document_Origin));
            Add (L, Inline.Important);
            Add_Settled (L, Inline.Important_Pending, Values);
            Add (L, Merged (Self, Body_Hits, True, Values, Origin => Default_Origin));
            return
              (Valid      => True,
               Customs    => Customs,
               Rules      => Without_Overflow (Rules_Of (L)),
               Align      => Align_None,
               Aligned_By => Align_None);
         end;
      end if;

      --  The default sheet, presentational hints, the document's sheets,
      --  the style attribute; then the !important ones: the sheets', the
      --  attribute's, the default sheet's.
      declare
         Hits    : constant Rule_Index_Vectors.Vector :=
           Matching_Rules (Self, Element, Self.Element_Index);
         Inline  : constant Inline_Style_Cache_Entry :=
           (if Length (Attrs.Style_Attr) = 0 then No_Inline_Style
            else Inline_Style (Self, To_String (Attrs.Style_Attr)));
         Customs : constant Natural :=
           Custom_Set_Of (Self, (if Parent = 0 then 0 else Self.Cascades (Parent).Customs),
                       Hits, No_Hits, Inline);
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
         --  A row is middle-aligned directly in a table; in a row group
         --  it takes the group's, as cells take the row's.
         L : Rule_Slots :=
           (if Tag = "tr" and then not Is_Tag (Self, Parent, "table") then Tag_Default_Slots ("div")
            else Tag_Default_Slots (Tag, Quirks => Self.Mode = Quirks));
         Hints     : Rule_Slots;
         Own       : Descendant_Align;
         Has_Align : Boolean;
         Inherited : constant Descendant_Align :=
           (if Parent = 0 then Align_None else Self.Cascades (Parent).Align);
         --  A text-align named by the document, the style attribute or a
         --  default !important rule: above where Own comes from, the tag
         --  (center, with the default sheet) or the hints.
         Above     : Boolean := False;

         procedure Over (S : Rule_Slots) is
         begin
            if Slot_Count (S) > 0 then
               Above := Above or else Set_Properties (S) (Prop_Text_Align);
               L := Merge (L, S);
            end if;
         end Over;
      begin
         Presentational_Hints (Self, Element, Hints, Own, Has_Align);
         Direction_Hints (Self, Element, Tag, Hints);
         --  An outermost svg's presentation attributes stand with them.
         if Self.Nodes (Element).Namespace = SVG_Namespace then
            Add_Outer_Presentation_Hints (Self, Element, Hints);
         end if;
         --  The default sheet stands with the tag defaults: a text-align of
         --  its own on center leaves center's alignment.
         Add (L, Merged (Self, Hits, False, Values, Origin => Default_Origin));
         Add (L, Hints);
         Over (Merged (Self, Hits, False, Values, Origin => Document_Origin));
         Over (Inline.Rules);
         if not Inline.Pending.Is_Empty then
            Over (Settled (Self, Inline.Pending, Values));
         end if;
         Over (Merged (Self, Hits, True, Values, Origin => Document_Origin));
         Over (Inline.Important);
         if not Inline.Important_Pending.Is_Empty then
            Over (Settled (Self, Inline.Important_Pending, Values));
         end if;
         Over (Merged (Self, Hits, True, Values, Origin => Default_Origin));
         declare
            Rules : constant Style_Rules := Rules_Of (L);
         begin
            --  The alignment travels with text-align, as browsers carry
            --  it: a text-align of the element's own ends it, and one of
            --  a rule overrides the element's own alignment.
            return (Valid      => True,
                    Rules      => Rules,
                    Customs    => Customs,
                    Align      =>
                      (if Own /= Align_None and then not Above then Own
                       elsif Opt_Text_Align.Is_Set (Rules.Text_Align) then Align_None
                       else Inherited),
                    Aligned_By => (if Has_Align then Align_None else Inherited));
         end;
      end;
   end Compute_Cascade_Rules;

   procedure SVG_Content_Cascade
     (Self           : in out Html_View;
      Element        : Positive;
      Parent_Customs : Natural;
      Parent_Opacity : Opacity_Value;
      Parent_Display : Display_Value;
      Rules          : out Style_Rules;
      Customs        : out Natural)
   is
      Attrs   : Element_Attributes renames Self.Nodes.Constant_Reference (Element).Attrs;
      No_Hits : Rule_Index_Vectors.Vector;
      --  The document's rules alone: the default sheet is HTML's.
      Hits    : Rule_Index_Vectors.Vector;
      Inline  : constant Inline_Style_Cache_Entry :=
        (if Length (Attrs.Style_Attr) = 0 then No_Inline_Style
         else Inline_Style (Self, To_String (Attrs.Style_Attr)));
      L       : Rule_Slots := Tag_Default_Slots ("");

      procedure Add (S : Rule_Slots) is
      begin
         if Slot_Count (S) > 0 then
            L := Merge (L, S);
         end if;
      end Add;
   begin
      for R of Matching_Rules (Self, Element, Self.Element_Index) loop
         if R > Self.Default_Rule_Last then
            Hits.Append (R);
         end if;
      end loop;
      Customs := Custom_Set_Of (Self, Parent_Customs, Hits, No_Hits, Inline);
      declare
         Values : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
      begin
         Add_Presentation_Hints (Self, Element, Parent_Opacity, Parent_Display, L);
         Add (Merged (Self, Hits, False, Values, Origin => Document_Origin));
         Add (Inline.Rules);
         if not Inline.Pending.Is_Empty then
            Add (Settled (Self, Inline.Pending, Values));
         end if;
         Add (Merged (Self, Hits, True, Values, Origin => Document_Origin));
         Add (Inline.Important);
         if not Inline.Important_Pending.Is_Empty then
            Add (Settled (Self, Inline.Important_Pending, Values));
         end if;
      end;
      Rules := Rules_Of (L);
   end SVG_Content_Cascade;

   procedure Drop_Cascades (Self : in out Html_View) is
   begin
      Self.Cascades.Clear;
      Self.Cascade_Rules.Clear;
      Self.Generated_Current := False;
      Reset_Custom_Sets (Self);
      Self.SVG_Drawings.Clear;
      Self.SVG_Text_Bytes := 0;
   end Drop_Cascades;

   procedure Follow_Pointer (Self : in out Html_View) is
      Inside : constant Boolean := Get_States (Self) (State_Hovered);
   begin
      if Self.Dynamic_Rules
        and then (Self.Cascade_Hover /= Self.Hovered_Node
                  or else Self.Cascade_Active /= Self.Active_Node
                  or else Self.Cascade_Inside /= Inside)
      then
         Drop_Cascades (Self);
         Self.Cascade_Hover := Self.Hovered_Node;
         Self.Cascade_Active := Self.Active_Node;
         Self.Cascade_Inside := Inside;
      end if;
   end Follow_Pointer;

   --  An svg's content is no CSS boxes: its display: contents makes
   --  none, as display: none does (CSS Display 3, appendix B, for
   --  elements whose content CSS does not lay out).
   procedure Contents_As_None (Self : in out Html_View; Element : Positive)
   with No_Inline
   is
   begin
      if Self.Nodes (Element).Namespace /= HTML_Namespace
        and then Opt_Display.Resolve
                   (Self.Cascade_Rules (Self.Cascades (Element).Rules_At).Display) = Display_Contents
      then
         Self.Cascade_Rules.Reference (Self.Cascades (Element).Rules_At).Display := Set (Display_None);
      end if;
   end Contents_As_None;

   --  Element's cascade computed and kept, its rules in Cascade_Rules.
   procedure Store_Cascade (Self : in out Html_View; Element : Positive)
   with No_Inline
   is
      C : constant Computed_Cascade := Compute_Cascade_Rules (Self, Element);
   begin
      Self.Cascade_Rules.Append (C.Rules);
      Self.Cascades.Replace_Element
        (Element,
         (Valid      => True,
          Rules_At   => Self.Cascade_Rules.Last_Index,
          Customs    => C.Customs,
          Align      => C.Align,
          Aligned_By => C.Aligned_By));
      Contents_As_None (Self, Element);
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
      if Self.Cascade_Rules.Is_Empty then
         Self.Cascade_Rules.Append (Empty_Style);
      end if;
      if Self.Cascades.Length < Self.Nodes.Length then
         if Self.Cascades.Capacity < Self.Nodes.Length then
            Self.Cascades.Reserve_Capacity
              (Ada.Containers.Count_Type'Max (Self.Nodes.Length, 2 * Self.Cascades.Capacity));
         end if;
         while Self.Cascades.Length < Self.Nodes.Length loop
            Self.Cascades.Append (Cascade_Entry'(Valid => False, Rules_At => 1, Customs => 0, others => <>));
         end loop;
      end if;

      if Self.Cascades (Element).Valid then
         return;
      end if;

      --  Its ancestors first, from the top: each cascade starts from its
      --  parent's, and a deep element must not recurse through them all.
      declare
         Chain : Node_Index_Vectors.Vector;
         P     : Natural := Element;
      begin
         while P /= 0 and then not Self.Cascades (P).Valid loop
            Chain.Append (P);
            P := Self.Nodes (P).Parent;
         end loop;
         for K in reverse Chain.First_Index .. Chain.Last_Index loop
            declare
               Started : constant Adi.Clock.Time := Adi.Clock.Now;
               Entry_At : constant Positive := Chain (K);
            begin
               Store_Cascade (Self, Entry_At);
               Self.Stats.Cascade_Time := Self.Stats.Cascade_Time + Since (Started);
               Self.Stats.Cascades := Self.Stats.Cascades + 1;
            end;
         end loop;
      end;
   end Ensure_Cascade;

   function Element_Cascade_Rules
     (Self    : in out Html_View;
      Element : Positive) return Style_Rules is
   begin
      Ensure_Cascade (Self, Element);
      return Self.Cascade_Rules (Self.Cascades (Element).Rules_At);
   end Element_Cascade_Rules;

   function Aligned_By
     (Self    : in out Html_View;
      Element : Positive) return Descendant_Align is
   begin
      Ensure_Cascade (Self, Element);
      return Self.Cascades (Element).Aligned_By;
   end Aligned_By;

   function Used_Color (C, Color : Color_Value) return Color_Value is
     (if C.Kind = Named and then C.Name = Current_Color then Color else C);

   function Intern_Used (Style : Resolved_Style) return Resolved_Handle is
      Result : Resolved_Style := Style;
   begin
      Result.Background_Color := Used_Color (Style.Background_Color, Style.Color);
      Result.Outline_Color := Used_Color (Style.Outline_Color, Style.Color);
      Result.Box_Shadow.Color := Used_Color (Style.Box_Shadow.Color, Style.Color);
      case Style.Border_Color.Kind is
         when Gap_Uniform =>
            Result.Border_Color.All_Edges :=
              Used_Color (Style.Border_Color.All_Edges, Style.Color);
         when Per_Edge =>
            for E in Edge loop
               Result.Border_Color.Edges (E) :=
                 Used_Color (Style.Border_Color.Edges (E), Style.Color);
            end loop;
      end case;
      return Intern (Result);
   end Intern_Used;

   function Resolve_Element_Style
     (Rules      : Style_Rules;
      Parent     : Resolved_Style;
      Has_Parent : Boolean) return Resolved_Style
   is
      Result : Resolved_Style := Resolve (Rules);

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
         return Result;
      end if;

      --  An inherited property takes the parent's value unless a rule
      --  names it; `initial` names it, and leaves Resolve's initial value.
      --  Color's is Default_Color, what an element no rule gives a color
      --  has at the root; `color: inherit` is a color value and takes the
      --  parent's, and `color: currentcolor` is `inherit` (CSS Color 4
      --  §6.4).
      if not Opt_Text_Color.Is_Specified (Rules.Color)
        or else (Opt_Text_Color.Is_Set (Rules.Color)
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

      if not Opt_Font.Is_Specified (Rules.Font_Family) then
         Result.Font_Family := Parent.Font_Family;
      end if;

      if not Opt_Font_Size.Is_Specified (Rules.Font_Size) then
         Result.Font_Size := Parent.Font_Size;
      end if;

      if not Opt_Font_Weight.Is_Specified (Rules.Font_Weight) then
         Result.Font_Weight := Parent.Font_Weight;
      elsif Opt_Font_Weight.Is_Set (Rules.Font_Weight) then
         --  bolder and lighter step from the parent's weight.
         Result.Font_Weight := Computed_Weight (Rules.Font_Weight.Value, Parent.Font_Weight);
      end if;

      if not Opt_Font_Style.Is_Specified (Rules.Font_Style) then
         Result.Font_Style := Parent.Font_Style;
      end if;

      if not Opt_Text_Decoration.Is_Specified (Rules.Text_Decoration) then
         Result.Text_Decoration := Parent.Text_Decoration;
      end if;

      if not Opt_List_Style_Type.Is_Specified (Rules.List_Style_Type) then
         Result.List_Style_Type := Parent.List_Style_Type;
      end if;

      if not Opt_List_Style_Image.Is_Specified (Rules.List_Style_Image) then
         Result.List_Style_Image := Parent.List_Style_Image;
      end if;

      if not Opt_List_Style_Position.Is_Specified (Rules.List_Style_Position) then
         Result.List_Style_Position := Parent.List_Style_Position;
      end if;

      if not Opt_Text_Align.Is_Specified (Rules.Text_Align) then
         Result.Text_Align := Parent.Text_Align;
      end if;

      if not Opt_White_Space.Is_Specified (Rules.White_Space) then
         Result.White_Space := Parent.White_Space;
      end if;

      if not Opt_Direction.Is_Specified (Rules.Direction) then
         Result.Direction := Parent.Direction;
      end if;

      if not Opt_Text_Wrap_Mode.Is_Specified (Rules.Text_Wrap_Mode) then
         Result.Text_Wrap_Mode := Parent.Text_Wrap_Mode;
      end if;

      if not Opt_Line_Height.Is_Specified (Rules.Line_Height) then
         Result.Line_Height := Parent.Line_Height;
      end if;

      if not Opt_Visibility.Is_Specified (Rules.Visibility) then
         Result.Visibility := Parent.Visibility;
      end if;

      --  Opacity is of the element and everything in it, so what an item
      --  is drawn at is the product down its ancestors.
      Result.Opacity := Result.Opacity * Parent.Opacity;

      --  What sits inside a raised or lowered inline element moves with
      --  it; a block resets this for its own content.
      if not Opt_Vertical_Align.Is_Specified (Rules.Vertical_Align) then
         Result.Vertical_Align := Parent.Vertical_Align;
      end if;

      --  The SVG painting properties inherit.
      if not Opt_Fill.Is_Specified (Rules.Fill) then
         Result.Fill := Parent.Fill;
      end if;
      if not Opt_Stroke.Is_Specified (Rules.Stroke) then
         Result.Stroke := Parent.Stroke;
      end if;
      if not Opt_Stroke_Width.Is_Specified (Rules.Stroke_Width) then
         Result.Stroke_Width := Parent.Stroke_Width;
      end if;
      if not Opt_Fill_Opacity.Is_Specified (Rules.Fill_Opacity) then
         Result.Fill_Opacity := Parent.Fill_Opacity;
      end if;
      if not Opt_Stroke_Opacity.Is_Specified (Rules.Stroke_Opacity) then
         Result.Stroke_Opacity := Parent.Stroke_Opacity;
      end if;
      if not Opt_Fill_Rule.Is_Specified (Rules.Fill_Rule) then
         Result.Fill_Rule := Parent.Fill_Rule;
      end if;
      if not Opt_Stroke_Linecap.Is_Specified (Rules.Stroke_Linecap) then
         Result.Stroke_Linecap := Parent.Stroke_Linecap;
      end if;
      if not Opt_Stroke_Linejoin.Is_Specified (Rules.Stroke_Linejoin) then
         Result.Stroke_Linejoin := Parent.Stroke_Linejoin;
      end if;
      if not Opt_Stroke_Dasharray.Is_Specified (Rules.Stroke_Dasharray) then
         Result.Stroke_Dasharray := Parent.Stroke_Dasharray;
      end if;
      if not Opt_Stroke_Dashoffset.Is_Specified (Rules.Stroke_Dashoffset) then
         Result.Stroke_Dashoffset := Parent.Stroke_Dashoffset;
      end if;
      if not Opt_Stroke_Miterlimit.Is_Specified (Rules.Stroke_Miterlimit) then
         Result.Stroke_Miterlimit := Parent.Stroke_Miterlimit;
      end if;
      if not Opt_Border_Collapse.Is_Specified (Rules.Border_Collapse) then
         Result.Border_Collapse := Parent.Border_Collapse;
      end if;

      return Result;
   end Resolve_Element_Style;

   function Is_Unseen (Style : Resolved_Style) return Boolean is
     (Style.Visibility /= Visibility_Visible or else Style.Opacity <= 0.0);

   overriding function Is_Right_To_Left (D : View_Document; E : Positive) return Boolean is
     (Is_RTL_Node (D.View.all, E));

   procedure Drop_Generated (Self : in out Html_View) is
      use type Ada.Containers.Count_Type;
   begin
      while not Self.Nodes.Is_Empty and then Self.Nodes.Last_Element.Generated loop
         Self.Nodes.Delete_Last;
      end loop;
      if Self.Cascades.Length > Self.Nodes.Length then
         Self.Cascades.Set_Length (Self.Nodes.Length);
      end if;
      Self.Pseudo_Nodes.Clear;
   end Drop_Generated;

   procedure Copy_Node (Self : Html_View; Index : Positive; N : out Node) is
      Held : Node renames Self.Nodes.Constant_Reference (Index).Element.all;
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
           Custom_Set_Of (Self, Self.Cascades (Index).Customs, Hits, No_Hits, (others => <>), Pseudo);
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
         Rules   : constant Style_Rules := Pseudo_Rules (Self, Hits, Pseudo, Values);
      begin
         if not Opt_Content.Is_Set (Rules.Content)
           or else Rules.Content.Value.Kind /= Content_Text
         then
            return 0;
         end if;
         Self.Nodes.Append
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
            Made : constant Positive := Positive (Self.Nodes.Last_Index);
            Text : constant String := Text_Of (Rules.Content.Value.Text);
         begin
            if Text'Length > 0 then
               if not Self.Bidi_Text and then Has_Bidi_Text (Text) then
                  Self.Bidi_Text := True;
               end if;
               Self.Nodes.Append
                 (Node'(Kind      => Text_Node,
                        Parent    => Made,
                        Position  => 1,
                        Generated => True,
                        Namespace => HTML_Namespace,
                        In_SVG    => False,
                        Text      => To_Unbounded_String (Text)));
               Self.Nodes.Reference (Made).Children.Append (Positive (Self.Nodes.Last_Index));
            end if;
            return Made;
         end;
      end Make;
   begin
      if not Self.Pseudo_Nodes.Contains (Index) then
         declare
            Pair : Pseudo_Pair;
         begin
            Hits := Matching_Rules (Self, Index, Self.Pseudo_Index);
            Ensure_Cascade (Self, Index);
            Pair.Before := Make (Adi.HTML_Selectors.Before, "::before");
            Pair.After := Make (Adi.HTML_Selectors.After, "::after");
            Self.Pseudo_Nodes.Insert (Index, Pair);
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
      if not Self.Details.Is_Empty then
         declare
            Position : constant Details_Maps.Cursor := Self.Details.Find (Index);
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
      if not Self.Has_Pseudo_Rules then
         return N;
      end if;
      Ensure_Pseudo (Self, Index);
      declare
         Pair : constant Pseudo_Pair := Self.Pseudo_Nodes (Index);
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
         Held : Node renames Self.Nodes.Constant_Reference (Index).Element.all;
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
      if not Self.Details.Is_Empty then
         declare
            Position : constant Details_Maps.Cursor := Self.Details.Find (Index);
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
      if Self.Has_Pseudo_Rules then
         Ensure_Pseudo (Self, Index);
         L.Before := Self.Pseudo_Nodes (Index).Before;
         L.After := Self.Pseudo_Nodes (Index).After;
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
         return Self.Nodes.Constant_Reference (L.Element).Children (J);
      end if;
   end Kid;

end Adi.Widget.Html_View.Cascade;
