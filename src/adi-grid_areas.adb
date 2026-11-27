--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Grid_Lines;

package body Adi.Grid_Areas is

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF);

   --  A character of a name: an identifier's, or any byte of a UTF-8
   --  sequence.
   function Is_Name_Char (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-'
      or else Character'Pos (C) >= 128);

   package Name_Vectors is new Ada.Containers.Vectors (Positive, Unbounded_String);

   --  The cells of one row, '.' for a null cell; False for a row holding
   --  anything but names, runs of dots and white space.
   function Cells_Of (Row : String; Cells : out Name_Vectors.Vector) return Boolean is
      K : Natural := Row'First;
   begin
      Cells.Clear;
      while K <= Row'Last loop
         if Is_Space (Row (K)) then
            K := K + 1;
         elsif Row (K) = '.' then
            while K <= Row'Last and then Row (K) = '.' loop
               K := K + 1;
            end loop;
            Cells.Append (To_Unbounded_String ("."));
         elsif Is_Name_Char (Row (K)) then
            declare
               Start : constant Positive := K;
            begin
               while K <= Row'Last and then Is_Name_Char (Row (K)) loop
                  K := K + 1;
               end loop;
               if K - Start > Adi.Grid_Lines.Max_Name_Length then
                  return False;
               end if;
               Cells.Append (To_Unbounded_String (Row (Start .. K - 1)));
            end;
         else
            return False;
         end if;
      end loop;
      return True;
   end Cells_Of;

   --  The map of Rows, each a row's cells; No_Areas when the rows do not
   --  make a valid template.
   function Build (Rows : Name_Vectors.Vector; Ok : out Boolean) return Area_Map is
      Map   : Area_Map;
      Cells : Name_Vectors.Vector;
      Grid  : array (1 .. Max_Rows, 1 .. Max_Columns) of Natural :=
        [others => [others => 0]];
   begin
      Ok := False;
      if Natural (Rows.Length) not in 1 .. Max_Rows then
         return No_Areas;
      end if;
      Map.Row_Count := Natural (Rows.Length);
      for R in 1 .. Map.Row_Count loop
         if not Cells_Of (To_String (Rows (R)), Cells) then
            return No_Areas;
         end if;
         if R = 1 then
            Map.Column_Count := Natural (Cells.Length);
            if Map.Column_Count not in 1 .. Max_Columns then
               return No_Areas;
            end if;
         elsif Natural (Cells.Length) /= Map.Column_Count then
            return No_Areas;
         end if;
         for C in 1 .. Map.Column_Count loop
            if To_String (Cells (C)) /= "." then
               declare
                  Index : Natural := 0;
               begin
                  for A in 1 .. Natural (Map.Areas.Length) loop
                     if Map.Areas (A).Name = Cells (C) then
                        Index := A;
                     end if;
                  end loop;
                  if Index = 0 then
                     Map.Areas.Append (Area'(Name => Cells (C), Row => R, Column => C,
                                             Last_Row => R, Last_Col => C));
                     Index := Natural (Map.Areas.Length);
                  else
                     declare
                        A : Area renames Map.Areas (Index);
                     begin
                        A.Row := Positive'Min (A.Row, R);
                        A.Column := Positive'Min (A.Column, C);
                        A.Last_Row := Positive'Max (A.Last_Row, R);
                        A.Last_Col := Positive'Max (A.Last_Col, C);
                     end;
                  end if;
                  Grid (R, C) := Index;
               end;
            end if;
         end loop;
      end loop;

      --  Each area fills its bounding rectangle, and nothing else does.
      for A in 1 .. Natural (Map.Areas.Length) loop
         declare
            X : constant Area := Map.Areas (A);
         begin
            for R in X.Row .. X.Last_Row loop
               for C in X.Column .. X.Last_Col loop
                  if Grid (R, C) /= A then
                     return No_Areas;
                  end if;
               end loop;
            end loop;
         end;
      end loop;
      Ok := True;
      return Map;
   end Build;

   --  The normal form of Rows, each a row's cells.
   function Join (Rows : Name_Vectors.Vector) return String is
      Result : Unbounded_String;
      Cells  : Name_Vectors.Vector;
   begin
      for R in 1 .. Natural (Rows.Length) loop
         if R > 1 then
            Append (Result, '/');
         end if;
         if Cells_Of (To_String (Rows (R)), Cells) then
            for C in 1 .. Natural (Cells.Length) loop
               if C > 1 then
                  Append (Result, ' ');
               end if;
               Append (Result, Cells (C));
            end loop;
         end if;
      end loop;
      return To_String (Result);
   end Join;

   function Normal_Form (Value : String) return String is
      Rows : Name_Vectors.Vector;
      K    : Natural := Value'First;
      Ok   : Boolean;
   begin
      while K <= Value'Last loop
         if Is_Space (Value (K)) then
            K := K + 1;
         elsif Value (K) in '"' | ''' then
            declare
               Quote : constant Character := Value (K);
               Start : constant Positive := K + 1;
            begin
               K := Start;
               while K <= Value'Last and then Value (K) /= Quote loop
                  K := K + 1;
               end loop;
               if K > Value'Last then
                  return "";
               end if;
               Rows.Append (To_Unbounded_String (Value (Start .. K - 1)));
               K := K + 1;
            end;
         else
            return "";
         end if;
      end loop;
      declare
         Map : constant Area_Map := Build (Rows, Ok) with Unreferenced;
      begin
         return (if Ok then Join (Rows) else "");
      end;
   end Normal_Form;

   --  The rows of a normal form.
   function Split (Normal : String) return Name_Vectors.Vector is
      Rows  : Name_Vectors.Vector;
      Start : Positive := Normal'First;
   begin
      for K in Normal'First .. Normal'Last + 1 loop
         if K > Normal'Last or else Normal (K) = '/' then
            Rows.Append (To_Unbounded_String (Normal (Start .. K - 1)));
            Start := K + 1;
         end if;
      end loop;
      return Rows;
   end Split;

   function Is_Normal (Normal : String) return Boolean is
      Ok : Boolean;
   begin
      if Normal = "" then
         return False;
      end if;
      declare
         Rows : constant Name_Vectors.Vector := Split (Normal);
         Map  : constant Area_Map := Build (Rows, Ok) with Unreferenced;
      begin
         return Ok and then Join (Rows) = Normal;
      end;
   end Is_Normal;

   function Read (Normal : String) return Area_Map is
      Ok : Boolean;
   begin
      if Normal = "" then
         return No_Areas;
      end if;
      return Build (Split (Normal), Ok);
   end Read;

   function Rows (Map : Area_Map) return Natural is (Map.Row_Count);
   function Columns (Map : Area_Map) return Natural is (Map.Column_Count);

   function Find
     (Map         : Area_Map;
      Name        : String;
      Row, Column : out Positive;
      Row_Span    : out Positive;
      Column_Span : out Positive) return Boolean is
   begin
      Row := 1;
      Column := 1;
      Row_Span := 1;
      Column_Span := 1;
      for A of Map.Areas loop
         if To_String (A.Name) = Name then
            Row := A.Row;
            Column := A.Column;
            Row_Span := A.Last_Row - A.Row + 1;
            Column_Span := A.Last_Col - A.Column + 1;
            return True;
         end if;
      end loop;
      return False;
   end Find;

end Adi.Grid_Areas;
