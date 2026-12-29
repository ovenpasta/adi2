--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Calc;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;

package body Adi.Widget.Html_View.Layout_Boxes is

   function Find_List_Context (C : Layout_Context; Node_Index : Natural) return Natural;

   function Is_Block_Element
     (Tag         : String;
      Display_Set : Boolean;
      Style       : Resolved_Style) return Boolean
   is
   begin
      if Display_Set then
         return Style.Display in Block | Flow_Root | Flex | Inline_Flex | Grid | Inline_Grid
                               | Table | Inline_Table | Table_Caption;
      end if;

      return Is_Block_Tag (Tag);
   end Is_Block_Element;

   function Local_Font_Size_Px (C : Layout_Context; Style : Resolved_Style) return Pixel_Type is
     (Html_Font_Size_Px
        (Style.Font_Size, C.View.Content_Scale, C.Root_Font_Px, C.Content.Width, C.Content.Height));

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
               Clamp_Length
                 (Raw * Clamp_Length (Pixel_Type'Max (0.01, Self.Content_Scale)))
            else
               Raw));
      Line_Px : constant Float :=
        Float (Clamp_Length (Own_Px * Clamp_Length (Get_Active_Text_Scale)));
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
              Pix (Clamp_Length
                     (Clamp_Length (Result.Line_Height.Height.Amount)
                      / (if Result.Line_Height.Height.Unit = Pct then 100.0 else 1.0)
                      * Line_Px)));

      --  So is an expression: its em and % as above, its other lengths
      --  as a line height in them is measured.
      elsif Result.Line_Height.Kind = LH_Length
        and then Result.Line_Height.Height.Unit = Calc
      then
         declare
            function Part (P : Length_Value) return Float is
              (case P.Unit is
                  when Em  => Clamp_Length (Clamp_Length (P.Amount) * Line_Px),
                  when Pct => Clamp_Length (Clamp_Length (P.Amount) / 100.0 * Line_Px),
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
               Height => Pix (Clamp_Length
                                (Adi.CSS_Calc.Evaluate (Result.Line_Height.Height, Part'Access))));
         end;
      end if;
      Carry_Decorations (C, Result, Parent_Style);
   end Cascade_Font_Size;

   procedure Carry_Decorations
     (C            : Layout_Context;
      Style        : in out Resolved_Style;
      Parent_Style : Resolved_Style)
   is
      --  A flex or grid item is blockified and does not float.
      In_Flow : constant Boolean :=
        Style.Position not in Absolute | Fixed
        and then (Parent_Style.Display in Flex | Inline_Flex | Grid | Inline_Grid
                  or else (Style.Float_Mode = Float_None and then not Is_Atomic_Display (Style)));
      Around : Decorations_Id := Parent_Style.Decorations;
      Theirs : Decoration_Value := Decoration_Of (Around);
      Own    : Decoration_Value := Decoration_Of (Style.Decorations);
   begin
      --  The parent's own is first where it has one, kept for its values
      --  alone where it has no line.
      if Theirs.Line /= Parent_Style.Text_Decoration then
         Theirs := (others => <>);
      elsif Theirs.Line = Decoration_None then
         Around := Theirs.Above;
      end if;

      if Style.Text_Decoration = Inherit_Decoration then
         Style.Text_Decoration := Parent_Style.Text_Decoration;
      end if;
      Own.Line := Style.Text_Decoration;
      if Own.Style = Inherit_Decoration_Style then
         Own.Style := Theirs.Style;
      end if;
      if Own.Color = CSS_Styles.C (Inherit) then
         Own.Color := Theirs.Color;
      end if;
      if Own.Thickness.Kind = Thickness_Inherit then
         Own.Thickness := Theirs.Thickness;
      end if;

      if not In_Flow then
         Around := No_Decorations;
      end if;
      if Own = (others => <>) or else Style.Display = Display_Contents then
         Style.Decorations := Around;
         return;
      end if;
      declare
         Font : constant Pixel_Type := Local_Font_Size_Px (C, Style);
      begin
         if Own.Thickness.Kind = Thickness_Length then
            Own.Thickness.Length :=
              Pix (Float (Local_Length_To_Px
                            (C, Own.Thickness.Length, Container_Size => Font, Font_Size => Font)));
         end if;
         Own.Used_Color := Used_Color (Own.Color, Used_Current_Color (Style));
         Own.Font_Size := Pix (Float (Font));
         Own.Above := Around;
         Style.Decorations := Intern (Own);
      end;
   end Carry_Decorations;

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

   function Box_Insets
     (C : Layout_Context; Style : Resolved_Style; Of_W : Pixel_Type) return Edge_Pixels
   is
      Pad : constant Edge_Pixels :=
        (if Style.Border_Collapse = Collapse_Borders
           and then Style.Display in Table | Inline_Table
         then Zero_Edges
         else Resolve_Box_Edges (C, Style.Padding, Style, Of_W));
      Brd : constant Edge_Pixels := Lines.Border_Edges (C, Style);
   begin
      return (Top    => Pad.Top + Brd.Top,
              Right  => Pad.Right + Brd.Right,
              Bottom => Pad.Bottom + Brd.Bottom,
              Left   => Pad.Left + Brd.Left);
   end Box_Insets;

   function Box_Px
     (C          : Layout_Context;
      S          : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style;
      Insets     : Pixel_Type;
      Border_Box : Boolean := False) return Pixel_Type
   is
      D : constant Pixel_Type := Declared_Px (C, S, Of_Size, Style);
   begin
      return (if D = Pixel_Type'Last then D else Box_Size (Style, D, Insets, Border_Box));
   end Box_Px;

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
         return Pixel_Type'Max
           (0.0,
            Local_Length_To_Px
              (C, L,
               Container_Size => Container_Width,
               Font_Size => Font_Px));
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
      Min_W  : constant Pixel_Type := Box_Px (C, Style.Min_Width, Pct_Of, Style, Insets_W);
      Decl_W : constant Pixel_Type := Box_Px (C, Style.Width, Pct_Of, Style, Insets_W);
      Max_W  : constant Pixel_Type := Box_Px (C, Style.Max_Width, Pct_Of, Style, Insets_W);
   begin
      W := Decl_W;
      if W = Pixel_Type'Last then
         W := (if Fit_Max < 0.0 then Auto_W
               else Pixel_Type'Max (Fit_Min, Pixel_Type'Min (Fit_Max, Auto_W)));
      end if;
      W := Pixel_Type'Min (W, Max_W);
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

   procedure Size_Replaced
     (C       : Layout_Context;
      Style   : Resolved_Style;
      Nat     : Natural_Size;
      Of_W    : Pixel_Type;
      Of_H    : Pixel_Type;
      Insets  : Edge_Pixels;
      W, H    : out Pixel_Type;
      Fill        : Pixel_Type := -1.0;
      Fixed_W     : Pixel_Type := -1.0;
      Stretch_W, Stretch_H : Pixel_Type := -1.0;
      Min_Content : Boolean := False)
   is
      Self    : Html_View renames C.View.all;
      None    : constant Pixel_Type := Pixel_Type'Last;
      Scale   : constant Pixel_Type := Pixel_Type'Max (0.01, Self.Content_Scale);
      In_W    : constant Pixel_Type := Across (Insets);
      In_H    : constant Pixel_Type := Down (Insets);
      Measured : constant Boolean := Of_W < 0.0;

      --  A declared size as a content size; None for auto or a
      --  percentage of nothing.
      function Content
        (S : Size_Value; Of_Size, Insets_Sum : Pixel_Type) return Pixel_Type
      is
         P : constant Pixel_Type := Box_Px (C, S, Of_Size, Style, Insets_Sum);
      begin
         return (if P = None then None else Pixel_Type'Max (0.0, P - Insets_Sum));
      end Content;

      Decl_W : constant Pixel_Type :=
        (if Stretch_W >= 0.0 then Stretch_W else Content (Style.Width, Of_W, In_W));
      Decl_H : constant Pixel_Type :=
        (if Stretch_H >= 0.0 then Stretch_H else Content (Style.Height, Of_H, In_H));
      Min_W  : constant Pixel_Type :=
        (if Content (Style.Min_Width, Of_W, In_W) = None then 0.0
         else Content (Style.Min_Width, Of_W, In_W));
      Max_W  : constant Pixel_Type := Pixel_Type'Max (Min_W, Content (Style.Max_Width, Of_W, In_W));
      Min_H  : constant Pixel_Type :=
        (if Content (Style.Min_Height, Of_H, In_H) = None then 0.0
         else Content (Style.Min_Height, Of_H, In_H));
      Max_H  : constant Pixel_Type := Pixel_Type'Max (Min_H, Content (Style.Max_Height, Of_H, In_H));

      Ratio  : constant Pixel_Type := Nat.Ratio;
      --  The natural size, a missing side from the other by the ratio.
      Nat_W  : constant Pixel_Type :=
        (if Nat.W > 0.0 then Nat.W elsif Nat.H > 0.0 and then Ratio > 0.0 then Nat.H * Ratio
         else 0.0);
      Nat_H  : constant Pixel_Type :=
        (if Nat.H > 0.0 then Nat.H elsif Nat.W > 0.0 and then Ratio > 0.0 then Nat.W / Ratio
         else 0.0);

      function Clamp_W (V : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max (Min_W, Pixel_Type'Min (V, Max_W)));
      function Clamp_H (V : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max (Min_H, Pixel_Type'Min (V, Max_H)));

      --  The height of a width V: from the ratio, else natural, else
      --  the default object height.
      function Height_Of (V : Pixel_Type) return Pixel_Type is
        (if Ratio > 0.0 then V / Ratio
         elsif Nat_H > 0.0 then Nat_H
         else Default_Object_H * Scale);
   begin
      if Fixed_W >= 0.0 then
         W := Fixed_W;
         H := Clamp_H ((if Decl_H /= None then Decl_H else Height_Of (W)));
         return;
      end if;

      --  A declared size stands within its limits, and an automatic one
      --  follows it by the ratio (CSS 2.1 10.3.2, 10.6.2, 10.4, 10.7).
      if Decl_W /= None and then Decl_H /= None then
         W := Clamp_W (Decl_W);
         H := Clamp_H (Decl_H);
      elsif Decl_W /= None then
         W := Clamp_W (Decl_W);
         H := Clamp_H (Height_Of (W));
      elsif Decl_H /= None then
         H := Clamp_H (Decl_H);
         W := Clamp_W
           ((if Ratio > 0.0 then H * Ratio
             elsif Nat_W > 0.0 then Nat_W
             else Default_Object_W * Scale));
      elsif Ratio <= 0.0 then
         --  No ratio: a missing side is the default object's, and the
         --  limits apply apart.
         W := Clamp_W ((if Nat_W > 0.0 then Nat_W else Default_Object_W * Scale));
         H := Clamp_H ((if Nat_H > 0.0 then Nat_H else Default_Object_H * Scale));
      else
         --  A ratio without a natural size is as wide as the room a
         --  block has (CSS 2.1 10.3.2), else the default object.
         W := (if Nat_W > 0.0 then Nat_W
               elsif Fill >= 0.0 then Fill
               else Default_Object_W * Scale);
         H := (if Nat.W > 0.0 and then Nat.H > 0.0 then Nat.H else W / Ratio);
         --  No room: the limits, the ratio kept where they let it.
         if W <= 0.0 then
            W := Clamp_W (0.0);
            H := W / Ratio;
            if H < Min_H then
               H := Min_H;
               W := Clamp_W (H * Ratio);
            end if;
            H := Clamp_H (H);
         end if;
      end if;

      --  Both automatic with a ratio: the limits' table, keeping the
      --  ratio where it can (CSS 2.1 10.4).
      if Decl_W /= None or else Decl_H /= None or else Ratio <= 0.0
        or else W <= 0.0 or else H <= 0.0
      then
         null;
      elsif W > Max_W and then H > Max_H then
         if Max_W / W <= Max_H / H then
            H := Pixel_Type'Max (Min_H, Max_W * H / W);
            W := Max_W;
         else
            W := Pixel_Type'Max (Min_W, Max_H * W / H);
            H := Max_H;
         end if;
      elsif W < Min_W and then H < Min_H then
         if Min_W / W <= Min_H / H then
            W := Pixel_Type'Min (Max_W, Min_H * W / H);
            H := Min_H;
         else
            H := Pixel_Type'Min (Max_H, Min_W * H / W);
            W := Min_W;
         end if;
      elsif W < Min_W and then H > Max_H then
         W := Min_W;
         H := Max_H;
      elsif W > Max_W and then H < Min_H then
         W := Max_W;
         H := Min_H;
      elsif W > Max_W then
         H := Pixel_Type'Max (Max_W * H / W, Min_H);
         W := Max_W;
      elsif W < Min_W then
         H := Pixel_Type'Min (Min_W * H / W, Max_H);
         W := Min_W;
      elsif H > Max_H then
         W := Pixel_Type'Max (Max_H * W / H, Min_W);
         H := Max_H;
      elsif H < Min_H then
         W := Pixel_Type'Min (Min_H * W / H, Max_W);
         H := Min_H;
      end if;

      --  An image sized by a percentage width or max-width is
      --  compressible: its min-content contribution resolves them against
      --  zero, leaving its min-width (CSS Sizing 3 5.2.1, 5.2.2).
      if Measured and then Min_Content then
         declare
            Pct_W   : constant Boolean :=
              Style.Width.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (Style.Width.Size);
            Pct_Max : constant Boolean :=
              Style.Max_Width.Kind = Fixed
              and then Adi.CSS_Calc.Has_Percent (Style.Max_Width.Size);
            Font_Px : constant Pixel_Type :=
              (if Pct_W or else Pct_Max then Local_Font_Size_Px (C, Style) else 0.0);
            --  S against a width of zero, as a content width.
            function At_Zero (S : Size_Value) return Pixel_Type is
              (Pixel_Type'Max
                 (0.0,
                  Box_Size (Style, Local_Length_To_Px (C, S.Size, 0.0, Font_Px),
                            In_W)
                  - In_W));
         begin
            if Pct_W or else Pct_Max then
               W := Pixel_Type'Max
                 (Min_W,
                  Pixel_Type'Min
                    ((if Pct_W then At_Zero (Style.Width) else W),
                     (if Pct_Max then At_Zero (Style.Max_Width) else W)));
            end if;
         end;
      end if;

      W := Pixel_Type'Max (0.0, W);
      H := Pixel_Type'Max (0.0, H);
   end Size_Replaced;

   procedure Size_Replaced_Box
     (C          : Layout_Context;
      Style      : Resolved_Style;
      Nat        : Natural_Size;
      Of_W, Of_H : Pixel_Type;
      Insets     : Edge_Pixels;
      Room       : Pixel_Type;
      W, H       : out Pixel_Type;
      Stretch_W, Stretch_H : Pixel_Type := -1.0;
      Min_Content : Boolean := False)
   is
      CW, CH : Pixel_Type;

      function Inside (Size, Edges : Pixel_Type) return Pixel_Type is
        (if Size < 0.0 then Size else Pixel_Type'Max (0.0, Size - Edges));
   begin
      Size_Replaced
        (C, Style, Nat, Of_W, Of_H, Insets, CW, CH,
         Stretch_W => Inside (Stretch_W, Across (Insets)),
         Stretch_H => Inside (Stretch_H, Down (Insets)),
         Fill => (if Of_W < 0.0 then 0.0 else Pixel_Type'Max (0.0, Room - Across (Insets))),
         Min_Content => Min_Content);
      W := CW + Across (Insets);
      H := CH + Down (Insets);
   end Size_Replaced_Box;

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
           Resolve_Element_Style (Self, Element, Parent_Style, True);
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
        Find_List_Context (C, Self.Doc.Nodes.Element (Node_Index).Parent);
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
      return Pixel_Type'Max
        (0.0, Local_Length_To_Px (C, L, Of_Size, Local_Font_Size_Px (C, Style)));
   end Gap_Px;

   function Minimum_Px
     (C      : Layout_Context;
      V      : Size_Value; Of_Size : Pixel_Type; Style : Resolved_Style;
      Insets : Pixel_Type) return Pixel_Type
   is
      P : constant Pixel_Type := Box_Px (C, V, Of_Size, Style, Insets);
   begin
      return (if P = Pixel_Type'Last then Insets else P);
   end Minimum_Px;

   function Across (M : Edge_Pixels) return Pixel_Type is (M.Left + M.Right);

   function Down (M : Edge_Pixels) return Pixel_Type is (M.Top + M.Bottom);

end Adi.Widget.Html_View.Layout_Boxes;
