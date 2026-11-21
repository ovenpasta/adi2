--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;

package body Adi.Widget.Html_View.Layout_Items is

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

end Adi.Widget.Html_View.Layout_Items;
