--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Calc;

package body Adi.Value_Arenas.Writers is

   procedure Load_Rules
     (Sheet       : in out Adi.CSS_Parser.Rule_Sheet;
      CSS_Content : String;
      Success     : out Boolean;
      Report      : Boolean;
      Quirks      : Boolean;
      Into        : Value_Arena)
   is
      Saved : Value_Arena;
   begin
      Enter (Into, Saved);
      Adi.CSS_Parser.Load_Rules (Sheet, CSS_Content, Success, Report, Quirks);
      Leave (Saved);
   exception
      when others =>
         Leave (Saved);
         raise;
   end Load_Rules;

   function Declaration_Slots
     (Name, Value : String;
      Quirks      : Boolean;
      Into        : Value_Arena) return Rule_Slots
   is
      Saved : Value_Arena;
   begin
      Enter (Into, Saved);
      return L : constant Rule_Slots :=
        Adi.CSS_Parser.Declaration_Slots (Name, Value, Quirks)
      do
         Leave (Saved);
      end return;
   exception
      when others =>
         Leave (Saved);
         raise;
   end Declaration_Slots;

   function Resolve (L : Rule_Slots; Into : Value_Arena) return Resolved_Style is
      Saved : Value_Arena;
   begin
      Enter (Into, Saved);
      return R : constant Resolved_Style := CSS_Styles.Resolve (L) do
         Leave (Saved);
      end return;
   exception
      when others =>
         Leave (Saved);
         raise;
   end Resolve;

   procedure Add
     (Pool : in out Adi.CSS_Styles.Rule_Pools.Rule_Pool;
      L    : Rule_Slots;
      Span : out Adi.CSS_Styles.Rule_Pools.Rule_Span;
      Into : Value_Arena)
   is
      Saved : Value_Arena;
   begin
      Enter (Into, Saved);
      Adi.CSS_Styles.Rule_Pools.Add (Pool, L, Span);
      Leave (Saved);
   exception
      when others =>
         Leave (Saved);
         raise;
   end Add;

   procedure Intern_Lines (L : Rule_Slots; Into : Value_Arena) is
      Saved : Value_Arena;
   begin
      Enter (Into, Saved);
      CSS_Styles.Intern_Lines (L);
      Leave (Saved);
   exception
      when others =>
         Leave (Saved);
         raise;
   end Intern_Lines;

   procedure Use_Current_Color (Style : in out Resolved_Style; Into : Value_Arena) is
      Saved : Value_Arena;
   begin
      Enter (Into, Saved);
      CSS_Styles.Use_Current_Color (Style);
      Leave (Saved);
   exception
      when others =>
         Leave (Saved);
         raise;
   end Use_Current_Color;

   function Paint_URL
     (Reference : String;
      Fallback  : Paint_Fallback;
      Color     : Color_Value;
      Into      : Value_Arena) return Paint_Id
   is
      Saved : Value_Arena;
      P     : Paint_Id;
   begin
      Enter (Into, Saved);
      P := CSS_Styles.Paint_URL (Reference, Fallback, Color);
      Leave (Saved);
      return P;
   exception
      when others =>
         Leave (Saved);
         raise;
   end Paint_URL;

   function Dashes (Lengths : Dash_Lengths; Into : Value_Arena) return Dash_Array_Id is
      Saved : Value_Arena;
      D     : Dash_Array_Id;
   begin
      Enter (Into, Saved);
      D := CSS_Styles.Dashes (Lengths);
      Leave (Saved);
      return D;
   exception
      when others =>
         Leave (Saved);
         raise;
   end Dashes;

   function Parse_Calc
     (Text : String;
      L    : out Length_Value;
      Into : Value_Arena) return Boolean
   is
      Saved : Value_Arena;
      Read  : Boolean;
   begin
      Enter (Into, Saved);
      Read := Adi.CSS_Calc.Parse (Text, L);
      Leave (Saved);
      return Read;
   exception
      when others =>
         Leave (Saved);
         raise;
   end Parse_Calc;

end Adi.Value_Arenas.Writers;
