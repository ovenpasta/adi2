--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Heap_Arrays is

   overriding procedure Finalize (H : in out Holder) is
   begin
      Free (H.Data);
   end Finalize;

end Adi.Heap_Arrays;
