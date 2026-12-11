--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Intern_Trace;
with Adi.Value_Arenas.Writers;

package body Adi.CSS_Styles.Testing is

   procedure Set_Intern_Trace (Trace : Intern_Trace) is
   begin
      Adi.Intern_Trace.Current := Adi.Intern_Trace.Hook (Trace);
   end Set_Intern_Trace;

   function Bits (R : Value_Ref) return Long_Long_Integer is
     (Long_Long_Integer (R));

   function Ref_Of_Bits (Bits : Long_Long_Integer) return Value_Ref is
     (Value_Ref (Bits));

   package W renames Adi.Value_Arenas.Writers;

   function V (A : Arena) return Value_Arena is (Value_Arena (A));
   function T (A : Value_Arena) return Arena is (Arena (A));

   function Max_Arena_Values return Natural is (Arenas.Max_Arena_Values);
   function Max_Arena_Bytes return Natural is (Arenas.Max_Arena_Bytes);
   function Max_Live_Arenas return Natural is (Arenas.Max_Live_Arenas);

   function Open return Arena is (T (Arenas.Open));

   procedure Release (A : in out Arena) is
      X : Value_Arena := V (A);
   begin
      Arenas.Release (X);
      A := T (X);
   end Release;

   function Is_Open (A : Arena) return Boolean is (Arenas.Is_Open (V (A)));
   function Live_Arenas return Natural is (Arenas.Live_Arenas);
   function Value_Count (A : Arena) return Natural is (Arena_Value_Count (V (A)));

   procedure Text_Figures (A : Arena; Count, Keys, Chars : out Natural) is
   begin
      CSS_Styles.Text_Figures (V (A), Count, Keys, Chars);
   end Text_Figures;
   function Value_Bytes (A : Arena) return Natural is (Arenas.Charged_Bytes (V (A)));
   function Refused (A : Arena) return Natural is (Arenas.Refusals (V (A)));

   function Arena_Of (R : Value_Ref) return Arena is (T (Ref_Arena (R)));
   function Arena_Of (Id : CSS_Text_Id) return Arena is
     (T (Arenas.Arena_Of_Id (Natural (Id))));
   function Arena_Of (Id : Paint_Id) return Arena is
     (T (Arenas.Arena_Of_Id (Natural (Id))));
   function Arena_Of (Id : Dash_Array_Id) return Arena is
     (T (Arenas.Arena_Of_Id (Natural (Id))));
   function Arena_Of (Id : Grid_Lines_Id) return Arena is
     (T (Arenas.Arena_Of_Id (Natural (Id))));
   function Arena_Of (Id : Grid_Tracks_Id) return Arena is
     (T (Arenas.Arena_Of_Id (Natural (Id))));
   function Arena_Of (L : Length_Value) return Arena is
     (T (Arenas.Arena_Of_Id (Local_Calc_Id (L))));
   function Arena_Of (G : Gradient_Id) return Arena is (T (Gradient_Arena (G)));

   function Gradient_Index (G : Gradient_Id) return Natural is
     (if Arenas.Is_Local_Id (Gradient_Number (G))
      then Arenas.Local_Index (Gradient_Number (G)) else Gradient_Number (G));

   function Names_Arena (L : Rule_Slots) return Boolean is
     (for some I in 1 .. L.Count => Slot_Arena (L.Items (I)) /= Global_Values);

   function Target return Arena is (T (Arenas.Target));

   procedure Enter (A : Arena; Saved : out Arena) is
      X : Value_Arena;
   begin
      Arenas.Enter (V (A), X);
      Saved := T (X);
   end Enter;

   procedure Leave (Saved : Arena) is
   begin
      Arenas.Leave (V (Saved));
   end Leave;

   procedure Load_Rules
     (Sheet : in out Adi.CSS_Parser.Rule_Sheet; CSS : String;
      Success : out Boolean; Into : Arena) is
   begin
      W.Load_Rules (Sheet, CSS, Success, Report => False, Quirks => False, Into => V (Into));
   end Load_Rules;

   function Declaration_Slots (Name, Value : String; Into : Arena) return Rule_Slots is
     (W.Declaration_Slots (Name, Value, False, V (Into)));

   function Resolve (L : Rule_Slots; Into : Arena) return Resolved_Style is
     (W.Resolve (L, V (Into)));

   procedure Add
     (Pool : in out Rule_Pools.Rule_Pool; L : Rule_Slots;
      Span : out Rule_Pools.Rule_Span; Into : Arena) is
   begin
      W.Add (Pool, L, Span, V (Into));
   end Add;

   procedure Use_Current_Color (Style : in out Resolved_Style; Into : Arena) is
   begin
      W.Use_Current_Color (Style, V (Into));
   end Use_Current_Color;

   function Paint_URL (Reference : String; Into : Arena) return Paint_Id is
     (W.Paint_URL (Reference, No_Fallback, C (Black), V (Into)));

   function Dashes (Lengths : Dash_Lengths; Into : Arena) return Dash_Array_Id is
     (W.Dashes (Lengths, V (Into)));

   function Parse_Calc (Text : String; L : out Length_Value; Into : Arena) return Boolean is
     (W.Parse_Calc (Text, L, V (Into)));

   function Calc_Index (L : Length_Value) return Natural is
     (if Local_Calc_Id (L) = 0 then 0 else Arenas.Local_Index (Local_Calc_Id (L)));

   function Calc_Length (A : Arena; Index : Natural) return Length_Value is
     (Local_Calc_Length (Arenas.Local_Id (V (A), Index)));

end Adi.CSS_Styles.Testing;
