--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Parser;
with Adi.CSS_Styles;            use Adi.CSS_Styles;
with Adi.CSS_Styles.Rule_Pools;

--  The writers the HTML view calls for a document, each interning Into
--  an arena: the scope opened on Into for the call alone (Enter, the
--  writer, Leave, on exception too). Each answers as its namesake does.
package Adi.Value_Arenas.Writers is

   procedure Load_Rules
     (Sheet       : in out Adi.CSS_Parser.Rule_Sheet;
      CSS_Content : String;
      Success     : out Boolean;
      Report      : Boolean;
      Quirks      : Boolean;
      Into        : Value_Arena);

   function Declaration_Slots
     (Name, Value : String;
      Quirks      : Boolean;
      Into        : Value_Arena) return Rule_Slots;

   function Resolve (L : Rule_Slots; Into : Value_Arena) return Resolved_Style;

   --  A pool's first set binds it to Into (Rule_Pools.Add).
   procedure Add
     (Pool : in out Adi.CSS_Styles.Rule_Pools.Rule_Pool;
      L    : Rule_Slots;
      Span : out Adi.CSS_Styles.Rule_Pools.Rule_Span;
      Into : Value_Arena);

   procedure Intern_Lines (L : Rule_Slots; Into : Value_Arena);

   procedure Use_Current_Color (Style : in out Resolved_Style; Into : Value_Arena);

   function Paint_URL
     (Reference : String;
      Fallback  : Paint_Fallback;
      Color     : Color_Value;
      Into      : Value_Arena) return Paint_Id
   with Pre => Reference'Length <= Max_CSS_Text_Length;

   function Dashes (Lengths : Dash_Lengths; Into : Value_Arena) return Dash_Array_Id
   with Pre => Lengths'Length <= Max_Dash_Array_Length;

   --  Adi.CSS_Calc.Parse.
   function Parse_Calc
     (Text : String;
      L    : out Length_Value;
      Into : Value_Arena) return Boolean;

end Adi.Value_Arenas.Writers;
