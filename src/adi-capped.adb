--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Capped is

   package body Vectors is

      use type Ada.Containers.Count_Type;

      function Length (V : Capped_Vector) return Natural is (Natural (V.Data.Length));

      function Last_Index (V : Capped_Vector) return Base.Extended_Index is (V.Data.Last_Index);

      function Element (V : Capped_Vector; Index : Base.Index_Type) return Base.Element_Type is
        (V.Data.Element (Index));

      function Constant_Reference
        (V : aliased Capped_Vector; Index : Base.Index_Type) return Base.Constant_Reference_Type is
        (V.Data.Constant_Reference (Index));

      function Has_Room (V : Capped_Vector; Count : Natural := 1) return Boolean is
        (Count <= Limit - Length (V));

      function Full (V : Capped_Vector) return Boolean is (Length (V) = Limit);

      function Append (V : in out Capped_Vector; Item : Base.Element_Type) return Boolean is
      begin
         if not Has_Room (V) then
            return False;
         end if;
         V.Data.Append (Item);
         return True;
      end Append;

      function Append (V : in out Capped_Vector; Items : Base.Vector) return Boolean is
      begin
         if Items.Length > Ada.Containers.Count_Type (Limit - Length (V)) then
            return False;
         end if;
         V.Data.Append (Items);
         return True;
      end Append;

      procedure Clear (V : in out Capped_Vector) is
      begin
         V.Data.Clear;
      end Clear;

      function Contents (V : aliased Capped_Vector) return Constant_Reference_Type is
        ((Items => V.Data'Access));

   end Vectors;

   package body Strings is

      use Ada.Strings.Unbounded;

      function Length (S : Capped_String) return Natural is (Length (S.Data));

      function To_String (S : Capped_String) return String is (To_String (S.Data));

      function Has_Room (S : Capped_String; Count : Natural := 1) return Boolean is
        (Count <= Limit - Length (S));

      function Full (S : Capped_String) return Boolean is (Length (S) = Limit);

      function Append (S : in out Capped_String; Text : String) return Boolean is
      begin
         if not Has_Room (S, Text'Length) then
            return False;
         end if;
         Append (S.Data, Text);
         return True;
      end Append;

      function Append (S : in out Capped_String; Item : Character) return Boolean is
      begin
         if not Has_Room (S) then
            return False;
         end if;
         Append (S.Data, Item);
         return True;
      end Append;

      procedure Clear (S : in out Capped_String) is
      begin
         S.Data := Null_Unbounded_String;
      end Clear;

   end Strings;

end Adi.Capped;
