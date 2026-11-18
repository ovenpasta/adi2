--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;

--  A vector and a string that hold at most Limit, a named constant of
--  their owner's Limits, on the heap. An append that would pass Limit
--  is refused whole: Append returns False and leaves the container as
--  it was. An empty append always succeeds.
--
--     package Node_Tables is new Adi.Capped.Vectors (Node_Vectors, Max_Nodes);
--     package Values is new Adi.Capped.Strings (Max_Value_Length);
package Adi.Capped is

   generic
      with package Base is new Ada.Containers.Vectors (<>);
      --  Elements held at most.
      Limit : Natural;
   package Vectors is

      --  V (I) reads element I in place.
      type Capped_Vector is tagged private
        with Constant_Indexing => Constant_Reference;

      function Length (V : Capped_Vector) return Natural;
      function Last_Index (V : Capped_Vector) return Base.Extended_Index;
      function Element (V : Capped_Vector; Index : Base.Index_Type) return Base.Element_Type;
      function Constant_Reference
        (V : aliased Capped_Vector; Index : Base.Index_Type) return Base.Constant_Reference_Type;

      --  Count more elements fit.
      function Has_Room (V : Capped_Vector; Count : Natural := 1) return Boolean;
      --  It holds Limit.
      function Full (V : Capped_Vector) return Boolean;

      --  True, Item appended; False past Limit.
      function Append (V : in out Capped_Vector; Item : Base.Element_Type) return Boolean;
      --  True, all of Items appended; False, none of them, past Limit.
      function Append (V : in out Capped_Vector; Items : Base.Vector) return Boolean;

      procedure Clear (V : in out Capped_Vector);

      --  The elements, read-only.
      type Constant_Reference_Type (Items : not null access constant Base.Vector) is
        null record
        with Implicit_Dereference => Items;

      function Contents (V : aliased Capped_Vector) return Constant_Reference_Type;

   private

      type Capped_Vector is tagged record
         Data : aliased Base.Vector;
      end record;

   end Vectors;

   generic
      --  Characters held at most.
      Limit : Natural;
   package Strings is

      type Capped_String is tagged private;

      function Length (S : Capped_String) return Natural;
      function To_String (S : Capped_String) return String;

      --  Count more characters fit.
      function Has_Room (S : Capped_String; Count : Natural := 1) return Boolean;
      --  It holds Limit.
      function Full (S : Capped_String) return Boolean;

      --  True, Text appended; False, none of it, past Limit.
      function Append (S : in out Capped_String; Text : String) return Boolean;
      function Append (S : in out Capped_String; Item : Character) return Boolean;

      procedure Clear (S : in out Capped_String);

   private

      type Capped_String is tagged record
         Data : Ada.Strings.Unbounded.Unbounded_String;
      end record;

   end Strings;

end Adi.Capped;
