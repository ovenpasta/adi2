--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles.Rule_Pools;
with Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Images;
with Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Markup;

package body Adi.Widget.Html_View.Testing is

   function Layout_Pass_Count (H : Html_View_Handle) return Layout_Pass_Counter
   is
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      if Ptr = null then
         return 0;
      end if;
      return Layout_Pass_Counter (Html_View (Ptr.all).Layout_Passes);
   end Layout_Pass_Count;

   function View (H : Html_View_Handle) return access constant Html_View is
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      return (if Ptr = null then null else Html_View (Ptr.all)'Access);
   end View;

   function Document_Item_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0
      else Natural (View (H).Layout_Cache.Items.Length));

   function Document_Item (H : Html_View_Handle; I : Positive) return Item is
     (View (H).Layout_Cache.Items.Element (I));

   function Document_Link_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0
      else Natural (View (H).Layout_Cache.Links.Length));

   function Document_Link_Geometry
     (H : Html_View_Handle; I : Positive) return Rectangle is
     (View (H).Layout_Cache.Links.Element (I).Geometry);

   function Document_Link_Href (H : Html_View_Handle; I : Positive) return String is
     (To_String (View (H).Layout_Cache.Links.Element (I).Href));

   function Custom_Set_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Natural (View (H).Custom_Sets.Length));

   function Largest_Custom_Set (H : Html_View_Handle) return Natural is
      Most : Natural := 0;
   begin
      if View (H) /= null then
         for Bytes of View (H).Custom_Set_Bytes loop
            Most := Natural'Max (Most, Bytes);
         end loop;
      end if;
      return Most;
   end Largest_Custom_Set;

   function Custom_Total_Bytes (H : Html_View_Handle) return Natural is
      Total : Natural := 0;
   begin
      if View (H) /= null then
         for Bytes of View (H).Custom_Set_Bytes loop
            Total := Total + Bytes;
         end loop;
      end if;
      return Total;
   end Custom_Total_Bytes;

   function Counted_Custom_Total (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else View (H).Custom_Total);

   function Initial_Custom_Bytes (H : Html_View_Handle) return Natural is
     (if View (H) = null or else View (H).Custom_Set_Bytes.Is_Empty then 0
      else View (H).Custom_Set_Bytes.First_Element);

   function Largest_Custom_Set_Entries (H : Html_View_Handle) return Natural is
      Most : Natural := 0;
   begin
      if View (H) /= null then
         for Set of View (H).Custom_Sets loop
            Most := Natural'Max (Most, Natural (Set.Length));
         end loop;
      end if;
      return Most;
   end Largest_Custom_Set_Entries;

   function Image_Cache_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Natural (View (H).Image_Cache.Length));

   function Derived_Image_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else View (H).Derived_Images);

   function Mask_Pixel_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else View (H).Mask_Pixels);

   function Declaration_Cache_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Natural (View (H).Declaration_Cache.Length));

   function Element_Rules
     (H : Html_View_Handle; Id : String; Found : out Boolean)
      return Adi.CSS_Styles.Style_Rules
   is
      V : constant access constant Html_View := View (H);
      E : Natural := 0;
   begin
      Found := False;
      if V = null or else V.Nodes.Is_Empty then
         return (others => <>);
      end if;
      if Id = "" then
         E := 1;
      else
         for K in 1 .. Natural (V.Nodes.Length) loop
            if V.Nodes (K).Kind = Element_Node
              and then To_String (V.Nodes (K).Attrs.Id_Attr) = Id
            then
               E := K;
               exit;
            end if;
         end loop;
      end if;
      if E = 0 or else E > Natural (V.Cascades.Length) or else not V.Cascades (E).Valid then
         return (others => <>);
      end if;
      Found := True;
      return Rules_Of (Adi.CSS_Styles.Rule_Pools.Slots_Of (V.Cascade_Slots, V.Cascades (E).Rules));
   end Element_Rules;

   function Element_Style
     (H : Html_View_Handle; Id : String; Found : out Boolean)
      return Adi.CSS_Styles.Resolved_Style
   is
      V     : constant access constant Html_View := View (H);
      E     : Natural := 0;
      Chain : Node_Index_Vectors.Vector;
      Style : Adi.CSS_Styles.Resolved_Style;
   begin
      Found := False;
      if V = null then
         return Style;
      end if;
      for K in 1 .. Natural (V.Nodes.Length) loop
         if V.Nodes (K).Kind = Element_Node
           and then To_String (V.Nodes (K).Attrs.Id_Attr) = Id
         then
            E := K;
            exit;
         end if;
      end loop;
      while E /= 0 loop
         if E > Natural (V.Cascades.Length) or else not V.Cascades (E).Valid then
            return Style;
         end if;
         Chain.Prepend (E);
         E := V.Nodes (E).Parent;
      end loop;
      if Chain.Is_Empty then
         return Style;
      end if;
      for K in Chain.First_Index .. Chain.Last_Index loop
         Style := Cascade.Resolve_Element_Style
           (V.all, Chain (K), Style, Has_Parent => K /= Chain.First_Index);
      end loop;
      Found := True;
      return Style;
   end Element_Style;

   function Document_Tree (H : Html_View_Handle) return String is
      V      : constant access constant Html_View := View (H);
      Result : Unbounded_String;
      --  Nodes to visit, last first, with their depth.
      Todo, Depths : Node_Index_Vectors.Vector;
   begin
      if V = null or else V.Nodes.Is_Empty then
         return "";
      end if;
      for K in reverse 1 .. Natural (V.Nodes (1).Children.Length) loop
         Todo.Append (V.Nodes (1).Children (K));
         Depths.Append (0);
      end loop;
      while not Todo.Is_Empty loop
         declare
            N     : constant Positive := Todo.Last_Element;
            Depth : constant Natural := Depths.Last_Element;
         begin
            Todo.Delete_Last;
            Depths.Delete_Last;
            if not V.Nodes (N).Generated then
               Append (Result, Depth * "  ");
               case V.Nodes (N).Kind is
                  when Element_Node =>
                     Append (Result, '<');
                     if V.Nodes (N).Namespace = SVG_Namespace then
                        Append (Result, "svg:");
                     end if;
                     Append (Result, V.Nodes (N).Tag_Name);
                     Append (Result, V.Nodes (N).Attrs.Raw_Attrs);
                     Append (Result, '>');
                  when Text_Node =>
                     Append (Result, '"');
                     Append (Result, V.Nodes (N).Text);
                     Append (Result, '"');
                  when Break_Node =>
                     Append (Result, "<br>");
               end case;
               if V.Nodes (N).In_SVG then
                  Append (Result, " ^");
               end if;
               Append (Result, ASCII.LF);
               if V.Nodes (N).Kind = Element_Node then
                  for K in reverse 1 .. Natural (V.Nodes (N).Children.Length) loop
                     Todo.Append (V.Nodes (N).Children (K));
                     Depths.Append (Depth + 1);
                  end loop;
               end if;
            end if;
         end;
      end loop;
      return To_String (Result);
   end Document_Tree;

   function Work_Limit (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Layout_Items.Work_Limit (View (H).all));

   function Kept_Trial_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Natural (View (H).Trials.Length));

   function Tree_Depth (H : Html_View_Handle) return Natural is
      V       : constant access constant Html_View := View (H);
      Deepest : Natural := 0;
      Levels  : Node_Index_Vectors.Vector;
   begin
      if V = null then
         return 0;
      end if;
      --  A parent comes before its children.
      for N in 1 .. Natural (V.Nodes.Length) loop
         declare
            Level : constant Natural :=
              (if V.Nodes (N).Parent = 0 then 0 else Levels.Element (V.Nodes (N).Parent) + 1);
         begin
            Levels.Append (Level);
            Deepest := Natural'Max (Deepest, Level);
         end;
      end loop;
      return Deepest;
   end Tree_Depth;

   function Inline_SVG_Source (H : Html_View_Handle; K : Positive) return String is
      V     : constant access constant Html_View := View (H);
      Count : Natural := 0;
   begin
      if V /= null then
         for N in 1 .. Natural (V.Nodes.Length) loop
            if V.Nodes (N).Kind = Element_Node and then V.Nodes (N).Namespace = SVG_Namespace
              and then not V.Nodes (N).In_SVG
            then
               Count := Count + 1;
               if Count = K then
                  return To_String (V.Nodes (N).Attrs.Svg_Source_Attr);
               end if;
            end if;
         end loop;
      end if;
      return "";
   end Inline_SVG_Source;

   --  The K-th svg element outside any other, or 0.
   function Outermost_SVG (V : access constant Html_View; K : Positive) return Natural is
      Count : Natural := 0;
   begin
      if V /= null then
         for N in 1 .. Natural (V.Nodes.Length) loop
            if V.Nodes (N).Kind = Element_Node and then V.Nodes (N).Namespace = SVG_Namespace
              and then not V.Nodes (N).In_SVG
            then
               Count := Count + 1;
               if Count = K then
                  return N;
               end if;
            end if;
         end loop;
      end if;
      return 0;
   end Outermost_SVG;

   function Drawn_From_Nodes (H : Html_View_Handle; K : Positive) return Boolean is
      V : constant access constant Html_View := View (H);
      N : constant Natural := Outermost_SVG (V, K);
   begin
      return N /= 0 and then V.SVG_Drawings.Contains (N) and then V.SVG_Drawings (N).Drawn;
   end Drawn_From_Nodes;

   function Drawn_SVG_Source (H : Html_View_Handle; K : Positive) return String is
      V : constant access constant Html_View := View (H);
      N : constant Natural := Outermost_SVG (V, K);
   begin
      if N = 0 or else not V.SVG_Drawings.Contains (N) then
         return "";
      elsif V.SVG_Drawings (N).Drawn then
         return To_String (V.SVG_Drawings (N).Text);
      end if;
      return To_String (V.Nodes (N).Attrs.Svg_Source_Attr);
   end Drawn_SVG_Source;

   function Drawn_SVG_Color (H : Html_View_Handle; K : Positive) return Adi.Core.Color_8 is
      V : constant access constant Html_View := View (H);
      N : constant Natural := Outermost_SVG (V, K);
   begin
      if N = 0 or else not V.SVG_Drawings.Contains (N) then
         return (R => 0, G => 0, B => 0, A => 0);
      end if;
      return V.SVG_Drawings (N).Color;
   end Drawn_SVG_Color;

   function Drawn_SVG_Image (H : Html_View_Handle; K : Positive) return Adi.Image.Image_Handle is
      V : constant access constant Html_View := View (H);
      N : constant Natural := Outermost_SVG (V, K);
   begin
      if N = 0 or else not V.SVG_Drawings.Contains (N) then
         return Adi.Image.Null_Image_Handle;
      end if;
      declare
         D : constant SVG_Drawing := V.SVG_Drawings (N);
      begin
         return Images.Peek_Image
           (V.all, Images.Inline_SVG_Key
                     (To_String (if D.Drawn then D.Text_Digest else D.Source_Digest), D.Color));
      end;
   end Drawn_SVG_Image;

   function SVG_Text_Bytes (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else View (H).SVG_Text_Bytes);

   function SVG_Tag_Name (Name : String) return String renames Markup.SVG_Tag_Name;
   function SVG_Attribute_Name (Name : String) return String renames Markup.SVG_Attribute_Name;

   function Foreign_Attribute_Namespace (Name : String) return String is
     (Markup.Attribute_Namespace'Image (Markup.Foreign_Attribute_Namespace (Name)));

   function Breaks_Out (Name, Raw_Tag : String) return Boolean renames Markup.Breaks_Out;

   procedure Read_Foreign_Tag
     (Raw_Tag      : String;
      Attributes   : out Unbounded_String;
      Self_Closing : out Boolean) renames Markup.Read_Foreign_Tag;

end Adi.Widget.Html_View.Testing;
