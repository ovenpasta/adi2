--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Bidi;
with Adi.Widget.Html_View.Metrics; use Adi.Widget.Html_View.Metrics;

package body Adi.Widget.Html_View.Selection is

   function Precedes (L, R : Text_Run) return Boolean is (Precedes (L.Start, R.Start));
   package Run_Sorting is new Text_Run_Vectors.Generic_Sorting ("<" => Precedes);

   --  The bytes of Run before P.
   function Length_Before (Run : Text_Run; P : Text_Position) return Natural is
     (if not Precedes (Run.Start, P) then 0
      elsif P.Node = Run.Start.Node then Natural'Min (Run.Length, P.Offset - Run.Start.Offset)
      else Run.Length);

   procedure Select_All (Doc : in out Document_State) is
      Last : constant Natural := Doc.Source_Nodes;
   begin
      if Last = 0 then
         Doc.Selected := (others => <>);
         return;
      end if;
      Doc.Selected :=
        (First => (Node => 1, Offset => 1),
         Last  =>
           (Node   => Last,
            Offset =>
              (if Doc.Nodes (Last).Kind = Text_Node then Length (Doc.Nodes (Last).Text) + 1
               else 1)));
   end Select_All;

   function Text (Doc : Document_State) return String is
      First : Text_Position renames Doc.Selected.First;
      Last  : Text_Position renames Doc.Selected.Last;
      --  In document order: layout leaves absolutes and floats out of it.
      Runs   : Text_Run_Vectors.Vector := Doc.Layout_Cache.Runs;
      Next   : Positive := 1;
      Result : Unbounded_String;
      --  Line feeds, and a collapsed space, due before the next text.
      Breaks : Natural := 0;
      Space  : Boolean := False;
      --  What the cell or row just ended is parted by from another.
      Parting : Text_Break := No_Break;
      --  The elements around the node reached, innermost last.
      Open    : Node_Index_Vectors.Vector;

      function Break_Of (Element : Positive) return Text_Break is
        (if Element <= Natural (Doc.Layout_Cache.Text_Breaks.Length)
         then Doc.Layout_Cache.Text_Breaks (Element) else No_Break);

      procedure Part (Lines : Positive) is
      begin
         Breaks := Natural'Max (Breaks, Lines);
      end Part;

      procedure Put_Breaks is
      begin
         if Breaks > 0 then
            if Length (Result) > 0 then
               Append (Result, [1 .. Breaks => ASCII.LF]);
            end if;
            Breaks := 0;
            Space := False;
         end if;
      end Put_Breaks;

      --  A tab, or a line feed, which starts no text.
      procedure Put_Separator (C : Character) is
      begin
         Put_Breaks;
         Space := False;
         if C /= ASCII.LF or else Length (Result) > 0 then
            Append (Result, C);
         end if;
      end Put_Separator;

      procedure Enter (Element : Positive) is
      begin
         case Break_Of (Element) is
            when No_Break        => null;
            when Block_Break     => Part (1);
            when Paragraph_Break => Part (2);
            when Row_Break       =>
               if Parting = Row_Break then
                  Put_Separator (ASCII.LF);
               end if;
               Parting := No_Break;
            when Cell_Break      =>
               if Parting = Cell_Break and then Precedes (First, (Element, 1)) then
                  Put_Separator (ASCII.HT);
               end if;
               Parting := No_Break;
         end case;
      end Enter;

      procedure Leave (Element : Positive) is
         Break : constant Text_Break := Break_Of (Element);
      begin
         case Break is
            when No_Break              => null;
            when Row_Break | Cell_Break => Parting := Break;
            when Block_Break | Paragraph_Break =>
               Part (if Break = Block_Break then 1 else 2);
               Parting := No_Break;
         end case;
      end Leave;

      --  What of Run is between First and Last.
      procedure Put_Run (Run : Text_Run) is
         From : constant Natural := Length_Before (Run, First);
         To   : constant Natural := Length_Before (Run, Last);
      begin
         if Run.Kind = Line_Break then
            if not Precedes (Run.Start, First) and then Precedes (Run.Start, Last) then
               Put_Separator (ASCII.LF);
            end if;
            return;
         end if;
         Space := Space or else Run.Kind in Spaced_Words | Collapsed_Space;
         if From < To then
            Put_Breaks;
            if Space and then Length (Result) > 0
              and then Element (Result, Length (Result)) not in ASCII.LF | ASCII.HT
            then
               Append (Result, ' ');
            end if;
            Space := False;
            Append
              (Result,
               Slice (Doc.Nodes.Constant_Reference (Run.Start.Node).Text,
                      Run.Start.Offset + From, Run.Start.Offset + To - 1));
         end if;
      end Put_Run;
   begin
      if Runs.Is_Empty then
         return "";
      end if;
      Run_Sorting.Sort (Runs);
      for I in 1 .. Last.Node loop
         while not Open.Is_Empty
           and then Open.Last_Element /= Doc.Nodes.Constant_Reference (I).Parent
         loop
            Leave (Open.Last_Element);
            Open.Delete_Last;
         end loop;
         if Doc.Nodes.Constant_Reference (I).Kind = Element_Node then
            Enter (I);
            Open.Append (I);
         end if;
         while Next <= Runs.Last_Index and then Runs (Next).Start.Node = I loop
            Put_Run (Runs (Next));
            Next := Next + 1;
         end loop;
      end loop;
      declare
         Stop : Natural := Length (Result);
      begin
         while Stop > 0 and then Element (Result, Stop) = ASCII.LF loop
            Stop := Stop - 1;
         end loop;
         return Slice (Result, 1, Stop);
      end;
   end Text;

   procedure Selected_Columns
     (Doc      : Document_State;
      Run      : Text_Run;
      Length   : Natural;
      From, To : out Natural)
   is
      Sel  : Text_Selection renames Doc.Selected;
      --  A collapsed space drawn before the run's own bytes, or alone.
      Lead : constant Natural := (if Run.Kind = Collapsed_Space then 0 else Length - Run.Length);

      function Column_Of (P : Text_Position) return Natural is
        (if Precedes (P, Run.Start) then 0
         elsif Run.Kind = Collapsed_Space then (if P = Run.Start then 0 else Length)
         else Lead + Length_Before (Run, P));
   begin
      From := Column_Of (Sel.First);
      To := Natural'Max (From, Column_Of (Sel.Last));
   end Selected_Columns;

   function Edge_Of (Self : in out Html_View; It : Item; Column : Natural) return Pixel_Type is
      use type Adi.Bidi.Shaping;
      Text  : constant String := To_String (It.Text_Content);
      Style : Resolved_Style renames Ref (It.Style_Override).all;
      RTL   : constant Boolean :=
        It.Shaping = Adi.Bidi.Shape_RTL
        or else (It.Shaping = Adi.Bidi.Shape_Default
                 and then Adi.Bidi.Is_Shaped_RTL (Text, Style.Direction, Style.Unicode_Bidi));
      Width : constant Pixel_Type :=
        (if Column = 0 then 0.0
         elsif Column >= Text'Length then It.Geometry.Width
         else Pixel_Type'Min
                (It.Geometry.Width,
                 --  Its font size is in device pixels: no other is read.
                 Measure_Text
                   (Self.Doc.all, Style, Text (1 .. Column), Self.Content_Scale,
                    0.0, 0.0, 0.0, It.Shaping).Width));
   begin
      return It.Geometry.X + (if RTL then It.Geometry.Width - Width else Width);
   end Edge_Of;

end Adi.Widget.Html_View.Selection;
