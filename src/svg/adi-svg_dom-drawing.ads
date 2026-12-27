--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutosvg, Copyright (c) 2020-2026 Samuel Ugochukwu (MIT).

pragma Ada_2022;

with Adi.VG.Canvases;

--  Draws a document on a canvas, walking its tree once: shapes, groups,
--  use, symbol, nested svg, gradients, clip paths, opacity and embedded
--  images. Not drawn: text, markers, patterns, masks and filters.
generic
   with package Target is new Adi.VG.Canvases (<>);

   --  The picture in the bytes of an image file, null for none, and the
   --  pixels that decoding it is charged for.
   with function Pixel_Count (Data : String) return Natural;
   with procedure Decode (Data : String; Image : out Adi.VG.Picture_Access);
package Adi.SVG_DOM.Drawing with SPARK_Mode, Always_Terminates is

   ---------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ---------------------------------------------------------------------

   --  Elements, `use` references and clips nested in each other: deeper
   --  ones are not drawn.
   Max_Depth : constant := 256;

   --  Work of one drawing, what a `use` or a clip repeats counted each time:
   --  1 for a node looked at, more for one deep in the tree, for 64
   --  characters of path data or picture, and for 128 pixels of a picture,
   --  256 more for the picture.
   --  Past it nothing more is drawn.
   Max_Work : constant := 1_000_000;

   --  Gradients naming another by href, followed for what they leave out.
   Max_Gradient_Links : constant := 128;

   --  The document's own size in pixels: its width and height, or what its
   --  viewBox makes of a missing one; 300 by 150 without either. Zero
   --  when it draws nothing.
   procedure Get_Size (Doc : Document; Width, Height : out Adi.VG.Length);

   --  Doc drawn at its own size, mapped by To_Device; with From, only that
   --  element, in its parent's space, percentages being of the document's
   --  size. Current is what currentColor paints
   --  where the document gives no color. With Width and Height, in a
   --  viewport of that size instead: a viewBox is placed in it as
   --  preserveAspectRatio has it, a document without one is stretched.
   procedure Draw
     (Doc           : in out Document;
      On            : in out Target.Canvas;
      To_Device     : Adi.VG.Matrix;
      Current       : Adi.VG.Color := (others => <>);
      From          : Node := No_Node;
      Width, Height : Adi.VG.Length := 0.0);

end Adi.SVG_DOM.Drawing;
