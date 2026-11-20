--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Widget.Html_View.Layout_Types is

   procedure Release (G : in out Grid_State_Access) is
   begin
      if G /= null then
         Free (G.Cols);
         Free (G);
      end if;
   end Release;

   procedure Release (T : in out Table_State_Access) is
   begin
      if T /= null then
         Free (T.Sizes);
         Free (T);
      end if;
   end Release;

   overriding procedure Finalize (H : in out Context_Holder) is
      procedure Free is new Ada.Unchecked_Deallocation
        (Layout_Context, Layout_Context_Access);
   begin
      Free (H.Context);
   end Finalize;

end Adi.Widget.Html_View.Layout_Types;
