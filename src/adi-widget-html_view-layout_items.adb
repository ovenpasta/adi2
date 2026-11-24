--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Adi.HTML_Floats;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Blocks; use Adi.Widget.Html_View.Layout_Blocks;

package body Adi.Widget.Html_View.Layout_Items is

   --  The link an item's content is in: its holder's, else Link.
   function Held_Link_Of (Src : Item_Source; Link : String) return String;

   function Sixty_Fourths (P : Pixel_Type) return Long_Integer;

   function First_Node (C : Layout_Context; Parent : Node; Src : Item_Source) return Positive
     with No_Inline;

   function Trial_Key_Of
     (C        : Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode;
      Width    : Pixel_Type) return Trial_Key;

   --  An item's style and margins.
   procedure Measure_Style
     (C        : Layout_Context;
      It       : in out Item_Measure;
      Src      : Item_Source;
      Style    : Resolved_Style;
      Pct_Base : Pixel_Type)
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

   --  Ends an item's flow: where it ended, and the flow around it back.
   procedure Close_Item_Flow
     (C      : in out Layout_Context;
      Outer  : Flow_State;
      Bottom : out Pixel_Type;
      Extent : out Pixel_Type)
     with No_Inline;

   --  The measurement kept for Key, if any, in R.
   function Kept_Trial
     (C : in out Layout_Context; Key : Trial_Key; R : in out Trial_Result) return Boolean
     with No_Inline;

   procedure Mark_Trial (C : Layout_Context; M : out Trial_Marks)
     with No_Inline;

   --  Throws away what a trial laid out, and keeps its result for Key.
   procedure Undo_Trial
     (C : in out Layout_Context; M : Trial_Marks; Key : Trial_Key; R : in out Trial_Result)
     with No_Inline;

   --  Returns null with the kept measurement in Bottom and Extent,
   --  else a new trial state with the marks taken.
   function Open_Trial
     (C        : in out Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode;
      Width    : Pixel_Type;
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
      Extent       : out Pixel_Type);

   function Is_Atomic (Tag : String) return Boolean is
     (Tag = "img" or else Tag = "svg" or else Tag = "hr");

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
         C : Node renames Self.Nodes.Constant_Reference (Idx).Element.all;
      begin
         Has_Text := False;
         Style_H := Default_Handle;
         Link := Holder_Link;
         if C.Kind = Element_Node then
            declare
               S : constant Resolved_Style := Element_Style (Item_Sources.C, Idx, Holder_Style);
            begin
               if S.Display = Display_Contents then
                  Kind := Contents_Child;
                  Style_H := Intern (S);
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

   function Sixty_Fourths (P : Pixel_Type) return Long_Integer is
     (Long_Integer (Long_Float'Rounding (Long_Float (P) * 64.0)));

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
      Width    : Pixel_Type) return Trial_Key
   is
     ((Node   => First_Node (C, Parent, Src),
       Sizing => Sizing,
       Width  => (if Sizing = Normal_Sizing then Sixty_Fourths (Width) else 0),
       Base   => Sixty_Fourths (Pct_Base),
       Captionless => C.Captionless));

   function Tag_Of (C : Layout_Context; Src : Item_Source) return String is
     (if Src.Element > 0
      then To_String (C.View.all.Nodes (Src.Element).Tag_Name)
      else "");

   procedure Measure_Style
     (C        : Layout_Context;
      It       : in out Item_Measure;
      Src      : Item_Source;
      Style    : Resolved_Style;
      Pct_Base : Pixel_Type)
   is
   begin
      It.Style :=
        (if Src.Element > 0 then Element_Style (C, Src.Element, Style)
         else Resolve_Element_Style (Empty_Style, Style, True));
      It.Margin :=
        (if Src.Element > 0 and then Tag_Of (C, Src) /= "hr"
         then Resolve_Margin_Edges (C, It.Style.Margin, It.Style, Pct_Base)
         else Zero_Edges);
      It.Flow_Margin :=
        (if Is_Atomic (Tag_Of (C, Src)) then Zero_Edges else It.Margin);
   end Measure_Style;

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
         Y                    => Box.Y - Pixel_Type'Max (0.0, Margin.Top),
         Line_Base_H          => Outer.Line_Base_H,
         Line_Base_Ascent     => Outer.Line_Base_Ascent,
         Line_Base_Descent    => Outer.Line_Base_Descent,
         Current_Line_H       => Outer.Line_Base_H,
         Current_Line_Ascent  => Outer.Line_Base_Ascent,
         Current_Line_Descent => Outer.Line_Base_Descent,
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

   procedure Close_Item_Flow
     (C      : in out Layout_Context;
      Outer  : Flow_State;
      Bottom : out Pixel_Type;
      Extent : out Pixel_Type)
   is
      Flow : Flow_State renames C.Flow;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
   begin
      --  Text, or an image, left on an unfinished line.
      if Has_Line_Content (C) or else Pending_Space then
         New_Line (C);
      end if;

      --  Its floats are inside it.
      Bottom := Adi.HTML_Floats.Bottom (Flow.Floats, Flow.Y);
      Extent := Flow.Extent;
      C.Item_Has_Base := Flow.Has_Base;
      C.Item_First_Base := Flow.First_Base;
      C.Item_Last_Base := Flow.Last_Base;
      Flow := Outer;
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
      Extent       : out Pixel_Type)
   is
      Flow : Flow_State renames C.Flow;
      Outer : Flow_State_Access := new Flow_State'(Flow);
   begin
      Open_Item_Flow (C, Outer.all, Box, Margin, Pct_Base, Sizing);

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

   function Kept_Trial
     (C : in out Layout_Context; Key : Trial_Key; R : in out Trial_Result) return Boolean
   is
      Self : Html_View renames C.View.all;
      Unloaded_Images : Source_Vectors.Vector renames C.Unloaded_Images;
      Found : constant Trial_Maps.Cursor := Self.Trials.Find (Key);
   begin
      if Trial_Maps.Has_Element (Found) then
         Unloaded_Images.Append_Vector (Trial_Maps.Element (Found).Unloaded);
         R := Trial_Maps.Element (Found);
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
      Unloaded_Images : Source_Vectors.Vector renames C.Unloaded_Images;
   begin
      Self.Stats.Trials := Self.Stats.Trials + 1;
      M.Items := Result.Items.Length;
      M.Links := Result.Links.Length;
      M.Lists := List_Stack;
      M.Absolutes := Absolutes.Length;
      M.Floats := Float_Ranges.Length;
      M.Atomics := C.Atomic_Ranges.Length;
      M.Shifts := Shifts.Length;
      M.Clips := Clips.Length;
      M.Masks := Masked.Length;
      M.Unloaded := Natural (Unloaded_Images.Length);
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
      Unloaded_Images : Source_Vectors.Vector renames C.Unloaded_Images;
   begin
      Result.Items.Set_Length (M.Items);
      Result.Links.Set_Length (M.Links);
      Absolutes.Set_Length (M.Absolutes);
      Float_Ranges.Set_Length (M.Floats);
      C.Atomic_Ranges.Set_Length (M.Atomics);
      Shifts.Set_Length (M.Shifts);
      Clips.Set_Length (M.Clips);
      Masked.Set_Length (M.Masks);
      List_Stack := M.Lists;
      --  Each once: an item nested in many measured ones repeats.
      for K in M.Unloaded + 1 .. Natural (Unloaded_Images.Length) loop
         if not R.Unloaded.Contains (Unloaded_Images (K)) then
            R.Unloaded.Append (Unloaded_Images (K));
         end if;
      end loop;
      Self.Trials.Insert (Key, R);
   end Undo_Trial;

   function Open_Trial
     (C        : in out Layout_Context;
      Parent   : Node;
      Src      : Item_Source;
      Pct_Base : Pixel_Type;
      Sizing   : Sizing_Mode;
      Width    : Pixel_Type;
      Bottom   : out Pixel_Type;
      Extent   : out Pixel_Type) return Trial_State_Access
   is
      --  Margin follows from Pct_Base, so the key need not carry it.
      Key : constant Trial_Key := Trial_Key_Of (C, Parent, Src, Pct_Base, Sizing, Width);
      R   : Trial_Result;
      T   : Trial_State_Access;
   begin
      if Kept_Trial (C, Key, R) then
         Bottom := R.Bottom;
         Extent := R.Extent;
         return null;
      end if;
      Bottom := 0.0;
      Extent := 0.0;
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
      Undo_Trial (C, T.Marks, T.Key, T.R);
      Bottom := T.R.Bottom;
      Extent := T.R.Extent;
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
      Extent       : out Pixel_Type)
   is
      T : Trial_State_Access :=
        Open_Trial (C, Parent, Src, Pct_Base, Sizing, Width, Bottom, Extent);
   begin
      if T = null then
         return;
      end if;
      Lay_Out_Item
        (C, Parent, Src, Parent_Style, "", (0.0, 0.0, Width, 0.0), Margin,
         Pct_Base, Sizing, T.R.Bottom, T.R.Extent);
      Close_Trial (C, T, Bottom, Extent);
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
      Width        : Pixel_Type) return Pixel_Type
   is
      Bottom, Extent : Pixel_Type;
   begin
      Trial (C, Parent, Src, Parent_Style, Margin, Pct_Base,
             Normal_Sizing, Width, Bottom, Extent);
      return Pixel_Type'Max (0.0, Bottom);
   end Height_At;

   function Measure_Items
     (C        : in out Layout_Context;
      Parent   : Node;
      Style    : Resolved_Style;
      Sources  : Item_Source_Vectors.Vector;
      Pct_Base : Pixel_Type;
      Of_H     : Pixel_Type) return Item_Measure_Array
   is
      Item_Style_For : Natural renames C.Item_Style_For;
   begin
      --  Built where it is returned, off the stack.
      return Items : Item_Measure_Array (1 .. Natural (Sources.Length)) do
      for I in Items'Range loop
         declare
            Src : constant Item_Source := Sources.Element (I);
            It  : Item_Measure renames Items (I);
         begin
            Measure_Style (C, It, Src, Style, Pct_Base);
            Know_Item (C, Src, It.Style);
            Content_Widths
              (C, Parent, Src, Style, It.Flow_Margin, Pct_Base, It.Min_C, It.Max_C);
            Item_Style_For := 0;
            It.Decl_W := Declared_Px (C, It.Style.Width, Pct_Base, It.Style);
            It.Decl_H := Declared_Px (C, It.Style.Height, Of_H, It.Style);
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
   begin
      Start_Pick (Pick, Rows);
      for I in Items'Range loop
         declare
            Src    : constant Item_Source := Sources.Element (I);
            Mark   : constant Ada.Containers.Count_Type := Result.Items.Length;
            Bottom : Pixel_Type;
            Extent : Pixel_Type;
         begin
            Know_Item (C, Src, Items (I).Style);
            Lay_Out_Item
              (C, Parent, Src, Style, Link, Boxes (I), Items (I).Flow_Margin,
               Pct_Base, Normal_Sizing, Bottom, Extent);
            Item_Style_For := 0;
            --  The item's own panel is the first thing it added; the
            --  box the layout gave it overrides its content.
            if Src.Element > 0
              and then not Is_Atomic (Tag_Of (C, Src))
              and then Result.Items.Length > Mark
            then
               Result.Items.Reference (Positive (Mark) + 1).Geometry := Boxes (I);
            end if;
            Pick_Baselines (C, Pick, Items, I, Boxes (I), Rows);
         end;
      end loop;
      if Pick.First_I /= 0 and then Pick.Last_I /= 0 then
         Join_Baselines (C, Pick.First, Pick.Last);
      end if;
   end Place_Items;

end Adi.Widget.Html_View.Layout_Items;
