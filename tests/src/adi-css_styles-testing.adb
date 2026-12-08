--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Intern_Trace;

package body Adi.CSS_Styles.Testing is

   procedure Set_Intern_Trace (Trace : Intern_Trace) is
   begin
      Adi.Intern_Trace.Current := Adi.Intern_Trace.Hook (Trace);
   end Set_Intern_Trace;

end Adi.CSS_Styles.Testing;
