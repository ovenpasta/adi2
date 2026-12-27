--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutosvg, Copyright (c) 2020-2026 Samuel Ugochukwu (MIT).

pragma Ada_2022;

--  The CSS colors SVG paints with.
private package Adi.SVG_DOM.Colors with SPARK_Mode is

   --  Text's color; not Valid for inherit, currentcolor or anything else.
   procedure Parse (Text : String; Value : out Adi.VG.Color; Valid : out Boolean)
     with Global => null, Always_Terminates;

end Adi.SVG_DOM.Colors;
