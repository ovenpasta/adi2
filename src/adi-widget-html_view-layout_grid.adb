--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Calc;
with Adi.Grid_Placement;    use Adi.Grid_Placement;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Flex; use Adi.Widget.Html_View.Layout_Flex;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Work;
with Adi.Widget.Html_View.Layout_Positioned; use Adi.Widget.Html_View.Layout_Positioned;

package body Adi.Widget.Html_View.Layout_Grid is

   --  A grid item's percentage sizes are of its cell, which the
   --  tracks are still being sized from: none, until it has one.
   function Is_Pct (S : Size_Value) return Boolean is
     (S.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (S.Size));

   function Before_Cell (S : Size_Value; Declared : Pixel_Type) return Pixel_Type is
     (if Is_Pct (S) then Pixel_Type'Last else Declared);

   --  The least border-box width of It, of a cell Cell wide: its
   --  min-width, a content keyword its content's.
   function Least_Width (C : Layout_Context; It : Item_Measure; Cell : Pixel_Type)
     return Pixel_Type is
     (Pixel_Type'Max
        (It.Least_W,
         (case It.Style.Min_Width.Kind is
             when Fixed | Auto              =>
               Minimum_Px (C, It.Style.Min_Width, Cell, It.Style, Across (It.Insets)),
             when Min_Content | Fit_Content => It.Min_C,
             when Max_Content               => It.Max_C)));

   --  How often each template's auto-repeat is repeated, and the gaps.
   procedure Count_Repeats
     (C : Layout_Context; G : in out Grid_State; Style : Resolved_Style)
     with No_Inline;

   --  Where the items go, within the view's limits.
   procedure Place_On_Lines
     (C : in out Layout_Context; G : in out Grid_State; Items : Item_Measure_Array;
      Style : Resolved_Style)
     with No_Inline;

   --  The columns from what the items need across.
   procedure Size_Columns
     (C     : in out Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
     with No_Inline;

   --  The rows from the heights the items have at their widths, and the
   --  grid's own height where they decide it.
   procedure Size_Rows
     (C     : in out Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
     with No_Inline;

   --  How long L is in a grid of Style, a percentage being of Of_Size.
   function To_Px
     (C : Layout_Context; Style : Resolved_Style; L : Length_Value; Of_Size : Pixel_Type)
      return Pixel_Type is
     (Local_Length_To_Px (C, L, Of_Size, Local_Font_Size_Px (C, Style)));

   --  The grid's content box; Y and Height once there are rows.
   function Content_Box (C : Layout_Context; G : Grid_State) return Rectangle is
     (G.Left, G.Top, G.Avail,
      Pixel_Type'Max (C.Block_Min_H, Pixel_Type'Min (C.Block_Max_H, G.Height)));

   --  Gives the absolutes from First on whose containing block is this
   --  grid, Insets its padding and border, their areas.
   procedure Find_Areas
     (C      : in out Layout_Context;
      G      : Grid_State;
      Style  : Resolved_Style;
      Insets : Edge_Pixels;
      First  : Positive)
     with No_Inline;

   --  Item I's border-box width in its cell in a grid of Style.
   procedure Size_Grid_Box
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive;
      Style : Resolved_Style)
     with No_Inline;

   --  A replaced item's border box in its cell in a grid of Style; its
   --  height before its cell has one where Cell_H is negative.
   procedure Size_Replaced_Item
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive;
      Style : Resolved_Style; Cell_H : Pixel_Type)
     with No_Inline;

   --  Each item's box in its cell in a grid of Style.
   procedure Place_Grid_Boxes
     (C : Layout_Context; G : in out Grid_State; Items : Item_Measure_Array;
      Style : Resolved_Style)
     with No_Inline;

   procedure Count_Repeats
     (C : Layout_Context; G : in out Grid_State; Style : Resolved_Style)
   is
      function In_Px (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type is
        (To_Px (C, Style, L, Of_Size));

      --  The content width a size of the grid's own gives it, a percentage
      --  or a keyword None: its container is being measured.
      function Own_Width (S : Size_Value; None : Pixel_Type) return Pixel_Type is
        (if S.Kind /= Fixed or else Is_Pct (S) then None
         else Box_Px (C, S, 0.0, Style, Across (Box_Insets (C, Style, 0.0)))
              - Across (Box_Insets (C, Style, 0.0)));
   begin
      G.Frame.Cols.Repeats :=
        Repeats_Of
          (Style, Column_Axis,
           Size  => (if C.Flow.Sizing = Normal_Sizing then G.Avail else -1.0),
           Least => Own_Width (Style.Min_Width, 0.0),
           Most  => Own_Width (Style.Max_Width, Pixel_Type'Last),
           To_Px => In_Px'Access);
      G.Frame.Rows.Repeats :=
        Repeats_Of
          (Style, Row_Axis,
           Size  => G.Height,
           Least => C.Block_Min_H,
           Most  => C.Block_Max_H,
           To_Px => In_Px'Access);
   end Count_Repeats;

   procedure Place_On_Lines
     (C : in out Layout_Context; G : in out Grid_State; Items : Item_Measure_Array;
      Style : Resolved_Style)
   is
      --  Steps of the placement not charged yet.
      Owed : Natural := 0;

      procedure Charge (Steps : Natural) is
      begin
         Owed := Owed + Natural'Min (Steps, Natural'Last - Owed);
         if Owed >= Work.Steps_Per_Unit then
            Add_Work (C, Owed / Work.Steps_Per_Unit);
            Owed := Owed mod Work.Steps_Per_Unit;
         end if;
      end Charge;
   begin
      Start_Grid (G.Frame, Style);
      for I in Items'Range loop
         Put_On_Lines (G.Frame, I, Items (I).Style);
      end loop;
      Grid_Placement.Place_Items (G.Frame, Style, Charge'Access);
   end Place_On_Lines;

   --  An axis is sized: charged to the work of the document.
   procedure Charge_Axis (C : in out Layout_Context; A : Axis_Frame) is
   begin
      Add_Work (C, 1 + (A.Sizes'Length + A.Covered) / Work.Tracks_Per_Unit);
   end Charge_Axis;

   procedure Size_Columns
     (C     : in out Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
   is
      Pct_Base : constant Pixel_Type := (if C.Flow.Sizing = Normal_Sizing then G.Avail else 0.0);

      function In_Px (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type is
        (To_Px (C, Style, L, Of_Size));
   begin
      for I in Items'Range loop
         declare
            It     : Item_Measure renames Items (I);
            S      : Resolved_Style renames It.Style;
            Edge_W : constant Pixel_Type := Across (It.Insets);
            Decl_W : constant Pixel_Type := Before_Cell (S.Width, It.Decl_W);
            --  Measured by its declared width, a replaced item is that
            --  already.
            Own    : constant Boolean := Decl_W = Pixel_Type'Last or else It.Replaced;
         begin
            Set_Need
              (G.Frame, Column_Axis, I,
               Least       =>
                 (if Is_Pct (S.Min_Width) then Pixel_Type'Max (It.Least_W, Edge_W)
                  else Least_Width (C, It, 0.0)),
               Most        =>
                 Before_Cell (S.Max_Width, Box_Px (C, S.Max_Width, Pct_Base, S, Edge_W)),
               Min_Content => (if Own then It.Min_C else Decl_W),
               Max_Content => (if Own then It.Max_C else Decl_W),
               Margins     => Across (It.Margin),
               Definite    =>
                 Decl_W /= Pixel_Type'Last or else S.Width.Kind not in Auto | Fixed,
               Automatic   =>
                 S.Min_Width.Kind = Auto and then not Is_Scroll_Container (S.Overflow_X));
         end;
      end loop;
      Charge_Axis (C, G.Frame.Cols);
      Size_Columns
        (G.Frame, Style,
         (case C.Flow.Sizing is
             when Normal_Sizing      => (Definite, G.Avail),
             when Min_Content_Sizing => (Kind => Min_Content_Constraint, others => <>),
             when Max_Content_Sizing => (Kind => Max_Content_Constraint, others => <>)),
         In_Px'Access);
   end Size_Columns;

   procedure Size_Rows
     (C     : in out Layout_Context;
      G     : in out Grid_State;
      Items : Item_Measure_Array;
      Style : Resolved_Style)
   is
      function In_Px (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type is
        (To_Px (C, Style, L, Of_Size));
   begin
      for I in Items'Range loop
         declare
            It : Item_Measure renames Items (I);
            S  : Resolved_Style renames It.Style;
            H  : Pixel_Type renames G.Box_H_H.Data (I);
         begin
            Set_Need
              (G.Frame, Row_Axis, I,
               Least       => Minimum_Px (C, S.Min_Height, 0.0, S, Down (It.Insets)),
               Most        => Pixel_Type'Last,
               Min_Content => H,
               Max_Content => H,
               Margins     => Down (It.Margin),
               Definite    => It.Decl_H /= Pixel_Type'Last,
               Automatic   =>
                 S.Min_Height.Kind /= Fixed and then not Is_Scroll_Container (S.Overflow_Y));
         end;
      end loop;
      Charge_Axis (C, G.Frame.Rows);
      Size_Rows
        (G.Frame, Style,
         (if G.Height >= 0.0 then (Definite, G.Height)
          else (Max_Content_Constraint, Least => C.Block_Min_H, Most => C.Block_Max_H)),
         In_Px'Access, G.Height);
   end Size_Rows;

   procedure Size_Grid_Box
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive;
      Style : Resolved_Style)
   is
      S      : Resolved_Style renames It.Style;
      Cell   : constant Pixel_Type := G.Frame.Cells_H.Data (I).Width;
      Edge_W : constant Pixel_Type := Across (It.Insets);
   begin
      G.Box_W_H.Data (I) :=
        Item_Extent
          (S.Width, Fills (S, Style, Column_Axis),
           Declared    => Box_Px (C, S.Width, Cell, S, Edge_W),
           Least       => Least_Width (C, It, Cell),
           Most        => Box_Px (C, S.Max_Width, Cell, S, Edge_W),
           Room        => Cell - Across (It.Margin),
           Min_Content => It.Min_C,
           Max_Content => It.Max_C,
           Insets      => Edge_W);
   end Size_Grid_Box;

   procedure Size_Replaced_Item
     (C : Layout_Context; G : in out Grid_State; It : Item_Measure; I : Positive;
      Style : Resolved_Style; Cell_H : Pixel_Type)
   is
      S    : Resolved_Style renames It.Style;
      Cell : constant Pixel_Type := G.Frame.Cells_H.Data (I).Width;
      Room : constant Pixel_Type := Cell - Across (It.Margin);
   begin
      Size_Replaced_Box
        (C, S, It.Nat, Cell, Cell_H, It.Insets, Room, G.Box_W_H.Data (I), G.Box_H_H.Data (I),
         Stretch_W =>
           (if Fills (S, Style, Column_Axis, Replaced => True)
            then Pixel_Type'Max (0.0, Room) else -1.0),
         Stretch_H =>
           (if Cell_H >= 0.0 and then Fills (S, Style, Row_Axis, Replaced => True)
            then Pixel_Type'Max (0.0, Cell_H - Down (It.Margin)) else -1.0));
   end Size_Replaced_Item;

   procedure Place_Grid_Boxes
     (C : Layout_Context; G : in out Grid_State; Items : Item_Measure_Array;
      Style : Resolved_Style)
   is
      Box_W : Layout_Util.Pixel_Array renames G.Box_W_H.Data.all;
      Box_H : Layout_Util.Pixel_Array renames G.Box_H_H.Data.all;
   begin
      for I in Items'Range loop
         declare
            It     : Item_Measure renames Items (I);
            S      : Resolved_Style renames It.Style;
            Cell   : Rectangle renames G.Frame.Cells_H.Data (I);
            Edge_H : constant Pixel_Type := Down (It.Insets);
         begin
            --  Percentages down are of the cell, known only now.
            if It.Replaced then
               Size_Replaced_Item (C, G, It, I, Style, Cell.Height);
            else
               Box_H (I) :=
                 Item_Extent
                   (S.Height, Fills (S, Style, Row_Axis),
                    Declared    => Box_Px (C, S.Height, Cell.Height, S, Edge_H),
                    Least       => Minimum_Px (C, S.Min_Height, Cell.Height, S, Edge_H),
                    Most        => Box_Px (C, S.Max_Height, Cell.Height, S, Edge_H),
                    Room        => Cell.Height - Down (It.Margin),
                    Min_Content => Box_H (I),
                    Max_Content => Box_H (I),
                    Insets      => Edge_H);
            end if;
            G.Boxes_H.Data (I) := In_Cell (Cell, (Box_W (I), Box_H (I)), It.Margin, S, Style);
         end;
      end loop;
   end Place_Grid_Boxes;

   procedure Find_Areas
     (C      : in out Layout_Context;
      G      : Grid_State;
      Style  : Resolved_Style;
      Insets : Edge_Pixels;
      First  : Positive)
   is
      Block  : constant Positive := C.Open_Containing.Last_Element;
      Border : constant Edge_Pixels := C.Containing (Block).Border;
      Box    : constant Rectangle := Content_Box (C, G);
      RTL    : constant Boolean := Style.Direction = Dir_RTL;
      X      : constant Pixel_Type :=
        Insets.Left - Border.Left + (if RTL then Box.Width else 0.0);
      Y      : constant Pixel_Type := Insets.Top - Border.Top;

      --  Where Line, that of an item's L, is from Origin on; none where L
      --  is auto or the grid has no such line.
      function Side
        (A : Axis_Frame; L : Grid_Line_Entry; Line : Integer; Finish : Boolean;
         Origin : Pixel_Type; Back : Boolean := False) return Pixel_Type
      is
         T  : constant Integer := (if Line = Auto_Line then 0 else Line + A.Lead);
         Px : Pixel_Type;
      begin
         if L.State /= Line_Named or else L.Line = Auto_Grid_Line or else T not in A.Starts'Range
         then
            return Pixel_Type'Last;
         end if;
         Px := (if Finish or else T = A.Starts'Last
                then Pixel_Type'Max (A.Starts (1), A.Starts (T) - A.Break) else A.Starts (T));
         return Origin + (if Back then -Px else Px);
      end Side;
   begin
      for K in First .. Natural (C.Absolutes.Length) loop
         if C.Absolutes.Constant_Reference (K).Block = Block then
            declare
               E        : Absolute_Entry renames C.Absolutes.Reference (K).Element.all;
               S        : constant Resolved_Style := Element_Style (C, E.Element, E.Parent_Style);
               Lines    : constant Grid_Line_Set := Lines_Of (S.Grid_Lines);
               Col, Row : Integer;
               Col_Span, Row_Span : Positive;
               From, To : Pixel_Type;
            begin
               Place_Lines (G.Frame.Explicit, S, Col, Row, Col_Span, Row_Span);
               From := Side (G.Frame.Cols, Lines (Column_Start_Line), Col, False, X, RTL);
               To := Side (G.Frame.Cols, Lines (Column_End_Line),
                           (if Col = Auto_Line then Col else Col + Col_Span), True, X, RTL);
               E.Area :=
                 (Left   => (if RTL then To else From),
                  Right  => (if RTL then From else To),
                  Top    => Side (G.Frame.Rows, Lines (Row_Start_Line), Row, False, Y),
                  Bottom => Side (G.Frame.Rows, Lines (Row_End_Line),
                                  (if Row = Auto_Line then Row else Row + Row_Span), True, Y));
            end;
         end if;
      end loop;
   end Find_Areas;

   procedure Layout_Grid_Container
     (C       : in out Layout_Context;
      Parent  : Node;
      Style   : Resolved_Style;
      Link    : String;
      Panel   : Positive;
      Insets  : Edge_Pixels)
   is
      Flow : Flow_State renames C.Flow;
      Item_Style_For : Natural renames C.Item_Style_For;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Avail    : constant Pixel_Type := Block_Width (C);
      Pct_Base : constant Pixel_Type :=
        (if Flow.Sizing = Normal_Sizing then Avail else 0.0);
      Sources : constant Item_Source_Vectors.Vector :=
        Item_Sources (C, Parent, Style);
      Count   : constant Natural := Natural (Sources.Length);

      Fixed_H : constant Pixel_Type := Fixed_Content_Height (C);
      Outer_Def_H : constant Pixel_Type := C.Block_Def_H;
      G       : Grid_State_Access;
      First_Absolute : constant Positive := Natural (C.Absolutes.Length) + 1;

      --  Item I's border-box height at its width, before its cell has one.
      function Height_Of (Items : Item_Measure_Array; I : Positive) return Pixel_Type is
         It   : Item_Measure renames Items (I);
         S    : Resolved_Style renames It.Style;
         Edge_H : constant Pixel_Type := Down (It.Insets);
         H    : Pixel_Type;
      begin
         if It.Replaced then
            Size_Replaced_Item (C, G.all, It, I, Style, Cell_H => -1.0);
            return G.Box_H_H.Data (I);
         end if;
         Size_Grid_Box (C, G.all, It, I, Style);
         if It.Decl_H /= Pixel_Type'Last then
            H := It.Decl_H;
         else
            Know_Item (C, Sources.Element (I), S);
            H := Height_At (C, Parent, Sources.Element (I), Style, It.Flow_Margin,
                            G.Frame.Cells_H.Data (I).Width, G.Box_W_H.Data (I));
            Item_Style_For := 0;
         end if;
         return Pixel_Type'Max
           (Minimum_Px (C, S.Min_Height, 0.0, S, Edge_H),
            Pixel_Type'Min (Box_Px (C, S.Max_Height, 0.0, S, Edge_H), H));
      end Height_Of;
   begin
      Enqueue_Sourced_Absolutes (C, Parent, Style, Link, Panel, Insets);
      Flush_Pending_Margin (C);
      Place_Markers_At_Top (C);

      G := new Grid_State (Count);
      G.Left := Flow.Block_Left;
      G.Avail := Avail;
      G.Top := Y;
      G.Height := (if Fixed_H = Pixel_Type'Last then -1.0 else Fixed_H);
      --  No cell has a height until its rows do (CSS Grid 6.2): an item's
      --  percentage height is none meanwhile.
      C.Block_Def_H := -1.0;

      declare
         Items : Item_Measure_Array :=
           Measure_Items (C, Parent, Style, Sources, Pct_Base, -1.0, Grid => True);
      begin
         Count_Repeats (C, G.all, Style);
         Place_On_Lines (C, G.all, Items, Style);
         Size_Columns (C, G.all, Items, Style);

         if Flow.Sizing /= Normal_Sizing then
            Flow.Extent :=
              Pixel_Type'Max
                (Flow.Extent,
                 G.Left + Tracks_Extent (G.Frame.Cols.Sizes.all, G.Frame.Cols.Gap) + Flow.Right_Inset);
            Y := G.Top + Pixel_Type'Max (0.0, G.Height);
            C.Block_Def_H := Outer_Def_H;
            Free (G);
            return;
         end if;

         Find_Cells (G.Frame, Style, Content_Box (C, G.all));
         for I in Items'Range loop
            Resolve_Edges (C, Items (I), Sources.Element (I), G.Frame.Cells_H.Data (I).Width);
            G.Box_H_H.Data (I) := Height_Of (Items, I);
         end loop;
         Size_Rows (C, G.all, Items, Style);
         Find_Cells (G.Frame, Style, Content_Box (C, G.all));
         Place_Grid_Boxes (C, G.all, Items, Style);
         Place_Items
           (C, Parent, Style, Link, Sources, Items, G.Boxes_H.Data.all, Pct_Base,
            Rows => G.Frame.Cells_H.Data);
         if not C.Open_Containing.Is_Empty
           and then C.Containing (C.Open_Containing.Last_Element).Panel = Panel
         then
            Find_Areas (C, G.all, Style, Insets, First_Absolute);
         end if;

         Y := G.Top + G.Height;
         C.Block_Def_H := Outer_Def_H;
         Free (G);
      end;

      X := Line_Start (C);
      Pending_Space := False;
      Set_Pending (C, 0.0);
   exception
      when others =>
         Free (G);
         raise;
   end Layout_Grid_Container;

end Adi.Widget.Html_View.Layout_Grid;
