--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Calc;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;

package body Adi.Widget.Html_View.Layout_Boxes is

   function Find_List_Context (C : Layout_Context; Node_Index : Natural) return Natural;

   function Parse_Integer
     (Text  : String;
      Value : out Integer) return Boolean
   is
      I        : Natural := Text'First;
      Negative : Boolean := False;
      Mag      : Long_Long_Integer := 0;
   begin
      Value := 0;
      while I <= Text'Last and then Is_Whitespace (Text (I)) loop
         I := I + 1;
      end loop;
      if I <= Text'Last and then Text (I) in '+' | '-' then
         Negative := Text (I) = '-';
         I := I + 1;
      end if;
      if I > Text'Last or else Text (I) not in '0' .. '9' then
         return False;
      end if;
      while I <= Text'Last and then Text (I) in '0' .. '9' loop
         Mag := Long_Long_Integer'Min
           (Long_Long_Integer (Integer'Last),
            Mag * 10 + Long_Long_Integer (Character'Pos (Text (I)) - Character'Pos ('0')));
         I := I + 1;
      end loop;
      Value := Integer (if Negative then -Mag else Mag);
      return True;
   end Parse_Integer;

   function Is_Block_Element
     (Tag         : String;
      Display_Set : Boolean;
      Style       : Resolved_Style) return Boolean
   is
   begin
      if Display_Set then
         return Style.Display in Block | Flex | Inline_Flex | Grid | Inline_Grid
                               | Table | Inline_Table | Table_Caption;
      end if;

      return Is_Block_Tag (Tag);
   end Is_Block_Element;

   function Local_Font_Size_Px (C : Layout_Context; Style : Resolved_Style) return Pixel_Type is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
   begin
      return Pixel_Type'Max
        (1.0,
         Html_Length_To_Px
           (Style.Font_Size,
            Self.Content_Scale,
            Container_Size => Default_Font_Px (Self.Content_Scale),
            Font_Size      => Default_Font_Px (Self.Content_Scale),
            Root_Font_Size => Root_Font_Px,
            Viewport_Width => Content.Width,
            Viewport_Height => Content.Height));
   end Local_Font_Size_Px;

   procedure Cascade_Font_Size
     (C            : Layout_Context;
      Result       : in out Resolved_Style;
      Parent_Style : Resolved_Style)
   is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
      Parent_Px : constant Pixel_Type := Local_Font_Size_Px (C, Parent_Style);
      Raw       : constant Pixel_Type :=
        Length_To_Px
          (Result.Font_Size,
           Container_Size  => Parent_Px,
           Font_Size       => Parent_Px,
           Root_Font_Size  => Root_Font_Px,
           Viewport_Width  => Content.Width,
           Viewport_Height => Content.Height);
      --  Px and dip take the content scale; em and rem have it
      --  through Parent_Px and Root_Font_Px, an inherited Pix is
      --  already final, and vw/vh resolve against a viewport that is
      --  not scaled here.
      --  An expression scales each of its lengths so.
      Own_Px : constant Pixel_Type :=
        Pixel_Type'Max
          (1.0,
           (if Result.Font_Size.Unit = Calc then
               Html_Length_To_Px
                 (Result.Font_Size, Self.Content_Scale,
                  Container_Size  => Parent_Px,
                  Font_Size       => Parent_Px,
                  Root_Font_Size  => Root_Font_Px,
                  Viewport_Width  => Content.Width,
                  Viewport_Height => Content.Height)
            elsif Result.Font_Size.Unit in Px | Dip then
               Raw * Pixel_Type'Max (0.01, Self.Content_Scale)
            else
               Raw));
   begin
      Result.Font_Size := Pix (Float (Own_Px));

      --  A line height in em or % is computed here, against the size
      --  just settled, so descendants inherit the length rather than
      --  apply the factor to their own fonts.
      if Result.Line_Height.Kind = LH_Length
        and then Result.Line_Height.Height.Unit in Em | Pct
      then
         Result.Line_Height :=
           (Kind   => LH_Length,
            Height =>
              Pix (Result.Line_Height.Height.Amount
                   / (if Result.Line_Height.Height.Unit = Pct then 100.0 else 1.0)
                   * Float (Own_Px * Get_Active_Text_Scale)));

      --  So is an expression: its em and % as above, its other lengths
      --  as a line height in them is measured.
      elsif Result.Line_Height.Kind = LH_Length
        and then Result.Line_Height.Height.Unit = Calc
      then
         declare
            function Part (P : Length_Value) return Float is
              (case P.Unit is
                  when Em  => P.Amount * Float (Own_Px * Get_Active_Text_Scale),
                  when Pct => P.Amount / 100.0 * Float (Own_Px * Get_Active_Text_Scale),
                  when others =>
                    Float (Html_Length_To_Px
                             (P, Self.Content_Scale,
                              Container_Size  => Own_Px,
                              Font_Size       => Own_Px,
                              Root_Font_Size  => Root_Font_Px,
                              Viewport_Width  => Content.Width,
                              Viewport_Height => Content.Height)));
         begin
            Result.Line_Height :=
              (Kind   => LH_Length,
               Height => Pix (Adi.CSS_Calc.Evaluate (Result.Line_Height.Height, Part'Access)));
         end;
      end if;
   end Cascade_Font_Size;

   function Local_Length_To_Px
     (C              : Layout_Context;
      L              : Length_Value;
      Container_Size : Pixel_Type := 0.0;
      Font_Size      : Pixel_Type)
      return Pixel_Type
   is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
   begin
      return Html_Length_To_Px
        (L,
         Scale           => Self.Content_Scale,
         Container_Size  => Container_Size,
         Font_Size       => Font_Size,
         Root_Font_Size  => Root_Font_Px,
         Viewport_Width  => Content.Width,
         Viewport_Height => Content.Height);
   end Local_Length_To_Px;

   function Declared_Px
     (C : Layout_Context;
      S : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style)
      return Pixel_Type is
     (if S.Kind = Fixed and then (not Adi.CSS_Calc.Has_Percent (S.Size) or else Of_Size > 0.0)
      then Local_Length_To_Px (C, S.Size, Of_Size, Local_Font_Size_Px (C, Style))
      else Pixel_Type'Last);

   function Block_Width (C : Layout_Context) return Pixel_Type is
     (Pixel_Type'Max (0.0, C.Flow.Block_Right - C.Flow.Block_Left));

   function Resolve_Box_Edges
     (C               : Layout_Context;
      Box             : CSS_Box_Value;
      Style           : Resolved_Style;
      Container_Width : Pixel_Type) return Edge_Pixels
   is
      --  Read only by em and calc() lengths.
      Font_Px : constant Pixel_Type :=
        (if (case Box.Kind is
                when Gap_Uniform => Box.All_Sides.Unit in Em | Calc,
                when Axis        => Box.Vertical.Unit in Em | Calc
                                    or else Box.Horizontal.Unit in Em | Calc,
                when Per_Side    => (for some L of Box.Sides => L.Unit in Em | Calc))
         then Local_Font_Size_Px (C, Style) else 0.0);

      function To_Px (L : Length_Value) return Pixel_Type is
      begin
         return Local_Length_To_Px
           (C, L,
            Container_Size => Container_Width,
            Font_Size => Font_Px);
      end To_Px;
   begin
      case Box.Kind is
         when Gap_Uniform =>
            declare
               V : constant Pixel_Type := To_Px (Box.All_Sides);
            begin
               return (Top => V, Right => V, Bottom => V, Left => V);
            end;

         when Axis =>
            declare
               Vert  : constant Pixel_Type := To_Px (Box.Vertical);
               Horiz : constant Pixel_Type := To_Px (Box.Horizontal);
            begin
               return (Top => Vert, Right => Horiz, Bottom => Vert, Left => Horiz);
            end;

         when Per_Side =>
            return
              (Top    => To_Px (Box.Sides (Top)),
               Right  => To_Px (Box.Sides (Right)),
               Bottom => To_Px (Box.Sides (Bottom)),
               Left   => To_Px (Box.Sides (Left)));
      end case;
   end Resolve_Box_Edges;

   function Resolve_Margin_Edges
     (C               : Layout_Context;
      M               : Margin_Sides;
      Style           : Resolved_Style;
      Container_Width : Pixel_Type) return Edge_Pixels
   is
      --  Read only by em and calc() lengths.
      Font_Px : constant Pixel_Type :=
        (if (for some Side of M => Side.Kind = Fixed and then Side.Length.Unit in Em | Calc)
         then Local_Font_Size_Px (C, Style) else 0.0);

      function To_Px (Side : Margin_Value) return Pixel_Type is
      begin
         if Side.Kind = Auto then
            return 0.0;
         end if;
         return Local_Length_To_Px
           (C, Side.Length,
            Container_Size => Container_Width,
            Font_Size => Font_Px);
      end To_Px;
   begin
      return
        (Top    => To_Px (M (Top)),
         Right  => To_Px (M (Right)),
         Bottom => To_Px (M (Bottom)),
         Left   => To_Px (M (Left)));
   end Resolve_Margin_Edges;

   procedure Size_Block_Width
     (C        : Layout_Context;
      Style    : Resolved_Style;
      Avail    : Pixel_Type;
      Of_W     : Pixel_Type;
      Insets_W : Pixel_Type;
      Margins  : in out Edge_Pixels;
      Set      : out Boolean;
      W        : out Pixel_Type;
      Claim    : out Pixel_Type;
      Cap      : out Pixel_Type;
      Fit_Min  : Pixel_Type := -1.0;
      Fit_Max  : Pixel_Type := -1.0;
      Aligned  : Descendant_Align := Align_None)
   is
      Normal : constant Boolean := C.Flow.Sizing = Normal_Sizing;
      Pct_Of : constant Pixel_Type := (if Normal then Of_W else 0.0);
      Auto_W : constant Pixel_Type :=
        Pixel_Type'Max (0.0, Avail - Margins.Left - Margins.Right);
      Min_W  : constant Pixel_Type := Declared_Px (C, Style.Min_Width, Pct_Of, Style);
      Decl_W : constant Pixel_Type := Declared_Px (C, Style.Width, Pct_Of, Style);
   begin
      W := Decl_W;
      if W = Pixel_Type'Last then
         W := (if Fit_Max < 0.0 then Auto_W
               else Pixel_Type'Max (Fit_Min, Pixel_Type'Min (Fit_Max, Auto_W)));
      end if;
      W := Pixel_Type'Min (W, Declared_Px (C, Style.Max_Width, Pct_Of, Style));
      if Min_W /= Pixel_Type'Last then
         W := Pixel_Type'Max (W, Min_W);
      end if;
      --  A table is no narrower than its content (CSS 2.1 17.5.2.2).
      if Fit_Max >= 0.0 then
         W := Pixel_Type'Max (W, Fit_Min);
      end if;
      W := Pixel_Type'Max (W, Insets_W);
      Set := W /= Auto_W;

      --  Measured, a box asks for its width when one is declared; else
      --  for its content's, at least its min-width and insets and at
      --  most its max-width (CSS Sizing 3 5.2).
      if Normal then
         Claim := (if Set then W else -1.0);
         Cap := Pixel_Type'Last;
      elsif Decl_W /= Pixel_Type'Last or else Fit_Max >= 0.0 then
         Claim := W;
         Cap := (if Decl_W /= Pixel_Type'Last then W else Pixel_Type'Last);
      else
         declare
            Floor : constant Pixel_Type :=
              Pixel_Type'Max (Insets_W, (if Min_W = Pixel_Type'Last then 0.0 else Min_W));
            Max_W : constant Pixel_Type := Declared_Px (C, Style.Max_Width, Pct_Of, Style);
         begin
            Claim := (if Floor > 0.0 then Floor else -1.0);
            Cap := (if Max_W = Pixel_Type'Last then Max_W else Pixel_Type'Max (Floor, Max_W));
         end;
      end if;

      if Set then
         Place_In_Width (C, Style, Avail, W, Margins, Aligned);
      end if;
   end Size_Block_Width;

   procedure Place_In_Width
     (C       : Layout_Context;
      Style   : Resolved_Style;
      Avail   : Pixel_Type;
      W       : Pixel_Type;
      Margins : in out Edge_Pixels;
      Aligned : Descendant_Align := Align_None)
   is
      Normal : constant Boolean := C.Flow.Sizing = Normal_Sizing;
      Current_Line_RTL : Boolean renames C.Flow.Current_Line_RTL;
   begin
      if Normal and then Style.Margin (Left).Kind = Auto then
         declare
            Free : constant Pixel_Type := Avail - W - Margins.Left - Margins.Right;
         begin
            if Free > 0.0 then
               Margins.Left := Margins.Left
                 + (if Style.Margin (Right).Kind = Auto then Free / 2.0 else Free);
            end if;
         end;

      --  A box narrower than its room, without auto margins, sits
      --  where an ancestor's align attribute or center puts it.
      elsif Normal and then Aligned in Align_Center | Align_Right
        and then Style.Margin (Right).Kind /= Auto
      then
         declare
            Free : constant Pixel_Type := Avail - W - Margins.Left - Margins.Right;
         begin
            if Free > 0.0 then
               Margins.Left := Margins.Left
                 + (if Aligned = Align_Center then Free / 2.0 else Free);
            end if;
         end;

      --  Over-constrained in an rtl containing block, a width, min- or
      --  max-width deciding it, the left margin gives way: the box
      --  sits at the right, and one too wide reaches out at the left.
      elsif Normal and then Current_Line_RTL
        and then Aligned = Align_None
        and then Style.Margin (Right).Kind /= Auto
      then
         Margins.Left := Avail - W - Margins.Right;
      end if;
   end Place_In_Width;

   procedure Resolve_Image_Run_Size
     (C     : Layout_Context;
      Style : Resolved_Style;
      W     : in out Pixel_Type;
      H     : in out Pixel_Type;
      Sized : out Boolean)
   is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
      Flow : Flow_State renames C.Flow;
      Target_W : Pixel_Type := 0.0;
      Target_H : Pixel_Type := 0.0;
      Font_Px  : constant Pixel_Type := Local_Font_Size_Px (C, Style);
   begin
      if H <= 0.0 then
         H := Pixel_Type'Max
           (1.0,
            Measure_Line_Height
              (Style,
               Self.Content_Scale,
               Root_Font_Px,
               Content.Width,
               Content.Height));
      end if;

      if Style.Width.Kind = Fixed then
         Target_W := Local_Length_To_Px
           (C, Style.Width.Size,
            Container_Size => Block_Width (C),
            Font_Size => Font_Px);
      end if;

      if Style.Height.Kind = Fixed then
         Target_H := Local_Length_To_Px
           (C, Style.Height.Size,
            Container_Size => Content.Height,
            Font_Size => Font_Px);
      end if;

      if Target_W > 0.0 and then Target_H > 0.0 then
         W := Target_W;
         H := Target_H;
      elsif Target_W > 0.0 then
         if W > 0.0 and then H > 0.0 then
            H := H * (Target_W / W);
         end if;
         W := Target_W;
      elsif Target_H > 0.0 then
         if W > 0.0 and then H > 0.0 then
            W := W * (Target_H / H);
         end if;
         H := Target_H;
      end if;

      Sized := W > 0.0 or else Style.Width.Kind = Fixed;

      --  max-width caps the width, the height keeping the ratio.
      if Style.Max_Width.Kind = Fixed then
         declare
            Limit : constant Pixel_Type :=
              Pixel_Type'Max
                (0.0,
                 Local_Length_To_Px
                   (C, Style.Max_Width.Size, Container_Size => Block_Width (C), Font_Size => Font_Px));
         begin
            if W > Limit then
               --  A declared height stands; an automatic one keeps
               --  the ratio.
               if W > 0.0 and then Target_H <= 0.0 then
                  H := H * (Limit / W);
               end if;
               W := Limit;
            end if;
         end;
      end if;

      --  An image sized by a percentage gives way to its container: it
      --  asks for no width of a minimum it is measured for.
      if Flow.Sizing = Min_Content_Sizing
        and then ((Style.Width.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (Style.Width.Size))
                  or else (Style.Max_Width.Kind = Fixed
                           and then Adi.CSS_Calc.Has_Percent (Style.Max_Width.Size)))
      then
         W := 0.0;
      end if;

      W := Pixel_Type'Max (0.0, W);
      H := Pixel_Type'Max (0.0, H);
   end Resolve_Image_Run_Size;

   function Element_Style
     (C       : Layout_Context;
      Element : Positive; Parent_Style : Resolved_Style) return Resolved_Style
   is
      Self : Html_View renames C.View.all;
   begin
      Ensure_Cascade (Self, Element);
      declare
         --  Read in place: nothing here changes the cascades.
         Style : Resolved_Style :=
           Resolve_Element_Style (Self.Cascade_Rules (Self.Cascades (Element).Rules_At), Parent_Style, True);
      begin
         Cascade_Font_Size (C, Style, Parent_Style);
         return Style;
      end;
   end Element_Style;

   function Find_List_Context (C : Layout_Context; Node_Index : Natural) return Natural is
      List_Stack : List_Context_Vectors.Vector renames C.List_Stack;
   begin
      if Node_Index = 0 then
         return 0;
      end if;

      for I in reverse 1 .. Natural (List_Stack.Length) loop
         if List_Stack.Element (Positive (I)).Node_Index = Positive (Node_Index) then
            return I;
         end if;
      end loop;

      return 0;
   end Find_List_Context;

   function Resolve_List_Item_Number
     (C          : in out Layout_Context;
      Node_Index : Positive;
      Attrs      : Element_Attributes) return Integer
   is
      Self : Html_View renames C.View.all;
      List_Stack : List_Context_Vectors.Vector renames C.List_Stack;
      Ctx_Idx : constant Natural :=
        Find_List_Context (C, Self.Nodes.Element (Node_Index).Parent);
      Ctx : List_Context;
      Explicit_Value : Integer := 0;
      Number : Integer := 0;
   begin
      if Ctx_Idx = 0 then
         return 0;
      end if;

      Ctx := List_Stack.Element (Positive (Ctx_Idx));
      if not Ctx.Ordered then
         return 0;
      end if;

      if Length (Attrs.Value_Attr) > 0
        and then Parse_Integer (To_String (Attrs.Value_Attr), Explicit_Value)
      then
         Ctx.Next_Number := Explicit_Value;
      end if;

      Number := Ctx.Next_Number;
      if Ctx.Next_Number < Integer'Last then
         Ctx.Next_Number := Ctx.Next_Number + 1;
      end if;
      List_Stack.Replace_Element (Positive (Ctx_Idx), Ctx);
      return Number;
   end Resolve_List_Item_Number;

   function Gap_Px
     (C : Layout_Context;
      G : Gap_Value; Row_Gap : Boolean; Of_Size : Pixel_Type;
      Style : Resolved_Style) return Pixel_Type
   is
      L : constant Length_Value :=
        (case G.Kind is
            when Gap_Uniform  => G.All_Gap,
            when Gap_Separate => (if Row_Gap then G.Row_Gap else G.Column_Gap));
   begin
      return Local_Length_To_Px (C, L, Of_Size, Local_Font_Size_Px (C, Style));
   end Gap_Px;

   function Minimum_Px
     (C : Layout_Context;
      V : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style)
      return Pixel_Type
   is
      P : constant Pixel_Type := Declared_Px (C, V, Of_Size, Style);
   begin
      return (if P = Pixel_Type'Last then 0.0 else P);
   end Minimum_Px;

   function Across (M : Edge_Pixels) return Pixel_Type is (M.Left + M.Right);

   function Down (M : Edge_Pixels) return Pixel_Type is (M.Top + M.Bottom);

end Adi.Widget.Html_View.Layout_Boxes;
