pragma Ada_2022;

with Ada.Containers.Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Numerics.Discrete_Random;
with Ada.Text_IO;      use Ada.Text_IO;
with Adi.Core;         use Adi.Core;
with Adi.Grid_Placement;
with Adi.Grid_Placement.Testing;
with Adi.Heap_Arrays;
with Interfaces;
with Adi.Layout_Util;  use Adi.Layout_Util;
with Test_Support;     use Test_Support;

--  Adi.Grid_Placement against a reference: the search that tries every
--  area against the items covering its rows. Generated grids place
--  every item where the reference does, and the grid comes to as many
--  rows; edge cases are checked by hand.
procedure Grid_Placement_Test is

   subtype Natural_Array is Adi.Grid_Placement.Natural_Array;
   package Naturals_Heap is new Adi.Heap_Arrays (Natural, Natural_Array, 0);
   package Kids_Heap is new Adi.Heap_Arrays (Grid_Child_Info, Grid_Child_Info_Array, (others => <>));
   subtype Naturals_Holder is Naturals_Heap.Holder;
   subtype Kids_Holder is Kids_Heap.Holder;
   use type Natural_Array;

   ---------------------------------------------------------------------------
   --  The reference.
   ---------------------------------------------------------------------------

   package Index_Vectors is new Ada.Containers.Vectors (Positive, Positive);
   function Row_Hash (Row : Positive) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod (Row));
   package Row_Column_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type => Positive, Element_Type => Positive,
      Hash => Row_Hash, Equivalent_Keys => "=");
   package Row_Item_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type => Positive, Element_Type => Index_Vectors.Vector,
      Hash => Row_Hash, Equivalent_Keys => "=", "=" => Index_Vectors."=");

   function Last_Row (R, Span : Positive) return Positive is
     (if R > Natural'Last - (Span - 1) then Natural'Last else R + (Span - 1));

   procedure Reference_Place
     (Cols          : Positive;
      Explicit_Rows : Natural;
      Children      : Grid_Child_Info_Array;
      Row_Start, Col_Start, Row_Span, Col_Span : out Natural_Array;
      Rows          : out Natural)
   is
      Placed_In : Row_Item_Maps.Map;
      Needed_Rows : Natural := Explicit_Rows;

      function Taken (R, C, RS, CS : Positive) return Boolean is
      begin
         for Row in R .. Last_Row (R, RS) loop
            declare
               Position : constant Row_Item_Maps.Cursor := Placed_In.Find (Row);
            begin
               if Row_Item_Maps.Has_Element (Position) then
                  for J of Placed_In.Constant_Reference (Position) loop
                     if C < Col_Start (J) + Col_Span (J) and then Col_Start (J) < C + CS then
                        return True;
                     end if;
                  end loop;
               end if;
            end;
         end loop;
         return False;
      end Taken;

      procedure Place (I : Positive; R, C : Positive) is
      begin
         Row_Start (I) := R;
         Col_Start (I) := C;
         for Row in R .. Last_Row (R, Row_Span (I)) loop
            declare
               Position : constant Row_Item_Maps.Cursor := Placed_In.Find (Row);
            begin
               if Row_Item_Maps.Has_Element (Position) then
                  Placed_In.Reference (Position).Append (I);
               else
                  Placed_In.Insert (Row, Index_Vectors.To_Vector (I, 1));
               end if;
            end;
         end loop;
         Needed_Rows := Natural'Max (Needed_Rows, Last_Row (R, Row_Span (I)));
      end Place;
   begin
      Rows := Explicit_Rows;
      if Children'Length = 0 then
         return;
      end if;

      for I in Children'Range loop
         declare
            Child : Grid_Child_Info renames Children (I);
         begin
            Col_Start (I) := 1;
            Row_Start (I) := 1;
            Row_Span (I)  := Natural'Max (1, Natural'Min (Child.Grid_Row_Span, Max_Grid_Span));
            Col_Span (I)  := Natural'Max
              (1, Natural'Min
                    (Natural'Min (Child.Grid_Column_Span, Max_Grid_Span),
                     (if Child.Grid_Column > 0
                      then Cols - Natural'Min (Child.Grid_Column, Cols) + 1
                      else Cols)));
            if not Child.Active then
               Col_Span (I) := 1;
               Row_Span (I) := 1;
               Needed_Rows := Natural'Max (Needed_Rows, 1);
            end if;
         end;
      end loop;

      for I in Children'Range loop
         if Children (I).Active
           and then Children (I).Grid_Column > 0
           and then Children (I).Grid_Row > 0
         then
            Place (I, Children (I).Grid_Row, Natural'Min (Children (I).Grid_Column, Cols));
         end if;
      end loop;

      declare
         Cursors : Row_Column_Maps.Map;
      begin
         for I in Children'Range loop
            if Children (I).Active
              and then Children (I).Grid_Column = 0
              and then Children (I).Grid_Row > 0
            then
               declare
                  R     : constant Positive := Children (I).Grid_Row;
                  From  : Positive := 1;
                  Found : Natural := 0;
               begin
                  if Cursors.Contains (R) then
                     From := Cursors.Element (R);
                  end if;
                  for C in From .. Cols - Col_Span (I) + 1 loop
                     if not Taken (R, C, Row_Span (I), Col_Span (I)) then
                        Found := C;
                        exit;
                     end if;
                  end loop;
                  Place (I, R, (if Found > 0 then Found else 1));
                  Cursors.Include (R, Col_Start (I) + Col_Span (I));
               end;
            end if;
         end loop;
      end;

      declare
         Cursor_R : Positive := 1;
         Cursor_C : Positive := 1;
      begin
         for I in Children'Range loop
            if Children (I).Active and then Children (I).Grid_Row = 0 then
               if Children (I).Grid_Column > 0 then
                  declare
                     C : constant Positive := Natural'Min (Children (I).Grid_Column, Cols);
                  begin
                     if C < Cursor_C then
                        Cursor_R := Cursor_R + 1;
                     end if;
                     Cursor_C := C;
                     while Taken (Cursor_R, C, Row_Span (I), Col_Span (I)) loop
                        Cursor_R := Cursor_R + 1;
                     end loop;
                  end;
               else
                  loop
                     while Cursor_C + Col_Span (I) - 1 <= Cols
                       and then Taken (Cursor_R, Cursor_C, Row_Span (I), Col_Span (I))
                     loop
                        Cursor_C := Cursor_C + 1;
                     end loop;
                     exit when Cursor_C + Col_Span (I) - 1 <= Cols;
                     Cursor_R := Cursor_R + 1;
                     Cursor_C := 1;
                  end loop;
               end if;
               Place (I, Cursor_R, Cursor_C);
            end if;
         end loop;
      end;
      Rows := Needed_Rows;
   end Reference_Place;

   ---------------------------------------------------------------------------
   --  Comparison.
   ---------------------------------------------------------------------------

   function Item
     (Row, Column : Natural := 0; Row_Span, Column_Span : Natural := 1;
      Active : Boolean := True) return Grid_Child_Info is
     ((Active => Active, Grid_Row => Row, Grid_Column => Column,
       Grid_Row_Span => Row_Span, Grid_Column_Span => Column_Span, others => <>));

   function Image (K : Grid_Child_Info) return String is
     ((if K.Active then "" else "inactive ")
      & "row" & K.Grid_Row'Image & " col" & K.Grid_Column'Image
      & " span" & K.Grid_Row_Span'Image & " x" & K.Grid_Column_Span'Image);

   --  Grids compared, and those placed otherwise than the reference.
   Compared, Differing : Natural := 0;

   procedure Compare (Cols : Positive; Explicit_Rows : Natural; Kids : Grid_Child_Info_Array; What : String) is
      A_Row, A_Col, A_RS, A_CS, B_Row, B_Col, B_RS, B_CS : Natural_Array (Kids'Range) := [others => 0];
      A_Rows, B_Rows : Natural;
      Same : Boolean;
   begin
      Reference_Place (Cols, Explicit_Rows, Kids, A_Row, A_Col, A_RS, A_CS, A_Rows);
      Adi.Grid_Placement.Place (Cols, Explicit_Rows, Kids, B_Row, B_Col, B_RS, B_CS, B_Rows);
      Same := A_Rows = B_Rows;
      if Kids'Length > 0 then
         Same := Same
           and then A_Row = B_Row and then A_Col = B_Col
           and then A_RS = B_RS and then A_CS = B_CS;
      end if;
      Compared := Compared + 1;
      if not Same then
         Differing := Differing + 1;
         if Differing <= 3 then
            Put_Line (What & ": cols" & Cols'Image & " explicit rows" & Explicit_Rows'Image
                      & " rows" & A_Rows'Image & " /" & B_Rows'Image);
            for I in Kids'Range loop
               Put_Line ("  " & Image (Kids (I)) & " ->"
                         & A_Row (I)'Image & A_Col (I)'Image & A_RS (I)'Image & A_CS (I)'Image & " /"
                         & B_Row (I)'Image & B_Col (I)'Image & B_RS (I)'Image & B_CS (I)'Image);
            end loop;
         end if;
      end if;
   end Compare;

   ---------------------------------------------------------------------------
   --  Generated grids.
   ---------------------------------------------------------------------------

   package Random_Naturals is new Ada.Numerics.Discrete_Random (Natural);
   Gen : Random_Naturals.Generator;

   --  0 .. N - 1.
   function Below (N : Positive) return Natural is (Random_Naturals.Random (Gen) mod N);

   type Shape is record
      Max_Cols     : Positive;  --  columns 1 .. this, or one of Wide
      Wide         : Boolean;   --  columns around word boundaries
      Many_Words   : Boolean;   --  256 columns or more
      Max_Items    : Natural;
      Max_Row      : Positive;  --  explicit lines 1 .. this
      Max_Span     : Positive;  --  spans 1 .. this, now and then past it
      Few_Rows     : Boolean;   --  row-only items share a handful of rows
      Huge         : Boolean;   --  spans past Max_Grid_Span now and then
   end record;

   Wide_Columns : constant array (1 .. 9) of Positive := [63, 64, 65, 127, 128, 129, 191, 200, 1024];
   Many_Columns : constant array (1 .. 9) of Positive := [256, 257, 300, 319, 320, 383, 384, 450, 512];

   procedure Generate (S : Shape; Count : Positive; What : String) is
      Before : constant Natural := Differing;
      Total  : Natural := 0;
   begin
      for G in 1 .. Count loop
         declare
            Cols  : constant Positive :=
              (if S.Many_Words then Many_Columns (1 + Below (Many_Columns'Length))
               elsif S.Wide and then Below (2) = 0 then Wide_Columns (1 + Below (Wide_Columns'Length))
               else 1 + Below (S.Max_Cols));
            N     : constant Natural := Below (S.Max_Items + 1);
            First : constant Positive := 1 + Below (3);
            Kids  : Grid_Child_Info_Array (First .. First + N - 1);
            Explicit_Rows : constant Natural := (if Below (3) = 0 then Below (8) else 0);
            Rows_Used : constant Positive :=
              (if S.Few_Rows then 1 + Below (3) else S.Max_Row);

            function Span (Limit : Positive) return Natural is
              (case Below (40) is
                  when 0      => 0,
                  when 1      => Limit + Below (3),
                  when 2      => (if S.Huge then Max_Grid_Span + Below (3) else Limit),
                  when 3      => (if S.Huge then Natural'Last else Limit + 1),
                  when 4 .. 9 => 1 + Below (Limit),
                  when others => 1 + Below (Natural'Max (1, Natural'Min (Limit, 3))));

            function Line (Limit : Positive) return Positive is
              (if Below (20) = 0 then Limit + 1 + Below (4) else 1 + Below (Limit));
         begin
            for I in Kids'Range loop
               declare
                  Kind : constant Natural := Below (10);
                  Row  : constant Positive := Line (Rows_Used);
                  Col  : constant Positive := Line (Cols);
               begin
                  Kids (I) := Item
                    (Row         => (if Kind in 0 .. 1 | 2 .. 3 then Row else 0),
                     Column      => (if Kind in 0 .. 1 | 4 .. 5 then Col else 0),
                     Row_Span    => Span (S.Max_Span),
                     Column_Span => Span (Natural'Max (1, Natural'Min (S.Max_Span, Cols))),
                     Active      => Below (12) /= 0);
               end;
            end loop;
            Total := Total + N;
            Compare (Cols, Explicit_Rows, Kids, What & " #" & G'Image);
         end;
      end loop;
      Put_Line ("  " & What & ":" & Count'Image & " grids," & Total'Image & " items,"
                & Natural'Image (Differing - Before) & " placed otherwise");
      Assert (Differing = Before, What & ": every grid places as the reference does");
   end Generate;

   procedure Test_Generated is
   begin
      Section ("generated grids against the reference");
      Random_Naturals.Reset (Gen, 2026);
      Generate ((Max_Cols => 6, Wide => False, Many_Words => False, Max_Items => 12, Max_Row => 4, Max_Span => 3,
                 Few_Rows => False, Huge => False), 60_000, "small");
      Generate ((Max_Cols => 8, Wide => False, Many_Words => False, Max_Items => 40, Max_Row => 12, Max_Span => 4,
                 Few_Rows => False, Huge => False), 30_000, "dense");
      Generate ((Max_Cols => 5, Wide => False, Many_Words => False, Max_Items => 40, Max_Row => 3, Max_Span => 3,
                 Few_Rows => True, Huge => False), 20_000, "shared rows");
      Generate ((Max_Cols => 4, Wide => True, Many_Words => False, Max_Items => 150, Max_Row => 30, Max_Span => 70,
                 Few_Rows => False, Huge => False), 3_000, "word boundaries");
      Generate ((Max_Cols => 10, Wide => False, Many_Words => False, Max_Items => 30, Max_Row => 2_000, Max_Span => 300,
                 Few_Rows => False, Huge => False), 3_000, "tall and sparse");
      Generate ((Max_Cols => 40, Wide => False, Many_Words => False, Max_Items => 400, Max_Row => 60, Max_Span => 6,
                 Few_Rows => False, Huge => False), 1_000, "large");
      Generate ((Max_Cols => 3, Wide => False, Many_Words => False, Max_Items => 5, Max_Row => 4, Max_Span => 3,
                 Few_Rows => False, Huge => True), 300, "huge spans");
      Generate ((Max_Cols => 1, Wide => False, Many_Words => True, Max_Items => 80, Max_Row => 20,
                 Max_Span => 200, Few_Rows => False, Huge => False), 1_000, "runs across words");
      Put_Line ("  in all:" & Compared'Image & " grids");
   end Test_Generated;

   ---------------------------------------------------------------------------
   --  Edge cases, by hand.
   ---------------------------------------------------------------------------

   procedure Expect
     (Cols : Positive; Explicit_Rows : Natural; Kids : Grid_Child_Info_Array;
      Rows, Cols_Of, Spans, Col_Spans : Natural_Array; Grid_Rows : Natural; What : String)
   is
      R, C, RS, CS : Natural_Array (Kids'Range);
      N : Natural;
   begin
      Adi.Grid_Placement.Place (Cols, Explicit_Rows, Kids, R, C, RS, CS, N);
      Assert (R = Rows and then C = Cols_Of and then RS = Spans and then CS = Col_Spans
              and then N = Grid_Rows, What);
      Compare (Cols, Explicit_Rows, Kids, What);
   end Expect;

   procedure Test_Edges is
      Before : constant Natural := Differing;
   begin
      Section ("edge cases");

      Expect (3, 0,
              [Item (Column_Span => 10), Item (Row => 2, Column_Span => 10),
               Item (Column => 2, Column_Span => 10)],
              [1, 2, 3], [1, 1, 2], [1, 1, 1], [3, 3, 2], 3,
              "a span wider than the grid is cut to it, or to the columns past its line");

      Expect (2, 0,
              [Item (Row => 1_000, Column => 2), Item, Item (Row => 1_000)],
              [1_000, 1, 1_000], [2, 1, 1], [1, 1, 1], [1, 1, 1], 1_000,
              "an explicit row past the implicit grid adds the rows up to it");

      Expect (1, 0,
              [Item, Item (Column => 1), Item (Row => 2), Item (Column => 5, Row_Span => 2), Item],
              [1, 3, 2, 4, 6], [1, 1, 1, 1, 1], [1, 1, 1, 2, 1], [1, 1, 1, 1, 1], 6,
              "one column stacks every item");

      Expect (2, 0,
              [Item (Row_Span => Max_Grid_Span + 10), Item (Row_Span => Max_Grid_Span), Item],
              [1, 1, Max_Grid_Span + 1], [1, 2, 1], [Max_Grid_Span, Max_Grid_Span, 1], [1, 1, 1],
              Max_Grid_Span + 1,
              "spans past Max_Grid_Span are read as it");

      Expect (2, 0,
              [Item (Row => Natural'Last - 2, Column => 1, Row_Span => 10),
               Item (Row => Natural'Last - 5, Row_Span => 10)],
              [Natural'Last - 2, Natural'Last - 5], [1, 2], [10, 10], [1, 1], Natural'Last,
              "rows past Natural'Last end at it");

      Expect (4, 5,
              [Item (Active => False), Item (Row => 2, Column => 3, Active => False)],
              [1, 1], [1, 1], [1, 1], [1, 1], 5,
              "inactive items take no cells");

      Expect (2, 0, [Item (Active => False)], [1], [1], [1], [1], 1,
              "and make a grid of one row at least");

      Expect (3, 4, [1 .. 0 => Item], [1 .. 0 => 0], [1 .. 0 => 0], [1 .. 0 => 0], [1 .. 0 => 0], 4,
              "no items: the declared rows");

      Expect (3, 0,
              [Item (Row => 1), Item (Row => 1), Item (Row => 1), Item (Row => 1), Item (Row => 1)],
              [1, 1, 1, 1, 1], [1, 2, 3, 1, 1], [1, 1, 1, 1, 1], [1, 1, 1, 1, 1], 1,
              "a full row's next row-only items overlap from its first column on");

      Expect (4, 0,
              [Item (Row => 2, Column => 2, Row_Span => 2), Item (Row_Span => 3, Column_Span => 2),
               Item (Column => 3), Item (Column => 1), Item (Column_Span => 4)],
              [2, 1, 4, 5, 6], [2, 3, 3, 1, 1], [2, 3, 1, 1, 1], [1, 2, 1, 1, 4], 6,
              "the cursor passes spans in row order and never goes back");

      --  Word boundaries: the first free run straddles words.
      declare
         Kids : Grid_Child_Info_Array (1 .. 4);
      begin
         Kids (1) := Item (Row => 1, Column => 1, Column_Span => 62);
         Kids (2) := Item (Row => 1, Column => 66);
         Kids (3) := Item (Column_Span => 3);
         Kids (4) := Item (Column_Span => 70);
         Expect (130, 0, Kids, [1, 1, 1, 2], [1, 66, 63, 1], [1, 1, 1, 1], [62, 1, 3, 70], 2,
                 "runs are found across word boundaries");
      end;

      --  Columns as Context.Columns gives them: 0 is read as 1.
      declare
         Ctx  : Grid_Layout_Context;
         A, B : Grid_Child_Info_Array := [for I in 1 .. 3 => Item];
      begin
         Ctx.Container := (0.0, 0.0, 100.0, 90.0);
         Ctx.Columns := 0;
         Compute_Grid_Layout (Ctx, A);
         Ctx.Columns := 1;
         Compute_Grid_Layout (Ctx, B);
         Assert (Grid_To_Rectangles (A) = Grid_To_Rectangles (B)
                 and then A (3).Computed_Y > A (2).Computed_Y
                 and then A (2).Computed_Y > A (1).Computed_Y,
                 "a grid of no columns lays out as one of one");
      end;

      Assert (Differing = Before, "every edge case places as the reference does");
   end Test_Edges;

   ---------------------------------------------------------------------------
   --  Cost: steps grow with rows times words, not with columns or the
   --  items already placed.
   ---------------------------------------------------------------------------

   procedure Test_Cost is
      use type Interfaces.Unsigned_64;
      Cols  : constant := 1024;
      Words : constant := Cols / 64;
      N     : constant := 4_000;
      Kids  : Kids_Holder (1, N);
      K     : Grid_Child_Info_Array renames Kids.Data.all;
      R, C, RS, CS : Naturals_Holder (1, N);
      Rows  : Natural;
      Spans : Natural := 0;

      procedure Run (What : String; Model : Natural) is
         Steps : Interfaces.Unsigned_64;
      begin
         Adi.Grid_Placement.Place (Cols, 0, K, R.Data.all, C.Data.all, RS.Data.all, CS.Data.all, Rows);
         Steps := Adi.Grid_Placement.Testing.Last_Work;
         Put_Line ("  " & What & ":" & Steps'Image & " steps, model" & Model'Image);
         Assert (Steps <= 4 * Interfaces.Unsigned_64 (Model),
                 What & " takes steps within four times (rows + spans) x (words + 1)");
      end Run;
   begin
      Section ("cost");

      --  Row-only items in one row: once it is full, each overlaps from
      --  the first column. Searching every column would take N x Cols.
      K := [others => Item (Row => 1)];
      Run ("row-only items in one full row", N * (Words + 1));

      --  Tall and short auto items in turn, each column taken by a tall
      --  one: the cursor's window grows and shrinks by the tall span.
      for I in K'Range loop
         K (I) := Item (Row_Span => (if I mod 2 = 1 then 512 else 1), Column_Span => 1 + I mod 3);
         Spans := Spans + K (I).Grid_Row_Span;
      end loop;
      Run ("tall and short auto items in turn", (Spans + Cols) * (Words + 1));
   end Test_Cost;

begin
   Start_Suite ("Grid Placement Test");
   Test_Edges;
   Test_Cost;
   Test_Generated;
   Finish;
end Grid_Placement_Test;
