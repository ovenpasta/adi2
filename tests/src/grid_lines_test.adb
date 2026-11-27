pragma Ada_2022;

with Adi.CSS_Parser;
with Adi.CSS_Parser.Testing;
with Adi.CSS_Styles;     use Adi.CSS_Styles;
with Adi.Widget;
with Adi.Grid_Lines;     use Adi.Grid_Lines;
with Adi.Layout_Util;    use Adi.Layout_Util;
with Adi.Widget_Styles;  use Adi.Widget_Styles;
with Test_Support;       use Test_Support;

--  Adi.Grid_Lines' names, normal form and lookup, and the two stores
--  placement lines intern into: what a reference holds itself, and
--  what each store does at its cap. The caps are process-wide, so the
--  tests filling them run last.
procedure Grid_Lines_Test is

   use type Adi.CSS_Parser.Testing.Count;

   procedure Test_Names is
      Long : constant String (1 .. Max_Name_Length) := [others => 'n'];

      procedure Good (Text : String) is
      begin
         Assert (Is_Name (Text), "a name: " & Text);
      end Good;

      procedure Bad (Text : String) is
      begin
         Assert (not Is_Name (Text), "not a name: " & Text);
      end Bad;
   begin
      Section ("names");
      Good ("a");
      Good ("-a");
      Good ("--a");
      Good ("_x");
      Good ("a-1");
      Good ("Content");
      Good ([Character'Val (16#C3#), Character'Val (16#A9#)]);
      Good (Long);
      Bad ("");
      Bad ("1a");
      Bad ("-1");
      Bad ("-");
      Bad ("span");
      Bad ("SPAN");
      Bad ("Auto");
      Bad ("inherit");
      Bad ("default");
      Bad ("revert-layer");
      Bad ("a b");
      Bad ("a/b");
      Bad ("a]");
      Bad (Long & "n");
   end Test_Names;

   procedure Test_Builder is
      B : Name_Builder;
   begin
      Section ("the normal form");
      Add (B, 1, "a");
      Add (B, 1, "b");
      Add (B, 1, "a");
      Add (B, 3, "c");
      Assert (Valid (B) and then Normal_Form (B) = "1 a b/3 c",
              "names gathered by line, each once: " & Normal_Form (B));

      declare
         Back : Name_Builder;
      begin
         Add (Back, 2, "a");
         Add (Back, 1, "b");
         Assert (not Valid (Back), "a line before the last one named is refused");
      end;
      declare
         Crowded : Name_Builder;
      begin
         for K in 1 .. Max_Names_Per_Line + 1 loop
            Add (Crowded, 1, "n" & [1 => Character'Val (Character'Pos ('a') + K)]);
         end loop;
         Assert (not Valid (Crowded), "past Max_Names_Per_Line on one line");
      end;
      declare
         Many : Name_Builder;
      begin
         for K in 1 .. Max_Template_Names loop
            Add (Many, K, "n");
         end loop;
         Assert (Valid (Many), "Max_Template_Names names stand");
         Add (Many, Max_Template_Names + 1, "n");
         Assert (not Valid (Many), "one more is refused");
      end;
      declare
         Far : Name_Builder;
      begin
         Add (Far, Max_Named_Line, "n");
         Assert (Valid (Far), "Max_Named_Line takes a name");
         Add (Far, Max_Named_Line + 1, "m");
         Assert (not Valid (Far), "the line after it does not");
      end;
   end Test_Builder;

   type Text_List is array (Positive range <>) of access constant String;

   M1 : aliased constant String := "a";
   M2 : aliased constant String := "0 a";
   M3 : aliased constant String := "2 a/1 b";
   M4 : aliased constant String := "1 a/1 b";
   M5 : aliased constant String := "1  a";
   M6 : aliased constant String := "1 ";
   M7 : aliased constant String := "x a";
   M8 : aliased constant String := "99999999999 a";

   Malformed : constant Text_List :=
     [M1'Access, M2'Access, M3'Access, M4'Access, M5'Access, M6'Access,
      M7'Access, M8'Access];

   procedure Test_Lookup is
      Map   : constant Adi.Grid_Lines.Line_Names := Read ("1 a x-start/3 a/4 b");
      Lines : Line_Array;
      Count : Natural;
   begin
      Section ("lookup");
      Assert (Adi.Grid_Lines.Count (Map, "a") = 2, "two lines named a");
      Find (Map, "a", "", Lines, Count);
      Assert (Count = 2 and then Lines (1) = 1 and then Lines (2) = 3, "a at 1 and 3");
      Find (Map, "x", "-start", Lines, Count);
      Assert (Count = 1 and then Lines (1) = 1, "a name and suffix together");
      Assert (Adi.Grid_Lines.Count (Map, "x") = 0, "a name is whole");
      Assert (Adi.Grid_Lines.Count (Map, "A") = 0, "names keep their case");
      for Bad in Malformed'Range loop
         Assert (Adi.Grid_Lines.Count (Read (Malformed (Bad).all), "a") = 0
                 and then Adi.Grid_Lines.Count (Read (Malformed (Bad).all), "b") = 0,
                 "not a normal form, no names: " & Malformed (Bad).all);
      end loop;
   end Test_Lookup;

   --  What a reference holds itself and what it stores.
   procedure Test_References is
      procedure Round (V : Grid_Line_Value; Stored : Boolean; What : String) is
         R : constant Value_Ref := Intern (V);
      begin
         Assert (Grid_Line_Of (R) = V and then Is_Stored (R) = Stored, What);
      end Round;
   begin
      Section ("lines in references");
      Round (Auto_Grid_Line, False, "auto sits in the reference");
      Round ((Number => 5, others => <>), False, "a number");
      Round ((Number => -5, Span => True, others => <>), False, "a negative span");
      Round ((Number => Inline_Line_Number, Span => True, others => <>), False,
             "the largest number held");
      Round ((Number => -Inline_Line_Number, others => <>), False, "and the smallest");
      Round ((Number => Inline_Line_Number + 1, others => <>), True, "past it, stored");
      Round ((Number => Integer'First, Span => True, others => <>), True, "Integer'First");
      Round (Grid_Line (2, "col"), True, "a name is stored");
   end Test_References;

   --  Parsing and resolving a placement interns its one set of four,
   --  and nothing on the way.
   procedure Test_One_Set_Per_Rule is
      Sheet  : Adi.CSS_Parser.Stylesheet;
      OK     : Boolean;
      Before : constant Natural := Interned_Grid_Line_Sets;
      S      : Resolved_Style;
   begin
      Section ("one set per rule");
      Adi.CSS_Parser.Load_String
        (Sheet, ".g { grid-area: p / q / r / s; grid-row-start: 2;"
                & " grid-column: initial; }", OK);
      Assert (OK, "the sheet loads");
      S := Compute_Resolved
        (Adi.CSS_Parser.Styles_For_Class (Sheet, "g") (Adi.Widget.Main_Part).Style,
         No_States, No_States);
      Assert (Interned_Grid_Line_Sets = Before + 1,
              "one set interned:" & Natural'Image (Interned_Grid_Line_Sets - Before));
      Assert (Lines_Of (S.Grid_Lines) (Row_Start_Line).Line = (Number => 2, others => <>)
              and then Lines_Of (S.Grid_Lines) (Column_Start_Line).State = Line_Cleared,
              "and it holds the rule's lines");
   end Test_One_Set_Per_Rule;

   procedure Test_Value_Cap is
      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean;
      Held  : constant Grid_Line_Value := Grid_Line (Name => "held");
      Kept  : constant Value_Ref := Intern (Held);
      K     : Natural := 0;
   begin
      Section ("the line store at its cap");
      while Interned_Grid_Line_Values < Max_Grid_Line_Values loop
         K := K + 1;
         declare
            Image : constant String := Natural'Image (K);
            V     : constant Grid_Line_Value :=
              Grid_Line (Name => "n" & Image (Image'First + 1 .. Image'Last));
         begin
            exit when not Line_Fits (V) or else not Is_Stored (Intern (V));
         end;
      end loop;
      Assert (Interned_Grid_Line_Values = Max_Grid_Line_Values, "the store is full");
      declare
         Fresh : constant Grid_Line_Value := Grid_Line (Name => "fresh");
      begin
         Assert (not Line_Fits (Fresh), "a new line does not fit");
         Assert (Grid_Line_Of (Intern (Fresh)) = Auto_Grid_Line, "and reads as auto");
         Assert (Line_Fits (Held) and then Intern (Held) = Kept, "one held is still found");
         Assert (Line_Fits ((Number => 3, others => <>)), "a number still sits in a reference");
         Assert (Style_Of.Grid_Line (Column_Start_Line, Fresh).Build = Style_Of.Build,
                 "the composer names nothing");
      end;
      Adi.CSS_Parser.Testing.Reset_Reports;
      Adi.CSS_Parser.Load_String
        (Sheet, ".g { grid-column: fresher; grid-row: held / 2; }", OK);
      Assert (OK and then Adi.CSS_Parser.Testing.Invalid_Value_Count = 1,
              "the parser drops the declaration naming a new line, keeps the other");
   end Test_Value_Cap;

   procedure Test_Set_Cap is
      Held : Grid_Line_Set := Unnamed_Lines;
      Id   : Grid_Lines_Id;
      K    : Natural := 0;
   begin
      Section ("the set store at its cap");
      Held (Row_Start_Line) := (Line_Named, (Number => -1, others => <>));
      Id := Grid_Lines (Held);
      while Interned_Grid_Line_Sets < Max_Grid_Line_Sets loop
         K := K + 1;
         declare
            Lines : Grid_Line_Set := Unnamed_Lines;
         begin
            Lines (Column_Start_Line) := (Line_Named, (Number => K, others => <>));
            exit when Grid_Lines (Lines) = No_Grid_Lines;
         end;
      end loop;
      Assert (Interned_Grid_Line_Sets = Max_Grid_Line_Sets, "the store is full");
      Assert (Grid_Lines (Held) = Id, "a set held is still found");

      --  A rule set whose lines make a new set places its item by its
      --  numeric fields: all four lines read as unnamed, whichever came
      --  first.
      declare
         W : constant Widget_Style :=
           Style_Of.Grid_Line (Row_Start_Line, Grid_Line (Name => "held"))
             .Grid_Column (3).Grid_Row_Span (2).Build;
         S : constant Resolved_Style := Compute_Resolved (W, No_States, No_States);
         Ctx : constant Grid_Layout_Context :=
           Make_Grid_Context ((Display => Grid, Grid_Columns => 4, others => <>),
                              (0.0, 0.0, 100.0, 0.0));
         C, R, CS, RS : Natural;
      begin
         Assert (S.Grid_Lines = No_Grid_Lines, "a new set reads as unnamed");
         Place_Item (Ctx, S, C, R, CS, RS);
         Assert (C = 3 and then R = 0 and then CS = 1 and then RS = 2,
                 "and the item is placed by its numeric fields");
      end;
   end Test_Set_Cap;

begin
   Start_Suite ("Grid Lines Test");
   Test_Names;
   Test_Builder;
   Test_Lookup;
   Test_References;
   Test_One_Set_Per_Rule;
   Test_Value_Cap;
   Test_Set_Cap;
   Finish;
end Grid_Lines_Test;
