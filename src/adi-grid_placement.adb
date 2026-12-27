--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Hashed_Maps;
with Ada.Unchecked_Deallocation;
with Adi.CSS_Calc;
with Interfaces;

package body Adi.Grid_Placement is

   subtype Word is Interfaces.Unsigned_64;
   use type Word;
   function Shift_Left (W : Word; N : Natural) return Word renames Interfaces.Shift_Left;
   function Shift_Right (W : Word; N : Natural) return Word renames Interfaces.Shift_Right;

   Word_Bits : constant := 64;
   type Word_Array is array (Positive range <>) of Word;
   type Word_Array_Access is access Word_Array;
   procedure Free is new Ada.Unchecked_Deallocation (Word_Array, Word_Array_Access);

   function Row_Hash (Row : Positive) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod (Row));

   --  A row's bit set by its row, and a column by row.
   package Row_Slot_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type => Positive, Element_Type => Positive,
      Hash => Row_Hash, Equivalent_Keys => "=");

   --  The lowest set bit of a word, by de Bruijn multiplication.
   De_Bruijn : constant Word := 16#03F7_9D71_B4CB_0A89#;
   type Bit_Table is array (Word range 0 .. Word_Bits - 1) of Natural;

   function Make_Bit_Table return Bit_Table is
   begin
      return T : Bit_Table := [others => 0] do
         for I in 0 .. Word_Bits - 1 loop
            T (Shift_Right (Shift_Left (1, I) * De_Bruijn, 58)) := I;
         end loop;
      end return;
   end Make_Bit_Table;

   Bit_Of_Index : constant Bit_Table := Make_Bit_Table;

   --  W's lowest set bit, from 0; W is not 0.
   function Lowest (W : Word) return Natural is
     (Bit_Of_Index (Shift_Right ((W and (-W)) * De_Bruijn, 58)));

   --  The word holding column C, and the bits of word K from column First
   --  to column Last.
   function Word_Of (C : Positive) return Positive is ((C - 1) / Word_Bits + 1);

   function Mask (K : Positive; First, Last : Positive) return Word is
      Base : constant Natural  := (K - 1) * Word_Bits;
      Lo   : constant Natural  := Natural'Max (First, Base + 1) - Base - 1;
      Hi   : constant Natural  := Natural'Min (Last, Base + Word_Bits) - Base - 1;
   begin
      return
        (if Hi - Lo + 1 = Word_Bits then Word'Last
         else Shift_Left (Shift_Left (1, Hi - Lo + 1) - 1, Lo));
   end Mask;

   procedure Tick (Steps : Work_Count := 1) with Inline is
   begin
      Work := Work + Steps;
   end Tick;

   --  Where the last item of a shape went, packing densely: cells are
   --  only ever taken, so the next one goes no earlier.
   type Shape is record
      Column, Row_Span, Col_Span : Natural;
   end record;
   type Cell is record
      Row, Column : Positive := 1;
   end record;
   function Shape_Hash (S : Shape) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod
        ((Long_Long_Integer (S.Column) * 65_599 + Long_Long_Integer (S.Row_Span)) * 65_599
         + Long_Long_Integer (S.Col_Span)));
   package Shape_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type => Shape, Element_Type => Cell, Hash => Shape_Hash, Equivalent_Keys => "=");

   --  The cells items take, and a window of rows the cursor tries.
   --
   --  The window is a queue of rows: a front, Top to Front_Last, keeps
   --  for each of its rows the columns it and the front's rows below it
   --  take (Suffix); a back, Front_Last + 1 to Bottom, keeps the columns
   --  its rows take together. Sliding down a row adds the new bottom row
   --  to the back; once Top passes the front, the window is built again
   --  as a front. Placing an item drops the window.
   type Occupancy is new Ada.Finalization.Limited_Controlled with record
      --  Words of a row the grid's columns reach.
      Words      : Positive := 1;
      --  Rows' bit sets, Stride words to a row, in the order rows are
      --  first taken; Slots of them in use.
      Stride     : Positive := 1;
      Pool       : Word_Array_Access;
      Slots      : Natural := 0;
      Slot_Of    : Row_Slot_Maps.Map;
      --  The last row any item covers.
      Max_Row    : Natural := 0;
      --  The window's rows, none while Top is 0.
      Top        : Natural := 0;
      Bottom     : Natural := 0;
      Front_Last : Natural := 0;
      --  Suffix holds rows Front_First to Stored_Last of the front, Words
      --  to a row; the front's rows past it take nothing.
      Front_First : Positive := 1;
      Stored_Last : Natural := 0;
      Suffix     : Word_Array_Access;
      Back       : Word_Array_Access;
      --  The columns the window takes.
      Window     : Word_Array_Access;
      --  The columns a run of rows takes, read once.
      Scratch    : Word_Array_Access;
   end record;

   overriding procedure Finalize (O : in out Occupancy) is
   begin
      Free (O.Pool);
      Free (O.Suffix);
      Free (O.Back);
      Free (O.Window);
      Free (O.Scratch);
   end Finalize;

   procedure Init (O : in out Occupancy; Cols : Positive) is
   begin
      O.Words   := Word_Of (Cols);
      O.Stride  := O.Words;
      O.Pool    := new Word_Array'(1 .. 4 * O.Words => 0);
      O.Suffix  := new Word_Array'(1 .. O.Words => 0);
      O.Back    := new Word_Array'(1 .. O.Words => 0);
      O.Window  := new Word_Array'(1 .. O.Words => 0);
      O.Scratch := new Word_Array'(1 .. O.Words => 0);
   end Init;

   --  Where row R's bit set starts in Pool, less one; -1 for a row no
   --  item covers.
   function Base_Of (O : Occupancy; R : Positive) return Integer is
      Position : Row_Slot_Maps.Cursor;
   begin
      Tick;
      if R > O.Max_Row then
         return -1;
      end if;
      Position := O.Slot_Of.Find (R);
      return
        (if Row_Slot_Maps.Has_Element (Position)
         then (Row_Slot_Maps.Element (Position) - 1) * O.Stride
         else -1);
   end Base_Of;

   --  Row R's bit set, made empty if it had none.
   function New_Base (O : in out Occupancy; R : Positive) return Natural is
      Base : constant Integer := Base_Of (O, R);
   begin
      if Base >= 0 then
         return Base;
      end if;
      if (O.Slots + 1) * O.Stride > O.Pool'Length then
         declare
            Grown : constant Word_Array_Access :=
              new Word_Array'(1 .. 2 * O.Pool'Length => 0);
         begin
            Grown (1 .. O.Pool'Length) := O.Pool.all;
            Tick (Work_Count (O.Pool'Length));
            Free (O.Pool);
            O.Pool := Grown;
         end;
      end if;
      O.Slots := O.Slots + 1;
      O.Slot_Of.Insert (R, O.Slots);
      O.Max_Row := Natural'Max (O.Max_Row, R);
      return (O.Slots - 1) * O.Stride;
   end New_Base;

   --  The window as a front of rows First to Last.
   procedure Build_Front (O : in out Occupancy; First, Last : Positive) is
      W : constant Positive := O.Words;
   begin
      O.Top         := First;
      O.Bottom      := Last;
      O.Front_Last  := Last;
      O.Front_First := First;
      O.Stored_Last := Natural'Min (Last, O.Max_Row);
      O.Back.all    := [others => 0];
      Tick (Work_Count (W));
      if O.Stored_Last >= First then
         if (O.Stored_Last - First + 1) * W > O.Suffix'Length then
            declare
               Length : constant Positive :=
                 Natural'Max ((O.Stored_Last - First + 1) * W, 2 * O.Suffix'Length);
            begin
               Free (O.Suffix);
               O.Suffix := new Word_Array (1 .. Length);
            end;
         end if;
         --  Below the stored rows nothing is taken.
         O.Window.all := [others => 0];
         Tick (Work_Count (W));
         for R in reverse First .. O.Stored_Last loop
            declare
               Base : constant Integer := Base_Of (O, R);
               At_R : constant Natural := (R - First) * W;
            begin
               if Base >= 0 then
                  for K in 1 .. W loop
                     Tick;
                     O.Window (K) := O.Window (K) or O.Pool (Base + K);
                  end loop;
               end if;
               O.Suffix (At_R + 1 .. At_R + W) := O.Window (1 .. W);
               Tick (Work_Count (W));
            end;
         end loop;
      end if;
   end Build_Front;

   --  Moves the window to rows First to Last, and Window to the columns
   --  they take.
   procedure Set_Window (O : in out Occupancy; First, Last : Positive) is
      W : constant Positive := O.Words;
   begin
      if O.Top > 0 and then First = O.Top and then Last = O.Bottom then
         return;
      elsif O.Top > 0
        and then O.Bottom < Natural'Last
        and then First = O.Top + 1 and then Last = O.Bottom + 1
        and then First <= O.Front_Last
      then
         --  Down a row: the new bottom row joins the back.
         O.Top    := First;
         O.Bottom := Last;
         declare
            Base : constant Integer := Base_Of (O, Last);
         begin
            if Base >= 0 then
               for K in 1 .. W loop
                  Tick;
                  O.Back (K) := O.Back (K) or O.Pool (Base + K);
               end loop;
            end if;
         end;
      else
         Build_Front (O, First, Last);
      end if;

      if O.Top <= O.Stored_Last then
         declare
            At_Top : constant Natural := (O.Top - O.Front_First) * W;
         begin
            for K in 1 .. W loop
               Tick;
               O.Window (K) := O.Suffix (At_Top + K) or O.Back (K);
            end loop;
         end;
      else
         O.Window (1 .. W) := O.Back (1 .. W);
         Tick (Work_Count (W));
      end if;
   end Set_Window;

   --  Takes rows First to Last of columns C to C + CS - 1.
   procedure Mark (O : in out Occupancy; First, Last : Positive; C, CS : Positive) is
   begin
      O.Top := 0;
      for R in First .. Last loop
         declare
            Base : constant Natural := New_Base (O, R);
         begin
            for K in Word_Of (C) .. Word_Of (C + CS - 1) loop
               Tick;
               O.Pool (Base + K) := O.Pool (Base + K) or Mask (K, C, C + CS - 1);
            end loop;
         end;
      end loop;
   end Mark;

   --  The columns rows First to Last take, into Scratch.
   procedure Union (O : in out Occupancy; First, Last : Positive) is
   begin
      O.Scratch.all := [others => 0];
      Tick (Work_Count (O.Words));
      for R in First .. Natural'Min (Last, O.Max_Row) loop
         declare
            Base : constant Integer := Base_Of (O, R);
         begin
            if Base >= 0 then
               for K in 1 .. O.Words loop
                  Tick;
                  O.Scratch (K) := O.Scratch (K) or O.Pool (Base + K);
               end loop;
            end if;
         end;
      end loop;
   end Union;

   --  Whether row R takes any of columns C to C + CS - 1.
   function Blocked (O : Occupancy; R : Positive; C, CS : Positive) return Boolean is
      Base : constant Integer := Base_Of (O, R);
   begin
      if Base < 0 then
         return False;
      end if;
      for K in Word_Of (C) .. Word_Of (C + CS - 1) loop
         Tick;
         if (O.Pool (Base + K) and Mask (K, C, C + CS - 1)) /= 0 then
            return True;
         end if;
      end loop;
      return False;
   end Blocked;

   --  The first column from C on whose bit in Taken is Set; past the last
   --  word's bits when there is none.
   function Next (Taken : Word_Array; C : Positive; Set : Boolean) return Positive is
      K : Positive := Word_Of (C);
      W : Word;
   begin
      if K > Taken'Last then
         return C;
      end if;
      W := (if Set then Taken (K) else not Taken (K))
        and Shift_Left (Word'Last, (C - 1) mod Word_Bits);
      Tick;
      while W = 0 loop
         Tick;
         K := K + 1;
         if K > Taken'Last then
            return Taken'Last * Word_Bits + 1;
         end if;
         W := (if Set then Taken (K) else not Taken (K));
      end loop;
      return (K - 1) * Word_Bits + Lowest (W) + 1;
   end Next;

   --  The first column from From to Last_Start that starts Span columns
   --  Taken leaves free; 0 for none. Last_Start + Span - 1 is within the
   --  grid.
   function Find_Run
     (Taken : Word_Array; From, Last_Start, Span : Positive) return Natural
   is
      C : Positive := From;
   begin
      while C <= Last_Start loop
         declare
            Free_At : constant Positive := Next (Taken, C, Set => False);
         begin
            exit when Free_At > Last_Start;
            declare
               Taken_At : constant Positive := Next (Taken, Free_At, Set => True);
            begin
               if Taken_At - Free_At >= Span then
                  return Free_At;
               end if;
               C := Taken_At + 1;
            end;
         end;
      end loop;
      return 0;
   end Find_Run;

   --  The first row from From on where rows of Span rows take none of
   --  columns C to C + CS - 1.
   function First_Free_Row (O : Occupancy; From, Span : Positive; C, CS : Positive) return Positive is
      R : Positive := From;
      K : Positive := From;
   begin
      loop
         exit when K > O.Max_Row;
         if Blocked (O, K, C, CS) then
            R := K + 1;
         end if;
         exit when K >= Last_Row (R, Span);
         K := K + 1;
      end loop;
      return R;
   end First_Free_Row;

   procedure Place
     (Columns      : in out Natural;
      Rows         : in out Natural;
      Most_Columns : Positive;
      Most_Rows    : Positive;
      Dense        : Boolean;
      Children     : Grid_Child_Info_Array;
      Row_Start    : out Natural_Array;
      Col_Start    : out Natural_Array;
      Row_Span     : out Natural_Array;
      Col_Span     : out Natural_Array;
      Charge       : access procedure (Steps : Natural) := null)
   is
      Cols    : Natural renames Columns;
      O       : Occupancy;
      Charged : Work_Count := 0;
      --  The columns there may come to be.
      Room    : Natural;

      procedure Put (I : Positive; At_Row, C : Positive) is
         R    : constant Positive := Positive'Min (At_Row, Most_Rows);
         Last : constant Positive := Positive'Min (Last_Row (R, Row_Span (I)), Most_Rows);
      begin
         Row_Start (I) := R;
         Col_Start (I) := C;
         Mark (O, R, Last, C, Col_Span (I));
         Rows := Natural'Max (Rows, Last);
         if Charge /= null then
            Charge (Natural (Work_Count'Min (Work - Charged, Work_Count (Natural'Last))));
            Charged := Work;
         end if;
      end Put;
   begin
      Work := 0;
      if Children'Length = 0 then
         return;
      end if;

      --  The columns the items' lines and spans need; those with only a
      --  row may take more, one after another at worst.
      if Cols < Most_Columns then
         for Child of Children loop
            Cols := Natural'Max
              (Cols,
               Natural'Min
                 (Most_Columns,
                  Natural'Max (1, Natural'Min (Child.Grid_Column, Most_Columns))
                  + Natural'Max (1, Natural'Min (Child.Grid_Column_Span, Max_Grid_Span)) - 1));
         end loop;
         Cols := Natural'Max (Cols, 1);
      end if;
      Room := Cols;
      for Child of Children loop
         exit when Room = Most_Columns;
         if Child.Grid_Column = 0 and then Child.Grid_Row > 0 then
            Room := Natural'Min
              (Most_Columns,
               Room + Natural'Max (1, Natural'Min (Child.Grid_Column_Span, Max_Grid_Span)));
         end if;
      end loop;
      Init (O, Room);

      --  Spans first: a span never reaches past the last column.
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
         end;
      end loop;

      --  Both lines.
      for I in Children'Range loop
         if Children (I).Grid_Column > 0 and then Children (I).Grid_Row > 0 then
            Put (I, Children (I).Grid_Row, Natural'Min (Children (I).Grid_Column, Cols));
         end if;
      end loop;

      --  Only a row.
      declare
         --  Each row's column after the last item this step placed in it.
         Cursors : Row_Slot_Maps.Map;
      begin
         for I in Children'Range loop
            if Children (I).Grid_Column = 0 and then Children (I).Grid_Row > 0 then
               declare
                  R     : constant Positive := Children (I).Grid_Row;
                  Last  : constant Positive := Room - Col_Span (I) + 1;
                  From  : Positive := 1;
                  Found : Natural := 0;
               begin
                  if not Dense and then Cursors.Contains (R) then
                     From := Cursors.Element (R);
                  end if;
                  if From <= Last then
                     Union (O, R, Last_Row (R, Row_Span (I)));
                     Found := Find_Run (O.Scratch.all, From, Last, Col_Span (I));
                  end if;
                  Put (I, R, (if Found > 0 then Found else 1));
                  Cursors.Include (R, Col_Start (I) + Col_Span (I));
                  Cols := Natural'Max (Cols, Col_Start (I) + Col_Span (I) - 1);
               end;
            end if;
         end loop;
      end;
      O.Words := Word_Of (Cols);

      --  The rest, by the cursor.
      declare
         Cursor   : Cell;
         Cursor_R : Positive renames Cursor.Row;
         Cursor_C : Positive renames Cursor.Column;
         Lasts    : Shape_Maps.Map;
         Position : Shape_Maps.Cursor;
         Key      : Shape;
      begin
         for I in Children'Range loop
            if Children (I).Grid_Row = 0 then
               if Dense then
                  Key := (Natural'Min (Children (I).Grid_Column, Cols), Row_Span (I), Col_Span (I));
                  Position := Lasts.Find (Key);
                  Cursor := (if Shape_Maps.Has_Element (Position)
                             then Shape_Maps.Element (Position) else (others => <>));
               end if;
               if Children (I).Grid_Column > 0 then
                  declare
                     C : constant Positive := Natural'Min (Children (I).Grid_Column, Cols);
                  begin
                     if not Dense and then C < Cursor_C then
                        Cursor_R := Cursor_R + 1;
                     end if;
                     Cursor_C := C;
                     Cursor_R := First_Free_Row (O, Cursor_R, Row_Span (I), C, Col_Span (I));
                  end;
               else
                  loop
                     if Cursor_C + Col_Span (I) - 1 <= Cols then
                        Set_Window (O, Cursor_R, Last_Row (Cursor_R, Row_Span (I)));
                        declare
                           Found : constant Natural :=
                             Find_Run (O.Window.all, Cursor_C, Cols - Col_Span (I) + 1, Col_Span (I));
                        begin
                           if Found > 0 then
                              Cursor_C := Found;
                              exit;
                           end if;
                        end;
                     end if;
                     Cursor_R := Cursor_R + 1;
                     Cursor_C := 1;
                  end loop;
               end if;
               Put (I, Cursor_R, Cursor_C);
               if Dense then
                  Lasts.Include (Key, Cursor);
               end if;
            end if;
         end loop;
      end;
   end Place;

   ---------------------------------------------------------------------------
   --  Grid_Frame
   ---------------------------------------------------------------------------

   type Flag_Array is array (Positive range <>) of Boolean;
   package Heap_Flags is new Adi.Heap_Arrays (Boolean, Flag_Array, False);
   package Heap_Pixels is new Adi.Heap_Arrays (Pixel_Type, Pixel_Array, 0.0);
   package Heap_Tracks is new Adi.Heap_Arrays
     (Sizing_Track, Sizing_Track_Array, (others => <>));

   procedure Free is new Ada.Unchecked_Deallocation (Pixel_Array, Pixel_Array_Access);

   overriding procedure Finalize (G : in out Grid_Frame) is
   begin
      Free (G.Cols.Sizes);
      Free (G.Rows.Sizes);
   end Finalize;

   function Gap_Of (G : Gap_Value; Axis : Grid_Axis) return Length_Value is
     (case G.Kind is
         when Gap_Uniform  => G.All_Gap,
         when Gap_Separate => (if Axis = Row_Axis then G.Row_Gap else G.Column_Gap));

   function Repeats_Of
     (Style : Resolved_Style;
      Axis  : Grid_Axis;
      Size, Least, Most : Pixel_Type;
      To_Px : not null access function (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type)
      return Positive
   is
      List  : constant Grid_Track_List :=
        (if Axis = Column_Axis then Grid_Column_Tracks (Style) else Grid_Row_Tracks (Style));
      Limit : constant Positive :=
        (if Axis = Column_Axis then Max_Grid_Columns else Max_Grid_Row_Line);
      Space : constant Pixel_Type :=
        (if Size >= 0.0 then Size elsif Most /= Pixel_Type'Last then Most else Least);
      Gap   : constant Pixel_Type := Pixel_Type'Max
        (0.0, To_Px (Gap_Of (Style.Gap, Axis), Pixel_Type'Max (0.0, Size)));
      --  The least repetitions that fill Space, not the most it holds.
      Fill  : constant Boolean := Size < 0.0 and then Most = Pixel_Type'Last;
      --  Rounding does not cost a repetition.
      Slack : constant := 1.0 / 64.0;
      Width : Positive;
      --  What a repetition and the other tracks take, each its gap.
      Each  : Long_Float := 0.0;
      Free  : Long_Float := Long_Float (Space) + Long_Float (Gap);

      function Size_Of (T : Grid_Track) return Long_Float is
        (Long_Float
           (Pixel_Type'Max
              (0.0,
               Pixel_Type'Max
                 ((if T.Min.Kind = By_Length then To_Px (T.Min.Length, Space) else 0.0),
                  (if T.Max.Kind = By_Length then To_Px (T.Max.Length, Space) else 0.0)))));
   begin
      if List.Repeat.Kind = No_Auto_Repeat then
         return 1;
      end if;
      Width := List.Repeat.Last - List.Repeat.First + 1;
      for I in 1 .. List.Count loop
         if I in List.Repeat.First .. List.Repeat.Last then
            Each := Each + Long_Float'Max (1.0, Size_Of (List.Tracks (I))) + Long_Float (Gap);
         else
            Free := Free - Size_Of (List.Tracks (I)) - Long_Float (Gap);
         end if;
      end loop;
      return
        Positive
          (Long_Float'Max
             (1.0,
              Long_Float'Min
                (Long_Float ((Limit - (List.Count - Width)) / Width),
                 (if Fill then Long_Float'Ceiling ((Free - Slack) / Each)
                  else Long_Float'Floor ((Free + Slack) / Each)))));
   end Repeats_Of;

   procedure Start_Grid (G : in out Grid_Frame; Style : Resolved_Style) is
   begin
      G.Explicit := Make_Explicit_Grid (Style, G.Cols.Repeats, G.Rows.Repeats);
      G.Explicit.Columns := Natural'Min (G.Explicit.Columns, Max_Grid_Columns);
      G.Explicit.Explicit_Rows := Natural'Min (G.Explicit.Explicit_Rows, Max_Grid_Row_Line);
   end Start_Grid;

   procedure Put_On_Lines (G : in out Grid_Frame; I : Positive; Item : Resolved_Style) is
   begin
      Place_Lines
        (G.Explicit, Item, G.Cols.Lines_H.Data (I), G.Rows.Lines_H.Data (I),
         G.Kids_H.Data (I).Grid_Column_Span, G.Kids_H.Data (I).Grid_Row_Span);
   end Put_On_Lines;

   function Columns_Reached (G : Grid_Frame) return Positive is
      Lines, Spans : Natural := 0;
   begin
      for I in 1 .. G.Count loop
         Lines := Natural'Max (Lines, G.Cols.Lines_H.Data (I));
         Spans := Natural'Min
           (Max_Grid_Columns,
            Spans + Natural'Min (Max_Grid_Columns, G.Kids_H.Data (I).Grid_Column_Span));
      end loop;
      return Positive'Max (1, Natural'Min (Lines, Max_Grid_Columns) + Spans);
   end Columns_Reached;

   procedure Place_Items
     (G      : in out Grid_Frame;
      Style  : Resolved_Style;
      Charge : access procedure (Steps : Natural) := null)
   is
      Kids      : Grid_Child_Info_Array renames G.Kids_H.Data.all;
      By_Column : constant Boolean := Style.Grid_Auto_Flow in Flow_Column | Flow_Column_Dense;
      Dense     : constant Boolean := Style.Grid_Auto_Flow in Flow_Row_Dense | Flow_Column_Dense;
      --  The tracks of each axis, and the row spans the items take so far.
      Columns, Rows : Natural;
      Row_Spans : Natural := 0;

      --  The implicit tracks before Explicit ones, Most in all.
      function Lead (Lines : Line_Array; Explicit, Most : Natural) return Natural is
         First : Integer := 1;
      begin
         for Line of Lines loop
            if Line /= Auto_Line then
               First := Integer'Min (First, Line);
            end if;
         end loop;
         return Natural'Min (1 - First, Most - Explicit);
      end Lead;

      --  Line past Lead tracks, 0 for auto; the tracks before the first
      --  there is are cut from Span.
      procedure Shift (Line : Integer; Lead : Natural; Start, Span : in out Natural) is
      begin
         Start := (if Line = Auto_Line then 0 else Integer'Max (1, Line + Lead));
         if Start > 0 and then Line + Lead < 1 then
            Span := Integer'Max (1, Span + Line + Lead - 1);
         end if;
      end Shift;
   begin
      G.Cols.Lead := Lead (G.Cols.Lines_H.Data.all, G.Explicit.Columns, Max_Grid_Columns);
      G.Rows.Lead := Lead (G.Rows.Lines_H.Data.all, G.Explicit.Explicit_Rows, Max_Grid_Row_Line);
      Columns := G.Cols.Lead + G.Explicit.Columns;
      Rows := G.Rows.Lead + G.Explicit.Explicit_Rows;

      for I in Kids'Range loop
         declare
            Kid : Grid_Child_Info renames Kids (I);
         begin
            Shift (G.Cols.Lines_H.Data (I), G.Cols.Lead, Kid.Grid_Column, Kid.Grid_Column_Span);
            Shift (G.Rows.Lines_H.Data (I), G.Rows.Lead, Kid.Grid_Row, Kid.Grid_Row_Span);
            Kid.Grid_Column := Natural'Min (Kid.Grid_Column, Max_Grid_Columns);
            Kid.Grid_Row := Natural'Min (Kid.Grid_Row, Max_Grid_Row_Line);
            Kid.Grid_Row_Span := Natural'Min (Kid.Grid_Row_Span, Max_Grid_Row_Line);
            if Kid.Grid_Row_Span - 1 > Max_Grid_Row_Spans - Row_Spans then
               Kid.Grid_Row_Span := 1;
            end if;
            Row_Spans := Row_Spans + (Kid.Grid_Row_Span - 1);
            if By_Column then
               Kid := (Grid_Column      => Kid.Grid_Row,
                       Grid_Row         => Kid.Grid_Column,
                       Grid_Column_Span => Kid.Grid_Row_Span,
                       Grid_Row_Span    => Kid.Grid_Column_Span);
            end if;
         end;
      end loop;

      if By_Column then
         Place
           (Columns      => Rows,
            Rows         => Columns,
            Most_Columns => Natural'Last,
            Most_Rows    => Max_Grid_Columns,
            Dense        => Dense,
            Children     => Kids,
            Row_Start    => G.Cols.First_H.Data.all,
            Col_Start    => G.Rows.First_H.Data.all,
            Row_Span     => G.Cols.Span_H.Data.all,
            Col_Span     => G.Rows.Span_H.Data.all,
            Charge       => Charge);
      else
         Place
           (Columns      => Columns,
            Rows         => Rows,
            Most_Columns => Max_Grid_Columns,
            Most_Rows    => Natural'Last,
            Dense        => Dense,
            Children     => Kids,
            Row_Start    => G.Rows.First_H.Data.all,
            Col_Start    => G.Cols.First_H.Data.all,
            Row_Span     => G.Rows.Span_H.Data.all,
            Col_Span     => G.Cols.Span_H.Data.all,
            Charge       => Charge);
      end if;
      G.Cols.Sizes := new Pixel_Array'(1 .. Columns => 0.0);
      G.Rows.Sizes := new Pixel_Array'(1 .. Rows => 0.0);
      for I in Kids'Range loop
         G.Cols.Span_H.Data (I) :=
           Natural'Min (G.Cols.Span_H.Data (I), Columns - G.Cols.First_H.Data (I) + 1);
         G.Cols.Covered := G.Cols.Covered + G.Cols.Span_H.Data (I);
         G.Rows.Covered := G.Rows.Covered + G.Rows.Span_H.Data (I);
      end loop;
   end Place_Items;

   procedure Set_Need
     (G    : in out Grid_Frame; Axis : Grid_Axis; I : Positive;
      Least, Most, Min_Content, Max_Content, Margins : Pixel_Type;
      Definite, Automatic : Boolean)
   is
      function Outer (Size : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max
           (0.0, Pixel_Type'Max (Least, Pixel_Type'Min (Most, Size)) + Margins));

      Min_C : constant Pixel_Type := Outer (Min_Content);

      function Need (A : Axis_Frame) return Track_Item is
        (First       => A.First_H.Data (I),
         Span        => A.Span_H.Data (I),
         --  A size that is not auto gives its min-content contribution
         --  as its least (12.5).
         Least       => (if Definite then Min_C else Outer (Least)),
         Automatic   => (if Definite or else Automatic then Min_C else 0.0),
         Min_Content => Min_C,
         Max_Content => Outer (Max_Content));
   begin
      G.Needs_H.Data (I) := (if Axis = Column_Axis then Need (G.Cols) else Need (G.Rows));
   end Set_Need;

   --  What the tracks of one axis are written as: Lead implicit ones, the
   --  template's, its auto-repeat repeated Repeats times, and implicit
   --  ones again. Counted: how many it names where it has no sizes.
   type Axis_Tracks is record
      Template, Auto : Grid_Track_List;
      Counted, Lead  : Natural;
      Repeats        : Positive;
   end record;

   --  The size track T of the axis is written with (CSS Grid 7.6).
   function Track_At (A : Axis_Tracks; T : Positive) return Grid_Track is
      List   : Grid_Track_List renames A.Template;
      Listed : constant Natural :=
        (if List.Count > 0 then Track_Count (List, A.Repeats) else A.Counted);
      I      : constant Integer := T - A.Lead;
   begin
      if I in 1 .. Listed then
         if List.Count = 0 then
            return Fr_Track (1.0);
         elsif List.Repeat.Kind = No_Auto_Repeat or else I < List.Repeat.First then
            return List.Tracks (I);
         end if;
         declare
            Width : constant Positive := List.Repeat.Last - List.Repeat.First + 1;
            After : constant Integer := I - (A.Repeats - 1) * Width;
         begin
            return List.Tracks
              (if After > List.Repeat.Last then After
               else List.Repeat.First + (I - List.Repeat.First) mod Width);
         end;
      elsif A.Auto.Count = 0 then
         return Auto_Track;
      end if;
      --  The pattern runs on after the template and backwards before it.
      return A.Auto.Tracks
        ((if I < 1 then A.Auto.Count - (-I) mod A.Auto.Count
          else 1 + (I - Listed - 1) mod A.Auto.Count));
   end Track_At;

   --  The axis A of a grid sized over the items' Needs, Gap between two.
   procedure Size_Axis
     (A       : in out Axis_Frame;
      Written : Axis_Tracks;
      Needs   : Track_Item_Array;
      Gap     : Length_Value;
      Space   : Track_Space;
      Stretch : Boolean;
      To_Px   : not null access function (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type)
   is
      Tracks_H : Heap_Tracks.Holder (1, A.Sizes'Last);
      Tracks   : Sizing_Track_Array renames Tracks_H.Data.all;

      --  Whether L has a size: a percentage of no definite one is auto
      --  (CSS Grid 7.2.1).
      function Sized (L : Length_Value) return Boolean is
        (Space.Kind = Definite or else not Adi.CSS_Calc.Has_Percent (L));
      function Px_Of (L : Length_Value) return Pixel_Type is
        (Pixel_Type'Max (0.0, To_Px (L, (if Space.Kind = Definite then Space.Size else 0.0))));

      function Maximum (M : Track_Max) return Sizing_Max is
        (case M.Kind is
            when By_Length      =>
              (if Sized (M.Length) then (By_Length, Px_Of (M.Length)) else (Kind => By_Auto)),
            when By_Auto        => (Kind => By_Auto),
            when By_Min_Content => (Kind => By_Min_Content),
            when By_Max_Content => (Kind => By_Max_Content),
            when By_Flex        => (By_Flex, M.Factor));

      function Minimum (M : Track_Min) return Sizing_Min is
        (case M.Kind is
            when By_Length      =>
              (if Sized (M.Length) then (By_Length, Px_Of (M.Length)) else (Kind => By_Auto)),
            when By_Auto        => (Kind => By_Auto),
            when By_Min_Content => (Kind => By_Min_Content),
            when By_Max_Content => (Kind => By_Max_Content));

      function To_Sizing (T : Grid_Track) return Sizing_Track is
        (case T.Form is
            when Track_Minmax      => (Minimum (T.Min), Maximum (T.Max), others => <>),
            when Track_Fit_Content =>
              ((Kind => By_Auto), (Kind => By_Max_Content),
               (if Sized (T.Limit) then Px_Of (T.Limit) else Pixel_Type'Last)));
   begin
      A.Gap := Px_Of (Gap);
      for T in Tracks'Range loop
         Tracks (T) := To_Sizing (Track_At (Written, T));
      end loop;
      --  An auto-fit's tracks no item covers collapse, each with a gap:
      --  less than nothing, by which Find_Cells knows them.
      if Written.Template.Repeat.Kind = Auto_Fit then
         declare
            Held  : Heap_Flags.Holder (1, A.Sizes'Last);
            Collapsed : constant Pixel_Type := -Pixel_Type'Max (A.Gap, 1.0E-30);
            First : constant Positive := Written.Lead + Written.Template.Repeat.First;
            Last  : constant Positive :=
              Written.Lead + Track_Count (Written.Template, Written.Repeats)
              - (Written.Template.Count - Written.Template.Repeat.Last);
         begin
            for N of Needs loop
               for T in N.First .. N.First + N.Span - 1 loop
                  Held.Data (T) := True;
               end loop;
            end loop;
            for T in First .. Positive'Min (Last, Tracks'Last) loop
               if not Held.Data (T) then
                  Tracks (T) := ((By_Length, Collapsed), (By_Length, Collapsed), others => <>);
               end if;
            end loop;
         end;
      end if;
      Size_Tracks (Tracks, Needs, A.Gap, Space, Stretch, A.Sizes.all);
   end Size_Axis;

   function Written_Columns (G : Grid_Frame; Style : Resolved_Style) return Axis_Tracks is
     (Template => Grid_Column_Tracks (Style),
      Auto     => Tracks_Of (Style.Auto_Columns),
      Counted  => Natural (Style.Grid_Columns),
      Lead     => G.Cols.Lead,
      Repeats  => G.Cols.Repeats);

   function In_Flexible (G : Grid_Frame; Style : Resolved_Style; I : Positive) return Boolean is
      Written : constant Axis_Tracks := Written_Columns (G, Style);
      First   : constant Positive := G.Cols.First_H.Data (I);
   begin
      return
        (for some T in First .. First + G.Cols.Span_H.Data (I) - 1 =>
           (declare Track : constant Grid_Track := Track_At (Written, T);
            begin Track.Form = Track_Minmax and then Track.Max.Kind = By_Flex));
   end In_Flexible;

   procedure Size_Columns
     (G     : in out Grid_Frame;
      Style : Resolved_Style;
      Space : Track_Space;
      To_Px : not null access function (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type)
   is
   begin
      Size_Axis
        (G.Cols, Written_Columns (G, Style), G.Needs_H.Data.all, Gap_Of (Style.Gap, Column_Axis),
         Space,
         Stretch => Style.Justify_Content in Normal | Stretch,
         To_Px   => To_Px);
   end Size_Columns;

   procedure Size_Rows
     (G      : in out Grid_Frame;
      Style  : Resolved_Style;
      Space  : Track_Space;
      To_Px  : not null access function (L : Length_Value; Of_Size : Pixel_Type) return Pixel_Type;
      Height : out Pixel_Type)
   is
      Written : constant Axis_Tracks :=
        (Template => Grid_Row_Tracks (Style),
         Auto     => Tracks_Of (Style.Auto_Rows),
         --  A row counted has no size of its own.
         Counted  => 0,
         Lead     => G.Rows.Lead,
         Repeats  => G.Rows.Repeats);
      Gap     : constant Length_Value := Gap_Of (Style.Gap, Row_Axis);

      procedure Size (Space : Track_Space) is
      begin
         Size_Axis
           (G.Rows, Written, G.Needs_H.Data.all, Gap, Space,
            Stretch => Style.Align_Content in Normal | Stretch,
            To_Px   => To_Px);
      end Size;

      function Of_Height (List : Grid_Track_List) return Boolean is
        (for some T of List.Tracks (1 .. List.Count) =>
           (case T.Form is
               when Track_Minmax      =>
                 (T.Min.Kind = By_Length and then Adi.CSS_Calc.Has_Percent (T.Min.Length))
                 or else (T.Max.Kind = By_Length
                          and then Adi.CSS_Calc.Has_Percent (T.Max.Length)),
               when Track_Fit_Content => Adi.CSS_Calc.Has_Percent (T.Limit)));
   begin
      Size (Space);
      if Space.Kind = Definite then
         Height := Space.Size;
         return;
      end if;
      Height := Tracks_Extent (G.Rows.Sizes.all, G.Rows.Gap);
      if Adi.CSS_Calc.Has_Percent (Gap)
        or else Of_Height (Written.Template)
        or else Of_Height (Written.Auto)
      then
         Size ((Definite, Pixel_Type'Max (Space.Least, Pixel_Type'Min (Space.Most, Height))));
      end if;
   end Size_Rows;

   procedure Find_Cells (G : in out Grid_Frame; Style : Resolved_Style; Box : Rectangle) is
      RTL : constant Boolean := Style.Direction = Dir_RTL;

      --  Where each track starts, in Space shared out as How has it. A
      --  collapsed one takes no share (CSS Grid 7.2.3.2).
      procedure Start_Tracks
        (A      : Axis_Frame;
         Space  : Pixel_Type;
         How    : Justify_Content_Value;
         Starts : out Pixel_Array)
      is
         Count          : Natural := 0;
         At_Px, Between : Pixel_Type;
      begin
         for Size of A.Sizes.all loop
            Count := Count + Boolean'Pos (Size >= 0.0);
         end loop;
         Distribute (How, Space - Tracks_Extent (A.Sizes.all, A.Gap), Count, At_Px, Between);
         for T in Starts'Range loop
            Starts (T) := At_Px;
            At_Px := At_Px + A.Sizes (T) + A.Gap + (if A.Sizes (T) < 0.0 then 0.0 else Between);
         end loop;
      end Start_Tracks;

      Lefts_H : Heap_Pixels.Holder (1, G.Cols.Sizes'Last);
      Tops_H  : Heap_Pixels.Holder (1, G.Rows.Sizes'Last);
      Lefts   : Pixel_Array renames Lefts_H.Data.all;
      Tops    : Pixel_Array renames Tops_H.Data.all;
   begin
      Start_Tracks (G.Cols, Box.Width, Sided (Style.Justify_Content, not RTL), Lefts);
      Start_Tracks (G.Rows, Box.Height, To_Justify (Style.Align_Content), Tops);
      for I in 1 .. G.Count loop
         declare
            Col : constant Positive := G.Cols.First_H.Data (I);
            Row : constant Positive := G.Rows.First_H.Data (I);
            Last_Col : constant Positive := Col + G.Cols.Span_H.Data (I) - 1;
            Last_Row : constant Positive := Row + G.Rows.Span_H.Data (I) - 1;
            W : constant Pixel_Type := Lefts (Last_Col) + G.Cols.Sizes (Last_Col) - Lefts (Col);
         begin
            G.Cells_H.Data (I) :=
              --  In rtl column 1 is at the right.
              (X      => Box.X + (if RTL then Box.Width - Lefts (Col) - W else Lefts (Col)),
               Y      => Box.Y + Tops (Row),
               Width  => Pixel_Type'Max (0.0, W),
               Height => Pixel_Type'Max
                 (0.0, Tops (Last_Row) + G.Rows.Sizes (Last_Row) - Tops (Row)));
         end;
      end loop;
   end Find_Cells;

   --  How Item sits in its cell in a grid of Style.
   function Alignment (Item, Style : Resolved_Style; Axis : Grid_Axis) return Align_Self_Value is
     (case Axis is
         when Column_Axis =>
           Used_Justify_Self
             (Item.Justify_Self, Style.Justify_Items, Item.Direction, Style.Direction),
         when Row_Axis    =>
           Used_Align_Self (Item.Align_Self, Style.Align_Items, Swapped => False));

   function Fills
     (Item, Style : Resolved_Style; Axis : Grid_Axis; Replaced : Boolean := False) return Boolean
   is
      Align : constant Align_Self_Value := Alignment (Item, Style, Axis);
      Size  : constant Size_Value :=
        (if Axis = Column_Axis then Item.Width else Item.Height);
   begin
      return Size.Kind = Auto
        and then Align in Normal | Stretch
        and then not (Replaced and then Align = Normal)
        and then Item.Margin (if Axis = Column_Axis then Left else Top).Kind /= Auto
        and then Item.Margin (if Axis = Column_Axis then Right else Bottom).Kind /= Auto;
   end Fills;

   function Item_Extent
     (Size  : Size_Value;
      Fills : Boolean;
      Declared, Least, Most, Room, Min_Content, Max_Content, Insets : Pixel_Type)
      return Pixel_Type is
     (Pixel_Type'Max
        (Least,
         Pixel_Type'Min
           (Most,
            (if Declared /= Pixel_Type'Last then Declared
             --  A percentage of nothing.
             elsif Size.Kind = Fixed then Insets
             elsif Fills then Pixel_Type'Max (0.0, Room)
             elsif Size.Kind = CSS_Styles.Min_Content then Min_Content
             elsif Size.Kind = CSS_Styles.Max_Content then Max_Content
             else Pixel_Type'Min
                    (Max_Content, Pixel_Type'Max (Min_Content, Pixel_Type'Max (0.0, Room)))))));

   function In_Cell
     (Cell : Rectangle; Size : Size_2D; Margin : Edge_Pixels; Item, Style : Resolved_Style)
      return Rectangle
   is
      RTL : constant Boolean := Style.Direction = Dir_RTL;

      --  How far from its start side the box sits that leaves Free.
      function Offset (Axis : Grid_Axis; Before, After : Edge; Free : Pixel_Type)
        return Pixel_Type
      is
         Auto_Before : constant Boolean := Item.Margin (Before).Kind = Auto;
         Auto_After  : constant Boolean := Item.Margin (After).Kind = Auto;
      begin
         if Free > 0.0 and then (Auto_Before or else Auto_After) then
            return (if not Auto_Before then 0.0 elsif Auto_After then Free / 2.0 else Free);
         end if;
         return
           (case Alignment (Item, Style, Axis) is
               when Center   => Free / 2.0,
               when Flex_End => Free,
               when others   => 0.0);
      end Offset;

      From_Start : constant Pixel_Type :=
        Offset (Column_Axis, (if RTL then Right else Left), (if RTL then Left else Right),
                Cell.Width - Margin.Left - Margin.Right - Size.Width);
      From_Top   : constant Pixel_Type :=
        Offset (Row_Axis, Top, Bottom, Cell.Height - Margin.Top - Margin.Bottom - Size.Height);
   begin
      return
        (X      => (if RTL then Cell.X + Cell.Width - Margin.Right - From_Start - Size.Width
                    else Cell.X + Margin.Left + From_Start),
         Y      => Cell.Y + Margin.Top + From_Top,
         Width  => Size.Width,
         Height => Size.Height);
   end In_Cell;

end Adi.Grid_Placement;
