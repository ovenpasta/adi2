--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  Instrumentation the tests need and applications do not.
package Adi.Widget.Html_View.Testing is

   --  How many times the document has been laid out. Scrolling, moving
   --  the widget and rebuilding it unchanged all leave this alone; a
   --  change to anything a layout depends on advances it by one. It is
   --  the only thing that separates a cache that hits from one that
   --  re-lays the document every frame, since both render alike.
   type Layout_Pass_Counter is mod 2 ** 32;

   function Layout_Pass_Count (H : Html_View_Handle) return Layout_Pass_Counter;

   --  The last layout of the whole document, in document space and
   --  regardless of the viewport: item 1 is a placeholder for the
   --  widget's own box.
   function Document_Item_Count (H : Html_View_Handle) return Natural;
   function Document_Item (H : Html_View_Handle; I : Positive) return Item;

   function Document_Link_Count (H : Html_View_Handle) return Natural;
   function Document_Link_Geometry
     (H : Html_View_Handle; I : Positive) return Rectangle;
   function Document_Link_Href (H : Html_View_Handle; I : Positive) return String;

   --  Custom property sets the last cascade made, the initial one with
   --  them.
   function Custom_Set_Count (H : Html_View_Handle) return Natural;

   --  The most characters, names and values, any of those sets holds.
   function Largest_Custom_Set (H : Html_View_Handle) return Natural;
   --  What all of them hold together.
   function Custom_Total_Bytes (H : Html_View_Handle) return Natural;
   --  What the view counts all of them as holding, and the first set's
   --  bytes, the initial one.
   function Counted_Custom_Total (H : Html_View_Handle) return Natural;
   function Initial_Custom_Bytes (H : Html_View_Handle) return Natural;
   --  The most properties any of them holds.
   function Largest_Custom_Set_Entries (H : Html_View_Handle) return Natural;

   --  Images the view holds: all of them, those it derived (inline SVGs
   --  and mask silhouettes), and the pixels of its silhouettes.
   function Image_Cache_Count (H : Html_View_Handle) return Natural;
   function Derived_Image_Count (H : Html_View_Handle) return Natural;
   function Mask_Pixel_Count (H : Html_View_Handle) return Natural;

   --  Declarations naming a var() kept read, by what they read once
   --  replaced.
   function Declaration_Cache_Count (H : Html_View_Handle) return Natural;

   --  The rules the last cascade gave the first element whose id
   --  attribute is Id; Found False when there is none, or it has no
   --  cascade. Id "" names the document root, which stands for body.
   function Element_Rules
     (H : Html_View_Handle; Id : String; Found : out Boolean)
      return Adi.CSS_Styles.Style_Rules;

   --  That element's style resolved down its ancestors from the root, as
   --  layout resolves it, before font sizes cascade.
   function Element_Style
     (H : Html_View_Handle; Id : String; Found : out Boolean)
      return Adi.CSS_Styles.Resolved_Style;

end Adi.Widget.Html_View.Testing;
