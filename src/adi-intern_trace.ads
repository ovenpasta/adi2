--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;

--  The hook Adi.CSS_Styles.Testing sets to see every intern that
--  reaches a style store. Adi.CSS_Styles and Adi.CSS_Calc call it, in a
--  development build only, after the store has answered: the store's
--  perf_stats key, the value's digest, and the index answered, zero for
--  a refusal.
private package Adi.Intern_Trace is

   type Hook is access procedure
     (Store : String; Digest : Ada.Containers.Hash_Type; Index : Natural);

   Current : Hook := null;

end Adi.Intern_Trace;
