--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Calendar;
with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Test_Support; use Test_Support;
with Adi.Bidi_Data; use Adi.Bidi_Data;
with Adi.Bidi.Algorithm; use Adi.Bidi.Algorithm;

--  UAX #9 by rule family; then, when ADI_UNICODE_TESTS names a directory
--  holding them, the Unicode conformance files BidiTest.txt and
--  BidiCharacterTest.txt (docs/build.md).
procedure Bidi_Test is

   package Natural_Vectors is new Ada.Containers.Vectors (Positive, Natural);

   --  Up to this many failing cases are printed per file.
   Max_Reports : constant := 20;

   ---------------------------------------------------------------------------
   --  Helpers
   ---------------------------------------------------------------------------

   function Codes_Of (S : Wide_Wide_String) return Code_Array is
      Result : Code_Array (1 .. S'Length);
   begin
      for I in S'Range loop
         Result (I - S'First + 1) := Wide_Wide_Character'Pos (S (I));
      end loop;
      return Result;
   end Codes_Of;

   function Image (Levels : Level_Array) return String is
      Result : Unbounded_String;
   begin
      for Lv of Levels loop
         if Length (Result) > 0 then
            Append (Result, ' ');
         end if;
         Append (Result, Ada.Strings.Fixed.Trim (Lv'Image, Ada.Strings.Both));
      end loop;
      return To_String (Result);
   end Image;

   --  Levels of S after L1 over the whole of it, as one line.
   function Line_Levels (S : Wide_Wide_String; Dir : Paragraph_Direction) return String is
      Codes   : constant Code_Array := Codes_Of (S);
      Classes : Class_Array (Codes'Range);
      Levels  : Level_Array (Codes'Range);
      Para    : Level;
   begin
      for I in Codes'Range loop
         Classes (I) := Class_Of (Codes (I));
      end loop;
      Resolve (Codes, Dir, Levels, Para);
      Reset_Whitespace (Classes, Para, Levels);
      return Image (Levels);
   end Line_Levels;

   --  S in visual order, left to right.
   function Visual (S : Wide_Wide_String; Dir : Paragraph_Direction) return Wide_Wide_String is
      Codes   : constant Code_Array := Codes_Of (S);
      Classes : Class_Array (Codes'Range);
      Levels  : Level_Array (Codes'Range);
      Order   : Index_Array (Codes'Range);
      Para    : Level;
      Result  : Wide_Wide_String (1 .. S'Length);
   begin
      for I in Codes'Range loop
         Classes (I) := Class_Of (Codes (I));
      end loop;
      Resolve (Codes, Dir, Levels, Para);
      Reset_Whitespace (Classes, Para, Levels);
      Visual_Order (Levels, Order);
      for K in Order'Range loop
         Result (K) := S (S'First + Order (K) - 1);
      end loop;
      return Result;
   end Visual;

   function Para_Of (S : Wide_Wide_String; Dir : Paragraph_Direction) return Level is
      Codes  : constant Code_Array := Codes_Of (S);
      Levels : Level_Array (Codes'Range);
      Para   : Level;
   begin
      Resolve (Codes, Dir, Levels, Para);
      return Para;
   end Para_Of;

   --  Hebrew letters standing for R, Arabic for AL.
   Alef  : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#05D0#);
   Bet   : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#05D1#);
   Gimel : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#05D2#);
   Ar    : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#0627#);
   Ar_1  : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#0661#);
   LRE_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#202A#);
   RLE_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#202B#);
   PDF_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#202C#);
   LRO_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#202D#);
   RLO_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#202E#);
   LRI_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#2066#);
   RLI_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#2067#);
   FSI_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#2068#);
   PDI_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#2069#);
   NSM_C : constant Wide_Wide_Character := Wide_Wide_Character'Val (16#0300#);
   Tab   : constant Wide_Wide_Character := Wide_Wide_Character'Val (9);

   ---------------------------------------------------------------------------
   --  Rule families
   ---------------------------------------------------------------------------

   procedure Test_Classes is
   begin
      Section ("classes");
      Assert (Class_Of (Character'Pos ('a')) = L, "a is L");
      Assert (Class_Of (16#05D0#) = R, "alef is R");
      Assert (Class_Of (16#0627#) = AL, "Arabic alef is AL");
      Assert (Class_Of (Character'Pos ('5')) = EN, "5 is EN");
      Assert (Class_Of (16#0661#) = AN, "Arabic-Indic one is AN");
      Assert (Class_Of (Character'Pos ('+')) = ES, "+ is ES");
      Assert (Class_Of (Character'Pos ('$')) = ET, "$ is ET");
      Assert (Class_Of (Character'Pos (',')) = CS, ", is CS");
      Assert (Class_Of (16#0300#) = NSM, "combining grave is NSM");
      Assert (Class_Of (16#200B#) = BN, "zero width space is BN");
      Assert (Class_Of (16#2029#) = B, "paragraph separator is B");
      Assert (Class_Of (9) = S, "tab is S");
      Assert (Class_Of (32) = WS, "space is WS");
      Assert (Class_Of (Character'Pos ('!')) = ON, "! is ON");
      Assert (Class_Of (16#2066#) = LRI and then Class_Of (16#2069#) = PDI, "isolates");
      Assert (Class_Of (16#05FF#) = R, "unassigned Hebrew block code point defaults to R");
      Assert (Class_Of (16#20CF#) = ET, "unassigned currency code point defaults to ET");
      Assert (Class_Of (16#10FFFF#) = BN, "noncharacter defaults to BN");
      Assert (Class_Of (16#E0001#) = BN, "language tag is BN");
      Assert (Class_Of (16#3_0000#) = L, "plane 3 ideograph is L");
   end Test_Classes;

   procedure Test_Paragraph is
   begin
      Section ("P2, P3, HL1");
      Assert (Para_Of ("abc", Auto) = 0, "auto: first strong L");
      Assert (Para_Of ("123 " & Alef, Auto) = 1, "auto: digits are not strong");
      Assert (Para_Of ("!?", Auto) = 0, "auto: no strong is ltr");
      Assert (Para_Of (RLI_C & "a" & PDI_C & Alef, Auto) = 1,
              "auto: an isolate's content is passed over");
      Assert (Para_Of (RLI_C & "a" & Alef, Auto) = 0,
              "auto: an unmatched isolate runs to the end");
      Assert (Para_Of ("abc", Given_RTL) = 1, "given rtl");
      Assert (Para_Of (Alef & "", Given_LTR) = 0, "given ltr");
      Assert (Para_Of (Ar & "", Auto) = 1, "auto: AL is right-to-left");
   end Test_Paragraph;

   procedure Test_Explicit is
      Deep_W : Wide_Wide_String (1 .. 2 * (Max_Depth + 5) + 1);
   begin
      Section ("X1-X10");
      Assert (Line_Levels ("a" & RLE_C & "b" & PDF_C & "c", Given_LTR) = "0 0 2 2 0",
              "RLE raises to the next odd level; L inside goes to 2");
      Assert (Line_Levels ("a" & LRE_C & "b" & PDF_C, Given_LTR) = "0 0 2 0",
              "LRE raises to the next even level");
      Assert (Line_Levels ("ab" & RLO_C & "cd" & PDF_C, Given_LTR) = "0 0 0 1 1 0",
              "RLO makes letters R");
      Assert (Visual ("ab" & RLO_C & "cd" & PDF_C, Given_LTR) = "ab" & RLO_C & "dc" & PDF_C,
              "RLO reverses its letters");
      Assert (Visual (Alef & LRO_C & Bet & Gimel & PDF_C, Given_RTL)
                = PDF_C & Bet & Gimel & LRO_C & Alef,
              "LRO keeps Hebrew left to right");
      Assert (Line_Levels ("a" & RLI_C & "b" & PDI_C & "c", Given_LTR) = "0 0 2 0 0",
              "RLI and PDI take the outer level");
      Assert (Line_Levels (Alef & " " & LRI_C & "1" & PDI_C, Given_LTR) = "1 0 0 2 0",
              "an isolate is a neutral to its outside");
      Assert (Line_Levels ("a " & FSI_C & Alef & " b" & PDI_C, Given_LTR) = "0 0 0 1 1 2 0",
              "FSI takes rtl from its first strong");
      Assert (Line_Levels ("a" & PDF_C & "b", Given_LTR) = "0 0 0", "unmatched PDF does nothing");
      Assert (Line_Levels ("a" & PDI_C & "b", Given_LTR) = "0 0 0", "unmatched PDI does nothing");
      Assert (Line_Levels ("a" & RLE_C & "b" & PDI_C & "c", Given_LTR) = "0 0 2 2 2",
              "a PDI without an isolate does not close an embedding");
      Assert (Line_Levels ("a" & RLI_C & "b" & RLE_C & "c" & PDI_C & "d", Given_LTR)
                = "0 0 2 2 4 0 0",
              "a PDI closes the embeddings inside its isolate");

      --  Depth overflow: Max_Depth + 5 embeddings deep, then one more letter.
      for I in 1 .. Max_Depth + 5 loop
         Deep_W (2 * I - 1) := (if I mod 2 = 1 then RLE_C else LRE_C);
         Deep_W (2 * I) := 'x';
      end loop;
      Deep_W (Deep_W'Last) := 'y';
      declare
         Codes  : constant Code_Array := Codes_Of (Deep_W);
         Levels : Level_Array (Codes'Range);
         Para   : Level;
      begin
         Resolve (Codes, Given_LTR, Levels, Para);
         --  Embeddings 1 .. Max_Depth reach levels 1 .. Max_Depth; the
         --  letters in the odd Max_Depth go one up.
         Assert (Levels (2 * Max_Depth) = Max_Depth + 1,
                 "the letter in the deepest embedding is at Max_Depth + 1");
         Assert (Levels (2 * Max_Depth + 2) = Max_Depth + 1
                   and then Levels (Levels'Last) = Max_Depth + 1,
                 "past Max_Depth embeddings no longer raise the level");
      end;

      --  Isolates overflow: their PDIs still pair, so the text after them
      --  is back at the paragraph level.
      declare
         Count : constant := Max_Depth + 10;
         W     : Wide_Wide_String (1 .. 2 * Count + 1);
         Codes : Code_Array (W'Range);
         Levels : Level_Array (W'Range);
         Para   : Level;
      begin
         for I in 1 .. Count loop
            W (I) := RLI_C;
            W (Count + I) := PDI_C;
         end loop;
         W (W'Last) := 'z';
         Codes := Codes_Of (W);
         Resolve (Codes, Given_LTR, Levels, Para);
         Assert (Levels (W'Last) = 0, "after overflowing isolates close, back to the paragraph level");
         Assert (Levels (Count) <= Max_Depth, "an overflowing isolate's initiator stays within Max_Depth");
      end;
   end Test_Explicit;

   procedure Test_Weak is
   begin
      Section ("W1-W7");
      Assert (Line_Levels (Alef & NSM_C, Given_LTR) = "1 1", "W1: NSM takes R");
      Assert (Line_Levels (Alef & LRI_C & "b" & PDI_C & NSM_C, Given_LTR) = "1 0 2 0 0",
              "W1: NSM after a PDI is ON, not the type before the isolate");
      Assert (Line_Levels (Ar & "1", Given_LTR) = "1 2", "W2: EN after AL is AN");
      Assert (Line_Levels (Alef & "1", Given_LTR) = "1 2", "EN after R stays EN at 2");
      Assert (Line_Levels ("1+2", Given_RTL) = "2 2 2", "W4: ES between ENs");
      Assert (Line_Levels ("1,2", Given_RTL) = "2 2 2", "W4: CS between ENs");
      Assert (Line_Levels (Ar_1 & "," & Ar_1, Given_LTR) = "2 2 2", "W4: CS between ANs");
      Assert (Line_Levels (Ar_1 & "+" & Ar_1, Given_LTR) = "2 1 2", "W4: ES between ANs is not");
      Assert (Line_Levels ("1,,2", Given_RTL) = "2 1 1 2", "W4: two separators are not");
      Assert (Line_Levels ("$$1", Given_RTL) = "2 2 2", "W5: ETs before EN");
      Assert (Line_Levels ("1%", Given_RTL) = "2 2", "W5: ET after EN");
      Assert (Line_Levels ("$" & Alef, Given_LTR) = "0 1", "W6: a lone ET is ON");
      Assert (Line_Levels ("a 1", Given_RTL) = "2 2 2", "W7: EN after L is L");
      Assert (Line_Levels (Alef & " 1", Given_RTL) = "1 1 2", "W7: EN after R stays EN");
   end Test_Weak;

   procedure Test_Neutral is
   begin
      Section ("N0-N2");
      Assert (Line_Levels (Alef & " " & Bet, Given_LTR) = "1 1 1", "N1: between Rs is R");
      Assert (Line_Levels ("a " & Alef, Given_LTR) = "0 0 1", "N2: between L and R is e");
      Assert (Line_Levels (Alef & " 1", Given_LTR) = "1 1 2", "N1: EN counts as R");
      Assert (Line_Levels ("a (" & Alef & ")", Given_LTR) = "0 0 0 1 0",
              "N0: R inside, L before: brackets take e");
      Assert (Line_Levels (Alef & " (b)", Given_RTL) = "1 1 1 2 1",
              "N0: L inside an rtl paragraph, R before: brackets take e");
      Assert (Line_Levels (Alef & "(" & Bet & ")a", Given_LTR) = "1 1 1 1 0",
              "N0: opposite inside and before: brackets take it");
      Assert (Line_Levels ("a(!)" & Alef, Given_RTL) = "2 1 1 1 1",
              "N0: no strong inside: the brackets are left to N1");
      Assert (Line_Levels ("a[" & Alef & ")" & Bet & "]", Given_LTR) = "0 0 1 1 1 0",
              "N0: ) does not close [");
      Assert (Line_Levels (Alef & Wide_Wide_Character'Val (16#2329#) & "b"
                           & Wide_Wide_Character'Val (16#3009#), Given_RTL) = "1 1 2 1",
              "N0: U+2329 pairs with U+3009");
      Assert (Line_Levels ("a(" & Alef & ")" & NSM_C, Given_LTR) = "0 0 1 0 0",
              "N0: NSM after a resolved bracket follows it");
   end Test_Neutral;

   procedure Test_Brackets_Overflow is
      Count : constant := Max_Bracket_Depth + 1;
      W     : Wide_Wide_String (1 .. 2 * Count + 2);
      Codes : Code_Array (W'Range);
      Levels : Level_Array (W'Range);
      Para  : Level;
   begin
      Section ("BD16 stack");
      --  a, then 64 opening brackets, R, then 64 closing ones: the 64th
      --  opener overflows the stack, so no pair is found at all.
      W (1) := 'a';
      for I in 1 .. Count loop
         W (1 + I) := '(';
         W (1 + Count + 1 + I) := ')';
      end loop;
      W (Count + 2) := Alef;
      Codes := Codes_Of (W);
      Resolve (Codes, Given_LTR, Levels, Para);
      Assert (Levels (2) = 0 and then Levels (W'Last) = 0,
              "past the stack no pairs: brackets stay neutral and take e");
      Assert (Levels (Count + 1) = 0 and then Levels (Count + 3) = 0,
              "the brackets next to R are still neutral");
   end Test_Brackets_Overflow;

   procedure Test_Line is
   begin
      Section ("L1, L2");
      Assert (Line_Levels (Alef & "  ", Given_LTR) = "1 0 0", "L1: trailing white space");
      Assert (Line_Levels ("a  ", Given_RTL) = "2 1 1", "L1: trailing white space rtl");
      Assert (Line_Levels (Alef & " " & Tab & Bet, Given_LTR) = "1 0 0 1",
              "L1: white space before a tab, and the tab");
      Assert (Line_Levels ("a " & RLI_C & PDI_C, Given_RTL) = "2 1 1 1",
              "L1: isolate controls at the end");
      Assert (Visual ("abc " & Alef & Bet & Gimel & " def", Given_LTR)
                = "abc " & Gimel & Bet & Alef & " def", "L2: rtl run in ltr");
      Assert (Visual (Alef & Bet & " 2024", Given_RTL) = "2024 " & Bet & Alef,
              "L2: digits keep their order in rtl");
      Assert (Visual (Alef & " abc def " & Bet, Given_RTL) = Bet & " abc def " & Alef,
              "L2: Latin words keep their order in rtl");
   end Test_Line;

   ---------------------------------------------------------------------------
   --  Conformance files
   ---------------------------------------------------------------------------

   Data_Variable : constant String := "ADI_UNICODE_TESTS";

   --  The fields of Line split at Sep, trimmed.
   package String_Vectors is new Ada.Containers.Vectors (Positive, Unbounded_String);

   function Split (Line : String; Sep : Character) return String_Vectors.Vector is
      Result : String_Vectors.Vector;
      Start  : Positive := Line'First;
   begin
      for I in Line'Range loop
         if Line (I) = Sep then
            Result.Append (To_Unbounded_String
              (Ada.Strings.Fixed.Trim (Line (Start .. I - 1), Ada.Strings.Both)));
            Start := I + 1;
         end if;
      end loop;
      Result.Append (To_Unbounded_String
        (Ada.Strings.Fixed.Trim (Line (Start .. Line'Last), Ada.Strings.Both)));
      return Result;
   end Split;

   --  The words of Line, split at spaces and tabs.
   function Words (Line : String) return String_Vectors.Vector is
      Result : String_Vectors.Vector;
      I      : Natural := Line'First;
   begin
      while I <= Line'Last loop
         if Line (I) = ' ' or else Line (I) = ASCII.HT then
            I := I + 1;
         else
            declare
               J : Natural := I;
            begin
               while J < Line'Last and then Line (J + 1) /= ' ' and then Line (J + 1) /= ASCII.HT loop
                  J := J + 1;
               end loop;
               Result.Append (To_Unbounded_String (Line (I .. J)));
               I := J + 1;
            end;
         end if;
      end loop;
      return Result;
   end Words;

   --  Expected levels, -1 for x.
   function Expected_Levels (Text : String) return Natural_Vectors.Vector is
      Result : Natural_Vectors.Vector;
   begin
      for W of Words (Text) loop
         Result.Append (if To_String (W) = "x" then Natural'Last else Natural'Value (To_String (W)));
      end loop;
      return Result;
   end Expected_Levels;

   function Expected_Order (Text : String) return Natural_Vectors.Vector is
      Result : Natural_Vectors.Vector;
   begin
      for W of Words (Text) loop
         Result.Append (Natural'Value (To_String (W)));
      end loop;
      return Result;
   end Expected_Order;

   --  Whether Classes resolved and ordered as one line in Dir give the
   --  expected levels (Natural'Last for x) and the visual order of the
   --  characters that have one, zero-based; and the paragraph level.
   function Check
     (Classes  : Class_Array;
      Codes    : Code_Array;
      Has_Codes : Boolean;
      Dir      : Paragraph_Direction;
      Want_Levels : Natural_Vectors.Vector;
      Want_Order  : Natural_Vectors.Vector;
      Want_Para   : Integer;
      Got      : out Unbounded_String) return Boolean
   is
      Levels : Level_Array (Classes'Range);
      Order  : Index_Array (Classes'Range);
      Para   : Level;
      Ok     : Boolean := True;
      Shown  : Natural := 0;
   begin
      if Has_Codes then
         Resolve (Codes, Dir, Levels, Para);
      else
         Resolve_Classes (Classes, Dir, Levels, Para);
      end if;
      Reset_Whitespace (Classes, Para, Levels);
      Visual_Order (Levels, Order);
      Got := To_Unbounded_String ("levels");
      if Want_Para >= 0 and then Para /= Want_Para then
         Ok := False;
      end if;
      if Natural (Want_Levels.Length) /= Classes'Length then
         return False;
      end if;
      for I in Classes'Range loop
         if Is_Removed (Classes (I)) then
            Append (Got, " x");
            if Want_Levels (I) /= Natural'Last then
               Ok := False;
            end if;
         else
            Append (Got, Levels (I)'Image);
            if Want_Levels (I) /= Levels (I) then
               Ok := False;
            end if;
         end if;
      end loop;
      Append (Got, "; order");
      for K in Order'Range loop
         if not Is_Removed (Classes (Order (K))) then
            Append (Got, Natural'Image (Order (K) - 1));
            Shown := Shown + 1;
            if Shown > Natural (Want_Order.Length)
              or else Want_Order (Shown) /= Order (K) - 1
            then
               Ok := False;
            end if;
         end if;
      end loop;
      if Shown /= Natural (Want_Order.Length) then
         Ok := False;
      end if;
      Append (Got, "; para" & Para'Image);
      return Ok;
   end Check;

   procedure Run_Bidi_Test (Path : String) is
      use Ada.Text_IO;
      F : File_Type;
      Want_Levels, Want_Order : Natural_Vectors.Vector;
      Cases, Passed : Natural := 0;
      Reported : Natural := 0;
      Line_No  : Natural := 0;
   begin
      Section ("BidiTest: " & Path);
      Open (F, In_File, Path);
      while not End_Of_File (F) loop
         declare
            Line : constant String := Get_Line (F);
         begin
            Line_No := Line_No + 1;
            if Line'Length = 0 or else Line (Line'First) = '#' then
               null;
            elsif Ada.Strings.Fixed.Index (Line, "@Levels:") = Line'First then
               Want_Levels := Expected_Levels (Line (Line'First + 8 .. Line'Last));
            elsif Ada.Strings.Fixed.Index (Line, "@Reorder:") = Line'First then
               Want_Order := Expected_Order (Line (Line'First + 9 .. Line'Last));
            elsif Line (Line'First) = '@' then
               null;
            else
               declare
                  Parts : constant String_Vectors.Vector := Split (Line, ';');
                  Names : constant String_Vectors.Vector := Words (To_String (Parts (1)));
                  Bits  : constant Natural := Natural'Value ("16#" & To_String (Parts (2)) & "#");
                  Classes : Class_Array (1 .. Natural (Names.Length));
                  No_Codes : constant Code_Array (1 .. 0) := [];
               begin
                  for I in Classes'Range loop
                     Classes (I) := Bidi_Class'Value (To_String (Names (I)));
                  end loop;
                  for Bit in 0 .. 2 loop
                     if Bits / 2 ** Bit mod 2 = 1 then
                        declare
                           Dir : constant Paragraph_Direction :=
                             (case Bit is when 0 => Auto, when 1 => Given_LTR, when others => Given_RTL);
                           Got : Unbounded_String;
                        begin
                           Cases := Cases + 1;
                           if Check (Classes, No_Codes, False, Dir, Want_Levels, Want_Order, -1, Got) then
                              Passed := Passed + 1;
                           elsif Reported < Max_Reports then
                              Reported := Reported + 1;
                              Put_Line ("  line" & Line_No'Image & " " & Line & " dir " & Dir'Image
                                        & ": got " & To_String (Got));
                           end if;
                        end;
                     end if;
                  end loop;
               end;
            end if;
         end;
      end loop;
      Close (F);
      Put_Line ("  BidiTest:" & Passed'Image & " of" & Cases'Image & " pass");
      Assert (Cases > 0 and then Passed = Cases, "every BidiTest case passes");
   end Run_Bidi_Test;

   procedure Run_Character_Test (Path : String) is
      use Ada.Text_IO;
      F : File_Type;
      Cases, Passed : Natural := 0;
      Reported : Natural := 0;
      Line_No  : Natural := 0;
   begin
      Section ("BidiCharacterTest: " & Path);
      Open (F, In_File, Path);
      while not End_Of_File (F) loop
         declare
            Line : constant String := Get_Line (F);
         begin
            Line_No := Line_No + 1;
            if Line'Length > 0 and then Line (Line'First) /= '#' then
               declare
                  Parts : constant String_Vectors.Vector := Split (Line, ';');
                  Hex   : constant String_Vectors.Vector := Words (To_String (Parts (1)));
                  Codes : Code_Array (1 .. Natural (Hex.Length));
                  Classes : Class_Array (Codes'Range);
                  Dir   : constant Paragraph_Direction :=
                    (case Natural'Value (To_String (Parts (2))) is
                        when 0 => Given_LTR, when 1 => Given_RTL, when others => Auto);
                  Got   : Unbounded_String;
               begin
                  for I in Codes'Range loop
                     Codes (I) := Code_Point'Value ("16#" & To_String (Hex (I)) & "#");
                     Classes (I) := Class_Of (Codes (I));
                  end loop;
                  Cases := Cases + 1;
                  if Check (Classes, Codes, True, Dir,
                            Expected_Levels (To_String (Parts (4))),
                            Expected_Order (To_String (Parts (5))),
                            Natural'Value (To_String (Parts (3))), Got)
                  then
                     Passed := Passed + 1;
                  elsif Reported < Max_Reports then
                     Reported := Reported + 1;
                     Put_Line ("  line" & Line_No'Image & " " & Line & ": got " & To_String (Got));
                  end if;
               end;
            end if;
         end;
      end loop;
      Close (F);
      Put_Line ("  BidiCharacterTest:" & Passed'Image & " of" & Cases'Image & " pass");
      Assert (Cases > 0 and then Passed = Cases, "every BidiCharacterTest case passes");
   end Run_Character_Test;

   ---------------------------------------------------------------------------
   --  Cost on hostile input
   ---------------------------------------------------------------------------

   procedure Test_Hostile is
      use type Ada.Calendar.Time;
      N      : constant := 400_000;
      Codes_H  : Code_Arrays.Holder (1, N);
      Codes    : Code_Array renames Codes_H.Data.all;
      Levels_H : Level_Arrays.Holder (1, N);
      Levels   : Level_Array renames Levels_H.Data.all;
      Order_H  : Index_Arrays.Holder (1, N);
      Order    : Index_Array renames Order_H.Data.all;
      Para     : Level;
      Start    : Ada.Calendar.Time;
      Took     : Duration;
      Patterns : constant array (1 .. 4) of Wide_Wide_String (1 .. 4) :=
        [FSI_C & RLE_C & "(" & Alef,
         RLI_C & LRO_C & "[" & 'a',
         "((((" ,
         FSI_C & FSI_C & FSI_C & "a"];
   begin
      Section ("hostile input");
      for P of Patterns loop
         for I in Codes'Range loop
            Codes (I) := Wide_Wide_Character'Pos (P ((I - 1) mod 4 + 1));
         end loop;
         Start := Ada.Calendar.Clock;
         Resolve (Codes, Auto, Levels, Para);
         Visual_Order (Levels, Order);
         Took := Ada.Calendar.Clock - Start;
         Ada.Text_IO.Put_Line ("  " & N'Image & " characters:" & Took'Image & " s");
         --  Resolve counts no work: a hang guard.
         Assert (Took < Hang_Guard, "nested controls and brackets resolve within the hang guard");
      end loop;

      --  A closing bracket drops the sixty-one openers above its own:
      --  more opening brackets than half the text.
      declare
         W      : Wide_Wide_String (1 .. 126) := [others => '('];
         Levels : Level_Array (W'Range);
         Para   : Level;
      begin
         W (1) := '[';
         W (63) := ']';
         W (64) := '[';
         W (126) := ']';
         Resolve (Codes_Of (W), Given_LTR, Levels, Para);
         Assert (Levels (W'Last) = 0, "openers past half the text are held");
      end;
   end Test_Hostile;

begin
   Start_Suite ("Bidi Test");

   Test_Classes;
   Test_Paragraph;
   Test_Explicit;
   Test_Weak;
   Test_Neutral;
   Test_Brackets_Overflow;
   Test_Line;
   Test_Hostile;

   if Ada.Environment_Variables.Exists (Data_Variable) then
      declare
         Dir       : constant String := Ada.Environment_Variables.Value (Data_Variable);
         Bidi_Path : constant String := Dir & "/BidiTest.txt";
         Char_Path : constant String := Dir & "/BidiCharacterTest.txt";
      begin
         Assert (Ada.Directories.Exists (Bidi_Path), Bidi_Path & " exists");
         Assert (Ada.Directories.Exists (Char_Path), Char_Path & " exists");
         if Ada.Directories.Exists (Bidi_Path) then
            Run_Bidi_Test (Bidi_Path);
         end if;
         if Ada.Directories.Exists (Char_Path) then
            Run_Character_Test (Char_Path);
         end if;
      end;
   else
      Ada.Text_IO.Put_Line
        ("NOTE: conformance files not run: set " & Data_Variable
         & " to a directory holding BidiTest.txt and BidiCharacterTest.txt"
         & " (docs/build.md)");
   end if;

   Finish;
end Bidi_Test;
