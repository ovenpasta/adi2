--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Adi.CSS_Calc;
with Adi.HTML_Floats;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Blocks; use Adi.Widget.Html_View.Layout_Blocks;
with Adi.Widget.Html_View.Layout_Table; use Adi.Widget.Html_View.Layout_Table;
with Adi.Widget.Html_View.Replaced;     use Adi.Widget.Html_View.Replaced;
with Adi.Widget.Html_View.Work;

package body Adi.Widget.Html_View.Layout_Items is

   --  The link an item's content is in: its holder's, else Link.
   function Held_Link_Of (Src : Item_Source; Link : String) return String;

   function Sixty_Fourths (P : Pixel_Type) return Interfaces.Integer_64;

   function First_Node (C : Layout_Context; Parent : Node; Src : Item_Source) return Positive
     with No_Inline;

   function Trial_Key_Of
     (C        : Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode;
      Width    : Pixel_Type;
      Auto_H   : Boolean := False) return Trial_Key;

   --  An item's style and margins.
   procedure Measure_Style
     (C        : in out Layout_Context;
      It       : in out Item_Measure;
      Src      : Item_Source;
      Style    : Resolved_Style;
      Pct_Base : Pixel_Type)
     with No_Inline;

   --  The flow around an item kept on the heap, its floats moved there
   --  rather than copied.
   function Saved_Flow (C : in out Layout_Context) return Flow_State_Access
     with No_Inline;

   --  Starts the flow of its own an item is laid out in, from Outer,
   --  the flow around it.
   procedure Open_Item_Flow
     (C        : in out Layout_Context;
      Outer    : Flow_State;
      Box      : Rectangle;
      Margin   : Edge_Pixels;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode)
     with No_Inline;

   --  A run of text and breaks inside an element of display: contents.
   procedure Lay_Out_Held_Run (C : in out Layout_Context; Src : Item_Source; Link : String)
     with No_Inline;

   --  Ends an item's flow: where it ended, and the flow around it back,
   --  its floats moved out of Outer.
   procedure Close_Item_Flow
     (C      : in out Layout_Context;
      Outer  : in out Flow_State;
      Bottom : out Pixel_Type;
      Extent : out Pixel_Type)
     with No_Inline;

   --  Lay_Out_Item's Stand_In: True with Bottom and Extent and the
   --  item's baselines set from a placeable measurement kept of it at
   --  Box.Width, laid out from Box.
   function Stood_In
     (C        : in out Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Box      : Rectangle;
      Pct_Base : Pixel_Type;
      Bottom   : out Pixel_Type;
      Extent   : out Pixel_Type) return Boolean
     with No_Inline;

   --  The measurement kept for Key, if any, in Bottom and Extent; its
   --  images not loaded yet noted in the trial open around it.
   function Kept_Trial
     (C : in out Layout_Context; Key : Trial_Key; Bottom, Extent : out Pixel_Type) return Boolean
     with No_Inline;

   --  The measurement of Key, R, taken by the trial open, if any: noted
   --  there, once, when it holds images not loaded yet.
   procedure Note_Use (C : in out Layout_Context; Key : Trial_Key; R : Trial_Result)
     with No_Inline;

   procedure Mark_Trial (C : Layout_Context; M : out Trial_Marks)
     with No_Inline;

   --  Throws away what a trial laid out, and keeps its result for Key.
   procedure Undo_Trial
     (C : in out Layout_Context; M : Trial_Marks; Key : Trial_Key; R : in out Trial_Result)
     with No_Inline;

   --  An item's min-content and max-content border-box widths, Style
   --  its own: a table's are its wrapper's, as Table_Content_Widths
   --  measures them.
   procedure Item_Content_Widths
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type)
     with No_Inline;

   --  Returns null with the kept measurement in Bottom and Extent, or
   --  with zeros once the layout's work is out, else a new trial state
   --  with the marks taken.
   function Open_Trial
     (C        : in out Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode;
      Width    : Pixel_Type;
      Auto_H   : Boolean;
      Bottom   : out Pixel_Type;
      Extent   : out Pixel_Type) return Trial_State_Access
     with No_Inline;

   --  Undoes T's trial, keeps its result, and frees T.
   procedure Close_Trial
     (C : in out Layout_Context; T : in out Trial_State_Access; Bottom, Extent : out Pixel_Type)
     with No_Inline;

   --  The items a container's baselines are taken from, as Place_Items
   --  meets them, and their baselines; with rows, where the first row
   --  starts and the last ends.
   type Baseline_Pick is record
      First_I, Last_I : Natural := 0;
      First, Last     : Pixel_Type := 0.0;
      Top, Bottom     : Pixel_Type := 0.0;
   end record;

   procedure Start_Pick
     (Pick : out Baseline_Pick; Rows : access constant Rectangle_Array)
     with No_Inline;

   --  Item I, laid out at Box, taken for the first baseline when it is
   --  in the first row and before the item taken so far in
   --  order-modified document order, for the last when in the last row
   --  and not before it.
   procedure Pick_Baselines
     (C     : Layout_Context;
      Pick  : in out Baseline_Pick;
      Items : Item_Measure_Array;
      I     : Positive;
      Box   : Rectangle;
      Rows  : access constant Rectangle_Array)
     with No_Inline;

   --  Lay Src out at Width and throw the result away, keeping only
   --  how tall it came out and how far its content reached.
   procedure Trial
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Sizing       : Sizing_Mode;
      Width        : Pixel_Type;
      Bottom       : out Pixel_Type;
      Extent       : out Pixel_Type;
      Auto_H       : Boolean := False);

   function Item_Sources
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style)
      return Item_Source_Vectors.Vector
   is
      Self : Html_View renames C.View.all;
      Sourced_Absolutes : Node_Index_Vectors.Vector renames C.Sourced_Absolutes;
      Sourced_Contents : Boolean renames C.Sourced_Contents;
      Result_Items : Item_Source_Vectors.Vector;

      --  What a child of a holder is to Gather.
      type Child_Kind is
        (Not_Element, Contents_Child, Item_Child, Absolute_Child, Fixed_Child, No_Item);

      --  Child Idx of a holder of style Holder_Style: its kind; for a
      --  text node, whether it holds more than white space; for an
      --  element of display: contents, its style interned and its
      --  link.
      procedure Classify
        (Idx          : Positive;
         Holder_Style : Resolved_Style;
         Holder_Link  : Unbounded_String;
         Kind         : out Child_Kind;
         Has_Text     : out Boolean;
         Style_H      : out Resolved_Handle;
         Link         : out Unbounded_String)
      with No_Inline
      is
         C : Node renames Self.Doc.Nodes.Constant_Reference (Idx).Element.all;
      begin
         Has_Text := False;
         Style_H := Default_Handle;
         Link := Holder_Link;
         if C.Kind = Element_Node and then C.Tag_Name /= "br" then
            declare
               S : constant Resolved_Style := Element_Style (Item_Sources.C, Idx, Holder_Style);
            begin
               if S.Display = Display_Contents then
                  Kind := Contents_Child;
                  Style_H := Intern_Used (S);
                  if To_String (C.Tag_Name) = "a" then
                     Link := C.Attrs.Href_Attr;
                  end if;
               --  An absolutely positioned child is not an item.
               elsif S.Display /= Display_None
                 and then S.Position not in Absolute | Fixed
               then
                  Kind := Item_Child;
               elsif S.Display /= Display_None then
                  Kind := (if S.Position = Fixed then Fixed_Child else Absolute_Child);
               else
                  Kind := No_Item;
               end if;
            end;
         else
            Kind := Not_Element;
            Has_Text :=
              C.Kind = Text_Node
              and then (for some Ch of To_String (C.Text) => not Is_Whitespace (Ch));
         end if;
      end Classify;

      function Generated_Children (Idx : Positive) return Node_Index_Vectors.Vector is
        (With_Generated (Self, Idx).Children)
      with No_Inline;

      --  Holder_Style is what Held names when Holder_Index is not 0.
      procedure Gather
        (Children     : Node_Index_Vectors.Vector;
         Holder_Index : Natural;
         Holder_Style : Resolved_Style;
         Held         : Resolved_Handle;
         Holder_Link  : Unbounded_String)
      is
         Run_First    : Natural := 0;
         Run_Has_Text : Boolean := False;

         procedure Close_Run (Last : Natural) is
         begin
            if Run_First > 0 and then Run_Has_Text then
               Result_Items.Append
                 (Item_Source'(Element => 0, First => Run_First, Last => Last,
                               Holder => Holder_Index, Held_Style => Held,
                               Held_Link => Holder_Link));
            end if;
            Run_First := 0;
            Run_Has_Text := False;
         end Close_Run;
      begin
         for K in 1 .. Natural (Children.Length) loop
            declare
               Idx : constant Natural := Children.Element (K);
            begin
               if Idx > 0 then
                  declare
                     Kind     : Child_Kind;
                     Has_Text : Boolean;
                     Style_H  : Resolved_Handle;
                     Link     : Unbounded_String;
                  begin
                     Classify (Idx, Holder_Style, Holder_Link, Kind, Has_Text, Style_H, Link);
                     case Kind is
                        when Contents_Child =>
                           Close_Run (K - 1);
                           Sourced_Contents := True;
                           Gather (Generated_Children (Idx), Idx, Ref (Style_H).all, Style_H, Link);
                        when Item_Child =>
                           Close_Run (K - 1);
                           Result_Items.Append
                             (Item_Source'(Element => Idx, First => K, Last => K,
                                           Holder => Holder_Index, Held_Style => Held,
                                           Held_Link => Holder_Link));
                        when Absolute_Child | Fixed_Child =>
                           Close_Run (K - 1);
                           if Holder_Index = 0 then
                              Sourced_Absolutes.Append (Idx);
                              Sourced_Absolutes.Append (Boolean'Pos (Kind = Fixed_Child));
                           end if;
                        when No_Item =>
                           Close_Run (K - 1);
                        when Not_Element =>
                           if Run_First = 0 then
                              Run_First := K;
                           end if;
                           if Has_Text then
                              Run_Has_Text := True;
                           end if;
                     end case;
                  end;
               end if;
            end;
         end loop;
         Close_Run (Natural (Children.Length));
      end Gather;
   begin
      Sourced_Absolutes.Clear;
      Sourced_Contents := False;
      Gather (Parent.Children, 0, Parent_Style, Default_Handle, Null_Unbounded_String);
      return Result_Items;
   end Item_Sources;

   function Held_Link_Of (Src : Item_Source; Link : String) return String is
     (if Length (Src.Held_Link) > 0 then To_String (Src.Held_Link) else Link);

   --  Saturated past any width layout makes; not a number, 0.
   function Sixty_Fourths (P : Pixel_Type) return Interfaces.Integer_64 is
      Bound : constant Long_Float := 2.0 ** 60;
      V     : constant Long_Float := Long_Float (P) * 64.0;
   begin
      if V >= -Bound and then V <= Bound then
         return Interfaces.Integer_64 (Long_Float'Rounding (V));
      elsif V > Bound then
         return Interfaces.Integer_64 (Bound);
      elsif V < -Bound then
         return -Interfaces.Integer_64 (Bound);
      end if;
      return 0;
   end Sixty_Fourths;

   function First_Node (C : Layout_Context; Parent : Node; Src : Item_Source) return Positive is
     (if Src.Element > 0 then Src.Element
      elsif Src.Holder > 0
      then With_Generated (C.View.all, Src.Holder).Children.Element (Src.First)
      else Parent.Children.Element (Src.First));

   function Trial_Key_Of
     (C        : Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode;
      Width    : Pixel_Type;
      Auto_H   : Boolean := False) return Trial_Key
   is
      N : constant Positive := First_Node (C, Parent, Src);

      function Of_Height (V : Size_Value) return Boolean is
        (V.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (V.Size));
      function Of_Height (V : Inset_Value) return Boolean is
        (V.Kind = Fixed and then Adi.CSS_Calc.Has_Percent (V.Length));

      --  An element is laid out alike in any height unless one of its
      --  own sizes or insets is a percentage of it.
      Any_Height : constant Boolean :=
        Src.Element > 0 and then C.Item_Style_For = Src.Element
        and then not (Of_Height (C.Item_Style.Height) or else Of_Height (C.Item_Style.Min_Height)
                      or else Of_Height (C.Item_Style.Max_Height)
                      or else Of_Height (C.Item_Style.Top) or else Of_Height (C.Item_Style.Bottom));
   begin
      --  Only the table passing over its captions, and those captions,
      --  hold what that passes over.
      return
        (Node   => N,
         Sizing => Sizing,
         Width  => (if Sizing = Normal_Sizing then Sixty_Fourths (Width) else 0),
         Base   => Sixty_Fourths (Pct_Base),
         Of_H   => (if C.Block_Def_H < 0.0 or else Any_Height then -1 else Sixty_Fourths (C.Block_Def_H)),
         Auto_H => Auto_H,
         Captionless =>
           (if C.Captionless /= 0
              and then (N = C.Captionless
                        or else C.View.all.Doc.Nodes.Constant_Reference (N).Parent = C.Captionless)
            then C.Captionless else 0));
   end Trial_Key_Of;

   function Tag_Of (C : Layout_Context; Src : Item_Source) return String is
     (if Src.Element > 0
      then To_String (C.View.all.Doc.Nodes (Src.Element).Tag_Name)
      else "");

   procedure Measure_Style
     (C        : in out Layout_Context;
      It       : in out Item_Measure;
      Src      : Item_Source;
      Style    : Resolved_Style;
      Pct_Base : Pixel_Type)
   is
   begin
      It.Style :=
        (if Src.Element > 0 then Element_Style (C, Src.Element, Style)
         else Resolve_Element_Style (Empty_Rule_Slots, Style, True));
      if Src.Element = 0 then
         Carry_Decorations (C, It.Style, Style);
      end if;
      It.Replaced := False;
      It.Fallback := False;
      if Tag_Of (C, Src) in "img" | "svg" and then It.Style.Display /= Display_None then
         declare
            Box : Replaced_Box;
         begin
            Classify (C, Src.Element, It.Style, Inline => False, Box => Box);
            It.Replaced := Box.Mode = Picture;
            It.Fallback := Box.Mode = Fallback;
            It.Nat := Box.Nat;
            It.Content := Box.Content;
         end;
      end if;
      Resolve_Edges (C, It, Src, Pct_Base);
   end Measure_Style;

   procedure Resolve_Edges
     (C        : Layout_Context;
      It       : in out Item_Measure;
      Src      : Item_Source;
      Pct_Base : Pixel_Type)
   is
      Before : constant Edge_Pixels := It.Insets;
      Wider  : Pixel_Type;
   begin
      if Src.Element = 0 then
         return;
      end if;
      It.Margin := Resolve_Margin_Edges (C, It.Style.Margin, It.Style, Pct_Base);
      It.Flow_Margin := (if It.Replaced then Zero_Edges else It.Margin);
      It.Insets := Box_Insets (C, It.Style, Pct_Base);
      if It.Insets /= Before then
         Wider := Across (It.Insets) - Across (Before);
         It.Min_C := It.Min_C + Wider;
         It.Max_C := It.Max_C + Wider;
         It.Least_W := (if It.Least_W > 0.0 then It.Least_W + Wider else 0.0);
         It.Decl_H := Box_Px (C, It.Style.Height, -1.0, It.Style, Down (It.Insets));
      end if;
   end Resolve_Edges;

   procedure Know_Item
     (C : in out Layout_Context; Src : Item_Source; Style : aliased Resolved_Style) is
      Item_Style : Style_Ref renames C.Item_Style;
      Item_Style_For : Natural renames C.Item_Style_For;
   begin
      if Src.Element > 0 and then Src.Holder = 0 then
         Item_Style := Style'Unchecked_Access;
         Item_Style_For := Src.Element;
      end if;
   end Know_Item;

   procedure Open_Item_Flow
     (C        : in out Layout_Context;
      Outer    : Flow_State;
      Box      : Rectangle;
      Margin   : Edge_Pixels;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode)
   is
      Flow : Flow_State renames C.Flow;
   begin
      Flow :=
        (Block_Left            => Box.X - Margin.Left,
         Block_Right           => Box.X + Box.Width + Margin.Right,
         X                    => Box.X - Margin.Left,
         Y                    => Box.Y - Margin.Top,
         Strut                => Outer.Strut,
         Current_Line         => Strut_Extent (C),
         Current_Line_Align   => Outer.Current_Line_Align,
         Current_Line_RTL     => Outer.Current_Line_RTL,
         Extent               => Box.X,
         Sizing               => Sizing,
         Item_Base            => Pct_Base,
         others               => <>);
   end Open_Item_Flow;

   procedure Lay_Out_Held_Run (C : in out Layout_Context; Src : Item_Source; Link : String) is
      Self : Html_View renames C.View.all;
      Holder : constant Node := With_Generated (Self, Src.Holder);
      Held   : constant String := Held_Link_Of (Src, Link);
   begin
      for K in Src.First .. Src.Last loop
         if Holder.Children.Element (K) > 0 then
            Layout_Node (C, Holder.Children.Element (K), Ref (Src.Held_Style).all, Held);
         end if;
      end loop;
   end Lay_Out_Held_Run;

   function Saved_Flow (C : in out Layout_Context) return Flow_State_Access is
      Floats : Adi.HTML_Floats.Float_Area;
      Outer  : Flow_State_Access;
   begin
      Adi.HTML_Floats.Move (Floats, C.Flow.Floats);
      Outer := new Flow_State'(C.Flow);
      Adi.HTML_Floats.Move (Outer.Floats, Floats);
      return Outer;
   exception
      when others =>
         Adi.HTML_Floats.Move (C.Flow.Floats, Floats);
         raise;
   end Saved_Flow;

   procedure Close_Item_Flow
     (C      : in out Layout_Context;
      Outer  : in out Flow_State;
      Bottom : out Pixel_Type;
      Extent : out Pixel_Type)
   is
      Flow : Flow_State renames C.Flow;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Floats : Adi.HTML_Floats.Float_Area;
   begin
      --  Text, or an image, left on an unfinished line.
      if Has_Line_Content (C) or else Pending_Space then
         New_Line (C);
      end if;

      --  Its floats are inside it.
      Bottom := Adi.HTML_Floats.Bottom (Flow.Floats, Flow.Y);
      Extent := Flow.Extent;
      C.Item_Has_Base := Flow.Has_Base;
      C.Item_Stood := False;
      C.Item_First_Base := Flow.First_Base;
      C.Item_Last_Base := Flow.Last_Base;
      Adi.HTML_Floats.Move (Floats, Outer.Floats);
      Flow := Outer;
      Adi.HTML_Floats.Move (Flow.Floats, Floats);
   end Close_Item_Flow;

   procedure Lay_Out_Item
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Link         : String;
      Box          : Rectangle;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Sizing       : Sizing_Mode;
      Bottom       : out Pixel_Type;
      Extent       : out Pixel_Type;
      Stand_In     : Boolean := False;
      Def_H        : Pixel_Type := -1.0;
      Auto_H       : Boolean := False)
   is
      Outer : Flow_State_Access;
   begin
      --  A measurement is kept by width alone.
      if Stand_In
        and then Def_H < 0.0
        and then C.Open_Trial /= null
        and then Sizing = Normal_Sizing
        and then Stood_In (C, Parent, Src, Box, Pct_Base, Bottom, Extent)
      then
         return;
      end if;
      Outer := Saved_Flow (C);
      Open_Item_Flow (C, Outer.all, Box, Margin, Pct_Base, Sizing);
      C.Flow.Item_Def_H := Def_H;
      C.Flow.Item_Auto_H := Auto_H;
      C.Flow.Item_Min_H := Box.Height;

      if Src.Element > 0 then
         if Src.Holder > 0 then
            Layout_Node
              (C, Src.Element, Ref (Src.Held_Style).all, Held_Link_Of (Src, Link),
               As_Item => True);
         else
            Layout_Node (C, Src.Element, Parent_Style, Link, As_Item => True);
         end if;
      elsif Src.Holder > 0 then
         Lay_Out_Held_Run (C, Src, Link);
      else
         for K in Src.First .. Src.Last loop
            if Parent.Children.Element (K) > 0 then
               Layout_Node (C, Parent.Children.Element (K), Parent_Style, Link);
            end if;
         end loop;
      end if;

      Close_Item_Flow (C, Outer.all, Bottom, Extent);
      Free (Outer);
   exception
      when others =>
         Free (Outer);
         raise;
   end Lay_Out_Item;

   function Node_Work (Self : Html_View; Index : Positive) return Natural is
      N : Node renames Self.Doc.Nodes.Constant_Reference (Index).Element.all;
   begin
      return
        (if N.Kind = Text_Node then 1 + Length (N.Text) / Work.Text_Bytes_Per_Unit else 1);
   end Node_Work;

   procedure Add_Work (C : in out Layout_Context; Add : Natural) is
   begin
      Work.Charge (C.View.all.Doc, Layout_Phase, Add);
   end Add_Work;

   procedure Count_Work (C : in out Layout_Context; Index : Positive) is
      Self : Html_View renames C.View.all;
   begin
      if Self.Doc.Float_Steps > 0 then
         declare
            Steps : constant Natural := Self.Doc.Float_Steps;
         begin
            Self.Doc.Float_Steps := 0;
            Work.Charge (Self.Doc, Float_Phase, Steps);
         end;
      end if;
      Add_Work (C, Node_Work (Self, Index));
   end Count_Work;

   procedure Note_Unloaded
     (C : in out Layout_Context; Src : Unbounded_String; Failed : Boolean := False)
   is
      T        : constant Trial_State_Access := C.Open_Trial;
      Position : Source_Sets.Cursor;
      Inserted : Boolean;
   begin
      if T /= null then
         T.Seen.Insert (Src, Position, Inserted);
         if Inserted then
            if Failed then
               T.R.Failed.Append (Src);
            else
               T.R.Unloaded.Append (Src);
            end if;
         end if;
      end if;
   end Note_Unloaded;

   procedure Note_Use (C : in out Layout_Context; Key : Trial_Key; R : Trial_Result) is
      T        : constant Trial_State_Access := C.Open_Trial;
      Position : Trial_Key_Sets.Cursor;
      Inserted : Boolean;
   begin
      if T /= null
        and then not (R.Unloaded.Is_Empty and then R.Failed.Is_Empty and then R.Uses.Is_Empty)
      then
         T.Used.Insert (Key, Position, Inserted);
         if Inserted then
            T.R.Uses.Append (Key);
         end if;
      end if;
   end Note_Use;

   function Stood_In
     (C        : in out Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Box      : Rectangle;
      Pct_Base : Pixel_Type;
      Bottom   : out Pixel_Type;
      Extent   : out Pixel_Type) return Boolean
   is
      Self  : Html_View renames C.View.all;
      Key   : constant Trial_Key := Trial_Key_Of (C, Parent, Src, Pct_Base, Normal_Sizing, Box.Width);
      Found : constant Trial_Maps.Cursor := Self.Doc.Trials.Find (Key);
   begin
      Bottom := Box.Y;
      Extent := Box.X;
      if not Trial_Maps.Has_Element (Found) then
         return False;
      end if;
      declare
         R : Trial_Result renames Self.Doc.Trials.Constant_Reference (Found).Element.all;
      begin
         if not R.Placeable then
            return False;
         end if;
         --  It stands for laying a node out.
         Add_Work (C, 1);
         Note_Use (C, Key, R);
         Bottom := Box.Y + R.Bottom;
         Extent := Box.X + R.Extent;
         C.Item_Has_Base := R.Has_Base;
         C.Item_First_Base := Box.Y + R.First_Base;
         C.Item_Last_Base := Box.Y + R.Last_Base;
         C.Item_Stood := True;
         C.Item_Emits := R.Emits;
      end;
      return True;
   end Stood_In;

   function Kept_Trial
     (C : in out Layout_Context; Key : Trial_Key; Bottom, Extent : out Pixel_Type) return Boolean
   is
      Self : Html_View renames C.View.all;
      Found : constant Trial_Maps.Cursor := Self.Doc.Trials.Find (Key);
   begin
      Bottom := 0.0;
      Extent := 0.0;
      if Trial_Maps.Has_Element (Found) then
         declare
            R : Trial_Result renames Self.Doc.Trials.Constant_Reference (Found).Element.all;
         begin
            Note_Use (C, Key, R);
            Bottom := R.Bottom;
            Extent := R.Extent;
         end;
         return True;
      end if;
      return False;
   end Kept_Trial;

   procedure Mark_Trial (C : Layout_Context; M : out Trial_Marks) is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Shifts : Shift_Vectors.Vector renames C.Shifts;
      Clips : Clip_Vectors.Vector renames C.Clips;
      Masked : Node_Index_Vectors.Vector renames C.Masked;
      List_Stack : List_Context_Vectors.Vector renames C.List_Stack;
      Absolutes : Absolute_Vectors.Vector renames C.Absolutes;
      Float_Ranges : Item_Range_Vectors.Vector renames C.Float_Ranges;
   begin
      Self.Stats.Trials := Self.Stats.Trials + 1;
      M.Items := Result.Items.Length;
      M.Links := Result.Links.Length;
      M.Lists := List_Stack;
      M.Absolutes := Absolutes.Length;
      M.Containing := C.Containing.Length;
      M.Floats := Float_Ranges.Length;
      M.Atomics := C.Atomic_Ranges.Length;
      M.Shifts := Shifts.Length;
      M.Clips := Clips.Length;
      M.Masks := Masked.Length;
      M.Layers := C.Layers.Length;
      M.Owned := C.Owned.Length;
      M.Captions := C.Caption_Rooms.Length;
      M.Targets := Result.Targets.Length;
   end Mark_Trial;

   procedure Undo_Trial
     (C : in out Layout_Context; M : Trial_Marks; Key : Trial_Key; R : in out Trial_Result)
   is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Shifts : Shift_Vectors.Vector renames C.Shifts;
      Clips : Clip_Vectors.Vector renames C.Clips;
      Masked : Node_Index_Vectors.Vector renames C.Masked;
      List_Stack : List_Context_Vectors.Vector renames C.List_Stack;
      Absolutes : Absolute_Vectors.Vector renames C.Absolutes;
      Float_Ranges : Item_Range_Vectors.Vector renames C.Float_Ranges;
      use type Ada.Containers.Count_Type;
      Position : Trial_Maps.Cursor;
      Inserted : Boolean;
   begin
      R.Emits := Result.Items.Length > M.Items;
      Result.Items.Set_Length (M.Items);
      Result.Links.Set_Length (M.Links);
      Absolutes.Set_Length (M.Absolutes);
      C.Containing.Set_Length (M.Containing);
      Float_Ranges.Set_Length (M.Floats);
      C.Atomic_Ranges.Set_Length (M.Atomics);
      Shifts.Set_Length (M.Shifts);
      Clips.Set_Length (M.Clips);
      Masked.Set_Length (M.Masks);
      C.Layers.Set_Length (M.Layers);
      C.Owned.Set_Length (M.Owned);
      C.Caption_Rooms.Set_Length (M.Captions);
      Result.Targets.Set_Length (M.Targets);
      R.Placeable := List_Context_Vectors."=" (List_Stack, M.Lists);
      List_Stack := M.Lists;
      --  The key was not kept when the trial opened, and the trials
      --  inside it measured other nodes.
      if Self.Doc.Trials.Length < Max_Kept_Trials then
         Self.Doc.Trials.Insert (Key, R, Position, Inserted);
         pragma Assert (Inserted);
      end if;
   end Undo_Trial;

   function Open_Trial
     (C        : in out Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode;
      Width    : Pixel_Type;
      Auto_H   : Boolean;
      Bottom   : out Pixel_Type;
      Extent   : out Pixel_Type) return Trial_State_Access
   is
      --  Margin follows from Pct_Base, so the key need not carry it.
      Key : constant Trial_Key := Trial_Key_Of (C, Parent, Src, Pct_Base, Sizing, Width, Auto_H);
      T   : Trial_State_Access;
   begin
      if Kept_Trial (C, Key, Bottom, Extent) then
         return null;
      end if;
      T := new Trial_State;
      T.Key := Key;
      Mark_Trial (C, T.Marks);
      return T;
   exception
      when others =>
         Free (T);
         raise;
   end Open_Trial;

   procedure Close_Trial
     (C : in out Layout_Context; T : in out Trial_State_Access; Bottom, Extent : out Pixel_Type)
   is
   begin
      T.R.Has_Base := C.Item_Has_Base;
      T.R.First_Base := C.Item_First_Base;
      T.R.Last_Base := C.Item_Last_Base;
      Undo_Trial (C, T.Marks, T.Key, T.R);
      Bottom := T.R.Bottom;
      Extent := T.R.Extent;
      --  The trial around it, now open, took it.
      Note_Use (C, T.Key, T.R);
      Free (T);
   end Close_Trial;

   procedure Trial
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Sizing       : Sizing_Mode;
      Width        : Pixel_Type;
      Bottom       : out Pixel_Type;
      Extent       : out Pixel_Type;
      Auto_H       : Boolean := False)
   is
      T : Trial_State_Access :=
        Open_Trial (C, Parent, Src, Pct_Base, Sizing, Width, Auto_H, Bottom, Extent);
      Known     : constant Style_Ref := C.Item_Style;
      Known_For : constant Natural := C.Item_Style_For;
   begin
      if T = null then
         return;
      end if;
      T.Outer := C.Open_Trial;
      C.Open_Trial := T;
      begin
         Lay_Out_Item
           (C, Parent, Src, Parent_Style, "", (0.0, 0.0, Width, 0.0), Margin,
            Pct_Base, Sizing, T.R.Bottom, T.R.Extent, Auto_H => Auto_H);
      exception
         when others =>
            C.Open_Trial := T.Outer;
            raise;
      end;
      C.Open_Trial := T.Outer;
      Close_Trial (C, T, Bottom, Extent);
      --  The items inside were known in its place.
      C.Item_Style := Known;
      C.Item_Style_For := Known_For;
   exception
      when others =>
         Free (T);
         raise;
   end Trial;

   procedure Content_Widths
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type)
   is
      Bottom, Extent : Pixel_Type;
   begin
      Trial (C, Parent, Src, Parent_Style, Margin, Pct_Base,
             Min_Content_Sizing, 0.0, Bottom, Extent);
      Min_W := Pixel_Type'Max (0.0, Extent - Margin.Right);
      Trial (C, Parent, Src, Parent_Style, Margin, Pct_Base,
             Max_Content_Sizing, Unbounded_Width, Bottom, Extent);
      Max_W := Pixel_Type'Max (Min_W, Extent - Margin.Right);
   end Content_Widths;

   function Height_At
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Width        : Pixel_Type;
      Auto_H       : Boolean := False) return Pixel_Type
   is
      Bottom, Extent : Pixel_Type;
   begin
      Trial (C, Parent, Src, Parent_Style, Margin, Pct_Base,
             Normal_Sizing, Width, Bottom, Extent, Auto_H);
      return Pixel_Type'Max (0.0, Bottom);
   end Height_At;

   procedure Item_Content_Widths
     (C            : in out Layout_Context;
      Parent       : Node;
      Src          : Item_Source;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Margin       : Edge_Pixels;
      Pct_Base     : Pixel_Type;
      Min_W, Max_W : out Pixel_Type) is
   begin
      if Src.Element > 0 and then Style.Display in Table | Inline_Table then
         Table_Content_Widths
           (C, With_Generated (C.View.all, Src.Element), Src, Parent_Style, Margin, Pct_Base,
            Min_W, Max_W);
      else
         Content_Widths (C, Parent, Src, Parent_Style, Margin, Pct_Base, Min_W, Max_W);
      end if;
   end Item_Content_Widths;

   function Measure_Items
     (C        : in out Layout_Context;
      Parent   : Node;
      Style    : Resolved_Style;
      Sources  : Item_Source_Vectors.Vector;
      Pct_Base : Pixel_Type;
      Of_H     : Pixel_Type;
      Grid     : Boolean := False) return Item_Measure_Array
   is
      Item_Style_For : Natural renames C.Item_Style_For;
      Edge_Base : constant Pixel_Type := (if Grid then 0.0 else Pct_Base);
   begin
      --  Built where it is returned, off the stack.
      return Items : Item_Measure_Array (1 .. Natural (Sources.Length)) do
      for I in Items'Range loop
         declare
            Src : constant Item_Source := Sources.Element (I);
            It  : Item_Measure renames Items (I);
         begin
            Measure_Style (C, It, Src, Style, Edge_Base);
            Know_Item (C, Src, It.Style);
            --  A replaced item and an img's fallback box are measured
            --  without laying them out.
            if It.Replaced then
               declare
                  Unused : Pixel_Type;
               begin
                  Size_Replaced_Box
                    (C, It.Style, It.Nat, -1.0, Of_H, It.Insets, 0.0, It.Min_C, Unused,
                     Min_Content => True);
                  Size_Replaced_Box
                    (C, It.Style, It.Nat, -1.0, Of_H, It.Insets, 0.0, It.Max_C, Unused);
                  --  A ratio without a natural size or a declared size
                  --  asks for the room a block would have (CSS 2.1
                  --  10.3.2).
                  if It.Nat.W <= 0.0 and then It.Nat.H <= 0.0 and then It.Nat.Ratio > 0.0
                    and then It.Style.Width.Kind /= Fixed and then It.Style.Height.Kind /= Fixed
                    and then Pct_Base > 0.0
                  then
                     declare
                        Room : constant Pixel_Type := Pct_Base - Across (It.Margin);
                     begin
                        Size_Replaced_Box
                          (C, It.Style, It.Nat, Pct_Base, Of_H, It.Insets,
                           (if Grid
                            then Pixel_Type'Min
                                   (Room, Default_Object_W
                                          * Pixel_Type'Max (0.01, C.View.all.Content_Scale)
                                          + Across (It.Insets))
                            else Room),
                           It.Max_C, Unused);
                     end;
                  end if;
               end;
            elsif It.Fallback then
               Fallback_Widths
                 (C, Src.Element, It.Content, It.Style, Across (It.Insets), Pct_Base,
                  It.Min_C, It.Max_C);
            else
               Item_Content_Widths
                 (C, Parent, Src, It.Style, Style, It.Flow_Margin, Edge_Base, It.Min_C, It.Max_C);
            end if;
            Item_Style_For := 0;
            It.Decl_W := Box_Px (C, It.Style.Width, Pct_Base, It.Style, Across (It.Insets));
            It.Decl_H := Box_Px (C, It.Style.Height, Of_H, It.Style, Down (It.Insets));
            --  A table is no narrower than its content (CSS 2.1
            --  17.5.2.2), whatever its width and limits.
            if It.Style.Display in Table | Inline_Table then
               It.Least_W := It.Min_C;
               if It.Decl_W /= Pixel_Type'Last then
                  It.Decl_W := Pixel_Type'Max (It.Decl_W, It.Least_W);
               end if;
            end if;
         end;
      end loop;
      end return;
   end Measure_Items;

   procedure Item_Baselines (C : Layout_Context; Box : Rectangle; First, Last : out Pixel_Type) is
   begin
      if C.Item_Has_Base then
         First := C.Item_First_Base;
         Last := C.Item_Last_Base;
      else
         First := Box.Y + Box.Height;
         Last := First;
      end if;
   end Item_Baselines;

   procedure Join_Baselines (C : in out Layout_Context; First, Last : Pixel_Type) is
      Flow : Flow_State renames C.Flow;
   begin
      if not Flow.Has_Base then
         Flow.First_Base := First;
         Flow.Has_Base := True;
      end if;
      Flow.Last_Base := Last;
   end Join_Baselines;

   procedure Start_Pick
     (Pick : out Baseline_Pick; Rows : access constant Rectangle_Array) is
   begin
      Pick := (others => <>);
      if Rows /= null then
         Pick.Top := Pixel_Type'Last;
         Pick.Bottom := Pixel_Type'First;
         for R of Rows.all loop
            Pick.Top := Pixel_Type'Min (Pick.Top, R.Y);
            Pick.Bottom := Pixel_Type'Max (Pick.Bottom, R.Y + R.Height);
         end loop;
      end if;
   end Start_Pick;

   procedure Pick_Baselines
     (C     : Layout_Context;
      Pick  : in out Baseline_Pick;
      Items : Item_Measure_Array;
      I     : Positive;
      Box   : Rectangle;
      Rows  : access constant Rectangle_Array)
   is
      Item_First, Item_Last : Pixel_Type;
      In_First : constant Boolean := Rows = null or else Rows (I).Y <= Pick.Top + 0.5;
      In_Last  : constant Boolean :=
        Rows = null or else Rows (I).Y + Rows (I).Height >= Pick.Bottom - 0.5;
   begin
      Item_Baselines (C, Box, Item_First, Item_Last);
      if In_First
        and then (Pick.First_I = 0 or else Items (I).Style.Order < Items (Pick.First_I).Style.Order)
      then
         Pick.First_I := I;
         Pick.First := Item_First;
      end if;
      if In_Last
        and then (Pick.Last_I = 0 or else Items (I).Style.Order >= Items (Pick.Last_I).Style.Order)
      then
         Pick.Last_I := I;
         Pick.Last := Item_Last;
      end if;
   end Pick_Baselines;

   procedure Place_Items
     (C        : in out Layout_Context;
      Parent   : Node;
      Style    : Resolved_Style;
      Link     : String;
      Sources  : Item_Source_Vectors.Vector;
      Items    : Item_Measure_Array;
      Boxes    : Rectangle_Array;
      Pct_Base : Pixel_Type;
      Rows     : access constant Rectangle_Array := null)
   is
      Result : Document_Layout renames C.Result.all;
      Item_Style_For : Natural renames C.Item_Style_For;
      use type Ada.Containers.Count_Type;
      Pick : Baseline_Pick;
      Outer_Def_H : constant Pixel_Type := C.Block_Def_H;

      --  The height the container gave It is definite for what It holds
      --  (CSS Flexbox 9.8, CSS Grid 6.2): one stretched across, or
      --  flexed along a column of definite height.
      function Is_Definite (It : Item_Measure) return Boolean is
        (if Style.Display in Flex | Inline_Flex
           and then not Is_Row_Direction (Style.Flex_Direction)
         then C.Block_Def_H >= 0.0 and then not C.Def_Is_Fill
         else It.Decl_H = Pixel_Type'Last
           and then It.Style.Margin (Top).Kind /= Auto
           and then It.Style.Margin (Bottom).Kind /= Auto
           and then Used_Align_Self (It.Style.Align_Self, Style.Align_Items, Swapped => False)
                      in Normal | Stretch);
   begin
      Start_Pick (Pick, Rows);
      for I in Items'Range loop
         declare
            Src    : constant Item_Source := Sources.Element (I);
            Mark   : constant Ada.Containers.Count_Type := Result.Items.Length;
            Bottom : Pixel_Type;
            Extent : Pixel_Type;
         begin
            --  A grid item's percentage heights are of its cell; inside a
            --  trial it was measured without.
            if Rows /= null and then C.Open_Trial = null then
               C.Block_Def_H := Rows (I).Height;
            end if;
            Know_Item (C, Src, Items (I).Style);
            if Src.Element > 0 and then Items (I).Style.Order /= 0 then
               C.Item_Orders.Include (Src.Element, Integer (Items (I).Style.Order));
            end if;
            --  Inside a trial a measurement stands in: the box given is
            --  what counts, whatever the content makes of its height.
            Lay_Out_Item
              (C, Parent, Src, Style, Link, Boxes (I), Items (I).Flow_Margin,
               (if Rows = null then Pct_Base else Rows (I).Width), Normal_Sizing, Bottom, Extent,
               Stand_In => not Items (I).Replaced,
               --  A height flexed away from the declared one is the
               --  definite one (CSS Flexbox 9.8).
               Def_H    =>
                 (if Items (I).Replaced
                    or else (Items (I).Decl_H /= Pixel_Type'Last
                             and then Boxes (I).Height /= Items (I).Decl_H)
                    or else (C.Open_Trial = null and then Is_Definite (Items (I)))
                  then Boxes (I).Height else -1.0));
            Item_Style_For := 0;
            --  The item's own panel is the first thing it added; the
            --  box the layout gave it overrides its content.
            if Src.Element > 0
              and then not Items (I).Replaced
              and then Result.Items.Length > Mark
            then
               Result.Items.Reference (Positive (Mark) + 1).Geometry := Boxes (I);
            end if;
            Pick_Baselines (C, Pick, Items, I, Boxes (I), Rows);
         end;
      end loop;
      C.Block_Def_H := Outer_Def_H;
      if Pick.First_I /= 0 and then Pick.Last_I /= 0 then
         Join_Baselines (C, Pick.First, Pick.Last);
      end if;
   end Place_Items;

end Adi.Widget.Html_View.Layout_Items;
