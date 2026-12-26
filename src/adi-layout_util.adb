--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Generic_Array_Sort;
with Adi.Bidi;
with Adi.CSS_Calc;
with Adi.Grid_Placement;
with Adi.Heap_Arrays;

package body Adi.Layout_Util is

   --  Arrays as long as a container's children, held on the heap: a
   --  container may have more than the stack holds.
   type Flag_Array is array (Positive range <>) of Boolean;
   subtype Natural_Array is Adi.Grid_Placement.Natural_Array;

   package Heap_Flags is new Adi.Heap_Arrays (Boolean, Flag_Array, False);
   package Heap_Naturals is new Adi.Heap_Arrays (Natural, Natural_Array, 0);
   package Heap_Pixels is new Adi.Heap_Arrays (Pixel_Type, Pixel_Array, 0.0);
   package Heap_Flex_Lines is new Adi.Heap_Arrays
     (Flex_Line_Range, Flex_Line_Array, (others => <>));

   --  A flex line: items keep their order, so it is a contiguous run of
   --  them.
   type Placed_Line is record
      First, Last : Natural := 0;
      Cross_Size  : Pixel_Type := 0.0;
      Cross_Pos   : Pixel_Type := 0.0;
   end record;
   type Placed_Line_Array is array (Positive range <>) of Placed_Line;
   package Heap_Lines is new Adi.Heap_Arrays (Placed_Line, Placed_Line_Array, (others => <>));

   Active_DIP_Scale : Pixel_Type := 1.0;
   Active_UI_Scale : Pixel_Type := 1.0;
   Active_Text_Scale : Pixel_Type := 1.0;
   Active_Root_Font_Size : Pixel_Type := Default_Root_Font_Size_Px;
   Active_Viewport_Width  : Pixel_Type := 0.0;
   Active_Viewport_Height : Pixel_Type := 0.0;
   Px_Maps_To_Dip_Flag : Boolean := False;

   procedure Set_Active_DIP_Scale (Scale : Pixel_Type) is
   begin
      Active_DIP_Scale := Pixel_Type'Max (0.01, Scale);
   end Set_Active_DIP_Scale;

   function Get_Active_DIP_Scale return Pixel_Type is
   begin
      return Active_DIP_Scale;
   end Get_Active_DIP_Scale;

   procedure Set_Active_UI_Scale (Scale : Pixel_Type) is
   begin
      Active_UI_Scale := Pixel_Type'Max (0.01, Scale);
   end Set_Active_UI_Scale;

   function Get_Active_UI_Scale return Pixel_Type is
   begin
      return Active_UI_Scale;
   end Get_Active_UI_Scale;

   procedure Set_Active_Text_Scale (Scale : Pixel_Type) is
   begin
      Active_Text_Scale := Pixel_Type'Max (0.01, Scale);
   end Set_Active_Text_Scale;

   function Get_Active_Text_Scale return Pixel_Type is
   begin
      return Active_Text_Scale;
   end Get_Active_Text_Scale;

   procedure Set_Active_Root_Font_Size (Size : Pixel_Type) is
   begin
      Active_Root_Font_Size := Pixel_Type'Max (0.01, Size);
   end Set_Active_Root_Font_Size;

   function Get_Active_Root_Font_Size return Pixel_Type is
   begin
      return Active_Root_Font_Size;
   end Get_Active_Root_Font_Size;

   procedure Set_Active_Viewport_Size
     (Width  : Pixel_Type;
      Height : Pixel_Type) is
   begin
      Active_Viewport_Width := Pixel_Type'Max (0.0, Width);
      Active_Viewport_Height := Pixel_Type'Max (0.0, Height);
   end Set_Active_Viewport_Size;

   function Get_Active_Viewport_Width return Pixel_Type is
   begin
      return Active_Viewport_Width;
   end Get_Active_Viewport_Width;

   function Get_Active_Viewport_Height return Pixel_Type is
   begin
      return Active_Viewport_Height;
   end Get_Active_Viewport_Height;

   procedure Set_Px_Maps_To_Dip (Enabled : Boolean) is
   begin
      Px_Maps_To_Dip_Flag := Enabled;
   end Set_Px_Maps_To_Dip;

   function Get_Px_Maps_To_Dip return Boolean is
   begin
      return Px_Maps_To_Dip_Flag;
   end Get_Px_Maps_To_Dip;

   function Pixels_As_Length (P : Pixel_Type) return CSS_Styles.Length_Value is
      Divisor : constant Pixel_Type :=
        Pixel_Type'Max (0.0001, Active_DIP_Scale * Active_UI_Scale);
   begin
      return Dip (Float (P / Divisor));
   end Pixels_As_Length;

   -------------------------------------------------
   -- Length Conversion
   -------------------------------------------------

   function Length_To_Px (L : Length_Value;
                          Container_Size : Pixel_Type := 0.0;
                          Font_Size : Pixel_Type := Default_Root_Font_Size_Px;
                          Root_Font_Size : Pixel_Type := 0.0;
                          Viewport_Width : Pixel_Type := 0.0;
                          Viewport_Height : Pixel_Type := 0.0)
      return Pixel_Type
   is
      Root_Size : constant Pixel_Type :=
        (if Root_Font_Size > 0.0 then Root_Font_Size else Active_Root_Font_Size);
      Vw_Size : constant Pixel_Type :=
        (if Viewport_Width > 0.0 then Viewport_Width else Active_Viewport_Width);
      Vh_Size : constant Pixel_Type :=
        (if Viewport_Height > 0.0 then Viewport_Height else Active_Viewport_Height);
      --  The amount and what it is taken of are clamped, so the product
      --  stays finite before it is clamped in turn.
      Amount : constant Float := Clamp_Length (L.Amount);

      function Of_Size (Base : Pixel_Type) return Pixel_Type is
        (Clamp_Length (Pixel_Type (Amount) * Clamp_Length (Base)));

      function Percent_Of (Base : Pixel_Type) return Pixel_Type is
        (Clamp_Length (Pixel_Type (Amount / 100.0) * Clamp_Length (Base)));
   begin
      case L.Unit is
         when Px =>
            if Px_Maps_To_Dip_Flag then
               return Of_Size (Active_DIP_Scale * Active_UI_Scale);
            else
               return Pixel_Type (Amount);
            end if;
         when Pix =>
            --  One renderer pixel, whatever the scales are doing.
            return Pixel_Type (Amount);
         when Dip =>
            return Of_Size (Active_DIP_Scale * Active_UI_Scale);
         when Em =>
            return Of_Size (Font_Size);
         when Root_Em =>
            return Of_Size (Root_Size);
         when Pct =>
            return Percent_Of (Container_Size);
         when Vw =>
            return Percent_Of (Vw_Size);
         when Vh =>
            return Percent_Of (Vh_Size);
         when Vmin =>
            return Percent_Of (Pixel_Type'Min (Vw_Size, Vh_Size));
         when Vmax =>
            return Percent_Of (Pixel_Type'Max (Vw_Size, Vh_Size));
         when Calc =>
            declare
               function Part (P : Length_Value) return Float is
                 (Float (Length_To_Px (P, Container_Size, Font_Size, Root_Font_Size,
                                       Viewport_Width, Viewport_Height)));
            begin
               return Clamp_Length
                 (Pixel_Type (Adi.CSS_Calc.Evaluate (L, Part'Access)));
            end;
      end case;
   end Length_To_Px;

   function Font_Length_To_Px
     (L : CSS_Styles.Length_Value;
      Container_Size : Pixel_Type := 0.0;
      Font_Size : Pixel_Type := Default_Root_Font_Size_Px;
      Root_Font_Size : Pixel_Type := 0.0;
      Viewport_Width : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0)
      return Pixel_Type
   is
   begin
      return Pixel_Type'Max
        (0.0,
         Length_To_Px
           (L,
            Container_Size,
            Font_Size,
            Root_Font_Size,
            Viewport_Width,
            Viewport_Height)) * Active_Text_Scale;
   end Font_Length_To_Px;

   --  A length whose property takes none below zero: a calc() that
   --  comes out negative is zero (CSS Values 4, 10.12).
   function Non_Negative_Px (L : Length_Value) return Pixel_Type is
     (Pixel_Type'Max (0.0, Length_To_Px (L)));

   function Inset_To_Px (V : CSS_Styles.Inset_Value;
                          Container_Size : Pixel_Type := 0.0)
      return Pixel_Type
   is
   begin
      case V.Kind is
         when Fixed => return Length_To_Px (V.Length, Container_Size);
         when Auto  => return 0.0;
      end case;
   end Inset_To_Px;

   function Size_To_Px (S : Size_Value;
                        Container_Size : Pixel_Type := 0.0;
                        Font_Size : Pixel_Type := Default_Root_Font_Size_Px;
                        Root_Font_Size : Pixel_Type := 0.0;
                        Viewport_Width : Pixel_Type := 0.0;
                        Viewport_Height : Pixel_Type := 0.0)
      return Pixel_Type
   is
   begin
      case S.Kind is
         when Fixed =>
            return Pixel_Type'Max
              (0.0,
               Length_To_Px
                 (S.Size,
                  Container_Size,
                  Font_Size,
                  Root_Font_Size,
                  Viewport_Width,
                  Viewport_Height));
         when Auto | Min_Content | Max_Content | Fit_Content =>
            return 0.0;
      end case;
   end Size_To_Px;

   function Resolve_Border_Radius_Px
     (R : CSS_Styles.Border_Radius_Value;
      Container_Width  : Pixel_Type := 0.0;
      Container_Height : Pixel_Type := 0.0;
      Font_Size        : Pixel_Type := Default_Root_Font_Size_Px;
      Root_Font_Size   : Pixel_Type := 0.0;
      Viewport_Width   : Pixel_Type := 0.0;
      Viewport_Height  : Pixel_Type := 0.0)
      return CSS_Styles.Corner_Pixels
   is
      --  One radius per corner, so a percent resolves against Container_Width
      --  on both axes.
      pragma Unreferenced (Container_Height);
      function Cnv (L : CSS_Styles.Length_Value) return Float is
      begin
         return Float'Max (0.0, Float (Length_To_Px
           (L,
            Container_Width,
            Font_Size,
            Root_Font_Size,
            Viewport_Width,
            Viewport_Height)));
      end Cnv;
   begin
      case R.Kind is
         when Gap_Uniform =>
            declare
               V : constant Float := Cnv (R.All_Corners);
            begin
               return (V, V, V, V);
            end;
         when Per_Corner =>
            return (
               Top_Left     => Cnv (R.Corners (Top_Left)),
               Top_Right    => Cnv (R.Corners (Top_Right)),
               Bottom_Right => Cnv (R.Corners (Bottom_Right)),
               Bottom_Left  => Cnv (R.Corners (Bottom_Left)));
      end case;
   end Resolve_Border_Radius_Px;

   -------------------------------------------------
   -- CSS_Box to Pixels
   -------------------------------------------------

   function Box_To_Pixels (B : CSS_Box_Value) return Edge_Pixels is
   begin
      case B.Kind is
         when Gap_Uniform =>
            declare
               V : constant Pixel_Type := Non_Negative_Px (B.All_Sides);
            begin
               return (V, V, V, V);
            end;
         when Axis =>
            declare
               Vert : constant Pixel_Type := Non_Negative_Px (B.Vertical);
               Horiz : constant Pixel_Type := Non_Negative_Px (B.Horizontal);
            begin
               return (Top => Vert, Bottom => Vert,
                       Left => Horiz, Right => Horiz);
            end;
         when Per_Side =>
            return (Top    => Non_Negative_Px (B.Sides (Top)),
                    Right  => Non_Negative_Px (B.Sides (Right)),
                    Bottom => Non_Negative_Px (B.Sides (Bottom)),
                    Left   => Non_Negative_Px (B.Sides (Left)));
      end case;
   end Box_To_Pixels;

   function Border_To_Pixels (B : Border_Width_Value) return Edge_Pixels is
   begin
      case B.Kind is
         when Gap_Uniform =>
            declare
               V : constant Pixel_Type := Non_Negative_Px (B.All_Edges);
            begin
               return (V, V, V, V);
            end;
         when Per_Edge =>
            return (Top    => Non_Negative_Px (B.Edges (Top)),
                    Right  => Non_Negative_Px (B.Edges (Right)),
                    Bottom => Non_Negative_Px (B.Edges (Bottom)),
                    Left   => Non_Negative_Px (B.Edges (Left)));
      end case;
   end Border_To_Pixels;

   function Get_Padding_Px (Style : Resolved_Style) return Edge_Pixels is
   begin
      return Box_To_Pixels (Style.Padding);
   end Get_Padding_Px;

   --  Auto margins contribute 0 to measurement; block layout distributes the
   --  leftover after placement.
   function Margin_Side_Px (M : Margin_Value) return Pixel_Type is
     (if M.Kind = Fixed then Length_To_Px (M.Length) else 0.0);

   function Get_Margin_Px (Style : Resolved_Style) return Edge_Pixels is
      M : constant Margin_Sides := Style.Margin;
   begin
      return (Top    => Margin_Side_Px (M (Top)),
              Right  => Margin_Side_Px (M (Right)),
              Bottom => Margin_Side_Px (M (Bottom)),
              Left   => Margin_Side_Px (M (Left)));
   end Get_Margin_Px;

   function Get_Border_Width_Px (Style : Resolved_Style) return Edge_Pixels is
   begin
      return Border_To_Pixels (Style.Border_Width);
   end Get_Border_Width_Px;

   -------------------------------------------------
   -- Rectangle Operations
   -------------------------------------------------

   function Shrink (R : Rectangle; Edges : Edge_Pixels) return Rectangle is
   begin
      return (X => R.X + Edges.Left,
              Y => R.Y + Edges.Top,
              Width => Pixel_Type'Max (0.0, R.Width - Edges.Left - Edges.Right),
              Height => Pixel_Type'Max (0.0, R.Height - Edges.Top - Edges.Bottom));
   end Shrink;

   function Expand (R : Rectangle; Edges : Edge_Pixels) return Rectangle is
   begin
      return (X => R.X - Edges.Left,
              Y => R.Y - Edges.Top,
              Width => R.Width + Edges.Left + Edges.Right,
              Height => R.Height + Edges.Top + Edges.Bottom);
   end Expand;

   function Outer_Size (Content : Size_2D;
                        Style   : Resolved_Style) return Size_2D is
     (Outer_Size (Content, Get_Padding_Px (Style), Get_Border_Width_Px (Style)));

   function Outer_Size (Content         : Size_2D;
                        Padding, Border : Edge_Pixels) return Size_2D is
      Pad : Edge_Pixels renames Padding;
      Bdr : Edge_Pixels renames Border;
   begin
      return (Width  => Pixel_Type'Max (0.0, Content.Width)
                          + Pad.Left + Pad.Right + Bdr.Left + Bdr.Right,
              Height => Pixel_Type'Max (0.0, Content.Height)
                          + Pad.Top + Pad.Bottom + Bdr.Top + Bdr.Bottom);
   end Outer_Size;

   function Content_Box (Outer : Rectangle;
                         Style : Resolved_Style) return Rectangle is
     (Content_Box (Outer, Get_Padding_Px (Style), Get_Border_Width_Px (Style)));

   function Content_Box (Outer           : Rectangle;
                         Padding, Border : Edge_Pixels) return Rectangle is
      Total   : constant Edge_Pixels := (
         Top    => Padding.Top + Border.Top,
         Right  => Padding.Right + Border.Right,
         Bottom => Padding.Bottom + Border.Bottom,
         Left   => Padding.Left + Border.Left);
   begin
      return Shrink (Outer, Total);
   end Content_Box;

   function Padding_Box (Outer : Rectangle;
                         Style : Resolved_Style) return Rectangle is
   begin
      return Shrink (Outer, Get_Padding_Px (Style));
   end Padding_Box;

   -------------------------------------------------
   -- Alignment
   -------------------------------------------------

   function Align_In (Container : Rectangle;
                      Item_Size : Size_2D;
                      H : H_Alignment := H_Left;
                      V : V_Alignment := V_Top) return Rectangle is
      Result_X, Result_Y : Pixel_Type;
      Result_W, Result_H : Pixel_Type;
   begin
      case H is
         when H_Left =>
            Result_X := Container.X;
            Result_W := Item_Size.Width;
         when H_Center =>
            Result_X := Container.X + (Container.Width - Item_Size.Width) / 2.0;
            Result_W := Item_Size.Width;
         when H_Right =>
            Result_X := Container.X + Container.Width - Item_Size.Width;
            Result_W := Item_Size.Width;
         when H_Stretch =>
            Result_X := Container.X;
            Result_W := Container.Width;
      end case;

      case V is
         when V_Top =>
            Result_Y := Container.Y;
            Result_H := Item_Size.Height;
         when V_Middle =>
            Result_Y := Container.Y + (Container.Height - Item_Size.Height) / 2.0;
            Result_H := Item_Size.Height;
         when V_Bottom =>
            Result_Y := Container.Y + Container.Height - Item_Size.Height;
            Result_H := Item_Size.Height;
         when V_Stretch =>
            Result_Y := Container.Y;
            Result_H := Container.Height;
      end case;

      return (Result_X, Result_Y, Result_W, Result_H);
   end Align_In;

   function Clamp_And_Center
     (Container : Rectangle;
      Preferred : Size_2D;
      Min_Size  : Size_2D;
      Max_Size  : Size_2D) return Rectangle
   is
      Min_W : constant Pixel_Type := Pixel_Type'Max (0.0, Min_Size.Width);
      Min_H : constant Pixel_Type := Pixel_Type'Max (0.0, Min_Size.Height);
      Max_W : Pixel_Type := Pixel_Type'Max (0.0, Max_Size.Width);
      Max_H : Pixel_Type := Pixel_Type'Max (0.0, Max_Size.Height);
      Final_W : Pixel_Type;
      Final_H : Pixel_Type;
   begin
      if Max_W < Min_W then
         Max_W := Min_W;
      end if;
      if Max_H < Min_H then
         Max_H := Min_H;
      end if;

      Final_W := Pixel_Type'Max (Min_W, Pixel_Type'Min (Max_W, Preferred.Width));
      Final_H := Pixel_Type'Max (Min_H, Pixel_Type'Min (Max_H, Preferred.Height));

      return
        (X      => Container.X + (Container.Width - Final_W) / 2.0,
         Y      => Container.Y + (Container.Height - Final_H) / 2.0,
         Width  => Final_W,
         Height => Final_H);
   end Clamp_And_Center;

   function Align_H_From_CSS
     (Align     : Text_Align_Value;
      Direction : Direction_Value := Dir_LTR) return H_Alignment is
   begin
      case Adi.Bidi.Physical_Align (Align, Direction) is
         when Text_Left              => return H_Left;
         when Text_Center            => return H_Center;
         when Text_Right             => return H_Right;
         when Text_Justify           => return H_Stretch;
         when Text_Start | Text_End  => return H_Left;
      end case;
   end Align_H_From_CSS;

   function Align_V_From_CSS (Align : Vertical_Align_Value) return V_Alignment is
   begin
      case Align is
         when VA_Top | VA_Text_Top       => return V_Top;
         when VA_Middle                  => return V_Middle;
         when VA_Bottom | VA_Text_Bottom => return V_Bottom;
         when VA_Baseline | VA_Sub | VA_Super => return V_Top;  --  No baseline metric available; treated as V_Top.
      end case;
   end Align_V_From_CSS;

   -------------------------------------------------
   -- Icon + Text Layout
   -------------------------------------------------

   function Layout_Icon_Text (
      Container    : Rectangle;
      Icon_Size    : Size_2D;
      Has_Icon     : Boolean;
      Has_Text     : Boolean;
      Position     : Icon_Position := Icon_Left;
      Gap          : Pixel_Type := 8.0;
      Icon_V_Align : V_Alignment := V_Middle) return Icon_Text_Rects is

      Result : Icon_Text_Rects;
      Actual_Gap : Pixel_Type;
   begin
      Result.Has_Icon := Has_Icon;
      Result.Has_Text := Has_Text and Position /= Icon_Only;

      if not Has_Icon or not Has_Text or Position = Icon_Only then
         Actual_Gap := 0.0;
      else
         Actual_Gap := Gap;
      end if;

      if not Has_Icon then
         Result.Text_Rect := Container;
         Result.Icon_Rect := (0.0, 0.0, 0.0, 0.0);
         return Result;
      end if;

      if Position = Icon_Only or not Has_Text then
         Result.Icon_Rect := Align_In (Container, Icon_Size, H_Center, V_Middle);
         Result.Text_Rect := (0.0, 0.0, 0.0, 0.0);
         Result.Has_Text := False;
         return Result;
      end if;

      case Position is
         when Icon_Left =>
            Result.Icon_Rect := Align_In (
               (Container.X, Container.Y, Icon_Size.Width, Container.Height),
               Icon_Size, H_Left, Icon_V_Align);
            Result.Text_Rect := (
               X => Container.X + Icon_Size.Width + Actual_Gap,
               Y => Container.Y,
               Width => Container.Width - Icon_Size.Width - Actual_Gap,
               Height => Container.Height);

         when Icon_Right =>
            Result.Text_Rect := (
               X => Container.X,
               Y => Container.Y,
               Width => Container.Width - Icon_Size.Width - Actual_Gap,
               Height => Container.Height);
            Result.Icon_Rect := Align_In (
               (Container.X + Container.Width - Icon_Size.Width, Container.Y,
                Icon_Size.Width, Container.Height),
               Icon_Size, H_Right, Icon_V_Align);

         when Icon_Top =>
            Result.Icon_Rect := Align_In (
               (Container.X, Container.Y, Container.Width, Icon_Size.Height),
               Icon_Size, H_Center, V_Top);
            Result.Text_Rect := (
               X => Container.X,
               Y => Container.Y + Icon_Size.Height + Actual_Gap,
               Width => Container.Width,
               Height => Container.Height - Icon_Size.Height - Actual_Gap);

         when Icon_Bottom =>
            Result.Text_Rect := (
               X => Container.X,
               Y => Container.Y,
               Width => Container.Width,
               Height => Container.Height - Icon_Size.Height - Actual_Gap);
            Result.Icon_Rect := Align_In (
               (Container.X, Container.Y + Container.Height - Icon_Size.Height,
                Container.Width, Icon_Size.Height),
               Icon_Size, H_Center, V_Bottom);

         when Icon_Only =>
            null;  -- Handled above
      end case;

      return Result;
   end Layout_Icon_Text;

   -------------------------------------------------
   -- Stack Layout
   -------------------------------------------------

   function Stack_Position (
      Container   : Rectangle;
      Item_Index  : Natural;
      Item_Count  : Positive;
      Item_Size   : Size_2D;
      Direction   : Stack_Direction;
      Gap         : Pixel_Type := 0.0;
      Main_Align  : H_Alignment := H_Left;
      Cross_Align : V_Alignment := V_Top) return Rectangle is

      Total      : constant Size_2D := Stack_Total_Size (Item_Count, Item_Size, Direction, Gap);
      Start_X    : Pixel_Type;
      Start_Y    : Pixel_Type;
      Item_X     : Pixel_Type;
      Item_Y     : Pixel_Type;
   begin
      case Direction is
         when Dir_Horizontal =>
            case Main_Align is
               when H_Left | H_Stretch => Start_X := Container.X;
               when H_Center => Start_X := Container.X + (Container.Width - Total.Width) / 2.0;
               when H_Right => Start_X := Container.X + Container.Width - Total.Width;
            end case;
            Item_X := Start_X + Pixel_Type (Item_Index) * (Item_Size.Width + Gap);

            case Cross_Align is
               when V_Top | V_Stretch => Item_Y := Container.Y;
               when V_Middle => Item_Y := Container.Y + (Container.Height - Item_Size.Height) / 2.0;
               when V_Bottom => Item_Y := Container.Y + Container.Height - Item_Size.Height;
            end case;

         when Dir_Vertical =>
            case Cross_Align is
               when V_Top | V_Stretch => Start_Y := Container.Y;
               when V_Middle => Start_Y := Container.Y + (Container.Height - Total.Height) / 2.0;
               when V_Bottom => Start_Y := Container.Y + Container.Height - Total.Height;
            end case;
            Item_Y := Start_Y + Pixel_Type (Item_Index) * (Item_Size.Height + Gap);

            case Main_Align is
               when H_Left | H_Stretch => Item_X := Container.X;
               when H_Center => Item_X := Container.X + (Container.Width - Item_Size.Width) / 2.0;
               when H_Right => Item_X := Container.X + Container.Width - Item_Size.Width;
            end case;
      end case;

      return (Item_X, Item_Y, Item_Size.Width, Item_Size.Height);
   end Stack_Position;

   function Stack_Total_Size (
      Item_Count : Positive;
      Item_Size  : Size_2D;
      Direction  : Stack_Direction;
      Gap        : Pixel_Type := 0.0) return Size_2D is

      Total_Gap : constant Pixel_Type := Gap * Pixel_Type (Item_Count - 1);
   begin
      case Direction is
         when Dir_Horizontal =>
            return (Width => Item_Size.Width * Pixel_Type (Item_Count) + Total_Gap,
                    Height => Item_Size.Height);
         when Dir_Vertical =>
            return (Width => Item_Size.Width,
                    Height => Item_Size.Height * Pixel_Type (Item_Count) + Total_Gap);
      end case;
   end Stack_Total_Size;

   -------------------------------------------------
   -- Flex Distribution
   -------------------------------------------------

   function Distribute_Flex (
      Available : Pixel_Type;
      Items     : Flex_Item_Array;
      Gap       : Pixel_Type := 0.0) return Pixel_Array is

      Total_Gaps  : constant Pixel_Type := Gap * Pixel_Type (Items'Length - 1);
      Space       : constant Pixel_Type := Available - Total_Gaps;
      Total_Grow  : Float := 0.0;
      Total_Min   : Pixel_Type := 0.0;
   begin
      --  Built where it is returned, off the stack.
      return Result : Pixel_Array (Items'Range) do
      for I in Items'Range loop
         Total_Grow := Total_Grow + Clamp_Length (Items (I).Flex_Grow);
         Total_Min := Total_Min + Items (I).Min_Size;
      end loop;

      if Total_Grow > 0.0 then
         declare
            Remaining : constant Pixel_Type := Space - Total_Min;
         begin
            for I in Items'Range loop
               if Clamp_Length (Items (I).Flex_Grow) > 0.0 then
                  declare
                     Extra : constant Pixel_Type := Pixel_Type (
                        Float (Remaining) * Clamp_Length (Items (I).Flex_Grow) / Total_Grow);
                  begin
                     Result (I) := Items (I).Min_Size + Extra;
                  end;
               else
                  Result (I) := Items (I).Min_Size;
               end if;
            end loop;
         end;
      else
         for I in Items'Range loop
            Result (I) := Items (I).Min_Size;
         end loop;
      end if;
      end return;
   end Distribute_Flex;


-------------------------------------------------
   -- Gap Extraction
   -------------------------------------------------

   function Get_Row_Gap(G : Gap_Value) return Pixel_Type is
   begin
      case G.Kind is
         when Gap_Uniform =>
            return Non_Negative_Px (G.All_Gap);
         when Gap_Separate =>
            return Non_Negative_Px (G.Row_Gap);
      end case;
   end Get_Row_Gap;

   function Get_Column_Gap(G : Gap_Value) return Pixel_Type is
   begin
      case G.Kind is
         when Gap_Uniform =>
            return Non_Negative_Px (G.All_Gap);
         when Gap_Separate =>
            return Non_Negative_Px (G.Column_Gap);
      end case;
   end Get_Column_Gap;

   function Is_Row_Direction(Dir : Flex_Direction_Value) return Boolean is
   begin
      return Dir = Row or Dir = Row_Reverse;
   end Is_Row_Direction;

   function Is_Reversed(Dir : Flex_Direction_Value) return Boolean is
   begin
      return Dir = Row_Reverse or Dir = Column_Reverse;
   end Is_Reversed;

   function Get_Main_Gap(G : Gap_Value; Dir : Flex_Direction_Value) return Pixel_Type is
   begin
      if Is_Row_Direction(Dir) then
         return Get_Column_Gap(G);  -- Column gap is between items in a row
      else
         return Get_Row_Gap(G);     -- Row gap is between items in a column
      end if;
   end Get_Main_Gap;

   function Get_Cross_Gap(G : Gap_Value; Dir : Flex_Direction_Value) return Pixel_Type is
   begin
      if Is_Row_Direction(Dir) then
         return Get_Row_Gap(G);     -- Row gap is between lines
      else
         return Get_Column_Gap(G);  -- Column gap is between lines
      end if;
   end Get_Cross_Gap;

   function Get_Main_Size(S : Size_2D; Dir : Flex_Direction_Value) return Pixel_Type is
   begin
      if Is_Row_Direction(Dir) then
         return S.Width;
      else
         return S.Height;
      end if;
   end Get_Main_Size;

   function Get_Cross_Size(S : Size_2D; Dir : Flex_Direction_Value) return Pixel_Type is
   begin
      if Is_Row_Direction(Dir) then
         return S.Height;
      else
         return S.Width;
      end if;
   end Get_Cross_Size;

   function Make_Size(Main, Cross : Pixel_Type; Dir : Flex_Direction_Value) return Size_2D is
   begin
      if Is_Row_Direction(Dir) then
         return (Width => Main, Height => Cross);
      else
         return (Width => Cross, Height => Main);
      end if;
   end Make_Size;

   function Main_Axis_Overflow
     (Style     : Resolved_Style;
      Direction : Flex_Direction_Value) return Overflow_Value is
   begin
      if Is_Row_Direction (Direction) then
         return Style.Overflow_X;
      else
         return Style.Overflow_Y;
      end if;
   end Main_Axis_Overflow;

   function Automatic_Minimum
     (Minimum_Declared : Boolean;
      Declared_Size    : Pixel_Type;
      Overflow         : Overflow_Value;
      Demand           : Pixel_Type;
      Content_Min      : Pixel_Type) return Pixel_Type
   is
   begin
      --  `min-width: 0` is a definite demand for nothing, and is how CSS
      --  lets an item shrink past its own content; taking the larger of
      --  the two would make it a no-op.
      if Minimum_Declared then
         return Demand;
      end if;

      --  `hidden` counts alongside `scroll` and `auto`: CSS Overflow 3
      --  classes all three as scrollable overflow, and CSS Grid 2 zeroes
      --  the automatic minimum for a scroll container. `clip` is none.
      return Pixel_Type'Min
        ((if Is_Scroll_Container (Overflow) then 0.0 else Content_Min),
         Declared_Size);
   end Automatic_Minimum;

   function Axis_Minimum
     (Minimum     : Size_Value;
      Declared    : Size_Value;
      Overflow    : Overflow_Value;
      Demand      : Pixel_Type;
      Content_Min : Pixel_Type;
      Container   : Pixel_Type := 0.0) return Pixel_Type
   is
   begin
      return Automatic_Minimum
        (Minimum_Declared => Minimum.Kind = Fixed,
         Declared_Size    =>
           (if Declared.Kind = Fixed
              and then (not Adi.CSS_Calc.Has_Percent (Declared.Size) or else Container > 0.0)
            then Size_To_Px (Declared, Container)
            else Pixel_Type'Last),
         Overflow         => Overflow,
         Demand           => Demand,
         Content_Min      => Content_Min);
   end Axis_Minimum;

   function Make_Flex_Child_Info
     (Style     : Resolved_Style;
      Direction : Flex_Direction_Value;
      Sizes     : Flex_Item_Sizes) return Flex_Child_Info
   is
      Is_Row : constant Boolean := Is_Row_Direction (Direction);
      Min_Declared : constant Boolean :=
        (if Is_Row then Style.Min_Width.Kind else Style.Min_Height.Kind) = Fixed;
      Info   : Flex_Child_Info;
   begin
      Info.Flex_Grow   := Clamp_Length (Float (Style.Flex_Grow));
      Info.Flex_Shrink := Clamp_Length (Float (Style.Flex_Shrink));
      Info.Flex_Basis  := Sizes.Base;
      --  Auto and content both derive the basis from the item, so only a
      --  declared one is definite.
      Info.Basis_Is_Definite := Style.Flex_Basis.Kind = Fixed;
      Info.Align_Self := Style.Align_Self;
      Info.Inline_Direction := Style.Direction;

      Info.Max_Main  := Get_Main_Size (Sizes.Max, Direction);
      Info.Max_Cross := Get_Cross_Size (Sizes.Max, Direction);
      if Sizes.Max_Caps and then not Min_Declared then
         Info.Cap_Main := Info.Max_Main;
      end if;

      Info.Min_Cross := Get_Cross_Size (Max (Sizes.Demand, Sizes.Least), Direction);
      --  Main axis only. See docs/layout_minimums.md. The maximum caps it
      --  as a declared size does (CSS Flexbox 4.5).
      Info.Min_Main := Pixel_Type'Max
        (Get_Main_Size (Sizes.Least, Direction),
         Automatic_Minimum
           (Minimum_Declared => Min_Declared,
            Declared_Size    => Pixel_Type'Min
              (Get_Main_Size (Sizes.Declared, Direction), Info.Cap_Main),
            Overflow         => Main_Axis_Overflow (Style, Direction),
            Demand           => Get_Main_Size (Sizes.Demand, Direction),
            Content_Min      => Get_Main_Size (Sizes.Content_Min, Direction)));

      --  An item that cannot shrink is laid out at its flex base, so that
      --  base is its floor, capped by the maximum. Not the preferred
      --  size: flex-basis: 0 is a definite demand for nothing. What
      --  min-width demands is left alone -- a minimum wins over a
      --  maximum, CSS 2.1 10.4. The overflow that matters is the item's
      --  own: one that scrolls needs room for none of its content.
      if not Is_Scroll_Container (Main_Axis_Overflow (Style, Direction))
        and then Float (Style.Flex_Shrink) = 0.0
      then
         Info.Min_Main := Pixel_Type'Max
           (Info.Min_Main, Pixel_Type'Min (Info.Flex_Basis, Info.Max_Main));
      end if;

      Info.Content_Main  := Get_Main_Size (Sizes.Preferred, Direction);
      Info.Content_Cross := Get_Cross_Size (Sizes.Preferred, Direction);

      --  Stretch replaces only a cross size the item left to the layout.
      Info.Cross_Is_Definite :=
        (if Is_Row then Style.Height.Kind else Style.Width.Kind) = Fixed;

      Info.Margin := Sizes.Margin;
      Info.Main_Insets := Get_Main_Size (Sizes.Least, Direction);
      Info.Auto_Margin :=
        (Top    => (if Style.Margin (Top).Kind = Auto then 1.0 else 0.0),
         Right  => (if Style.Margin (Right).Kind = Auto then 1.0 else 0.0),
         Bottom => (if Style.Margin (Bottom).Kind = Auto then 1.0 else 0.0),
         Left   => (if Style.Margin (Left).Kind = Auto then 1.0 else 0.0));
      return Info;
   end Make_Flex_Child_Info;

   function Make_Flex_Context
     (Style     : Resolved_Style;
      Container : Rectangle) return Flex_Layout_Context is
     ((Container       => Container,
       Direction       => Style.Flex_Direction,
       Wrap            => Style.Flex_Wrap,
       Justify_Content =>
         (if Style.Justify_Content in Flex_Justify then Style.Justify_Content
          elsif Style.Justify_Content in Normal | Stretch then Flex_Start
          elsif Is_Row_Direction (Style.Flex_Direction)
          then Sided (Style.Justify_Content,
                      Left_First => (Style.Direction = Dir_LTR)
                                      /= Is_Reversed (Style.Flex_Direction))
          elsif Is_Reversed (Style.Flex_Direction) then Flex_End
          else Flex_Start),
       Align_Items     =>
         (if Style.Align_Items in Flex_Align then Style.Align_Items else Stretch),
       Align_Content   =>
         (if Style.Align_Content in Flex_Lines then Style.Align_Content else Stretch),
       Main_Gap        => Get_Main_Gap (Style.Gap, Style.Flex_Direction),
       Cross_Gap       => Get_Cross_Gap (Style.Gap, Style.Flex_Direction),
       Inline_Direction => Style.Direction));

   -------------------------------------------------
   -- Flex Layout Algorithm
   -------------------------------------------------

   function Used_Align_Self
     (Self : Align_Self_Value; Items : Align_Items_Value; Swapped : Boolean)
      return Align_Self_Value
   is
      Own : constant Align_Self_Value :=
        (if Self /= Auto then Self
         else (case Items is
                  when Normal     => Normal,
                  when Self_Start => Self_Start,
                  when Self_End   => Self_End,
                  when Flex_Start => Flex_Start,
                  when Flex_End   => Flex_End,
                  when Center     => Center,
                  when Baseline   => Baseline,
                  when Stretch    => Stretch));
   begin
      return
        (case Own is
            when Self_Start => (if Swapped then Flex_End else Flex_Start),
            when Self_End   => (if Swapped then Flex_Start else Flex_End),
            when others     => Own);
   end Used_Align_Self;

   function Used_Justify_Self
     (Self, Items : Justify_Value; Own, Outer : Direction_Value) return Align_Self_Value
   is
      function Side (At_Start : Boolean) return Align_Self_Value is
        (if At_Start then Flex_Start else Flex_End);
   begin
      return
        (case (if Self = Justify_Auto then Items else Self) is
            when Justify_Auto | Justify_Normal | Justify_Legacy => Normal,
            when Justify_Stretch                                => Stretch,
            when Justify_Center | Justify_Legacy_Center         => Center,
            when Justify_Start | Justify_Baseline               => Flex_Start,
            when Justify_End | Justify_Last_Baseline            => Flex_End,
            when Justify_Self_Start                             => Side (Own = Outer),
            when Justify_Self_End                               => Side (Own /= Outer),
            when Justify_Left | Justify_Legacy_Left             => Side (Outer = Dir_LTR),
            when Justify_Right | Justify_Legacy_Right           => Side (Outer = Dir_RTL));
   end Used_Justify_Self;

   procedure Distribute
     (How            : Justify_Content_Value;
      Free           : Pixel_Type;
      Count          : Natural;
      Start, Between : out Pixel_Type)
   is
      Share : constant Pixel_Type := Pixel_Type'Max (0.0, Free);
   begin
      Between :=
        (case How is
            when Space_Between => Share / Pixel_Type (Integer'Max (1, Count - 1)),
            when Space_Around  => Share / Pixel_Type (Integer'Max (1, Count)),
            when Space_Evenly  => Share / Pixel_Type (Count + 1),
            when others        => 0.0);
      Start :=
        (case How is
            when Flex_End     => Free,
            when Center       => Free / 2.0,
            when Space_Around => Between / 2.0,
            when Space_Evenly => Between,
            when others       => 0.0);
   end Distribute;

   procedure Form_Flex_Lines
     (Container_Main : Pixel_Type;
      Main_Gap       : Pixel_Type;
      Direction      : Flex_Direction_Value;
      Wrap           : Flex_Wrap_Value;
      Children       : Flex_Child_Info_Array;
      Lines          : out Flex_Line_Array;
      Count          : out Natural)
   is
      function Main_Before (M : Edge_Pixels) return Pixel_Type is
        (if Is_Row_Direction (Direction) then M.Left else M.Top);
      function Main_After (M : Edge_Pixels) return Pixel_Type is
        (if Is_Row_Direction (Direction) then M.Right else M.Bottom);

      Line_First : Natural := Children'First;
      Used       : Pixel_Type := 0.0;
      On_Line    : Natural := 0;
   begin
      Count := 0;
      if Children'Length = 0 then
         return;
      end if;

      if Wrap = No_Wrap or else Container_Main <= 0.0 then
         Count := 1;
         Lines (Lines'First) := (Children'First, Children'Last);
         return;
      end if;

      for I in Children'Range loop
         declare
            Outer : constant Pixel_Type :=
              Hypothetical_Main_Size (Children (I))
              + Main_Before (Children (I).Margin)
              + Main_After (Children (I).Margin);
         begin
            if On_Line > 0
              and then Used + Main_Gap + Outer > Container_Main + 0.01
            then
               Count := Count + 1;
               Lines (Lines'First + Count - 1) := (Line_First, I - 1);
               Line_First := I;
               Used := Outer;
               On_Line := 1;
            else
               Used := (if On_Line = 0 then Outer else Used + Main_Gap + Outer);
               On_Line := On_Line + 1;
            end if;
         end;
      end loop;

      Count := Count + 1;
      Lines (Lines'First + Count - 1) := (Line_First, Children'Last);
   end Form_Flex_Lines;

   function Flex_Base_Size (Child : Flex_Child_Info) return Pixel_Type is
      --  A non-zero basis speaks for itself; the flag is only needed to
      --  tell a declared zero from an absent one, which is the one case
      --  a pixel value cannot express.
      (if Child.Basis_Is_Definite or else Child.Flex_Basis /= 0.0
       then Child.Flex_Basis
       else Child.Content_Main);

   function Clamp_Main
     (Child : Flex_Child_Info; Main : Pixel_Type) return Pixel_Type is
      (Pixel_Type'Max (Child.Min_Main, Pixel_Type'Min (Child.Max_Main, Main)));

   function Hypothetical_Main_Size (Child : Flex_Child_Info) return Pixel_Type
   is (Clamp_Main (Child, Flex_Base_Size (Child)));

   procedure Distribute_Main_Sizes
     (Container_Main : Pixel_Type;
      Main_Gap       : Pixel_Type;
      Direction      : Flex_Direction_Value;
      Children       : in out Flex_Child_Info_Array)
   is
      Num_Children       : constant Natural := Children'Length;
      Total_Gaps         : Pixel_Type := 0.0;
      Total_Main_Margins : Pixel_Type := 0.0;
      Available_Space    : Pixel_Type;

      function Main_Before (M : Edge_Pixels) return Pixel_Type is
        (if Is_Row_Direction (Direction) then M.Left else M.Top);
      function Main_After (M : Edge_Pixels) return Pixel_Type is
        (if Is_Row_Direction (Direction) then M.Right else M.Bottom);
   begin
         if Num_Children = 0 then
            return;
         end if;

         if Num_Children > 1 then
            Total_Gaps := Main_Gap * Pixel_Type (Num_Children - 1);
         end if;

      --  Step 1: Calculate flex basis and totals
      --
      --  The base size, not the clamped one. A minimum bounds where an
      --  item may end up; it is not part of where the item starts from.
      --  Starting from the clamp hands the item the difference and then
      --  still pays it a full share on top, so two items with the same
      --  basis and the same grow factor come out unequal whenever one
      --  of them has the larger minimum.
      --  CSS Flexbox 9.7 step 4c: the target main size is the flex base
      --  size plus a fraction of the free space.
      for I in Children'Range loop
         declare
            Child : Flex_Child_Info renames Children(I);
            Basis : constant Pixel_Type := Flex_Base_Size (Child);
         begin
            Child.Computed_Main := Basis;
            Total_Main_Margins :=
              Total_Main_Margins + Main_Before (Child.Margin) + Main_After (Child.Margin);
         end;
      end loop;

      --  Step 2: Calculate free space
      Available_Space := Container_Main - Total_Gaps - Total_Main_Margins;

      --  Step 3: Distribute free space (grow or shrink)
      --
      --  An item that hits its own minimum or maximum stops absorbing,
      --  and what it could not take has to go to the items that still
      --  have room. Distributing once and clamping drops that remainder:
      --  a row of four where two are already at their minimum kept the
      --  share meant for those two, so the line overflowed by exactly
      --  that much even though the others could have shrunk further.
      --
      --  So: freeze the items that violate a limit, re-measure the space
      --  left, and share it among the rest -- repeating, because freezing
      --  one item changes every other item's share. Bounded by the
      --  child count, since each pass freezes at least one item.
      --  CSS Flexbox 9.7 "Resolving Flexible Lengths".
      declare
         Frozen_H : Heap_Flags.Holder (Children'First, Children'Last);
         Frozen   : Flag_Array renames Frozen_H.Data.all;

         --  Each item's flex base size, kept aside because every target
         --  is reckoned from it. Computed_Main drifts as the passes go,
         --  and a share taken from the drift is a share of a share. Set
         --  first thing below.
         Base_H : Heap_Pixels.Holder (Children'First, Children'Last);
         Base   : Pixel_Array renames Base_H.Data.all;

         --  What item I shrinks in proportion to: its factor scaled by
         --  its inner base size. CSS Flexbox 9.7 step 4c.
         function Shrink_Weight (I : Positive) return Float is
           (Children (I).Flex_Shrink
            * Float (Pixel_Type'Max (0.0, Base (I) - Children (I).Main_Insets)));

         function Any_Unfrozen return Boolean is
           (for some F of Frozen => not F);

         --  Which factor the line is about to use, decided once from the
         --  sizes the items ask for -- not from the bases behind them.
         --  An item capped well under its basis asks for the cap, and a
         --  line measured from the basis reads an overflow that is not
         --  there, then shrinks a sibling to answer it.
         --  CSS Flexbox 9.7 step 1.
         Sum_Asked : Pixel_Type := 0.0;
         Use_Grow  : Boolean;

         --  The space the line has to place once the items that cannot
         --  flex are settled. Factors summing under one are a fraction
         --  of this, so it is read once and does not follow the loop.
         --  CSS Flexbox 9.7 step 3.
         Initial_Free : Pixel_Type := 0.0;
      begin
         for I in Children'Range loop
            Base (I) := Flex_Base_Size (Children (I));
         end loop;
         for I in Children'Range loop
            Sum_Asked := Sum_Asked + Hypothetical_Main_Size (Children (I));
         end loop;
         Use_Grow := Sum_Asked < Available_Space;

         --  An item with no factor on the axis in use never gets a share,
         --  and neither does one whose own limits already overrule its
         --  base. Both are settled here, before the free space is taken,
         --  so that what they occupy counts as spent: a floor the free
         --  space cannot see is a floor the growing items overrun, and a
         --  cap it cannot see is room they never claim.
         --  CSS Flexbox 9.7 step 2.

         for I in Children'Range loop
            declare
               Child : Flex_Child_Info renames Children (I);
               Base  : constant Pixel_Type := Child.Computed_Main;
               Hypo  : constant Pixel_Type := Clamp_Main (Child, Base);

               Unflexing : constant Boolean :=
                 (if Use_Grow then Child.Flex_Grow <= 0.0
                  else Child.Flex_Shrink <= 0.0);

               --  Growing cannot start above the cap, shrinking cannot
               --  start below the floor: either way the item is already
               --  where it is going to end up.
               Overruled : constant Boolean :=
                 (if Use_Grow then Base > Hypo else Base < Hypo);
            begin
               if Unflexing or else Overruled then
                  Child.Computed_Main := Hypo;
                  Frozen (I) := True;
               end if;
            end;
         end loop;

         for I in Children'Range loop
            Initial_Free := Initial_Free + Children (I).Computed_Main;
         end loop;
         Initial_Free := Available_Space - Initial_Free;

         for Pass in 1 .. Num_Children loop
            exit when not Any_Unfrozen;

            declare
               --  What the line has still to place: the frozen items at
               --  the size they were settled at, the rest at their bases.
               --  Reading the unfrozen ones back at their current size
               --  would count the share the pass before handed them.
               --  CSS Flexbox 9.7 step 4b.
               Used    : Pixel_Type := 0.0;
               Weights : Float := 0.0;
               Remain  : Pixel_Type;

               --  The factors themselves, which is what decides whether
               --  the line is fully spoken for. Distinct from Weights,
               --  which scales a shrink factor by the item's inner base.
               Factors : Float := 0.0;

               --  What the limits took back across the whole line. Which
               --  way it leans decides who is settled here and who flexes
               --  on, so it is totalled before anyone is frozen.
               --  CSS Flexbox 9.7 step 4d.
               Violation : Pixel_Type := 0.0;
               Hit_Floor_H : Heap_Flags.Holder (Children'First, Children'Last);
               Hit_Cap_H   : Heap_Flags.Holder (Children'First, Children'Last);
               Hit_Floor   : Flag_Array renames Hit_Floor_H.Data.all;
               Hit_Cap     : Flag_Array renames Hit_Cap_H.Data.all;
            begin
               for I in Children'Range loop
                  Used := Used + (if Frozen (I)
                                  then Children (I).Computed_Main
                                  else Base (I));
               end loop;
               Remain := Available_Space - Used;

               for I in Children'Range loop
                  if not Frozen (I) then
                     declare
                        Child : Flex_Child_Info renames Children (I);
                     begin
                        if Use_Grow then
                           Weights := Weights + Child.Flex_Grow;
                           Factors := Factors + Child.Flex_Grow;
                        else
                           Weights := Weights + Shrink_Weight (I);
                           Factors := Factors + Child.Flex_Shrink;
                        end if;
                     end;
                  end if;
               end loop;

               exit when Weights <= 0.0;

               --  Factors that do not reach one between them claim only
               --  that fraction of the space the line started with, and
               --  the remainder stays unplaced. Without this a lone item
               --  at flex-grow: 0.5 takes a full share, since its share
               --  of the only factor on the line is all of it.
               --  CSS Flexbox 9.7 step 4b.
               if Factors < 1.0 then
                  declare
                     Fraction : constant Pixel_Type :=
                       Initial_Free * Pixel_Type (Factors);
                  begin
                     --  Only where it still points the way the line is
                     --  going: a pass that has turned around would other-
                     --  wise be handed space measured against the turn.
                     if (Fraction >= 0.0) = (Remain >= 0.0)
                       and then abs Fraction < abs Remain
                     then
                        Remain := Fraction;
                     end if;
                  end;
               end if;

               --  Step 4c. Each target is the item's own base plus its
               --  fraction of what is left, so freezing a sibling never
               --  claws back what an earlier pass had already handed out.
               for I in Children'Range loop
                  if not Frozen (I) then
                     declare
                        Child : Flex_Child_Info renames Children (I);
                        Share : constant Float :=
                          (if Use_Grow
                           then Child.Flex_Grow / Weights
                           else Shrink_Weight (I) / Weights);
                     begin
                        Child.Computed_Main :=
                          Base (I) + Pixel_Type (Float (Remain) * Share);
                     end;
                  end if;
               end loop;

               --  Step 4d. Hold each target to its own limits, and keep
               --  the running total of what that moved.
               for I in Children'Range loop
                  if not Frozen (I) then
                     declare
                        Child  : Flex_Child_Info renames Children (I);
                        Target : constant Pixel_Type := Child.Computed_Main;
                        Held   : constant Pixel_Type :=
                          Clamp_Main (Child, Target);
                     begin
                        Child.Computed_Main := Held;
                        Violation := Violation + (Held - Target);

                        if Held > Target then
                           Hit_Floor (I) := True;
                        elsif Held < Target then
                           Hit_Cap (I) := True;
                        end if;
                     end;
                  end if;
               end loop;

               --  Step 4e. Where the floors took back more than the caps
               --  gave up, only the floors are settled and the capped
               --  items flex on -- with less to go round they may come to
               --  rest below their own cap, which is where they belong. A
               --  cap is a ceiling, not a size to hold while a sibling
               --  makes up the difference. Where nothing moved, the line
               --  has landed and every item is settled at once.
               if abs Violation < 0.01 then
                  Frozen := [others => True];
               elsif Violation > 0.0 then
                  for I in Children'Range loop
                     if Hit_Floor (I) then
                        Frozen (I) := True;
                     end if;
                  end loop;
               else
                  for I in Children'Range loop
                     if Hit_Cap (I) then
                        Frozen (I) := True;
                     end if;
                  end loop;
               end if;
            end;
         end loop;
      end;

      --  A pass leaves early once nothing on the line can flex, or once
      --  the space left is too small to place. Either way an item can
      --  still be sitting on its bare base, so the limits it never had
      --  a share to violate are applied here.
      for I in Children'Range loop
         Children (I).Computed_Main :=
           Clamp_Main (Children (I), Children (I).Computed_Main);
      end loop;
   end Distribute_Main_Sizes;

   procedure Compute_Flex_Layout(
      Context   : Flex_Layout_Context;
      Children  : in out Flex_Child_Info_Array)
   is
      Container_Main  : constant Pixel_Type := Get_Main_Size(
         (Context.Container.Width, Context.Container.Height), Context.Direction);
      Container_Cross : constant Pixel_Type := Get_Cross_Size(
         (Context.Container.Width, Context.Container.Height), Context.Direction);

      Main_Gap  : constant Pixel_Type := Context.Main_Gap;
      Cross_Gap : constant Pixel_Type := Context.Cross_Gap;

      Num_Children : constant Natural := Children'Length;

      --  In rtl the inline axis is laid out from its right edge: from the
      --  start, with the right margin as the starting one, and mirrored
      --  once placed.
      RTL       : constant Boolean := Context.Inline_Direction = Dir_RTL;
      RTL_Main  : constant Boolean :=
        RTL and then Is_Row_Direction (Context.Direction);
      RTL_Cross : constant Boolean :=
        RTL and then not Is_Row_Direction (Context.Direction);

      function Main_Before (M : Edge_Pixels) return Pixel_Type is
        (if Is_Row_Direction (Context.Direction)
         then (if RTL_Main then M.Right else M.Left) else M.Top);
      function Main_After (M : Edge_Pixels) return Pixel_Type is
        (if Is_Row_Direction (Context.Direction)
         then (if RTL_Main then M.Left else M.Right) else M.Bottom);
      function Cross_Before (M : Edge_Pixels) return Pixel_Type is
        (if Is_Row_Direction (Context.Direction) then M.Top
         elsif RTL_Cross then M.Right else M.Left);
      function Cross_After (M : Edge_Pixels) return Pixel_Type is
        (if Is_Row_Direction (Context.Direction) then M.Bottom
         elsif RTL_Cross then M.Left else M.Right);

      Lines_H    : Heap_Lines.Holder (1, Natural'Max (1, Num_Children));
      Lines      : Placed_Line_Array renames Lines_H.Data.all;
      Line_Count : Natural := 0;

      --  Cross size an item asks for, before stretch offers it the line.
      function Hypothetical_Cross (C : Flex_Child_Info) return Pixel_Type is
        (Pixel_Type'Max (C.Min_Cross,
                         Pixel_Type'Min (C.Max_Cross, C.Content_Cross)));

      --  Place one line's items along the main axis. Every line justifies
      --  within the container's main size: they all span it.
      procedure Justify_Line (First, Last : Positive) is
         Count : constant Natural := Last - First + 1;
         Total_Gaps : constant Pixel_Type :=
           (if Count > 1 then Main_Gap * Pixel_Type (Count - 1) else 0.0);
         Actual_Used    : Pixel_Type := 0.0;
         Free_Space     : Pixel_Type;
         Current_Pos    : Pixel_Type;
         Space_Per_Item : Pixel_Type;
         Autos          : Pixel_Type := 0.0;
         Auto_Share     : Pixel_Type := 0.0;
      begin
         for I in First .. Last loop
            Actual_Used := Actual_Used + Children (I).Computed_Main
              + Main_Before (Children (I).Margin)
              + Main_After (Children (I).Margin);
            Autos := Autos + Main_Before (Children (I).Auto_Margin)
              + Main_After (Children (I).Auto_Margin);
         end loop;
         Free_Space := (Container_Main - Total_Gaps) - Actual_Used;

         --  Auto margins take the free space and leave justify-content
         --  none; where the line overflows they are zero (CSS Flexbox
         --  8.1, 9.5).
         if Autos > 0.0 and then Free_Space > 0.0 then
            Auto_Share := Free_Space / Autos;
            Free_Space := 0.0;
         end if;

         --  flex-end and center keep their edge when the line overflows:
         --  the items run off the start instead, which is what CSS asks
         --  for.
         Distribute (Context.Justify_Content, Free_Space, Count, Current_Pos, Space_Per_Item);

         if Is_Reversed (Context.Direction) then
            Current_Pos := Container_Main - Current_Pos;
         end if;

         for I in First .. Last loop
            declare
               Child : Flex_Child_Info renames Children (I);
               Before : constant Pixel_Type :=
                 Main_Before (Child.Margin) + Auto_Share * Main_Before (Child.Auto_Margin);
               After  : constant Pixel_Type :=
                 Main_After (Child.Margin) + Auto_Share * Main_After (Child.Auto_Margin);
            begin
               if Is_Reversed (Context.Direction) then
                  Current_Pos := Current_Pos - After - Child.Computed_Main;
                  Child.Computed_Pos_Main := Current_Pos;
                  Current_Pos := Current_Pos - Before;
                  if I < Last then
                     Current_Pos := Current_Pos - Main_Gap - Space_Per_Item;
                  end if;
               else
                  Child.Computed_Pos_Main := Current_Pos + Before;
                  Current_Pos :=
                    Child.Computed_Pos_Main + Child.Computed_Main + After;
                  if I < Last then
                     Current_Pos := Current_Pos + Main_Gap + Space_Per_Item;
                  end if;
               end if;
            end;
         end loop;
      end Justify_Line;
   begin
      if Num_Children = 0 then
         return;
      end if;

      --  Step 1: form the lines.
      declare
         Ranges_H : Heap_Flex_Lines.Holder (1, Num_Children);
         Ranges   : Flex_Line_Array renames Ranges_H.Data.all;
      begin
         Form_Flex_Lines
           (Container_Main => Container_Main,
            Main_Gap       => Main_Gap,
            Direction      => Context.Direction,
            Wrap           => Context.Wrap,
            Children       => Children,
            Lines          => Ranges,
            Count          => Line_Count);
         for L in 1 .. Line_Count loop
            Lines (L) := (First => Ranges (L).First,
                          Last  => Ranges (L).Last, others => <>);
         end loop;
      end;

      --  Step 2: size and place each line's items along the main axis.
      --  Each line distributes on its own: an item that grew on one line
      --  says nothing about what is left on the next.
      for L in 1 .. Line_Count loop
         Distribute_Main_Sizes
           (Container_Main => Container_Main,
            Main_Gap       => Main_Gap,
            Direction      => Context.Direction,
            Children       => Children (Lines (L).First .. Lines (L).Last));
         Justify_Line (Lines (L).First, Lines (L).Last);
      end loop;

      --  Step 3: each line is as deep as its deepest item. A single line
      --  takes the container's cross size instead, which is what lets
      --  align-items: stretch fill an unwrapped container.
      for L in 1 .. Line_Count loop
         declare
            Deepest : Pixel_Type := 0.0;
         begin
            for I in Lines (L).First .. Lines (L).Last loop
               Deepest := Pixel_Type'Max
                 (Deepest,
                  Hypothetical_Cross (Children (I))
                  + Cross_Before (Children (I).Margin)
                  + Cross_After (Children (I).Margin));
            end loop;
            Lines (L).Cross_Size :=
              (if Line_Count = 1 and then Context.Wrap = No_Wrap
               then Container_Cross else Deepest);
         end;
      end loop;

      --  Step 4: align-content spreads the lines over the cross axis.
      declare
         Total_Lines_Cross : Pixel_Type :=
           (if Line_Count > 1 then Cross_Gap * Pixel_Type (Line_Count - 1)
            else 0.0);
         Free_Cross     : Pixel_Type;
         Pos            : Pixel_Type;
         Between        : Pixel_Type;
      begin
         for L in 1 .. Line_Count loop
            Total_Lines_Cross := Total_Lines_Cross + Lines (L).Cross_Size;
         end loop;
         --  Only free space is shared out; lines never shrink to fit a
         --  container smaller than their content.
         Free_Cross := Pixel_Type'Max (0.0, Container_Cross - Total_Lines_Cross);
         Distribute (To_Justify (Context.Align_Content), Free_Cross, Line_Count, Pos, Between);
         if Context.Align_Content = Stretch then
            for L in 1 .. Line_Count loop
               Lines (L).Cross_Size := Lines (L).Cross_Size + Free_Cross / Pixel_Type (Line_Count);
            end loop;
         end if;

         for L in 1 .. Line_Count loop
            Lines (L).Cross_Pos := Pos;
            Pos := Pos + Lines (L).Cross_Size + Cross_Gap + Between;
         end loop;

         --  wrap-reverse stacks the lines from the far edge back.
         if Context.Wrap = Wrap_Reverse then
            for L in 1 .. Line_Count loop
               Lines (L).Cross_Pos :=
                 Container_Cross - Lines (L).Cross_Pos - Lines (L).Cross_Size;
            end loop;
         end if;
      end;

      --  Step 5: size and place each item across its own line.
      for L in 1 .. Line_Count loop
         for I in Lines (L).First .. Lines (L).Last loop
            declare
               Child : Flex_Child_Info renames Children (I);
               --  wrap-reverse swaps cross-start for cross-end, so the
               --  margin on the starting side is the bottom one and the
               --  placement below is measured from the far edge back.
               --  Mirroring only the line positions would leave
               --  align-items: flex-start at the top of a reversed row.
               Rev : constant Boolean := Context.Wrap = Wrap_Reverse;
               Before : constant Pixel_Type :=
                 (if Rev then Cross_After (Child.Margin)
                  else Cross_Before (Child.Margin));
               After  : constant Pixel_Type :=
                 (if Rev then Cross_Before (Child.Margin)
                  else Cross_After (Child.Margin));
               Line_Cross : constant Pixel_Type := Lines (L).Cross_Size;
               Room : constant Pixel_Type :=
                 Pixel_Type'Max (0.0, Line_Cross - Before - After);
               Autos : constant Pixel_Type :=
                 Cross_Before (Child.Auto_Margin) + Cross_After (Child.Auto_Margin);
               --  A column's children may read the other way; wrap-reverse
               --  turns the line, not them. An auto margin across leaves
               --  alignment nothing to do (CSS Flexbox 8.1).
               Effective_Align : constant Align_Self_Value :=
                 (if Autos > 0.0 then Adi.CSS_Styles.Flex_Start
                  else Used_Align_Self
                    (Child.Align_Self, Context.Align_Items,
                     Swapped =>
                       (not Is_Row_Direction (Context.Direction)
                        and then Child.Inline_Direction /= Context.Inline_Direction) /= Rev));
               Cross_Start : Pixel_Type;
            begin
               case Effective_Align is
                  when Normal | Stretch =>
                     --  A child that states its cross size keeps it and
                     --  overflows if the line is shallower; stretch is
                     --  for the ones that left that size to the layout.
                     Child.Computed_Cross :=
                       (if Child.Cross_Is_Definite
                        then Child.Content_Cross else Room);
                  when others =>
                     Child.Computed_Cross := Child.Content_Cross;
               end case;
               Child.Computed_Cross := Pixel_Type'Max
                 (Child.Min_Cross,
                  Pixel_Type'Min (Child.Max_Cross, Child.Computed_Cross));

               case Effective_Align is
                  when Adi.CSS_Styles.Flex_End =>
                     Cross_Start :=
                       Line_Cross - After - Child.Computed_Cross;
                  when Adi.CSS_Styles.Center =>
                     Cross_Start :=
                       Before + (Room - Child.Computed_Cross) / 2.0;
                  when others =>
                     --  Baseline has no baseline to align to yet, so it
                     --  sits where flex-start would put it.
                     Cross_Start := Before;
               end case;

               Child.Computed_Pos_Cross := Lines (L).Cross_Pos
                 + (if Autos > 0.0
                    --  Taking what the line leaves, zero where the item
                    --  overflows it, whichever way lines stack (9.6).
                    then Cross_Before (Child.Margin)
                         + Cross_Before (Child.Auto_Margin) / Autos
                           * Pixel_Type'Max
                               (0.0, Line_Cross - Before - After - Child.Computed_Cross)
                    elsif Rev
                    then Line_Cross - Cross_Start - Child.Computed_Cross
                    else Cross_Start);
            end;
         end loop;
      end loop;

      --  Step 6: in rtl, the inline axis mirrored.
      if RTL_Main then
         for C of Children loop
            C.Computed_Pos_Main :=
              Container_Main - C.Computed_Pos_Main - C.Computed_Main;
         end loop;
      elsif RTL_Cross then
         for C of Children loop
            C.Computed_Pos_Cross :=
              Container_Cross - C.Computed_Pos_Cross - C.Computed_Cross;
         end loop;
      end if;
   end Compute_Flex_Layout;

   -------------------------------------------------
   -- Convert Flex Results to Rectangles
   -------------------------------------------------

   function Flex_To_Rectangles(
      Context  : Flex_Layout_Context;
      Children : Flex_Child_Info_Array) return Rectangle_Array
   is
   begin
      --  Built where it is returned, off the stack.
      return Result : Rectangle_Array (Children'Range) do
      for I in Children'Range loop
         declare
            Child : Flex_Child_Info renames Children(I);
            X, Y, W, H : Pixel_Type;
         begin
            if Is_Row_Direction(Context.Direction) then
               X := Context.Container.X + Child.Computed_Pos_Main;
               Y := Context.Container.Y + Child.Computed_Pos_Cross;
               W := Child.Computed_Main;
               H := Child.Computed_Cross;
            else
               X := Context.Container.X + Child.Computed_Pos_Cross;
               Y := Context.Container.Y + Child.Computed_Pos_Main;
               W := Child.Computed_Cross;
               H := Child.Computed_Main;
            end if;

            Result(I) := (X => X, Y => Y, Width => W, Height => H);
         end;
      end loop;
      end return;
   end Flex_To_Rectangles;

   -------------------------------------------------
   -- Track sizing (CSS Grid 12)
   -------------------------------------------------

   --  Sized in double precision: fractions and lengths of any two
   --  magnitudes a sheet can write stay apart.
   type Size_Array is array (Positive range <>) of Long_Float;
   package Heap_Sizes is new Adi.Heap_Arrays (Long_Float, Size_Array, 0.0);

   Unlimited : constant Long_Float := Long_Float'Last;

   subtype Intrinsic_Kind is Track_Size_Kind range By_Auto .. By_Max_Content;

   --  The tracks First to Last being sized, all arrays indexed by track.
   type Track_Sizer (First : Positive; Last : Natural) is limited record
      Tracks  : access constant Sizing_Track_Array;
      Gap     : Long_Float := 0.0;
      Base_H, Limit_H : Heap_Sizes.Holder (First, Last);
      --  Its limit became finite in the last step (12.5, "infinitely
      --  growable").
      Growable_H : Heap_Flags.Holder (First, Last);
      --  What the item under way adds to a track, and the most any item
      --  of its group did, negative for a track none reached.
      Added_H, Planned_H : Heap_Sizes.Holder (First, Last);
      --  How far a track may still grow.
      Room_H  : Heap_Sizes.Holder (First, Last);
      --  Tracks a step picked, in the order it takes them.
      Picked_H : Heap_Naturals.Holder (First, Last);
      --  The flexible tracks up to each.
      Flex_H  : Heap_Naturals.Holder (First, Last);
   end record;

   function Factor (T : Sizing_Track) return Long_Float is
     (if T.Max.Kind = By_Flex then Long_Float (T.Max.Factor) else 0.0);

   function Is_Flexible (T : Sizing_Track) return Boolean is (T.Max.Kind = By_Flex);

   --  Gives Space to the tracks picked, From to To of Picked, in equal
   --  shares, none past its room; Space is what is left.
   procedure Fill (S : in out Track_Sizer; From, To : Natural; Space : in out Long_Float) is
      Picked : Natural_Array renames S.Picked_H.Data.all;
      Room   : Size_Array renames S.Room_H.Data.all;
      Added  : Size_Array renames S.Added_H.Data.all;

      function Less (A, B : Natural) return Boolean is (Room (A) < Room (B));
      procedure Sort is new Ada.Containers.Generic_Array_Sort
        (Positive, Natural, Natural_Array, Less);
      Share : Long_Float;
   begin
      if To < From or else Space <= 0.0 then
         return;
      end if;
      Share := Space / Long_Float (To - From + 1);
      if (for some K in From .. To => Room (Picked (K)) < Share) then
         Sort (Picked (From .. To));
      end if;
      for K in From .. To loop
         Share := Space / Long_Float (To - K + 1);
         declare
            T    : constant Positive := Picked (K);
            Give : constant Long_Float :=
              Long_Float'Max (0.0, Long_Float'Min (Share, Room (T)));
         begin
            Added (T) := Added (T) + Give;
            Room (T) := (if Room (T) = Unlimited then Unlimited else Room (T) - Give);
            Space := Space - Give;
         end;
      end loop;
   end Fill;

   --  12.5's steps for spanning items, in order: what grows, and which
   --  contribution it has to hold. Without a definite space they are the
   --  same: an item counts its minimum contribution there, not its
   --  limited content, as browsers have it.
   type Growth_Step is
     (Intrinsic_Minimums, Content_Minimums, Max_Content_Minimums,
      Intrinsic_Maximums, Max_Content_Maximums);
   subtype Base_Step is Growth_Step range Intrinsic_Minimums .. Max_Content_Minimums;

   function Grows (T : Sizing_Track; Step : Growth_Step) return Boolean is
     (case Step is
         when Intrinsic_Minimums   => T.Min.Kind in Intrinsic_Kind,
         when Content_Minimums     => T.Min.Kind in By_Min_Content | By_Max_Content,
         when Max_Content_Minimums => T.Min.Kind = By_Max_Content,
         when Intrinsic_Maximums   => T.Max.Kind in Intrinsic_Kind,
         when Max_Content_Maximums => T.Max.Kind in By_Auto | By_Max_Content);

   function Last_Of (I : Track_Item) return Positive is (I.First + (I.Span - 1));

   function Gaps (S : Track_Sizer; I : Track_Item) return Long_Float is
     (S.Gap * Long_Float (I.Span - 1));

   function Crosses_Flex (S : Track_Sizer; I : Track_Item) return Boolean is
     (S.Flex_H.Data (Last_Of (I))
      > (if I.First = S.First then 0 else S.Flex_H.Data (I.First - 1)));

   --  The minimum contribution of I (12.5): its content's size where its
   --  automatic minimum is that, over an auto minimum and no flexible
   --  track unless it is on that alone (6.6), within what tracks of
   --  fixed maximums add up to.
   function Minimum_Contribution (S : Track_Sizer; I : Track_Item) return Long_Float is
      Tracks   : Sizing_Track_Array renames S.Tracks.all;
      Has_Auto : Boolean := False;
      Fixed    : Long_Float := Gaps (S, I);
   begin
      if I.Automatic <= I.Least or else (I.Span > 1 and then Crosses_Flex (S, I)) then
         return Long_Float (I.Least);
      end if;
      for T in I.First .. Last_Of (I) loop
         Has_Auto := Has_Auto or else Tracks (T).Min.Kind = By_Auto;
         Fixed :=
           (if Fixed = Unlimited or else Tracks (T).Max.Kind /= By_Length then Unlimited
            else Fixed + Long_Float (Tracks (T).Max.Length));
      end loop;
      return
        (if Has_Auto
         then Long_Float'Max
                (Long_Float (I.Least), Long_Float'Min (Fixed, Long_Float (I.Automatic)))
         else Long_Float (I.Least));
   end Minimum_Contribution;

   function Contribution
     (S : Track_Sizer; I : Track_Item; Step : Growth_Step) return Long_Float is
     (case Step is
         when Intrinsic_Minimums   => Minimum_Contribution (S, I),
         when Content_Minimums | Intrinsic_Maximums => Long_Float (I.Min_Content),
         when Max_Content_Minimums | Max_Content_Maximums => Long_Float (I.Max_Content));

   --  Plans what I needs Step to add to its tracks (12.5.1), with Flex to
   --  its flexible ones only, by their factors.
   procedure Plan_Item
     (S : in out Track_Sizer; I : Track_Item; Step : Growth_Step; Flex : Boolean)
   is
      Tracks   : Sizing_Track_Array renames S.Tracks.all;
      Base     : Size_Array renames S.Base_H.Data.all;
      Limit    : Size_Array renames S.Limit_H.Data.all;
      Growable : Flag_Array renames S.Growable_H.Data.all;
      Added    : Size_Array renames S.Added_H.Data.all;
      Room     : Size_Array renames S.Room_H.Data.all;
      Picked   : Natural_Array renames S.Picked_H.Data.all;
      Planned  : Size_Array renames S.Planned_H.Data.all;
      Count    : Natural := 0;
      Beyond   : Natural := 0;
      Factors  : Long_Float := 0.0;
      Space    : Long_Float := Contribution (S, I, Step) - Gaps (S, I);

      --  The size of T that Step grows.
      function Size (T : Positive) return Long_Float is
        (if Step in Base_Step or else Limit (T) = Unlimited then Base (T) else Limit (T));

      --  What that and what is added leave of fit-content()'s limit.
      function Left_To_Fit (T : Positive) return Long_Float is
        (if Tracks (T).Fit = Pixel_Type'Last then Unlimited
         else Long_Float'Max (0.0, Long_Float (Tracks (T).Fit) - Size (T) - Added (T)));

      procedure Pick (T : Positive) is
      begin
         Count := Count + 1;
         Picked (S.First + Count - 1) := T;
      end Pick;
   begin
      for T in I.First .. Last_Of (I) loop
         Space := Space - Size (T);
         if Grows (Tracks (T), Step) and then (not Flex or else Is_Flexible (Tracks (T))) then
            Pick (T);
            Added (T) := 0.0;
            Factors := Factors + Factor (Tracks (T));
            Room (T) :=
              (if Step in Base_Step
               then Long_Float'Min
                 ((if Limit (T) = Unlimited then Unlimited else Limit (T) - Base (T)),
                  Left_To_Fit (T))
               elsif Limit (T) = Unlimited or else Growable (T) then Left_To_Fit (T)
               else 0.0);
         end if;
      end loop;
      if Count = 0 then
         return;
      end if;

      if Space > 0.0 and then Flex and then Factors > 0.0 then
         --  Of factors adding up to less than one, only that share goes
         --  by them.
         for K in S.First .. S.First + Count - 1 loop
            Added (Picked (K)) :=
              Space * Long_Float'Min (1.0, Factors) * (Factor (Tracks (Picked (K))) / Factors)
              + Space * Long_Float'Max (0.0, 1.0 - Factors) / Long_Float (Count);
         end loop;
      elsif Space > 0.0 then
         Fill (S, S.First, S.First + Count - 1, Space);
         if Space > 0.0 then
            --  Beyond the limits: base sizes in tracks whose maximum the
            --  content gives, those going first; else in all.
            if Step in Base_Step then
               for K in S.First .. S.First + Count - 1 loop
                  declare
                     T : constant Positive := Picked (K);
                  begin
                     if Tracks (T).Max.Kind in By_Auto | By_Max_Content
                       or else (Tracks (T).Max.Kind = By_Min_Content
                                and then Step in Intrinsic_Minimums | Content_Minimums)
                     then
                        Picked (K) := Picked (S.First + Beyond);
                        Picked (S.First + Beyond) := T;
                        Beyond := Beyond + 1;
                        Room (T) := Left_To_Fit (T);
                     end if;
                  end;
               end loop;
               Fill (S, S.First, S.First + Beyond - 1, Space);
            end if;
            for K in S.First .. S.First + Count - 1 loop
               Room (Picked (K)) :=
                 (if Step in Base_Step then Unlimited else Left_To_Fit (Picked (K)));
            end loop;
            Fill (S, S.First, S.First + Count - 1, Space);
         end if;
      end if;
      for K in S.First .. S.First + Count - 1 loop
         Planned (Picked (K)) := Long_Float'Max (Planned (Picked (K)), Added (Picked (K)));
      end loop;
   end Plan_Item;

   --  Adds what Step planned over I's tracks, once each.
   procedure Apply_Plan (S : in out Track_Sizer; I : Track_Item; Step : Growth_Step) is
      Base     : Size_Array renames S.Base_H.Data.all;
      Limit    : Size_Array renames S.Limit_H.Data.all;
      Growable : Flag_Array renames S.Growable_H.Data.all;
      Planned  : Size_Array renames S.Planned_H.Data.all;
   begin
      for T in I.First .. Last_Of (I) loop
         if Planned (T) >= 0.0 then
            if Step in Base_Step then
               Base (T) := Base (T) + Planned (T);
            elsif Limit (T) = Unlimited then
               Limit (T) := Base (T) + Planned (T);
               Growable (T) := Step = Intrinsic_Maximums;
            else
               Limit (T) := Limit (T) + Planned (T);
            end if;
            Planned (T) := -1.0;
         end if;
         Limit (T) := Long_Float'Max (Limit (T), Base (T));
      end loop;
   end Apply_Plan;

   --  Tracks grown to hold items of span 1 (12.5, step 2), none of them
   --  flexible.
   procedure Hold_Single (S : in out Track_Sizer; I : Track_Item) is
      T     : constant Positive := I.First;
      Track : Sizing_Track renames S.Tracks (T);
      Base  : Long_Float renames S.Base_H.Data (T);
      Limit : Long_Float renames S.Limit_H.Data (T);
   begin
      case Track.Min.Kind is
         when By_Length      => null;
         when By_Auto        =>
            Base := Long_Float'Max (Base, Contribution (S, I, Intrinsic_Minimums));
         when By_Min_Content => Base := Long_Float'Max (Base, Long_Float (I.Min_Content));
         when By_Max_Content => Base := Long_Float'Max (Base, Long_Float (I.Max_Content));
      end case;
      if Track.Max.Kind in Intrinsic_Kind then
         Limit := Long_Float'Max
           ((if Limit = Unlimited then 0.0 else Limit),
            (if Track.Max.Kind = By_Min_Content then Long_Float (I.Min_Content)
             else Long_Float (Pixel_Type'Min (Track.Fit, I.Max_Content))));
      end if;
   end Hold_Single;

   --  Items of one group, Order (From .. To), held step by step.
   procedure Hold_Group
     (S        : in out Track_Sizer;
      Items    : Track_Item_Array;
      Order    : Natural_Array;
      From, To : Positive;
      Flex     : Boolean) is
   begin
      for Step in Growth_Step loop
         --  A flexible track's maximum is no content's.
         exit when Flex and then Step not in Base_Step;
         for K in From .. To loop
            Plan_Item (S, Items (Order (K)), Step, Flex);
         end loop;
         for K in From .. To loop
            Apply_Plan (S, Items (Order (K)), Step);
         end loop;
      end loop;
      for K in From .. To loop
         for T in Items (Order (K)).First .. Last_Of (Items (Order (K))) loop
            S.Growable_H.Data (T) := False;
         end loop;
      end loop;
   end Hold_Group;

   --  Base sizes and growth limits from what the tracks hold (12.5).
   procedure Resolve_Intrinsic (S : in out Track_Sizer; Items : Track_Item_Array) is
      Order_H : Heap_Naturals.Holder (Items'First, Items'Last);
      Order   : Natural_Array renames Order_H.Data.all;
      Base    : Size_Array renames S.Base_H.Data.all;
      Limit   : Size_Array renames S.Limit_H.Data.all;

      --  Items crossing no flexible track by span, then the others.
      function Rank (I : Positive) return Natural is
        (if Crosses_Flex (S, Items (I)) then Natural'Last else Items (I).Span);
      function Less (A, B : Natural) return Boolean is (Rank (A) < Rank (B));
      procedure Sort is new Ada.Containers.Generic_Array_Sort
        (Positive, Natural, Natural_Array, Less);
      From, To : Positive := Items'First;
   begin
      for I in Items'Range loop
         Order (I) := I;
      end loop;
      Sort (Order);
      while From <= Items'Last and then Rank (Order (From)) = 1 loop
         Hold_Single (S, Items (Order (From)));
         From := From + 1;
      end loop;
      for T in S.First .. S.Last loop
         Limit (T) := Long_Float'Max (Limit (T), Base (T));
      end loop;
      while From <= Items'Last loop
         To := From;
         while To < Items'Last and then Rank (Order (To + 1)) = Rank (Order (From)) loop
            To := To + 1;
         end loop;
         Hold_Group (S, Items, Order, From, To, Flex => Rank (Order (From)) = Natural'Last);
         From := To + 1;
      end loop;
      for T in S.First .. S.Last loop
         if Limit (T) = Unlimited then
            Limit (T) := Base (T);
         end if;
      end loop;
   end Resolve_Intrinsic;

   function Base_Sum (S : Track_Sizer) return Long_Float is
      Sum : Long_Float := S.Gap * Long_Float (Integer'Max (0, S.Last - S.First));
   begin
      for B of S.Base_H.Data.all loop
         Sum := Sum + B;
      end loop;
      return Sum;
   end Base_Sum;

   --  Equal shares of Free added to base sizes, each up to its room.
   procedure Grow_Bases (S : in out Track_Sizer; Count : Natural; Free : Long_Float) is
      Space : Long_Float := Free;
   begin
      for K in S.First .. S.First + Count - 1 loop
         S.Added_H.Data (S.Picked_H.Data (K)) := 0.0;
      end loop;
      Fill (S, S.First, S.First + Count - 1, Space);
      for K in S.First .. S.First + Count - 1 loop
         declare
            T : constant Positive := S.Picked_H.Data (K);
         begin
            S.Base_H.Data (T) := S.Base_H.Data (T) + S.Added_H.Data (T);
         end;
      end loop;
   end Grow_Bases;

   --  12.6: base sizes up to their limits as far as Room lets them.
   procedure Maximise (S : in out Track_Sizer; Room : Long_Float) is
      Free  : constant Long_Float := (if Room = Unlimited then Room else Room - Base_Sum (S));
      Count : Natural := 0;
   begin
      if Free <= 0.0 then
         return;
      end if;
      for T in S.First .. S.Last loop
         if S.Limit_H.Data (T) > S.Base_H.Data (T) then
            Count := Count + 1;
            S.Picked_H.Data (S.First + Count - 1) := T;
            S.Room_H.Data (T) := S.Limit_H.Data (T) - S.Base_H.Data (T);
         end if;
      end loop;
      Grow_Bases (S, Count, Free);
   end Maximise;

   --  12.7.1: the size of an fr with which tracks From to To fill Space.
   function Fr_Size (S : in out Track_Sizer; From, To : Positive; Space : Long_Float)
     return Long_Float
   is
      Base   : Size_Array renames S.Base_H.Data.all;
      Picked : Natural_Array renames S.Picked_H.Data.all;
      Sums   : Size_Array renames S.Room_H.Data.all;
      Count  : Natural := 0;
      Left   : Long_Float := Space;

      function F (T : Positive) return Long_Float is (Factor (S.Tracks (T)));
      --  By the fr their base size is, compared without dividing.
      function Less (A, B : Natural) return Boolean is (Base (A) * F (B) < Base (B) * F (A));
      procedure Sort is new Ada.Containers.Generic_Array_Sort
        (Positive, Natural, Natural_Array, Less);
   begin
      for T in From .. To loop
         if F (T) > 0.0 then
            Count := Count + 1;
            Picked (S.First + Count - 1) := T;
         else
            Left := Left - Base (T);
         end if;
      end loop;
      Sort (Picked (S.First .. S.First + Count - 1));
      --  The factors of the tracks up to each, the smallest bases first.
      for K in S.First .. S.First + Count - 1 loop
         Sums (K) := F (Picked (K)) + (if K = S.First then 0.0 else Sums (K - 1));
      end loop;
      for K in reverse S.First .. S.First + Count - 1 loop
         declare
            Fr : constant Long_Float := Left / Long_Float'Max (1.0, Sums (K));
         begin
            if Fr * F (Picked (K)) >= Base (Picked (K)) then
               return Fr;
            end if;
            --  Its base size is more: it is not flexible.
            Left := Left - Base (Picked (K));
         end;
      end loop;
      return 0.0;
   end Fr_Size;

   --  12.7: flexible tracks to one size of an fr.
   procedure Expand_Flexible
     (S : in out Track_Sizer; Items : Track_Item_Array; Space : Track_Space)
   is
      Base  : Size_Array renames S.Base_H.Data.all;
      All_Gaps : constant Long_Float := S.Gap * Long_Float (S.Last - S.First);

      function Filling (Size : Pixel_Type) return Long_Float is
        (Fr_Size (S, S.First, S.Last, Long_Float (Size) - All_Gaps));

      --  A track's size with an fr of Fr; a fixed one, collapsed among
      --  them, keeps its own.
      function Expanded (T : Positive; Fr : Long_Float) return Long_Float is
        (if Is_Flexible (S.Tracks (T))
         then Long_Float'Max (Base (T), Fr * Factor (S.Tracks (T)))
         else Base (T));

      function Total (Fr : Long_Float) return Long_Float is
         Sum : Long_Float := All_Gaps;
      begin
         for T in S.First .. S.Last loop
            Sum := Sum + Expanded (T, Fr);
         end loop;
         return Sum;
      end Total;

      Fr : Long_Float := 0.0;
   begin
      case Space.Kind is
         when Min_Content_Constraint => return;
         when Definite               => Fr := Filling (Space.Size);
         when Max_Content_Constraint =>
            for T in S.First .. S.Last loop
               if Is_Flexible (S.Tracks (T)) then
                  Fr := Long_Float'Max
                    (Fr, Base (T) / Long_Float'Max (1.0, Factor (S.Tracks (T))));
               end if;
            end loop;
            for I of Items loop
               if Crosses_Flex (S, I) then
                  Fr := Long_Float'Max
                    (Fr,
                     Fr_Size (S, I.First, Last_Of (I), Long_Float (I.Max_Content) - Gaps (S, I)));
               end if;
            end loop;
            if Total (Fr) < Long_Float (Space.Least) then
               Fr := Filling (Space.Least);
            elsif Total (Fr) > Long_Float (Space.Most) then
               Fr := Filling (Space.Most);
            end if;
      end case;
      for T in S.First .. S.Last loop
         Base (T) := Expanded (T, Fr);
      end loop;
   end Expand_Flexible;

   --  12.8: what is left of Room shared by the auto tracks.
   procedure Stretch_Auto (S : in out Track_Sizer; Room : Long_Float) is
      Count : Natural := 0;
   begin
      for T in S.First .. S.Last loop
         if S.Tracks (T).Max.Kind = By_Auto then
            Count := Count + 1;
            S.Picked_H.Data (S.First + Count - 1) := T;
            S.Room_H.Data (T) := Unlimited;
         end if;
      end loop;
      Grow_Bases (S, Count, Room - Base_Sum (S));
   end Stretch_Auto;

   procedure Size_Tracks
     (Tracks  : Sizing_Track_Array;
      Items   : Track_Item_Array;
      Gap     : Pixel_Type;
      Space   : Track_Space;
      Stretch : Boolean;
      Sizes   : out Pixel_Array)
   is
      S    : Track_Sizer (Tracks'First, Tracks'Last);
      Flex : Natural := 0;
   begin
      Sizes := [others => 0.0];
      if Tracks'Length = 0 then
         return;
      end if;
      S.Tracks := Tracks'Unrestricted_Access;
      S.Gap := Long_Float (Gap);
      --  12.4: initial sizes.
      for T in Tracks'Range loop
         if Tracks (T).Min.Kind = By_Length then
            S.Base_H.Data (T) := Long_Float (Tracks (T).Min.Length);
         end if;
         S.Limit_H.Data (T) :=
           (if Tracks (T).Max.Kind = By_Length
            then Long_Float'Max (S.Base_H.Data (T), Long_Float (Tracks (T).Max.Length))
            else Unlimited);
         S.Planned_H.Data (T) := -1.0;
         Flex := Flex + (if Is_Flexible (Tracks (T)) then 1 else 0);
         S.Flex_H.Data (T) := Flex;
      end loop;
      Resolve_Intrinsic (S, Items);

      case Space.Kind is
         when Definite               => Maximise (S, Long_Float (Space.Size));
         when Min_Content_Constraint => null;
         when Max_Content_Constraint => Maximise (S, Unlimited);
      end case;
      if Flex > 0 then
         Expand_Flexible (S, Items, Space);
      end if;
      if Stretch then
         Stretch_Auto
           (S, Long_Float ((if Space.Kind = Definite then Space.Size else Space.Least)));
      end if;
      for T in Tracks'Range loop
         Sizes (T) :=
           Pixel_Type (Long_Float'Min (S.Base_H.Data (T), Long_Float (Max_Length_Px)));
      end loop;
   end Size_Tracks;

   function Tracks_Extent (Sizes : Pixel_Array; Gap : Pixel_Type) return Pixel_Type is
      Sum : Long_Float := Long_Float (Gap) * Long_Float (Integer'Max (0, Sizes'Length - 1));
   begin
      for W of Sizes loop
         Sum := Sum + Long_Float (W);
      end loop;
      return Pixel_Type (Long_Float'Max (0.0, Long_Float'Min (Sum, Long_Float (Max_Length_Px))));
   end Tracks_Extent;

   -------------------------------------------------
   -- Grid Layout
   -------------------------------------------------

   procedure Compute_Grid_Layout(
      Context  : Grid_Layout_Context;
      Children : in out Grid_Child_Info_Array)
   is
      Columns_H : Heap_Pixels.Holder (1, Natural'Max (1, Context.Columns));
   begin
      Compute_Grid_Layout (Context, Children, Columns_H.Data.all);
   end Compute_Grid_Layout;

   procedure Compute_Grid_Layout
     (Context  : Grid_Layout_Context;
      Children : in out Grid_Child_Info_Array;
      Columns  : out Pixel_Array)
   is
      N : constant Natural := Children'Length;
      Cols : constant Natural := Natural'Max (1, Context.Columns);
      Col_Start_H, Row_Start_H, Col_Span_H, Row_Span_H :
        Heap_Naturals.Holder (Children'First, Children'Last);
      Col_Start : Natural_Array renames Col_Start_H.Data.all;
      Row_Start : Natural_Array renames Row_Start_H.Data.all;
      Col_Span  : Natural_Array renames Col_Span_H.Data.all;
      Row_Span  : Natural_Array renames Row_Span_H.Data.all;
      Needed_Rows : Natural;

      --  Each column's share of W across Span columns and their gaps.
      function Per_Col (W : Pixel_Type; Span : Natural) return Pixel_Type is
        (Pixel_Type'Max
           (0.0, W - Context.Column_Gap * Pixel_Type'Max (0.0, Pixel_Type (Span - 1)))
         / Pixel_Type (Span));
   begin
      Columns := [others => 0.0];
      if N = 0 then
         return;
      end if;

      Adi.Grid_Placement.Place
        (Columns       => Cols,
         Explicit_Rows => Context.Explicit_Rows,
         Children      => Children,
         Row_Start     => Row_Start,
         Col_Start     => Col_Start,
         Row_Span      => Row_Span,
         Col_Span      => Col_Span,
         Rows          => Needed_Rows);

      declare
         Rows : constant Natural := Natural'Max (1, Needed_Rows);
         Available_W : constant Pixel_Type :=
           Pixel_Type'Max
             (0.0, Context.Container.Width - Pixel_Type (Cols - 1) * Context.Column_Gap);
         Available_H : constant Pixel_Type :=
           Pixel_Type'Max
             (0.0, Context.Container.Height - Pixel_Type (Rows - 1) * Context.Row_Gap);
         Col_Widths_H : Heap_Pixels.Holder (1, Cols);
         Col_Widths  : Pixel_Array renames Col_Widths_H.Data.all;
         Row_Heights_H : Heap_Pixels.Holder (1, Rows);
         Row_Heights : Pixel_Array renames Row_Heights_H.Data.all;
         Row_Tops_H  : Heap_Pixels.Holder (1, Rows);
         Row_Tops    : Pixel_Array renames Row_Tops_H.Data.all;
         --  Smallest each column may become. Bare Nfr behaves as
         --  minmax(auto, Nfr), so a flexible track may not shrink below
         --  its items' minimum contribution. Taken from Min_Width only:
         --  Req_W may hold the preferred width, and freezing on that
         --  would stop flexible content wrapping.
         Col_Floors_H : Heap_Pixels.Holder (1, Cols);
         Col_Floors  : Pixel_Array renames Col_Floors_H.Data.all;
      begin
         --  Initialise column widths: use track-sizing when a matching track
         --  list is provided, otherwise fall back to equal distribution.
         if Context.Column_Tracks.Count = Cols then
            declare
               Tracks : Solver_Track_Array renames Context.Column_Tracks.Tracks;
               Auto_W_H : Heap_Pixels.Holder (1, Cols);
               Auto_W : Pixel_Array renames Auto_W_H.Data.all;
            begin
               --  Pass 1: size auto tracks to max Pref_Width of single-span
               --  children landing in that column.
               for I in Children'Range loop
                  declare
                     Child : Grid_Child_Info renames Children (I);
                     C     : constant Natural := Col_Start (I);
                     CS    : constant Natural := Col_Span (I);
                  begin
                     if Child.Active and then CS = 1
                       and then C in 1 .. Cols
                       and then Tracks (C).Kind in Track_Auto | Track_Min_Content
                     then
                        declare
                           W : Pixel_Type :=
                             (if Tracks (C).Kind = Track_Min_Content then Child.Min_Width
                              else Child.Pref_Width);
                        begin
                           if not Context.Use_Preferred_Floor_X
                             and then Tracks (C).Min_Kind = Min_Auto
                           then
                              W := Pixel_Type'Max (W, Child.Min_Width);
                           end if;
                           Auto_W (C) := Pixel_Type'Max (Auto_W (C), W);
                        end;
                     end if;
                  end;
               end loop;

               --  Pass 2: assign initial widths from track specs.
               for C in 1 .. Cols loop
                  case Tracks (C).Kind is
                     when Track_Auto | Track_Min_Content =>
                        Col_Widths (C) := Auto_W (C);
                     when Track_Px | Track_Pix | Track_Em | Track_Rem =>
                        Col_Widths (C) := Definite_Track_Px (Tracks (C));
                     when Track_Fr | Fit_Track_Kind =>
                        Col_Widths (C) := 0.0;  -- set below
                  end case;
               end loop;

               --  Pass 3: distribute remaining space to fr tracks.
               declare
                  Fixed_Total : Pixel_Type := 0.0;
                  Total_Fr    : Float      := 0.0;
                  Fr_Px       : Pixel_Type;
               begin
                  for C in 1 .. Cols loop
                     if Tracks (C).Kind /= Track_Fr then
                        Fixed_Total := Fixed_Total + Col_Widths (C);
                     else
                        Total_Fr := Total_Fr + Clamp_Length (Tracks (C).Value);
                     end if;
                  end loop;
                  if Total_Fr > 0.0 then
                     Fr_Px :=
                       Pixel_Type'Max (0.0, Available_W - Fixed_Total)
                         / Pixel_Type (Total_Fr);
                  else
                     Fr_Px := 0.0;
                  end if;
                  for C in 1 .. Cols loop
                     if Tracks (C).Kind = Track_Fr then
                        Col_Widths (C) :=
                          Pixel_Type (Clamp_Length (Tracks (C).Value)) * Fr_Px;
                     end if;
                  end loop;
               end;

               --  A length minimum is the track's base size (CSS Grid
               --  12.4): a flexible track or one growing up to a length
               --  starts from it, any other is at least that wide.
               for C in 1 .. Cols loop
                  if Tracks (C).Min_Kind in Length_Track_Min then
                     if Tracks (C).Kind in Track_Fr | Fit_Track_Kind then
                        Col_Floors (C) := Track_Min_Px (Tracks (C));
                     else
                        Col_Widths (C) :=
                          Pixel_Type'Max (Col_Widths (C), Track_Min_Px (Tracks (C)));
                     end if;
                  end if;
               end loop;
            end;
         else
            declare
               Cell_W : constant Pixel_Type :=
                 Available_W / Pixel_Type (Cols);
            begin
               Col_Widths := [others => Cell_W];
            end;
         end if;

         --  Keep tracks large enough to satisfy child size requirements.
         for I in Children'Range loop
            declare
               Child : Grid_Child_Info renames Children (I);
               C : constant Natural := Col_Start (I);
               R : constant Natural := Row_Start (I);
               CS : constant Natural := Col_Span (I);
               RS : constant Natural := Row_Span (I);
            begin
               if Child.Active then
                  declare
                     Req_W : Pixel_Type := Child.Min_Width;
                     Req_H : Pixel_Type := Child.Min_Height;
                     Req_Per_Col : Pixel_Type;
                     Min_Per_Col : Pixel_Type;
                     Pref_Per_Col : Pixel_Type;
                     Req_Per_Row : Pixel_Type;
                  begin
                     if Context.Use_Preferred_Floor_X then
                        Req_W := Pixel_Type'Max (Req_W, Child.Pref_Width);
                     end if;
                     if Context.Use_Preferred_Floor_Y then
                        Req_H := Pixel_Type'Max (Req_H, Child.Pref_Height);
                     end if;

                     Req_Per_Col :=
                       Pixel_Type'Max
                         (0.0,
                          Req_W
                          - Context.Column_Gap * Pixel_Type'Max (0.0, Pixel_Type (CS - 1)))
                       / Pixel_Type (CS);
                     Min_Per_Col := Per_Col (Child.Min_Width, CS);
                     Pref_Per_Col := Per_Col (Child.Pref_Width, CS);
                     Req_Per_Row :=
                       Pixel_Type'Max
                         (0.0,
                          Req_H
                          - Context.Row_Gap * Pixel_Type'Max (0.0, Pixel_Type (RS - 1)))
                       / Pixel_Type (RS);

                     for K in C .. C + CS - 1 loop
                        declare
                           Listed : constant Boolean := Context.Column_Tracks.Count = Cols;
                           Min_Kind : constant Solver_Min_Kind :=
                             (if Listed then Context.Column_Tracks.Tracks (K).Min_Kind
                              else Min_Auto);
                           --  What the item holds the track to by its
                           --  minimum (CSS Grid 12.5): its automatic
                           --  minimum only for an auto one (6.6); a
                           --  length minimum is the track's own.
                           Floor : constant Pixel_Type :=
                             (case Min_Kind is
                                 when Min_Auto | Min_Min_Content => Min_Per_Col,
                                 when Min_Max_Content => Pref_Per_Col,
                                 when Length_Track_Min => 0.0);
                        begin
                           --  Non-flexible tracks grow to hold their content
                           --  outright. Flexible ones keep their Pass 3
                           --  allocation here and instead record a floor,
                           --  which Pass 5 honours by freezing.
                           if Listed
                             and then Context.Column_Tracks.Tracks (K).Kind = Track_Min_Content
                           then
                              --  A min-content track holds its items'
                              --  min-content contributions, never their
                              --  preferred width.
                              Col_Widths (K) :=
                                Pixel_Type'Max
                                  (Col_Widths (K), Pixel_Type'Max (Min_Per_Col, Floor));
                           elsif not Listed
                             or else Context.Column_Tracks.Tracks (K).Kind
                                       not in Track_Fr | Fit_Track_Kind
                           then
                              Col_Widths (K) :=
                                Pixel_Type'Max
                                  (Col_Widths (K),
                                   (if Min_Kind = Min_Auto then Req_Per_Col
                                    elsif Context.Use_Preferred_Floor_X
                                    then Pixel_Type'Max (Floor, Pref_Per_Col)
                                    else Floor));
                           else
                              Col_Floors (K) := Pixel_Type'Max (Col_Floors (K), Floor);
                           end if;
                        end;
                     end loop;
                     for K in R .. Adi.Grid_Placement.Last_Row (R, RS) loop
                        Row_Heights (K) := Pixel_Type'Max (Row_Heights (K), Req_Per_Row);
                     end loop;
                  end;
               end if;
            end;
         end loop;

         --  Pass 5: re-distribute fr tracks over what Pass 4's min-width
         --  expansion of the auto/px columns left.
         if Context.Column_Tracks.Count = Cols then
            declare
               Tracks     : Solver_Track_Array renames Context.Column_Tracks.Tracks;
               Fixed_Post : Pixel_Type := 0.0;
               Fr_Px      : Pixel_Type;
            begin
               for C in 1 .. Cols loop
                  if Tracks (C).Kind not in Track_Fr | Fit_Track_Kind then
                     Fixed_Post := Fixed_Post + Col_Widths (C);
                  end if;
               end loop;

               --  Tracks growing up to a length take the free space first,
               --  each from its items' minimum up to its length, an equal
               --  share at a time; what they leave goes to the fr tracks.
               declare
                  Free  : Pixel_Type := Pixel_Type'Max (0.0, Available_W - Fixed_Post);
                  Done_H : Heap_Flags.Holder (1, Cols);
                  Done  : Flag_Array renames Done_H.Data.all;
                  Open  : Natural := 0;
               begin
                  for C in 1 .. Cols loop
                     if Tracks (C).Kind in Fit_Track_Kind then
                        Col_Widths (C) := Col_Floors (C);
                        Free := Free - Col_Floors (C);
                        Open := Open + 1;
                     end if;
                  end loop;
                  Free := Pixel_Type'Max (0.0, Free);
                  while Open > 0 and then Free > 0.0 loop
                     declare
                        Share : constant Pixel_Type := Free / Pixel_Type (Open);
                        Given : Pixel_Type := 0.0;
                     begin
                        for C in 1 .. Cols loop
                           if Tracks (C).Kind in Fit_Track_Kind and then not Done (C) then
                              declare
                                 Room : constant Pixel_Type := Pixel_Type'Max
                                   (0.0, Fit_Track_Limit_Px (Tracks (C)) - Col_Widths (C));
                                 Take : constant Pixel_Type := Pixel_Type'Min (Room, Share);
                              begin
                                 Col_Widths (C) := Col_Widths (C) + Take;
                                 Given := Given + Take;
                                 if Take >= Room then
                                    Done (C) := True;
                                    Open := Open - 1;
                                 end if;
                              end;
                           end if;
                        end loop;
                        Free := Free - Given;
                        exit when Given <= 0.0;
                     end;
                  end loop;
                  for C in 1 .. Cols loop
                     if Tracks (C).Kind in Fit_Track_Kind then
                        Fixed_Post := Fixed_Post + Col_Widths (C);
                     end if;
                  end loop;
               end;

               --  Freeze-and-redistribute: allocate by fr weight, freeze
               --  any track that lands below its floor, and share the
               --  remainder among those still flexible. Repeats because
               --  freezing one track shrinks the pool for the others.
               --  When the floors alone exceed the space, every track
               --  ends up frozen and the grid overflows, which is what
               --  the minimum being a minimum means.
               declare
                  Frozen_H  : Heap_Flags.Holder (1, Cols);
                  Frozen    : Flag_Array renames Frozen_H.Data.all;
                  Pool      : Pixel_Type;
                  Weight    : Float;
                  Changed   : Boolean := True;
               begin
                  while Changed loop
                     Changed := False;
                     Pool    := Pixel_Type'Max (0.0, Available_W - Fixed_Post);
                     Weight  := 0.0;

                     for C in 1 .. Cols loop
                        if Tracks (C).Kind = Track_Fr then
                           if Frozen (C) then
                              Pool := Pool - Col_Widths (C);
                           else
                              Weight := Weight + Clamp_Length (Tracks (C).Value);
                           end if;
                        end if;
                     end loop;

                     Pool := Pixel_Type'Max (0.0, Pool);
                     --  Flex factors below 1 in total do not claim the
                     --  whole leftover space: a lone 0.5fr track takes
                     --  half of it. CSS divides by max (sum, 1).
                     Fr_Px :=
                       (if Weight > 0.0
                        then Pool / Pixel_Type (Float'Max (Weight, 1.0))
                        else 0.0);

                     for C in 1 .. Cols loop
                        if Tracks (C).Kind = Track_Fr
                          and then not Frozen (C)
                        then
                           declare
                              Share : constant Pixel_Type :=
                                Pixel_Type (Clamp_Length (Tracks (C).Value)) * Fr_Px;
                           begin
                              if Share < Col_Floors (C) then
                                 Col_Widths (C) := Col_Floors (C);
                                 Frozen (C) := True;
                                 Changed := True;
                              else
                                 Col_Widths (C) := Share;
                              end if;
                           end;
                        end if;
                     end loop;
                  end loop;
               end;
            end;
         end if;

         --  Row Pass 5: rows start at their minimum content height (set by
         --  Pass 4); distribute any remaining Available_H equally so the
         --  grid fills its allocated container height.  When total content
         --  exceeds Available_H (e.g. after text-wrap height discovery) the
         --  remaining slack is 0 and row heights are left unchanged; the
         --  calling layout procedure is responsible for growing the container.
         declare
            Fixed_H   : Pixel_Type := 0.0;
            Remaining : Pixel_Type;
         begin
            for Row in 1 .. Rows loop
               Fixed_H := Fixed_H + Row_Heights (Row);
            end loop;
            Remaining := Pixel_Type'Max (0.0, Available_H - Fixed_H);
            if Remaining > 0.0 then
               declare
                  Extra : constant Pixel_Type :=
                    Remaining / Pixel_Type (Rows);
               begin
                  for Row in 1 .. Rows loop
                     Row_Heights (Row) := Row_Heights (Row) + Extra;
                  end loop;
               end;
            end if;
         end;

         --  Where each row starts, summed once in the order an item's
         --  own sum would take, rather than again for every item.
         Row_Tops (1) := Context.Container.Y;
         for K in 1 .. Rows - 1 loop
            Row_Tops (K + 1) := Row_Tops (K) + Row_Heights (K) + Context.Row_Gap;
         end loop;

         for I in Children'Range loop
            declare
               Child : Grid_Child_Info renames Children (I);
               C : constant Natural := Col_Start (I);
               R : constant Natural := Row_Start (I);
               CS : constant Natural := Col_Span (I);
               RS : constant Natural := Row_Span (I);
               X0 : Pixel_Type := Context.Container.X;
               Y0 : Pixel_Type := Context.Container.Y;
               CW : Pixel_Type :=
                 Context.Column_Gap * Pixel_Type'Max (0.0, Pixel_Type (CS - 1));
               CH : Pixel_Type :=
                 Context.Row_Gap * Pixel_Type'Max (0.0, Pixel_Type (RS - 1));
            begin
               if Child.Active then
                  for K in 1 .. C - 1 loop
                     X0 := X0 + Col_Widths (K) + Context.Column_Gap;
                  end loop;
                  Y0 := Row_Tops (R);

                  for K in C .. C + CS - 1 loop
                     CW := CW + Col_Widths (K);
                  end loop;
                  for K in R .. Adi.Grid_Placement.Last_Row (R, RS) loop
                     CH := CH + Row_Heights (K);
                  end loop;
               else
                  X0 := 0.0;
                  Y0 := 0.0;
                  CW := 0.0;
                  CH := 0.0;
               end if;

               --  In rtl, mirrored within the container.
               if Child.Active and then Context.Inline_Direction = Dir_RTL then
                  X0 := 2.0 * Context.Container.X + Context.Container.Width
                    - X0 - CW;
               end if;

               Child.Computed_X := X0;
               Child.Computed_Y := Y0;
               Child.Computed_Width := CW;
               Child.Computed_Height := CH;
            end;
         end loop;

         Columns := Col_Widths;
      end;
   end Compute_Grid_Layout;

   function Grid_To_Rectangles(
      Children : Grid_Child_Info_Array) return Rectangle_Array
   is
   begin
      --  Built where it is returned, off the stack.
      return Result : Rectangle_Array (Children'Range) do
         for I in Children'Range loop
            Result (I) :=
              (X => Children (I).Computed_X,
               Y => Children (I).Computed_Y,
               Width => Children (I).Computed_Width,
               Height => Children (I).Computed_Height);
         end loop;
      end return;
   end Grid_To_Rectangles;

   function Areas_Of (Style : Resolved_Style) return Adi.Grid_Areas.Area_Map is
     (Adi.Grid_Areas.Read (Text_Of (Style.Grid_Template_Areas)));

   --  The lines of one axis that carry the name Name & Suffix,
   --  ascending: the template's, and an area's -start or -end line.
   Max_Named : constant := Adi.Grid_Lines.Max_Template_Names + 1;
   type Named_Array is array (1 .. Max_Named) of Integer;

   procedure Lines_Named
     (Names : Adi.Grid_Lines.Line_Names;
      Areas : Adi.Grid_Areas.Area_Map;
      Rows  : Boolean;
      Name  : String;
      Suffix : String;
      List  : out Named_Array;
      Count : out Natural)
   is
      Area_Line : Natural := 0;
      R, C, RS, CS : Positive;
      Explicit_Lines : Adi.Grid_Lines.Line_Array;
      Explicit : Natural;

      --  Whether Name & Suffix is Area & End_Name, Area an area's name.
      function Area_Of (End_Name : String) return Boolean is
        (if Suffix /= ""
         then Suffix = End_Name and then Adi.Grid_Areas.Find (Areas, Name, R, C, RS, CS)
         else Name'Length > End_Name'Length
              and then Name (Name'Last - End_Name'Length + 1 .. Name'Last) = End_Name
              and then Adi.Grid_Areas.Find
                (Areas, Name (Name'First .. Name'Last - End_Name'Length), R, C, RS, CS));
   begin
      List := [others => 0];
      Adi.Grid_Lines.Find (Names, Name, Suffix, Explicit_Lines, Explicit);
      if Area_Of ("-start") then
         Area_Line := (if Rows then R else C);
      elsif Area_Of ("-end") then
         Area_Line := (if Rows then R + RS else C + CS);
      end if;
      Count := 0;
      for K in 1 .. Explicit loop
         declare
            Line : constant Positive := Explicit_Lines (K);
         begin
            if Area_Line > 0 and then Area_Line <= Line then
               if Area_Line < Line then
                  Count := Count + 1;
                  List (Count) := Area_Line;
               end if;
               Area_Line := 0;
            end if;
            Count := Count + 1;
            List (Count) := Line;
         end;
      end loop;
      if Area_Line > 0 then
         Count := Count + 1;
         List (Count) := Area_Line;
      end if;
   end Lines_Named;

   --  One axis of an item: its first line, Auto_Line for auto, and its
   --  span, from its start and end lines over Last explicit lines.
   procedure Resolve_Axis
     (Start_Line, End_Line : Grid_Line_Value;
      Names    : Adi.Grid_Lines.Line_Names;
      Areas    : Adi.Grid_Areas.Area_Map;
      Rows     : Boolean;
      Last     : Positive;
      Line     : out Integer;
      Span     : out Positive)
   is
      Bound : constant := Max_Grid_Span;

      function Clamp (N : Integer) return Integer is
        (Integer'Max (-Bound, Integer'Min (Bound, N)));

      --  A span counts one line at least, whatever its number.
      function Span_Count (L : Grid_Line_Value) return Positive is
        (Positive (Integer'Max (1, Clamp (L.Number))));

      List  : Named_Array;
      Count : Natural;

      --  A line that is not a span, as a number: past Last or before 1
      --  where it lies outside the explicit grid.
      function Definite (L : Grid_Line_Value; Is_Start : Boolean) return Integer is
         N : Integer := Clamp (L.Number);
      begin
         if L.Name = No_CSS_Text then
            return (if N > 0 then N else Last + 1 + N);
         end if;
         declare
            Name : constant String := Text_Of (L.Name);
         begin
            if N = 0 then
               Lines_Named (Names, Areas, Rows, Name,
                            (if Is_Start then "-start" else "-end"),
                            List, Count);
               if Count > 0 then
                  return List (1);
               end if;
               N := 1;
            end if;
            Lines_Named (Names, Areas, Rows, Name, "", List, Count);
            if N > 0 then
               return (if Count >= N then List (N) else Last + (N - Count));
            else
               return (if Count >= -N then List (Count + 1 + N)
                       else 1 - (-N - Count));
            end if;
         end;
      end Definite;

      --  The line Span lines named as L names them past From, forward
      --  or back.
      function Spanned (L : Grid_Line_Value; From : Integer; Forward : Boolean)
        return Integer
      is
         K : constant Positive := Span_Count (L);
      begin
         if L.Name = No_CSS_Text then
            return (if Forward then From + K else From - K);
         end if;
         Lines_Named (Names, Areas, Rows, Text_Of (L.Name), "", List, Count);
         if Forward then
            declare
               Seen : Natural := 0;
            begin
               for I in 1 .. Count loop
                  if List (I) > From then
                     Seen := Seen + 1;
                     if Seen = K then
                        return List (I);
                     end if;
                  end if;
               end loop;
               return Integer'Max (From, Last) + (K - Seen);
            end;
         else
            declare
               Seen : Natural := 0;
            begin
               for I in reverse 1 .. Count loop
                  if List (I) < From then
                     Seen := Seen + 1;
                     if Seen = K then
                        return List (I);
                     end if;
                  end if;
               end loop;
               return Integer'Min (From, 1) - (K - Seen);
            end;
         end if;
      end Spanned;

      Is_Auto_Start : constant Boolean := Start_Line = Auto_Grid_Line;
      Is_Auto_End   : Boolean := End_Line = Auto_Grid_Line;
      S, E          : Integer := 0;
   begin
      Line := Auto_Line;
      Span := 1;
      --  Two spans: the end's is dropped.
      if Start_Line.Span and then End_Line.Span then
         Is_Auto_End := True;
      end if;

      if not Is_Auto_Start and then not Start_Line.Span then
         S := Definite (Start_Line, True);
      end if;
      if not Is_Auto_End and then not End_Line.Span then
         E := Definite (End_Line, False);
      end if;

      if not Is_Auto_Start and then not Start_Line.Span then
         if not Is_Auto_End and then not End_Line.Span then
            if E < S then
               declare
                  T : constant Integer := S;
               begin
                  S := E;
                  E := T;
               end;
            end if;
            if E = S then
               E := S + 1;
            end if;
         elsif not Is_Auto_End then
            E := Spanned (End_Line, S, Forward => True);
         else
            E := S + 1;
         end if;
      elsif not Is_Auto_End and then not End_Line.Span then
         S := (if Start_Line.Span then Spanned (Start_Line, E, Forward => False)
               else E - 1);
      else
         --  No definite line: auto-placed, spanning a number of
         --  tracks; a span of named lines is one track.
         Span :=
           (if Start_Line.Span and then Start_Line.Name = No_CSS_Text
            then Span_Count (Start_Line)
            elsif not Is_Auto_End and then End_Line.Span
              and then End_Line.Name = No_CSS_Text
            then Span_Count (End_Line)
            else 1);
         return;
      end if;

      Line := S;
      Span := E - S;
   end Resolve_Axis;

   --  An edge's line: the one Lines names, else its numeric field's.
   function Line_Or
     (Lines : Grid_Line_Set; E : Grid_Line_Edge; Field : Natural; Span : Boolean)
      return Grid_Line_Value is
     (case Lines (E).State is
         when Line_Named   => Lines (E).Line,
         when Line_Cleared => Auto_Grid_Line,
         when Line_Unnamed =>
           (if Span then (Number => Integer'Min (Field, Max_Grid_Span), Span => True, others => <>)
            elsif Field = 0 then Auto_Grid_Line
            else (Number => Integer'Min (Field, Max_Grid_Span), others => <>)));

   procedure Place_Item
     (Context                : Grid_Layout_Context;
      Item                   : Resolved_Style;
      Column, Row            : out Natural;
      Column_Span, Row_Span  : out Natural)
   is
      C, R   : Integer;
      CS, RS : Positive;

      --  No track before the first line.
      procedure Hold (First : Integer; Span : Positive; Line, Width : out Natural) is
      begin
         Line := (if First = Auto_Line then 0 else Integer'Max (1, First));
         Width := (if First = Auto_Line then Span else Integer'Max (1, First + Span - Line));
      end Hold;
   begin
      Place_Lines (Context, Item, C, R, CS, RS);
      Hold (C, CS, Column, Column_Span);
      Hold (R, RS, Row, Row_Span);
   end Place_Item;

   procedure Place_Lines
     (Context                : Grid_Layout_Context;
      Item                   : Resolved_Style;
      Column, Row            : out Integer;
      Column_Span, Row_Span  : out Positive)
   is
      Lines : constant Grid_Line_Set := Lines_Of (Item.Grid_Lines);
      Last_Column : constant Positive :=
        Natural'Min (Context.Columns, Max_Grid_Span) + 1;
      Last_Row : constant Positive :=
        Natural'Min (Context.Explicit_Rows, Max_Grid_Span) + 1;
   begin
      Resolve_Axis
        (Line_Or (Lines, Column_Start_Line, Natural (Item.Grid_Column), False),
         Line_Or (Lines, Column_End_Line, Natural (Item.Grid_Column_Span), True),
         Context.Column_Names, Context.Areas, False, Last_Column,
         Column, Column_Span);
      Resolve_Axis
        (Line_Or (Lines, Row_Start_Line, Natural (Item.Grid_Row), False),
         Line_Or (Lines, Row_End_Line, Natural (Item.Grid_Row_Span), True),
         Context.Row_Names, Context.Areas, True, Last_Row,
         Row, Row_Span);
   end Place_Lines;

   function Is_Definite_Track (Spec : Solver_Track) return Boolean is
     (case Spec.Kind is
         when Track_Auto | Track_Fr | Track_Min_Content | Fit_Track_Kind => False,
         when Track_Px | Track_Pix | Track_Em | Track_Rem => True);

   function Track_Length_Px (Kind : Solver_Track_Kind; Value : Float) return Pixel_Type is
     (case Kind is
         when Track_Px | Track_Fit_Px   => Length_To_Px (Px (Value)),
         when Track_Pix | Track_Fit_Pix => Length_To_Px (Pix (Value)),
         when Track_Em | Track_Fit_Em   => Length_To_Px ((Amount => Value, Unit => Em)),
         when Track_Rem | Track_Fit_Rem => Length_To_Px ((Amount => Value, Unit => Root_Em)),
         when Track_Auto | Track_Fr | Track_Min_Content => 0.0);

   function Definite_Track_Px (Spec : Solver_Track) return Pixel_Type is
     (if Is_Definite_Track (Spec) then Track_Length_Px (Spec.Kind, Spec.Value) else 0.0);

   function Fit_Track_Limit_Px (Spec : Solver_Track) return Pixel_Type is
     (Track_Length_Px (Spec.Kind, Spec.Value));

   function Track_Min_Px (Spec : Solver_Track) return Pixel_Type is
     (Track_Length_Px
        ((case Length_Track_Min'(Spec.Min_Kind) is
             when Min_Px  => Track_Px,
             when Min_Pix => Track_Pix,
             when Min_Em  => Track_Em,
             when Min_Rem => Track_Rem),
         Spec.Min_Value));

   --  Track as this solver takes it; False where it cannot size it.
   function To_Solver (Track : Grid_Track; S : out Solver_Track) return Boolean is
      Kind : Solver_Track_Kind;

      --  A length's kind among the four the solver holds.
      function Length_Kind (L : Length_Value; Kind : out Solver_Track_Kind) return Boolean is
      begin
         Kind := (case L.Unit is
                     when Pix     => Track_Pix,
                     when Em      => Track_Em,
                     when Root_Em => Track_Rem,
                     when others  => Track_Px);
         return L.Unit in Px | Pix | Em | Root_Em;
      end Length_Kind;

      function Sized (Size : Track_Max) return Boolean is
      begin
         case Size.Kind is
            when By_Length =>
               if not Length_Kind (Size.Length, Kind) then
                  return False;
               end if;
               S := (Kind, Size.Length.Amount, others => <>);
            when By_Auto | By_Max_Content => S := (Track_Auto, 0.0, others => <>);
            when By_Min_Content           => S := (Track_Min_Content, 0.0, others => <>);
            when By_Flex                  => S := (Track_Fr, Size.Factor, others => <>);
         end case;
         return S.Kind /= Track_Fr or else S.Value > 0.0;
      end Sized;
   begin
      S := (others => <>);
      case Track.Form is
         when Track_Fit_Content => return False;
         when Track_Minmax      =>
            if not Sized (Track.Max) then
               return False;
            elsif Track in Auto_Track | Min_Content_Track | Max_Content_Track
              or else (Track.Max.Kind = By_Length
                       and then Track = Length_Track (Track.Max.Length))
            then
               return True;
            end if;
            --  A length maximum is one the track grows up to.
            S.Kind := (case S.Kind is
                          when Track_Px  => Track_Fit_Px,
                          when Track_Pix => Track_Fit_Pix,
                          when Track_Em  => Track_Fit_Em,
                          when Track_Rem => Track_Fit_Rem,
                          when others    => S.Kind);
            case Track.Min.Kind is
               when By_Auto        => S.Min_Kind := Min_Auto;
               when By_Min_Content => S.Min_Kind := Min_Min_Content;
               when By_Max_Content => S.Min_Kind := Min_Max_Content;
               when By_Length      =>
                  if not Length_Kind (Track.Min.Length, Kind) then
                     return False;
                  end if;
                  S.Min_Kind := (case Kind is
                                    when Track_Pix => Min_Pix,
                                    when Track_Em  => Min_Em,
                                    when Track_Rem => Min_Rem,
                                    when others    => Min_Px);
                  S.Min_Value := Track.Min.Length.Amount;
            end case;
            return True;
      end case;
   end To_Solver;

   function To_Solver (List : Grid_Track_List; S : out Solver_Track_List) return Boolean is
     (List.Repeat.Kind = No_Auto_Repeat
      and then (for all I in 1 .. List.Count => To_Solver (List.Tracks (I), S.Tracks (I))));

   function Template_Of (Style : Resolved_Style) return Solver_Template is
      T    : Solver_Template;
      List : Grid_Track_List;
   begin
      T.Columns := Natural (Style.Grid_Columns);
      T.Rows := Natural (Style.Grid_Rows);
      if Style.Column_Tracks /= No_Grid_Tracks then
         List := Grid_Column_Tracks (Style);
         if To_Solver (List, T.Column_Tracks) then
            T.Column_Tracks.Count := List.Count;
            if List.Count > 0 then
               T.Columns := List.Count;
            end if;
            T.Column_Names := List.Names;
         else
            T.Columns := 0;
         end if;
      end if;
      if Style.Row_Tracks /= No_Grid_Tracks then
         List := Grid_Row_Tracks (Style);
         T.Row_Names := List.Names;
         if List.Count > 0 then
            T.Rows := List.Count;
         end if;
      end if;
      return T;
   end Template_Of;

   function Make_Grid_Context
     (Style     : Resolved_Style;
      Container : Rectangle) return Grid_Layout_Context
   is
      Areas    : constant Adi.Grid_Areas.Area_Map := Areas_Of (Style);
      Template : Solver_Template := Template_Of (Style);
      Columns  : constant Positive :=
        Positive'Max (1, Natural'Max (Template.Columns, Adi.Grid_Areas.Columns (Areas)));
      Tracks   : Solver_Track_List renames Template.Column_Tracks;
   begin
      if Tracks.Count in 1 .. Columns - 1 and then Columns <= Max_Grid_Tracks then
         for C in Tracks.Count + 1 .. Columns loop
            Tracks.Tracks (C) := (Track_Auto, 0.0, others => <>);
         end loop;
         Tracks.Count := Columns;
      end if;
      return
     ((Container             => Container,
       Columns               => Columns,
       Explicit_Rows         =>
         Natural'Max (Template.Rows, Adi.Grid_Areas.Rows (Areas)),
       Row_Gap               => Get_Row_Gap (Style.Gap),
       Column_Gap            => Get_Column_Gap (Style.Gap),
       Use_Preferred_Floor_X => not Is_Scroll_Container (Style.Overflow_X),
       Use_Preferred_Floor_Y => not Is_Scroll_Container (Style.Overflow_Y),
       Column_Tracks         => Tracks,
       Areas                 => Areas,
       Column_Names          => Adi.Grid_Lines.Read (Text_Of (Template.Column_Names)),
       Row_Names             => Adi.Grid_Lines.Read (Text_Of (Template.Row_Names)),
       Inline_Direction      => Style.Direction));
   end Make_Grid_Context;

   function Make_Explicit_Grid
     (Style : Resolved_Style; Column_Repeats, Row_Repeats : Positive := 1)
      return Grid_Layout_Context
   is
      Areas   : constant Adi.Grid_Areas.Area_Map := Areas_Of (Style);
      Columns : constant Grid_Track_List := Grid_Column_Tracks (Style);
      Rows    : constant Grid_Track_List := Grid_Row_Tracks (Style);

      function Named (List : Grid_Track_List; Repeats : Positive)
        return Adi.Grid_Lines.Line_Names
      is
         Outer : constant Adi.Grid_Lines.Line_Names :=
           Adi.Grid_Lines.Read (Text_Of (List.Names));
      begin
         return
           (if List.Repeat.Kind = No_Auto_Repeat then Outer
            else Adi.Grid_Lines.Repeated
                   (Outer, Adi.Grid_Lines.Read (Text_Of (List.Repeat.Names)),
                    List.Repeat.First, List.Repeat.Last, Repeats));
      end Named;
   begin
      return
        (Columns          =>
           Natural'Max
             ((if Columns.Count > 0 then Track_Count (Columns, Column_Repeats)
               else Natural (Style.Grid_Columns)),
              Adi.Grid_Areas.Columns (Areas)),
         Explicit_Rows    =>
           Natural'Max
             ((if Rows.Count > 0 then Track_Count (Rows, Row_Repeats)
               else Natural (Style.Grid_Rows)),
              Adi.Grid_Areas.Rows (Areas)),
         Areas            => Areas,
         Column_Names     => Named (Columns, Column_Repeats),
         Row_Names        => Named (Rows, Row_Repeats),
         Inline_Direction => Style.Direction,
         others           => <>);
   end Make_Explicit_Grid;

   function Make_Grid_Child_Info
     (Style     : Resolved_Style;
      Preferred : Size_2D;
      Minimum   : Size_2D) return Grid_Child_Info is
     ((Active           => True,
       Grid_Column      => Natural (Style.Grid_Column),
       Grid_Row         => Natural (Style.Grid_Row),
       Grid_Column_Span => Natural (Style.Grid_Column_Span),
       Grid_Row_Span    => Natural (Style.Grid_Row_Span),
       Min_Width        => Minimum.Width,
       Min_Height       => Minimum.Height,
       Pref_Width       => Preferred.Width,
       Pref_Height      => Preferred.Height,
       others           => <>));

   function Make_Grid_Child_Info
     (Context   : Grid_Layout_Context;
      Style     : Resolved_Style;
      Preferred : Size_2D;
      Minimum   : Size_2D) return Grid_Child_Info
   is
      Info : Grid_Child_Info := Make_Grid_Child_Info (Style, Preferred, Minimum);
   begin
      Place_Item
        (Context, Style, Info.Grid_Column, Info.Grid_Row,
         Info.Grid_Column_Span, Info.Grid_Row_Span);
      return Info;
   end Make_Grid_Child_Info;

end Adi.Layout_Util;
