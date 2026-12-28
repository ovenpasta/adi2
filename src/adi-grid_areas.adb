--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Grid_Lines;

package body Adi.Grid_Areas with SPARK_Mode is

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF);

   --  A character of a name: an identifier's, or any byte of a UTF-8
   --  sequence.
   function Is_Name_Char (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-'
      or else Character'Pos (C) >= 128);

   --  A place in a text counts from 1 at its first character; a span is
   --  the places First .. Last, none when Last is before First.
   type Span is record
      First : Positive := 1;
      Last  : Natural := 0;
   end record;

   type Row_Array is array (1 .. Max_Rows) of Span;

   function Char_At (Text : String; Place : Positive) return Character is
     (Text (Text'First + (Place - 1)))
   with Pre => Place <= Text'Length;

   function Slice_Of (Text : String; S : Span) return String is
     (Text (Text'First + (S.First - 1) .. Text'First + (S.Last - 1)))
   with Pre => S.First <= S.Last and then S.Last <= Text'Length;

   type Cell_Kind is (No_Cell, Null_Cell, Named_Cell, Bad_Cell);

   --  The cell of a row from place K, the row ending at Row_Last: a run
   --  of dots, a name at Cell, none left, or what is neither: a name too
   --  long, or another character. K is left after it.
   procedure Next_Cell
     (Text     : String;
      Row_Last : Natural;
      K        : in out Positive;
      Cell     : out Span;
      Kind     : out Cell_Kind)
   with Pre  => Text'Length < Positive'Last
                and then Row_Last <= Text'Length and then K <= Row_Last + 1,
        Post => K in K'Old .. Row_Last + 1
                and then (if Kind in Null_Cell | Named_Cell then K > K'Old)
                and then (if Kind = Named_Cell then
                            Cell.First <= Cell.Last and then Cell.Last <= Row_Last
                            and then Cell.Last - Cell.First < Adi.Grid_Lines.Max_Name_Length)
   is
      Start : Positive;
   begin
      Cell := (others => <>);
      while K <= Row_Last and then Is_Space (Char_At (Text, K)) loop
         pragma Loop_Invariant (K >= K'Loop_Entry);
         pragma Loop_Variant (Increases => K);
         K := K + 1;
      end loop;
      Start := K;
      if K > Row_Last then
         Kind := No_Cell;
      elsif Char_At (Text, K) = '.' then
         while K <= Row_Last and then Char_At (Text, K) = '.' loop
            pragma Loop_Invariant (K >= Start);
            pragma Loop_Variant (Increases => K);
            K := K + 1;
         end loop;
         Kind := Null_Cell;
      elsif Is_Name_Char (Char_At (Text, K)) then
         while K <= Row_Last and then Is_Name_Char (Char_At (Text, K)) loop
            pragma Loop_Invariant (K >= Start);
            pragma Loop_Variant (Increases => K);
            K := K + 1;
         end loop;
         if K - Start > Adi.Grid_Lines.Max_Name_Length then
            Kind := Bad_Cell;
         else
            Kind := Named_Cell;
            Cell := (Start, K - 1);
         end if;
      else
         Kind := Bad_Cell;
      end if;
   end Next_Cell;

   --  Text is one this unit reads: its places and the one after its last
   --  have a number.
   function Fits (Text : String) return Boolean is
     (Text'Length < Positive'Last - 1);

   --  Rows (1 .. Count) are spans of Text.
   function Are_Rows (Text : String; Rows : Row_Array; Count : Natural) return Boolean is
     (for all R in 1 .. Natural'Min (Count, Max_Rows) =>
        Rows (R).First - 1 <= Rows (R).Last and then Rows (R).Last <= Text'Length);

   --  An area as it is gathered: its name's span and the cells it covers.
   type Box is record
      Name          : Span;
      Row, Last_Row : Positive range 1 .. Max_Rows := 1;
      Column, Last_Col : Positive range 1 .. Max_Columns := 1;
   end record
     with Pack;

   Max_Areas : constant := Max_Rows * Max_Columns;

   --  Whether Count rows of Text, each a span of it, make a valid
   --  template, and of how many columns.
   procedure Check
     (Text    : String;
      Rows    : Row_Array;
      Count   : Natural;
      Columns : out Natural;
      Ok      : out Boolean)
   with Pre  => Fits (Text) and then Are_Rows (Text, Rows, Count),
        Post => (if Ok then Count in 1 .. Max_Rows and then Columns in 1 .. Max_Columns)
   is
      Grid  : array (1 .. Max_Rows, 1 .. Max_Columns) of Natural :=
        [others => [others => 0]];
      Found : array (1 .. Max_Areas) of Box;
      Areas : Natural := 0;
      K     : Positive;
      Cell  : Span;
      Kind  : Cell_Kind;
      C     : Natural;
   begin
      Ok := False;
      Columns := 0;
      if Count not in 1 .. Max_Rows then
         return;
      end if;
      for R in 1 .. Count loop
         pragma Loop_Invariant
           (Areas <= (R - 1) * Max_Columns and then Columns <= Max_Columns
            and then (if R > 1 then Columns >= 1)
            and then (for all A in 1 .. Areas =>
                        Found (A).Name.First <= Found (A).Name.Last
                        and then Found (A).Name.Last <= Text'Length));
         K := Rows (R).First;
         C := 0;
         loop
            pragma Loop_Invariant
              (K <= Rows (R).Last + 1 and then C <= Max_Columns
               and then Areas <= (R - 1) * Max_Columns + C
               and then (for all A in 1 .. Areas =>
                           Found (A).Name.First <= Found (A).Name.Last
                           and then Found (A).Name.Last <= Text'Length));
            pragma Loop_Variant (Increases => K);
            Next_Cell (Text, Rows (R).Last, K, Cell, Kind);
            exit when Kind = No_Cell;
            if Kind = Bad_Cell or else C = Max_Columns
              or else (R > 1 and then C = Columns)
            then
               return;
            end if;
            C := C + 1;
            if Kind = Named_Cell then
               declare
                  Name  : constant String := Slice_Of (Text, Cell);
                  Index : Natural := 0;
               begin
                  for A in 1 .. Areas loop
                     pragma Loop_Invariant (Index < A);
                     if Slice_Of (Text, Found (A).Name) = Name then
                        Index := A;
                     end if;
                  end loop;
                  if Index = 0 then
                     Areas := Areas + 1;
                     Found (Areas) :=
                       (Name => Cell, Row => R, Column => C, Last_Row => R, Last_Col => C);
                     Index := Areas;
                  else
                     Found (Index) :=
                       (Name     => Found (Index).Name,
                        Row      => Positive'Min (Found (Index).Row, R),
                        Column   => Positive'Min (Found (Index).Column, C),
                        Last_Row => Positive'Max (Found (Index).Last_Row, R),
                        Last_Col => Positive'Max (Found (Index).Last_Col, C));
                  end if;
                  Grid (R, C) := Index;
               end;
            end if;
         end loop;
         if R = 1 then
            Columns := C;
         end if;
         if C = 0 or else C /= Columns then
            return;
         end if;
      end loop;

      --  Each area fills its bounding rectangle, and nothing else does.
      for A in 1 .. Areas loop
         for R in Found (A).Row .. Found (A).Last_Row loop
            for C in Found (A).Column .. Found (A).Last_Col loop
               if Grid (R, C) /= A then
                  return;
               end if;
            end loop;
         end loop;
      end loop;
      Ok := True;
   end Check;

   --  The normal form of Count rows of Text that make a valid template
   --  of Columns columns.
   function Join
     (Text : String; Rows : Row_Array; Count, Columns : Natural) return String
   with Pre => Fits (Text) and then Are_Rows (Text, Rows, Count)
               and then Count <= Max_Rows and then Columns <= Max_Columns
   is
      Result : Unbounded_String;
      K      : Positive;
      Cell   : Span;
      Kind   : Cell_Kind;
   begin
      for R in 1 .. Count loop
         pragma Loop_Invariant
           (Length (Result)
            <= (R - 1) * Max_Columns * (Adi.Grid_Lines.Max_Name_Length + 1) + (R - 1));
         if R > 1 then
            Append (Result, '/');
         end if;
         K := Rows (R).First;
         for C in 1 .. Columns loop
            pragma Loop_Invariant
              (K <= Rows (R).Last + 1
               and then Length (Result)
                        <= ((R - 1) * Max_Columns + (C - 1))
                           * (Adi.Grid_Lines.Max_Name_Length + 1) + R);
            Next_Cell (Text, Rows (R).Last, K, Cell, Kind);
            if C > 1 then
               Append (Result, ' ');
            end if;
            if Kind = Named_Cell then
               Append (Result, Slice_Of (Text, Cell));
            else
               Append (Result, '.');
            end if;
         end loop;
      end loop;
      return To_String (Result);
   end Join;

   function Normal_Form (Value : String) return String is
      Rows    : Row_Array;
      Count   : Natural := 0;
      K       : Positive := 1;
      Columns : Natural;
      Ok      : Boolean;
   begin
      if not Fits (Value) then
         return "";
      end if;
      while K <= Value'Length loop
         pragma Loop_Invariant (Count <= Max_Rows and then Are_Rows (Value, Rows, Count));
         pragma Loop_Variant (Increases => K);
         if Is_Space (Char_At (Value, K)) then
            K := K + 1;
         elsif Char_At (Value, K) in '"' | ''' then
            declare
               Quote : constant Character := Char_At (Value, K);
               Start : constant Positive := K + 1;
            begin
               K := Start;
               while K <= Value'Length and then Char_At (Value, K) /= Quote loop
                  pragma Loop_Invariant (K >= Start);
                  pragma Loop_Variant (Increases => K);
                  K := K + 1;
               end loop;
               if K > Value'Length or else Count = Max_Rows then
                  return "";
               end if;
               Count := Count + 1;
               Rows (Count) := (Start, K - 1);
               K := K + 1;
            end;
         else
            return "";
         end if;
      end loop;
      Check (Value, Rows, Count, Columns, Ok);
      return (if Ok then Join (Value, Rows, Count, Columns) else "");
   end Normal_Form;

   --  The rows of a normal form, Count of them; Max_Rows + 1 for more.
   procedure Split (Normal : String; Rows : out Row_Array; Count : out Natural)
   with Pre  => Fits (Normal),
        Post => Count <= Max_Rows + 1 and then Are_Rows (Normal, Rows, Count)
   is
      Start : Positive := 1;
   begin
      Rows := [others => <>];
      Count := 0;
      for K in 1 .. Normal'Length + 1 loop
         pragma Loop_Invariant
           (Start <= K and then Count <= Max_Rows and then Are_Rows (Normal, Rows, Count));
         if K > Normal'Length or else Char_At (Normal, K) = '/' then
            Count := Count + 1;
            exit when Count > Max_Rows;
            Rows (Count) := (Start, K - 1);
            Start := K + 1;
         end if;
      end loop;
   end Split;

   function Is_Normal (Normal : String) return Boolean is
      Rows    : Row_Array;
      Count   : Natural;
      Columns : Natural;
      Ok      : Boolean;
   begin
      if Normal = "" or else not Fits (Normal) then
         return False;
      end if;
      Split (Normal, Rows, Count);
      Check (Normal, Rows, Count, Columns, Ok);
      return Ok and then Join (Normal, Rows, Count, Columns) = Normal;
   end Is_Normal;

   function Read (Normal : String) return Area_Map is
      Rows    : Row_Array;
      Count   : Natural;
      Columns : Natural;
      Ok      : Boolean;
   begin
      if Normal = "" or else not Fits (Normal) then
         return No_Areas;
      end if;
      Split (Normal, Rows, Count);
      Check (Normal, Rows, Count, Columns, Ok);
      return
        (if Ok then (Text         => To_Unbounded_String (Normal),
                     Row_Count    => Count,
                     Column_Count => Columns)
         else No_Areas);
   end Read;

   function Rows (Map : Area_Map) return Natural is (Map.Row_Count);
   function Columns (Map : Area_Map) return Natural is (Map.Column_Count);

   function Find
     (Map         : Area_Map;
      Name        : String;
      Row, Column : out Positive;
      Row_Span    : out Positive;
      Column_Span : out Positive) return Boolean
   is
      Text     : constant String := To_String (Map.Text);
      K        : Positive := 1;
      Row_Last : Natural;
      Cell     : Span;
      Kind     : Cell_Kind;
      Found    : Boolean := False;
      Last_Row : Positive := 1;
      Last_Col : Positive := 1;
   begin
      Row := 1;
      Column := 1;
      for R in 1 .. Map.Row_Count loop
         pragma Loop_Invariant
           (K <= Text'Length + 1
            and then Row <= R and then Row <= Last_Row and then Last_Row <= Max_Rows
            and then Column <= Last_Col and then Last_Col <= Max_Columns);
         Row_Last := K - 1;
         while Row_Last < Text'Length and then Char_At (Text, Row_Last + 1) /= '/' loop
            pragma Loop_Invariant (Row_Last >= K - 1);
            pragma Loop_Variant (Increases => Row_Last);
            Row_Last := Row_Last + 1;
         end loop;
         for C in 1 .. Map.Column_Count loop
            pragma Loop_Invariant
              (K <= Row_Last + 1
               and then Row <= R and then Row <= Last_Row and then Last_Row <= Max_Rows
               and then Column <= Last_Col and then Last_Col <= Max_Columns);
            Next_Cell (Text, Row_Last, K, Cell, Kind);
            if Kind = Named_Cell and then Slice_Of (Text, Cell) = Name then
               if not Found then
                  Found := True;
                  Row := R;
                  Column := C;
                  Last_Col := C;
               end if;
               Last_Row := R;
               Column := Positive'Min (Column, C);
               Last_Col := Positive'Max (Last_Col, C);
            end if;
         end loop;
         --  An area's rows follow each other: past them there is no more.
         exit when Row_Last >= Text'Length or else (Found and then Last_Row < R);
         K := Row_Last + 2;
      end loop;
      Row_Span := Last_Row - Row + 1;
      Column_Span := Last_Col - Column + 1;
      return Found;
   end Find;

end Adi.Grid_Areas;
