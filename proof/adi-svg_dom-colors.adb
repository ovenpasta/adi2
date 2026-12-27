--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  In place of the library's body, which is outside SPARK: GNATprove 16.2
--  fails on the CSS units that one uses.
package body Adi.SVG_DOM.Colors with SPARK_Mode => Off is

   procedure Parse (Text : String; Value : out Adi.VG.Color; Valid : out Boolean) is
   begin
      raise Program_Error;
   end Parse;

end Adi.SVG_DOM.Colors;
