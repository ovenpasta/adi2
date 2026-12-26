--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;

package body Adi.Widget.Html_View.Hints is

   function Is_Tag (Self : Html_View; E : Natural; Tag : String) return Boolean is
     (E /= 0 and then Self.Doc.Nodes (E).Kind = Element_Node and then Self.Doc.Nodes (E).Tag_Name = Tag);

   --  The table whose attributes reach cell Cell: its row's, the row in
   --  a row group or not; 0 for none.
   function Table_Of_Cell (Self : Html_View; Cell : Positive) return Natural is
      P : Natural := Self.Doc.Nodes (Cell).Parent;
   begin
      if not Is_Tag (Self, P, "tr") then
         return 0;
      end if;
      P := Self.Doc.Nodes (P).Parent;
      if Is_Tag (Self, P, "tbody") or else Is_Tag (Self, P, "thead") or else Is_Tag (Self, P, "tfoot") then
         P := Self.Doc.Nodes (P).Parent;
      end if;
      return (if Is_Tag (Self, P, "table") then P else 0);
   end Table_Of_Cell;

   --  What table Table gives its cells, read once a document.
   function Cell_Hints (Self : in out Html_View; Table : Positive) return Table_Cell_Hints is
      Position : constant Table_Hint_Maps.Cursor := Self.Doc.Table_Hints.Find (Table);
      Result   : Table_Cell_Hints;
   begin
      if Table_Hint_Maps.Has_Element (Position) then
         return Table_Hint_Maps.Element (Position);
      end if;
      declare
         Raw     : constant String := To_String (Self.Doc.Nodes (Table).Attrs.Raw_Attrs);
         Found   : Boolean;
         V       : Natural;
         Padding : constant String := Find_Attribute (Raw, "cellpadding", Found);
      begin
         if Found and then Integer_Attribute (Padding, V) then
            Result.Padding_Set := True;
            Result.Padding := Float (V);
         end if;
         declare
            Border : constant String := Find_Attribute (Raw, "border", Found);
         begin
            --  A border that is no number is one pixel.
            if Found then
               Result.Bordered := (if Integer_Attribute (Border, V) then V > 0 else True);
            end if;
         end;
      end;
      Self.Doc.Table_Hints.Insert (Table, Result);
      return Result;
   end Cell_Hints;

   --  Whether an element Tag takes presentational attributes.
   function Takes_Hints (Self : Html_View; Tag : String) return Boolean is
     (Tag = "td" or else Tag = "th" or else Tag = "tr" or else Tag = "table"
      or else Tag = "thead" or else Tag = "tbody" or else Tag = "tfoot"
      or else Tag = "div" or else Tag = "p" or else Tag = "img" or else Tag = "hr"
      or else Tag = "font" or else Tag = "body"
      or else (Tag'Length = 2 and then Tag (Tag'First) = 'h' and then Tag (Tag'Last) in '1' .. '6')
      or else (Tag = "a" and then Opt_Text_Color.Is_Set (Self.Doc.Link_Color)));

   --  The slot part of an edge.
   function Edge_Part (E : Edge) return Slot_Part is (Slot_Part (Edge'Pos (E)));

   --  Presentational_Hints, below, for an element Tag that takes them.
   procedure Attribute_Hints
     (Self      : in out Html_View;
      Element   : Positive;
      Tag       : String;
      Hints     : out Rule_Slots;
      Align     : out Descendant_Align;
      Has_Align : out Boolean)
   with No_Inline
   is
      Raw  : constant String := To_String (Self.Doc.Nodes (Element).Attrs.Raw_Attrs);
      Cell : constant Boolean := Tag = "td" or else Tag = "th";
      R    : Rule_Slots;
      Any  : Boolean := False;

      function Is_Heading return Boolean is
        (Tag'Length = 2 and then Tag (Tag'First) = 'h' and then Tag (Tag'Last) in '1' .. '6');

      function Is_Table_Part return Boolean is
        (Cell or else Tag = "tr" or else Tag = "thead" or else Tag = "tbody"
         or else Tag = "tfoot");

      procedure Color_Hint (Name : String; Background : Boolean) is
         Found : Boolean;
         Text  : constant String := Find_Attribute (Raw, Name, Found);
         Col   : Color_Value;
      begin
         if Found and then Legacy_Color (Text, Col) then
            Apply_Property
              (R, (if Background then Prop_Background_Color else Prop_Color), Intern (Col));
            Any := True;
         end if;
      end Color_Hint;

      procedure Size_Hint
        (Name : String; Target : CSS_Property; Nonzero : Boolean := False)
      is
         Found : Boolean;
         Text  : constant String := Find_Attribute (Raw, Name, Found);
         D     : constant Opt_Size.Optional :=
           (if Found then Dimension_Attribute (Text, Nonzero) else Opt_Size.Unset);
      begin
         if Opt_Size.Is_Set (D) then
            Apply_Property (R, Target, Intern (D.Value));
            Any := True;
         end if;
      end Size_Hint;

      --  A dimension attribute as two margins.
      procedure Margin_Hint (Name : String; Side_1, Side_2 : Edge) is
         Found : Boolean;
         Text  : constant String := Find_Attribute (Raw, Name, Found);
         D     : constant Opt_Size.Optional :=
           (if Found then Dimension_Attribute (Text) else Opt_Size.Unset);
      begin
         if Opt_Size.Is_Set (D) then
            Apply_Property (R, Prop_Margin, Edge_Part (Side_1), Intern (Margin (D.Value.Size)));
            Apply_Property (R, Prop_Margin, Edge_Part (Side_2), Intern (Margin (D.Value.Size)));
            Any := True;
         end if;
      end Margin_Hint;

      --  align as text-align: center also as middle, and absmiddle, on
      --  table parts; descendants aligned with it when Descendants.
      procedure Text_Align_Hint (Value : String; Descendants : Boolean) is
         V    : constant String := Lower (Value);
         Text : Text_Align_Value;
         Kind : Descendant_Align;
      begin
         if V = "left" then
            Text := Text_Left;
            Kind := Align_Left;
         elsif V = "right" then
            Text := Text_Right;
            Kind := Align_Right;
         elsif V = "center" or else (V = "middle" and then Descendants) then
            Text := Text_Center;
            Kind := Align_Center;
         elsif V = "justify" then
            Text := Text_Justify;
            Kind := Align_Left;
         elsif V = "absmiddle" and then Is_Table_Part then
            Text := Text_Center;
            Kind := Align_None;
         else
            return;
         end if;
         Apply_Property (R, Prop_Text_Align, Intern (Text));
         Any := True;
         if Descendants then
            Align := Kind;
         end if;
      end Text_Align_Hint;

      procedure Valign_Hint is
         Found : Boolean;
         V     : constant String := Lower (Find_Attribute (Raw, "valign", Found));
      begin
         if V = "top" then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Top));
         elsif V = "middle" then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Middle));
         elsif V = "bottom" then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Bottom));
         elsif V = "baseline" then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Baseline));
         else
            return;
         end if;
         Any := True;
      end Valign_Hint;

      procedure Image_Align_Hint (Value : String) is
         V : constant String := Lower (Value);
      begin
         if V = "left" then
            Apply_Property (R, Prop_Float, Intern (Float_Left));
         elsif V = "right" then
            Apply_Property (R, Prop_Float, Intern (Float_Right));
         elsif V = "top" then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Top));
         elsif V = "texttop" then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Text_Top));
         elsif V = "middle" or else V = "center" or else V = "absmiddle"
           or else V = "abscenter"
         then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Middle));
         elsif V = "bottom" then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Bottom));
         elsif V = "baseline" then
            Apply_Property (R, Prop_Vertical_Align, Intern (VA_Baseline));
         else
            return;
         end if;
         Any := True;
      end Image_Align_Hint;

      procedure Table_Hints (Align_Text : String) is
         Found : Boolean;
         V     : Natural;
         A     : constant String := Lower (Align_Text);
      begin
         Color_Hint ("bgcolor", Background => True);
         Size_Hint ("width", Prop_Width, Nonzero => True);
         Size_Hint ("height", Prop_Height);
         declare
            Spacing : constant String := Find_Attribute (Raw, "cellspacing", Found);
         begin
            if Found and then Integer_Attribute (Spacing, V) then
               Apply_Property (R, Prop_Border_Spacing, Intern (Dashes ([Px (V)])));
               Any := True;
            end if;
         end;
         if A = "left" then
            Apply_Property (R, Prop_Float, Intern (Float_Left));
            Any := True;
         elsif A = "right" then
            Apply_Property (R, Prop_Float, Intern (Float_Right));
            Any := True;
         elsif A = "center" then
            Apply_Property (R, Prop_Margin, Edge_Part (Left), Intern (Auto_Margin));
            Apply_Property (R, Prop_Margin, Edge_Part (Right), Intern (Auto_Margin));
            Any := True;
         end if;
         declare
            Border : constant String := Find_Attribute (Raw, "border", Found);
         begin
            if Found then
               if not Integer_Attribute (Border, V) then
                  V := 1;
               end if;
               if V > 0 then
                  Apply_Property (R, Prop_Border_Width, Intern (Border_Width (Px (V))));
                  Apply_Property (R, Prop_Border_Style, Intern (Border_Style (Outset)));
                  Apply_Property (R, Prop_Border_Color, Intern (Border_Color (C (Gray))));
                  Any := True;
               end if;
            end if;
         end;
      end Table_Hints;

      procedure Font_Hints is
         Found : Boolean;
         Size  : Natural;
      begin
         Color_Hint ("color", Background => False);
         declare
            Face : constant String := Find_Attribute (Raw, "face", Found);
         begin
            if Found and then Face'Length > 0 then
               declare
                  Family : constant Opt_Font.Optional := Set_Font_Family (Face);
               begin
                  if Opt_Font.Is_Set (Family) then
                     Apply_Property (R, Prop_Font_Family, Intern (Family.Value));
                  end if;
               end;
               Any := True;
            end if;
         end;
         declare
            Text : constant String := Find_Attribute (Raw, "size", Found);
         begin
            if Found and then Legacy_Font_Size (Text, Size) then
               Apply_Property (R, Prop_Font_Size, Intern (Px (Size)));
               Any := True;
            end if;
         end;
      end Font_Hints;

      procedure Cell_Table_Hints is
         Table : constant Natural :=
           (if Self.Doc.Has_Cell_Hints then Table_Of_Cell (Self, Element) else 0);
      begin
         if Table = 0 then
            return;
         end if;
         declare
            T : constant Table_Cell_Hints := Cell_Hints (Self, Table);
         begin
            if T.Padding_Set then
               Apply_Property (R, Prop_Padding, Intern (CSS_Box (Px (T.Padding))));
               Any := True;
            end if;
            if T.Bordered then
               Apply_Property (R, Prop_Border_Width, Intern (Border_Width (Px (1))));
               Apply_Property (R, Prop_Border_Style, Intern (Border_Style (Inset)));
               Apply_Property (R, Prop_Border_Color, Intern (Border_Color (C (Gray))));
               Any := True;
            end if;
         end;
      end Cell_Table_Hints;
   begin
      Hints := Empty_Rule_Slots;
      Align := Align_None;
      Has_Align := False;

      if Tag = "a" then
         if Opt_Text_Color.Is_Set (Self.Doc.Link_Color) and then Raw'Length > 0 then
            declare
               Found  : Boolean;
               Unused : constant String := Find_Attribute (Raw, "href", Found);
               pragma Unreferenced (Unused);
            begin
               if Found then
                  Apply_Property (R, Prop_Color, Intern (Self.Doc.Link_Color.Value));
                  Hints := R;
               end if;
            end;
         end if;
         return;
      end if;

      if Cell then
         --  The table's first: the cell's own attributes come after.
         Cell_Table_Hints;
      end if;

      if Raw'Length = 0 then
         if Any then
            Hints := R;
         end if;
         return;
      end if;

      declare
         Align_Text : constant String := Find_Attribute (Raw, "align", Has_Align);
      begin
         if Tag = "body" then
            Color_Hint ("bgcolor", Background => True);
            Color_Hint ("text", Background => False);
         elsif Tag = "table" then
            Table_Hints (Align_Text);
         elsif Is_Table_Part then
            Color_Hint ("bgcolor", Background => True);
            if Has_Align then
               Text_Align_Hint (Align_Text, Descendants => True);
            end if;
            Valign_Hint;
            if not Cell then
               Size_Hint ("height", Prop_Height);
            else
               Size_Hint ("width", Prop_Width, Nonzero => True);
               Size_Hint ("height", Prop_Height, Nonzero => True);
               declare
                  Found  : Boolean;
                  Unused : constant String := Find_Attribute (Raw, "nowrap", Found);
                  pragma Unreferenced (Unused);
               begin
                  if Found then
                     --  In quirks mode, not with a width in pixels.
                     Apply_Property
                       (R, Prop_White_Space,
                        Intern (White_Space_Value'
                                  (if Self.Doc.Mode = Quirks
                                     and then State_Of (R, Prop_Width) = Valued
                                     and then Size_Of (Value_Of (R, Prop_Width)).Size.Unit = Px
                                   then WS_Normal else WS_Nowrap)));
                     Any := True;
                  end if;
               end;
            end if;
         elsif Tag = "div" then
            if Has_Align then
               Text_Align_Hint (Align_Text, Descendants => True);
            end if;
         elsif Tag = "p" or else Is_Heading then
            if Has_Align then
               Text_Align_Hint (Align_Text, Descendants => False);
            end if;
         elsif Tag = "img" then
            Size_Hint ("width", Prop_Width);
            Size_Hint ("height", Prop_Height);
            if Has_Align then
               Image_Align_Hint (Align_Text);
            end if;
            Margin_Hint ("hspace", Left, Right);
            Margin_Hint ("vspace", Top, Bottom);
         elsif Tag = "hr" then
            Size_Hint ("width", Prop_Width);
         elsif Tag = "font" then
            Font_Hints;
         end if;
      end;

      if Any then
         Hints := R;
      end if;
   end Attribute_Hints;

   procedure Presentational_Hints
     (Self      : in out Html_View;
      Element   : Positive;
      Hints     : out Rule_Slots;
      Align     : out Descendant_Align;
      Has_Align : out Boolean)
   is
      Tag   : constant String := To_String (Self.Doc.Nodes (Element).Tag_Name);
      Empty : Rule_Slots;
   begin
      if Takes_Hints (Self, Tag) then
         Attribute_Hints (Self, Element, Tag, Hints, Align, Has_Align);
      else
         Hints := Empty;
         Align := (if Tag = "center" then Align_Center else Align_None);
         Has_Align := False;
      end if;
   end Presentational_Hints;

   procedure Direction_Hints
     (Self    : Html_View;
      Element : Positive;
      Tag     : String;
      Hints   : in out Rule_Slots)
   is
      Own : constant Boolean :=
        Element <= Natural (Self.Doc.Directions.Length)
        and then Self.Doc.Directions (Element).Attribute /= Dir_None;
      R   : Rule_Slots;
   begin
      if not Own and then Tag /= "bdo" then
         return;
      end if;
      if Own then
         Apply_Property
           (R, Prop_Direction,
            Intern (Direction_Value'(if Self.Doc.Directions (Element).RTL then Dir_RTL else Dir_LTR)));
         Apply_Property (R, Prop_Unicode_Bidi, Intern (Bidi_Isolate));
      end if;
      if Tag = "bdo" then
         Apply_Property (R, Prop_Unicode_Bidi, Intern (Bidi_Isolate_Override));
      end if;
      Merge_Into (Hints, R);
   end Direction_Hints;

end Adi.Widget.Html_View.Hints;
