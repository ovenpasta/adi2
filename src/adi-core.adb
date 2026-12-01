--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

pragma Ada_2012;

package body Adi.Core is

   --  The comparisons are false for a NaN, which falls through to 0.

   function Clamp_Length (V : Float) return Float is
   begin
      if V >= -Max_Length_Px and then V <= Max_Length_Px then
         return V;
      elsif V > Max_Length_Px then
         return Max_Length_Px;
      elsif V < -Max_Length_Px then
         return -Max_Length_Px;
      end if;
      return 0.0;
   end Clamp_Length;

   Max_Device : constant Float := Float (Max_Device_Coordinate);

   --  V saturated to the device range, an integral value or not.
   function Saturated (V : Float) return Float is
     (if V >= -Max_Device and then V <= Max_Device then V
      elsif V > Max_Device then Max_Device
      elsif V < -Max_Device then -Max_Device
      else 0.0);

   function Device_Round (V : Float) return Integer is
     (Integer (Float'Rounding (Saturated (V))));

   function Device_Floor (V : Float) return Integer is
     (Integer (Float'Floor (Saturated (V))));

   function Device_Ceiling (V : Float) return Integer is
     (Integer (Float'Ceiling (Saturated (V))));

end Adi.Core;
