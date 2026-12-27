--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Bidi;
with Adi.Layout_Util; use Adi.Layout_Util;
with Adi.UTF8;
with Adi.Widget.Html_View.Markup;  use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Metrics; use Adi.Widget.Html_View.Metrics;

package body Adi.Widget.Html_View.Selection is

   function Precedes (L, R : Text_Run) return Boolean is (Precedes (L.Start, R.Start));
   package Run_Sorting is new Text_Run_Vectors.Generic_Sorting ("<" => Precedes);

   --  The bytes of Run before P.
   function Length_Before (Run : Text_Run; P : Text_Position) return Natural is
     (if not Precedes (Run.Start, P) then 0
      elsif P.Node = Run.Start.Node then Natural'Min (Run.Length, P.Offset - Run.Start.Offset)
      else Run.Length);

   function Break_Of (Doc : Document_State; Node : Positive) return Text_Break is
     (if Node <= Natural (Doc.Layout_Cache.Text_Breaks.Length)
      then Doc.Layout_Cache.Text_Breaks (Node) else No_Break);

   --  The end of what Root holds: of its last descendant.
   function End_Of (Doc : Document_State; Root : Positive) return Text_Position is
      Last : Positive := Root;
   begin
      loop
         declare
            N   : Node renames Doc.Nodes.Constant_Reference (Last).Element.all;
            Kid : Natural := 0;
         begin
            case N.Kind is
               when Text_Node    => return (Last, Length (N.Text) + 1);
               when Element_Node =>
                  for K of reverse N.Children loop
                     Kid := K;
                     exit when Kid /= 0;
                  end loop;
            end case;
            if Kid = 0 then
               return (Last, 1);
            end if;
            Last := Kid;
         end;
      end loop;
   end End_Of;

   procedure Select_All (Doc : in out Document_State) is
   begin
      Doc.Selected :=
        (if Doc.Source_Nodes = 0 then (others => <>)
         else (First => (Node => 1, Offset => 1), Last => End_Of (Doc, 1)));
      Doc.Anchor := Doc.Selected.First;
   end Select_All;

   --  The bytes of an item's text ahead of its run's own, Length being
   --  the text's: a collapsed space.
   function Lead_Of (Run : Text_Run; Length : Natural) return Natural is
     (if Run.Kind = Collapsed_Space then 0 else Length - Run.Length);

   --  Where the first Column bytes of an item drawing Run end in the
   --  document: ahead of its collapsed space, at the white space it
   --  stands for, when that is in the same node.
   function Place_Of
     (Doc : Document_State; Run : Text_Run; Length, Column : Natural) return Text_Position
   is
      Lead   : constant Natural := Lead_Of (Run, Length);
      Offset : Positive := Run.Start.Offset;
   begin
      if Column >= Lead then
         return (Run.Start.Node, Offset + (Column - Lead));
      end if;
      declare
         Text : Unbounded_String renames
           Doc.Nodes.Constant_Reference (Run.Start.Node).Element.Text;
      begin
         while Offset > 1 and then Is_Whitespace (Element (Text, Offset - 1)) loop
            Offset := Offset - 1;
         end loop;
      end;
      return (Run.Start.Node, Offset);
   end Place_Of;

   function Position_At
     (Self : in out Html_View; X, Y : Pixel_Type; Under : Boolean := False) return Text_Position
   is
      L       : Document_Layout renames Self.Doc.Layout_Cache;
      Content : constant Rectangle :=
        Content_Box (Self.Geometry, Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all);
      --  The point in the document.
      PX      : constant Pixel_Type := X - Content.X;
      PY      : constant Pixel_Type := Y - Content.Y + Get_Scroll_Offset_Y (Self);
      Best    : Natural := 0;
      Best_X, Best_Y : Pixel_Type := Pixel_Type'Last;

      function Distance (V, Low, High : Pixel_Type) return Pixel_Type is
        (Pixel_Type'Max (0.0, Pixel_Type'Max (Low - V, V - High)));
   begin
      for I in L.Items.First_Index .. L.Items.Last_Index loop
         declare
            It : Item renames L.Items.Constant_Reference (I).Element.all;
            Band          : Rectangle;
            Left, Top     : Pixel_Type;
            Right, Bottom : Pixel_Type;
            DX, DY        : Pixel_Type;
         begin
            if It.Source in 1 .. L.Runs.Last_Index then
               Band := Line_Band (L.Runs (It.Source), It);
               Left := Band.X;
               Top := Band.Y;
               Right := Left + Band.Width;
               Bottom := Top + Band.Height;
               if It.Has_Clip then
                  Left := Pixel_Type'Max (Left, It.Clip.X);
                  Top := Pixel_Type'Max (Top, It.Clip.Y);
                  Right := Pixel_Type'Min (Right, It.Clip.X + It.Clip.Width);
                  Bottom := Pixel_Type'Min (Bottom, It.Clip.Y + It.Clip.Height);
               end if;
               if Left < Right and then (Top < Bottom or else not It.Has_Clip) then
                  DX := Distance (PX, Left, Right);
                  DY := Distance (PY, Top, Bottom);
                  --  The last of equals is drawn on top.
                  if DY < Best_Y or else (DY = Best_Y and then DX <= Best_X) then
                     Best := I;
                     Best_X := DX;
                     Best_Y := DY;
                  end if;
               end if;
            end if;
         end;
      end loop;
      if Best = 0 then
         return (others => <>);
      end if;

      declare
         It   : constant Item := L.Items (Best);
         Text : constant String := To_String (It.Text_Content);
         --  Its edges after Low and High bytes are on either side of the
         --  point, or at the end nearest it: they close in on it.
         Low  : Natural := 0;
         High : Natural := Text'Length;
         Mid, First, Last : Natural;
         RTL  : constant Boolean := Edge_Of (Self, It, 0) > Edge_Of (Self, It, High);
      begin
         loop
            UTF8.Letter_At (Text, (Low + High) / 2, First, Last);
            Mid := (if First > Low then First else Last);
            exit when Mid >= High;
            if (Edge_Of (Self, It, Mid) <= PX) /= RTL then
               Low := Mid;
            else
               High := Mid;
            end if;
         end loop;
         return Place_Of
           (Self.Doc.all, L.Runs (It.Source), Text'Length,
            (if Under
               or else abs (Edge_Of (Self, It, Low) - PX) < abs (Edge_Of (Self, It, High) - PX)
             then Low else High));
      end;
   end Position_At;

   procedure Move_To (Self : in out Html_View; P : Text_Position; Restart : Boolean := False) is
      Doc : Document_State renames Self.Doc.all;
      Old : constant Text_Selection := Doc.Selected;
   begin
      if Restart or else Doc.Anchor.Node = 0 then
         Doc.Anchor := P;
      end if;
      Doc.Selected :=
        (if Precedes (P, Doc.Anchor) then (First => P, Last => Doc.Anchor)
         else (First => Doc.Anchor, Last => P));
      if Doc.Selected /= Old then
         Mark_Render_Dirty (Self);
      end if;
   end Move_To;

   --  Selects from First to Last, First staying while the pointer moves.
   procedure Select_Between (Self : in out Html_View; First, Last : Text_Position) is
   begin
      Move_To (Self, First, Restart => True);
      Move_To (Self, Last);
   end Select_Between;

   procedure Select_Word (Self : in out Html_View; X, Y : Pixel_Type) is
      P           : constant Text_Position := Position_At (Self, X, Y, Under => True);
      First, Last : Natural;
   begin
      if P.Node /= 0 then
         UTF8.Word_At (To_String (Self.Doc.Nodes (P.Node).Text), P.Offset - 1, First, Last);
         Select_Between (Self, (P.Node, First + 1), (P.Node, Last + 1));
      end if;
   end Select_Word;

   procedure Select_Block (Self : in out Html_View; X, Y : Pixel_Type) is
      Doc   : Document_State renames Self.Doc.all;
      Low   : Natural := Position_At (Self, X, Y).Node;
      High  : Natural;
      Block : Natural;
   begin
      if Low = 0 then
         return;
      end if;
      Block := Doc.Nodes (Low).Parent;
      while Block /= 0 and then Break_Of (Doc, Block) = No_Break loop
         Low := Block;
         Block := Doc.Nodes (Low).Parent;
      end loop;
      High := Low;
      if Block /= 0 then
         declare
            Kids : constant Node_Index_Vectors.Vector := Doc.Nodes (Block).Children;
            At_Kid : constant Natural := Doc.Nodes (Low).Position;
         begin
            for K in reverse 1 .. At_Kid - 1 loop
               exit when Kids (K) /= 0 and then Break_Of (Doc, Kids (K)) /= No_Break;
               Low := (if Kids (K) = 0 then Low else Kids (K));
            end loop;
            for K in At_Kid + 1 .. Kids.Last_Index loop
               exit when Kids (K) /= 0 and then Break_Of (Doc, Kids (K)) /= No_Break;
               High := (if Kids (K) = 0 then High else Kids (K));
            end loop;
         end;
      end if;
      Select_Between (Self, (Low, 1), End_Of (Doc, High));
   end Select_Block;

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
         case Break_Of (Doc, Element) is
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
         Break : constant Text_Break := Break_Of (Doc, Element);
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
      Lead : constant Natural := Lead_Of (Run, Length);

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
         --  Spaces are of one width, and those a tab is drawn as of its.
         elsif (for all K of Text => K = ' ') then
           It.Geometry.Width * Pixel_Type (Column) / Pixel_Type (Text'Length)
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
