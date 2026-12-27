--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Calc;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Ada.Unchecked_Deallocation;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Layout_Positioned; use Adi.Widget.Html_View.Layout_Positioned;

package body Adi.Widget.Html_View.Layout_Table is

   --  Some child of Table, a table's own node, is displayed as a
   --  caption. Its display is its rules' alone: nothing inherits it.
   function Has_Caption (C : Layout_Context; Table : Node) return Boolean
     with No_Inline;

   --  Row group Element, of style Style, kept as T's last.
   procedure Add_Group (T : in out Table_State; Element : Positive; Style : Resolved_Style)
     with No_Inline;

   --  A table's border-spacing, captions, and rows in document order, in
   --  or out of a group; then its cells on the grid, each taking the
   --  first column its row has free and holding the rows and columns
   --  it spans; then the sizes it is laid out by.
   procedure Collect_Table
     (C      : Layout_Context;
      T      : in out Table_State;
      Parent : Node;
      Style  : Resolved_Style)
     with No_Inline;

   --  The spacing before each column, none before one no cell starts or
   --  ends at (CSS Tables 3 3.3.2, track merging), and in all.
   procedure Find_Column_Gaps (T : in out Table_State)
     with No_Inline;

   --  The spacing between the columns cell C spans.
   function Span_Gaps (T : Table_State; C : Table_Cell) return Pixel_Type;

   --  What a spanning cell needs beyond its columns and the Gaps
   --  between them, spread evenly over them.
   procedure Widen
     (Cols : in out Layout_Util.Pixel_Array; Gaps : Pixel_Type;
      C    : Table_Cell; Need : Pixel_Type);

   --  Where cell C's box starts: at its first column, or in rtl at
   --  its last, the leftmost it spans.
   function Cell_X (T : Table_State; C : Table_Cell) return Pixel_Type;

   --  A cell's width across its columns and the spacing between them.
   function Span_Width (T : Table_State; C : Table_Cell) return Pixel_Type;

   --  A cell's declared width, once its content's widths are known:
   --  a length is a minimum too; a percentage of the table only what
   --  the column would have, which the other columns' minimums come
   --  out of.
   procedure Declare_Cell_Width (Ctx : Layout_Context; T : in out Table_State; CI : Positive)
     with No_Inline;

   --  The columns' widths from their cells' widths: those of single
   --  cells first, then what spans add; and the table's width, as wide
   --  as the box when laid out for real, else as its content allows
   --  within it.
   procedure Share_Columns (T : in out Table_State)
     with No_Inline;

   --  The rows' declared heights, and where the columns start.
   procedure Start_Rows (C : Layout_Context; T : in out Table_State)
     with No_Inline;

   --  A cell's rows grown to what it needs, its content's height or a
   --  declared height.
   procedure Fit_Cell_Rows (Ctx : Layout_Context; T : in out Table_State; CI : Positive)
     with No_Inline;

   function Is_Percentage (S : Size_Value) return Boolean is
     (S.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (S.Size));

   --  The height of rows First to Last, with the spacing between them.
   function Rows_Height (T : Table_State; First, Last : Positive) return Pixel_Type;

   --  The declared height of row R's group, Pixel_Type'Last for none:
   --  a percentage is of the room for the table's rows, none without any.
   function Group_Height (C : Layout_Context; T : Table_State; R : Positive) return Pixel_Type
     with No_Inline;

   --  The room the table's height or min-height leaves its rows, its
   --  spacing in it and its captions outside it, and what percentage
   --  heights in each row are of: its group's height, else that room.
   procedure Find_Room (C : Layout_Context; T : in out Table_State)
     with No_Inline;

   --  Rows First to Last grown to Height with the spacing between them,
   --  never shrunk: those of a percentage toward it first, sharing by
   --  what they lack; what is left, in proportion to their heights, to
   --  the rows of no declared height, evenly when they are all empty;
   --  without any, to all of them.
   procedure Grow_Rows
     (T : in out Table_State; First, Last : Positive; Height : Pixel_Type)
     with No_Inline, Pre => First <= Last and then Last <= T.Row_Count;

   --  The rows, as tall as their cells, grown to the heights declared
   --  around them, as browsers do: each row group's to its height, then
   --  all to the table's room. A group's percentage is met as far as
   --  the table has room.
   procedure Distribute_Height (C : Layout_Context; T : in out Table_State)
     with No_Inline;

   --  Where the rows start, and the backgrounds of those that draw
   --  one, beneath their cells.
   procedure Place_Rows (C : Layout_Context; T : in out Table_State)
     with No_Inline;

   --  The box cell CI fills: its column span across its rows.
   function Cell_Box (T : Table_State; CI : Positive) return Rectangle;

   --  The box cell CI, just laid out, gives its baselines by when its
   --  flow has none: its panel, else, when a measurement stood for it,
   --  the box its panel would fill had it added any, else T.Box.
   function Cell_Base_Box (C : Layout_Context; T : Table_State; CI : Positive) return Rectangle
     with No_Inline;

   --  Cell CI laid out: its own panel, the first thing it added since
   --  T.Mark, fills its rows (Cell_Box); what it holds moves Down by its
   --  vertical-align.
   procedure Stretch_Cell
     (Ctx : Layout_Context; T : Table_State; CI : Positive; Down : out Pixel_Type)
     with No_Inline;

   --  The source of item an element is.
   function Element_Source (Element : Positive) return Item_Source;

   --  The margins of a caption, of style S, in a table Used_W wide.
   function Caption_Margins
     (C : Layout_Context; Idx : Positive; Style : Resolved_Style; Used_W : Pixel_Type)
     return Edge_Pixels
     with No_Inline;

   --  What each cell needs across.
   procedure Measure_Table_Cells (C : in out Layout_Context; T : in out Table_State; Parent : Node)
     with No_Inline;

   --  The table's box as wide as each caption's content needs.
   procedure Widen_To_Captions
     (C : in out Layout_Context; T : in out Table_State; Parent : Node; Style : Resolved_Style)
     with No_Inline;

   --  The captions, each with its margins, on their sides of the table's
   --  box, which those above move down, once its rows' heights are
   --  known; T.Panel's Caption_Room is kept, and its clip is then its
   --  wrapper's border box, as Chromium has it.
   procedure Lay_Out_Captions
     (C : in out Layout_Context;
      T : in out Table_State; Parent : Node; Style : Resolved_Style; Link : String)
     with No_Inline;

   --  Cell CI spans more than one row.
   function Spans_Rows (T : Table_State; CI : Positive) return Boolean
     with No_Inline;

   --  Cell CI as the cell measured or laid out next: what its
   --  percentage heights are of, and, where borders collapse, what it is
   --  inset by.
   procedure Start_Cell (C : in out Layout_Context; T : in out Table_State; CI : Positive)
     with No_Inline;

   --  Cell CI's content widths Min_W and Max_W, and its declared width.
   procedure Keep_Cell_Widths
     (C : Layout_Context; T : in out Table_State; CI : Positive; Min_W, Max_W : Pixel_Type)
     with No_Inline;

   --  Cell CI as the cell measured next, at its columns' width.
   procedure Start_Cell_Height (C : in out Layout_Context; T : in out Table_State; CI : Positive)
     with No_Inline;

   --  Cell CI's content is H tall.
   procedure Keep_Cell_Height (T : in out Table_State; CI : Positive; H : Pixel_Type)
     with No_Inline;

   --  Cell CI as the cell laid out next, in its box over its rows.
   procedure Start_Cell_Box (C : in out Layout_Context; T : in out Table_State; CI : Positive)
     with No_Inline;

   --  The table's width across its grid's edges.
   function Outer_W (T : Table_State) return Pixel_Type is
     (T.Used_W + T.Grid_In.Left + T.Grid_In.Right);

   --  Where borders collapse (CSS 2.1 17.6.2): the border each segment
   --  of the grid's lines takes among the cells, rows, row groups and
   --  the table meeting there (17.6.2.1), the table's own border only
   --  when it is displayed as a table. Each cell's Half is half the
   --  widest it has on each side, and T.Grid_In half the widest on each
   --  edge of the grid, which the room for the columns loses. Emit: the
   --  cells are laid out, and each run of equal segments is drawn
   --  centred on its line.
   procedure Collapse_Edges
     (C : in out Layout_Context; T : in out Table_State; Style : Resolved_Style;
      Emit : Boolean)
     with No_Inline;

   --  T as its table, of style Style, starts in C: where, in how much
   --  room, and the collapsed cell it is in.
   procedure Start_Table (C : Layout_Context; T : in out Table_State; Style : Resolved_Style)
     with No_Inline;

   --  The collapsed cell T's table is in and the table's own height,
   --  back in C after T's cells.
   procedure Restore_Cell (C : in out Layout_Context; T : Table_State)
     with No_Inline;

   --  The content height of T's table, its rows' heights known.
   function Table_Height (T : Table_State) return Pixel_Type
     with No_Inline;

   --  Caption K as the caption laid out next, with its margins, its
   --  margin box W wide, its top at Y.
   procedure Start_Caption_Box
     (C : Layout_Context; T : in out Table_State; K : Positive; Style : Resolved_Style;
      Y, W : Pixel_Type)
     with No_Inline;

   --  Rows as tall as their cells: single-row cells first, then those
   --  spanning rows, measured at the widths now known.
   procedure Fit_Table_Rows (C : in out Layout_Context; T : in out Table_State; Parent : Node)
     with No_Inline;

   --  Cells, stretched to their rows, their content where their
   --  vertical-align puts it.
   procedure Lay_Out_Table_Cells
     (C : in out Layout_Context; T : in out Table_State; Parent : Node; Link : String)
     with No_Inline;

   function Has_Caption (C : Layout_Context; Table : Node) return Boolean is
      Self : Html_View renames C.View.all;
   begin
      for C of Table.Children loop
         if C > 0 and then Self.Doc.Nodes (C).Kind = Element_Node then
            Ensure_Cascade (Self, C);
            if Cascaded (Self, C, Prop_Display) = Valued
              and then Display_Of (Cascaded_Value (Self, C, Prop_Display)) = Table_Caption
            then
               return True;
            end if;
         end if;
      end loop;
      return False;
   end Has_Caption;

   procedure Add_Group (T : in out Table_State; Element : Positive; Style : Resolved_Style) is
   begin
      T.Groups.Append (Row_Record'(Element => Element, Style => Style, Group => 0));
   end Add_Group;

   procedure Collect_Table
     (C      : Layout_Context;
      T      : in out Table_State;
      Parent : Node;
      Style  : Resolved_Style)
   is
      Self : Html_View renames C.View.all;
      Y : Pixel_Type renames C.Flow.Y;
      --  The grid within the Max_Table_* limits.
      Max_Span       : constant := Max_Table_Span;
      Max_Columns    : constant := Max_Table_Columns;
      Max_Grid_Cells : constant := Max_Table_Cells;

      Rows     : Row_Lists.Capped_Vector renames T.Rows;
      Cells    : Table_Cell_Vectors.Vector renames T.Cells;
      Captions : Node_Index_Vectors.Vector renames T.Captions;

      function Span_Attribute (Element : Positive; Name : String) return Integer is
         Found : Boolean;
         Text  : constant String :=
           Find_Attribute (To_String (Self.Doc.Nodes (Element).Attrs.Raw_Attrs), Name, Found);
         V     : Integer := 1;
      begin
         if not Found or else not Parse_Integer (Trimmed (Text), V) then
            return 1;
         end if;
         return Integer'Max (0, Integer'Min (V, Max_Span));
      end Span_Attribute;

      --  A row; in a group, Group_Element, kept in T.Groups with its
      --  first row where borders collapse or it has a height.
      procedure Add_Row
        (Element : Positive; Group_Style : Resolved_Style; Group_Element : Natural := 0)
      is
         S : constant Resolved_Style := Element_Style (C, Element, Group_Style);
         Kept : constant Boolean :=
           Group_Element /= 0 and then (T.Collapse or else Group_Style.Height.Kind = Fixed);
         New_Group : constant Boolean :=
           Kept
           and then (T.Groups.Is_Empty
                     or else T.Groups.Constant_Reference (T.Groups.Last_Index).Element
                             /= Group_Element);
         Group : constant Natural :=
           (if not Kept then 0
            elsif New_Group then Natural (T.Groups.Length) + 1
            else Natural (T.Groups.Length));
      begin
         if S.Display /= Display_None then
            if Rows.Append (Row_Record'(Element => Element, Style => S, Group => Group)) then
               Note_Text_Break (C, Element, Row_Break);
               if New_Group then
                  Add_Group (T, Group_Element, Group_Style);
               end if;
            end if;
            --  Past Max_Table_Rows: not laid out.
         end if;
      end Add_Row;

      procedure Add_Rows (Group : Node; Group_Style : Resolved_Style; Group_Element : Positive) is
      begin
         for Idx of Group.Children loop
            if Idx > 0 and then Self.Doc.Nodes (Idx).Kind = Element_Node
              and then To_String (Self.Doc.Nodes (Idx).Tag_Name) = "tr"
            then
               Add_Row (Idx, Group_Style, Group_Element);
            end if;
         end loop;
      end Add_Rows;
   begin
      --  Captions, and rows in document order, in or out of a group.
      for Idx of Parent.Children loop
         if Idx > 0 and then Self.Doc.Nodes (Idx).Kind = Element_Node then
            declare
               Tag : constant String := To_String (Self.Doc.Nodes (Idx).Tag_Name);
            begin
               if Tag = "caption" then
                  if Element_Style (C, Idx, Style).Display /= Display_None then
                     Captions.Append (Idx);
                  end if;
               elsif Tag = "tr" then
                  Add_Row (Idx, Style);
               elsif Tag = "thead" or else Tag = "tbody" or else Tag = "tfoot" then
                  declare
                     G : constant Resolved_Style := Element_Style (C, Idx, Style);
                  begin
                     if G.Display /= Display_None then
                        Add_Rows (Self.Doc.Nodes.Element (Idx), G, Idx);
                     end if;
                  end;
               end if;
            end;
         end if;
      end loop;

      --  Cells on the grid: each takes the first column its row has
      --  free, and holds the rows and columns it spans.
      declare
         Row_Count : constant Natural := Rows.Length;
         type Bool_Grid is array (Positive range <>, Positive range <>) of Boolean;
         Max_Cols  : Natural := 0;
      begin
         --  Columns can be no more than the widest row's spans.
         for R of Rows.Contents loop
            declare
               Row_Node : constant Node := Self.Doc.Nodes (R.Element);
               Total    : Natural := 0;
            begin
               for Idx of Row_Node.Children loop
                  if Idx > 0 and then Self.Doc.Nodes (Idx).Kind = Element_Node
                    and then To_String (Self.Doc.Nodes (Idx).Tag_Name) in "td" | "th"
                  then
                     Total := Total + Integer'Max (1, Span_Attribute (Idx, "colspan"));
                  end if;
               end loop;
               Max_Cols := Natural'Max (Max_Cols, Total);
            end;
         end loop;
         --  A rowspan can push a row's cells past its own count.
         Max_Cols := Natural'Min (Max_Columns, Max_Cols + Natural'Min (Max_Rowspan_Columns, Row_Count));
         Max_Cols := Natural'Min (Max_Cols, Max_Grid_Cells / Natural'Max (1, Row_Count));

         declare
            type Bool_Grid_Access is access Bool_Grid;
            procedure Free is new Ada.Unchecked_Deallocation (Bool_Grid, Bool_Grid_Access);
            Grid : Bool_Grid_Access :=
              new Bool_Grid'(1 .. Natural'Max (1, Row_Count) =>
                               [1 .. Natural'Max (1, Max_Cols) => False]);
            Taken : Bool_Grid renames Grid.all;

            --  Columns From .. From + Span - 1 of row Row are free.
            function Free_At (Row, From, Span : Positive) return Boolean is
              (From + Span - 1 <= Max_Cols
               and then (for all K in From .. From + Span - 1 => not Taken (Row, K)));
         begin
            for RI in 1 .. Row_Count loop
               declare
                  R   : constant Row_Record := Rows (RI);
                  Row_Node : constant Node := Self.Doc.Nodes (R.Element);
                  Col : Positive := 1;
               begin
                  for Idx of Row_Node.Children loop
                     if Idx > 0 and then Self.Doc.Nodes (Idx).Kind = Element_Node
                       and then To_String (Self.Doc.Nodes (Idx).Tag_Name) in "td" | "th"
                     then
                        declare
                           S  : constant Resolved_Style := Element_Style (C, Idx, R.Style);
                           CS : Positive :=
                             Positive'Max (1, Span_Attribute (Idx, "colspan"));
                           RS_Attr : constant Integer := Span_Attribute (Idx, "rowspan");
                           RS : constant Positive :=
                             Positive'Min
                               (Row_Count - RI + 1,
                                (if RS_Attr = 0 then Row_Count - RI + 1
                                 else Positive'Max (1, RS_Attr)));
                        begin
                           while Col <= Max_Cols and then not Free_At (RI, Col, 1) loop
                              Col := Col + 1;
                           end loop;
                           --  A span runs to the first column taken or
                           --  the last there is.
                           if Col <= Max_Cols then
                              declare
                                 Fits : Positive := 1;
                              begin
                                 while Fits < CS and then Free_At (RI, Col + Fits, 1) loop
                                    Fits := Fits + 1;
                                 end loop;
                                 CS := Fits;
                              end;
                           end if;
                           if S.Display /= Display_None and then Col + CS - 1 <= Max_Cols then
                              for RR in RI .. RI + RS - 1 loop
                                 for CC in Col .. Col + CS - 1 loop
                                    Taken (RR, CC) := True;
                                 end loop;
                              end loop;
                              Cells.Append
                                (Table_Cell'
                                   (Element     => Idx,
                                    Row_Element => R.Element,
                                    Row_Style   => R.Style,
                                    Style       => S,
                                    Row         => RI,
                                    Col         => Col,
                                    Row_Span    => RS,
                                    Col_Span    => CS,
                                    others      => <>));
                              Col := Col + CS;
                           end if;
                        end;
                     end if;
                  end loop;
               end;
            end loop;
            Free (Grid);
         exception
            when others =>
               Free (Grid);
               raise;
         end;
      end;

      T.Row_Count := Rows.Length;
      for C of Cells loop
         T.Col_Count := Natural'Max (T.Col_Count, C.Col + C.Col_Span - 1);
      end loop;
      --  Collapsed borders leave no spacing (CSS 2.1 17.6.2).
      if not T.Collapse and then not Cells.Is_Empty
        and then Style.Border_Spacing /= No_Dashes
      then
         declare
            function To_Px (I : Positive) return Pixel_Type is
              (Pixel_Type'Max
                 (0.0, Local_Length_To_Px
                         (C, Dash_At (Style.Border_Spacing, I), 0.0,
                          Local_Font_Size_Px (C, Style))));
         begin
            T.Gap_X := To_Px (1);
            T.Gap_Y := To_Px (Dash_Count (Style.Border_Spacing));
         end;
      end if;
      T.Sizes := new Table_Sizes
        (Cols => Natural'Max (1, T.Col_Count), Rows => Natural'Max (1, T.Row_Count));
      Find_Column_Gaps (T);
      T.Top := Y;
   end Collect_Table;

   procedure Find_Column_Gaps (T : in out Table_State) is
      Gap : Layout_Util.Pixel_Array renames T.Sizes.Col_Gap.Data.all;
   begin
      for C of T.Cells loop
         Gap (C.Col) := T.Gap_X;
         if C.Col + C.Col_Span <= T.Col_Count then
            Gap (C.Col + C.Col_Span) := T.Gap_X;
         end if;
      end loop;
      T.Gaps_W := T.Gap_X;
      for G of Gap loop
         T.Gaps_W := T.Gaps_W + G;
      end loop;
   end Find_Column_Gaps;

   function Span_Gaps (T : Table_State; C : Table_Cell) return Pixel_Type is
      Gaps : Pixel_Type := 0.0;
   begin
      for K in C.Col + 1 .. C.Col + C.Col_Span - 1 loop
         Gaps := Gaps + T.Sizes.Col_Gap.Data (K);
      end loop;
      return Gaps;
   end Span_Gaps;

   procedure Widen
     (Cols : in out Layout_Util.Pixel_Array; Gaps : Pixel_Type;
      C    : Table_Cell; Need : Pixel_Type)
   is
      Have : Pixel_Type := Gaps;
   begin
      for K in C.Col .. C.Col + C.Col_Span - 1 loop
         Have := Have + Cols (K);
      end loop;
      if Need > Have then
         for K in C.Col .. C.Col + C.Col_Span - 1 loop
            Cols (K) := Cols (K) + (Need - Have) / Pixel_Type (C.Col_Span);
         end loop;
      end if;
   end Widen;

   function Cell_X (T : Table_State; C : Table_Cell) return Pixel_Type is
     (T.Sizes.Col_X.Data (if T.RTL then C.Col + C.Col_Span - 1 else C.Col));

   function Span_Width (T : Table_State; C : Table_Cell) return Pixel_Type is
      Col_W : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
      W     : Pixel_Type := Span_Gaps (T, C);
   begin
      for K in C.Col .. C.Col + C.Col_Span - 1 loop
         W := W + Col_W (K);
      end loop;
      return W;
   end Span_Width;

   --  A cell's padding and border, its border half the collapsed lines
   --  beside it where borders collapse.
   function Cell_Insets
     (Ctx : Layout_Context; T : Table_State; C : Table_Cell) return Edge_Pixels is
     (if not T.Collapse then Box_Insets (Ctx, C.Style, T.Pct_Base)
      else
        (declare
           Pad : constant Edge_Pixels :=
             Resolve_Box_Edges (Ctx, C.Style.Padding, C.Style, T.Pct_Base);
         begin
           (Top    => Pad.Top + C.Half.Top,
            Right  => Pad.Right + C.Half.Right,
            Bottom => Pad.Bottom + C.Half.Bottom,
            Left   => Pad.Left + C.Half.Left)));

   procedure Declare_Cell_Width (Ctx : Layout_Context; T : in out Table_State; CI : Positive) is
      C        : Table_Cell renames T.Cells (CI);
      Declared : Flag_Array renames T.Sizes.Declared.Data.all;
      Pct_Col  : Flag_Array renames T.Sizes.Pct_Col.Data.all;
      Pct      : constant Boolean :=
        C.Style.Width.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (C.Style.Width.Size);
      --  A percentage, of the table's width without its spacing (CSS
      --  Tables 3 3.9.3), sizes the cell's border box, as Chromium has
      --  it; a length, the box box-sizing names.
      Of_W     : constant Pixel_Type :=
        Pixel_Type'Max (0.0, T.Pct_Base - T.Gaps_W);
      Decl     : Pixel_Type :=
        Box_Px (Ctx, C.Style.Width, Of_W, C.Style, Across (Cell_Insets (Ctx, T, C)),
                Border_Box => Pct);
   begin
      if Decl /= Pixel_Type'Last then
         if Pct then
            Decl := Decl + Span_Gaps (T, C);
         else
            C.Min_W := Pixel_Type'Max (C.Min_W, Pixel_Type'Min (Decl, C.Max_W));
         end if;
         C.Max_W := Pixel_Type'Max (C.Min_W, Decl);
         if C.Col_Span = 1 then
            Declared (C.Col) := True;
            Pct_Col (C.Col) := Pct_Col (C.Col) or else Pct;
         end if;
      end if;
   end Declare_Cell_Width;

   procedure Share_Columns (T : in out Table_State) is
      Col_Count : constant Natural := T.Col_Count;
      Col_Min   : Layout_Util.Pixel_Array renames T.Sizes.Col_Min.Data.all;
      Col_Max   : Layout_Util.Pixel_Array renames T.Sizes.Col_Max.Data.all;
      Col_W     : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
      Declared  : Flag_Array renames T.Sizes.Declared.Data.all;
      Pct_Col   : Flag_Array renames T.Sizes.Pct_Col.Data.all;
      Sum_Min, Sum_Max : Pixel_Type := 0.0;
   begin
      for Pass in 1 .. 2 loop
         for C of T.Cells loop
            if (Pass = 1) = (C.Col_Span = 1) then
               Widen (Col_Min, Span_Gaps (T, C), C, C.Min_W);
               Widen (Col_Max, Span_Gaps (T, C), C, C.Max_W);
            end if;
         end loop;
      end loop;

      for K in 1 .. Col_Count loop
         Col_Max (K) := Pixel_Type'Max (Col_Max (K), Col_Min (K));
         Sum_Min := Sum_Min + Col_Min (K);
         Sum_Max := Sum_Max + Col_Max (K);
      end loop;

      declare
         Gaps  : constant Pixel_Type := T.Gaps_W;
         Space : Pixel_Type;
      begin
         T.Used_W :=
           (if T.Measuring
            then Pixel_Type'Max (Sum_Min + Gaps, Pixel_Type'Min (T.Avail, Sum_Max + Gaps))
            else Pixel_Type'Max (Sum_Min + Gaps, T.Avail));
         Space := T.Used_W - Gaps;
         declare
            --  What the columns that take the room left over want.
            All_Declared : constant Boolean :=
              (for all K in 1 .. Col_Count => Declared (K));
            Grow_Max : Pixel_Type := 0.0;
            Grow_N   : Natural := 0;
         begin
            for K in 1 .. Col_Count loop
               if All_Declared or else not Declared (K) then
                  Grow_Max := Grow_Max + Col_Max (K);
                  Grow_N := Grow_N + 1;
               end if;
            end loop;
            if Space >= Sum_Max then
               for K in 1 .. Col_Count loop
                  Col_W (K) :=
                    (if not All_Declared and then Declared (K) then Col_Max (K)
                     elsif Grow_Max > 0.0
                     then Col_Max (K) + (Space - Sum_Max) * Col_Max (K) / Grow_Max
                     else Col_Max (K) + (Space - Sum_Max) / Pixel_Type (Grow_N));
               end loop;
            else
               --  Each column from its minimum toward what it
               --  wants, as far as the room goes: those of a
               --  declared length first, then those of a
               --  percentage, then the rest, each group sharing
               --  by what it still wants.
               declare
                  Left_Over : Pixel_Type := Space - Sum_Min;

                  function In_Phase (K : Positive; Phase : Positive) return Boolean is
                    (case Phase is
                        when 1      => Declared (K) and then not Pct_Col (K),
                        when 2      => Pct_Col (K),
                        when others => not Declared (K));
               begin
                  for K in 1 .. Col_Count loop
                     Col_W (K) := Col_Min (K);
                  end loop;
                  for Phase in 1 .. 3 loop
                     declare
                        Want : Pixel_Type := 0.0;
                     begin
                        for K in 1 .. Col_Count loop
                           if In_Phase (K, Phase) then
                              Want := Want + (Col_Max (K) - Col_W (K));
                           end if;
                        end loop;
                        if Want > 0.0 and then Left_Over > 0.0 then
                           declare
                              Share : constant Pixel_Type :=
                                (if Left_Over >= Want then 1.0 else Left_Over / Want);
                           begin
                              for K in 1 .. Col_Count loop
                                 if In_Phase (K, Phase) then
                                    Col_W (K) := Col_W (K) + (Col_Max (K) - Col_W (K)) * Share;
                                 end if;
                              end loop;
                              Left_Over := Left_Over - Pixel_Type'Min (Left_Over, Want);
                           end;
                        end if;
                     end;
                  end loop;
               end;
            end if;
         end;
      end;
   end Share_Columns;

   procedure Start_Rows (C : Layout_Context; T : in out Table_State) is
      Col_W : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
      Col_X : Layout_Util.Pixel_Array renames T.Sizes.Col_X.Data.all;
      Gap   : Layout_Util.Pixel_Array renames T.Sizes.Col_Gap.Data.all;
      Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
   begin
      if T.RTL and then T.Col_Count > 0 then
         Col_X (1) := T.Left + T.Grid_In.Left + T.Used_W - T.Gap_X - Col_W (1);
         for K in 2 .. T.Col_Count loop
            Col_X (K) := Col_X (K - 1) - Gap (K) - Col_W (K);
         end loop;
      else
         Col_X (1) := T.Left + T.Grid_In.Left + T.Gap_X;
         for K in 2 .. T.Col_Count loop
            Col_X (K) := Col_X (K - 1) + Col_W (K - 1) + Gap (K);
         end loop;
      end if;

      --  Rows as tall as their cells, a declared row height at
      --  least; a spanning cell grows its last row.
      for RI in 1 .. T.Row_Count loop
         declare
            D : constant Pixel_Type :=
              Declared_Px (C, T.Rows (RI).Style.Height, 0.0, T.Rows (RI).Style);
         begin
            if D /= Pixel_Type'Last then
               Row_H (RI) := D;
               T.Sizes.Row_Set.Data (RI) := True;
            end if;
         end;
      end loop;
   end Start_Rows;

   procedure Fit_Cell_Rows (Ctx : Layout_Context; T : in out Table_State; CI : Positive) is
      C    : Table_Cell renames T.Cells (CI);
      Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
      --  In quirks mode a cell's height is its border box's, as
      --  Chromium has it.
      Decl : constant Pixel_Type :=
        Box_Px
          (Ctx, C.Style.Height, 0.0, C.Style, Down (Cell_Insets (Ctx, T, C)),
           Border_Box => Ctx.View.all.Doc.Mode = Quirks);
      Last : constant Positive := C.Row + C.Row_Span - 1;
      Have : constant Pixel_Type := Rows_Height (T, C.Row, Last);
   begin
      if C.Row_Span = 1 and then Decl /= Pixel_Type'Last then
         T.Sizes.Row_Set.Data (C.Row) := True;
      end if;
      declare
         Need : constant Pixel_Type :=
           Pixel_Type'Max
             (C.Content_H, (if Decl = Pixel_Type'Last then 0.0 else Decl));
      begin
         if Need > Have then
            Row_H (Last) := Row_H (Last) + Need - Have;
         end if;
      end;
   end Fit_Cell_Rows;

   function Rows_Height (T : Table_State; First, Last : Positive) return Pixel_Type is
      H : Pixel_Type := T.Gap_Y * Pixel_Type (Last - First);
   begin
      for R in First .. Last loop
         H := H + T.Sizes.Row_H.Data (R);
      end loop;
      return H;
   end Rows_Height;

   function Group_Height (C : Layout_Context; T : Table_State; R : Positive) return Pixel_Type is
      Group : constant Natural := T.Rows (R).Group;
   begin
      return
        (if Group = 0 or else (T.Room = 0.0 and then Is_Percentage (T.Groups (Group).Style.Height))
         then Pixel_Type'Last
         else Declared_Px (C, T.Groups (Group).Style.Height, T.Room, T.Groups (Group).Style));
   end Group_Height;

   procedure Find_Room (C : Layout_Context; T : in out Table_State) is
   begin
      T.Least_H := Pixel_Type'Max (0.0, Pixel_Type'Max (C.Block_Def_H, C.Block_Min_H));
      T.Room := Pixel_Type'Max (0.0, T.Least_H - Down (T.Grid_In) - 2.0 * T.Gap_Y);
      for R in 1 .. T.Row_Count loop
         T.Sizes.Row_Of.Data (R) :=
           (declare
              H : constant Pixel_Type := Group_Height (C, T, R);
            begin
              (if H /= Pixel_Type'Last then H elsif T.Room > 0.0 then T.Room else -1.0));
      end loop;
   end Find_Room;

   procedure Grow_Rows
     (T : in out Table_State; First, Last : Positive; Height : Pixel_Type)
   is
      Row_H   : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
      Want    : Layout_Util.Pixel_Array renames T.Sizes.Row_Want.Data.all;
      Is_Set  : Flag_Array renames T.Sizes.Row_Set.Data.all;
      Extra   : Pixel_Type := Height - Rows_Height (T, First, Last);
      Lack    : Pixel_Type := 0.0;
      All_H, Auto_H : Pixel_Type := 0.0;
      Auto_N  : Natural := 0;
   begin
      if Extra <= 0.0 then
         return;
      end if;
      for R in First .. Last loop
         Lack := Lack + Pixel_Type'Max (0.0, Want (R) - Row_H (R));
      end loop;
      for R in First .. Last loop
         Row_H (R) := Row_H (R)
           + Pixel_Type'Max (0.0, Want (R) - Row_H (R))
             * (if Extra >= Lack then 1.0 else Extra / Lack);
         All_H := All_H + Row_H (R);
         if not Is_Set (R) then
            Auto_H := Auto_H + Row_H (R);
            Auto_N := Auto_N + 1;
         end if;
      end loop;
      Extra := Pixel_Type'Max (0.0, Extra - Lack);
      for R in First .. Last loop
         Row_H (R) := Row_H (R)
           + Extra
             * (if Auto_N > 0 and then Is_Set (R) then 0.0
                elsif Auto_H > 0.0 then Row_H (R) / Auto_H
                elsif Auto_N > 0 then 1.0 / Pixel_Type (Auto_N)
                elsif All_H > 0.0 then Row_H (R) / All_H
                else 1.0 / Pixel_Type (Last - First + 1));
      end loop;
   end Grow_Rows;

   procedure Distribute_Height (C : Layout_Context; T : in out Table_State) is
      Want   : Layout_Util.Pixel_Array renames T.Sizes.Row_Want.Data.all;
      Row_Of : Layout_Util.Pixel_Array renames T.Sizes.Row_Of.Data.all;
      Is_Set : Flag_Array renames T.Sizes.Row_Set.Data.all;

      --  Row R asks for H, a percentage's height.
      procedure Ask (R : Positive; H : Pixel_Type) is
      begin
         Want (R) := Pixel_Type'Max (Want (R), H);
         Is_Set (R) := True;
      end Ask;

      Left  : Pixel_Type;
      First : Positive := 1;
      Last  : Natural;
      Next  : Positive := 1;
   begin
      if T.Row_Count = 0 or else (T.Room = 0.0 and then T.Groups.Is_Empty) then
         return;
      end if;
      Left := Pixel_Type'Max (0.0, T.Room - Rows_Height (T, 1, T.Row_Count));
      while First <= T.Row_Count loop
         Last := First;
         while Last < T.Row_Count and then T.Rows (Last + 1).Group = T.Rows (First).Group loop
            Last := Last + 1;
         end loop;
         declare
            Decl : constant Boolean := Group_Height (C, T, First) /= Pixel_Type'Last;
            Had  : constant Pixel_Type := Rows_Height (T, First, Last);
            Of_H : constant Pixel_Type :=
              (if Decl and then Is_Percentage (T.Groups (T.Rows (First).Group).Style.Height)
               then Pixel_Type'Min (Row_Of (First), Had + Left)
               else Row_Of (First));
         begin
            Row_Of (First .. Last) := [others => Of_H];
            for R in First .. Last loop
               if Of_H >= 0.0 and then Is_Percentage (T.Rows (R).Style.Height) then
                  Ask (R, Declared_Px (C, T.Rows (R).Style.Height, Of_H, T.Rows (R).Style));
               end if;
            end loop;
            --  The cells are in their rows' order.
            while Next <= Natural (T.Cells.Length) and then T.Cells (Next).Row <= Last loop
               declare
                  Cell : Table_Cell renames T.Cells (Next);
               begin
                  if Of_H >= 0.0 and then Cell.Row_Span = 1
                    and then Is_Percentage (Cell.Style.Height)
                  then
                     Ask (Cell.Row,
                          Box_Px (C, Cell.Style.Height, Of_H, Cell.Style,
                                  Down (Cell_Insets (C, T, Cell)), Border_Box => True));
                  end if;
               end;
               Next := Next + 1;
            end loop;
            if Decl then
               Grow_Rows (T, First, Last, Of_H);
               Left := Pixel_Type'Max (0.0, Left - Pixel_Type'Max (0.0, Of_H - Had));
               for R in First .. Last loop
                  Is_Set (R) := True;
                  Want (R) := 0.0;
               end loop;
            end if;
         end;
         First := Last + 1;
      end loop;
      Grow_Rows (T, 1, T.Row_Count, T.Room);
   end Distribute_Height;

   procedure Place_Rows (C : Layout_Context; T : in out Table_State) is
      Result : Document_Layout renames C.Result.all;
      Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
      Row_Y : Layout_Util.Pixel_Array renames T.Sizes.Row_Y.Data.all;
   begin
      Row_Y (1) := T.Top + T.Grid_In.Top + T.Gap_Y;
      for RI in 2 .. T.Row_Count loop
         Row_Y (RI) := Row_Y (RI - 1) + Row_H (RI - 1) + T.Gap_Y;
      end loop;

      for RI in 1 .. T.Row_Count loop
         declare
            S : constant Resolved_Style := T.Rows (RI).Style;
         begin
            if S.Background_Color /= Default_Background
              or else S.Background_Image /= Default_Background_Image
            then
               declare
                  It : Item :=
                    Make_Panel
                      (Any_Part,
                       (T.Left + T.Grid_In.Left + T.Gap_X, Row_Y (RI),
                        Pixel_Type'Max (0.0, T.Used_W - 2.0 * T.Gap_X), Row_H (RI)),
                       0);
               begin
                  It.Has_Style_Override := True;
                  It.Style_Override := Intern_Used (Panel_Style (S, Zero_Edges));
                  Result.Items.Append (It);
               end;
            end if;
         end;
      end loop;
   end Place_Rows;

   procedure Stretch_Cell
     (Ctx : Layout_Context; T : Table_State; CI : Positive; Down : out Pixel_Type)
   is
      C         : Table_Cell renames T.Cells (CI);
      Mark      : Natural renames T.Mark;
      Link_Mark : Natural renames T.Link_Mark;
      Result : Document_Layout renames Ctx.Result.all;
      H    : constant Pixel_Type := Cell_Box (T, CI).Height;
      Off  : constant Pixel_Type :=
        (case C.Style.Vertical_Align is
            when VA_Middle => (H - C.Content_H) / 2.0,
            when VA_Bottom | VA_Text_Bottom => H - C.Content_H,
            when others => 0.0);
   begin
      Down := Pixel_Type'Max (0.0, Off);
      if Natural (Result.Items.Length) > Mark then
         Result.Items.Reference (Mark + 1).Geometry := Cell_Box (T, CI);
         for K in Mark + 2 .. Natural (Result.Items.Length) loop
            Result.Items.Reference (K).Geometry.Y :=
              Result.Items (K).Geometry.Y + Down;
         end loop;
         for K in Link_Mark + 1 .. Natural (Result.Links.Length) loop
            Result.Links.Reference (K).Geometry.Y :=
              Result.Links (K).Geometry.Y + Down;
         end loop;
      end if;
   end Stretch_Cell;

   function Cell_Box (T : Table_State; CI : Positive) return Rectangle is
      C     : Table_Cell renames T.Cells (CI);
      Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
      Row_Y : Layout_Util.Pixel_Array renames T.Sizes.Row_Y.Data.all;
      Last  : constant Positive := C.Row + C.Row_Span - 1;
   begin
      return (Cell_X (T, C), Row_Y (C.Row), Span_Width (T, C),
              Row_Y (Last) + Row_H (Last) - Row_Y (C.Row));
   end Cell_Box;

   function Cell_Base_Box (C : Layout_Context; T : Table_State; CI : Positive) return Rectangle is
     (if Natural (C.Result.Items.Length) > T.Mark then C.Result.Items (T.Mark + 1).Geometry
      elsif C.Item_Stood and then C.Item_Emits then Cell_Box (T, CI)
      else T.Box);

   function Element_Source (Element : Positive) return Item_Source is
     ((Element => Element, First => 1, Last => 1, others => <>));

   function Caption_Margins
     (C : Layout_Context; Idx : Positive; Style : Resolved_Style; Used_W : Pixel_Type)
     return Edge_Pixels
   is
      S : constant Resolved_Style := Element_Style (C, Idx, Style);
   begin
      return Resolve_Margin_Edges (C, S.Margin, S, Used_W);
   end Caption_Margins;

   --  Ranks of border styles of one width (CSS 2.1 17.6.2.1, rule 3).
   function Style_Rank (K : Border_Style_Kind) return Natural is
     (case K is
         when Double     => 8,
         when Solid      => 7,
         when Dashed     => 6,
         when Dotted     => 5,
         when Ridge      => 4,
         when Outset     => 3,
         when Groove     => 2,
         when Inset      => 1,
         when None_Style | Hidden => 0);

   --  A takes the segment from B, which met it first (CSS 2.1
   --  17.6.2.1): hidden wins, none loses, then the wider, then the
   --  higher ranked style; on a tie the first stands.
   function Beats (A, B : Edge_Choice) return Boolean is
     (B.Kind /= Hidden
      and then (A.Kind = Hidden
                or else (A.Kind /= None_Style
                         and then (B.Kind = None_Style
                                   or else A.Width > B.Width
                                   or else (A.Width = B.Width
                                            and then Style_Rank (A.Kind) > Style_Rank (B.Kind))))));

   --  Side E of style S's border as a choice. In the collapsing model
   --  inset is ridge and outset groove (CSS 2.1 17.6.3).
   function Side_Choice (C : Layout_Context; S : Resolved_Style; E : Edge) return Edge_Choice is
      Given : constant Border_Style_Kind :=
        (case S.Border_Style.Kind is
            when Gap_Uniform => S.Border_Style.All_Edges,
            when Per_Edge    => S.Border_Style.Edges (E));
      Kind  : constant Border_Style_Kind :=
        (case Given is
            when Inset  => Ridge,
            when Outset => Groove,
            when others => Given);
      Width : constant Length_Value :=
        (case S.Border_Width.Kind is
            when Gap_Uniform => S.Border_Width.All_Edges,
            when Per_Edge    => S.Border_Width.Edges (E));
   begin
      return
        (Width   =>
           (if Kind in None_Style | Hidden then 0.0
            else Pixel_Type'Max
                   (0.0, Local_Length_To_Px (C, Width, 0.0, Local_Font_Size_Px (C, S)))),
         Kind    => Kind,
         Color   =>
           (case S.Border_Color.Kind is
               when Gap_Uniform => S.Border_Color.All_Edges,
               when Per_Edge    => S.Border_Color.Edges (E)),
         Text    => S.Color,
         Opacity => S.Opacity,
         Visible => not Is_Unseen (S));
   end Side_Choice;

   procedure Collapse_Edges
     (C : in out Layout_Context; T : in out Table_State; Style : Resolved_Style;
      Emit : Boolean)
   is
      Own   : constant Boolean := Style.Display in Table | Inline_Table;
      Cols  : constant Natural := T.Col_Count;
      Rows  : constant Natural := T.Row_Count;
      Size  : constant Positive := Positive'Max (1, Cols);
      Start : constant Edge := (if T.RTL then Right else Left);
      Ends  : constant Edge := (if T.RTL then Left else Right);
      None  : constant Edge_Choice := (others => <>);

      --  A row as runs of columns one cell holds, or none (0): run I
      --  starts at column First (I), Owner (I) holds it, and the vertical
      --  line at its start is V (I) wide; End_V is the grid's last line.
      --  Up is the row above the line being read, Down the row below.
      Up_First_H, Up_Owner_H, Down_First_H, Down_Owner_H : Heap_Indices.Holder (1, Size);
      Up_First   : Index_Array renames Up_First_H.Data.all;
      Up_Owner   : Index_Array renames Up_Owner_H.Data.all;
      Down_First : Index_Array renames Down_First_H.Data.all;
      Down_Owner : Index_Array renames Down_Owner_H.Data.all;
      Up_V_H, Down_V_H : Heap_Pixels.Holder (1, Size);
      Up_V       : Layout_Util.Pixel_Array renames Up_V_H.Data.all;
      Down_V     : Layout_Util.Pixel_Array renames Down_V_H.Data.all;
      Up_N, Down_N : Natural := 0;
      Up_End_V, Down_End_V : Pixel_Type := 0.0;

      --  The cells reaching past the row read last, and those holding the
      --  row being read, each in column order.
      Spanning_H, Holding_H : Heap_Indices.Holder (1, Size);
      Spanning   : Index_Array renames Spanning_H.Data.all;
      Holding    : Index_Array renames Holding_H.Data.all;
      Spanning_N : Natural := 0;
      Next       : Positive := 1;

      --  Drawn: each vertical line's open run, where it started, the row
      --  it was last met in, and the lines open now and after this row.
      Run_H     : Heap_Edge_Choices.Holder (1, Size + 1);
      Run       : Edge_Choice_Array renames Run_H.Data.all;
      Run_Top_H : Heap_Pixels.Holder (1, Size + 1);
      Run_Top   : Layout_Util.Pixel_Array renames Run_Top_H.Data.all;
      Is_Open_H : Heap_Flags.Holder (1, Size + 1);
      Is_Open   : Flag_Array renames Is_Open_H.Data.all;
      Seen_H, Open_H, Now_Open_H : Heap_Indices.Holder (1, Size + 1);
      Seen      : Index_Array renames Seen_H.Data.all;
      Open      : Index_Array renames Open_H.Data.all;
      Now_Open  : Index_Array renames Now_Open_H.Data.all;
      Open_N    : Natural := 0;

      --  Half the widest border on each edge of the grid, in any row.
      Spill : Edge_Pixels := Zero_Edges;

      procedure Offer (Win : in out Edge_Choice; S : Resolved_Style; E : Edge) is
         Cand : constant Edge_Choice := Side_Choice (C, S, E);
      begin
         if Beats (Cand, Win) then
            Win := Cand;
         end if;
      end Offer;

      function Width_Of (W : Edge_Choice) return Pixel_Type is
        (if W.Kind in None_Style | Hidden then 0.0 else W.Width);

      --  Side E of P at least V.
      procedure Widen_Side (P : in out Edge_Pixels; E : Edge; V : Pixel_Type) is
      begin
         case E is
            when Top    => P.Top := Pixel_Type'Max (P.Top, V);
            when Right  => P.Right := Pixel_Type'Max (P.Right, V);
            when Bottom => P.Bottom := Pixel_Type'Max (P.Bottom, V);
            when Left   => P.Left := Pixel_Type'Max (P.Left, V);
         end case;
      end Widen_Side;

      function Group_Of (R : Natural) return Natural is
        (if R in 1 .. Rows then T.Rows (R).Group else 0);

      function Last_Col (First : Index_Array; N, I : Positive) return Positive is
        (if I < N then First (I + 1) - 1 else Cols);

      --  Line K's x: the start edge of column K, or the end of the last.
      function Line_X (K : Positive) return Pixel_Type is
         Col_X : Layout_Util.Pixel_Array renames T.Sizes.Col_X.Data.all;
         Col_W : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
      begin
         if K <= Cols then
            return (if T.RTL then Col_X (K) + Col_W (K) else Col_X (K));
         else
            return (if T.RTL then Col_X (Cols) else Col_X (Cols) + Col_W (Cols));
         end if;
      end Line_X;

      function Row_Top (R : Positive) return Pixel_Type is
        (if R <= Rows then T.Sizes.Row_Y.Data (R)
         else T.Sizes.Row_Y.Data (Rows) + T.Sizes.Row_H.Data (Rows));

      --  The width of line K in a row of N runs.
      function V_At
        (First : Index_Array; V : Layout_Util.Pixel_Array; N : Natural; End_V : Pixel_Type;
         K : Positive) return Pixel_Type
      is
         Lo : Positive := 1;
         Hi : Natural := N;
      begin
         if K > Cols then
            return (if N = 0 then 0.0 else End_V);
         end if;
         while Lo <= Hi loop
            declare
               Mid : constant Positive := (Lo + Hi) / 2;
            begin
               if First (Mid) = K then
                  return V (Mid);
               elsif First (Mid) < K then
                  Lo := Mid + 1;
               else
                  Hi := Mid - 1;
               end if;
            end;
         end loop;
         return 0.0;
      end V_At;

      --  A run of W's border, drawn as side Side of Box.
      procedure Draw (Box : Rectangle; W : Edge_Choice; Side : Edge) is
         S  : Resolved_Style;
         It : Item := Make_Panel (Any_Part, Box, 0);
      begin
         if not W.Visible or else Width_Of (W) <= 0.0 then
            return;
         end if;
         S.Color := W.Text;
         S.Opacity := W.Opacity;
         S.Border_Width :=
           (Kind  => Per_Edge,
            Edges => [for E in Edge =>
                        (if E = Side then Pixels_As_Length (W.Width) else Zero_Length)]);
         S.Border_Style :=
           (Kind  => Per_Edge,
            Edges => [for E in Edge => (if E = Side then W.Kind else None_Style)]);
         S.Border_Color := (Kind => Gap_Uniform, All_Edges => W.Color);
         It.Has_Style_Override := True;
         It.Style_Override := Intern_Used (S);
         C.Result.Items.Append (It);
      end Draw;

      --  Line K's open vertical run drawn, ending at Y.
      procedure Close_Run (K : Positive; Y : Pixel_Type) is
         W : constant Pixel_Type := Width_Of (Run (K));
      begin
         Draw ((Line_X (K) - W / 2.0, Run_Top (K), W, Y - Run_Top (K)), Run (K), Left);
         Is_Open (K) := False;
      end Close_Run;

      --  Row R's runs in Down, from the cells reaching into it and those
      --  starting in it; the cells reaching past it in Spanning.
      procedure Read_Row (R : Positive) is
         N    : Natural := 0;
         I    : Positive := 1;
         Col  : Positive := 1;

         function Last_Row (CI : Positive) return Positive is
           (T.Cells (CI).Row + T.Cells (CI).Row_Span - 1);
      begin
         --  Cells reaching into R and those starting there never share
         --  a column: merged in column order.
         loop
            while I <= Spanning_N and then Last_Row (Spanning (I)) < R loop
               I := I + 1;
            end loop;
            declare
               Have_Old : constant Boolean := I <= Spanning_N;
               Have_New : constant Boolean :=
                 Next <= Natural (T.Cells.Length) and then T.Cells (Next).Row = R;
            begin
               exit when not Have_Old and then not Have_New;
               N := N + 1;
               if Have_Old
                 and then (not Have_New or else T.Cells (Spanning (I)).Col < T.Cells (Next).Col)
               then
                  Holding (N) := Spanning (I);
                  I := I + 1;
               else
                  Holding (N) := Next;
                  Next := Next + 1;
               end if;
            end;
         end loop;

         Down_N := 0;
         for H in 1 .. N loop
            if T.Cells (Holding (H)).Col > Col then
               Down_N := Down_N + 1;
               Down_First (Down_N) := Col;
               Down_Owner (Down_N) := 0;
            end if;
            Down_N := Down_N + 1;
            Down_First (Down_N) := T.Cells (Holding (H)).Col;
            Down_Owner (Down_N) := Holding (H);
            Col := T.Cells (Holding (H)).Col + T.Cells (Holding (H)).Col_Span;
         end loop;
         if Col <= Cols then
            Down_N := Down_N + 1;
            Down_First (Down_N) := Col;
            Down_Owner (Down_N) := 0;
         end if;

         Spanning_N := 0;
         for H in 1 .. N loop
            if Last_Row (Holding (H)) > R then
               Spanning_N := Spanning_N + 1;
               Spanning (Spanning_N) := Holding (H);
            end if;
         end loop;
         Add_Work (C, N + 1);
      end Read_Row;

      --  The border vertical line K takes in row R, between cells S and
      --  E (0 for none), at the grid's edges the row's, its group's and
      --  the table's too.
      function Vertical_Choice (R, K : Positive; S, E : Natural) return Edge_Choice is
         Win : Edge_Choice := None;
      begin
         if S /= 0 then
            Offer (Win, T.Cells (S).Style, Ends);
         end if;
         if E /= 0 then
            Offer (Win, T.Cells (E).Style, Start);
         end if;
         if K = 1 or else K = Cols + 1 then
            declare
               Side : constant Edge := (if K = 1 then Start else Ends);
            begin
               Offer (Win, T.Rows (R).Style, Side);
               if Group_Of (R) /= 0 then
                  Offer (Win, T.Groups (Group_Of (R)).Style, Side);
               end if;
               if Own then
                  Offer (Win, Style, Side);
               end if;
            end;
         end if;
         return Win;
      end Vertical_Choice;

      --  Line K of row R takes Win: its cells' halves, the grid's, and
      --  drawn, its run.
      procedure Take_Vertical (R, K : Positive; S, E : Natural; Win : Edge_Choice; Now_N : in out Natural) is
         Half : constant Pixel_Type := Width_Of (Win) / 2.0;
      begin
         if S /= 0 then
            Widen_Side (T.Cells (S).Half, Ends, Half);
         end if;
         if E /= 0 then
            Widen_Side (T.Cells (E).Half, Start, Half);
         end if;
         --  The table's start and end edges are its first row's (CSS
         --  2.1 17.6.2); wider ones below spill past them.
         if K = 1 or else K = Cols + 1 then
            Widen_Side (Spill, (if K = 1 then Start else Ends), Half);
            if R = 1 then
               Widen_Side (T.Grid_In, (if K = 1 then Start else Ends), Half);
            end if;
         end if;
         if Emit then
            Seen (K) := R;
            if Is_Open (K) and then Run (K) = Win then
               Now_N := Now_N + 1;
               Now_Open (Now_N) := K;
            else
               if Is_Open (K) then
                  Close_Run (K, Row_Top (R));
               end if;
               if Win.Visible and then Width_Of (Win) > 0.0 then
                  Is_Open (K) := True;
                  Run (K) := Win;
                  Run_Top (K) := Row_Top (R);
                  Now_N := Now_N + 1;
                  Now_Open (Now_N) := K;
               end if;
            end if;
         end if;
      end Take_Vertical;

      --  The vertical lines through row R, at its runs' starts and its end.
      procedure Vertical (R : Positive) is
         Now_N : Natural := 0;
      begin
         for I in 1 .. Down_N loop
            declare
               S   : constant Natural := (if I > 1 then Down_Owner (I - 1) else 0);
               Win : constant Edge_Choice :=
                 Vertical_Choice (R, Down_First (I), S, Down_Owner (I));
            begin
               Down_V (I) := Width_Of (Win);
               Take_Vertical (R, Down_First (I), S, Down_Owner (I), Win, Now_N);
            end;
         end loop;
         declare
            Win : constant Edge_Choice := Vertical_Choice (R, Cols + 1, Down_Owner (Down_N), 0);
         begin
            Down_End_V := Width_Of (Win);
            Take_Vertical (R, Cols + 1, Down_Owner (Down_N), 0, Win, Now_N);
         end;
         if Emit then
            --  Lines open above and met nowhere in this row end here.
            for J in 1 .. Open_N loop
               if Seen (Open (J)) /= R and then Is_Open (Open (J)) then
                  Close_Run (Open (J), Row_Top (R));
               end if;
            end loop;
            Open (1 .. Now_N) := Now_Open (1 .. Now_N);
            Open_N := Now_N;
         end if;
         Add_Work (C, Down_N + 1);
      end Vertical;

      --  The horizontal line above row R (below the last for Rows + 1),
      --  in segments over which the cells above and below stay the same.
      procedure Horizontal (R : Positive) is
         Y      : constant Pixel_Type := (if Emit then Row_Top (R) else 0.0);
         Col    : Positive := 1;
         I, J   : Positive := 1;
         Held_Open : Boolean := False;
         Held   : Edge_Choice;
         X1, X2 : Pixel_Type := 0.0;
         First, Last : Positive := 1;
         Segments : Natural := 0;

         --  The widest vertical line meeting line R at line K.
         function Junction (K : Positive) return Pixel_Type is
           (Pixel_Type'Max
              ((if R > 1 then V_At (Up_First, Up_V, Up_N, Up_End_V, K) else 0.0),
               (if R <= Rows then V_At (Down_First, Down_V, Down_N, Down_End_V, K) else 0.0)));

         procedure Flush is
            W     : constant Pixel_Type := Width_Of (Held);
            Lo    : constant Positive := (if T.RTL then Last + 1 else First);
            Hi    : constant Positive := (if T.RTL then First else Last + 1);
            Ext_L : constant Pixel_Type := Junction (Lo) / 2.0;
            Ext_R : constant Pixel_Type := Junction (Hi) / 2.0;
         begin
            Draw ((X1 - Ext_L, Y - W / 2.0, X2 - X1 + Ext_L + Ext_R, W), Held, Top);
            Held_Open := False;
         end Flush;
      begin
         while Col <= Cols loop
            declare
               A       : constant Natural := (if R > 1 then Up_Owner (I) else 0);
               B       : constant Natural := (if R <= Rows then Down_Owner (J) else 0);
               Up_End  : constant Positive :=
                 (if R > 1 then Last_Col (Up_First, Up_N, I) else Cols);
               Down_End : constant Positive :=
                 (if R <= Rows then Last_Col (Down_First, Down_N, J) else Cols);
               Seg_End : constant Positive := Positive'Min (Up_End, Down_End);
               Win     : Edge_Choice := None;
               Half    : Pixel_Type;
            begin
               --  Inside a cell spanning rows there is no line.
               if A = 0 or else A /= B then
                  if A /= 0 then
                     Offer (Win, T.Cells (A).Style, Bottom);
                  end if;
                  if B /= 0 then
                     Offer (Win, T.Cells (B).Style, Top);
                  end if;
                  if R > 1 then
                     Offer (Win, T.Rows (R - 1).Style, Bottom);
                  end if;
                  if R <= Rows then
                     Offer (Win, T.Rows (R).Style, Top);
                  end if;
                  if Group_Of (R - 1) /= 0 and then Group_Of (R - 1) /= Group_Of (R) then
                     Offer (Win, T.Groups (Group_Of (R - 1)).Style, Bottom);
                  end if;
                  if Group_Of (R) /= 0 and then Group_Of (R - 1) /= Group_Of (R) then
                     Offer (Win, T.Groups (Group_Of (R)).Style, Top);
                  end if;
                  if Own and then R = 1 then
                     Offer (Win, Style, Top);
                  end if;
                  if Own and then R = Rows + 1 then
                     Offer (Win, Style, Bottom);
                  end if;
               end if;

               Half := Width_Of (Win) / 2.0;
               if A /= 0 then
                  Widen_Side (T.Cells (A).Half, Bottom, Half);
               end if;
               if B /= 0 then
                  Widen_Side (T.Cells (B).Half, Top, Half);
               end if;
               --  The table's top and bottom are the widest of its first
               --  and last lines (CSS 2.1 17.6.2).
               if R = 1 then
                  Widen_Side (T.Grid_In, Top, Half);
               end if;
               if R = Rows + 1 then
                  Widen_Side (T.Grid_In, Bottom, Half);
               end if;

               if Emit then
                  declare
                     Col_X : Layout_Util.Pixel_Array renames T.Sizes.Col_X.Data.all;
                     Col_W : Layout_Util.Pixel_Array renames T.Sizes.Col_W.Data.all;
                     Left_Col  : constant Positive := (if T.RTL then Seg_End else Col);
                     Right_Col : constant Positive := (if T.RTL then Col else Seg_End);
                     L : constant Pixel_Type := Col_X (Left_Col);
                     Rt : constant Pixel_Type := Col_X (Right_Col) + Col_W (Right_Col);
                  begin
                     if Held_Open and then Win /= Held then
                        Flush;
                     end if;
                     if not Held_Open then
                        Held_Open := True;
                        Held := Win;
                        First := Col;
                        X1 := L;
                        X2 := Rt;
                     else
                        X1 := Pixel_Type'Min (X1, L);
                        X2 := Pixel_Type'Max (X2, Rt);
                     end if;
                     Last := Seg_End;
                  end;
               end if;

               Col := Seg_End + 1;
               if Up_End = Seg_End then
                  I := I + 1;
               end if;
               if Down_End = Seg_End then
                  J := J + 1;
               end if;
               Segments := Segments + 1;
            end;
         end loop;
         if Held_Open then
            Flush;
         end if;
         Add_Work (C, Segments);
      end Horizontal;

      --  No grid: the table's own border alone, around where its grid
      --  would be (CSS 2.1 17.6.2).
      procedure Border_Alone is
         Sides : constant array (Edge) of Edge_Choice :=
           [for E in Edge => (if Own then Side_Choice (C, Style, E) else None)];
         Half  : constant Edge_Pixels :=
           (Top    => Width_Of (Sides (Top)) / 2.0,
            Right  => Width_Of (Sides (Right)) / 2.0,
            Bottom => Width_Of (Sides (Bottom)) / 2.0,
            Left   => Width_Of (Sides (Left)) / 2.0);
      begin
         T.Grid_In := Half;
         if Emit then
            declare
               X0 : constant Pixel_Type := T.Left + Half.Left;
               X1 : constant Pixel_Type := X0 + T.Used_W;
               Y0 : constant Pixel_Type := T.Top + Half.Top;
               Y1 : constant Pixel_Type := (if Rows > 0 then Row_Top (Rows + 1) else Y0);
               Span : constant Pixel_Type := T.Used_W + Half.Left + Half.Right;
            begin
               Draw ((X0 - Half.Left, Y0 - Half.Top, Span, 2.0 * Half.Top), Sides (Top), Top);
               Draw ((X0 - Half.Left, Y1 - Half.Bottom, Span, 2.0 * Half.Bottom),
                     Sides (Bottom), Top);
               if Y1 > Y0 then
                  Draw ((X0 - Half.Left, Y0, 2.0 * Half.Left, Y1 - Y0), Sides (Left), Left);
                  Draw ((X1 - Half.Right, Y0, 2.0 * Half.Right, Y1 - Y0), Sides (Right), Left);
               end if;
            end;
         end if;
      end Border_Alone;
   begin
      if not T.Collapse then
         return;
      end if;
      T.Grid_In := Zero_Edges;
      if Cols = 0 or else Rows = 0 then
         Border_Alone;
      else
         for R in 1 .. Rows + 1 loop
            --  The row above the line is the row read last.
            Up_N := Down_N;
            Up_First (1 .. Up_N) := Down_First (1 .. Down_N);
            Up_Owner (1 .. Up_N) := Down_Owner (1 .. Down_N);
            Up_V (1 .. Up_N) := Down_V (1 .. Down_N);
            Up_End_V := Down_End_V;
            if R <= Rows then
               Read_Row (R);
               Vertical (R);
            else
               Down_N := 0;
               Down_End_V := 0.0;
            end if;
            Horizontal (R);
         end loop;
         if Emit then
            for J in 1 .. Open_N loop
               if Is_Open (Open (J)) then
                  Close_Run (Open (J), Row_Top (Rows + 1));
               end if;
            end loop;
            --  What spills past the table's end edge is part of what it
            --  reaches.
            declare
               Over : constant Pixel_Type := Spill.Right - T.Grid_In.Right;
            begin
               if Over > 0.0 then
                  C.Flow.Extent :=
                    Pixel_Type'Max (C.Flow.Extent, T.Left + Outer_W (T) + Over + C.Flow.Right_Inset);
               end if;
            end;
         end if;
      end if;
      if not Emit then
         T.Avail := Pixel_Type'Max (0.0, T.Avail - T.Grid_In.Left - T.Grid_In.Right);
         --  Percentages of the table are of the width its grid gets.
         if not T.Measuring then
            T.Pct_Base := T.Avail;
         end if;
      end if;
   end Collapse_Edges;

   procedure Start_Table (C : Layout_Context; T : in out Table_State; Style : Resolved_Style) is
   begin
      T.Outer_Cell := C.Collapsed_Cell;
      T.Outer_Def_H := C.Block_Def_H;
      T.Outer_Edges := C.Collapsed_Edges;
      T.Left := C.Flow.Block_Left;
      T.Avail := Block_Width (C);
      T.RTL := Style.Direction = Dir_RTL;
      T.Measuring := C.Flow.Sizing /= Normal_Sizing;
      T.Pct_Base := (if T.Measuring then 0.0 else T.Avail);
      T.Collapse := Style.Border_Collapse = Collapse_Borders;
   end Start_Table;

   function Table_Height (T : Table_State) return Pixel_Type is
     (Pixel_Type'Max
        (T.Least_H,
         Down (T.Grid_In)
         + (if T.Row_Count > 0 then Rows_Height (T, 1, T.Row_Count) + 2.0 * T.Gap_Y else 0.0)));

   procedure Restore_Cell (C : in out Layout_Context; T : Table_State) is
   begin
      C.Collapsed_Cell := T.Outer_Cell;
      C.Block_Def_H := T.Outer_Def_H;
      C.Collapsed_Edges := T.Outer_Edges;
   end Restore_Cell;

   procedure Table_Content_Widths
     (C            : in out Layout_Context;
      Table        : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type)
   is
      Captionless : Natural renames C.Captionless;
      Saved : constant Natural := Captionless;
      Bare_Min, Bare_Max : Pixel_Type;
   begin
      Content_Widths (C, Table, Src, Parent_Style, Margin, Pct_Base, Min_W, Max_W);
      --  Without a caption the measure passing over captions is this one.
      if not Has_Caption (C, Table) then
         return;
      end if;
      Captionless := Src.Element;
      Content_Widths (C, Table, Src, Parent_Style, Margin, Pct_Base, Bare_Min, Bare_Max);
      Captionless := Saved;
      Max_W := Pixel_Type'Max (Bare_Max, Min_W);
   exception
      when others =>
         Captionless := Saved;
         raise;
   end Table_Content_Widths;

   procedure Measure_Table_Cells
     (C : in out Layout_Context; T : in out Table_State; Parent : Node)
   is
      Min_W, Max_W : Pixel_Type;
   begin
      for CI in 1 .. Natural (T.Cells.Length) loop
         Start_Cell (C, T, CI);
         Content_Widths
           (C, Parent, T.Src, T.Row_Style.all, Zero_Edges, T.Pct_Base, Min_W, Max_W);
         Keep_Cell_Widths (C, T, CI, Min_W, Max_W);
      end loop;
   end Measure_Table_Cells;

   procedure Widen_To_Captions
     (C : in out Layout_Context; T : in out Table_State; Parent : Node; Style : Resolved_Style)
   is
      Min_C, Max_C : Pixel_Type;
   begin
      for Caption of T.Captions loop
         Content_Widths
           (C, Parent, Element_Source (Caption), Style, Zero_Edges, T.Pct_Base, Min_C, Max_C);
         T.Used_W :=
           Pixel_Type'Max (T.Used_W, Min_C - Across (T.Insets) - (Outer_W (T) - T.Used_W));
      end loop;
      C.Flow.Extent :=
        Pixel_Type'Max (C.Flow.Extent, T.Left + Outer_W (T) + C.Flow.Right_Inset);
   end Widen_To_Captions;

   --  Caption K's side: its style stays off the frame nested tables stack.
   function Side_Of
     (C : Layout_Context; T : Table_State; K : Positive; Style : Resolved_Style)
      return Caption_Side_Value
   is (Element_Style (C, T.Captions (K), Style).Caption_Side)
     with No_Inline;

   procedure Lay_Out_Captions
     (C : in out Layout_Context;
      T : in out Table_State; Parent : Node; Style : Resolved_Style; Link : String)
   is
      Top    : constant Pixel_Type := T.Top - T.Insets.Top;
      W      : constant Pixel_Type := Outer_W (T) + Across (T.Insets);
      Y      : Pixel_Type := Top;
      Box_End, Bottom, Extent : Pixel_Type;
   begin
      if T.Captions.Is_Empty then
         return;
      end if;
      for Side in Caption_Side_Value loop
         for K in 1 .. Natural (T.Captions.Length) loop
            if Side_Of (C, T, K, Style) = Side then
               Start_Caption_Box (C, T, K, Style, Y, W);
               Lay_Out_Item
                 (C, Parent, T.Src, Style, Link, T.Box, T.Margin, W, Normal_Sizing,
                  Bottom, Extent);
               Y := Bottom + T.Margin.Bottom;
            end if;
         end loop;
         if Side = Caption_Top then
            T.Top := Y + T.Insets.Top;
            Y := T.Top + Table_Height (T) + T.Insets.Bottom;
            Box_End := Y;
         end if;
      end loop;
      T.Below := Y - Box_End;

      if T.Panel /= 0 then
         declare
            Above : constant Pixel_Type := T.Top - T.Insets.Top - Top;
         begin
            C.Caption_Rooms.Append (Caption_Room'(T.Panel, Above, T.Below));
            if C.Open_Clip /= 0 and then C.Clips (C.Open_Clip).Panel = T.Panel then
               C.Clips.Reference (C.Open_Clip).Border :=
                 (Top => -Above, Bottom => -T.Below, others => 0.0);
            end if;
         end;
      end if;
   end Lay_Out_Captions;

   function Spans_Rows (T : Table_State; CI : Positive) return Boolean is
     (T.Cells (CI).Row_Span > 1);

   procedure Start_Cell (C : in out Layout_Context; T : in out Table_State; CI : Positive) is
      Cell : Table_Cell renames T.Cells (CI);
   begin
      T.Src := Element_Source (Cell.Element);
      T.Row_Style := Cell.Row_Style'Unchecked_Access;
      C.Block_Def_H := T.Sizes.Row_Of.Data (Cell.Row);
      C.Collapsed_Cell := (if T.Collapse then Cell.Element else 0);
      C.Collapsed_Edges := Cell.Half;
   end Start_Cell;

   procedure Keep_Cell_Widths
     (C : Layout_Context; T : in out Table_State; CI : Positive; Min_W, Max_W : Pixel_Type) is
   begin
      T.Cells (CI).Min_W := Min_W;
      T.Cells (CI).Max_W := Max_W;
      Declare_Cell_Width (C, T, CI);
   end Keep_Cell_Widths;

   procedure Start_Cell_Height (C : in out Layout_Context; T : in out Table_State; CI : Positive) is
   begin
      Start_Cell (C, T, CI);
      T.Box.Width := Span_Width (T, T.Cells (CI));
   end Start_Cell_Height;

   procedure Keep_Cell_Height (T : in out Table_State; CI : Positive; H : Pixel_Type) is
   begin
      T.Cells (CI).Content_H := H;
   end Keep_Cell_Height;

   procedure Start_Cell_Box (C : in out Layout_Context; T : in out Table_State; CI : Positive) is
      Result : Document_Layout renames C.Result.all;
      Cell   : Table_Cell renames T.Cells (CI);
   begin
      Start_Cell (C, T, CI);
      T.Box := (Cell_X (T, Cell), T.Sizes.Row_Y.Data (Cell.Row), Span_Width (T, Cell), 0.0);
      T.Mark := Natural (Result.Items.Length);
      T.Link_Mark := Natural (Result.Links.Length);
   end Start_Cell_Box;

   procedure Start_Caption_Box
     (C : Layout_Context; T : in out Table_State; K : Positive; Style : Resolved_Style;
      Y, W : Pixel_Type)
   is
      M : Edge_Pixels renames T.Margin;
   begin
      T.Src := Element_Source (T.Captions (K));
      M := Caption_Margins (C, T.Captions (K), Style, W);
      T.Box :=
        (T.Left - T.Insets.Left + M.Left, Y + M.Top,
         Pixel_Type'Max (0.0, W - M.Left - M.Right), 0.0);
   end Start_Caption_Box;

   procedure Fit_Table_Rows (C : in out Layout_Context; T : in out Table_State; Parent : Node) is
   begin
      for Pass in 1 .. 2 loop
         for CI in 1 .. Natural (T.Cells.Length) loop
            if Spans_Rows (T, CI) = (Pass = 2) then
               if Pass = 1 then
                  Start_Cell_Height (C, T, CI);
                  Keep_Cell_Height
                    (T, CI,
                     Height_At (C, Parent, T.Src, T.Row_Style.all, Zero_Edges, T.Pct_Base,
                                T.Box.Width));
               end if;
               Fit_Cell_Rows (C, T, CI);
            end if;
         end loop;
         if Pass = 1 then
            for CI in 1 .. Natural (T.Cells.Length) loop
               if Spans_Rows (T, CI) then
                  Start_Cell_Height (C, T, CI);
                  Keep_Cell_Height
                    (T, CI,
                     Height_At (C, Parent, T.Src, T.Row_Style.all, Zero_Edges, T.Pct_Base,
                                T.Box.Width));
               end if;
            end loop;
         end if;
      end loop;
   end Fit_Table_Rows;

   procedure Lay_Out_Table_Cells
     (C : in out Layout_Context; T : in out Table_State; Parent : Node; Link : String)
   is
      Bottom, Extent, Down, Cell_First, Cell_Last, First, Last : Pixel_Type := 0.0;
      Row, Group : Natural := 0;

      --  The rows up to Upto, and the groups they start, are where their
      --  first cell is.
      procedure Note_Rows (Upto : Positive) is
         Nodes : Node_Vectors.Vector renames C.View.Doc.Nodes;
      begin
         while Row < Upto loop
            Row := Row + 1;
            if Nodes (T.Rows (Row).Element).Parent /= Group then
               Group := Nodes (T.Rows (Row).Element).Parent;
               Note_Target (C, Group);
            end if;
            Note_Target (C, T.Rows (Row).Element);
         end loop;
      end Note_Rows;
   begin
      for CI in 1 .. Natural (T.Cells.Length) loop
         Note_Rows (T.Cells (CI).Row);
         Start_Cell_Box (C, T, CI);
         Lay_Out_Item
           (C, Parent, T.Src, T.Row_Style.all, Link, T.Box, Zero_Edges, T.Pct_Base,
            Normal_Sizing, Bottom, Extent, Stand_In => True);
         Note_Text_Break (C, T.Src.Element, Cell_Break);
         Stretch_Cell (C, T, CI, Down);
         Item_Baselines (C, Cell_Base_Box (C, T, CI), Cell_First, Cell_Last);
         if C.Item_Has_Base then
            Cell_First := Cell_First + Down;
            Cell_Last := Cell_Last + Down;
         end if;
         if CI = 1 then
            First := Cell_First;
         end if;
         Last := Cell_Last;
      end loop;
      --  Its first row's baseline and its last's (CSS 2.1 10.8.1, 17.5.3),
      --  each of its first or last cell.
      if not T.Cells.Is_Empty then
         Join_Baselines (C, First, Last);
      end if;
   end Lay_Out_Table_Cells;

   procedure Layout_Table_Container
     (C      : in out Layout_Context;
      Parent : Node;
      Style  : Resolved_Style;
      Link   : String;
      Panel  : Positive;
      Insets : Edge_Pixels)
   is
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      T : Table_State_Access := new Table_State;
   begin
      Start_Table (C, T.all, Style);
      if Style.Display in Table | Inline_Table then
         T.Panel := Panel;
         T.Insets := Insets;
      end if;

      Enqueue_Absolute_Children (C, Parent, Style, Link);
      Flush_Pending_Margin (C);
      Place_Markers_At_Top (C);

      Collect_Table (C, T.all, Parent, Style);
      Collapse_Edges (C, T.all, Style, Emit => False);
      Find_Room (C, T.all);
      Measure_Table_Cells (C, T.all, Parent);
      Restore_Cell (C, T.all);
      Share_Columns (T.all);
      Widen_To_Captions (C, T.all, Parent, Style);

      if T.Measuring then
         Y := T.Top;
      else
         Start_Rows (C, T.all);
         Fit_Table_Rows (C, T.all, Parent);
         Distribute_Height (C, T.all);
         Restore_Cell (C, T.all);
         Lay_Out_Captions (C, T.all, Parent, Style, Link);
         Place_Rows (C, T.all);
         Lay_Out_Table_Cells (C, T.all, Parent, Link);
         Collapse_Edges (C, T.all, Style, Emit => True);
         Y := T.Top + Table_Height (T.all) + T.Below;
      end if;

      X := Line_Start (C);
      Pending_Space := False;
      Set_Pending (C, 0.0);
      Restore_Cell (C, T.all);
      Release (T);
   exception
      when others =>
         if T /= null then
            Restore_Cell (C, T.all);
         end if;
         Release (T);
         raise;
   end Layout_Table_Container;

end Adi.Widget.Html_View.Layout_Table;
