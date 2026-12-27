--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  Box-shadow texture geometry and mask.
--
--  A shadow is drawn from a small cached texture stretched as a nine-grid,
--  so the texture's middle is what covers the widget's interior. That middle
--  has to be the fully developed part of the blur: the blur must have run
--  its course before the slice line, or the whole shadow renders lighter
--  than asked for rather than only its fringe. Generation and slicing
--  therefore share one geometry, computed here.

package Adi.Shadow is

   --  Limits

   --  The blur a shadow texture is built for, in device pixels: its side
   --  grows with six times it, its pixels with the square. A wider one is
   --  drawn at it, as in Chromium.
   Max_Blur : constant := 256;

   --  The corner radius a shadow texture is built for, in device pixels.
   --  Past it the texture is built for the blur and radius scaled down to
   --  fit and its corners drawn scaled up: the shadow keeps its shape, at a
   --  coarser resolution. A texture is at most 2,820 pixels on a side (some
   --  32 MB, and as much again while it is built).
   Max_Radius : constant := 1_024;

   --  Pad           distance the blur carries beyond the shape edge, one and
   --                a half times its radius: the texture's transparent margin
   --  Interior_Half half-extent of the opaque rounded rect before blurring,
   --                large enough that its centre survives the blur intact
   --  Grid_Border   nine-grid edge: texture edge to the developed middle
   --  Tex_Size      square texture side, a 4 px middle plus both borders
   type Geometry is record
      Pad           : Natural;
      Interior_Half : Natural;
      Grid_Border   : Natural;
      Tex_Size      : Natural;
   end record;

   function Geometry_For (Blur, Radius : Natural) return Geometry
     with Pre  => Blur <= Max_Blur and then Radius <= Max_Radius,
          Post =>
       Geometry_For'Result.Tex_Size
         = 2 * Geometry_For'Result.Grid_Border + 4
       and then Geometry_For'Result.Interior_Half
         = Geometry_For'Result.Grid_Border - Geometry_For'Result.Pad + 2;

   --  Nine-grid border to slice with for a destination of this extent.
   --
   --  SDL draws the corner quads at the border size it is given, so two
   --  borders that meet cover the line between them twice and blend it
   --  twice, leaving a dark seam. Whole pixels with at least one left over
   --  keep the side quads apart; the corners keep their size, so the blur
   --  reaches as far on a short widget as on a tall one.
   function Slice_Border (Geom : Geometry; Extent : Float) return Float
     with Post => Slice_Border'Result >= 0.0
       and then 2.0 * Slice_Border'Result < Float'Max (1.0, Extent);

   --  Coverage per texel, row-major over Tex_Size ** 2, in 0.0 .. 1.0.
   type Coverage is array (Natural range <>) of Float;

   --  The rounded rect of Geometry_For (Blur, Radius), blurred by three box
   --  passes to within a few levels of the Gaussian CSS asks for, its
   --  standard deviation half of Blur (Backgrounds 3, 7.1.1). Blur = 0
   --  returns the unblurred mask.
   function Build_Mask (Blur, Radius : Natural) return Coverage
     with Pre  => Blur <= Max_Blur and then Radius <= Max_Radius,
          Post => Build_Mask'Result'Length
       = Geometry_For (Blur, Radius).Tex_Size ** 2;

end Adi.Shadow;
