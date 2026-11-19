--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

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
      return V.Cascades (E).Rules;
   end Element_Rules;

end Adi.Widget.Html_View.Testing;
