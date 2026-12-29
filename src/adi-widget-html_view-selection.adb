--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with GNAT.UTF_32;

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

   function Whole (Doc : Document_State) return Text_Selection is
     (if Doc.Source_Nodes = 0 then (others => <>)
      else (First => (Node => 1, Offset => 1), Last => End_Of (Doc, 1)));

   procedure Select_All (Doc : in out Document_State) is
   begin
      Doc.Selected := Whole (Doc);
      Doc.Anchor := Doc.Selected.First;
   end Select_All;

   --  The bytes of an item's text ahead of its run's own, Length being
   --  the text's: a collapsed space.
   function Lead_Of (Run : Text_Run; Length : Natural) return Natural is
     (if Run.Kind = Collapsed_Space then 0 else Length - Run.Length - Natural (Run.Hyphen));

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
         --  A hyphen drawn after it is none of the document's.
         return (Run.Start.Node,
                 Offset + Natural'Min (Column, Length - Natural (Run.Hyphen)) - Lead);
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

   --  Text in lower case, each character by the table of GNAT's runtime,
   --  but for one whose lower case would take more or fewer bytes: offsets
   --  in it hold for Text.
   function Folded (Text : String) return String is
      I    : Positive := Text'First;
      Code : Natural;
      Size : Positive;
   begin
      return Result : String := Text do
         while I <= Text'Last loop
            Size := 1;
            if Text (I) in 'A' .. 'Z' then
               Result (I) := Character'Val (Character'Pos (Text (I)) + 32);
            elsif Text (I) > ASCII.DEL then
               UTF8.Decode (Text, I, Code, Size);
               declare
                  Lower : constant Natural :=
                    Natural (GNAT.UTF_32.UTF_32_To_Lower_Case (GNAT.UTF_32.UTF_32 (Code)));
               begin
                  if Lower /= Code and then UTF8.Encode (Lower)'Length = Size then
                     Result (I .. I + Size - 1) := UTF8.Encode (Lower);
                  end if;
               end;
            end if;
            I := I + Size;
         end loop;
      end return;
   end Folded;

   NBSP : constant String := UTF8.Encode (16#A0#);

   --  The first no-break space or soft hyphen in Text, 0 for none, each
   --  Mark_Length bytes: a search reads a space for the one, nothing for
   --  the other.
   Mark_Length : constant := 2;
   function Next_Mark (Text : String) return Natural is
   begin
      for I in Text'First .. Text'Last - 1 loop
         if Text (I) = NBSP (1) and then Text (I .. I + 1) in NBSP | Soft_Hyphen then
            return I;
         end if;
      end loop;
      return 0;
   end Next_Mark;

   function Read_As (Mark : String) return String is (if Mark = NBSP then " " else "");

   --  Text as a search reads its marks.
   function Spaced (Text : String) return String is
      Result : Unbounded_String;
      Low    : Positive := Text'First;
      Hit    : Natural;
   begin
      loop
         Hit := Next_Mark (Text (Low .. Text'Last));
         exit when Hit = 0;
         Append (Result, Text (Low .. Hit - 1) & Read_As (Text (Hit .. Hit + 1)));
         Low := Hit + Mark_Length;
      end loop;
      return To_String (Result) & Text (Low .. Text'Last);
   end Spaced;

   --  A run in the text read, or a part of one, its first byte there at
   --  At_Byte.
   type Placed_Run is record
      At_Byte : Positive;
      Run     : Text_Run;
   end record;
   package Placed_Run_Vectors is new Ada.Containers.Vectors (Positive, Placed_Run);

   --  The text of Span as Text gives it, or, for a search (Fold), Folded
   --  and Spaced; and where the runs with text in it are. A no-break space
   --  made a space is between two places, as collapsed white space is, and
   --  so is a soft hyphen, left out.
   procedure Read
     (Doc    : Document_State;
      Span   : Text_Selection;
      Fold   : Boolean;
      Result : out Unbounded_String;
      Places : out Placed_Run_Vectors.Vector)
   is
      First : Text_Position renames Span.First;
      Last  : Text_Position renames Span.Last;
      --  In document order: layout leaves absolutes and floats out of it.
      Runs   : Text_Run_Vectors.Vector := Doc.Layout_Cache.Runs;
      Next   : Positive := 1;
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
            declare
               Piece : constant String :=
                 Slice (Doc.Nodes.Constant_Reference (Run.Start.Node).Text,
                        Run.Start.Offset + From, Run.Start.Offset + To - 1);
               Low   : Positive := Piece'First;
               Hit   : Natural;
               Part  : Text_Run := Run;
            begin
               loop
                  Hit := (if Fold then Next_Mark (Piece (Low .. Piece'Last)) else 0);
                  Part.Start.Offset := Run.Start.Offset + From + (Low - Piece'First);
                  Part.Length := (if Hit = 0 then Piece'Last + 1 else Hit) - Low;
                  Places.Append (Placed_Run'(At_Byte => Length (Result) + 1, Run => Part));
                  Append (Result,
                          (if Fold then Folded (Piece (Low .. Low + Part.Length - 1)) else Piece));
                  exit when Hit = 0;
                  Append (Result, Read_As (Piece (Hit .. Hit + 1)));
                  Low := Hit + Mark_Length;
               end loop;
            end;
         end if;
      end Put_Run;
   begin
      Result := Null_Unbounded_String;
      Places.Clear;
      if Runs.Is_Empty then
         return;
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
         Head (Result, Stop);
      end;
   end Read;

   function Text (Doc : Document_State) return String is
      Result : Unbounded_String;
      Places : Placed_Run_Vectors.Vector;
   begin
      Read (Doc, Doc.Selected, Fold => False, Result => Result, Places => Places);
      return To_String (Result);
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
         --  The hyphen drawn after a soft one is selected with it.
         elsif Length_Before (Run, P) = Run.Length then Length
         else Lead + Length_Before (Run, P));
   begin
      From := Column_Of (Sel.First);
      To := Natural'Max (From, Column_Of (Sel.Last));
   end Selected_Columns;

   --  Scrolls a view that scrolls to the first line with something selected
   --  on it, halfway down the view, unless all of it shows.
   procedure Scroll_To_Selection (Self : in out Html_View) is
      L        : Document_Layout renames Self.Doc.Layout_Cache;
      Band     : Rectangle;
      From, To : Natural := 0;
   begin
      for It of L.Items when It.Source in 1 .. L.Runs.Last_Index loop
         Selected_Columns (Self.Doc.all, L.Runs (It.Source), Length (It.Text_Content), From, To);
         if From < To then
            Band := Line_Band (L.Runs (It.Source), It);
            exit;
         end if;
      end loop;
      --  A fling still running would carry the view on.
      Self.Scroll_Velocity_Y := 0.0;
      if From < To and then Is_Scroll_Enabled_Y (Self)
        and then (Band.Y < Self.Scroll_Offset_Y
                  or else Band.Y + Band.Height > Self.Scroll_Offset_Y + L.Viewport_H)
      then
         Set_Scroll_Offset_Y (Self, Band.Y + (Band.Height - L.Viewport_H) / 2.0);
      end if;
   end Scroll_To_Selection;

   function Find
     (Self : in out Html_View; Pattern : String; Step : Find_Step) return Boolean
   is
      Doc    : Document_State renames Self.Doc.all;
      Key    : constant String := Spaced (Folded (Pattern));
      Text   : Unbounded_String;
      Places : Placed_Run_Vectors.Vector;
      Match  : Natural := 0;

      --  The byte of Text at P, or that ends the text before it.
      function Byte_At (P : Text_Position) return Positive is
      begin
         for Place of reverse Places when not Precedes (P, Place.Run.Start) loop
            return Place.At_Byte + Length_Before (Place.Run, P);
         end loop;
         return 1;
      end Byte_At;

      --  Where the search starts: without a selection, at the first text of
      --  the document the view shows, or else below what it shows.
      function Start return Positive is
         L      : Document_Layout renames Doc.Layout_Cache;
         Top    : Pixel_Type renames Self.Scroll_Offset_Y;
         Best   : Text_Position;
         Showed : Boolean := False;
      begin
         if Precedes (Doc.Selected.First, Doc.Selected.Last) then
            return Byte_At
              (if Step = Find_Next then Doc.Selected.Last else Doc.Selected.First);
         end if;
         for It of L.Items when It.Source in 1 .. L.Runs.Last_Index loop
            declare
               P     : Text_Position renames L.Runs (It.Source).Start;
               Shows : constant Boolean := It.Geometry.Y < Top + L.Viewport_H;
            begin
               if It.Geometry.Y + It.Geometry.Height > Top
                 and then (Best.Node = 0 or else Shows > Showed
                           or else (Shows = Showed and then Precedes (P, Best)))
               then
                  Best := P;
                  Showed := Shows;
               end if;
            end;
         end loop;
         return Byte_At (Best);
      end Start;

      --  What the match covers: a separator at either end of it is what
      --  the document has between the runs around it.
      function Matched return Text_Selection is
         Stop   : constant Positive := Match + Key'Length;
         Result : Text_Selection := (First | Last => Places.First_Element.Run.Start);
      begin
         for Place of Places loop
            if Place.At_Byte <= Match then
               Result.First := Place.Run.Start;
               Result.First.Offset :=
                 @ + Natural'Min (Match - Place.At_Byte, Place.Run.Length);
            end if;
            Result.Last := Place.Run.Start;
            exit when Place.At_Byte >= Stop;
            Result.Last.Offset := @ + Natural'Min (Stop - Place.At_Byte, Place.Run.Length);
            exit when Place.At_Byte + Place.Run.Length >= Stop;
         end loop;
         return Result;
      end Matched;
   begin
      if Key /= "" then
         Read (Doc, Whole (Doc), Fold => True, Result => Text, Places => Places);
      end if;
      if not Places.Is_Empty then
         declare
            From : constant Positive := Start;
         begin
            if Step = Find_Previous then
               Match := (if From = 1 then 0 else Index (Text, Key, From - 1, Ada.Strings.Backward));
            elsif From <= Length (Text) then
               Match := Index (Text, Key, From);
            end if;
         end;
         --  Around the end.
         if Match = 0 then
            Match := Index (Text, Key, (if Step = Find_Previous then Ada.Strings.Backward
                                        else Ada.Strings.Forward));
         end if;
      end if;
      if Match = 0 then
         Select_Between (Self, (others => <>), (others => <>));
         return False;
      end if;
      declare
         Found : constant Text_Selection := Matched;
      begin
         Select_Between (Self, Found.First, Found.Last);
      end;
      Scroll_To_Selection (Self);
      return True;
   end Find;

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
