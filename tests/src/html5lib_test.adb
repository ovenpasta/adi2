--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Command_Line;
with Ada.Containers.Indefinite_Ordered_Maps;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Exceptions;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  html5lib's tree-construction cases, when ADI_HTML5LIB_TESTS names a
--  directory holding its .dat files (docs/build.md), against the tree
--  Adi.Widget.Html_View reads. tests/goldens/html5lib.txt lists the
--  cases that fail: one more fails the test, one that passes is
--  reported, and --update writes the list again.
procedure Html5lib_Test is

   package HV renames Adi.Widget.Html_View;
   package Fix renames Ada.Strings.Fixed;

   Data_Variable : constant String := "ADI_HTML5LIB_TESTS";
   List_File     : constant String := "tests/goldens/html5lib.txt";
   Updating      : constant Boolean :=
     Ada.Command_Line.Argument_Count > 0 and then Ada.Command_Line.Argument (1) = "--update";

   LF : constant Character := ASCII.LF;

   --  By "file number", a case's source on one line.
   package Case_Maps is new Ada.Containers.Indefinite_Ordered_Maps (String, String);

   Expected_Failures, Failing : Case_Maps.Map;
   Applicable, Left_Out       : Natural := 0;
   View                       : HV.Html_View_Handle;

   function Read_File (Path : String) return String is
      use Ada.Streams.Stream_IO;
      F : File_Type;
   begin
      Open (F, In_File, Path);
      return S : String (1 .. Natural (Size (F))) do
         String'Read (Stream (F), S);
         Close (F);
      end return;
   end Read_File;

   function Starts (Text, Prefix : String) return Boolean is
     (Text'Length >= Prefix'Length
      and then Text (Text'First .. Text'First + Prefix'Length - 1) = Prefix);

   function One_Line (Text : String) return String is
      Result : Unbounded_String;
   begin
      for C of Text loop
         if C in ' ' .. '~' and then C /= '\' then
            Append (Result, C);
         else
            declare
               Code : constant Natural := Character'Pos (C);
               Hex  : constant String := "0123456789ABCDEF";
            begin
               Append (Result, "\" & Hex (Code / 16 + 1) & Hex (Code mod 16 + 1));
            end;
         end if;
      end loop;
      return To_String (Result);
   end One_Line;

   --  Document, a case's #document, as Testing.Html5lib_Tree writes the
   --  view's: without what the view keeps no node for (doctypes, comments
   --  and processing instructions; script, style and title
   --  elements; white space before the body), text they part joined.
   function Kept (Document : String) return String is
      Result   : Unbounded_String;
      First    : Positive := Document'First;
      --  The level of an element left out, whose content is too.
      Skipped  : Natural := Natural'Last;
      In_Text  : Natural := Natural'Last;
      Has_Body : Boolean := False;
   begin
      while First <= Document'Last loop
         declare
            Next  : constant Natural := Fix.Index (Document, LF & "| ", First);
            Last  : constant Natural := (if Next = 0 then Document'Last else Next - 1);
            Start : Positive := First + 2;
         begin
            while Start < Last and then Document (Start) = ' ' loop
               Start := Start + 1;
            end loop;
            declare
               Level : constant Natural := (Start - First - 2) / 2;
               Node  : String renames Document (Start .. Last);
               Text  : constant Boolean := Starts (Node, """");
            begin
               if Level > Skipped then
                  null;
               elsif Starts (Node, "<!") or else Starts (Node, "<?") then
                  Skipped := Natural'Last;
               elsif Node in "<script>" | "<style>" | "<title>" then
                  Skipped := Level;
               elsif Text and then not Has_Body
                 and then (for all C of Node (Node'First + 1 .. Node'Last - 1) => C in ' ' | ASCII.HT | LF)
               then
                  Skipped := Natural'Last;
               else
                  Skipped := Natural'Last;
                  Has_Body := Has_Body or else Node = "<body>";
                  if Text and then In_Text = Level then
                     Head (Result, Length (Result) - 2);
                     Append (Result, Node (Node'First + 1 .. Node'Last) & LF);
                  else
                     Append (Result, Document (First .. Last) & LF);
                  end if;
                  In_Text := (if Text then Level else Natural'Last);
               end if;
            end;
            First := Last + 2;
         end;
      end loop;
      return To_String (Result);
   end Kept;

   --  Case Number of File: Source, Head what comes between it and its
   --  Document. Left out: fragments, documents read with scripting on,
   --  and those whose tree has what the view documents it does not read
   --  (MathML, framesets, a template's content apart).
   procedure Check (File : String; Number : Positive; Source, Head, Document : String) is
      Key : constant String := File & Number'Image;
   begin
      if Fix.Index (Head, "#document-fragment") > 0 or else Fix.Index (Head, "#script-on") > 0
        or else Fix.Index (Document, "<math ") > 0 or else Fix.Index (Document, "<frameset>") > 0
        or else Fix.Index (Document, "<template>") > 0 or else Fix.Index (Source, "<template") > 0
      then
         Left_Out := Left_Out + 1;
         return;
      end if;
      Applicable := Applicable + 1;
      HV.Set_HTML (View, Source);
      declare
         Expected : constant String := Kept (Document);
         Got      : constant String := HV.Testing.Html5lib_Tree (View);
      begin
         if Got /= Expected then
            Failing.Insert (Key, One_Line (Source));
            if not Updating then
               Assert (Expected_Failures.Contains (Key),
                       Key & ": " & One_Line (Source) & LF & "expected" & LF & Expected & "got" & LF & Got);
            end if;
         end if;
      end;
   exception
      when Occ : others =>
         Assert (False, Key & ": " & Ada.Exceptions.Exception_Information (Occ));
   end Check;

   --  Each case is "#data", its source, "#errors", ..., "#document", its
   --  tree, and an empty line before the next, which a "#description" may
   --  come first in.
   procedure Run_File (Path : String) is
      Name     : constant String := Ada.Directories.Base_Name (Path);
      Text     : constant String := LF & Read_File (Path) & LF & LF & "#data" & LF;
      Data     : constant String := LF & "#data" & LF;
      Errors   : constant String := LF & "#errors" & LF;
      Document : constant String := LF & "#document" & LF;
      First    : Positive := Fix.Index (Text, Data);
      Number   : Natural := 0;
   begin
      loop
         declare
            Next     : constant Natural := Fix.Index (Text, Data, First + 1);
            From     : constant Positive := First + Data'Length;
            Head_At  : constant Natural :=
              (if Next = 0 then 0 else Fix.Index (Text, Errors, From - 1));
            Tree_At  : constant Natural := (if Head_At = 0 then 0 else Fix.Index (Text, Document, Head_At));
            Tree_End : Natural := (if Tree_At = 0 then 0 else Fix.Index (Text, LF & LF & "#", Tree_At));
         begin
            exit when Next = 0;
            Number := Number + 1;
            if Tree_At in 1 .. Next then
               while Text (Tree_End) = LF loop
                  Tree_End := Tree_End - 1;
               end loop;
               Check (Name, Number, Text (From .. Head_At - 1), Text (Head_At .. Tree_At),
                      Text (Tree_At + Document'Length .. Tree_End));
            else
               Assert (False, Name & Number'Image & ": not read");
            end if;
            First := Next;
         end;
      end loop;
   end Run_File;

   procedure Run (Directory : String) is
      use Ada.Directories;
      Files  : Case_Maps.Map;
      Search : Search_Type;
      Item   : Directory_Entry_Type;
      List   : Ada.Text_IO.File_Type;
   begin
      Start_Search (Search, Directory, "*.dat", [Ordinary_File => True, others => False]);
      while More_Entries (Search) loop
         Get_Next_Entry (Search, Item);
         Files.Insert (Full_Name (Item), "");
      end loop;
      End_Search (Search);
      Assert (not Files.Is_Empty, Directory & " holds .dat files");
      if not Updating then
         Ada.Text_IO.Open (List, Ada.Text_IO.In_File, List_File);
         while not Ada.Text_IO.End_Of_File (List) loop
            declare
               Line : constant String := Ada.Text_IO.Get_Line (List);
               Name : constant Natural := Fix.Index (Line, " ");
               Stop : constant Natural := (if Name = 0 then 0 else Fix.Index (Line & " ", " ", Name + 1));
            begin
               if Line'Length > 0 and then Line (Line'First) /= '#' then
                  Expected_Failures.Insert (Line (1 .. Stop - 1), Line (Stop .. Line'Last));
               end if;
            end;
         end loop;
         Ada.Text_IO.Close (List);
      end if;

      View := HV.Create_Handle;
      HV.Set_Failure_Policy (View, HV.Propagate);
      HV.Set_Quirks_Detection (View, True);
      for File in Files.Iterate loop
         Run_File (Case_Maps.Key (File));
      end loop;

      if Updating then
         Ada.Text_IO.Create (List, Ada.Text_IO.Out_File, List_File);
         Ada.Text_IO.Put_Line (List, "# html5lib tree-construction cases that fail: file, number, source.");
         for Item in Failing.Iterate loop
            Ada.Text_IO.Put_Line (List, Case_Maps.Key (Item) & " " & Case_Maps.Element (Item));
         end loop;
         Ada.Text_IO.Close (List);
      end if;
      for Item in Expected_Failures.Iterate loop
         if not Failing.Contains (Case_Maps.Key (Item)) then
            Ada.Text_IO.Put_Line ("now passes, --update takes it off the list: " & Case_Maps.Key (Item));
         end if;
      end loop;
      Ada.Text_IO.Put_Line
        (Applicable'Image & " cases," & Natural'Image (Applicable - Natural (Failing.Length))
         & " pass;" & Left_Out'Image & " left out");
   end Run;
begin
   Start_Suite ("html5lib tree construction");
   if Ada.Environment_Variables.Exists (Data_Variable) then
      Run (Ada.Environment_Variables.Value (Data_Variable));
   else
      Ada.Text_IO.Put_Line ("skipped: " & Data_Variable & " names no directory (docs/build.md)");
   end if;
   Finish;
end Html5lib_Test;
