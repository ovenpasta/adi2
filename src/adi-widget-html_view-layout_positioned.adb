--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Adi.CSS_Calc;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Layout_Table; use Adi.Widget.Html_View.Layout_Table;

package body Adi.Widget.Html_View.Layout_Positioned is

   procedure Enqueue_Absolute
     (C            : in out Layout_Context;
      Element      : Positive;
      Parent_Style : Resolved_Style;
      Link         : String;
      Block_Level  : Boolean;
      Fixed        : Boolean) is
      Link_Node : Natural renames C.Link_Node;
      Open_Containing : Node_Index_Vectors.Vector renames C.Open_Containing;
      Absolutes : Absolute_Vectors.Vector renames C.Absolutes;
      Rel_DX : Pixel_Type renames C.Rel_DX;
      Rel_DY : Pixel_Type renames C.Rel_DY;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
   begin
      Absolutes.Append
        (Absolute_Entry'
           (Element      => Element,
            Parent_Style => Parent_Style,
            Link         => To_Unbounded_String (Link),
            Static_X     => (if Block_Level then Block_Left else X) + Rel_DX,
            Static_Y     =>
              (if not Block_Level then Y
               elsif Has_Line_Content (C) then Y + Current_Line_H
               else Y + Pending_Margin (C)) + Rel_DY,
            Block        =>
              (if Fixed or else Open_Containing.Is_Empty then 0
               else Open_Containing.Last_Element),
            Link_Node    => Link_Node));
   end Enqueue_Absolute;

   procedure Enqueue_Absolute_Children
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style; Link : String) is
      Self : Html_View renames C.View.all;
   begin
      for Idx of Parent.Children loop
         if Idx > 0 and then Self.Nodes (Idx).Kind = Element_Node then
            declare
               S : constant Resolved_Style := Element_Style (C, Idx, Parent_Style);
            begin
               --  Those of a display: contents child are its own.
               if S.Display = Display_Contents then
                  Enqueue_Absolute_Children (C, With_Generated (Self, Idx), S, Link);
               elsif S.Display /= Display_None and then S.Position in Absolute | Fixed then
                  Enqueue_Absolute (C, Idx, Parent_Style, Link, Block_Level => True,
                                    Fixed => S.Position = Fixed);
               end if;
            end;
         end if;
      end loop;
   end Enqueue_Absolute_Children;

   procedure Enqueue_Sourced_Absolutes
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style; Link : String) is
      Sourced_Absolutes : Node_Index_Vectors.Vector renames C.Sourced_Absolutes;
      Sourced_Contents : Boolean renames C.Sourced_Contents;
   begin
      if Sourced_Contents then
         Enqueue_Absolute_Children (C, Parent, Parent_Style, Link);
         return;
      end if;
      for K in 1 .. Natural (Sourced_Absolutes.Length) / 2 loop
         Enqueue_Absolute
           (C, Sourced_Absolutes (2 * K - 1), Parent_Style, Link, Block_Level => True,
            Fixed => Sourced_Absolutes (2 * K) = 1);
      end loop;
   end Enqueue_Sourced_Absolutes;

   procedure Raise_Floats (C : Layout_Context) is
      Result : Document_Layout renames C.Result.all;
      Float_Ranges : Item_Range_Vectors.Vector renames C.Float_Ranges;
      Absolute_Ranges : Item_Range_Vectors.Vector renames C.Absolute_Ranges;
      Flow_Items : Natural renames C.Flow_Items;
      Count    : constant Natural := Natural (Result.Items.Length);
      --  Where the outermost float, and the atomic inline's content,
      --  starting at an item ends; 0 for none.
      Float_End_H  : Heap_Indices.Holder (1, Count);
      Float_End    : Index_Array renames Float_End_H.Data.all;
      Atomic_End_H : Heap_Indices.Holder (1, Count);
      Atomic_End   : Index_Array renames Atomic_End_H.Data.all;
      Moved    : Items_List.Vector;

      --  Items First .. Last in the order they paint: when Lift, the
      --  floats among them after the rest; an atomic inline's content
      --  as a whole where it is, the floats inside it after the rest of
      --  it. Recurses once per atomic inline nested, as deep as the
      --  document's elements nest (Max_Depth).
      procedure Emit (First, Last : Natural; Lift : Boolean) is
         Back : Item_Range_Vectors.Vector;
         K    : Natural := First;
      begin
         while K <= Last loop
            if Lift and then Float_End (K) /= 0 then
               Back.Append (Item_Range'(First => K, Last => Float_End (K)));
               K := Float_End (K) + 1;
            elsif Atomic_End (K) /= 0 then
               Moved.Append (Result.Items (K));
               Emit (K + 1, Atomic_End (K), Lift => True);
               K := Atomic_End (K) + 1;
            else
               Moved.Append (Result.Items (K));
               K := K + 1;
            end if;
         end loop;
         for R of Back loop
            Emit (R.First, R.Last, Lift => False);
         end loop;
      end Emit;

      Next : Positive := Flow_Items + 1;
   begin
      if Float_Ranges.Is_Empty then
         return;
      end if;
      for R of Float_Ranges loop
         if R.First <= Count then
            Float_End (R.First) := Natural'Max (Float_End (R.First), Natural'Min (R.Last, Count));
         end if;
      end loop;
      for R of C.Atomic_Ranges loop
         if R.First <= Count and then R.Last <= Count then
            Atomic_End (R.First) := Natural'Max (Atomic_End (R.First), R.Last);
         end if;
      end loop;
      Emit (1, Flow_Items, Lift => True);
      --  The absolutes' ranges follow one another, from the flow's end.
      for R of Absolute_Ranges loop
         Emit (Next, R.First - 1, Lift => True);
         Emit (R.First, R.Last, Lift => True);
         Next := R.Last + 1;
      end loop;
      Emit (Next, Count, Lift => True);
      Result.Items := Moved;
   end Raise_Floats;

   procedure Apply_Clips (C : Layout_Context) is
      Result : Document_Layout renames C.Result.all;
      Clips : Clip_Vectors.Vector renames C.Clips;
      function Meet (A, B : Rectangle) return Rectangle is
         X1 : constant Pixel_Type := Pixel_Type'Max (A.X, B.X);
         Y1 : constant Pixel_Type := Pixel_Type'Max (A.Y, B.Y);
         X2 : constant Pixel_Type := Pixel_Type'Min (A.X + A.Width, B.X + B.Width);
         Y2 : constant Pixel_Type := Pixel_Type'Min (A.Y + A.Height, B.Y + B.Height);
      begin
         return (X1, Y1, Pixel_Type'Max (0.0, X2 - X1), Pixel_Type'Max (0.0, Y2 - Y1));
      end Meet;

      Far : constant Pixel_Type := 1.0E7;
   begin
      for C of Clips loop
         declare
            G   : constant Rectangle := Result.Items (C.Panel).Geometry;
            Box : constant Rectangle :=
              (X      => (if C.Clip_X then G.X + C.Border.Left else -Far),
               Y      => (if C.Clip_Y then G.Y + C.Border.Top else -Far),
               Width  =>
                 (if C.Clip_X
                  then Pixel_Type'Max (0.0, G.Width - C.Border.Left - C.Border.Right)
                  else 2.0 * Far),
               Height =>
                 (if C.Clip_Y
                  then Pixel_Type'Max (0.0, G.Height - C.Border.Top - C.Border.Bottom)
                  else 2.0 * Far));
         begin
            for K in C.First_Item .. Natural'Min (C.Last_Item, Natural (Result.Items.Length)) loop
               declare
                  It : Item renames Result.Items.Reference (K);
               begin
                  It.Clip := (if It.Has_Clip then Meet (It.Clip, Box) else Box);
                  It.Has_Clip := True;
               end;
            end loop;
            for K in C.First_Link .. Natural'Min (C.Last_Link, Natural (Result.Links.Length)) loop
               Result.Links.Reference (K).Geometry :=
                 Meet (Result.Links (K).Geometry, Box);
            end loop;
         end;
      end loop;
   end Apply_Clips;

   procedure Apply_Shifts (C : Layout_Context) is
      Result : Document_Layout renames C.Result.all;
      Shifts : Shift_Vectors.Vector renames C.Shifts;
   begin
      for S of Shifts loop
         for K in S.First_Item .. Natural'Min (S.Last_Item, Natural (Result.Items.Length)) loop
            Result.Items.Reference (K).Geometry.X := Result.Items (K).Geometry.X + S.DX;
            Result.Items.Reference (K).Geometry.Y := Result.Items (K).Geometry.Y + S.DY;
         end loop;
         for K in S.First_Link .. Natural'Min (S.Last_Link, Natural (Result.Links.Length)) loop
            Result.Links.Reference (K).Geometry.X := Result.Links (K).Geometry.X + S.DX;
            Result.Links.Reference (K).Geometry.Y := Result.Links (K).Geometry.Y + S.DY;
         end loop;
      end loop;
   end Apply_Shifts;

   procedure Lay_Out_Absolutes (C : in out Layout_Context) is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Content : Rectangle renames C.Content;
      Link_Node : Natural renames C.Link_Node;
      Clips : Clip_Vectors.Vector renames C.Clips;
      Open_Clip : Natural renames C.Open_Clip;
      Containing : Containing_Vectors.Vector renames C.Containing;
      Absolutes : Absolute_Vectors.Vector renames C.Absolutes;
      Absolute_Ranges : Item_Range_Vectors.Vector renames C.Absolute_Ranges;
      use type Ada.Containers.Count_Type;
      I : Positive := 1;
   begin
      while I <= Natural (Absolutes.Length) loop
         declare
            E     : constant Absolute_Entry := Absolutes (I);
            function Padding_Box (C : Containing_Block) return Rectangle is
               G : constant Rectangle := Result.Items (C.Panel).Geometry;
            begin
               return
                 (X      => G.X + C.Border.Left + C.DX,
                  Y      => G.Y + C.Border.Top + C.DY,
                  Width  => Pixel_Type'Max (0.0, G.Width - C.Border.Left - C.Border.Right),
                  Height => Pixel_Type'Max (0.0, G.Height - C.Border.Top - C.Border.Bottom));
            end Padding_Box;

            --  Its padding box, where it will end up.
            CB    : constant Rectangle :=
              (if E.Block = 0 then (0.0, 0.0, Content.Width, Content.Height)
               else Padding_Box (Containing (E.Block)));
            Style : constant Resolved_Style := Element_Style (C, E.Element, E.Parent_Style);
            Font  : constant Pixel_Type := Local_Font_Size_Px (C, Style);
            N     : Node;
            Src   : constant Item_Source := (Element => E.Element, First => 1, Last => 1, others => <>);
            M     : constant Edge_Pixels :=
              Resolve_Margin_Edges (C, Style.Margin, Style, CB.Width);
            Pad   : constant Edge_Pixels :=
              Resolve_Box_Edges (C, Style.Padding, Style, CB.Width);
            Brd   : constant Edge_Pixels := Border_Edges (C, Style);
            --  A height leaves the content no less than nothing, so the
            --  box keeps its padding and border, as in flow (CSS 2.1
            --  10.6.4).
            Insets_H : constant Pixel_Type := Pad.Top + Pad.Bottom + Brd.Top + Brd.Bottom;

            function Px (V : Inset_Value; Of_Size : Pixel_Type) return Pixel_Type is
              (if V.Kind = Fixed
                 and then (not Adi.CSS_Calc.Has_Percent (V.Length) or else Of_Size > 0.0)
               then Local_Length_To_Px (C, V.Length, Of_Size, Font)
               else Pixel_Type'Last);

            None : constant Pixel_Type := Pixel_Type'Last;
            L : constant Pixel_Type := Px (Style.Left, CB.Width);
            R : constant Pixel_Type := Px (Style.Right, CB.Width);
            T : constant Pixel_Type := Px (Style.Top, CB.Height);
            B : constant Pixel_Type := Px (Style.Bottom, CB.Height);

            function Clamped
              (V : Pixel_Type; Min_S, Max_S : Size_Value; Of_Size : Pixel_Type)
               return Pixel_Type
            is
               Lo : constant Pixel_Type := Declared_Px (C, Min_S, Of_Size, Style);
            begin
               return Pixel_Type'Max
                 ((if Lo = None then 0.0 else Lo),
                  Pixel_Type'Min (V, Declared_Px (C, Max_S, Of_Size, Style)));
            end Clamped;

            Is_Table : constant Boolean := Style.Display in Table | Inline_Table;
            W, H, Box_X, Box_Y : Pixel_Type;
            Bottom, Extent     : Pixel_Type;
            Min_C, Max_C       : Pixel_Type := 0.0;
            Mark : constant Ada.Containers.Count_Type := Result.Items.Length;
         begin
            Copy_Node (Self, E.Element, N);
            W := Declared_Px (C, Style.Width, CB.Width, Style);
            --  A table is measured whatever its width: none is narrower
            --  than its content (CSS 2.1 17.5.2.2).
            if Is_Table then
               Table_Content_Widths
                 (C, N, E.Element, E.Parent_Style, M, CB.Width, Min_C, Max_C);
            elsif W = None and then (L = None or else R = None) then
               Content_Widths (C, N, Src, E.Parent_Style, M, CB.Width, Min_C, Max_C);
            end if;
            if W = None then
               if L /= None and then R /= None then
                  W := Pixel_Type'Max (0.0, CB.Width - L - R - M.Left - M.Right);
               else
                  declare
                     Room : constant Pixel_Type := Pixel_Type'Max
                       (0.0, CB.Width - (if L = None then 0.0 else L)
                             - (if R = None then 0.0 else R) - M.Left - M.Right);
                  begin
                     W := Pixel_Type'Min (Max_C, Pixel_Type'Max (Min_C, Room));
                  end;
               end if;
            end if;
            W := Clamped (W, Style.Min_Width, Style.Max_Width, CB.Width);
            if Is_Table then
               W := Pixel_Type'Max (W, Min_C);
            end if;

            H := Declared_Px (C, Style.Height, CB.Height, Style);
            if H = None and then T /= None and then B /= None then
               H := Pixel_Type'Max (0.0, CB.Height - T - B - M.Top - M.Bottom);
            end if;
            if H /= None then
               H := Pixel_Type'Max
                 (Insets_H, Clamped (H, Style.Min_Height, Style.Max_Height, CB.Height));
            end if;

            Box_X :=
              (if L /= None then CB.X + L + M.Left
               elsif R /= None then CB.X + CB.Width - R - M.Right - W
               else E.Static_X + M.Left);
            Box_Y :=
              (if T /= None then CB.Y + T + M.Top
               elsif B /= None then
                 CB.Y + CB.Height - B - M.Bottom
                 - (if H /= None then H
                    else Height_At (C, N, Src, E.Parent_Style, M, CB.Width, W))
               else E.Static_Y + M.Top);

            declare
               --  The clips at or around its containing block clip it,
               --  and whatever it positions in turn.
               Outer_Clip : constant Natural :=
                 (if E.Block = 0 then 0 else Containing (E.Block).Clip);
               Link_Mark  : constant Natural := Natural (Result.Links.Length);
               C          : Natural := Outer_Clip;
            begin
               Link_Node := E.Link_Node;
               Open_Clip := Outer_Clip;
               Lay_Out_Item
                 (Lay_Out_Absolutes.C, N, Src, E.Parent_Style, To_String (E.Link), (Box_X, Box_Y, W, 0.0), M,
                  CB.Width, Normal_Sizing, Bottom, Extent);
               Link_Node := 0;
               Open_Clip := 0;
               while C /= 0 loop
                  declare
                     Around : constant Clip_Entry := Clips (C);
                  begin
                     Clips.Append
                       (Clip_Entry'
                          (Panel      => Around.Panel,
                           Border     => Around.Border,
                           Clip_X     => Around.Clip_X,
                           Clip_Y     => Around.Clip_Y,
                           First_Item => Natural (Mark) + 1,
                           Last_Item  => Natural (Result.Items.Length),
                           First_Link => Link_Mark + 1,
                           Last_Link  => Natural (Result.Links.Length),
                           Parent     => 0));
                     C := Around.Parent;
                  end;
               end loop;
            end;

            --  Its own panel is the first thing it added.
            if H /= None and then Result.Items.Length > Mark then
               Result.Items.Reference (Positive (Mark) + 1).Geometry.Height := H;
            end if;
            if Result.Items.Length > Mark then
               Absolute_Ranges.Append
                 (Item_Range'(First => Positive (Mark) + 1,
                              Last  => Positive (Result.Items.Length)));
            end if;
         end;
         I := I + 1;
      end loop;
   end Lay_Out_Absolutes;

end Adi.Widget.Html_View.Layout_Positioned;
