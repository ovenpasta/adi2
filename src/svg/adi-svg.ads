--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Core; use Adi.Core;
with Adi.SDL;  use Adi.SDL;
with Adi.SVG_DOM;
with Adi.VG;

--  SVG documents: loaded, drawn to pixels, and their tree, which an instance
--  of Adi.SVG_DOM.Drawing draws on any canvas. A document that does not load
--  is not valid, never null.
package Adi.SVG is

   type Document is tagged private;
   type Document_Access is access all Document'Class;

   type Pixel_Buffer is array (Natural range <>) of aliased Uint32;
   type Pixel_Buffer_Access is access all Pixel_Buffer;

   function Load_From_File (Path : String) return Document_Access;
   function Load_From_String (Source : String) return Document_Access;
   function Is_Valid (Doc : Document) return Boolean;

   procedure Get_Size
     (Doc    : Document;
      Width  : out Pixel_Type;
      Height : out Pixel_Type);

   --  Current is what currentColor paints.
   function Render_ARGB32
     (Doc     : Document;
      Width   : Positive;
      Height  : Positive;
      Current : Color_8 := (R => 0, G => 0, B => 0, A => 255)) return Pixel_Buffer_Access;

   --  What Doc draws from, to read and edit; it lives until Destroy. The
   --  size of Get_Size stays the one Doc loaded with.
   function Tree (Doc : Document) return not null Adi.SVG_DOM.Document_Access
     with Pre => Is_Valid (Doc);

   --  The embedded picture in Data, through Adi.Image_Decoder; null for none. What
   --  an instance of Adi.SVG_DOM.Drawing decodes with.
   procedure Decode (Data : String; Image : out Adi.VG.Picture_Access);

   --  The pixels decoding it makes, from its header; 0 for none.
   function Pixel_Count (Data : String) return Natural;

   procedure Destroy (Doc : in out Document);

   function Backend_Name return String;

private

   type Document is tagged record
      Width  : Pixel_Type := 0.0;
      Height : Pixel_Type := 0.0;
      --  Null: not valid.
      Tree   : Adi.SVG_DOM.Document_Access;
   end record;

end Adi.SVG;
