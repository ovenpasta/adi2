--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Adi.CSS_Calc;
with Adi.HTML_Floats;
with Adi.Image;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Markup;         use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;
with Adi.Widget.Html_View.Parser;      use Adi.Widget.Html_View.Parser;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Bidi_Levels; use Adi.Widget.Html_View.Bidi_Levels;
with Adi.Widget.Html_View.Layout_Flex; use Adi.Widget.Html_View.Layout_Flex;
with Adi.Widget.Html_View.Layout_Grid; use Adi.Widget.Html_View.Layout_Grid;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Layout_Positioned; use Adi.Widget.Html_View.Layout_Positioned;
with Adi.Widget.Html_View.Layout_Table; use Adi.Widget.Html_View.Layout_Table;
with Adi.Widget.Html_View.Replaced; use Adi.Widget.Html_View.Replaced;
with Adi.Widget.Html_View.Work;

with Adi.Build_Profile;

package body Adi.Widget.Html_View.Layout_Blocks is

   --  Drops the last item, a kept item nothing filled. A range opened
   --  after it starts where the next item now goes.
   procedure Drop_Last_Item (C : in out Layout_Context);

   procedure Process_Text_Node
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style);

   --  An inline element's start: its start edges, and its box opened
   --  when it draws one.
   --  Toggle: the element is a shown summary, whose box answers clicks.
   procedure Open_Inline
     (C           : in out Layout_Context;
      Style       : Resolved_Style;
      Outer_Style : Resolved_Style;
      Link        : String;
      Outer_Link  : String;
      Ends        : out Inline_Ends;
      Toggle      : Natural := 0;
      Element     : Natural := 0)
     with No_Inline;

   procedure Close_Inline (C : in out Layout_Context; Ends : Inline_Ends)
     with No_Inline;

   --  A text node or a br.
   procedure Lay_Out_Leaf
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String)
     with No_Inline;

   --  A block's start, up to its width: the line before it closed, its
   --  edges and its height limits.
   procedure Open_Block
     (C          : in out Layout_Context;
      E          : in out Element_State;
      Node_Index : Positive;
      As_Item    : Boolean)
     with No_Inline;

   --  A block's width, its panel, where its content starts, and its
   --  list marker.
   procedure Place_Block
     (C          : in out Layout_Context;
      E          : in out Element_State;
      Node_Index : Positive;
      As_Item    : Boolean)
     with No_Inline;

   --  A block's end, once its content is laid out: its height, its
   --  bottom margin, and the flow as it was around it.
   procedure Close_Block
     (C       : in out Layout_Context;
      E       : in out Element_State;
      As_Item : Boolean)
     with No_Inline;

   --  An element up to its content: its style and link; then, as it
   --  is laid out, an absolutely positioned one queued, a relative
   --  one's shift opened, an image, an svg or a rule added, or a
   --  block opened. E.Step says what is left to do.
   procedure Begin_Element
     (C            : in out Layout_Context;
      E            : in out Element_State;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String;
      As_Item      : Boolean)
     with No_Inline;

   --  An element's end: its relative shift closed, the link around it
   --  back.
   procedure End_Element (C : in out Layout_Context; E : in out Element_State)
     with No_Inline;

   --  An img or svg: what it is laid out as, in E.Replaced, and E.Style
   --  as it is laid out with (Replaced.Classify).
   procedure Classify_Element
     (C           : in out Layout_Context;
      E           : in out Element_State;
      Node_Index  : Positive;
      As_Item     : Boolean)
     with No_Inline;

   --  A replaced img or svg (E.Replaced.Mode = Picture), sized once by
   --  Size_Replaced: on a line, as a block-level box, or, in an item's
   --  flow, filling the border box its container gave it.
   procedure Lay_Out_Replaced
     (C : in out Layout_Context; E : in out Element_State; Node_Index : Positive; As_Item : Boolean)
     with No_Inline;

   --  A fallback box's content (E.Replaced.Content): its alt text, or
   --  nothing.
   procedure Lay_Out_Fallback
     (C : in out Layout_Context; E : in out Element_State; Node_Index : Positive)
     with No_Inline;

   function Is_Leaf (C : Layout_Context; Node_Index : Positive) return Boolean
     with No_Inline;

   --  A float: as wide as its width says, or as its content within
   --  the room its containing block has; placed beside the floats
   --  before it, at the top of the line when nothing is on the line
   --  yet and below it otherwise; laid out there in a flow of its own.
   --  In an intrinsic measure every float is a left one, so that they
   --  add up rather than reach the measure's far edge. N is the
   --  element's node, what its measures take as their parent. A
   --  replaced one (Replaced.Mode = Picture) is the size Size_Replaced
   --  gives it (CSS 2.1 10.3.6, 10.6.2).
   procedure Lay_Out_Float
     (C            : in out Layout_Context;
      Element      : Positive;
      N            : Node;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Link         : String;
      Replaced     : Replaced_Box)
     with No_Inline;

   --  The border-box size of a box laid out in a flow of its own and
   --  sized as a float or an atomic inline is (CSS 2.1 10.3.5, 10.3.9,
   --  10.6.6, 10.6.7): its width the declared one, else shrink-to-fit,
   --  the room CB_W leaves less M kept between its min- and max-content
   --  widths; its height the declared one, else, when Content_H, its
   --  content's at that width, else 0; each within its limits, and a
   --  table's width no less than its content's minimum. Flow_M: the
   --  margins its own flow places it by. An img's fallback box (Replaced)
   --  is measured by its alt text (Replaced.Fallback_Widths).
   procedure Size_Own_Box
     (C            : in out Layout_Context;
      Src          : Item_Source;
      N            : Node;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Flow_M, M    : Edge_Pixels;
      CB_W         : Pixel_Type;
      Pct_Base     : Pixel_Type;
      Content_H    : Boolean;
      W, H         : out Pixel_Type;
      Replaced     : Replaced_Box := (others => <>))
     with No_Inline;

   --  Border-box height H within Style's min-height and max-height;
   --  Edges, its padding and border down, the least it is.
   function Height_Within
     (C : Layout_Context; Style : Resolved_Style; H : Pixel_Type; Edges : Pixel_Type)
      return Pixel_Type;

   --  An atomic inline E (CSS 2.1 9.2.2, 10.3.9, 10.6.6): its source,
   --  margins and the width its line's block has, what its width is
   --  sized from as a float's is (Size_Own_Box).
   procedure Prepare_Atomic
     (C          : in out Layout_Context;
      E          : in out Element_State;
      Node_Index : Positive)
     with No_Inline;

   --  E, sized, started on the line (Open_Atomic_Run), up to its
   --  content. Link: the link around it, which a space before it is in.
   procedure Open_Atomic
     (C            : in out Layout_Context;
      E            : in out Element_State;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Link         : String)
     with No_Inline;

   --  An atomic inline E whose content is laid out, put on the line by
   --  its baseline (CSS 2.1 10.8.1): an inline-block's last line box's,
   --  an inline-flex, -grid or -table container's first; the bottom
   --  of its margin box when it has none, or when an inline-block's
   --  overflow is not visible.
   procedure Close_Atomic
     (C            : in out Layout_Context;
      E            : in out Element_State;
      Parent_Style : Resolved_Style)
     with No_Inline;

   --  An inline element's content. Its horizontal margin, border and
   --  padding take room on the line at its start and end; a background
   --  or border draws a box around each line's fragment of it.
   --  Toggle: as for Open_Inline.
   --  Element: Parent's index, for Mark_Isolate.
   procedure Layout_Inline_Element
     (C            : in out Layout_Context;
      Parent       : Node;
      Style        : Resolved_Style;
      Outer_Style  : Resolved_Style;
      Link         : String;
      Outer_Link   : String;
      Toggle       : Natural := 0;
      Element      : Natural := 0)
     with No_Inline;

   procedure Drop_Last_Item (C : in out Layout_Context) is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      Shifts : Shift_Vectors.Vector renames C.Shifts;
      Open_Shift : Natural renames C.Open_Shift;
      S : Natural := Open_Shift;
   begin
      Result.Items.Delete_Last;
      --  A reordered line's boxes no longer keep it.
      if not Flow.Line_Slots.Is_Empty
        and then Flow.Line_Slots.Last_Element.Slot > Natural (Result.Items.Length)
      then
         Flow.Line_Slots.Delete_Last;
      end if;
      for LB of Flow.Line_Boxes loop
         if LB.Primary > Natural (Result.Items.Length) then
            LB.Primary := 0;
         end if;
      end loop;
      while S /= 0 loop
         if Shifts (S).First_Item > Natural (Result.Items.Length) + 1 then
            Shifts.Reference (S).First_Item := Natural (Result.Items.Length) + 1;
         end if;
         S := Shifts (S).Parent;
      end loop;
      while not C.Owned.Is_Empty
        and then C.Owned.Last_Element.Item > Natural (Result.Items.Length)
      loop
         C.Owned.Delete_Last;
      end loop;
      S := C.Open_Layer;
      while S /= 0 loop
         if C.Layers (S).First_Item > Natural (Result.Items.Length) + 1 then
            C.Layers.Reference (S).First_Item := Natural (Result.Items.Length) + 1;
         end if;
         S := C.Layers (S).Parent;
      end loop;
   end Drop_Last_Item;

   procedure Process_Text_Node
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style)
   is
   begin
      if Text'Length = 0 then
         return;
      end if;

      --  Flush_Pending_Margin (C) is called inside Add_Text_Run / Add_Image_Run (C); whitespace-only text in collapsed mode never reaches those, so it must not commit a pending margin here.

      case Style.White_Space is
         when WS_Pre | WS_Pre_Wrap | WS_Pre_Line =>
            Process_Pre_Text (C, Text, Href, Style);
         when others =>
            Process_Collapsed_Text (C, Text, Href, Style);
      end case;
   end Process_Text_Node;

   procedure Open_Inline
     (C           : in out Layout_Context;
      Style       : Resolved_Style;
      Outer_Style : Resolved_Style;
      Link        : String;
      Outer_Link  : String;
      Ends        : out Inline_Ends;
      Toggle      : Natural := 0;
      Element     : Natural := 0)
   is
      Flow : Flow_State renames C.Flow;
      Link_Node : Natural renames C.Link_Node;
      Open_Shift : Natural renames C.Open_Shift;
      X : Pixel_Type renames C.Flow.X;
      Current_Line_RTL : Boolean renames C.Flow.Current_Line_RTL;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Of_W    : constant Pixel_Type := Block_Width (C);
      Margin  : constant Edge_Pixels := Resolve_Margin_Edges (C, Style.Margin, Style, Of_W);
      Border  : constant Edge_Pixels := Border_Edges (C, Style);
      Padding : constant Edge_Pixels := Resolve_Box_Edges (C, Style.Padding, Style, Of_W);
      Drawn   : constant Boolean :=
        Style.Background_Color /= Default_Background
        or else Style.Background_Image /= Default_Background_Image
        or else Border /= Zero_Edges;
      Offsets : constant Boolean :=
        Margin.Left /= 0.0 or else Margin.Right /= 0.0
        or else Border.Left > 0.0 or else Border.Right > 0.0
        or else Padding.Left > 0.0 or else Padding.Right > 0.0;
      Linked  : constant Boolean :=
        Link'Length > 0 and then (Border /= Zero_Edges or else Padding /= Zero_Edges);
      --  On reordered lines its side edges move with its content, so it
      --  is a box whenever it has any.
      Boxed   : constant Boolean :=
        Drawn or else Toggle /= 0 or else Linked
        or else (Flow.Bidi_Block and then Offsets);
      Font_Line    : constant Line_Metrics := Line_Of (C, Style);
      Font_Ascent  : Pixel_Type renames Font_Line.Ascent;
      Font_Descent : Pixel_Type renames Font_Line.Descent;
      --  Its box is off the baseline as its text is.
      Box_Shift    : constant Pixel_Type :=
        Baseline_Shift (C, Style, Font_Ascent, Font_Descent);
      Box_Ascent   : constant Pixel_Type := Font_Ascent - Box_Shift;
      Box_Descent  : constant Pixel_Type := Font_Descent + Box_Shift;
      --  The line is laid out from its start and mirrored when rtl, so
      --  the start edges are the right ones there: once mirrored they
      --  sit at the right, as physical edges do.
      RTL           : constant Boolean := Current_Line_RTL;
      Margin_Start  : constant Pixel_Type := (if RTL then Margin.Right else Margin.Left);
      Border_Start  : constant Pixel_Type := (if RTL then Border.Right else Border.Left);
      Padding_Start : constant Pixel_Type := (if RTL then Padding.Right else Padding.Left);
   begin
      Ends := (Boxed       => Boxed,
               Margin_End  => (if RTL then Margin.Left else Margin.Right),
               Border_End  => (if RTL then Border.Left else Border.Right),
               Padding_End => (if RTL then Padding.Left else Padding.Right));
      if Drawn or else Offsets then
         --  A space before the element is outside its box.
         if Pending_Space and then Has_Line_Content (C) then
            Add_Text_Run (C, " ", Outer_Link, Outer_Style);
            Pending_Space := False;
            Flow.Ends_In_Space := True;
            Flow.Break_Next := Flow.Space_Breaks;
         end if;
         X := X + Margin_Start;
      end if;

      if Boxed then
         Flow.Open_Boxes.Append
           (Inline_Box'
              (Style   => Style,
               Drawn   => Drawn,
               Href    =>
                 (if Drawn or else Toggle /= 0 or else Linked
                  then To_Unbounded_String (Link) else Null_Unbounded_String),
               Node    => (if Toggle /= 0 and then Link'Length = 0 then Toggle else Link_Node),
               Toggles => Toggle /= 0 and then Link'Length = 0,
               Border  => Border,
               Padding => Padding,
               Ascent  => Box_Ascent,
               Descent => Box_Descent,
               Frag_X  => X,
               First   => True,
               Slot    => 0,
               Lead    => Margin_Start,
               Edge    => Border_Start + Padding_Start,
               Shift   => Open_Shift,
               Align   => Style.Vertical_Align,
               Margin  => Margin,
               Parent_RTL => Outer_Style.Direction = Dir_RTL,
               Layer   => C.Open_Layer,
               Own_Layer =>
                 Element /= 0 and then C.Open_Layer /= 0
                 and then C.Layers (C.Open_Layer).Element = Element,
               others  => <>));
         Reserve_Box_Slots (C);
      end if;
      X := X + Border_Start + Padding_Start;
   end Open_Inline;

   procedure Close_Inline (C : in out Layout_Context; Ends : Inline_Ends) is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      Boxed : Boolean renames Ends.Boxed;
   begin
      --  Its end edges start a fragment of their own on a line its
      --  content has not reached, after a block inside it.
      if Boxed and then Flow.Open_Boxes.Last_Element.Frag_X < 0.0
        and then Ends.Padding_End + Ends.Border_End > 0.0
      then
         Reserve_Box_Slots (C);
         Note_Run (C, X);
      end if;
      X := X + Ends.Padding_End + Ends.Border_End;
      if Boxed then
         declare
            B : constant Inline_Box := Flow.Open_Boxes.Last_Element;
         begin
            --  On a reordered line its end edges are on this line.
            if Flow.Bidi_Block and then B.Frag_X >= 0.0
              and then (not (not B.Has_Content and then B.Frag_X = X)
                        or else B.Margin.Left /= 0.0 or else B.Margin.Right /= 0.0)
            then
               Join_Line (C, Natural (Flow.Open_Boxes.Length));
               Flow.Line_Boxes.Reference (Flow.Open_Boxes.Last_Element.Line_Box).Has_End := True;
               --  Empty on this line, it may stand apart from the rest
               --  of the boxes around it: each keeps an item more.
               if B.Slot_Level < 0 then
                  for I in 1 .. Natural (Flow.Open_Boxes.Length) - 1 loop
                     declare
                        Outer : constant Inline_Box := Flow.Open_Boxes (I);
                     begin
                        if Outer.Drawn and then Outer.Line_Box /= 0
                          and then Natural (Flow.Line_Slots.Length) < Max_Bidi_Line_Slots
                        then
                           Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
                           Flow.Line_Slots.Append
                             (Line_Slot'(Owner => Outer.Line_Box,
                                         Slot  => Natural (Result.Items.Last_Index)));
                           Note_Box_Item (C, Outer, Natural (Result.Items.Last_Index));
                        end if;
                     end;
                  end loop;
               end if;
            end if;
            Flow.Open_Boxes.Delete_Last;
            --  An empty element without edges has nothing to draw: its
            --  item, the last one kept, goes.
            if not B.Has_Content and then B.Frag_X = X then
               if B.Slot > 0 and then B.Slot = Natural (Result.Items.Last_Index) then
                  Drop_Last_Item (C);
               end if;
            elsif B.Frag_X >= 0.0 then
               Flow.Line_Fragments.Append
                 (Box_Fragment'(Box => B, Slot => B.Slot, X1 => B.Frag_X, X2 => X,
                                Has_Left => B.First, Has_Right => True));
            end if;
         end;
      end if;
      X := X + Ends.Margin_End;
   end Close_Inline;

   procedure Lay_Out_Leaf
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String)
   is
      Self : Html_View renames C.View.all;
      Bidi_Source : Natural renames C.Bidi_Source;
      --  What With_Generated would answer: a leaf has nothing generated.
      Kind : constant Node_Kind := Self.Doc.Nodes (Node_Index).Kind;
   begin
      case Kind is
         when Text_Node =>
            declare
               Text : constant String := To_String (Self.Doc.Nodes (Node_Index).Text);
            begin
               Bidi_Source := Node_Index;
               Process_Text_Node (C, Text, Active_Link, Parent_Style);
               Bidi_Source := 0;
            exception
               when others =>
                  Bidi_Source := 0;
                  raise;
            end;
         when Element_Node =>
            Lay_Out_Break (C, Node_Index, Parent_Style);
      end case;
   end Lay_Out_Leaf;

   procedure Open_Block
     (C          : in out Layout_Context;
      E          : in out Element_State;
      Node_Index : Positive;
      As_Item    : Boolean)
   is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      Block_Def_H : Pixel_Type renames C.Block_Def_H;
      Block_Min_H : Pixel_Type renames C.Block_Min_H;
      List_Stack : List_Context_Vectors.Vector renames C.List_Stack;
      Y : Pixel_Type renames C.Flow.Y;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      N                 : Node renames E.N;
      Tag               : constant String := To_String (N.Tag_Name);
      Style             : Resolved_Style renames E.Style;
      Outer_Boxes       : Inline_Box_Vectors.Vector renames E.Outer_Boxes;
      Margin_Edges      : Edge_Pixels renames E.Margin_Edges;
      Padding_Edges     : Edge_Pixels renames E.Padding_Edges;
      Border_Px         : Edge_Pixels renames E.Border_Px;
      Inset_Edges       : Edge_Pixels renames E.Inset_Edges;
      Local_Container_W : Pixel_Type renames E.Local_Container_W;
      Outer_Left        : Pixel_Type renames E.Outer_Left;
      Outer_Right       : Pixel_Type renames E.Outer_Right;
      Decl_Box_H        : Pixel_Type renames E.Decl_Box_H;
      Min_Box_H         : Pixel_Type renames E.Min_Box_H;
      Max_Box_H         : Pixel_Type renames E.Max_Box_H;
   begin
      if Has_Line_Content (C) or else Pending_Space then
         New_Line (C);
      end if;

      --  vertical-align is not inherited in CSS: a
      --  block's content starts on the baseline.
      Style.Vertical_Align := VA_Baseline;

      Outer_Boxes := Flow.Open_Boxes;
      Flow.Open_Boxes.Clear;
      --  Boxes still empty here have kept items, the
      --  last ones, that nothing will fill.
      for K in reverse 1 .. Natural (Outer_Boxes.Length) loop
         if Outer_Boxes (K).Slot > 0
           and then Outer_Boxes (K).Slot = Natural (Result.Items.Last_Index)
         then
            Drop_Last_Item (C);
         end if;
      end loop;
      for B of Outer_Boxes loop
         if B.Frag_X >= 0.0 then
            B.First := False;
         end if;
         B.Frag_X := -1.0;
         B.Slot := 0;
         B.Line_Box := 0;
         B.Slot_Level := -1;
      end loop;
      Flow.Line_Boxes.Clear;
      Flow.Line_Slots.Clear;
      Flow.Line_Marks.Clear;

      if Tag = "ul" or else Tag = "ol" then
         declare
            Start : Integer := 1;
         begin
            if Tag = "ol"
              and then not Parse_Integer
                             (To_String (N.Attrs.Start_Attr), Start)
            then
               Start := 1;
            end if;
            List_Stack.Append
              (New_Item =>
                 List_Context'
                   (Node_Index  => Node_Index,
                    Ordered     => Tag = "ol",
                    Next_Number => Start));
         end;
         E.List_Context_Pushed := True;
      end if;

      --  A table cell has no margins.
      Margin_Edges :=
        (if Tag = "td" or else Tag = "th" then Zero_Edges
         else Resolve_Margin_Edges (C, Style.Margin, Style, Local_Container_W));
      Padding_Edges := Resolve_Box_Edges (C, Style.Padding, Style, Local_Container_W);
      Border_Px := Border_Edges (C, Style);
      --  Where borders collapse a table has no padding, and a table's
      --  grid draws its border; a cell is inset by half its collapsed
      --  borders, which its table draws (CSS 2.1 17.6.2).
      if Style.Border_Collapse = Collapse_Borders
        and then Style.Display in Table | Inline_Table
      then
         Padding_Edges := Zero_Edges;
         if Tag = "table" then
            Border_Px := Zero_Edges;
         end if;
      end if;
      if As_Item and then Node_Index = C.Collapsed_Cell then
         Border_Px := C.Collapsed_Edges;
         E.Collapsed := True;
      end if;
      Inset_Edges :=
        (Top    => Padding_Edges.Top + Border_Px.Top,
         Right  => Padding_Edges.Right + Border_Px.Right,
         Bottom => Padding_Edges.Bottom + Border_Px.Bottom,
         Left   => Padding_Edges.Left + Border_Px.Left);

      --  clear puts its border edge below the floats on
      --  the sides it names.
      if not As_Item then
         Clear_Floats (C, Style.Clear_Mode, Margin_Edges.Top);
      end if;

      --  A new context starts beside the floats at its
      --  top; Size_Block_Width below may move it lower.
      if E.New_Context and then not Adi.HTML_Floats.Is_Empty (Flow.Floats) then
         Adi.HTML_Floats.Free_Range
           (Flow.Floats,
            Y + Pending_With (C, Margin_Edges.Top), 1.0,
            E.Prev_Block_Left, E.Prev_Block_Right, Outer_Left, Outer_Right,
            C.View.all.Doc.Float_Steps);
         Outer_Right := Pixel_Type'Max (Outer_Left, Outer_Right);
      end if;

      declare
         Above_H  : constant Pixel_Type := Block_Def_H;
         Of_H     : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Def_H);
         Insets_H : constant Pixel_Type := Inset_Edges.Top + Inset_Edges.Bottom;
      begin
         Decl_Box_H :=
           (if As_Item and then Flow.Item_Auto_H then Pixel_Type'Last
            else Box_Px (C, Style.Height, Of_H, Style, Insets_H));
         Max_Box_H := Box_Px (C, Style.Max_Height, Of_H, Style, Insets_H);
         Min_Box_H := Box_Px (C, Style.Min_Height, Of_H, Style, Insets_H);
         if Min_Box_H = Pixel_Type'Last then
            Min_Box_H := 0.0;
         end if;
         Block_Min_H := Pixel_Type'Max (0.0, Min_Box_H - Insets_H);
         Block_Def_H :=
           (if Decl_Box_H = Pixel_Type'Last then -1.0
            else Pixel_Type'Max
                   (0.0,
                    Pixel_Type'Max
                      (Min_Box_H, Pixel_Type'Min (Decl_Box_H, Max_Box_H))
                    - Insets_H));
         C.Def_Is_Fill := False;
         --  Quirks mode, an automatic height in the flow (Quirks Mode
         --  Standard 3.5 to 3.7, as Chromium has them): html of display
         --  block, flow-root, flex or grid fills the initial containing
         --  block, and such a body html's content box, less their margins
         --  (Close_Block). A percentage height in a block, flow-root or
         --  flex one is of that height less its own margins, which a flex
         --  container does not lay its items out in; in a grid, whose items
         --  Chromium sizes in their stretched rows, it stays auto. An
         --  automatic block or flow-root passes the percentage base around
         --  it on.
         if Decl_Box_H = Pixel_Type'Last and then not As_Item
           and then C.View.all.Doc.Mode = Quirks
         then
            if (Node_Index = 1 or else Node_Index = C.View.all.Doc.Body_Element)
              and then Style.Display in Block | Flow_Root | Flex | Grid
              and then (Node_Index = 1 or else C.Root_Panel /= 0)
            then
               E.Fill_Root := Node_Index = 1;
               E.Fill_Bottom :=
                 (if Node_Index = 1 then Of_H - Margin_Edges.Bottom
                  else Result.Items (C.Root_Panel).Geometry.Y + C.Root_Inset_Top + Of_H);
               if Style.Display /= Grid then
                  Block_Def_H :=
                    Pixel_Type'Max
                      (0.0,
                       Pixel_Type'Max
                         (Min_Box_H,
                          Pixel_Type'Min
                            (Of_H - Margin_Edges.Top - Margin_Edges.Bottom, Max_Box_H))
                       - Insets_H);
                  C.Def_Is_Fill := True;
               end if;
            elsif Style.Display in Block | Flow_Root then
               Block_Def_H := Above_H;
               C.Def_Is_Fill := E.Prev_Def_Fill;
            end if;
         end if;
         --  An item given its border-box height (Item_Def_H) has that
         --  height, definite for its content (CSS Position 3 4.1).
         if As_Item and then Flow.Item_Def_H >= 0.0 then
            Block_Def_H := Pixel_Type'Max (0.0, Flow.Item_Def_H - Insets_H);
            Block_Min_H := 0.0;
         end if;

         if not As_Item then
            E.Height_Set :=
              Decl_Box_H /= Pixel_Type'Last
              or else Max_Box_H /= Pixel_Type'Last
              or else Min_Box_H > 0.0;
            --  A table without a width is as wide as
            --  its content, within the room it has,
            --  and none is narrower than its content's
            --  minimum: any element displayed as one,
            --  and not table markup displayed as a block.
            E.Measure_Table := Style.Display in Table | Inline_Table;
         end if;
      end;
   end Open_Block;

   procedure Place_Block
     (C          : in out Layout_Context;
      E          : in out Element_State;
      Node_Index : Positive;
      As_Item    : Boolean)
   is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      Last_Panel_Style : Resolved_Style renames C.Last_Panel_Style;
      Last_Panel_Handle : Resolved_Handle renames C.Last_Panel_Handle;
      Last_Panel_Valid : Boolean renames C.Last_Panel_Valid;
      Clips : Clip_Vectors.Vector renames C.Clips;
      Open_Clip : Natural renames C.Open_Clip;
      Masked : Node_Index_Vectors.Vector renames C.Masked;
      Containing : Containing_Vectors.Vector renames C.Containing;
      Open_Containing : Node_Index_Vectors.Vector renames C.Open_Containing;
      Canvas_Node : Natural renames C.Canvas_Node;
      Rel_DX : Pixel_Type renames C.Rel_DX;
      Rel_DY : Pixel_Type renames C.Rel_DY;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      Block_Right : Pixel_Type renames C.Flow.Block_Right;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Line_Base_H : Pixel_Type renames C.Flow.Line_Base_H;
      Line_Base_Ascent : Pixel_Type renames C.Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames C.Flow.Line_Base_Descent;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Ascent : Pixel_Type renames C.Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames C.Flow.Current_Line_Descent;
      Current_Line_Align : Text_Align_Value renames C.Flow.Current_Line_Align;
      Current_Line_RTL : Boolean renames C.Flow.Current_Line_RTL;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Pending_Tops : Pending_Top_Vectors.Vector renames C.Flow.Pending_Tops;
      N                 : Node renames E.N;
      Tag               : constant String := To_String (N.Tag_Name);
      Style             : Resolved_Style renames E.Style;
      Margin_Edges      : Edge_Pixels renames E.Margin_Edges;
      Border_Px         : Edge_Pixels renames E.Border_Px;
      Inset_Edges       : Edge_Pixels renames E.Inset_Edges;
      Local_Container_W : Pixel_Type renames E.Local_Container_W;
      Outer_Left        : Pixel_Type renames E.Outer_Left;
      Outer_Right       : Pixel_Type renames E.Outer_Right;
      Box_W_Set         : Boolean renames E.Box_W_Set;
      Box_W             : Pixel_Type renames E.Box_W;
      Block_Item_Index  : Natural renames E.Block_Item_Index;
      Block_Top_Y       : Pixel_Type renames E.Block_Top_Y;
      Block_Left_X      : Pixel_Type renames E.Block_Left_X;
      Panel_Width       : Pixel_Type renames E.Panel_Width;
      Marker          : List_Marker_Run := (Kind => No_Marker);
      Marker_W        : Pixel_Type := 0.0;
      Marker_H        : Pixel_Type := 0.0;
      Marker_Gap      : Pixel_Type := 0.0;
      Marker_Gutter   : Pixel_Type := 0.0;
      Ordered_Number  : Integer := 0;
      Outside         : Boolean := False;
      Summary_Of      : constant Natural :=
        (if Tag = "summary" then Details_Of_Summary (Self, Node_Index) else 0);
   begin
      if not As_Item then
         declare
            Given_Margins : constant Edge_Pixels := Margin_Edges;
         begin
            Size_Block_Width
              (C, Style, Outer_Right - Outer_Left,
               Local_Container_W, Inset_Edges.Left + Inset_Edges.Right,
               Margin_Edges, Box_W_Set, Box_W, E.Box_Claim, E.Box_Cap,
               E.Fit_Min, E.Fit_Max,
               Aligned_By (Self, Node_Index));
            --  Too wide for the room beside the
            --  floats: lower, where it fits.
            if E.New_Context and then Box_W_Set
              and then not Adi.HTML_Floats.Is_Empty (Flow.Floats)
              and then Box_W + Given_Margins.Left + Given_Margins.Right
                       > Outer_Right - Outer_Left + 0.5
            then
               declare
                  Top : constant Pixel_Type :=
                    Y + Pending_With (C, Given_Margins.Top);
                  Fit_Y : Pixel_Type;
               begin
                  Adi.HTML_Floats.Fit
                    (Flow.Floats,
                     Box_W + Given_Margins.Left + Given_Margins.Right, 1.0,
                     Top, E.Prev_Block_Left, E.Prev_Block_Right,
                     Fit_Y, Outer_Left, Outer_Right, C.View.all.Doc.Float_Steps);
                  Outer_Right := Pixel_Type'Max (Outer_Left, Outer_Right);
                  if Fit_Y > Top then
                     Flush_Pending_Margin (C);
                     Y := Fit_Y - Pixel_Type'Max (0.0, Given_Margins.Top);
                  end if;
                  Margin_Edges := Given_Margins;
                  Size_Block_Width
                    (C, Style, Outer_Right - Outer_Left,
                     Local_Container_W,
                     Inset_Edges.Left + Inset_Edges.Right,
                     Margin_Edges, Box_W_Set, Box_W, E.Box_Claim, E.Box_Cap,
               E.Fit_Min, E.Fit_Max,
                     Aligned_By (Self, Node_Index));
               end;
            end if;
         end;
      end if;

      --  Vertical margin collapsing. Defer the commit
      --  when there is no top padding/border so the
      --  parent's top margin can collapse-through with
      --  its first child's top margin (CSS spec).
      declare
         --  A formatting context of its own keeps its children's
         --  margins from collapsing with its own (CSS 2.1 8.3.1).
         Has_Top_Sep : constant Boolean :=
           As_Item or else E.Own_Context or else Inset_Edges.Top > 0.0;
         Combined : constant Pixel_Type := Pending_With (C, Margin_Edges.Top);
      begin
         Collapse_Into (C, Margin_Edges.Top);
         Block_Top_Y := Y + Combined;
         Block_Left_X := Outer_Left + Margin_Edges.Left;
         Panel_Width :=
           (if Box_W_Set then Box_W
            else Pixel_Type'Max
                   (0.0,
                    (Outer_Right - Outer_Left)
                    - Margin_Edges.Left - Margin_Edges.Right));

         declare
            It : Item :=
              Make_Panel
                (Any_Part,
                 (X      => Block_Left_X,
                  Y      => Block_Top_Y,
                  Width  => Panel_Width,
                  Height => 0.0),
                 0);
            Box_Style : Resolved_Style :=
              Panel_Style (Style, (if E.Collapsed then Zero_Edges else Border_Px));
         begin
            --  Its background is the canvas's.
            if Node_Index = Canvas_Node then
               Box_Style.Background_Color := Default_Background;
               Box_Style.Background_Image := Default_Background_Image;
            end if;
            It.Has_Style_Override := True;
            if not Last_Panel_Valid or else Box_Style /= Last_Panel_Style then
               Last_Panel_Style := Box_Style;
               Last_Panel_Handle := Intern_Used (Box_Style);
               Last_Panel_Valid := True;
            end if;
            It.Style_Override := Last_Panel_Handle;
            Result.Items.Append (It);
            Block_Item_Index := Natural (Result.Items.Last_Index);
            if Node_Index = 1 then
               C.Root_Panel := Block_Item_Index;
               C.Root_Inset_Top := Inset_Edges.Top;
            end if;
            if Style.Mask_Image.Kind = Url_Image then
               Result.Items.Append
                 (Make_Image (Any_Part, (0.0, 0.0, 0.0, 0.0),
                              Adi.Image.Null_Image_Handle, 1));
               Masked.Append (Block_Item_Index);
            end if;
            --  Its own background, which paints beneath its negative
            --  levels.
            if E.Layer > 0 then
               for K in Block_Item_Index .. Natural (Result.Items.Length) loop
                  C.Owned.Append (Owned_Item'(Item => K, Layer => E.Layer, Background => True));
               end loop;
            end if;
            --  A sized fallback box clips its alt text, its layout as
            --  it was (Replaced.Classify).
            if Overflow_Clips (Style.Overflow_X)
              or else Overflow_Clips (Style.Overflow_Y)
              or else E.Replaced.Clip
            then
               Clips.Append
                 (Clip_Entry'
                    (Panel      => Block_Item_Index,
                     Border     => (if E.Replaced.Clip then Inset_Edges else Border_Px),
                     Clip_X     => E.Replaced.Clip or else Overflow_Clips (Style.Overflow_X),
                     Clip_Y     => E.Replaced.Clip or else Overflow_Clips (Style.Overflow_Y),
                     First_Item => Block_Item_Index + 1,
                     First_Link => Natural (Result.Links.Length) + 1,
                     Parent     => Open_Clip,
                     others     => <>));
               E.Clip_Index := Natural (Clips.Last_Index);
               Open_Clip := E.Clip_Index;
            end if;
            if Style.Position /= Static then
               Containing.Append
                 (Containing_Block'
                    (Panel  => Block_Item_Index,
                     Border => Border_Px,
                     DX     => Rel_DX,
                     DY     => Rel_DY,
                     RTL    => Style.Direction = Dir_RTL,
                     Clip   => Open_Clip));
               E.Containing_Index := Natural (Containing.Last_Index);
               Open_Containing.Append (E.Containing_Index);
            end if;
         end;

         if Has_Top_Sep then
            Flush_Pending_Margin (C);
            Y := Block_Top_Y + Inset_Edges.Top;
         else
            Pending_Tops.Append (Positive (Block_Item_Index));
            --  Y stays put; first content commits via
            --  Flush_Pending_Margin (C) and the panel's Y
            --  is rewritten to the committed Y at that
            --  point.
         end if;
      end;

      Block_Left := Outer_Left + Margin_Edges.Left + Inset_Edges.Left;
      Block_Right :=
        (if Box_W_Set then Block_Left_X + Box_W - Inset_Edges.Right
         else Outer_Right - Margin_Edges.Right - Inset_Edges.Right);
      Flow.Right_Inset :=
        E.Prev_Right_Inset + Margin_Edges.Right + Inset_Edges.Right;
      --  Measured, what its content reaches is capped; Close_Block
      --  caps it and puts back what came before.
      if E.Box_Cap /= Pixel_Type'Last then
         E.Outer_Extent := Flow.Extent;
         Flow.Extent := Block_Left_X;
      end if;
      if Block_Right < Block_Left then
         Block_Right := Block_Left;
      end if;

      X := Line_Start (C);
      Current_Line_Align := Style.Text_Align;
      Current_Line_RTL := Style.Direction = Dir_RTL;
      --  A block whose children are its inline content has it read for
      --  bidi before its marker goes on its first line; a flex, grid or
      --  table container's lines are not reordered.
      if Style.Display in Flex | Inline_Flex | Grid | Inline_Grid
        or else N.Tag_Name = "table"
      then
         Flow.Bidi_Block := False;
         Flow.Bidi_Para := (if Style.Direction = Dir_RTL then 1 else 0);
         Flow.Space_Level := Flow.Bidi_Para;
      else
         Prepare_Bidi (C, Node_Index, N, Style);
      end if;

      declare
         Line : constant Line_Metrics := Line_Of (C, Style);
      begin
         Line_Base_H := Pixel_Type'Max (1.0, Line.Height);
         Line_Base_Ascent := Pixel_Type'Max (1.0, Line.Ascent);
         Line_Base_Descent := Pixel_Type'Max (0.0, Line.Descent);
      end;
      Current_Line_H := Line_Base_H;
      Current_Line_Ascent := Line_Base_Ascent;
      Current_Line_Descent := Line_Base_Descent;
      Pending_Space := False;

      --  A shown summary answers clicks over its box, and, laid out
      --  as a block, has a marker as a list item does.
      if Summary_Of /= 0 then
         Result.Links.Append
           (Link_Fragment'(Geometry => (0.0, 0.0, 0.0, 0.0),
                           Href     => Null_Unbounded_String,
                           Node     => Node_Index,
                           Hidden   => Is_Unseen (Style)));
         E.Toggle_Link := Natural (Result.Links.Last_Index);
      end if;

      --  An li of an atomic inline display is no list item.
      if (Tag = "li" and then not Is_Atomic_Display (Style))
        or else (Summary_Of /= 0 and then Style.Display in Block | Flow_Root)
      then
         if Tag = "li" then
            Ordered_Number := Resolve_List_Item_Number (C, Node_Index, N.Attrs);
            Resolve_List_Marker
              (C, Style,
               Ordered_Number,
               Marker,
               Marker_W,
               Marker_H);
            Outside := Style.List_Style_Position = List_Outside;
         else
            Resolve_Summary_Marker
              (C, Node_Index, Summary_Of, Style, Marker, Marker_W, Marker_H, Outside);
         end if;

         if Marker.Kind /= No_Marker then
            Marker_Gap := Pixel_Type'Max (4.0, Local_Font_Size_Px (C, Style) * 0.35);

            if Outside then
               --  The gutter is on the item's start side: the right
               --  in rtl.
               Marker_Gutter := Marker_W + Marker_Gap;
               if Style.Direction = Dir_RTL then
                  Block_Right := Block_Right - Marker_Gutter;
                  if Block_Right < Block_Left then
                     Block_Left := Block_Right;
                  end if;
               else
                  Block_Left := Block_Left + Marker_Gutter;
                  if Block_Right < Block_Left then
                     Block_Right := Block_Left;
                  end if;
               end if;

               X := Line_Start (C);
               Flow.Pending_Markers.Append
                 (Pending_Marker'
                    (Marker => Marker,
                     Width  => Marker_W,
                     Height => Marker_H,
                     Gap    => Marker_Gap,
                     Left   =>
                       (if Style.Direction = Dir_RTL then Block_Right else Block_Left),
                     Style  => Style));
            else
               Add_Inside_Marker_Run
                 (C, Marker,
                  Marker_W,
                  Marker_H,
                  Marker_Gap,
                  Style);
            end if;
         end if;
      end if;

      if E.New_Context then
         Adi.HTML_Floats.Move (E.Outer_Floats, Flow.Floats);
      end if;
   end Place_Block;

   --  Quirks mode: html, or body, filled to E.Fill_Bottom (Open_Block),
   --  body less the bottom margin it collapses with, its top committed
   --  first; the margins inside a body that holds none still collapse
   --  through it. What it took, and html's bottom without it, are kept
   --  for the document's measured height.
   procedure Fill_Box
     (C       : in out Layout_Context;
      E       : in out Element_State;
      As_Item : Boolean)
   with No_Inline;

   procedure Fill_Box
     (C       : in out Layout_Context;
      E       : in out Element_State;
      As_Item : Boolean)
   is
      Result : Document_Layout renames C.Result.all;
      Flow   : Flow_State renames C.Flow;
      Y      : Pixel_Type renames C.Flow.Y;
      Holds  : constant Boolean :=
        E.Box_Closed or else As_Item or else E.Own_Context or else E.Inset_Edges.Bottom > 0.0;
      Top_Pending : constant Boolean :=
        (for some K of Flow.Pending_Tops => K = E.Block_Item_Index);
   begin
      if Holds or else Top_Pending then
         Flush_Pending_Margin (C);
      end if;
      declare
         Top    : constant Pixel_Type :=
           Result.Items.Reference (Positive (E.Block_Item_Index)).Geometry.Y;
         Before : constant Pixel_Type := Y;
         Target : Pixel_Type :=
           (if E.Fill_Root then E.Fill_Bottom
            else E.Fill_Bottom
                 - (if Holds then E.Margin_Edges.Bottom
                    else Pending_With (C, E.Margin_Edges.Bottom)));
      begin
         if E.Max_Box_H /= Pixel_Type'Last then
            Target := Pixel_Type'Min (Target, Top + E.Max_Box_H);
         end if;
         Y := Pixel_Type'Max (Y, Target - E.Inset_Edges.Bottom);
         C.Filled_Panels.Append (E.Block_Item_Index);
         if not E.Fill_Root then
            C.Body_Fill_Extra := Y - Before;
         else
            C.Unfilled_Bottom :=
              Pixel_Type'Max
                (Before - C.Body_Fill_Extra, Top + E.Min_Box_H - E.Inset_Edges.Bottom)
              + E.Inset_Edges.Bottom + Pixel_Type'Max (0.0, E.Margin_Edges.Bottom);
         end if;
      end;
   end Fill_Box;

   procedure Close_Block
     (C       : in out Layout_Context;
      E       : in out Element_State;
      As_Item : Boolean)
   is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      Clips : Clip_Vectors.Vector renames C.Clips;
      Open_Clip : Natural renames C.Open_Clip;
      Block_Def_H : Pixel_Type renames C.Block_Def_H;
      Block_Min_H : Pixel_Type renames C.Block_Min_H;
      List_Stack : List_Context_Vectors.Vector renames C.List_Stack;
      Open_Containing : Node_Index_Vectors.Vector renames C.Open_Containing;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      Block_Right : Pixel_Type renames C.Flow.Block_Right;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Line_Base_H : Pixel_Type renames C.Flow.Line_Base_H;
      Line_Base_Ascent : Pixel_Type renames C.Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames C.Flow.Line_Base_Descent;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Ascent : Pixel_Type renames C.Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames C.Flow.Current_Line_Descent;
      Current_Line_Align : Text_Align_Value renames C.Flow.Current_Line_Align;
      Current_Line_RTL : Boolean renames C.Flow.Current_Line_RTL;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Margin_Edges     : Edge_Pixels renames E.Margin_Edges;
      Inset_Edges      : Edge_Pixels renames E.Inset_Edges;
      Box_W_Set        : Boolean renames E.Box_W_Set;
      Box_W            : Pixel_Type renames E.Box_W;
      Decl_Box_H       : Pixel_Type renames E.Decl_Box_H;
      Min_Box_H        : Pixel_Type renames E.Min_Box_H;
      Max_Box_H        : Pixel_Type renames E.Max_Box_H;
      Box_Closed       : Boolean renames E.Box_Closed;
      Block_Item_Index : Natural renames E.Block_Item_Index;
      Block_Left_X     : Pixel_Type renames E.Block_Left_X;
      Panel_Width      : Pixel_Type renames E.Panel_Width;
      Clip_Index       : Natural renames E.Clip_Index;
      Prev_Right_Inset : Pixel_Type renames E.Prev_Right_Inset;
   begin
      --  An item with no content of its own still
      --  shows its marker.
      if (E.N.Tag_Name = "li" or else E.Toggle_Link /= 0)
        and then not Flow.Pending_Markers.Is_Empty
      then
         Place_Pending_Markers (C);
      end if;

      if Has_Line_Content (C) or else Pending_Space then
         New_Line (C);
      end if;

      if E.List_Context_Pushed
        and then Natural (List_Stack.Length) > 0
      then
         List_Stack.Delete_Last;
      end if;

      --  A context of its own grows to hold its floats,
      --  and the floats around it are back.
      if E.New_Context or else As_Item then
         declare
            Floats_End : constant Pixel_Type :=
              Adi.HTML_Floats.Bottom (Flow.Floats, Y);
         begin
            if Floats_End > Y then
               Flush_Pending_Margin (C);
               Y := Pixel_Type'Max (Y, Floats_End);
            end if;
         end;
      end if;
      if E.New_Context then
         Adi.HTML_Floats.Move (Flow.Floats, E.Outer_Floats);
      end if;

      --  A declared height or a height limit: the automatic height
      --  first, then the limits (CSS 2.1 10.6.3, 10.7). The last child's
      --  bottom margin is in the automatic height where it cannot
      --  collapse with the box's own (8.3.1): a declared height, a
      --  formatting context of its own, an item, bottom padding or
      --  border. Otherwise it collapses through, unless the limits change
      --  the height: the box is then closed, what is inside staying
      --  inside, as Chromium has it.
      if E.Height_Set then
         declare
            Holds : constant Boolean :=
              Decl_Box_H /= Pixel_Type'Last or else As_Item or else E.Own_Context
              or else Inset_Edges.Bottom > 0.0;
         begin
            if Holds then
               Flush_Pending_Margin (C);
            end if;
            declare
               Top : constant Pixel_Type :=
                 Result.Items.Reference (Positive (Block_Item_Index)).Geometry.Y;
               Auto_H : constant Pixel_Type :=
                 Pixel_Type'Max (Y, Top + Inset_Edges.Top) - Top
                 + Inset_Edges.Bottom;
               H : Pixel_Type :=
                 (if Decl_Box_H /= Pixel_Type'Last then Decl_Box_H else Auto_H);
            begin
               H := Pixel_Type'Min (H, Max_Box_H);
               H := Pixel_Type'Max (H, Min_Box_H);
               H := Pixel_Type'Max (H, Inset_Edges.Top + Inset_Edges.Bottom);
               --  A table is no shorter than its content (CSS 2.1
               --  17.5.3), its rows grown to its height and its captions.
               if E.Style.Display in Table | Inline_Table then
                  H := Pixel_Type'Max (H, Auto_H);
               end if;
               Box_Closed := Holds or else H /= Auto_H;
               if Box_Closed then
                  Flush_Pending_Margin (C);
                  declare
                     Final_Top : constant Pixel_Type :=
                       Result.Items.Reference
                         (Positive (Block_Item_Index)).Geometry.Y;
                  begin
                     Y := Final_Top + H - Inset_Edges.Bottom;
                  end;
               end if;
            end;
         end;
      end if;

      if E.Fill_Bottom >= 0.0 then
         Fill_Box (C, E, As_Item);
      end if;

      declare
         Has_Bot_Sep : constant Boolean :=
           As_Item or else E.Own_Context or else Box_Closed or else Inset_Edges.Bottom > 0.0;
      begin
         if Has_Bot_Sep then
            --  Bottom padding/border anchors the box;
            --  flush any descendant pending margin
            --  and then add our padding.
            Flush_Pending_Margin (C);
            Y := Y + Inset_Edges.Bottom;
            Set_Pending (C, Margin_Edges.Bottom);
         else
            --  No bottom separation: collapse-through.
            --  Our bottom margin merges with whatever
            --  the last child deferred.
            Collapse_Into (C, Margin_Edges.Bottom);
         end if;
      end;

      if Block_Item_Index > 0 then
         declare
            --  Re-read panel Y in case Flush_Pending_Margin (C)
            --  moved it after this block was added.
            Final_Top : constant Pixel_Type :=
              Result.Items.Reference
                (Positive (Block_Item_Index)).Geometry.Y;
            Block_Bottom_Y : constant Pixel_Type := Y;
            Box : constant Rectangle :=
              (X      => Block_Left_X,
               Y      => Final_Top,
               Width  => Panel_Width,
               Height => Pixel_Type'Max (0.0, Block_Bottom_Y - Final_Top));
         begin
            Result.Items.Reference (Positive (Block_Item_Index)).Geometry := Box;
            if E.Toggle_Link in 1 .. Natural (Result.Links.Length) then
               Result.Links.Reference (E.Toggle_Link).Geometry := Box;
            end if;
         end;
      end if;

      if E.Containing_Index > 0 then
         Open_Containing.Delete_Last;
      end if;
      if Clip_Index > 0 then
         Clips.Reference (Clip_Index).Last_Item := Natural (Result.Items.Length);
         Clips.Reference (Clip_Index).Last_Link := Natural (Result.Links.Length);
         Open_Clip := Clips (Clip_Index).Parent;
      end if;

      if E.Box_Cap /= Pixel_Type'Last then
         Flow.Extent :=
           Pixel_Type'Max
             (E.Outer_Extent,
              Pixel_Type'Min
                (Flow.Extent,
                 Block_Left_X + E.Box_Cap + Margin_Edges.Right + Prev_Right_Inset));
      end if;

      --  An empty block still spans its own insets, and
      --  a sized one what its width claims.
      Flow.Extent :=
        Pixel_Type'Max (Flow.Extent, Block_Left + Flow.Right_Inset);
      if E.Box_Claim >= 0.0 then
         Flow.Extent :=
           Pixel_Type'Max
             (Flow.Extent,
              Block_Left_X + E.Box_Claim + Margin_Edges.Right + Prev_Right_Inset);
      end if;
      Flow.Right_Inset := Prev_Right_Inset;
      Block_Def_H := E.Prev_Def_H;
      C.Def_Is_Fill := E.Prev_Def_Fill;
      Block_Min_H := E.Prev_Min_H;
      Flow.Open_Boxes := E.Outer_Boxes;
      Clear_Line_Boxes (C);

      Block_Left := E.Prev_Block_Left;
      Block_Right := E.Prev_Block_Right;
      Current_Line_Align := E.Prev_Line_Align;
      Current_Line_RTL := E.Prev_Line_RTL;
      Flow.Bidi_Block := E.Prev_Bidi_Block;
      Flow.Bidi_Para := E.Prev_Bidi_Para;

      Line_Base_H := E.Prev_Base_H;
      Line_Base_Ascent := E.Prev_Base_Ascent;
      Line_Base_Descent := E.Prev_Base_Descent;
      Current_Line_H := Line_Base_H;
      Current_Line_Ascent := Line_Base_Ascent;
      Current_Line_Descent := Line_Base_Descent;
      X := Line_Start (C);
      Pending_Space := False;
   end Close_Block;

   procedure Begin_Element
     (C            : in out Layout_Context;
      E            : in out Element_State;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String;
      As_Item      : Boolean)
   is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      Link_Node : Natural renames C.Link_Node;
      Shifts : Shift_Vectors.Vector renames C.Shifts;
      Open_Shift : Natural renames C.Open_Shift;
      Block_Def_H : Pixel_Type renames C.Block_Def_H;
      Block_Min_H : Pixel_Type renames C.Block_Min_H;
      Captionless : Natural renames C.Captionless;
      Rel_DX : Pixel_Type renames C.Rel_DX;
      Rel_DY : Pixel_Type renames C.Rel_DY;
      Item_Style : Style_Ref renames C.Item_Style;
      Item_Style_For : Natural renames C.Item_Style_For;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      Block_Right : Pixel_Type renames C.Flow.Block_Right;
      Line_Base_H : Pixel_Type renames C.Flow.Line_Base_H;
      Line_Base_Ascent : Pixel_Type renames C.Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames C.Flow.Line_Base_Descent;
      Current_Line_Align : Text_Align_Value renames C.Flow.Current_Line_Align;
      Current_Line_RTL : Boolean renames C.Flow.Current_Line_RTL;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      N     : Node renames E.N;
      Style : Resolved_Style renames E.Style;
   begin
      --  What With_Generated answers when no rule makes a ::before or
      --  an ::after and no details element hides its content.
      if Self.Doc.Has_Pseudo_Rules or else not Self.Doc.Details.Is_Empty then
         N := With_Generated (Self, Node_Index);
      else
         Copy_Node (Self, Node_Index, N);
      end if;
      declare
         Tag : constant String := To_String (N.Tag_Name);
         --  An item's style is known; and its rules are read only to
         --  tell a block from an inline, which an item is not asked.
         Known : constant Boolean := As_Item and then Node_Index = Item_Style_For;
         Display_Set : Boolean := False;
      begin
         if Known then
            Style := Item_Style.all;
         else
            Ensure_Cascade (Self, Node_Index);
            --  Read in place: nothing here changes the cascades.
            Style := Resolve_Element_Style (Self, Node_Index, Parent_Style, True);
            Display_Set := Cascaded (Self, Node_Index, Prop_Display) = Valued;
            Cascade_Font_Size (C, Style, Parent_Style);
            --  html lays body out in body's direction (Layout_Document).
            if Node_Index = 1 then
               Style.Direction := C.Root_Direction;
            end if;
         end if;
         if Style.Direction = Dir_RTL then
            Self.Doc.Bidi_RTL_Seen := True;
         end if;
         E.Replaced := (others => <>);
         if (Tag = "img" or else Tag = "svg")
           and then Style.Display not in Display_None | Display_Contents
         then
            Classify_Element (C, E, Node_Index, As_Item);
         end if;
         E.Link_Href :=
           (if Tag = "a" then N.Attrs.Href_Attr else To_Unbounded_String (Active_Link));
         E.Outer_Link_Node := Link_Node;
         E.Rel_Shift := 0;
         if Tag = "a" then
            Link_Node := Node_Index;
         end if;
         --  Keep separator space preceding a link outside the link run
         --  so underline/click hit regions do not extend into that
         --  left-side collapsed gap.
         if Tag = "a" and then Pending_Space and then Has_Line_Content (C) then
            Add_Text_Run (C, " ", "", Parent_Style);
            Pending_Space := False;
            Flow.Break_Next := Flow.Space_Breaks;
         end if;

         --  An element of display: contents makes no box: its
         --  children are laid out in its place.
         if Style.Display = Display_Contents then
            E.Step := Step_Contents;
            return;
         end if;

         if Style.Display /= Display_None
           and then Style.Position in Absolute | Fixed
           and then not As_Item
         then
            Enqueue_Absolute
              (C, Node_Index, Parent_Style, Active_Link,
               Block_Level => Is_Block_Element (Tag, Display_Set, Style),
               Fixed       => Style.Position = Fixed);
            E.Step := Step_Done;
            return;
         end if;

         --  A float leaves the flow, which goes on beside it. A
         --  flex or grid item does not float.
         if Style.Display /= Display_None
           and then Style.Float_Mode /= Float_None
           and then not As_Item
         then
            E.Step := Step_Float;
            return;
         end if;

         --  An atomic inline lays out in a flow of its own, which its
         --  item's Begin_Element opens, its relative offset among it.
         if not As_Item
           and then (Is_Atomic_Inline (Tag, Display_Set, Style)
                     or else (E.Replaced.Mode = Fallback and then Is_Atomic_Display (Style)))
         then
            E.Step := Step_Atomic;
            return;
         end if;

         --  A relatively positioned element lays out where it
         --  would, then moves by its offset with all it holds.
         if Style.Position = Relative then
            declare
               Font : constant Pixel_Type := Local_Font_Size_Px (C, Style);
               Of_W : constant Pixel_Type := Block_Width (C);
               Of_H : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Def_H);
               function Px (V : Inset_Value; Of_Size : Pixel_Type) return Pixel_Type is
                 (if V.Kind = Fixed
                    and then (not Adi.CSS_Calc.Has_Percent (V.Length) or else Of_Size > 0.0)
                  then Local_Length_To_Px (C, V.Length, Of_Size, Font)
                  else 0.0);
            begin
               Shifts.Append
                 (Shift_Entry'
                    (DX         =>
                       (if Style.Left.Kind = Fixed then Px (Style.Left, Of_W)
                        else -Px (Style.Right, Of_W)),
                     DY         =>
                       (if Style.Top.Kind = Fixed then Px (Style.Top, Of_H)
                        else -Px (Style.Bottom, Of_H)),
                     First_Item => Natural (Result.Items.Length) + 1,
                     First_Link => Natural (Result.Links.Length) + 1,
                     Parent     => Open_Shift,
                     others     => <>));
               E.Rel_Shift := Natural (Shifts.Last_Index);
               Open_Shift := E.Rel_Shift;
               Rel_DX := Rel_DX + Shifts (E.Rel_Shift).DX;
               Rel_DY := Rel_DY + Shifts (E.Rel_Shift).DY;
            end;
         end if;

         if Style.Display /= Display_None then
            Open_Layer (C, Node_Index, Style, Parent_Style, As_Item, E.Layer, E.Outer_Layer);
         end if;

         --  A caption of the table being measured for its widest
         --  content does not widen it.
         if Style.Display = Display_None
           or else (Style.Display = Table_Caption
                    and then Captionless /= 0 and then N.Parent = Captionless)
         then
            null;

         elsif E.Replaced.Mode = Picture then
            Lay_Out_Replaced (C, E, Node_Index, As_Item);

         elsif Tag = "hr" then
            Note_Text_Break (C, Node_Index, Block_Break);
            Add_Horizontal_Rule (C, Style, Aligned_By (Self, Node_Index));

         else
            --  A flex or grid item is a block whatever its tag,
            --  and its margins do not collapse with what is
            --  inside it.
            E.Step := Step_Box;
            --  An img's fallback box not on a line is a block.
            E.Block_Flow :=
              As_Item or else E.Replaced.Mode = Fallback
              or else Is_Block_Element (Tag, Display_Set, Style);
            E.Prev_Right_Inset := Flow.Right_Inset;
            E.Prev_Base_H := Line_Base_H;
            E.Prev_Base_Ascent := Line_Base_Ascent;
            E.Prev_Base_Descent := Line_Base_Descent;
            E.Prev_Block_Left := Block_Left;
            E.Prev_Block_Right := Block_Right;
            E.Outer_Left := Block_Left;
            E.Outer_Right := Block_Right;
            --  The root holds a formatting context of its own.
            E.Own_Context :=
              not As_Item
              and then (Node_Index = 1
                        or else Is_Scroll_Container (Style.Overflow_X)
                        or else Is_Scroll_Container (Style.Overflow_Y)
                        or else Style.Display in Flow_Root | Flex | Inline_Flex | Grid | Inline_Grid
                                               | Table | Inline_Table);
            E.New_Context := not As_Item and then E.Own_Context;
            E.Prev_Line_Align := Current_Line_Align;
            E.Prev_Line_RTL := Current_Line_RTL;
            E.Prev_Bidi_Block := Flow.Bidi_Block;
            E.Prev_Bidi_Para := Flow.Bidi_Para;
            E.Local_Container_W :=
              (if As_Item and then Flow.Item_Base >= 0.0
               then Flow.Item_Base else Block_Width (C));
            E.Prev_Def_H := Block_Def_H;
            E.Prev_Def_Fill := C.Def_Is_Fill;
            E.Prev_Min_H := Block_Min_H;
            if E.Block_Flow then
               Note_Text_Break
                 (C, Node_Index, (if Tag = "p" then Paragraph_Break else Block_Break));
               Open_Block (C, E, Node_Index, As_Item);
            end if;
         end if;
      end;
   end Begin_Element;

   procedure End_Element (C : in out Layout_Context; E : in out Element_State) is
      Result : Document_Layout renames C.Result.all;
      Link_Node : Natural renames C.Link_Node;
      Shifts : Shift_Vectors.Vector renames C.Shifts;
      Open_Shift : Natural renames C.Open_Shift;
      Rel_DX : Pixel_Type renames C.Rel_DX;
      Rel_DY : Pixel_Type renames C.Rel_DY;
   begin
      if E.Layer > 0 then
         Close_Layer (C, E.Layer, E.Outer_Layer);
      end if;
      if E.Rel_Shift > 0 then
         declare
            S : Shift_Entry renames Shifts.Reference (E.Rel_Shift);
         begin
            S.Last_Item := Natural (Result.Items.Length);
            S.Last_Link := Natural (Result.Links.Length);
            S.Closed := True;
            Open_Shift := S.Parent;
            Rel_DX := Rel_DX - S.DX;
            Rel_DY := Rel_DY - S.DY;
         end;
      end if;
      Link_Node := E.Outer_Link_Node;
   end End_Element;

   function Is_Leaf (C : Layout_Context; Node_Index : Positive) return Boolean is
     (C.View.all.Doc.Nodes (Node_Index).Kind = Text_Node
      or else C.View.all.Doc.Nodes (Node_Index).Tag_Name = "br");

   procedure Size_Own_Box
     (C            : in out Layout_Context;
      Src          : Item_Source;
      N            : Node;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Flow_M, M    : Edge_Pixels;
      CB_W         : Pixel_Type;
      Pct_Base     : Pixel_Type;
      Content_H    : Boolean;
      W, H         : out Pixel_Type;
      Replaced     : Replaced_Box := (others => <>))
   is
      None : constant Pixel_Type := Pixel_Type'Last;
      Of_H : constant Pixel_Type := Pixel_Type'Max (0.0, C.Block_Def_H);
      Is_Table : constant Boolean := Style.Display in Table | Inline_Table;
      Edges : constant Edge_Pixels := Box_Insets (C, Style, Pct_Base);
      Lo, Decl_H : Pixel_Type;
      Min_C, Max_C : Pixel_Type := 0.0;
   begin
      W := Box_Px (C, Style.Width, Pct_Base, Style, Across (Edges));
      --  A table is measured whatever its width: none is narrower than
      --  its content (CSS 2.1 17.5.2.2).
      if Is_Table then
         Table_Content_Widths
           (C, N, Src, Parent_Style, Flow_M, Pct_Base, Min_C, Max_C);
      elsif W = None and then Replaced.Mode = Fallback then
         Fallback_Widths
           (C, Src.Element, Replaced.Content, Style, Across (Edges), Pct_Base, Min_C, Max_C);
      elsif W = None then
         Content_Widths (C, N, Src, Parent_Style, Flow_M, Pct_Base, Min_C, Max_C);
      end if;
      if W = None then
         W := Pixel_Type'Min
           (Max_C, Pixel_Type'Max (Min_C, CB_W - M.Left - M.Right));
      end if;
      W := Pixel_Type'Min (W, Box_Px (C, Style.Max_Width, Pct_Base, Style, Across (Edges)));
      Lo := Box_Px (C, Style.Min_Width, Pct_Base, Style, Across (Edges));
      if Lo /= None then
         W := Pixel_Type'Max (W, Lo);
      end if;
      if Is_Table then
         W := Pixel_Type'Max (W, Min_C);
      end if;
      W := Pixel_Type'Max (Across (Edges), W);

      Decl_H := Box_Px (C, Style.Height, Of_H, Style, Down (Edges));
      if Decl_H /= None or else Content_H then
         H := Height_Within
           (C, Style,
            (if Decl_H /= None then Decl_H
             else Height_At (C, N, Src, Parent_Style, Flow_M, Pct_Base, W)),
            Down (Edges));
         --  A table is no shorter than its content (CSS 2.1 17.5.3).
         if Is_Table and then Content_H then
            H := Pixel_Type'Max
              (H, Height_At (C, N, Src, Parent_Style, Flow_M, Pct_Base, W));
         end if;
      else
         --  Its content not laid out, it stands for no height but its
         --  min-height's until it is.
         Lo := Box_Px (C, Style.Min_Height, Of_H, Style, Down (Edges));
         H := (if Lo = None then 0.0 else Lo);
      end if;
   end Size_Own_Box;

   function Height_Within
     (C : Layout_Context; Style : Resolved_Style; H : Pixel_Type; Edges : Pixel_Type)
      return Pixel_Type
   is
      Of_H : constant Pixel_Type := Pixel_Type'Max (0.0, C.Block_Def_H);
   begin
      return Pixel_Type'Max
        (Minimum_Px (C, Style.Min_Height, Of_H, Style, Edges),
         Pixel_Type'Min (H, Box_Px (C, Style.Max_Height, Of_H, Style, Edges)));
   end Height_Within;

   procedure Prepare_Atomic
     (C          : in out Layout_Context;
      E          : in out Element_State;
      Node_Index : Positive)
   is
      A      : Atomic_Inline renames E.Atomic;
      Normal : constant Boolean := C.Flow.Sizing = Normal_Sizing;
   begin
      A.Src := (Element => Node_Index, First => 1, Last => 1, others => <>);
      A.CB_W := Block_Width (C);
      A.Pct_Base := (if Normal then A.CB_W else 0.0);
      A.Margin := Resolve_Margin_Edges (C, E.Style.Margin, E.Style, A.Pct_Base);
      --  Measured, only its width counts: its content is not laid out.
      --  Laid out, its content's height is known once it is.
      A.Content := Normal;
   end Prepare_Atomic;

   procedure Open_Atomic
     (C            : in out Layout_Context;
      E            : in out Element_State;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Link         : String)
   is
      Result : Document_Layout renames C.Result.all;
      A      : Atomic_Inline renames E.Atomic;
      Style  : Resolved_Style renames E.Style;
   begin
      Open_Atomic_Run
        (C, A, Node_Index,
         Outer_W     => A.Margin.Left + A.W + A.Margin.Right,
         Outer_H     => A.Margin.Top + A.H + A.Margin.Bottom,
         Wraps       => Wrap_Allowed (Parent_Style),
         Outer_Link  => Link,
         Outer_Style => Parent_Style);
      A.Box := (C.Flow.X + A.Margin.Left, Line_Top (C) + A.Margin.Top, A.W, 0.0);
      A.Links := Natural (Result.Links.Length);
      A.Absolutes := Natural (C.Absolutes.Length);
      --  In a link, its whole box is in the link's hit area.
      if A.Content and then Length (E.Link_Href) > 0 then
         Result.Links.Append
           (Link_Fragment'(Geometry => A.Box,
                           Href     => E.Link_Href,
                           Node     => C.Link_Node,
                           Hidden   => Is_Unseen (Style)));
         A.Box_Link := Natural (Result.Links.Last_Index);
      end if;
   end Open_Atomic;

   procedure Close_Atomic
     (C            : in out Layout_Context;
      E            : in out Element_State;
      Parent_Style : Resolved_Style)
   is
      Result  : Document_Layout renames C.Result.all;
      A       : Atomic_Inline renames E.Atomic;
      Style   : Resolved_Style renames E.Style;
      M       : Edge_Pixels renames A.Margin;
      Panel   : constant Positive := A.Slot + 1;
      Ascent  : Pixel_Type := 0.0;
      Has_Base : Boolean := False;
      From_X  : Pixel_Type := A.Box.X - M.Left;
      From_Y  : Pixel_Type := A.Box.Y - M.Top;
      Laid    : constant Boolean := A.Content and then Natural (Result.Items.Length) >= Panel;
   begin
      if Laid then
         declare
            P : Rectangle renames Result.Items.Reference (Panel).Element.Geometry;
            Content : constant Pixel_Type := Pixel_Type'Max (0.0, A.Bottom - P.Y);
            Uses_Last : constant Boolean := Style.Display = Inline_Block;
         begin
            if Declared_Px (C, Style.Height, Pixel_Type'Max (0.0, C.Block_Def_H), Style)
               = Pixel_Type'Last
            then
               A.H := Height_Within
                 (C, Style, Content, Down (Box_Insets (C, Style, A.Pct_Base)));
            end if;
            if Style.Display = Inline_Table then
               A.H := Pixel_Type'Max (A.H, Content);
            end if;
            P.Height := A.H;
            From_X := From_X + (P.X - A.Box.X);
            From_Y := From_Y + (P.Y - A.Box.Y);
            --  A replaced box holding alt text has no baseline of its
            --  text's.
            if C.Item_Has_Base
              and then not E.Replaced.Sized_Alt
              and then not (Uses_Last
                            and then (Overflow_Clips (Style.Overflow_X)
                                      or else Overflow_Clips (Style.Overflow_Y)))
            then
               Ascent :=
                 M.Top + ((if Uses_Last then C.Item_Last_Base else C.Item_First_Base) - P.Y);
               Has_Base := True;
            end if;
         end;
      end if;
      Close_Atomic_Run
        (C, A, M.Left + A.W + M.Right, M.Top + A.H + M.Bottom, From_X, From_Y,
         (if Has_Base then Ascent else M.Top + A.H + M.Bottom), Style,
         Wraps => Wrap_Allowed (Parent_Style));
      if Laid and then A.Box_Link /= 0 then
         Result.Links.Reference (A.Box_Link).Geometry := Result.Items (Panel).Geometry;
      end if;
      if Laid then
         C.Atomic_Ranges.Append
           (Item_Range'(First => Panel, Last => Positive (Result.Items.Last_Index)));
      end if;
   end Close_Atomic;

   procedure Classify_Element
     (C           : in out Layout_Context;
      E           : in out Element_State;
      Node_Index  : Positive;
      As_Item     : Boolean)
   is
      On_Line : constant Boolean :=
        not As_Item and then E.Style.Display = Inline
        and then E.Style.Position not in Absolute | Fixed
        and then E.Style.Float_Mode = Float_None;
   begin
      Classify (C, Node_Index, E.Style, On_Line, E.Replaced);
   end Classify_Element;

   procedure Lay_Out_Replaced
     (C : in out Layout_Context; E : in out Element_State; Node_Index : Positive; As_Item : Boolean)
   is
      Self    : Html_View renames C.View.all;
      Flow    : Flow_State renames C.Flow;
      Style   : Resolved_Style renames E.Style;
      B       : Replaced_Box renames E.Replaced;
      Link    : constant String := To_String (E.Link_Href);
      Normal  : constant Boolean := Flow.Sizing = Normal_Sizing;
      Block_Level : constant Boolean := not As_Item and then Is_Block_Level (Style);
      --  Its containing block's width: an item's is its container's.
      CB_W    : constant Pixel_Type :=
        (if As_Item and then Flow.Item_Base >= 0.0 then Flow.Item_Base else Block_Width (C));
      Pct_Of  : constant Pixel_Type := (if Normal then CB_W else 0.0);
      Insets  : constant Edge_Pixels := Box_Insets (C, Style, Pct_Of);
      --  An item's container places its margins.
      Margins : constant Edge_Pixels :=
        (if As_Item then Zero_Edges else Resolve_Margin_Edges (C, Style.Margin, Style, Pct_Of));
      --  An img's box keeps its picture item while its image is away.
      Img_Box : constant Boolean := E.N.Tag_Name = "img";
      W, H    : Pixel_Type;
   begin
      if As_Item and then Normal then
         --  Its container gave it its border box: the width across,
         --  the height too when definite.
         declare
            Box_W : constant Pixel_Type := Pixel_Type'Max (0.0, Block_Width (C) - Across (Insets));
         begin
            if Flow.Item_Def_H >= 0.0 then
               W := Box_W;
               H := Pixel_Type'Max (0.0, Flow.Item_Def_H - Down (Insets));
            else
               Size_Replaced
                 (C, Style, B.Nat, CB_W, C.Block_Def_H, Insets, W, H, Fixed_W => Box_W);
            end if;
         end;
      else
         Size_Replaced
           (C, Style, B.Nat, (if Normal then CB_W else -1.0), C.Block_Def_H, Insets, W, H,
            Fill => (if Normal then Pixel_Type'Max (0.0, CB_W - Across (Margins) - Across (Insets))
                     else 0.0),
            Min_Content => Flow.Sizing = Min_Content_Sizing);
      end if;
      if As_Item or else Block_Level then
         Note_Text_Break (C, Node_Index, Block_Break);
         Add_Block_Image
           (C, B.Img, W, H, Insets, Margins, Link, Style,
            (if As_Item then Align_None else Aligned_By (Self, Node_Index)),
            Keep_Empty => Img_Box);
      else
         Add_Replaced_Run
           (C, B.Img, W, H, Insets, Margins, Link, Style, Node_Index, Keep_Empty => Img_Box);
      end if;
   end Lay_Out_Replaced;

   procedure Lay_Out_Fallback
     (C : in out Layout_Context; E : in out Element_State; Node_Index : Positive)
   is
   begin
      case E.Replaced.Content is
         when Alt_Text =>
            declare
               Alt : constant String := Alt_Text_Of (C, Node_Index);
            begin
               Add_Work (C, Alt'Length / Work.Text_Bytes_Per_Unit);
               Process_Text_Node (C, Alt, To_String (E.Link_Href), E.Style);
            end;
         when No_Content =>
            null;
      end case;
   end Lay_Out_Fallback;

   procedure Lay_Out_Float
     (C            : in out Layout_Context;
      Element      : Positive;
      N            : Node;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Link         : String;
      Replaced     : Replaced_Box)
   is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      Float_Ranges : Item_Range_Vectors.Vector renames C.Float_Ranges;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      Block_Right : Pixel_Type renames C.Flow.Block_Right;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      use type Ada.Containers.Count_Type;
      Tag      : constant String := To_String (N.Tag_Name);
      Src      : constant Item_Source := (Element => Element, First => 1, Last => 1, others => <>);
      Normal   : constant Boolean := Flow.Sizing = Normal_Sizing;
      CB_W     : constant Pixel_Type := Block_Width (C);
      Pct_Base : constant Pixel_Type := (if Normal then CB_W else 0.0);
      M        : constant Edge_Pixels := Resolve_Margin_Edges (C, Style.Margin, Style, CB_W);
      Is_Picture : constant Boolean := Replaced.Mode = Picture;
      --  A replaced float places no margin of its own.
      Flow_M   : constant Edge_Pixels := (if Is_Picture then Zero_Edges else M);
      Side     : constant Adi.HTML_Floats.Float_Side :=
        (if Style.Float_Mode = Float_Right and then Normal
         then Adi.HTML_Floats.Right else Adi.HTML_Floats.Left);
      Clear    : constant Adi.HTML_Floats.Clear_Side := Clear_Side_Of (C, Style.Clear_Mode);
      Was_Empty : constant Boolean := not Has_Line_Content (C);
      Old_Start : constant Pixel_Type := Line_Start (C);
      W, H, Bottom, Extent : Pixel_Type;
      Box       : Rectangle;
      Mark      : constant Ada.Containers.Count_Type := Result.Items.Length;
   begin
      if Is_Picture then
         Size_Replaced_Box
           (C, Style, Replaced.Nat, (if Normal then CB_W else -1.0), C.Block_Def_H,
            Box_Insets (C, Style, Pct_Base), CB_W - Across (M), W, H,
            Min_Content => Flow.Sizing = Min_Content_Sizing);
      else
         Size_Own_Box
           (C, Src, N, Style, Parent_Style, Flow_M, M, CB_W, Pct_Base,
            Content_H => True, W => W, H => H, Replaced => Replaced);
      end if;

      declare
         Top : constant Pixel_Type :=
           Adi.HTML_Floats.Clear_Y
             (Flow.Floats, Clear,
              (if Was_Empty then Line_Top (C) else Y + Current_Line_H));
      begin
         Box := Adi.HTML_Floats.Place
           (Flow.Floats, Side,
            W + M.Left + M.Right, H + M.Top + M.Bottom, Top,
            Block_Left, Block_Right, C.View.all.Doc.Float_Steps);
      end;

      Lay_Out_Item
        (C, N, Src, Parent_Style, Link,
         (Box.X + M.Left, Box.Y + M.Top, W, 0.0), Flow_M,
         Pct_Base, Normal_Sizing, Bottom, Extent,
         Stand_In => not Is_Picture, Def_H => (if Is_Picture then H else -1.0));

      if Result.Items.Length > Mark then
         --  A declared height or a limit sizes its panel, the first
         --  thing a block adds; a replaced float or a rule is its own
         --  size.
         if not Is_Picture and then Tag /= "hr" then
            Result.Items.Reference (Positive (Mark) + 1).Geometry.Height := H;
         end if;
         Float_Ranges.Append
           (Item_Range'(First => Positive (Mark) + 1, Last => Positive (Result.Items.Length)));
      end if;

      Flow.Extent :=
        Pixel_Type'Max (Flow.Extent, Box.X + Box.Width + Flow.Right_Inset);

      --  A line nothing is on yet starts beside it.
      if Was_Empty then
         X := X + (Line_Start (C) - Old_Start);
      end if;
   end Lay_Out_Float;

   procedure Layout_Inline_Element
     (C            : in out Layout_Context;
      Parent       : Node;
      Style        : Resolved_Style;
      Outer_Style  : Resolved_Style;
      Link         : String;
      Outer_Link   : String;
      Toggle       : Natural := 0;
      Element      : Natural := 0)
   is
      Ends : Inline_Ends;
   begin
      Open_Inline (C, Style, Outer_Style, Link, Outer_Link, Ends, Toggle, Element);
      Mark_Isolate (C, Element, Closing => False);
      for K in 1 .. Natural (Parent.Children.Length) loop
         if Parent.Children.Element (K) > 0 then
            Path_At (C, K);
            Layout_Node (C, Parent.Children.Element (K), Style, Link);
         end if;
      end loop;
      Mark_Isolate (C, Element, Closing => True);
      Close_Inline (C, Ends);
   end Layout_Inline_Element;

   procedure Layout_Node
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Active_Link  : String;
      As_Item      : Boolean := False)
   is
      Self : Html_View renames C.View.all;
      E : Element_State_Access;
   begin
      Count_Work (C, Node_Index);
      if Is_Leaf (C, Node_Index) then
         Lay_Out_Leaf (C, Node_Index, Parent_Style, Active_Link);
         return;
      end if;

      E := new Element_State;
      Begin_Element (C, E.all, Node_Index, Parent_Style, Active_Link, As_Item);
      if Adi.Build_Profile.Is_Development
        and then Self.Test_Fault = Laying_Out and then E.N.Attrs.Id_Attr = "fault"
      then
         raise Constraint_Error with "Html_View test fault";
      end if;
      case E.Step is
         when Step_Done =>
            null;

         when Step_Contents =>
            Push_Path (C, E, Node_Index, Path_Contents);
            for K in 1 .. Natural (E.N.Children.Length) loop
               if E.N.Children.Element (K) > 0 then
                  Path_At (C, K);
                  Layout_Node (C, E.N.Children.Element (K), E.Style, To_String (E.Link_Href));
               end if;
            end loop;
            Pop_Path (C, E);

         when Step_Float =>
            Lay_Out_Float (C, Node_Index, E.N, E.Style, Parent_Style, Active_Link, E.Replaced);

         when Step_Atomic =>
            --  An img's fallback box is laid out with the style it was
            --  given (Replaced.Classify).
            if E.Replaced.Mode = Fallback then
               Know_Item (C, (Element => Node_Index, First => 1, Last => 1, others => <>), E.Style);
            end if;
            Prepare_Atomic (C, E.all, Node_Index);
            Size_Own_Box
              (C, E.Atomic.Src, E.N, E.Style, Parent_Style, E.Atomic.Margin, E.Atomic.Margin,
               E.Atomic.CB_W, E.Atomic.Pct_Base,
               Content_H => False, W => E.Atomic.W, H => E.Atomic.H, Replaced => E.Replaced);
            Open_Atomic (C, E.all, Node_Index, Parent_Style, Active_Link);
            if E.Atomic.Content then
               Lay_Out_Item
                 (C, E.N, E.Atomic.Src, Parent_Style, Active_Link, E.Atomic.Box, E.Atomic.Margin,
                  E.Atomic.Pct_Base, Normal_Sizing, E.Atomic.Bottom, E.Atomic.Extent);
            end if;
            Close_Atomic (C, E.all, Parent_Style);
            --  A block inside, it is on a line of the text around it.
            Note_Text_Break (C, Node_Index, No_Break);
            if E.Replaced.Mode = Fallback then
               C.Item_Style_For := 0;
            end if;

         when Step_Box =>
            if E.Block_Flow then
               if E.Measure_Table then
                  Table_Content_Widths
                    (C, E.N, (Element => Node_Index, First => 1, Last => 1, others => <>),
                     Parent_Style, E.Margin_Edges,
                     E.Local_Container_W, E.Fit_Min, E.Fit_Max);
               end if;
               Place_Block (C, E.all, Node_Index, As_Item);
            end if;

            if E.Block_Flow and then E.Style.Display in Flex | Inline_Flex then
               Layout_Flex_Container
                 (C, E.N, E.Style, To_String (E.Link_Href), E.Block_Item_Index, E.Inset_Edges);
            elsif E.Block_Flow and then E.Style.Display in Grid | Inline_Grid then
               Layout_Grid_Container (C, E.N, E.Style, To_String (E.Link_Href));
            elsif E.Block_Flow and then E.N.Tag_Name = "table" then
               Layout_Table_Container (C, E.N, E.Style, To_String (E.Link_Href));
            elsif E.Block_Flow and then E.Replaced.Mode = Fallback then
               Lay_Out_Fallback (C, E.all, Node_Index);
            elsif E.Block_Flow then
               Push_Path (C, E, Node_Index, Path_Block);
               for K in 1 .. Natural (E.N.Children.Length) loop
                  if E.N.Children.Element (K) > 0 then
                     Path_At (C, K);
                     Layout_Node (C, E.N.Children.Element (K), E.Style, To_String (E.Link_Href));
                  end if;
               end loop;
               Pop_Path (C, E);
            else
               Push_Path (C, E, Node_Index, Path_Inline);
               Layout_Inline_Element
                 (C, E.N, E.Style, Parent_Style, To_String (E.Link_Href), Active_Link,
                  Toggle => (if E.N.Tag_Name = "summary"
                               and then Details_Of_Summary (Self, Node_Index) /= 0
                             then Node_Index else 0),
                  Element => Node_Index);
               Pop_Path (C, E);
            end if;

            if E.Block_Flow then
               Close_Block (C, E.all, As_Item);
            end if;
      end case;
      End_Element (C, E.all);
      Free (E);
   exception
      when others =>
         Pop_Path (C, E);
         Free (E);
         raise;
   end Layout_Node;

end Adi.Widget.Html_View.Layout_Blocks;
