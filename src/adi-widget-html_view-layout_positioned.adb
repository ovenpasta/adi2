--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Ada.Unchecked_Deallocation;
with Adi.CSS_Calc;
with Adi.Grid_Placement;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Layout_Table; use Adi.Widget.Html_View.Layout_Table;
with Adi.Widget.Html_View.Replaced;     use Adi.Widget.Html_View.Replaced;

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
      Block_Right : Pixel_Type renames C.Flow.Block_Right;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Fixed_Block : Natural := C.Fixed_Block;
   begin
      for B of Open_Containing loop
         if C.Containing (B).Fixed then
            Fixed_Block := B;
         end if;
      end loop;
      Absolutes.Append
        (Absolute_Entry'
           (Element      => Element,
            Parent_Style => Parent_Style,
            Link         => To_Unbounded_String (Link),
            Static_X     => (if Block_Level then Block_Left else X) + Rel_DX,
            Static_Y     =>
              (if not Block_Level then Y
               elsif Has_Line_Content (C) then Y + Height (C.Flow.Current_Line)
               else Y + Pending_Margin (C)) + Rel_DY,
            Static_RTL   => Block_Level and then C.Flow.Current_Line_RTL,
            Static_Right => Block_Right + Rel_DX,
            Block        =>
              (if Fixed then Fixed_Block
               elsif Open_Containing.Is_Empty then 0
               else Open_Containing.Last_Element),
            Fixed_Block  => Fixed_Block,
            Link_Node    => Link_Node,
            Layer        => Natural (C.Layers.Length) + 1,
            others       => <>));
      --  Its place among the layers is where the flow met it.
      C.Layers.Append (Paint_Layer'(Element => Element, Parent => C.Open_Layer, others => <>));
   end Enqueue_Absolute;

   procedure Enqueue_Absolute_Children
     (C      : in out Layout_Context;
      Parent : Node; Parent_Style : Resolved_Style; Link : String) is
      Self : Html_View renames C.View.all;
   begin
      for Idx of Parent.Children loop
         if Idx > 0 and then Self.Doc.Nodes (Idx).Kind = Element_Node then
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
      Parent : Node; Parent_Style : Resolved_Style; Link : String;
      Panel  : Positive; Insets : Edge_Pixels)
   is
      Sourced_Absolutes : Node_Index_Vectors.Vector renames C.Sourced_Absolutes;
      Sourced_Contents : Boolean renames C.Sourced_Contents;
      First : constant Positive := Natural (C.Absolutes.Length) + 1;
   begin
      if Sourced_Contents then
         Enqueue_Absolute_Children (C, Parent, Parent_Style, Link);
      else
         for K in 1 .. Natural (Sourced_Absolutes.Length) / 2 loop
            Enqueue_Absolute
              (C, Sourced_Absolutes (2 * K - 1), Parent_Style, Link, Block_Level => True,
               Fixed => Sourced_Absolutes (2 * K) = 1);
         end loop;
      end if;
      if First <= Natural (C.Absolutes.Length) then
         declare
            Container : constant Aligning_Parent :=
              (Is_Set => True, Style => Intern_Used (Parent_Style),
               Panel  => Panel, Insets => Insets);
         begin
            for K in First .. Natural (C.Absolutes.Length) loop
               C.Absolutes.Reference (K).Container := Container;
            end loop;
         end;
      end if;
   end Enqueue_Sourced_Absolutes;

   procedure Open_Layer
     (C            : in out Layout_Context;
      Element      : Positive;
      Style        : Resolved_Style;
      Parent_Style : Resolved_Style;
      Item         : Boolean;
      Inline       : Boolean;
      Layer        : out Natural;
      Outer        : out Natural)
   is
      Positioned : constant Boolean := Style.Position /= Static;
      In_Box     : constant Boolean :=
        Item and then Parent_Style.Display in Flex | Inline_Flex | Grid | Inline_Grid
                                            | Display_Contents;
      Has_Level  : constant Boolean :=
        (Positioned or else In_Box) and then Style.Z_Index /= Auto_Z_Index;
      Moved      : constant Boolean :=
        not Inline and then Style.Translation /= No_Value_Ref;
      Context    : constant Boolean :=
        Has_Level
        or else Moved
        or else Style.Position in Fixed | Sticky
        or else Style.Opacity < Parent_Style.Opacity
        or else Style.Mask_Image.Kind /= No_Image;
   begin
      Outer := C.Open_Layer;
      if not Positioned and then not Context then
         Layer := 0;
         return;
      end if;
      if Item and then C.Absolute_Layer in 1 .. Natural (C.Layers.Length)
        and then C.Layers (C.Absolute_Layer).Element = Element
      then
         Layer := C.Absolute_Layer;
         C.Absolute_Layer := 0;
      else
         C.Layers.Append (Paint_Layer'(Element => Element, Parent => C.Open_Layer, others => <>));
         Layer := Natural (C.Layers.Length);
      end if;
      declare
         L : Paint_Layer renames C.Layers.Reference (Layer);
      begin
         L.First_Item := Natural (C.Result.Items.Length) + 1;
         L.First_Link := Natural (C.Result.Links.Length) + 1;
         L.Level := (if Has_Level then Integer (Style.Z_Index) else 0);
         L.Context := Context;
         if Moved then
            L.Translation := Style.Translation;
            L.Font := Local_Font_Size_Px (C, Style);
            C.Moved := True;
         end if;
      end;
      C.Open_Layer := Layer;
   end Open_Layer;

   procedure Close_Layer (C : in out Layout_Context; Layer, Outer : Natural) is
      L : Paint_Layer renames C.Layers.Reference (Layer);
   begin
      L.Last_Item := Natural (C.Result.Items.Length);
      L.Last_Link := Natural (C.Result.Links.Length);
      C.Open_Layer := Outer;
   end Close_Layer;

   --  What Order_Paint works with, on the heap: for each item, where the
   --  outermost float and the atomic inline's content starting there
   --  end, the outermost layer starting there that is not the first
   --  thing of the layer around it, the layer painting it when another
   --  than the one whose range it is in (that layer + 1, else 0), the
   --  next background item of its layer, and whether it is placed; the
   --  same for links; for each layer, the layer inside it starting where
   --  it starts, by items and by links, its first child and next
   --  sibling in tree order, its place in tree order and its first
   --  background item; the items another layer paints, but backgrounds,
   --  in order; the layers of a stacking context waiting for their
   --  level, sorted by it; and the floats waiting to be placed.
   type Paint_State (Count, Links, Layers, Owned : Natural) is limited record
      Float_End, Atomic_End, Start_Of : Heap_Indices.Holder (1, Count);
      Owner, Next_Background          : Heap_Indices.Holder (1, Count);
      Done                            : Heap_Flags.Holder (1, Count);
      Link_Start_Of                   : Heap_Indices.Holder (1, Links);
      Link_Done                       : Heap_Flags.Holder (1, Links);
      Same_Start, Link_Same_Start     : Heap_Indices.Holder (1, Layers);
      First_Child, Next_Sibling, Place : Heap_Indices.Holder (1, Layers);
      First_Background                : Heap_Indices.Holder (1, Layers);
      Root_Child                      : Natural := 0;
      Moved_Out                       : Heap_Indices.Holder (1, Owned);
      Moved_Out_Count                 : Natural := 0;
      Leveled                         : Heap_Paint_Keys.Holder (1, Layers);
      Leveled_Top                     : Natural := 0;
      Back                            : Item_Range_Vectors.Vector;
      Moved                           : Items_List.Vector;
      Moved_Links                     : Link_Fragment_Vectors.Vector;
      Canvas                          : Natural := 0;
   end record;

   type Paint_State_Access is access Paint_State;
   procedure Free is new Ada.Unchecked_Deallocation (Paint_State, Paint_State_Access);

   function Has_Items (C : Layout_Context; L : Positive) return Boolean is
     (C.Layers (L).First_Item >= 1
      and then C.Layers (L).First_Item <= C.Layers (L).Last_Item
      and then C.Layers (L).Last_Item <= Natural (C.Result.Items.Length));

   function Has_Links (C : Layout_Context; L : Positive) return Boolean is
     (C.Layers (L).First_Link >= 1
      and then C.Layers (L).First_Link <= C.Layers (L).Last_Link
      and then C.Layers (L).Last_Link <= Natural (C.Result.Links.Length));

   procedure Take (S : in out Paint_State; C : Layout_Context; K : Positive) is
   begin
      if not S.Done.Data (K) then
         S.Done.Data (K) := True;
         S.Moved.Append (C.Result.Items (K));
      end if;
   end Take;

   --  A layer's fields, read without copying its entry into the frame
   --  of the recursion calling these.
   function Item_First (C : Layout_Context; L : Positive) return Natural
     with No_Inline;
   function Item_First (C : Layout_Context; L : Positive) return Natural is
     (C.Layers.Constant_Reference (L).First_Item);
   function Item_Last (C : Layout_Context; L : Positive) return Natural
     with No_Inline;
   function Item_Last (C : Layout_Context; L : Positive) return Natural is
     (C.Layers.Constant_Reference (L).Last_Item);
   function Is_Context (C : Layout_Context; L : Positive) return Boolean
     with No_Inline;
   function Is_Context (C : Layout_Context; L : Positive) return Boolean is
     (C.Layers.Constant_Reference (L).Context);
   function Level_Of (C : Layout_Context; L : Positive) return Integer
     with No_Inline;
   function Level_Of (C : Layout_Context; L : Positive) return Integer is
     (C.Layers.Constant_Reference (L).Level);
   function Holds_Items (C : Layout_Context; L : Positive) return Boolean
     with No_Inline;
   function Holds_Items (C : Layout_Context; L : Positive) return Boolean is
     (Has_Items (C, L));

   --  The layer inside L starting at item K, 0 for none.
   function Child_At (S : Paint_State; C : Layout_Context; L : Natural; K : Positive) return Natural is
     (if L /= 0 and then K = Item_First (C, L) then S.Same_Start.Data (L)
      else S.Start_Of.Data (K));

   --  The items First .. Last that L paints though a layer inside it
   --  holds them: an outer box's fragments kept while that layer was
   --  open, painted where L's content passes the layer.
   procedure Take_Moved_Out
     (S : in out Paint_State; C : Layout_Context; L : Natural; First, Last : Positive)
     with No_Inline;

   procedure Take_Moved_Out
     (S : in out Paint_State; C : Layout_Context; L : Natural; First, Last : Positive)
   is
      Lo : Positive := 1;
      Hi : Natural := S.Moved_Out_Count;
   begin
      --  The first at or after First.
      while Lo <= Hi loop
         declare
            Mid : constant Positive := (Lo + Hi) / 2;
         begin
            if S.Moved_Out.Data (Mid) < First then
               Lo := Mid + 1;
            else
               Hi := Mid - 1;
            end if;
         end;
      end loop;
      for I in Lo .. S.Moved_Out_Count loop
         exit when S.Moved_Out.Data (I) > Last;
         if S.Owner.Data (S.Moved_Out.Data (I)) = L + 1 then
            Take (S, C, S.Moved_Out.Data (I));
         end if;
      end loop;
   end Take_Moved_Out;

   --  L's own background, beneath its negative levels.
   procedure Take_Background (S : in out Paint_State; C : Layout_Context; L : Positive) is
      K : Natural := S.First_Background.Data (L);
   begin
      while K /= 0 loop
         Take (S, C, K);
         K := S.Next_Background.Data (K);
      end loop;
   end Take_Background;

   --  L's items First .. Last but those of the layers inside it and
   --  those another layer paints, the floats among them after the rest
   --  when Lift, an atomic inline's content as a whole where it is.
   --  Recurses once per atomic inline nested, as deep as elements nest
   --  (Max_Depth).
   procedure Emit
     (S : in out Paint_State; C : Layout_Context; L : Natural; First, Last : Natural; Lift : Boolean)
     with No_Inline;

   procedure Emit
     (S : in out Paint_State; C : Layout_Context; L : Natural; First, Last : Natural; Lift : Boolean)
   is
      Base : constant Natural := Natural (S.Back.Length);
      Stop : constant Natural := Natural'Min (Last, S.Count);
      K    : Natural := First;
      M    : Natural;
   begin
      while K <= Stop loop
         M := Child_At (S, C, L, K);
         if M /= 0 then
            if S.Moved_Out_Count > 0 then
               Take_Moved_Out (S, C, L, K, Item_Last (C, M));
            end if;
            K := Item_Last (C, M) + 1;
         elsif S.Owner.Data (K) /= 0 then
            K := K + 1;
         elsif Lift and then S.Float_End.Data (K) /= 0 then
            S.Back.Append (Item_Range'(First => K, Last => S.Float_End.Data (K)));
            K := S.Float_End.Data (K) + 1;
         elsif S.Atomic_End.Data (K) /= 0 then
            Take (S, C, K);
            Emit (S, C, L, K + 1, S.Atomic_End.Data (K), Lift => True);
            K := S.Atomic_End.Data (K) + 1;
         else
            Take (S, C, K);
            K := K + 1;
         end if;
      end loop;
      for I in Base + 1 .. Natural (S.Back.Length) loop
         declare
            R : constant Item_Range := S.Back (I);
         begin
            Emit (S, C, L, R.First, R.Last, Lift => False);
         end;
      end loop;
      S.Back.Set_Length (Ada.Containers.Count_Type (Base));
   end Emit;

   --  L's links but those of the layers inside it, in their order.
   procedure Emit_Links (S : in out Paint_State; C : Layout_Context; L : Natural)
     with No_Inline;

   procedure Emit_Links (S : in out Paint_State; C : Layout_Context; L : Natural) is
      First : constant Natural := (if L = 0 then 1 else C.Layers (L).First_Link);
      Last  : constant Natural :=
        (if L = 0 then S.Links else Natural'Min (C.Layers (L).Last_Link, S.Links));
      J     : Natural := First;
      M     : Natural;
   begin
      if L /= 0 and then not Has_Links (C, L) then
         return;
      end if;
      while J <= Last loop
         M := (if L /= 0 and then J = First then S.Link_Same_Start.Data (L)
               else S.Link_Start_Of.Data (J));
         if M /= 0 then
            J := C.Layers (M).Last_Link + 1;
         else
            if not S.Link_Done.Data (J) then
               S.Link_Done.Data (J) := True;
               S.Moved_Links.Append (C.Result.Links (J));
            end if;
            J := J + 1;
         end if;
      end loop;
   end Emit_Links;

   function First_Child_Of (S : Paint_State; L : Natural) return Natural is
     (if L = 0 then S.Root_Child else S.First_Child.Data (L));

   --  The stacking contexts of a level other than 0 that L's context
   --  holds through the layers below L that make none, in tree order.
   procedure Collect (S : in out Paint_State; C : Layout_Context; L : Natural)
     with No_Inline;

   procedure Collect (S : in out Paint_State; C : Layout_Context; L : Natural) is
      Y : Natural := First_Child_Of (S, L);
   begin
      while Y /= 0 loop
         if not Is_Context (C, Y) then
            Collect (S, C, Y);
         elsif Level_Of (C, Y) /= 0 then
            S.Leveled_Top := S.Leveled_Top + 1;
            S.Leveled.Data (S.Leveled_Top) :=
              (Major => Level_Of (C, Y), Minor => S.Place.Data (Y), Layer => Y);
         end if;
         Y := S.Next_Sibling.Data (Y);
      end loop;
   end Collect;

   procedure Paint_Context (S : in out Paint_State; C : Layout_Context; L : Natural)
     with No_Inline;

   --  A layer of level auto or 0 in its stacking context's order: one
   --  making a context of its own whole; another, its content and then
   --  the layers below it.
   procedure Paint_Auto (S : in out Paint_State; C : Layout_Context; L : Positive)
     with No_Inline;

   procedure Paint_Auto (S : in out Paint_State; C : Layout_Context; L : Positive) is
      Y : Natural;
   begin
      if Is_Context (C, L) then
         if Level_Of (C, L) = 0 then
            Paint_Context (S, C, L);
         end if;
         return;
      end if;
      Take_Background (S, C, L);
      if Holds_Items (C, L) then
         Emit (S, C, L, Item_First (C, L), Item_Last (C, L), Lift => True);
      end if;
      Emit_Links (S, C, L);
      Y := S.First_Child.Data (L);
      while Y /= 0 loop
         Paint_Auto (S, C, Y);
         Y := S.Next_Sibling.Data (Y);
      end loop;
   end Paint_Auto;

   procedure Paint_Context (S : in out Paint_State; C : Layout_Context; L : Natural) is
      Base  : constant Natural := S.Leveled_Top;
      Top   : Natural;
      Y     : Natural;
   begin
      Collect (S, C, L);
      Top := S.Leveled_Top;
      if Top > Base + 1 then
         Sort_Paint_Keys (S.Leveled.Data (Base + 1 .. Top));
      end if;

      --  Its background, beneath its negative levels.
      if L = 0 then
         for K in 1 .. Natural'Min (S.Count, Natural'Max (1, S.Canvas)) loop
            Take (S, C, K);
         end loop;
      else
         Take_Background (S, C, L);
      end if;

      for I in Base + 1 .. Top loop
         exit when S.Leveled.Data (I).Major > 0;
         Paint_Context (S, C, S.Leveled.Data (I).Layer);
      end loop;

      if L = 0 then
         Emit (S, C, L, 1, S.Count, Lift => True);
      elsif Holds_Items (C, L) then
         Emit (S, C, L, Item_First (C, L), Item_Last (C, L), Lift => True);
      end if;
      Emit_Links (S, C, L);

      Y := First_Child_Of (S, L);
      while Y /= 0 loop
         Paint_Auto (S, C, Y);
         Y := S.Next_Sibling.Data (Y);
      end loop;

      for I in Base + 1 .. Top loop
         if S.Leveled.Data (I).Major > 0 then
            Paint_Context (S, C, S.Leveled.Data (I).Layer);
         end if;
      end loop;
      S.Leveled_Top := Base;
   end Paint_Context;

   --  Each layer's place in tree order: its element's preorder rank in
   --  the document, the items of a flex or grid container visited in
   --  order-modified document order (CSS Flexbox 5.4), a ::before just
   --  after its element and an ::after just after its element's last
   --  descendant; the order the layout met them breaks ties.
   procedure Order_Layers (S : in out Paint_State; C : Layout_Context) is
      Self    : Html_View renames C.View.all;
      Nodes   : constant Natural := Natural (Self.Doc.Nodes.Length);
      Rank_H  : Heap_Indices.Holder (1, Nodes);
      Rank    : Index_Array renames Rank_H.Data.all;
      Last_H  : Heap_Indices.Holder (1, Nodes);
      Last    : Index_Array renames Last_H.Data.all;
      Keys_H  : Heap_Paint_Keys.Holder (1, S.Layers);
      Keys    : Paint_Key_Array renames Keys_H.Data.all;
      --  The path from the root, each node's children in Kids from its
      --  Kids_From to its Kids_End, the next to visit at its At_Kid.
      Path, Kids_From, At_Kid, Kids_End, Kids : Node_Index_Vectors.Vector;
      Next    : Natural := 1;

      --  N's children joined to Kids, in order-modified document order
      --  where any is a flex or grid item with an order.
      procedure Push (N : Positive) is
         Parent : Node renames Self.Doc.Nodes.Constant_Reference (N).Element.all;
         From   : constant Positive := Natural (Kids.Length) + 1;
         Sorted : Boolean := False;
      begin
         if Parent.Kind = Element_Node then
            for K of Parent.Children loop
               Kids.Append (K);
               if K > 0 and then not C.Item_Orders.Is_Empty and then C.Item_Orders.Contains (K) then
                  Sorted := True;
               end if;
            end loop;
         end if;
         if Sorted then
            declare
               Count : constant Natural := Natural (Kids.Length) - From + 1;
               Order_H : Heap_Paint_Keys.Holder (1, Count);
               Order : Paint_Key_Array renames Order_H.Data.all;
            begin
               for I in 1 .. Count loop
                  declare
                     K : constant Natural := Kids (From + I - 1);
                     Position : constant Item_Order_Maps.Cursor :=
                       (if K > 0 then C.Item_Orders.Find (K) else Item_Order_Maps.No_Element);
                  begin
                     Order (I) :=
                       (Major => (if Item_Order_Maps.Has_Element (Position)
                                  then Item_Order_Maps.Element (Position) else 0),
                        Minor => I, Layer => K);
                  end;
               end loop;
               Sort_Paint_Keys (Order);
               for I in 1 .. Count loop
                  Kids.Replace_Element (From + I - 1, Order (I).Layer);
               end loop;
            end;
         end if;
         Path.Append (N);
         Kids_From.Append (From);
         At_Kid.Append (From);
         Kids_End.Append (Natural (Kids.Length));
      end Push;
   begin
      if Nodes > 0 then
         Rank (1) := 1;
         Push (1);
         while not Path.Is_Empty loop
            declare
               N : constant Positive := Path.Last_Element;
               K : constant Positive := At_Kid.Last_Element;
            begin
               if K <= Kids_End.Last_Element then
                  At_Kid.Replace_Element (At_Kid.Last_Index, K + 1);
                  declare
                     Kid : constant Natural := Kids (K);
                  begin
                     if Kid in 1 .. Nodes and then Rank (Kid) = 0 then
                        Next := Next + 1;
                        Rank (Kid) := Next;
                        Push (Kid);
                     end if;
                  end;
               else
                  Last (N) := Next;
                  Kids.Set_Length (Ada.Containers.Count_Type (Kids_From.Last_Element - 1));
                  Path.Delete_Last;
                  Kids_From.Delete_Last;
                  At_Kid.Delete_Last;
                  Kids_End.Delete_Last;
               end if;
            end;
         end loop;
      end if;
      for L in 1 .. S.Layers loop
         declare
            E : constant Positive := C.Layers (L).Element;
            Key : Natural := 0;
         begin
            if E <= Nodes then
               declare
                  N : Node renames Self.Doc.Nodes.Constant_Reference (E).Element.all;
               begin
                  if not N.Generated then
                     Key := 2 * Rank (E);
                  elsif N.Parent in 1 .. Nodes then
                     Key := (if N.Tag_Name = "::before" then 2 * Rank (N.Parent)
                             else 2 * Last (N.Parent)) + 1;
                  end if;
               end;
            end if;
            Keys (L) := (Major => Key, Minor => L, Layer => L);
         end;
      end loop;
      if S.Layers > 1 then
         Sort_Paint_Keys (Keys);
      end if;
      for I in reverse 1 .. S.Layers loop
         declare
            L : constant Positive := Keys (I).Layer;
            P : constant Natural := C.Layers (L).Parent;
         begin
            S.Place.Data (L) := I;
            if P = 0 or else P > S.Layers then
               S.Next_Sibling.Data (L) := S.Root_Child;
               S.Root_Child := L;
            else
               S.Next_Sibling.Data (L) := S.First_Child.Data (P);
               S.First_Child.Data (P) := L;
            end if;
         end;
      end loop;
   end Order_Layers;

   procedure Order_Paint (C : Layout_Context) is
      Result : Document_Layout renames C.Result.all;
      S : Paint_State_Access;
   begin
      if C.Layers.Is_Empty and then C.Float_Ranges.Is_Empty then
         return;
      end if;
      S := new Paint_State
        (Count  => Natural (Result.Items.Length),
         Links  => Natural (Result.Links.Length),
         Layers => Natural (C.Layers.Length),
         Owned  => Natural (C.Owned.Length));
      S.Canvas := C.Canvas_Index;
      for R of C.Float_Ranges loop
         if R.First <= S.Count then
            S.Float_End.Data (R.First) :=
              Natural'Max (S.Float_End.Data (R.First), Natural'Min (R.Last, S.Count));
         end if;
      end loop;
      for R of C.Atomic_Ranges loop
         if R.First <= S.Count and then R.Last <= S.Count then
            S.Atomic_End.Data (R.First) := Natural'Max (S.Atomic_End.Data (R.First), R.Last);
         end if;
      end loop;
      --  The items a layer paints apart: its backgrounds, kept in order
      --  for it, and the rest, in item order.
      for I in reverse 1 .. S.Owned loop
         declare
            O : constant Owned_Item := C.Owned (I);
         begin
            if O.Item <= S.Count and then O.Layer <= S.Layers
              and then S.Owner.Data (O.Item) = 0
            then
               S.Owner.Data (O.Item) := O.Layer + 1;
               if O.Background and then O.Layer /= 0 then
                  S.Next_Background.Data (O.Item) := S.First_Background.Data (O.Layer);
                  S.First_Background.Data (O.Layer) := O.Item;
               end if;
            end if;
         end;
      end loop;
      for I in 1 .. S.Owned loop
         declare
            O : constant Owned_Item := C.Owned (I);
         begin
            if not O.Background and then O.Item <= S.Count
              and then (S.Moved_Out_Count = 0
                        or else S.Moved_Out.Data (S.Moved_Out_Count) < O.Item)
            then
               S.Moved_Out_Count := S.Moved_Out_Count + 1;
               S.Moved_Out.Data (S.Moved_Out_Count) := O.Item;
            end if;
         end;
      end loop;
      --  A layer starting where the layer around it starts is found
      --  from that one; any other from where it starts.
      for M in 1 .. S.Layers loop
         declare
            Lm : constant Paint_Layer := C.Layers (M);
            P  : constant Natural := Lm.Parent;
         begin
            if P > S.Layers then
               null;
            elsif Has_Items (C, M) then
               if P /= 0 and then Has_Items (C, P) and then C.Layers (P).First_Item = Lm.First_Item
                 and then Lm.Last_Item <= C.Layers (P).Last_Item
               then
                  S.Same_Start.Data (P) := M;
               elsif S.Start_Of.Data (Lm.First_Item) = 0
                 or else C.Layers (S.Start_Of.Data (Lm.First_Item)).Last_Item < Lm.Last_Item
               then
                  S.Start_Of.Data (Lm.First_Item) := M;
               end if;
            end if;
            if P <= S.Layers and then Has_Links (C, M) then
               if P /= 0 and then Has_Links (C, P) and then C.Layers (P).First_Link = Lm.First_Link
                 and then Lm.Last_Link <= C.Layers (P).Last_Link
               then
                  S.Link_Same_Start.Data (P) := M;
               elsif S.Link_Start_Of.Data (Lm.First_Link) = 0
                 or else C.Layers (S.Link_Start_Of.Data (Lm.First_Link)).Last_Link < Lm.Last_Link
               then
                  S.Link_Start_Of.Data (Lm.First_Link) := M;
               end if;
            end if;
         end;
      end loop;
      if S.Layers > 0 then
         Order_Layers (S.all, C);
      end if;
      Paint_Context (S.all, C, 0);
      --  Nothing is lost should a layer's range be wrong.
      for K in 1 .. S.Count loop
         Take (S.all, C, K);
      end loop;
      for J in 1 .. S.Links loop
         if not S.Link_Done.Data (J) then
            S.Moved_Links.Append (Result.Links (J));
         end if;
      end loop;
      Result.Items := S.Moved;
      Result.Links := S.Moved_Links;
      Free (S);
   exception
      when others =>
         Free (S);
         raise;
   end Order_Paint;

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
      for Link of Result.Links loop
         if Link.Panel /= 0 then
            Link.Geometry := Result.Items (Link.Panel).Geometry;
         end if;
      end loop;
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
               if K not in C.First_Free .. C.Last_Free then
                  declare
                     It : Item renames Result.Items.Reference (K);
                  begin
                     It.Clip := (if It.Has_Clip then Meet (It.Clip, Box) else Box);
                     It.Has_Clip := True;
                  end;
               end if;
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

   procedure Resolve_Move
     (C : Layout_Context; L : in out Paint_Layer; Width, Height : Pixel_Type)
   is
      By : constant CSS_Box_Value :=
        (if L.Translation = No_Value_Ref then Default_CSS_Box else Box_Of (L.Translation));

      function Px (V : Length_Value; Size : Pixel_Type) return Pixel_Type is
        (Local_Length_To_Px (C, V, Size, L.Font));
   begin
      --  One a full arena refused has no sides.
      if By.Kind = Per_Side then
         L.Move := (Px (By.Sides (Top), Width) + Px (By.Sides (Bottom), Width),
                    Px (By.Sides (Right), Height) + Px (By.Sides (Left), Height));
      end if;
   end Resolve_Move;

   procedure Resolve_Moves (C : in out Layout_Context) is
   begin
      --  A layer is after the one around it.
      for L of C.Layers loop
         if L.Panel /= 0 then
            declare
               G : constant Rectangle := C.Result.Items (L.Panel).Geometry;
            begin
               Resolve_Move (C, L, G.Width, G.Height);
            end;
         end if;
         if L.Parent /= 0 then
            declare
               Around : constant Point := C.Layers (L.Parent).Move;
            begin
               L.Move := (L.Move.X + Around.X, L.Move.Y + Around.Y);
            end;
         end if;
      end loop;
   end Resolve_Moves;

   procedure Apply_Moves (C : Layout_Context) is
      Result : Document_Layout renames C.Result.all;
      --  The layer moving each item and link, the innermost it is in.
      Of_Item : Heap_Indices.Holder (1, Natural (Result.Items.Length));
      Of_Link : Heap_Indices.Holder (1, Natural (Result.Links.Length));

      procedure Move (G : in out Rectangle; Layer : Natural) is
      begin
         if Layer /= 0 then
            G.X := G.X + C.Layers (Layer).Move.X;
            G.Y := G.Y + C.Layers (Layer).Move.Y;
         end if;
      end Move;
   begin
      for M in 1 .. Natural (C.Layers.Length) loop
         if Has_Items (C, M) then
            Of_Item.Data (C.Layers (M).First_Item .. C.Layers (M).Last_Item) := [others => M];
         end if;
         if Has_Links (C, M) then
            Of_Link.Data (C.Layers (M).First_Link .. C.Layers (M).Last_Link) := [others => M];
         end if;
      end loop;
      for O of C.Owned loop
         if O.Item <= Of_Item.Data'Last then
            Of_Item.Data (O.Item) := O.Layer;
         end if;
      end loop;
      for K in Of_Item.Data'Range loop
         Move (Result.Items.Reference (K).Geometry, Of_Item.Data (K));
      end loop;
      for K in Of_Link.Data'Range loop
         Move (Result.Links.Reference (K).Geometry, Of_Link.Data (K));
      end loop;
   end Apply_Moves;

   procedure Leave_Out_Captions (C : Layout_Context) is
      function Top (T : Target_Place) return Pixel_Type is
        (if T.Item <= Natural (C.Result.Items.Length)
         then C.Result.Items (T.Item).Geometry.Y else 0.0);
   begin
      if C.Caption_Rooms.Is_Empty then
         return;
      end if;
      --  A table's target stays at its captions: Y is what is left out
      --  above the panel.
      for T of C.Result.Targets loop
         T.Y := Top (T);
      end loop;
      for R of C.Caption_Rooms loop
         declare
            G : Rectangle renames C.Result.Items.Reference (R.Panel).Element.Geometry;
         begin
            G.Y := G.Y + R.Above;
            G.Height := Pixel_Type'Max (0.0, G.Height - R.Above - R.Below);
         end;
      end loop;
      for T of C.Result.Targets loop
         T.Y := T.Y - Top (T);
      end loop;
   end Leave_Out_Captions;

   --  Where a grid of Style puts an absolute child's box of Size in Cell.
   --  Its auto margins are zero, and take no space (CSS Grid 9.2). The
   --  style without them is kept out of the caller's frame.
   function Static_In_Grid
     (Cell : Rectangle; Size : Size_2D; Margin : Edge_Pixels; Item, Style : Resolved_Style)
      return Point
     with No_Inline
   is
      Box : constant Rectangle := Adi.Grid_Placement.In_Cell
        (Cell, Size, Margin, (Item with delta Margin => [others => Default_Margin]), Style);
   begin
      return (Box.X, Box.Y);
   end Static_In_Grid;

   procedure Lay_Out_Absolutes (C : in out Layout_Context) is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Content : Rectangle renames C.Content;
      Link_Node : Natural renames C.Link_Node;
      Clips : Clip_Vectors.Vector renames C.Clips;
      Open_Clip : Natural renames C.Open_Clip;
      Containing : Containing_Vectors.Vector renames C.Containing;
      Absolutes : Absolute_Vectors.Vector renames C.Absolutes;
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

            --  The containing block's direction.
            RTL : constant Boolean :=
              (if E.Block = 0 then C.Root_Direction = Dir_RTL else Containing (E.Block).RTL);

            --  Its area in Box, its containing block's padding box. A side
            --  of no size is Least: definite, where 0 reads as indefinite
            --  and would make a percentage of it auto.
            function Area_In (Box : Rectangle) return Rectangle is
               Least : constant := 1.0E-30;
               function Side (At_Px, Auto : Pixel_Type) return Pixel_Type is
                 (if At_Px = Pixel_Type'Last then Auto else At_Px);
               Left : constant Pixel_Type := Side (E.Area.Left, 0.0);
               Top  : constant Pixel_Type := Side (E.Area.Top, 0.0);
               W    : constant Pixel_Type :=
                 Pixel_Type'Max (Least, Side (E.Area.Right, Box.Width) - Left);
            begin
               return
                 (X      => Box.X + (if RTL then Side (E.Area.Right, Box.Width) - W else Left),
                  Y      => Box.Y + Top,
                  Width  => W,
                  Height => Pixel_Type'Max (Least, Side (E.Area.Bottom, Box.Height) - Top));
            end Area_In;

            --  Its containing block, where it will end up.
            CB    : constant Rectangle :=
              (if E.Block = 0 then (0.0, 0.0, Content.Width, Content.Height)
               else Area_In (Padding_Box (Containing (E.Block))));
            RB    : Replaced_Box;
            Style : constant Resolved_Style := Classified_Style (C, E.Element, E.Parent_Style, RB);
            Font  : constant Pixel_Type := Local_Font_Size_Px (C, Style);
            N     : Node;
            Src   : constant Item_Source := (Element => E.Element, First => 1, Last => 1, others => <>);
            --  Its margins, auto ones zero.
            Flow_M : constant Edge_Pixels :=
              Resolve_Margin_Edges (C, Style.Margin, Style, CB.Width);
            Pad   : constant Edge_Pixels :=
              Resolve_Box_Edges (C, Style.Padding, Style, CB.Width);
            Brd   : constant Edge_Pixels := Border_Edges (C, Style);
            --  A size leaves the content no less than nothing, so the box
            --  keeps its padding and border, as in flow (CSS 2.1 10.3.7,
            --  10.6.4).
            Insets_W : constant Pixel_Type := Pad.Left + Pad.Right + Brd.Left + Brd.Right;
            Insets_H : constant Pixel_Type := Pad.Top + Pad.Bottom + Brd.Top + Brd.Bottom;

            function Px (V : Inset_Value; Of_Size : Pixel_Type) return Pixel_Type is
              (if V.Kind = Fixed
                 and then (not Adi.CSS_Calc.Has_Percent (V.Length) or else Of_Size > 0.0)
               then Local_Length_To_Px (C, V.Length, Of_Size, Font)
               else Pixel_Type'Last);

            None : constant Pixel_Type := Pixel_Type'Last;

            --  An inset on the end side gives way where the two pass each
            --  other, so that they leave nothing, not less (CSS Position 3
            --  4.1).
            function Giving_Way (Inset, Start, Of_Size : Pixel_Type) return Pixel_Type is
              (if Inset = None or else Start = None then Inset
               else Pixel_Type'Min (Inset, Of_Size - Start));

            Left_Px  : constant Pixel_Type := Px (Style.Left, CB.Width);
            Right_Px : constant Pixel_Type := Px (Style.Right, CB.Width);
            L : constant Pixel_Type :=
              (if RTL then Giving_Way (Left_Px, Right_Px, CB.Width) else Left_Px);
            R : constant Pixel_Type :=
              (if RTL then Right_Px else Giving_Way (Right_Px, Left_Px, CB.Width));
            T : constant Pixel_Type := Px (Style.Top, CB.Height);
            B : constant Pixel_Type := Giving_Way (Px (Style.Bottom, CB.Height), T, CB.Height);

            function Clamped
              (V : Pixel_Type; Min_S, Max_S : Size_Value; Of_Size, Edges : Pixel_Type)
               return Pixel_Type
            is
            begin
               return Pixel_Type'Max
                 (Minimum_Px (C, Min_S, Of_Size, Style, Edges),
                  Pixel_Type'Min (V, Box_Px (C, Max_S, Of_Size, Style, Edges)));
            end Clamped;

            Is_Table : constant Boolean := Style.Display in Table | Inline_Table;
            W, H, Tall         : Pixel_Type;
            Def_H              : Pixel_Type;
            Static, Box        : Point;
            Bottom, Extent     : Pixel_Type;
            Min_C, Max_C       : Pixel_Type := 0.0;
            Mark : constant Ada.Containers.Count_Type := Result.Items.Length;
            Outer_Def_H : constant Pixel_Type := C.Block_Def_H;
         begin
            --  Its percentage heights are of its containing block's,
            --  which is definite (CSS 2.1 10.5).
            C.Block_Def_H := CB.Height;
            Copy_Node (Self, E.Element, N);
            if RB.Mode = Picture then
               --  Its size Size_Replaced's, the room its insets leave
               --  what a ratio without a natural size fills.
               Size_Replaced_Box
                 (C, Style, RB.Nat, CB.Width, CB.Height,
                  (Top    => Pad.Top + Brd.Top,
                   Right  => Pad.Right + Brd.Right,
                   Bottom => Pad.Bottom + Brd.Bottom,
                   Left   => Pad.Left + Brd.Left),
                  CB.Width - (if L = None then 0.0 else L) - (if R = None then 0.0 else R)
                  - Flow_M.Left - Flow_M.Right,
                  W, H);
            else
               W := Box_Px (C, Style.Width, CB.Width, Style, Insets_W);
               --  A table is measured whatever its width: none is narrower
               --  than its content (CSS 2.1 17.5.2.2).
               if Is_Table then
                  Table_Content_Widths
                    (C, N, Src, E.Parent_Style, Flow_M, CB.Width, Min_C, Max_C);
               elsif W = None and then (L = None or else R = None) and then RB.Mode = Fallback then
                  Fallback_Widths
                    (C, E.Element, RB.Content, Style, Insets_W, CB.Width, Min_C, Max_C);
               elsif W = None and then (L = None or else R = None) then
                  Content_Widths (C, N, Src, E.Parent_Style, Flow_M, CB.Width, Min_C, Max_C);
               end if;
               if W = None then
                  if L /= None and then R /= None then
                     W := Pixel_Type'Max (0.0, CB.Width - L - R - Flow_M.Left - Flow_M.Right);
                  else
                     declare
                        Room : constant Pixel_Type := Pixel_Type'Max
                          (0.0, CB.Width - (if L = None then 0.0 else L)
                                - (if R = None then 0.0 else R) - Flow_M.Left - Flow_M.Right);
                     begin
                        W := Pixel_Type'Min (Max_C, Pixel_Type'Max (Min_C, Room));
                     end;
                  end if;
               end if;
               W := Clamped (W, Style.Min_Width, Style.Max_Width, CB.Width, Insets_W);
               if Is_Table then
                  W := Pixel_Type'Max (W, Min_C);
               end if;

               H := Box_Px (C, Style.Height, CB.Height, Style, Insets_H);
               if H = None and then T /= None and then B /= None then
                  H := Pixel_Type'Max (0.0, CB.Height - T - B - Flow_M.Top - Flow_M.Bottom);
               end if;
               if H /= None then
                  H := Pixel_Type'Max
                    (Insets_H,
                     Clamped (H, Style.Min_Height, Style.Max_Height, CB.Height, Insets_H));
               end if;
            end if;
            --  Limits on the content's height leave it indefinite.
            Def_H := H;
            if H = None and then (Style.Min_Height.Kind = Fixed or else Style.Max_Height.Kind = Fixed)
            then
               H := Clamped
                 (Height_At (C, N, Src, E.Parent_Style, Flow_M, CB.Width, W),
                  Style.Min_Height, Style.Max_Height, CB.Height, Insets_H);
            end if;

            --  Its height, where its place depends on it; a table is no
            --  shorter than its content.
            Tall := H;
            if (H = None or else Is_Table) and then T = None
              and then (B /= None or else E.Container.Is_Set)
            then
               Tall := Height_At (C, N, Src, E.Parent_Style, Flow_M, CB.Width, W);
               if H /= None then
                  Tall := Pixel_Type'Max (H, Tall);
               end if;
            end if;
            if E.Container.Is_Set then
               declare
                  Up     : Resolved_Style renames Ref (E.Container.Style).all;
                  Outer  : Rectangle renames Result.Items (E.Container.Panel).Geometry;
                  Insets : Edge_Pixels renames E.Container.Insets;
                  Room   : constant Rectangle :=
                    (E.Static_X, E.Static_Y,
                     Pixel_Type'Max (0.0, Outer.Width - Across (Insets)),
                     Pixel_Type'Max (0.0, Outer.Height - Down (Insets)));
                  Size   : constant Size_2D := (W, (if Tall = None then 0.0 else Tall));
               begin
                  if Up.Display in Grid | Inline_Grid then
                     Static := Static_In_Grid
                       ((if E.Block /= 0 and then Containing (E.Block).Panel = E.Container.Panel
                         then CB else Room),
                        Size, Flow_M, Style, Up);
                  else
                     Static := Static_In_Flex
                       (Make_Flex_Context (Up, Room), Room, Style, Flow_M, Size.Width, Size.Height);
                  end if;
               end;
            else
               Static :=
                 (X => (if E.Static_RTL then E.Static_Right - Flow_M.Right - W
                        else E.Static_X + Flow_M.Left),
                  Y => E.Static_Y + Flow_M.Top);
            end if;
            Box := Absolute_Corner (Style, RTL, CB, L, R, T, B, W, Tall, Flow_M, Static);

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
               --  It takes up its layer, and what it holds opens inside.
               Lay_Out_Absolutes.C.Absolute_Layer := E.Layer;
               Lay_Out_Absolutes.C.Open_Layer := E.Layer;
               Lay_Out_Absolutes.C.Fixed_Block := E.Fixed_Block;
               Lay_Out_Item
                 (Lay_Out_Absolutes.C, N, Src, E.Parent_Style, To_String (E.Link),
                  (Box.X, Box.Y, W, (if H = None then 0.0 else H)),
                  (if RB.Mode = Picture then Zero_Edges else Flow_M),
                  CB.Width, Normal_Sizing, Bottom, Extent,
                  Def_H => (if Def_H = None then -1.0 else Def_H));
               Lay_Out_Absolutes.C.Absolute_Layer := 0;
               Lay_Out_Absolutes.C.Open_Layer := 0;
               Lay_Out_Absolutes.C.Fixed_Block := 0;
               Link_Node := 0;
               Open_Clip := 0;
               if E.Layer in 1 .. Natural (Lay_Out_Absolutes.C.Layers.Length) then
                  declare
                     L : Paint_Layer renames Lay_Out_Absolutes.C.Layers.Reference (E.Layer);
                  begin
                     L.First_Item := Natural (Mark) + 1;
                     L.Last_Item := Natural (Result.Items.Length);
                     L.First_Link := Link_Mark + 1;
                     L.Last_Link := Natural (Result.Links.Length);
                  end;
               end if;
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
                           others     => <>));
                     C := Around.Parent;
                  end;
               end loop;
            end;

            --  Its own panel is the first thing it added; a replaced
            --  box is its size already.
            if H /= None and then RB.Mode /= Picture and then Result.Items.Length > Mark then
               --  A table is no shorter than its content.
               Result.Items.Reference (Positive (Mark) + 1).Geometry.Height :=
                 (if Is_Table then Pixel_Type'Max (H, Bottom - Box.Y) else H);
            end if;
            C.Block_Def_H := Outer_Def_H;
         end;
         I := I + 1;
      end loop;
   end Lay_Out_Absolutes;

end Adi.Widget.Html_View.Layout_Positioned;
