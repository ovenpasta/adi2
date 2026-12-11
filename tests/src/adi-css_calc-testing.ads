--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  What a test reads of the calc() tables.
package Adi.CSS_Calc.Testing is

   --  The nodes and expressions arena number Arena's table holds, the
   --  global table's for 0.
   procedure Table_Figures (Arena : Natural; Nodes, Expressions : out Natural);

end Adi.CSS_Calc.Testing;
