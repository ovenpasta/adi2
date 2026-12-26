--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Hashed_Maps;
with Ada.Finalization;
with Ada.Unchecked_Deallocation;
with Interfaces;

package body Adi.Grid_Placement is

   use Adi.Layout_Util;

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
   package Row_Column_Maps renames Row_Slot_Maps;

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
     (Columns       : Positive;
      Explicit_Rows : Natural;
      Children      : Adi.Layout_Util.Grid_Child_Info_Array;
      Row_Start     : out Natural_Array;
      Col_Start     : out Natural_Array;
      Row_Span      : out Natural_Array;
      Col_Span      : out Natural_Array;
      Rows          : out Natural)
   is
      Cols : Natural := Columns;
   begin
      Rows := Explicit_Rows;
      Place (Cols, Rows, Columns, Natural'Last, False,
             Children, Row_Start, Col_Start, Row_Span, Col_Span);
   end Place;

   procedure Place
     (Columns      : in out Natural;
      Rows         : in out Natural;
      Most_Columns : Positive;
      Most_Rows    : Positive;
      Dense        : Boolean;
      Children     : Adi.Layout_Util.Grid_Child_Info_Array;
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
            if Child.Active then
               Cols := Natural'Max
                 (Cols,
                  Natural'Min
                    (Most_Columns,
                     Natural'Max (1, Natural'Min (Child.Grid_Column, Most_Columns))
                     + Natural'Max (1, Natural'Min (Child.Grid_Column_Span, Max_Grid_Span)) - 1));
            end if;
         end loop;
         Cols := Natural'Max (Cols, 1);
      end if;
      Room := Cols;
      for Child of Children loop
         exit when Room = Most_Columns;
         if Child.Active and then Child.Grid_Column = 0 and then Child.Grid_Row > 0 then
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
            if not Child.Active then
               Col_Span (I) := 1;
               Row_Span (I) := 1;
               Rows := Natural'Max (Rows, 1);
            end if;
         end;
      end loop;

      --  Both lines.
      for I in Children'Range loop
         if Children (I).Active
           and then Children (I).Grid_Column > 0
           and then Children (I).Grid_Row > 0
         then
            Put (I, Children (I).Grid_Row, Natural'Min (Children (I).Grid_Column, Cols));
         end if;
      end loop;

      --  Only a row.
      declare
         --  Each row's column after the last item this step placed in it.
         Cursors : Row_Column_Maps.Map;
      begin
         for I in Children'Range loop
            if Children (I).Active
              and then Children (I).Grid_Column = 0
              and then Children (I).Grid_Row > 0
            then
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
            if Children (I).Active and then Children (I).Grid_Row = 0 then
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

end Adi.Grid_Placement;
