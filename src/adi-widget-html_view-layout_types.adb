--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Widget.Html_View.Layout_Types is

   procedure Release (T : in out Table_State_Access) is
   begin
      if T /= null then
         Free (T.Sizes);
         Free (T);
      end if;
   end Release;

   procedure Note_Box_Item (C : in out Layout_Context; B : Inline_Box; Item : Positive) is
   begin
      if B.Own_Layer or else B.Layer /= C.Open_Layer then
         C.Owned.Append
           (Owned_Item'(Item => Item, Layer => B.Layer, Background => B.Own_Layer));
      end if;
   end Note_Box_Item;

   procedure Note_Text_Break (C : Layout_Context; Element : Positive; Break : Text_Break) is
   begin
      if C.Open_Trial = null and then Element <= Natural (C.Result.Text_Breaks.Length) then
         C.Result.Text_Breaks.Replace_Element (Element, Break);
      end if;
   end Note_Text_Break;

   procedure Note_Target (C : Layout_Context; Element : Positive) is
      N : Node renames C.View.Doc.Nodes.Constant_Reference (Element).Element.all;
   begin
      if Length (N.Attrs.Id_Attr) > 0 or else N.Tag_Name = "a" then
         C.Result.Targets.Append
           (Target_Place'(Node => Element, Item => Natural (C.Result.Items.Length) + 1, Y => 0.0));
      end if;
   end Note_Target;

   procedure Move_Targets (C : Layout_Context; From, To : Positive) is
   begin
      for T of reverse C.Result.Targets loop
         exit when T.Item < From;
         T.Item := To;
      end loop;
   end Move_Targets;

   overriding procedure Finalize (H : in out Context_Holder) is
      procedure Free is new Ada.Unchecked_Deallocation
        (Layout_Context, Layout_Context_Access);
   begin
      Free (H.Context);
   end Finalize;

end Adi.Widget.Html_View.Layout_Types;
