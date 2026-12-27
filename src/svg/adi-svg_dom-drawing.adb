--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutosvg, Copyright (c) 2020-2026 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Ada.Numerics.Elementary_Functions;
with Ada.Unchecked_Deallocation;
with Interfaces;
with Adi.SVG_DOM.Colors;
with Adi.VG.Paths;
with Adi.VG.Scan;

package body Adi.SVG_DOM.Drawing with SPARK_Mode is

   use Adi.VG;
   package Scan renames Adi.VG.Scan;
   subtype Word is Interfaces.Unsigned_32;
   use type Word;

   type Drawing_Mode is (Painting, Clipping, Measuring);

   type State is record
      --  No_Node in the state a walk starts from.
      Element        : Node := No_Node;
      Mode           : Drawing_Mode := Painting;
      M              : Matrix;
      --  What percentages are of.
      View_W, View_H : VG.Length := 0.0;
   end record;

   --  What the walk starts from and the root come first.
   Max_Level : constant := Max_Depth + 2;
   subtype Level is Natural range 0 .. Max_Level;
   type State_Array is array (Level range 1 .. Max_Level) of State;

   subtype Work_Count is Natural range 0 .. Max_Work;

   type Context is limited record
      --  The elements being drawn, each in the one below it: a `use` is what
      --  its instance is in, so the stack, not the tree, is what an instance
      --  inherits from.
      Open    : State_Array;
      Top     : Level := 0;
      Current : VG.Color;
      --  The shape at hand.
      Path    : Paths.Path;
      Work    : Work_Count := 0;
      --  What Measuring adds up.
      Bounds  : Rect := Invalid_Rect;
   end record;

   procedure Count (C : in out Context; Work : Natural)
     with Post => C.Top = C.Top'Old and then C.Work >= C.Work'Old
       and then C.Open = C.Open'Old;

   procedure Count (C : in out Context; Work : Natural) is
   begin
      C.Work := (if Work < Max_Work - C.Work then C.Work + Work else Max_Work);
   end Count;

   --  The state drawing is in.
   function Now (C : Context) return State is (C.Open (C.Top))
     with Pre => C.Top > 0;

   --  Attribute values, and what is cut from them.
   function Is_Text (Text : String) return Boolean is
     (Text'First >= 1 and then Text'Last < Positive'Last);

   ------------
   -- Values --
   ------------

   function Own (Doc : Document; N : Node; Id : Known_Attribute) return String is
     (Slice (Doc, Value_Of (Doc, N, Id)))
     with Post => Is_Text (Own'Result);

   --  From N, C.Open (From)'s element, to the one it is drawn in; where the
   --  walk started, and from From 0, the tree goes on.
   procedure Go_Up
     (Doc : Document; C : Context; N : in out Node; From : in out Level) is
   begin
      if From > 1 and then C.Open (From - 1).Element /= No_Node then
         From := From - 1;
         N := C.Open (From).Element;
      else
         From := 0;
         N := Parent (Doc, N);
      end if;
   end Go_Up;

   --  The value of an inherited property, from the nearest that has one:
   --  empty without.
   function Property (Doc : Document; C : Context; Id : Known_Attribute) return String
     with Pre => C.Top > 0, Post => Is_Text (Property'Result);

   function Property (Doc : Document; C : Context; Id : Known_Attribute) return String
   is
      N    : Node := Now (C).Element;
      From : Level := C.Top;
      V    : Span;
   begin
      for Step in 0 .. Doc.Nodes.Count + Max_Level loop
         exit when N = No_Node;
         V := Value_Of (Doc, N, Id);
         if V /= No_Span and then Slice (Doc, V) /= "inherit" then
            return Slice (Doc, V);
         end if;
         Go_Up (Doc, C, N, From);
      end loop;
      return "";
   end Property;

   --  A number or a percentage, within 0 .. 1.
   function Unit_Number (Text : String; Default : Unit := 1.0) return Unit
     with Pre => Is_Text (Text);

   function Unit_Number (Text : String; Default : Unit := 1.0) return Unit is
      Pos     : Positive := Text'First;
      V       : Coordinate;
      Found   : Boolean;
      Percent : Boolean;
   begin
      Scan.Number (Text, Pos, V, Found);
      if not Found then
         return Default;
      end if;
      Scan.Skip (Text, Pos, '%', Percent);
      if Pos <= Text'Last then
         return Default;
      end if;
      return Clamp (if Percent then V / 100.0 else V);
   end Unit_Number;

   -------------
   -- Lengths --
   -------------

   type Length_Unit is (Pixels, Percent, Font_Size, Root_Font_Size);
   type Measure_Value is record
      Value : Coordinate := 0.0;
      Unit  : Length_Unit := Pixels;
   end record;
   Zero  : constant Measure_Value := (0.0, Pixels);
   Half  : constant Measure_Value := (50.0, Percent);
   Whole : constant Measure_Value := (100.0, Percent);
   --  A negative default tells what is left out.
   Unset : constant Measure_Value := (-1.0, Pixels);

   type Unit_Record is record
      Name   : String (1 .. 3);
      Last   : Positive range 1 .. 3;
      Factor : Coordinate;
      Unit   : Length_Unit;
   end record;

   Units : constant array (1 .. 10) of Unit_Record :=
     [("px ", 2, 1.0, Pixels),
      ("em ", 2, 1.0, Font_Size),
      ("ex ", 2, 0.5, Font_Size),
      ("rem", 3, 1.0, Root_Font_Size),
      ("pt ", 2, 96.0 / 72.0, Pixels),
      ("pc ", 2, 16.0, Pixels),
      ("in ", 2, 96.0, Pixels),
      ("cm ", 2, 96.0 / 2.54, Pixels),
      ("mm ", 2, 96.0 / 25.4, Pixels),
      ("q  ", 1, 96.0 / 101.6, Pixels)];

   --  Which side of the viewport a percentage is of.
   type Axis is (Horizontal, Vertical, Diagonal);

   Default_Font_Size : constant := 16.0;

   procedure Read_Length
     (Text  : String;
      Pos   : in out Positive;
      L     : out Measure_Value;
      Found : out Boolean)
     with Pre  => Is_Text (Text) and then Scan.Is_Place (Text, Pos),
          Post => (if Found then Pos > Pos'Old and then Pos <= Text'Last + 1
                   else Pos = Pos'Old);

   procedure Read_Length
     (Text  : String;
      Pos   : in out Positive;
      L     : out Measure_Value;
      Found : out Boolean)
   is
      V        : Coordinate;
      Has_Unit : Boolean;
   begin
      Scan.Number (Text, Pos, V, Found);
      L := (V, Pixels);
      if not Found then
         return;
      end if;
      Scan.Skip (Text, Pos, '%', Has_Unit);
      if Has_Unit then
         L.Unit := Percent;
         return;
      end if;
      for U of Units loop
         pragma Loop_Invariant (Pos > Pos'Loop_Entry - 1 and then Pos <= Text'Last + 1);
         Scan.Skip_Word (Text, Pos, U.Name (1 .. U.Last), Has_Unit);
         if Has_Unit then
            L := (Bounded (V * U.Factor), U.Unit);
            return;
         end if;
      end loop;
   end Read_Length;

   --  Text's length, Default when it is not one, or is negative and may
   --  not be.
   function Length_Of
     (Text          : String;
      Default       : Measure_Value := Zero;
      Positive_Only : Boolean := False) return Measure_Value
     with Pre => Is_Text (Text);

   function Length_Of
     (Text          : String;
      Default       : Measure_Value := Zero;
      Positive_Only : Boolean := False) return Measure_Value
   is
      Pos   : Positive := Text'First;
      L     : Measure_Value;
      Found : Boolean;
   begin
      Read_Length (Text, Pos, L, Found);
      return (if Found and then Pos > Text'Last
                and then (L.Value >= 0.0 or else not Positive_Only)
              then L else Default);
   end Length_Of;

   --  The font size in force on N, C.Open (From)'s element or, with From 0,
   --  one of the tree.
   function Font_Pixels
     (Doc : Document; C : Context; N : Node; From : Level) return Coordinate
   is
      E     : Node := N;
      Above : Level := From;
      L     : Measure_Value;
      Scale : Coordinate := 1.0;
   begin
      for Step in 0 .. Doc.Nodes.Count + Max_Level loop
         exit when E = No_Node;
         L := Length_Of (Own (Doc, E, A_Font_Size), Unset, True);
         if L.Value >= 0.0 then
            case L.Unit is
               when Pixels         => return Bounded (Scale * L.Value);
               when Percent        => Scale := Bounded (Scale * (L.Value / 100.0));
               when Font_Size      => Scale := Bounded (Scale * L.Value);
               when Root_Font_Size => Scale := Bounded (Scale * L.Value);
            end case;
         end if;
         if L.Unit = Root_Font_Size then
            exit when E = Doc.Root;
            E := Doc.Root;
            Above := 0;
         else
            Go_Up (Doc, C, E, Above);
         end if;
      end loop;
      return Bounded (Scale * Default_Font_Size);
   end Font_Pixels;

   function Resolve
     (Doc : Document; C : Context; L : Measure_Value; Of_Axis : Axis)
      return Coordinate
     with Pre => C.Top > 0;

   function Resolve
     (Doc : Document; C : Context; L : Measure_Value; Of_Axis : Axis)
      return Coordinate
   is
      W : constant VG.Length := Now (C).View_W;
      H : constant VG.Length := Now (C).View_H;
   begin
      case L.Unit is
         when Pixels =>
            return L.Value;
         when Percent =>
            return Bounded
              (L.Value / 100.0
               * (case Of_Axis is
                     when Horizontal => W,
                     when Vertical   => H,
                     when Diagonal   =>
                       Bounded (Ada.Numerics.Elementary_Functions.Sqrt
                                  ((W * W + H * H) / 2.0))));
         when Font_Size =>
            return Bounded (L.Value * Font_Pixels (Doc, C, Now (C).Element, C.Top));
         when Root_Font_Size =>
            return Bounded (L.Value * Font_Pixels (Doc, C, Doc.Root, 0));
      end case;
   end Resolve;

   --  The element's own Id, a geometry property, in user units.
   function Measure
     (Doc           : Document;
      C             : Context;
      Id            : Known_Attribute;
      Of_Axis       : Axis;
      Default       : Measure_Value := Zero;
      Positive_Only : Boolean := False) return Coordinate is
     (Resolve (Doc, C,
               Length_Of (Own (Doc, Now (C).Element, Id), Default, Positive_Only),
               Of_Axis))
     with Pre => C.Top > 0;

   ------------
   -- Colors --
   ------------

   --  What currentColor is on N, C.Open (Level)'s element or, with Level 0,
   --  one of the tree.
   function Current_Color
     (Doc : Document; C : Context; N : Node; From : Level) return VG.Color
   is
      E     : Node := N;
      Above : Level := From;
      Value : VG.Color;
      Valid : Boolean;
   begin
      --  A color of currentColor is its parent's.
      for Step in 0 .. Doc.Nodes.Count + Max_Level loop
         exit when E = No_Node;
         if Value_Of (Doc, E, A_Color) /= No_Span then
            Colors.Parse (Own (Doc, E, A_Color), Value, Valid);
            if Valid then
               return Value;
            end if;
         end if;
         Go_Up (Doc, C, E, Above);
      end loop;
      return C.Current;
   end Current_Color;

   procedure Read_Color
     (Doc   : Document;
      C     : Context;
      N     : Node;
      From  : Level;
      Text  : String;
      Value : out VG.Color;
      Valid : out Boolean)
     with Pre => Is_Text (Text);

   procedure Read_Color
     (Doc   : Document;
      C     : Context;
      N     : Node;
      From  : Level;
      Text  : String;
      Value : out VG.Color;
      Valid : out Boolean) is
   begin
      if Scan.Is_Word (Text, "currentcolor") then
         Value := Current_Color (Doc, C, N, From);
         Valid := True;
      else
         Colors.Parse (Text, Value, Valid);
      end if;
   end Read_Color;

   ----------------
   -- References --
   ----------------

   --  `url(#id)` at the start of Text: the element, and Pos past it; Pos
   --  Text'First for anything else.
   procedure Find_Reference
     (Doc : Document; Text : String; Pos : out Positive; Result : out Node)
     with Pre  => Is_Text (Text),
          Post => Pos >= Text'First and then (Pos = Text'First or else Pos <= Text'Last + 1);

   procedure Find_Reference
     (Doc : Document; Text : String; Pos : out Positive; Result : out Node)
   is
      function Is_Around (Ch : Character) return Boolean is
        (Scan.Is_Space (Ch) or else Ch in '"' | ''');

      I           : Positive := Text'First;
      First, Last : Natural;
      Found       : Boolean;
   begin
      Pos := Text'First;
      Result := No_Node;
      Scan.Skip_Word (Text, I, "url", Found);
      if Found then
         Scan.Skip (Text, I, '(', Found);
      end if;
      if not Found then
         return;
      end if;
      First := I;
      while I <= Text'Last and then Text (I) /= ')' loop
         pragma Loop_Invariant (I in First .. Text'Last);
         pragma Loop_Variant (Increases => I);
         I := I + 1;
      end loop;
      if I > Text'Last then
         return;
      end if;
      Last := I - 1;
      Pos := I + 1;
      Scan.Skip_Spaces (Text, Pos);
      while First <= Last and then Is_Around (Text (First)) loop
         pragma Loop_Invariant (First in First'Loop_Entry .. Last);
         pragma Loop_Variant (Increases => First);
         First := First + 1;
      end loop;
      while Last > First and then Is_Around (Text (Last)) loop
         pragma Loop_Invariant (Last in First .. Last'Loop_Entry);
         pragma Loop_Variant (Decreases => Last);
         Last := Last - 1;
      end loop;
      if First < Last and then Text (First) = '#' then
         Result := Find (Doc, Text (First + 1 .. Last));
      end if;
   end Find_Reference;

   function Href_Of (Doc : Document; N : Node) return Span is
     (if Value_Of (Doc, N, A_Href) /= No_Span then Value_Of (Doc, N, A_Href)
      else Value_Of (Doc, N, A_XLink_Href));

   --  The element N's href names, in this document.
   function Linked (Doc : Document; N : Node) return Node is
      Href : constant String := Slice (Doc, Href_Of (Doc, N));
   begin
      return (if Href'Length > 1 and then Href (Href'First) = '#'
              then Find (Doc, Href (Href'First + 1 .. Href'Last)) else No_Node);
   end Linked;

   --  N is being drawn already.
   function Is_Open (C : Context; N : Node) return Boolean is
     (for some I in 1 .. C.Top => C.Open (I).Element = N);

   ---------------
   -- Gradients --
   ---------------

   function Is_Gradient (Doc : Document; G : Node) return Boolean is
     (Kind (Doc, G) in Linear_Gradient | Radial_Gradient);

   --  Id from N or the nearest gradient it links to that has it, one of its
   --  own kind for what only that kind has.
   function Gradient_Value
     (Doc : Document; N : Node; Id : Known_Attribute; Same_Kind : Boolean := True)
      return String
     with Post => Is_Text (Gradient_Value'Result);

   function Gradient_Value
     (Doc : Document; N : Node; Id : Known_Attribute; Same_Kind : Boolean := True)
      return String
   is
      G : Node := N;
   begin
      for I in 1 .. Max_Gradient_Links loop
         exit when not Is_Gradient (Doc, G);
         if (not Same_Kind or else Kind (Doc, G) = Kind (Doc, N))
           and then Value_Of (Doc, G, Id) /= No_Span
         then
            return Own (Doc, G, Id);
         end if;
         --  An empty list of transforms is one.
         exit when Id = A_Gradient_Transform
           and then Is_Set (Doc, G, A_Gradient_Transform);
         G := Linked (Doc, G);
      end loop;
      return "";
   end Gradient_Value;

   function Next_Stop (Doc : Document; From : Node) return Node is
      E : Node := From;
   begin
      for I in 1 .. Doc.Nodes.Count loop
         exit when E = No_Node or else Kind (Doc, E) = Stop;
         E := Next_Sibling (Doc, E);
      end loop;
      return (if Kind (Doc, E) = Stop then E else No_Node);
   end Next_Stop;

   function First_Stop (Doc : Document; N : Node) return Node is
      G : Node := N;
      E : Node;
   begin
      for I in 1 .. Max_Gradient_Links loop
         exit when not Is_Gradient (Doc, G);
         E := Next_Stop (Doc, First_Child (Doc, G));
         if E /= No_Node then
            return E;
         end if;
         G := Linked (Doc, G);
      end loop;
      return No_Node;
   end First_Stop;

   --  The work of finding N's stops: the children of those it links to.
   procedure Count_Stops (Doc : Document; C : in out Context; N : Node)
     with Post => C.Top = C.Top'Old and then C.Open = C.Open'Old;

   procedure Count_Stops (Doc : Document; C : in out Context; N : Node) is
      G     : Node := N;
      E     : Node;
      Found : Natural := 0;
   begin
      for I in 1 .. Max_Gradient_Links loop
         exit when not Is_Gradient (Doc, G);
         E := First_Child (Doc, G);
         for Step in 1 .. Doc.Nodes.Count loop
            pragma Loop_Invariant (Found <= Max_Work + 1);
            exit when E = No_Node or else Found > Max_Work;
            Found := Found + 1;
            E := Next_Sibling (Doc, E);
         end loop;
         pragma Loop_Invariant (Found <= Max_Work + 1);
         G := Linked (Doc, G);
      end loop;
      Count (C, Found / 8);
   end Count_Stops;

   --  Gradient N is placed by the bounds of the shape.
   function Is_Box (Doc : Document; N : Node) return Boolean is
     (not Scan.Is_Word (Gradient_Value (Doc, N, A_Gradient_Units, False),
                        "userspaceonuse"));

   --  Gradient N, which has stops, for the shape at hand.
   function Gradient_Paint (Doc : Document; C : Context; N : Node) return VG.Paint
     with Pre => C.Top > 0;

   function Gradient_Paint (Doc : Document; C : Context; N : Node) return VG.Paint is
      Box    : constant Boolean := Is_Box (Doc, N);
      Method : constant String := Gradient_Value (Doc, N, A_Spread_Method, False);
      Spread : constant Spread_Method :=
        (if Scan.Is_Word (Method, "reflect") then Reflect
         elsif Scan.Is_Word (Method, "repeat") then Repeat else Pad);

      function Position
        (Id : Known_Attribute; Of_Axis : Axis; Default : Measure_Value)
         return Coordinate
        with Pre => C.Top > 0;

      function Position
        (Id : Known_Attribute; Of_Axis : Axis; Default : Measure_Value)
         return Coordinate
      is
         L : constant Measure_Value :=
           Length_Of (Gradient_Value (Doc, N, Id), Default, Id = A_R);
      begin
         return (if Box and then L.Unit = Percent then L.Value / 100.0
                 else Resolve (Doc, C, L, Of_Axis));
      end Position;

      Stops  : Gradient_Stops (1 .. Stop_Number'Last);
      Count  : Stop_Number := 0;
      E      : Node := First_Stop (Doc, N);
      Bounds : Rect;
      M      : Matrix;
      Valid  : Boolean;
      Color  : VG.Color;
      Radius : VG.Length;
      Centre : Point;
   begin
      while E /= No_Node and then Count < Stops'Last loop
         pragma Loop_Variant (Increases => Count);
         Read_Color (Doc, C, E, 0, Own (Doc, E, A_Stop_Color), Color, Valid);
         if not Valid then
            Color := (others => <>);
         end if;
         Color.A := Color.A * Unit_Number (Own (Doc, E, A_Stop_Opacity));
         Count := Count + 1;
         Stops (Count) :=
           (Unit_Number (Own (Doc, E, A_Offset), Default => 0.0), Color);
         E := Next_Stop (Doc, Next_Sibling (Doc, E));
      end loop;

      Scan.Transform (Gradient_Value (Doc, N, A_Gradient_Transform, False), M, Valid);
      if not Valid then
         M := Identity;
      end if;
      if Box then
         Bounds := Paths.Extents (C.Path);
         M := Multiply (M, (Bounds.W, 0.0, 0.0, Bounds.H, Bounds.X, Bounds.Y));
      end if;

      if Kind (Doc, N) = Linear_Gradient then
         return (Kind => Linear_Gradient, Stop_Count => Count, Spread => Spread,
                 Gradient_To_User => M, Stops => Stops (1 .. Count),
                 P1 => (Position (A_X1, Horizontal, Zero),
                        Position (A_Y1, Vertical, Zero)),
                 P2 => (Position (A_X2, Horizontal, Whole),
                        Position (A_Y2, Vertical, Zero)),
                 Radius => 0.0);
      end if;
      Radius := Coordinate'Max (0.0, Position (A_R, Diagonal, Half));
      if Radius = 0.0 and then Count > 0 then
         return (Kind => Solid, Stop_Count => 0, Color => Stops (Count).Color);
      end if;
      Centre := (Position (A_CX, Horizontal, Half), Position (A_CY, Vertical, Half));
      return (Kind => Radial_Gradient, Stop_Count => Count, Spread => Spread,
              Gradient_To_User => M, Stops => Stops (1 .. Count),
              P1 => ((if Gradient_Value (Doc, N, A_FX) = "" then Centre.X
                      else Position (A_FX, Horizontal, Half)),
                     (if Gradient_Value (Doc, N, A_FY) = "" then Centre.Y
                      else Position (A_FY, Vertical, Half))),
              P2 => Centre,
              Radius => Radius);
   end Gradient_Paint;

   -----------
   -- Paint --
   -----------

   type Paint_Source is (Nothing, Plain, Server);

   --  The element's paint Text (SVG 2 13.2): Color for Plain, the gradient N
   --  for Server; Plain black, with Default, when Text is not a paint.
   procedure Find_Paint
     (Doc     : Document;
      C       : in out Context;
      Text    : String;
      Default : Boolean;
      Source  : out Paint_Source;
      Color   : out VG.Color;
      N       : out Node)
     with Pre  => C.Top > 0 and then Is_Text (Text),
          Post => C.Top = C.Top'Old;

   procedure Find_Paint
     (Doc     : Document;
      C       : in out Context;
      Text    : String;
      Default : Boolean;
      Source  : out Paint_Source;
      Color   : out VG.Color;
      N       : out Node)
   is
      S      : constant State := Now (C);
      Pos    : Positive;
      Valid  : Boolean;
      Is_Var : Boolean;
      Bounds : Rect;
   begin
      Source := Nothing;
      Color := (others => <>);
      N := No_Node;
      if Scan.Is_Word (Text, "none") then
         return;
      end if;

      Find_Reference (Doc, Text, Pos, N);
      if Pos > Text'First then
         if Is_Gradient (Doc, N) then
            Count_Stops (Doc, C, N);
            if First_Stop (Doc, N) = No_Node then
               return;
            end if;
            Bounds := Paths.Extents (C.Path);
            if not Is_Box (Doc, N) or else (Bounds.W > 0.0 and then Bounds.H > 0.0) then
               Source := Server;
               return;
            end if;
         end if;
         Read_Color (Doc, C, S.Element, C.Top, Text (Pos .. Text'Last), Color, Valid);
         Source := (if Valid then Plain else Nothing);
         return;
      end if;

      --  No variable has a value here: its fallback.
      Scan.Skip_Word (Text, Pos, "var", Is_Var);
      if Is_Var then
         while Pos <= Text'Last and then Text (Pos) /= ',' loop
            pragma Loop_Invariant (Pos in Text'First .. Text'Last);
            pragma Loop_Variant (Increases => Pos);
            Pos := Pos + 1;
         end loop;
         if Pos < Text'Last and then Text (Text'Last) = ')' then
            Read_Color (Doc, C, S.Element, C.Top, Text (Pos + 1 .. Text'Last - 1),
                        Color, Valid);
         else
            Valid := False;
         end if;
      else
         Read_Color (Doc, C, S.Element, C.Top, Text, Color, Valid);
      end if;
      if Valid then
         Source := Plain;
      elsif Default then
         Color := (others => <>);
         Source := Plain;
      end if;
   end Find_Paint;

   ------------
   -- Shapes --
   ------------

   function Rule_Of (Text : String) return Fill_Rule is
     (if Scan.Is_Word (Text, "evenodd") then Even_Odd else Non_Zero);

   function Opacity_Of (Doc : Document; C : Context) return Unit is
     (if Now (C).Mode = Painting
      then Unit_Number (Own (Doc, Now (C).Element, A_Opacity)) else 1.0)
     with Pre => C.Top > 0;

   function Is_Hidden (Doc : Document; C : Context) return Boolean is
     (Property (Doc, C, A_Visibility) = "hidden"
      or else Property (Doc, C, A_Visibility) = "collapse")
     with Pre => C.Top > 0;

   function Style_Of (Doc : Document; C : Context) return Stroke_Style
     with Pre => C.Top > 0;

   function Style_Of (Doc : Document; C : Context) return Stroke_Style is
      Text   : constant String := Property (Doc, C, A_Stroke_Dash_Array);
      Limit  : constant String := Property (Doc, C, A_Stroke_Miter_Limit);
      Cap    : constant String := Property (Doc, C, A_Stroke_Line_Cap);
      Join   : constant String := Property (Doc, C, A_Stroke_Line_Join);
      Dashes : Dash_Array (1 .. Dash_Number'Last) := [others => 0.0];
      Count  : Dash_Number := 0;
      Pos    : Positive := Text'First;
      L      : Measure_Value;
      Miter  : Coordinate;
      Found  : Boolean;
   begin
      --  None when one is not a length, or negative.
      while Pos <= Text'Last and then Count < Dashes'Last loop
         pragma Loop_Invariant (Pos in Text'First .. Text'Last);
         pragma Loop_Variant (Increases => Count);
         Read_Length (Text, Pos, L, Found);
         if not Found or else L.Value < 0.0 then
            Count := 0;
            exit;
         end if;
         Count := Count + 1;
         Dashes (Count) := Coordinate'Max (0.0, Resolve (Doc, C, L, Diagonal));
         Scan.Skip_Separator (Text, Pos);
      end loop;

      Pos := Limit'First;
      Scan.Number (Limit, Pos, Miter, Found);
      return
        (Dash_Count  => Count,
         Width       => Coordinate'Max
           (0.0,
            Resolve (Doc, C,
                     Length_Of (Property (Doc, C, A_Stroke_Width), (1.0, Pixels),
                                Positive_Only => True),
                     Diagonal)),
         Cap         => (if Scan.Is_Word (Cap, "round") then Round
                         elsif Scan.Is_Word (Cap, "square") then Square else Butt),
         Join        => (if Scan.Is_Word (Join, "round") then Round
                         elsif Scan.Is_Word (Join, "bevel") then Bevel else VG.Miter),
         Miter_Limit => (if Found and then Miter >= 1.0 then Miter else 4.0),
         Dash_Offset =>
           Resolve (Doc, C, Length_Of (Property (Doc, C, A_Stroke_Dash_Offset)),
                    Diagonal),
         Dashes      => Dashes (1 .. Count));
   end Style_Of;

   --  C.Path filled, or stroked, as the element's properties have it.
   procedure Paint_Path
     (Doc      : Document;
      C        : in out Context;
      On       : in out Target.Canvas;
      Stroking : Boolean;
      Opacity  : Unit)
     with Pre => C.Top > 0, Post => C.Top = C.Top'Old;

   procedure Paint_Path
     (Doc      : Document;
      C        : in out Context;
      On       : in out Target.Canvas;
      Stroking : Boolean;
      Opacity  : Unit)
   is
      procedure Apply (Paint : VG.Paint) with Pre => C.Top > 0;

      procedure Apply (Paint : VG.Paint) is
      begin
         if not Stroking then
            Target.Fill
              (On, C.Path, Now (C).M, Rule_Of (Property (Doc, C, A_Fill_Rule)), Paint,
               Unit_Number (Property (Doc, C, A_Fill_Opacity)) * Opacity);
            return;
         end if;
         declare
            Style : constant Stroke_Style := Style_Of (Doc, C);
         begin
            if Style.Width > 0.0 then
               Target.Stroke
                 (On, C.Path, Now (C).M, Style, Paint,
                  Unit_Number (Property (Doc, C, A_Stroke_Opacity)) * Opacity);
            end if;
         end;
      end Apply;

      Source : Paint_Source;
      Color  : VG.Color;
      N      : Node;
   begin
      Find_Paint (Doc, C, Property (Doc, C, (if Stroking then A_Stroke else A_Fill)),
                  not Stroking, Source, Color, N);
      case Source is
         when Nothing => null;
         when Plain   => Apply ((Kind => Solid, Stop_Count => 0, Color => Color));
         when Server  => Apply (Gradient_Paint (Doc, C, N));
      end case;
   end Paint_Path;

   --  C.Path, the shape the element is.
   procedure Draw_Path
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
     with Pre => C.Top > 0, Post => C.Top = C.Top'Old;

   procedure Draw_Path
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
   is
      S       : constant State := Now (C);
      Opacity : constant Unit := Opacity_Of (Doc, C);
      Stroke  : constant String := Property (Doc, C, A_Stroke);
      Layered : constant Boolean :=
        Opacity < 1.0 and then Stroke /= "" and then Stroke /= "none";
      Own_Opacity : constant Unit := (if Layered then 1.0 else Opacity);
   begin
      if Paths.Is_Empty (C.Path) then
         return;
      end if;
      case S.Mode is
         when Measuring =>
            C.Bounds := Union (C.Bounds, Paths.Extents (C.Path, S.M));
         when Clipping =>
            Target.Add_Clip
              (On, C.Path, S.M, Rule_Of (Property (Doc, C, A_Clip_Rule)));
         when Painting =>
            if Opacity > 0.0 then
               if Layered then
                  Target.Push_Layer (On, Opacity);
               end if;
               Paint_Path (Doc, C, On, False, Own_Opacity);
               Paint_Path (Doc, C, On, True, Own_Opacity);
               if Layered then
                  Target.Pop_Layer (On);
               end if;
            end if;
      end case;
   end Draw_Path;

   procedure Read_Points (P : in out Paths.Path; Text : String; Closed : Boolean)
     with Pre => Is_Text (Text);

   procedure Read_Points (P : in out Paths.Path; Text : String; Closed : Boolean) is
      Pos   : Positive := Text'First;
      X, Y  : Coordinate;
      Found : Boolean;
   begin
      while Pos <= Text'Last loop
         pragma Loop_Invariant (Pos in Text'First .. Text'Last);
         pragma Loop_Variant (Increases => Pos);
         Scan.Number (Text, Pos, X, Found);
         exit when not Found;
         Scan.Skip_Separator (Text, Pos);
         Scan.Number (Text, Pos, Y, Found);
         exit when not Found;
         Scan.Skip_Separator (Text, Pos);
         if Paths.Is_Empty (P) then
            Paths.Move_To (P, X, Y);
         else
            Paths.Line_To (P, X, Y);
         end if;
      end loop;
      if Closed then
         Paths.Close (P);
      end if;
   end Read_Points;

   procedure Draw_Shape
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
     with Pre => C.Top > 0, Post => C.Top = C.Top'Old;

   procedure Draw_Shape
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
   is
      function X_Of (Id : Known_Attribute) return Coordinate is
        (Measure (Doc, C, Id, Horizontal))
        with Pre => C.Top > 0;
      function Y_Of (Id : Known_Attribute) return Coordinate is
        (Measure (Doc, C, Id, Vertical))
        with Pre => C.Top > 0;

      Element : constant Node := Now (C).Element;
      --  A radius left out is the other one.
      RX, RY  : Coordinate;
      From    : Point;
      R       : Rect;
      Complete : Boolean;
   begin
      if Now (C).Mode /= Measuring and then Is_Hidden (Doc, C) then
         return;
      end if;
      Paths.Reset (C.Path);
      case Kind (Doc, Element) is
         when Rectangle | Ellipse =>
            RX := Measure (Doc, C, A_RX, Horizontal, Unset, True);
            RY := Measure (Doc, C, A_RY, Vertical, Unset, True);
            RX := (if RX < 0.0 then Coordinate'Max (RY, 0.0) else RX);
            RY := (if RY < 0.0 then RX else RY);
            if Kind (Doc, Element) = Ellipse then
               if RX > 0.0 and then RY > 0.0 then
                  From := (X_Of (A_CX), Y_Of (A_CY));
                  Paths.Add_Ellipse (C.Path, From.X, From.Y, RX, RY);
               end if;
            else
               R := (X_Of (A_X), Y_Of (A_Y), X_Of (A_Width), Y_Of (A_Height));
               if R.W > 0.0 and then R.H > 0.0 then
                  Paths.Add_Round_Rect (C.Path, R, RX, RY);
               end if;
            end if;
         when Circle =>
            RX := Measure (Doc, C, A_R, Diagonal);
            if RX > 0.0 then
               From := (X_Of (A_CX), Y_Of (A_CY));
               Paths.Add_Ellipse (C.Path, From.X, From.Y, RX, RX);
            end if;
         when Line =>
            From := (X_Of (A_X1), Y_Of (A_Y1));
            Paths.Move_To (C.Path, From.X, From.Y);
            From := (X_Of (A_X2), Y_Of (A_Y2));
            Paths.Line_To (C.Path, From.X, From.Y);
         when Polyline | Polygon =>
            declare
               Text : constant String := Own (Doc, Element, A_Points);
            begin
               Count (C, Text'Length / 64);
               Read_Points (C.Path, Text, Closed => Kind (Doc, Element) = Polygon);
            end;
         when others =>
            declare
               Text : constant String := Own (Doc, Element, A_D);
            begin
               Count (C, Text'Length / 64);
               --  Up to an error, a path draws.
               pragma Warnings (Off, "*""Complete"" is set*");
               Paths.Parse (C.Path, Text, Complete);
            end;
      end case;
      Draw_Path (Doc, C, On);
   end Draw_Shape;

   ---------------
   -- Viewports --
   ---------------

   --  The smallest side of a viewBox that is used.
   Least_Side : constant := 1.0E-30;

   --  A box to be placed: a viewBox that can be used, a picture.
   function Has_Area (Box : Rect) return Boolean is
     (Box.W >= Least_Side and then Box.H >= Least_Side);

   function Ratio (N, D : Coordinate) return Coordinate is
     (Bounded (Long_Float (N) * (1.0 / Long_Float (D))))
     with Pre => D >= Least_Side;

   --  Without an area when there is none that can be used.
   function View_Box (Doc : Document; N : Node) return Rect is
      Text  : constant String := Own (Doc, N, A_View_Box);
      Pos   : Positive := Text'First;
      V     : array (1 .. 4) of Coordinate := [others => 0.0];
      Found : Boolean;
   begin
      for I in V'Range loop
         pragma Loop_Invariant (Pos >= Text'First);
         Scan.Number (Text, Pos, V (I), Found);
         if not Found then
            return Invalid_Rect;
         end if;
         Scan.Skip_Separator (Text, Pos);
      end loop;
      return (if Pos > Text'Last then (V (1), V (2), V (3), V (4)) else Invalid_Rect);
   end View_Box;

   type Alignment is record
      Name : String (1 .. 8);
      --  The part of what is left over that goes before the box.
      X, Y : Unit;
   end record;

   Alignments : constant array (1 .. 9) of Alignment :=
     [("xminymin", 0.0, 0.0), ("xmidymin", 0.5, 0.0), ("xmaxymin", 1.0, 0.0),
      ("xminymid", 0.0, 0.5), ("xmidymid", 0.5, 0.5), ("xmaxymid", 1.0, 0.5),
      ("xminymax", 0.0, 1.0), ("xmidymax", 0.5, 1.0), ("xmaxymax", 1.0, 1.0)];

   --  Box placed in 0, 0, W, H as preserveAspectRatio, Text, has it (SVG 2
   --  8.6). Sliced: it may reach outside.
   function Placement (Text : String; Box : Rect; W, H : Coordinate) return Matrix
     with Pre => Is_Text (Text) and then Has_Area (Box);

   function Placement (Text : String; Box : Rect; W, H : Coordinate) return Matrix is
      SX    : constant Coordinate := Ratio (W, Box.W);
      SY    : constant Coordinate := Ratio (H, Box.H);
      Pos   : Positive := Text'First;
      X, Y  : Unit := 0.5;
      S     : Coordinate;
      Found : Boolean;

      --  Where the box starts: Size of it, scaled, in Room.
      function Start (Room, From, Size : Coordinate; Part : Unit) return Coordinate is
        (Bounded (Bounded (Room - Bounded (Size * S)) * Part - Bounded (From * S)));
   begin
      Scan.Skip_Word (Text, Pos, "none", Found);
      if Found then
         return (SX, 0.0, 0.0, SY, Bounded (-Box.X * SX), Bounded (-Box.Y * SY));
      end if;
      for A of Alignments loop
         pragma Loop_Invariant (Pos = Text'First);
         Scan.Skip_Word (Text, Pos, A.Name, Found);
         if Found then
            X := A.X;
            Y := A.Y;
            exit;
         end if;
      end loop;
      Scan.Skip_Spaces (Text, Pos);
      S := (if Scan.Is_Word (Text (Pos .. Text'Last), "slice")
            then Coordinate'Max (SX, SY) else Coordinate'Min (SX, SY));
      return (S, 0.0, 0.0, S, Start (W, Box.X, Box.W, X), Start (H, Box.Y, Box.H, Y));
   end Placement;

   ------------
   -- Images --
   ------------

   type String_Access is access String;
   procedure Free is new Ada.Unchecked_Deallocation (String, String_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Picture, Picture_Access);

   --  Text is base64: its bytes, but for white space, up to the first other
   --  character, are Bytes (1 .. Last).
   procedure Decode_Base64 (Text : String; Bytes : out String_Access; Last : out Natural)
     with Pre  => Is_Text (Text) and then Text'Last <= Text_Buffers.Size'Last,
          Post => Bytes /= null and then Bytes'First = 1 and then Last <= Bytes'Last;

   procedure Decode_Base64 (Text : String; Bytes : out String_Access; Last : out Natural)
   is
      Bits  : Word := 0;
      Held  : Natural range 0 .. 7 := 0;
      Value : Word;
   begin
      Bytes := new String'(1 .. Text'Length => ' ');
      Last := 0;
      for I in Text'Range loop
         pragma Loop_Invariant (Bytes /= null and then Bytes'First = 1
                                and then Bytes'Last = Text'Length);
         pragma Loop_Invariant (Last <= I - Text'First);
         if not Scan.Is_Space (Text (I)) then
            case Text (I) is
               when 'A' .. 'Z' => Value := Character'Pos (Text (I)) - 65;
               when 'a' .. 'z' => Value := Character'Pos (Text (I)) - 71;
               when '0' .. '9' => Value := Character'Pos (Text (I)) + 4;
               when '+'        => Value := 62;
               when '/'        => Value := 63;
               when others     => exit;
            end case;
            Bits := Interfaces.Shift_Left (Bits, 6) or Value;
            if Held < 2 then
               Held := Held + 6;
            else
               Held := Held - 2;
               Last := Last + 1;
               Bytes (Last) := Character'Val (Interfaces.Shift_Right (Bits, Held) and 255);
            end if;
         end if;
      end loop;
   end Decode_Base64;

   --  Where the data starts in a data: URL of an image, 0 for others.
   function Data_Start (Text : String) return Natural
     with Pre  => Is_Text (Text),
          Post => Data_Start'Result = 0
            or else Data_Start'Result in Text'First .. Text'Last + 1;

   function Data_Start (Text : String) return Natural is
      Marker : constant String := ";base64,";
   begin
      if Text'Length > 11
        and then Text (Text'First .. Text'First + 10) = "data:image/"
      then
         for I in Text'First + 10 .. Text'Last - Marker'Length + 1 loop
            exit when I - Text'First > 64;
            if Text (I .. I + Marker'Length - 1) = Marker then
               return I + Marker'Length;
            end if;
         end loop;
      end if;
      return 0;
   end Data_Start;

   --  Image in R of the element's user space; Path is overwritten.
   procedure Place_Image
     (Doc   : Document;
      C     : in out Context;
      On    : in out Target.Canvas;
      Image : Picture;
      R     : Rect)
     with Pre  => C.Top > 0 and then Image.Width > 0 and then Image.Height > 0,
          Post => C.Top = C.Top'Old;

   procedure Place_Image
     (Doc   : Document;
      C     : in out Context;
      On    : in out Target.Canvas;
      Image : Picture;
      R     : Rect)
   is
      Box   : constant Rect := (0.0, 0.0, Float (Image.Width), Float (Image.Height));
      Place : constant Matrix := Multiply
        (Placement (Own (Doc, Now (C).Element, A_Preserve_Aspect_Ratio), Box, R.W, R.H),
         Translation (R.X, R.Y));
      Shown : constant Rect := Map (Place, Box);
      X     : constant Coordinate := Coordinate'Max (R.X, Shown.X);
      Y     : constant Coordinate := Coordinate'Max (R.Y, Shown.Y);
   begin
      --  The part of it within the viewport.
      Paths.Reset (C.Path);
      Paths.Add_Rect
        (C.Path,
         (X, Y,
          Bounded (Float'Min (R.X + R.W, Shown.X + Shown.W) - X),
          Bounded (Float'Min (R.Y + R.H, Shown.Y + Shown.H) - Y)));
      Target.Fill_Picture
        (On, C.Path, Now (C).M, Image, Place, Opacity_Of (Doc, C));
   end Place_Image;

   procedure Draw_Image
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
     with Pre => C.Top > 0, Post => C.Top = C.Top'Old;

   procedure Draw_Image
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
   is
      S     : constant State := Now (C);
      R     : constant Rect :=
        (Measure (Doc, C, A_X, Horizontal), Measure (Doc, C, A_Y, Vertical),
         Measure (Doc, C, A_Width, Horizontal), Measure (Doc, C, A_Height, Vertical));
      Bytes  : String_Access;
      Last   : Natural;
      Pixels : Natural;
      Image  : Picture_Access;
   begin
      if R.W <= 0.0 or else R.H <= 0.0 or else S.Mode = Clipping
      then
         return;
      elsif S.Mode = Measuring then
         C.Bounds := Union (C.Bounds, Map (S.M, R));
         return;
      elsif Is_Hidden (Doc, C) then
         return;
      end if;

      declare
         Href  : constant String := Slice (Doc, Href_Of (Doc, S.Element));
         First : constant Natural := Data_Start (Href);
      begin
         if First = 0 or else Href'Last > Text_Buffers.Size'Last then
            return;
         end if;
         Count (C, Href'Length / 64);
         Decode_Base64 (Href (First .. Href'Last), Bytes, Last);
      end;
      --  Charged first: one that then fails has cost as much.
      Pixels := Pixel_Count (Bytes (1 .. Last));
      Count (C, 256 + Pixels / 128);
      if Pixels > 0 and then C.Work < Max_Work then
         Decode (Bytes (1 .. Last), Image);
      end if;
      Free (Bytes);
      if Image /= null and then Image.Width > 0 and then Image.Height > 0 then
         Place_Image (Doc, C, On, Image.all, R);
      end if;
      Free (Image);
   end Draw_Image;

   --------------
   -- The walk --
   --------------

   --  These call each other: each element, and what a clip starts from,
   --  takes a level of C.Open, and within a level the order is that of the
   --  second variant.

   procedure Draw_Element
     (Doc : Document; C : in out Context; On : in out Target.Canvas; N : Node)
     with Pre  => C.Top > 0, Post => C.Top = C.Top'Old,
          Subprogram_Variant => (Decreases => Max_Level - C.Top, Decreases => 0);

   procedure Draw_Children
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
     with Pre  => C.Top > 0, Post => C.Top = C.Top'Old,
          Subprogram_Variant => (Decreases => Max_Level - C.Top, Decreases => 1);

   --  The element's children, as one at its opacity.
   procedure Draw_Group
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
     with Pre  => C.Top > 0, Post => C.Top = C.Top'Old,
          Subprogram_Variant => (Decreases => Max_Level - C.Top, Decreases => 2);

   --  An svg or symbol, the state still its parent's space: its viewport
   --  set up and clipped to.
   procedure Draw_Viewport
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
     with Pre  => C.Top > 0, Post => C.Top = C.Top'Old,
          Subprogram_Variant => (Decreases => Max_Level - C.Top, Decreases => 3);

   procedure Draw_Use
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
     with Pre  => C.Top > 0, Post => C.Top = C.Top'Old,
          Subprogram_Variant => (Decreases => Max_Level - C.Top, Decreases => 3);

   --  The element's clip-path put in force; not Pushed without one. One that
   --  names no clipPath, or one that is being drawn, clips nothing.
   procedure Push_Clip
     (Doc    : Document;
      C      : in out Context;
      On     : in out Target.Canvas;
      Pushed : out Boolean)
     with Pre  => C.Top > 0, Post => C.Top = C.Top'Old,
          Subprogram_Variant => (Decreases => Max_Level - C.Top, Decreases => 3);

   procedure Push_Clip
     (Doc    : Document;
      C      : in out Context;
      On     : in out Target.Canvas;
      Pushed : out Boolean)
   is
      S       : constant State := Now (C);
      Text    : constant String := Own (Doc, S.Element, A_Clip_Path);
      Pos     : Positive;
      N       : Node;
      Start   : State := (No_Node, Clipping, S.M, S.View_W, S.View_H);
      Outside : Rect;
      M       : Matrix;
      Valid   : Boolean;
   begin
      Pushed := False;
      if S.Mode = Measuring or else Text = "" or else C.Top = Max_Level then
         return;
      end if;
      pragma Warnings (Off, """Pos"" is set*");
      Find_Reference (Doc, Text, Pos, N);
      if Kind (Doc, N) /= Clip_Path or else Is_Open (C, N) then
         return;
      end if;

      C.Top := C.Top + 1;
      if Scan.Is_Word (Own (Doc, N, A_Clip_Path_Units), "objectboundingbox") then
         Outside := C.Bounds;
         C.Bounds := Invalid_Rect;
         C.Open (C.Top) := (No_Node, Measuring, Identity, S.View_W, S.View_H);
         Draw_Element (Doc, C, On, S.Element);
         --  In the parent's space, where the element's transform is not
         --  applied.
         Scan.Transform (Own (Doc, S.Element, A_Transform), M, Valid);
         if Valid and then Is_Invertible (M) and then Is_Valid (C.Bounds) then
            C.Bounds := Map (Inverse (M), C.Bounds);
         end if;
         Start.M := Multiply
           ((C.Bounds.W, 0.0, 0.0, C.Bounds.H, C.Bounds.X, C.Bounds.Y), S.M);
         C.Bounds := Outside;
         Start.View_W := 1.0;
         Start.View_H := 1.0;
      end if;
      C.Open (C.Top) := Start;
      Target.Begin_Clip (On);
      Draw_Element (Doc, C, On, N);
      Target.End_Clip (On);
      C.Top := C.Top - 1;
      Pushed := True;
   end Push_Clip;

   procedure Draw_Group
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
   is
      Opacity : constant Unit := Opacity_Of (Doc, C);
   begin
      if Opacity >= 1.0 then
         Draw_Children (Doc, C, On);
      elsif Opacity > 0.0 then
         Target.Push_Layer (On, Opacity);
         Draw_Children (Doc, C, On);
         Target.Pop_Layer (On);
      end if;
   end Draw_Group;

   procedure Draw_Viewport
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
   is
      S     : State := Now (C);
      Outer : constant Boolean := S.Element = Doc.Root;
      Box   : constant Rect := View_Box (Doc, S.Element);
      Clips : constant Boolean :=
        not Outer and then S.Mode = Painting
        and then Own (Doc, S.Element, A_Overflow) /= "visible"
        and then Own (Doc, S.Element, A_Overflow) /= "auto";
      R     : Rect;

      --  One of a `use` holds over the element's own.
      function Side (Id : Known_Attribute; Of_Axis : Axis) return Coordinate
        with Pre => C.Top > 0;

      function Side (Id : Known_Attribute; Of_Axis : Axis) return Coordinate is
         By     : constant Node :=
           (if C.Top > 1 then C.Open (C.Top - 1).Element else No_Node);
         By_Use : constant Boolean :=
           Kind (Doc, By) = Use_Element and then Value_Of (Doc, By, Id) /= No_Span;
      begin
         return Resolve
           (Doc, C,
            Length_Of (Own (Doc, (if By_Use then By else S.Element), Id), Whole,
                       Positive_Only => True),
            Of_Axis);
      end Side;
   begin
      if Outer then
         R := (0.0, 0.0, S.View_W, S.View_H);
      else
         R := (Measure (Doc, C, A_X, Horizontal), Measure (Doc, C, A_Y, Vertical),
               Side (A_Width, Horizontal), Side (A_Height, Vertical));
      end if;
      if R.W <= 0.0 or else R.H <= 0.0 then
         return;
      end if;

      if Clips then
         Paths.Reset (C.Path);
         Paths.Add_Rect (C.Path, R);
         Target.Begin_Clip (On);
         Target.Add_Clip (On, C.Path, S.M, Non_Zero);
         Target.End_Clip (On);
      end if;
      S.M := Multiply (Translation (R.X, R.Y), S.M);
      S.View_W := R.W;
      S.View_H := R.H;
      if Has_Area (Box) then
         S.M := Multiply
           (Placement (Own (Doc, S.Element, A_Preserve_Aspect_Ratio), Box, R.W, R.H),
            S.M);
         S.View_W := Box.W;
         S.View_H := Box.H;
      end if;
      C.Open (C.Top) := S;
      Draw_Group (Doc, C, On);
      if Clips then
         Target.Pop_Clip (On);
      end if;
   end Draw_Viewport;

   procedure Draw_Use
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
   is
      S        : constant State := Now (C);
      Instance : constant Node := Linked (Doc, S.Element);
      Opacity  : constant Unit := Opacity_Of (Doc, C);
      M        : Matrix;
   begin
      if Instance = No_Node or else Is_Open (C, Instance) or else Opacity = 0.0 then
         return;
      end if;
      M := Multiply
        (Translation (Measure (Doc, C, A_X, Horizontal), Measure (Doc, C, A_Y, Vertical)),
         S.M);
      C.Open (C.Top).M := M;
      if Opacity < 1.0 then
         Target.Push_Layer (On, Opacity);
      end if;
      Draw_Element (Doc, C, On, Instance);
      if Opacity < 1.0 then
         Target.Pop_Layer (On);
      end if;
   end Draw_Use;

   procedure Draw_Children
     (Doc : Document; C : in out Context; On : in out Target.Canvas)
   is
      E : Node := First_Child (Doc, Now (C).Element);
   begin
      for Step in 1 .. Doc.Nodes.Count loop
         pragma Loop_Invariant (C.Top = C.Top'Loop_Entry);
         exit when E = No_Node or else C.Work = Max_Work;
         --  A symbol draws only through a `use`.
         if Kind (Doc, E) = Symbol then
            Count (C, 1);
         else
            Draw_Element (Doc, C, On, E);
         end if;
         E := Next_Sibling (Doc, E);
      end loop;
   end Draw_Children;

   procedure Draw_Element
     (Doc : Document; C : in out Context; On : in out Target.Canvas; N : Node)
   is
      Element   : constant Node_Kind := Kind (Doc, N);
      S         : State := Now (C);
      Transform : Matrix;
      Valid     : Boolean;
      Clipped   : Boolean;
   begin
      Count (C, 1 + C.Top / 8);
      if Element in Text_Node | Other | Definitions | Stop
                  | Linear_Gradient | Radial_Gradient
        or else (S.Mode = Clipping
                 and then Element in Anchor | Group | SVG | Symbol | Image)
        or else C.Work = Max_Work or else C.Top = Max_Level
      then
         return;
      elsif Element = Clip_Path then
         --  Drawn only as the clip Push_Clip starts.
         if S.Mode /= Clipping or else S.Element /= No_Node then
            return;
         end if;
      elsif Scan.Is_Word (Own (Doc, N, A_Display), "none") then
         return;
      end if;

      S.Element := N;
      if N /= Doc.Root then
         Scan.Transform (Own (Doc, N, A_Transform), Transform, Valid);
         if Valid then
            S.M := Multiply (Transform, S.M);
         end if;
      end if;
      C.Top := C.Top + 1;
      C.Open (C.Top) := S;

      Push_Clip (Doc, C, On, Clipped);
      case Element is
         when SVG | Symbol                => Draw_Viewport (Doc, C, On);
         when Use_Element                 => Draw_Use (Doc, C, On);
         when Anchor | Group | Clip_Path  => Draw_Group (Doc, C, On);
         when Image                       => Draw_Image (Doc, C, On);
         when others                      => Draw_Shape (Doc, C, On);
      end case;
      if Clipped then
         Target.Pop_Clip (On);
      end if;
      C.Top := C.Top - 1;
   end Draw_Element;

   ------------
   -- Public --
   ------------

   procedure Get_Size (Doc : Document; Width, Height : out VG.Length) is
      C   : Context;
      Box : constant Rect := View_Box (Doc, Doc.Root);

      --  Negative for a percentage, which has nothing to be of: as when left
      --  out.
      function Side (Id : Known_Attribute) return Coordinate
        with Pre => C.Top > 0;

      function Side (Id : Known_Attribute) return Coordinate is
         L : constant Measure_Value :=
           Length_Of (Own (Doc, Doc.Root, Id), Whole, Positive_Only => True);
      begin
         return (if L.Unit = Percent then -1.0 else Resolve (Doc, C, L, Diagonal));
      end Side;

      W, H : Coordinate;
   begin
      if Doc.Root = No_Node then
         Width := 0.0;
         Height := 0.0;
         return;
      end if;
      C.Top := 1;
      C.Open (1).Element := Doc.Root;
      W := Side (A_Width);
      H := Side (A_Height);
      if Has_Area (Box) then
         if W < 0.0 and then H < 0.0 then
            W := Box.W;
            H := Box.H;
         elsif W < 0.0 then
            W := Bounded (H * Ratio (Box.W, Box.H));
         elsif H < 0.0 then
            H := Bounded (W * Ratio (Box.H, Box.W));
         end if;
      end if;
      Width := (if W < 0.0 then 300.0 else W);
      Height := (if H < 0.0 then 150.0 else H);
   end Get_Size;

   procedure Draw
     (Doc           : in out Document;
      On            : in out Target.Canvas;
      To_Device     : Matrix;
      Current       : VG.Color := (others => <>);
      From          : Node := No_Node;
      Width, Height : VG.Length := 0.0)
   is
      C    : Context;
      M    : Matrix := To_Device;
      W, H : VG.Length;
   begin
      if Doc.Root = No_Node then
         return;
      end if;
      Prepare (Doc);
      Get_Size (Doc, W, H);
      if Width > 0.0 and then Height > 0.0 then
         if Has_Area (View_Box (Doc, Doc.Root)) then
            W := Width;
            H := Height;
         elsif W >= Least_Side and then H >= Least_Side then
            M := Multiply (Scaling (Ratio (Width, W), Ratio (Height, H)), M);
         end if;
      end if;
      C.Current := Current;
      C.Top := 1;
      C.Open (1) := (No_Node, Painting, M, W, H);
      Draw_Element (Doc, C, On, (if From = No_Node then Doc.Root else From));
      Paths.Free (C.Path);
   end Draw;

end Adi.SVG_DOM.Drawing;
