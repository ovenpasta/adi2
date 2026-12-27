--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutosvg, Copyright (c) 2020-2026 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Adi.UTF8;

package body Adi.SVG_DOM with SPARK_Mode is

   use Text_Buffers;
   use Node_Buffers;
   use Attribute_Buffers;

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR);
   function Is_Name_Start (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '_' | ':' or else C >= Character'Val (16#80#));
   function Is_Name (C : Character) return Boolean is
     (Is_Name_Start (C) or else C in '0' .. '9' | '-' | '.');

   -----------
   -- Names --
   -----------

   subtype Name_Text is String (1 .. 19);

   Attribute_Names : constant array (Known_Attribute) of Name_Text :=
     [A_Clip_Path             => "clip-path          ",
      A_Clip_Rule             => "clip-rule          ",
      A_Clip_Path_Units       => "clipPathUnits      ",
      A_Color                 => "color              ",
      A_CX                    => "cx                 ",
      A_CY                    => "cy                 ",
      A_D                     => "d                  ",
      A_Display               => "display            ",
      A_Fill                  => "fill               ",
      A_Fill_Opacity          => "fill-opacity       ",
      A_Fill_Rule             => "fill-rule          ",
      A_Font_Size             => "font-size          ",
      A_FX                    => "fx                 ",
      A_FY                    => "fy                 ",
      A_Gradient_Transform    => "gradientTransform  ",
      A_Gradient_Units        => "gradientUnits      ",
      A_Height                => "height             ",
      A_Href                  => "href               ",
      A_Id                    => "id                 ",
      A_Offset                => "offset             ",
      A_Opacity               => "opacity            ",
      A_Overflow              => "overflow           ",
      A_Points                => "points             ",
      A_Preserve_Aspect_Ratio => "preserveAspectRatio",
      A_R                     => "r                  ",
      A_RX                    => "rx                 ",
      A_RY                    => "ry                 ",
      A_Spread_Method         => "spreadMethod       ",
      A_Stop_Color            => "stop-color         ",
      A_Stop_Opacity          => "stop-opacity       ",
      A_Stroke                => "stroke             ",
      A_Stroke_Dash_Array     => "stroke-dasharray   ",
      A_Stroke_Dash_Offset    => "stroke-dashoffset  ",
      A_Stroke_Line_Cap       => "stroke-linecap     ",
      A_Stroke_Line_Join      => "stroke-linejoin    ",
      A_Stroke_Miter_Limit    => "stroke-miterlimit  ",
      A_Stroke_Opacity        => "stroke-opacity     ",
      A_Stroke_Width          => "stroke-width       ",
      A_Style                 => "style              ",
      A_Transform             => "transform          ",
      A_View_Box              => "viewBox            ",
      A_Visibility            => "visibility         ",
      A_Width                 => "width              ",
      A_X                     => "x                  ",
      A_X1                    => "x1                 ",
      A_X2                    => "x2                 ",
      A_XLink_Href            => "xlink:href         ",
      A_Y                     => "y                  ",
      A_Y1                    => "y1                 ",
      A_Y2                    => "y2                 "];

   subtype Drawn_Kind is Node_Kind range Anchor .. Node_Kind'Last;

   Element_Names : constant array (Drawn_Kind) of Name_Text :=
     [Anchor          => "a                  ",
      Circle          => "circle             ",
      Clip_Path       => "clipPath           ",
      Definitions     => "defs               ",
      Ellipse         => "ellipse            ",
      Group           => "g                  ",
      Image           => "image              ",
      Line            => "line               ",
      Linear_Gradient => "linearGradient     ",
      Path            => "path               ",
      Polygon         => "polygon            ",
      Polyline        => "polyline           ",
      Radial_Gradient => "radialGradient     ",
      Rectangle       => "rect               ",
      Stop            => "stop               ",
      SVG             => "svg                ",
      Symbol          => "symbol             ",
      Use_Element     => "use                "];

   function Matches (Name : String; Padded : Name_Text) return Boolean is
     (Name'Length in 1 .. Name_Text'Length
      and then Name = Padded (1 .. Name'Length)
      and then (Name'Length = Name_Text'Length
                or else Padded (Name'Length + 1) = ' '))
     with Pre => Name'Last < Positive'Last;

   function Id_Of (Name : String) return Attribute_Id
     with Pre => Name'Last < Positive'Last;

   function Id_Of (Name : String) return Attribute_Id is
      Low    : Integer := Attribute_Id'Pos (Known_Attribute'First);
      High   : Integer := Attribute_Id'Pos (Known_Attribute'Last);
      Middle : Known_Attribute;
      Padded : Name_Text := [others => ' '];
   begin
      if Name'Length not in 1 .. Name_Text'Length then
         return No_Attribute;
      end if;
      Padded (1 .. Name'Length) := Name;
      while Low <= High loop
         pragma Loop_Invariant
           (Low >= Attribute_Id'Pos (Known_Attribute'First)
            and then High <= Attribute_Id'Pos (Known_Attribute'Last));
         pragma Loop_Variant (Decreases => High - Low);
         Middle := Attribute_Id'Val ((Low + High) / 2);
         if Attribute_Names (Middle) = Padded then
            return Middle;
         elsif Attribute_Names (Middle) < Padded then
            Low := Attribute_Id'Pos (Middle) + 1;
         else
            High := Attribute_Id'Pos (Middle) - 1;
         end if;
      end loop;
      return No_Attribute;
   end Id_Of;

   ----------
   -- Text --
   ----------

   function Length (S : Span) return Natural is
     (if S.Last < S.First then 0 else S.Last - S.First + 1);

   --  A blank past the end.
   function Char (Doc : Document; I : Positive) return Character is
     (if I <= Doc.Text.Count then Doc.Text.Data (I) else ' ');

   function Trimmed (Doc : Document; S : Span) return Span
     with Post => (if Trimmed'Result.First <= Trimmed'Result.Last
                   then Trimmed'Result.First >= S.First
                     and then Trimmed'Result.Last <= S.Last);

   function Trimmed (Doc : Document; S : Span) return Span is
      F : Positive := S.First;
      L : Natural := Natural'Min (S.Last, Doc.Text.Count);
   begin
      while F <= L and then Is_Space (Char (Doc, F)) loop
         F := F + 1;
         pragma Loop_Invariant (F in S.First .. L + 1);
         pragma Loop_Variant (Increases => F);
      end loop;
      while L >= F and then Is_Space (Char (Doc, L)) loop
         L := L - 1;
         pragma Loop_Invariant (L in F - 1 .. S.Last);
         pragma Loop_Variant (Decreases => L);
      end loop;
      return (if L < F then No_Span else (F, L));
   end Trimmed;

   --  Fits is False, and nothing added, when Doc is full.
   procedure Add_Text
     (Doc : in out Document; Value : String; Where : out Span; Fits : out Boolean)
     with Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
       and then Doc.Root = Doc.Root'Old
       and then Doc.Text.Count =
         Doc.Text.Count'Old + (if Fits then Value'Length else 0);

   procedure Add_Text
     (Doc : in out Document; Value : String; Where : out Span; Fits : out Boolean)
   is
      Old : constant Natural := Doc.Text.Count;
   begin
      Fits := Value'Length <= Text_Buffers.Size'Last - Old;
      Where := No_Span;
      if Fits and then Value'Length > 0 then
         Resize (Doc.Text, Old + Value'Length);
         Doc.Text.Data (Old + 1 .. Old + Value'Length) :=
           Text_Buffers.Elements (Value);
         Where := (Old + 1, Old + Value'Length);
      end if;
   end Add_Text;

   --  The code of the reference `&#...;` or `&#x...;` that Ref is, 0 for
   --  one that is not a character's.
   function Code_Of (Ref : String) return Natural
     with Pre  => Ref'First >= 1 and then Ref'Last < Positive'Last,
          Post => Code_Of'Result <= 16#10FFFF#;

   function Code_Of (Ref : String) return Natural is
      Hex   : constant Boolean :=
        Ref'Length > 3 and then Ref (Ref'First + 2) in 'x' | 'X';
      Base  : constant Positive := (if Hex then 16 else 10);
      Code  : Natural := 0;
      Digit : Natural range 0 .. 15;
   begin
      if Ref'Length < 4 or else Ref (Ref'First + 1) /= '#' then
         return 0;
      end if;
      for J in Ref'First + (if Hex then 3 else 2) .. Ref'Last - 1 loop
         case Ref (J) is
            when '0' .. '9' => Digit := Character'Pos (Ref (J)) - 48;
            when 'a' .. 'f' => Digit := Character'Pos (Ref (J)) - 87;
            when 'A' .. 'F' => Digit := Character'Pos (Ref (J)) - 55;
            when others     => return 0;
         end case;
         if Digit >= Base then
            return 0;
         end if;
         Code := Code * Base + Digit;
         if Code > 16#10FFFF# then
            return 0;
         end if;
         pragma Loop_Invariant (Code <= 16#10FFFF#);
      end loop;
      return (if Code in 16#D800# .. 16#DFFF# then 0 else Code);
   end Code_Of;

   --  Raw of Doc with its references decoded, added when it has any; one
   --  that is not XML's own or a character's is left as written.
   procedure Decode (Doc : in out Document; Raw : Span; Result : out Span)
     with Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
       and then Doc.Text.Count >= Doc.Text.Count'Old;

   --  What the reference Ref stands for, Ref itself when it is none.
   function Replacement (Ref : String) return String is
     (if Ref = "&lt;" then "<" elsif Ref = "&gt;" then ">"
      elsif Ref = "&amp;" then "&" elsif Ref = "&quot;" then """"
      elsif Ref = "&apos;" then "'" elsif Code_Of (Ref) > 0
      then Adi.UTF8.Encode (Code_Of (Ref)) else Ref)
     with Pre => Ref'First >= 1 and then Ref'Last < Positive'Last;

   procedure Decode (Doc : in out Document; Raw : Span; Result : out Span) is
      Last  : constant Natural := Natural'Min (Raw.Last, Doc.Text.Count);
      Start : constant Natural := Doc.Text.Count;

      procedure Put (Text : String)
        with Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
          and then Doc.Text.Count >= Doc.Text.Count'Old;

      procedure Put (Text : String) is
      begin
         for C of Text loop
            Append (Doc.Text, C);
            pragma Loop_Invariant (Doc.Text.Count >= Doc.Text.Count'Loop_Entry);
            pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
         end loop;
      end Put;

      --  The longest reference read: &#x0010FFFF; and some zeros.
      Longest : constant := 16;
      I       : Positive := Raw.First;
      Stop    : Natural;
      Any     : Boolean := False;
   begin
      Result := Raw;
      for J in Raw.First .. Last loop
         if Char (Doc, J) = '&' then
            Any := True;
            exit;
         end if;
      end loop;
      if not Any then
         return;
      end if;

      while I <= Last loop
         pragma Loop_Invariant (Doc.Text.Count >= Start);
         pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
         pragma Loop_Variant (Increases => I);
         Stop := 0;
         if Char (Doc, I) = '&' then
            for J in I + 3 .. Natural'Min (Last, I + Longest) loop
               if Char (Doc, J) = ';' then
                  Stop := J;
                  exit;
               end if;
               pragma Loop_Invariant (Stop = 0);
            end loop;
         end if;
         if Stop = 0 then
            Append (Doc.Text, Char (Doc, I));
            I := I + 1;
         else
            Put (Replacement (Slice (Doc, (I, Stop))));
            I := Stop + 1;
         end if;
      end loop;
      Result := (if Doc.Text.Count > Start then (Start + 1, Doc.Text.Count)
                 else No_Span);
   end Decode;

   -----------
   -- Nodes --
   -----------

   function Holds (Doc : Document; N : Node) return Boolean is
     (Natural (N) in 1 .. Doc.Nodes.Count);

   function Node_At (Doc : Document; N : Node) return Node_Record is
     (if Holds (Doc, N) then Doc.Nodes.Data (Positive (N)) else (others => <>));

   function Attribute_At (Doc : Document; I : Natural) return Attribute_Record is
     (if I in 1 .. Doc.Attributes.Count then Doc.Attributes.Data (I)
      else (others => <>));

   --  The attribute after I in its node's list, 0 after the last. Lists run
   --  forward.
   function Next_Attribute (Doc : Document; I : Positive) return Natural is
     (if Attribute_At (Doc, I).Next > I then Attribute_At (Doc, I).Next else 0)
     with Post => Next_Attribute'Result = 0 or else Next_Attribute'Result > I;

   function Root (Doc : Document) return Node is (Doc.Root);
   function Kind (Doc : Document; N : Node) return Node_Kind is
     (Node_At (Doc, N).Kind);
   function Name (Doc : Document; N : Node) return String is
     (if Kind (Doc, N) = Text_Node then "" else Slice (Doc, Node_At (Doc, N).Text));
   function Parent (Doc : Document; N : Node) return Node is
     (Node_At (Doc, N).Parent);
   function First_Child (Doc : Document; N : Node) return Node is
     (Node_At (Doc, N).First_Child);
   function Next_Sibling (Doc : Document; N : Node) return Node is
     (Node_At (Doc, N).Next);

   --  Name's kind, with the root's prefix (`svg:rect` in an `svg:svg`).
   function Kind_Of (Doc : Document; Name : String) return Node_Kind
     with Pre => Name'First >= 1 and then Name'Last < Positive'Last;

   function Kind_Of (Doc : Document; Name : String) return Node_Kind is
      First     : Positive := Name'First;
      Root_Name : constant String := SVG_DOM.Name (Doc, Doc.Root);
      Prefix    : Natural;
   begin
      if Doc.Root /= No_Node then
         Prefix := Integer'Max (Root_Name'Length - 3, 0);
         if Name'Length <= Prefix
           or else Name (Name'First .. Name'First + (Prefix - 1))
             /= Root_Name (Root_Name'First .. Root_Name'First + (Prefix - 1))
         then
            return Other;
         end if;
         First := Name'First + Prefix;
      else
         for I in Name'Range loop
            if Name (I) = ':' then
               First := I + 1;
            end if;
            pragma Loop_Invariant (First in Name'First .. I + 1);
         end loop;
      end if;
      for K in Drawn_Kind loop
         if Matches (Name (First .. Name'Last), Element_Names (K)) then
            return K;
         end if;
      end loop;
      return Other;
   end Kind_Of;

   --  The attribute of N drawing reads for Id, one its style declares with
   --  In_Style; 0 without one.
   function Known
     (Doc : Document; N : Node; Id : Known_Attribute; In_Style : Boolean) return Natural
     with Post => Known'Result <= Doc.Attributes.Count;

   function Known
     (Doc : Document; N : Node; Id : Known_Attribute; In_Style : Boolean) return Natural
   is
      I    : Natural := Node_At (Doc, N).First_Known;
      Next : Natural;
   begin
      while I in 1 .. Doc.Attributes.Count loop
         pragma Loop_Variant (Decreases => I);
         if Doc.Attributes.Data (I).Id = Id
           and then Doc.Attributes.Data (I).In_Style = In_Style
         then
            return I;
         end if;
         Next := Doc.Attributes.Data (I).Next_Known;
         exit when Next >= I;
         I := Next;
      end loop;
      return 0;
   end Known;

   --  Attribute I of N added to those drawing reads: the first of a name.
   procedure Link_Known (Doc : in out Document; N : Node; I : Positive)
     with Pre  => Holds (Doc, N) and then I <= Doc.Attributes.Count,
          Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
            and then Doc.Text.Count = Doc.Text.Count'Old
            and then Doc.Attributes.Count = Doc.Attributes.Count'Old;

   procedure Link_Known (Doc : in out Document; N : Node; I : Positive) is
      Id : constant Attribute_Id := Doc.Attributes.Data (I).Id;
   begin
      if Id /= No_Attribute
        and then Known (Doc, N, Id, Doc.Attributes.Data (I).In_Style) = 0
      then
         Doc.Attributes.Data (I).Next_Known := Doc.Nodes.Data (Positive (N)).First_Known;
         Doc.Nodes.Data (Positive (N)).First_Known := I;
      end if;
   end Link_Known;

   procedure Add_Attribute (Doc : in out Document; N : Node; Item : Attribute_Record)
     with Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
       and then Doc.Text.Count = Doc.Text.Count'Old;

   procedure Add_Attribute (Doc : in out Document; N : Node; Item : Attribute_Record)
   is
      Last : constant Natural := Node_At (Doc, N).Last_Attribute;
      Same : Natural := 0;
   begin
      if not Holds (Doc, N) then
         return;
      end if;
      if Item.In_Style and then Item.Id /= No_Attribute then
         Same := Known (Doc, N, Item.Id, In_Style => True);
      end if;
      if Same /= 0 then
         --  The last declaration wins.
         Doc.Attributes.Data (Same).Value := Item.Value;
         return;
      elsif Doc.Attributes.Count = Attribute_Buffers.Size'Last then
         return;
      end if;
      Append (Doc.Attributes, Item);
      if Last in 1 .. Doc.Attributes.Count - 1 then
         Doc.Attributes.Data (Last).Next := Doc.Attributes.Count;
      else
         Doc.Nodes.Data (Positive (N)).First_Attribute := Doc.Attributes.Count;
      end if;
      Doc.Nodes.Data (Positive (N)).Last_Attribute := Doc.Attributes.Count;
      Link_Known (Doc, N, Doc.Attributes.Count);
   end Add_Attribute;

   --  The declarations of a style attribute's Value that drawing reads.
   procedure Add_Declarations (Doc : in out Document; N : Node; Value : Span)
     with Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
       and then Doc.Text.Count = Doc.Text.Count'Old;

   procedure Add_Declarations (Doc : in out Document; N : Node; Value : Span) is
      Last  : constant Natural := Natural'Min (Value.Last, Doc.Text.Count);
      I     : Positive := Value.First;
      Start : Positive;
      Colon : Boolean;
      Id    : Attribute_Id;
      Mark  : Natural;
      Quote : Character;
      C     : Character;
   begin
      while I <= Last loop
         pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
         pragma Loop_Invariant (Doc.Text.Count = Doc.Text.Count'Loop_Entry);
         pragma Loop_Variant (Increases => I);
         Start := I;
         while I <= Last and then Char (Doc, I) not in ':' | ';' loop
            I := I + 1;
            pragma Loop_Invariant (I in Start .. Last + 1);
            pragma Loop_Variant (Increases => I);
         end loop;
         Colon := I <= Last and then Char (Doc, I) = ':';
         if Colon then
            Id := Id_Of (Slice (Doc, Trimmed (Doc, (Start, I - 1))));
            I := I + 1;
            Start := I;
            --  Where the value ends: at a `!`, or before the `;`.
            Mark := 0;
            Quote := ' ';
            while I <= Last loop
               C := Char (Doc, I);
               exit when C = ';' and then Quote = ' ';
               if C = '!' and then Mark = 0 then
                  Mark := I;
               end if;
               if C = Quote then
                  Quote := ' ';
               elsif Quote = ' ' and then C in '"' | ''' then
                  Quote := C;
               end if;
               I := I + 1;
               pragma Loop_Invariant (I in Start .. Last + 1);
               pragma Loop_Variant (Increases => I);
            end loop;
            if Is_Property (Id) then
               Add_Attribute
                 (Doc, N,
                  (Id       => Id,
                   In_Style => True,
                   Value    => Trimmed
                     (Doc, (Start, (if Mark > 0 then Mark else I) - 1)),
                   others   => <>));
            end if;
         end if;
         if I <= Last then
            I := I + 1;
         end if;
      end loop;
   end Add_Declarations;

   --  No_Node when Doc is full.
   procedure Add_Node
     (Doc : in out Document; Kind : Node_Kind; Text : Span; Result : out Node)
     with Post => Doc.Text.Count = Doc.Text.Count'Old
       and then Doc.Nodes.Count >= Doc.Nodes.Count'Old
       and then (Result = No_Node or else Holds (Doc, Result));

   procedure Add_Node
     (Doc : in out Document; Kind : Node_Kind; Text : Span; Result : out Node) is
   begin
      if Doc.Nodes.Count = Node_Buffers.Size'Last then
         Result := No_Node;
      else
         Append (Doc.Nodes, Node_Record'(Kind => Kind, Text => Text, others => <>));
         Result := Node (Doc.Nodes.Count);
      end if;
   end Add_Node;

   procedure Append_Child (Doc : in out Document; Parent, Child : Node)
     with Pre  => Holds (Doc, Parent) and then Holds (Doc, Child),
          Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
            and then Doc.Text.Count = Doc.Text.Count'Old;

   procedure Append_Child (Doc : in out Document; Parent, Child : Node) is
      Last : constant Node := Node_At (Doc, Parent).Last_Child;
   begin
      Doc.Nodes.Data (Positive (Child)).Parent := Parent;
      Doc.Nodes.Data (Positive (Child)).Previous := Last;
      if Holds (Doc, Last) then
         Doc.Nodes.Data (Positive (Last)).Next := Child;
      else
         Doc.Nodes.Data (Positive (Parent)).First_Child := Child;
      end if;
      Doc.Nodes.Data (Positive (Parent)).Last_Child := Child;
   end Append_Child;

   --  Doc empty, its storage kept.
   procedure Reset (Doc : in out Document)
     with Post => Doc.Text.Count = 0 and then Doc.Nodes.Count = 0
       and then Doc.Root = No_Node;

   procedure Reset (Doc : in out Document) is
   begin
      Clear (Doc.Text);
      Clear (Doc.Nodes);
      Clear (Doc.Attributes);
      Index_Buffers.Clear (Doc.Ids);
      Doc.Indexed := False;
      Doc.Root := No_Node;
   end Reset;

   procedure Free (Doc : in out Document) is
   begin
      Free (Doc.Text);
      Free (Doc.Nodes);
      Free (Doc.Attributes);
      Index_Buffers.Free (Doc.Ids);
      Doc.Indexed := False;
      Doc.Root := No_Node;
   end Free;

   ----------
   -- Load --
   ----------

   --  Reads the source, which is Doc's text up to End_Of_Source: a span of
   --  one is a span of the other, and what is decoded goes after it.
   procedure Read (Doc : in out Document; Ok : out Boolean)
     with Pre => Doc.Text.Count in 1 .. Max_Source
       and then Doc.Nodes.Count = 0 and then Doc.Root = No_Node;

   procedure Read (Doc : in out Document; Ok : out Boolean) is
      subtype Source_Size is Positive range 1 .. Max_Source;
      End_Of_Source : constant Source_Size := Doc.Text.Count;

      subtype Place is Positive range 1 .. End_Of_Source + 1;
      I       : Place := 1;
      Current : Node := No_Node;

      --  What every step keeps.
      function Is_Reading return Boolean is
        (Doc.Text.Count >= End_Of_Source
         and then (Current = No_Node or else Holds (Doc, Current)))
        with Ghost;

      --  A blank past the source.
      function Here return Character is
        (if I <= End_Of_Source then Char (Doc, I) else ' ');

      function At_Text (Word : String) return Boolean is
        (Word'Length <= End_Of_Source - I + 1
         and then (for all K in Word'Range =>
                     Char (Doc, I + (K - Word'First)) = Word (K)))
        with Pre => Word'Length in 1 .. 16;

      procedure Skip_Spaces with Post => I >= I'Old;
      procedure Skip_Spaces is
      begin
         while I <= End_Of_Source and then Is_Space (Here) loop
            I := I + 1;
            pragma Loop_Invariant (I > I'Loop_Entry);
            pragma Loop_Variant (Increases => I);
         end loop;
      end Skip_Spaces;

      --  I past C; Ok is False when it is not next.
      procedure Expect (C : Character)
        with Post => I >= I'Old and then (if Ok then Ok'Old);
      procedure Expect (C : Character) is
      begin
         if I <= End_Of_Source and then Here = C then
            I := I + 1;
         else
            Ok := False;
         end if;
      end Expect;

      --  I past the next Word; Ok is False when there is none.
      procedure Skip_To (Word : String)
        with Pre  => Word'Length in 1 .. 16,
             Post => I >= I'Old and then (if Ok then I >= I'Old + Word'Length);
      procedure Skip_To (Word : String) is
      begin
         while I <= End_Of_Source loop
            pragma Loop_Invariant (I >= I'Loop_Entry);
            pragma Loop_Variant (Increases => I);
            if At_Text (Word) then
               I := I + Word'Length;
               return;
            end if;
            I := I + 1;
         end loop;
         Ok := False;
      end Skip_To;

      --  Empty when no name is next.
      procedure Read_Name (Name : out Span)
        with Post => I >= I'Old
          and then (if Name /= No_Span
                    then I > I'Old and then Name.First <= Name.Last
                      and then Name.Last <= End_Of_Source);
      procedure Read_Name (Name : out Span) is
         Start : constant Place := I;
      begin
         Name := No_Span;
         if I <= End_Of_Source and then Is_Name_Start (Here) then
            while I <= End_Of_Source and then Is_Name (Here) loop
               I := I + 1;
               pragma Loop_Invariant (I > Start);
               pragma Loop_Variant (Increases => I);
            end loop;
            if I > Start then
               Name := (Start, I - 1);
            end if;
         end if;
      end Read_Name;

      procedure Read_Attributes (N : Node)
        with Pre  => Is_Reading,
             Post => Is_Reading and then I >= I'Old
               and then Doc.Nodes.Count = Doc.Nodes.Count'Old;
      procedure Read_Attributes (N : Node) is
         Item       : Attribute_Record;
         Quote      : Character;
         Start      : Place;
         References : Boolean;
      begin
         loop
            pragma Loop_Invariant (Is_Reading and then I >= I'Loop_Entry);
            pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
            pragma Loop_Variant (Increases => I);
            Skip_Spaces;
            Read_Name (Item.Name);
            exit when Item.Name = No_Span;
            Skip_Spaces;
            Expect ('=');
            Skip_Spaces;
            Quote := Here;
            if not Ok or else Quote not in '"' | ''' or else I > End_Of_Source then
               Ok := False;
               return;
            end if;
            I := I + 1;
            Start := I;
            References := False;
            while I <= End_Of_Source and then Here /= Quote loop
               References := References or else Here = '&';
               I := I + 1;
               pragma Loop_Invariant (I >= Start);
               pragma Loop_Variant (Increases => I);
            end loop;
            if I > End_Of_Source then
               Ok := False;
               return;
            end if;
            Item.Value := (Start, I - 1);
            if References then
               Decode (Doc, (Start, I - 1), Item.Value);
            end if;
            Item.Id := Id_Of (Slice (Doc, Item.Name));
            Add_Attribute (Doc, N, Item);
            if Item.Id = A_Style then
               Add_Declarations (Doc, N, Item.Value);
            end if;
            I := I + 1;
         end loop;
      end Read_Attributes;

      --  A document type and the subset in its brackets.
      procedure Skip_Document_Type with Post => I >= I'Old;
      procedure Skip_Document_Type is
         Depth : Natural := 0;
      begin
         while I <= End_Of_Source loop
            pragma Loop_Invariant (I >= I'Loop_Entry and then Depth < I);
            pragma Loop_Variant (Increases => I);
            case Here is
               when '['    => Depth := Depth + 1;
               when ']'    => Depth := Natural'Max (Depth, 1) - 1;
               when others => null;
            end case;
            I := I + 1;
            if Depth = 0 and then Char (Doc, I - 1) = '>' then
               return;
            end if;
         end loop;
         Ok := False;
      end Skip_Document_Type;

      --  White space alone is kept only where text is shown.
      procedure Add_Characters (Raw : Span; References : Boolean)
        with Pre => Is_Reading, Post => Is_Reading;
      procedure Add_Characters (Raw : Span; References : Boolean) is
         Value : Span := Raw;
         N     : Node;
      begin
         if Holds (Doc, Current) and then Length (Raw) > 0
           and then (Trimmed (Doc, Raw) /= No_Span
                     or else Name (Doc, Current) in "text" | "tspan" | "textPath")
         then
            if References then
               Decode (Doc, Raw, Value);
            end if;
            Add_Node (Doc, Text_Node, Value, N);
            if N = No_Node then
               Ok := False;
            else
               Append_Child (Doc, Current, N);
            end if;
         end if;
      end Add_Characters;

      procedure Read_Start_Tag
        with Pre => Is_Reading, Post => Is_Reading and then I >= I'Old;
      procedure Read_Start_Tag is
         Tag   : Span;
         Kind  : Node_Kind;
         N     : Node;
         Empty : Boolean;
      begin
         Read_Name (Tag);
         if Tag = No_Span
           or else (Current = No_Node and then Doc.Root /= No_Node)
         then
            Ok := False;
            return;
         end if;
         Kind := Kind_Of (Doc, Slice (Doc, Tag));
         Add_Node (Doc, Kind, Tag, N);
         if N = No_Node or else (Current = No_Node and then Kind /= SVG) then
            Ok := False;
            return;
         end if;
         if Current = No_Node then
            Doc.Root := N;
         else
            Append_Child (Doc, Current, N);
         end if;
         Read_Attributes (N);
         if Ok then
            Empty := At_Text ("/>");
            if Empty then
               I := I + 1;
            end if;
            Expect ('>');
            if not Empty then
               Current := N;
            end if;
         end if;
      end Read_Start_Tag;

      procedure Read_End_Tag
        with Pre => Is_Reading, Post => Is_Reading and then I >= I'Old;
      procedure Read_End_Tag is
         Tag   : Span;
         Above : constant Node := Parent (Doc, Current);
      begin
         Read_Name (Tag);
         if Current = No_Node or else Tag = No_Span
           or else Slice (Doc, Tag) /= Name (Doc, Current)
         then
            Ok := False;
            return;
         end if;
         Skip_Spaces;
         Expect ('>');
         Current := (if Holds (Doc, Above) then Above else No_Node);
      end Read_End_Tag;

      Start : Place;
   begin
      Ok := True;
      if At_Text (Character'Val (16#EF#) & Character'Val (16#BB#)
                  & Character'Val (16#BF#))
      then
         I := I + 3;
      end if;

      while Ok loop
         pragma Loop_Invariant (Is_Reading);
         pragma Loop_Variant (Increases => I);
         Start := I;
         while I <= End_Of_Source and then Here /= '<' loop
            I := I + 1;
            pragma Loop_Invariant (I > Start);
            pragma Loop_Variant (Increases => I);
         end loop;
         if Current /= No_Node then
            Add_Characters ((Start, I - 1), References => True);
         elsif Trimmed (Doc, (Start, I - 1)) /= No_Span then
            Ok := False;
         end if;
         if I > End_Of_Source then
            Ok := Ok and then Current = No_Node and then Doc.Root /= No_Node;
            return;
         end if;

         I := I + 1;
         if not Ok then
            return;
         elsif At_Text ("?") then
            Skip_To ("?>");
         elsif At_Text ("!--") then
            I := I + 3;
            Skip_To ("-->");
         elsif At_Text ("![CDATA[") and then Current /= No_Node then
            I := I + 8;
            Start := I;
            Skip_To ("]]>");
            if Ok then
               Add_Characters ((Start, I - 4), References => False);
            end if;
         elsif At_Text ("!DOCTYPE") and then Current = No_Node then
            Skip_Document_Type;
         elsif At_Text ("/") then
            I := I + 1;
            Read_End_Tag;
         else
            Read_Start_Tag;
         end if;
      end loop;
   end Read;

   procedure Load (Doc : in out Document; Source : String; Loaded : out Boolean) is
      Whole : Span;
   begin
      Reset (Doc);
      Loaded := False;
      if Source'Length in 1 .. Max_Source then
         Add_Text (Doc, Source, Whole, Loaded);
         if Loaded and then Length (Whole) > 0 then
            Read (Doc, Loaded);
         end if;
         if Loaded then
            Prepare (Doc);
         else
            Reset (Doc);
         end if;
      end if;
   end Load;

   -------------
   -- Walking --
   -------------

   function Following
     (Doc : Document; N, Top : Node; Skip : Boolean := False) return Node
   is
      At_Node : Node := N;
   begin
      if not Skip and then First_Child (Doc, N) /= No_Node then
         return First_Child (Doc, N);
      end if;
      --  No node is under more than all the others.
      for Step in 0 .. Doc.Nodes.Count loop
         exit when At_Node = Top or else At_Node = No_Node;
         if Next_Sibling (Doc, At_Node) /= No_Node then
            return Next_Sibling (Doc, At_Node);
         end if;
         At_Node := Parent (Doc, At_Node);
      end loop;
      return No_Node;
   end Following;

   ----------------
   -- Attributes --
   ----------------

   --  The attribute of that name, 0 without one.
   function Position (Doc : Document; N : Node; Name : String) return Natural
     with Post => Position'Result <= Doc.Attributes.Count;

   function Position (Doc : Document; N : Node; Name : String) return Natural is
      I : Natural := Node_At (Doc, N).First_Attribute;
   begin
      while I in 1 .. Doc.Attributes.Count loop
         pragma Loop_Variant (Increases => I);
         if not Attribute_At (Doc, I).In_Style
           and then Length (Attribute_At (Doc, I).Name) = Name'Length
           and then Slice (Doc, Attribute_At (Doc, I).Name) = Name
         then
            return I;
         end if;
         I := Next_Attribute (Doc, I);
         exit when I = 0;
      end loop;
      return 0;
   end Position;

   function Has_Attribute
     (Doc : Document; N : Node; Name : String) return Boolean is
     (Position (Doc, N, Name) /= 0);

   function Attribute (Doc : Document; N : Node; Name : String) return String is
     (Slice (Doc, Attribute_At (Doc, Position (Doc, N, Name)).Value));

   --  The attribute at Index, 0 past the last; Count is how many there are
   --  up to it.
   procedure Seek
     (Doc : Document; N : Node; Index : Positive; Found, Count : out Natural);

   procedure Seek
     (Doc : Document; N : Node; Index : Positive; Found, Count : out Natural)
   is
      I : Natural := Node_At (Doc, N).First_Attribute;
   begin
      Count := 0;
      while I in 1 .. Doc.Attributes.Count and then Count < Index loop
         pragma Loop_Invariant (Count < I);
         pragma Loop_Variant (Increases => I);
         if not Attribute_At (Doc, I).In_Style then
            Count := Count + 1;
            if Count = Index then
               Found := I;
               return;
            end if;
         end if;
         I := Next_Attribute (Doc, I);
         exit when I = 0;
      end loop;
      Found := 0;
   end Seek;

   function Attribute_Count (Doc : Document; N : Node) return Natural is
      Found, Count : Natural;
   begin
      pragma Warnings (GNATprove, Off, """Found"" is set*");
      Seek (Doc, N, Positive'Last, Found, Count);
      return Count;
   end Attribute_Count;

   function Attribute_Name
     (Doc : Document; N : Node; Index : Positive) return String
   is
      Found, Count : Natural;
   begin
      pragma Warnings (GNATprove, Off, """Count"" is set*");
      Seek (Doc, N, Index, Found, Count);
      return Slice (Doc, Attribute_At (Doc, Found).Name);
   end Attribute_Name;

   function Value_Of (Doc : Document; N : Node; Id : Known_Attribute) return Span
   is
      Styled : constant Natural := Known (Doc, N, Id, In_Style => True);
      I      : constant Natural :=
        (if Styled /= 0 then Styled else Known (Doc, N, Id, In_Style => False));
   begin
      return Trimmed (Doc, Attribute_At (Doc, I).Value);
   end Value_Of;

   function Is_Set (Doc : Document; N : Node; Id : Known_Attribute) return Boolean is
     (Known (Doc, N, Id, In_Style => False) /= 0);

   ---------
   -- Ids --
   ---------

   function Id_Of (Doc : Document; N : Node) return String is
     (Slice (Doc, Attribute_At (Doc, Known (Doc, N, A_Id, In_Style => False)).Value));

   function Precedes (Doc : Document; L, R : Node) return Boolean is
     (declare
         L_Id : constant String := Id_Of (Doc, L);
         R_Id : constant String := Id_Of (Doc, R);
      begin
        (L_Id < R_Id
         or else (L_Id = R_Id and then Node_At (Doc, L).Order < Node_At (Doc, R).Order)));

   --  Doc.Ids in order, whatever the ids: a heap sort.
   procedure Sort_Ids (Doc : in out Document)
     with Post => Doc.Nodes.Count = Doc.Nodes.Count'Old;

   procedure Sort_Ids (Doc : in out Document) is
      subtype Place is Positive range 1 .. Index_Buffers.Size'Last;

      procedure Swap (L, R : Place)
        with Pre  => L <= Doc.Ids.Count and then R <= Doc.Ids.Count,
             Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
               and then Doc.Ids.Count = Doc.Ids.Count'Old;

      procedure Swap (L, R : Place) is
         Held : constant Node := Doc.Ids.Data (L);
      begin
         Doc.Ids.Data (L) := Doc.Ids.Data (R);
         Doc.Ids.Data (R) := Held;
      end Swap;

      --  From put where it goes among those below it, up to Last.
      procedure Sift (From, Last : Place)
        with Pre  => From <= Last and then Last <= Doc.Ids.Count,
             Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
               and then Doc.Ids.Count = Doc.Ids.Count'Old;

      procedure Sift (From, Last : Place) is
         I     : Place := From;
         Child : Place;
      begin
         while I <= Last / 2 loop
            pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
            pragma Loop_Invariant (Doc.Ids.Count = Doc.Ids.Count'Loop_Entry);
            pragma Loop_Variant (Increases => I);
            Child := 2 * I;
            if Child < Last
              and then Precedes (Doc, Doc.Ids.Data (Child), Doc.Ids.Data (Child + 1))
            then
               Child := Child + 1;
            end if;
            exit when not Precedes (Doc, Doc.Ids.Data (I), Doc.Ids.Data (Child));
            Swap (I, Child);
            I := Child;
         end loop;
      end Sift;
   begin
      for I in reverse 1 .. Doc.Ids.Count / 2 loop
         pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
         pragma Loop_Invariant (Doc.Ids.Count = Doc.Ids.Count'Loop_Entry);
         Sift (I, Doc.Ids.Count);
      end loop;
      for Last in reverse 2 .. Doc.Ids.Count loop
         pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
         pragma Loop_Invariant (Doc.Ids.Count = Doc.Ids.Count'Loop_Entry);
         Swap (1, Last);
         Sift (1, Last - 1);
      end loop;
   end Sort_Ids;

   procedure Prepare (Doc : in out Document) is
      N : Node := Doc.Root;
   begin
      if Doc.Indexed then
         return;
      end if;
      Index_Buffers.Clear (Doc.Ids);
      for Step in 1 .. Doc.Nodes.Count loop
         pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
         exit when not Holds (Doc, N);
         if Is_Set (Doc, N, A_Id) then
            Doc.Nodes.Data (Positive (N)).Order := Step;
            Index_Buffers.Append (Doc.Ids, N);
         end if;
         N := Following (Doc, N, Doc.Root);
      end loop;
      Sort_Ids (Doc);
      Doc.Indexed := True;
   end Prepare;

   function Find (Doc : Document; Id : String) return Node is
      N         : Node := Doc.Root;
      Low, High : Natural;
      Middle    : Positive;
   begin
      if not Doc.Indexed then
         for Step in 1 .. Doc.Nodes.Count loop
            exit when not Holds (Doc, N)
              or else (Is_Set (Doc, N, A_Id) and then Id_Of (Doc, N) = Id);
            N := Following (Doc, N, Doc.Root);
         end loop;
         return N;
      end if;
      --  The first that is not before Id is in Low + 1 .. High + 1.
      Low := 0;
      High := Doc.Ids.Count;
      while Low < High loop
         pragma Loop_Invariant (High <= Doc.Ids.Count);
         pragma Loop_Variant (Decreases => High - Low);
         Middle := Low + (High - Low + 1) / 2;
         if Id_Of (Doc, Doc.Ids.Data (Middle)) < Id then
            Low := Middle;
         else
            High := Middle - 1;
         end if;
      end loop;
      return (if Low < Doc.Ids.Count and then Id_Of (Doc, Doc.Ids.Data (Low + 1)) = Id
              then Doc.Ids.Data (Low + 1) else No_Node);
   end Find;

   ---------------
   -- To_Source --
   ---------------

   procedure Put (To : in out Text_Buffers.Buffer; Value : String) is
   begin
      for C of Value loop
         Append (To, C);
      end loop;
   end Put;

   procedure Put_Escaped (To : in out Text_Buffers.Buffer; Value : String) is
   begin
      for C of Value loop
         case C is
            when '&'      => Put (To, "&amp;");
            when '<'      => Put (To, "&lt;");
            when '>'      => Put (To, "&gt;");
            when '"'      => Put (To, "&quot;");
            when ASCII.LF => Put (To, "&#10;");
            when others   => Append (To, C);
         end case;
      end loop;
   end Put_Escaped;

   function To_String (Built : Text_Buffers.Buffer) return String is
     (if Built.Count = 0 then "" else String (Built.Data (1 .. Built.Count)));

   function Text (Doc : Document; N : Node) return String is
      Built   : Text_Buffers.Buffer;
      At_Node : Node := N;
   begin
      for Step in 1 .. Doc.Nodes.Count loop
         exit when At_Node = No_Node;
         if Kind (Doc, At_Node) = Text_Node then
            Put (Built, Slice (Doc, Node_At (Doc, At_Node).Text));
         end if;
         At_Node := Following (Doc, At_Node, N);
      end loop;
      return Result : constant String := To_String (Built) do
         Free (Built);
      end return;
   end Text;

   function To_Source
     (Doc : Document; N : Node; Children_Only : Boolean := False) return String
   is
      Built : Text_Buffers.Buffer;

      procedure Put_Start (E : Node) is
         I : Natural := Node_At (Doc, E).First_Attribute;
      begin
         Append (Built, '<');
         Put (Built, Name (Doc, E));
         while I in 1 .. Doc.Attributes.Count loop
            pragma Loop_Variant (Increases => I);
            if not Attribute_At (Doc, I).In_Style then
               Append (Built, ' ');
               Put (Built, Slice (Doc, Attribute_At (Doc, I).Name));
               Put (Built, "=""");
               Put_Escaped (Built, Slice (Doc, Attribute_At (Doc, I).Value));
               Append (Built, '"');
            end if;
            I := Next_Attribute (Doc, I);
            exit when I = 0;
         end loop;
         Put (Built, (if First_Child (Doc, E) = No_Node then "/>" else ">"));
      end Put_Start;

      At_Node : Node := N;
   begin
      --  Down each node once, and up each once.
      for Step in 1 .. Doc.Nodes.Count loop
         exit when not Holds (Doc, At_Node);
         if Kind (Doc, At_Node) = Text_Node then
            Put_Escaped (Built, Slice (Doc, Node_At (Doc, At_Node).Text));
         elsif At_Node /= N or else not Children_Only then
            Put_Start (At_Node);
         end if;

         if First_Child (Doc, At_Node) /= No_Node then
            At_Node := First_Child (Doc, At_Node);
         else
            for Up in 1 .. Doc.Nodes.Count loop
               exit when At_Node = N or else Next_Sibling (Doc, At_Node) /= No_Node;
               At_Node := Parent (Doc, At_Node);
               if At_Node /= N or else not Children_Only then
                  Put (Built, "</");
                  Put (Built, Name (Doc, At_Node));
                  Append (Built, '>');
               end if;
            end loop;
            exit when At_Node = N;
            At_Node := Next_Sibling (Doc, At_Node);
         end if;
      end loop;
      return Result : constant String := To_String (Built) do
         Free (Built);
      end return;
   end To_Source;

   -------------
   -- Editing --
   -------------

   procedure Clear (Doc : in out Document) is
      Loaded : Boolean;
   begin
      Load (Doc, "<svg xmlns=""http://www.w3.org/2000/svg""/>", Loaded);
      pragma Unreferenced (Loaded);
   end Clear;

   procedure New_Element (Doc : in out Document; Name : String; Result : out Node)
   is
      Where : Span;
      Fits  : Boolean;
   begin
      Result := No_Node;
      Add_Text (Doc, Name, Where, Fits);
      if Fits then
         Add_Node (Doc, Kind_Of (Doc, Slice (Doc, Where)), Where, Result);
      end if;
   end New_Element;

   procedure New_Text (Doc : in out Document; Value : String; Result : out Node) is
      Where : Span;
      Fits  : Boolean;
   begin
      Result := No_Node;
      Add_Text (Doc, Value, Where, Fits);
      if Fits then
         Add_Node (Doc, Text_Node, Where, Result);
      end if;
   end New_Text;

   function Can_Insert (Doc : Document; Parent, Child : Node) return Boolean is
      Above : Node := Parent;
   begin
      if not Holds (Doc, Parent) or else not Holds (Doc, Child)
        or else Child = Doc.Root or else Kind (Doc, Parent) = Text_Node
        or else SVG_DOM.Parent (Doc, Child) /= No_Node
      then
         return False;
      end if;
      for Step in 0 .. Doc.Nodes.Count loop
         exit when Above in No_Node | Child;
         Above := SVG_DOM.Parent (Doc, Above);
      end loop;
      return Above = No_Node;
   end Can_Insert;

   procedure Insert
     (Doc : in out Document; Parent, Child : Node; Before : Node := No_Node)
   is
      Last : Node;
   begin
      if not Holds (Doc, Parent) or else not Holds (Doc, Child)
        or else not Can_Insert (Doc, Parent, Child)
        or else (Before /= No_Node
                 and then (not Holds (Doc, Before)
                           or else SVG_DOM.Parent (Doc, Before) /= Parent))
      then
         return;
      end if;
      if Before = No_Node then
         Append_Child (Doc, Parent, Child);
      else
         Last := Node_At (Doc, Before).Previous;
         Doc.Nodes.Data (Positive (Child)).Parent := Parent;
         Doc.Nodes.Data (Positive (Child)).Previous := Last;
         Doc.Nodes.Data (Positive (Child)).Next := Before;
         Doc.Nodes.Data (Positive (Before)).Previous := Child;
         if Holds (Doc, Last) then
            Doc.Nodes.Data (Positive (Last)).Next := Child;
         else
            Doc.Nodes.Data (Positive (Parent)).First_Child := Child;
         end if;
      end if;
      Doc.Indexed := False;
   end Insert;

   procedure Remove (Doc : in out Document; N : Node) is
      From  : constant Node := SVG_DOM.Parent (Doc, N);
      After : constant Node := Next_Sibling (Doc, N);
      Last  : constant Node := Node_At (Doc, N).Previous;
   begin
      if not Holds (Doc, N) or else not Holds (Doc, From) then
         return;
      end if;
      if Holds (Doc, Last) then
         Doc.Nodes.Data (Positive (Last)).Next := After;
      else
         Doc.Nodes.Data (Positive (From)).First_Child := After;
      end if;
      if Holds (Doc, After) then
         Doc.Nodes.Data (Positive (After)).Previous := Last;
      else
         Doc.Nodes.Data (Positive (From)).Last_Child := Last;
      end if;
      Doc.Nodes.Data (Positive (N)).Parent := No_Node;
      Doc.Nodes.Data (Positive (N)).Previous := No_Node;
      Doc.Nodes.Data (Positive (N)).Next := No_Node;
      Doc.Indexed := False;
   end Remove;

   --  N's list without the attribute at Which, or without its style
   --  declarations.
   procedure Drop
     (Doc : in out Document; N : Node; Which : Natural; Declarations : Boolean)
     with Post => Doc.Nodes.Count = Doc.Nodes.Count'Old
       and then Doc.Attributes.Count = Doc.Attributes.Count'Old;

   procedure Drop
     (Doc : in out Document; N : Node; Which : Natural; Declarations : Boolean)
   is
      I    : Natural := Node_At (Doc, N).First_Attribute;
      Last : Natural := 0;
      Next : Natural;
   begin
      if not Holds (Doc, N) then
         return;
      end if;
      Doc.Nodes.Data (Positive (N)).First_Attribute := 0;
      Doc.Nodes.Data (Positive (N)).First_Known := 0;
      while I in 1 .. Doc.Attributes.Count loop
         pragma Loop_Invariant (Last < I);
         pragma Loop_Invariant (Doc.Nodes.Count = Doc.Nodes.Count'Loop_Entry);
         pragma Loop_Invariant
           (Doc.Attributes.Count = Doc.Attributes.Count'Loop_Entry);
         pragma Loop_Variant (Increases => I);
         Next := Next_Attribute (Doc, I);
         if I /= Which
           and then not (Declarations and then Attribute_At (Doc, I).In_Style)
         then
            if Last = 0 then
               Doc.Nodes.Data (Positive (N)).First_Attribute := I;
            else
               Doc.Attributes.Data (Last).Next := I;
            end if;
            Doc.Attributes.Data (I).Next := 0;
            Link_Known (Doc, N, I);
            Last := I;
         end if;
         exit when Next = 0;
         I := Next;
      end loop;
      Doc.Nodes.Data (Positive (N)).Last_Attribute := Last;
   end Drop;

   procedure Set_Attribute
     (Doc : in out Document; N : Node; Name, Value : String)
   is
      I    : constant Natural := Position (Doc, N, Name);
      Item : Attribute_Record := Attribute_At (Doc, I);
      Fits : Boolean := True;
   begin
      if not Holds (Doc, N) or else Kind (Doc, N) = Text_Node then
         return;
      end if;
      if I = 0 then
         Add_Text (Doc, Name, Item.Name, Fits);
         Item.Id := Id_Of (Slice (Doc, Item.Name));
      end if;
      Item.Room := Natural'Max (Item.Room, Item.Value.Last);
      if Item.Room <= Doc.Text.Count and then Item.Value.First <= Item.Room
        and then Value'Length in 1 .. Item.Room - Item.Value.First + 1
      then
         Item.Value.Last := Item.Value.First + (Value'Length - 1);
         Doc.Text.Data (Item.Value.First .. Item.Value.Last) :=
           Text_Buffers.Elements (Value);
      elsif Fits then
         Add_Text (Doc, Value, Item.Value, Fits);
         Item.Room := Item.Value.Last;
      end if;
      if not Fits then
         return;
      end if;
      if I in 1 .. Doc.Attributes.Count then
         Doc.Attributes.Data (I).Value := Item.Value;
         Doc.Attributes.Data (I).Room := Item.Room;
      else
         Add_Attribute (Doc, N, Item);
      end if;
      if Item.Id = A_Style then
         Drop (Doc, N, 0, Declarations => True);
         Add_Declarations (Doc, N, Item.Value);
      elsif Item.Id = A_Id then
         Doc.Indexed := False;
      end if;
   end Set_Attribute;

   procedure Remove_Attribute (Doc : in out Document; N : Node; Name : String) is
      I : constant Natural := Position (Doc, N, Name);
   begin
      if I /= 0 then
         Drop (Doc, N, I, Declarations => Attribute_At (Doc, I).Id = A_Style);
         Doc.Indexed := False;
      end if;
   end Remove_Attribute;

end Adi.SVG_DOM;
