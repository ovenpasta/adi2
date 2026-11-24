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

   --  A table's cellspacing, captions, and rows in document order, in
   --  or out of a group; then its cells on the grid, each taking the
   --  first column its row has free and holding the rows and columns
   --  it spans; then the sizes it is laid out by.
   procedure Collect_Table
     (C      : Layout_Context;
      T      : in out Table_State;
      Parent : Node;
      Style  : Resolved_Style)
     with No_Inline;

   --  What a spanning cell needs beyond its columns, spread evenly
   --  over them.
   procedure Widen
     (Cols : in out Layout_Util.Pixel_Array; Spacing : Pixel_Type;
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

   --  The captions: none narrower than its content can be; then each
   --  above the rows, with its margins.
   procedure Lay_Out_Captions
     (C : in out Layout_Context;
      T : in out Table_State; Parent : Node; Style : Resolved_Style; Link : String)
     with No_Inline;

   --  Cell CI spans more than one row.
   function Spans_Rows (T : Table_State; CI : Positive) return Boolean
     with No_Inline;

   --  Cell CI as the cell measured or laid out next.
   procedure Start_Cell (T : in out Table_State; CI : Positive)
     with No_Inline;

   --  Cell CI's content widths Min_W and Max_W, and its declared width.
   procedure Keep_Cell_Widths
     (C : Layout_Context; T : in out Table_State; CI : Positive; Min_W, Max_W : Pixel_Type)
     with No_Inline;

   --  Cell CI as the cell measured next, at its columns' width.
   procedure Start_Cell_Height (T : in out Table_State; CI : Positive)
     with No_Inline;

   --  Cell CI's content is H tall.
   procedure Keep_Cell_Height (T : in out Table_State; CI : Positive; H : Pixel_Type)
     with No_Inline;

   --  Cell CI as the cell laid out next, in its box over its rows.
   procedure Start_Cell_Box (C : Layout_Context; T : in out Table_State; CI : Positive)
     with No_Inline;

   --  Caption K as the caption measured next.
   procedure Start_Caption (T : in out Table_State; K : Positive)
     with No_Inline;

   --  Caption K as the caption laid out next, with its margins, at
   --  the table's top.
   procedure Start_Caption_Box
     (C : Layout_Context; T : in out Table_State; K : Positive; Style : Resolved_Style)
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
         if C > 0 and then Self.Nodes (C).Kind = Element_Node then
            Ensure_Cascade (Self, C);
            if Resolve (Self.Cascade_Rules (Self.Cascades (C).Rules_At)).Display = Table_Caption then
               return True;
            end if;
         end if;
      end loop;
      return False;
   end Has_Caption;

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
           Find_Attribute (To_String (Self.Nodes (Element).Attrs.Raw_Attrs), Name, Found);
         V     : Integer := 1;
      begin
         if not Found or else not Parse_Integer (Trimmed (Text), V) then
            return 1;
         end if;
         return Integer'Max (0, Integer'Min (V, Max_Span));
      end Span_Attribute;

      procedure Add_Row (Element : Positive; Group_Style : Resolved_Style) is
         S : constant Resolved_Style := Element_Style (C, Element, Group_Style);
      begin
         if S.Display /= Display_None then
            if not Rows.Append (Row_Record'(Element => Element, Style => S)) then
               null;  --  Past Max_Table_Rows: not laid out.
            end if;
         end if;
      end Add_Row;

      procedure Add_Rows (Group : Node; Group_Style : Resolved_Style) is
      begin
         for Idx of Group.Children loop
            if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
              and then To_String (Self.Nodes (Idx).Tag_Name) = "tr"
            then
               Add_Row (Idx, Group_Style);
            end if;
         end loop;
      end Add_Rows;
   begin
      declare
         V : Integer;
         Found : Boolean;
         Text : constant String :=
           Find_Attribute
             (To_String (Parent.Attrs.Raw_Attrs), "cellspacing", Found);
      begin
         if Found and then Parse_Integer (Trimmed (Text), V) and then V > 0 then
            T.Spacing := Pixel_Type (V) * Pixel_Type'Max (0.01, Self.Content_Scale);
         end if;
      end;

      --  Captions, and rows in document order, in or out of a group.
      for Idx of Parent.Children loop
         if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node then
            declare
               Tag : constant String := To_String (Self.Nodes (Idx).Tag_Name);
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
                        Add_Rows (Self.Nodes.Element (Idx), G);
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
               Row_Node : constant Node := Self.Nodes (R.Element);
               Total    : Natural := 0;
            begin
               for Idx of Row_Node.Children loop
                  if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
                    and then To_String (Self.Nodes (Idx).Tag_Name) in "td" | "th"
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
                  Row_Node : constant Node := Self.Nodes (R.Element);
                  Col : Positive := 1;
               begin
                  for Idx of Row_Node.Children loop
                     if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node
                       and then To_String (Self.Nodes (Idx).Tag_Name) in "td" | "th"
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
      T.Sizes := new Table_Sizes
        (Cols => Natural'Max (1, T.Col_Count), Rows => Natural'Max (1, T.Row_Count));
      T.Top := Y;
   end Collect_Table;

   procedure Widen
     (Cols : in out Layout_Util.Pixel_Array; Spacing : Pixel_Type;
      C    : Table_Cell; Need : Pixel_Type)
   is
      Have : Pixel_Type := Spacing * Pixel_Type (C.Col_Span - 1);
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
      W     : Pixel_Type := T.Spacing * Pixel_Type (C.Col_Span - 1);
   begin
      for K in C.Col .. C.Col + C.Col_Span - 1 loop
         W := W + Col_W (K);
      end loop;
      return W;
   end Span_Width;

   procedure Declare_Cell_Width (Ctx : Layout_Context; T : in out Table_State; CI : Positive) is
      C        : Table_Cell renames T.Cells (CI);
      Declared : Flag_Array renames T.Sizes.Declared.Data.all;
      Pct_Col  : Flag_Array renames T.Sizes.Pct_Col.Data.all;
      Decl     : constant Pixel_Type := Declared_Px (Ctx, C.Style.Width, T.Pct_Base, C.Style);
   begin
      if Decl /= Pixel_Type'Last then
         if not (C.Style.Width.Kind = Fixed
                 and then Adi.CSS_Calc.Has_Percent (C.Style.Width.Size))
         then
            C.Min_W := Pixel_Type'Max (C.Min_W, Pixel_Type'Min (Decl, C.Max_W));
         end if;
         C.Max_W := Pixel_Type'Max (C.Min_W, Decl);
         if C.Col_Span = 1 then
            Declared (C.Col) := True;
            Pct_Col (C.Col) := Pct_Col (C.Col)
              or else (C.Style.Width.Kind = Fixed
                       and then Adi.CSS_Calc.Has_Percent (C.Style.Width.Size));
         end if;
      end if;
   end Declare_Cell_Width;

   procedure Share_Columns (T : in out Table_State) is
      Col_Count : constant Natural := T.Col_Count;
      Spacing   : constant Pixel_Type := T.Spacing;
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
               Widen (Col_Min, Spacing, C, C.Min_W);
               Widen (Col_Max, Spacing, C, C.Max_W);
            end if;
         end loop;
      end loop;

      for K in 1 .. Col_Count loop
         Col_Max (K) := Pixel_Type'Max (Col_Max (K), Col_Min (K));
         Sum_Min := Sum_Min + Col_Min (K);
         Sum_Max := Sum_Max + Col_Max (K);
      end loop;

      declare
         Gaps  : constant Pixel_Type := Spacing * Pixel_Type (Col_Count + 1);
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
                                Pixel_Type'Min (1.0, Left_Over / Want);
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
      Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
   begin
      if T.RTL and then T.Col_Count > 0 then
         Col_X (1) := T.Left + T.Used_W - T.Spacing - Col_W (1);
         for K in 2 .. T.Col_Count loop
            Col_X (K) := Col_X (K - 1) - T.Spacing - Col_W (K);
         end loop;
      else
         Col_X (1) := T.Left + T.Spacing;
         for K in 2 .. T.Col_Count loop
            Col_X (K) := Col_X (K - 1) + Col_W (K - 1) + T.Spacing;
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
            end if;
         end;
      end loop;
   end Start_Rows;

   procedure Fit_Cell_Rows (Ctx : Layout_Context; T : in out Table_State; CI : Positive) is
      C    : Table_Cell renames T.Cells (CI);
      Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
      Decl : constant Pixel_Type := Declared_Px (Ctx, C.Style.Height, 0.0, C.Style);
      Have : Pixel_Type := T.Spacing * Pixel_Type (C.Row_Span - 1);
      Last : constant Positive := C.Row + C.Row_Span - 1;
   begin
      for RR in C.Row .. Last loop
         Have := Have + Row_H (RR);
      end loop;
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

   procedure Place_Rows (C : Layout_Context; T : in out Table_State) is
      Result : Document_Layout renames C.Result.all;
      Row_H : Layout_Util.Pixel_Array renames T.Sizes.Row_H.Data.all;
      Row_Y : Layout_Util.Pixel_Array renames T.Sizes.Row_Y.Data.all;
   begin
      Row_Y (1) := T.Top + T.Spacing;
      for RI in 2 .. T.Row_Count loop
         Row_Y (RI) := Row_Y (RI - 1) + Row_H (RI - 1) + T.Spacing;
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
                       (T.Left + T.Spacing, Row_Y (RI),
                        Pixel_Type'Max (0.0, T.Used_W - 2.0 * T.Spacing), Row_H (RI)),
                       0);
               begin
                  It.Has_Style_Override := True;
                  It.Style_Override := Intern (Panel_Style (S, Zero_Edges));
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

   procedure Table_Content_Widths
     (C            : in out Layout_Context;
      Parent       : Node;
      Element      : Positive;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type)
   is
      Captionless : Natural renames C.Captionless;
      Src   : constant Item_Source := (Element => Element, First => 1, Last => 1, others => <>);
      Saved : constant Natural := Captionless;
      Bare_Min, Bare_Max : Pixel_Type;
   begin
      Content_Widths (C, Parent, Src, Parent_Style, Margin, Pct_Base, Min_W, Max_W);
      --  Without a caption the measure passing over captions is this one.
      if not Has_Caption (C, Parent) then
         return;
      end if;
      Captionless := Element;
      Content_Widths (C, Parent, Src, Parent_Style, Margin, Pct_Base, Bare_Min, Bare_Max);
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
         Start_Cell (T, CI);
         Content_Widths
           (C, Parent, T.Src, T.Row_Style.all, Zero_Edges, T.Pct_Base, Min_W, Max_W);
         Keep_Cell_Widths (C, T, CI, Min_W, Max_W);
      end loop;
   end Measure_Table_Cells;

   procedure Lay_Out_Captions
     (C : in out Layout_Context;
      T : in out Table_State; Parent : Node; Style : Resolved_Style; Link : String)
   is
      Flow : Flow_State renames C.Flow;
      Min_C, Max_C, Bottom, Extent : Pixel_Type;
   begin
      for K in 1 .. Natural (T.Captions.Length) loop
         Start_Caption (T, K);
         Content_Widths (C, Parent, T.Src, Style, Zero_Edges, T.Pct_Base, Min_C, Max_C);
         T.Used_W := Pixel_Type'Max (T.Used_W, Min_C);
      end loop;

      Flow.Extent := Pixel_Type'Max (Flow.Extent, T.Left + T.Used_W + Flow.Right_Inset);

      for K in 1 .. Natural (T.Captions.Length) loop
         Start_Caption_Box (C, T, K, Style);
         Lay_Out_Item
           (C, Parent, T.Src, Style, Link, T.Box, T.Margin, T.Pct_Base, Flow.Sizing,
            Bottom, Extent);
         T.Top := Bottom + T.Margin.Bottom;
      end loop;
   end Lay_Out_Captions;

   function Spans_Rows (T : Table_State; CI : Positive) return Boolean is
     (T.Cells (CI).Row_Span > 1);

   procedure Start_Cell (T : in out Table_State; CI : Positive) is
      Cell : Table_Cell renames T.Cells (CI);
   begin
      T.Src := Element_Source (Cell.Element);
      T.Row_Style := Cell.Row_Style'Unchecked_Access;
   end Start_Cell;

   procedure Keep_Cell_Widths
     (C : Layout_Context; T : in out Table_State; CI : Positive; Min_W, Max_W : Pixel_Type) is
   begin
      T.Cells (CI).Min_W := Min_W;
      T.Cells (CI).Max_W := Max_W;
      Declare_Cell_Width (C, T, CI);
   end Keep_Cell_Widths;

   procedure Start_Cell_Height (T : in out Table_State; CI : Positive) is
   begin
      Start_Cell (T, CI);
      T.Box.Width := Span_Width (T, T.Cells (CI));
   end Start_Cell_Height;

   procedure Keep_Cell_Height (T : in out Table_State; CI : Positive; H : Pixel_Type) is
   begin
      T.Cells (CI).Content_H := H;
   end Keep_Cell_Height;

   procedure Start_Cell_Box (C : Layout_Context; T : in out Table_State; CI : Positive) is
      Result : Document_Layout renames C.Result.all;
      Cell   : Table_Cell renames T.Cells (CI);
   begin
      Start_Cell (T, CI);
      T.Box := (Cell_X (T, Cell), T.Sizes.Row_Y.Data (Cell.Row), Span_Width (T, Cell), 0.0);
      T.Mark := Natural (Result.Items.Length);
      T.Link_Mark := Natural (Result.Links.Length);
   end Start_Cell_Box;

   procedure Start_Caption (T : in out Table_State; K : Positive) is
   begin
      T.Src := Element_Source (T.Captions (K));
   end Start_Caption;

   procedure Start_Caption_Box
     (C : Layout_Context; T : in out Table_State; K : Positive; Style : Resolved_Style)
   is
      M : Edge_Pixels renames T.Margin;
   begin
      Start_Caption (T, K);
      M := Caption_Margins (C, T.Captions (K), Style, T.Used_W);
      T.Box :=
        (T.Left + M.Left, T.Top + M.Top, Pixel_Type'Max (0.0, T.Used_W - M.Left - M.Right), 0.0);
   end Start_Caption_Box;

   procedure Fit_Table_Rows (C : in out Layout_Context; T : in out Table_State; Parent : Node) is
   begin
      for Pass in 1 .. 2 loop
         for CI in 1 .. Natural (T.Cells.Length) loop
            if Spans_Rows (T, CI) = (Pass = 2) then
               if Pass = 1 then
                  Start_Cell_Height (T, CI);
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
                  Start_Cell_Height (T, CI);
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
   begin
      for CI in 1 .. Natural (T.Cells.Length) loop
         Start_Cell_Box (C, T, CI);
         Lay_Out_Item
           (C, Parent, T.Src, T.Row_Style.all, Link, T.Box, Zero_Edges, T.Pct_Base,
            Normal_Sizing, Bottom, Extent, Stand_In => True);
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
      Link   : String)
   is
      Flow : Flow_State renames C.Flow;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      T : Table_State_Access := new Table_State;
   begin
      T.Left := Block_Left;
      T.Avail := Block_Width (C);
      T.RTL := Style.Direction = Dir_RTL;
      T.Measuring := Flow.Sizing /= Normal_Sizing;
      T.Pct_Base := (if T.Measuring then 0.0 else T.Avail);

      Enqueue_Absolute_Children (C, Parent, Style, Link);
      Flush_Pending_Margin (C);
      Place_Markers_At_Top (C);

      Collect_Table (C, T.all, Parent, Style);
      Measure_Table_Cells (C, T.all, Parent);
      Share_Columns (T.all);
      Lay_Out_Captions (C, T.all, Parent, Style, Link);

      if T.Measuring then
         Y := T.Top;
      else
         Start_Rows (C, T.all);
         Fit_Table_Rows (C, T.all, Parent);
         Place_Rows (C, T.all);
         Lay_Out_Table_Cells (C, T.all, Parent, Link);
         Y := (if T.Row_Count > 0
               then T.Sizes.Row_Y.Data (T.Row_Count) + T.Sizes.Row_H.Data (T.Row_Count) + T.Spacing
               else T.Top);
      end if;

      X := Line_Start (C);
      Pending_Space := False;
      Set_Pending (C, 0.0);
      Release (T);
   exception
      when others =>
         Release (T);
         raise;
   end Layout_Table_Container;

end Adi.Widget.Html_View.Layout_Table;
