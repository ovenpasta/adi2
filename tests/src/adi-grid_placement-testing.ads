--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Interfaces;

--  What a test reads of placement's cost.
package Adi.Grid_Placement.Testing is

   --  Steps the last Place took: rows looked up, bit-set words read.
   function Last_Work return Interfaces.Unsigned_64;

end Adi.Grid_Placement.Testing;
